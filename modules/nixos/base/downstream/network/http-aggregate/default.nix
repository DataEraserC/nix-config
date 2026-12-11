# ===============================================================================
#
# HTTP path aggregator - one loopback Caddy vhost fronts several local HTTP
# services behind path prefixes, with a static directory page at the root.
#
# Tunnel-agnostic on purpose: cloudflared, frp, cpolar or a plain LAN client
# can all point at `address`; this module knows nothing about tunnels. It is
# HTTP-only by construction - sharing one port across backends needs
# application-layer routing (path here), which raw TCP cannot offer. Non-HTTP
# services keep one port each via modules.port-forwarding.
#
# Source of truth: the (service x host) port registry in
# vars/networking-downstream.nix (`myvars.networking.services`). No service is
# named in this module: a service opts in with a `catalog.aggregate` block
# (`pathPrefix`, optional `label`) next to the catalog fields modules.homepage
# reads, and every host that runs it picks it up automatically.
# Ports are never re-allocated here - they come from the registry row for
# `registryHost`, and the row's `enable` decides whether this machine serves
# it. An assertion enforces the fleet rule that an aggregated service carries
# the same port on every host row, so all devices aggregate identically.
#
# Routing:
#   /            -> static directory page (one card per aggregated service;
#                   labels come from the registry, descriptions from the
#                   modules.homepage locale catalogs, en/zh)
#   /<prefix>    -> 308 to /<prefix>/
#   /<prefix>/*  -> reverse_proxy 127.0.0.1:<registry port>, prefix stripped
#                   (handle_path). Apps that cannot run under a sub-path
#                   need their own base-path support.
#
# The vhost binds loopback only: exposure is the front door's business (the
# tunnel module), never this one.
#
# Check service status
#   systemctl status caddy
# Build the directory page alone
#   nix build .#nixosConfigurations.<host>.config.system.build.httpAggregateSite
# ===============================================================================
{
  config,
  lib,
  pkgs,
  myvars,
  ...
}:
let
  cfg = config.modules.http-aggregate;
  registry = myvars.networking.services;

  # Opt-in marker: `catalog.aggregate` is the only thing that selects a
  # service, so adding one here is one registry edit. Services whose app cannot
  # serve from a sub-path simply omit the block.
  declared = lib.filterAttrs (_: service: (service.catalog or { }) ? aggregate) registry;

  rowOf = name: registry.${name}.hosts.${cfg.registryHost} or null;

  # Same rule as modules.homepage: `catalog.portKey` names the row field the
  # browser target listens on (e.g. opencode2api's `adminPort`, magpie's
  # `webPort`, acb's `ports.console`), defaulting to `port`.
  portOf =
    name: row:
    lib.getAttrFromPath (lib.splitString "." (registry.${name}.catalog.portKey or "port")) row;

  # Per-host selection: the registry row must exist and be enabled on this
  # machine; `enabledServices` narrows that further when a host aggregates
  # only some of the services it runs.
  activeServices = lib.filterAttrs (
    name: _:
    let
      row = rowOf name;
    in
    row != null
    && (row.enable or true)
    && (cfg.enabledServices == null || lib.elem name cfg.enabledServices)
  ) declared;

  # Resolve each entry to this host's registry port. The card label comes from
  # the registry; its description is the homepage locale catalog's
  # `note.<catalog.note>` entry, so the two pages never duplicate text.
  resolvedServices = lib.mapAttrs (
    name: service:
    let
      aggregate = service.catalog.aggregate;
    in
    {
      inherit (aggregate) pathPrefix;
      label = aggregate.label or service.catalog.label or name;
      note = service.catalog.note or null;
      port = portOf name (rowOf name);
    }
  ) activeServices;

  # Shared with modules.homepage: one catalog pair serves both pages.
  locales = lib.genAttrs cfg.languages (
    lang:
    let
      file = ../../services/homepage/locales + "/${lang}.json";
    in
    if builtins.pathExists file then
      builtins.fromJSON (builtins.readFile file)
    else
      throw "modules.http-aggregate: no locale catalog at ${toString file} for language \"${lang}\""
  );

  # Directory page data: relative links so the page works behind any front
  # door (trycloudflare URL, LAN address, port forward) without knowing it.
  pageEntries = lib.mapAttrsToList (_: svc: {
    inherit (svc)
      pathPrefix
      label
      note
      port
      ;
  }) resolvedServices;

  pageData = {
    inherit (cfg) defaultLanguage languages;
    services = pageEntries;
  };

  # Server-side skeleton only embeds data and locale catalogs; app.js renders
  # the cards in the selected language, the same way modules.homepage does.
  indexHtml = pkgs.writeText "http-aggregate-index.html" ''
    <!doctype html>
    <html>
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title></title>
        <link rel="stylesheet" href="style.css" />
      </head>
      <body>
        <main id="app"></main>
        <script id="http-aggregate-data" type="application/json">${builtins.toJSON pageData}</script>
        <script id="http-aggregate-i18n" type="application/json">${builtins.toJSON locales}</script>
        <script src="app.js"></script>
      </body>
    </html>
  '';

  site = pkgs.runCommand "http-aggregate-site" { } ''
    mkdir -p "$out"
    cp ${./style.css} "$out/style.css"
    cp ${./app.js} "$out/app.js"
    cp ${indexHtml} "$out/index.html"
  '';

  routes = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (_: svc: ''
      redir /${svc.pathPrefix} /${svc.pathPrefix}/ 308
      handle_path /${svc.pathPrefix}/* {
        reverse_proxy 127.0.0.1:${toString svc.port}
      }
    '') resolvedServices
  );
in
{
  options.modules.http-aggregate = {
    enable = lib.mkEnableOption "loopback HTTP path aggregator with a directory page";

    registryHost = lib.mkOption {
      type = lib.types.str;
      example = "idols-ai";
      description = ''
        This machine's row key in myvars.networking.services (the hostsAddr
        key, e.g. `idols-ai`, not the short networking.hostName `ai`). Same
        value the host file passes as its `serviceHost` let binding.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      description = ''
        Loopback port of the aggregate vhost; the host sets it explicitly
        from the port registry row
        (myvars.networking.services.http-aggregate.hosts.<machine>.port).
        Fleet rule: the registry rows carry the same port on every device -
        no default on purpose, same convention as modules.homepage.port.
      '';
    };

    languages = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "en"
        "zh"
      ];
      description = ''
        Locale catalogs reused from
        modules/nixos/base/downstream/services/homepage/locales, so the aggregate
        page and the service overview share one set of strings.
      '';
    };

    defaultLanguage = lib.mkOption {
      type = lib.types.str;
      default = "en";
      description = "Locale used when the URL (`?lang=`) and local storage pick none; must be listed in `languages`.";
    };

    enabledServices = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      description = ''
        Narrow which `catalog.aggregate` services this host serves. Null (the
        default) means every opted-in service whose registry row exists and is
        enabled on this machine. Names must still carry a `catalog.aggregate`
        block and an enabled row here.
      '';
    };

    address = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      description = ''
        The aggregate origin URL (`http://127.0.0.1:<port>`), for front doors
        (modules.cloudflared quick mode, frp, ...) to point at.
      '';
    };

    siteAddress = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      description = ''
        The Caddy site address (`:<port>`). It deliberately carries no host so
        both `127.0.0.1` and `localhost` resolve to the same vhost; the site's
        `bind` directive restricts the listener to the loopback interfaces.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = resolvedServices != { };
        message = "modules.http-aggregate: no service opted in with a catalog.aggregate block whose registry row is enabled on ${cfg.registryHost}.";
      }
      {
        # Fleet rule: one service, one port on every device.
        assertion = lib.all (
          name:
          let
            ports = lib.mapAttrsToList (_: row: portOf name row) registry.${name}.hosts;
          in
          lib.all (p: p == builtins.head ports) ports
        ) (builtins.attrNames resolvedServices);
        message = "modules.http-aggregate: mapped services must carry the SAME port on every host row in myvars.networking.services.";
      }
      {
        assertion =
          let
            prefixes = lib.mapAttrsToList (_: svc: svc.pathPrefix) resolvedServices;
          in
          lib.length (lib.unique prefixes) == lib.length prefixes;
        message = "modules.http-aggregate: pathPrefix values must be unique across the services opting in through catalog.aggregate.";
      }
      {
        # `:port` + bind keeps the vhost reachable as both localhost and
        # 127.0.0.1 (localhost commonly resolves to ::1 first, and a
        # host-matching site answers an empty 200 for the other name).
        assertion = lib.all (svc: !lib.hasInfix "/" svc.pathPrefix) (builtins.attrValues resolvedServices);
        message = "modules.http-aggregate: pathPrefix values must not contain a slash.";
      }
      {
        assertion = lib.elem cfg.defaultLanguage cfg.languages;
        message = "modules.http-aggregate.defaultLanguage \"${cfg.defaultLanguage}\" is not listed in modules.http-aggregate.languages";
      }
    ];

    modules.http-aggregate.address = "http://127.0.0.1:${toString cfg.port}";
    modules.http-aggregate.siteAddress = ":${toString cfg.port}";

    # A buildable output for the page alone, like system.build.homepageSite.
    system.build.httpAggregateSite = site;

    services.caddy = {
      enable = true;
      enableReload = true;
      # Port-only vhost over plain HTTP - same pattern as sub-store/homepage,
      # never enters Caddy's ACME machinery. handle_path blocks take priority
      # over the directory file_server, so / serves the page and prefixes
      # proxy.
      virtualHosts.${cfg.siteAddress}.extraConfig = ''
        bind 127.0.0.1 ::1

        ${routes}
        handle {
          encode gzip
          root * ${site}
          file_server
        }
      '';
    };
  };
}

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
# vars/networking-downstream.nix (`myvars.networking.services`). Entries in
# the shared `services` map below only pick WHICH registered services are
# aggregated and under which path prefix; ports are never re-allocated here.
# An assertion enforces the fleet rule that a mapped service carries the same
# port on every host row, so all devices aggregate identically.
#
# Routing:
#   /            -> static directory page (one card per service, like
#                   modules.homepage but for the aggregated prefixes)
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

  # The fleet-wide aggregation map: which registered services join, and their
  # path prefixes. Same on every device; per-host divergence goes through
  # `enabledServices`. `label`/`description` feed the directory page only.
  services = {
    our-free-model-standalone = {
      pathPrefix = "ofm";
      label = "Our Free Model";
      description = "Standalone LLM gateway (API key required)";
    };
  };

  activeServices = lib.filterAttrs (name: _: lib.elem name cfg.enabledServices) services;

  # Resolve each entry to this host's registry port.
  resolvedServices = lib.mapAttrs (
    name: svc: svc // { port = registry.${name}.hosts.${cfg.registryHost}.port; }
  ) activeServices;

  # Directory page data: relative links so the page works behind any front
  # door (trycloudflare URL, LAN address, port forward) without knowing it.
  pageEntries = lib.mapAttrsToList (name: svc: {
    inherit name;
    inherit (svc) pathPrefix label description;
    inherit (svc) port;
  }) resolvedServices;

  indexHtml = pkgs.writeText "http-aggregate-index.html" ''
    <!doctype html>
    <html>
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>Service directory</title>
        <link rel="stylesheet" href="style.css" />
      </head>
      <body>
        <main id="app">
          <h1>Service directory</h1>
          <p class="muted">HTTP services aggregated on this host. Each entry is served under its path prefix.</p>
          <ul class="cards">
    ${lib.concatStringsSep "\n" (
      map (e: ''
        <li class="card">
          <a href="${e.pathPrefix}/">${lib.escapeXML e.label}</a>
          <p>${lib.escapeXML e.description}</p>
          <code>/${e.pathPrefix}/ → 127.0.0.1:${toString e.port}</code>
        </li>
      '') pageEntries
    )}
          </ul>
        </main>
      </body>
    </html>
  '';

  site = pkgs.runCommand "http-aggregate-site" { } ''
    mkdir -p "$out"
    cp ${./style.css} "$out/style.css"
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

    enabledServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = builtins.attrNames services;
      description = ''
        Subset of the shared aggregation map this host serves. Defaults to
        all entries; narrow it when a machine only runs some origins.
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
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = resolvedServices != { };
        message = "modules.http-aggregate: needs at least one entry of the shared map (modules/nixos/base/custom/network/http-aggregate) selected by enabledServices.";
      }
      {
        assertion = lib.all (name: registry ? ${name} && registry.${name}.hosts ? ${cfg.registryHost}) (
          builtins.attrNames resolvedServices
        );
        message = "modules.http-aggregate: every mapped service needs a `${cfg.registryHost}` row in myvars.networking.services (vars/networking-downstream.nix).";
      }
      {
        # Fleet rule: one service, one port on every device.
        assertion = lib.all (
          name:
          let
            ports = lib.mapAttrsToList (_: row: row.port) registry.${name}.hosts;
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
        message = "modules.http-aggregate: pathPrefix values must be unique across the aggregation map.";
      }
    ];

    modules.http-aggregate.address = "http://127.0.0.1:${toString cfg.port}";

    # A buildable output for the page alone, like system.build.homepageSite.
    system.build.httpAggregateSite = site;

    services.caddy = {
      enable = true;
      enableReload = true;
      # Port-only vhost over plain HTTP - same pattern as sub-store/homepage,
      # never enters Caddy's ACME machinery. handle_path blocks take priority
      # over the directory file_server, so / serves the page and prefixes
      # proxy.
      virtualHosts.${cfg.address}.extraConfig = ''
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

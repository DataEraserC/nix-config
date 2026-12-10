# ===============================================================================
#
# Service overview page - a static page generated from the port registry.
#
# Source of truth: myvars.networking.services. Every service that carries a
# `catalog` block and has an enabled row for one of the hosts in
# myvars.networking.homepage.hosts becomes one card. Ports, bind addresses and
# enable state are read from the same row the service's own module consumes, so
# the page never restates them. A new service is one registry edit; a new host
# is one row in `homepage.hosts` plus the four options below in the host file.
#
# The page is plain HTML/CSS/JS served by Caddy on `port`. The service data and
# both locale catalogs are embedded in the document, so no client-side framework
# is involved. Exposure URLs (how a service is reached from outside its machine)
# are a list per service: overlay addresses and the MagicDNS name are computed
# here at build time, and runtime files listed in `exposures` add the providers
# that only exist after boot (a Cloudflare quick-tunnel hostname). The page
# knows no provider; it renders whatever entries it finds, for every host it
# lists, so a front door on one machine can publish another machine's URL.
#
# Runtime host detection compares the page host with the registered overlay and
# MagicDNS addresses and falls back to the host key this page was generated for.
# LAN addresses are deliberately not read: cross-host access is defined by the
# overlay registrations in myvars.networking.devices only.
#
# Check service status
#   systemctl status caddy
# Check logs
#   journalctl -u caddy
# ===============================================================================
{
  config,
  lib,
  pkgs,
  myvars,
  ...
}:
let
  cfg = config.modules.homepage;
  network = myvars.networking;

  hostMeta =
    if builtins.hasAttr cfg.hostKey network.homepage.hosts then
      network.homepage.hosts.${cfg.hostKey}
    else
      throw "modules.homepage.hostKey: \"${cfg.hostKey}\" is not declared in myvars.networking.homepage.hosts";

  # Only services opted into the page; the catalog block is the opt-in marker.
  catalogServices = lib.filterAttrs (_: service: service ? catalog) network.services;

  # Local port forwards applied on the machine this page is generated for.
  # The table is keyed by the same device key as `homepage.hosts.*.device`
  # (`tunnels.work` -> device "work" -> host wsl-work), so no host name is
  # hardcoded here. A tunnel's target host and service are derived below from
  # its remote overlay address and remote port; the tunnel table remains the
  # single source for the forwarding rules.
  pageDevice = hostMeta.device or null;
  pageTunnels =
    if pageDevice == null then [ ] else lib.attrByPath [ pageDevice ] [ ] (network.tunnels or { });

  overlayIpsOf =
    hostKey:
    let
      meta = network.homepage.hosts.${hostKey};
      device = meta.device or null;
    in
    if device == null then
      [ ]
    else
      lib.mapAttrsToList (_: addr: addr.ip) network.devices.${device}.addrs;

  # Attach a target host key to every tunnel by matching remoteHost against the
  # target host's registered overlay addresses. Tunnels to devices outside the
  # page host set (e.g. infiniti) are ignored.
  tunnelTargets = lib.filter (tunnel: tunnel.targetHost != null) (
    map (
      tunnel:
      tunnel
      // {
        targetHost = lib.findFirst (hostKey: lib.elem tunnel.remoteHost (overlayIpsOf hostKey)) null (
          lib.attrNames network.homepage.hosts
        );
      }
    ) pageTunnels
  );

  forwardPortOf =
    hostKey: port:
    let
      tunnel = lib.findFirst (
        tunnel: tunnel.targetHost == hostKey && tunnel.remotePort == port
      ) null tunnelTargets;
    in
    if tunnel == null then null else tunnel.localPort;

  # Resolve the listed endpoint from the host row. `portKey` is a dotted path so
  # a service can point at a secondary listener (adminPort, ports.console, ...).
  portOf =
    name: hostKey: row:
    let
      catalog = catalogServices.${name}.catalog;
      portKey = catalog.portKey or "port";
      value = lib.attrByPath (lib.splitString "." portKey) null row;
    in
    if value == null then
      throw "modules.homepage: service \"${name}\" has no port at \"${portKey}\" for host \"${hostKey}\""
    else if !lib.isInt value then
      throw "modules.homepage: service \"${name}\" port \"${portKey}\" for host \"${hostKey}\" is not an integer"
    else
      value;

  # Path handling shared with app.js: a catalog path is a prefix, so it needs
  # its leading slash when the registry omits it.
  urlPath = path: if path == "" || lib.hasPrefix "/" path then path else "/${path}";

  # Build-time exposure entries: the overlay addresses (and MagicDNS name) a
  # service on a host is reachable through. A loopback bind never leaves the
  # machine, so those services get no entry. Runtime files add the same shape
  # for providers that only exist after boot (a quick-tunnel hostname).
  exposuresOf =
    hostKey: service:
    let
      catalog = service.catalog;
      meta = network.homepage.hosts.${hostKey};
      device = meta.device or null;
      protocol = catalog.protocol or "http";
      path = urlPath (catalog.path or "/");
      loopback = service.bind == "127.0.0.1" || service.bind == "::1";
      overlays = if device == null then { } else lib.attrByPath [ device "addrs" ] { } network.devices;
      urlOf = address: "${protocol}://${address}:${toString service.port}${path}";
    in
    if loopback then
      [ ]
    else
      lib.mapAttrsToList (name: overlay: {
        provider = name;
        url = urlOf overlay.ip;
      }) overlays
      ++ lib.optional ((meta.magicDns or null) != null) {
        provider = "magicdns";
        url = urlOf meta.magicDns;
      };

  # Enabled (service x host) rows in port order, matching the registry's
  # ordering convention. Rows without `enable` (ssh) default to enabled, but ssh
  # carries no catalog block and is therefore not listed.
  servicesOf =
    hostKey:
    lib.sort (a: b: a.port < b.port) (
      lib.concatMap (
        name:
        let
          service = catalogServices.${name};
          row = service.hosts.${hostKey} or null;
        in
        if row == null || !(row.enable or true) then
          [ ]
        else
          let
            catalog = service.catalog;
            port = portOf name hostKey row;
          in
          [
            {
              inherit name port;
              label = catalog.label or name;
              protocol = catalog.protocol or "http";
              path = catalog.path or "/";
              tags = catalog.tags or [ ];
              note = catalog.note or null;
              bind = lib.attrByPath (lib.splitString "." (catalog.bindKey or "host")) null row;
              # Local port on the page host that forwards to this remote
              # endpoint; null when no matching tunnel is declared.
              forwardPort = forwardPortOf hostKey port;
              exposures = exposuresOf hostKey {
                inherit (service) catalog;
                inherit port;
                bind = lib.attrByPath (lib.splitString "." (catalog.bindKey or "host")) null row;
              };
            }
          ]
      ) (lib.attrNames catalogServices)
    );

  hostData = lib.mapAttrs (
    hostKey: meta:
    let
      device = meta.device or null;
      overlays =
        if device == null then
          { }
        else
          lib.mapAttrs (_: overlay: { inherit (overlay) ip prefixLength; }) network.devices.${device}.addrs;
    in
    {
      inherit hostKey;
      inherit (meta) kind magicDns;
      inherit overlays;
      # No overlay registration means no cross-host path: the page marks the
      # host as unreachable from other machines and never falls back to LAN.
      crossHostReachable = overlays != { };
      services = servicesOf hostKey;
    }
  ) network.homepage.hosts;

  locales = lib.genAttrs cfg.languages (
    lang:
    let
      file = ./locales + "/${lang}.json";
    in
    if builtins.pathExists file then
      builtins.fromJSON (builtins.readFile file)
    else
      throw "modules.homepage: no locale catalog at ${toString file} for language \"${lang}\""
  );

  # Runtime exposure files, served under fixed index paths so two providers
  # may write files with the same basename in different directories.
  exposureFiles = lib.imap0 (index: path: {
    inherit path;
    url = "/exposures/${toString index}.json";
  }) cfg.exposures;

  pageData = {
    servedHost = cfg.hostKey;
    defaultLanguage = cfg.defaultLanguage;
    languages = cfg.languages;
    hosts = hostData;
    exposureFiles = map (file: file.url) exposureFiles;
  };

  # The skeleton carries no user-facing text: every label is created by app.js
  # from the locale catalogs below.
  indexHtml = pkgs.writeText "homepage-index.html" ''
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
        <script id="homepage-data" type="application/json">${builtins.toJSON pageData}</script>
        <script id="homepage-i18n" type="application/json">${builtins.toJSON locales}</script>
        <script src="app.js"></script>
      </body>
    </html>
  '';

  site = pkgs.runCommand "homepage-site" { } ''
    mkdir -p "$out"
    cp ${./style.css} "$out/style.css"
    cp ${./app.js} "$out/app.js"
    cp ${indexHtml} "$out/index.html"
  '';

  # A wildcard bind must stay hostless (":8090"): "0.0.0.0:8090" installs a
  # literal Host matcher that no request satisfies.
  siteAddr =
    if cfg.host == "0.0.0.0" || cfg.host == "::" then
      ":${toString cfg.port}"
    else
      "${cfg.host}:${toString cfg.port}";
in
{
  options.modules.homepage = {
    enable = lib.mkEnableOption "static service overview page";

    hostKey = lib.mkOption {
      type = lib.types.str;
      description = ''
        Registry key of this machine - the key used by
        myvars.networking.services.*.hosts and myvars.networking.homepage.hosts.
        It is not always config.networking.hostName: wsl-work runs with
        hostName "work".
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      description = ''
        TCP port Caddy serves the page on; the host that uses this module must
        set it (port registry myvars.networking.services.homepage.hosts.<machine>.port).
      '';
    };
    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description =
        "Open the Caddy site port on every firewall interface; the VPN overlays "
        + "are trusted already. Caddy may serve other virtual hosts on the same "
        + "port, so this opens the port rather than one site.";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      description = "Bind address of the Caddy site, taken from the registry row's `host`.";
    };

    defaultLanguage = lib.mkOption {
      type = lib.types.str;
      default = "en";
      description = "Locale used when neither the URL nor local storage selects one; must be listed in `languages`.";
    };

    languages = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "en"
        "zh"
      ];
      description = "Locale catalogs under ./locales; each value needs a matching <lang>.json file.";
    };

    exposures = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        Runtime exposure files: each is a JSON array of
        `{ host, service, provider, url }` entries, published by whatever
        front door runs on this machine (modules.cloudflared writes quick-tunnel
        URLs; any other provider may write the same shape). Entries are matched
        to cards by host key and service name, a service may carry any number of
        entries, and any URL scheme is passed through untouched. The page merges
        every listed file; a missing file is ignored.
      '';
      example = lib.literalExpression ''[ "/var/lib/cloudflared/exposures.json" ]'';
    };

    pageData = lib.mkOption {
      type = lib.types.attrs;
      internal = true;
      default = pageData;
      description = ''
        The JSON model embedded in the page: hosts, per-service access data and
        the build-time overlay/MagicDNS exposure entries. Exposed for
        evaluation tests, not for host wiring.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.languages != [ ];
        message = "modules.homepage.languages must contain at least one locale";
      }
      {
        assertion = lib.elem cfg.defaultLanguage cfg.languages;
        message = "modules.homepage.defaultLanguage \"${cfg.defaultLanguage}\" is not listed in modules.homepage.languages";
      }
      {
        assertion = builtins.hasAttr cfg.hostKey network.homepage.hosts;
        message = "modules.homepage.hostKey \"${cfg.hostKey}\" is not declared in myvars.networking.homepage.hosts";
      }
    ];

    # A buildable output for the page alone, so validation needs no full system
    # closure: nix build .#nixosConfigurations.<host>.config.system.build.homepageSite
    system.build.homepageSite = site;

    services.caddy = {
      enable = true;
      enableReload = true;
      # Port-only vhosts stay on plain HTTP; they never enter Caddy's ACME
      # machinery, so no auto_https override is needed here.
      virtualHosts.${siteAddr}.extraConfig = ''
        encode gzip
        ${lib.concatMapStrings (file: ''
          handle ${file.url} {
            root * ${builtins.dirOf file.path}
            rewrite * /${builtins.baseNameOf file.path}
            file_server
          }
        '') exposureFiles}
        handle {
          root * ${site}
          file_server
        }
      '';
    };

    networking.firewall = lib.mkIf cfg.openFirewall {
      allowedTCPPorts = [ cfg.port ];
    };
  };
}

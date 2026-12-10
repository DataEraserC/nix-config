# modules.cloudflared: per-service quick tunnels (+ named mode).
#
# The module takes `name -> origin` only: the host wires
# myvars.networking.localOrigins.<hostKey> (one entry per enabled catalog row,
# port through catalog.portKey), because a Cloudflare quick tunnel carries
# exactly one origin. Their ephemeral URLs are published as generic exposure
# entries in /var/lib/cloudflared/exposures.json, which any page can consume.
# Named mode is passed through to nixpkgs' services.cloudflared.
{
  lib,
  outputs,
  ...
}:
let
  base = outputs.nixosConfigurations.ai-niri;
  on = base.config;
  off = outputs.nixosConfigurations.aquamarine.config;

  unit = name: on.systemd.services."cloudflared-quick-${name}";
  exec = name: (unit name).serviceConfig.ExecStart;

  # Named-tunnel mode with two fake tunnels (quick mode off).
  named =
    (base.extendModules {
      modules = [
        {
          modules.cloudflared = {
            quickTunnels = lib.mkForce { };
            exposureHost = lib.mkForce null;
            tunnels = {
              test-a = {
                credentialsFile = "/run/agenix/cloudflared-a.json";
                ingress."a.example.com" = "http://127.0.0.1:1107";
                default = "http_status:404";
              };
              test-b = {
                credentialsFile = "/run/agenix/cloudflared-b.json";
                default = "http_status:404";
              };
            };
          };
        }
      ];
    }).config;

  # Both modes at once must be rejected.
  bothModes =
    (base.extendModules {
      modules = [
        {
          modules.cloudflared.tunnels.test-a.credentialsFile = "/run/agenix/cloudflared-a.json";
        }
      ];
    }).config;

  tunnelUnit = name: named.systemd.services."cloudflared-tunnel-${name}";
in
{
  enabledOnIdolsAi = on.modules.cloudflared.enable;
  disabledElsewhere =
    !off.modules.cloudflared.enable && !(off.systemd.services ? "cloudflared-quick-homepage");

  # One unit per enabled catalog service, each with its own origin. Ports go
  # through catalog.portKey, so the WebUI ports show up rather than the APIs.
  oneUnitPerService =
    (unit "homepage").serviceConfig.ExecStart != ""
    && lib.hasInfix "--url http://127.0.0.1:8090" (exec "homepage")
    && lib.hasInfix "--url http://127.0.0.1:1102" (exec "opencode2api")
    && lib.hasInfix "--url http://127.0.0.1:3100" (exec "acb")
    && lib.hasInfix "--url http://127.0.0.1:24501" (exec "sub-store")
    && lib.hasInfix "--url http://127.0.0.1:1114" (exec "magpie");
  quickUnitShape = lib.all (name: lib.hasInfix "--protocol http2" (exec name)) [
    "homepage"
    "webmux"
    "alist"
  ];
  # Host-validating apps get the loopback Host their origin already implies;
  # everyone else keeps Cloudflare's forwarded hostname.
  hostHeaderWired =
    lib.hasInfix "--http-host-header 127.0.0.1:1115" (exec "pi-web")
    && lib.hasInfix "--http-host-header 127.0.0.1:1107" (exec "our-free-model-standalone")
    && !(lib.hasInfix "--http-host-header" (exec "homepage"));
  noSingleUnitLeft = !(on.systemd.services ? cloudflared);
  unitsOrderedAfterCaddy = builtins.elem "caddy.service" (unit "homepage").after;

  # Exposure collector: a JSON array of { host, service, provider, url } that
  # any page can consume without knowing cloudflared.
  exposureService =
    on.systemd.services.cloudflared-exposures.serviceConfig.StateDirectory == "cloudflared"
    &&
      builtins.match ".*exposures\\.json.*" (
        builtins.readFile on.systemd.services.cloudflared-exposures.serviceConfig.ExecStart
      ) != null;
  exposureHostFiled =
    on.modules.cloudflared.exposureHost == "idols-ai"
    && on.modules.cloudflared.exposureFile == "/var/lib/cloudflared/exposures.json";
  exposureTimerWanted = builtins.elem "timers.target" on.systemd.timers.cloudflared-exposures.wantedBy;

  # Homepage consumes the file through the generic option, served on a fixed
  # index path that rewrites to the writer's basename.
  homepageRoute =
    on.modules.homepage.exposures == [ "/var/lib/cloudflared/exposures.json" ]
    && lib.hasInfix "handle /exposures/0.json" on.services.caddy.virtualHosts.":8090".extraConfig
    && lib.hasInfix "rewrite * /exposures.json" on.services.caddy.virtualHosts.":8090".extraConfig
    &&
      on.modules.homepage.pageData.exposureFiles == [
        "/exposures/0.json"
      ];

  # Named mode: upstream module receives the tunnels verbatim, restart
  # triggers follow the deployed credential paths.
  upstreamEnabledInNamedMode = named.services.cloudflared.enable;
  tunnelsWired =
    builtins.attrNames named.services.cloudflared.tunnels == [
      "test-a"
      "test-b"
    ]
    && named.services.cloudflared.tunnels.test-a.credentialsFile == "/run/agenix/cloudflared-a.json"
    && named.services.cloudflared.tunnels.test-b.default == "http_status:404";
  restartTriggersWired =
    (tunnelUnit "test-a").restartTriggers == [ "/run/agenix/cloudflared-a.json" ]
    && (tunnelUnit "test-b").restartTriggers == [ "/run/agenix/cloudflared-b.json" ];

  bothModesRejected = lib.any (
    a: !a.assertion && lib.hasInfix "alternative modes" a.message
  ) bothModes.assertions;
  noFailedAssertionsOnIdolsAi = lib.all (a: a.assertion) on.assertions;
}

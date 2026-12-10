# modules.http-aggregate + modules.cloudflared: two separate services.
# The aggregator (network/http-aggregate) is a tunnel-agnostic loopback Caddy
# vhost with a directory page; ports resolve from the service registry in
# vars/networking-downstream.nix and must agree fleet-wide. cloudflared only
# dials Cloudflare: quick mode fronts the aggregator address, named mode goes
# through nixpkgs' services.cloudflared with per-host credentials.
{
  lib,
  outputs,
  ...
}:
let
  base = outputs.nixosConfigurations.ai-niri;
  on = base.config;
  off = outputs.nixosConfigurations.aquamarine.config;

  aggAddr = on.modules.http-aggregate.address;
  aggSite = on.modules.http-aggregate.siteAddress;
  aggVhost = on.services.caddy.virtualHosts.${aggSite}.extraConfig;

  # Named-tunnel mode with two fake tunnels.
  named =
    (base.extendModules {
      modules = [
        {
          modules.cloudflared = {
            quickTunnel = false;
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

  # Named mode without tunnels must be rejected.
  missingTunnels =
    (base.extendModules {
      modules = [ { modules.cloudflared.quickTunnel = false; } ];
    }).config;

  # Quick mode without the aggregator must be rejected. mkForce lives in a
  # module file (the extendModules lambda has no lib in scope).
  missingAggregate =
    (base.extendModules {
      modules = [
        (
          { lib, ... }:
          {
            modules.http-aggregate.enable = lib.mkForce false;
          }
        )
      ];
    }).config;

  tunnelUnit = name: named.systemd.services."cloudflared-tunnel-${name}";
in
{
  bothEnabledOnIdolsAi = on.modules.http-aggregate.enable && on.modules.cloudflared.enable;

  disabledElsewhere =
    !off.modules.http-aggregate.enable
    && !off.modules.cloudflared.enable
    && !(off.systemd.services ? cloudflared);

  # Aggregator: loopback origin for front doors, a host-agnostic site that
  # still binds only loopback (so localhost/::1 serves the same vhost as
  # 127.0.0.1), the prefix route to the registry port, and the directory page
  # behind a catch-all handle.
  aggregatorAddress = aggAddr == "http://127.0.0.1:18090" && aggSite == ":18090";
  aggregatorBindsLoopback = lib.hasInfix "bind 127.0.0.1 ::1" aggVhost;
  aggregatorRoutes =
    lib.hasInfix "handle_path /ofm/*" aggVhost
    && lib.hasInfix "reverse_proxy 127.0.0.1:1107" aggVhost
    && lib.hasInfix "file_server" aggVhost;

  # cloudflared quick unit fronts the aggregator over http2 (fleet egress
  # drops UDP 7844), ordered after Caddy.
  quickTunnelPointsAtAggregator =
    lib.hasInfix "--url ${aggAddr}" on.systemd.services.cloudflared.serviceConfig.ExecStart
    && lib.hasInfix "--protocol http2" on.systemd.services.cloudflared.serviceConfig.ExecStart;
  quickUnitOrderedAfterCaddy =
    builtins.elem "caddy.service" on.systemd.services.cloudflared.after
    && builtins.elem "caddy.service" on.systemd.services.cloudflared.wants;

  # Named mode: upstream module receives the tunnels verbatim; restart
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

  namedAssertionRejectsMissingTunnels = lib.any (
    a: !a.assertion && lib.hasInfix "tunnels" a.message
  ) missingTunnels.assertions;
  quickAssertionRejectsMissingAggregate = lib.any (
    a: !a.assertion && lib.hasInfix "http-aggregate" a.message
  ) missingAggregate.assertions;

  noFailedAssertionsOnIdolsAi = lib.all (a: a.assertion) on.assertions;
}

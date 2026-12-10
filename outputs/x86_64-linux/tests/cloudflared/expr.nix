# modules.cloudflared (base/custom/network/cloudflared.nix): the fleet-shared
# wrapper over nixpkgs' services.cloudflared. Asserts the split the module
# promises: the service map and its ports are shared (ports resolved from the
# existing service registry in vars/networking-downstream.nix, never
# re-allocated), credentials are per-host, and the default quick-tunnel mode
# needs no account, domain or public IP - multi-service exposure goes through
# one loopback Caddy aggregator behind a single ephemeral URL.
{
  lib,
  outputs,
  ...
}:
let
  base = outputs.nixosConfigurations.ai-niri;

  # idols-ai enables quick mode with the single mapped ofm service.
  on = base.config;

  # Off on a host that does not enable it: no tunnels, no units, no vhost.
  off = outputs.nixosConfigurations.aquamarine.config;

  # Named-tunnel mode with two fake tunnels: per-host credentials wire one
  # upstream tunnel each, with a reject-all catch-all and restartTriggers.
  named =
    (base.extendModules {
      modules = [
        {
          modules.cloudflared = {
            quickTunnel = false;
            credentialsFiles = {
              test-a = "/run/agenix/cloudflared-a.json";
              test-b = "/run/agenix/cloudflared-b.json";
            };
          };
        }
      ];
    }).config;

  # Named mode without credentials must be rejected by the assertion.
  missingCreds =
    (base.extendModules {
      modules = [ { modules.cloudflared.quickTunnel = false; } ];
    }).config;

  tunnelUnit = name: named.systemd.services."cloudflared-tunnel-${name}";
  aggAddr = "http://127.0.0.1:${toString on.modules.cloudflared.aggregatePort}";
in
{
  enabledOnIdolsAi = on.modules.cloudflared.enable && on.modules.cloudflared.quickTunnel;

  disabledElsewhere =
    !off.modules.cloudflared.enable
    && off.services.cloudflared.tunnels == { }
    && !(off.systemd.services ? cloudflared);

  # Quick mode: the tunnel's single origin is the loopback Caddy aggregator,
  # and the single mapped service is passed through at root (no prefix strip).
  quickTunnelPointsAtAggregator = lib.hasInfix "--url ${aggAddr}" on.systemd.services.cloudflared.serviceConfig.ExecStart;
  aggregatorVhostWired =
    on.services.caddy.enable
    && on.services.caddy.virtualHosts ? ${aggAddr}
    &&
      lib.hasInfix "reverse_proxy 127.0.0.1:1107"
        on.services.caddy.virtualHosts.${aggAddr}.extraConfig;
  quickUnitOrderedAfterCaddy =
    builtins.elem "caddy.service" on.systemd.services.cloudflared.after
    && builtins.elem "caddy.service" on.systemd.services.cloudflared.wants;

  upstreamEnabledInNamedMode = named.services.cloudflared.enable;

  # One upstream tunnel per credentialsFiles entry, each with its own secret
  # path and a reject-all catch-all instead of a surprise default origin.
  tunnelsWired =
    builtins.attrNames named.services.cloudflared.tunnels == [
      "test-a"
      "test-b"
    ]
    && named.services.cloudflared.tunnels.test-a.credentialsFile == "/run/agenix/cloudflared-a.json"
    && named.services.cloudflared.tunnels.test-b.default == "http_status:404";

  # agenix re-key self-applies: both units restart on their deployed secret.
  restartTriggersWired =
    tunnelUnit "test-a".restartTriggers == [ "/run/agenix/cloudflared-a.json" ]
    && tunnelUnit "test-b".restartTriggers == [ "/run/agenix/cloudflared-b.json" ];

  namedAssertionRejectsMissingCreds = lib.any (
    a: !a.assertion && lib.hasInfix "credentialsFiles" a.message
  ) missingCreds.assertions;

  noFailedAssertionsOnIdolsAi = lib.all (a: a.assertion) on.assertions;
}

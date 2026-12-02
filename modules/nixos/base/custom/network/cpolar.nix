# ===============================================================================
#
# cpolar - secure tunnels to localhost (https://www.cpolar.com/), for reaching a
# host behind NAT through cpolar's relay.
#
# This wrapper uses the DataEraserC NUR module, which provides
# `services.dataEraserc.cpolar` and the `cpolar` package. Only wiring lives
# here: which config file to read, and when the service has to be restarted.
#
# The tunnel set is NOT described in Nix - it lives inside the age-encrypted
# YAML that the host passes as `configFile` (see the host's
# `hosts/<host>/downstream.nix`). `start-all` starts exactly the tunnels listed
# under that file's `tunnels:` key and nothing else, so removing a tunnel means
# editing the secret, not this module. Adding a `tunnels:` option here would
# duplicate the source of truth.
#
# restartTriggers is the reason this wrapper exists at all: the NUR unit has
# none, so rewriting the secret (an agenix re-key does not touch the unit) left
# the daemon running with the tunnel set it read at start-up. That is how three
# tunnels - rdp on a public port, the cpolar dashboard, and a vnc forward
# pointing at a port nothing listened on - stayed reachable after the secret had
# already been reduced to ssh alone. Triggering on the deployed file makes an
# agenix round-trip self-applying.
#
# Two consequences worth knowing before enabling this on a host:
#   - Every remote peer is rewritten to 127.0.0.1, so anything that keys on the
#     client address (sshd's PerSourcePenalties, fail2ban) sees one client. On
#     this host that is handled in hosts/idols-ai/ai/ssh-hardening.nix.
#   - cpolar dials out, so a host firewall cannot gate the exposure: the tunnel
#     is reachable whatever the host's inbound rules say.
#
# Check Service Status
#   systemctl status cpolar
# Check logs
#   journalctl -u cpolar --since "2 minutes ago"
# Web console (loopback only; never expose it through its own tunnel)
#   http://127.0.0.1:9200/
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.cpolar;
in
{
  imports = [ nur-DataEraserC.nixosModules.cpolar ];

  options.modules.cpolar = {
    enable = lib.mkEnableOption "cpolar secure tunnels";

    configFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Path to the cpolar YAML configuration. The host sets it explicitly,
        normally to the deployed agenix secret
        (`config.age.secrets."cpolar.yml".path`), so the tunnel set stays out of
        the Nix store. `start-all` starts exactly the tunnels in its `tunnels:`
        section.
      '';
    };

    logDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/log/cpolar";
      description = "Directory the cpolar service writes its logs to.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.configFile != null;
        message = "modules.cpolar.enable requires modules.cpolar.configFile (normally config.age.secrets.\"cpolar.yml\".path).";
      }
    ];

    services.dataEraserc.cpolar = {
      enable = true;
      package = nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.cpolar;
      inherit (cfg) configFile logDir;
    };

    # An agenix re-key rewrites the secret on disk without touching this unit, so
    # without this trigger the daemon keeps serving the tunnel set it read at
    # start-up. Keyed on the deployed path rather than its content: the content
    # is a decrypted age secret, so a same-path rewrite is the only signal.
    systemd.services.cpolar.restartTriggers = [ cfg.configFile ];
  };
}

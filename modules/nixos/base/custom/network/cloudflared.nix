# ===============================================================================
#
# cloudflared - Cloudflare Tunnel client daemon, for reaching hosts behind NAT
# through Cloudflare's edge (https://developers.cloudflare.com/cloudflare-one/).
#
# Tunnel-only module: which local services exist and how they share one port
# is modules.http-aggregate's business (a tunnel-agnostic loopback Caddy
# aggregator with a directory page). This module just dials Cloudflare.
#
# No NUR module is needed: nixpkgs already ships `services.cloudflared`
# (nixos/modules/services/networking/cloudflared.nix), which renders one
# hardened systemd unit per named tunnel (`cloudflared-tunnel-<name>.service`,
# DynamicUser + LoadCredential). This file wraps it the way easytier.nix wraps
# services.easytier, and adds the two things upstream lacks:
#
#   - Quick-tunnel mode (default, `quickTunnel = true`): `cloudflared tunnel
#     --url <origin>` needs NO Cloudflare account, NO domain and NO
#     credentials - right for a fleet where no device has a public IP or a
#     zone. Cloudflare hands out an ephemeral `https://<random>.trycloudflare.com`
#     URL, printed in the unit journal; it changes on every restart and is
#     NOT a secret (it appears in public CT logs), so every exposed service
#     must enforce its own auth. The origin is modules.http-aggregate.address,
#     so one URL carries every aggregated service plus the directory page.
#   - restartTriggers on the deployed credential paths in named mode: the
#     upstream unit has none, and an agenix re-key rewrites the secret
#     without touching the unit (the exact bug cpolar.nix documents).
#
# Named mode (`quickTunnel = false`): stable hostnames, but requires a zone
# on Cloudflare (a domain delegated to their DNS - it does NOT need to point
# at any public IP of ours; the tunnel dials out). `tunnels` is passed
# verbatim to services.cloudflared.tunnels; point credentialsFile at the
# deployed agenix secret so it stays out of the store.
#
# Host wiring (idols-ai):
#   modules.http-aggregate = { enable = true; registryHost = serviceHost; };
#   modules.cloudflared.enable = true;
#
# Check Service Status
#   systemctl status cloudflared                 (quick tunnel)
#   systemctl status cloudflared-tunnel-<name>   (named tunnel)
# Find the ephemeral public URL
#   journalctl -u cloudflared | grep trycloudflare
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.cloudflared;
  aggregate = config.modules.http-aggregate;
in
{
  options.modules.cloudflared = {
    enable = lib.mkEnableOption "Cloudflare Tunnel client (cloudflared)";

    package = lib.mkPackageOption pkgs "cloudflared" { };

    quickTunnel = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Run an account-less, domain-less quick tunnel whose single origin is
        modules.http-aggregate.address. Cloudflare assigns an ephemeral
        `*.trycloudflare.com` URL, logged by the unit on start. Set false for
        named tunnels, which need a Cloudflare-hosted domain and per-tunnel
        credentials.
      '';
    };

    quickProtocol = lib.mkOption {
      type = lib.types.enum [
        "auto"
        "http2"
        "quic"
      ];
      default = "http2";
      description = ''
        Transport for the quick tunnel. Default http2: this fleet's egress
        drops UDP 7844, and quick tunnels ignore the precheck's protocol
        suggestion and keep retrying QUIC forever (observed on idols-ai).
        http2 needs only outbound TCP 443. Set "quic" where UDP egress
        works, or "auto" to let cloudflared choose.
      '';
    };

    tunnels = lib.mkOption {
      type = lib.types.attrs;
      default = { };
      description = ''
        Named-tunnel mode only: passed verbatim to
        `services.cloudflared.tunnels` (which owns the real option type and
        documentation). Attribute name is the tunnel name or UUID; each
        value sets `credentialsFile` (deployed agenix secret path),
        `ingress`, `default`, and optionally `protocol`, `edgeIPVersion`,
        `warp-routing` and per-rule `originRequest`. Ingress services can
        point at modules.http-aggregate.address or at individual ports.
      '';
      example = lib.literalExpression ''
        {
          home = {
            credentialsFile = config.age.secrets."cloudflared-home.json".path;
            ingress."app.example.com" = config.modules.http-aggregate.address;
            default = "http_status:404";
          };
        }
      '';
    };

    certificateFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Account certificate (`cert.pem` from `cloudflared tunnel login`),
        shared by all named tunnels. Only needed to manage tunnels
        (create/delete/route) from this host; running an existing tunnel
        needs only its credentials file. Keep it out of the store (agenix
        secret path).
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.quickTunnel -> aggregate.enable;
        message = "modules.cloudflared: quick-tunnel mode fronts the HTTP aggregator; enable modules.http-aggregate (and set its registryHost) on this host.";
      }
      {
        assertion = !cfg.quickTunnel -> cfg.tunnels != { };
        message = "modules.cloudflared: named-tunnel mode (quickTunnel = false) requires modules.cloudflared.tunnels with per-tunnel credentialsFile entries.";
      }
    ];

    # Named tunnels go through the upstream module (hardened units,
    # LoadCredential); the quick tunnel has no upstream option and gets one
    # simple unit below.
    services.cloudflared = lib.mkIf (!cfg.quickTunnel) {
      enable = true;
      inherit (cfg) package certificateFile tunnels;
    };

    systemd.services =
      lib.optionalAttrs cfg.quickTunnel {
        cloudflared = {
          description = "Cloudflare quick tunnel (ephemeral trycloudflare.com URL)";
          after = [
            "network.target"
            "network-online.target"
            "caddy.service"
          ];
          wants = [
            "network-online.target"
            "caddy.service"
          ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            ExecStart = "${lib.getExe cfg.package} tunnel --no-autoupdate --protocol ${cfg.quickProtocol} --url ${aggregate.address}";
            Restart = "on-failure";
            RestartSec = "5s";
            DynamicUser = true;
          };
        };
      }
      // lib.optionalAttrs (!cfg.quickTunnel) (
        # Keyed on the deployed paths rather than content: a same-path
        # rewrite is the only signal an agenix re-key gives (same rationale
        # as cpolar.nix).
        lib.mapAttrs' (
          name: tunnel:
          lib.nameValuePair "cloudflared-tunnel-${name}" {
            restartTriggers = lib.filter (p: p != null) [
              (tunnel.credentialsFile or null)
              (tunnel.certificateFile or cfg.certificateFile)
            ];
          }
        ) cfg.tunnels
      );

    # The CLI stays available for tunnel management (login/create/route/list).
    environment.systemPackages = [ cfg.package ];
  };
}

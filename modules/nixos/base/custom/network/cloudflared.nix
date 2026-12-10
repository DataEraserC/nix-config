# ===============================================================================
#
# cloudflared - Cloudflare Tunnel client daemon, for reaching hosts behind NAT
# through Cloudflare's edge (https://developers.cloudflare.com/cloudflare-one/).
#
# Tunnel-only module: it knows nothing about which local services exist. Two
# modes:
#
#   - Quick tunnels (`quickTunnels`, the default): `cloudflared tunnel --url
#     <origin>` needs NO Cloudflare account, NO domain and NO credentials -
#     right for a fleet where no device has a public IP or a zone. Cloudflare
#     hands out an ephemeral `https://<random>.trycloudflare.com` URL per
#     tunnel, printed in that unit's journal. One quick tunnel carries exactly
#     ONE origin, so exposing N services means N units and N URLs; they change
#     on every restart and are NOT secrets (they appear in public CT logs), so
#     every exposed service must enforce its own auth.
#     `quickTunnels` is a plain `name -> origin` map: this module reads no
#     service registry (host wiring feeds it, e.g. from
#     myvars.networking.localOrigins.<hostKey>).
#   - Named tunnels (`quickTunnel = false`): stable hostnames, but requires a
#     zone on Cloudflare (a domain delegated to their DNS - it does NOT need
#     to point at any public IP of ours; the tunnel dials out). `tunnels` is
#     passed verbatim to services.cloudflared.tunnels; point credentialsFile
#     at the deployed agenix secret so it stays out of the store.
#
# The quick-tunnel URLs are published as generic exposure entries in
# `exposureFile` (default /var/lib/cloudflared/exposures.json), refreshed by a
# timer. The file is a JSON array of
#   { "host": <registry host key>, "service": <tunnel name>,
#     "provider": "cloudflare", "url": "https://..." }
# which any page (modules.homepage) can consume without knowing cloudflared.
# Nothing is baked at build time because the hostname is ephemeral.
#
# No NUR module is needed for named mode: nixpkgs already ships
# `services.cloudflared` (nixos/modules/services/networking/cloudflared.nix),
# which renders one hardened systemd unit per named tunnel
# (`cloudflared-tunnel-<name>.service`, DynamicUser + LoadCredential). This
# file wraps it the way easytier.nix wraps services.easytier, and adds two
# things upstream lacks: quick-tunnel units, and restartTriggers on the
# deployed credential paths (an agenix re-key rewrites the secret without
# touching the unit - the exact bug cpolar.nix documents).
#
# Host wiring (idols-ai):
#   modules.cloudflared = {
#     enable = true;
#     quickTunnels = myvars.networking.localOrigins.${serviceHost};
#     exposureHost = serviceHost;
#   };
#   modules.homepage.exposures = [ "/var/lib/cloudflared/exposures.json" ];
#
# Check Service Status
#   systemctl status 'cloudflared-quick-*'        (quick tunnels)
#   systemctl status cloudflared-tunnel-<name>   (named tunnels)
# Find a quick tunnel's public URL
#   cat /var/lib/cloudflared/exposures.json
#   journalctl -u cloudflared-quick-<name> | grep trycloudflare
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.cloudflared;
  quick = cfg.quickTunnels;
  quickNames = builtins.attrNames quick;

  journalctl = "${config.systemd.package}/bin/journalctl";

  # One JSON array of exposure entries, a plain list so several providers can
  # publish into the same shape and a service can carry more than one tunnel.
  # Values come from this boot's journal: a unit that has not printed its URL
  # yet is simply absent, and the timer rewrites the file until every tunnel is
  # up.
  exposuresScript = pkgs.writeShellScript "cloudflared-exposures" ''
    set -eu
    out=${cfg.exposureFile}
    install -d "$(dirname "$out")"
    tmp="$out.tmp"
    printf '[' > "$tmp"
    sep=
    for name in ${lib.escapeShellArgs quickNames}; do
      url=$(${journalctl} --no-pager -b -u "cloudflared-quick-$name" 2>/dev/null \
        | grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' | tail -n 1 || true)
      [ -n "$url" ] || continue
      printf '%s{"host":"%s","service":"%s","provider":"cloudflare","url":"%s"}' \
        "$sep" ${cfg.exposureHost} "$name" "$url" >> "$tmp"
      sep=','
    done
    printf ']\n' >> "$tmp"
    chmod 0644 "$tmp"
    mv "$tmp" "$out"
  '';
in
{
  options.modules.cloudflared = {
    enable = lib.mkEnableOption "Cloudflare Tunnel client (cloudflared)";

    package = lib.mkPackageOption pkgs "cloudflared" { };

    quickTunnels = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = ''
        Quick-tunnel mode: tunnel name -> origin URL. Each entry becomes one
        `cloudflared-quick-<name>.service` with its own ephemeral
        `*.trycloudflare.com` URL (one origin per tunnel - Cloudflare gives a
        quick tunnel a single hostname). The key is also the service name the
        exposure entry is filed under, so keep it equal to the registry key.
      '';
      example = lib.literalExpression ''{ webmux = "http://127.0.0.1:1109"; }'';
    };

    exposureFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/cloudflared/exposures.json";
      description = ''
        JSON array written by the `cloudflared-exposures` timer: one entry per
        running quick tunnel, `{ host, service, provider, url }`. Any page or
        tool can consume it; set `modules.homepage.exposures` to this path to
        link the tunnels.
      '';
    };

    exposureHost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Host key the exposure entries belong to (the registry key, e.g.
        `idols-ai`). Required with quick tunnels: the file is a flat array and
        a provider that publishes another machine's URL is exactly the point.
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
        Transport for the quick tunnels. Default http2: this fleet's egress
        drops UDP 7844, and quick tunnels ignore the precheck's protocol
        suggestion and keep retrying QUIC forever (observed on idols-ai).
        http2 needs only outbound TCP 443. Set "quic" where UDP egress works,
        or "auto" to let cloudflared choose.
      '';
    };

    quickLocalHost = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        Quick-tunnel names that must receive `--http-host-header`
        `127.0.0.1:<port>`. Some apps validate the Host header and answer 403
        (pi-web: "Untrusted request"; our-free-model-standalone) once the
        tunnel forwards the public hostname. Their origin already is the
        loopback address, so the header is derived from it.
      '';
      example = lib.literalExpression ''[ "pi-web" ]'';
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
            ingress."app.example.com" = "http://127.0.0.1:8090";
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
        assertion = quick != { } || cfg.tunnels != { };
        message = "modules.cloudflared: declare `quickTunnels` for quick tunnels, or `tunnels` with per-tunnel credentialsFile entries for named tunnels.";
      }
      {
        assertion = cfg.tunnels != { } -> quick == { };
        message = "modules.cloudflared: named tunnels (`tunnels`) and quick tunnels (`quickTunnels`) are alternative modes; declare one.";
      }
      {
        assertion = quick == { } || cfg.exposureHost != null;
        message = "modules.cloudflared.exposureHost: set the host key quick-tunnel exposure entries belong to.";
      }
      {
        assertion = lib.all (name: builtins.hasAttr name quick) cfg.quickLocalHost;
        message = "modules.cloudflared.quickLocalHost names must exist among `quickTunnels`.";
      }
    ];

    # Named tunnels go through the upstream module (hardened units,
    # LoadCredential); quick tunnels have no upstream option and get one
    # simple unit each.
    services.cloudflared = lib.mkIf (cfg.tunnels != { }) {
      enable = true;
      inherit (cfg) package certificateFile tunnels;
    };

    systemd.services =
      lib.mapAttrs' (
        name: origin:
        lib.nameValuePair "cloudflared-quick-${name}" {
          description = "Cloudflare quick tunnel for ${name} (ephemeral trycloudflare.com URL)";
          after = [
            "network.target"
            "network-online.target"
          ]
          ++ lib.optional config.services.caddy.enable "caddy.service";
          wants = [ "network-online.target" ] ++ lib.optional config.services.caddy.enable "caddy.service";
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            ExecStart =
              "${lib.getExe cfg.package} tunnel --no-autoupdate --protocol ${cfg.quickProtocol}"
              + lib.optionalString (lib.elem name cfg.quickLocalHost) " --http-host-header ${lib.removePrefix "http://" origin}"
              + " --url ${origin}";
            Restart = "on-failure";
            RestartSec = "5s";
            DynamicUser = true;
          };
        }
      ) quick
      // lib.optionalAttrs (quick != { }) {
        # Publishes the quick-tunnel URLs as exposure entries, because an
        # ephemeral hostname cannot be baked into a page at build time.
        cloudflared-exposures = {
          description = "Collect the trycloudflare URLs of the quick tunnels";
          after = map (name: "cloudflared-quick-${name}.service") quickNames;
          serviceConfig = {
            Type = "oneshot";
            StateDirectory = "cloudflared";
            StateDirectoryMode = "0755";
            ExecStart = exposuresScript;
          };
        };
      }
      //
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
        ) cfg.tunnels;

    systemd.timers."cloudflared-exposures" = lib.mkIf (quick != { }) {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "30s";
        OnUnitActiveSec = "1min";
      };
    };

    # The CLI stays available for tunnel management (login/create/route/list).
    environment.systemPackages = [ cfg.package ];
  };
}

# ===============================================================================
#
# cloudflared - Cloudflare Tunnel client daemon, for reaching hosts behind NAT
# through Cloudflare's edge (https://developers.cloudflare.com/cloudflare-one/).
#
# No NUR module is needed: nixpkgs already ships `services.cloudflared`
# (nixos/modules/services/networking/cloudflared.nix), which renders one
# hardened systemd unit per tunnel (`cloudflared-tunnel-<name>.service`,
# DynamicUser + LoadCredential). This file only holds the fleet-common wiring,
# in the same role easytier.nix plays for `services.easytier`:
#
#   Shared here (every machine identical):
#     - the service map: which registered services are reachable through the
#       tunnel. Origins are NOT re-allocated here - each service reads its
#       existing port from the (service x host) registry in
#       vars/networking-downstream.nix (`myvars.networking.services.<name>`),
#       the same single source the host wiring and tunnels.work consume.
#       Those rows already carry identical ports across machines (the 11xx
#       gateway block); an assertion below enforces that for every mapped
#       service, so the fleet-wide "same service, same port" rule cannot
#       silently drift.
#     - restartTriggers on the deployed credential paths: the upstream unit
#       has none, and an agenix re-key rewrites the secret without touching
#       the unit (the exact bug cpolar.nix documents).
#
#   Per-host (the only options a host must set):
#     - enable
#     - credentialsFiles: tunnel name -> deployed agenix secret path
#       (`config.age.secrets."cloudflared-<tunnel>.json".path`). One cloudflared
#       tunnel can serve many hosts: each replica runs its own connector with
#       the SAME credentials, and Cloudflare load-balances across them.
#     - optionally `enabledServices` to run only a subset of the shared map.
#
# Public addressing - two modes, because no device here has a public IP:
#   - Quick tunnel (default, `quickTunnel = true`): `cloudflared tunnel
#     --url http://127.0.0.1:<port>` needs NO Cloudflare account, NO domain
#     and NO credentials; Cloudflare hands out an ephemeral
#     `https://<random>.trycloudflare.com` URL, printed in the unit journal.
#     Nothing public is owned or configured by us; the URL changes on every
#     restart, so it suits ad-hoc exposure, not stable links.
#     A quick tunnel serves ONE origin, so multi-service exposure goes
#     through a local Caddy aggregator: one loopback vhost
#     (`http://127.0.0.1:<aggregatePort>`) routes `/<pathPrefix>/` to each
#     mapped service's registry port, and the tunnel points at that vhost.
#     One public URL carries every service; adding a service only changes
#     the Caddy routes. With a single mapped service no prefix is stripped
#     (root pass-through); with several, each entry needs a `pathPrefix`
#     and the prefix IS stripped before proxying - apps that cannot run
#     under a sub-path need their own base-path support or a named tunnel.
#   - Named tunnel (`quickTunnel = false`): stable, but requires a zone on
#     Cloudflare (a domain delegated to their DNS - it does NOT need to point
#     at any public IP of ours; the whole point of the tunnel is that all
#     connections dial out). Provide credentialsFiles + per-service
#     `hostname` in the map; ingress then routes per hostname with no path
#     rewriting. Without a domain this mode is unusable - that is a
#     Cloudflare product constraint, not a module choice.
#
# Either way cloudflared dials out: the host firewall cannot gate the
# exposure, so origins should be loopback-bound or overlay-only services,
# and each exposed service must enforce its own auth - the random
# trycloudflare URL is not a secret (it appears in public CT logs).
#
# Check Service Status
#   systemctl status cloudflared          (quick tunnel)
#   systemctl status cloudflared-tunnel-<name>   (named tunnel)
# Check logs / find the ephemeral public URL
#   journalctl -u cloudflared --since "2 minutes ago" | grep trycloudflare
{
  config,
  lib,
  pkgs,
  myvars,
  ...
}:
let
  cfg = config.modules.cloudflared;
  registry = myvars.networking.services;
  # The registry keys rows by hostsAddr key (`idols-ai`), while
  # networking.hostName is the short name (`ai`) - same split the host files
  # use with their `serviceHost` let binding.
  registryHost = cfg.registryHost;

  # The fleet-wide service map. Values reference the existing port registry;
  # nothing is allocated here. `hostname` is only consumed in named-tunnel
  # mode (public DNS name routed to the tunnel, on a Cloudflare-hosted zone);
  # `pathPrefix` is only consumed by the quick-tunnel Caddy aggregator when
  # more than one service is mapped. Add an entry when a registered service
  # should be reachable through the tunnel; every machine then serves it on
  # its registry port.
  services = {
    # Our Free Model standalone gateway: hard-binds 127.0.0.1:1107 on every
    # machine (registry row in vars/networking-downstream.nix), so the only
    # way in from outside is a tunnel like this one. Same port everywhere.
    our-free-model-standalone = {
      tunnel = "home";
      pathPrefix = "ofm";
      # hostname = "ofm.example.com";   # named mode only, needs a CF zone
    };
  };

  # Resolve each mapped service to this host's registry port.
  resolvedServices = lib.mapAttrs (
    name: svc:
    svc
    // {
      port = registry.${name}.hosts.${registryHost}.port;
    }
  ) (lib.filterAttrs (name: _: lib.elem name cfg.enabledServices) services);

  # Group by tunnel: each named tunnel gets { "<hostname>" = "http://127.0.0.1:<port>"; }.
  ingressByTunnel = lib.foldlAttrs (
    acc: name: svc:
    acc
    // {
      ${svc.tunnel} = (acc.${svc.tunnel} or { }) // {
        ${svc.hostname} = "http://127.0.0.1:${toString svc.port}";
      };
    }
  ) { } resolvedServices;

  quickSingle = lib.length (builtins.attrNames resolvedServices) == 1;
  quickSvcName = builtins.head (builtins.attrNames resolvedServices);

  # One Caddy vhost on loopback aggregates every mapped service behind the
  # single quick-tunnel origin. Single service: root pass-through (the app
  # sees its normal paths). Several: /<pathPrefix>/* with the prefix
  # stripped, plus a redirect from the bare prefix so links without the
  # trailing slash still land.
  aggregateAddr = "http://127.0.0.1:${toString cfg.aggregatePort}";
  aggregateRoutes =
    if quickSingle then
      ''
        reverse_proxy 127.0.0.1:${toString resolvedServices.${quickSvcName}.port}
      ''
    else
      lib.concatStringsSep "\n" (
        lib.mapAttrsToList (name: svc: ''
          redir /${svc.pathPrefix} /${svc.pathPrefix}/ 308
          handle_path /${svc.pathPrefix}/* {
            reverse_proxy 127.0.0.1:${toString svc.port}
          }
        '') resolvedServices
      );
in
{
  options.modules.cloudflared = {
    enable = lib.mkEnableOption "Cloudflare Tunnel client (cloudflared)";

    package = lib.mkPackageOption pkgs "cloudflared" { };

    quickTunnel = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Run an account-less, domain-less quick tunnel
        (`cloudflared tunnel --url ...`). Cloudflare assigns an ephemeral
        `*.trycloudflare.com` URL, logged by the unit on start; no
        credentials, no DNS zone and no public IP on our side are involved.
        The URL changes on restart. Set false for a named tunnel, which
        needs a Cloudflare-hosted domain and credentialsFiles.
      '';
    };

    aggregatePort = lib.mkOption {
      type = lib.types.port;
      default = 18090;
      description = ''
        Loopback port of the local Caddy aggregator the quick tunnel points
        at (quick mode with more than one mapped service routes
        /<pathPrefix>/* here; a single service is passed through at root).
        Fleet-wide value, identical on every device. Default 18090 sits in
        the loopback-backend block of vars/ports.nix (18080 onwards), clear
        of the registered Caddy backends.
      '';
    };

    registryHost = lib.mkOption {
      type = lib.types.str;
      example = "idols-ai";
      description = ''
        This machine's row key in myvars.networking.services (the hostsAddr
        key, e.g. `idols-ai`, not the short networking.hostName `ai`). Same
        value the host file passes as its `serviceHost` let binding.
      '';
    };

    credentialsFiles = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = lib.literalExpression ''
        { home = config.age.secrets."cloudflared-home.json".path; }
      '';
      description = ''
        Named-tunnel mode only: tunnel name (or UUID) -> path of the
        deployed agenix secret holding that tunnel's credentials JSON. The
        tunnel set itself is shared; only which tunnels THIS machine joins,
        and where its secrets live, is per-host.
      '';
    };

    enabledServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = builtins.attrNames services;
      description = ''
        Subset of the shared service map this host serves. Defaults to all
        entries; narrow it when a machine only runs some of the origins.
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
        assertion =
          !cfg.quickTunnel
          -> cfg.credentialsFiles != { } && lib.all (s: s ? hostname) (lib.attrValues resolvedServices);
        message = "modules.cloudflared: named-tunnel mode (quickTunnel = false) requires modules.cloudflared.credentialsFiles (tunnel name -> agenix secret path) and a `hostname` on every mapped service.";
      }
      {
        assertion = cfg.quickTunnel -> resolvedServices != { };
        message = "modules.cloudflared: quickTunnel mode needs at least one entry in the shared service map (modules/nixos/base/custom/network/cloudflared.nix) selected by enabledServices.";
      }
      {
        assertion =
          cfg.quickTunnel && !quickSingle -> lib.all (s: s ? pathPrefix) (lib.attrValues resolvedServices);
        message = "modules.cloudflared: quick mode with several mapped services needs a `pathPrefix` on every entry of the shared service map (the Caddy aggregator routes /<pathPrefix>/* to each origin).";
      }
      {
        assertion =
          cfg.quickTunnel || lib.all (t: cfg.credentialsFiles ? ${t}) (builtins.attrNames ingressByTunnel);
        message = "modules.cloudflared: every tunnel used by the shared service map needs a credentialsFiles entry; missing: ${
          lib.concatStringsSep ", " (
            lib.filter (t: !(cfg.credentialsFiles ? ${t})) (builtins.attrNames ingressByTunnel)
          )
        }.";
      }
      {
        assertion = lib.all (name: registry ? ${name} && registry.${name}.hosts ? ${registryHost}) (
          builtins.attrNames resolvedServices
        );
        message = "modules.cloudflared: every mapped service needs a `${registryHost}` row in myvars.networking.services (vars/networking-downstream.nix).";
      }
      {
        # Fleet rule: one service, one port on every device. The registry
        # rows already agree today; this stops a future per-host divergence
        # from silently breaking the shared tunnel mapping.
        assertion = lib.all (
          name:
          let
            ports = lib.mapAttrsToList (_: row: row.port) registry.${name}.hosts;
          in
          lib.all (p: p == builtins.head ports) ports
        ) (builtins.attrNames resolvedServices);
        message = "modules.cloudflared: mapped services must carry the SAME port on every host row in myvars.networking.services; a per-host port divergence breaks the fleet-wide tunnel mapping.";
      }
    ];

    # Named-tunnel mode goes through the upstream module (hardened units,
    # LoadCredential); quick-tunnel mode has no upstream option, so it gets
    # one simple unit here.
    services.cloudflared = lib.mkIf (!cfg.quickTunnel) {
      enable = true;
      inherit (cfg) package certificateFile;
      tunnels = lib.mapAttrs (name: _: {
        credentialsFile = cfg.credentialsFiles.${name};
        ingress = ingressByTunnel.${name} or { };
        # Reject anything the map does not route, instead of proxying a
        # surprise default origin.
        default = "http_status:404";
      }) cfg.credentialsFiles;
    };

    # Quick mode: the local Caddy aggregator is the tunnel's single origin.
    # Port-only vhost over plain HTTP - same pattern as sub-store/homepage,
    # never enters Caddy's ACME machinery. Loopback bind: only cloudflared
    # (and local debugging) can reach it; no firewall hole.
    services.caddy = lib.mkIf cfg.quickTunnel {
      enable = true;
      enableReload = true;
      virtualHosts.${aggregateAddr}.extraConfig = aggregateRoutes;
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
            ExecStart = "${lib.getExe cfg.package} tunnel --no-autoupdate --url ${aggregateAddr}";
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
          name: _:
          lib.nameValuePair "cloudflared-tunnel-${name}" {
            restartTriggers = lib.filter (p: p != null) [
              cfg.credentialsFiles.${name}
              cfg.certificateFile
            ];
          }
        ) cfg.credentialsFiles
      );

    # The CLI stays available for tunnel management (login/create/route/list).
    environment.systemPackages = [ cfg.package ];
  };
}

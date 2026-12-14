# =============================================================
#
# EasyTier - a decentralized P2P VPN
#
# It's open source and free for personal use.
# EasyTier is a simple, decentralized, and cross-platform P2P VPN,
# supporting Linux, macOS, Windows, Android, iOS, etc.
#
# The `services.easytier` NixOS options are searchable via
#   `nixos options services.easytier`
#
# How to use:
#   The EasyTier config itself - network identity plus the relay peer list -
#   lives in the agenix secret `easytier-config` and is passed as
#   `configFile`. Keeping it there means the peer list stays out of this
#   public repository and can be written one URI per `[[peer]]` entry instead
#   of a single long comma-separated `ET_PEERS` line, which systemd's
#   EnvironmentFile cannot wrap.
#
#   Per-host values (hostname, ipv4, listeners) are passed as CLI args, which
#   override the config file:
#     https://easytier.cn/guide/network/config-file.html
#
# Status Data:
#   `journalctl -u easytier-<instance>` shows easytier's logs
#   easytier store its data in /var/lib/easytier
#
# References:
# https://github.com/NixOS/nixpkgs/blob/nixos-unstable/nixos/modules/services/networking/easytier.nix
# https://github.com/EasyTier/EasyTier
#
# =============================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  myvars,
  ...
}:
let
  cfg = config.modules.easytier;
  hostName = config.networking.hostName;
  et = myvars.networking.easytier;
  # The NUR package carries a patch that answers `easytier-cli node config` from
  # `dump_redacted()`. The management RPC portal authenticates by source address
  # only, so without it every local user reads network_secret over loopback.
  easytier = nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.easytier-redacted-config;
in
{
  options.modules.easytier = {
    enable = lib.mkEnableOption "EasyTier decentralized P2P VPN";
  };

  config = lib.mkIf cfg.enable {
    # make the easytier command usable to users
    environment.systemPackages = [ easytier ];

    # enable the easytier service
    services.easytier = {
      enable = true;
      package = easytier;
      instances.main = {
        # Network identity and peers come from the agenix secret, so nothing
        # about the virtual network is baked into the store.
        configFile = config.age.secrets."easytier-config".path;
        # `configFile` overrides `settings`/`extraSettings`, so the values that
        # differ per host go on the command line (CLI args override the file).
        extraArgs = [
          # Give the virtual NIC a recognizable name instead of the default tun0.
          "--dev-name"
          "easytier0"
          "--hostname"
          hostName
          "--ipv4"
          et.instances.${hostName}
          "--listeners"
          "tcp://0.0.0.0:11010"
          "--listeners"
          "udp://0.0.0.0:11010"
          # Try the UDP hole punch before a plain TCP connect to a reachable
          # listener: the connector sorts candidates by this protocol first and
          # returns on the first success, so the default "tcp" never punches.
          "--default-protocol"
          "udp"
        ];
      };
    };
  };
}

# ===============================================================================
#
# ZCode ACP Native - a Rust ACP stdio bridge for a running zcode-server.
#
# Unlike modules.zcode-acp (the Node fork), this bridge never spawns the vendor
# CLI itself. It attaches to a zcode-server (desktop-managed or on-demand) and
# only starts one when the root is not service-owned. No systemd unit is
# created: the on-demand lifecycle is owned by the bridge.
#
# Check
#   zcode-acp-native --version
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.zcode-acp-native;
in
{
  options.modules.zcode-acp-native = {
    enable = lib.mkEnableOption "the native ACP bridge for zcode-server";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default =
        nur-DataEraserC.legacyPackages.${pkgs.stdenv.hostPlatform.system}.zcode-acp-native or null;
      description = "Package providing `zcode-acp-native`.";
    };

    tuiPackage = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.legacyPackages.${pkgs.stdenv.hostPlatform.system}.zcode-acp-tui or null;
      description = ''
        Martty terminal front end for the native bridge. It talks to the same
        zcode-server sessions, so chat and terminal both use Start Plan.
      '';
    };

    cliPackage = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.legacyPackages.${pkgs.stdenv.hostPlatform.system}.zcode-cli or null;
      description = ''
        Vendor CLI wrapper (zcode-cli) used for per-instance login and the
        terminal TUI. The native bridge itself only needs zcode-server; without
        this package `multi-instance zcode-cli N login` has nothing to launch.
      '';
    };

    serverPackage = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.legacyPackages.${pkgs.stdenv.hostPlatform.system}.zcode-server or null;
      description = ''
        Package providing `zcode-server`. Pinned through ZCODE_SERVER_BIN and
        installed alongside the bridge; set to null to resolve it from PATH.
      '';
    };

    serverRoot = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Absolute data root. Null keeps `$HOME/.zcode/server`, which shares
        credentials and sessions with the desktop/TUI. A different root is a
        separate state tree and needs its own credentials.
      '';
    };

    takeOver = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Allow starting an on-demand server in a root that a desktop-managed
        service normally owns. Leave false so the bridge attaches or fails
        clearly instead of fighting the desktop service.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages =
      lib.optional (cfg.package != null) cfg.package
      ++ lib.optional (cfg.serverPackage != null) cfg.serverPackage
      ++ lib.optional (cfg.cliPackage != null) cfg.cliPackage
      ++ lib.optional (cfg.tuiPackage != null) cfg.tuiPackage;

    environment.sessionVariables = lib.mkMerge [
      (lib.mkIf (cfg.serverPackage != null) {
        ZCODE_SERVER_BIN = "${cfg.serverPackage}/bin/zcode-server";
      })
      (lib.mkIf (cfg.serverRoot != null) {
        ZCODE_ACP_SERVER_ROOT = cfg.serverRoot;
      })
      (lib.mkIf cfg.takeOver {
        ZCODE_ACP_TAKE_OVER = "1";
      })
    ];

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.zcode-acp-native.package must be set when the module is enabled.";
      }
    ];
  };
}

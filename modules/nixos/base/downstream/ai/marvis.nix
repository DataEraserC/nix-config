# ===============================================================================
#
# Marvis (马维斯) - Tencent's OS-level personal AI butler.
#
# Linux builds are published only through the Kylin, UOS and deepin app stores
# (package `com.tencent.marvis`); there is no download on marvis.qq.com. The
# derivation therefore lives in nur-DataEraserC and this file only wires it up.
#
# The package option defaults to the NUR build but tolerates it being absent (a
# host on a flake.lock that predates the NUR commit still evaluates), so an
# enabled module without a package is an assertion failure instead of a missing
# attribute. Same shape as the qwenwork module.
#
# State lives in ~/.config/Marvis (Electron userData, holding MarvisData, the
# login store, logs and the single-instance lock); modules.agent-accounts gives
# each account its own copy and a per-instance /etc/machine-id.
#
# Check
#   marvis   (starts the app; there is no --version)
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.marvis;
in
{
  options.modules.marvis = {
    enable = lib.mkEnableOption "Marvis (马维斯), Tencent's OS-level personal AI butler";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.marvis or null;
      description = ''
        Package providing the `marvis` executable. Defaults to the build from
        the DataEraserC NUR; a host may override it to pin a different build.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.marvis.package must be set when the module is enabled (the DataEraserC NUR is not providing `marvis`).";
      }
    ];
  };
}

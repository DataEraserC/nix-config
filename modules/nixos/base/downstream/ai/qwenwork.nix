# ===============================================================================
#
# QwenWork (千问办公) - Alibaba's desktop AI office assistant, Electron.
#
# The derivation lives in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# qwenwork) together with its update script; this file only wires it up.
#
# The package option defaults to the NUR build but tolerates it being absent
# (a host on a flake.lock that predates the NUR commit still evaluates), so an
# enabled module without a package is an assertion failure instead of a missing
# attribute. Same shape as the qoderclicn module.
#
# State lives in two places under $HOME (see the agent-accounts entry):
#   ~/.qwenworkcn           app state root (machine-id, DBs, skills, bins)
#   ~/.config/QwenWorkCN    Electron userData (holds the single-instance lock)
# modules.agent-accounts gives each account its own copy of both.
#
# Check
#   qwenwork   (starts the app; there is no --version)
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.qwenwork;
in
{
  options.modules.qwenwork = {
    enable = lib.mkEnableOption "QwenWork (千问办公), Alibaba's desktop AI office assistant";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.qwenwork or null;
      description = ''
        Package providing the `qwenwork` executable. Defaults to the release
        build from the DataEraserC NUR; a host may override it to pin a
        different build.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.qwenwork.package must be set when the module is enabled (the DataEraserC NUR is not providing `qwenwork`).";
      }
    ];
  };
}

# ===============================================================================
#
# QwenWork (千问办公) - Alibaba's desktop AI office assistant, Electron.
#
# The derivation lives in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# qwenwork) together with its update script; this file only wires it up.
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
  options.modules.qwenwork.enable = lib.mkEnableOption "QwenWork (千问办公), Alibaba's desktop AI office assistant";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.qwenwork
    ];
  };
}

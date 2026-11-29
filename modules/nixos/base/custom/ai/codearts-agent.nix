# ===============================================================================
#
# CodeArts Agent - Huawei Cloud's desktop AI coding IDE, a VS Code fork
# (unfree vendor binary).
#
# The derivation lives in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# codearts-agent) together with its update script; this file only wires it up.
# It is deliberately a separate module from modules.codearts (the terminal
# CLI): the IDE gets its own agent-accounts entry and state-directory key, so
# its accounts share nothing with the CLI's.
#
# State lives in three places, all of them hardcoded under $HOME (verified by
# launching 26.11.200 under Xvfb):
#   ~/.codearts-doer-for-coding  dataFolderName: argv.json and the extensions
#                                directory
#   ~/.config/codearts-agent     Electron user data directory, whose
#                                single-instance lock is named after that path;
#                                the bundled agent kernel's vscode-data
#                                (opencode.db) lives under its globalStorage
#   ~/.codeartsdoer              the kernel's config root (settings, memory,
#                                skills, sub-agents), shared with the terminal
#                                CLI
# The kernel also provisions its OMO plugin into ~/vscode-plugins from a zip
# bundled in the snap extension, so that path is redirected per instance but
# not preserved - it is re-extracted on demand.
#
# Check
#   codearts-agent --version
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.codearts-agent;
in
{
  options.modules.codearts-agent.enable = lib.mkEnableOption "CodeArts Agent, Huawei Cloud's desktop AI coding IDE";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts-agent
    ];
  };
}

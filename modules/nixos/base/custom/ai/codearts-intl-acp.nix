# ===============================================================================
#
# CodeArts ACP international - the international channel of the same terminal
# agent with the `acp` subcommand enabled (unfree vendor binary).
#
# This overlays nur-DataEraserC's codearts-intl package the same way
# modules.codearts-acp overlays codearts: the QP command blacklist is patched
# out and the variant gets its own `codearts-intl-acp` command. The two
# channels authenticate against different regional portals, so a login made
# here never mixes with the CN variant's state.
#
# State lives in ~/.codeartsdoer, like the terminal CLI's; on a tmpfs root,
# modules.agent-accounts preserves it.
#
# Check
#   codearts-intl-acp --version
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.codearts-intl-acp;

  # The sentinel wrapper, same reason as modules.codearts-acp.
  codearts-intl-acp-chat = pkgs.writeShellScriptBin "codearts-intl-acp-chat" ''
    if [ -f "$HOME/.codeartsdoer/cli-data/auth.json" ]; then
      export CODEARTS_CLI_AK=auth-restore CODEARTS_CLI_SK=auth-restore
    fi
    exec ${
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts-intl-acp
    }/bin/codearts-intl-acp "$@"
  '';
in
{
  options.modules.codearts-intl-acp.enable = lib.mkEnableOption "CodeArts ACP international, the international channel of Huawei Cloud's terminal coding agent with the acp subcommand enabled";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts-intl-acp
      codearts-intl-acp-chat
    ];
  };
}

# ===============================================================================
#
# CodeArts ACP - Huawei Cloud's terminal coding agent with the `acp`
# subcommand enabled (unfree vendor binary).
#
# This overlays nur-DataEraserC's codearts package: the same kernel with the
# launcher's QP command blacklist patched out, exposed as its own
# `codearts-acp` command so it can coexist with the unpatched `codearts`.
# It is wired independently of modules.codearts (which keeps the pristine
# upstream launcher) and gets its own agent-accounts state key.
#
# State lives in ~/.codeartsdoer, like the terminal CLI's; on a tmpfs root,
# modules.agent-accounts preserves it.
#
# Check
#   codearts-acp --version
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.codearts-acp;

  # The kernel's `acp` subcommand gates on credentials before its lazy
  # auth.json restore and prints the styled error box to stdout (which
  # corrupts the stdio JSON-RPC stream webmux parses). WebMux's chat view
  # therefore launches this wrapper instead: it seeds sentinel credentials
  # when the TUI login has already written the auth store, and the
  # inference path then restores the real ones from it.
  codearts-acp-chat = pkgs.writeShellScriptBin "codearts-acp-chat" ''
    if [ -f "$HOME/.codeartsdoer/cli-data/auth.json" ]; then
      export CODEARTS_CLI_AK=auth-restore CODEARTS_CLI_SK=auth-restore
    fi
    exec ${
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts-acp
    }/bin/codearts-acp "$@"
  '';
in
{
  options.modules.codearts-acp.enable = lib.mkEnableOption "CodeArts ACP, Huawei Cloud's terminal coding agent with the acp subcommand enabled";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts-acp
      codearts-acp-chat
    ];
  };
}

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
in
{
  options.modules.codearts-acp.enable = lib.mkEnableOption "CodeArts ACP, Huawei Cloud's terminal coding agent with the acp subcommand enabled";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts-acp
    ];
  };
}

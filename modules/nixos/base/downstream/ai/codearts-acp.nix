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
  mylib,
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
      # Chat start: per-session kernel settings plus the sandbox/permission
      # options ACP does not expose (see the webmux agent binding below).
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts-acp-proxy
    ];

    # The multi-instance sandbox binds an empty instance directory over
    # ~/.codeartsdoer, hiding the Home Manager projection of the single-file
    # global rules. Deploy them read-only into the shared injection tree keyed
    # by stateDirectoryKey ("codearts-acp"), so every account reads the same
    # rule file and discovers /etc/agents/downstream/. AGENTS.md needs no
    # alwaysApply frontmatter (that is a CodeBuddy IDE convention).
    environment.etc = lib.mkIf config.modules.multi-instance.enable {
      "${lib.removePrefix "/etc/" config.modules.multi-instance.sharedRoot}/codearts-acp/.codeartsdoer/AGENTS.md".text =
        builtins.readFile (mylib.relativeToRoot "agents/global-rules.md");
    };
  };
}

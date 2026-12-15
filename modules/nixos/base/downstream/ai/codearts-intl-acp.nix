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
  mylib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.codearts-intl-acp;
in
{
  options.modules.codearts-intl-acp.enable = lib.mkEnableOption "CodeArts ACP international, the international channel of Huawei Cloud's terminal coding agent with the acp subcommand enabled";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts-intl-acp
      # Chat start: per-session kernel settings plus the sandbox/permission
      # options ACP does not expose (see the webmux agent binding below).
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts-intl-acp-proxy
    ];

    # Same shared-tree rule injection as modules.codearts-acp, keyed by this
    # variant's own stateDirectoryKey ("codearts-intl-acp"). Each channel keeps
    # its own per-instance store, so its rule file is keyed separately too.
    environment.etc = lib.mkIf config.modules.multi-instance.enable {
      "${lib.removePrefix "/etc/" config.modules.multi-instance.sharedRoot}/codearts-intl-acp/.codeartsdoer/AGENTS.md".text =
        builtins.readFile (mylib.relativeToRoot "agents/global-rules.md");
    };
  };
}

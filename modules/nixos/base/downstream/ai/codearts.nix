# ===============================================================================
#
# CodeArts - Huawei Cloud's terminal coding agent (unfree vendor binary).
#
# The derivation lives in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# codearts) together with its update script; this file only wires it up.
#
# State lives in ~/.codeartsdoer (settings, opencode.db, permission storage,
# generative-ui); on a tmpfs root, modules.agent-accounts preserves it.
# ~/.codebase-cli is deliberately left out - it is a
# self-updating CLI cache the tool re-downloads on demand.
#
# Check
#   codearts --version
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
  cfg = config.modules.codearts;
in
{
  options.modules.codearts.enable = lib.mkEnableOption "CodeArts, Huawei Cloud's terminal coding agent";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.codearts
    ];

    # Same shared-tree rule injection as modules.codearts-acp, keyed by this
    # app's stateDirectoryKey ("codearts"). The pure CLI reads the same
    # ~/.codeartsdoer/AGENTS.md, so a multi-instance sandbox must inject it too.
    environment.etc = lib.mkIf config.modules.multi-instance.enable {
      "${lib.removePrefix "/etc/" config.modules.multi-instance.sharedRoot}/codearts/.codeartsdoer/AGENTS.md".text =
        builtins.readFile (mylib.relativeToRoot "agents/global-rules.md");
    };
  };
}

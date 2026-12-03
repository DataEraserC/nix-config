# ===============================================================================
#
# agents-downstream - data module for the fork-only agent rules.
#
# Registers the rules kept in ./rules as entries of the `modules.agent-docs`
# generator (modules/nixos/base/custom/agents/). This module holds only data and
# metadata; generation and installation belong to the generator. Enabling this
# module without the generator warns instead of deploying anything.
# ===============================================================================
{
  config,
  lib,
  ...
}:
let
  cfg = config.modules.agent-docs-downstream;
in
{
  options.modules.agent-docs-downstream = {
    enable = lib.mkEnableOption "registration of the fork-only downstream agent rules" // {
      default = true;
    };
  };

  config = lib.mkIf cfg.enable {
    modules.agent-docs.entries = {
      # Root node: body becomes the header of the generated root index.md.
      ".".body = ''
        Fork-specific rules that upstream `ryan4yin/nix-config` does not carry. The single-file
        global rules (`agents/global-rules.md`, projected to every agent) point here.

        Read this index first, then open only the category files relevant to your task. The tree is
        split for lazy loading: do not load everything up front.
      '';
      "git-delivery" = {
        summary = "commit attribution (`Assisted-by:`).";
      };
      "git-delivery/assisted-by.md" = {
        summary = "AI contribution attribution — the `Assisted-by:` trailer's identity, model, and preservation on amend/rebase.";
        body = ./rules/git-delivery/assisted-by.md;
      };
      "workspace" = {
        summary = "concurrent edits and worktrees.";
      };
      "workspace/concurrent-edits.md" = {
        summary = "prefer worktrees when multiple agents edit the same repository.";
        body = ./rules/workspace/concurrent-edits.md;
      };
    };

    warnings = lib.optional (!config.modules.agent-docs.enable) (
      "modules.agent-docs-downstream is enabled and registered the fork-only rules, "
      + "but modules.agent-docs.enable is false: nothing is generated or installed."
    );
  };
}

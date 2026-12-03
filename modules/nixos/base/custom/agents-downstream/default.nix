# ===============================================================================
#
# agents-downstream - data module for the fork-only agent rules.
#
# Registers the rules kept in ./rules as entries of the `modules.agent-docs`
# generator (modules/nixos/base/custom/agents/) under the `downstream/`
# namespace, keeping the historical /etc/agents/downstream/ path. This module
# holds only data and metadata; generation and installation belong to the
# generator. Enabling this module without the generator warns instead of
# deploying anything.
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
      "downstream" = {
        summary = "fork-specific rules and tool documentation (DataEraserC); read its index first, load categories lazily.";
        # Directory body becomes the header of downstream/index.md.
        body = ''
          Fork-specific rules and tool documentation that upstream `ryan4yin/nix-config` does not
          carry. The single-file global rules (`agents/global-rules.md`, projected to every agent)
          point here.

          Read this index first, then open only the category files relevant to your task. The tree is
          split for lazy loading: do not load everything up front.
        '';
      };
      "downstream/git-delivery" = {
        summary = "commit attribution (`Assisted-by:`).";
      };
      "downstream/git-delivery/assisted-by.md" = {
        summary = "AI contribution attribution — the `Assisted-by:` trailer's identity, model, and preservation on amend/rebase.";
        body = ./rules/git-delivery/assisted-by.md;
      };
      "downstream/workspace" = {
        summary = "concurrent edits and worktrees.";
      };
      "downstream/workspace/concurrent-edits.md" = {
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

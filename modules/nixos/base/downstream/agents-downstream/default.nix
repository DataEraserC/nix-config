# ===============================================================================
#
# agents-downstream - data module for the fork-only agent rules and tool docs.
#
# Registers the rules kept in ./rules as entries of the `modules.docs-trees`
# generator (modules/nixos/base/downstream/agents/) in the `downstream` tree,
# keeping the historical /etc/agents/downstream/ path and its single shared
# index. Rules are collected under downstream/rules/, tool documentation
# (registered by other fork modules, e.g. office-tools, notify-me) under
# downstream/tools/. This module holds only data and metadata; generation,
# installation, and the generator-disabled warning belong to the generator.
# ===============================================================================
{
  config,
  lib,
  ...
}:
let
  cfg = config.modules.docs-trees-downstream;
in
{
  options.modules.docs-trees-downstream = {
    enable = lib.mkEnableOption "registration of the fork-only downstream agent rules";
  };

  config = lib.mkIf cfg.enable {
    modules.docs-trees.trees.downstream = {
      targets = [ "/etc/agents/downstream" ];
      entries = {
        "." = {
          summary = "fork-specific rules and tool documentation (DataEraserC); read its index first, load categories lazily.";
          # Root body becomes the header of downstream/index.md: the one
          # shared index for both categories.
          body = ''
            Fork-specific rules and tool documentation that upstream `ryan4yin/nix-config` does not
            carry. The single-file global rules (`agents/global-rules.md`, projected to every agent)
            point here.

            Categories: `rules/` (fork working rules) and `tools/` (fork-provided toolchains).
            Read this index first, then open only the category files relevant to your task. The tree
            is split for lazy loading: do not load everything up front.
          '';
        };
        "rules" = {
          summary = "fork working rules (git delivery, secrets location, workspace discipline).";
        };
        "rules/git-delivery" = {
          summary = "commit attribution (`Assisted-by:`).";
        };
        "rules/git-delivery/assisted-by.md" = {
          summary = "AI contribution attribution — the `Assisted-by:` trailer's identity, model, and preservation on amend/rebase.";
          body = ./rules/git-delivery/assisted-by.md;
        };
        "rules/nix-secrets" = {
          summary = "where the downstream private nix-secrets checkout and its public keys live.";
        };
        "rules/nix-secrets/location.md" = {
          summary = "locate the private secrets checkout via the mysecrets input instead of upstream's ~/codes/nix-secrets.";
          body = ./rules/nix-secrets/location.md;
        };
        "rules/workspace" = {
          summary = "workspace discipline: concurrent edits, worktrees, and /tmp isolation.";
        };
        "rules/workspace/concurrent-edits.md" = {
          summary = "prefer worktrees when multiple agents edit the same repository.";
          body = ./rules/workspace/concurrent-edits.md;
        };
        "rules/workspace/tmp-isolation.md" = {
          summary = "/tmp is fully isolated and non-persistent; never store deliverables or anything needing persistence there.";
          body = ./rules/workspace/tmp-isolation.md;
        };
      };
    };
  };
}

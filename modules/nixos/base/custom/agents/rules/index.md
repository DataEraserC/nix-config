# Downstream agent rules (DataEraserC fork)

Fork-specific rules that upstream `ryan4yin/nix-config` does not carry. The single-file global rules
(`agents/global-rules.md`, projected to every agent) point here. The rules are deployed by the NixOS
module at `modules/nixos/base/custom/agents/` to `/etc/agents/downstream/`.

**Read this index first, then open only the category files relevant to your task.** The tree is
split for lazy loading: do not load everything up front.

## Categories

- [Git delivery](git-delivery/index.md): commit attribution (`Assisted-by:`).
- [Workspace](workspace/index.md): concurrent edits and worktrees.

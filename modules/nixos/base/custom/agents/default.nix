{ ... }: {
  # Fork-only agent rules are a tree so agents load only the category files they
  # need. The single-file global rules (agents/global-rules.md, projected by
  # home/base/tui/agents/rules.nix) point at the deployed index; nothing here
  # overrides or duplicates upstream's single-file rules.
  environment.etc."agents/downstream".source = ./rules;
}

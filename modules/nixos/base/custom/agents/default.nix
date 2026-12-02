{
  config,
  lib,
  mylib,
  ...
}:
let
  sharedRel = lib.removePrefix "/etc/" config.modules.multi-instance.sharedRoot;
in
{
  # Fork-only agent rules are a tree so agents load only the category files they
  # need. The single-file global rules (agents/global-rules.md, projected by
  # home/base/tui/agents/rules.nix) point at the deployed index; nothing here
  # overrides or duplicates upstream's single-file rules.
  environment.etc."agents/downstream".source = ./rules;

  # That single-file pointer must also be visible inside multi-instance
  # sandboxes: codebuddy-acp binds an empty instance directory over ~/.codebuddy,
  # hiding the home-manager projection. Deploy it into the shared injection tree
  # keyed by stateDirectoryKey ("codebuddy", not the CLI alias), so every account
  # and alias reads the same rule file and discovers /etc/agents/downstream/.
  environment.etc."${sharedRel}/codebuddy/.codebuddy/CODEBUDDY.md".source =
    mylib.relativeToRoot "agents/global-rules.md";
}

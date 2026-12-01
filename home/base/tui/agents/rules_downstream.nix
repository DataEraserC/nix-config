{
  config,
  ...
}:
let
  # rules.nix projects agents/global-rules.md into codex/pi/dsh/opencode, but not
  # CodeBuddy. CodeBuddy reads user memory from ~/.codebuddy/CODEBUDDY.md (full
  # text) and user rules from ~/.codebuddy/rules/*.md (frontmatter-gated). This
  # downstream module fills the gap without editing the upstream rules.nix, to
  # keep merges with ryan4yin/nix-config conflict-free.
  rules = "${config.home.homeDirectory}/nix-config/agents/global-rules.md";

  # Fork-specific AI contribution attribution. It lives in a downstream file
  # upstream does not carry (agents/evals/global-rules_downstream.md), so
  # project it separately with alwaysApply so it is in every CodeBuddy session.
  downstreamRules = builtins.readFile ../../../../agents/evals/global-rules_downstream.md;
in
{
  home.file = {
    ".codebuddy/CODEBUDDY.md".source = config.lib.file.mkOutOfStoreSymlink rules;
    ".codebuddy/rules/downstream.md".text = ''
      ---
      description: DataEraserC fork rules (AI contribution attribution)
      alwaysApply: true
      ---

      ${downstreamRules}
    '';
  };
}

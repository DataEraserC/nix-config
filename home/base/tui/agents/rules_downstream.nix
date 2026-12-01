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
  # upstream does not carry (agents/global-rules_downstream.md), so project it
  # separately with alwaysApply so it is in every CodeBuddy session.
  downstreamPath = "${config.home.homeDirectory}/nix-config/agents/global-rules_downstream.md";
  downstreamRules = builtins.readFile ../../../../agents/global-rules_downstream.md;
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

    # dsh loads every entry in instructionFileCandidates (default
    # ["AGENTS.md","CLAUDE.md"]) rather than the first match, so the fork rule
    # rides the CLAUDE.md slot in both scopes dsh reads while AGENTS.md keeps
    # carrying global-rules.md — no settings.yaml edit needed.
    ".dsh/CLAUDE.md".source = config.lib.file.mkOutOfStoreSymlink downstreamPath;
    ".agents/CLAUDE.md".source = config.lib.file.mkOutOfStoreSymlink downstreamPath;
  };

  # opencode reads extra instruction files listed in opencode.json's
  # `instructions`; project the downstream rule to a stable path it points at.
  xdg.configFile."opencode/rules/global-rules_downstream.md".source =
    config.lib.file.mkOutOfStoreSymlink downstreamPath;
}

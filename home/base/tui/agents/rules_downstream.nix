{ config, ... }:
let
  # rules.nix projects agents/global-rules.md into codex/pi/dsh/opencode, but not
  # into CodeBuddy. CodeBuddy reads user memory from ~/.codebuddy/CODEBUDDY.md,
  # so give it the same single-file global rules every other agent gets.
  #
  # Fork-specific rules are NOT projected here: agents discover them through the
  # one reference paragraph in global-rules.md pointing at /etc/agents/downstream/
  # (deployed by modules/nixos/base/custom/agents/). That keeps upstream's single
  # file the only always-loaded rule file and avoids the two-file loading hacks.
  rules = "${config.home.homeDirectory}/nix-config/agents/global-rules.md";
in
{
  home.file.".codebuddy/CODEBUDDY.md".source = config.lib.file.mkOutOfStoreSymlink rules;
}

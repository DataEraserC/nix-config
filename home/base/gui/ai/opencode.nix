{
  config,
  mylib,
  ...
}:
{
  # Global opencode config, symlinked from `opencode.json` in this directory
  # into `~/.config/opencode/opencode.json` so it applies on every host. The
  # file declares no providers on purpose: opencode runs on its built-in
  # models, and every external endpoint of this flake is reached through
  # new-api (see home/base/gui/ai/pi-coding-agent.nix) instead of being wired
  # into each agent separately.
  xdg.configFile."opencode/opencode.json" = {
    source = mylib.mklinkRelativeToRoot config "home/base/gui/ai/opencode.json";
  };
}

# Downstream-only yazi overrides, kept out of upstream `yazi.nix` to avoid
# merge conflicts. Yazi's built-in `edit` opener is `${EDITOR:-vi}`; `sudo`
# resets the environment, so `sudo yazi` loses `$EDITOR` and falls back to
# `vi`, which NixOS does not ship (only `hx` and `nvim` are installed) -
# `sh: line 1: vi: command not found` on both idols-ai and wsl-work. Helix is
# the repo's default editor (`modules/base/packages.nix`) and its wrapper is in
# the system profile, so root can reach it too.
{
  programs.yazi.settings.opener.edit = [
    {
      run = "\${EDITOR:-hx} %s";
      desc = "$EDITOR";
      for = "unix";
      block = true;
    }
  ];
}

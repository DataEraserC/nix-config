# Downstream-only yazi overrides, kept out of upstream `yazi.nix` to avoid
# merge conflicts. Yazi's built-in `edit` opener is `${EDITOR:-vi}`; when
# $EDITOR is unset (a service or any stripped environment) it tries `vi`,
# which NixOS does not install. Fall back to Helix, the repo's default editor
# (`modules/base/packages.nix`). This file only covers the user's config:
# `sudo yazi` reads /root/.config/yazi, so its fix is the PAM session env and
# sudo env_keep in `modules/nixos/base/editor-env_downstream.nix`.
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

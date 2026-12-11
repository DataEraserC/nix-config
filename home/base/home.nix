{ myvars, ... }:
{
  imports = [
    ./mutableSources.nix
    ./outOfStoreSymlink.nix
    # Downstream-only modules, one `modules.<name>.enable` per feature; the
    # counterpart of modules/nixos/base/downstream.
    ./downstream
  ];
  # Home Manager needs a bit of information about you and the
  # paths it should manage.
  home = {
    inherit (myvars) username;

    # This value determines the Home Manager release that your
    # configuration is compatible with. This helps avoid breakage
    # when a new Home Manager release introduces backwards
    # incompatible changes.
    #
    # You can update Home Manager without changing this value. See
    # the Home Manager release notes for a list of state version
    # changes in each release.
    stateVersion = "26.05";
  };
}

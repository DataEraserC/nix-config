# Downstream gaming packages, out of the upstream home/linux/gui/base/gaming.nix
# so that file stays byte-identical. Gated on the same downstream flag the
# NixOS-side gaming-stack module uses (the option is defined in both module
# trees), so one host flag switches both halves. The package set is Linux-only;
# the module is evaluated on macOS too but its config is lazy behind `enable`.
{
  config,
  pkgs,
  suyu,
  lib,
  ...
}:
with lib;
let
  cfg = config.modules.gaming-stack;
in
{
  options.modules.gaming-stack = {
    enable = mkEnableOption "the downstream gaming stack (home side)";
  };

  config = mkIf cfg.enable {
    home.packages = with pkgs; [
      # mangohud comes from the upstream home gaming.nix (active via
      # modules.desktop.gaming.enable)

      # Script to install various redistributable runtime libraries in Wine.
      winetricks
      # https://github.com/Open-Wine-Components/umu-launcher
      # a unified launcher for Windows games on Linux
      umu-launcher

      # Sed-like editor for binary files
      # required by some games to fix problems
      bbe

      # a GUI game launcher for Steam/GoG/Epic
      bottles

      # Wine related
      protonup-qt
      wineWow64Packages.waylandFull

      # Switch related
      suyu.packages.${pkgs.system}.suyu # Switch games
      ryubing # Switch games

      # Steam related
      steamcmd # steam command line

      # Ons related
      onscripter

    ];
  };
}

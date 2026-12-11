# Everything the fork adds to the idols-ai home, kept out of
# home/hosts/linux/idols-ai.nix so that file stays a thin upstream delta.
{
  config,
  lib,
  mylib,
  ...
}:
let
  cfgNiri = config.modules.desktop.niri;
  cfgGnomeWayland = config.modules.desktop.gnome-wayland;
in
{
  imports = [ ./jetbrains.nix ];

  # pi: the local new-api provider, plus magpie as the second provider. This is
  # the only host that runs `modules.magpie` (services.magpie in
  # vars/networking-downstream.nix); the other two pi hosts only enable the
  # base module.
  modules.pi-coding-agent.enable = true;
  modules.pi-coding-agent.magpie.enable = true;

  # 暂时切回 fcitx5；取消注释即可重新启用 cyime（仅 GNOME Wayland 变体）。
  # modules.desktop.cyime.enable = lib.mkIf cfgGnomeWayland.enable true;
  # modules.cyime-ice.enable = lib.mkIf cfgGnomeWayland.enable true;

  # This machine's own SSH identity: idols-ai_id_ed25519 with its RSA sibling.
  # The .pub files are installed by home/base/tui/ssh.nix on every device.
  programs.ssh.settings = {
    "*".IdentityFile = map (name: "${config.home.homeDirectory}/.ssh/${name}") [
      "idols-ai_id_ed25519"
      "idols-ai_id_rsa"
    ];
    "github.com".identityFile = "${config.home.homeDirectory}/.ssh/idols-ai_id_ed25519";
  };

  modules.gaming-stack.enable = true;

  # PC: keep the screen on longer than on the laptop. The downstream variant
  # (Noctalia lock + niri power-off listeners) is selected for the niri variants.
  modules.desktop.hypridle = {
    # Niri requires this module, and this module requires Niri to provide functionality.
    enable = cfgNiri.enable;
    implementation = "downstream";
    keyboardDevice = "platform::kbd_backlight";
    keyboardBacklightTimeout = 180;
    screenOffTimeout = 120;
    lockTimeout = 600;
  };

  programs.jetbrains.enable = true;

  xdg.configFile."monitors.xml" = lib.mkIf cfgGnomeWayland.enable {
    source = mylib.mklinkRelativeToRoot config "hosts/idols-ai/monitors.xml";
  };
}

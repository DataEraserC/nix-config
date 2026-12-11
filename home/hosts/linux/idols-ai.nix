{
  config,
  ...
}:
let
  mkSymlink = config.lib.file.mkOutOfStoreSymlink;
in
{
  imports = [
    ../../linux/gui.nix
    # Downstream-only settings (pi providers, SSH identity, gaming, hypridle,
    # monitors). Kept in its own file so this one stays close to upstream.
    ./idols-ai-downstream.nix
  ];

  modules.desktop.vinput.enable = true;

  # We set this in outputs
  # modules.desktop.gaming.enable = true;
  # modules.desktop.niri.enable = true;

  programs.zed-editor.userSettings = {
    ui_font_size = 18.0;
    buffer_font_size = 17.0;
    agent_ui_font_size = 18.0;
    agent_buffer_font_size = 17.0;
  };

  xdg.configFile."niri/niri-hardware.kdl".source =
    mkSymlink "${config.home.homeDirectory}/nix-config/hosts/idols-ai/niri-hardware.kdl";

  # Keep Noctalia's network widgets on the physical uplink, not the Mihomo TUN
  # (the interface name is in ./idols-ai/noctalia.toml and `hostsAddr.ai.iface`).
  xdg.configFile."noctalia/host-ai.toml".source = ./idols-ai/noctalia.toml;

  # The desktop speakers are already loud, so use the broadcast-standard -23 dB.
  services.easyeffects.extraPresets."loudness-normalization".output."autogain#0".target = -23.0;
}

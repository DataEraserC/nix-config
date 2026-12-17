{ pkgs, ... }:
# `wslg-restart`: recover WSLg's Wayland/X11 sockets without `wsl --shutdown`.
#
# WSLg's Weston and Xwayland live in the system distro, so when one of them dies
# (most often after Windows sleep) the borrowed socket files stay behind with no
# listener and every GUI client gets ECONNREFUSED until the whole distro is
# restarted. This command detects that state and asks WSLGd to restart Weston
# through `wsl.exe --system`, which leaves this distro's processes running.
#
# The logic lives in a standalone script so editors can lint it in bash; see its
# header for the recovery sequence, its limits, and the Windows-side fallbacks.
{
  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "wslg-restart";
      runtimeInputs = with pkgs; [
        coreutils # sleep, timeout
        socat # connect(2) probe: ECONNREFUSED while a socket file has no listener
      ];
      text = builtins.readFile ./wslg-restart.sh;
    })
  ];
}

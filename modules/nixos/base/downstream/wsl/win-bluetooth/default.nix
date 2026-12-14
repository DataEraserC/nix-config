# =============================================================================
#
# `win-bluetooth on|off|toggle|status`: switch the Windows 11 Bluetooth radio from
# this WSL distro through PowerShell 5.1 + the WinRT Radio API. This is the
# same toggle as the Quick Settings button; it never disables the adapter.
#
# The PowerShell payload is ./win-bluetooth.ps1 installed in the Nix store,
# and the wrapper is ./win-bluetooth.sh. The wrapper converts the store path
# with `wslpath -w` before calling powershell.exe, and sources the existing
# `wsl-path-fix` snippet (home/linux/wsl) so SSH sessions, whose PATH lacks
# the Windows interop directories, still find powershell.exe.
#
# Enabled on the WSL hosts via hosts/<host>/downstream.nix:
#   modules.win-bluetooth.enable = true;
#
# =============================================================================
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.win-bluetooth;

  # Same file the interactive bash/fish/nushell shells load; sourcing it only
  # defines the wsl-path-fix function.
  wslPathFix = ../../../../../../home/linux/wsl/wsl-path-fix.sh;

  ps1 = pkgs.writeTextFile {
    name = "win-bluetooth.ps1";
    text = builtins.readFile ./win-bluetooth.ps1;
  };

  # Store paths are build-time constants; substitute them explicitly so the
  # shell file stays plain bash with no Nix interpolation inside.
  script = pkgs.replaceVars ./win-bluetooth.sh {
    ps1 = "${ps1}";
    wslPathFix = "${wslPathFix}";
  };
in
{
  options.modules.win-bluetooth.enable = lib.mkEnableOption ''
    switch the Windows 11 Bluetooth radio from WSL via PowerShell 5.1 and the
    WinRT Radio API
  '';

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = "win-bluetooth";
        text = builtins.readFile script;
      })
    ];
  };
}

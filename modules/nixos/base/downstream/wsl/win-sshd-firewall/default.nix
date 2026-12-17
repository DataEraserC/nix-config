# =============================================================================
#
# `win-sshd-firewall`: allow this WSL distro to reach Windows sshd (TCP 22).
#
# Windows Firewall blocks it because the built-in `OpenSSH-Server-In-TCP` rule
# only matches the Private profile, while WLAN is on Domain and the WSL
# vEthernet adapter has no connection profile (treated as Public); the Hyper-V
# firewall layer does not apply to NAT-mode WSL traffic. Instead of changing
# either system setting, this module owns one narrow rule:
# `OpenSSH-WSL-In-TCP` allows TCP 22 to sshd.exe from the current WSL subnet,
# read from the Windows-side vEthernet (WSL*) address on every run so a subnet
# change is followed automatically.
#
# Creating a rule needs an elevated Windows token, which WSL processes lack.
# The `win-sshd-firewall` command checks read-only first and only when the rule
# is missing or stale raises a UAC prompt on the Windows desktop. A systemd
# timer runs the same command `delay` after WSL starts; the rule persists on
# Windows, so the prompt appears only when it is needed.
#
# Enabled on the WSL hosts via hosts/<host>/downstream.nix:
#   modules.win-sshd-firewall.enable = true;
#
# =============================================================================
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.win-sshd-firewall;

  ps1 = pkgs.writeText "win-sshd-firewall.ps1" (builtins.readFile ./win-sshd-firewall.ps1);

  winSshdFirewall = pkgs.writeShellApplication {
    name = "win-sshd-firewall";
    text = builtins.readFile (
      pkgs.replaceVars ./win-sshd-firewall.sh {
        ps1 = "${ps1}";
      }
    );
  };
in
{
  options.modules.win-sshd-firewall = {
    enable = lib.mkEnableOption "the Windows firewall rule allowing this WSL distro to reach sshd";
    delay = lib.mkOption {
      type = lib.types.str;
      default = "60s";
      description = "How long after WSL starts the first rule check runs.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ winSshdFirewall ];

    systemd.services.win-sshd-firewall = {
      description = "Upsert the Windows firewall rule that lets WSL reach Windows sshd";
      unitConfig.ConditionPathExists = "/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${winSshdFirewall}/bin/win-sshd-firewall";
      };
    };

    systemd.timers.win-sshd-firewall = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnBootSec = cfg.delay;
    };
  };
}

#!/usr/bin/env bash
# =============================================================================
#
# win-sshd-firewall: upsert the Windows firewall rule that lets this WSL
# distro reach Windows sshd (TCP 22) from the WSL subnet only.
#
# Usage: win-sshd-firewall
#
# The PowerShell payload is a Nix store path (@ps1@). It runs read-only first;
# only when the rule is missing or stale does this command raise a UAC prompt
# on the Windows desktop to run that same path elevated. Cancelling the prompt
# leaves the rule unchanged and the command fails.
#
# /bin/wslpath is NixOS-WSL's /init symlink and powershell.exe is called by
# absolute path, so the service variant works without the Windows interop
# entries in PATH.
#
# =============================================================================

ps1="@ps1@"
powershell="/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"

if [ ! -x "$powershell" ]; then
	echo "win-sshd-firewall: $powershell not found; run inside WSL with Windows interop enabled" >&2
	exit 1
fi

if [ -x /bin/wslpath ]; then
	wslpath="/bin/wslpath"
elif command -v wslpath >/dev/null 2>&1; then
	wslpath="$(command -v wslpath)"
else
	echo "win-sshd-firewall: wslpath not found; Windows interop is incomplete" >&2
	exit 1
fi

ps1_win="$("$wslpath" -w "$ps1")"

check() {
	"$powershell" -NoProfile -ExecutionPolicy Bypass -File "$ps1_win" -Check
}

if check; then
	exit 0
fi

echo "win-sshd-firewall: requesting UAC elevation on the Windows desktop" >&2
"$powershell" -NoProfile -Command "Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File','\"$ps1_win\"')"

if check; then
	exit 0
fi

echo "win-sshd-firewall: rule still missing or stale after elevation" >&2
exit 1

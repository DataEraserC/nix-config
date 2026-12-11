#!/usr/bin/env bash
# =============================================================================
#
# bluetooth: control the Windows 11 Bluetooth radio (the Quick Settings
# toggle) from this WSL distro through PowerShell 5.1 + the WinRT Radio API.
#
# Usage: bluetooth [on|off|toggle|status]   (default: status)
#
# The PowerShell payload is a Nix store path (@ps1@). Windows PowerShell
# cannot open a Linux path, so `wslpath -w` converts it to the matching
# \\wsl.localhost path before the call. The wrapper execs powershell.exe, so
# its exit code (1 on a failed WinRT call) is returned to the caller.
#
# sshd starts WSL shells with a minimal PATH that has no /mnt/c interop
# entries, so powershell.exe is missing over SSH. The interactive shells
# already fix this with wsl-path-fix; source that same snippet instead of
# carrying a second copy of the PATH logic. It only defines the function.
#
# =============================================================================

# shellcheck source=/dev/null
. "@wslPathFix@"

if ! command -v powershell.exe >/dev/null 2>&1; then
  wsl-path-fix || true
fi

if ! command -v powershell.exe >/dev/null 2>&1; then
  echo "bluetooth: powershell.exe not found; run inside WSL with Windows interop enabled" >&2
  exit 1
fi

if ! command -v wslpath >/dev/null 2>&1; then
  echo "bluetooth: wslpath not found; Windows interop is incomplete" >&2
  exit 1
fi

exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "@ps1@")" "$@"

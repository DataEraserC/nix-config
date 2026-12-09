#!/usr/bin/env bash
# Diagnose and recover WSLg's display sockets without restarting the distro.
#
# WSLg runs Weston (Wayland) and Xwayland in a separate system distro; this
# distro only borrows their sockets (/run/user/$UID/wayland-0,
# /tmp/.X11-unix/X0). After Windows sleep or hibernation, or when Weston
# crashes, the socket files stay behind while nothing listens on them:
# connect(2) returns ECONNREFUSED, every GUI client fails, and the state
# survives until the system distro restarts. `wsl --shutdown` does that, at the
# price of killing every process in this distro.
#
# Instead, this asks WSLGd to restart Weston:
#   wsl.exe --user root --system --exec bash -c 'pkill weston; umount /tmp/.X11-unix/X0'
# WSLGd respawns Weston and the borrowed sockets listen again. If WSLGd has
# already given up (it stops respawning after ~10 s of crash-looping), or the
# RDP session to Windows is wedged rather than Weston dead, this cannot help;
# see the fallback it prints, which ends at `wsl --shutdown`.
#
# A missing socket is a different fault: WSL's init creates the links into
# /mnt/wslg at distro start, so a missing link means this distro's view of WSLg
# is stale and only a distro restart (or WSL init re-running) recreates it.
#
# Before restarting it copies WSLg's logs to /var/tmp/wslg-failure-<time>:
# weston.log and wlog.log are truncated whenever Weston starts again, so they
# describe the failure only until the recovery begins.
#
# Usage
#   wslg-restart           # report; restart Weston when a socket is dead
#   wslg-restart --check   # report only, exit 1 when a socket is dead
set -euo pipefail

wsl_exe=/mnt/c/Windows/System32/wsl.exe
runtime_dir=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
# WSLg's X server is always display 0, whatever DISPLAY says elsewhere.
wayland_socket=$runtime_dir/${WAYLAND_DISPLAY:-wayland-0}
x11_socket=/tmp/.X11-unix/X0

usage() {
  cat <<'EOF'
usage: wslg-restart [--check]

Report WSLg's Wayland and X11 sockets and, unless --check is given, restart
Weston through the system distro when a socket exists without a listener.
EOF
}

# A socket file can exist with no listener, so the file is not the test: `ss`
# lists only sockets that are listening, i.e. ones a client can connect to.
listening() {
  ss -xlH | grep -Fq -- " $1 "
}

check_mode=0
case "${1:-}" in
  "") ;;
  --check) check_mode=1 ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    echo "wslg-restart: unknown argument: $1" >&2
    usage >&2
    exit 2
    ;;
esac

if [ ! -d /mnt/wslg ]; then
  echo "wslg-restart: /mnt/wslg is missing; this is not a WSLg-enabled WSL2 distro." >&2
  exit 2
fi

dead=0
missing=0
for entry in "wayland:$wayland_socket" "x11:$x11_socket"; do
  label=${entry%%:*}
  path=${entry#*:}
  if [ ! -e "$path" ] && [ ! -L "$path" ]; then
    printf '%-8s %s: missing (WSL init did not link it into this distro)\n' "$label" "$path"
    missing=1
  elif [ ! -e "$path" ]; then
    # WSLg links the socket into this distro, so a dangling link means Weston
    # removed its socket: the server is gone, not merely unreachable.
    printf '%-8s %s: dangling link (Weston has removed its socket)\n' "$label" "$path"
    dead=1
  elif listening "$path"; then
    printf '%-8s %s: listening\n' "$label" "$path"
  else
    printf '%-8s %s: dead (no listener; clients get ECONNREFUSED)\n' "$label" "$path"
    dead=1
  fi
done

if [ "$dead" -eq 0 ] && [ "$missing" -eq 0 ]; then
  echo "wslg-restart: WSLg sockets are live; nothing to do."
  exit 0
fi

if [ "$check_mode" -eq 1 ]; then
  echo "wslg-restart: WSLg is unhealthy; rerun without --check to restart Weston." >&2
  exit 1
fi

# Weston can be perfectly healthy and still not be reachable through a link
# WSL init never created; restarting it would only interrupt a working session.
if [ "$dead" -eq 0 ]; then
  echo "wslg-restart: only the link is missing; recreate it from the running WSLg:" >&2
  echo "  ln -s /mnt/wslg/runtime-dir/wayland-0* \"$runtime_dir/\"" >&2
  echo "  ln -s /mnt/wslg/.X11-unix/X0 /tmp/.X11-unix/X0" >&2
  exit 1
fi

# Weston's log is opened with O_TRUNC on every start, so the failure record is
# gone as soon as WSLGd respawns it. Keep the four files WSLg writes and tell the
# user where they went; an unwritable /var/tmp must not block the recovery.
snapshot_logs() {
  local dir f saved=0
  dir=/var/tmp/wslg-failure-$(date +%Y%m%dT%H%M%S)
  if ! mkdir -p "$dir"; then
    echo "wslg-restart: cannot create $dir; continuing without a log snapshot." >&2
    return 0
  fi
  for f in weston.log wlog.log stderr.log versions.txt; do
    if [ -f "/mnt/wslg/$f" ]; then
      cp -- "/mnt/wslg/$f" "$dir/" 2>/dev/null && saved=1
    fi
  done
  if [ "$saved" -eq 1 ]; then
    echo "wslg-restart: saved WSLg logs to $dir"
  else
    rmdir "$dir" 2>/dev/null || true
    echo "wslg-restart: /mnt/wslg holds no logs to save." >&2
  fi
}

if [ ! -x "$wsl_exe" ]; then
  echo "wslg-restart: $wsl_exe not found; run this inside a WSL distro with interop enabled." >&2
  exit 1
fi

# Both steps run in the system distro, where Weston and Xwayland live. `umount`
# clears the mounted Xwayland socket, which otherwise keeps the dead inode and
# leaves X11 clients refused after Weston is back; a failed umount is not fatal
# because the mount's presence varies with the WSLg version.
snapshot_logs
echo "wslg-restart: asking WSLGd to restart Weston ..."
if ! "$wsl_exe" --user root --system --exec bash -c \
  'pkill weston; umount /tmp/.X11-unix/X0 2>/dev/null || true'; then
  echo "wslg-restart: wsl.exe --system failed, see its output above." >&2
  exit 1
fi

# WSLGd respawns Weston right away; 15 s covers a slow first frame on a
# sleeping GPU and still ends before the user gives up.
for ((i = 0; i < 30; i++)); do
  if listening "$wayland_socket"; then
    echo "wslg-restart: Weston is back; $wayland_socket is listening."
    exit 0
  fi
  sleep 0.5
done

cat >&2 <<'EOF'
wslg-restart: Weston did not come back. WSLGd stops respawning it after about
10 seconds of crash-looping, so the rest happens on the Windows side:

  1. Enable the WSLg zap key once, in PowerShell:
       notepad.exe $Env:USERPROFILE\.wslgconfig
     with:
       [system-distro-env]
       WESTON_RDPRAIL_SHELL_ALLOW_ZAP=true
     then press Ctrl+Alt+Backspace in a WSL window; it restarts WSLg only.

  2. Last resort: `wsl --shutdown` from Windows, which also kills every
     process in this distro.

The logs saved under /var/tmp/wslg-failure-* say whether Weston crashed (a
"signal 11" or "terminated with signal" line in stderr.log) or the RDP session
dropped, e.g. after Windows sleep.
EOF
exit 1

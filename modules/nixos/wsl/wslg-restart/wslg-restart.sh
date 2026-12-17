#!/usr/bin/env bash
# Diagnose and recover WSLg's display sockets without restarting the distro.
#
# WSLg runs Weston (Wayland) and Xwayland in a separate system distro; this
# distro only borrows their sockets. WSL init links wayland-0 from
# /mnt/wslg/runtime-dir into $XDG_RUNTIME_DIR and bind-mounts
# /mnt/wslg/.X11-unix onto /tmp/.X11-unix. After Windows sleep or hibernation,
# or when Weston crashes, the socket files stay behind while nothing listens on
# them: connect(2) returns ECONNREFUSED, every GUI client fails, and the state
# survives until the system distro restarts. `wsl --shutdown` does that, at the
# price of killing every process in this distro.
#
# Instead, this removes the stale Xwayland socket files in the system distro
# and asks WSLGd to restart Weston:
#   wsl.exe --user root --system --exec bash -c \
#     'rm -f /tmp/.X11-unix/X0 /mnt/wslg/.X11-unix/X0; pkill -x weston'
# WSLGd respawns Weston and the borrowed sockets listen again. Without the rm,
# the new Xwayland fails to bind /tmp/.X11-unix/X0 ("Address already in use")
# and crash-loops until WSLGd stops respawning Weston (after 10 exits in 60 s).
# Those are plain socket files, so umount does not clear them. Once WSLGd has
# given up, or the RDP session to Windows is wedged rather than Weston dead,
# only `wsl --shutdown` recovers; see the fallback it prints.
#
# A missing link is a different fault: WSL init creates the symlink and bind
# mount at distro start, so while the socket in /mnt/wslg listens only the
# link in this distro needs recreating.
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
wayland_display=${WAYLAND_DISPLAY:-wayland-0}
if [[ $wayland_display == /* ]]; then
  wayland_socket=$wayland_display
else
  wayland_socket=$runtime_dir/$wayland_display
fi
# WSLg listens on these; the paths above are this distro's links to them.
wayland_target=/mnt/wslg/runtime-dir/${wayland_display##*/}
x11_socket=/tmp/.X11-unix/X0
x11_shared=/mnt/wslg/.X11-unix
x11_target=$x11_shared/X0

usage() {
  cat <<'EOF'
usage: wslg-restart [--check]

Report WSLg's Wayland and X11 sockets and, unless --check is given, restart
Weston through the system distro when a socket exists without a listener.
EOF
}

# Test a socket the way a client does, by connecting to it. A leftover socket
# file with no listener fails with ECONNREFUSED, and connect(2) follows the
# symlink or bind mount to the real socket; `ss` would list WSLg's bind-time
# path under /mnt/wslg instead, never the borrowed path.
connectable() {
  timeout 5 socat -u /dev/null "UNIX-CONNECT:$1" 2>/dev/null
}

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
check_mode=${check_mode:-0}

if [ ! -d /mnt/wslg ]; then
  echo "wslg-restart: /mnt/wslg is missing; this is not a WSLg-enabled WSL2 distro." >&2
  exit 2
fi

# Print each socket's status. Sets `dead` when a socket has no listener, and
# the `*_missing` flags when WSLg listens but this distro lacks the link to it.
report_sockets() {
  dead=0
  wayland_missing=0
  x11_missing=0
  local label path target
  for label in wayland x11; do
    case $label in
      wayland)
        path=$wayland_socket
        target=$wayland_target
        ;;
      x11)
        path=$x11_socket
        target=$x11_target
        ;;
    esac
    if connectable "$path"; then
      printf '%-8s %s: listening\n' "$label" "$path"
    elif [ -L "$path" ] && [ ! -e "$path" ]; then
      # WSLg links the socket into this distro, so a dangling link means Weston
      # removed its socket: the server is gone, not merely unreachable.
      printf '%-8s %s: dangling link (no socket at %s)\n' "$label" "$path" "$target"
      dead=1
    elif [ -e "$path" ]; then
      printf '%-8s %s: dead (no listener; clients get ECONNREFUSED)\n' "$label" "$path"
      dead=1
    elif connectable "$target"; then
      printf '%-8s %s: link missing (WSLg listens on %s)\n' "$label" "$path" "$target"
      if [ "$label" = wayland ]; then
        wayland_missing=1
      else
        x11_missing=1
      fi
    else
      printf '%-8s %s: dead (no socket at %s either)\n' "$label" "$path" "$target"
      dead=1
    fi
  done
}

# WSL init's wslg-session unit creates the symlink and its wslg unit makes the
# X11 bind mount, so a running distro can recreate them without restarting WSLg.
link_help() {
  echo "wslg-restart: WSLg is listening, but this distro's links to its sockets are missing:" >&2
  if [ "$wayland_missing" -eq 1 ]; then
    echo "  ln -sf $wayland_target $wayland_socket" >&2
  fi
  if [ "$x11_missing" -eq 1 ]; then
    echo "  sudo mount -o bind,ro,X-mount.mkdir $x11_shared /tmp/.X11-unix" >&2
  fi
}

report_sockets

if [ "$dead" -eq 0 ] && [ "$wayland_missing" -eq 0 ] && [ "$x11_missing" -eq 0 ]; then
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
  link_help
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

# Both steps run in the system distro, where Weston and Xwayland live. Remove
# the stale Xwayland socket files before stopping Weston so the respawned
# Weston's Xwayland can bind its display; they are regular socket files, so a
# failed rm is not fatal.
snapshot_logs
echo "wslg-restart: asking WSLGd to restart Weston ..."
if ! "$wsl_exe" --user root --system --exec bash -c \
  'rm -f /tmp/.X11-unix/X0 /mnt/wslg/.X11-unix/X0; pkill -x weston || true'; then
  echo "wslg-restart: wsl.exe --system failed, see its output above." >&2
  exit 1
fi

# WSLGd respawns Weston right away; 15 s covers a slow first frame on a
# sleeping GPU and still ends before the user gives up.
for ((i = 0; i < 30; i++)); do
  if connectable "$wayland_socket" && connectable "$x11_socket"; then
    echo "wslg-restart: Weston is back; Wayland and X11 sockets are listening."
    exit 0
  fi
  sleep 0.5
done

# Report what is still down. If Weston did come back and only a link is
# missing, there is nothing to diagnose on the Windows side.
report_sockets
if [ "$dead" -eq 0 ]; then
  link_help
  exit 1
fi

echo "wslg-restart: Weston did not come back within 15 s." >&2
# The system distro answers `wsl.exe --system` only while WSLGd is alive, and
# its weston process is visible only while WSLGd is still trying to run it.
if ! "$wsl_exe" --system --exec true >/dev/null 2>&1; then
  echo "The system distro does not answer wsl.exe --system." >&2
elif "$wsl_exe" --system --exec pgrep -x weston >/dev/null 2>&1; then
  echo "A weston process is running in the system distro, but its sockets still" >&2
  echo "refuse connections: it is crash-looping or the RDP session is wedged." >&2
else
  echo "No weston process is running in the system distro: WSLGd has given up" >&2
  echo "respawning it (it stops after 10 exits in 60 s, with no way to reset it)." >&2
fi

cat >&2 <<'EOF'

Restart WSLg, and the VM behind every distro, from Windows (PowerShell or
cmd.exe), then start this distro again:

  wsl --shutdown

The logs saved under /var/tmp/wslg-failure-* say whether Weston crashed (a
"signal 11" or "terminated with signal" line in stderr.log) or the RDP session
dropped, e.g. after Windows sleep.
EOF
exit 1

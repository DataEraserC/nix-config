#!/usr/bin/env bash
# Run one program under bubblewrap with a per-instance state directory.
#
# This file holds no program-specific data. Nix supplies the inputs it needs
# from modules.multi-instance:
#   MULTI_INSTANCE_SPEC         one "cli-key|executable|state-key|path|path..."
#                               line per canonical app or compatibility alias,
#                               with state paths relative to $HOME
#   MULTI_INSTANCE_ROOT         instance store, one directory per
#                               <state-key>/<instance>
#   MULTI_INSTANCE_SHARED_ROOT  read-only files to inject into every instance
#                               of a state key, laid out as
#                               <shared-root>/<state-key>/<path relative to $HOME>
#   MULTI_INSTANCE_HIDE_STORE   "1" (default) hides the instance store behind a
#                               tmpfs; "0" binds the host store at its real
#                               path for debugging and nested launchers
# bubblewrap and coreutils are on PATH via the wrapper's runtimeInputs.
#
# Each path on the line is a location the program hardcodes under $HOME with no
# switch to move it, so the instance's directory is bind-mounted over each one.
# Mounting redirects all of them without patching or wrapping the program.
#
# One field may be prefixed with @: the program's user data directory, for
# programs whose single-instance lock is named after it. Chromium derives the
# lock socket "<sha256 of that path>-<version>-main.sock" from the string, and
# every instance sees the same string, so a second instance finds the first
# instance's socket, hands its command line over and exits, and the window that
# appears belongs to the first instance. That directory is mounted a second time
# under a per-instance path and passed as --user-data-dir, so the name differs
# while the data does not.
#
# One field may start with =: "VAR=relpath" exports VAR pointing at the
# instance's own relpath directory, mounted inside the sandbox at
# $dir/env/VAR. For programs that place their user data directory under an
# environment location — Chromium reads appData from $XDG_CONFIG_HOME, and a
# program may refuse a --user-data-dir that leaves that default — this moves
# the location per instance, which changes the user data path and the lock
# name derived from it without touching the program's arguments.
#
# One field may start with ^: "state-key:relpath" read-only binds another
# app's SAME-INSTANCE directory over $HOME/relpath. The instance store keeps
# every app's state under one tree — <root>/<state-key>/<instance> — so
# instance numbers already line up across apps: instance "1" of one app pairs
# with instance "1" of the other. This is for a CLI companion that reuses the
# GUI app's login (a bridge reading the GUI's token file) instead of holding
# its own: the GUI instance logs in, the paired CLI instance of the same
# number follows. Read-only, because the path belongs to the other app.
#
# By default the whole instance store is a tmpfs inside the sandbox, so an
# instance never sees another's state and a launcher started inside another
# launcher gets an empty store. With MULTI_INSTANCE_HIDE_STORE=0 the host store
# is bound at its real path instead: visible and writable, which makes bugs in
# this launcher and in multi-opened programs inspectable and lets a nested
# launcher persist its state. That mode weakens isolation; keep the default on
# hosts that really do run several accounts at once.
#
# A state path hides everything under it, including config files deployed into
# $HOME by another module (e.g. an agent's global rules at
# ~/.codebuddy/CODEBUDDY.md). For files that must be visible in every instance,
# NixOS places them under <shared-root>/<state-key>/<path relative to $HOME> and
# this launcher binds each one read-only at the matching $HOME path, after the
# per-instance state mounts. Sources are deployment facts in /etc, not writable
# state: instances share the file but cannot change it. The target's parent
# directory must come from one of the app's `paths`, otherwise bwrap has no
# directory to mount the file into. Keying by state key means aliases and
# renamed apps inherit the same injection.
#
# /tmp is a fresh tmpfs per instance, not the host's: a program that derives a
# lock or socket name from a state path gets the same name in every instance —
# the path is redirected, not rewritten — so on a shared /tmp the second instance
# finds the first instance's lock and refuses to start. The X11 and X session
# manager sockets belong to the desktop session and are mounted back in.
#
# Usage
#   multi-instance <app> <instance> [args...]
#   multi-instance <app> <instance> -- <command> [args...]
#
# Everything after a literal `--` runs inside the same sandbox instead of the
# app: the instance's state mounts, env vars and /tmp are identical, so
# `-- bash` opens a shell in instance N's environment and `-- env` inspects it.
# The command resolves on PATH exactly like the app does; `-- bash -l` sources
# /etc/profile inside the sandbox for the full login PATH. Without `--`, args
# go to the app unchanged.
set -euo pipefail

spec=${MULTI_INSTANCE_SPEC:?MULTI_INSTANCE_SPEC must point at the generated spec}

# Only the first field: the program names, one per line, in file order.
list_apps() {
  while IFS='|' read -r name _; do
    echo "  $name"
  done <"$spec"
}

usage() {
  cat <<'EOF'
usage: multi-instance <app> <instance> [args...]
       multi-instance <app> <instance> -- <command> [args...]

apps:
EOF
  list_apps
  cat <<'EOF'

Each instance keeps its state in $MULTI_INSTANCE_ROOT/<state-key>/<instance>; the
state key usually matches the app but may stay stable across an executable rename.
The directory you start the command in stays available at its real path.
After `--`, any command runs in the instance's environment instead of the app,
e.g. `-- bash` for a shell with the instance's state mounted.
EOF
}

case "${1:-}" in
  -h | --help | "")
    usage
    exit 2
    ;;
esac

app=$1
if [ $# -lt 2 ]; then
  echo "multi-instance: missing <instance> for $app" >&2
  exit 2
fi
instance=$2
shift 2

# `--` switches from "run the app with these args" to "run this command in the
# app instance's environment". Only the first token after the instance is the
# separator; a later `--` belongs to the app (or the command) untouched.
run_command=()
if [ "${1:-}" = "--" ]; then
  shift
  if [ $# -eq 0 ]; then
    echo "multi-instance: missing <command> after --" >&2
    exit 2
  fi
  run_command=("$@")
fi

line=
while IFS= read -r candidate; do
  case $candidate in
    "$app|"*)
      line=$candidate
      break
      ;;
  esac
done <"$spec"

if [ -z "$line" ]; then
  echo "multi-instance: unknown app: $app" >&2
  echo "multi-instance: known apps:" >&2
  list_apps >&2
  exit 2
fi

IFS='|' read -r -a fields <<<"$line"
executable=${fields[1]}
state_key=${fields[2]}
data=
paths=()
env_dirs=()
paired=()
for field in "${fields[@]:3}"; do
  case $field in
    @*) data=${field#@} ;;
    =*) env_dirs+=("${field#=}") ;;
    ^*) paired+=("${field#^}") ;;
    *) paths+=("$field") ;;
  esac
done

# With `--`, the named command replaces the app inside the identical sandbox.
# The app's own binary need not exist for that (a shell in the environment of
# an uninstalled app is still useful); without `--` the app must be installed.
if [ ${#run_command[@]} -gt 0 ]; then
  bin=$(command -v "${run_command[0]}" || true)
  if [ -z "$bin" ]; then
    echo "multi-instance: ${run_command[0]}: command not found" >&2
    exit 127
  fi
  run_command[0]=$bin
else
  bin=$(command -v "$executable" || true)
  if [ -z "$bin" ]; then
    echo "multi-instance: $executable (app $app) is not installed on this host" >&2
    exit 127
  fi
fi

root=${MULTI_INSTANCE_ROOT:-$HOME/.local/state/multi-instance}
dir=$root/$state_key/$instance
mkdir -p "$dir"

# Only the two documented values; a typo must not silently pick the wrong
# isolation mode.
hide_store=${MULTI_INSTANCE_HIDE_STORE:-1}
case $hide_store in
  0 | 1) ;;
  *)
    echo "multi-instance: MULTI_INSTANCE_HIDE_STORE must be 0 or 1, got: $hide_store" >&2
    exit 2
    ;;
esac

mounts=()
for rel in "${paths[@]}"; do
  # Owner-only: some programs (Raccoon Work) refuse a profile directory that
  # grants group/other any access, and every directory here holds credentials.
  install -d -m 700 "$dir/$rel"
  mounts+=(--bind "$dir/$rel" "$HOME/$rel")
done

# Read-only deployment files for this state key. dotglob is required: the
# targets live under dotted directories such as .codebuddy. nullglob keeps a
# missing convention directory from producing a literal "**". Only files are
# injected; directories are the app's own state and stay per-instance.
shared_root=${MULTI_INSTANCE_SHARED_ROOT:-/etc/multi-instance/shared}
shared_dir=$shared_root/$state_key
shared_mounts=()
shopt -s globstar nullglob dotglob
for src in "$shared_dir"/**; do
  [[ -f "$src" ]] || continue
  rel=${src#"$shared_dir"/}
  shared_mounts+=(--ro-bind "$src" "$HOME/$rel")
done

# How the instance store appears inside the sandbox. Keep this mount after the
# HOME and /tmp mounts and before data/env/pair mounts: data mounts create
# directories inside $root, and pair sources are resolved from the host tree.
# --dir makes the destination exist when $root lives under a tmpfs-covered path.
root_mount=()
case $hide_store in
  1) root_mount=(--tmpfs "$root") ;;
  0) root_mount=(--dir "$root" --bind "$root" "$root") ;;
esac

# The same directory under a per-instance path, for the user data directory
# whose name the program's single-instance lock is derived from; see the header.
# It lives inside the instance-store mount below: a tmpfs by default, or the
# host store when MULTI_INSTANCE_HIDE_STORE=0.
data_mounts=()
data_args=()
if [ -n "$data" ]; then
  data_mounts=(--dir "$dir/data" --bind "$dir/$data" "$dir/data")
  data_args=(--user-data-dir="$dir/data")
fi

# Environment variables naming per-instance directories; see the header. Each
# directory is mounted inside the sandbox at $dir/env/VAR, because the instance
# store has a dedicated mount there, and VAR points at that path.
env_mounts=()
env_args=()
if [ ${#env_dirs[@]} -gt 0 ]; then
  env_mounts=(--dir "$dir/env")
  for pair in "${env_dirs[@]}"; do
    var=${pair%%=*}
    rel=${pair#*=}
    install -d -m 700 "$dir/$rel"
    env_mounts+=(--bind "$dir/$rel" "$dir/env/$var")
    env_args+=(--setenv "$var" "$dir/env/$var")
  done
fi

# Read-only binds of the paired apps' same-instance directories; see the
# header. Mounted after the per-instance paths so a paired path that also
# appears in `paths` ends up shadowed by the pair — the owner is the other
# app. The host directory is created here so the bind has a source even when
# the paired instance has never run.
paired_mounts=()
if [ ${#paired[@]} -gt 0 ]; then
  for entry in "${paired[@]}"; do
    pair_key=${entry%%:*}
    pair_rel=${entry#*:}
    pair_dir=$root/$pair_key/$instance/$pair_rel
    install -d -m 700 "$pair_dir"
    paired_mounts+=(--ro-bind "$pair_dir" "$HOME/$pair_rel")
  done
fi

runtime=()
if [ -d "/run/user/$(id -u)" ]; then
  runtime=(--bind "/run/user/$(id -u)" "/run/user/$(id -u)")
fi

# /tmp starts empty in the sandbox; see the header. A socket directory the
# desktop session owns is mounted back so the program can still reach its display.
tmp=(--tmpfs /tmp)
for sock in /tmp/.X11-unix /tmp/.ICE-unix; do
  if [ -d "$sock" ]; then
    tmp+=(--bind "$sock" "$sock")
  fi
done

# A bind of a parent directory hides every mount made under it, so $PWD is bound
# only when it is outside $HOME: started from $HOME (a plain shell, or a desktop
# entry, which both run in $HOME), binding it again after the instance mounts
# would cover every one of them and the program would open the real profile.
cwd=()
case $PWD/ in
  "$HOME"/*) ;;
  *) cwd=(--bind "$PWD" "$PWD") ;;
esac

# The app gets its derived --user-data-dir; a `--` command gets exactly the
# argv the user typed, so a shell does not inherit an Electron flag.
if [ ${#run_command[@]} -gt 0 ]; then
  payload=("${run_command[@]}")
else
  payload=("$bin" "${data_args[@]}" "$@")
fi

# No --unshare-pid: Electron names its single-instance lock "<host>-<pid>", and
# inside a PID namespace that pid is always 2, which the next launch reads as a
# live instance (pid 2 is kthreadd on the host) and exits as if another window
# owned the instance.
exec bwrap \
  --die-with-parent \
  --unshare-uts --unshare-ipc --unshare-user-try \
  --ro-bind / / \
  --proc /proc \
  --dev-bind /dev /dev \
  --bind "$HOME" "$HOME" \
  "${tmp[@]}" \
  "${cwd[@]}" \
  "${mounts[@]}" \
  "${shared_mounts[@]}" \
  "${root_mount[@]}" \
  "${data_mounts[@]}" \
  "${env_mounts[@]}" \
  "${paired_mounts[@]}" \
  --chdir "$PWD" \
  --setenv MULTI_INSTANCE "$app/$instance" \
  "${env_args[@]}" \
  "${runtime[@]}" \
  -- "${payload[@]}"

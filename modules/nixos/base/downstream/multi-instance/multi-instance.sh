#!/usr/bin/env bash
# Run one program under bubblewrap with a per-instance state directory.
#
# This file holds no program-specific data. Nix supplies the inputs it needs
# from modules.multi-instance:
#   MULTI_INSTANCE_SPEC         one "cli-key|executable|state-key|path|..."
#                               line per canonical app or compatibility alias,
#                               with state paths relative to $HOME and
#                               !-prefixed absolute system identity files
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
# One field may start with !: "!/abs/path" is a system identity file such as
# /etc/machine-id. Each instance gets its own copy under $dir/system/abs,
# initialised with 32 random hex characters on first use and read-only bound
# over the real path. Programs that hash the machine ID into a device
# fingerprint (Freebuff's enhanced fingerprint, for example) then see a
# different device per instance instead of one shared by every account.
#
# One field may start with ~: "~/abs/path" hides a host endpoint from the
# sandbox; {uid} expands to the numeric user id. A file or socket is replaced
# by /dev/null, a directory gets an empty tmpfs, and a missing path is skipped.
# Use it for shared IPC that would link accounts, such as the session bus
# socket through which programs reach the desktop keyring. Mounted after the
# /run/user/$uid bind so it also covers paths below it.
#
# One field may start with +: "+relpath=source" seeds a file into the instance
# state on first launch. Programs that keep credentials in the desktop
# keyring share it across instances because the session bus lives in
# /run/user/$uid, which is bound into every sandbox; a program's own marker
# file in its state can select its file-based credential store instead. The
# source is a read-only Nix store file; an existing destination is left
# alone, so the program's later writes stay per-instance.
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
# /tmp is the host's /tmp, bound writable, so files an agent writes to
# /tmp/<name> are visible at the same path on the host (ACP clients hand those
# paths to the user). A program that derives a lock or socket name from a state
# path gets the same fixed name in every instance, so `<app>.isolatedTmpPaths`
# lists such paths; each instance binds its own persistent directory from
# <instance>/tmp/... over them before the instance store is hidden. Different
# instances stay isolated while launches of the same instance share the
# directory (e.g. doubao-cli's /tmp/dcli-<uid> socket). A `{uid}` placeholder
# in a listed path expands to the numeric user id. The X11 and ICE sockets and
# any tmpPassthrough entries are bound at their own paths as well.
#
# Usage
#   multi-instance <app> <instance> <command> [args...]
#
# <app> and <instance> only select the environment: the state mounts, env vars
# and /tmp of that app's instance N. <command> is what actually runs inside it,
# resolved on PATH; the app itself is NOT started implicitly. Examples:
#   multi-instance codebuddy-acp 1 codebuddy-acp --acp   # the app's ACP server
#   multi-instance codebuddy-acp 1 bash                  # a shell in instance 1
#   multi-instance trae-cn 2 trae-cn                     # the GUI app itself
# A missing <command> is a usage error; an unresolvable one (e.g. a bare --acp)
# exits 127 with "command not found". A `--` before <command> is accepted as an
# end-of-options marker and dropped; later `--` tokens belong to the command.
# The app's derived --user-data-dir is injected only when <command> resolves to
# the app's own executable, never into an arbitrary command like a shell.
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
usage: multi-instance <app> <instance> <command> [args...]

apps:
EOF
  list_apps
  cat <<'EOF'

<app> <instance> select the environment; <command> runs inside it (the app is
not started implicitly). Each instance keeps its state in
$MULTI_INSTANCE_ROOT/<state-key>/<instance>; the state key usually matches the
app but may stay stable across an executable rename. The directory you start
the command in stays available at its real path.
Examples: multi-instance codebuddy-acp 1 codebuddy-acp --acp
          multi-instance codebuddy-acp 1 bash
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

# The command is mandatory: this launcher enters an environment, it does not
# implicitly start the app. A leading `--` is an end-of-options marker.
if [ "${1:-}" = "--" ]; then
  shift
fi
if [ $# -eq 0 ]; then
  echo "multi-instance: missing <command> for $app instance $instance" >&2
  echo "multi-instance: the app is not started implicitly; name it explicitly, e.g.:" >&2
  echo "  multi-instance $app $instance $app" >&2
  exit 2
fi
run_command=("$@")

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
isolated_tmp=()
env_dirs=()
paired=()
identity=()
masked=()
seed_files=()
for field in "${fields[@]:3}"; do
  case $field in
    @*) data=${field#@} ;;
    =*) env_dirs+=("${field#=}") ;;
    ^*) paired+=("${field#^}") ;;
    '!'*) identity+=("${field#!}") ;;
    %*) isolated_tmp+=("${field#%}") ;;
    '~'*) masked+=("${field#\~}") ;;
    +*) seed_files+=("${field#+}") ;;
    *) paths+=("$field") ;;
  esac
done

# The command resolves on PATH; the app's own binary need not exist (a shell
# in an uninstalled app's environment is still useful).
bin=$(command -v "${run_command[0]}" || true)
if [ -z "$bin" ]; then
  echo "multi-instance: ${run_command[0]}: command not found" >&2
  exit 127
fi
run_command[0]=$bin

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

# Per-instance files present before the first launch; see the header. Seeded
# into the host store directory that the state-path binds expose, only when
# missing, so a file the program has already written is never replaced.
for entry in "${seed_files[@]}"; do
  rel=${entry%%=*}
  src=${entry#*=}
  case $rel in
    '' | /* | .. | ../* | */.. | */../*)
      echo "multi-instance: seed file path must be a relative path under \$HOME: $rel" >&2
      exit 2
      ;;
  esac
  case $src in
    /?*) ;;
    *)
      echo "multi-instance: seed file source must be an absolute path: $src" >&2
      exit 2
      ;;
  esac
  dst=$dir/$rel
  if [ ! -e "$dst" ]; then
    install -d -m 700 "$(dirname "$dst")"
    install -m 600 "$src" "$dst"
  fi
done

# Per-instance system identity files; see the header. The copy lives inside the
# instance store so it survives restarts, and keeps the machine-id shape: one
# line of 32 hex characters. Read-only, because the program only reads it.
identity_mounts=()
for abs in "${identity[@]}"; do
  case $abs in
    /?*) ;;
    *)
      echo "multi-instance: identity file must be an absolute path: $abs" >&2
      exit 2
      ;;
  esac
  if [ ! -f "$abs" ]; then
    echo "multi-instance: identity file target does not exist: $abs" >&2
    exit 2
  fi
  src=$dir/system$abs
  install -d -m 700 "$(dirname "$src")"
  if [ ! -e "$src" ]; then
    od -An -tx1 -N16 /dev/urandom | tr -d ' \n' >"$src"
    printf '\n' >>"$src"
    chmod 444 "$src"
  fi
  identity_mounts+=(--ro-bind "$src" "$abs")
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

# Per-instance paths under /tmp; see the header. The source lives in the
# instance store under tmp/, and is bound before root_mount because
# hideInstanceStore replaces the store with a tmpfs. The source directory is
# owner-only: it holds sockets and lock files.
uid=$(id -u)
isolated_tmp_mounts=()
for path in "${isolated_tmp[@]}"; do
  path=${path//\{uid\}/$uid}
  case $path in
    /tmp/?*) ;;
    *)
      echo "multi-instance: isolated tmp path must be under /tmp: $path" >&2
      exit 2
      ;;
  esac
  src=$dir/tmp/${path#/tmp/}
  install -d -m 700 "$src"
  isolated_tmp_mounts+=(--bind "$src" "$path")
done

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
if [ -d "/run/user/$uid" ]; then
  runtime=(--bind "/run/user/$uid" "/run/user/$uid")
fi

# Host endpoints hidden from the sandbox; see the header. These mounts follow
# the runtime bind so a path below /run/user/$uid is actually covered.
mask_mounts=()
for path in "${masked[@]}"; do
  path=${path//\{uid\}/$uid}
  case $path in
    /?*) ;;
    *)
      echo "multi-instance: masked path must be an absolute path: $path" >&2
      exit 2
      ;;
  esac
  if [ -d "$path" ]; then
    mask_mounts+=(--tmpfs "$path")
  elif [ -e "$path" ]; then
    mask_mounts+=(--ro-bind /dev/null "$path")
  fi
done

# /tmp is the host's /tmp, bound writable; see the header. Host-owned endpoints
# the program must connect to are also bound at their own paths, from a
# colon-separated list of paths/globs the module layer supplies (the defaults
# are the desktop session's X11 and ICE socket directories). These are shared
# IPC: the host inode IS the endpoint, so binding is the faithful passthrough. A
# glob with no match is skipped; a socket that appears after launch is not
# picked up by this loop (the shared /tmp still shows it).
tmp=(--bind /tmp /tmp)
oldIFS=$IFS
IFS=:
# Intentional word splitting: each colon-separated entry is a path or glob to
# expand against the host /tmp.
# shellcheck disable=SC2206
passthrough=(${MULTI_INSTANCE_TMP_PASSTHROUGH:-/tmp/.X11-unix:/tmp/.ICE-unix})
IFS=$oldIFS
for pattern in "${passthrough[@]}"; do
  [ -n "$pattern" ] || continue
  # Unquoted on purpose: glob entries expand here; unmatched globs stay
  # literal and fail the -e test.
  # shellcheck disable=SC2066
  for path in $pattern; do
    if [ -e "$path" ]; then
      tmp+=(--bind "$path" "$path")
    fi
  done
done

# The caller's temporary directory must exist inside the sandbox too. Since
# /tmp is the host's directory, a caller-created per-session directory under it
# is already visible; recreate the path when it is missing so runtimes that
# extract embedded libraries into $TMPDIR (Bun) do not abort at startup. --dir
# creates a missing directory and leaves an existing directory's contents alone.
for var in TMPDIR TMP TEMP; do
  val=${!var:-}
  case $val in
    /tmp/?*) tmp+=(--dir "$val") ;;
  esac
done

# A bind of a parent directory hides every mount made under it, so $PWD is bound
# immediately after the read-only root, before any other mount. Skip $HOME
# (started from $HOME, a plain shell or a desktop entry, --bind "$HOME" owns it)
# and /tmp: /tmp is the shared host directory, and paths under it declared in
# isolatedTmpPaths must stay per-instance.
cwd=()
case $PWD/ in
  "$HOME"/* | /tmp/*) ;;
  *) cwd=(--bind "$PWD" "$PWD") ;;
esac

# The derived --user-data-dir belongs to the app's own executable only: inject
# it right after argv[0] when the command resolves to the same binary the spec
# names for this app. An arbitrary command (a shell) must not receive it.
payload=("${run_command[@]}")
if [ ${#data_args[@]} -gt 0 ]; then
  app_bin=$(command -v "$executable" || true)
  if [ -n "$app_bin" ] && [ "$(readlink -f "$bin")" = "$(readlink -f "$app_bin")" ]; then
    payload=("${run_command[0]}" "${data_args[@]}" "${run_command[@]:1}")
  fi
fi

# No --unshare-pid: Electron names its single-instance lock "<host>-<pid>", and
# inside a PID namespace that pid is always 2, which the next launch reads as a
# live instance (pid 2 is kthreadd on the host) and exits as if another window
# owned the instance.
exec bwrap \
  --die-with-parent \
  --unshare-uts --unshare-ipc --unshare-user-try \
  --ro-bind / / \
  "${cwd[@]}" \
  --proc /proc \
  --dev-bind /dev /dev \
  --bind "$HOME" "$HOME" \
  "${tmp[@]}" \
  "${isolated_tmp_mounts[@]}" \
  "${mounts[@]}" \
  "${identity_mounts[@]}" \
  "${shared_mounts[@]}" \
  "${root_mount[@]}" \
  "${data_mounts[@]}" \
  "${env_mounts[@]}" \
  "${paired_mounts[@]}" \
  --chdir "$PWD" \
  --setenv MULTI_INSTANCE "$app/$instance" \
  "${env_args[@]}" \
  "${runtime[@]}" \
  "${mask_mounts[@]}" \
  -- "${payload[@]}"

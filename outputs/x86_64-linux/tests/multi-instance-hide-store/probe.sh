#!/usr/bin/env bash
# Manual probe for the instance-store visibility switch. Needs a real bubblewrap
# and user namespaces; not part of `nix flake check`. Run from any directory.
set -euo pipefail

repo=$(cd "$(dirname "$0")/../../../../" && pwd)
launcher="$repo/modules/nixos/base/downstream/multi-instance/multi-instance.sh"
bwrap_bin=$(command -v bwrap || true)
if [ -z "$bwrap_bin" ]; then
  echo "probe: bwrap not on PATH" >&2
  exit 1
fi

# /tmp is the host's /tmp, so the work dir could live there; it stays under
# $HOME/.cache so host writes remain easy to observe and no probe path needs
# cleanup outside the work dir. Unique host /tmp paths below are removed by the
# EXIT trap.
mkdir -p "$HOME/.cache"
work=$(mktemp -d "$HOME/.cache/mi-hide-probe.XXXXXX")
uid_value=$(id -u)
deliverable_tmp="/tmp/mi-probe-deliverable-$$"
isolated_tmp="/tmp/mi-probe-iso-$$-$uid_value"
inherited_tmpdir="/tmp/mi-probe-tmpdir-$$"
trap 'rm -rf "$work" "$deliverable_tmp" "$isolated_tmp" "$inherited_tmpdir"' EXIT
export HOME="$work/home"
export MULTI_INSTANCE_ROOT="$work/store"
export MULTI_INSTANCE_SPEC="$work/spec"
mkdir -p "$HOME" "$MULTI_INSTANCE_ROOT/probe/2/state"
printf 'seeded\n' > "$MULTI_INSTANCE_ROOT/probe/2/state/seeded"

probe_app="$work/probe-app"
cat > "$probe_app" <<'APP'
#!/usr/bin/env bash
set -euo pipefail
if [ -e "$MULTI_INSTANCE_ROOT/probe/2/state/seeded" ]; then
  printf 'visible\n' > "$HOME/state/peer"
else
  printf 'hidden\n' > "$HOME/state/peer"
fi
# Like a nested launcher, create the peer instance directory first: under the
# default tmpfs it does not exist in the sandbox view, and the write must
# succeed *inside* the tmpfs while staying invisible on the host.
mkdir -p "$MULTI_INSTANCE_ROOT/probe/2/state"
printf 'nested\n' > "$MULTI_INSTANCE_ROOT/probe/2/state/nested"
APP
chmod +x "$probe_app"
printf 'probe|%s|probe|state\n' "$probe_app" > "$MULTI_INSTANCE_SPEC"
export PATH="$work:$(dirname "$bwrap_bin"):$PATH"

echo '--- default: store hidden, writes stay in tmpfs ---'
MULTI_INSTANCE_HIDE_STORE=1 bash "$launcher" probe 1 probe-app
test "$(cat "$MULTI_INSTANCE_ROOT/probe/1/state/peer")" = hidden
test ! -e "$MULTI_INSTANCE_ROOT/probe/2/state/nested"

echo '--- MULTI_INSTANCE_HIDE_STORE=0: store visible, writes land on host ---'
MULTI_INSTANCE_HIDE_STORE=0 bash "$launcher" probe 1 probe-app
test "$(cat "$MULTI_INSTANCE_ROOT/probe/1/state/peer")" = visible
test "$(cat "$MULTI_INSTANCE_ROOT/probe/2/state/nested")" = nested

echo '--- nested launcher with a separate root persists to host HOME ---'
cat > "$work/nested-app" <<'APP'
#!/usr/bin/env bash
set -euo pipefail
MULTI_INSTANCE_SPEC="$NESTED_SPEC" \
MULTI_INSTANCE_ROOT="$HOME/.local/state/nested-store" \
MULTI_INSTANCE_HIDE_STORE=0 \
  bash "$NEST_LAUNCHER" probe 1 probe-app
printf 'nested-ok\n' > "$HOME/.local/state/nested-store/probe/1/state/marker"
APP
chmod +x "$work/nested-app"
printf 'nested-app|%s|probe|state\n' "$work/nested-app" > "$work/nested-spec"
NESTED_SPEC="$MULTI_INSTANCE_SPEC" NEST_LAUNCHER="$launcher" \
MULTI_INSTANCE_SPEC="$work/nested-spec" MULTI_INSTANCE_HIDE_STORE=0 \
  bash "$launcher" nested-app 1 nested-app
test "$(cat "$HOME/.local/state/nested-store/probe/1/state/marker")" = nested-ok

echo '--- /tmp shared with host; declared paths isolated per instance ---'
cat > "$work/tmp-app" <<'APP'
#!/usr/bin/env bash
set -euo pipefail
if [ -f "$PROBE_ISO/from-host" ]; then
  echo "tmp-probe: host isolated path leaked" >&2
  exit 1
fi
printf 'deliverable\n' > "$PROBE_DELIVERABLE"
case ${PROBE_MODE:?} in
  first)
    test ! -e "$PROBE_ISO/marker"
    printf 'first\n' > "$PROBE_ISO/marker"
    ;;
  second)
    test "$(cat "$PROBE_ISO/marker")" = first
    printf 'second\n' > "$PROBE_ISO/marker"
    ;;
  other)
    test ! -e "$PROBE_ISO/marker"
    printf 'other\n' > "$PROBE_ISO/marker"
    ;;
esac
test -d "$TMPDIR"
APP
chmod +x "$work/tmp-app"
isolated_rel="mi-probe-iso-$$-{uid}"
printf 'tmp-probe|tmp-app|tmp-probe|state|%%/tmp/%s\n' "$isolated_rel" > "$work/tmp-spec"
mkdir -p "$isolated_tmp"
printf 'host-only\n' > "$isolated_tmp/from-host"
export MULTI_INSTANCE_SPEC="$work/tmp-spec"
export MULTI_INSTANCE_ROOT="$work/tmp-store"
PROBE_DELIVERABLE="$deliverable_tmp" PROBE_ISO="$isolated_tmp" PROBE_MODE=first \
TMPDIR="$inherited_tmpdir" bash "$launcher" tmp-probe 1 tmp-app
test "$(cat "$deliverable_tmp")" = deliverable
test -d "$inherited_tmpdir"
test "$(cat "$MULTI_INSTANCE_ROOT/tmp-probe/1/tmp/mi-probe-iso-$$-$uid_value/marker")" = first
test ! -e "$isolated_tmp/marker"
test "$(cat "$isolated_tmp/from-host")" = host-only

# Launch from /tmp: a cwd bind after the isolated mounts would cover them with
# the host /tmp.
(cd /tmp && PROBE_DELIVERABLE="$deliverable_tmp" PROBE_ISO="$isolated_tmp" PROBE_MODE=second \
TMPDIR="$inherited_tmpdir" bash "$launcher" tmp-probe 1 tmp-app)
PROBE_DELIVERABLE="$deliverable_tmp" PROBE_ISO="$isolated_tmp" PROBE_MODE=other \
TMPDIR="$inherited_tmpdir" bash "$launcher" tmp-probe 2 tmp-app
test "$(cat "$MULTI_INSTANCE_ROOT/tmp-probe/1/tmp/mi-probe-iso-$$-$uid_value/marker")" = second
test "$(cat "$MULTI_INSTANCE_ROOT/tmp-probe/2/tmp/mi-probe-iso-$$-$uid_value/marker")" = other
test ! -e "$isolated_tmp/marker"

echo 'probe: all checks passed'

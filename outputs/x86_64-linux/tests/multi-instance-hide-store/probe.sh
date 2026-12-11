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

# The work dir must stay outside /tmp: the launcher mounts a fresh tmpfs over
# /tmp inside the sandbox, which would swallow the store and the bind sources
# with it. $HOME/.cache survives that mount and keeps host writes observable.
mkdir -p "$HOME/.cache"
work=$(mktemp -d "$HOME/.cache/mi-hide-probe.XXXXXX")
trap 'rm -rf "$work"' EXIT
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

echo 'probe: all checks passed'

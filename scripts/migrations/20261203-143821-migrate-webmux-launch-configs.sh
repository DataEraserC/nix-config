#!/usr/bin/env bash
# Migrate saved WebMux launch configs to the explicit-command multi-instance
# syntax (nix-config commit dc76d75f). Run AFTER `just gnome-wayland` deploys
# the new launcher AND the webmux service has restarted with the new
# WEBMUX_ACP_AGENTS bindings: the edit's chat-support check consults the
# running service, which must already know the new 4-token match argv.
# Idempotent: configs already carrying the command token are skipped.
#
#   bash outputs/x86_64-linux/tests/multi-instance-hide-store/migrate-webmux-launch-configs.sh
#
# Uses the running service's own webmux binary and config; no sudo needed
# (the service runs as the login user). Set WEBMUX_BIN to override the binary.
set -euo pipefail

config=/var/lib/webmux/config.toml
webmux=${WEBMUX_BIN:-}
if [ -z "$webmux" ]; then
  webmux=$(systemctl show webmux -p ExecStart --value | sed -n 's/.*path=\([^ ;]*\).*/\1/p')
fi
if [ ! -x "$webmux" ]; then
  echo "migrate: webmux binary not found ($webmux); set WEBMUX_BIN" >&2
  exit 1
fi
# The service's state root, not the caller's: the API client finds the running
# instance through XDG_STATE_HOME.
export XDG_STATE_HOME=/var/lib/webmux

# Executable per app key from the deployed spec the new launcher reads.
spec=$(sed -n 's/^export MULTI_INSTANCE_SPEC=//p' /run/current-system/sw/bin/multi-instance | head -1)
if [ ! -r "$spec" ]; then
  echo "migrate: cannot read spec $spec (deploy the new system first)" >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
"$webmux" api /api/launch-configs --config "$config" >"$work/list.json"

# Emit one "name<TAB>argv..." line per config that needs the command token.
WEBMUX_BIN_RESOLVED=$webmux WEBMUX_CONFIG=$config python3 - "$spec" "$work/list.json" <<'PY' >"$work/edits.tsv"
import json, os, subprocess, sys
spec_path, list_path = sys.argv[1], sys.argv[2]
spec = {}
for line in open(spec_path):
    f = line.rstrip("\n").split("|")
    if len(f) >= 3:
        spec[f[0]] = f[1]
webmux = os.environ["WEBMUX_BIN_RESOLVED"]
config = os.environ["WEBMUX_CONFIG"]
for c in json.load(open(list_path)):
    cmd = c.get("cmd") or []
    if not cmd or cmd[0] != "multi-instance" or len(cmd) < 3:
        continue
    app = cmd[1]
    exe = spec.get(app)
    if exe is None:
        print(f"skip {c['name']}: app {app} not in spec", file=sys.stderr)
        continue
    if len(cmd) >= 4 and cmd[3] == exe:
        continue  # already migrated
    full = json.loads(subprocess.run(
        [webmux, "launch-config", "show", c["name"], "--config", config, "--json"],
        capture_output=True, text=True, check=True).stdout)["cmd"]
    new = full[:3] + [exe] + full[3:]
    print("\t".join([c["name"]] + new))
PY

n=0
while IFS=$'\t' read -r name argv0 rest; do
  [ -n "$name" ] || continue
  # Split the remaining argv on tabs into an array.
  IFS=$'\t' read -r -a args <<<"$rest"
  echo "edit $name: $argv0 ${args[*]}"
  "$webmux" launch-config edit "$name" --config "$config" -- "$argv0" "${args[@]}" >/dev/null
  n=$((n + 1))
done <"$work/edits.tsv"
echo "migrate: $n config(s) updated"

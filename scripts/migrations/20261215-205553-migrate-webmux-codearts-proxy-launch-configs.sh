#!/usr/bin/env bash
# Migrate saved WebMux launch configs from the pre-proxy CodeArts commands to
# the proxy ones (companion of
# 20261215-205419-migrate-webmux-codearts-proxy-records.sh). A launch config
# saved before the switch still names the vendor executable:
#   ["multi-instance", "codearts-intl-acp", "5", "codearts-intl-acp"]
# while the deployed binding's `match` is
#   ["multi-instance", "codearts-intl-acp", "5", "codearts-intl-acp-proxy"].
#
# Runs through the live service's own CLI (webmux launch-config edit), so the
# service keeps its lock and in-memory state; no sudo and no service restart.
# Dry run by default; pass --apply to edit.
#
# Only the executable token is rewritten: position 3 for the multi-instance
# form, position 0 for the direct form, and only when the old name is
# codearts-acp or codearts-intl-acp. A config is rewritten only when the new
# argv is one of the commands the DEPLOYED webmux unit actually declares
# (WEBMUX_ACP_AGENTS in the unit's Environment=), so every migrated config is
# guaranteed parseable. Configs already naming the proxy, or naming something
# else, are left untouched and reported. Idempotent.
#
# Options: --apply (default is a dry run), --config PATH (webmux config, default
# the service's /var/lib/webmux/config.toml), --unit PATH (systemd unit to read
# bindings from), --webmux PATH (override the webmux binary).
set -euo pipefail

apply=0
config=/var/lib/webmux/config.toml
unit=/etc/systemd/system/webmux.service
webmux=${WEBMUX_BIN:-}
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) apply=1 ;;
    --config) config=$2; shift ;;
    --unit) unit=$2; shift ;;
    --webmux) webmux=$2; shift ;;
    *) echo "usage: $0 [--apply] [--config PATH] [--unit PATH] [--webmux PATH]" >&2; exit 2 ;;
  esac
  shift
done

if [ -z "$webmux" ]; then
  webmux=$(systemctl show webmux -p ExecStart --value | sed -n 's/.*path=\([^ ;]*\).*/\1/p')
fi
if [ ! -x "$webmux" ]; then
  echo "migrate: webmux binary not found ($webmux); set --webmux" >&2
  exit 1
fi
if [ ! -r "$unit" ]; then
  echo "migrate: cannot read webmux unit $unit (needed for the deployed bindings)" >&2
  exit 1
fi
# The service's state root, not the caller's: the CLI finds the running
# instance through XDG_STATE_HOME.
export XDG_STATE_HOME=/var/lib/webmux

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
"$webmux" api /api/launch-configs --config "$config" >"$work/list.json"

APPLY=$apply UNIT=$unit python3 - "$work/list.json" "$work/edits.tsv" <<'PY'
import json, os, shlex, sys

legacy = {
    "codearts-acp": "codearts-acp-proxy",
    "codearts-intl-acp": "codearts-intl-acp-proxy",
}

accepted = set()
env = []
with open(os.environ["UNIT"]) as f:
    for line in f:
        line = line.rstrip("\n")
        if line.startswith("Environment="):
            env.extend(shlex.split(line[len("Environment="):]))
for word in env:
    if word.startswith("WEBMUX_ACP_AGENTS="):
        agents = json.loads(word.split("=", 1)[1])
        for agent in agents.values():
            for command in agent.get("commands", []):
                for key in ("match", "acp", "resume"):
                    if command.get(key):
                        accepted.add(tuple(command[key]))
        break
else:
    sys.exit("migrate: unit declares no WEBMUX_ACP_AGENTS; is this the new deployment?")

apply = os.environ["APPLY"] == "1"
list_path, edits_path = sys.argv[1], sys.argv[2]
edits = []
changed = untouched = skipped = 0
for c in json.load(open(list_path)):
    cmd = c.get("cmd") or []
    if not cmd:
        continue
    if tuple(cmd) in accepted:
        untouched += 1
        continue
    slot = 3 if cmd[0] == "multi-instance" and len(cmd) > 3 else 0
    # Slot 1 of the multi-instance form is the app name, itself "codearts-acp";
    # only the executable slot decides whether a config still names the vendor
    # binary.
    if cmd[slot] not in legacy:
        untouched += 1
        continue
    new = list(cmd)
    new[slot] = legacy[cmd[slot]]
    if tuple(new) not in accepted:
        print(f"skip {c.get('name','?')}: {' '.join(new)} matches no deployed binding",
              file=sys.stderr)
        skipped += 1
        continue
    print(f"{'edit' if apply else 'plan'} {c.get('name','?')}: "
          f"{' '.join(cmd)} -> {' '.join(new)}")
    if apply:
        edits.append([c["name"]] + new)
    changed += 1

with open(edits_path, "w") as f:
    for edit in edits:
        f.write("\t".join(edit) + "\n")
print(f"migrate: {changed} config(s) {'updated' if apply else 'would change'}"
      f"{'' if apply else ' (dry run; pass --apply)'}")
print(f"migrate: {untouched} config(s) already using the proxy or unrelated")
if skipped:
    print(f"migrate: {skipped} config(s) left for manual review")
PY

if [ "$apply" = 1 ]; then
  while IFS=$'\t' read -r name argv0 rest; do
    [ -n "$name" ] || continue
    IFS=$'\t' read -r -a args <<<"$rest"
    "$webmux" launch-config edit "$name" --config "$config" -- "$argv0" "${args[@]}" >/dev/null
  done <"$work/edits.tsv"
fi

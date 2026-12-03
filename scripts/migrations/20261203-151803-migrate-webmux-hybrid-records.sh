#!/usr/bin/env bash
# Migrate saved WebMux HYBRID SESSION RECORDS to the explicit-command
# multi-instance syntax (nix-config commit dc76d75f). Companion of
# 20261203-143821-migrate-webmux-launch-configs.sh: that script fixes
# launch-configs.json
# through the running API; this one fixes the per-record `cmd` snapshots in
# hybrid-sessions.json, which resume parses INSTEAD of the launch config
# (webmux internal/hybrid/recovery.go -> agents.Parse(rec.Cmd)). An unmigrated
# 3-token record fails resume with:
#   混合会话请求无效: 记录中的命令不能用于混合会话: hybrid mode unavailable: unknown_agent
#
# Unlike the launch-config migration there is no API to rewrite a record, and
# the running server holds the file in memory and writes it back, so this
# script REFUSES to run while webmux.service is active. Run it after the new
# system is deployed, with the service stopped, then start the service:
#
#   sudo systemctl stop webmux
#   bash scripts/migrations/20261203-151803-migrate-webmux-hybrid-records.sh          # dry run
#   bash scripts/migrations/20261203-151803-migrate-webmux-hybrid-records.sh --apply  # backup + rewrite
#   sudo systemctl start webmux
#
# Stopping webmux interrupts every running session (including the one you may
# be typing this from); they come back as resumable records.
#
# For each record whose cmd is exactly ["multi-instance", app, instance]:
#   1. resolve the app's executable from the DEPLOYED launcher spec
#      (MULTI_INSTANCE_SPEC in /run/current-system/sw/bin/multi-instance);
#   2. only rewrite when the resulting 4-token argv matches a `match` binding
#      the DEPLOYED webmux unit actually declares (WEBMUX_ACP_AGENTS in the
#      unit's Environment=), so a migrated record is guaranteed parseable;
#   3. otherwise leave the record untouched and report why. Known leftovers
#      needing a manual decision (app/agent keys renamed before this change,
#      state directories unchanged): zcode-cli records of agent zcode-acp and
#      zcode-acp records; both share the zcode-cli state key with today's
#      zcode-acp-native app, whose binding is
#      ["multi-instance","zcode-acp-native",N,"zcode-acp-tui"]. A blind token
#      insert cannot produce that argv, so the script never guesses it.
# Every other record field and file key stays byte-for-byte semantically
# identical; only cmd changes. Idempotent: 4-token records are skipped.
# A timestamped backup is written next to the file before any change.
#
# Options: --apply (default is a dry run), --records PATH (override the state
# file, for testing), --unit PATH (override the systemd unit to read bindings
# from), --spec PATH (override the launcher spec).
set -euo pipefail

apply=0
records=/var/lib/webmux/webmux/hybrid-sessions.json
unit=/etc/systemd/system/webmux.service
spec=""
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) apply=1 ;;
    --records) records=$2; shift ;;
    --unit) unit=$2; shift ;;
    --spec) spec=$2; shift ;;
    *) echo "usage: $0 [--apply] [--records PATH] [--unit PATH] [--spec PATH]" >&2; exit 2 ;;
  esac
  shift
done

# The server keeps records in memory and persists on change; an offline edit
# of the LIVE file while it runs would be overwritten (or race its write).
# A --records copy elsewhere is safe to edit while the service runs (testing).
if [ "$apply" = 1 ] && [ "$records" = /var/lib/webmux/webmux/hybrid-sessions.json ] \
  && systemctl is-active --quiet webmux; then
  echo "migrate: webmux.service is active; stop it first: sudo systemctl stop webmux" >&2
  exit 1
fi

if [ -z "$spec" ]; then
  launcher=/run/current-system/sw/bin/multi-instance
  spec=$(sed -n 's/^export MULTI_INSTANCE_SPEC=//p' "$launcher" | head -1)
fi
if [ ! -r "$spec" ]; then
  echo "migrate: cannot read launcher spec $spec (deploy the new system first)" >&2
  exit 1
fi
if [ ! -r "$records" ]; then
  echo "migrate: cannot read records file $records" >&2
  exit 1
fi
if [ ! -r "$unit" ]; then
  echo "migrate: cannot read webmux unit $unit (needed for the deployed bindings)" >&2
  exit 1
fi

APPLY=$apply RECORDS=$records UNIT=$unit python3 - "$spec" <<'PY'
import json, os, re, shlex, sys, time

spec_path = sys.argv[1]
records_path = os.environ["RECORDS"]
unit_path = os.environ["UNIT"]
apply = os.environ["APPLY"] == "1"

# app key (or alias) -> executable, from the deployed launcher spec.
exe_of = {}
with open(spec_path) as f:
    for line in f:
        fields = line.rstrip("\n").split("|")
        if len(fields) >= 3:
            exe_of[fields[0]] = fields[1]

# The set of `match` argv the deployed service accepts, from the unit's
# WEBMUX_ACP_AGENTS environment declaration (systemd-escaped, one line).
matches = set()
env_line = None
with open(unit_path) as f:
    for line in f:
        if "WEBMUX_ACP_AGENTS=" in line:
            env_line = line.rstrip("\n")
            break
if env_line is None:
    sys.exit("migrate: unit declares no WEBMUX_ACP_AGENTS; is this the new deployment?")
for word in shlex.split(env_line.removeprefix("Environment=")):
    if word.startswith("WEBMUX_ACP_AGENTS="):
        agents = json.loads(word.split("=", 1)[1])
        for agent in agents.values():
            for command in agent.get("commands", []):
                matches.add(tuple(command["match"]))
        break
else:
    sys.exit("migrate: cannot parse WEBMUX_ACP_AGENTS from the unit")

with open(records_path) as f:
    doc = json.load(f)
records = doc.get("records", [])

changed, skipped, unmigratable = 0, 0, []
for rec in records:
    cmd = rec.get("cmd") or []
    if len(cmd) < 3 or cmd[0] != "multi-instance":
        continue
    if len(cmd) >= 4:
        skipped += 1
        continue
    app, instance = cmd[1], cmd[2]
    exe = exe_of.get(app)
    if exe is None:
        unmigratable.append((rec["id"], app, "app not in deployed spec"))
        continue
    new = cmd[:3] + [exe]
    if tuple(new) not in matches:
        unmigratable.append((rec["id"], app, f"{' '.join(new)} matches no deployed binding"))
        continue
    print(f"{'edit' if apply else 'plan'} {rec['id']} [{rec.get('state','?')}] "
          f"{rec.get('agent','?')}: {' '.join(cmd)} -> {' '.join(new)}")
    rec["cmd"] = new
    changed += 1

for rid, app, why in unmigratable:
    print(f"skip {rid} ({app}): {why}", file=sys.stderr)

if apply and changed:
    backup = f"{records_path}.bak-{time.strftime('%Y%m%d-%H%M%S')}"
    with open(records_path, "rb") as src, open(backup, "wb") as dst:
        dst.write(src.read())
    os.chmod(backup, 0o600)
    tmp = records_path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")
    os.chmod(tmp, os.stat(records_path).st_mode & 0o777)
    os.replace(tmp, records_path)
    print(f"migrate: {changed} record(s) rewritten; backup at {backup}")
else:
    print(f"migrate: {changed} record(s) {'rewritten' if apply else 'would change'}"
          f"{'' if apply else ' (dry run; pass --apply)'}")
print(f"migrate: {skipped} already-migrated record(s) skipped, "
      f"{len(unmigratable)} left for manual review")
PY
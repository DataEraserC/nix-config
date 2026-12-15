#!/usr/bin/env bash
# Migrate saved WebMux HYBRID SESSION RECORDS from the pre-proxy CodeArts
# commands to the proxy ones (nix-config chat binding switched to
# codearts-acp-proxy / codearts-intl-acp-proxy).
#
# Each hybrid record keeps the command it was launched with, and resume parses
# that snapshot instead of the current launch config (webmux
# internal/hybrid/recovery.go -> agents.Parse(rec.Cmd)). A record saved before
# the switch still names the vendor executable:
#   ["multi-instance", "codearts-acp", "1", "codearts-acp"]
# while the deployed binding's `match` is
#   ["multi-instance", "codearts-acp", "1", "codearts-acp-proxy"].
# Resuming such a record fails with:
#   混合会话请求无效: 记录中的命令不能用于混合会话: hybrid mode unavailable: unknown_agent
#
# The running server holds the records in memory and writes them back, so this
# script REFUSES to --apply against the live file while webmux.service is
# active. Run it after the new system is deployed, with the service stopped:
#
#   sudo systemctl stop webmux
#   bash scripts/migrations/20261215-205419-migrate-webmux-codearts-proxy-records.sh          # dry run
#   bash scripts/migrations/20261215-205419-migrate-webmux-codearts-proxy-records.sh --apply  # backup + rewrite
#   sudo systemctl start webmux
#
# Stopping webmux interrupts every running session (including the one you may
# be typing this from); they come back as resumable records.
#
# Only the executable token is rewritten: position 3 for the multi-instance
# form, position 0 for the direct form, and only when the old name is
# codearts-acp or codearts-intl-acp. A record is rewritten only when the new
# argv is one of the commands the DEPLOYED webmux unit actually declares
# (WEBMUX_ACP_AGENTS in the unit's Environment=), so every migrated record is
# guaranteed parseable. Records already naming the proxy, or naming something
# else, are left untouched and reported.
# Every other record field and file key stays semantically identical; only cmd
# changes. Idempotent: migrated records are skipped on the next run.
# A timestamped backup is written next to the file before any change.
#
# Options: --apply (default is a dry run), --records PATH (override the state
# file, for testing), --unit PATH (override the systemd unit to read bindings
# from).
set -euo pipefail

apply=0
records=/var/lib/webmux/webmux/hybrid-sessions.json
unit=/etc/systemd/system/webmux.service
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) apply=1 ;;
    --records) records=$2; shift ;;
    --unit) unit=$2; shift ;;
    *) echo "usage: $0 [--apply] [--records PATH] [--unit PATH]" >&2; exit 2 ;;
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

if [ ! -r "$records" ]; then
  echo "migrate: cannot read records file $records" >&2
  exit 1
fi
if [ ! -r "$unit" ]; then
  echo "migrate: cannot read webmux unit $unit (needed for the deployed bindings)" >&2
  exit 1
fi

APPLY=$apply RECORDS=$records UNIT=$unit python3 - <<'PY'
import json, os, shlex, sys, time

records_path = os.environ["RECORDS"]
unit_path = os.environ["UNIT"]
apply = os.environ["APPLY"] == "1"

# Each legacy executable and the proxy that replaces it at the same argv slot.
legacy = {
    "codearts-acp": "codearts-acp-proxy",
    "codearts-intl-acp": "codearts-intl-acp-proxy",
}

# Every argv the deployed service accepts, from the unit's WEBMUX_ACP_AGENTS
# environment declaration (systemd-escaped, one line).
accepted = set()
agents_found = False
env = []
with open(unit_path) as f:
    for line in f:
        line = line.rstrip("\n")
        if line.startswith("Environment="):
            env.extend(shlex.split(line[len("Environment="):]))
for word in env:
    if word.startswith("WEBMUX_ACP_AGENTS="):
        agents = json.loads(word.split("=", 1)[1])
        agents_found = True
        for agent in agents.values():
            for command in agent.get("commands", []):
                for key in ("match", "acp", "resume"):
                    if command.get(key):
                        accepted.add(tuple(command[key]))
        break
if not agents_found:
    sys.exit("migrate: unit declares no WEBMUX_ACP_AGENTS; is this the new deployment?")

with open(records_path) as f:
    doc = json.load(f)
records = doc.get("records", [])

changed, untouched, unmigratable = 0, 0, []
for rec in records:
    cmd = rec.get("cmd") or []
    if not cmd:
        continue
    if tuple(cmd) in accepted:
        untouched += 1
        continue
    slot = 3 if cmd[0] == "multi-instance" and len(cmd) > 3 else 0
    # In the multi-instance form slot 1 is the app name, which is itself
    # "codearts-acp"; only the executable slot (3) decides whether a record
    # still names the vendor binary.
    if cmd[slot] not in legacy:
        untouched += 1
        continue
    new = list(cmd)
    new[slot] = legacy[cmd[slot]]
    if tuple(new) not in accepted:
        unmigratable.append((rec["id"], " ".join(cmd), f"{' '.join(new)} matches no deployed binding"))
        continue
    print(f"{'edit' if apply else 'plan'} {rec['id']} [{rec.get('state','?')}] "
          f"{rec.get('agent','?')}: {' '.join(cmd)} -> {' '.join(new)}")
    rec["cmd"] = new
    changed += 1

for rid, cmd, why in unmigratable:
    print(f"skip {rid} ({cmd}): {why}", file=sys.stderr)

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
print(f"migrate: {untouched} record(s) already using the proxy or unrelated")
print(f"migrate: {len(unmigratable)} left for manual review")
PY

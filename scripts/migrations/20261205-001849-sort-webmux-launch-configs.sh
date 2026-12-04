#!/usr/bin/env bash
# Sort WebMux's launch-configs.json: the built-in launch presets stay on top
# in their current order, every other config follows in alphabetical order.
# The launch picker lists the file's array order ("creation order": the store
# appends every new config, webmux internal/launch/store.go) and WebMux has
# no reorder API, CLI command or UI, so reordering means rewriting the file
# offline. Re-run it when configs added since the last run pile up at the end.
#
# Like 20261203-151803-migrate-webmux-hybrid-records.sh, this script REFUSES
# to apply to the live file while webmux.service is active: the running server
# holds the list in memory and writes it back on every create/edit/delete, so
# an edit underneath it would be overwritten (or race its write). Run it as the
# login user, with the service stopped, then start the service:
#
#   sudo systemctl stop webmux
#   bash scripts/migrations/20261205-001849-sort-webmux-launch-configs.sh          # dry run
#   bash scripts/migrations/20261205-001849-sort-webmux-launch-configs.sh --apply  # backup + rewrite
#   sudo systemctl start webmux
#
# Stopping webmux interrupts every running session (including the one you may
# be typing this from); finish or detach them first. Do not run the script with
# sudo: the state files must stay owned by the service user.
#
# New order (a stable pass over the list; nothing is added, removed or edited):
#   1. the built-in presets, in their current relative order. A config counts
#      as built-in when its name is in PRESET_NAMES below, the criterion
#      `webmux launch-config restore` uses;
#   2. every other config, by name: case-insensitive, digit runs compared as
#      numbers (codebuddy-acp-2 before codebuddy-acp-10).
# Each config keeps its exact bytes (id, cmd, timestamps, ...), so sessions
# that reference a launch config by ID are unaffected. Idempotent: an already
# sorted file is reported and left alone.
# A timestamped backup is written next to the file before any change.
#
# PRESET_NAMES is what --apply sorts by: the service is stopped by then and
# WebMux lists its presets only through a running instance. While one is
# running (typically for the dry run) the script compares both lists and warns
# about built-ins it does not know - those would be sorted with your own
# configs; add them to PRESET_NAMES after a WebMux upgrade.
#
# Options: --apply (default is a dry run), --file PATH (override the state
# file, for testing). WEBMUX_BIN overrides the binary used to read the preset
# list.
set -euo pipefail

apply=0
file=/var/lib/webmux/webmux/launch-configs.json
config=/var/lib/webmux/config.toml
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) apply=1 ;;
    --file) file=$2; shift ;;
    *) echo "usage: $0 [--apply] [--file PATH]" >&2; exit 2 ;;
  esac
  shift
done

if [ "$(id -u)" = 0 ]; then
  echo "sort: run as the service user, not root (the files must stay owned by it)" >&2
  exit 1
fi
active=0
systemctl is-active --quiet webmux && active=1
# The server keeps the list in memory and persists on change; an offline edit
# of the LIVE file while it runs would be overwritten (or race its write).
# A --file copy elsewhere is safe to edit while the service runs (testing).
if [ "$apply" = 1 ] && [ "$file" = /var/lib/webmux/webmux/launch-configs.json ] \
  && [ "$active" = 1 ]; then
  echo "sort: webmux.service is active; stop it first: sudo systemctl stop webmux" >&2
  exit 1
fi
if [ ! -r "$file" ]; then
  echo "sort: cannot read launch configs file $file" >&2
  exit 1
fi

# The running instance is the only source of WebMux's real preset list; use
# its own binary, located the way the launch-config migration does.
live_presets=""
if [ "$active" = 1 ]; then
  webmux=${WEBMUX_BIN:-}
  if [ -z "$webmux" ]; then
    webmux=$(systemctl show webmux -p ExecStart --value | sed -n 's/.*path=\([^ ;]*\).*/\1/p' || true)
  fi
  if [ -x "$webmux" ]; then
    live_presets=$(XDG_STATE_HOME=/var/lib/webmux "$webmux" launch-config presets \
      --config "$config" --json 2>/dev/null || true)
  fi
fi

FILE=$file APPLY=$apply LIVE_PRESETS_JSON=$live_presets python3 - <<'PY'
import json, os, re, sys, tempfile, time

path = os.environ["FILE"]
apply = os.environ["APPLY"] == "1"

# WebMux's built-in launch presets (`webmux launch-config presets`, webmux-acp
# 0.20.0-unstable-2026-12-02). See the header before changing this set.
PRESET_NAMES = {
    "Shell", "Claude Code", "Codex CLI", "Antigravity CLI", "Cursor CLI",
    "GitHub Copilot CLI", "Open Code", "Qwen Code", "Kimi Code CLI",
    "CodeBuddy Code", "omp", "Qoder", "QoderCN", "Devin CLI",
}


def sort_key(name):
    """Alphabetical and case-insensitive, with digit runs as numbers."""
    key = []
    for i, part in enumerate(re.split(r"(\d+)", name.casefold())):
        # The tag keeps a text part from ever meeting a number part.
        key.append((i % 2, int(part) if i % 2 else part))
    return key, name


def spans(text):
    """(start, end, value) of every element in the top-level "configs" array."""
    decoder = json.JSONDecoder()
    out, i = [], text.index("[", text.index('"configs"')) + 1
    while True:
        ch = text[i]
        if ch == "]":
            return out
        if ch in " \n\t\r,":
            i += 1
            continue
        value, end = decoder.raw_decode(text, i)
        out.append((i, end, value))
        i = end


live = os.environ.get("LIVE_PRESETS_JSON", "")
shipped = None
if live:
    try:
        shipped = {preset["name"] for preset in json.loads(live)}
    except (KeyError, TypeError, ValueError):
        print("sort: cannot read the running instance's preset list; relying on PRESET_NAMES",
              file=sys.stderr)
if shipped:
    unknown = sorted(shipped - PRESET_NAMES)
    if unknown:
        print(f"sort: warning: built-in presets this script does not pin, so they would be "
              f"sorted with your own configs; add them to PRESET_NAMES: {unknown}", file=sys.stderr)

with open(path, "rb") as f:
    raw = f.read()
text = raw.decode("utf-8")
doc = json.loads(text)
# WebMux accepts a single file format ("upgrades are explicit"); so does this
# script, whose element re-join below knows only this layout.
if not isinstance(doc, dict) or list(doc) != ["v", "configs"] or doc["v"] != 2:
    sys.exit(f"sort: {path}: unexpected layout (want WebMux format v2: v + configs)")
elems = spans(text)
if len(elems) != len(doc["configs"]):
    sys.exit(f"sort: {path}: unexpected layout (config count mismatch)")
if len(elems) < 2:
    print(f"sort: {path}: {len(elems)} config(s), nothing to sort")
    sys.exit(0)
# Elements are re-joined with one constant separator, so every config keeps
# its exact bytes and the document keeps its size and shape.
separators = {text[a[1]:b[0]] for a, b in zip(elems, elems[1:])}
if len(separators) != 1:
    sys.exit(f"sort: {path}: non-uniform separators between configs: {separators!r}")
separator = separators.pop()
head, tail = text[: elems[0][0]], text[elems[-1][1] :]

old = [value for _, _, value in elems]
names = [c["name"] for c in old]
if len(set(names)) != len(names) or len({c["id"] for c in old}) != len(old):
    sys.exit(f"sort: {path}: duplicate name or id")
builtin = [k for k, c in enumerate(old) if c["name"] in PRESET_NAMES]          # relative order kept
own = sorted((k for k, c in enumerate(old) if c["name"] not in PRESET_NAMES),
             key=lambda k: sort_key(names[k]))
order = builtin + own

if order == list(range(len(old))):
    print(f"sort: {path} is already in the target order ({len(old)} configs); nothing to do")
    sys.exit(0)

moved = [n for n, k in enumerate(order) if n != k]
summary = (f"{len(moved)} of {len(old)} config(s) "
           f"({len(builtin)} built-in presets kept on top, {len(own)} others sorted)")
if not apply:
    for n, k in enumerate(order):
        was = f"  (was {k})" if n != k else ""
        print(f"{'move' if n != k else 'keep'} {n:>2}  {names[k]}{was}")
    print(f"sort: {summary} would move; dry run, pass --apply")
    sys.exit(0)

new_text = head + separator.join(text[elems[k][0]:elems[k][1]] for k in order) + tail
new_raw = new_text.encode("utf-8")
new_elems = spans(new_text)
if (sorted(text[a:b] for a, b, _ in elems) != sorted(new_text[a:b] for a, b, _ in new_elems)
        or len(new_raw) != len(raw)):
    sys.exit("sort: internal error: the rewritten file is not a pure permutation; nothing written")

backup = f"{path}.bak-{time.strftime('%Y%m%d-%H%M%S')}"
with open(path, "rb") as src, open(backup, "wb") as dst:
    dst.write(src.read())
os.chmod(backup, 0o600)
# Publish the way the server does (internal/statefile): temp file in the same
# directory, fsync, rename, fsync the directory.
directory = os.path.dirname(os.path.abspath(path))
fd, tmp = tempfile.mkstemp(prefix=".launch-configs-sort-", dir=directory)
try:
    os.fchmod(fd, os.stat(path).st_mode & 0o777)
    os.write(fd, new_raw)
    os.fsync(fd)
    os.close(fd)
    os.replace(tmp, path)
except BaseException:
    os.unlink(tmp)
    raise
dirfd = os.open(directory, os.O_RDONLY)
os.fsync(dirfd)
os.close(dirfd)

with open(path, "rb") as f:
    if f.read() != new_raw:
        sys.exit(f"sort: post-write verification failed; restore from {backup}")
print(f"sort: {summary} moved; backup at {backup}")
print("sort: start the service to load the new order: sudo systemctl start webmux")
PY

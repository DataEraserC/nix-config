#!/usr/bin/env python3
"""Build an agent documentation tree from a JSON manifest.

Manifest contract (version 1), shared by the Nix generator module and
non-Nix consumers:

    {
      "version": 1,
      "entries": {
        ".":            {"summary": "...", "body": "<text or source path>"},
        "dir":          {"summary": "...", "body": "..."},
        "dir/file.md":  {"summary": "...", "source": "<path>"}
      }
    }

Keys are tree-relative node paths. A key ending in ".md" is a leaf file
(requires "source" or "body"); any other key is a directory node whose
optional "body" becomes the header of its generated index.md. "." is the
root node. "summary" is a one-line description shown next to the node's
link in its parent index.md. "source" paths are resolved against the
manifest's directory when relative (Nix passes absolute store paths).

Every directory, including the root, gets a generated index.md listing
its children with links and summaries. Output is deterministic: sorted
entries, no timestamps. The script uses only the standard library and
has no Nix dependency.
"""

import argparse
import json
import shutil
import sys
from pathlib import Path, PurePosixPath


class ManifestError(Exception):
    pass


def validate(entries):
    """Check node paths and kinds; return the set of explicit directory keys."""
    if not isinstance(entries, dict):
        raise ManifestError("entries must be an object")
    dirs = set()
    files = set()
    for key, node in entries.items():
        p = PurePosixPath(key)
        if key != "." and (p.is_absolute() or ".." in p.parts or str(p) != key):
            raise ManifestError(f"invalid node path: {key!r}")
        if p.name == "index.md":
            raise ManifestError(f"index.md is a reserved name: {key!r}")
        if not isinstance(node, dict):
            raise ManifestError(f"entry {key!r} must be an object")
        if key.endswith(".md"):
            if "source" not in node and "body" not in node:
                raise ManifestError(f"leaf {key!r} needs 'source' or 'body'")
            files.add(key)
        else:
            if "source" in node:
                raise ManifestError(f"directory node {key!r} must not have 'source'")
            dirs.add(key)
    # A path cannot be both a file and a directory prefix.
    for f in files:
        for other in dirs | files:
            if other != f and other.startswith(f + "/"):
                raise ManifestError(f"path conflict: {f!r} is a file but prefixes {other!r}")
    return dirs


def collect_dirs(entries):
    """All directories: explicit nodes plus implicit parents of every node."""
    dirs = {"."}
    for key in entries:
        p = PurePosixPath(key)
        parents = p.parents if key != "." else []
        for parent in parents:
            dirs.add(str(parent))
        if not key.endswith(".md") and key != ".":
            dirs.add(key)
    return dirs


def render_index(dir_key, entries, dirs):
    lines = []
    node = entries.get(dir_key, {})
    header = node.get("body")
    title = "Agent documentation" if dir_key == "." else dir_key
    lines.append(f"# {title}")
    lines.append("")
    if header:
        lines.append(header.rstrip())
        lines.append("")
    children_dirs = sorted(
        d for d in dirs if d != "." and str(PurePosixPath(d).parent) == dir_key
    )
    children_files = sorted(
        f for f in entries if f.endswith(".md") and str(PurePosixPath(f).parent) == dir_key
    )
    if children_dirs:
        lines.append("## Directories")
        lines.append("")
        for d in children_dirs:
            name = PurePosixPath(d).name
            summary = entries.get(d, {}).get("summary", "")
            suffix = f": {summary}" if summary else ""
            lines.append(f"- [{name}]({name}/index.md){suffix}")
        lines.append("")
    if children_files:
        lines.append("## Documents")
        lines.append("")
        for f in children_files:
            name = PurePosixPath(f).name
            summary = entries[f].get("summary", "")
            suffix = f": {summary}" if summary else ""
            lines.append(f"- [{name}]({name}){suffix}")
        lines.append("")
    return "\n".join(lines).rstrip() + "\n"


def build(manifest_path, out_dir):
    manifest_path = Path(manifest_path)
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("version") != 1:
        raise ManifestError(f"unsupported manifest version: {manifest.get('version')!r}")
    entries = manifest.get("entries", {})
    validate(entries)
    dirs = collect_dirs(entries)

    out = Path(out_dir)
    for d in sorted(dirs):
        target = out if d == "." else out / d
        target.mkdir(parents=True, exist_ok=True)
    for key in sorted(entries):
        node = entries[key]
        if not key.endswith(".md"):
            continue
        dest = out / key
        if "source" in node:
            src = Path(node["source"])
            if not src.is_absolute():
                src = manifest_path.parent / src
            shutil.copyfile(src, dest)
        else:
            dest.write_text(node["body"], encoding="utf-8")
    for d in sorted(dirs):
        target = out if d == "." else out / d
        (target / "index.md").write_text(render_index(d, entries, dirs), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    try:
        build(args.manifest, args.out)
    except ManifestError as e:
        print(f"manifest error: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
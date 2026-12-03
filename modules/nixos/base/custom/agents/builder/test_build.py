"""Unit tests for build.py: index generation, validation, determinism."""

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import build


def write_manifest(tmp, entries, version=1):
    path = Path(tmp) / "manifest.json"
    path.write_text(json.dumps({"version": version, "entries": entries}), encoding="utf-8")
    return path


class BuildTest(unittest.TestCase):
    def build_tree(self, entries, out_name="out"):
        tmp = tempfile.mkdtemp()
        manifest = write_manifest(tmp, entries)
        out = Path(tmp) / out_name
        build.build(manifest, out)
        return out

    def test_root_and_nested_indexes(self):
        out = self.build_tree(
            {
                ".": {"body": "Read this index first."},
                "git-delivery": {"summary": "commit attribution."},
                "git-delivery/assisted-by.md": {
                    "summary": "Assisted-by trailer rules.",
                    "body": "# Attribution\n",
                },
            }
        )
        root = (out / "index.md").read_text()
        self.assertIn("Read this index first.", root)
        self.assertIn("[git-delivery](git-delivery/index.md): commit attribution.", root)
        sub = (out / "git-delivery" / "index.md").read_text()
        self.assertIn("[assisted-by.md](assisted-by.md): Assisted-by trailer rules.", sub)
        self.assertEqual((out / "git-delivery" / "assisted-by.md").read_text(), "# Attribution\n")

    def test_implicit_directories(self):
        out = self.build_tree({"a/b/c.md": {"summary": "deep", "body": "x"}})
        self.assertTrue((out / "a" / "index.md").exists())
        self.assertTrue((out / "a" / "b" / "index.md").exists())
        self.assertIn("[b](b/index.md)", (out / "a" / "index.md").read_text())

    def test_source_relative_to_manifest(self):
        tmp = tempfile.mkdtemp()
        src = Path(tmp) / "doc.md"
        src.write_text("from source", encoding="utf-8")
        manifest = write_manifest(tmp, {"doc.md": {"summary": "s", "source": "doc.md"}})
        out = Path(tmp) / "out"
        build.build(manifest, out)
        self.assertEqual((out / "doc.md").read_text(), "from source")

    def test_deterministic(self):
        entries = {
            "z.md": {"summary": "z", "body": "z"},
            "a.md": {"summary": "a", "body": "a"},
            "d": {"summary": "dir"},
        }
        out1 = self.build_tree(entries, "out1")
        out2 = self.build_tree(entries, "out2")
        files1 = {p.relative_to(out1): p.read_bytes() for p in out1.rglob("*") if p.is_file()}
        files2 = {p.relative_to(out2): p.read_bytes() for p in out2.rglob("*") if p.is_file()}
        self.assertEqual(files1, files2)

    def test_rejects_reserved_index(self):
        with self.assertRaises(build.ManifestError):
            self.build_tree({"index.md": {"body": "x"}})

    def test_rejects_path_traversal(self):
        for key in ("../x.md", "/abs.md", "a/../b.md"):
            with self.assertRaises(build.ManifestError):
                self.build_tree({key: {"body": "x"}})

    def test_rejects_file_dir_conflict(self):
        with self.assertRaises(build.ManifestError):
            self.build_tree({"a.md": {"body": "x"}, "a.md/b.md": {"body": "y"}})

    def test_rejects_leaf_without_body(self):
        with self.assertRaises(build.ManifestError):
            self.build_tree({"a.md": {"summary": "no body"}})

    def test_rejects_bad_version(self):
        tmp = tempfile.mkdtemp()
        manifest = write_manifest(tmp, {}, version=2)
        with self.assertRaises(build.ManifestError):
            build.build(manifest, Path(tmp) / "out")

    def test_cli_exit_code_on_error(self):
        tmp = tempfile.mkdtemp()
        manifest = write_manifest(tmp, {"index.md": {"body": "x"}})
        proc = subprocess.run(
            [sys.executable, str(Path(build.__file__)), "--manifest", str(manifest),
             "--out", str(Path(tmp) / "out")],
            capture_output=True, text=True,
        )
        self.assertEqual(proc.returncode, 1)
        self.assertIn("manifest error", proc.stderr)


if __name__ == "__main__":
    unittest.main()
"""Focused tests for the Codeg multi-instance archive helpers."""

import importlib.util
import io
import json
import tarfile
import tempfile
import unittest
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

ROOT = Path(__file__).resolve().parent


def load_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, ROOT / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


archives = load_module("codeg_agent_archives", "codeg-agent-archives.py")
register = load_module("codeg_register_agents", "codeg-register-agents.py")


DEFINITION = {
    "registryId": "multi-instance-codebuddy-acp-1",
    "name": "CodeBuddy ACP 1",
    "description": "test agent",
    "version": "mi-0123456789ab",
    "app": "codebuddy-acp",
    "instance": "1",
    "executable": "codebuddy-acp",
    "args": ["--acp"],
    "pretrust": [],
    "platform": "linux-x86_64",
    "distributionKind": "binary",
    "source": "manual",
    "supportsMcp": True,
    "spec": {
        "binary": {
            "linux-x86_64": {
                "archive": "http://127.0.0.1:1117/archive",
                "cmd": "./codeg-agent",
                "args": [],
            }
        }
    },
}


class ArchiveTests(unittest.TestCase):
    def test_direct_wrapper_forwards_to_current_multi_instance(self):
        script = archives.wrapper_script(DEFINITION).decode()
        self.assertEqual(
            script,
            '#!/bin/sh\nexec multi-instance codebuddy-acp 1 codebuddy-acp --acp "$@"\n',
        )

    def test_pretrust_runs_in_the_same_sandbox(self):
        definition = dict(DEFINITION)
        definition.update(
            {
                "app": "codearts-acp",
                "instance": "2",
                "executable": "codearts-acp",
                "args": ["acp"],
                "pretrust": ["multi-instance", "codearts-acp", "2", "codearts-trust"],
            }
        )
        script = archives.wrapper_script(definition).decode()
        self.assertIn("multi-instance codearts-acp 2 sh -c", script)
        self.assertIn("codearts-trust\nexec codearts-acp acp", script)

    def test_archive_contains_one_executable(self):
        payload = archives.archive_bytes(DEFINITION)
        with tarfile.open(fileobj=io.BytesIO(payload), mode="r:gz") as archive:
            members = archive.getmembers()
            self.assertEqual([member.name for member in members], ["codeg-agent"])
            self.assertEqual(members[0].mode, 0o755)
            self.assertEqual(
                archive.extractfile(members[0]).read(),
                archives.wrapper_script(DEFINITION),
            )

    def test_definition_validation_rejects_duplicates_and_unsafe_names(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "definitions.json"
            path.write_text(json.dumps([DEFINITION, DEFINITION]))
            with self.assertRaisesRegex(ValueError, "duplicate"):
                archives.load_definitions(path)

            unsafe = dict(DEFINITION)
            unsafe["instance"] = "../escape"
            path.write_text(json.dumps([unsafe]))
            with self.assertRaisesRegex(ValueError, "unsafe instance"):
                archives.load_definitions(path)

    def test_token_file_is_private_and_stable(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "token"
            archives.ensure_token(path)
            first = path.read_text()
            archives.ensure_token(path)
            self.assertEqual(path.read_text(), first)
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)


class RegistrationTests(unittest.TestCase):
    def test_archive_url_keeps_get_parameters_and_tar_suffix(self):
        params = register.registration_params(DEFINITION, "secret-token")
        archive = params["params"]["spec"]["binary"]["linux-x86_64"]["archive"]
        self.assertTrue(archive.endswith(".tar.gz"), archive)
        query = parse_qs(urlsplit(archive).query)
        self.assertEqual(query["token"], ["secret-token"])
        self.assertEqual(query["app"], ["codebuddy-acp"])
        self.assertEqual(query["instance"], ["1"])
        self.assertEqual(query["file"], ["codeg-agent.tar.gz"])

    def test_registration_does_not_mutate_the_manifest(self):
        before = json.dumps(DEFINITION, sort_keys=True)
        register.registration_params(DEFINITION, "secret-token")
        self.assertEqual(json.dumps(DEFINITION, sort_keys=True), before)

    def test_codeg_token_parser(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "env"
            path.write_text("# comment\nCODEG_TOKEN=abc123\n")
            self.assertEqual(register.read_codeg_token(path), "abc123")


if __name__ == "__main__":
    unittest.main()

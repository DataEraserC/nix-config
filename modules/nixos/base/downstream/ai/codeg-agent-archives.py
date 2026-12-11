"""Serve codeg binary-channel archives for allowlisted multi-instance agents."""

import argparse
import gzip
import hmac
import io
import json
import os
import re
import secrets
import shlex
import sys
import tarfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

SAFE_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+-]*\Z")
SAFE_INSTANCE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*\Z")
SAFE_TOKEN = re.compile(r"[A-Za-z0-9_-]+\Z")
ARCHIVE_NAME = "codeg-agent.tar.gz"


class RequestError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status


def require_string(value, label):
    if not isinstance(value, str) or not value:
        raise ValueError(f"{label} must be a non-empty string")
    return value


def require_argv(value, label):
    if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
        raise ValueError(f"{label} must be an array of strings")
    return value


def load_definitions(path):
    raw = json.loads(Path(path).read_text())
    if not isinstance(raw, list):
        raise TypeError("definitions must be a JSON array")

    definitions = {}
    for item in raw:
        if not isinstance(item, dict):
            raise TypeError("each definition must be an object")
        app = require_string(item.get("app"), "app")
        instance = require_string(item.get("instance"), "instance")
        executable = require_string(item.get("executable"), "executable")
        args = require_argv(item.get("args", []), "args")
        pretrust = require_argv(item.get("pretrust", []), "pretrust")

        if not SAFE_NAME.fullmatch(app) or not SAFE_NAME.fullmatch(executable):
            raise ValueError(f"unsafe app or executable in definition: {app!r}")
        if not SAFE_INSTANCE.fullmatch(instance) or instance in {".", ".."}:
            raise ValueError(f"unsafe instance in definition: {instance!r}")
        if pretrust:
            if len(pretrust) < 4 or pretrust[:3] != ["multi-instance", app, instance]:
                raise ValueError(f"pretrust does not match {app}/{instance}")
            if not SAFE_NAME.fullmatch(pretrust[3]):
                raise ValueError(f"unsafe pretrust executable for {app}/{instance}")

        key = (app, instance)
        if key in definitions:
            raise ValueError(f"duplicate definition for {app}/{instance}")
        definitions[key] = {
            "app": app,
            "instance": instance,
            "executable": executable,
            "args": args,
            "pretrust": pretrust,
        }
    return definitions


def ensure_token(path):
    path = Path(path)
    if path.exists() and path.stat().st_size > 0:
        return
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        os.fchmod(fd, 0o600)
        os.write(fd, (secrets.token_hex(24) + "\n").encode())
    finally:
        os.close(fd)


def read_token(path):
    token = Path(path).read_text().strip()
    if not SAFE_TOKEN.fullmatch(token):
        raise ValueError("archive token file is empty or malformed")
    return token


def shell_argv(argv):
    return " ".join(shlex.quote(item) for item in argv)


def wrapper_script(definition):
    prefix = ["multi-instance", definition["app"], definition["instance"]]
    agent = [definition["executable"], *definition["args"]]
    if definition["pretrust"]:
        trust = definition["pretrust"][3:]
        inner = "set -e\n" + shell_argv(trust) + "\nexec " + shell_argv(agent) + ' "$@"'
        command = [*prefix, "sh", "-c", inner, "sh"]
    else:
        command = [*prefix, *agent]
    return ("#!/bin/sh\nexec " + shell_argv(command) + ' "$@"\n').encode()


def archive_bytes(definition):
    script = wrapper_script(definition)
    output = io.BytesIO()
    with (
        gzip.GzipFile(fileobj=output, mode="wb", mtime=0) as compressed,
        tarfile.open(fileobj=compressed, mode="w") as archive,
    ):
        info = tarfile.TarInfo("codeg-agent")
        info.size = len(script)
        info.mode = 0o755
        info.mtime = 0
        info.uid = 0
        info.gid = 0
        info.uname = ""
        info.gname = ""
        archive.addfile(info, io.BytesIO(script))
    return output.getvalue()


def make_handler(definitions, token_file):
    class Handler(BaseHTTPRequestHandler):
        server_version = "codeg-agent-archives"
        sys_version = ""

        def log_message(self, fmt, *args):
            # The capability token is a query parameter; never put it in logs.
            path = self.path.split("?", 1)[0]
            sys.stderr.write(f"{self.address_string()} {self.command} {path}\n")

        def send_payload(self, status, payload, content_type):
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(payload)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(payload)

        def do_GET(self):
            try:
                self.handle_get()
            except RequestError as error:
                self.send_payload(
                    error.status, f"{error}\n".encode(), "text/plain; charset=utf-8"
                )
            except Exception as error:  # noqa: BLE001 - keep serving after a handler failure
                sys.stderr.write(f"request failed: {error}\n")
                self.send_payload(
                    500, b"internal server error\n", "text/plain; charset=utf-8"
                )

        def handle_get(self):
            request = urlsplit(self.path)
            if request.path != "/archive":
                raise RequestError(404, "not found")

            try:
                token = read_token(token_file)
            except (OSError, ValueError) as error:
                raise RequestError(
                    503, f"archive token unavailable: {error}"
                ) from error

            params = parse_qs(request.query, keep_blank_values=True)
            expected = {"token", "app", "instance", "file"}
            if set(params) != expected or any(
                len(values) != 1 for values in params.values()
            ):
                raise RequestError(
                    400, "expected exactly token, app, instance and file"
                )
            if not hmac.compare_digest(params["token"][0], token):
                raise RequestError(403, "forbidden")
            if params["file"][0] != ARCHIVE_NAME:
                raise RequestError(400, "unsupported archive name")

            definition = definitions.get((params["app"][0], params["instance"][0]))
            if definition is None:
                raise RequestError(404, "agent is not allowlisted")

            self.send_payload(
                200,
                archive_bytes(definition),
                "application/gzip",
            )

    return Handler


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--definitions", required=True)
    parser.add_argument("--token-file", required=True)
    parser.add_argument("--port", required=True, type=int)
    args = parser.parse_args()

    definitions = load_definitions(args.definitions)
    ensure_token(args.token_file)
    read_token(args.token_file)
    handler = make_handler(definitions, args.token_file)
    server = ThreadingHTTPServer(("127.0.0.1", args.port), handler)
    server.daemon_threads = True
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()

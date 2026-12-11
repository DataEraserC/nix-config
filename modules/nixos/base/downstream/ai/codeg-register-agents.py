"""Upsert codeg custom agents backed by the local multi-instance archive server."""

import argparse
import json
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ARCHIVE_NAME = "codeg-agent.tar.gz"


def read_codeg_token(path):
    for raw in Path(path).read_text().splitlines():
        line = raw.strip()
        if line.startswith("CODEG_TOKEN="):
            token = line.removeprefix("CODEG_TOKEN=").strip()
            if token:
                return token
    raise ValueError(f"CODEG_TOKEN not found in {path}")


def read_archive_token(path):
    token = Path(path).read_text().strip()
    if not token:
        raise ValueError(f"archive token is empty in {path}")
    return token


def load_definitions(path):
    definitions = json.loads(Path(path).read_text())
    if not isinstance(definitions, list):
        raise TypeError("definitions must be a JSON array")
    return definitions


def registration_params(definition, archive_token):
    archive = definition["spec"]["binary"][definition["platform"]]["archive"]
    query = urllib.parse.urlencode(
        {
            "token": archive_token,
            "app": definition["app"],
            "instance": definition["instance"],
            # codeg chooses the extractor from the original URL string, so the
            # final query value must itself end in .tar.gz.
            "file": ARCHIVE_NAME,
        }
    )
    spec = json.loads(json.dumps(definition["spec"]))
    spec["binary"][definition["platform"]]["archive"] = f"{archive}?{query}"
    return {
        "params": {
            "registryId": definition["registryId"],
            "name": definition["name"],
            "description": definition["description"],
            "version": definition["version"],
            "distributionKind": definition["distributionKind"],
            "spec": spec,
            "source": definition["source"],
            "supportsMcp": definition["supportsMcp"],
        }
    }


def post_definition(opener, api, params, token, timeout):
    request = urllib.request.Request(
        api.rstrip("/") + "/api/acp_save_custom_agent",
        data=json.dumps(params).encode(),
        headers={
            "Authorization": "Bearer " + token,
            "Content-Type": "application/json",
        },
        method="POST",
    )
    with opener.open(request, timeout=timeout) as response:
        return response.status, response.read()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--api", required=True)
    parser.add_argument("--codeg-token-file", required=True)
    parser.add_argument("--archive-token-file", required=True)
    parser.add_argument("--definitions", required=True)
    parser.add_argument("--timeout", type=int, default=90)
    args = parser.parse_args()

    definitions = load_definitions(args.definitions)
    if not definitions:
        return

    codeg_token = read_codeg_token(args.codeg_token_file)
    archive_token = read_archive_token(args.archive_token_file)
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    deadline = time.monotonic() + args.timeout
    pending = list(definitions)
    last_error = None

    while pending and time.monotonic() < deadline:
        remaining = []
        for definition in pending:
            params = registration_params(definition, archive_token)
            try:
                status, body = post_definition(
                    opener, args.api, params, codeg_token, timeout=5
                )
                if 200 <= status < 300:
                    print(
                        f"registered {definition['registryId']} ({definition['version']})"
                    )
                else:
                    remaining.append(definition)
                    last_error = f"HTTP {status}: {body.decode(errors='replace')}"
            except urllib.error.HTTPError as error:
                body = error.read().decode(errors="replace")
                if 400 <= error.code < 500 and error.code != 429:
                    raise SystemExit(
                        f"registering {definition['registryId']} failed: HTTP {error.code}: {body}"
                    ) from error
                remaining.append(definition)
                last_error = f"HTTP {error.code}: {body}"
            except (urllib.error.URLError, TimeoutError, OSError) as error:
                remaining.append(definition)
                last_error = str(error)
        pending = remaining
        if pending:
            time.sleep(1)

    if pending:
        ids = ", ".join(item["registryId"] for item in pending)
        raise SystemExit(f"timed out registering codeg agents ({ids}): {last_error}")


if __name__ == "__main__":
    main()

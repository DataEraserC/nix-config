# /tmp is host-visible and transient

`/tmp` inside the agent environment is the host's `/tmp`: files written to `/tmp/<name>` are visible
and openable at the same path on the host, so deliverables handed to the user may be written there.
They do not survive reboot or host temporary-file cleanup; keep anything that must persist in the
workspace or another persistent, user-visible location.

Some program-private paths under `/tmp` are isolated per instance by `multi-instance` (for example
`/tmp/dcli-<uid>` and `/tmp/openclaw*`) and are NOT visible on the host at that path. Never put
deliverables there.

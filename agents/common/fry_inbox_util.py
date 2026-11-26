"""Load recent fry inbox traffic (shared by fry-board and agent-lounge)."""

from __future__ import annotations

import os
import subprocess

FRY_BIN = os.environ.get("FRY_BIN", "fry")
FRY_DATA = os.environ.get("FRY_DATA_DIR", "/var/lib/nanovm/fry")


def fry_cmd(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [FRY_BIN, "--data", FRY_DATA, *args],
        capture_output=True,
        text=True,
        check=False,
    )


def parse_inbox_lines(text: str) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    for line in text.splitlines():
        if not line.strip():
            continue
        parts = line.split("\t", 4)
        if len(parts) < 5:
            continue
        msg_id, flag, from_a, to_a, body = parts
        rows.append(
            {
                "id": msg_id.strip(),
                "flag": flag.strip(),
                "from": from_a.strip(),
                "to": to_a.strip(),
                "body": body.strip(),
            }
        )
    return rows


def discover_agent_ids(*, exclude: tuple[str, ...] = ("fry-board",)) -> list[str]:
    root = os.environ.get("NANOVM_ROOT", "/opt/nanovm")
    agents_dir = os.path.join(root, "agents")
    ids: list[str] = []
    if not os.path.isdir(agents_dir):
        return ids
    for name in sorted(os.listdir(agents_dir)):
        if name in exclude:
            continue
        mf = os.path.join(agents_dir, name, "manifest.yaml")
        if os.path.isfile(mf):
            ids.append(name)
    return ids


def load_recent_chatter(max_messages: int = 30) -> list[dict[str, str]]:
    seen: set[str] = set()
    merged: list[dict[str, str]] = []
    recipients = ["fry-board", "*", *discover_agent_ids()]
    for who in recipients:
        proc = fry_cmd("inbox", who, "--all")
        if proc.returncode != 0:
            continue
        for row in parse_inbox_lines(proc.stdout):
            if row["id"] in seen:
                continue
            seen.add(row["id"])
            merged.append(row)
    if max_messages <= 0:
        return merged
    return merged[-max_messages:]


def fry_get_global(key: str) -> str:
    proc = fry_cmd("get", "global", key)
    if proc.returncode != 0:
        return ""
    return (proc.stdout or "").strip()


def fry_put_global(key: str, value: str) -> None:
    fry_cmd("put", "global", key, value)


def fry_send(from_agent: str, to: str, body: str) -> None:
    fry_cmd("send", from_agent, to, body)
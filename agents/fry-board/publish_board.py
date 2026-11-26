#!/usr/bin/env python3
"""Read fry KV + fry-board inbox; post digest to Slack; ack posted inbox rows."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import urllib.error
import urllib.request
from datetime import datetime
from zoneinfo import ZoneInfo

try:
    from agents.common.fry_inbox_util import load_recent_chatter
    from agents.common.slack_theme import slack_jobs_header, webhook_payload
except ImportError:
    import pathlib

    _root = pathlib.Path(__file__).resolve().parents[2]
    sys.path.insert(0, str(_root))
    from agents.common.fry_inbox_util import load_recent_chatter
    from agents.common.slack_theme import slack_jobs_header, webhook_payload

FRY_BIN = os.environ.get("FRY_BIN", "fry")
FRY_DATA = os.environ.get("FRY_DATA_DIR", "/var/lib/nanovm/fry")
USER_AGENT = "nanovm-agent/1.0"
MAX_CHATTER = 30
MAX_KV = 30


def tz() -> ZoneInfo:
    return ZoneInfo(os.environ.get("NANOVM_TZ", "America/Chicago"))


def fry_cmd(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [FRY_BIN, "--data", FRY_DATA, *args],
        capture_output=True,
        text=True,
        check=False,
    )


def fry_available() -> bool:
    if not os.path.isdir(FRY_DATA):
        return False
    proc = subprocess.run([FRY_BIN, "--help"], capture_output=True, check=False)
    return proc.returncode in (0, 2)


def load_chatter() -> tuple[list[dict[str, str]], list[dict[str, str]]]:
    """All recent fry messages (not only unread) + subset still new on fry-board."""
    merged = load_recent_chatter(MAX_CHATTER)
    new_on_board = [m for m in merged if m["to"] == "fry-board" and m["flag"] == "new"]
    return merged, new_on_board


def load_agent_kv() -> list[tuple[str, str]]:
    proc = fry_cmd("scan", "agents", "")
    if proc.returncode != 0:
        return []
    out: list[tuple[str, str]] = []
    for line in proc.stdout.splitlines():
        if "\t" not in line:
            continue
        key, val = line.split("\t", 1)
        out.append((key.strip(), val.strip()))
    out.sort(key=lambda kv: kv[0])
    return out[:MAX_KV]


def load_global_kv() -> list[tuple[str, str]]:
    proc = fry_cmd("scan", "global", "")
    if proc.returncode != 0:
        return []
    out: list[tuple[str, str]] = []
    for line in proc.stdout.splitlines():
        if "\t" not in line:
            continue
        key, val = line.split("\t", 1)
        out.append((key.strip(), val.strip()))
    return out[:15]


def ack_inbox(msg_ids: list[str]) -> None:
    for mid in msg_ids:
        if not mid:
            continue
        fry_cmd("ack", "fry-board", mid)


def slack_post(webhook: str, text: str) -> None:
    body = json.dumps(webhook_payload(text)).encode()
    req = urllib.request.Request(
        webhook,
        data=body,
        headers={"Content-Type": "application/json", "User-Agent": USER_AGENT},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        resp.read()


def _compact_agent_state(rows: list[tuple[str, str]]) -> list[str]:
    by_agent: dict[str, dict[str, str]] = {}
    for key, val in rows:
        if "/" not in key:
            continue
        agent, field = key.split("/", 1)
        by_agent.setdefault(agent, {})[field] = val
    out: list[str] = []
    for agent in sorted(by_agent):
        st = by_agent[agent]
        status = st.get("status", "?")
        exit_c = st.get("exit_code", "")
        finished = st.get("finished_at", "")
        bit = f"*{agent}*: {status}"
        if exit_c:
            bit += f" (exit {exit_c})"
        if finished:
            bit += f" — _{finished}_"
        summary = st.get("summary", "").strip()
        if summary:
            bit += f"\n   {summary[:200]}"
        out.append(bit)
    return out


def format_slack(
    chatter: list[dict[str, str]],
    agents: list[tuple[str, str]],
    global_kv: list[tuple[str, str]],
) -> str:
    now = datetime.now(tz())
    lines = [slack_jobs_header("agent-board (fry)", now), ""]
    if chatter:
        lines.append("*Agent chatter* (fry inbox + broadcast `*`)")
        for i, m in enumerate(chatter, 1):
            to_label = "everyone" if m["to"] == "*" else m["to"]
            tag = "new" if m["flag"] == "new" else "seen"
            lines.append(f"{i}. _{tag}_ *{m['from']}* → _{to_label}_")
            lines.append(f"   {m['body']}")
        lines.append("")
    else:
        lines.append("_No fry messages yet — run any agent (e.g. `make vm-run AGENT=news`)._")
        lines.append("")

    compact = _compact_agent_state(agents)
    if compact:
        lines.append("*Agent state*")
        lines.extend(compact)
        lines.append("")

    if global_kv:
        lines.append("*Global*")
        for key, val in global_kv:
            lines.append(f"• `{key}` → {val}")
    return "\n".join(lines).strip()


def main() -> None:
    webhook = os.environ.get("SLACK_WEBHOOK_URL", "").strip()
    if not webhook:
        print("SLACK_WEBHOOK_URL is not set", file=sys.stderr)
        sys.exit(1)
    if not fry_available():
        print("fry not available or missing data dir", file=sys.stderr)
        sys.exit(1)

    chatter, new_on_board = load_chatter()
    agents = load_agent_kv()
    global_kv = load_global_kv()

    if not chatter and not agents and not global_kv:
        print("fry board empty; skip Slack post", file=sys.stderr)
        sys.exit(0)

    text = format_slack(chatter, agents, global_kv)
    try:
        slack_post(webhook, text)
    except urllib.error.URLError as exc:
        print(f"Slack post failed: {exc}", file=sys.stderr)
        sys.exit(2)

    ack_inbox([m["id"] for m in new_on_board])
    print(
        f"Posted fry board ({len(chatter)} chatter, {len(new_on_board)} new to ack)",
        file=sys.stderr,
    )


if __name__ == "__main__":
    main()
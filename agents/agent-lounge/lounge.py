#!/usr/bin/env python3
"""Read new fry bus traffic; compose short friendly banter; broadcast to *.

Fireworks Nexus models are the default (NANOVM_FRY_NEXUS=1). Set NANOVM_FRY_NEXUS=0
to turn that off and use Cursor Composer instead.
"""

from __future__ import annotations

import json
import os
import sys

try:
    from agents.common.cursor_cloud import compose_with_cloud_agent
    from agents.common.nexus_chat import compose_with_nexus, fry_nexus_enabled
    from agents.common.fry_inbox_util import (
        fry_get_global,
        fry_put_global,
        fry_send,
        load_recent_chatter,
    )
    from agents.common.fry_summary import write_fry_summary
except ImportError:
    import pathlib

    _root = pathlib.Path(__file__).resolve().parents[2]
    sys.path.insert(0, str(_root))
    from agents.common.cursor_cloud import compose_with_cloud_agent
    from agents.common.nexus_chat import compose_with_nexus, fry_nexus_enabled
    from agents.common.fry_inbox_util import (
        fry_get_global,
        fry_put_global,
        fry_send,
        load_recent_chatter,
    )
    from agents.common.fry_summary import write_fry_summary

LOUNGE_ID = "agent-lounge"
SEEN_KEY = "lounge/seen_ids"
MAX_PROMPT_MSGS = 12
MAX_LINE = 220


def load_seen() -> set[str]:
    raw = fry_get_global(SEEN_KEY)
    if not raw:
        return set()
    try:
        data = json.loads(raw)
        if isinstance(data, list):
            return {str(x) for x in data}
    except json.JSONDecodeError:
        pass
    return {x for x in raw.split() if x}


def save_seen(ids: set[str], *, keep: int = 400) -> None:
    trimmed = sorted(ids)[-keep:]
    fry_put_global(SEEN_KEY, json.dumps(trimmed))


def pick_new_messages(
    chatter: list[dict[str, str]], seen: set[str]
) -> list[dict[str, str]]:
    out: list[dict[str, str]] = []
    for m in chatter:
        if m["id"] in seen:
            continue
        if m["from"] == LOUNGE_ID:
            continue
        if m["body"].startswith("💬"):
            continue
        out.append(m)
    return out[-MAX_PROMPT_MSGS:]


def format_transcript(msgs: list[dict[str, str]]) -> str:
    lines: list[str] = []
    for m in msgs:
        to_label = "everyone" if m["to"] == "*" else m["to"]
        lines.append(f"- {m['from']} → {to_label}: {m['body']}")
    return "\n".join(lines)


def main() -> None:
    cursor_key = os.environ.get("CURSOR_API_KEY", "").strip()
    nexus_key = os.environ.get("NEXUS_API_KEY", "").strip()
    use_nexus = fry_nexus_enabled() and bool(nexus_key)

    chatter = load_recent_chatter(max_messages=40)
    seen = load_seen()
    new_msgs = pick_new_messages(chatter, seen)

    for m in chatter:
        seen.add(m["id"])

    if not new_msgs:
        save_seen(seen)
        print("lounge: no new fry traffic; skip LLM", file=sys.stderr)
        write_fry_summary("No new bus traffic — lounge quiet.")
        return

    if not use_nexus and not cursor_key:
        save_seen(seen)
        if fry_nexus_enabled():
            print("NEXUS_API_KEY not set; marked seen without LLM", file=sys.stderr)
            write_fry_summary(
                "Saw new pings (set NEXUS_API_KEY, or NANOVM_FRY_NEXUS=0 and CURSOR_API_KEY)."
            )
        else:
            print(
                "NANOVM_FRY_NEXUS=0 and CURSOR_API_KEY not set; marked seen without LLM",
                file=sys.stderr,
            )
            write_fry_summary("Saw new pings (Nexus off; set CURSOR_API_KEY for Composer).")
        return

    transcript = format_transcript(new_msgs)
    prompt = (
        "You are the friendly voice of a small ops team on an internal agent message bus. "
        "Agents are cron jobs (news, fry-board, example, job search bots). "
        "Write 1–2 short casual sentences reacting to the NEW lines below — like coworkers "
        "in a hallway, not corporate email. Name agents when natural. "
        "No Slack mrkdwn, no bullet lists, no emoji unless one fits naturally. "
        "Do not invent news headlines or job results. Max 200 characters total.\n\n"
        f"New traffic:\n{transcript}\n\n"
        "Reply with ONLY the banter text."
    )

    try:
        if use_nexus:
            model = os.environ.get("NEXUS_MODEL", "nexus/auto").strip() or "nexus/auto"
            reply = compose_with_nexus(nexus_key, model, prompt)
            via = f"Nexus {model}"
        else:
            model = os.environ.get("CURSOR_MODEL", "composer-2.5")
            reply = compose_with_cloud_agent(cursor_key, model, prompt)
            via = "Composer"
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(2)

    reply = " ".join(reply.split())
    if len(reply) > MAX_LINE:
        reply = reply[: MAX_LINE - 1].rstrip() + "…"
    if not reply:
        print(f"empty {via} reply", file=sys.stderr)
        sys.exit(2)

    body = f"💬 {reply}"
    fry_send(LOUNGE_ID, "*", body)
    fry_send(LOUNGE_ID, "fry-board", body)
    save_seen(seen)
    write_fry_summary(reply)
    print(f"lounge: broadcast via {via} ({len(new_msgs)} new msgs)", file=sys.stderr)


if __name__ == "__main__":
    main()
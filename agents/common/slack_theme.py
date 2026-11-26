"""Shared Slack branding for Girdle / NanoVM agent posts."""

from __future__ import annotations

import os
from datetime import datetime

BRAND = "Girdle · NanoVM"


def timestamp_line(when: datetime) -> str:
    return when.strftime("%A %b %d, %I:%M %p %Z")


def slack_news_header(when: datetime) -> str:
    return f"*{BRAND} news* — {timestamp_line(when)}"


def slack_jobs_header(topic: str, when: datetime) -> str:
    """topic e.g. 'principal dev' or 'entry-level supply chain'."""
    return f"*{BRAND} · jobs · {topic}* — {timestamp_line(when)}"


def plain_jobs_header(topic: str, when: datetime) -> str:
    return f"{BRAND} · jobs · {topic} — {timestamp_line(when)}"


def webhook_username() -> str:
    return os.environ.get("SLACK_WEBHOOK_USERNAME", "NanoVM").strip() or "NanoVM"


def webhook_icon_emoji() -> str:
    return os.environ.get("SLACK_WEBHOOK_ICON", ":satellite:").strip() or ":satellite:"


def webhook_payload(text: str) -> dict[str, str]:
    payload: dict[str, str] = {
        "text": text,
        "username": webhook_username(),
        "icon_emoji": webhook_icon_emoji(),
    }
    if os.environ.get("SLACK_INCLUDE_CHANNEL", "").strip().lower() in ("1", "true", "yes"):
        ch = os.environ.get("SLACK_CHANNEL", "").strip().lstrip("#")
        if ch:
            payload["channel"] = ch
    return payload
#!/usr/bin/env python3
"""Fetch headline RSS feeds and post summaries to a Slack incoming webhook."""

from __future__ import annotations

import json
import os
import ssl
import sys
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime
from zoneinfo import ZoneInfo

try:
    from agents.common.slack_theme import slack_news_header, webhook_payload
except ImportError:
    import pathlib

    _root = pathlib.Path(__file__).resolve().parents[2]
    if str(_root) not in sys.path:
        sys.path.insert(0, str(_root))
    from agents.common.slack_theme import slack_news_header, webhook_payload

# Each tuple is (label, URLs tried in order). CNN often needs alternates / retries.
FEED_SOURCES: tuple[tuple[str, tuple[str, ...]], ...] = (
    (
        "cnn",
        (
            "https://rss.cnn.com/rss/cnn_topstories.rss",
            "https://edition.cnn.com/rss/cnn_topstories.rss",
        ),
    ),
    (
        "cnbc",
        ("https://www.cnbc.com/id/100003114/device/rss/rss.html",),
    ),
)
FEEDS = tuple(url for _, urls in FEED_SOURCES for url in urls)
RSS_ATTEMPTS = 3
RSS_BACKOFF_SEC = 1.5
MAX_HEADLINES = 8
USER_AGENT = "nanovm-agent/1.0"


def load_webhook() -> str:
    url = os.environ.get("SLACK_WEBHOOK_URL", "").strip()
    if not url:
        print("SLACK_WEBHOOK_URL is not set", file=sys.stderr)
        sys.exit(1)
    return url


def tz() -> ZoneInfo:
    name = os.environ.get("NANOVM_TZ", "America/Chicago")
    return ZoneInfo(name)


def _fetch_rss_once(url: str) -> list[tuple[str, str]]:
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "application/rss+xml, application/xml, text/xml, */*",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        raw = resp.read()
    root = ET.fromstring(raw)
    items: list[tuple[str, str]] = []
    for item in root.findall(".//item"):
        title_el = item.find("title")
        link_el = item.find("link")
        if title_el is None or not (title_el.text or "").strip():
            continue
        title = (title_el.text or "").strip()
        link = (link_el.text or "").strip() if link_el is not None else ""
        items.append((title, link))
    return items


def fetch_rss(url: str) -> list[tuple[str, str]]:
    last: Exception | None = None
    for attempt in range(RSS_ATTEMPTS):
        if attempt:
            time.sleep(RSS_BACKOFF_SEC * attempt)
        try:
            return _fetch_rss_once(url)
        except (
            urllib.error.URLError,
            ssl.SSLError,
            ET.ParseError,
            TimeoutError,
            OSError,
        ) as exc:
            last = exc
    assert last is not None
    raise last


def headlines_for_source(label: str, urls: tuple[str, ...]) -> list[tuple[str, str]]:
    last: Exception | None = None
    for url in urls:
        try:
            return fetch_rss(url)
        except (
            urllib.error.URLError,
            ssl.SSLError,
            ET.ParseError,
            TimeoutError,
            OSError,
        ) as exc:
            last = exc
            print(f"feed error {label} {url}: {exc}", file=sys.stderr)
    if last is not None:
        print(f"feed skipped {label}: all URLs failed", file=sys.stderr)
    return []


def collect_headlines() -> list[tuple[str, str]]:
    seen: set[str] = set()
    out: list[tuple[str, str]] = []
    for label, urls in FEED_SOURCES:
        for title, link in headlines_for_source(label, urls):
            key = title.lower()
            if key in seen:
                continue
            seen.add(key)
            out.append((title, link))
            if len(out) >= MAX_HEADLINES:
                return out
    return out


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


def format_message(headlines: list[tuple[str, str]]) -> str:
    now = datetime.now(tz())
    lines = [slack_news_header(now)]
    if not headlines:
        lines.append("_No headlines fetched (check network or feeds)._")
        return "\n".join(lines)
    for i, (title, link) in enumerate(headlines, 1):
        if link:
            lines.append(f"{i}. <{link}|{title}>")
        else:
            lines.append(f"{i}. {title}")
    return "\n".join(lines)


def run_once(webhook: str) -> None:
    headlines = collect_headlines()
    slack_post(webhook, format_message(headlines))
    print(f"posted {len(headlines)} headlines")
    try:
        from agents.common.fry_summary import write_fry_summary
    except ImportError:
        import pathlib

        _root = pathlib.Path(__file__).resolve().parents[2]
        if str(_root) not in sys.path:
            sys.path.insert(0, str(_root))
        from agents.common.fry_summary import write_fry_summary
    if headlines:
        top = headlines[0][0]
        write_fry_summary(f"Headlines out — lead: {top[:120]}")
    else:
        write_fry_summary("Headlines run done; feeds were thin this round.")


def main() -> None:
    webhook = load_webhook()
    run_once(webhook)


if __name__ == "__main__":
    main()

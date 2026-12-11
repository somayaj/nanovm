#!/usr/bin/env python3
"""From the nanovm guest: run this agent on the Mac Hyperlight bridge."""

from __future__ import annotations

import json
import os
import sys
import urllib.error
import urllib.request


def bridge_url() -> str:
    return os.environ.get("HYPERLIGHT_BRIDGE_URL", "http://10.0.2.2:8765").rstrip("/")


def headers() -> dict[str, str]:
    h = {"Content-Type": "application/json", "User-Agent": "nanovm-agent/1.0"}
    token = os.environ.get("HYPERLIGHT_BRIDGE_TOKEN", "").strip()
    if token:
        h["Authorization"] = f"Bearer {token}"
    return h


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: hyperlight_dispatch.py <agent-id>", file=sys.stderr)
        return 2
    if os.environ.get("NANOVM_IN_HYPERLIGHT") == "1":
        print("hyperlight_dispatch: already inside Hyperlight", file=sys.stderr)
        return 1

    agent_id = sys.argv[1]
    passthrough = {}
    for key in (
        "CURSOR_API_KEY",
        "CURSOR_MODEL",
        "NEXUS_API_KEY",
        "NEXUS_MODEL",
        "NEXUS_URL",
        "NANOVM_FRY_NEXUS",
        "GOOGLE_API_KEY",
        "GEMINI_API_KEY",
        "OPENAI_API_KEY",
        "ANTHROPIC_API_KEY",
        "SLACK_WEBHOOK_URL",
        "SLACK_CHANNEL",
        "NANOVM_TZ",
        "NANOVM_ALERT_EMAIL",
        "SMTP_HOST",
        "SMTP_PORT",
        "SMTP_USER",
        "SMTP_PASSWORD",
        "SMTP_FROM",
    ):
        val = os.environ.get(key, "").strip()
        if val:
            passthrough[key] = val

    body = json.dumps({"agent_id": agent_id, "env": passthrough}).encode()
    req = urllib.request.Request(
        f"{bridge_url()}/run-agent",
        data=body,
        headers=headers(),
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=960) as resp:
            result = json.loads(resp.read().decode())
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode(errors="replace")
        print(raw or exc, file=sys.stderr)
        if exc.code == 404:
            print(
                "hint: restart the Mac bridge: ./scripts/ensure-hyperlight-bridge.sh restart",
                file=sys.stderr,
            )
        return exc.code if exc.code else 1
    except urllib.error.URLError as exc:
        print(f"hyperlight bridge unreachable: {exc}", file=sys.stderr)
        return 1

    if result.get("stdout"):
        sys.stdout.write(result["stdout"])
        if not result["stdout"].endswith("\n"):
            sys.stdout.write("\n")
    if result.get("stderr"):
        sys.stderr.write(result["stderr"])
        if not result["stderr"].endswith("\n"):
            sys.stderr.write("\n")
    if result.get("error"):
        print(result["error"], file=sys.stderr)
        return 1
    if not result.get("ok"):
        return int(result.get("exit_code") or 1)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

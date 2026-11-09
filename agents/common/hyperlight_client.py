"""Call the Mac Hyperlight bridge from agents inside the nanovm guest (stdlib only)."""

from __future__ import annotations

import json
import os
import urllib.error
import urllib.request

DEFAULT_URL = "http://10.0.2.2:8765"


def bridge_url() -> str:
    return os.environ.get("HYPERLIGHT_BRIDGE_URL", DEFAULT_URL).rstrip("/")


def _headers() -> dict[str, str]:
    headers = {"Content-Type": "application/json", "User-Agent": "nanovm-agent/1.0"}
    token = os.environ.get("HYPERLIGHT_BRIDGE_TOKEN", "").strip()
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return headers


def health() -> dict:
    req = urllib.request.Request(f"{bridge_url()}/health", headers=_headers(), method="GET")
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read().decode())


def run_python(code: str, *, timeout: int = 120) -> dict:
    body = json.dumps({"code": code}).encode()
    req = urllib.request.Request(
        f"{bridge_url()}/run",
        data=body,
        headers=_headers(),
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode())
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode(errors="replace")
        try:
            return json.loads(raw)
        except json.JSONDecodeError:
            return {"ok": False, "error": raw or str(exc)}

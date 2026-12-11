"""Fireworks Nexus chat client (stdlib only — works on Alpine/musl).

OpenAI-compatible POST {NEXUS_URL}/v1/chat/completions. Default base is
https://api.fireworks.ai/inference. Model ids are Fireworks Nexus ids such
as nexus/auto or glm-latest.
"""

from __future__ import annotations

import json
import os
import urllib.error
import urllib.request

API_BASE = os.environ.get("NEXUS_URL", "https://api.fireworks.ai/inference").rstrip("/")
USER_AGENT = "nanovm-agent/1.0"
DEFAULT_MODEL = "nexus/auto"


def fry_nexus_enabled() -> bool:
    """True unless NANOVM_FRY_NEXUS is 0 (fry bus stays on Cursor Composer)."""
    return os.environ.get("NANOVM_FRY_NEXUS", "1") != "0"


def _message_text(message: dict) -> str:
    content = message.get("content")
    if isinstance(content, str):
        return content.strip()
    if isinstance(content, list):
        parts: list[str] = []
        for item in content:
            if isinstance(item, str):
                parts.append(item)
            elif isinstance(item, dict):
                text = item.get("text") or item.get("content") or ""
                if isinstance(text, str):
                    parts.append(text)
        return "".join(parts).strip()
    return ""


def compose_with_nexus(api_key: str, model: str, prompt: str) -> str:
    """One-shot chat completion. Returns the assistant text."""
    url = f"{API_BASE}/v1/chat/completions"
    max_tokens = int(os.environ.get("NEXUS_MAX_TOKENS", "256"))
    body = json.dumps(
        {
            "model": model or DEFAULT_MODEL,
            "messages": [{"role": "user", "content": prompt}],
            "max_tokens": max_tokens,
        }
    ).encode()
    req = urllib.request.Request(
        url,
        data=body,
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
            "User-Agent": USER_AGENT,
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=120) as resp:
            data = json.loads(resp.read().decode())
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode(errors="replace")[:800]
        raise RuntimeError(
            f"Nexus API POST /v1/chat/completions: HTTP {exc.code}: {raw}"
        ) from exc
    except urllib.error.URLError as exc:
        raise RuntimeError(f"Nexus API network error: {exc}") from exc

    choices = data.get("choices") or []
    if not choices:
        raise RuntimeError("Nexus chat completion returned no choices")
    text = _message_text(choices[0].get("message") or {})
    if not text:
        raise RuntimeError("Nexus chat completion finished with empty content")
    return text

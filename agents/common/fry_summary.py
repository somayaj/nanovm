"""Write one-line fry finish summaries for Slack / agent-board."""

from __future__ import annotations

import os
from pathlib import Path


def write_fry_summary(text: str, *, agent_id: str | None = None, max_len: int = 400) -> None:
    agent = (agent_id or os.environ.get("AGENT_ID", "")).strip() or "unknown"
    cleaned = " ".join((text or "").split())
    if not cleaned:
        return
    cleaned = cleaned[:max_len]
    root = Path(os.environ.get("NANOVM_STATE_DIR", "/var/run/nanovm"))
    root.mkdir(parents=True, exist_ok=True)
    path = root / f"{agent}.fry_summary"
    path.write_text(cleaned, encoding="utf-8")
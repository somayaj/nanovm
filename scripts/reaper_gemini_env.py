#!/usr/bin/env python3
"""Resolve GOOGLE_API_KEY for Embabel from nanovm .env or Reaper settings (tokens.__gemini__)."""

from __future__ import annotations

import json
import os
from pathlib import Path


def reaper_settings_path() -> Path:
    raw = os.environ.get("REAPER_SETTINGS", "").strip()
    if raw:
        return Path(raw).expanduser()
    return Path.home() / "reaper" / "settings.json"


def gemini_from_reaper() -> str:
    path = reaper_settings_path()
    if not path.is_file():
        return ""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return ""
    tokens = data.get("tokens") or {}
    key = (tokens.get("__gemini__") or tokens.get("gemini") or "").strip()
    return key


def resolve_google_api_key() -> str:
    key = os.environ.get("GOOGLE_API_KEY", "").strip()
    if key:
        return key
    key = os.environ.get("GEMINI_API_KEY", "").strip()
    if key:
        return key
    return gemini_from_reaper()


def reaper_gemini_model() -> str:
    path = reaper_settings_path()
    if not path.is_file():
        return ""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return ""
    return (data.get("gemini_model") or "").strip()


if __name__ == "__main__":
    import sys

    key = resolve_google_api_key()
    if not key:
        sys.exit(1)
    sys.stdout.write(key)

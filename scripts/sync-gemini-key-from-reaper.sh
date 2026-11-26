#!/usr/bin/env bash
# Merge GOOGLE_API_KEY into nanovm .env from Reaper settings (tokens.__gemini__).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="${ROOT}/.env"
REAPER_SETTINGS="${REAPER_SETTINGS:-$HOME/reaper/settings.json}"

if [[ ! -f "$REAPER_SETTINGS" ]]; then
  echo "Reaper settings not found: $REAPER_SETTINGS" >&2
  echo "Set REAPER_SETTINGS to your reaper/settings.json path." >&2
  exit 1
fi

KEY="$(python3 - "$REAPER_SETTINGS" <<'PY'
import json, sys
from pathlib import Path
data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
tokens = data.get("tokens") or {}
print((tokens.get("__gemini__") or tokens.get("gemini") or "").strip())
PY
)"

if [[ -z "$KEY" ]]; then
  echo "No Gemini token in Reaper (expected tokens.__gemini__ in $REAPER_SETTINGS)" >&2
  exit 1
fi

touch "$ENV_FILE"
chmod 600 "$ENV_FILE" 2>/dev/null || true

python3 - "$ENV_FILE" "$KEY" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
key = sys.argv[2]
lines = path.read_text(encoding="utf-8").splitlines() if path.is_file() else []
out, seen = [], False
for line in lines:
    if line.startswith("GOOGLE_API_KEY="):
        out.append(f"GOOGLE_API_KEY={key}")
        seen = True
    else:
        out.append(line)
if not seen:
    if out and out[-1].strip():
        out.append("")
    out.append(f"GOOGLE_API_KEY={key}")
path.write_text("\n".join(out).rstrip() + "\n", encoding="utf-8")
PY

echo "Updated ${ENV_FILE} with GOOGLE_API_KEY from Reaper (not printed)."

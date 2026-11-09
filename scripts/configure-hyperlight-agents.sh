#!/usr/bin/env bash
# Point hluk workspace at the nanovm repo (read-only) and allow outbound network for agents.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${ROOT}/.hyperlight/workspace"
TOML="${WORK}/hluk.toml"

[[ -f "$TOML" ]] || {
  echo "missing ${TOML}; run: make hyperlight-install" >&2
  exit 1
}

python3 - "$ROOT" "$TOML" <<'PY'
import pathlib
import re
import sys

root, toml_path = sys.argv[1], pathlib.Path(sys.argv[2])
text = toml_path.read_text(encoding="utf-8")
# Agents need HTTPS (RSS, Cursor, Slack); minimal `python` rootfs has no libssl.
text = re.sub(
    r"hyperlight-unikraft/python:initrd-",
    "hyperlight-unikraft/python-shell:initrd-",
    text,
)
mount_line = f'mounts = ["{root}:/nanovm:ro"]'

if re.search(r"^mounts\s*=", text, re.M):
    text = re.sub(r'^mounts\s*=.*$', mount_line, text, count=1, flags=re.M)
else:
    text = text.replace(
        "# mounts = ",
        f"{mount_line}\n# mounts = ",
        1,
    )

has_run_net = bool(re.search(r"^\[run\.net\]\s*$", text, re.M))
if not has_run_net:
    text = text.rstrip() + "\n\n[run.net]\nall = true\n"

toml_path.write_text(text, encoding="utf-8")
print(f"configured {toml_path} (mount /nanovm, net allow all)")
PY

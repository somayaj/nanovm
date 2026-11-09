#!/usr/bin/env bash
# Install hluk (hyperlight-unikraft) and init a Python workspace under .hyperlight/workspace
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${ROOT}/.hyperlight/workspace"
export PATH="${HOME}/.local/bin:/opt/homebrew/bin:/usr/local/bin:${PATH}"

if ! command -v hluk >/dev/null 2>&1; then
  echo "Installing hluk (Hyperlight unikraft CLI)..."
  curl -fsSL https://raw.githubusercontent.com/hyperlight-dev/hyperlight-unikraft/main/install.sh | sh
  export PATH="${HOME}/.local/bin:${PATH}"
fi

if ! command -v hluk >/dev/null 2>&1; then
  echo "hluk not on PATH after install; add ~/.local/bin to PATH" >&2
  exit 1
fi

mkdir -p "${ROOT}/.hyperlight"
if [[ ! -d "$WORK" ]] || [[ ! -f "$WORK/main.py" && ! -f "$WORK/hyperlight.toml" ]]; then
  echo "Initializing Hyperlight Python workspace at ${WORK}..."
  rm -rf "$WORK"
  (cd "${ROOT}/.hyperlight" && hluk init workspace --template python-shell)
  echo "First hluk run will download rootfs and build a snapshot (may take a few minutes)."
fi

chmod +x "${ROOT}/scripts/configure-hyperlight-agents.sh"
"${ROOT}/scripts/configure-hyperlight-agents.sh"

echo "hluk: $(command -v hluk)"
hluk version 2>/dev/null || true
echo "Workspace: ${WORK}"

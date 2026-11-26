#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ID="${1:?usage: $0 <agent-id>}"
DIR="$ROOT/agents/$ID"

if [[ ! -f "$DIR/hluk.toml" ]]; then
  echo "missing $DIR/hluk.toml" >&2
  exit 1
fi
if ! command -v docker >/dev/null 2>&1; then
  echo "docker required for Graal native build" >&2
  exit 1
fi
if ! command -v hluk >/dev/null 2>&1; then
  export PATH="${HOME}/.local/bin:/opt/homebrew/bin:${PATH}"
fi
if ! command -v hluk >/dev/null 2>&1; then
  echo "hluk not found; make hyperlight-install" >&2
  exit 1
fi

mkdir -p "$DIR/native"
echo "Building Graal native binary..."
docker build -f "$DIR/Dockerfile.build" -t "nanovm-graal-build-$ID" "$DIR"
cid=$(docker create "nanovm-graal-build-$ID")
docker cp "$cid:/agent" "$DIR/native/agent"
docker rm "$cid" >/dev/null
chmod +x "$DIR/native/agent"

echo "Building hluk rootfs (may take a few minutes)..."
(cd "$DIR" && hluk build)
echo "Done. Test: (cd $DIR && hluk run)"
echo "Or: make vm-run AGENT=$ID"

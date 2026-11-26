#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ID="${1:?usage: $0 <agent-id>}"
TEMPLATE="$ROOT/agents/_template-graal-hluk"
DEST="$ROOT/agents/$ID"

if [[ ! "$ID" =~ ^[a-z0-9][a-z0-9_-]*$ ]]; then
  echo "invalid agent id: $ID" >&2
  exit 1
fi
if [[ -e "$DEST" ]]; then
  echo "already exists: $DEST" >&2
  exit 1
fi

cp -R "$TEMPLATE" "$DEST"
REPO="$ROOT"
if [[ "$(uname -s)" == "Darwin" ]]; then
  sed -i '' "s/REPLACE_AGENT_ID/$ID/g" "$DEST/manifest.yaml" "$DEST/hluk.toml"
  sed -i '' "s|REPLACE_REPO|$REPO|g" "$DEST/hluk.toml"
else
  sed -i "s/REPLACE_AGENT_ID/$ID/g" "$DEST/manifest.yaml" "$DEST/hluk.toml"
  sed -i "s|REPLACE_REPO|$REPO|g" "$DEST/hluk.toml"
fi
chmod +x "$DEST/run.sh"
mkdir -p "$DEST/native"
echo "Created $DEST — next: ./scripts/build-hluk-graal-agent.sh $ID"

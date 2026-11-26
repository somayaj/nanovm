#!/usr/bin/env bash
# Scaffold agents/<id> from _template-embabel + official Embabel GitHub template.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ID="${1:?usage: $0 <agent-id> [kotlin|java]}"
LANG="${2:-kotlin}"
TEMPLATE="$ROOT/agents/_template-embabel"
DEST="$ROOT/agents/$ID"

if [[ ! "$ID" =~ ^[a-z0-9][a-z0-9_-]*$ ]]; then
  echo "invalid agent id: $ID" >&2
  exit 1
fi
if [[ -e "$DEST" ]]; then
  echo "already exists: $DEST" >&2
  exit 1
fi
case "$LANG" in
  kotlin) REPO="https://github.com/embabel/kotlin-agent-template.git" ;;
  java) REPO="https://github.com/embabel/java-agent-template.git" ;;
  *)
    echo "language must be kotlin or java" >&2
    exit 1
    ;;
esac

cp -R "$TEMPLATE" "$DEST"
REPO_PATH="$ROOT"
if [[ "$(uname -s)" == "Darwin" ]]; then
  sed -i '' "s/REPLACE_AGENT_ID/$ID/g" "$DEST/manifest.yaml" "$DEST/hluk.toml"
  sed -i '' "s/template: kotlin/template: $LANG/" "$DEST/manifest.yaml"
else
  sed -i "s/REPLACE_AGENT_ID/$ID/g" "$DEST/manifest.yaml" "$DEST/hluk.toml"
  sed -i "s/template: kotlin/template: $LANG/" "$DEST/manifest.yaml"
fi
chmod +x "$DEST/run.sh"
chmod +x "$DEST/rootfs/app/run.sh"

git clone --depth 1 "$REPO" "$DEST/embabel-project"
rm -rf "$DEST/embabel-project/.git"

chmod +x "$ROOT/scripts/patch-embabel-gemini.sh"
"$ROOT/scripts/patch-embabel-gemini.sh" "$DEST/embabel-project"

echo "Created $DEST"
echo "  Edit embabel-project (Embabel @Agent classes)"
echo "  ./scripts/build-hluk-embabel-agent.sh $ID"
echo "  Set GOOGLE_API_KEY in .env (Gemini via embabel-agent-starter-google-genai)"
echo "  make deploy-agents && make vm-run AGENT=$ID"

#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ID="${1:?usage: $0 <agent-id>}"
DIR="$ROOT/agents/$ID"
PROJECT="$DIR/embabel-project"

if [[ ! -f "$DIR/hluk.toml" ]]; then
  echo "missing $DIR/hluk.toml — re-init or copy from agents/_template-embabel" >&2
  exit 1
fi
if [[ ! -f "$PROJECT/pom.xml" ]]; then
  echo "missing $PROJECT; run: ./scripts/init-embabel-agent.sh $ID" >&2
  exit 1
fi
if ! command -v docker >/dev/null 2>&1; then
  echo "docker required for hluk rootfs export" >&2
  exit 1
fi

export PATH="${HOME}/.local/bin:/opt/homebrew/bin:${PATH}"
if ! command -v hluk >/dev/null 2>&1; then
  echo "hluk not found; make hyperlight-install" >&2
  exit 1
fi

if [[ -x "$ROOT/scripts/patch-embabel-gemini.sh" ]]; then
  chmod +x "$ROOT/scripts/patch-embabel-gemini.sh"
  "$ROOT/scripts/patch-embabel-gemini.sh" "$PROJECT"
fi

if [[ -f "$ROOT/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  . "$ROOT/.env"
  set +a
fi
if [[ -z "${GOOGLE_API_KEY:-}" ]] && [[ -x "$ROOT/scripts/reaper_gemini_env.py" ]]; then
  GOOGLE_API_KEY="$(python3 "$ROOT/scripts/reaper_gemini_env.py" 2>/dev/null || true)"
  export GOOGLE_API_KEY
fi

echo "Building Embabel jar (Maven)..."
if [[ -x "$PROJECT/mvnw" ]]; then
  (cd "$PROJECT" && ./mvnw -q -DskipTests package)
else
  (cd "$PROJECT" && mvn -q -DskipTests package)
fi

JAR=$(find "$PROJECT/target" -maxdepth 1 -name '*.jar' ! -name '*-sources.jar' ! -name '*-javadoc.jar' | head -1)
if [[ -z "$JAR" ]]; then
  echo "no jar in $PROJECT/target" >&2
  exit 1
fi

mkdir -p "$DIR/build"
cp "$JAR" "$DIR/build/application.jar"
echo "Built $(basename "$JAR") -> build/application.jar"

echo "Building hluk rootfs (JVM in micro-VM; may take several minutes)..."
(cd "$DIR" && hluk build)

echo "Done. Smoke test: (cd $DIR && hluk run)"
echo "Via nanovm: make deploy-agents && make vm-run AGENT=$ID"

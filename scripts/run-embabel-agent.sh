#!/usr/bin/env bash
# Dev only: run Embabel Spring Shell on the Mac host. Production path is hluk micro-VM:
#   ./scripts/build-hluk-embabel-agent.sh <id> && make vm-run AGENT=<id>
set -euo pipefail

AGENT_DIR="${1:?agent directory}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$AGENT_DIR/embabel-project"
MANIFEST="$AGENT_DIR/manifest.yaml"

if [[ ! -f "$PROJECT/pom.xml" ]]; then
  echo "missing $PROJECT; run: ./scripts/init-embabel-agent.sh <id>" >&2
  exit 1
fi
if ! command -v java >/dev/null 2>&1; then
  echo "java not found; install JDK 21+" >&2
  exit 1
fi

ENV_FILE="$ROOT/.env"
if [[ -f "$ENV_FILE" ]]; then
  # shellcheck disable=SC1090
  set -a
  source "$ENV_FILE"
  set +a
fi
if [[ -z "${GOOGLE_API_KEY:-}" ]] && [[ -x "$ROOT/scripts/reaper_gemini_env.py" ]]; then
  GOOGLE_API_KEY="$(python3 "$ROOT/scripts/reaper_gemini_env.py" 2>/dev/null || true)"
  export GOOGLE_API_KEY
fi
for f in "$ROOT/.nanovm/agent-env/$(basename "$AGENT_DIR").env" "$ROOT/.nanovm/agent-env/_global.env"; do
  [[ -f "$f" ]] || continue
  set -a
  # shellcheck disable=SC1090
  source "$f"
  set +a
done

export AGENT_APPLICATION="$PROJECT"
export NANOVM_AGENT_ID
NANOVM_AGENT_ID="${NANOVM_AGENT_ID:-$(basename "$AGENT_DIR")}"

SHELL_CMD="demo"
if [[ -f "$MANIFEST" ]]; then
  SHELL_CMD=$(grep -E '^\s+shell_command:' "$MANIFEST" 2>/dev/null | head -1 | sed -E 's/^[[:space:]]+shell_command:[[:space:]]*//' | tr -d '"' || true)
fi
SHELL_CMD="${SHELL_CMD:-demo}"

TIMEOUT_SEC="${EMBABEL_RUN_TIMEOUT_SEC:-600}"
echo "Embabel: $PROJECT (shell command: $SHELL_CMD)" >&2

run_shell() {
  cd "$PROJECT" && printf '%s\n' "$SHELL_CMD" | ./scripts/shell.sh
}

set +e
if command -v timeout >/dev/null 2>&1; then
  timeout "$TIMEOUT_SEC" bash -c "cd '$PROJECT' && printf '%s\\n' '$SHELL_CMD' | ./scripts/shell.sh"
  rc=$?
elif command -v gtimeout >/dev/null 2>&1; then
  gtimeout "$TIMEOUT_SEC" bash -c "cd '$PROJECT' && printf '%s\\n' '$SHELL_CMD' | ./scripts/shell.sh"
  rc=$?
else
  run_shell
  rc=$?
fi
set -e
exit "$rc"

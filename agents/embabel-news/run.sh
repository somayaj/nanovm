#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export NANOVM_ROOT="${NANOVM_ROOT:-/opt/nanovm}"

uses_cursor() {
  [[ -f "${SCRIPT_DIR}/manifest.yaml" ]] && grep -qE '^cursor:' "${SCRIPT_DIR}/manifest.yaml"
}

_main() {
  if uses_cursor && [[ -n "${CURSOR_API_KEY:-}" ]] && [[ -f "${SCRIPT_DIR}/cursor_news.py" ]]; then
    python3 "${SCRIPT_DIR}/cursor_news.py"
  else
    python3 "${SCRIPT_DIR}/news_slack.py"
  fi
}

# shellcheck source=/dev/null
source "${NANOVM_ROOT}/agents/common/run_agent_with_fry.sh"
nanovm_run_with_fry _main
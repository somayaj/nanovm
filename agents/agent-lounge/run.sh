#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export NANOVM_ROOT="${NANOVM_ROOT:-/opt/nanovm}"

_main() {
  python3 "${SCRIPT_DIR}/lounge.py"
}

# shellcheck source=/dev/null
source "${NANOVM_ROOT}/agents/common/run_agent_with_fry.sh"
nanovm_run_with_fry _main
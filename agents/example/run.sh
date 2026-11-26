#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export NANOVM_ROOT="${NANOVM_ROOT:-/opt/nanovm}"

_main() {
  echo "nanovm agent=example host=$(hostname) time=$(date -Iseconds)"
  python3 -c "
import sys
sys.path.insert(0, '${NANOVM_ROOT}')
from agents.common.fry_summary import write_fry_summary
write_fry_summary('Example agent waving at the fry bus.')
"
}

# shellcheck source=/dev/null
source "${NANOVM_ROOT}/agents/common/run_agent_with_fry.sh"
nanovm_run_with_fry _main
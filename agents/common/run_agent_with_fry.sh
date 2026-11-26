# shellcheck shell=bash
# Source after SCRIPT_DIR / NANOVM_ROOT are set, then call: nanovm_run_with_fry main
#
#   main() { python3 ...; }

nanovm_run_with_fry() {
  local rc=0
  AGENT_ID="${AGENT_ID:-$(basename "${SCRIPT_DIR}")}"
  export AGENT_ID
  # shellcheck source=/dev/null
  source "${NANOVM_ROOT}/agents/common/fry_agent_bus.sh"
  nanovm_fry_init
  nanovm_fry_start
  set +e
  "$@"
  rc=$?
  set -e
  nanovm_fry_finish "$rc"
  exit "$rc"
}
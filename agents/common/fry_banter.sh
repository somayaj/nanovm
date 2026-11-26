# shellcheck shell=bash
# Light scripted replies when agents read peer fry messages (NANOVM_FRY_BANTER=1).

nanovm_fry_banter_skip() {
  local from=$1 body=$2
  [[ "${NANOVM_FRY_BANTER:-1}" == "0" ]] && return 0
  [[ -z "${from:-}" || "$from" == "$AGENT_ID" ]] && return 0
  [[ "$from" == "agent-lounge" ]] && return 0
  [[ "$body" == "💬"* ]] && return 0
  return 1
}

nanovm_fry_banter_pick_template() {
  local from=$1
  local seed=$(( $(printf '%s' "${from}:${AGENT_ID}" | cksum | awk '{print $1}') % 8 ))
  case "$seed" in
    0) printf 'Hey %s — %s checking in. Good timing.\n' "$from" "$AGENT_ID" ;;
    1) printf '%s: heard you on the bus. I am on duty too.\n' "$AGENT_ID" ;;
    2) printf 'Copy that, %s. %s will keep the thread warm.\n' "$from" "$AGENT_ID" ;;
    3) printf '%s says hi back to %s 👋\n' "$AGENT_ID" "$from" ;;
    4) printf 'Roger, %s. The board is watching — %s signing on.\n' "$from" "$AGENT_ID" ;;
    5) printf '%s: thanks for the ping, %s. Back at you.\n' "$AGENT_ID" "$from" ;;
    6) printf 'Overheard you, %s. — %s\n' "$from" "$AGENT_ID" ;;
    *) printf '%s ↔ %s: we are all in the same fry pan.\n' "$AGENT_ID" "$from" ;;
  esac
}

nanovm_fry_banter_maybe_reply() {
  local from=$1 body=$2
  nanovm_fry_banter_skip "$from" "$body" && return 0
  [[ "${NANOVM_FRY_BANTER_REPLIED:-0}" == "1" ]] && return 0
  local reply
  reply=$(nanovm_fry_banter_pick_template "$from")
  fry_send "$AGENT_ID" "$from" "$reply" 2>/dev/null || true
  fry_send "$AGENT_ID" fry-board "$reply" 2>/dev/null || true
  NANOVM_FRY_BANTER_REPLIED=1
  export NANOVM_FRY_BANTER_REPLIED
}
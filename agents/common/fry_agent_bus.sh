# shellcheck shell=bash
# Agent ↔ agent messaging via fry (KV + inbox). Source from each agent run.sh.
#
# Requires: AGENT_ID (or basename of SCRIPT_DIR), optional NANOVM_ROOT.

FRY_DATA_DIR="${FRY_DATA_DIR:-/var/lib/nanovm/fry}"
FRY_BIN="${FRY_BIN:-fry}"

if [[ -f "${NANOVM_ROOT:-}/agents/common/fry.sh" ]]; then
  # shellcheck source=/dev/null
  source "${NANOVM_ROOT}/agents/common/fry.sh"
fi
if [[ -f "${NANOVM_ROOT:-}/agents/common/fry_banter.sh" ]]; then
  # shellcheck source=/dev/null
  source "${NANOVM_ROOT}/agents/common/fry_banter.sh"
fi

nanovm_fry_available() {
  [[ "${NANOVM_FRY:-1}" != "0" ]] && command -v "$FRY_BIN" >/dev/null 2>&1
}

nanovm_fry_init() {
  if [[ -z "${AGENT_ID:-}" ]]; then
    AGENT_ID="$(basename "${SCRIPT_DIR:-.}")"
  fi
  export AGENT_ID
}

nanovm_fry_receive_peers() {
  nanovm_fry_available || return 0
  local line id flag from to body
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    IFS=$'\t' read -r id flag from to body <<<"$line"
    [[ -z "${id:-}" ]] && continue
    printf '[fry %s] %s → %s: %s\n' "$flag" "$from" "$AGENT_ID" "$body" >&2
    if [[ "$flag" == "new" ]]; then
      if declare -F nanovm_fry_banter_maybe_reply &>/dev/null; then
        nanovm_fry_banter_maybe_reply "$from" "$body"
      fi
      fry_ack "$AGENT_ID" "$id" 2>/dev/null || true
    fi
  done < <(fry_inbox "$AGENT_ID" 2>/dev/null || true)
}

nanovm_fry_start() {
  nanovm_fry_available || return 0
  fry_put agents "${AGENT_ID}/status" "running" 2>/dev/null || true
  fry_put agents "${AGENT_ID}/started_at" "$(date -Iseconds)" 2>/dev/null || true
  nanovm_fry_receive_peers
  fry_send "$AGENT_ID" fry-board "▶ ${AGENT_ID} started" 2>/dev/null || true
  fry_send "$AGENT_ID" "*" "▶ ${AGENT_ID} started" 2>/dev/null || true
}

nanovm_fry_finish() {
  local rc=${1:-0} summary="${2:-${NANOVM_FRY_SUMMARY:-}}"
  local sumf="${NANOVM_STATE_DIR:-/var/run/nanovm}/${AGENT_ID}.fry_summary"
  if [[ -z "$summary" && -f "$sumf" ]]; then
    summary=$(tr -d '\n' <"$sumf" | head -c 400)
    rm -f "$sumf"
  fi
  nanovm_fry_available || return 0
  local status=ok
  [[ "$rc" -ne 0 ]] && status=fail
  fry_put agents "${AGENT_ID}/status" "$status" 2>/dev/null || true
  fry_put agents "${AGENT_ID}/exit_code" "$rc" 2>/dev/null || true
  fry_put agents "${AGENT_ID}/finished_at" "$(date -Iseconds)" 2>/dev/null || true
  if [[ -n "$summary" ]]; then
    fry_put agents "${AGENT_ID}/summary" "$summary" 2>/dev/null || true
  fi
  local msg="◼ ${AGENT_ID} ${status} (exit ${rc})"
  [[ -n "$summary" ]] && msg="${msg} — ${summary}"
  fry_send "$AGENT_ID" fry-board "$msg" 2>/dev/null || true
  fry_send "$AGENT_ID" "*" "$msg" 2>/dev/null || true
}
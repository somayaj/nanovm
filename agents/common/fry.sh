# shellcheck shell=bash
# Shared fry CLI helpers for nanovm agents.
FRY_DATA_DIR="${FRY_DATA_DIR:-/var/lib/nanovm/fry}"
FRY_BIN="${FRY_BIN:-fry}"

fry_put() {
  local ns=$1 key=$2
  shift 2
  "$FRY_BIN" --data "$FRY_DATA_DIR" put "$ns" "$key" "$*"
}

fry_get() {
  local ns=$1 key=$2
  "$FRY_BIN" --data "$FRY_DATA_DIR" get "$ns" "$key"
}

fry_send() {
  local from=$1 to=$2
  shift 2
  "$FRY_BIN" --data "$FRY_DATA_DIR" send "$from" "$to" "$*"
}

fry_inbox() {
  local agent=$1
  shift
  "$FRY_BIN" --data "$FRY_DATA_DIR" inbox "$agent" "$@"
}

fry_ack() {
  local agent=$1 msg_id=$2
  "$FRY_BIN" --data "$FRY_DATA_DIR" ack "$agent" "$msg_id"
}

fry_scan() {
  local ns=$1 prefix=$2
  "$FRY_BIN" --data "$FRY_DATA_DIR" scan "$ns" "$prefix"
}
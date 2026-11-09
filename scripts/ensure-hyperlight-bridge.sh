#!/usr/bin/env bash
# Start/stop the Mac-side Hyperlight HTTP bridge (for guest agents at 10.0.2.2:8765).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VM_DIR="${ROOT}/.nanovm"
PIDFILE="${VM_DIR}/hyperlight-bridge.pid"
LOGFILE="${VM_DIR}/hyperlight-bridge.log"
ENV_FILE="${ROOT}/.env"

cmd="${1:-start}"

bridge_running() {
  [[ -f "$PIDFILE" ]] || return 1
  local pid
  pid=$(cat "$PIDFILE")
  kill -0 "$pid" 2>/dev/null
}

bridge_has_run_agent() {
  local port="${HYPERLIGHT_BRIDGE_PORT:-8765}"
  local code
  code=$(curl -sf -o /dev/null -w "%{http_code}" \
    -X POST "http://127.0.0.1:${port}/run-agent" \
    -H "Content-Type: application/json" \
    -d '{"agent_id":"__probe__"}' 2>/dev/null || echo "000")
  [[ "$code" != "404" ]]
}

start_bridge() {
  if [[ "${NANOVM_AUTO_HYPERLIGHT:-1}" == "0" ]]; then
    echo "hyperlight bridge: disabled (NANOVM_AUTO_HYPERLIGHT=0)"
    return 0
  fi

  if [[ -f "$ENV_FILE" ]]; then
    # shellcheck disable=SC1090
    set -a
    source "$ENV_FILE"
    set +a
  fi
  export HYPERLIGHT_BRIDGE_PORT="${HYPERLIGHT_BRIDGE_PORT:-8765}"

  if bridge_running; then
    if bridge_has_run_agent; then
      echo "hyperlight bridge already running (pid $(cat "$PIDFILE"))"
      return 0
    fi
    echo "hyperlight bridge is stale (missing POST /run-agent); restarting..."
    stop_bridge
  fi

  mkdir -p "$VM_DIR"
  WORK="${ROOT}/.hyperlight/workspace"
  if [[ ! -d "$WORK" ]] || [[ ! -f "$WORK/main.py" ]]; then
    echo "hyperlight: initializing workspace (first run may take a few minutes)..."
    chmod +x "${ROOT}/scripts/install-hyperlight.sh"
    if ! "${ROOT}/scripts/install-hyperlight.sh"; then
      echo "hyperlight install failed; continuing without bridge (set NANOVM_AUTO_HYPERLIGHT=0 to hide this)" >&2
      return 0
    fi
  fi

  export HYPERLIGHT_BRIDGE_HOST="${HYPERLIGHT_BRIDGE_HOST:-0.0.0.0}"

  chmod +x "${ROOT}/scripts/hyperlight-bridge.py"
  nohup python3 "${ROOT}/scripts/hyperlight-bridge.py" >>"$LOGFILE" 2>&1 &
  echo $! >"$PIDFILE"
  sleep 0.3
  if bridge_running; then
    echo "hyperlight bridge started (pid $(cat "$PIDFILE"), log ${LOGFILE})"
    echo "guest URL: ${HYPERLIGHT_BRIDGE_URL:-http://10.0.2.2:8765}"
  else
    echo "hyperlight bridge failed to start; see ${LOGFILE} (agents use bridge only when configured)" >&2
    rm -f "$PIDFILE"
    return 0
  fi
}

stop_bridge() {
  if ! [[ -f "$PIDFILE" ]]; then
    return 0
  fi
  local pid
  pid=$(cat "$PIDFILE")
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
    echo "stopped hyperlight bridge (pid $pid)"
  fi
  rm -f "$PIDFILE"
}

case "$cmd" in
  start) start_bridge ;;
  stop) stop_bridge ;;
  restart) stop_bridge; start_bridge ;;
  status)
    if bridge_running; then
      echo "hyperlight bridge: running (pid $(cat "$PIDFILE"))"
    else
      echo "hyperlight bridge: stopped"
    fi
    ;;
  *)
    echo "usage: $0 {start|stop|restart|status}" >&2
    exit 1
    ;;
esac

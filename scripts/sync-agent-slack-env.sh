#!/usr/bin/env bash
# Merge Slack channel/webhook into /etc/nanovm/agents/<id>.env from manifests + host .env.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VM_DIR="${ROOT}/.nanovm"
SSH_PORT="${SSH_PORT:-2222}"
KEY="${VM_DIR}/id_ed25519"
ENV_FILE="${ROOT}/.env"
REMOTE="${NANOVM_SSH_USER:-alpine}@${NANOVM_SSH_HOST:-127.0.0.1}"

if [[ ! -f "$KEY" ]]; then
  exit 0
fi

SSH=(ssh -p "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)

if [[ -f "$ENV_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$ENV_FILE"
fi

PRINCIPAL_WEBHOOK="${PRINCIPAL_JOBS_SLACK_WEBHOOK_URL:-}"
DBA_WEBHOOK="${DBA_JOBS_SLACK_WEBHOOK_URL:-}"
PYTHON_JOBS_WEBHOOK="${PYTHON_JOBS_SLACK_WEBHOOK_URL:-}"
BIO_JOBS_WEBHOOK="${BIO_JOBS_SLACK_WEBHOOK_URL:-}"
SUPPLY_CHAIN_JOBS_WEBHOOK="${SUPPLY_CHAIN_JOBS_SLACK_WEBHOOK_URL:-}"
AGENT_BOARD_WEBHOOK="${AGENT_BOARD_SLACK_WEBHOOK_URL:-}"
GLOBAL_SLACK_WEBHOOK="${SLACK_WEBHOOK_URL:-}"
CURSOR_MODEL="${CURSOR_MODEL:-composer-2.5}"
NANOVM_FRY_NEXUS="${NANOVM_FRY_NEXUS:-1}"
NEXUS_MODEL="${NEXUS_MODEL:-nexus/auto}"
NANOVM_ALERT_EMAIL="${NANOVM_ALERT_EMAIL:-coderbean49@gmail.com}"
SMTP_HOST="${SMTP_HOST:-smtp.gmail.com}"
SMTP_PORT="${SMTP_PORT:-587}"
SMTP_USER="${SMTP_USER:-coderbean49@gmail.com}"
SMTP_PASSWORD="${SMTP_PASSWORD:-}"
SMTP_FROM="${SMTP_FROM:-${SMTP_USER:-coderbean49@gmail.com}}"

"${SSH[@]}" "$REMOTE" \
  PRINCIPAL_WEBHOOK="$PRINCIPAL_WEBHOOK" \
  DBA_WEBHOOK="$DBA_WEBHOOK" \
  PYTHON_JOBS_WEBHOOK="$PYTHON_JOBS_WEBHOOK" \
  BIO_JOBS_WEBHOOK="$BIO_JOBS_WEBHOOK" \
  SUPPLY_CHAIN_JOBS_WEBHOOK="$SUPPLY_CHAIN_JOBS_WEBHOOK" \
  AGENT_BOARD_WEBHOOK="$AGENT_BOARD_WEBHOOK" \
  GLOBAL_SLACK_WEBHOOK="$GLOBAL_SLACK_WEBHOOK" \
  CURSOR_API_KEY="${CURSOR_API_KEY:-}" \
  CURSOR_MODEL="$CURSOR_MODEL" \
  NANOVM_FRY_NEXUS="$NANOVM_FRY_NEXUS" \
  NEXUS_API_KEY="${NEXUS_API_KEY:-}" \
  NEXUS_MODEL="$NEXUS_MODEL" \
  NEXUS_URL="${NEXUS_URL:-}" \
  NANOVM_ALERT_EMAIL="$NANOVM_ALERT_EMAIL" \
  SMTP_HOST="$SMTP_HOST" \
  SMTP_PORT="$SMTP_PORT" \
  SMTP_USER="$SMTP_USER" \
  SMTP_PASSWORD="$SMTP_PASSWORD" \
  SMTP_FROM="$SMTP_FROM" \
  bash -s <<'REMOTE'
set -euo pipefail
AGENT_ENV_DIR=/etc/nanovm/agents
AGENTS_ROOT=/opt/nanovm/agents
JOB_AGENT_IDS=(principal-dev dba-atlanta senior-python-atlanta entry-level-bioengineering-jobs entry-level-supply-chain-jobs)

merge_kv() {
  local path=$1 key=$2
  python3 - "$path" "$key" <<'PY'
import os
import sys

path, key = sys.argv[1], sys.argv[2]
val = os.environ.get("_MERGE_VAL", "")
lines: list[str] = []
if os.path.isfile(path):
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith(key + "="):
                continue
            lines.append(line.rstrip("\n"))
if val:
    lines.append(f"{key}={val}")
with open(path, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + ("\n" if lines else ""))
os.chmod(path, 0o600)
PY
}

for mf in "$AGENTS_ROOT"/*/manifest.yaml; do
  [[ -f "$mf" ]] || continue
  id=$(basename "$(dirname "$mf")")
  channel=$(awk '/^slack:/{s=1;next} s && /^  channel:/{print $2; exit} s && /^[^ ]/ {exit}' "$mf")
  [[ -z "$channel" ]] && continue
  mkdir -p "$AGENT_ENV_DIR"
  envf="$AGENT_ENV_DIR/${id}.env"
  touch "$envf"
  chown alpine:alpine "$envf" 2>/dev/null || true
  _MERGE_VAL="$channel" merge_kv "$envf" SLACK_CHANNEL
  echo "slack env: ${id} -> #${channel}"
done

# fry-board uses AGENT_BOARD_SLACK_WEBHOOK_URL when set (webhook tied to #agent-board).
SHARED_SLACK_IDS=(news embabel-news)
if [[ -z "${AGENT_BOARD_WEBHOOK:-}" ]]; then
  SHARED_SLACK_IDS+=(fry-board)
fi
for id in "${SHARED_SLACK_IDS[@]}"; do
  [[ -n "${GLOBAL_SLACK_WEBHOOK:-}" ]] || continue
  mf="$AGENTS_ROOT/${id}/manifest.yaml"
  [[ -f "$mf" ]] || continue
  channel=$(awk '/^slack:/{s=1;next} s && /^  channel:/{print $2; exit} s && /^[^ ]/ {exit}' "$mf")
  [[ -z "$channel" ]] && continue
  envf="$AGENT_ENV_DIR/${id}.env"
  touch "$envf"
  chown alpine:alpine "$envf" 2>/dev/null || true
  _MERGE_VAL="$GLOBAL_SLACK_WEBHOOK" merge_kv "$envf" SLACK_WEBHOOK_URL
  _MERGE_VAL="$channel" merge_kv "$envf" SLACK_CHANNEL
  _MERGE_VAL=1 merge_kv "$envf" SLACK_INCLUDE_CHANNEL
  echo "slack env: ${id} -> #${channel} (shared SLACK_WEBHOOK_URL)"
done

if [[ -n "${PRINCIPAL_WEBHOOK:-}" ]]; then
  envf="$AGENT_ENV_DIR/principal-dev.env"
  touch "$envf"
  _MERGE_VAL="$PRINCIPAL_WEBHOOK" merge_kv "$envf" SLACK_WEBHOOK_URL
  chown alpine:alpine "$envf" 2>/dev/null || true
fi
if [[ -n "${DBA_WEBHOOK:-}" ]]; then
  envf="$AGENT_ENV_DIR/dba-atlanta.env"
  touch "$envf"
  _MERGE_VAL="$DBA_WEBHOOK" merge_kv "$envf" SLACK_WEBHOOK_URL
  chown alpine:alpine "$envf" 2>/dev/null || true
fi
if [[ -n "${PYTHON_JOBS_WEBHOOK:-}" ]]; then
  envf="$AGENT_ENV_DIR/senior-python-atlanta.env"
  touch "$envf"
  _MERGE_VAL="$PYTHON_JOBS_WEBHOOK" merge_kv "$envf" SLACK_WEBHOOK_URL
  chown alpine:alpine "$envf" 2>/dev/null || true
fi
if [[ -n "${BIO_JOBS_WEBHOOK:-}" ]]; then
  envf="$AGENT_ENV_DIR/entry-level-bioengineering-jobs.env"
  touch "$envf"
  _MERGE_VAL="$BIO_JOBS_WEBHOOK" merge_kv "$envf" SLACK_WEBHOOK_URL
  chown alpine:alpine "$envf" 2>/dev/null || true
fi
if [[ -n "${SUPPLY_CHAIN_JOBS_WEBHOOK:-}" ]]; then
  envf="$AGENT_ENV_DIR/entry-level-supply-chain-jobs.env"
  touch "$envf"
  _MERGE_VAL="$SUPPLY_CHAIN_JOBS_WEBHOOK" merge_kv "$envf" SLACK_WEBHOOK_URL
  chown alpine:alpine "$envf" 2>/dev/null || true
fi
if [[ -n "${AGENT_BOARD_WEBHOOK:-}" ]]; then
  envf="$AGENT_ENV_DIR/fry-board.env"
  touch "$envf"
  chown alpine:alpine "$envf" 2>/dev/null || true
  _MERGE_VAL="$AGENT_BOARD_WEBHOOK" merge_kv "$envf" SLACK_WEBHOOK_URL
  _MERGE_VAL="agent-board" merge_kv "$envf" SLACK_CHANNEL
  python3 - "$envf" <<'PY'
import sys
path = sys.argv[1]
lines = [
    line.rstrip("\n")
    for line in open(path, encoding="utf-8")
    if not line.startswith("SLACK_INCLUDE_CHANNEL=")
]
open(path, "w", encoding="utf-8").write("\n".join(lines) + ("\n" if lines else ""))
PY
  echo "slack env: fry-board -> #agent-board (dedicated webhook, no channel override)"
fi

CURSOR_AGENT_IDS=(news embabel-news agent-lounge)
for id in "${CURSOR_AGENT_IDS[@]}"; do
  envf="$AGENT_ENV_DIR/${id}.env"
  touch "$envf"
  chown alpine:alpine "$envf" 2>/dev/null || true
  if [[ -n "${CURSOR_API_KEY:-}" ]]; then
    _MERGE_VAL="$CURSOR_API_KEY" merge_kv "$envf" CURSOR_API_KEY
    _MERGE_VAL="${CURSOR_MODEL:-composer-2.5}" merge_kv "$envf" CURSOR_MODEL
    echo "cursor env: ${id}"
  fi
done

envf="$AGENT_ENV_DIR/agent-lounge.env"
touch "$envf"
chown alpine:alpine "$envf" 2>/dev/null || true
_MERGE_VAL="${NANOVM_FRY_NEXUS:-1}" merge_kv "$envf" NANOVM_FRY_NEXUS
if [[ -n "${NEXUS_API_KEY:-}" ]]; then
  _MERGE_VAL="$NEXUS_API_KEY" merge_kv "$envf" NEXUS_API_KEY
  _MERGE_VAL="${NEXUS_MODEL:-nexus/auto}" merge_kv "$envf" NEXUS_MODEL
  echo "nexus env: agent-lounge (NANOVM_FRY_NEXUS=${NANOVM_FRY_NEXUS:-1})"
fi
if [[ -n "${NEXUS_URL:-}" ]]; then
  _MERGE_VAL="$NEXUS_URL" merge_kv "$envf" NEXUS_URL
fi

# Email + SMTP only for local job agents (not news or global agent.env)
for id in "${JOB_AGENT_IDS[@]}"; do
  envf="$AGENT_ENV_DIR/${id}.env"
  touch "$envf"
  chown alpine:alpine "$envf" 2>/dev/null || true
  if [[ -n "${NANOVM_ALERT_EMAIL:-}" ]]; then
    _MERGE_VAL="$NANOVM_ALERT_EMAIL" merge_kv "$envf" NANOVM_ALERT_EMAIL
  fi
  for kv in SMTP_HOST SMTP_PORT SMTP_USER SMTP_PASSWORD SMTP_FROM; do
    val="${!kv:-}"
    [[ -n "$val" ]] || continue
    _MERGE_VAL="$val" merge_kv "$envf" "$kv"
  done
  if [[ -n "${CURSOR_API_KEY:-}" ]]; then
    _MERGE_VAL="$CURSOR_API_KEY" merge_kv "$envf" CURSOR_API_KEY
    _MERGE_VAL="${CURSOR_MODEL:-composer-2.5}" merge_kv "$envf" CURSOR_MODEL
  fi
  echo "job notify env: ${id}"
done
REMOTE

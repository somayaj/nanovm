#!/usr/bin/env bash
# Mirror guest /etc/nanovm/agent.env and per-agent .env files to the Mac for Hyperlight runs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VM_DIR="${ROOT}/.nanovm"
SSH_PORT="${SSH_PORT:-2222}"
KEY="${VM_DIR}/id_ed25519"
REMOTE="${NANOVM_SSH_USER:-alpine}@${NANOVM_SSH_HOST:-127.0.0.1}"
OUT="${VM_DIR}/agent-env"

if [[ ! -f "$KEY" ]]; then
  exit 0
fi

mkdir -p "$OUT"
SSH=(ssh -p "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
SCP=(scp -P "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)

"${SSH[@]}" "$REMOTE" 'doas cat /etc/nanovm/agent.env 2>/dev/null || true' >"${OUT}/_global.env" || true

for mf in "${ROOT}/agents/"*/manifest.yaml; do
  [[ -f "$mf" ]] || continue
  id=$(basename "$(dirname "$mf")")
  "${SSH[@]}" "$REMOTE" "doas cat /etc/nanovm/agents/${id}.env 2>/dev/null || true" >"${OUT}/${id}.env" || true
done

if [[ -f "${ROOT}/.env" ]]; then
  cp "${ROOT}/.env" "${OUT}/_host.env"
fi

chmod 600 "${OUT}"/* 2>/dev/null || true
echo "synced agent env for Hyperlight -> ${OUT}"

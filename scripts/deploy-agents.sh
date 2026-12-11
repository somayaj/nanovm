#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VM_DIR="${ROOT}/.nanovm"
SSH_PORT="${SSH_PORT:-2222}"
KEY="${VM_DIR}/id_ed25519"
ENV_FILE="${ROOT}/.env"
REMOTE="${NANOVM_SSH_USER:-alpine}@${NANOVM_SSH_HOST:-127.0.0.1}"

export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

chmod +x "${ROOT}/scripts/ensure-hyperlight-bridge.sh"
"${ROOT}/scripts/ensure-hyperlight-bridge.sh" restart

if [[ ! -f "$KEY" ]]; then
  echo "Missing ${KEY}; run make up first" >&2
  exit 1
fi

SSH=(ssh -p "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
SCP=(scp -P "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)

FRY_DATA_DIR="${FRY_DATA_DIR:-/var/lib/nanovm/fry}"
"${SSH[@]}" "$REMOTE" "doas mkdir -p /opt/nanovm /etc/nanovm/agents /var/log/nanovm /var/run/nanovm '${FRY_DATA_DIR}' && doas chown -R alpine:alpine /opt/nanovm /var/log/nanovm /var/run/nanovm /etc/nanovm/agents '${FRY_DATA_DIR}' && doas chmod 700 /etc/nanovm/agents && doas chmod 750 '${FRY_DATA_DIR}'"

# Guest only needs manifests/scripts; Embabel hluk jars stay on the Mac (Hyperlight).
TAR_EXCLUDES=(
  --exclude='.hluk'
  --exclude='embabel-project'
  --exclude='build'
  --exclude='target'
  --exclude='native/agent'
  --exclude='__pycache__'
  --exclude='*.pyc'
)

"${SSH[@]}" "$REMOTE" 'rm -f /tmp/nanovm-bundle.tar.gz 2>/dev/null || true'

tar czf - -C "$ROOT" "${TAR_EXCLUDES[@]}" platform agents \
  | "${SSH[@]}" "$REMOTE" 'doas tar xzf - -C /opt/nanovm'
"${SSH[@]}" "$REMOTE" 'doas find /opt/nanovm/agents -type f \( -name "*.sh" -o -name "nanovm-run" \) -exec chmod +x {} +'
"${SSH[@]}" "$REMOTE" 'doas chmod +x /opt/nanovm/platform/nanovm-run'
"${SSH[@]}" "$REMOTE" 'doas ln -sf /opt/nanovm/platform/nanovm-run /usr/local/bin/nanovm-run'

echo "Ensuring python3 on VM (Composer via Cursor Cloud API)..."
chmod +x "${ROOT}/scripts/install-vm-python-deps.sh"
"${ROOT}/scripts/install-vm-python-deps.sh"

if [[ -f "$ENV_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$ENV_FILE"
fi
if [[ -z "${GOOGLE_API_KEY:-}" ]] && [[ -x "${ROOT}/scripts/reaper_gemini_env.py" ]]; then
  GOOGLE_API_KEY="$(python3 "${ROOT}/scripts/reaper_gemini_env.py" 2>/dev/null || true)"
fi
HYPERLIGHT_BRIDGE_URL="${HYPERLIGHT_BRIDGE_URL:-http://10.0.2.2:8765}"
HYPERLIGHT_BRIDGE_TOKEN="${HYPERLIGHT_BRIDGE_TOKEN:-}"
NANOVM_HYPERLIGHT="${NANOVM_HYPERLIGHT:-1}"
NANOVM_HYPERLIGHT_FALLBACK="${NANOVM_HYPERLIGHT_FALLBACK:-1}"
NANOVM_EMBABEL_HLUK="${NANOVM_EMBABEL_HLUK:-1}"
NANOVM_EMBABEL_HOST_FALLBACK="${NANOVM_EMBABEL_HOST_FALLBACK:-1}"
"${SSH[@]}" "$REMOTE" "doas tee /etc/nanovm/agent.env >/dev/null" <<EOF
SLACK_WEBHOOK_URL=${SLACK_WEBHOOK_URL:-}
NANOVM_TZ=${NANOVM_TZ:-America/Chicago}
GOOGLE_API_KEY=${GOOGLE_API_KEY:-}
HYPERLIGHT_BRIDGE_URL=${HYPERLIGHT_BRIDGE_URL}
HYPERLIGHT_BRIDGE_TOKEN=${HYPERLIGHT_BRIDGE_TOKEN}
NANOVM_HYPERLIGHT=${NANOVM_HYPERLIGHT}
NANOVM_HYPERLIGHT_FALLBACK=${NANOVM_HYPERLIGHT_FALLBACK}
NANOVM_EMBABEL_HLUK=${NANOVM_EMBABEL_HLUK}
NANOVM_EMBABEL_HOST_FALLBACK=${NANOVM_EMBABEL_HOST_FALLBACK}
FRY_DATA_DIR=${FRY_DATA_DIR}
NANOVM_FRY_NEXUS=${NANOVM_FRY_NEXUS:-1}
EOF
"${SSH[@]}" "$REMOTE" 'doas chmod 640 /etc/nanovm/agent.env && doas chown root:alpine /etc/nanovm/agent.env'

chmod +x "${ROOT}/scripts/sync-agent-slack-env.sh"
"${ROOT}/scripts/sync-agent-slack-env.sh"

chmod +x "${ROOT}/scripts/run-embabel-agent.sh" "${ROOT}/scripts/reaper_gemini_env.py"
chmod +x "${ROOT}/scripts/sync-host-agent-env.sh"
"${ROOT}/scripts/sync-host-agent-env.sh"

"${SSH[@]}" "$REMOTE" 'nanovm-run list'
"${SSH[@]}" "$REMOTE" 'nanovm-run sync-schedules'
echo "Deployed agents to VM."
echo "  make vm-run AGENT=example"
echo "  make vm-run AGENT=news"
echo "  make deploy-fry    # install fry musl binary from ../fry"

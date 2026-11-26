#!/usr/bin/env bash
# Write CURSOR_API_KEY (+ model) to the guest agent env file (merge; keeps Slack/SMTP keys).
# Usage:
#   ./scripts/sync-cursor-key-to-vm.sh senior-python-atlanta principal-dev
#   CURSOR_API_KEY=... ./scripts/sync-cursor-key-to-vm.sh senior-python-atlanta
#   ./scripts/sync-cursor-key-to-vm.sh job-agents [from-agent-id]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
JOB_AGENT_IDS=(
  principal-dev
  dba-atlanta
  senior-python-atlanta
  entry-level-bioengineering-jobs
  entry-level-supply-chain-jobs
)
VM_DIR="${ROOT}/.nanovm"
SSH_PORT="${SSH_PORT:-2222}"
KEY="${VM_DIR}/id_ed25519"
REMOTE="${NANOVM_SSH_USER:-alpine}@${NANOVM_SSH_HOST:-127.0.0.1}"

if [[ "${1:-}" == "job-agents" ]]; then
  FROM="${2:-senior-python-atlanta}"
  for id in "${JOB_AGENT_IDS[@]}"; do
    "$0" "$id" "$FROM"
  done
  exit 0
fi

TARGET="${1:?target agent id}"
FROM_AGENT="${2:-}"
CURSOR_MODEL="${CURSOR_MODEL:-composer-2.5}"

ENV_FILE="${ROOT}/.env"
if [[ -f "$ENV_FILE" ]] && [[ -z "$FROM_AGENT" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi

if [[ ! -f "$KEY" ]]; then
  echo "Missing ${KEY}; run make up first" >&2
  exit 1
fi

SSH=(ssh -p "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
SCP=(scp -P "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)

if [[ -n "$FROM_AGENT" ]]; then
  CURSOR_API_KEY=$("${SSH[@]}" "$REMOTE" "grep -m1 '^CURSOR_API_KEY=' /etc/nanovm/agents/${FROM_AGENT}.env 2>/dev/null | cut -d= -f2-" || true)
  if [[ -z "$CURSOR_API_KEY" ]]; then
    echo "No CURSOR_API_KEY in guest /etc/nanovm/agents/${FROM_AGENT}.env" >&2
    exit 1
  fi
  _model=$("${SSH[@]}" "$REMOTE" "grep -m1 '^CURSOR_MODEL=' /etc/nanovm/agents/${FROM_AGENT}.env 2>/dev/null | cut -d= -f2-" || true)
  if [[ -n "$_model" ]]; then
    CURSOR_MODEL="$_model"
  fi
  echo "Copying Cursor key from guest agent ${FROM_AGENT} -> ${TARGET}"
else
  CURSOR_API_KEY="${CURSOR_API_KEY:?CURSOR_API_KEY must be set (or: $0 <id> <from-id>)}"
fi

TMP=$(mktemp -t nanovm-cursor.XXXXXX.env)
trap 'rm -f "$TMP"' EXIT
printf 'CURSOR_API_KEY=%s\nCURSOR_MODEL=%s\n' "$CURSOR_API_KEY" "$CURSOR_MODEL" >"$TMP"
chmod 600 "$TMP"

"${SSH[@]}" "$REMOTE" 'doas mkdir -p /etc/nanovm/agents && doas chown root:alpine /etc/nanovm/agents && doas chmod 750 /etc/nanovm/agents'
"${SCP[@]}" "$TMP" "${REMOTE}:/tmp/nanovm-cursor.env"

"${SSH[@]}" "$REMOTE" "TARGET=$(printf '%q' "$TARGET")" bash -s <<'REMOTE'
set -euo pipefail
python3 - "$TARGET" <<'PY'
import pathlib
import sys

target_id = sys.argv[1]
src = pathlib.Path("/tmp/nanovm-cursor.env")
target = pathlib.Path(f"/etc/nanovm/agents/{target_id}.env")
if not src.is_file():
    raise SystemExit("missing /tmp/nanovm-cursor.env")

vals: dict[str, str] = {}
for line in src.read_text(encoding="utf-8").splitlines():
    if "=" in line:
        k, _, v = line.partition("=")
        vals[k.strip()] = v.strip()

lines: list[str] = []
if target.is_file():
    for line in target.read_text(encoding="utf-8").splitlines():
        k = line.split("=", 1)[0] if "=" in line else ""
        if k in vals:
            continue
        lines.append(line)
for k in ("CURSOR_API_KEY", "CURSOR_MODEL"):
    if k in vals and vals[k]:
        lines.append(f"{k}={vals[k]}")
target.parent.mkdir(parents=True, exist_ok=True)
target.write_text("\n".join(lines) + ("\n" if lines else ""), encoding="utf-8")
target.chmod(0o600)
print(f"updated {target}")
PY
rm -f /tmp/nanovm-cursor.env
REMOTE

"${ROOT}/scripts/sync-host-agent-env.sh" 2>/dev/null || true

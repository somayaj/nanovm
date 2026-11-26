#!/usr/bin/env bash
# Build fry (musl) on the Mac and install the CLI on the nanovm guest.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VM_DIR="${ROOT}/.nanovm"
SSH_PORT="${SSH_PORT:-2222}"
KEY="${VM_DIR}/id_ed25519"
REMOTE="${NANOVM_SSH_USER:-alpine}@${NANOVM_SSH_HOST:-127.0.0.1}"
FRY_ROOT="${FRY_ROOT:-$(cd "${ROOT}/../fry" 2>/dev/null && pwd || true)}"
TARGET=aarch64-unknown-linux-musl
FRY_BIN="${FRY_BIN:-}"
if [[ -z "$FRY_BIN" ]]; then
  if [[ -x "${FRY_ROOT}/target/${TARGET}/release/fry" ]]; then
    FRY_BIN="${FRY_ROOT}/target/${TARGET}/release/fry"
  elif [[ -x "${FRY_ROOT}/target/release/fry" ]]; then
    FRY_BIN="${FRY_ROOT}/target/release/fry"
  else
    FRY_BIN="${FRY_ROOT}/target/${TARGET}/release/fry"
  fi
fi
FRY_DATA_DIR="${FRY_DATA_DIR:-/var/lib/nanovm/fry}"

export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

if [[ -z "${FRY_ROOT}" || ! -f "${FRY_ROOT}/Cargo.toml" ]]; then
  echo "Set FRY_ROOT to the fry repo (sibling default: ../fry)" >&2
  exit 1
fi

if [[ ! -f "$KEY" ]]; then
  echo "Missing ${KEY}; run make up first" >&2
  exit 1
fi

if [[ ! -x "$FRY_BIN" ]]; then
  echo "Building fry for ${TARGET}..."
  make -C "$FRY_ROOT" build-musl
fi

if [[ ! -x "$FRY_BIN" ]]; then
  echo "Missing ${FRY_BIN}" >&2
  exit 1
fi

SSH=(ssh -p "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
SCP=(scp -P "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)

"${SCP[@]}" "$FRY_BIN" "$REMOTE:/tmp/fry"
"${SSH[@]}" "$REMOTE" "doas install -m 0755 /tmp/fry /usr/local/bin/fry && rm -f /tmp/fry"
"${SSH[@]}" "$REMOTE" "doas mkdir -p '${FRY_DATA_DIR}' && doas chown alpine:alpine '${FRY_DATA_DIR}' && doas chmod 750 '${FRY_DATA_DIR}'"

if "${SSH[@]}" "$REMOTE" 'test -f /etc/nanovm/agent.env'; then
  if "${SSH[@]}" "$REMOTE" "grep -q '^FRY_DATA_DIR=' /etc/nanovm/agent.env"; then
    "${SSH[@]}" "$REMOTE" "doas sed -i 's|^FRY_DATA_DIR=.*|FRY_DATA_DIR=${FRY_DATA_DIR}|' /etc/nanovm/agent.env"
  else
    "${SSH[@]}" "$REMOTE" "doas tee -a /etc/nanovm/agent.env >/dev/null" <<<"FRY_DATA_DIR=${FRY_DATA_DIR}"
  fi
fi

"${SSH[@]}" "$REMOTE" 'fry --data '"${FRY_DATA_DIR}"' put global fry-version "nanovm-deployed"' >/dev/null

echo "Installed /usr/local/bin/fry (data: ${FRY_DATA_DIR})"
echo "  make vm-fry-get   # smoke test"
echo "  source /opt/nanovm/agents/common/fry.sh in agent run.sh"
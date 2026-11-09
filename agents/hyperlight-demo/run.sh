#!/bin/bash
set -euo pipefail

if [[ "${NANOVM_IN_HYPERLIGHT:-}" == "1" ]]; then
  echo "hyperlight-demo: running inside hluk (skipping nested POST /run)"
  exit 0
fi

URL="${HYPERLIGHT_BRIDGE_URL:-http://10.0.2.2:8765}"
TOKEN="${HYPERLIGHT_BRIDGE_TOKEN:-}"

auth_header=()
if [[ -n "$TOKEN" ]]; then
  auth_header=(-H "Authorization: Bearer ${TOKEN}")
fi

echo "Checking bridge at ${URL}/health ..."
if ! curl -sf "${auth_header[@]}" "${URL}/health"; then
  echo ""
  echo "Bridge unreachable. On the Mac host run: make hyperlight-install && make hyperlight-bridge" >&2
  echo "Guest uses QEMU gateway 10.0.2.2:8765 (see docs/hyperlight-hybrid.md)" >&2
  exit 1
fi
echo ""

CODE='print("hello from Hyperlight (via nanovm bridge)")'
BODY=$(python3 -c 'import json,sys; print(json.dumps({"code": sys.argv[1]}))' "$CODE")

echo "POST ${URL}/run ..."
resp=$(curl -sf "${auth_header[@]}" -X POST "${URL}/run" \
  -H "Content-Type: application/json" \
  -d "$BODY")

echo "$resp" | python3 -c "
import json, sys
d = json.load(sys.stdin)
print('ok:', d.get('ok'), 'exit:', d.get('exit_code'))
if d.get('stdout'):
    print('--- stdout ---')
    print(d['stdout'].rstrip())
if d.get('stderr'):
    print('--- stderr ---', file=sys.stderr)
    print(d['stderr'].rstrip(), file=sys.stderr)
if d.get('error'):
    print('error:', d['error'], file=sys.stderr)
    sys.exit(1)
if not d.get('ok'):
    sys.exit(d.get('exit_code') or 1)
"

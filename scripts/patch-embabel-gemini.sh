#!/usr/bin/env bash
# Add embabel-agent-starter-google-genai + default Gemini model to an Embabel template clone.
set -euo pipefail

PROJECT="${1:?usage: $0 <embabel-project-dir>}"
POM="$PROJECT/pom.xml"
PROPS="$PROJECT/src/main/resources/application.properties"

if [[ ! -f "$POM" ]]; then
  echo "missing $POM" >&2
  exit 1
fi

if ! grep -q 'embabel-agent-starter-google-genai' "$POM"; then
  GENAI_DEP='        <dependency>
            <groupId>com.embabel.agent</groupId>
            <artifactId>embabel-agent-starter-google-genai</artifactId>
            <version>${embabel-agent.version}</version>
        </dependency>
'
  python3 - "$POM" "$GENAI_DEP" <<'PY'
import sys
from pathlib import Path

pom = Path(sys.argv[1])
insert = sys.argv[2]
text = pom.read_text(encoding="utf-8")
needle = "embabel-agent-starter-shell"
idx = text.find(needle)
if idx < 0:
    raise SystemExit("embabel-agent-starter-shell not found in pom.xml")
close = text.find("</dependency>", idx)
if close < 0:
    raise SystemExit("could not find end of starter-shell dependency")
close += len("</dependency>")
text = text[:close] + "\n\n" + insert + text[close:]
pom.write_text(text, encoding="utf-8")
PY
fi

CHECK_ENV="$PROJECT/scripts/support/check_env.sh"
if [[ -f "$CHECK_ENV" ]] && ! grep -q 'GOOGLE_API_KEY set' "$CHECK_ENV"; then
  python3 - "$CHECK_ENV" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
old = """if [ "$OPENAI_KEY_MISSING" = true ] && [ "$ANTHROPIC_KEY_MISSING" = true ]; then
    echo "ERROR: Both OPENAI_API_KEY and ANTHROPIC_API_KEY are missing.\""""
if old not in text:
    raise SystemExit(0)
new = """if [ -n "${GOOGLE_API_KEY:-}" ]; then
    echo "GOOGLE_API_KEY set: Gemini models are available"
    exit 0
fi

if [ "$OPENAI_KEY_MISSING" = true ] && [ "$ANTHROPIC_KEY_MISSING" = true ]; then
    echo "ERROR: OPENAI_API_KEY, ANTHROPIC_API_KEY, and GOOGLE_API_KEY are missing.\""""
path.write_text(text.replace(old, new, 1), encoding="utf-8")
PY
fi

mkdir -p "$(dirname "$PROPS")"
touch "$PROPS"
if ! grep -q '^embabel\.models\.default-llm=' "$PROPS" 2>/dev/null; then
  {
    echo ""
    echo "# nanovm: default LLM when GOOGLE_API_KEY is set at runtime"
    echo "embabel.models.default-llm=gemini-2.5-flash"
  } >>"$PROPS"
fi

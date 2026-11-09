"""Run nanovm agents inside Hyperlight via hluk (host-side)."""

from __future__ import annotations

import json
import os
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKSPACE = Path(os.environ.get("HYPERLIGHT_WORKSPACE", ROOT / ".hyperlight" / "workspace"))
HOST_ENV_DIR = ROOT / ".nanovm" / "agent-env"
RUN_TIMEOUT = int(os.environ.get("HYPERLIGHT_RUN_TIMEOUT_SEC", "900"))


def hluk_path() -> str | None:
    for d in os.environ.get("PATH", "").split(os.pathsep):
        p = Path(d) / "hluk"
        if p.is_file():
            return str(p)
    home = Path.home() / ".local" / "bin" / "hluk"
    if home.is_file():
        return str(home)
    return None


def manifest_entry(agent_id: str) -> str:
    mf = ROOT / "agents" / agent_id / "manifest.yaml"
    if not mf.is_file():
        raise FileNotFoundError(f"unknown agent: {agent_id}")
    for line in mf.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^entry:\s*(.+)\s*$", line)
        if m:
            return m.group(1).strip().strip('"').strip("'")
    return "run.sh"


def load_env_file(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not path.is_file():
        return out
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, _, v = line.partition("=")
        out[k.strip()] = v.strip()
    return out


def merged_agent_env(agent_id: str, overrides: dict[str, str] | None = None) -> dict[str, str]:
    env: dict[str, str] = {}
    env.update(load_env_file(ROOT / ".env"))
    env.update(load_env_file(HOST_ENV_DIR / f"{agent_id}.env"))
    if overrides:
        env.update({k: v for k, v in overrides.items() if v is not None})
    env["NANOVM_AGENT_ID"] = agent_id
    env["NANOVM_ROOT"] = "/nanovm"
    env["NANOVM_IN_HYPERLIGHT"] = "1"
    env["NANOVM_HYPERLIGHT"] = "0"
    return env


def build_main_py(agent_id: str, entry: str, env: dict[str, str]) -> str:
    # Bootstrap inside the micro-VM: apply env, then common entry runner (no bash required).
    env_json = json.dumps(env)
    return f'''\
import json
import os
import subprocess
import sys

env = json.loads({env_json!r})
os.environ.update(env)
runner = "/nanovm/agents/common/hyperlight_run_entry.py"
sys.exit(subprocess.call([sys.executable, runner], env=os.environ))
'''


def run_agent_in_hyperlight(
    agent_id: str,
    *,
    extra_env: dict[str, str] | None = None,
) -> dict:
    if not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", agent_id):
        return {"ok": False, "error": "invalid agent_id"}

    hluk = hluk_path()
    if not hluk:
        return {"ok": False, "error": "hluk not found; run: make hyperlight-install"}
    if not WORKSPACE.is_dir():
        return {"ok": False, "error": f"workspace missing: {WORKSPACE}"}

    repo_mount = ROOT.resolve()
    toml = WORKSPACE / "hluk.toml"
    if toml.is_file() and f"{repo_mount}:/nanovm:ro" not in toml.read_text(encoding="utf-8"):
        return {
            "ok": False,
            "error": "hluk.toml not configured; run: make hyperlight-install",
        }

    try:
        entry = manifest_entry(agent_id)
    except FileNotFoundError as exc:
        return {"ok": False, "error": str(exc)}

    env = merged_agent_env(agent_id, extra_env)
    main_py = WORKSPACE / "main.py"
    main_py.write_text(build_main_py(agent_id, entry, env), encoding="utf-8")

    try:
        proc = subprocess.run(
            [hluk, "run"],
            cwd=WORKSPACE,
            capture_output=True,
            text=True,
            timeout=RUN_TIMEOUT,
            env={**os.environ, "NANOVM_AGENT_ID": agent_id},
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": f"hluk run timed out after {RUN_TIMEOUT}s"}
    except OSError as exc:
        return {"ok": False, "error": str(exc)}

    return {
        "ok": proc.returncode == 0,
        "exit_code": proc.returncode,
        "stdout": proc.stdout,
        "stderr": proc.stderr,
        "agent_id": agent_id,
    }

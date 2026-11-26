"""Run nanovm agents inside Hyperlight via hluk (host-side)."""

from __future__ import annotations

import importlib.util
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


def manifest_runtime(agent_id: str) -> str:
    mf = ROOT / "agents" / agent_id / "manifest.yaml"
    if not mf.is_file():
        return "bash"
    for line in mf.read_text(encoding="utf-8").splitlines():
        if line.startswith("runtime:"):
            return line.split(":", 1)[1].strip().strip('"').strip("'")
    return "bash"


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


def _apply_reaper_gemini(env: dict[str, str]) -> None:
    if env.get("GOOGLE_API_KEY", "").strip() or env.get("GEMINI_API_KEY", "").strip():
        return
    helper = ROOT / "scripts" / "reaper_gemini_env.py"
    if not helper.is_file():
        return
    try:
        spec = importlib.util.spec_from_file_location("reaper_gemini_env", helper)
        if spec is None or spec.loader is None:
            return
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        key = mod.resolve_google_api_key()
        if key:
            env["GOOGLE_API_KEY"] = key
    except (OSError, ImportError, AttributeError, json.JSONDecodeError, ValueError):
        return


def merged_agent_env(agent_id: str, overrides: dict[str, str] | None = None) -> dict[str, str]:
    env: dict[str, str] = {}
    env.update(load_env_file(ROOT / ".env"))
    env.update(load_env_file(HOST_ENV_DIR / f"{agent_id}.env"))
    _apply_reaper_gemini(env)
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


def embabel_shell_command(agent_id: str) -> str:
    mf = ROOT / "agents" / agent_id / "manifest.yaml"
    if not mf.is_file():
        return "demo"
    in_embabel = False
    for line in mf.read_text(encoding="utf-8").splitlines():
        if line.startswith("embabel:"):
            in_embabel = True
            continue
        if in_embabel and line.startswith("  shell_command:"):
            return line.split(":", 1)[1].strip().strip('"').strip("'") or "demo"
        if in_embabel and line and not line.startswith(" "):
            break
    return "demo"


def run_hluk_agent_workspace(
    agent_id: str,
    *,
    extra_env: dict[str, str] | None = None,
    build_script: str,
) -> dict:
    agent_dir = ROOT / "agents" / agent_id
    toml = agent_dir / "hluk.toml"
    cpio = agent_dir / ".hluk" / "rootfs.cpio"
    if not toml.is_file():
        return {"ok": False, "error": f"missing {toml}"}
    if not cpio.is_file():
        return {
            "ok": False,
            "error": f"hluk rootfs not built; run: ./{build_script} {agent_id}",
        }
    repo_mount = ROOT.resolve()
    runtime = manifest_runtime(agent_id)
    text = toml.read_text(encoding="utf-8")
    # Java / native agent rootfs is self-contained; hostfs mount breaks many hluk guests.
    if runtime in ("embabel", "graal-native", "hluk-graal"):
        text = re.sub(r"^mounts\s*=.*\n?", "", text, count=1, flags=re.M)
    elif runtime != "embabel":
        mount_line = f'mounts = ["{repo_mount}:/nanovm:ro"]'
        if not re.search(r"^mounts\s*=", text, re.M):
            text = text.replace("[run]\n", f"[run]\n{mount_line}\n", 1)
        else:
            text = re.sub(r"^mounts\s*=.*$", mount_line, text, count=1, flags=re.M)
    toml.write_text(text, encoding="utf-8")

    hluk = hluk_path()
    if not hluk:
        return {"ok": False, "error": "hluk not found; run: make hyperlight-install"}

    env = merged_agent_env(agent_id, extra_env)
    if manifest_runtime(agent_id) == "embabel":
        env["EMBABEL_SHELL_COMMAND"] = embabel_shell_command(agent_id)

    hluk_cmd = [hluk, "run", "--cold"]
    if manifest_runtime(agent_id) == "embabel":
        for key in ("GOOGLE_API_KEY", "GEMINI_API_KEY", "OPENAI_API_KEY", "ANTHROPIC_API_KEY"):
            val = env.get(key, "").strip()
            if val:
                hluk_cmd.extend(["--env", f"{key}={val}"])

    try:
        proc = subprocess.run(
            hluk_cmd,
            cwd=agent_dir,
            capture_output=True,
            text=True,
            timeout=RUN_TIMEOUT,
            env={**os.environ, **env},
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


def run_embabel_on_host(
    agent_id: str,
    *,
    extra_env: dict[str, str] | None = None,
) -> dict:
    """Run Embabel Spring Shell on the Mac JVM (Gemini via .env / Reaper)."""
    agent_dir = ROOT / "agents" / agent_id
    script = ROOT / "scripts" / "run-embabel-agent.sh"
    if not script.is_file():
        return {"ok": False, "error": f"missing {script}"}
    if not (agent_dir / "embabel-project").is_dir():
        return {
            "ok": False,
            "error": f"missing {agent_dir}/embabel-project; run init + build",
        }
    env = merged_agent_env(agent_id, extra_env)
    env["EMBABEL_SHELL_COMMAND"] = embabel_shell_command(agent_id)
    try:
        proc = subprocess.run(
            [str(script), str(agent_dir)],
            cwd=ROOT,
            capture_output=True,
            text=True,
            timeout=RUN_TIMEOUT,
            env={**os.environ, **env},
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": f"embabel run timed out after {RUN_TIMEOUT}s"}
    except OSError as exc:
        return {"ok": False, "error": str(exc)}
    return {
        "ok": proc.returncode == 0,
        "exit_code": proc.returncode,
        "stdout": proc.stdout,
        "stderr": proc.stderr,
        "agent_id": agent_id,
        "runtime": "embabel-host",
    }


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

    runtime = manifest_runtime(agent_id)
    if runtime in ("graal-native", "hluk-graal"):
        return run_hluk_agent_workspace(
            agent_id,
            extra_env=extra_env,
            build_script="scripts/build-hluk-graal-agent.sh",
        )
    if runtime == "embabel":
        # Default: hluk Java micro-VM. Mac JVM fallback: NANOVM_EMBABEL_HOST_FALLBACK=1.
        hluk_result = run_hluk_agent_workspace(
            agent_id,
            extra_env=extra_env,
            build_script="scripts/build-hluk-embabel-agent.sh",
        )
        if hluk_result.get("ok"):
            return hluk_result
        if os.environ.get("NANOVM_EMBABEL_HOST_FALLBACK", "1") == "1":
            host_result = run_embabel_on_host(agent_id, extra_env=extra_env)
            if host_result.get("ok"):
                return host_result
        err = (hluk_result.get("stderr") or "") + (hluk_result.get("stdout") or "")
        if "Guest aborted" in err or "Hyperlight VM error" in err:
            hluk_result.setdefault(
                "error",
                "Embabel hluk guest failed (Spring jar in java rootfs). "
                "Try make embabel-gemini-build, more scratch_mb, or NANOVM_EMBABEL_HOST_FALLBACK=1.",
            )
        return hluk_result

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
            env={**os.environ, **env},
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

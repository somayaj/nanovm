#!/usr/bin/env python3
"""Run a nanovm agent manifest entry inside hluk (python rootfs often has no bash)."""

from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path


def manifest_field(manifest: Path, key: str) -> str:
    if not manifest.is_file():
        return ""
    for line in manifest.read_text(encoding="utf-8").splitlines():
        if line.startswith(f"{key}:"):
            return line.split(":", 1)[1].strip().strip('"').strip("'")
    return ""


def py_targets_from_run_sh(run_sh: Path) -> list[str]:
    names: list[str] = []
    for line in run_sh.read_text(encoding="utf-8").splitlines():
        m = re.search(
            r'exec\s+python3\s+"?\$\{SCRIPT_DIR\}/([^"\s]+)"?',
            line,
        )
        if m:
            names.append(m.group(1))
        m2 = re.search(r"exec\s+python3\s+\"?([^\"\\s]+\\.py)\"?", line)
        if m2:
            names.append(Path(m2.group(1)).name)
    return names


def run_sh_without_shell(agent_dir: Path, run_sh: Path, manifest: Path) -> int:
    text = manifest.read_text(encoding="utf-8") if manifest.is_file() else ""
    has_cursor = bool(re.search(r"^cursor:", text, re.M))
    api_key = os.environ.get("CURSOR_API_KEY", "").strip()
    py_files = py_targets_from_run_sh(run_sh)

    if has_cursor and api_key:
        for name in py_files:
            if name.startswith("cursor_") and (agent_dir / name).is_file():
                return subprocess.call(
                    [sys.executable, str(agent_dir / name)],
                    env=os.environ,
                )

    for name in py_files:
        path = agent_dir / name
        if path.is_file() and not name.startswith("cursor_"):
            return subprocess.call([sys.executable, str(path)], env=os.environ)

    for name in py_files:
        path = agent_dir / name
        if path.is_file():
            return subprocess.call([sys.executable, str(path)], env=os.environ)

    print(
        f"cannot run {run_sh.name} without a shell in the hluk python rootfs",
        file=sys.stderr,
    )
    return 127


def main() -> int:
    root = os.environ.get("NANOVM_ROOT", "/nanovm")
    agent_id = os.environ.get("NANOVM_AGENT_ID", "").strip()
    if not agent_id:
        print("NANOVM_AGENT_ID required", file=sys.stderr)
        return 2

    agent_dir = Path(root) / "agents" / agent_id
    manifest = agent_dir / "manifest.yaml"
    entry = manifest_field(manifest, "entry") or "run.sh"
    runtime = manifest_field(manifest, "runtime") or "bash"
    if runtime in ("graal-native", "hluk-graal", "embabel"):
        print(
            f"runtime {runtime} must run on the Mac host via Hyperlight, not in python hluk",
            file=sys.stderr,
        )
        return 1
    entry_path = agent_dir / entry

    os.chdir(agent_dir)
    env = os.environ.copy()

    if entry.endswith(".py") or runtime == "python3":
        return subprocess.call([sys.executable, str(entry_path)], env=env)

    if entry_path.suffix == ".sh" and entry_path.is_file():
        if Path("/bin/bash").is_file():
            return subprocess.call(["/bin/bash", str(entry_path)], env=env)
        return run_sh_without_shell(agent_dir, entry_path, manifest)

    for shell in ("/bin/bash", "/bin/sh"):
        if Path(shell).is_file():
            return subprocess.call([shell, str(entry_path)], env=env)

    if entry_path.is_file():
        return subprocess.call([str(entry_path)], env=env)

    print(f"entry not found: {entry_path}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())

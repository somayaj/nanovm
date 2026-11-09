#!/usr/bin/env python3
"""Host-side HTTP bridge: guest agents POST Python; runs in Hyperlight via hluk."""

from __future__ import annotations

import json
import os
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKSPACE = Path(os.environ.get("HYPERLIGHT_WORKSPACE", ROOT / ".hyperlight" / "workspace"))
HOST = os.environ.get("HYPERLIGHT_BRIDGE_HOST", "0.0.0.0")
PORT = int(os.environ.get("HYPERLIGHT_BRIDGE_PORT", "8765"))
TOKEN = os.environ.get("HYPERLIGHT_BRIDGE_TOKEN", "").strip()
RUN_TIMEOUT = int(os.environ.get("HYPERLIGHT_RUN_TIMEOUT_SEC", "120"))

sys.path.insert(0, str(ROOT / "scripts"))
from hyperlight_agent import run_agent_in_hyperlight  # noqa: E402


def hluk_path() -> str | None:
    for d in (os.environ.get("PATH", "").split(os.pathsep)):
        p = Path(d) / "hluk"
        if p.is_file():
            return str(p)
    home = Path.home() / ".local" / "bin" / "hluk"
    if home.is_file():
        return str(home)
    return None


def run_python_in_hyperlight(code: str) -> dict:
    hluk = hluk_path()
    if not hluk:
        return {"ok": False, "error": "hluk not found; run: make hyperlight-install"}
    if not WORKSPACE.is_dir():
        return {"ok": False, "error": f"workspace missing: {WORKSPACE}; run: make hyperlight-install"}

    main_py = WORKSPACE / "main.py"
    main_py.write_text(code, encoding="utf-8")

    try:
        proc = subprocess.run(
            [hluk, "run"],
            cwd=WORKSPACE,
            capture_output=True,
            text=True,
            timeout=RUN_TIMEOUT,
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
    }


class Handler(BaseHTTPRequestHandler):
    server_version = "nanovm-hyperlight-bridge/1.0"

    def _auth_ok(self) -> bool:
        if not TOKEN:
            return True
        auth = self.headers.get("Authorization", "")
        return auth == f"Bearer {TOKEN}"

    def _json(self, code: int, body: dict) -> None:
        raw = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self) -> None:
        if self.path.rstrip("/") == "/health":
            self._json(
                200,
                {
                    "ok": True,
                    "hluk": hluk_path(),
                    "workspace": str(WORKSPACE),
                    "run_agent": True,
                },
            )
            return
        self._json(404, {"ok": False, "error": "not found"})

    def do_POST(self) -> None:
        if not self._auth_ok():
            self._json(401, {"ok": False, "error": "unauthorized"})
            return
        path = self.path.rstrip("/")
        if path not in ("/run", "/run-agent"):
            self._json(404, {"ok": False, "error": "not found"})
            return

        max_body = 512_000 if path == "/run-agent" else 256_000
        length = int(self.headers.get("Content-Length", "0") or "0")
        if length <= 0 or length > max_body:
            self._json(400, {"ok": False, "error": "invalid body size"})
            return
        try:
            payload = json.loads(self.rfile.read(length).decode())
        except (json.JSONDecodeError, UnicodeDecodeError):
            self._json(400, {"ok": False, "error": "invalid json"})
            return

        if path == "/run-agent":
            agent_id = payload.get("agent_id")
            if not isinstance(agent_id, str) or not agent_id.strip():
                self._json(400, {"ok": False, "error": "agent_id required"})
                return
            extra = payload.get("env")
            if extra is not None and not isinstance(extra, dict):
                self._json(400, {"ok": False, "error": "env must be an object"})
                return
            self._json(200, run_agent_in_hyperlight(agent_id.strip(), extra_env=extra))
            return

        code = payload.get("code")
        if not isinstance(code, str) or not code.strip():
            self._json(400, {"ok": False, "error": "code required"})
            return

        self._json(200, run_python_in_hyperlight(code))

    def log_message(self, fmt: str, *args) -> None:
        sys.stderr.write(f"{self.address_string()} - {fmt % args}\n")


def main() -> None:
    if not WORKSPACE.is_dir():
        print(
            f"workspace {WORKSPACE} missing; run: make hyperlight-install",
            file=sys.stderr,
        )
        sys.exit(1)
    httpd = ThreadingHTTPServer((HOST, PORT), Handler)
    print(f"hyperlight bridge on {HOST}:{PORT} workspace={WORKSPACE}", file=sys.stderr)
    if TOKEN:
        print("auth: Bearer token required", file=sys.stderr)
    else:
        print("auth: none (set HYPERLIGHT_BRIDGE_TOKEN for production)", file=sys.stderr)
    httpd.serve_forever()


if __name__ == "__main__":
    main()

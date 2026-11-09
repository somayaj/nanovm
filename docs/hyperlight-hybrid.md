# Hyperlight hybrid (nanovm + host sandboxes)

**nanovm** stays the scheduler: cron, secrets, Slack/email, Composer API on a small Alpine guest.

**Hyperlight** (`hluk`) on your **Mac** runs untrusted or experimental code in **micro-VMs** with hypervisor isolation and fast snapshot restore ([CNCF overview](https://www.cncf.io/blog/2026/11/09/run-linux-applications-in-hypervisor-isolated-micro-vms-with-hyperlight/)).

## Architecture

```text
┌─────────────────────────────────────────────────────────┐
│  Mac host                                                │
│  ┌──────────────────┐    Hypervisor.framework (HVF)      │
│  │ hyperlight-bridge │──► hluk run (micro-VM / snapshot) │
│  │ :8765             │                                   │
│  └────────▲─────────┘                                   │
│           │ 10.0.2.2:8765 (QEMU user net)                 │
│  ┌────────┴─────────┐                                   │
│  │ QEMU nanovm       │  nanovm-run, cron, agents          │
│  │ Alpine guest      │                                   │
│  └──────────────────┘                                   │
└─────────────────────────────────────────────────────────┘
```

**Cron and schedules stay on the Alpine guest** (`nanovm-run`). Each run is dispatched to the Mac: the guest POSTs **`/run-agent`**; the bridge bind-mounts the repo into `hluk` and runs that agent’s `manifest` entry on the host in a micro-VM.

Untrusted one-off Python can still use **`POST /run`** with inline `code`.

## One-time setup (Mac)

```bash
make hyperlight-install   # hluk, workspace, repo mount + outbound net in hluk.toml
```

The bridge **starts automatically** when you run `make up` or `make deploy-agents` (unless `NANOVM_AUTO_HYPERLIGHT=0` in `.env`).

Manual control:

```bash
./scripts/ensure-hyperlight-bridge.sh status
make hyperlight-bridge    # foreground (same server; use if auto-start failed)
```

Guest env on deploy: `HYPERLIGHT_BRIDGE_URL`, `HYPERLIGHT_BRIDGE_TOKEN`, `NANOVM_HYPERLIGHT=1` (set `NANOVM_HYPERLIGHT=0` to run only in the guest). Host secrets for `hluk` are mirrored under `.nanovm/agent-env/` when you `make deploy-agents`.

Optional: set `HYPERLIGHT_BRIDGE_TOKEN` in `.env` and pass the same value to the bridge (see `.env.example`).

## From the guest

```bash
make deploy-agents
make vm-run AGENT=hyperlight-demo
```

Or inside the VM:

```bash
nanovm-run run hyperlight-demo
```

Env override: `HYPERLIGHT_BRIDGE_URL` (default `http://10.0.2.2:8765`).

## API (bridge)

| Method | Path | Body |
|--------|------|------|
| `GET` | `/health` | — returns `{"ok":true,"hluk":...}` |
| `POST` | `/run-agent` | `{"agent_id":"news","env":{...}}` runs `agents/<id>/` via `hluk` |
| `POST` | `/run` | `{"code":"<python source>"}` → stdout/stderr JSON |

Env override: `HYPERLIGHT_RUN_TIMEOUT_SEC` (default **900** for agent runs).

## When to use which

| nanovm guest | Hyperlight (host) |
|--------------|-------------------|
| Cron, `nanovm-run list`, deploy bundle | Agent `run.sh` / Python entry |
| Dispatch + logs | Cursor, Slack, RSS, network I/O |
| `NANOVM_HYPERLIGHT=0` fallback | Per-run hypervisor boundary |

If the bridge is down, runs fall back to the guest when `NANOVM_HYPERLIGHT_FALLBACK=1` (default).

## Security

The bridge is for **local dev** with your VM. Do not expose port 8765 on the public internet. Use `HYPERLIGHT_BRIDGE_TOKEN` if multiple users share the machine.

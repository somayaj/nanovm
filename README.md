# nanovm

Minimal Linux VM (Alpine + QEMU) or Docker container for running **registered agents** on macOS Apple Silicon.

## Prerequisites

```bash
brew install qemu cdrtools   # QEMU path only
# Docker Desktop            # Docker path only
cp .env.example .env         # optional; required for `news` agent
```

---

## Path 1 — QEMU VM (full nanovm + multi-agent)

### First-time boot

```bash
cd /path/to/nanovm
make fresh
make status
make deploy-agents
```

### Use agents on the VM

```bash
make vm-list
make vm-run AGENT=example
make vm-run AGENT=news
make vm-news
make ssh
```

Inside the VM:

```bash
nanovm-run list
nanovm-run run news
nanovm-run sync-schedules   # install cron from manifest schedule: blocks
nanovm-run daemon <id>      # if manifest mode is daemon
nanovm-run stop <id>
```

Agent cron is configured in each `agents/<id>/manifest.yaml`:

```yaml
schedule:
  cron: "0 8 * * 1-5"
  timezone: America/Chicago
  enabled: true
```

The `news` agent runs **every hour on the hour** (`0 * * * *`) in `America/Chicago`.

After editing, run `make deploy-agents` or `make vm-sync-schedules`.

Logs: `/var/log/nanovm/<agent-id>.log`

### Day-to-day

```bash
make up
make down
make deploy-agents
```

---

## Path 2 — Docker (quick, no VM)

```bash
cp .env.example .env
make docker-build
make docker-news        # one-shot Slack post (legacy single-agent image)
make docker-up          # optional background container
make docker-shell
make docker-down
```

---

## Path 3 — Run on Mac without VM

Same agent code as the guest:

```bash
cp .env.example .env
make news               # runs agents/news via platform/nanovm-run on host
```

---

## Hyperlight hybrid (optional)

Run **untrusted Python** on the **Mac** in Hyperlight micro-VMs; **nanovm** stays the cron/agent guest. See [docs/hyperlight-hybrid.md](docs/hyperlight-hybrid.md).

```bash
make up
make deploy-agents
make vm-hyperlight-demo
```

Set `NANOVM_AUTO_HYPERLIGHT=0` in `.env` to skip auto-starting the bridge.

## Add a new agent

1. Create `agents/<id>/manifest.yaml`, `run.sh`, and any code.
2. `chmod +x agents/<id>/run.sh`
3. QEMU: `make deploy-agents` then `make vm-run AGENT=<id>`
4. Host test: `NANOVM_ROOT=. NANOVM_ENV_FILE=.env ./platform/nanovm-run run <id>`

See `agents/example/` for a minimal manifest.

---

## Layout

| Path | Role |
|------|------|
| `platform/nanovm-run` | Dispatcher (`list`, `run`, `daemon`, `stop`) |
| `agents/*/` | One folder per agent + `manifest.yaml` |
| `.nanovm/` | VM disk, SSH keys, seed (gitignored) |
| `.env` | Secrets (gitignored) |

## VM resources

- 512 MiB RAM, 2 vCPUs, SSH on `localhost:2222` (user `alpine`)

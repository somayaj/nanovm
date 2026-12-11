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

### Shared agent memory (`fry`)

Cross-built from the sibling `fry` repo at `/Users/sunny/fry` (embedded KV + inbox):

```bash
cd ../fry && make build-alpine-docker
cd ../nanovm && make up && make deploy-fry
make vm-fry-get   # prints: nanovm-deployed
```

In an agent `run.sh`: `source /opt/nanovm/agents/common/fry.sh` then `fry_put global mykey "value"`.
Data directory on the guest: `/var/lib/nanovm/fry`.

**Agent bus:** `run.sh` wrappers source `agents/common/run_agent_with_fry.sh` so each run
announces start/finish to fry (`fry-board` inbox + broadcast `*`). On start, peers are acked and
optionally get a **scripted banter** reply (`NANOVM_FRY_BANTER=1`, default). Set a one-line
finish blurb via `agents.common.fry_summary.write_fry_summary` or `NANOVM_FRY_SUMMARY`.
**Slack mirror:** agent `fry-board` posts inbox + KV to `#agent-board` (set
`AGENT_BOARD_SLACK_WEBHOOK_URL` in `.env`). **`agent-lounge`** runs every 10 minutes and calls
Fireworks Nexus (`NEXUS_API_KEY`, model `NEXUS_MODEL`, default `nexus/auto`) for short friendly
banter broadcast to `*`. Set `NANOVM_FRY_NEXUS=0` to turn Nexus off; lounge then uses Composer
(`CURSOR_API_KEY`). Install fry on the guest with `make deploy-fry`.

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

## Hyperlight hybrid (default for agent runs)

**Cron stays on the Alpine guest.** Each `nanovm-run run <id>` dispatches to a **Hyperlight** micro-VM on your Mac via `POST /run-agent` on the bridge (`:8765`, gateway `10.0.2.2` from the guest).

Full architecture and API: [docs/hyperlight-hybrid.md](docs/hyperlight-hybrid.md).

```bash
make hyperlight-install   # hluk + python-shell workspace (once)
make up                  # VM + bridge
make deploy-agents
make vm-run AGENT=news
```

| Knob | Meaning |
|------|--------|
| `NANOVM_HYPERLIGHT=1` | Dispatch to Mac (default after deploy) |
| `NANOVM_HYPERLIGHT_FALLBACK=1` | Run in guest if bridge is down |
| `NANOVM_AUTO_HYPERLIGHT=0` | Do not auto-start bridge on `make up` |

```bash
./scripts/ensure-hyperlight-bridge.sh status
make vm-hyperlight-demo   # smoke test POST /run
```

## Agent runtimes (`manifest.yaml`)

| `runtime` | Where work runs | Template / docs |
|-----------|-----------------|------------------|
| `bash` / `python3` | hluk **python-shell** (HTTPS, repo mounted at `/nanovm`) | `agents/example/`, `agents/news/` |
| `embabel` | hluk **Java rootfs** + Spring Boot Embabel jar | [docs/embabel-agents.md](docs/embabel-agents.md), `agents/_template-embabel/` |
| `graal-native` | hluk micro-VM, **native** `/agent` binary | [docs/hluk-graal-native.md](docs/hluk-graal-native.md), `agents/_template-graal-hluk/` |

### Embabel in a micro-VM

[Embabel](https://github.com/embabel/embabel-agent) (GOAP / Spring AI) runs **inside hluk**, not on the bare host. The guest runs `java -jar /app/application.jar` with outbound network and a larger scratch image (~1536 MiB). Full detail: [docs/embabel-agents.md](docs/embabel-agents.md).

**Prerequisites:** `make hyperlight-install`, **Docker** (for `hluk build`), **JDK 21+** (Maven uses `embabel-project/mvnw`). New Embabel scaffolds are patched for **Google Gemini** (`GOOGLE_API_KEY` in `.env`, default model `gemini-2.5-flash`). Optional: `OPENAI_API_KEY` / `ANTHROPIC_API_KEY` via the upstream template Maven profiles. **Composer** (`CURSOR_API_KEY`) is only for bash `cursor:` agents (`agents/news/`).

**How to add an Embabel agent**

1. **Scaffold** — copies `agents/_template-embabel/`, clones the official [kotlin](https://github.com/embabel/kotlin-agent-template) or [java](https://github.com/embabel/java-agent-template) template into `agents/<id>/embabel-project/` (that tree is **gitignored**; commit `manifest.yaml`, `hluk.toml`, `Dockerfile.hluk`, and `rootfs/`).

   ```bash
   ./scripts/init-embabel-agent.sh my-agent kotlin   # or java
   # same as: make hluk-embabel-init AGENT=my-agent LANG=kotlin
   ```

2. **Implement** — add `@Agent` classes and actions under `agents/<id>/embabel-project/`. The template ships with Spring Shell commands (`demo`, etc. in `DemoShell`); wire a non-interactive entry via `embabel.shell_command` in `manifest.yaml` (bridge sets `EMBABEL_SHELL_COMMAND` on dispatch).

3. **Configure `manifest.yaml`** — keep `runtime: embabel`. Set `schedule` / `env` like other agents (e.g. `SLACK_WEBHOOK_URL` if you post externally). List every secret the jar or shell needs under `env:` so deploy mirrors them into `.nanovm/agent-env/`.

   ```yaml
   runtime: embabel
   embabel:
     template: kotlin
     shell_command: demo   # Spring Shell command run once in the guest
   env:
     - GOOGLE_API_KEY   # Gemini (default in nanovm); or OPENAI / ANTHROPIC
   ```

4. **Build the hluk rootfs** — packages the fat jar and bakes `rootfs.cpio` (also gitignored):

   ```bash
   ./scripts/build-hluk-embabel-agent.sh my-agent
   # same as: make hluk-embabel-build AGENT=my-agent
   make embabel-gemini-build          # Embabel demo + Gemini jar/rootfs
   make sync-gemini-reaper            # GOOGLE_API_KEY from ~/reaper/settings.json
   make deploy-agents && make vm-embabel-gemini
   ```

5. **Deploy and run**

   ```bash
   make deploy-agents
   make vm-run AGENT=my-agent
   ```

   With Hyperlight enabled (default after deploy), the Alpine guest POSTs to the Mac bridge; the host runs `hluk run` in `agents/<id>/`.

**Local dev on the Mac (optional, not used by cron):**

```bash
cd agents/my-agent/embabel-project && ./scripts/shell.sh
./scripts/run-embabel-agent.sh ./agents/my-agent
```

### Graal native in hluk (thin JVM-less agents)

```bash
make hluk-graal-init AGENT=my-native-agent
make hluk-graal-build AGENT=my-native-agent
make vm-run AGENT=my-native-agent
```

## Add a new agent

**Python / bash (usual path)**

1. Create `agents/<id>/manifest.yaml`, `run.sh`, and code.
2. `chmod +x agents/<id>/run.sh`
3. `make deploy-agents` then `make vm-run AGENT=<id>`

**Embabel** — see [Embabel in a micro-VM](#embabel-in-a-micro-vm) above (init → code in `embabel-project/` → `build-hluk-embabel-agent.sh` → `deploy-agents`). Rebuild the rootfs after jar changes.

**Graal native**

1. `make hluk-graal-init AGENT=<id>` (or `init-graal-hluk-agent.sh`).
2. `make hluk-graal-build AGENT=<id>` before the first `vm-run`.
3. `make deploy-agents` so the guest sees `manifest.yaml` and cron.

Host-only test without VM:

```bash
NANOVM_ROOT=. NANOVM_ENV_FILE=.env ./platform/nanovm-run run <id>
```

See `agents/example/` for a minimal bash agent.

---

## Layout

| Path | Role |
|------|------|
| `platform/nanovm-run` | Dispatcher (`list`, `run`, `daemon`, `stop`) |
| `agents/*/` | One folder per agent + `manifest.yaml` |
| `agents/common/` | Hyperlight dispatch, job sources, `fry.sh` agent memory helpers |
| `scripts/hyperlight-bridge.py` | Mac bridge (`/run-agent`, `/run`) |
| `scripts/build-hluk-embabel-agent.sh` | Maven + Docker rootfs for Embabel agents |
| `docs/hyperlight-hybrid.md` | Bridge + cron architecture |
| `docs/embabel-agents.md` | Embabel in hluk |
| `docs/hluk-graal-native.md` | Graal native in hluk |
| `.nanovm/` | VM disk, SSH keys, bridge pid, agent-env mirror (gitignored) |
| `.hyperlight/` | hluk python-shell workspace (gitignored) |
| `.env` | Secrets (gitignored) |

## VM resources

- 512 MiB RAM, 2 vCPUs, SSH on `localhost:2222` (user `alpine`)

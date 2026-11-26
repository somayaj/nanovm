# Embabel agents in hluk micro-VMs

[Embabel](https://github.com/embabel/embabel-agent) runs **inside a Hyperlight micro-VM** with a **Java rootfs** and your **Spring Boot** fat jar — not on the bare Mac host.

- Framework: [embabel/embabel-agent](https://github.com/embabel/embabel-agent)
- Hub: [hub.embabel.com](https://hub.embabel.com/getting-started)
- Templates: [kotlin-agent-template](https://github.com/embabel/kotlin-agent-template) · [java-agent-template](https://github.com/embabel/java-agent-template)

## Flow

```text
cron (Alpine) → Hyperlight POST /run-agent → hluk run (agents/<id>/hluk.toml)
                                                └─ guest_exec: /app/run.sh
                                                   java -jar /app/application.jar
                                                   (1536 MiB, outbound net ON)
```

## Scaffold

```bash
./scripts/init-embabel-agent.sh my-agent kotlin   # or java
./scripts/build-hluk-embabel-agent.sh my-agent    # mvn package + hluk build
make deploy-agents
make vm-run AGENT=my-agent
```

## Requirements

- **hluk** — `make hyperlight-install`
- **Docker** — `hluk build` exports the rootfs CPIO
- **JDK 21+ / Maven** — used by `build-hluk-embabel-agent.sh` via `embabel-project/mvnw`
- **`.env`** — **`GOOGLE_API_KEY`** (recommended; nanovm patches new agents with `embabel-agent-starter-google-genai` and `gemini-2.5-flash`). Optional: `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`. Composer / `CURSOR_API_KEY` is for bash `cursor:` agents only.

## Layout

| Path | Role |
|------|------|
| `manifest.yaml` | `runtime: embabel`, `embabel.shell_command` (default `demo`) |
| `embabel-project/` | Official Embabel template (from init) |
| `hluk.toml` | `dockerfile`, `guest_exec`, `scratch_mb = 1536` |
| `Dockerfile.hluk` | Java rootfs + jar + `/app/run.sh` |
| `build/application.jar` | Output of Maven (input to Docker build) |
| `.hluk/rootfs.cpio` | Built rootfs (gitignored) |

## Gemini (default in nanovm)

`init-embabel-agent.sh` and `build-hluk-embabel-agent.sh` run `scripts/patch-embabel-gemini.sh`, which adds `embabel-agent-starter-google-genai` and sets `embabel.models.default-llm=gemini-2.5-flash` in `application.properties`.

1. [Google AI Studio](https://aistudio.google.com/apikey) → create an API key, **or** reuse Reaper: `./scripts/sync-gemini-key-from-reaper.sh` (reads `tokens.__gemini__` from `~/reaper/settings.json`). Hyperlight also falls back to Reaper when `.env` has no `GOOGLE_API_KEY`.
2. Put `GOOGLE_API_KEY=...` in `.env` and list `GOOGLE_API_KEY` under `env:` in `manifest.yaml`.
3. The Hyperlight bridge passes it into `hluk run` (see `agents/common/hyperlight_dispatch.py`).

To re-apply the patch on an older clone: `./scripts/patch-embabel-gemini.sh agents/<id>/embabel-project`.

## Manifest shell command

```yaml
embabel:
  template: kotlin
  shell_command: demo   # Spring Shell command (template default)
```

The bridge sets `EMBABEL_SHELL_COMMAND` when dispatching.

## Local dev on the Mac (optional)

Without a micro-VM, for interactive Spring Shell:

```bash
cd agents/my-agent/embabel-project && ./scripts/shell.sh
```

Host-only helper (not used by cron):

```bash
./scripts/run-embabel-agent.sh ./agents/my-agent
```

## Hyperlight vs Mac JVM

By default nanovm runs Embabel in the **hluk Java micro-VM** (`hl_javadriver` + `application.jar`), not the bare Mac JVM.

| Variable | Default | Meaning |
|----------|---------|---------|
| `NANOVM_EMBABEL_HLUK` | `1` | Use hluk Java rootfs (`make embabel-gemini-build`) |
| `NANOVM_EMBABEL_HOST_FALLBACK` | `0` | If `1`, fall back to `run-embabel-agent.sh` on the Mac when hluk fails |

Set both in **host** `.env`. Do not use `guest_exec = /app/run.sh` in `hluk.toml` — hluk may read the host `rootfs/app/run.sh` as a Python script (`illegal character: '#'`).

**Note:** A full Spring Boot Embabel fat jar in the custom java rootfs may crash on **Apple Silicon** guests today; stock `hluk run --runtime java` works. If hluk fails, set `NANOVM_EMBABEL_HOST_FALLBACK=1` temporarily or use a Graal native agent (`docs/hluk-graal-native.md`).

## Troubleshooting

- **rootfs not built** — run `build-hluk-embabel-agent.sh`
- **OOM in guest** — raise `scratch_mb` in `hluk.toml` (Embabel/agent images are heavy)
- **Spring command fails** — confirm non-interactive shell supports your command; adjust `rootfs/app/run.sh` or add a custom `ApplicationRunner` in the jar

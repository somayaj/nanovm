# GraalVM native agents inside hluk (option 4)

Run a **native (AOT) binary** inside a **Hyperlight micro-VM**, not a full JVM. This gives hypervisor isolation with a small, fast guest — suitable for a **thin** agent (HTTP, JSON, your own logic). Full [Embabel](https://github.com/embabel/embabel-agent) Spring stacks are usually too heavy for a first native image; start with the template `AgentMain`, then grow toward Embabel APIs or sidecar calls to the host.

## Architecture

```text
cron (Alpine) → Hyperlight bridge → hluk run (per-agent hluk.toml)
                                      └─ guest_exec: /agent  (Graal native, PIE)
                                         mounts: nanovm repo :ro
```

Compared to **Embabel on the Mac JVM**: the binary runs **inside** hluk. Compared to **python-shell hluk**: no Python/SSL stack; you ship one static or mostly-static executable.

## Requirements (Mac)

- `hluk` (`make hyperlight-install`)
- **Docker** (for `hluk build` rootfs export)
- **GraalVM** or the provided `Dockerfile.build` to compile `native/agent`

## Scaffold

```bash
./scripts/init-graal-hluk-agent.sh my-native-agent
./scripts/build-hluk-graal-agent.sh my-native-agent
make deploy-agents
make vm-run AGENT=my-native-agent
```

## Agent layout

| Path | Purpose |
|------|---------|
| `manifest.yaml` | `runtime: graal-native` |
| `hluk.toml` | `dockerfile`, `guest_exec`, `scratch_mb`, net + mounts |
| `Dockerfile.hluk` | Rootfs with `/agent` binary |
| `Dockerfile.build` | Builds native image from `src/AgentMain.java` |
| `src/AgentMain.java` | Starter entrypoint (read env, print / optional HTTP) |
| `.hluk/rootfs.cpio` | Produced by `hluk build` (gitignored) |

## Env in the guest

The bridge merges `.env` and `.nanovm/agent-env/<id>.env` into `hluk run` env (keys whitelisted in `hyperlight_dispatch.py` plus `NANOVM_*`).

## Grow toward Embabel

1. Keep **planning / Spring** on the host (`runtime: embabel`) or split: native micro-VM = **tool executor**, host = Embabel planner.
2. Or port a **single headless** Embabel flow to native-image (advanced Graal + Spring AOT); expect a dedicated build pipeline.

Docs: [hluk manifest — guest_exec](https://github.com/hyperlight-dev/hyperlight-unikraft/blob/main/docs/manifest.md), [embabel-agent](https://github.com/embabel/embabel-agent).

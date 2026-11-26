# Embabel agent template (nanovm)

1. Create from repo root: `./scripts/init-embabel-agent.sh <id> [kotlin|java]`
2. Implement your agent in `embabel-project/` using [Embabel](https://github.com/embabel/embabel-agent).
3. Set `GOOGLE_API_KEY` in `.env` (init runs `patch-embabel-gemini.sh` for `embabel-agent-starter-google-genai`).
4. Set `schedule.enabled: true` in `manifest.yaml` when ready.
5. `make deploy-agents` && `make vm-run AGENT=<id>`

`embabel-project/` is cloned on init (gitignored). Build into the micro-VM:

```bash
./scripts/build-hluk-embabel-agent.sh <id>
```

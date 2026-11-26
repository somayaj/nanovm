# embabel-news (Composer headlines)

CNN + CNBC RSS → Slack, same as `agents/news/`, using **Cursor Composer** when `CURSOR_API_KEY` is set (falls back to plain RSS formatting without the key).

```bash
make deploy-agents
make vm-run AGENT=embabel-news
```

Sync Composer key from the `news` agent on the guest:

```bash
./scripts/sync-cursor-key-to-vm.sh embabel-news news
```

The `embabel-project/` and hluk Java rootfs from init are optional; this agent runs as `runtime: bash` in the python-shell hluk workspace like `news`.

---
doc_id: runpod-tui-claude
title: runpod-tui
zone: code
kind: claude
status: active
owner: m
created: '2026-03-01'
last_updated: '2026-06-17'
last_verified: '2026-06-17'
tags: [code, claude, staging, runpod-tui]
---
# runpod-tui

Textual TUI for managing RunPod GPU pods. Python 3.13 + Textual 8 + runpod SDK 1.8.1.

## Quick start

```bash
just run             # needs RUNPOD_API_KEY in env
just dev             # textual dev console
just test
just lint
```

Installed globally: `uv tool install --force ~/dev/projects/runpod-tui` → invoke `runpod-tui` from anywhere.

## API key

`RUNPOD_API_KEY` env var (also stored in `~/.runpod/config.toml` for `runpodctl`). Project `.envrc` sets it via direnv.

## Layout

`src/runpod_tui/`: `app.py` (entry, tab switch 1-4), `api.py` (sync SDK wrapper), `screens/{pods,confirm,create_pod,gpus,templates,volumes}.py`, `widgets/{pod_table,pod_detail,status_bar}.py`.

## Key patterns

- SDK calls are sync — wrapped with `asyncio.to_thread` inside `@work` decorators.
- Auto-refresh: `set_interval(10, self.refresh_pods)` in `PodsScreen`.
- Destructive actions (stop, delete) go through `ConfirmScreen(ModalScreen[bool])`.
- Tab switch creates new screen instances (no caching).

## Keybindings

`1-4` switch tabs (Pods/GPUs/Templates/Volumes). On Pods: `s` start, `x` stop (confirm), `r` restart, `d` delete (confirm), `c` create, `Shift+R` manual refresh. `q` quits.

## Gotchas

- SDK 1.8.1 `get_user()` doesn't return balance — status bar balance is blank.
- `get_templates()` / `get_network_volumes()` may not exist in some SDK versions — screens handle gracefully.
- `restart_pod` is stop-then-start with no wait; may need retry.

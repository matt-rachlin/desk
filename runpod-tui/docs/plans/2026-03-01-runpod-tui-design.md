---
doc_id: 2026-03-01-runpod-tui-design
title: RunPod TUI Design
zone: code
kind: plan
status: active
owner: m
created: '2026-03-01'
last_updated: '2026-03-01'
last_verified: '2026-07-09'
tags:
- code
- plan
- staging
- runpod-tui
- plans
depends_on:
- kind: doc
  target: 2026-03-01-runpod-tui-plan
---
# RunPod TUI Design

## Overview

A terminal UI for managing RunPod GPU pods, built with Python + Textual and the `runpod` Python SDK (v1.8.1). Pod management is the primary workflow; GPU types, templates, and network volumes are available as read-only reference panels.

## Stack

- **Language:** Python (uv + ruff)
- **TUI framework:** Textual
- **API:** `runpod` Python SDK (direct, not CLI wrapper)
- **Task runner:** just

## Architecture

```
src/runpod_tui/
├── __init__.py
├── app.py              # Textual app, keybindings, screen routing
├── api.py              # Async wrapper around runpod SDK
├── screens/
│   ├── pods.py         # Main pod list + detail view (primary screen)
│   ├── gpus.py         # GPU availability table (read-only)
│   ├── templates.py    # Template list (read-only)
│   └── volumes.py      # Network volume list (read-only)
└── widgets/
    ├── pod_table.py    # DataTable for pod list
    ├── pod_detail.py   # Detail panel for selected pod
    ├── status_bar.py   # Bottom bar: account balance, refresh timer
    └── action_bar.py   # Context-sensitive action keys
```

## Main Screen (Pods)

```
┌─ Pods ──────────────────────────────────────────────────┐
│ Name          │ GPU          │ Status   │ Uptime │ $/hr │
│ training-run  │ A100 80GB    │ RUNNING  │ 2h 14m │ 1.64 │
│ inference-api │ RTX 4090     │ EXITED   │ -      │ 0.44 │
│ dev-sandbox   │ RTX 3090     │ RUNNING  │ 45m    │ 0.44 │
├─────────────────────────────────────────────────────────┤
│ Pod: training-run  │  GPU: A100 80GB  │  ID: abc123    │
│ Image: pytorch/pytorch:latest                           │
│ Ports: 8888/http, 22/tcp                                │
│ Volume: 50 GB  │  Container Disk: 20 GB                 │
│ Cost: $1.64/hr │  Session: $3.72                        │
├─────────────────────────────────────────────────────────┤
│ [s]tart [x]stop [r]estart [d]elete [c]reate [/]ssh     │
│ [1]Pods [2]GPUs [3]Templates [4]Volumes    [q]uit       │
└─────────────────────────────────────────────────────────┘
                              Balance: $42.17 │ ↻ 10s
```

- **Top:** Sortable DataTable of all pods
- **Middle:** Detail panel for selected pod
- **Bottom:** Context-sensitive action keys + status bar with balance and refresh timer

## Pod Actions

| Key | Action | Confirmation |
|-----|--------|-------------|
| s | Start pod | No |
| x | Stop pod | Yes |
| r | Restart pod | No |
| d | Delete pod | Yes |
| c | Create pod | Modal dialog |
| / | SSH into pod | No |
| R | Manual refresh | No |

### Create Pod Dialog

Modal with fields: name, GPU type (searchable from `get_gpus()`), image, volume size, container disk size, ports, env vars.

## Context Panels (read-only)

- **[2] GPUs:** Table from `runpod.get_gpus()` — name, VRAM, price, availability
- **[3] Templates:** List from SDK — name, image, description
- **[4] Volumes:** List from SDK — name, size, datacenter

## Polling

- Auto-refresh pod list every 10 seconds via Textual `set_interval` worker
- Visual refresh indicator in status bar
- Manual refresh with `R` key
- Async, non-blocking

## API Layer (api.py)

- Thin async wrapper around `runpod` SDK
- SDK calls are sync → wrap in `asyncio.to_thread` / `run_in_executor`
- Centralized error handling for: missing API key, network errors, rate limits
- API key from `RUNPOD_API_KEY` env var

## Error Handling

| Scenario | Behavior |
|----------|----------|
| Missing API key | Startup screen prompts for key |
| Network error | Toast notification, keep last-known state |
| Action failure | Modal error dialog with details |
| Rate limit | Back off, show warning in status bar |

## SDK Functions Used

```python
runpod.api_key = os.getenv("RUNPOD_API_KEY")

# Pods
runpod.get_pods()           # list all pods
runpod.create_pod(...)      # create pod
runpod.stop_pod(pod_id)     # stop
runpod.resume_pod(pod_id)   # start/resume
runpod.terminate_pod(pod_id)# delete

# Reference data
runpod.get_gpus()           # GPU types
runpod.get_gpu(gpu_id)      # GPU details with pricing
```

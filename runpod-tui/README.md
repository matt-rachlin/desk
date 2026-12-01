# runpod-tui

A terminal interface for managing RunPod GPU pods: list them, start, stop, restart, delete and create, and browse GPU types, templates and network volumes.

Built with Textual and the RunPod Python SDK. Python 3.13 or later.

## Install and run

```bash
git clone https://github.com/matt-rachlin/desk
cd desk/runpod-tui
uv sync
export RUNPOD_API_KEY=...   # your own key; it is read from the environment and never stored by this tool
uv run runpod-tui
```

Starting, restarting and creating pods cost money on your RunPod account. Stop and delete ask for confirmation first.

## Keys

| Key | Action |
|---|---|
| `1` to `4` | Switch tab: Pods, GPUs, Templates, Volumes |
| `s` | Start the selected pod |
| `x` | Stop it (asks first) |
| `r` | Restart it |
| `d` | Delete it (asks first) |
| `c` | Create a pod |
| `Shift+R` | Refresh now |
| `q` | Quit |

The pod list refreshes every 10 seconds.

## Known limits

- The status bar's balance is blank: SDK 1.8.1's `get_user()` does not return it.
- Templates and network volumes depend on SDK calls that some versions lack; those screens show nothing if so.
- Restart is a stop followed by a start with no wait, and can need a second try.

## Development

```bash
just test
just lint
just dev     # Textual dev console
```

## Licence

MIT. See [LICENSE](LICENSE).

# claudemon

A terminal dashboard for the Claude Code sessions running on your machine. It finds each running instance, shows the project it is working in, and lists the sub-agents and shells it has started.

Built with Textual and psutil. It reads the process table only: it does not connect to Claude Code or change anything.

## Install and run

Python 3.13 or later and uv.

```bash
git clone https://github.com/matt-rachlin/desk
cd desk/claudemon
uv sync
uv run claudemon
```

## How it works

| File | What it does |
|---|---|
| `src/claudemon/scanner.py` | Scans running processes for Claude Code instances and walks each one's process tree |
| `src/claudemon/app.py` | The Textual app: a table of instances and a detail view |

Paths under your home directory are shortened to `~/`.

## Development

```bash
just dev     # run with the Textual dev console
just lint
```

## Licence

MIT. See [LICENSE](LICENSE).

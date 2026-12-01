# VOD — Visual Output Daemon for Claude Code

Design document for a general-purpose visual output channel that allows Claude
Code (running in a terminal) to display graphics in a separate Kitty terminal
window.

## Architecture

Three components, two languages, filesystem as the bridge:

```
┌─────────────────────────────────────────────────────────────┐
│  Claude Code (tmux)          │  Kitty split (user-managed)  │
│                              │                              │
│  vodctl send --mermaid ...  ─┼──► Unix socket ──► vod daemon│
│  vodctl send --file img.png  │       │                      │
│  vodctl send --dot ...       │       ▼                      │
│                              │  /run/user/$UID/vod/images/  │
│                              │       │                      │
│                              │       ▼ (inotify)            │
│                              │  vod-viewer (ratatui TUI)    │
│                              │  ┌──────────┬────────────┐   │
│                              │  │          │ sidebar    │   │
│                              │  │  image   │ ─────────  │   │
│                              │  │  display │ Auth flow  │   │
│                              │  │          │ DB schema  │   │
│                              │  │          │ API routes │   │
│                              │  └──────────┴────────────┘   │
└─────────────────────────────────────────────────────────────┘
```

- **vod daemon** (Python, asyncio) — listens on Unix socket
  `/run/user/$UID/vod.sock`, receives render requests, runs `mmdc`/`dot`/copies
  image files, writes PNGs to `/run/user/$UID/vod/images/`.
- **vodctl** (Python, same package) — stateless CLI client, sends a JSON-RPC
  request to the daemon and exits.
- **vod-viewer** (Rust, ratatui + ratatui-image) — watches the image directory
  via inotify, displays images with a sidebar for session history.

The daemon and CLI share a Python package. The viewer is a separate Rust binary.
They communicate only through the filesystem — the image directory is the
contract.

## Daemon

Asyncio Unix socket server accepting JSON-RPC 2.0 requests.

### Methods

- `render` — accepts `{type, data, label?, file?}`. Renders the input to PNG in
  the image directory. Returns `{path: "..."}`.
- `clear` — removes all images from the directory.
- `status` — returns daemon health, image count, directory path.

### Render Pipeline

| Type | Pipeline |
|------|----------|
| mermaid | write to temp `.mmd` → `mmdc -i tmp.mmd -o out.png -t <theme> -b <bg>` → move to image dir |
| dot | write to temp `.dot` → `dot -Tpng -o out.png tmp.dot` → move to image dir |
| image (file path) | copy file to image dir |
| image (base64 data) | decode and write to image dir |
| svg | `rsvg-convert` or `cairosvg` to PNG → move to image dir |

### File Naming

`<unix_ms>-<label_slug>.png` — sortable by time, human-readable label.

### Lifecycle

Runs as a systemd user service or in foreground mode for development:

```bash
vod daemon              # foreground
systemctl --user start vod   # background
```

## CLI (vodctl)

Thin Typer client. Connects to the socket, sends one JSON-RPC request, prints
the result, exits.

```
vodctl send --mermaid 'graph LR; A-->B'        # inline mermaid
vodctl send --mermaid-file diagram.mmd          # mermaid from file
vodctl send --dot 'digraph { A -> B }'          # inline dot
vodctl send --dot-file graph.dot                # dot from file
vodctl send --file image.png                    # image file (png/jpg/svg)
vodctl send --label "Auth flow"                 # optional label (combinable)
vodctl send --stdin --type mermaid              # read from stdin
vodctl clear                                    # clear all images
vodctl status                                   # daemon health check
```

## Viewer (vod-viewer)

Rust binary using ratatui + ratatui-image + crossterm.

### Layout

```
┌──────────────────────────────┬──────────────────┐
│                              │  History          │
│                              │  ────────────────│
│      Main image display      │▸ Auth flow  14:02│
│                              │  DB schema  14:01│
│      (fit to area,           │  API routes 13:58│
│       no upscale past        │  ER diagram 13:55│
│       native resolution)     │                  │
│                              │                  │
└──────────────────────────────┴──────────────────┘
```

- **Main area:** image rendered via Kitty graphics protocol. Scaled to fit,
  preserving aspect ratio, capped at native resolution (no upscaling).
- **Sidebar:** fixed-width text list. Label + timestamp per entry. Selected entry
  highlighted. Scrollable.

### Behavior

- On startup, scans image directory for existing files (sorted by timestamp),
  populates sidebar, displays most recent.
- Watches directory via `notify` crate (inotify). New PNG → add to sidebar,
  auto-select and display.
- On deletion (e.g., `vodctl clear`), removes entries. Falls back to next most
  recent or empty state.

### Keybindings

| Key | Action |
|-----|--------|
| `j` / `↓` | Next image |
| `k` / `↑` | Previous image |
| `Enter` | Display selected |
| `g` | Jump to newest |
| `G` | Jump to oldest |
| `q` | Quit |

### Startup

```bash
vod-viewer                          # default dir
vod-viewer --dir /path/to/images    # custom dir (testing)
```

## Configuration

`~/.config/vod/config.toml`:

```toml
[mermaid]
theme = "dark"
background = "#1a1b26"

[render]
max_width = 2048
```

Read by both daemon (render defaults) and viewer (image directory path).

## Project Structure

```
vod/
├── CLAUDE.md
├── justfile
├── config.example.toml
├── vod.service
├── daemon/
│   ├── pyproject.toml
│   ├── uv.lock
│   └── src/vod/
│       ├── config.py
│       ├── daemon.py
│       ├── render.py
│       └── cli.py
├── viewer/
│   ├── Cargo.toml
│   └── src/
│       ├── main.rs
│       ├── app.rs
│       ├── ui.rs
│       ├── watcher.rs
│       └── config.rs
├── docs/
│   └── plans/
└── tests/
    ├── test_render.py
    ├── test_daemon.py
    └── test_cli.py
```

### Just Commands

| Command | Action |
|---------|--------|
| `just setup` | `uv sync` in daemon/, `cargo build` in viewer/ |
| `just daemon` | Run daemon foreground |
| `just viewer` | Run viewer |
| `just cli <args>` | Run vodctl |
| `just install` | Install both to `~/.local/bin` |
| `just test` | Tests for both components |
| `just lint` | ruff + cargo clippy |
| `just fix` | ruff fix + cargo fmt |

### Dependencies

**Python (daemon/CLI):**
- `typer` + `rich` — CLI framework
- asyncio `start_unix_server` — daemon (no framework)

**Rust (viewer):**
- `ratatui` + `crossterm` — TUI
- `ratatui-image` — Kitty graphics protocol
- `notify` — inotify directory watching
- `toml` — config parsing
- `clap` — argument parsing

## Systemd

```ini
[Unit]
Description=Visual Output Daemon
After=default.target

[Service]
ExecStart=%h/.local/bin/vod-daemon
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
```

## Claude Code Skill

The skill instructs Claude to:

1. Proactively generate diagrams whenever visual content aids understanding —
   architecture overviews, data flows, state machines, ER diagrams, sequence
   diagrams, class hierarchies.
2. Use `vodctl send --mermaid '...' --label "..."` for Mermaid (preferred).
3. Use `vodctl send --dot '...' --label "..."` for Graphviz when Mermaid can't
   express the layout.
4. Use `vodctl send --file path --label "..."` for existing images.
5. Always provide `--label` for meaningful sidebar entries.
6. Check `vodctl status` on failure.
7. Keep diagrams focused — one concept per diagram.

The skill does not instruct Claude to start the daemon or viewer.

## Supported Formats (v1)

- Mermaid (via `mmdc` / `@mermaid-js/mermaid-cli`)
- Graphviz/dot (via `dot` from `graphviz` package)
- PNG, JPG image files
- SVG (rasterized via `rsvg-convert` or `cairosvg`)

## Design Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Viewer ↔ daemon comms | Filesystem (directory watcher) | Simplest; decouples languages; debuggable (images are just files) |
| Viewer technology | Rust / ratatui | `ratatui-image` crate solves Kitty graphics in TUI; fast and correct |
| Image sizing | Fit, no upscale past native | Prevents blurry diagrams; works for both rendered content and photos |
| Sidebar | Text-only (label + timestamp) | Reliable, fast; avoids fragile multi-thumbnail Kitty placements |
| Watch mode | Not built in; use external tools | Keeps vodctl stateless; composable with `entr`/`watchexec` |
| Config | TOML file for defaults | Set once, forget; CLI override flags deferred to later |
| Daemon lifecycle | Systemd + foreground | Systemd for daily use; foreground for development |
| Skill behavior | Proactive auto-trigger | Maximizes utility; viewer handles display gracefully |

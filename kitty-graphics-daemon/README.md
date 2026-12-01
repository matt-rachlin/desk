# Kitty Graphics Daemon

> Render diagrams, images, and visual output inline in the Kitty terminal — controlled via a JSON-RPC daemon, viewed via a Rust TUI.

A small system for displaying generated images and diagrams directly inside a Kitty terminal. A long-running Python daemon accepts render requests (Mermaid, Graphviz, raw image files) over a Unix socket and writes PNGs to a shared directory. A Rust TUI viewer watches that directory and paints images inline using the [Kitty graphics protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/), with pan, zoom, and a history sidebar.

Originally built so that [Claude Code](https://www.anthropic.com/claude-code) could render its Mermaid/Graphviz diagram output as actual images instead of describing them in text — but the architecture is source-agnostic. Any process that can hit a JSON-RPC socket (or shell out to the bundled `kgctl` CLI) can push images to the viewer. Use it for ML experiment outputs, generated screenshots, plot previews, or any TUI workflow that benefits from inline visuals.

A second, optional viewer (`viewer-gui/`) is a from-scratch C++/Wayland/Vulkan implementation for when you want a floating window instead of a terminal pane.

## Architecture

```
producer ──kgctl──▶ Daemon (Python asyncio) ──render──▶ PNG files
                      Unix socket / JSON-RPC 2.0         │
                                                         ▼
                                              Viewer (Rust ratatui TUI)
                                                inotify watch
                                                Kitty graphics protocol
```

- **daemon/** — Python 3.13 asyncio server. Speaks JSON-RPC 2.0 over a Unix socket. Renders Mermaid (via `mmdc`) and Graphviz (via `dot`) and passes through image files.
- **viewer/** — Rust TUI built on [ratatui](https://ratatui.rs/). Watches the image directory via inotify and renders inline via the Kitty graphics protocol.
- **viewer-gui/** — optional standalone Wayland + Vulkan GUI viewer (C++, CMake).
- **systemd integration** — ships as a user unit (`kitty-graphics-daemon.service`).
- **skill/** — Claude Code skill definition that teaches Claude to send images here.

## Installation

```bash
git clone https://github.com/matt-rachlin/desk
cd desk/kitty-graphics-daemon
just setup     # uv sync + cargo build
just install   # installs binaries to ~/.local/bin
```

This produces three binaries in `~/.local/bin`:

| Binary | Role |
|---|---|
| `kgd` | Python daemon (entry point) |
| `kgctl` | CLI client for sending render requests |
| `kgview` | Rust TUI viewer |

### Run as a user service

```bash
cp kitty-graphics-daemon.service ~/.config/systemd/user/
systemctl --user enable --now kitty-graphics-daemon
```

## Requirements

- [Kitty terminal](https://sw.kovidgoyal.net/kitty/) (required for the graphics protocol)
- Python 3.13+ with [uv](https://docs.astral.sh/uv/)
- Rust 2024 edition with cargo
- [mermaid-cli](https://github.com/mermaid-js/mermaid-cli) (`mmdc`) for Mermaid rendering
- [Graphviz](https://graphviz.org/) (`dot`) for Graphviz rendering
- `wl-copy` (Wayland clipboard, for right-click copy)

## Usage

Start the viewer in a Kitty window:

```bash
kgview
```

Push content to it from any other process:

```bash
# Mermaid diagram
kgctl send --mermaid 'graph LR; A-->B-->C' --label "data flow"

# Graphviz diagram
kgctl send --dot 'digraph { rankdir=LR; A -> B -> C }' --label "pipeline"

# Image file
kgctl send --file screenshot.png --label "screenshot"

# From stdin
echo 'graph TD; Start-->End' | kgctl send --stdin --type mermaid --label "flow"

# Status / clear
kgctl status
kgctl clear
```

## Viewer Controls

| Input | Action |
|---|---|
| `j` / `k` / arrows | Navigate history sidebar |
| Mouse wheel | Zoom in/out at cursor |
| Left-click drag | Pan image |
| Left-click sidebar | Select history item |
| Right-click image | Copy to clipboard |
| `0` | Reset zoom and pan |
| `g` / `G` | Jump to newest / oldest |
| `q` | Quit |

## Configuration

```bash
mkdir -p ~/.config/kgd
cp config.example.toml ~/.config/kgd/config.toml
```

```toml
[mermaid]
theme = "dark"
background = "#1a1b26"

[render]
max_width = 2048
```

## Use cases

- Render Claude Code Mermaid/Graphviz output inline as you converse
- Display generated images during ML experiments without leaving the terminal
- Inline plot previews for scripts running in tmux/Kitty panes
- Visual feedback for any TUI workflow that produces images

## Tech stack

- **Python 3.13** — asyncio, Typer CLI, JSON-RPC 2.0 over Unix domain sockets
- **Rust 2024** — [ratatui](https://ratatui.rs/), inotify, Kitty graphics protocol
- **C++ / Vulkan / Wayland** — optional GUI viewer
- **systemd** — user service

## Key paths

| Path | Purpose |
|---|---|
| `/run/user/$UID/kgd.sock` | Daemon Unix socket |
| `/run/user/$UID/kgd/images/` | Shared image directory |
| `~/.config/kgd/config.toml` | Configuration |

## Development

```bash
just test          # all tests (pytest + cargo test)
just test-daemon
just test-viewer
just lint          # ruff + cargo clippy
just fix           # auto-fix + format
```

## License

MIT — see [LICENSE](LICENSE).

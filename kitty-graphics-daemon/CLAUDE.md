# kgd

Visual Output Daemon for Claude Code — displays diagrams and images in a Kitty terminal.

## Architecture

- `daemon/` — Python asyncio daemon + kgctl CLI (uv, typer)
- `viewer/` — Rust ratatui TUI image viewer (cargo)
- `viewer-gui/` — C++ Wayland+Vulkan GUI image viewer (cmake)
- Communication: daemon renders PNGs to `/run/user/$UID/kgd/images/`, viewers watch via inotify

## Key Paths

- Socket: `/run/user/$UID/kgd.sock`
- Images: `/run/user/$UID/kgd/images/`
- Saved images: `~/outputs/claude/images/`
- Config: `~/.config/kgd/config.toml`

## Binaries

- `kgd` — daemon (Python, entry point: `kitty_graphics_daemon.daemon:main`)
- `kgctl` — CLI client (Python, entry point: `kitty_graphics_daemon.cli:app`)
- `kgview` — TUI viewer (Rust)
- `kgview-gui` — GUI viewer (C++, Wayland+Vulkan)

## Commands

```bash
just setup          # uv sync + cargo build
just daemon         # start daemon foreground
just viewer         # launch viewer TUI
just cli <args>     # run kgctl
just install        # install both to ~/.local/bin
just gui            # build + run GUI viewer
just gui-build      # build GUI viewer
just gui-install    # install GUI to ~/.local/bin
just test           # all tests (pytest + cargo test + ctest)
just test-daemon    # daemon tests only
just test-viewer    # viewer tests only
just test-gui       # GUI viewer tests only
just lint           # ruff + cargo clippy
just fix            # auto-fix + format
```

## Project Structure

```
kgd/
├── CLAUDE.md
├── justfile
├── config.example.toml
├── kgd.service          # systemd user unit
├── skill/using-kgd.md   # Claude Code skill
├── daemon/
│   ├── pyproject.toml
│   ├── uv.lock
│   ├── src/kitty_graphics_daemon/
│   │   ├── config.py            # Config dataclass + TOML loading
│   │   ├── daemon.py            # JSON-RPC 2.0 Unix socket server
│   │   ├── render.py            # Mermaid, Graphviz, image rendering
│   │   └── cli.py               # kgctl Typer CLI
│   └── tests/
│       ├── test_config.py
│       ├── test_render.py
│       ├── test_daemon.py
│       ├── test_cli.py
│       └── test_integration.py
├── viewer/
│   ├── Cargo.toml
│   └── src/
│       ├── main.rs              # Entry point, event loop
│       ├── app.rs               # App state, navigation, watch events
│       ├── ui.rs                # Two-pane layout (image + sidebar)
│       ├── types.rs             # ImageEntry parsed from filenames
│       ├── config.rs            # Config loading
│       └── watcher.rs           # inotify directory watcher
├── viewer-gui/
│   ├── CMakeLists.txt
│   ├── shaders/
│   │   ├── quad.vert              # Vertex shader (push constants, quad gen)
│   │   └── quad.frag              # Fragment shader (texture + tint)
│   ├── src/
│   │   ├── main.cpp               # Entry point, event loop, rendering
│   │   ├── app.h / app.cpp        # App state, zoom/pan, navigation
│   │   ├── wayland.h / .cpp       # Wayland client, input handling
│   │   ├── vulkan_ctx.h / .cpp    # Vulkan init, pipeline, rendering
│   │   ├── text.h / .cpp          # FreeType glyph atlas
│   │   ├── image_load.h / .cpp    # stb_image PNG/JPEG loader
│   │   ├── watcher.h / .cpp       # inotify directory watcher
│   │   └── types.h                # ImageEntry struct
│   └── tests/
│       ├── test_types.cpp
│       ├── test_text.cpp
│       └── test_app.cpp
└── docs/plans/
    ├── 2026-02-26-vod-design.md
    └── 2026-02-26-vod-implementation.md
```

## Conventions

- File naming: `<unix_ms>-<label_slug>.png`
- JSON-RPC 2.0 over Unix socket
- Daemon owns rendering; viewer is display-only
- Tests use pytest-asyncio (Python) and cargo test (Rust)

## External Dependencies

- `mmdc` (mermaid-cli) — Mermaid diagram rendering (requires Chrome/puppeteer)
- `dot` (graphviz) — Graphviz diagram rendering
- Kitty terminal — required for viewer image display via graphics protocol

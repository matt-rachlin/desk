# sticky

A yellow rectangle on your desktop. Black text. Claude can write to it, Claude
can read it, it flashes when Claude needs you, you click it, it stops.

Everything underneath exists only to make those six behaviours dependable.

```
┌────────────────────────────────────┐
│ Call Mike about the fixture issue. │
│                                    │
│ Claude: build completed. Need you  │
│ to decide whether to merge branch  │
│ feature/context-panel.             │
└────────────────────────────────────┘
```

## Build and install

Needs Rust 1.85+ and GTK 4.12+ development headers.

```sh
sudo dnf install gtk4-devel          # Fedora
# sudo apt install libgtk-4-dev      # Debian/Ubuntu

cargo build --release
install -Dm755 target/release/sticky ~/.local/bin/sticky
install -Dm644 packaging/sticky.desktop ~/.local/share/applications/sticky.desktop
```

Optional autostart at login (the application does not require systemd):

```sh
install -Dm644 packaging/sticky.service ~/.config/systemd/user/sticky.service
systemctl --user enable --now sticky.service
```

## Running

```sh
sticky            # show the note (or focus the one already running)
sticky --mcp      # MCP endpoint for the running note, over stdio
```

Only one note exists per user. Launching `sticky` again reports that it is
already running rather than opening a second, divergent note.

## Registering with Claude Code

```sh
claude mcp add sticky -- sticky --mcp
```

Or, to check it into a project, `.mcp.json`:

```json
{
  "mcpServers": {
    "sticky": {
      "command": "sticky",
      "args": ["--mcp"]
    }
  }
}
```

Use an absolute path (`~/.local/bin/sticky`) if the binary is not on the `PATH`
Claude Code sees. By default the bridge starts the window itself if it is not
already running — set `mcp.auto_start_gui = false` to require that you start it.

## The tools Claude gets

| Tool | What it does |
|---|---|
| `sticky_get` | Read the note and its state |
| `sticky_append` | Add a message, separated by one blank line |
| `sticky_append_alert` | Add a message **and** start flashing, atomically |
| `sticky_set` | Replace the whole note |
| `sticky_clear` | Empty it |
| `sticky_alert` | Flash without changing the text |
| `sticky_stop_alert` | Stop flashing programmatically |
| `sticky_status` | State without the body — the cheap poll |

The note is also readable as the MCP resource `sticky://current`.

Claude gets the note, not the machine: there is no file access, shell, process
control or environment inspection anywhere in this surface.

### Acknowledgement

`sticky_append_alert` returns a `message_id`. When you click the note, that id
is recorded as acknowledged, so Claude can ask a precise question:

```json
{"latest_message": {"id": "2d5b…", "requires_ack": true,
                    "acknowledged": true, "acknowledged_at": "…"}}
```

Acknowledgement is cumulative — one click acknowledges everything currently
visible. `sticky_stop_alert` stops the flashing but deliberately does **not**
count as you having seen it.

If several messages arrive and you never click, the note keeps flashing across
restarts: an unanswered question survives a reboot rather than being silently
cleared.

## Editing

The note is an ordinary multiline text editor. Cursor placement, selection,
`Ctrl+A/C/X/V`, `Ctrl+Z`, `Ctrl+Shift+Z`, input methods and clipboard are GTK's
own. Changes save themselves shortly after you stop typing; there is no Save
button.

Three extra shortcuts, chosen so they do not shadow normal editing:

| Key | Action |
|---|---|
| `Esc` | Acknowledge (stops flashing) |
| `Ctrl+Shift+C` | Clear the note |
| `Ctrl+Shift+F` | Toggle attention |

Clicking to acknowledge also does its ordinary job — the cursor lands where you
clicked. One caveat that is the compositor's, not the application's: when the
window is unfocused most compositors consume the first click to focus it and
never deliver it, so the click that acknowledges is the next one.

## Configuration

`$XDG_CONFIG_HOME/sticky/config.toml`, written with defaults on first run.

```toml
[window]
width = 420
height = 300
always_on_top = false

[appearance]
background = "#D4B013"
foreground = "#000000"
font_family = "system"     # or e.g. "IBM Plex Sans"
font_size = 16
padding = 18
line_spacing = 1.15

[attention]
enabled = true
flash_interval_ms = 500
acknowledge_on_primary_click = true

[storage]
autosave_delay_ms = 300

[mcp]
enabled = true
transport = "stdio"
auto_start_gui = true

[limits]
max_append_bytes = 65536
max_note_bytes = 1048576
```

Anything you leave out keeps its default. Anything you write that is invalid is
a startup error with the offending field named — the application never silently
substitutes a default for a value you actually wrote:

```
sticky: invalid configuration
attention.flash_interval_ms must be >= 100
```

Flashing swaps the two colours you configured rather than hardcoding black and
yellow, so custom themes invert correctly.

`window.always_on_top` is honoured only where the compositor allows it. Wayland
gives clients no stacking control, so under Hyprland/Sway it is a compositor
rule on the app id `dev.local.Sticky` — for example:

```
windowrulev2 = pin, class:^(dev\.local\.Sticky)$
```

## State on disk

`$XDG_STATE_HOME/sticky/`:

- `note.txt` — exactly the visible text, plain UTF-8
- `state.toml` — attention, timestamps, message ids

Writes go to a temporary file, are fsynced, then renamed over the destination,
so an interrupted write can never destroy the previous note. If persistence
fails the note keeps working in memory and mutation results say so
(`"persisted": false`, `"warning": "state_write_failed"`).

Note contents are never logged.

## Architecture

One executable, three roles:

```
        HUMAN                          Claude Code
          │                                 │
          │ keyboard/mouse                  │ stdio MCP
          ▼                                 ▼
  ┌───────────────┐                 ┌───────────────┐
  │ Wayland window│                 │ sticky --mcp  │
  └───────┬───────┘                 └───────┬───────┘
          │                                 │ unix socket
          ▼                                 │
  ┌────────────────────────────────────────▼┐
  │ authoritative state (GTK main thread)   │
  └────────┬────────────────────────────────┘
           ▼
     note.txt + state.toml
```

The window owns the state. IPC threads never touch the note; they hand requests
to the main thread and wait. That is what makes an append atomic against
whatever you are typing at the time — Claude's message is inserted at the
buffer's *current* end, not against a stale copy, so nothing you typed is lost
and nothing is overwritten.

The MCP bridge is a separate, stateless process. Any number of them can run;
they all talk to the one note.

## Development

```sh
cargo test        # 98 tests
cargo fmt
```

`tests/mcp.rs` drives the real `sticky --mcp` binary over real JSON-RPC against
a real Unix socket — only the GTK widgets are stood in for.

## Licence

MIT. See `LICENSE`.

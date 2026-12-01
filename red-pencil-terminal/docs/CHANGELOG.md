# Changelog

## 1.0 — 2026-08-07

First build, to `SPEC.md` v1.0, on Fedora 44 / bash 5.3.9 / kitty 0.47.4 /
ble.sh 0.4.0-devel4 / atuin 18.12.1 / starship 1.26.0.

### Deviations from the specification

Each of these is a place where the spec asked for something the shipped tools
do not provide. They are recorded here rather than silently worked around.

**`search_mode = "daemon-fuzzy"` (§11.1) does not exist.** Atuin 18.12.1
accepts `prefix`, `fulltext`, `fuzzy`, `skim`, and rejects anything else —
taking the entire config down with it, and the shell's history with that. Set
to `fuzzy`. The daemon is configured separately and serves the search
regardless of the mode name.

**`atuin init bash --disable-ai` (§11.2) does not exist,** and neither does
Atuin AI. There is no `[ai]` table to harden (§23.4) and no `?` binding to
disable. `termctl cache rebuild` probes `atuin init bash --help` and passes
only the flags the installed binary has, so this cannot break on an upgrade in
either direction.

**`atuin search --author '$all-agent'` (§11.5) does not exist.** Agent history
separation uses a second database (`ATUIN_DB_PATH`) instead. This is a
stronger guarantee than the spec's: agent commands never enter the interactive
history at all, so no query can surface them and no ghost text can derive from
them. Recording is opt-in and this project does not edit an agent's own
configuration to enable it — see `~/.config/terminal/privacy.toml`.

**Atuin's own ble.sh suggestion source does not work on 18.12.1.** It passes
the buffer as `ATUIN_QUERY`, which this release ignores; `atuin search` takes
the query positionally. The shipped integration therefore returns nothing,
silently, forever. Replaced with a source that passes the query positionally
and implements the tier order in §9.2, which Atuin's single unfiltered query
does not.

**ble.sh binds Ctrl+J and Ctrl+Enter to accept-and-run.**
`auto_complete/accept-line` inserts the suggestion and then presses Enter —
precisely what §9.6 forbids and scenario 5 tests for. The widget is replaced
rather than the keys rebound: the keys live in the `auto_complete` keymap, so
rebinding them in the default keymap does nothing, and binding into that
keymap from blerc left it unable to produce a suggestion at all.

**`tealdeer` conflicts with `tldr`.** Both own `/usr/bin/tldr` and installing
tealdeer fails the whole dnf transaction. §5.1 asks for "tealdeer or an
equivalent tldr client"; Fedora's `tldr` is already installed and is that.

**mise activation is conditional.** §22.3 requires runtime activation to be
lazy where possible. It costs ~10 ms per shell and this machine manages no
runtimes, so it activates only when a mise config exists.

**Ghost text tiers are two, not five.** §9.2 lists workspace, directory, host,
global, completion. Each tier is an `atuin search` subprocess on the keystroke
path. The default is `workspace global`; the list is read at suggestion time
and can be extended in `local.bash`.

### Performance

Startup does not meet §27.1. Measured 345 ms p50 and 373 ms p95 against
budgets of 120 ms and 180 ms, using a real interactive shell in a PTY, timed
from the top of `.bashrc` to the last `PROMPT_COMMAND` hook, over 30 samples.

`hyperfine 'bash -ic exit'` reports about 2 ms and is meaningless: ble.sh
declines to load when `BASH_EXECUTION_STRING` is set, so that number describes
a shell nobody uses.

Attribution from `termctl bench profile`:

| stage | ms |
|---|---|
| ble.sh source | ~102 |
| ble-attach + every PROMPT_COMMAND hook | ~97 |
| bash-completion via /etc/bashrc | 51 |
| atuin init | 49 |
| fzf key bindings | 15 |
| completions (carapace + fzf handback) | 9 |
| prompt (starship) | 7 |
| bindings (ble.sh widgets) | 5 |

The prompt-hook figure grew as later phases landed: Atuin, Starship, direnv
and the long-command notification each register a hook, and every one of them
runs before the first prompt is drawn.

Two reductions were made and kept: fzf's cached init is now its 195-line
key-bindings file rather than the 939-line `fzf --bash` (whose bulk is a Tab
completion engine ble.sh does not use), and mise is conditional. Together
about 40 ms. The remainder is the mandated stack; no arrangement of ble.sh,
Atuin and bash-completion reaches 120 ms.

### Changes to pre-existing configuration on this machine

- `~/.config/atuin`, `~/.config/bat` and `~/.config/starship.toml` were
  symlinks into a `~/system/configs` tree that no longer exists. They are
  removed (and captured in the backup first). Atuin could not start at all
  while `~/.config/atuin` was a dangling link — `mkdir` returns EEXIST for a
  link it cannot follow, and the resulting error appeared on every shell.
- `copy_on_select` was `clipboard`. Changed to `no`: every mouse drag was
  overwriting the clipboard, which is the capture §26.1 forbids.
- `open_url_with` was `chrome-app`, which is not a command on this system. The
  setting had been silently broken; now `default`.
- `dynamic_title` is not a kitty option and was being ignored. Removed.
- `Ctrl+C`/`Ctrl+V` and the `F5`/`F6`/`F7` splits were kept. They collide with
  nothing in the leader design.
- One `source =` line was appended to `~/.config/hypr/keybinds.conf`, pointing
  at `red-pencil.conf`. That file is in the managed set, so rollback removes
  the line.
- Existing `~/.bash_history` was imported into Atuin.

### Not verified in this build

- **The AI provider round-trip.** No inference endpoint runs on this machine.
  `shell-ai`'s risk assessment, contract normalization and HTTP client are
  tested; no model has been consulted.
- **Kitty interaction at a real screen.** The config is verified to load with
  zero warnings and a real kitty window was launched against it, but the
  leader chords, quick-access geometry per monitor, tab legibility and font
  rendering need a human.
- **A remote session.** `kssh` is installed and the ssh kitten is present; no
  host was connected to.
- **`termctl update`.** The checkout has no remote, so `git pull --ff-only`
  has not been exercised.

### Known test sensitivity

The PTY suggestion test is timing-sensitive under load. Ghost text is a 140 ms
idle timer plus atuin subprocesses plus a ble.sh redraw, read back through a
terminal model; when the machine is busy it occasionally lands outside the
capture window. The behavior is deterministic — verified by hand repeatedly —
and the acceptance path (type, press Right, observe the accepted text) is the
stronger check.

One harness finding worth keeping: **ble.sh does not produce ghost text after
a bulk write.** Sending a whole command in one `write()` is treated as pasted
input and the auto-complete timer is never scheduled, however long you wait.
The last character has to arrive as its own keystroke. This is correct
behavior — a pasted command should not sprout a suggestion — and it cost an
afternoon of chasing a suggestion engine that was working perfectly.

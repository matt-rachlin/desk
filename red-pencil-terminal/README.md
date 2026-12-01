# Red Pencil Terminal

Bash and Kitty as one command environment, built to [`SPEC.md`](SPEC.md).

Warm ink, bone, and restrained vermilion. Ghost text from your own history,
computed locally. AI only when you ask for it. Opening a shell makes no
network connection and prints nothing.

## Install

```sh
just plan        # show exactly what would change; writes nothing
just install     # verified backup, then atomic deploy
termctl doctor   # diagnose the result
exec bash -l     # pick it up in this shell
```

Undo, at any point:

```sh
just rollback              # restore the last verified generation
install/rollback.sh --list # or pick one
```

## What it is made of

| Layer | Owner |
|---|---|
| Terminal, panes, tabs, hints, paste policy | Kitty |
| Line editing, highlighting, completion menu, ghost text | ble.sh |
| History, search, ranking | Atuin (local only) |
| Prompt | Starship |
| Completion semantics | bash-completion, then Carapace for ten curated gaps |
| Fuzzy path insertion | fzf, on Ctrl+T only |
| Directory jumping | zoxide, on Alt+C |
| Install, doctor, bench, rollback | `termctl` |

No feature has two owners. Atuin owns Ctrl+R and fzf may not take it; zoxide
owns Alt+C; ble.sh owns Tab and Kitty passes it through untouched.

## Daily keys

Full generated reference, including collisions: `termctl keymap`, then
`~/.config/terminal/keymap.md` — or press `Ctrl+Shift+Space` then `q`.

```text
Right / Ctrl+F      accept the whole suggestion (never runs it)
Alt+Right / Alt+F   accept the next word
Ctrl+R              Atuin history
Up / Down           prefix history, no popup
Tab / Shift+Tab     completion menu
Ctrl+T              fuzzy path insertion
Alt+C               zoxide directory jump
Alt+S               toggle a sudo prefix
Ctrl+Space          AI composer (inserts, never runs)
Ctrl+X ?            explain the current line
Ctrl+X H / P / A    help · which package · agent history
leading space       do not record this command
```

Kitty is all one leader, `Ctrl+Shift+Space`: `hjkl` focus, `HJKL` resize,
`Enter -` `|` split, `t` tab, `[ ]` tabs, `o` last output, `/` scrollback,
`u` URLs, `f` paths, `s` sessions, `r` reload, `q` this keymap. `SUPER+T`
toggles the quick-access terminal.

## Verifying it

```sh
just check     # lint + unit + PTY + security
just accept    # the 22 acceptance scenarios from SPEC §31
termctl bench  # time to prompt, against the budget
termctl doctor # what is wrong with this installation right now
```

## What this build actually achieves

Honest status against the specification, as of the last run:

- **Acceptance: 21 of 22 scenarios pass.** Two more are marked skipped because
  they need a human at a screen (quick-access geometry per monitor, a real SSH
  session).
- **Startup is over budget.** 345 ms p50 and 373 ms p95, against 120 ms and
  180 ms. `termctl bench profile` attributes it: ble.sh source ~102 ms, attach
  plus every PROMPT_COMMAND hook ~97 ms, bash-completion via /etc/bashrc
  51 ms, atuin init 49 ms, fzf 15 ms, completions 9 ms, prompt 7 ms.
  Trimming fzf to its key-bindings file and making mise activation conditional
  removed about 40 ms; the rest is the mandated stack itself, and no
  arrangement of it reaches 120 ms.
- **The AI provider round-trip is untested.** No inference endpoint runs on
  this machine. `shell-ai`'s parsing, risk assessment and HTTP client are
  tested; no model has been consulted.
- **Several spec settings do not exist in the shipped tool versions** and were
  implemented differently. See `docs/CHANGELOG.md` — the deviations are
  recorded there with what was done instead.

## Layout

```text
SPEC.md           the specification this is built to
manifest.toml     pinned components with upstream checksums
install/          preflight, verified backup, atomic deploy, rollback
home/             files exactly as they are deployed into $HOME
tests/            static · bats · PTY · security · acceptance
docs/             changelog
```

Machine-local overrides go in `~/.config/bash/local.bash`, which is untracked,
mode 0600, and sourced last.

## Safety properties

- A verified backup is captured before anything is written; rollback restores
  files, symlinks, and permissions, and removes what was added after it.
- Shell startup opens no socket. Verified with `strace`, including with ble.sh
  attached.
- Accepting a suggestion or an AI-generated command never executes it.
- Commands typed with a leading space, and commands that look like credential
  assignments, never reach either history.
- Kitty external remote control is off and no control socket is created.
- No standard command is replaced by an incompatible clone.

## Licence

MIT. See [LICENSE](LICENSE). The files under `vendor/` keep their own licences.

# RED PENCIL TERMINAL
## Bash + Kitty Experience Specification

**Status:** Implementation-ready design specification  
**Target platform:** Fedora Linux, Wayland, Hyprland, Kitty, Bash  
**Primary user:** Matt  
**Version:** 1.0  
**Design language:** Rounded technical typography; warm ink, bone, and vermilion; editorial rather than cyberpunk

---

## 0. Executive intent

This project shall turn Bash and Kitty into a coherent, fast, beautiful command environment rather than a pile of unrelated dotfiles.

The finished terminal should feel like a precision instrument:

- It opens instantly and never blocks on network activity.
- It quietly learns from the commands the operator actually uses.
- It offers one useful ghost-text suggestion instead of flooding the screen.
- It exposes richer alternatives through deliberate completion and history interfaces.
- It makes panes, tabs, command output, paths, URLs, sessions, and remote shells easy to navigate.
- It looks distinctive without sacrificing legibility.
- It never executes an AI-generated or history-selected command merely because it was selected.
- It remains recognizably Bash, with standard command behavior and a clean fallback path.

The implementation shall be opinionated but modular. Every integration must have one clear owner, a graceful fallback, a measurable performance budget, and a documented way to disable it.

---

## 1. Normative language

The terms **MUST**, **MUST NOT**, **SHOULD**, **SHOULD NOT**, and **MAY** are normative.

- **MUST** means required for acceptance.
- **SHOULD** means expected unless testing shows a concrete reason to differ.
- **MAY** means optional or experimental.

---

## 2. Goals

### 2.1 Primary goals

The system MUST provide:

1. A highly polished interactive Bash experience without replacing Bash.
2. Adaptive, local-first ghost-text recommendations.
3. Context-aware command, option, subcommand, path, and history completion.
4. A compact, informative, transient prompt.
5. A coherent Kitty keyboard model for windows, tabs, layouts, scrollback, hints, sessions, and overlays.
6. A distinctive Red Pencil visual theme shared by Kitty, Bash highlighting, Atuin, fzf, Starship, pagers, and related tools.
7. Strong paste safety, history privacy, and explicit AI boundaries.
8. Fast startup and responsive line editing even in large repositories.
9. Reproducible installation, versioned configuration, diagnostics, benchmarks, and rollback.
10. First-class support for the user’s Claude Code and Codex-heavy workflow without allowing agent output to pollute ordinary human history suggestions.

### 2.2 Secondary goals

The system SHOULD provide:

- A quake-style quick-access Kitty terminal.
- Project-aware history and directory navigation.
- Rich previews for files and search results.
- Notifications when long-running commands finish.
- Easy SSH with proper Kitty terminfo and shell integration.
- Optional separate history for commands executed by coding agents.
- A provider-neutral, explicit command-generation interface.
- A discoverable command palette and an always-available keymap reference.

### 2.3 Non-goals

The system MUST NOT become:

- An Oh My Bash-style framework with uncontrolled plugin load order.
- A neon “hacker” theme or a rainbow prompt.
- A replacement for a full editor, file manager, or system monitor.
- A continuous cloud-AI observer of terminal activity.
- A shell that aliases standard commands into incompatible replacements.
- A local tmux-first environment when Kitty already owns local panes and sessions.
- A place where terminal output, scrollback, clipboard content, environment variables, or transcripts are silently captured for AI use.

---

## 3. Experience north star

### 3.1 Opening a terminal

A normal terminal launched with `SUPER+RETURN` opens a clean Kitty window with one Bash prompt. The prompt appears rapidly and contains only context that matters now:

```text
╭─ ~/work/ada  git:main +2  rust 1.86  py:ada
╰─❯
```

The first line is full context. After a command runs, old prompts collapse to a compact one-line record so that output remains visually dominant:

```text
╰─❯ cargo test
```

Local username and hostname are hidden. They appear only when connected over SSH, inside a container, under a different user, or as root.

### 3.2 Typing a familiar command

Typing:

```text
git st
```

shows a single muted suggestion:

```text
git status
      └───── ghost text
```

The operator can:

- Press **Right Arrow** or **Ctrl+F** at end-of-line to accept the full suggestion.
- Press **Alt+Right** or **Alt+F** to accept only the next word.
- Continue typing to replace or refine it.
- Press **Escape** to dismiss it.

Accepting a suggestion MUST NOT execute it. The completed command remains visibly on the input line until the operator presses Enter.

### 3.3 Looking for an old command

- **Ctrl+R** opens Atuin’s compact history interface.
- Search starts globally but can cycle through workspace, directory, session, host, and global contexts.
- Enter inserts the selected command onto the prompt for review; it does not immediately execute it.
- Commands run by Claude Code or Codex are hidden from ordinary interactive history by default.

### 3.4 Completing an unfamiliar command

Pressing **Tab** opens a filterable completion menu with descriptions. Typing narrows the menu. Tab and Shift+Tab move forward and backward. The completion system understands subcommands, flags, paths, services, branches, containers, packages, and other command-specific values where supported.

### 3.5 Navigating terminal structure

Kitty uses **Ctrl+Shift+Space** as a leader for terminal-level actions. After the leader:

- `h/j/k/l` changes pane focus.
- `Enter`, `-`, and `|` create splits in the current directory.
- `t` creates a tab in the current directory.
- `o` opens the last command’s output in a pager.
- `/` searches scrollback.
- `u` selects URLs.
- `f` selects visible paths.
- `c` opens the Kitty command palette.
- `s` selects a session.
- `q` opens the generated keymap reference.

The leader times out instead of leaving the terminal trapped in a partial sequence.

### 3.6 Quick-access terminal

`SUPER+T` toggles a quake-style scratch terminal at the top of the display. It is broad, shallow, slightly translucent, and separate from normal project sessions. It is suitable for one-off commands, calculations, package checks, quick SSH sessions, and clipboard transformations.

---

## 4. System architecture and ownership

Each layer owns a distinct responsibility.

| Layer | Owner | Responsibilities |
|---|---|---|
| Terminal rendering | Kitty | Fonts, colors, cursor, windows, tabs, layouts, scrollback, hints, sessions, overlays, paste policy, notifications |
| Line editor | ble.sh | Editing, syntax highlighting, completion UI, ghost text, key widgets, multiline handling |
| History database | Atuin | Structured history, context, duration, exit status, search, local ranking, optional agent attribution |
| Prompt | Starship | Compact contextual prompt and status modules |
| Native completion | bash-completion | Distribution and command-provided Bash completions |
| Supplemental completion | Carapace | Curated rich completers where they outperform or fill gaps in native completion |
| Fuzzy selection | fzf | Explicit file/path insertion and reusable fuzzy UI primitives |
| Directory ranking | zoxide | Frecency-based directory jumping |
| Environment activation | direnv + mise | Explicit project environment and runtime activation |
| AI command generation | `shell-ai` adapter | Explicit, permission-limited command generation; insertion only |
| Management | `termctl` | Install, update, cache, doctor, benchmark, theme, backup, and rollback |

No feature may be implemented in two competing layers without a documented reason. In particular:

- Atuin owns history search; fzf MUST NOT take Ctrl+R.
- zoxide owns interactive directory jumping; fzf MUST NOT take Alt+C.
- ble.sh owns Tab completion; Kitty MUST pass Tab through untouched.
- Kitty owns local panes and sessions; tmux is reserved for remote persistence.
- Kitty and the compositor MUST NOT both apply opacity to the same window.

---

## 5. Selected component stack

### 5.1 Required components

- Bash 5.2 or newer.
- Kitty with Bash shell integration and quick-access terminal support.
- ble.sh 0.4 or newer.
- Atuin with daemon-fuzzy search, Bash `atuin-bind`, and agent-author metadata support.
- Starship.
- bash-completion.
- fzf.
- zoxide.
- `less`, `man-db`, `ripgrep`, `fd`, `bat`, `eza`, `git-delta`, `jq`, `wl-clipboard`, and `tealdeer` or an equivalent `tldr` client.

### 5.2 Recommended components

- Carapace for curated rich completion.
- direnv for explicit per-project environment activation.
- mise for language and toolchain version management.
- yazi for interactive file management with a “change directory on exit” wrapper.
- trash-cli for recoverable interactive deletion.
- hyperfine for benchmarking.
- btop, dust, duf, procs, and xh as optional modern utilities.

### 5.3 Version policy

The implementation MUST pin a vetted version or commit for every component not supplied by Fedora’s managed repositories. It MUST record the installed version and checksum in a machine-readable manifest.

There MUST be no `curl | sh` execution in the installer. Upstream install scripts MAY be read as documentation, but binaries or source archives must be fetched explicitly, checksum-verified, and installed atomically.

Updates are explicit. Nothing checks for or downloads updates during shell startup.

---

## 6. Repository and file layout

The source configuration SHOULD live in the broader workstation configuration repository as a self-contained `terminal/` module.

```text
terminal/
├── README.md
├── SPEC.md
├── manifest.toml
├── justfile
├── install/
│   ├── install.sh
│   ├── migrate.sh
│   ├── rollback.sh
│   └── packages-fedora.txt
├── home/
│   ├── .bash_profile
│   ├── .bashrc
│   ├── .inputrc
│   ├── .config/
│   │   ├── bash/
│   │   │   ├── env.bash
│   │   │   ├── options.bash
│   │   │   ├── history.bash
│   │   │   ├── functions.bash
│   │   │   ├── aliases.bash
│   │   │   ├── completions.bash
│   │   │   ├── integrations.bash
│   │   │   ├── prompt.bash
│   │   │   ├── bindings.bash
│   │   │   └── local.bash.example
│   │   ├── blesh/
│   │   │   └── init.sh
│   │   ├── atuin/
│   │   │   ├── config.toml
│   │   │   └── themes/
│   │   ├── starship.toml
│   │   ├── kitty/
│   │   │   ├── kitty.conf
│   │   │   ├── fonts.conf
│   │   │   ├── colors.conf
│   │   │   ├── windows.conf
│   │   │   ├── tabs.conf
│   │   │   ├── keys.conf
│   │   │   ├── hints.conf
│   │   │   ├── quick-access-terminal.conf
│   │   │   ├── choose-files.conf
│   │   │   └── sessions/
│   │   │       ├── blank.kitty-session
│   │   │       ├── project.kitty-session
│   │   │       └── operations.kitty-session
│   │   └── terminal/
│   │       ├── palette.toml
│   │       ├── tools.toml
│   │       └── privacy.toml
│   └── .local/bin/
│       ├── termctl
│       ├── shell-ai
│       ├── shell-doctor
│       ├── shell-bench
│       ├── notify-after
│       ├── pkg-which
│       └── extract
└── tests/
    ├── bats/
    ├── fixtures/
    ├── performance/
    └── visual/
```

The deployed native paths remain standard:

- `~/.bashrc`
- `~/.bash_profile`
- `~/.inputrc`
- `~/.config/bash/`
- `~/.config/blesh/init.sh`
- `~/.config/atuin/config.toml`
- `~/.config/starship.toml`
- `~/.config/kitty/`

Machine-local overrides belong in `~/.config/bash/local.bash`, which MUST be ignored by Git and sourced last before ble.sh attaches.

---

## 7. Bash startup contract

### 7.1 Interactive guard

`.bashrc` MUST immediately return for non-interactive shells:

```bash
case $- in
  *i*) ;;
  *) return ;;
esac
```

Interactive conveniences MUST NOT leak into scripts run with `bash -c`.

### 7.2 Required load order

The order is normative:

1. Interactive guard.
2. Source ble.sh with delayed attachment.
3. Load environment and path configuration.
4. Load Bash and Readline options.
5. Load reusable functions.
6. Load native and supplemental completions.
7. Load fzf, zoxide, direnv, mise, and Atuin integrations.
8. Initialize Starship.
9. Apply aliases.
10. Apply custom ble.sh and Atuin keybindings.
11. Load machine-local overrides.
12. Attach ble.sh as the final operation.

The intended skeleton is:

```bash
case $- in *i*) ;; *) return ;; esac

BLE_SH="$HOME/.local/share/blesh/ble.sh"
if [[ -r $BLE_SH ]]; then
  # The exact option name must match the pinned ble.sh version.
  source "$BLE_SH" --attach=none
fi

for file in \
  env.bash \
  options.bash \
  history.bash \
  functions.bash \
  completions.bash \
  integrations.bash \
  prompt.bash \
  aliases.bash \
  bindings.bash \
  local.bash
  do
    [[ -r "$HOME/.config/bash/$file" ]] && source "$HOME/.config/bash/$file"
  done

[[ ${BLE_VERSION-} ]] && ble-attach
```

Nothing may print to stdout or stderr during successful startup.

### 7.3 Cached initialization

Shell startup SHOULD source pre-generated integration scripts rather than spawning several initialization subprocesses every time.

`termctl cache rebuild` shall generate version-keyed scripts under:

```text
~/.cache/terminal/init/
├── atuin.bash
├── fzf.bash
├── starship.bash
├── zoxide.bash
├── direnv.bash
└── carapace/
```

Each cache file MUST include a header containing:

- Generator command.
- Generator version.
- Generation timestamp.
- Content checksum.

`termctl doctor` detects stale cache files. A stale cache causes a warning in the doctor report, never an error during ordinary shell startup.

### 7.4 Fallback behavior

If ble.sh is missing or broken:

- Bash MUST still open with GNU Readline.
- `.inputrc`, native completion, Atuin history capture, Starship, and basic aliases SHOULD continue working where possible.
- Startup MUST not emit a stack trace.
- `termctl doctor` MUST identify the degraded component and provide the exact repair action.

If Atuin is unavailable, ble.sh’s built-in history autosuggestion becomes the fallback. If Starship is unavailable, a minimal static PS1 is used.

---

## 8. Bash behavior and shell options

### 8.1 Editing mode

The default editing model is Emacs-style because it maps cleanly to conventional shell shortcuts and does not impose a modal state on occasional command entry.

Vim mode MAY be offered as a documented profile, but it is not the default.

### 8.2 Required shell options

The interactive configuration SHOULD enable:

```bash
set -o emacs
set +H                    # Disable history expansion and accidental ! surprises

shopt -s histappend
shopt -s cmdhist
shopt -s lithist
shopt -s checkwinsize
shopt -s extglob
shopt -s direxpand
shopt -s autocd
shopt -s cdspell
shopt -s checkjobs
```

`globstar` MAY be enabled after performance testing in very large directory trees. It MUST be disabled if it causes line-editor latency.

The following MUST remain disabled by default because they make interactive behavior surprising or dangerous:

- `dotglob`
- `failglob`
- `nocaseglob`
- `huponexit`
- global `set -e`
- global `set -u`
- global `set -x`

### 8.3 Readline fallback configuration

`.inputrc` shall remain useful when ble.sh is unavailable:

```text
set editing-mode emacs
set enable-bracketed-paste on
set completion-ignore-case on
set completion-map-case on
set show-all-if-ambiguous on
set show-all-if-unmodified on
set colored-completion-prefix on
set colored-stats on
set visible-stats on
set mark-symlinked-directories on
set skip-completed-text on
set menu-complete-display-prefix on
```

### 8.4 Prompt command discipline

No integration may overwrite `PROMPT_COMMAND` destructively. On supported Bash versions, integrations SHOULD append to the `PROMPT_COMMAND` array. On older versions, they must preserve and chain existing content.

This applies to:

- Atuin hooks.
- Kitty shell integration.
- Bash history synchronization.
- Command-duration notifications.
- Starship.
- direnv.

---

## 9. Adaptive ghost-text recommendations

### 9.1 Core implementation

ble.sh is the line editor and display engine. Atuin is the primary history-backed suggestion source.

Atuin MUST be initialized after ble.sh is loaded so that it can register its ble.sh autosuggestion source. When Atuin is available, ble.sh’s flat built-in history source SHOULD be disabled to avoid duplicate recommendations. When Atuin is unavailable, the built-in history source is enabled as fallback.

### 9.2 Suggestion sources and priority

The visible ghost-text candidate SHALL be selected from these tiers:

1. Successful human-authored command history in the current Git workspace.
2. Successful human-authored command history in the current directory.
3. Successful human-authored history on the current host.
4. Successful human-authored global history.
5. Native command/path completion.

The implementation SHOULD favor:

- Prefix match quality.
- Current workspace and directory.
- Successful exit status.
- Recency.
- Frecency.
- Frequency with diminishing returns.

The implementation SHOULD suppress from ordinary ghost text:

- Agent-authored commands.
- Multiline history entries unless the current buffer is already multiline.
- Commands excluded by history or secret filters.
- Entries that failed with command-not-found or permission errors, unless no successful candidate exists.
- Commands beginning with whitespace and therefore marked private.

### 9.3 Timing

Default ghost-text delay: **140 ms** after the most recent keystroke.

The delay MUST be configurable in one place. It SHOULD be increased automatically or manually to 220–300 ms if diagnostics detect slow network filesystems, pathological PATH entries, or huge directory scans.

No suggestion computation may delay display of the key the user just typed.

### 9.4 Acceptance controls

Required bindings:

| Key | Action |
|---|---|
| Right Arrow at end-of-line | Accept full ghost suggestion |
| Ctrl+F at end-of-line | Accept full ghost suggestion |
| Shift+Enter | Accept full ghost suggestion without executing |
| Alt+Right | Accept next semantic word |
| Alt+F | Accept next semantic word |
| Escape | Dismiss suggestion/menu |

The implementation MUST disable any “accept and execute” binding, including a default Ctrl+Enter behavior if the installed ble.sh version provides one.

### 9.5 Visual treatment

Ghost text MUST be:

- Muted graphite `#6F6B63`.
- Unitalicized.
- Without a background block.
- Visibly subordinate to typed text but readable on the warm ink background.

Syntax highlighting of the typed portion remains active. Ghost text does not receive full rainbow syntax color because that would make a recommendation look committed.

### 9.6 Adaptive safety

History suggestions are conveniences, not trusted instructions. The system MUST preserve a visible review step.

It MUST NOT:

- Auto-run on acceptance.
- Auto-accept when the operator presses Enter on a partially typed line.
- Replace the typed prefix with a different command family.
- inject newline characters invisibly.
- Treat a cloud model as a continuous suggestion source.

---

## 10. Completion architecture

### 10.1 Completion user interface

ble.sh owns the completion menu. On first Tab:

- Complete a unique candidate immediately.
- Otherwise open a compact menu.
- Allow continued typing to narrow candidates.
- Use Tab and Shift+Tab to cycle.
- Show descriptions when supplied by the completion source.
- Group candidates where the source provides groups.
- Keep the input line visible.

The menu shall use the Red Pencil palette, with the selected row using a subtle vermilion-tinted background rather than saturated red text.

### 10.2 Native completion first

`bash-completion` and command-provided Bash completions are authoritative for commands where they are mature and semantically accurate, including Git, systemd, dnf, Podman, SSH, and common GNU tools.

The system MUST NOT replace a high-quality native completion merely because another engine has more visual decoration.

### 10.3 Curated Carapace use

Carapace is supplemental, not global by fiat.

The implementation shall maintain a machine-readable allowlist of commands for which Carapace is preferred. Candidate commands include tools whose native Bash completion is missing or demonstrably weaker.

Carapace completers SHOULD be generated and cached individually at install/update time rather than registering every completer dynamically during each shell startup.

The initial allowlist MUST be verified interactively and SHOULD include only tools actually installed. Commands with known semantic gaps remain on native completion.

Carapace bridges to Fish, Zsh, or Inshellisense MUST be disabled by default. A Bash bridge MAY be used for a specific command after testing.

### 10.4 fzf ownership

fzf provides explicit fuzzy selection, not general history or directory ownership.

Required behavior:

- **Ctrl+T** opens a file/directory picker and inserts the quoted selection at the cursor.
- Preview uses `bat` for text, a directory tree for directories, and Kitty image support where practical.
- Hidden files are included, but `.git`, `node_modules`, `target`, large dependency caches, and configured build outputs are skipped.
- Multi-select is allowed where the current command can accept multiple paths.

fzf’s default Ctrl+R and Alt+C bindings MUST be disabled before sourcing its shell integration.

The `**<Tab>` trigger SHOULD remain disabled initially because ble.sh already owns an advanced Tab interface. It MAY be enabled only after conflict and latency testing.

### 10.5 Completion performance budgets

- Common static completion: p95 under 100 ms.
- Dynamic completion requiring a local subprocess: p95 under 250 ms.
- Network-backed completion MUST NOT run automatically.
- Completion that exceeds 400 ms must display a non-blocking busy indicator or be moved behind an explicit secondary action.

---

## 11. Atuin history specification

### 11.1 Local-first policy

Atuin is local by default.

Required settings:

```toml
auto_sync = false
update_check = false
enter_accept = false
workspaces = true
search_mode = "daemon-fuzzy"
filter_mode = "global"
filter_mode_shell_up_key_binding = "workspace"
style = "compact"
inline_height = 18
inline_height_shell_up_key_binding = 10
show_preview = true
max_preview_height = 4
show_help = true
secrets_filter = true

[search]
filters = ["workspace", "directory", "session", "host", "global"]
frequency_score_multiplier = 0.8
recency_score_multiplier = 2.0
frecency_score_multiplier = 3.0

[daemon]
enabled = true
autostart = false
```

The daemon shall be managed as a systemd user service rather than spawned unpredictably by every shell.

No Atuin account or synchronization setup is part of the baseline installation.

### 11.2 History UI bindings

Atuin initialization MUST disable its Up Arrow and `?` AI bindings while retaining Ctrl+R:

```bash
eval "$(atuin init bash --disable-up-arrow --disable-ai)"
```

The generated initialization MAY be cached, but its behavior must match the pinned Atuin version.

Required behavior:

- **Ctrl+R:** Atuin search.
- **Up/Down:** ordinary prefix-based line history through ble.sh.
- Inside Atuin, **Ctrl+R:** cycle filter contexts.
- Inside Atuin, **Ctrl+S:** cycle search modes.
- Inside Atuin, **Enter:** insert selected command for editing.
- Inside Atuin, **Tab:** also insert selected command for editing.
- **Escape/Ctrl+G:** return to the original buffer.

### 11.3 Secret and privacy filters

The configuration MUST filter obvious secret-bearing assignments and flags, including patterns equivalent to:

```toml
history_filter = [
  "(?i)(password|passwd|api[_-]?key|access[_-]?token|secret)\\s*[=:]",
  "(?i)--(password|passwd|api-key|token|secret)(=|\\s)",
  "(?i)authorization:\\s*bearer\\s+",
]

cwd_filter = [
  "^/home/[^/]+/\\.ssh($|/)",
  "^/home/[^/]+/\\.password-store($|/)",
  "^/home/[^/]+/\\.local/share/keyrings($|/)",
]
```

The exact expressions must be validated against Atuin’s regex syntax. Filters should be conservative enough to catch credentials without suppressing broad classes of legitimate developer commands.

A leading space before a command remains the fast manual “do not record this” mechanism and MUST be documented in the keymap/help overlay.

### 11.4 Legacy Bash history

Atuin is authoritative, but Bash history remains as a fallback and for compatibility.

Recommended settings:

```bash
HISTFILE="$HOME/.bash_history"
HISTSIZE=100000
HISTFILESIZE=200000
HISTCONTROL=ignoreboth:erasedups
HISTIGNORE='&'
```

History append/synchronization must preserve commands from concurrent shells without overwriting `PROMPT_COMMAND`.

### 11.5 Agent-authored command history

Atuin’s Claude Code and Codex hooks MAY be installed as a local-only optional feature.

When enabled:

- Only Bash command invocations, working directory, timestamp, exit status, duration, and agent author are recorded.
- Prompt text, model responses, tool output, terminal output, and scrollback are not recorded.
- Agent-authored entries remain hidden from normal Atuin interactive search and ghost text.
- A dedicated function and keybinding expose agent command history intentionally.

Suggested command:

```bash
agent-history() {
  atuin search --author '$all-agent' -- "$@"
}
```

Suggested binding: **Ctrl+X, A**.

This feature should be enabled only after verifying the hook diffs to Claude Code and Codex settings files.

---

## 12. Prompt specification

### 12.1 Prompt engine

Starship owns prompt rendering. ble.sh owns transient replacement of old prompts.

### 12.2 Structure

The active prompt is two lines:

```text
╭─ <directory>  <git>  <runtime/context modules>  <jobs/status/duration>
╰─<character>
```

Previous prompts collapse to the final input line through ble.sh transient prompt behavior equivalent to `always:trim`.

### 12.3 Module policy

Always eligible:

- Directory.
- Git branch and concise status.
- Prompt character.

Conditional:

- Python virtual environment.
- Rust toolchain when in a Rust project.
- Node/Bun/Deno runtime when relevant.
- Container context.
- SSH identity.
- Root or changed user.
- Background jobs.
- Previous nonzero exit status.
- Command duration over 2 seconds.

Hidden by default:

- Clock.
- Battery.
- Local username and hostname.
- Package version.
- Memory/CPU/GPU telemetry.
- Every installed language runtime.
- Decorative icon chains.

### 12.4 Visual semantics

- Directory: bone, bold.
- Git branch: desaturated blue.
- Dirty/staged/conflict indicators: vermilion or ochre according to severity.
- Environment/runtime information: muted cyan or graphite.
- Successful prompt character: bright bone.
- Failed previous command: vermilion prompt character plus numeric status only when useful.
- Root: bright vermilion and an explicit `root` label.
- SSH: visible host label in ochre.

The prompt MAY use a few carefully selected Nerd Font glyphs, but every state must remain understandable without recognizing the icon.

### 12.5 Example states

Normal project:

```text
╭─ ~/work/harness  git:main +3  rust 1.86
╰─❯
```

Python environment with a failed previous command:

```text
╭─ ~/work/course  git:content !1  py:vce  exit 2
╰─❯
```

Remote root shell:

```text
╭─ root@worker-02:/srv/inference  ssh  root
╰─#
```

### 12.6 Starship outline

The implementation SHOULD use a named Starship palette and a format structurally equivalent to:

```toml
palette = "red_pencil"
add_newline = true
command_timeout = 500

format = """
[╭─](muted)$directory$git_branch$git_status$python$rust$nodejs$container$jobs$status$cmd_duration
[╰─](muted)$character"""
```

The final syntax and module spacing must be visually tested at the actual display scale.

---

## 13. Bash syntax highlighting

ble.sh shall use a restrained semantic palette.

| Syntax role | Treatment |
|---|---|
| Valid command | Bone / normal weight |
| Invalid command | Vermilion underline or foreground |
| Option/flag | Desaturated blue |
| Path | Cyan |
| Existing directory | Slightly brighter cyan |
| Variable | Ochre |
| Quoted string | Muted green |
| Command substitution | Magenta |
| Comment | Graphite |
| Error region | Vermilion underline |
| Selection/region | Vermilion-tinted background |
| Ghost text | Graphite |

The implementation MUST avoid using every ANSI color merely because it is available. Color communicates syntax and state, not decoration.

---

## 14. Bash keymap

### 14.1 Editing and suggestions

| Key | Action |
|---|---|
| Ctrl+A | Beginning of line |
| Ctrl+E | End of line |
| Ctrl+B / Ctrl+F | Backward / forward character |
| Alt+B / Alt+F | Backward / forward word |
| Ctrl+W | Delete previous word |
| Alt+Backspace | Delete previous shell word |
| Ctrl+K | Kill to end of line |
| Ctrl+U | Kill to beginning of line |
| Ctrl+Y | Yank |
| Alt+Y | Rotate kill ring |
| Alt+. | Insert final argument from previous command |
| Ctrl+X, Ctrl+E | Edit current command in `$EDITOR` |
| Right / Ctrl+F at EOL | Accept full ghost text |
| Alt+Right / Alt+F at EOL | Accept next ghost word |
| Escape | Dismiss suggestion/menu |

### 14.2 Search and navigation

| Key | Action |
|---|---|
| Ctrl+R | Atuin interactive history |
| Up / Down | Prefix history without opening a TUI |
| Ctrl+T | fzf path insertion |
| Alt+C | zoxide interactive directory jump |
| Ctrl+X, A | Agent-authored history |
| Ctrl+X, H | Contextual help for command under cursor |
| Ctrl+X, P | Package/provider lookup for command under cursor |

### 14.3 Command manipulation

| Key | Action |
|---|---|
| Alt+S | Toggle `sudo ` prefix without execution |
| Ctrl+X, Q | Quote current token safely |
| Ctrl+X, O | Open path or URL under cursor with `xdg-open` |
| Ctrl+X, C | Copy current command buffer to Wayland clipboard |
| Ctrl+Space | Explicit AI command composer |
| Ctrl+X, ? | Explain current command buffer through explicit AI context |

### 14.4 Display

| Key | Action |
|---|---|
| Ctrl+L | Move current prompt to top while preserving scrollback |
| Ctrl+G | Abort current menu/widget and restore prompt |
| Ctrl+C | Interrupt foreground process or cancel current line |

Bindings must be implemented with ble.sh-aware widgets rather than brittle Readline-only macros whenever the behavior manipulates the active buffer.

A generated keymap sheet MUST list both Bash and Kitty keys and identify collisions.

---

## 15. Kitty visual specification

### 15.1 Typography

Primary font: **Maple Mono NF**.

Rationale:

- Rounded technical character.
- Clear shell punctuation.
- Distinctive without being whimsical.
- Integrated terminal glyph coverage.
- Works with restrained prompt icons.

Fallbacks:

1. Maple Mono NF.
2. Symbols Nerd Font Mono for missing symbols, only if necessary.
3. Noto Color Emoji.
4. A verified monospace fallback supplied by Fedora.

Starting values:

```text
font_size             13.0
adjust_line_height     4%
adjust_column_width    0%
disable_ligatures      cursor
```

The installer MUST resolve the real PostScript names with Fontconfig rather than assuming filenames. Font files are never committed to or distributed from this repository.

Programming ligatures MAY remain enabled away from the cursor line. The active command line must preserve clear token boundaries.

### 15.2 Core Red Pencil palette

#### Surfaces and text

| Role | Hex |
|---|---|
| Background / warm ink | `#1E1D1A` |
| Foreground / bone | `#E7DDCC` |
| Bright bone | `#F3EBDD` |
| Muted graphite | `#6F6B63` |
| Deep graphite | `#3B3934` |
| Vermilion accent | `#DC654D` |
| Vermilion highlight | `#E06A4D` |
| Selection background | `#4A332B` |
| Selection foreground | `#F3EBDD` |

#### ANSI palette

| Slot | Normal | Bright |
|---|---|---|
| Black | `#23221F` | `#5E5A52` |
| Red | `#DC654D` | `#E06A4D` |
| Green | `#80956A` | `#9CAF7A` |
| Yellow | `#C49A56` | `#DDB36B` |
| Blue | `#6F8FA3` | `#8BA9BA` |
| Magenta | `#A77D9D` | `#B68DAA` |
| Cyan | `#6F9A94` | `#89B3AC` |
| White | `#D8CEC0` | `#F3EBDD` |

Bright black is decorative/muted and MUST NOT be used for important normal-sized text.

#### Kitty roles

```text
background              #1E1D1A
foreground              #E7DDCC
cursor                   #DC654D
cursor_text_color        #1E1D1A
selection_background     #4A332B
selection_foreground     #F3EBDD
url_color                #89B3AC
active_border_color      #DC654D
inactive_border_color    #3B3934
bell_border_color        #C49A56
```

### 15.3 Window styling

Required characteristics:

- No server-side titlebar or redundant desktop chrome under Hyprland.
- 9–10 px internal padding.
- No outer Kitty margins; Hyprland owns space between top-level windows.
- 1 pt active pane border in vermilion.
- Minimal inactive pane border in deep graphite.
- Warm charcoal background rather than pure black.
- Kitty owns terminal opacity at `0.97`; Hyprland applies no additional opacity to Kitty.
- No heavy blur. Any compositor blur must be subtle and must not impair text edges.
- No background image.
- No animated shader effects.

### 15.4 Cursor

- Block cursor in full-screen terminal applications unless they override it.
- Beam cursor at the Bash prompt through Kitty shell integration.
- Hollow cursor when the OS window is unfocused.
- No persistent blinking; either disabled or stopped after a brief idle period.
- A very subtle cursor trail MAY be enabled only after input-latency and distraction testing. It is not baseline.

### 15.5 Tabs

- Tab bar at top.
- Hidden when only one tab exists.
- Separator/editorial style, not powerline blocks.
- Active tab uses bone text, vermilion underline/accent, and warm ink background.
- Inactive tabs use muted graphite text.
- Tab title format: `<index>  <project-or-cwd>  <activity marker>`.
- Window titles derive from current working directory or foreground command through shell integration.
- Bell/activity marker is subtle and visible without flashing the whole tab.

### 15.6 Scrollback

- `scrollback_lines`: approximately 50,000; tune after memory measurement.
- Persistent disk logging is disabled.
- Pager uses `less -R` with line wrapping that can be toggled.
- Last-command output and scrollback search are first-class mapped actions.
- Huge agent outputs SHOULD be viewed through the last-command pager rather than retained with effectively infinite scrollback.

### 15.7 Paste and clipboard safety

Required Kitty behavior:

```text
copy_on_select no
paste_actions quote-urls-at-prompt,replace-dangerous-control-codes,confirm,confirm-if-large
strip_trailing_spaces smart
```

- Selecting text does not silently overwrite the clipboard.
- Ctrl+Shift+C and Ctrl+Shift+V remain explicit copy/paste.
- URLs pasted at a shell prompt are safely quoted where shell integration can identify the prompt.
- Pasted control codes are replaced or confirmed.
- Large pastes are confirmed.
- Bracketed paste remains enabled so multiline content is inserted for review instead of executing line-by-line.

### 15.8 Bell and notifications

- Audible bell disabled.
- Visual full-screen flash disabled.
- Tab activity marker permitted.
- Long-running command notifications use Kitty’s notification facility.

---

## 16. Kitty shell integration

Kitty Bash shell integration MUST be enabled. The implementation must not disable prompt marks, cursor state, or current-working-directory reporting.

Required capabilities:

- Jump to previous/next prompt in scrollback.
- Show last command output in a pager.
- Open clicked command output in a pager.
- Click in the active Bash command line to move the cursor.
- Propagate current directory to new tabs/windows.
- Update tab/window titles from cwd or foreground command.
- Use a beam cursor while editing at the shell prompt.

The integration must coexist with ble.sh’s delayed attach and must never overwrite prompt hooks destructively.

---

## 17. Kitty keyboard architecture

### 17.1 Leader

Terminal-management leader: **Ctrl+Shift+Space**.

Multi-key timeout: **1.5 seconds**.

The leader key itself is terminal-level and is not sent to applications. All ordinary Ctrl/Alt editor and shell keys remain available.

### 17.2 Core mappings

| Sequence | Action |
|---|---|
| Leader, `h` | Focus pane left |
| Leader, `j` | Focus pane down |
| Leader, `k` | Focus pane up |
| Leader, `l` | Focus pane right |
| Leader, `H/J/K/L` | Resize pane in that direction |
| Leader, `Enter` | New split using current cwd and automatic orientation |
| Leader, `-` | Horizontal split using current cwd |
| Leader, `|` | Vertical split using current cwd |
| Leader, `x` | Close pane; confirm unless at idle shell |
| Leader, `z` | Toggle current pane zoom/stack layout |
| Leader, `w` | Visually select a pane |
| Leader, `m` | Visually move/swap pane |
| Leader, `t` | New tab with current cwd |
| Leader, `[` | Previous tab |
| Leader, `]` | Next tab |
| Leader, `1`–`9` | Go to tab |
| Leader, `,` | Rename current tab |
| Leader, `d` | Detach pane to a new tab |
| Leader, `p` | Jump to previous shell prompt |
| Leader, `n` | Jump to next shell prompt |
| Leader, `o` | Show last non-empty command output |
| Leader, `/` | Search scrollback |
| Leader, `u` | URL hints |
| Leader, `f` | File/path hints |
| Leader, `y` | Select visible text and copy |
| Leader, `c` | Kitty command palette |
| Leader, `s` | Session selector |
| Leader, `r` | Reload Kitty configuration |
| Leader, `e` | Open Kitty configuration in editor |
| Leader, `q` | Open generated terminal keymap |

### 17.3 Existing shortcuts retained

- Ctrl+Shift+C: copy.
- Ctrl+Shift+V: paste.
- Ctrl+Shift+=: increase font size.
- Ctrl+Shift+-: decrease font size.
- Ctrl+Shift+Backspace: reset font size.
- Ctrl+Shift+F3: command palette fallback.
- Ctrl+Shift+F5: reload configuration fallback.
- Ctrl+Shift+U: Unicode input.

Default Kitty shortcuts that collide with the leader design SHOULD be unbound or remapped deliberately. `clear_all_shortcuts` MAY be used only if every required default is restored explicitly and tested.

### 17.4 Dangerous features

Broadcast input to multiple panes MUST NOT have a simple default keybinding. It MAY be available through the searchable command palette with an explicit warning.

External Kitty remote control remains disabled:

```text
allow_remote_control no
```

No `listen_on` socket is configured. Built-in key mappings may use Kitty’s internal action infrastructure without exposing an external control socket.

---

## 18. Kitty layouts and sessions

### 18.1 Layouts

Enable only useful layouts:

1. `splits` — default general-purpose layout.
2. `tall` — editor or primary process plus supporting shells.
3. `stack` — focus/zoom one pane.

Avoid cycling through obscure layouts.

### 18.2 Sessions

Kitty sessions are launch recipes, not rigid semantic workspaces.

Baseline sessions:

#### `blank`

One tab, one Bash shell.

#### `project`

- Tab 1: primary shell in a selected project directory.
- Tab 2: secondary shell/logs.
- Optional editor process only when explicitly passed.

#### `operations`

- One general shell.
- One optional btop pane.
- One journal/log pane.
- Nothing auto-runs with elevated privileges.

Sessions MUST accept or derive a working directory and MUST NOT assume a fixed project taxonomy.

### 18.3 Session switching

Leader, `s` opens Kitty’s session selector. Switching sessions should not require global remote control.

The system MAY provide a `kproject <path>` wrapper that starts or focuses a named project session. Such a wrapper must use documented Kitty actions and must not scrape unrelated window content.

---

## 19. Quick-access terminal

### 19.1 Invocation

Hyprland binds `SUPER+T` to:

```text
kitten quick-access-terminal
```

### 19.2 Geometry and appearance

Starting target:

- Anchor: top center.
- Width: 92% of current monitor.
- Height: 42% of current monitor.
- Outer gap: 14–18 px.
- Opacity: 0.96.
- One tab, one shell by default.
- Tab bar hidden.
- Slightly smaller font than normal terminal only if needed to preserve 22–28 useful rows.
- Title/class distinct from normal Kitty for Hyprland rules.

### 19.3 Behavioral rules

- Toggle hides rather than destroys the terminal.
- Losing focus MAY hide it, but the initial implementation should not do so until tested; accidental disappearance during password managers or browser lookup is frustrating.
- It maintains its own history session but shares the Atuin database.
- It does not auto-enter a special directory.
- It never uses an external remote-control socket.

---

## 20. Hints, links, files, and Kitty-native tools

### 20.1 Visible hints

Kitty hints SHOULD support:

- URLs.
- Paths and filenames.
- Git hashes.
- IP addresses.
- Line/column references such as `src/main.rs:42:7`.
- Generic regex captures configured for issue IDs or run IDs used in the user’s systems.

Selected URLs open with the default browser. Selected paths may be copied, inserted into the shell, or opened in `$EDITOR` according to the invoked hint mode.

### 20.2 File chooser

Kitty’s choose-files kitten MAY be enabled as a richer secondary file chooser and MAY later serve as a Wayland file-dialog portal. This is not required for the first acceptance milestone.

fzf remains the shell-native Ctrl+T path picker because it works across terminals and remote sessions.

### 20.3 Images

Provide a mnemonic function:

```bash
img() {
  kitten icat -- "$@"
}
```

The function displays local images in Kitty. It must not download remote URLs unless the operator explicitly passes one and understands that a network request will occur.

### 20.4 Git diff

Git uses `delta` as the normal pager. Kitty’s diff kitten MAY be exposed as an explicit alternative for visual side-by-side or image-aware diffs, not as an unconditional replacement.

---

## 21. Modern command toolkit

The setup shall improve discoverability without sabotaging standard command semantics.

### 21.1 Alias policy

MUST NOT globally replace:

- `cat`
- `ls`
- `rm`
- `grep`
- `find`
- `cd`
- `diff`

Instead provide memorable opt-in aliases and functions.

### 21.2 Recommended aliases

```bash
alias l='eza --group-directories-first'
alias ll='eza --long --header --git --group-directories-first'
alias la='eza --long --all --header --git --group-directories-first'
alias lt='eza --tree --level=2 --group-directories-first'
alias view='bat --paging=always'
alias b='bat'
alias g='git'
alias v='edit'
alias c='clear'
alias del='trash-put'
```

The final aliases must avoid collisions with the user’s tools and should remain few enough to remember.

### 21.3 Required functions

#### `edit [files...]`

Open files using `${VISUAL:-${EDITOR:-nvim}}`. The function must invoke the selected editor as a single executable, preserve all arguments, and return the editor's exit status. `v` is a shorthand alias for this function.

#### `mkcd <dir>`

Create a directory hierarchy and enter it.

#### `extract [--subdir] <archive>...`

Dispatch safely by archive type into the working directory. It must quote paths, refuse unknown formats rather than guess, name a missing decompressor rather than let the unpacker fail three layers down in its own vocabulary, and never overwrite an existing name.

Where the contents land is decided by the archive's shape, read from a staging directory rather than from a format-specific listing parser:

- One top-level entry: it lands in the working directory under its own name. Wrapping it would only produce `./foo/foo`.
- Several top-level entries: they land in a wrapper named after the archive. A tar bomb is indistinguishable from the good case until it is too late to matter.
- `--subdir` forces the wrapper regardless. It is what the Dolphin service menu's "Extract to subfolder" calls.

A failed or refused unpack must leave the working directory exactly as it was found, staging directory included.

#### `yy [path]`

Launch yazi and change Bash’s working directory to the directory selected on exit.

#### `tmp`

Create and enter a temporary working directory, printing its path.

#### `serve [port]`

Serve the current directory on localhost only by default. It must clearly print the URL and never bind to all interfaces unless an explicit flag is passed.

#### `path`

Print `$PATH` one entry per line with duplicate and nonexistent entries marked.

#### `ports`

Show listening sockets with process names using a non-root command where possible.

#### `cpath`

Copy the current directory to the Wayland clipboard.

#### `open <target>`

Open a path or URL through `xdg-open` without masking the system `xdg-open` command.

#### `retry [options] -- command`

Retry with bounded attempts and exponential backoff. It must never retry forever by default.

#### `notify-after [seconds] -- command`

Run a command and issue a Kitty desktop notification when it exceeds the threshold.

### 21.4 Command-not-found behavior

A missing command handler MAY:

- Compute close command names from the local PATH.
- Suggest `pkg-which <command>`.
- Query locally cached package metadata.

It MUST NOT block on a network package lookup after every typo.

`pkg-which` is explicit and may use `dnf provides` or equivalent after informing the operator that repository metadata may be consulted.

---

## 22. Project awareness

### 22.1 zoxide

- `z <query>` jumps using directory frecency.
- `zi` or Alt+C opens interactive directory selection.
- The plain `cd` command remains unchanged.
- zoxide data is local and included in workstation backup.

### 22.2 direnv

- direnv is enabled.
- `.envrc` files require explicit `direnv allow` per directory/version.
- The prompt indicates active environments only when meaningful.
- Secrets should be loaded from secure external stores rather than committed `.envrc` literals.

### 22.3 mise

- mise manages developer runtimes and selected user-space tools.
- Core shell startup must not fail if mise is unavailable.
- Shims must not create duplicate or slow PATH entries.
- Runtime activation must be measurable and lazy where possible.

### 22.4 Git workspace history

Atuin workspace mode is enabled. In a Git tree, workspace-filtered history includes commands run in any subdirectory of that repository.

This workspace context is the preferred first source for adaptive history suggestions.

---

## 23. Explicit AI command assistance

### 23.1 Principle

AI is invoked, not ambient.

The baseline ghost-text system is entirely local and history/completion based. A model is never called after ordinary keystrokes.

### 23.2 Entry points

- **Ctrl+Space:** Open command composer with a natural-language request.
- **Ctrl+X, ?:** Explain the current visible command buffer.
- An explicit `shell-ai` command provides the same behavior for portability.

Atuin AI MAY be used as one provider, or `shell-ai` may call another configured local or remote provider.

### 23.3 Default context boundary

The default request contains only:

- The natural-language instruction typed into the AI composer.
- Operating system family.
- Shell name.

The following are OFF by default:

- Current directory.
- Current command buffer.
- Previous command.
- Command output.
- History search.
- History output.
- File reading.
- File writing.
- Command execution.
- Environment variables.
- Clipboard.
- Scrollback.
- Terminal transcript.

Each extra context source must be explicitly selected for that request or enabled in a clearly named profile.

### 23.4 Atuin AI hardening

If Atuin AI is configured, use settings equivalent to:

```toml
[ai]
enabled = true
yolo = false

[ai.capabilities]
enable_history_search = false
enable_history_output = false
enable_file_tools = false
enable_command_execution = false

[ai.opening]
send_cwd = false
send_last_command = false
```

Atuin’s default `?` binding remains disabled so a literal question mark behaves normally.

Atuin pty-proxy MUST NOT be enabled in the baseline because output capture violates the terminal privacy boundary.

### 23.5 Result contract

A provider response should normalize to:

```json
{
  "command": "...",
  "explanation": "...",
  "risk": "low|medium|high",
  "assumptions": ["..."],
  "requires_network": false,
  "requires_privilege": false
}
```

The command is inserted into the Bash buffer. It is never passed to `eval` or executed automatically.

Medium- or high-risk suggestions must show a visible risk label and explanation before insertion. High-risk commands include destructive filesystem operations, privilege escalation, disk/partition operations, broad process termination, firewall changes, credential manipulation, and irreversible Git cleanup.

### 23.6 Experimental local inline AI

An experimental profile MAY provide local-model inline suggestion under all of these constraints:

- Localhost endpoint only.
- Current command buffer only.
- At least 700 ms idle delay.
- Immediate cancellation on any keystroke.
- No history, cwd, output, environment, or files.
- No network fallback.
- Disabled by default.
- Visually distinguishable from local history ghost text.

It must pass latency and privacy tests before activation.

---

## 24. Long-running command notifications

### 24.1 Behavior

A command that runs longer than the configurable threshold—default **25 seconds**—may send a desktop notification when it completes if the originating Kitty window is not focused.

Notification content:

- Short command name or sanitized first words.
- Success/failure.
- Duration.
- Working directory basename.

It MUST NOT include:

- Full command lines containing possible secrets.
- Output.
- Environment variables.
- Paths marked private.

### 24.2 Implementation

Use Kitty’s notification mechanism when inside Kitty and a generic desktop notification fallback elsewhere.

Notification logic must chain safely into existing preexec/precmd hooks and must not use pty output capture.

### 24.3 Manual wrapper

`notify-after` lets the operator wrap a specific command and set a custom threshold.

---

## 25. SSH and remote systems

### 25.1 Kitty SSH

Provide a `kssh` wrapper using Kitty’s SSH kitten.

Desired features:

- Correct terminfo on remote hosts.
- Remote shell integration when appropriate.
- Connection reuse.
- Optional per-host environment or color identity.
- No automatic copying of sensitive local configuration.

### 25.2 Remote visual identity

Remote shells SHOULD be visibly distinct without becoming garish:

- Prompt shows host.
- A thin ochre or blue contextual indicator appears.
- Production or privileged hosts may use vermilion warning state.

### 25.3 tmux policy

- Do not run tmux locally by default.
- Use Kitty panes, tabs, layouts, and sessions locally.
- Use tmux on a remote host only when process persistence across disconnects is needed.
- Document that terminal-specific features may be reduced inside tmux.

---

## 26. Privacy and security requirements

### 26.1 No ambient capture

The baseline MUST NOT capture or index:

- Terminal output.
- Scrollback.
- Clipboard contents.
- Prompt text sent to AI agents.
- Environment snapshots.
- Full shell transcripts.
- Commands typed with leading whitespace.

Atuin records command metadata and command text under its explicit history policy. Agent hooks are separately opt-in.

### 26.2 No startup network

Opening an interactive shell MUST cause no outbound network connection.

This includes:

- Update checks.
- Sync checks.
- Package lookup.
- AI requests.
- Theme downloads.
- Completion metadata downloads.

The acceptance test uses syscall/network tracing to verify this.

### 26.3 Remote control

Kitty external remote control is disabled. No public or private listening socket is created.

### 26.4 File permissions

- Configuration files: mode 0644 unless sensitive.
- Private local configuration and AI provider tokens: mode 0600.
- Executables: mode 0755.
- Atuin database and key material: user-only access.

Tokens are never stored in Git, Starship config, history, or shell aliases.

### 26.5 Safe deletion

`rm` remains standard and unaliased. `del` uses the desktop trash for recoverable interactive deletion.

No global `rm -i` alias is used because it changes script and muscle-memory semantics inconsistently.

### 26.6 Paste safety

Pasted multiline commands remain in the editable buffer. No paste action may silently append Enter.

---

## 27. Performance requirements

### 27.1 Startup budgets

Measured on the target Fedora workstation after filesystem caches are warm:

- Interactive prompt p50: ≤ 120 ms.
- Interactive prompt p95: ≤ 180 ms.
- Cold interactive prompt: ≤ 350 ms.
- First typed character: visually immediate; no external process on the keystroke path.

These are targets, not excuses to remove valuable behavior prematurely. Measurements must identify the real slow component.

### 27.2 Runtime responsiveness

- Ghost suggestion display p95: ≤ 180 ms after configured delay.
- Tab completion for common commands p95: ≤ 100 ms.
- Atuin TUI open p95: ≤ 150 ms with daemon running.
- Ctrl+T picker initial display p95: ≤ 250 ms in a medium repository.
- Pane or tab creation: no visible shell-startup error or flash.

### 27.3 Performance guardrails

- No repeated PATH scans on each prompt.
- No Git status process from multiple prompt components.
- No synchronous network completion.
- No uncached `eval "$(...)"` swarm when cached initialization is available.
- Exclude giant dependency trees from fuzzy walkers.
- Time out or defer expensive filename highlighting.
- Avoid effectively infinite Kitty scrollback.

---

## 28. Diagnostics and management

### 28.1 `termctl`

Required commands:

```text
termctl install
termctl update
termctl cache rebuild
termctl reload
termctl doctor
termctl bench
termctl keymap
termctl theme ink
termctl history backup
termctl history restore
termctl rollback
```

`termctl` must be idempotent and non-destructive by default.

### 28.2 `termctl doctor`

Checks:

- Bash version and interactive mode.
- Kitty version and shell integration.
- ble.sh availability and attach state.
- Atuin daemon/service and preexec backend.
- Atuin local-only settings.
- Absence of pty-proxy.
- Starship availability.
- Required fonts and fallback resolution.
- Cached init versions/checksums.
- Completion engines and duplicate ownership.
- Keybinding collisions.
- PATH duplicates and nonexistent entries.
- Kitty external remote-control state.
- File permissions.
- Startup output.
- Startup network connections.
- History filters.
- Quick-access terminal support.

Output format:

```text
TERMINAL DOCTOR: PASS (31 checks, 0 warnings)
```

or:

```text
TERMINAL DOCTOR: WARN (29 pass, 2 warnings)
  W12 atuin cache was generated by 18.x, installed binary is 19.x
  W18 Maple Mono NF italic face is missing; regular fallback is active
```

Errors include an exact repair command when safe.

### 28.3 `termctl bench`

Benchmarks:

- Warm and cold Bash startup in a real pseudo-terminal.
- Per-module startup profile.
- Atuin UI launch.
- Common completion cases.
- Ghost-text delay/latency.
- fzf picker startup in fixture repositories.
- Kitty new-window shell readiness.

Results are written as timestamped JSON plus a concise table. A regression budget in CI flags changes greater than a configured percentage.

### 28.4 `termctl reload`

- Regenerate stale init caches when requested.
- Reload Kitty config.
- Print the command to replace the current Bash process with a fresh login shell; do not kill active shells automatically.

---

## 29. Installation and migration

### 29.1 Preflight

Before changing anything, the installer MUST:

1. Detect Fedora version, Bash, Kitty, Wayland session, and current shell.
2. Inventory existing `.bashrc`, `.bash_profile`, `.inputrc`, Kitty, Starship, Atuin, fzf, zoxide, and direnv config.
3. Create a timestamped backup archive.
4. Record checksums and permissions.
5. Validate that the backup can be read.
6. Print a concise proposed-change summary.

### 29.2 Atomic deployment

- Write files to temporary paths.
- Validate syntax.
- Rename atomically into place.
- Use symlinks only if the broader dotfile repository policy already standardizes them.
- Never partially replace `.bashrc` after a failed validation.

### 29.3 Validation before default-shell change

The new environment must be tested by launching a separate Kitty/Bash profile. Only after acceptance may `/bin/bash` be confirmed as the default login shell.

The installer must not call `chsh` silently.

### 29.4 Rollback

`termctl rollback` restores the latest verified backup or a named generation. It must restore files, symlinks, and permissions and leave Atuin history data untouched unless explicitly requested.

Every installation creates a generation manifest.

---

## 30. Test plan

### 30.1 Static tests

- `bash -n` on every Bash file.
- ShellCheck with documented, narrow suppressions.
- TOML parsing for Starship and Atuin configs.
- Kitty config debug/parse validation.
- Duplicate keybinding detection.
- Palette format and contrast checks.
- File permission checks.

### 30.2 Bats tests

Required test areas:

- Interactive guard.
- PATH deduplication.
- History variables.
- Alias policy.
- Safe quoting.
- `mkcd`, `extract`, `tmp`, `retry`, and `notify-after` behavior.
- Fallback prompt.
- Missing optional dependencies.
- Cache version mismatch.
- Secret filters.
- Agent-history separation.

### 30.3 Pseudo-terminal tests

Use a real PTY to test:

- ble.sh attach.
- Ghost-text appearance and acceptance.
- Ctrl+R Atuin insertion behavior.
- Tab menu navigation.
- Multiline bracketed paste.
- Ctrl+C/Ctrl+G recovery.
- Current-directory inheritance in Kitty launches.

### 30.4 Manual visual tests

At 100% and the actual display scale:

- Distinguish `0/O`, `1/l/I`, braces, pipes, quotes, and backticks.
- Prompt wrapping at 80, 120, and 180 columns.
- Completion menu in small and large windows.
- ANSI palette in `ls`, Git, man, bat, delta, btop, and Atuin.
- Active/inactive split distinction.
- Tab legibility.
- Selection and ghost-text contrast.
- SSH/root warning states.
- Quick-access geometry on each monitor.

### 30.5 Security tests

- Shell startup under blocked networking.
- Trace outbound `connect()` calls.
- Confirm `allow_remote_control no` and no listen socket.
- Paste control sequences and large text.
- Verify leading-space history exclusion.
- Verify secret filter fixtures.
- Verify AI cannot execute commands or read history/output/files with baseline capabilities.
- Verify agent hooks do not capture output or prompt text.

---

## 31. Acceptance scenarios

The implementation is accepted when all of these pass:

1. A new normal Kitty window reaches a usable prompt within the startup budget.
2. Shell startup emits no text and makes no network connection.
3. Typing a familiar prefix produces a muted local suggestion.
4. Right Arrow accepts the suggestion but does not run it.
5. Ctrl+Enter cannot accept-and-run a suggestion.
6. Ctrl+R opens Atuin; Enter returns a command to the editable line.
7. Atuin can cycle through workspace, directory, session, host, and global contexts.
8. Agent-authored commands do not appear in normal ghost text or normal interactive history.
9. Tab opens a described, filterable completion menu for a nontrivial command.
10. Ctrl+T inserts a safely quoted path.
11. Alt+C jumps via zoxide.
12. Pasting multiline shell text never executes it immediately.
13. Kitty leader pane, tab, output, scrollback, hint, palette, session, and reload actions work.
14. New splits and tabs inherit the current directory.
15. Last command output opens cleanly in a pager.
16. `SUPER+T` toggles the quick-access terminal on the correct monitor.
17. Long commands notify only after the threshold and do not leak full sensitive command text.
18. `kssh` provides a usable remote Kitty terminal with visible host context.
19. `termctl doctor` passes or reports actionable warnings.
20. `termctl rollback` restores the previous configuration from a test generation.
21. Bash still opens in a functional fallback mode when ble.sh, Atuin, or Starship is temporarily unavailable.
22. No standard command is globally replaced with an incompatible modern clone.

---

## 32. Implementation sequence

### Phase 1 — Foundation

- Create repository structure and manifest.
- Inventory and back up current configuration.
- Implement minimal modular `.bashrc` and fallback PS1.
- Establish benchmarks and no-network startup test.
- Add `termctl`, doctor skeleton, and rollback generations.

**Exit gate:** clean Bash starts with no regressions and rollback is proven.

### Phase 2 — Line editing and history

- Install/pin ble.sh.
- Add delayed attach.
- Configure syntax highlighting and ghost-text timing.
- Install/configure Atuin local-only with systemd user daemon.
- Integrate Atuin’s ble.sh source.
- Establish Ctrl+R, Up/Down, suggestion acceptance, secret filters, and agent separation tests.

**Exit gate:** adaptive local ghost text and safe history behavior pass PTY tests.

### Phase 3 — Completion and navigation

- Load bash-completion.
- Add curated Carapace allowlist and cache generation.
- Configure fzf Ctrl+T only.
- Configure zoxide Alt+C.
- Add help/package widgets.

**Exit gate:** rich completion works without key conflicts or latency regression.

### Phase 4 — Prompt and visual system

- Install/resolve Maple Mono NF.
- Implement Red Pencil Kitty palette.
- Implement Starship prompt and ble.sh transient prompt.
- Match fzf, Atuin, bat, delta, and completion colors.
- Run contrast and manual display tests.

**Exit gate:** prompt and terminal remain legible and distinctive across widths and common tools.

### Phase 5 — Kitty workflow

- Enable shell integration.
- Implement leader keymap.
- Configure splits, tabs, layouts, scrollback, hints, paste policy, and sessions.
- Add quick-access terminal and Hyprland binding.
- Add long-command notifications.

**Exit gate:** all Kitty acceptance scenarios pass without external remote control.

### Phase 6 — Modern utilities and remote flow

- Add modern utility aliases/functions without replacing core commands.
- Add direnv, mise, yazi wrapper, Kitty image helper, and kssh.
- Add command-not-found suggestions and package lookup.

**Exit gate:** utilities improve workflow without startup or semantic regressions.

### Phase 7 — Explicit AI and agent integration

- Implement `shell-ai` provider interface.
- Bind Ctrl+Space and command explanation.
- Harden Atuin AI or selected provider capabilities.
- Optionally install reviewed Atuin agent hooks.
- Verify no output/scrollback/clipboard/environment capture.

**Exit gate:** generated commands are always reviewable and insertion-only.

### Phase 8 — Documentation and polish

- Generate keymap reference.
- Document common workflows, repair, update, backup, and rollback.
- Capture benchmark baseline.
- Run full acceptance suite.

---

## 33. Required deliverables

The implementation handoff is complete only when it contains:

1. Every configuration file described by this specification.
2. Idempotent install, update, cache, backup, and rollback commands.
3. A package/tool manifest with versions and checksums.
4. A generated Bash + Kitty keymap reference.
5. `termctl doctor` and `termctl bench`.
6. Static, Bats, PTY, security, and performance tests.
7. A migration record and tested rollback generation.
8. README documentation covering daily use and troubleshooting.
9. A privacy document describing exactly what Atuin, optional agent hooks, and optional AI providers receive.
10. A changelog for future terminal configuration changes.

---

## 34. Design decisions summary

| Decision | Choice |
|---|---|
| Shell | Bash, retained as Bash |
| Terminal | Kitty on Wayland |
| Line editor | ble.sh |
| Local adaptive suggestions | Atuin history source through ble.sh |
| History UI | Atuin |
| Prompt | Starship + ble.sh transient prompt |
| Completion | bash-completion first; curated Carapace second |
| Fuzzy file selection | fzf on Ctrl+T |
| Directory navigation | zoxide on Alt+C |
| Kitty management key | Ctrl+Shift+Space leader |
| Font | Maple Mono NF |
| Theme | Red Pencil: warm ink, bone, restrained vermilion |
| Local panes/sessions | Kitty; no local tmux default |
| Remote persistence | tmux only when needed on remote host |
| AI | Explicit, minimal-context, insertion-only |
| Output capture | Disabled |
| Kitty remote control | Disabled externally |
| Sync/update checks | Disabled at startup |
| Standard command aliases | Never replaced incompatibly |
| Deployment | Versioned, atomic, diagnosable, reversible |

---

## Appendix A — Daily-use cheat sheet

### Bash

```text
Right / Ctrl+F at EOL   accept full ghost suggestion
Alt+Right / Alt+F       accept next ghost word
Ctrl+R                  Atuin history
Up / Down               prefix history
Tab / Shift+Tab         completion next / previous
Ctrl+T                  fuzzy path insertion
Alt+C                   zoxide directory picker
Ctrl+X Ctrl+E           edit command in editor
Alt+S                   toggle sudo prefix
Ctrl+Space              AI command composer
Ctrl+X ?                explain current command
Ctrl+X A                agent command history
Ctrl+L                  prompt to top, keep scrollback
leading space           do not record command in history
```

### Kitty

```text
Ctrl+Shift+Space        leader
leader h/j/k/l          focus pane
leader H/J/K/L          resize pane
leader Enter            new split
leader - / |            horizontal / vertical split
leader t                new tab in current cwd
leader [ / ]            previous / next tab
leader 1..9             select tab
leader x                close pane safely
leader z                zoom/stack pane
leader p / n            previous / next prompt
leader o                last command output
leader /                search scrollback
leader u                URL hints
leader f                path hints
leader c                command palette
leader s                sessions
leader r                reload config
leader q                keymap help
Ctrl+Shift+C/V          copy / paste
SUPER+T                 quick-access terminal
```

---

## Appendix B — Explicitly rejected patterns

The implementation must reject pull requests or generated configuration that introduces:

- Network calls from `.bashrc`.
- Unpinned remote scripts.
- Unconditional global Carapace bridges.
- fzf ownership of Ctrl+R or Alt+C.
- Atuin Enter-to-execute behavior.
- AI accept-and-run.
- Atuin pty-proxy in the default profile.
- Kitty `allow_remote_control yes` without a separate approved threat model.
- Clipboard capture.
- Copy-on-select.
- Infinite scrollback.
- Pure black plus oversaturated red.
- Rainbow prompt segments or powerline blocks.
- An alias replacing `rm`, `cat`, `grep`, `find`, or `ls` globally.
- Silent `chsh`.
- Destructive migration without a verified backup.
- Startup warnings that the operator is expected to ignore.

---

## Appendix C — Future extensions

Potential later work, each requiring a separate decision and test gate:

- A matching light “Bone Sheet” terminal palette.
- Kitty desktop-ui file chooser portal under Wayland.
- A project session launcher integrated with the broader workstation palette.
- Local-only semantic command recommendation trained on explicitly selected human history.
- A terminal companion application exposing safe status for model, MCP, context, runs, and tasks.
- Shared terminal theme tokens consumed by the broader Hyprland design system.

None of these are prerequisites for the core build.

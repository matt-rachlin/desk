# shellcheck shell=bash
# _ble_edit_str and _ble_edit_ind are ble.sh's live buffer and cursor; they are
# assigned by ble.sh, not here, which shellcheck cannot see.
# shellcheck disable=SC2154
# bindings.bash — key bindings (SPEC §14).
#
# Loaded second-to-last, after every integration has registered its own keys,
# so a binding here wins. ble.sh widgets are used rather than Readline macros
# wherever the behavior touches the active buffer: a macro that types
# characters into the line is invisible to the syntax highlighter and to the
# suggestion engine, and it cannot be undone as one step (SPEC §14 tail).
#
# Naming is not cosmetic. `ble-bind -f NAME` resolves the function
# `ble/widget/NAME`, so every widget below is defined under that prefix and
# bound by its short name. Getting this wrong produces "Unknown widget" on
# every shell start — output during startup, which SPEC §7.2 forbids.
#
# Ctrl+R is deliberately absent: Atuin binds it during its own init, and this
# file must not take it back (SPEC §4).

[[ ${BLE_VERSION-} ]] || return 0


# ===========================================================================
# Command manipulation (SPEC §14.3)
# ===========================================================================

# Alt+S — toggle a `sudo ` prefix without running anything.
#
# Edits only the prefix rather than rewriting the whole line, because
# .replace-range then shifts the cursor by exactly the length of the change
# and the caret stays where the operator left it.
function ble/widget/rp/toggle-sudo {
    if [[ $_ble_edit_str == 'sudo '* ]]; then
        ble/widget/.replace-range 0 5 ''
    else
        ble/widget/.replace-range 0 0 'sudo '
    fi
}
ble-bind -f 'M-s' rp/toggle-sudo # toggle sudo prefix, do not execute

# Ctrl+X Q — quote the token under the cursor.
#
# Single quotes, with the embedded-quote dance, because that is the only form
# with no escape processing at all: whatever is inside survives verbatim.
function ble/widget/rp/quote-token {
    local line=$_ble_edit_str ind=$_ble_edit_ind
    local start=$ind end=$ind
    while ((start > 0)) && [[ ${line:start-1:1} != [[:space:]] ]]; do ((start--)); done
    while ((end < ${#line})) && [[ ${line:end:1} != [[:space:]] ]]; do ((end++)); done
    ((end > start)) || return 0
    local token=${line:start:end-start}
    [[ $token == \'*\' ]] && return 0 # already quoted; do not double-quote
    ble/widget/.replace-range "$start" "$end" "'${token//\'/\'\\\'\'}'"
}
ble-bind -f 'C-x q' rp/quote-token # quote current token safely

# Ctrl+X C — copy the command buffer to the Wayland clipboard.
function ble/widget/rp/copy-buffer {
    command -v wl-copy >/dev/null 2>&1 || return 0
    printf '%s' "$_ble_edit_str" | wl-copy
}
ble-bind -f 'C-x c' rp/copy-buffer # copy command line to clipboard

# Ctrl+X O — open the path or URL under the cursor with xdg-open.
function ble/widget/rp/open-under-cursor {
    local line=$_ble_edit_str ind=$_ble_edit_ind
    local start=$ind end=$ind
    while ((start > 0)) && [[ ${line:start-1:1} != [[:space:]] ]]; do ((start--)); done
    while ((end < ${#line})) && [[ ${line:end:1} != [[:space:]] ]]; do ((end++)); done
    local target=${line:start:end-start}
    [[ -n $target ]] || return 0
    ble/widget/external-command "open ${target@Q}"
}
ble-bind -f 'C-x o' rp/open-under-cursor # open path or URL under cursor

# ===========================================================================
# Navigation (SPEC §14.2, §22.1)
# ===========================================================================

# Alt+C — interactive directory jump by frecency.
#
# zoxide owns this key; fzf's own Alt+C binding is neutralized in the cached
# init before it is ever sourced (SPEC §4). zoxide ships `zi` but binds
# nothing, so the key is wired here.
#
# external-command evaluates in the *current* shell rather than a subshell,
# which is the only reason a cd from inside a widget survives the widget.
function ble/widget/rp/zoxide-jump {
    ble/widget/external-command '__zoxide_zi'
}
if declare -F __zoxide_zi >/dev/null 2>&1; then
    ble-bind -f 'M-c' rp/zoxide-jump # zoxide interactive directory jump
fi

# ===========================================================================
# Help and provenance (SPEC §14.2)
# ===========================================================================

# The command word is the first word of the buffer, which is what both of the
# widgets below ask about.
function rp/command-word {
    local line=${_ble_edit_str#"${_ble_edit_str%%[![:space:]]*}"}
    printf '%s' "${line%%[[:space:]]*}"
}

# Ctrl+X H — contextual help for the command under the cursor.
#
# tldr first because a worked example answers the question being asked more
# often than a man page does; man is the fallback, and `help` covers builtins,
# which have no man page of their own.
function ble/widget/rp/command-help {
    local cmd
    cmd=$(rp/command-word)
    [[ -n $cmd ]] || return 0
    ble/widget/external-command "
        if command -v tldr >/dev/null 2>&1 && tldr ${cmd@Q} >/dev/null 2>&1; then
            tldr ${cmd@Q}
        elif man -w ${cmd@Q} >/dev/null 2>&1; then
            man ${cmd@Q}
        else
            help ${cmd@Q} 2>/dev/null || printf 'no help found for %s\n' ${cmd@Q}
        fi"
}
ble-bind -f 'C-x h' rp/command-help # help for command under cursor

# Ctrl+X P — which package provides the command under the cursor.
function ble/widget/rp/package-lookup {
    local cmd
    cmd=$(rp/command-word)
    [[ -n $cmd ]] || return 0
    ble/widget/external-command "pkg-which ${cmd@Q}"
}
ble-bind -f 'C-x p' rp/package-lookup # package providing this command

# ===========================================================================
# History (SPEC §11.5, §14.2)
# ===========================================================================

# Ctrl+X A — commands run by coding agents, shown deliberately.
#
# They are kept out of ordinary history and ghost text entirely; this is the
# one way to look at them. See ~/.config/terminal/privacy.toml.
function ble/widget/rp/agent-history {
    ble/widget/external-command 'agent-history'
}
ble-bind -f 'C-x a' rp/agent-history # agent-authored command history

# ===========================================================================
# Explicit AI (SPEC §23.2)
# ===========================================================================
#
# Both of these are things a human asks for. Nothing calls a model on a
# keystroke; the ghost text above is entirely local history and completion.
#
# The generated command is written to fd 3 and inserted into the buffer. It is
# never passed to eval and never executed — that separation is the whole point
# of the interface (SPEC §23.5).

# Ctrl+Space — command composer.
function ble/widget/rp/ai-compose {
    command -v shell-ai >/dev/null 2>&1 || return 0
    local request
    ble/widget/read -p 'compose ❯ ' request || return 0
    [[ -n $request ]] || return 0

    local generated
    generated=$(
        exec 3>&1
        shell-ai generate --insert -- "$request" >/dev/tty 2>&1 3>&1 |
            tail -1
    ) || return 0
    [[ -n $generated ]] || return 0
    ble/widget/.replace-range 0 "${#_ble_edit_str}" "$generated"
}
ble-bind -f 'C-space' rp/ai-compose # AI command composer, inserts only

# Ctrl+X ? — explain what is on the line right now.
function ble/widget/rp/ai-explain {
    command -v shell-ai >/dev/null 2>&1 || return 0
    [[ -n $_ble_edit_str ]] || return 0
    ble/widget/external-command "shell-ai explain -- ${_ble_edit_str@Q}"
}
ble-bind -f 'C-x ?' rp/ai-explain # explain the current command buffer

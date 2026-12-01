# shellcheck shell=bash
# env.bash — environment and PATH.
#
# Runs once per shell. Nothing here may spawn a subprocess in a loop or touch
# the network: this file sits directly on the startup budget (SPEC §27.1).

# --- XDG -------------------------------------------------------------------
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

# --- PATH ------------------------------------------------------------------
# Prepend, then deduplicate once. Duplicate entries cost a stat() per lookup
# per duplicate, which is exactly the kind of quiet tax that shows up later as
# "the shell feels slow" (SPEC §27.3).
_rp_path_prepend() {
    local dir
    for dir in "$@"; do
        [[ -d $dir ]] || continue
        PATH="$dir:$PATH"
    done
}

_rp_path_dedupe() {
    local -A seen=()
    local -a keep=()
    local dir
    local IFS=:
    for dir in $PATH; do
        [[ -n $dir ]] || continue
        [[ -n ${seen[$dir]:-} ]] && continue
        seen[$dir]=1
        keep+=("$dir")
    done
    PATH="${keep[*]}"
}

_rp_path_prepend "$HOME/bin" "$HOME/.local/bin"
_rp_path_dedupe
export PATH
unset -f _rp_path_prepend _rp_path_dedupe

# --- editor ----------------------------------------------------------------
# Resolved once, in preference order, rather than assuming any one editor is
# present. The `edit` function (functions.bash) is what everything else calls.
if [[ -z ${EDITOR:-} ]]; then
    for _rp_ed in nvim vim vi nano; do
        if command -v "$_rp_ed" >/dev/null 2>&1; then
            EDITOR=$_rp_ed
            break
        fi
    done
    unset -v _rp_ed
fi
export EDITOR
export VISUAL="${VISUAL:-$EDITOR}"

# --- pager -----------------------------------------------------------------
export PAGER="${PAGER:-less}"
# -R  keep ANSI color
# -F  don't page output that fits on one screen
# -X  don't clear the screen on exit, so output stays in scrollback
# -i  case-insensitive search until an uppercase letter is typed
# -M  richer status line
export LESS='-R -F -X -i -M --use-color'
export LESSHISTFILE="$XDG_STATE_HOME/less/history"

# bat renders man pages with syntax highlighting when available; plain
# `man` colors otherwise. Both are readable on the warm ink background.
if command -v bat >/dev/null 2>&1; then
    export MANPAGER="sh -c 'sed -u -e \"s/\\x1b\\[[0-9;]*m//g\" | bat -p -l man'"
    export MANROFFOPT='-c'
fi

# --- colors ----------------------------------------------------------------
export CLICOLOR=1

# git uses delta as its pager without this project editing ~/.gitconfig, which
# is the operator's file and outside the managed set that rollback restores
# (SPEC §20.4). --syntax-theme=ansi keeps delta on the terminal's own palette,
# the same trick ~/.config/bat/config uses.
if command -v delta >/dev/null 2>&1; then
    export GIT_PAGER='delta --syntax-theme=ansi'
fi

# --- misc ------------------------------------------------------------------
# Keep generated state out of $HOME where the tool supports it.
export GNUPGHOME="${GNUPGHOME:-$HOME/.gnupg}"
export SYSTEMD_PAGER='' # systemctl's auto-paging fights terminal scrollback

# Kitty exports TERM=xterm-kitty; anything that shells out to a host without
# that terminfo entry should degrade rather than fail.
export TERMINAL="${TERMINAL:-kitty}"

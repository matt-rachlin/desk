# shellcheck shell=bash
# aliases.bash — short names, no substitutions (SPEC §21.1, §21.2).
#
# The rule that shapes this file: no standard command is replaced by an
# incompatible modern clone. `ls` is still ls, `cat` is still cat, `rm` is
# still rm. Every modern tool gets its own short name instead.
#
# That is not conservatism for its own sake. An aliased `ls` produces output
# some script or pipeline eventually parses; an aliased `rm` teaches muscle
# memory that is wrong on every other machine; an aliased `grep` changes which
# regex dialect a pasted command means. The failure always shows up somewhere
# other than where the alias was written.

# --- listing (eza, under its own names) ------------------------------------
if command -v eza >/dev/null 2>&1; then
    alias l='eza --group-directories-first'
    alias ll='eza --long --header --git --group-directories-first'
    alias la='eza --long --all --header --git --group-directories-first'
    alias lt='eza --tree --level=2 --group-directories-first'
fi

# --- viewing (bat, under its own names) ------------------------------------
if command -v bat >/dev/null 2>&1; then
    alias b='bat'
    alias view='bat --paging=always'
fi

# --- deletion (SPEC §26.5) -------------------------------------------------
# `rm` stays exactly as it is — unaliased, no -i, no surprises. `del` is the
# recoverable one. No global `rm -i`: it changes semantics inconsistently
# between interactive shells and scripts, and it trains you to answer "y"
# without reading.
if command -v trash-put >/dev/null 2>&1; then
    alias del='trash-put'
    alias delist='trash-list'
    alias unrm='trash-restore'
fi

# --- short forms -----------------------------------------------------------
alias g='git'
alias v='edit'
alias c='clear'
alias ..='cd ..'
alias ...='cd ../..'

# `path` and `ports` are functions, not aliases — see functions.bash.

# --- safety nets on genuinely dangerous defaults ----------------------------
# These add a confirmation to commands whose mistake is unrecoverable, without
# changing their output format or their flags. `cp -i` and `mv -i` only prompt
# on overwrite, which is the case worth stopping for.
alias cp='cp -i'
alias mv='mv -i'

# --- kitty (SPEC §20.3, §20.4) ---------------------------------------------
if [[ -n ${KITTY_WINDOW_ID:-} ]] || command -v kitten >/dev/null 2>&1; then
    # Side-by-side, image-aware diff, offered explicitly rather than replacing
    # delta as git's pager.
    alias kdiff='kitten diff'
    alias kssh='kitten ssh'
fi

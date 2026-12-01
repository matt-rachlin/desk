# shellcheck shell=bash
# completions.bash — completion sources (SPEC §10).
#
# Ownership, in order of authority:
#
#   ble.sh          owns the Tab key and the menu it draws
#   bash-completion owns the semantics for commands it knows well
#   Carapace        fills gaps, from a curated allowlist, from a cache
#   fzf             owns Ctrl+T and nothing else
#
# Nothing here registers a completion dynamically per shell: Carapace
# completers are generated once by `termctl cache rebuild` and sourced.

# --- native ----------------------------------------------------------------
# On Fedora, /etc/profile.d/bash_completion.sh has already loaded
# bash-completion by the time this runs — it is sourced from /etc/bashrc at the
# top of .bashrc. Loading it again would cost ~40 ms for nothing, so this only
# covers the case where the system profile did not.
if ! declare -F _comp_load >/dev/null 2>&1 &&
    ! declare -F _completion_loader >/dev/null 2>&1; then
    for _rp_bc in /usr/share/bash-completion/bash_completion \
        /etc/bash_completion; do
        if [[ -r $_rp_bc ]]; then
            # shellcheck disable=SC1090
            source "$_rp_bc"
            break
        fi
    done
    unset -v _rp_bc
fi

# --- take Tab back from fzf ------------------------------------------------
# Fedora installs fzf's completion system-wide at /etc/bash_completion.d/fzf,
# which bash-completion sources. It claims Tab for a long list of commands via
# `complete -F _fzf_path_completion` and enables the `**` trigger.
#
# SPEC §10.4 gives fzf Ctrl+T and keeps `**<Tab>` off until it has been tested
# against ble.sh's own Tab interface, so those registrations are removed here.
# Removing the spec rather than replacing it hands each command back to
# bash-completion's dynamic loader, which is what would have handled it.
#
# This is builtin-only — no forks — and touches nothing fzf needs for Ctrl+T.
# The command is the LAST field of a `complete -p` line, not the third: the
# line is `complete -o bashdefault -o default -F _fzf_path_completion bat`,
# and splitting it positionally silently matches nothing.
if declare -F _fzf_path_completion >/dev/null 2>&1; then
    while IFS= read -r _rp_line; do
        _rp_cmd=${_rp_line##* }
        [[ -n $_rp_cmd && $_rp_cmd != complete ]] && complete -r "$_rp_cmd" 2>/dev/null
    done < <(complete -p 2>/dev/null | grep -F '_fzf_')
    unset -v _rp_line _rp_cmd
fi

# --- carapace --------------------------------------------------------------
# One cached file registering a single generic completer against the
# allowlisted commands (SPEC §10.3). Bridges to Fish, Zsh,
# and Inshellisense stay off: a bridge translates another shell's completion
# through two layers of quoting, and the failure mode is a mangled argument
# rather than a missing one.
export CARAPACE_BRIDGES=''
_rp_carapace_cache="${XDG_CACHE_HOME:-$HOME/.cache}/terminal/init/carapace.bash"
if [[ -r $_rp_carapace_cache ]]; then
    # shellcheck disable=SC1090
    source "$_rp_carapace_cache"
fi
unset -v _rp_carapace_cache

# --- this project's own tools ----------------------------------------------
_rp_complete_termctl() {
    local cur=${COMP_WORDS[COMP_CWORD]} prev=${COMP_WORDS[COMP_CWORD - 1]}
    local -a words=()
    case $COMP_CWORD in
    1) words=(install update cache reload doctor bench keymap theme history rollback) ;;
    2)
        case $prev in
        cache) words=(rebuild) ;;
        theme) words=(ink) ;;
        history) words=(backup restore) ;;
        bench) words=(profile) ;;
        rollback) words=(--list) ;;
        esac
        ;;
    esac
    mapfile -t COMPREPLY < <(compgen -W "${words[*]}" -- "$cur")
}
complete -F _rp_complete_termctl termctl

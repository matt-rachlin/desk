# shellcheck shell=bash
# prompt.bash — Starship, with a self-sufficient fallback (SPEC §12, §7.4).
#
# Starship owns prompt rendering. ble.sh owns collapsing old prompts to a
# single line so that output, not decoration, dominates the screen.

# RP_NO_PROMPT=1 forces the fallback path; see `termctl bench profile`.
if command -v starship >/dev/null 2>&1 && [[ -z ${RP_NO_PROMPT:-} ]]; then
    _rp_source_cached starship || eval "$(starship init bash)"
else
    # --- fallback -----------------------------------------------------------
    # Reached when Starship is missing or broken. Static, no subprocesses, and
    # still says the things that actually matter: where you are, whether the
    # last command failed, and whether this shell is somewhere dangerous.
    _rp_c() { printf '\[\e[38;2;%sm\]' "$1"; }
    _rp_bone=$(_rp_c '231;221;204')
    _rp_muted=$(_rp_c '111;107;99')
    _rp_verm=$(_rp_c '220;101;77')
    _rp_ochre=$(_rp_c '196;154;86')
    _rp_reset='\[\e[0m\]'

    # Identity is hidden locally and shown only when it changes the meaning of
    # what you type: over SSH, in a container, or as root (SPEC §3.1).
    _rp_context=''
    if [[ -n ${SSH_CONNECTION:-} || -n ${SSH_TTY:-} ]]; then
        _rp_context+=" ${_rp_ochre}\u@\h${_rp_reset}"
    fi
    if [[ -f /run/.containerenv || -f /.dockerenv ]]; then
        _rp_context+=" ${_rp_ochre}container${_rp_reset}"
    fi
    if [[ $EUID -eq 0 ]]; then
        _rp_context+=" ${_rp_verm}root${_rp_reset}"
    fi

    _rp_fallback_ps1() {
        local char_color=$_rp_bone status=''
        if [[ ${_RP_STATUS:-0} -ne 0 ]]; then
            char_color=$_rp_verm
            status=" ${_rp_verm}exit ${_RP_STATUS}${_rp_reset}"
        fi
        PS1="${_rp_muted}╭─ ${_rp_bone}\w${_rp_reset}${_rp_context}${status}\n"
        PS1+="${_rp_muted}╰─${char_color}"
        [[ $EUID -eq 0 ]] && PS1+='# ' || PS1+='❯ '
        PS1+="$_rp_reset"
    }
    _rp_prompt_append _rp_fallback_ps1
    unset -f _rp_c
fi

# --- transient prompt ------------------------------------------------------
# Once a command has run, its prompt collapses to the input line alone. The
# full two-line context is only useful while you are still typing into it.
if [[ ${BLE_VERSION-} ]]; then
    bleopt prompt_ps1_transient='always:trim'
fi

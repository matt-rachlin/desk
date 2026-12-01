# shellcheck shell=bash
# integrations.bash — fzf, zoxide, direnv, mise, Atuin (SPEC §7.3, §10.4, §22).
#
# Every integration here is loaded from a pre-generated cache file rather than
# `eval "$(tool init bash)"`. Five init subprocesses on every shell is roughly
# 40-80 ms of fork and interpreter time that buys nothing, because the output
# only changes when the tool is upgraded (SPEC §27.3).
#
# The cache is rebuilt by `termctl cache rebuild`. Startup never validates it:
# a stale cache is a `termctl doctor` warning, never a startup error
# (SPEC §7.3).

# RP_NO_INTEGRATIONS=1 skips every integration below. Used by
# `termctl bench profile` to attribute startup cost, and by the fallback
# tests that check the shell still works without them.
[[ -n ${RP_NO_INTEGRATIONS:-} ]] && return 0

_rp_init_cache="${XDG_CACHE_HOME:-$HOME/.cache}/terminal/init"

# _rp_source_cached <name> — source the cache file, or report failure so the
# caller can fall back to generating the init inline.
_rp_source_cached() {
    local f="$_rp_init_cache/$1.bash"
    [[ -r $f ]] || return 1
    # shellcheck disable=SC1090
    source "$f"
}

# --- fzf -------------------------------------------------------------------
# fzf owns Ctrl+T only. Its Ctrl+R and Alt+C bindings are stripped from the
# cached init at generation time, so they are never registered in the first
# place — Atuin owns history and zoxide owns directory jumping (SPEC §4).
if command -v fzf >/dev/null 2>&1; then
    # Skip .git and dependency trees: walking node_modules is the difference
    # between a picker that opens instantly and one that stutters (SPEC §10.4).
    _rp_fzf_walker='--hidden --follow --exclude .git --exclude node_modules'
    _rp_fzf_walker+=' --exclude target --exclude .venv --exclude __pycache__'
    _rp_fzf_walker+=' --exclude .cache --exclude dist --exclude build'
    _rp_fzf_walker+=' --exclude .next --exclude vendor'

    if command -v fd >/dev/null 2>&1; then
        export FZF_CTRL_T_COMMAND="fd --type f --type d --type l $_rp_fzf_walker"
        export FZF_ALT_C_COMMAND="fd --type d $_rp_fzf_walker"
    fi
    unset -v _rp_fzf_walker

    # Red Pencil, matching kitty and ble.sh (SPEC §2.1.6). The selected row
    # gets a vermilion-tinted background rather than saturated red text, the
    # same rule the completion menu follows.
    export FZF_DEFAULT_OPTS='
        --height 45% --layout=reverse --border=sharp --info=inline
        --marker="▸" --pointer="❯" --prompt="❯ "
        --color=fg:#E7DDCC,bg:-1,hl:#E06A4D
        --color=fg+:#F3EBDD,bg+:#4A332B,hl+:#E06A4D
        --color=info:#6F6B63,prompt:#DC654D,pointer:#DC654D
        --color=marker:#9CAF7A,spinner:#C49A56,header:#6F8FA3
        --color=border:#3B3934,gutter:-1
        --bind ctrl-/:toggle-preview
        --bind ctrl-a:select-all
        --bind alt-up:preview-page-up,alt-down:preview-page-down'

    # Preview: bat for text, a shallow tree for directories. --color=always
    # is required because fzf is not a tty from bat's point of view.
    export FZF_CTRL_T_OPTS='--multi
        --preview "if [ -d {} ]; then eza --tree --level=2 --color=always {} 2>/dev/null || ls -la {}; else bat --style=numbers --color=always --line-range :200 {} 2>/dev/null || cat {}; fi"
        --preview-window=right,60%,border-left'

    _rp_source_cached fzf || eval "$(fzf --bash 2>/dev/null)" || true
    _rp_trace "  fzf"
fi

# --- zoxide ----------------------------------------------------------------
# zoxide owns interactive directory jumping. `cd` itself is left alone
# (SPEC §22.1); `z` and `zi` are additions, not replacements.
if command -v zoxide >/dev/null 2>&1; then
    _rp_source_cached zoxide || eval "$(zoxide init bash)"
    _rp_trace "  zoxide"
fi

# --- direnv ----------------------------------------------------------------
# direnv only acts on directories the operator has explicitly `direnv allow`ed.
if command -v direnv >/dev/null 2>&1; then
    export DIRENV_LOG_FORMAT='' # its default chatter violates the silent-startup rule
    _rp_source_cached direnv || eval "$(direnv hook bash)"
    _rp_trace "  direnv"
fi

# --- mise ------------------------------------------------------------------
# Runtime versions. Core startup must not fail when mise is absent, and its
# shims must not add duplicate PATH entries (SPEC §22.3).
#
# Activated only when this machine actually asks for it. §22.3 requires
# runtime activation to be lazy where possible, and paying ~10 ms in every
# shell on a box that manages no runtimes is the clearest case of "possible".
# `mise use` writes one of these files, so the next shell picks it up.
if command -v mise >/dev/null 2>&1 &&
    [[ -e ${XDG_CONFIG_HOME:-$HOME/.config}/mise/config.toml ||
    -e $HOME/.tool-versions ||
    -e $HOME/.mise.toml ]]; then
    _rp_source_cached mise || eval "$(mise activate bash)"
    _rp_trace "  mise"
fi

# --- Atuin -----------------------------------------------------------------
# Loaded last of the integrations and after ble.sh is present, which is what
# lets Atuin register itself as ble.sh's autosuggestion source rather than
# fighting it (SPEC §9.1).
#
# With Atuin driving suggestions, ble.sh's own flat history source is turned
# off so one keystroke cannot produce two competing ghost texts.
# Tier order for ghost text (SPEC §9.2). Read at suggestion time, so
# ~/.config/bash/local.bash can change it.
#
# Two tiers by default, not the full five. Each tier is one `atuin search`
# subprocess on the keystroke path, and the marginal value of "this host" over
# "everywhere" is small next to the cost of a third fork. Workspace first is
# the one that earns its keep: in a repository, what you ran here last is
# almost always what you mean.
_rp_ghost_tiers=(workspace global)

if command -v atuin >/dev/null 2>&1; then
    # Atuin binds Ctrl+R itself and, because of --disable-up-arrow in the
    # cached init, leaves Up/Down to ble.sh's prefix history (SPEC §11.2).
    _rp_source_cached atuin || eval "$(atuin init bash --disable-up-arrow)"

    if [[ ${BLE_VERSION-} ]]; then
        # Atuin registers `atuin-history` at the front of ble.sh's
        # autosuggestion sources, leaving ble.sh's own flat `history` source
        # behind it. Removing that one means a keystroke cannot produce two
        # competing recommendations (SPEC §9.1). `syntax` stays: it is tier 5
        # in §9.2, the completion-derived suggestion used when history has
        # nothing to offer.
        ble/util/import/eval-after-load core-complete '
            ble/array#remove _ble_complete_auto_source history'

        # Replace Atuin's suggestion source. Two problems with the shipped one.
        #
        # First, it does not work on atuin 18.12.1. It passes the buffer as
        # ATUIN_QUERY, and this release ignores that variable — `atuin search`
        # takes the query as a positional argument. The result is a source that
        # returns nothing, forever, silently: no error, no suggestion, and no
        # sign that the feature is off. Passing the query positionally is the
        # whole fix.
        #
        # Second, it runs one unfiltered query, which ranks a command last used
        # months ago in another project above the one used in this repository
        # an hour ago — the opposite of the tier order in SPEC §9.2.
        #
        # Each tier is a subprocess, so the list is short by construction and
        # the loop stops at the first hit. Successful commands are preferred;
        # the unfiltered pass at the end is what §9.2 means by "unless no
        # successful candidate exists".
        # shellcheck disable=SC2154  # _ble_edit_str is ble.sh's live buffer
        function ble/complete/auto-complete/source:atuin-history {
            local suggestion tier
            [[ $_ble_edit_str ]] || return 1
            for tier in "${_rp_ghost_tiers[@]}"; do
                suggestion=$(atuin search --cmd-only --limit 1 \
                    --search-mode prefix --filter-mode "$tier" --exit 0 \
                    -- "$_ble_edit_str" 2>/dev/null)
                [[ $suggestion == "$_ble_edit_str"?* ]] && break
                suggestion=
            done
            if [[ ! $suggestion ]]; then
                suggestion=$(atuin search --cmd-only --limit 1 \
                    --search-mode prefix -- "$_ble_edit_str" 2>/dev/null)
                [[ $suggestion == "$_ble_edit_str"?* ]] || return 1
            fi
            # A multiline candidate would insert newlines the operator never
            # saw (SPEC §9.6); refuse unless the buffer is already multiline.
            [[ $suggestion == *$'\n'* && $_ble_edit_str != *$'\n'* ]] && return 1
            ble/complete/auto-complete/enter h 0 \
                "${suggestion:${#_ble_edit_str}}" '' "$suggestion"
        }
    fi
    _rp_trace "  atuin"
else
    # Fallback: ble.sh's built-in history autosuggestion (SPEC §7.4).
    :
fi

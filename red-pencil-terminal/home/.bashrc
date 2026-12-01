# shellcheck shell=bash
# .bashrc — Red Pencil Terminal
#
# Load order is normative (SPEC §7.2). Two rules explain most of the shape of
# this file:
#
#   ble.sh is sourced FIRST and attached LAST. Sourcing installs its machinery;
#   attaching hands it the terminal. Everything that defines keybindings,
#   completions, or prompt hooks has to happen in between, because ble.sh
#   snapshots that state when it attaches.
#
#   Nothing may print on a successful startup. A warning the operator is
#   expected to ignore is a defect (SPEC Appendix B), so diagnostics live in
#   `termctl doctor` where they can be acted on.

# --- 1. interactive guard --------------------------------------------------
# Must be first. Interactive conveniences must never leak into `bash -c`.
case $- in
*i*) ;;
*) return ;;
esac

# First measurable instant of an interactive shell. $EPOCHREALTIME is a shell
# variable, not a command, so this costs no fork and stays on the hot path
# honestly — `termctl bench` reads it to report the real time-to-prompt rather
# than timing `bash -ic exit`, which never loads ble.sh at all.
_RP_T0=$EPOCHREALTIME

# Per-stage trace, off unless RP_BENCH_TRACE is set. Defined as an empty
# function in the normal case so the call sites below cost a no-op call rather
# than a conditional each time, and so there is exactly one copy of the
# timing arithmetic.
if [[ -n ${RP_BENCH_TRACE:-} ]]; then
    _RP_TLAST=$_RP_T0
    _rp_trace() {
        local now=$EPOCHREALTIME
        printf 'RP_TRACE %-22s %5d\n' "$1" \
            "$(((${now%%.*} - ${_RP_TLAST%%.*}) * 1000 + (10#${now#*.} - 10#${_RP_TLAST#*.}) / 1000))"
        _RP_TLAST=$EPOCHREALTIME
    }
else
    _rp_trace() { :; }
fi

# Fedora's global profile. Sourced before anything else so our settings win.
if [[ -f /etc/bashrc ]]; then
    # shellcheck disable=SC1091
    . /etc/bashrc
fi
_rp_trace /etc/bashrc

# --- 2. ble.sh, without attaching ------------------------------------------
# --attach=none is the 0.4 spelling; `--noattach` is its deprecated alias.
# A missing or broken ble.sh must leave a working Readline shell behind
# (SPEC §7.4), so this is a plain guarded source with no fallback logic here.
#
# RP_NO_BLE=1 skips it. That switch exists for two jobs: `termctl bench
# profile` uses it to attribute startup cost to a component, and it is the
# fastest way to confirm that the Readline fallback path in SPEC §7.4 still
# produces a working shell.
_rp_blesh=$HOME/.local/share/blesh/ble.sh
if [[ -r $_rp_blesh && -z ${RP_NO_BLE:-} ]]; then
    # shellcheck disable=SC1090
    source "$_rp_blesh" --attach=none
fi
unset -v _rp_blesh
_rp_trace ble.sh-source

# --- prompt-command discipline ---------------------------------------------
# Defined here, before any module loads, because SPEC §8.4 makes "never
# clobber PROMPT_COMMAND" a property of the startup contract itself. Six
# separate integrations want a hook; the array form lets all of them coexist,
# and the string fallback keeps this working on a pre-5.1 Bash.
_rp_prompt_append() {
    local hook=$1 existing
    if [[ ${BASH_VERSINFO[0]} -gt 5 || (${BASH_VERSINFO[0]} -eq 5 && ${BASH_VERSINFO[1]} -ge 1) ]]; then
        # Idempotent: re-sourcing .bashrc must not stack duplicate hooks.
        for existing in "${PROMPT_COMMAND[@]}"; do
            [[ $existing == "$hook" ]] && return 0
        done
        PROMPT_COMMAND+=("$hook")
    else
        # Pre-5.1 Bash has no PROMPT_COMMAND array; the string form is the
        # only option there, and shellcheck cannot see that the two branches
        # never both apply.
        # shellcheck disable=SC2178,SC2128
        case ";${PROMPT_COMMAND:-};" in
        *";$hook;"*) return 0 ;;
        esac
        # shellcheck disable=SC2178,SC2128
        PROMPT_COMMAND="${PROMPT_COMMAND:+$PROMPT_COMMAND;}$hook"
    fi
}

# Same, but at the front. Exactly one hook needs this: whatever reads $? has
# to run before any other hook overwrites it, and /etc/bashrc may already have
# installed a hook of its own ahead of us.
_rp_prompt_prepend() {
    local hook=$1 existing
    if [[ ${BASH_VERSINFO[0]} -gt 5 || (${BASH_VERSINFO[0]} -eq 5 && ${BASH_VERSINFO[1]} -ge 1) ]]; then
        for existing in "${PROMPT_COMMAND[@]}"; do
            [[ $existing == "$hook" ]] && return 0
        done
        PROMPT_COMMAND=("$hook" "${PROMPT_COMMAND[@]}")
    else
        # shellcheck disable=SC2178,SC2128
        case ";${PROMPT_COMMAND:-};" in
        *";$hook;"*) return 0 ;;
        esac
        # shellcheck disable=SC2178,SC2128
        PROMPT_COMMAND="$hook${PROMPT_COMMAND:+;$PROMPT_COMMAND}"
    fi
}

# Element 0 of PROMPT_COMMAND: the exit status of the command the operator
# just ran, before any hook clobbers it.
_rp_capture_status() { _RP_STATUS=$?; }
_rp_prompt_prepend _rp_capture_status

# --- 3..11. configuration modules ------------------------------------------
# local.bash is machine-local, untracked, and deliberately last: it is the one
# place that may override anything above it.
for _rp_file in \
    env.bash \
    options.bash \
    history.bash \
    functions.bash \
    completions.bash \
    integrations.bash \
    prompt.bash \
    aliases.bash \
    bindings.bash \
    local.bash; do
    if [[ -r $HOME/.config/bash/$_rp_file ]]; then
        # shellcheck disable=SC1090
        source "$HOME/.config/bash/$_rp_file"
        _rp_trace "$_rp_file"
    fi
done
unset -v _rp_file

# --- benchmark probe -------------------------------------------------------
# Registered last, so it runs after every other PROMPT_COMMAND hook — Starship
# and direnv included — and therefore measures the whole path from the top of
# this file to the moment the prompt is about to be drawn. Inert unless
# RP_BENCH is set, which only `termctl bench` does.
if [[ -n ${RP_BENCH:-} ]]; then
    _rp_bench_report() {
        local now=$EPOCHREALTIME
        printf 'RP_BENCH_MS=%s\n' \
            "$(((${now%%.*} - ${_RP_T0%%.*}) * 1000 + (10#${now#*.} - 10#${_RP_T0#*.}) / 1000))"
        exit 0
    }
    _rp_prompt_append _rp_bench_report
fi

# --- 12. attach ------------------------------------------------------------
# Final operation. After this point ble.sh owns the line editor.
[[ ${BLE_VERSION-} ]] && ble-attach
_rp_trace ble-attach

# Ensure a successful startup exits 0 even when the last test above was false;
# a nonzero $? here would paint the very first prompt as a failed command.
true

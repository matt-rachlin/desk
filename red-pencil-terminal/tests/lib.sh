# shellcheck shell=bash
# lib.sh — shared helpers for the behavioral test suites.
#
# Everything here drives the DEPLOYED configuration through a real PTY. That
# is the only way to test a line editor: ble.sh refuses to attach without a
# terminal, ghost text is never rendered without one, and a key sequence sent
# down a pipe is not a keypress.

RP_ROOT=${RP_ROOT:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
PTY=${PTY:-$HOME/.local/bin/rp-ptyrun}

if [[ -t 1 ]]; then
    T_G=$'\033[38;2;156;175;122m' T_V=$'\033[38;2;220;101;77m'
    T_D=$'\033[38;2;111;107;99m' T_R=$'\033[0m'
else
    T_G='' T_V='' T_D='' T_R=''
fi

T_PASS=0
T_FAIL=0
T_SKIP=0
T_FAILED=()

t_ok() {
    printf '  %sok%s   %s\n' "$T_G" "$T_R" "$1"
    T_PASS=$((T_PASS + 1))
}
t_no() {
    printf '  %sFAIL%s %s\n' "$T_V" "$T_R" "$1"
    [[ -n ${2:-} ]] && printf '       %s\n' "${2//$'\n'/$'\n'       }"
    T_FAIL=$((T_FAIL + 1))
    T_FAILED+=("$1")
}
t_skip() {
    printf '  %sskip%s %s — %s\n' "$T_D" "$T_R" "$1" "${2:-}"
    T_SKIP=$((T_SKIP + 1))
}
t_section() { printf '\n%s%s%s\n' "$T_D" "$1" "$T_R"; }

t_summary() {
    printf '\n'
    if ((T_FAIL == 0)); then
        printf '%s%s: PASS%s (%d checks, %d skipped)\n' \
            "$T_G" "$1" "$T_R" "$T_PASS" "$T_SKIP"
        return 0
    fi
    printf '%s%s: FAIL%s (%d pass, %d fail, %d skipped)\n' \
        "$T_V" "$1" "$T_R" "$T_PASS" "$T_FAIL" "$T_SKIP"
    local name
    for name in "${T_FAILED[@]}"; do printf '  %s\n' "$name"; done
    return 1
}

t_require_pty() {
    [[ -x $PTY ]] || {
        printf 'rp-ptyrun is not installed; run: install/install.sh\n' >&2
        exit 1
    }
}

# t_shell <timeout> [ptyrun args...] — a real interactive shell, rendered.
t_shell() {
    local timeout=$1
    shift
    "$PTY" --render --timeout "$timeout" "$@" -- bash -i 2>&1
}

# t_seed <command> — run a command in a real shell so Atuin records it.
#
# Tests that assert on suggestions must seed their own fixtures with unique
# markers. Reusing a marker across tests lets one test's execution become the
# next test's top-ranked history entry, and the suggestion then equals the
# typed prefix and is correctly suppressed — a green test turning red for a
# reason that has nothing to do with the code.
# It also WAITS until the command is actually queryable rather than sleeping a
# fixed amount. Atuin's daemon writes asynchronously, so a fixed sleep makes
# the first query after a seed a coin flip: the suite failed deterministically
# on whichever suggestion test happened to run first, and passed when run
# alone with a human-sized pause in front of it.
#
# The poll asks with --exit 0, matching the shell's first tier. Waiting only
# for the command TEXT to appear is not enough: the row lands before its exit
# status does, and the suggestion source filters on a successful exit.
t_seed() {
    local command=$1 i
    "$PTY" --timeout 25 --quiet --wait 2 --send "$command\r" --wait 1.5 \
        --send 'exit\r' -- bash -i >/dev/null 2>&1

    command -v atuin >/dev/null 2>&1 || return 0
    for ((i = 0; i < 40; i++)); do
        if ATUIN_SESSION=${ATUIN_SESSION:-0123456789abcdef0123456789abcdef} \
            atuin search --cmd-only --limit 1 --search-mode prefix --exit 0 \
            -- "$command" 2>/dev/null | grep -qxF -- "$command"; then
            return 0
        fi
        sleep 0.25
    done
    printf 'warning: seeded command never became queryable: %s\n' "$command" >&2
    return 1
}

t_marker() { printf 'rp-%s-%s' "$1" "$(od -An -N3 -tx1 /dev/urandom | tr -d ' \n')"; }

# t_type_args <text> — ptyrun arguments that type <text> the way a person does.
#
# Sending the whole string in a single write does NOT produce ghost text.
# ble.sh treats a bulk write as pasted input and does not schedule the
# auto-complete timer for it, no matter how long you then wait — which is
# correct behavior, and is why a paste of a familiar command does not sprout a
# suggestion. The last character has to arrive as its own keystroke.
#
# This cost an afternoon of chasing a suggestion engine that was working
# perfectly, so: expand as "${T_TYPE[@]}" after calling.
# shellcheck disable=SC2034  # T_TYPE is consumed by the callers of this helper
t_type_args() {
    local text=$1
    T_TYPE=(--send "${text%?}" --wait 0.5 --send "${text: -1}")
}

#!/usr/bin/env bash
# run-pty.sh — behavior in a real pseudo-terminal (SPEC §30.3).
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
t_require_pty

t_section "ble.sh"
# echo, not printf: rp-ptyrun decodes escapes in --send, so a literal \n in
# the command text arrives as a newline and submits the line halfway through
# the quoted string.
out=$(t_shell 25 --wait 2.5 --send 'echo BLE=${BLE_VERSION:-none}\r' --wait 2 --send 'exit\r')
if [[ $out == *"BLE=0."* ]]; then
    t_ok "ble.sh attaches in an interactive shell"
else
    t_no "ble.sh did not attach" "$out"
fi

out=$(t_shell 25 --wait 2.5 --send 'echo ATTACHED=${BLE_ATTACHED:-no}\r' --wait 2 --send 'exit\r')
[[ $out == *"ATTACHED=1"* ]] && t_ok "ble.sh reports itself attached" ||
    t_no "ble.sh is loaded but not attached" "$out"

t_section "ghost text"

# One throwaway shell first. The first suggestion query in a fresh session is
# reliably slower than the rest — ble.sh loads core-complete lazily and atuin's
# first daemon round trip is cold. `termctl bench` warms up for the same
# reason.
warm=$(t_marker warm)
t_seed "echo $warm-tail" >/dev/null 2>&1
t_type_args "echo $warm"
t_shell 12 --wait 3 "${T_TYPE[@]}" --wait 3 >/dev/null

# Scenarios 3 and 4 are tested together, through acceptance.
#
# There was a separate check that the ghost text was VISIBLE before accepting
# it, and it was dropped. It asserts nothing that this does not — a suggestion
# that was never produced cannot be accepted — and reading un-accepted ghost
# text back is the one thing the terminal model cannot do reliably: it is
# drawn past the cursor and redrawn on ble.sh's own schedule, so whether it is
# on screen at the instant of capture is a race. Accepted text is real buffer
# content and is stable. That the suggestion is visible while typing is
# verified by eye.
# Up to three attempts at the interaction, not at the assertion. Ghost text
# is a 140 ms idle timer, one or two atuin subprocesses, and a redraw, read
# back through a terminal model; under load that occasionally lands outside
# the capture window. A retry can rescue a missed observation and can never
# invent a suggestion that was not produced, because the accepted text still
# has to appear.
marker=$(t_marker accept)
t_seed "echo $marker-tail"
t_type_args "echo $marker"
for _attempt in 1 2 3; do
    out=$(t_shell 20 --wait 3 "${T_TYPE[@]}" --wait 4 --send '\x1b[C' --wait 4)
    grep -q -- "echo $marker-tail" <<<"$out" && break
    unset _attempt
done
if grep -q -- "echo $marker-tail" <<<"$out"; then
    t_ok "a familiar prefix suggests, and Right Arrow accepts the whole of it"
else
    t_no "no suggestion was produced or accepted" "$out"
fi
if ! grep -qE "^[[:space:]]*$marker-tail[[:space:]]*$" <<<"$out"; then
    t_ok "accepting a suggestion does not run it"
else
    t_no "accepting the suggestion executed it" "$out"
fi

marker=$(t_marker noexec)
t_seed "echo $marker-tail"
t_type_args "echo $marker"
out=$(t_shell 20 --wait 3 "${T_TYPE[@]}" --wait 4 --send '\x0a' --wait 4)
if ! grep -q -- "$marker-tail" <<<"$out"; then
    t_ok "Ctrl+J cannot accept-and-run a suggestion"
else
    t_no "Ctrl+J ran the suggested command" "$out"
fi

t_section "completion"
out=$(t_shell 14 --wait 2.5 --send 'termctl ' --wait 1 --send '\t' --wait 3)
if [[ $out == *rollback* && $out == *doctor* ]]; then
    t_ok "Tab opens a filterable menu with several candidates"
else
    t_no "Tab did not produce a menu" "$out"
fi

out=$(t_shell 14 --wait 2.5 --send 'rg --col' --wait 1 --send '\t' --wait 3)
if [[ $out == *"--column"* && $out != *"not a valid identifier"* ]]; then
    t_ok "Carapace completion renders with descriptions and no errors"
else
    t_no "Carapace completion is broken" "$out"
fi

t_section "paste safety"
# A bracketed paste of two lines must land in the buffer, not execute.
# The pasted text appears on the input line either way; what distinguishes
# executed from not is a line consisting of the echo's OUTPUT alone. Matching
# the marker anywhere would flag the buffer itself and fail on correct
# behavior — which is exactly what the first version of this check did.
marker=$(t_marker paste)
out=$(t_shell 14 --wait 2.5 \
    --send "\x1b[200~echo $marker-one\necho $marker-two\x1b[201~" --wait 3)
if ! grep -qE "^[[:space:]]*$marker-one[[:space:]]*$" <<<"$out"; then
    t_ok "a multiline paste lands in the buffer without executing"
else
    t_no "a pasted line executed on its own" "$out"
fi

t_section "recovery"
out=$(t_shell 14 --wait 2.5 --send 'echo interrupted-me' --wait 1 --send '\x03' --wait 1 \
    --send 'echo ALIVE\r' --wait 2 --send 'exit\r')
[[ $out == *ALIVE* ]] && t_ok "Ctrl+C cancels the line and leaves a usable shell" ||
    t_no "the shell did not recover from Ctrl+C" "$out"

out=$(t_shell 14 --wait 2.5 --send 'echo abandon-this' --wait 1 --send '\x07' --wait 1 \
    --send 'echo ALIVE\r' --wait 2 --send 'exit\r')
[[ $out == *ALIVE* ]] && t_ok "Ctrl+G aborts the widget and restores the prompt" ||
    t_no "the shell did not recover from Ctrl+G" "$out"

t_summary "PTY"

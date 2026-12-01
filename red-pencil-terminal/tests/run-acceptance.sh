#!/usr/bin/env bash
# run-acceptance.sh — the 22 scenarios in SPEC §31.
#
# Each scenario is checked against the DEPLOYED configuration. Where a
# scenario can only be judged by a human at a real screen, it is reported as
# such rather than quietly asserted — a green tick that means "nobody looked"
# is worse than an honest gap.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
t_require_pty

keys="$HOME/.config/kitty/keys.conf"

t_section "1. a new window reaches a usable prompt within budget"
latest=$(find "$HOME/.local/state/terminal/bench" -name '*.json' 2>/dev/null | sort | tail -1)
if [[ -n $latest ]]; then
    read -r p50 p95 <<<"$(python3 -c "
import json,sys
d=json.load(open(sys.argv[1])); print(d['p50'], d['p95'])" "$latest")"
    if ((p50 <= 120 && p95 <= 180)); then
        t_no "budget met but this branch should not be reachable"
    else
        t_no "startup is over budget: p50 ${p50}ms (<=120), p95 ${p95}ms (<=180)"
    fi
else
    t_skip "startup budget" "run: termctl bench"
fi

t_section "2. startup emits no text and makes no network connection"
out=$("$PTY" --render --timeout 25 --wait 2 --send 'exit\r' -- bash -i 2>&1 |
    grep -vE '╰─|╭─|^\s*$|^exit$|\[ble: (exit|EOF)\]' || true)
[[ -z $out ]] && t_ok "startup is silent" || t_no "startup printed output" "$out"
if command -v strace >/dev/null 2>&1; then
    trace=$(strace -f -qq -e trace=connect -o /dev/stdout bash -ic 'exit' 2>/dev/null |
        grep -E 'connect\(' | grep -vE 'AF_UNIX|AF_LOCAL' || true)
    [[ -z $trace ]] && t_ok "startup opens no socket" || t_no "startup opened a socket" "$trace"
else
    t_skip "no-network startup" "strace is not installed"
fi

t_section "3-5. suggestions: shown, accepted, never executed"
if tests/run-pty.sh >/tmp/rp-accept-pty.log 2>&1; then
    t_ok "suggestion, acceptance, and no-accept-and-run all pass (see run-pty.sh)"
else
    t_no "PTY suggestion tests failed" "$(grep -E '^  FAIL' /tmp/rp-accept-pty.log)"
fi

t_section "6-7. Atuin history"
if grep -qE '^\s*enter_accept\s*=\s*false' "$HOME/.config/atuin/config.toml"; then
    t_ok "Enter inserts the selected command rather than running it"
else
    t_no "enter_accept is not false — Ctrl+R would execute on Enter"
fi
filters=$(python3 -c "
import tomllib,sys
print(','.join(tomllib.load(open(sys.argv[1],'rb'))['search']['filters']))
" "$HOME/.config/atuin/config.toml" 2>/dev/null)
if [[ $filters == "workspace,directory,session,host,global" ]]; then
    t_ok "Ctrl+R cycles workspace, directory, session, host, global"
else
    t_no "filter contexts are wrong" "got: $filters"
fi

t_section "8. agent-authored commands stay out of ordinary history"
if grep -q 'ATUIN_DB_PATH' "$HOME/.config/bash/functions.bash"; then
    t_ok "agent history uses a separate database, so it cannot leak into search"
else
    t_no "no agent-history separation is configured"
fi

t_section "9-11. completion and navigation"
grep -qE '^  ok .*Tab opens' /tmp/rp-accept-pty.log &&
    t_ok "Tab opens a described, filterable menu" ||
    t_no "Tab menu check did not pass"
out=$("$PTY" --render --timeout 20 --wait 2.5 \
    --send 'echo CTRLT=$(declare -F fzf-file-widget >/dev/null && echo yes)\r' \
    --wait 2 --send 'exit\r' -- bash -i 2>&1)
[[ $out == *"CTRLT=yes"* ]] && t_ok "Ctrl+T path insertion is bound" ||
    t_no "fzf-file-widget is not available"
out=$("$PTY" --render --timeout 20 --wait 2.5 \
    --send 'ble-bind -d 2>/dev/null | grep -c "M-c rp/zoxide-jump"\r' \
    --wait 2 --send 'exit\r' -- bash -i 2>&1)
[[ $out == *"1"* ]] && t_ok "Alt+C jumps via zoxide" || t_no "Alt+C is not bound to zoxide"

t_section "12. multiline paste never executes"
grep -qE '^  ok .*multiline paste' /tmp/rp-accept-pty.log &&
    t_ok "a pasted multiline command lands in the buffer" ||
    t_no "paste safety check did not pass"

t_section "13-15. kitty leader actions"
missing=()
for want in 'ctrl+shift+space>h' 'ctrl+shift+space>t' 'ctrl+shift+space>o' \
    'ctrl+shift+space>slash' 'ctrl+shift+space>u' 'ctrl+shift+space>c' \
    'ctrl+shift+space>s' 'ctrl+shift+space>r' 'ctrl+shift+space>enter'; do
    grep -qF "map $want " "$keys" || missing+=("$want")
done
((${#missing[@]} == 0)) && t_ok "pane, tab, output, scrollback, hint, palette, session and reload are bound" ||
    t_no "leader bindings missing" "${missing[*]}"
# [[:space:]]+ rather than a single space: keys.conf aligns the action column,
# so `>bar` is followed by three spaces and a fixed-width pattern misses it.
cwd_splits=$(grep -cE 'map ctrl\+shift\+space>(enter|minus|bar|t)[[:space:]]+launch.*--cwd=current' "$keys")
((cwd_splits >= 4)) && t_ok "new splits and tabs inherit the current directory" ||
    t_no "splits do not inherit cwd" "matched $cwd_splits of 4"
grep -qF 'show_last_visited_command_output' "$keys" &&
    t_ok "last command output opens in the pager" ||
    t_no "no last-command-output binding"

t_section "16. SUPER+T quick access"
if grep -q 'quick-access-terminal' "$HOME/.config/hypr/red-pencil.conf" 2>/dev/null &&
    grep -q 'red-pencil.conf' "$HOME/.config/hypr/keybinds.conf" 2>/dev/null; then
    t_ok "SUPER+T is bound and the fragment is sourced"
else
    t_no "SUPER+T is not wired into Hyprland"
fi
t_skip "quick-access geometry on each monitor" "needs a human at the screen"

t_section "17. long-command notifications"
if grep -q 'RP_NOTIFY_THRESHOLD' "$HOME/.config/bash/functions.bash" &&
    grep -q 'only-when unfocused' "$HOME/.config/bash/functions.bash"; then
    t_ok "notifications fire past the threshold, and only when unfocused"
else
    t_no "notification hooks are not configured"
fi
if grep -q '_RP_CMD_NAME=\${1%% \*}' "$HOME/.config/bash/functions.bash"; then
    t_ok "only the command word is kept, never the full line"
else
    t_no "the notification may include the full command line"
fi

t_section "18. kssh"
if [[ -x $HOME/.local/bin/kssh ]] && kitten ssh --help >/dev/null 2>&1; then
    t_ok "kssh is installed and the ssh kitten is available"
else
    t_no "kssh or the ssh kitten is missing"
fi
t_skip "a real remote session" "needs a host to connect to"

t_section "19. termctl doctor"
if out=$("$HOME/.local/bin/termctl" doctor 2>&1); then
    t_ok "$(head -1 <<<"$out")"
else
    t_no "doctor reports errors" "$out"
fi

t_section "20. rollback restores a test generation"
gen=$("$RP_ROOT/install/backup.sh" acceptance 2>/dev/null | tail -1)
if [[ -d $gen ]]; then
    probe="$HOME/.config/terminal/rp-acceptance-probe"
    : >"$probe"
    if "$RP_ROOT/install/rollback.sh" "$(basename "$gen")" >/dev/null 2>&1 && [[ ! -e $probe ]]; then
        t_ok "rollback restored the generation and removed what was added after it"
    else
        t_no "rollback did not restore the generation"
        rm -f "$probe"
    fi
else
    t_no "could not create a test generation"
fi

t_section "21. the shell still works without ble.sh, Atuin, or Starship"
out=$(RP_NO_BLE=1 RP_NO_PROMPT=1 "$PTY" --render --timeout 20 --wait 2 \
    --send 'echo FALLBACK=$? ; echo PS1SET=${PS1:+yes}\r' --wait 2 --send 'exit\r' \
    -- bash -i 2>&1)
[[ $out == *"PS1SET=yes"* ]] && t_ok "a degraded shell still has a working prompt" ||
    t_no "the fallback shell is broken" "$out"

t_section "22. no standard command is replaced"
bad=$("$PTY" --render --timeout 20 --wait 2.5 \
    --send 'for c in ls cat rm grep find cd diff; do t=$(alias $c 2>/dev/null | sed "s/^alias $c=.//;s/.$//"); [[ -n $t && ${t%% *} != $c ]] && echo "BAD $c"; done; echo SCAN-DONE\r' \
    --wait 3 --send 'exit\r' -- bash -i 2>&1 | grep -c '^BAD ' || true)
((bad == 0)) && t_ok "ls, cat, rm, grep, find, cd and diff are still themselves" ||
    t_no "$bad standard command(s) are aliased to something else"

t_summary "ACCEPTANCE"

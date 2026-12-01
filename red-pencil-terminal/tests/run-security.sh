#!/usr/bin/env bash
# run-security.sh — the guarantees worth testing (SPEC §30.5).
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
t_require_pty

t_section "shell startup opens no network connection (SPEC §26.2)"
if command -v strace >/dev/null 2>&1; then
    trace=$(strace -f -qq -e trace=connect -o /dev/stdout bash -ic 'exit' 2>/dev/null |
        grep -E 'connect\(' | grep -vE 'AF_UNIX|AF_LOCAL' || true)
    if [[ -z $trace ]]; then
        t_ok "no outbound connect() during startup"
    else
        t_no "startup opened a socket" "$trace"
    fi

    # And with ble.sh actually attached, which `bash -ic` skips.
    trace=$(strace -f -qq -e trace=connect -o /dev/stdout \
        "$PTY" --quiet --timeout 20 --wait 2 --send 'exit\r' -- bash -i 2>/dev/null |
        grep -E 'connect\(' | grep -vE 'AF_UNIX|AF_LOCAL' || true)
    if [[ -z $trace ]]; then
        t_ok "no outbound connect() with ble.sh attached"
    else
        t_no "an attached shell opened a socket" "$trace"
    fi
else
    t_skip "no-network startup" "strace is not installed"
fi

t_section "kitty remote control (SPEC §26.3)"
conf="$HOME/.config/kitty/kitty.conf"
if grep -qE '^\s*allow_remote_control\s+no' "$conf" 2>/dev/null; then
    t_ok "allow_remote_control is no"
else
    t_no "allow_remote_control is not disabled"
fi
if ! grep -qE '^\s*listen_on\s' "$conf" 2>/dev/null; then
    t_ok "no listen_on socket is configured"
else
    t_no "a control socket is configured"
fi
if ! find /run/user "${XDG_RUNTIME_DIR:-/run/user/$UID}" -maxdepth 2 -name 'kitty*' \
    -type s 2>/dev/null | grep -q .; then
    t_ok "no kitty control socket exists on disk"
else
    t_no "a kitty control socket is present"
fi

t_section "history privacy (SPEC §11.3, §26.1)"
marker=$(t_marker private)
# A leading space must keep the command out of history entirely.
"$PTY" --quiet --timeout 25 --wait 2 --send " echo $marker-secret\r" --wait 2 \
    --send 'exit\r' -- bash -i >/dev/null 2>&1
sleep 1
if ! atuin search --cmd-only --limit 5 -- "echo $marker" 2>/dev/null | grep -q "$marker"; then
    t_ok "a command typed with a leading space is not recorded"
else
    t_no "a space-prefixed command was recorded anyway"
fi
if ! grep -q "$marker" "$HOME/.bash_history" 2>/dev/null; then
    t_ok "nor does it reach ~/.bash_history"
else
    t_no "a space-prefixed command reached ~/.bash_history"
fi

# Secret-shaped commands must be filtered even when run normally.
secret=$(t_marker secret)
"$PTY" --quiet --timeout 25 --wait 2 --send "export FAKE_API_KEY=$secret\r" --wait 2 \
    --send 'exit\r' -- bash -i >/dev/null 2>&1
sleep 1
if ! atuin search --cmd-only --limit 20 -- "export FAKE_API_KEY" 2>/dev/null | grep -q "$secret"; then
    t_ok "a credential assignment is filtered out of history"
else
    t_no "a credential assignment was recorded"
fi

t_section "clipboard and selection (SPEC §26.1)"
if grep -qE '^\s*copy_on_select\s+no' "$conf" 2>/dev/null; then
    t_ok "selecting text does not capture the clipboard"
else
    t_no "copy_on_select is enabled"
fi

t_section "paste policy (SPEC §15.7)"
for action in quote-urls-at-prompt replace-dangerous-control-codes confirm confirm-if-large; do
    if grep -qE "^\s*paste_actions.*$action" "$conf" 2>/dev/null; then
        t_ok "paste_actions includes $action"
    else
        t_no "paste_actions is missing $action"
    fi
done

t_section "scrollback is bounded (SPEC §27.3, Appendix B)"
lines=$(grep -E '^\s*scrollback_lines\s' "$conf" 2>/dev/null | awk '{print $2}')
if [[ -n $lines ]] && ((lines > 0 && lines <= 200000)); then
    t_ok "scrollback_lines is $lines — bounded"
else
    t_no "scrollback is unbounded or unset" "got: ${lines:-unset}"
fi
if grep -qE '^\s*scrollback_pager_history_size\s+0' "$conf" 2>/dev/null; then
    t_ok "persistent scrollback logging is off"
else
    t_no "scrollback may be written to disk"
fi

t_section "AI boundaries (SPEC §23.3, §23.5)"
if python3 "$RP_ROOT/tests/test_shell_ai.py" >/dev/null 2>&1; then
    t_ok "shell-ai sends only os and shell by default, and never executes"
else
    t_no "shell-ai boundary tests failed" "$(python3 "$RP_ROOT/tests/test_shell_ai.py" 2>&1 | tail -8)"
fi
if grep -qE '\beval\b' "$RP_ROOT/home/.local/bin/shell-ai" 2>/dev/null; then
    t_no "shell-ai contains an eval"
else
    t_ok "shell-ai contains no eval of a generated command"
fi

t_section "atuin output capture (SPEC §23.4)"
if ! grep -qE '^\s*\[pty\]|pty_proxy' "$HOME/.config/atuin/config.toml" 2>/dev/null; then
    t_ok "atuin pty-proxy is not configured"
else
    t_no "atuin pty-proxy would capture terminal output"
fi

t_section "file permissions (SPEC §26.4)"
for f in "$HOME/.config/bash/local.bash" "$HOME/.config/terminal/ai.toml"; do
    [[ -e $f ]] || continue
    mode=$(stat -c%a "$f")
    if [[ $mode == 600 ]]; then
        t_ok "$(basename "$f") is 0600"
    else
        t_no "$(basename "$f") is $mode, expected 0600"
    fi
done

t_summary "SECURITY"

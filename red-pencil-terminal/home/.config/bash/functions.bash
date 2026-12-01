# shellcheck shell=bash
# functions.bash — reusable shell functions (SPEC §21.3, §11.5).
#
# Loaded before completions and integrations, so anything here is available to
# them. Nothing in this file runs at load time; defining a function is free.

# ===========================================================================
# History (SPEC §11.5)
# ===========================================================================

# agent-history — commands run by coding agents, shown deliberately.
#
# SPEC §11.5 separates these with Atuin's author metadata and
# `atuin search --author '$all-agent'`. Atuin 18.12.1 has no --author flag and
# no author column, so that mechanism does not exist here.
#
# A second database is used instead, which is a stronger guarantee than a
# filter would be: agent commands are never written into the interactive
# history at all, so no search against it can surface them and no ghost text
# can be derived from them. See ~/.config/terminal/privacy.toml for how to
# turn the recording side on.
agent-history() {
    local db="${RP_AGENT_DB:-${XDG_DATA_HOME:-$HOME/.local/share}/atuin/agents.db}"
    if [[ ! -r $db ]]; then
        printf 'No agent history has been recorded.\n\n' >&2
        printf 'Agent command recording is opt-in. To enable it, give the agent\n' >&2
        printf 'shell its own database:\n\n' >&2
        printf '    ATUIN_DB_PATH=%s\n\n' "$db" >&2
        printf 'See ~/.config/terminal/privacy.toml.\n' >&2
        return 1
    fi
    ATUIN_DB_PATH="$db" atuin search -i "$@"
}

# ===========================================================================
# Command not found (SPEC §21.4)
# ===========================================================================

# Fedora's default handler shells out to PackageKit and can block for seconds
# on repository metadata. That is the wrong trade after a typo: the answer you
# want nine times in ten is "you meant this other command", and it costs
# nothing to compute from what is already on PATH.
#
# Nothing here touches the network. `pkg-which` does, deliberately and only
# when asked.
command_not_found_handle() {
    local cmd=$1
    printf '%s: command not found\n' "$cmd" >&2

    # compgen -c is a builtin over the already-hashed PATH; no fork, no walk.
    local -a near
    mapfile -t near < <(compgen -c 2>/dev/null | sort -u |
        awk -v c="$cmd" '
            length($0) >= length(c) - 2 && length($0) <= length(c) + 2 &&
            substr($0, 1, 2) == substr(c, 1, 2) && $0 != c' | head -5)

    if ((${#near[@]} > 0)); then
        printf '  did you mean: %s\n' "${near[*]}" >&2
    fi
    printf '  which package: pkg-which %s\n' "$cmd" >&2
    return 127
}

# ===========================================================================
# Long-running command notifications (SPEC §24)
# ===========================================================================

# Fires when a foreground command took longer than the threshold and the
# terminal is not focused. Content is deliberately narrow — command word,
# outcome, duration, directory basename — and never the full command line,
# which may carry a token (SPEC §24.1).
#
# Implemented on ble.sh's PREEXEC/PRECMD hooks rather than on pty output
# capture: SPEC §24.2 rules that out, and §26.1 is the reason.
RP_NOTIFY_THRESHOLD=${RP_NOTIFY_THRESHOLD:-25}

if [[ ${BLE_VERSION-} ]]; then
    _rp_notify_preexec() {
        _RP_CMD_START=$EPOCHSECONDS
        # Only the command word is kept, and only for the duration of the
        # command. Storing the whole line would put it one notification away
        # from the desktop.
        _RP_CMD_NAME=${1%% *}
        _RP_CMD_NAME=${_RP_CMD_NAME##*/}
    }

    _rp_notify_precmd() {
        local status=$? elapsed
        [[ -n ${_RP_CMD_START:-} ]] || return 0
        elapsed=$((EPOCHSECONDS - _RP_CMD_START))
        unset -v _RP_CMD_START

        ((elapsed >= RP_NOTIFY_THRESHOLD)) || return 0
        # A notification about the window you are looking at is noise.
        [[ -n ${KITTY_WINDOW_ID:-} ]] || return 0

        local title body urgency
        if ((status == 0)); then
            title="${_RP_CMD_NAME:-command} finished"
            urgency=normal
        else
            title="${_RP_CMD_NAME:-command} failed ($status)"
            urgency=critical
        fi
        printf -v body '%dm%02ds in %s' \
            $((elapsed / 60)) $((elapsed % 60)) "${PWD##*/}"

        # kitty suppresses its own notification when the window is focused,
        # which is exactly the policy §24.1 asks for and is not something a
        # shell can determine for itself.
        kitten notify --urgency "$urgency" --app-name terminal \
            --only-when unfocused "$title" "$body" >/dev/null 2>&1 || true
    }

    blehook PREEXEC+=_rp_notify_preexec
    blehook PRECMD+=_rp_notify_precmd
fi

# ===========================================================================
# Navigation and files (SPEC §21.3)
# ===========================================================================

# edit [files...] — open in the configured editor.
#
# The editor is invoked as a single executable with the arguments untouched,
# and its exit status is returned. Splitting $EDITOR on whitespace to allow
# "code --wait" would break any path containing a space, which is the more
# common case.
edit() {
    local ed=${VISUAL:-${EDITOR:-nvim}}
    command -v "$ed" >/dev/null 2>&1 || {
        printf 'edit: no editor found (set $EDITOR)\n' >&2
        return 127
    }
    "$ed" "$@"
}

# mkcd <dir> — create a directory hierarchy and enter it.
mkcd() {
    [[ $# -eq 1 ]] || {
        printf 'usage: mkcd <dir>\n' >&2
        return 2
    }
    mkdir -p -- "$1" && builtin cd -- "$1" || return 1
}

# tmp — a scratch directory, created and entered, path printed.
tmp() {
    local dir
    dir=$(mktemp -d -t scratch-XXXXXX) || return 1
    printf '%s\n' "$dir"
    builtin cd -- "$dir" || return 1
}

# yy [path] — yazi, leaving the shell in whatever directory you exited from.
#
# yazi writes its final directory to a file on exit; without this wrapper the
# navigation happens in a child process and is lost when it ends.
yy() {
    command -v yazi >/dev/null 2>&1 || {
        printf 'yy: yazi is not installed\n' >&2
        return 127
    }
    local cwd_file dest
    cwd_file=$(mktemp -t yazi-cwd-XXXXXX) || return 1
    yazi --cwd-file="$cwd_file" "$@"
    if dest=$(<"$cwd_file") && [[ -n $dest && -d $dest && $dest != "$PWD" ]]; then
        builtin cd -- "$dest" || true
    fi
    rm -f -- "$cwd_file"
}

# open <target> — hand a path or URL to the desktop.
#
# Named `open`, not aliased over `xdg-open`: the system command stays exactly
# where it was, and scripts calling xdg-open are unaffected (SPEC §21.3).
open() {
    [[ $# -gt 0 ]] || {
        printf 'usage: open <path-or-url>\n' >&2
        return 2
    }
    command -v xdg-open >/dev/null 2>&1 || {
        printf 'open: xdg-open is not available\n' >&2
        return 127
    }
    local target
    for target in "$@"; do
        xdg-open "$target" >/dev/null 2>&1 &
        disown
    done
}

# img [files...] — show an image in the terminal (SPEC §20.3).
#
# Local files only unless a URL is passed explicitly. This never fetches
# something because it looked like a URL in passing.
img() {
    command -v kitten >/dev/null 2>&1 || {
        printf 'img: requires kitty\n' >&2
        return 127
    }
    local a
    for a in "$@"; do
        case $a in
        http://* | https://*)
            printf 'img: %s is remote — displaying it makes a network request.\n' "$a" >&2
            printf '     Re-run with: kitten icat %s\n' "$a" >&2
            return 1
            ;;
        esac
    done
    kitten icat -- "$@"
}

# ===========================================================================
# Inspection (SPEC §21.3)
# ===========================================================================

# path — $PATH one entry per line, with duplicates and dead entries marked.
path() {
    local -A seen=()
    local dir n=0
    local IFS=:
    for dir in $PATH; do
        n=$((n + 1))
        local mark=''
        [[ -n ${seen[$dir]:-} ]] && mark+=' [duplicate]'
        [[ -d $dir ]] || mark+=' [missing]'
        seen[$dir]=1
        printf '%2d  %s%s\n' "$n" "$dir" "$mark"
    done
}

# ports — what is listening, and what is listening with it.
#
# `ss` reports process names for the current user's own sockets without root;
# only the ones owned by other users need privilege, and that is said out loud
# rather than silently escalated.
ports() {
    command -v ss >/dev/null 2>&1 || {
        printf 'ports: ss is not available\n' >&2
        return 127
    }
    ss -tulpnH 2>/dev/null |
        awk '{printf "%-5s %-24s %s\n", $1, $5, $7}' |
        sed 's/users:((//; s/))$//' |
        sort -u
    printf '\nSockets owned by other users show no process name; run with sudo to see those.\n' >&2
}

# cpath — copy the current directory to the Wayland clipboard.
cpath() {
    command -v wl-copy >/dev/null 2>&1 || {
        printf 'cpath: wl-copy is not available\n' >&2
        return 127
    }
    printf '%s' "$PWD" | wl-copy
    printf '%s\n' "$PWD"
}

# ===========================================================================
# Control flow (SPEC §21.3)
# ===========================================================================

# retry [-n attempts] [-d delay] -- command...
#
# Bounded attempts with exponential backoff. It never retries forever: an
# unbounded retry loop turns a transient failure into a hang with no output,
# and the operator learns about it from the electricity bill.
retry() {
    local attempts=5 delay=1 max_delay=60
    while [[ $# -gt 0 ]]; do
        case $1 in
        -n)
            attempts=$2
            shift 2
            ;;
        -d)
            delay=$2
            shift 2
            ;;
        --)
            shift
            break
            ;;
        *) break ;;
        esac
    done
    (($# > 0)) || {
        printf 'usage: retry [-n attempts] [-d delay] -- command...\n' >&2
        return 2
    }

    local i status
    for ((i = 1; i <= attempts; i++)); do
        "$@"
        status=$?
        ((status == 0)) && return 0
        ((i == attempts)) && break
        printf 'retry: attempt %d/%d failed (%d), waiting %ds\n' \
            "$i" "$attempts" "$status" "$delay" >&2
        sleep "$delay"
        delay=$((delay * 2))
        ((delay > max_delay)) && delay=$max_delay
    done
    printf 'retry: giving up after %d attempts\n' "$attempts" >&2
    return "$status"
}

# serve [port] — serve the current directory, on loopback only.
#
# Binding to 0.0.0.0 by default would put whatever is in $PWD on the local
# network without saying so. --all is how you ask for that, out loud.
serve() {
    local port=8000 bind=127.0.0.1 all=0
    while [[ $# -gt 0 ]]; do
        case $1 in
        --all)
            all=1
            shift
            ;;
        *)
            port=$1
            shift
            ;;
        esac
    done
    if ((all)); then
        bind=0.0.0.0
        printf 'serve: binding to ALL interfaces — %s is reachable from the network\n' "$PWD" >&2
    fi
    command -v python3 >/dev/null 2>&1 || {
        printf 'serve: python3 is not available\n' >&2
        return 127
    }
    printf 'serving %s at http://%s:%s/\n' "$PWD" \
        "$([[ $bind == 0.0.0.0 ]] && hostname -I 2>/dev/null | awk '{print $1}' || echo localhost)" \
        "$port"
    python3 -m http.server "$port" --bind "$bind"
}

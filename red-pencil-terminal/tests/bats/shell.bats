#!/usr/bin/env bats
# shell.bats — unit tests for the shell configuration (SPEC §30.2).
#
# These run against the repository's files, not the deployed ones, so a
# failure here is a defect in the source rather than in someone's $HOME.

setup() {
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    export ROOT
    TESTDIR="$(mktemp -d)"
    export TESTDIR
}

teardown() {
    [[ -n ${TESTDIR:-} && -d $TESTDIR ]] && rm -rf -- "$TESTDIR"
}

# Load a module the way .bashrc would, with the two prompt helpers .bashrc
# defines before the module loop.
load_module() {
    PROMPT_COMMAND=()
    _rp_prompt_append() {
        local h=$1 e
        for e in "${PROMPT_COMMAND[@]}"; do [[ $e == "$h" ]] && return 0; done
        PROMPT_COMMAND+=("$h")
    }
    _rp_prompt_prepend() {
        local h=$1 e
        for e in "${PROMPT_COMMAND[@]}"; do [[ $e == "$h" ]] && return 0; done
        PROMPT_COMMAND=("$h" "${PROMPT_COMMAND[@]}")
    }
    _rp_trace() { :; }
    # shellcheck disable=SC1090
    source "$ROOT/home/.config/bash/$1"
}

# --- the interactive guard (SPEC §7.1) --------------------------------------

@test ".bashrc returns immediately for a non-interactive shell" {
    # If interactive conveniences leaked, this would define aliases and
    # functions in a shell that scripts use.
    run bash -c "HOME=$TESTDIR; source $ROOT/home/.bashrc; declare -F edit"
    [ "$status" -ne 0 ]
}

@test ".bashrc defines no aliases in a non-interactive shell" {
    run bash -c "HOME=$TESTDIR; source $ROOT/home/.bashrc; alias -p | wc -l"
    [ "$output" = "0" ]
}

# --- PROMPT_COMMAND discipline (SPEC §8.4) ---------------------------------

@test "prompt hooks accumulate instead of clobbering" {
    run bash -c '
        PROMPT_COMMAND=(existing_hook)
        source /dev/stdin <<< "$(sed -n "/^_rp_prompt_append/,/^}/p" '"$ROOT"'/home/.bashrc)"
        _rp_prompt_append mine
        printf "%s\n" "${PROMPT_COMMAND[*]}"'
    [[ $output == *"existing_hook"* ]]
    [[ $output == *"mine"* ]]
}

@test "prompt hooks are not registered twice" {
    run bash -c '
        PROMPT_COMMAND=()
        source /dev/stdin <<< "$(sed -n "/^_rp_prompt_append/,/^}/p" '"$ROOT"'/home/.bashrc)"
        _rp_prompt_append mine
        _rp_prompt_append mine
        printf "%s\n" "${#PROMPT_COMMAND[@]}"'
    [ "$output" = "1" ]
}

# --- history (SPEC §11.4) ---------------------------------------------------

@test "history settings match the spec" {
    load_module history.bash
    [ "$HISTSIZE" = "100000" ]
    [ "$HISTFILESIZE" = "200000" ]
    [[ $HISTCONTROL == *ignoreboth* ]]
    [[ $HISTCONTROL == *erasedups* ]]
}

@test "a leading space keeps a command out of history" {
    load_module history.bash
    # ignorespace is what the documented escape hatch relies on.
    [[ $HISTCONTROL == *ignorespace* || $HISTCONTROL == *ignoreboth* ]]
}

# --- options (SPEC §8.2) ----------------------------------------------------

@test "history expansion is disabled" {
    load_module options.bash
    [[ $- != *H* ]]
}

@test "dangerous globbing options stay off" {
    load_module options.bash
    for opt in dotglob failglob nocaseglob huponexit; do
        run shopt -q "$opt"
        [ "$status" -ne 0 ]
    done
}

@test "globstar is off (it makes ** walk the whole tree)" {
    load_module options.bash
    run shopt -q globstar
    [ "$status" -ne 0 ]
}

# --- PATH (SPEC §27.3) ------------------------------------------------------

@test "PATH is deduplicated" {
    run bash -c "
        export PATH=/usr/bin:/usr/bin:/bin:/usr/bin
        export HOME=$TESTDIR
        source $ROOT/home/.config/bash/env.bash
        printf '%s\n' \"\$PATH\""
    count=$(tr ':' '\n' <<<"$output" | grep -cx '/usr/bin')
    [ "$count" = "1" ]
}

# --- functions (SPEC §21.3) -------------------------------------------------

@test "mkcd creates a nested directory and enters it" {
    run bash -c "
        source $ROOT/home/.config/bash/functions.bash
        cd $TESTDIR && mkcd a/b/c && pwd"
    [[ $output == *"a/b/c"* ]]
}

@test "path marks missing and duplicate entries" {
    run bash -c "
        source $ROOT/home/.config/bash/functions.bash
        PATH=/usr/bin:$TESTDIR/nope:/usr/bin path"
    [[ $output == *"[missing]"* ]]
    [[ $output == *"[duplicate]"* ]]
}

@test "retry stops after the configured number of attempts" {
    # The property is that it is bounded: two "attempt N/3 failed" notices and
    # then it gives up. Counting every line containing "attempt" also counts
    # the word "attempts" in the giving-up message, which is how the first
    # version of this test managed to be wrong about working code.
    run bash -c "
        source $ROOT/home/.config/bash/functions.bash
        retry -n 3 -d 0 -- false 2>&1"
    [ "$status" -ne 0 ]
    tries=$(grep -c 'attempt [0-9]*/3 failed' <<<"$output")
    [ "$tries" = "2" ]
    [[ $output == *"giving up after 3 attempts"* ]]
}

@test "retry returns success as soon as the command succeeds" {
    run bash -c "
        source $ROOT/home/.config/bash/functions.bash
        retry -n 3 -d 0 -- true"
    [ "$status" -eq 0 ]
}

@test "serve refuses to bind all interfaces without being asked" {
    run grep -c 'bind=127.0.0.1' "$ROOT/home/.config/bash/functions.bash"
    [ "$output" -ge 1 ]
}

@test "command-not-found suggests near matches without touching the network" {
    run bash -c "
        source $ROOT/home/.config/bash/functions.bash
        command_not_found_handle gitt 2>&1"
    [[ $output == *"command not found"* ]]
    [[ $output == *"pkg-which"* ]]
}

# --- extract (SPEC §21.3) ---------------------------------------------------
#
# extract's tests live in extract.bats. It has a format table, a staging step
# and two destination rules now, and asserting the same contract from two files
# is how one of them ends up pinning behaviour the other deliberately changed.

# --- aliases (SPEC §21.1) ---------------------------------------------------

@test "no standard command is aliased to a different program" {
    run bash -c "
        shopt -s expand_aliases
        source $ROOT/home/.config/bash/aliases.bash 2>/dev/null
        for c in ls cat rm grep find cd diff; do
            target=\$(alias \$c 2>/dev/null | sed \"s/^alias \$c='//;s/'\$//\")
            [[ -n \$target && \${target%% *} != \$c ]] && echo \"VIOLATION \$c -> \$target\"
        done
        true"
    [[ $output != *VIOLATION* ]]
}

@test "rm is not aliased at all" {
    run bash -c "
        source $ROOT/home/.config/bash/aliases.bash 2>/dev/null
        alias rm 2>/dev/null"
    [ "$status" -ne 0 ]
}

# --- secret filters (SPEC §11.3) -------------------------------------------

@test "atuin history_filter catches credential assignments" {
    run python3 - "$ROOT/home/.config/atuin/config.toml" <<'PY'
import re, sys, tomllib
with open(sys.argv[1], "rb") as fh:
    cfg = tomllib.load(fh)
patterns = [re.compile(p) for p in cfg["history_filter"]]
should_match = [
    'export API_KEY=abc123',
    'PASSWORD=hunter2 ./deploy',
    'curl -H "Authorization: Bearer sk-abc123" https://api.example.com',
    'aws --password=secret123 login',
    'GITHUB_TOKEN=ghp_xxx make release',
    'cs set OPENAI_API_KEY',
]
should_not_match = [
    'git log --grep=token',
    'vim secrets.md',
    'rg password src/',
    'echo "the secret is safe"',
    'man ssh',
]
bad = []
for command in should_match:
    if not any(p.search(command) for p in patterns):
        bad.append(f"MISSED: {command}")
for command in should_not_match:
    if any(p.search(command) for p in patterns):
        bad.append(f"OVERBROAD: {command}")
print("\n".join(bad) if bad else "filters ok")
sys.exit(1 if bad else 0)
PY
    [ "$status" -eq 0 ]
}

@test "atuin cwd_filter covers the obvious secret directories" {
    run python3 - "$ROOT/home/.config/atuin/config.toml" <<'PY'
import re, sys, tomllib
with open(sys.argv[1], "rb") as fh:
    cfg = tomllib.load(fh)
patterns = [re.compile(p) for p in cfg["cwd_filter"]]
for path in ("/home/m/.ssh", "/home/m/.gnupg/private-keys", "/home/m/.password-store/x"):
    if not any(p.search(path) for p in patterns):
        print(f"MISSED: {path}")
        sys.exit(1)
print("ok")
PY
    [ "$status" -eq 0 ]
}

# --- fallback behavior (SPEC §7.4) ------------------------------------------

@test "a missing ble.sh still leaves a usable prompt" {
    run bash -c "
        export HOME=$TESTDIR RP_NO_BLE=1
        mkdir -p $TESTDIR/.config/bash
        cp -r $ROOT/home/.config/bash/. $TESTDIR/.config/bash/
        cp $ROOT/home/.bashrc $TESTDIR/.bashrc
        bash -i -c 'printf \"PS1_SET=%s\n\" \"\${PS1:+yes}\"' 2>/dev/null"
    [[ $output == *"PS1_SET=yes"* ]]
}

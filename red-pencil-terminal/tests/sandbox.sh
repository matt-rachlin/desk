#!/usr/bin/env bash
# sandbox.sh — run a shell against the repo's configuration in a throwaway
# HOME, without deploying anything.
#
#   tests/sandbox.sh                 open an interactive sandbox shell
#   tests/sandbox.sh -c 'command'    run one command in it
#   tests/sandbox.sh --keep          keep the sandbox HOME and print its path
#   tests/sandbox.sh --prepare       build the sandbox HOME, print it, run nothing
#                                    (this is what the PTY tests use)
#
# SPEC §29.3 requires the new environment to be validated in a separate
# profile before it becomes the operator's shell. This is that profile: it is
# also what the acceptance and performance tests run against, so a broken
# config fails a test instead of a login.

set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

KEEP=0
PREPARE=0
case ${1:-} in
--keep)
    KEEP=1
    shift
    ;;
--prepare)
    KEEP=1
    PREPARE=1
    shift
    ;;
esac

SANDBOX=$(mktemp -d -t rp-sandbox-XXXXXX)
if ((KEEP == 0)); then
    trap 'rm -rf -- "$SANDBOX"' EXIT
fi

# Mirror the repo's home/ tree.
cp -a "$ROOT/home/." "$SANDBOX/"
mv -f "$SANDBOX/.config/bash/local.bash.example" "$SANDBOX/.config/bash/local.bash" 2>/dev/null || true
chmod 0755 "$SANDBOX/.local/bin/"* 2>/dev/null || true

# Share the real ble.sh, caches, and data so the sandbox exercises the same
# code paths the deployed shell will. Only configuration is sandboxed.
mkdir -p "$SANDBOX/.local/share" "$SANDBOX/.cache"
[[ -d $HOME/.local/share/blesh ]] && ln -sfn "$HOME/.local/share/blesh" "$SANDBOX/.local/share/blesh"
[[ -d $HOME/.cache/terminal ]] && ln -sfn "$HOME/.cache/terminal" "$SANDBOX/.cache/terminal"

export RP_SANDBOX=1

if ((KEEP)); then
    printf '%s\n' "$SANDBOX"
fi

if ((PREPARE)); then
    exit 0
fi

if [[ $# -gt 0 ]]; then
    HOME="$SANDBOX" PATH="$SANDBOX/.local/bin:$PATH" bash -i "$@"
else
    HOME="$SANDBOX" PATH="$SANDBOX/.local/bin:$PATH" bash -i
fi

#!/usr/bin/env bash
# run-bats.sh — unit tests (SPEC §30.2).
set -uo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
command -v bats >/dev/null 2>&1 || {
    printf 'bats is not installed (dnf install bats)\n' >&2
    exit 1
}
exec bats "$ROOT/tests/bats/"

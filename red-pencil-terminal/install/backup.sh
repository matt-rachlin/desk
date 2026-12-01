#!/usr/bin/env bash
# backup.sh — capture and verify a generation of the managed configuration set.
#
# Usage:
#   install/backup.sh [label]
#
# Prints the generation directory on stdout so callers can capture it:
#   gen=$(install/backup.sh preinstall)

set -euo pipefail

# shellcheck source=install/lib.sh
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

rp_require sha256sum find cp stat

label=${1:-manual}
gen=$(rp_generation_new)

rp_step "capturing managed configuration → $gen" >&2
rp_generation_capture "$gen" "$label"

rp_step "verifying backup is readable and intact" >&2
if ! rp_generation_verify "$gen"; then
    rp_err "backup verification FAILED — refusing to report success" >&2
    exit 1
fi

entries=$(wc -l <"$gen/manifest.tsv")
rp_ok "generation $(basename -- "$gen") verified ($entries entries)" >&2
printf '%s\n' "$gen"

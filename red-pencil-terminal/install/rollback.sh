#!/usr/bin/env bash
# rollback.sh — restore a verified backup generation.
#
#   install/rollback.sh              restore the latest verified generation
#   install/rollback.sh --list       list generations
#   install/rollback.sh <name>       restore a named generation
#
# Restores files, symlinks, and permissions, and removes managed paths the
# generation did not contain. Atuin's history database is outside the managed
# set and is never touched (SPEC §29.4).

set -euo pipefail

# shellcheck source=install/lib.sh
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

case ${1:-} in
--list | -l)
    rp_generation_list
    exit 0
    ;;
-h | --help)
    sed -n '2,12p' "$0"
    exit 0
    ;;
esac

if [[ -n ${1:-} ]]; then
    gen="$RP_GENERATIONS/$1"
    [[ -d $gen ]] || rp_die "no such generation: $1"
    [[ -f $gen/VERIFIED ]] || rp_die "generation $1 was never verified; refusing to restore from it"
else
    gen=$(rp_generation_latest_verified) || rp_die "no verified generation to restore"
fi

rp_info "Rolling back to $(basename -- "$gen")"
# shellcheck disable=SC1091
[[ -f $gen/meta.env ]] && . "$gen/meta.env"
rp_step "captured ${RP_GEN_CREATED:-?} (${RP_GEN_LABEL:-?})"

# Re-verify at restore time, not just at capture time: the generation may have
# been sitting on disk for months.
rp_step "re-verifying generation before restoring"
rp_generation_verify "$gen" >/dev/null || rp_die "generation failed verification; refusing to restore"

rp_generation_restore "$gen"

rp_info ""
rp_ok "rolled back"
rp_step "start a fresh shell to pick it up:  exec bash -l"

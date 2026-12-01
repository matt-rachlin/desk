#!/usr/bin/env bash
# lib.sh — shared helpers for the Red Pencil Terminal installer and termctl.
#
# Sourced, never executed. Every function here is safe to call repeatedly:
# the installer is required to be idempotent (SPEC §28.1).

set -o pipefail

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------

# RP_ROOT is the repository root (the directory containing install/ and home/).
if [[ -z ${RP_ROOT:-} ]]; then
    RP_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fi
export RP_ROOT

RP_STATE=${RP_STATE:-$HOME/.local/state/terminal}
RP_GENERATIONS="$RP_STATE/generations"
RP_CACHE=${RP_CACHE:-$HOME/.cache/terminal}
export RP_STATE RP_GENERATIONS RP_CACHE

# The managed set: every path this project may create, replace, or remove.
# Anything not listed here is never touched by install or rollback.
rp_managed_paths() {
    # Comments and blank lines are stripped here so the list below can be
    # annotated without every consumer having to know that.
    grep -vE '^\s*(#|$)' <<'EOF'
.bashrc
.bash_profile
.inputrc
.config/bash
.config/blesh
.config/atuin
.config/bat
.config/starship.toml
.config/kitty
.config/terminal
# One unit file, not the whole systemd user directory: other units live there
# and are none of this project's business.
.config/systemd/user/atuin-daemon.service
# Qt theming for KDE applications. This is session environment, not
# compositor config: this machine's Hyprland is Lua-configured and never
# reads a .conf file.
.config/environment.d/50-red-pencil-qt.conf
# --- desktop: Dolphin and the Qt/KDE theming it needs ---
.config/kdeglobals
.config/dolphinrc
.config/yazi
.config/baloofilerc
.config/qt6ct
.config/Kvantum
.local/share/color-schemes
.local/share/kio/servicemenus
# Dolphin keeps hidden-file and sort state here, not in dolphinrc.
.local/share/dolphin/view_properties/global/.directory
.local/share/icons/RedPencil
.local/bin/rp-dolphin-action
.local/bin/termctl
.local/bin/rp-ptyrun
.local/bin/shell-ai
.local/bin/shell-doctor
.local/bin/shell-bench
.local/bin/notify-after
.local/bin/pkg-which
.local/bin/extract
.local/bin/kssh
EOF
}

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

# Colors are used only when stdout is a terminal, so logs and CI stay clean.
if [[ -t 1 ]]; then
    RP_C_RESET=$'\033[0m'
    RP_C_DIM=$'\033[38;2;111;107;99m'
    RP_C_BONE=$'\033[38;2;231;221;204m'
    RP_C_VERM=$'\033[38;2;220;101;77m'
    RP_C_OCHRE=$'\033[38;2;196;154;86m'
    RP_C_GREEN=$'\033[38;2;156;175;122m'
else
    RP_C_RESET='' RP_C_DIM='' RP_C_BONE='' RP_C_VERM='' RP_C_OCHRE='' RP_C_GREEN=''
fi

rp_info() { printf '%s\n' "${RP_C_BONE}$*${RP_C_RESET}"; }
rp_step() { printf '%s\n' "${RP_C_DIM}··${RP_C_RESET} $*"; }
rp_ok() { printf '%s\n' "${RP_C_GREEN}ok${RP_C_RESET} $*"; }
rp_warn() { printf '%s\n' "${RP_C_OCHRE}warn${RP_C_RESET} $*" >&2; }
rp_err() { printf '%s\n' "${RP_C_VERM}error${RP_C_RESET} $*" >&2; }
rp_die() {
    rp_err "$*"
    exit 1
}

# ---------------------------------------------------------------------------
# Filesystem primitives
# ---------------------------------------------------------------------------

# rp_clear_dangling <dest>
#
# This machine carries symlinks into a dotfile tree that no longer exists
# (~/.config/atuin, ~/.config/bat, ~/.config/starship.toml all point into a
# removed ~/system/configs). mkdir and redirection both fail on those, and the
# failure reads as a permissions problem rather than a broken link.
#
# Every ancestor of <dest> below $HOME is checked, and a symlink is removed
# only when its target does not exist. A live symlink is left alone: if the
# operator deliberately links a config elsewhere, writing through it is the
# behavior they asked for.
rp_clear_dangling() {
    local dest=$1 rel part path=$HOME
    rel=${dest#"$HOME"/}
    [[ $rel != "$dest" ]] || return 0 # outside $HOME: not ours to touch
    while [[ $rel == */* ]]; do
        part=${rel%%/*}
        rel=${rel#*/}
        path="$path/$part"
        if [[ -L $path && ! -e $path ]]; then
            rp_warn "removing dangling symlink $path -> $(readlink -- "$path")"
            rm -f -- "$path"
        fi
    done
    if [[ -L $dest && ! -e $dest ]]; then
        rp_warn "removing dangling symlink $dest -> $(readlink -- "$dest")"
        rm -f -- "$dest"
    fi
}

# rp_atomic_install <mode> <src> <dest>
#
# Writes to a temporary file in the destination directory and renames into
# place, so a reader never observes a half-written config. The temporary file
# is created on the same filesystem, which is what makes the rename atomic.
rp_atomic_install() {
    local mode=$1 src=$2 dest=$3 tmp
    rp_clear_dangling "$dest"
    mkdir -p -- "$(dirname -- "$dest")"
    tmp=$(mktemp -- "$dest.rp-XXXXXX") || return 1
    if ! cat -- "$src" >"$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi
    chmod "$mode" -- "$tmp"
    mv -f -- "$tmp" "$dest"
}

# rp_sha256 <path> — bare hex digest, empty string if the file is unreadable.
rp_sha256() {
    [[ -r $1 ]] || return 1
    sha256sum -- "$1" | cut -d' ' -f1
}

# rp_same_content <src> <dest> — true when dest already holds src's bytes.
# Used to keep install idempotent and to report an honest change summary.
rp_same_content() {
    [[ -f $1 && -f $2 ]] && cmp -s -- "$1" "$2"
}

# ---------------------------------------------------------------------------
# Generations
# ---------------------------------------------------------------------------

# A generation is a self-describing snapshot of the managed set:
#
#   <gen>/tree/          verbatim copy, permissions preserved
#   <gen>/manifest.tsv   type, mode, sha256, and path for every captured entry
#   <gen>/meta.env       when it was taken, by what, and against which commit
#   <gen>/VERIFIED       written only after the snapshot is read back
#
# Rollback consumes exactly these files; nothing else is required to restore.

rp_generation_new() {
    local stamp
    stamp=$(date +%Y%m%d-%H%M%S)
    printf '%s/%s\n' "$RP_GENERATIONS" "$stamp"
}

# rp_generation_capture <gen-dir> [label]
rp_generation_capture() {
    local gen=$1 label=${2:-manual} path abs type mode sum
    mkdir -p -- "$gen/tree"

    : >"$gen/manifest.tsv"
    while IFS= read -r path; do
        [[ -n $path ]] || continue
        abs="$HOME/$path"
        # -e follows symlinks and would miss a dangling one; -L catches those.
        [[ -e $abs || -L $abs ]] || continue

        mkdir -p -- "$gen/tree/$(dirname -- "$path")"
        if [[ -L $abs ]]; then
            type=symlink
            mode=777
            sum=$(readlink -- "$abs")
            cp -P -- "$abs" "$gen/tree/$path"
        elif [[ -d $abs ]]; then
            type=dir
            mode=$(stat -c%a -- "$abs")
            sum=-
            cp -a -- "$abs" "$gen/tree/$path"
        else
            type='file'
            mode=$(stat -c%a -- "$abs")
            sum=$(rp_sha256 "$abs")
            cp -p -- "$abs" "$gen/tree/$path"
        fi
        printf '%s\t%s\t%s\t%s\n' "$type" "$mode" "$sum" "$path" >>"$gen/manifest.tsv"
    done < <(rp_managed_paths)

    # The managed set is recorded with the snapshot. Restore uses this list,
    # not today's, to decide what to remove — otherwise adding a path to the
    # managed set retroactively teaches every older generation to delete it,
    # and rolling back to a pre-change backup silently takes out a file that
    # backup never claimed to cover.
    rp_managed_paths >"$gen/managed.txt"

    {
        printf 'RP_GEN_CREATED=%s\n' "$(date -Is)"
        printf 'RP_GEN_LABEL=%s\n' "$label"
        printf 'RP_GEN_HOST=%s\n' "$(hostname)"
        printf 'RP_GEN_USER=%s\n' "$USER"
        printf 'RP_GEN_REPO=%s\n' "$RP_ROOT"
        printf 'RP_GEN_COMMIT=%s\n' "$(git -C "$RP_ROOT" rev-parse --short HEAD 2>/dev/null || echo none)"
        printf 'RP_GEN_ENTRIES=%s\n' "$(wc -l <"$gen/manifest.tsv")"
    } >"$gen/meta.env"
}

# rp_generation_verify <gen-dir>
#
# Reads the snapshot back and re-hashes it. A backup that has not been read
# is not a backup, so this must pass before the installer changes anything
# (SPEC §29.1.5).
rp_generation_verify() {
    local gen=$1 type mode sum path bad=0 got
    [[ -f $gen/manifest.tsv ]] || {
        rp_err "generation $gen has no manifest"
        return 1
    }
    while IFS=$'\t' read -r type mode sum path; do
        case $type in
        file)
            got=$(rp_sha256 "$gen/tree/$path" 2>/dev/null) || {
                rp_err "unreadable in backup: $path"
                bad=1
                continue
            }
            [[ $got == "$sum" ]] || {
                rp_err "checksum mismatch in backup: $path"
                bad=1
            }
            ;;
        symlink)
            [[ -L $gen/tree/$path ]] || {
                rp_err "missing symlink in backup: $path"
                bad=1
            }
            ;;
        dir)
            [[ -d $gen/tree/$path ]] || {
                rp_err "missing directory in backup: $path"
                bad=1
            }
            ;;
        esac
    done <"$gen/manifest.tsv"
    ((bad == 0)) || return 1
    date -Is >"$gen/VERIFIED"
}

rp_generation_latest_verified() {
    local gen
    for gen in $(find "$RP_GENERATIONS" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -r); do
        [[ -f $gen/VERIFIED ]] && {
            printf '%s\n' "$gen"
            return 0
        }
    done
    return 1
}

rp_generation_list() {
    local gen created label entries verified
    [[ -d $RP_GENERATIONS ]] || return 0
    for gen in $(find "$RP_GENERATIONS" -mindepth 1 -maxdepth 1 -type d | sort); do
        # Cleared each iteration so a generation with a truncated meta.env
        # cannot silently inherit the previous generation's fields.
        unset RP_GEN_CREATED RP_GEN_LABEL RP_GEN_ENTRIES
        # shellcheck disable=SC1091  # generated at capture time, not in repo
        [[ -f $gen/meta.env ]] && . "$gen/meta.env"
        created=${RP_GEN_CREATED:-?} label=${RP_GEN_LABEL:-?} entries=${RP_GEN_ENTRIES:-?}
        verified=$([[ -f $gen/VERIFIED ]] && echo verified || echo UNVERIFIED)
        printf '%s  %s  %s  %s entries  %s\n' \
            "$(basename -- "$gen")" "$created" "$label" "$entries" "$verified"
    done
}

# rp_generation_restore <gen-dir>
#
# Restores files, symlinks, and permissions. Managed paths that did not exist
# when the generation was taken are removed again, so a rollback returns the
# home directory to its recorded shape rather than merely overwriting.
#
# Atuin's database lives outside the managed set and is never touched here
# (SPEC §29.4).
rp_generation_restore() {
    local gen=$1 type mode sum path abs restored=0 removed=0
    [[ -f $gen/manifest.tsv ]] || {
        rp_err "generation $gen has no manifest"
        return 1
    }

    # Paths the generation captured; everything else managed gets removed.
    local -A captured=()
    while IFS=$'\t' read -r type mode sum path; do
        captured[$path]=$type
    done <"$gen/manifest.tsv"

    # Older generations predate managed.txt; for those, fall back to the
    # manifest itself, which removes nothing that was not captured.
    local managed_src
    if [[ -f $gen/managed.txt ]]; then
        managed_src=$(cat "$gen/managed.txt")
    else
        managed_src=$(cut -f4 "$gen/manifest.tsv")
    fi

    while IFS= read -r path; do
        [[ -n $path ]] || continue
        [[ -n ${captured[$path]:-} ]] && continue
        abs="$HOME/$path"
        [[ -e $abs || -L $abs ]] || continue
        rm -rf -- "$abs"
        removed=$((removed + 1))
    done <<<"$managed_src"

    while IFS=$'\t' read -r type mode sum path; do
        abs="$HOME/$path"
        mkdir -p -- "$(dirname -- "$abs")"
        rm -rf -- "$abs"
        case $type in
        symlink) cp -P -- "$gen/tree/$path" "$abs" ;;
        dir)
            cp -a -- "$gen/tree/$path" "$abs"
            chmod "$mode" -- "$abs"
            ;;
        file)
            cp -p -- "$gen/tree/$path" "$abs"
            chmod "$mode" -- "$abs"
            ;;
        esac
        restored=$((restored + 1))
    done <"$gen/manifest.tsv"

    rp_ok "restored $restored entries, removed $removed added entries"
}

# ---------------------------------------------------------------------------
# Change summary
# ---------------------------------------------------------------------------

# rp_plan_line <src> <rel-dest> — classify one pending file deployment.
# Printed before anything is written so the operator sees the real diff
# footprint rather than a promise (SPEC §29.1.6).
rp_plan_line() {
    local src=$1 rel=$2 dest="$HOME/$2"
    if [[ ! -e $dest ]]; then
        printf '  %-6s %s\n' "new" "$rel"
    elif rp_same_content "$src" "$dest"; then
        printf '  %-6s %s\n' "same" "$rel"
    else
        printf '  %-6s %s\n' "CHANGE" "$rel"
    fi
}

# rp_require <cmd...> — fail fast with one message listing everything missing.
rp_require() {
    local cmd missing=()
    for cmd in "$@"; do
        command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
    done
    ((${#missing[@]} == 0)) || rp_die "missing required commands: ${missing[*]}"
}

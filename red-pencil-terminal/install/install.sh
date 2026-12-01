#!/usr/bin/env bash
# install.sh — preflight, verified backup, atomic deploy.
#
#   install/install.sh              full install
#   install/install.sh --dry-run    print the change summary, write nothing
#   install/install.sh --config-only
#                                   redeploy configuration, skip downloads
#
# Idempotent and non-destructive by default (SPEC §28.1). It never calls chsh
# (SPEC §29.3) and never partially replaces a file (SPEC §29.2).

set -euo pipefail

# shellcheck source=install/lib.sh
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

DRY_RUN=0
CONFIG_ONLY=0
for arg in "$@"; do
    case $arg in
    --dry-run) DRY_RUN=1 ;;
    --config-only) CONFIG_ONLY=1 ;;
    -h | --help)
        sed -n '2,12p' "$0"
        exit 0
        ;;
    *) rp_die "unknown option: $arg" ;;
    esac
done

# ---------------------------------------------------------------------------
# Preflight (SPEC §29.1)
# ---------------------------------------------------------------------------

rp_info "Red Pencil Terminal — preflight"

rp_require bash sha256sum find cp stat mktemp

bash_version=${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]}
if ((BASH_VERSINFO[0] < 5 || (BASH_VERSINFO[0] == 5 && BASH_VERSINFO[1] < 2))); then
    rp_die "bash $bash_version is below the required 5.2"
fi

fedora_version=$(sed -n 's/^VERSION_ID=//p' /etc/os-release 2>/dev/null || echo unknown)
kitty_version=$(kitty --version 2>/dev/null | awk '{print $2}' || echo absent)
session=${XDG_SESSION_TYPE:-unknown}
login_shell=$(getent passwd "$USER" | cut -d: -f7)

rp_step "fedora $fedora_version · bash $bash_version · kitty $kitty_version · $session"
rp_step "login shell $login_shell (unchanged by this installer)"

# ---------------------------------------------------------------------------
# Change summary
# ---------------------------------------------------------------------------

# Every regular file under home/ maps to the same relative path in $HOME.
# local.bash.example is the one exception: it is deployed as an example and
# must never overwrite the operator's untracked local.bash.
rp_deploy_pairs() {
    local src rel
    while IFS= read -r -d '' src; do
        rel=${src#"$RP_ROOT/home/"}
        printf '%s\t%s\n' "$src" "$rel"
    done < <(find "$RP_ROOT/home" -type f -print0 | sort -z)
}

rp_mode_for() {
    # Executables in ~/.local/bin, everything else world-readable config.
    case $1 in
    .local/bin/*) printf '0755\n' ;;
    *) printf '0644\n' ;;
    esac
}

rp_info ""
rp_info "Proposed changes"
changes=0
while IFS=$'\t' read -r src rel; do
    line=$(rp_plan_line "$src" "$rel")
    [[ $line == *CHANGE* || $line == *new* ]] && changes=$((changes + 1))
    printf '%s\n' "$line"
done < <(rp_deploy_pairs)
rp_info ""
rp_step "$changes of $(rp_deploy_pairs | wc -l) files differ from what is deployed"

if ((DRY_RUN)); then
    rp_info ""
    rp_ok "dry run — nothing written"
    exit 0
fi

# ---------------------------------------------------------------------------
# Backup (SPEC §29.1.3-29.1.5) — before anything is written
# ---------------------------------------------------------------------------

rp_info ""
rp_info "Backup"
gen=$("$RP_ROOT/install/backup.sh" install)
rp_ok "verified generation: $gen"

# ---------------------------------------------------------------------------
# Clear dangling links across the managed set
# ---------------------------------------------------------------------------

# Done as its own step, after the backup and before anything else runs. A
# symlink pointing at a deleted tree does not just break our writes: atuin
# refuses to start because mkdir on ~/.config/atuin returns EEXIST for a link
# it cannot follow, and the resulting error appears on every shell startup.
# Clearing only the paths we are about to write would leave that trap set.
rp_info ""
rp_info "Dangling links"
dangling=0
while IFS= read -r rel; do
    [[ -n $rel ]] || continue
    target="$HOME/$rel"
    if [[ -L $target && ! -e $target ]]; then
        rp_warn "removing dangling symlink $target -> $(readlink -- "$target")"
        rm -f -- "$target"
        dangling=$((dangling + 1))
    fi
done < <(rp_managed_paths)
((dangling == 0)) && rp_ok "none" || rp_ok "cleared $dangling (recorded in the backup above)"

# ---------------------------------------------------------------------------
# Components
# ---------------------------------------------------------------------------

if ((CONFIG_ONLY == 0)); then
    rp_info ""
    rp_info "Components"
    "$RP_ROOT/install/components.sh"
fi

# ---------------------------------------------------------------------------
# Deploy (SPEC §29.2)
# ---------------------------------------------------------------------------

rp_info ""
rp_info "Deploy"
deployed=0
skipped=0
while IFS=$'\t' read -r src rel; do
    dest="$HOME/$rel"

    if [[ $rel == .config/bash/local.bash.example ]]; then
        # Seed local.bash once; never touch it again.
        if [[ ! -e $HOME/.config/bash/local.bash ]]; then
            rp_atomic_install 0600 "$src" "$HOME/.config/bash/local.bash"
            rp_step "seeded .config/bash/local.bash"
        fi
    fi

    if rp_same_content "$src" "$dest"; then
        skipped=$((skipped + 1))
        continue
    fi
    rp_atomic_install "$(rp_mode_for "$rel")" "$src" "$dest"
    deployed=$((deployed + 1))
done < <(rp_deploy_pairs)

rp_ok "$deployed written, $skipped already current"

# Point the deployed termctl back at this checkout so `termctl update` and
# `termctl rollback` work from anywhere without the operator remembering the
# path.
mkdir -p -- "$RP_STATE"
printf '%s\n' "$RP_ROOT" >"$RP_STATE/repo"

# Private files hold provider tokens and machine-local settings (SPEC §26.4).
[[ -e $HOME/.config/bash/local.bash ]] && chmod 0600 "$HOME/.config/bash/local.bash"
[[ -d $HOME/.config/terminal ]] && chmod 0755 "$HOME/.config/terminal"

# ---------------------------------------------------------------------------
# Caches
# ---------------------------------------------------------------------------

rp_info ""
rp_info "Init cache"
if [[ -x $HOME/.local/bin/termctl ]]; then
    "$HOME/.local/bin/termctl" cache rebuild
else
    "$RP_ROOT/home/.local/bin/termctl" cache rebuild
fi

# ---------------------------------------------------------------------------
# Desktop (Dolphin)
# ---------------------------------------------------------------------------

rp_info ""
rp_info "Desktop"

# Kvantum needs the SVG that draws the widgets, and it needs it in this
# palette. Kvantum paints toolbars, docks, headers and tabs from that file
# rather than from the colour scheme, so a stock copy leaves those surfaces
# in the source theme's colours however carefully kdeglobals is written --
# which is exactly how this theme spent a while with a blue-grey toolbar
# above a warm file view.
#
# It is recoloured from the stock KvArcDark at deploy time rather than
# vendored: this project recoloured a theme, it did not draw one, and a 100 KB
# SVG in the repository would be someone else's artwork with our name on it.
kv_src=/usr/share/Kvantum/KvArcDark/KvArcDark.svg
kv_dst="$HOME/.config/Kvantum/RedPencil/RedPencil.svg"
if [[ -r $kv_src ]]; then
    kv_tmp=$(mktemp) || rp_die "cannot stage the Kvantum artwork"
    if "$RP_ROOT/tools/gen-kvantum-svg.py" --source "$kv_src" "$kv_tmp" >/dev/null; then
        if [[ ! -e $kv_dst ]] || ! cmp -s "$kv_tmp" "$kv_dst"; then
            mkdir -p -- "$(dirname -- "$kv_dst")"
            rp_atomic_install 0644 "$kv_tmp" "$kv_dst"
            rp_ok "recoloured Kvantum artwork from KvArcDark"
        else
            rp_ok "Kvantum artwork current"
        fi
    else
        rp_warn "could not recolour the Kvantum artwork; leaving it as it is"
    fi
    rm -f -- "$kv_tmp"
else
    rp_warn "Kvantum is not installed; Dolphin chrome will stay light (dnf install kvantum)"
fi

# environment.d is read at LOGIN and nowhere else, so writing the Qt variables
# there and stopping leaves the current session without them until the user
# happens to log out. That is not a cosmetic delay: kdeglobals still names
# kvantum as the widget style, so KF6 loads the style and paints the chrome
# warm, while Qt — with no platform theme — builds the DEFAULT LIGHT palette
# underneath it. The result is a warm window with white alternating rows,
# near-black text in the tree panels, and stock Breeze blue on anything that
# reads the accent. It looks like a half-finished theme rather than a missing
# variable, which is what makes it worth pushing them in here.
#
# Both targets are needed: systemd for user services, the D-Bus activation
# environment for anything started by activation. Neither reaches a process
# the compositor already spawned, so a running Dolphin still has to be
# restarted — but the next one launched is correct without a logout.
qt_env=(QT_QPA_PLATFORMTHEME KDE_SESSION_VERSION QT_STYLE_OVERRIDE)
qt_assign=()
while IFS= read -r line; do
    for name in "${qt_env[@]}"; do
        [[ $line == "$name="* ]] && qt_assign+=("$line")
    done
done <"$RP_ROOT/home/.config/environment.d/50-red-pencil-qt.conf"

if ((${#qt_assign[@]} == 0)); then
    rp_warn "no Qt variables found in 50-red-pencil-qt.conf"
elif ! command -v systemctl >/dev/null 2>&1; then
    rp_warn "no systemctl; Qt variables apply at next login only"
else
    systemctl --user set-environment "${qt_assign[@]}" 2>/dev/null || true
    if command -v dbus-update-activation-environment >/dev/null 2>&1; then
        dbus-update-activation-environment --systemd "${qt_env[@]}" 2>/dev/null || true
    fi
    rp_ok "Qt theme variables live in this session (${#qt_assign[@]} set)"
fi

# The session import above cannot reach a process the compositor already
# spawned, and a compositor started before these variables existed hands its
# own environment to everything launched from a keybinding. So Dolphin also
# gets a desktop file that carries the variables itself.
#
# It is generated from the system one rather than vendored, for the same
# reason as the Kvantum artwork: the upstream file has several actions and a
# translated name per locale, and a stale copy of all that is worse than none.
# Every Exec= line is prefixed with rp-qt-env, which reads the variables from
# environment.d — so this override cannot drift from the file that defines it.
#
# Harmless after a login, where the variables are already in the environment
# and rp-qt-env re-sets them to the same values.
dolphin_src=/usr/share/applications/org.kde.dolphin.desktop
dolphin_dst="$HOME/.local/share/applications/org.kde.dolphin.desktop"
if [[ -r $dolphin_src ]]; then
    dolphin_tmp=$(mktemp) || rp_die "cannot stage the Dolphin desktop file"
    # ABSOLUTE path, not a bare name. A desktop file is executed by whatever
    # launcher the user has, and that launcher inherits the compositor's PATH
    # — which on a session started before 20-local-bin-path.conf existed is
    # exactly /usr/local/bin:/usr/bin. A bare `rp-qt-env` is then not found
    # and the launch fails silently, with no window and no error anywhere.
    sed -E "s|^Exec=(.*)\$|Exec=$HOME/.local/bin/rp-qt-env \1|" \
        "$dolphin_src" >"$dolphin_tmp"
    if [[ ! -e $dolphin_dst ]] || ! cmp -s "$dolphin_tmp" "$dolphin_dst"; then
        mkdir -p -- "$(dirname -- "$dolphin_dst")"
        rp_atomic_install 0644 "$dolphin_tmp" "$dolphin_dst"
        rp_ok "Dolphin desktop file carries the Qt theme variables"
    else
        rp_ok "Dolphin desktop override current"
    fi
    rm -f -- "$dolphin_tmp"
    command -v update-desktop-database >/dev/null 2>&1 &&
        update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
else
    rp_warn "Dolphin is not installed; skipping its desktop override"
fi

# Chrome: the managed policy that colours the browser frame. It is the only
# route that needs no manual step — Chrome ignores --load-extension for themes
# and its profile preferences are HMAC-signed.
#
# This writes to /etc, which is OUTSIDE the backup generations. Removing it is
# a manual `sudo rm`, and `termctl doctor` says so.
if command -v google-chrome-stable >/dev/null 2>&1; then
    chrome_policy=/etc/opt/chrome/policies/managed/red-pencil.json
    if ! cmp -s "$RP_ROOT/system$chrome_policy" "$chrome_policy" 2>/dev/null; then
        if sudo -n true 2>/dev/null || [[ -w /etc/opt/chrome/policies/managed ]]; then
            sudo mkdir -p /etc/opt/chrome/policies/managed
            sudo cp "$RP_ROOT/system$chrome_policy" "$chrome_policy"
            sudo chmod 0644 "$chrome_policy"
            rp_ok "chrome policy installed (restart Chrome to see it)"
        else
            rp_warn "chrome policy needs root: sudo cp $RP_ROOT/system$chrome_policy $chrome_policy"
        fi
    else
        rp_ok "chrome policy current"
    fi
fi

# Folder icons: recoloured from breeze-dark at install time rather than
# vendored. ~9 MB of artwork this project did not draw, reproducible from a
# package that is already required.
if [[ -d /usr/share/icons/breeze-dark ]]; then
    if "$RP_ROOT/tools/gen-icons.py" >/dev/null 2>&1; then
        rp_ok "folder icons built into $HOME/.local/share/icons/RedPencil"
    else
        rp_warn "could not build the icon theme; Dolphin falls back to breeze-dark"
    fi
else
    rp_warn "breeze-icon-theme is not installed; folder icons unavailable"
fi

# A service menu without the executable bit is ignored in silence — the single
# most common reason one never appears in the context menu.
if [[ -d $HOME/.local/share/kio/servicemenus ]]; then
    chmod 0755 "$HOME"/.local/share/kio/servicemenus/*.desktop 2>/dev/null || true
    rp_ok "service menus marked executable"
fi

# The second most common reason, and a quieter one: every Exec= line above is a
# bare `rp-dolphin-action`, and Dolphin is started by systemd --user with the
# manager's PATH. uwsm prepares that PATH in a NON-INTERACTIVE shell and pushes
# it in with `set-environment`, which outranks environment.d — so ~/.local/bin
# is absent unless ~/.config/uwsm/env puts it there, and every entry then fails
# with no window, no notification and nothing in the journal.
#
# Checked rather than repaired: the file is the operator's, and a session that
# already has the right PATH must not be told it is broken.
if command -v systemctl >/dev/null 2>&1 &&
    manager_path=$(systemctl --user show-environment 2>/dev/null | sed -n 's/^PATH=//p'); then
    case ":${manager_path}:" in
    *":$HOME/.local/bin:"*)
        rp_ok "session PATH reaches ~/.local/bin; service menus resolve"
        ;;
    *)
        rp_warn "session PATH is ${manager_path:-unset} — ~/.local/bin is missing"
        rp_warn "service menus will fail silently; add it in ~/.config/uwsm/env and log in again"
        ;;
    esac
fi

# Rebuild the KDE service cache so new menus and the terminal service resolve.
if command -v kbuildsycoca6 >/dev/null 2>&1; then
    kbuildsycoca6 --noincremental >/dev/null 2>&1 &&
        rp_ok "KDE service cache rebuilt" ||
        rp_warn "kbuildsycoca6 failed; service menus may not appear until next login"
fi

# ---------------------------------------------------------------------------
# Warm ble.sh's per-terminal caches
# ---------------------------------------------------------------------------

# ble.sh builds a key-sequence and tput cache the first time it attaches under
# a given TERM, and it narrates that work on stdout. Left to happen on its own
# it lands in the operator's first shell after an install — output during
# startup, which SPEC §7.2 forbids. Doing it here moves the cost to install
# time, where progress messages are expected.
rp_info ""
rp_info "ble.sh terminal caches"
if [[ -r $HOME/.local/share/blesh/ble.sh && -x $HOME/.local/bin/rp-ptyrun ]]; then
    for term in xterm-kitty xterm-256color linux; do
        if TERM=$term "$HOME/.local/bin/rp-ptyrun" --timeout 45 --quiet \
            --wait 1 --send 'exit\r' -- bash -i >/dev/null 2>&1; then
            rp_step "warmed $term"
        else
            rp_warn "could not warm ble.sh cache for TERM=$term"
        fi
    done
else
    rp_step "ble.sh not installed; nothing to warm"
fi

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------

rp_info ""
rp_ok "installed"
rp_info ""
rp_step "verify with:  termctl doctor"
rp_step "new shell:    exec bash -l"
rp_step "undo:         install/rollback.sh"

#!/usr/bin/env bash
# components.sh — install pinned components (SPEC §5.3).
#
# Fedora packages come from dnf, which is signed and version-managed for us.
# Everything else is fetched explicitly from its pinned release, verified
# against the sha256 recorded in manifest.toml, and installed atomically.
#
# There is no `curl | sh` here and there must never be one: a piped installer
# is an unpinned remote script with write access to $HOME.

set -euo pipefail

# shellcheck source=install/lib.sh
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

MANIFEST="$RP_ROOT/manifest.toml"
STATE_RECORD="$RP_STATE/installed.tsv"

rp_require curl python3 tar unzip

# rp_manifest <component> <key> — read one pinned value.
rp_manifest() {
    python3 - "$MANIFEST" "$1" "$2" <<'PY'
import sys, tomllib
path, comp, key = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, "rb") as fh:
    data = tomllib.load(fh)
print(data.get("component", {}).get(comp, {}).get(key, ""))
PY
}

# ---------------------------------------------------------------------------
# Fedora packages
# ---------------------------------------------------------------------------

install_fedora_packages() {
    local -a wanted=() missing=()
    local pkg
    while IFS= read -r pkg; do
        pkg=${pkg%%#*}
        pkg=${pkg// /}
        [[ -n $pkg ]] && wanted+=("$pkg")
    done <"$RP_ROOT/install/packages-fedora.txt"

    for pkg in "${wanted[@]}"; do
        rpm -q --quiet "$pkg" || missing+=("$pkg")
    done

    if ((${#missing[@]} == 0)); then
        rp_ok "fedora packages: all ${#wanted[@]} present"
        return 0
    fi

    rp_step "installing ${#missing[@]} package(s): ${missing[*]}"
    sudo dnf install -y --setopt=install_weak_deps=False "${missing[@]}" >/dev/null
    rp_ok "fedora packages installed"
}

# ---------------------------------------------------------------------------
# Pinned release archives
# ---------------------------------------------------------------------------

# fetch_verified <url> <sha256> <dest-file>
fetch_verified() {
    local url=$1 want=$2 dest=$3 got
    curl -fsSL --retry 3 --retry-delay 2 -o "$dest" "$url" ||
        rp_die "download failed: $url"
    got=$(sha256sum -- "$dest" | cut -d' ' -f1)
    if [[ $got != "$want" ]]; then
        rm -f -- "$dest"
        rp_die "checksum mismatch for $url
  expected $want
  got      $got"
    fi
}

record_installed() {
    mkdir -p -- "$(dirname -- "$STATE_RECORD")"
    # Rewrite this component's row rather than appending duplicates.
    if [[ -f $STATE_RECORD ]]; then
        grep -v -- "^$1	" "$STATE_RECORD" >"$STATE_RECORD.tmp" 2>/dev/null || true
        mv -f -- "$STATE_RECORD.tmp" "$STATE_RECORD"
    fi
    printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(date -Is)" >>"$STATE_RECORD"
}

# already_at_version <component> <version> — skip work when the recorded
# install matches the pin, so re-running install costs nothing.
already_at_version() {
    [[ -f $STATE_RECORD ]] || return 1
    grep -q -- "^$1	$2	" "$STATE_RECORD"
}

install_binary_component() {
    local comp=$1 extract_hint=$2
    local repo version asset sha url tmp bin
    repo=$(rp_manifest "$comp" repo)
    version=$(rp_manifest "$comp" version)
    asset=$(rp_manifest "$comp" asset)
    sha=$(rp_manifest "$comp" sha256)
    [[ -n $repo && -n $version && -n $asset && -n $sha ]] ||
        rp_die "manifest entry for $comp is incomplete"

    bin="$HOME/.local/bin/$comp"
    if already_at_version "$comp" "$version" && [[ -x $bin ]]; then
        rp_ok "$comp $version already installed"
        return 0
    fi

    url="https://github.com/$repo/releases/download/$version/$asset"
    tmp=$(mktemp -d)
    # shellcheck disable=SC2064  # expand tmp now, on purpose
    trap "rm -rf -- '$tmp'" RETURN

    rp_step "fetching $comp $version"
    fetch_verified "$url" "$sha" "$tmp/$asset"

    tar -xzf "$tmp/$asset" -C "$tmp"
    local produced
    produced=$(find "$tmp" -type f -name "$extract_hint" -perm -u+x | head -1)
    [[ -n $produced ]] || rp_die "$comp archive did not contain an executable named $extract_hint"

    mkdir -p -- "$HOME/.local/bin"
    rp_atomic_install 0755 "$produced" "$bin"
    record_installed "$comp" "$version" "$sha"
    rp_ok "$comp $version installed"
}

install_font() {
    local repo version asset sha url tmp dest count
    repo=$(rp_manifest maple-mono-nf repo)
    version=$(rp_manifest maple-mono-nf version)
    asset=$(rp_manifest maple-mono-nf asset)
    sha=$(rp_manifest maple-mono-nf sha256)
    dest="$HOME/.local/share/fonts/MapleMono-NF"

    if already_at_version maple-mono-nf "$version" && [[ -d $dest ]]; then
        rp_ok "Maple Mono NF $version already installed"
        return 0
    fi

    url="https://github.com/$repo/releases/download/$version/$asset"
    tmp=$(mktemp -d)
    # shellcheck disable=SC2064
    trap "rm -rf -- '$tmp'" RETURN

    rp_step "fetching Maple Mono NF $version"
    fetch_verified "$url" "$sha" "$tmp/$asset"

    mkdir -p -- "$tmp/x"
    unzip -qo "$tmp/$asset" -d "$tmp/x"
    count=$(find "$tmp/x" -type f \( -name '*.ttf' -o -name '*.otf' \) | wc -l)
    ((count > 0)) || rp_die "Maple Mono NF archive contained no font files"

    # Replace wholesale so an upgrade cannot leave stale faces behind, which
    # is how a font ends up with a mismatched italic (SPEC §28.2 W18).
    rm -rf -- "$dest"
    mkdir -p -- "$dest"
    find "$tmp/x" -type f \( -name '*.ttf' -o -name '*.otf' \) -exec cp -- {} "$dest/" \;
    chmod 0644 "$dest"/*

    # A directory-scoped fc-cache updates that directory's cache but does not
    # get the family into the user's font list; the full rebuild does.
    fc-cache -f >/dev/null 2>&1 || true
    record_installed maple-mono-nf "$version" "$sha"
    rp_ok "Maple Mono NF $version installed ($count faces)"
}

check_blesh() {
    local want entry
    want=$(rp_manifest blesh version)
    entry="$HOME/.local/share/blesh/ble.sh"
    if [[ ! -r $entry ]]; then
        rp_warn "ble.sh is not installed at $entry — the shell will fall back to Readline"
        rp_warn "install it with: git clone --recursive --depth 1 --shallow-submodules https://github.com/akinomyoga/ble.sh && make -C ble.sh install PREFIX=~/.local"
        return 0
    fi
    local have
    have=$(sed -n 's/.*_ble_init_version=\([^ ]*\).*/\1/p' "$entry" | head -1)
    if [[ $have == "$want" ]]; then
        rp_ok "ble.sh $have (pinned)"
    else
        rp_warn "ble.sh $have differs from the pinned $want"
    fi
    record_installed blesh "$have" "-"
}

# ---------------------------------------------------------------------------

install_fedora_packages
check_blesh
install_binary_component starship starship
install_binary_component carapace carapace
install_binary_component mise mise
install_font

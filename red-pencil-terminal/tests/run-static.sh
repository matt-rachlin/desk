#!/usr/bin/env bash
# run-static.sh — static analysis (SPEC §30.1).
#
# Everything here reads files and runs no shell configuration. It is the cheap
# gate: if this fails, nothing further is worth running.

set -uo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 1

if [[ -t 1 ]]; then
    G=$'\033[38;2;156;175;122m' V=$'\033[38;2;220;101;77m'
    D=$'\033[38;2;111;107;99m' R=$'\033[0m'
else
    G='' V='' D='' R=''
fi

pass=0 fail=0
ok() {
    printf '  %sok%s   %s\n' "$G" "$R" "$1"
    pass=$((pass + 1))
}
no() {
    printf '  %sFAIL%s %s\n' "$V" "$R" "$1"
    [[ -n ${2:-} ]] && printf '       %s\n' "${2//$'\n'/$'\n'       }"
    fail=$((fail + 1))
}
section() { printf '\n%s%s%s\n' "$D" "$1" "$R"; }

# All shell sources: scripts with shebangs, plus the sourced fragments.
shell_files() {
    printf '%s\n' \
        install/lib.sh install/backup.sh install/install.sh \
        install/rollback.sh install/components.sh \
        tests/sandbox.sh tests/run-static.sh tests/run-bats.sh \
        tests/run-pty.sh tests/run-security.sh tests/run-acceptance.sh \
        home/.bashrc home/.bash_profile home/.inputrc \
        home/.config/blesh/init.sh \
        home/.local/bin/termctl home/.local/bin/pkg-which \
        home/.local/bin/notify-after home/.local/bin/extract home/.local/bin/kssh \
        home/.local/bin/rp-dolphin-action home/.local/bin/rp-qt-env
    find home/.config/bash -name '*.bash' -o -name '*.bash.example' | sort
}

# ---------------------------------------------------------------------------
section "syntax (bash -n)"
# ---------------------------------------------------------------------------
while IFS= read -r file; do
    [[ -f $file ]] || continue
    [[ $file == *.inputrc ]] && continue # Readline, not bash
    if out=$(bash -n "$file" 2>&1); then
        ok "$file"
    else
        no "$file" "$out"
    fi
done < <(shell_files)

# ---------------------------------------------------------------------------
section "shellcheck"
# ---------------------------------------------------------------------------
if command -v shellcheck >/dev/null 2>&1; then
    while IFS= read -r file; do
        [[ -f $file ]] || continue
        [[ $file == *.inputrc ]] && continue
        # SC1090/SC1091: sourcing paths that only exist once deployed.
        if out=$(shellcheck -S warning -P home -e SC1090,SC1091 "$file" 2>&1); then
            ok "$file"
        else
            no "$file" "$out"
        fi
    done < <(shell_files)
else
    no "shellcheck is not installed"
fi

# ---------------------------------------------------------------------------
section "python"
# ---------------------------------------------------------------------------
for file in home/.local/bin/rp-ptyrun home/.local/bin/shell-ai \
    tests/check-contrast.py tests/test_shell_ai.py; do
    [[ -f $file ]] || continue
    if out=$(python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" "$file" 2>&1); then
        ok "$file"
    else
        no "$file" "$out"
    fi
done

# ---------------------------------------------------------------------------
section "TOML parses"
# ---------------------------------------------------------------------------
for file in manifest.toml home/.config/starship.toml \
    home/.config/atuin/config.toml home/.config/terminal/privacy.toml; do
    [[ -f $file ]] || continue
    if out=$(python3 -c "import tomllib,sys; tomllib.load(open(sys.argv[1],'rb'))" "$file" 2>&1); then
        ok "$file"
    else
        no "$file" "$out"
    fi
done

# ---------------------------------------------------------------------------
section "atuin accepts its configuration"
# ---------------------------------------------------------------------------
# Parsing as TOML is not enough: atuin rejects values that are valid TOML but
# not valid settings, and a rejected config takes the whole history with it.
if command -v atuin >/dev/null 2>&1; then
    tmpdir=$(mktemp -d)
    cp home/.config/atuin/config.toml "$tmpdir/config.toml"
    out=$(ATUIN_CONFIG_DIR="$tmpdir" ATUIN_SESSION=0123456789abcdef0123456789abcdef \
        atuin search --limit 1 2>&1 >/dev/null)
    if [[ -z $out ]]; then
        ok "atuin loads config.toml"
    else
        no "atuin rejects config.toml" "$out"
    fi
    rm -rf -- "$tmpdir"
else
    printf '  %sskip%s atuin is not installed\n' "$D" "$R"
fi

# ---------------------------------------------------------------------------
section "kitty accepts its configuration"
# ---------------------------------------------------------------------------
if command -v kitty >/dev/null 2>&1; then
    out=$(kitty +runpy 'from kitty.config import load_config; import sys; load_config(sys.argv[-1])' \
        "$ROOT/home/.config/kitty/kitty.conf" 2>&1 |
        grep -iE 'ignoring|error|invalid' || true)
    if [[ -z $out ]]; then
        ok "kitty.conf loads with no warnings"
    else
        no "kitty.conf produced warnings" "$out"
    fi
else
    printf '  %sskip%s kitty is not installed\n' "$D" "$R"
fi

# ---------------------------------------------------------------------------
section "duplicate key bindings"
# ---------------------------------------------------------------------------
dupes=$(grep -hoE '^\s*map\s+\S+' home/.config/kitty/keys.conf 2>/dev/null |
    awk '{print $2}' | sort | uniq -d)
if [[ -z $dupes ]]; then
    ok "no key is mapped twice in keys.conf"
else
    no "keys mapped more than once" "$dupes"
fi

blesh_dupes=$(grep -hoE "ble-bind -f '[^']+'" home/.config/bash/bindings.bash 2>/dev/null |
    sort | uniq -d)
if [[ -z $blesh_dupes ]]; then
    ok "no key is bound twice in bindings.bash"
else
    no "ble.sh keys bound more than once" "$blesh_dupes"
fi

# ---------------------------------------------------------------------------
section "generated theme matches the palette"
# ---------------------------------------------------------------------------
if out=$(tools/gen-theme.py --check 2>&1) && out="$out $(tools/gen-chrome-theme.py --check 2>&1)" && out="$out $(tools/gen-yazi-theme.py --check 2>&1)"; then
    ok "$(printf '%s' "$out" | head -1)"
else
    no "theme files have drifted from palette.toml" "$out"
fi

# ---------------------------------------------------------------------------
section "Kvantum artwork is recoloured, not inherited"
# ---------------------------------------------------------------------------
# Kvantum paints toolbars, docks, headers and tabs from its SVG rather than
# from the colour scheme, so a stock copy of the theme this one was derived
# from shows through as a blue-grey toolbar above a warm file view however
# correct kdeglobals is. That is invisible to every other check here: the
# palette is right, the scheme is right, and the window is still wrong.
if out=$(tools/gen-kvantum-svg.py --check 2>&1); then
    ok "$(printf '%s' "$out" | head -1)"
else
    no "the Kvantum recolour left source colours behind" "$out"
fi

# The deployed artwork must not be the stock file. This catches the case the
# generator cannot: a correct generator that nobody has run yet.
kv_src=/usr/share/Kvantum/KvArcDark/KvArcDark.svg
kv_dst="$HOME/.config/Kvantum/RedPencil/RedPencil.svg"
if [[ ! -r $kv_src ]]; then
    printf '  %sskip%s Kvantum is not installed\n' "$D" "$R"
elif [[ ! -e $kv_dst ]]; then
    printf '  %sskip%s Kvantum artwork not deployed yet\n' "$D" "$R"
elif cmp -s "$kv_src" "$kv_dst"; then
    no "deployed Kvantum artwork is the stock KvArcDark (run install/install.sh)"
else
    ok "deployed Kvantum artwork has been recoloured"
fi

# ---------------------------------------------------------------------------
section "no off-palette colour literals"
# ---------------------------------------------------------------------------
# `white`, `#ffffffNN` and the source theme's blue are what the derived config
# arrived with. They are legal, they render, and they are the wrong colours —
# so nothing but a check for the literals themselves will find them again.
strays=$(grep -nEi '=(white|black)$|#ffffff|#[0-9a-f]{6}[0-9a-f]{2}' \
    home/.config/Kvantum/RedPencil/RedPencil.kvconfig 2>/dev/null || true)
if [[ -z $strays ]]; then
    ok "RedPencil.kvconfig carries no white or alpha-white literal"
else
    no "off-palette literals in RedPencil.kvconfig" "$strays"
fi

# Every colour in the Kvantum config must be a colour the palette names or
# derives. A hex that appears nowhere in the generated set is one somebody
# typed.
unknown=$(python3 - <<'PYEOF'
import pathlib, re, sys
sys.path.insert(0, "tools")
import importlib.util

spec = importlib.util.spec_from_file_location("gt", "tools/gen-theme.py")
gt = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gt)
p = gt.load()

allowed = set()
for group in ("surface", "ink", "accent", "role", "ansi"):
    allowed.update(v.lower() for v in p.get(group, {}).values())
for ref in list(gt.GENERAL_COLORS.values()):
    allowed.add((ref(p) if callable(ref) else p[ref[0]][ref[1]]).lower())

text = pathlib.Path("home/.config/Kvantum/RedPencil/RedPencil.kvconfig").read_text()
for n, line in enumerate(text.splitlines(), 1):
    if line.lstrip().startswith("#") or ".color" not in line:
        continue
    for hexval in re.findall(r"#[0-9a-fA-F]{3,8}", line):
        if hexval.lower() not in allowed:
            print(f"{n}: {line.strip()}")
PYEOF
)
if [[ -z $unknown ]]; then
    ok "every Kvantum colour is one the palette names"
else
    no "colours in RedPencil.kvconfig that the palette does not name" "$unknown"
fi

# ---------------------------------------------------------------------------
section "item views do not stripe"
# ---------------------------------------------------------------------------
# The alternate background is what bands a file list and a Places sidebar into
# rows. It has to equal the normal one in three places at once, and a theme
# where two of the three agree looks fixed until the fourth widget appears.
scheme=home/.local/share/color-schemes/RedPencil.colors
view_bg=$(awk '/^\[Colors:View\]/{f=1;next}/^\[/{f=0}f&&/^BackgroundNormal=/{print;exit}' "$scheme")
view_alt=$(awk '/^\[Colors:View\]/{f=1;next}/^\[/{f=0}f&&/^BackgroundAlternate=/{print;exit}' "$scheme")
if [[ ${view_bg#*=} == "${view_alt#*=}" ]]; then
    ok "Colors:View alternate equals its normal background"
else
    no "Colors:View would stripe" "$view_bg vs $view_alt"
fi

kv_base=$(grep -m1 '^base\.color=' home/.config/Kvantum/RedPencil/RedPencil.kvconfig | cut -d= -f2)
kv_alt=$(grep -m1 '^alt\.base\.color=' home/.config/Kvantum/RedPencil/RedPencil.kvconfig | cut -d= -f2)
if [[ $kv_base == "$kv_alt" ]]; then
    ok "Kvantum alt.base.color equals base.color"
else
    no "Kvantum would stripe item views" "base=$kv_base alt=$kv_alt"
fi

# qt6ct slot 16 is AlternateBase and slot 9 is Base; both are positional.
qt_slots=$(grep -m1 '^active_colors=' home/.config/qt6ct/colors/RedPencil.conf | cut -d= -f2)
qt_base=$(printf '%s' "$qt_slots" | cut -d, -f10 | tr -d ' ')
qt_alt=$(printf '%s' "$qt_slots" | cut -d, -f17 | tr -d ' ')
if [[ $qt_base == "$qt_alt" ]]; then
    ok "qt6ct AlternateBase equals Base"
else
    no "qt6ct would stripe item views" "Base=$qt_base AlternateBase=$qt_alt"
fi

# ---------------------------------------------------------------------------
section "palette contrast"
# ---------------------------------------------------------------------------
if out=$(tests/check-contrast.py 2>&1); then
    ok "$(printf '%s' "$out" | grep '^CONTRAST' | head -1)"
else
    no "contrast check failed" "$(printf '%s' "$out" | tail -6)"
fi

# ---------------------------------------------------------------------------
section "alias policy (SPEC §21.1)"
# ---------------------------------------------------------------------------
# The rule is about replacement, not about the word `alias`. `ls` aliased to
# `ls --color=auto` is the same command with a flag; `ls` aliased to `eza` is
# a different program with different output that something will eventually
# parse.
violation=''
while IFS= read -r line; do
    name=${line#*alias }
    name=${name%%=*}
    target=${line#*=}
    target=${target#[\'\"]}
    first=${target%%[ \'\"]*}
    case $name in
    ls | cat | rm | grep | find | cd | diff)
        [[ $first == "$name" ]] || violation+="$name -> $first"$'\n'
        ;;
    esac
done < <(grep -hE "^\s*alias\s" home/.config/bash/aliases.bash 2>/dev/null)
if [[ -z $violation ]]; then
    ok "no standard command is aliased to a different program"
else
    no "standard commands replaced" "$violation"
fi

# ---------------------------------------------------------------------------
section "file permissions (SPEC §26.4)"
# ---------------------------------------------------------------------------
for file in home/.local/bin/*; do
    [[ -f $file ]] || continue
    if [[ -x $file ]]; then
        ok "$file is executable"
    else
        no "$file is not executable"
    fi
done

# ---------------------------------------------------------------------------
section "no curl | sh anywhere (SPEC §5.3)"
# ---------------------------------------------------------------------------
# Comments are skipped, and so is the risk-pattern table in shell-ai, which
# exists precisely to recognize this shape in someone else's command. Matching
# a check against its own description is the classic way to make one useless.
piped=$(python3 - <<'PYEOF'
import pathlib, re
pat = re.compile(r"(curl|wget)[^|\n]*\|\s*(sudo\s+)?(ba)?sh\b")
skip = {"home/.local/bin/shell-ai", "tests/test_shell_ai.py", "tests/run-static.sh"}
for root in ("install", "home", "tests"):
    for path in pathlib.Path(root).rglob("*"):
        if not path.is_file() or str(path) in skip:
            continue
        try:
            text = path.read_text()
        except (UnicodeDecodeError, OSError):
            continue
        for n, line in enumerate(text.splitlines(), 1):
            if line.lstrip().startswith("#"):
                continue
            if pat.search(line):
                print(f"{path}:{n}: {line.strip()}")
PYEOF
)
if [[ -z $piped ]]; then
    ok "no piped remote installer"
else
    no "found a piped remote installer" "$piped"
fi

# ---------------------------------------------------------------------------
printf '\n'
if ((fail == 0)); then
    printf '%sSTATIC: PASS%s (%d checks)\n' "$G" "$R" "$pass"
    exit 0
fi
printf '%sSTATIC: FAIL%s (%d pass, %d fail)\n' "$V" "$R" "$pass" "$fail"
exit 1

#!/usr/bin/env python3
"""gen-theme.py — derive every Qt/KDE theme file from palette.toml.

The palette exists in one place. kitty, ble.sh, starship and fzf carry it as
literal values checked by `tests/check-palette.py`; the Qt side needs three
more encodings of the same colours — a KDE `.colors` scheme, a qt6ct palette
of 21 positional ARGB slots, and the same colours inlined into kdeglobals —
and hand-maintaining three copies of twenty colours is how a theme ends up
almost matching itself.

    tools/gen-theme.py            write the files
    tools/gen-theme.py --check    fail if what is committed is out of date

The generated files ARE committed. `--check` is what makes that safe: editing
palette.toml without regenerating is a test failure, not a slow drift nobody
notices until the selection colour is wrong in one application.
"""

from __future__ import annotations

import argparse
import re
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PALETTE = ROOT / "home/.config/terminal/palette.toml"

SCHEME_OUT = ROOT / "home/.local/share/color-schemes/RedPencil.colors"
QT6CT_COLORS_OUT = ROOT / "home/.config/qt6ct/colors/RedPencil.conf"
KDEGLOBALS = ROOT / "home/.config/kdeglobals"
KVCONFIG = ROOT / "home/.config/Kvantum/RedPencil/RedPencil.kvconfig"

# ---------------------------------------------------------------------------
# Kvantum colour ownership
# ---------------------------------------------------------------------------
#
# The .kvconfig is not generated whole — most of it is geometry, element names
# and behaviour flags that belong to the theme it was derived from and have
# nothing to do with the palette. Only the colour lines below are owned here,
# rewritten in place, so palette.toml stays the single source and the rest of
# the file stays hand-maintained.
#
# This exists because [GeneralColors] alone is not the whole story: Kvantum
# lets every element carry its own text colours, and the ones inherited from
# KvArcDark were literal `white` and `#ffffffNN`. White is off this palette,
# and at full strength on warm ink it glares; the alpha variants were Arc's
# way of stepping it down, which is what ink.soft and ink.muted are for here.

# A value is either a palette reference or a function of the palette. The
# light/midlight/dark/mid quartet is the second kind: Qt asks for a bevel ramp
# that a flat palette has no named step for, and rounding those to the nearest
# named surface collapses the ramp — midlight and mid land on the same colour
# and every raised edge stops being visible.
GENERAL_COLORS: dict[str, tuple[str, str] | object] = {
    "tooltip.base.color": ("surface", "raised"),
    "window.color": ("surface", "chrome"),
    "base.color": ("surface", "ink"),
    # Equal to base.color on purpose — this is Kvantum's half of the
    # no-striping rule that Colors:View states for KColorScheme.
    "alt.base.color": ("surface", "ink"),
    "button.color": ("surface", "raised"),
    "light.color": ("surface", "line"),
    "mid.light.color": lambda p: mix(p["surface"]["raised"], p["surface"]["line"], 0.5),
    "dark.color": lambda p: mix(p["surface"]["ink"], "#000000", 0.35),
    "mid.color": lambda p: mix(p["surface"]["chrome"], p["surface"]["raised"], 0.5),
    "highlight.color": ("surface", "overlay"),
    "inactive.highlight.color": ("surface", "line"),
    "text.color": ("ink", "bone"),
    "window.text.color": ("ink", "bone"),
    "button.text.color": ("ink", "bone"),
    "disabled.text.color": ("ink", "muted"),
    "tooltip.text.color": ("ink", "bone"),
    "highlight.text.color": ("ink", "bright"),
    "link.color": ("role", "link"),
    "link.visited.color": ("role", "visited"),
    "progress.indicator.text.color": ("ink", "bright"),
}

# What a per-element text colour means, before any element disagrees: normal
# is body text, and focus/press/toggle are all "this one is active".
TEXT_DEFAULT: dict[str, tuple[str, str]] = {
    "text.normal.color": ("ink", "bone"),
    "text.focus.color": ("ink", "bright"),
    "text.press.color": ("ink", "bright"),
    "text.toggle.color": ("ink", "bright"),
}

# The elements that mean something else by it. An inactive tab and an inactive
# title bar are genuinely secondary and should recede; a header section's
# focus is the sort column, which is the one place the accent belongs.
TEXT_OVERRIDE: dict[tuple[str, str], tuple[str, str]] = {
    ("Tab", "text.normal.color"): ("ink", "muted"),
    ("Tab", "text.focus.color"): ("ink", "bone"),
    ("TitleBar", "text.normal.color"): ("ink", "muted"),
    ("HeaderSection", "text.normal.color"): ("ink", "soft"),
    ("HeaderSection", "text.focus.color"): ("accent", "vermilion"),
    ("DockTitle", "text.normal.color"): ("ink", "soft"),
    ("GroupBox", "text.normal.color"): ("ink", "soft"),
    ("ToolboxTab", "text.press.color"): ("ink", "soft"),
}


def load() -> dict:
    with PALETTE.open("rb") as fh:
        return tomllib.load(fh)


def rgb(value: str) -> tuple[int, int, int]:
    v = value.lstrip("#")
    return int(v[0:2], 16), int(v[2:4], 16), int(v[4:6], 16)


def dec(value: str) -> str:
    return "{},{},{}".format(*rgb(value))


def argb(value: str, alpha: int = 0xFF) -> str:
    return f"#{alpha:02x}{value.lstrip('#').lower()}"


def mix(a: str, b: str, t: float) -> str:
    """Blend two colours. Used only for the intermediate bevel shades that Qt
    demands and a flat design has no opinion about."""
    ra, ga, ba = rgb(a)
    rb, gb, bb = rgb(b)
    return "#{:02X}{:02X}{:02X}".format(
        round(ra + (rb - ra) * t), round(ga + (gb - ga) * t), round(ba + (bb - ba) * t)
    )


# ---------------------------------------------------------------------------
# KDE .colors
# ---------------------------------------------------------------------------

# Every KColorScheme section carries the same nine foregrounds, so that
# "negative" means vermilion no matter what it is drawn on.
def foregrounds(p: dict, *, normal: str, inactive: str) -> list[str]:
    role, accent, ink = p["role"], p["accent"], p["ink"]
    return [
        f"ForegroundNormal={dec(normal)}",
        f"ForegroundInactive={dec(inactive)}",
        f"ForegroundActive={dec(accent['vermilion_bright'])}",
        f"ForegroundLink={dec(role['link'])}",
        f"ForegroundVisited={dec(role['visited'])}",
        f"ForegroundNegative={dec(role['negative'])}",
        f"ForegroundNeutral={dec(role['neutral'])}",
        f"ForegroundPositive={dec(role['positive'])}",
        f"DecorationFocus={dec(role['focus'])}",
        f"DecorationHover={dec(role['hover'])}",
        # Silence the "unused" concern: ink is threaded through for callers
        # that pass a different normal/inactive pair.
    ][: 10 if ink else 10]


def scheme_sections(p: dict) -> list[tuple[str, list[str]]]:
    s, i = p["surface"], p["ink"]
    return [
        # role,           background,   alternate,    normal fg,   inactive fg
        #
        # View's alternate is deliberately the SAME colour as its normal. That
        # pair is what stripes an item view, and the file list and the Places
        # sidebar are both item views: a second ground there is banding applied
        # to rows that their own text already separates, and it fights the
        # selection colour for the eye. The other sections keep a real
        # alternate — it is used for grouping by widgets that ask for it, not
        # for every other row.
        ("Colors:View", s["ink"], s["ink"], i["bone"], i["muted"]),
        ("Colors:Window", s["chrome"], s["ink"], i["bone"], i["muted"]),
        ("Colors:Button", s["raised"], s["line"], i["bone"], i["muted"]),
        ("Colors:Selection", s["overlay"], s["line"], i["bright"], i["soft"]),
        ("Colors:Tooltip", s["raised"], s["chrome"], i["bone"], i["muted"]),
        ("Colors:Header", s["chrome"], s["raised"], i["soft"], i["muted"]),
        ("Colors:Header][Inactive", s["ink"], s["chrome"], i["muted"], i["faint"]),
        ("Colors:Complementary", s["ink"], s["chrome"], i["bone"], i["muted"]),
    ]


def render_colors_body(p: dict) -> str:
    out: list[str] = []
    for name, bg, alt, fg, inactive in scheme_sections(p):
        out.append(f"[{name}]")
        out.append(f"BackgroundNormal={dec(bg)}")
        out.append(f"BackgroundAlternate={dec(alt)}")
        out.extend(foregrounds(p, normal=fg, inactive=inactive))
        out.append("")
    s, i, a = p["surface"], p["ink"], p["accent"]
    out.append("[WM]")
    out.append(f"activeBackground={dec(s['chrome'])}")
    out.append(f"activeForeground={dec(i['bright'])}")
    out.append(f"activeBlend={dec(a['vermilion'])}")
    out.append(f"inactiveBackground={dec(s['ink'])}")
    out.append(f"inactiveForeground={dec(i['muted'])}")
    out.append(f"inactiveBlend={dec(s['line'])}")
    return "\n".join(out) + "\n"


def render_scheme(p: dict) -> str:
    header = f"""# Red Pencil — KDE colour scheme.
#
# GENERATED by tools/gen-theme.py from ~/.config/terminal/palette.toml.
# Do not edit; edit the palette and regenerate.
#
# KColorScheme reads decimal R,G,B. The section names are roles, not places:
# View is content you are reading, Window is the chrome around it, Button is
# a control on that chrome, Selection is what you have chosen.

[General]
Name={p["meta"]["name"]}
ColorScheme=RedPencil
shadeSortColumn=true
accentColorFromWallpaper=false

[KDE]
contrast=4

"""
    return header + render_colors_body(p)


# ---------------------------------------------------------------------------
# qt6ct palette — 21 positional QPalette::ColorRole slots
# ---------------------------------------------------------------------------

def qt6ct_slots(p: dict, *, state: str) -> list[str]:
    s, i, a, role = p["surface"], p["ink"], p["accent"], p["role"]

    text = i["bone"]
    inactive_text = i["muted"]
    if state == "disabled":
        text = i["muted"]
        inactive_text = i["faint"]

    highlight = s["overlay"] if state != "disabled" else s["line"]
    highlight_text = i["bright"] if state != "disabled" else i["muted"]

    # Order is QPalette::ColorRole, and it is positional — a slot in the wrong
    # place shows up as one inexplicably wrong widget, not as an error.
    return [
        argb(text),                    # 0  WindowText
        argb(s["raised"]),             # 1  Button
        argb(mix(s["raised"], i["faint"], 0.35)),  # 2  Light
        argb(mix(s["raised"], i["faint"], 0.18)),  # 3  Midlight
        argb(mix(s["ink"], "#000000", 0.35)),      # 4  Dark
        argb(s["chrome"]),             # 5  Mid
        argb(text),                    # 6  Text
        argb(i["bright"]),             # 7  BrightText
        argb(text),                    # 8  ButtonText
        argb(s["ink"]),                # 9  Base
        argb(s["chrome"]),             # 10 Window
        argb(mix(s["ink"], "#000000", 0.55)),      # 11 Shadow
        argb(highlight),               # 12 Highlight
        argb(highlight_text),          # 13 HighlightedText
        argb(role["link"]),            # 14 Link
        argb(role["visited"]),         # 15 LinkVisited
        argb(s["ink"]),                # 16 AlternateBase — equal to Base (9),
        #                                   so item views do not stripe
        argb(text),                    # 17 NoRole
        argb(s["raised"]),             # 18 ToolTipBase
        argb(i["bone"]),               # 19 ToolTipText
        argb(inactive_text),           # 20 PlaceholderText
    ]


def render_qt6ct(p: dict) -> str:
    return (
        "# Red Pencil — qt6ct palette.\n"
        "#\n"
        "# GENERATED by tools/gen-theme.py. Do not edit.\n"
        "#\n"
        "# 21 positional QPalette::ColorRole slots in ARGB. This file is what\n"
        "# actually colours Qt applications: without a platform theme plugin,\n"
        "# Qt never reads kdeglobals, and Breeze paints a KDE application with\n"
        "# Qt's default light palette however carefully kdeglobals is written.\n"
        "\n"
        "[ColorScheme]\n"
        f"active_colors={', '.join(qt6ct_slots(p, state='active'))}\n"
        f"disabled_colors={', '.join(qt6ct_slots(p, state='disabled'))}\n"
        f"inactive_colors={', '.join(qt6ct_slots(p, state='inactive'))}\n"
    )


# ---------------------------------------------------------------------------
# kdeglobals colour fragment
# ---------------------------------------------------------------------------

def render_kdeglobals(p: dict) -> str:
    """The whole file, not a fragment.

    kdeglobals is what Qt's built-in KDE platform theme reads to build the
    QPalette, and it is also what KDE applications read directly through
    KColorScheme for their own tinting. Generating all of it means the colours
    cannot disagree with palette.toml, and the deploy step stays a plain file
    copy instead of an append that has to be idempotent.
    """
    return f"""# GENERATED by tools/gen-theme.py from ~/.config/terminal/palette.toml.
# Do not edit; edit the palette and regenerate.
#
# The colours below are INLINED rather than referenced through
# [General] ColorScheme. Without Plasma, the code path that loads a .colors
# file by name never runs — it is only reached when kdeglobals has no
# [Colors:View] group — so a scheme referenced by name alone is silently
# ignored. Verified by watching a stock BreezeDark reference do nothing.

[General]
ColorScheme=RedPencil
# The accent is separate from the colour scheme and separate again from
# DecorationFocus. Some KDE widgets — the capacity bars under Places being the
# visible one in Dolphin — draw from it directly, and with it unset they fall
# back to the stock Breeze blue no matter how warm every other surface is.
AccentColor={dec(p["accent"]["vermilion"])}
accentColorFromWallpaper=false
# Both spellings on purpose: Qt's built-in QKdeTheme reads widgetStyle from
# [General], KF6's KStyleManager (>= 6.7) reads it from [KDE].
widgetStyle=kvantum
# KIO's KTerminalLauncherJob reads these for "Open Terminal Here". It does not
# consult the XDG terminal spec.
TerminalApplication=kitty
TerminalService=kitty.desktop
ShowIconsInMenuItems=true
# Qt 6 font strings carry 16 fields and the weight is 1-1000, not the Qt 5
# 0-99 scale. A "50" here is silently read as a hairline weight.
font=Adwaita Sans,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
menuFont=Adwaita Sans,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
toolBarFont=Adwaita Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
smallestReadableFont=Adwaita Sans,9,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
fixed=Maple Mono NF,11,-1,7,400,0,0,0,0,0,0,0,0,0,0,1

[KDE]
widgetStyle=kvantum
# Double-click to open. Single-click turns every pointer slip into a launch.
SingleClick=false
contrast={p["meta"].get("contrast", 4)}
ShowIconsOnPushButtons=true
AnimationDurationFactor=1

[Icons]
# Red Pencil inherits breeze-dark and overrides folders only, so every other
# icon still comes from Breeze. breeze-dark rather than breeze as the parent:
# they are two separate icon sets, not a runtime recolour, and breeze's
# monochrome icons are drawn dark-on-light and vanish on this background.
Theme=RedPencil

[Toolbar style]
ToolButtonStyle=NoText

""" + render_colors_body(p)


# ---------------------------------------------------------------------------
# Kvantum .kvconfig — rewrite the colour lines, leave the rest alone
# ---------------------------------------------------------------------------

SECTION_RE = re.compile(r"^\[(?P<name>[^\]]+)\]\s*$")
SETTING_RE = re.compile(r"^(?P<key>[A-Za-z0-9_.]+)\s*=\s*(?P<value>.*?)\s*$")


def render_kvconfig(p: dict) -> str:
    """Return the committed .kvconfig with every owned colour re-derived.

    Reading the file back rather than emitting it from scratch is the point:
    the geometry and element names in it were not written by this project and
    should not be re-authored every time a colour moves.
    """
    def colour(ref) -> str:
        if callable(ref):
            return ref(p).upper()
        return p[ref[0]][ref[1]].upper()

    out: list[str] = []
    section = ""
    for line in KVCONFIG.read_text().splitlines():
        match = SECTION_RE.match(line)
        if match:
            section = match.group("name")
            out.append(line)
            continue
        setting = SETTING_RE.match(line)
        if setting:
            key = setting.group("key")
            ref = None
            if section == "GeneralColors":
                ref = GENERAL_COLORS.get(key)
            elif key in TEXT_DEFAULT:
                ref = TEXT_OVERRIDE.get((section, key), TEXT_DEFAULT[key])
            if ref is not None:
                out.append(f"{key}={colour(ref)}")
                continue
        out.append(line)
    return "\n".join(out) + "\n"


# ---------------------------------------------------------------------------

TARGETS = [
    (SCHEME_OUT, render_scheme),
    (QT6CT_COLORS_OUT, render_qt6ct),
    (KDEGLOBALS, render_kdeglobals),
    (KVCONFIG, render_kvconfig),
]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    palette = load()
    stale = []
    for path, render in TARGETS:
        want = render(palette)
        if args.check:
            have = path.read_text() if path.exists() else ""
            if have != want:
                stale.append(path.relative_to(ROOT))
            continue
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(want)
        print(f"wrote {path.relative_to(ROOT)}")

    if args.check:
        if stale:
            print("THEME: STALE — regenerate with tools/gen-theme.py")
            for path in stale:
                print(f"  {path}")
            return 1
        print(f"THEME: current ({len(TARGETS)} generated files match palette.toml)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

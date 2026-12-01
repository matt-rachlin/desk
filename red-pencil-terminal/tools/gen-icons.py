#!/usr/bin/env python3
"""gen-icons.py — a Red Pencil folder icon theme, derived from Breeze.

Breeze's folders are cyan-blue (#3daee9) and its sidebar icons are white.
Against warm ink the blue is the one cold thing on the screen and the white
belongs to a different theme, so both are recoloured to the palette's
vermilion.

Scope is the `places` and `devices` contexts — everything Dolphin draws in its
sidebar — plus folder icons wherever else they live. Every other icon still
comes from a parent through Inherits=, so this stays a recolour of the part
that shows rather than a fork of a five-thousand-icon set nobody will
maintain.

File-type icons come from Papirus-Dark, with breeze-dark behind it as the
fallback that supplies what Papirus lacks. Papirus is a soft dependency: if
papirus-icon-theme-dark is absent the chain simply falls through to Breeze and
the theme still works, which is why install.sh does not require it.

The built theme is NOT committed. It is ~9 MB of recoloured Breeze artwork
this project did not draw, and it is reproducible from a package that is a
hard dependency anyway, so install/install.sh builds it into ~/.local/share
the same way it seeds the Kvantum SVG.

Two different mechanisms have to be handled, because Breeze draws large and
small folders differently:

  32px and up   a `.ColorScheme-Accent` CSS class holds the blue, and the
                folder body is `fill:currentColor`
  24px and down monochrome: the body uses `.ColorScheme-Text`, the same class
                every other small icon uses for its outline

So the large ones are recoloured by changing the accent, and the small ones by
changing their text colour. Doing the second globally would turn every
monochrome icon in the theme vermilion; doing it only inside files whose name
starts with `folder` keeps it to folders.

    tools/gen-icons.py            build into home/.local/share/icons/RedPencil
    tools/gen-icons.py --check    fail if the built theme is out of date
"""

from __future__ import annotations

import argparse
import colorsys
import filecmp
import os
import re
import shutil
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PALETTE = ROOT / "home/.config/terminal/palette.toml"
SOURCE = Path("/usr/share/icons/breeze-dark")
OUT = Path(os.environ.get("RP_ICON_OUT",
           Path.home() / ".local/share/icons/RedPencil"))

# --- The second folder source ---------------------------------------------
#
# Breeze gives 90 folder types at 64px and 181 at 16px. Papirus's `red` folder
# variant gives 77, none of them at 16px -- so it is a supplement, not a
# replacement. Taking only the names Breeze lacks adds 42 types (code, github,
# gitlab, obsidian, steam, torrent, projects, backup, and the `-open` expanded
# -state variants) while losing nothing, which is why the pass below skips any
# name the Breeze pass already wrote.
#
# Papirus draws every colour variant from three tones. Substituting those three
# for the palette's vermilion is the whole recolour -- the same trick the Breeze
# pass uses on one accent, just with a triple.
PAPIRUS = Path("/usr/share/icons/Papirus")
PAPIRUS_BRIGHT, PAPIRUS_MID, PAPIRUS_SHADOW = "#e25252", "#bf4b4b", "#4f1d1d"

# Papirus ships 22..128; Red Pencil's places tree wants 16..96. Reuse the
# nearest larger source for the sizes Papirus does not draw -- these are SVGs,
# so the scale is free and a 22px glyph is already simplified for small sizes.
PAPIRUS_SIZES = {
    "22x22": ("16", "22"),
    "24x24": ("24",),
    "32x32": ("32",),
    "48x48": ("48",),
    "64x64": ("64",),
    "128x128": ("96",),
}

# Breeze's own values, replaced wherever they appear in a folder icon.
BREEZE_ACCENT = "#3daee9"
BREEZE_TEXT = "#fcfcfc"

# What gets recoloured.
#
# Whole contexts, not a name list: everything Dolphin draws in its sidebar
# comes from `places` (folders, Home, Network, Trash, Recent, tags) and
# `devices` (disks, removable media, optical, phones). Recolouring the two
# contexts wholesale is simpler and more complete than chasing icon names one
# at a time, and it means a place or device Breeze adds later is covered
# without anyone remembering to add it.
CONTEXTS = ("places", "devices")

# Plus folder icons that live outside those contexts — `folder-new` and
# `folder-open` are actions, `inode-directory` is a mimetype — so a folder
# looks the same wherever it is drawn.
PATTERNS = ("folder", "inode-directory")


def load_palette() -> dict:
    with PALETTE.open("rb") as fh:
        return tomllib.load(fh)


def recolour(svg: str, *, accent: str, small_body: str) -> str:
    """Swap Breeze's blue for vermilion, and the monochrome body with it.

    Whether ColorScheme-Text is the body or the glyph is decided by whether the
    file also defines an accent, NOT by its size:

      accent + text   the accent is the folder body and text draws the emblem
                      on top of it -- documents' page, music's note. Recolour
                      the accent only. Recolouring the text here paints the
                      emblem vermilion onto a vermilion folder and it vanishes,
                      which is exactly what used to happen to all 305 of them.
      text, no accent monochrome: text IS the body, so it becomes vermilion.

    Size is the wrong test because the two forms are not cleanly split by it --
    Breeze has 17 monochrome files at 32px and 15 emblem-bearing ones at 16-24.
    """
    out = svg.replace(BREEZE_ACCENT, accent)
    if ".ColorScheme-Accent" in svg:
        return out
    # Rewrite only the declaration, not every #fcfcfc in the file, so
    # highlights and shadows keep their relationship to the shape.
    return re.sub(
        r"(\.ColorScheme-Text\s*\{\s*color:\s*)" + re.escape(BREEZE_TEXT),
        r"\g<1>" + small_body,
        out,
    )


def _lightness(hex_colour: str) -> float:
    h = hex_colour.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return colorsys.rgb_to_hls(r, g, b)[1]


def papirus_shadow(accent: str) -> str:
    """Vermilion darkened by the ratio Papirus uses between its own tones.

    Papirus's shadow is not a fixed offset, it is a proportion of the body
    tone. Deriving it rather than hard-coding one keeps the folders correct if
    the palette's vermilion is ever retuned, and matches Papirus's own depth.
    """
    ratio = _lightness(PAPIRUS_SHADOW) / _lightness(PAPIRUS_MID)
    h = accent.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
    hue, light, sat = colorsys.rgb_to_hls(r, g, b)
    r, g, b = colorsys.hls_to_rgb(hue, light * ratio, sat)
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(c * 255))) for c in (r, g, b))


def add_papirus_folders(dest: Path, palette: dict, directories: list[str]) -> int:
    """Fill in the folder types Breeze does not draw, recoloured to vermilion.

    Additive by construction: a name the Breeze pass already wrote is left
    alone, so this can only widen coverage. Names in neither source still
    resolve, because KDE strips the trailing segment and finds this theme's
    plain `folder` before it ever consults Papirus -- which is what keeps a
    blue folder from leaking in.
    """
    if not PAPIRUS.is_dir():
        return 0

    swap = {
        PAPIRUS_BRIGHT: palette["accent"]["vermilion_bright"],
        PAPIRUS_MID: palette["accent"]["vermilion"],
        PAPIRUS_SHADOW: papirus_shadow(palette["accent"]["vermilion"]),
    }
    prefix = "folder-red-"
    count = 0

    for srcname, sizes in PAPIRUS_SIZES.items():
        srcdir = PAPIRUS / srcname / "places"
        if not srcdir.is_dir():
            continue
        for src in sorted(srcdir.glob(f"{prefix}*.svg")):
            # read_text() resolves symlinks, and Papirus uses them heavily;
            # writing real files keeps the link targets from dangling once the
            # `-red-` infix is dropped from the name.
            try:
                svg = src.read_text()
            except (OSError, UnicodeDecodeError):
                continue
            for old, new in swap.items():
                svg = re.sub(re.escape(old), new, svg, flags=re.IGNORECASE)
            name = "folder-" + src.name[len(prefix):]

            for size in sizes:
                rel = f"places/{size}"
                target = dest / rel
                target.mkdir(parents=True, exist_ok=True)
                if rel not in directories:
                    directories.append(rel)
                dst = target / name
                if dst.is_symlink() or dst.exists():
                    continue
                dst.write_text(svg)
                count += 1
    return count


def wanted(name: str, group: str) -> bool:
    if not name.endswith(".svg"):
        return False
    if group in CONTEXTS:
        return True
    return any(name.startswith(p) for p in PATTERNS)


def build(dest: Path, palette: dict) -> int:
    accent = palette["accent"]["vermilion"]
    # Small folders are outlines rather than filled shapes, so the same
    # vermilion at full strength reads heavier than it does on a large icon.
    # The brighter tone compensates and keeps them legible at 16px.
    small = palette["accent"]["vermilion_bright"]

    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)

    directories: list[str] = []
    count = 0

    for group in sorted(SOURCE.iterdir()):
        if not group.is_dir():
            continue
        for sizedir in sorted(group.iterdir()):
            if not sizedir.is_dir():
                continue
            names = [n for n in sorted(os.listdir(sizedir)) if wanted(n, group.name)]
            if not names:
                continue
            rel = f"{group.name}/{sizedir.name}"
            target = dest / rel
            target.mkdir(parents=True, exist_ok=True)
            directories.append(rel)

            for name in names:
                src = sizedir / name
                if src.is_symlink():
                    # Preserve the link rather than duplicating the file: Breeze
                    # uses them heavily (386 of 870 folder icons), and copying
                    # them would quadruple the theme for no benefit.
                    link = os.readlink(src)
                    dst = target / name
                    if dst.exists() or dst.is_symlink():
                        dst.unlink()
                    dst.symlink_to(link)
                    count += 1
                    continue
                try:
                    svg = src.read_text()
                except (OSError, UnicodeDecodeError):
                    continue
                (target / name).write_text(
                    recolour(svg, accent=accent, small_body=small)
                )
                count += 1

    count += add_papirus_folders(dest, palette, directories)

    (dest / "index.theme").write_text(index_theme(directories))
    return count


def index_theme(directories: list[str]) -> str:
    lines = [
        "# Red Pencil folder icons.",
        "#",
        "# GENERATED by tools/gen-icons.py. Do not edit.",
        "#",
        "# Overrides folders only. Any icon this theme does not define is found",
        "# in a parent, which is why a handful of recoloured folders does not",
        "# have to become a whole icon set.",
        "#",
        "# Parents are ordered Papirus first, Breeze second. Papirus carries",
        "# 6160 mimetype icons against Breeze's 2568 and covers 167 of the 288",
        "# MIME types this box has a default application for, against Breeze's",
        "# 135 -- and it is coloured rather than monochrome, so a Dolphin",
        "# listing reads at a glance. Breeze stays in the chain behind it",
        "# because it still uniquely covers 4 of those types.",
        "",
        "[Icon Theme]",
        "Name=Red Pencil",
        "Comment=Papirus file icons and Breeze folders, recoloured vermilion",
        "Inherits=Papirus-Dark,Papirus,breeze-dark,breeze,hicolor",
        "Example=folder",
        "DisplayDepth=32",
        "",
        "Directories=" + ",".join(directories),
        "",
    ]
    for rel in directories:
        group, size = rel.split("/")
        scale = 1
        if "@" in size:
            size, scale_s = size.split("@")
            scale = int(scale_s.rstrip("x"))
        # Type=Fixed and the exact Context spelling Breeze uses. A Threshold
        # entry here made most lookups miss and fall through to the parent
        # theme, so only a couple of icons appeared recoloured — the rest
        # silently stayed blue.
        context = {"mimetypes": "MimeTypes"}.get(group, group.capitalize())
        lines += [
            f"[{rel}]",
            f"Size={size}",
            f"Context={context}",
            "Type=Fixed",
        ]
        if scale != 1:
            lines.append(f"Scale={scale}")
        lines.append("")
    return "\n".join(line for line in lines if line is not None) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    if not SOURCE.is_dir():
        print(f"gen-icons: {SOURCE} is missing (dnf install breeze-icon-theme)")
        return 1

    palette = load_palette()

    if args.check:
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            probe = Path(tmp) / "RedPencil"
            build(probe, palette)
            same = dircmp_equal(probe, OUT)
        if not same:
            print("ICONS: STALE — regenerate with tools/gen-icons.py")
            return 1
        print("ICONS: current")
        return 0

    count = build(OUT, palette)
    print(f"wrote {count} icons to {OUT}")
    return 0


def dircmp_equal(a: Path, b: Path) -> bool:
    if not b.exists():
        return False
    a_files = {p.relative_to(a) for p in a.rglob("*")}
    b_files = {p.relative_to(b) for p in b.rglob("*")}
    if a_files != b_files:
        return False
    for rel in a_files:
        pa, pb = a / rel, b / rel
        if pa.is_dir():
            continue
        if pa.is_symlink() or pb.is_symlink():
            if os.readlink(pa) != os.readlink(pb):
                return False
            continue
        if not filecmp.cmp(pa, pb, shallow=False):
            return False
    return True


if __name__ == "__main__":
    sys.exit(main())

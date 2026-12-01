#!/usr/bin/env python3
"""gen-kvantum-svg.py — recolour Kvantum's artwork from palette.toml.

Kvantum does not paint from the palette. It paints from an SVG: every toolbar,
dock, header, tab and button surface is a named element in that file, and the
colours are baked into it. Recolouring [GeneralColors] in the .kvconfig reaches
the text and the item views and nothing else, which is why a theme can be
warm everywhere the palette is consulted and still show a blue-grey toolbar.

This project recoloured a theme, it did not draw one, so the artwork is not
vendored. The stock KvArcDark.svg is read from the system at deploy time and
transformed here.

    tools/gen-kvantum-svg.py OUT.svg     write the recoloured artwork
    tools/gen-kvantum-svg.py --check     verify the mapping covers the source

The transform is a curve, not a lookup. Each colour keeps its POSITION in the
source theme's lightness ramp and is re-placed at the corresponding position
in this palette's ramp, then given the palette's hue and saturation at that
point. Two things fall out of doing it that way.

Gradients survive. The SVG is not flat fills but gradients, bevels and
one-pixel highlight strokes, and those read as depth only because their
relative luminance is what it is. Snapping every colour to the nearest palette
step would flatten each gradient into a band.

And the result is actually this palette's brightness, not Arc's. Arc Dark is a
lighter theme than Red Pencil — its window ground sits at L=0.25 against this
palette's 0.13 — so preserving lightness outright would leave a correctly-hued
toolbar that is still visibly too pale against the file view.
"""

from __future__ import annotations

import argparse
import colorsys
import re
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PALETTE = ROOT / "home/.config/terminal/palette.toml"
SOURCE = Path("/usr/share/Kvantum/KvArcDark/KvArcDark.svg")

HEX = re.compile(r"#([0-9a-fA-F]{6})\b")

# Above this saturation a colour is Arc's accent, not one of its greys. Arc's
# blue-greys sit at s≈0.12-0.20 and its blue at s≈0.71, so the gap is wide and
# the threshold is not delicate.
CHROMATIC = 0.40

# Hue bands, in degrees, for the colours that are deliberately coloured rather
# than structural.
BLUE = (170.0, 270.0)
PURPLE = (270.0, 330.0)

# What each step of the source theme's ramp is FOR, paired with the palette
# role that does the same job here. This is the whole correspondence between
# the two themes, and it is the only place Arc's own values appear.
#
# Read as: wherever KvArcDark drew a surface this dark, Red Pencil draws the
# named role. Lightness between two anchors is interpolated, so the shading
# inside a gradient is carried across rather than quantised.
ANCHORS = [
    ("#22252e", ("surface", "ink")),      # deepest ground: view body, dock
    ("#383c4a", ("surface", "chrome")),   # window and toolbar ground
    ("#404552", ("surface", "raised")),   # buttons, raised toolbar segments
    ("#505666", ("surface", "line")),     # borders, separators, handles
    ("#92959d", ("ink", "muted")),        # disabled glyphs, arrows, sort marks
    ("#d7d7d7", ("ink", "bone")),         # text drawn on that chrome
]


def load() -> dict:
    with PALETTE.open("rb") as fh:
        return tomllib.load(fh)


def to_hls(value: str) -> tuple[float, float, float]:
    v = value.lstrip("#")
    r, g, b = (int(v[i : i + 2], 16) / 255 for i in (0, 2, 4))
    h, ln, s = colorsys.rgb_to_hls(r, g, b)
    return h * 360.0, ln, s


def to_hex(hue: float, lightness: float, sat: float) -> str:
    r, g, b = colorsys.hls_to_rgb((hue % 360.0) / 360.0, lightness, sat)
    return "#{:02x}{:02x}{:02x}".format(
        round(r * 255), round(g * 255), round(b * 255)
    )


def ramp(colors: list[str]) -> list[tuple[float, float, float]]:
    """A palette ramp as (lightness, hue, saturation), sorted by lightness."""
    return sorted((ln, h, s) for h, ln, s in (to_hls(c) for c in colors))


def sample(points: list[tuple[float, float, float]], lightness: float) -> tuple[float, float]:
    """Hue and saturation of the ramp at a given lightness, interpolated.

    Interpolated rather than nearest so a gradient running across two palette
    steps comes out as a gradient rather than as two flat halves.
    """
    if lightness <= points[0][0]:
        return points[0][1], points[0][2]
    if lightness >= points[-1][0]:
        return points[-1][1], points[-1][2]
    for (l0, h0, s0), (l1, h1, s1) in zip(points, points[1:]):
        if l0 <= lightness <= l1:
            t = 0.0 if l1 == l0 else (lightness - l0) / (l1 - l0)
            # Hues are all within one turn of each other in both ramps, so a
            # plain lerp is correct and the circular case cannot arise.
            return h0 + (h1 - h0) * t, s0 + (s1 - s0) * t
    return points[-1][1], points[-1][2]


def curve(pairs: list[tuple[float, float]], value: float) -> float:
    """Piecewise-linear remap through sorted (from, to) anchors."""
    if value <= pairs[0][0]:
        # Below the first anchor, scale against pure black so the shadows
        # under a menu stay shadows instead of all collapsing to one value.
        f0, t0 = pairs[0]
        return 0.0 if f0 == 0 else value / f0 * t0
    if value >= pairs[-1][0]:
        f1, t1 = pairs[-1]
        if f1 >= 1.0:
            return t1
        return t1 + (value - f1) / (1.0 - f1) * (1.0 - t1)
    for (f0, t0), (f1, t1) in zip(pairs, pairs[1:]):
        if f0 <= value <= f1:
            t = 0.0 if f1 == f0 else (value - f0) / (f1 - f0)
            return t0 + (t1 - t0) * t
    return pairs[-1][1]


class Recolour:
    def __init__(self, p: dict) -> None:
        s, i, a = p["surface"], p["ink"], p["accent"]

        # Source lightness -> palette lightness, built from ANCHORS so that
        # editing palette.toml moves the curve with it.
        self.lightness = sorted(
            (to_hls(src)[1], to_hls(p[group][key])[1]) for src, (group, key) in ANCHORS
        )
        # The structural ramp: everything Arc draws a surface, border or
        # disabled glyph with lands somewhere on this.
        self.surface = ramp(
            [
                s["ink"],
                s["chrome"],
                s["raised"],
                s["line"],
                i["faint"],
                i["muted"],
                i["soft"],
                i["bone"],
                i["bright"],
            ]
        )
        # Arc's blue is its one accent, and this palette has exactly one too.
        self.accent = ramp([a["vermilion"], a["vermilion_bright"]])
        self.purple = ramp([p["role"]["visited"]])
        self.seen: dict[str, str] = {}

    def __call__(self, value: str) -> str:
        value = value.lower()
        if value in self.seen:
            return self.seen[value]

        hue, src_l, sat = to_hls(value)
        lightness = curve(self.lightness, src_l)

        # Pure black and pure white are shadow and highlight, not colour. Arc
        # uses them at low alpha for depth; warming them would tint every edge.
        if src_l <= 0.02 or src_l >= 0.98:
            out = value
        elif sat < CHROMATIC:
            h, s = sample(self.surface, lightness)
            out = to_hex(h, lightness, s)
        elif BLUE[0] <= hue < BLUE[1]:
            # The accent is the one thing NOT dimmed onto the surface curve:
            # vermilion has to stay vermilion at full strength, or the focus
            # ring and the active tab stop being the loudest thing on screen.
            h, s = sample(self.accent, src_l)
            out = to_hex(h, src_l, s)
        elif PURPLE[0] <= hue < PURPLE[1]:
            h, s = sample(self.purple, src_l)
            out = to_hex(h, src_l, s)
        else:
            # Arc's greens and reds are already semantic and already warm
            # enough; leaving them is better than inventing a mapping.
            out = value

        self.seen[value] = out
        return out


def transform(text: str, recolour: Recolour) -> str:
    return HEX.sub(lambda m: recolour("#" + m.group(1)), text)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("out", nargs="?", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--source", type=Path, default=SOURCE)
    args = parser.parse_args()

    if not args.source.is_file():
        # Not a failure: Kvantum may simply not be installed. install.sh warns.
        print(f"KVANTUM SVG: source not present ({args.source})")
        return 0

    recolour = Recolour(load())
    text = transform(args.source.read_text(), recolour)

    if args.check:
        # The mapping is complete when nothing blue-hued survives. A colour
        # that slipped through is the exact defect this file exists to fix,
        # and it is invisible until someone opens the file manager.
        stragglers = []
        for src, dst in sorted(recolour.seen.items()):
            hue, lightness, sat = to_hls(dst)
            if 0.02 < lightness < 0.98 and sat >= 0.02 and BLUE[0] <= hue < BLUE[1]:
                stragglers.append(f"{src} -> {dst}")
        if stragglers:
            print("KVANTUM SVG: blue survived the recolour")
            for line in stragglers:
                print(f"  {line}")
            return 1
        print(
            f"KVANTUM SVG: mapping covers {len(recolour.seen)} colours "
            f"from {args.source.name}"
        )
        return 0

    if args.out is None:
        parser.error("an output path is required unless --check is given")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(text)
    print(f"wrote {args.out} ({len(recolour.seen)} colours remapped)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

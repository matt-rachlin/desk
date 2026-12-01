#!/usr/bin/env python3
"""Contrast check for the Red Pencil palette (SPEC §30.1).

Terminal text is small, dense, and read for hours, so the interesting question
is not "does this pass a checkbox" but "which pairs are thin enough to notice
on a bad monitor". Every foreground is checked against the ink background and
against the selection background, and the report is ordered worst-first.

Thresholds are WCAG 2.1 contrast ratios:

    4.5   the normal-text bar; anything a command line shows should clear it
    3.0   the large-text bar; acceptable for decoration and borders only

Two colors are exempt by design and are reported but not failed:
`bright black`, which SPEC §15.2 declares decorative and forbids for normal
text, and `deep graphite`, which exists to draw inactive borders.
"""

from __future__ import annotations

import sys

INK = "#1E1D1A"
SELECTION = "#4A332B"

# Which backgrounds each foreground can actually appear on.
#
# Ghost text is checked against ink only, and that is a statement about
# ble.sh rather than a convenience: the suggestion is drawn past the end of
# the buffer, while the selection region lives inside it and cannot extend
# past the cursor. The two can never overlap, so scoring muted graphite
# against the selection background measures a pixel that does not exist.
INK_ONLY = {"muted graphite (ghost text)"}

# Everything the configuration paints on the ink background.
FOREGROUNDS: dict[str, str] = {
    "foreground / bone": "#E7DDCC",
    "bright bone": "#F3EBDD",
    "muted graphite (ghost text)": "#6F6B63",
    "vermilion accent": "#DC654D",
    "vermilion highlight": "#E06A4D",
    "ochre": "#C49A56",
    "ansi red": "#DC654D",
    "ansi bright red": "#E06A4D",
    "ansi green": "#80956A",
    "ansi bright green": "#9CAF7A",
    "ansi yellow": "#C49A56",
    "ansi bright yellow": "#DDB36B",
    "ansi blue": "#6F8FA3",
    "ansi bright blue": "#8BA9BA",
    "ansi magenta": "#A77D9D",
    "ansi bright magenta": "#B68DAA",
    "ansi cyan": "#6F9A94",
    "ansi bright cyan": "#89B3AC",
    "ansi white": "#D8CEC0",
    "ansi bright white": "#F3EBDD",
}

DECORATIVE = {
    "ansi bright black": "#5E5A52",
    "ansi black": "#23221F",
    "deep graphite (inactive border)": "#3B3934",
}


def srgb_to_linear(channel: float) -> float:
    return channel / 12.92 if channel <= 0.04045 else ((channel + 0.055) / 1.055) ** 2.4


def luminance(hex_color: str) -> float:
    value = hex_color.lstrip("#")
    r, g, b = (int(value[i : i + 2], 16) / 255 for i in (0, 2, 4))
    return (
        0.2126 * srgb_to_linear(r)
        + 0.7152 * srgb_to_linear(g)
        + 0.0722 * srgb_to_linear(b)
    )


def ratio(a: str, b: str) -> float:
    la, lb = luminance(a), luminance(b)
    lighter, darker = max(la, lb), min(la, lb)
    return (lighter + 0.05) / (darker + 0.05)


def main() -> int:
    failures: list[str] = []
    rows: list[tuple[float, str, str, str]] = []

    for name, color in FOREGROUNDS.items():
        rows.append((ratio(color, INK), name, color, "ink"))
        if name not in INK_ONLY:
            rows.append((ratio(color, SELECTION), name, color, "selection"))

    rows.sort()

    print(f"{'ratio':>7}  {'on':<10} {'color':<9} name")
    print("-" * 60)
    for value, name, color, ground in rows:
        flag = "" if value >= 4.5 else ("  THIN" if value >= 3.0 else "  FAIL")
        if value < 3.0:
            failures.append(f"{name} on {ground}: {value:.2f}")
        print(f"{value:7.2f}  {ground:<10} {color:<9} {name}{flag}")

    print()
    print("decorative (exempt from the normal-text bar by SPEC §15.2):")
    for name, color in DECORATIVE.items():
        print(f"{ratio(color, INK):7.2f}  {'ink':<10} {color:<9} {name}")

    print()
    if failures:
        print("CONTRAST: FAIL")
        for line in failures:
            print(f"  {line}")
        return 1
    thin = [r for r in rows if r[0] < 4.5]
    if thin:
        print(f"CONTRAST: PASS with {len(thin)} pair(s) below the 4.5 normal-text bar")
        for value, name, _, ground in thin:
            print(f"  {value:.2f}  {name} on {ground}")
    else:
        print("CONTRAST: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())

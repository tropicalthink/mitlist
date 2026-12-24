#!/usr/bin/env python3
"""Cuts the text faces down for the web build.

A browser downloads every bundled font before the app's first frame, and the
full files are half a megabyte on the wire. The web build gets cuts of them in
web/fonts/ instead (tool/finish_web_build.dart puts them in place): Latin
letters, the signs and currencies a household writes, and only the weights and
sizes the theme uses. A letter that is not in them (a Greek or Cyrillic name)
is drawn from Noto, which the engine fetches when it meets one, as it already
does for Arabic or Chinese. Phones keep the full files.

    python3 -m venv .venv && .venv/bin/pip install fonttools
    .venv/bin/python tool/subset_web_fonts.py

Run it after replacing a font in assets/fonts/ and commit web/fonts/.
"""

import io
import pathlib

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = pathlib.Path(__file__).resolve().parent.parent
FULL = ROOT / "assets/fonts"
CUT = ROOT / "web/fonts"

LATIN = [
    *range(0x0020, 0x007F),
    *range(0x00A0, 0x0250),  # Latin-1, Extended-A and -B
    *range(0x02B9, 0x02DE),  # modifier letters
    *range(0x0300, 0x0333),  # combining accents
    *range(0x1E00, 0x1F00),  # Vietnamese and other marked letters
    *range(0x2000, 0x2070),  # punctuation and the spaces dates are set with
    *range(0x2070, 0x20A0),  # superscripts
    *range(0x20A0, 0x20C1),  # currencies
    *range(0x2100, 0x2190),  # letterlike, fractions
    0x2190, 0x2191, 0x2192, 0x2193, 0x2197, 0x21A9,
    0x2212, 0x2215, 0x2248, 0x2260, 0x2264, 0x2265, 0x221E,
    0x25CF, 0x25CB, 0x2713, 0x2715, 0xFFFD,
]
MONEY = [
    *range(0x0020, 0x007F),
    *range(0x00A0, 0x0100),
    *range(0x2000, 0x2070),
    *range(0x20A0, 0x20C1),
    0x2212, 0x2192, 0x2248, 0xFFFD,
]
# What text uses without asking, and the figures MitlistTypography.figure asks
# for.
FEATURES = ["kern", "mark", "mkmk", "ccmp", "locl", "calt", "liga", "tnum"]

# file: letters, and the axes to pin or narrow (theme/typography.dart).
FONTS = {
    "InterVariable.ttf": (LATIN, {"opsz": 14, "wght": (400, 800)}),
    "SpaceGrotesk.ttf": (LATIN, {"wght": (500, 700)}),
    "JetBrainsMono.ttf": (MONEY, {"wght": (400, 800)}),
}


def main():
    CUT.mkdir(parents=True, exist_ok=True)
    for name, (letters, axes) in FONTS.items():
        font = TTFont(FULL / name)
        font = instancer.instantiateVariableFont(font, axes)
        # Written out and read back: the subsetter needs settled tables.
        settled = io.BytesIO()
        font.save(settled)
        font = TTFont(settled)
        options = subset.Options()
        options.layout_features = FEATURES
        options.hinting = False
        options.notdef_outline = True
        options.name_IDs = ["*"]
        cutter = subset.Subsetter(options)
        cutter.populate(unicodes=letters)
        cutter.subset(font)
        font.save(CUT / name)
        print(name, (FULL / name).stat().st_size, "->", (CUT / name).stat().st_size)


if __name__ == "__main__":
    main()

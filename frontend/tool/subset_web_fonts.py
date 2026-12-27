#!/usr/bin/env python3
"""Cuts the text faces down for the web build.

A browser downloads every bundled font before the app's first frame, and the
full files are half a megabyte on the wire. The web build gets cuts of them in
web/fonts/ instead (tool/finish_web_build.dart puts them in place): Latin
letters, the signs and currencies a household writes, and only the weights and
sizes the theme uses. A letter that is not in them (a Greek or Cyrillic name)
is drawn from Noto, which the engine fetches when it meets one, as it already
does for Arabic or Chinese. Phones keep the full files.

A first visit draws its list with less still, web/fonts/first/: the letters its
five languages are written with, and the icons and pictures of that one screen.
The rest of the app brings the other files (lib/first/whole_fonts.dart), and as
both are cut from the same font nothing written with the first moves then. What
has to be in them is held by test/web/first_fonts_test.dart.

    python3 -m venv .venv && .venv/bin/pip install fonttools
    .venv/bin/python tool/subset_web_fonts.py <the Flutter SDK>

Run it after replacing a font in assets/fonts/ or when that test asks for a
letter, icon or picture, and commit web/fonts/.
"""

import io
import pathlib
import re
import sys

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
FIRST_LETTERS = [
    *range(0x0020, 0x007F),
    0x00A0,
    0x202F,
    *map(ord, "ÀÁÂÄÆÇÈÉÊËÍÎÏÑÓÔÖŒÙÚÛÜàáâäæçèéêëíîïñóôöœßùúûüÿ"),
    *map(ord, "¡¿«»‘’‚“”„–—…•·°×¼½¾€£"),
]
# The title face writes only the first list's name.
FIRST_TITLES = r"coldStart(?:ListName|HouseholdName) =>\s+'([^']+)'"
# What the first list and its messages draw (names of widgets/icons.dart).
FIRST_ICONS = [
    "arrowLeft", "bell", "camera", "check", "checkCircle", "ellipsisVertical",
    "exclamationTriangle", "eye", "eyeSlash", "informationCircle", "plus",
    "removeDoneOutline", "today", "trash", "xMark",
]
# What text uses without asking, and the figures MitlistTypography.figure asks
# for.
FEATURES = ["kern", "mark", "mkmk", "ccmp", "locl", "calt", "liga", "tnum"]

# file: letters, and the axes to pin or narrow (theme/typography.dart).
FONTS = {
    "InterVariable.ttf": (LATIN, {"opsz": 14, "wght": (400, 800)}),
    "SpaceGrotesk.ttf": (LATIN, {"wght": 700}),
}


def cut(source, target, letters, axes=None):
    font = TTFont(source)
    if axes:
        font = instancer.instantiateVariableFont(font, axes)
        # Written out and read back: the subsetter needs settled tables.
        settled = io.BytesIO()
        font.save(settled)
        font = TTFont(settled)
    options = subset.Options()
    options.layout_features = FEATURES
    options.hinting = False
    options.notdef_outline = True
    options.name_IDs = ["*"] if target.parent == CUT else []
    cutter = subset.Subsetter(options)
    cutter.populate(unicodes=letters)
    cutter.subset(font)
    target.parent.mkdir(parents=True, exist_ok=True)
    font.save(target)
    print(target.relative_to(ROOT), source.stat().st_size, "->", target.stat().st_size)


def first_titles():
    words = "".join(p.read_text(encoding="utf-8") for p in (ROOT / "lib/l10n/first").glob("*.dart"))
    return {ord(c) for title in re.findall(FIRST_TITLES, words) for c in title}


def first_pictures():
    """The staples' (kStaplePictures)."""
    table = (ROOT / "lib/utils/item_glyph.dart").read_text(encoding="utf-8")
    staples = table.split("const kStaplePictures = {")[1].split("};")[0]
    return [ord(c) for word in re.findall(r"ItemGlyph\('([^']+)'", staples) for c in word]


def first_icons(flutter):
    ours = (ROOT / "lib/widgets/icons.dart").read_text(encoding="utf-8")
    theirs = (flutter / "packages/flutter/lib/src/material/icons.dart").read_text(encoding="utf-8")
    for name in FIRST_ICONS:
        icon = re.search(rf"IconData {name} =\s+Icons\.(\w+);", ours)[1]
        yield int(re.search(rf"IconData {icon} = IconData\(\s*(0x\w+)", theirs)[1], 16)


def main():
    flutter = pathlib.Path(sys.argv[1])
    for name, (letters, axes) in FONTS.items():
        cut(FULL / name, CUT / name, letters, axes)
    first = CUT / "first"
    # With the same axes, or the letters are not of exactly the same width.
    for name, letters in [("InterVariable.ttf", FIRST_LETTERS), ("SpaceGrotesk.ttf", first_titles())]:
        cut(FULL / name, first / name, letters, FONTS[name][1])
    pictures = "NotoEmoji-ItemIcons.ttf"
    cut(FULL / pictures, first / pictures, first_pictures())
    icons = "MaterialIcons-Regular.otf"
    cut(flutter / "bin/cache/artifacts/material_fonts" / icons,
        first / icons, list(first_icons(flutter)))


if __name__ == "__main__":
    main()

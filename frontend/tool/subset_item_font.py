#!/usr/bin/env python3
"""Cuts Noto Emoji down to the item pictures the app draws.

ItemIcon (lib/widgets/item_icon.dart) draws every item picture with the
bundled font assets/fonts/NotoEmoji-ItemIcons.ttf, which holds only the
pictures lib/utils/item_glyph.dart names. After adding or changing a picture
(lib/utils/item_glyph_words.dart), run this again and commit the font:

    python3 -m venv .venv && .venv/bin/pip install fonttools
    .venv/bin/python tool/subset_item_font.py

It downloads the pinned Noto Emoji release (Google Fonts, OFL-1.1, the
licence is assets/fonts/NotoEmoji-OFL.txt) into build/, checks its hash and
writes the subset. test/utils/item_glyph_font_test.dart fails when the table
names a picture the bundled font does not have.
"""

import hashlib
import pathlib
import re
import sys
import urllib.request

from fontTools import subset
from fontTools.ttLib import TTFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
TABLES = [ROOT / "lib/utils/item_glyph.dart", ROOT / "lib/utils/item_glyph_words.dart"]
OUT = ROOT / "assets/fonts/NotoEmoji-ItemIcons.ttf"

# Noto Emoji v65, static weight 400 (the weight that sits with Inter's
# regular at 16-24 px).
SOURCE_URL = (
    "https://fonts.gstatic.com/s/notoemoji/v65/"
    "bMrnmSyK7YY-MEu6aWjPDs-ar6uWaGWuob-r0jwv.ttf"
)
SOURCE_SHA256 = "988621dc5c9a75eb6144f28faae30317a8e3421b68b28740747b3d739e2326b8"
SOURCE = ROOT / "build/fonts/NotoEmoji-400-v65.ttf"


def pictures():
    """Every picture string the glyph table names, in order of first use."""
    text = "".join(t.read_text(encoding="utf-8") for t in TABLES)
    found = re.findall(r"ItemGlyph\(\s*'([^']+)'", text)
    return list(dict.fromkeys(found))


def source_font():
    if len(sys.argv) > 1:
        return pathlib.Path(sys.argv[1])
    if not SOURCE.exists():
        SOURCE.parent.mkdir(parents=True, exist_ok=True)
        with urllib.request.urlopen(SOURCE_URL) as answer:
            SOURCE.write_bytes(answer.read())
    digest = hashlib.sha256(SOURCE.read_bytes()).hexdigest()
    if digest != SOURCE_SHA256:
        sys.exit(f"{SOURCE}: unexpected sha256 {digest}")
    return SOURCE


def main():
    found = pictures()
    codepoints = sorted({ord(c) for p in found for c in p})
    src = source_font()
    cmap = TTFont(src).getBestCmap()
    missing = [hex(c) for c in codepoints if c not in cmap]
    if missing:
        sys.exit(f"Noto Emoji has no glyph for {missing}")

    options = subset.Options()
    options.layout_features = ["*"]  # ZWJ sequences (lime) are ligatures
    options.name_IDs = ["*"]  # keep the copyright and licence names
    options.name_languages = ["*"]
    options.notdef_outline = True
    options.hinting = False
    options.glyph_names = False
    options.drop_tables += ["vhea", "vmtx", "STAT"]
    font = subset.load_font(str(src), options)
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=codepoints)
    subsetter.subset(font)
    before = OUT.stat().st_size if OUT.exists() else 0
    subset.save_font(font, str(OUT), options)
    print(
        f"{len(found)} pictures, {len(codepoints)} code points: "
        f"{src.stat().st_size} bytes -> {OUT.stat().st_size} bytes "
        f"(was {before})"
    )


if __name__ == "__main__":
    main()

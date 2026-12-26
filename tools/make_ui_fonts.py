#!/usr/bin/env python3
"""Build the interface fonts in ui/fonts from the Google Fonts originals.

    pip install fonttools
    python3 tools/make_ui_fonts.py

Oxanium is copied as it is. Chiron Hei HK is 31 MB, so it is cut down to the 5401 common Traditional
Chinese characters (Big5 level 1), symbols, and every character used in the game's text, and to the
weights the game uses. Anything else, such as a rare character in a player name, falls back to the
system font. Run it again when tests/ui_font_check reports a missing character.
"""

import io
import urllib.request
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "ui/fonts"
SOURCE = "https://raw.githubusercontent.com/google/fonts/main/ofl/"
WEIGHTS = (600, 750)  # UiStyle: text and headings


def fetch(path):
    with urllib.request.urlopen(SOURCE + path) as r:
        return r.read()


def wanted_characters():
    chars = set(range(0x20, 0x7F)) | set(range(0xA0, 0x100)) | set(range(0x2190, 0x219A))
    # Big5 symbols and level 1 (the 5401 common characters)
    for hi in range(0xA1, 0xC7):
        for lo in [*range(0x40, 0x7F), *range(0xA1, 0xFF)]:
            try:
                chars.add(ord(bytes([hi, lo]).decode("big5")))
            except UnicodeDecodeError:
                pass
    for folder, pattern in (("scripts", "*.gd"), ("scenes", "*.tscn"), ("resources", "*.tres")):
        for p in (ROOT / folder).rglob(pattern):
            chars.update(map(ord, p.read_text(encoding="utf-8")))
    return chars


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "Oxanium.ttf").write_bytes(fetch("oxanium/Oxanium%5Bwght%5D.ttf"))
    (OUT / "OFL-Oxanium.txt").write_bytes(fetch("oxanium/OFL.txt"))
    (OUT / "OFL-ChironHeiHK.txt").write_bytes(fetch("chironheihk/OFL.txt"))

    options = subset.Options()
    options.layout_features = ["kern", "locl", "ccmp"]
    font = TTFont(io.BytesIO(fetch("chironheihk/ChironHeiHK%5Bwght%5D.ttf")))
    cut = subset.Subsetter(options)
    cut.populate(unicodes=wanted_characters())
    cut.subset(font)
    font = instancer.instantiateVariableFont(font, {"wght": WEIGHTS})
    font.save(OUT / "ChironHeiHK-Subset.ttf")
    for p in sorted(OUT.glob("*.ttf")):
        print(f"{p.name}  {p.stat().st_size / 1e6:.2f} MB")


if __name__ == "__main__":
    main()

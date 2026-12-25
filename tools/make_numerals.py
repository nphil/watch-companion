#!/usr/bin/env python3
"""The clock faces' numerals as outlines, from open typefaces (SIL Open Font License, Resources/Licences/Numerals-LICENSE.txt).

    python3 tools/make_numerals.py FOLDER     # needs fonttools; FOLDER holds the .ttf files of FACES, from fonts.google.com

Writes Resources/Clocks/numerals.json: for every face its numerals as paths (M L Q C Z), the middle of their ink at 0, 0, y
downwards, 100 for one em. So a clock needs no font in the app, and a numeral sits exactly where it is meant to.
"""
import json
import pathlib
import sys

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ARABIC = [str(n) for n in range(1, 13)]
FOUR = ["12", "3", "6", "9"]
ROMAN = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"]
# face: (file, weight and width, what it needs)
FACES = {
    "atelier": ("Jost.ttf", {"wght": 300}, ARABIC),
    "studio": ("Outfit.ttf", {"wght": 500}, ARABIC),
    "field": ("BigShouldersStencil.ttf", {"wght": 700, "opsz": 72}, ARABIC),
    "roma": ("BodoniModa.ttf", {"wght": 500, "opsz": 28}, ROMAN),
    "deco": ("Limelight.ttf", {}, FOUR),
    "pop": ("Fredoka.ttf", {"wght": 600, "wdth": 100}, FOUR),
    "disco": ("Monoton.ttf", {}, FOUR),
}


def kerning(font):
    """Pairs of the first pair table; enough for figures and three capitals."""
    pairs = {}
    if "GPOS" not in font:
        return pairs
    for lookup in font["GPOS"].table.LookupList.Lookup:
        for table in lookup.SubTable:
            table = getattr(table, "ExtSubTable", table)
            if table.LookupType != 2 or not table.Coverage:
                continue
            for i, first in enumerate(table.Coverage.glyphs):
                if table.Format == 1:
                    for record in table.PairSet[i].PairValueRecord:
                        pairs.setdefault((first, record.SecondGlyph), getattr(record.Value1, "XAdvance", 0) or 0)
                else:
                    row = table.Class1Record[table.ClassDef1.classDefs.get(first, 0)].Class2Record
                    for second, kind in table.ClassDef2.classDefs.items():
                        pairs.setdefault((first, second), getattr(row[kind].Value1, "XAdvance", 0) or 0)
    return pairs


def outline(font, text, pairs):
    names, glyphs, widths = font.getBestCmap(), font.getGlyphSet(), font["hmtx"]
    places, x, last = [], 0, None
    for letter in text:
        name = names[ord(letter)]
        x += pairs.get((last, name), 0)
        places.append((name, x))
        x, last = x + widths[name][0], name
    box = BoundsPen(glyphs)
    for name, at in places:
        glyphs[name].draw(TransformPen(box, (1, 0, 0, 1, at, 0)))
    left, low, right, high = box.bounds
    k = 100 / font["head"].unitsPerEm
    pen = SVGPathPen(glyphs, ntos=lambda v: f"{v:.2f}".rstrip("0").rstrip(".") or "0")
    for name, at in places:
        glyphs[name].draw(TransformPen(pen, (k, 0, 0, -k, (at - (left + right) / 2) * k, (low + high) / 2 * k)))
    return pen.getCommands()


def main(folder):
    out = {}
    for face, (file, axes, texts) in FACES.items():
        font = TTFont(folder / file)
        if axes:
            font = instancer.instantiateVariableFont(font, axes)
        pairs = kerning(font)
        out[face] = {text: outline(font, text, pairs) for text in texts}
    file = pathlib.Path(__file__).resolve().parent.parent / "Resources/Clocks/numerals.json"
    file.write_text(json.dumps(out, separators=(",", ":")) + "\n")
    print(file, file.stat().st_size, "bytes")


if __name__ == "__main__":
    main(pathlib.Path(sys.argv[1]))

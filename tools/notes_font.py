#!/usr/bin/env python3
"""Makes ui/notes.signs: the clefs, notes, rests and numbers of ui/score.gd.

    pip install fonttools
    python3 tools/notes_font.py leland.otf ui/notes.signs

Leland is the music font of MuseScore, free under the SIL Open Font License
(ui/notes.license.txt). Only the signs that are used are taken over, and the
result has a name of its own, as the license asks. The file is an ordinary
OpenType font. Its name ends in .signs because Godot converts everything whose
name ends like a font (.font is one of those endings), and what the phone app
then gets is not this file."""
import sys
from fontTools import subset
from fontTools.ttLib import TTFont

SIGNS = [0xE050, 0xE062, 0xE069] + list(range(0xE080, 0xE08A)) + [
    0xE0A2, 0xE0A3, 0xE0A4, 0xE0A9, 0xE1E7, 0xE240, 0xE241, 0xE242, 0xE243,
    0xE260, 0xE261, 0xE262, 0xE263, 0xE264, 0xE4A0, 0xE4A1, 0xE4C0, 0xE4E3,
    0xE4E4, 0xE4E5, 0xE4E6, 0xE4E7, 0xE044, 0xE883, 0xE1F1]
NOTICE = "A selection from a font Copyright (c) 2022, MuseScore BVBA (http://www.musescore.org/), renamed as its license asks."


def main():
    source, target = sys.argv[1:3]
    font = TTFont(source)
    have = font.getBestCmap()
    opts = subset.Options()
    opts.layout_features = []
    opts.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]
    opts.notdef_outline = True
    opts.hinting = False
    opts.desubroutinize = True
    opts.drop_tables += ["GSUB", "GPOS", "GDEF", "FFTM", "BASE", "MATH"]
    chosen = subset.Subsetter(opts)
    chosen.populate(unicodes=[u for u in SIGNS if u in have])
    chosen.subset(font)
    names = {1: "Sprocket Notes", 2: "Regular", 3: "Sprocket Notes 1.0", 4: "Sprocket Notes", 5: "Version 1.0", 6: "SprocketNotes", 0: NOTICE}
    for rec in list(font["name"].names):
        if rec.nameID in names:
            font["name"].setName(names[rec.nameID], rec.nameID, rec.platformID, rec.platEncID, rec.langID)
    if "CFF " in font:
        cff = font["CFF "].cff
        cff.fontNames = ["SprocketNotes"]
        top = cff.topDictIndex[0]
        top.FullName = top.FamilyName = "Sprocket Notes"
        top.Notice = NOTICE
    font.save(target)


main()

"""Offline artwork only: uv run --with fonttools==4.69.1 python build.py --art-only."""
from functools import lru_cache
from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.boundsPen import BoundsPen

import json

COUNTRY = json.loads(Path(__file__).with_name("countries.json").read_text(encoding="utf-8"))

FONT = TTFont(Path(__file__).resolve().parents[2] / "TaptionPlan/Fonts/Pretendard-Bold.otf")
GLYPHS = FONT.getGlyphSet()
CMAP = FONT.getBestCmap()


@lru_cache(None)
def outline(text, y, height, width, color, center=60):
    # Convert to paths so Xcode and raster exporters need no font at runtime.
    glyphs = [GLYPHS[CMAP[ord(ch)]] for ch in text]

    def draw(pen):
        x = 0
        for glyph in glyphs:
            glyph.draw(TransformPen(pen, (1, 0, 0, 1, x, 0)))
            x += glyph.width + 15

    box = BoundsPen(GLYPHS)
    draw(box)
    x0, y0, x1, y1 = box.bounds
    scale = min(height / (y1-y0), width / (x1-x0))
    pen = SVGPathPen(GLYPHS, ntos=lambda v: str(round(v, 1)).removesuffix(".0"))
    draw(TransformPen(pen, (scale, 0, 0, -scale, center-scale*(x0+x1)/2, y+scale*(y0+y1)/2)))
    return f'<path fill="{color}" d="{pen.getCommands()}"/>'


def plate(title, area):
    return (f'<path d="M13 80H107Q117 80 117 90V106Q117 117 106 117H14Q3 117 3 106V90Q3 80 13 80Z" fill="#263846" stroke="#FFFAEB" stroke-width="3"/>'
            '<rect x="6" y="83" width="108" height="19" rx="6" fill="#FFF9EB"/>'
            + outline(title, 92.5, 14, 100, "#162D3A")
            + outline(area, 109, 9.5, 99, "#FFF1BD"))

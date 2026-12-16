#!/usr/bin/env python3
"""Generates the Wash Bay's textures into assets/textures/ (wall and floor tiles, the wash
brush bristles, the wash bay rules sign, a past worker's note). Same rules and helpers as
make_textures.py: made from code, small, tileable, colour-reduced. Run from the repo root:

    python3 tools/make_wash_textures.py
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_textures import fbm, specks, rgb, save, font  # noqa: E402


def tiles(name, count, base, grout, seed, grime=0.25):
    """Square ceramic tiles, count x count per texture, with grout lines and grime."""
    s = 128
    yy, xx = np.mgrid[0:s, 0:s]
    cell = s // count
    gx = (xx % cell) < 2
    gy = (yy % cell) < 2
    n = fbm(s, 4, 4, seed=seed)
    # Each tile a slightly different shade, and a soft highlight near its top-left.
    tid = (yy // cell) * count + (xx // cell)
    rng = np.random.default_rng(seed + 1)
    shade = rng.uniform(0.92, 1.05, count * count)[tid]
    local = ((xx % cell) + (yy % cell)) / (2.0 * cell)
    l = shade * (1.02 - local * 0.06) * (1.0 - grime * (n - 0.3).clip(0))
    col = rgb(l, base)
    g = rgb(0.7 + n * 0.3, grout)
    col[gx | gy] = g[gx | gy]
    # Stains running down the grout, and pitting.
    pits = specks(s, 0.01, seed + 2)
    col[pits > 0] *= 0.75
    save(name, col)


def brush():
    """Wash brush bristles: vertical strands in two colours, alternating bands."""
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    n = fbm(s, 8, 3, seed=520)
    strands = (np.sin(xx * 1.7 + n * 6) * 0.5 + 0.5)
    band = ((xx // 16) % 2) == 0
    l = 0.7 + strands * 0.3
    col = np.where(band[..., None], rgb(l, (40, 110, 190)), rgb(l, (210, 60, 50)))
    save("brush", col)


def wash_sign():
    w, h = 96, 64
    img = Image.new("RGB", (w, h), (236, 232, 220))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, 15], fill=(30, 110, 120))
    f = font(10)
    for text, y, fill in [("WASH BAY", 3, (250, 245, 235)), ("BELLS AND AMBER", 20, (30, 28, 26)),
                          ("LIGHTS MEAN", 31, (30, 28, 26)), ("STAY OUT OF LANE", 44, (200, 40, 28))]:
        tw = d.textlength(text, font=f)
        d.text(((w - tw) / 2, y), text, fill=fill, font=f)
    arr = np.asarray(img).astype(float)
    n = fbm(w, 4, 3, seed=530, h=h)
    arr *= (0.82 + n[..., None] * 0.22)
    # Water stain creeping up from the bottom edge.
    stain = (np.arange(h)[:, None] > h - 14 + n[:, :] * 10)
    arr[stain] *= 0.75
    save("wash_sign", arr, levels=20)


def note_paper():
    """Lined notepad paper, a bit damp."""
    w, h = 64, 80
    yy, xx = np.mgrid[0:h, 0:w]
    n = fbm(w, 4, 3, seed=540, h=h)
    l = 0.93 + n * 0.08
    col = rgb(l, (238, 232, 205))
    lines = (yy % 8 == 0) & (yy > 10)
    col[lines] = col[lines] * np.array([0.75, 0.82, 0.95])
    col[:, 8:9] = col[:, 8:9] * np.array([1.0, 0.7, 0.7])
    # Scribble rows: dark specks along the lines.
    rng = np.random.default_rng(541)
    for row in range(14, h - 6, 8):
        end = rng.integers(30, w - 4)
        for x in range(11, end):
            if rng.random() < 0.55:
                col[row - 2 + rng.integers(0, 2), x] = (50, 50, 70)
    save("note_paper", col)


def main():
    tiles("tile_wall", 8, (214, 226, 222), (120, 132, 128), 500)
    tiles("tile_floor", 4, (92, 128, 126), (54, 64, 62), 510, grime=0.45)
    brush()
    wash_sign()
    note_paper()


if __name__ == "__main__":
    main()

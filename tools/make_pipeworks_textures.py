#!/usr/bin/env python3
"""Generates the Pipeworks' textures into assets/textures/ (pipe lagging, a boiler-room
brick, the rules sign). Same helpers as make_textures.py. Run from the repo root:

    python3 tools/make_pipeworks_textures.py
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_textures import fbm, specks, rgb, save, font  # noqa: E402


def lagging():
    """Canvas pipe lagging: cream bands with seams and brown water stains."""
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    n = fbm(s, 6, 3, seed=901)
    seam = (xx % 16) < 1
    stain = (fbm(s, 2, 3, seed=902) - 0.55).clip(0) * 2.2
    l = 0.88 + n * 0.14
    col = rgb(l, (214, 204, 176))
    col[seam] *= 0.7
    col = col * (1.0 - stain[..., None] * np.array([0.25, 0.4, 0.55]))
    save("lagging", col)


def boiler_brick():
    s = 128
    yy, xx = np.mgrid[0:s, 0:s]
    row = yy // 16
    off = (row % 2) * 16
    mortar = ((yy % 16) < 2) | (((xx + off) % 32) < 2)
    n = fbm(s, 8, 4, seed=911)
    bid = row * 8 + (xx + off) // 32
    rng = np.random.default_rng(912)
    shade = rng.uniform(0.85, 1.08, 200)[bid % 200]
    soot = (fbm(s, 2, 3, seed=913) - 0.45).clip(0) * 1.5
    l = shade * (0.85 + n * 0.2) * (1.0 - soot)
    col = rgb(l, (150, 70, 50))
    m = rgb(0.8 + n * 0.2, (120, 112, 100))
    col[mortar] = m[mortar]
    save("boiler_brick", col)


def pipe_sign():
    w, h = 96, 64
    img = Image.new("RGB", (w, h), (226, 222, 210))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, 15], fill=(150, 30, 24))
    f = font(10)
    for text, y, fill in [("PIPEWORKS", 3, (245, 235, 225)), ("IF A PIPE KNOCKS,", 19, (30, 28, 26)),
                          ("TURN ITS VALVE", 30, (30, 28, 26)), ("BEFORE IT BURSTS", 44, (170, 30, 24))]:
        tw = d.textlength(text, font=f)
        d.text(((w - tw) / 2, y), text, fill=fill, font=f)
    save("pipe_sign", np.asarray(img), levels=16)


def main():
    lagging()
    boiler_brick()
    pipe_sign()


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Generates the Staff Quarters' textures into assets/textures/ (locker fronts, linoleum,
a grey blanket, the roll-call sign, the head-count board). Same helpers as
make_textures.py. Run from the repo root:

    python3 tools/make_quarters_textures.py
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_textures import fbm, specks, rgb, save, font  # noqa: E402


def locker():
    """One locker door, 64 x 128: vents at the top and bottom, a handle, a name slot,
    chipped paint. Tinted by the alpha mask (paint shows the tint, chips don't)."""
    w, h = 64, 128
    n = fbm(w, 4, 3, seed=801, h=h)
    l = 0.82 + n * 0.16
    col = rgb(l, (255, 255, 255))
    alpha = np.full((h, w), 255.0)
    yy, xx = np.mgrid[0:h, 0:w]
    # Door edge and frame.
    edge = (xx < 2) | (xx > w - 3) | (yy < 2) | (yy > h - 3)
    col[edge] *= 0.55
    # Vents.
    for y0 in (8, 104):
        for i in range(5):
            y = y0 + i * 3
            col[y:y + 1, 14:50] *= 0.25
    # Handle and lock.
    col[56:72, 50:54] = (60, 60, 60)
    alpha[56:72, 50:54] = 0
    # Name slot.
    col[30:38, 18:46] = (220, 214, 196)
    alpha[30:38, 18:46] = 0
    # Chips: bare metal, untinted.
    chips = specks(w, 0.01, 802, h=h) > 0
    col[chips] = (150, 150, 145)
    alpha[chips] = 0
    alpha[edge] = 120
    save("locker", col, alpha)


def linoleum():
    s = 128
    yy, xx = np.mgrid[0:s, 0:s]
    n = fbm(s, 6, 4, seed=811)
    fleck = specks(s, 0.03, 812)
    tile = ((xx % 64) < 1) | ((yy % 64) < 1)
    l = 0.88 + n * 0.12
    col = rgb(l, (150, 160, 142))
    col[fleck > 0] *= 1.15
    col[tile] *= 0.7
    scuff = (fbm(s, 2, 3, seed=813) - 0.58).clip(0) * 2.0
    col = col * (1.0 - scuff[..., None] * 0.35)
    save("linoleum", col)


def blanket():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    n = fbm(s, 8, 3, seed=821)
    weave = ((xx + yy) % 2) * 0.05
    stripe = ((yy // 8) % 4 == 0) * -0.12
    l = 0.8 + n * 0.2 - weave + stripe
    save("blanket", rgb(l, (120, 124, 128)))


def roll_call_sign():
    w, h = 96, 64
    img = Image.new("RGB", (w, h), (232, 236, 228))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, 15], fill=(40, 90, 60))
    f = font(10)
    for text, y, fill in [("ROLL CALL", 3, (240, 245, 235)), ("ON THE WHISTLE", 19, (30, 28, 26)),
                          ("STAND ON A NUMBER", 30, (30, 28, 26)), ("DO NOT MOVE", 44, (180, 30, 24))]:
        tw = d.textlength(text, font=f)
        d.text(((w - tw) / 2, y), text, fill=fill, font=f)
    save("roll_call_sign", np.asarray(img), levels=16)


def main():
    locker()
    linoleum()
    blanket()
    roll_call_sign()


if __name__ == "__main__":
    main()

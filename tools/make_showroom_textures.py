#!/usr/bin/env python3
"""Generates the Showroom's textures into assets/textures/ (damp yellow carpet, yellowed
wallpaper, the drop-ceiling panel, an exit sign, the Employee of the Week board in two
states, the rules sign). Same rules and helpers as make_textures.py: made from code,
small, tileable, colour-reduced. Run from the repo root:

    python3 tools/make_showroom_textures.py
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_textures import fbm, specks, rgb, save, font  # noqa: E402


def carpet():
    """Mono-yellow office carpet: tight loop pile, damp patches, a few dark stains."""
    s = 128
    yy, xx = np.mgrid[0:s, 0:s]
    pile = ((xx + yy) % 3 == 0) * 0.06 + ((xx - yy) % 4 == 0) * 0.04
    n = fbm(s, 6, 4, seed=701)
    damp = (fbm(s, 2, 3, seed=702) - 0.55).clip(0) * 1.6
    l = 0.86 + n * 0.16 - pile - damp * 0.35
    col = rgb(l, (176, 150, 72))
    st = specks(s, 0.004, 703)
    col[st > 0] *= 0.6
    save("carpet", col)


def wallpaper():
    """Yellowed office wallpaper: faint vertical stripes of a chevron motif, water stains."""
    s = 128
    yy, xx = np.mgrid[0:s, 0:s]
    stripe = ((xx // 8) % 2 == 0)
    chev = ((np.abs((xx % 16) - 8) + yy) % 16 < 2) & stripe
    n = fbm(s, 4, 4, seed=711)
    stain = (fbm(s, 2, 3, seed=712) - 0.6).clip(0) * 2.0
    l = 0.95 + n * 0.08 - chev * 0.1 - stripe * 0.03 - stain * 0.3
    col = rgb(l, (204, 186, 112))
    save("wallpaper", col)


def ceiling_panel():
    """One 60 cm drop-ceiling tile, pitted, with a grid rail border."""
    s = 64
    n = fbm(s, 4, 3, seed=721)
    l = 0.86 + n * 0.12
    col = rgb(l, (226, 220, 190))
    pits = specks(s, 0.05, 722)
    col[pits > 0] *= 0.82
    col[:2, :] = (150, 146, 128)
    col[:, :2] = (150, 146, 128)
    stain = (fbm(s, 2, 2, seed=723) - 0.62).clip(0) * 2.5
    col = col * (1.0 - stain[..., None] * 0.4)
    save("ceiling_panel", col)


def exit_sign():
    w, h = 64, 24
    img = Image.new("RGB", (w, h), (24, 150, 70))
    d = ImageDraw.Draw(img)
    f = font(14)
    d.text((5, 4), "EXIT", fill=(235, 255, 235), font=f)
    d.polygon([(44, 6), (58, 12), (44, 18)], fill=(235, 255, 235))
    save("exit_sign", np.asarray(img), levels=12)


def eotw(name, face):
    """Employee of the Week frame. face: 'you' (a mechanic in overalls) or 'other' (someone
    else, wrong somehow, with the same name plate)."""
    w, h = 64, 80
    img = Image.new("RGB", (w, h), (90, 60, 30))
    d = ImageDraw.Draw(img)
    d.rectangle([4, 4, w - 5, h - 5], fill=(236, 230, 214))
    d.text((8, 6), "EMPLOYEE OF", fill=(30, 30, 30), font=font(8))
    d.text((14, 14), "THE WEEK", fill=(30, 30, 30), font=font(8))
    d.rectangle([14, 24, 50, 58], fill=(150, 160, 170))
    if face == "you":
        d.ellipse([24, 28, 40, 46], fill=(200, 170, 140))
        d.rectangle([20, 46, 44, 58], fill=(40, 70, 120))
        d.line([(29, 41), (35, 41)], fill=(90, 40, 30))
    else:
        d.ellipse([22, 26, 42, 48], fill=(214, 206, 196))
        d.rectangle([20, 47, 44, 58], fill=(40, 70, 120))
        d.ellipse([26, 33, 30, 37], fill=(10, 10, 10))
        d.ellipse([34, 33, 38, 37], fill=(10, 10, 10))
        d.line([(27, 43), (37, 43)], fill=(10, 10, 10), width=2)
    d.rectangle([12, 62, 52, 72], fill=(190, 160, 60))
    d.text((17, 63), "THAT'S YOU!", fill=(40, 30, 10), font=font(7))
    arr = np.asarray(img).astype(float)
    n = fbm(w, 4, 3, seed=731, h=h)
    arr *= (0.85 + n[..., None] * 0.2)
    save(name, arr, levels=20)


def showroom_sign():
    w, h = 96, 64
    img = Image.new("RGB", (w, h), (238, 232, 210))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, 15], fill=(170, 130, 30))
    f = font(10)
    for text, y, fill in [("SHOWROOM", 3, (250, 245, 230)), ("WHEN A PHONE", 20, (30, 28, 26)),
                          ("RINGS, ANSWER IT.", 31, (30, 28, 26)), ("PROP IS LISTENING", 45, (180, 40, 28))]:
        tw = d.textlength(text, font=f)
        d.text(((w - tw) / 2, y), text, fill=fill, font=f)
    save("showroom_sign", np.asarray(img), levels=16)


def main():
    # carpet, wallpaper and exit_sign are shared with the backrooms kit and come from
    # tools/make_backrooms_textures (main); call carpet()/wallpaper()/exit_sign() to redo ours.
    ceiling_panel()
    eotw("eotw_you", "you")
    eotw("eotw_other", "other")
    showroom_sign()


if __name__ == "__main__":
    main()

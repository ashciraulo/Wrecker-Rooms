#!/usr/bin/env python3
"""Generates the backrooms textures into assets/textures/: mono-yellow wallpaper with damp
stains, damp office carpet, drop-ceiling tiles, a lit ceiling panel and the exit sign.
Same rules and helpers as make_textures.py: made from code, small, tileable, colour-reduced.
Run from the repo root:

    python3 tools/make_backrooms_textures.py
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_textures import fbm, specks, rgb, save, quantize, font, OUT  # noqa: E402


def wallpaper():
    """Pale yellow wallpaper: faint vertical chevron stripes, water stains bleeding down."""
    s = 128
    yy, xx = np.mgrid[0:s, 0:s]
    # Thin stripes every 16 px, with a small chevron zig-zag pattern between them.
    stripe = ((xx % 16) < 1).astype(float)
    chevron = (((xx % 16) - 8).__abs__() + (yy % 8) * 1.0) % 8 < 1
    n = fbm(s, 4, 4, seed=901)
    damp = fbm(s, 2, 3, seed=902)
    l = 0.97 - stripe * 0.08 - chevron * 0.035 - n * 0.06
    col = rgb(l, (214, 196, 128))
    # Damp: brown-ish blotches stronger towards the bottom of the tile, which repeats up the wall.
    wet = ((damp - 0.55) * 3.0).clip(0, 1) * (0.4 + 0.6 * yy / s)
    col = col * (1 - wet[..., None] * 0.35) + np.array([120, 96, 50]) * wet[..., None] * 0.35
    pits = specks(s, 0.006, 903)
    col[pits > 0] *= 0.85
    save("wallpaper", col)


def carpet():
    """Damp, dull mustard office carpet with dark wet patches."""
    s = 64
    n = fbm(s, 16, 3, seed=910)
    fine = np.random.default_rng(911).random((s, s))
    wet = ((fbm(s, 2, 3, seed=912) - 0.5) * 3).clip(0, 1)
    l = 0.82 + n * 0.12 + fine * 0.1 - wet * 0.3
    col = rgb(l, (168, 148, 86))
    save("carpet", col)


def drop_ceiling():
    """Two-by-two drop ceiling tiles with a grid, pinholes and the odd stain."""
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    grid = ((xx % 32) < 1) | ((yy % 32) < 1)
    n = fbm(s, 8, 3, seed=920)
    l = 0.92 + n * 0.06
    col = rgb(l, (226, 220, 196))
    holes = specks(s, 0.05, 921)
    col[holes > 0] *= 0.82
    stain = ((fbm(s, 2, 2, seed=922) - 0.62) * 4).clip(0, 1)
    col = col * (1 - stain[..., None] * 0.3) + np.array([150, 120, 60]) * stain[..., None] * 0.3
    col[grid] = (150, 146, 132)
    save("drop_ceiling", col)


def light_panel():
    """A fluorescent ceiling panel: diffuser grid over two tubes. Used with emission."""
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    tubes = np.exp(-((xx - 20) / 7.0) ** 2) + np.exp(-((xx - 44) / 7.0) ** 2)
    diffuser = (((xx % 8) < 1) | ((yy % 8) < 1)).astype(float)
    l = 0.78 + tubes * 0.22 - diffuser * 0.12
    col = rgb(l, (255, 250, 222))
    edge = (xx < 2) | (xx > s - 3) | (yy < 2) | (yy > s - 3)
    col[edge] = (170, 166, 150)
    save("light_panel", col)


def exit_sign():
    """The green EXIT sign with a running man and an arrow. 128 x 64."""
    w, h = 128, 64
    img = Image.new("RGB", (w, h), (18, 150, 70))
    d = ImageDraw.Draw(img)
    d.rectangle([2, 2, w - 3, h - 3], outline=(225, 255, 230), width=2)
    d.text((48, 14), "EXIT", fill=(235, 255, 238), font=font(26))
    # Running figure on the left.
    c = (235, 255, 238)
    d.ellipse([16, 12, 24, 20], fill=c)
    d.line([20, 20, 18, 36], fill=c, width=4)
    d.line([18, 36, 10, 48], fill=c, width=3)
    d.line([18, 36, 28, 46], fill=c, width=3)
    d.line([19, 25, 30, 22], fill=c, width=3)
    d.line([19, 25, 10, 30], fill=c, width=3)
    # Arrow pointing on.
    d.polygon([(52, 48), (92, 48), (92, 43), (104, 51), (92, 59), (92, 54), (52, 54)], fill=c)
    arr = quantize(np.asarray(img, dtype=float)).astype(np.uint8)
    Image.fromarray(arr, "RGB").save(os.path.join(OUT, "exit_sign.png"))
    print("wrote exit_sign", img.size)


if __name__ == "__main__":
    wallpaper()
    carpet()
    drop_ceiling()
    light_panel()
    exit_sign()

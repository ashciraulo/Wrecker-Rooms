#!/usr/bin/env python3
"""Generates the Back Lot's textures into assets/textures/ (gravel, chain-link, corrugated
sheet, shipping container, the yard rules sign). Same rules and helpers as make_textures.py:
made from code, small, tileable, colour-reduced. Run from the repo root:

    python3 tools/make_yard_textures.py
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_textures import fbm, specks, rgb, save, font  # noqa: E402


def gravel():
    s = 128
    n = fbm(s, 4, 4, seed=300)
    stones = fbm(s, 32, 2, seed=301)
    base = 0.62 + n * 0.28
    # Pebbles: bright and dark specks clumped by the stone noise.
    lit = (stones > 0.62).astype(float) * 0.18
    dark = (stones < 0.3).astype(float) * -0.16
    grit = specks(s, 0.08, 302) * 0.12 - specks(s, 0.06, 303) * 0.14
    l = np.clip(0.75 + (base + lit + dark + grit - 0.75) * 0.6, 0, 1.2)
    col = rgb(l, (170, 166, 158))
    # Damp patches, a shade darker.
    damp = fbm(s, 4, 3, seed=304) > 0.64
    col[damp] *= 0.9
    save("gravel", col)


def chainlink():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s].astype(float)
    period = 16.0
    # Two families of diagonal wires, ~1.5 px thick, with a slight wobble.
    wob = (fbm(s, 4, 2, seed=310) - 0.5) * 1.5
    d1 = np.abs(((xx + yy + wob) % period) - period / 2)
    d2 = np.abs(((xx - yy + wob + 1000) % period) - period / 2)
    wire = ((d1 > period / 2 - 1.2) | (d2 > period / 2 - 1.2)).astype(float)
    shade = 0.75 + fbm(s, 8, 2, seed=311) * 0.4
    col = rgb(shade, (150, 152, 150))
    rust = fbm(s, 8, 3, seed=312) > 0.66
    col[rust] *= np.array([0.9, 0.7, 0.5])
    save("chainlink", col, alpha=wire * 255)


def corrugated():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s].astype(float)
    ribs = 0.78 + 0.22 * np.cos(xx / s * np.pi * 2 * 8)
    n = fbm(s, 4, 3, seed=320)
    l = ribs * (0.85 + n * 0.25)
    col = rgb(l, (196, 198, 194))
    # Rust streaks running down from the top.
    streak = (fbm(s, 16, 1, seed=321)[0:1, :] > 0.6) * (1.0 - yy / s * 0.8)
    rusty = streak * (fbm(s, 8, 3, seed=322) > 0.4) > 0.3
    col[rusty] = col[rusty] * np.array([0.78, 0.55, 0.38])
    alpha = np.where(rusty, 60, 255)
    save("corrugated", col, alpha=alpha)


def container():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s].astype(float)
    # Trapezoid ribs: flat faces with dark creases.
    phase = (xx % 16) / 16.0
    l = np.where(phase < 0.08, 0.6, np.where(phase < 0.5, 1.0, np.where(phase < 0.58, 0.72, 0.9)))
    n = fbm(s, 4, 3, seed=330)
    l = l * (0.85 + n * 0.25)
    col = rgb(l, (220, 220, 216))
    chips = (fbm(s, 16, 2, seed=331) > 0.72) | (specks(s, 0.02, 332) > 0)
    col[chips] *= np.array([0.6, 0.42, 0.3])
    alpha = np.where(chips, 0, 255)
    save("container", col, alpha=alpha)


def yard_sign():
    w, h = 96, 64
    img = Image.new("RGB", (w, h), (236, 232, 220))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, 15], fill=(200, 40, 28))
    f = font(10)
    for i, (text, y, fill) in enumerate([("YARD RULES", 3, (250, 245, 235)),
                                         ("WHEN THE SIREN", 20, (30, 28, 26)),
                                         ("SOUNDS", 31, (30, 28, 26)),
                                         ("GET UNDER A ROOF", 44, (200, 40, 28))]):
        tw = d.textlength(text, font=f)
        d.text(((w - tw) / 2, y), text, fill=fill, font=f)
    arr = np.asarray(img).astype(float)
    n = fbm(w, 4, 3, seed=340, h=h)
    arr *= (0.85 + n[..., None] * 0.2)
    arr[-5:, :8] *= 0.6
    save("yard_sign", arr, levels=20)


def main():
    gravel()
    chainlink()
    corrugated()
    container()
    yard_sign()


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Generates the Workshop texture set into assets/textures/.

Every texture is made from code (no third-party images), small (32-128 px), tileable where
it needs to be, and colour-reduced for the low-poly look. Run from the repo root:

    python3 tools/make_textures.py

Convention: textures meant to be tinted per object (walls, car paint, painted metal) are kept
light and neutral, and their alpha channel marks what the tint applies to. Alpha 255 = tinted,
alpha 0 = shown as-is (rust, chips, bare metal). The ps1 shader reads it that way when
`tint_mask` is on; with it off, alpha is ignored or used as cut-out.
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures")
RNG = np.random.default_rng(1958)


# --- Helpers -----------------------------------------------------------------------------

def tile_noise(size, cells, seed=None, h=None):
    """Tileable value noise in 0..1, size x size (or size x h), bilinear between random cells."""
    h = h or size
    rng = np.random.default_rng(seed) if seed is not None else RNG
    grid = rng.random((cells, cells))
    ys = np.arange(h) * cells / h
    xs = np.arange(size) * cells / size
    y0 = np.floor(ys).astype(int)
    x0 = np.floor(xs).astype(int)
    fy = (ys - y0)[:, None]
    fx = (xs - x0)[None, :]
    fy = fy * fy * (3 - 2 * fy)
    fx = fx * fx * (3 - 2 * fx)
    y1 = (y0 + 1) % cells
    x1 = (x0 + 1) % cells
    a = grid[y0][:, x0]
    b = grid[y0][:, x1]
    c = grid[y1][:, x0]
    d = grid[y1][:, x1]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(size, base_cells=4, octaves=4, seed=0, h=None):
    total = np.zeros((h or size, size))
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        cells = base_cells * (2 ** o)
        if cells > size:
            break
        total += tile_noise(size, cells, seed + o * 17, h) * amp
        norm += amp
        amp *= 0.5
    return total / norm


def specks(size, density, seed, h=None):
    rng = np.random.default_rng(seed)
    return (rng.random((h or size, size)) < density).astype(float)


def rgb(arr_l, color):
    """Greyscale 0..1 (multiplier) times an RGB colour 0..255."""
    c = np.array(color, dtype=float)[None, None, :]
    return np.clip(arr_l[..., None] * c, 0, 255)


def quantize(img_rgb, levels=24):
    step = 255.0 / (levels - 1)
    return np.round(img_rgb / step) * step


def save(name, rgb_arr, alpha=None, levels=24):
    arr = quantize(np.asarray(rgb_arr, dtype=float), levels).astype(np.uint8)
    if alpha is not None:
        a = np.clip(np.asarray(alpha, dtype=float), 0, 255).astype(np.uint8)
        img = Image.fromarray(np.dstack([arr, a]), "RGBA")
    else:
        img = Image.fromarray(arr, "RGB")
    img.save(os.path.join(OUT, name + ".png"))
    print("wrote", name, img.size)


def draw_line_wrap(mask, x0, y0, x1, y1, value=1.0):
    """Plots a 1px line into mask with wraparound."""
    h, w = mask.shape
    n = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
    for i in range(n + 1):
        t = i / max(n, 1)
        x = int(round(x0 + (x1 - x0) * t)) % w
        y = int(round(y0 + (y1 - y0) * t)) % h
        mask[y, x] = value


def crack(mask, x, y, steps, seed):
    rng = np.random.default_rng(seed)
    ang = rng.random() * np.pi * 2
    for _ in range(steps):
        ang += rng.normal(0, 0.5)
        nx = x + np.cos(ang) * 3
        ny = y + np.sin(ang) * 3
        draw_line_wrap(mask, x, y, nx, ny)
        x, y = nx, ny


def font(size):
    try:
        return ImageFont.load_default(size)
    except TypeError:
        return ImageFont.load_default()


# --- Surfaces ----------------------------------------------------------------------------

def concrete():
    s = 128
    n = fbm(s, 4, 5, seed=1)
    l = 0.78 + (n - 0.5) * 0.35
    l -= specks(s, 0.04, 2) * 0.12
    l += specks(s, 0.02, 3) * 0.08
    # Big soft stains.
    stain = fbm(s, 2, 3, seed=4)
    l -= np.clip(stain - 0.55, 0, 1) * 0.6
    # Cracks.
    cm = np.zeros((s, s))
    crack(cm, 20, 90, 14, 5)
    crack(cm, 100, 30, 10, 6)
    l -= cm * 0.22
    # Slab seam on the tile edge (one 2 m slab per tile).
    l[0, :] -= 0.25
    l[:, 0] -= 0.25
    l[1, :] += 0.05
    save("concrete", rgb(l, (168, 160, 146)))


def oil_stain():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s] - s / 2 + 0.5
    r = np.sqrt(xx ** 2 + (yy * 1.2) ** 2) / (s / 2)
    n = fbm(s, 4, 4, seed=7)
    a = np.clip((1.0 - r + (n - 0.5) * 0.7) * 2.2, 0, 1)
    a = np.round(a * 4) / 4  # hard, stepped edges
    col = rgb(0.6 + n * 0.4, (40, 34, 26))
    save("oil_stain", col, a * 200)


def block_wall():
    """Painted breeze-block wall, neutral for tinting. 128px = 2 x 4 blocks (about 0.8 m)."""
    s = 128
    n = fbm(s, 8, 4, seed=10)
    l = 0.92 + (n - 0.5) * 0.12
    l -= specks(s, 0.05, 11) * 0.06
    bw, bh = 64, 32
    rng = np.random.default_rng(12)
    for row in range(s // bh):
        off = (bw // 2) * (row % 2)
        for col in range(s // bw + 1):
            x0 = col * bw + off
            shade = rng.normal(0, 0.025)
            for x in range(x0, x0 + bw):
                l[row * bh:(row + 1) * bh, x % s] += shade
        # Mortar: dark line then a light lip.
        l[row * bh, :] -= 0.22
        l[(row * bh + 1) % s, :] -= 0.08
        l[(row * bh + 2) % s, :] += 0.04
        for col in range(s // bw + 1):
            x = (col * bw + off) % s
            l[row * bh:(row + 1) * bh, x] -= 0.22
            l[row * bh:(row + 1) * bh, (x + 1) % s] += 0.04
    save("block_wall", rgb(l, (255, 252, 244)))


def wall_scuffs():
    """Lower wall band: painted block with scuffs, chips and a grimy bottom edge. Tinted by alpha."""
    s = 128
    n = fbm(s, 8, 4, seed=20)
    l = 0.9 + (n - 0.5) * 0.14
    bw, bh = 64, 32
    for row in range(s // bh):
        off = (bw // 2) * (row % 2)
        l[row * bh, :] -= 0.22
        for col in range(s // bw + 1):
            l[row * bh:(row + 1) * bh, (col * bw + off) % s] -= 0.22
    # Chips: bare grey block shows through (alpha 0 = untinted).
    chips = fbm(s, 16, 2, seed=21)
    chip_mask = chips > 0.83
    alpha = np.where(chip_mask, 0, 255)
    col = rgb(l, (255, 255, 255))
    col[chip_mask] = np.array([112, 108, 100]) * (0.8 + n[chip_mask][:, None] * 0.3)
    # Scuff marks (boots, trolleys): dark horizontal smears.
    scuff = tile_noise(s, 32, 22) * tile_noise(s, 4, 23)
    sm = scuff > 0.55
    col[sm] *= 0.75
    save("wall_scuffs", col, alpha)


def roller_door():
    s = 64
    y = np.arange(s)
    slat = (y % 8)
    prof = np.select([slat == 0, slat == 1, slat < 5, slat == 7], [0.55, 1.05, 0.95, 0.75], 0.88)
    l = np.repeat(prof[:, None], s, axis=1).astype(float)
    n = fbm(s, 4, 4, seed=30)
    l += (n - 0.5) * 0.12
    streak = tile_noise(s, 16, 31, h=s)
    streak = np.repeat(streak[:1, :], s, axis=0) * fbm(s, 2, 2, seed=32)
    l -= np.clip(streak - 0.35, 0, 1) * 0.35
    save("roller_door", rgb(l, (245, 248, 250)))


def steel():
    s = 64
    n = fbm(s, 4, 4, seed=40)
    brushed = tile_noise(s, 64, 41)
    brushed = np.repeat(brushed[:, :1], s, axis=1) * 0.5 + brushed * 0.5
    l = 0.75 + (n - 0.5) * 0.25 + (brushed - 0.5) * 0.08
    sc = np.zeros((s, s))
    rng = np.random.default_rng(42)
    for _ in range(9):
        x, yv = rng.integers(0, s, 2)
        draw_line_wrap(sc, x, yv, x + rng.integers(-12, 12), yv + rng.integers(-4, 4))
    l += sc * 0.15
    save("steel", rgb(l, (196, 200, 204)))


def diamond_plate():
    s = 64
    n = fbm(s, 4, 3, seed=50)
    l = 0.72 + (n - 0.5) * 0.2
    yy, xx = np.mgrid[0:s, 0:s]
    for cy in range(0, s, 16):
        for cx in range(0, s, 16):
            for k, (ox, oy, d) in enumerate([(4, 4, 1), (12, 12, -1)]):
                px, py = cx + ox, cy + oy
                u = (xx - px + s / 2) % s - s / 2
                v = (yy - py + s / 2) % s - s / 2
                a = (u + d * v) / 1.41
                b = (u - d * v) / 1.41
                m = (np.abs(a) < 4) & (np.abs(b) < 1.1)
                l[m] += 0.22
                m2 = (np.abs(a) < 4) & (b > 1.1) & (b < 2.1)
                l[m2] -= 0.18
    save("diamond_plate", rgb(l, (190, 194, 196)))


def painted_metal():
    """Neutral paint over steel with chipped edges; tinted by alpha."""
    s = 64
    n = fbm(s, 4, 4, seed=60)
    l = 0.9 + (n - 0.5) * 0.12
    chips = fbm(s, 8, 3, seed=61)
    edge = np.zeros((s, s))
    edge[:3, :] = 1
    edge[-3:, :] = 1
    edge[:, :3] = 1
    edge[:, -3:] = 1
    chip_mask = (chips + edge * 0.18) > 0.86
    col = rgb(l, (255, 255, 255))
    col[chip_mask] = (np.array([84, 78, 70]) * (0.7 + n[chip_mask][:, None] * 0.5))
    alpha = np.where(chip_mask, 0, 255)
    save("painted_metal", col, alpha)


def car_paint():
    """Car body: tinted paint, dirt towards the bottom, rust spots (untinted)."""
    s = 64
    n = fbm(s, 4, 4, seed=70)
    l = 0.95 + (n - 0.5) * 0.12
    l -= specks(s, 0.03, 71) * 0.08
    col = rgb(l, (255, 255, 255))
    rust = fbm(s, 8, 4, seed=72)
    # Workshop cars are old but sound: a few small rust spots (rust takes over from area 3).
    rust_mask = rust > 0.8
    rust_edge = (rust > 0.76) & ~rust_mask
    col[rust_edge] *= 0.8
    col[rust_mask] = np.array([84, 50, 32]) * (0.7 + rust[rust_mask][:, None] * 0.4)
    # Road grime: darker toward the bottom of each tile row.
    col *= (1.0 - np.clip(fbm(s, 4, 3, seed=73) - 0.6, 0, 1) * 0.8)[..., None]
    alpha = np.where(rust_mask, 0, 255)
    save("car_paint", col, alpha)


def wood():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    n = fbm(s, 4, 4, seed=80)
    grain = np.sin((yy + n * 10) * 1.3) * 0.5 + 0.5
    l = 0.75 + grain * 0.15 + (n - 0.5) * 0.2
    plank = yy % 16
    l[plank == 0] -= 0.35
    l[plank == 1] += 0.08
    rng = np.random.default_rng(81)
    for row in range(4):
        l[row * 16:(row + 1) * 16] += rng.normal(0, 0.06)
        x = rng.integers(0, s)
        l[row * 16 + 1:(row + 1) * 16, x] -= 0.3
    save("wood", rgb(l, (176, 124, 76)))


def pegboard():
    s = 64
    n = fbm(s, 4, 3, seed=90)
    l = 0.85 + (n - 0.5) * 0.15
    yy, xx = np.mgrid[0:s, 0:s]
    holes = ((xx % 8) - 4) ** 2 + ((yy % 8) - 4) ** 2 <= 2
    l[holes] = 0.18
    save("pegboard", rgb(l, (150, 118, 82)))


def ceiling():
    """Corrugated roof sheet seen from below: vertical ribs, rusty drips, sheet joints."""
    s = 128
    x = np.arange(s)
    rib = (x % 16)
    prof = np.select([rib < 2, rib < 4, rib < 12, rib < 14], [0.6, 0.85, 1.0, 0.85], 0.7)
    l = np.repeat(prof[None, :], s, axis=0).astype(float)
    n = fbm(s, 4, 4, seed=100)
    l += (n - 0.5) * 0.25
    l[0:2, :] -= 0.35
    col = rgb(l, (150, 148, 138))
    drip = tile_noise(s, 16, 101)
    drip = np.repeat(drip[:1, :], s, axis=0) * fbm(s, 2, 3, seed=102)
    dm = drip > 0.42
    col[dm] = col[dm] * 0.6 + np.array([110, 62, 30]) * 0.4
    save("ceiling", col)


# --- Car parts ---------------------------------------------------------------------------

def tyre():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    n = fbm(s, 4, 3, seed=110)
    l = 0.85 + (n - 0.5) * 0.2
    # Tread blocks across the width (v) repeating along the circumference (u).
    blk = ((xx % 8) < 5) & (np.abs(yy - 32) > 3) & (yy > 6) & (yy < 58)
    l[blk] += 0.35
    l[(yy < 4) | (yy > 59)] -= 0.2
    save("tyre", rgb(l, (52, 50, 50)))


def wheel_face():
    """Steel wheel seen face on, with the tyre wall. Alpha cut-out outside the circle."""
    s = 64
    yy, xx = np.mgrid[0:s, 0:s] - s / 2 + 0.5
    r = np.sqrt(xx ** 2 + yy ** 2)
    n = fbm(s, 4, 3, seed=120)
    col = np.zeros((s, s, 3))
    tyre_c = np.array([40, 38, 38]) * (0.85 + n[..., None] * 0.3)
    rim_c = np.array([150, 150, 146]) * (0.8 + n[..., None] * 0.35)
    hub_c = np.array([110, 108, 104]) * (0.8 + n[..., None] * 0.3)
    col[:] = tyre_c
    rim = r < 20
    col[rim] = rim_c[rim]
    col[(r > 18.5) & (r < 20)] *= 0.6
    col[(r > 12) & (r < 13)] *= 0.7
    # Vent holes.
    ang = np.arctan2(yy, xx)
    vents = (r > 13.5) & (r < 17.5) & (np.cos(ang * 6) > 0.55)
    col[vents] = np.array([22, 20, 20])
    hub = r < 7
    col[hub] = hub_c[hub]
    # Rust bloom on the rim.
    rust = (fbm(s, 8, 3, seed=121) > 0.68) & rim
    col[rust] = col[rust] * 0.4 + np.array([120, 60, 30]) * 0.6
    # Sidewall lettering hint.
    col[(r > 24) & (r < 25.5) & (np.sin(ang * 20) > 0.6)] *= 1.8
    alpha = np.where(r < 31.5, 255, 0)
    save("wheel_face", col, alpha)


def seat_fabric():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    n = fbm(s, 4, 3, seed=130)
    weave = ((xx + yy) % 2) * 0.06
    l = 0.8 + weave + (n - 0.5) * 0.25
    # Pleats.
    l[(yy % 16) == 0] -= 0.3
    l[(yy % 16) == 1] += 0.1
    # Wear.
    wear = fbm(s, 4, 3, seed=131) > 0.7
    l[wear] += 0.15
    col = rgb(l, (96, 74, 58))
    stain = fbm(s, 4, 3, seed=132) > 0.74
    col[stain] = col[stain] * 0.55 + np.array([60, 20, 14]) * 0.45
    save("seat_fabric", col)


def engine():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    n = fbm(s, 4, 4, seed=140)
    l = 0.7 + (n - 0.5) * 0.35
    fins = (yy % 6) < 2
    l[fins] += 0.18
    l[(yy % 6) == 2] -= 0.2
    for bx in range(4, s, 16):
        for by in (3, 33):
            m = (xx - bx) ** 2 + (yy - by) ** 2 <= 4
            l[m] = 1.05
    col = rgb(l, (118, 116, 112))
    grime = fbm(s, 4, 3, seed=141) > 0.6
    col[grime] = col[grime] * 0.5 + np.array([30, 24, 16]) * 0.5
    save("engine", col)


def grille():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    l = np.full((s, s), 0.25)
    l[(yy % 6) < 3] = 0.7
    l[(xx % 16) == 0] = 0.9
    l += (fbm(s, 4, 3, seed=150) - 0.5) * 0.2
    save("grille", rgb(l, (150, 152, 150)))


def plate():
    """Number plate."""
    w, h = 64, 16
    img = Image.new("RGB", (w, h), (226, 214, 150))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, h - 1], outline=(30, 30, 30))
    d.text((5, 1), "WR 758", fill=(20, 20, 20), font=font(12))
    arr = np.asarray(img).astype(float) * (0.85 + fbm(w, 4, 3, seed=160, h=h)[..., None] * 0.2)
    save("plate", arr)


# --- Props and signage -------------------------------------------------------------------

def hazard():
    s = 64
    yy, xx = np.mgrid[0:s, 0:s]
    stripe = ((xx + yy) // 16) % 2 == 0
    col = np.where(stripe[..., None], np.array([224, 168, 24]), np.array([28, 26, 24])).astype(float)
    n = fbm(s, 4, 4, seed=170)
    col *= (0.8 + n[..., None] * 0.3)
    worn = fbm(s, 8, 3, seed=171) > 0.7
    col[worn] = np.array([110, 106, 98]) * (0.8 + n[worn][:, None] * 0.3)
    save("hazard", col)


def cardboard():
    s = 64
    n = fbm(s, 4, 3, seed=180)
    l = 0.85 + (n - 0.5) * 0.2
    col = rgb(l, (176, 134, 86))
    col[28:36, :] = np.array([196, 178, 130])
    col[:, 0] *= 0.6
    col[0, :] *= 0.6
    d = Image.fromarray(quantize(col).astype(np.uint8))
    dr = ImageDraw.Draw(d)
    dr.text((6, 42), "PARTS", fill=(70, 46, 26), font=font(10))
    dr.text((40, 6), "↑↑", fill=(70, 46, 26), font=font(10))
    save("cardboard", np.asarray(d))


def chalkboard():
    s = 64
    n = fbm(s, 4, 4, seed=190)
    l = 0.85 + (n - 0.5) * 0.3
    col = rgb(l, (34, 44, 38))
    smudge = fbm(s, 2, 3, seed=191) > 0.6
    col[smudge] += 14
    save("chalkboard", col)


def window():
    """Frosted wired glass with the frame, used as albedo and emission."""
    w, h = 64, 32
    yy, xx = np.mgrid[0:h, 0:w]
    n = fbm(w, 4, 3, seed=200, h=h)
    col = rgb(0.8 + n * 0.25, (224, 232, 238))
    wire = ((xx % 6) == 0) | ((yy % 6) == 0)
    col[wire] *= 0.85
    frame = (xx < 2) | (xx > w - 3) | (yy < 2) | (yy > h - 3) | (np.abs(xx - w // 2) < 1) | (np.abs(xx - w // 4) < 1) | (np.abs(xx - 3 * w // 4) < 1)
    col[frame] = np.array([40, 44, 40])
    dirt = fbm(w, 4, 3, seed=201, h=h) > 0.62
    col[dirt & ~frame] *= 0.75
    save("window", col)


def poster(name, lines, bg, fg, art=None, seed=0):
    w, h = 64, 96
    img = Image.new("RGB", (w, h), bg)
    d = ImageDraw.Draw(img)
    y = 4
    for text, size in lines:
        f = font(size)
        tw = d.textlength(text, font=f)
        d.text(((w - tw) / 2, y), text, fill=fg, font=f)
        y += size + 2
    if art:
        art(d, w, h)
    arr = np.asarray(img).astype(float)
    n = fbm(w, 4, 3, seed=seed, h=h)
    arr *= (0.82 + n[..., None] * 0.25)
    # Yellowed, curling corner.
    arr[-6:, -6:] *= 0.7
    save(name, arr, levels=20)


def employee_art(d, w, h):
    # A framed photo with no face. Just the shirt and the outline of a head.
    d.rectangle([14, 30, 50, 74], outline=(60, 40, 20), width=2, fill=(170, 160, 140))
    d.ellipse([24, 36, 40, 54], fill=(196, 170, 140))
    d.rectangle([20, 56, 44, 72], fill=(60, 70, 100))
    d.text((12, 78), "THANK YOU!", fill=(120, 20, 20), font=font(9))


def safety_art(d, w, h):
    d.polygon([(32, 34), (52, 70), (12, 70)], fill=(230, 180, 20), outline=(20, 20, 20))
    d.text((29, 44), "!", fill=(20, 20, 20), font=font(20))
    d.text((6, 76), "DAYS WITHOUT", fill=(20, 20, 20), font=font(8))
    d.text((6, 85), "AN INCIDENT: 0", fill=(150, 20, 20), font=font(8))


def calendar_art(d, w, h):
    d.rectangle([0, 0, w, 18], fill=(150, 30, 30))
    d.text((8, 2), "DECEMBER", fill=(240, 230, 210), font=font(11))
    for i in range(35):
        cx = 3 + (i % 7) * 8.5
        cy = 24 + (i // 7) * 13
        col = (40, 40, 40)
        d.rectangle([cx, cy, cx + 7, cy + 11], outline=(170, 160, 150))
        if i == 16:
            d.ellipse([cx - 1, cy - 1, cx + 8, cy + 12], outline=(170, 20, 20))
        d.text((cx + 1, cy + 1), str(i + 1) if i < 31 else "", fill=col, font=font(6))


def labels():
    # Chute sign plate.
    w, h = 96, 24
    img = Image.new("RGB", (w, h), (196, 160, 40))
    d = ImageDraw.Draw(img)
    d.rectangle([1, 1, w - 2, h - 2], outline=(30, 26, 20), width=2)
    f = font(14)
    t = "THE CHUTE"
    d.text(((w - d.textlength(t, font=f)) / 2, 3), t, fill=(26, 22, 18), font=f)
    arr = np.asarray(img).astype(float) * (0.8 + fbm(w, 4, 3, seed=210, h=h)[..., None] * 0.3)
    save("chute_sign", arr)


def main():
    os.makedirs(OUT, exist_ok=True)
    for fn in [concrete, oil_stain, block_wall, wall_scuffs, roller_door, steel, diamond_plate,
               painted_metal, car_paint, wood, pegboard, ceiling, tyre, wheel_face, seat_fabric,
               engine, grille, plate, hazard, cardboard, chalkboard, window, labels]:
        fn()
    poster("poster_employee", [("EMPLOYEE", 11), ("OF THE MONTH", 9)], (226, 216, 190), (120, 20, 20), employee_art, 220)
    poster("poster_safety", [("SAFETY", 13), ("FIRST", 13)], (230, 226, 210), (20, 60, 120), safety_art, 221)
    poster("calendar", [], (236, 230, 216), (0, 0, 0), calendar_art, 222)


if __name__ == "__main__":
    sys.exit(main())

"""Tiling masks for the flesh and grime shaders: python3 art_src/surfaces.py (NumPy and Pillow).
flesh.png: broad mottling, fibres along V, branching capillaries, pores.
grime.png: broad dirt, runs down V, spatter, cracks."""
import os
import numpy as np
from PIL import Image
N = 512
rng = np.random.default_rng(29)
fx, fy = np.meshgrid(np.fft.fftfreq(N) * N, np.fft.fftfreq(N) * N, indexing='ij')


def cloud(lo, hi, slope, sx=1., sy=1.):
    """Tiling noise with energy between two wave counts, optionally stretched."""
    r = np.hypot(fx * sx, fy * sy)
    amp = np.where((r >= lo) & (r <= hi), 1 / np.maximum(r, 1) ** slope, 0)
    n = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((N, N))) * amp))
    return n / n.std()


def level(n, spread=2.2):
    return np.clip(.5 + n / (2 * spread), 0, 1)


def cells(count, warp, seed):
    """Distance to the walls between scattered cells: a closed net, like capillaries or cracks."""
    r = np.random.default_rng(seed)
    p = r.uniform(0, N, (count, 2))
    y, x = np.meshgrid(np.arange(N), np.arange(N), indexing='ij')
    q = np.stack([y + warp * cloud(2, 20, 1.2), x + warp * cloud(2, 20, 1.2)], -1).astype(np.float32)
    a = np.full((N, N), 1e9, np.float32)
    b = a.copy()
    for c in p.astype(np.float32):
        d = np.abs(q - c) % N
        d = np.minimum(d, N - d)
        d = np.hypot(d[..., 0], d[..., 1])
        b = np.where(d < a, a, np.minimum(b, d))
        a = np.minimum(a, d)
    return b - a


def save(name, *channels):
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../assets/textures', name)
    Image.fromarray((np.clip(np.stack(channels, -1), 0, 1) * 255 + .5).astype(np.uint8), 'RGBA').save(out)


big = np.exp(-cells(34, 16, 1) / 3.4)
small = np.exp(-cells(260, 7, 2) / 1.7) * level(cloud(2, 9, 1), 1.4)
fibre = level(cloud(3, 200, .75, .12, 1.) + .5 * cloud(20, 220, .3, .1, 1.))
save('flesh.png', level(cloud(1, 60, 1.35)), fibre.T, np.maximum(big, .62 * small), level(cloud(28, 170, .5), 1.7))
runs = level(cloud(3, 120, .7, .05, 1.) + .6 * cloud(1, 12, 1.), 2.)
drops = np.zeros((N, N))
y, x = np.meshgrid(np.arange(N), np.arange(N), indexing='ij')
for _ in range(330):
    c, r = rng.uniform(0, N, 2), rng.pareto(2.2) * 1.8 + .8
    r = min(r, 15)
    dy, dx = np.abs(y - c[0]), np.abs(x - c[1])
    d = np.hypot(np.minimum(dy, N - dy), np.minimum(dx, N - dx))
    drops = np.maximum(drops, np.clip(1.4 - d / r, 0, 1))
save('grime.png', level(cloud(1, 90, 1.15)), runs.T, drops, np.exp(-cells(46, 22, 4) / 1.25) * level(cloud(1, 6, 1), 1.2))

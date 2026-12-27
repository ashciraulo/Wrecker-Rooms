#!/usr/bin/env python3
"""Levels from tests/growth_mix.tscn (run it for each layer first). For every stage: how loud the
music, room, growths and footsteps are, and how far the growths stand out of whatever is playing
with them. "Out" is the best of the ear's rough bands, at the growths' louder moments, so it says
whether a squelch gets through: below about -5 dB it is lost, above 0 it is heard.

    python3 tools/audio/check_growth_mix.py [mix rate, default 44100]
"""
import os
import sys
import numpy as np
from scipy import signal

RATE = int(sys.argv[1]) if len(sys.argv) > 1 else 44100
BUILD = os.path.join(os.path.dirname(__file__), "..", "..", "build")
BANDS = [100, 200, 400, 800, 1600, 3200, 6400, 12800]


def read(layer):
    x = np.fromfile(os.path.join(BUILD, f"growth-mix-{layer}.f32"), "<f4").reshape(18, -1, 2)
    return x


def db(v):
    return 10 * np.log10(v + 1e-12)


def bands(x):
    """Power per band in 50 ms blocks, both ears summed."""
    n = RATE // 20
    out = []
    for lo, hi in zip(BANDS, BANDS[1:]):
        y = signal.sosfilt(signal.butter(3, [lo, hi], "band", fs=RATE, output="sos"), x, axis=0)
        y = (y ** 2).sum(1)
        out.append(y[: len(y) // n * n].reshape(-1, n).mean(1))
    return np.array(out)


g, m, r, s = (read(n) for n in ("growths", "music", "room", "steps"))
print("stage radio | music  room  growths(loud)  steps | growths out")
for i in range(18):
    G, M, R, S = (bands(v[i]) for v in (g, m, r, s))
    loud = np.percentile(G, 90, axis=1)
    out = (db(loud) - db(np.median(M, 1) + np.median(R, 1))).max()
    print(f"  {i // 2}   {'off' if i % 2 else 'on '}   | {db(M.sum(0).mean()):5.0f} {db(R.sum(0).mean()):5.0f}"
          f" {db(np.percentile(G.sum(0), 90)):8.0f} {db(np.percentile(S.sum(0), 95)):12.0f} | {out:5.0f}")

#!/usr/bin/env python3
"""The radio's songs, growing stranger as the growths take over.

    python3 tools/audio/age_music.py      # about a minute, after source_audio.py

Reads assets/audio/music/hold_music_<n>.ogg and writes hold_music_<n>_age<1 to 4>.ogg beside it.
It is always the same tune, so the player knows what they are hearing and what is wrong with it:
  age 1  a tired tape: a little flat, and it wavers
  age 2  slower, and in the minor: every major third, sixth and seventh is pulled down a semitone.
         Something has started to hum along
  age 3  slower again, doubled a quarter-tone out, with phrases that stick, over a low drone
  age 4  half the speed. The humming carries the tune, and what is left of the band runs backwards
scripts/audio/radio.gd picks the age from the takeover stage. Every age is as loud as the song it
came from, so it covers the growths as well as before.
"""
import json
import os
import subprocess
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from scipy import signal

SR = 32000
ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
MUSIC = os.path.join(ROOT, "assets", "audio", "music")
MAJOR = np.array([6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88])
MINOR = np.array([6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17])
NOTES = "C C# D Eb E F F# G Ab A Bb B".split()


def read(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32).astype(np.float64)


def write(path, x):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "libvorbis", "-q:a", "4", path], input=x.astype("<f4").tobytes(), check=True)


def rms(x):
    return np.sqrt(np.mean(x ** 2)) + 1e-12


def band(x, lo=None, hi=None, order=2):
    if lo:
        x = signal.sosfilt(signal.butter(order, lo, "high", fs=SR, output="sos"), x)
    if hi:
        x = signal.sosfilt(signal.butter(order, hi, "low", fs=SR, output="sos"), x)
    return x


def key_of(x):
    """The song's key: (tonic pitch class, fits major better than minor)."""
    f, _, S = signal.stft(x, SR, nperseg=8192, noverlap=4096)
    keep = (f > 80) & (f < 2000)
    pc = np.round(12 * np.log2(f[keep] / 261.626)).astype(int) % 12
    chroma = np.bincount(pc, np.sqrt((np.abs(S[keep]) ** 2).mean(1)), 12)
    fit = [(np.corrcoef(np.roll(p, k), chroma)[0, 1], k, p is MAJOR) for p in (MAJOR, MINOR) for k in range(12)]
    return max(fit)[1:]


def darken(x, tonic, major):
    """Pulls the bright notes of the scale down a semitone. Partials move one by one, so the
    instruments go slightly sour as well. A song already in the minor loses its second and fifth."""
    n, hop = 8192, 1024
    f, _, S = signal.stft(x, SR, nperseg=n, noverlap=n - hop)
    bright = [(tonic + k) % 12 for k in ((4, 9, 11) if major else (2, 7))]
    out = np.zeros_like(S)
    width = SR / n
    bins = np.arange(len(f))
    for t in range(S.shape[1]):
        a = np.abs(S[:, t])
        peaks = np.flatnonzero((a[1:-1] > a[:-2]) & (a[1:-1] >= a[2:]) & (a[1:-1] > a.max() * 1e-4)) + 1
        if len(peaks) == 0:
            continue
        l, c, r = np.log(a[peaks - 1] + 1e-12), np.log(a[peaks] + 1e-12), np.log(a[peaks + 1] + 1e-12)
        at = (peaks + .5 * (l - r) / (l - 2 * c + r - 1e-9)) * width
        note = np.round(12 * np.log2(np.maximum(at, 20) / 261.626)).astype(int) % 12
        move = np.where(np.isin(note, bright) & (at > 110) & (at < 3500), np.round(at * (2 ** (-1 / 12) - 1) / width), 0).astype(int)
        # Each bin follows its nearest peak.
        owner = np.searchsorted((peaks[1:] + peaks[:-1]) / 2, bins)
        d = move[owner]
        to = bins + d
        ok = to >= 0
        np.add.at(out[:, t], to[ok], (S[:, t] * np.exp(2j * np.pi * d * hop * t / n))[ok])
    y = signal.istft(out, SR, nperseg=n, noverlap=n - hop)[1]
    return y[:len(x)]


def tape(x, speed, wow, flutter, seed):
    """Plays the song at `speed` on a machine that can't hold it: pitch and tempo drift together."""
    r = np.random.default_rng(seed)
    n = int(len(x) / speed)
    t = np.arange(n) / SR
    slow = np.interp(t, np.arange(0, t[-1] + 4, 2), r.standard_normal(len(np.arange(0, t[-1] + 4, 2))))
    rate = speed * (1 + wow * (.6 * np.sin(2 * np.pi * .43 * t) + .6 * slow) + flutter * np.sin(2 * np.pi * 6.3 * t))
    return np.interp(np.cumsum(rate), np.arange(len(x)), x, right=0.)


def sag(x, times, depth, secs=1.6):
    """At each time (seconds) the motor all but stops, then picks up again."""
    rate = np.ones(len(x))
    for at in times:
        i, m = int(at * SR), int(secs * SR)
        rate[i:i + m] -= depth * np.sin(np.linspace(0, np.pi, m))[:len(rate[i:i + m])] ** 2
    pos = np.cumsum(rate)
    return np.interp(pos, np.arange(len(x)), x)[:int(np.searchsorted(pos, len(x)))]


def stick(x, times, secs, times_over):
    """The same moment over and over, a little quieter each time."""
    n, f = int(secs * SR), int(.02 * SR)
    ramp = np.linspace(0, 1, f)
    out, last = [], 0
    for at in times:
        i = int(at * SR)
        out.append(x[last:i])
        for k in range(times_over):
            bit = x[i:i + n].copy() * .92 ** k
            bit[:f] *= ramp
            bit[-f:] *= ramp[::-1]
            out.append(bit)
        last = i + n
    return np.concatenate(out + [x[last:]])


def smear(x, stretch, win, seed):
    """Stretches the harmony into one long breath: no attacks, only the chords."""
    r = np.random.default_rng(seed)
    n = int(win * SR) // 2 * 2
    w = np.hanning(n)
    hop = n // 4
    out = np.zeros(int(len(x) * stretch) + 2 * n)
    x = np.concatenate([x, np.zeros(n)])
    for p in range(0, int((len(x) - n) * stretch), hop):
        i = int(p / stretch)
        s = np.abs(np.fft.rfft(x[i:i + n] * w))
        out[p:p + n] += np.fft.irfft(s * np.exp(2j * np.pi * r.random(len(s))), n) * w
    return out


# Formants of slow vowels: (Hz, level).
VOWELS = {"oo": ((320, 1), (800, .25), (2300, .04)), "oh": ((480, 1), (900, .5), (2500, .06)),
          "ah": ((700, 1), (1150, .6), (2700, .12)), "mm": ((250, 1), (1000, .06), (2100, .03))}


def hum(x, stretch, seed, vowels):
    """The tune as many throats would hold it, moving slowly from vowel to vowel."""
    r = np.random.default_rng(seed + 9)
    y = smear(band(x, 90, 1500), stretch, .28, seed)
    t = np.arange(len(y)) / SR
    y = np.interp(t + .0016 * np.sin(2 * np.pi * 4.7 * t) + .003 * np.sin(2 * np.pi * .31 * t), t, y)
    # Overtones for the formants to shape.
    y = y / (rms(y) * 3)
    y = np.tanh(y * 1.6) + .35 * np.abs(y)
    y = band(y, 80)
    out = np.zeros_like(y)
    span = 5.5
    turn = np.interp(t, np.arange(0, t[-1] + 2 * span, span), np.cumsum(r.uniform(.4, 1.1, len(np.arange(0, t[-1] + 2 * span, span)))))
    for k, name in enumerate(vowels):
        voice = sum(g * signal.sosfilt(signal.butter(1, [f * .86, f * 1.16], "band", fs=SR, output="sos"), y) for f, g in VOWELS[name])
        gap = np.abs((turn - k + len(vowels) / 2) % len(vowels) - len(vowels) / 2)
        out += voice * np.clip(1 - gap, 0, 1)
    return out / rms(out)


def drone(n, tonic, seed):
    """Tonic and tritone, low, beating against each other."""
    r = np.random.default_rng(seed)
    t = np.arange(n) / SR
    base = 261.626 * 2 ** (tonic / 12)
    while base > 300:  # the radio has no bass below about 200 Hz
        base /= 2
    y = sum(g * np.sin(2 * np.pi * base * m * (1 + d) * t + r.uniform(0, 6))
            for m, g, d in ((1, 1, 0), (1, .8, .006), (2 ** .5, .55, 0), (2 ** .5, .5, -.007), (2, .4, .003), (2 * 2 ** .5, .3, .004), (4, .12, -.004)))
    return y * (.7 + .3 * np.sin(2 * np.pi * .11 * t)) / rms(y)


def hall(x, secs, seed, backwards=False):
    n = int(secs * SR)
    ir = np.random.default_rng(seed).standard_normal(n) * np.exp(-np.linspace(0, 6.5, n))
    ir = band(ir, 200, 2600)
    if backwards:
        ir = ir[::-1]
    y = signal.fftconvolve(x, ir)[:len(x)]
    return y / rms(y)


def turned(x, secs, every, seed):
    """Every few seconds a stretch of the song plays the wrong way round."""
    r = np.random.default_rng(seed)
    y, f = x.copy(), int(.05 * SR)
    ramp = np.linspace(0, 1, f)
    i = int(every * SR * .6)
    while i + int(secs * 1.5 * SR) < len(x):
        n = int(secs * r.uniform(.6, 1.4) * SR)
        bit = x[i:i + n][::-1].copy()
        y[i:i + n] = bit
        for e in (i, i + n):  # hide the joins
            y[e - f:e] *= ramp[::-1]
            y[e:e + f] *= ramp
        i += n + int(every * r.uniform(.6, 1.4) * SR)
    return y


def mix(*layers):
    n = min(len(x) for x, _ in layers)
    return sum(x[:n] / rms(x[:n]) * g for x, g in layers)


def ages(x, seed):
    r = np.random.default_rng(seed)
    tonic, major = key_of(x)
    secs = len(x) / SR
    spots = lambda n: np.sort(r.uniform(.08, .92, n)) * secs
    one = sag(tape(x, .975, .006, .0012, seed), spots(3), .35)
    sour = darken(x, tonic, major)
    two = tape(sour, .9, .009, .0015, seed + 1)
    two = mix((sag(two, spots(3), .5), 1), (hum(tape(sour, .9, 0, 0, 1), 1., seed, ["mm", "oo"]), .22))
    late = stick(sour, [s for k, s in enumerate(spots(4)) if s > 2], .62, 4)
    slow = tape(late, .78, .012, .002, seed + 2)
    three = mix((slow, 1), (tape(late, .78 * 2 ** (-.5 / 12), .012, .002, seed + 2), .42),
                (hum(slow, 1., seed + 1, ["mm", "oh", "oo"]), .5), (hall(slow, 1.6, seed, True), .35),
                (drone(len(slow), tonic - 12 * np.log2(1 / .78), seed), .28))
    last = tape(turned(sour, 2.6, 7., seed), .56, .016, .003, seed + 3)
    four = mix((band(last, 120, 2600), .75), (hum(tape(sour, .56, 0, 0, 1), 1., seed + 2, ["oo", "ah", "oh", "mm"]), 1.),
               (hall(last, 2.6, seed + 1, True), .5), (drone(len(last), tonic - 12 * np.log2(1 / .56), seed + 1), .35))
    print(f"  {NOTES[tonic]} {'major' if major else 'minor'}")
    return [one, two, three, four]


def finish(y, like):
    """As loud as the original, soft-limited, with short fades at both ends."""
    y = band(y - y.mean(), 40)
    y *= rms(like) / rms(y)
    y = np.tanh(y / .9) * .9
    y *= rms(like) / rms(y)
    a, b = int(.05 * SR), int(1.5 * SR)
    y[:a] *= np.linspace(0, 1, a)
    y[-b:] *= np.linspace(1, 0, b) ** 2
    return np.clip(y, -.98, .98)


def song(n):
    x = read(os.path.join(MUSIC, f"hold_music_{n}.ogg"))
    for k, y in enumerate(ages(x, 100 * n), 1):
        write(os.path.join(MUSIC, f"hold_music_{n}_age{k}.ogg"), finish(y, x))


if __name__ == "__main__":
    with ProcessPoolExecutor(3) as pool:
        list(pool.map(song, (1, 2, 3)))
    path = os.path.join(ROOT, "assets", "audio", "manifest.json")
    manifest = json.load(open(path))
    for n in (1, 2, 3):
        for k in (1, 2, 3, 4):
            manifest[f"hold_music_{n}_age{k}"] = [f"res://assets/audio/music/hold_music_{n}_age{k}.ogg"]
    with open(path, "w") as f:
        json.dump(dict(sorted(manifest.items())), f, indent="\t")
        f.write("\n")

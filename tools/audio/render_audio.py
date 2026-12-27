#!/usr/bin/env python3
"""Renders every sound in Eldritch Engine Co. from code: no samples, no licences to track.

    pip install numpy scipy        # plus ffmpeg on PATH for the .ogg files
    python3 tools/audio/render_audio.py            # everything
    python3 tools/audio/render_audio.py crush step # only ids that contain these words

Writes assets/audio/{sfx,amb,music,voice}/ and assets/audio/manifest.json, which the
Sfx autoload reads to find each sound's variants. Every sound is seeded, so a re-render
gives the same files. To replace a sound with a recording, drop the file in the same
folder with the same name (or add variants and list them in the manifest).

Sounds are rendered dry and mono. Room reverb, the PA speaker filter and the radio
filter are Godot audio buses (see scripts/autoload/sfx.gd), so a new area can change
the room without re-rendering anything.
"""
import json
import os
import shutil
import subprocess
import sys

import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 32000
ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "audio")
manifest: dict = {}
_filters = sys.argv[1:]


# --- Building blocks -----------------------------------------------------------------

def t_axis(dur):
    return np.arange(int(dur * SR)) / SR


def rng_for(name, i=0):
    return np.random.default_rng(abs(hash_str(f"{name}:{i}")) % (2**32))


def hash_str(s):
    h = 2166136261
    for c in s.encode():
        h = ((h ^ c) * 16777619) & 0xFFFFFFFF
    return h


def white(n, r):
    return r.uniform(-1, 1, n)


def brown(n, r):
    x = np.cumsum(r.uniform(-1, 1, n))
    x = signal.lfilter([1, -1], [1, -0.995], x)  # remove drift
    return x / (np.max(np.abs(x)) + 1e-9)


def pink(n, r):
    w = r.standard_normal(n)
    b = [0.049922035, -0.095993537, 0.050612699, -0.004408786]
    a = [1, -2.494956002, 2.017265875, -0.522189400]
    x = signal.lfilter(b, a, w)
    return x / (np.max(np.abs(x)) + 1e-9)


def lp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, min(f, SR * 0.45), "low", fs=SR, output="sos"), x)


def hp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, f, "high", fs=SR, output="sos"), x)


def bp(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, min(hi, SR * 0.45)], "band", fs=SR, output="sos"), x)


def reson(x, f, q):
    b, a = signal.iirpeak(min(f, SR * 0.45), q, fs=SR)
    return signal.lfilter(b, a, x)


def sweep_lp(x, f0, f1):
    """One-pole low-pass whose cutoff glides from f0 to f1 (per-sample coefficients)."""
    f = np.geomspace(max(f0, 20), max(f1, 20), len(x))
    k = 1 - np.exp(-2 * np.pi * f / SR)
    y = np.empty_like(x)
    s = 0.0
    for i in range(len(x)):
        s += (x[i] - s) * k[i]
        y[i] = s
    return y


def env_exp(t, decay, attack=0.002):
    e = np.exp(-t * decay)
    if attack > 0:
        e *= np.clip(t / attack, 0, 1)
    return e


def osc(freq, t, shape="sine", phase=0.0):
    """freq may be a scalar or an array (glides)."""
    if np.ndim(freq) == 0:
        ph = 2 * np.pi * freq * t + phase
    else:
        ph = 2 * np.pi * np.cumsum(freq) / SR + phase
    if shape == "sine":
        return np.sin(ph)
    if shape == "saw":
        return 2 * ((ph / (2 * np.pi)) % 1.0) - 1
    if shape == "square":
        return np.sign(np.sin(ph))
    if shape == "tri":
        return 2 * np.abs(2 * ((ph / (2 * np.pi)) % 1.0) - 1) - 1
    raise ValueError(shape)


def modes(t, freqs, decays, amps, r, wobble=0.0):
    """Struck-object resonances: a bank of decaying sines with random phases."""
    y = np.zeros_like(t)
    for f, d, a in zip(freqs, decays, amps):
        fm = f * (1 + wobble * np.sin(2 * np.pi * r.uniform(3, 7) * t)) if wobble else f
        y += a * osc(fm, t, phase=r.uniform(0, 2 * np.pi)) * np.exp(-t * d)
    return y


def place(buf, x, at):
    i = int(at * SR)
    if i >= len(buf):
        return
    n = min(len(x), len(buf) - i)
    buf[i:i + n] += x[:n]


def fade(x, fin=0.002, fout=0.01):
    x = x.copy()
    a, b = int(fin * SR), int(fout * SR)
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def norm(x, peak_db=-1.0):
    m = np.max(np.abs(x)) + 1e-9
    return x / m * 10 ** (peak_db / 20)


def softclip(x, drive=1.0):
    return np.tanh(x * drive) / np.tanh(drive)


def make_loop(x, xfade):
    """Crossfades the tail over the head so the file loops without a click."""
    n = int(xfade * SR)
    body = x[:-n].copy()
    ramp = np.sin(np.linspace(0, np.pi / 2, n)) ** 2
    body[:n] = body[:n] * ramp + x[-n:] * (1 - ramp)
    return body


def simple_reverb(x, size=0.6, decay=1.2, mix=0.25, r=None):
    """A short synthetic room, used only inside music so the radio has some air."""
    r = r or np.random.default_rng(1)
    n = int(decay * SR)
    ir = r.standard_normal(n) * np.exp(-np.arange(n) / SR * 6.9 / decay)
    ir = lp(ir, 5000 * size + 1500)
    ir /= np.sqrt(np.sum(ir ** 2))
    wet = signal.fftconvolve(x, ir)[:len(x)]
    return x * (1 - mix) + wet * mix * 0.6


# --- Output --------------------------------------------------------------------------

def wanted(sound_id):
    return not _filters or any(f in sound_id for f in _filters)


def save_wav(folder, sound_id, variants, peak_db=-1.0):
    os.makedirs(os.path.join(OUT, folder), exist_ok=True)
    paths = []
    for i, x in enumerate(variants):
        name = f"{sound_id}_{i + 1}.wav" if len(variants) > 1 else f"{sound_id}.wav"
        y = (np.clip(norm(fade(x), peak_db), -1, 1) * 32767).astype(np.int16)
        wavfile.write(os.path.join(OUT, folder, name), SR, y)
        paths.append(f"res://assets/audio/{folder}/{name}")
    manifest[sound_id] = paths


def save_ogg(folder, sound_id, x, peak_db=-1.0, loop=False, quality=4):
    os.makedirs(os.path.join(OUT, folder), exist_ok=True)
    tmp = os.path.join(OUT, folder, f".{sound_id}.wav")
    y = np.clip(norm(x if loop else fade(x), peak_db), -1, 1)
    wavfile.write(tmp, SR, (y * 32767).astype(np.int16))
    dst = os.path.join(OUT, folder, f"{sound_id}.ogg")
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", tmp, "-c:a", "libvorbis",
                    "-q:a", str(quality), dst], check=True)
    os.remove(tmp)
    manifest[sound_id] = [f"res://assets/audio/{folder}/{sound_id}.ogg"]


SOUNDS = []


def sound(fn):
    SOUNDS.append(fn)
    return fn


# --- Wrecking -------------------------------------------------------------------------

@sound
def spanner_turn():
    """A quarter turn of a stiff bolt: threads grinding, a little squeak, the jaw clicking."""
    out = []
    for i in range(5):
        r = rng_for("spanner", i)
        dur = r.uniform(0.16, 0.22)
        t = t_axis(dur)
        # Stick-slip friction: a pulse train at a wobbling rate, through metal resonances.
        rate = r.uniform(55, 85) * (1 + 0.25 * np.sin(2 * np.pi * r.uniform(4, 9) * t))
        pulses = (np.diff(np.floor(np.cumsum(rate) / SR), prepend=0) > 0).astype(float)
        grind = signal.lfilter([1], [1, -0.6], pulses * r.uniform(0.6, 1.0, len(t)))
        grind = reson(grind, r.uniform(1800, 2600), 6) + 0.6 * reson(grind, r.uniform(3800, 5200), 8)
        squeak = osc(r.uniform(700, 1100) * (1 + 0.15 * t / dur), t) * np.sin(np.pi * t / dur) ** 2
        body = grind * 0.8 + squeak * r.uniform(0.05, 0.18)
        body *= np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 0.5
        jaw = modes(t, [2900, 4700, 7100], [90, 120, 160], [0.5, 0.3, 0.2], r) * (t < 0.08)
        out.append(body + jaw * 0.4 + 0.15 * hp(white(len(t), r), 3000) * env_exp(t, 30))
    save_wav("sfx", "spanner_turn", out)


@sound
def ratchet_click():
    """One pawl click of a ratchet: sharp, bright, with a tiny ring."""
    out = []
    for i in range(6):
        r = rng_for("ratchet", i)
        t = t_axis(0.06)
        click = hp(white(len(t), r), 2500) * env_exp(t, 260, 0.0003)
        ring = modes(t, [r.uniform(3300, 3900), r.uniform(5600, 6400), 8800], [140, 180, 260],
                     [0.5, 0.35, 0.2], r)
        thump = osc(r.uniform(400, 520), t) * env_exp(t, 160)
        out.append(click * 0.9 + ring * 0.5 + thump * 0.25)
    save_wav("sfx", "ratchet_click", out)


@sound
def bolt_pop():
    """The bolt lets go: a dry crack, a scrape of thread and a bright tink."""
    out = []
    for i in range(4):
        r = rng_for("bolt_pop", i)
        t = t_axis(0.35)
        crack = bp(white(len(t), r), 1500, 9000) * env_exp(t, 90, 0.0005)
        scrape_t = np.clip(t - 0.01, 0, None)
        scrape = reson(white(len(t), r), r.uniform(2500, 3500), 3) * np.exp(-scrape_t * 25) * (t > 0.01)
        tink = modes(t, np.array([1, 2.41, 3.9, 5.2]) * r.uniform(2100, 2700), [14, 18, 26, 34],
                     [0.5, 0.35, 0.2, 0.1], r)
        out.append(crack * 0.7 + scrape * 0.25 + tink * 0.45)
    save_wav("sfx", "bolt_pop", out)


@sound
def bolt_clink():
    """A loose bolt bouncing on concrete: two to four little hits, each quieter."""
    out = []
    for i in range(6):
        r = rng_for("bolt_clink", i)
        t_all = t_axis(0.7)
        y = np.zeros_like(t_all)
        at, gap, amp = 0.0, r.uniform(0.11, 0.17), 1.0
        base = r.uniform(3000, 4200)
        for _ in range(r.integers(2, 5)):
            t = t_axis(0.25)
            hit = modes(t, np.array([1, 1.47, 2.09, 2.83]) * base * r.uniform(0.97, 1.03),
                        [30, 40, 55, 70], [0.6, 0.35, 0.25, 0.15], r)
            hit += hp(white(len(t), r), 4000) * env_exp(t, 400, 0.0002) * 0.6
            place(y, hit * amp, at)
            at += gap
            gap *= r.uniform(0.5, 0.7)
            amp *= r.uniform(0.35, 0.55)
        out.append(y)
    save_wav("sfx", "bolt_clink", out)


@sound
def part_detach():
    """A part comes free: a heavy metal knock with a rattle of loose bits."""
    out = []
    for i in range(4):
        r = rng_for("detach", i)
        t = t_axis(0.8)
        knock = modes(t, np.array([1, 1.8, 2.7, 4.1, 5.9]) * r.uniform(110, 170),
                      [12, 16, 22, 30, 40], [0.8, 0.5, 0.35, 0.2, 0.12], r)
        thud = osc(r.uniform(60, 80) * np.exp(-t * 3), t) * env_exp(t, 18)
        rattle = np.zeros_like(t)
        for k in range(r.integers(4, 8)):
            tt = t_axis(0.08)
            place(rattle, modes(tt, [r.uniform(1500, 4000)], [60], [1], r) * r.uniform(0.1, 0.35),
                  r.uniform(0.03, 0.3))
        dust = lp(white(len(t), r), 1200) * env_exp(t, 14) * 0.3
        out.append(knock * 0.6 + thud * 0.8 + rattle + dust)
    save_wav("sfx", "part_detach", out)


def _impact(name, count, base_range, ratios, decay, noise_lp, thud_f, sheet=0.0):
    out = []
    for i in range(count):
        r = rng_for(name, i)
        t = t_axis(1.0 / max(decay[0] / 12, 0.6) + 0.2)
        base = r.uniform(*base_range)
        jitter = r.uniform(0.96, 1.04, len(ratios))
        y = modes(t, np.array(ratios) * base * jitter,
                  np.linspace(decay[0], decay[1], len(ratios)) * r.uniform(0.85, 1.15),
                  np.linspace(1, 0.2, len(ratios)), r, wobble=sheet)
        y += lp(white(len(t), r), noise_lp) * env_exp(t, 45, 0.0005) * 0.8
        y += osc(thud_f * np.exp(-t * 4), t) * env_exp(t, 22) * 0.9
        out.append(y)
    return out


@sound
def clunk():
    """Heavy, mostly dull impact (engines, wheels, blocks)."""
    save_wav("sfx", "clunk", _impact("clunk", 5, (90, 140), [1, 1.6, 2.3, 3.4, 4.6], (14, 40), 900, 55))


@sound
def clang():
    """Sheet metal (doors, bonnets, panels): bright, wobbly and long."""
    save_wav("sfx", "clang", _impact("clang", 5, (160, 240), [1, 1.37, 2.03, 2.61, 3.48, 4.73, 6.11],
                                      (6, 18), 3000, 70, sheet=0.012))


@sound
def thump():
    """Soft or rubbery thing (tyres, seats) landing."""
    out = []
    for i in range(4):
        r = rng_for("thump", i)
        t = t_axis(0.45)
        body = osc(r.uniform(70, 95) * np.exp(-t * 6), t) * env_exp(t, 16, 0.003)
        slap = lp(white(len(t), r), 1800) * env_exp(t, 50, 0.001)
        bounce = np.zeros_like(t)
        place(bounce, (osc(r.uniform(80, 100), t_axis(0.2)) * env_exp(t_axis(0.2), 30)) * 0.3, r.uniform(0.16, 0.24))
        out.append(body + slap * 0.5 + bounce)
    save_wav("sfx", "thump", out)


@sound
def pickup():
    """Hands grabbing a part: glove on metal and a short lift."""
    out = []
    for i in range(4):
        r = rng_for("pickup", i)
        t = t_axis(0.22)
        rustle = bp(white(len(t), r), 800, 5000) * (np.abs(lp(white(len(t), r), 40)) * 6) * env_exp(t, 14, 0.01)
        touch = modes(t, np.array([1, 2.2, 3.7]) * r.uniform(500, 800), [40, 60, 80], [0.4, 0.2, 0.1], r)
        out.append(rustle * 0.7 + touch * 0.5)
    save_wav("sfx", "pickup", out)


@sound
def throw():
    """A part leaving your hands: a quick whoosh."""
    out = []
    for i in range(3):
        r = rng_for("throw", i)
        t = t_axis(0.3)
        x = white(len(t), r)
        y = sweep_lp(x, 500, 3500) * np.sin(np.pi * t / 0.3) ** 2
        out.append(y)
    save_wav("sfx", "throw", out)


@sound
def step():
    """Work boots on dusty concrete. Heel then toe, with grit."""
    out = []
    for i in range(8):
        r = rng_for("step", i)
        t = t_axis(0.22)
        heel = lp(white(len(t), r), 700) * env_exp(t, 55, 0.001) + osc(r.uniform(85, 110), t) * env_exp(t, 45) * 0.5
        toe_at = r.uniform(0.045, 0.07)
        tt = np.clip(t - toe_at, 0, None)
        toe = lp(white(len(t), r), 1400) * np.exp(-tt * 70) * (t > toe_at) * 0.5
        grit = hp(white(len(t), r), 3000) * (r.uniform(0, 1, len(t)) > 0.985) * env_exp(t, 18) * 0.5
        scuff = bp(white(len(t), r), 1500, 6000) * np.exp(-tt * 25) * (t > toe_at) * r.uniform(0.05, 0.2)
        out.append(heel + toe + grit + scuff)
    save_wav("sfx", "step", out)


@sound
def landing():
    """Boots landing after a drop or jump."""
    r = rng_for("landing")
    t = t_axis(0.35)
    y = lp(white(len(t), r), 600) * env_exp(t, 25, 0.001) + osc(70, t) * env_exp(t, 20) * 0.7
    y += hp(white(len(t), r), 2500) * (r.uniform(0, 1, len(t)) > 0.97) * env_exp(t, 12) * 0.4
    save_wav("sfx", "landing", [y])


# --- The Chute, the crusher and the bays ---------------------------------------------

@sound
def chute_swallow():
    """The hopper takes a part: a scrape down the throat and a rumble far below."""
    out = []
    for i in range(3):
        r = rng_for("chute", i)
        t = t_axis(1.4)
        scrape = sweep_lp(white(len(t), r), 4000, 600) * env_exp(t, 4, 0.02)
        scrape = reson(scrape, r.uniform(900, 1300), 2) * 0.5 + scrape * 0.3
        rumble = lp(brown(len(t), r), 160) * np.sin(np.pi * np.clip(t / 1.4, 0, 1)) * 1.4
        knock = np.zeros_like(t)
        for k in range(3):
            tt = t_axis(0.3)
            place(knock, modes(tt, [r.uniform(70, 120), r.uniform(200, 300)], [14, 20], [1, 0.4], r) * (0.6 - k * 0.15),
                  0.25 + k * r.uniform(0.2, 0.3))
        out.append(scrape + rumble + knock * 0.8)
    save_wav("sfx", "chute_swallow", out)


@sound
def cash():
    """The Chute's payout: an old mechanical register, a ka-chunk and a bell."""
    out = []
    for i in range(3):
        r = rng_for("cash", i)
        t = t_axis(1.0)
        clack = np.zeros_like(t)
        for k, at in enumerate([0.0, 0.05, 0.085]):
            tt = t_axis(0.08)
            place(clack, (bp(white(len(tt), r), 600, 5000) * env_exp(tt, 120, 0.0005)
                          + modes(tt, [r.uniform(800, 1400)], [80], [0.5], r)) * (0.8 - k * 0.15), at)
        ring_t = np.clip(t - 0.12, 0, None)
        bell_f = r.uniform(2150, 2250)
        bell = modes(ring_t, np.array([1, 2.0, 2.76, 5.4]) * bell_f, [4.5, 6, 8, 12], [0.6, 0.2, 0.25, 0.08], r) * (t > 0.12)
        bell *= 1 + 0.1 * np.sin(2 * np.pi * 7 * t)
        out.append(clack * 0.8 + bell * 0.55)
    save_wav("sfx", "cash", out)


@sound
def crush():
    """The crusher eats a shell: hydraulics build, metal folds, glass pops, a final slam."""
    r = rng_for("crush")
    dur = 3.4
    t = t_axis(dur)
    n = len(t)
    motor_f = 48 + 30 * np.clip(t / 1.2, 0, 1) - 12 * np.clip((t - 2.2) / 1.0, 0, 1)
    motor = lp(osc(motor_f, t, "saw") + 0.5 * osc(motor_f * 2.01, t, "saw"), 400) * 0.35
    motor *= np.clip(t / 0.25, 0, 1) * np.clip((dur - t) / 0.6, 0, 1)
    hiss = bp(white(n, r), 2500, 9000) * 0.12 * np.clip(t / 0.4, 0, 1) * np.clip((2.6 - t) / 0.3, 0, 1)
    groan_f = 180 + 120 * np.sin(np.pi * np.clip((t - 0.5) / 2.0, 0, 1))
    groan = reson(white(n, r), 300, 1.5) * 0.0
    groan += osc(groan_f + 8 * np.sin(2 * np.pi * 5 * t), t, "saw")
    groan = bp(groan, 150, 1600) * np.sin(np.pi * np.clip((t - 0.4) / 2.2, 0, 1)) * 0.3
    crunch = np.zeros(n)
    k_times = np.sort(r.uniform(0.45, 2.6, 70) ** 1.0)
    for at in k_times:
        tt = t_axis(0.3)
        f = r.uniform(150, 2500)
        hit = modes(tt, [f, f * r.uniform(1.4, 2.2), f * r.uniform(2.5, 3.8)], [30, 45, 60], [1, 0.5, 0.3], r)
        hit += bp(white(len(tt), r), 500, 6000) * env_exp(tt, 90, 0.0005) * 0.8
        dens = np.sin(np.pi * np.clip((at - 0.45) / 2.15, 0, 1))
        place(crunch, hit * r.uniform(0.15, 0.5) * (0.4 + dens), at)
    glass = np.zeros(n)
    for at in r.uniform(0.9, 1.6, 3):
        tt = t_axis(0.6)
        shards = np.zeros(len(tt))
        for k in range(12):
            st = t_axis(0.1)
            place(shards, modes(st, [r.uniform(3500, 9000)], [50], [1], r) * r.uniform(0.2, 0.6), r.uniform(0, 0.35))
        shards += hp(white(len(tt), r), 4000) * env_exp(tt, 25, 0.0005) * 0.6
        place(glass, shards * 0.35, at)
    slam_t = np.clip(t - 2.55, 0, None)
    slam = (osc(45 * np.exp(-slam_t * 2), t) * np.exp(-slam_t * 5) * 1.4
            + lp(white(n, r), 900) * np.exp(-slam_t * 15) * 0.8) * (t > 2.55)
    slam += modes(slam_t, np.array([1, 1.5, 2.2, 3.1]) * 95, [5, 7, 9, 12], [0.5, 0.3, 0.2, 0.15], r) * (t > 2.55)
    y = motor + hiss + groan + crunch + glass + slam
    save_wav("sfx", "crush", [softclip(y * 0.8, 1.5)])


@sound
def car_rise():
    """A new car rising out of the floor on the lift: motor whine, chains, a stop."""
    r = rng_for("car_rise")
    dur = 2.6
    t = t_axis(dur)
    n = len(t)
    whine_f = 95 + 25 * np.clip(t / 0.4, 0, 1)
    motor = lp(osc(whine_f, t, "saw") + 0.4 * osc(whine_f * 3.02, t, "saw"), 1100)
    motor *= np.clip(t / 0.15, 0, 1) * np.clip((2.1 - t) / 0.2, 0, 1) * 0.35
    chain = np.zeros(n)
    at = 0.1
    while at < 2.0:
        tt = t_axis(0.05)
        place(chain, modes(tt, [r.uniform(1800, 2600)], [120], [1], r) * r.uniform(0.15, 0.3), at)
        at += r.uniform(0.07, 0.11)
    hiss = bp(white(n, r), 3000, 8000) * 0.08 * np.clip((t - 1.9) / 0.05, 0, 1) * np.exp(-np.clip(t - 1.9, 0, None) * 4)
    stop_t = np.clip(t - 2.1, 0, None)
    stop = (modes(stop_t, [110, 210, 380], [10, 14, 20], [1, 0.5, 0.3], r) + lp(white(n, r), 800) * np.exp(-stop_t * 30)) * (t > 2.1)
    save_wav("sfx", "car_rise", [motor + chain + hiss + stop * 0.7])


@sound
def scrap_charge():
    """Holding the button to scrap a shell: a hydraulic pump building pressure for one second."""
    r = rng_for("scrap_charge")
    dur = 1.05
    t = t_axis(dur)
    f = 70 + 110 * (t / dur) ** 1.5
    pump = sweep_lp(osc(f, t, "saw") + 0.15 * osc(f * 2, t, "square"), 900, 2400)
    flutter = 1 + 0.3 * np.sin(2 * np.pi * (8 + 10 * t / dur) * t)
    hiss = bp(white(len(t), r), 2000, 7000) * (t / dur) ** 2 * 0.25
    y = (pump * flutter * 0.5 + hiss) * np.clip(t / 0.05, 0, 1)
    save_wav("sfx", "scrap_charge", [y])


# --- Workshop props and UI ------------------------------------------------------------

@sound
def clock_punch():
    """Punching the time clock: the card slams in, the stamp chunks, a little bell."""
    r = rng_for("clock_punch")
    t = t_axis(0.9)
    y = np.zeros_like(t)
    tt = t_axis(0.12)
    place(y, bp(white(len(tt), r), 1500, 7000) * env_exp(tt, 80) * 0.4, 0.0)  # card slides in
    place(y, (lp(white(len(tt), r), 2000) * env_exp(tt, 60, 0.0005) + modes(tt, [320, 760], [40, 60], [0.8, 0.4], r)), 0.11)
    place(y, modes(tt, [1200, 2900], [70, 90], [0.6, 0.3], r) * 0.6, 0.17)
    bt = t_axis(0.7)
    place(y, modes(bt, np.array([1, 2.76, 5.4]) * 1560, [7, 10, 16], [0.5, 0.15, 0.05], r), 0.2)
    save_wav("sfx", "clock_punch", [y])


@sound
def terminal_beep():
    """The catalogue terminal waking up: a relay click and a square-wave beep."""
    r = rng_for("terminal_beep")
    t = t_axis(0.25)
    beep = lp(osc(1180, t, "square"), 4000) * (t > 0.03) * (t < 0.15) * 0.4
    click = bp(white(len(t), r), 1000, 6000) * env_exp(t, 200, 0.0003)
    save_wav("sfx", "terminal_beep", [click + beep])


@sound
def ui_click():
    """Menus and buttons: a soft relay tick."""
    out = []
    for i in range(3):
        r = rng_for("ui_click", i)
        t = t_axis(0.05)
        out.append(bp(white(len(t), r), 1500, 7000) * env_exp(t, 250, 0.0003)
                   + modes(t, [r.uniform(2200, 2600)], [120], [0.4], r))
    save_wav("sfx", "ui_click", out)


@sound
def cash_tick():
    """The HUD cash counter rolling over: one mechanical digit."""
    r = rng_for("cash_tick")
    t = t_axis(0.04)
    y = bp(white(len(t), r), 2000, 8000) * env_exp(t, 300, 0.0002) + modes(t, [3100], [150], [0.3], r)
    save_wav("sfx", "cash_tick", [y])


@sound
def deny():
    """Can't do that: a short, dull, two-pulse buzz. Annoyed, never alarming."""
    t = t_axis(0.3)
    gate = ((t < 0.09) | ((t > 0.13) & (t < 0.22))).astype(float)
    gate = lp(gate, 200)
    y = lp(osc(110, t, "square") + osc(165.5, t, "square") * 0.5, 1200) * gate * 0.5
    save_wav("sfx", "deny", [y])


@sound
def purchase():
    """Buying from the catalogue: a stamp and a delivery-hatch thunk."""
    r = rng_for("purchase")
    t = t_axis(1.2)
    y = np.zeros_like(t)
    tt = t_axis(0.15)
    place(y, lp(white(len(tt), r), 1500) * env_exp(tt, 60, 0.0005) + modes(tt, [210, 480], [30, 45], [0.6, 0.3], r), 0.0)
    ring = t_axis(1.0)
    for k, f in enumerate([1046.5, 1318.5, 1568.0]):
        place(y, modes(ring, [f, f * 4.0], [5, 14], [0.3, 0.05], r), 0.12 + k * 0.08)
    place(y, (lp(white(len(tt), r), 700) * env_exp(tt, 40) + osc(65, tt) * env_exp(tt, 25)) * 0.9, 0.6)
    save_wav("sfx", "purchase", [y])


# --- Prop: the PA ---------------------------------------------------------------------

def _vibes(t, f, decay=2.2, r=None):
    r = r or np.random.default_rng(0)
    trem = 1 + 0.18 * np.sin(2 * np.pi * 5.5 * t)
    return (osc(f, t) * 0.7 + osc(f * 4.0, t) * 0.12 * np.exp(-t * 8) + osc(f * 10.0, t) * 0.03 * np.exp(-t * 20)) \
        * np.exp(-t * decay) * np.clip(t / 0.003, 0, 1) * trem


@sound
def pa_chime():
    """Prop is about to speak: a two-note ding-dong, friendly and a touch too slow."""
    t = t_axis(2.4)
    y = np.zeros_like(t)
    place(y, _vibes(t_axis(2.0), 659.3, 1.8), 0.0)   # E5
    place(y, _vibes(t_axis(2.0), 523.3, 1.6), 0.55)  # C5
    save_wav("voice", "pa_chime", [simple_reverb(y, mix=0.15)])


@sound
def pa_click():
    """The PA mic keying on and off: a pop and a breath of line hiss."""
    out = []
    for i, (d, h) in enumerate([(0.35, 0.25), (0.25, 0.12)]):
        r = rng_for("pa_click", i)
        t = t_axis(d)
        pop = osc(90 * np.exp(-t * 30), t) * env_exp(t, 40, 0.0005) + bp(white(len(t), r), 300, 4000) * env_exp(t, 150) * 0.6
        hiss = bp(white(len(t), r), 1000, 6000) * h * np.exp(-t * 6) * np.clip(t / 0.01, 0, 1)
        hum = (osc(50, t) * 0.3 + osc(150, t) * 0.15) * np.exp(-t * 6) * 0.5
        out.append(pop + hiss + hum)
    manifest_paths = []
    save_wav("voice", "pa_click", out)
    # Split into two ids so code can ask for on/off by name.
    manifest["pa_on"] = [manifest["pa_click"][0]]
    manifest["pa_off"] = [manifest["pa_click"][1]]
    del manifest["pa_click"]


@sound
def quota_jingle():
    """A quota set done: a bright corporate arpeggio on the vibes. Slightly too pleased."""
    t = t_axis(3.2)
    y = np.zeros_like(t)
    notes = [523.3, 659.3, 784.0, 1046.5, 880.0, 1046.5]  # C E G C A C
    times = [0, 0.13, 0.26, 0.39, 0.62, 0.78]
    for f, at in zip(notes, times):
        place(y, _vibes(t_axis(2.4), f, 2.0) * (0.9 if at < 0.6 else 0.7), at)
    for f in [261.6, 329.6, 392.0, 440.0]:  # C6 chord bed
        place(y, _vibes(t_axis(2.4), f, 1.3) * 0.35, 0.78)
    save_wav("voice", "quota_jingle", [simple_reverb(y, mix=0.18)])


# Vowel formants (F1, F2, F3) for a mid-pitched adult voice.
VOWELS = {"a": (730, 1090, 2440), "e": (530, 1840, 2480), "i": (300, 2200, 2900),
          "o": (570, 840, 2410), "u": (440, 1020, 2240), "@": (500, 1500, 2500)}
CONSONANTS = ["", "", "m", "n", "l", "w", "b", "d", "g", "p", "t", "k", "s", "sh", "f", "h", "r", "y"]


def _syllable(r, f0, vowel, cons, dur):
    t = t_axis(dur)
    n = len(t)
    pitch = f0 * (1 + 0.04 * np.sin(2 * np.pi * 5 * t)) * (1 + r.uniform(-0.06, 0.06) * t / dur)
    ph = np.cumsum(pitch) / SR
    glottal = (ph % 1.0)
    glottal = (glottal < 0.4) * np.sin(np.pi * glottal / 0.4) ** 2  # Rosenberg-style pulse
    glottal = np.diff(glottal, prepend=0) * 20 + white(n, r) * 0.03
    F = VOWELS[vowel]
    v = reson(glottal, F[0], 5) * 1.0 + reson(glottal, F[1], 8) * 0.6 + reson(glottal, F[2], 10) * 0.25
    onset = 0.0
    c = np.zeros(n)
    if cons:
        ct = t_axis(0.06)
        cn = white(len(ct), r)
        if cons in ("s", "sh", "f", "h"):
            band = {"s": (4000, 9000), "sh": (1800, 5000), "f": (1500, 8000), "h": (500, 3000)}[cons]
            burst = bp(cn, *band) * np.sin(np.pi * ct / 0.06) * (0.5 if cons != "h" else 0.25)
            onset = 0.045
        elif cons in ("t", "k", "p", "d", "g", "b"):
            band = {"t": (2500, 7000), "d": (2000, 5000), "k": (1500, 4000), "g": (1000, 3000), "p": (400, 2000), "b": (200, 1500)}[cons]
            burst = bp(cn, *band) * env_exp(ct, 80, 0.001) * 0.6
            onset = 0.02
        else:  # nasals and approximants: a low, voiced murmur into the vowel
            burst = lp(np.diff((((np.cumsum(np.full(len(ct), f0)) / SR) % 1) < 0.4).astype(float), prepend=0) * 10, 600) * 0.4
            onset = 0.035
        place(c, burst, 0.0)
    vt = np.clip(t - onset * 0.7, 0, None)
    shape = np.clip(vt / 0.015, 0, 1) * np.clip((dur - t) / 0.03, 0, 1) * (t > onset * 0.7)
    return c + v * shape


@sound
def prop_babble():
    """Prop's text lines get a murmur over the PA, one syllable at a time, until Ash records the
    real voice. The PA bus adds the speaker filter; pitch moves per syllable at runtime."""
    out = []
    vowels = list(VOWELS)
    for i in range(36):
        r = rng_for("babble", i)
        out.append(_syllable(r, r.uniform(118, 132), vowels[i % len(vowels)], CONSONANTS[r.integers(len(CONSONANTS))],
                             r.uniform(0.09, 0.15)))
    save_wav("voice", "prop_syllable", out, peak_db=-3.0)


# --- Ambience -------------------------------------------------------------------------

@sound
def amb_room_tone():
    """The Workshop's air: ventilation, a fridge-like hum, the building breathing."""
    r = rng_for("room_tone")
    dur = 32.0
    t = t_axis(dur + 3)
    n = len(t)
    air = lp(pink(n, r), 900) * 0.5 + lp(brown(n, r), 200) * 0.6
    swell = 1 + 0.25 * np.sin(2 * np.pi * t / 11.0) + 0.15 * np.sin(2 * np.pi * t / 4.3 + 1)
    hum = (osc(50, t) * 0.08 + osc(100, t) * 0.05 + osc(150.3, t) * 0.02)
    duct = reson(white(n, r), 240, 6) * 0.05
    y = make_loop(air * swell + hum + duct, 3.0)
    save_ogg("amb", "amb_room_tone", y, peak_db=-3, loop=True)


@sound
def amb_fluoro():
    """One fluorescent tube: mains buzz with a faint, irregular crackle of the starter."""
    r = rng_for("fluoro")
    dur = 9.0
    t = t_axis(dur + 1)
    n = len(t)
    buzz = osc(100, t) * 0.5 + osc(200, t) * 0.3 + osc(300, t) * 0.15 + osc(400, t) * 0.08
    buzz = softclip(buzz * 2.0, 2.0) * 0.4
    hiss = bp(white(n, r), 3000, 9000) * 0.03
    crackle = (r.uniform(0, 1, n) > 0.9993) * r.uniform(0.2, 0.7, n)
    crackle = signal.lfilter([1], [1, -0.85], crackle)
    crackle = hp(crackle, 1500) * 0.8
    wob = 1 + 0.06 * np.sin(2 * np.pi * 0.37 * t)
    y = make_loop((buzz + hiss) * wob + crackle, 1.0)
    save_ogg("amb", "amb_fluoro", y, peak_db=-3, loop=True)


@sound
def amb_wind_doors():
    """Wind pressing on the locked roller doors: gusts and the slats ticking in their rails."""
    r = rng_for("wind")
    dur = 28.0
    t = t_axis(dur + 3)
    n = len(t)
    gust = np.clip(lp(brown(n, r), 0.4) * 3 + 0.5, 0.1, 1.5)
    wind = bp(pink(n, r), 150, 900) * gust + reson(white(n, r), 420, 12) * 0.04 * gust * (1 + 0.5 * np.sin(2 * np.pi * t / 7))
    rattle = np.zeros(n)
    for at in np.sort(r.uniform(0, dur, 40)):
        tt = t_axis(0.25)
        hits = np.zeros(len(tt))
        for k in range(r.integers(2, 6)):
            place(hits, modes(t_axis(0.08), [r.uniform(250, 600), r.uniform(900, 1500)], [40, 60], [1, 0.4], r) * r.uniform(0.3, 1), k * r.uniform(0.03, 0.06))
        g = gust[min(int(at * SR), n - 1)]
        place(rattle, hits * 0.25 * g, at)
    y = make_loop(wind + rattle, 3.0)
    save_ogg("amb", "amb_wind_doors", y, peak_db=-3, loop=True)


@sound
def amb_tension_drone():
    """The dread layer. Silent in the Workshop's first hour; the scare director turns it up later."""
    r = rng_for("drone")
    dur = 40.0
    t = t_axis(dur + 4)
    n = len(t)
    y = np.zeros(n)
    for f, a in [(36.7, 0.6), (55.0, 0.4), (55.4, 0.35), (77.8, 0.18), (110.7, 0.12), (146.8, 0.05)]:
        y += osc(f * (1 + 0.003 * np.sin(2 * np.pi * r.uniform(0.03, 0.1) * t)), t, "saw") * a
    y = lp(y, 380)
    breath = bp(pink(n, r), 200, 1200) * (0.5 + 0.5 * np.sin(2 * np.pi * t / 6.5)) ** 2 * 0.25
    metal = reson(white(n, r), 1730, 40) * 0.02 * (0.5 + 0.5 * np.sin(2 * np.pi * t / 13))
    y = make_loop(y * (0.8 + 0.2 * np.sin(2 * np.pi * t / 9)) + breath + metal, 4.0)
    save_ogg("amb", "amb_tension_drone", y, peak_db=-2, loop=True)


@sound
def amb_radio_static():
    """Between stations: crackle and hiss for the radio's tuning moments."""
    r = rng_for("static")
    t = t_axis(7.0)
    n = len(t)
    hiss = bp(white(n, r), 400, 6000)
    crackle = hp((r.uniform(0, 1, n) > 0.995) * r.uniform(-1, 1, n), 800) * 2
    whistle = osc(2400 + 600 * np.sin(2 * np.pi * 0.3 * t), t) * 0.05
    y = make_loop(hiss * (0.7 + 0.3 * np.sin(2 * np.pi * 1.3 * t)) + crackle + whistle, 1.0)
    save_ogg("amb", "amb_radio_static", y, peak_db=-4, loop=True)


@sound
def amb_one_shots():
    """Distant sounds placed around the room: the building settling and the lockdown outside."""
    # A knock on a far wall: three slow raps, muffled.
    out = []
    for i in range(3):
        r = rng_for("knock", i)
        t = t_axis(2.2)
        y = np.zeros_like(t)
        count = [2, 3, 3][i]
        at = 0.0
        for k in range(count):
            tt = t_axis(0.4)
            place(y, lp(modes(tt, [r.uniform(90, 130), r.uniform(260, 340)], [18, 25], [1, 0.4], r)
                         + lp(white(len(tt), r), 500) * env_exp(tt, 60) * 0.6, 700), at)
            at += r.uniform(0.45, 0.7)
        out.append(y)
    save_wav("amb", "distant_knock", out)

    out = []
    for i in range(3):
        r = rng_for("door_rattle", i)
        t = t_axis(1.8)
        y = np.zeros_like(t)
        for at in np.sort(r.uniform(0, 1.2, 25)):
            place(y, modes(t_axis(0.15), [r.uniform(180, 450), r.uniform(700, 1300)], [25, 40], [1, 0.5], r)
                  * r.uniform(0.2, 1) * np.sin(np.pi * min(at / 1.2, 1)), at)
        out.append(lp(y, 2500))
    save_wav("amb", "door_rattle", out)

    out = []
    for i in range(3):
        r = rng_for("creak", i)
        dur = r.uniform(1.2, 2.2)
        t = t_axis(dur)
        f = r.uniform(70, 140) * (1 + 0.3 * np.sin(np.pi * t / dur))
        rate = f * (1 + 0.1 * white(len(t), r))
        pulses = (np.diff(np.floor(np.cumsum(rate) / SR), prepend=0) > 0).astype(float)
        y = reson(pulses, r.uniform(500, 900), 4) + reson(pulses, r.uniform(1400, 2000), 6) * 0.5
        out.append(lp(y * np.sin(np.pi * t / dur) ** 1.5, 2500))
    save_wav("amb", "building_creak", out)

    out = []
    for i in range(3):
        r = rng_for("pipe", i)
        t = t_axis(2.0)
        y = np.zeros_like(t)
        at = 0.0
        for k in range(r.integers(3, 7)):
            place(y, modes(t_axis(0.3), [r.uniform(900, 1300), r.uniform(2400, 3000)], [25, 40], [1, 0.4], r) * r.uniform(0.4, 1), at)
            at += r.uniform(0.15, 0.35)
        out.append(y)
    save_wav("amb", "pipe_tick", out)

    out = []
    for i in range(2):
        r = rng_for("far_clang", i)
        t = t_axis(3.5)
        y = modes(t, np.array([1, 1.37, 2.03, 2.61, 3.48]) * r.uniform(90, 140), [1.2, 1.6, 2.2, 3, 4], [1, 0.6, 0.4, 0.3, 0.2], r, wobble=0.01)
        y += lp(white(len(t), r), 400) * env_exp(t, 30) * 0.5
        out.append(simple_reverb(lp(y, 1500), decay=2.5, mix=0.6, r=r))
    save_wav("amb", "far_clang", out)

    out = []
    for i in range(2):
        r = rng_for("radio_skip", i)
        t = t_axis(0.9)
        burst = bp(white(len(t), r), 500, 5000) * (np.abs(lp(white(len(t), r), 30)) * 5)
        squeal = osc(3000 - 2500 * t / 0.9, t) * 0.2
        out.append((burst + squeal) * np.sin(np.pi * t / 0.9) ** 0.5)
    save_wav("amb", "radio_skip", out)


# --- Music: what's on the radio -------------------------------------------------------
# Hold music. Prop's station plays it all day. Pleasant, a little too pleasant, and later
# it can detune and slow down (the radio player has a `warp` control for the scare director).

def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12)


def ep_note(f, dur, vel, r):
    """Electric piano: two-operator FM with a bell-like tine."""
    t = t_axis(dur + 1.2)
    idx = 2.2 * vel * np.exp(-t * 6) + 0.3
    mod = np.sin(2 * np.pi * f * t) * idx
    tine = np.sin(2 * np.pi * f * 14 * t) * 0.08 * np.exp(-t * 25) * vel
    car = np.sin(2 * np.pi * f * t + mod) + tine
    env = np.exp(-t * 1.6) * np.clip(t / 0.003, 0, 1)
    rel = np.clip((dur + 0.15 - t) / 0.15, 0, 1)
    return car * env * rel * vel * (1 + 0.08 * np.sin(2 * np.pi * 4.5 * t + r.uniform(0, 6)))


def bass_note(f, dur, vel):
    t = t_axis(dur + 0.2)
    y = osc(f, t) + 0.3 * osc(2 * f, t) * np.exp(-t * 6) + 0.1 * lp(osc(f, t, "saw"), 600)
    env = np.exp(-t * 2.5) * np.clip(t / 0.005, 0, 1) * np.clip((dur + 0.05 - t) / 0.05, 0, 1)
    return y * env * vel


def vibe_note(f, dur, vel, r):
    t = t_axis(dur + 1.6)
    return _vibes(t, f, 1.4, r) * vel * np.clip((dur + 1.0 - t) / 0.6, 0, 1)


def kick(r):
    t = t_axis(0.3)
    return osc(55 + 60 * np.exp(-t * 40), t) * env_exp(t, 14, 0.001)


def brush(r, length=0.25):
    t = t_axis(length)
    return bp(white(len(t), r), 2500, 9000) * np.sin(np.pi * t / length) ** 2 * 0.5


def rim(r):
    t = t_axis(0.12)
    return modes(t, [1700, 820], [60, 40], [0.6, 0.5], r) + bp(white(len(t), r), 2000, 7000) * env_exp(t, 150) * 0.4


# Chord = (root MIDI, list of intervals). Bossa-ish progressions, one per track.
TRACKS = {
    "hold_music_1": {"bpm": 112, "key": 0, "seed": 11, "prog": [
        (62, [0, 3, 7, 10]), (67, [0, 4, 7, 10, 14]), (60, [0, 4, 7, 11]), (60, [0, 4, 7, 11, 14]),
        (64, [0, 3, 7, 10]), (69, [0, 4, 7, 10, 13]), (62, [0, 3, 7, 10]), (67, [0, 4, 7, 10, 14])]},
    "hold_music_2": {"bpm": 98, "key": 0, "seed": 23, "prog": [
        (65, [0, 4, 7, 11]), (64, [0, 3, 7, 10]), (62, [0, 3, 7, 10]), (67, [0, 4, 7, 10]),
        (65, [0, 4, 7, 11, 14]), (70, [0, 4, 7, 10]), (69, [0, 3, 7, 10]), (67, [0, 5, 7, 10])]},
    "hold_music_3": {"bpm": 124, "key": 0, "seed": 37, "prog": [
        (60, [0, 4, 7, 9]), (57, [0, 3, 7, 10]), (62, [0, 3, 7, 10]), (67, [0, 4, 7, 10]),
        (64, [0, 3, 7, 10]), (57, [0, 4, 7, 10]), (62, [0, 3, 7, 10]), (67, [0, 4, 7, 10, 13])]},
}


def render_track(name, spec):
    r = np.random.default_rng(spec["seed"])
    beat = 60.0 / spec["bpm"]
    bar = beat * 4
    bars = len(spec["prog"]) * 3  # three passes, melody varies each pass
    total = bars * bar + 3.0
    mix = {k: np.zeros(int(total * SR)) for k in ("ep", "bass", "drums", "lead")}
    # Bossa comping rhythm in eighths, and a bass on 1 and the "and" of 2.
    comp = [0, 1.5, 3, 4.5, 6]
    for b in range(bars):
        root, ivs = spec["prog"][b % len(spec["prog"])]
        t0 = b * bar
        for k, at in enumerate(comp):
            vel = 0.55 if k % 2 == 0 else 0.45
            for iv in ivs[1:]:
                place(mix["ep"], ep_note(midi(root + iv - 12 + 12 * (iv < 5)), beat * 0.8, vel * r.uniform(0.85, 1.0), r) * 0.25,
                      t0 + at * beat / 2 + r.uniform(0, 0.012))
        place(mix["bass"], bass_note(midi(root - 24), beat * 1.4, 0.9), t0)
        place(mix["bass"], bass_note(midi(root - 24 + 7), beat * 0.9, 0.7), t0 + 1.5 * beat)
        place(mix["bass"], bass_note(midi(root - 24 + (12 if b % 2 else 7)), beat * 0.9, 0.6), t0 + 3 * beat)
        for q in range(8):
            place(mix["drums"], brush(r, beat * 0.45) * (0.6 if q % 2 else 0.35), t0 + q * beat / 2)
        place(mix["drums"], kick(r) * 0.7, t0)
        place(mix["drums"], kick(r) * 0.5, t0 + 2.5 * beat)
        for at in ([1.5, 3.5] if b % 2 == 0 else [1, 2.5, 3.5]):
            place(mix["drums"], rim(r) * 0.35, t0 + at * beat)
    # Melody: a phrase per two bars from chord tones, simple and hummable, repeated with variation.
    phrases = []
    for p in range(len(spec["prog"]) // 2):
        root, ivs = spec["prog"][p * 2]
        rhythm = [0, 1, 1.5, 2.5, 4, 5, 5.5] if p % 2 == 0 else [0, 0.5, 1.5, 3, 4.5, 6]
        notes = [root + 12 + ivs[r.integers(len(ivs))] for _ in rhythm]
        phrases.append((rhythm, notes))
    for pass_i in range(3):
        if pass_i == 0:
            continue  # first pass is the band alone, like an intro
        for p, (rhythm, notes) in enumerate(phrases):
            t0 = (pass_i * len(spec["prog"]) + p * 2) * bar
            for k, (at, nn) in enumerate(zip(rhythm, notes)):
                if pass_i == 2 and r.uniform() < 0.25:
                    nn += [2, -1, 5][r.integers(3)]
                dur = (rhythm[k + 1] - at) * beat if k + 1 < len(rhythm) else beat * 1.5
                place(mix["lead"], vibe_note(midi(nn), dur, 0.5, r), t0 + at * beat)
    y = lp(mix["ep"], 3500) * 0.9 + mix["bass"] * 0.55 + mix["drums"] * 0.35 + mix["lead"] * 0.45
    y = simple_reverb(y, size=0.4, decay=1.4, mix=0.2, r=r)
    end = int((bars * bar + 2.0) * SR)
    y = y[:end] * np.clip((end / SR - t_axis(end / SR)) / 2.0, 0, 1)
    save_ogg("music", name, softclip(norm(y, -1) * 1.1, 1.2), peak_db=-1, quality=3)


@sound
def music():
    for name, spec in TRACKS.items():
        render_track(name, spec)


# --- Main -----------------------------------------------------------------------------

def main():
    path = os.path.join(OUT, "manifest.json")
    if _filters and os.path.exists(path):
        manifest.update(json.load(open(path)))
    if not shutil.which("ffmpeg"):
        sys.exit("ffmpeg is needed on PATH for the .ogg files")
    for fn in SOUNDS:
        if wanted(fn.__name__):
            print("rendering", fn.__name__)
            fn()
    os.makedirs(OUT, exist_ok=True)
    with open(path, "w") as f:
        json.dump(dict(sorted(manifest.items())), f, indent="\t")
        f.write("\n")
    print(f"{len(manifest)} sounds in {path}")


if __name__ == "__main__":
    main()

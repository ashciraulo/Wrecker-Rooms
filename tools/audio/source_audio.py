#!/usr/bin/env python3
"""Builds the *sourced* sound set: free recordings from Freesound and OpenGameArt in place
of the rendered ones, wherever a good free recording exists.

    python3 tools/audio/render_audio.py     # first: the synthetic set (fallback for the rest)
    python3 tools/audio/source_audio.py     # then: replace what we can with recordings
    python3 tools/audio/source_audio.py clang step   # only ids that contain these words

Every source is CC0 (public domain). Downloads are cached in tools/audio/.source_cache
(git-ignored). Freesound clips come from the public high-quality previews (no API key).
Each source is trimmed or sliced at its hits, converted to 32 kHz mono like the rendered
set, and levelled to the loudness of the rendered sound it replaces, so the mix in
scripts/autoload/sfx.gd still holds. Loops get a crossfaded seam. Then manifest.json is
updated and CREDITS.md gets one line per source used.

Sounds not listed in SPEC stay synthetic (Prop's PA babble stays a placeholder until Ash
records the real lines).
"""
import io
import json
import os
import subprocess
import sys
import urllib.parse
import urllib.request
import zipfile

import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 32000
ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "audio")
CACHE = os.path.join(os.path.dirname(__file__), ".source_cache")
UA = {"User-Agent": "Mozilla/5.0 (eldritch-engine-co audio build)"}
CC0 = "CC0 1.0"

# --- Sources ---------------------------------------------------------------------------
# Freesound: id -> (author, title, preview path). All checked CC0 on their pages.
FS = {
    17804: ("Jace", "Static.wav", "17/17804_60285"),
    33685: ("cognito perceptu", "fm flip.wav", "33/33685_57789"),
    47646: ("ReadeOnly", "End radio transmission", "47/47646_545448"),
    70887: ("spukkin", "metalClunk.wav", "70/70887_869241"),
    94129: ("BMacZero", "LightClunk1.wav", "94/94129_1554918"),
    94130: ("BMacZero", "LightClunk2.wav", "94/94130_1554918"),
    96137: ("BMacZero", "Thud2.wav", "96/96137_1554918"),
    119468: ("ingudios", "Metal Creak 4.wav", "119/119468_1819253"),
    119910: ("ftpalad", "Fluorescent Lightbulb Hum.aif", "119/119910_1990698"),
    157300: ("husky70", "Crushed Can.wav", "157/157300_2840087"),
    170633: ("Swedger", "Clunky Metal Noise", "170/170633_1352880"),
    172960: ("qubodup", "Jump Landing", "172/172960_71257"),
    184438: ("CapsLok", "Cash Register Fake.wav", "184/184438_850742"),
    201094: ("BlenderDiplom", "Deep metal clang", "201/201094_2780645"),
    209578: ("Zott820", "Cash Register Purchase", "209/209578_2558531"),
    212941: ("nuckan", "hydraulics.wav", "212/212941_3910980"),
    244983: ("ani_music", "ANI Big Pipe Hit", "244/244983_3008343"),
    250104: ("phatcorns", "Computer Beep", "250/250104_2772007"),
    278987: ("fimrod", "Large Warehouse/Factory Ambience.wav", "278/278987_5322055"),
    324760: ("PetervH", "coin drop on concrete", "324/324760_5497409"),
    331155: ("starinatwalls", "Stapling machine.wav", "331/331155_5349510"),
    351374: ("wilhellboy", "HeavyObjectsFalling.wav", "351/351374_4603244"),
    364682: ("alegemaate", "Rattling door", "364/364682_2531187"),
    378670: ("13FPanská_Tolar_David", "Falling scrap metal", "378/378670_7023873"),
    397091: ("janbezouska", "Soft Tonal Wind_01", "397/397091_3287894"),
    444704: ("shelbyshark", "RattlingLockedDoor.mp3", "444/444704_8644110"),
    457742: ("Osiruswaltz", "Low Pitch Knocking 1.wav", "457/457742_4574070"),
    467026: ("Resaural", "Ominous and Deep Ambience", "467/467026_9662992"),
    524205: ("JovianSounds", "Radio Sign Off / Squelch", "524/524205_9561949"),
    551497: ("AlaskaRobotics", "ratchet socket wrench tool", "551/551497_1282865"),
    587443: ("SamsterBirdies", "Scrap metal dropping / crashing", "587/587443_5487341"),
    591528: ("Rudmer_Rotteveel", "Ratchet Wrench Slow Multiple", "591/591528_4921277"),
    616628: ("Loinnats", "Socket wrench.wav", "616/616628_6810382"),
    624283: ("kendel", "Bolt-NutDrop1.wav", "624/624283_1758452"),
    624286: ("kendel", "Bolt-Russel5.wav", "624/624286_1758452"),
    624287: ("kendel", "Bolt-Russel4.wav", "624/624287_1758452"),
    624288: ("kendel", "Bolt-Russel3.wav", "624/624288_1758452"),
    640204: ("7of9Designs", "Heavy Metal Thud on Ground", "640/640204_12131847"),
    693974: ("BeroundSound", "double boiler_ticking loop.wav", "693/693974_14915641"),
    710043: ("kletton97", "Creaking-Structure", "710/710043_13507682"),
    743257: ("qubodup", "Short Grind Sound", "743/743257_71257"),
    743260: ("qubodup", "Small Metal or Stone Item", "743/743260_71257"),
    749215: ("ElevatorFan2020", "Jingle 4", "749/749215_14269391"),
    816019: ("qubodup", "FPS Footsteps Loop", "816/816019_71257"),
    835133: ("Autobot8299", "Hydraulics Moving (shorter)", "835/835133_18079032"),
    871231: ("qubodup", "Short Machine Sound 7 (CC0 mix 3)", "871/871231_71257"),
    # The growths
    218094: ("danieldouch", "Stomach squelch", "218/218094_1622836"),
    368711: ("Mikes-MultiMedia", "heavy_swallow.wav", "368/368711_5632532"),
    377001: ("EpicWizard", "Pug Dog Grunts, Breaths, Snarls", "377/377001_2291325"),
    830093: ("Wigglesworth", "Jaw or teeth bite at air", "830/830093_6775466"),
    435896: ("1urker", "squishy_flesh_thingy_seamless.wav", "435/435896_4961063"),
    487546: ("thepodcastdoctor", "Squishy guts 01.wav", "487/487546_9945386"),
    523824: ("Garuda1982", "digestion belly stomach sounds", "523/523824_2061858"),
    593990: ("mincedbeats", "Gel Squelches.wav", "593/593990_723858"),
    680447: ("rubberduck9999", "slime - squishing sounds", "680/680447_14687392"),
    834075: ("Federicoy", "Wet-Slimy-Squishy-Goo-Limo-Organs-Blood_footsteps", "834/834075_17362024"),
    879805: ("Qvantor", "Announcement Chime", "879/879805_19512113"),
}

# OpenGameArt packs: key -> (page, file URL, author, licence). All CC0.
OGA_BASE = "https://opengameart.org/sites/default/files/"
OGA = {
    "metalwood": ("https://opengameart.org/content/100-cc0-metal-and-wood-sfx",
                  "100-CC0-wood-metal-SFX.zip", "rubberduck", "100 CC0 metal and wood SFX"),
    "breaking": ("https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx",
                 "sfx_breaking_and_falling.zip", "rubberduck", "75 CC0 breaking/falling/hit sfx"),
    "interface": ("https://opengameart.org/content/interface-sounds",
                  "kenney_interfaceSounds.zip", "Kenney (kenney.nl)", "Interface Sounds"),
    "rpg": ("https://opengameart.org/content/rpg-sound-pack",
            "rpg_sound_pack.zip", "artisticdude", "RPG Sound Pack"),
    "elevator1": ("https://opengameart.org/content/elevator-music",
                  "ElevatorMusic.wav", "pro-sensory", "Elevator Music"),
    "elevator2": ("https://opengameart.org/content/elevator-music-2",
                  "ElevatorMusic2.wav", "pro-sensory", "Elevator Music 2"),
    "bossatown": ("https://opengameart.org/content/bossa-town",
                  "Bossa%20Town.wav_2.flac", "karatestudios", "Bossa Town"),
}


def fetch(url, dst):
    if not os.path.exists(dst):
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        req = urllib.request.Request(url, headers=UA)
        with urllib.request.urlopen(req, timeout=120) as r:
            data = r.read()
        with open(dst + ".part", "wb") as f:
            f.write(data)
        os.replace(dst + ".part", dst)
    return dst


def decode(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR),
                          "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32).astype(np.float64)


_loaded = {}


def load(src):
    """src is 'fs:<id>' or '<oga key>' or '<oga key>:<path inside the zip>'."""
    if src in _loaded:
        return _loaded[src]
    if src.startswith("fs:"):
        sid = int(src[3:])
        path = fetch(f"https://cdn.freesound.org/previews/{FS[sid][2]}-hq.ogg",
                     os.path.join(CACHE, "freesound", f"{sid}.ogg"))
    else:
        key, _, inner = src.partition(":")
        fname = OGA[key][1]
        local = fetch(OGA_BASE + fname, os.path.join(CACHE, "oga", fname.replace("%20", "_")))
        path = local
        if inner:
            out = os.path.join(CACHE, "oga", key, inner)
            if not os.path.exists(out):
                with zipfile.ZipFile(local) as z:
                    name = next(n for n in z.namelist()
                                if n.endswith(inner) and "__MACOSX" not in n)
                    os.makedirs(os.path.dirname(out), exist_ok=True)
                    with open(out, "wb") as f:
                        f.write(z.read(name))
            path = out
    _loaded[src] = decode(path)
    return _loaded[src]


# --- Processing ------------------------------------------------------------------------

def onsets(x, min_gap=0.12, thresh=0.06):
    hop = int(SR * 0.005)
    n = len(x) // hop
    e = np.sqrt(np.array([np.mean(x[i * hop:(i + 1) * hop] ** 2) for i in range(n)]) + 1e-12)
    pk = e.max()
    found = []
    for i in range(2, n):
        if e[i] > pk * thresh and e[i] > 2.5 * e[max(0, i - 8):i - 1].max():
            t = i * hop / SR
            if not found or t - found[-1] >= min_gap:
                found.append(t)
    return found


def fade(x, fin=0.003, fout=0.03):
    x = x.copy()
    a, b = min(len(x), int(SR * fin)), min(len(x), int(SR * fout))
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b) ** 2
    return x


def trim_tail(x, floor_db=-50):
    a = np.abs(x)
    keep = np.where(a > a.max() * 10 ** (floor_db / 20))[0]
    return x[: keep[-1] + int(SR * 0.02)] if len(keep) else x


def reverb(x, secs=1.6, mix=0.45, lp=2500, seed=7):
    r = np.random.default_rng(seed)
    n = int(SR * secs)
    ir = r.standard_normal(n) * np.exp(-np.linspace(0, 7, n))
    ir = signal.sosfilt(signal.butter(2, lp, "low", fs=SR, output="sos"), ir)
    wet = signal.fftconvolve(np.concatenate([x, np.zeros(n)]), ir)[: len(x) + n]
    wet /= np.abs(wet).max() + 1e-9
    dry = np.concatenate([x, np.zeros(n)]) / (np.abs(x).max() + 1e-9)
    return (1 - mix) * dry + mix * wet


def make_loop(x, xfade=1.5):
    """Crossfade the tail into the head so the file loops without a seam."""
    n = int(SR * xfade)
    body, tail = x[:-n].copy(), x[-n:]
    w = np.linspace(0, np.pi / 2, n)
    body[:n] = body[:n] * np.sin(w) + tail * np.cos(w)
    return body


def process(v):
    """One variant: dict(src, start, end, at=onset index, len, gain, pitch, hp, lp, rev, ...)."""
    x = load(v["src"])
    if "at" in v:
        ons = onsets(x, v.get("gap", 0.12), v.get("thresh", 0.06))
        t0 = max(0.0, ons[v["at"]] - v.get("pre", 0.008))
        x = x[int(t0 * SR): int((t0 + v["len"]) * SR)]
    else:
        s, e = v.get("start", 0.0), v.get("end")
        x = x[int(s * SR): int(e * SR) if e else None]
    if v.get("pitch", 1.0) != 1.0:  # tape-style: pitch and speed together
        p = v["pitch"]
        x = signal.resample(x, int(len(x) / p))
    if v.get("hp"):
        x = signal.sosfilt(signal.butter(2, v["hp"], "high", fs=SR, output="sos"), x)
    if v.get("lp"):
        x = signal.sosfilt(signal.butter(2, v["lp"], "low", fs=SR, output="sos"), x)
    if v.get("rev"):
        x = reverb(x, *v["rev"])
    for layer in v.get("mix", []):  # extra sources laid on top
        y = process(layer)
        at = int(layer.get("offset", 0.0) * SR)
        if at + len(y) > len(x):
            x = np.concatenate([x, np.zeros(at + len(y) - len(x))])
        y = y / (np.abs(y).max() + 1e-9) * (np.abs(x).max() + 1e-9) * 10 ** (layer.get("gain", 0) / 20)
        x[at: at + len(y)] += y
    return x


def active_rms_db(x):
    a = np.abs(x)
    act = x[a > a.max() * 0.03]
    return 20 * np.log10(np.sqrt(np.mean(act ** 2)) + 1e-12)


def level(x, target_db, ceiling_db=-1.0):
    """Match the loudness of the rendered sound, but never past the ceiling."""
    g = 10 ** ((target_db - active_rms_db(x)) / 20)
    pk = np.abs(x).max() * g
    lim = 10 ** (ceiling_db / 20)
    if pk > lim * 2:  # very peaky source: give up some loudness rather than crush it
        g *= lim * 2 / pk
    y = x * g
    if np.abs(y).max() > lim:  # soft-limit what is left over the ceiling
        y = np.tanh(y / lim) * lim
    return y


# Loudness (active-part RMS, dBFS) of each rendered sound, measured from the synthetic set.
LEVELS = {
    "amb_fluoro": -10.9, "amb_growth_gut": -17.0, "amb_growth_wet": -18.0,
    "amb_radio_static": -22.8, "amb_room_tone": -16.1,
    "amb_tension_drone": -13.4, "amb_wind_doors": -19.2, "bolt_clink": -16.5,
    "bolt_pop": -16.7, "building_creak": -13.5, "car_rise": -14.7, "cash": -14.0,
    "cash_tick": -13.2, "chute_swallow": -11.9, "clang": -15.5, "clock_punch": -16.0,
    "clunk": -14.3, "crush": -10.1, "deny": -8.0, "distant_knock": -13.0,
    "door_rattle": -15.2, "far_clang": -12.8, "gullet_bite": -11.0, "growth_squelch": -14.0, "hold_music_1": -13.1, "hold_music_2": -13.0,
    "hold_music_3": -12.5, "landing": -13.7, "pa_chime": -12.8, "pa_off": -16.4,
    "pa_on": -16.1, "part_detach": -14.5, "pickup": -14.0, "pipe_tick": -14.8,
    "purchase": -14.5, "quota_jingle": -14.1, "radio_skip": -12.0, "ratchet_click": -14.1,
    "scrap_charge": -9.3, "spanner_turn": -14.5, "step": -14.0, "step_flesh": -14.0, "step_tacky": -16.0, "terminal_beep": -8.0,
    "throw": -12.7, "thump": -13.0, "ui_click": -14.3,
}


# --- The sound list --------------------------------------------------------------------
# folder, ogg?, loop?, variants. Ids not listed here keep their rendered sound.

def hits(src, ats, length, **kw):
    return [dict(src=src, at=a, len=length, **kw) for a in ats]


def files(prefix, names, **kw):
    return [dict(src=f"{prefix}:{n}", **kw) for n in names]


SPEC = {
    # Wrecking
    "spanner_turn": ("sfx", False, False, hits("fs:551497", [0, 1, 2], 0.24, gap=0.2)
                     + hits("fs:616628", [0, 1], 0.24, gap=0.2)),
    "ratchet_click": ("sfx", False, False, hits("fs:591528", [0, 1, 2, 3, 4, 5], 0.07,
                                                gap=0.03, thresh=0.04)),
    "bolt_pop": ("sfx", False, False, files("metalwood", ["tools_02.ogg", "tools_05.ogg",
                                                          "tools_07.ogg", "tools_12.ogg"])),
    "bolt_clink": ("sfx", False, False, [dict(src="fs:624283", start=0.40, end=1.25),
                                         dict(src="fs:624286", start=0.27, end=0.95),
                                         dict(src="fs:624287", start=0.25, end=0.75),
                                         dict(src="fs:624288", start=0.43, end=1.05),
                                         dict(src="rpg:metal-small1.wav"),
                                         dict(src="rpg:metal-small3.wav")]),
    "part_detach": ("sfx", False, False, files("metalwood", ["metal_open_01.ogg", "metal_close_01.ogg",
                                                             "misc_04.ogg", "lock_open_01.ogg"])),
    "clunk": ("sfx", False, False, [dict(src="fs:94129"), dict(src="fs:94130"),
                                    dict(src="fs:170633", end=0.9), dict(src="fs:70887", start=0.12, end=1.3),
                                    dict(src="fs:96137")]),
    "clang": ("sfx", False, False, [dict(src="fs:201094"), dict(src="fs:244983"),
                                    dict(src="metalwood:metal_sheet_03.ogg"),
                                    dict(src="metalwood:metal_sheet_06.ogg"),
                                    dict(src="metalwood:metal_slam_01.ogg")]),
    "thump": ("sfx", False, False, [dict(src="fs:640204", start=0.14), dict(src="fs:351374", start=0.12),
                                    dict(src="breaking:bfh1_hit_02.ogg"),
                                    dict(src="breaking:bfh1_hit_06.ogg")]),
    "pickup": ("sfx", False, False, [dict(src="fs:743260"), dict(src="rpg:armor-light.wav"),
                                     dict(src="rpg:metal-small2.wav"), dict(src="fs:743257")]),
    "throw": ("sfx", False, False, files("rpg", ["swing.wav", "swing2.wav", "swing3.wav"])),
    "step": ("sfx", False, False, hits("fs:816019", [0, 1, 2, 3, 4, 5, 6, 7], 0.24, gap=0.2)),
    "landing": ("sfx", False, False, [dict(src="fs:172960")]),
    # On the growths: a sticky sole on the first veins, then the whole foot sinking in.
    "step_tacky": ("sfx", False, False, [dict(src="fs:834075", start=t, end=t + 0.42, hp=150, lp=7000)
                                         for t in (1.38, 4.12, 5.07, 7.68, 10.45, 11.31)]),
    "step_flesh": ("sfx", False, False, [dict(src="fs:834075", start=t, end=t + 0.45, hp=100, lp=5500, pitch=0.75,
                                              mix=[dict(src="fs:680447", start=s, end=s + n, hp=90, lp=3500,
                                                        offset=0.03, gain=0)])
                                         for t, s, n in ((0.51, 104.69, 0.24), (3.32, 111.14, 0.3),
                                                         (6.85, 127.11, 0.3), (8.56, 131.77, 0.34),
                                                         (12.23, 137.84, 0.24), (13.15, 54.50, 0.38))]),
    # The Chute, the crusher and the bays
    "chute_swallow": ("sfx", False, False, [dict(src="fs:378670", start=0.1, end=1.6),
                                            dict(src="fs:378670", start=1.5, end=3.0),
                                            dict(src="fs:587443", start=3.25, end=4.75)]),
    "cash": ("sfx", False, False, [dict(src="fs:209578", start=0.05, end=1.6),
                                   dict(src="fs:184438", start=0.05, end=1.5),
                                   dict(src="fs:324760")]),
    "crush": ("sfx", False, False, [dict(src="fs:212941", start=0.25, end=3.8,
                                         mix=[dict(src="fs:587443", start=7.9, end=10.5,
                                                   offset=0.7, gain=-2),
                                              dict(src="fs:157300", start=0.65, end=2.3,
                                                   pitch=0.5, offset=0.9, gain=-6)])]),
    "car_rise": ("sfx", False, False, [dict(src="fs:835133", start=0.0, end=2.8)]),
    "scrap_charge": ("sfx", False, False, [dict(src="fs:871231", end=1.15)]),
    # Workshop props and UI
    "clock_punch": ("sfx", False, False, [dict(src="fs:331155", end=0.9)]),
    "terminal_beep": ("sfx", False, False, [dict(src="fs:250104")]),
    "ui_click": ("sfx", False, False, files("interface", ["click_001.ogg", "select_001.ogg",
                                                          "select_002.ogg"])),
    "cash_tick": ("sfx", False, False, files("interface", ["tick_001.ogg"])),
    "deny": ("sfx", False, False, files("interface", ["error_004.ogg"])),
    "purchase": ("sfx", False, False, [dict(src="fs:209578", start=0.05, end=1.45)]),
    # Prop's PA
    "pa_chime": ("voice", False, False, [dict(src="fs:879805", end=3.3)]),
    "pa_on": ("voice", False, False, [dict(src="fs:524205", end=0.35)]),
    "pa_off": ("voice", False, False, [dict(src="fs:47646")]),
    "quota_jingle": ("sfx", False, False, [dict(src="fs:749215")]),
    # Ambience one-shots
    "building_creak": ("amb", False, False, [dict(src="fs:119468", start=1.8, end=3.14),
                                             dict(src="fs:710043", start=1.3, end=4.0),
                                             dict(src="fs:710043", start=5.0, end=8.0)]),
    "distant_knock": ("amb", False, False, [dict(src="fs:457742", start=0.25, end=1.4, lp=900,
                                                 rev=(1.2, 0.35, 1500)),
                                            dict(src="fs:457742", start=1.35, end=2.39, lp=900,
                                                 rev=(1.2, 0.35, 1500)),
                                            dict(src="fs:457742", start=0.25, end=2.39, lp=700,
                                                 pitch=0.9, rev=(1.4, 0.4, 1200))]),
    "door_rattle": ("amb", False, False, [dict(src="fs:364682"),
                                          dict(src="fs:444704", start=0.5, end=2.3),
                                          dict(src="fs:444704", start=2.3, end=4.5)]),
    "far_clang": ("amb", False, False, [dict(src="fs:244983", lp=2200, rev=(2.4, 0.55, 1800)),
                                        dict(src="fs:201094", lp=1800, rev=(2.6, 0.6, 1500))]),
    "pipe_tick": ("amb", False, False, [dict(src="fs:693974", start=0.0, end=2.0),
                                        dict(src="fs:693974", start=2.8, end=4.8),
                                        dict(src="fs:693974", start=5.6, end=7.6)]),
    "radio_skip": ("amb", False, False, [dict(src="fs:33685", start=1.6, end=2.5),
                                         dict(src="fs:33685", start=4.85, end=5.75)]),
    # Ambience beds (looped)
    "amb_room_tone": ("amb", True, True, [dict(src="fs:278987", start=0.0, end=22.37)]),
    "amb_fluoro": ("amb", True, True, [dict(src="fs:119910", start=2.0, end=14.0)]),
    "amb_wind_doors": ("amb", True, True, [dict(src="fs:397091", start=2.0, end=32.0, lp=3000)]),
    "amb_tension_drone": ("amb", True, True, [dict(src="fs:467026", start=4.0, end=46.0)]),
    # The growths themselves
    "amb_growth_wet": ("amb", True, True, [dict(src="fs:435896", start=0.0, end=30.8, hp=80)]),
    "amb_growth_gut": ("amb", True, True, [dict(src="fs:523824", start=0.2, end=20.4, hp=60, pitch=0.85)]),
    # The Gullet reaching you: jaws shut, a snarl right at the ear, and a swallow after it.
    "gullet_bite": ("sfx", False, False, [
        dict(src="fs:377001", start=s, end=s + n, hp=60, lp=4000, pitch=p,
             mix=[dict(src="fs:830093", at=b, len=0.3, gap=0.3, pitch=0.7, gain=0),
                  dict(src="fs:680447", start=q, end=q + 0.5, hp=60, lp=3500, pitch=0.7, offset=0.02, gain=-3),
                  dict(src="fs:368711", start=0.2, end=0.7, hp=50, pitch=0.5, offset=n / p - 0.2, gain=-3)])
        for s, n, p, b, q in ((7.54, 0.75, 0.6, 1, 117.65), (15.33, 0.48, 0.5, 3, 131.77), (11.98, 0.67, 0.55, 5, 70.0))]),
    "growth_squelch": ("amb", False, False, [
        dict(src="fs:680447", start=117.65, end=118.3, hp=80), dict(src="fs:680447", start=62.65, end=63.2, hp=80),
        dict(src="fs:680447", start=69.97, end=70.7, hp=80), dict(src="fs:680447", start=59.65, end=60.9, hp=80, pitch=0.9),
        dict(src="fs:218094", start=0.9, end=1.6, hp=80), dict(src="fs:218094", start=16.92, end=17.85, hp=60),
        dict(src="fs:593990", start=7.73, end=8.2, pitch=0.6), dict(src="fs:593990", start=17.96, end=18.4, pitch=0.6),
        dict(src="fs:487546", start=1.2, end=1.8, hp=80, pitch=0.8), dict(src="fs:487546", start=2.87, end=4.3, hp=80, pitch=0.8)]),
    "amb_radio_static": ("amb", True, True, [dict(src="fs:17804", start=1.0, end=8.5)]),
    # The radio's hold music
    "hold_music_1": ("music", True, False, [dict(src="elevator1")]),
    "hold_music_2": ("music", True, False, [dict(src="elevator2")]),
    "hold_music_3": ("music", True, False, [dict(src="bossatown", end=95.6)]),
}

USED = {}  # source key -> list of ids it went into


def save(sound_id, folder, as_ogg, loop, xs):
    d = os.path.join(OUT, folder)
    os.makedirs(d, exist_ok=True)
    target = LEVELS[sound_id]
    paths = []
    for i, x in enumerate(xs):
        x = x - np.mean(x)
        if loop:
            x = make_loop(x)
        else:
            x = fade(trim_tail(x)) if not as_ogg else fade(x, 0.005, 1.5)
        x = level(x, target)
        y = (np.clip(x, -1, 1) * 32767).astype(np.int16)
        if as_ogg:
            name = f"{sound_id}.ogg"
            buf = io.BytesIO()
            wavfile.write(buf, SR, y)
            subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "wav", "-i", "-",
                            "-c:a", "libvorbis", "-q:a", "5", os.path.join(d, name)],
                           input=buf.getvalue(), check=True)
        else:
            name = f"{sound_id}_{i + 1}.wav" if len(xs) > 1 else f"{sound_id}.wav"
            wavfile.write(os.path.join(d, name), SR, y)
        paths.append(f"res://assets/audio/{folder}/{name}")
    for p in set(manifest.get(sound_id, [])) - set(paths):  # rendered files no longer used
        f = os.path.join(ROOT, p.replace("res://", ""))
        for g in (f, f + ".import"):
            if os.path.exists(g):
                os.remove(g)
    manifest[sound_id] = paths


def sources_of(v):
    out = [v["src"]]
    for layer in v.get("mix", []):
        out += sources_of(layer)
    return out


def credit_lines():
    lines = []
    for src, ids in sorted(USED.items()):
        ids = ", ".join(sorted(set(ids)))
        if src.startswith("fs:"):
            sid = int(src[3:])
            author, title, prev = FS[sid]
            user = urllib.parse.quote(author)
            lines.append(f"- \"{title}\" by {author}, "
                         f"<https://freesound.org/people/{user}/sounds/{sid}/>, {CC0}. Used for: {ids}.")
        else:
            key, _, inner = src.partition(":")
            page, _, author, title = OGA[key]
            what = f"`{inner}` from " if inner else ""
            lines.append(f"- {what}\"{title}\" by {author}, <{page}>, {CC0}. Used for: {ids}.")
    return lines


def write_credits():
    path = os.path.join(ROOT, "CREDITS.md")
    text = open(path).read()
    head = "## Sourced sounds"
    if head in text:
        text = text[: text.index(head)].rstrip() + "\n"
    used_ids = sorted({i for ids in USED.values() for i in ids})
    aged = sorted(i for i in manifest if "_age" in i)
    synth = sorted(set(manifest) - set(used_ids) - set(aged))
    text += (f"\n{head}\n\nBuilt by `tools/audio/source_audio.py`: each recording was trimmed or sliced, "
             "converted to 32 kHz mono and levelled. Every source is CC0 (public domain), so credit "
             "is a courtesy, not a requirement.\n\n"
             + "\n".join(credit_lines())
             + "\n\nStill rendered by `tools/audio/render_audio.py`: " + ", ".join(synth) + ".\n"
             + "\nMade from the hold songs above by `tools/audio/age_music.py`: " + ", ".join(aged) + ".\n")
    open(path, "w").write(text)


manifest = {}

if __name__ == "__main__":
    filters = sys.argv[1:]
    mpath = os.path.join(OUT, "manifest.json")
    manifest = json.load(open(mpath))
    for sid, (folder, as_ogg, loop, variants) in SPEC.items():
        for v in variants:
            for s in sources_of(v):
                USED.setdefault(s, []).append(sid)
        if filters and not any(f in sid for f in filters):
            continue
        print(f"{sid:18} {len(variants)} variant(s)")
        save(sid, folder, as_ogg, loop, [process(v) for v in variants])
    json.dump(dict(sorted(manifest.items())), open(mpath, "w"), indent="\t")
    open(mpath, "a").write("\n")
    write_credits()

"""The growths that take over the workshop: python3 art_src/growth.py (about a minute; needs NumPy and meshoptimizer).

Writes assets/takeover/anatomy.glb. Each of the eight stages is the whole growth so far, fused
into one skin with the walls, beams and fittings it lies against. The room is cut into blocks and
a block is only written again when a stage changes it, so neighbours always meet exactly.
Names: grow_<stage>_<block> and creep_<stage>_<face> replace that place's older mesh.
add_<stage>_<material> stays.
"""
import os, sys, heapq, pickle
from math import sin, cos, pi, tau
from concurrent.futures import ProcessPoolExecutor
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from flesh import *

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../assets/takeover/anatomy.glb')
BLOCK = 4.
CHUTE = -6.5
# Fine grids for the places the player studies. The coarse grid leaves these boxes out.
FINE = {'jaw': ((-10.1, -.1, -8.1), (10.1, 5.1, -6.1)), 'maw': ((-7.9, -.1, 6.), (-5.1, 3.6, 8.1))}

# --- Layout -------------------------------------------------------------------------------
# (centre z, y) of the eyes on each side wall, and the ribs' feet between them.
EYES = {-1: [(-6, 3.35), (-2, 2.55), (2, 2.9), (6, 2.35)], 1: [(-6, 2.5), (-2, 2.85), (2, 3.25), (6, 2.6)]}
RIBS = [-7.05, -6.05, -4.95, -3.95, -2.95, -2.05, -1.2, -.2, .8, 1.75, 2.75, 3.85, 5.05, 6.05, 7.05]
# Like real false ribs, these turn along the ceiling and join their neighbour. It leaves the lamps clear.
FALSE_RIBS = {-3.95: -4.95, -2.95: -1.2, -2.05: -1.2, 2.75: 1.75, 3.85: 5.05}
MOUTHS = [(-6., 2.42, 1.52, 1.4, 7), (6., 2.38, 1.44, 1.5, 7), (0., 2.4, 2.02, 1.66, 8)]
SACS = [(-8, 5.2, 2.95, 3), (-3.6, 5.4, 3.35, 3), (7.6, -4.4, 3.3, 4), (3, -.4, 3.4, 4),
        (-3, -1.2, 3.1, 5), (7.9, .4, 3.35, 5), (-7.8, .2, 3.15, 6), (3.2, 5.6, 3.3, 6)]
COLUMNS = [(-8.85, 1.3), (-4.05, 1.5), (.3, .62), (3.95, 1.6), (8.85, 1.4)]
# Fittings the player has to read or reach on the front wall, the radio bench and the lamps.
CLEAR = [((-1.5, 2.3, 7.95), (1.38, .98, .5)), ((2.05, 1.4, 7.9), (.62, .66, .5)),
         ((6.5, 1.25, 7.3), (1.36, .66, .95)), ((9.6, 1.15, 2.5), (1.1, .62, 1.75)),
         ((6.5, .4, 7.3), (1.36, .6, .95)), ((9.6, .4, 2.5), (1.1, .6, 1.75))]
LAMPS = [(x, z) for x in (-6, 0, 6) for z in (-3, 3.5)]


def boxes(stage):
    """Everything solid that tissue can lie on: (centre, half size)."""
    b = [((0, 4.82, z), (10, .15, .08)) for z in (-6, -2, 2, 6)]
    b += [((s * 9.9, 2.5, z), (.1, 2.5, .1)) for s in (-1, 1) for z in (-6, -2, 2, 6)]
    b += [((x, 4.95, 0), (.05, .05, 8)) for x in (-7.5, -2.5, 2.5, 7.5)]
    b += [((x, 3.75, -7.78), (1.8, .26, .24)) for x in (-6, 0, 6)]
    b += [((-9.5, .45, 3), (.45, .45, 1.5)), ((9.5, .45, 2.5), (.45, .45, 1.6)),
          ((6.5, .45, 7.5), (1.3, .45, .45)), ((9.6, .55, -2.6), (.3, .55, .55)), ((-9.2, .45, 7.3), (.3, .45, .3))]
    if stage < 7:
        b += [((CHUTE, 1.6, 7.95), (.95, 1.6, .05)), ((CHUTE, 2.68, 7.55), (1.05, .15, .45)), ((CHUTE, 4.05, 7.55), (.27, 1.2, .27)),
              ((CHUTE - .95, .55, 7.35), (.05, .55, .6)), ((CHUTE + .95, .55, 7.35), (.05, .55, .6)), ((CHUTE, .45, 6.75), (1., .45, .05))]
    return b


def room(f, stage):
    X, Y, Z = f.axes[0][:, None, None], f.axes[1][None, :, None], f.axes[2][None, None, :]
    R = np.minimum(np.minimum(10 - np.abs(X), 8 - np.abs(Z)), np.minimum(Y, 5 - Y)).astype(np.float32)
    R = np.ascontiguousarray(np.broadcast_to(R, f.n)).copy()
    for c, h in boxes(stage):
        w = f.window(np.subtract(c, h) - .9, np.add(c, h) + .9)
        if w:
            np.minimum(R[w], box(*f.mesh(w), c, h), out=R[w])
    # The parts shelf is all gaps, so treat it as one soft block and let tissue sag round it.
    w = f.window((-10.2, -.2, -6.8), (-8.2, 4., -1.2))
    if w:
        R[w] = smin(R[w], box(*f.mesh(w), (-9.6, 1.5, -4), (.35, 1.5, 1.8)), .42)
    return R


# --- Sheets of muscle over walls and ceiling -------------------------------------------------
def rib_at(z):
    """Distance along the wall to the nearest rib, as 0 on a rib and 1 midway to the next."""
    r = np.array(RIBS)
    i = np.clip(np.searchsorted(r, z), 1, len(r) - 1)
    a, b = r[i - 1], r[i]
    return np.clip(1 - np.abs((z - a) / (b - a) * 2 - 1), 0, 1)


def sheet(f, R, stage):
    if stage < 4:
        return
    idx = np.flatnonzero(R < .62)
    p = f.points(idx)
    x, y, z = p.T
    near = np.minimum(10 - np.abs(x), 8 - np.abs(z))         # distance from the closest wall
    side, back, front = 10 - np.abs(x), z + 8, 8 - z
    ceiling = 5 - y
    wob = .9 * noise(p, .35, 1) + .35 * noise(p, 1.1, 2)
    # Fronts advance: side walls run south, the ceiling follows, then the end walls close up.
    reach = {4: -4.6, 5: -.9, 6: 3.6, 7: 12, 8: 12}[stage]
    on_side = step(.55, -.35, z + wob - reach) * step(1.4, .5, side)
    roof = {4: -6.3, 5: -2.6, 6: 1.6, 7: 6.4, 8: 12}[stage]
    on_roof = step(.7, -.4, z + wob - roof) * step(1.2, .5, ceiling)
    on_back = {4: 0, 5: 0, 6: 0, 7: step(1.2, 2.4, np.abs(x) + .5 * wob), 8: 1}[stage] * step(1.3, .6, back)
    hang = {4: 9, 5: 4.35, 6: 3.95, 7: 3.6, 8: 3.42}[stage]
    arch = hang + .42 * np.abs(np.sin(x * 1.05 + .8 * noise(p, .5, 3))) + .25 * wob
    on_front = step(-.12, .3, y - arch) * step(1.2, .5, front)
    mask = np.maximum(np.maximum(on_side, on_roof), np.maximum(on_back, on_front))
    # Bundles slant between ribs like the muscle of a chest wall, and the sheet sags between them.
    along = np.where(ceiling < side, 10 - np.abs(x), y)
    fibre = np.sin((z * 1.0 + along * 1.35) * 8.2 + 2.6 * noise(p, .9, 4))
    # On the end walls the bundles hang down from the roof instead.
    fall = np.sin(x * 11 + 2.2 * noise(p, 1.0, 5) + 1.1 * np.sin(y * 1.7))
    ends = step(.9, .4, np.minimum(back, front)) * step(.3, .6, side)
    fibre = fibre * (1 - ends) + fall * ends
    valley = rib_at(z) * (1 - ends)
    thick = .235 - .09 * valley + .032 * fibre + .05 * noise(p, 1.7, 6) + .022 * noise(p, 4.6, 7)
    floor = step(.5, .05, near) if stage < 8 else step(.75, .1, near)
    thick *= np.where(y < .45, np.maximum(floor, step(.1, .45, y)), 1)
    # Heavy folds and tendons where it hangs over the parts shelf.
    shelf = step(-8.6, -9.1, x) * step(1.1, .3, np.abs(z + 4) - 1.4) * step(3.6, 2.9, y)
    thick += shelf * (.13 * np.abs(np.sin(z * 2.9 + 1.3 * noise(p, .8, 31))) + .12 * noise(p, 1.1, 32) + .06 * noise(p, 2.4, 33))
    thick = thick * mask - .16 * (1 - mask)
    d = np.full(f.n, FAR, np.float32).reshape(-1)
    d[idx] = R.reshape(-1)[idx] - thick
    # Membrane where the sheet stretches thin, raw muscle on the bundles.
    before = f.m.reshape(-1, 3)[idx].copy()
    old = f.d.reshape(-1)[idx]
    f.blend(tuple(slice(0, n) for n in f.n), d.reshape(f.n), .12, MUSCLE)
    film = np.clip(.62 * valley + .5 * noise(p, 1.3, 8) - .25 * fibre, 0, 1) * step(-.05, .05, old - d.reshape(-1)[idx])
    m = f.m.reshape(-1, 3)
    m[idx, 1] = np.clip(m[idx, 1] + film * (1 - m[idx, 0]) * .85, 0, 1)


def rib_paths(side):
    """Each rib climbs the wall, turns with the eaves and runs in to the keel or its neighbour."""
    for z in RIBS:
        shape = [(9.72, .32), (9.62, 1.1), (9.55, 2.1), (9.52, 3.1), (9.36, 4.0), (8.9, 4.55), (8.1, 4.72)]
        path = []
        for x, y in shape:
            shift = 0
            for ez, ey in EYES[side]:
                gap = z - ez
                pull = 1.02 * np.exp(-((y - ey) / .95) ** 2) * np.exp(-(gap / .8) ** 2)
                shift += pull * (1 if gap >= 0 else -1)
            path.append((side * x, y, z + shift * .85 + .07 * sin(y * 2 + z)))
        ends = FALSE_RIBS.get(z)
        if ends is None:
            path += [(side * 6.6, 4.66, z), (side * 4.6, 4.7, z - .05), (side * 2.4, 4.68, z + .05), (side * .7, 4.62, z)]
        else:
            path += [(side * 7.5, 4.72, z + (ends - z) * .35), (side * 7.05, 4.72, z + (ends - z) * .8), (side * 6.75, 4.7, ends)]
        yield z, ends, path


def rib_stage(z):
    return 5 if z < -2.5 else 6 if z < 1.2 else 7 if z < 4.5 else 8


def ribs(f, stage):
    for side in (-1, 1):
        for z, ends, path in rib_paths(side):
            if rib_stage(z) != stage:
                continue
            n = len(path)
            r = np.interp(np.linspace(0, 1, n), [0, .12, .45, .75, 1], [.17, .135, .155, .125, .11 if ends is None else .1])
            # A sleeve of gristle first. The bone rises out of it along the crest only.
            f.tube(path, r * 1.12, .22, FAT, .16, z)
            proud = [(x - side * .06 * (y < 4.4), y - .06 * (y > 3.6), q) for x, y, q in path]
            core = r * .92
            # Both ends taper back under the flesh, so no rib ever stops short.
            foot = (path[1][0] + side * .1, .75, path[1][2])
            tip = path[-1] if ends is None else (path[-1][0], path[-1][1] + .12, path[-1][2])
            f.tube([foot] + proud[1:-1] + [tip], [.03, core[1] * .75, *core[2:-1], .05 if ends else core[-1]], .07, BONE, .1, z + 3)
            # One vessel tucked under the rib's lower edge, as in a real chest wall.
            f.tube([(x - side * .05, y - .02, q + .2) for x, y, q in path[:7]], .05, .08, RAW, .2, z + 5)


def spurs(f, stage):
    """Bone breaking out of the flesh: spurs on the ribs, talons between the mouths."""
    for side in (-1, 1):
        for n, z in enumerate(RIBS):
            if rib_stage(z) != stage or n % 2:
                continue
            shift = sum(1.02 * np.exp(-((3.95 - ey) / .95) ** 2) * np.exp(-((z - ez) / .8) ** 2) * (1 if z >= ez else -1) for ez, ey in EYES[side]) * .85
            talon(f, [(side * 9.42, 3.9, z + shift), (side * 9.0, 3.86, z + shift + .05), (side * 8.72, 3.6, z + shift + .1), (side * 8.62, 3.24, z + shift + .1)], .115, n)
    if stage == 7:
        for x, lean in [(-8.35, .5), (-3.55, -.4), (3.6, .4), (8.3, -.5)]:
            for y, w, up in [(1.0, .17, 1), (4.3, .15, -1)]:
                talon(f, [(x, y - .25 * up, -7.75), (x + lean * .1, y, -7.2), (x + lean * .4, y + .5 * up, -6.85), (x + lean * .95, y + 1.0 * up, -6.8)], w, x + y)
    if stage == 8:
        for side in (-1, 1):
            for y, w, up in [(.55, .2, 1), (4.62, .17, -1)]:
                talon(f, [(side * 2.75, y - .3 * up, -7.8), (side * 2.6, y, -7.0), (side * 2.15, y + .55 * up, -6.6), (side * 1.55, y + .85 * up, -6.55)], w, side + y)


def talon(f, path, w, seed):
    a, b = np.array(path[0]), np.array(path[1])
    f.tube([a, a * .45 + b * .55, a * .1 + b * .9], [w * 1.9, w * 1.45, w * .95], .16, MUSCLE, .2, seed)
    f.tube(path, [w * 1.05, w, w * .62, .012], .05, BONE, .1, seed + 1)


def keel(f, stage):
    if stage != 8:
        return
    for side in (-1, 1):
        path = []
        for z in np.linspace(-7.3, 7.3, 24):
            spread = max(np.exp(-((z + 3) / 1.35) ** 4), np.exp(-((z - 3.5) / 1.35) ** 4))
            path.append((side * (.13 + .4 * spread), 4.66 + .03 * sin(z * 3), z))
        f.tube(path, .2, .24, FAT, .15, side)
        f.tube([(x, y - .06, z) for x, y, z in path], [.15 + .035 * sin(i * 2.1) for i in range(24)], .08, BONE, .12, side + 2)
        # Overlapping plates run down it like a carapace.
        for i, (x, y, z) in enumerate(path[1:-1]):
            f.bulb((x + side * .05, y - .13, z), (.25, .09, .2), .04, BONE, .14, i)


# --- Trunks, sacs, columns -------------------------------------------------------------------
def trunks(f, stage):
    """One branching vessel tree feeds the middle shutter from the chute. Limbs merge into it."""
    under = lambda x, z, r: (x, (4.62 if min(abs(z - q) for q in (-6, -2, 2, 6)) < .5 else 4.93) - r * .72, z)
    main = [(CHUTE, 4.2, 7.55, .2), (-6.2, 0, 6.4, .25), (-4.7, 0, 4.7, .25), (-3.0, 0, 2.4, .26), (-2.6, 0, -.2, .27),
            (-2.2, 0, -2.6, .28), (-1.5, 0, -5, .3), (-.75, 0, -6.7, .29), (-.45, 4.15, -7.5, .22), (-.5, 3.4, -7.72, .1)]
    limbs = {
        3: [main,
            [(2.9, 0, 1.9, .05), (2.6, 0, .2, .12), (2.45, 0, -2.2, .18), (1.7, 0, -4.8, .21), (.85, 0, -6.6, .23), (.4, 4.2, -7.5, .2), (.55, 3.45, -7.72, .09)],
            [(-9.3, 0, 3.6, .04), (-8, 0, 2.7, .1), (-5.4, 0, 1.4, .14), (-3.4, 0, .9, .16), (-2.65, 0, -.1, .17)]],
        4: [[(9.5, 0, 5.6, .05), (8.4, 0, 3.2, .12), (7.3, 0, .2, .16), (5, 0, -1, .17), (3.1, 0, -1.6, .18), (2.5, 0, -2.6, .18)],
            [(-9.6, 0, -4.4, .06), (-7.9, 0, -5, .14), (-4.6, 0, -4.7, .17), (-2.6, 0, -4.4, .18), (-1.6, 0, -5, .19)],
            [(9.4, 0, -6.5, .06), (7.3, 0, -5.5, .13), (4.2, 0, -5.1, .16), (1.7, 0, -5, .17)]],
        5: [[(1.6, 0, 7.2, .05), (2.1, 0, 5.2, .11), (2.6, 0, 3, .14), (2.75, 0, 1, .15)],
            [(-1.2, 0, 7.4, .06), (-2, 0, 5.6, .11), (-3.2, 0, 3.6, .14), (-3, 0, 2.2, .16)]],
        6: [[(6.8, 0, 7.3, .05), (7.7, 0, 5.2, .13), (8.35, 0, 3, .14)], [(-9.2, 0, 1, .05), (-8.1, 0, -.5, .11), (-5.4, 0, -.7, .14), (-2.7, 0, -.9, .15)]],
    }
    for n, limb in enumerate(limbs.get(stage, [])):
        path = [(x, y, z) if y else under(x, z, r) for x, y, z, r in limb]
        f.tube(path, [q[3] for q in limb], .3, MUSCLE, .22, n + stage * 5)
    # Around the chute's own pipe first: cords that wrap it and spread at both ends.
    if stage == 2:
        for i in range(5):
            a0 = i * tau / 5
            path = [(CHUTE + (.36 + .3 * abs(t - .5) ** 2 * 4) * cos(a0 + t * 2.1), 2.86 + t * 2.12, min(7.9, 7.52 + (.36 + .22 * abs(t - .5) ** 2 * 4) * sin(a0 + t * 2.1))) for t in np.linspace(0, 1, 9)]
            f.tube(path, [.11, .085, .07, .065, .07, .07, .08, .1, .14], .2, MUSCLE, .2, i)
        f.bulb((CHUTE, 4.98, 7.55), (.75, .22, .6), .3, FAT, .3, 4)


def clot(f, stage):
    if stage != 1:
        return
    r = np.random.default_rng(41)
    for i in range(16):
        x = CHUTE + r.uniform(-.85, .85)
        q = r.uniform(.07, .19) * (1.15 - .5 * abs(x - CHUTE))
        f.bulb((x, 2.84 + q * .35, 7.72 - r.uniform(0, .3)), (q * 1.3, q, q), .12, RAW if i % 3 else FAT, .2, i)
    for i in range(7):
        x = CHUTE - .9 + i * .3
        f.tube([(x, 2.84, 7.32), (x + .03, 2.72, 7.06), (x + .02, 2.52, 7.05), (x, 2.36 - .16 * (i % 3), 7.09)], [.075, .06, .035, .012], .1, MUSCLE, .2, i + 9)


def sacs(f, stage, extras):
    for n, (x, z, y, born) in enumerate(SACS):
        if born != stage:
            continue
        r = np.random.default_rng(100 + n)
        top = 4.96
        f.bulb((x, top, z), (.62, .17, .56), .3, MUSCLE, .25, n)
        f.bulb((x, y, z), (.42, .6, .39), .1, FAT, .16, n)
        # Cords fan out of the ceiling, gather, and splay again over the sac, as heart strings do.
        k = 8
        for i in range(k):
            a = i * tau / k + r.uniform(-.2, .2)
            waist = y + .62 + .45 * (top - y - .62)
            path = [(x + .55 * cos(a), top, z + .5 * sin(a)), (x + .27 * cos(a + .25), top - .22 * (top - waist) - .06, z + .25 * sin(a + .25)),
                    (x + .085 * cos(a + .7), waist, z + .085 * sin(a + .7)),
                    (x + .2 * cos(a + 1.1), y + .56, z + .19 * sin(a + 1.1)), (x + .4 * cos(a + 1.35), y + .2, z + .38 * sin(a + 1.35)),
                    (x + .42 * cos(a + 1.5), y - .12, z + .39 * sin(a + 1.5)), (x + .3 * cos(a + 1.6), y - .4, z + .28 * sin(a + 1.6))]
            f.tube(path, [.12, .055, .06, .062, .05, .038, .02], .09, MUSCLE if i % 3 else RAW, .15, i + n)
        # The sac has split at the bottom. Its rim is thick and the spawn sits down inside it.
        f.carve_ball((x, y - .64, z), (.26, .27, .25), .1, RAW)
        ring = [(x + .25 * cos(a), y - .47 + .035 * sin(3 * a + n), z + .24 * sin(a)) for a in np.linspace(0, tau, 15)]
        f.tube(ring, .055, .07, MUSCLE, .25, n)
        spawn, slime = extras.setdefault((stage, 'spawn'), Soup()), extras.setdefault((stage, 'slime'), Soup())
        for i in range(17):
            a, q, s = r.uniform(0, tau), .19 * r.random() ** .5, r.uniform(.045, .085)
            spawn.ball((x + q * cos(a), y - .43 + r.uniform(-.05, .05) - .05 * (1 - q / .19), z + q * sin(a)), (s, s * 1.12, s), 14)
        for i in range(4):
            a = r.uniform(0, tau)
            p = np.array((x + .22 * cos(a), y - .47, z + .21 * sin(a)))
            slime.tube([p, p + (0, -.06, 0), p + (0, -.2, 0), p + (.01, -r.uniform(.3, .55), 0)], [.04, .014, .007, .011], 6)


def columns(f, stage):
    for n, (cx, width) in enumerate(COLUMNS):
        r = np.random.default_rng(200 + n)
        count = max(3, int(width / .24))
        for k in range(count):
            born = 5 + (k * 2 + n) % 4
            if born != stage:
                continue
            x = cx + width * (k / (count - 1) - .5) * .8
            w = r.uniform(.095, .15)
            lean = r.uniform(-.12, .12)
            path = [(x * 1. + (x - cx) * .55, .02, 7.45 - .12 * (k % 2)), (x + (x - cx) * .18, .3, 7.72), (x + lean, 1.1, 7.8), (x - lean, 2.1, 7.8), (x + lean * .6, 3.1, 7.79), (x + (x - cx) * .3, 4.2, 7.7), (x + (x - cx) * .7, 4.95, 7.4)]
            path = [(np.clip(q[0], -9.9, 9.9), q[1], q[2]) for q in path]
            f.tube(path, [.09, w * 1.35, w * 1.05, w, w * 1.05, w * 1.3, w * 1.9], .19, MUSCLE if k % 3 else RAW, .28, k + n * 9)
            # Buttress toes grip the floor.
            for t in (-1, 1):
                x0 = path[1][0]
                f.tube([(x0, .28, 7.72), (x0 + t * .12, .09, 7.4), (x0 + t * r.uniform(.2, .42), .015, r.uniform(6.75, 7.1))], [w * .9, w * .62, .02], .13, MUSCLE, .2, k + t)
        if stage == 7:
            for i in range(9):
                q = r.uniform(.05, .13)
                f.bulb((cx + r.uniform(-.45, .45) * width, r.uniform(.6, 3.2), 7.7), (q, q * 1.2, q * .8), .1, FAT if i % 2 else RAW, .2, i)


def eyes(f, stage, extras):
    for side in (-1, 1):
        for j, (z, y) in enumerate(EYES[side]):
            if stage != 4 + j:
                continue
            shallow = side == 1 and j == 2
            x = side * (9.72 if shallow else 9.42)
            f.bulb((side * 9.75, y, z), (.42 if shallow else .72, .92, 1.0), .35, MUSCLE, .12, j)
            # Lids: two crescents that share their corners, with folds stacked behind.
            for ring, (ry, rz, out, w) in enumerate([(.34, .52, .4, .1), (.52, .7, .27, .1), (.72, .88, .12, .11)]):
                path = [(x - side * (out + .06 * cos(2 * a)), y + ry * sin(a) * (1 - .18 * cos(a) ** 2), z + rz * cos(a)) for a in np.linspace(0, tau, 25)]
                f.tube(path, w, .1, GUM if not ring else MUSCLE, .14, j + ring * 3)
            for i in range(9):
                a = i * tau / 9 + j
                f.tube([(x - side * .12, y + .7 * sin(a), z + .85 * cos(a)), (side * 9.72, y + 1.05 * sin(a), z + 1.22 * cos(a)), (side * 9.86, y + 1.4 * sin(a), z + 1.6 * cos(a))], [.09, .075, .02], .16, MUSCLE, .2, i)
            ball = (x + side * .0, y, z)
            f.carve_ball((ball[0], ball[1], ball[2]), (.47, .44, .47), .07, RAW)
            f.carve((x - side * .9 - .5, y - .3, z - .45), (x - side * .3 + .5, y + .3, z + .45),
                    lambda X, Y, Z: (np.sqrt(((Y - y) / .29) ** 2 + ((Z - z) / .43) ** 2) - 1) * .29 + np.maximum(0, side * (X - x)) , .08, RAW)
            extras.setdefault((stage, 'eye'), Soup()).ball(ball, .43, 36)


# --- Mouths ----------------------------------------------------------------------------------
def rim(m, a):
    """The lip is never a clean ellipse."""
    return 1 + .045 * np.sin(3 * a + m[0]) + .03 * np.sin(5 * a + 2 * m[0])


def mouths(f, R, stage, extras):
    for m in MOUTHS:
        cx, cy, rx, ry, born = m
        if born != stage:
            continue
        w = f.window((cx - rx * 1.9, 0, -8.1), (cx + rx * 1.9, 5.1, -6.0))
        if w is None:
            continue
        X, Y, Z = f.mesh(w)
        u, v = (X - cx) / rx, (Y - cy) / ry
        a = np.arctan2(v, u)
        rho = np.sqrt(u * u + v * v) / rim(m, a)
        p = np.stack(np.broadcast_arrays(X, Y, np.float32(-7.)), -1)
        lip = .98 * np.exp(-((rho - 1.04) / .25) ** 2)
        outside = .3 * step(1.95, 1.05, rho)
        funnel = step(.2, 1., rho) ** 1.4 * .92
        # Outside the lip, muscle pulls in from every direction. Inside, gum folds ring the throat.
        spokes = .055 * np.sin(a * 23 + 1.5 * np.sin(rho * 5)) * step(1.1, 1.3, rho) * step(1.9, 1.4, rho)
        fringe = .055 * np.cos(a * 58) * np.exp(-((rho - .985) / .07) ** 2)
        folds = .05 * np.sin(rho * 40 + 1.1 * np.sin(a * 4)) * step(1., .85, rho)
        H = np.where(rho > 1.04, np.maximum(lip, outside), np.maximum(funnel, lip * step(.55, 1., rho))) + spokes + fringe + folds + .035 * noise(p, 2.2, cx)
        H = H - 1.2 * step(.36, .22, rho)
        H = np.where(rho > 1.6, H - .5 * step(1.6, 1.95, rho), H)
        d = ((Z + 8) - H) * .62
        f.blend(w, np.broadcast_to(d, f.d[w].shape).astype(np.float32), .1, GUM)
        # Dark pink outside, raw and darker down the throat.
        mm = f.m[w]
        inner = np.broadcast_to(step(.95, .5, rho), mm.shape[:3])
        mm[..., 2] = np.maximum(mm[..., 2], inner * .9)
        mm[..., 1] *= 1 - inner * .9
        teeth, slime = extras.setdefault((stage, 'enamel'), Soup()), extras.setdefault((stage, 'slime'), Soup())
        extras.setdefault((stage, 'void'), Soup()).ball((cx, cy, -7.93), (rx * .36, ry * .36, .05), 32)
        r = np.random.default_rng(300 + int(cx))

        def at(q, b, h):
            e = q * rim(m, b)
            return np.array((cx + rx * e * cos(b), cy + ry * e * sin(b), -8 + h))
        big = 1.18 if born == 8 else .92
        for row, (q, count, size) in enumerate([(.88, 34, 1.), (.7, 27, .82), (.53, 19, .62), (.4, 12, .45)]):
            for i in range(count):
                b = tau * (i + .5 * (row % 2) + r.uniform(-.16, .16)) / count
                s = size * big * r.uniform(.75, 1.25)
                h = float(step(.2, 1., np.array(q)) ** 1.4 * .92)
                root, tip = at(q, b, h - .03), at(q - .2 * s, b + .05, h + .27 * s)
                mid = at(q - .05 * s, b + .01, h + .2 * s)
                gum = at(q, b, h + .05 * s)
                f.tube([root, gum, root * .6 + mid * .4], [.115 * s, .1 * s, .055 * s], .07, GUM, .1, i)
                teeth.tube([root, gum, mid, tip], [.062 * s, .06 * s, .04 * s, .002], 9, .05, along=True)
                if row < 2 and r.random() < .16:
                    n = at(q + .02, b + r.uniform(.5, 1.4), h + .06)
                    sag = (tip * .3 + n * .7) + (0, -.12, .05)
                    slime.tube([mid, mid * .55 + sag * .45 + (0, -.03, 0), sag, n], [.02, .006, .006, .022], 6)
            if row == 0:
                for i in range(9):
                    p0 = at(.93, r.uniform(.25, pi - .25), .9)
                    slime.tube([p0, p0 + (0, -.08, .02), p0 + (0, -.3, .02), p0 + (0, -r.uniform(.4, 1.1), .02)], [.035, .012, .005, .012], 6)


def intake(f, stage, extras):
    """The hopper becomes a throat: one trunk of muscle from floor to roof with the bowl cut into it."""
    if stage != 7:
        return
    f.tube([(CHUTE, .05, 7.42), (CHUTE, .55, 7.45), (CHUTE, .95, 7.62)], [.98, .84, .72], .2, MUSCLE, .12, 1)
    f.tube([(CHUTE, 1.5, 7.98), (CHUTE, 2.2, 7.92), (CHUTE, 2.8, 7.8), (CHUTE, 3.6, 7.7), (CHUTE, 4.95, 7.6)], [.72, .6, .62, .4, .62], .25, MUSCLE, .16, 2)
    f.tube([(CHUTE - .75, 2.62, 7.7), (CHUTE - .4, 2.78, 7.22), (CHUTE, 2.82, 7.1), (CHUTE + .4, 2.78, 7.22), (CHUTE + .75, 2.62, 7.7)], [.2, .19, .17, .19, .2], .2, FAT, .15, 3)
    for i in range(14):
        a = pi + i * pi / 13
        x, z = CHUTE + .98 * cos(a), 7.4 + .74 * sin(a)
        f.tube([(CHUTE + 1.25 * cos(a), .0, 7.4 + .98 * sin(a)), (x, .3, z), (x, .75, z), (CHUTE + .92 * cos(a), 1.04, 7.42 + .66 * sin(a))], [.05, .12, .1, .09], .1, MUSCLE if i % 3 else RAW, .2, i)
    lip = lambda a, r, h: (CHUTE + .9 * r * cos(a), 1.12 + .2 * r * sin(a) + h, 7.36 + .62 * r * sin(a))
    f.tube([lip(a, 1, 0) for a in np.linspace(0, tau, 33)], .15, .12, GUM, .12, 5)
    f.carve_ball((CHUTE, 1.2, 7.36), (.76, .62, .5), .12, RAW)
    f.tube([lip(a, .8, -.13) for a in np.linspace(0, tau, 33)], .06, .06, RAW, .1, 7)
    teeth = extras.setdefault((stage, 'enamel'), Soup())
    r = np.random.default_rng(12)
    for i in range(30):
        a = i * tau / 30
        s = r.uniform(.75, 1.2)
        f.tube([lip(a, .92, .02), lip(a, .88, .08)], [.07 * s, .05 * s], .05, GUM, .1, i)
        teeth.tube([lip(a, .93, -.02), lip(a, .87, .09), lip(a + .03, .76, .15 * s), lip(a + .06, .6, .1 * s)], [.045 * s, .042 * s, .027 * s, .002], 8, .04, along=True)


# --- Creeping veins: a slime mould's network, as a raised skin on flat surfaces -----------------
def network(seed, u, v, source, blocked, count):
    """Points joined to near neighbours, then widened by how much of the net each strand feeds."""
    r = np.random.default_rng(seed)
    pts = [np.array(source)]
    while len(pts) < count:
        c = r.uniform((u[0], v[0]), (u[1], v[1]), (60, 2))
        c = c[[not blocked(*q) for q in c]]
        if not len(c):
            continue
        P = np.array(pts)
        pts.append(c[np.argmax(np.min(np.linalg.norm(c[:, None] - P[None], axis=-1), 1))])
    P = np.array(pts)
    D = np.linalg.norm(P[:, None] - P[None], axis=-1)
    links = {}
    for i in range(len(P)):
        for j in np.argsort(D[i])[1:7]:
            # Relative neighbours only, so strands never cross.
            if np.all(np.maximum(D[i], D[j])[np.arange(len(P)) % len(P) != -1] >= D[i, j] - 1e-9):
                links[min(i, j), max(i, j)] = D[i, j]
    # Thin out the closed loops so the net doesn't read as cracked mud.
    order = sorted(links, key=links.get, reverse=True)
    links = {k: links[k] for i, k in enumerate(order) if i > len(order) * .1 or r.random() < .35}
    near = {i: [] for i in range(len(P))}
    for (i, j), d in links.items():
        if any(blocked(*(P[i] + (P[j] - P[i]) * t)) for t in (.25, .5, .75)):
            continue
        near[i].append((j, d))
        near[j].append((i, d))
    dist, parent, heap = np.full(len(P), np.inf), {}, [(0., 0)]
    dist[0] = 0
    while heap:
        d, i = heapq.heappop(heap)
        if d > dist[i]:
            continue
        for j, w in near[i]:
            if d + w ** 1.4 < dist[j]:
                dist[j] = d + w ** 1.4
                parent[j] = i
                heapq.heappush(heap, (dist[j], j))
    load = np.zeros(len(P))
    for i in range(len(P)):
        while i in parent:
            load[i] += 1
            i = parent[i]
    out = []
    for i in near:
        for j, d in near[i]:
            if i < j and np.isfinite(dist[i]):
                child = i if parent.get(i) == j else j if parent.get(j) == i else None
                out.append((P[i], P[j], load[child] if child is not None else .25, dist[i], dist[j]))
    return out, dist[np.isfinite(dist)].max()


def veins(glb, name, to_room, normal, u, v, source, blocked, count, stages, widest, seed, res=.024, creep=False):
    links, far = network(seed, u, v, source, blocked, count)
    nu, nv = int((u[1] - u[0]) / res), int((v[1] - v[0]) / res)
    U, V = u[0] + np.arange(nu) * res, v[0] + np.arange(nv) * res
    d, rad, reach = np.full((nu, nv), .3, np.float32), np.full((nu, nv), .01, np.float32), np.zeros((nu, nv), np.float32)
    top = max(l[2] for l in links)
    r = np.random.default_rng(seed)
    for a, b, load, da, db in links:
        w = .011 + (widest - .011) * (load / top) ** .42
        side = np.array((-(b - a)[1], (b - a)[0]))
        c1, c2 = r.uniform(-.2, .2, 2)
        path = [a, a + (b - a) * .33 + side * c1, a + (b - a) * .67 + side * c2, b]
        q, _ = spline([(*p, 0) for p in path], 1, .05)
        q = q[:, :2]
        for t, (p0, p1) in enumerate(zip(q[:-1], q[1:])):
            pad = w + .14
            iu = slice(*np.clip(((np.array((min(p0[0], p1[0]) - pad, max(p0[0], p1[0]) + pad)) - u[0]) / res).astype(int), 0, nu))
            iv = slice(*np.clip(((np.array((min(p0[1], p1[1]) - pad, max(p0[1], p1[1]) + pad)) - v[0]) / res).astype(int), 0, nv))
            A, B = U[iu][:, None], V[iv][None]
            ab = p1 - p0
            s = np.clip(((A - p0[0]) * ab[0] + (B - p0[1]) * ab[1]) / max(ab @ ab, 1e-9), 0, 1)
            e = np.hypot(A - p0[0] - s * ab[0], B - p0[1] - s * ab[1]) - w
            k = .035 + w * .5
            h = np.clip(.5 + .5 * (d[iu, iv] - e) / k, 0, 1)
            hard = e < d[iu, iv]
            # Within a strand segments simply overlap. Only separate strands fillet together.
            d[iu, iv] = np.where(np.abs(d[iu, iv] - e) < 1e-4, e, e * h + d[iu, iv] * (1 - h) - k * h * (1 - h) * .5)
            rad[iu, iv] = rad[iu, iv] * (1 - h) + w * h
            along = (da + (db - da) * (t + s) / (len(q) - 1)) / far
            reach[iu, iv] = np.where(hard, along, reach[iu, iv])
    G = np.stack([*np.meshgrid(U, V, indexing='ij'), np.zeros((nu, nv))], -1)
    d = d + .012 * noise(G, 6, seed) * step(0, .03, rad)
    H = np.where(d < 0, .82 * np.sqrt(np.maximum(-d * (2 * np.maximum(rad, .012) + d), 0)), -np.minimum(d, .04) * .5 - .001)
    H = H + np.where(d < 0, .1 * rad * noise(G, 22, seed + 1), 0)
    cell = np.minimum(np.minimum(d[:-1, :-1], d[1:, :-1]), np.minimum(d[:-1, 1:], d[1:, 1:])) < 0
    if creep:
        carpet(glb, name, to_room, normal, U, V, d, rad)
    mid = reach[:-1, :-1]
    gu, gv = np.gradient(H, res)
    for n, s in enumerate(stages):
        i, j = np.nonzero(cell & (mid >= n / len(stages)) & (mid < (n + 1) / len(stages) + (n + 1 == len(stages))))
        if not len(i):
            continue
        quad = np.stack([i * nv + j, (i + 1) * nv + j, (i + 1) * nv + j + 1, i * nv + j + 1], -1)
        used, inv = np.unique(quad, return_inverse=True)
        quad = inv.reshape(-1, 4)
        a, b = np.unravel_index(used, (nu, nv))
        verts = to_room(U[a], V[b], H[a, b])
        eu, ev = to_room(np.array([1., 0]), np.array([0, 1.]), np.zeros(2)) - to_room(np.zeros(2), np.zeros(2), np.zeros(2))
        nrm = np.asarray(normal, float) - gu[a, b][:, None] * eu - gv[a, b][:, None] * ev
        nrm /= np.linalg.norm(nrm, axis=1, keepdims=True)
        if np.cross(eu, ev) @ np.asarray(normal, float) < 0:
            quad = quad[:, ::-1]
        thick = np.clip(rad[a, b] / widest, 0, 1)
        color = np.column_stack([np.zeros(len(a)), .25 + .45 * thick, .6 - .45 * thick, .55 + .45 * np.clip(H[a, b] / .03, 0, 1)])
        order = np.clip(reach[a, b] * len(stages) - n, 0, 1)
        uv = np.column_stack([1 + order, np.maximum(H[a, b], 0)])
        glb.add(f'add_{s}_vein{name}', 'vein', *slim(verts, quad, nrm, color, uv, .22, .006))


def carpet(glb, name, to_room, normal, U, V, d, rad, skip=3):
    """The creep: a low living carpet with a swollen, lobed edge. It climbs the flanks of the veins."""
    U, V, d, rad = U[::skip], V[::skip], d[::skip, ::skip], rad[::skip, ::skip]
    A, B = np.meshgrid(U, V, indexing='ij')
    G = np.stack([A, B, np.zeros_like(A)], -1)
    wall = np.minimum(10 - np.abs(A), 8 - np.abs(B))
    spread = np.minimum(wall, 2.6 + np.hypot(A, B - 2.4) * 1.5) + 1.15 * noise(G, .42, 21) + .42 * noise(G, 1.5, 22) + .1 * noise(G, 4.2, 23)
    base = .1 * noise(G, 2.6, 24) + .06 * noise(G, 7., 25)
    flank = np.exp(-np.maximum(d, 0) / .07) * rad * .75
    for stage, front in {5: 1.0, 6: 2.1, 7: 3.7, 8: 6.6}.items():
        q = front - spread
        H = np.where(q > 0, .024 + .13 * base + .026 * np.exp(-((q - .11) / .1) ** 2) + flank, 0) * np.clip(q / .07, 0, 1) - .006
        cell = np.maximum(np.maximum(q[:-1, :-1], q[1:, :-1]), np.maximum(q[:-1, 1:], q[1:, 1:])) > 0
        i, j = np.nonzero(cell)
        nv = len(V)
        quad = np.stack([i * nv + j, (i + 1) * nv + j, (i + 1) * nv + j + 1, i * nv + j + 1], -1)
        used, inv = np.unique(quad, return_inverse=True)
        a, b = np.unravel_index(used, A.shape)
        gu, gv = np.gradient(H, U[1] - U[0])
        nrm = np.column_stack([-gu[a, b], np.ones(len(a)), -gv[a, b]])
        nrm /= np.linalg.norm(nrm, axis=1, keepdims=True)
        film = np.clip(.35 + .6 * noise(G, 1.7, 26)[a, b], 0, 1)
        color = np.column_stack([np.zeros(len(a)), film, np.clip(.75 - film, 0, 1) * .6, .5 + .5 * np.clip(H[a, b] / .05, 0, 1)])
        order = np.clip(1 - q[a, b] / (1.6 if stage < 8 else 2.9), 0, 1)
        uv = np.column_stack([1 + order, np.maximum(H[a, b], 0)])
        glb.add(f'creep_{stage}_{name}', 'vein', *slim(to_room(U[a], V[b], H[a, b]), inv.reshape(-1, 4)[:, ::-1], nrm, color, uv, .25, .008))


def all_veins(glb):
    inside = lambda q, b: abs(q[0] - b[0]) < b[2] and abs(q[1] - b[1]) < b[3]
    front = lambda x, y: any(inside((x, y), b) for b in [(-1.5, 2.3, 1.42, 1.0), (2.05, 1.4, .62, .7), (6.5, .9, 1.5, 1.1), (CHUTE, 1.6, .98, 1.58)])
    veins(glb, 'front', lambda a, b, h: np.stack([a, b, 8 - h], -1), (0, 0, -1), (-9.95, 9.95), (.05, 4.95), (CHUTE, 3.25), front, 330, [1, 2, 3, 4, 5], .055, 3)
    back = lambda x, y: y < 3.5 and min(abs(x + 6), abs(x), abs(x - 6)) < 1.85 or abs(x) < 1.0 and y > 4.05 or y > 3.4 and y < 4.1 and min(abs(x + 6), abs(x), abs(x - 6)) < 1.9
    veins(glb, 'back', lambda a, b, h: np.stack([a, b, -8 + h], -1), (0, 0, 1), (-9.95, 9.95), (.05, 4.95), (-1.6, 4.6), back, 230, [3, 4, 5, 6], .05, 5)
    left = lambda z, y: -6 < z < -2 and y < 3.05 or 1.4 < z < 4.6 and y < 2.6 or abs(y - 3.9) < .5 and min(abs(z + 5), abs(z + 1), abs(z - 3)) < 1.15
    veins(glb, 'left', lambda a, b, h: np.stack([-10 + h, b, a], -1), (1, 0, 0), (-7.95, 7.95), (.05, 4.95), (7.6, 4.6), left, 210, [2, 3, 4, 5], .05, 7)
    right = lambda z, y: .7 < z < 4.3 and y < 2.8 or -3.3 < z < -1.9 and y < 1.2 or abs(y - 3.9) < .5 and min(abs(z + 5), abs(z + 1), abs(z - 3)) < 1.15
    veins(glb, 'right', lambda a, b, h: np.stack([10 - h, b, a], -1), (-1, 0, 0), (-7.95, 7.95), (.05, 4.95), (-7.4, 4.5), right, 210, [4, 5, 6], .05, 9)
    drain = lambda x, z: abs(x) < .16 and abs(z - 2.4) < .16
    veins(glb, 'floor', lambda a, b, h: np.stack([a, h, b], -1), (0, 1, 0), (-9.95, 9.95), (-7.95, 7.95), (.28, 2.4), drain, 620, [3, 4, 5, 6, 7, 8], .085, 11, creep=True)


# --- Assembly --------------------------------------------------------------------------------
def region(job):
    name, lo, hi, res = job
    f = Field(lo, hi, res)
    f.m[:] = 0
    extras, out = {}, []
    last, seen = None, {}
    for stage in range(1, 9):
        R = room(f, stage)
        clot(f, stage)
        trunks(f, stage)
        sacs(f, stage, extras)
        columns(f, stage)
        intake(f, stage, extras)
        mouths(f, R, stage, extras)
        # Sheets and carving depend on the stage, so they go on a copy of the lasting shapes.
        g = f.copy()
        sheet(g, R, stage)
        for s in range(5, stage + 1):
            ribs(g, s)
            keel(g, s)
            spurs(g, s)
        for s in range(4, stage + 1):
            eyes(g, s, extras if s == stage else {})
        for c, h in CLEAR:
            g.carve_box(c, h, .18)
        for x, z in LAMPS:
            g.carve_box((x, 4.4, z), (.2, .42, 1.36), .16)
        F = smin(g.d, R, .17)
        first = room(f, 1) if last is None else last
        verts, quads = surface(g, F)
        verts, quads, normal, color, uv = finish(g, F, R, first, verts, quads)
        last = F
        if not len(quads):
            continue
        mid = verts[quads].mean(1)
        own = np.ones(len(quads), bool)
        for key, (a, b) in FINE.items():
            pad = -.03 if name == key else .0
            inside = np.all((mid > np.array(a) + .1 + pad) & (mid < np.array(b) - .1 - pad), 1)
            if name == key:
                own = inside
            else:
                own &= ~inside
        block = np.floor((mid[:, 0] + 10) / BLOCK).clip(0, 4).astype(int) * 4 + np.floor((mid[:, 2] + 8) / BLOCK).clip(0, 3).astype(int)
        for b in np.unique(block[own]):
            q = quads[own & (block == b)]
            used, inv = np.unique(q, return_inverse=True)
            v = verts[used]
            mark = hash((np.round(v, 4) + 0.).tobytes())
            if seen.get(b) == mark:
                continue
            seen[b] = mark
            out.append((f'grow_{stage}_{name}{b}', v, inv.reshape(-1, 4), normal[used], color[used], uv[used]))
        print(name, stage, len(quads), flush=True)
    return name, out, extras


def main():
    jobs = [('room', (-10.15, -.15, -8.15), (10.15, 5.15, 8.15), .062)]
    jobs += [(k, a, b, .038) for k, (a, b) in FINE.items()]
    glb = Glb()
    cache = os.environ.get('GROWTH_CACHE')   # reuse the volumes while working on the rest
    if cache and os.path.exists(cache):
        done = pickle.load(open(cache, 'rb'))
    else:
        with ProcessPoolExecutor(3) as pool:
            done = list(pool.map(region, jobs))
        if cache:
            pickle.dump(done, open(cache, 'wb'))
    for name, out, _ in done:
        for mesh in out:
            glb.add(mesh[0], 'flesh', *slim(*mesh[1:], .2, .03))
    for name, _, extras in done:
        if name == 'room':
            for (stage, mat), soup in sorted(extras.items()):
                soup.into(glb, f'add_{stage}_{mat}', mat)
    all_veins(glb)
    glb.save(OUT)
    tris = sum(a['count'] for a in glb.access if a['type'] == 'SCALAR') // 3
    print('anatomy.glb', len(glb.meshes), 'meshes', tris, 'triangles', len(glb.bin) // 1000000, 'MB')


if __name__ == '__main__':
    main()

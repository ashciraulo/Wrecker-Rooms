"""The tunnel behind the middle mouth: python3 art_src/throat.py (about a minute; needs NumPy, SciPy and meshoptimizer).

Writes assets/takeover/throat.glb and data/throat.json (the path the tunnel follows).

The player walks in at the mouth and comes back out of the same mouth. Halfway along, at the turn,
the game rotates them half a turn about the vertical and they walk back up the tunnel they came
down. For that to be invisible the tunnel has to look the same from the turn either way, so
everything within SIGHT of it is point-symmetric: the path, the flesh and the details.

The tunnel is modelled straight, as one distance field like the other growths, then bent along
the path. Straight coordinates: x across, y up, z from 0 at the shutter to -v at v metres in.
Names: tube_<n> the flesh, set_<n>_<material> what is seated in it, walk the plain collision
shell, lips and lips_<material> the mouth alone, for a wall with nothing else growing on it.
"""
import json, os, sys
from math import sin, cos, pi, tau
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from flesh import *
import growth

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
TURN = 54.       # metres in, where the player is turned round
SIGHT = 16.      # how far the tunnel carries on past the turn
RES = .05
BLOCK = 7.
VALVES = [(15.4, .8), (37.2, 1.)]


# --- The path --------------------------------------------------------------------------------
def heading(v):
    u = np.asarray(v, float) - TURN
    return step(2.5, 12, np.asarray(v, float)) * (.8 * np.cos(tau * u / 27) + .2 * np.cos(tau * u / 16.3))


def depth(v):
    """It leads down to the turn and climbs back from it."""
    return -2.2 * .5 * (1 - np.cos(pi * np.clip(v, 0, None) / TURN))


FINE = .02
_v = np.arange(-2, TURN + SIGHT + 1, FINE)
_h = heading(_v)
_x, _z = (np.concatenate([[0], np.cumsum((g[1:] + g[:-1]) / 2) * FINE]) for g in (-np.sin(_h), -np.cos(_h)))
_zero = np.searchsorted(_v, 0)
_x, _z = _x - _x[_zero], _z - _z[_zero] - 8


def bend(p, n=None):
    """Straight tunnel to world."""
    p = np.asarray(p, float)
    v = -p[..., 2]
    h = np.interp(v, _v, _h)
    c, s = np.cos(h), np.sin(h)
    out = np.stack([np.interp(v, _v, _x) + c * p[..., 0], p[..., 1] + depth(v), np.interp(v, _v, _z) - s * p[..., 0]], -1)
    if n is None:
        return out
    squeeze = 1 + np.interp(v, _v, np.gradient(_h, FINE)) * p[..., 0]
    nz = n[..., 2] / np.maximum(squeeze, .2)
    m = np.stack([c * n[..., 0] + s * nz, n[..., 1], -s * n[..., 0] + c * nz], -1)
    return out, m / np.maximum(np.linalg.norm(m, axis=-1, keepdims=True), 1e-9)


def other_way(p):
    """The same point as seen after the half turn."""
    return np.asarray(p, float) * (-1, 1, -1) - (0, 0, 2 * TURN)


# --- The bore ----------------------------------------------------------------------------------
MID = 1.45


def bore(v):
    """Half width, and the height of the roof."""
    v = np.asarray(v, float)
    wide = 1.78 + .16 * np.sin(v * .53 + 1) + .12 * np.sin(v * 1.21)
    tall = 3.12 + .24 * np.sin(v * .41 + 2) + .12 * np.sin(v * 1.03)
    for at, k in VALVES:
        g = np.exp(-((v - at) / .5) ** 2) * k
        wide, tall = wide - .42 * g, tall - .55 * g
    start = np.exp(-(np.maximum(v, 0) / 1.3) ** 2)
    lip = .4 * step(.35, -.4, v)                   # flares up against the back of the lips
    return wide * (1 - start) + 1.98 * start + lip, tall * (1 - start) + 3.6 * start + lip


def wall(a, v, inset=0.):
    """A point on the wall: a = 0 on the right, pi/2 overhead, pi on the left."""
    wide, tall = bore(v)
    up = tall - MID if sin(a) > 0 else 2.2
    return np.array(((wide - inset) * cos(a), max(MID + (up - inset) * sin(a), .02 + inset), -v))


def base(f):
    X, Y, Z = f.axes[0][:, None, None], f.axes[1][None, :, None], f.axes[2][None, None, :]
    V = -Z
    wide, tall = bore(V)
    wide, tall = wide.astype(np.float32), tall.astype(np.float32)
    up = np.where(Y > MID, tall - MID, 2.2)
    e = np.sqrt((X / wide) ** 2 + ((Y - MID) / up) ** 2)
    g = np.sqrt((X / wide ** 2) ** 2 + ((Y - MID) / up ** 2) ** 2)
    d = np.where(e > .05, e * (1 - e) / np.maximum(g, 1e-6), 1.5)
    ground = Y - .035 * X * X + .06 * step(.5, -.1, V)
    return smin(d, ground, .3).astype(np.float32)


def skin(f):
    """Folds, knots and pits over the whole bore."""
    d = base(f).reshape(-1)
    idx = np.flatnonzero(np.abs(d) < .42)
    p = f.points(idx)
    x, y, z = p.T
    v = -z
    under = step(.55, .1, y)                       # keep the floor walkable
    a = np.arctan2(y - MID, x)
    # Rings of muscle, as in a gut. They lean, wander, split and fade, so no two sit alike.
    lean = v + .55 * noise(p, .5, 51) + .22 * noise(p, 1.4, 52) + .16 * np.sin(a * 2 + v * .3)
    ring = np.sin(lean * 5.4 + 1.6 * noise(p, .28, 53))
    rugae = (1 - 1.5 * np.maximum(-ring, 0) ** .7) * step(-.45, .25, noise(p, .33, 54))
    # Bundles running lengthwise show where the rings don't.
    cords = np.sin(a * 13 + 2.2 * noise(p, .7, 55)) * step(.25, -.35, noise(p, .33, 54))
    warp = p + .22 * np.stack([noise(p, 1.3, 40), noise(p, 1.3, 41), noise(p, 1.3, 42)], -1)
    seam = cells(warp, 1.15, 2)
    knots = step(-.15, .3, noise(p, .5, 43))
    pit = step(.16, .5, seam)
    grow = .085 * rugae + .04 * cords + knots * (.07 * step(.22, .02, seam) - .07 * pit)
    grow += .13 * noise(p, .62, 56) + .05 * noise(p, 1.9, 57) + .02 * noise(p, 5., 58)
    grow = grow * (1 - .8 * under) + under * .022 * step(.2, .02, seam)
    grow *= step(-.35, .5, v)
    out = np.full(d.shape, 0, np.float32)
    out[:] = d
    out[idx] = d[idx] - grow
    f.d[:] = out.reshape(f.n)
    m = f.m.reshape(-1, 3)
    m[idx, 1] = np.clip(.42 * np.clip(noise(p, 1.1, 59) + .2, 0, 1) + .18 * np.clip(rugae, 0, 1), 0, .7) * (1 - .6 * under)
    m[idx, 2] = np.clip(.25 + knots * pit * .7 + .35 * under - .2 * np.clip(rugae, 0, 1), 0, 1)


def valve(f, sets):
    """Two tight places, each a puckered ring of gum with small teeth leaning the way in."""
    for n, (at, k) in enumerate(VALVES):
        r = np.random.default_rng(80 + n)
        for i, (dv, out) in enumerate([(-.42, .02), (0., .07), (.4, .03)]):
            path = [wall(a, at + dv + .1 * sin(3 * a + n), out) for a in np.linspace(-.35, pi + .35, 25)]
            f.tube(path, (.1, .16, .1)[i], .16, GUM, .2, n * 3 + i)
        for i in range(17):
            a = pi * (i + .5 + r.uniform(-.25, .25)) / 17
            s = r.uniform(.6, 1.15) * k
            tooth(f, sets, a, at + r.uniform(-.08, .08), .19, s)


def tooth(f, sets, a, v, sit, s):
    c, inward = wall(a, v, sit), wall(a, v, sit + 1) - wall(a, v, sit)
    root, gum = c - inward * .05, c + inward * .05 * s
    mid, tip = c + inward * .15 * s + (0, 0, -.03), c + inward * .27 * s + (0, 0, -.12 * s)
    f.tube([root, gum, root * .6 + mid * .4], [.11 * s, .095 * s, .05 * s], .07, GUM, .1, a)
    sets['enamel'].tube([root, gum, mid, tip], [.06 * s, .058 * s, .038 * s, .002], 9, .05, along=True)


def rings_of_teeth(f, sets):
    """The mouth's own rows carry on a little way down the throat."""
    r = np.random.default_rng(71)
    for v, count, size in [(.75, 21, 1.15), (1.7, 17, .95), (2.9, 11, .7)]:
        for i in range(count):
            a = -.12 + (pi + .24) * (i + .5 + r.uniform(-.2, .2)) / count
            tooth(f, sets, a, v + r.uniform(-.12, .12), .04, size * r.uniform(.75, 1.25))


def arches(f):
    """Ribs seated in the wall. Some span the roof, some give up half way. None match."""
    r = np.random.default_rng(23)
    v, n = 4.6, 0
    while v < TURN - 1.6:
        if min(abs(v - at) for at, _ in VALVES) > 1.3:
            side = 1 if r.random() < .5 else -1
            reach = r.choice([.95, 1.25, 1.7, 2.35, 2.75])
            lean, w = r.uniform(-.55, .55), r.uniform(.1, .165)
            aa = np.linspace(-.3, reach, 11)
            path = [wall(a if side > 0 else pi - a, v + lean * (a - .6) + .1 * sin(a * 2.3 + n), 0) for a in aa]
            taper = np.interp(np.linspace(0, 1, 11), [0, .15, .5, .85, 1], [.55, 1, 1.1, .7, .2]) * w
            f.tube(path, taper * 1.5, .22, MUSCLE, .16, n)
            proud = [wall(a if side > 0 else pi - a, v + lean * (a - .6) + .1 * sin(a * 2.3 + n), .115 * sin(pi * i / 10) ** .5) for i, a in enumerate(aa)]
            f.tube(proud[1:-1], taper[1:-1] * .95, .06, BONE, .12, n + 3)
        v += r.choice([.5, .75, 1.3, 1.9, 2.8]) * r.uniform(.85, 1.2)
        n += 1


def vessels(f):
    """Long veins that wander down the bore and fork."""
    r = np.random.default_rng(64)

    def grow(a, v, way, w, deep):
        path, radii = [wall(a, v, -.02)], [w * .4]
        for _ in range(int(r.integers(7, 15)) - 3 * deep):
            way = way * .6 + r.normal(0, .22)
            a, v = a + way, v + r.uniform(.4, .75)
            if v > TURN + 1.4 or not -.1 < a < pi + .1:
                break
            w *= r.uniform(.88, 1.)
            path.append(wall(a, v, w * .35))
            radii.append(w)
            if deep < 2 and r.random() < .22:
                grow(a, v, way + r.choice([-1, 1]) * r.uniform(.2, .4), w * .7, deep + 1)
        if len(path) > 2:
            radii[-1] = .012
            f.tube(path, radii, .09, [RAW, MUSCLE, GUM][int(r.integers(0, 3))], .2, len(path) + a)
    v = 1.5
    while v < TURN:
        grow(r.uniform(.1, pi - .1), v, r.normal(0, .15), r.uniform(.05, .13), 0)
        v += r.uniform(.35, 1.2)


def strings(f, sets):
    """Cords slung across the corners of the roof, fanning out where they take hold."""
    r = np.random.default_rng(19)
    v = 5.5
    while v < TURN - 2.4:
        a, b = sorted(r.uniform(.45, pi - .45, 2))
        if b - a > .5 and min(abs(v - at) for at, _ in VALVES) > 1.2:
            far = v + r.uniform(-.7, .7)
            p, q = wall(a, v), wall(b, far)
            hang = (p + q) / 2
            hang[1] = max(hang[1] - r.uniform(0, .12), 2.15)
            w = r.uniform(.022, .05)
            f.tube([p, p * .75 + hang * .25, hang, q * .75 + hang * .25, q], [w * 3.2, w * 1.2, w, w * 1.2, w * 3.2], .12, MUSCLE if r.random() < .6 else FAT, .15, v)
            for end, a0 in ((p, a), (q, b)):
                for t in (-.24, .2):
                    f.tube([wall(a0 + t, -end[2] + t * .8), end * .8 + hang * .2, end * .55 + hang * .45], [w * 2, w * .9, w * .6], .1, MUSCLE, .15, v + t)
            if r.random() < .7:
                s = hang + (0, -.01, 0)
                sets['slime'].tube([s, s + (0, -.05, 0), s + (0, -.16, 0), s + (.01, -r.uniform(.22, .42), 0)], [.03, .011, .006, .012], 6)
        v += r.uniform(.8, 3.1)


def scatter(f, sets):
    """Blisters, clutches of horns and split sacs of spawn, never in the way of the player."""
    r = np.random.default_rng(37)
    placed = []
    for _ in range(4200):
        kind = r.choice(['blister', 'horn', 'spawn'], p=[.8, .1, .1])
        a, v = r.uniform(-.12, pi + .12), r.uniform(3.6, TURN - 1.4)
        q = {'blister': .07 + .2 * r.random() ** 2.6, 'horn': r.uniform(.07, .12), 'spawn': r.uniform(.17, .27)}[kind]
        c = wall(a, v)
        if min(abs(v - at) for at, _ in VALVES) < .9 + q or c[1] < .5 + q:
            continue
        if kind == 'horn' and (c[1] < 1.5 or c[1] > 2.7):
            continue
        if any(np.linalg.norm(c - o) < (q + k) * 1.75 for o, k in placed):
            continue
        # Walk out from the middle until the surface is met.
        ray = np.array((0, 1.6, -v)) + (c - (0, 1.6, -v)) * np.linspace(.3, 1.25, 70)[:, None]
        hit = np.flatnonzero(f.sample(f.d, ray) < 0)
        if not len(hit) or not hit[0]:
            continue
        c = ray[hit[0]]
        d = np.array((0, 1.6, -v)) - c
        d /= np.linalg.norm(d)
        u = np.cross(d, (.31, .4, .86))
        u /= np.linalg.norm(u)
        w = np.cross(d, u)
        around = lambda t, k: (u * cos(t) + w * sin(t)) * k
        placed.append((c, q))
        i = len(placed)
        if kind == 'blister':
            f.tube([c + d * .02 + around(t, q * 1.3) for t in np.linspace(0, tau, 17)], q * .34 + .02, .05, MUSCLE, .15, i)
            f.bulb(c + d * q * .1, q * .98, .02, DOME)
        elif kind == 'horn':
            for k in range(int(r.integers(1, 4))):
                t, s = k * 2.4 + r.uniform(-.3, .3), q * r.uniform(.6, 1.)
                b = c + around(t, q * 1.7 * (k > 0))
                way = d + around(t, .5 * (k > 0))
                curl = around(t + .6, .5) + (0, .3, 0)
                path = [b - way * s * 1.5, b + way * s * .7, b + way * s * 2.2 + curl * s * .7, b + way * s * 3.3 + curl * s * 2.2]
                f.tube([path[0], path[1]], [s * 2, s * 1.1], .12, MUSCLE, .15, i + k)
                sets['enamel'].talon([path[0] * .4 + path[1] * .6, *path[1:]], s * 1.1, i + k, spacing=.04)
        else:
            f.bulb(c, (q * 1.5,) * 3, .16, MUSCLE, .2, i)
            f.carve_ball(c + d * q * 1.35, q, .07, RAW)
            f.tube([c + d * q * 1.32 + around(t, q * (.98 + .08 * sin(3 * t))) for t in np.linspace(0, tau, 19)], q * .17, .05, GUM, .2, i)
            for _k in range(15):
                t, e, s = r.uniform(0, tau), q * .7 * r.random() ** .5, q * r.uniform(.2, .34)
                sets['spawn'].ball(c + d * q * r.uniform(.6, .85) + around(t, e), s, 12)
        if len(placed) > 260:
            break


EYES = [(8.6, 2.75), (23.4, .5), (31.2, 2.3), (46.3, .62)]


def eyes(f):
    """Lidded like the ones in the workshop, but smaller. The balls are placed after bending."""
    for n, (v, a) in enumerate(EYES):
        c = wall(a, v)
        s = 1 if cos(a) > 0 else -1
        at = lambda y, z, out: np.array((c[0] - s * out, c[1] + y, c[2] + z))
        f.bulb(at(0, 0, -.1), (.36, .56, .62), .25, MUSCLE, .12, n)
        for k, (ry, rz, out, w) in enumerate([(.2, .32, .26, .06), (.32, .43, .17, .065), (.45, .55, .06, .07)]):
            f.tube([at(ry * sin(t) * (1 - .18 * cos(t) ** 2), rz * cos(t), out) for t in np.linspace(0, tau, 23)], w, .07, MUSCLE if k else GUM, .14, n + k)
        f.carve_ball(at(0, 0, 0), .29, .05, RAW)
        f.carve_ball(at(0, 0, .3), (.3, .17, .26), .05, RAW)


# --- Building ------------------------------------------------------------------------------------
def symmetric(f, grid):
    """Past the turn the field is the near side turned about it, blended where they meet."""
    k = int(round(-TURN / f.res)) - f.i0[2]        # the slice at the turn
    n = min(k, grid.shape[2] - 1 - k)
    near, far = grid[:, :, k:k + n + 1], grid[:, :, k - n:k + 1][::-1, :, ::-1]
    w = step(-1.2, 1.2, np.arange(n + 1) * f.res)  # .5 at the turn, 1 on the near side
    w = w.reshape(1, 1, -1, *[1] * (grid.ndim - 3))
    a = near * w + far * (1 - w)
    grid[:, :, k:k + n + 1] = a
    grid[:, :, k - n:k + 1] = a[::-1, :, ::-1]


class Tube(Glb):
    """Adds the distance to the turn, so the walls can swallow in step on both sides of it."""

    def add(self, name, material, verts, faces, normal=None, color=None, uv=None, run=None):
        super().add(name, material, verts, faces, normal, color, uv)
        if run is not None:
            two = np.column_stack([run, np.zeros(len(run))]).astype(np.float32)
            self.meshes[-1]['primitives'][0]['attributes']['TEXCOORD_1'] = self._put(two, 'VEC2', 34962)


def tunnel(glb):
    # Whole cells either side of x = 0 and of the turn, so turned copies land on the grid.
    f = Field((-2.7, -.5, -(TURN + SIGHT)), (2.7, 4.3, .4), RES)
    sets = {k: Soup() for k in ('enamel', 'spawn', 'slime')}
    skin(f)
    print('skin', flush=True)
    vessels(f)
    arches(f)
    valve(f, sets)
    rings_of_teeth(f, sets)
    strings(f, sets)
    eyes(f)
    scatter(f, sets)
    # Nothing may stick up out of the path.
    f.carve_box((0, 1.25, -TURN / 2), (.62, 1.05, TURN / 2 + 1), .2)
    symmetric(f, f.d)
    symmetric(f, f.m)
    verts, quads = surface(f, f.d)
    print('surface', len(quads), flush=True)
    ones = np.ones(f.n, np.float32)
    verts, quads, normal, color, uv = finish(f, f.d, ones, ones * 0, verts, quads)
    uv[:] = (1, 0)
    block = np.floor(-verts[quads].mean(1)[:, 2] / BLOCK).clip(0).astype(int)
    for b in np.unique(block):
        q = quads[block == b]
        used, inv = np.unique(q, return_inverse=True)
        v, tri, n, c, t = slim(verts[used], inv.reshape(-1, 4), normal[used], color[used], uv[used], .16, .012)
        w, m = bend(v, n)
        glb.add(f'tube_{b}', 'flesh', w, tri, m, c, t, -v[:, 2] - TURN)
    for kind, soup in sets.items():
        v, q = np.concatenate(soup.v), np.concatenate(soup.f)
        c, t = np.concatenate(soup.c), np.concatenate(soup.u)
        mid = -v[q].mean(1)[:, 2]
        near = q[mid < TURN - .3]
        turned = q[(mid < TURN - .3) & (mid > TURN - SIGHT)]
        v, q = np.concatenate([v, other_way(v)]), np.concatenate([near, turned + len(v)])
        c, t = np.concatenate([c, c]), np.concatenate([t, t])
        block = np.floor(-v[q].mean(1)[:, 2] / BLOCK).clip(0).astype(int)
        for b in np.unique(block):
            used, inv = np.unique(q[block == b], return_inverse=True)
            glb.add(f'set_{b}_{kind}', kind, bend(v[used]), inv.reshape(-1, 4), None, c[used], t[used], -v[used][:, 2] - TURN)
    balls = [wall(a, v) for v, a in EYES]
    balls += [other_way(c) for c in balls if -c[2] > TURN - SIGHT]
    for n, c in enumerate(balls):
        s = Soup()
        s.ball(bend(c), .26, 28)
        s.into(glb, f'set_e{n}_eye', 'eye')


def shell(glb):
    """What the player walks on and bumps into: a plain corridor a little inside the flesh."""
    rings = []
    vs = np.arange(0, TURN + SIGHT + .01, .5)
    for v in vs:
        w = min(.75 * bore(v)[0] - .18, 1.25)
        if v < 1:
            w = 1.4 + (w - 1.4) * v
        rings.append([(-w, 0, -v), (w, 0, -v), (w + .1, 2.6, -v), (-w - .1, 2.6, -v)])
    rings = np.array(rings)
    k = np.arange(len(rings) - 1)[:, None] * 4
    quads = np.concatenate([np.column_stack([k + i, k + (i + 1) % 4, k + 4 + (i + 1) % 4, k + 4 + i]) for i in range(4)])
    end = (len(rings) - 1) * 4
    quads = np.concatenate([quads, [[end, end + 1, end + 2, end + 3]]])
    glb.add('walk', 'walk', bend(rings).reshape(-1, 3), quads)


def lips(glb):
    """The middle mouth by itself, torn at the edge and holding on to a bare wall by its roots."""
    f = Field((-3.4, -.15, -8.15), (3.4, 5.1, -6.), .038)
    R = growth.room(f, 8)
    extras = {}
    growth.mouths(f, R, 8, extras)
    X, Y, Z = f.mesh(tuple(slice(0, n) for n in f.n))
    P = np.stack(np.broadcast_arrays(X, Y, np.float32(-7.9)), -1)
    rho = np.sqrt((X / 2.02) ** 2 + ((Y - 2.4) / 1.66) ** 2)
    torn = cells(P + .2 * np.stack([noise(P, 1.3, 40), noise(P, 1.3, 41), 0 * P[..., 0]], -1), 1.6, 4)
    ragged = rho + .16 * noise(P, 1.1, 9) + .22 * step(.1, .4, torn)
    f.d += .7 * step(1.24, 1.62, ragged)
    r = np.random.default_rng(6)
    for i in range(24):
        a = tau * (i + r.uniform(-.35, .35)) / 24
        if sin(a) < -.75:
            continue
        reach, q, path = r.uniform(1.4, 1.95), 1.02, []
        while q < reach:
            path.append((2.02 * q * cos(a), min(max(2.4 + 1.66 * q * sin(a), .05), 4.93), -7.96))
            q, a = q + .13, a + r.normal(0, .06)
        w = r.uniform(.07, .15)
        f.tube(path, np.linspace(1, .12, len(path)) * w, .13, MUSCLE if i % 3 else RAW, .2, i)
    for i in range(13):
        t = tau * (i + .5 + .32 * sin(i * 5.1)) / 13
        if sin(t) < -.93 or sin(t) > .97:
            continue
        at = lambda q, h: np.array((2.02 * q * cos(t), 2.4 + 1.66 * q * sin(t), -8 + h))
        s = 1 + .5 * sin(i * 2.4)
        growth.talon(f, [at(1.16, .3), at(1.21, .6), at(1.36, .84 + .1 * s), at(1.38 + .02 * s, 1.02 + .2 * s)], .075 * s, i, extras, 8)
    # The dark behind the lips, wide enough to meet them as they close.
    extras[8, 'void'] = Soup()
    extras[8, 'void'].ball((0, 2.4, -7.85), (2.02 * .58, 1.66 * .58, .03), 40)
    F = smin(f.d, R, .1)
    verts, quads = surface(f, F)
    verts, quads, normal, color, uv = finish(f, F, R, R, verts, quads)
    # Everything goes back into the wall when it closes, however far out it stands.
    glb.add('lips', 'flesh', *slim(verts, quads, normal, color, uv, .2, .012))
    for (_, kind), soup in sorted(extras.items()):
        soup.into(glb, f'lips_{kind}', kind)
    print('lips', len(quads), flush=True)


def sight():
    """How far along the path anyone near the turn can see. It has to stay inside SIGHT."""
    v = np.arange(0, TURN + SIGHT, .25)
    far = 0
    for v0 in np.arange(TURN - 14, TURN + .1, 1):
        for x0 in (-1.2, 0, 1.2):
            a = bend((x0, 1.6, -v0))
            for x1 in np.linspace(-1.9, 1.9, 9):
                for v1 in v[v > v0]:
                    b = bend((x1, 1.6, -v1))
                    line = a + (b - a) * np.linspace(0, 1, 60)[:, None]
                    # Nearest path point for each step along the line of sight.
                    e = np.hypot(line[:, None, 0] - np.interp(v, _v, _x), line[:, None, 2] - np.interp(v, _v, _z))
                    j = e.argmin(1)
                    if np.any(e[np.arange(60), j] > bore(v[j])[0] + .15):
                        break
                    far = max(far, v1)
    return far - TURN


def main():
    glb = Tube()
    tunnel(glb)
    shell(glb)
    lips(glb)
    glb.save(os.path.join(ROOT, 'assets/takeover/throat.glb'))
    v = np.arange(0, TURN + SIGHT + .01, .5)
    line = np.column_stack([bend(np.column_stack([v * 0, v * 0, -v])), heading(v)])
    with open(os.path.join(ROOT, 'data/throat.json'), 'w') as out:
        json.dump({'step': .5, 'turn': TURN, 'path': np.round(line, 4).tolist()}, out, separators=(',', ':'))
    tris = {m['name']: glb.access[m['primitives'][0]['indices']]['count'] // 3 for m in glb.meshes}
    print('throat.glb', len(tris), 'meshes', sum(tris.values()), 'triangles', len(glb.bin) // 1000000, 'MB, biggest', max(tris.values()))


if __name__ == '__main__':
    print('sees %.1f m past the turn' % sight()) if 'sight' in sys.argv else main()

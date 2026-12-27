"""Growths fused to the vehicles: python3 art_src/car_growth.py /tmp/cars.json [ids]
(NumPy, SciPy, meshoptimizer). Run tools/dump_cars.tscn first to write the JSON.

The car's own panels go into the distance field, so tissue flares out of the metal. One skin
covers the whole car and is then cut by whichever part each face lies on. Take a door off and
its share of the growth tears away with it. Writes assets/takeover/cars/<id>.glb with meshes
named <level>--<part>--<material>.
"""
import json, os, sys, zlib
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from flesh import *

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../assets/takeover/cars')
RES = .03
SHARED = {'line_saloon': 'saloon', 'line_ute': 'ute'}   # same body, so they use the same file


def scatter(tris, gap=.014):
    """Points over every triangle, close enough together to stand in for the surface."""
    t = np.asarray(tris, np.float32).reshape(-1, 3, 3)
    longest = np.max([np.linalg.norm(t[:, i] - t[:, i - 1], axis=1) for i in range(3)], 0)
    out = []
    for n in np.unique(np.ceil(longest / gap)):
        n = int(max(n, 1))
        s = t[np.maximum(np.ceil(longest / gap), 1) == n]
        i, j = np.meshgrid(np.arange(n + 1), np.arange(n + 1), indexing='ij')
        k = i + j <= n
        a, b = (i[k] / n)[None, :, None], (j[k] / n)[None, :, None]
        out.append((s[:, None, 0] * (1 - a - b) + s[:, None, 1] * a + s[:, None, 2] * b).reshape(-1, 3))
    p = np.concatenate(out)
    return p[np.unique(np.round(p / (gap * .6)).astype(np.int32), axis=0, return_index=True)[1]]


def build(job):
    name, car = job
    b = car['body']
    side, belt, roof, nose, tail, sill, wb, wr = (b[k] for k in ('side', 'belt', 'roof', 'nose', 'tail', 'sill', 'wb', 'wr'))
    owners = [o for o in car['groups'] if not o.startswith('wheel') and car['groups'][o]]
    pts = [scatter(car['groups'][o]) for o in owners]
    who = np.concatenate([np.full(len(p), i) for i, p in enumerate(pts)])
    pts = np.concatenate(pts)
    tree = cKDTree(pts)
    f = Field((tail - .45, -.03, -side - .35), (nose + .45, roof + .45, side + .35), RES)
    P = f.points(np.arange(f.n.prod()))
    R = tree.query(P, distance_upper_bound=.4, workers=1)[0]
    R = np.where(np.isfinite(R), R, .4).astype(np.float32).reshape(f.n)
    x, y, z = P.T
    r = np.random.default_rng(zlib.crc32(name.encode()))
    seed = r.uniform(0, 9)
    # Outside of the body only. The cabin and the engine bay are seen through gaps and openings.
    up = np.clip((x - b['cr']) / max(b['rb'] - b['cr'], .02), 0, 1) if b['style'] != 'hatch' else np.clip((x - tail) / (b['rb'] - tail), 0, 1)
    top = belt + (roof - belt) * np.minimum(up, np.clip((b['cf'] - x) / (b['cf'] - b['rf']), 0, 1))
    if b['style'] == 'ute':
        top = np.where(x < b['cr'], belt - .14, top)
    out = np.maximum.reduce([np.abs(z) - side + .05, y - top + .05, np.abs(x) - (nose - tail) / 2 + .06])
    skin = step(-.05, .03, out) * step(sill - .06, sill + .06, y)
    glb, extras, last = Glb(), {}, R
    front = [o for o in ('front_bumper',) if o in car['groups']]
    lip = np.asarray(car['groups'][front[0]], np.float32).reshape(-1, 3)[:, 1].max() if front else .5
    eye_side = 1 if r.random() < .5 else -1

    def cord(level_scale, count):
        # Cords climb out of the wheel arches and run along the seams, hugging the panels.
        for _ in range(count):
            s, w = r.choice([-1, 1]), r.choice([-1, 1]) * wb
            q = r.uniform(.016, .034) * level_scale
            x0, a = w + r.uniform(-.3, .3), r.uniform(-.5, .5)
            g = side + .0
            path = [(x0, wr + .02 + np.sqrt(max((wr + .06) ** 2 - (x0 - w) ** 2, .01)), s * g)]
            for t in (.3, .6, 1.):
                yy = min(path[0][1] + (belt - path[0][1]) * t * 1.05, belt)
                path.append((np.clip(x0 + a * t * 1.6 + r.uniform(-.1, .1), tail + .05, nose - .05), yy, s * g))
            last_x = path[-1][0]
            over = roof + .02 if b['rb'] < last_x < b['rf'] else belt + .02 if b['style'] != 'ute' or last_x > b['cr'] else belt - .12
            if over > roof:
                path += [(last_x, (belt + roof) / 2, s * (side - .01)), (last_x, roof + .01, s * (side - .04)), (last_x + a * .3, roof + .03, s * side * .55), (last_x + a * .5, roof + .03, s * side * .15)]
            else:
                path += [(last_x + a * .1, over, s * (side - .08)), (last_x + a * .4, over, s * side * .5), (last_x + a * .5, over, s * side * .2)]
            f.tube(path, np.linspace(1.5, .35, len(path)) * q, .07, MUSCLE if r.random() < .7 else RAW, .2, r.uniform(0, 9))

    def horn(path, w, seed):
        path = np.asarray(path, float)
        a, c = path[0], path[1]
        f.tube([a, c, c * .7 + path[2] * .3], [w * 2.1, w * 1.7, w * .95], .06, MUSCLE, .15, seed)
        owner = owners[who[tree.query(a)[1]]]
        for l in range(level, 4):
            extras.setdefault((l, owner, 'enamel'), Soup()).talon([a * .3 + c * .7, *path[1:]], w * 1.1, seed, 11, .035)

    near = np.flatnonzero(R.reshape(-1) < .16)
    web = np.full(len(P), 1., np.float32)
    web[near] = cells(P[near] + .1 * np.stack([noise(P[near], 3.1, seed + q) for q in (5, 6, 7)], -1), 3.1, seed)

    for level in (1, 2, 3):
        cord([.85, 1.1, 1.4][level - 1], [7, 8, 9][level - 1])
        for _ in range([3, 6, 9][level - 1]):
            s, w = r.choice([-1, 1]), r.choice([-1, 1]) * wb
            q = r.uniform(.035, .075)
            f.bulb((w + r.uniform(-.5, .5), r.uniform(.72, belt), s * (side - .01)), (q * 1.3, q, q * .8), .07, FAT if r.random() < .5 else RAW, .2, r.uniform(0, 9))
        if level == 2:
            for s in (-1, 1):
                for i in range(3):
                    x0 = tail + .3 + i * .28
                    y0 = belt - (.14 if b['style'] == 'ute' else .03)
                    path = [(x0, y0 - .1, s * (side - .05)), (x0 - .05, y0 + .06, s * (side + .01)), (x0 - .16, y0 + .18, s * (side + .04)), (x0 - .32, y0 + .26 - .03 * i, s * (side + .02))]
                    horn(path, .046, i)
            # A few more shoulder out of the roof's edge and the front wings.
            for s in (-1, 1):
                for i, (x0, y0, z0) in enumerate([(b['rf'] - .12, roof, side - .1), ((b['rf'] + b['rb']) / 2 - .1, roof, side - .08), (nose - .5, belt, side - .06), (nose - .78, belt, side - .04)]):
                    if r.random() < .75:
                        k = r.uniform(.7, 1.15)
                        horn([(x0, y0 - .05, s * z0), (x0 - .01, y0 + .05, s * (z0 + .03)), (x0 - .07 * k, y0 + .13 * k, s * (z0 + .06)), (x0 - .19 * k, y0 + .19 * k, s * (z0 + .05))], .036 * k, i + 7)
        if level == 3:
            # Ribs clasp the pillars, which stay on the car, and close over the roof.
            spans = [(b['cf'] - .04, b['rf']), (b['cr'] + (.05 if b['style'] == 'ute' else -.04), b['rb'])] if b['style'] != 'hatch' else [(b['cf'] - .04, b['rf']), (b['cr'] - .05, b['rb'] + .3)]
            for i, (low, high) in enumerate(spans):
                for s in (-1, 1):
                    path = [(low, sill + .12, s * (side - .01)), (low, (sill + belt) / 2, s * (side + .02)), (low, belt, s * (side + .025)), ((low + high) / 2, (belt + roof) / 2, s * (side + .02)),
                            (high, roof + .01, s * (side - .02)), (high, roof + .05, s * side * .6), (high + .02, roof + .055, 0)]
                    f.tube(path, [.05, .07, .07, .064, .068, .06, .055], .1, FAT, .16, i)
                    f.tube([(p[0], p[1] + (.02 if p[1] > roof else 0), p[2] + s * (.025 if p[1] < roof else 0)) for p in path], [.012, .05, .052, .044, .05, .043, .04], .035, BONE, .1, i + 5)
        g = f.copy()
        # A sheet that spreads from the arches, the seams and the roof edge.
        cover = {1: -.02, 2: .3, 3: .62}[level]
        n = noise(P, 1.5, seed) * .6 + noise(P, 3.7, seed + 1) * .3
        arch = np.exp(-((np.abs(x) - wb) / .55) ** 2)
        mask = step(-.12, .16, n + cover - .42 + .3 * arch) * skin
        # Flesh crosses the panels in cords and leaves windows of paint, which close as it thickens.
        shut = [.15, .2, .3][level - 1] + .1 * noise(P, 1.9, seed + 6)
        mask = mask * step(shut + .09, shut - .03, web)
        fibre = np.sin((x * 1.1 + y * 1.6) * 17 + 2.4 * noise(P, 2.1, seed + 2))
        thick = (.034 + .012 * level * noise(P, 4.4, seed + 3) + .009 * fibre + .02 * step(.2, .0, web)) * mask - .06 * (1 - mask)
        d = (R.reshape(-1) - thick).astype(np.float32).reshape(f.n)
        before = g.d.copy()
        g.blend(tuple(slice(0, k) for k in f.n), d, .05, MUSCLE)
        film = (np.clip(.45 + .8 * noise(P, 2.2, seed + 4), 0, 1).reshape(f.n) * step(-.02, .02, before - d))[..., None]
        g.m[..., 1:2] = np.clip(g.m[..., 1:2] + film * (1 - g.m[..., 0:1]) * .8, 0, 1)
        # Blisters swell in the thick of it.
        for _ in range([0, 7, 16][level - 1]):
            k = r.integers(len(near))
            c, q = P[near[k]], r.uniform(.028, .062)
            if R.reshape(-1)[near[k]] > .03 or mask[near[k]] < .8 or min(np.linalg.norm(c - np.array(p)) for p in car['bolts']) < .15:
                continue
            g.bulb(c, q * 1.35, .04, MUSCLE, .1, k)
            g.bulb(c + (np.sign(c[1] - belt + .1) * np.array((0, .5, 0)) + (0, 0, np.sign(c[2]) * .4)) * q, q, .012, DOME)
        if level >= 2:
            # One headlight has become an eye.
            c = np.array((nose - .06, belt - .1, eye_side * (side - .17)))
            g.bulb(c + (-.02, 0, 0), (.1, .15, .2), .07, MUSCLE, .1, 1)
            for q, w, h in [((.085, .125), .028, .06), ((.12, .175), .03, .03)]:
                g.tube([(c[0] + h, c[1] + q[0] * np.sin(a), c[2] + q[1] * np.cos(a)) for a in np.linspace(0, 2 * np.pi, 17)], w, .04, GUM, .12, 2)
            g.carve_ball(c, (.135, .1, .135), .03, RAW)
            g.carve(c - (0, .08, .12), c + (.3, .08, .12), lambda X, Y, Z: (np.sqrt(((Y - c[1]) / .068) ** 2 + ((Z - c[2]) / .112) ** 2) - 1) * .068 + np.maximum(0, c[0] - X), .03, RAW)
            extras.setdefault((level, 'shell', 'eye'), Soup()).ball(c - (.012, 0, 0), .115, 24)
        if level == 3:
            # Its grille is a mouth: the upper teeth hang from the body, the lower ones ride on the bumper.
            half = side - .36
            for up_jaw, owner, yy in [(1, 'shell', belt - .05), (-1, 'front_bumper', lip + .02)]:
                xx = nose + (.035 if up_jaw > 0 else .07)
                g.tube([(xx, yy + .02 * np.sin(q * 9), q) for q in np.linspace(-half, half, 11)], [.03] + [.052] * 9 + [.03], .06, GUM, .2, up_jaw)
                teeth = extras.setdefault((level, owner, 'enamel'), Soup())
                for q in np.linspace(-half + .05, half - .05, 15):
                    s, zz = r.uniform(.7, 1.3), q + r.uniform(-.012, .012)
                    g.tube([(xx + .01, yy, zz), (xx + .03, yy - up_jaw * .05 * s, zz)], [.034 * s, .024 * s], .025, GUM, .1, q)
                    teeth.tube([(xx + .01, yy, zz), (xx + .034, yy - up_jaw * .055 * s, zz), (xx + .036, yy - up_jaw * .11 * s, zz + .004), (xx + .01, yy - up_jaw * .19 * s, zz + .01)], [.018 * s, .018 * s, .012 * s, .001], 7, .03, along=True)
        for s in (-1, 1):
            for w in (-1, 1):
                g.carve((w * wb - wr, 0, s * side - .3), (w * wb + wr, 2 * wr, s * side + .3), lambda X, Y, Z: np.hypot(X - w * wb, Y - wr) - wr - .02, .04)
        # Bolts have to stay readable and reachable.
        for p in car['bolts']:
            g.carve_ball(p, .085, .035)
        F = smin(g.d, R, .045)
        verts, quads = surface(g, F)
        verts, quads, normal, color, uv = finish(g, F, R, last, verts, quads, .005)
        last = F
        mid = verts[quads].mean(1)
        own = who[tree.query(mid)[1]]
        # The shader feathers by coat depth in room-sized steps, so scale the car's thinner coat up.
        uv[:, 0] = np.clip(uv[:, 0] * 3, 0, .99)
        for i, o in enumerate(owners):
            q = quads[own == i]
            if len(q) < 12:
                continue
            used, inv = np.unique(q, return_inverse=True)
            glb.add(f'{level}--{o}--flesh', 'flesh', *slim(verts[used], inv.reshape(-1, 4), normal[used], color[used], uv[used], .2, .01))
    for (level, o, mat), soup in extras.items():
        soup.into(glb, f'{level}--{o}--{mat}', mat)
    os.makedirs(OUT, exist_ok=True)
    glb.save(os.path.join(OUT, name + '.glb'))
    return name, len(glb.meshes), sum(a['count'] for a in glb.access if a['type'] == 'SCALAR') // 3, len(glb.bin) // 1000


if __name__ == '__main__':
    cars = json.load(open(sys.argv[1]))
    names = sys.argv[2:] or [c for c in cars if c not in SHARED]
    with ProcessPoolExecutor(4) as pool:
        for row in pool.map(build, [(n, cars[n]) for n in names]):
            print(*row, flush=True)

"""The Gullet, from person to monster: python3 art_src/gullet.py [stages] (NumPy, SciPy, meshoptimizer).

It ages with the workshop. Stage 0 is a very tall, thin employee in coveralls. Each takeover
stage changes them a little more, until stage 8 is the full Gullet on the same lanky frame.
Every stage is one fused volume like the room's growths. The clothes are a layer on the body
that tears where the change breaks through. Writes assets/takeover/gullet/<stage>.glb, each
with its own rig (same bone names) and one mesh per material. It faces -Z.

UV2.y of the hide says what the surface is: 0 flesh, 1 human skin, 2 cloth, 3 hair and leather.
"""
import json, os, struct, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from flesh import *

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../assets/takeover/gullet')
sin, cos, pi, tau = np.sin, np.cos, np.pi, 2 * np.pi
SKIN = (0., .78, 0.)
SINEW = (.12, .55, 0.)
NECK = 2.055            # the head is modelled on a finer grid above this line, inside the collar


def mix(a, b, t):
    return np.asarray(a, float) * (1 - t) + np.asarray(b, float) * t


# --- Rig: bones carry no rest rotation -------------------------------------------------------
def joints(m):
    """Where the person's joints are, and where they end up. Arms and hands keep growing."""
    j = {'pelvis': (0, 1.24, 0), 'spine': (0, 1.42, 0), 'throat': (0, 2.0, -.005)}
    j['arm'] = mix((.188, 1.905, 0), (.235, 1.93, .005), m)
    j['elbow'] = mix((.24, 1.555, .02), (.345, 1.47, .075), m)
    j['wrist'] = mix((.264, 1.225, -.035), (.335, .985, -.125), m)
    j['leg'] = mix((.088, 1.225, 0), (.1, 1.225, 0), m)
    j['knee'] = mix((.1, .665, -.012), (.132, .675, -.085), m)
    j['heel'] = mix((.108, .1, .02), (.152, .11, .03), m)
    return {k: np.asarray(v, float) for k, v in j.items()}


PARENT = {'pelvis': None, 'spine': 'pelvis', 'throat': 'spine', 'arm': 'spine', 'elbow': 'arm', 'wrist': 'elbow',
          'leg': 'pelvis', 'knee': 'leg', 'heel': 'knee'}


def bones(m):
    out = []
    for name, p in joints(m).items():
        up = PARENT[name]
        if abs(p[0]) < 1e-9:
            out.append((name, up, p))
            continue
        for s, side in ((-1, 'L'), (1, 'R')):
            out.append((name + side, up if up in ('pelvis', 'spine') else up + side, p * (s, 1, 1)))
    return out


def arm_line(m, y):
    """Distance from the middle of the body to the arm's centre line at this height."""
    j = joints(m)
    return np.interp(y, [.3, j['wrist'][1], j['elbow'][1], j['arm'][1], 2.1], [j['wrist'][0], j['wrist'][0], j['elbow'][0], j['arm'][0], j['arm'][0]])


def weights(p, m, claws=False):
    j, rig = joints(m), bones(m)
    names = [b[0] for b in rig]
    x, y = np.abs(p[:, 0]), p[:, 1]
    line = arm_line(m, y)
    # Hands hang close beside the hips, so the split between them is tighter down there.
    low = step(1.42, 1.32, y)
    inner = line - mix(mix(.075, .1, m), mix(.055, .13, m), low) - (.045 if claws else 0) * (y < j['wrist'][1] - .12)
    arm = step(inner, inner + mix(.045, mix(.015, .03, m), low), x) * (y > .35) * step(j['arm'][1] + .1, j['arm'][1] + .015, y)
    elbow = arm * step(j['elbow'][1] + .07, j['elbow'][1] - .07, y)
    wrist = arm * step(j['wrist'][1] + .035, j['wrist'][1] - .035, y)
    body = 1 - arm
    leg = body * step(j['leg'][1] + .06, j['leg'][1] - .13, y) * step(0, .06, x)
    knee = leg * step(j['knee'][1] + .08, j['knee'][1] - .08, y)
    heel = leg * step(j['heel'][1] + .06, j['heel'][1] - .04, y)
    head = body * step(1.96, 2.1, y) * step(.3, .25, x)
    torso = body * step(j['pelvis'][1] + .03, j['pelvis'][1] + .3, y)
    w = np.zeros((len(p), len(rig)), np.float32)
    w[:, names.index('pelvis')] = np.maximum(body - torso - leg, 0)
    w[:, names.index('spine')] = np.maximum(torso - head, 0)
    w[:, names.index('throat')] = head
    for s, side in ((-1, 'L'), (1, 'R')):
        here = (p[:, 0] < 0) == (s < 0)
        for name, v in (('arm', arm - elbow), ('elbow', elbow - wrist), ('wrist', wrist), ('leg', leg - knee), ('knee', knee - heel), ('heel', heel)):
            w[:, names.index(name + side)] = np.maximum(v, 0) * here
    order = np.argsort(-w, 1)[:, :4]
    top = np.take_along_axis(w, order, 1)
    return order.astype(np.uint8), (top / np.maximum(top.sum(1, keepdims=True), 1e-6)).astype(np.float32)


class Rigged(Glb):
    """Adds skinning. UV and UV2.x hold the rest position, so the pattern stays put on the skin."""

    def __init__(self, m):
        super().__init__()
        self.m = m

    def limbs(self, name, verts, tri, normal, color, extra):
        j, w = weights(verts, self.m, name == 'enamel')
        # A triangle shared between a hand and a leg would stretch into a sheet with every step.
        far = np.array([b[0][:-1] in ('elbow', 'wrist') for b in bones(self.m)])
        hand = (far[j] * w).sum(1)[tri]
        torn = (np.ptp(hand, 1) > .3) & (verts[tri][:, :, 1].max(1) < joints(self.m)['wrist'][1] + .1)
        assert torn.sum() < 9, f'{name}: {torn.sum()} triangles join a hand to a leg'
        self.add(name, 'gullet_' + name, verts, tri, normal, color, verts[:, :2])
        attr = self.meshes[-1]['primitives'][0]['attributes']
        attr['TEXCOORD_1'] = self._put(np.column_stack([verts[:, 2], extra]).astype(np.float32), 'VEC2', 34962)
        attr['JOINTS_0'] = self._put(j, 'VEC4', 34962)
        attr['WEIGHTS_0'] = self._put(w, 'VEC4', 34962)

    def rig(self):
        rig = bones(self.m)
        first = len(self.nodes)
        for n in self.nodes:
            n['skin'] = 0
        at = {b[0]: b[2] for b in rig}
        for name, parent, pos in rig:
            node = {'name': name, 'translation': (pos - (at[parent] if parent else 0)).tolist()}
            kids = [first + i for i, b in enumerate(rig) if b[1] == name]
            if kids:
                node['children'] = kids
            self.nodes.append(node)
        inverse = np.tile(np.eye(4, dtype=np.float32), (len(rig), 1, 1))
        inverse[:, 3, :3] = [-b[2] for b in rig]
        bind = self._put(inverse.reshape(-1, 16), 'MAT4', None)
        self.views[-1].pop('target')
        self.nodes.append({'name': 'GulletRig', 'children': list(range(first + 1))})
        self.skins = [{'name': 'GulletRig', 'inverseBindMatrices': bind, 'joints': [first + i for i in range(len(rig))]}]

    def save(self, path):
        self.rig()
        super().save(path)
        raw = open(path, 'rb').read()
        n = struct.unpack_from('<I', raw, 12)[0]
        doc = json.loads(raw[20:20 + n])
        doc['skins'] = self.skins
        doc['scenes'] = [{'nodes': [len(self.nodes) - 1]}]
        text = json.dumps(doc, separators=(',', ':')).encode()
        text += b' ' * (-len(text) % 4)
        with open(path, 'wb') as out:
            out.write(struct.pack('<4sII', b'glTF', 2, len(raw) - n + len(text)))
            out.write(struct.pack('<I4s', len(text), b'JSON') + text + raw[20 + n:])


# --- Pieces ----------------------------------------------------------------------------------
def limb(f, path, radii, strands, ripe, seed, twist=.7):
    """A core, wrapped in long muscle bundles once the skin is gone."""
    f.tube(path, np.asarray(radii) * (1 - .14 * ripe), .03, MUSCLE)
    if ripe < .15:
        return
    pts, rad = spline(path, radii, .035)
    t = np.gradient(pts, axis=0)
    t /= np.linalg.norm(t, axis=1, keepdims=True)
    side = np.cross(t, [0, 0, 1.])
    side /= np.linalg.norm(side, axis=1, keepdims=True)
    up = np.cross(t, side)
    u = np.linspace(0, 1, len(pts))
    r = np.random.default_rng(seed)
    for i in range(strands):
        a = tau * i / strands + r.uniform(-.2, .2) + twist * (u - .5) + .25 * sin(u * 7 + i)
        belly = .5 + .5 * sin(pi * np.clip(u * 1.08 + r.uniform(-.12, .08), 0, 1))
        q = pts + (cos(a)[:, None] * side + sin(a)[:, None] * up) * (rad * .74)[:, None]
        f.tube(q[::2], (rad * 2.1 / strands * (.6 + .75 * belly) * (.5 + .5 * ripe))[::2], .035 - .024 * ripe, SINEW if i % 3 == 0 else MUSCLE, .1, i)


def spur(f, base, path, r, horns):
    """Bone that comes out of the flesh: rooted deep, with a swollen collar round it."""
    path = np.asarray(path, float)
    d = path[0] - np.asarray(base)
    f.tube([base, path[0], path[0] + d * .3], [r * 1.84, r * 1.6, r * .9], .03, MUSCLE, .12, r * 99)
    d /= np.linalg.norm(d)
    u = np.cross(d, (.3, .2, .93))
    u /= np.linalg.norm(u)
    v = np.cross(d, u)
    f.tube([path[0] - d * r * .1 + (cos(t) * u + sin(t) * v) * r * 1.15 for t in np.linspace(0, tau, 13)], r * .42, .01, GUM, .1, r * 50)
    horns.talon([path[0] - d * r, *path], r * 1.12, r * 77, 11, .018)


def rib_at(phi, y0, side, k, out):
    """Round the chest from the spine (0) to the breastbone (pi)."""
    shape = sin(np.clip((y0 - 1.42) / .52, .04, 1) * pi * .78 + .28)
    return np.stack([side * (.01 + (.07 + .085 * shape) * out * sin(phi) ** .85), y0 + .045 * cos(phi) - .025 * sin(phi) + .025 * k * (phi / pi) ** 4,
                     .005 + (.062 + .05 * shape) * out * cos(phi)], -1)


def change(p, m):
    """How far the change has got at each point. It starts on the right, at the head and arm."""
    if m == 0:
        return np.full(p.shape[:-1], -1., np.float32)
    x, y = p[..., 0], p[..., 1]
    wob = min(1., m * 4)
    # Half a face is still a person's at stage 3. After that it goes quickly.
    return np.interp(m, [0, .25, .375, .5, 1], [-.3, .075, .15, .45, 1.2]) + wob * (.3 * noise(p, 4.2, 6) + .12 * noise(p, 13, 7)) + wob * (.09 * np.tanh(x * 9) + .12 * step(1.7, 2.1, y) - .16 * step(.9, .2, y))


# --- The body --------------------------------------------------------------------------------
def body(f, stage, teeth):
    m = stage / 8
    ripe = float(step(.3, .95, m))
    grown = float(step(.35, 1., m))
    j = joints(m)
    k = .05 - .026 * ripe
    f.bulb((0, 1.245, .004), mix((.125, .115, .088), (.12, .1, .085), m), k, MUSCLE, .03, 1)
    waist = mix(.106, .068, ripe)
    f.tube([(0, 1.24, .003), (0, 1.38, .0), (0, 1.52, .0), (0, 1.7, .005), (0, 1.86, .005), (0, 1.95, .0)], [.1, waist, mix(.104, .09, ripe), .1, .085, .055], k, MUSCLE)
    for s in (-1, 1):
        f.bulb((s * .048, 1.3, 0), (.058, .1, .07), .05, MUSCLE)
        f.bulb((s * .055, 1.71, .003), mix((.088, .18, .082), (.1, .19, .095), ripe), .05, MUSCLE)
    f.tube([(0, 1.92, .01), (0, 2.02, .004), (0, 2.12, -.006)], mix((.06, .05, .05), (.068, .056, .07), grown), .035, MUSCLE)
    # Feet: shoes, until they split.
    bare = stage >= 5
    for s in (-1, 1):
        side = np.array((s, 1, 1))
        f.tube([(s * .03, 1.955, .012), (s * .11, 1.955, .01), j['arm'] * side + (0, .012, 0)], [.045, .042, .045], .04, MUSCLE)
        f.bulb(j['arm'] * side + (0, -.015, 0), mix((.052, .068, .055), (.064, .075, .066), ripe), .04, MUSCLE)
        # The change takes the right arm before the left.
        arm = float(np.clip(ripe + (.18 if s > 0 else -.12) * step(.2, .4, m), 0, 1))
        limb(f, [j['arm'] * side, mix(j['arm'], j['elbow'], .5) * side + (s * .006, 0, -.004), j['elbow'] * side], mix((.048, .043, .034), (.058, .054, .036), arm), 6, arm, 11)
        limb(f, [j['elbow'] * side, mix(j['elbow'], j['wrist'], .35) * side + (s * .003, 0, .006), j['wrist'] * side], mix((.035, .036, .024), (.038, .045, .025), arm), 6, arm, 12)
        limb(f, [j['leg'] * side, mix(j['leg'], j['knee'], .4) * side + (0, 0, -.008), j['knee'] * side], mix((.078, .068, .049), (.083, .07, .045), ripe), 8, ripe, 13)
        limb(f, [j['knee'] * side, mix(j['knee'], j['heel'], .35) * side + (0, 0, .016), j['heel'] * side], mix((.049, .05, .034), (.048, .052, .031), ripe), 7, ripe, 14)
        f.bulb(j['knee'] * side + (0, .005, -.034), (.03, .04, .02), .022, BONE if stage >= 7 else SINEW if stage >= 5 else MUSCLE, .1)
        hand(f, j, s, stage, arm, teeth)
        heel = j['heel'] * side
        if not bare:
            f.tube([heel + (0, .02, 0), heel - (0, .035, 0)], [.038, .042], .02, MUSCLE)
            f.tube([heel + (0, -.056, .022), heel + (s * .003, -.058, -.05), heel + (s * .008, -.064, -.135)], [.038, .038, .032], .02, MUSCLE)
            f.carve_box(heel + (0, -.13, -.05), (.12, .032, .3), .01)
        else:
            f.bulb(heel + (0, -.04, -.045), (.045, .042, .095), .025, MUSCLE, .08, 8)
            for i in range(3):
                x = (i - 1) * .038
                knuckle, tip = heel + (s * x * .8, -.045, -.13), heel + (s * x * 1.2, -.075, -.2)
                f.tube([heel + (0, -.02, -.03), knuckle, tip], [.024, .025, .019], .014, SINEW if i == 1 else MUSCLE, .1, i)
                teeth.talon([knuckle * .4 + tip * .6 + (0, .012, 0), tip + (0, .005, 0), tip + (0, -.022, -.05), tip + (0, -.034, -.078 - .02 * ripe)], .0145, i, 9, .02)

    if ripe > .1:
        for s in (-1, 1):
            for i in range(4):
                y = 1.27 + i * .06
                f.tube([(s * .095, y + .05, -.025), (s * .066, y + .01, -.066), (s * .02, y - .012, -.08)], np.array((.02, .026, .015)) * ripe, k, MUSCLE, .1, i)
            for i in range(5):
                x = .03 + i * .019
                f.tube([(s * x, 1.28, .075 - i * .012), (s * (x + .03), 1.5, .088 - i * .008), (s * (x + .055), 1.7, .088 - i * .008), (s * (.11 + i * .02), 1.9, .05)],
                       np.array((.018, .024, .027, .018)) * ripe, k, MUSCLE, .12, i + 9)
            for i in range(int(4 - 2 * ripe)):
                y = 1.72 + i * .038 + .05 * ripe
                f.tube([(s * .02, y, -.092), (s * .1, y + .03, -.092), (s * .175, y + .07, -.045), (s * .225, 1.9 + i * .01, -.02)], np.array((.013, .021, .024, .02)) * ripe, k * .8, SINEW if i % 2 else MUSCLE, .1, i + 20)
    # Tendons stand out in the neck from early on.
    if m > .12:
        for s in (-1, 1):
            for i in range(4):
                f.tube([(s * (.03 + i * .006), 2.13 - .01 * i, -.05 + i * .02), (s * (.032 + i * .006), 2.03, -.04 + i * .018), (s * (.03 + i * .02), 1.96, -.05 + i * .018)],
                       np.array((.009, .009, .012)) * (.55 + .6 * grown), .014, SINEW, .08, i + 30)
        # One lump, low on the right of the neck, comes first.
        f.bulb((.055, 2.035, -.03), np.array((.024, .03, .024)) * (.6 + min(m, .6)), .015, DOME)
    if stage >= 4:
        for s in (-1, 1):
            f.tube([(s * .02, 1.925, -.09), (s * .1, 1.955, -.075), (s * .205, 1.95, -.03)], [.011, .013, .016], .016, BONE if stage >= 6 else SINEW)
            for i in range(8):
                y0 = 1.475 + i * .05
                short = pi * (.98 if i > 1 else .74)
                q = rib_at(np.linspace(.06, short, 13), y0, s, i * .16, [.98, 1.03, 1.08, 1.13, 1.17][stage - 4]) * ((1 + .03 * ripe), 1, 1)
                f.tube(q, .0115 * np.interp(np.linspace(0, 1, 13), [0, .5, 1], [1.15, 1, .75 if i > 1 else .15]) * (.85 + .25 * ripe), .02 - .009 * ripe, BONE if stage >= 6 else (.5, .4, 0.))
        f.tube([(0, 1.6, -.1 - .025 * ripe), (0, 1.73, -.112 - .022 * ripe), (0, 1.9, -.095)], [.009, .017, .02], .016, BONE if stage >= 6 else (.5, .4, 0.), .1)
    # The backbone lifts, vertebra by vertebra.
    if m > .3:
        for i in range(17):
            y = 1.24 + i * .05
            z = np.interp(y, [1.2, 1.4, 1.6, 1.8, 1.95, 2.1], [.082, .078, .098, .1, .07, .07]) + .012 * ripe
            f.bulb((0, y, z), np.array((.024, .023, .024)) * (.6 + .4 * ripe), .018, BONE if stage >= 6 else SINEW)
            out = .1 * ripe * (.55 + .45 * sin(i * .55))
            if out > .02:
                f.tube([(0, y, z), (0, y + .01, z + .02), (0, y + .015 + out * .5, z + .022 + out)], [.016, .014, .002], .012, BONE)
    # Talons shoulder their way out, the right side first.
    for s in (-1, 1):
        for i in range([0, 0, 0, 1, 2, 2, 3, 4, 4][stage] - (stage in (3, 4) and s < 0)):
            a = [.1, .5, -.25, .8][i]
            reach = .3 * [1, .82, .72, .55][i] * float(step(.2, 1., m)) + .03
            b = np.array((s * (.245 + .02 * (i % 2)), 1.945, .005 + .06 * a))
            d = np.array((s * (.42 + .16 * i % .4), 1., .5 * a + .12))
            d /= np.linalg.norm(d)
            root = b + d * .06
            spur(f, b, [root, root + d * reach * .5 + (s * .03, 0, .01), root + d * reach + (s * .0, .02, -.04)], (.011 + .012 * ripe) - .0015 * i, teeth)
        elbow = j['elbow'] * (s, 1, 1)
        if stage >= 5 or stage == 4 and s > 0:
            spur(f, elbow, [elbow + (s * .008, .012, .04), elbow + (s * .018, .04, .068 + .02 * ripe), elbow + (s * .02, .1, .08 + .05 * ripe)], .009 + .007 * ripe, teeth)
        for i in range(max(0, stage - 5)):
            c = mix(j['elbow'], j['wrist'], .22 + .2 * i) * (s, 1, 1)
            spur(f, c, [c + (s * .02, 0, .038), c + (s * .032, .04, .075 - .008 * i), c + (s * .032, .1, .092 - .012 * i)], .0105, teeth)
        for i in range(max(0, stage - 6)):
            c = mix(j['leg'], j['knee'], .3 + .25 * i) * (s, 1, 1)
            spur(f, c, [c + (s * .052, 0, .008), c + (s * .075, .04, .02), c + (s * .08, .1, .028)], .0125, teeth)


def hand(f, j, s, stage, arm, teeth):
    """Long hands from the start. The fingers lengthen, then end in claws."""
    w = j['wrist'] * (s, 1, 1)
    m = stage / 8
    long = 1 + .75 * float(step(.1, .9, m)) + (.12 if s > 0 and m > .2 else 0)
    f.tube([w, w + (s * .002, -.045, -.012), w + (s * .002, -.09 * (.8 + .2 * long), -.014)], [.022, .026, .024], .02, MUSCLE)
    clawed = stage >= 5 or stage >= 3 and s > 0
    for i in range(4):
        z = (i - 1.5) * .0195 * (1 + .3 * arm)
        size = [.9, 1.02, 1., .8][i] * long
        base = w + (s * .002, -.075, -.014 + z)
        knuckle = base + np.array((s * .008, -.038 * size, z * .2))
        middle = knuckle + np.array((-s * .004, -.034 * size, z * .15 - .002))
        tip = middle + np.array((-s * (.012 + .012 * arm), -.03 * size, .001))
        thick = np.array((.0125, .0112, .0102, .0088)) * (1 + .25 * arm)
        f.tube([base, knuckle, middle, tip], thick, .008, MUSCLE if i % 2 else SINEW, .05, i)
        if arm > .2:
            f.bulb(knuckle, .0145 * (1 + .2 * arm), .008, SINEW)
        if clawed:
            d = tip - middle
            teeth.talon([middle + d * .6, tip, tip + d * .8 + (-s * .012, 0, .008), tip + d * (1.2 + .7 * arm) + (-s * .04, .01, .02)], .0092 * (1 + .2 * arm), i, 9, .015)
    root, knuckle, tip = w + (0, -.03, -.03), w + (-s * .012, -.068 * long, -.058), w + (-s * .02, -.1 * long, -.064)
    f.tube([root, knuckle, tip], [.014, .0125, .0095], .012, MUSCLE)
    if clawed:
        d = tip - knuckle
        teeth.talon([knuckle + d * .6, tip, tip + d + (-s * .01, 0, .01), tip + d * 1.7 + (-s * .02, 0, .03)], .009, 7, 9, .015)


# --- The head --------------------------------------------------------------------------------
def maw_shape(stage):
    """Half width, half height and centre of the mouth, once it is more than a mouth."""
    return {4: (.05, .072, 2.155), 5: (.066, .112, 2.165), 6: (.083, .15, 2.18), 7: (.098, .182, 2.195), 8: (.112, .21, 2.205)}.get(stage)


def head(f, stage, teeth, eyes, radius, slime):
    m = stage / 8
    grown = float(step(.4, 1., m))
    # Skull, cheeks, jaw.
    f.bulb((0, 2.285, .012), (.076, .088, .098), .03, MUSCLE)
    f.bulb((0, 2.215, -.03), (.064, .085, .068), .03, MUSCLE)
    drop = [0, .0, .006, .03][stage] if stage < 4 else .03
    f.tube([(-.054, 2.2, -.005), (-.041, 2.15 - drop * .6, -.045), (0, 2.13 - drop, -.077), (.041, 2.15 - drop * .6, -.045), (.054, 2.2, -.005)], [.018, .02, .023, .02, .018], .025, MUSCLE)
    for s in (-1, 1):
        f.bulb((s * .042, 2.208, -.062), (.02, .016, .02), .02, MUSCLE)
        if stage < 6:
            c = np.array((s * .077, 2.222, .006))
            f.bulb(c, (.008, .024, .015), .008, MUSCLE)
            f.tube([c + (s * .007, .026 * sin(a), .004 + .015 * cos(a)) for a in np.linspace(-1.7, 2.4, 9)], .0042, .003, MUSCLE)
    if stage < 4:
        f.tube([(-.05, 2.252, -.07), (-.026, 2.258, -.09), (0, 2.252, -.094), (.026, 2.258, -.09), (.05, 2.252, -.07)], [.007, .0095, .008, .0095, .007], .012, MUSCLE)
        f.tube([(0, 2.25, -.091), (0, 2.222, -.104), (0, 2.2, -.114)], [.0065, .0075, .0105], .01, MUSCLE)
        for s in (-1, 1):
            f.bulb((s * .0105, 2.198, -.104), (.0075, .007, .0085), .006, MUSCLE)
            f.carve_ball((s * .0062, 2.19, -.111), (.0036, .005, .005), .003, RAW)
    if stage:
        # Veins and swellings creep up one side of the face.
        r = np.random.default_rng(4)
        for i in range(3 + stage):
            a = r.uniform(.3, 1.3)
            q = np.array([(.036 + .004 * (i % 3), 2.1, -.03), (.054, 2.165 + .008 * i, -.03 - .008 * i), (.066 - .006 * i, 2.23 + .014 * i, -.055), (.05 - .01 * i, 2.29 + .008 * i, -.05)])
            f.tube(q, np.array((.0045, .004, .003, .001)) * (.7 + m), .004, RAW, .1, i + a)
    if grown > 0:
        f.bulb((0, 2.21, -.055), mix((.066, .1, .07), (.128, .235, .15), grown), .045, MUSCLE, .06 * grown, 3)
        for s in (-1, 1):
            for i in range(4):
                f.tube([(s * .02 * i, 2.40 - .02 * i, .02), (s * (.06 + .012 * i), 2.3 - .03 * i, .04 - .02 * i), (s * (.055 + .008 * i), 2.1, .02 - .02 * i)], np.array((.012, .02, .016)) * grown, .02, SINEW if i % 2 else MUSCLE, .1, i)

    shape = maw_shape(stage)
    front = -.055 - mix(.07, .15, grown)
    eye_spots(f, stage, eyes, radius)
    if shape is None:
        lips(f, stage, teeth, drop)
        return
    # The mouth: gathered lips round a funnel, which opens wider with age.
    ax, ay, cy = shape
    size = ay / .21

    def maw(a, rho, z):
        wobble = 1 + .035 * sin(3 * a + 1) + .025 * sin(5 * a)
        return np.array([ax * rho * cos(a) * wobble, cy + ay * rho * sin(a) * wobble, z + .02 * size * sin(a * 2 + 1.) + .035 * size * sin(a) ** 2 * (sin(a) > 0)])
    lip = front - .012
    ring = np.linspace(0, tau, 41)
    f.tube([maw(a, 1.28, lip + .045) for a in ring], .012 + .024 * size, .03, MUSCLE, .12, 1)
    f.tube([maw(a, 1.06, lip) for a in ring], .009 + .016 * size, .018, GUM, .16, 2)
    for i in range(24):
        a = tau * i / 24
        f.tube([maw(a, 1.08, lip + .005), maw(a, 1.4, lip + .045), maw(a + .05 * sin(i), 1.62, lip + .13)], np.array((.007, .013, .008)) * (.5 + .5 * size), .01, SINEW if i % 3 == 0 else MUSCLE, .1, i)

    def funnel(X, Y, Z):
        rho = np.sqrt((X / ax) ** 2 + ((Y - cy) / ay) ** 2)
        wide = np.interp(Z - lip, [-.12, 0, .08, .17, .24], [1.25, .9, .6, .36, .2]).astype(np.float32)
        return np.maximum((rho - wide - .035 * sin(Z * 190)) * ax * .85, Z - .035)
    f.carve((-ax * 1.4, cy - ay * 1.4, -.45), (ax * 1.4, cy + ay * 1.4, .05), funnel, .014, (0., .12, .75))
    rows = [[(15, 1., .036)], [(19, 1.01, .044), (11, .8, .034)], [(23, 1.02, .055), (15, .8, .043)], [(25, 1.02, .064), (17, .82, .05), (9, .62, .038)], [(27, 1.03, .072), (19, .82, .056), (13, .62, .042)]][stage - 4]
    for row, (n, rho, length) in enumerate(rows):
        z = lip + .006 + .05 * row
        for i in range(n):
            a = tau * (i + .5 * row + .24 * sin(i * 17.3)) / n
            grow = length * (1 + .28 * sin(i * 1.73) + .15 * sin(i * 4.1))
            root, tip = maw(a, rho, z), maw(a + .07 * sin(i * 2.2), rho * .5, z)
            inward = tip - root
            inward /= np.linalg.norm(inward)
            w = (.0095 + .0028 * sin(i * 4.2)) * (.62 + .38 * size)
            f.bulb(root + (0, 0, .004), (w * 1.75, w * 1.75, w * 1.7), .008, GUM, .1, i)
            out = np.array((0, 0, -1.))
            teeth.tube([root - inward * .014 + (0, 0, .009), root + out * .01 + inward * .005, root + inward * grow * .55 + out * grow * .42, root + inward * grow + out * grow * .3],
                       [w * .9, w, w * .66, .0008], 7, .02, along=True)
    for i in range([2, 4, 6, 9, 12][stage - 4]):
        n = [2, 4, 6, 9, 12][stage - 4]
        a = pi + pi * (i + .5) / n
        p, q = maw(a, .93, lip - .012), maw(a + 2.2 + .3 * sin(i), .93, lip - .01)
        if i % 3:
            slime.tube([p, p + (0, -.04, -.004), p + (0, -.09 - .05 * (i % 2), 0)], [.0042, .0018, .0032], 5, .02)
        else:
            slime.tube([p, (p + q) / 2 + (0, -.03, -.01), q], [.0045, .0012, .0036], 5, .02)
    # Ridges of bone sweep back over the skull and share one root.
    count = [0, 0, 3, 5, 5][stage - 4]
    for i in range(count):
        s = i - (count - 1) / 2
        length = .22 * grown * (1 - .13 * abs(s))
        top = 2.21 + mix(.1, .235, grown)
        f.tube([(s * .036, top - .05 - .02 * abs(s), -.13), (s * .046, top + .01 - .018 * s * s, -.04), (s * .056, top + .012 - .02 * s * s, .06), (s * .075, top + .02 - .015 * s * s + length * .2, .09 + length)],
               [.017, .025, .022, .002], .018, BONE, .08, i)


def lips(f, stage, teeth, drop):
    """A person's mouth. At stage 1 the smile is a little too wide. By 3 it no longer closes."""
    wide = [.0225, .029, .04, .046][stage]
    curl = [.0005, .005, .013, .012][stage]
    y, gap = 2.166 - drop * .35, [0, 0, .003, .024][stage]
    face = lambda x: -.098 + 9. * x * x
    xs = np.linspace(-wide, wide, 9)
    bow = 1 - (xs / wide) ** 2
    for up in (1, -1):
        path = [(x, y + curl * (x / wide) ** 2 + up * (gap * b + .0032 * b), face(x) - .0035 * b + (0 if up > 0 else .003)) for x, b in zip(xs, bow)]
        f.tube(path, .0022 + .0032 * bow, .003, GUM if stage else (0., .5, .5))
    for x0, x1 in zip(xs[:-1], xs[1:]):
        c = (x0 + x1) / 2
        b = 1 - (c / wide) ** 2
        f.carve_ball((c, y + curl * (c / wide) ** 2, face(c) - .004), (wide / 6, .0014 + gap * b * 1.05, .006 + gap * 1.5), .002, RAW)
    if stage >= 2:
        n = 8 if stage == 2 else 10
        for up in (1, -1):
            for i in range(n):
                x = (i - (n - 1) / 2) / (n / 2) * wide * .82
                b = 1 - (x / wide) ** 2
                root = np.array((x, y + curl * (x / wide) ** 2 + up * (gap * b + .002), face(x) + .004))
                long = .0075 + (.007 * (i % 3 == 1) if stage == 3 else 0)
                teeth.tube([root + (0, up * .004, .002), root, root - (0, up * long, 0)], [.0036, .0038, .0026 if stage == 2 else .0012], 7, .004)


def eye_spots(f, stage, eyes, radius):
    """Two eyes, where eyes should be. They swell and drift apart, and later others open."""
    m = stage / 8
    q = float(step(.2, 1., m))
    spots = []
    for s in (-1, 1):
        bulge = 1.28 if s > 0 and stage in (2, 3) else 1.
        x, y = s * mix(.0315, .142, q ** .8), mix(2.236, 2.3, q) + .008 * s * q
        spots.append((x, y, mix(.0125, .033, q) * bulge, s))
        if stage >= 5:
            spots.append((s * (.075 + .055 * q), 2.36 + .04 * q, .011 + .012 * q, s))
        if stage >= 6:
            spots.append((s * (.1 + .05 * q), 2.17 + .01 * s, .011 + .009 * q, s))
        if stage >= 7 and s > 0:
            spots.append((.075, 2.43, .015, s))
    for n, (x, y, r, s) in enumerate(spots):
        line = np.array((x, y, 0)) + np.array((0, 0, 1.)) * np.linspace(-.4, .06, 200)[:, None]
        hit = np.flatnonzero(f.sample(f.d, line) < 0) if y < f.lo[1] + (f.n[1] - 2) * f.res else []
        if not len(hit):
            continue
        aim = np.array((s * .4 * q, .02, -1.))
        aim /= np.linalg.norm(aim)
        c = line[hit[0]] - aim * r * mix(.95, .1, q)
        u = np.cross(aim, (0, 1, 0))
        u /= np.linalg.norm(u)
        v = np.cross(u, aim)
        if stage < 4:
            f.carve_ball(c + aim * r * .9 + (s * .001, 0, 0), (r * 1.75, r * 1.15, r * .85), .008, None)
            f.bulb(c, r * 1.06, .004, MUSCLE)
            f.carve(c - r * 2, c + r * 2, lambda X, Y, Z: np.maximum((np.sqrt(((X - c[0]) / (r * 1.0)) ** 2 + ((Y - c[1]) / (r * (.46 + .5 * m + (.2 if r > .014 else 0)))) ** 2) - 1) * r * .5, Z - c[2]), .0015, RAW)
            for up in (1, -1):
                f.tube([c + u * r * 1.08 * cos(a) + v * up * r * (.62 + .45 * m) * sin(a) + aim * r * (.25 + .8 * sin(a)) for a in np.linspace(.0, pi, 9)], r * .17, .002, MUSCLE)
        else:
            f.bulb(c - aim * r * .5, r * 1.6, .03, MUSCLE, .1, n)
            for k, w, out in ((1.0, .3, .62), (1.38, .32, .2)):
                f.tube([c + aim * r * out + u * r * k * 1.1 * cos(a) + v * r * k * .8 * sin(a) * (1 - .2 * cos(a) ** 2) for a in np.linspace(0, tau, 17)], r * w, .007, GUM if k == 1 else MUSCLE, .1, n)
            f.carve_ball(c, r * 1.05, .005, RAW)
            f.carve_ball(c + aim * r * .9, (r * .75, r * .62, r * .75), .005, RAW)
        eyes.ball(c, r, 20)
        radius += [r] * (20 * 11)


# --- Late damage, blisters -------------------------------------------------------------------
def gash(f, stage):
    if stage < 7:
        return
    w = .7 if stage == 7 else 1.
    f.carve((-.08, 1.27, -.16), (.08, 1.56, -.02), lambda X, Y, Z: np.maximum((np.sqrt((X / (.046 * w + .007 * sin(Y * 60))) ** 2 + ((Y - 1.41) / (.115 * w)) ** 2) - 1) * .04, Z + .035), .014, RAW)
    f.tube([(.027 * sin(i * 1.9) * (1 - .2 * cos(i)), 1.41 + (i - 6.5) * .0145 * w, -.05 - .018 * cos(i * 2.7)) for i in range(14)], .0165, .006, DOME, .1, 4)
    for s in (-1, 1):
        f.tube([(s * .008, 1.41 - .125 * w, -.078), (s * .044 * w, 1.35, -.08), (s * .052 * w, 1.42, -.08), (s * .036 * w, 1.49, -.084), (s * .008, 1.41 + .125 * w, -.088)], [.008, .013, .015, .012, .007], .014, GUM, .2, 6)
    f.tube([(.02, 1.33, -.07), (.03, 1.27, -.1), (.024, 1.19, -.105), (.034, 1.11, -.1)], [.013, .015, .012, .003], .01, (0., .7, .2), .15, 7)


def blisters(f, stage):
    r = np.random.default_rng(stage + 3)
    centres = []
    for _ in range(600):
        if len(centres) >= [0, 0, 3, 6, 10, 16, 24, 32, 38][stage]:
            break
        y, t, q = r.uniform(1.2, 2.3), r.uniform(0, tau), r.uniform(.009, .024)
        d = np.array((cos(t), 0, sin(t)))
        if d[2] < -.2 and (y > 1.9 or 1.25 < y < 1.58 and abs(d[0]) < .8):
            continue
        ray = np.array((0, y, .0)) + d * np.linspace(.42, .03, 120)[:, None]
        if np.any(ray[-1] < f.lo + .03) or np.any(ray[-1] > f.lo + (f.n - 4) * f.res):
            continue
        ray = ray[np.all((ray > f.lo) & (ray < f.lo + (f.n - 1) * f.res), 1)]
        hit = np.flatnonzero(f.sample(f.d, ray) < 0)
        if not len(hit):
            continue
        c = ray[hit[0]]
        if f.sample(f.m, c[None])[0, 0] > .2 or any(np.linalg.norm(c - o) < q + .04 for o in centres) or change(c[None], stage / 8)[0] < .3:
            continue
        centres.append(c)
        u, v = np.array((-d[2], 0, d[0])), np.array((0, 1., 0))
        f.tube([c + (u * cos(a) + v * sin(a)) * q * 1.3 for a in np.linspace(0, tau, 13)], q * .34, .01, MUSCLE, .1, y)
        f.bulb(c, q, .005, DOME)
    if centres:
        near = np.nonzero(np.abs(f.d) < .04)
        P = np.stack([f.axes[a][near[a]] for a in range(3)], -1)
        f.d[near] -= .005 * folds(P, centres, .028, .04, 2) * (1 - f.m[near][:, 0])


# --- Clothes, hair and what each point is made of --------------------------------------------
def dress(f, stage):
    """Adds the coveralls and hair as a thin layer, torn where the change is through.
    Returns the kind of surface at every grid point."""
    m = stage / 8
    j = joints(m)
    near = np.nonzero(np.abs(f.d) < .05)
    P = np.stack([f.axes[a][near[a]] for a in range(3)], -1)
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    c = change(P, m)
    on_arm = (x > arm_line(m, y) - mix(.075, .1, m)) & (y < j['arm'][1])
    kind = np.where(c > .3, 0., 1.).astype(np.float32)
    kind = np.where((c > .18) & (c <= .3), 1 - (c - .18) / .12, kind)

    cuff = j['wrist'][1] + .03 + .012 * sin(P[:, 0] * 90 + P[:, 2] * 70)
    hem = .105
    top = 2.04 + .22 * np.minimum(P[:, 2] + .02, 0)      # a stand collar, on the upright of the neck
    covered = np.where(on_arm, step(cuff - .005, cuff + .005, y), step(hem - .004, hem + .004, y) * step(top + .004, top - .004, y))
    torn = step(.46, .4, c + .1 * noise(P, 19, 9) - .1 * step(1.5, .7, y))
    cloth = covered * torn
    # Loose cloth: sags, gathers at the joints, hangs in folds from the seat and knees.
    bend = np.exp(-((y - j['elbow'][1]) / .09) ** 2) * on_arm + (np.exp(-((y - j['knee'][1]) / .1) ** 2) + .7 * np.exp(-((y - 1.2) / .08) ** 2) + 1.1 * np.exp(-((y - .16) / .06) ** 2)) * ~on_arm
    Q = P * (1, 1.9, 1)
    rumple = 1 - np.abs(noise(Q, 9, 12)) * 2
    thick = .013 + .008 * rumple * (.35 + bend) + .003 * noise(P, 30, 13) + .006 * step(.55, .3, y) * ~on_arm + .008 * np.exp(-((y - 1.33) / .1) ** 2) * ~on_arm
    # Placket, belt seam, chest pocket, cuffs, collar.
    front = (P[:, 2] < 0) & ~on_arm
    thick += .004 * step(.014, .01, x) * front * (y > 1.2)
    thick += .005 * step(.016, .011, np.abs(y - 1.375)) * ~on_arm
    pocket = np.maximum(np.abs(P[:, 0] + .062) - .032, np.abs(y - 1.76) - .036)
    thick += .004 * step(.004, 0, pocket) * front * (.6 + .8 * step(.01, .005, np.abs(y - 1.785)))
    thick += .004 * step(.03, .022, np.abs(y - cuff - .012)) * on_arm + .004 * step(.028, .02, y - hem) * ~on_arm
    collar = np.exp(-((y - top + .012) / .012) ** 2) * ~on_arm
    thick += .011 * collar * (x < .12)
    d = f.d[near]
    f.d[near] = np.where(cloth > 0, d - thick * cloth, d)
    kind = np.where(cloth > .5, 2., kind)
    # Shoes and hair.
    if stage < 5:
        shoe = ~on_arm & (y < hem + .012)
        kind = np.where(shoe & (kind < 2), 3., kind)
        f.d[near] -= .004 * (shoe & (y < .02))
    crown = (y - 2.262) + 1.05 * (z + .03) - .28 * np.maximum(0, x - .055)
    hairline = step(-.004, .006, np.where(y > 2.262, crown, np.minimum(z - .035 - .02 * step(2.24, 2.2, y), y - 2.165))) * (y > 2.15)
    bald = step(.16, .02, c + .16 * noise(P, 16, 3)) if stage else 1.
    hair = hairline * bald * (stage < 5)
    strands = np.abs(noise(P * (1, .35, .35) + .02 * noise(P, 12, 4)[:, None], 95, 5))
    f.d[near] -= hair * (.0085 + .0035 * strands * (1 if f.res < .006 else 0))
    kind = np.where(hair > .4, 3., kind)
    if stage < 4 and f.res < .006:      # eyebrows
        brow = step(.0045, .003, np.abs(y - 2.257 - .06 * (.03 - np.abs(x - .032)))) * step(.02, .016, np.abs(x - .032)) * (z < -.06)
        f.d[near] -= .0022 * brow
        kind = np.where((brow > .5) & (kind > 0), 3., kind)
    if stage < 2 and f.res < .006:      # the colour of the lips, and the line between them
        half = [.024, .03][stage]
        u, v = P[:, 0] / half, P[:, 1] - 2.1655 - [.0005, .005][stage] * (P[:, 0] / half) ** 2
        lip = step(1.05, .8, np.sqrt(u ** 2 + (v / .0085) ** 2)) * (z < -.07)
        f.m[near] = np.maximum(f.m[near], lip[:, None] * np.array((0, 0, .5)) + (lip * step(.0034, .0012, np.abs(v)))[:, None] * np.array((0, 0, .5)))
    out = np.ones(f.d.shape, np.float32)
    out[near] = kind
    # Bone and gum show through whatever is on top of them.
    bare = (f.m[near][:, 0] > .3) & (cloth < .5)
    out[near] = np.where(bare, 0., out[near])
    ripe = float(step(.3, .95, m))
    skin = (np.array(SKIN, np.float32) - f.m[near] * (0, 1, 0)) * (np.clip(.7 - .58 * ripe + .5 * noise(P, 7, 8), 0, 1) * (1 - np.clip(f.m[near][:, 0] + f.m[near][:, 2], 0, 1)) * (f.m[near][:, 1] < .95))[:, None]
    f.m[near] += skin * (1, 1, 1)
    rough = np.where(kind < .5, 1., 0.) * (cloth < .5)
    f.d[near] += rough * (.0022 * noise(P, 34, 3) + .003 * noise(P, 13, 5)) * (.4 + .6 * ripe)
    return out


def skin_of(f, kind, lo, hi):
    one = np.ones_like(f.d)
    verts, quads = surface(f, f.d)
    verts, quads, normal, color, uv = finish(f, f.d, one, one * FAR, verts, quads)
    uv[:, 1] = f.sample(kind, verts)
    # Everything must be one joined body.
    link = np.arange(len(verts))
    while True:
        low = link[quads].min(1)
        new = link.copy()
        np.minimum.at(new, quads.reshape(-1), np.repeat(low, 4))
        new = new[new]
        if np.array_equal(new, link):
            break
        link = new
    roots, count = np.unique(link, return_counts=True)
    quads = quads[link[quads[:, 0]] == roots[count.argmax()]]
    mid = verts[quads][:, :, 1].mean(1)
    quads = quads[(mid > lo) & (mid < hi)]
    used, inv = np.unique(quads, return_inverse=True)
    return (verts[used], inv.reshape(-1, 4), normal[used], color[used], uv[used]), sorted(count)[::-1][:4]


def build(stage):
    m = stage / 8
    teeth, eyes, slime, radius, parts = Soup(), Soup(), Soup(), [], []
    # The body, then the head again on a grid twice as fine.
    for lo, hi, res, top, bottom, keep in [((-.62, -.03, -.36), (.62, 2.16, .36), .0078, NECK, -1, .26), ((-.27, 1.96, -.36), (.27, 2.62, .42), .0043, 9, NECK - .006, .3)]:
        f = Field(lo, hi, res)
        fine = res < .006
        body(f, stage, Soup() if fine else teeth)
        head(f, stage, *((teeth, eyes, radius, slime) if fine else (Soup(), Soup(), [], Soup())))
        gash(f, stage)
        if stage > 1:
            blisters(f, stage)
        # Daylight between the legs, so they can part.
        f.carve((-.03, .0, -.3), (.03, 1.12, .3), lambda X, Y, Z: np.maximum(np.abs(X) - .012, Y - 1.09), .03)
        kind = dress(f, stage)
        mesh, pieces = skin_of(f, kind, bottom, top)
        parts.append(slim(*mesh, keep, .0022 if fine else .0035))
        print(stage, 'head' if fine else 'body', 'pieces', *pieces, 'triangles', len(parts[-1][1]), flush=True)
    glb = Rigged(m)
    n = len(parts[0][0])
    v, t, nrm, c, uv = [np.concatenate([a, b + n if i == 1 else b]) for i, (a, b) in enumerate(zip(*parts))]
    glb.limbs('hide', v, t, nrm, c, uv[:, 1])
    for kind, soup in (('enamel', teeth), ('eye', eyes), ('slime', slime)):
        if soup.n:
            v = np.concatenate(soup.v).astype(np.float32)
            glb.limbs(kind, v, np.concatenate(soup.f), None, np.concatenate(soup.c), np.array(radius) if kind == 'eye' else np.zeros(len(v)))
    path = os.path.join(OUT, f'{stage}.glb')
    glb.save(path)
    return stage, os.path.getsize(path) // 1024


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    stages = [int(s) for s in sys.argv[1:]] or list(range(9))
    with ProcessPoolExecutor(3) as pool:
        for stage, size in pool.map(build, stages):
            print('stage', stage, size, 'KB')

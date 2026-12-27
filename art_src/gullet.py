"""The Gullet, in three ages: python3 art_src/gullet.py (NumPy, meshoptimizer).

Each age is one fused volume, like the room's growths. The first is smooth and almost sealed in
its own skin. By the last the ribs, spurs and crest have come through, and the belly has split.
All three share a rig, so scripts/visual/figures.gd only has to choose which to show.
Meshes are <age>_<material>. It faces -Z.
"""
import json, os, struct, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from flesh import *

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../assets/takeover/gullet.glb')
sin, cos, pi, tau = np.sin, np.cos, np.pi, 2 * np.pi
SKIN = (0., .78, 0.)
SINEW = (.12, .55, 0.)

# --- Rig: name, parent, position. Bones carry no rest rotation. ------------------------------
BONES = [('pelvis', None, (0, 1.06, 0)), ('spine', 'pelvis', (0, 1.23, 0)), ('throat', 'spine', (0, 1.79, -.05))]
for s, side in ((-1, 'L'), (1, 'R')):
    BONES += [('arm' + side, 'spine', (s * .38, 1.71, .01)), ('elbow' + side, 'arm' + side, (s * .487, 1.25, .058)),
              ('wrist' + side, 'elbow' + side, (s * .44, .89, -.153)), ('leg' + side, 'pelvis', (s * .142, 1.074, 0)),
              ('knee' + side, 'leg' + side, (s * .196, .574, -.087)), ('heel' + side, 'knee' + side, (s * .235, .103, .02))]
NAMES = [b[0] for b in BONES]


def weights(p):
    x, y = np.abs(p[:, 0]), p[:, 1]
    w = np.zeros((len(p), len(BONES)), np.float32)
    arm_zone = (x > .32) & (y < 1.82) & (y > .46)
    leg_zone = ~arm_zone & (y < 1.21)
    body = ~arm_zone & ~leg_zone
    arm = np.where(y > 1.44, step(.318, .442, x) * step(1.84, 1.62, y), 1)
    elbow, wrist = step(1.35, 1.16, y), step(.95, .825, y)
    leg = step(1.2, .938, y) * step(.003, .109, x)
    knee, heel = step(.68, .48, y), step(.17, .07, y)
    head = step(1.73, 1.92, y) * step(.39, .28, x)
    torso = step(1.21, 1.45, y)
    w[:, 1] = arm_zone * (1 - arm) + body * (torso - np.minimum(head, torso))
    w[:, 2] = body * np.minimum(head, torso)
    w[:, 0] = leg_zone * (1 - leg) + body * (1 - torso)
    for s, side in ((-1, 'L'), (1, 'R')):
        here = (p[:, 0] < 0) == (s < 0)
        for name, v in (('arm', arm_zone * (arm - elbow)), ('elbow', arm_zone * (elbow - wrist)), ('wrist', arm_zone * wrist),
                        ('leg', leg_zone * (leg - knee)), ('knee', leg_zone * (knee - heel)), ('heel', leg_zone * heel)):
            w[:, NAMES.index(name + side)] = v * here
    w = np.clip(w, 0, 1)
    order = np.argsort(-w, 1)[:, :4]
    top = np.take_along_axis(w, order, 1)
    return order.astype(np.uint8), (top / top.sum(1, keepdims=True)).astype(np.float32)


class Rigged(Glb):
    """Adds skinning. UV and UV2.x hold the rest position, so the pattern stays put on the skin."""

    def limbs(self, name, verts, tri, normal, color, extra):
        j, w = weights(verts)
        self.add(name, 'gullet_' + name.split('_')[1], verts, tri, normal, color, verts[:, :2])
        attr = self.meshes[-1]['primitives'][0]['attributes']
        attr['TEXCOORD_1'] = self._put(np.column_stack([verts[:, 2], extra]).astype(np.float32), 'VEC2', 34962)
        attr['JOINTS_0'] = self._put(j, 'VEC4', 34962)
        attr['WEIGHTS_0'] = self._put(w, 'VEC4', 34962)

    def rig(self):
        first = len(self.nodes)
        for n in self.nodes:
            n['skin'] = 0
        at = {b[0]: np.array(b[2], float) for b in BONES}
        for name, parent, pos in BONES:
            kids = [first + i for i, b in enumerate(BONES) if b[1] == name]
            node = {'name': name, 'translation': (at[name] - (at[parent] if parent else 0)).tolist()}
            if kids:
                node['children'] = kids
            self.nodes.append(node)
        inverse = np.tile(np.eye(4, dtype=np.float32), (len(BONES), 1, 1))
        inverse[:, 3, :3] = [-at[n] for n in NAMES]
        bind = self._put(inverse.reshape(-1, 16), 'MAT4', None)
        self.views[-1].pop('target')
        self.nodes.append({'name': 'GulletRig', 'children': list(range(first + 1))})
        self.skins = [{'name': 'GulletRig', 'inverseBindMatrices': bind, 'joints': [first + i for i in range(len(BONES))]}]

    def save(self, path):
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


# --- Sculpting -------------------------------------------------------------------------------
def limb(f, path, radii, strands, age, seed, twist=.7):
    """A core wrapped in long muscle bundles. Young limbs keep them under the skin."""
    f.tube(path, np.asarray(radii) * .86, .03, MUSCLE)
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
        f.tube(q[::2], (rad * 2.1 / strands * (.6 + .75 * belly))[::2], [.045, .02, .011][age], SINEW if i % 3 == 0 else MUSCLE, .1, i)


def spur(f, base, path, r, age, horns, collar=1.6):
    """Bone that comes out of the flesh: rooted deep, with a swollen collar round it."""
    path = np.asarray(path, float)
    d = path[0] - np.asarray(base)
    f.tube([base, path[0], path[0] + d * .3], [r * collar * 1.15, r * collar, r * .9], .035, MUSCLE, .12, r * 99)
    d /= np.linalg.norm(d)
    u = np.cross(d, (.3, .2, .93))
    u /= np.linalg.norm(u)
    v = np.cross(d, u)
    f.tube([path[0] - d * r * .1 + (cos(t) * u + sin(t) * v) * r * 1.15 for t in np.linspace(0, tau, 13)], r * .42, .01, GUM, .1, r * 50)
    horns.talon([path[0] - d * r, *path], r * 1.12, r * 77, 11, .018)


def rib_at(phi, y0, side, k, grow):
    """Round the chest from the spine (0) to the breastbone (pi)."""
    shape = sin(np.clip((y0 - 1.2) / .62, 0.04, 1) * pi * .78 + .28)
    return np.stack([side * (.012 + (.115 + .19 * shape) * sin(phi) ** .85), y0 + .055 * cos(phi) - .03 * sin(phi) + .03 * k * (phi / pi) ** 4,
                     .02 + (.095 + .085 * shape) * cos(phi) * grow], -1)


def maw(a, rho, ax, ay, z):
    wobble = 1 + .035 * sin(3 * a + 1) + .025 * sin(5 * a)
    return np.array([ax * rho * cos(a) * wobble, 2.055 + ay * rho * sin(a) * wobble, z + .02 * sin(a * 2 + 1.) + .035 * sin(a) ** 2 * (sin(a) > 0)])


def build(age):
    f = Field((-.68, -.02, -.5), (.68, 2.62, .52), .0088)
    k = [.07, .04, .026][age]
    teeth, eyes, slime = Soup(), Soup(), Soup()
    radius = []
    # Torso.
    f.bulb((0, 1.07, .015), (.225, .17, .15), k, MUSCLE, .1, 1)
    f.tube([(0, 1.08, .01), (0, 1.27, .01), (0, 1.45, .02), (0, 1.7, .02), (0, 1.9, .01), (0, 2.02, -.03)], [.155, .128, .16, .165, .13, .12], k, MUSCLE)
    f.bulb((0, 1.57, .02), (.285, .27, .165), k, MUSCLE, .05, 2)
    f.bulb((0, 2.09, -.06), (.2, .265, .2), .05, MUSCLE, .08, 3)
    for s in (-1, 1):
        # Belly, flank, chest and neck: long sheets that run from bone to bone.
        for i in range(5):
            y = 1.1 + i * .066
            f.tube([(s * .17, y + .06, -.03), (s * .115, y + .01, -.112), (s * .035, y - .015, -.135)], [.036, .046, .026], k, MUSCLE, .1, i)
        for i in range(6):
            x = .05 + i * .03
            f.tube([(s * x * 1.2, 1.12, .12 - i * .02), (s * (x + .05), 1.4, .15 - i * .012), (s * (x + .1), 1.62, .15 - i * .01), (s * (.2 + i * .03), 1.77, .09)],
                   [.03, .04, .047, .03], k, MUSCLE, .12, i + 9)
        for i in range([5, 4, 2][age]):
            y_up = [0, .02, .09][age]
            f.tube([(s * .03, y_up + 1.5 + i * .05, -.155), (s * .16, y_up + 1.56 + i * .042, -.165), (s * .3, 1.655 + i * .022, -.085), (s * .39, 1.69 + i * .012, -.02)],
                   [.022, .036, .044, .035], k * .8, SINEW if i % 2 else MUSCLE, .1, i + 20)
        f.tube([(s * .06, 2.08, .06), (s * .14, 1.9, .07), (s * .28, 1.8, .05), (s * .4, 1.7, .01)], [.1, .1, .09, .085], .05, MUSCLE, .08, 5)
        for i in range(5):
            f.tube([(s * (.07 + i * .032), 2.0 - .01 * i, -.16 + i * .035), (s * (.085 + i * .03), 1.87, -.13 + i * .03), (s * (.05 + i * .055), 1.735, -.15 + i * .035)],
                   [.02, .018, .024], [.04, .022, .014][age], SINEW, .08, i + 30)
        # Collarbone, bedded in the chest.
        f.tube([(s * .03, 1.74, -.165), (s * .17, 1.785, -.145), (s * .33, 1.765, -.05)], [.017, .02, .024], .02, [SKIN, SINEW, BONE][age])
        # Arms and legs.
        f.bulb((s * .385, 1.695, .01), (.115, .13, .115), k, MUSCLE, .08, 6)
        limb(f, [(s * .38, 1.7, .01), (s * .453, 1.5, .012), (s * .487, 1.252, .055)], [.1, .092, .058], 7, age, 11)
        limb(f, [(s * .487, 1.27, .05), (s * .476, 1.13, -.01), (s * .44, .9, -.15)], [.062, .076, .037], 7, age, 12)
        limb(f, [(s * .135, 1.08, 0), (s * .172, .86, -.02), (s * .196, .585, -.085)], [.118, .1, .064], 9, age, 13)
        limb(f, [(s * .196, .6, -.08), (s * .213, .4, .0), (s * .235, .11, .02)], [.074, .083, .043], 8, age, 14)
        # Kneecap and elbow.
        f.bulb((s * .198, .585, -.142), (.043, .058, .028), .022, [SKIN, SINEW, BONE][age], .1)
        spur(f, (s * .487, 1.26, .06), [(s * .5, 1.275, .115), (s * .515, 1.31, .15 + .03 * age), (s * .52, 1.38, .165 + .055 * age)], .017 + .004 * age, age, teeth)
        # Barbs down the forearm and thigh.
        for i in range([0, 1, 3][age]):
            y = 1.13 - i * .085
            c = np.array((s * (.485 - i * .012), y, .03 - i * .055))
            spur(f, c, [c + (s * .02, .0, .05), c + (s * .035, .045, .095 - .01 * i), c + (s * .035, .11, .115 - .015 * i)], .013, age, teeth)
        for i in range([0, 1, 2][age]):
            c = np.array((s * (.225 - .004 * i), 1.0 - i * .12, .0))
            spur(f, c, [c + (s * .045, .0, .01), c + (s * .07, .05, .025), c + (s * .076, .12 - .02 * i, .035)], .016, age, teeth)
        # Hands.
        f.bulb((s * .447, .845, -.178), (.042, .078, .075), .03, MUSCLE, .08, 7)
        for i in range(4):
            z = -.243 + .042 * i
            knuckle, tip = (s * (.452 + i * .01), .715, z - .012), (s * (.415 + i * .02), .625 + .016 * i, z)
            f.tube([(s * .455, .89, -.165), (s * (.458 + i * .004), .8, z), knuckle, tip], [.018, .022, .02, .017], .014, MUSCLE if i % 2 else SINEW, .1, i)
            f.bulb(knuckle, .023, .012, SINEW)
            f.tube([knuckle, tip, (s * (.39 + i * .02), .585 + .016 * i, z + .012), (s * (.352 + i * .021), .553 - .012 * age + .016 * i, z + .045 + .008 * age)], [.011, .0155, .012, .002], .008, BONE)
        f.tube([(s * .44, .87, -.21), (s * .4, .8, -.262), (s * .375, .752, -.27)], [.026, .021, .017], .016, MUSCLE)
        f.tube([(s * .4, .8, -.262), (s * .372, .748, -.27), (s * .345, .705, -.25)], [.01, .015, .002], .008, BONE)
        # Feet.
        f.bulb((s * .236, .07, -.03), (.062, .058, .12), .03, MUSCLE, .08, 8)
        for i in range(3):
            x = .19 + i * .046
            f.tube([(s * .235, .1, -.03), (s * x, .066, -.13), (s * (x - .004), .042, -.2)], [.03, .031, .024], .016, SINEW if i == 1 else MUSCLE, .1, i)
            f.tube([(s * x, .066, -.13), (s * (x - .004), .044, -.2), (s * (x - .006), .012, -.275 - .015 * age)], [.012, .018, .002], .009, BONE)
        # Shoulder talons.
        for i in range([1, 2, 4][age]):
            a = [.2, .55, -.15, .85][i]
            reach = [.12, .24, .36][age] * [1, .85, .7, .55][i]
            b = np.array((s * (.375 + .035 * (i % 2)), 1.72, .02 + .09 * a))
            d = np.array((s * (.35 + .16 * i % .4), 1., .5 * a + .12))
            d /= np.linalg.norm(d)
            root = b + d * .1
            spur(f, b, [root, root + d * reach * .5 + (s * .03, 0, .01), root + d * reach + (-s * .03, .02, -.05)], .022 + .006 * age - .002 * i, age, teeth)
    # Ribs. Under the skin at first, then through it, always held by the sheet between them.
    if age:
        for s in (-1, 1):
            for i in range(8):
                y0 = 1.295 + i * .062
                short = pi * (.98 if i > 1 else .74)
                q = rib_at(np.linspace(.06, short, 13), y0, s, i * .16, [0, 1.02, 1.1][age]) * (1 if age == 1 else [1.05, 1, 1])
                r = .0165 * np.interp(np.linspace(0, 1, 13), [0, .5, 1], [1.15, 1, .75 if i > 1 else .15])
                f.tube(q, r + .002 * (age - 1), .022 if age == 1 else .012, (.5, .45, 0.) if age == 1 else BONE)
        f.tube([(0, 1.45, -.17 - .015 * age), (0, 1.6, -.182 - .013 * age), (0, 1.755, -.165)], [.012, .024, .03], .02, (.5, .4, 0.) if age == 1 else BONE, .1)
    # Backbone: each vertebra rides on the last one.
    for i in range(16):
        y = 1.02 + i * .066
        z = np.interp(y, [1., 1.2, 1.45, 1.65, 1.85, 2.05], [.145, .135, .175, .185, .15, .135])
        f.bulb((0, y, z), (.036, .034, .036), .022, [SKIN, SINEW, BONE][age])
        out = [.02, .06, .15][age] * (.55 + .45 * sin(i * .55))
        if age or i % 3 == 0:
            f.tube([(0, y, z), (0, y + .012, z + .03), (0, y + .02 + out * .5, z + .035 + out)], [.022, .02, .003], .014, BONE)
    # Crest: ridges of bone that sweep back over the skull and share one root.
    for i in range([0, 3, 5][age]):
        s = i - ([0, 3, 5][age] - 1) / 2
        length = [0, .1, .24][age] * (1 - .13 * abs(s))
        f.tube([(s * .05, 2.23 - .02 * abs(s), -.19), (s * .064, 2.345 - .02 * s * s, -.06), (s * .078, 2.35 - .022 * s * s, .09), (s * .1, 2.37 - .015 * s * s + length * .2, .12 + length)],
               [.024, .034, .03, .003], .024, BONE, .08, i)
    # The mouth: gathered lips round a funnel, which opens wider with age.
    ax, ay = [(.105, .175), (.138, .225), (.165, .265)][age]
    ring = np.linspace(0, tau, 41)
    f.tube([maw(a, 1.28, ax, ay, -.225) for a in ring], .05, .05, MUSCLE, .12, 1)
    f.tube([maw(a, 1.06, ax, ay, -.275) for a in ring], .034, .03, GUM, .16, 2)
    for i in range(26):
        # Muscle that draws the lips in from the jaw and skull.
        a = tau * i / 26
        f.tube([maw(a, 1.08, ax, ay, -.268), maw(a, 1.4, ax, ay, -.225), maw(a + .05 * sin(i), 1.62, ax * .98, ay * .9, -.12)], [.011, .02, .012], .014, SINEW if i % 3 == 0 else MUSCLE, .1, i)

    def funnel(X, Y, Z):
        rho = np.sqrt((X / ax) ** 2 + ((Y - 2.055) / ay) ** 2)
        open_ = np.interp(-Z, [-.02, .1, .26, .4], [.3, .52, .88, 1.25]).astype(np.float32)
        return np.maximum((rho - open_ - .035 * sin(Z * 190)) * ax * .85, Z - .0)
    f.carve((-ax * 1.4, 2.055 - ay * 1.4, -.45), (ax * 1.4, 2.055 + ay * 1.4, .03), funnel, .02, (0., .12, .75))
    rows = [[(15, 1., .045)], [(21, 1.02, .062), (15, .8, .05)], [(27, 1.03, .085), (19, .82, .065), (13, .62, .05)]][age]
    for row, (n, rho, length) in enumerate(rows):
        z = -.272 + .062 * row
        for i in range(n):
            a = tau * (i + .5 * row + .24 * sin(i * 17.3)) / n
            grow = length * (1 + .28 * sin(i * 1.73) + .15 * sin(i * 4.1))
            root, tip = maw(a, rho, ax, ay, z), maw(a + .07 * sin(i * 2.2), rho * .5, ax, ay, z)
            inward = tip - root
            inward /= np.linalg.norm(inward)
            w = .0115 + .0035 * sin(i * 4.2)
            f.bulb(root + (0, 0, .004), (w * 1.75, w * 1.75, w * 1.7), .012, GUM, .1, i)
            out = np.array((0, 0, -1.))
            teeth.tube([root - inward * .02 + (0, 0, .012), root + out * .012 + inward * .006, root + inward * grow * .55 + out * grow * .42, root + inward * grow + out * grow * .3],
                       [w * .9, w, w * .66, .0008], 7, .02, along=True)
    # Eyes sit in lidded pits along the sides of the head.
    spots = [(.222, 2.15, -.232, .043), (.196, 2.26, -.215, .03), (.224, 2.035, -.205, .025), (.142, 2.335, -.2, .019)][:[1, 2, 4][age]]
    if age < 2:
        spots = [(x - [.045, .02][age], y, z, r * .9) for x, y, z, r in spots]
    for s in (-1, 1):
        for j, (x, y, z, r) in enumerate(spots):
            c = np.array((s * x, y + .012 * s, z))
            aim = np.array((s * .4, .05, -1.))
            aim /= np.linalg.norm(aim)
            u = np.cross(aim, (0, 1, 0))
            u /= np.linalg.norm(u)
            v = np.cross(u, aim)
            f.bulb(c - aim * r * .5, r * 1.6, .035, MUSCLE, .1, j)
            for q, w, out in ((1.0, .3, .62), (1.38, .32, .2)):
                f.tube([c + aim * r * out + u * r * q * 1.1 * cos(a) + v * r * q * .8 * sin(a) * (1 - .2 * cos(a) ** 2) for a in np.linspace(0, tau, 17)], r * w, .008, GUM if q == 1 else MUSCLE, .1, j)
            f.carve_ball(c, r * 1.05, .006, RAW)
            pit = c + aim * r * .9
            f.carve_ball(pit, (r * .75, r * .62, r * .75), .006, RAW)
            eyes.ball(c, r, 20)
            radius += [r] * (20 * 11)
    if age == 2:
        # The belly has split. Its edges are drawn back over what is inside.
        f.carve((-.1, 1.09, -.24), (.1, 1.4, -.05), lambda X, Y, Z: np.maximum((np.sqrt((X / (.074 + .01 * sin(Y * 60))) ** 2 + ((Y - 1.235) / .135) ** 2) - 1) * .06, Z + .06), .02, RAW)
        loops = [(.042 * sin(i * 1.9) * (1 - .2 * cos(i)), 1.125 + i * .0165, -.082 - .026 * cos(i * 2.7)) for i in range(14)]
        f.tube(loops, .0235, .008, (0., 1., 0.), .1, 4)
        for s in (-1, 1):
            f.tube([(s * .012, 1.09, -.14), (s * .064, 1.16, -.142), (s * .078, 1.25, -.142), (s * .055, 1.34, -.15), (s * .012, 1.385, -.158)], [.012, .019, .022, .018, .01], .02, GUM, .2, 6)
        f.tube([(.03, 1.14, -.11), (.045, 1.07, -.17), (.035, .98, -.175), (.05, .9, -.165)], [.018, .021, .017, .004], .012, (0., .7, .2), .15, 7)
    for i in range([0, 4, 12][age]):
        a = pi + pi * (i + .5) / [1, 4, 12][age]
        p, q = maw(a, .93, ax, ay, -.29), maw(a + 2.2 + .3 * sin(i), .93, ax, ay, -.285)
        if i % 3:
            slime.tube([p, p + (0, -.04, -.004), p + (0, -.09 - .05 * (i % 2), 0)], [.0045, .002, .0035], 5, .02)
        else:
            slime.tube([p, (p + q) / 2 + (0, -.03, -.01), q], [.005, .0013, .004], 5, .02)

    # Blisters and puckers over the back, flanks and shoulders.
    r = np.random.default_rng(age + 3)
    centres = []
    for _ in range(400):
        if len(centres) >= [5, 16, 34][age]:
            break
        y, t, q = r.uniform(1.0, 2.2), r.uniform(0, tau), r.uniform(.014, .034)
        d = np.array((cos(t), 0, sin(t)))
        if d[2] < -.2 and (y > 1.72 or 1.05 < y < 1.42 and abs(d[0]) < .8):
            continue
        ray = np.array((0, y, .02)) + d * np.linspace(.62, .05, 120)[:, None]
        ray = ray[np.all((ray > f.lo) & (ray < f.lo + (f.n - 1) * f.res), 1)]
        hit = np.flatnonzero(f.sample(f.d, ray) < 0)
        if not len(hit):
            continue
        c = ray[hit[0]]
        if f.sample(f.m, c[None])[0, 0] > .2 or any(np.linalg.norm(c - o) < q + .055 for o in centres):
            continue
        centres.append(c)
        u, v = np.array((-d[2], 0, d[0])), np.array((0, 1., 0))
        f.tube([c + (u * cos(a) + v * sin(a)) * q * 1.3 for a in np.linspace(0, tau, 13)], q * .34, .012, MUSCLE, .1, y)
        f.bulb(c, q, .006, DOME)
    near = np.nonzero(np.abs(f.d) < .05)
    P = np.stack([f.axes[a][near[a]] for a in range(3)], -1)
    f.d[near] -= [.002, .004, .006][age] * folds(P, centres, .034, .05, 2) * (1 - f.m[near][:, 0])
    # Daylight between the legs, so they can part.
    f.carve((-.03, .1, -.35), (.03, .9, .35), lambda X, Y, Z: np.maximum(np.abs(X) - .022, Y - .87), .05)
    # A little grain in the surface, then the skin itself.
    near = np.nonzero(np.abs(f.d) < .03)
    P = np.stack([f.axes[a][near[a]] for a in range(3)], -1)
    f.d[near] += [.0012, .002, .003][age] * noise(P, 34, 3) + [.002, .003, .004][age] * noise(P, 13, 5)
    f.m[near] += (np.array(SKIN, np.float32) * (1 - f.m[near][:, :1]) - f.m[near] * np.array((0, 1, 0), np.float32)) * (np.clip([.85, .42, .12][age] + .5 * noise(P, 7, 8), 0, 1) * (1 - np.clip(f.m[near][:, 0] + f.m[near][:, 2], 0, 1)) * (f.m[near][:, 1] < .95))[:, None]
    one = np.ones_like(f.d)
    verts, quads = surface(f, f.d)
    verts, quads, normal, color, uv = finish(f, f.d, one, one * FAR, verts, quads)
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
    body = roots[count.argmax()]
    print('age', age, 'pieces', sorted(count)[::-1][:6], flush=True)
    quads = quads[link[quads[:, 0]] == body]
    verts, tri, normal, color, uv = slim(verts, quads, normal, color, uv, .24, .004)
    return age, (verts, tri, normal, color), teeth, eyes, np.array(radius), slime


if __name__ == '__main__':
    from concurrent.futures import ProcessPoolExecutor
    glb = Rigged()
    with ProcessPoolExecutor(3) as pool:
        for age, (v, t, n, c), teeth, eyes, radius, slime in pool.map(build, range(3)):
            glb.limbs('%d_hide' % age, v, t, n, c, np.zeros(len(v)))
            for kind, soup in (('enamel', teeth), ('eye', eyes), ('slime', slime)):
                if soup.n:
                    v = np.concatenate(soup.v).astype(np.float32)
                    glb.limbs('%d_%s' % (age, kind), v, np.concatenate(soup.f), None, np.concatenate(soup.c), radius if kind == 'eye' else np.zeros(len(v)))
            print(age, len(t), 'triangles')
    glb.rig()
    glb.save(OUT)
    print(os.path.getsize(OUT) // 1024, 'KB')

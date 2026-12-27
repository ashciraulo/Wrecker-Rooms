"""Volume modelling for the growths. NumPy, plus meshoptimizer in slim().

Everything organic is one distance field. Shapes are added with a smooth union, so wherever
two of them meet the surface flares into a fillet instead of one passing through the other.
Each shape also carries a tissue mix (bone, fat, raw) that blends over the same distance.
Coordinates are the game's: metres, +Y up.
"""
import json, struct
import numpy as np

MUSCLE = (0., 0., 0.)
BONE = (1., 0., 0.)
FAT = (0., .78, 0.)
RAW = (0., 0., 1.)       # veins, clots and the insides of mouths
GUM = (0., .35, .3)
DOME = (0., 1., 0.)      # taut, glossy blisters. Only these reach full film.
FAR = 9.


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0., 1.)
    return t * t * (3. - 2. * t)


_lattice = np.random.default_rng(17).random((32, 32, 32), dtype=np.float32) * 2 - 1


def noise(p, freq, seed=0.):
    """Smooth periodic lattice noise, about -1 to 1. p is (..., 3)."""
    q = np.asarray(p, np.float32) * freq + np.float32(seed * 7.31 + 100.)
    i = np.floor(q)
    f = q - i
    f = f * f * (3 - 2 * f)
    i = i.astype(np.int32) & 31
    j = (i + 1) & 31
    x0, y0, z0 = i[..., 0], i[..., 1], i[..., 2]
    x1, y1, z1 = j[..., 0], j[..., 1], j[..., 2]
    fx, fy, fz = f[..., 0], f[..., 1], f[..., 2]
    L = _lattice
    a = L[x0, y0, z0] * (1 - fx) + L[x1, y0, z0] * fx
    b = L[x0, y1, z0] * (1 - fx) + L[x1, y1, z0] * fx
    c = L[x0, y0, z1] * (1 - fx) + L[x1, y0, z1] * fx
    d = L[x0, y1, z1] * (1 - fx) + L[x1, y1, z1] * fx
    return (a * (1 - fy) + b * fy) * (1 - fz) + (c * (1 - fy) + d * fy) * fz


def cells(p, freq, seed=0.):
    """Distance to the seam between cells, 0 on a seam. Tissue stretches along seams and leaves
    rounded windows between them."""
    q = np.asarray(p, np.float32) * freq + np.float32(seed * 3.7 + 100.)
    i = np.floor(q).astype(np.int32)
    f = (q - i).reshape(-1, 3)
    i = i.reshape(-1, 3)
    one = np.full(len(f), 9., np.float32)
    two = one.copy()
    for o in np.ndindex(3, 3, 3):
        o = np.array(o) - 1
        c = (i + o) & 31
        x, y, z = c.T
        d = 0
        for a, jitter in enumerate((_lattice[x, y, z], _lattice[y, z, x], _lattice[z, x, y])):
            d = d + (o[a] + .5 + .42 * jitter - f[:, a]) ** 2
        two = np.where(d < one, one, np.minimum(two, d))
        one = np.minimum(one, d)
    return (np.sqrt(two) - np.sqrt(one)).reshape(np.shape(p)[:-1])


def folds(p, centres, wave, reach, seed=0.):
    """Skin gathered in rings round whatever breaks through it. About -1 to 1."""
    from scipy.spatial import cKDTree
    d, _ = cKDTree(np.asarray(centres)).query(p, distance_upper_bound=reach * 3)
    d = np.where(np.isfinite(d), d, reach * 3).astype(np.float32)
    ring = np.sin(d * 2 * np.pi / wave + 1.4 * noise(p, .5 / wave, seed))
    return (1 - 1.6 * np.maximum(-ring, 0) ** .6) * step(reach * 2.2, reach * .3, d)


def spline(path, radii, spacing=.12):
    """Catmull-Rom through the points, resampled finely enough for smooth cords."""
    p = np.asarray(path, float)
    r = np.full(len(p), float(radii)) if np.isscalar(radii) else np.asarray(radii, float)
    q = np.column_stack([p, r])
    out = []
    for i in range(len(q) - 1):
        a, b, c, d = q[max(i - 1, 0)], q[i], q[i + 1], q[min(i + 2, len(q) - 1)]
        n = max(2, int(np.ceil(np.linalg.norm(c[:3] - b[:3]) / spacing)))
        for t in np.arange(n) / n:
            out.append(b + .5 * t * ((c - a) + t * ((2 * a - 5 * b + 4 * c - d) + t * (3 * (b - c) + d - a))))
    out.append(q[-1])
    out = np.array(out)
    return out[:, :3], np.maximum(out[:, 3], .001)


class Field:
    def __init__(self, lo, hi, res):
        self.res = res
        self.i0 = np.floor(np.asarray(lo) / res).astype(int)
        self.n = np.ceil(np.asarray(hi) / res).astype(int) - self.i0 + 1
        self.lo = self.i0 * res
        self.axes = [(self.i0[a] + np.arange(self.n[a])).astype(np.float32) * np.float32(res) for a in range(3)]
        self.d = np.full(self.n, FAR, np.float32)
        self.m = np.zeros((*self.n, 3), np.float32)

    def points(self, idx=None):
        """World positions of flat grid indices."""
        i, j, k = np.unravel_index(idx, self.n)
        return np.stack([self.axes[0][i], self.axes[1][j], self.axes[2][k]], -1)

    def window(self, lo, hi):
        a = np.clip(np.floor((np.asarray(lo) - self.lo) / self.res).astype(int), 0, self.n)
        b = np.clip(np.ceil((np.asarray(hi) - self.lo) / self.res).astype(int) + 1, 0, self.n)
        return None if np.any(b <= a) else tuple(slice(*s) for s in zip(a, b))

    def mesh(self, w):
        return [a[s] for a, s in zip([self.axes[0][:, None, None], self.axes[1][None, :, None], self.axes[2][None, None, :]],
                                     [(w[0], slice(None), slice(None)), (slice(None), w[1], slice(None)), (slice(None), slice(None), w[2])])]

    # --- Adding tissue -------------------------------------------------------------------
    def blend(self, w, d, k, mat):
        """Smooth union of a distance block into the window w."""
        a = self.d[w]
        hit = np.nonzero(d < a + k)
        if not len(hit[0]):
            return
        old, new = a[hit], d[hit]
        h = np.clip(.5 + .5 * (old - new) / k, 0, 1)
        a[hit] = new * h + old * (1 - h) - k * h * (1 - h)
        m = self.m[w]
        m[hit] += (np.asarray(mat, np.float32) - m[hit]) * h[..., None]

    def tube(self, path, radii, k=.12, mat=MUSCLE, lump=.0, seed=0.):
        pts, rad = spline(path, radii)
        pad = rad.max() * (1 + lump) + k + self.res
        w = self.window(pts.min(0) - pad, pts.max(0) + pad)
        if w is None:
            return
        base = np.array([s.start for s in w])
        block = np.full([s.stop - s.start for s in w], FAR, np.float32)
        for a, b, ra, rb in zip(pts[:-1], pts[1:], rad[:-1], rad[1:]):
            q = max(ra, rb) + k + self.res
            s = self.window(np.minimum(a, b) - q, np.maximum(a, b) + q)
            if s is None:
                continue
            X, Y, Z = self.mesh(s)
            ab = b - a
            t = np.clip(((X - a[0]) * ab[0] + (Y - a[1]) * ab[1] + (Z - a[2]) * ab[2]) / max(ab @ ab, 1e-9), 0, 1)
            dx, dy, dz = X - a[0] - t * ab[0], Y - a[1] - t * ab[1], Z - a[2] - t * ab[2]
            r = ra + (rb - ra) * t
            d = np.sqrt(dx * dx + dy * dy + dz * dz) - r
            v = tuple(slice(e.start - o, e.stop - o) for e, o in zip(s, base))
            np.minimum(block[v], d, out=block[v])
        if lump:
            hit = np.nonzero(block < pad)
            p = np.stack([ax[i] for ax, i in zip([self.axes[a][w[a]] for a in range(3)], hit)], -1)
            block[hit] += noise(p, 1.1 / max(rad.mean(), .05) * .5, seed) * lump * rad.mean()
        self.blend(w, block, k, mat)

    def bulb(self, c, r, k=.12, mat=MUSCLE, lump=.0, seed=0.):
        c, r = np.asarray(c, float), np.broadcast_to(np.asarray(r, float), 3)
        w = self.window(c - r - k - self.res, c + r + k + self.res)
        if w is None:
            return
        X, Y, Z = self.mesh(w)
        q = np.sqrt(((X - c[0]) / r[0]) ** 2 + ((Y - c[1]) / r[1]) ** 2 + ((Z - c[2]) / r[2]) ** 2)
        g = np.sqrt(((X - c[0]) / r[0] ** 2) ** 2 + ((Y - c[1]) / r[1] ** 2) ** 2 + ((Z - c[2]) / r[2] ** 2) ** 2)
        d = np.where(q > .05, q * (q - 1) / np.maximum(g, 1e-6), -r.min())
        if lump:
            hit = np.nonzero(d < k + r.max() * lump)
            p = np.stack([self.axes[a][w[a]][hit[a]] for a in range(3)], -1)
            d[hit] += noise(p, .9 / r.mean(), seed) * lump * r.mean()
        self.blend(w, d.astype(np.float32), k, mat)

    def carve(self, w_lo, w_hi, dist, k=.1, mat=None):
        """Smoothly remove a shape. dist(X, Y, Z) is its distance field."""
        w = self.window(np.asarray(w_lo) - k, np.asarray(w_hi) + k)
        if w is None:
            return
        d = np.broadcast_to(-dist(*self.mesh(w)), self.d[w].shape)
        a = self.d[w]
        h = np.clip(.5 - .5 * (a - d) / k, 0, 1)
        a[...] = d * h + a * (1 - h) + k * h * (1 - h)
        if mat is not None:
            m = self.m[w]
            m += (np.asarray(mat, np.float32) - m) * h[..., None]

    def carve_ball(self, c, r, k=.08, mat=None):
        c = np.asarray(c, float)
        r = np.broadcast_to(np.asarray(r, float), 3)
        self.carve(c - r, c + r, lambda X, Y, Z: (np.sqrt(((X - c[0]) / r[0]) ** 2 + ((Y - c[1]) / r[1]) ** 2 + ((Z - c[2]) / r[2]) ** 2) - 1) * r.min(), k, mat)

    def carve_box(self, c, half, k=.1):
        c, h = np.asarray(c, float), np.asarray(half, float)
        self.carve(c - h, c + h, lambda X, Y, Z: box(X, Y, Z, c, h), k)

    def copy(self):
        other = object.__new__(Field)
        other.__dict__.update(self.__dict__)
        other.d, other.m = self.d.copy(), self.m.copy()
        return other

    # --- Sampling ------------------------------------------------------------------------
    def sample(self, grid, p):
        q = (np.asarray(p) - self.lo) / self.res
        i = np.clip(np.floor(q).astype(int), 0, self.n - 2)
        f = np.clip(q - i, 0, 1).astype(np.float32)
        out = 0
        for c in range(8):
            o = np.array([c & 1, c >> 1 & 1, c >> 2 & 1])
            wt = np.prod(np.where(o, f, 1 - f), -1)
            v = grid[i[:, 0] + o[0], i[:, 1] + o[1], i[:, 2] + o[2]]
            out = out + v * (wt[:, None] if v.ndim > 1 else wt)
        return out


def box(X, Y, Z, c, h):
    qx, qy, qz = np.abs(X - c[0]) - h[0], np.abs(Y - c[1]) - h[1], np.abs(Z - c[2]) - h[2]
    out = np.sqrt(np.maximum(qx, 0) ** 2 + np.maximum(qy, 0) ** 2 + np.maximum(qz, 0) ** 2)
    return out + np.minimum(np.maximum(qx, np.maximum(qy, qz)), 0)


def smin(a, b, k):
    h = np.clip(.5 + .5 * (a - b) / k, 0, 1)
    return b * h + a * (1 - h) - k * h * (1 - h)


def surface(f, F, keep=None):
    """Surface nets: one vertex per crossed cell, one quad per crossed edge."""
    s = F < 0
    n = np.array(F.shape) - 1
    count = np.zeros(n, np.int8)
    for c in range(8):
        a, b, e = c & 1, c >> 1 & 1, c >> 2 & 1
        count += s[a:a + n[0], b:b + n[1], e:e + n[2]]
    cells = np.flatnonzero((count > 0) & (count < 8))
    index = np.full(n.prod(), -1, np.int32)
    index[cells] = np.arange(len(cells))
    ijk = np.stack(np.unravel_index(cells, n), -1)
    total = np.zeros((len(cells), 3), np.float32)
    hits = np.zeros(len(cells), np.float32)
    corners = np.array([[c & 1, c >> 1 & 1, c >> 2 & 1] for c in range(8)])
    values = [F[tuple((ijk + c).T)] for c in corners]
    for a in range(8):
        for ax in range(3):
            b = a | 1 << ax
            if a == b:
                continue
            va, vb = values[a], values[b]
            cross = (va < 0) != (vb < 0)
            t = np.where(cross, va / np.where(cross, va - vb, 1), 0)
            p = np.repeat(corners[a][None].astype(np.float32), len(cells), 0)
            p[:, ax] += t
            total += p * cross[:, None]
            hits += cross
    verts = (ijk + total / hits[:, None] + f.i0) * f.res
    quads = []
    for ax in range(3):
        u, v = (ax + 1) % 3, (ax + 2) % 3
        lo = [slice(1, -1)] * 3
        hi = [slice(1, -1)] * 3
        lo[ax], hi[ax] = slice(0, -1), slice(1, None)
        A, B = s[tuple(lo)], s[tuple(hi)]
        e = np.stack(np.nonzero(A != B), -1)
        if not len(e):
            continue
        inside = A[tuple(e.T)]
        e[:, u] += 1
        e[:, v] += 1
        ring = []
        for du, dv in [(1, 1), (0, 1), (0, 0), (1, 0)]:
            c = e.copy()
            c[:, u] -= du
            c[:, v] -= dv
            ring.append(index[np.ravel_multi_index(c.T, n)])
        q = np.stack(ring, -1)
        q[~inside] = q[~inside][:, ::-1]
        quads.append(q)
    quads = np.concatenate(quads) if quads else np.zeros((0, 4), int)
    return verts, quads


def finish(f, F, R, before, verts, quads, coat_min=.006, room=None):
    """Drop bare-surface quads, then bake normals, tissue, occlusion and growth distance."""
    coat = f.sample(R, verts)
    good = (coat[quads].max(1) > coat_min)
    quads = quads[good]
    used, inv = np.unique(quads, return_inverse=True)
    quads, verts, coat = inv.reshape(-1, 4), verts[used], coat[used]
    e = f.res
    g = np.stack([f.sample(F, verts + e * o) - f.sample(F, verts - e * o) for o in np.eye(3)], -1)
    normal = g / np.maximum(np.linalg.norm(g, axis=1, keepdims=True), 1e-6)
    occ = 0
    for h, wt in [(e * 2, .5), (e * 5, .5)]:
        occ = occ + wt * np.clip(f.sample(F, verts + normal * h) / h, 0, 1)
    # How far each point travels when it grows: out of the older surface, or its own core.
    grow = np.clip(f.sample(before, verts), 0, .6)
    core = 0
    for h in (.5, 1, 2, 4, 7):
        core = np.maximum(core, -f.sample(F, verts - normal * h * e))
    grow = np.minimum(grow, core)
    grow[grow < .004] = 0
    mat = np.clip(f.sample(f.m, verts), 0, 1)
    color = np.column_stack([mat, .25 + .75 * occ])
    return verts, quads, normal, color, np.column_stack([np.clip(coat, 0, 1), grow])


# --- GLB output ----------------------------------------------------------------------------
class Glb:
    """A plain writer, so vertex colours and both data channels reach Godot untouched."""

    def __init__(self):
        self.bin = bytearray()
        self.views, self.access, self.meshes, self.nodes, self.mats = [], [], [], [], []

    def _put(self, a, kind, target, norm=False, bounds=False):
        while len(self.bin) % 4:
            self.bin.append(0)
        self.views.append({"buffer": 0, "byteOffset": len(self.bin), "byteLength": a.nbytes, "target": target})
        self.bin += a.tobytes()
        code = {np.dtype(np.float32): 5126, np.dtype(np.uint32): 5125, np.dtype(np.uint8): 5121}[a.dtype]
        acc = {"bufferView": len(self.views) - 1, "componentType": code, "count": len(a), "type": kind}
        if norm:
            acc["normalized"] = True
        if bounds:
            acc["min"], acc["max"] = a.min(0).tolist(), a.max(0).tolist()
        self.access.append(acc)
        return len(self.access) - 1

    def add(self, name, material, verts, faces, normal=None, color=None, uv=None):
        faces = np.asarray(faces)
        verts = np.asarray(verts, np.float32)
        if not len(faces):
            return
        tri = faces if faces.shape[1] == 3 else np.concatenate([faces[:, [0, 1, 2]], faces[:, [0, 2, 3]]])
        if normal is None:
            c = np.cross(verts[tri[:, 1]] - verts[tri[:, 0]], verts[tri[:, 2]] - verts[tri[:, 0]])
            normal = np.zeros_like(verts)
            for i in range(3):
                np.add.at(normal, tri[:, i], c)
            normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
        n = len(verts)
        color = np.ones((n, 4)) * [0, 0, 0, 1] if color is None else color
        uv = np.zeros((n, 2)) if uv is None else uv
        if material not in self.mats:
            self.mats.append(material)
        attr = {"POSITION": self._put(verts, "VEC3", 34962, bounds=True),
                "NORMAL": self._put(np.asarray(normal, np.float32), "VEC3", 34962),
                "TEXCOORD_0": self._put(np.asarray(uv, np.float32), "VEC2", 34962),
                "COLOR_0": self._put((np.clip(color, 0, 1) * 255 + .5).astype(np.uint8), "VEC4", 34962, norm=True)}
        idx = self._put(tri.astype(np.uint32).reshape(-1), "SCALAR", 34963)
        self.meshes.append({"name": name, "primitives": [{"attributes": attr, "indices": idx, "material": self.mats.index(material)}]})
        self.nodes.append({"name": name, "mesh": len(self.meshes) - 1})

    def save(self, path):
        while len(self.bin) % 4:
            self.bin.append(0)
        doc = {"asset": {"version": "2.0", "generator": "art_src/flesh.py"}, "scene": 0,
               "scenes": [{"nodes": list(range(len(self.nodes)))}], "nodes": self.nodes, "meshes": self.meshes,
               "materials": [{"name": m} for m in self.mats], "accessors": self.access,
               "bufferViews": self.views, "buffers": [{"byteLength": len(self.bin)}]}
        text = json.dumps(doc, separators=(",", ":")).encode()
        text += b" " * (-len(text) % 4)
        with open(path, "wb") as out:
            out.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(self.bin)))
            out.write(struct.pack("<I4s", len(text), b"JSON") + text)
            out.write(struct.pack("<I4s", len(self.bin), b"BIN\0") + bytes(self.bin))


# --- Hard details that seat into the volume (teeth, eyes, strands) --------------------------
class Soup:
    def __init__(self):
        self.v, self.f, self.c, self.u, self.n = [], [], [], [], 0

    def grid(self, rings, color, uv=None):
        rings = np.asarray(rings, float)
        m, n = rings.shape[:2]
        i, j = np.meshgrid(np.arange(m - 1), np.arange(n), indexing="ij")
        f = np.stack([i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j], -1).reshape(-1, 4)
        self.v.append(rings.reshape(-1, 3))
        self.f.append(f + self.n)
        self.c.append(np.broadcast_to(np.asarray(color, float)[:, None] if np.ndim(color) > 1 else color, (m, n, 4)).reshape(-1, 4))
        self.u.append(np.zeros((m * n, 2)) if uv is None else np.broadcast_to(np.asarray(uv, float)[:, None], (m, n, 2)).reshape(-1, 2))
        self.n += m * n

    def tube(self, path, radii, sides=8, spacing=.06, color=(0, 0, 0, 1), flat=1., along=False):
        p, r = spline(path, radii, spacing)
        t = np.gradient(p, axis=0)
        t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        side = np.cross(t[0], [0, 1, 0] if abs(t[0][1]) < .9 else [1, 0, 0])
        side /= np.linalg.norm(side)
        a = np.arange(sides) / sides * 2 * np.pi
        rings = []
        for q, d, w in zip(p, t, r):
            side = side - d * (d @ side)
            side /= np.linalg.norm(side)
            up = np.cross(d, side)
            rings.append(q + w * (np.cos(a)[:, None] * side + np.sin(a)[:, None] * up * flat))
        s = np.linspace(0, 1, len(p))
        colors = [(*color[:2], x, 1) for x in s] if along else color
        self.grid(rings, colors, [(x, 0) for x in s])

    def talon(self, path, w, seed=0., sides=15, spacing=.05, flat=.68):
        """A horn of bone: broad root, blade edge inside the curve, grooves along its length."""
        p, r = spline(path, np.linspace(1, 0, len(path)), spacing)
        s = np.linspace(0, 1, len(p))
        width = w * np.maximum(1.12 * (1 - s) ** .62 * (1 - .12 * np.sin(s * 9)), .02)
        t = np.gradient(p, axis=0)
        t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        hinge = np.cross(p[len(p) // 2] - p[0], p[-1] - p[0])
        hinge = np.array([.3, .1, 1.]) if np.linalg.norm(hinge) < 1e-6 else hinge / np.linalg.norm(hinge)
        a = np.arange(sides) / sides * 2 * np.pi
        groove = 1 + .1 * np.cos(5 * a + seed) + .05 * np.cos(3 * a + 2 * seed)
        rings = []
        for q, d, k in zip(p, t, width):
            u = hinge - d * (d @ hinge)
            u /= np.linalg.norm(u)
            v = np.cross(d, u)
            rings.append(q + k * groove[:, None] * (np.cos(a)[:, None] * u * flat + np.sin(a)[:, None] * v))
        self.grid(rings, (0, 0, 0, 1), [(x, 0) for x in s])
        # Dark in the grooves and at the root.
        shade = np.clip((groove - .87) / .24, 0, 1)
        self.c[-1] = np.array([(0, 0, .22 + .78 * x, .42 + .58 * k * (.45 + .55 * min(1, x * 2.2))) for x in s for k in shade])

    def ball(self, c, r, n=24):
        t = np.linspace(-np.pi / 2, np.pi / 2, n // 2 + 1)
        a = np.arange(n) / n * 2 * np.pi
        r = np.broadcast_to(np.asarray(r, float), 3)
        self.grid([[(c[0] + r[0] * max(np.cos(e), .001) * np.cos(b), c[1] + r[1] * np.sin(e), c[2] - r[2] * max(np.cos(e), .001) * np.sin(b)) for b in a] for e in t], (0, 0, 0, 1))

    def into(self, glb, name, material):
        if self.n:
            glb.add(name, material, np.concatenate(self.v), np.concatenate(self.f), None, np.concatenate(self.c), np.concatenate(self.u))


def slim(verts, quads, normal, color, uv, keep=.25, error=.02):
    """Collapse flat areas. Border vertices never move, so neighbouring blocks still meet exactly."""
    import ctypes as c
    import meshoptimizer as mo
    from meshoptimizer import simplifier
    # The binding passes bare Python numbers, so spell the C types out.
    simplifier.lib.meshopt_simplifyWithAttributes.argtypes = [c.c_void_p, c.c_void_p, c.c_size_t, c.c_void_p, c.c_size_t, c.c_size_t,
        c.c_void_p, c.c_size_t, c.c_void_p, c.c_size_t, c.c_void_p, c.c_size_t, c.c_float, c.c_uint, c.c_void_p]
    simplifier.lib.meshopt_simplifyWithAttributes.restype = c.c_size_t
    tri = np.concatenate([quads[:, [0, 1, 2]], quads[:, [0, 2, 3]]]).astype(np.uint32).reshape(-1)
    pos = np.ascontiguousarray(verts, np.float32)
    attr = np.ascontiguousarray(np.column_stack([normal, color, uv]), np.float32)
    out = np.zeros_like(tri)
    n = mo.simplify_with_attributes(out, tri, pos, attr, np.array([.12] * 3 + [.12, .06, .06, .05] + [0, .05], np.float32),
                                    target_index_count=int(len(tri) * keep), target_error=error, options=mo.SIMPLIFY_LOCK_BORDER | mo.SIMPLIFY_ERROR_ABSOLUTE)
    used, inv = np.unique(out[:n], return_inverse=True)
    return verts[used], inv.reshape(-1, 3), normal[used], color[used], uv[used]

import hashlib, math
from contextlib import contextmanager
import numpy as np
import manifold3d as m3
from manifold3d import Manifold, Mesh64

TAU = 2 * math.pi
STUFF = ["timber", "bark", "iron", "cloth", "leather", "rope", "straw", "wicker", "stone", "earth", "clay", "food", "water", "sand", "lime", "thatch", "ash", "wax", "paper", "bone"]
FAR, MID, NEAR = 0, 1, 2
SHAPES = {}


def seeded(*words):
    return np.random.default_rng(int.from_bytes(hashlib.sha256("/".join(map(str, words)).encode()).digest()[:8], "little"))


def shape(name, count=1, **facts):
    def keep(make):
        assert name not in SHAPES, name
        SHAPES[name] = dict(name=name, count=count, make=make, module=make.__module__, **facts)
        return make
    return keep


def unit(v):
    v = np.asarray(v, float)
    return v / max(1e-12, np.linalg.norm(v))


def ry(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rx(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def rz(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def lattice(i, seed):
    n = (np.asarray(i, np.int64) * 374761393 + seed * 668265263) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 32767.5 - 1


def noise(p, size, seed=0):
    q = np.atleast_2d(np.asarray(p, float)) / size + 1000
    i = np.floor(q).astype(np.int64)
    f = q - i
    f = f * f * (3 - 2 * f)
    out = np.zeros(len(q))
    for a in (0, 1):
        for b in (0, 1):
            for c in (0, 1):
                w = (f[:, 0] if a else 1 - f[:, 0]) * (f[:, 1] if b else 1 - f[:, 1]) * (f[:, 2] if c else 1 - f[:, 2])
                key = (i[:, 0] + a) * 73856093 ^ (i[:, 1] + b) * 19349663 ^ (i[:, 2] + c) * 83492791
                out += w * lattice(key & 0x7FFFFFFF, seed)
    return out


class Kit:
    def __init__(s, name, variant, level):
        s.name, s.variant, s.level = name, variant, level
        s.r = seeded("shape", name, variant)
        s.w = seeded("wear", name, variant, level)
        s.seed = int(seeded("noise", name, variant).integers(1, 1 << 20))
        s.parts, s.M, s.o = [], np.eye(3), np.zeros(3)
        s.near, s.mid, s.far = level == NEAR, level == MID, level == FAR

    def n(s, near, mid=None, far=None):
        mid = max(3, near // 2) if mid is None else mid
        far = max(3, near // 4) if far is None else far
        return (far, mid, near)[s.level]

    def j(s, size):
        return 0.0 if s.far else float(s.w.uniform(-size, size))

    @contextmanager
    def at(s, x=0.0, y=0.0, z=0.0, turn=0.0, tilt=0.0, roll=0.0, size=1.0):
        was = s.M, s.o
        s.o = s.o + s.M @ np.array([x, y, z], float)
        s.M = s.M @ ry(turn) @ rx(tilt) @ rz(roll) * size
        yield s
        s.M, s.o = was

    def mesh(s, points, faces, stuff):
        p, f = np.asarray(points, float) @ s.M.T + s.o, np.asarray(faces, np.int64)
        a, b, c = p[f[:, 0]], p[f[:, 1]], p[f[:, 2]]
        if np.einsum("ij,ij->", a, np.cross(b, c)) < 0:
            f = f[:, ::-1]
        if isinstance(stuff, str):
            m = Manifold(Mesh64(p, f.astype(np.uint64).copy()))
        else:
            what = np.array([STUFF.index(q) for q in stuff])
            f = f[np.argsort(what, kind="stable")]
            kinds, many = np.unique(what, return_counts=True)
            first = Manifold.reserve_ids(len(kinds))
            m = Manifold(Mesh64(p, f.astype(np.uint64).copy(), run_index=np.r_[0, 3 * np.cumsum(many)].astype(np.uint64), run_original_id=np.arange(first, first + len(kinds), dtype=np.uint32)))
            stuff = {first + i: STUFF[k] for i, k in enumerate(kinds)}
        assert m.status() == m3.Error.NoError and m.volume() > 0, (s.name, s.variant, s.level, stuff, m.status(), len(p), len(f))
        s.solid(m, stuff, True)

    def solid(s, m, stuff, placed=False):
        if isinstance(stuff, dict):
            s.parts.append((m, stuff))
            return
        assert stuff in STUFF, stuff
        if not placed:
            p = np.asarray(m.to_mesh64().vert_properties)[:, :3] @ s.M.T + s.o
            f = np.asarray(m.to_mesh64().tri_verts)
            m = Manifold(Mesh64(p, f.astype(np.uint64)))
        m = m.as_original()
        s.parts.append((m, {m.original_id(): stuff}))

    def rings(s, rows, stuff, loop=False, poles=(None, None)):
        r = np.asarray(rows, float)
        k, n = r.shape[:2]
        i = np.arange(n)
        j = (i + 1) % n
        f = []
        for a in range(k if loop else k - 1):
            p, q = a * n, ((a + 1) % k) * n
            if a % 2:
                f += [np.c_[p + i, p + j, q + j], np.c_[p + i, q + j, q + i]]
            else:
                f += [np.c_[p + i, p + j, q + i], np.c_[p + j, q + j, q + i]]
        pts = [r.reshape(-1, 3)]
        extra = k * n
        if not loop:
            for end, base in ((0, 0), (1, (k - 1) * n)):
                pole = poles[end]
                if pole is None and n > 4:
                    e = np.arange(1, n - 1)
                    cap = np.c_[np.full(n - 2, base), base + e, base + e + 1]
                elif pole is None:
                    cap = np.array([(base, base + 1, base + 2), (base, base + 2, base + 3)][:n - 2])
                else:
                    pts.append(np.asarray(pole, float).reshape(1, 3))
                    cap = np.c_[np.full(n, extra), base + i, base + j]
                    extra += 1
                f.append(cap[:, ::-1] if end == 0 else cap)
        s.mesh(np.concatenate(pts), np.concatenate(f), stuff)

    def hull(s, points, stuff="stone"):
        p = np.asarray(points, float) @ s.M.T + s.o
        s.solid(Manifold.hull_points(p.astype(np.float32)), stuff, True)

    def box(s, at, size, stuff="timber", turn=0.0, soft=0.004, tilt=0.0, roll=0.0):
        x, y, z = np.asarray(size, float) / 2
        R = ry(turn) @ rx(tilt) @ rz(roll)
        q = np.array([(a * x, b * y, c * z) for a in (-1, 1) for b in (-1, 1) for c in (-1, 1)])
        if not s.far and soft:
            q = q + s.w.uniform(-soft, soft, q.shape)
        s.hull(q @ R.T + np.asarray(at, float), stuff)

    def beam(s, a, b, wide, tall=None, stuff="timber", up=None, wear=1.0, bow=0.0, parts=None, taper=1.0, twist=0.0):
        tall = wide if tall is None else tall
        a, b = np.asarray(a, float), np.asarray(b, float)
        d = unit(b - a)
        if up is None:
            up = (0, 1, 0) if abs(d[1]) < 0.9 else (0, 0, 1)
        side = unit(np.cross(up, d))
        up = np.cross(d, side)
        long = np.linalg.norm(b - a)
        parts = parts or (s.n(max(2, int(long / 1.2) + 1), 2, 1) if bow or twist else 1)
        if s.far:
            parts = 1
        rows = []
        for k in range(parts + 1):
            t = k / parts
            w, h = wide / 2 * (1 + (taper - 1) * t), tall / 2 * (1 + (taper - 1) * t)
            c = a + d * long * t + up * bow * 4 * t * (1 - t)
            e = twist * (t - 0.5)
            u, v = side * math.cos(e) + up * math.sin(e), up * math.cos(e) - side * math.sin(e)
            ew, eh = 0.07 * wear * w, 0.07 * wear * h
            skew = 0.25 * wear * min(w, h) if k in (0, parts) else 0
            rows.append([c + u * (x * w + s.j(ew)) + v * (y * h + s.j(eh)) + d * s.j(skew) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
        s.rings(rows, stuff)

    def board(s, a, b, wide, thick=0.03, face=(0, 1, 0), stuff="timber", bow=0.0, wear=1.0, twist=0.0):
        s.beam(a, b, wide, thick, stuff, face, wear, bow, twist=twist)

    def path(s, points):
        p = np.asarray(points, float)
        t = np.gradient(p, axis=0) if len(p) > 2 else np.repeat([p[1] - p[0]], 2, axis=0)
        t = t / np.maximum(np.linalg.norm(t, axis=1), 1e-9)[:, None]
        u = np.cross(t[0], (0, 1, 0) if abs(t[0][1]) < 0.9 else (1, 0, 0))
        out = []
        for d in t:
            u = unit(u - d * (u @ d))
            out.append((u, np.cross(d, u)))
        return p, t, out

    def tube(s, points, r, sides=8, stuff="timber", loop=False, rough=0.0):
        sides = max(3, sides if s.near else s.n(sides, min(sides, max(4, sides // 2 + 1)), 3))
        p = np.asarray(points, float)
        if loop:
            q = np.r_[p[-1:], p, p[:1]]
            t = (q[2:] - q[:-2]) / np.linalg.norm(q[2:] - q[:-2], axis=1)[:, None]
            nrm = unit(np.cross(p[0] - p.mean(0), t[0]))
            fr = [(unit(np.cross(d, nrm)), nrm) for d in t]
        else:
            p, t, fr = s.path(p)
        rad = np.broadcast_to(np.asarray(r, float), (len(p),))
        e = TAU * np.arange(sides) / sides
        rows = [[c + (u * math.cos(a) + v * math.sin(a)) * (k * (1 + s.j(rough))) for a in e] for c, (u, v), k in zip(p, fr, rad)]
        s.rings(rows, stuff, loop)

    def pole(s, a, b, r, r1=None, stuff="bark", crook=0.0, sides=8, parts=None, rough=0.05):
        a, b = np.asarray(a, float), np.asarray(b, float)
        r1 = r if r1 is None else r1
        long = np.linalg.norm(b - a)
        parts = 1 if s.far or (not crook and not parts) else s.n(parts or max(2, int(long / 0.9)), max(1, (parts or max(2, int(long / 0.9))) // 2), 1)
        d = unit(b - a)
        u = unit(np.cross(d, (0.3, 0.2, 0.9)))
        v = np.cross(d, u)
        phase = s.seed % 100
        t = np.linspace(0, 1, parts + 1)
        off = crook * long * np.sin(np.pi * t)[:, None] * (u * np.cos(3.1 * t + phase)[:, None] + v * np.sin(4.3 * t + phase)[:, None])
        s.tube(a + np.outer(t, b - a) + off, r + (r1 - r) * t, sides, stuff, rough=rough)

    def lathe(s, profile, sides=14, stuff="timber", at=(0, 0, 0), axis=(0, 1, 0), squash=1.0, wobble=0.0, turn=0.0, lean=(0, 0)):
        sides = s.n(sides, max(6, sides // 2 + 1), max(4, sides // 3))
        axis = unit(axis)
        u = unit(np.cross(axis, (0, 0, 1) if abs(axis[2]) < 0.9 else (1, 0, 0)))
        v = np.cross(u, axis)
        prof = [tuple(map(float, q)) for q in profile]
        poles = [None, None]
        if prof[0][0] < 1e-6:
            poles[0] = np.asarray(at, float) + axis * prof[0][1]
            prof = prof[1:]
        if prof[-1][0] < 1e-6:
            poles[1] = np.asarray(at, float) + axis * prof[-1][1]
            prof = prof[:-1]
        e = turn + TAU * np.arange(sides) / sides
        rows = []
        for r, y in prof:
            k = 1 + (0 if s.far else wobble) * np.array([noise([(math.cos(a) * 2, y * 3, math.sin(a) * 2)], 1.0, s.seed)[0] for a in e])
            c = np.asarray(at, float) + axis * y + u * lean[0] * y + v * lean[1] * y
            rows.append(c + np.outer(np.cos(e) * r * k, u) + np.outer(np.sin(e) * r * k * squash, v))
        s.rings(rows, stuff, False, poles)

    def cloth(s, grid, thick=0.02, stuff="cloth"):
        p = np.asarray(grid, float)
        if s.far:
            p = p[np.ix_([0, -1], [0, -1])] if max(p.shape[:2]) <= 4 else p[np.ix_([0, p.shape[0] // 2, -1], [0, -1])]
        elif s.mid:
            pick = lambda n: sorted({0, n - 1, *range(0, n - 1, 2)})
            p = p[np.ix_(pick(p.shape[0]), pick(p.shape[1]))]
        nu, nv = p.shape[:2]
        du, dv = np.gradient(p, axis=0), np.gradient(p, axis=1)
        n = np.cross(du, dv)
        n = n / np.maximum(np.linalg.norm(n, axis=2), 1e-9)[..., None] * thick / 2
        pts = np.r_[(p + n).reshape(-1, 3), (p - n).reshape(-1, 3)]
        idx = np.arange(nu * nv).reshape(nu, nv)
        a, b, c, d = idx[:-1, :-1].ravel(), idx[1:, :-1].ravel(), idx[1:, 1:].ravel(), idx[:-1, 1:].ravel()
        top = np.r_[np.c_[a, b, c], np.c_[a, c, d]]
        h = nu * nv
        rim = np.r_[idx[:, 0], idx[-1, 1:], idx[-2::-1, -1], idx[0, -2:0:-1]]
        q = np.roll(rim, -1)
        s.mesh(pts, np.r_[top, top[:, ::-1] + h, np.c_[q, rim, rim + h], np.c_[q, rim + h, q + h]], stuff)

    def prism(s, poly, a, b, stuff="timber", taper=1.0):
        q = np.asarray(poly, float)
        c = q.mean(0)
        s.rings([[(x + s.j(0.003), y + s.j(0.003), a) for x, y in q], [(c[0] + (x - c[0]) * taper + s.j(0.003), c[1] + (y - c[1]) * taper + s.j(0.003), b) for x, y in q]], stuff)

    def split(s, at, r, long, turn=0.0, stuff="timber", tilt=0.0, roll=0.0):
        n = int(s.w.integers(3, 6)) if s.near else 3
        a = TAU * (np.arange(n) + s.w.uniform(-0.28, 0.28, n)) / n + s.w.uniform(0, TAU)
        with s.at(*at, turn=turn, tilt=tilt, roll=roll):
            q = np.c_[np.cos(a), np.sin(a)] * r * s.w.uniform(0.8, 1.12, (n, 1))
            s.prism(q, -long / 2, long / 2, stuff, 1.0 + s.j(0.08))

    def sheet(s, nu, nv, f, thick=0.016, stuff="cloth"):
        s.cloth([[f(i / (nu - 1), j / (nv - 1)) for j in range(nv)] for i in range(nu)], thick, stuff)

    def stone(s, at, size, turn=0.0, soft=0.12, stuff="stone", tilt=0.0, roll=0.0):
        x, y, z = np.asarray(size, float) / 2
        R = ry(turn) @ rx(tilt) @ rz(roll)
        q = []
        for a in (-1, 1):
            for b in (-1, 1):
                for c in (-1, 1):
                    if s.near:
                        e = soft * s.w.uniform(0.3, 1.0, 3)
                        q += [(a * x * (1 - e[0]), b * y, c * z), (a * x, b * y * (1 - e[1]), c * z), (a * x, b * y, c * z * (1 - e[2]))]
                    else:
                        e = soft * 0.4
                        q.append((a * x * (1 - e), b * y * (1 - e), c * z * (1 - e)))
        s.hull(np.array(q) @ R.T + np.asarray(at, float), stuff)

    def rock(s, at, size, stuff="stone", turn=0.0, points=13):
        x, y, z = np.asarray(size, float) / 2
        n = s.n(points, 8, 6)
        i = np.arange(n) + 0.5
        a, b = np.arccos(1 - 2 * i / n), i * 2.39996 + s.w.uniform(0, 6)
        q = np.c_[np.sin(a) * np.cos(b) * x, np.cos(a) * y, np.sin(a) * np.sin(b) * z] * s.w.uniform(0.82, 1.12, (n, 1))
        s.hull(q @ ry(turn).T + np.asarray(at, float), stuff)

    def heap(s, rx_, rz_, high, stuff="earth", at=(0, 0, 0), sides=18, rows=5, rough=0.12, power=1.55, sink=0.1, flat=0.0, lean=(0.0, 0.0)):
        sides, rows = s.n(sides, max(7, sides // 2), 6), s.n(rows, max(2, rows // 2), 1)
        e = TAU * np.arange(sides) / sides
        x0, y0, z0 = at
        edge = 1 + rough * 1.6 * noise(np.c_[np.cos(e) * 1.4, 0 * e, np.sin(e) * 1.4], 0.9, s.seed)
        out = [np.c_[x0 + np.cos(e) * rx_ * edge * 1.02, np.full(sides, y0 - sink), z0 + np.sin(e) * rz_ * edge * 1.02]]
        for k in range(rows):
            t = k / rows
            w = (1 - t) * (1 - flat) + flat if flat else 1 - t
            y = high * (1 - (1 - t) ** power)
            swing = e + (0 if s.far else 0.5 * TAU / sides * (k % 2) + 0.12 * math.sin(k * 2.1 + s.seed))
            x, z = np.cos(swing) * rx_ * edge * w + lean[0] * t, np.sin(swing) * rz_ * edge * w + lean[1] * t
            q = np.c_[x, 0 * x + y, z]
            y = y + (0 if s.far else high * rough * 0.8) * noise(q, max(rx_, rz_) * 0.35, s.seed + 3) * (0.4 if k == 0 else 1)
            out.append(np.c_[x0 + x, y0 + np.maximum(y, -sink * 0.6), z0 + z])
        s.rings(out, stuff, False, (None, (x0 + lean[0], y0 + high * (1.0 if flat or s.far else 0.98), z0 + lean[1])))
        s.hill = at, rx_, rz_, high, rough, power, lean

    def strew(s, count, long=0.3, stuff="straw", low=0.0, wide=0.016):
        if not s.near:
            return
        (x0, y0, z0), a, b, c, rough, power, lean = s.hill
        for _ in range(count):
            q, e = low + (0.99 - low) * math.sqrt(s.w.random()), s.w.uniform(0, TAU)
            def on(q, e):
                q = abs(q)
                k = 1 + rough * 1.6 * noise([(math.cos(e) * 1.4, 0, math.sin(e) * 1.4)], 0.9, s.seed)[0]
                y = c * (1 - min(1, q) ** power)
                y += c * rough * 0.8 * noise([(math.cos(e) * a * k * q + lean[0] * (1 - q), y, math.sin(e) * b * k * q + lean[1] * (1 - q))], max(a, b) * 0.35, s.seed + 3)[0]
                return np.array([x0 + math.cos(e) * a * k * q + lean[0] * (1 - q), y0 + max(0, y) + 0.004, z0 + math.sin(e) * b * k * q + lean[1] * (1 - q)])
            h = s.w.uniform(0, TAU)
            size = long * s.w.uniform(0.5, 1.0)
            p = on(q, e)
            r = on(q + math.cos(h) * size / (a + b), e + math.sin(h) * size / (max(0.25, q) * (a + b)))
            d = unit(r - p) * size
            s.beam(p - d * 0.5, p + d * 0.5 + (0, s.w.uniform(0, 0.05), 0), wide, 0.007, stuff, wear=0)

    def sack(s, at=(0, 0, 0), wide=0.42, tall=0.66, turn=0.0, pose="stand", stuff="cloth", full=1.0, sides=12, rows=8, press=0.0, fall=None):
        fine = s.near and rows > 6
        sides = s.n(sides + sides % 2, 7, 5)
        e = TAU * np.arange(sides) / sides
        c, z_ = np.cos(e), np.sin(e)
        out, what = [], []
        side = np.where(np.arange(sides) % 2, 1.0, -1.0) * s.near
        phase = s.w.uniform(0, 6)
        with s.at(*at, turn=turn):
            if pose == "lie":
                body = 0.86 if s.near else 0.96
                stops = [0.0, 0.05, 0.2, 0.45, 0.68, 0.84, 0.93] if fine else [0.0, 0.14, 0.5, 0.82, 0.94] if s.near else [0.0, 0.2, 0.75, 1.0] if s.mid else [0.0, 0.5, 1.0]
                high = 0.5 * wide * full
                bow = s.w.uniform(-0.035, 0.035) * (not s.far)
                for k in stops:
                    a = np.interp(k, (0, 0.05, 0.2, 0.5, 0.7, 0.85, 0.93, 1.0), (0.9, 0.96, 1.0, 1.02, 0.98, 0.74, 0.34, 0.14))
                    b = np.interp(k, (0, 0.05, 0.2, 0.5, 0.7, 0.85, 0.93, 1.0), (0.1, 0.52, 0.96, 1.0, 0.95, 0.72, 0.42, 0.2))
                    x = np.sign(c) * np.abs(c) ** 0.62 * wide / 2 * a
                    y = high * (0.5 * b + 0.5 * b * np.sign(z_) * np.abs(z_) ** 0.62) + 0.03 * (1 - b) * (z_ > -0.3)
                    z = np.full(sides, (k * body - 0.5) * tall)
                    d = (0 if s.far else 1) * noise(np.c_[x + 3 * phase, y, z], 0.17, s.seed)
                    y = np.where(z_ > 0.2, y + d * 0.03 * b, y) - press * np.maximum(0, 1 - (2.4 * x / wide) ** 2) * b * np.where(z_ < 0, 1, 0.75)
                    z = z - (0.05 * np.maximum(0, np.abs(x) / wide * 2 - 0.55) if k == 0 else 0) + d * 0.012
                    if k > 0.6:
                        x, y = x * (1 + 0.1 * side * (k - 0.5)), y + side * 0.016 * (k > 0.8)
                    out.append(np.c_[x * (1 + 0.05 * d) + bow * 4 * k * (1 - k) * tall, y, z])
                if s.near:
                    mid = np.array([bow, high * 0.27, (body - 0.5) * tall])
                    for k, r, what_ in ((-0.02, 0.05, 0), (0.012, 0.046, 1), (0.065, 0.062, 2), (0.13, 0.064, 3)) if fine else ((0.0, 0.05, 0), (0.12, 0.066, 1)):
                        g = 1 + (0.13 * side + 0.12 * np.sin(e * 2 + phase)) * (what_ > 1)
                        out.append(np.c_[mid[0] + c * r * g * 1.15 + 0.03 * k * 8 * np.sin(phase), np.maximum(0.004, mid[1] + z_ * r * g * (0.85 - 2.2 * k) - 2.4 * k * mid[1] * (k > 0.05)), np.full(sides, mid[2] + k * tall * 0.95) + side * 0.012 * (what_ > 2)])
                what = [stuff] * len(out)
                if fine:
                    what[-4] = "rope"
            elif pose == "open":
                keys = [(0, 0.88), (0.12, 1.05), (0.4, 1.12), (0.7, 1.02), (0.86, 0.98), (0.93, 1.1), (1.0, 1.06)]
                for k in np.linspace(0, 1, s.n(rows, 4, 2) + 1):
                    a = np.interp(k, *zip(*keys))
                    x, z = c * wide / 2 * a * full, z_ * wide * 0.4 * a * full
                    y = np.full(sides, k * tall)
                    d = 1 + (0 if s.far else 0.2) * noise(np.c_[x, y, z], 0.19, s.seed)
                    out.append(np.c_[x * d, y, z * d])
                what = [stuff] * len(out)
            else:
                low = pose == "slump"
                top = tall * (0.74 if low else 0.79)
                if fine:
                    keys = [(0, 0.98), (0.06, 1.07), (0.24, 1.13), (0.46, 1.1), (0.66, 0.98), (0.83, 0.72), (0.95, 0.34)]
                elif s.near:
                    keys = [(0, 0.95), (0.12, 1.1), (0.45, 1.1), (0.75, 0.86), (0.95, 0.34)]
                else:
                    keys = [(0, 0.95), (0.3, 1.12), (0.72, 0.9), (0.98, 0.22), (1.2, 0.4)] if s.mid else [(0, 1.1), (0.4, 1.16), (1.22, 0.4)]
                fall = (0.3 if low else 0.08) if fall is None else fall
                way = 0.35 if low else 2.5
                push = np.cos(e - way)
                for k, a in keys:
                    x, z = c * wide / 2 * a * full, z_ * wide * 0.4 * a * full
                    d = 0 if s.far else noise(np.c_[x + 3 * phase, np.full(sides, k * tall), z], 0.2, s.seed)
                    y = np.full(sides, k * top) - (0.22 if low else 0.17) * wide * np.maximum(0, push + 0.3) * np.sin(math.pi * min(1, k * 1.02)) ** 0.8 * (k > 0) * (not s.far)
                    if s.near and k == keys[1][0]:
                        ear = np.isin(np.arange(sides), (0, sides // 2))
                        x, y = x + np.where(ear, np.sign(c) * 0.034, 0), np.where(ear, 0.026, y)
                    g = 1 + 0.13 * d + 0.07 * push * math.sin(math.pi * min(1, k)) * (not s.far) + side * (0.0, 0.05, 0.14)[(k > 0.6) + (k > 0.8)]
                    out.append(np.c_[x * g + fall * k ** 1.6 * tall, y, z * g + 0.02 * np.sin(phase) * k])
                if s.near:
                    mid = np.array([fall * tall, top, 0.02 * math.sin(phase)])
                    lean = np.array([math.cos(way), 0, -math.sin(way) * 0.6])
                    for k, r, q in ((0.0, 0.05, 0), (0.024, 0.046, 1), (0.075, 0.066, 2), (0.125, 0.082, 3)) if fine else ((0.01, 0.05, 0), (0.12, 0.078, 1)):
                        g = 1 + (0.19 * side + 0.12 * np.sin(e * 2 + phase)) * (q > 1)
                        t = min(1.0, k / 0.125)
                        up = np.array([0, 1, 0]) * math.cos(1.25 * t) + lean * math.sin(1.25 * t)
                        flat = np.array([1.0, 0, 0]) - up * up[0]
                        flat = flat / np.linalg.norm(flat)
                        other = np.cross(flat, up)
                        spot = mid + np.array([0, 1, 0]) * k * (1 - 0.35 * t) + lean * k * 0.75 * t
                        out.append(spot + np.outer(c * r * g, flat) - np.outer(z_ * r * g * (1 - 0.35 * t), other))
                what = [stuff] * len(out)
                if fine:
                    what[-4] = "rope"
            s.stack(out, what, None, (None, out[-2].mean(0) * 0.55 + out[-3].mean(0) * 0.45 if fine else out[-1].mean(0) * 0.5 + out[-2].mean(0) * 0.5 if s.near and pose != "open" else None))

    def hoop(s, r, y, wide=0.035, thick=0.008, sides=14, stuff="iron", at=(0, 0, 0), axis=(0, 1, 0), deep=0.02):
        if s.level < NEAR:
            return
        axis = unit(axis)
        u = unit(np.cross(axis, (0, 0, 1) if abs(axis[2]) < 0.9 else (1, 0, 0)))
        v = np.cross(u, axis)
        e = TAU * np.arange(sides) / sides
        lap = int(s.w.integers(0, sides))
        rows = []
        for i, a in enumerate(e):
            d = u * math.cos(a) + v * math.sin(a)
            c = np.asarray(at, float) + axis * (y + s.j(0.04) * wide)
            t = thick * (1.8 if i == lap else 1.35 if i == (lap + 1) % sides else 1.0)
            w = wide * (1.12 if i == lap else 1.0)
            rows.append([c + d * (r - deep) - axis * w / 2, c + d * (r + t) - axis * w * 0.42, c + d * (r + t) + axis * w * 0.42, c + d * (r - deep) + axis * w / 2])
        s.rings(rows, stuff, True)

    def coop(s, rows, sides, at=(0, 0, 0), axis=(0, 1, 0), turn=0.0, foot="timber", joint=0.0036, wide=None, squash=1.0):
        axis = unit(axis)
        u = unit(np.cross(axis, (0, 0, 1) if abs(axis[2]) < 0.9 else (1, 0, 0)))
        v = np.cross(u, axis)
        n = sides
        wide = 1 + s.w.uniform(-0.2, 0.2, n) * (not s.far) if wide is None else np.asarray(wide, float)
        e = turn + TAU * np.cumsum(np.r_[0, wide]) / wide.sum()
        off = np.where(np.arange(n) % 2, 1.0, -1.0) * joint * s.w.uniform(0.8, 1.4, n)
        pts, rings, base = [], [], 0
        for r, y, split, stuff, what in rows:
            r, y = np.broadcast_to(np.asarray(r, float), (n,)).copy(), np.broadcast_to(np.asarray(y, float), (n,)).copy()
            split = np.broadcast_to(np.asarray(split, bool), (n,))
            r2, y2 = r.copy(), y.copy()
            if what == "stave":
                r, r2 = r + off, r2 + off
            if what == "hoop":
                k = int(s.w.integers(0, n))
                d = np.zeros(n)
                d[k], d[(k + 1) % n] = 0.011, 0.006
                r = r2 = r + d + s.w.uniform(-0.002, 0.002, n)
                y = y2 = y + s.w.uniform(-0.002, 0.002, n)
            start, stop = np.zeros(n, int), np.zeros(n, int)
            for i in range(n):
                start[i] = base
                pts.append((e[i], r[i], y[i]))
                base += 1
                if split[(i + 1) % n]:
                    stop[i] = base
                    pts.append((e[i + 1], r2[i], y2[i]))
                    base += 1
            for i in range(n):
                if not split[(i + 1) % n]:
                    stop[i] = start[(i + 1) % n]
            rings.append((start, stop, stuff))
        q = np.array(pts)
        p = np.asarray(at, float) + np.outer(q[:, 2], axis) + np.outer(np.cos(q[:, 0]) * q[:, 1], u) + np.outer(np.sin(q[:, 0]) * q[:, 1] * squash, v)
        f, g = [], []
        def add(stuff, *t):
            if len(set(t)) == 3:
                f.append(t)
                g.append(stuff)
        for (a0, a1, stuff), (b0, b1, _) in zip(rings, rings[1:]):
            for i in range(n):
                j = (i + 1) % n
                add(stuff, a0[i], a1[i], b1[i])
                add(stuff, a0[i], b1[i], b0[i])
                add(stuff, a1[i], a0[j], b0[j])
                add(stuff, a1[i], b0[j], b1[i])
        for (start, stop, stuff), flip in ((rings[0], True), (rings[-1], False)):
            loop = [q for i in range(n) for q in ((start[i], stop[i]) if stop[i] != start[(i + 1) % n] else (start[i],))]
            for i in range(1, len(loop) - 1):
                t = (loop[0], loop[i], loop[i + 1])
                add(foot if flip else stuff, *(t[::-1] if flip else t))
        s.mesh(p, f, g)
        return e

    def bands(s, y, count, wall, proud=0.018, pitch=0.031, stuff="bark", up=1):
        rows = []
        for k in range(count):
            w = pitch * s.w.uniform(0.85, 1.15)
            rows.append((wall(y + up * w * 0.5) + proud * s.w.uniform(0.85, 1.12), y + up * w * 0.5, False, stuff, "hoop"))
            y += up * w
            if k < count - 1:
                rows.append((wall(y) + proud * 0.12, y, False, stuff, ""))
        return rows, y

    def barrel(s, at=(0, 0, 0), r=0.3, high=0.86, axis=(0, 1, 0), lid=True, hoops=4, sides=14, stuff="timber", fill=None, turn=0.0):
        end, chime = 0.83 * r, 0.045
        wall = lambda y: end + (r - end) * math.sin(math.pi * min(1, max(0, y / high))) ** 0.9
        if s.far:
            s.lathe([(end, 0), (r, 0.5 * high), (end, high)], sides, stuff, at, axis, turn=turn)
            return
        inner = [(end - 0.026, high, False, stuff, "")]
        if lid:
            inner += [(end - 0.03, high - chime, False, stuff, "")]
        elif fill:
            inner += [(end - 0.016, high * 0.86, False, fill, "")]
        else:
            inner += [(end - 0.022, high * 0.25, False, stuff, "")]
        if s.mid:
            n = max(6, sides // 2 + 1)
            g = max(2, hoops - 1) * 0.031 + 0.02
            rows = [(end, 0, False, stuff, ""), (wall(g / 2) + 0.018, g / 2, False, stuff, ""), (wall(g), g, False, stuff, ""), (r, high / 2, False, stuff, ""), (wall(g), high - g, False, stuff, ""), (wall(g / 2) + 0.018, high - g / 2, False, stuff, ""), (end, high, False, stuff, "")]
            s.coop(rows + (inner if not lid else []), n, at, axis, turn, stuff)
            return
        n = max(9, sides - 2)
        count = max(2, hoops - 1)
        a, ya = s.bands(0.016, count, wall)
        b, yb = s.bands(high - 0.018, count, wall, up=-1)
        rough = lambda: s.w.uniform(-0.006, 0.006, n)
        rows = [(end - 0.03, chime * 0.6, False, stuff, ""), (end - 0.024, 0.0, False, stuff, ""), (end, np.maximum(0, rough()), False, stuff, ""), (wall(0.016) + 0.002, 0.016, False, "bark", "")]
        if not lid:
            rows = [(end, 0, False, stuff, ""), (wall(0.016) + 0.002, 0.016, False, "bark", "")]
        rows += a + [(wall(ya + 0.012), ya + 0.012, False, stuff, ""), (r, high * 0.5, True, stuff, "stave"), (wall(yb - 0.012), yb - 0.012, False, "bark", "")] + b[::-1]
        rows += [(wall(high - 0.016) + 0.002, high - 0.018, False, stuff, ""), (end, high + rough(), False, stuff, "")] + inner
        s.coop(rows, n, at, axis, turn, stuff)

    def vat(s, low, top, high, sides=10, hoops=((0.02, 2), (0.68, 2)), proud=0.016, thick=0.019, fill=None, level=0.8, tall=(), lift=0.058, stuff="timber", at=(0, 0, 0), turn=0.0, wide=None, pitch=0.027, base=0.0, lumps=0.0):
        wall = lambda y: low + (top - low) * y / high
        inside = [(wall(high * level) - thick, high * level, False, fill, "")] if fill else [(low - thick * 0.6, 0.035, False, stuff, "")]
        if lumps and s.near:
            odd = np.where(np.arange(sides) % 2, 1.0, -1.0)
            inside += [(top * (0.66 + 0.1 * odd), high * level + lumps * (0.75 + 0.45 * odd), False, fill, ""), (top * (0.3 - 0.09 * odd), high * level + lumps * (1.2 - 0.45 * odd), False, fill, "")]
        if s.far:
            s.lathe([(low, 0), (top, high)], sides, stuff, at, turn=turn)
            return
        if s.mid:
            n = max(6, sides // 2 + 2)
            rows = [(low, 0, False, stuff, "")]
            for t, count in hoops:
                y, w = max(t * high, 0.002), count * pitch
                rows += [(wall(y + w / 2) + proud, y + w / 2, False, stuff, ""), (wall(y + w), y + w, False, stuff, "")]
            s.coop(rows + [(top, high, False, stuff, ""), (top - thick, high, False, stuff, "")] + inside, n, at, (0, 1, 0), turn, stuff)
            return
        n = sides
        rows = [(low - thick - 0.004, base, False, stuff, ""), (low - thick, 0, False, stuff, "")] if base else []
        rows += [(low, 0, False, "bark", "")]
        for i, (t, count) in enumerate(hoops):
            y = t * high
            if i:
                rows += [(wall(y - 0.008), y - 0.008, True, "bark", "stave")]
            a, y = s.bands(max(y, 0.006), count, wall, proud, pitch)
            rows += a
            if i + 1 < len(hoops):
                rows += [(wall(y + 0.006), y + 0.006, False, stuff, "")]
        up = np.zeros(n)
        up[list(tall)] = lift
        cut = np.array([up[i] != up[i - 1] for i in range(n)])
        rough = s.w.uniform(-0.005, 0.003, n) * (up == 0)
        rows += [(wall(y + 0.004), y + 0.004, False, stuff, "")]
        rows += [(wall(high) + 0.001, high + up + rough, cut, stuff, ""), (wall(high) - thick, high + up + rough, cut, stuff, "")]
        return s.coop(rows + inside, n, at, (0, 1, 0), turn, stuff, wide=wide)

    def carve(s, points):
        m, stuff = s.parts[-1]
        h = Manifold.hull_points((np.asarray(points, float) @ s.M.T + s.o).astype(np.float32)).as_original()
        s.parts[-1] = (m - h, {**stuff, h.original_id(): "timber"})

    def bucket(s, at=(0, 0, 0), r=0.15, high=0.27, fill=None, stuff="timber", bail=True, turn=0.0):
        with s.at(*at, turn=turn):
            wide = np.array([1.06, 0.84, 0.93, 0.8, 0.87, 1.06, 1.19, 1.07, 1.18]) * 40
            tall = (0, 5) if bail else ()
            s.vat(r * 0.8, r, high, 9, ((0.02, 2), (0.66, 2)), fill=fill, tall=tall, stuff=stuff, turn=-math.radians(21.2), wide=wide)
            if bail and s.near:
                e = r + 0.012
                s.cord([(e, high + 0.034, 0.004), (r * 0.66, high + 0.04, r * 0.42), (r * 0.22, high + 0.0165, r * 1.0), (-r * 0.44, high + 0.018, r * 0.92), (-r * 0.96, high + 0.036, -0.002)], 0.0105, "rope", 0.0)

    def stack(s, rows, stuffs, amp=None, poles=(None, None)):
        n = len(rows[0])
        p = np.concatenate(rows)
        amp = np.zeros((len(rows), n)) if amp is None else np.asarray(amp, float)
        i = np.arange(n)
        j = (i + 1) % n
        f, g = [], []
        for k in range(len(rows) - 1):
            a, b = k * n, (k + 1) * n
            first = amp[k, i] + amp[k + 1, j] <= amp[k, j] + amp[k + 1, i] + (1e-9 if k % 2 else -1e-9)
            f += [np.where(first[:, None], np.c_[a + i, a + j, b + j], np.c_[a + i, a + j, b + i]), np.where(first[:, None], np.c_[a + i, b + j, b + i], np.c_[a + j, b + j, b + i])]
            g += [stuffs[k]] * (2 * n)
        for end, base in ((0, 0), (1, (len(rows) - 1) * n)):
            if poles[end] is None:
                e = np.arange(1, n - 1)
                cap = np.c_[np.full(n - 2, base), base + e, base + e + 1]
            else:
                p = np.r_[p, np.asarray(poles[end], float).reshape(1, 3)]
                cap = np.c_[np.full(n, len(p) - 1), base + i, base + j]
            f.append(cap[:, ::-1] if end == 0 else cap)
            g += [stuffs[0 if end == 0 else -1]] * len(cap)
        s.mesh(p, np.concatenate(f), g)

    def weave(s, ring, ups, deep=0.012, rim=0.02, inside=(), stuff="wicker", n=14, pole=None, step=0, groove=False):
        e = TAU * np.arange(n) / n
        rows, amp, what = [], [], []
        def lay(t, push, high=None, stuff_=stuff):
            q = ring(t, e)
            out = np.roll(q, -1, 0) - np.roll(q, 1, 0)
            out = np.c_[out[:, 2], 0 * e, -out[:, 0]]
            out = out / np.linalg.norm(out, axis=1)[:, None]
            out *= np.sign(np.einsum("ij,ij->", out, q - q.mean(0)))
            push = np.broadcast_to(np.asarray(push, float), (n,))
            q = q + out * push[:, None]
            if high is not None:
                q[:, 1] = q[:, 1] + high
            rows.append(q)
            amp.append(push)
            what.append(stuff_)
        odd = np.where(np.arange(n) % 2, 1.0, -1.0)
        for k, t in enumerate(ups):
            if groove and k % 2 == 0:
                lay(t, -deep)
                continue
            if groove:
                lay(t, odd * (-1) ** (k // 2) * deep * 1.05 + 0.15 * deep)
                continue
            lay(t, odd * (-1) ** (k + step) * deep * (1 if 0 < k < len(ups) - 1 else 0.4) - 0.5 * deep * (k == len(ups) - 1) + (s.w.uniform(-0.002, 0.002, n) if s.near else 0))
        if rim and s.near:
            lay(1.0, rim * 0.9 + 0.3 * rim * odd, -rim * 1.25)
            lay(1.0, rim * 0.95 - 0.3 * rim * odd, rim * 0.35)
            lay(1.0, -rim * 0.45, rim * 0.75 + 0.22 * rim * odd)
        elif rim:
            lay(1.0, rim * 0.5, 0.0)
        for t, push, high, q, lump in inside:
            lay(t, push - odd * lump, high + odd * lump, q)
        s.stack(rows, what, amp, (None, pole))
        return rows

    def basket(s, at=(0, 0, 0), r=0.24, high=0.3, fill=None, flare=1.1, turn=0.0, sides=12, ears=True, stuff="wicker", rim=True):
        with s.at(*at, turn=turn):
            low = r / flare
            if s.far:
                s.lathe([(low, 0), (r, high)] + [(r * 0.45, high + 0.24 * r)] * bool(fill), sides, stuff)
            else:
                skew = s.r.uniform(-0.02, 0.02, 2)
                belly = 0.05 * r if high > 0.4 * r else 0.0
                def ring(t, e):
                    q = low + (r - low) * t + belly * math.sin(math.pi * min(1.0, t * 0.95) ** 0.8)
                    return np.c_[np.cos(e) * q * 1.02 + skew[0] * t, np.full(len(e), high * t) + 0.012 * t * np.cos(e - 1), np.sin(e) * q * 0.95 + skew[1] * t]
                rich = sides > 9 and rim
                n = s.n(14 if rich else 10, 8)
                step = (0.22 if rich else 0.32) * TAU * r / n
                ups = np.linspace(0, 1 - (0.14 * 0.3 / high if rim else 0), (min(11, max(3, round(high / step))) if s.near else max(2, min(5, int(high / 0.08)))) + 1)
                hold = [(0.12, -0.02, 0.0, stuff, 0.0)]
                if fill:
                    hold = [(0.86, -0.024, 0.0, fill, 0.0)]
                    if s.near and not rich:
                        hold += [(1.0, -0.42 * r, 0.1 * r, fill, 0.09 * r)]
                s.weave(ring, ups, 0.0095 if s.near else 0.008, 0.019 if rim else 0.0, hold, stuff, n, (skew[0], high + 0.2 * r, skew[1]) if fill and s.near and not rich else None)
                if fill and s.near and rich:
                    for a, q, g in ((0.7, 0.45, 0.47), (0.7 + math.pi, 0.44, 0.42)):
                        with s.at(skew[0] + math.cos(a) * q * r, high * 0.86 - 0.01, skew[1] + math.sin(a) * q * r * 0.93, tilt=s.w.uniform(-0.12, 0.12), roll=s.w.uniform(-0.12, 0.12)):
                            s.lathe([(g * r, 0), (g * r * 0.76, r * 0.27), (0, r * 0.4)], 10, fill, wobble=0.07)
                if ears and s.near:
                    for e in (0, math.pi):
                        b = np.linspace(-0.36, 0.36, 5)
                        h = np.array([-0.034, 0.03, 0.052, 0.033, -0.034]) * r / 0.25
                        s.tube(np.c_[np.cos(e + b) * r * 1.04 + (skew[0] + 0.03 * np.sign(math.cos(e)) * (h > 0)), high + 0.012 * math.cos(e - 1) + h, np.sin(e + b) * r * 0.98 + skew[1]], 0.015, 3, stuff)
            if fill and s.mid:
                s.heap(r * 0.86, r * 0.82, r * 0.3, fill, (0, high * 0.92, 0), 9, 2, 0.12, sink=high * 0.1)

    def wheel(s, at=(0, 0, 0), r=0.6, wide=0.075, axis=(1, 0, 0), spokes=10, turn=0.0, tyre=True, sides=20, miss=(), hub=0.3):
        axis = unit(axis)
        u = unit(np.cross(axis, (0, 1, 0) if abs(axis[1]) < 0.9 else (0, 0, 1)))
        v = np.cross(axis, u)
        c = np.asarray(at, float)
        sides = s.n(sides, 12, 8)
        e = turn + TAU * np.arange(sides) / sides
        if s.far:
            s.rings([[c + (u * math.cos(a) + v * math.sin(a)) * r + axis * k for a in e] for k in (-wide / 2, wide / 2)], "timber")
            return
        deep = 0.13 * r
        rows = []
        for a in e:
            d = u * math.cos(a) + v * math.sin(a)
            rows.append([c + d * (r - deep) - axis * wide / 2, c + d * (r - 0.006) - axis * wide / 2, c + d * (r - 0.006) + axis * wide / 2, c + d * (r - deep) + axis * wide / 2])
        s.rings(rows, "timber", True)
        if tyre and s.near:
            rows = [[c + d * q + axis * z for q, z in ((r - 0.02, -wide * 0.42), (r + 0.006, -wide * 0.42), (r + 0.006, wide * 0.42), (r - 0.02, wide * 0.42))] for d in (u * math.cos(a) + v * math.sin(a) for a in e)]
            s.rings(rows, "iron", True)
        h = hub * r
        s.lathe([(h * 0.34, -h * 0.62), (h * 0.54, 0.0), (h * 0.34, h * 0.62)] if not tyre else [(h * 0.34, -h * 0.62), (h * 0.52, -h * 0.2), (h * 0.52, h * 0.2), (h * 0.34, h * 0.62)], 10 if tyre else 7, "timber", c, axis)
        for k in range(spokes):
            if k in miss:
                continue
            a = turn + TAU * (k + 0.5) / spokes
            d = u * math.cos(a) + v * math.sin(a)
            s.beam(c + d * h * 0.3, c + d * (r - deep * 0.7), 0.055 * r / 0.6, 0.042 * r / 0.6, "timber", axis, 0.6)

    def ladder(s, a, b, wide=0.42, rung=0.29, r=0.034, side=None, out=(0, 0, 1), miss=()):
        a, b = np.asarray(a, float), np.asarray(b, float)
        d = unit(b - a)
        x = unit(np.cross(out, d)) if side is None else unit(side)
        long = np.linalg.norm(b - a)
        for e in (-1, 1):
            s.pole(a + x * e * wide / 2, b + x * e * wide / 2 * 0.88, r, r * 0.86, "timber", 0.006, 6)
        n = int((long - 0.2) / rung)
        for k in range(n if not s.far else 0):
            if k in miss or (s.mid and k % 2):
                continue
            c = a + d * (0.25 + k * rung + s.j(0.015))
            w = wide / 2 * (1 - 0.12 * k / max(1, n)) + 0.02
            s.beam(c - x * w, c + x * w, 0.035, 0.03, "timber", d, 1.2)

    def rope(s, a, b, sag=0.0, r=0.012, parts=6):
        t = np.linspace(0, 1, s.n(parts, max(2, parts // 2), 1) + 1)
        a, b = np.asarray(a, float), np.asarray(b, float)
        s.tube(a + np.outer(t, b - a) - np.outer(4 * sag * t * (1 - t), (0, 1, 0)), r if not s.far else r * 1.3, 5 if s.near else 3, "rope")

    def cord(s, points, r=0.011, stuff="rope", twist=0.5, ends=0.75, sides=3):
        if not s.near:
            s.tube(points, r, 4, stuff)
            return
        p, t, fr = s.path(points)
        rows = []
        for k, (c, (u, v)) in enumerate(zip(p, fr)):
            q = r * (ends if k in (0, len(p) - 1) else 1.0) * 1.12
            rows.append([c + (u * math.cos(a) + v * math.sin(a)) * q for a in TAU * np.arange(sides) / sides + twist * k])
        s.rings(rows, stuff)

    def coil(s, at=(0, 0, 0), r=0.2, turns=3, thick=0.022, stuff="rope"):
        rope = min(thick, 0.0135) if thick > 0.0135 else thick
        turns = turns + 2
        gap = rope * 2.35
        low = (turns + 1) // 2
        if s.level < NEAR:
            n = s.n(8, 8, 6)
            q = [(r + rope, 0), (r + rope * 0.6, gap * 2.0)]
            if s.mid:
                q += [(r - gap * low, gap * 2.0), (r - gap * low, gap * 0.4)]
            s.lathe(q, n * 2 if s.mid else 12, stuff, at)
            if s.mid:
                s.tube(np.asarray(at, float) + [(r * 0.72, rope, r * 0.72), (r * 1.25, rope, r * 0.55), (r * 1.5, rope, r * 0.8)], rope, 3, stuff)
            return
        x, y, z = at
        per = 10
        pts = []
        wild = s.w.uniform(0, 6, 3)
        total = turns * per
        for k in range(total + 1):
            g = k / per
            a = TAU * g + 0.8
            if g <= low - 0.35:
                q, h = r - gap * g, rope
            else:
                m = g - (low - 0.35)
                climb = min(1.0, m / 0.35)
                q, h = r - gap * (low - 0.35) + gap * 1.02 * max(0, m - 0.35) + gap * 0.4 * climb, rope + gap * 0.98 * climb
            cx, cz = 0.0, 0.0
            last = g - (turns - 1.05)
            if last > 0:
                h += gap * 0.98 * min(1, last / 0.2)
                w = math.sin(math.pi * min(1, last / 1.05))
                cx, cz = -0.32 * r * w, 0.12 * r * w
                q -= gap * 1.2 * min(1, last / 0.2)
            q *= 1 + 0.045 * math.sin(2 * a + wild[0]) + 0.02 * math.sin(3 * a + wild[1])
            pts.append((x + math.cos(a) * q + cx, y + h, z + math.sin(a) * q + cz))
        d = unit(np.subtract(pts[-1], pts[-2]) * (1, 0, 1))
        out = unit(np.subtract(pts[-1], at) * (1, 0, 1))
        end = np.array(pts[-1])
        for u, w, h in ((0.055, 0.04, 0.6), (0.12, 0.1, 0.25), (0.2, 0.13, 0.0), (0.29, 0.1, 0.0)):
            q = end + (d * u + out * w) * r / 0.23
            q[1] = y + rope + h * (end[1] - y - rope)
            pts.append(tuple(q))
        s.cord(pts, rope, stuff, 0.42, 0.75, 4)

    def lash(s, at, r=0.06, axis=(0, 1, 0), wide=0.08, sides=6):
        if not s.near:
            return
        axis = unit(axis)
        u = unit(np.cross(axis, (0, 0, 1) if abs(axis[2]) < 0.9 else (1, 0, 0)))
        v = np.cross(u, axis)
        turns = 4 if sides > 5 else 2
        e = TAU * np.arange(sides) / sides
        way = s.w.uniform(0, 6)
        c = np.asarray(at, float)
        rows = []
        for k in range(2 * turns - 1):
            q = r * (0.98 if k % 2 else 1.22) * (1 + s.w.uniform(-0.05, 0.05))
            y = wide * (k / (2 * turns - 2) - 0.5) + wide * 0.26 * np.cos(e - way) + (wide * 0.07 * np.sin(e * 2 + k) if k % 2 == 0 and sides > 5 else 0)
            rows.append(c + np.outer(y, axis) + np.outer(np.cos(e) * q, u) + np.outer(np.sin(e) * q, v))
        s.rings(rows, "rope")
        if sides > 5:
            d = u * math.cos(way + 2) + v * math.sin(way + 2)
            g = np.cross(axis, d)
            low = np.array([0, -1.0, 0]) if abs(axis[1]) < 0.7 else -axis * np.sign(axis[1])
            b = c + d * r * 1.1 + low * wide * 0.2
            s.cord([b, b + d * 0.022 + g * 0.02 + low * 0.03, b + d * 0.014 + g * 0.034 + low * 0.1], 0.0085)

    def tuft(s, at, count, spread, long=0.22, stuff="straw", up=0.35):
        if not s.near:
            return
        for _ in range(count):
            p = np.asarray(at, float) + s.w.uniform(-1, 1, 3) * np.asarray(spread, float)
            d = s.w.uniform(-1, 1, 3) * (1, up, 1)
            s.beam(p - d * long * 0.4, p + d * long * 0.6, 0.016, 0.007, stuff, wear=0)

    def done(s):
        assert s.parts, s.name
        owner = {}
        for m, stuff in s.parts:
            owner.update({k: STUFF.index(q) for k, q in stuff.items()})
        whole = Manifold.batch_boolean([m for m, _ in s.parts], m3.OpType.Add)
        if s.level:
            whole = whole.simplify(0.0008)
        g = whole.to_mesh64()
        p, f = np.asarray(g.vert_properties)[:, :3], np.asarray(g.tri_verts).astype(np.int32)
        stuff = np.zeros(len(f), np.uint8)
        for a, b, o in zip(g.run_index, list(g.run_index)[1:], g.run_original_id):
            stuff[int(a) // 3:int(b) // 3] = owner[int(o)]
        return dict(solid=whole, p=p, f=f, stuff=stuff, low=float(p[:, 1].min()), box=(p.min(0), p.max(0)))


def make(name, variant, level):
    k = Kit(name, variant, level)
    SHAPES[name]["make"](k, variant)
    return k.done()

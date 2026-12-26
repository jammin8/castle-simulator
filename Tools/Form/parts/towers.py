from world import *
from contextlib import contextmanager
import importlib
import wear

TAU = 2 * math.pi
STONE = dict(side="wall_face", top="wall_top", bottom="wall_face")
HOLLOW = dict(side="wall_face", top="paving", bottom="wall_face")
STAIRS = dict(side="wall_face", top="step", bottom="wall_face")
OPEN = dict(side="opening", top="opening", bottom="opening")
DRESSED = dict(side="dressed", top="dressed", bottom="dressed")
CROWN = 0.30
RISE = 0.195
PARAPET = 0.55
BREAST = 1.02
MERLON = 2.1
LEAF = 0.09


BANDS = {
    "chamfer": ((-0.13, 0.0), (-0.11, 0.06), (0.03, 0.06), (0.12, 0.0)),
    "roll": ((-0.12, 0.0), (-0.09, 0.075), (0.0, 0.12), (0.08, 0.075), (0.11, 0.0)),
    "weather": ((-0.15, 0.0), (-0.13, 0.13), (0.0, 0.135), (0.27, 0.0)),
    "hollow": ((-0.22, 0.0), (-0.05, 0.1), (0.06, 0.115), (0.1, 0.0)),
    "flat": ((-0.17, 0.0), (-0.155, 0.045), (0.13, 0.05), (0.15, 0.0)),
}
BELTS = {0: ("roll",), 2: ("hollow",), 4: ("weather",), 5: ("chamfer",), 6: ("flat",), 9: ("chamfer",), 12: ("roll", "flat"), 13: ("hollow", "weather")}
CORNICE = {
    0: ((-0.34, 0.0), (-0.3, 0.05), (-0.2, 0.09), (-0.1, 0.09)),
    2: ((-0.42, 0.0), (-0.34, 0.09), (-0.16, 0.09)),
    3: ((-0.5, 0.0), (-0.21, 0.13), (-0.12, 0.13)),
    6: ((-0.36, 0.0), (-0.34, 0.06), (-0.12, 0.06)),
    7: ((-0.56, 0.0), (-0.53, 0.06), (-0.35, 0.065), (-0.32, 0.13), (-0.14, 0.13)),
    8: ((-0.3, 0.0),),
    9: ((-0.36, 0.0), (-0.3, 0.07), (-0.22, 0.1), (-0.13, 0.065)),
    15: ((-0.62, 0.0), (-0.44, 0.1), (-0.3, 0.1), (-0.26, 0.04)),
}
SPOUTS = {0: "stub", 1: "trough", 2: "barrel", 3: "box", 4: "lead", 5: "stub", 6: "trough", 7: "barrel", 8: "stub", 9: "box", 11: "lead", 12: "barrel", 13: "box", 14: "trough", 15: "barrel"}
GUTTERS = {0: "box", 1: "barrel", 2: "stub", 3: "trough", 4: "lead", 5: "barrel", 7: "box", 8: "trough", 9: "stub", 10: "lead"}
RELICS = {0: ("door", (1, 2)), 1: ("hanging", (3, 2, 1)), 2: ("sockets", (1,)), 6: ("skin", (1, 3)), 11: ("arch", (1, 2)), 13: ("corbels", (2,)), 4: ("groove", (2, 1)), 5: ("press", (2,)), 9: ("crenels", (4,))}
FRAMED = {1: 0.012, 5: 0.016, 12: 0.013, 13: 0.018}


def curtain():
    return importlib.import_module("parts.curtain")


def deg(a):
    return math.radians(a)


def shut(points, faces):
    p, f = np.asarray(points, float), np.asarray(faces, np.uint64)
    m = Manifold(m3.Mesh64(p, f))
    if m.volume() < 0:
        m = Manifold(m3.Mesh64(p, f[:, ::-1].copy()))
    return m


def skin(rings):
    r = np.asarray(rings, float)
    x, z = r[0][:, 0], r[0][:, 2]
    if np.sum(x * np.roll(z, -1) - np.roll(x, -1) * z) < 0:
        r = r[:, ::-1]
    k, n = r.shape[:2]
    i = np.arange(n)
    j = (i + 1) % n
    odd = (i % 2 == 1)[:, None]
    faces = []
    for a in range(k - 1):
        p, q = a * n, (a + 1) * n
        flip = odd if a % 2 else ~odd
        faces.append(np.where(flip, np.c_[p + i, p + j, q + j], np.c_[p + i, p + j, q + i]))
        faces.append(np.where(flip, np.c_[p + i, q + j, q + i], np.c_[p + j, q + j, q + i]))
    faces.append(np.array(fan(r[0][:, [0, 2]]))[:, ::-1])
    faces.append(np.array(fan(r[-1][:, [0, 2]])) + (k - 1) * n)
    return shut(r.reshape(-1, 3), np.concatenate(faces))


def mantle(rings, turns):
    start = np.cumsum([0] + [len(r) for r in rings])
    faces = [np.array(fan(np.asarray(rings[0])[:, [0, 2]]))[:, ::-1]]
    for k in range(len(rings) - 1):
        a, b, n, m = start[k], start[k + 1], len(rings[k]), len(rings[k + 1])
        u, v = np.r_[turns[k], turns[k][0] + 360], np.r_[turns[k + 1], turns[k + 1][0] + 360]
        i = j = 0
        rows = []
        if n == m:
            g = np.arange(n)
            h, (A, B) = (g + 1) % n, (np.asarray(rings[k]), np.asarray(rings[k + 1]))
            one, two = np.linalg.norm(A[g] - B[h], axis=1), np.linalg.norm(A[h] - B[g], axis=1)
            odd = np.where(np.abs(one - two) < 0.05 * (one + two), (g + k) % 2 == 1, one < two)[:, None]
            rows += list(np.where(odd, np.c_[a + g, a + h, b + h], np.c_[a + g, a + h, b + g])) + list(np.where(odd, np.c_[a + g, b + h, b + g], np.c_[a + h, b + h, b + g]))
            i = j = n
        while i < n or j < m:
            if j == m or (i < n and (u[i + 1] + 0.6 * u[i] - v[j + 1] - 0.6 * v[j]) < (1e-6 if (i + k) % 2 else -1e-6)):
                rows.append((a + i, a + (i + 1) % n, b + j % m))
                i += 1
            else:
                rows.append((a + i % n, b + (j + 1) % m, b + j))
                j += 1
        faces.append(np.array(rows))
    faces.append(np.array(fan(np.asarray(rings[-1])[:, [0, 2]])) + start[-2])
    return shut(np.concatenate(rings), np.concatenate(faces))


def stick(line, side, wide, low, high, r, step=None, rough=0.006):
    line = [np.asarray(q, float) for q in line]
    side = np.asarray(side, float)
    rings = []
    for a, b in zip(line, line[1:]):
        n = max(1, int(round(np.linalg.norm(b - a) / (step or 3.2 * min(wide, high - low)))))
        for i in range(n + (b is line[-1])):
            q = a + (b - a) * min(1.0, (i + (r.uniform(-0.12, 0.12) if 0 < i < n else 0)) / n)
            rings.append([q + side * s * (wide / 2 + r.uniform(-rough, rough)) + np.array([0, v + r.uniform(-rough, rough), 0]) for s, v in ((-1, low), (1, low), (1, high), (-1, high))])
    return sweep(rings, [[(-1, 0), (1, 0), (1, 1), (-1, 1)]] * len(rings))


def sweep(rings, flat, loop=False):
    r, q = np.asarray(rings, float), np.asarray(flat, float)
    x, y = q[0][:, 0], q[0][:, 1]
    if np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y) < 0:
        r, q = r[:, ::-1], q[:, ::-1]
    k, n = r.shape[:2]
    i = np.arange(n)
    j = (i + 1) % n
    faces = []
    for a in range(k - (not loop)):
        p, e = a * n, (a + 1) % k * n
        faces += [np.c_[p + i, p + j, e + j], np.c_[p + i, e + j, e + i]]
    if not loop:
        faces += [np.array(fan(q[0]))[:, ::-1], np.array(fan(q[-1])) + (k - 1) * n]
    return shut(r.reshape(-1, 3), np.concatenate(faces))


def swept(w, name, points, wide, tall, lift, piece=None, rise=0.0, scope="built"):
    q, out, half = [np.array(v, float) for v in points], [], wide / 2
    shape = [(-half, lift), (half, lift), (half, tall - rise)] + ([(half * 0.62, tall - rise * 0.22), (0.0, tall), (-half * 0.62, tall - rise * 0.22)] if rise else []) + [(-half, tall - rise)]
    for a, b in zip(q, q[1:]):
        d = np.array([b[0] - a[0], b[2] - a[2]])
        l = np.hypot(*d)
        if l < 1e-6:
            continue
        d /= l
        out.append(hull([(p[0] - d[1] * s + d[0] * e, p[1] + v, p[2] + d[0] * s + d[1] * e) for p, e in ((a, -0.02), (b, 0.02)) for s, v in shape]))
    for a, p, b in zip(q, q[1:], q[2:]):
        u, v = (p - a)[[0, 2]], (b - p)[[0, 2]]
        if abs(u[0] * v[1] - u[1] * v[0]) > 0.02 * np.hypot(*u) * np.hypot(*v) and max(a[1], b[1]) < p[1] + 0.02:
            out.append(round_((p[0], p[2]), half, p[1] + lift, p[1] + tall, sides=12))
    w.cut(many(out), "opening", piece or name, scope)
    w.way(name, points)


def many(solids, op=m3.OpType.Add):
    solids = [s for s in solids if s is not None and not s.is_empty()]
    return Manifold.batch_boolean(solids, op) if solids else Manifold()


def crossings(m, cell=0.5, least=0.004):
    h = m.to_mesh64()
    v, t = np.asarray(h.vert_properties)[:, :3], np.asarray(h.tri_verts).astype(np.int64)
    same = np.arange(len(v))
    same[np.asarray(h.merge_from_vert, np.int64)] = np.asarray(h.merge_to_vert, np.int64)
    t = same[t]
    e = np.unique(np.sort(np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]]), axis=1), axis=0)
    floor_ = v.min(0) - 1.0
    def spread(corners):
        low, high = corners.min(1), corners.max(1)
        a, b = ((low - floor_) / cell).astype(np.int64), ((high - floor_) / cell).astype(np.int64)
        n = b - a + 1
        many_ = n.prod(1)
        who = np.repeat(np.arange(len(n)), many_)
        k = np.arange(len(who)) - np.repeat(np.cumsum(many_) - many_, many_)
        x, k = k % n[who, 0], k // n[who, 0]
        y, z = k % n[who, 1], k // n[who, 1]
        q = a[who] + np.c_[x, y, z]
        return low, high, who, (q[:, 0] << 40) | (q[:, 1] << 20) | q[:, 2]
    tl, th, tw, tk = spread(v[t])
    el, eh, ew, ek = spread(v[e])
    order = np.argsort(tk, kind="stable")
    tk, tw = tk[order], tw[order]
    first, last = np.searchsorted(tk, ek, "left"), np.searchsorted(tk, ek, "right")
    out, step = [], 60000
    for s in range(0, len(ek), step):
        f, n = first[s:s + step], (last - first)[s:s + step]
        a = np.repeat(ew[s:s + step], n)
        b = tw[np.arange(len(a)) - np.repeat(np.cumsum(n) - n, n) + np.repeat(f, n)]
        ok = np.all((el[a] <= th[b]) & (eh[a] >= tl[b]), axis=1)
        a, b = a[ok], b[ok]
        ok = ~np.any((t[b][:, :, None] == e[a][:, None, :]), axis=(1, 2))
        a, b = a[ok], b[ok]
        p, q, c0, c1, c2 = v[e[a, 0]], v[e[a, 1]], v[t[b, 0]], v[t[b, 1]], v[t[b, 2]]
        n_ = np.cross(c1 - c0, c2 - c0)
        size = np.maximum(np.linalg.norm(n_, axis=1), 1e-12)
        da, db = np.einsum("ij,ij->i", p - c0, n_) / size, np.einsum("ij,ij->i", q - c0, n_) / size
        ok = (da * db < 0) & (np.minimum(abs(da), abs(db)) > least) & (size > 1e-9)
        p, q, c0, c1, c2, n_, da, db = p[ok], q[ok], c0[ok], c1[ok], c2[ok], n_[ok], da[ok], db[ok]
        w = p + (q - p) * (da / (da - db))[:, None]
        ok = np.all([np.einsum("ij,ij->i", np.cross(y - x, w - x), n_) >= 0 for x, y in ((c0, c1), (c1, c2), (c2, c0))], axis=0)
        out.append(np.c_[w[ok], np.minimum(abs(da), abs(db))[ok]])
    return np.unique(np.round(np.concatenate(out), 4), axis=0) if out else np.zeros((0, 4))


def lighter(solid, least=0.004, owners=None):
    out, boxes = solid.simplify(least), []
    for turn in range(3):
        bad = crossings(out)
        if not len(bad):
            break
        boxes += [Manifold.cube([2 * (d + 0.15)] * 3, True).translate((x, y, z)) for x, y, z, d in bad]
        rough = many(boxes).as_original()
        if owners is not None:
            owners[rough.original_id()] = (STONE, next(iter(owners.values()))[1].split("/")[0] + "/" + next(iter(owners.values()))[1].split("/")[1])
        out = (solid - rough).simplify(least) + (solid ^ rough)
    return out


def lattice(i, seed):
    v = (int(i) * 374761393 + seed * 668265263) & 0xFFFFFFFF
    v = ((v ^ (v >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((v ^ (v >> 16)) & 0xFFFF) / 32767.5 - 1


def hum(x, seed):
    i = math.floor(x)
    t = x - i
    t = t * t * (3 - 2 * t)
    return lattice(i, seed) * (1 - t) + lattice(i + 1, seed) * t


class Works:
    def __init__(self, piece):
        self.piece, self.stages, self.owners, self.hollows = piece, [], {}, []
        self.room = "in-" + piece.split("/")[1]

    def put(self, op, solid, kind, piece=None):
        if solid is None or solid.is_empty():
            return
        s = solid.as_original()
        self.owners[s.original_id()] = (kind, piece or self.piece)
        if not self.stages or self.stages[-1][0] != op:
            self.stages.append((op, []))
        self.stages[-1][1].append(s)

    @contextmanager
    def inside(self):
        was, self.piece = self.piece, self.room
        yield
        self.piece = was

    def add(self, solid, kind, piece=None):
        self.put("add", solid, kind, piece)

    def cut(self, solid, kind=HOLLOW, piece=None):
        self.put("cut", solid, kind, piece)
        if solid is not None and not solid.is_empty():
            self.hollows.append(solid)

    def done(self):
        s = Manifold()
        for op, items in self.stages:
            group = many(items)
            s = s + group if op == "add" else s - group
        return s


BLOCKS = []


def blocks():
    if not BLOCKS:
        for k, t in plan.TOWERS.items():
            BLOCKS.append(("disc", k, np.array(t["at"], float), None, t["radius"] + 0.1, t["top"] + 1.6))
        for wall in plan.WALLS:
            for leg in legs(wall):
                BLOCKS.append(("strip", None, leg.a, leg.b, leg.thick / 2 + (0.5 if wall == 0 else 0.4), leg.walk + 1.7))
        for g, half, deep in ((0, 5.2, 4.6), (1, 9.8, 4.4), (2, 4.8, 4.6), (4, 5.2, 4.8), (3, 1.4, 2.6), (5, 1.8, 2.6)):
            q = plan.GATES[g]
            leg = legs(q["wall"])[q["leg"]]
            c = np.array(q["at"], float)
            BLOCKS.append(("strip", None, c - leg.along * (half - deep if half > deep else 0.01), c + leg.along * (half - deep if half > deep else 0.01), deep, leg.walk + (7 if g < 3 or g == 4 else 2.2)))
        g = plan.GREAT_TOWER
        c = np.array(g["at"], float)
        BLOCKS.append(("strip", None, c - np.array([1.0, 0]), c + np.array([1.0, 0]), 6.8, g["top"]))
    return BLOCKS


def sight(ground, p, d, y, own=None, far=14.0, start=0.35, more=()):
    t = np.arange(start, far, 0.25)
    q = np.asarray(p)[None] + np.asarray(d)[None] * t[:, None]
    h = y - 0.10 * t
    hit = (np.asarray(ground(q[:, 0], q[:, 1])) > h - 0.05) & (t > 0.3)
    for c, r, low, top in more:
        hit |= (np.hypot(q[:, 0] - c[0], q[:, 1] - c[1]) < r) & (h > low) & (h < top)
    for kind, k, a, b, r, top in blocks():
        if k is not None and k == own:
            continue
        if kind == "disc":
            e = np.hypot(q[:, 0] - a[0], q[:, 1] - a[1])
        else:
            v = b - a
            u = np.clip(((q - a) @ v) / (v @ v), 0, 1)
            e = np.hypot(*(q - a - u[:, None] * v).T)
        hit |= (e < r) & (h < top)
    return float(t[np.argmax(hit)]) if hit.any() else far


def view(ground, p, d, y, own=None, more=()):
    if sight(ground, p, d, y, own, 0.4, -0.75) < 0.4:
        return 0.0
    turn = lambda a: (d[0] * math.cos(a) - d[1] * math.sin(a), d[0] * math.sin(a) + d[1] * math.cos(a))
    return min(sight(ground, p, d, y, own, more=more), 1.6 * sight(ground, p, turn(0.15), y, own, more=more), 1.6 * sight(ground, p, turn(-0.15), y, own, more=more))


def apart(a, b):
    return abs((a - b + 180) % 360 - 180)


class Frame:
    def __init__(self, at, facing):
        f = np.asarray(facing, float)
        self.at, self.f = np.asarray(at, float), f / np.hypot(*f)
        self.r = np.array([-self.f[1], self.f[0]])

    def p(self, s, d, y):
        q = self.at + self.r * s + self.f * d
        return (q[0], y, q[1])

    def box(self, s0, s1, d0, d1, y0, y1):
        return hull([self.p(s, d, y) for s in (s0, s1) for d in (d0, d1) for y in (y0, y1)])

    def hull(self, points):
        return hull([self.p(*q) for q in points])

    def arch(self, wide, tall, d0, d1, y, rise=None, sides=6, taper=0.0, point=False):
        half = wide / 2
        rise = half if rise is None else rise
        if point:
            rise = max(rise, half * 1.02)
            r = (half * half + rise * rise) / wide
            end = math.asin(min(1.0, rise / r))
            bow = [(half - r + r * math.cos(end * k / 4), r * math.sin(end * k / 4)) for k in range(1, 5)]
            bow += [(-u, v) for u, v in bow[-2::-1]]
        else:
            bow = [(half * math.cos(math.pi * k / sides), rise * math.sin(math.pi * k / sides)) for k in range(1, sides)]
        shape = [(-half, 0), (half, 0), (half, tall - rise)] + [(u, tall - rise + v) for u, v in bow] + [(-half, tall - rise)]
        grow = 1 + taper / half
        return hull([self.p(s, d0, y + v) for s, v in shape] + [self.p(s * grow, d1, y + v) for s, v in shape])


class Shape:
    def __init__(self, kind, r, back=0.0, sides=24, eight=False):
        self.front = kind == "stall"
        kind = "dee" if self.front else kind
        self.kind, self.r, self.eight, self.sharp = kind, r, eight, self.front or kind == "block"
        p, m = [], []
        if eight:
            for k in range(sides):
                a = TAU * k / sides + TAU / 16
                w = a - TAU / 8 * round(a / (TAU / 8))
                g = 1 / math.cos(w)
                p.append((r * 0.955 * g * math.sin(a), r * 0.955 * g * math.cos(a)))
                m.append((g * math.sin(a), g * math.cos(a)))
        elif kind == "round":
            for k in range(sides):
                a = TAU * k / sides
                p.append((r * math.sin(a), r * math.cos(a)))
                m.append((math.sin(a), math.cos(a)))
        elif self.front:
            corner, turn = np.array([(-r, r), (r, r), (r, -back), (-r, -back)], float), [(-1, 1), (1, 1), (1, -1), (-1, -1)]
            for k in range(4):
                a, b = corner[k], corner[(k + 1) % 4]
                flat = [(0, 1), (1, 0), (0, -1), (-1, 0)][k]
                long = float(np.abs(b - a).max())
                cells = 4 if long > 2 else 2
                for t in range(cells + 1):
                    p.append(tuple(a + (b - a) * (0.05 / long + (1 - 0.1 / long) * t / cells)))
                    m.append(turn[k] if t == 0 else turn[(k + 1) % 4] if t == cells else flat)
        elif kind == "dee":
            half = sides // 2
            p += [(-r, -back), (-r, -back * 0.5)]
            m += [(-1, -1), (-1, 0)]
            for k in range(half + 1):
                a = -math.pi / 2 + math.pi * k / half
                p.append((r * math.sin(a), r * math.cos(a)))
                m.append((math.sin(a), math.cos(a)))
            p += [(r, -back * 0.5), (r, -back), (0, -back)]
            m += [(1, 0), (1, -1), (0, -1)]
        elif kind == "block":
            c, d = r * math.sqrt(2), r * (math.sqrt(2) - 1)
            corner = np.array([(0, c), (c, 0), (d, -r), (-d, -r), (-c, 0)], float)
            for a, b in zip(corner, np.roll(corner, -1, 0)):
                long = np.hypot(*(b - a))
                normal = np.array([-(b - a)[1], (b - a)[0]]) / long * -1
                cells = 5 if long > 4 else 3
                for t in range(cells + 1):
                    p.append(tuple(a + (b - a) * (0.05 / long + (1 - 0.1 / long) * t / cells)))
                    m.append(tuple(normal))
        else:
            n = 4
            corner = [(-r, r), (r, r), (r, -r), (-r, -r)]
            for k in range(4):
                a, b = np.array(corner[k], float), np.array(corner[(k + 1) % 4], float)
                normal = np.array([(0, 1), (1, 0), (0, -1), (-1, 0)][k], float)
                bevel = 0.05
                for t in range(n + 1):
                    q = a + (b - a) * (bevel / (2 * r) + (1 - bevel / r) * t / n)
                    p.append(tuple(q))
                    m.append(tuple(normal))
        self.p, self.m = np.array(p, float), np.array(m, float)
        self.n = len(self.p)

    def ring(self, off=0.0):
        off = np.broadcast_to(np.asarray(off, float), (self.n,))
        if self.kind in ("square", "block"):
            return self.p * (1 + off / self.r)[:, None]
        return self.p + self.m * off[:, None]


KEEP = (-18.0, 19.0, -82.6, -59.5)
LAYOUT = {
    0: dict(bow="round", eyes=[(-55, 80, 0.8)], teeth=(1.6, 2.4), loop="eyes", sides=26, foot=0.62, floors=[6.4, 9.95, 13.4, 16.0, 18.6], thick=[2.1, 2.0, 1.75, 1.45], ceil=["beam", "beam", "beam", "beam"], turret=dict(phi=180, to=2, cap="lean"), enter=(0, 135), hatch={2: -60, 3: 60}, strings=[2], lights={2: [-160], 3: [168]}, holes=0.5,
            slits={0: [-62, 14, 71], 1: [-84, -20, 38, 88], 2: [-44, 4, 58], 3: [-70, -14, 40]}, hearth=(2, 150, 1.5, 1.12, 0.55, "hood", (0.36, 0.3), ("vent", 1.0, 0)), latrine=None, crown="roof", gaps=(0.5, 1.2), tall=4.6, ridge=(0.9, -2.3), pit=((-0.25, 0.85), -28), mends=[((0, 1), 2.2, -9, 11.4, 0.05)]),
    1: dict(bow="segment", eyes=[(74, 135, 0.9), (-135, -100, 0.6)], teeth=(1.2, 1.7), loop="stirrup", sides=24, foot=0.64, batter=0.98, floors=[9.2, 12.7, 16.6, 19.4, 24.2], thick=[2.1, 2.05, 2.0, 1.95], ceil=["vault", "beam", "beam", "vault"], enter=(1, 141), mural=[(1, 2, 141, 1), (2, 3, -102, 1), (3, 4, 102, 1)], hatch={0: 30},
            slits={0: [-76, -18, 60], 1: [-78, -30, 24, 80], 2: [0], 3: [-76, -12, 40]}, beacon=(2, 62.6, 1.1), hearth=(3, 165, 1.05, 0.98, 0.5, "arch", (0.28, 0.26), ("square", 3.0, 0.18)), latrine=(2, 22), crown="corbel", hoard=((-1, 0.05), 8.0), holes=0.35, lights={3: [-152]}, doors=(1.10, 2.10)),
    2: dict(bow="round", teeth=(1.0, 2.7), gaps=(0.62, 1.1), loop="short", sides=0, axis=-97, foot=0.5, floors=[16.0, 19.4, 22.8, 26.0], thick=[2.3, 2.2, 2.1], ceil=["beam", "beam", "vault"], corner=dict(at=(3.45, -3.45), to=3), hatch={0: 95}, slits={0: [0, -84], 1: [-12, -92, 20, -143], 2: [10, -80]}, hearth=(1, -40, 0.92, 0.88, 0.6, "corner", (0.42, 0.34), ("round", 2.9, 0.2)), latrine=(2, -106), lost=[(24, 58, 0.62, 1.35, None)], crown="plain", strings=[1], clasps=True, ghost=[(38, 17.2, 0.8, 1.35, "flat"), (-60, 20.6, 0.62, 1.1, "segment")], lights={1: [178], 2: [84]}),
    3: dict(bow="flat", eyes=[(-35, 45, 0.9)], teeth=(0.95, 1.35), sides=26, back=2.3, open=1.9, shut="stone", foot=0.12, ledges=[(16.88, 0.12), (16.5, 0.14), (16.05, 0.15)], floors=[17.05, 19.9, 23.0, 26.6], thick=[1.35, 1.25, 1.15], ceil=["beam", "beam", "beam"], enter=(0, 180), hatch={0: 128, 1: -56, 2: 76}, slits={0: [-52, 6, 58], 1: [-8, 40], 2: [-40, 22, 74]}, plugs={1: -46}, hearth=None, latrine=None, crown="plain"),
    4: dict(bow="point", eyes=[(-100, 95, 0.75)], teeth=(1.3, 1.62), gaps=(0.6, 0.7), eight=True, loop="cross", sides=24, foot=0.6, floors=[15.1, 18.5, 22.0, 25.2, 28.4], thick=[2.15, 2.05, 2.0, 1.95], ceil=["vault", "beam", "beam", "vault"], enter=(0, 180), mural=[(0, 1, 180, 1), (1, 2, 135, 1), (2, 3, 115, 1), (3, 4, 130, 1)],
            slits={0: [-80, -24, 34, 84], 1: [-60, -6, 86], 2: [-84, -34, 12, 66], 3: [-52, 6, 70]}, hearth=(2, 150, 1.62, 1.24, 0.6, "shelf", (0.4, 0.3), ("eight", 5.0, 0.27)), latrine=(1, 45), crown="mach", spire=(3.0, 3.5, "eight"), strings=[1], lights={2: [-176]}, holes=0.3),
    5: dict(bow="segment", eyes=[(-78, 14, 0.75)], teeth=(1.5, 2.1), loop="stirrup", shy={4: 0.2}, sides=24, foot=0.75, floors=[8.4, 11.8, 15.25, 18.7, 23.2, 27.6], thick=[2.1, 2.05, 1.95, 1.75, 1.45], ceil=["vault", "beam", "beam", "beam", "beam"], turret=dict(phi=180, to=3, cap="lean", bore=1.03), hatch={0: 70, 1: -120, 3: -120, 4: 120}, strings=[4], lights={3: [-150], 4: [178]}, holes=0.25, tall=5.8, gaps=(0.55, 1.0), doors=(1.10, 2.10), mends=[((0.35, 1), 1.5, 13.6, 25.5, 0.045)], ghost=[(163, 16.6, 0.95, 1.95, "point")],
            slits={0: [-40, 26], 1: [-70, -8, 58], 2: [-34, 18, 78], 3: [-66, -4, 48], 4: [-80, -30, 22, 74]}, hearth=(3, 142, 1.2, 1.0, 0.5, "hood", (0.3, 0.3), ("vent", 0.8, 0)), latrine=(3, (3.6, -3.0)), crown="roof"),
    6: dict(bow="flat", eyes=[(-22, 24, 1.0), (62, 100, 0.5)], teeth=(1.15, 2.5), gaps=(0.6, 0.95), loop="short", shy={2: 0.1}, sides=0, axis=84, foot=0.45, floors=[4.9, 8.4, 12.0, 14.8, 17.4], ledges=[(5.12, 0.09), (4.1, 0.13)], thick=[1.95, 1.85, 1.7, 1.5], ceil=["beam", "beam", "beam", "beam"], enter=(0, 141), hatch={0: 45, 1: -135, 2: 45, 3: -135}, hutch=True, slits={0: [0, -84], 1: [-14, -96, 36], 2: [8, -78], 3: [-20, -90]}, hearth=(2, -38, 1.95, 1.2, 0.55, "beam", (0.5, 0.32), ("gable", 2.95, 0.2)), latrine=None, crown="plain", strings=[2], lights={1: [170], 2: [-170], 3: [100]}, breach=(-33, 6.2, 5.6, 0.0), ghost=[(172, 8.5, 1.1, 2.0, "round")]),
    7: dict(bow="flat", eyes=[(8, 62, 1.0)], teeth=(1.05, 1.3), sides=30, foot=0.3, swell=(18.3, 19.7, 0.55), floors=[20.0, 23.6], thick=[0.45], ceil=["beam"], hatch={0: 180}, slits={0: [-34, 30]}, hearth=None, latrine=None, crown="plain", lost=[(138, 214, 0.3, 0.9, "rail")]),
    8: dict(bow="segment", eyes=[(-72, -5, 0.8)], teeth=(1.0, 1.9), loop="eyes", sides=24, back=2.2, open=2.65, foot=0.12, ledges=[(8.05, 0.24)], floors=[6.6, 10.4, 14.7, 18.6], thick=[1.35, 1.25, 1.1], ceil=["beam", "beam", "beam"], enter=(0, 180), hatch={0: -125, 1: 72, 2: -72}, slits={0: [-58, 8], 1: [-74, -10, 60], 2: [-34, 30, 78]}, hearth=None, latrine=None, crown="plain", lost=[(-30, 34, 0.25, 0.8, "boards")]),
    9: dict(bow="round", eyes=[(-45, 20, 0.7)], teeth=(0.95, 1.12), gaps=(0.6, 0.68), sides=30, back=3.5, open=2.95, shut="rail", raised=18.8, loops={4: "cross"}, foot=0.5, floors=[5.5, 9.4, 13.5, 16.2, 18.8, 21.7], ledges=[(6.6, 0.15)], thick=[1.45, 1.4, 1.3, 1.2, 1.12], ceil=["beam", "beam", "beam", "beam", "beam"], enter=(0, 180), mid=-0.1, hatch={0: 140, 1: -40, 2: 62, 3: -62, 4: 70}, hutch=True, lights={4: [180]}, slits={0: [18], 1: [-44, 6, 52], 2: [-58, -14, 34], 3: [-30, 48], 4: [-50, 10, 60]}, hearth=(2, -150, 0.74, 0.8, 0.4, "corner", (0.24, 0.22), ("stump", 2.7, 0.17)), latrine=None, crown="plain", strings=[4]),
    10: dict(bow="round", loop="stirrup", sides=26, back=2.95, open=2.4, shut="sockets", foot=0.45, floors=[5.4, 9.1, 12.6], thick=[1.4, 1.3], ceil=["beam", "beam"], enter=(0, 180), hatch={0: 132, 1: 70}, slits={0: [-4, 40], 1: [-46, 4, 50]}, plugs={0: -48}, hearth=None, latrine=None, crown="robbed", stub=(-1, 0)),
    11: dict(bow="point", eyes=[(-62, 34, 0.6)], teeth=(1.15, 1.55), strips=[(-86, 0.7, 0.2, 0.93), (-58, 1.15, 0.34, 0.66), (30, 1.5, 0.42, 0.80), (96, 0.8, 0.24, 0.52)], sides=32, foot=0.4, floors=[17.35, 21.6, 25.9, 30.4], ledges=[(18.1, 0.12)], thick=[2.0, 1.95, 1.9], ceil=["vault", "beam", "vault"], turret=dict(phi=180, to=3, cap="house", bore=0.86, top="stepped"), hatch={0: 120}, slits={0: [-60, 10, 70], 1: [-30, 40], 2: [-70, -8, 42]}, hearth=(1, 96, 1.3, 1.08, 0.5, "shelf", (0.32, 0.26), ("gable", 2.8, 0.18)), latrine=None, crown="corbel", lights={1: [-68]}),
    12: dict(bow="point", eyes=[(20, 96, 0.7), (-90, -40, 0.7)], teeth=(1.1, 1.5), loop="cross", shy={2: 0.14}, sides=32, foot=0.4, floors=[17.1, 21.4, 25.8, 28.9, 32.0], thick=[2.0, 1.95, 1.95, 1.95], ceil=["vault", "beam", "beam", "vault"], enter=(0, 180), mural=[(0, 1, 180, -1), (1, 2, 170, 1), (2, 3, -45, 1), (3, 4, 130, 1)],
             slits={0: [-50, 20], 1: [-82, -34], 2: [], 3: [-62, 6]}, hearth=(2, 92, 1.42, 1.15, 0.55, "hood", (0.34, 0.28), ("round", 4.4, 0.27)), latrine=None, crown="corbel", spire=(2.08, 2.2, "hip"), strings=[2], sill=1, lights={2: [-86], 3: [-104]}),
    13: dict(bow="point", eyes=[(-120, 66, 0.6)], teeth=(1.45, 1.95), gaps=(0.6, 0.72), loop="cross", prow=(3, 2), sides=28, foot=0.45, floors=[17.55, 21.9, 26.4, 29.7, 33.0, 36.5], thick=[2.3, 2.2, 2.1, 1.9, 1.7], ceil=["vault", "beam", "vault", "beam", "vault"], turret=dict(phi=180, to=5, cap="house", bore=1.0, sides=8, top="spike"), hatch={0: -110},
             slits={0: [-46, 38], 1: [38, 84], 2: [-46, 44], 3: [-60, 32, 80], 4: [-76, -20, 50]}, hearth=(3, -118, 2.1, 1.38, 0.65, "hood", (0.46, 0.34), ("square", 5.2, 0.2)), latrine=(3, 0, "shaft"), crown="mach", spire=(2.3, 3.4, "round"), strings=[1, 3], lights={3: [118], 4: [-100, 128]}, side=(1, -44), holes=0.2, doors=(1.0, 2.05), scar=(90, 26.0)),
}

INNER = {
    0: {0: ("taper", "plain", 0.5)},
    1: {0: ("seats", "plain", 0.0)},
    2: {0: ("lintels", "raised", 0.0), 1: ("lintels", "raised", 0.0), 2: ("taper", "peak", 0.6)},
    3: {0: ("arch", "plain", 1.0)},
    4: {0: ("arch", "full", 0.0)},
    5: {0: ("arch", "skew", 0.4), 4: ("taper", "peak", 0.0)},
    6: {0: ("shoulder", "plain", 0.0), 3: ("arch", "full", 0.5)},
    7: {0: ("lintels", "peak", 0.0)},
    8: {0: ("bench", "plain", 0.0)},
    9: {0: ("orders", "plain", 0.0), 4: ("shoulder", "skew", 0.0)},
    10: {0: ("taper", "raised", 0.0)},
    11: {0: ("seats", "peak", 0.0), 1: ("bench", "raised", 0.5)},
    12: {0: ("shoulder", "full", 0.3)},
    13: {0: ("orders", "peak", 0.5), 3: ("seats", "full", 0.0)},
    14: {0: ("lintels", "skew", 0.4)},
}

LAID = False
PRIVY = {0: ("trough", (2, 1)), 6: ("timber", (2, 3)), 9: ("round", (3, 2)), 12: ("sink", (2, 1, 3))}

NEXT = plan.TOWERS[6]["at"][1] > 0
if NEXT:
    LAYOUT[1]["slits"] = {**LAYOUT[1]["slits"], 1: [-78, (86, 1.6), -30, 24]}
    LAYOUT[4]["slits"] = {**LAYOUT[4]["slits"], 0: [-80, -24, 34, (84, 1.9, (-24, -18, -12))]}
    LAYOUT[6]["slits"] = {**LAYOUT[6]["slits"], 1: [-14, (-96, 1.9, (30, 24, 18, -30, -24, -18)), 36]}
    LAYOUT[10]["slits"] = {**LAYOUT[10]["slits"], 0: [-4, (45, "at", 60, 0.9)]}
    LAYOUT[2]["slits"] = {**LAYOUT[2]["slits"], 0: [0, -84]}
    LAYOUT[3]["slits"] = {**LAYOUT[3]["slits"], 0: [(-33, 1.9, (-10, -5)), (46, "at", 60, 1.1)]}
    LAYOUT[5].update(tilt=(12, 0.75), turret=dict(phi=-136, to=3, cap="lean", bore=1.03, sides=8, top="pent"), hatch={0: 165, 1: 26, 3: 22, 4: 120})
    LAYOUT[5]["slits"] = {**LAYOUT[5]["slits"], 4: [-80, -30, 74], 0: [-40, (62, 2.5, (15, 20, 25)), 14], 1: [(-36, 1.9, (-26, -22, -18)), -8, (60, 2.5, (15, 20, 25))]}
    LAYOUT[6].update(axis=102, tilt=(-33, 1.1))
    LAYOUT[7].update(ledges=[(12.35, 0.34)], bench=True, foot=0.12, floors=[12.6, 16.4, 20.2, 23.6], thick=[1.05, 0.95, 0.45], ceil=["beam", "beam", "beam"], hatch={0: -150, 1: 30, 2: 178}, fan=(0, -2, ((-10, 1.9, (-20, -16)), (7, 1.9, (18, 22, 14)))), slits={1: [4], 2: [-34, 30]})
    LAYOUT[9]["slits"] = {**LAYOUT[9]["slits"], 0: [(-88, 1.9, (0, -6, -12)), 18], 1: [-84, (86, 1.9, (8, 14, 0)), -44, 4, 46]}
    LAYOUT[14] = dict(bow="flat", eyes=[(-60, 20, 0.6)], teeth=(1.05, 1.8), gaps=(0.6, 0.8), loop="stirrup", sides=6, back=3.2, open=3.2, shut="frame", mid=-0.1, foot=0.42, floors=[17.0, 19.7, 22.4, 26.5], thick=[1.4, 1.3, 1.2], ceil=["beam", "beam", "beam"], enter=(0, 180), hatch={0: 132, 1: -52, 2: 68}, slits={0: [(-62, 1.9), (0, 1.9), (62, 1.9)], 1: [-30, 34], 2: [-62, 4, 58]}, hearth=None, latrine=None, crown="plain", bare=True, holes=0.3)


def lowered(number, storeys=0, top=None, **more):
    q = LAYOUT[number]
    for _ in range(storeys):
        k = len(q["floors"]) - 2
        q["floors"], q["thick"], q["ceil"] = q["floors"][:-1], q["thick"][:k], q["ceil"][:k]
        for name in ("hatch", "slits", "lights", "shy", "plugs"):
            if name in q:
                q[name] = {a: b for a, b in q[name].items() if a < k}
        q["mural"] = [m for m in q.get("mural", []) if m[1] <= k]
        q["strings"] = [a for a in q.get("strings", []) if a < k]
    if top is not None:
        q["floors"] = q["floors"][:-1] + [top]
    q.update(more)


if NEXT:
    lowered(0, 1)
    lowered(0, hatch={2: -84}, crown="plain", spire=(1.85, 1.9, "gable"), house=(2.6, 1.55), strings=[2], lights={2: [-160]}, hearth=(2, 150, 1.5, 1.12, 0.55, "hood", (0.36, 0.3), ("square", 3.0, 0.18)))
    lowered(1, 0, 23.2)
    lowered(4, 1, setoff=15.0)
    lowered(5, 1, strings=[1], tall=3.7, rebuilt=(17.1, -112, 64))
    lowered(7, 0, 23.2)
    lowered(9, 3, 14.3, form="stall", strings=[], hutch=False, hearth=None, over={(0, 5): "gate", (0, 6): "steps"})
    lowered(6, 2, 13.4, hutch=False, strings=[1], thick=[2.05, 2.1], over={5: "gate", 0: "steps"}, hatch={0: 45, 1: -88}, hearth=(1, -38, 1.95, 1.2, 0.55, "beam", (0.5, 0.32), ("stump", 1.15, 0.2)), lights={1: [170]})
    PRIVY[6], RELICS[6] = ("timber", (1, 0)), ("skin", (0, 1))
    INNER[6].pop(3, None)
    INNER[9].pop(4, None)
    INNER[5].pop(4, None)
    LAYOUT[9].pop("raised")
    RELICS.pop(9)
    LAYOUT[10]["form"] = "stall"
    LAYOUT[10]["slits"] = {**LAYOUT[10]["slits"], 0: [-4, (53, "at", 70, 0.9)], 1: [-46, 50]}
    LAYOUT[9]["slits"] = {1: [-84, (86, 1.9, (8, 14, 0)), -36, 38]}
    LAYOUT[9]["hatch"] = {0: 40, 1: 2}
    PRIVY.pop(9)
    lowered(11, 0, 28.6, ceil=["vault", "beam", "beam"], form="block", setoff=17.18, ledges=[(16.55, 0.12)], crown="plain", strips=[], slits={0: [-58, -34, 40], 1: [-50, 36], 2: [-56, 34, 62]})
    CORNICE[11] = [(-0.42, 0.0), (-0.36, 0.09), (-0.2, 0.1), (-0.15, 0.02)]
    lowered(12, 1)
    LAYOUT[12]["mural"] = LAYOUT[12]["mural"][:-1]
    LAYOUT[12].update(hatch={2: -84}, house=(2.15, 1.9))
    lowered(14, 0, 24.9, setoff=16.98)


    LAYOUT[15] = dict(bow="segment", axis=88.35, eyes=[(-70, 70, 0.55)], teeth=(1.25, 2.1), gaps=(0.62, 0.9), loop="plain", sides=22, back=1.3, open=2.2, shut="none", foot=0.35, floors=[8.0, 12.6, 16.0], thick=[1.3, 1.1], ceil=["beam", "beam"], hatch={0: 95, 1: -80}, slits={0: [(-60, 1.4, (-22, -16, -10)), (4, 1.4), (60, 1.4, (22, 16, 10))], 1: [-52, 2, 54]}, hearth=None, latrine=None, crown="plain", holes=0.35)

    for number, teeth, gaps in ((0, (1.55, 2.0), (0.62, 0.8)), (1, (1.2, 1.6), (0.6, 0.72)), (2, (1.5, 2.0), (0.64, 0.8)), (3, (1.2, 1.42), (0.6, 0.68)), (4, (1.3, 1.62), (0.6, 0.7)), (5, (1.4, 1.95), (0.62, 0.78)), (6, (1.6, 2.0), (0.66, 0.8)), (7, (1.2, 1.35), (0.6, 0.66)), (8, (1.25, 1.85), (0.6, 0.78)), (9, (1.2, 1.4), (0.6, 0.68)), (11, (1.35, 1.7), (0.62, 0.74)), (12, (1.25, 1.55), (0.6, 0.7)), (13, (1.45, 1.95), (0.6, 0.72)), (14, (1.2, 1.7), (0.62, 0.8)), (15, (1.3, 1.95), (0.62, 0.8))):
        LAYOUT[number].update(teeth=teeth, gaps=gaps)

DEEP = {0: 8.0, 1: 7.1, 4: 9.8, 5: 6.5, 6: 1.4, 7: 11.5, 9: 8.8, 10: 6.1, 14: 11.1}
DEEP[3] = min(DEEP.get(3, 99.0), 17.4)


def box_(x, y, z, a=0.1, b=0.3):
    return hull([(x + e, y + v, z + g) for e in (-a, a) for g in (-a, a) for v in (-b / 2, b / 2)])


BLOCK = np.array([(math.sin(deg(a)), math.cos(deg(a))) for a in (45, 112.5 + 22.5, 180, -135, -45)])


class Tower:
    def __init__(self, w, number):
        self.leaves, self.bare, self.hung, self.ways0 = [], [], [], len(w.ways)
        t, q = plan.TOWERS[number], LAYOUT[number]
        self.w, self.id, self.plan, self.q = w, number, t, q = w, number, t, dict(q)
        self.at, self.r, self.top, self.name = np.array(t["at"], float), t["radius"], round(q["floors"][-1] + plan.LIFT, 3), t["name"]
        self.rng = w.rng(f"tower {number}")
        self.works = Works(f"tower/{number}")
        r = w.rng(f"tower doors {number}")
        self.wider, self.taller = r.uniform(0.97, 1.13), r.uniform(0.975, 1.05)
        self.floors, self.thick = [round(v + plan.LIFT, 3) for v in q["floors"]], q["thick"]
        self.joins = self.meet()
        if "axis" in q:
            self.o = np.array([math.cos(deg(q["axis"])), math.sin(deg(q["axis"]))])
        else:
            o = sum(j["leg"].out for j in self.joins if j["leg"].ring != "terrace")
            self.o = o / np.hypot(*o)
        self.s = np.array([-self.o[1], self.o[0]])
        fine = "form" not in q and t["shape"] in ("round", "dee") and not q.get("eight") and q["sides"] >= 16
        self.shape = Shape(q.get("form", t["shape"]), self.r, q.get("back", 0.0), 64 if fine else q["sides"], q.get("eight", False))
        self.rows = (q["sides"] if t["shape"] == "round" else q["sides"] // 2 + 6) if fine else self.shape.n
        self.chips = 0
        self.back = q.get("back", 0.0)
        self.lean = self.rng.uniform(-0.006, 0.006, 2)
        if "tilt" in q:
            self.lean = self.dir(q["tilt"][0]) * math.tan(deg(q["tilt"][1]))
        self.phase = self.rng.uniform(0, 100, 4)
        self.guards, self.necks, self.stores = [], [], []
        self.glims, self.climbs = [], []
        self.base = self.low = None
        self.first = 1 if number == 5 else 0
        self.barred = 0 if "open" in q or q["crown"] == "robbed" else -1
        for j in self.joins:
            j["phi"] = self.angle(j["dir"])
            j["real"] = self.crossing(j, self.r - 1.165)
            if j["leg"].ring != "terrace":
                p = (j["leg"].a if j["end"] == 0 else j["leg"].b) + j["leg"].out * q.get("mid", -0.28)
                d = self.edge(np.array([(p - self.at) @ self.s, (p - self.at) @ self.o]), j["phi"], 0.1) + 0.2
                j["walk"] = round(j["walk"] - curtain().sag(j["leg"], d if j["end"] == 0 else j["leg"].length - d) - 0.02, 3)
        self.tied = {}
        for k0, k1, start, way in q.get("mural", []):
            for j in self.joins:
                if j["leg"].ring != "terrace" and apart(j["phi"], start) < 1:
                    self.tied[(k0, k1)] = j
        q["mural"] = [(k0, k1, self.tied[(k0, k1)]["real"] if (k0, k1) in self.tied else start, way) for k0, k1, start, way in q.get("mural", [])]
        if "hoard" in q:
            way, long = q["hoard"]
            mid, half = self.angle(np.array(way, float)), math.degrees(long / 2 / (self.r + 0.34))
            q["hoard"] = (mid - half, mid + half)
        self.gates = [j for j in self.joins if j["leg"].ring != "terrace"]
        if q["latrine"] and not np.isscalar(q["latrine"][1]):
            q["latrine"] = (q["latrine"][0], self.angle(np.array(q["latrine"][1], float)), *q["latrine"][2:])
        self.places()
        self.settle()

    def breaks(self):
        return [self.splay] + [v + plan.LIFT + 0.04 for v, _ in self.q.get("ledges", [])] + ([self.q["raised"] + plan.LIFT + MERLON - 0.03] if "raised" in self.q else [])

    def dims(self, wide, tall):
        return (round(max(wide * self.wider, 0.76), 3), round(max(tall * self.taller, 1.96 if tall > 1.84 else 0), 3))

    def arch(self, f, wide, tall, d0, d1, y, exact=False):
        wide, tall = (wide, tall) if exact else self.dims(wide, tall)
        style = getattr(self, "head", None) or self.q.get("bow", "segment")
        rise = {"round": wide / 2, "segment": wide * 0.27, "flat": 0.035, "point": wide * 0.62}[style]
        return f.arch(wide, tall, d0, d1, y, rise=rise, point=style == "point")

    def meet(self):
        out = []
        for wall in plan.WALLS:
            for leg in legs(wall):
                for end, p, d in ((0, leg.a, leg.along), (1, leg.b, -leg.along)):
                    if np.hypot(*(p - self.at)) < self.r:
                        out.append(dict(leg=leg, end=end, dir=d, walk=leg.walk))
        return out

    def crossing(self, j, radius):
        end = (j["leg"].a if j["end"] == 0 else j["leg"].b) + j["leg"].out * self.q.get("mid", -0.28)
        uv = np.array([(end - self.at) @ self.s, (end - self.at) @ self.o])
        d = np.array([math.sin(deg(j["phi"])), math.cos(deg(j["phi"]))])
        b = uv @ d
        q = uv + d * (math.sqrt(max(0.0, b * b - uv @ uv + radius * radius)) - b)
        return math.degrees(math.atan2(q[0], q[1]))

    def passage(self):
        size = self.q.get("doors")
        w_, h_ = size or (max(0.93, self.dims(0.95, 1.96)[0]), max(1.96, self.dims(0.95, 1.96)[1]))
        return w_, h_

    def angle(self, d):
        return math.degrees(math.atan2(d @ self.s, d @ self.o))

    def dir(self, phi):
        return self.o * math.cos(deg(phi)) + self.s * math.sin(deg(phi))

    def flat(self, uv, y):
        q = self.at + self.s * uv[0] + self.o * uv[1] + self.lean * (y - self.floors[0])
        return q

    def ring(self, off, y, shape=None):
        uv = (shape or self.shape).ring(off)
        q = self.at + uv[:, :1] * self.s + uv[:, 1:] * self.o + self.lean * (y - self.floors[0])
        return np.c_[q[:, 0], np.full(len(q), y), q[:, 1]]

    def reach(self, phi, off=0.0):
        return self.edge(np.zeros(2), phi, off)

    def edge(self, uv, phi, off=0.0):
        p = self.shape.ring(off)
        d = np.array([math.sin(deg(phi)), math.cos(deg(phi))])
        best = None
        for a, b in zip(p, np.roll(p, -1, 0)):
            e = b - a
            det = d[0] * -e[1] + d[1] * e[0]
            if abs(det) < 1e-9:
                continue
            c = a - uv
            t = (c[0] * -e[1] + c[1] * e[0]) / det
            u = (d[0] * c[1] - d[1] * c[0]) / det
            if t > 0 and -1e-6 <= u <= 1 + 1e-6 and (best is None or t > best):
                best = t
        return best if best is not None else self.r

    def places(self):
        self.outside = np.array([self.w.ground(*(self.at + self.s * u + self.o * v)) for u, v in self.shape.ring(1.0)])
        probe = [tuple(self.at + self.s * u + self.o * v) for off in (0.0, 0.8, 1.8) for u, v in self.shape.ring(off)]
        self.base = min(self.w.ground.lowest(probe), DEEP.get(self.id, 99.0)) - 3.2
        self.sunk = float(np.percentile(self.outside, 15)) - 0.6
        self.splay = self.q["setoff"] + plan.LIFT if "setoff" in self.q else float(np.percentile(self.outside, 60)) + self.q["batter"] if "batter" in self.q else float(np.percentile(self.outside, 60)) + 1.9 + 0.13 * (self.top - float(np.median(self.outside)))

    def swell(self, y):
        if "swell" not in self.q:
            return 0.0
        a, b, much = self.q["swell"]
        return much * min(1.0, max(0.0, (y - plan.LIFT - a) / (b - a)))

    def off(self, y):
        k = np.arange(self.shape.n) / self.shape.n
        round_ = np.array([0.035 * math.sin(TAU * a * 2 + self.phase[0]) + 0.02 * math.sin(TAU * a * 3 + self.phase[1]) + 0.012 * hum(a * 9 + y * 0.31, 7 + self.id) + 0.010 * hum(y * 0.55 + a * 3, 90 + self.id) for a in k])
        foot = self.q["foot"] * min(1.0, max(0.0, (self.splay - y) / (self.splay - self.sunk)))
        taper = 0.010 * (self.floors[-1] - y)
        shy = sum(d for k, d in self.q.get("shy", {}).items() if y > self.floors[k] + 0.05) + (0.15 if "raised" in self.q and y > self.q["raised"] + plan.LIFT + MERLON else 0.0)
        return np.minimum(foot + taper, 0.72) - shy + (round_ + self.wander(y)) * min(1.0, max(0.15, (self.top - y) / 2)) + self.swell(y)

    def scatter(self, r, low, high):
        v = r.uniform(low, high, self.rows)
        return v if self.rows == self.shape.n else np.interp(np.arange(self.shape.n) * self.rows / self.shape.n, np.arange(self.rows + 1), np.r_[v, v[0]])

    def stone(self, solid, f=None, kind=None, piece=None, vary=0.05, chip=(0.01, 0.04), broken=0.13):
        self.chips += 1
        self.works.add(wear.worn(solid, f"tower {self.id} {self.chips}", None if f is None else f.f, 0.0, vary, chip, broken), kind or DRESSED, piece)

    def rough(self, y):
        return self.scatter(np.random.default_rng([self.id, int(y * 1000) + 90000]), -0.019, 0.019)

    def span(self, k0, k1, start, way):
        y0, y1 = self.floors[k0], self.floors[k1]
        mid = self.r - 0.69 - 0.475
        wide = math.degrees((self.passage()[0] / 2 + 0.12) / mid)
        lead = 9.0
        if (k0, k1) in self.tied:
            y0, lead = self.tied[(k0, k1)]["walk"], wide
        elif "enter" in self.q and self.q["enter"] == (k0, start):
            lead = max(9.0, math.degrees((self.dims(1.12, 2)[0] / 2 + 0.04) / mid))
        n = int(math.ceil((y1 - y0) / 0.2))
        pace = math.degrees(0.275 / mid)
        end = start + way * (lead + pace * n)
        for j in self.joins:
            if j["leg"].ring == "terrace" or abs(j["walk"] - self.floors[k1]) > 0.45 or self.tied.get((k0, k1)) is j:
                continue
            u = (j["real"] - start) * way % 360
            if (end - start) * way - 0.22 * pace * n - wide < u < (end - start) * way + wide + 6:
                y1 = j["walk"]
                end = start + way * (u - wide)
                n = int(math.ceil((y1 - y0) / 0.2))
                pace = ((end - start) * way - lead) / n
                self.tied[(k0, k1, "end")] = j
        return y0, y1, n, pace, lead, end

    def crossed(self, phi, half, low, high):
        for k0, k1, start, way in self.q.get("mural", []):
            y0, y1, n, pace, lead, end = self.span(k0, k1, start, way)
            wide = math.degrees(half / (self.r - 1.2))
            for a in (phi - wide, phi, phi + wide):
                u = (a - start) * way % 360
                if u > 352:
                    u -= 360
                if u < (end - start) * way + 15:
                    y = y0 + (y1 - y0) * min(1.0, max(0.0, (u - lead) / (pace * n)))
                    if y - 0.45 < high and y + 2.55 > low:
                        return True
        return False

    def free(self, k, phi, half, soft=False):
        ri = self.r - self.thick[k]
        for kk, a, h, kind in self.taken:
            if kk == k and not (soft and kind == "ladder") and apart(a, phi) * ri / 57.3 < h + half + 0.12:
                return False
        return True

    def settle(self):
        q, self.taken, self.own = self.q, [], []
        hold = lambda k, phi, half, kind: self.taken.append((k, phi, half, kind))
        for j in self.joins:
            if j["leg"].ring != "terrace" and q["crown"] != "robbed" and "over" not in q:
                k = min(range(len(self.floors) - 1), key=lambda i: abs(self.floors[i] - j["walk"]))
                end = (j["leg"].a if j["end"] == 0 else j["leg"].b) + j["leg"].out * q.get("mid", -0.28)
                uv = np.array([(end - self.at) @ self.s, (end - self.at) @ self.o])
                near = self.edge(uv, j["phi"], -self.thick[k])
                e = uv + np.array([math.sin(deg(j["phi"])), math.cos(deg(j["phi"]))]) * near
                hold(k, math.degrees(math.atan2(e[0], e[1])), 0.62, "door")
        if "enter" in q:
            hold(q["enter"][0], q["enter"][1], 0.62, "door")
        if "side" in q:
            hold(q["side"][0], q["side"][1], 0.62, "door")
        if "beacon" in q:
            hold(q["beacon"][0], q["beacon"][1], 0.72, "window")
        if "turret" in q:
            for k in range(len(self.floors) - 1):
                if k <= q["turret"]["to"]:
                    hold(k, q["turret"]["phi"], 1.35, "door")
        if "corner" in q:
            for k in range(len(self.floors) - 1):
                hold(k, math.degrees(math.atan2(*q["corner"]["at"])), 1.5, "door")
        for k0, k1, start, way in q.get("mural", []):
            y0, y1, n, pace, lead, end = self.span(k0, k1, start, way)
            hold(k0, start + way, 0.55, "door")
            if k1 < len(self.floors) - 1:
                hold(k1, end + way * 6, 0.55, "door")
        for k, phi in q.get("hatch", {}).items():
            best = None
            for d in sorted(range(-60, 61, 6), key=abs):
                if all(kk not in (k, k + 1) or apart(a, phi + d) * (self.r - self.thick[k]) / 57.3 > h + 0.4 for kk, a, h, kind in self.taken):
                    best = phi + d
                    break
            q["hatch"] = {**q["hatch"], k: phi if best is None else best}
            hold(k, q["hatch"][k], 0.42, "ladder")
            if k + 1 < len(self.thick):
                hold(k + 1, q["hatch"][k], 0.5, "ladder")
        for k, phi in q.get("plugs", {}).items():
            hold(k, phi, 0.45, "plug")
        if q["latrine"]:
            k, phi = q["latrine"][:2]
            for d in sorted(range(-30, 31, 3), key=abs):
                y = self.floors[k]
                if self.free(k, phi + d, 0.5) and not self.crossed(phi + d, 0.5, y, y + 2):
                    break
            else:
                d = 0
                print(self.name, "latrine has no free place")
            q["latrine"] = (k, phi + d, *q["latrine"][2:])
            hold(k, phi + d, 0.75, "latrine")
            if len(q["latrine"]) > 2:
                for i in range(k):
                    hold(i, phi + d, 0.6, "latrine")
            far = self.reach(phi + d, 0.1) + 0.3
            c = self.at + self.dir(phi + d) * far
            self.own.append((c, 0.95, -99.0 if len(q["latrine"]) > 2 else self.floors[k] - 1.0, self.floors[k] + 2.8))
        if q["hearth"]:
            k, phi, wide, high, deep, style, flue, stack = q["hearth"]
            half = wide / 2 + {"hood": 0.32, "shelf": 0.34, "beam": 0.42}.get(style, 0.08)
            tops = self.top
            for d in sorted(range(-90, 91, 3), key=abs):
                y = self.floors[k]
                if not self.free(k, phi + d, half) or self.crossed(phi + d, half - 0.15, y, y + high + 0.9):
                    continue
                if self.crossed(phi + d, flue[0] / 2 + 0.25, y + high, tops if q["crown"] != "roof" else self.floors[k + 1] + stack[1]):
                    continue
                if any(kk > k and kind != "ladder" and apart(a, phi + d) * (self.r - self.thick[kk]) / 57.3 < h + flue[0] / 2 + 0.3 for kk, a, h, kind in self.taken if kk < len(self.thick)):
                    continue
                break
            else:
                d = None
            q["hearth"] = None if d is None else (k, phi + d, wide, high, deep, style, flue, stack)
            if d is not None:
                hold(k, phi + d, half, "hearth")
            if d is not None and q["crown"] != "roof":
                for i in range(k + 1, len(self.thick)):
                    hold(i, phi + d, flue[0] / 2 + 0.25, "flue")
        r = self.w.rng(f"tower sights {self.id}")
        self.sights = []
        for k, phis in q["slits"].items():
            for phi in phis:
                phi, *how = phi if isinstance(phi, tuple) else (phi,)
                spot = self.fixed(k, phi, *how[1:]) if how and how[0] == "at" else self.aim(k, phi, *how)
                if spot is None:
                    if os.environ.get("FORM_TALK"):
                        print("   ", self.name, "floor", k, "slit", phi, "left out")
                    continue
                self.sights.append((k, phi, *spot))
                hold(k, spot[2], 0.6, "slit")
        self.fan = []
        self.rehang()
        if "fan" in q:
            k, phi, spots = q["fan"]
            self.fan = [(k, m, *spot) for m, over, turns in spots for spot in [self.aim(k, m, over, turns)] if spot]
            hold(k, phi, 0.75, "slit")
        for k, phis in q.get("lights", {}).items():
            good = []
            for phi in phis:
                for d in sorted(range(-48, 49, 4), key=abs):
                    y = self.floors[k]
                    if self.shape.kind == "square" and abs(math.tan(deg(phi + d - 90 * round((phi + d) / 90)))) * self.r > self.r - (2.35 if self.q.get("clasps") else 1.3):
                        continue
                    p, v = self.at + self.dir(phi + d) * self.reach(phi + d, 0.1), self.dir(phi + d)
                    if self.free(k, phi + d, 0.62) and not self.crossed(phi + d, 0.55, y, y + 2) and view(self.w.ground, p, v, y + 1.2, self.id, self.own) > 3:
                        good.append(phi + d)
                        hold(k, phi + d, 0.62, "window")
                        break
            q["lights"] = {**q["lights"], k: good}
        self.privy_place()
        self.lamps, self.lit = [], self.w.rng(f"tower lamps {self.id}")
        for k in sorted({min(range(len(self.floors) - 1), key=lambda i: abs(self.floors[i] - j["walk"])) for j in self.joins if j["leg"].ring != "terrace" and "over" not in q} | ({q["enter"][0]} if "enter" in q else set()) | {0}):
            if q["crown"] == "robbed" and k:
                continue
            for phi in self.lit.permutation(np.arange(-180, 180, 9)):
                y = self.floors[k]
                if self.free(k, phi, 0.24) and not self.crossed(phi, 0.3, y + 1.2, y + 1.5) and not ("open" in q and k and abs(phi) > 95):
                    self.lamps.append((k, float(phi)))
                    hold(k, float(phi), 0.2, "lamp")
                    break

    def privy_place(self):
        self.privy = None
        if self.id not in PRIVY:
            return
        kind, floors = PRIVY[self.id]
        for k in floors:
            y, best = self.floors[k], None
            for phi in np.arange(-178, 180, 1.0 if kind == "timber" else 2.0):
                if "open" in self.q and abs(phi) > 80 or not self.free(k, phi, 0.42 if kind == "timber" else 0.5) or self.crossed(phi, 0.55, y - (3.0 if kind == "sink" else 0.3), y + 2.1):
                    continue
                if any(kk == k - 1 and kind_ in ("slit", "window", "door") and apart(a, phi) * self.r / 57.3 < h + 0.35 for kk, a, h, kind_ in self.taken):
                    continue
                p, v = self.at + self.dir(phi) * self.reach(phi, 0.1), self.dir(phi)
                if self.shape.kind == "square":
                    face = 90 * round(phi / 90)
                    if abs(math.tan(deg(phi - face))) * self.r > self.r - 1.15:
                        continue
                    v = self.dir(face)
                if min(view(self.w.ground, p, v, y + 0.6, self.id, self.own), view(self.w.ground, p, v, y - 1.6, self.id, self.own)) < 5:
                    continue
                turn = min([apart(j["phi"], phi) for j in self.joins] or [90])
                side = min(apart(a, phi) * self.r / 57.3 - h for kk, a, h, _ in self.taken if kk == k)
                score = min(side, 1.6) - 0.012 * abs(turn - 38) + (0.5 if abs(phi) < 90 else 0)
                if best is None or score > best[0]:
                    best = (score, phi)
            if best:
                self.privy = (kind, k, float(best[1]))
                self.taken.append((k, float(best[1]), 0.6, "latrine"))
                return
        print(self.name, "privy has no free place")

    def rehang(self):
        q = self.q
        for k, phi in list(q.get("hatch", {}).items()):
            self.taken = [e for e in self.taken if not (e[3] == "ladder" and e[1] == phi and e[0] in (k, k + 1))]
            best = None
            for d in sorted(range(-180, 180, 5), key=abs):
                a = (phi + d + 180) % 360 - 180
                if "open" in q and abs(a) > 100:
                    continue
                room = min([apart(b, a) * (self.r - self.thick[kk]) * 0.86 / 57.3 - h for kk, b, h, kind in self.taken if kk in (k, k + 1) and kk < len(self.thick)] or [9.0])
                cost = max(0.0, 0.46 - room) * 100 + abs(d) * 0.05
                if "over" in q and k == len(self.floors) - 2:
                    cost += sum(max(0.0, 62 - apart(a, j["phi"])) for j in self.joins)
                if k + 1 < len(self.thick):
                    spots = [self.flat((0, 0), 0) + self.dir(b) * (self.r - self.thick[k + 1]) for kk, b, h, kind in self.taken if kk == k + 1 and kind == "door"]
                    hole = self.flat((0, 0), 0) + self.dir(a) * ((self.r - self.thick[k]) * (0.52 if q["ceil"][k] == "vault" else 0.86) - 0.33)
                    for i, one in enumerate(spots):
                        for two in spots[:i]:
                            u = np.clip((hole - one) @ (two - one) / max(1e-6, (two - one) @ (two - one)), 0, 1)
                            cost += max(0.0, 0.95 - np.hypot(*(one + (two - one) * u - hole))) * 30
                if best is None or cost < best[0]:
                    best = (cost, a, room)
            q["hatch"] = {**q["hatch"], k: best[1]}
            for i, half in ((k, 0.42), (k + 1, 0.5)):
                if i < len(self.thick):
                    self.taken.append((i, best[1], half, "ladder"))
            if best[2] < 0.3 and os.environ.get("FORM_TALK"):
                print("   ", self.name, "ladder", k, "stands close, room", round(best[2], 2))

    def cheek(self, k, m, near=0.2, wide=0.42, proud=0.25):
        leg = max((j["leg"] for j in self.joins), key=lambda q: float(q.along @ self.dir(m)) if q.index == 2 else -9)
        y = self.floors[k]
        uv = np.array([math.sin(deg(m)), math.cos(deg(m))]) * self.reach(m, float(np.mean(self.off(y + 1))))
        s = float((self.flat(uv, y) - leg.a) @ leg.along)
        at = lambda u, o, v: tuple(np.insert(leg.a + leg.along * u + leg.out * (leg.thick / 2 + o), 1, v))
        r, v = self.w.rng(f"tower cheek {self.id}"), y - 3.4
        while v < y + 2.1:
            tall = min(r.uniform(0.28, 0.42), y + 2.12 - v) if y + 2.12 - v > 0.6 else y + 2.12 - v
            e = r.uniform(0.0, 0.05)
            self.stone(hull([at(u, o, h) for u in (s + near, s + near + wide + e) for o in (-0.7, proud + r.uniform(0.0, 0.015)) for h in (v - 0.01, v + tall)]), chip=(0.008, 0.025), broken=0.0)
            v += tall
        self.works.add(hull([at(u, o, h) for u in (s + near, s + near + wide) for o, h in ((-0.7, v - 0.03), (proud - 0.02, v - 0.03), (-0.7, v + 0.42), (-0.1, v + 0.42))]), DRESSED)

    def fixed(self, k, m, a, over):
        y = self.floors[k]
        mouth = np.array([math.sin(deg(m)), math.cos(deg(m))]) * self.reach(m, float(np.mean(self.off(y + 1))))
        way = np.array([math.sin(deg(a)), math.cos(deg(a))])
        uv = mouth - way * (mouth @ way)
        e = uv + way * self.edge(uv, a, -self.thick[k])
        at, v = self.flat(mouth, y), self.dir(a)
        return m, a, math.degrees(math.atan2(e[0], e[1])), float(self.w.ground(*(at + v * 0.6))) + over

    def aim(self, k, phi, over=2.5, turns=None):
        y, t = self.floors[k], self.thick[k]
        best = None
        ring_ = self.shape.ring(0.0)
        one, two = ring_ - np.roll(ring_, 1, 0), np.roll(ring_, -1, 0) - ring_
        bent = np.abs(np.degrees(np.arctan2(one[:, 0] * two[:, 1] - one[:, 1] * two[:, 0], (one * two).sum(1))))
        sharp = ring_[bent > 24]
        for d in (0, -6, 6, -12, 12, -18, 18, -25, 25, -32, 32):
            for turn in turns or (0, -12, 12, -18, 18, -25, 25):
                cost = abs(d) + (0 if turns else 0.6 * abs(turn))
                if best is not None and cost >= best[0]:
                    continue
                m, a = phi + d, phi + d + turn
                far = self.reach(m, float(np.mean(self.off(y + 1))))
                mouth = np.array([math.sin(deg(m)), math.cos(deg(m))]) * far
                way = np.array([math.sin(deg(a)), math.cos(deg(a))])
                uv = mouth - way * (mouth @ way)
                if len(sharp) and np.hypot(*(sharp - mouth).T).min() < 0.42:
                    continue
                if any(apart(m, s[0]) * self.r / 57.3 < s[1] / 2 + 0.42 for s in self.q.get("strips", [])):
                    continue
                if np.hypot(*uv) > (self.r - t) * 0.86 and self.shape.kind != "square" and not self.shape.front:
                    continue
                room = self.edge(uv, a, -t)
                e = uv + way * room
                b = math.degrees(math.atan2(e[0], e[1]))
                if not self.free(k, b, 0.58, True) or self.crossed(b, 0.5, y, y + 2.1) or self.crossed(m, 0.2, y, y + 2.1):
                    continue
                if not self.free(k, b, 0.45):
                    cost += 10
                p, v = self.flat(mouth, y), self.dir(a)
                g = max(float(self.w.ground(*(p + v * z + np.array([-v[1], v[0]]) * w))) for z in (0.4, 0.9, 1.5) for w in (-0.5, 0, 0.5))
                need = g + over
                if need > y + 1.42:
                    continue
                if any(np.hypot(*(p - c)) < r_ + 0.3 and low < y + 1.9 and high > y for c, r_, low, high in self.own):
                    continue
                clear = view(self.w.ground, p, v, max(need, y + 0.35), self.id, self.own)
                if clear < 5.5:
                    continue
                cost += max(0.0, 12 - clear) * 1.5
                if best is None or cost < best[0]:
                    best = (cost, m, a, b, need)
        return None if best is None else (best[1], best[2], best[3], best[4])

    def door(self, frame, wide, tall, d0, d1, y, name, face, kind="door"):
        d0, d1 = min(d0, d1), max(d0, d1)
        self.works.cut(frame.arch(wide, tall, d0, d1, y))
        p = frame.p(0, d1, y)
        self.w.place(kind, f"{self.name} {name}", p, face, (wide, tall))

    def body(self):
        q, top = self.q, self.top
        style = q["crown"]
        ys = [self.base]
        lift = self.rng.uniform(1.5, 2.1)
        while ys[-1] + lift < top - 1.35:
            ys.append(ys[-1] + lift)
            lift = self.rng.uniform(1.6, 2.3)
        bands = [self.floors[k] for k in q.get("strings", [])] + ([self.floors[q["sill"]] + 0.62] if "sill" in q else [])
        keep = [self.splay, self.sunk]
        ys = [y for y in ys if all(abs(y - v) > 0.3 for v in keep)] + [v for v in keep if self.base + 0.5 < v < top - 1.5]
        if "swell" in q:
            a, b = q["swell"][0] + plan.LIFT, q["swell"][1] + plan.LIFT
            ys = [y for y in ys if y < a - 0.3 or y > b + 0.3]
        marks = [(y, 0) for y in ys if all(abs(y - v) > 0.45 for v in bands)] + [(v + d, e * self.broken(n)) for n, v in enumerate(bands) for d, e in BANDS[BELTS.get(self.id, ("hollow",))[n % len(BELTS.get(self.id, "h"))]]]
        if "swell" in q:
            for i in range(4):
                v = a + (b - a) * i / 4
                rough = lambda: self.scatter(self.rng, -0.03, 0.022)
                marks += [(v, (-0.02 if i else 0.0) + rough() * bool(i)), (v + 0.07 + self.rng.uniform(0, 0.03), 0.055 + rough()), (v + (b - a) / 4 - 0.09, 0.02 + rough())]
            marks.append((b + 0.05, 0.0))
        ledges = [(v + plan.LIFT, out) for v, out in q.get("ledges", [])]
        for v, out in ledges:
            marks = [(y, e) for y, e in marks if abs(y - v) > 0.3] + [(v - 0.02, 0.0), (v + 0.1, 0.0)]
        jag = self.scatter(self.w.rng(f"tower bench {self.id}"), 0.25, 1.3) if q.get("bench") else 1.0
        apron = lambda y: sum(out * jag for v, out in ledges if y < v)
        if "raised" in q:
            v = q["raised"] + plan.LIFT + MERLON
            marks = [(y, e) for y, e in marks if abs(y - v) > 0.35] + [(v - 0.09, 0.0), (v + 0.02, 0.0)]
        marks.sort(key=lambda m: m[0])
        sunk = lambda ring, y: ring + np.outer(self.settling(), (0, 1, 0)) if any(abs(y - v) < 0.43 for v in bands) else ring
        rings = [sunk(self.ring(np.minimum(self.off(y) + e + self.rough(y) + apron(y), 0.79), y), y) for y, e in marks]
        lip = 0.0
        self.wall = 0.46 if style == "mach" else PARAPET
        if style == "mach":
            lip = 0.74
            a = self.off(top - 0.9)
            tip = a * 0.3 + lip
            self.works.add(skin(rings + [self.ring(a, top - 1.3), self.ring(self.off(top - 0.1), top)]), STONE)
            self.machicolation(a, tip)
            rings = [self.ring(tip - 0.03, top - 0.30), self.ring(tip, top - 0.24), self.ring(tip, top + 0.7)]
        elif style in ("corbel", "roof"):
            lip = 0.34 if style == "corbel" else 0.10
            a = self.off(top - 0.9)
            tip = a * 0.3 + lip
            if self.id in (1, 11):
                rings += [self.ring(a, top - 0.52), self.ring(tip - 0.02, top - 0.49), self.ring(tip, top - 0.3), self.ring(tip, top - 0.02)]
                self.table(a, tip)
            elif style == "corbel":
                rings += [self.ring(a, top - 0.8), self.ring(a + (tip - a) * 0.5, top - 0.77), self.ring(a + (tip - a) * 0.5, top - 0.53), self.ring(tip, top - 0.5), self.ring(tip, top - 0.02)]
            elif self.id == 5:
                rings += [self.ring(a, top - 0.5), self.ring(tip + 0.04, top - 0.47), self.ring(tip + 0.04, top - 0.16), self.ring(tip, top - 0.13), self.ring(tip, top - 0.02)]
            else:
                rings += [self.ring(a, top - 0.95), self.ring(a + lip * 0.45, top - 0.62), self.ring(a + lip * 0.5, top - 0.52), self.ring(tip, top - 0.26), self.ring(tip, top - 0.02)]
        elif style == "robbed":
            a = self.off(top - 0.5)
            self.works.add(skin(rings + [self.ring(a, top - 0.42), self.ring(a, top - 0.05)]), dict(side="wall_face", top="paving", bottom="wall_face"))
            self.lip = 0.0
            self.trim()
            return
        else:
            lip = self.swell(top)
            a = self.off(top - 0.5) - lip
            if q.get("bare"):
                rings += [self.ring(a + lip, top - 0.3)]
            else:
                rings += [self.ring(a + lip + out, top + d) + np.outer(self.settling(), (0, 1, 0)) for d, out in CORNICE[self.id]] + [self.ring(a * 0.4 + lip, top - 0.07) + np.outer(self.settling(), (0, 1, 0))]
        self.lip = lip
        tip = a * 0.3 + lip
        crest = np.array([0.05 * hum(k * 0.9 * self.rows / self.shape.n, 300 + self.id) for k in range(self.shape.n)])
        rings.append(self.ring(tip, top + 1.5))
        high = self.ring(tip - 0.01, top + MERLON - 0.16)
        high[:, 1] += crest
        ridge = self.ring(tip - self.wall * 0.62, top + MERLON)
        ridge[:, 1] += crest
        rings += [high, ridge]
        band = skin(rings)
        if style == "mach":
            band = band - skin([self.ring(tip - self.wall, top - 1), self.ring(tip - self.wall, top + 3)])
        if "raised" in q:
            band, new = band.split_by_plane((0, 1, 0), q["raised"] + plan.LIFT + MERLON - 0.04)[::-1]
            self.works.add(new, dict(side="dressed", top="wall_top", bottom="dressed"))
        self.works.add(band, STONE)
        edges = [(v, *max(BANDS[BELTS.get(self.id, ("hollow",))[n % len(BELTS.get(self.id, "h"))]], key=lambda m: m[1])) for n, v in enumerate(bands)]
        for v, d, e in edges:
            self.nibble(v + d, e)
        if self.id in CORNICE and style not in ("mach", "corbel", "roof", "robbed") and not q.get("bare"):
            d, e = max(CORNICE[self.id], key=lambda m: m[1])
            self.nibble(top + d, e + lip * 0.6, lip * 0.0 + e)
        self.trim()
        if "raised" in q:
            self.ghosts()

    def nibble(self, y, out, proud=None):
        r = self.w.rng(f"tower nibble {self.id} {round(y, 2)}")
        proud = out if proud is None else proud
        turn, a = 57.3 / self.r, r.uniform(0, 8)
        face = lambda e: lambda q: float(np.interp(q % 360, *self.turnoff(y))) + e
        while a < 356:
            half = r.uniform(0.04, 0.2) * turn
            deep = min(proud - 0.005, r.uniform(0.02, 0.075))
            if deep > 0.012:
                high = r.uniform(0.04, 0.1)
                self.works.cut(hull(self.sector((a,), y + r.uniform(-0.03, 0.03), face(out - deep)) + [v for h in (-high, high) for v in self.sector((a - half * r.uniform(0.6, 1), a + half), y + h, face(out + 0.05))]), "dressed")
            a += r.uniform(0.35, 1.5) * turn

    def trim(self):
        q, top = self.q, self.top
        if LAID:
            self.plinth()
        for way, wide, low, high, proud in q.get("mends", []) if LAID else []:
            self.mend(self.angle(np.array(way, float)), wide, self.base if low < 0 else low, high, proud)
        if "scar" in q and LAID:
            self.scar(*q["scar"])
        for k, phi in q.get("plugs", {}).items():
            self.plug(k, phi)
        if "breach" in q:
            self.breach()
        if "rebuilt" in q and LAID:
            self.rebuilt()
        for n, spec in enumerate(q.get("ghost", [])):
            self.blind(n, *spec)
        if q.get("clasps"):
            self.clasps()
        if "strips" in q:
            self.strips(q["strips"])
        if "prow" in q:
            self.prow(q["prow"])
        if q.get("holes"):
            self.putlogs(q["holes"])
        if "corner" in q:
            u, v = q["corner"]["at"]
            f = Frame(self.flat((u, v), top), self.o)
            half = 1.62
            low = [f.p(s, d, self.base) for s in (-half - 0.3, half + 0.3) for d in (-half - 0.3, half + 0.3)]
            mid = [f.p(s, d, self.floors[0] + 1.6) for s in (-half, half) for d in (-half, half)]
            end = [f.p(s, d, top + 2.45) for s in (-half + 0.08, half - 0.08) for d in (-half + 0.08, half - 0.08)]
            self.works.add(hull(low + mid), STONE)
            self.works.add(hull(mid + end), STONE)
            self.works.add(hull([f.p(s, d, top + 2.45) for s in (-half - 0.1, half + 0.1) for d in (-half - 0.1, half + 0.1)] + [f.p(s, d, top + 2.57) for s in (-half - 0.12, half + 0.12) for d in (-half - 0.12, half + 0.12)] + [f.p(0, 0, top + 4.1)]), "roof")
        if "turret" in q:
            self.turret_body()

    def ghosts(self):
        y0 = self.q["raised"] + plan.LIFT
        r = self.w.rng(f"tower ghosts {self.id}")
        phi = -118 + r.uniform(0, 8)
        turn = 57.3 / self.r
        while phi < 118:
            gap = r.uniform(0.62, 0.86)
            a, b = phi, phi + gap * turn
            sill = y0 + BREAST + r.uniform(-0.05, 0.05)
            deep = r.uniform(0.11, 0.15)
            face = lambda v, o: lambda c: float(np.interp(c % 360, *self.turnoff(v))) + o
            top = y0 + MERLON + 0.1
            self.works.cut(hull(self.sector((a, b), sill + r.uniform(-0.02, 0.02), face(sill, -deep)) + self.sector((a, b), top, face(sill, -deep)) + self.sector((a, b), sill - 0.05, face(sill, 0.3)) + self.sector((a, b), top, face(sill, 0.3))), dict(side="dressed", top="dressed", bottom="dressed"))
            phi = b + r.uniform(1.25, 2.1) * turn
        for i, phi in enumerate((-38, 47)):
            far = self.reach(phi, float(np.mean(self.off(y0))))
            f = Frame(self.flat((0, 0), y0), self.dir(phi))
            long = (0.42, 0.24)[i]
            self.works.add(f.hull([(s, d, y0 + v) for s, d, v in ((-0.12, far - 0.3, -0.12), (0.12, far - 0.3, -0.12), (-0.12, far - 0.3, 0.16), (0.12, far - 0.3, 0.16), (-0.1, far + long, -0.06), (0.09, far + long + 0.06, -0.05), (-0.09, far + long - 0.05, 0.12), (0.1, far + long, 0.1))]), DRESSED)

    def course(self, y0, y1, a, b, out, deep, kind, low=None, high=None):
        n = max(1, int(math.ceil(abs(b - a) * self.r / 57.3 / 0.95)))
        cuts = np.linspace(a, b, n + 1)
        if self.shape.kind == "square":
            cuts = np.unique(np.r_[cuts, [c for c in (-135, -45, 45, 135) if a + 1 < c < b - 1]])
        if self.shape.front:
            rear = math.degrees(math.atan2(self.r, -self.back))
            cuts = np.unique(np.r_[cuts, [c for c in (-rear, -45, 45, rear) if a + 1 < c < b - 1]])
        if self.shape.kind == "block":
            cuts = np.unique(np.r_[cuts, [c for c in (-157.5, -90, 0, 90, 157.5) if a + 1 < c < b - 1]])
        face = lambda v, o: lambda c: float(np.interp(c % 360, *self.turnoff(v))) + o
        for c0, c1 in zip(cuts, cuts[1:]):
            pair = (c0 - 0.02, c1 + 0.02)
            yield hull(self.sector(pair, y0, face(y0, out)) + self.sector(pair, y1, face(y1, out)) + self.sector(pair, y0, face(y0, deep)) + self.sector(pair, y1, face(y1, deep)))

    def rebuilt(self):
        low, a, b = self.q["rebuilt"]
        r, y = self.w.rng(f"tower rebuilt {self.id}"), low + plan.LIFT
        turn, left, right, first = 57.3 / self.r, 0.0, 0.0, True
        end = self.top - 0.56
        while y < end - 0.05:
            tall = r.uniform(0.44, 0.58)
            tall = end - y if end - y - tall < 0.3 else tall
            for piece in self.course(y, y + tall + 0.004, a + (r.uniform(0.5, 1.4) * turn if first else 0), b - (r.uniform(0.5, 1.4) * turn if first else 0), 0.065 + r.uniform(-0.007, 0.007), -0.4, "dressed"):
                self.works.add(piece, dict(side="dressed", top="dressed", bottom="dressed"))
            first, y = False, y + tall

    def breach(self):
        phi, wide, high, slant = self.q["breach"]
        r = self.w.rng(f"tower breach {self.id}")
        low, turn = self.top - high, 57.3 / self.r
        y, left, right = low, -0.35 * turn, 0.45 * turn
        rows = []
        while y < self.top + MERLON + 0.7:
            tall = r.uniform(0.26, 0.42)
            t = min(1.0, (y - low) / (high * 0.94))
            aim0, aim1 = -wide * (0.5 - slant) * t ** 0.8, wide * (0.5 + slant) * t ** 1.25
            if r.random() < 0.72:
                left = (aim0 - 0.3) * turn + r.uniform(-0.34, 0.34) * turn
            if r.random() < 0.72:
                right = (aim1 + 0.3) * turn + r.uniform(-0.34, 0.34) * turn
            if y > self.top - 0.5:
                left, right = (rows[-1][2] - phi, rows[-1][3] - phi) if rows[-1][0] > self.top - 0.8 else (left, right)
            rows.append((y, y + tall, phi + left, phi + right))
            y += tall
        for y0, y1, a, b in rows:
            for piece in self.course(y0 - 0.004, y1 + 0.004, a, b, 0.9, -0.075 + r.uniform(-0.006, 0.006), "dressed"):
                self.works.cut(piece, dict(side="dressed", top="dressed", bottom="dressed"))
        self.patch = (rows[-1][2], rows[-1][3])
        for y in np.arange(low + 1.1, self.top - 0.7, 1.35):
            row = min(rows, key=lambda q: abs((q[0] + q[1]) / 2 - y))
            for c in np.arange(row[2] + 9, row[3] - 7, 21):
                f = Frame(self.flat((0, 0), y), self.dir(c))
                far = self.reach(c, float(np.interp(c % 360, *self.turnoff(y))))
                if all(apart(c, m) * self.r / 57.3 > 0.7 for k, _, m, *_ in self.sights if self.floors[k] - 0.6 < y < self.floors[k] + 2.2):
                    self.works.cut(f.box(-0.06, 0.06, far - 0.36, far + 0.4, y, y + 0.13), OPEN)

    def broken(self, n):
        r = self.w.rng(f"tower band {self.id} {n}")
        uv = self.shape.ring(0.0)
        phi = np.degrees(np.arctan2(uv[:, 0], uv[:, 1]))
        out = np.ones(self.shape.n)
        for _ in range(int(r.integers(1, 3))):
            at, half = r.uniform(-120, 120), r.uniform(0.5, 1.0) * 57.3 / self.r
            out[np.abs((phi - at + 180) % 360 - 180) < half] = 0.0
        return out

    def sector(self, phis, y, off):
        out = []
        c = self.flat((0, 0), y)
        for a in phis:
            d = self.dir(a)
            e = self.reach(a, 0.0)
            v = c + d * (e + (off(a) if callable(off) else off))
            out.append((v[0], y, v[1]))
        return out

    def plinth(self):
        g = self.outside
        r = self.w.rng(f"tower footing {self.id}")
        uv = self.shape.ring(0.0)
        phi = np.degrees(np.arctan2(uv[:, 0], uv[:, 1])) % 360
        order = np.argsort(phi)
        around, land = np.r_[phi[order][-1] - 360, phi[order], phi[order][0] + 360], np.r_[g[order][-1], g[order], g[order][0]]
        a = r.uniform(0, 40)
        stop = a + 354
        while a < stop - 9:
            b = min(stop, a + r.uniform(24, 74) * 4.4 / self.r)
            mid = (a + b) / 2
            open_ = all(apart(mid, q["phi"]) > 26 + (b - a) / 2 for q in self.joins)
            spots = np.interp(np.linspace(a, b, 7) % 360, around, land)
            y = float(np.percentile(spots, 70)) + r.uniform(0.02, 0.2)
            if open_ and r.random() < 0.45 and y < self.splay - 0.9:
                self.flayed(r, mid, (b - a) / 2, spots, y)
            a = b + r.uniform(1.5, 9)

    def flayed(self, r, mid, half, spots, y):
        turn, floor_ = 57.3 / self.r, float(np.min(spots)) - 0.25
        high = min(self.splay - 0.4, y + r.uniform(0.5, 1.5))
        face = lambda v, e: lambda q: min(float(np.interp(q % 360, *self.turnoff(v))) + e, 0.79)
        pits, stones, v = [], [], floor_
        while v < high:
            tall = r.uniform(0.2, 0.34)
            t = max(0.0, (v - floor_) / (high - floor_))
            a, b = (mid + way * half * (1 - 0.7 * t ** 1.4) * r.uniform(0.62, 1.12) for way in (-1, 1))
            c = a
            while c < b - 0.2 * turn:
                d = c + r.uniform(0.32, 0.85) * turn
                pits.append(hull(self.sector((c, d), v, face(v, 0.1)) + self.sector((c, d), v + tall, face(v + tall, 0.1)) + self.sector((c, d), v, face(v, -0.1)) + self.sector((c, d), v + tall, face(v + tall, -0.1))))
                if r.random() > 0.07 + 0.2 * t:
                    e, pair = -r.uniform(0.02, 0.05), (c - 0.02, d + 0.02)
                    block = hull(self.sector(pair, v - 0.01, face(v, e)) + self.sector(pair, v + tall + 0.01, face(v + tall, e)) + self.sector(pair, v - 0.01, face(v, -0.7)) + self.sector(pair, v + tall + 0.01, face(v + tall, -0.7)))
                    self.chips += 1
                    stones.append(wear.worn(block, f"tower {self.id} foot {self.chips}", self.dir((c + d) / 2), 0.0, 0.0, (0.012, 0.04), 0.08))
                c = d
            v += tall
        for _ in range(int(r.integers(2, 5))):
            c = mid + r.choice([-1, 1]) * half * r.uniform(0.5, 1.15)
            v, wide, tall, deep = y + r.uniform(0.3, 1.0) * (high - y + 0.5), r.uniform(0.14, 0.3) * turn, r.uniform(0.18, 0.28), r.uniform(0.03, 0.055)
            pits.append(hull([q for v_, k in ((v, r.uniform(0.75, 1)), (v + tall, r.uniform(0.75, 1))) for e in (0.1, -deep) for q in self.sector((c - wide * k, c + wide * k), v_, face(v_, e))]))
        self.works.cut(many(pits), "lower_course")
        for m in stones:
            self.works.add(m, dict(side="lower_course", top="lower_course", bottom="lower_course"))

    def wander(self, y):
        if self.shape.kind != "square" and self.shape.n > 20 and not self.shape.eight:
            return 0.0
        return np.array([0.055 * hum(y * 0.21 + k * 2.3, 610 + self.id) for k in range(self.shape.n)])

    def settling(self):
        return np.array([0.045 * (hum(k * 7.0 / self.shape.n, 700 + self.id) - hum(0.0, 700 + self.id) * (1 - k / self.shape.n) - hum(7.0, 700 + self.id) * k / self.shape.n) for k in range(self.shape.n)])

    def mend(self, phi, wide, low, high, proud):
        r = self.w.rng(f"tower mend {self.id} {round(phi)}")
        y, turn = low, 57.3 / self.r
        sway, long, edge = 0.0, high - low, [wide / 2, wide / 2]
        while y < high - 0.2:
            tall = min(high - y, r.uniform(0.27, 0.5) if y > self.sunk - 0.5 else self.sunk - y + 0.1)
            t = (y - low) / long
            taper = 1.0 if wide > 1.6 and low < self.sunk else 0.45 + 0.75 * math.sin(math.pi * min(1.0, t * 0.9 + 0.08))
            sway = min(0.5, max(-0.5, sway + r.uniform(-0.17, 0.17)))
            for i in (0, 1):
                if r.random() < 0.7:
                    edge[i] = max(0.16, wide / 2 * taper * r.uniform(0.72, 1.3) + r.uniform(-0.12, 0.16))
            if r.random() > 0.1 or y < self.sunk:
                for piece in self.course(y, y + tall + 0.004, phi + (sway - edge[0]) * turn, phi + (sway + edge[1]) * turn, proud + r.uniform(-0.012, 0.012), -0.45, "block"):
                    self.works.add(piece, dict(side="block", top="block", bottom="block"))
            y += tall

    def turnoff(self, y):
        uv = self.shape.ring(0.0)
        a = np.degrees(np.arctan2(uv[:, 0], uv[:, 1])) % 360
        order = np.argsort(a)
        a, v = a[order], self.off(y)[order]
        return np.r_[a[-1] - 360, a, a[0] + 360], np.r_[v[-1], v, v[0]]

    def scar(self, phi, high):
        r = self.w.rng(f"tower scar {self.id}")
        y, k = float(np.median(self.outside)) + 0.4, 0
        while y < high:
            tall = r.uniform(0.3, 0.46)
            if r.random() > 0.14:
                half = [math.degrees(v / self.r) for v in (0.24, (0.52 if k % 2 else 0.26) + r.uniform(-0.05, 0.08))]
                out = r.uniform(0.05, 0.11)
                cuts = np.linspace(phi - half[0], phi + half[1], 3)
                face = lambda a: float(np.interp(a % 360, *self.turnoff(y))) + out
                self.works.add(hull(self.sector(cuts, y, face) + self.sector(cuts, y + tall - 0.03, face) + self.sector(cuts, y, -0.4) + self.sector(cuts, y + tall - 0.03, -0.4)), dict(side="block", top="block", bottom="block"))
            y += tall
            k += 1

    def plug(self, k, phi):
        r = self.w.rng(f"tower plug {self.id} {k}")
        y = self.floors[k] + 0.35
        f = Frame(self.flat((0, 0), y), self.dir(phi))
        far = self.reach(phi, float(np.mean(self.off(y + 0.6))))
        g = self.w.ground(*f.p(0, far + 0.6, 0)[::2])
        y = max(y, g + 0.9)
        self.works.cut(f.hull([(s, d, v) for d in (far - r.uniform(0.09, 0.13), far + 0.4) for s, v in ((-0.13, y), (0.14, y), (-0.05, y + 1.25), (0.055, y + 1.3))]), dict(side="dressed", top="dressed", bottom="rubble"))

    def table(self, a, tip):
        r = self.w.rng(f"tower table {self.id}")
        phi, turn = r.uniform(0, 20), 57.3 / self.r
        stop = phi + 360 - 0.5 * turn
        while phi < stop:
            half = r.uniform(0.11, 0.15)
            if not ("turret" in self.q and apart(phi, self.q["turret"]["phi"]) < 20) and r.random() > 0.04:
                f = Frame(self.flat((0, 0), self.top), self.dir(phi))
                face, far = self.reach(phi, float(np.interp(phi % 360, *self.turnoff(self.top - 0.9)))), self.reach(phi, float(np.mean(tip)))
                low = -0.5 - r.uniform(0.27, 0.34)
                if self.id == 1:
                    low, half = -0.5 - r.uniform(0.3, 0.42), half + 0.035
                    far = far if r.random() > 0.17 else face + r.uniform(0.09, 0.15)
                    self.stone(f.hull([(s, d, self.top + v) for s in (-half, half) for d, v in ((face - 0.3, low), (face - 0.3, -0.41), (face + 0.06, low), (max(face + 0.08, far - 0.13), low), (far - 0.03, low + 0.1), (far - 0.03, -0.41))]), f, vary=0.04)
                    phi += r.uniform(0.62, 1.0) * turn
                    continue
                self.stone(f.hull([(s, face - 0.3, self.top + v) for s in (-half, half) for v in (low, -0.41)] + [(s, d, self.top + v) for s in (-half, half) for d, v in ((face + 0.05, low), (far - 0.07, -0.68), (far - 0.03, -0.6), (far - 0.03, -0.41))]), f, vary=0.04)
            phi += r.uniform(0.56, 0.7) * turn

    def blind(self, n, phi, y, wide, tall, kind):
        r = self.w.rng(f"tower blind {self.id} {n}")
        y += plan.LIFT
        far = self.reach(phi, float(np.interp(phi % 360, *self.turnoff(y + 1))))
        f = Frame(self.flat((0, 0), y), self.dir(phi))
        rise = {"round": wide / 2, "flat": 0.03, "point": wide * 0.6}.get(kind, wide * 0.25)
        deep = r.uniform(0.09, 0.13)
        self.works.cut(f.arch(wide, tall, far - deep, far + 0.7, y, rise=rise, point=kind == "point"), dict(side="dressed", top="dressed", bottom="dressed"))
        if LAID:
            self.stone(f.box(-wide / 2 - 0.16, wide / 2 + 0.2, far - 0.3, far + 0.018, y - 0.2, y + 0.004), f, vary=0.0, broken=0.0)
        v = y if LAID else y + tall
        while v < y + tall - rise - 0.15:
            t = r.uniform(0.26, 0.42)
            for side in (-1, 1):
                long = r.uniform(0.2, 0.46)
                self.stone(f.box(*sorted((side * wide / 2, side * (wide / 2 + long))), far - 0.3, far + r.uniform(0.006, 0.02), v, v + t - 0.012), f, vary=0.0, chip=(0.006, 0.022), broken=0.0)
            v += t
        if kind == "round":
            for s in (-wide / 2 - 0.1, wide / 2 + 0.06):
                self.works.add(f.hull([(s + e, d, y + h) for e in (-0.12, 0.12) for d, h in ((far - 0.3, -0.62), (far - 0.3, -0.3), (far + r.uniform(0.16, 0.24), -0.4), (far + 0.34, -0.31))]), DRESSED)

    def machicolation(self, a, tip):
        n, feet = int(round(TAU * self.r / 0.74)), []
        shift = self.rng.uniform(0, 360)
        for i in range(n):
            phi = shift + 360 * i / n + self.rng.uniform(-1.0, 1.0)
            if "turret" in self.q and abs((phi - self.q["turret"]["phi"] + 180) % 360 - 180) < 17:
                continue
            f = Frame(self.flat((0, 0), self.top), self.dir(phi))
            face, half = self.reach(phi, float(np.mean(a))), self.rng.uniform(0.115, 0.16)
            steps = ((-1.12, -0.68, 0.05, 0.42), (-0.7, -0.25, 0.42, 0.73)) if self.id == 4 else ((-1.28, -0.94, 0.05, 0.27), (-0.95, -0.61, 0.27, 0.50), (-0.62, -0.25, 0.50, 0.73))
            lost = i in ((4, 5, 17) if self.id == 4 else (9,))
            for low, high, d0, d1 in steps[: 1 if lost else 3]:
                if not lost and self.id == 13 and i == 20:
                    low, d0 = low + 0.05, d1 - 0.02
                side, d1 = half + self.rng.uniform(-0.012, 0.012), d1 - (self.rng.uniform(0.0, 0.035) if high < -0.3 else 0.0)
                self.stone(f.hull([(s, face - 0.35, self.top + v) for s in (-side, side) for v in (low, high)] + [(s, face + d, self.top + v) for s in (-side, side) for d, v in ((d0, low), (d1 - 0.05, low + (0.09 if self.id != 4 else 0.2)), (d1, low + (0.2 if self.id != 4 else 0.3)), (d1, high))]), f, vary=0.03)
            if self.id == 4:
                feet.append((phi, math.degrees(half / self.r)))
        spot = lambda g, d, v: (lambda q: (q[0], self.top + v, q[1]))(self.flat((0, 0), self.top) + self.dir(g) * (self.reach(g, float(np.mean(a))) + d))
        block = lambda g0, g1, v0, v1: self.works.add(hull([spot(g, d, v) for d in (0.46, 0.735) for g, low in ((g0, v0), (g1, v1)) for v in (low, -0.26)]), DRESSED)
        for (p0, h0), (p1, h1) in zip(feet, feet[1:] + [(feet[0][0] + 360, feet[0][1])] if feet else []):
            g0, g1 = p0 + h0 + 0.35, p1 - h1 - 0.35
            block(p0 - h0 * 0.0, g0 + 0.05, -0.62, -0.62)
            block(g1 - 0.05, p1 + h1 * 0.0, -0.62, -0.62)
            rise = self.rng.uniform(0.2, 0.25)
            line = [(g0 + (g1 - g0) * (1 - math.cos(math.pi * i / 5)) / 2, -0.61 + rise * math.sin(math.pi * i / 5)) for i in range(6)]
            for (u0, v0), (u1, v1) in zip(line, line[1:]):
                block(u0 - 0.03, u1 + 0.03, v0, v1)
        self.w.place("drain", f"{self.name} dropping slots", (self.at[0], self.top, self.at[1]), self.o, (0.27, 0.44))

    def strips(self, rows):
        r = self.w.rng(f"tower strips {self.id}")
        low = float(np.median(self.outside))
        for phi, wide, deep, share in rows:
            end = low + (self.top - 1.3 - low) * share
            cuts = [end] if share < 0.6 else [low + (end - low) * r.uniform(0.38, 0.58), end]
            y0 = self.base
            for i, y1 in enumerate(cuts):
                out = deep * (1.0 - 0.42 * i / max(1, len(cuts) - 1) if len(cuts) > 1 else 1.0)
                half = wide / 2 - 0.05 * i
                last = i == len(cuts) - 1
                slope = r.uniform(0.5, 0.8) if last else r.uniform(0.26, 0.4)
                back = 0.02 if last else deep * 0.58 - 0.02
                rings = []
                n = max(2, int(round((y1 - y0) / 2.4)) + 1)
                for y in list(np.linspace(y0, y1, n)) + [y1 + slope]:
                    f = Frame(self.flat((0, 0), y), self.dir(phi))
                    d = self.reach(phi, float(np.interp(phi % 360, *self.turnoff(y))))
                    e = min(d + (back if y > y1 else out + r.uniform(-0.012, 0.012)) + (0.12 * max(0.0, (low + 1.6 - y) / 1.6) if i == 0 else 0.0), self.r + 0.8)
                    rings.append([f.p(-half, d - 0.45, y), f.p(half, d - 0.45, y), f.p(half, e, y), f.p(-half, e, y)])
                self.works.add(skin(rings), dict(side="wall_face", top="dressed", bottom="wall_face"))
                y0 = y1 - 0.05

    def prow(self, spec):
        k, j = spec
        j = max(1, int(round(j * self.shape.n / self.rows)))
        stop = self.floors[k] + 0.4
        side = 360 * j / self.shape.n
        rings = []
        ys = list(np.linspace(self.base, stop, 9)) + [stop + 0.9, stop + 2.1]
        for y in ys:
            off = self.off(y)
            skin_ = self.ring(off, y)
            r = self.r + float(np.mean(off[[j, -j]]))
            t = 0.0 if y <= stop else (y - stop) / 2.3
            tip = r * (1 + (1 / math.cos(deg(side)) - 1) * (1 - t)) + 0.02 * hum(y, 31)
            half = (r / math.cos(deg(side * 0.5))) * (1 - t) + (r - 0.02) * t
            c = self.flat((0, 0), y)
            put = lambda phi, d: (c[0] + self.dir(phi)[0] * d, y, c[1] + self.dir(phi)[1] * d)
            rings.append([tuple(skin_[-j]), put(-side * 0.5, half), put(-1.2, tip), put(1.2, tip), put(side * 0.5, half), tuple(skin_[j]), put(side * 0.4, r - 0.9), put(-side * 0.4, r - 0.9)])
        self.works.add(skin(rings), STONE)

    def clasps(self):
        r = self.w.rng(f"tower clasps {self.id}")
        low = self.floors[0]
        for n, (u, v) in enumerate(((-1, 1), (1, 1), (-1, -1))):
            f = Frame(self.flat((0, 0), low), self.o)
            e, wide = self.r, r.uniform(1.45, 1.85)
            top = self.top - (1.6, 3.4, 2.3)[n]
            tall = top - low
            marks = [low + tall * (0.33, 0.24, 0.4)[n], low + tall * (0.72, 0.62, 0.78)[n], top]
            box = lambda grow, y, trim=0.0: [(s, d, y) for s in (u * (e - wide + trim), u * (e + grow)) for d in (v * (e - wide + trim), v * (e + grow))]
            y0, out, trim = self.base, 0.74, 0.0
            for i, y1 in enumerate(marks):
                near = out - (0.12 if i == 0 else 0.03)
                self.works.add(f.hull(box(out, y0, trim) + box(near, y1, trim)), STONE)
                step = near - (0.17, 0.15, near - 0.02)[i]
                self.works.add(f.hull(box(near, y1 - 0.02, trim) + box(max(0.03, step), y1 + (0.42, 0.36, 0.75)[i], trim + 0.05)), DRESSED)
                y0, out, trim = y1, max(0.03, step), trim + 0.05

    def putlogs(self, share):
        y = self.floors[0] + 1.2
        row = 0
        while y < self.top - 1.9:
            phi = -100 + 11 * (row % 2) + self.rng.uniform(-5, 5)
            while phi < 104:
                f = Frame(self.flat((0, 0), y), self.dir(phi))
                g = self.w.ground(*f.p(0, self.r + 1, 0)[::2])
                clear = all(apart(phi, p) * self.r / 57.3 > 0.75 for k, _, p, *_ in self.sights + self.fan if self.floors[k] - 0.6 < y < self.floors[k] + 2.2)
                if self.q["latrine"] and apart(phi, self.q["latrine"][1]) * self.r / 57.3 < 1.2:
                    clear = False
                if "prow" in self.q and abs(phi) < 27 and y < self.floors[self.q["prow"][0]] + 3:
                    clear = False
                if self.rng.random() < share and y > g + 1.6 and clear:
                    far = self.reach(phi, float(np.mean(self.off(y))))
                    a, b = self.rng.uniform(0.055, 0.075), self.rng.uniform(0.12, 0.16)
                    self.works.cut(f.box(-a, a, far - self.rng.uniform(0.3, 0.42), far + 0.4, y, y + b), OPEN)
                phi += self.rng.uniform(26, 36) * 4.4 / self.r
            y += self.rng.uniform(1.25, 1.5)
            row += 1

    def light(self, k, phi):
        y, t = self.floors[k], self.thick[k]
        f = Frame(self.flat((0, 0), y), self.dir(phi))
        far = self.reach(phi, float(np.mean(self.off(y + 1.5))))
        room = self.reach(phi, -t if self.shape.kind != "dee" else -0.95)
        wide, tall = self.rng.uniform(0.34, 0.5), self.rng.uniform(0.9, 1.15)
        sill = y + self.rng.uniform(1.0, 1.25)
        for v in self.breaks():
            if sill - 0.25 < v < sill + tall + 0.28:
                tall = min(tall, max(0.85, v - 0.3 - y - 0.62))
                sill = v - 0.3 - tall if v - 0.3 - tall > y + 0.55 else v + 0.3
        self.works.cut(f.arch(1.0 + wide * 0.4, 2.02 - 0.42, room - 0.4, far - 0.45, y + 0.45, rise=0.35), HOLLOW, self.works.room)
        if self.id in FRAMED:
            self.frame(f, k, wide, tall, far, sill)
        self.works.cut(f.arch(wide, tall, far - 0.5, far + 0.5, sill, sides=6), OPEN)
        self.w.place("slit", f"{self.name} window {k}", f.p(0, far, sill), f.f, (wide, tall))

    def frame(self, f, k, wide, tall, far, sill):
        if not LAID:
            return
        r = self.w.rng(f"tower frame {self.id} {k}")
        out = FRAMED[self.id]
        face = lambda s: far + out - (s * s / (2 * self.r) if self.shape.kind != "square" and not self.shape.front else 0.0)
        block = lambda s0, s1, y0, y1: self.stone(f.hull([(s, d, y) for e in (r.uniform(-0.004, 0.004),) for s in (s0, s1) for d in (far - 0.3, face(s) + e) for y in (y0, y1)]), f, vary=0.0, chip=(0.006, 0.022), broken=0.0)
        half, y, n = wide / 2, sill - 0.004, 0
        block(-half - r.uniform(0.12, 0.2), half + r.uniform(0.12, 0.2), sill - r.uniform(0.14, 0.2), sill)
        while y < sill + tall - 0.1:
            t = min(r.uniform(0.24, 0.4), sill + tall - y)
            for side in (-1, 1):
                long = (0.3 if (n + (side > 0)) % 2 else 0.17) + r.uniform(-0.03, 0.05)
                block(*sorted((side * (half - 0.03), side * (half + long))), y, y + t - 0.004)
            y += t
            n += 1
        block(-half - r.uniform(0.2, 0.3), half + r.uniform(0.2, 0.3), sill + tall - 0.02, sill + tall + r.uniform(0.2, 0.27))

    def beacon(self):
        k, phi, up = self.q["beacon"]
        y, t = self.floors[k], self.thick[k]
        f = Frame(self.flat((0, 0), y), self.dir(phi))
        far, room = self.reach(phi, float(np.mean(self.off(y + up + 0.5)))), self.reach(phi, -t)
        self.works.cut(f.arch(1.22, 2.08, room - 0.4, far - 0.52, y + 0.02, rise=0.3), HOLLOW, self.works.room)
        self.works.cut(f.arch(0.7, 1.1, far - 0.6, far + 0.5, y + up, rise=0.16, sides=6), OPEN)
        self.works.add(f.hull([(s_, far + d, y + v) for s_ in (-0.06, 0.06) for d, v in ((-0.97, 2.3), (-0.83, 2.3), (-0.95, 1.84), (-0.87, 1.84))]), STONE, self.works.room)
        self.works.add(f.box(-0.05, 0.05, far - 0.95, far - 0.76, y + 1.8, y + 1.88), STONE, self.works.room)
        self.works.add(f.box(-0.02, 0.05, far - 0.24, far - 0.17, y + up - 0.05, y + up + 1.15), "lead")
        self.w.place("lamp", f"{self.name} window lamp", f.p(0, far - 0.82, y + 1.55), f.f, (0.7, 1.1))
        self.w.place("window", f"{self.name} lamp window", f.p(0, far, y + up), f.f, (0.7, 1.1))

    def pit(self):
        uv, phi = self.q["pit"]
        y = self.floors[0]
        c = self.flat(np.array(uv), y)
        ring = lambda r, v: [(c[0] + r * (1 + 0.04 * hum(k * 1.1, 77)) * math.cos(TAU * k / 12), y + v, c[1] + r * (1 + 0.04 * hum(k * 0.9, 78)) * math.sin(TAU * k / 12)) for k in range(12)]
        self.works.cut(skin([ring(1.12, -3.2), ring(1.2, -3.0), ring(1.17, -1.95), ring(0.86, -1.3), ring(0.42, -0.86), ring(0.3, -0.7), ring(0.31, 0.4)]), HOLLOW, self.works.room)
        self.deep = [self.works.hollows[-1]]
        f = Frame(c, self.dir(phi))
        far = self.edge(np.array(uv), phi, float(np.mean(self.off(y + 0.8))))
        self.works.cut(f.hull([(s_, d, y + v) for s_ in (-0.045, 0.045) for d, v in ((0.75, -1.38), (0.75, -1.06), (far + 0.45, 0.78), (far + 0.45, 0.98))]), OPEN)
        g = Frame(c, self.dir(phi + 64))
        self.works.add(g.box(-0.36, 0.42, 0.42, 1.19, y - 0.03, y + 0.07), "timber", self.works.room)
        self.works.add(g.box(-0.52, 0.55, 0.74, 0.84, y + 0.03, y + 0.155), "timber", self.works.room)
        for a in (-1, 1):
            self.works.add(g.box(0.5 * a - 0.05, 0.5 * a + 0.05, -0.09, 0.09, y - 0.05, y + 0.1), "lead", self.works.room)
        self.w.place("pit", f"{self.name} pit", (c[0], y, c[1]), g.f, (0.6, 3.2))
        self.w.place("vent", f"{self.name} pit air slit", f.p(0, far, y + 0.7), f.f, (0.09, 0.2))

    def side_door(self):
        k, phi = self.q["side"]
        y, t = self.floors[k], self.thick[k]
        f = Frame(self.flat((0, 0), y), self.dir(phi))
        far, room = self.reach(phi, float(np.mean(self.off(y)))), self.reach(phi, -t)
        self.works.cut(self.behind(f, *self.dims(1.12, 2.05), room - 0.4, far - 0.42, y), HOLLOW, self.works.room)
        self.works.cut(self.arch(f, 0.9, 1.95, far - 0.5, far + 0.4, y), HOLLOW)
        self.w.door(f"{self.name} high door", f.p(0, far - 0.42, y), f.f, self.dims(0.9, 1.95), bar=-1)
        self.leaf("high door", f, self.dims(0.9, 1.95), self.dims(1.12, 2.05), far - 0.42, y, heavy=True)
        piece = f"tower/{self.id}/stair"
        r = self.rng
        way = -1
        g = lambda s, d: self.w.ground(*f.p(way * s, d, 0)[::2])
        a, b = far + 0.02, far + 1.32
        deck = y - 0.03
        parts = []
        put = parts.append
        box = lambda s0, s1, d0, d1, y0, y1: f.box(*sorted((way * s0, way * s1)), d0, d1, y0, y1)
        hang = lambda pts: f.hull([(way * s, d, v) for s, d, v in pts])
        post = lambda s, d, top: put(box(s - 0.09, s + 0.09, d - 0.09, d + 0.09, g(s, d) - 0.45, top))
        run = 0.262
        def stage(s0, s1, top):
            n = max(3, int(round((s1 - s0) / 0.26)))
            for i in range(n):
                p, q = s0 + (s1 - s0) * i / n, s0 + (s1 - s0) * (i + 1) / n
                put(box(p, q - 0.012, a + 0.03, b + r.uniform(-0.02, 0.04), top - 0.07, top))
            for d in (a + 0.2, b - 0.16):
                put(box(s0 - 0.12, s1 + 0.12, d - 0.08, d + 0.08, top - 0.27, top - 0.06))
            for s in (s0 + 0.1, s1 - 0.1):
                for d in (a + 0.2, b - 0.16):
                    post(s, d, top - 0.2)
                put(hang([(s + e, d, v) for e in (-0.05, 0.05) for d, v in ((a + 0.26, top - 1.9), (a + 0.26, top - 1.7), (b - 0.2, top - 0.4), (b - 0.2, top - 0.2))]))
                put(box(s - 0.05, s + 0.05, b - 0.21, b - 0.11, top - 0.1, top + 1.04))
            put(box(s0, s1, b - 0.205, b - 0.125, top + 0.93, top + 1.03))
        def flight(s0, top, count, rise, foot):
            low = top - (count + 1) * rise
            end = s0 + count * run
            for d in (a + 0.12, b - 0.1):
                put(hang([(s0 + v, d + e, h) for e in (-0.045, 0.045) for v, h in ((-0.06, top - 0.06), (-0.06, top - 0.4), (count * run + (0.3 if foot else 0.05), low - 0.12 - (0 if foot else 0.2)), (count * run + (0.06 if foot else 0.05), low + 0.02))]))
            for i in range(count):
                h = top - (i + 1) * rise
                put(box(s0 + i * run - 0.02, s0 + i * run + run - 0.012, a + 0.1, b - 0.08, h - 0.065, h - r.uniform(0, 0.008)))
            for i in range(4, count - 2, 6):
                h = top - (i + 1) * rise
                put(box(s0 + i * run - 0.05, s0 + i * run + 0.05, b - 0.17, b - 0.07, h - 0.3, h + 1.0))
            put(hang([(s0 + v, b - 0.12 + e, h + z) for e in (-0.035, 0.035) for z in (0, 0.09) for v, h in ((-0.12, top + 0.93), (count * run + (-0.25 if foot else 0.1), low + rise + 0.95 - (0 if foot else rise)))]))
            return end, low
        stage(-1.0, 1.1, deck)
        mid = (a + b) / 2
        ends = []
        s, top = 1.1, deck
        count = 0
        while top - (count + 1) * 0.2 > g(s + (count + 0.5) * run, mid) + 0.12 and count < 80:
            count += 1
        split = 0
        if count > 20:
            shift = 1.35
            count = 0
            while top - (count + 1) * 0.2 > g(s + shift + (count + 0.5) * run, mid) + 0.12 and count < 80:
                count += 1
            split = count // 2 + 1
        foot = g(s + (1.35 if split else 0) + (count + 0.5) * run, mid)
        rise = (deck - foot) / (count + 1)
        line = [(-0.2, y), (s, deck)]
        if split:
            s, top = flight(s, deck, split - 1, rise, False)
            stage(s, s + 1.35, top)
            line += [(s, top), (s + 1.35, top)]
            s, top = flight(s + 1.35, top, count - split, rise, True)
        else:
            s, top = flight(s, deck, count, rise, True)
        line.append((s + 0.4, foot))
        self.works.add(f.hull([(way * v, d, h) for v, d in ((s - 0.12, a - 0.05), (s + 0.46, a + 0.04), (s + 0.5, b + 0.02), (s - 0.1, b + 0.1)) for h in (foot - 0.75, foot + 0.03)]), STAIRS, piece)
        self.w.add(many(parts), "timber", piece)
        self.w.place("stair", f"{self.name} timber stair", f.p(way * s, mid, foot), -f.r * way, (1.0, deck - foot))
        self.w.way(f"{self.name} timber stair", [f.p(way * v, mid, h) + (1.0, 2.2) for v, h in line[::-1]] + [f.p(0, far - 0.4, y) + (0.9, 1.95), f.p(0, room - 0.5, y) + (1.0, 2.0)])

    def hood(self):
        k, phi = self.q["side"]
        y = self.floors[k] + 2.35
        f = Frame(self.flat((0, 0), y), self.dir(phi))
        far = self.reach(phi, float(np.mean(self.off(y))))
        piece = f"tower/{self.id}/stair"
        for s_ in (-0.78, 0.74):
            self.works.add(f.hull([(s_ + e, far + d, y + v) for e in (-0.06, 0.06) for d, v in ((-0.25, 0.62), (-0.25, 0.76), (1.2, 0.05), (1.2, 0.19))]), "timber", piece)
            self.works.add(f.hull([(s_ + e, far + d, y + v) for e in (-0.05, 0.05) for d, v in ((-0.2, -0.75), (-0.2, -0.6), (0.92, 0.1), (1.06, 0.1))]), "timber", piece)
        self.works.add(f.hull([(s_, far + d, y + v) for s_ in (-1.05, 1.0) for d, v in ((-0.2, 0.75), (-0.2, 0.86), (1.36, 0.10), (1.36, 0.19))]), "roof", piece)

    def hoarding(self):
        a, b = self.q["hoard"]
        arc = self.r + self.lip
        def at(s, o, y):
            phi = math.degrees(s / arc)
            q = self.flat((0, 0), y) + self.dir(phi) * (self.reach(phi, self.lip) + o)
            return (q[0], y, q[1])
        mid = hoard(self.works.add, self.works.cut, at, math.radians(a) * arc, math.radians(b) * arc, self.top, self.rng, self.wall, True)
        self.works.cut(hull([at(mid + e, o, self.top + v) for e in (-0.41, 0.39) for o in (-self.wall - 0.3, 0.3) for v in (0.545, 2.26)]), DRESSED)
        for m in (0.62, 1.75):
            u = math.radians(b) * arc + m
            q = [at(u + e, o, self.top + v) for e in (-0.105, 0.105) for o in (-0.045 - self.rng.uniform(0, 0.03), 0.3) for v in (0.28, 0.5)]
            self.works.cut(hull(q), dict(side="dressed", top="dressed", bottom="rubble"))
        for o0, o1, v in ((-0.06, 0.345, 0.552),):
            self.works.add(hull([at(mid + e, o, self.top + h) for e in (-0.52, 0.5) for o in (o0, o1) for h in (v - 0.075, v)]), "timber")
        q = at(0, 0.7, self.top + 0.55)
        self.w.place("walk", f"{self.name} hoarding", q, self.s, (0.85, 1.75))

    def turret_place(self):
        q = self.q["turret"]
        bore = q.get("bore", 0.95)
        far = self.r + 0.8 - bore - 0.6
        d = np.array([math.sin(deg(q["phi"])), math.cos(deg(q["phi"]))])
        return d * far, bore

    def turret_body(self):
        q = self.q["turret"]
        uv, bore = self.turret_place()
        wall = bore + 0.6
        end = self.floors[q["to"]] + (2.5 if q["cap"] == "house" else 2.3)
        n = q.get("sides", 32)
        o = self.dir(q["phi"])
        turn, grow = (math.atan2(o[1], o[0]) + math.pi / n, 1 / math.cos(math.pi / n)) if n < 12 else (0.0, 1.0)
        def ring(r, y, pull=0.0):
            c = self.flat(uv * (1 - pull), y)
            return [(c[0] + r * grow * math.cos(turn + TAU * k / n), y, c[1] + r * grow * math.sin(turn + TAU * k / n)) for k in range(n)]
        g = self.w.ground(*self.flat(uv, 0))
        rings = [ring(wall, self.base), ring(wall, g - 0.2), ring(wall - 0.02, g + 0.8)]
        y = g + 2.0
        while y < end - 1:
            rings.append(ring(wall - 0.02 + 0.012 * hum(y, self.id), y))
            y += self.rng.uniform(1.2, 1.7)
        rings.append(ring(wall - 0.03, end))
        self.works.add(skin(rings), STONE)
        top = q.get("top", q["cap"])
        if top == "house":
            self.works.add(skin([ring(wall + 0.17, end - 0.02), ring(wall + 0.2, end + 0.1), ring(wall * 0.62, end + 1.15), ring(0.09, end + 2.5)]), "roof")
        elif top == "spike":
            self.works.add(skin([ring(wall - 0.02, end - 0.3), ring(wall + 0.12, end - 0.16), ring(wall + 0.14, end + 0.04), ring(wall - 0.02, end + 0.14)]), DRESSED)
            self.works.add(skin([ring(wall - 0.06, end + 0.1), ring(wall * 0.55, end + 1.55), ring(0.1, end + 3.15)]), DRESSED)
            self.works.add(skin([ring(0.06, end + 2.9), ring(0.17, end + 3.12), ring(0.19, end + 3.24), ring(0.05, end + 3.5)]), DRESSED)
        elif top == "pent":
            c = np.array(self.flat(uv, end))
            low = [np.array(v) for v in ring(wall + 0.16, end - 0.04)]
            rise = lambda v: end + 0.09 + 0.62 * (wall + 0.16 - (np.array([v[0], v[2]]) - c) @ o)
            self.works.add(hull([tuple(v) for v in low] + [(v[0], rise(v), v[2]) for v in low]), "roof")
        elif top == "stepped":
            for i, (r, a, b) in enumerate(((wall + 0.13, -0.05, 0.2), (wall - 0.26, 0.18, 0.46), (wall - 0.62, 0.44, 0.7), (wall - 0.98, 0.68, 0.93))):
                self.works.add(skin([ring(r, end + a), ring(r - 0.03, end + b - 0.07), ring(r - 0.16, end + b)]), "roof")
        else:
            self.works.add(skin([ring(wall + 0.14, end - 0.02), ring(wall + 0.16, end + 0.1), ring(wall * 0.55, end + 0.75, 0.16), ring(0.1, end + 1.35, 0.3)]), "roof")

    def room(self, k):
        a, b, t = self.floors[k], self.floors[k + 1], self.thick[k]
        if self.shape.kind == "dee":
            inner = Shape("stall" if self.shape.front else "dee", self.r - t, self.back - 1.05, self.rows - 5)
        elif self.shape.kind == "block":
            inner = Shape("block", self.r - t)
        elif self.shape.kind == "round":
            inner = Shape("round", self.r - t, 0, 16 if self.shape.eight else max(14, self.rows - 6), self.shape.eight and k > 0)
        else:
            inner = Shape("square", self.r - t)
        wave = np.array([0.02 * hum(i * 0.8, 500 + self.id * 9 + k) for i in range(inner.n)])
        ring = lambda off, y: self.ring(wave + off, y, inner)
        ceil = self.q["ceil"][k]
        wide = self.r - t
        if ceil == "vault":
            crown = b - 0.42
            spring = max(a + 1.35, crown - min(1.5, wide * 0.72))
            rings = [ring(0, a), ring(0, (a + spring) / 2), ring(0, spring)]
            for i in range(1, 6):
                h = math.pi / 2 * i / 6
                rings.append(ring(-wide * (1 - math.cos(h)), spring + (crown - spring) * math.sin(h)))
            rings.append(ring(-wide * 0.93, crown))
            void = skin(rings)
        else:
            void = skin([ring(0, a), ring(0, (a + b) / 2), ring(0, b)])
        if "turret" in self.q and k < self.q["turret"]["to"] + (1 if self.q["turret"]["cap"] == "lean" else 0):
            uv, bore = self.turret_place()
            c = self.flat(uv, a)
            void = void - round_((c[0], c[1]), bore + 0.36, a - 1, b + 1, sides=14)
        if "corner" in self.q:
            c = self.flat(np.array(self.q["corner"]["at"]), a)
            void = void - round_((c[0], c[1]), 0.95 + 0.4, a - 1, b + 1, sides=14)
        return void, inner

    def rooms(self):
        self.voids = []
        for k in range(len(self.floors) - 1):
            void, inner = self.room(k)
            self.voids.append((void, inner))
            self.works.cut(void, HOLLOW)
            wide = 2 * (self.r - self.thick[k])
            tall = self.floors[k + 1] - self.floors[k] - (0.42 if self.q["ceil"][k] == "vault" else 0.45)
            deep = wide if self.shape.kind != "dee" else wide / 2 + self.back - 1.05
            self.w.room(f"{self.name} floor {k}", (self.at[0], self.floors[k], self.at[1]), (wide, deep), tall, int(wide * deep * 0.6))

    def gap(self):
        if not self.joins:
            return 1, -self.back
        j = min((q for q in self.joins if q["leg"].ring != "terrace"), key=lambda q: abs(q["walk"] - self.floors[-3 if "raised" in self.q else -2]))
        end = (j["leg"].a if j["end"] == 0 else j["leg"].b) + j["leg"].out * self.q.get("mid", -0.28)
        k = min(range(1, len(self.floors)), key=lambda i: abs(self.floors[i] - np.mean([q["walk"] for q in self.joins])))
        return k, float((end - self.at) @ self.o)

    def rear(self):
        half, top = self.q["open"] / 2, self.top
        r, back = self.w.rng(f"tower rear {self.id}"), self.back
        inner = back - 1.05
        kw, mid = self.gap()
        f = Frame(self.flat((0, 0), self.floors[1]), self.o)
        robbed = self.q["crown"] == "robbed"
        raised = "raised" in self.q
        last = len(self.floors) - 2 - raised
        head = self.floors[last + 1] - 0.5 if raised else top - 0.52
        if raised:
            self.works.cut(f.arch(2 * half, head + 0.04 - self.floors[1], -back - 1.4, -inner + 0.35, self.floors[1], rise=0.66), dict(side="rubble", top="dressed", bottom="paving"))
        else:
            self.works.cut(f.box(-half, half, -back - 1.4, -inner + 0.35, self.floors[1], top + 3.5 if robbed else head), dict(side="rubble", top="wall_top", bottom="paving"))
        if not robbed and not raised:
            self.works.cut(f.box(-half + 0.2, half - 0.25, -back - 1.4, -back + 1.2, top + 0.02, top + 3.5), dict(side="rubble", top="wall_top", bottom="paving"))
            if self.id == 8:
                for d, v in ((-back + 0.04, 0.0), (-back + 0.4, 0.02)):
                    self.works.add(f.box(-half - 0.36, half + 0.36, d - 0.16, d + 0.16, head - 0.27 + v, head + 0.06), "timber")
            for d in (-back + 0.2, -back + 0.58):
                self.works.add(f.box(-half - 0.3, half + 0.3, d - 0.13, d + 0.13, head - 0.02, head + 0.27), "timber")
            for v in (0.5, 1.0):
                v += r.uniform(-0.06, 0.06)
                self.works.add(f.hull([(q, -back + 0.3 + g, top + v + e + z) for q, e in ((-half + 0.05, 0.0), (half - 0.1, r.uniform(-0.05, 0.05))) for g in (-0.04, 0.04) for z in (-0.05, 0.05)]), "timber", f"tower/{self.id}/screen")
        piece = f"tower/{self.id}/screen"
        for k in range(1, last + 1):
            y, up = self.floors[k], (head if k == last else self.floors[k + 1] - 0.3)
            if robbed and k == len(self.floors) - 2:
                up = top - 0.36
            if k > 1:
                self.works.add(f.box(-half - 0.25, half + 0.25, -back + 0.3, -back + 0.56, y - 0.36, y - 0.09), "timber")
                if k != kw:
                    n = 5
                    for i in range(n):
                        a = -back + 0.26 + (back - inner + 0.12) * i / n
                        self.works.add(f.box(-half - 0.04, half + 0.04, a, a + (back - inner + 0.12) / n - 0.012, y - 0.075, y + r.uniform(-0.006, 0.006)), "timber")
            shut_ = self.q.get("shut", "boards")
            if shut_ == "none":
                self.w.cut(f.box(-half, half, -back - 1.35, -inner + 0.3, y + 0.01, up), "opening", f"tower/{self.id}", "built")
                continue
            if shut_ == "boards":
                d = -back + 0.42
                base = y - (0.1 if k == 1 else 0.0)
                posts = [-half + 0.07, half * r.uniform(-0.35, -0.15), half * r.uniform(0.35, 0.5), half - 0.07]
                for p in posts:
                    self.works.add(f.box(p - 0.06, p + 0.06, d - 0.06, d + 0.06, base, up + 0.02), "timber", piece)
                if k:
                    e = r.uniform(0.92, 1.02)
                    self.works.add(f.hull([(q, d + g, y + e + v + z) for q, v in ((posts[1], 0.0), (posts[2], r.uniform(-0.05, 0.05))) for g in (-0.035, 0.035) for z in (-0.045, 0.045)]), "timber", piece)
                for v in (0.12, 1.12, up - y - 0.1):
                    if v < up - y:
                        for a, b in zip(posts, posts[1:]):
                            if a == posts[1] and v < 1.9 and v > 0.2:
                                continue
                            self.works.add(f.box(a, b, d - 0.045, d + 0.045, y + v - 0.05, y + v + 0.05), "timber", piece)
                for a, b in ((posts[0], posts[1]), (posts[2], posts[3])):
                    n = max(2, int(round((b - a) / 0.25)))
                    for i in range(n):
                        p, q = a + (b - a) * i / n, a + (b - a) * (i + 1) / n
                        if r.random() < 0.08:
                            continue
                        self.works.add(f.box(p + 0.004, q - 0.004, d - 0.115, d - 0.04, y + r.uniform(0.02, 0.06), y + (1.75 if k % 2 else up - y - 0.06) + r.uniform(-0.09, 0.05)), "timber", piece)
            else:
                self.closing(shut_, f, r, k, y, up, half, back, inner, piece, kw)

    def closing(self, how, f, r, k, y, up, half, back, inner, piece, kw):
        wood = lambda *q, name=piece: self.works.add(f.box(*q), "timber", name)
        d = -back + 0.42
        if how == "stone":
            rows, v = [], y - 0.12
            self.works.add(f.box(-half - 0.2, half + 0.2, -back + 0.2, -back + 0.66, y - (0.12 if k == 1 else 0.4), up + 0.12), dict(side="wall_face", top="wall_top", bottom="wall_face"), piece)
            c, wide = half * (0.34 if k % 2 else -0.3), r.uniform(0.6, 0.74)
            low = y + r.uniform(0.86, 1.02)
            head_ = min(low + r.uniform(0.95, 1.15), up - 0.25)
            self.works.cut(f.box(c - wide / 2, c + wide / 2, -back - 0.3, -back + 0.8, low, head_), OPEN)
            self.works.add(f.box(c - wide / 2 - 0.2, c + wide / 2 + 0.16, -back + 0.17, -back + 0.6, head_ - 0.05, min(head_ + 0.2, up - 0.02)), DRESSED, piece)
            self.w.place("slit", f"{self.name} back window {k}", f.p(c, -back + 0.2, low), -f.f, (wide, 1.0))
            return
        if how == "rail":
            for s in (-half + 0.08, half * r.uniform(-0.1, 0.15), half - 0.08):
                wood(s - 0.06, s + 0.06, d - 0.06, d + 0.06, y - 0.1, y + r.uniform(1.0, 1.12))
            for v in (0.5, 0.94):
                self.works.add(f.hull([(s, d + g, y + v + e + z) for s, e in ((-half - 0.12, r.uniform(-0.03, 0.03)), (half + 0.12, r.uniform(-0.03, 0.03))) for g in (0.03, 0.1) for z in (-0.045, 0.045)]), "timber", piece)
            if k == 2:
                n = 6
                for s in (-half + 0.18, 0.1, half - 0.18):
                    wood(s - 0.09, s + 0.09, -back - 1.02, -back + 1.0, y - 0.3, y - 0.08)
                    self.works.add(f.hull([(s + e, q, y + v) for e in (-0.06, 0.06) for q, v in ((-back - 0.78, -0.3), (-back - 0.92, -0.3), (-back + 0.06, -1.2), (-back + 0.06, -1.02))]), "timber", piece)
                for i in range(n):
                    q0 = -back - 1.0 + 1.05 * i / n
                    wood(-half - 0.04 + r.uniform(-0.05, 0.05), half + 0.04 + r.uniform(-0.05, 0.05), q0, q0 + 1.05 / n - 0.012, y - 0.085, y + r.uniform(-0.006, 0.006))
                for s in (-half + 0.18, 0.1, half - 0.18):
                    wood(s - 0.05, s + 0.05, -back - 0.98, -back - 0.88, y - 0.1, y + 1.05)
                for v in (0.52, 0.98):
                    wood(-half + 0.1, half - 0.1, -back - 0.97, -back - 0.9, y + v - 0.045, y + v + 0.045)
            return
        if how == "sockets":
            for v in (y - 0.34, y + 1.32):
                for side in (-1, 1):
                    q = v + r.uniform(-0.07, 0.07)
                    self.works.cut(f.box(*sorted((side * (half - 0.05), side * (half + 0.24))), -back + 0.26, -back + 0.5, q, q + 0.24), dict(side="rubble", top="rubble", bottom="rubble"))
            for side in (-1, 1):
                v = y + r.uniform(0.0, 0.3)
                while v < up - 0.2:
                    t = r.uniform(0.22, 0.42)
                    if r.random() < 0.55:
                        self.works.cut(f.box(*sorted((side * (half - 0.05), side * (half + r.uniform(0.07, 0.26)))), -back - 0.3, -back + r.uniform(0.24, 0.6), v, v + t), dict(side="rubble", top="rubble", bottom="rubble"))
                    v += t
            wood(-half - 0.1, half + 0.1, -back + 0.62, -back + 0.7, y + 0.93, y + 1.02)
            return
        out = -back - 0.02
        for s in (-half - 0.12, half * -0.05, half + 0.12):
            wood(s - 0.08, s + 0.08, out - 0.24, -back + 0.5, y - 0.28, y - 0.08)
        for v0, v1 in ((-0.08, 0.1), (up - y - 0.16, up - y + 0.02)):
            wood(-half - 0.22, half + 0.22, out - 0.18, out - 0.02, y + v0, y + v1)
        posts = [-half - 0.14, -half * 0.42 + r.uniform(-0.08, 0.08), half * 0.3 + r.uniform(-0.08, 0.08), half + 0.14]
        for s in posts:
            wood(s - 0.075, s + 0.075, out - 0.17, out - 0.03, y + 0.05, up - 0.1)
        mid = y + r.uniform(1.0, 1.12)
        wood(posts[0], posts[-1], out - 0.16, out - 0.04, mid - 0.06, mid + 0.06)
        hole = 1 if k % 2 else 2
        for i, (s0, s1) in enumerate(zip(posts, posts[1:])):
            for v0, v1, low in ((y + 0.08, mid, True), (mid, up - 0.12, False)):
                if i == hole and not low:
                    wood(s0, s1, out - 0.15, out - 0.05, v1 - 0.32, v1 - 0.22)
                    self.w.place("slit", f"{self.name} back window {k}", f.p((s0 + s1) / 2, out - 0.1, v0 + 0.06), -f.f, (round(s1 - s0 - 0.15, 2), round(v1 - v0 - 0.4, 2)))
                    continue
                self.works.add(f.hull([(s, q + g * r.uniform(-0.008, 0.008), v) for s in (s0, s1) for q, g in ((out - 0.135, 1), (out - 0.065, 1)) for v in (v0, v1)]), "wall_face", piece)
            if i != hole:
                flip = 1 if i else -1
                self.works.add(f.hull([(s + e, q, v) for s, v in (((s0 + 0.05) if flip > 0 else (s1 - 0.05), y + 0.08), ((s1 - 0.05) if flip > 0 else (s0 + 0.05), mid)) for e in (-0.055, 0.055) for q in (out - 0.165, out - 0.05)]), "timber", piece)
        if up > self.top - 1.0:
            self.works.add(f.hull([(s, q, up + v) for s in (-half - 0.3, half + 0.3) for q, v in ((-back + 0.1, 0.4), (-back + 0.1, 0.3), (out - 0.46, -0.02), (out - 0.46, 0.06))]), "roof", piece)

    def bridge(self):
        kw, mid = self.gap()
        y = self.floors[kw]
        r = self.w.rng(f"tower planks {self.id}")
        f = Frame(self.flat((0, 0), y), self.o)
        long = 1.42
        a, odd = mid - 0.62, False
        if self.id != 8:
            stone = self.id == 3
            self.works.add(f.box(-long, long, mid - 0.64, mid + 0.64, y - (0.14 if stone else 0.03), y + (0.03 if stone else 0.045)), "paving" if stone else "timber", f"tower/{self.id}/planks")
            for s in (-0.7, 0.72) if not stone else ():
                self.works.add(f.box(s - 0.09, s + 0.09, mid - 0.74, mid + 0.7, y + 0.03, y + 0.075), "timber", f"tower/{self.id}/planks")
        while a < mid + 0.6 and self.id == 8:
            wide = r.uniform(0.22, 0.31)
            slip, skew = r.uniform(-0.09, 0.09), r.uniform(-0.03, 0.03)
            lift = 0.028 if odd else 0.0
            odd = not odd
            self.works.add(f.hull([(s_, d + skew * (1 if s_ > 0 else -1), y + v) for s_ in (-long + slip, long + slip) for d in (a, a + wide + 0.05) for v in (-0.02, 0.05 + lift)]), "timber", f"tower/{self.id}/planks")
            a += wide
        self.w.place("walk", f"{self.name} loose planks", f.p(0, mid, y + 0.05), self.s, (1.2, 2.0))

    def boards(self):
        for k, ceil in enumerate(self.q["ceil"]):
            if ceil != "beam":
                continue
            if "open" in self.q and k + 1 == self.gap()[0]:
                self.halffloor(k)
                continue
            y, wide = self.floors[k + 1], self.r - self.thick[k]
            inner = self.voids[k][1]
            low = self.floors[k + 1] - self.floors[k] < 3
            deep, tall = (0.24, 0.2) if low else (0.30, 0.26)
            across = self.rng.uniform(0, 180) if self.shape.kind == "round" else 0
            if self.q["hearth"] and self.q["hearth"][0] == k and self.shape.kind == "round":
                h = self.q["hearth"]
                clear = lambda g: min(apart(g + e, h[1]) for e in (25, -25, 155, -155)) * wide / 57.3 - h[2] / 2
                across = next((across + g for g in (0, 15, -15, 30, -30, 45, -45, 60, -60) if clear(across + g) > 0.4), across)
            f = Frame(self.flat((0, 0), y), self.dir(across))
            self.works.add(skin([self.ring(0.14, y - 0.075, inner), self.ring(0.14, y, inner)]), dict(side="timber", top="timber", bottom="timber"))
            place = [-wide * 0.42, wide * 0.42] if wide > 2 else [0.05]
            for p in place:
                p += self.rng.uniform(-0.08, 0.08)
                long = math.sqrt(max(0.3, wide * wide - p * p)) + 0.28 if self.shape.kind == "round" else wide + 0.28
                self.works.add(f.box(p - deep / 2, p + deep / 2, -long, long, y - 0.19 - tall, y - 0.17), "timber")
                self.w.place("beam", f"{self.name} beam {k}", f.p(p, 0, y - 0.19 - tall), f.f, (deep, 2 * long))
            n = max(3, int(2 * wide / 0.62))
            for i in range(n):
                p = -wide + (i + 0.5) * 2 * wide / n + self.rng.uniform(-0.05, 0.05)
                long = math.sqrt(max(0.1, wide * wide - p * p)) + 0.14 if self.shape.kind == "round" else wide + 0.14
                self.works.add(f.box(-long, long, p - 0.065, p + 0.065, y - 0.2, y - 0.07), "timber")

    def halffloor(self, k):
        y, wide = self.floors[k + 1], self.r - self.thick[k]
        inner = self.voids[k][1]
        kw, mid = self.gap()
        f = Frame(self.flat((0, 0), y), self.o)
        lip = mid + 0.7
        front = f.box(-9, 9, lip, 9, y - 1, y + 1)
        self.works.add(skin([self.ring(0.14, y - 0.075, inner), self.ring(0.14, y, inner)]) ^ front, dict(side="timber", top="timber", bottom="timber"))
        for d in (lip + 0.14, min(lip + 1.35, wide * 0.72)):
            half = math.sqrt(max(0.2, wide * wide - max(0.0, d) ** 2)) + 0.3
            self.works.add(f.box(-half, half, d - 0.13, d + 0.13, y - 0.36, y - 0.17), "timber")
        n = max(4, int(2 * wide / 0.6))
        for i in range(n):
            p = -wide + (i + 0.5) * 2 * wide / n
            far = math.sqrt(max(0.05, wide * wide - p * p)) + 0.14
            if far > lip + 0.3:
                self.works.add(f.box(p - 0.06, p + 0.06, lip + 0.02, far, y - 0.18, y - 0.07), "timber")
        for side in (-1, 1):
            a, b = sorted((side * 1.1, side * (wide + 0.3)))
            self.works.add(f.box(a, b, mid - 0.72, mid + 0.76, y - 0.34, y - 0.004), DRESSED)
            c, e = sorted((side * 1.32, side * (wide + 0.3)))
            self.works.add(f.box(c, e, mid - 0.6, mid + 0.56, y - 0.72, y - 0.33), DRESSED)

    def slit(self, k, name, mouth, phi, need):
        y, t = self.floors[k], self.thick[k]
        inner = -t
        far_ = self.reach(mouth, float(np.mean(self.off(y + 1))))
        e = np.array([math.sin(deg(mouth)), math.cos(deg(mouth))]) * far_
        v_ = np.array([math.sin(deg(phi)), math.cos(deg(phi))])
        uv = e - v_ * (e @ v_)
        f = Frame(self.flat(uv, y), self.dir(phi))
        skin_, room = self.edge(uv, phi, float(np.mean(self.off(y + 1)))) - self.recessed(mouth, y + 1), self.edge(uv, phi, inner)
        r = self.rng
        screen = min(r.uniform(0.42, 0.56), (skin_ - room) * 0.5)
        kink = [v for v in self.breaks() if y + 0.35 < v < y + 2.05]
        if kink:
            skin_ = min(self.edge(uv, phi, float(np.mean(self.off(max(kink) + 0.12)))), skin_)
        face = skin_ - screen
        g = self.w.ground(*f.p(0, skin_ + 1.0, 0)[::2])
        fall = min(1.45, max(0.35, (y + 1.45 - g) / (screen + 1.0))) * r.uniform(0.7, 1.0)
        storey = self.floors[k + 1] - y
        way = (self.id * 2 + k) % 3
        flat_ = self.q["ceil"][k] == "beam"
        wide = r.uniform(1.06, 1.3) if way else r.uniform(0.9, 1.05)
        tall = min(storey - 0.72, r.uniform(2.5, 2.8)) if way == 1 and flat_ and storey > 3.2 else r.uniform(1.97, 2.3) if storey > 3 else r.uniform(1.95, 2.05)
        tall = max(1.95, min(tall, storey - 0.62))
        style = self.q.get("bow", "segment")
        kind, stopped = self.q.get("loops", {}).get(k, self.q.get("loop", "plain")), False
        if r.random() < 0.25:
            kind = "plain"
        fate = r.random()
        sill = y + r.uniform(0.58, 0.92)
        low = max(y + r.uniform(0.10, 0.34), sill - fall * screen)
        high = y + r.uniform(1.55, 1.88)
        if kind == "short":
            low, high = max(low, y + r.uniform(0.55, 0.8)), y + r.uniform(1.3, 1.56)
        if low < need:
            low = need + r.uniform(0.0, 0.05)
            high = min(max(high, low + r.uniform(0.6, 0.8)), y + 2.02)
            sill = max(sill, low + 0.08)
        step = min(0.75, max(0.0, low - y - 0.66)) if low - y > 0.95 else 0.0
        plan_ = INNER.get(self.id, {0: ("arch", "plain", 0.0)})
        how, cone_, store = plan_[max(i for i in plan_ if i <= k)]
        hand = self.w.rng(f"tower recess {self.id} {name}")
        if step > 0.12 and how in ("seats", "bench"):
            how = "arch"
        if step:
            tall = min(tall + step, storey - 0.6 if flat_ else storey - 0.95)
            step = min(step, tall - 1.9)
        cross = np.array([v_[1], -v_[0]])
        if self.id in (8, 9):
            wide = max(0.86, wide * 0.8)
        near = min(self.edge(uv + cross * s * wide / 2, phi, float(np.mean(self.off(y + 1)))) for s in (-1, 1)) - self.recessed(mouth, y + 1)
        if near < skin_ - 0.05:
            face = max(room + 0.2, min(face, near - 0.36))
        if face - room > 0.25:
            back = room - 0.45 - 0.5 * abs(math.tan(math.asin(min(0.8, np.hypot(*uv) / max(0.5, self.r - t)))))
            low_ = r.uniform(0.2, 0.32)
            wide = self.recess(f, how, wide, tall, back, room, face, y + 0.02, style, low_)
            if step > 0.12:
                n = max(1, int(math.ceil(step / 0.27)))
                for i in range(n):
                    self.works.add(f.box(-wide / 2 - 0.05, wide / 2 + 0.05, room + 0.06 + 0.3 * i, face + 0.05, y - 0.05, y + step * (i + 1) / n), "step", self.works.room)
        a, b = 0.039 + 0.55 * (r.uniform(0.030, 0.050) - 0.030), min(r.uniform(0.33, 0.45), wide / 2 - 0.06)
        if self.id in (2, 6):
            a = 0.05
        if fate > 0.94:
            a = r.uniform(0.07, 0.09)
        ends_ = [(-b, sill), (b, sill), (b, high + 0.12), (-b, high + 0.12)]
        if cone_ == "full" and face - room > 0.25:
            b = wide / 2 - 0.03
            ends_ = [(-b, sill), (b, sill), (b, high + 0.05), (-b, high + 0.05)]
        elif cone_ == "skew":
            u = hand.choice([-1, 1])
            c_ = min(b * 1.45, wide / 2 - 0.05)
            ends_ = [(-u * b * 0.45, sill), (u * c_, sill), (u * c_, high + 0.12), (-u * b * 0.45, high + 0.12)]
        elif cone_ == "peak":
            ends_ = [(-b, sill), (b, sill), (b, high - 0.12), (0, high + 0.24), (-b, high - 0.12)]
        elif cone_ == "raised" and face - room > 0.25:
            ends_ = [(-b, sill), (b, sill), (b, high + 0.02), (-b, high + 0.02)]
            u = (skin_ - face) * 0.42
            c_ = b + (a - b) * (u + 0.02) / (skin_ - 0.07 - face)
            self.works.cut(f.hull([(s * e, d, v) for s in (-1, 1) for e, d in ((b, face - 0.02), (c_, face + u)) for v in (high - 0.1, min(high + 0.26, y + tall - 0.12))]), OPEN)
        self.works.cut(f.hull([(s, face - 0.02, v) for s, v in ends_] + [(s, skin_ - 0.09, v) for s in (-a, a) for v in (low + 0.05, high)]), OPEN)
        self.necks.append(self.works.hollows[-1])
        if kink:
            v = max(kink)
            out_ = max(self.edge(uv, phi, float(np.mean(self.off(h)))) for h in (low - 0.3, v)) + 0.12
            wide_ = hand.uniform(0.26, 0.34)
            self.works.cut(f.hull([(s, d, h) for s in (-wide_, wide_) for d, h in ((skin_, low - 0.16), (skin_, v + 0.16), (out_, low - 0.2 - 0.5 * (out_ - skin_)), (out_, v + 0.16))]), DRESSED)
        if hand.random() < store and face - room > 0.75:
            self.stores.append((f, wide, room, face, y, hand))
        self.works.cut(f.hull([(s, d, v) for s in (-a, a) for d, v in ((skin_ - 0.10, low + 0.055), (skin_ - 0.10, high), (skin_ + 0.45, low - 0.25), (skin_ + 0.45, high))]), OPEN)
        if fate < 0.10:
            m = low - 0.05 if r.random() < 0.6 else high - 0.12
            self.works.cut(f.hull([(s_ * r.uniform(0.6, 1.0), d, v) for s_, v in ((-0.2, m), (0.17, m - 0.03), (0.13, m + 0.26), (-0.1, m + 0.3)) for d in (skin_ - r.uniform(0.05, 0.12), skin_ + 0.4)]), dict(side="rubble", top="rubble", bottom="rubble"))
        elif fate < 0.13 and k < len(self.floors) - 2:
            stopped = True
            self.works.add(f.box(-a - 0.03, a + 0.03, face + 0.05, skin_ - 0.075, low - 0.1, low + (high - low) * r.choice([0.45, 1.05])), dict(side="rubble", top="rubble", bottom="rubble"))
        far = skin_ + 0.45
        if kind == "stirrup":
            self.works.cut(f.hull([(s, d, v + (-0.2 if d > skin_ else 0.05)) for s, v in ((-0.12, low), (0.12, low), (-0.04, low + 0.34), (0.04, low + 0.34)) for d in (skin_ - 0.14, far)]), OPEN)
        elif kind == "cross":
            m = low + (high - low) * self.rng.uniform(0.56, 0.66)
            w = self.rng.uniform(0.2, 0.27)
            self.works.cut(f.hull([(s, d, v) for d, e in ((skin_ - 0.16, w - 0.02), (far, w)) for s in (-e, e) for v in (m - 0.035, m + 0.035)]), OPEN)
        elif kind == "eyes":
            for v in (low + 0.06, high - 0.06) if self.rng.random() < 0.4 else (low + 0.06,):
                self.works.cut(f.hull([(0.105 * math.cos(TAU * j / 8), d, v + (-0.2 if d > skin_ and v < low + 0.5 else 0.02) + 0.105 * math.sin(TAU * j / 8)) for j in range(8) for d in (skin_ - 0.15, far)]), OPEN)
        if stopped:
            return
        self.w.place("slit", f"{self.name} slit {k} {name}", f.p(0, skin_, low), f.f, (2 * a, high - low))

    def recess(self, f, how, wide, tall, back, room, face, y, style, low):
        rise = {"round": wide * 0.5, "flat": 0.04, "point": wide * 0.55}.get(style, low)
        cut = lambda s: self.works.cut(s, HOLLOW, self.works.room)
        deep = face - room
        if how == "taper":
            wide = max(wide, 1.2)
            thin = max(0.42, wide / 2 - 0.2)
            half = wide / 2
            cut(f.arch(wide, tall, back, room + 0.12, y, rise=rise, point=style == "point"))
            cut(f.arch(wide, tall, room + 0.1, face, y, rise=rise, taper=thin - half, point=style == "point"))
            return thin * 2
        if how in ("seats", "bench"):
            wide = max(wide, 1.24)
            seat = 0.24 if how == "seats" else 0.36
            up = 0.44 if how == "seats" else 0.5
            cut(f.arch(wide, tall, back, room + 0.1, y, rise=rise, point=style == "point"))
            cut(f.arch(wide, tall - up, room + 0.08, face, y + up, rise=rise, point=style == "point"))
            cut(f.box(-wide / 2 + seat, wide / 2 - (seat if how == "seats" else 0.0), room + 0.08, face, y, y + up + 0.03))
            return wide
        if how == "lintels":
            n = 2 if deep < 1.0 else 3
            for i in range(n):
                cut(f.box(-wide / 2, wide / 2, back if i == 0 else room + deep * i / n - 0.02, room + deep * (i + 1) / n, y, y + max(1.93, tall - 0.13 * i)))
            return wide
        if how == "shoulder":
            wide = max(wide, 1.16)
            half, e = wide / 2, 0.17
            cut(f.box(-half, half, back, face, y, y + tall - 0.27))
            cut(f.hull([(s, d, v) for d in (back, face) for s, v in ((-half, y + tall - 0.29), (half, y + tall - 0.29), (half - e * 0.35, y + tall - 0.2), (-half + e * 0.35, y + tall - 0.2), (half - e, y + tall - 0.13), (-half + e, y + tall - 0.13))]))
            cut(f.box(-half + e, half - e, back, face, y + tall - 0.15, y + tall))
            return wide
        if how == "orders" and deep > 0.55:
            wide = min(wide, 1.08)
            cut(f.arch(wide + 0.22, tall, back, room + deep * 0.34, y, rise=rise * (wide + 0.22) / wide, point=style == "point"))
            cut(f.arch(wide, tall - 0.12, room + deep * 0.34 - 0.02, face, y, rise=rise, point=style == "point"))
            return wide
        cut(f.arch(wide, tall, back, face, y, rise=rise, point=style == "point"))
        return wide

    def cubby(self, f, wide, room, face, y, r):
        u = r.choice([-1, 1])
        for side in (u, -u):
            m, half = room + (face - room) * r.uniform(0.45, 0.6), r.uniform(0.15, 0.2)
            deep, v = r.uniform(0.24, 0.32), y + r.uniform(0.95, 1.15)
            near, far = side * (wide / 2 - 0.2), side * (wide / 2 + deep)
            made = f.box(min(near, far), max(near, far), m - half, m + half, v, v + r.uniform(0.32, 0.42))
            room_ = f.box(min(side * (wide / 2 + 0.06), side * (wide / 2 + deep + 0.25)), max(side * (wide / 2 + 0.06), side * (wide / 2 + deep + 0.25)), m - half - 0.2, m + half + 0.2, v - 0.2, v + 0.62)
            if all((room_ ^ h).is_empty() for h in self.works.hollows):
                self.works.cut(made, HOLLOW, self.works.room)
                return

    def twins(self):
        k, phi, _ = self.q["fan"]
        y, r = self.floors[k], self.w.rng(f"tower fan {self.id}")
        way = lambda a: np.array([math.sin(deg(a)), math.cos(deg(a))])
        ends = []
        for _, name, mouth, a, _, need in self.fan:
            e = way(mouth) * self.reach(mouth, float(np.mean(self.off(y + 1))))
            uv = e - way(a) * (e @ way(a))
            ends.append((name, a, uv, need, e, self.edge(uv, a, float(np.mean(self.off(y + 1))))))
        face = min(float(e @ way(phi)) for _, _, _, _, e, _ in ends) - 0.52
        mid = float(np.mean([(e - way(a) * 0.6) @ np.array([way(phi)[1], -way(phi)[0]]) for _, a, _, _, e, _ in ends]))
        f = Frame(self.flat(np.array([way(phi)[1], -way(phi)[0]]) * mid, y), self.dir(phi))
        room = self.reach(phi, -self.thick[k])
        self.works.cut(f.arch(1.26, 2.1, room - 0.6, face, y + 0.02, rise=0.3), HOLLOW, self.works.room)
        for name, a, uv, need, e, skin_ in ends:
            g = Frame(self.flat(uv, y), self.dir(a))
            low = max(y + 0.6, need + r.uniform(0.0, 0.03))
            high = min(max(y + 1.75, low + 0.66), y + 2.02)
            thin, wide = r.uniform(0.039, 0.05), r.uniform(0.2, 0.25)
            self.works.cut(g.hull([(s, skin_ - 0.66, v) for s in (-wide, wide) for v in (low + 0.08, min(high + 0.08, y + 2.05))] + [(s, skin_ - 0.09, v) for s in (-thin, thin) for v in (low + 0.05, high)]), OPEN)
            self.necks.append(self.works.hollows[-1])
            self.works.cut(g.hull([(s, d, v) for s in (-thin, thin) for d, v in ((skin_ - 0.10, low + 0.055), (skin_ - 0.10, high), (skin_ + 0.45, low - 0.25), (skin_ + 0.45, high))]), OPEN)
            self.w.place("slit", f"{self.name} slit {k} {name}", g.p(0, skin_, low), g.f, (2 * thin, high - low))

    def niche(self, name, f, face, y):
        r = self.lit
        wide, tall, y = r.uniform(0.31, 0.39), r.uniform(0.4, 0.49), y + r.uniform(1.4, 1.6)
        self.works.cut(f.arch(wide, tall, face - r.uniform(0.22, 0.28), face + 0.6, y, rise=r.uniform(0.04, 0.15), sides=4), OPEN)
        self.w.place("lamp", name, f.p(0, face - 0.12, y), f.f, (round(wide, 2), round(tall, 2)))

    def lamp(self, k, phi):
        f = Frame(self.flat((0, 0), self.floors[k]), self.dir(phi))
        room = self.reach(phi, -self.thick[k] if self.shape.kind != "dee" else -0.95)
        self.niche(f"{self.name} lamp {k}", Frame(f.at, -f.f), -room, self.floors[k])

    def corners(self, uv, f, phi, half, off):
        return min(self.edge(uv + v * np.array([f.r @ self.s, f.r @ self.o]), phi, off) for v in (-half, half))

    def dress(self, f, wide, tall, uv, phi, y, off):
        if not LAID:
            return
        style = {2: "lintel", 6: "lintel", 0: "ring", 1: "ring", 5: "hood", 8: "ring", 7: "lintel", 3: "lintel"}.get(self.id, "full")
        r = self.w.rng(f"tower surround {self.id} {round(phi)} {round(y, 1)}")
        side = wide / 2 + r.uniform(0.2, 0.27)
        lows = [self.edge(uv + v * np.array([f.r @ self.s, f.r @ self.o]), phi, off) for v in (-side, 0.0, side)]
        if max(lows) - min(lows) > 0.3:
            return
        near, base = min(lows) - 0.25, lambda s: float(np.interp(s, (-side, 0.0, side), lows))
        bow = getattr(self, "head", None) or self.q.get("bow", "segment")
        proud = lambda: r.uniform(0.006, 0.02)
        flat_ = bow == "flat" or style == "lintel"
        block = lambda s0, s1, y0, y1: self.stone(f.hull([(s, d, v) for e in (proud(),) for s in (s0, s1) for v in (y0, y1) for d in (near, base(s) + e)]), f, vary=0.0, chip=(0.006, 0.025), broken=0.0)
        if flat_:
            block(-side - r.uniform(0.0, 0.08), side + r.uniform(0.02, 0.12), y + tall - 0.12, y + tall + r.uniform(0.27, 0.34))
        else:
            grow = r.uniform(0.24, 0.3)
            spring = y + tall - {"round": wide / 2, "segment": wide * 0.27, "point": wide * 0.62}.get(bow, wide * 0.27)
            ring = lambda e: self.arch(f, wide + 2 * (side - wide / 2), tall + grow, near, max(lows) + e, y - 0.02)
            n = int(r.integers(4, 6)) * 2 + 1
            low = spring - 0.06
            hub = min(low, y + tall - wide * 0.45)
            cuts = np.linspace(0, math.pi, n + 1) + np.r_[0, r.uniform(-0.045, 0.045, n - 1), 0]
            for a, b in zip(cuts, cuts[1:]):
                wedge = f.hull([(3 * k * math.cos(t), d, hub + 3 * k * math.sin(t)) for k in (0, 1) for t in (a - 0.004, b + 0.004) for d in (near - 0.1, max(lows) + 0.1)])
                part = ring(proud()) ^ wedge
                if not part.is_empty():
                    self.stone(part, f, vary=0.0, chip=(0.004, 0.018), broken=0.0)
            v, k = y - 0.02, int(r.integers(0, 2))
            while v < hub - 0.03 and style in ("full", "hood", "ring"):
                t = r.uniform(0.22, 0.42)
                e = hub if hub - v - t < 0.16 else v + t
                for g in (-1, 1):
                    long = (0.34 if (k + (g > 0)) % 2 else 0.18) + r.uniform(-0.04, 0.06)
                    lo_, hi_ = sorted((g * (wide / 2 - 0.02), g * min(side + 0.12, wide / 2 + long)))
                    block(lo_, hi_, v, e + 0.004)
                v, k = e, k + 1

    def walk_doors(self):
        if self.q["crown"] == "robbed":
            return
        if "over" in self.q:
            return
        first = None
        for j in self.joins:
            leg, walk = j["leg"], j["walk"]
            if leg.ring == "terrace":
                continue
            first = first is None
            k = min(range(len(self.floors) - 1), key=lambda i: abs(self.floors[i] - walk))
            inside, t = self.floors[k], self.thick[k]
            along = j["dir"]
            end = leg.a if j["end"] == 0 else leg.b
            p = end + leg.out * self.q.get("mid", -0.28)
            f = Frame(p, along)
            uv = np.array([(p - self.at) @ self.s, (p - self.at) @ self.o])
            far, near = self.edge(uv, j["phi"], 0.1 + self.swell(walk + 1)), self.edge(uv, j["phi"], -t)
            thin = max(0.0, far - 0.1 - self.corners(uv, f, j["phi"], 0.6, self.swell(walk + 1)))
            step = walk - inside
            n = int(math.ceil(abs(step) / 0.205 - 0.05)) if abs(step) > 0.02 else 0
            rise = abs(step) / max(n, 1)
            tied = any(v is j for v in self.tied.values())
            deep, run = far - near, 0.27
            hang = 0.62 if deep > 2.2 + n * run and self.barred else 0.42
            w_, h_ = self.passage()
            self.head = None
            if not first:
                self.head = {"round": "flat", "segment": "point", "flat": "segment", "point": "round"}[self.q.get("bow", "segment")]
                if not tied:
                    w_ += 0.14
            elif self.floors[k + 1] - inside > 3.0 and self.head != "point":
                h_ += 0.18
            wide, tall = w_ + max(0.14, 1.09 - w_), h_ + 0.09
            back = near - 0.35
            cut = lambda ww, hh, d0, d1, y, kind=HOLLOW: self.works.cut(self.arch(f, ww, hh, d0, d1, y, True) if ww < wide or kind is not HOLLOW else self.behind(f, ww, hh, d0, d1, y), kind, self.works.room)
            hang = min(deep - 0.4, max(hang, thin + 0.42))
            at, sill = far - hang, walk
            self.dress(f, w_, h_, uv, j["phi"], min(walk, inside) if n == 0 or n == 1 and step < 0 and not tied else walk, self.off(walk + 1.6) if np.isscalar(self.off(walk + 1.6)) else float(np.mean(self.off(walk + 1.6))))
            if n == 0 or (n == 1 and step < 0 and not tied):
                cut(wide, tall, back, at, inside)
                sill = inside
                self.works.cut(self.arch(f, w_, h_, at - 0.08, far + 1.2, inside, True), HOLLOW)
                path = [f.p(0, near - 0.25, inside), f.p(0, far + 0.12, inside), f.p(0, far + 0.4, walk), f.p(0, far + 0.95, walk)]
            elif step > 0 or tied:
                x = near + 0.3 if tied else at - 0.13 - (0.7 if deep > 0.9 else 0.5)
                foot = x - (n - 1) * run
                if step > 0:
                    if x > near:
                        cut(wide, tall + step, back, x + 0.01, inside)
                    cut(wide, tall, max(x, back) if x > near else back, at, walk)
                    kind = STAIRS if k == 0 or self.q["ceil"][k - 1] == "vault" else dict(side="timber", top="timber", bottom="timber")
                    tops = [(foot + (i - 1) * run, foot + i * run + 0.01, inside + rise * i) for i in range(1, n)]
                    if x < near:
                        tops.append((x, near + 0.12, walk))
                    free = []
                    for i, (d0, d1, y) in enumerate(tops):
                        inroom = d0 < near
                        y -= self.lit.uniform(0.0, 0.012)
                        self.works.add(f.box(-wide / 2 - (0.03 if inroom else 0.08), wide / 2 + (0.05 if inroom else 0.08), d0, d1, inside - 0.03, y), kind if inroom else STAIRS, self.works.room)
                        free.append(f.box(-wide / 2, wide / 2, d0, x if i == len(tops) - 1 and x > near else d1, y, walk + 0.4))
                    if x > near and free:
                        free.append(f.box(-wide / 2, wide / 2, min(back, foot - 0.3), foot, inside, walk + 0.4))
                        self.w.cut(many(free), HOLLOW, self.works.room, "built")
                    path = [f.p(0, min(near, foot - run) - 0.3, inside), f.p(0, foot - run, inside), f.p(0, x, walk), f.p(0, far + 0.95, walk)]
                else:
                    cut(wide, tall, back, x, inside)
                    cut(wide, tall + rise, x - 0.01, at, walk, STAIRS)
                    path = [f.p(0, near - 0.25, inside), f.p(0, x, inside), f.p(0, x + run, walk), f.p(0, far + 0.95, walk)]
                self.works.cut(self.arch(f, w_, h_, at - 0.08, far + 1.2, walk, True), HOLLOW)
            else:
                at, sill, x = near + 0.34, inside, near + 0.5
                run = min(run, max(0.225, (deep - 0.55) / max(1, n - 1)))
                cut(wide, tall, back, at, inside)
                cut(w_, h_, at - 0.02, x + 0.01, inside)
                skin_ = min(self.edge(uv + v * np.array([f.r @ self.s, f.r @ self.o]), j["phi"], self.swell(walk + 1) - 0.03) for v in (-wide / 2, wide / 2))
                rows = [(i, inside - rise * i + self.lit.uniform(-0.011, 0.011), x + i * run + 0.02 > skin_ - 0.15) for i in range(1, n)]
                outer = max([tall] + [y + tall - walk for i, y, thin in rows if thin])
                for i, y, thin in rows:
                    cut(wide, walk + outer - y if thin else tall + 0.05, x + (i - 1) * run, x + i * run + 0.02, y, STAIRS)
                self.works.cut(self.arch(f, wide, outer, x + (n - 1) * run, far + 1.2, walk, True), STAIRS)
                path = [f.p(0, near - 0.25, inside), f.p(0, x, inside), f.p(0, x + n * run, walk), f.p(0, max(far, x + n * run) + 0.95, walk)]
            self.w.door(f"{self.name} to wall {leg.wall}/{leg.index}", f.p(0, at, sill), f.f, (w_, h_), bar=self.barred)
            self.leaf(f"to wall {leg.wall}/{leg.index}", f, (w_, h_), (wide, tall), at, sill, heavy=True, lift=0.06 if self.id in (9, 14) else 0.0)
            if self.barred:
                self.bar(f, wide, at - 0.15 if at < near + 0.4 else at - 0.19, sill)
            swept(self.w, f"{self.name} to wall {leg.wall}/{leg.index}", path, 0.85, 1.95, 0.06, self.works.room, 0.34)
            self.head = None
            j["door"] = (k, j["phi"])
            way = -1 if f.r @ leg.out > 0 else 1
            s = way * (w_ / 2 + self.lit.uniform(0.38, 0.5))
            face = self.edge(uv + s * np.array([f.r @ self.s, f.r @ self.o]), j["phi"], self.off(walk + 1.6) if np.isscalar(self.off(walk + 1.6)) else float(np.mean(self.off(walk + 1.6))))
            if abs(s) + 0.25 < leg.thick / 2 and self.id in (0, 1, 4, 11, 13) and first:
                self.niche(f"{self.name} lamp by wall {leg.wall}/{leg.index}", Frame(p + f.r * s, along), face, walk)

    def ways_over(self):
        top, r = self.top, self.w.rng(f"tower over {self.id}")
        for j in self.joins:
            leg, walk = j["leg"], j["walk"]
            how = self.q["over"].get((leg.wall, leg.index), self.q["over"].get(leg.wall))
            end = leg.a if j["end"] == 0 else leg.b
            q = end + leg.out * self.q.get("mid", -0.28)
            f = Frame(q, j["dir"])
            uv = np.array([(q - self.at) @ self.s, (q - self.at) @ self.o])
            far = self.edge(uv, j["phi"], 0.1 + self.swell(walk + 1))
            name = f"{self.name} to wall {leg.wall}/{leg.index}"
            rise = top - walk
            n = int(math.ceil(rise / 0.2 - 0.05))
            step = rise / n
            if how == "gate":
                w_, h_ = 0.98, 2.0
                wide, tall, at, tread = 1.24, 2.09, far - 0.5, 0.26
                foot = at - 1.06
                head = walk + tall
                for i in range(1, n):
                    d1 = foot - tread * (i - 1)
                    self.works.cut(f.box(-wide / 2, wide / 2, d1 - tread, d1 + 0.01, walk + step * i - r.uniform(0.0, 0.01), top + 3.2), STAIRS)
                self.works.cut(f.box(-wide / 2, wide / 2, foot - 0.01, at, walk, head), HOLLOW)
                self.works.cut(f.box(-wide / 2, wide / 2, foot - 0.02, far - 0.62, walk + 0.5, top + 3.2), HOLLOW)
                self.works.cut(self.arch(f, w_, h_, at - 0.08, far + 1.2, walk, True), HOLLOW)
                self.w.door(name, f.p(0, at, walk), f.f, (w_, h_), bar=self.barred)
                self.leaf(f"to wall {leg.wall}/{leg.index}", f, (w_, h_), (wide, tall), at, walk, heavy=True)
                self.bar(f, wide, at - 0.19, walk)
                last = foot - tread * (n - 1)
                self.works.add(f.hull([(s, d, v) for s in (-wide / 2 - 0.3, wide / 2 + 0.3) for d, v in ((last - 0.42, top), (last + 0.75, top), (last - 0.42, top - 0.42), (last - 0.2, top - 0.72), (last + 0.75, top - 0.72))]), dict(side="dressed", top="paving", bottom="dressed"))
                for i in range(1, n):
                    d1 = foot - tread * (i - 1)
                    self.works.cut(f.box(-wide / 2, wide / 2, d1 - tread, d1 + 0.01, walk + step * i - 0.004, top + 3.2), STAIRS)
                path = [f.p(0, last - 0.9, top), f.p(0, last - 0.02, top), f.p(0, foot, walk), f.p(0, far + 0.95, walk)]
            else:
                half, tread, inside = 0.84, 0.275, 6
                start = far - 0.05 - tread * inside
                for i in range(1, inside + 1):
                    d0 = start + tread * (i - 1)
                    self.works.cut(f.box(-half - r.uniform(0, 0.03), half + r.uniform(0, 0.03), d0 - 0.01, d0 + tread + (1.2 if i == inside else 0.01), top - step * i - r.uniform(0.0, 0.01), top + 3.2), STAIRS)
                for i in range(inside + 1, n):
                    d1 = start + tread * i + r.uniform(-0.012, 0.012)
                    self.works.add(f.hull([(s, d, v) for s in (-half - 0.16 - r.uniform(0, 0.03), half + 0.14 + r.uniform(0, 0.03)) for d in (far - 0.3, d1) for v in (walk - 0.12, top - step * i - r.uniform(0.0, 0.01))]), STAIRS)
                path = [f.p(0, start - 0.9, top), f.p(0, start - 0.02, top), f.p(0, start + tread * n, walk), f.p(0, start + tread * n + 0.9, walk)]
                self.w.place("stair", f"{self.name} steps to wall {leg.wall}/{leg.index}", f.p(0, start + tread * n, walk), -f.f, (2 * half, rise))
            swept(self.w, name, path, 0.85, 1.95, 0.06, self.works.room, 0.34)
            j["door"] = (len(self.floors) - 1, j["phi"])

    def behind(self, f, wide, tall, d0, d1, y):
        if (self.id + int(round(y * 2))) % 3 == 0:
            return f.arch(wide, tall + 0.11, d0, d1, y, rise=0.15)
        return f.box(-wide / 2, wide / 2, d0, d1, y, y + tall)

    def leaf(self, name, f, size, seat, d, y, cut=None, way=1, heavy=False, lift=0.0):
        if seat is None:
            seat = (size[0] + max(0.14, 1.09 - size[0]), size[1] + 0.08)
            self.works.cut(self.behind(f, *seat, *cut, y), HOLLOW, self.works.room)
        g = f if way > 0 else Frame(f.at, -f.f)
        if lift:
            self.works.add(f.box(-size[0] / 2 - 0.02, size[0] / 2 + 0.02, *sorted((d - way * 0.0, d - way * 0.34)), y - 0.2, y + lift - 0.012), DRESSED)
            y, size, seat = y + lift, (size[0], size[1] - lift), (seat[0], seat[1] - lift)
        for side in CHASES.get((self.id, name), ()):
            long, hinge = seat[0] - 0.026, np.array([-side * (seat[0] / 2 - 0.013), d * way - 0.129])
            e = lambda turn: np.array([side * math.cos(deg(turn)), -math.sin(deg(turn))])
            spots = [hinge, hinge + np.array([-side * 0.05, 0.1])] + [hinge + e(t) * (long + 0.05) + np.array([-side * v, 0]) for t in (28, 52, 76, 100) for v in (0.0, 0.1 if t > 60 else 0.0)]
            self.works.cut(g.hull([(s, v, h) for s, v in spots for h in (y + 1.5, y + seat[1] + 0.02)]), DRESSED, self.works.room)
        self.leaves.append((name, g, size, seat, d * way, y, getattr(self, "head", None), heavy))

    def joinery(self, r, long, high, spring, style):
        base, back = r.uniform(0.045, 0.055), Frame((0.0, 0.0), (0.0, 1.0))
        cube = lambda x0, x1, y0, y1, z0, z1: hull([(x, y, z) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)])
        n = max(3, int(round(long / r.uniform(0.17, 0.25))))
        cuts = np.r_[0.0, np.cumsum(r.uniform(0.75, 1.3, n))]
        cuts = cuts / cuts[-1] * long
        lost = int(r.integers(1, n - 1)) if style == "gap" else -1
        planks = []
        for i, (a, b) in enumerate(zip(cuts, cuts[1:])):
            if i == lost:
                continue
            e = (0.007 if i % 2 else -0.004) + r.uniform(-0.002, 0.002)
            planks.append(cube(a - 0.001, b + 0.001, base + r.uniform(0.0, 0.02), high + 0.3, -0.107 - e, -0.04 + 0.4 * e))
        rows = [0.24 + r.uniform(-0.05, 0.05), min(spring, high) - r.uniform(0.12, 0.2)]
        back_ = []
        if style == "double":
            m = int(round((high - 0.1) / 0.26))
            for i in range(m + 1):
                a, b = 0.075 + i * 0.26, 0.075 + (i + 1) * 0.26
                back_.append(cube(0.012, long - 0.012, a, b + 0.001, -0.06, -0.012 * (i % 2)))
        else:
            if style != "brace":
                rows.insert(1, (rows[0] + rows[1]) / 2 + r.uniform(-0.12, 0.08))
            for v in rows:
                t = r.uniform(-0.025, 0.025)
                back_.append(hull([(x, v + h + t * (x / long - 0.5), z) for x in (0.02, long - 0.03) for h in (-0.08, 0.08) for z in (-0.06, 0.0)]))
            if style == "brace":
                back_.append(hull([(x, v + h, z) for x, v in ((0.07, rows[0] + 0.06), (long - 0.09, rows[1] - 0.06)) for h in (-0.075, 0.075) for z in (-0.06, -0.012)]))
        lock = 0.98 + r.uniform(-0.05, 0.08)
        back_.append(cube(long - 0.25, long - 0.05, lock - 0.06, lock + 0.07, -0.05, 0.0 if style != "double" else 0.012))
        body = (many(planks) + many(back_)) ^ self.arch(back, long, high, -0.3, 0.3, 0.0, True).translate((long / 2, 0, 0))
        iron = []
        for v in rows[:1] + rows[-1:]:
            end = long * r.uniform(0.62, 0.86)
            iron.append(hull([(x, v + h, z) for x, w_ in ((0.085, 0.034), (end, 0.014)) for h in (-w_, w_) for z in (-0.09, -0.127)]))
        iron.append(cube(long - 0.2, long - 0.14, lock - 0.1, lock + 0.1, -0.09, -0.128))
        if style == "double":
            for x in np.linspace(0.16, long - 0.14, 4):
                for v in np.arange(0.42, min(spring, high) - 0.25, 0.36):
                    iron.append(hull([(x + a, v + b, -0.1) for a, b in ((-0.022, -0.022), (0.022, -0.022), (0.022, 0.022), (-0.022, 0.022))] + [(x, v, -0.134)]))
        if style == "patch":
            a = r.uniform(0.12, long * 0.4)
            iron.append(cube(a, a + r.uniform(0.36, 0.5), 0.07, 0.07 + r.uniform(0.3, 0.5), -0.09, -0.132))
        return body + many(iron)

    def lanes(self, first):
        rows = [[np.array(q[:3], float) for q in v[2]] for v in self.w.ways[first:] if len(v[2]) > 1]
        links = []
        for i, a in enumerate(rows):
            for end in (a[0], a[-1]):
                near = [(np.linalg.norm((end - q)[[0, 2]]), tuple(q)) for j, b in enumerate(rows) if j != i for q in b if abs(q[1] - end[1]) < 0.5]
                if near and 0.3 < min(near)[0] < 2.6:
                    links.append([end, np.array(min(near)[1])])
        out = []
        for n, row in enumerate(rows + links):
            for a, b in zip(row, row[1:]):
                d = (b - a)[[0, 2]]
                if np.hypot(*d) < 0.05:
                    continue
                d = d / np.hypot(*d) * 0.28
                y = max(a[1], b[1])
                if abs(a[1] - b[1]) < 1.2:
                    out.append(((a + b) / 2, n >= len(rows), hull([(v[0] + e * d[1], h, v[2] - e * d[0]) for v in (a, b) for e in (-1, 1) for h in (y + 0.15, y + 1.8)])))
        return out

    def hang(self, solid_):
        r = self.w.rng(f"tower leaves {self.id}")
        kept, lanes = [], self.lanes(self.ways0)
        for i, (name, f, size, seat, d, y, head, heavy) in enumerate(self.leaves):
            self.head = head
            style = ("double", "brace", "ledge", "double", "patch")[(self.id * 2 + i) % 5] if heavy else ("ledge", "brace", "gap", "ledge", "patch")[(self.id + i) % 5]
            long, high = seat[0] - 0.026, min(seat[1] - 0.03, size[1] + 0.06)
            bow = head or self.q.get("bow", "segment")
            spring = high - {"round": long / 2, "segment": long * 0.27, "flat": 0.035, "point": long * 0.62}[bow]
            made = self.joinery(r, long, high, spring, style)
            self.head = None
            near = solid_ ^ f.box(-1.9, 1.9, d - 1.9, d + 0.5, y - 0.3, y + 2.7)
            mid = np.array(f.p(0, d - 0.5, y))
            ways = [(m, link) for c, link, m in lanes if abs(c[1] - y) < 1.6 and np.hypot(*(c - mid)[[0, 2]]) < 3.2]
            sides = (1, -1) if r.random() < 0.5 else (-1, 1)
            sides = CHASES.get((self.id, name), sides)
            lean = r.uniform(-5, 9)
            got = next((g for g in (self.swing(made, f, size, seat, d, y, side, long, near, kept + [m for m, _ in ways], lean) for side in sides) if g), None)
            got = [got] if got else []
            if not got:
                half = made ^ hull([(x, v, z) for x in (-0.1, long / 2 - 0.006) for v in (-0.1, 3.0) for z in (-0.3, 0.3)])
                got = [self.swing(half, f, size, seat, d, y, side, long / 2, near, kept + [m for m, link in ways if not link], 0.0) for side in (1, -1)]
                if not all(got):
                    self.bare.append(name)
                    continue
            for m, piece, pin, a in got:
                kept.append(m)
                self.w.copy(f"towers/leaf/{self.id}/{name}" + ("" if len(got) == 1 else " left" if m is got[0][0] else " right"), piece, "timber", [(*map(float, pin), float(a), 0.0, 1.0)])
        self.hung = kept

    def swing(self, made, f, size, seat, d, y, side, long, near, busy, lean):
        piece = made if side > 0 else made.mirror((0, 0, 1))
        pin = f.p(-side * (seat[0] / 2 - 0.013), d - 0.129, y)
        free = f.box(*sorted((side * size[0] / 2, side * (size[0] / 2 - min(0.845, size[0] - 0.02)))), d - 1.7, d + 0.4, y + 0.1, y + 1.8)

        def put(turn):
            e = f.r * side * math.cos(deg(turn)) - f.f * math.sin(deg(turn))
            a = math.atan2(-e[1], e[0])
            return piece.rotate((0, math.degrees(a), 0)).translate(pin), a, e

        def hit(turn):
            m, _, e = put(turn)
            for v in (0.5, 1.0) if turn else ():
                q = np.array([pin[0], pin[2]]) + e * v * long
                if np.hypot(*(q - self.at)) > self.r + 0.6 and not (KEEP[0] < q[0] < KEEP[1] and KEEP[2] < q[1] < KEEP[3]) and self.w.ground(*q) > y + 0.03:
                    return 1.0
            return (m ^ near).volume()

        if hit(0.0) > 2e-4:
            return None
        far = 0
        for turn in range(8, 121, 8):
            if hit(turn) > 2e-5:
                break
            far = turn
        for t in (96 + lean, 91, 102, 90, 108, 114, 88.5, 86, 83):
            if t <= far + 4 and hit(t) < 2e-5:
                m, a, _ = put(t)
                if (m ^ free).volume() + sum((m ^ k).volume() for k in busy) < 2e-5:
                    return m, piece, pin, a
        return None

    def bar(self, f, wide, d, y):
        y += self.rng.uniform(1.0, 1.1)
        c = (np.asarray(f.at) - self.at)
        room = lambda e: math.sqrt(max(0.05, (self.r - 0.32) ** 2 - (c @ f.f + d) ** 2)) - abs(c @ f.r) - wide / 2
        long = min(1.35, room(1)) if self.shape.kind != "square" else 1.3
        long = max(0.3, long)
        self.works.cut(f.box(-wide / 2 - long, -wide / 2 + 0.05, d - 0.08, d + 0.08, y, y + 0.16), OPEN, self.works.room)
        self.works.cut(f.box(wide / 2 - 0.05, wide / 2 + 0.2, d - 0.08, d + 0.08, y, y + 0.16), OPEN, self.works.room)

    def threshold(self, name, f, back, far, y, room=None):
        n, end = self.bank(f, far, y)
        if n:
            path = [f.p(0, back, y), f.p(0, far + 1.0, y), f.p(0, far + 0.95 + 0.3 * n, y + 0.19 * n), f.p(0, far + 1.8 + 0.3 * n, y + 0.19 * n)]
            swept(self.w, name, path, 0.85, 1.97, 0.09, self.works.room, 0.34)
            return
        ends = [f.p(0, back, y), f.p(0, far + 0.45, y)]
        if self.housed(f, far):
            swept(self.w, name, ends, 0.85, 1.97, 0.07, self.works.room, 0.34)
            return
        g = max(float(self.w.ground(*f.p(0, far + d, 0)[::2])) for d in (0.6, 1.2))
        if g < y - 0.08:
            n = int(math.ceil((y - g - 0.05) / 0.19))
            ends.append(f.p(0, far + 0.45 + 0.31 * min(n, 12), y - 0.19 * min(n, 12)))
        ends.append((*f.p(0, far + 1.35 + 0.31 * max(0, min(12, int(math.ceil((y - g - 0.05) / 0.19)))), 0)[:1], max(g, y - 12 * 0.19) if g < y else y, f.p(0, far + 1.35 + 0.31 * max(0, min(12, int(math.ceil((y - g - 0.05) / 0.19)))), 0)[2]))
        swept(self.w, name, ends, 0.85, 1.97, 0.07, self.works.room, 0.34)

    def enter(self):
        q = self.q
        if "enter" in q:
            k, phi = q["enter"]
            y = self.floors[k]
            far, near = self.reach(phi, 0.15), self.reach(phi, -self.thick[k] if self.shape.kind != "dee" else -0.95)
            f = Frame(self.flat((0, 0), y), self.dir(phi))
            true = far
            far -= max(0.0, min(0.5, far - 0.15 - self.corners(np.zeros(2), f, phi, 0.62, 0.0)))
            self.dress(f, *self.dims(1.0, 2.0), np.zeros(2), phi, y, float(np.mean(self.off(y + 1.5))))
            self.works.cut(self.behind(f, *self.dims(1.12, 2.12), near - 0.5, far - 0.4, y), HOLLOW, self.works.room)
            self.works.cut(self.arch(f, 1.0, 2.0, far - 0.5, true + 1.4, y - 0.02), HOLLOW)
            name = f"{self.name} {'store' if 'turret' in q else 'ground'} door"
            self.w.door(name, f.p(0, far - 0.4, y), f.f, self.dims(1.0, 2.0), bar=-1)
            self.leaf(name[len(self.name) + 1:], f, self.dims(1.0, 2.0), self.dims(1.12, 2.12), far - 0.4, y, heavy=True)
            self.stoop(f, true, y, 0.98)
            self.bar(f, self.dims(1.12, 2.12)[0], far - 0.58, y)
            self.threshold(name, f, max(0.3, near - 0.6), far, y)
        if "turret" in q:
            uv, bore = self.turret_place()
            y = self.floors[self.first]
            f = Frame(self.flat(uv, y), self.dir(q["turret"]["phi"]))
            self.works.cut(self.arch(f, 0.95, 2.0, 0.1, bore + 1.6, y), HOLLOW)
            self.w.door(f"{self.name} ground door", f.p(0, bore + 0.45, y), f.f, self.dims(0.95, 2.0), bar=-1)
            self.leaf("ground door", f, self.dims(0.95, 2.0), None, bore + 0.4, y, (bore + 0.4, bore + 1.6), way=-1, heavy=True)
            self.stoop(f, bore + 0.6, y, 0.95)
            self.threshold(f"{self.name} ground door", f, bore - 0.2, bore + 0.6, y)
        if "corner" in q:
            y = self.floors[0]
            f = Frame(self.flat(np.array(q["corner"]["at"]), y), -self.o)
            self.works.cut(self.arch(f, 0.92, 1.95, 0.1, 3.0, y), HOLLOW)
            self.w.door(f"{self.name} ground door", f.p(0, 1.4, y), f.f, self.dims(0.92, 1.95), bar=-1)
            self.leaf("ground door", f, self.dims(0.92, 1.95), None, 1.5, y, (1.5, 3.0), way=-1, heavy=True)
            self.stoop(f, 1.75, y, 0.92)
            self.threshold(f"{self.name} ground door", f, 0.75, 1.75, y)

    def housed(self, f, far):
        x, _, z = f.p(0, far + 0.6, 0)
        return KEEP[0] < x < KEEP[1] and KEEP[2] < z < KEEP[3]

    def bank(self, f, far, y):
        if self.housed(f, far):
            return 0, 0.0
        g = lambda d: max(float(self.w.ground(*f.p(s, far + d, 0)[::2])) for s in (-0.5, 0.0, 0.5))
        if max(g(0.5), g(1.0)) < y + 0.12:
            return 0, 0.0
        n = next((i for i in range(1, 11) if g(1.15 + 0.3 * i) < y + 0.19 * i + 0.1), 10)
        return n, 1.15 + 0.3 * n

    def dugout(self, f, far, y, wide):
        n, end = self.bank(f, far, y)
        if not n:
            return False
        half = max(wide / 2 + 0.16, 0.66)
        g = lambda s, d: float(self.w.ground(*f.p(s, far + d, 0)[::2]))
        for way in (-1, 1):
            a, b = half * way, (half + 0.34) * way
            ends = [(d, max(y + 0.25, g(b * 1.1, d) + 0.16 + self.rng.uniform(-0.03, 0.03))) for d in (-0.4, end * 0.5, end + self.rng.uniform(0.05, 0.3))]
            for (d0, h0), (d1, h1) in zip(ends, ends[1:]):
                self.works.add(f.hull([(s, d + far, v) for s in (a, b) for d, h in ((d0, h0), (d1 + 0.02, h1)) for v in (y - 0.9, h)]), STONE)
        self.works.add(f.box(-half - 0.04, half + 0.04, far - 0.35, far + 1.17, y - 0.9, y - 0.02), STAIRS)
        for i in range(1, n + 1):
            e = self.rng.uniform(-0.012, 0.012)
            self.works.add(f.box(-half - 0.04, half + 0.04, far + 0.86 + 0.3 * i, far + 1.17 + 0.3 * i + (0.3 if i == n else 0.02), y - 0.9, y - 0.02 + 0.19 * i + e), STAIRS)
        room = [f.hull([(s, far + d, v) for s in (-half - 0.08, half + 0.08) for d in (-0.2, 1.17) for v in (y - 0.1, y + 3.2)]), f.box(-wide / 2 - 0.06, wide / 2 + 0.06, far - 1.5, far, y - 0.06, y + 2.0)]
        room += [f.box(-half - 0.08, half + 0.08, far + 0.84 + 0.3 * i, far + 1.19 + 0.3 * i, y - 0.1 + 0.19 * i, y + 3.2 + 0.19 * i) for i in range(1, n + 1)]
        self.w.cut(many(room), "cut", f"tower/{self.id}", "rest")
        return True

    def stoop(self, f, far, y, wide):
        if self.housed(f, far) or self.dugout(f, far, y, wide):
            return
        g = self.w.ground(*f.p(0, far + 1.0, 0)[::2])
        n = int(math.ceil((y - g - 0.05) / 0.19))
        for i in range(max(0, min(n, 12))):
            top = y - i * (y - g) / max(n, 1)
            self.works.add(f.box(-wide / 2 - 0.25 - 0.02 * i, wide / 2 + 0.22 + 0.03 * i, far - 0.35, far + 0.42 + 0.31 * i, g - 1.2, top - (0.0 if i else 0.01)), STAIRS)

    def flight(self, i, lo, hi, heading, start):
        climb = hi - lo
        n = int(round(climb / 0.2)) if climb < 4 else 2 * int(round(climb / 0.4))
        if i == 0 and start is not None:
            return start, n, ((heading - start) % 360 + 360.0 - self.hold) / (n - 1)
        turns = max(1, int(round(climb / 3.4)) if climb < 4 else 2)
        return heading, n, (360.0 * turns - self.hold) / (n - 1)

    def treads(self, marks, heading, start, angle):
        out = []
        for k, (lo, hi) in enumerate(zip(marks, marks[1:])):
            a, n, step = self.flight(k, lo, hi, heading, start)
            for i in range(n):
                g = a + (self.hold / 2 + step * (i - 0.5) if i else 0)
                if apart(g, angle) <= (step / 2 if i else self.hold / 2) + 0.01:
                    out.append(lo + (hi - lo) * i / n)
        return out or [marks[0]]

    def spiral(self, uv, bore, marks, heading, top, start=None):
        y0, y1 = marks[0], marks[-1]
        c = self.flat(uv, y0)
        n = 18
        drift = lambda y: self.flat(uv, y) - c
        ring = lambda r, y: [(c[0] + drift(y)[0] + r * math.cos(TAU * k / n), y, c[1] + drift(y)[1] + r * math.sin(TAU * k / n)) for k in range(n)]
        self.works.cut(skin([ring(bore, y0), ring(bore, (y0 + top) / 2), ring(bore, top)]), HOLLOW)
        fills = []
        hold = self.hold
        for k, (lo, hi) in enumerate(zip(marks, marks[1:])):
            climb = hi - lo
            a, n_, step = self.flight(k, lo, hi, heading, start)
            for i in range(n_ + 1):
                y = lo + climb * i / n_
                a0 = a + hold / 2 + step * (i - 1) if i else a - hold / 2
                a1 = a + hold / 2 + step * i if i else a + hold / 2
                if i == n_:
                    break
                fills.append(self.wedge(uv, bore, a0, a1, y, y - 0.25, i == 0))
        fills.append(self.wedge(uv, bore, heading - hold / 2, heading + hold / 2, y1, y1 - 0.27, True))
        self.works.add(skin([ring(0.1, y0 - 0.5), ring(0.1, y1 + 1.0)]), STAIRS)
        for f in fills:
            self.works.add(f, STAIRS)
        self.w.place("stair", f"{self.name} spiral stair", (c[0], y0, c[1]), self.dir(heading), (bore - 0.1, y1 - y0))
        walk = []
        for k, (lo, hi) in enumerate(zip(marks, marks[1:])):
            climb = hi - lo
            a, n_, step = self.flight(k, lo, hi, heading, start)
            for i in range(0, n_):
                d = self.dir(a + (hold / 2 + step * (i - 0.5) if i else 0))
                q = c + drift(lo) + d * bore * 0.62
                walk.append((q[0], lo + climb * i / n_, q[1], bore - 0.1, 2.0))
        d = self.dir(heading)
        walk.append((c[0] + d[0] * bore * 0.6, y1, c[1] + d[1] * bore * 0.6, bore - 0.1, 2.0))
        self.w.way(f"{self.name} spiral stair", walk)

    def wedge(self, uv, bore, a0, a1, y, low, hold):
        c = self.flat(uv, y)
        out = []
        tight = self.lap < 3
        cuts = [a0 - self.lap, a1 + (0.2 if tight else 0.4)] if not hold else [a0 - self.lap, (a0 + a1) / 2, a1 + (-0.6 if tight else 0.4)]
        wear = self.rng.uniform(0.008, 0.028)
        radii = [0.05, bore * 0.42, bore * 0.68, bore + 0.09]
        dip = [0.0, 0.7, 1.0, 0.1]
        rings = []
        for r, e in zip(radii, dip):
            top, under = [], []
            for i, g in enumerate(cuts):
                d = self.dir(g)
                p = c + d * r
                top.append((p[0], y - (wear * e if i == 0 else wear * e * 0.35), p[1]))
                under.append((p[0], low + (0.075 if tight and hold else 0.04) * i, p[1]))
            rings.append(top + under[::-1])
        r = np.array(rings)
        m = r.shape[1]
        p = r.reshape(-1, 3)
        faces = []
        for i in range(len(radii) - 1):
            for j in range(m):
                q = (j + 1) % m
                faces += [(i * m + j, i * m + q, (i + 1) * m + q), (i * m + j, (i + 1) * m + q, (i + 1) * m + j)]
        half = m // 2
        for base, flip in ((0, False), ((len(radii) - 1) * m, True)):
            for j in range(half - 1):
                quad = [base + j, base + j + 1, base + m - 2 - j, base + m - 1 - j]
                tri = [(quad[0], quad[2], quad[1]), (quad[0], quad[3], quad[2])]
                faces += [t[::-1] for t in tri] if flip else tri
        return shut(p, faces)

    def turret_stair(self):
        q = self.q["turret"]
        uv, bore = self.turret_place()
        marks = self.floors[self.first : q["to"] + 1]
        self.hold = 35.4 if max(b - a for a, b in zip(marks, marks[1:])) >= 4 else 58.0
        self.lap = 1.2 if self.hold < 58 else 3.0
        room = q["phi"] + 180
        self.spiral(uv, bore, marks, room, marks[-1] + 2.15, q["phi"])
        for k in range(self.first + 1, q["to"] + 1):
            y = self.floors[k]
            f = Frame(self.flat(uv, y), self.dir(room))
            far = self.r - 0.6 if k == len(self.floors) - 1 else np.hypot(*uv) - (self.r - self.thick[min(k, len(self.thick) - 1)]) + 1.0
            self.works.cut(self.arch(f, 0.9, 1.92, bore - 0.35, max(bore + 0.75, min(far, 1.9)), y), HOLLOW)
            self.w.door(f"{self.name} stair door {k}", f.p(0, bore + 0.2, y), f.f, self.dims(0.9, 1.92))
            self.leaf(f"stair door {k}", f, self.dims(0.9, 1.92), None, bore + 0.2, y, (bore + 0.2, max(bore + 0.75, min(far, 1.9))), way=-1, lift=0.1 if k == len(self.floors) - 1 else 0.0)
        for _ in np.arange(marks[0] + 2.6, marks[-1], 3.3):
            self.rng.permutation(11)
        self.glims.append((uv, bore, marks, room, q["phi"], bore + 0.6, [q["phi"] + d for d in range(-105, 106, 15)]))

    def stair_lights(self):
        r, n = self.w.rng(f"tower stair lights {self.id}"), 0
        others = [h for h in self.works.hollows if not any(h is s for s in self.shafts)]
        fits = lambda made: all((made ^ h).is_empty() for h in others)
        for uv, bore, marks, room, start, skin_, ways in self.glims:
            y, last = marks[0] + 1.9, None
            while y < marks[-1] + 0.4:
                best = None
                for a in ways:
                    v, c = self.dir(a), self.flat(uv, y)
                    e = c + v * (skin_ + 0.85)
                    if np.hypot(*(e - self.at)) < self.r + 0.55:
                        continue
                    h = min(self.treads(marks, room, start, a), key=lambda h: abs(h + 1.15 - y)) + 1.15 + r.uniform(-0.08, 0.08)
                    if abs(h - y) > 0.9:
                        continue
                    far = sight(self.w.ground, c + v * (skin_ + 0.1), v, h + 0.3, self.id, 6.0)
                    score = min(far, 4.0) - 0.8 * abs(h - y) - (0.02 * max(0.0, 50 - apart(a, last)) if last is not None else 0) + r.uniform(0, 0.4)
                    if far > 1.3 and (best is None or score > best[0]):
                        f = Frame(c, v)
                        half, tall = r.uniform(0.05, 0.062), r.uniform(0.5, 0.7)
                        made = f.hull([(s, bore - 0.1, w_) for s in (-0.2, 0.2) for w_ in (h - 0.04, h + tall + 0.1)] + [(s, bore + 1.35, w_) for s in (-half, half) for w_ in (h + 0.02, h + tall)])
                        if fits(made):
                            best = (score, a, h, f, made, half, tall)
                if best:
                    _, last, h, f, made, half, tall = best
                    self.works.cut(made, OPEN)
                    self.w.place("slit", f"{self.name} stair light {n}", f.p(0, skin_, h), f.f, (round(2 * half, 3), round(tall, 2)))
                    n += 1
                    y = h + r.uniform(2.3, 2.8)
                else:
                    y += 0.5
        for y0, y1, count, pace, lead, start, way, inner, outer in self.climbs:
            y = y0 + 1.6
            while y < y1 + 0.5:
                best = None
                for i in range(2, count):
                    foot = y0 + (y1 - y0) * (i + 0.5) / count
                    h = foot + 1.2
                    if abs(h - y) > 1.0:
                        continue
                    a = start + way * (lead + pace * (i + 0.5))
                    v, c = self.dir(a), self.flat((0, 0), h)
                    skin_ = self.reach(a, float(np.interp(a % 360, *self.turnoff(h + 0.3))))
                    far = view(self.w.ground, c + v * (skin_ + 0.1), v, h + 0.3, self.id, self.own)
                    score = min(far, 4.0) - abs(h - y) + r.uniform(0, 0.3)
                    if far > 1.3 and (best is None or score > best[0]):
                        f = Frame(c, v)
                        half, tall = r.uniform(0.05, 0.062), r.uniform(0.5, 0.7)
                        made = f.hull([(s, outer - 0.12, w_) for s in (-0.24, 0.24) for w_ in (h - 0.05, h + tall + 0.12)] + [(s, skin_ + 0.35, w_) for s in (-half, half) for w_ in (h + 0.02, h + tall)])
                        wide_ = f.box(-0.45, 0.45, outer + 0.02, skin_ + 0.3, h - 0.25, h + tall + 0.3)
                        if fits(wide_):
                            best = (score, h, f, made, half, tall, skin_)
                if best:
                    _, h, f, made, half, tall, skin_ = best
                    self.works.cut(made, OPEN)
                    self.w.place("slit", f"{self.name} stair light {n}", f.p(0, skin_, h), f.f, (round(2 * half, 3), round(tall, 2)))
                    n += 1
                    y = h + r.uniform(2.3, 2.8)
                else:
                    y += 0.5
        if os.environ.get("FORM_TALK"):
            print("   ", self.name, "stair lights", n)

    def corner_stair(self):
        q = self.q["corner"]
        uv = np.array(q["at"], float)
        marks = self.floors[: q["to"] + 1]
        self.hold, self.lap = 58.0, 3.0
        room = math.degrees(math.atan2(-uv[0], -uv[1]))
        self.spiral(uv, 0.95, marks, room, marks[-1] + 2.2, 180.0)
        self.glims.append((uv, 0.95, marks, room, 180.0, 1.68, [90.0, 180.0]))
        for k in range(1, q["to"] + 1):
            y = self.floors[k]
            f = Frame(self.flat(uv, y), self.dir(room))
            self.works.cut(self.arch(f, 0.9, 1.9, 0.6, 2.6 if k < q["to"] else 2.8, y), HOLLOW)
            self.w.door(f"{self.name} stair door {k}", f.p(0, 1.15, y), f.f, self.dims(0.9, 1.9))
            self.leaf(f"stair door {k}", f, self.dims(0.9, 1.9), None, 1.15, y, (1.15, 2.6 if k < q["to"] else 2.8), way=-1, lift=0.1 if k == len(self.floors) - 1 else 0.0)

    def mural(self, k0, k1, start, way):
        y0, y1, n, pace, lead, end = self.span(k0, k1, start, way)
        outer = self.r - 0.69
        inner = outer - 0.95
        mid = (outer + inner) / 2
        up = k1 == len(self.floors) - 1
        def sector(a, b, low, high):
            cuts = [a, (a + b) / 2, b] if abs(b - a) > 8 else [a, b]
            pts = []
            for g in cuts:
                d = self.dir(g)
                for r in (inner, outer / math.cos(deg(abs(b - a) / 4 if len(cuts) == 3 else 0))):
                    for y in (low, high):
                        q = self.flat((0, 0), y) + d * r
                        pts.append((q[0], y, q[1]))
            return hull(pts)
        behind = 8.0
        if (k0, k1) not in self.tied and self.q.get("enter") != (k0, start):
            behind = max(8.0, math.degrees((self.dims(0.9, 2)[0] / 2 + 0.12) / inner) - 1)
        solids = [sector(start - way * behind, start + way * (lead + 0.3), y0, y0 + 2.1)]
        lid = None
        for i in range(n):
            a = start + way * (lead + pace * i)
            last = i == n - 1
            y = y0 + (y1 - y0) * (i + 1) / n + (0 if last else self.lit.uniform(-0.011, 0.011))
            head = y + 2.2 if not up or y + 2.2 < y1 - 0.5 else y1 + 0.5
            if up and head > y1 and lid is None:
                lid = a
            solids.append(sector(a, a + way * (pace + 0.3 + (14 if last else 0)), y, head))
        self.works.cut(many(solids), STAIRS)
        if lid is not None:
            self.guards.append((lid, end, way, inner, y1))
        for phi, k, y in ((start + way * 1.0, k0, y0), (end + way * 6.0, k1, y1)):
            if k == len(self.floors) - 1:
                continue
            f = Frame(self.flat((0, 0), y), self.dir(phi))
            room = self.r - self.thick[k]
            if k == k1 and any(q0 == k1 and apart(b, end) < 14 for q0, _, b, _ in self.q["mural"]):
                continue
            if (k == k0 and ((k0, k1) in self.tied or "enter" in self.q and self.q["enter"] == (k0, start))) or (k == k1 and (k0, k1, "end") in self.tied):
                continue
            self.works.cut(self.arch(f, 0.9, 1.95, room - 0.5, inner + 0.3, y), HOLLOW)
            self.w.door(f"{self.name} stair door {k} {round(phi)}", f.p(0, room, y), -f.f, self.dims(0.9, 1.95))
            self.leaf(f"stair door {k} {round(phi)}", f, self.dims(0.9, 1.95), None, room + 0.13, y, (room - 0.5, room + 0.13))
        self.climbs.append((y0, y1, n, pace, lead, start, way, inner, outer))
        d = self.dir(start + way * lead)
        q = self.flat((0, 0), y0) + d * mid
        self.w.place("stair", f"{self.name} wall stair {k0}", (q[0], y0, q[1]), np.array([-d[1], d[0]]) * way, (0.95, y1 - y0))
        walk = []
        for i in range(0, n + 1, 3):
            e = self.dir(start + way * (lead + pace * i))
            v = self.flat((0, 0), y0) + e * mid
            walk.append((v[0], y0 + (y1 - y0) * i / n, v[1], 0.95, 2.1))
        self.w.way(f"{self.name} wall stair {k0}", walk)

    def hutch(self, how, f, head, b, room, r):
        d0, d1 = head - 1.0, min(head + 0.44, room - 0.1)
        wood = lambda s: self.works.add(s, "timber")
        leaf = lambda s0, s1, d0, d1, v0, v1: wood(f.box(s0, s1, d0, d1, v0, v1))
        w2 = 0.62
        def planks(n, line, thick=0.055):
            for i in range(n):
                a, e = i / n, (i + 1) / n
                lift = 0.03 * (i % 2)
                (s0, h0), (s1, h1) = line(a - 0.01), line(e + 0.01)
                u0, u1 = d0 - r.uniform(0.12, 0.22), d1 + r.uniform(0.06, 0.12)
                wood(f.hull([(s, d, h + lift + v) for s, h in ((s0, h0), (s1, h1)) for d in (u0, u1) for v in (0.0, thick)]))
        if how == "cheek":
            for s in (-1, 1):
                self.works.add(f.box(*sorted((s * 0.46, s * 0.76)), head - 0.86, d1, b - 0.1, b + 0.92 + 0.07 * s), STONE)
                for d in (head - 0.76, d1 - 0.12):
                    leaf(*sorted((s * 0.55, s * 0.67)), d - 0.06, d + 0.06, b + 0.8, b + 2.32 - 0.3 * (d - d0) / (d1 - d0))
            self.works.add(f.box(-0.76, 0.76, d1 - 0.27, d1 + 0.02, b - 0.1, b + 0.9), STONE)
            n = 6
            for i in range(n):
                s0, s1 = -0.86 + 1.72 * i / n, -0.86 + 1.72 * (i + 1) / n
                wood(f.hull([(s, d, h + 0.028 * (i % 2)) for s in (s0 - 0.015, s1 + 0.015) for d, v in ((head - 1.06 - r.uniform(0, 0.08), 2.34), (d1 + 0.12, 2.0)) for h in (b + v, b + v + 0.06)]))
        elif how == "stone":
            half = 0.79
            for s in (-1, 1):
                self.works.add(f.box(*sorted((s * 0.47, s * half)), head - 0.9, d1 + 0.02, b - 0.1, b + 2.08), STONE)
            self.works.add(f.box(-half, half, d1 - 0.24, d1 + 0.03, b - 0.1, b + 2.08), STONE)
            self.works.add(f.hull([(s, d, b + h) for s, h in ((-half - 0.08, 2.05), (half + 0.08, 2.05), (-half - 0.08, 2.17), (half + 0.08, 2.17), (0.05, 2.62)) for d in (head - 0.98, d1 + 0.1)]), "roof")
        elif how == "barrel":
            line = lambda t: (-0.7 * math.cos(math.pi * t), b + 1.62 + 0.72 * math.sin(math.pi * t))
            planks(8, line)
            for s in (-1, 1):
                for d in (d0 + 0.08, d1 - 0.08):
                    leaf(*sorted((s * 0.6, s * 0.72)), d - 0.06, d + 0.06, b - 0.05, b + 1.72)
                leaf(*sorted((s * 0.63, s * 0.7)), head - 0.55, d1, b - 0.05, b + 1.68)
            leaf(-0.66, 0.66, d1 - 0.05, d1 + 0.02, b - 0.05, b + 1.95)
        elif how == "gable":
            for s in (-1, 1):
                planks(4, lambda t, s=s: (s * (0.98 - 0.98 * t), b + 1.24 + 1.24 * t))
                for d in (d0 + 0.1, d1 - 0.1):
                    wood(f.hull([(s * x, d + e, b + h) for e in (-0.05, 0.05) for x, h in ((0.86, -0.05), (0.98, -0.05), (0.86, 1.36), (0.76, 1.36))]))
            leaf(-0.8, 0.8, d1 - 0.06, d1 + 0.01, b - 0.05, b + 1.5)
            wood(f.hull([(s, d, b + h) for d in (d1 - 0.06, d1 + 0.01) for s, h in ((-0.8, 1.45), (0.8, 1.45), (0.0, 2.44))]))
            leaf(-0.06, 0.06, d0 - 0.24, d1 + 0.14, b + 2.4, b + 2.54)
        else:
            for s, h in ((-1, 2.46), (1, 2.0)):
                for d in (d0 + 0.08, d1 - 0.08):
                    leaf(*sorted((s * 0.6, s * 0.72)), d - 0.06, d + 0.06, b - 0.05, b + h)
            planks(6, lambda t: (-0.84 + 1.72 * t, b + 2.46 - 0.47 * t))
            for i in range(4):
                a = d0 + 0.02 + (d1 - d0 - 0.04) * i / 4
                leaf(0.63, 0.69 + 0.02 * (i % 2), a, a + (d1 - d0 - 0.04) / 4 - 0.012, b - 0.05 + r.uniform(0, 0.05), b + 1.98)
            leaf(-0.62, 0.62, d1 - 0.05, d1 + 0.02, b - 0.05, b + 1.98)

    def guard(self, a, b, way, inner, y):
        r = self.lit
        mach = self.q["crown"] == "mach"
        point = lambda g, d, v: (lambda q: (q[0], y + v, q[1]))(self.flat((0, 0), y) + self.dir(g) * d)
        a -= way * 3
        wide = math.degrees(0.24 / (inner + 0.5))
        if "spire" in self.q:
            span = np.linspace(a, b - way * 2 if mach else a + way * 38, 9 if mach else 6)
            d0, d1 = (inner + 0.92, inner + 1.16) if mach else (inner - 0.24, inner + 0.03)
            e0, e1 = (inner - 0.42, d1) if mach else (d0, self.r - self.wall + self.lip + 0.05)
            self.works.add(hull([point(q, d, v) for q in (a - way * wide, a + way * 0.4) for d, t in ((e0, 0.8), (e1, 0.84)) for v in (-0.15, t)]), dict(side="dressed", top="wall_top", bottom="dressed"))
            for g, e in zip(span, span[1:]):
                h, k = 0.82 + 0.03 * hum(g * 0.3, 5), 0.82 + 0.03 * hum(e * 0.3, 5)
                self.works.add(hull([point(q, d, v) for q, t in ((g, h), (e + way * 0.4, k)) for d in (d0, d1) for v in (-0.15, t)]), dict(side="dressed", top="wall_top", bottom="dressed"))
            if mach:
                span = np.linspace(a, b - way * 5, 8)
                rise = [0.52 + r.uniform(-0.03, 0.03) for _ in span]
                for g, e, h, k in zip(span, span[1:], rise, rise[1:]):
                    self.works.add(hull([point(q, d, v) for q, t in ((g - way * 0.2, h), (e + way * 0.2, k)) for d, v in ((inner - 0.5, -0.15), (inner - 0.05, -0.15), (inner - 0.05, 0.05), (inner - 0.36, t), (inner - 0.5, t))]), dict(side="dressed", top="wall_top", bottom="dressed"))
            return
        posts = np.linspace(a, b - way * 4, 4)
        tops = [1.02 + r.uniform(-0.05, 0.05) for _ in posts]
        for g, h in zip(posts, tops):
            q = Frame(self.flat((0, 0), y), self.dir(g))
            self.works.add(q.box(-0.06, 0.06, inner - 0.1, inner + 0.02, y - 0.3, y + h + 0.08), "timber")
        for low in (0.0, 0.47):
            self.works.add(hull([point(q, d, tops[0] - low + v) for q in (a - way * 0.35, a + way * 0.35) for d in (inner - 0.07, self.r - self.wall + self.lip + 0.05) for v in (-0.09, 0.0)]), "timber")
        for (g, h), (e, k) in zip(zip(posts, tops), zip(posts[1:], tops[1:])):
            for low in (0.0, 0.47):
                self.works.add(hull([point(q, d, t - low + v) for q, t in ((g, h), (e, k)) for d in (inner - 0.075, inner - 0.005) for v in (-0.09, 0.0)]), "timber")

    def lid(self, k, f, head, b, g):
        r = self.w.rng(f"tower lid {self.id} {k}")
        top = k == len(self.floors) - 2
        tall = r.uniform(0.17, 0.24) if top else r.uniform(0.1, 0.14)
        kind = DRESSED if top and self.id in (3, 7, 14) else "timber"
        wide = 0.13 if top else 0.1
        c = head - 0.33
        kerbs = [(-0.42 - wide, 0.42 + wide, head + 0.11, head + 0.12 + wide), (-0.42 - wide, 0.42 + wide, head - 0.78 - wide, head - 0.77), (*sorted((-g * (0.42 + wide), -g * 0.4)), head - 0.78 - wide, head + 0.12 + wide)]
        for s0, s1, d0, d1 in kerbs if top or r.random() < 0.66 else ():
            self.works.add(f.box(s0, s1, d0, d1, b - 0.06, b + tall + r.uniform(-0.012, 0.012)), kind)
        room = (self.r - (self.wall if top else self.thick[k + 1])) if k + 1 < len(self.thick) or top else 0
        spot = f.p(0, c, b)
        side = np.array(f.p(-g, c, b)) - np.array(spot)
        f, head = Frame((spot[0], spot[2]), (side[0], side[2])), 0.28
        room = 9.0
        if top and self.id in (3, 7, 8, 14):
            return self.hutch({3: "cheek", 7: "lean", 8: "stone", 9: "barrel", 14: "gable"}[self.id], f, head, b, room, r)
        if top and self.q.get("hutch"):
            d0, d1, w2 = head - 1.0, min(head + 0.42, room - 0.12), 0.68
            y0, y1 = b + 2.3, b + 1.86
            line = lambda d: y0 + (y1 - y0) * (d - d0) / (d1 - d0)
            for s in (-w2, w2):
                self.works.add(f.hull([(s + e, d, v) for e in (-0.035, 0.035) for d, v in ((d0, b - 0.05), (d1, b - 0.05), (d0, line(d0)), (d1, line(d1)))]), "timber")
                for d in (d0 + 0.05, d1 - 0.05):
                    self.works.add(f.box(s - 0.06, s + 0.06, d - 0.06, d + 0.06, b - 0.05, line(d) + 0.01), "timber")
            self.works.add(f.box(-w2, w2, d1 - 0.035, d1 + 0.035, b - 0.05, line(d1)), "timber")
            self.works.add(f.box(-w2, w2, d0 - 0.04, d0 + 0.05, line(d0) - 0.13, line(d0)), "timber")
            n = 5
            for i in range(n):
                s0, s1 = -w2 - 0.17 + (2 * w2 + 0.34) * i / n, -w2 - 0.17 + (2 * w2 + 0.34) * (i + 1) / n
                lift = 0.028 * (i % 2)
                self.works.add(f.hull([(s, d, line(d) + v + lift) for s in (s0 - 0.02, s1 + 0.02) for d in (d0 - r.uniform(0.14, 0.2), d1 + r.uniform(0.12, 0.17)) for v in (-0.02, 0.045)]), "timber")
            leaf = r.uniform(0.95, 1.2)
            c, e = math.cos(leaf), math.sin(leaf)
            self.works.add(f.hull([(-w2 + 0.05 + u * c - v * e, d0 - u * e - v * c, h) for u in (0.0, 1.16) for v in (0.0, 0.06) for h in (b + 0.05, b + 1.85)]), "timber")
            return
        if (top or r.random() < 0.55) and head + 0.95 < room + 0.3:
            lean = r.uniform(0.12, 0.3)
            d = head + 0.17 + wide
            high = r.uniform(0.9, 1.0)
            back = lean * high
            self.works.add(f.hull([(s, d + o + back * h / high, b + 0.0 + h) for s in (-0.46, 0.46) for h in (-0.02, high) for o in (0.0, 0.065)]), "timber")
            for h in (0.2, high - 0.22):
                self.works.add(f.hull([(s, d + o + back * v / high, b + v) for s in (-0.4, 0.4) for v in (h, h + 0.11) for o in (-0.035, 0.01)]), "timber")

    def step_off(self, k, phi, head):
        top = k == len(self.floors) - 2
        busy = [(a, h) for kk, a, h, kind in self.taken if kk == k + 1 and kind != "ladder"]
        busy += [(a, 0.7) for kk, a in self.q.get("hatch", {}).items() if kk == k + 1]
        if top and "turret" in self.q:
            busy.append((self.q["turret"]["phi"], 1.4))
        def free(g):
            a = phi + g * math.degrees(math.atan2(1.0, max(0.6, head - 0.33)))
            room = min([apart(a, b) * head / 57.3 - h for b, h in busy] or [3.0])
            return min(room, 1.5) + (0.8 * math.cos(deg(a)) if self.shape.kind == "dee" else 0.0)
        return max((1, -1), key=free)

    def ladder(self, k, phi):
        a, b = self.floors[k], self.floors[k + 1]
        wide = self.r - self.thick[k]
        vault = self.q["ceil"][k] == "vault"
        f = Frame(self.flat((0, 0), a), self.dir(phi))
        head = wide * (0.52 if vault else 0.86)
        if "house" in self.q and k == len(self.floors) - 2:
            u, v = abs(math.sin(deg(phi))), abs(math.cos(deg(phi)))
            head = min(head, min((self.q["house"][0] - 0.95) / max(u, 0.01), (self.q["house"][1] - 0.95) / max(v, 0.01)))
        if self.shape.kind == "dee" and abs(phi) > 90:
            head = min(wide * 0.8, 1.0)
        top = k == len(self.floors) - 2
        room = self.r - (self.wall if top else self.thick[k + 1])
        if top and (self.id in (3, 7, 8, 14) or self.q.get("hutch")):
            head = min(head, room - 0.62)
        r = self.w.rng(f"tower ladder {self.id} {k}")
        g = self.step_off(k, phi, head)
        foot = max(head - (b - a) * 0.21, min(0.5, head - 0.6))
        half_, back_ = (0.425, 0.93) if self.id == 15 and k == 0 else (0.4, 0.78)
        self.works.cut(f.box(-half_, half_, head - back_, head + 0.12, b - (1.4 if vault else 0.6), b + 0.3), dict(side="opening", top="timber", bottom="opening"))
        lean = (head - foot) / (b - a)
        clear = {3: 0.04, 8: 0.04}.get(self.id, 0.16) if top and (self.id in (3, 7, 8, 14) or self.q.get("hutch")) else room - head - 0.12
        rise, half = min(r.uniform(1.0, 1.25), max(0.3, clear / max(lean, 0.05))), r.uniform(0.19, 0.26)
        shift = g * (0.4 - half - 0.025)
        for s in (shift - half, shift + half):
            over = -0.005 if (s - shift) * g > 0 else rise
            self.works.add(f.hull([(s + e, foot + d + (h - a) * lean, h) for e in (-0.035, 0.035) for d in (-0.05, 0.05) for h in (a - 0.02, b + over)]), "timber")
        n = int(round((b - a) / 0.27))
        for i in range(1, n + 1):
            h = a + (b - 0.035 - a) * i / n
            d = foot + (h - a) * lean
            self.works.add(f.box(shift - half - 0.01, shift + half + 0.01, d - (tread := (0.1 if i > n - 4 else 0.03) if self.id == 15 else 0.075 if i > n - 3 else 0.03), d + tread, h - 0.03, h + 0.03), "timber")
        self.lid(k, f, head, b, g)
        self.w.place("ladder", f"{self.name} ladder {k}", f.p(0, foot, a), f.f, (0.5, b - a))
        c = self.flat((0, 0), a)
        self.rungs.append((k, f, foot, head, a, b, g))

    def climbing(self, solid_):
        def swept_(q0, q1, low=0.6):
            return hull([(q[0] + e, q[1] + v, q[2] + g) for q in (q0, q1) for e in (-0.2, 0.2) for g in (-0.2, 0.2) for v in (low, 1.6)])
        for k, f, foot, head, a, b, g in self.rungs:
            c0, c1 = self.flat((0, 0), a), self.flat((0, 0), b)
            tries = []
            for side in (0.75, 0.9, 1.05, 1.2):
                for turn in (0.0, 0.6, 1.1):
                    rest = [f.p(0, head - 0.36, b), f.p(g * side, head - 0.36, b)] + ([f.p(g * side, head - 0.36 - turn, b)] if turn else []) + [(c1[0], b, c1[1])]
                    held = min((solid_ ^ box_(q[0], q[1] - 0.12, q[2], b=0.26)).volume() for q in rest[1:-1])
                    tries.append((round(sum((solid_ ^ swept_(u, v)).volume() for u, v in zip(rest, rest[1:])), 4) + (0.0 if held > 0.0005 else 1.0) + 0.0001 * (side + turn), rest))
            cost, rest = min(tries, key=lambda t: t[0])
            lean = (head - foot) / (b - a)
            up = (solid_ ^ hull([f.p(s, d + e + v * lean, y + v) for d, y in ((foot - 0.36, a), (head - 0.36, b)) for s in (-0.2, 0.2) for v in (0.6, 1.6) for e in (-0.2, 0.16)])).volume()
            self.tight[k] = (round(up, 4), round(cost, 4))
            self.w.way(f"{self.name} ladder {k}", [(c0[0], a, c0[1], 0.8, 2.0), (*f.p(0, foot - 0.36, a), 0.55, 2.0)] + [(*q, 0.55, 2.0) for q in rest[:-1]] + [(c1[0], b, c1[1], 0.8, 2.0)])

    def recessed(self, phi, y):
        return 0.085 if "breach" in self.q and y > self.top - self.q["breach"][2] - 0.4 and apart(phi, self.q["breach"][0]) < 62 else 0.0

    def shell(self, points, y):
        ring = self.shape.ring(self.off(y))
        a, b = ring, np.roll(ring, -1, 0)
        e = b - a
        out = 9.0
        for q in np.asarray(points, float):
            u = np.clip(((q - a) * e).sum(1) / (e * e).sum(1), 0, 1)
            out = min(out, float(np.hypot(*(q - a - u[:, None] * e).T).min()))
        return out

    def flue(self, phi, flue, stack):
        d = self.reach(phi, 0) - stack[2] - flue[1] / 2 - 0.05
        k, high = self.q["hearth"][0], self.q["hearth"][3]
        v = np.array([math.sin(deg(phi)), math.cos(deg(phi))])
        side = np.array([v[1], -v[0]])
        for _ in range(40):
            ends = [v * (d + flue[1] / 2) + side * s * flue[0] / 2 for s in (-1, 1)]
            if all(self.shell(ends, y) - self.recessed(phi, y) >= 0.27 for y in np.linspace(self.floors[k] + high, self.top - 0.35, 7)):
                break
            d -= 0.02
        return d

    def hearth(self):
        if not self.q["hearth"]:
            return
        k, phi, wide, high, deep, style, flue, stack = self.q["hearth"]
        y, t = self.floors[k], self.thick[k]
        f = Frame(self.flat((0, 0), y), self.dir(phi))
        room, far = self.reach(phi, -t), self.reach(phi, 0)
        deep = min(deep, far - room - 0.45)
        half, w2, d2 = wide / 2, flue[0] / 2, flue[1] / 2
        roofed = self.q["crown"] == "roof"
        self.works.piece = self.works.room
        if style in ("arch", "corner"):
            self.works.cut(f.arch(wide, high, room - 0.4, room + deep, y + 0.01, rise=wide * (0.5 if style == "corner" else 0.24)), HOLLOW)
        else:
            self.works.cut(f.box(-half, half, room - 0.4, room + deep, y + 0.01, y + high), HOLLOW)
        d = min(room + deep - d2, far - PARAPET - 0.35) if roofed else self.flue(phi, flue, stack)
        neck = min(high + 0.95, self.floors[k + 1] - y - 0.5)
        self.works.cut(f.hull([(s, e, y + high - (0.35 if style in ("arch", "corner") else 0.05)) for s in (-half * 0.7, half * 0.7) for e in (room + (0.16 if style in ("arch", "corner") else 0.02), room + deep)] + [(s, d + e, y + neck) for s in (-w2, w2) for e in (-d2, d2)]), HOLLOW)
        up = min(high + self.rng.uniform(1.25, 1.6), self.floors[k + 1] - y - 0.45)
        if style in ("hood", "beam"):
            for s in (-half - 0.15, half + 0.15):
                self.works.add(f.box(s - 0.14, s + 0.14, room - 0.24, room + 0.1, y - 0.02, y + high + 0.06), DRESSED)
        if style == "shelf":
            for s in (-half - 0.12, half + 0.12):
                self.works.add(f.hull([(s + e, room + 0.12, y + v) for e in (-0.12, 0.12) for v in (high - 0.45, high + 0.06)] + [(s + e, room - g, y + v) for e in (-0.12, 0.12) for g, v in ((0.05, high - 0.42), (0.3, high - 0.12), (0.3, high + 0.06))]), DRESSED)
        if style in ("hood", "shelf"):
            self.works.add(f.hull([(s, e, y + high + h) for s in (-half - 0.32, half + 0.32) for e, h in ((room - 0.38, 0.04), (room + 0.12, 0.04), (room - 0.38, 0.27), (room + 0.12, 0.27))]), DRESSED)
            self.works.add(f.hull([(s, e, y + high + 0.26) for s in (-half - 0.24, half + 0.24) for e in (room - 0.3, room + 0.12)] + [(s, room + e, y + up) for s in (-w2 - 0.18, w2 + 0.18) for e in (0.0, 0.12)]), STONE)
        elif style == "beam":
            self.works.add(f.box(-half - 0.4, half + 0.4, room - 0.27, room + 0.1, y + high + 0.03, y + high + 0.29), "timber")
            self.works.add(f.hull([(s, e, y + high + 0.28) for s in (-half - 0.27, half + 0.27) for e in (room - 0.24, room + 0.12)] + [(s, room + e, y + up) for s in (-half * 0.8, half * 0.8) for e in (-0.06, 0.12)]), STONE)
        self.works.piece = f"tower/{self.id}"
        self.w.place("hearth", f"{self.name} hearth", f.p(0, room, y), -f.f, (wide, high))
        if roofed:
            y1 = self.floors[k + 1] + stack[1]
            self.works.cut(f.box(-w2, w2, d - d2, d + d2, y + neck - 0.1, y1), OPEN)
            self.works.cut(f.hull([(s, d + e, y1 - 0.4 + v) for s in (-w2, w2) for e in (-d2, d2) for v in (0, 0.4)] + [(s, far + 0.6, y1 + 0.35 + v) for s in (-w2, w2) for v in (0, 0.36)]), OPEN)
            self.w.place("vent", f"{self.name} flue", f.p(0, far, y1 + 0.3), f.f, (2 * w2, 0.38))
            return
        kind, tall, fat = stack
        top = self.top + tall
        if kind == "square":
            self.works.add(f.hull([(s * (fat + w2), d + e * (fat + d2), v) for s in (-1, 1) for e in (-1, 1) for v in (self.top - 0.3, top)]), STONE)
            self.works.add(f.box(-fat - w2 - 0.07, fat + w2 + 0.07, d - fat - d2 - 0.07, d + fat + d2 + 0.07, top - 0.35, top - 0.2), DRESSED)
        elif kind == "stump":
            self.works.add(f.hull([(s * (fat + w2), d + e * (fat + d2), v) for s in (-1, 1) for e in (-1, 1) for v in (self.top - 0.3, top - 0.35 + 0.3 * self.rng.random())]), STONE)
        elif kind == "gable":
            self.works.add(f.hull([(s * (fat + w2), d + e * (fat + d2), v) for s in (-1, 1) for e in (-1, 1) for v in (self.top - 0.3, top - 0.45)] + [(s * (fat + w2), d, top) for s in (-1, 1)]), STONE)
            for s in (-1, 1):
                self.works.cut(f.box(*sorted((s * (w2 - 0.05), s * (fat + w2 + 0.3))), d - 0.11, d + 0.11, top - 0.8, top - 0.42), OPEN)
        else:
            c = f.p(0, d, 0)
            n = 8 if kind == "eight" else 14
            size = fat + max(w2, d2)
            wide_, rise_ = size + {4: 0.09, 12: 0.03}.get(self.id, 0.13), {2: 0.78, 4: 1.05, 12: 0.92}.get(self.id, 0.85)
            block = [(s, e) for s in (-wide_, wide_) for e in (d - wide_, d + size - 0.03)]
            self.works.add(f.hull([(s, e, self.top + v) for s, e in block for v in (-0.3, rise_)]), DRESSED)
            self.works.add(f.hull([(s, e, self.top + rise_ - 0.02) for s, e in block] + [(size * 0.9 * math.cos(TAU * (j + 0.5) / 8), d + size * 0.9 * math.sin(TAU * (j + 0.5) / 8), self.top + rise_ + 0.42) for j in range(8)]), DRESSED)
            self.works.add(round_((c[0], c[2]), size, self.top - 0.3, top, size * 0.93, sides=n), STONE)
            if self.id == 12:
                self.works.add(round_((c[0], c[2]), size + 0.07, top - 0.1, top + 0.28, size * 0.62, sides=n), DRESSED)
            elif self.id == 4:
                self.works.cut(f.hull([(s, e, v) for s in (-1, 1) for e, v in ((d - 1, top - 0.75), (d - 1, top + 0.6), (d + 1, top - 0.1), (d + 1, top + 0.6))]), dict(side="rubble", top="rubble", bottom="rubble"))
                self.works.cut(f.hull([(s, e, v) for e in (d - 1, d + 1) for s, v in ((0.05, top - 0.35), (0.05, top + 0.6), (1, top - 0.72), (1, top + 0.6))]), dict(side="rubble", top="rubble", bottom="rubble"))
            else:
                self.works.add(round_((c[0], c[2]), size + 0.09, top - 0.42, top - 0.26, sides=n), DRESSED)
                for g in range(2):
                    e = (d, 0.0) if g else (0.0, 0.0)
                    self.works.cut(f.box(-1, 1, d - 0.07, d + 0.07, top - 0.2, top - 0.02) if g else f.box(-0.07, 0.07, d - 1, d + 1, top - 0.2, top - 0.02), OPEN)
        self.works.cut(f.box(-w2, w2, d - d2, d + d2, y + neck - 0.1, top + (0.5 if kind != "gable" else -0.5)), OPEN)
        if kind == "gable":
            for i, s in enumerate((-1, 1)):
                self.w.place("vent", f"{self.name} flue {'ab'[i]}", f.p(s * (fat + w2), d, top - 0.8), f.r * s, (0.22, 0.38))
            return
        self.w.place("flue", f"{self.name} flue", f.p(0, d, top), (0, 1), (2 * w2, 2 * d2))

    def latrine(self):
        if not self.q["latrine"]:
            return
        k, phi, *more = self.q["latrine"]
        y, t = self.floors[k], self.thick[k]
        f = Frame(self.flat((0, 0), y), self.dir(phi))
        room, far = self.reach(phi, -t), self.reach(phi, float(np.mean(self.off(y))))
        out = far + self.rng.uniform(0.6, 0.7)
        half = self.rng.uniform(0.66, 0.76)
        if self.id in (2, 5):
            return self.chute(f, y, room, far)
        low_ = self.id == 2
        self.works.add(f.hull([(s, d, y + v) for s in (-half, half) for d, v in ((far - 0.6, -0.14), (out, -0.14), (far - 0.6, 1.98 if not low_ else 1.72), (out - 0.02, 1.98 if not low_ else 1.72))]), STONE)
        if more:
            half = 0.6
            ys = [self.base] + [v for v in np.arange(self.sunk, y - 0.6, 2.2)] + [y - 0.1]
            rings = []
            for v in ys:
                q = Frame(self.flat((0, 0), v), self.dir(phi))
                e = self.reach(phi, float(np.mean(self.off(v))))
                tip = min(e + 0.62, self.r + 0.8)
                rings.append([q.p(-half, e - 0.5, v), q.p(half, e - 0.5, v), q.p(half - 0.03, tip, v), q.p(-half + 0.03, tip, v)])
            self.works.add(skin(rings), STONE)
            foot = max(self.w.ground(*f.p(u, far + 1.4, 0)[::2]) for u in (-0.5, 0, 0.5))
            hold = Frame(self.flat((0, 0), foot), self.dir(phi))
            e = min(self.reach(phi, float(np.mean(self.off(foot + 0.5)))) + 0.62, self.r + 0.8)
            for lo, hi in zip(ys[1:], ys[2:]):
                if hi > foot + 0.05:
                    self.works.cut(hull([q.p(u, d, v) for v in (max(lo, foot + 0.05), hi + 0.02) for q in (Frame(self.flat((0, 0), v), self.dir(phi)),) for u in (-0.26, 0.26) for d in (min(self.reach(phi, float(np.mean(self.off(v)))) + 0.62, self.r + 0.8) - 0.62, min(self.reach(phi, float(np.mean(self.off(v)))) + 0.62, self.r + 0.8) - 0.24)]), OPEN)
            self.works.cut(hold.arch(0.62, 0.78, e - 0.5, e + 0.4, foot + 0.05, rise=0.2), OPEN)
            self.works.add(hold.box(-0.36, 0.36, e - 0.2, e - 0.12, foot - 0.4, foot + 0.72), "timber")
            self.w.place("drain", f"{self.name} soil vault", hold.p(0, e, foot + 0.05), hold.f, (0.62, 0.78))
        for s in (-half + 0.13, half - 0.13) if not more and not low_ else ():
            for low, high, d0, d1 in ((-0.86, -0.60, 0.06, 0.24), (-0.61, -0.37, 0.24, 0.42), (-0.38, -0.13, 0.42, out - far - 0.03)):
                self.stone(f.hull([(s + e, far - 0.35, y + v) for e in (-0.13, 0.13) for v in (low, high)] + [(s + e, far + d, y + v) for e in (-0.13, 0.13) for d, v in ((d0, low), (d1 - 0.04, low + 0.08), (d1, low + 0.15), (d1, high))]), f, vary=0.03)
        if low_:
            for s in (-half + 0.2, half - 0.2):
                self.stone(f.hull([(s + e, far - 0.35, y + v) for e in (-0.2, 0.2) for v in (-0.72, -0.12)] + [(s + e, far + (out - far - 0.02) * math.sin(q), y - 0.12 - 0.6 * math.cos(q)) for e in (-0.2, 0.2) for q in (0.25, 0.6, 0.95, 1.3, 1.57)]), f, vary=0.03)
            self.works.add(f.hull([(s, d, y + v) for d in (far - 0.4, out + 0.07) for s, v in ((-half - 0.08, 1.7), (half + 0.08, 1.7), (-half - 0.08, 1.8), (half + 0.08, 1.8), (0.0, 2.3))]), DRESSED)
        else:
            steep = 2.72 if self.id != 4 else 2.34
            self.works.add(f.hull([(s, d, y + v) for s in (-half - 0.05, half + 0.05) for d, v in ((far - 0.4, 1.96), (out + 0.06, 1.96), (far - 0.4, steep), (out + 0.06, 2.06))]), DRESSED)
        self.works.cut(self.arch(f, 0.74, 1.9, room - 0.5, far - 0.3, y), HOLLOW, self.works.room)
        self.works.cut(f.box(-half + 0.26, half - 0.26, far - 0.5, out - 0.2, y + 0.46, y + (1.84 if not low_ else 1.6)), HOLLOW, self.works.room)
        self.works.cut(f.box(-0.26, 0.26, far + 0.08, out - 0.18, y - 0.5, y + 0.6), OPEN)
        s = {1: 0.0, 2: 0.22, 4: -0.3}.get(self.id, 0.0)
        self.works.cut(f.box(s - 0.05, s + 0.05, out - 0.4, out + 0.4, y + 1.15, y + (1.55 if not low_ else 1.4)), OPEN)
        self.w.place("drain", f"{self.name} latrine", f.p(0, out - 0.37, y + 0.46), f.f, (0.52, out - far - 0.26))

    def closet(self, kind, k, phi):
        y, r = self.floors[k], self.w.rng(f"tower closet {self.id}")
        f = Frame(self.flat((0, 0), y), self.dir(phi))
        room = self.reach(phi, -self.thick[k])
        skin_ = lambda v: self.reach(phi, float(np.interp(phi % 360, *self.turnoff(v))))
        far = skin_(y)
        way = self.works.room
        if self.shape.kind == "square":
            face = 90 * round(phi / 90)
            s = math.tan(deg(phi - face)) * self.r
            f = Frame(self.flat(np.array([math.cos(deg(face)), -math.sin(deg(face))]) * s, y), self.dir(face))
            room, far = self.r - self.thick[k], self.r + float(np.mean(self.off(y)))
        if kind == "round":
            c = far + 0.1
            ring = lambda e, v: [f.p(e * math.cos(TAU * i / 12), c + e * math.sin(TAU * i / 12), v) for i in range(12)]
            self.works.add(skin([ring(0.14, y - 1.42), ring(0.4, y - 0.98), ring(0.44, y - 0.82), ring(0.6, y - 0.5), ring(0.64, y - 0.33), ring(0.76, y - 0.1), ring(0.75, y + 1.0), ring(0.73, y + 2.02)]), STONE)
            self.works.add(skin([ring(0.83, y + 1.97), ring(0.86, y + 2.08), ring(0.5, y + 2.52), ring(0.08, y + 2.96)]), "roof")
            self.works.cut(self.arch(f, 0.72, 1.86, room - 0.5, far - 0.36, y), HOLLOW, way)
            self.works.cut(skin([ring(0.47, y + 0.46), ring(0.47, y + 1.55), ring(0.3, y + 1.82)]), HOLLOW, way)
            self.works.cut(f.box(-0.3, 0.3, far - 0.45, far + 0.1, y + 0.46, y + 1.72), HOLLOW, way)
            self.works.cut(f.box(-0.14, 0.14, far + 0.04, far + 0.36, y - 1.6, y + 0.6), OPEN)
            self.works.cut(f.box(-0.05, 0.05, far + 0.4, far + 1.2, y + 1.12, y + 1.46), OPEN)
            self.w.place("drain", f"{self.name} latrine", f.p(0, far + 0.2, y + 0.46), f.f, (0.28, 0.32))
        elif kind == "timber":
            half, out = 0.56, far + 0.98
            wood = lambda s: self.works.add(s, "timber")
            for s in (-half + 0.1, half - 0.1):
                wood(f.box(s - 0.085, s + 0.085, far - 0.9, out + 0.14, y - 0.27, y - 0.04))
                wood(f.hull([(s + e, d, y + v) for e in (-0.06, 0.06) for d, v in ((far - 0.12, -1.32), (far - 0.12, -1.12), (far + 0.02, -1.32), (out - 0.2, -0.25), (out - 0.02, -0.25))]))
            for s in (-half, half):
                for d, v in ((far + 0.02, 2.2), (out - 0.05, 1.84)):
                    wood(f.box(s - 0.055, s + 0.055, d - 0.055, d + 0.055, y - 0.05, y + v))
                wood(f.hull([(s + e, d, y + v) for e in (-0.028, 0.028) for d, v in ((far - 0.05, -0.05), (out, -0.05), (far - 0.05, 2.16), (out, 1.8))]))
            wood(f.box(-half, half, far - 0.05, out, y - 0.05, y + 0.02))
            n, s = 5, -half
            for i in range(n):
                e = -half + 2 * half * (i + 1) / n
                wood(f.box(s - 0.004, e + 0.004, out - 0.03 + 0.022 * (i % 2), out + 0.03 + 0.022 * (i % 2), y - 0.12 - r.uniform(0, 0.07), y + (1.82 if i != 2 else 1.3)))
                s = e
            wood(f.box(-half, half, far + 0.36, out, y, y + 0.45))
            for i in range(4):
                s0, s1 = -half - 0.16 + (2 * half + 0.32) * i / 4, -half - 0.16 + (2 * half + 0.32) * (i + 1) / 4
                lift = 0.03 * (i % 2)
                wood(f.hull([(s, d, y + v + lift) for s in (s0 - 0.02, s1 + 0.02) for d, v in ((far - 0.08, 2.18), (far - 0.08, 2.25), (out + 0.2 + r.uniform(-0.03, 0.04), 1.77), (out + 0.22, 1.84))]))
            self.works.cut(self.arch(f, 0.74, 1.86, room - 0.5, far + 0.03, y), HOLLOW, way)
            self.works.cut(f.box(-0.14, 0.14, far + 0.5, far + 0.8, y - 0.4, y + 0.6), "timber")
            self.w.place("drain", f"{self.name} latrine", f.p(0, far + 0.65, y + 0.45), f.f, (0.28, 0.3))
        elif kind == "trough":
            self.works.cut(self.arch(f, 0.78, 1.88, room - 0.5, far - 0.55, y), HOLLOW, way)
            self.works.add(f.box(-0.45, 0.45, far - 1.12, far - 0.45, y - 0.02, y + 0.45), DRESSED, way)
            self.works.add(f.box(-0.45, 0.45, far - 0.66, far - 0.45, y + 0.4, y + 0.72), DRESSED, way)
            self.works.cut(f.box(-0.15, 0.15, far - 1.0, far - 0.7, y - 1.0, y + 0.6), OPEN)
            e = skin_(y - 1.5)
            for v0, v1, d in ((-2.3, -2.0, 0.12), (-2.03, -1.74, 0.26)):
                self.works.add(f.hull([(s, e - 0.4, y + v) for s in (-0.17, 0.17) for v in (v0, v1)] + [(s, e + d - o, y + v) for s in (-0.17, 0.17) for o, v in ((0.12, v0), (0.0, v0 + 0.14), (0.0, v1))]), DRESSED)
            self.works.add(f.hull([(s, d, y + v) for s in (-0.25, 0.25) for d, v in ((e - 0.4, -1.77), (e + 0.62, -1.86), (e - 0.4, -1.2), (e + 0.02, -1.28), (e + 0.62, -1.56))]), DRESSED)
            self.works.cut(f.hull([(s, d, y + v) for s in (-0.13, 0.13) for d, v in ((far - 1.0, -0.72), (far - 0.7, -0.6), (far - 1.0, -1.06), (e + 0.8, -1.76), (e + 0.8, -1.2))]), OPEN)
            self.works.cut(f.box(-0.05, 0.05, far - 0.8, far + 0.4, y + 1.2, y + 1.55), OPEN)
            self.w.place("drain", f"{self.name} latrine", f.p(0, far - 0.85, y + 0.45), f.f, (0.3, 0.3))
        else:
            wide, high = 0.92, 1.3
            deep = min(0.62, far - room - 0.7)
            self.works.cut(f.arch(wide, high, room - 0.4, room + deep, y + 0.78, rise=0.36, point=True), HOLLOW, way)
            self.works.add(f.hull([(s * e, d, y + v) for s in (-1, 1) for e, d, v in ((0.53, room - 0.16, 0.8), (0.53, room + 0.1, 0.8), (0.53, room - 0.16, 0.69), (0.36, room + 0.02, 0.5), (0.36, room + 0.1, 0.5))]), DRESSED, way)
            self.works.cut(f.hull([(s * e, d, y + v) for s in (-1, 1) for e, d, v in ((0.34, room - 0.06, 0.95), (0.34, room + deep - 0.12, 0.95), (0.24, room + 0.02, 0.69), (0.24, room + deep - 0.2, 0.67))]), DRESSED, way)
            self.works.cut(f.box(-0.4, 0.4, room + deep - 0.24, room + deep - 0.02, y + 1.36, y + 1.42), DRESSED, way)
            e = skin_(y + 0.3)
            self.works.add(f.hull([(s, d, y + v) for s in (-0.13, 0.13) for d, v in ((e - 0.3, 0.42), (e + 0.4, 0.3), (e - 0.3, 0.12), (e + 0.1, 0.1), (e + 0.4, 0.18))]), DRESSED)
            self.works.cut(f.hull([(s, d, y + v) for s in (-0.055, 0.055) for d, v in ((room + deep - 0.36, 0.68), (room + deep - 0.24, 0.8), (e + 0.7, 0.19), (e + 0.7, 0.32))]), OPEN)
            self.w.place("drain", f"{self.name} sink", f.p(0, room + 0.15, y + 0.68), -f.f, (0.68, 0.5))

    def chute(self, f, y, room, far):
        self.works.cut(self.arch(f, 0.74, 1.9, room - 0.5, far - 0.62, y), HOLLOW, self.works.room)
        self.works.add(f.box(-0.42, 0.42, far - 1.2, far - 0.5, y - 0.02, y + 0.44), DRESSED, self.works.room)
        self.works.cut(f.hull([(s, d, v) for s in (-0.17, 0.17) for d, v in ((far - 1.05, y + 0.5), (far - 0.72, y + 0.5), (far - 0.72, y - 1.5), (far - 0.45, y - 1.3))]), OPEN)
        if self.id == 2:
            self.works.cut(f.hull([(s * w, d, v) for s in (-1, 1) for w, d, v in ((0.17, far - 0.74, y - 1.5), (0.17, far - 0.46, y - 1.2), (0.2, far - 0.1, y - 2.35), (0.2, far - 0.1, y - 1.75))]), OPEN)
            self.works.cut(f.arch(0.5, 0.86, far - 0.42, far + 0.6, y - 2.62, rise=0.25), OPEN)
            e = self.reach(self.q["latrine"][1], float(np.interp(self.q["latrine"][1] % 360, *self.turnoff(y - 2.6))))
            self.works.add(f.hull([(s, d, y + v) for s in (-0.42, 0.42) for d, v in ((e - 0.42, -2.6), (e + 0.16, -2.66), (e - 0.42, -2.86), (e + 0.02, -2.88), (e + 0.16, -2.76))]), DRESSED)
            self.works.cut(f.box(-0.055, 0.055, far - 0.8, far + 0.4, y + 1.24, y + 1.7), OPEN)
            self.w.place("drain", f"{self.name} latrine", f.p(0, far - 0.88, y + 0.44), f.f, (0.34, 0.33))
            return
        self.works.cut(f.hull([(s * w, d, v) for s in (-1, 1) for w, d, v in ((0.17, far - 0.74, y - 1.5), (0.17, far - 0.46, y - 1.2), (0.23, far + 0.6, y - 3.1), (0.23, far + 0.6, y - 2.2))]), OPEN)
        e = self.reach(self.q["latrine"][1], float(np.interp(self.q["latrine"][1] % 360, *self.turnoff(y - 2.1))))
        self.works.add(f.hull([(s, d, y + v) for s in (-0.46, 0.5) for d, v in ((e - 0.5, -1.62), (e + 0.1, -1.66), (e - 0.5, -1.86), (e + 0.1, -1.84))]), DRESSED)
        self.works.cut(f.box(-0.06, 0.06, far - 0.8, far + 0.4, y + 1.3, y + 1.65), OPEN)
        self.w.place("drain", f"{self.name} latrine", f.p(0, far - 0.88, y + 0.44), f.f, (0.34, 0.33))

    def rag(self, a0, a1, tall, deep, seed, kind="rubble"):
        n = max(2, int(abs(a1 - a0) / 7.5))
        cuts = np.linspace(a0, a1, n + 1)
        high = [tall((a - a0) / (a1 - a0)) + 0.13 * hum(a * 0.21, seed) + 0.07 * hum(a * 0.9, seed + 1) for a in cuts]
        top = self.top
        for i in range(n):
            pair, hs = (cuts[i] - 0.05, cuts[i + 1] + 0.05), (high[i], high[i + 1])
            pts = self.sector(pair, top - 0.4, 0.0) + self.sector(pair, top - 0.4, -deep)
            for a, h in zip(pair, hs):
                pts += self.sector([a], top + h - 0.07, -0.01) + self.sector([a], top + h, -deep * 0.45) + self.sector([a], top + h - 0.12, -deep + 0.02)
            self.works.add(hull(pts), dict(side="wall_face", top=kind, bottom="wall_face"))

    def ruin(self, a0, a1, tall, deep, seed, out=0.004, kind="wall_face"):
        r = self.w.rng(f"tower ruin {self.id} {seed}")
        n = max(3, int(round(abs(a1 - a0) * self.r / 57.3 / 0.36)))
        grid = np.linspace(a0, a1, n + 1)
        turn = 57.3 / self.r
        high = [tall((c - a0) / (a1 - a0)) + r.uniform(-0.1, 0.1) for c in (grid[:-1] + grid[1:]) / 2]
        y, top = self.top - 0.4, self.top
        slip = [r.uniform(-0.12, 0.12) * turn for _ in grid]
        inner = deep(0.0)
        while y < top + max(high):
            step = r.uniform(0.24, 0.4) if y > top - 0.1 else 0.42
            stand = [h + top > y + 0.45 * step for h in high]
            slip = [r.uniform(-0.15, 0.15) * turn if r.random() < 0.4 else v for v in slip]
            want = deep(min(1.0, max(0.0, (y - top) / max(high))))
            if inner - want > 0.13:
                inner = want + r.uniform(-0.03, 0.03)
            i = 0
            while i < n:
                if not stand[i]:
                    i += 1
                    continue
                j = i
                while j < n and stand[j]:
                    j += 1
                a = grid[i] + (slip[i] if i else 0.0)
                b = grid[j] + (slip[j] if j < n else 0.0)
                for piece in self.course(y - 0.006, y + step, a, b, -out, -inner, "wall_face"):
                    self.works.add(piece, dict(side=kind, top="rubble", bottom="rubble"))
                i = j
            y += step

    def robbed(self):
        top, r = self.top, self.w.rng(f"tower robbed {self.id}")
        left, right = -90.0, 90.0
        for j in self.joins:
            leg = j["leg"]
            shift = float(((leg.a if j["end"] == 0 else leg.b) - self.at) @ leg.out)
            half = math.degrees(math.asin(min(0.97, max(-0.97, (leg.thick / 2 + 0.16 - 0.3 + shift) / self.r))))
            if j["phi"] < 0:
                left = j["phi"] + half
            else:
                right = j["phi"] - half
            low = round(top - leg.walk, 3)
            if low > 0.05:
                n = max(1, int(math.ceil(low / 0.2)))
                p = (leg.a if j["end"] == 0 else leg.b) + leg.out * -0.35
                f = Frame(p, j["dir"])
                uv = np.array([(p - self.at) @ self.s, (p - self.at) @ self.o])
                far = self.edge(uv, j["phi"], 0.0)
                for i in range(n):
                    self.works.cut(f.box(-1.15, 1.15, far - 0.55 - 0.3 * i, far + 1.6, leg.walk + low * i / n - (0.12 if i == 0 else 0.05), top + 0.6), STAIRS)
                self.w.place("stair", f"{self.name} steps to wall {leg.wall}/{leg.index}", f.p(0, far, leg.walk), f.f, (2.3, low))
        side = self.angle(np.array(self.q["stub"], float))
        east = side < 0
        a, b = (right, left) if east else (left, right)
        shape = [(0.0, 1.5), (0.04, 1.8), (0.12, 1.86), (0.19, 1.8), (0.225, 1.74), (0.24, 1.6), (0.31, 1.45), (0.36, 1.4), (0.4, 0.95), (0.5, 0.85), (0.56, 0.5), (0.66, 0.42), (0.74, 0.62), (0.83, 0.3), (0.92, 0.34), (1.0, 0.9)]
        tall = lambda t: float(np.interp(t, [q[0] for q in shape], [q[1] for q in shape]))
        gap = lambda t: 0.75 * hum(t * 7.3, 71) + 0.28 * hum(t * 17.0, 72)
        self.ruin(a, b, lambda t: max(0.3, tall(t) + min(0.0, gap(t))), lambda t: 0.34, 71)
        self.ruin(a, b, lambda t: max(0.18, tall(t) - max(0.0, gap(t)) - 0.1), lambda t: 1.0 - 0.4 * t, 72, 0.27, "rubble")
        way, turn = (1 if b > a else -1), 57.3 / self.r
        for at_, deep_, wide_ in ((0.47, 4.0, 0.8), (0.72, 1.3, 1.0), (0.94, 0.8, 0.5)):
            mid, y = a + (b - a) * at_, top - deep_
            while y < top + 0.7:
                t = max(0.0, (y - top + deep_) / deep_)
                tall_ = r.uniform(0.24, 0.4)
                left, right = [(0.1 + wide_ * 0.5 * min(1.2, t) ** 0.8 + r.uniform(-0.09, 0.12)) * turn for _ in range(2)]
                for piece in self.course(y - 0.004, y + tall_ + 0.004, mid - left, mid + right, 0.9, -0.12 - 0.26 * min(1.0, t) + r.uniform(-0.04, 0.04), "rubble"):
                    self.works.cut(piece, dict(side="rubble", top="rubble", bottom="rubble"))
                y += tall_
        f = Frame(self.flat((0, 0), top), self.o)
        for s0, s1, h0, h1 in ((-self.r + 0.04, -self.r + 1.3, 0.75, 0.3), (self.r - 1.45, self.r - 0.04, 0.2, 0.5)):
            wide = r.uniform(0.5, 0.7)
            self.works.add(f.hull([(s, d, v) for s in (s0, s1) for d in (-self.back + 0.02, -self.back + wide) for v in (top - 0.4,)] + [(s, d, top + h + r.uniform(-0.05, 0.05)) for s, h in ((s0, h0), (s1, h1)) for d in (-self.back + 0.04, -self.back + wide - 0.03)]), dict(side="wall_face", top="rubble", bottom="wall_face"))
        c0, c1 = -self.r + 1.32, self.r - 1.47
        n = 4
        line = [(c0 + (c1 - c0) * i / (n - 1) + r.uniform(-0.08, 0.08) * (0 < i < n - 1), 1.0 + r.uniform(-0.07, 0.07)) for i in range(n)]
        for c, h in line:
            self.works.add(f.box(c - 0.055, c + 0.055, -self.back + 0.1, -self.back + 0.21, top - 0.3, top + h + 0.07), "timber", f"tower/{self.id}/screen")
        for (c, h), (e, k) in zip(line, line[1:]):
            for low in (0.0, 0.48):
                self.works.add(f.hull([(u, d, top + t - low + v) for u, t in ((c, h), (e, k)) for d in (-self.back + 0.12, -self.back + 0.19) for v in (-0.09, 0.0)]), "timber", f"tower/{self.id}/screen")
        self.w.place("walk", f"{self.name} platform", (self.at[0], top, self.at[1]), self.s, (2 * self.r - 1.2, 2.2))

    def crown(self):
        style, top = self.q["crown"], self.top
        if style == "robbed":
            return self.robbed()
        inner = Shape("stall" if self.shape.front else self.shape.kind, self.r - self.wall, self.back - (0.0 if self.shape.kind != "dee" else 0.45), self.shape.n if self.shape.kind != "dee" else self.shape.n - 5, self.shape.eight)
        lip = self.lip
        well = skin([self.ring(lip, top - 0.0, inner), self.ring(lip, top + 1.0, inner), self.ring(lip, top + 3.2, inner)])
        if "turret" in self.q and self.q["turret"]["cap"] == "house":
            uv, bore = self.turret_place()
            c = self.flat(uv, top)
            well = well - round_((c[0], c[1]), bore + 0.58, top - 1, top + 5, sides=14)
        if "corner" in self.q:
            f = Frame(self.flat(np.array(self.q["corner"]["at"]), top), self.o)
            well = well - f.box(-1.54, 1.54, -1.54, 1.54, top - 1, top + 5)
        if self.q["hearth"] and style != "roof":
            k, phi, _, _, deep, _, flue, stack = self.q["hearth"]
            f = Frame(self.flat((0, 0), top), self.dir(phi))
            d = self.flue(phi, flue, stack) - stack[2] - flue[1] / 2
            half = min(stack[2] + flue[0] / 2, 0.42)
            well = well - f.box(-half, half, d, d + 1.5, top - 1, top + 5)
        if style != "mach":
            self.works.cut(well, dict(side="wall_face", top="paving", bottom="paving"))
            if "over" in self.q:
                self.w.__dict__.setdefault("wells", {})[self.id] = well.translate((0, 0.05, 0))
            if style in ("plain", "corbel") and "spire" not in self.q:
                high = 0.055 * self.r
                rim = self.ring(lip - 0.34, top - 0.04, inner)
                c = self.flat((self.rng.uniform(-0.5, 0.5), self.rng.uniform(-0.5, 0.5)), top)
                deck = hull([tuple(v) for v in rim] + [(v[0], top + 0.004, v[2]) for v in rim] + [(c[0] + 0.45 * math.cos(q), top + high, c[1] + 0.45 * math.sin(q)) for q in np.arange(6) * TAU / 6])
                self.works.add(deck - many(self.shafts) if self.shafts else deck, "paving")
        p = self.shape.ring(lip)
        q = np.r_[p, p[:1]]
        runs = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]
        total = runs[-1]
        at = lambda s: np.array([np.interp(s % total, runs, q[:, 0]), np.interp(s % total, runs, q[:, 1])])
        s = self.rng.uniform(0, 1)
        end = s + total - 1.0
        slots = []
        turned = lambda v: math.degrees(math.atan2(*at(v)))
        within = lambda c, zone: apart(c, (zone[0] + zone[1]) / 2) < (zone[1] - zone[0]) / 2
        fresh = lambda v: hasattr(self, "patch") and within(turned(v), self.patch)
        while s < end:
            gap = self.rng.uniform(*((0.64, 0.68) if fresh(s) else self.q.get("gaps", (0.58, 0.82))))
            if s + gap > end + 0.6:
                break
            slots.append((s, gap))
            s += gap + self.rng.uniform(*((0.98, 1.06) if fresh(s + gap) else self.q.get("teeth", (1.15, 1.8))))
        if self.shape.sharp:
            ends_ = [float(np.mean(runs[k:k + 2])) if k else 0.0 for k in range(len(p)) if k == 0 or np.hypot(*(p[k] - p[k - 1])) < 0.2]
            ends_ = sorted({round(v, 3) for v in ends_ if v == 0 or v > 0.3}) + [total]
            slots = []
            for a, b in zip(ends_, ends_[1:]):
                n = max(0, int(round((b - a - 1.0) / 2.35)))
                if b - a < 3.6 or not n:
                    continue
                first, last = self.rng.uniform(0.74, 0.98, 2)
                gaps = self.rng.uniform(0.62, 0.78, n)
                teeth = self.rng.uniform(0.86, 1.14, n - 1)
                teeth = teeth / max(teeth.sum(), 1e-6) * (b - a - first - last - gaps.sum())
                v = a + first
                for i in range(n):
                    slots.append((v, float(gaps[i])))
                    v += gaps[i] + (teeth[i] if i < n - 1 else 0)
            end = total
        bends = [float(v) for v, a, b, c in zip(runs, np.roll(p, 1, 0), p, np.roll(p, -1, 0)) if abs(float((b - a)[0] * (c - b)[1] - (b - a)[1] * (c - b)[0])) > 0.35 * np.hypot(*(b - a)) * np.hypot(*(c - b))]
        gone = lambda v: any(within(turned(v), (z[0] - 4, z[1] + 4)) for z in self.q.get("lost", []))
        real = set()
        for i, (s, gap) in enumerate(slots):
            mid = at(s + gap / 2)
            d = at(s + gap / 2 + 0.05) - at(s + gap / 2 - 0.05)
            d /= np.hypot(*d)
            n = np.array([-d[1], d[0]])
            if n @ mid < 0:
                n = -n
            if self.blocked(mid, n) or gone(s + gap / 2):
                continue
            fate = self.rng.random()
            if fate < 0.05 and style != "roof" and not fresh(s):
                continue
            walled = 0.05 <= fate < 0.13 and style != "roof" and not fresh(s)
            real.add(i)
            c = self.flat(mid, top)
            f = Frame(c, self.s * n[0] + self.o * n[1])
            sill = top + BREAST + (self.rng.uniform(-0.04, 0.03) if style != "roof" else self.rng.uniform(-0.2, 0.13))
            self.works.cut(f.hull([(g, e, sill + v) for g in (-gap / 2, gap / 2) for e, v in ((-0.95, 0.05), (0.5, -0.09), (-0.95, 2.2), (0.5, 2.2))]), DRESSED)
            if walled:
                high = top + MERLON - 0.16 - self.rng.uniform(0.0, 0.7)
                self.works.add(f.hull([(g, e, v) for g in (-gap / 2 - 0.05, gap / 2 + 0.05) for e in (-0.42, -0.1) for v in (sill - 0.15, high + 0.06 * g)]), dict(side="rubble", top="rubble", bottom="rubble"))
                continue
            if style == "roof" and self.rng.random() < 0.4:
                n_ = max(2, int(round(gap / 0.24)))
                high = self.rng.uniform(0.35, 0.8)
                for j in range(n_):
                    self.works.add(f.box(-gap / 2 - 0.02 + gap * j / n_, -gap / 2 - 0.012 + gap * (j + 1) / n_ + (0.03 if j == n_ - 1 else 0), -0.34, -0.27, sill - 0.06, sill + high + self.rng.uniform(-0.04, 0.04)), "timber")
            if style != "roof":
                chip = self.rng.uniform(0, 1, 2)
                for g, v in ((-1, chip[0]), (1, chip[1])):
                    if v < 0.3:
                        d, h = self.rng.uniform(0.15, 0.5), self.rng.uniform(0.15, 0.6)
                        self.works.cut(f.hull([(g * (gap / 2 - 0.02), e, top + MERLON + v_) for e in (-0.95, 0.5) for v_ in (-h, 0.4)] + [(g * (gap / 2 + d), e, top + MERLON + v_) for e in (-0.95, 0.5) for v_ in (0.0, 0.4)]), "wall_top")
            for g in (-1, 1):
                if self.q.get("shutters", self.id in (1, 4, 13)):
                    self.works.cut(f.box(g * gap / 2 - 0.05, g * gap / 2 + 0.05, -0.2, -0.12, sill + 0.62, sill + 0.7), OPEN)
        for i, ((s0, gap), (s1, _)) in enumerate(zip(slots, slots[1:] + [(slots[0][0] + total, 0)])):
            a, b = s0 + gap, s1
            r = self.rng
            if fresh((a + b) / 2):
                self.crest(at, a, b, bends, total)
                continue
            if style != "roof" and 0.5 < b - a < 4.5:
                self.level(at, a, b, r.uniform(0.02, 0.1) if r.random() < 0.72 else r.uniform(0.12, 0.3), (i in real, (i + 1) % len(slots) in real))
            if b - a < 1.05 or b - a > 3.2:
                continue
            marks = [(a + b) / 2 + r.uniform(-0.12, 0.12)] if b - a < 1.85 or r.random() < 0.5 else [a + (b - a) * 0.3, a + (b - a) * 0.72]
            for j, c in enumerate(marks):
                if self.shape.sharp and min(abs((c - v + total / 2) % total - total / 2) for v in ends_) < 0.75:
                    continue
                m = at(c)
                phi = math.degrees(math.atan2(m[0], m[1]))
                if not any(lo <= phi <= hi and r.random() < share for lo, hi, share in self.q.get("eyes", [])):
                    continue
                e = at(c + 0.05) - at(c - 0.05)
                e /= np.hypot(*e)
                n = np.array([-e[1], e[0]])
                n = -n if n @ m < 0 else n
                if self.blocked(m, n) or gone(c) or any(apart(phi, v) < e for v, e in MUTE.get(self.id, [])):
                    continue
                f = Frame(self.flat(m, top), self.s * n[0] + self.o * n[1])
                half, low = 0.039 + 0.6 * (r.uniform(0.032, 0.05) - 0.032), top + r.uniform(0.42, 0.78)
                high = min(low + r.uniform(0.55, 1.0), top + 1.52)
                b_ = min(r.uniform(0.3, 0.42), (b - a) / 2 - 0.16)
                self.works.cut(f.hull([(g, -self.wall - 0.12, v) for g in (-b_, b_) for v in (low - 0.02, high + 0.08)] + [(g, -0.11, v) for g in (-half, half) for v in (low, high)]), OPEN)
                self.works.cut(f.hull([(g, e_, v) for g in (-half, half) for e_, v in ((-0.12, low), (-0.12, high), (0.3, low - 0.14), (0.3, high))]), OPEN)
                self.w.place("slit", f"{self.name} merlon slit {i}{'ab'[j]}", f.p(0, 0, low), f.f, (2 * half, high - low))
        self.lost(at, turned, total, bends)
        for i, phi in enumerate(self.drains()):
            f = Frame(self.flat((0, 0), top), self.dir(phi))
            far = self.reach(phi, lip)
            spout(self.works.add, self.works.cut, lambda s, d, v: f.p(s, far + d, top + v), self.wall, self.rng, SPOUTS.get(self.id, "box"))
            self.w.place("spout", f"{self.name} spout {i}", f.p(0, far - self.wall, top), f.f, (0.14, 0.14))
        if "hoard" in self.q:
            self.hoarding()
        if style == "roof":
            self.cover()
        if "spire" in self.q:
            self.spire()

    def along(self, at, a, b, d0, d1, y0, y1):
        p0, p1 = at(a), at(b)
        d = (p1 - p0) / max(np.hypot(*(p1 - p0)), 1e-6)
        n = np.array([-d[1], d[0]])
        n = -n if n @ (p0 + p1) < 0 else n
        out = []
        for q, h in ((p0, y0), (p1, y0), (p0, y1), (p1, y1)):
            for e in (d0, d1):
                v = self.flat(q + n * e, self.top)
                out.append((v[0], h, v[1]))
        return hull(out)

    def crest(self, at, a, b, bends, total):
        cuts = [a] + sorted(v + m for v in bends for m in (0, total) if a + 0.05 < v + m < b - 0.05) + [b]
        high = self.top + MERLON + self.rng.uniform(0.36, 0.42)
        for c0, c1 in zip(cuts, cuts[1:]):
            self.works.add(self.along(at, c0 - (0.0 if c0 == a else 0.02), c1, -0.5, -0.09, self.top + 1.25, high), DRESSED)

    def lost(self, at, turned, total, bends):
        r = self.w.rng(f"tower lost {self.id}")
        for lo, hi, low, high, rail in self.q.get("lost", []):
            s = np.arange(0, total, 0.05)
            ok = np.array([apart(turned(v), (lo + hi) / 2) < (hi - lo) / 2 for v in s])
            first = next(i for i in range(len(s)) if ok[i] and not ok[i - 1])
            a, b = s[first], s[first] + 0.05 * ok.sum()
            cuts, v = [a], a
            while v < b - 0.6:
                v += r.uniform(0.34, 0.72)
                cuts.append(v)
            cuts[-1] = b
            cuts = sorted(cuts + [v + m for v in bends for m in (0, total) if a + 0.1 < v + m < b - 0.1])
            h, steps = high, []
            for i, (c0, c1) in enumerate(zip(cuts, cuts[1:])):
                t = (i + 0.5) / (len(cuts) - 1)
                want = low + (high - low) * abs(2 * t - 1) ** 1.6
                h = round((want + r.uniform(-0.2, 0.2)) / 0.21) * 0.21 + r.uniform(-0.02, 0.02)
                self.works.cut(self.along(at, c0 - 0.01, c1 + 0.01, -0.95, 0.6, self.top + max(0.16, h), self.top + MERLON + 0.7), "rubble")
            if not rail:
                continue
            posts = np.linspace(a - 0.12, b + 0.12, max(2, int(round((b - a) / 1.15)) + 1))
            inner = -self.wall - 0.02
            tops = [r.uniform(1.12, 1.24) + (0.62 if rail == "boards" else 0.0) for _ in posts]
            piece = f"tower/{self.id}/screen"
            for c, t in zip(posts, tops):
                self.works.add(self.along(at, c - 0.055, c + 0.055, inner - 0.11, inner, self.top - 0.1, self.top + t), "timber", piece)
            for c0, c1 in zip(posts, posts[1:]):
                for v in (0.5, 1.02) if rail == "rail" else (0.35, 1.45):
                    self.works.add(self.along(at, c0, c1, inner - 0.085, inner - 0.02, self.top + v + r.uniform(-0.03, 0.03), self.top + v + 0.1), "timber", piece)
                if rail == "boards":
                    n = max(2, int(round((c1 - c0) / 0.24)))
                    for i in range(n):
                        if r.random() < 0.93:
                            self.works.add(self.along(at, c0 + (c1 - c0) * i / n, c0 + (c1 - c0) * (i + 1) / n - 0.012, inner - 0.03, inner + 0.03, self.top + r.uniform(0.06, 0.12), self.top + r.uniform(1.6, 1.74)), "timber", piece)

    def level(self, at, a, b, drop, ends=(True, True)):
        r, n = self.rng, max(1, int(round((b - a) / 0.8)))
        cuts = [a - 0.06] + [a + (b - a) * (i + r.uniform(-0.2, 0.2)) / n for i in range(1, n)] + [b + 0.06]
        tops = [self.top + MERLON - drop + r.uniform(-0.035, 0.035) for _ in cuts]
        for c0, c1, h0, h1 in zip(cuts, cuts[1:], tops, tops[1:]):
            p0, p1 = at(c0), at(c1)
            d = (p1 - p0) / max(np.hypot(*(p1 - p0)), 1e-6)
            n_ = np.array([-d[1], d[0]])
            n_ = -n_ if n_ @ (p0 + p1) < 0 else n_
            pts = []
            for p, h in ((p0 - d * 0.01, h0), (p1 + d * 0.01, h1)):
                for e, v in ((0.5, h - 0.05), (-0.95, h + 0.01), (0.5, self.top + MERLON + 0.5), (-0.95, self.top + MERLON + 0.5)):
                    q = self.flat(p + n_ * e, self.top)
                    pts.append((q[0], v, q[1]))
            self.works.cut(hull(pts), "wall_top")
        for c, g, h, open_ in ((a, 1, tops[0], ends[0]), (b, -1, tops[-1], ends[1])):
            if not open_:
                continue
            d = at(c + 0.05) - at(c - 0.05)
            d = d / max(np.hypot(*d), 1e-6) * g
            n_ = np.array([-d[1], d[0]])
            n_ = -n_ if n_ @ at(c) < 0 else n_
            for e, out, y0 in [(0.0, 1, h - 0.05)] + [(-self.wall, -1, h)] * bool(r.random() < 0.7) + [(0.0, 1, self.top + BREAST + r.uniform(0.25, 0.7))] * bool(r.random() < 0.4):
                x, z, v = r.uniform(0.05, 0.14), r.uniform(0.05, 0.14), r.uniform(0.08, 0.3)
                p0, edge = at(c) + n_ * e, y0 > self.top + BREAST + 0.8
                up = r.uniform(0.02, 0.07)
                x, z, v = (x, z, v) if edge else (x * 0.6, z * 0.6, r.uniform(0.06, 0.2))
                spots = [(-0.3, 0.3, 0.3 if edge else 0.0), (x, 0.0, 0.03 if edge else 0.0), (0.0, -z, 0.03 if edge else 0.0), (0.0, 0.0, -v)] + ([] if edge else [(0.0, 0.0, up), (x * 0.8, 0.0, up * 0.8)])
                pts = [self.flat(p0 + d * s + n_ * out * t, self.top) for s, t, _ in spots]
                self.works.cut(hull([(q[0], y0 + w_, q[1]) for q, (_, _, w_) in zip(pts, spots)]), "wall_top")
        c = a + r.uniform(0.15, 0.6)
        while c < b - 0.15:
            half, deep, low = r.uniform(0.06, 0.24), r.uniform(0.03, 0.09), r.uniform(0.03, 0.09)
            y0 = float(np.interp(c, cuts, tops)) - 0.05
            p0, d = at(c), at(c + 0.05) - at(c - 0.05)
            d = d / max(np.hypot(*d), 1e-6)
            n_ = np.array([-d[1], d[0]])
            n_ = -n_ if n_ @ p0 < 0 else n_
            pts = [(0.0, -deep, 0.0), (0.0, 0.0, -low)] + [(s * half, t, w_) for s in (-1, 1) for t, w_ in ((0.0, 0.0), (0.2, -0.05), (-0.02, 0.2), (0.2, 0.2))] + [(0.0, -deep - 0.02, 0.2)]
            self.works.cut(hull([(lambda q: (q[0], y0 + w_, q[1]))(self.flat(p0 + d * s + n_ * t, self.top)) for s, t, w_ in pts]), "wall_top")
            c += r.uniform(0.35, 1.3)

    def drains(self):
        if "hoard" in self.q:
            a, b = self.q["hoard"]
            n = max(2, int(round(math.radians(b - a) * (self.r + self.lip) / 1.65)))
            return [a + (b - a) * (i + 0.5) / n for i in (1, n - 2)]
        out = [-38 + self.rng.uniform(-9, 9), 41 + self.rng.uniform(-9, 9)]
        out = out if self.r < 4 else out + [self.rng.uniform(-6, 6)]
        if self.q["crown"] == "roof":
            return out[:1]
        if self.q["hearth"]:
            h = self.q["hearth"][1]
            out = [v if apart(v, h) * self.r / 57.3 > 1.3 else h + (1 if (v - h) % 360 < 180 else -1) * 1.5 * 57.3 / self.r for v in out]
        return out

    def blocked(self, uv, n):
        for j in self.joins if "over" in self.q else ():
            d = np.array([math.sin(deg(j["phi"])), math.cos(deg(j["phi"]))])
            q = (j["leg"].a if j["end"] == 0 else j["leg"].b) + j["leg"].out * self.q.get("mid", -0.28) - self.at
            side = (uv - np.array([q @ self.s, q @ self.o])) @ np.array([-d[1], d[0]])
            if uv @ d > 0 and abs(side) < 1.6:
                return True
        if "turret" in self.q and self.q["turret"]["cap"] == "house":
            c, bore = self.turret_place()
            if np.hypot(*(uv - c)) < bore + 1.15:
                return True
        if "corner" in self.q and np.max(np.abs(uv - np.array(self.q["corner"]["at"]))) < 2.15:
            return True
        if self.q["hearth"] and self.q["crown"] != "roof":
            phi = math.degrees(math.atan2(uv[0], uv[1]))
            if abs((phi - self.q["hearth"][1] + 180) % 360 - 180) < 16:
                return True
        return False

    def peak(self, a, t):
        q = np.zeros(2)
        if "ridge" in self.q and self.q["crown"] == "roof":
            front, back = self.q["ridge"]
            q = self.o * min(front, max(back, self.r * math.cos(deg(a)))) * t
        return q + self.bent * t * t

    def slope(self, foot, y, tall, bays, over, kick, eight):
        q = self.w.rng(f"tower slates {self.id}")
        dips = q.uniform(0.012, 0.045, bays)
        dips[int(q.integers(0, bays))] = 0.085
        self.settled(2 * bays, 0.6 if eight else max(0.75, min(1.0, foot / 4.4)))
        wave = lambda v, a: np.interp(a % 360, np.arange(len(v) + 1) * 360 / len(v), np.r_[v, v[0]])
        low, base = y - over * tall / foot * kick, foot + over * 0.2

        def lay(a, r, h, sag=1.0, drop=0.0):
            a = np.asarray(a, float)
            t = max(0.0, 1 - r / foot)
            u = a % 360 / 360 * bays
            hang = dips[u.astype(int) % bays] * 4 * (u % 1) * (1 - u % 1) * sag * (1.0 if eight else 0.4)
            m = self.flat((0, 0), h)
            e = np.array([self.peak(v + self.turned, t) for v in a])
            d = np.array([self.dir(v + self.turned) for v in a])
            out = (r / np.cos((u % 1 - 0.5) * TAU / bays) if eight else r * 1.01) - hang - wave(self.belly, a) * 4 * t * (1 - t)
            return np.c_[m[0] + e[:, 0] + d[:, 0] * out, h - drop - wave(self.dipped, a) * max(0.0, 1 - 2.2 * t) - hang * 1.2, m[1] + e[:, 1] + d[:, 1] * out]

        ground = lambda a, t, drop=0.0: lay(a, max(0.075, base * (1 - t)), y + 0.16 + (tall - 0.16) * t, 1.2 * (1 - t) + 0.1, drop)
        return q, lay, ground, low, base

    def cone(self, foot, y, tall, bays, over, kick=0.5, eight=False):
        q, lay, ground, low, base = self.slope(foot, y, tall, bays, over, kick, eight)
        long = 2 * (self.q["ridge"][0] - self.q["ridge"][1]) if "ridge" in self.q else 0.0
        around = lambda t: TAU * base * (1 - t) + long * t
        few = bays // 2
        def count(t):
            for n, edge in ((3 * bays, 0.52 if eight else 0.3), (2 * bays, 0.5 if eight else 0.2), (bays, 0.16)):
                if around(t) / n > edge:
                    return n
            return bays if long else few
        even = lambda n: np.arange(n) * 360 / n
        rows = int(round(math.hypot(base, tall) / 0.64))
        marks = [(i + (q.uniform(-0.22, 0.22) if 0 < i < rows else 0)) / rows for i in range(rows + 1)]
        many_ = max(count(0.0), int(round(TAU * (foot + over) / 0.37)))
        s = self.w.rng(f"tower eaves {self.id}")
        wide = s.uniform(0.72, 1.32, many_)
        ends_ = np.r_[0, np.cumsum(wide)] * 360 / wide.sum()
        brim = lambda t: ends_[:-1] if t == 0 and not eight else even(count(min(t, 0.999)))
        turns, rings = [], []
        for t in marks[::-1]:
            a = brim(t)
            v = ground(a, t)
            if 0.0 < t < 0.8:
                proud = v.copy()
                proud[:, 1] += q.uniform(0.045, 0.075, len(a))
                proud[:, 1] += q.uniform(-0.01, 0.01)
                turns.append(a)
                rings.append(proud)
            if 0 < t < 1:
                v[:, 1] += q.uniform(-0.02, 0.022, len(a)) * np.where(np.arange(len(a)) % max(1, len(a) // bays), 1.0, 0.4)
            turns.append(a)
            rings.append(v)
        n = count(0.0)
        a = even(n)
        rag = q.uniform(-0.05, 0.05, n)
        rag[int(q.integers(0, n))] -= 0.08
        ragged = lambda b: float(np.interp(b % 360, np.arange(n + 1) * 360 / n, np.r_[rag, rag[0]]))
        if eight:
            teeth, slate = a, np.c_[rag, np.zeros(n), np.zeros(n)]
        else:
            gap = math.degrees(0.014 / (foot + over))
            teeth = np.array([v for i in range(many_) for v in (ends_[i] + gap, ends_[i + 1] - gap)])
            lift, tilt, long_ = s.uniform(0.0, 0.038, many_), s.uniform(-0.009, 0.009, many_), s.uniform(-0.04, 0.045, many_)
            long_[s.integers(0, many_, max(1, many_ // 16))] -= 0.085
            slate = np.array([(ragged(ends_[i]) * 0.6 + long_[i], lift[i] + g * tilt[i], lift[i] * 0.55) for i in range(many_) for g in (-1, 1)])
        for r_, h, k in ((foot + over, low + 0.13, 1), (foot + over - 0.03, low + 0.01, 2)):
            v = np.array([lay([b], r_ + g[0], h + g[k] - 0.02 * hum(b * 0.11, self.id + 40), 1.3)[0] for b, g in zip(teeth, slate)])
            turns.append(teeth)
            rings.append(v)
        for t in marks:
            a = brim(t)
            turns.append(a)
            rings.append(ground(a, t, 0.166))
        cover = mantle(rings, turns)
        full, last = 0.52, 0.93
        lines = max(6, int(round(math.hypot(base, tall) * last / 0.6)))
        steps = [last * k / lines for k in range(lines + 1)]
        fans = [even(count(t)) for t in steps]
        boards = mantle([ground(b, t, 0.1) for t, b in list(zip(steps, fans))[::-1]] + [ground(b, t, 0.25) for t, b in zip(steps, fans)], fans[::-1] + fans)
        wood = [boards]
        for i in range(bays):
            b = 360 * i / bays
            d = self.dir(b + self.turned)
            wide, deep, out = q.uniform(0.075, 0.1), q.uniform(0.41, 0.47), q.uniform(0.03, 0.1)
            side = np.array([-d[1], 0.0, d[0]]) * wide
            line = [(lay([b], foot + over - out + ragged(b), low + 0.02)[0], -0.035, 0.15)] + [(ground([b], t)[0], 0.19, deep) for t in steps if i % 2 == 0 or t <= full + 1e-6]
            for (u, u0, u1), (v, v0, v1) in zip(line, line[1:]):
                wood.append(hull([tuple(e + g * side - np.array([0.0, h, 0.0])) for e, hs in ((u, (u0, u1)), (v, (v0, v1))) for g in (-1, 1) for h in hs]))
            for g in (1 / 4, 1 / 2, 3 / 4) if around(0) / bays > 1.6 else (1 / 3, 2 / 3) if around(0) / bays > 1.1 else (1 / 2,):
                e = b + 360 / bays * (g + q.uniform(-0.03, 0.03))
                d = self.dir(e + self.turned)
                side, out = np.array([-d[1], 0.0, d[0]]) * q.uniform(0.055, 0.08), q.uniform(0.04, 0.14)
                u, v = lay([e], foot + over - out + ragged(e), low + 0.02)[0], ground([e], steps[1])[0]
                wood.append(hull([tuple(k + s_ * side - np.array([0.0, h, 0.0])) for k, hs in ((u, (-0.035, q.uniform(0.09, 0.13))), (v, (0.2, 0.3))) for s_ in (-1, 1) for h in hs]))
        liner = many(wood)
        self.tie = lambda i, k, t: (ground([360 * i / bays], t, 0.42)[0], ground([360 * k / bays], t, 0.42)[0])
        b = np.arange(3 * bays) * 360 / (3 * bays)
        rim = lambda g, v: np.array([[m[0] + self.dir(e + self.turned)[0] * (foot + g), v, m[1] + self.dir(e + self.turned)[1] * (foot + g)] for m in (self.flat((0, 0), y),) for e in b])
        high = lambda g: np.array([lay([e], foot + g, y + 0.16 + (tall - 0.16) * max(0.0, 1 - (foot + g) / base) + min(0.0, (base - foot - g) * (0.16 + y - low - 0.06) / (foot + over - base)), 1.0, 0.13 if g > 0 else 0.18)[0][1] for e in b])
        tops = [np.c_[rim(g, 0)[:, 0], high(g), rim(g, 0)[:, 2]] for g in (0.13, -0.13)]
        plate = sweep([[tops[0][k], tops[1][k], rim(-0.13, y - 0.24)[k], rim(0.13, y - 0.24)[k]] for k in list(range(3 * bays))], [[(0.13, 0.3), (-0.13, 0.3), (-0.13, 0), (0.13, 0)]] * (3 * bays), True)
        return cover, liner + plate

    def settled(self, sides, much):
        r, a = self.w.rng(f"tower roof {self.id}"), TAU * np.arange(sides) / sides
        u, v, p, q = r.uniform(0, TAU, 4)
        self.dipped = much * (0.055 * (1 + np.cos(a + u)) + 0.03 * (1 + np.cos(2 * a + v)) - 0.115)
        self.belly = much * (0.06 + 0.035 * np.cos(a + p) + 0.025 * np.cos(3 * a + q))
        weak = int(r.integers(0, sides // 2)) * 2
        for i, w in ((-2, 0.03), (-1, 0.07), (0, 0.1), (1, 0.08), (2, 0.04)):
            self.belly[(weak + i) % sides] += much * w

    def cover(self):
        top, foot = self.top, self.r + self.lip - 0.25
        y = top + MERLON + 0.54
        tall = self.q["tall"]
        ridged = "ridge" in self.q
        n = 14 if ridged else 12
        self.turned = 180 / n if ridged else self.rng.uniform(0, 25)
        self.bent = np.zeros(2) if ridged else self.rng.uniform(-0.09, 0.09, 2)
        over, kick = (0.55, 0.5) if ridged else (0.36, 0.95)
        c = self.flat((0, 0), y)
        cover, liner = self.cone(foot, y, tall, n, over, kick)
        self.works.add(cover, "roof")
        self.works.add(liner, "timber")
        r = self.w.rng(f"tower roof timber {self.id}")
        count = 15 if ridged else 13
        for i in range(count):
            a = 360 * (i + r.uniform(-0.12, 0.12)) / count
            f = Frame((c[0], c[1]), self.dir(a))
            half, d = r.uniform(0.09, 0.115), foot - 0.02
            self.works.add(f.box(-half, half, d - 0.1, d + 0.1, top + BREAST + 0.35, y + 0.06), "timber")
            for s in (-1, 1) if i % 3 == 0 else ():
                self.works.add(f.hull([(s * g, d + e, v) for e in (-0.05, 0.05) for g, v in ((0.05, y - 0.42), (0.05, y - 0.28), (0.4, y - 0.04), (0.52, y - 0.04))]), "timber")
        ends = [self.o * v for v in self.q["ridge"]] if ridged else [self.bent]
        at = lambda f, s, d, h: f.p(s, d, h)
        for i, k, t in ((2, 11, 0.33), (3, 10, 0.4), (4, 9, 0.33), (3, 10, 0.72)) if ridged else ((0, 6, 0.27), (3, 9, 0.31), (2, 8, 0.6)):
            u, v = self.tie(i, k, t)
            along = (v - u) / np.linalg.norm(v - u)
            self.works.add(stick([u, (u + v) / 2 - np.array([0, r.uniform(0.0, 0.04), 0]), v], (-along[2], 0, along[0]), 0.15, -0.09, 0.08, r), "timber")
        for a in (20 + r.uniform(-8, 8), 110 + r.uniform(-8, 8)):
            f = Frame((c[0], c[1]), self.dir(a))
            self.works.add(stick([at(f, 0, -foot + 0.05, y - 0.14), at(f, 0, 0, y - 0.14 - r.uniform(0.01, 0.05)), at(f, 0, foot - 0.05, y - 0.14)], (f.r[0], 0, f.r[1]), 0.23, 0.0, 0.25, r), "timber")
            for s in (-1, 1):
                self.works.add(f.box(-0.13, 0.13, *sorted((s * (foot - 0.16), s * (foot + 0.08))), top + BREAST + 0.35, y + 0.05), "timber")
        if ridged:
            f = Frame((c[0], c[1]), self.o)
            self.works.add(stick([at(f, 0, self.q["ridge"][1] - 0.05, y + tall - 0.52), at(f, 0, self.q["ridge"][0] + 0.05, y + tall - 0.52)], (f.r[0], 0, f.r[1]), 0.15, 0.0, 0.3, r), "timber")
        for i, e in enumerate(ends):
            q = np.array([c[0] + e[0], c[1] + e[1]])
            lo, hi = (y + tall * 0.34 if ridged else y - 0.1), y + tall - 0.3
            steps = max(2, int(round((hi - lo) / 0.62)))
            self.works.add(skin([[(q[0] + g * math.cos(TAU * k / 4 + 0.6 + i) , lo + (hi - lo) * j / steps, q[1] + g * math.sin(TAU * k / 4 + 0.6 + i)) for k in range(4) for g in (0.14 + r.uniform(-0.006, 0.006),)] for j in range(steps + 1)]), "timber")
            up = (0.42, 0.95)[i] if ridged else 1.15
            self.works.add(skin([[(q[0] + r_ * math.cos(TAU * k / 6), h, q[1] + r_ * math.sin(TAU * k / 6)) for k in range(6)] for r_, h in ((0.12, y + tall - 0.3), (0.15, y + tall - 0.04), (0.055, y + tall + 0.12), (0.04, y + tall + up))]), "lead")
        self.w.place("beam", f"{self.name} roof frame", (c[0], y, c[1]), self.o, (2 * foot, tall))

    def gabled(self):
        long, half = self.q["house"]
        top, r, eave, wall = self.top, self.w.rng(f"tower gable {self.id}"), self.top + 1.72, 0.42
        c = self.flat((0, 0), top)
        f = Frame((c[0], c[1]), self.o)
        ridge, over, apex = eave + self.q["spire"][1], 0.36, half * 0.42
        knee = eave + 0.62
        def face(d, s=0.0):
            sag = 0.09 * (1 - (s / long) ** 2) + 0.012 * hum(s * 1.7 + self.id, 61)
            d = abs(d)
            v = ridge - (ridge - knee) * d / (half - apex) if d < half - apex else knee - (knee - eave) * (d - half + apex) / apex
            return v - sag * (1 - 0.6 * d / half)
        for s in (-1, 1):
            self.works.add(f.box(-long, long, *sorted((s * (half - wall), s * half)), top - 0.2, eave - 0.1), STONE)
            self.works.add(f.hull([(x, s * (half - 0.09 + e), v) for x in (-long + 0.02, long - 0.02) for e in (-0.09, 0.07) for v in (eave - 0.15, eave - 0.03)]), "timber")
        for i, s in enumerate((-1, 1)):
            x0, x1 = sorted((s * (long - wall), s * long))
            self.works.add(f.hull([(x, d, v) for x in (x0, x1) for d, v in ((-half, top - 0.2), (half, top - 0.2), (-half, eave), (half, eave), (-half + apex, knee), (half - apex, knee), (0, ridge))]), STONE)
            x0, x1 = x0 - 0.03, x1 + 0.03
            for g in (-1, 1):
                marks = [half + 0.14, half - apex, (half - apex) * r.uniform(0.45, 0.58), 0.12]
                for n, (d0, d1) in enumerate(zip(marks, marks[1:])):
                    if i == 1 and g == 1 and n == 2:
                        continue
                    self.works.add(f.hull([(x, g * d, face(min(d, half + 0.14), long) + v) for x in (x0, x1) for d in (d0 + 0.01, d1) for v in (-0.1, 0.26 + r.uniform(-0.015, 0.015))]), DRESSED)
            self.works.add(f.box(x0 - 0.02, x1 + 0.02, -0.2, 0.2, ridge - 0.2, ridge + (0.4 if i == 0 else 0.2)), DRESSED)
        self.works.cut(f.box(-long + wall, long - wall, -half + wall, half - wall, top, eave + 0.02), HOLLOW)
        bays = np.linspace(-long + 0.2, long - 0.2, 6)
        rows = [half + over]
        while rows[-1] > 0.45:
            rows.append(rows[-1] - r.uniform(0.3, 0.52))
        rows[-1] = 0.0
        wood = []
        for g in (-1, 1):
            for n, (d0, d1) in enumerate(zip(rows, rows[1:])):
                for j, (s0, s1) in enumerate(zip(bays, bays[1:])):
                    d0_ = d0 + (r.uniform(-0.035, 0.05) if n == 0 else r.uniform(-0.03, 0.03))
                    thick = 0.12 if n == 0 else 0.075 + r.uniform(-0.01, 0.012)
                    self.works.add(f.hull([(s, g * d, face(d, s) + v) for s in (s0 - 0.012, s1 + 0.012) for d, vs in ((d0_, (-0.04, thick)), (d1 - (0.0 if n + 2 == len(rows) else 0.05), (-0.04, 0.035))) for v in vs]), "roof")
            n = 9
            for j in range(n):
                s = -long + wall + 0.12 + (2 * long - 2 * wall - 0.24) * j / (n - 1) + r.uniform(-0.03, 0.03)
                w_, deep = r.uniform(0.05, 0.065), r.uniform(0.12, 0.15)
                foot = half + over - r.uniform(0.05, 0.13)
                for d0, d1 in ((foot, half - apex), (half - apex, 0.0)):
                    wood.append(f.hull([(s + e, g * d, face(d, s) - v) for e in (-w_, w_) for d in (d0, d1) for v in (0.02, deep)]))
        for s in (-long * 0.36, long * 0.38):
            wood.append(f.box(s - 0.08, s + 0.08, -half + apex - 0.05, half - apex + 0.05, knee - 0.2, knee - 0.03))
            wood.append(f.box(s - 0.06, s + 0.06, -0.07, 0.07, knee - 0.05, ridge - 0.22))
        wood.append(f.hull([(s, d, v + ridge - 0.12 - (0.09 if abs(s) < 1 else 0)) for s in (-long + 0.2, 0.0, long - 0.2) for d in (-0.06, 0.06) for v in (-0.16, 0.0)]))
        self.works.add(many(wood) - many([f.box(-long, -long + wall - 0.06, -half - 1, half + 1, top, ridge + 1), f.box(long - wall + 0.06, long, -half - 1, half + 1, top, ridge + 1)]), "timber")
        g = Frame((c[0], c[1]), self.s)
        d_, w_ = long, self.dims(0.9, 1.9)
        self.works.cut(self.arch(g, 0.9, 1.9, d_ - 0.9, d_ + 0.6, top), HOLLOW)
        self.w.door(f"{self.name} cap house", g.p(0, d_, top), g.f, w_)
        self.leaf("cap house", g, w_, None, d_ - 0.12, top, (d_ - 0.9, d_ - 0.12))
        g = Frame((c[0], c[1]), -self.s)
        self.works.cut(g.hull([(s, d_ - e, top + v) for s in (-0.34, 0.34) for e in (wall + 0.3, wall) for v in (1.0, 1.75)] + [(s, d_ + 0.3, top + v) for s in (-0.16, 0.16) for v in (1.08, 1.65)]), OPEN)
        self.w.place("window", f"{self.name} cap house light", g.p(0, d_, top + 1.08), g.f, (0.32, 0.57))
        self.w.place("beam", f"{self.name} roof frame", (c[0], eave, c[1]), self.o, (2 * half, ridge - eave))

    def spire(self):
        foot, tall, kind = self.q["spire"]
        if kind == "gable":
            return self.gabled()
        top = self.top
        c = self.flat((0, 0), top)
        wall, drum = 0.42, self.rng.uniform(2.25, 2.42)
        phi = {4: 12, 12: 6, 13: 112}[self.id]
        f = Frame((c[0], c[1]), self.dir(phi))
        y = top + drum
        if kind == "hip":
            foot *= 0.79
            long = foot * 1.12
            self.works.add(f.hull([(s, d, v) for s in (-long, long) for d in (-foot, foot) for v in (top - 0.2, y)]), STONE)
            self.works.cut(f.box(-long + wall, long - wall, -foot + wall, foot - wall, top, y + 0.2), HOLLOW)
            ridge, over = long - foot * 0.8, 0.34
            q_ = self.w.rng(f"tower hip {self.id}")
            marks = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
            edge = [(np.array(a) * (1 - k / m) + np.array(b) * k / m, k / m) for a, b, m in zip(marks, marks[1:] + marks[:1], (7, 5, 7, 5)) for k in range(m)]
            dip = [(0.0 if k == 0 else 0.055 * math.sin(math.pi * k)) + q_.uniform(-0.012, 0.018) + 0.03 * (c_[0] + 1) - 0.02 * c_[1] for c_, k in edge]
            sag = [math.sin(math.pi * k) * q_.uniform(0.05, 0.11) for _, k in edge]
            def shell(g, drop):
                rings = [[f.p(a[0] * (long + g), a[1] * (foot + g), y - 0.16 - e - drop) for (a, _), e in zip(edge, dip)]]
                for t in (0.0, 0.16, 0.34, 0.53, 0.72, 0.88, 1.0):
                    ring = []
                    for (a, _), e, b in zip(edge, dip, sag):
                        v = y - 0.1 + (tall + 0.1) * t - e * max(0.0, 1 - 1.8 * t) - b * 4 * t * (1 - t) - drop - 0.035 * t ** 6 * (1 - a[0] ** 2)
                        ring.append(f.p(a[0] * ((long + g) * (1 - t) + ridge * t), a[1] * ((foot + g) * (1 - t) + 0.03 * t), v))
                    rings.append(ring)
                return loft(rings)
            self.works.add(shell(over, 0) - shell(over - 0.06, 0.13), "roof")
            self.works.add(f.box(-ridge - 0.02, ridge + 0.02, -0.06, 0.06, y + tall - 0.34, y + tall - 0.06), "timber")
            for s in np.linspace(-long + 0.2, long - 0.2, 5):
                m = max(0.0, abs(s) - ridge) / (long - ridge)
                h = y + (tall - 0.22) * (1 - m)
                for g in (-1, 1):
                    self.works.add(f.hull([(s + e, g * d, v + z) for e in (-0.05, 0.05) for z in (-0.12, 0.0) for d, v in ((foot + 0.05, y - 0.1), (0.05 + foot * m * 0.98, h - 0.1))]), "timber")
            self.works.add(f.hull([(s, d, v) for s in (-0.09, 0.09) for d in (-foot + 0.1, foot - 0.1) for v in (y - 0.22, y - 0.02)]), "timber")
        else:
            n = 8 if kind == "eight" else 22
            bays = 8 if kind == "eight" else 10
            self.turned = 22.5 if kind == "eight" else self.rng.uniform(0, 30)
            self.bent = np.zeros(2) if kind == "eight" else np.array([0.07, -0.05])
            turn = math.atan2(self.dir(22.5)[1], self.dir(22.5)[0]) if kind == "eight" else 0
            self.works.add(round_((c[0], c[1]), foot, top - 0.2, y, foot - 0.03, sides=n, turn=turn), STONE)
            self.works.cut(round_((c[0], c[1]), foot - wall, top, y + 0.2, sides=8 if kind == "eight" else 18, turn=turn), HOLLOW)
            self.works.add(round_((c[0], c[1]), foot + 0.03, y - 0.1, y + 0.1, sides=n, turn=turn) - round_((c[0], c[1]), foot - 0.3, y - 1, y + 1, sides=n, turn=turn), "timber")
            cover, liner = self.cone(foot - 0.12, y, tall, bays, 0.4 if kind == "eight" else 0.3, 0.5 if kind == "eight" else 0.8, kind == "eight")
            if kind == "eight":
                north = round(self.angle(np.array([0, -1.0])) / 45) * 45
                f_ = Frame((c[0], c[1]), self.dir(north))
                torn, d = [], 4.2
                for half in (1.05, 0.88, 0.95, 0.62, 0.5, 0.22):
                    step = 0.75 if d > 4 else self.rng.uniform(0.3, 0.42)
                    slip = self.rng.uniform(-0.12, 0.12)
                    torn.append(f_.hull([(s_ + slip + self.rng.uniform(-0.05, 0.05), v, z) for s_ in (-half, half) for v in (d - step - 0.01, d) for z in (y - 1.4, y + 2.6)]))
                    d -= step
                torn = many(torn)
                for d in (3.05, 2.68, 2.3, 1.95, 1.6):
                    z = y + 0.06 + (tall - 0.16) * (1 - d / (foot - 0.12 + 0.08))
                    half = d * math.tan(deg(22.5))
                    self.works.add(f_.box(-half, half, d - 0.035, d + 0.035, z - 0.09, z - 0.02), "timber")
                cover, liner = cover - torn, liner - torn
            self.works.add(cover, "roof")
            self.works.add(liner, "timber")
            self.works.add(round_((c[0], c[1]), 0.15, y + tall * 0.45, y + tall - 0.3, sides=5), "timber")
            self.works.add(skin([[(c[0] + r * math.cos(TAU * k / 8), h, c[1] + r * math.sin(TAU * k / 8)) for k in range(8)] for r, h in ((0.1, y + tall - 0.25), (0.13, y + tall - 0.03), (0.045, y + tall + 0.1), (0.03, y + tall + 0.8))]), "lead")
        if "side" in self.q:
            self.hood()
        if "turret" in self.q and self.q["turret"]["to"] == len(self.floors) - 1:
            uv, bore = self.turret_place()
            g = Frame(self.flat(uv, top), self.dir(self.q["turret"]["phi"] + 180))
            self.works.cut(self.arch(g, 0.9, 1.92, bore - 0.1, 2.1, top), HOLLOW)
        self.works.cut(self.arch(f, 0.9, 1.88, foot - 0.9, foot + 0.6, top), HOLLOW)
        self.w.door(f"{self.name} cap house", f.p(0, foot, top), f.f, self.dims(0.9, 1.88))
        self.leaf("cap house", f, self.dims(0.9, 1.88), None, foot - 0.12, top, (foot - 0.9, foot - 0.12))
        busy = [(phi, 34)] + ([(self.q["hearth"][1], 34)] if self.q["hearth"] else []) + ([(self.q["turret"]["phi"], 40)] if "turret" in self.q else [])
        spots = (phi + 90, phi + 180, phi + 270) if kind == "hip" else (phi + 80, phi + 170, phi + 255)
        for i, a in enumerate(spots):
            if kind != "hip":
                a = next((a + e for e in (0, 12, -12, 24, -24, 36, -36, 48) if all(apart(a + e, g) > h for g, h in busy)), None)
                if a is None:
                    continue
                busy.append((a, 40))
            face = foot * (1.12 if kind == "hip" and i != 1 else 1.0)
            f = Frame((c[0], c[1]), self.dir(a))
            self.works.cut(f.hull([(s, face - wall - 0.12, top + v) for s in (-0.3, 0.3) for v in (0.95, 1.65)] + [(s, face - wall - 0.4, top + v) for s in (-0.3, 0.3) for v in (0.95, 1.65)] + [(s, face + 0.3, top + v) for s in (-0.12, 0.12) for v in (1.0, 1.55)]), OPEN)
            self.w.place("window", f"{self.name} cap house light {i}", f.p(0, face, top + 1.0), f.f, (0.24, 0.55))

    def clear(self, k, phi, half, v0, v1, deep):
        wide = 0.95 if self.shape.kind == "dee" and abs(phi) > 85 else self.thick[k]
        f = Frame(self.flat((0, 0), v0), self.dir(phi))
        room = self.reach(phi, -wide)
        if not self.free(k, phi, half) or self.reach(phi, float(np.mean(self.off(v0)))) - room < deep + 0.35:
            return None
        probe = f.box(-half - 0.12, half + 0.12, room + 0.06, room + deep + 0.22, v0 - 0.1, v1 + 0.12)
        if any(not (probe ^ h).is_empty() for h in self.works.hollows if not any(h is v for v, _ in self.voids)):
            return None
        return f, room

    def relics(self):
        if self.id not in RELICS:
            return
        how, floors = RELICS[self.id]
        r = self.w.rng(f"tower relics {self.id}")
        old = dict(side="rubble", top="dressed", bottom="dressed")
        for k in floors:
            y, tall = self.floors[k], self.floors[k + 1] - self.floors[k]
            turn = 57.3 / (self.r - self.thick[k])
            ring = [(float(a) + 180) % 360 - 180 for a in np.arange(0, 360, 5) + r.uniform(0, 5)]
            if "open" in self.q:
                ring = [a for a in ring if abs(a) < 80]
            if how in ("sockets", "corbels"):
                level, step, done, a = y + (r.uniform(1.3, 1.4) if how == "sockets" else min(2.35, tall - 1.1)), r.uniform(0.62, 0.7), 0, -180.0
                while a < 180 - 0.4 * turn:
                    phi = a + r.uniform(-0.05, 0.05) * turn
                    v, half = level + r.uniform(-0.03, 0.03), r.uniform(0.09, 0.12)
                    spot = self.clear(k, phi, half, v, v + 0.26, 0.3)
                    a += step * turn
                    if not spot or how == "corbels" and r.random() < 0.3:
                        continue
                    f, room = spot
                    if how == "sockets":
                        self.works.cut(f.box(-half, half, room - 0.3, room + r.uniform(0.16, 0.3), v, v + r.uniform(0.2, 0.25)), OPEN)
                    else:
                        out = r.uniform(0.05, 0.1) if r.random() < 0.25 else r.uniform(0.2, 0.26)
                        self.works.add(f.hull([(s, d, v + h) for s in (-half - 0.02, half + 0.02) for d, h in ((room + 0.3, 0.0), (room + 0.3, 0.26), (room - 0.02, 0.0), (room - out, 0.14), (room - out, 0.25))]), DRESSED)
                    done += 1
                if done >= 4:
                    return
                continue
            if how == "groove":
                done = 0
                for phi in ring:
                    spot = self.clear(k, phi, 0.09, y + 0.02, y + 2.3, 0.14)
                    if spot and (not done or apart(phi, first) > 80):
                        f, room = spot
                        self.works.cut(f.box(-0.065, 0.065, room - 0.3, room + 0.1, y, y + r.uniform(2.1, 2.3)), HOLLOW)
                        for v in (0.7, 1.55):
                            self.works.cut(f.box(-0.05, 0.05, room - 0.3, room + 0.2, y + v, y + v + 0.12), OPEN)
                        first, done = phi, done + 1
                    if done == 2:
                        return
                continue
            if how == "crenels":
                phi, done = -118.0, 0
                while phi < 118:
                    wide = r.uniform(0.56, 0.74)
                    spot = self.clear(k, phi, wide / 2, y + BREAST, y + MERLON, 0.1)
                    if spot:
                        f, room = spot
                        self.works.cut(f.box(-wide / 2, wide / 2, room - 0.4, room + r.uniform(0.07, 0.11), y + BREAST + r.uniform(-0.05, 0.05), y + MERLON + r.uniform(-0.03, 0.06)), old)
                        done += 1
                    phi += (wide + r.uniform(0.9, 1.4)) * turn if spot else 6
                return
            half, high, deep = {"door": (0.5, 1.95, 0.12), "hanging": (0.62, 2.1, 0.42), "skin": (0.95, 1.5, 0.05), "arch": (0.56, 0.95, 0.12), "press": (0.48, 1.75, 0.4)}[how]
            low = {"hanging": 0.95, "press": 0.5}.get(how, 0.03)
            if how == "press":
                ring = [163 + v for v in (0, 4, -4, 8, -8, 12, -12)]
            if self.shape.kind == "square":
                ring = [a for a in ring if apart(a, 90 * round(a / 90)) < 22]
            spots = [(a, s) for a in ring for s in [self.clear(k, a, half, y + low, y + high, deep)] if s]
            if not spots:
                continue
            phi, (f, room) = spots[len(spots) // 2]
            if how == "door":
                self.works.cut(f.arch(0.94, 1.9, room - 0.4, room + 0.1, y + 0.002, rise=0.42), old)
                self.works.cut(f.box(-0.62, 0.5, room - 0.4, room + 0.045, y + 0.002, y + 0.12), HOLLOW)
            elif how == "arch":
                self.works.cut(f.arch(1.06, 0.84, room - 0.4, room + 0.11, y + 0.002, rise=0.56, point=True), old)
            elif how == "press":
                self.works.cut(f.arch(0.84, 1.12, room - 0.4, room + 0.38, y + 0.6, rise=0.12), HOLLOW)
                self.works.add(f.box(-0.5, 0.5, room + 0.05, room + 0.45, y + 1.12, y + 1.19), "timber")
            elif how == "hanging":
                v = y + 1.02
                self.works.cut(f.arch(0.92, 0.82, room - 0.4, room + 0.36, v, rise=0.16), dict(side="rubble", top="lower_course", bottom="rubble"))
                for s in (-1, 1):
                    out = r.uniform(0.16, 0.22) if s > 0 else 0.07
                    self.works.add(f.hull([(s * 0.57 + e, d, v + h) for e in (-0.09, 0.09) for d, h in ((room + 0.25, 0.62), (room + 0.25, 0.9), (room + 0.0, 0.62), (room - out, 0.76), (room - out, 0.88))]), DRESSED)
            elif how == "skin":
                t, cuts = self.thick[k], np.linspace(-0.95, 0.95, 5) * turn + phi
                heights = sorted(r.uniform(0.5, 1.75, len(cuts) - 1), reverse=bool(r.random() < 0.5))
                for a, b, h in zip(cuts, cuts[1:], heights):
                    self.works.add(hull(self.sector((a - 0.3, b + 0.3), y - 0.05, -t + 0.12) + self.sector((a - 0.3, b + 0.3), y + h, -t + 0.12) + self.sector((a - 0.3, b + 0.3), y - 0.05, -t - 0.2) + self.sector((a - 0.3, b + 0.3), y + h - 0.05, -t - 0.17)), STONE)
            return
        print(self.name, "relic", how, "has no free place")

    def build(self):
        self.rungs, self.tight = [], {}
        self.body()
        with self.works.inside():
            self.rooms()
        if "open" in self.q:
            self.rear()
        if self.id == 15:
            f, y, r = Frame(self.flat((0, 0), self.floors[1]), self.o), self.floors[1], self.w.rng("tower apron 15")
            for d0, d1, v in ((-self.back - 1.86, -self.back + 0.06, -0.012), (-self.back - 2.2, -self.back - 1.8, -0.2), (-self.back - 2.52, -self.back - 2.15, -0.38)):
                self.works.add(f.box(-2.22 + r.uniform(0, 0.05), 2.12 - r.uniform(0, 0.05), d0, d1, y - 2.2, y + v), dict(side="wall_face", top="paving", bottom="wall_face"), "tower/15/apron")
        with self.works.inside():
            self.boards()
            if "open" in self.q and self.joins:
                self.bridge()
        self.enter()
        self.walk_doors()
        for k, name, mouth, phi, _, need in self.sights:
            self.slit(k, name, mouth, phi, need)
        if self.fan:
            self.twins()
        if self.id == 3 and NEXT:
            self.cheek(0, 46)
        for k, phis in self.q.get("lights", {}).items():
            for phi in phis:
                self.light(k, phi)
        if "side" in self.q:
            self.side_door()
        if "beacon" in self.q:
            self.beacon()
        if "pit" in self.q:
            self.pit()
        for k, phi in self.lamps:
            self.lamp(k, phi)
        stairs = len(self.works.hollows)
        with self.works.inside():
            for m in self.q.get("mural", []):
                self.mural(*m)
            if "turret" in self.q:
                self.turret_stair()
            if "corner" in self.q:
                self.corner_stair()
        self.shafts = self.works.hollows[stairs:]
        self.crown()
        if "over" in self.q:
            self.ways_over()
        with self.works.inside():
            for g in self.guards:
                self.guard(*g)
        self.hearth()
        self.latrine()
        if self.privy:
            self.closet(*self.privy)
        with self.works.inside():
            for k, phi in self.q.get("hatch", {}).items():
                self.ladder(k, phi)
            for spot in self.stores:
                self.cubby(*spot)
            self.relics()
        self.stair_lights()
        solid_ = lighter(self.works.done(), owners=self.works.owners)
        parts = solid_.decompose()
        if any(abs(v.volume()) < 0.2 for v in parts):
            solid_ = many([v for v in parts if abs(v.volume()) >= 0.2])
        self.climbing(solid_)
        self.hang(solid_)
        self.w.add(solid_, owners=self.works.owners, piece=f"tower/{self.id}")
        self.w.cut(self.air(), HOLLOW, f"in-{self.id}", "rest")
        return solid_

    def air(self):
        out = []
        for h in self.works.hollows:
            p = np.asarray(h.to_mesh().vert_properties)[:, :3]
            q = np.c_[p[:, 0] - self.at[0] - self.lean[0] * (p[:, 1] - self.floors[0]), p[:, 2] - self.at[1] - self.lean[1] * (p[:, 1] - self.floors[0])]
            far = np.abs(q @ np.c_[self.s, self.o]).max() if self.shape.kind == "square" or self.shape.front else (np.c_[q @ self.s, q @ self.o] @ BLOCK.T).max() if self.shape.kind == "block" else np.hypot(q[:, 0], q[:, 1]).max()
            if not any(h is d for d in self.necks) and (far > self.r + max(0.27, float(np.min(self.off(float(p[:, 1].max())))) - 0.2) or p[:, 1].min() < self.floors[0] - 0.4 and not any(h is d for d in getattr(self, "deep", ()))):
                continue
            low, high = p.min(0), p.max(0)
            mid, size = (low + high) / 2, np.maximum(high - low, 0.02)
            out.append(h.translate(-mid).scale((size + 0.16) / size).translate(mid))
        return many(out)


def spout(add, cut, at, wall, r, how="box"):
    long, half, tip = r.uniform(0.38, 0.56), r.uniform(0.115, 0.14), r.uniform(0.085, 0.1)
    drop = r.uniform(0.05, 0.12)
    g = np.random.default_rng(int(abs(at(0, 0, 0)[0] * 811 + at(0, 0, 0)[2] * 1307)))
    chance, put, turn_ = g.random(), add, np.array(at(0, 1, 0)) - np.array(at(0, 0, 0))
    add = lambda m, k: put(wear.worn(m, f"spout {round(float(at(0, 0, 0)[0]), 2)} {round(float(at(0, 0, 0)[2]), 2)}", turn_, 0.0, 0.05, (0.01, 0.035), 0.12) if k != "lead" else m, k)
    if chance < 0.16:
        how = "hole"
    elif chance > 0.5:
        how = g.choice([v for v in ("box", "box", "trough", "lead", "stub", "stub") if v != how])
    cut(hull([at(s, d, v) for s in (-0.05, 0.05) for d, v in ((-wall - 0.25, 0.0), (-wall - 0.25, 0.13), (-0.02, -0.075), (-0.02, 0.10))]), OPEN)
    if how == "hole":
        cut(hull([at(s, d, v) for d, w, v in ((-0.04, 0.05, -0.075), (-0.04, 0.05, 0.10), (0.35, 0.06, -0.13), (0.35, 0.06, 0.1)) for s in (-w, w)]), OPEN)
        return
    if how == "barrel":
        long, big, small = g.uniform(0.34, 0.58), g.uniform(0.12, 0.145), g.uniform(0.095, 0.115)
        rim = lambda d, q, v, n=8: [at(q * math.cos(TAU * (i + 0.5) / n), d, v + q * math.sin(TAU * (i + 0.5) / n)) for i in range(n)]
        add(hull(rim(-0.32, big, -0.03) + rim(0.05, big, -0.05) + rim(long, small, -0.06 - drop * 1.4)), DRESSED)
        cut(hull(rim(-0.06, 0.05, -0.01, 6) + rim(long + 0.25, 0.046, -0.08 - drop * 1.8, 6)), OPEN)
    elif how == "trough":
        long, half, tip = g.uniform(0.42, 0.7), g.uniform(0.135, 0.16), g.uniform(0.115, 0.13)
        add(hull([at(s * w, d, v) for s in (-1, 1) for d, w, lo, hi in ((-0.3, half, -0.2, 0.03), (0.02, half, -0.22, 0.01), (long, tip, -0.16 - drop * 0.6, -0.02 - drop * 0.6)) for v in (lo, hi)]), DRESSED)
        cut(hull([at(s * w, d, v) for s in (-1, 1) for d, w, lo in ((0.0, 0.05, -0.09), (long + 0.2, 0.05, -0.1 - drop * 0.8)) for v in (lo, 0.2)] + [at(s * 0.05, -0.04, v) for s in (-1, 1) for v in (-0.075, 0.1)]), OPEN)
    elif how == "lead":
        add(hull([at(s, d, v) for s in (-half, half) for d, lo, hi in ((-0.3, -0.22, 0.0), (0.02, -0.22, -0.02), (0.2, -0.13, -0.05)) for v in (lo, hi)]), DRESSED)
        reach_ = g.uniform(0.36, 0.5)
        add(hull([at(s * w, d, v) for s in (-1, 1) for d, w, h in ((-0.1, 0.09, -0.045), (0.2, 0.09, -0.06), (reach_, 0.055, -0.12 - drop)) for v in (h - 0.03, h + 0.035)]), "lead")
        cut(hull([at(s, d, v) for s in (-0.045, 0.045) for d, v in ((-0.05, -0.075), (-0.05, 0.1), (0.12, -0.02), (0.12, 0.1))]), OPEN)
    elif how == "stub":
        long = g.uniform(0.13, 0.2)
        add(hull([at(s * half, d, v) for s in (-1, 1) for d, v in ((-0.3, -0.24), (-0.3, 0.02), (0.03, -0.25), (0.03, -0.01), (long - 0.05 * s, -0.2), (long + 0.03 * s, -0.09))]), dict(side="rubble", top="dressed", bottom="dressed"))
        cut(hull([at(s, d, v) for d, w, v in ((-0.04, 0.05, -0.075), (-0.04, 0.05, 0.10), (long + 0.25, 0.05, -0.12), (long + 0.25, 0.05, 0.06)) for s in (-w, w)]), OPEN)
    else:
        long *= g.uniform(0.9, 1.35)
        add(hull([at(s, d, v) for d, w, lo, hi in ((-0.32, half, -0.24, 0.02), (0.02, half, -0.25, -0.01), (long - 0.1, tip, -0.23 - drop, -0.03 - drop), (long, tip * 0.8, -0.17 - drop, -0.035 - drop)) for s in (-w, w) for v in (lo, hi)]), DRESSED)
        cut(hull([at(s, d, v) for d, w, v in ((-0.04, 0.05, -0.075), (-0.04, 0.05, 0.10), (long + 0.3, 0.045, -0.125 - drop), (long + 0.3, 0.045, 0.02)) for s in (-w, w)]), OPEN)


def hoard(add, cut, at, s0, s1, y, r, wall, burnt=False):
    n = max(2, int(round((s1 - s0) / 1.65)))
    marks = [s0 + (s1 - s0) * k / n + (r.uniform(-0.12, 0.12) if 0 < k < n else 0) for k in range(n + 1)]
    mid = (marks[n // 2] + marks[n // 2 + 1]) / 2 if n > 1 else (s0 + s1) / 2
    floor, eave, head = y + 0.55, y + 2.32, y + 2.86
    bar = lambda s, w, pts: hull([at(s + e, o, v) for e in (-w / 2, w / 2) for o, v in pts])
    for i, s in enumerate(marks):
        add(bar(s, 0.2, [(o, v) for o in (-wall - 0.95, 1.2) for v in (floor - 0.26, floor - 0.06)]), "timber")
        add(bar(s, 0.13, [(-0.12, floor - 1.25), (-0.12, floor - 1.05), (0.1, floor - 1.22), (0.86, floor - 0.24), (1.0, floor - 0.24)]), "timber")
        add(bar(s, 0.14, [(o, v) for o in (0.98, 1.12) for v in (floor - 0.2, eave + 0.02)]), "timber")
        add(bar(s, 0.13, [(o, v) for o in (-wall + 0.14, -wall + 0.28) for v in (y + 0.96, head - 0.02)]), "timber")
        add(bar(s, 0.12, [(-wall - 0.12, head + 0.09), (-wall - 0.12, head - 0.05), (1.3, eave - 0.07), (1.3, eave + 0.07)]), "timber")
    for a, b in zip(marks, marks[1:]):
        def run(o0, o1, v0, v1, over=0.09):
            return hull([at(s, o, v) for s in (a - over, b + over) for o in (o0, o1) for v in (v0, v1)])
        add(run(1.0, 1.1, eave - 0.1, eave + 0.02), "timber")
        add(run(-wall + 0.13, -wall + 0.29, head - 0.12, head), "timber")
        add(run(1.0, 1.1, floor + 0.86, floor + 0.96), "timber")
        o = 0.32
        while o < 1.08:
            e = min(o + r.uniform(0.2, 0.28), 1.14)
            add(run(o, e - 0.012, floor - 0.07 + r.uniform(0, 0.012), floor + r.uniform(-0.004, 0.012)), "timber")
            o = e
        add(run(-wall - 0.86, -wall - 0.68, floor - 0.2, floor + 0.012), "timber")
        o = -wall - 0.7
        while o < -wall:
            e = min(o + r.uniform(0.2, 0.26), -wall + 0.03)
            add(run(o, e - 0.012, floor - 0.08, floor + r.uniform(-0.012, 0.0)), "timber")
            o = e
        add(run(-wall - 1.2, -wall - 0.88, y + 0.2, y + 0.275 + r.uniform(-0.01, 0.01), -0.02), "timber")
        for s in (a + 0.18, b - 0.18):
            add(hull([at(s + e, o, v) for e in (-0.05, 0.05) for o in (-wall - 1.16, -wall - 0.8) for v in (y - 0.03, y + 0.21)]), "timber")
        m = max(4, int(round((b - a) / 0.27)))
        gap = int(r.integers(1, m - 1))
        ruin = burnt and b == marks[-1]
        for j in range(m):
            p, q = a + (b - a) * j / m, a + (b - a) * (j + 1) / m
            side = 1.10 + (0.028 if j % 2 else 0)
            plank = lambda v0, v1, p=p, q=q, side=side: hull([at(s, o, v) for s in (p - 0.015 * (j % 2), q + 0.015 * (j % 2)) for o in (side, side + 0.065) for v in (v0, v1)])
            if r.random() > 0.03:
                add(plank(floor - 0.16 + r.uniform(-0.05, 0.03), floor + (0.98 if j != gap else 0.55)), "timber")
            if (j != gap or r.random() < 0.4) and not (ruin and j > 1):
                add(plank(floor + 1.26, eave + 0.01), "timber")
        m = max(3, int(round((b - a) / 0.42)))
        for j in range(m if not ruin else 1):
            p, q = a + (b - a) * j / m, a + (b - a) * (j + 1) / m
            lift = 0.03 if j % 2 else 0.0
            add(hull([at(s, o, v + lift) for s in (p - 0.03 * (j % 2), q + 0.03 * (j % 2)) for o, v in ((-wall - 0.22, head + 0.085), (-wall - 0.22, head + 0.155), (1.42 + r.uniform(-0.05, 0.05), eave + 0.03), (1.42, eave + 0.1))]), "timber")
    slope = lambda o: eave - 0.02 + (1.3 - o) / (1.42 + wall) * (head + 0.02 - eave)
    for s, broken in ((marks[0], False), (marks[-1], burnt)):
        board = lambda o0, o1, v0, v1=None: add(hull([at(s + e, o, v) for e in (-0.03, 0.03) for o, v in ((o0, v0), (o1, v0), (o0, slope(o0) if v1 is None else v1), (o1, slope(o1) if v1 is None else v1))]), "timber")
        if broken:
            for o0, o1, t in ((-0.02, 0.27, 1.02), (0.28, 0.52, 0.86), (0.53, 0.8, 1.1), (0.81, 1.12, 0.64)):
                board(o0, o1, floor - 0.12, floor + t)
            add(hull([at(s + e, o, v) for e in (-0.05, 0.05) for o in (-0.05, 1.05) for v in (floor + 0.94, floor + 1.03)]), "timber")
        else:
            for o0, o1 in ((-0.02, 0.2), (0.212, 0.46), (0.56, 0.82), (0.832, 1.12)):
                board(o0, o1, floor - 0.12)
            board(0.45, 0.57, floor - 0.12, floor + 1.02)
            board(0.45, 0.57, floor + 1.55)
    return mid


AXES = {}


def within(p, grow=0.0):
    for number, t in plan.TOWERS.items():
        d = np.asarray(p) - np.array(t["at"])
        if t["shape"] == "square" and "form" not in LAYOUT[number]:
            a = deg(LAYOUT[number]["axis"])
            o = np.array([math.cos(a), math.sin(a)])
            if max(abs(d @ o), abs(d @ np.array([-o[1], o[0]]))) < t["radius"] + 0.3 + grow:
                return True
        elif "form" in LAYOUT[number]:
            if number not in AXES:
                o = sum(leg.out for wall in plan.WALLS for leg in legs(wall) for e in (leg.a, leg.b) if np.hypot(*(e - np.array(t["at"]))) < t["radius"] and leg.ring != "terrace")
                AXES[number] = o / np.hypot(*o)
            o = AXES[number]
            side = np.array([d @ np.array([-o[1], o[0]]), d @ o])
            if ((BLOCK @ side).max() if LAYOUT[number]["form"] == "block" else np.abs(side).max()) < t["radius"] + 0.3 + grow:
                return True
        elif np.hypot(*d) < t["radius"] + 0.3 + grow:
            return True
    return False


def tower_near(p, grow=0.0):
    for t in plan.TOWERS.values():
        d = np.asarray(p) - np.array(t["at"])
        if np.hypot(*d) < t["radius"] + grow:
            return True
    return False


AGES = {
    "old": dict(thick=0.70, lip=0.16, wide=(1.70, 0.16, 1.4), gap=(0.66, 0.79), jag=2.2),
    "new": dict(thick=0.48, lip=0.16, wide=(1.32, 0.07, 1.2), gap=(0.63, 0.70), jag=0.35),
    "middle": dict(thick=PARAPET, lip=0.16, wide=(1.5, 0.24, 1.22), gap=(0.63, 0.79), jag=1.0),
}
AGE = {0: "new", 1: "old", 2: "old", 7: "old", 8: "old", 9: "old", 10: "old"}
REPAIRS = {(3, 0): (1.0, 9.0, 1.10)}
MOODS = {
    0: dict(sill=0.96, wide=(1.05, 2.0), gap=(0.6, 0.9), tall=(0.98, 1.03), cope="saddle", slit=0.9, gone=0.0, worn=0.03, holes=True),
    1: dict(sill=0.95, wide=(1.5, 2.7), gap=(0.58, 0.78), tall=(0.90, 1.06), cope="round", slit=0.12, gone=0.10, worn=0.4),
    2: dict(sill=0.95, wide=(1.3, 2.9), gap=(0.55, 0.95), tall=(0.90, 1.08), cope="round", slit=0.12, gone=0.12, worn=0.4),
    3: dict(sill=0.98, wide=(1.2, 1.75), gap=(0.62, 0.8), tall=(0.90, 1.02), cope="saddle", slit=0.6, gone=0.03, worn=0.10, holes=True, shutters=True),
    4: dict(sill=0.98, wide=(0.95, 1.5), gap=(0.6, 0.86), tall=(0.86, 1.0), cope="slab", slit=0.4, gone=0.06, worn=0.15, shutters=True),
    5: dict(sill=0.97, wide=(1.2, 2.2), gap=(0.6, 0.9), tall=(0.74, 0.92), cope="shed", slit=0.4, gone=0.08, worn=0.22),
    6: dict(sill=0.95, wide=(1.4, 3.1), gap=(0.7, 1.3), tall=(0.84, 1.0), cope="slab", slit=0.0, gone=0.22, worn=0.35),
    7: dict(sill=0.96, wide=(1.1, 1.5), gap=(0.62, 0.74), tall=(0.92, 1.06), cope="round", slit=0.15, gone=0.04, worn=0.35, shutters=True),
}
def spot(wall, x, z):
    best = None
    for leg in legs(wall):
        d = np.array([x, z]) - leg.a
        s = min(leg.length, max(0.0, float(d @ leg.along)))
        far = float(np.hypot(*(leg.at(s) - np.array([x, z]))))
        if best is None or far < best[0]:
            best = (far, leg.index, s)
    return best[1], best[2]


def by_place(rows):
    out = {}
    for (wall, x, z), v in rows.items():
        index, s = spot(wall, x, z)
        out[(wall, index)] = v(s) if callable(v) else v
    return out


CHASES = {(1, "to wall 1/5"): (1, -1), (1, "to wall 2/0"): (1,), (2, "to wall 2/5"): (-1,), (4, "to wall 4/0"): (1,)}
REBUILT = by_place({(5, 45.7, -8.8): dict(sill=1.05, wide=(0.8, 1.15), gap=(0.6, 0.72), tall=(1.02, 1.12), cope="slab", slit=0.8, gone=0.0, worn=0.03), (1, -51.4, -31.0): dict(sill=1.03, wide=(1.9, 2.6), gap=(0.6, 0.7), tall=(0.86, 0.94), cope="saddle", slit=0.9, gone=0.0, worn=0.05)})
GALLERY = {(5, 0): (4.3, 5.7, 7.15, 8.57, 9.85, 11.1, 12.4), (5, 3): (1.6, 2.95, 4.35, 5.7, 7.1, 8.4), (5, 4): (0.2, 1.7, 3.25, 4.8), (4, 0): (4.2, 5.55, 6.85, 8.2), (4, 1): (2.03, 3.58, 5.13, 6.68)}
HOARDS = {k: (v[0] / legs(k[0])[k[1]].length, v[-1] / legs(k[0])[k[1]].length) for k, v in GALLERY.items()}
MOUNTS = by_place({(6, -40.38, -42.05): lambda s: s})
TIGHT = by_place({(5, 51.9, -34.5): 0.225})
FALLEN = by_place({(2, -52.51, -62.34): lambda s: (s, 3.1)})


MUTE = {8: [(-40, 24)], 4: [(-78, 7), (-57.5, 7)], 14: [(-29.5, 7)]}
RIMS = {0: "wall", 7: "mixed", 10: "rail", 1: "rail", 2: "ragged", 3: "wall", 4: "mixed", 5: "rail", 8: "wall", 9: "wall"}
WAYS_IN = [(3, -4.0, -99.2, 0.85), (3, 21.25, -98.3, 0.85), (0, -24.9, -4.85, 1.1), (1, -53.2, -39.0, 1.0), (10, 20.8, -73.8, 0.9)]


MASKED = {0: (-28.2, -23.1, -4.2, 1.0)}


def masked(wall, p, grow=0.0):
    q = MASKED.get(wall)
    return bool(q) and q[0] - grow < p[0] < q[1] + grow and q[2] - 0.3 - grow < p[1] < q[3] + grow


class Walk:
    def __init__(self, w, leg):
        c = curtain()
        self.w, self.leg, self.c = w, leg, c
        self.run = c.Run(leg, w)
        self.r = w.rng(f"walk {leg.wall} {leg.index}")
        self.sills = w.rng(f"sills {leg.wall} {leg.index}")
        self.half = leg.thick / 2
        self.terrace = leg.ring == "terrace"
        self.age = AGES[AGE.get(leg.wall, "middle")]
        self.lip = 0.0 if self.terrace else 0.24 if leg.wall == 2 else self.age["lip"]
        self.repair = REPAIRS.get((leg.wall, leg.index))
        self.mood = REBUILT.get((leg.wall, leg.index)) or MOODS[min(leg.wall, 7)]
        self.fallen = FALLEN.get((leg.wall, leg.index))
        self.thick = 0.66 if leg.wall == 2 else self.age["thick"]
        self.stood, self.lines, self.decks = [], [], []
        self.boxes = [float(s) for s, q in self.run.marks if q["kind"] == "box" and q.get("walk")]
        self.slots = [(float(s), q["wide"] / 2 + 0.01) for s, q in self.run.marks if q["kind"] == "slot"]

    def ladders(self, s):
        p = self.leg.at(min(self.leg.length, max(0.0, s)))
        return any(self.leg.wall == wall and lo - 2.0 < p[axis] < hi + 2.0 for wall, axis, lo, hi in self.c.LADDERS)

    def crenels(self):
        leg, rows = self.leg, []
        before = sum(q.length for q in legs(leg.wall)[:leg.index])
        for lo, hi, base in self.lines:
            cuts = sorted({lo, hi} | {min(hi, max(lo, float(v))) for a, b, *_ in self.stood for v in (a, b)})
            opened = None
            for a, b in zip(cuts, cuts[1:]):
                if b - a < 1e-6:
                    continue
                here = [q for q in self.stood if q[0] < (a + b) / 2 < q[1]]
                floor = max([q[4] for q in here] + [0.0])
                top = max([base if not floor else 0.0] + [q[2] - floor for q in here])
                if any(q[3] for q in here):
                    opened = None
                elif opened is None or abs(opened[4] - floor) > 0.01:
                    opened = [a, b, top, top, floor]
                    rows.append(opened)
                else:
                    opened[1], opened[2], opened[3] = b, min(opened[2], top), max(opened[3], top)
        rows.sort()
        joined = []
        for q in rows:
            if joined and q[0] - joined[-1][1] < 0.03 and abs(q[4] - joined[-1][4]) < 0.01:
                joined[-1][1], joined[-1][2], joined[-1][3] = q[1], min(q[2], joined[-1][2]), max(q[3], joined[-1][3])
            else:
                joined.append(q)
        out = self.w.tables.setdefault("crenels", {})
        for n, (a, b, low, high, floor) in enumerate(q for q in joined if q[1] - q[0] > 0.12):
            m = (a + b) / 2
            at, back = self.place(m, self.half, leg.walk), leg.at(m, -0.1)
            deck = next((d for d in self.decks if d[0][0] - 0.01 <= m <= d[-1][0] + 0.01), None)
            at = (at[0], (float(np.interp(m, *zip(*deck))) if deck else at[1]) + floor, at[2])
            span = HOARDS.get((leg.wall, leg.index))
            shut = "box" if any(a - 0.1 < c < b + 0.1 for c in self.boxes) else "patched" if self.fallen and abs(m - self.fallen[0]) < self.fallen[1] else "narrow" if b - a < 0.6 else "high" if self.slots and high > 1.3 else "tower" if within(back, 0.1) or masked(leg.wall, leg.at(m, self.half + 0.1)) else "hoarding" if span and span[0] * leg.length < m < span[1] * leg.length else ""
            out[f"{leg.wall}/{leg.index}/{n}"] = dict(wall=leg.wall, leg=leg.index, run=round(before + m, 3), along=round(m, 3), width=round(b - a, 3), sill=round(high, 3), low=round(low, 3), at=[round(float(v), 3) for v in at], out=[round(float(v), 4) for v in leg.out], passable=not shut, shut=shut, ladders=bool(self.ladders(m)))

    def parts(self):
        leg = self.leg
        parts = self.c.pieces(leg)
        house = self.c.HOUSES.get((leg.wall, leg.index))
        if house:
            mid = float((np.array(plan.GATES[house[0]]["at"]) - leg.a) @ leg.along)
            parts = [(max(a, mid + house[1]) if a > mid else a, min(b, mid - house[1]) if b < mid else b, n) for a, b, n in parts]
            parts = [q for q in parts if q[1] - q[0] > 0.3]
        return parts

    def fence(self):
        wall, store = self.leg.wall, self.w.__dict__.setdefault("fences", {})
        if wall in store:
            return store[wall]
        runs, bends, joints, before = [], [], [], 0.0
        for leg in legs(wall):
            if (wall, leg.index) not in self.c.GATE_LEGS:
                walk = self if leg is self.leg else Walk(self.w, leg)
                parts = walk.parts()
                for a, b, _ in parts:
                    lo = -0.35 if a < 1e-6 and self.c.meets_gate(leg, 0) else a
                    hi = leg.length + 0.35 if abs(b - leg.length) < 1e-6 and self.c.meets_gate(leg, 1) else b
                    free = [(lo, hi, False, False)]
                    if walk.fallen:
                        u, v = max(lo, walk.fallen[0] - walk.fallen[1]), min(hi, walk.fallen[0] + walk.fallen[1])
                        if v - u > 0.5:
                            free = [(lo, u, False, False), (v, hi, False, False)]
                    for c in walk.boxes:
                        free = [q for x0, x1, e0, e1 in free for q in ([(x0, min(x1, c - 1.2), e0, True), (max(x0, c + 1.2), x1, True, e1)] if x0 < c < x1 else [(x0, x1, e0, e1)])]
                    for c, e in walk.slots:
                        free = [q for x0, x1, e0, e1 in free for q in ([(x0, c - e, e0, True), (c + e, x1, True, e1)] if x0 < c < x1 else [(x0, x1, e0, e1)])]
                    runs += [(before + x0, before + x1, e0, e1) for x0, x1, e0, e1 in free if x1 - x0 > 0.3]
                    joints.append(before + b)
                bends += [before, before + leg.length]
                for end in (0, 1):
                    q = walk.rises(end)
                    if q and q[0] > 0.38:
                        bends.append(before + (leg.length - q[4] - 0.05 if end else q[4] + 0.05))
            before += leg.length
        joined = []
        for q in sorted(runs):
            if joined and q[0] - joined[-1][1] < 0.03 and not q[2] and not joined[-1][3]:
                joined[-1] = (joined[-1][0], q[1], joined[-1][2], q[3])
            else:
                joined.append(q)
        r, out = self.w.rng(f"merlons {wall}"), []
        for lo, hi, e0, e1 in joined:
            out += self.spread(r, lo, hi, e0, e1, [v for v in bends if lo + 0.02 < v < hi - 0.02], [v for v in joints if lo + 0.02 < v < hi - 0.02])
        store[wall] = out
        return out

    def spread(self, r, lo, hi, first, last, bends, joints):
        long = hi - lo
        if long < 1.2:
            return [] if 0.62 < long < 0.8 and not first and not last else [(lo, hi)]
        kinds = [(first or bool(k & 1), last or bool(k & 2)) for k in (3, 2, 1, 0)]
        mean, vary, small = self.age["wide"]
        best, least = None, 1e9
        for turn in range(6000):
            m0, m1 = kinds[int(r.integers(4))]
            n = int(round((long - (0.0 if m0 else 0.7) - (0.0 if m1 else 0.7) + 0.7) / (mean + 0.7))) + int(r.integers(-1, 2))
            if n < 1:
                continue
            gaps = r.uniform(*self.age["gap"], n - 1 + (not m0) + (not m1))
            wide = np.clip(r.normal(mean, vary, n), small, 1.98)
            wide = wide + (long - gaps.sum() - wide.sum()) / n
            bad = float(np.maximum(0, 1.2 - wide).sum() + np.maximum(0, wide - 2.0).sum()) * 4
            if bad > least:
                continue
            cells, x, g = [], lo, iter(gaps)
            x += 0.0 if m0 else next(g)
            for w_ in wide:
                cells.append((x, x + float(w_)))
                x += float(w_) + next(g, 0.0)
            edges = np.array([v for q in cells for v in q if lo + 0.01 < v < hi - 0.01])
            for v in bends:
                if not any(a + 0.17 < v < b - 0.17 for a, b in cells):
                    bad += 1.0
            for v in joints:
                if len(edges) and np.abs(edges - v).min() < 0.14:
                    bad += 0.2
            if bad < least:
                best, least = cells, bad
            if least < 1e-9:
                break
        if least > 1e-9:
            print("merlons", self.leg.wall, round(lo, 2), round(hi, 2), "not perfect", round(least, 2), [round(b - a, 2) for a, b in best])
        return best

    def strip(self, cols, profile, wear=0.0):
        return self.c.strip(self.run, cols, profile, wear)

    def place(self, s, o, y):
        return self.run.place(s, o, y)

    def build(self):
        w, leg, y, h = self.w, self.leg, self.leg.walk, self.half
        parts = self.parts()
        for i, (a, b, piece) in enumerate(parts):
            if a < 1e-6 and self.c.meets_gate(leg, 0):
                self.run.start = (leg.out, None)
                a = -0.35
            if abs(b - leg.length) < 1e-6 and self.c.meets_gate(leg, 1):
                self.run.end = (leg.out, None)
                b = leg.length + 0.35
            a = -0.02 if abs(a) < 1e-6 else a
            b = leg.length + 0.02 if abs(b - leg.length) < 1e-6 else b
            cols = self.c.columns(a, b, self.r, 1.7)
            self.decks.append([(float(s), float(self.place(s, 0, y)[1])) for s in cols])
            out, inner = h + self.lip, h + self.lip - self.thick
            if self.terrace:
                deck = [(-h, y - 0.42), (h + 0.05, y - 0.42), (h + 0.05, y - 0.05), (inner - 0.16, y - 0.06), (-h, y + 0.02)]
            else:
                deck = [(-h - 0.04, y - 0.42), (h + 0.05, y - 0.42), (h + self.lip, y - 0.17), (h + self.lip, y + 0.0), (inner - 0.05, y - 0.055), (inner - 0.28, y - 0.055), (-h + 0.34, y + 0.0)] + ([(-h + 0.33, y + 0.16), (-h - 0.04, y + 0.17)] if RIMS.get(leg.wall, "kerb") == "kerb" else [(-h + 0.06, y + 0.01), (-h - 0.04, y - 0.02)])
            w.add(self.strip(cols, deck), dict(side="wall_top", top="paving", bottom="wall_top"), piece)
            self.breast(piece, a, b, cols, inner, out)
            if not self.terrace:
                self.spouts(piece, a, b, inner, out)
                self.rim(piece, a, b)
            for c in self.boxes:
                if a <= c <= b:
                    w.cut(hull([self.place(c + u, o, y + v) for u in (-0.45, 0.45) for o in (inner - 0.12, out + 0.12) for v in (-0.02 if o < inner else 0.0, 1.8)]), dict(side="wall_face", bottom="paving", top="wall_face"), piece)
            for c, e in self.slots:
                if a - e < c < b + e:
                    w.cut(hull([self.place(c + u, o, y + v) for u in (-e, e) for o in (-h - 0.5, out + 0.5) for v in (-0.75, 3.2)]), "wall_face", piece)
                    self.stood.append((c - e, c + e, 0.0, True, 0.0))
        self.crenels()
        for end in (0, 1):
            self.climb(end)
        if (leg.wall, leg.index) in HOARDS:
            self.gallery(GALLERY[(leg.wall, leg.index)])
        if self.fallen:
            self.hole(parts)
        if (leg.wall, leg.index) in MOUNTS:
            self.mount(MOUNTS[(leg.wall, leg.index)])
        if parts:
            s = (parts[0][0] + parts[-1][1]) / 2
            q = self.place(s, -0.25, y)
            w.place("walk", f"wall {leg.wall}/{leg.index}", q, leg.along, (2 * h - self.thick - 0.18, 2.2))

    def gallery(self, marks):
        leg, y, wall = self.leg, self.leg.walk, self.thick
        out, r = self.half + self.lip, self.w.rng(f"gallery {leg.wall} {leg.index}")
        at = lambda s, o, v: self.place(s, out + o, v)
        before = sum(q.length for q in legs(leg.wall)[:leg.index])
        teeth = [(u - before, v - before) for u, v in self.fence()]
        floor, eave, head = y + 0.55, y + 2.36, y + 2.92
        bar = lambda s, w, pts: hull([at(s + e, o, v) for e in (-w / 2, w / 2) for o, v in pts])
        slope = lambda o: head + (eave - head) * (o + wall) / (1.12 + wall)
        def frame(s):
            face = self.run.skin(s, floor - 1.2) - out
            t = min([v for u, v in ((max(u + 0.2, min(e - 0.2, s)),) * 2 for u, e in teeth if e - u > 0.5)], key=lambda v: abs(v - s))
            one = [bar(s, 0.2, [(o, v) for o in (-wall - 0.95, 1.22) for v in (floor - 0.28, floor - 0.06)])]
            one.append(bar(s, 0.14, [(face - 0.05, floor - 1.3), (face - 0.05, floor - 1.12), (face + 0.12, floor - 1.3), (0.84, floor - 0.2), (1.02, floor - 0.2)]))
            one.append(bar(s, 0.14, [(o, v) for o in (0.96, 1.1) for v in (floor - 0.2, slope(1.03))]))
            one.append(bar(t, 0.14, [(o, v) for o in (-wall + 0.14, -wall + 0.29) for v in (y + 1.0, slope(-wall + 0.2))]))
            one.append(bar(s, 0.12, [(-wall - 0.24, slope(-wall - 0.24) + 0.06), (-wall - 0.24, slope(-wall - 0.24) - 0.08), (1.32, slope(1.32) + 0.06), (1.32, slope(1.32) - 0.08)]))
            return one
        doors = [((u + v) / 2 - max(0.38, (v - u) / 2), (u + v) / 2 + max(0.38, (v - u) / 2)) for (_, u), (v, _) in zip(teeth, teeth[1:]) if marks[0] - 0.1 < u and v < marks[-1] + 0.1 and v - u > 0.3]
        for i, (a, b) in enumerate(zip(marks, marks[1:])):
            wood = frame(a) + (frame(b) if i == len(marks) - 2 else [])
            run = lambda o0, o1, v0, v1, over=0.0: hull([at(s, o, v) for s in (a - over, b + over) for o in (o0, o1) for v in (v0, v1)])
            wood += [run(0.98, 1.09, eave - 0.06, eave + 0.05), run(-wall + 0.14, -wall + 0.29, slope(-wall + 0.2) - 0.14, slope(-wall + 0.2)), run(0.99, 1.09, floor + 0.44, floor + 0.55)]
            o = 0.34 + r.uniform(-0.02, 0.03)
            while o < 1.06:
                e = min(o + r.uniform(0.21, 0.29), 1.13)
                wood.append(run(o, e - 0.012 if e < 1.13 else e, floor - 0.08 + r.uniform(0, 0.012), floor + r.uniform(-0.006, 0.012)))
                o = e
            o = -wall - 0.86
            while o < -wall:
                e = min(o + r.uniform(0.2, 0.27), -wall + 0.03)
                wood.append(run(o, e, floor - 0.08, floor + r.uniform(-0.012, 0.0)))
                o = e
            wood.append(run(-wall - 1.2, -wall - 0.89, y + 0.2, y + 0.275 + r.uniform(-0.01, 0.01), -0.12))
            for s in (a + 0.28, b - 0.28):
                wood.append(hull([at(s + e, o, v) for e in (-0.05, 0.05) for o in (-wall - 1.16, -wall - 0.8) for v in (y - 0.14, y + 0.21)]))
            slits = sorted(a + (b - a) * v for v in ((r.uniform(0.26, 0.36), r.uniform(0.66, 0.76)) if r.random() < 0.7 else (r.uniform(0.4, 0.6),)))
            ends = [a] + slits + [b]
            lost = r.random() < 0.3
            for k, (p, q) in enumerate(zip(ends, ends[1:])):
                p, q = p + (0.043 if k else 0.0), q - (0.043 if k < len(ends) - 2 else 0.0)
                n = max(1, int(round((q - p) / 0.25)))
                cuts = [p] + [p + (q - p) * (j + r.uniform(-0.14, 0.14)) / n for j in range(1, n)] + [q]
                gone = int(r.integers(0, n)) if lost and k == len(ends) // 2 else -1
                for j, (u, v) in enumerate(zip(cuts, cuts[1:])):
                    side, low = 1.08 + (0.028 if (j + k) % 2 else 0.0), floor - r.uniform(0.14, 0.3)
                    top = floor + r.uniform(0.7, 1.0) if j == gone else slope(1.1) - 0.01
                    wood.append(hull([at(s, o, h) for s in (u - 0.012 * (j > 0), v + 0.012 * (j < n - 1)) for o in (side, side + 0.066) for h in (low, top)]))
            for s in slits:
                for v0, v1 in ((floor - 0.1, floor + r.uniform(0.66, 0.78)), (floor + r.uniform(1.42, 1.54), eave)):
                    wood.append(hull([at(s + e, o, h) for e in (-0.11, 0.11) for o in (1.03, 1.1) for h in (v0, v1)]))
                self.w.place("slit", f"gallery {leg.wall}/{leg.index} slit {i} {round(s, 1)}", at(s, 1.12, floor + 0.72), leg.out, (0.086, 0.76))
            rows = [-wall - 0.3, -0.42, -0.05, 0.34, 0.72, 1.08, 1.46]
            for k, (o0, o1) in enumerate(zip(rows, rows[1:])):
                n = int(r.integers(2, 4))
                cuts = [a] + [a + (b - a) * (j + r.uniform(-0.2, 0.2) + (0.18 if k % 2 else -0.1)) / n for j in range(1, n)] + [b]
                for j, (u, v) in enumerate(zip(cuts, cuts[1:])):
                    if 0 < k < 5 and r.random() < 0.03:
                        continue
                    lip, up = r.uniform(-0.03, 0.05), 0.05 + 0.026 * (j % 2)
                    wood.append(hull([at(s, o, slope(o) + d) for s in (u - 0.014, v + 0.014) for o, d in ((o0 - 0.12, 0.0), (o0 - 0.12, 0.075), (o1 + lip, up), (o1 + lip, up + 0.075))]))
            for s, end in ((a, i == 0), (b, i == len(marks) - 2)):
                if end:
                    for o0, o1 in ((-0.02, 0.24), (0.252, 0.5), (0.588, 0.84), (0.852, 1.12)):
                        wood.append(hull([at(s + e, o, v) for e in (-0.035, 0.035) for o, v in ((o0, floor - 0.12), (o1, floor - 0.12), (o0, slope(o0)), (o1, slope(o1)))]))
                    for v0, v1 in ((floor - 0.12, floor + 0.98), (floor + 1.5, slope(0.55))):
                        wood.append(hull([at(s + e, o, v) for e in (-0.035, 0.035) for o in (0.48, 0.61) for v in (v0, v1)]))
            for u, v in doors:
                if a <= (u + v) / 2 < b:
                    wood.append(hull([at(s, o, h) for s in (u - 0.03, v + 0.03) for o in (-0.12, 0.4) for h in (floor - 0.07, floor + 0.008)]))
            self.w.add(many(wood), "timber", f"hoard/{leg.wall}/{leg.index}/{i}")
        piece = lambda s: next(n for a, b, n in self.parts() if a - 0.01 <= s <= b + 0.01)
        for u, v in doors:
            self.w.cut(hull([at(s, o, h) for s in (u + 0.004, v - 0.004) for o in (-wall - 0.2, 0.2) for h in (floor - 0.004, y + 2.3)]), dict(side="wall_face", bottom="dressed", top="wall_face"), piece((u + v) / 2))
        self.w.place("walk", f"hoarding {leg.wall}/{leg.index}", at((marks[0] + marks[-1]) / 2, 0.7, floor), leg.along, (0.85, 1.75))

    def rim(self, piece, a, b):
        leg, y, h = self.leg, self.leg.walk, self.half
        style, r = RIMS.get(leg.wall, "kerb"), self.w.rng(f"walk rim {piece}")
        if style == "kerb":
            return
        shut = [(s - e, s + e) for wall, x, z, e in WAYS_IN for k, s in [spot(wall, x, z)] if (wall, k) == (leg.wall, leg.index)]
        shut += [(min(s, s + v["way"] * v.get("head", 1.3)) - 0.14, max(s, s + v["way"] * v.get("head", 1.3)) + 0.14) for (wall, x, z), v in STAIRS_AT for k, s in [spot(wall, x, z)] if (wall, k) == (leg.wall, leg.index)]
        shut += [(s - 0.95, s + 0.95) for wall, x, z in HOISTS for k, s in [spot(wall, x, z)] if (wall, k) == (leg.wall, leg.index)]
        if self.fallen:
            shut.append((self.fallen[0] - 2.2, self.fallen[0] + 2.6))
        for end in (0, 1):
            q = self.rises(end)
            if q:
                shut.append((leg.length - q[4] - 0.1, leg.length + 1) if end else (-1, q[4] + 0.1))
        free = [(a, b)]
        for lo, hi in shut:
            free = [q for p0, p1 in free for q in ((p0, min(p1, lo)), (max(p0, hi), p1)) if q[1] - q[0] > 0.5]
        for lo, hi in free:
            if style == "wall":
                self.back(piece, lo, hi, r)
            elif style == "ragged":
                s = lo
                while s < hi - 0.02:
                    e = s + r.uniform(5.0, 9.0)
                    e = hi if hi - e < 2.5 else e
                    self.back(piece, s, e, r, (0.52, 0.94))
                    s = e
                    if e < hi:
                        self.back(piece, e, e + 0.9, r, (0.3, 0.42))
                        s = e + 0.9
            elif style == "mixed":
                s = lo
                while s < hi - 0.02:
                    e = s + r.uniform(4.5, 7.5)
                    e = hi if hi - e < 2.6 else e
                    self.back(piece, s, e, r, (0.58, 0.8))
                    if e < hi:
                        long = r.uniform(1.5, 2.3)
                        self.back(piece, e, e + 0.45, r, (0.3, 0.42))
                        self.rail(piece, e + 0.3, e + long, r)
                        e += long
                    s = e
            elif style == "rail":
                self.rail(piece, lo, hi, r)
            elif style == "stumps":
                s = lo + r.uniform(0.0, 1.2)
                while s < hi - 0.8:
                    e = min(hi, s + r.uniform(1.6, 4.4))
                    cuts = np.r_[s, np.arange(s + r.uniform(0.35, 0.6), e - 0.25, r.uniform(0.4, 0.62)), e]
                    v = r.uniform(0.2, 0.45)
                    for c0, c1 in zip(cuts, cuts[1:]):
                        v = min(0.62, max(0.13, v + r.uniform(-0.2, 0.2)))
                        self.w.add(self.strip([c0 - 0.012, c1 + 0.012], [(-h - 0.04, y - 0.3), (-h + 0.33 + r.uniform(-0.02, 0.02), y - 0.3), (-h + 0.32 + r.uniform(-0.03, 0.02), y + v - 0.03), (-h - 0.03 + r.uniform(0.0, 0.03), y + v)]), dict(side="wall_face", top="rubble"), piece)
                    s = e + r.uniform(0.9, 2.8)
            else:
                s = lo
                while s < hi - 0.35:
                    e = min(hi, s + r.uniform(0.42, 0.95))
                    v, o = r.uniform(0.1, 0.23), r.uniform(0.24, 0.4)
                    if r.random() < 0.72:
                        self.w.add(hull([self.place(q, u, y + t) for q, w_ in ((s, 0), (e, 1)) for u, t in ((-h - 0.05, -0.2), (-h + o, -0.2), (-h - 0.04, v + 0.02 * w_), (-h + o - 0.02, v - 0.02 * w_))]), "wall_top", piece)
                    s = e + (r.uniform(0.04, 0.09) if r.random() < 0.7 else r.uniform(0.4, 1.4))

    def back(self, piece, lo, hi, r, tall=(0.76, 0.96)):
        y, h = self.leg.walk, self.half
        s, holes = lo, []
        while s < hi - 0.02:
            e = s + r.uniform(1.7, 3.6)
            e = hi if hi - e < 1.1 else e
            v = r.uniform(*tall)
            self.w.add(self.strip([s - 0.012, e + 0.012], [(-h - 0.04, y - 0.3), (-h + 0.34, y - 0.3), (-h + 0.33, y + v - 0.05), (-h + 0.16, y + v + 0.02), (-h - 0.03, y + v - 0.06)]), dict(side="wall_face", top="wall_top"), piece)
            if e - s > 1.4 and r.random() < 0.6:
                holes.append((s + e) / 2 + r.uniform(-0.3, 0.3))
            s = e
        for c in holes:
            self.w.cut(hull([self.place(c + q, o, y + v) for q in (-0.075, 0.075) for o, v in ((-h - 0.3, -0.05), (-h + 0.6, 0.012), (-h - 0.3, 0.15), (-h + 0.6, 0.17))]), "opening", piece)

    def rail(self, piece, lo, hi, r):
        y, h = self.leg.walk, self.half
        n = max(1, int(round((hi - lo - 0.3) / r.uniform(1.65, 2.1))))
        posts = [lo + 0.15 + (hi - lo - 0.3) * (i + (r.uniform(-0.12, 0.12) if 0 < i < n else 0)) / n for i in range(n + 1)]
        tall = [r.uniform(0.98, 1.08) for _ in posts]
        lean = [r.uniform(-0.03, 0.04) for _ in posts]
        wood = []
        for s, t, e in zip(posts, tall, lean):
            wood.append(hull([self.place(s + a, -h + 0.13 + d + e * k, y + v) for k, v in ((0, -0.25), (1, t)) for a in (-0.055, 0.055) for d in (-0.055, 0.055)]))
        for i, (a, b) in enumerate(zip(posts, posts[1:])):
            if n > 3 and r.random() < 0.16:
                continue
            for v in (0.1, 0.55) if r.random() < 0.6 else (0.1,):
                p0, p1 = -h + 0.13 + lean[i] * 0.9, -h + 0.13 + lean[i + 1] * 0.9
                wood.append(hull([self.place(s, o + d, y + t - v + e) for s, o, t in ((a - 0.09, p0, tall[i]), (b + 0.09, p1, tall[i + 1])) for d in (0.03, 0.095) for e in (-0.045, 0.045)]))
        self.w.add(many(wood), "timber", piece)

    def mount(self, s):
        leg, y, h, r = self.leg, self.leg.walk, self.half, self.r
        low = min(float(self.w.ground(*leg.at(s + e, -h - 1.1))) for e in (-0.6, 0, 0.6))
        n = max(1, int(math.ceil((y - low) / 0.2)) - 1)
        for i in range(1, n + 1):
            a, b = s - 0.8 - r.uniform(0, 0.08) * i, s + 0.75 + r.uniform(0, 0.08) * i
            top = y - (y - low) * i / (n + 1) - r.uniform(0, 0.012)
            self.w.add(hull([self.place(q, o, v) for q in (a, b) for o in (-h + 0.15, -h - 0.33 * i - r.uniform(0, 0.03)) for v in (low - 0.7, top)]), "step", f"wall/{leg.wall}/{leg.index}/stair")
        self.w.place("stair", f"wall {leg.wall}/{leg.index} mounting steps", self.place(s, -h - 0.33 * n, low), leg.out, (1.5, y - low))

    def hole(self, parts):
        w, leg, y, h, r = self.w, self.leg, self.leg.walk, self.half, self.r
        mid = self.fallen[0] + 0.3
        piece = next(n for a, b, n in parts if a <= mid <= b)
        bits = []
        for s0, s1, o, low in ((-1.15, 1.0, -0.12, 0.75), (-1.55, 0.2, -0.45, 1.25), (0.1, 1.5, -0.62, 0.95), (-0.7, 0.9, -0.75, 1.7)):
            bits.append(hull([self.place(mid + s + r.uniform(-0.06, 0.06), q + r.uniform(-0.05, 0.05), v) for s, q, v in ((s0, -h - 0.9, y - low), (s1, -h - 0.9, y - low * 0.8), (s0 + 0.25, o - 0.1, y - low * 0.7), (s1 - 0.2, o - 0.12, y - low * 0.55), (s0 - 0.15, -h - 0.9, y + 0.4), (s1 + 0.2, -h - 0.9, y + 0.4), (s0, o, y + 0.4), (s1, o, y + 0.4))]))
        planks = []
        for o in (-h + 0.12, -h + 0.75, -h + 1.3):
            planks.append(hull([self.place(mid + s, o + e, y + v) for s in (-2.1, 2.05) for e in (-0.07, 0.07) for v in (-0.2, -0.03)]))
        s, odd = -2.0, False
        while s < 1.95:
            e = s + r.uniform(0.22, 0.3)
            odd = not odd
            t = r.uniform(-0.02, 0.02)
            planks.append(hull([self.place(mid + q + t * z, o, y + v) for q in (s - 0.02, e + 0.02) for o, z in ((-h - 0.02 + r.uniform(-0.12, 0.05), -1), (-h + 1.62 + r.uniform(-0.08, 0.06), 1)) for v in (-0.05, 0.05 if odd else 0.022)]))
            s = e
        deck = many(planks)
        w.add(deck, "timber", piece)
        w.cut(many(bits) - deck, dict(side="rubble", top="rubble", bottom="rubble"), piece, "built")
        w.place("walk", "patched walk", self.place(mid, -h + 0.8, y + 0.02), leg.along, (1.6, 2.2))

    def breast(self, piece, a, b, cols, inner, out):
        w, y, r, m = self.w, self.leg.walk, self.r, self.mood
        sill = m["sill"]
        spans = [(a, b)]
        if self.fallen:
            c, wide = self.fallen[0], self.fallen[1]
            lo, hi = max(a, c - wide), min(b, c + wide)
            if hi - lo > 0.5:
                spans = [(p, q) for p, q in ((a, lo), (hi, b)) if q - p > 0.3]
                rows = self.c.columns(lo, hi, r, 0.5)
                rings, flat = [], []
                for s in rows:
                    t = 1.22 + 0.16 * hum(s * 1.3, 61) + 0.08 * hum(s * 3.1, 62)
                    e = 0.03 * hum(s * 2.2, 63)
                    poly = [(inner + 0.06, y - 0.1), (out - 0.07 + e, y - 0.1), (out - 0.09 + e, y + t - 0.12), ((inner + out) / 2, y + t + 0.03), (inner + 0.08, y + t - 0.08)]
                    flat.append(poly)
                    rings.append([self.place(s, o, v) for o, v in poly])
                w.add(sweep(rings, flat), dict(side="rubble", top="rubble"), piece)
                self.lines.append((lo, hi, 1.25))
        for lo, hi in spans:
            self.lines.append((lo, hi, sill))
            inside = [lo] + [c for c in cols if lo + 0.2 < c < hi - 0.2] + [hi]
            w.add(self.strip(inside, [(inner, y - 0.1), (out, y - 0.1), (out, y + sill - 0.08), (inner, y + sill)], 0.018), dict(side="wall_face", top="dressed"), piece)
            for end in (0, 1):
                q = self.rises(end) if not self.terrace or True else None
                if q and q[0] > 0.38:
                    if end:
                        hi = min(hi, self.leg.length - q[4] - 0.05)
                    else:
                        lo = max(lo, q[4] + 0.05)
                    if (abs(b - self.leg.length) < 0.5 if end else a < 0.5):
                        self.shield(end, piece, inner, out)
            if hi - lo > 0.05:
                self.teeth(piece, lo, hi, inner, out, y + sill, m)

    def teeth(self, piece, a, b, inner, out, base, m):
        w, r, y, leg_out = self.w, self.r, self.leg.walk, self.leg.out
        n, before = 0, sum(q.length for q in legs(self.leg.wall)[:self.leg.index])
        hoarded = HOARDS.get((self.leg.wall, self.leg.index))
        cells = [(u - before, v - before) for u, v in self.fence()]
        for i_, (u, v) in enumerate(cells):
            s, end = max(u, a), min(v, b)
            if end - s < 0.05:
                continue
            split = u < a - 0.02 or v > b + 0.02
            gap = cells[i_ + 1][0] - v if i_ + 1 < len(cells) else 9.0
            mended = self.repair and self.repair[0] < (u + v) / 2 < self.repair[1]
            if 0.05 < gap < 1.0 and v > a and v + gap < b:
                q = v + gap / 2
                mend = self.repair and self.repair[0] < q < self.repair[1]
                t = self.repair[2] if mend else base - y + self.sills.uniform(0.02, 1.095 - base + y)
                tilt = 0.0 if mend else self.sills.uniform(-0.012, 0.0)
                w.add(hull([self.place(p, o, y + h_) for p, k in ((v - 0.03, 0), (v + gap + 0.03, 1)) for o, h_ in ((inner + 0.012, base - y - 0.12), (out - 0.012, base - y - 0.12), (out - 0.012, t - 0.05 + tilt * k), (inner + 0.012, t + tilt * k))]), dict(side="wall_face", top="dressed"), piece)
                self.stood.append((v, v + gap, t, False, 0.0))
            fate = r.random()
            guard = any(c - 4.0 - e < end and s < c + 4.0 + e for c, e in self.slots)
            for c, e in self.slots:
                for g0, g1 in ((u, v) for u, v in ((end, end + gap), (a, s) if i_ == 0 or cells[i_ - 1][1] < a else (0, 0)) if v - u > 0.05):
                    g0, g1 = max(g0, a), min(g1, b)
                    if g1 - g0 > 0.05 and g0 < c + 4.0 + e and g1 > c - 4.0 - e and not g0 < c < g1:
                        t = 1.34 + r.uniform(0.0, 0.05)
                        w.add(self.strip([g0 - 0.02, g1 + 0.02], [(inner + 0.03, base - 0.12), (out - 0.03, base - 0.12), (out - 0.04, y + t), (inner + 0.04, y + t + 0.03)]), dict(side="rubble", top="wall_top"), piece)
                        self.stood.append((g0, g1, t + 0.03, False, 0.0))
            covered = hoarded and hoarded[0] * self.leg.length - 0.8 < s < hoarded[1] * self.leg.length + 0.3
            tall = r.uniform(*m["tall"])
            if mended:
                tall = 1.16
            beside = split or self.ladders(s) or self.ladders(end) or any(c - 4.2 < (s + end) / 2 < c + 4.2 for c in self.boxes) or guard
            if guard:
                tall = max(tall, 0.8)
            if any(4.7 < c - (s + end) / 2 < 7.0 for c, _ in self.slots) and not covered and not self.ladders(s) and not self.ladders(end):
                fate = 0.0
            whole = fate > m["gone"] or covered or beside or mended
            if whole:
                self.stood.append((s, end, base + tall - y, True, 0.0))
                worn = fate < m["gone"] + m["worn"] and not covered and not guard and not mended
                w.add(wear.worn(self.tooth(s, end, base - 0.12, inner, out, tall + 0.12, "step" if mended else m["cope"], worn), f"merlon {piece} {n}", leg_out, 0.0, 0.0, (0.004, 0.012) if split else (0.02, 0.08), 0.0), dict(side="wall_face", top="wall_top"), piece)
                if m["cope"] == "slab" and not worn and not mended:
                    t = base + tall - 0.03
                    w.add(wear.worn(hull([self.place(s_ + r.uniform(-0.015, 0.015), o, v + r.uniform(-0.01, 0.01)) for s_ in (s - 0.004, end + 0.004) for o, v in ((inner - 0.05, t), (inner - 0.05, t + 0.12), (out + 0.05, t), (out + 0.05, t + 0.07), ((inner + out) / 2, t + 0.15))]), f"cope {piece} {n}", leg_out, 0.0, 0.0, (0.01, 0.035)), "dressed", piece)
                if end - s > 1.1 and not worn and (0.9 if self.age is AGES["new"] else 1.9) < (s + end) / 2 < self.leg.length - (0.9 if self.age is AGES["new"] else 1.9) and r.random() < m["slit"] and tall > 0.6 and not within(self.leg.at((s + end) / 2, inner), 0.3) and not masked(self.leg.wall, self.leg.at((s + end) / 2, out), 0.4):
                    self.eye(piece, (s + end) / 2 + r.uniform(-0.14, 0.14), inner, out, base + tall - 0.45 - y, n)
            else:
                h = [r.uniform(0.42, 0.78) for _ in range(4)]
                self.stood.append((s, end, base - y + 0.02 + max(h), True, 0.0))
                pts = [self.place(p, o, base - 0.12) for p in (s, end) for o in (inner, out)] + [self.place(p, o, base + 0.02 + h[i]) for i, (p, o) in enumerate(((s, inner), (s, out), (end, inner), (end, out)))]
                w.add(hull(pts), dict(side="rubble", top="rubble"), piece)
            if not split and m.get("holes") and end - s > 0.9 and (n + 1) % 2 and end + 0.4 < b and not covered and not within(self.leg.at(end, inner), 0.3) and not masked(self.leg.wall, self.leg.at(end, out), 0.6):
                q = lambda p, o, v: self.place(end - 0.42 + p, o, y + v)
                w.cut(hull([q(p, o, v) for p in (-0.09, 0.09) for o in (out - self.thick - 0.1, out + 0.3) for v in (0.29, 0.49)]), OPEN, piece)
            if not split and m.get("shutters") and whole and end + gap < b - 0.3 and not covered and not within(self.leg.at(end + gap / 2, out), 0.5):
                for p in (end, end + gap):
                    w.cut(hull([self.place(p + e, o, base + v) for e in (-0.055, 0.055) for o in (out - 0.2, out - 0.12) for v in (0.5, 0.58)]), OPEN, piece)
            n += 1

    def tooth(self, a, b, y, inner, out, tall, cope, worn):
        r = self.r
        jag = self.age["jag"]
        lean = r.uniform(-0.025, 0.025) * jag
        top = y + tall
        if cope == "step":
            u, v = a + 0.02, b - 0.02
            deep = out - inner
            return many([hull([self.place(s, o, h) for s in (u + e, v - e) for o in (inner + deep * p, out - 0.05 - deep * q) for h in (y, top - d)]) for e, p, q, d in ((0.0, 0.0, 0.0, 0.36), (0.0, 0.0, 0.3, 0.18), (0.0, 0.0, 0.6, 0.0))])
        crown = {"saddle": [(0.0, -0.2), (0.45, 0.0), (1.0, -0.24)], "shed": [(0.0, 0.0), (0.12, 0.0), (1.0, -0.26)], "round": [(0.0, -0.16), (0.3, -0.02), (0.7, -0.03), (1.0, -0.18)], "slab": [(0.0, 0.0), (0.5, 0.0), (1.0, 0.0)]}[cope]
        pts = [self.place(s + r.uniform(-0.015, 0.015), o, y) for s in (a, b) for o in (inner, out)]
        drop = [r.uniform(0.12, 0.42) * worn * (r.random() < 0.7), r.uniform(0.12, 0.42) * worn * (r.random() < 0.7)]
        for i, (s, e) in enumerate(((a, 1), (b, -1))):
            for k, v in crown:
                o = inner + (out - inner) * k + lean * (0.6 + 0.4 * k)
                pts.append(self.place(s + e * r.uniform(0.0, 0.035), o, top + v - drop[i] + r.uniform(-0.045, 0.035) * min(jag, 1.6)))
                if drop[i]:
                    pts.append(self.place(s + e * drop[i] * r.uniform(1.0, 2.2), o, top + v + r.uniform(-0.03, 0.02)))
        return hull(pts)

    def eye(self, piece, c, inner, out, high, n):
        w, y = self.w, self.leg.walk
        q = lambda p, o, v: self.place(c + p, o, y + v)
        high = max(1.25, high)
        r = self.r
        a, b, low = 0.039 + 0.55 * (r.uniform(0.03, 0.05) - 0.03), r.uniform(0.3, 0.4), r.uniform(0.38, 0.68)
        high -= r.uniform(0.0, 0.16)
        m = q(0, out + 0.1, low)
        if sight(self.w.ground, (m[0], m[2]), self.leg.out, m[1], far=6.0) < 4.0:
            return
        w.cut(hull([q(p, out - 0.11, v) for p in (-a, a) for v in (low, high)] + [q(p, inner - 0.12, v) for p in (-b, b) for v in (low + 0.04, high + 0.08)]), OPEN, piece)
        w.cut(hull([q(p, o, v) for p in (-a, a) for o, v in ((out - 0.12, low), (out - 0.12, high), (out + 0.3, low - 0.14), (out + 0.3, high))]), OPEN, piece)
        w.place("slit", f"wall {self.leg.wall}/{self.leg.index} slit {piece.split('/')[-1]}{n}", q(0, out, low), self.leg.out, (2 * a, high - low))

    def spouts(self, piece, a, b, inner, out):
        w, y, r = self.w, self.leg.walk, self.r
        s = a + r.uniform(1.0, 2.6)
        i = 0
        while s < b - 0.6:
            span = HOARDS.get((self.leg.wall, self.leg.index))
            if span:
                lo, hi = span[0] * self.leg.length, span[1] * self.leg.length
                if lo - 0.5 < s < hi + 0.5:
                    m = GALLERY[(self.leg.wall, self.leg.index)]
                    s = min([(u + v) / 2 for u, v in zip(m, m[1:])], key=lambda v: abs(v - s))
            if within(self.leg.at(s, out), 0.3) or masked(self.leg.wall, self.leg.at(s, out), 0.5) or any(abs(s - c) < 1.45 for c in self.boxes + [q[0] for q in self.slots]):
                s += 1.3 if any(abs(s - c) < 1.45 for c in self.boxes + [q[0] for q in self.slots]) else r.uniform(3.6, 6.6)
                continue
            q = lambda p, o, v: self.place(s + p, o, y + v)
            spout(lambda m, k: w.add(m, k, piece), lambda m, k: w.cut(m, k, piece), lambda p, d, v: q(p, out + d, v - 0.03), self.thick, r, GUTTERS.get(self.leg.wall, "box"))
            w.place("spout", f"wall {self.leg.wall}/{self.leg.index} spout {piece.split('/')[-1]}{i}", q(0, inner, -0.05), self.leg.out, (0.15, 0.15))
            i += 1
            s += r.uniform(3.6, 6.6)

    def rises(self, end):
        leg, run = self.leg, self.run
        m, other = run.end if end else run.start
        k = leg.index + (1 if end else -1)
        if (leg.wall, k) == (plan.GATES[4]["wall"], plan.GATES[4]["leg"]):
            return None
        if other is None or other.walk <= leg.walk + 0.04 or tower_near(leg.b if end else leg.a):
            return None
        rise = other.walk - leg.walk
        n = max(1, int(math.ceil(rise / 0.19)))
        tread = TIGHT.get((leg.wall, leg.index), 0.29)
        rest = 1.15 if n > 14 and tread == 0.29 else 0.0
        return rise, n, tread, rest, n * tread + rest

    def shield(self, end, piece, inner, out):
        leg, r, y = self.leg, self.r, self.leg.walk
        rise, n, tread, rest, long = self.rises(end)
        at = lambda v: leg.length - v if end else v
        before = sum(q.length for q in legs(leg.wall)[:leg.index])
        lo, hi = sorted((at(0.0), at(long + 0.05)))
        teeth = [(max(lo, u - before), min(hi, v - before)) for u, v in self.fence() if u - before < hi - 0.05 and v - before > lo + 0.05]
        cuts = sorted({lo, hi} | {v for q in teeth for v in q})
        for s0, s1 in zip(cuts, cuts[1:]):
            if s1 - s0 < 0.02:
                continue
            solid = any(u - 0.01 < (s0 + s1) / 2 < v + 0.01 for u, v in teeth)
            v0 = max(0.0, min(leg.length - s1, leg.length - s0) if end else min(s0, s1))
            k = min(n, int(math.ceil(n * (1 - max(0.0, v0 - 0.02) / long))) + (1 if rest else 0))
            tread_ = y + rise * k / n
            sill = tread_ + r.uniform(0.96, 1.04)
            a, b = max(0.0, s0 - 0.02), min(leg.length, s1 + 0.02)
            self.w.add(hull([self.place(s, o, v) for s in (a, b) for o, v in ((inner, y - 0.1), (out, y - 0.1), (out, sill - 0.08), (inner, sill))]), dict(side="wall_face", top="dressed"), piece)
            self.stood.append((s0, s1, sill - y, False, tread_ - y))
            if solid:
                tall = r.uniform(0.92, 1.02)
                self.w.add(self.tooth(s0, s1, sill - 0.12, inner, out, tall + 0.12, self.mood["cope"], False), dict(side="wall_face", top="wall_top"), piece)
                self.stood.append((s0, s1, sill - y + tall, True, tread_ - y))
        if rise > 1.5:
            m = max(3, int(round(long / 0.9)))
            cuts = [long * i / m for i in range(m + 1)]
            for i, (v0, v1) in enumerate(zip(cuts, cuts[1:])):
                top = y + rise * (1 - v0 / long) + r.uniform(0.86, 0.95)
                s0, s1 = sorted((at(v0), at(v1)))
                self.w.add(hull([self.place(s, o, v) for s in (s0 - 0.01, s1 + 0.01) for o, v in ((-self.half - 0.03, y - 0.3), (-self.half + 0.31, y - 0.3), (-self.half - 0.02, top - 0.03), (-self.half + 0.3, top))]), dict(side="wall_face", top="wall_top"), piece)

    def climb(self, end):
        leg, run = self.leg, self.run
        m, other = run.end if end else run.start
        if not self.rises(end):
            return
        piece = [p for p in self.c.pieces(leg)]
        if not piece:
            return
        piece = piece[-1][2] if end else piece[0][2]
        rise = other.walk - leg.walk
        n = max(1, int(math.ceil(rise / 0.19)))
        inner, out = -self.half + 0.02, self.half + self.lip - self.thick + 0.04
        if rise < 0.125:
            a, b, c = (leg.length - 2.0, leg.length, 1) if end else (0.0, 2.0, 0)
            self.w.add(hull([self.place(s, o, leg.walk - 0.08) for s in (a, b) for o in (inner, out)] + [self.place(b if c else a, o, other.walk - v) for o, v in ((inner, 0.0), (0.0, 0.025), (out, 0.03))] + [self.place(a if c else b, o, leg.walk + 0.012) for o in (inner, out)]), "paving", piece)
            return
        tread = TIGHT.get((leg.wall, leg.index), 0.29)
        rest = 1.15 if n > 14 and tread == 0.29 else 0.0
        for k in range(n):
            reach = (n - k) * tread + self.r.uniform(-0.015, 0.015) + (rest if k < n // 2 else 0.0)
            a, b = (leg.length - reach, leg.length) if end else (0.0, reach)
            top = leg.walk + rise * (k + 1) / n - (0.0 if k == n - 1 else self.r.uniform(0, 0.012))
            nose = a if end else b
            pts = [self.place(s, o, leg.walk - 0.08) for s in (a, b) for o in (inner, out)]
            for o, dip in ((inner, 0.0), (-0.25 * self.half, 0.02), (out, 0.0)):
                for s in (a, b):
                    pts.append(self.place(s, o, top - (dip if s == nose else 0)))
            self.w.add(hull(pts), "step", piece)
        q = self.place(leg.length - n * tread - rest if end else n * tread + rest, -0.2, leg.walk)
        self.w.place("stair", f"wall {leg.wall}/{leg.index} walk steps {end}", q, leg.along if end else -leg.along, (out - inner, rise))


STAIRS_AT = [
    ((0, 22.18, 0.85), dict(way=-1, limit=6, wear=2.2)),
    ((1, -51.35, -22.9), dict(way=1, limit=25, bend=2, wide=1.32, rise=0.205, tread=0.268, head=0.95, wear=0.8)),
    ((2, -52.03, -58.85), dict(way=1, limit=22, fold=True, store="blocked", edge=(0.12, 0.2), wear=1.5)),
    ((2, -48.49, -82.72), dict(way=-1, limit=19, fold=True, store="arch", over=19.95)),
    ((3, -30.95, -99.21), dict(way=1, store="pair", edge=(0.3, 0.5), flare=2)),
    ((3, 23.7, -100.53), dict(way=-1, limit=22, store="hole", wear=2.0)),
    ((4, 49.84, -85.58), dict(way=1, store="blocked", wear=1.3)),
    ((4, 56.248, -62.9), dict(way=-1, limit=15, fold=True, store="arch", edge=(0.18, 0.34), wear=0.7, rise=0.214, head=1.0)),
    ((5, 48.54, -19.06), dict(way=1, flare=3, edge=(0.12, 0.26), wear=1.7)),
]
HOISTS = [(3, -23.62, -98.8), (4, 50.1, -79.4), (5, 50.98, -31.55)]


def pace(trail, start, sign, o, limit=24.0):
    grid = np.arange(0.0, limit, 0.05)
    pts = np.array([trail.at(start + sign * g, o) for g in grid])
    gone = np.r_[0.0, np.cumsum(np.hypot(*np.diff(pts, axis=0).T))]
    return lambda v: start + sign * (v if v <= 0 else float(np.interp(v, gone, grid)))


class Trail:
    def __init__(self, wall, index):
        self.legs, self.index = legs(wall), index
        self.leg = self.legs[index]

    def at(self, s, o=0.0):
        k, d = self.index, s
        while d < 0 and k > 0:
            k -= 1
            d += self.legs[k].length
        while d > self.legs[k].length and k < len(self.legs) - 1:
            d -= self.legs[k].length
            k += 1
        leg, soft = self.legs[k], 1.1
        out = leg.out
        if d < soft and k > 0:
            out = leg.out + (self.legs[k - 1].out - leg.out) * 0.5 * (1 - max(0.0, d) / soft)
        elif d > leg.length - soft and k < len(self.legs) - 1:
            out = leg.out + (self.legs[k + 1].out - leg.out) * 0.5 * (1 - max(0.0, leg.length - d) / soft)
        return leg.at(d) + out / np.hypot(*out) * o


def hoists(w):
    c = curtain()
    for wall, x, z in HOISTS:
        index, s = spot(wall, x, z)
        leg = legs(wall)[index]
        run, r = c.Run(leg, w), w.rng(f"hoist {wall} {index}")
        edge, y, piece = -leg.thick / 2, leg.walk - c.sag(leg, s), f"hoist/{wall}/{index}"
        half, turn = r.uniform(0.68, 0.74), r.uniform(-0.14, 0.14)
        q = lambda p, o, v: run.place(s + p, edge + o, y + v)
        block = lambda p0, p1, o0, o1, v0, v1: hull([q(p, o, v) for p in (p0, p1) for o in (o0, o1) for v in (v0, v1)])
        room = hull([q(p, o, v) for p in (-half, half) for o, v in ((-0.35, -0.05), (0.37, 0.004), (-0.35, 1.25), (0.37, 1.25))])
        high = r.uniform(2.2, 2.34)
        wood = []
        if wall == 3:
            for a in (-1, 1):
                p = a * (half + 0.1)
                wood.append(hull([q(p + e + a * 0.05 * k, 0.2 + d, v) for k, v in ((1, -0.3), (0, high)) for e in (-0.08, 0.08) for d in (-0.08, 0.08)]))
                wood.append(hull([q(p - a * 0.02 + e, 0.2 + d, high - 0.72 + v) for e in (-0.05, 0.05) for d in (-0.055, 0.055) for v in (0.0, 0.14)] + [q(p - a * 0.44 + e, 0.2 + d, high + 0.05 + v) for e in (-0.06, 0.06) for d in (-0.055, 0.055) for v in (0.0, 0.06)]))
            wood.append(block(-half - 0.34, half + 0.27, 0.11, 0.29, high - 0.03, high + 0.17))
            arm = lambda p, o0, o1, v0, v1, rise: hull([q(turn * (0.2 - o) + e, o, high + rise * (0.2 - o) + v) for e in (-p, p) for o in (o0, o1) for v in (v0, v1)])
            wood.append(arm(0.085, -1.42, 1.3, 0.13, 0.33, 0.06))
            wood.append(hull([q(turn * -1.0 + e, 1.2 + d, v) for e in (-0.065, 0.065) for d in (-0.065, 0.065) for v in (-0.2, high + 0.16)]))
            wood.append(arm(0.06, -1.36, -0.98, 0.3, 0.42, 0.06))
            wood.append(hull([q(turn * 1.4 + e, -1.2 + d, high + v) for e in (-0.1, 0.1) for d in (-0.06, 0.06) for v in (-0.12, 0.25)]))
            wood.append(hull([q(turn * 1.4 + e, -1.2 + 0.15 * math.cos(TAU * k / 12), high - 0.09 + 0.15 * math.sin(TAU * k / 12)) for e in (-0.045, 0.045) for k in range(12)]))
        elif wall == 4:
            foot = -half + 0.02
            wood.append(hull([q(foot + e, 0.22 + d, v) for v in (-0.3, high + 0.35) for e in (-0.095, 0.095) for d in (-0.095, 0.095)]))
            wood.append(hull([q(foot + e, o + d, v) for o, v in ((0.24, high - 1.15), (1.15, -0.02)) for e in (-0.055, 0.055) for d in (-0.07, 0.07)]))
            tip = np.array([turn * 1.4, -1.2])
            way = tip - np.array([foot, 0.22])
            way = way / np.hypot(*way)
            side = np.array([-way[1], way[0]])
            pole = lambda s, e, v: q(foot + way[0] * s + side[0] * e, 0.22 + way[1] * s + side[1] * e, v)
            long = float(np.hypot(*(tip - np.array([foot, 0.22]))))
            wood.append(hull([pole(s, e, v) for s in (-0.42, long + 0.16) for e in (-0.065, 0.065) for v in (high - 0.02, high + 0.14)]))
            wood.append(hull([pole(s, e, v) for s, v in ((0.05, high - 0.82), (0.05, high - 0.66), (long * 0.62, high + 0.02), (long * 0.62 - 0.14, high + 0.02)) for e in (-0.05, 0.05)]))
            wood.append(hull([pole(long + 0.13 * math.cos(TAU * k / 10), e, high - 0.1 + 0.13 * math.sin(TAU * k / 10)) for e in (-0.04, 0.04) for k in range(10)]))
        else:
            for a in (-1, 1):
                b_ = a * (half - 0.02)
                for o in (0.18, 0.78):
                    wood.append(hull([q(b_ + e, 0.48 + (o - 0.48) * k + d, v) for k, v in ((1.0, -0.36), (0.25, 0.93)) for e in (-0.05, 0.05) for d in (-0.06, 0.06)]))
                wood.append(block(b_ - 0.06, b_ + 0.06, 0.24, 0.72, 0.2, 0.31))
                wood.append(hull([q(a * (half + 0.13) + e, 0.48 + d, v) for e, d, v in ((-0.035, 0.05, 0.82), (0.035, 0.05, 0.82), (-0.035, -0.05, 0.9), (0.035, -0.05, 0.9), (-0.035, 0.34 * a, 1.16), (0.035, 0.34 * a, 1.16), (-0.035, 0.34 * a + 0.07, 1.08), (0.035, 0.34 * a + 0.07, 1.08))]))
            wood.append(hull([q(e, 0.48 + 0.13 * math.cos(TAU * k / 10), 0.86 + 0.13 * math.sin(TAU * k / 10)) for e in (-half - 0.17, half + 0.17) for k in range(10)]))
            for e in (-0.2, 0.2):
                wood.append(hull([q(turn * 1.4 + e + d, o, v) for d in (-0.07, 0.07) for o, v0, v1 in ((-1.36, 0.0, 0.14), (0.3, -0.02, 0.13), (1.2, -0.3, 0.12)) for v in (v0, v1)]))
            wood.append(hull([q(turn * 1.4 + e, -1.2 + 0.14 * math.cos(TAU * k / 10), 0.13 + 0.14 * math.sin(TAU * k / 10)) for e in (-0.26, 0.26) for k in range(10)]))
            high = 0.2
        wood = many(wood)
        w.cut(room - wood, dict(side="wall_top", top="paving", bottom="wall_top"), piece)
        w.add(wood, "timber", piece)
        at = q(turn * 1.4, -1.2, 0)
        w.place("hoist", f"hoist {wall}/{index}", (at[0], y + high - 0.24, at[2]), -leg.out, (0.2, high))
        w.place("landing", f"hoist landing {wall}/{index}", (at[0], float(w.ground(at[0], at[2])), at[2]), -leg.out, (2.2, 2.2))


HEADS = {0: "slope", 1: "timber", 2: "wall", 3: "slope", 4: "wall", 5: "mixed", 6: "low", 7: "slope", 8: "timber"}


def guard_head(w, works, one, wall, index, spec, y1, rise, tread, lead, half, wide):
    n = next(i for i, ((k, x, z), _) in enumerate(STAIRS_AT) if (k, spot(k, x, z)[0]) == (wall, index))
    how, r = HEADS[n], w.rng(f"flight head {wall} {index}")
    stone = dict(side="wall_face", top="wall_top", bottom="wall_face")
    line = lambda v: y1 - max(0.0, v) / tread * rise
    edge = -half - wide
    down = int(r.integers(4, 7))
    solid = lambda v0, v1, o0, o1, low, h0, h1, slip=0.0: works.add(hull([one(v, edge - 0.045 * (y1 - h) if o < edge + 0.01 else o, h) for v, t in ((v0, h0), (v1, h1)) for o, s in ((o0, 0.0), (o1, slip)) for h in (line(max(v0, v1)) - low, t - s)]), stone)
    wood = lambda *q: works.add(hull([one(*v) for v in q]), "timber")
    if how in ("slope", "wall", "low", "mixed"):
        tall = {"slope": r.uniform(0.9, 1.0), "wall": r.uniform(0.92, 1.02), "low": 0.6, "mixed": r.uniform(0.95, 1.05)}[how]
        works.add(hull([one(v, edge - 0.045 * (y1 - h) if o < edge else o, h) for o in (edge - 0.05, -half + 0.05) for v, h in ((-lead + 0.04, y1 - 0.8), (-lead + 0.04, y1 + tall), (-lead - 0.27, y1 - 0.42), (-lead - 0.27, y1 + tall - 0.05))]), stone)
    if how == "slope":
        solid(-lead - 0.27, 0.05, edge - 0.05, edge + 0.24, 0.35, y1 + tall - 0.012, y1 + tall - 0.04, 0.04)
        end = down * tread
        solid(0.0, end, edge - 0.05, edge + 0.24, 0.35, y1 + tall - 0.04, line(end) + 0.6, 0.04)
        solid(end - 0.03, end + 0.3, edge - 0.07, edge + 0.26, 0.4, line(end) + 0.72, line(end) + 0.66, 0.0)
    elif how in ("wall", "low"):
        solid(-lead - 0.27, 0.12, edge - 0.05, edge + 0.24, 0.35, y1 + tall - 0.015, y1 + tall - 0.02)
        v, step = 0.1, 2 if how == "wall" else 3
        for i in range(2 if how == "low" else 3):
            e = v + step * tread
            t = line(e) + tall + r.uniform(0.02, 0.12) - 0.1 * i
            solid(v - 0.02, e, edge - 0.05, edge + 0.24 - 0.012 * i, 0.35, t, t - 0.02)
            v = e
        if how == "low":
            for v in (-lead - 0.1, -lead / 2, 0.0):
                wood(*[(v + a, edge + 0.1 + b, y1 + h) for a in (-0.05, 0.05) for b in (-0.05, 0.05) for h in (0.4, 1.06)])
            wood(*[(v, edge + 0.1 + b, y1 + h) for v in (-lead - 0.22, 0.12) for b in (-0.04, 0.04) for h in (0.95, 1.04)])
            wood(*[(-lead - 0.1 + a, o, y1 + h) for o in (edge + 0.02, -half + 0.02) for a in (-0.04, 0.04) for h in (0.94, 1.03)])
            wood(*[(-lead - 0.1 + a, -half - 0.12 + b, y1 + h) for a in (-0.05, 0.05) for b in (-0.05, 0.05) for h in (0.4, 1.05)])
    else:
        posts = [-lead + 0.07, 0.0, down * tread] if how == "timber" else [-lead + 0.2, -0.05, 3.1 * tread, 6.2 * tread]
        tops = []
        for v in posts:
            t = 1.0 + r.uniform(-0.05, 0.06)
            tops.append(line(v) + t)
            wood(*[(v + a, edge + 0.09 + b, line(v) + h) for a in (-0.055, 0.055) for b in (-0.055, 0.055) for h in (-0.42, t + 0.06)])
        for (a, h), (b, k) in zip(zip(posts, tops), zip(posts[1:], tops[1:])):
            for low in (0.0, 0.46):
                wood(*[(v, edge + o, t - low + e) for v, t in ((a - 0.1, h), (b + 0.1, k)) for o in (0.13, 0.19) for e in (-0.09, 0.0)])
        if how == "timber":
            v = -lead + 0.07
            wood(*[(v + a, -half - 0.1 + b, y1 + h) for a in (-0.05, 0.05) for b in (-0.05, 0.05) for h in (-0.42, 1.0)])
            for low in (0.0, 0.46):
                wood(*[(v + a, o, tops[0] - low + h) for o in (edge + 0.02, -half + 0.0) for a in (-0.085, -0.03) for h in (-0.1, -0.01)])


INLET = [(-48.4, -80.0, 18.4), (-46.9, -80.0, 18.39), (-43.0, -81.5, 18.2)]


def culvert(w, works, flight, plate, r):
    quad = [(-47.95, -78.95), (-44.5, -78.95), (-43.85, -82.75), (-47.2, -82.75)]
    base = min(w.ground(x, z) for x, z in quad + [(-41.5, -79.6)]) - 3.1
    works.add(hull([(x, plate, z) for x, z in quad] + [(x + (0.06 if x > -46 else 0), base, z + (0.06 if z > -80 else 0)) for x, z in quad]), dict(side="wall_face", top="paving", bottom="wall_face"))
    edge, mid = -44.62, -79.63
    count = 6
    while plate - (count + 1) * 0.2 > w.ground(edge + (count + 1) * 0.29, mid):
        count += 1
    foot = float(w.ground(edge + (count + 1) * 0.29, mid))
    works.add(flight(lambda v, o, y: (edge + v, y, mid + o), count, plate, 0.4, [(-0.68, 0.0, 0), (-0.36, 0.5, 0), (0.0, 1.0, 0), (0.36, 0.5, 0), (0.68, 0.0, 0)], (plate - foot) / (count + 1)), STAIRS)
    voids = []
    for (x0, z0, y0), (x1, z1, y1) in zip(INLET, INLET[1:]):
        d = np.array([x1 - x0, z1 - z0]) / math.hypot(x1 - x0, z1 - z0)
        side, ends = np.array([-d[1], d[0]]), []
        for x, z, y, e in ((x0, z0, y0, -0.16), (x1, z1, y1, 0.1)):
            ends += [(x + d[0] * e + side[0] * o, y + h, z + d[1] * e + side[1] * o) for o, h in ((-0.5, 0), (0.5, 0), (-0.5, 0.92), (0.5, 0.92), (-0.33, 1.13), (0.33, 1.13), (0.0, 1.2))]
        voids.append(hull(ends))
    void = many(voids)
    works.cut(void, dict(side="wall_face", top="wall_face", bottom="paving"))
    w.cut(void, dict(side="wall_face", top="wall_face", bottom="paving"), works.piece, "land")
    duct = hull([(x, y + h, -84.0 + o) for x, y in ((-48.3, 18.75), (-42.6, 18.77)) for h in (0, 0.4) for o in (-0.15, 0.15)])
    works.cut(duct, OPEN)
    w.cut(duct, OPEN, works.piece, "land")
    return edge + (count + 0.9) * 0.29, edge + count * 0.29, foot, mid, edge


def flights(w):
    c = curtain()
    for (wall, x, z), spec in STAIRS_AT:
        index, s0 = spot(wall, x, z)
        way, limit, fold, lead = spec["way"], spec.get("limit", 99), spec.get("fold"), spec.get("head", 1.3)
        leg = legs(wall)[index]
        run = c.Run(leg, w)
        half = leg.thick / 2
        r = w.rng(f"flight {wall} {index}")
        wide = spec.get("wide") or r.uniform(1.55, 1.75)
        piece = f"wall/{wall}/{index}/stair"
        works = Works(f"tower/{piece}")
        works.piece = piece
        end = s0 + way * lead
        trail = Trail(wall, index)
        rise, tread = spec.get("rise", 0.2), spec.get("tread", 0.285)
        y1 = leg.walk - max(c.sag(leg, s0), c.sag(leg, end)) + 0.02
        mid = -half - wide / 2
        ground = lambda s, o: w.ground(*trail.at(s, o))
        n, turn, bend = 0, 0, spec.get("bend")
        go = (lambda v: s0 - way * v) if bend else pace(trail, s0, -way, mid)
        if bend:
            below = legs(wall)[index - bend]
            gone = sum(q.length for q in legs(wall)[index - bend:index])
            start = below.length - 1.05
        while n < min(limit, 70) and y1 - (n + 1) * rise > ground(go((n + 1) * tread), mid) + 0.1:
            n += 1
        if fold and n >= limit:
            corner = go(n * tread)
            back = -half - wide * 1.5
            home = pace(trail, corner, way, back)
            while turn < 60 and y1 - (n + 1 + turn) * rise > spec.get("over", ground(home((turn + 1) * tread), back)) + 0.1:
                turn += 1
            foot = spec.get("over", ground(home((turn + 1) * tread), back))
            total = n + turn + 1
        elif bend and n >= limit:
            corner = s0 - way * n * tread
            while turn < 60 and y1 - (n + 1 + turn) * rise > w.ground(*below.at(start - (turn + 1) * tread, mid)) + 0.1:
                turn += 1
            foot = float(w.ground(*below.at(start - (turn + 1) * tread, mid)))
            total = n + turn + 1
        elif n >= limit:
            corner = go(n * tread + wide / 2)
            while turn < 60 and y1 - (n + 1 + turn) * rise > ground(corner, -half - wide - (turn + 1) * tread) + 0.1:
                turn += 1
            foot = ground(corner, -half - wide - (turn + 1) * tread)
            total = n + turn + 1
        else:
            foot = ground(go((n + 1) * tread), mid)
            total = n + 1
        rise = (y1 - foot) / total
        probe = [(s, -half - d) for s in np.linspace(min(end, go(n * tread + wide)) - 0.6, max(end, go(n * tread + wide)) + 0.6, 9) for d in (0.1, wide, wide + 0.9)]
        if bend:
            probe += [(v - gone, o) for v in np.linspace(start - (turn + 1) * tread - 0.6, start + 0.6, 7) for o in (-half - 0.1, -half - wide, -half - wide - 0.9)]
        elif turn and fold:
            probe += [(home(e), -half - wide - d) for e in np.linspace(-wide - 0.6, (turn + 1) * tread + 0.6, 9) for d in (0, wide, wide + 0.8)]
        elif turn:
            probe += [(corner + e, -half - wide - d) for e in (-1.2, 0, 1.2) for d in np.linspace(0, (turn + 1) * tread, 6)]
        base = min(ground(*q) for q in probe) - 3.1
        def flight(at, count, top, lead, sides, rise=rise):
            prof = [(count * tread, base)]
            for i in range(count, 0, -1):
                y = top - i * rise + (r.uniform(-0.011, 0.011) if i < count else 0.0)
                prof += [(i * tread, y), ((i - 1) * tread, y)]
            prof += [(0.0, top), (-lead, top), (-lead, base)]
            wear = [min(0.06, r.uniform(0.006, 0.03) * spec.get("wear", 1.0) * (1.5 if k > count * 0.65 else 1.0)) for k in range(count + 1)]
            rings, flat = [], []
            for o, d, lean in sides:
                ring, poly = [], []
                for i, (v, y) in enumerate(prof):
                    low = i in (0, len(prof) - 1)
                    nose = not low and i % 2 == 0 and i < len(prof) - 2
                    k = min(count, (i - 1) // 2)
                    drop = 0 if low or i >= len(prof) - 3 else wear[k] * d * (1.0 if nose else 0.35)
                    ring.append(at(v, o + lean * (top - y), y - drop))
                    poly.append((v, y - drop))
                rings.append(ring)
                flat.append(poly)
            blocks_ = []
            for a, b in zip(rings, rings[1:]):
                for i in range(1, len(prof) - 1, 2):
                    if i + 1 >= len(prof) or abs(prof[i][0] - prof[i + 1][0]) < 1e-6:
                        continue
                    pts = []
                    for ring, (o, d, lean) in zip((a, b), (sides[rings.index(a)], sides[rings.index(b)])):
                        pts += [ring[i], ring[i + 1]] + [at(prof[k][0], o + lean * (top - base), base) for k in (i, i + 1)]
                    blocks_.append(hull(pts))
            return many(blocks_)
        rows = [(-half + 0.3, 0.0, 0), (-half - 0.35, 0.3, 0), (-half - wide * 0.52, 1.0, 0), (-half - wide * 0.85, 0.4, 0), (-half - wide, 0.0, -0.045)]
        def one(v, o, y):
            q = trail.at(go(v), o)
            return (q[0], y, q[1])
        works.add(flight(one, n, y1, lead, rows), STAIRS)
        def slab(at, v, o0, o1):
            works.add(hull([at(v + e, o, h) for e in (-0.08, r.uniform(0.42, 0.55)) for o in (o0, o1) for h in (foot - 0.7, foot + 0.025)]), STAIRS)
        if not turn:
            slab(one, n * tread, -half - wide - 0.1, -half - 0.04)
        if turn:
            y2 = y1 - n * rise - rise
            y2 = y1 - n * rise
            far = go(n * tread - 0.05)
            pad = [(s, o) for s in (far, far - way * (wide + 0.05)) for o in (-half + 0.3, -half - wide * (2 if fold else 1))]
            lean = 0.045 * (y2 - base)
            low = [(s - way * (lean if s != far else 0), o - (lean if fold and o < -half else 0)) for s, o in pad]
            if bend:
                pad = [(s, o) for s in (far, start + 0.05 - gone) for o in (-half + 0.3, -half - wide)] + [(-gone + below.length, -half + 0.3)]
                low = [(s, o - (lean if o < -half else 0)) for s, o in pad]
            works.add(hull([(*trail.at(s, o)[:1], y2 - rise, trail.at(s, o)[1]) for s, o in pad] + [(trail.at(s, o)[0], base, trail.at(s, o)[1]) for s, o in low]), STAIRS)
            def two(v, o, y):
                q = below.at(start - v, mid + o) if bend else trail.at(home(v), back + o) if fold else trail.at(corner + o, -half - wide - v)
                return (q[0], y, q[1])
            works.add(flight(two, turn, y2 - rise, 0.4, [(-wide / 2, 0.0, -0.045), (-wide * 0.3, 0.5, 0), (0.0, 1.0, 0), (wide * 0.3, 0.5, 0), (wide / 2 + (0.3 if bend else 0.05 if fold else 0), 0.0, 0 if fold or bend else 0.045)]), STAIRS)
            if "over" in spec:
                down = culvert(w, works, flight, foot, r)
            else:
                slab(two, turn * tread, -wide / 2 - 0.1, wide / 2 + 0.06)
        guard_head(w, works, one, wall, index, spec, y1, rise, tread, lead, half, wide)
        if "edge" in spec:
            low, high = spec["edge"]
            def lip(at, v0, v1, top, edge):
                line = lambda v: top - v / tread * rise
                v, run_ = v0, []
                while v < v1 - 0.05:
                    gap = bool(run_) and not run_[-1][2] and r.random() < 0.4
                    e = min(v1, v + (r.uniform(0.5, 1.2) if gap else r.uniform(0.9, 2.1)))
                    e = v1 if v1 - e < 0.45 else e
                    run_.append((v, e, gap))
                    v = e
                for i, (v, e, gap) in enumerate(run_):
                    h = [r.uniform(0.06, 0.13) for _ in "ab"] if gap else [r.uniform(low, high)] * 2
                    open_ = [i == 0 or run_[i - 1][2], i == len(run_) - 1 or run_[i + 1][2]]
                    rake = [r.uniform(0.1, 0.3) if o and not gap else 0.0 for o in open_]
                    v, e = (v - 0.32, e + 0.32) if gap else (v - 0.02, e + 0.02)
                    foot_ = [(q, o, line(q) - 0.5) for q in (v, e) for o in (0, 1)] + [(q, o, line(q) + min(h) * 0.4) for q in (v, e) for o in (0, 1)]
                    head_ = [(q, o, line(q) + t - 0.02 * o) for q, t in ((v + rake[0], h[0]), (e - rake[1], h[1])) for o in (0, 1)]
                    works.add(hull([at(q, edge + 0.25 if o else edge - 0.045 * (top - y), y) for q, o, y in foot_ + head_]), dict(side="wall_face", top="dressed"))
            lip(one, 0.3, n * tread - 0.15, y1, -half - wide)
            if turn and fold:
                lip(two, 0.3, turn * tread - 0.15, y2 - rise, -wide / 2)
        for i in range(spec.get("flare", 0)):
            v, e = (n - i) * tread, 0.62 - 0.24 * i
            works.add(hull([one(q, o, h) for q, k in ((v + 0.02 + 0.3 * e, 0.55), (v - tread - 0.2, 1.0)) for o in (-half - 0.3, -half - wide - e * k) for h in (foot - 0.7, y1 - (n - i) * rise + rise * 0.0 - 0.012)]), STAIRS)
        store = spec.get("store")
        if store and y1 - foot > 3.5:
            m = corner - way * (wide / 2 + 0.05) if fold and turn else s0 - way * 0.1
            deep = wide * (2 if fold and turn else 1)
            g = max(ground(m + way * d, -half - deep - 0.4) for d in (-0.8, 0, 0.8))
            f = Frame(trail.at(m, -half), -leg.out)
            size = {"arch": (1.1, 2.0) if wall == 2 else (1.24, 1.72), "pair": (1.55, 2.1), "blocked": (1.3, 1.95), "hole": (0.44, 0.5)}[store]
            tall = min(size[1], (y2 - rise if fold and turn else y1) - g - 0.9)
            face = deep + 0.045 * ((y2 - rise if fold and turn else y1) - g - tall)
            if store == "hole":
                works.cut(f.box(-0.22, 0.22, deep - 1.3, deep + 2, g + 0.12, g + 0.12 + tall), OPEN)
            elif store == "blocked":
                works.cut(f.arch(size[0], tall, face - 0.1, deep + 2, g - 0.3, rise=0.42 if wall == 2 else 0.2), "rubble")
            else:
                works.cut(f.arch(size[0], tall, 0.28, deep + 2, g + 0.02, rise=0.5 if wall == 2 else 0.24 if store == "arch" else size[0] / 2), HOLLOW)
                w.place("niche", f"store under stair {wall}/{index}", f.p(0, wide / 2, g), f.f, (size[0], tall))
            if store == "pair":
                v = n * tread * 0.42
                q = trail.at(go(v), -half)
                g2 = max(ground(go(v) + d, -half - deep - 0.4) for d in (-0.6, 0, 0.6))
                h2 = min(1.9, y1 - (v + 0.85) / tread * rise - g2 - 0.45)
                if h2 > 0.8:
                    f2 = Frame(q, -leg.out)
                    works.cut(f2.arch(1.15, h2, 0.45, deep + 2, g2 + 0.02, rise=0.5), HOLLOW)
        w.add(works.done(), owners=works.owners, piece=piece)
        a, b = sorted((s0 + way * 0.02, end + way * 0.02))
        w.cut(hull([run.place(s, o, leg.walk + v) for s in (a, b) for o in (-half - 0.6, -half + 0.37) for v in (0.0, 1.25)]), dict(side="wall_top", top="paving", bottom="wall_top"), piece)
        if turn and fold:
            q, face = trail.at(home((turn + 1) * tread), back), -leg.along * way
            line = [(home((turn + 0.9) * tread), back, foot), (home(turn * tread), back, foot), (corner, back, y2 - rise), (corner - way * wide / 2, back, y2 - rise), (corner - way * wide / 2, mid, y2 - rise), (corner, mid, y2)]
        elif bend:
            q, face = below.at(start - (turn + 1) * tread, mid), below.along
            line = [(start - (turn + 0.9) * tread - gone, mid, foot), (start - turn * tread - gone, mid, foot), (start - gone, mid, y2 - rise), (corner, mid, y2 - rise + 0.01), (corner + way * 0.02, mid, y2)]
        elif turn:
            q, face = trail.at(corner, -half - wide - (turn + 1) * tread), leg.out
            line = [(corner, -half - wide - (turn + 0.9) * tread, foot), (corner, -half - wide - turn * tread, foot), (corner, -half - wide, y2 - rise), (corner, mid, y2 - rise), (go(n * tread), mid, y2)]
        else:
            q, face = trail.at(go((n + 1) * tread), mid), leg.along * way
            line = [(go((n + 1) * tread), mid, foot)]
        line += [(s0, mid, y1), (s0 + way * lead * 0.52, mid, y1), (s0 + way * lead * 0.52, 0, leg.walk)]
        full = [line[0]]
        for a, b in zip(line, line[1:]):
            m = max(1, int(abs(b[0] - a[0]) / 0.9)) if a[1] == b[1] and abs(b[2] - a[2]) > 0.5 and not bend else 1
            if m > 1:
                cuts = np.linspace(a[0], b[0], m + 1)
                walked = np.r_[0.0, np.cumsum([math.dist(trail.at(p, a[1]), trail.at(q_, a[1])) for p, q_ in zip(cuts, cuts[1:])])]
                full += [(v, a[1], a[2] + (b[2] - a[2]) * e / walked[-1]) for v, e in zip(cuts[1:-1], walked[1:-1])]
            full.append(b)
        line = full
        if "over" in spec:
            q, face, plate, foot = (down[0] + 0.03, down[3]), np.array([-1.0, 0.0]), foot, down[2]
        w.place("stair", f"ward to wall {wall}/{index}", (q[0], foot, q[1]), face, (wide, y1 - foot))
        way_ = [(trail.at(s, o)[0], y, trail.at(s, o)[1]) for s, o, y in line]
        if "over" in spec:
            way_ = [(down[0], foot, down[3]), (down[1], foot, down[3]), (down[4], plate, down[3]), (down[4] - 0.75, plate, down[3])] + way_
        if turn and bend:
            for i, v in enumerate((turn + 0.9, turn, 0)):
                e = below.at(start - v * tread, mid)
                way_[i] = (e[0], way_[i][1], e[1])
        swept(w, f"ward to wall {wall}/{index}", way_, wide - 0.5, 2.15, 0.09)


def postern(w):
    c, g = curtain(), plan.GATES[3]
    wall, index = g["wall"], g["leg"]
    row, trail, r = legs(wall), Trail(wall, index), w.rng("flight drop box")
    leg, over = row[index], row[index + 1]
    half, wide = leg.thick / 2, 1.02
    box = next(q for q in c.FEATURES if q["kind"] == "box" and q["wall"] == wall)
    mid, y0 = float((np.array(box["at"], float) - leg.a) @ leg.along), box["sill"] + plan.LIFT
    piece = f"wall/{wall}/{index + 1}/stair"
    first = mid + 0.62
    n = int(round((over.walk - y0) / 0.212))
    tread = 0.245
    head = first + (n - 1) * tread
    run = c.Run(over, w)
    y1 = over.walk - c.sag(over, head + 0.5 - leg.length) + 0.02
    rise = (y1 - y0) / n
    def at(v, o, y):
        q = trail.at(v, -half - o)
        return (q[0], y, q[1])
    block = lambda v0, v1, o1, low, y, dip, tip: hull([at(v, o, y - (dip if o == 0.5 else 0)) for v in (v0, v1) for o in (-0.4, 0.5, o1)] + [at(v, o, y - d) for v in (v0, v1) for o, d in ((-0.4, low), (0.1, low), (o1 - 0.05, tip))])
    stones = []
    for i in range(1, n):
        v = first + (i - 1) * tread
        long = wide + r.uniform(-0.05, 0.05)
        stones.append(block(v + r.uniform(-0.008, 0.008), v + tread + 0.075, long, rise + r.uniform(0.11, 0.15), y0 + i * rise - r.uniform(0.0, 0.01), r.uniform(0.008, 0.028), rise + r.uniform(0.05, 0.08)))
    def corbel(v, y, out):
        a = r.uniform(0.13, 0.16)
        for d0, d1, e in ((0.3, 0.62, out * 0.55), (0.02, 0.34, out)):
            stones.append(hull([at(v + k, o, y - h) for k in (-a, a) for o, h in ((-0.45, d0), (e, d0), (e, d1 - 0.16), (e - 0.2, d1), (-0.45, d1))]))
    stones.append(block(mid - 0.78, first + 0.07, 1.2, 0.27, y0 - 0.005, 0.012, 0.23))
    for v in (mid - 0.55, mid + 0.42):
        corbel(v, y0 - 0.25, 0.86)
    end = head + 0.98
    stones.append(block(head, end, wide + 0.04, 0.29, y1, 0.012, 0.25))
    for v in (head + 0.24, end - 0.22):
        corbel(v, y1 - 0.27, 0.74)
    for k in range(4, n - 2, 5):
        v = first + (k - 0.5) * tread
        corbel(v + 0.03, y0 + k * rise - rise - 0.09, 0.6)
    w.add(many(stones), STAIRS, piece)
    a, b = head + 0.04 - leg.length, end - 0.04 - leg.length
    w.cut(hull([run.place(s, o, over.walk + v) for s in (a, b) for o in (-half - 0.6, -half + 0.37) for v in (0.0, 1.25)]), dict(side="wall_top", top="paving", bottom="wall_top"), piece)
    m = (head + end) / 2
    line = [at(mid, 0.5, y0), at(first, 0.5, y0), at(head, 0.5, y1), at(m, 0.5, y1), at(m, -half, over.walk)]
    w.place("stair", "wall walk to drop box", at(first, 0.5, y0), leg.along, (wide, y1 - y0))
    w.place("landing", "drop box landing", at(mid, 0.55, y0), -leg.out, (1.3, 1.1))
    swept(w, "wall walk to drop box", line, 0.7, 2.1, 0.09)


def build(w):
    only = os.environ.get("FORM_TOWERS")
    chosen = [int(v) for v in only.split(",")] if only else list(plan.TOWERS)
    for number in chosen:
        t = time.time()
        s = Tower(w, number).build()
        if os.environ.get("FORM_TALK"):
            print("tower", number, plan.TOWERS[number]["name"], s.num_tri(), s.status().name, "bodies", len(s.decompose()), "%.1f s" % (time.time() - t))
    if os.environ.get("FORM_WALKS") == "0":
        return
    for wall in plan.WALLS:
        for leg in legs(wall):
            if (wall, leg.index) not in curtain().GATE_LEGS:
                Walk(w, leg).build()
    wells = many(list(w.__dict__.get("wells", {}).values()))
    for i in w.items:
        if i["op"] == "add" and i["piece"].startswith("wall/") and i["part"] == "towers" and not wells.is_empty() and not i.get("owners"):
            if not (i["solid"] ^ wells).is_empty():
                i["solid"] = i["solid"] - wells
    w.items = [i for i in w.items if not i["solid"].is_empty()]
    hoists(w)
    if any(q["kind"] == "box" for q in curtain().FEATURES):
        postern(w)
    g = plan.GATES[0]
    leg = legs(g["wall"])[g["leg"]]
    door = [np.array(g["at"], float) + leg.along * 5.76 + leg.out * o for o in (-1.7, -0.2)]
    w.clear("West gate turret to wall walk", [(q[0], leg.walk, q[1]) for q in door], 1.0, 2.1, 0.03, piece="wall/0/1/0")
    flights(w)

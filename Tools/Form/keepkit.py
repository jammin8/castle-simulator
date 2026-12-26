from world import *
from manifold3d import Mesh64

W, E, S, N = -18.0, 19.0, -59.5, -82.6
COURT = 17.0
LIFT = plan.GATES[8]["sill"] - COURT
UPPER = 21.6
FLOORS = [17.0, 22.2, 27.4, 32.9, 37.6, 43.0]
TREADS = [0.2, 0.2, 5.5 / 26, 4.7 / 26, 5.4 / 26]
STAIR = (7.15, -71.95)
STONE = dict(side="wall_face", top="paving", bottom="rubble")
MASS = dict(side="wall_face", top="wall_top", bottom="rubble")
DRESS = "dressed"
WOOD = "timber"
BOARD = dict(side="timber", top="timber")
SKEW = 0.5


def body(points, faces):
    p, f = np.asarray(points, float), np.asarray(faces, np.uint64)
    m = Manifold(Mesh64(p, f))
    return Manifold(Mesh64(p, f[:, ::-1].copy())) if m.volume() < 0 else m


def cube(x0, x1, y0, y1, z0, z1):
    return Manifold.cube((abs(x1 - x0), y1 - y0, abs(z1 - z0))).translate((min(x0, x1), y0, min(z0, z1)))


def union(items):
    items = [i for i in items if i is not None]
    return Manifold.batch_boolean(items, m3.OpType.Add) if items else Manifold()


def fan(poly):
    q = np.asarray(poly, float)
    n = len(q)
    if np.sum(q[:, 0] * np.roll(q[:, 1], -1) - np.roll(q[:, 0], -1) * q[:, 1]) >= 0:
        return [tuple(int(v) for v in t) for t in m3.triangulate([q])]
    return [(n - 1 - int(a), n - 1 - int(c), n - 1 - int(b)) for a, b, c in m3.triangulate([q[::-1]])]


def skin(rings, flat):
    n, count, p, f = len(rings[0]), len(rings), [q for r in rings for q in r], []
    for k in range(count - 1):
        for i in range(n):
            a, b = k * n + i, k * n + (i + 1) % n
            f += [(a, b, b + n), (a, b + n, a + n)] if (i + k) % 2 else [(a, b, a + n), (b, b + n, a + n)]
    top = (count - 1) * n
    f += [(a, c, b) for a, b, c in fan(flat)] + [(top + a, top + b, top + c) for a, b, c in fan(flat)]
    return body(p, f)


def unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


class Frame:
    def __init__(self, x, y, z, face):
        self.o, f = np.array([x, y, z], float), unit((face[0], 0, face[1]))
        self.f, self.r, self.u = f, np.array([f[2], 0, -f[0]]), np.array([0, 1.0, 0])

    def __call__(self, u, v, d):
        return tuple(self.o + self.r * u + self.u * v + self.f * d)

    def ring(self, shape, d):
        return [self(u, v, d) for u, v in shape]

    def box(self, u0, u1, v0, v1, d0, d1):
        return tube(self, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], d0, d1)

    def moved(self, u=0, v=0, d=0):
        g = Frame(0, 0, 0, (self.f[0], self.f[2]))
        g.o = np.array(self(u, v, d))
        return g


def tube(frame, shape, d0, d1, other=None):
    return skin([frame.ring(shape, d0), frame.ring(other or shape, d1)], shape)


def head(width, height, kind="round", n=5, base=0.0):
    a = width / 2
    if kind == "flat":
        return [(-a, base), (a, base), (a, height), (-a, height)]
    rise = dict(round=a, seg=0.36 * a, point=1.35 * a, drop=1.12 * a, low=0.62 * a)[kind]
    y = height - rise
    if kind in ("point", "drop"):
        big = (a * a + rise * rise) / (2 * a)
        end = math.acos((big - a) / big)
        right = [(a - big + big * math.cos(end * k / n), y + big * math.sin(end * k / n)) for k in range(n)]
        return [(-a, base), (a, base)] + right + [(0, height)] + [(-u, v) for u, v in right[::-1]]
    big = (a * a + rise * rise) / (2 * rise)
    start = math.asin(min(1, a / big))
    arc = [(big * math.sin(start - 2 * start * k / (2 * n)), y - big + rise + big * math.cos(start - 2 * start * k / (2 * n))) for k in range(2 * n + 1)]
    return [(-a, base), (a, base)] + arc


def beam(a, b, wide, deep, up=(0, 1, 0), bow=0.0, parts=1, chamfer=0.0, taper=1.0):
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = unit(b - a)
    side = unit(np.cross(d, up))
    top = np.cross(side, d)
    h, w, c = deep / 2, wide / 2, chamfer
    flat = [(-w, -h), (w, -h), (w, h), (-w, h)] if not c else [(-w + c, -h), (w - c, -h), (w, -h + c), (w, h - c), (w - c, h), (-w + c, h), (-w, h - c), (-w, -h + c)]
    rings = []
    for k in range(parts + 1):
        t = k / parts
        m = a + (b - a) * t + top * bow * 4 * t * (1 - t)
        s = 1 + (taper - 1) * t
        rings.append([tuple(m + side * u * s + top * v * s) for u, v in flat])
    return skin(rings, flat)


def lengths(a, b, cuts, wide, deep, up=(0, 1, 0), lap=0.5, step=0.012):
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = unit(b - a)
    side = unit(np.cross(d, up))
    top = np.cross(side, d)
    ends = [0.0] + list(cuts) + [float(np.linalg.norm(b - a))]
    out = []
    for i, (p, q) in enumerate(zip(ends, ends[1:])):
        h, o = deep / 2 - 0.004 * (i % 2), step * (0.5 if i % 2 else -0.5)
        flat = [(-wide / 2, -h), (wide / 2, -h), (wide / 2, h), (-wide / 2, h)]
        rings = [[tuple(a + d * (t + (lap * v / deep + push if joint else 0)) + side * (u + o) + top * v) for u, v in flat] for t, joint, push in ((p, i > 0, -0.01), (q, i < len(ends) - 2, 0.01))]
        out.append(skin(rings, flat))
    return union(out)


def path(points, shape, up, normal=None):
    points = [np.asarray(p, float) for p in points]
    rings = []
    for i, p in enumerate(points):
        d = unit((points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]))
        side = unit(np.cross(d, up)) if normal is None else np.asarray(normal, float)
        top = np.cross(side, d)
        rings.append([tuple(p + side * u + top * v) for u, v in shape])
    return skin(rings, shape)


def lathe(x, z, rings, sides=12, turn=0.13):
    flat = [(math.cos(turn + 2 * math.pi * k / sides), math.sin(turn + 2 * math.pi * k / sides)) for k in range(sides)]
    return skin([[(x + r * u, y, z + r * v) for u, v in flat] for y, r in rings], flat)


def drum(a, b, r, n=10):
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = unit(b - a)
    e = unit(np.cross(d, (0, 1, 0) if abs(d[1]) < 0.9 else (1, 0, 0)))
    g = np.cross(d, e)
    flat = [(r * math.cos(2 * math.pi * i / n + 0.2), r * math.sin(2 * math.pi * i / n + 0.2)) for i in range(n)]
    return skin([[tuple(p + e * u + g * v) for u, v in flat] for p in (a, b)], flat)


def flue(points, wide=0.42, deep=0.34, normal=(1, 0, 0)):
    out = []
    for (a, sa), (b, sb) in zip(points, points[1:]):
        q = []
        for p, s in ((a, sa), (b, sb)):
            q += [(p[0] + dx * s[0] / 2, p[1], p[2] + dz * s[1] / 2) for dx in (-1, 1) for dz in (-1, 1)]
        out.append(Manifold.hull_points(np.asarray(q, float)))
    return union(out)


def drain(points, wide=0.16, deep=0.16):
    p = [np.asarray(q, float) for q in points]
    out = []
    for a, b in zip(p, p[1:]):
        d = unit(b - a)
        steep = abs(d[1]) > 0.9
        out.append(beam(a - d * wide / 2, b + d * wide / 2, wide, deep, (1, 0, 0) if steep else (0, 1, 0)))
    return union(out)


def field(xs, zs, low, high):
    nx, nz = len(xs), len(zs)
    n = nx * nz
    p = [(x, low(x, z), z) for z in zs for x in xs] + [(x, high(x, z), z) for z in zs for x in xs]
    f = []
    for j in range(nz - 1):
        for i in range(nx - 1):
            a = j * nx + i
            b, c, d = a + 1, a + nx, a + nx + 1
            for t in ([(a, b, c), (b, d, c)] if (i + j) % 2 else [(a, b, d), (a, d, c)]):
                f += [t, (t[0] + n, t[2] + n, t[1] + n)]
    loop = list(range(nx)) + [j * nx + nx - 1 for j in range(1, nz)] + [(nz - 1) * nx + i for i in range(nx - 2, -1, -1)] + [j * nx for j in range(nz - 2, 0, -1)]
    for a, b in zip(loop, loop[1:] + loop[:1]):
        f += [(a, b + n, b), (a, a + n, b + n)]
    return body(p, f)


def waves(name, spans):
    r = np.random.default_rng(int.from_bytes(hashlib.sha256(("keep " + name).encode()).digest()[:8], "little"))
    out = []
    for size, length in spans:
        for _ in range(4):
            v = r.normal(size=3) * (1, 0.8, 1)
            out.append((size / 2, v / np.linalg.norm(v) * 2 * math.pi / (length * r.uniform(0.75, 1.3)), r.uniform(0, 6.28)))
    return lambda p: sum(a * np.sin(p @ k + f) for a, k, f in out)


XS = [-26.0, -18.0, -12.0, -8.0, -4.5, 5.25, 12.25, 26.0]
ZS = [-92.0, -74.25, -70.0, -61.0, -50.0]


def folds():
    x, z = np.meshgrid(XS, ZS, indexing="ij")
    line = lambda q, v: q[0][1] + (v - q[0][0]) * (q[1][1] - q[0][1]) / (q[1][0] - q[0][0])
    inner = lambda wall, sign, axis: sorted((p[1 - axis], p[axis] + sign * plan.WALLS[wall]["thick"] / 2) for p in plan.WALLS[wall]["line"])
    north, south, west, east = inner(9, 1, 1), inner(7, -1, 1), inner(8, 1, 0), inner(10, -1, 0)
    across = lambda q, v: np.where(v < q[1][0], line(q[:2], v), np.where(v > q[-2][0], line(q[-2:], v), np.interp(v, *np.array(q).T)))
    s, t = np.interp(x, [-4.5, 5.25], [0, 1]), np.interp(z, [-70, -61], [0, 1])
    dx = (across(west, z) - W) * (1 - s) + (across(east, z) - E) * s
    dz = (np.where(x < -8, north[0][1], across(north, x)) - N) * (1 - t) + (across(south, x) - S) * t
    dx = dx + SKEW * t * np.interp(x, [-18, -12, -8, -4.5], [0, 1, 0.6, 0]) + np.interp(z, ZS, [0.03, -0.045, 0.03, -0.04, 0.02])
    dz = dz + np.interp(x, [-26, -12, -8, -4.5, 5.25, 12.25, 26], [0, 0.04, -0.03, 0.035, -0.045, 0.04, -0.03])
    dy = np.interp(x, [-26, -12, -8, -4.5, 5.25, 12.25, 26], [0.01, -0.012, 0.008, -0.01, 0.012, -0.008, 0.01]) + np.interp(z, ZS, [0.008, -0.01, 0.006, -0.01, 0.005])
    return np.stack([dx, dy - 0.09 * t * np.interp(x, [-18, -12], [1, 0]), dz], -1)


FOLD = folds()
BENT = np.abs(FOLD[:-1, :-1] + FOLD[1:, 1:] - FOLD[1:, :-1] - FOLD[:-1, 1:]).max(-1) > 1e-6


def shift(p):
    i, j = (np.clip(np.searchsorted(q, p[:, a], side="right") - 1, 0, len(q) - 2) for q, a in ((XS, 0), (ZS, 2)))
    q = lambda s, k, v: (v - np.array(s)[k]) / (np.array(s)[k + 1] - np.array(s)[k])
    u, v = q(XS, i, p[:, 0])[:, None], q(ZS, j, p[:, 2])[:, None]
    a, b, c, d = FOLD[i, j], FOLD[i + 1, j], FOLD[i, j + 1], FOLD[i + 1, j + 1]
    return np.where(u > v, a + (b - a) * u + (d - b) * v, a + (c - a) * v + (d - c) * u)


def crease(p, t, run, side, mask):
    side = np.where(np.abs(side) < 1e-7, 0, side)
    edges = np.sort(np.stack([t, np.roll(t, -1, 1)], -1), -1)
    own = edges[mask].reshape(-1, 2)
    own = np.unique(own[side[own[:, 0]] * side[own[:, 1]] < 0], axis=0)
    if not len(own):
        return p, t, run
    a, b = own.T
    r = (side[a] / (side[a] - side[b]))[:, None]
    n = len(p)
    code = own[:, 0] * n + own[:, 1]
    want = edges[..., 0] * n + edges[..., 1]
    at = np.minimum(np.searchsorted(code, want), len(code) - 1)
    new = np.where(code[at] == want, at + n, -1)
    p = np.concatenate([p, p[a] + (p[b] - p[a]) * r])
    many = (new >= 0).sum(1)
    out, runs = [t[many == 0]], [run[many == 0]]
    one = many == 1
    k = np.argmax(new[one] >= 0, 1)
    row = np.arange(len(k))
    q, m = t[one], new[one][row, k]
    u, v, w = q[row, k], q[row, (k + 1) % 3], q[row, (k + 2) % 3]
    out += [np.c_[u, m, w], np.c_[m, v, w]]
    runs += [run[one]] * 2
    two = many == 2
    k = np.argmax(new[two] < 0, 1)
    row = np.arange(len(k))
    q, e = t[two], new[two]
    u, v, w = q[row, k], q[row, (k + 1) % 3], q[row, (k + 2) % 3]
    f, g = e[row, (k + 1) % 3], e[row, (k + 2) % 3]
    short = (np.linalg.norm(p[u] - p[f], axis=1) < np.linalg.norm(p[v] - p[g], axis=1))[:, None]
    out += [np.c_[f, w, g], np.where(short, np.c_[u, v, f], np.c_[u, v, g]), np.where(short, np.c_[u, f, g], np.c_[v, f, g])]
    runs += [run[two]] * 3
    return p, np.concatenate(out), np.concatenate(runs)


def fold(solid, seat):
    m = solid.to_mesh64()
    p, t = np.array(m.vert_properties)[:, :3].astype(float), np.array(m.tri_verts).astype(np.int64)
    ids = np.array(m.run_original_id)
    run = np.repeat(np.arange(len(ids)), np.diff(np.array(m.run_index).astype(np.int64)) // 3)
    back, to = np.array(m.merge_from_vert).astype(np.int64), np.array(m.merge_to_vert).astype(np.int64)
    if len(back):
        name = np.arange(len(p))
        name[back] = to
        t = name[t]
    for c in ZS[1:-1]:
        p, t, run = crease(p, t, run, p[:, 2] - c, np.ones(len(t), bool))
    for c in XS[1:-1]:
        mid = p[t].mean(1)
        p, t, run = crease(p, t, run, p[:, 0] - c, (mid[:, 2] > -70) | (c != -18))
    for i, j in zip(*np.nonzero(BENT)):
        mid = p[t].mean(1)
        inside = (mid[:, 0] > XS[i]) & (mid[:, 0] < XS[i + 1]) & (mid[:, 2] > ZS[j]) & (mid[:, 2] < ZS[j + 1])
        p, t, run = crease(p, t, run, (p[:, 0] - XS[i]) / (XS[i + 1] - XS[i]) - (p[:, 2] - ZS[j]) / (ZS[j + 1] - ZS[j]), inside)
    order = np.argsort(run, kind="stable")
    t, run = t[order], run[order]
    used, t = np.unique(t, return_inverse=True)
    index = np.r_[np.searchsorted(run, np.arange(len(ids))), len(run)] * 3
    out = Manifold(Mesh64(vert_properties=seat(p[used]), tri_verts=t.reshape(-1, 3).astype(np.uint64), run_index=index.astype(np.uint64), run_original_id=ids))
    assert out.status() == m3.Error.NoError, out.status()
    return out


def crown(t):
    r = 1.45
    return math.sqrt(max(0.0, r * r - (abs(t) + r - 1) ** 2)) / math.sqrt(2 * r - 1)


BOW = math.acos(0.45 / 1.45)
def springs(n):
    half = [1.45 * math.cos(BOW * i / n) - 0.45 for i in range(n)]
    return [-u for u in half] + [0.0] + half[::-1]




SINK = {"dormitory 67": 0.01, "dormitory 64": 0.015, "slit stores loop": [-0.051, -0.048, -0.051, -0.052], "slit buttery loop": [-0.022, -0.043, -0.039, -0.063], "slit kitchen loop": [-0.056, -0.086, -0.046, -0.095], "slit dormitory loop 72": [0.001, 0.019, -0.007, 0.004], "slit dormitory loop 63": [-0.075, -0.136, -0.044, -0.094], "slit dormitory latrine loop": [0.004, 0.005, -0.047, -0.053], "slit hall north light 7": [0.023, 0.029, 0.017, -0.022], "slit hall north light 3": [-0.091, -0.059, -0.165, -0.054], "lodge door": -0.007, "chapel south 10": 0.025, "chapel south 15": -0.008, "slit guard hall loop 10": [-0.027, -0.022, -0.047, -0.072], "slit guard hall loop 13": [-0.09, -0.045, -0.073, -0.015], "slit court opening 83": [-0.102, -0.113, -0.058, -0.061], "slit court opening 62": [-0.092, -0.09, -0.118, -0.116], "slit court opening 41": [-0.044, -0.051, -0.066, -0.066], "slit gate chamber loop -14": [0.057, 0.036, 0.01, 0.01], "slit gate chamber loop 14": [0.028, 0.049, -0.002, 0.054], "slit passage loop 4": [0.058, 0.044, 0.089, 0.035], "slit passage loop 7": [0.048, 0.049, 0.055, 0.042], "slit tower stair light 29": [-0.013, -0.012, -0.013, -0.012], "slit second stair light 31": [0.017, 0.017, 0.017, 0.017], "slit second stair light 35": [0.017, 0.017, 0.017, 0.017], "lords-hall north": 0.008, "lords-hall east": -0.015, "great-chamber south 11": -0.008, "squint into the hall": 0.009, "great-chamber east 77": -0.015, "great-chamber north 10": -0.015, "bedchamber south 15": 0.013, "slit watchroom south 11": [0.007, 0.007, 0.007, 0.007], "slit watchroom south 16": [0.017, 0.017, 0.017, 0.017], "slit watchroom west 77": [0.009, 0.009, 0.009, 0.009], "slit armoury high light": [0.024, 0.019, -0.007, -0.005], "slit armoury loop east": [-0.05, -0.082, -0.082, -0.125], "slit great chamber latrine loop": [-0.096, -0.096, 0.05, 0.05], "slit bedchamber latrine loop": [0.11, 0.11, -0.025, -0.025], "blocked early window": 0.007, "lost loop": 0.017, "blocked old west window": 0.009}


class Keep:
    def __init__(self, w):
        self.w, self.lists, self.owners, self.rest = w, dict(mass=[], void=[], fit=[], bite=[]), {}, []
        self.runs, self.rooms, self.free, self.wide, self.late, self.late_fit = {}, [], [], [], [], []
        inner = lambda wall, sign, axis: ([p[1 - axis] for p in plan.WALLS[wall]["line"]], [p[axis] + sign * plan.WALLS[wall]["thick"] / 2 for p in plan.WALLS[wall]["line"]])
        self.south, self.north, self.west, self.east = inner(7, -1, 1), inner(9, 1, 1), inner(8, 1, 0), inner(10, -1, 0)

    def seat(self, p):
        p = np.asarray(p, float)
        lean = (p[:, 1:2] - 17) * (0.0035, 0, -0.0022)
        return p + shift(p) + lean + (0, LIFT, 0)

    def mould(self, solid): return fold(solid, self.seat)

    def unseat(self, at, y=-10.0):
        want = np.array(at, float)
        guess = want.copy()
        for _ in range(8):
            q = self.seat([(guess[0], 17.0, guess[1])])[0]
            guess += want - q[[0, 2]]
        return guess[0], y, guess[1]

    def clear(self, name, points, wide, high, scope="built"):
        p = [np.asarray(q, float) for q in points]
        out = [p[0]]
        for a, b in zip(p, p[1:]):
            n = max(1, int(math.ceil(np.linalg.norm(b - a) / 1.6)))
            out += [a + (b - a) * (i + 1) / n for i in range(n)]
        self.free.append((name, [tuple(map(float, q)) for q in self.seat(out)], wide, high, scope))

    def free_cut(self, solid, kind, piece):
        self.wide.append((solid, kind, "keep/" + piece))

    def thick(self, side, at, y):
        wall = dict(south=7, west=8, north=9, east=10)[side]
        p = self.seat([dict(south=(at, y, S), north=(at, y, N), west=(W, y, at), east=(E, y, at))[side]])[0]
        for leg in legs(wall):
            s = float((p[[0, 2]] - leg.a) @ leg.along)
            if -0.5 <= s <= leg.length + 0.5:
                run = self.runs.setdefault((wall, leg.index), importlib.import_module("parts.curtain").Run(leg, self.w))
                return leg.thick / 2 + float(run.skin(min(max(s, 0), leg.length), p[1], 1))
        raise ValueError((side, at, y))

    def put(self, name, solid, kind, piece):
        if solid is None or solid.is_empty():
            return
        s = solid.as_original()
        self.owners[s.original_id()] = (kind, "keep/" + piece)
        self.lists[name].append(s)

    def mass(self, solid, kind, piece): self.put("mass", solid, kind, piece)
    def fit(self, solid, kind, piece): self.put("fit", solid, kind, piece)
    def bite(self, solid, kind, piece): self.put("bite", solid, kind, piece)

    def void(self, solid, kind, piece, through=None):
        self.put("void", solid, kind, piece)
        if through is not None:
            self.rest.append(solid if through is True else through)

    def gather(self, s):
        g = s.to_mesh64()
        points = np.array(g.vert_properties)[:, :3].astype(float)
        faces = np.array(g.tri_verts).reshape(-1, 3)
        ids = [int(i) for i in g.run_original_id]
        keys = {}
        group = np.array([keys.setdefault((repr(self.owners[i][0]), self.owners[i][1]), len(keys)) for i in ids])
        first = {}
        for i, n in zip(ids, group):
            first.setdefault(int(n), i)
        group = np.repeat(group, np.diff(np.array(g.run_index).astype(int)) // 3)
        order = np.argsort(group, kind="stable")
        group = group[order]
        cut = np.flatnonzero(np.r_[True, np.diff(group) > 0, True])
        fresh = [Manifold.reserve_ids(1) for _ in cut[:-1]]
        for i, c in zip(fresh, cut):
            self.owners[int(i)] = self.owners[first[int(group[c])]]
        seams = dict(merge_from_vert=g.merge_from_vert, merge_to_vert=g.merge_to_vert) if len(g.merge_from_vert) else {}
        whole = Manifold(Mesh64(vert_properties=points, tri_verts=faces[order].astype(np.uint64), run_index=(cut * 3).astype(np.uint64), run_original_id=np.array(fresh, dtype=np.uint32), **seams))
        thin = whole.simplify(1e-3)
        same = whole.num_tri() == s.num_tri() and thin.num_tri() > 0 and abs(thin.volume() - s.volume()) < 0.05
        print("keep: gathered %d into %d triangles, volume %+.4f, genus %d to %d%s" % (s.num_tri(), thin.num_tri(), thin.volume() - s.volume(), s.genus(), thin.genus(), "" if same else ", refused"))
        return thin if same else s

    def finish(self):
        drums = [Manifold.cylinder(60, plan.TOWERS[t]["radius"] - 0.2, plan.TOWERS[t]["radius"] - 0.2, 32).rotate((-90, 0, 0)).translate(self.unseat(plan.TOWERS[t]["at"])) for t in (11, 12, 13)]
        for d in drums:
            self.bite(d, MASS, "court")
        q = {n: union(v) for n, v in self.lists.items()}
        s = self.mould(q["mass"] - q["void"] + q["fit"] - q["bite"])
        for solid, kind, piece in self.late_fit:
            self.fit(solid, kind, piece)
            s = s + self.mould(self.lists["fit"][-1])
        for late in self.late:
            done = len(self.lists["bite"])
            for piece, holes in late(self, s).items():
                self.bite(union(holes), "rubble", piece)
            s = s - self.mould(union(self.lists["bite"][done:]))
        s = self.gather(s.simplify(1e-4))
        self.w.add(s, owners=self.owners)
        for solid, kind, piece in self.wide:
            self.w.cut(self.mould(solid), kind, piece, "built")
        for name, points, wide, high, scope in self.free:
            self.w.clear(name, points, wide, high, scope=scope, piece="keep/in-" + name.replace(" ", "-"))
        if self.rest:
            self.w.cut(self.mould(union(self.rest) - union(drums)), STONE, "keep/court", "rest")
        parts = [(c.volume(), [round(v, 1) for v in c.bounding_box()], c.num_tri()) for c in s.decompose()]
        whole = max(v for v, _, _ in parts)
        spot = lambda b: "x %.1f..%.1f y %.1f..%.1f z %.1f..%.1f" % (b[0], b[3], b[1], b[4], b[2], b[5])
        inside = lambda b: b[0] > -17.9 and b[3] < 18.9 and b[2] > -82.5 and b[5] < -59.6
        print("keep: %d triangles" % s.num_tri())
        for v, b, n in sorted(parts):
            if v < 0:
                print("  closed hollow", spot(b), n)
            elif v < whole and inside(b):
                print("  loose", spot(b), n)
        if os.environ.get("KEEP_COUNT"):
            m = s.to_mesh64()
            count = {}
            for a, b, o in zip(m.run_index, m.run_index[1:], m.run_original_id):
                key = self.owners.get(int(o), ("?", "?"))[1]
                count[key] = count.get(key, 0) + int(b - a) // 3
            print("  " + ", ".join("%s %d" % (n, c) for n, c in sorted(count.items(), key=lambda q: -q[1])[:60]))

        os.makedirs(os.path.join(ROOT, "try"), exist_ok=True)
        json.dump(self.rooms, open(os.path.join(ROOT, "try", "keep.rooms.json"), "w"), indent=1)

    def room(self, name, use, outline, floor, high, doors, hearth, built, stands, dark=False, men=None, spot=None):
        q = self.seat([(x, floor, z) for x, z in outline])
        at = lambda p: [round(float(v), 2) for v in self.seat([p])[0]]
        mid = np.mean(np.asarray(outline, float), axis=0)
        self.rooms.append(dict(name=name, use=use, outline=[[round(float(a), 2), round(float(c), 2)] for a, _, c in q], floor=round(float(q[:, 1].mean()), 2), height=high, doors=[dict(to=n, at=at(p), width=wide) for n, p, wide in doors], hearth=at(hearth) if hearth else None, built_in=built, should_stand_here=stands, dark=dark))
        x, z = [p[0] for p in outline], [p[1] for p in outline]
        area = abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(outline, outline[1:] + outline[:1]))) / 2
        mid = spot or mid
        self.w.room(name, tuple(map(float, self.seat([(mid[0], floor, mid[1])])[0])), (max(x) - min(x), max(z) - min(z)), high, men if men is not None else max(1, int(area / 1.6)))

    def place(self, what, name, at, face=(0, 0), size=(1, 2)):
        q = self.seat([at])[0]
        self.w.place(what, name, tuple(q), face, size)

    def way(self, name, points):
        q = self.seat([p[:3] for p in points])
        self.w.way(name, [(*map(float, a), *b[3:]) for a, b in zip(q, points)])

    def surround(self, frame, wide, high, kind, d, name, proud=0.05, base=0.0, piece="dressing", into=0.12, ring=(0.26, 0.34), tall=(0.24, 0.42), long_=(0.34, 0.46), stone=0.24, lap=0.03, put=None):
        r, put = self.w.rng("surround " + name), put or self.mass
        self.probe(name, frame, wide / 2 + 0.72, base, high, d)
        d, proud = d + SINK.get(name, 0.0), min(proud, 0.012)
        a, y = wide / 2, base
        shape = head(wide, high, kind)
        spring = shape[2][1] if kind != "flat" else high
        long = bool(r.integers(2))
        for side in (-1, 1):
            y, long = base, not long
            while y < spring - 0.05:
                h = min(r.uniform(*tall), spring - y)
                if spring - y - h < 0.14:
                    h = spring - y
                w = r.uniform(long_[0] * 0.96, long_[1] * 1.12) if long else r.uniform(0.5, 0.72) * long_[0]
                put(frame.box(side * (a - lap), side * (a + w), y, y + h, d - into, d + proud + r.uniform(-0.005, 0.005)), DRESS, piece)
                y, long = y + h, not long
        if kind == "flat":
            put(frame.box(-a - 0.3, a + 0.26, spring, spring + 0.3, d - into, d + proud), DRESS, piece)
            return
        arc = shape[2:]
        n = max(5, int(round(sum(math.dist(p, q) for p, q in zip(arc, arc[1:])) / stone)))
        n += 1 - n % 2
        run = np.r_[0, np.cumsum([math.dist(p, q) for p, q in zip(arc, arc[1:])])]
        cut = np.linspace(0, run[-1], n + 1) + np.r_[0, r.uniform(-0.03, 0.03, n - 1), 0]
        pts = np.c_[np.interp(cut, run, [p[0] for p in arc]), np.interp(cut, run, [p[1] for p in arc])]
        centre = np.array([0, spring - 0.1 * wide])
        for i in range(n):
            t = r.uniform(*ring) + (0.05 if i == n // 2 else 0)
            q = [pts[i], pts[i + 1]] + [p + unit(p - centre) * t for p in (pts[i + 1], pts[i])]
            q[0], q[1] = q[0] - unit(q[0] - centre) * lap, q[1] - unit(q[1] - centre) * lap
            for here, ends in ((i == 0, (0, 3)), (i == n - 1, (1, 2))):
                for j in ends if here else ():
                    q[j] = np.array([q[j][0], spring - 0.02])
            put(tube(frame, [tuple(v) for v in q], d - into, d + proud + r.uniform(-0.005, 0.005)), DRESS, piece)

    def probe(self, name, f, half, low, high, d):
        if "KEEP_PROBE" not in os.environ:
            return
        rows = [[self.seat([f(u, v, d + e)])[0].tolist() for e in (0.3, -0.4)] for u in (-half, half) for v in (low + 0.2 * (high - low), low + 0.8 * (high - low))]
        self.__dict__.setdefault("probes", []).append([name, rows])
        json.dump(self.probes, open(os.environ["KEEP_PROBE"], "w"))

    def rear(self, f, wide, high, name, room, base=0.0, kind="seg"):
        g = Frame(*f.o, (-f.f[0], -f.f[2]))
        self.surround(g, wide, high, kind, 0.0, "rear " + name, 0.022, base, "in-" + room, 0.15, (0.24, 0.29), (0.42, 0.66), (0.36, 0.48), 0.42, 0.012, self.fit)

    def leaf(self, name, f, wide, high, kind, d, hand=1, turn=95.0, base=0.0, two=False, thin=False, back=0.0):
        r = self.w.rng("leaf " + name)
        full = wide + 0.10 + back
        size = full / 2 - 0.006 if two else full
        shape = [(u + full / 2, v + base) for u, v in head(full, high + (0.03 if thin else 0.05), kind, 3, 0.03)]
        t = 0.04 if thin else 0.06
        cuts = np.r_[0, np.cumsum(r.uniform(0.8, 1.25, max(1, int(round(size / (0.2 if thin else 0.24)))))) ]
        cuts = cuts / cuts[-1] * size
        flat = Frame(0, 0, 0, (0, 1))
        planks = union([cube(a, b, base, base + high + 0.4, 0, t + (0.008 if k % 2 else 0.0)) for k, (a, b) in enumerate(zip(cuts, cuts[1:]))]) ^ tube(flat, shape, -1, 1)
        edge = max(v for u, v in shape if u < 0.02) if kind != "flat" else base + high
        rows = [base + 0.22, edge - 0.18] if thin or edge - base < 1.2 else [base + 0.25, base + (edge - base) * 0.55, edge - 0.14]
        extra = [cube(0.04, size - 0.04, y - 0.07, y + 0.07, -0.045, 0.01) for y in rows]
        if not thin:
            for y in (rows[0], rows[-1]):
                extra.append(hull([(x, y + v, z) for z in (t - 0.005, t + 0.026) for x, v in ((0.0, -0.045), (0.0, 0.045), (size * 0.82, -0.02), (size * 0.82, 0.02), (size * 0.9, 0.0))]))
            at = (size - 0.13, base + min(1.05, (edge - base) * 0.6))
            ring = lambda q: [(at[0] + q * math.cos(k * math.pi / 4), at[1] - 0.05 + q * math.sin(k * math.pi / 4)) for k in range(8)]
            extra += [tube(flat, ring(0.075), t - 0.004, t + 0.03) - tube(flat, ring(0.045), t - 0.1, t + 0.1), cube(at[0] - 0.03, at[0] + 0.03, at[1] - 0.01, at[1] + 0.08, t - 0.004, t + 0.034)]
        else:
            long = min(0.28, size * 0.6)
            for y in rows:
                extra.append(hull([(x, y + v, z) for z in (t - 0.004, t + 0.014) for x, v in ((0.0, -0.018), (0.0, 0.018), (long, -0.01), (long, 0.01))]))
        whole = union([planks] + extra)
        closed = -hand * f.r
        side = np.array([-closed[2], 0, closed[0]])
        if side @ f.f < 0:
            whole = whole.mirror((0, 0, 1))
        whole = whole.translate((0, 0, -t if side @ f.f > 0 else t))
        a = math.radians(turn)
        way = closed * math.cos(a) - f.f * math.sin(a)
        q = self.seat([f(hand * full / 2, 0, d)])[0]
        self.w.copy("keep/leaf/" + name, whole, WOOD, [(float(q[0]), float(q[1]), float(q[2]), math.atan2(-way[2], way[0]), 0.0, 1.0)])

    def door(self, name, at, face, thick, wide=1.0, high=2.05, kind="point", room="passage", through=False, frame=True, reach=0.3, leaf=True, hand=0, turn=None, bar=False, into=0.12, slot=None, rear=None, loose=False, mark=0.0):
        f = Frame(*at, face)
        r = self.w.rng("door " + name)
        front = tube(f, head(wide, high, kind), thick - 0.3, thick + reach)
        tall = high + (0.12 + 0.18 * (wide + 0.36) if wide > 1.3 else 0.22)
        back = tube(f, head(wide + 0.36, tall, "seg"), -reach, thick - 0.29)
        solid = front + back
        if bar:
            deep, short = slot or wide + 0.55, 0.12
            if deep < 0.3:
                solid = solid + f.box(*sorted((hand * (wide / 2 + 0.1), hand * (wide / 2 + 0.18 + deep))), 1.02, 1.5, thick - 0.57, thick - 0.41)
            solid = solid + f.box(-wide / 2 - 0.18 - (deep if hand < 0 else short), wide / 2 + 0.18 + (short if hand < 0 else deep), 1.02, 1.18, thick - 0.57, thick - 0.41)
        self.void(solid, dict(side=DRESS, top="step", bottom=DRESS), "in-" + room, True if through else None)
        if frame:
            self.surround(f, wide, high, kind, thick, name, into=into)
        if leaf:
            hand = hand or (1 if r.random() < 0.5 else -1)
            for side in ((-1, 1) if wide > 1.45 else (hand,)):
                self.leaf(name + (" left" if side < 0 else " right") * (wide > 1.45), f, wide, high, kind, thick - 0.32, side, turn if turn is not None else r.uniform(80, 93), two=wide > 1.45)
        if bar and slot and slot < 0.3 and wide < 1.3:
            u, v = -hand * (wide / 2 + 0.1), thick - 0.42
            self.loose("beam " + name, f.box(u - 0.043, u + 0.043, 0.025, wide + 0.36, v - 0.043, v + 0.043), tuple(map(float, f(0, 0, v))))
        if rear if rear is not None else thick > 0.95:
            self.rear(f, wide + 0.36, tall, name, room)
        if thick > 0.5 and kind != "flat":
            stone_ = f.box(-wide / 2 - 0.03, wide / 2 + 0.03, -0.12, 0.022, thick - 0.31, thick + 0.05)
            deep = r.uniform(0.022, 0.04) if wide > 1.2 else r.uniform(0.012, 0.03)
            worn = hull([f(u * wide, v, d) for d in (thick - 0.4, thick + 0.12) for u, v in ((-0.4, 0.1), (-0.34, 0.022), (-0.12, 0.022 - deep), (0.14, 0.022 - deep), (0.36, 0.022), (0.4, 0.1))])
            self.fit(stone_ - worn, "step", "in-" + room)
        q = self.seat([f(0, 0, thick + mark)])[0]
        self.w.door(name, tuple(map(float, q)), (float(f.f[0]), float(f.f[2])), (wide, high), -1 if bar or loose else 0)
        return f

    def tracery(self, f, wide, high, kind, lights, d0, d1, transom=0.0, lost=None):
        shape = head(wide + 0.12, high + 0.06, kind, 6, -0.06)
        rise = dict(point=1.35, drop=1.12, round=1.0, seg=0.36, low=0.62)[kind] * wide / 2
        y = high - rise
        w = (wide - 0.11 * (lights - 1)) / lights
        holes = []
        for i in range(lights):
            u = -wide / 2 + w / 2 + i * (w + 0.11)
            mid = lights == 3 and i == 1
            top = y + rise * (0.55 if mid else 0.12)
            holes.append(tube(f, [(u + a, v) for a, v in head(w, top, "point", 4)], d0 - 0.1, d1 + 0.1))
        if lights == 2:
            c, q = y + rise * 0.56, rise * 0.2
            holes.append(tube(f, [(q * math.cos(k * math.pi / 6), c + q * math.sin(k * math.pi / 6)) for k in range(12)], d0 - 0.1, d1 + 0.1))
        plate = tube(f, shape, d0, d1) - union(holes)
        if lost is not None:
            plate = plate - tube(f, lost, d0 - 0.1, d1 + 0.1)
        if transom:
            plate = plate + f.box(-wide / 2 - 0.05, wide / 2 + 0.05, transom - 0.05, transom + 0.06, d0, d1)
        self.fit(plate, DRESS, "dressing")

    def window(self, name, at, face, thick, wide=0.5, high=1.6, sill=1.1, inner=1.5, tall=2.5, kind="point", room="passage", through=False, seats=True, lights=1, reach=0.3, shell=0.55, into=0.12, transom=0.0, shutters=True, lost=None, rear=True, swing=None):
        f = Frame(*at, face)
        r = self.w.rng("window " + name)
        low = 0.0 if seats else sill - 0.35
        if shutters and not transom:
            tall = max(tall, sill + high + 0.2 + 0.18 * inner)
        body_ = head(inner, tall, "seg", base=low)
        slot = [(u, v + sill) for u, v in head(wide, high, kind)]
        near = [(u, v + sill) for u, v in head(wide + 0.34, high + 0.2, kind)]
        solid = tube(f, body_, -reach, thick - shell) + tube(f, near, thick - shell - 0.01, thick - 0.22) + tube(f, slot, thick - 0.23, thick + 0.5)
        top = min(tall - 0.25, sill + high + 0.35)
        neck = tube(f, [(-inner / 2, sill), (inner / 2, sill), (inner / 2, top), (-inner / 2, top)], thick - shell - 0.35, thick - shell, [(-wide / 2 - 0.17, sill), (wide / 2 + 0.17, sill), (wide / 2 + 0.17, sill + high * 0.8), (-wide / 2 - 0.17, sill + high * 0.8)])
        solid = solid + neck
        if seats:
            deep = thick - shell
            far = min(deep + 0.05, 1.75)
            for side in (-1, 1):
                solid = solid - f.box(side * (inner / 2 - 0.4), side * (inner / 2 + 0.1), -0.1, 0.46, 0.18, far)
            solid = solid - f.box(-inner / 2 - 0.1, inner / 2 + 0.1, -0.1, 0.17, 0.05, deep + 0.05)
            if deep > 2.2:
                solid = solid - f.box(-inner / 2 - 0.1, inner / 2 + 0.1, -0.1, 0.5, far - 0.02, deep + 0.05)
        self.void(solid, dict(side=DRESS, top="step", bottom=DRESS), "in-" + room, True if through else None)
        self.surround(f.moved(v=sill), wide, high, kind, thick, name, into=into)
        self.sill(f, wide / 2 + 0.2, sill, thick, 0.12, into)
        if lights > 1:
            self.tracery(f.moved(v=sill), wide, high, kind, lights, thick - 0.2, thick - 0.05, transom, lost)
        if shutters:
            wild = r.random()
            for side in (-1, 1):
                self.leaf("%s shutter %s" % (name, "left" if side < 0 else "right"), f, wide + 0.18, transom + 0.04 if transom else high + 0.1, "flat" if transom else kind, thick - shell + 0.05, side, swing or (r.uniform(86, 104) if wild < 0.8 else r.uniform(20, 70)), sill, True, True)
        if transom:
            w = (wide - 0.11 * (lights - 1)) / lights
            for i in range(lights):
                c = -wide / 2 + w / 2 + i * (w + 0.11)
                for s in (-1, 1):
                    self.fit(f.box(c + s * w / 6 - 0.03, c + s * w / 6 + 0.03, sill + transom, sill + high * (0.8 if lights == 2 else 0.72), thick - 0.16, thick - 0.1), "lead", "dressing")
        if rear:
            self.rear(f, inner, tall, name, room, low)
        self.place("slit", name, f((wide + 0.11) / 4 if lights == 2 else 0, sill + 0.08, thick), (f.f[0], f.f[2]), ((wide - 0.11) / 2 if lights == 2 else wide, high * 0.7 if lights == 2 else high - 0.08))
        return f

    def sill(self, f, half, y, thick, proud, into, rise=0.05, back=0.2):
        shape = [(-into, -0.2), (0.045, -0.2), (proud - 0.045, -0.155), (proud, -0.175), (proud, -0.07), (-back, rise), (-back, -0.04), (-into, -0.04)]
        self.fit(skin([[f(u, y + v, thick + d) for d, v in shape] for u in (-half, half)], shape), DRESS, "dressing")

    def slit(self, name, at, face, thick, high=1.2, sill=1.05, inner=1.1, tall=2.2, room="passage", through=False, wide=0.09, into=0.12):
        f = Frame(*at, face)
        solid = tube(f, head(inner, tall, "seg", 4), -0.3, thick - 0.12, [(u * 0.2, sill - 0.1 + (v / tall) * (high + 0.25)) for u, v in head(inner, tall, "seg", 4)])
        mouth = lambda g: [(-wide / 2 - g, sill - g), (wide / 2 + g, sill - g), (wide / 2 + g, sill + high), (-wide / 2 - g, sill + high)]
        solid = solid + tube(f, mouth(0), thick - 0.2, thick + 0.05) + tube(f, mouth(0), thick + 0.04, thick + 0.6, mouth(0.3))
        self.void(solid, dict(side=DRESS, top="step", bottom=DRESS), "in-" + room, True if through else None)
        r = self.w.rng("slit " + name)
        self.probe("slit " + name, f, 0.62, sill, sill + high, thick)
        q = SINK.get("slit " + name, [0.0] * 4)
        lean = lambda side, v: float(np.interp((v - sill) / high, (0.2, 0.8), q[:2] if side < 0 else q[2:]))
        real, thick = thick, thick + sum(q) / 4
        rows = max(3, int(round(high / 0.33)))
        cuts = sill + high * (np.arange(rows + 1) / rows + np.r_[0, r.uniform(-0.07, 0.07, rows - 1), 0] / rows * 2)
        long = bool(r.integers(2))
        for i, (a, b) in enumerate(zip(cuts, cuts[1:])):
            for side in (-1, 1):
                w = r.uniform(0.33, 0.42) if (i % 2 == 0) == (long == (side > 0)) else r.uniform(0.2, 0.26)
                self.mass(f.box(min(0, side * w), max(0, side * w), a, b, thick - into, real + lean(side, (a + b) / 2) + 0.012 + r.uniform(-0.005, 0.005)), DRESS, "dressing")
        self.sill(f, r.uniform(0.3, 0.42), sill, thick, 0.09, into, 0.03, 0.1)
        self.mass(f.box(-r.uniform(0.28, 0.42), r.uniform(0.28, 0.42), sill + high, sill + high + r.uniform(0.2, 0.28), thick - into, thick + 0.014), DRESS, "dressing")
        thick = real
        if inner >= 0.9:
            self.rear(f, inner, tall, name, room)
        self.place("slit", name, f(0, sill + 0.08, thick), (f.f[0], f.f[2]), (wide, high - 0.08))

    def niche(self, name, at, face, wide, high, deep, room, kind="flat", shelf=0.0, door=False, frame=True):
        f = Frame(*at, face)
        self.void(tube(f, head(wide, high, kind), -deep, 0.3), dict(side=DRESS, top=DRESS, bottom=DRESS), "in-" + room)
        if shelf:
            self.fit(f.box(-wide / 2 - 0.05, wide / 2 + 0.05, shelf - 0.03, shelf + 0.035, -deep - 0.05, -0.06), WOOD, "in-" + room)
        if frame:
            for u in (-1, 1):
                self.fit(f.box(u * wide / 2, u * (wide / 2 + 0.13), -0.02, high + 0.02, -0.2, 0.012), DRESS, "in-" + room)
            self.fit(f.box(-wide / 2 - 0.15, wide / 2 + 0.17, -0.12, 0.0, -0.2, 0.05), DRESS, "in-" + room)
            if kind == "flat":
                self.fit(f.box(-wide / 2 - 0.17, wide / 2 + 0.15, high, high + 0.16, -0.2, 0.014), DRESS, "in-" + room)
        if door:
            g = Frame(*at, (-face[0], -face[1]))
            self.leaf(name, g, wide - 0.12, high - 0.07, "flat", 0.03, 1, self.w.rng("cupboard " + name).uniform(5, 110), 0.0, False, True)
        return f

    def lamp(self, name, at, face, room):
        self.niche(name + " lamp", at, face, 0.3, 0.44, 0.27, room, "point", frame=False)
        self.place("lamp", name + " lamp", Frame(*at, face)(0, 0.06, 0.15), face, (0.3, 0.44))

    def bench(self, x0, x1, z0, z1, y, room, high=0.44, lip=(0, 0, 0, 0)):
        self.fit(cube(x0, x1, y - 0.1, y + high - 0.09, z0, z1), DRESS, "in-" + room)
        self.fit(cube(x0 - lip[0], x1 + lip[1], y + high - 0.1, y + high, z0 - lip[2], z1 + lip[3]), "step", "in-" + room)

    def rail(self, a, b, into, room, every=0.42):
        a, b, n = np.asarray(a, float), np.asarray(b, float), np.array([into[0], 0, into[1]], float)
        self.fit(beam(a + n * 0.02, b + n * 0.02, 0.09, 0.14), WOOD, "in-" + room)
        length = float(np.linalg.norm(b - a))
        r = self.w.rng("rail %s %.2f" % (room, a.sum()))
        for t in np.arange(0.2, length - 0.1, every):
            p = a + (b - a) * (t + r.uniform(-0.05, 0.05)) / length
            self.fit(beam(p + n * 0.03, p + n * 0.22 + (0, 0.06, 0), 0.06, 0.06), WOOD, "in-" + room)

    def boards(self, x0, x1, z0, z1, y, along, room, less=None, deep=0.09, wide=(0.22, 0.36)):
        r = self.w.rng("boards %s %.2f" % (room, y))
        out = []
        lo, hi, a, b = (z0, z1, x0, x1) if along == "x" else (x0, x1, z0, z1)
        v = lo
        while v < hi - 0.01:
            q = min(r.uniform(*wide), hi - v)
            if hi - v - q < 0.14:
                q = hi - v
            ends = [a]
            while b - ends[-1] > 4.4:
                ends.append(ends[-1] + r.uniform(2.4, 4.2))
            ends.append(b)
            for s, e in zip(ends, ends[1:]):
                top = y - r.uniform(0.0, 0.014)
                out.append(cube(s, e, y - deep, top, v, v + q) if along == "x" else cube(v, v + q, y - deep, top, s, e))
            v += q
        whole = union(out)
        self.fit(whole - less if less is not None else whole, WOOD, "in-" + room)

    def grille(self, name, f, wide, high, kind, d, ups, across, r=0.017):
        shape = head(wide, high, kind)
        def top(u):
            return max(b + (e - b) * (u - a) / (c - a) for (a, b), (c, e) in zip(shape, shape[1:] + shape[:1]) if abs(c - a) > 1e-9 and min(a, c) - 1e-9 <= u <= max(a, c) + 1e-9)
        bars = [cube(u - r, u + r, -0.06, top(u) + 0.06, -r, r) for u in ups]
        bars += [cube(-wide / 2 - 0.06, wide / 2 + 0.06, v - r, v + r, r + 0.001, 3 * r + 0.001) for v in across]
        q = self.seat([f(0, 0, d)])[0]
        self.w.copy("keep/grille/" + name, union(bars), "lead", [(*map(float, q), math.atan2(-f.r[2], f.r[0]), 0.0, 1.0)])

    def trap(self, name, x, z, y, half, low, above, below, two=False, through=False, ring=0.3, bar=False):
        hole = cube(x - half, x + half, low, y + 0.02, z - half, z + half)
        self.bite(hole + cube(x - half - 0.06, x + half + 0.06, y - 0.05, y + 0.02, z - half - 0.06, z + half + 0.06), DRESS, "in-" + below)
        if through:
            self.rest.append(hole)
        a = half + 0.065
        parts = [cube(x - a, x + a, y - 0.055, y + 0.012, z - a, z + a)] if not two else [cube(x - a, x - 0.006, y - 0.055, y + 0.012, z - a, z + a), cube(x + 0.006, x + a, y - 0.055, y + 0.008, z - a, z + a)]
        for s in ((-1, 1) if two else (1,)):
            c = x + s * ring
            parts.append(lathe(c, z, [(y, 0.075), (y + 0.032, 0.07)], 8) - lathe(c, z, [(y - 0.1, 0.045), (y + 0.1, 0.045)], 8))
            parts += [cube(*((x + 0.05 * s, x + s * (half - 0.05))[::s] if two else (x - half + 0.05, x + half - 0.05)), y - 0.1, y - 0.045, z + v - 0.05, z + v + 0.05) for v in (-0.6 * half, 0.6 * half)]
        b = a + 0.005
        kerb = [cube(*u, y - 0.07, y + h, *v) for u, v, h in (((x - b - 0.13, x + b + 0.15), (z - b - 0.13, z - b), 0.03), ((x - b - 0.15, x + b + 0.13), (z + b, z + b + 0.13), 0.028), ((x - b - 0.13, x - b), (z - b - 0.02, z + b + 0.02), 0.024), ((x + b, x + b + 0.13), (z - b - 0.02, z + b + 0.02), 0.026))]
        self.fit(union(kerb), WOOD, "in-" + above)
        self.late_fit.append((union(parts), WOOD, "in-" + above))
        if bar:
            side = half + 0.2
            oak = cube(x - side, x + side, y + 0.036, y + 0.088, z - 0.24, z - 0.16)
            iron = union([cube(x + s * (half + 0.13) - 0.02, x + s * (half + 0.13) + 0.02, y - 0.03, y + 0.112, z + a - 0.012, z + a + 0.012) for s in (-1, 1) for a in (-0.255, -0.145)] + [cube(x + s * (half + 0.13) - 0.02, x + s * (half + 0.13) + 0.02, y + 0.092, y + 0.117, z - 0.265, z - 0.135) for s in (-1, 1)])
            self.loose("across " + name, oak, (x, y, z))
            self.loose("staples " + name, iron, (x, y, z), "lead")
        self.place("hatch", name, (x, y, z), (0, 1), (2 * half, 2 * half))

    def ladder(self, name, foot, top, wide=0.45):
        a, b = np.asarray(foot, float), np.asarray(top, float)
        d = unit(b - a)
        side = unit(np.cross((0, 1, 0), d))
        long = float(np.linalg.norm(b - a))
        n = int(round(long / 0.28))
        parts = [beam(side * s * wide / 2, side * s * wide / 2 + d * long, 0.06, 0.08, tuple(side)) for s in (-1, 1)]
        parts += [drum(-side * wide / 2 + d * h, side * wide / 2 + d * h, 0.022, 6) for h in (np.arange(1, n) * long / n)]
        q = self.seat([a])[0]
        self.w.copy("keep/ladder/" + name, union(parts), WOOD, [(*map(float, q), 0.0, 0.0, 1.0)])
        self.place("ladder", name, foot, (float(d[0]), float(d[2])), (wide, float(b[1] - a[1])))

    def loose(self, name, solid, at, kind=WOOD):
        spot = self.seat([at])[0]
        self.w.copy("keep/bar/" + name, solid.translate(tuple(-float(v) for v in at)), kind, [(*map(float, spot), 0.0, 0.0, 1.0)])

    def bolts(self, f, wide, room, high=1.12, gap=0.0, side=1, bar=True):
        at = tuple(map(float, f(0, high, 0)))
        name = "%s %.0f %.0f" % (room, abs(at[0]) * 10, abs(at[2]) * 10)
        hooks = [f.box(a - 0.035, a + 0.035, high - 0.16, high - 0.09, -0.12, 0.17 + gap) + f.box(a - 0.035, a + 0.035, high - 0.16, high + 0.07, 0.11 + gap, 0.17 + gap) for a in (-wide / 2 - 0.24, wide / 2 + 0.24)]
        self.loose("hooks " + name, union(hooks), at, "lead")
        if not bar:
            return
        a = side * (wide / 2 + 0.42)
        long = min(2.15, wide + 0.75)
        self.loose("beam " + name, beam(f(a, 0.03, 0.34), f(a + 0.12 * side, long * 0.97, 0.05), 0.1, 0.11, tuple(f.f)), at)

    def corbel(self, x, y, z, face, wide=0.34, deep=0.34, high=0.42, room="passage"):
        f = Frame(x, y, z, face)
        self.fit(hull([f(u, v, d) for u in (-wide / 2, wide / 2) for v, d in ((0, -0.2), (0, deep), (-high * 0.35, deep), (-high, 0.05), (-high, -0.2))]), DRESS, "in-" + room)

    def crack(self, name, frame, u, v, steps, lean, piece="west"):
        r, cut = self.w.rng("crack " + name), []
        for i in range(steps):
            wide = 0.026 - 0.012 * i / (steps - 1)
            h, go = r.uniform(0.2, 0.3), r.uniform(0.09, 0.19) * (lean if r.random() < 0.8 else -lean)
            cut.append(frame.box(u - wide / 2, u + wide / 2, v, v + h + wide / 2, -0.06, 0.3))
            cut.append(frame.box(min(u, u + go) - wide / 2, max(u, u + go) + wide / 2, v + h - wide / 2, v + h + wide / 2, -0.06, 0.3))
            u, v = u + go, v + h
        self.void(union(cut), "rubble", piece)
        return u, v

    def seam(self, name, frame, low, high, piece, older=0, bonds=2):
        r = self.w.rng("seam " + name)
        v, cut, rows = low, [], []
        while v < high - 0.1:
            h = min(r.uniform(0.3, 0.5), high - v)
            rows.append((v, v + h))
            v += h
        tied = set(r.choice(np.arange(3, len(rows) - 2), bonds, replace=False).tolist())
        for i, (a, b) in enumerate(rows):
            u = r.uniform(-0.02, 0.02)
            if i in tied:
                self.fit(frame.box(-0.22 + u, 0.2 + u, a + 0.03, b - 0.03, -0.2, 0.012), DRESS, piece)
            else:
                cut.append(frame.box(u - 0.012, u + 0.012, a - 0.001, b + 0.001, -0.08, 0.3))
            if older:
                p, q = sorted((older * 0.045, older * (0.45 if i % 2 else 0.22)))
                self.fit(frame.box(p, q, a + 0.01, b - 0.01, -0.2, 0.02), DRESS, piece)
        self.void(union(cut), "rubble", piece)

    def blocked(self, name, at, face, wide, high, kind, piece, back=0.09, put=None):
        f = Frame(*at, face)
        self.surround(f, wide, high, kind, 0.0, "blocked " + name, put=put)
        self.void(tube(f, head(wide, high, kind), -back, 0.4), "rubble", piece)
        self.place("arch", "blocked " + name, f(0, 0, 0), (f.f[0], f.f[2]), (wide, high))

    def climb(self, name, a, b, wide, steps, room, head_=2.1, well=None, lead=0.25):
        a, b = np.asarray(a, float), np.asarray(b, float)
        d = unit((b[0] - a[0], 0, b[2] - a[2]))
        n = np.cross(d, (0, 1, 0)) * wide / 2
        ends = [(a - d * lead, 0, head_), (a, 0, head_), (b, 0, head_), (b + d * 0.15, 0, head_)]
        solid = union([hull([tuple(p + s * n + (0, v, 0)) for p in (p0, p1) for s in (-1, 1) for v in (-0.02, h)]) for (p0, _, h), (p1, _, _) in zip(ends, ends[1:])])
        if well is not None:
            t = (well - a[1]) / (b[1] - a[1])
            m = a + (b - a) * t
            solid = solid + hull([tuple(p + s * n + (0, v, 0)) for p, v in ((m, 0.3), (m, 6.0), (b + d * 0.15, 0.0), (b + d * 0.15, 6.0 - (b[1] - m[1]))) for s in (-1, 1)])
        self.void(solid, STONE, "in-" + room, True)
        self.flight(name, a, b, wide + 0.16, steps, "in-" + room, solid=False)
        self.way(name, [(*a, wide, head_), (*b, wide, head_)])

    def hearth(self, name, at, face, wide, high, deep, route, room, hood=0.5, size=(0.42, 0.34), slab=0.0, kind="seg", stone=(0.4, 0.47)):
        f = Frame(*at, face)
        back = -deep
        solid = tube(f, head(wide, high, kind), back + 0.18, 0.3) + tube(f, [(u * 0.72, v) for u, v in head(wide, high, kind)], back, back + 0.2)
        throat = np.array(f(0, high - 0.15, back + deep / 2))
        across = abs(f.r[0]) > 0.5
        mouth = (wide * 0.62, deep * 0.8) if across else (deep * 0.8, wide * 0.62)
        slim = size if across else size[::-1]
        points = [(throat, mouth), (np.array(route[0], float), slim)] + [(np.array(p, float), slim) for p in route[1:]] + [(np.array(route[-1], float) + (0, 0.9, 0), slim)]
        shaft = flue(points)
        self.way(name + " flue", [(*map(float, p), 0.3, 0.0) for p, _ in points])
        self.void(solid + shaft, dict(side="wall_face", top="paving", bottom="wall_face"), "in-" + room, True)
        self.bite(flue(points[1:]), "wall_face", "in-" + room)
        if hood:
            a, top = wide / 2 + 0.34, high + (1.6 if hood > 0.3 else 0.35)
            for side in (-1, 1):
                u = side * (wide / 2 + 0.16)
                self.fit(f.box(u - 0.15, u + 0.15, -0.05, high - 0.5, -0.1, 0.1), DRESS, "in-" + room)
                for low, up, near, far in ((high - 0.54, high - 0.29, 0.1, 0.24), (high - 0.3, high + 0.02, 0.24, hood)):
                    self.fit(hull([f(u + s * 0.17, v, d) for s in (-1, 1) for v, d in ((low, -0.1), (low, near * 0.8), (low + (up - low) * 0.42, near + (far - near) * 0.75), (low + (up - low) * 0.7, far), (up, far), (up, -0.1))]), DRESS, "in-" + room)
            r = self.w.rng("hood " + name)
            cuts = np.linspace(-a, a, 8)
            wedge = [tube(f, [(p, high), (e, high), (e * 1.05 if i < 6 else a, high + 0.35), (p * 1.05 if i else -a, high + 0.35)], -0.12, hood + r.uniform(-0.008, 0.012)) for i, (p, e) in enumerate(zip(cuts, cuts[1:]))]
            shell = union(wedge) + hull([f(u, high + 0.34, d) for u in (-a + 0.05, a - 0.05) for d in (-0.1, hood - 0.04)] + [f(u, top, d) for u in (-a * 0.5, a * 0.5) for d in (-0.1, 0.12)])
            hollow = hull([f(u, high - 0.05, d) for u in (-a + 0.2, a - 0.2) for d in (-0.3, hood - 0.16)] + [f(u, top - 0.18, d) for u in (-a * 0.5 + 0.14, a * 0.5 - 0.14) for d in (-0.3, -0.03)])
            self.fit(shell - hollow, DRESS, "in-" + room)
            self.void(hull([f(u, high - 0.3, d) for u in (-wide * 0.42, wide * 0.42) for d in (-0.32, 0.02)] + [f(u, top - 0.18, d) for u in (-a * 0.5 + 0.14, a * 0.5 - 0.14) for d in (-0.32, 0.02)]), "wall_face", "in-" + room)
        elif kind == "flat":
            r, a = self.w.rng("lintel " + name), wide / 2
            for side in (-1, 1):
                v = 0.0
                while v < high - 0.05:
                    h = min(r.uniform(0.3, 0.5), high - v)
                    h = high - v if high - v - h < 0.16 else h
                    self.fit(f.box(side * (a - 0.03), side * (a + r.uniform(0.24, 0.42)), v, v + h, -0.2, 0.03 + r.uniform(0, 0.02)), DRESS, "in-" + room)
                    v += h
            for i, (p, q) in enumerate(((-a - 0.34, -a * 0.36), (-a * 0.36, a * 0.36), (a * 0.36, a + 0.34))):
                lean_ = 0.05 if i == 1 else 0.0
                near, far = p + (0.05 if i == 2 else -lean_), q - (0.05 if i == 0 else -lean_)
                self.fit(tube(f, [(p, high - 0.03), (q, high - 0.03), (far, high + 0.35), (near, high + 0.35)], -0.2, 0.035 + 0.012 * (i == 1)), DRESS, "in-" + room)
            self.fit(hull([f(u, v, d) for u in (-a - 0.4, a + 0.4) for v, d in ((high + 0.33, -0.15), (high + 0.33, 0.06), (high + 0.38, 0.15), (high + 0.43, 0.15), (high + 0.43, -0.15))]), DRESS, "in-" + room)
        else:
            self.surround(f, wide, high, kind, 0.0, "hearth arch " + name, 0.03, piece="in-" + room, into=0.2, ring=stone, long_=(0.5, 0.6), put=self.fit)
        self.fit(f.box(-wide / 2 - 0.35, wide / 2 + 0.35, -0.17, 0.03, back + 0.05, slab) if slab else f.box(-wide / 2 - 0.25, wide / 2 + 0.25, -0.05, 0.07, back + 0.05, 0.55), "paving", "in-" + room)
        self.place("hearth", name, f(0, 0, 0), (f.f[0], f.f[2]), (wide, high))
        self.place("flue", name, tuple(route[-1]), (f.f[0], f.f[2]), size)

    def stack(self, name, x, z, base, top, wide, deep, holes=1, put=None):
        r = self.w.rng("stack " + name)
        lean = r.uniform(-0.03, 0.03, 2)
        ring = lambda y, g, k: [(x + lean[0] * k + u * (wide / 2 + g), y, z + lean[1] * k + v * (deep / 2 + g)) for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        flat = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        (put or self.mass)(skin([ring(base, 0.1, 0), ring(base + 1.0, 0.1, 0.2), ring(base + 1.12, 0, 0.2), ring(top - 0.42, 0, 1), ring(top - 0.36, 0.08, 1), ring(top - 0.2, 0.08, 1), ring(top - 0.12, 0.0, 1), ring(top, -0.03, 1)], flat), MASS, "chimney-" + name)

    def spiral(self, name, x, z, radius, y0, turns, start, per=13, rise=0.2, turn=1, newel=0.14, room="stair", head_=2.2):
        steps = int(round(turns * per))
        rises = [rise] * steps if isinstance(rise, float) else list(rise)
        total, y = float(sum(rises)), y0
        self.void(lathe(x, z, [(y0, radius), (y0 + total + head_, radius)], 20), dict(side="wall_face", top="step", bottom="rubble"), "in-" + room)
        self.fit(lathe(x, z, [(y0 - 0.1, newel), (y0 + total + 1.0, newel)], 10), DRESS, "in-" + room)
        r = self.w.rng("spiral " + name)
        wide = 2 * math.pi / per
        out = []
        for i in range(steps):
            a, rise = start + turn * wide * i, rises[i]
            y += rise
            b = a + turn * wide * 1.12
            m = (a + b) / 2
            worn = 0.02 + 0.022 * r.random()
            p = lambda ang, q, h: (x + q * math.cos(ang), h, z + q * math.sin(ang))
            big = radius + 0.12
            low, back = y - rise - 0.13, y - 0.11
            under = [p(a, 0.05, low), p(a, big, low), p(b, big, back), p(b, 0.05, back)]
            top = [p(a, 0.05, y), p(a, big, y - 0.004), p(b, big, y), p(b, 0.05, y)]
            s = Manifold.hull_points(np.asarray(under + top, float))
            dip = Manifold.hull_points(np.asarray([p(a - turn * 0.1, 0.42 * radius, y + 0.05), p(a - turn * 0.1, 0.92 * radius, y + 0.05), p(a - turn * 0.1, 0.68 * radius, y - worn), p(a + turn * wide * 0.7, 0.68 * radius, y + 0.03)], float))
            out.append(s - dip)
        self.fit(union(out), "step", "in-" + room)
        q = (x + 0.65 * radius * math.cos(start), y0, z + 0.65 * radius * math.sin(start))
        self.place("stair", name, q, (math.cos(start), math.sin(start)), (radius - newel, total))

    def flight(self, name, a, b, wide, steps, room, kind="step", solid=True, floor=None):
        a, b = np.asarray(a, float), np.asarray(b, float)
        r = self.w.rng("flight " + name)
        run = np.array([b[0] - a[0], b[2] - a[2]])
        length = float(np.hypot(*run))
        f = Frame(a[0], a[1], a[2], run / length)
        rise, go, out = (b[1] - a[1]) / steps, length / steps, []
        for i in range(steps):
            y, d = rise * (i + 1), go * i
            base = (floor - a[1]) if floor is not None else y - rise - 0.2 if not solid else -0.3
            worn = r.uniform(0.012, 0.035)
            front = [(-wide / 2, base), (wide / 2, base), (wide / 2, y - 0.003), (wide * 0.24, y - worn), (-wide * 0.2, y - worn * 0.9), (-wide / 2, y - 0.002)]
            rear = [(-wide / 2, base), (wide / 2, base), (wide / 2, y), (wide * 0.24, y - worn * 0.2), (-wide * 0.2, y - worn * 0.2), (-wide / 2, y)]
            end = length + 0.02 if i == steps - 1 else d + go + 0.06
            out.append(skin([f.ring(front, d - 0.02 + r.uniform(-0.008, 0.008)), f.ring(rear, end)], front))
        self.fit(union(out), kind, room)
        self.place("stair", name, tuple(a), (f.f[0], f.f[2]), (wide, b[1] - a[1]))
        return f

    def groin(self, x0, x1, z0, z1, nx, nz, floor, spring, rise, room, less=None, feet=(), style="full", fine=8):
        t = s = springs(fine)
        fit = lambda solid: self.fit(solid - less if less is not None else solid, DRESS, "in-" + room)
        ax, az = (x1 - x0) / nx / 2, (z1 - z0) / nz / 2
        cells = [cube(x0, x1, floor, spring + 0.001, z0, z1)]
        for i in range(nx):
            c = x0 + ax * (2 * i + 1)
            shape = [(ax * u, spring + rise * crown(u)) for u in t]
            cells.append(skin([[(c + u, v, z) for u, v in shape] for z in (z0, z1)], shape))
        for j in range(nz):
            c = z0 + az * (2 * j + 1)
            shape = [(az * u, spring + rise * crown(u)) for u in t]
            cells.append(skin([[(x, v, c + u) for u, v in shape] for x in (x0, x1)], shape))
        self.void(union(cells) - less if less is not None else union(cells), STONE, "in-" + room)
        rib = dict(full=[(-0.11, 0.05), (-0.11, -0.07), (-0.045, -0.17), (0.045, -0.17), (0.11, -0.07), (0.11, 0.05)], square=[(-0.15, 0.05), (-0.15, -0.17), (0.15, -0.17), (0.15, 0.05)], slim=[(-0.08, 0.05), (-0.08, -0.1), (-0.03, -0.16), (0.03, -0.16), (0.08, -0.1), (0.08, 0.05)], plain=[(-0.25, 0.06), (-0.25, -0.19), (0.25, -0.19), (0.25, 0.06)])[style]
        for i in range(nx if style != "plain" else 0):
            for j in range(nz):
                cx, cz = x0 + ax * (2 * i + 1), z0 + az * (2 * j + 1)
                for sign in (1, -1):
                    d = unit((ax, 0, sign * az))
                    pts = [(cx + ax * u, spring + rise * crown(u), cz + sign * az * u) for u in s]
                    fit(path(pts, rib, (0, 1, 0), normal=np.cross(d, (0, 1, 0))))
                if style == "square":
                    continue
                self.fit(lathe(cx, cz, [(spring + rise - 0.24, 0.13), (spring + rise - 0.2, 0.2), (spring + rise + 0.04, 0.2)], 10), DRESS, "in-" + room)
        for i in range(1, nx):
            x = x0 + 2 * ax * i
            for j in range(nz):
                cz = z0 + az * (2 * j + 1)
                fit(path([(x, spring + rise * crown(u), cz + az * u) for u in s], rib, (0, 1, 0), normal=(1, 0, 0)))
        for j in range(1, nz):
            z = z0 + 2 * az * j
            for i in range(nx):
                cx = x0 + ax * (2 * i + 1)
                fit(path([(cx + ax * u, spring + rise * crown(u), z) for u in s], rib, (0, 1, 0), normal=(0, 0, 1)))
        if style == "plain":
            for j in range(1, nz):
                z = z0 + 2 * az * j
                for a, b in ((x0 - 0.1, x0 + 0.2), (x1 - 0.2, x1 + 0.1)):
                    fit(cube(a, b, floor - 0.05, spring + 0.12, z - 0.25, z + 0.25))
        for i in range(nx + 1 if style in ("full", "slim") else 0):
            for j in range(nz + 1):
                x, z = x0 + 2 * ax * i, z0 + 2 * az * j
                if less is not None and (less ^ cube(x - 0.1, x + 0.1, spring - 0.1, spring + 0.1, z - 0.1, z + 0.1)).volume() > 1e-4:
                    continue
                if 0 < i < nx and 0 < j < nz:
                    h = spring
                    self.fit(lathe(x, z, [(floor - 0.05, 0.46), (floor + 0.16, 0.46), (floor + 0.24, 0.38), (floor + 0.34, 0.31), (h - 0.34, 0.29), (h - 0.3, 0.33), (h - 0.24, 0.31), (h - 0.08, 0.4), (h - 0.06, 0.47), (h + 0.05, 0.47), (h + 0.06, 0.31), (h + 0.35, 0.28)], 12), DRESS, "in-" + room)
                else:
                    self.fit(lathe(x, z, [(spring - 0.42, 0.06), (spring - 0.1, 0.25), (spring - 0.08, 0.31), (spring + 0.03, 0.31), (spring + 0.04, 0.17), (spring + 0.3, 0.15)], 10), DRESS, "in-" + room)
        if style == "square":
            for x, side in ((x0, 1), (x1, -1)):
                for j in range(nz + 1):
                    c = min(max(z0 + 2 * az * j, z0 + 0.1), z1 - 0.1)
                    self.corbel(x, spring, c, (side, 0), 0.44, 0.38, 0.42, room)
                    self.fit(hull([(x + side * u, v, c + w) for v, d, g in ((spring - 0.03, 0.33, 0.19), (spring + 0.5, 0.36, 0.24)) for u in (-0.2, d) for w in (-g, g)]), DRESS, "in-" + room)
        for at, face in feet:
            self.corbel(*at, face, 0.32, 0.27, 0.38, room)

    def roof(self, name, axis, centre, lo, hi, half, eave, slope, thick=0.16, seed=0, sides=(1, 1), sag=0.1, trusses=None):
        r = self.w.rng("roof " + name)
        run = math.hypot(1, slope)
        nx, ny = slope / run, 1 / run
        length = half * run
        n = max(1, int(round(length / 1.7)))
        def edge(side):
            spots = [(0.0, 0.1), (0.6, 0.0)] + [(length * i / n, 0.0) for i in range(1, n)]
            return [(side * (half - at / run + (t + thick) * nx), eave + at * slope / run + (t + thick) * ny) for at, t in spots]
        top = eave + half * slope + thick / ny
        ridge = [(-0.2, top - 0.2 * slope), (-0.2, top - 0.2 * slope + 0.07), (0.0, top + 0.08), (0.2, top - 0.2 * slope + 0.07), (0.2, top - 0.2 * slope)]
        shape = [(-half, eave)] + edge(-1) + ridge + edge(1)[::-1] + [(half, eave), (0, eave + half * slope)]
        stops = [lo] + [t for t in (trusses or np.linspace(lo, hi, max(2, int(round((hi - lo) / 2.6))) + 1)[1:-1]) if lo + 0.4 < t < hi - 0.4] + [hi]
        ends = [(t, 0.0) for t in stops]
        mids = [((a + b) / 2, min(1.0, (b - a) / 3.0)) for a, b in zip(stops, stops[1:])]
        rings = []
        for at, dip in sorted(ends + mids):
            wave = r.uniform(-0.015, 0.015, 2)
            row = []
            for u, v in shape:
                share = min(1.0, max(0.0, (v - eave) / (half * slope)))
                q = v - sag * dip * (0.35 + 0.65 * math.sin(math.pi * min(share, 0.9))) + (wave[0] if u < 0 else wave[1]) * (1 - abs(2 * share - 1))
                row.append((at, q, centre + u) if axis == "x" else (centre + u, q, at))
            rings.append(row)
        return skin(rings, shape)

    def shed(self, name, a0, a1, high_at, high, low_at, low, axis, thick=0.1):
        r = self.w.rng("shed " + name)
        run, drop = abs(low_at - high_at), high - low
        length = math.hypot(run, drop)
        n = max(2, int(round(length / 0.3)))
        cuts = np.linspace(0, 1, n + 1) + np.r_[0, r.uniform(-0.03, 0.03, n - 1), 0]
        top = []
        for s, e in zip(cuts, cuts[1:]):
            top += [(high_at + (low_at - high_at) * s, high - drop * s + thick + 0.016), (high_at + (low_at - high_at) * e, high - drop * e + thick + 0.042)]
        shape = [(high_at, high), (low_at, low)] + top[::-1]
        count = max(2, int(round((a1 - a0) / 1.5)))
        rings = []
        for i in range(count + 1):
            t = i / count
            dip = -0.045 * 4 * t * (1 - t) + r.uniform(-0.014, 0.014)
            rings.append([(a0 + (a1 - a0) * t, v + dip, u) if axis == "x" else (u, v + dip, a0 + (a1 - a0) * t) for u, v in shape])
        return skin(rings, shape)

    def slabs(self, name, a0, a1, high_at, high, low_at, low, axis, piece):
        r = self.w.rng("slabs " + name)
        run, drop = low_at - high_at, high - low
        n = max(2, int(round(math.hypot(run, drop) / 0.5)))
        cuts = np.linspace(0, 1, n + 1) + np.r_[0, r.uniform(-0.04, 0.04, n - 1), 0]
        out = []
        for i in range(n):
            count = max(2, int(round((a1 - a0) / 0.72)))
            ends = np.linspace(a0, a1, count + 1) + np.r_[0, r.uniform(-0.14, 0.14, count - 1), 0]
            if i % 2:
                ends = np.r_[a0, (ends[:-1] + ends[1:]) / 2, a1]
            for p, q in zip(ends, ends[1:]):
                tail = cuts[i + 1] + (r.uniform(0.01, 0.03) if i < n - 1 else 0.045 + r.uniform(0.0, 0.012))
                lift = r.uniform(0.0, 0.014)
                pts = [(a, high_at + run * t, high - drop * t + v) for a in (p, q + 0.0) for t, v in ((cuts[i] - 0.02, -0.02), (cuts[i] - 0.02, 0.018 + lift), (tail, -0.02), (tail, 0.062 + lift))]
                out.append(hull([(a, v, b) if axis == "x" else (b, v, a) for a, b, v in pts]))
        self.fit(union(out), "roof", piece)

    def weather(self, x, z, wide, deep, axis, centre, half, eave, slope, up, piece, saddle=True):
        run = math.hypot(1, slope)
        top = 0.16 * run
        plane = lambda extra: self.under(axis, centre, -90 if axis == "z" else -30, -50 if axis == "z" else 30, half + 1, eave - slope, slope, extra)
        grown = lambda g: cube(x - wide / 2 - g, x + wide / 2 + g, 20, 45, z - deep / 2 - g, z + deep / 2 + g)
        self.fit((plane(top + 0.26) - plane(top + 0.14)) ^ grown(0.08), DRESS, piece)
        self.fit((plane(top + 0.06) - plane(top - 0.04)) ^ grown(0.2), "lead", piece)
        if saddle:
            e, w = np.array(up, float), (deep if up[0] else wide) / 2 + 0.04
            n = np.array([-e[1], e[0]])
            face = np.array([x, z]) + e * ((wide if up[0] else deep) / 2)
            level = lambda p: eave + (half - abs((p[1] if axis == "x" else p[0]) - centre)) * slope + top
            base = level(face)
            far = face + e * (0.62 / slope)
            near = face - e * 0.06
            self.fit(hull([(near[0] + s * w * n[0], base - 0.12, near[1] + s * w * n[1]) for s in (-1, 1)] + [(near[0], base + 0.62, near[1]), (far[0], base + 0.62, far[1]), (far[0], base + 0.4, far[1]), (near[0], base - 0.12, near[1])]), "lead", piece)

    def under(self, axis, centre, lo, hi, half, eave, slope, extra=0.0):
        shape = [(-half, eave - 30), (half, eave - 30), (half, eave + extra), (0, eave + half * slope + extra), (-half, eave + extra)]
        return skin([[(at, v, centre + u) if axis == "x" else (centre + u, v, at) for u, v in shape] for at in (lo, hi)], shape)

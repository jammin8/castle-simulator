import functools, math
import numpy as np
from kit import *
from manifold3d import Manifold


def inside(m):
    g = m.to_mesh64()
    return np.asarray(g.vert_properties)[:, :3].astype(float), np.asarray(g.tri_verts).astype(int)


def few(m, n):
    m = m.hull()
    for t in (0.001, 0.003, 0.008, 0.015, 0.03, 0.06):
        if m.num_vert() <= 22:
            break
        q = m.simplify(t)
        m = q.hull() if q.num_vert() > 5 else m
    q = inside(m)[0]
    while len(q) > n:
        left = [Manifold.hull_points(np.delete(q, i, 0).astype(np.float32)).volume() for i in range(len(q))]
        q = np.delete(q, int(np.argmax(left)), 0)
    return Manifold.hull_points(q.astype(np.float32))


def span(parts):
    b = np.array([m.bounding_box() for m, *_ in parts])
    return np.r_[b[:, :3].min(0), b[:, 3:].max(0)]


def chief(m, stuff):
    if isinstance(stuff, str):
        return stuff
    g = m.to_mesh64()
    many = {}
    for a, b, i in zip(g.run_index, list(g.run_index)[1:], g.run_original_id):
        many[stuff[int(i)]] = many.get(stuff[int(i)], 0) + int(b) - int(a)
    return max(many, key=many.get)


def count(k, parts):
    k.parts = []
    for m, stuff in parts:
        k.solid(m, stuff, True)
    g = k.done()
    return len(g["f"]), np.r_[g["box"][0], g["box"][1]]


def loose(parts):
    out = []
    for m, stuff in parts:
        c = m.decompose()
        out += [(q, stuff) for q in c] if 1 < len(c) else [(m, stuff)]
    return out


def lighter(k, parts, box, goal, give):
    size = (box[3:] - box[:3]).max()
    grade = min(1.0, max(0.25, size / 2))
    now = parts
    for step, t in enumerate((0.003, 0.006, 0.01, 0.016, 0.024, 0.036, 0.055, 0.08)):
        new = []
        for m, stuff in parts:
            q = m.simplify(t * grade)
            if q.num_tri() < 4 or q.volume() < 0.55 * m.volume():
                q = m
            if q.num_tri() > 8 and step > 1 and m.volume() > 0.8 * m.hull().volume():
                w = few(m, 8 if step < 4 else 6)
                if w.num_tri() < q.num_tri():
                    q, stuff = w, chief(m, stuff)
            new.append((q, stuff))
        now = new
        n, b = count(k, now)
        if n <= goal and np.abs(b - box).max() < give:
            return True
        if step > 3 and n > goal * 1.7:
            break
    now = sorted(now, key=lambda q: -q[0].surface_area())
    for _ in range(40):
        n, b = count(k, now)
        if n <= goal:
            return np.abs(b - box).max() < give
        want, i = max(1, int(len(now) * (1 - goal / n) * 0.7)), len(now) - 1
        while want and i > 0:
            rest = now[:i] + now[i + 1:]
            if np.abs(span(rest) - box).max() < give * 0.8:
                now, want = rest, want - 1
            i -= 1
        if want and i <= 0:
            return False
    return False


def coarse(k, parts, box, goal, give):
    parts = sorted(parts, key=lambda q: -q[0].surface_area())
    keep, late = parts[:34], parts[34:]
    while late and np.abs(span(keep) - box).max() > give * 0.6:
        far = [np.abs(span(keep + [q]) - box).sum() for q in late]
        keep.append(late.pop(int(np.argmin(far))))
    nodes = [(few(m, 12), {chief(m, stuff): m.surface_area()}) for m, stuff in keep]
    size = {}

    def joined(i, j):
        a, b = nodes[i][0], nodes[j][0]
        key = id(a), id(b)
        if key not in size:
            h = Manifold.batch_hull([a, b])
            size[key] = max(0.0, h.surface_area() - a.surface_area() - b.surface_area()) + 0.02 * min(a.surface_area(), b.surface_area()), h, a, b
        return size[key][0]

    best = None
    while nodes:
        if len(nodes) <= 8:
            for n in ((8, 6, 5) if len(nodes) > 3 else (12, 10, 8, 6)):
                now = [(few(m, n), max(w, key=w.get)) for m, w in nodes]
                c, b = count(k, now)
                if c <= goal and np.abs(b - box).max() < give:
                    return True
        if len(nodes) == 1:
            return False
        best = 1e18, None, None
        for i in range(len(nodes)):
            rest = nodes[:i] + nodes[i + 1:]
            if np.abs(span(rest) - box).max() < give * 0.8:
                c = nodes[i][0].surface_area() * 0.8
                best = min(best, (c, i, -1))
            for j in range(i):
                best = min(best, (joined(i, j), i, j))
        _, i, j = best
        if j < 0:
            nodes.pop(i)
        else:
            joined(i, j)
            h = size[id(nodes[i][0]), id(nodes[j][0])][1]
            w = {s: nodes[i][1].get(s, 0) + nodes[j][1].get(s, 0) for s in {*nodes[i][1], *nodes[j][1]}}
            nodes = [q for n, q in enumerate(nodes) if n not in (i, j)] + [(few(h, 14), w)]
    return False


KNOWN = {}
MOST = {"stool": 160, "arrows": 900, "stones": 400, "chips": 500, "straw": 500, "rope": 450}


def trim(k, most):
    ids = {}
    for m, stuff in k.parts:
        ids.update(stuff)
    whole = Manifold.batch_boolean([m for m, _ in k.parts], m3.OpType.Add).simplify(0.0008)
    for t in (0.0012, 0.0018, 0.0025, 0.0034, 0.0045):
        if whole.num_tri() <= most:
            break
        whole = whole.simplify(t)
    else:
        t = 0
    if DEBUG:
        print("trim", k.name, k.variant, t, whole.num_tri())
    k.parts = [(whole, ids)]


DEBUG = False

def lean(make):
    @functools.wraps(make)
    def run(k, v):
        make(k, v)
        if k.near:
            KNOWN[k.name, v] = k.parts
            trim(k, MOST.get(k.name, 1980))
            return
        if (k.name, v) not in KNOWN:
            n = Kit(k.name, v, NEAR)
            make(n, v)
            KNOWN[k.name, v] = n.parts
        full = KNOWN[k.name, v]
        box = span(full)
        n = Kit(k.name, v, NEAR)
        n.parts = full
        trim(n, MOST.get(k.name, 1980))
        goal = max(60, int(n.parts[0][0].num_tri() * 0.44)) if k.mid else 70
        give = 0.9 * max(0.06, 0.12 * (box[3:] - box[:3]).max())
        own = k.parts
        c, b = count(k, own)
        if c <= goal and np.abs(b - box).max() < give:
            return
        parts = loose(full)
        if k.mid and lighter(k, parts, box, goal, give):
            return
        coarse(k, parts, box, goal, give)
    return run


class Bunch:
    def __init__(s):
        s.p, s.f, s.n = [], [], 0

    def add(s, p, f):
        p, f = np.asarray(p, float), np.asarray(f, int)
        a, b, c = (p[f[:, i]] - p[0] for i in range(3))
        s.f.append((f if np.einsum("ij,ij->", a, np.cross(b, c)) > 0 else f[:, ::-1]) + s.n)
        s.p.append(p)
        s.n += len(p)

    def hull(s, p):
        s.add(*inside(Manifold.hull_points(np.asarray(p, np.float32))))

    def tetra(s, a, b, c, d):
        s.add([a, b, c, d], [(0, 1, 2), (0, 2, 3), (0, 3, 1), (1, 3, 2)])

    def rod(s, points, rad, u=None, n=3, turn=0.0, tips=(False, False)):
        p = np.asarray(points, float)
        t = np.gradient(p, axis=0) if len(p) > 2 else np.repeat([p[-1] - p[0]], 2, 0)
        t = t / np.linalg.norm(t, axis=1)[:, None]
        rad = np.broadcast_to(np.asarray(rad, float), (len(p),))
        u = np.array([0, 1.0, 0] if u is None and abs(t[0][1]) < 0.9 else [1.0, 0, 0] if u is None else u, float)
        rows, f = [], []
        at, m = 0, len(p)
        for i in range(m):
            w = unit(u - t[i] * (u @ t[i]))
            q = np.cross(t[i], w)
            if tips[0] and i == 0 or tips[1] and i == m - 1:
                rows.append(p[i:i + 1])
            else:
                e = turn + TAU * np.arange(n) / n
                rows.append(p[i] + rad[i] * (np.cos(e)[:, None] * w + np.sin(e)[:, None] * q))
        j = np.arange(n)
        for a, b in zip(rows, rows[1:]):
            if len(a) == 1:
                f.append(np.c_[np.full(n, at), at + 1 + (j + 1) % n, at + 1 + j])
            elif len(b) == 1:
                f.append(np.c_[at + j, at + (j + 1) % n, np.full(n, at + n)])
            else:
                f += [np.c_[at + j, at + (j + 1) % n, at + n + j], np.c_[at + (j + 1) % n, at + n + (j + 1) % n, at + n + j]]
            at += len(a)
        for end, base in ((0, 0), (1, at)):
            if not tips[end]:
                c = np.array([(base, base + i, base + i + 1) for i in range(1, n - 1)])
                f.append(c[:, ::-1] if end == 0 else c)
        s.add(np.concatenate(rows), np.concatenate(f))

    def give(s, k, stuff):
        if s.p:
            k.mesh(np.concatenate(s.p), np.concatenate(s.f), stuff)


class Bed:
    def __init__(s, reach, cell=0.02):
        s.cell, s.n = cell, int(reach / cell)
        s.high = np.zeros((2 * s.n + 1, 2 * s.n + 1))

    def lie(s, points):
        p, f = inside(Manifold.hull_points(np.asarray(points, np.float32)))
        m = np.cross(p[f[:, 1]] - p[f[:, 0]], p[f[:, 2]] - p[f[:, 0]])
        m = m / np.maximum(np.linalg.norm(m, axis=1), 1e-12)[:, None]
        d = np.einsum("ij,ij->i", m, p[f[:, 0]])
        a = np.clip(np.floor(p[:, [0, 2]].min(0) / s.cell).astype(int), -s.n, s.n)
        b = np.clip(np.ceil(p[:, [0, 2]].max(0) / s.cell).astype(int), -s.n, s.n)
        i, j = np.arange(a[0], b[0] + 1), np.arange(a[1], b[1] + 1)
        x, z = np.meshgrid(i * s.cell, j * s.cell, indexing="ij")
        q = d[:, None, None] - m[:, 0, None, None] * x - m[:, 2, None, None] * z
        up, dn = m[:, 1] > 1e-3, m[:, 1] < -1e-3
        top = (q[up] / m[up, 1, None, None]).min(0)
        low = (q[dn] / m[dn, 1, None, None]).max(0)
        ok = (q[~up & ~dn] >= 0).all(0)
        return (i + s.n)[:, None], (j + s.n)[None], low, top, ok & (top > low)

    def rest(s, points):
        i, j, low, top, ok = s.lie(points)
        if not ok.any():
            return 0.0, 1.0
        gap = np.where(ok, s.high[i, j] - low, -9.0)
        y = gap.max()
        at = np.argwhere(gap > y - 0.014) * s.cell
        mid = np.argwhere(ok) * s.cell
        return y, float(np.linalg.norm(at.mean(0) - mid.mean(0)) / max(0.03, np.ptp(mid, axis=0).max()))

    def put(s, points):
        i, j, low, top, ok = s.lie(points)
        s.high[i, j] = np.where(ok, np.maximum(s.high[i, j], top), s.high[i, j])


def slab(r, wide, high, deep, n=5):
    e = TAU * (np.arange(n) + r.uniform(-0.15, 0.15, n)) / n + r.uniform(0, TAU)
    q = np.c_[np.cos(e) * wide / 2, np.sin(e) * deep / 2] * r.uniform(0.88, 1.16, (n, 1))
    a, b = r.uniform(0.84, 1.0, (n, 1)), r.uniform(0.76, 0.94, (n, 1))
    s, t = r.uniform(-0.14, 0.14, 2), r.uniform(-0.14, 0.14, 2)
    low, top = q * a, q * b + r.uniform(-0.07, 0.07, 2) * wide
    return np.r_[np.c_[low[:, 0], -high / 2 + low @ s, low[:, 1]], np.c_[top[:, 0], high / 2 + top @ t, top[:, 1]]]


@shape("log", 3, who="builders", breaks="splinters", weight=190)
@lean
def log(k, v):
    long, r = ((3.4, 0.17), (2.4, 0.21), (4.4, 0.14))[v]
    k.pole((-long / 2, r, 0), (long / 2, r * 0.97, 0.04), r, r * 0.84, "bark", 0.012, 9, 4, 0.05)
    if k.near:
        for i in range(3):
            x = -long * 0.35 + i * long * 0.3
            a = 0.7 + 1.9 * i
            k.pole((x, r + math.sin(a) * r * 0.6, math.cos(a) * r * 0.6), (x + 0.07, r + math.sin(a) * r * 1.4, math.cos(a) * r * 1.4), 0.035, 0.028, "bark", 0, 5)


@shape("logs", 3, who="builders", breaks="splinters", weight=1100, cover=0.8)
@lean
def logs(k, v):
    long = (3.1, 2.3, 3.8)[v]
    r = (0.15, 0.13, 0.17)[v]
    rows = ((4, 3, 2), (5, 4, 3), (3, 2))[v]
    for j, n in enumerate(rows):
        for i in range(n):
            z = (i - (n - 1) / 2) * r * 2.06 + k.j(0.012)
            q = r * (1 + k.j(0.08))
            y = 0.1 + r + j * r * 1.76
            e = k.j(0.16)
            k.pole((-long / 2 + e, y, z), (long / 2 + e + k.j(0.1), y - 0.01, z + k.j(0.02)), q, q * 0.88, "bark", 0.005, 7, 2)
    w = rows[0] * r * 1.06
    for x in (-long * 0.3, long * 0.28):
        k.beam((x, 0.05, -w - 0.12), (x + 0.03, 0.05, w + 0.12), 0.12, 0.1)
        for e in (-1, 1):
            k.pole((x, -0.0, e * (w + 0.04)), (x, 0.5 + 0.08 * e, e * (w + 0.1)), 0.035, 0.03, "bark", 0, 5)


@shape("balks", 3, who="carpenters", breaks="splinters", weight=700, cover=0.6)
@lean
def balks(k, v):
    long, a = ((3.6, 0.2), (2.6, 0.24), (4.6, 0.18))[v]
    rows = ((3, 2), (2, 2, 1), (4, 3))[v]
    for j, n in enumerate(rows):
        for i in range(n):
            e, z = k.j(0.22), (i - (rows[0] - 1) / 2) * a * 1.16 + k.j(0.015) + (0.05 * j)
            y = 0.12 + a / 2 + j * (a + 0.045)
            k.beam((-long / 2 + e, y, z), (long / 2 + e, y, z + k.j(0.03)), a * (1 + k.j(0.05)), a, bow=0.01, parts=2 if k.near else 1)
        if j < len(rows) - 1:
            for x in (-long * 0.3, long * 0.31):
                k.beam((x, 0.12 + (j + 1) * a + j * 0.045 + 0.022, -rows[0] * a * 0.6), (x + 0.04, 0.12 + (j + 1) * a + j * 0.045 + 0.022, rows[0] * a * 0.6), 0.07, 0.05)
    for x in (-long * 0.32, long * 0.3):
        k.beam((x, 0.06, -rows[0] * a * 0.72), (x + 0.05, 0.06, rows[0] * a * 0.72), 0.14, 0.12)


@shape("boards", 3, who="carpenters", breaks="splinters", weight=260, cover=0.4)
@lean
def boards(k, v):
    long, n, rows = ((3.0, 3, 6), (2.4, 2, 9), (3.8, 4, 4))[v]
    w = 0.24
    if not k.near:
        k.box((0, 0.1 + rows * 0.021, 0), (long, rows * 0.042, n * w))
    else:
        for j in range(rows):
            for i in range(n - (1 if j == rows - 1 else 0)):
                e = k.j(0.13)
                k.board((-long / 2 + e, 0.1 + 0.021 + j * 0.043, (i - (n - 1) / 2) * w + k.j(0.02)), (long / 2 + e + k.j(0.1), 0.1 + 0.021 + j * 0.043 + k.j(0.003), (i - (n - 1) / 2) * w + k.j(0.03)), w * 0.93, 0.036)
    for x in (-long * 0.33, long * 0.02, long * 0.34):
        k.beam((x, 0.05, -n * w * 0.55), (x + 0.03, 0.05, n * w * 0.55), 0.1, 0.1)


@shape("board", 3, stand="lean", who="carpenters", breaks="splinters", weight=18)
@lean
def board(k, v):
    if v < 2:
        long, w = ((2.6, 0.25), (3.2, 0.21))[v]
        if v == 0 and k.near:
            rows = []
            for t in np.linspace(0, 1, 6):
                a, y = w / 2 * (1 + 0.05 * math.sin(t * 9)), long * t
                bend = 0.028 * math.sin(math.pi * t)
                rows.append([(-a, y + 0.03 * (t == 1), bend - 0.018), (a, y, bend - 0.018 + 0.006 * t), (a, y, bend + 0.018), (a * 0.72 + 0.02 * math.sin(t * 7), y - 0.02 * (t == 1), bend + 0.022), (-a * 0.8, y + 0.012 * (t == 1), bend + 0.02), (-a, y + 0.03 * (t == 1), bend + 0.004 + 0.008 * math.sin(t * 5))])
            k.rings(rows, "timber")
        else:
            k.board((0, 0, 0), (0.0, long, 0), w, 0.036, (0, 0, 1), bow=0.03, twist=0.06)
        if v:
            k.board((0.24, 0, 0.02), (0.2, long * 0.86, 0.012), w, 0.036, (0, 0, 1), bow=0.02)
    else:
        for i in range(4):
            k.pole((-0.2 + i * 0.13, 0, k.j(0.02)), (-0.14 + i * 0.1, 2.5 + 0.28 * math.sin(i * 2.2), 0.0), 0.036, 0.024, "bark", 0.008, 6)


@shape("firewood", 4, who="cooks, brewers", breaks="splinters", weight=520, cover=0.9)
@lean
def firewood(k, v):
    long, high, deep = ((2.0, 1.05, 0.42), (1.4, 0.8, 0.4), (2.7, 1.25, 0.45), (1.1, 1.3, 0.38))[v]
    if not k.near:
        k.box((0, high / 2, 0), (long, high * 0.96, deep), "bark", soft=0.03)
        return
    r = 0.072 if v != 2 else 0.082
    y, row = 0.09 + r, 0
    while y < high:
        n = int(long / (r * 1.95))
        sag = 1 - 0.1 * math.sin(row * 1.7)
        for i in range(n - (1 if row % 2 else 0)):
            x = -long / 2 + r + (i + (0.5 if row % 2 else 0)) * r * 1.95
            if row * r * 1.62 > high * (0.93 + 0.07 * math.sin(x * 2.3 + v)):
                continue
            q = r * k.w.uniform(0.86, 1.1)
            k.split((x + k.j(0.008), y + k.j(0.008), k.j(0.035)), q, deep * k.w.uniform(0.85, 1.06))
        y += r * 1.62
        row += 1
    for e in (-1, 1):
        for z in (-deep * 0.3, deep * 0.3):
            k.pole((e * (long / 2 + 0.03), 0, z), (e * (long / 2 + 0.07), high + 0.1 + k.j(0.06), z + k.j(0.02)), 0.032, 0.026, "bark", 0.01, 5)
    for z in (-deep * 0.28, deep * 0.28):
        k.pole((-long / 2 - 0.05, 0.05, z), (long / 2 + 0.05, 0.05, z), 0.045, 0.04, "bark", 0, 5)


@shape("woodheap", 2, who="cooks", breaks="splinters", weight=260)
@lean
def woodheap(k, v):
    wide, high, n = ((0.95, 0.55, 46), (0.7, 0.36, 28))[v]
    k.heap(wide * 0.85, wide * 0.7, high * 0.75, "bark", (0, 0, 0), 10, 3, 0.2)
    for i in range(n if k.near else 0):
        a, q = i * 2.39996, math.sqrt((i + 0.4) / n)
        x, z = math.cos(a) * q * wide, math.sin(a) * q * wide * 0.82
        y = max(0.05, high * (1 - q ** 1.5) * 0.92)
        k.split((x, y + 0.03, z), 0.065 + k.j(0.012), 0.4 + k.j(0.05), k.w.uniform(0, 6.2), tilt=k.j(0.45) * (1 if y > 0.1 else 0.15))


@shape("block", 3, who="cooks, woodcutters", breaks="splinters", weight=70)
@lean
def block(k, v):
    r, high = ((0.27, 0.5), (0.33, 0.42), (0.24, 0.62))[v]
    k.lathe([(r * 1.12, 0), (r, 0.1), (r * 0.97, high)], 11, "bark", wobble=0.07)
    if v == 0:
        k.pole((0.02, high + 0.06, 0.02), (0.42, high + 0.5, 0.25), 0.017, 0.015, "timber", 0.01, 5)
        with k.at(0.02, high + 0.03, 0.02, turn=0.55, roll=-0.85):
            k.hull([(-0.03, -0.03, -0.05), (-0.03, -0.03, 0.05), (0.03, -0.03, -0.05), (0.03, -0.03, 0.05), (0.0, 0.02, -0.1), (0.0, 0.02, 0.1), (-0.02, 0.09, -0.04), (0.02, 0.09, 0.04)], "iron")
    if k.near:
        for i in range((9, 5, 0)[v]):
            a = 1.1 * i
            q = r + 0.16 + 0.2 * (i % 3)
            k.split((math.cos(a) * q, 0.045, math.sin(a) * q), 0.055, 0.36, a * 2.3, tilt=0.03)


@shape("sawhorse", 2, who="carpenters", breaks="splinters", weight=60)
@lean
def sawhorse(k, v):
    long = (0.9, 1.5)[v]
    for x in (-long / 2, long / 2):
        if v == 0:
            for e in (-1, 1):
                k.beam((x + 0.03 * e, 0, -0.36 * e), (x + 0.03 * e, 0.98, 0.24 * e), 0.07, 0.06)
        else:
            for e in (-1, 1):
                k.beam((x + 0.06 * (1 if x > 0 else -1), 0, 0.33 * e), (x, 0.7, 0.05 * e), 0.075, 0.055)
    if v == 0:
        k.beam((-long / 2, 0.42, 0.0), (long / 2, 0.42, 0.0), 0.05)
        k.pole((-1.15, 0.78, 0), (1.3, 0.79, 0.02), 0.115, 0.1, "bark", 0.006, 8, 2)
    else:
        k.beam((-long / 2 - 0.12, 0.74, 0), (long / 2 + 0.12, 0.74, 0), 0.13, 0.11)
        k.board((-1.2, 0.815, 0.05), (1.15, 0.815, 0.02), 0.26, 0.036)


@shape("ladder", 4, stand="lean", who="builders, guards", breaks="splinters", weight=26)
@lean
def ladder(k, v):
    long = (3.2, 4.4, 2.4, 5.4)[v]
    k.ladder((0, 0, 0), (0, long, 0), (0.42, 0.46, 0.36, 0.48)[v], (0.29, 0.31, 0.27, 0.33)[v], miss=((), (5,), (), (3, 9))[v])


@shape("poles", 2, who="builders", breaks="splinters", weight=90)
@lean
def poles(k, v):
    n, long = ((9, 4.2), (6, 3.0))[v]
    for i in range(n if not k.far else 2):
        row = 0 if i < n * 0.55 else 1
        z = ((i if not row else i - n * 0.55 + 0.5) - n * 0.25) * 0.105
        e = k.j(0.3)
        k.pole((-long / 2 + e, 0.045 + row * 0.08, z), (long / 2 + e + k.j(0.2), 0.04 + row * 0.08, z * 0.8 + k.j(0.04)), 0.046, 0.032, "bark", 0.004, 6)


def trestle(k, x, high, deep):
    for e in (-1, 1):
        for d in (-1, 1):
            k.beam((x + d * 0.09, 0, e * deep * 0.46), (x + d * 0.02, high - 0.05, e * deep * 0.12), 0.055, 0.045)
    k.beam((x, high - 0.045, -deep * 0.44), (x, high - 0.045, deep * 0.44), 0.07, 0.08)
    if k.near:
        k.beam((x, high * 0.42, -deep * 0.3), (x, high * 0.42, deep * 0.3), 0.035, 0.05)


@shape("table", 4, who="household, cooks", breaks="boards", weight=55, cover=0.5)
@lean
def table(k, v):
    long, deep, high = ((2.4, 0.78, 0.76), (1.6, 0.7, 0.74), (3.2, 0.85, 0.77), (1.3, 0.62, 0.8))[v]
    if v == 1:
        for z, w, x0, x1, up in ((-0.232, 0.225, -0.035, 0.012, 0.0), (0.012, 0.255, 0.012, 0.047, 0.009), (0.246, 0.205, -0.008, -0.022, 0.002)) if k.near else ((0, deep, 0, 0, 0),):
            k.board((-long / 2 + x0, high + up * 0.3, z), (long / 2 + x1, high + up, z + 0.004), w, 0.04, twist=up * 2)
    else:
        n = max(2, round(deep / 0.25)) if k.near else 1
        for i in range(n):
            z = (i - (n - 1) / 2) * deep / n
            k.board((-long / 2 + k.j(0.03), high, z), (long / 2 + k.j(0.03), high + k.j(0.004), z + k.j(0.004)), deep / n * 0.975, 0.04)
    if v == 3:
        for a in (-1, 1):
            for b in (-1, 1):
                k.beam((a * (long / 2 - 0.09), 0, b * (deep / 2 - 0.08)), (a * (long / 2 - 0.1), high, b * (deep / 2 - 0.09)), 0.08)
            k.beam((a * (long / 2 - 0.1), high * 0.88, -deep / 2 + 0.09), (a * (long / 2 - 0.1), high * 0.88, deep / 2 - 0.09), 0.035, 0.1)
        k.beam((-long / 2 + 0.1, 0.18, 0), (long / 2 - 0.1, 0.18, 0), 0.05, 0.07)
    else:
        for x in ((-long * 0.36, long * 0.35) if v < 2 else (-long * 0.4, 0.05, long * 0.4)):
            trestle(k, x, high, deep)


@shape("bench", 4, who="anyone", breaks="boards", weight=16)
@lean
def bench(k, v):
    long = (1.7, 1.2, 2.3, 1.5)[v]
    if v < 3:
        k.board((-long / 2, 0.45, 0), (long / 2, 0.455, 0.0), 0.27, 0.05, bow=-0.006)
        for x in (-long * 0.38, long * 0.37):
            if v == 1:
                k.box((x, 0.215, 0), (0.05, 0.43, 0.25))
            else:
                for e in (-1, 1):
                    k.pole((x + 0.05 * (1 if x > 0 else -1), 0, e * 0.15), (x, 0.44, e * 0.07), 0.026, 0.024, "timber", 0, 6)
        if v == 1:
            k.beam((-long * 0.38, 0.3, 0), (long * 0.38, 0.3, 0), 0.03, 0.08)
    else:
        a = np.linspace(-0.1, math.pi + 0.1, 7 if k.near else 4)
        with k.at(turn=math.pi / 2):
            k.prism([(math.cos(q) * 0.19, 0.44 - math.sin(q) * 0.17) for q in a], -long / 2, long / 2, "bark")
        for x in (-long * 0.33, long * 0.33):
            k.pole((x, 0.14, -0.27), (x + 0.02, 0.14, 0.28), 0.14, 0.13, "bark", 0, 7)


@shape("stool", 3, who="anyone", breaks="splinters", weight=6)
@lean
def stool(k, v):
    if v == 0:
        high = 0.445
        e = np.array([0.1, 0.72, 1.3, 1.92, 2.5, 3.2, 3.8, 4.45, 5.05, 5.75])
        r = 0.176 * (1 + 0.045 * np.sin(2 * e + 0.6) + 0.02 * np.sin(3 * e))
        x, z = r * np.cos(e), np.minimum(r * np.sin(e), 0.122 + 0.006 * np.cos(e * 3))
        tip = lambda q: 0.008 * q
        k.rings([np.c_[x * 0.94, high - 0.048 + 0 * x, z * 0.93], np.c_[x, high - 0.004 + tip(x / 0.17), z]], "timber")
        for a, foot, neck, thick in ((0.42, 0.172, 0.088, 0.021), (2.3, 0.196, 0.1, 0.019), (4.62, 0.16, 0.094, 0.022)):
            c, q = math.cos(a), math.sin(a)
            k.tube([(c * foot, 0, q * foot), (c * neck, high + 0.007 + tip(c * neck / 0.17), q * neck)], (thick, thick * 0.84), 5)
    elif v == 1:
        e = np.array([0.0, 0.12, 0.7, 1.3, 1.9, 2.5, 3.1, 3.7, 4.3, 4.95, 5.6, 6.16])
        lobe = np.maximum(0, np.sin(3 * e + 0.4)) ** 2 * (1 + 0.5 * np.sin(e))
        side = lambda s, out, cut: 0.148 * np.r_[cut, (s + out * lobe + 0.03 * np.sin(2 * e + 1))[1:]]
        turn = lambda r, y, lean=0.0, dx=0.0: np.c_[r * np.cos(e + 2.2) + dx, y + lean * np.cos(e + 0.5), r * np.sin(e + 2.2)]
        k.rings([turn(side(1.0, 0.42, 1.0), 0.0), turn(side(0.93, 0.2, 0.9), 0.09, 0.012), turn(side(0.88, 0.06, 0.84), 0.23, 0.01, 0.007), turn(side(0.93, 0.1, 0.5), 0.372, 0.014, 0.012)], "bark")
        k.rings([turn(side(0.93, 0.1, 0.5) * 0.9, 0.36, 0.014, 0.012), turn(side(0.93, 0.1, 0.5) * 0.89, 0.379, 0.014, 0.012)], "timber")
        k.tube([(0.05, 0.19, 0.08), (0.078, 0.222, 0.122)], (0.042, 0.03), 4, "bark")
    else:
        with k.at(0, 0.17, 0, tilt=1.72):
            k.lathe([(0.17, 0), (0.175, 0.04)], 9, "timber", (0, 0.18, 0))
            for i in range(3):
                a = TAU * i / 3 - 0.55
                k.pole((math.cos(a) * 0.17, -0.22, math.sin(a) * 0.17), (math.cos(a) * 0.1, 0.19, math.sin(a) * 0.1), 0.02, 0.018, "timber", 0, 5)

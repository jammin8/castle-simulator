from gatekit import *

WOOD = "timber"
MASONRY = dict(side="wall_face", top="wall_top", bottom="dressed")
WALKED = dict(side="wall_face", top="paving", bottom="dressed")


def flare(a, da, b, db):
    if da > db: a, da, b, db = b, db, a, da
    n = len(a)
    faces = []
    for i in range(n):
        j = (i + 1) % n
        faces += [(i, j, n + j), (i, n + j, n + i)]
    for i, j, k in fan(a): faces.append((i, k, j))
    for i, j, k in fan(b): faces.append((n + i, n + j, n + k))
    return solid([(s, y, da) for s, y in a] + [(s, y, db) for s, y in b], faces)


def inset(shape, by):
    p = np.array(shape, float)
    n = len(p)
    out = []
    for i in range(n):
        if i < 2:
            out.append((p[i][0] + (by if i == 0 else -by), p[i][1]))
            continue
        a, b, c = p[i - 1], p[i], p[(i + 1) % n]
        e, f = b - a, c - b
        e, f = e / max(1e-9, np.hypot(*e)), f / max(1e-9, np.hypot(*f))
        m, q = np.array([-e[1], e[0]]), np.array([-f[1], f[0]])
        t = m + q
        t = t / max(0.35, float(t @ m))
        out.append(tuple(b + t * by))
    return out


def band(shape, inner, outer, d0, d1):
    return tunnel(inset(shape, inner), d0, d1) - tunnel(inset(shape, outer), d0 - 0.2, d1 + 0.2)


def rib(shape, d, wide=0.34, deep=0.24, chamfer=0.09, into=0.12, above=None):
    a, b = d - wide / 2, d + wide / 2
    m = tunnel(inset(shape, -into), a, b)
    m = m - tunnel(inset(shape, deep), a - 0.1, b + 0.1)
    m = m - flare(inset(shape, deep - chamfer), a - 0.001, inset(shape, deep + 0.002), a + chamfer)
    m = m - flare(inset(shape, deep + 0.002), b - chamfer, inset(shape, deep - chamfer), b + 0.001)
    if above is not None: m = m ^ block(-20, 20, above, 30, a - 1, b + 1)
    return m


def chamfer(shape, d, size=0.09, sign=1):
    return flare(inset(shape, -size), d + sign * 0.002, inset(shape, 0.0), d - sign * size)


def hood(shape, d, start=0.42, wide=0.15, out=0.13, foot=None):
    m = tunnel(inset(shape, -start - wide), d - 0.1, d + out) - tunnel(inset(shape, -start), d - 0.3, d + out + 0.3)
    m = m - flare(inset(shape, -start), d + 0.03, inset(shape, -start - wide * 0.55), d + out + 0.001)
    return m if foot is None else m ^ block(-20, 20, foot, 40, d - 1, d + 1)


def sheet(ss, ds, top, bottom):
    ns, nd = len(ss), len(ds)
    p = [(s, top(s, d), d) for d in ds for s in ss] + [(s, bottom, d) for d in ds for s in ss]
    f, k = [], ns * nd
    at = lambda i, j: j * ns + i
    for j in range(nd - 1):
        for i in range(ns - 1):
            a, b, c, e = at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j + 1)
            f += [(a, c, b), (a, e, c)]
            f += [(k + a, k + b, k + c), (k + a, k + c, k + e)]
    rim = [at(i, 0) for i in range(ns)] + [at(ns - 1, j) for j in range(1, nd)] + [at(i, nd - 1) for i in range(ns - 2, -1, -1)] + [at(0, j) for j in range(nd - 2, 0, -1)]
    for a, b in zip(rim, rim[1:] + rim[:1]): f += [(a, b, k + b), (a, k + b, k + a)]
    return solid(p, f)


def cartway(g, name, s0, s1, d0, d1, line, bottom, gauge=1.42, deep=0.055, worn=0.035, middle=0.0, step=0.75, second=None, bend=None, dip=0.0):
    r = g.w.rng(f"{g.name} {name}")
    marks = {s0, s1}
    tracks = [(middle, 1.0)] + ([(second, 0.5)] if second is not None else [])
    for m, _ in tracks:
        for side in (-1, 1):
            c = m + side * gauge / 2
            marks |= {c - 0.17, c - 0.06, c + 0.06, c + 0.17}
    ss = [s for s in sorted(marks) if s0 <= s <= s1]
    ss = [s for i, s in enumerate(ss) if i == 0 or s - ss[i - 1] > 0.03]
    far = [s for a, b in zip(ss, ss[1:]) if b - a > 1.2 for s in np.linspace(a, b, int((b - a) / 0.9) + 2)[1:-1]]
    ss = sorted(ss + far)
    ds = list(np.linspace(d0, d1, max(2, int(abs(d1 - d0) / step) + 1)))
    wave = {round(d, 4): (r.uniform(0.6, 1.15), r.uniform(0.6, 1.15), r.uniform(-0.012, 0.012)) for d in ds}
    def top(s, d):
        a, b, c = wave[round(d, 4)]
        y = line(d) + c - worn * math.exp(-((s - middle) / 1.5) ** 2) - (dip * (1 + 0.5 * math.sin(2.7 * s + d0)) if d == ds[0] else 0)
        for m, much in tracks:
            for side, q in ((-1, a), (1, b)):
                t = abs(s - m - side * gauge / 2)
                y -= deep * much * q * max(0.0, 1 - t / 0.17) ** 0.7 if t < 0.17 else 0
        return y
    m = sheet(ss, ds, top, bottom)
    if bend is None: return m
    q = m.to_mesh()
    v = np.asarray(q.vert_properties)[:, :3].copy()
    v[:, 0] += [bend(d) for d in v[:, 2]]
    return Manifold(Mesh(v.astype(np.float32), np.asarray(q.tri_verts)))


def fall(*knots):
    k = sorted(knots)
    a, b = [q[0] for q in k], [q[1] for q in k]
    return lambda d: float(np.interp(d, a, b))


def clearway(g, s0, s1, d0, d1, line, high=2.5, under=0.3, piece="clear"):
    at = np.linspace(d0, d1, max(2, int(abs(d1 - d0) / 0.8) + 1))
    for a, b in zip(at, at[1:]):
        g.w.cut(g.put(hull([(s, line(d) + y, d) for s in (s0, s1) for d in (a - 0.002, b + 0.002) for y in (-under, high)])), "road", f"{g.name}/{piece}", "rest")


def channel(g, points, line, wide=0.25, deep=0.14, piece="drain", name="drain", stones=True):
    r = g.w.rng(f"{g.name} {piece}")
    for (s0, d0), (s1, d1) in zip(points, points[1:]):
        n = max(1, int(abs(d1 - d0) / 1.2))
        for k in range(n):
            a, b = d0 + (d1 - d0) * k / n, d0 + (d1 - d0) * (k + 1) / n
            u, v = s0 + (s1 - s0) * k / n, s0 + (s1 - s0) * (k + 1) / n
            e = 0.004 if b > a else -0.004
            g.cut(hull([(s + q, line(d) + y, d + f) for s, d, f in ((u, a, -e), (v, b, e)) for q, y in ((-wide / 2, 0.3), (wide / 2, 0.3), (-wide / 2 + 0.02, -deep), (wide / 2 - 0.02, -deep), (0, -deep - 0.025))]), "paving", piece)
    for s, d in points: g.place("drain", f"{g.q['name']} {name} {d:.0f}", s, line(d) - deep, d, (0, 1), (wide, deep))


def cogged(m, seats, low, ties=(), spots=()):
    a = m.bounding_box()
    mid = (a[2] + a[5]) / 2
    for s in seats: m = m + block(s - 0.055, s + 0.055, low, a[1] + 0.01, mid - 0.05, mid + 0.05)
    for d in ties:
        if a[2] - 0.03 < d < a[5] + 0.03:
            for s in spots: m = m - block(s - 0.02, s + 0.02, -1, 1, d - 0.02, d + 0.02)
    return m


def pinned(m, d, spots, top=0.008):
    y = m.bounding_box()[1] + 0.02
    for s in spots: m = m + block(s - 0.014, s + 0.014, y, top + 0.01, d - 0.014, d + 0.014) + block(s - 0.045, s + 0.045, top, top + 0.022, d - 0.045, d + 0.045)
    return m


def housed(m, holes):
    for s, h, d in holes: m = m - block(s - 0.043, s + 0.043, h - 0.08, h + 0.066, d - 0.3, d + 0.3)
    return m


def tenoned(m, holes):
    for s, h, d in holes: m = m + block(s - 0.03, s + 0.03, h - 0.079, h, d - 0.035, d + 0.035)
    return m


def own(g, name, m, kind, at=None):
    if m.is_empty() or m.volume() < 1e-5: return False
    a = m.bounding_box()
    c = at if at is not None else ((a[0] + a[3]) / 2, (a[1] + a[4]) / 2, (a[2] + a[5]) / 2)
    x, y, z = g.point(*c)
    q = np.array([[g.right[0], 0, g.out[0], 0], [0, 1, 0, 0], [g.right[1], 0, g.out[1], 0]], float)
    g.w.copy(f"{g.name}/{name}", m.translate((-c[0], -c[1], -c[2])).transform(q), kind, [(x, y, z, 0, 0, 1)])
    return True


def bonded(g, name, region, s0, s1, y0, y1, face, back, low=0.17, high=0.36, short=0.24, long=0.64, gap=0.011, sign=1, kind="rubble"):
    r = g.w.rng(f"{g.name} {name}")
    y, row, joints, count = y0, 0, [], 0
    while y < y1 - 0.05:
        h = r.uniform(low, high)
        s, now = s0 - r.uniform(0, 0.4), []
        while s < s1:
            for _ in range(12):
                e = s + r.uniform(short, long) * (1.15 if row < 2 else 1.0)
                if all(abs(e - j) > 0.07 for j in joints): break
            now.append(e)
            split = h > 0.29 and r.random() < 0.3
            for a, b, c, f in ([(s, e, y, y + h * 0.5), (s, e, y + h * 0.5, y + h)] if split else [(s, e, y, y + h)]):
                j = lambda: r.uniform(gap * 0.4, gap * 2.2)
                ring = [(a + j(), c + j()), (b - j(), c + j()), (b - j(), f - j()), (a + j(), f - j())]
                m = ((a + b) / 2, (c + f) / 2)
                lift = r.normal(0, 0.013)
                deep = back + r.uniform(-0.05, 0.05)
                p = []
                for u, v in ring:
                    for q, d in ((1.0, -0.035), (0.86, 0.0)):
                        x, z = m[0] + (u - m[0]) * (1 if q == 1 else 1 - 0.02 / max(0.05, abs(u - m[0]))), m[1] + (v - m[1]) * (1 if q == 1 else 1 - 0.02 / max(0.05, abs(v - m[1])))
                        p.append((x, z, face(x, z) + sign * (d + lift + r.uniform(-0.006, 0.006))))
                    p.append((m[0] + (u - m[0]) * 0.94, m[1] + (v - m[1]) * 0.94, deep))
                piece = hull(p) ^ region
                if not piece.is_empty() and piece.volume() > 0.0012:
                    for part in piece.decompose():
                        if part.volume() > 0.0012 and own(g, f"{name}/{count}", part, kind): count += 1
            s = e
        joints, y, row = now, y + h, row + 1
    return count


def bumper(g, s, d, y=0.0, size=0.34, high=0.75, piece="bumper", style="cone"):
    r = g.w.rng(f"{g.name} bumper {s:.2f} {d:.2f}")
    if style == "block":
        a, b, c = size * r.uniform(0.94, 1.05), size * r.uniform(0.94, 1.05), 0.05
        return g.add(hull([(s + u * (a - q), y + h, d + v * (b - q)) for u in (-1, 1) for v in (-1, 1) for h, q in ((-0.6, 0), (high - c, 0), (high, c))]), "dressed", piece)
    if style == "mill":
        m = drum(0, 0, 0.46, -0.1, 0.1, sides=26) - drum(0, 0, 0.075, -0.2, 0.2, sides=8)
        m = m - block(-1, 1, -1, 1, -1, 0.0).rotate((0, 9, 0))
        return g.add(m.rotate((-90, 0, 90)).translate((s, y - 0.06, d)), "dressed", piece)
    if style == "post":
        return g.add(hull([(s + (size - q) * math.cos(a) + 0.03 * h, y + h, d + (size - q) * math.sin(a)) for h, q in ((-0.6, 0), (high - 0.05, 0.004), (high, 0.035)) for a in np.linspace(0, 2 * math.pi, 9)[:-1]]), WOOD, piece)
    p = []
    for h, q in ((-0.5, 1.05), (0.12, 1.0), (high * 0.7, 0.8), (high, 0.45)):
        for a in np.linspace(0, 2 * math.pi, 9)[:-1]:
            t = size * q * r.uniform(0.9, 1.06)
            p.append((s + t * math.cos(a), y + h + (r.uniform(-0.03, 0.03) if h > 0.2 else 0), d + t * math.sin(a)))
    g.add(hull(p), "dressed", piece)


def putlogs(g, face, spans, rows, side=0.13, deep=0.42, avoid=(), piece="putlog", pace=1.6):
    r = g.w.rng(f"{g.name} {piece} {spans[0]:.2f} {rows[0]:.2f}")
    for y in rows:
        s = spans[0] + r.uniform(0.3, 0.9)
        while s < spans[1] - 0.3:
            h = y + r.uniform(-0.025, 0.025)
            q = side * r.uniform(0.85, 1.3)
            clear = all(not (a - 0.32 < s < b + 0.32 and c - 0.4 < h < e + 0.25) for a, b, c, e in avoid)
            if clear and r.random() > 0.16: g.cut(face(s, h, q, q * r.uniform(0.9, 1.25), deep * r.uniform(0.6, 1.2)), "opening", piece)
            s += pace * r.uniform(0.82, 1.22)


def front(d, sign=1):
    return lambda s, y, wide, high, deep: block(s - wide / 2, s + wide / 2, y, y + high, d - (deep if sign > 0 else 0.3), d + (0.3 if sign > 0 else deep))


def patch(g, s0, s1, y0, y1, d, piece, proud=0.04, sign=1, course=0.3, kind="wall_face", into=0.25):
    r = g.w.rng(f"{g.name} {piece}")
    n = max(2, int((y1 - y0) / course))
    left, right = [], []
    a, b = s0, s1
    for k in range(n):
        lo, hi = y0 + (y1 - y0) * k / n, y0 + (y1 - y0) * (k + 1) / n
        a, b = s0 + r.uniform(-0.05, 0.42) * (1 if 0 < k < n - 1 else 2), s1 - r.uniform(-0.05, 0.42) * (1 if 0 < k < n - 1 else 2)
        left += [(a, lo), (a, hi)]
        right += [(b, lo), (b, hi)]
    shape = right + left[::-1]
    g.add(tunnel(shape, min(d - sign * into, d + sign * proud), max(d - sign * into, d + sign * proud)), dict(side=kind, top=kind, bottom=kind), piece)


def fallen(g, rows, d, piece="fallen", deep=0.15, sign=1, high=0.28):
    r = g.w.rng(f"{g.name} {piece} {rows[0][0]:.2f}")
    y = rows[0][0]
    for k, (_, a, b) in enumerate(rows):
        top = y + high * r.uniform(0.88, 1.12)
        s = a
        while s < b - 0.05:
            e = min(b, s + r.uniform(0.35, 0.7))
            if b - e < 0.2: e = b
            q = deep * (1, 0.72, 0.86, 0.58)[(k + int(7 * r.random())) % 4]
            g.cut(block(s - 0.001, e + 0.001, y - 0.001, top + 0.001, min(d - sign * q, d + sign * 0.3), max(d - sign * q, d + sign * 0.3)), "rubble", piece)
            s = e
        y = top


def renew(g, rows, d, piece, sign=1, long=0.62):
    r = g.w.rng(f"{g.name} {piece}")
    for k, (y0, y1, a, b) in enumerate(rows):
        n = max(1, int(round((b - a) / long)))
        cuts = [a] + [a + (b - a) * (j + r.uniform(-0.2, 0.2)) / n for j in range(1, n)] + [b]
        for j, (u, v) in enumerate(zip(cuts, cuts[1:])):
            back = (0.022, 0.047)[(j + k) % 2] + r.uniform(-0.002, 0.004)
            g.cut(flare([(u + 0.014, y0 + 0.014), (v - 0.014, y0 + 0.014), (v - 0.014, y1 - 0.014), (u + 0.014, y1 - 0.014)], d - sign * back, [(u, y0), (v, y0), (v, y1), (u, y1)], d + sign * 0.02), "wall_face", piece)


def notch(g, s, y, d, size, piece="worn", seed=0):
    r = g.w.rng(f"{g.name} notch {s:.2f} {y:.2f} {d:.2f} {seed}")
    p = []
    for a in (-1, 1):
        for b in (-1, 1):
            for c in (-1, 1): p.append((s + a * size[0] / 2 * r.uniform(0.6, 1.1), y + b * size[1] / 2 * r.uniform(0.6, 1.1), d + c * size[2] / 2 * r.uniform(0.6, 1.1)))
    g.cut(hull(p), "wall_face", piece)


def buttress(g, s0, s1, d0, stages, foot, piece="buttress"):
    low = foot
    for k, (y, out, slope) in enumerate(stages):
        nxt = stages[k + 1][1] if k + 1 < len(stages) else 0.02
        prof = [(d0 - 0.4, low - 0.02), (d0 - 0.4, y + slope), (d0 + nxt, y + slope), (d0 + out, y), (d0 + out + (0.05 * (y - low) if k == 0 else 0), low - 0.02)]
        g.add(across(prof, s0 + 0.03 * k, s1 - 0.03 * k), dict(side="wall_face", top="dressed", bottom="dressed"), piece)
        low = y


def spout(g, s, y, d, face=(0, 1), thick=0.55, name=None, reach=0.5, piece="spout"):
    f = np.array(face, float) / math.hypot(*face)
    r = np.array([f[1], -f[0]])
    q = lambda u, v, t: (s + r[0] * u + f[0] * t, y + v, d + r[1] * u + f[1] * t)
    body = hull([q(u, v, t) for u in (-0.13, 0.13) for v, t in ((-0.17, -0.3), (0.13, -0.3), (0.02, reach), (-0.13, reach), (0.13, 0.02))])
    g.add(body, "dressed", piece)
    g.cut(hull([q(u, v, t) for u in (-0.055, 0.055) for v, t in ((0.0, -thick - 0.35), (0.16, -thick - 0.35), (0.12, 0.03), (-0.02, 0.03))]), "opening", piece)
    g.cut(hull([q(u, v, t) for u in (-0.055, 0.055) for v, t in ((-0.03, -0.3), (0.3, -0.3), (-0.07, reach + 0.1), (0.3, reach + 0.1))]), "opening", piece)
    g.place("spout", name or f"{g.q['name']} spout {s:.0f} {d:.0f}", s, y, d, tuple(f), (0.11, 0.12))


def runs(path):
    p = np.array(path, float)
    seg = np.hypot(*(p[1:] - p[:-1]).T)
    at = np.concatenate([[0], np.cumsum(seg)])
    n = []
    for i in range(len(p)):
        e = p[i] - p[i - 1] if i else p[1] - p[0]
        f = p[i + 1] - p[i] if i + 1 < len(p) else e
        e, f = e / np.hypot(*e), f / np.hypot(*f)
        a, b = np.array([e[1], -e[0]]), np.array([f[1], -f[0]])
        m = a + b
        n.append(m / (m @ a))
    return p, at, np.array(n)


def stretch(path, a, b):
    p, at, n = path
    def spot(x):
        i = min(len(at) - 2, max(0, int(np.searchsorted(at, x, side="right")) - 1))
        t = (x - at[i]) / (at[i + 1] - at[i])
        if t < 1e-6: return p[i], n[i]
        if t > 1 - 1e-6: return p[i + 1], n[i + 1]
        e = (p[i + 1] - p[i]) / (at[i + 1] - at[i])
        return p[i] + (p[i + 1] - p[i]) * t, np.array([e[1], -e[0]])
    cuts = [a] + [x for x in at if a + 0.02 < x < b - 0.02] + [b]
    return [spot(x) for x in cuts]


def wallrun(path, a, b, thick, profile):
    spots = stretch(path, a, b)
    out = []
    for (p, n), (q, m) in zip(spots, spots[1:]):
        ring = lambda c, v: [(c[0] - v[0] * t, y, c[1] - v[1] * t) for t, y in profile]
        out.append(hull(ring(p, n) + ring(q, m)))
    return out


def parapet(g, line, y, piece, thick=0.55, low=0.98, high=1.92, merlon=1.45, gap=0.68, gone=(), loops=0.5, coping=0.10, start=0.0, end=0.0, tall=(), sunk=0.12, blind=(), pierce=1.05, sills=None):
    path = runs(line)
    long = path[1][-1]
    r = g.w.rng(f"{g.name} {piece}")
    base = [(0, y - sunk), (thick, y - sunk), (thick, y + low + 0.035), (0, y + low - 0.03)]
    for m in wallrun(path, 0, long, thick, base): g.add(m, dict(side="wall_face", top="wall_top", bottom="dressed"), piece)
    run = long - start - end
    n = max(1, int(round((run + gap) / (merlon + gap))))
    wide = np.array([r.uniform(0.8, 1.22) for _ in range(n)]) * merlon
    free = np.array([r.uniform(0.88, 1.15) for _ in range(n - 1)]) * gap
    wide *= (run - free.sum()) / wide.sum()
    x = start
    for k in range(n):
        a, b = x, x + wide[k]
        x = b + (free[k] if k < n - 1 else 0)
        if sills and k < n - 1:
            up = r.uniform(*sills)
            for m in wallrun(path, b - 0.02, x + 0.02, thick, [(0.0, y + low - 0.1), (thick, y + low - 0.1), (thick, y + up + 0.02), (0.0, y + up - 0.02)]): g.add(m, dict(side="wall_face", top="step"), piece)
        if k in gone:
            stub = low + r.uniform(0.12, 0.3)
            for m in wallrun(path, a + r.uniform(0.05, 0.3), b - r.uniform(0.1, 0.5), thick, [(0.02, y + low - 0.1), (thick - 0.03, y + low - 0.1), (thick - 0.1, y + stub), (0.12, y + stub + 0.1)]): g.add(m, MASONRY, piece)
            continue
        top = y + high + r.uniform(-0.07, 0.05) + (0.3 if k in tall else 0)
        for m in wallrun(path, a, b, thick, [(0, y + low - 0.1), (thick, y + low - 0.1), (thick, top - 0.2), (0, top - 0.2)]): g.add(m, dict(side="wall_face", top="wall_top"), piece)
        if coping:
            lip = 0.045
            for m in wallrun(path, a - lip if a > 0.1 else a, b + lip if b < long - 0.1 else b, thick, [(-lip, top - 0.22), (thick + lip, top - 0.22), (thick + lip, top - 0.13), (thick * 0.55, top), (-lip, top - 0.15)]): g.add(m, "dressed", piece + "/coping")
        if loops and wide[k] > pierce and r.random() < loops and k not in blind:
            (c, v), _ = stretch(path, (a + b) / 2, (a + b) / 2 + 0.05)[:2]
            f = v / np.hypot(*v)
            for m in arrow(c[0], y + low - 0.12, c[1], f, high=0.72, deep=thick + 0.15, broad=0.56, lip=0.28): g.cut(m, "opening", piece)
            g.place("slit", f"{g.q['name']} merlon {piece} {k}", c[0], y + low - 0.12, c[1], tuple(f), (0.07, 0.72))
    return n


def machicolation(g, s0, s1, d, y, piece, reach=0.95, thick=0.5, pace=0.98, wide=0.27, under=1.05, bases=None, rise=0.26):
    n = max(2, int(round((s1 - s0) / pace)))
    at = np.linspace(s0 + wide / 2, s1 - wide / 2, n + 1)
    r = g.w.rng(f"{g.name} {piece}")
    for k, s in enumerate(at):
        for j, (out, lift) in enumerate(((reach * 0.42, 0.0), (reach * 0.72, 0.34), (reach, 0.68))):
            q = 0.17
            prof = [(d - 0.45, y - under + lift), (d - 0.45, y - under + lift + 0.36), (d + out, y - under + lift + 0.36), (d + out, y - under + lift + q)]
            prof += [(d + out - q + q * math.cos(t), y - under + lift + q - q * math.sin(t)) for t in (0.5, 1.05, 1.57)]
            g.add(across(prof, s - wide / 2 + r.uniform(-0.008, 0.008), s + wide / 2 + r.uniform(-0.008, 0.008)), "dressed", f"{piece}/corbel/{k}")
    base = y - under + 1.03
    lip = block(s0, s1, base - 0.02, y, d + reach - thick - 0.02, d + reach + 0.03)
    for a, b in zip(at, at[1:]):
        w = b - a - wide
        mid = (a + b) / 2
        arc = [(mid - w / 2, base - 0.3), (mid + w / 2, base - 0.3)] + [(mid + x, base + h) for x, h in head(w, rise, rise * 0.96, "round", 8)]
        lip = lip - tunnel(arc, d, d + reach + 0.5)
    g.add(lip, dict(side="dressed", top="paving", bottom="dressed"), f"{piece}/lip")
    for k, s in enumerate(at):
        g.add(block(s - wide / 2 + 0.02, s + wide / 2 - 0.02, base - 0.02, y, d - 0.3, d + reach - thick + 0.05), dict(side="dressed", top="paving", bottom="dressed"), f"{piece}/bridge/{k}")
        if k: g.place("hole", f"{g.q['name']} drop {k}", (at[k - 1] + s) / 2, y, d + 0.2, (0, 1), (pace - wide, reach - thick))


def torn(r, s0, s1, y, size=0.02, n=4):
    return [(s, y + (r.uniform(-size, size) if 0 < k < n else r.uniform(-size, size) * 0.4)) for k, s in enumerate(np.linspace(s0, s1, n + 1))]


def plank(low, high, d0, d1, slit=0.0015):
    return tunnel([(s, y + slit) for s, y in low] + [(s, y - slit) for s, y in high[::-1]], d0, d1)


def nail(s, y, d, size=0.036, out=0.026):
    return hull([(s - size, y - size, d - 0.02), (s + size, y - size, d - 0.02), (s + size, y + size, d - 0.02), (s - size, y + size, d - 0.02), (s - size, y - size, d), (s + size, y - size, d), (s + size, y + size, d), (s - size, y + size, d), (s, y, d + out)])


class Leaf:
    def __init__(self, g, name, side, edge, inner, shape, d, floor=0.035, turn=0.0, wicket=None, thick=0.065, brace=True, hung=True, straps=3, carrier=None, back=0.0, cover=False):
        self.g, self.name, self.cover = g, name, cover
        self.r = g.w.rng(f"{g.name} {name}")
        self.side, self.edge, self.inner, self.d, self.floor = side, side * edge, side * inner, d, floor
        self.pin = (side * (edge + (0.015 if hung else 0.008)), d - (0.15 if hung else 0.17))
        self.shape, self.wicket, self.thick, self.hung, self.count = shape, wicket, thick, hung, straps
        self.turn, self.stand = turn, self.pin
        if carrier:
            u, v = self.pin[0] - carrier.pin[0], self.pin[1] - carrier.pin[1]
            c, s = math.cos(carrier.turn), math.sin(carrier.turn)
            self.stand = (carrier.stand[0] + u * c + v * s, carrier.stand[1] - u * s + v * c)
            self.turn = carrier.turn + back
        self.build(brace)

    def out(self, piece, m, kind=WOOD):
        if m.is_empty(): return
        g = self.g
        x, y, z = g.point(self.stand[0], 0, self.stand[1])
        c, s = g.right, g.out
        m = m.translate((-self.pin[0], 0, -self.pin[1])).transform(np.array([[c[0], 0, s[0], 0], [0, 1, 0, 0], [c[1], 0, s[1], 0]], float))
        g.w.copy(f"{g.name}/{self.name}/{piece}", m, kind, [(x, y, z, self.turn, 0, 1)])

    def build(self, brace):
        r, side, d, t = self.r, self.side, self.d, self.thick
        edge, inner = self.edge, self.inner
        lo, hi = min(edge, inner), max(edge, inner)
        top = max(y for _, y in self.shape) + 0.02
        trim = tunnel(self.shape, d - 1, d + 1) ^ block(lo, hi, self.floor, top, d - 1, d + 1)
        rails = [self.floor + 0.18, self.floor + 0.30 * top, self.floor + 0.56 * top, self.floor + 0.80 * top]
        w = self.wicket
        hole = block(w[0] - w[2] / 2, w[0] + w[2] / 2, self.floor + 0.22, self.floor + 0.22 + w[3], d - 1, d + 1) if w else None
        cuts = [self.floor, rails[1] + 0.02, rails[2] + 0.02, top]
        s, n = lo, 0
        order = []
        while s < hi - 0.02:
            e = s + r.uniform(0.19, 0.31)
            if hi - e < 0.14: e = hi
            order.append((s, e))
            s = e
        if side > 0: order = order[::-1]
        for n, (a, b) in enumerate(order):
            sink = r.uniform(0, 0.007)
            lines = [[(a + 0.002, cuts[0]), (b - 0.002, cuts[0])], torn(r, a + 0.002, b - 0.002, cuts[1]), torn(r, a + 0.002, b - 0.002, cuts[2]), [(a + 0.002, cuts[3]), (b - 0.002, cuts[3])]]
            for k in range(3):
                m = plank(lines[k], lines[k + 1], d - t, d - sink)
                for y in rails:
                    if cuts[k] < y < cuts[k + 1]:
                        for q in ((a + b) / 2 - 0.05, (a + b) / 2 + 0.05) if n % 2 == 0 else ((a + b) / 2,):
                            m = m + nail(q, y + r.uniform(-0.012, 0.012), d - sink)
                if b < hi - 0.01: m = m + block(b - 0.004, b + 0.007, cuts[k] + 0.02, cuts[k + 1] - 0.02, d - t * 0.9, d - t * 0.5)
                m = m ^ trim
                if hole is not None:
                    self.out(f"wicket/board/{n}/{k}", m ^ block(w[0] - w[2] / 2 + 0.012, w[0] + w[2] / 2 - 0.012, self.floor + 0.235, self.floor + 0.21 + w[3], d - 1, d + 1))
                    m = m - hole
                self.out(f"board/{n}/{k}", m)
        if self.cover:
            m = block(min(inner - side * 0.05, inner + side * 0.06), max(inner - side * 0.05, inner + side * 0.06), self.floor, top, d - 0.012, d + 0.03) ^ tunnel(self.shape, d - 1, d + 1)
            for y in np.arange(self.floor + 0.3, top - 0.2, 0.55): m = m + nail(inner + side * 0.03, y, d + 0.03, 0.022, 0.014)
            self.out(f"board/{len(order)}/0", m - hole if hole is not None else m)
        back = d - t
        for k, y in enumerate(rails):
            m = block(lo, hi, y - 0.11, y + 0.11, back - 0.075, back + 0.002) ^ trim
            if hole is not None:
                if w and y < self.floor + 0.22 + w[3]: self.out(f"wicket/ledge/{k}", m ^ block(w[0] - w[2] / 2 + 0.012, w[0] + w[2] / 2 - 0.012, self.floor + 0.235, self.floor + 0.21 + w[3], d - 1, d + 1))
                m = m - hole
            self.out(f"ledge/{k}", m)
        stile = lambda c, wide: block(c - wide / 2, c + wide / 2, self.floor, top, back - 0.10, back + 0.002) ^ trim
        self.out("stile/0", stile(edge - side * 0.09, 0.18))
        meet = stile(inner + side * 0.08, 0.16)
        self.out("stile/1", meet - hole if hole is not None else meet)
        if brace and not w:
            for k in range(3):
                a, b = rails[k] + 0.12, rails[k + 1] - 0.12
                p, q = edge - side * 0.2, inner + side * 0.18
                self.out(f"brace/{k}", hull([(p, a, back - 0.06), (p, a + 0.2, back - 0.06), (q, b, back - 0.06), (q, b - 0.2, back - 0.06), (p, a, back + 0.002), (p, a + 0.2, back + 0.002), (q, b, back + 0.002), (q, b - 0.2, back + 0.002)]) ^ trim)
        reach = abs(edge - inner)
        for k, y in ((0, rails[0] + 0.02), (1, rails[2] + 0.02), (2, rails[1] + 0.02))[:self.count]:
            far = edge - side * reach * r.uniform(0.80, 0.9)
            z = d + 0.022
            shape = [(edge + side * 0.03, y - 0.05), (edge - side * 0.4, y - 0.045), (far + side * 0.14, y - 0.03), (far + side * 0.06, y - 0.075), (far, y), (far + side * 0.06, y + 0.075), (far + side * 0.14, y + 0.03), (edge - side * 0.4, y + 0.045), (edge + side * 0.03, y + 0.05)]
            m = tunnel(shape if side < 0 else shape[::-1], d - 0.02, z)
            for q in np.linspace(0.12, 0.85, 5): m = m + nail(edge - side * reach * q, y, z, 0.022, 0.014)
            if hole is not None: m = m - hole
            self.out(f"strap/{k}", m, "lead")
            if k < 2: self.out(f"eye/{k}", drum(self.pin[0], self.pin[1], 0.055, y - 0.07, y + 0.07, sides=10) + block(min(self.pin[0], edge), max(self.pin[0], edge) + 0.01, y - 0.05, y + 0.05, self.pin[1] - 0.03, d - 0.02), "lead")
        self.straps = (rails[0] + 0.02, rails[2] + 0.02)
        if not self.hung: return
        for k, y in enumerate(self.straps):
            c = self.pin[0]
            g = self.g
            g.add(drum(c, self.pin[1], 0.032, y - 0.13, y + 0.10, sides=8) + block(min(c, c + side * 0.55), max(c, c + side * 0.55), y - 0.16, y - 0.10, self.pin[1] - 0.045, self.pin[1] + 0.045), "lead", f"{self.name}/pintle/{k}")


def west_side(g):
    return -1 if g.local(g.leg.a)[0] < g.local(g.leg.b)[0] else 1


def leaves(g, clear, shape, d, turn=0.0, wicket=None, name="leaf", folds=0.0, brace=True, floor=0.035):
    west = west_side(g)
    for word, side in (("left", west), ("right", -west)):
        mine = wicket if wicket and wicket[0] * side > 0 else None
        open_ = -turn * side
        if folds:
            first = Leaf(g, f"{name}/{word}", side, clear / 2 + 0.04, folds + 0.006, shape, d, floor=floor, turn=open_, brace=brace)
            Leaf(g, f"{name}/{word}/fold", side, folds - 0.006, 0.012, shape, d, floor=floor, hung=False, brace=brace, wicket=mine, carrier=first, back=math.pi * side if turn else 0.0, cover=side < 0)
        else: Leaf(g, f"{name}/{word}", side, clear / 2 + 0.04, 0.012, shape, d, floor=floor, turn=open_, wicket=mine, brace=brace, cover=side < 0)
    g.place("door", f"{g.q['name']} {name}", 0, 0, d, (0, 1), (clear, max(y for _, y in shape)))


def bar(g, clear, y, d, reach=0.55, size=0.2, name="bar", drawn=0.0):
    r = g.w.rng(f"{g.name} {name}")
    for k, side in enumerate((-1, 1)):
        a, b = side * 0.02, side * (clear / 2 + reach)
        m = block(min(a, b), max(a, b), -size / 2, size / 2, -size / 2, size / 2)
        c = (a + b) / 2
        x, h, z = g.point(c + side * drawn, y, d)
        q = np.array([[g.right[0], 0, g.out[0], 0], [0, 1, 0, 0], [g.right[1], 0, g.out[1], 0]], float)
        g.w.copy(f"{g.name}/{name}/{k}", m.translate((-c, 0, 0)).transform(q), WOOD, [(x, h, z, 0, 0, 1)])


def socket(g, clear, y, d, short=0.6, long=None, side=1, size=0.24, piece="barhole"):
    for q, deep in ((side, long or clear + 0.3), (-side, short)):
        a, b = q * (clear / 2 - 0.1), q * (clear / 2 + deep)
        g.cut(block(min(a, b), max(a, b), y - size / 2, y + size / 2, d - size / 2, d + size / 2), "opening", piece)


def grille(g, clear, high, d, raised=0.0, pace=0.29, post=0.095, name="grille", foot=0.0):
    r = g.w.rng(f"{g.name} {name}")
    x, y, z = g.point(0, foot + raised, d)
    q = np.array([[g.right[0], 0, g.out[0], 0], [0, 1, 0, 0], [g.right[1], 0, g.out[1], 0]], float)
    put = lambda piece, m, kind=WOOD: g.w.copy(f"{g.name}/{name}/{piece}", m.transform(q), kind, [(x, y, z, 0, 0, 1)])
    n = int(round(clear / pace))
    at = np.linspace(-clear / 2 + post / 2, clear / 2 - post / 2, n + 1)
    at[1:-1] += r.uniform(-0.022, 0.022, n - 1)
    bent = int(r.integers(2, n - 1))
    for k, s in enumerate(at):
        w = post * (r.uniform(0.84, 1.16) if 0 < k < n else 1.0) / 2
        off = (0.0, 0.0) if k in (0, n) else (r.uniform(0.028, 0.04), r.uniform(-0.012, 0.012)) if k == bent else r.uniform(-0.011, 0.011, 2)
        knee = high * r.uniform(0.35, 0.6)
        m = hull([(s + e * w + o, y, t) for e in (-1, 1) for y, o in ((0.2, 0.0), (knee, off[0])) for t in (0.002, 0.092)]) + hull([(s + e * w + o, y, t) for e in (-1, 1) for y, o in ((knee, off[0]), (high - r.uniform(0, 0.025), off[1])) for t in (0.002, 0.092)])
        shoe = hull([(s - w - 0.012, 0.42, -0.01), (s + w + 0.012, 0.42, -0.01), (s + w + 0.012, 0.42, 0.104), (s - w - 0.012, 0.42, 0.104), (s - w - 0.012, 0.2, -0.01), (s + w + 0.012, 0.2, -0.01), (s + w + 0.012, 0.2, 0.104), (s - w - 0.012, 0.2, 0.104), (s, 0.0, 0.047)])
        put(f"post/{k}", m)
        put(f"shoe/{k}", shoe, "lead")
    rows = int(round((high - 0.55) / 0.33))
    for k, h in enumerate(np.linspace(0.5, high - 0.12, rows)):
        t = (0.09 if k else 0.11) * r.uniform(0.86, 1.14)
        if 0 < k < rows - 1: h += r.uniform(-0.025, 0.025)
        tilt = r.uniform(-0.008, 0.008)
        m = hull([(e * clear / 2, h + e * tilt + v * t / 2 * c, d) for e, c in ((-1, r.uniform(0.92, 1.05)), (1, r.uniform(0.92, 1.05))) for v in (-1, 1) for d in (-0.078, 0.002)])
        for s in at:
            if r.random() < 0.12: continue
            size, u, v = r.uniform(0.016, 0.024), s + r.uniform(-0.012, 0.012), h + s * 2 / clear * tilt + r.uniform(-0.01, 0.01)
            m = m + hull([(u + size * a * f, v + size * b * f, d) for a, b in ((1, 0.4), (0.4, 1), (-0.4, 1), (-1, 0.4), (-1, -0.4), (-0.4, -1), (0.4, -1), (1, -0.4)) for d, f in ((-0.07, 1.0), (-0.084, 0.9), (-0.092, 0.45))])
        put(f"rail/{k}", m)


def windlass(g, s0, s1, y, d, high=1.05, radius=0.15, piece="windlass", name="drum"):
    r = g.w.rng(f"{g.name} {piece}")
    for k, s in enumerate((s0, s1)):
        g.add(block(s - 0.12, s + 0.12, y - 0.05, y + high + 0.28, d - 0.14, d + 0.14) - across([(d + radius * 0.62 * math.sin(a), y + high + radius * 0.62 * math.cos(a)) for a in np.linspace(0, 2 * math.pi, 9)[:-1]], s - 1, s + 1), WOOD, f"{piece}/post/{k}")
        g.add(hull([(s - 0.09, y - 0.02, d + e * 0.75) for e in (-1, 1)] + [(s + 0.09, y - 0.02, d + e * 0.75) for e in (-1, 1)] + [(s - 0.09, y + 0.16, d + e * 0.7) for e in (-1, 1)] + [(s + 0.09, y + 0.16, d + e * 0.7) for e in (-1, 1)]), WOOD, f"{piece}/sole/{k}")
        for e in (-1, 1):
            g.add(hull([(s + a, y + b, d + e * c) for a in (-0.06, 0.06) for b, c in ((0.1, 0.62), (0.1, 0.48), (high - 0.1, 0.1), (high + 0.06, 0.1))]), WOOD, f"{piece}/stay/{k}")
    c = (s0 + s1) / 2
    half = (s1 - s0) / 2 - 0.13
    ring = [(radius * math.cos(a), radius * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 13)[:-1]]
    m = across([(b, a) for a, b in ring], -half, half) + across([(b * 0.5, a * 0.5) for a, b in ring], -half - 0.24, half + 0.24)
    for e in (-1, 1):
        for a in (0.3, 0.3 + math.pi / 2):
            v = np.array([math.cos(a), math.sin(a)])
            u = np.array([-v[1], v[0]])
            at = e * (half - 0.35)
            m = m + hull([(at + b, v[0] * 0.78 * f + u[0] * 0.035 * h, v[1] * 0.78 * f + u[1] * 0.035 * h) for b in (-0.035, 0.035) for f in (-1, 1) for h in (-1, 1)])
    for s in np.linspace(-half * 0.55, half * 0.55, 2):
        for j in range(5): m = m + across([(b * 1.22, a * 1.22) for a, b in ring], s - 0.17 + 0.07 * j, s - 0.17 + 0.07 * j + 0.055)
    q = np.array([[g.right[0], 0, g.out[0], 0], [0, 1, 0, 0], [g.right[1], 0, g.out[1], 0]], float)
    x, h, z = g.point(c, y + high, d)
    g.w.copy(f"{g.name}/{name}", m.transform(q), WOOD, [(x, h, z, 0, 0, 1)])


def rope(g, points, name, radius=0.03):
    q = np.array([[g.right[0], 0, g.out[0], 0], [0, 1, 0, 0], [g.right[1], 0, g.out[1], 0]], float)
    m = None
    for a, b in zip(points, points[1:]):
        a, b = np.array(a, float), np.array(b, float)
        e = (b - a) / np.linalg.norm(b - a)
        u = np.cross(e, (0, 0, 1.0) if abs(e[2]) < 0.9 else (1.0, 0, 0)); u /= np.linalg.norm(u); v = np.cross(e, u)
        c = hull([p + u * radius * math.cos(t) + v * radius * math.sin(t) for p in (a - e * 0.01, b + e * 0.01) for t in np.linspace(0, 2 * math.pi, 7)[:-1]])
        m = c if m is None else m + c
    x, y, z = g.point(0, 0, 0)
    g.w.copy(f"{g.name}/rope/{name}", m.transform(q), WOOD, [(x, y, z, 0, 0, 1)])


def boards(g, s0, s1, d0, d1, y, piece, thick=0.075, along="s", holes=(), wide=0.26, seat=0.3):
    r = g.w.rng(f"{g.name} {piece}")
    a, b = (d0, d1) if along == "s" else (s0, s1)
    x, k = a, 0
    while x < b - 0.02:
        e = min(b, x + wide * r.uniform(0.75, 1.25))
        if b - e < 0.12: e = b
        t = thick * r.uniform(0.85, 1.0)
        m = block(s0 - seat, s1 + seat, y - thick, y - thick + t, x, e + 0.002) if along == "s" else block(x, e + 0.002, y - thick, y - thick + t, d0 - seat, d1 + seat)
        for h in holes: m = m - h
        g.add(m, dict(side=WOOD, top=WOOD, bottom=WOOD), piece)
        x, k = e, k + 1


def beams(g, s0, s1, at, y, piece, wide=0.24, high=0.28, along="s", seat=0.32, corbel=False, holes=()):
    r = g.w.rng(f"{g.name} {piece}")
    for k, c in enumerate(at):
        w, h, sag = wide * r.uniform(0.88, 1.08) / 2, high * r.uniform(0.92, 1.05), r.uniform(0.0, 0.03)
        lo, hi = s0 - seat, s1 + seat
        m = (s0 + s1) / 2
        q = (lambda s, v, u: (s, v, c + u)) if along == "s" else (lambda s, v, u: (c + u, v, s))
        ring = lambda s, drop: [q(s, y - h - drop, -w), q(s, y - h - drop, w), q(s, y - drop, w), q(s, y - drop, -w)]
        cut = [q(s, y - h - drop + a, u) for s, drop in ((lo, 0), (hi, 0)) for a in (0, h) for u in (-w, w)]
        body = hull([q(s, v, u) for s in (lo, hi) for v in (y - h, y + 0.004) for u in (-w, w)])
        body = body - hull([q(m + e * (s1 - s0) * 0.5, y - h - 0.02, u) for e in (-1, 1) for u in (-w - 0.02, w + 0.02)] + [q(m + e * (s1 - s0) * 0.22, y - h + 0.0, u) for e in (-1, 1) for u in (-w - 0.02, w + 0.02)])
        for hole in holes: body = body - hole
        g.add(body, WOOD, f"{piece}/{k}")
        g.place("beam", f"{g.q['name']} {piece} {k}", *((s0, y - h, c) if along == "s" else (c, y - h, s0)), (1, 0) if along == "s" else (0, 1), (2 * w, h))
        if corbel:
            for e, x in ((1, s0), (-1, s1)):
                prof = [(x - e * 0.3, y - h - 0.36), (x + e * 0.06, y - h - 0.36), (x + e * 0.2, y - h - 0.22), (x + e * 0.24, y - h + 0.003), (x - e * 0.3, y - h + 0.003)]
                g.add(tunnel(prof if e > 0 else prof[::-1], c - w - 0.02, c + w + 0.02) if along == "s" else across([(a, b) for a, b in prof], c - w - 0.02, c + w + 0.02), "dressed", f"{piece}/corbel/{k}")


def murder(g, s, d, y0, y1, size=0.36, piece="murder", name=None):
    a, b = size / 2, size * 0.8
    ring = lambda q, y: [(s - q, y, d - q), (s + q, y, d - q), (s + q, y, d + q), (s - q, y, d + q)]
    g.cut(hull(ring(b, y0 - 0.02) + ring(a, y0 + 0.35)), "opening", piece)
    g.cut(hull(ring(a, y0 + 0.3) + ring(a, y1 + 0.1)), "opening", piece)
    g.place("hole", name or f"{g.q['name']} murder {s:.1f} {d:.1f}", s, y1, d, (0, 1), (size, size))


def ladder(g, s, d, y0, y1, face=(0, 1), lean=0.55, wide=0.42, piece="ladder"):
    f = np.array(face, float) / math.hypot(*face)
    r = np.array([f[1], -f[0]])
    q = lambda u, v, t: (s + r[0] * u + f[0] * t, v, d + r[1] * u + f[1] * t)
    high = y1 - y0
    for side in (-1, 1):
        u = side * wide / 2
        g.add(hull([q(u + a, y0 - 0.03, lean + b) for a in (-0.035, 0.035) for b in (0, 0.09)] + [q(u + a, y1 + 0.95, b - lean * 0.95 / high) for a in (-0.035, 0.035) for b in (0, 0.09)]), WOOD, piece)
    n = int(high / 0.28) + 3
    for k in range(1, n):
        y = y0 + 0.28 * k
        t = lean * (1 - (y - y0) / high)
        g.add(hull([q(u, y + a, t + 0.045 + b) for u in (-wide / 2, wide / 2) for a, b in ((-0.032, 0), (0.032, 0), (0, -0.032), (0, 0.032))]), WOOD, piece)
    g.place("ladder", f"{g.q['name']} {piece}", s, y0, d + 0, tuple(f), (wide, high))


def hearth(g, s, d, y, face, wide=1.1, high=1.05, deep=0.42, flue=None, piece="hearth"):
    f = np.array(face, float) / math.hypot(*face)
    r = np.array([f[1], -f[0]])
    q = lambda u, v, t: (s + r[0] * u - f[0] * t, y + v, d + r[1] * u - f[1] * t)
    g.cut(hull([q(u, v, t) for u in (-wide / 2, wide / 2) for v, t in ((0.0, -0.1), (0.0, deep), (high * 0.55, deep), (high, deep * 0.6), (high, -0.1))]), "opening", piece)
    if flue: g.cut(hull([q(u, v, t) for u in (-0.16, 0.16) for v, t in ((high * 0.8, 0.12), (high * 0.8, deep * 0.8), (flue, 0.16), (flue, 0.42))]), "opening", piece)
    for e in (-1, 1): g.add(hull([q(e * (wide / 2 + a), v, t) for a in (0.0, 0.2) for v in (0, high) for t in (-0.12, 0.2)]), "dressed", piece)
    g.add(hull([q(u, v, t) for u in (-wide / 2 - 0.24, wide / 2 + 0.24) for v, t in ((high - 0.002, -0.14), (high - 0.002, 0.2), (high + 0.26, 0.2), (high + 0.26, -0.10))]), "dressed", piece)
    g.add(hull([q(u, v, t) for u in (-wide / 2 - 0.15, wide / 2 + 0.15) for v in (-0.05, 0.05) for t in (-0.45, 0.1)]), "paving", piece)
    g.place("hearth", f"{g.q['name']} {piece}", s, y, d, tuple(f), (wide, high))


def bench(g, s0, s1, d0, d1, y, piece="bench", high=0.44):
    g.add(block(s0, s1, y - 0.05, y + high, d0, d1), dict(side="wall_face", top="dressed"), piece)


def slates(g, eave, ridge, piece, rows=None, thick=0.055, lap=0.028, kind="roof"):
    a, b = np.array(eave, float), np.array(ridge, float)
    rise = (np.linalg.norm(b - a, axis=1)).max()
    n = rows or max(3, int(rise / 0.30))
    e = np.cross(a[1] - a[0], b[0] - a[0]); e /= np.linalg.norm(e)
    if e[1] < 0: e = -e
    r = g.w.rng(f"{g.name} {piece}")
    for k in range(n):
        t0, t1 = k / n, min(1.0, (k + 1.12) / n)
        p = lambda i, t: a[i] + (b[i] - a[i]) * t
        w = r.uniform(-0.006, 0.006)
        ring = [p(0, t0), p(1, t0), p(1, t1), p(0, t1)]
        lift = [lap + thick + w, lap + thick - w, 0.012, 0.012]
        g.add(hull([q - e * 0.05 for q in ring] + [q + e * h for q, h in zip(ring, lift)]), dict(side=kind, top=kind, bottom=kind), piece)


def turned(m, s, y, d, face):
    f = np.array(face, float) / math.hypot(*face)
    r = np.array([f[1], -f[0]])
    return m.transform(np.array([[r[0], 0, f[0], s], [0, 1, 0, y], [r[1], 0, f[1], d]], float))


def doorway(g, s, d, face, y, wide, high, deep, piece="door", form="round", rise=0.14, reveal=0.32, leaf=True, turn=0.0, hinge=1, scope="built", name=None, bar=0, listed="door"):
    a = opening(wide, high, rise, form, 8, sink=0.0)
    b = opening(wide + 0.2, high + 0.12, rise, form, 8, sink=0.0)
    g.cut(turned(tunnel(a, -reveal - 0.01, 0.6), s, y, d, face), "opening", piece, scope)
    g.cut(turned(tunnel(b, -deep, -reveal), s, y, d, face), "opening", piece, scope)
    g.cut(turned(chamfer(a, 0.0, 0.05), s, y, d, face), "opening", piece)
    x, h, z = g.point(s, y, d)
    f = g.right * face[0] + g.out * face[1]
    if listed == "door": g.w.door(name or f"{g.q['name']} {piece} {y:.0f}", (x, h, z), tuple(f), (wide, high), -1 if bar else 0)
    else: g.w.place(listed, name or f"{g.q['name']} {piece} {y:.0f}", (x, h, z), tuple(f), (wide, high))
    if bar:
        for side, long in ((1, 1.3 if bar == 1 else bar), (-1, 0.2)):
            u, v = side * wide / 2, side * (wide / 2 + 0.1 + long)
            g.cut(turned(block(min(u, v), max(u, v), 0.97, 1.13, -reveal - 0.36, -reveal - 0.2), s, y, d, face), "opening", f"{piece}/barhole")
    if not leaf: return
    r = g.w.rng(f"{g.name} leaf {piece} {y:.2f} {s:.2f}")
    lo, hi = -wide / 2 - 0.05, wide / 2 + 0.05
    clip = tunnel(inset(a, -0.05), -1, 1) ^ block(lo, hi, 0.02, high + 0.04, -1, 1)
    m = None
    x = lo
    while x < hi - 0.02:
        e = min(hi, x + r.uniform(0.17, 0.27))
        if hi - e < 0.1: e = hi
        c = block(x + 0.002, e - 0.002, 0.02, high + 0.1, -0.06, -r.uniform(0, 0.006))
        m = c if m is None else m + c
        x = e
    for h in (0.28, high * 0.5, high - 0.42): m = m + block(lo, hi, h - 0.08, h + 0.08, -0.115, -0.058)
    m = m ^ clip
    for h in (0.28, high - 0.42):
        m = m + tunnel([(-hinge * v if hinge < 0 else v, u) for v, u in ((hi, h - 0.035), (hi, h + 0.035), (lo + 0.1, h + 0.02), (lo + 0.1, h - 0.02))][::(1 if hinge > 0 else -1)], -0.01, 0.02)
    f = np.array(face, float) / math.hypot(*face)
    q = np.array([f[1], -f[0]])
    pin = np.array([s, d]) + q * hinge * (wide / 2 + 0.05) - f * (reveal + 0.10)
    m = m.translate((-hinge * (wide / 2 + 0.05), 0, 0.10))
    m = turned(m, 0, 0, 0, face)
    x, h, z = g.point(pin[0], y, pin[1])
    w3 = np.array([[g.right[0], 0, g.out[0], 0], [0, 1, 0, 0], [g.right[1], 0, g.out[1], 0]], float)
    g.w.copy(f"{g.name}/{piece}/{y:.0f}/leaf", m.transform(w3), WOOD, [(x, h, z, turn, 0, 1)])


def window(g, s, d, face, y, wide, high, deep, piece="window", splay=0.35, bars=0, seats=False, form="round"):
    if form != "round":
        a, b = opening(wide, high, 0, "flat", sink=0.0), opening(wide + 2 * splay, high + 0.18, 0, "flat", sink=0.0)
        for m, kind in ((tunnel(a, -0.32, 0.5), "cut"), (flare(b, -deep, a, -0.30), "cut"), (chamfer(a, 0.0, 0.05), "cut")): g.cut(turned(m, s, y, d, face), "opening", piece)
        if form == "two": g.add(turned(block(-0.07, 0.07, -0.02, high + 0.02, -0.22, -0.06), s, y, d, face), "dressed", piece + "/post")
        return g.place("window", f"{g.q['name']} {piece} {s:.1f} {y:.1f}", s, y, d, tuple(face), (wide, high))
    a = opening(wide, high, wide * 0.42, "round", 8, sink=0.0)
    b = opening(wide + 2 * splay, high + 0.25, 0.3, "round", 8, sink=0.0)
    g.cut(turned(tunnel(a, -0.32, 0.5), s, y, d, face), "opening", piece)
    g.cut(turned(flare(a, -0.31, inset(a, -0.0), -0.30), s, y, d, face), "opening", piece)
    g.cut(turned(flare(b, -deep, a, -0.30), s, y, d, face), "opening", piece)
    g.cut(turned(chamfer(a, 0.0, 0.06), s, y, d, face), "opening", piece)
    g.place("window", f"{g.q['name']} {piece} {s:.1f} {y:.1f}", s, y, d, tuple(face), (wide, high))


def radial(s0, d0, r):
    def face(s, y, wide, high, deep):
        a = s / r
        return turned(block(-wide / 2, wide / 2, 0, high, -deep, 0.3), s0 + r * math.sin(a), y, d0 + r * math.cos(a), (math.sin(a), math.cos(a)))
    return face


def ringpath(s, d, r, back, sides=24, close=True):
    p = [(s + r, back), (s + r, d)] + [(s + r * math.cos(a), d + r * math.sin(a)) for a in np.linspace(0, math.pi, sides + 1)[1:-1]] + [(s - r, d), (s - r, back)]
    return p + [p[0]] if close else p


def chimney(g, s, d, y0, y1, wide=0.95, deep=0.8, flue=0.28, piece="chimney", style="slab"):
    g.add(block(s - wide / 2, s + wide / 2, y0 - 0.3, y1, d - deep / 2, d + deep / 2), piece=piece)
    if style != "slab":
        top = y1
        if style == "rim":
            for lo, hi, out in ((y1 - 0.42, y1 - 0.30, 0.05), (y1 - 0.02, y1 + 0.14, 0.08)): g.add(block(s - wide / 2 - out, s + wide / 2 + out, lo, hi, d - deep / 2 - out, d + deep / 2 + out), "dressed", piece)
            top = y1 + 0.14
        elif style == "pot":
            g.add(hull([(s + a * (wide / 2 + o), y, d + b * (deep / 2 + o)) for a in (-1, 1) for b in (-1, 1) for y, o in ((y1 - 0.02, 0.05), (y1 + 0.07, 0.05), (y1 + 0.18, -0.12))]), "dressed", piece)
            g.add(drum(s, d, 0.215, y1 + 0.1, y1 + 0.62, 0.175, sides=14) + drum(s, d, 0.205, y1 + 0.55, y1 + 0.64, sides=14), "dressed", piece)
            top = y1 + 0.64
        elif style == "tent":
            g.add(block(s - wide / 2 - 0.06, s + wide / 2 + 0.06, y1 - 0.02, y1 + 0.11, d - deep / 2 - 0.06, d + deep / 2 + 0.06), "dressed", piece)
            for e in (-1, 1): g.add(across([(d + e * (deep / 2 + 0.0), y1 + 0.09), (d + e * (deep / 2 - 0.13), y1 + 0.09), (d - e * 0.05, y1 + 0.52), (d - e * 0.05, y1 + 0.63)][::e], s - wide / 2 - 0.02 * (e > 0), s + wide / 2 + 0.03 * (e > 0)), "dressed", piece)
            top = y1 + 0.2
        elif style == "open":
            r = g.w.rng(f"{g.name} {piece} head")
            for k, (a, b) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1))): g.add(block(min(s + a * wide / 2, s + a * 0.02), max(s + a * wide / 2, s + a * 0.02), y1 - 0.05, y1 + (0.32, 0.12, 0.05, 0.24)[k] + r.uniform(-0.02, 0.02), min(d + b * deep / 2, d + b * 0.02), max(d + b * deep / 2, d + b * 0.02)), dict(side="wall_face", top="rubble"), piece)
            top = y1 + 0.5
        return g.cut(block(s - flue / 2, s + flue / 2, y0 - 1.0, top + 0.1, d - flue / 2, d + flue / 2), "opening", piece)
    g.add(block(s - wide / 2 - 0.07, s + wide / 2 + 0.07, y1 - 0.02, y1 + 0.13, d - deep / 2 - 0.07, d + deep / 2 + 0.07), "dressed", piece)
    for e in (-1, 1): g.add(block(s + e * (wide / 2 - 0.1) - 0.09, s + e * (wide / 2 - 0.1) + 0.09, y1 + 0.1, y1 + 0.42, d - 0.13, d + 0.13), "dressed", piece)
    g.add(block(s - wide / 2 - 0.02, s + wide / 2 + 0.02, y1 + 0.4, y1 + 0.5, d - 0.3, d + 0.3), "dressed", piece)
    g.cut(block(s - flue / 2, s + flue / 2, y0 - 1.0, y1 + 0.25, d - flue / 2, d + flue / 2), "opening", piece)


def kerbs(g, s, d0, d1, line, foot, side, high=0.42, wide=0.42, piece="kerb", gone=0.08):
    r = g.w.rng(f"{g.name} {piece} {side} {d0:.1f}")
    x = d0
    while x < d1 - 0.05:
        e = min(d1, x + r.uniform(0.7, 1.45))
        if d1 - e < 0.4: e = d1
        if r.random() > gone:
            a, b = s, s + side * wide * r.uniform(0.9, 1.08)
            h = high * r.uniform(0.82, 1.12)
            t = r.uniform(-0.03, 0.03)
            p = [(u, v, w) for w in (x + 0.004, e - 0.004) for u, v in ((a, line(w) - 0.5), (b, line(w) - 0.5), (a + side * 0.03, line(w) + h + t), (b - side * 0.05, line(w) + h - 0.05 + t))]
            g.add(hull(p), "dressed", piece)
        x = e


def crack(g, points, d, piece="crack", wide=(0.05, 0.10), deep=0.22, sign=1, course=0.3):
    r = g.w.rng(f"{g.name} {piece} {points[0][0]:.2f}")
    p = np.array(points, float)
    seg = np.hypot(*(p[1:] - p[:-1]).T)
    at = np.concatenate([[0], np.cumsum(seg)])
    n = max(3, int(at[-1] / course))
    spots = [(np.interp(t, at, p[:, 0]) + r.uniform(-0.07, 0.07), np.interp(t, at, p[:, 1])) for t in np.linspace(0, at[-1], n + 1)]
    for k, (a, b) in enumerate(zip(spots, spots[1:])):
        w = wide[0] + (wide[1] - wide[0]) * k / n
        lo, hi = min(a[1], b[1]), max(a[1], b[1])
        d0, d1 = min(d - sign * deep, d + sign * 0.3), max(d - sign * deep, d + sign * 0.3)
        g.cut(block(a[0] - w / 2, a[0] + w / 2, lo - w / 2, hi + w / 2, d0, d1), "opening", piece)
        x0, x1 = min(a[0], b[0]), max(a[0], b[0])
        if x1 - x0 > 0.03: g.cut(block(x0 - w / 2, x1 + w / 2, b[1] - w * 0.35, b[1] + w * 0.35, d0, d1), "opening", piece)


def upright(ss, ys, face, back):
    m = sheet(ss, ys, lambda s, y: face(s, y), back)
    return m.transform(np.array([[1, 0, 0, 0], [0, 0, 1, 0], [0, 1, 0, 0]], float)) if False else Manifold(Mesh(np.asarray([(q[0], q[2], q[1]) for q in np.asarray(m.to_mesh().vert_properties)[:, :3]], np.float32), np.asarray(m.to_mesh().tri_verts)[:, ::-1].astype(np.uint32)))


def framed(g, a, b, y0, y1, piece, posts=1.35, wide=0.2, thick=0.18, panel=0.09, doors=(), windows=(), braces=True, boarded=True):
    a, b = np.array(a, float), np.array(b, float)
    long = np.hypot(*(b - a)); e = (b - a) / long; v = np.array([e[1], -e[0]])
    r = g.w.rng(f"{g.name} {piece}")
    q = lambda u0, u1, h0, h1, t0, t1: hull([(a[0] + e[0] * u + v[0] * t, h, a[1] + e[1] * u + v[1] * t) for u in (u0, u1) for h in (h0, h1) for t in (t0, t1)])
    put = lambda m, name: g.add(m, WOOD, f"{piece}/{name}")
    base = q(0, long, y0 - 0.02, y0 + 0.2, -thick, 0.0)
    for c, w, lo, hi in doors:
        if lo < y0 + 0.15: base = base - q(c - w / 2, c + w / 2, lo, hi, -1, 1)
    put(base, "sill")
    put(q(0, long, y1 - 0.2, y1, -thick, 0.0), "plate")
    n = max(1, int(round(long / posts)))
    at = [wide / 2] + [long * k / n + r.uniform(-0.08, 0.08) for k in range(1, n)] + [long - wide / 2]
    gaps = [(c - w / 2, c + w / 2, lo, hi) for c, w, lo, hi in list(doors) + list(windows)]
    at = [u for u in at if not any(c0 - 0.05 < u < c1 + 0.05 for c0, c1, _, _ in gaps)] + [x for c0, c1, _, _ in gaps for x in (c0 - 0.08, c1 + 0.08)]
    at.sort()
    for k, u in enumerate(at): put(q(max(0, u - wide / 2), min(long, u + wide / 2), y0 + 0.18, y1 - 0.18, -thick + 0.005, -0.005), f"post{k}")
    mid = y0 + (y1 - y0) * 0.5
    void = [q(c0, c1, lo, hi, -1, 1) for c0, c1, lo, hi in gaps]
    rail = q(0.1, long - 0.1, mid - 0.08, mid + 0.08, -thick + 0.02, -0.02)
    for m in void: rail = rail - m
    put(rail, "rail")
    for c0, c1, lo, hi in gaps:
        put(q(c0 - 0.1, c1 + 0.1, hi, hi + 0.14, -thick + 0.012, -0.012), "head")
        if lo > y0 + 0.3: put(q(c0 - 0.1, c1 + 0.1, lo - 0.12, lo, -thick + 0.012, -0.012), "seat")
    if braces and n > 1:
        for u, s in ((at[0], 1), (at[-1], -1)): put(hull([(a[0] + e[0] * x + v[0] * t, h, a[1] + e[1] * x + v[1] * t) for x, h in ((u, y0 + 0.15), (u + s * 0.16, y0 + 0.15), (u + s * 0.85, y1 - 0.15), (u + s * 0.69, y1 - 0.15)) for t in (-thick + 0.03, -0.03)]), "brace")
    if boarded:
        u = 0.02
        while u < long - 0.03:
            w = min(long - 0.02, u + r.uniform(0.2, 0.32))
            if long - 0.02 - w < 0.1: w = long - 0.02
            m = q(u, w + 0.002, y0 + 0.1, y1 - 0.1, -0.045 - panel + r.uniform(0, 0.02), -0.045 + r.uniform(-0.012, 0.012))
            for c in void: m = m - c
            put(m, "boards")
            u = w


def gabled(g, s0, s1, d0, d1, eave, ridge, piece, along="s", over=0.35, end=0.25, kind="roof", thick=0.12, rafters=0.9, sag=0.05):
    turn = (lambda u, y, v: (u, y, v)) if along == "s" else (lambda u, y, v: (v, y, u))
    a0, a1, b0, b1 = (s0, s1, d0, d1) if along == "s" else (d0, d1, s0, s1)
    mid = (b0 + b1) / 2
    slope = (ridge - eave) / (mid - b0)
    low = eave - over * slope
    us = np.linspace(a0 - end, a1 + end, 5)
    dip = [0, 0.7, 1.0, 0.6, 0]
    for side, b in ((0, b0 - over), (1, b1 + over)):
        for k in range(4):
            u, v = us[k], us[k + 1]
            p, q = sag * dip[k], sag * dip[k + 1]
            g.add(hull([turn(u, low - p * 0.3, b), turn(v, low - q * 0.3, b), turn(u, ridge - p, mid), turn(v, ridge - q, mid), turn(u, low - thick - p * 0.3, b), turn(v, low - thick - q * 0.3, b), turn(u, ridge - thick * 1.3 - p, mid), turn(v, ridge - thick * 1.3 - q, mid)]), dict(side=WOOD, top=kind, bottom=WOOD), piece)
            e, r_ = [turn(u, low - p * 0.3, b), turn(v, low - q * 0.3, b)], [turn(u, ridge - p, mid), turn(v, ridge - q, mid)]
            if (side == 0) == (along == "s"): e, r_ = e[::-1], r_[::-1]
            slates(g, e, r_, f"{piece}/slate/{side}", kind=kind)
        n = int((a1 - a0) / rafters)
        for u in np.linspace(a0 + 0.1, a1 - 0.1, n + 1):
            g.add(hull([turn(u + x, y, v) for x in (-0.06, 0.06) for y, v in ((low - thick - 0.13, b + (0.03 if side == 0 else -0.03)), (low - thick + 0.03, b + (0.03 if side == 0 else -0.03)), (ridge - thick - 0.28, mid), (ridge - thick - 0.05, mid))]), WOOD, f"{piece}/rafter")
    for k in range(4):
        u, v = us[k], us[k + 1]
        p, q = sag * dip[k], sag * dip[k + 1]
        g.add(hull([turn(x, ridge - t + h, mid + w) for x, t in ((u, p), (v + 0.01, q)) for h, w in ((-0.03 - 0.2 * slope, -0.2), (0.06 - 0.2 * slope, -0.21), (0.12, -0.07), (0.12, 0.07), (0.06 - 0.2 * slope, 0.21), (-0.03 - 0.2 * slope, 0.2))]), kind, f"{piece}/ridge")


def hoarding(g, s0, s1, d, y, piece, reach=1.15, high=2.0, bays=None, roof=True, start=0):
    r = g.w.rng(f"{g.name} {piece}")
    n = bays or max(1, int(round((s1 - s0) / 1.45)))
    at = np.linspace(s0 + 0.1, s1 - 0.1, n + 1)
    for k, s in enumerate(at):
        name = f"{piece}/{start + min(k, n - 1)}"
        g.add(block(s - 0.1, s + 0.1, y - 0.24, y, d - 0.9, d + reach + 0.12), WOOD, name)
        g.add(hull([(s + a, h, t) for a in (-0.075, 0.075) for h, t in ((y - 1.25, d - 0.1), (y - 1.02, d - 0.1), (y - 0.22, d + reach - 0.1), (y - 0.22, d + reach - 0.32))]), WOOD, name)
        g.add(block(s - 0.08, s + 0.08, y - 0.01, y + high, d + reach - 0.14, d + reach + 0.02), WOOD, name)
        if roof: g.add(hull([(s + a, h, t) for a in (-0.06, 0.06) for h, t in ((y + high - 0.1, d + reach + 0.02), (y + high + 0.05, d + reach + 0.02), (y + high + 0.5, d - 0.05), (y + high + 0.65, d - 0.05))]), WOOD, name)
    for k, (a, b) in enumerate(zip(at, at[1:])):
        name = f"{piece}/{start + k}"
        g.add(block(a, b, y - 0.002, y + 0.07, d + 0.42, d + reach + 0.05), WOOD, name)
        g.add(block(a, b, y - 0.002, y + 0.07, d - 0.1, d + 0.1), WOOD, name)
        x = a - (0.1 if k == 0 else 0)
        end = b + (0.1 if k == n - 1 else 0)
        slot = (a + b) / 2
        while x < end - 0.02:
            w = min(end, x + r.uniform(0.19, 0.3))
            if end - w < 0.1: w = end
            top = y + high + 0.02 + r.uniform(-0.03, 0.03)
            m = block(x, w + 0.002, y - 0.14 - r.uniform(0, 0.08), top, d + reach + 0.015, d + reach + 0.08 + r.uniform(0, 0.012))
            m = m - block(slot - 0.05, slot + 0.05, y + 0.95, y + 1.6, d, d + reach + 1)
            g.add(m, WOOD, name)
            x = w
        g.place("slit", f"{g.q['name']} {piece} {k}", slot, y + 0.95, d + reach, (0, 1), (0.1, 0.65))
        if roof:
            slates(g, [(b + 0.12, y + high + 0.06, d + reach + 0.3), (a - 0.12, y + high + 0.06, d + reach + 0.3)], [(b + 0.12, y + high + 0.72, d - 0.1), (a - 0.12, y + high + 0.72, d - 0.1)], name, rows=4, thick=0.05)


def crowsteps(g, axis0, axis1, d0, d1, eave, ridge, piece, steps_=6, cap=0.13, foot=None, along="s"):
    put = block if along == "s" else (lambda a, b, y0, y1, c, d: block(c, d, y0, y1, a, b))
    mid, half = (axis0 + axis1) / 2, (axis1 - axis0) / 2
    for k in range(steps_):
        w = half * (1 - k / steps_)
        lo, hi = eave + (ridge - eave) * k / steps_, eave + (ridge - eave) * (k + 1) / steps_ + 0.16
        g.add(put(mid - w, mid + w, (foot if foot is not None and k == 0 else lo - 0.05), hi, d0, d1), dict(side="wall_face", top="wall_top"), piece)
        for e in (-1, 1):
            a, b = mid + e * (w + 0.05), mid + e * max(0, w - half / steps_ - 0.02)
            g.add(put(min(a, b), max(a, b), hi - 0.002, hi + cap, d0 - 0.05, d1 + 0.05), "dressed", f"{piece}/cap/{k}")


def boxdrop(g, s, d, y, piece, wide=1.9, reach=0.75, high=2.1, thick=0.3, roof=True):
    n = 3
    for k, c in enumerate(np.linspace(s - wide / 2 + 0.14, s + wide / 2 - 0.14, n)):
        for j, (out, low) in enumerate(((reach * 0.5, 0.75), (reach + thick * 0.4, 0.38))):
            prof = [(d - 0.4, y - low), (d - 0.4, y - low + 0.39), (d + out, y - low + 0.39), (d + out, y - low + 0.18), (d + out * 0.75, y - low)]
            g.add(across(prof, c - 0.14, c + 0.14), "dressed", f"{piece}/corbel/{k}")
    shell = block(s - wide / 2, s + wide / 2, y - 0.02, y + high, d - 0.2, d + reach + thick) - block(s - wide / 2 + 0.24, s + wide / 2 - 0.24, y - 1, y + high - 0.2, d - 1, d + reach)
    shell = shell - block(s - 0.05, s + 0.05, y + 0.8, y + 1.5, d, d + reach + 1)
    for e in (-1, 1): shell = shell - block(s + e * wide / 2 - 0.4, s + e * wide / 2 + 0.4, y + 0.85, y + 1.45, d + reach * 0.45, d + reach * 0.45 + 0.09)
    g.add(shell, dict(side="wall_face", top="dressed", bottom="dressed"), piece)
    for c in np.linspace(s - wide / 2 + 0.14, s + wide / 2 - 0.14, n)[1:-1]: g.add(block(c - 0.12, c + 0.12, y - 0.02, y + 0.16, d - 0.2, d + reach + 0.05), "dressed", piece)
    if roof: g.add(hull([(s + e * (wide / 2 + 0.08), h, t) for e in (-1, 1) for h, t in ((y + high - 0.01, d - 0.1), (y + high + 0.55, d - 0.1), (y + high - 0.01, d + reach + thick + 0.1), (y + high + 0.09, d + reach + thick + 0.1))]), dict(side="dressed", top="dressed", bottom="dressed"), piece)
    g.place("hole", f"{g.q['name']} {piece}", s, y, d + reach / 2, (0, 1), (wide - 0.5, reach))

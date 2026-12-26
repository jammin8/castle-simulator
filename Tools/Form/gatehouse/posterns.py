from gateparts import *
from world import ROOT
import json, os
import plan


def postern_road(g):
    ways = json.load(open(os.path.join(ROOT, "ways.json")))["ways"]
    planned = [q[:2] for q in next(r["points"] for r in plan.ROADS if r["name"] == "postern")[4:8]]
    trodden = [q[:2] for q in next(r["points"] for r in ways if r["id"] == "postern-path") if -61 < q[0] and q[1] < -23.5][:3]
    for line in (planned, trodden):
        pts = [g.local((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)) for a, b in zip(line, line[1:]) for t in np.linspace(0, 1, 7)[:-1]]
        yield from zip(pts, pts[1:])


ROCK = dict(side="cliff", top="slab", bottom="cliff")
TREAD = dict(side="dressed", top="step", bottom="dressed")
WAY, TALL = 1.3, 2.2
OLD, PEAK = 2.2, 2.8
TURN = (48.5, -34.6)
LONG, HIGH, STOUT = 3.0, 2.5, 0.6
ROUND = 1.32


def bore(sections):
    q = sorted(sections, key=lambda v: v[0])
    n, last = len(q[0][1]), (len(q) - 1) * len(q[0][1])
    faces = []
    for k in range(len(q) - 1):
        for i in range(n):
            j, a, b = (i + 1) % n, k * n, (k + 1) * n
            faces += [(a + i, a + j, b + j), (a + i, b + j, b + i)]
    faces += [(i, k, j) for i, j, k in fan(q[0][1])] + [(last + i, last + j, last + k) for i, j, k in fan(q[-1][1])]
    return solid([(s, y, d) for d, poly in q for s, y in poly], faces)


def shrink(poly, by):
    p = np.array(poly, float)
    if sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, np.roll(p, -1, 0))) < 0: p = p[::-1]
    out = []
    for i in range(len(p)):
        e, f = p[i] - p[i - 1], p[(i + 1) % len(p)] - p[i]
        e, f = e / np.hypot(*e), f / np.hypot(*f)
        m, q = np.array([-e[1], e[0]]), np.array([-f[1], f[0]])
        out.append(p[i] + (m + q) / max(0.5, 1 + float(m @ q)) * by)
    return [tuple(v) for v in out]


def stone(r, poly, back, front, soft=0.022, rock=0.012):
    way, p = 1 if front > back else -1, [(s, y, back) for s, y in poly]
    for s, y in shrink(poly, 0.002): p.append((s, y, front - way * soft * r.uniform(0.7, 1.5)))
    for s, y in shrink(poly, soft): p.append((s + r.uniform(-0.3, 0.3) * soft, y + r.uniform(-0.3, 0.3) * soft, front + r.uniform(-rock, rock)))
    return hull(p)


def rect4(a, b, c, e, r=None, j=0.0):
    q = [(a, c), (b, c), (b, e), (a, e)]
    return q if r is None else [(x + r.uniform(-j, j), y) for x, y in q]


def ring(g, name, r, half, rise, spring, thick, back, front, count, mid=0.0, uneven=0.12, soft=0.026, rock=0.012, gone=()):
    radius = (half * half + rise * rise) / (2 * rise)
    reach = math.asin(min(1, half / radius)) if rise <= half else math.pi - math.asin(half / radius)
    w = np.array([r.uniform(0.72, 1.28) for _ in range(count)])
    at = -reach + 2 * reach * np.concatenate([[0], np.cumsum(w)]) / w.sum()
    spot = lambda a, q: (mid + q * math.sin(a), spring + rise - radius + q * math.cos(a))
    for k, (a, b) in enumerate(zip(at, at[1:])):
        t = thick * r.uniform(1 - uneven, 1 + uneven)
        m = (a + b) / 2
        poly = [spot(a, radius), spot(a, radius + t), spot(m, radius + t * 1.02), spot(b, radius + t), spot(b, radius)]
        if k in gone: poly = [(x + 0.012, y - 0.035) for x, y in poly]
        g.add(stone(r, poly, back, front + r.uniform(-rock, rock), soft, rock * 0.7), "dressed", f"{name}/{k}")


def worn(r, line, path, deep, wide, wave=0.008):
    p, seen = np.array(path, float), {}
    def top(s, d):
        key = (round(s, 3), round(d, 3))
        if key not in seen:
            q, near = np.array([s, d]), 9.0
            for a, b in zip(p, p[1:]):
                t = min(1, max(0, float((q - a) @ (b - a) / ((b - a) @ (b - a)))))
                near = min(near, float(np.hypot(*(q - a - (b - a) * t))))
            seen[key] = line(s, d) - deep * math.exp(-(near / wide) ** 2) + r.uniform(-wave, wave)
        return seen[key]
    return top


def crag(g, piece, inside, p0, p1, q0, q1, low, high, big=1.0, start=-99):
    r = g.w.rng(f"{g.name} {piece}")
    def lines(a, b):
        out = [a - r.uniform(0, 0.8)]
        while out[-1] < b: out.append(out[-1] + r.uniform(0.75, 2.1) * big)
        return out
    turn, tilt = lambda x, y: (x * 0.65 + y * 0.76, -x * 0.76 + y * 0.65), lambda s, d: 0.108 * s + 0.171 * d
    c, thin, under = low, False, 0.1
    ps, qs = lines(p0, p1), lines(q0, q1)
    while c < high:
        up = c + (r.uniform(0.14, 0.24) if thin else r.uniform(0.7, 1.7) * big)
        if big > 1: up = min(up, high)
        if not thin and r.random() < 0.6: ps, qs = lines(p0, p1), lines(q0, q1)
        held = lambda x, y: (lambda s, d: inside(s, c + (up - c) * 0.6 + tilt(s, d), d))(*turn(x, y))
        cells = [(i, j) for i in range(len(ps) - 1) for j in range(len(qs) - 1) if held((ps[i] + ps[i + 1]) / 2, (qs[j] + qs[j + 1]) / 2)]
        for i, j in cells:
            w, e, n, o = ((i - 1, j) not in cells, (i + 1, j) not in cells, (i, j - 1) not in cells, (i, j + 1) not in cells)
            x, y, a, b = (ps[i] + ps[i + 1]) / 2, (qs[j] + qs[j + 1]) / 2, (ps[i + 1] - ps[i]) / 2, (qs[j + 1] - qs[j]) / 2
            far = lambda f, u, v: 1.0 if not f else max([0.55] + [k for k in (0.7, 0.85, 1.0, 1.15) if held(x + u * a * k, y + v * b * k)])
            skin = [(0.12 if thin else 0.0) + r.uniform(-0.07, 0.07) if f else -0.07 for f in (w, e, n, o)]
            x0, x1, y0, y1 = x - a * far(w, -1, 0) + skin[0], x + a * far(e, 1, 0) - skin[1], y - b * far(n, 0, -1) + skin[2], y + b * far(o, 0, 1) - skin[3]
            corners = [(x0, y0, 1, 1, w, n), (x1, y0, -1, 1, e, n), (x1, y1, -1, -1, e, o), (x0, y1, 1, -1, w, o)]
            drop, out = 0.0 if thin or r.random() < 0.45 else r.uniform(0.06, 0.30), [k for k, q in enumerate(corners) if q[4] and q[5]]
            torn = out[int(r.integers(0, len(out)))] if out and not thin and r.random() < 0.7 * big else -1
            points = []
            for k, (x, y, u, v, f, h) in enumerate(corners):
                points.append((x, y, c - under) if big == 1 else (x - u * f * 0.22, y - v * h * 0.22, c - 2.8))
                m, q = r.uniform(0.0, 0.06) * f, r.uniform(0.0, 0.06) * h
                if k == torn:
                    a, b, z = r.uniform(0.2, 0.55) * (x1 - x0) * big, r.uniform(0.2, 0.55) * (y1 - y0) * big, r.uniform(0.25, 0.9) * (up - c)
                    points += [(x + u * m, y + v * q, up - drop - z), (x + u * a, y, up - drop), (x, y + v * b, up - drop)]
                else: points += [(x + u * m, y + v * q, up - drop - (r.uniform(0.02, 0.09) if f or h else 0)), (x + u * (m + 0.05 * f), y + v * (q + 0.05 * h), up - drop)]
            if up > start: g.add(hull([(*(lambda s, d: (s, z + tilt(s, d), d))(*turn(x, y)),) for x, y, z in points]), ROCK, piece)
        c, thin, under = up, not thin and r.random() < 0.55, 0.02 if thin else 0.4


def pole(a, b, radius=0.045, sides=7):
    a, b = np.array(a, float), np.array(b, float)
    e = (b - a) / np.linalg.norm(b - a)
    u = np.cross(e, (0, 1.0, 0) if abs(e[1]) < 0.9 else (1.0, 0, 0))
    u /= np.linalg.norm(u)
    v = np.cross(e, u)
    return hull([p + (u * math.cos(t) + v * math.sin(t)) * q for p, q in ((a, radius), (b, radius * 0.86)) for t in np.linspace(0, 2 * math.pi, sides + 1)[:-1]])


def loop(s, y, d, face, high, deep, splay, wide=0.07, plunge=0.25, rise=0.15):
    f = np.array(face, float) / math.hypot(*face)
    r = np.array([f[1], -f[0]])
    q = lambda u, v, t: (s + r[0] * u - f[0] * t, y + v, d + r[1] * u - f[1] * t)
    throat = [q(e * wide / 2, v, t) for e in (-1, 1) for v, t in ((-plunge, -0.6), (0, 0.14), (high, 0.14), (high, -0.6))]
    room = [q(e * wide / 2, v, 0.12) for e in (-1, 1) for v in (0, high)] + [q(e * splay / 2, v, deep) for e in (-1, 1) for v in (rise, high + 0.18)]
    return hull(throat), hull(room)


LIP, DOOR, INNER = 2.42, 0.74, -1.95
SCREEN = (-4.1, -3.45)
SHELF = -0.04


def front3(y):
    return LIP - 0.06 * max(0.0, y)


def rockface(s, y, d):
    if d < 1.2: return False
    if y > -0.5:
        top = 3.95 - 1.1 * max(0, d - 2.4) - 1.5 * max(0, s + 1.7) - 0.85 * max(0, -2.5 - s)
        return -4.9 < s < -0.75 and d < 5.0 - 0.45 * max(0, -2.2 - s) and y < top
    if s < 0.35: return s > -4.7 + 0.06 * y and d < 5.15 - 0.2 * y - 0.45 * max(0, -2.2 - s)
    return y < -2.6 and s < 2.5 and d < 4.1 - 0.28 * (y + 2.6)


def rubbleface(g, r):
    y, k, top = -1.9, 0, 3.82
    while y < top - 0.01:
        h = r.uniform(0.2, 0.42)
        if top - y - h < 0.2: h = top - y
        a, b = -1.95 + 0.1 * max(0, y - 1) + r.uniform(-0.08, 0.08), 2.26 - 0.17 * max(0, y - 1.7) + r.uniform(-0.07, 0.07) + (0.07 if k % 2 else -0.05)
        e = r.uniform(0.05, 0.13)
        g.add(hull([(s, v, 1.0) for s in (a, b + 0.06) for v in (y, y + h)] + [(s, v, front3(v) - 0.16) for s in (a, b + 0.03) for v in (y, y + h)] + [(s, v, front3(v)) for s, v in ((a, y), (a, y + h), (b - e, y), (b - e * r.uniform(0.6, 1.3), y + h))]), piece="face")
        y, k = y + h, k + 1
    s, k = -1.62, 0
    while s < 1.72:
        e = s + r.uniform(0.48, 0.92)
        if 1.78 - e < 0.4: e = 1.78
        u, t = r.uniform(-0.03, 0.03), r.uniform(-0.03, 0.03)
        g.add(hull([(x, y, d) for x in (s, e) for y, d in ((3.76, 1.3), (3.76, front3(3.8) + 0.05 + t), (3.86 + u, front3(3.8) + 0.07 + t), (4.27 + u, 1.62), (4.27 + u, 1.3))]), "wall_top", f"face/cap/{k}")
        s, k = e, k + 1


def shepherd_shell(g, W, foot):
    r = g.w.rng("shepherd shell")
    g.add(block(-2.1, 2.05, foot, 4.35, -1.6, 1.72), WALKED, "body")
    rubbleface(g, r)
    crag(g, "rock", rockface, -7.0, -0.2, -3.4, 5.6, foot - 0.8, 4.0, start=-1.7)
    crag(g, "rock/low", lambda s, y, d: rockface(s, min(y, -0.6) - 1.5, d), -7.0, -0.2, -3.4, 5.6, foot - 0.8, -0.95, 1.5)
    for (a, b), (c, e) in postern_road(g):
        n = np.array([b - e, c - a]) / math.hypot(c - a, e - b)
        g.cut(hull([(s + n[0] * k, g.ground(s, d) + v, d + n[1] * k) for s, d in ((a, b), (c, e)) for k in (-1.05, 1.05) for v in (-0.2, 2.7)]), "cut", "rock/road")
    for k, (y0, y1, a, e, f) in enumerate(((-1.3, 0.92, -2.35, 2.96, 0.0), (0.84, 1.10, -2.2, 2.84, 0.05), (1.02, 2.235, -2.3, 2.93, 0.02))): g.add(hull([(s, y + 0.108 * (s + 1.0) * (y < 2.2), d) for y in (y0, y1) for s, d in ((a, 1.2), (-0.6, 1.2), (-0.6, e - 0.32 - f), (-1.0 - f, e), (-1.75, e + 0.05 - f), (a, e - 0.25))]), ROCK, f"rock/cheek/{k}")
    g.add(hull([(s, y, d) for s, y, d in ((-2.4, 1.7, 1.2), (-1.37, 1.7, 1.2), (-1.37, 1.7, 2.80), (-1.8, 1.7, 2.93), (-2.4, 1.7, 2.72), (-1.37, 2.72, 1.2), (-1.38, 2.62, 2.55), (-1.60, 2.50, 2.83), (-2.05, 2.86, 2.66), (-2.4, 2.98, 2.2), (-2.4, 3.05, 1.2))]), ROCK, "rock/cheek")
    g.cut(hull([(-1.13, SHELF, 2.72), (-1.26, SHELF, 3.6), (-1.20, SHELF, 5.9), (3.2, SHELF, 5.9), (3.2, SHELF, 2.72), (-1.30, 6, 2.74), (-1.55, 6, 3.6), (-1.5, 6, 5.9), (3.2, 6, 5.9), (3.2, 6, 2.72)]), "cut", "shelf")
    g.cut(block(-0.34, 1.6, -0.10, 0.6, 2.52, 5.9), "cut", "shelf")
    g.cut(block(-1.1, 1.64, -0.11, 2.3, 2.45, 5.6), "cut", "shelf", "rest")
    g.cut(block(0.22, 2.6, -2.80, -1.7, 2.9, 5.6), "cut", "seat")
    left = [(1.0, -0.82, -0.86, -0.90, -0.82), (1.75, -0.96, -1.04, -1.00, -0.84), (2.5, -0.98, -1.06, -0.98, -0.82), (3.3, -1.25, -1.36, -1.28, -1.0)]
    hewn = lambda k: [(d, [(a, -0.3), (0.1, -0.3), (0.1, 2.2 + 0.03 * i), (e, 2.2 + 0.03 * i), (c, 1.62), (b, 0.72)]) for i, (d, a, b, c, e) in enumerate(left)][k:]
    g.cut(bore(hewn(0)), "cut", "jamb", "built")
    g.cut(block(-0.2, 0.84, -0.3, 2.23, 1.0, 3.3) + block(-0.8, 0.84, 2.1, 2.29, 1.0, 1.46), "opening", "throat", "built")
    g.cut(block(-0.755, 0.755, -0.3, 2.2, 0.70, 1.05), "opening", "frame", "built")
    g.cut(block(-0.99, -0.74, 0.12, 1.62, DOOR - 0.22, DOOR + 0.03), "opening", "hingecase", "built")
    g.cut(block(-1.04, 0.98, -0.3, 2.46, 0.05, DOOR), "opening", "passage", "built")
    for a, b, h, e in ((-0.62, 0.052, 2.55, 0.0), (-1.24, -0.618, 2.44, 0.03), (-2.4, -1.238, 2.36, 0.0)): g.cut(block(-1.02 + e, 0.96 - e, -0.3, h, a, b), "opening", "passage", "built")
    g.cut(block(0.9, 1.92, -0.3, 1.72, -1.42, 0.12) + block(0.9, 1.92, 1.70, 2.02, -1.22, -0.08), "opening", "niche", "built")
    g.cut(block(1.19, 1.78, -0.06, 0.84, 2.14, 2.55), "opening", "creep", "built")
    g.cut(hull([(s, y, d) for y, q in ((0.05, 0.0), (1.72, 0.0), (2.03, 0.2)) for s, d in ((1.36 + q, -0.12), (2.06 - q, -0.12), (1.36 + q, 1.88), (2.06 - q, 1.88))]), "opening", "watch", "built")
    for m in arrow(1.88, 1.24, 2.45, (0.24, 1), high=0.52, deep=0.66, broad=0.58, lip=0.3): g.cut(m, "opening", "watch", "built")
    drop = lambda y, d, q: [(s, y, v) for s in (-q, q) for v in (d - 0.17, d + 0.17)]
    g.cut(hull(drop(2.15, 1.23, 0.46) + drop(4.42, 1.07, 0.40)), "opening", "drop", "built")
    for a, b in ((-3.36, -0.9), (0.9, 1.24)): g.cut(block(a, b, 0.95, 1.16, 0.29, 0.51), "opening", "barhole", "built")
    for s in (0.42, 1.38): g.cut(block(s - 0.12, s + 0.12, -1.5, -1.24, 2.15, 3.2), "opening", "oldsocket", "built")
    low = g.foot(-2.3, 1.3, -4.3, -1.6)
    g.add(block(-1.62, 1.15, low, 2.42, *SCREEN), piece="screen")
    g.add(block(-2.2, -1.55, low, 2.42, SCREEN[0], -1.55), piece="screen")
    g.add(across([(SCREEN[0] - 0.12, low), (SCREEN[1] + 0.12, low), (SCREEN[1] + 0.12, 0.10), (SCREEN[1] - 0.02, 0.2), (SCREEN[0] + 0.02, 0.2), (SCREEN[0] - 0.12, 0.10)], -2.2, 1.24), piece="screen")
    for m in arrow(-0.05, 0.95, SCREEN[1], (0, 1), high=0.62, wide=0.09, broad=0.62, lip=0.3, deep=0.75, lift=0.12): g.cut(m, "opening", "screen/loop")
    g.cut(tunnel([(-1.02, 2.56), (1.12, 2.56)] + [(0.05 + x, y) for x, y in head(2.14, 3.27, 0.55, "round", 10)], 2.11, 3.2), "wall_face", "tympanum")
    g.cut(block(-1.5, 1.3, -0.01, 2.35, SCREEN[1] + 0.05, -1.85) + block(-0.95, 0.9, 0.02, 2.15, -1.95, 2.7), "road", "yard", "rest")


def shepherd_fit(g, W, foot):
    r = g.w.rng("shepherd fit")
    ground = lambda s, d: g.ground(s, d) + 0.03
    def line(s, d):
        rise = 0.075 * min(1, max(0, min((d - 0.72) / 0.05, (1.2 - d) / 0.05))) * (1 - math.exp(-(s / 0.42) ** 2))
        fade = min(1, max(0, (s - 1.0) / 1.5))
        rim = 1 - min(1, max(0, (2.3 - s) / 0.35)) * min(1, max(0, (d + 4.0) / 0.45))
        return rise + float(np.interp(d, (-2.0, 0.7, 2.44, 2.62), (-0.05, 0.0, 0.0, -0.13))) * (1 - fade) + ground(s, d) * fade - 0.20 * rim
    top = worn(r, line, [(0.02, 4), (-0.05, 1.2), (0.06, -1.9), (0.5, -2.55), (1.2, -2.7), (3.2, -2.8)], 0.032, 0.3)
    ss, more = [-1.15, -0.76, -0.5, -0.27, -0.06, 0.15, 0.38, 0.6, 0.8, 1.05], [1.3, 1.6, 1.95, 2.3]
    g.add(sheet(ss, [INNER - 0.05, -1.3, -0.6, 0.1, 0.70, 0.78, 1.14, 1.22, 1.7, 2.1, 2.44, 2.62], top, -0.7), dict(side="dressed", top="paving"), "floor")
    low = g.foot(-1.6, 2.5, -3.5, -2)
    paved = dict(side="wall_face", top="paving")
    g.add(sheet([-1.7] + ss + more, [-4.0, -3.55, SCREEN[1] - 0.02, -3.2, -2.95, -2.7, -2.45, -2.2, INNER - 0.05], top, low), paved, "yard")
    for q in ([-1.7, ss[0]], [ss[-1]] + more): g.add(sheet(q, [INNER - 0.05, -1.72], top, low), paved, "yard")
    g.add(block(0.88, 1.98, -0.7, 0.06, -1.48, 0.18), dict(side="dressed", top="paving"), "niche")
    bench(g, 1.56, 2.0, -1.5, 0.2, 0.05, "niche/bench", 0.42)
    y, k = -0.02, 0
    for h, wide in ((0.47, 0.42), (0.30, 0.31), (0.50, 0.42), (0.26, 0.36), (0.42, 0.62), (0.27, 0.45)):
        a, b = 0.755 + r.uniform(0, 0.035), (0.77 + wide if y + h < 0.88 else 0.74 + wide + r.uniform(0, 0.12))
        q = [(a, y), (b + r.uniform(-0.02, 0.02) if y > 0.8 else b, y), (b, y + h), (a + r.uniform(-0.0, 0.02), y + h)]
        g.add(stone(r, q, 1.66 - r.uniform(0, 0.12), front3(y) + 0.07 + r.uniform(-0.02, 0.03), 0.032, 0.018), "dressed", f"quoin/{k}")
        y, k = y + h, k + 1
    g.add(hull([(s, y, d) for s, y, d in ((-1.32, 2.23, 1.46), (1.44, 2.21, 1.46), (1.44, 2.5, 1.46), (-1.32, 2.55, 1.46), (-1.30, 2.215, 2.36), (-0.45, 2.205, 2.44), (0.62, 2.205, 2.41), (1.42, 2.215, 2.38), (-1.31, 2.30, 2.43), (-0.6, 2.27, 2.535), (0.35, 2.29, 2.555), (1.1, 2.27, 2.49), (1.47, 2.33, 2.40), (-0.7, 2.56, 2.50), (0.2, 2.60, 2.53), (1.18, 2.55, 2.47), (1.45, 2.47, 2.38), (-1.33, 2.52, 2.40), (-0.6, 2.66, 2.38), (0.5, 2.69, 2.40), (1.2, 2.61, 2.36), (0.5, 2.68, 1.5), (-0.6, 2.65, 1.5))]), "dressed", "lintel")
    ring(g, "relief", r, 1.05, 0.55, 2.70, 0.36, 1.9, front3(3) + 0.09, 9, mid=0.05, uneven=0.2, soft=0.03, rock=0.02, gone=(5,))
    for e in (-1, 1): g.add(stone(r, [(0.05 + e * x, y) for x, y in ((1.02, 2.58), (1.47, 2.48), (1.50, 2.86), (1.345, 2.905), (1.05, 2.70))][::e], 1.8, front3(2.7) + 0.07, 0.03, 0.02), "dressed", f"relief/skew/{e}")
    y, k = 2.60, 0
    for h, cuts in ((0.21, (-1.0, -0.58, -0.22, 0.31, 0.72, 1.1)), (0.17, (-0.92, -0.40, 0.12, 0.50, 0.99)), (0.23, (-0.72, -0.2, 0.33, 0.80))):
        for a, b in zip(cuts, cuts[1:]):
            g.add(stone(r, rect4(a, b, y, y + h * r.uniform(0.92, 1.06), r, 0.02), 1.9, 2.17 + r.uniform(-0.02, 0.05), 0.04, 0.018), "rubble", f"tympanum/{k}")
            k += 1
        y += h
    g.add(stone(r, rect4(1.76, 2.18, -0.10, 0.86, r, 0.02), 1.9, front3(0.4) + 0.06, 0.04, 0.02), "dressed", "creep/jamb")
    g.add(stone(r, [(1.04, 0.85), (2.12, 0.84), (2.06, 1.06), (1.10, 1.10)], 1.8, front3(1) + 0.10, 0.04, 0.02), "dressed", "creep/lintel")
    for k, (a, b, c, e) in enumerate(((1.15, 1.52, -0.1, 0.34), (1.50, 1.82, -0.1, 0.27), (1.15, 1.40, 0.32, 0.62), (1.38, 1.82, 0.25, 0.60), (1.15, 1.60, 0.58, 0.88), (1.58, 1.82, 0.57, 0.88))): g.add(stone(r, rect4(a, b, c, e, r, 0.015), 2.0, 2.27 + r.uniform(-0.03, 0.05), 0.035, 0.02), "rubble", f"creep/fill/{k}")
    g.add(stone(r, [(-1.36, 2.37), (1.30, 2.36), (1.34, 2.72), (0.4, 2.80), (-1.30, 2.74)], -1.3, INNER + 0.0, 0.04, 0.015), "dressed", "inner/lintel")
    y = -0.4
    for k, (h, a, b) in enumerate(((0.95, 0.5, 0.36), (0.52, 0.32, 0.55), (0.62, 0.56, 0.34), (0.68, 0.36, 0.5))):
        for e, wide in ((-1, a), (1, b)): g.add(stone(r, sorted_rect(e * (0.985 if e < 0 else 0.955), e * (0.96 + wide), y, y + h), -1.5, INNER + 0.05 + r.uniform(-0.02, 0.02), 0.035, 0.012), "dressed", f"inner/jamb/{e}/{k}")
        y += h
    x, k = -2.27, 0
    while x < 1.2:
        e = min(1.22, x + r.uniform(0.34, 0.62))
        if 1.22 - e < 0.25: e = 1.22
        h, t = 2.60 + r.uniform(-0.04, 0.05), r.uniform(-0.02, 0.02)
        g.add(hull([(s, v, d) for s in (x, e) for v, d in ((2.38, SCREEN[0] - 0.07 + t), (2.38, SCREEN[1] + 0.07 + t), (h - 0.06, SCREEN[0] - 0.05 + t), (h - 0.06, SCREEN[1] + 0.05 + t))] + [(s, h, d) for s in (x + 0.05, e - 0.05) for d in (SCREEN[0] + 0.12, SCREEN[1] - 0.14)]), "wall_top", f"screen/cope/{k}")
        x, k = e, k + 1
    for k, d in enumerate((-3.0, -2.45, -1.95)): g.add(hull([(s, v, u) for s in (-2.25, -1.49) for v in (2.38, 2.52 + 0.03 * k) for u in (d - 0.42, d + 0.20)] + [(s, 2.60 + 0.02 * k, u) for s in (-2.15, -1.6) for u in (d - 0.36, d + 0.14)]), "wall_top", f"screen/cope/side/{k}")
    gallery(g, r)
    leaf = [(-0.93, 0.0), (0.84, 0.0), (0.84, 2.24), (-0.93, 2.24)]
    Leaf(g, "leaf/left", -1, 0.90, -0.82, leaf, DOOR - 0.012, floor=0.10, turn=float(os.environ.get("OPEN", 0)))
    g.place("door", "Shepherd's door leaf", 0, 0, DOOR, (0, 1), (1.5, 2.2))
    g.w.door("Shepherd's door", g.point(0, 0, DOOR), tuple(g.out), (1.5, 2.2), -1)
    bar(g, 1.5, 1.055, 0.40, reach=0.42, size=0.16)


def sorted_rect(a, b, y0, y1):
    return rect4(min(a, b), max(a, b), y0, y1)


def gallery(g, r):
    for k, s in enumerate((0.06, 0.66, 1.20)):
        w = 0.10 + r.uniform(-0.008, 0.008)
        g.add(hull([(s + a, y, d) for a in (-w, w) for y, d in ((-0.37, 1.6), (-0.10, 1.6), (-0.37, 4.58), (-0.24, 4.78), (-0.10, 4.78))]), WOOD, f"gallery/beam/{k}")
        g.place("beam", f"Shepherd's door gallery {k}", s, -0.36, 2.4, (0, 1), (0.2, 0.27))
    g.add(block(-0.12, 1.34, -0.36, -0.105, 4.42, 4.60), WOOD, "gallery/header")
    g.add(block(0.28, 1.56, -2.86, -2.60, 3.14, 3.40), WOOD, "gallery/sole")
    for k, s in enumerate((0.66, 1.20)):
        g.add(hull([(s + a, y, d) for a in (-0.085, 0.085) for y, d in ((-2.66, 3.17), (-2.66, 3.37), (-0.30, 4.22), (-0.30, 4.44), (-0.44, 4.12))]), WOOD, f"gallery/strut/{k}")
        g.add(hull([(s + a, y, d) for a in (-0.07, 0.07) for y, d in ((-1.42, 2.45), (-1.24, 2.45), (-1.62, 3.74), (-1.45, 3.80))]), WOOD, f"gallery/tie/{k}")
    d, k = 2.53, 0
    while d < 4.66:
        e = min(4.72, d + r.uniform(0.2, 0.3))
        if 4.72 - e < 0.12: e = 4.72
        a, b = -0.31 + r.uniform(-0.02, 0.02), 1.33 + r.uniform(-0.03, 0.04)
        own(g, f"deck/{k}", hull([(s, y, u) for s in (a, b) for y in (-0.098, SHELF + 0.012 + r.uniform(-0.006, 0.01)) for u in (d + 0.006, e - 0.006)]), WOOD)
        d, k = e, k + 1
    for k, s in enumerate((-0.02, 1.27)): g.add(block(s - 0.05, s + 0.05, -0.34, 1.04, 4.56, 4.66), WOOD, f"gallery/post/{k}")
    for k, y in enumerate((0.50, 0.95)): own(g, f"rail/{k}", pole((-1.36 - 0.1 * k, y + 0.02, 4.62), (1.42, y, 4.71), 0.043), WOOD)


def shepherd(w):
    g = Gate(w, 3)
    W, foot = g.walk, g.foot(-3.0, 2.3, 1.2, 5.4)
    shepherd_shell(g, W, foot)
    g.then()
    shepherd_fit(g, W, foot)
    g.then()
    for s, y, d, q in ((0.70, 0.62, 2.5, 0.0), (0.70, 0.60, 1.5, 0.012)):
        p = [(s + 0.115 * math.cos(a) - q, y + 0.34 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 15)[:-1]]
        g.cut(bore([(d - 0.55, p), (d, [(a + 0.02, b) for a, b in p]), (d + 0.35, [(a + 0.10, b) for a, b in p])]), "dressed", "polish")
    g.cut(hull([(1.15 + a, y, SCREEN[1] + b) for y, q in ((0.16, 0.004), (0.40, 0.06), (0.72, 0.065), (1.0, 0.004)) for a, b in ((0.03, -q), (-q, 0.03), (0.04, 0.04), (0.012 - q * 0.42, 0.012 - q * 0.42))]), "dressed", "polish")
    notch(g, -0.72, 2.24, 2.55, (0.34, 0.13, 0.2), "lintel/chip")
    for s in (-0.30, -0.15, 0.0, 0.15, 0.30): g.add(block(s - 0.03, s + 0.03, 4.31, 4.375, 0.80, 1.34), "lead", "drop/grate")
    g.place("gate", "Shepherd's door", 0, 0, LIP, (0, 1), (1.5, 2.2))
    g.place("landing", "Shepherd's door landing", 0, SHELF, 3.6, (0, 1), (2.4, 2.2))
    g.place("slit", "Shepherd's door watch hole", 1.88, 1.24, 2.45, (0.24, 1), (0.07, 0.52))
    g.place("slit", "Shepherd's door screen loop", -0.05, 0.95, SCREEN[1], (0, 1), (0.09, 0.62))
    g.place("hole", "Shepherd's door drop", 0, 2.2, 1.23, (0, 1), (0.8, 0.3))
    g.place("niche", "Shepherd's door guard niche", 1.4, 0.06, -0.65, (-1, 0), (1.5, 2.0))
    g.way("passage", [(0.6, SHELF, 3.6, 1.5, 2.2), (0, SHELF, 3.4, 1.5, 2.2), (0, 0, 2.4, 1.5, 2.2), (0, 0, DOOR, 1.5, 2.2), (0, -0.05, -1.9, 1.7, 2.35), (0, -0.05, -2.7, 1.5, 2.35), (1.3, -0.1, -2.7, 1.5, 2.35), (2.4, -0.2, -2.8, 1.5, 2.35)])
    g.way("drop", [(0, 2.2, 1.23, 0.9, 0.34), (0, 4.4, 1.07, 0.8, 0.34)])
    g.done()


FACE, SET, HANG, BACK, HUNG, REAR = 2.62, 2.20, 1.62, -1.10, -1.42, -1.93
SIDE, TOP = 2.05, 4.35
LEFT, RIGHT = -OLD / 2, -OLD / 2 + WAY + 0.012
LANE = (LEFT + RIGHT) / 2
PIER, BARS = RIGHT + 0.21, ((0.72, 1), (1.56, -1))
DRIP = -0.98
BOWL = -0.61
EDGE = 5.06
RISE, GOING, FIRST = 0.183, 0.40, 2.9
NOSE = lambda s: -0.20 - RISE / GOING * (s - FIRST)


def water_shell(g, W, foot):
    prof = [(1.0, foot), (FACE, foot), (FACE, TOP), (1.72, TOP + 0.88), (1.0, TOP + 0.88)]
    g.add(across(prof, -SIDE, SIDE), MASONRY, "body")
    g.add(block(-SIDE - 0.13, SIDE + 0.13, foot, 0.22, 1.0, FACE + 0.12) + taper((-SIDE - 0.13, SIDE + 0.13, 1.0, FACE + 0.12), (-SIDE, SIDE, 1.0, FACE), 0.22, 0.36), piece="plinth")
    g.add(block(-2.75, 2.7, foot, 4.6, -1.6, 1.6), WALKED, "body")
    g.add(across([(-1.0, foot), (-1.0, 4.3), (-1.62, 4.3), (REAR, 3.85), (REAR, foot)], -2.1, 2.1), MASONRY, "rear")
    old = opening(OLD, PEAK, 0.75, sink=0.4)
    g.cut(tunnel(old, HANG, 3.6), "opening", "oldarch", "built")
    g.cut(tunnel(opening(2.84, 3.32, 1.0, sink=0.4), BACK, HANG), "opening", "passage", "built")
    g.cut(tunnel(old, HUNG - 0.01, BACK + 0.01), "opening", "inner", "built")
    g.cut(block(-1.46, -1.16, 0.08, 1.64, HANG - 0.31, HANG + 0.05), "opening", "hingecase", "built")
    for y in (0.275, 0.782, 1.377, 1.917): g.cut(block(-1.30, -1.05, y - 0.085, y + 0.085, HANG - 0.02, HANG + 0.045), "opening", "hingecase", "built")
    g.cut(chamfer(old, BACK, 0.07), "opening", "inner")
    g.cut(tunnel(opening(2.84, 3.1, 0.55, sink=0.4), REAR - 0.4, HUNG), "opening", "rear", "built")
    g.cut(block(1.38, 1.78, -0.4, 1.98, -0.72, 0.36), "opening", "guard", "built")
    g.cut(block(1.76, 2.62, -0.4, 2.12, -0.72, 1.02), "opening", "guard", "built")
    for k, (a, b, c, e) in enumerate(((2.50, 2.735, 0.60, 1.20), (2.44, 2.735, 1.18, 1.72), (2.52, 2.735, 1.70, 2.0), (2.725, 3.02, 0.60, 1.05), (2.725, 3.10, 1.03, 1.58), (2.725, 3.00, 1.56, 2.0), (2.42, 3.05, 1.98, 2.24), (2.46, 3.08, 0.36, 0.62))): g.add(stone(g.w.rng(f"steps slit {k}"), rect4(a, b, c, e), 1.6, 2.13 + 0.012 * (k % 3)), "dressed", f"guard/frame/{k}")
    for m in loop(2.73, 1.42, 2.12, (0.62, 0.8), 0.52, 1.42, 0.62, plunge=0.42, rise=0.12): g.cut(m, "opening", "guard/slit", "built")
    g.cut(block(-1.78, -1.38, 0.10, 1.90, 0.16, 0.98), "opening", "watch", "built")
    g.cut(hull([(a, y, d) for y, q in ((0.10, 0.0), (1.72, 0.0), (1.96, 0.18)) for a, d in ((-1.74, 0.16 + q), (-1.74, 0.98 - q), (-2.34, 0.16 + q), (-2.34, 0.98 - q))]), "opening", "watch", "built")
    for m in embrasure(-2.676, 1.1, 2.03, (-0.295, 0.952), 0.10, 0.62, 1.6, lip=0.46, broad=0.8, step=0.0): g.cut(m, "opening", "watch/slit", "built")
    g.cut(turned(tunnel(opening(0.84, 1.30, 0.42, sink=0.0, sides=10), -0.56, 0.3), -1.42, 0.55, BOWL, (1, 0)), "opening", "basin", "built")
    ring4 = lambda y, d, q: [(LANE + s, y, v) for s in (-q, q) for v in (d - q, d + q)]
    g.cut(hull(ring4(3.0, 0.24, 0.26) + ring4(3.62, 0.24, 0.17)), "opening", "murder")
    g.cut(block(LANE - 0.17, LANE + 0.17, 3.5, W + 0.4, 0.07, 0.41), "opening", "murder", "built")
    g.cut(turned(tunnel(opening(0.44, 0.64, 0.22, sink=0.0, sides=8), -0.26, 0.4), 0.02, 3.50, FACE, (0, 1)), "opening", "saint")
    for s in (-1.40, 1.38): g.cut(block(s - 0.09, s + 0.09, 3.36, 3.56, FACE - 0.34, FACE + 0.3), "opening", "penthouse")
    g.cut(block(-SIDE + 0.05, 2.95, -0.55, 3.0, FACE - 0.02, 4.7) + block(SIDE + 0.13, 2.95, -0.55, 2.2, 2.35, FACE), "road", "landing", "rest")
    return old


def flags(g, r, half, eave, ridge, rows, piece, thick=0.075):
    a, b = np.array(eave), np.array(ridge)
    n = np.array([abs(b[1] - a[1]), (b[0] - a[0]) * (1 if a[1] > b[1] else -1)])
    n = n / np.hypot(*n)
    for k in range(rows):
        lo, hi = a + (b - a) * k / rows, a + (b - a) * min(1, (k + 1.14) / rows)
        s = -half - r.uniform(-0.02, 0.03)
        while s < half - 0.02:
            e = min(half + r.uniform(-0.02, 0.03), s + r.uniform(0.5, 1.05))
            if half - e < 0.3: e = half + r.uniform(-0.02, 0.03)
            w, out = r.uniform(-0.012, 0.012), r.uniform(-0.02, 0.03) if k == 0 else r.uniform(-0.02, 0.02)
            o = lo - (hi - lo) / np.hypot(*(hi - lo)) * out
            g.add(hull([(x, *(q + n * h)) for x in (s, e) for q, h in ((o, -0.05), (o, thick + 0.03 + w), (hi, -0.05), (hi, 0.015))]), "roof", piece)
            s = e


def landing(g, r):
    foot = g.foot(-2.2, 3.1, 2.4, 5.6)
    ring = lambda q, y: [(q[0], y, q[2]), (q[1], y, q[2]), (q[1], y, q[3]), (q[0], y, q[3])]
    g.add(hull(ring((-2.38, 3.1, 1.85, 5.42), foot) + ring((-2.06, 2.95, 1.85, EDGE), -0.32)), WALKED, "landing")
    fall_ = lambda s, d: float(np.interp(d, (2.75, 4.75), (-0.08, -0.19))) - 0.03 * max(0, s - 1.8) - 0.04 * math.exp(-((s - DRIP) / 0.35) ** 2)
    top = worn(r, fall_, [(0, 1), (0.25, 3.3), (1.4, 3.9), (4.0, 3.9)], 0.035, 0.45, 0.01)
    ss = [-2.0, -1.55, -1.25, DRIP - 0.11, DRIP + 0.11, -0.55, -0.1, 0.35, 0.8, 1.3, 1.75, 2.2, 2.55, FIRST]
    g.add(sheet(ss, [2.78, 3.15, 3.55, 3.95, 4.35, 4.75, EDGE], top, -0.75), dict(side="wall_face", top="paving"), "landing/floor")
    g.add(sheet(ss[-3:], [1.9, 2.4, 2.78], lambda s, d: top(s, max(d, 2.78)), -0.75), dict(side="wall_face", top="paving"), "landing/floor")
    x, k = -1.62, 0
    for a, b in ((-1.62, DRIP - 0.17), (DRIP + 0.17, FIRST)):
        x = a
        while x < b - 0.02:
            e = min(b, x + r.uniform(0.62, 1.15))
            if b - e < 0.35: e = b
            h, t = 0.96 + r.uniform(-0.05, 0.04), r.uniform(-0.015, 0.015)
            g.add(hull([(s, y, d) for s in (x, e) for y, d in ((-0.7, EDGE - 0.38), (-0.44, EDGE + 0.05 + t), (-0.2 + h - 0.05, EDGE - 0.35), (-0.2 + h - 0.07, EDGE + 0.02 + t))] + [(s, -0.2 + h, d) for s in (x + 0.04, e - 0.04) for d in (EDGE - 0.30, EDGE - 0.06)]), "dressed", f"kerb/{k}")
            x, k = e, k + 1
    for k, (d0, d1, h) in enumerate(((2.5, 3.14, 1.84), (3.08, 3.80, 1.36), (3.74, 4.46, 0.86), (4.40, EDGE, 0.40))):
        g.add(hull([(s, y, d) for y, q in ((-0.7, 0.0), (h - 0.10, 0.02)) for s in (-2.04 + q, -1.60 - q) for d in (d0, d1)]), "wall_face", f"stub/{k}")
        e, u = d1 + (0.045 if k < 3 else 0.0) + r.uniform(-0.01, 0.01), r.uniform(-0.015, 0.015)
        if k == 1: e -= 0.16
        g.add(hull([(s, y, d) for y, q in ((h - 0.12, 0.0), (h - 0.035 + u, 0.0), (h + u, 0.035)) for s in (-2.10 + q, -1.545 - q) for d in (d0 + 0.02, e - q)]), "dressed", f"stub/cope/{k}")
    spout(g, DRIP, top(DRIP + 0.11, EDGE) - 0.10, EDGE, (0, 1), thick=0.42, reach=0.38, name="Water gate landing spout")
    return top


def flight3(g, r):
    count = 9
    end = FIRST + GOING * count
    foot = g.foot(FIRST - 0.2, end + 0.5, 1.9, 5.6)
    slope = -0.36
    body = [(s, NOSE(s) + slope, d) for s in (FIRST - 0.25, end) for d in (1.86, EDGE - 0.02)]
    g.add(hull(body + [(s, foot, d) for s in (FIRST - 0.25, end) for d in (1.86, EDGE + 0.36)]), WALKED, "steps/body")
    for k in range(count):
        a, y = FIRST + GOING * k, NOSE(FIRST) - RISE * (k + 1)
        b = a + GOING + (0.10 if k < count - 1 else 0.06)
        low = r.uniform(3.6, 4.05)
        dip = lambda s, d: y - 0.042 * math.exp(-((d - low) / 0.42) ** 2) * (1.0 if s < a + GOING - 0.05 else 1.35) + r.uniform(-0.006, 0.004)
        g.add(sheet([a - 0.02, a + 0.22, b], [3.06, 3.4, 3.7, 4.0, 4.3, EDGE - 0.30], dip, y - 0.42), TREAD, f"steps/{k}")
        g.w.cut(g.put(block(a - 0.03, b, y - 0.05, y + 2.4, 2.42, EDGE - 0.35)), "road", f"{g.name}/steps", "rest")
    ridge = [1.88, 2.44, 2.50, 2.60, 2.78, 2.95, 3.05, 3.12]
    lift = [0.10, 0.10, 0.075, 0.015, -0.01, 0.015, 0.075, 0.075]
    grow = lambda s: min(1, max(0.0, (s - FIRST + 0.14) / 0.5))
    g.add(sheet([FIRST - 0.14, FIRST + 0.36, (FIRST + end) / 2, end + 0.04], ridge, lambda s, d: NOSE(max(s, FIRST)) + 0.02 * grow(s) + float(np.interp(d, ridge, lift)) * grow(s) - (0.02 if abs(s - 4.5) < 0.1 and 2.5 < d < 3 else 0), NOSE(end) - 0.6), dict(side="dressed", top="dressed"), "slide")
    x, k = FIRST, 0
    while x < end - 0.02:
        e = min(end + 0.04, x + r.uniform(0.7, 1.05))
        if end - e < 0.35: e = end + 0.04
        h, t = 0.78 + r.uniform(-0.05, 0.04), r.uniform(-0.015, 0.015)
        g.add(hull([(s, NOSE(s) + y, d) for s in (x, e) for y, d in ((-0.55, EDGE - 0.38), (-0.27, EDGE + 0.05 + t), (h - 0.05, EDGE - 0.35), (h - 0.07, EDGE + 0.02 + t))] + [(s, NOSE(s) + h, d) for s in (x + 0.04, e - 0.04) for d in (EDGE - 0.30, EDGE - 0.06)]), "dressed", f"steps/kerb/{k}")
        x, k = e, k + 1
    g.add(hull([(end + s, NOSE(end) + y, d) for y, q in ((-1.6, 0.0), (0.92, 0.02), (1.0, 0.07)) for s in (-0.10 + q, 0.40 - q) for d in (EDGE - 0.46 + q, EDGE + 0.06 - q)]), "dressed", "steps/post")
    g.place("stair", "Water gate steps", FIRST, -0.2, 3.9, (1, 0), (1.6, 1.46))
    g.way("steps", [(0.4, -0.12, 3.3, 1.6, 2.4), (1.6, -0.18, 3.85, 1.6, 2.4), (FIRST, -0.2, 3.9, 1.55, 2.4)] + [(FIRST + GOING * (k + 0.5), NOSE(FIRST) - RISE * (k + 1), 3.9, 1.55, 2.2) for k in range(count)])


def basin(g, r):
    y, d = 0.86, BOWL
    oval = lambda a, b, h, mid, n=14: [(mid + a * math.cos(t), h, d + b * math.sin(t)) for t in np.linspace(0, 2 * math.pi, n + 1)[:-1]]
    g.add(hull(oval(0.40, 0.40, y, -1.55) + oval(0.38, 0.38, y - 0.10, -1.55) + oval(0.20, 0.22, y - 0.34, -1.66)) + block(-2.02, -1.5, 0.45, y - 0.12, d - 0.46, d + 0.46), "dressed", "basin")
    g.cut(hull(oval(0.31, 0.31, y + 0.05, -1.56) + oval(0.29, 0.29, y - 0.04, -1.56) + oval(0.14, 0.15, y - 0.21, -1.58)), "dressed", "basin")
    g.cut(hull([(s, y + v, d + 0.06 + e * w) for s, v, w in ((-1.4, 0.05, 0.05), (-1.4, -0.05, 0.035), (-1.0, 0.05, 0.05), (-1.0, -0.07, 0.035)) for e in (-1, 1)]), "dressed", "basin")
    g.add(hull([(s, 1.36 + v, d + 0.02 + e) for s, v in ((-2.02, 0.10), (-2.02, -0.08), (-1.74, 0.07), (-1.74, -0.05)) for e in (-0.075, 0.075)]), "dressed", "basin/spout")
    g.cut(hull([(s, 1.38 + v, d + 0.02 + e) for s in (-1.98, -1.6) for v in (0.0, 0.12) for e in (-0.03, 0.03)]), "opening", "basin/spout")
    g.place("spout", "Water gate basin", -1.55, y, d, (1, 0), (0.6, 0.2))


def infill(g, r, old):
    inside = tunnel(inset(old, -0.05), HANG, 3.2) - block(LEFT - 1, RIGHT, -1, TALL, 0, 4)
    top = [(-1.3, 2.52), (-0.7, 2.60), (-0.2, 2.54), (0.3, 2.62), (0.8, 2.49), (1.3, 2.40)]
    low = tunnel([(-1.3, -0.45), (1.3, -0.45)] + top[::-1], 0, 4)
    g.add((inside ^ low ^ block(-2, 2, -1, 4, 0, SET - 0.05)) + (inside ^ block(-2, 2, 2.3, 4, 0, SET - 0.30)), "rubble", "fill/core")
    y, k, n = -0.12, 0, 0
    while y < 2.36:
        h = r.uniform(0.09, 0.21)
        if TALL - 0.3 < y + h < TALL: h = TALL - y
        if y >= TALL: h = r.uniform(0.12, 0.2)
        a = RIGHT + r.uniform(0.0, 0.012) if y < TALL else RIGHT + r.uniform(0.27, 0.33)
        while a < 1.13:
            b = a + r.uniform(0.17, 0.46)
            if 1.16 - b < 0.14: b = 1.16
            q = inside ^ stone(r, rect4(a, b, y, y + h, r, 0.012), SET - 0.13, SET + r.uniform(-0.03, 0.035), 0.026, 0.014)
            if not q.is_empty(): g.add(q, "rubble", f"fill/{n}")
            a, n = b, n + 1
        y, k = y + h, k + 1
    y, k = -0.12, 0
    for h, wide in ((0.40, 0.33), (0.27, 0.22), (0.44, 0.36), (0.31, 0.24), (0.38, 0.31), (0.26, 0.20), (0.26, 0.34)):
        q = [(RIGHT + r.uniform(0, 0.006), y), (RIGHT + wide, y + r.uniform(-0.01, 0.01)), (RIGHT + wide + r.uniform(-0.03, 0.03), y + h), (RIGHT + r.uniform(0, 0.006), y + h)]
        g.add(stone(r, q, HANG, SET + r.uniform(0.045, 0.075), 0.035, 0.012), "dressed", f"fill/jamb/{k}")
        y, k = y + h, k + 1
    a, b = LEFT - 0.22, RIGHT + 0.30
    g.add(hull([(s, y, d) for s, y, d in ((a, TALL, HANG + 0.27), (b, TALL, HANG + 0.27), (a, TALL + 0.004, SET + 0.05), (b, TALL + 0.012, SET + 0.055), (LANE, TALL + 0.002, SET + 0.085), (a, TALL + 0.03, SET + 0.075), (b, TALL + 0.04, SET + 0.08), (a, TALL + 0.24, SET + 0.055), (LANE + 0.2, TALL + 0.29, SET + 0.06), (b, TALL + 0.22, SET + 0.05), (a, TALL + 0.24, HANG + 0.27), (LANE + 0.2, TALL + 0.29, HANG + 0.27), (b, TALL + 0.22, HANG + 0.27))]), "dressed", "fill/lintel")
    g.add(block(LEFT - 0.10, RIGHT + 0.26, TALL + 0.012, TALL + 0.21, HANG + 0.0, HANG + 0.30), WOOD, "fill/lintel/beam")
    for k, (a, b, c, e) in enumerate(((-0.78, -0.42, 2.47, 2.62), (-0.44, -0.02, 2.49, 2.64), (0.0, 0.31, 2.47, 2.58), (0.30, 0.66, 2.43, 2.60), (0.62, 0.92, 2.36, 2.50))): g.add(inside ^ stone(r, rect4(a, b, c, e, r, 0.03), SET - 0.32, SET + r.uniform(-0.04, 0.03), 0.04, 0.02), "rubble", f"fill/top/{k}")
    g.add(block(PIER, 1.46, -0.6, 2.72, 1.02, HANG + 0.1) - hull([(s, y, d) for s in (PIER - 0.1, 1.5) for y, d in ((2.76, 1.7), (2.50, 0.98), (2.76, 0.98))]), "rubble", "barpier")
    y, k = -0.2, 0
    for h in (0.52, 0.36, 0.47, 0.40, 0.44, 0.38):
        long = k % 2
        g.add(hull([(s, v, d) for v in (y + 0.006, y + h - 0.006) for s, d in ((PIER - 0.025, 1.02 + (0.40 if long else 0.24)), (PIER - 0.025, 1.0), (PIER + 0.005, 0.975), (PIER + (0.26 if long else 0.42), 0.975), (PIER + (0.26 if long else 0.42), 1.1), (PIER + 0.1, 1.02 + (0.40 if long else 0.24)))]), "dressed", f"barpier/quoin/{k}")
        y, k = y + h, k + 1


def turnwall(g, r):
    at = g.local(TURN)
    s0, s1, d1 = at[0] - LONG / 2, at[0] + LONG / 2, min(at[1] + 0.1, REAR - 0.055 - ROUND)
    d0, c, foot = d1 - STOUT, 0.17, g.foot(at[0] - LONG / 2, at[0] + LONG / 2, d1 - STOUT, d1)
    plan_ = lambda q, e=0.0: [(s0 + c - e, d0 - q), (s1 - c + e, d0 - q), (s1 + e, d0 + c - q), (s1 + e, d1 - c), (s1 - c, d1), (s0 + c, d1), (s0 - e, d1 - c), (s0 - e, d0 + c - q)]
    g.add(prism(plan_(0.13), foot, HIGH, plan_(0.0)), dict(side="wall_face", top="wall_top"), "turn")
    step = [s0 - 0.02, s0 + 1.1, s0 + 2.05, s1 + 0.02]
    for k, (a, b) in enumerate(zip(step, step[1:])):
        y = max(g.ground(a, d0 - 0.2), g.ground(b, d0 - 0.2)) + 0.14
        g.add(hull([(s, v, d) for s in (a, b) for v, d in ((foot, d0 - 0.27), (y - 0.05, d0 - 0.27), (y + 0.01, d0 - 0.20), (y + 0.05, d0 + 0.2), (foot, d0 + 0.2))]), dict(side="wall_face", top="dressed"), f"turn/foot/{k}")
    s, k = s0 - 0.07, 0
    while s < s1 + 0.06:
        e = s + r.uniform(0.55, 0.95)
        if s1 + 0.07 - e < 0.4: e = s1 + 0.07
        h, t, u = HIGH + 0.13 + r.uniform(-0.02, 0.02), r.uniform(-0.02, 0.02), r.uniform(-0.02, 0.02)
        x0, x1 = (0.13 if k == 0 else 0), (0.13 if e > s1 else 0)
        if k != 1: g.add(hull([(x, y, d) for y, q in ((HIGH - 0.02, 0.0), (h - 0.03, 0.0), (h, 0.035)) for x, d in ((s + x0 + q, d0 - 0.07 + t + q), (e - x1 - q, d0 - 0.07 + t + q), (e - q, d0 + 0.10), (e - q, d1 - 0.12), (e - x1 - q, d1 + 0.07 + u - q), (s + x0 + q, d1 + 0.07 + u - q), (s + q, d1 - 0.12), (s + q, d0 + 0.10))]), "dressed", f"turn/cope/{k}")
        else:
            for n, (a, b, v, w, z) in enumerate(((0.04, 0.42, 0.06, 0.30, 0.09), (0.36, 0.80, 0.24, 0.54, 0.07), (0.62, 0.97, 0.05, 0.33, 0.11))): g.add(hull([(s + (e - s) * i, HIGH + y, d0 + j) for i in (a, b) for j in (v, w) for y in (-0.05, z * 0.6)] + [(s + (e - s) * (a + b) / 2, HIGH + z, d0 + (v + w) / 2)]), "rubble", f"turn/robbed/{n}")
        s, k = e, k + 1
    for m in arrow(LANE + 0.1, 1.32, d1, (0, 1), high=0.62, wide=0.09, broad=0.6, lip=0.3, deep=STOUT + 0.2, lift=0.10): g.cut(m, "opening", "turn/loop")
    g.place("slit", "Water gate turn wall loop", LANE + 0.1, 1.32, d1, (0, 1), (0.09, 0.62))
    for y, q in ((0.80, 0.026), (0.98, 0.018), (1.19, 0.03)):
        for s, e in ((s1, 1), (s0, -1)):
            n = np.array([e * 0.707, 0.707])
            m = np.array([s - e * c / 2, d1 - c / 2]) + n * (0.12 - q)
            g.cut(pole((m[0] - e * 0.3, y - 0.012, m[1] + 0.3), (m[0] + e * 0.3, y + 0.012, m[1] - 0.3), 0.12, 12), "dressed", "turn/rubbed")
    return s0, s1, d0, d1


def water_fit(g, W, foot, old):
    r = g.w.rng("water fit")
    top = landing(g, r)
    flight3(g, r)
    s0, s1, d0, d1 = turnwall(g, r)
    base = fall((REAR - 2.0, 0.11), (REAR, 0.10), (0, 0.06), (1.7, 0.03), (2.2, 0.0), (2.7, -0.005), (2.9, -0.03))
    def line(s, d):
        wash = 0.045 * math.exp(-((s + 0.42 - 0.2 * math.sin(d * 3)) / 0.16) ** 2) * min(1, max(0, (d - 1.5) / 0.5)) + 0.03 * math.exp(-((s - DRIP) / 0.3) ** 2)
        out = d < REAR + 0.1
        far = max(float(np.interp(d, (-2.75, -1.15), (1, 0))), min(1, max(0, (abs(s) - 0.80) / 0.32)) if out else 0)
        rim = 1 - min(1, max(0, (s - s0 + 0.5) / 0.4)) * min(1, max(0, (2.1 - s) / 0.4)) * (min(1, max(0, (d - d1 + 0.12) / 0.4)) if s < s0 or s > s1 else 1) if out else 0
        return (base(d) - wash) * (1 - far) + (g.ground(s, d) + 0.04) * far - 0.2 * rim
    floor = worn(r, line, [(1.6, -2.6), (0.4, -2.5), (-0.3, -1.9), (LANE, -0.5), (LANE, 1.5), (-0.2, 3)], 0.045, 0.42)
    ss = [-1.52, -1.25, DRIP - 0.11, DRIP + 0.11, -0.7, -0.52, -0.36, -0.18, 0.02, 0.3, 0.6, 0.92, 1.2, 1.52]
    paved = dict(side="wall_face", top="paving")
    g.add(sheet(ss, [REAR + 0.02, -1.45, -0.9, -0.35, 0.3, 0.9, 1.55, 1.8, 2.05, 2.3, 2.55, 2.80], floor, foot), paved, "floor")
    yard = [s0 - 0.5, s0 - 0.1, -2.1, -1.8] + ss + [1.8, 2.1]
    rows = [d1 - 0.12, -3.0, -2.7, -2.4, -2.15, REAR + 0.02]
    g.add(sheet(yard, rows, floor, g.foot(s0 - 0.5, 2.1, d1 - 0.1, REAR)), paved, "yard")
    for q in (yard[:5], yard[-3:]): g.add(sheet(q, [REAR + 0.02, -1.62], floor, foot), paved, "yard")
    low = lambda s, d: 0.05 - floor(s, d)
    g.cut(sheet([s for s in yard if -1.6 < s < 1.5], [d for d in rows if d > -2.8], low, -2.45).mirror((0, 1, 0)), "road", "yard", "rest")
    g.cut(sheet([s for s in yard if s0 < s < s1], [d for d in rows if d < -2.3], low, -2.45).mirror((0, 1, 0)), "road", "yard", "rest")
    slope = fall((-1.4, floor(DRIP - 0.11, -0.9)), (-0.9, floor(DRIP - 0.11, -0.9)), (0.3, floor(DRIP - 0.11, 0.3)), (2.3, floor(DRIP - 0.11, 2.3)), (2.8, -0.12), (EDGE, top(DRIP + 0.11, EDGE)))
    channel(g, [(DRIP, BOWL - 0.45), (DRIP, 2.8), (DRIP, EDGE + 0.05)], slope, wide=0.2, deep=0.10)
    g.cut(hull([(s, y, BOWL + v) for s, y in ((-1.55, 0.02), (-1.55, 0.3), (DRIP, -0.07), (DRIP, 0.3)) for v in (-0.07, 0.07)]), "paving", "drain")
    infill(g, r, old)
    g.cut(hull([(s, y, d) for s, y in ((LEFT + 0.2, 1.93), (LEFT - 0.004, 1.96), (LEFT - 0.012, TALL), (LEFT + 0.2, TALL)) for d in (HANG - 0.01, SET + 0.012)]), "dressed", "fill/pocket")
    ring(g, "ring", r, OLD / 2, 0.75, PEAK - 0.75, 0.36, FACE - 0.40, FACE + 0.045, 11, uneven=0.1, gone=(7,))
    for e in (-1, 1): g.add(stone(r, [(e * x, v) for x, v in ((1.10, 2.045), (1.63, 2.045), (1.62, 2.29), (1.47, 2.31), (1.435, 2.176))][::e], FACE - 0.40, FACE + 0.04, 0.026, 0.008), "dressed", f"ring/skew/{e}")
    y = -0.12
    for k, h in enumerate((0.46, 0.37, 0.52, 0.33, 0.37)):
        for e in (-1, 1):
            low = y < 0.2
            for a, b in ((1.10, 1.44), (1.44, 2.10)) if low else ((1.10, 1.66 if (k + (e > 0)) % 2 else 1.40),):
                b = b + 0.10 if low and b > 2 else b
                g.add(stone(r, sorted_rect(e * a, e * b, y, y + h), FACE - (0.55 if a < 1.2 else 0.34), FACE + 0.045 + (0.115 if low else 0) + r.uniform(-0.012, 0.012), 0.028, 0.008), "dressed", f"pier/{e}/{k}")
        y += h
    for e in (-1, 1): g.add(hull([(e * a, v, d) for a, v, d in ((1.10, 1.93, 2.24), (1.10, 1.93, FACE + 0.05), (1.10 if e < 0 else 1.07, 1.99, FACE + 0.10), (1.10 if e < 0 else 1.07, 2.055, FACE + 0.10), (1.10, 2.055, 2.24), (1.60, 1.93, 2.24), (1.60, 1.93, FACE + 0.05), (1.65, 1.99, FACE + 0.10), (1.65, 2.055, FACE + 0.10), (1.65, 2.055, 2.24))]), "dressed", f"impost/{e}")
    y, k = 0.33, 0
    while y < TOP - 0.05:
        h = min(r.uniform(0.3, 0.46), TOP - 0.03 - y)
        if TOP - 0.03 - y - h < 0.2: h = TOP - 0.03 - y
        for e in (-1, 1):
            long = (k + (e > 0)) % 2
            g.add(stone(r, sorted_rect(e * (2.09 - (0.50 if long and y > 2.4 else 0.36 if long else 0.24)), e * 2.09, y, y + h), FACE - (0.30 if long else 0.55), FACE + 0.04 + r.uniform(-0.01, 0.01), 0.022, 0.008), "dressed", f"quoin/{e}/{k}")
        y, k = y + h, k + 1
    ring(g, "rear/ring", r, 1.41, 0.55, 2.55, 0.32, REAR + 0.4, REAR - 0.045, 9, uneven=0.1)
    y = -0.35
    for k, h in enumerate((0.72, 0.42, 0.55, 0.4, 0.48, 0.33)):
        for e in (-1, 1): g.add(stone(r, sorted_rect(e * 1.41, e * (1.72 if (k + (e > 0)) % 2 else 2.12), y, y + h), REAR + 0.42, REAR - 0.04 + r.uniform(-0.01, 0.01), 0.028, 0.008), "dressed", f"rear/jamb/{e}/{k}")
        y += h
    flags(g, r, SIDE + 0.13, (TOP - 0.02, FACE + 0.15), (TOP + 0.94, 1.70), 4, "roof")
    flags(g, r, 2.17, (3.82, REAR - 0.10), (4.36, -1.58), 2, "rear/roof")
    g.add(hull([(s, y, d) for s in (-0.30, 0.34) for y, d in ((3.38, FACE - 0.2), (3.51, FACE - 0.2), (3.51, FACE + 0.13), (3.46, FACE + 0.13), (3.38, FACE + 0.03))]), "dressed", "saint/shelf")
    g.add(hull([(0.02 + a * q, y, FACE - 0.13 + b * q * 0.8) for y, q in ((3.48, 0.11), (3.64, 0.10), (3.75, 0.055)) for a, b in ((1, 0.4), (0.4, 1), (-0.5, 1), (-1, 0.2), (-0.6, -1), (0.6, -1))]), "dressed", "saint")
    renew(g, [(3.64, 3.88, 0.72, 1.62), (3.88, 4.09, 0.58, 1.46), (4.09, 4.31, 0.8, 1.74)], FACE, "renew")
    basin(g, r)
    g.add(block(1.40, 2.66, -0.5, 0.075, -0.76, 1.06), dict(side="dressed", top="paving"), "guard/floor")
    bench(g, 2.20, 2.70, -0.76, 0.34, 0.07, "guard/bench", 0.42)
    for e in (-1, 1):
        for y in (0.42, 1.62): g.add(drum(e * 1.24, HUNG - 0.13, 0.034, y - 0.12, y + 0.09, sides=8) + block(min(e * 1.24, e * 1.6), max(e * 1.24, e * 1.6), y - 0.16, y - 0.09, HUNG - 0.175, HUNG - 0.085), "lead", f"oldpin/{e}")
    Leaf(g, "leaf/left", -1, OLD / 2 + 0.17, -(RIGHT + 0.12), [(LEFT - 0.2, 0.0), (RIGHT + 0.13, 0.0), (RIGHT + 0.13, TALL + 0.07), (LEFT - 0.2, TALL + 0.07)], HANG - 0.012, floor=0.085, thick=0.09, turn=float(os.environ.get("OPEN", 0)))
    g.place("door", "Water gate leaf", LANE, 0, HANG, (0, 1), (WAY, TALL))
    for k, (y, side) in enumerate(BARS):
        a, b = -1.42 - 0.21, PIER + 0.21
        for n, (u, v) in enumerate(((a, LANE - 0.02), (LANE + 0.02, b))): own(g, f"bar/{2 * k + n}", block(u, v, y - 0.085, y + 0.085, 1.24, 1.41), WOOD)
    own(g, "lid", block(LANE - 0.32, LANE + 0.32, W - 0.16 + 0.012, W - 0.16 + 0.075, -0.06, 0.24) + block(LANE - 0.32, LANE + 0.32, W - 0.16 + 0.012, W - 0.16 + 0.072, 0.24, 0.54) + block(LANE - 0.05, LANE + 0.05, W - 0.16 + 0.07, W - 0.16 + 0.12, -0.04, 0.52), WOOD)


def water(w):
    g = Gate(w, 5)
    W, foot = g.walk, g.foot(-2.8, 2.8, -3.7, 3.2)
    old = water_shell(g, W, foot)
    g.then()
    water_fit(g, W, foot, old)
    g.then()
    r = g.w.rng("water rope")
    for y, side in BARS:
        for a, b in ((PIER - 0.05, PIER + (2.24 if side > 0 else 0.25)), (-1.42 - (0.25 if side > 0 else 2.24), -1.38)): g.cut(block(a, b, y - 0.115, y + 0.115, 1.21, 1.44), "opening", "barhole", "built")
    g.cut(block(-1.70, -1.38, 1.06, 1.28, HUNG - 0.37, HUNG - 0.15), "opening", "oldbar")
    g.cut(hull([(s, y, v) for s in (1.38, 1.68) for y, v in ((1.06, HUNG - 0.37), (1.06, HUNG - 0.15), (1.28, HUNG - 0.15), (1.28, HUNG - 0.37))]), "opening", "oldbar")
    for s, d, rows, deep in ((1.10, FACE + 0.045, (0.52, 0.66, 0.79, 0.95, 1.08, 1.25), 0.032), (RIGHT, SET + 0.06, (0.60, 0.88, 1.02), 0.018)):
        for y in rows:
            q = deep * r.uniform(0.6, 1.3)
            c, e = np.array([s + 0.707 * q, y, d - 0.707 * q]), np.array([0.70, -0.16 * r.uniform(0.4, 1.3), 0.70])
            g.cut(pole(c - e * 0.22, c + e * 0.22, 0.037, 8), "dressed", "ropes")
    g.cut(pole((1.30, 1.02, REAR + 0.16), (1.66, 1.02, REAR - 0.20), 0.036, 8), "opening", "tether")
    g.place("gate", "Water gate", LANE, 0, FACE, (0, 1), (WAY, TALL))
    g.place("landing", "Water gate landing", 0.4, -0.15, 3.7, (0, 1), (4.4, 1.9))
    g.place("slit", "Water gate steps slit", 2.73, 1.42, 2.12, (0.62, 0.8), (0.07, 0.52))
    g.place("slit", "Water gate low loop", -2.676, 1.1, 2.03, (-0.295, 0.952), (0.07, 0.62))
    g.place("hole", "Water gate murder", LANE, 3.3, 0.24, (0, 1), (0.34, 0.34))
    g.w.door("Water gate", g.point(LANE, 0, HANG), tuple(g.out), (WAY, TALL), -1)
    g.place("niche", "Water gate guard recess", 2.1, 0.07, 0.2, (-1, 0), (1.75, 2.05))
    s0, s1 = g.local(TURN)[0] - LONG / 2, g.local(TURN)[0] + LONG / 2
    mid = REAR - 0.05 - ROUND / 2
    way = [(0.2, -0.12, 3.7), (LANE, -0.08, 3.1), (LANE, 0, 2.4), (LANE, 0.03, 1.5), (LANE, 0.06, -0.2), (LANE, 0.09, -1.5)]
    g.way("passage", [(*q, WAY, TALL) for q in way] + [(LANE + 0.1, g.ground(LANE, mid) + 0.04, mid, WAY, TALL), (1.1, g.ground(1.1, mid) + 0.04, mid, WAY, 2.4), (2.3, g.ground(2.3, mid), mid, WAY, 2.4)])
    g.way("passage south", [(LANE, 0.09, -1.5, WAY, TALL)] + [(s, g.ground(s, mid) + 0.04, mid, WAY, 2.4) for s in (LANE - 0.1, s0 + 0.4)] + [(s0 - 0.75, g.ground(s0 - 0.75, mid - 0.7), mid - 0.7, WAY, 2.4)])
    g.way("guard", [(0.9, 0.06, -0.2, 0.9, 2.0), (1.95, 0.075, -0.2, 0.9, 2.0)])
    g.then()
    g.cut(block(LANE - 0.17, LANE + 0.17, 2.9, W + 0.4, 0.07, 0.41), "opening", "murder", "built")
    g.done()


def build(w):
    shepherd(w)
    water(w)

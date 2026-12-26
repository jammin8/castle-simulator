import math
import os
import numpy as np
import plan
from world import arch, hull
from curtain import columns, ease, fits, noise, stepped, sweep


LINES = {
    6: [(-28, -43.2), (-27.42, -40.4), (-26.0, -37.6), (-24.2, -35.0), (-22.9, -30.5), (-23.4, -25.5), (-26.1, -20.8), (-29.0, -17.2), (-29.9, -16.1)],
    7: [(28, -43.4), (28, -41.9), (28.1, -36), (28.0, -30), (27.8, -24), (27.9, -18), (27.9, -14)],
}


HEADS = {
    6: ((-31.04, -42.85), (-25.27, -43.44), 17.40),
    7: ((24.98, -43.14), (30.76, -43.65), 17.00),
}


def ramp_line(g, step=0.2):
    p = np.array(LINES[g], float)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for k in range(1, len(p) - 2):
        for t in np.arange(0, 1, 0.04):
            out.append(0.5 * (2 * p[k] + (p[k + 1] - p[k - 1]) * t + (2 * p[k - 1] - 5 * p[k] + 4 * p[k + 1] - p[k + 2]) * t * t + (3 * p[k] - p[k - 1] - 3 * p[k + 1] + p[k + 2]) * t ** 3))
    out = np.array(out + [p[-2]])
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(out, axis=0).T))]
    n = int(d[-1] / step)
    s = np.linspace(0, d[-1], n + 1)
    return s, np.c_[np.interp(s, d, out[:, 0]), np.interp(s, d, out[:, 1])]


class Way:
    def __init__(self, g, w):
        q = plan.GATES[g]
        self.g, self.w = g, w
        self.s, self.p = ramp_line(g)
        self.sill, self.half = HEADS[g][2], q["width"] / 2 - (0.0 if g == 6 else 0.3)
        self.head = 2.75 if g == 6 else 3.1
        foot = 16.0
        while foot < self.s[-1] - 1.2 and (self.sill - w.ground(*self.at(foot))) / (foot - self.head) > (0.22 if g == 6 else 0.29):
            foot += 0.2
        self.foot, self.end = foot, w.ground(*self.at(foot)) + 0.03
        self.span = foot - self.head

    def at(self, s, off=0.0):
        i = min(max(s, 0), self.s[-1])
        c = np.array([np.interp(i, self.s, self.p[:, k]) for k in (0, 1)])
        a, b = max(0, i - 0.6), min(self.s[-1], i + 0.6)
        d = np.array([np.interp(b, self.s, self.p[:, k]) - np.interp(a, self.s, self.p[:, k]) for k in (0, 1)])
        d /= np.hypot(*d)
        return c + d * (s - i) + np.array([-d[1], d[0]]) * off

    def deck(self, s):
        if s <= self.head:
            return self.sill
        t = min(1.0, (s - self.head) / self.span)
        bow = 0.0 if self.g == 6 else -0.04
        return self.sill + (self.end - self.sill) * (t + bow * math.sin(math.pi * t) * (1 - t)) + 0.03 * noise(s / 2.3, 1.0, self.g) * math.sin(math.pi * t)

    def wide(self, s):
        t = max(0.0, (s - self.head) / self.span)
        if self.g == 6:
            return self.half + 0.17 - 0.47 * (1 - ease((s - 2.4) / 1.6)) + 0.06 * noise(s / 3.7, 6.0, self.g) * ease(t * 5)
        return self.half + 0.45 * t ** 2 + 0.35 * ease((s - 1.9) / 0.9) * (1 - ease((s - 6.0) / 5.0)) + 0.10 * noise(s / 3.7, 6.0, self.g) * ease(t * 5)

    def flank(self, s, y, side):
        d = max(0.0, self.deck(s) - y)
        x, z = self.at(s, side * self.wide(s))
        return self.wide(s) + 0.40 + 0.055 * d + (0.13 * noise(x / 4, y / 3, z / 4) + 0.06 * noise(x / 1.3, y / 0.9, z / 1.3)) * ease(d / 0.8)

    def put(self, s, off, y):
        x, z = self.at(s, off)
        return (x, y, z)


def sheer(way, piece, bench, low, side, r):
    def floors_of(k):
        out = []
        for s, j, at in ((bench[k][0], k - 1, 1), (bench[k][1], k + 1, 0)):
            other = bench[j] if 0 <= j < len(bench) and abs(bench[j][at] - s) < 0.01 else None
            ground = way.w.ground(*way.at(s, side * (way.wide(s) + 0.9))) - 0.1
            out.append(ground if other is None else other[2] if other[2] < bench[k][2] - 0.1 else None)
        return out
    for _ in range(6):
        bench = [q for k, q in enumerate(bench) if fits(*q[:3], *floors_of(k))]
    for k, (a, b, top, deep) in enumerate(bench):
        floors = floors_of(k)
        rows = np.arange(low + 3.0, top + 0.6, 0.5)
        for u, v, t in stepped(a, b, top, *floors, r):
            if v - u < 0.02:
                continue
            rings, flat = [], []
            for s in columns(u, v, r, 0.8):
                poly = [(way.wide(s) - 0.4, low)]
                front = [way.flank(s, y, side) + deep + 0.04 * noise(s / 0.7, y / 0.5, side * 7.0 + way.g) for y in rows]
                edge = max(low + 3.2, t - 0.12)
                poly += [(o, float(y)) for o, y in zip(front, rows) if y < edge - 0.1] + [(float(np.interp(edge, rows, front)), edge)]
                poly += [(way.flank(s, t, side) + deep * 0.3, max(t, low + 3.32)), (way.wide(s) - 0.4, max(t, low + 3.32) + 0.02)]
                flat.append(poly)
                rings.append([way.put(s, side * o, y) for o, y in poly])
            way.w.add(sweep(rings, flat), "lower_course", piece)


def flight(way, piece, side, s0, s1, low, r):
    w = way.w
    y0, y1 = w.ground(*way.at(s1, side * (way.wide(s1) + 1.1))), way.deck(s0)
    n = max(3, round((y1 - y0) / 0.21))
    base, o = way.at(s0), way.wide(s0)
    d = way.at(s1) - base
    d /= np.hypot(*d)
    m = way.at(s0, side) - base
    m = m - d * float(m @ d)
    m /= np.hypot(*m)
    put = lambda u, q, y: (*(base + d * u + m * q), y)
    def block(line, near, far, kind):
        rings = [[(p[0], p[2], p[1]) for p in (put(u, q, y) for u, y in line)] for q in (near, far)]
        w.add(sweep(rings, [line] * 2), kind, piece)
    slope, back = [(-1.1, low), (-1.1, y1 - 0.12)], -1.1
    for k in range(n):
        y = y1 - (y1 - y0) * k / n - 0.02 + r.uniform(-0.012, 0.012) * (k > 0)
        e = (s1 - s0) * (k + 0.2) / n + r.uniform(-0.02, 0.02)
        far = o + 1.75 + r.uniform(0.02, 0.05)
        block([(back, y - 0.29), (back, y), (e, y - r.uniform(0.0, 0.02)), (e + r.uniform(-0.012, 0.0), y - 0.29)], o - 0.25, far, dict(side="dressed", top="step"))
        slope.append((e - 0.03, y - 0.24))
        back = e - 0.22
    slope.append((slope[-1][0], low))
    keep = slope[:3] + slope[-2:]
    block(keep, o - 0.25, o + 1.75, "wall_face")


def parade(way, piece, side, a, b, tall, gaps, r):
    s, runs = a, [[]]
    while s < b - 0.3:
        e = min(b, s + r.uniform(1.1, 2.7))
        if b - e < 0.6:
            e = b
        gone = any(s < q and e > p for p, q in gaps)
        h = tall * (r.uniform(0.0, 0.35) if gone else r.uniform(0.86, 1.1))
        if any(p <= s and e <= q + 0.4 for p, q in gaps) or h < 0.12:
            runs.append([])
        else:
            runs[-1].append((s, e, h))
        s = e
    for run in runs:
        rings, flat = [], []
        for s, e, h in run:
            for v in columns(s + 0.015, e - 0.015, r, 0.7):
                o, y = way.wide(v), way.deck(v)
                j, m = 0.05 * noise(v / 0.8, side * 3.0, way.g), 0.09 * noise(v / 0.6, side * 5.0, way.g)
                poly = [(o - 0.04, y - 0.2), (o + 0.49, y - 0.2), (o + 0.49 + j * 0.4, y + h * 0.4), (o + 0.40 + j, y + h - 0.09 + m), (o + 0.19 + j, y + h + m), (o + 0.0 + j, y + h - 0.07 + m), (o - 0.03 + j, y + h * 0.4)]
                flat.append(poly)
                rings.append([way.put(v, side * p, q) for p, q in poly])
        if rings:
            way.w.add(sweep(rings, flat), dict(side="wall_face", top="wall_top"), piece)


def ramp(w, g):
    q = plan.GATES[g]
    r, way, piece = w.rng(f"ramp {g}"), Way(g, w), f"ramp/{g}"
    marks = columns(0.0, way.foot + 0.8, r, 0.75)
    low = min(w.ground(*way.at(s, d)) for d in (-5.5, -3, 0, 3, 5.5) for s in marks) - 3.2
    rings, flat = [], []
    for s in marks:
        y, b = way.deck(s), way.wide(s)
        sides = {}
        for side in (-1, 1):
            hs = [low] + [low + 2.2 + (y - 0.06 * ease(s / 0.6) - low - 2.2) * k / 9 for k in range(10)]
            sides[side] = [(side * way.flank(s, h, side), h) for h in hs]
        calm = ease(s / 0.6)
        rut = [(0.045 + 0.02 * noise(s / 1.1, k, g)) * calm for k in range(3)]
        y = HEADS[g][2] + (y - HEADS[g][2]) * calm
        top = [(b * 0.8, y + 0.03 * calm), (b * 0.42, y - rut[0]), (0.1, y + 0.05 * calm), (-b * 0.4, y - rut[1]), (-b * 0.8, y + 0.02 * calm)]
        poly = sides[1] + top + sides[-1][::-1]
        flat.append(poly)
        rings.append([way.put(s, o, h) for o, h in poly])
    p, e = (np.array(v) for v in HEADS[g][:2])
    e = (e - p) / np.hypot(*(e - p))
    rings[0] = [(p[0] + e[0] * k, h, p[1] + e[1] * k) for x, h, z in rings[0] for k in [(x - p[0]) * e[0] + (z - p[1]) * e[1]]]
    w.add(sweep(rings, flat), dict(side="wall_face", top="paving"), piece)
    s = way.head + r.uniform(0.4, 0.9)
    while s < way.foot - 0.5:
        y, b, t = way.deck(s), way.wide(s), r.uniform(-0.16, 0.16)
        lo, hi = (-1.0 if r.random() > 0.2 else r.uniform(-0.7, 0.2)), (1.0 if r.random() > 0.2 else r.uniform(0.3, 0.8))
        w.add(hull([way.put(s + k * t + d, k * b * 0.99, h) for k in (lo, hi) for d, h in ((-0.12, y - 0.16), (-0.1, y + r.uniform(0.05, 0.085)), (0.09, y + r.uniform(0.045, 0.08)), (0.12, y - 0.18))]), "step", piece)
        s += r.uniform(1.0, 2.0)
    ground = lambda v, side: w.ground(*way.at(v, side * (way.wide(v) + 0.9)))
    if g == 6:
        for side, chance in ((-1, 0.8), (1, 0.6)):
            bench = []
            v = 1.8
            while v < way.foot - 4:
                e = v + r.uniform(1.8, 4.2)
                top = max(ground(v, side), ground(e, side)) + r.uniform(0.4, 1.3)
                if r.random() < chance and top < way.deck(e) - 1.0:
                    bench.append((v, e, top, r.uniform(0.14, 0.26)))
                v = e
            sheer(way, piece, bench, low, side, r)
        for v, side in ((6.2, 1), (9.4, 1)):
            wide, sill = r.uniform(1.5, 1.9), ground(v, side) - 0.15
            tall = min(2.3, way.deck(v + 1) - sill - 1.0)
            if tall > 1.3:
                here, there = way.at(v, 0), way.at(v, side)
                w.cut(arch(way.at(v, side * (way.wide(v) + 0.2)), there - here, wide, tall, 4.2, sill, rise=wide * 0.42), "wall_face", piece)
        parade(way, piece, -1, 2.9, way.foot - 0.3, 0.95, [(way.foot * 0.62, way.foot * 0.71)], r)
        parade(way, piece, 1, 2.9, way.foot * 0.55, 0.9, [], r)
        parade(way, piece, 1, way.foot * 0.55, way.foot - 1.0, 0.34, [(way.foot * 0.74, way.foot * 0.8)], r)
    else:
        for step, (deep, up) in enumerate(((0.95, 0.9), (0.60, 1.8), (0.27, 2.9))):
            v, bench = 1.8, []
            while v < way.foot - 3:
                e = v + r.uniform(1.6, 4.4)
                top = max(ground(v, 1), ground(e, 1)) + up + r.uniform(-0.35, 0.35)
                if top < way.deck(e) - 0.5 and r.random() > 0.14:
                    bench.append((v, e, top, deep * r.uniform(0.85, 1.12)))
                v = e
            sheer(way, piece, bench, low, 1, r)
        s0 = way.foot * 0.44
        rise_ = way.deck(s0) - ground(s0 + 4, -1)
        s1 = s0 + rise_ / 0.68
        flight(way, piece, -1, s0, s1, low, r)
        parade(way, piece, -1, 2.9, way.foot - 0.6, 0.8, [(s0 - 1.15, s0 + 0.2), (way.foot * 0.8, way.foot * 0.9)], r)
        parade(way, piece, 1, 2.9, way.foot * 0.7, 0.8, [(way.foot * 0.3, way.foot * 0.38)], r)
    for side in ((-1, 1) if g == 6 else (-1,)):
        b = way.wide(way.foot)
        d = way.at(way.foot + 0.5) - way.at(way.foot)
        c, turn, high = way.at(way.foot + 0.2, side * (b + 0.2)), math.atan2(d[0], d[1]) + r.uniform(-0.2, 0.2), way.deck(way.foot) + r.uniform(0.6, 0.95)
        lean, pts = r.uniform(-0.05, 0.05, 2), []
        for y, half in ((low, 0.36), (high - 0.75, 0.31), (high - 0.3, 0.26), (high - 0.08, 0.2), (high, 0.11)):
            for i in range(9):
                t = turn + 2 * math.pi * i / 9 + r.uniform(-0.12, 0.12)
                e = half * r.uniform(0.9, 1.08) / max(abs(math.cos(t - turn)), abs(math.sin(t - turn))) ** 0.55
                pts.append((c[0] + math.cos(t) * e + lean[0] * (y > low), y + r.uniform(-0.03, 0.03), c[1] + math.sin(t) * e + lean[1] * (y > low)))
        if g != 6 or c[0] > way.at(way.foot)[0]:
            w.add(hull(pts), "dressed", piece)
    f = way.at(way.foot + 1) - way.at(way.foot)
    w.place("ramp", q["name"], way.put(way.foot, 0, way.end), f, (q["width"], way.sill - way.end))


LANE7 = [(29.6, -17.4, 0.0), (29.6, -18.5, 10.2), (29.6, -29.2, 12.8), (29.5, -30.5, 12.85), (29.4, -31.6, 12.9)]
STAIR7 = [
    (29.4, -31.6), (29.245, -32.002), (29.092, -32.4), (28.938, -32.802), (28.785, -33.199), (28.632, -33.597), (28.477, -33.999), (28.324, -34.396),
    (28.172, -34.794), (28.017, -35.196), (27.898, -35.6), (27.889, -36.026), (27.88, -36.456), (27.871, -36.881), (27.862, -37.312), (27.853, -37.737),
    (27.845, -38.163), (27.836, -38.593), (27.827, -39.019), (27.818, -39.449), (27.809, -39.875), (27.8, -40.3),
]
RIB7 = [(27.0, -28.6), (26.6, -29.6), (26.0, -33.0), (25.4, -37.0), (25.3, -41.2), (25.3, -44.0)]
SOUTH7, NORTH7 = -40.75, -43.0


class Lane7:
    g, clear = 7, 1.6

    def __init__(self, w):
        self.w, self.sill = w, HEADS[7][2]
        first = 12.9 + (self.sill - 12.9) / len(STAIR7)
        ground = w.ground(*LANE7[0][:2]) + 0.03
        low = [(x, z, y or min(ground, 10.1)) for x, z, y in LANE7]
        high = [(x, z, first + (self.sill - first) * k / (len(STAIR7) - 1)) for k, (x, z) in enumerate(STAIR7)]
        q = np.array(low + high[1:] + [(27.84, -41.0, self.sill), (28.0, -43.5, self.sill)], float)
        self.p, self.y = q[:, :2], q[:, 2]
        self.s = np.r_[0, np.cumsum(np.hypot(*np.diff(self.p, axis=0).T))]
        self.long, self.up, self.head = self.s[-1], self.s[len(low) - 1], self.s[-3]
        self.gate = self.s[2]
        self.nose = self.s[len(low) - 1:-2]
        self.rise = (self.sill - 12.9) / len(STAIR7)

    def at(self, s, off=0.0):
        i = min(max(s, 0.0), self.long)
        c = np.array([np.interp(i, self.s, self.p[:, k]) for k in (0, 1)])
        reach = 0.9
        if self.up - 0.02 <= i < self.up + reach:
            reach = max(0.05, i - self.up + 0.05)
        a, b = max(0.0, i - reach), min(self.long, i + 0.9)
        if self.up - 0.02 <= i < self.up + 0.05:
            a = i
        d = np.array([np.interp(b, self.s, self.p[:, k]) - np.interp(a, self.s, self.p[:, k]) for k in (0, 1)])
        d /= np.hypot(*d)
        return c + d * (s - i) + np.array([-d[1], d[0]]) * off

    def put(self, s, off, y):
        x, z = self.at(s, off)
        return (x, y, z)

    def wide(self, s):
        return self.clear + 0.02 + 0.03 * (1 + noise(s / 2.9, 4.0, 7.0))

    def deck(self, s):
        y = float(np.interp(s, self.s[:len(LANE7)], self.y[:len(LANE7)]))
        if s <= self.up:
            calm = ease((self.gate - s) / 1.5) * ease(s / 1.5)
            return y + 0.03 * noise(s / 2.3, 1.0, 7.0) * calm
        return float(np.interp(s, self.s, self.y)) if s < self.head else self.sill

    def bed(self, s):
        if s <= self.up:
            return self.deck(s)
        if s < self.head + 0.36:
            return min(self.deck(s), self.sill) - 0.24 * ease((s - self.up) / 0.05 + 0.2)
        return self.sill

    def rock(self, s):
        c, n = self.at(s), self.at(s, -1.0) - self.at(s)
        best = 9.0
        for a, b in zip(RIB7, RIB7[1:]):
            a, d = np.array(a), np.array(b) - np.array(a)
            m = np.array([n, -d]).T
            if abs(np.linalg.det(m)) < 1e-6:
                continue
            t, u = np.linalg.solve(m, a - c)
            if -0.02 <= u <= 1.02 and t > 0:
                best = min(best, t)
        return best


def lane(w):
    r, way, piece = w.rng("lane 7"), Lane7(w), "ramp/7"
    z = lambda s: way.at(s)[1]
    door = way.gate + 0.9
    marks = columns(0.0, door, r, 0.8) + columns(door, way.up, r, 0.6)[1:] + columns(way.up + 0.04, way.head, r, 0.62) + [way.head + 0.35, way.head + 0.37]
    last = [v for v in np.linspace(way.head + 0.37, way.long, 6)[1:]]
    marks += last
    low = min(w.ground(*way.at(s, d)) for d in (-2.5, 0, 2.5) for s in marks) - 3.2
    rings, flat = [], []
    for s in marks:
        y, bed, b = way.deck(s), way.bed(s), way.wide(s)
        t = ease((s - door + 0.7) / 0.7)
        wall = ease((SOUTH7 - 0.05 - z(s)) / 0.5)
        reach = way.rock(s) + 0.9
        east, west, cheek = [], [], []
        foot = max(low + 2.2, w.ground(*way.at(s, 2.4)) - 0.6)
        for k in range(5):
            h = low if k == 0 else foot + (bed - foot) * (k - 1) / 3
            d = max(0.0, bed - h)
            skin = b + 0.40 + 0.055 * d + 0.07 * noise(s / 1.9, h / 1.1, 7.0) * ease(d / 0.5)
            east.append(((skin * (1 - t) + 2.02 * t) * (1 - wall) + 2.9 * wall, h))
            skin = b + 0.40 + 0.055 * d + 0.07 * noise(s / 1.9, h / 1.1, 17.0) * ease(d / 0.5)
            west.append((-((skin * (1 - t) + reach * t) * (1 - wall) + 2.9 * wall), h))
        edge = (1.62 + 0.05 * noise(s / 0.8, 3.0, 9.0)) * (1 - wall) + 1.7 * wall
        lift = t * (1 - wall) * (1.0 if s > way.up else 0.5)
        worn = 0.045 * ease(s / 1.0) * (1 - ease((s - way.gate + 0.4) / 0.6))
        top = [(0.75, bed - worn), (0.05, bed + worn * 0.6), (-0.7, bed - worn)]
        side = [(-edge, bed), (-edge - 0.06, bed + lift * (0.36 + 0.05 * noise(s / 0.9, 1.0, 5.0)))]
        far = -west[-1][0]
        mid = edge + 0.06 + (far - edge - 0.06) * 0.5
        side.append((-mid, bed + lift * (0.5 + 0.10 * noise(s / 0.9, 2.0, 5.0))))
        west[-1] = (west[-1][0], bed + lift * (0.62 + 0.12 * noise(s / 1.2, 3.0, 5.0)))
        poly = east + top + side + west[::-1]
        flat.append(poly)
        brink = way.at(s, -1.8)
        rings.append([way.put(s, o, h) if o >= -1.8 else (brink[0] + o + 1.8, h, brink[1]) for o, h in poly])
    p, e = (np.array(v) for v in HEADS[7][:2])
    e = (e - p) / np.hypot(*(e - p))
    rings[-1] = [(p[0] + e[0] * k, h, p[1] + e[1] * k) for x, h, zz in rings[-1] for k in [(x - p[0]) * e[0] + (zz - p[1]) * e[1]]]
    body = sweep(rings, flat)
    if body.volume() < 0:
        flat = [q[::-1] for q in flat]
        body = sweep([q[::-1] for q in rings], flat)
    w.add(body, dict(side="wall_face", top="paving"), piece)
    s = way.s[1] + r.uniform(0.5, 1.0)
    while s < way.gate - 0.6:
        y, b, t = way.deck(s), way.wide(s), r.uniform(-0.12, 0.12)
        lo, hi = (-1.0 if r.random() > 0.2 else r.uniform(-0.6, 0.1)), (1.0 if r.random() > 0.2 else r.uniform(0.3, 0.8))
        w.add(hull([way.put(s + k * t + d, k * b * 0.99, h) for k in (lo, hi) for d, h in ((-0.12, y - 0.18), (-0.1, y + r.uniform(0.045, 0.08)), (0.09, y + r.uniform(0.05, 0.085)), (0.12, y - 0.16))]), "step", piece)
        s += r.uniform(1.0, 1.9)
    ends = list(way.nose) + [way.head + 0.42]
    for k, (a, b) in enumerate(zip(ends, ends[1:])):
        y = 12.9 + way.rise * (k + 1)
        full = k == len(STAIR7) - 1
        rings, flat = [], []
        cuts = [2.0, 0.9, 0.0, -0.9, -1.74]
        for o in cuts:
            dip = 0.0 if full else 0.018 * math.exp(-(o / 0.8) ** 2)
            j = 0.012 * noise(o / 0.9, k * 1.7, 3.0)
            front = way.put(a, o, 0)
            rear = way.put(b + (0.0 if full else 0.16), o, 0)
            d = np.array([rear[0] - front[0], rear[2] - front[2]])
            long = float(np.hypot(*d))
            d /= long
            under = y - (0.36 if k else 0.5)
            poly = [(j, under), (long, under), (long, y), (0.05 + j, y - dip), (j, y - dip - 0.03)]
            flat.append(poly)
            rings.append([(front[0] + d[0] * u, v, front[2] + d[1] * u) for u, v in poly])
        stone = sweep(rings, flat)
        if stone.volume() < 0:
            stone = sweep([q[::-1] for q in rings], [q[::-1] for q in flat])
        w.add(stone, dict(side="dressed", top="step"), piece)
    for side, gaps in ((-1, [(way.gate * 0.55, way.gate * 0.63)]), (1, [(way.gate * 0.3, way.gate * 0.36)])):
        parade(way, piece, side, 4.2, way.gate - 1.1, 0.55, gaps, r)
    for side in (-1, 1):
        s = way.s[1] + 0.3
        x, zz = way.at(s, side * 1.9)
        high, lean, pts = way.deck(s) + r.uniform(0.6, 0.85), r.uniform(-0.04, 0.04, 2), []
        for y, half in ((low, 0.33), (high - 0.6, 0.28), (high - 0.12, 0.2), (high, 0.1)):
            for i in range(8):
                t = 2 * math.pi * i / 8 + r.uniform(-0.12, 0.12)
                e = half * r.uniform(0.92, 1.08) / max(abs(math.cos(t)), abs(math.sin(t))) ** 0.5
                pts.append((x + math.cos(t) * e + lean[0] * (y > low), y, zz + math.sin(t) * e + lean[1] * (y > low)))
        w.add(hull(pts), "dressed", piece)
    f = way.at(way.s[1] + 1) - way.at(way.s[1])
    w.place("ramp", plan.GATES[7]["name"], way.put(way.s[1], 0, 10.2), -f, (3.2, way.sill - 10.2))


def build(w):
    import curtain
    told = os.environ.get("CURTAIN_RAMPS")
    theirs = getattr(curtain, "RAMPS", (6, 7)) if told is None else tuple(map(int, told.split()))
    if 6 not in theirs:
        ramp(w, 6)
    if 7 not in theirs:
        lane(w)

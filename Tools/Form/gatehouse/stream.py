from gateparts import *
from gatehouse.decks import boulder

SILL, INLET, WEST, FALL, OVER = 18.4, (-49.0, -80.0), (-77.0, -78.35), 0.30, 0.4
MOUTH = (-50.65, -80.05)
EAST = (-49.0, MOUTH[1] + (MOUTH[1] - WEST[1]) / (MOUTH[0] - WEST[0]) * (-49.0 - MOUTH[0]))
LONG = math.hypot(EAST[0] - WEST[0], EAST[1] - WEST[1])
BED = lambda s: -(s - WALL_FACE) * FALL / (LONG + WALL_FACE)
WALL_FACE, WALL_BACK = -1.65, 1.55
OUTLET = dict(at=(-21.7, -5.1), sill=10.3, out=(0.087, 0.996), face=2.05)
TAKEOFF = dict(at=(-88.93, -74.42), sill=20.04, toward=(-88.12, -73.83))
HALF, SIDE, HIGH, SLAB = 0.5, 0.29, 0.6, 0.28
CARRY, DECK, BAND = 0.94, 0.43, 0.17
GAPS = ((-22.6, -20.8, 0.8), (-19.55, -16.9, 1.25), (-15.2, -10.05, 2.15), (-8.55, -5.7, 1.2))
PIERS = ((-20.15, 1.3), (-16.05, 1.7), (-9.3, 1.5))


class Site(Gate):
    def __init__(self, w, name, at, sill, right):
        n = math.hypot(*right)
        self.w, self.id, self.name = w, name, name
        self.q = dict(name=name.replace("/", " ").capitalize())
        self.right = np.array(right, float) / n
        self.out = np.array([-self.right[1], self.right[0]])
        self.at, self.sill = np.array(at, float), sill
        self.r = w.rng(name)
        self.stages, self.owners = [([], [])], {}
        self.m = np.array([[self.right[0], 0, self.out[0], self.at[0]], [0, 1, 0, self.sill], [self.right[1], 0, self.out[1], self.at[1]]])


def arc(a, b, rise, y, sides=16, drop=9.0):
    c, h = (a + b) / 2, (b - a) / 2
    return [(a, y - rise - drop), (b, y - rise - drop)] + [(c + h * math.cos(t), y - rise + rise * math.sin(t)) for t in np.linspace(0, math.pi, sides + 1)]


def crowns(): return [(a, b, rise, BED((a + b) / 2) - SLAB - DECK) for a, b, rise in GAPS]


def footing(g, s, wide, reach=1.35):
    return min(g.ground(s + a, d) for a in (-wide / 2 - 0.2, 0, wide / 2 + 0.2) for d in (-reach, 0, reach))


def carrier(g):
    r = g.w.rng("trough carrier")
    west, east = -23.4, WALL_FACE + 0.3
    top = [(s, BED(s) - SLAB + 0.02) for s in (west, east)]
    low = min(y - rise for *_, rise, y in crowns()) - 0.05
    m = tunnel([(west, -1.6), (PIERS[0][0], low), (-5.6, low), (east, -1.6), top[1], top[0]], -CARRY, CARRY)
    for a, b, rise, y in crowns(): m = m - tunnel(arc(a, b, rise, y), -2, 2)
    g.add(m, dict(side="rubble", top="rubble", bottom="rubble"), "arches")
    for s0, s1 in ((-23.4, GAPS[0][0]), (GAPS[-1][1], east)):
        base = min(g.ground(s, d) for s in np.linspace(s0, s1, 5) for d in (-1, 0, 1)) - 0.9
        g.add(taper((s0, s1 + 0.0, -CARRY - 0.12, CARRY + 0.12), (s0, s1, -CARRY + 0.005, CARRY - 0.005), base, -0.75), dict(side="rubble", top="rubble"), "abutment")
    for k, (s, wide) in enumerate(PIERS):
        spring = min(y - rise for a, b, rise, y in crowns() if abs(a - s) < 1 or abs(b - s) < 1)
        ground = footing(g, s, wide)
        high = spring - ground
        lean = (0.0, 0.0, 0.11)[k]
        b = high / 15
        g.add(hull([(s + u * (wide / 2 + e), y, v * (CARRY + 0.02 + e) + o) for y, e, o in ((ground - 0.9, b, lean), (spring + 0.06, 0.02, 0)) for u in (-1, 1) for v in (-1, 1)] + [(s + u * wide / 2, spring + 0.3, v * CARRY) for u in (-1, 1) for v in (-1, 1)]), dict(side="rubble", top="rubble"), f"pier/{k}")
        t = max(0.35, high * 0.09)
        g.add(taper((s - wide / 2 - b - 0.34, s + wide / 2 + b + (0.3, 0.04, 0.3)[k], -CARRY - b - 0.36 + lean, CARRY + b + 0.32 + lean), (s - wide / 2 - b - 0.22, s + wide / 2 + b + (0.2, 0.02, 0.2)[k], -CARRY - b - 0.22 + lean, CARRY + b + 0.2 + lean), ground - 1.0, ground + t), dict(side="rubble", top="rubble"), f"pier/{k}/foot")
        y, row = ground + t - 0.02, 0
        while y < spring - 0.12:
            tall = r.uniform(0.27, 0.42)
            if y + tall > spring - 0.12: tall = spring - y
            mid = y + tall / 2
            e, o = b * (spring - mid) / high, lean * (spring - mid) / high
            for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                long = (row + (u * v > 0)) % 2
                q = (r.uniform(0.52, 0.72), r.uniform(0.27, 0.36)) if long else (r.uniform(0.27, 0.36), r.uniform(0.52, 0.72))
                p0, p1 = r.uniform(0.022, 0.06, 2)
                x, z = s + u * (wide / 2 + e), v * (CARRY + 0.02 + e) + o
                quoin(g, r, (x + u * p0, x - u * q[0]), (y + 0.007, y + tall - 0.007), (z + v * p1, z - v * q[1]), f"pier/{k}/corner")
            y, row = y + tall, row + 1
        for _ in range(int(high * 0.9)):
            y = r.uniform(ground + t, spring - 0.3); e = b * (spring - y) / high; o = lean * (spring - y) / high
            g.add(boulder(r, (s + r.uniform(-0.16, 0.16) * wide, y, r.choice((-1, 1)) * (CARRY + 0.02 + e - 0.175) + o), (r.uniform(0.25, 0.5), r.uniform(0.16, 0.3), 0.4), r.uniform(-0.05, 0.05), True), "rubble", f"pier/{k}/through")
    for a, b, rise, y in crowns():
        n = max(9, int(1.35 * (b - a) / 0.27))
        c, h = (a + b) / 2, (b - a) / 2
        for side in (-1, 1):
            edges = np.linspace(0, math.pi, n + 1) + np.r_[0, r.uniform(-0.035, 0.035, n - 1), 0]
            for t0, t1 in zip(edges, edges[1:]):
                thick, p, k = r.uniform(0.26, 0.46), r.uniform(0.035, 0.085), 0.012 / h
                m = (t0 + t1) / 2
                thick = min(thick, (BED(c + h * math.cos(m)) - SLAB - BAND - 0.015 - y + rise) / math.sin(m) - rise)
                pts = [(c + (h + e) * math.cos(t), y - rise + (rise + e) * math.sin(t), side * d) for t in (t0 + k, t1 - k) for e in (-0.012, thick) for d in (CARRY - 0.3, CARRY + p)]
                if r.random() > 0.06: g.add(hull(pts), "dressed", "ring")
    courses(g, r, west, east)


def quoin(g, r, x, y, z, piece):
    k = r.uniform(0.0, 0.022, 4)
    outer = [(x[0], y[0], z[0]), (x[0] - np.sign(x[0] - x[1]) * k[0], y[1], z[0] - np.sign(z[0] - z[1]) * k[1]), (x[1], y[0], z[0]), (x[1] + r.uniform(-0.02, 0.02), y[1], z[0] - np.sign(z[0] - z[1]) * k[2]), (x[0], y[0], z[1]), (x[0] - np.sign(x[0] - x[1]) * k[3], y[1], z[1])]
    g.add(hull(outer + [(x[1], v, z[1]) for v in y]), "dressed", piece)


def courses(g, r, west, east):
    c = crowns()
    base = min(y - rise for *_, rise, y in c)
    def edge(k, y, side):
        if not 0 <= k < len(c): return east if side < 0 else west
        a, b, rise, top = c[k]
        q = min(1.0, max(0.0, (y - top + rise) / (rise + 0.27)))
        return (a + b) / 2 + side * ((b - a) / 2 + 0.27) * math.sqrt(1 - q * q)
    for face in (-1, 1):
        s = west
        while s < east - 0.05:
            e = min(east, s + r.uniform(0.45, 0.95))
            if east - e < 0.35: e = east
            p = r.uniform(0.045, 0.075)
            g.add(hull([(q, BED(q) - SLAB + y, face * d) for q in (s + 0.006, e - 0.006) for y, d in ((-BAND, CARRY - 0.2), (-BAND + 0.03, CARRY + p), (-BAND, CARRY + p - 0.03), (0.01, CARRY + p + 0.01), (0.01, CARRY - 0.2))]), "dressed", "band")
            s = e
        for k in range(-1, len(c)):
            y, row = (base if k >= 0 else BED(west) - 1.3), 0
            while True:
                roof = lambda q: BED(q) - SLAB - BAND + 0.01
                l0, r0 = edge(k, y, 1), edge(k + 1, y, -1)
                if y > roof((l0 + r0) / 2) - 0.1: break
                tall = r.uniform(0.24, 0.36)
                if y + tall > roof((l0 + r0) / 2) - 0.14: tall = roof((l0 + r0) / 2) - y
                l1, r1 = edge(k, y + tall, 1), edge(k + 1, y + tall, -1)
                n = max(1, round((r0 - l0) / 0.56))
                cuts = [0] + [(j + r.uniform(-0.2, 0.2) + 0.22 * (row % 2 * 2 - 1)) / n for j in range(1, n)] + [1]
                for u0, u1 in zip(cuts, cuts[1:]):
                    at = lambda u, h: (l1 + (r1 - l1) * u if h else l0 + (r0 - l0) * u)
                    x = (at(u0, 0) + at(u1, 0)) / 2
                    if at(u1, 0) - at(u0, 0) < 0.1 or g.ground(x, face * CARRY) > y + tall or r.random() < 0.07: continue
                    p, t = r.uniform(0.008, 0.034), r.uniform(0.0, 0.012)
                    g.add(hull([(at(u, h) + (0.006 if u == u0 else -0.006), (y + tall - 0.006) if h else y + 0.006, face * d) for u in (u0, u1) for h in (0, 1) for d in (CARRY - 0.12, CARRY + p - t * h)]), "rubble", "course")
                y, row = y + tall, row + 1


def mended(g):
    r = g.w.rng("trough mend")
    s, wide = PIERS[1]
    ground = footing(g, s, wide)
    y0, y1 = ground - 0.8, -3.3
    face = lambda y: 1.72 - 0.62 * (y - ground) / (y1 - ground)
    g.add(hull([(s + u, y, d) for u in (-0.62, 0.74) for y, d in ((y0, 0.4), (y0, face(ground) + 0.12), (ground, face(ground)), (y1 - 0.45, face(y1 - 0.45)), (y1, 0.92), (y1, 0.4))]), dict(side="wall_face", top="dressed"), "mend")
    y, k = ground - 0.1, 0
    while y < y1 - 0.5:
        h = r.uniform(0.27, 0.33)
        cuts = [-0.65, (-0.16, 0.24)[k % 2] + r.uniform(-0.05, 0.05), 0.77]
        for a, b in zip(cuts, cuts[1:]): g.add(hull([(s + u, v, d) for u in (a + 0.008, b - 0.008) for v in (y + 0.008, y + h - 0.008) for d in (0.6, face(v) + 0.03 + 0.01 * ((k + (a > 0)) % 2))]), "dressed", "mend")
        y, k = y + h, k + 1
    y = ground + 1.3
    for k in range(6):
        h = r.uniform(0.28, 0.34)
        e = 0.066 * (-2.6 - y)
        left = r.uniform(-0.75, -0.4)
        for a, b in ((left, left + 0.62), (left + 0.62, 0.62 + 0.2 * (k % 2))): g.add(block(s - wide / 2 - e - 0.045 - 0.01 * (k % 2), s - wide / 2 + 0.2, y + 0.008, y + h - 0.008, a + 0.008, b - 0.008), "dressed", "mend")
        y += h
    y = -4.25
    for u in (-1, 1):
        e = 0.066 * (-2.6 - y) + 0.05
        g.add(block(s + u * (wide / 2 + e) - 0.04, s + u * (wide / 2 + e) + 0.04, y, y + 0.09, -CARRY - e - 0.05, CARRY + e + 0.05), "lead", "mend/strap")
        g.add(block(s - wide / 2 - e - 0.04, s + wide / 2 + e + 0.04, y, y + 0.09, u * (CARRY + e) - 0.04, u * (CARRY + e) + 0.04), "lead", "mend/strap")


def slabs(g):
    r = g.w.rng("trough slabs")
    west, east = -LONG - OVER, WALL_FACE + 0.3
    s, k = west, 0
    while s < east - 0.05:
        e = min(east, s + r.uniform(0.85, 1.35))
        if east - e < 0.5: e = east
        p = r.uniform(0.02, 0.1, 2)
        lift = r.uniform(-0.012, 0.012)
        g.add(hull([(q, BED(q) + y, d) for q in (s - 0.01, e + 0.01) for y, d in ((lift, -HALF - SIDE - p[0]), (lift, HALF + SIDE + p[1]), (-SLAB, -HALF - SIDE - p[0] + 0.03), (-SLAB, HALF + SIDE + p[1] - 0.03))]), "dressed", "bed")
        s, k = e, k + 1
    for side in (-1, 1):
        s, k = west, 0
        while s < east - 0.05:
            e = min(east, s + r.uniform(0.8, 1.6))
            if east - e < 0.5: e = east
            m = (s + e) / 2
            if side > 0 and -13.9 < m < -12.4:
                for q in (s + 0.12, e - 0.12): g.add(block(q - 0.06, q + 0.06, BED(m) - 0.03, BED(m) + 0.74, side * (HALF + 0.16) - 0.06, side * (HALF + 0.16) + 0.06), WOOD, "boards")
                for y in (0.0, 0.21, 0.42): g.add(block(s - 0.12, e + 0.12, BED(m) + y - 0.01, BED(m) + y + 0.2, side * (HALF + 0.07) - 0.035, side * (HALF + 0.07) + 0.035), WOOD, "boards")
                s = e
                continue
            thick, high = SIDE + r.uniform(-0.04, 0.05), HIGH + r.uniform(-0.045, 0.045)
            out, turn = r.uniform(0.0, 0.028), r.uniform(-0.012, 0.012)
            if side < 0 and -12.2 < m < -10.6: out, high = 0.045, HIGH - 0.02
            tops = [high + r.uniform(-0.03, 0.02) for _ in range(2)]
            if side > 0 and -20 < m < -18.3: tops[1] = 0.47
            if side < 0 and -7.5 < m < -6.2: tops[0] = 0.48
            ring = []
            for q, t, z in ((s - 0.008, tops[0], turn), (e + 0.008, tops[1], -turn)):
                a, b = HALF + z, HALF + thick + z
                ring += [(q, BED(q) - 0.05, side * a), (q, BED(q) - 0.05, side * b), (q, BED(q) + t - 0.05, side * (b + out)), (q, BED(q) + t, side * (b + out - 0.05)), (q, BED(q) + t, side * (a + out + 0.045)), (q, BED(q) + t - 0.045, side * (a + out))]
            g.add(hull(ring), "dressed", "side")
            s, k = e, k + 1


def ditch(g):
    r = g.w.rng("trough sleepers")
    s = -LONG + 0.5
    floor = lambda q: BED(q) - SLAB - 0.32
    while s < -23.6:
        base = min(g.ground(s, d) for d in (-1.1, 0, 1.1))
        low = min(floor(s), base) - 1.5
        wide = r.uniform(0.38, 0.55)
        g.add(taper((s - wide / 2 - 0.05, s + wide / 2 + 0.05, -CARRY - r.uniform(0.08, 0.2), CARRY + r.uniform(0.08, 0.2)), (s - wide / 2, s + wide / 2, -CARRY, CARRY), low, BED(s) - SLAB + 0.02), dict(side="rubble", top="rubble"), "sleeper")
        for v in (-1, 1): g.add(boulder(r, (s, BED(s) - SLAB - 0.14, v * CARRY), (wide * 1.1, 0.25, 0.4), 0, True), "rubble", "sleeper")
        s += r.uniform(1.25, 1.6)
    rows = np.linspace(-LONG - OVER + 0.02, -23.4, 9)
    for a, b in zip(rows, rows[1:]):
        g.add(hull([(q, y, v * (CARRY - 0.1 - r.uniform(0, 0.05))) for q in (a, b + 0.01) for v in (-1, 1) for y in (floor(q) - 1.4, BED(q) - SLAB + 0.02)]), dict(side="rubble", top="rubble"), "sleeper/bed")
    rows = np.linspace(-LONG - OVER - 0.02, -22.7, 8)
    for a, b in zip(rows, rows[1:]):
        g.w.cut(g.put(hull([(q, floor(q) + y, v * (1.12 + 0.62 * y)) for q in (a, b + 0.004) for y in (0, 2.2) for v in (-1, 1)])), "soil", "trough/trench", "land")
    rows = np.linspace(-22.7, WALL_FACE - 0.02, 8)
    for a, b in zip(rows, rows[1:]):
        g.w.cut(g.put(hull([(q, BED(q) + y, v * (0.86 + 0.75 * (y + 0.1))) for q in (a, b + 0.004) for y in (-0.1, 2.0) for v in (-1, 1)])), "soil", "trough/trench", "land")


def joint(g):
    r = g.w.rng("trough joint")
    a, b = -LONG - OVER - 0.16, -LONG + 0.3
    low = BED(-LONG) - SLAB - 0.5
    g.add(block(a, b, low, BED(-LONG) - SLAB + 0.02, -1.3, 1.3), dict(side="rubble", top="rubble"), "joint")
    for side in (-1, 1):
        g.add(hull([(s, y, side * d) for s in (a, b) for y, d in ((low, 0.6), (low, 1.35), (BED(s) + 0.34, 1.75), (BED(s) + 0.46, 0.72), (BED(s) + 0.1, 0.6))]), dict(side="soil", top="soil"), "joint/clay")
        g.add(hull([(s, y, side * d) for s, k in ((b - 0.02, 1), (b + 1.1, 0)) for y, d in ((low + 0.1, 0.6), (low + 0.1, 1.3), (low + 0.12 + k * (BED(s) + 0.3 - low - 0.12), 1.3 + 0.4 * k), (low + 0.12 + k * (BED(s) + 0.42 - low - 0.12), 0.6))]), dict(side="soil", top="soil"), "joint/clay")
        d = 0.66
        while d < 1.5:
            q = r.uniform(0.34, 0.5)
            g.add(boulder(r, (a + r.uniform(0.12, 0.2), BED(a) + 0.24 + 0.18 * (d - 0.6), side * (d + q / 2)), (r.uniform(0.34, 0.46), r.uniform(0.5, 0.62), q + 0.03), r.uniform(-0.08, 0.08), True), "rubble", "joint/stone")
            d += q


def shed(g):
    r = g.w.rng("trough fallen")
    for k in range(16):
        s = r.choice((-17.6, -13.8, -10.6, -8.0, -19.2)) + r.uniform(-0.7, 0.7)
        d = r.choice((-1, 1)) * r.uniform(1.5, 3.2)
        q = r.uniform(0.2, 0.5)
        if -14.6 < s < -10.9: continue
        g.add(boulder(r, (s, g.ground(s, d) - 0.04, d), (q * 1.5, q * 0.8, q)), "cliff", "fallen")


def trough(w):
    g = Site(w, "trough", EAST, SILL, (EAST[0] - WEST[0], EAST[1] - WEST[1]))
    carrier(g)
    mended(g)
    slabs(g)
    ditch(g)
    joint(g)
    shed(g)
    g.done()
    g.place("bridge", "Water trough", -12.4, BED(-12.4), 0, (1, 0), (1.0, LONG))
    g.way("creep", [(s, BED(s), 0, 1.0, 1.4) for s in (-LONG + 0.6, -23, -12.4, WALL_FACE - 0.6)])
    for k, (s, d) in enumerate(((-19.2, 0.8), (-12.4, 0.75), (-11.0, -0.8), (-6.8, -0.8))): g.place("drip", f"trough leak {k + 1}", s, BED(s) - 0.3, d, (0, np.sign(d)), (0.4, 0.4))
    return g


def bars(g, number, d, wide, high, rise, hinged=False, foot=0.03):
    n = max(3, round(wide / 0.2) - 1)
    shape = opening(wide - 0.05, high - 0.03, rise, sink=0)
    inside = tunnel([(s, y + foot) if y <= 0 else (s, y) for s, y in shape], d - 0.2, d + 0.2)
    piece = lambda name, m, at=None: w_own(g, number, name, m ^ inside, at)
    if hinged:
        h, t = wide / 2 + 0.06, high + 0.05
        m = block(-h, h, foot, t, d - 0.035, d + 0.035) - block(-h + 0.07, h - 0.07, foot + 0.07, t - 0.07, d - 0.2, d + 0.2)
        for k in range(n): x = (k + 1) * wide / (n + 1) - wide / 2; m = m + block(x - 0.03, x + 0.03, foot, t, d - 0.03, d + 0.03)
        for y in (0.42, 0.78): m = m + block(-h, h, y - 0.03, y + 0.03, d - 0.034, d + 0.034)
        hinge = (-h + 0.035, 0.4, d)
        w_own(g, number, "leaf/left/iron", m, hinge)
        w_own(g, number, "leaf/left/lock", block(h - 0.24, h - 0.08, 0.5, 0.68, d - 0.1, d - 0.034), hinge)
        return
    for k in range(n):
        x = (k + 1) * wide / (n + 1) - wide / 2
        piece(f"bar/{k}", block(x - 0.03, x + 0.03, 0, high, d - 0.03, d + 0.03))
    for k, y in enumerate((0.36, 0.74)): piece(f"tie/{k}", block(-wide / 2, wide / 2, y - 0.035, y + 0.035, d + 0.031, d + 0.092))


def w_own(g, number, name, m, at=None):
    first = len(g.w.copies)
    own(g, name, m, "lead" if name[:5] != "board" and name[:4] != "peg/" else WOOD, at)
    for q in g.w.copies[first:]: q["name"] = f"opening/{number}/{name}"


def gratings(w):
    g = Site(w, "inlet", INLET, SILL, (0.0, 1.0))
    g.out, g.right = np.array([-0.999, -0.03]), np.array([-0.03, 0.999])
    g.m = np.array([[g.right[0], 0, g.out[0], g.at[0]], [0, 1, 0, g.sill], [g.right[1], 0, g.out[1], g.at[1]]])
    g.w.cut(g.put(tunnel(opening(1.0, 1.1, 0.5, sink=0), -0.9, 1.9)), "opening", "inlet/arch", "rest")
    g.w.cut(g.put(block(-0.65, 0.65, 0, 1.2, -2.1, -0.89)), "opening", "inlet/passage", "rest")
    g.add(block(-0.8, 0.8, -0.3, 0.0, -2.1, 1.4), "dressed", "floor")
    bars(g, 25, 1.05, 1.0, 1.1, 0.5)
    bars(g, 26, -0.95, 1.0, 1.1, 0.5, hinged=True)
    g.place("grating", "Inlet outer grating", 0, 0, 1.05, (0, 1), (1.0, 1.1))
    g.place("grating", "Inlet inner grating", 0, 0, -0.95, (0, 1), (1.0, 1.1))
    for side in (-1, 1):
        for y in (0.12, 0.44): g.add(block(min(side * 0.41, side * 0.7), max(side * 0.41, side * 0.7), y, y + 0.09, 0.1, 0.19), "lead", "stop")
    g.done()
    for k in range(3): w_own(g, 29, f"board/{k}", block(-0.47, 0.47, 0.012 + 0.235 * k, 0.24 + 0.235 * k, 0.195, 0.265))
    g.place("sluice", "Inlet stop boards", 0, 0, 0.23, (0, 1), (0.94, 0.7))
    for name, d in (("25/outside_1", 2.7), ("25/inside_1", 0.65), ("29/outside_1", 0.65), ("29/inside_1", -0.4), ("26/outside_1", -0.4)): g.place("stand", name, 0, 0, d, (0, -1 if "outside" in name else 1), (0.8, 1.1))
    g.place("stand", "26/inside_1", 1.0, g.ground(1.0, -2.45), -2.45, (0, 1), (0.8, 1.9))
    g = Site(w, "outlet", OUTLET["at"], OUTLET["sill"], (1.0, 0.0))
    g.out = np.array(OUTLET["out"]); g.right = np.array([g.out[1], -g.out[0]])
    g.m = np.array([[g.right[0], 0, g.out[0], g.at[0]], [0, 1, 0, g.sill], [g.right[1], 0, g.out[1], g.at[1]]])
    g.w.cut(g.put(tunnel(opening(0.9, 1.2, 0.45, sink=0), -2.6, 3.0)), "opening", "outlet/arch", "all")
    g.w.cut(g.put(hull([(v * (0.45 + 0.5 * y), y - 0.05 * (d > 4), d) for d in (2.9, 5.0) for y in (0.0, 1.5) for v in (-1, 1)])), "soil", "outlet/lip", "land")
    bars(g, 27, 1.4, 0.9, 1.2, 0.45)
    g.place("stand", "27/outside_1", 0, 0, 2.15, (0, -1), (0.8, 1.9))
    g.place("stand", "27/inside_1", 0, 0, 0.7, (0, 1), (0.8, 1.1))
    g.place("grating", "Outlet grating", 0, 0, 1.4, (0, 1), (0.9, 1.2))


def sluice(w):
    a, b = TAKEOFF["at"], TAKEOFF["toward"]
    g = Site(w, "takeoff", a, TAKEOFF["sill"], (b[0] - a[0], b[1] - a[1]))
    r = g.w.rng("takeoff")
    base = min(g.ground(s, d) for s in (-0.8, 0, 0.8) for d in (-1.6, 0, 1.6))
    low = min(base, 0) - 0.6
    g.add(block(-0.45, 0.5, low, 0.0, -0.95, 0.95), "dressed", "sill")
    for side in (-1, 1):
        g.add(hull([(s, y, side * d) for y, e in ((low, 0.03), (0.72, 0.0), (0.78, -0.03)) for s in (-0.3 - e, 0.34 + e) for d in (0.5 - 0.0 * e, 0.98 + e)]), "dressed", "cheek")
        for s, q in ((-0.62, 0.55), (0.56, 0.44)): g.add(boulder(r, (s, r.uniform(0.05, 0.2), side * r.uniform(0.86, 1.0)), (q, 0.9, 0.62), r.uniform(-0.2, 0.2), True), "dressed", "cheek")
        g.add(block(-0.1, 0.1, low + 0.2, 1.72 + 0.04 * side, min(side * 0.53, side * 0.72), max(side * 0.53, side * 0.72)), WOOD, "post")
    for side in (-1, 1): g.cut(block(-0.045, 0.045, 0.0, 1.8, min(side * 0.4, side * 0.6), max(side * 0.4, side * 0.6)), "opening", "slide")
    g.add(hull([(s, y + 0.02 * d, d) for s in (-0.11, 0.11) for y in (1.5, 1.7) for d in (-0.92, 0.95)]) - block(-0.045, 0.045, 1.3, 1.9, -0.09, 0.09), WOOD, "head")
    g.w.cut(g.put(block(-0.36, 0.36, 0.0, 1.6, -0.64, 0.64)), "soil", "takeoff/trench", "land")
    g.done()
    for k in range(3):
        y = 0.012 + 0.235 * k
        w_own(g, 28, f"board/{k}", block(-0.034, 0.034, y, y + 0.228, -0.585, 0.585))
    w_own(g, 28, "board/stem", block(-0.034, 0.034, 0.722, 2.05, -0.07, 0.07) - block(-0.1, 0.1, 1.82, 1.86, -0.02, 0.02) - block(-0.1, 0.1, 1.94, 1.98, -0.02, 0.02))
    g.place("sluice", "Take-off sluice", 0, 0, 0, (1, 0), (1.0, 0.7))
    for k, (s, d) in enumerate(((0.3, -1.65), (0.1, 1.5))): g.place("stand", f"28/hand_{k + 1}", s, g.ground(s, d), d, (0, -math.copysign(1, d)), (0.8, 1.9))


def build(w):
    trough(w)
    gratings(w)
    sluice(w)

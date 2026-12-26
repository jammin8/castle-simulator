from gateparts import *
import importlib

CUT = "dressed"
F, SPRING, HALL = 2.28, 2.14, 1.82
REAR = -1.62
DROPS = (-1.206, -0.285, 0.637)


def skin(g):
    run = importlib.import_module("parts.curtain").Run(g.leg, g.w)
    base, way = float((g.at - g.leg.a) @ g.leg.along), float(g.right @ g.leg.along)
    def at(s, y, side=1):
        q = min(max(base + way * s, 0), g.leg.length)
        p = run.place(q, run.skin(q, g.sill + y, side), g.sill + y)
        return g.local((p[0], p[2]))[1]
    return at


def laid(plan_, y0, y1, away, e=0.013, t=0.006):
    bed = [(s + away[0] * e, d + away[1] * e) for s, d in plan_]
    return hull([(s, y, d) for s, d in bed for y in (y0 - t, y1 + t)] + [(s, y, d) for s, d in plan_ for y in (y0 + e, y1 - e)])


def stack(plans, rows, away, e=0.013):
    rings = []
    for k, (y0, y1) in enumerate(rows):
        rings += [flat(plans[k], y0 + e if k else y0), flat(plans[k], y1 - e if k < len(rows) - 1 else y1)]
        if k < len(rows) - 1: rings.append(flat([((a + c) / 2 + away[0] * e, (b + d) / 2 + away[1] * e) for (a, b), (c, d) in zip(plans[k], plans[k + 1])], y1))
    return strung(rings, plans[0])


def beds(r, y0, y1, low, high):
    at = [y0]
    while y1 - at[-1] > high * 1.25: at.append(at[-1] + r.uniform(low, high))
    return list(zip(at, at[1:] + [y1]))


def shares(r, a0, a1, n, low=0.55, high=1.5):
    w = np.cumsum([0.0] + [r.uniform(low, high) for _ in range(n)])
    return [a0 + (a1 - a0) * q / w[-1] for q in w]


def strung(rings, shape):
    n, top = len(shape), (len(rings) - 1) * len(shape)
    f = [q for k in range(len(rings) - 1) for i in range(n) for a, b in ((k * n + i, k * n + (i + 1) % n),) for q in ((a, b, b + n), (a, b + n, a + n))]
    caps = fan(shape)
    return solid([q for ring in rings for q in ring], f + [(a, c, b) for a, b, c in caps] + [(top + a, top + b, top + c) for a, b, c in caps])


def arcs(c, sec, at, sign=1, e=0.013, lifts=None, facet=0.24):
    rings, sec = [], sec if callable(sec) else (lambda k, s=sec: s)
    m, n = sec(0)[0][0], len(at) - 1
    lifts = [0.0] * n if lifts is None else lifts
    back = (min if sign > 0 else max)(d for _, d in sec(0)) if sign else None
    ring = lambda k, a, v, h, lift: [(c[0] + (u * h + v) * math.sin(a), c[1] + (u * h + v) * math.cos(a), d if d == back else d - sign * v + lift) for u, d in sec(k)]
    for k, (p, q) in enumerate(zip(at, at[1:])):
        cuts = max(1, int(math.ceil((q - p) / facet)))
        h = 1 / math.cos((q - p) / cuts / 2)
        if k == 0: rings.append(ring(k, p, 0, h, lifts[k]))
        rings += [ring(k, a, 0, h, lifts[k]) for a in ([p + e / m] if k else []) + list(np.linspace(p, q, cuts + 1)[1:-1]) + [q - e / m if k < n - 1 else q]]
        if k < n - 1: rings.append(ring(k, q, e, h, (lifts[k] + lifts[k + 1]) / 2))
    return strung(rings, sec(0))


def wedge(c, sec, a0, a1, sign=1, e=0.013, lift=0.0, facet=0.24):
    return arcs(c, sec, [a0, a1], sign, e, [lift], facet)


def ringed(g, r, c, sec, at, piece, sign=1, gone=(), lift=0.006, kind=CUT, facet=0.24):
    lifts, held = [r.uniform(-lift, lift) for _ in at[1:]], [-1, *gone, len(at) - 1]
    for a, b in zip(held, held[1:]):
        if b - a > 1: g.add(arcs(c, sec if not callable(sec) else (lambda k: sec(k + a + 1)), at[a + 1:b + 1], sign, lifts=lifts[a + 1:b], facet=facet), kind, piece)


def circle(s, d, q, n=12, turn=0.0):
    return [(s + q * math.cos(a), d + q * math.sin(a)) for a in np.linspace(0, 2 * math.pi, n + 1)[:-1] + turn]


def flat(ring, y):
    return [(s, y, d) for s, d in ring]


def worn(s0, s1, d0, d1, top, bottom, ns=7, nd=5, edge=0.012):
    ss = [s0 - 0.004, s0 + 0.014, *np.linspace(s0, s1, ns)[1:-1], s1 - 0.014, s1 + 0.004]
    ends = lambda s: edge if s < s0 + 0.001 or s > s1 - 0.001 else 0.0
    return sheet(ss, list(np.linspace(d0, d1, nd)), lambda s, d: top(s, d) - ends(s), bottom)


def course(g, prof, at, piece, away=(0, -0.012), kind=CUT):
    for a, b in zip(at, at[1:]):
        low = [(d - 0.012, y - 0.012) for d, y in prof]
        g.add(hull([(s, y, d) for s in (a + 0.013, b - 0.013) for d, y in prof] + [(s, y, d) for s in (a - 0.006, b + 0.006) for d, y in low]), kind, piece)


def lump(r, s, y, d, size, kind=0.18):
    p = [(s + a * size[0] / 2 * r.uniform(1 - kind, 1), y + b * size[1] / 2 * r.uniform(1 - kind, 1), d + c * size[2] / 2 * r.uniform(1 - kind, 1)) for a in (-1, 1) for b in (-1, 1) for c in (-1, 1)]
    return hull(p + [(s + a * size[0] * 0.56, y + b * size[1] * 0.56, d + c * size[2] * 0.56) for a, b, c in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))])


def shell(g, foot):
    g.add(block(-2.9, 2.9, foot, 5.0, -1.585, 1.8), MASONRY, "body")
    g.add(block(-2.42, 2.42, foot, SPRING, 1.7, F - 0.045), MASONRY, "front")
    g.add(block(-2.42, 2.42, SPRING - 0.1, 4.7, 1.7, F - 0.025), dict(side=CUT, top=CUT, bottom=CUT), "front")
    g.add(block(-2.9, 2.9, 4.9, 8.2, 1.15, 1.6), MASONRY, "body")
    under = lambda half: opening(2 * half, SPRING + half, half, sides=14, sink=0.0)
    for k, (half, back) in enumerate(((1.54, 1.66), (1.8, 1.90), (1.96, 2.08))): g.cut(tunnel(under(half), back, F + 1.5), "opening", f"order/{k}", "built")
    g.cut(tunnel(opening(2 * HALL, 4.22, 0.5, sink=0.5, sides=10), -0.81, 1.68), "opening", "passage", "built")
    g.cut(tunnel(opening(3.06, 3.62, 0.71, sink=0.5, sides=10), -1.2, -0.7), "opening", "inner", "built")
    for low, d in ((0.5, -1.42), (0.0, -1.8)): g.cut(tunnel(opening(2 * HALL, 4.05, 0.75, sink=low, sides=10), d, -1.09), "opening", "rear", "built")
    lodge = lambda d: 2.519 + 0.04 * d
    brow = lambda d, by: [(-2.72 - by, 2.1, d), (lodge(d), 2.1, d)] + [((3.02 + by) * math.sin(a), 1.467 + (3.02 + by) * math.cos(a), d) for a in np.linspace(-math.asin(2.72 / 3.02), math.asin(lodge(d) / (3.02 + by)), 13)]
    trod = lambda d: [(s, y, d) for s, y in ((-2.72, -0.122), (-1.7, -0.147), (-0.9, -0.195), (0.0, -0.222), (0.9, -0.2), (1.9, -0.15), (lodge(d), -0.14))]
    g.cut(hull(trod(-1.47) + trod(-2.15) + brow(-1.47, 0.0) + brow(-2.15, 0.0)), "wall_face", "rear", "rest")
    g.cut(hull(brow(-1.7, 0.0) + brow(-2.15, 0.08)), "wall_face", "rear", "rest")


def front_(g, r):
    for side in (-1, 1):
        rows = beds(r, -0.1, SPRING - 0.12, 0.23, 0.4)
        lows, new = [max(0.0, 1.4 - y) for y, _ in rows], 3 if side > 0 else -1
        plan_ = lambda b, u, d, c, f: [(side * u, b), (side * u, d - c + f), (side * (u + c), d + f), (side * (u + 0.4), d + f), (side * (u + 0.4), b)]
        first = [plan_(1.67, 1.5, 1.92, 0.004, 0.014) if k == new else plan_(1.67, 1.5, 1.92, 0.075 + 0.012 * q * r.uniform(0.2, 1.0), r.uniform(-0.005, 0.005)) for k, q in enumerate(lows)]
        second = [plan_(1.86, 1.76, 2.10, r.uniform(0.012, 0.022 + 0.012 * q), r.uniform(-0.005, 0.005)) for q in lows]
        for m in (first, second): g.add(stack(m, rows, (side, -1)), CUT, "jamb")
        for k, (y0, y1) in enumerate(rows):
            low = lows[k]
            put = lambda p, lift=0.0: g.add(laid([(side * s, d + lift) for s, d in p], y0, y1, (side, -1)), CUT, "jamb")
            c = r.uniform(0.035, 0.05 + 0.012 * low)
            wing = 2.44 if side < 0 or y0 < 0.97 or k % 2 else r.uniform(2.6, 2.76)
            split = None if k % 2 and side < 0 else r.uniform(2.14, 2.24)
            tip = [(wing, F - 0.012), (wing, 2.0)] if side < 0 else [(wing, F - 0.015), (wing, 1.7)]
            if split:
                put([(1.92, 2.0), (1.92, F - c), (1.92 + c, F), (split - 0.013, F), (split + 0.006, F - 0.019), (split + 0.006, 2.0)], r.uniform(-0.006, 0.006))
                put([(split - 0.006, 2.0), (split - 0.006, F - 0.019), (split + 0.013, F), (wing - 0.012, F)] + tip, r.uniform(-0.006, 0.006))
            else: put([(1.92, 2.0), (1.92, F - c), (1.92 + c, F), (wing - 0.012, F)] + tip, r.uniform(-0.006, 0.006))
        for k, (y0, y1) in enumerate(beds(r, SPRING, 4.68, 0.24, 0.38)):
            near = 2.14 if k % 2 else 2.27
            reach = 0.0 if y0 < SPRING + 0.35 else 0.05
            wing = 2.44 if side < 0 or k % 2 else r.uniform(2.58, 2.76)
            g.add(laid([(side * s, d) for s, d in ((near + reach, 2.0), (near + reach, F), (wing - 0.012, F), (wing, F - 0.012), (wing, 1.7))], y0, y1, (-side, -1)), CUT, "quoin")
        low = lambda s0, s1, d1, y: [(side * s, y, d) for s in (s0, s1) for d in (1.69, d1)]
        for s0, s1, d1, a, b in ((1.5, 1.8, 1.92, 0.0, 0.0), (1.6, 1.8, 2.10, 0.045, 0.0), (1.92, 2.44, F, 0.045, 0.03)):
            g.add(hull(low(s0, s1, d1, SPRING - 0.125) + low(s0 - a, s1 + b, d1 + 0.045, SPRING - 0.075) + low(s0 - a, s1 + b, d1 + 0.045, SPRING + 0.002)), CUT, "impost")
        g.add(hull([(side * s, y, d) for s, d1, y in ((1.88, F + 0.045, -0.3), (1.88, F + 0.045, 0.2), (1.93, F - 0.01, 0.27)) for s, d in ((s, 1.9), (s, d1), (2.44, d1), (2.44, 1.9))]), CUT, "plinth")
        shaft(g, r, side)


def shaft(g, r, side):
    s, d, q = side * 1.685, 1.995, 0.08
    into = [(side * 1.79, 1.89)]
    ring = lambda y, k=1.0: flat(circle(s, d, q * k), y) + flat(into, y)
    square = lambda y, h: [(s + a * h, y, d + b * h) for a in (-1, 1) for b in (-1, 1)]
    g.add(hull([(side * a, y, b) for a in (1.565, 1.82) for b in (1.88, 2.125) for y in (-0.3, 0.2)]), CUT, "shaft/plinth")
    g.add(hull(ring(0.195, 1.42) + ring(0.235, 1.46) + ring(0.27, 1.25) + ring(0.3, 1.02)), CUT, "shaft/base")
    g.add(hull(ring(1.8, 1.0) + ring(1.815, 1.22) + ring(1.85, 1.22) + ring(1.865, 1.0)), CUT, "shaft/neck")
    g.add(hull(ring(1.855, 1.02) + ring(1.93, 1.18) + square(1.99, 0.118) + square(2.03, 0.118)), CUT, "shaft/capital")
    if side < 0:
        g.add(hull(ring(0.29) + ring(1.14)), CUT, "shaft")
        g.add(hull(ring(1.1, 1.0) + ring(1.115, 1.2) + ring(1.16, 1.2) + ring(1.175, 1.0)), CUT, "shaft/ring")
        g.add(hull(ring(1.13) + ring(1.83)), CUT, "shaft")
    else:
        tear = lambda y, sign: [(a, y + sign * r.uniform(0, 0.09), b) for a, b in circle(s, d, q, 12)] + [(into[0][0], y, into[0][1])]
        g.add(hull(ring(0.29) + tear(0.5, 1)), CUT, "shaft")
        g.add(hull(ring(1.83) + tear(1.73, -1)), CUT, "shaft")


def arches(g, r):
    c, end = (0.0, SPRING), math.pi / 2
    ringed(g, r, c, [(1.5, 1.67), (1.5, 1.845), (1.575, 1.92), (1.86, 1.92), (1.86, 1.67)], shares(r, -end, end, 13), "arch/0")
    second = shares(r, -end, end, 12)
    ringed(g, r, c, [(1.70, 1.86), (1.70, 2.03), (1.77, 2.10), (2.06, 2.10), (2.06, 1.86)], second, "arch/1")
    ringed(g, r, c, [(1.76, 1.9)] + [(1.685 + 0.08 * math.cos(a), 1.995 - 0.08 * math.sin(a)) for a in (1.4, 2.25, 3.05, 3.85, 4.8)] + [(1.76, 2.05)], second, "arch/roll", lift=0.003)
    ringed(g, r, c, [(1.92, 2.02), (1.92, F - 0.05), (1.97, F), (2.225, F), (2.225, 2.02)], shares(r, -end, end, 15), "arch/2")
    label = shares(r, -end, end, 11, 0.8, 1.3)
    ringed(g, r, c, [(2.215, 2.1), (2.215, F + 0.05), (2.25, F + 0.13), (2.32, F + 0.13), (2.37, F + 0.02), (2.37, 2.1)], label, "hood", gone=(7,))
    for side, size in ((-1, (0.27, 0.27, 0.34)), (1, (0.25, 0.22, 0.25))): g.add(lump(r, side * 2.3, SPRING + 0.11, F + 0.03, size, 0.3), CUT, "hood/stop")
    course(g, [(1.7, 4.62), (F - 0.02, 4.62), (F + 0.07, 4.71), (F + 0.07, 4.79), (1.82, 5.08), (1.7, 5.08)], [-2.48, -1.72, -0.68, 0.24, 1.36, 2.06, 2.48], "weathering")


def above(g, r, face):
    f = face(0, 5.9) + 0.05
    g.add(block(-0.47, 0.47, 4.95, 6.92, 1.3, f), CUT, "niche")
    shape = opening(0.56, 1.24, 0.4, "pointed", 8, sink=0.0)
    lift = lambda m: m.translate((0, 5.47, 0))
    g.cut(lift(tunnel(shape, f - 0.36, f + 0.5)), "opening", "niche", "built")
    g.cut(lift(chamfer(shape, f, 0.06)), "opening", "niche")
    g.cut(block(-0.04, 0.04, 6.24, 6.32, f - 0.48, f - 0.3), "opening", "niche")
    tier = lambda *rows: hull([(a * h, y, d) for h, y, q in rows for a in (-1, 1) for d in (f - 0.2, f + q)])
    for m in (tier((0.07, 5.13, 0.02), (0.1, 5.2, 0.07), (0.15, 5.3, 0.17), (0.15, 5.33, 0.17)), tier((0.2, 5.32, 0.21), (0.2, 5.4, 0.21), (0.185, 5.475, 0.17))): g.add(m - lump(r, 0.2, 5.48, f + 0.24, (0.12, 0.13, 0.12), 0.4), CUT, "niche/bracket")
    g.cut(block(-0.03, 0.03, 5.41, 5.6, f + 0.0, f + 0.06), "opening", "niche")
    line = lambda s: 7.95 - abs(s) * 1.02
    for a, b in ((-2.95, -2.06), (-1.36, 0.0), (0.0, 0.78), (1.5, 2.95)):
        for u, v in zip(np.linspace(a, b, 4), np.linspace(a, b, 4)[1:]):
            j = r.uniform(-0.012, 0.012)
            g.cut(hull([(s, line(s) + y + j, d) for s in (u - 0.004, v + 0.004) for y in (0, 0.17) for d in (face(s, line(s)) - 0.11, face(s, line(s)) + 0.4)]), "opening", "roofchase", "built")
    for a, b in ((-1.3, -0.72), (-0.7, -0.16), (1.72, 2.2)):
        g.add(hull([(s, line(s) + y, face(s, line(s) + 0.25) + d) for s in (a, b) for y, d in ((0.17, -0.3), (0.33, -0.3), (0.17, 0.075), (0.23, 0.085), (0.33, 0.0))]), CUT, "roofchase/drip")
    for s, wide, high in ((-2.62, 0.27, 0.31), (2.66, 0.25, 0.29)):
        d = face(s, 4.9)
        g.cut(block(s - wide / 2, s + wide / 2, 4.93 - high, 4.93, d - 0.5, d + 0.5), "opening", "beamhole", "built")
        g.place("beam", f"Keep door porch socket {s:.0f}", s, 4.93 - high, d, (0, 1), (wide, high))


def passage(g, r):
    floor = lambda s, d: 0.004 * (1 - d) - 0.034 * math.exp(-((s - 0.1) / 0.75) ** 2) + 0.006 * math.sin(2.3 * s + 1.7 * d)
    g.add(sheet([-2.0, -1.4, -0.8, -0.3, 0.15, 0.6, 1.2, 2.0], [-1.34, -0.8, -0.1, 0.6, 1.2, 1.68], floor, -0.7), dict(side="paving", top="paving"), "floor")
    nose = lambda s, d: floor(s, -1.3) - (0.01 + 0.022 * math.exp(-(s / 0.7) ** 2)) * max(0, -d - 1.36) / 0.11
    for a, b in ((-2.0, -0.55), (-0.55, 0.92), (0.92, 2.0)): g.add(worn(a, b, -1.47, -1.33, nose, -0.7, 4, 3), dict(side=CUT, top="step"), "rearstep")
    low = lambda s, d: -0.125 + 0.005 * math.sin(2.1 * s) - 0.018 * math.exp(-((s - 0.05) / 0.6) ** 2)
    for a, b in ((-1.98, -0.9), (-0.9, 0.35), (0.35, 1.98)): g.add(worn(a, b, -2.32, -1.44, low, -0.7, 5, 4), dict(side=CUT, top="step"), "rearstep")
    sill = lambda s, d: 0.036 + 0.084 * min(1.0, (abs(s - 0.06) / 1.45) ** 2.2) - (0.05 * ((d - 2.17) / 0.16) ** 2 if d > 2.17 else 0)
    for a, b in ((-1.94, -0.74), (-0.74, 0.7), (0.7, 1.94)): g.add(worn(a, b, 1.66, 2.33, sill, -0.6, 6, 5), dict(side=CUT, top="step"), "sill")
    top = 4.22 - 3.5624
    span = math.asin(HALL / 3.5624) + 0.02
    for k, d in enumerate((0.72, -0.36)):
        ringed(g, r, (0.0, top), [(3.4, d - 0.07), (3.4, d + 0.07), (3.47, d + 0.14), (3.64, d + 0.14), (3.64, d - 0.14), (3.47, d - 0.14)], shares(r, -span, span, 7 + k * 2, 0.7, 1.35), f"rib/{k}", sign=0, lift=0.007)
        for side in (-1, 1): g.add(hull([(side * s, y, d + a) for a in (-0.15, 0.15) for s, y in ((1.95, 3.3), (1.8, 3.32), (1.67, 3.47), (1.67, 3.6), (1.95, 3.6))]), CUT, f"rib/corbel/{k}")
    for side in (-1, 1):
        rows = beds(r, -0.26, 2.9, 0.3, 0.48)
        g.add(stack([[(side * s, d) for s, d in ((1.5, -1.09), (1.5, -0.8 - c), (1.5 + c, -0.8), (2.0, -0.8), (2.0, -1.09))] for y, _ in rows for c in (0.075 if y > 0.2 else 0.006,)], rows, (side, -1)), CUT, "inner/jamb")
        for k, (y0, y1) in enumerate(rows):
            far = r.uniform(2.0, 2.06) if k % 2 else r.uniform(2.26, 2.48) if side < 0 else 2.12
            g.add(laid([(side * s, d) for s, d in ((HALL, -1.3), (HALL, REAR), (far, REAR), (far, -1.3))], y0, y1, (side, 1)), CUT, "rear/jamb")
        for k, (y0, y1) in enumerate(beds(r, -0.1, 3.1, 0.3, 0.46)):
            g.add(laid([(side * s, d) for s, d in ((HALL - 0.026, 1.75), (HALL - 0.026, (1.3 if k % 2 else 1.02) + r.uniform(-0.06, 0.06)), (2.0, 1.0), (2.0, 1.75))], y0, y1, (side, 0)), CUT, "refaced")
    a = math.asin(1.5 / 1.957)
    ringed(g, r, (0.0, 1.643), [(1.957, -1.09), (1.957, -0.87), (2.03, -0.8), (2.33, -0.8), (2.33, -1.09)], shares(r, -a, a, 11), "inner/arch")
    a = math.asin(HALL / 2.583)
    far = [2.583 + r.uniform(0.24, 0.36) for _ in range(13)]
    ringed(g, r, (0.0, 1.467), lambda k: [(2.583, -1.3), (2.583, REAR + 0.02), (2.603, REAR), (far[k], REAR), (far[k], -1.3)], shares(r, -a, a, 13, 0.6, 1.5), "rear/arch", sign=-1, lift=0.008)


def lining(leaf, shape):
    side, d, low, w = leaf.side, leaf.d - leaf.thick, leaf.floor, leaf.wicket
    top = max(y for _, y in shape) + 0.02
    a, b = sorted((leaf.edge - side * 0.175, leaf.inner + side * 0.155))
    trim = tunnel(inset(shape, 0.012), d - 1, d + 1)
    rails = [low + 0.18, low + 0.30 * top, low + 0.56 * top, low + 0.80 * top, top + 0.2]
    pane = lambda by: block(w[0] - w[2] / 2 + by, w[0] + w[2] / 2 - by, low + 0.22 + by, low + 0.22 + w[3] - by, d - 1, d + 1)
    for n, (p, q) in enumerate(zip(rails, rails[1:])):
        y0, y1 = p + 0.115, min(top, q - 0.115)
        for k, (u, v) in enumerate(zip(np.linspace(y0, y1, 3), np.linspace(y0, y1, 3)[1:])):
            m = block(a, b, u + 0.003, v - 0.003, d - 0.045 + 0.006 * (k % 2), d + 0.002) ^ trim
            if w: leaf.out(f"wicket/lining/{n}/{k}", m ^ pane(0.012))
            leaf.out(f"lining/{n}/{k}", m - pane(0) if w else m)
    if not w: return
    u, v, f = w[0] - w[2] / 2, w[0] + w[2] / 2, leaf.d + 0.022
    for k, (y, tip) in enumerate(((low + 0.48, v - 0.05), (low + 1.21, v - 0.09))):
        shape_ = [(u + 0.014, y - 0.042), (tip - 0.07, y - 0.03), (tip, y if k else y - 0.03), (tip - 0.07 * (k > 0), y + 0.03), (u + 0.014, y + 0.042)]
        m = tunnel(shape_, f - 0.042, f)
        for q in (0.2, 0.7): m = m + nail(u + (tip - u) * q, y, f, 0.022, 0.014)
        leaf.out(f"wicket/strap/{k}", m, "lead")
    ring = lambda q, d: [(v - 0.1 + q * math.sin(a), low + 0.84 + q * math.cos(a) * 1.15, d) for a in np.linspace(0, 2 * math.pi, 9)[:-1]]
    leaf.out("wicket/ring", hull(ring(0.075, f - 0.03) + ring(0.07, f + 0.012)) - hull(ring(0.045, f - 0.012) + ring(0.045, f + 0.1)) + block(v - 0.12, v - 0.08, low + 0.895, low + 0.95, f - 0.03, f + 0.03), "lead")


def fittings(g, r):
    g.cut(turned(tunnel(opening(0.75, 2.12, 0.2, sink=0.0, sides=6), -2.44, -1.7), 0, 0.0, -0.395, (-1, 0)), "opening", "recess", "built")
    bench(g, 2.06, 2.5, -0.8, 0.0, 0.0, "recess/bench", 0.45)
    g.place("bench", "Keep door guard seat", 2.06, 0.45, -0.395, (-1, 0), (0.75, 0.38))
    g.cut(block(-2.12, -1.7, 1.5, 1.83, -0.6, -0.32), "opening", "lamp", "built")
    g.cut(block(-6.15, -1.7, 1.53, 1.77, 1.23, 1.47), "opening", "barhole", "built")
    g.cut(block(1.7, 2.17, 1.53, 1.77, 1.23, 1.47), "opening", "barhole", "built")
    g.cut(block(1.72, 2.4, 1.11, 1.29, -1.48, -1.3), "opening", "barhole/inner", "built")
    g.cut(block(-2.12, -1.72, 1.11, 1.29, -1.48, -1.3), "opening", "barhole/inner", "built")
    for s in DROPS: murder(g, s, 0.265, 3.93, 4.62, size=0.34, name=f"Keep door drop {s:.1f}")
    for side in (-1, 1): g.cut(drum(side * 1.63, 1.1, 0.075, -0.1, 0.5, sides=14), "opening", "pivot")
    g.add(hull([(s, y, d) for s, a in ((1.95, 0.16), (1.6, 0.13), (1.52, 0.07)) for d in (1.1 - a, 1.1 + a) for y in (3.24, 3.5)]), CUT, "pivot/stone")
    g.add(hull([(s, y, d) for s, a, y in ((-1.95, 0.16, 3.24), (-1.95, 0.16, 3.5), (-1.74, 0.13, 3.27), (-1.72, 0.1, 3.44)) for d in (1.1 - a, 1.1 + a)]), CUT, "pivot/stone")
    g.cut(drum(1.63, 1.1, 0.07, 3.1, 3.4, sides=14), "opening", "pivot")
    clear = opening(3.38, 3.68, 1.55, sink=0.02)
    west = west_side(g)
    for word, side in (("left", west), ("right", -west)): lining(Leaf(g, f"leaf/{word}", side, 1.66, 0.012, clear, 1.63, wicket=(-0.86, 0, 0.6, 1.25) if side < 0 else None, brace=False, cover=side < 0), clear)
    g.place("door", "Keep door leaf", 0, 0, 1.63, (0, 1), (3.24, 3.68))
    bar(g, 2 * HALL, 1.65, 1.35, reach=0.25)
    leaves(g, 3.24, opening(3.38, 3.68, 0.8, sink=0.02), -1.12, name="inner")
    bar(g, 2 * HALL, 1.2, -1.39, reach=0.22, size=0.15, name="innerbar")


def door(w):
    g = Gate(w, 8)
    r, face = g.w.rng("keep door"), skin(g)
    foot = g.foot(-3, 3, -2, 3)
    shell(g, foot)
    g.then()
    front_(g, r)
    arches(g, r)
    above(g, r, face)
    passage(g, r)
    clearway(g, -1.5, 1.5, 1.55, 2.9, lambda d: 0.0, high=3.0, under=0.0)
    clearway(g, -HALL, HALL, -1.47, 1.6, lambda d: 0.0, high=3.0, under=0.4)
    g.then()
    fittings(g, r)
    g.place("gate", "Keep door", 0, 0, F, (0, 1), (3.0, 3.6))
    g.way("passage", [(0, 0, F + 1.2, 3.0, 3.6), (0, 0, F, 3.0, 3.6), (0, 0, 1.5, 3.0, 3.6), (0, 0, -1.1, 3.0, 3.6), (0, 0, -2.4, 3.0, 3.6)])
    g.then()
    for s in DROPS: g.cut(block(s - 0.17, s + 0.17, 3.6, 5.2, 0.095, 0.435), "opening", "murder", "built")
    g.done()


RAISE = 3.5
OLD, PLANE, NEW, FINE = 0.22, 1.86, 1.715, 1.69
BEND = (1.2 ** 2 + 1.35 ** 2) / 2.4


def raised(g, by):
    q = copy.copy(g)
    q.sill, q.walk, q.m = g.sill + by, g.walk - by, g.m.copy()
    q.m[1, 3] = q.sill
    return q


def tile(s0, s1, y0, y1, back, face, e=0.01, t=0.005):
    return hull([(s, y, d) for s in (s0 - t, s1 + t) for y in (y0 - t, y1 + t) for d in (back, face - e)] + [(s, y, face) for s in (s0 + e, s1 - e) for y in (y0 + e, y1 - e)])


def coursed(g, r, region, box, piece, low, high, short, long, face=lambda s, y: FINE):
    s0, s1, y, top = box
    joints = []
    while y < top:
        h, s, now = r.uniform(low, high), s0 - r.uniform(0, 0.3), []
        while s < s1:
            for _ in range(10):
                e = s + r.uniform(short, long)
                if all(abs(e - j) > 0.06 for j in joints): break
            now.append(e)
            for part in (tile(s, e, y, y + h, 1.37, face((s + e) / 2, y + h / 2) + r.uniform(-0.009, 0.006)) ^ region).decompose():
                if part.volume() > 0.0009: g.add(part, CUT, piece)
            s = e
        y, joints = y + h, now


def robbed(g, r, face):
    c = (OLD + 1.2 - BEND, 1.65)
    at = shares(r, 0.2, 0.74, 2, 0.8, 1.2) + shares(r, 0.74, 1.2, 3, 0.8, 1.2)[1:]
    for k, (a, b) in enumerate(zip(at, at[1:])):
        far = BEND + r.uniform(0.27, 0.36) + (0.12 if k % 2 else 0)
        f = min(face(c[0] + far * math.sin(t), c[1] + far * math.cos(t)) for t in (a, b))
        deep = r.uniform(0.045, 0.055) if k < 2 else r.uniform(0.13, 0.17)
        g.cut(hull([(c[0] + q * math.sin(t), c[1] + q * math.cos(t), d) for t in (a - 0.004, b + 0.004) for q in (BEND + 0.03, far) for d in (f - deep, f + 0.6)]), "rubble", "robbed", "built")


def oldarch(g, r, foot):
    for side in (-1, 1):
        for k, (y0, y1) in enumerate(beds(r, -0.35, 1.65, 0.3, 0.52)):
            c = r.uniform(0.02, 0.055) if y0 < 1.2 else 0.018
            far = r.uniform(1.42, 1.52) if k % 2 else r.uniform(1.66, 1.8)
            g.add(laid([(OLD + side * s, d) for s, d in ((1.2, 1.38), (1.2, PLANE - c), (1.2 + c, PLANE), (far - 0.015, PLANE), (far, PLANE - 0.015), (far, 1.45))], y0, y1, (side, -1), e=0.018).translate((0, 0, r.uniform(-0.012, 0.012))), CUT, "old/jamb")
    end = math.pi / 2 - math.atan2(1.35, BEND - 1.2)
    far = [BEND + r.uniform(0.32, 0.47) for _ in range(6)]
    ringed(g, r, (OLD - 1.2 + BEND, 1.65), lambda k: [(BEND, 1.38), (BEND, PLANE - 0.03), (BEND + 0.03, PLANE), (far[k], PLANE), (far[k], 1.38)], [-math.pi / 2, -1.33, -1.08], "old/arch", lift=0.012)
    g.add(wedge((OLD + 1.2 - BEND, 1.65), [(BEND, 1.38), (BEND, PLANE - 0.04), (BEND + 0.04, PLANE), (BEND + 0.38, PLANE), (BEND + 0.38, 1.38)], 1.24, math.pi / 2, e=0.018), CUT, "old/arch")
    hollow = lambda s, d: 0.075 - 0.07 * math.exp(-((s - 0.12) / 0.5) ** 2) - 0.05 * max(0.0, (d - 1.86) / 0.09) ** 2
    for s0, s1 in ((OLD - 1.19, 0.32), (0.32, OLD + 1.19)): g.add(worn(s0, s1, 1.42, 1.95, hollow, foot, 5, 4), dict(side=CUT, top="step"), "old/sill")


def filling(g, r, old):
    region = tunnel(inset(old, -0.03), 1.37, 3.0)
    g.add(region ^ block(-3, 3, -0.6, 4, 1, FINE - 0.04), MASONRY, "fill")
    taken = []
    for s, y, a, b, h in ((-0.93, 0.11, 0.4, 0.30, 0.235), (0.72, 0.62, 0.38, 0.2, 0.28), (-0.5, 1.17, 0.36, 0.27, 0.2)):
        ring = lambda q, d: [(s + q, y + q, d), (s + a - q, y + q, d), (s + a - q, y + h - q, d), (s + q, y + b - q, d)]
        g.add(hull(ring(-0.005, 1.4) + ring(-0.005, FINE) + ring(0.012, FINE + 0.014)), CUT, "fill/reused")
        taken.append(hull(ring(0.0, 1.0) + ring(0.0, 3.0)))
    coursed(g, r, region - Manifold.batch_boolean(taken, m3.OpType.Add), (-1.1, 1.5, -0.3, 2.95), "fill", 0.135, 0.225, 0.17, 0.46)


ARCH = (1.02 ** 2 + 0.36 ** 2) / 0.72


def breach(r):
    out = []
    for y0, y1 in beds(r, -0.57, 3.24, 0.26, 0.36):
        ring = math.sqrt(max(0.0, (ARCH + 0.26) ** 2 - max(0.0, y0 - 2.96 + ARCH) ** 2)) + 0.05
        left, right = (min(ring, 1.3), min(ring, 1.3)) if y0 > 2.5 else (1.22, 1.62 if y1 > 0.4 and y0 < 2.2 else 1.25)
        out.append((y0, y1, -left - r.uniform(-0.03, 0.17), right + r.uniform(-0.03, 0.17)))
    return out


def lay(rows, d0, d1, by=0.0):
    return Manifold.batch_boolean([block(s0 - by, s1 + by, y0 - 0.002 - by * (k == 0), y1 + 0.002 + by * (k == len(rows) - 1), d0, d1) for k, (y0, y1, s0, s1) in enumerate(rows)], m3.OpType.Add)


def newdoor(g, r, rows, face):
    region = lay(rows, 1.37, 3.0, 0.025)
    taken = [block(-0.73, 0.73, -0.2, 2.21, 1, 3)]
    for side in (-1, 1):
        for k, (y0, y1) in enumerate(beds(r, 0.0, 1.9, 0.22, 0.36)):
            far = 1.054 if side > 0 and y1 > 0.4 else r.uniform(0.98, 1.06) if (k + (side > 0)) % 2 else r.uniform(1.12, 1.2)
            c = 0.055 if y0 > 0.1 else 0.005
            g.add(laid([(side * s, d) for s, d in ((0.7, 1.32), (0.7, NEW - c), (0.7 + c, NEW), (far, NEW), (far, 1.32))], y0, y1, (side, -1), e=0.01), CUT, "jamb")
            taken.append(block(min(0, side * (far - 0.006)), max(0, side * (far - 0.006)), y0 - 0.002, y1 + 0.002, 1, 3))
        curve = [(0.5 + 0.2 * math.cos(a), 1.9 + 0.2 * math.sin(a)) for a in np.linspace(0, math.pi / 2, 6)]
        shape = [(side * s, y) for s, y in curve + [(0.5, 2.205), (1.04, 2.205), (1.04, 1.895)]]
        g.add(tunnel(shape[::side], 1.32, NEW + 0.008), CUT, "corbelled")
        taken.append(block(min(0, side * 1.034), max(0, side * 1.034), 1.85, 2.21, 1, 3))
    g.add(tile(-1.08, 1.03, 2.2, 2.59, 1.3, NEW + 0.01), CUT, "lintel")
    c, a = (0.0, 2.96 - ARCH), math.asin(1.02 / ARCH)
    ringed(g, r, c, [(ARCH, 1.4), (ARCH, NEW + 0.02), (ARCH + 0.01, NEW + 0.03), (ARCH + 0.24, NEW + 0.03), (ARCH + 0.24, 1.4)], shares(r, -a, a, 11, 0.7, 1.4), "relieving", lift=0.008)
    taken += [block(-1.074, 1.024, 2.2, 2.585, 1, 3), tunnel([(c[0] + q * math.sin(t), c[1] + q * math.cos(t)) for q, e in ((ARCH + 0.012, 1), (ARCH + 0.228, -1)) for t in np.linspace(a * e, -a * e, 9)], 1, 3)]
    for y0, y1 in ((0.52, 1.24), (1.24, 2.06)):
        g.add(tile(1.06, 1.46, y0, y1, 1.36, NEW - 0.005), CUT, "slit")
    taken.append(block(1.04, 1.456, 0.524, 2.056, 1, 3))
    worn_ = lambda s, d: 0.034 - 0.036 * math.exp(-((s + 0.05) / 0.45) ** 2) - 0.04 * max(0.0, (d - 1.66) / 0.09) ** 2
    g.add(worn(-1.02, 1.0, 1.29, 1.75, worn_, -0.23, 8, 5), dict(side=CUT, top="step"), "sill")
    taken.append(block(-1.012, 0.992, -0.224, 0.03, 1, 3))
    def meet(s, y):
        near = min(1.0, max(0.0, (abs(s) - 0.95) / 0.45, (y - 2.55) / 0.45))
        return FINE + max(0.0, face(s, y + RAISE) - 0.012 - FINE) * near
    coursed(g, r, region - Manifold.batch_boolean(taken, m3.OpType.Add), (-1.5, 1.85, -0.6, 3.27), "patch", 0.16, 0.24, 0.2, 0.46, meet)


def healed(r):
    out = []
    for k, (y0, y1) in enumerate(beds(r, 2.27, 2.935, 0.19, 0.25)): out.append((y0, y1, -1.24 - (0.3, 0.14, 0.24, 0.1)[k % 4] * r.uniform(0.85, 1.1), 0.1))
    c, sweep = (OLD - 1.2 + BEND, 1.65), np.linspace(-1.072, -1.75, 7)
    ring = tunnel([c] + [(c[0] + 1.95 * math.sin(a), c[1] + 1.95 * math.cos(a)) for a in sweep], 1.0, 3.2)
    return lay(out, 1.42, 2.7) - ring, lay(out, 1.3, 3.0, 0.02) - ring


def corbels(g, r, face):
    for k, s in enumerate((-0.9, 0.02, 0.88)):
        d = face(s, 5.3 + RAISE)
        for j, (out, y) in enumerate(((0.3, 5.0), (0.6, 5.23))):
            if k == 1: out = (0.3, 0.17)[j]
            if k == 2: out = (0.1, 0.24)[j]
            q = 0.16 if out > 0.25 else 0.03
            prof = [(d - 0.5, y), (d - 0.5, y + 0.235), (d + out, y + 0.235), (d + out, y + q)] + [(d + out - q + q * math.cos(t), y + q - q * math.sin(t)) for t in (0.5, 1.05, 1.57)]
            m = across(prof, s - 0.13 + r.uniform(-0.008, 0.008), s + 0.13 + r.uniform(-0.008, 0.008))
            if out not in (0.3, 0.6): m = m - lump(r, s + 0.1 - 0.16 * j, y + 0.13, d + out + 0.02, (0.24, 0.26, 0.16), 0.4)
            g.add(m, CUT, f"corbel/{k}")


def inside(g):
    g.cut(block(-0.72, 0.72, -0.2, 2.24, 1.2, 1.69) + block(-0.72, 0.72, 0.0, 2.24, 1.6, 2.6), "opening", "passage", "built")
    g.cut(tunnel([(s - 0.1, y) for s, y in opening(1.8, 2.52, 0.24, sink=0.2, sides=8)], -0.9, 1.31), "opening", "passage", "built")
    for low, d0, d1 in ((0.2, -1.22, -0.85), (-0.045, -2.0, -1.2)): g.cut(tunnel(opening(1.52, 2.33, 0.26, sink=low, sides=6), d0, d1), "opening", "passage", "built")
    g.cut(turned(tunnel(opening(0.9, 2.08, 0.18, sink=0.2, sides=6), -1.55, -0.7), 0, 0.0, 0.25, (-1, 0)), "opening", "recess", "built")


def fitted(g, r):
    g.add(worn(-1.2, 0.95, -1.45, 1.3, lambda s, d: -0.012 + 0.004 * min(1, max(0, d + 1.2)) - 0.024 * math.exp(-((s + 0.05) / 0.4) ** 2), -0.4, 8, 7), dict(side="paving", top="paving"), "floor")
    g.add(block(0.93, 1.75, -0.4, -0.012, -0.35, 0.85), dict(side="paving", top="paving"), "floor")
    for m in arrow(1.26, 0.74, NEW, (0, 1), high=1.18, deep=1.06, broad=0.56, lip=0.3): g.cut(m, "opening", "slit", "built")
    g.cut(tunnel([(1.26 + s, y) for s, y in ((-0.065, 0.7), (0.065, 0.7), (0.065, 1.96), (-0.065, 1.96))], NEW - 0.035, NEW + 0.3), "opening", "slit")
    g.place("slit", "Keep stair watching the landing", 1.26, 0.74, NEW, (0, 1), (0.07, 1.18))
    g.cut(block(-3.4, -0.9, 1.0, 1.19, 0.905, 1.095), "opening", "barhole", "built")
    g.cut(block(0.7, 1.06, 1.0, 1.19, 0.905, 1.095), "opening", "barhole", "built")
    Leaf(g, "leaf/right", -1, 0.86, -0.78, [(-0.86, -0.02), (0.78, -0.02), (0.78, 2.27), (-0.86, 2.27)], 1.28, floor=0.012, thick=0.06)
    bar(g.aside(-0.1), 1.8, 1.095, 1.0, reach=0.22, size=0.16)


def stair(w):
    g = Gate(w, 9)
    u = raised(g, RAISE)
    r, face = g.w.rng("keep stair door"), skin(g)
    foot = g.foot(-1.8, 2, -2, 3)
    old = lambda low: [(s + OLD, y) for s, y in opening(2.4, 3.0, 1.35, "pointed", 18, sink=low)]
    g.add(block(-1.6, 2.0, foot, RAISE + 5.5, -1.5, 1.5), MASONRY, "body")
    for low, d in ((0.5, 1.84), (0.0, 2.4)): g.cut(tunnel(old(low), 1.36, d), "opening", "oldarch", "built")
    g.then()
    robbed(g, r, face)
    oldarch(g, r, foot)
    filling(g, r, old(0.55))
    g.then()
    rows = breach(r)
    landing = block(-1.2, 1.3, -0.7, 0.0, 1.68, 2.8) + block(-1.2, 1.3, -0.001, 1.25, 1.8, 2.8)
    u.cut(lay(rows, 1.42, 2.7) - landing, "wall_face", "patch", scope="built")
    out, body = healed(r)
    shut = tunnel(old(0.5), 1.0, 3.2)
    g.cut(out - shut, "wall_face", "healed", scope="built")
    g.then()
    g.add((body - shut) ^ block(-3, 3, 0, 4, 1.3, FINE - 0.04), MASONRY, "healed")
    coursed(g, r, (body - shut) ^ block(-3, 3, 0, 4, 1.37, 3.0), (-1.75, 0.15, 2.2, 2.95), "healed", 0.17, 0.24, 0.2, 0.46, lambda s, y: max(FINE, face(s, y) - 0.012))
    u.add(lay(rows, 1.3, FINE - 0.04, 0.025), MASONRY, "patch")
    inside(u)
    g.then()
    newdoor(u, r, rows, face)
    corbels(u, r, face)
    g.then()
    fitted(u, r)
    f = tuple(g.out)
    w.door("Keep stair door", u.point(0, 0, NEW), f, (1.4, 2.2), -1)
    u.place("gate", "Keep stair", 0, 0, NEW, (0, 1), (1.4, 2.2))
    g.place("arch", "Keep stair old arch walled up", OLD, 0, PLANE, (0, 1), (2.4, 3.0))
    u.way("passage", [(0, -0.05, 2.6, 1.4, 2.4), (0, 0, NEW, 1.4, 2.2), (0, 0, 1.3, 1.4, 2.2), (-0.05, 0, 0.2, 1.4, 2.3), (0, 0, -1.9, 1.5, 2.25)])
    g.done()


def build(w):
    door(w)
    stair(w)

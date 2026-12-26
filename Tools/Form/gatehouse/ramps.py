from gateparts import *

HIGH = 4.06
LEVEL = lambda d: 0.09
IRON = "lead"


def B(side, u0, u1, y0, y1, d0, d1):
    return block(min(side * u0, side * u1), max(side * u0, side * u1), y0, y1, d0, d1)


def turnleft(p):
    return p if sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1])) > 0 else p[::-1]


def sheetof(side, points, d0, d1):
    return tunnel(turnleft([(side * u, y) for u, y in points]), d0, d1)


def rake(side, u0, u1, points):
    return across(turnleft(list(points)), min(side * u0, side * u1), max(side * u0, side * u1))


def balk(a, b, wide, high, nick=0.03, camber=0.0):
    a, b = np.array(a, float), np.array(b, float)
    e = (b - a) / np.linalg.norm(b - a)
    u = np.array([0, 1.0, 0]) if abs(e[1]) < 0.9 else np.array([0, 0, 1.0])
    u = u - (u @ e) * e
    u /= np.linalg.norm(u)
    v = np.cross(e, u)
    w, h = wide / 2, high / 2
    ring = [(w, h - nick), (w - nick, h), (nick - w, h), (-w, h - nick), (-w, nick - h), (nick - w, -h), (w - nick, -h), (w, nick - h)]
    spots = [a, b] + ([(a + b) / 2 + u * camber] if camber else [])
    return hull([p + v * x + u * y for p in spots for x, y in ring])


class Timber:
    def __init__(self, g, name="head"):
        self.g, self.name, self.count, self.pieces = g, name, 0, []

    def __call__(self, m, kind=WOOD):
        if own(self.g, f"{self.name}/{self.count}", m, kind if isinstance(kind, str) else kind["side"]): self.count, _ = self.count + 1, self.pieces.append(m)

    def let(self):
        whole = Manifold()
        for adds, cuts in self.g.stages:
            whole = Manifold.batch_boolean([whole] + adds, m3.OpType.Add)
            if cuts: whole = whole - Manifold.batch_boolean(cuts, m3.OpType.Add)
        whole = whole.transform(np.linalg.inv(np.vstack([self.g.m, [0, 0, 0, 1]]))[:3])
        self.g.then()
        for m in self.pieces:
            for q in (whole ^ m).decompose():
                if q.volume() < 1e-5: continue
                b = q.bounding_box()
                self.g.cut(block(b[0] - 0.012, b[3] + 0.012, b[1] - 0.012, b[4] + 0.012, b[2] - 0.012, b[5] + 0.012), "opening", "seat")


def opened(g, inside, front, rebate, high, lane=None):
    if lane:
        g.cut(block(-2.8, 2.8, 0.09, high, inside - 0.3, front + 0.02), "opening", "passage", "own")
        g.w.cut(g.put(block(-2.8, 2.8, 0.09, high, inside - 0.3, 0.45) + block(-2.8, 1.2, 0.09, high, 0.4, front + 0.02)), "opening", f"{g.name}/passage", "rest")
    else: g.cut(block(-2.8, 2.8, 0.09, high, inside - 0.3, front + 0.02), "opening", "passage", "built")
    for side in (-1, 1): g.cut(B(side, 2.75, 3.07, 0.09, 12, inside - 0.3, rebate), "opening", "rebate", "built")
    clearway(g, -3.06, 3.06, -3.35, rebate, LEVEL, high=high - 0.15, under=0.0)


def hubs(g, side, u, front_, spots, corner=0.13):
    for y, deep, high, run in spots:
        g.cut(hull([(side * (u + a * deep), y + b * high * k, front_ + 0.04 - run * t) for t, q, k in ((0, 1.0, 1.0), (0.45, 0.86, 0.97), (0.8, 0.42, 0.82), (1, -0.02, 0.6)) for a, b in ((-0.3, -1.05), (-0.3, 1.05), (0.72 * q, -0.62), (0.72 * q, 0.66), (q, -0.3), (q, 0.24))]), "opening", "hubwear")
    g.cut(hull([(side * (u + a), y, front_ + c) for y, q in ((0.16, 0.02), (0.36, 0.7), (0.62, 1.0), (0.88, 0.8), (1.16, 0.02)) for a, c in ((-0.02, 0.02), (q * corner, 0.02), (q * corner * 0.42, -q * corner * 0.5), (-0.02, -q * corner))]), "opening", "hubwear")


def arris(g, side, u, d, du, dd, size, y0, y1, piece="chamfer"):
    e = 0.004
    g.cut(hull([(side * (u + a * du), y, d + b * dd) for y0_, y1_, k in ((y0, y1, 1),) for y, q in ((y0_, 0.0), (y0_ + size, 1), (y1_ - size, 1), (y1_, 0.0)) for a, b in ((-e, -e), (size * q + e, -e), (-e, size * q + e))]), "opening", piece)


def quoins(g, s, d, hs, hd, y0, y1, piece, skip=(), gone=(), reach=(0.45, 0.26)):
    r = g.w.rng(f"{g.name} {piece} {s:.1f} {d:.1f} {y0:.1f}")
    y, k = y0, 0
    q = lambda a, b, lo, hi, out: block(min(s - hs * out, s + hs * a), max(s - hs * out, s + hs * a), lo, hi, min(d - hd * out, d + hd * b), max(d - hd * out, d + hd * b))
    while y < y1 - 0.02:
        e = y + r.uniform(0.23, 0.38)
        if y1 - e < 0.17: e = y1
        a, b = (v * r.uniform(0.9, 1.12) for v in (reach if k % 2 else reach[::-1]))
        if any(lo < e and y < hi for lo, hi in skip): pass
        elif any(lo < (y + e) / 2 < hi for lo, hi in gone): g.cut(q(a * r.uniform(0.6, 0.95), b * r.uniform(0.6, 0.95), y, e + 0.002, 0.3), "rubble", piece)
        else: g.add(q(a, b, y, e, r.uniform(0.026, 0.05)), "dressed", piece)
        y, k = e, k + 1




def wing(g, side, u, steps_, d0=0.46, d1=1.0):
    r = g.w.rng(f"{g.name} wing {side}")
    line = sorted(g.local(p) for leg in legs(g.q["wall"])[g.q["leg"] - 1:g.q["leg"] + 2] for p in (leg.a, leg.b))
    bend = lambda s: float(np.interp(s, [p[0] for p in line], [p[1] for p in line]))
    run = lambda a, b, lo, hi, c, e: hull([(side * v, y, d + bend(side * v)) for v in (a, b) for y in (lo, hi) for d in (c, e)])
    for a, b, y in steps_:
        g.add(run(u + a, u + b, -0.9, y, d0, d1), dict(side="wall_face", top="rubble"), "wing")
        m, e = r.uniform(0.15, 0.32), r.uniform(0.14, 0.3)
        c = a + r.uniform(0.04, max(0.06, b - a - m))
        if r.random() < 0.75: g.add(run(u + c, u + min(b - 0.03, c + m), y - 0.05, y + r.uniform(0.08, 0.22), d0 + r.uniform(0.03, 0.2), d0 + 0.21 + e), "rubble", "wing")


def ragged(g, side, u0, u1, d0, d1, y, name, share=0.7, low=0.1, high=0.3):
    r = g.w.rng(f"{g.name} ragged {name}")
    d = d0
    while d < d1 - 0.12:
        e, u = min(d1, d + r.uniform(0.24, 0.44)), u0
        if d1 - e < 0.14: e = d1
        while u < u1 - 0.1:
            v = min(u1, u + r.uniform(0.22, 0.46))
            if u1 - v < 0.14: v = u1
            if r.random() < share: g.add(B(side, u + r.uniform(0.02, 0.05), v - r.uniform(0, 0.04), y - 0.06, y + r.uniform(low, high), d + r.uniform(0.02, 0.05), e - r.uniform(0, 0.04)), "rubble", "pier/stump")
            u = v
        d = e


def gully(g, s, top, name, d=1.2):
    lid = 0.4 if top < 0.2 else -0.02
    g.cut(hull([(s + a, y, t) for a in (-0.09, 0.09) for y, t in ((-0.05, -1.6), (0.14 + max(0, lid), -1.6), (-0.11, 0.55), (0.10 + max(0, lid), 0.55))]), "paving", "gully", "built")
    g.cut(hull([(s + a, y, t) for a in (-0.09, 0.09) for y, t in ((-0.11, 0.5), (0.06, 0.5), (-0.17, d + 0.3), (0.02, d + 0.3))]), "opening", "gully", "built")
    spout(g, s, -0.14, d, (0, 1), thick=0.6, reach=0.62, name=name)
    g.place("drain", f"{name} inlet", s, -0.05, -1.3, (0, -1), (0.18, 0.17))


def hang(g, side, name, d, high, wicket=None, braces=True, thick=0.075, floor=0.1):
    leaf = Leaf(g, f"leaf/{name}", side, 2.975, 0.012, [(-3.2, -0.02), (3.2, -0.02), (3.2, high), (-3.2, high)], d, floor=floor, turn=-side * math.pi / 2, wicket=wicket, thick=thick, brace=braces, cover=side < 0)
    y, edge, pin = floor + 0.80 * high + 0.02, side * 2.975, leaf.pin
    m = tunnel(turnleft([(edge + side * 0.03, y - 0.05), (edge - side * 2.2, y - 0.03), (edge - side * 2.42, y), (edge - side * 2.2, y + 0.03), (edge + side * 0.03, y + 0.05)]), d - 0.02, d + 0.022)
    for q in np.linspace(0.15, 2.1, 5): m = m + nail(edge - side * q, y, d + 0.022, 0.022, 0.014)
    leaf.out("strap/3", m, IRON)
    leaf.out("eye/3", drum(pin[0], pin[1], 0.055, y - 0.07, y + 0.07, sides=10) + block(min(pin[0], edge), max(pin[0], edge) + 0.01, y - 0.05, y + 0.05, pin[1] - 0.03, d - 0.02), IRON)
    g.add(drum(pin[0], pin[1], 0.032, y - 0.13, y + 0.10, sides=8) + B(side, 2.99, 3.5, y - 0.16, y - 0.10, pin[1] - 0.045, pin[1] + 0.045), IRON, f"leaf/{name}/pintle/2")
    if wicket:
        a, b, back = edge - side * 0.2, side * 0.2, d - thick
        for k, (p, q) in enumerate(((floor + 0.56 * high + 0.14, floor + 0.80 * high - 0.12),)):
            leaf.out(f"brace/{k}", hull([(s, h, t) for s, h0 in ((a, p), (b, q - 0.2)) for h in (h0, h0 + 0.2) for t in (back - 0.06, back + 0.002)]))
        w = wicket
        for k, h in enumerate((0.36, 0.72)):
            s0, s1 = w[0] + side * w[2] / 2, w[0] - side * (w[2] / 2 - 0.12)
            z = floor + 0.22 + w[3] * h * 1.1
            leaf.out(f"wicket/strap/{k}", block(min(s0 + side * 0.12, s1), max(s0 + side * 0.12, s1), z - 0.03, z + 0.03, d - 0.01, d + 0.02), IRON)
        leaf.out("wicket/ring", hull([(w[0] - side * (w[2] / 2 - 0.12) + a, floor + 0.22 + w[3] * 0.55 + b, t) for a, b in ((-0.05, 0), (0.05, 0), (0, -0.08), (0, 0.06)) for t in (d - 0.01, d + 0.035)]), IRON)
    return leaf


def oldpintle(g, side, u, y, d, stub=True):
    g.add(B(side, u - 0.027, u + 0.4, y - 0.23, y + 0.2, d - 0.25, d + 0.22), "dressed", "oldpintle")
    if stub: g.add(drum(side * (u - 0.055), d, 0.036, y - 0.05, y + 0.12, sides=8) + B(side, u - 0.06, u + 0.2, y - 0.09, y - 0.03, d - 0.04, d + 0.04), IRON, "oldpintle")
    else: g.cut(B(side, u - 0.1, u + 0.16, y - 0.07, y + 0.06, d - 0.06, d + 0.07), "opening", "oldpintle")


def ring(side, spring, inner, outer, angles, d0, d1, r):
    for a, b in zip(angles, angles[1:]):
        t, f = r.uniform(-0.05, 0.06), r.uniform(-0.014, 0.02)
        a, b = math.radians(a - 0.3), math.radians(b + 0.3)
        yield hull([(side * q * math.cos(k), spring + q * math.sin(k), d) for q in (inner + r.uniform(0, 0.012), outer + t) for k in (a, (a + b) / 2, b) for d in (d0, d1 + f)])


def ladderstair(g, u, side, d, y0, y1, run, wide=0.80, piece="ladder"):
    n = int(round((y1 - y0) / 0.21))
    at = lambda y: d - run * (y1 - y) / (y1 - y0)
    for e in (-1, 1):
        s = side * u + e * (wide / 2 - 0.035)
        g.add(hull([(s + a, y + b, t) for a in (-0.035, 0.035) for y, b, t in ((y0, -0.12, at(y0) - 0.22), (y0, -0.12, at(y0) + 0.12), (y0, 0.10, at(y0) - 0.22), (y1, -0.02, d + 0.14), (y1, -0.34, d + 0.06), (y1, 0.0, d - 0.12))]), WOOD, f"{piece}/string")
    for k in range(1, n):
        y = y0 + (y1 - y0) * k / n
        g.add(block(side * u - wide / 2 + 0.03, side * u + wide / 2 - 0.03, y - 0.06, y, at(y) - 0.12, at(y) + 0.11), dict(side=WOOD, top="step"), f"{piece}/tread/{k}")
    e = side * (u + wide / 2 - 0.035)
    for y in (y0 + 0.35, (y0 + y1) / 2, y1 - 0.25): g.add(block(e - 0.035, e + 0.035, y - 0.05, y + 0.98, at(y) - 0.04, at(y) + 0.04), WOOD, f"{piece}/rail")
    g.add(balk((e, y0 + 0.35 + 0.93, at(y0 + 0.35) - 0.06), (e, y1 - 0.25 + 0.93, at(y1 - 0.25) + 0.06), 0.07, 0.08, 0.012), WOOD, f"{piece}/rail")
    g.place("ladder", f"{g.q['name']} ladder stair", side * u, y0, at(y0), (0, 1), (wide - 0.14, y1 - y0))
    return at


def west(w):
    g = Gate(w, 6)
    r = g.w.rng("west ramp")
    spring, floor, landing = 4.1, 4.72, 4.68
    front_, inside, rebate, D = 1.55, -1.65, 0.15, 0.10
    foot = g.foot(-4.4, 4.4, -1.7, 2.4)
    rear = g.foot(-4.4, 4.4, -3.2, -1.3)
    wide = {-1: 4.3, 1: 4.1}
    arc = lambda q, a: (q * math.cos(math.radians(a)), spring + q * math.sin(math.radians(a)))
    skin = {
        -1: [(4.3, 3.9), (3.36, 3.9)] + [arc(3.36, a) for a in (0, 10, 20, 30, 38)] + [(2.76, 6.30), (2.76, 6.52), (3.0, 6.54), (3.02, 6.76), (2.88, 6.78), (2.90, 7.02), (3.24, 7.04), (3.26, 7.26), (3.7, 7.28), (3.72, 7.5), (4.3, 7.46)],
        1: [(4.1, 3.9), (3.36, 3.9)] + [arc(3.36, a) for a in (0, 7, 14, 21)] + [(3.4, 5.31), (3.42, 5.54), (3.3, 5.56), (3.32, 5.80), (3.62, 5.82), (3.64, 6.02), (4.1, 6.0)]}
    core = {
        -1: [(4.3, 3.9), (3.12, 3.9), (3.12, 4.95), (3.34, 4.97), (3.36, 5.34), (3.16, 5.36), (3.18, 5.66), (3.42, 5.68), (3.44, 6.1), (3.3, 6.12), (3.32, 6.46), (3.62, 6.48), (3.64, 6.86), (3.96, 6.88), (3.98, 7.1), (4.3, 7.08)],
        1: [(4.1, 3.9), (3.12, 3.9), (3.12, 4.9), (3.42, 4.92), (3.44, 5.36), (3.78, 5.38), (3.8, 5.72), (4.1, 5.7)]}
    back = {
        -1: [(4.3, 3.9), (3.12, 3.9), (3.12, 4.9), (3.5, 4.92), (3.52, 5.44), (3.36, 5.46), (3.38, 5.84), (3.8, 5.86), (3.82, 6.34), (4.3, 6.32)],
        1: [(4.1, 3.9), (3.12, 3.9), (3.12, 4.86), (3.6, 4.88), (3.62, 5.16), (4.1, 5.14)]}
    for side in (-1, 1):
        end = wide[side]
        g.add(B(side, 2.8, end, foot, spring, inside, 0.97), WALKED, "pier")
        g.add(B(side, 3.05, end, foot, spring, 0.9, front_), piece="pier")
        g.add(B(side, 2.8, end, 3.9, landing, inside, rebate + 0.02), WALKED, "pier")
        g.add(sheetof(side, skin[side], 1.0, front_), piece="haunch")
        g.add(sheetof(side, core[side], 0.52, 1.02), dict(side="rubble", top="rubble", bottom="rubble"), "haunch/core")
        g.add(sheetof(side, back[side], 0.10, 0.54), dict(side="rubble", top="rubble", bottom="rubble"), "haunch/core")
    g.add(B(-1, 4.02, 4.3, 4.6, 5.42, -0.95, 0.2) + B(-1, 4.06, 4.3, 4.6, 5.1, -1.3, -0.9), piece="landing")
    g.add(B(1, 3.78, 4.1, 4.6, 5.02, -1.0, 0.2) + B(1, 3.7, 4.1, 4.6, 4.92, -1.64, -1.3) + B(1, 3.86, 4.1, 4.6, 4.86, -1.35, -0.95), piece="landing")
    g.add(rake(-1, 3.1, 4.04, [(-1.2, rear), (-2.86, rear), (-2.72, 1.9), (-1.62, 3.5), (-1.2, 3.5)]), dict(side="wall_face", top="dressed"), "counterfort")
    g.add(rake(1, 3.14, 3.86, [(-1.2, rear), (-2.5, rear), (-2.34, 1.35), (-1.62, 2.5), (-1.2, 2.5)]), dict(side="wall_face", top="dressed"), "counterfort")
    wing(g, -1, 4.2, ((0, 0.26, 1.94), (0.24, 0.42, 1.22)))
    wing(g, 1, 4.0, ((0, 0.34, 1.34), (0.32, 0.9, 0.66), (0.88, 1.06, 0.24)))
    quoins(g, -4.3, front_, 1, -1, -4.6, 7.2, "quoin", ((0.02, 1.2), (3.86, 4.12)), ((1.55, 2.0),))
    quoins(g, -4.3, inside, 1, 1, 0.0, 4.58, "quoin")
    quoins(g, 4.1, front_, -1, -1, -4.6, 5.78, "quoin", ((2.4, 3.86),), ((0.75, 1.65),))
    quoins(g, 4.1, inside, -1, 1, -0.2, 4.58, "quoin", gone=((0.9, 1.3),))
    opened(g, inside, front_, rebate, HIGH)
    for side in (-1, 1):
        g.cut(B(side, 2.7, 3.32, HIGH - 0.005, HIGH + 0.45, 0.165, 0.615), "opening", "beamhole")
        g.cut(B(side, 2.9, 3.5, HIGH + 0.135, 5.0, -1.26, -0.88), "opening", "beamhole")
        arris(g, side, 2.8, 0.95, 1, -1, 0.09, 0.95, 3.7)
        arris(g, side, 3.05, front_, 1, -1, 0.11, 0.7, 3.75)
    hubs(g, -1, 2.8, 0.97, ((0.62, 0.062, 0.36, 0.70), (0.88, 0.034, 0.24, 0.42)), 0.14)
    hubs(g, 1, 2.8, 0.97, ((0.66, 0.05, 0.33, 0.58), (0.42, 0.034, 0.2, 0.74)), 0.12)
    for side, y, d, size in ((-1, 1.62, 0.95, (0.34, 0.27, 0.3)), (-1, 2.72, 0.95, (0.24, 0.24, 0.36)), (1, 2.2, 0.95, (0.3, 0.26, 0.26))): notch(g, side * 2.8, y, d, size)
    for side, y, size in ((-1, 2.15, (0.42, 0.28, 0.22)), (1, 1.35, (0.3, 0.25, 0.3)), (1, 3.05, (0.36, 0.24, 0.2))): notch(g, side * 3.08, y, front_, size, seed=1)
    d = D - 0.285
    g.cut(B(-1, 3.0, 3.74, 1.425, 1.675, d - 0.125, d + 0.125), "opening", "barhole")
    g.cut(B(1, 3.0, 3.34, 1.425, 1.86, d - 0.125, d + 0.125) + B(1, 3.0, 3.34, 1.60, 1.86, -0.92, d + 0.12), "opening", "barhole")
    g.cut(B(-1, 3.0, 3.95, 1.28, 1.51, -1.29, -1.05), "opening", "oldbarhole")
    g.cut(B(1, 3.0, 3.38, 1.28, 1.51, -1.29, -1.05), "opening", "oldbarhole")
    putlogs(g, front(front_), (-4.25, -3.05), (1.35, 2.75, 5.35), avoid=[(-3.3, -2.8, 1.9, 2.4)], pace=0.8)
    putlogs(g, front(front_), (3.05, 4.05), (0.95, 5.1), pace=0.8, piece="putlog/2")
    putlogs(g, front(inside, -1), (-4.25, 4.05), (3.85,), avoid=[(-2.9, 2.9, 0, 9)], piece="putlog/rear")
    crack(g, [(-3.62, 4.35), (-3.5, 5.0), (-3.56, 5.7), (-3.3, 6.4), (-3.36, 7.2)], front_, wide=(0.05, 0.085), deep=0.3)
    gully(g, 4.52, 0.1, "West ramp east spout", 0.86)
    g.then()
    for side, angles in ((-1, (0, 8.2, 13.6, 23.0, 30.4, 39.2)), (1, (0, 9.4, 15.2, 22.4))):
        for m in ring(side, spring, 3.05, 3.46, angles, 0.98, front_ + 0.045, r): g.add(m, "dressed", "springer")
        for m in ring(side, spring, 2.81, 3.2, (0, 7.6) if side < 0 else (0, 4.6), 0.66, 0.96, r): g.add(m, "dressed", "springer")
        g.add(B(side, 2.96, wide[side] - (0.0 if side < 0 else 0.62), 3.87, spring + 0.005, 0.99, front_ + 0.1), "dressed", "impost")
        g.cut(hull([(side * (2.9 + a), 3.86 + b, front_ + 0.12 + c) for a in (0, 2) for b, c in ((-0.02, 0), (-0.02, -0.1), (0.1, 0.0))]), "dressed", "impost")
    for m in ring(-1, spring, 3.56, 3.72, (3, 13, 21.5, 31), front_ - 0.1, front_ + 0.13, r): g.add(m, "dressed", "hood")
    g.add(B(-1, 3.54, 3.80, 4.13, 4.33, front_ - 0.1, front_ + 0.17), "dressed", "hood")
    renew(g, [(2.42, 2.70, 3.34, 4.12), (2.70, 3.04, 3.12, 4.12), (3.04, 3.33, 3.46, 4.12), (3.33, 3.66, 3.2, 4.12), (3.66, 3.85, 3.5, 4.12)], front_, "renew/haunch")
    fallen(g, [(0.1, -4.36, -3.5), (0, -4.36, -3.3), (0, -4.36, -3.62), (0, -4.36, -3.88)], front_, "fallen/foot", deep=0.14)
    g.add(B(1, 3.13, 3.4, 1.25, 1.52, -1.32, -1.03), "rubble", "oldbarhole")
    for side in (-1, 1): g.add(B(side, 3.13, 3.53, 4.56, 4.65, -1.28, -0.86), "dressed", "beamhole")
    buttress(g, -4.04, -3.0, front_, [(-2.7, 0.72, 0.6), (-0.62, 0.36, 0.42)], foot, "buttress/west")
    buttress(g, 3.0, 3.84, front_, [(-1.35, 0.42, 0.5)], foot, "buttress/east")
    for side, size in ((-1, 0.25), (1, 0.22)): bumper(g, side * 3.08, 1.24, y=0.0, size=size, high=0.72 if side < 0 else 0.6, piece="guard")
    for side, d in ((-1, -3.34), (1, -3.3)): bumper(g, side * 3.38, d, y=0.0, size=0.27, high=0.7, piece="bollard")
    for side in (-1, 1):
        for y in (0.33, 2.44, 3.44): g.add(B(side, 3.043, 3.55, y - 0.27, y + 0.2, -0.36, 0.17), "dressed", "pintleblock")
    oldpintle(g, -1, 3.07, 0.86, -0.92)
    oldpintle(g, -1, 3.07, 2.98, -0.92)
    oldpintle(g, 1, 3.07, 0.92, -0.92, False)
    oldpintle(g, 1, 3.07, 3.0, -0.92)
    for side, name in ((-1, "left"), (1, "right")): hang(g, side, name, D, 4.17)
    g.place("door", "West ramp leaves", 0, 0, D, (0, 1), (5.6, HIGH))
    bar(g, 5.6, 4.36, -1.84, reach=0.48)
    for k, s in enumerate((-1.02, 0.98)): rope(g, [(s, floor + 0.86, -1.67), (s, floor + 1.03, -1.62), (s, floor + 1.0, -1.545), (s, floor + 0.86, -1.545), (s, floor + 0.72, -1.62), (s, 4.5, -1.71), (s, 4.23, -1.72), (s, 4.225, -1.955), (s, 4.49, -1.97), (s, floor + 0.7, -1.7)], str(k), 0.022)
    g.place("barhole", "West ramp bar when shut", 0, 1.55, d, (0, -1), (6.56, 0.2))
    gallery(g, r, floor)
    ladderstair(g, 3.82, -1, inside, 0.03, landing, 3.0, wide=0.86)
    for s0, s1 in ((-3.33, -2.88), (2.88, 4.0)):
        for s in (s0, s1): g.add(block(s - 0.045, s + 0.045, landing - 0.02, landing + 0.98, inside + 0.03, inside + 0.12), WOOD, "gallery/rail")
        for y in (0.5, 0.92): g.add(block(s0 - 0.03, s1 + 0.03, landing + y - 0.04, landing + y + 0.04, inside + 0.045, inside + 0.105), WOOD, "gallery/rail")
    for k in range(11):
        c = (3.35 + 0.42 * (k % 3) / 2 + r.uniform(-0.05, 0.05), landing + 0.09 + 0.17 * (k // 6), -1.35 + 0.95 * ((k % 6) // 3) + r.uniform(-0.1, 0.1) + 0.2 * (k // 6))
        q = r.uniform(0.08, 0.13)
        own(g, f"stones/{k}", hull([(c[0] + q * a * r.uniform(0.7, 1.1), c[1] + q * b * 0.8 * r.uniform(0.75, 1.1), c[2] + q * e * r.uniform(0.7, 1.1)) for a in (-1, 1) for b in (-1, 1) for e in (-1, 1)]), "block")
    g.place("gate", "West ramp", 0, 0, 1.0, (0, 1), (5.6, HIGH))
    g.place("walk", "West ramp gallery", 0, floor, -0.5, (0, 1), (5.8, 2.3))
    g.way("passage", [(0, 0, 3.0, 4.9, 4.0), (0, 0, 1.0, 5.6, 4.0), (0, 0, -1.6, 5.6, 4.0), (0, 0.03, -3.6, 5.0, 4.0)])
    g.way("gallery ladder", [(-3.82, 0.03, -5.2, 0.7, 2.0), (-3.82, 0.03, -4.7, 0.7, 2.0), (-3.82, landing, -1.6, 0.7, 2.0), (-3.6, landing, -0.6, 0.7, 2.0), (-2.4, floor, -0.6, 0.8, 1.8), (2.6, floor, -0.6, 0.8, 1.8)])
    g.timber.let()
    g.done()
    return g


def gallery(g, r, floor):
    head = g.timber = Timber(g)
    top = floor - 0.065
    head(balk((-3.27, HIGH + 0.21, 0.39), (3.27, HIGH + 0.22, 0.39), 0.42, 0.42, 0.045))
    head(balk((-3.44, HIGH + 0.315, -1.07), (3.42, HIGH + 0.315, -1.07), 0.32, 0.34, 0.035))
    spots = [-2.56, -1.52, -0.5, 0.54, 1.56, 2.58]
    for s in spots: head(balk((s + r.uniform(-0.02, 0.02), top - 0.105, -2.0 - r.uniform(0, 0.08)), (s, top - 0.105, 0.87), 0.17, 0.21, 0.02))
    for k in (1, 4):
        s = spots[k] + 0.13 * (1 if k == 1 else -1)
        for d in (-1.97, -1.71): head(block(s - 0.035, s + 0.035, 4.19, top - 0.03, d - 0.03, d + 0.03), IRON)
        head(block(s - 0.035, s + 0.035, 4.19, 4.255, -2.0, -1.68), IRON)
        head(block(s - 0.15, s + 0.06, top - 0.09, top - 0.02, -2.0, -1.68) if k == 1 else block(s - 0.06, s + 0.15, top - 0.09, top - 0.02, -2.0, -1.68), IRON)
    d, k = -1.62, 0
    while d < 0.5:
        e = min(0.57, d + r.uniform(0.2, 0.32))
        if 0.57 - e < 0.12: e = 0.57
        cut = spots[1 + (k * 2 + 1) % 4] + r.uniform(-0.03, 0.03)
        lift = r.uniform(-0.006, 0.006)
        for a, b in ((-3.1 + r.uniform(-0.04, 0.02), cut - 0.004), (cut + 0.004, 3.1 + r.uniform(-0.02, 0.04))): head(block(a, b, top - 0.004, floor + lift, d + 0.004, e - 0.004))
        d, k = e, k + 1
    tall = (0, 2, 4)
    for k, s in enumerate(spots):
        head(block(s - 0.075, s + 0.075, top - 0.21, 6.5 + r.uniform(-0.03, 0.05), 0.75, 0.885))
        if k in (0, 2, 3, 5): head(hull([(s + a, y, t) for a in (-0.055, 0.055) for y, t in ((5.62, 0.78), (5.78, 0.78), (floor - 0.01, 0.06), (floor - 0.01, 0.2))]))
    for a, b, y in ((-2.98, 0.0, 5.52), (0.0, 3.0, 5.50)): head(block(a, b, y - 0.07, y + 0.07, 0.755, 0.88))
    for k in tall:
        a, b = (spots[k] - 0.075 if k else -2.62), (spots[k + 1] + 0.075)
        head(block(a, b, 6.3, 6.43, 0.755, 0.88))
    s = -3.0
    edges = [-3.0]
    while s < 3.0:
        e = s + r.uniform(0.19, 0.3)
        near = [c for c in spots[1:5] if abs(c - e) < 0.13]
        if near: e = near[0]
        if 3.0 - e < 0.14: e = 3.0
        edges.append(e)
        s = e
    for a, b in zip(edges, edges[1:]):
        c = (a + b) / 2
        bay = max(0, min(4, sum(c > q for q in spots) - 1))
        high = 6.56 + r.uniform(-0.05, 0.07) if bay in tall else 5.62 + r.uniform(-0.015, 0.02)
        m = block(a + 0.004, b - 0.004, 4.36 - r.uniform(0, 0.09), high, 0.88 + 0.004 * r.integers(0, 3), 0.945 + r.uniform(0, 0.012))
        if bay in tall:
            q = (spots[bay] + spots[bay + 1]) / 2
            m = m - block(q - 0.045, q + 0.045, 5.68, 6.22, 0.5, 1.2)
        for part in m.decompose(): head(part)
    for k in tall: g.place("slit", f"West ramp gallery {k}", (spots[k] + spots[k + 1]) / 2, 5.68, 0.94, (0, 1), (0.09, 0.54))
    for k, lean in ((1, 0.62), (3, 0.05)):
        a, b = spots[k] + 0.03, spots[k + 1] - 0.03
        head(balk((spots[k] - 0.02, 6.47, 0.93), (spots[k + 1] + 0.02, 6.47, 0.93), 0.09, 0.09, 0.02))
        n = 4
        for j in range(n):
            u, v = a + 0.02 + (b - a - 0.04) * j / n, a + 0.02 + (b - a - 0.04) * (j + 1) / n - 0.008
            q = lambda t, o: (6.45 - t * math.cos(lean) + o * math.sin(lean), 0.98 + t * math.sin(lean) + o * math.cos(lean))
            head(hull([(s, *q(t, o)) for s in (u, v) for t in (-0.02, 0.86 + 0.01 * (j % 2)) for o in (0.0, 0.062)]))
        for t in (0.16, 0.66): head(hull([(s, *q(t + e, o)) for s in (a + 0.06, b - 0.06) for e in (-0.05, 0.05) for o in (-0.06, 0.004)]))
        if lean > 0.3:
            y, d = q(0.7, -0.03)
            head(balk((a + 0.16, 5.62, 0.86), (a + 0.16, y, d), 0.065, 0.065, 0.012))
    for k, (a, b) in enumerate(zip(spots, spots[1:])):
        if k in (0, 3): head(block(a + 0.1, b - 0.1, floor - 0.06, floor + 0.004, 0.585, 0.872))
        else: head(hull([(s, y, t) for s in (a + 0.1, b - 0.1) for y, t in ((floor + 0.005, 0.70), (floor + 0.005, 0.635), (floor + 0.29, 0.75), (floor + 0.29, 0.685))]))
        g.place("hole", f"West ramp drop {k}", (a + b) / 2, floor, 0.73, (0, 1), (b - a - 0.2, 0.29))
    for a, b, y in ((0.13, 0.33, 5.94), (0.338, 0.55, 6.05), (0.558, 0.748, 6.02)): head(block(2.945, 3.0, floor + 0.012, y, a, b))
    for y in (floor + 0.3, 5.7): head(block(2.88, 2.944, y - 0.06, y + 0.06, 0.13, 0.745))
    for k in (0, 2, 3, 5): head(block(spots[k] - 0.06, spots[k] + 0.06, top - 0.2, floor + 1.02 + r.uniform(-0.03, 0.04), -1.77, -1.65))
    for y in (floor + 0.5, floor + 0.95): head(balk((-2.68, y, -1.61), (3.06, y + 0.02, -1.61), 0.075, 0.11, 0.015))


def east(w, lane=None):
    g = lane.oldgate(w) if lane else Gate(w, 7)
    r = g.w.rng("east ramp")
    front_, inside, rebate, D = 1.6, -1.72, 0.15, 0.10
    foot = g.foot(-4.4, 4.4, -1.8, 2.4)
    rear = g.foot(-4.4, 5.0, -3.9, -1.3)
    slope = 0.5
    roof = lambda d: 5.86 - slope * (d + 1.1)
    high = lambda d: 7.76 - slope * (d + 1.1)
    g.add(taper((-4.34, -3.07, inside, front_ + 0.04), (-4.3, -3.07, inside, front_), foot, 4.85), piece="pier/old")
    g.add(taper((-4.24, -3.07, inside + 0.1, front_ - 0.1), (-4.2, -3.1, inside + 0.14, front_ - 0.13), 4.8, 6.35), piece="pier/old")
    g.add(B(-1, 2.8, 3.2, foot, HIGH, rebate, 1.22), dict(side="wall_face", top="dressed"), "nib")
    g.add(across([(1.0, foot), (front_ + 0.62, foot), (front_ + 0.5, -4.6), (front_ + 0.06, -0.75), (1.0, -0.75)], -4.46, -3.0), piece="base")
    floor = -0.1
    stump = [(2.8, 3.62, 0.96, rebate, 1.18), (3.1, 4.3, 1.42, -0.75, 1.3), (3.82, 4.36, 1.92, -0.2, 1.74), (3.1, 3.62, 0.72, 1.0, 1.74), (3.1, 4.36, 0.42, inside, -0.7), (3.86, 4.36, 2.3, -0.1, 0.92)]
    for a, b, y, d0, d1 in stump: g.add(B(1, a, b, foot, y, d0, d1), dict(side="wall_face", top="rubble"), "pier/stump")
    g.add(across([(-1.28, -1.0), (1.42, -1.0), (1.32, roof(1.32) - 0.17), (-1.22, roof(-1.22) - 0.17)], 3.13, 4.2), dict(side="wall_face", top="wall_top"), "pier/new")
    g.add(rake(1, 3.1, 5.0, [(-1.0, rear), (-3.76, rear), (-3.72, 2.36), (-1.0, 3.72)]), piece="hut")
    g.add(across([(-1.02, -0.7), (-0.58, -0.7), (-0.58, 3.86), (-0.72, 4.0), (-1.02, 3.93)], 4.12, 5.05), dict(side="wall_face", top="dressed"), "hut/headwall")
    for y, out, d0, d1 in ((1.18, 0.24, 0.52, 0.98), (1.86, 0.27, 0.44, 0.90), (2.61, 0.22, 0.55, 1.02), (3.22, 0.26, 0.47, 0.93)): g.add(hull([(-4.28 - out * q, y + h, d) for h, q in ((0.0, 1.0), (0.24, 1.0), (0.27, 0.9)) for d in (d0, d1)] + [(-4.1, y + h, d) for h in (0.0, 0.27) for d in (d0, d1)]), "dressed", "toothing")
    ragged(g, 1, 3.1, 3.62, 1.32, 1.74, 0.72, "a", 0.6, 0.08, 0.2)
    ragged(g, 1, 3.82, 4.36, 0.94, 1.74, 1.92, "b", 0.75)
    ragged(g, 1, 4.2, 4.36, -0.1, 0.92, 2.3, "c", 0.8)
    ragged(g, 1, 3.86, 4.36, -1.0, -0.72, 0.42, "e", 0.7)
    quoins(g, -4.312, front_ + 0.012, 1, -1, -0.72, 4.875, "quoin", reach=(0.42, 0.25))
    quoins(g, -4.312, inside, 1, 1, 0.0, 4.875, "quoin", reach=(0.42, 0.25))
    quoins(g, -4.22, front_ - 0.115, 1, -1, 4.87, 6.3, "quoin", reach=(0.4, 0.25))
    opened(g, inside, front_, rebate, HIGH, lane)
    for side in (-1, 1): g.cut(B(side, 3.0, 3.55, HIGH + 0.135, HIGH + 0.52, -1.115, -0.785), "opening", "beamhole")
    g.cut(B(-1, 3.0, 3.3, HIGH - 0.005, HIGH + 0.49, 0.15, 0.65), "opening", "beamhole")
    g.cut(B(1, 3.05, 3.5, HIGH - 0.005, HIGH + 0.49, 0.15, 0.65), "opening", "beamhole")
    g.cut(B(1, 2.7, 3.16, 0.97, HIGH + 0.2, 0.14, 0.53), "opening", "postchase")
    arris(g, -1, 2.8, 1.22, 1, -1, 0.1, 1.05, 3.9)
    arris(g, -1, 3.07, front_, 1, -1, 0.1, 1.0, 4.7)
    hubs(g, -1, 2.8, 1.22, ((0.60, 0.07, 0.38, 0.9), (0.9, 0.04, 0.22, 0.5)), 0.16)
    hubs(g, 1, 2.8, 1.18, ((0.52, 0.06, 0.30, 0.76),), 0.14)
    for y, d, size in ((1.9, 1.22, (0.3, 0.3, 0.32)), (3.1, 1.22, (0.22, 0.26, 0.3))): notch(g, -2.8, y, d, size)
    g.cut(B(-1, 2.7, 3.02, 3.3, 3.72, 0.34, 0.74), "opening", "oldbeam")
    d = D - 0.275
    g.cut(B(-1, 3.0, 3.36, 1.93, 2.18, d - 0.125, d + 0.125) + B(-1, 3.0, 3.36, 2.08, 2.33, -0.88, d + 0.12), "opening", "barhole")
    g.cut(B(1, 3.0, 3.72, 1.93, 2.18, d - 0.125, d + 0.125), "opening", "barhole")
    g.cut(B(1, 4.12, 4.62, 1.2, 1.62, -1.3, -0.86), "opening", "hut/aumbry")
    g.cut(across(turnleft([(-3.38, floor), (-1.16, floor), (-1.16, 3.42), (-3.38, 2.3)]), 3.5, 4.62), "opening", "hut/room", "built")
    doorway(g, 4.06, -3.74, (0, -1), floor, 0.9, 2.02, 0.42, piece="hut/door", scope="own", reveal=0.14, form="flat", rise=0.0, turn=0.0, hinge=1)
    window(g, 3.1, -3.17, (-1, 0), 1.3, 0.26, 0.42, 0.42, "hut/window", splay=0.02)
    g.cut(block(3.58, 4.05, floor, 1.80, -1.3, 0.33), "opening", "squint/recess", "built")
    for m in arrow(3.33, 1.05, 1.42, (-0.4, 0.917), high=0.62, wide=0.09, broad=0.6, lip=0.32, deep=1.22): g.cut(m, "opening", "squint", "built")
    g.place("slit", "East ramp squint", 3.33, 1.05, 1.42, (-0.4, 0.917), (0.09, 0.62))
    g.room("porter's hut", 4.06, floor, -2.3, 1.1, 2.2, 2.4, 1)
    putlogs(g, front(front_), (-4.3, -3.1), (1.7, 3.05, 4.35), pace=0.7)
    putlogs(g, front(inside, -1), (-4.3, -3.1), (3.4,), pace=0.7, piece="putlog/rear")
    gully(g, -4.78, 0.3, "East ramp west spout", 1.06)
    gully(g, 5.25, 0.1, "East ramp east spout", 0.85)
    g.then()
    for a, b, c in ((0.0, 0.17, 0.0), (0.175, 0.29, 0.02), (0.295, 0.385, -0.01)): g.add(B(-1, 2.87 + c, 3.1, 3.3 + a, 3.3 + b, 0.33, 0.75), "rubble", "oldbeam")
    g.add(taper((-4.29, -3.0, inside + 0.05, front_ - 0.04), (-4.31, -2.98, inside + 0.03, front_ - 0.02), 6.32, 6.45), "dressed", "pier/cap")
    for a, b, h in ((-1.66, -0.93, 6.87), (-0.96, -0.12, 6.91), (-0.15, 0.62, 6.84)): g.add(hull([(s, y, d) for d in (a, b) for s, y in ((-4.23, 6.42), (-3.06, 6.42), (-4.2, 6.52), (-3.09, 6.52), (-3.72, h), (-3.57, h))]), "dressed", "pier/cap")
    g.add(hull([(s, y, d) for s, y, d in ((-4.18, 6.42, 0.6), (-3.2, 6.42, 0.6), (-4.18, 6.42, 0.86), (-3.6, 6.42, 0.98), (-4.1, 6.55, 0.6), (-3.62, 6.72, 0.6), (-4.0, 6.5, 0.78))]), "rubble", "pier/cap")
    for k, (a, b) in enumerate(((-1.36, -0.72), (-0.715, 0.14), (0.145, 0.77), (0.775, 1.5))):
        lift = (0.0, 0.012, -0.008, 0.006)[k]
        g.add(hull([(s, roof(t) - 0.17 + lift + h, t) for s, q in ((3.115, 0.09), (3.66, 0.12), (4.28, 0.075)) for t in (a, b) for h in (-0.03, q)]), "dressed", "pier/coping")
    for side in (-1, 1):
        for y in (0.33, 2.44, 3.44): g.add(B(side, 3.043, 3.55, y - 0.25, y + 0.22, -0.36, 0.17 if side < 0 else 0.14), "dressed", "pintleblock")
    for side, y in ((-1, 0.9), (-1, 3.0)): oldpintle(g, side, 3.07, y, -1.05)
    g.add(rake(-1, 3.62, 4.1, [(-1.4, rear), (-2.7, rear), (-2.55, 1.0), (-1.68, 2.3), (-1.4, 2.3)]), dict(side="wall_face", top="dressed"), "counterfort")
    buttress(g, 3.2, 4.14, 1.4, [(-2.4, 1.5, 0.75), (-0.15, 0.85, 1.05)], foot, "buttress")
    bumper(g, -2.96, 1.40, y=0.0, size=0.125, high=0.9, piece="guard", style="post")
    bumper(g, -3.14, -3.34, y=0.0, size=0.125, high=0.9, piece="bollard", style="post")
    if lane:
        lane.narrow(g, foot, HIGH)
        g.w.door("East arch", g.point(0, 0, 0), tuple(g.out), (3.2, 3.1), 0)
    else:
        hang(g, -1, "left", D, 4.17)
        hang(g, 1, "right", D, 4.17, wicket=(1.35, 0, 0.74, 1.45))
        g.place("door", "East ramp leaves", 0, 0, D, (0, 1), (5.6, HIGH))
        g.w.door("East ramp wicket", g.point(1.35, 0.32, D), tuple(g.out), (0.74, 1.45), -1)
        g.place("barhole", "East ramp bar when shut", 0, 2.05, d, (0, -1), (6.56, 0.2))
    g.w.cut(g.put(block(-4.55, -3.95, 0.01, 0.7, -3.3, -2.7)), "road", f"{g.name}/clear", "land")
    a, b = np.array([-4.12, 0.05, -2.96]), np.array([-4.16, 6.38, -1.94])
    if lane: lane.beams_(g)
    else:
        for k, m in enumerate(((a, (a + b) / 2), ((a + b) / 2, b))): own(g, f"bar/{k}", balk(*m, 0.2, 0.2, 0.02), WOOD)
    bench(g, 4.30, 4.66, -2.75, -1.25, floor, "hut/bench")
    for s in (3.72, 4.42): g.add(balk((s, 2.36 + 0.5 * (-3.6 + 3.72) - 0.11, -3.6), (s, 2.36 + 0.5 * (-1.05 + 3.72) - 0.11, -1.05), 0.12, 0.14, 0.015), WOOD, "hut/rafter")
    g.add(across(turnleft([(-3.9, 2.25), (-1.05, 3.675), (-1.05, 3.755), (-3.9, 2.33)]), 3.08, 5.06), dict(side=WOOD, top="roof", bottom=WOOD), "hut/roof")
    slates(g, [(3.08, 2.34, -3.96), (5.1, 2.34, -3.96)], [(3.08, 3.76, -1.12), (5.1, 3.76, -1.12)], "hut/roof", rows=9)
    if lane:
        g.w.cut(g.put(block(1.15, 2.6, 4.0, 5.1, 0.35, 0.66) + block(1.15, 2.6, 4.40, 5.1, 0.6, 1.032)), "opening", f"{g.name}/jetty", "rest")
    house(g, r, high, lane is not None)
    if not lane: g.place("gate", "East ramp", 0, 0, 1.0, (0, 1), (5.6, HIGH))
    g.way("passage", [(0, 0, 3.0, 3.2, 2.6), (0, 0, 1.0, 3.2, 2.6), (0, 0, -1.6, 3.2, 2.6), (0, 0, -3.6, 3.2, 2.6)] if lane else [(0, 0, 3.0, 4.9, 4.0), (0, 0, 1.0, 5.6, 4.0), (0, 0, -1.6, 5.6, 4.0), (0, 0, -3.6, 5.0, 4.0)])
    g.way("porter", [(4.06, -0.15, -4.6, 0.9, 1.9), (4.06, floor, -3.7, 0.9, 1.9), (4.06, floor, -2.3, 1.1, 2.2)])
    g.timber.let()
    g.done()
    return g


def house(g, r, roof, watch=False):
    head = g.timber = Timber(g)
    floor, back, front_ = 4.78, -1.10, 0.93
    head(balk((-3.26, HIGH + 0.23, 0.40), (3.46, HIGH + 0.24, 0.40), 0.46, 0.46, 0.05, 0.03))
    head(balk((2.99, 0.95, 0.335), (3.0, HIGH + 0.02, 0.335), 0.33, 0.31, 0.03))
    head(balk((-3.5, HIGH + 0.31, -0.95), (3.5, HIGH + 0.31, -0.95), 0.3, 0.34, 0.03))
    joists = (-2.72, -1.95, -1.25, -0.4, 0.35, 1.17, 1.92, 2.7)
    for k, s in enumerate(joists): head(balk((s, 4.627, -2.62 if k < 2 else -1.16 - r.uniform(0, 0.05)), (s + r.uniform(-0.02, 0.02), 4.627, 1.0), 0.15, 0.165, 0.015))
    posts, stands = (-2.915, -1.02, 0.96, 2.91), (-2.72, -1.25, 0.35, 1.92, 2.7)
    for s in posts: head(balk((s, HIGH + 0.485, -0.95), (s, roof(-0.95) - 0.30, -0.95), 0.17, 0.17, 0.015))
    for s in stands: head(block(s - 0.06, s + 0.06, 4.715, roof(front_) - 0.285, front_ - 0.115, front_ + 0.012))
    for a, e in ((posts[0], 1), (posts[1], 1), (posts[2], -1), (posts[3], -1)): head(hull([(a + e * x, y, d) for x, y in ((0.09, 6.84), (0.09, 7.0), (0.62, roof(-0.95) - 0.31), (0.47, roof(-0.95) - 0.31)) for d in (-1.0, -0.9)]))
    head(balk((-3.0, roof(-0.95) - 0.21, -0.95), (0.98, roof(-0.95) - 0.21, -0.95), 0.18, 0.17, 0.02))
    head(balk((0.985, roof(-0.95) - 0.21, -0.95), (3.02, roof(-0.95) - 0.21, -0.95), 0.18, 0.165, 0.02))
    head(balk((-3.0, roof(0.88) - 0.215, 0.88), (3.02, roof(0.88) - 0.215, 0.88), 0.12, 0.13, 0.015))
    rail = block(-3.0, 3.02, 5.62, 5.74, front_ - 0.105, front_ + 0.005)
    if watch:
        rail = rail - block(-0.30, 0.10, 5, 6, 0, 2)
        for a, b, y0, y1 in ((-1.18, 0.28, 5.34, 5.455), (-0.38, -0.30, 5.46, 6.16), (0.10, 0.18, 5.46, 6.16), (-1.18, 0.28, 6.165, 6.27)): head(block(a, b, y0, y1, front_ - 0.105, front_ + 0.005))
    head(rail - Manifold.batch_boolean([block(s - 0.063, s + 0.063, 5, 6, 0, 2) for s in stands], m3.OpType.Add))
    for k in range(8):
        s = -2.96 + 6.06 * k / 7 + (r.uniform(-0.05, 0.05) if 0 < k < 7 else 0)
        end = 1.40 + 0.04 * (k % 3)
        head(balk((s, roof(-1.6) - 0.085, -1.6), (s, roof(end) - 0.085, end), 0.115, 0.15, 0.015))
    d, k = back + 0.01, 0
    shut = [block(s - 0.09, s + 0.09, 4, 6, -1.04, -0.86) for s in posts]
    while d < 0.6:
        e = min(0.62, d + r.uniform(0.2, 0.31))
        if 0.62 - e < 0.12: e = 0.62
        cut, lift = joists[1 + (3 * k + 1) % 6] + r.uniform(-0.03, 0.03), r.uniform(-0.006, 0.006)
        for a, b in ((-3.0, cut - 0.004), (cut + 0.004, 3.03)): head(block(a, b, 4.714, floor + lift, d + 0.004, e - 0.004) - Manifold.batch_boolean(shut, m3.OpType.Add))
        d, k = e, k + 1
    if watch: head(block(1.10, 3.03, 4.714, floor, 0.628, 0.922) - Manifold.batch_boolean([block(s - 0.065, s + 0.065, 4, 6, 0.8, 2) for s in stands], m3.OpType.Add))
    for k, (a, b) in enumerate(list(zip(joists, joists[1:]))[:5 if watch else 7]): g.place("hole", f"East ramp drop {k}", (a + b) / 2, floor, 0.77, (0, 1), (b - a - 0.15, 0.29))
    slots = (1.13,) if watch else (-0.46, 1.13)
    s, k = -3.0, 0
    while s < 3.02:
        e = min(3.03, s + r.uniform(0.19, 0.3))
        if 3.03 - e < 0.13: e = 3.03
        m = block(s + 0.004, e - 0.004, 4.52 - r.uniform(0, 0.08), roof(1.0) - 0.175 - r.uniform(0.0, 0.03), front_ + 0.016 + 0.004 * (k % 3), front_ + 0.078 + 0.004 * (k % 3))
        for c in slots: m = m - block(c - 0.045, c + 0.045, 5.84, 6.38, 0, 2)
        if watch: m = m - block(-0.29, 0.09, 5.46, 6.16, 0, 2)
        for part in m.decompose(): head(part)
        s, k = e, k + 1
    for k, c in enumerate(slots): g.place("slit", f"East ramp watch {k}", c, 5.84, 1.0, (0, 1), (0.09, 0.54))
    if watch: g.place("slit", "East watch hatch", -0.10, 5.46, 1.0, (0, 1), (0.38, 0.70))
    door, light = (-2.83, -1.90), (0.42, 1.16)
    s, k = -3.0, 0
    while s < 3.02:
        e = min(3.03, s + r.uniform(0.2, 0.31))
        if 3.03 - e < 0.13: e = 3.03
        m = block(s + 0.004, e - 0.004, 4.56 - r.uniform(0, 0.05), roof(back) - 0.175 - r.uniform(0.0, 0.03), back - 0.066 + 0.004 * (k % 3), back - 0.004)
        m = m - block(*door, floor + 0.004, 6.72, -2, 0) - block(*light, 5.74, 6.42, -2, 0)
        for j in range(2): m = m - block(joists[j] - 0.08, joists[j] + 0.08, 4.5, 4.713, -2, 0)
        for part in m.decompose(): head(part)
        s, k = e, k + 1
    for a, b in ((door[0] - 0.05, door[1] + 0.05), (light[0] - 0.07, light[1] + 0.07)): head(block(a, b, 6.725 if a < -2 else 6.425, 6.83 if a < -2 else 6.52, back - 0.13, back - 0.068))
    head(block(light[0] - 0.07, light[1] + 0.07, 5.64, 5.735, back - 0.14, back - 0.068))
    g.w.door("East ramp watch-house door", g.point(sum(door) / 2, floor, back), tuple(-g.out), (door[1] - door[0], 1.94), 0)
    g.place("window", "East ramp watch-house window", sum(light) / 2, 5.74, back, (0, -1), (light[1] - light[0], 0.68))
    for e, s0 in ((-1, -3.056), (1, 3.04)):
        d = back - 0.06
        while d < front_:
            q = min(front_ + 0.01, d + r.uniform(0.2, 0.3))
            if front_ - q < 0.1: q = front_ + 0.01
            low = 4.56 - r.uniform(0, 0.03)
            head(across([(d + 0.004, low), (q - 0.004, low), (q - 0.004, roof(q) - 0.175), (d + 0.004, roof(d) - 0.175)], s0, s0 + 0.036))
            d = q
    for s, u in ((-4.0, 0.0), (-3.2, 0.0)):
        head(balk((s, 4.627, -2.62), (s, 4.627, -1.44), 0.15, 0.165, 0.015))
        head(hull([(s + a, y, d) for a in (-0.055, 0.055) for y, d in ((3.55, -1.60), (3.75, -1.60), (4.545, -2.50), (4.545, -2.33))]))
    for k, (a, b) in enumerate(((-2.62, -2.36), (-2.352, -2.05), (-2.042, -1.76))): head(block(-4.17 + 0.02 * (k % 2), -1.78 - 0.03 * (k % 2), 4.714, floor + 0.004 * (k - 1), a, b))
    for k, (a, b) in enumerate(((-1.752, -1.47), (-1.462, -1.172))): head(block(-3.0, -1.80 + 0.03 * k, 4.714, floor, a, b))
    rails = (((-4.12, -2.575), (-4.12, -1.80)), ((-3.08, -2.575), (-1.84, -2.575)), ((-1.84, -2.575), (-1.84, -1.25)))
    for (a, b), (c, e) in rails:
        for s, d in ((a, b), (c, e)):
            if (s, d) != (-1.84, -2.575) or a < -3: head(block(s - 0.04, s + 0.04, 4.55, floor + 1.02, d - 0.04, d + 0.04))
        for y in (floor + 0.5, floor + 0.93): head(balk((a, y, b), (c, y + 0.01, e), 0.06, 0.09, 0.012))
    low = max(g.ground(-3.6, -5.55), 0.0) + 0.02
    ladderstair(g, 3.6, -1, -2.62, low, floor, 3.0, wide=0.92)
    g.room("watch-house", 0.0, floor, -0.2, 5.9, 1.7, 1.9, 4)
    g.way("watch-house ladder", [(-3.6, low, -6.1, 0.7, 2.0), (-3.6, low, -5.6, 0.7, 2.0), (-3.6, floor, -2.45, 0.66, 2.0), (-2.45, floor, -2.1, 0.7, 2.0), (-2.45, floor, -1.1, 0.7, 1.9), (-2.2, floor, -0.25, 0.7, 1.9), (2.5, floor, -0.25, 0.7, 1.9)])
    add = g.add
    g.add = lambda m, kind=None, piece="head": head(m, "roof")
    bays = (-3.13, -1.12, 0.66, 2.0, 3.2)
    for a, b in zip(bays, bays[1:]): slates(g, [(a + 0.004, roof(1.5) + 0.045, 1.5), (b - 0.004, roof(1.5) + 0.045, 1.5)], [(a + 0.004, roof(-1.68) + 0.045, -1.68), (b - 0.004, roof(-1.68) + 0.045, -1.68)], f"slate {a:.1f}", rows=10)
    del g.add
    for a, b in ((-3.13, 0.7), (0.71, 3.2)): head(hull([(s, y, d) for s in (a, b) for y, d in ((roof(-1.68) + 0.0, -1.78), (roof(-1.68) + 0.19, -1.78), (roof(-1.68) + 0.19, -1.66), (roof(-1.4) + 0.13, -1.4), (roof(-1.4) + 0.06, -1.4))]))


def build(w):
    from gatehouse import eastlane
    west(w)
    if eastlane.ready():
        east(w, eastlane)
        eastlane.lower(w)
    else: east(w)

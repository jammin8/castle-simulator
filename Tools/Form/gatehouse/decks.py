from gateparts import *
from gatehouse.openings import stand, across_ as across_row


def skew(turn, d0, s0, y0, drop):
    m = np.array([[1, 0, turn, s0 - turn * d0], [0, 1, -drop, y0 + drop * d0], [0, 0, 1, 0]], float)
    return lambda q: q.transform(m)


def staple(s, h, d):
    return block(s - 0.085, s + 0.085, h - 0.03, h + 0.13, d - 0.018, d + 0.018) - block(s - 0.05, s + 0.05, h, h + 0.095, d - 0.1, d + 0.1)


def decking(r, half, d0, d1, wide, thick, gap=0.012, ragged=0.05):
    at, out = d0, []
    while at < d1 - 0.02:
        e = min(d1, at + wide * r.uniform(0.86, 1.16))
        if d1 - e < wide * 0.5: e = d1
        out.append(block(-half + r.uniform(0, ragged), half - r.uniform(0, ragged), -thick, r.uniform(-0.007, 0.005), at + (gap / 2 if at > d0 else 0), e - (gap / 2 if e < d1 else 0)))
        at = e
    return out


def boulder(r, at, size, turn=None, square=False):
    turn = r.uniform(0, 3) if turn is None else turn
    c, n = math.cos(turn), math.sin(turn)
    p = []
    rings = ((-0.5, 0.97), (0.36, 1.0), (0.5, 0.93)) if square else ((-0.5, r.uniform(0.82, 1.0)), (r.uniform(0.0, 0.2), 1.0), (0.5, r.uniform(0.62, 0.86)))
    f, low = (0.9, 0.97) if square else (0.6, 0.86)
    for h, e in rings:
        for a, b in ((-1, -f), (-f, -1), (f, -1), (1, -f), (1, f), (f, 1), (-f, 1), (-1, f)):
            u, v = a * e * size[0] / 2 * r.uniform(low, 1.03), b * e * size[2] / 2 * r.uniform(low, 1.03)
            p.append((at[0] + u * c - v * n, at[1] + h * size[1] * r.uniform(0.88, 1.06), at[2] + u * n + v * c))
    return hull(p)


def post(r, a, b, d, foot, top, thick=0.07, lean=0.0, tilt=0.0):
    p = []
    span = top - foot
    for y, e in ((foot, 0.0), (top - 0.07, 0.0), (top, 0.022)):
        k = (y - foot) / span
        for s in (a + e, b - e):
            for q in (d - thick + e, d + thick - e):
                worn = r.uniform(0.0, 0.035) if y == top else 0
                p.append((s + lean * k, y - worn, q + tilt * k))
    return hull(p)


def pole(r, s, h, d0, d1, thick=0.035, high=0.05, sag=0.018, splice=None):
    def run(u, v, off, n):
        out = []
        for k in range(n + 1):
            d = u + (v - u) * k / n
            t = (d - d0) / (d1 - d0)
            w, z = thick * r.uniform(0.9, 1.05), high * r.uniform(0.86, 1.04)
            y = h - sag * math.sin(math.pi * min(1, t * 1.7)) + r.uniform(-0.006, 0.006)
            out.append([(s + off + i * a, y + j * b, d) for i, j, a, b in ((-1, -1, w, z), (1, -1, w, z), (1, 1, w * 0.7, z), (-1, 1, w * 0.7, z))])
        m = None
        for a, b in zip(out, out[1:]): m = hull(a + b) if m is None else m + hull(a + b)
        return m
    n = max(3, int((d1 - d0) / 0.9))
    if splice is None: return run(d0, d1, 0.0, n)
    m = run(d0, splice + 0.34, 0.0, n) + run(splice - 0.34, d1, 0.052 * np.sign(s), n)
    for q in (splice - 0.2, splice + 0.2): m = m + block(s - 0.052 + 0.026 * np.sign(s), s + 0.052 + 0.026 * np.sign(s), h - 0.068, h + 0.06, q - 0.025, q + 0.025)
    return m


def bank(g, piece, middle, line, half, d0, d1):
    r = g.w.rng(f"{g.name} {piece}")
    n = int((d1 - d0) / 0.62)
    ds = np.linspace(d0, d1, n + 1)
    for side in (-1, 1):
        rows = []
        for k, d in enumerate(ds):
            t = k / n
            y = line(d) + 0.06 - 0.03 * t
            out = [0.0, 0.32 + r.uniform(-0.08, 0.12)]
            s0 = middle(d) + side * half
            h = max(0.15, y - g.ground(s0 + side * 1.4, d))
            foot = 0.45 + h * r.uniform(0.7, 1.05)
            rows.append([(s0 - side * r.uniform(0.04, 0.3), line(d) - 0.028, d), (s0 + side * out[1], y + r.uniform(-0.09, 0.05), d), (s0 + side * (0.4 + foot * 0.55), y - h * r.uniform(0.42, 0.58), d + r.uniform(-0.1, 0.1)), (s0 + side * (0.4 + foot), g.ground(s0 + side * (0.4 + foot), d) - 0.25, d + r.uniform(-0.1, 0.1))])
        for a, b in zip(rows, rows[1:]):
            for i in range(3):
                quad = [a[i], a[i + 1], b[i], b[i + 1]]
                g.add(hull(quad + [(s, min(q[1] for q in quad) - 1.6, d) for s, _, d in quad]), "soil", piece)
        for k in range(9):
            d = r.uniform(d0 + 0.1, d1 - 0.5); i = r.uniform(0.1, 1.0)
            s = middle(d) + side * (half + 0.35 + 1.5 * i); q = r.uniform(0.16, 0.42); turn = r.uniform(0, 3)
            y = max(g.ground(s, d), line(d) - 0.2 - 1.2 * i)
            pts = [(s + q * (a * math.cos(turn) - b * math.sin(turn)), y + h * q, d + q * (a * math.sin(turn) + b * math.cos(turn))) for h, e in ((-0.9, 1.0), (0.18, 1.0), (0.42, 0.72)) for a, b in ((-1.1 * e, -0.7 * e), (0.95 * e, -0.75 * e), (1.05 * e, 0.6 * e), (-0.9 * e, 0.8 * e))]
            g.add(hull(pts), "cliff", f"{piece}/stone")


def crown(w):
    g = Gate(w, 1)
    r = w.rng("crown deck")
    d0, d1, lift, end = 9.8, 13.85, 13.85, 16.95
    lay = skew(0.40, 10.05, 0.33, -1.182, 0.1345)
    flat = lambda d: -1.182 - 0.1345 * (d - 10.05)
    across_ = lambda d: 0.33 + 0.40 * (d - 10.05)
    low = g.foot(-4, 6, 9.4, 17.5, 3.0)
    g.w.cut(g.put(lay(block(-3.75, 3.75, -0.55, 2.6, 9.76, 16.96))), "road", f"{g.name}/deck/clear", "rest")
    body = dict(side="wall_face", top="dressed")
    g.add(lay(block(-4.15, 4.15, low + 1.18, -0.455, 9.5, 10.32)), body, "deck/seat/castle")
    g.add(lay(block(-4.1, 4.1, low + 2.0, -0.455, 16.45, 17.7)), body, "deck/seat/outer")
    g.add(lay(block(-4.1, 4.1, -0.6, -0.03, 16.97, 17.7)), body, "deck/seat/outer")
    knots, over = landing(g, across_, 16.97, flat(16.97), 18.0, 20.0)
    line = fall(*knots, (over + 1.4, knots[-1][1] - 0.28))
    g.add(cartway(g, "deck landing", -3.7, 3.7, 16.97, over + 1.35, line, low + 1.0, gauge=1.42, deep=0.05, second=0.55, bend=across_), dict(side="wall_face", top="paving"), "deck/landing")
    for a, b in zip(np.linspace(16.97, over, 5), np.linspace(16.97, over, 5)[1:]): g.w.cut(g.put(hull([(across_(d) + s, line(d) + y, d) for s in (-3.65, 3.65) for d in (a - 0.002, b + 0.002) for y in (-0.3, 2.5)])), "road", f"{g.name}/deck/clear", "rest")
    bank(g, "deck/bank", lambda d: across_(d), line, 3.55, 16.6, over + 1.4)
    pin = lambda d: (across_(d), flat(d), d)
    hinge = pin(9.78)
    piece = lambda name, m, kind=WOOD: own(g, f"bay/{name}", lay(m), kind, hinge)
    beams_ = np.linspace(-3.15, 3.15, 9)
    for k, s in enumerate(beams_):
        t = 0.13 * r.uniform(0.92, 1.1)
        piece(f"beam/{k}", block(s - t, s + t, -0.435, -0.068, d0, d1 - 0.02))
        q = 0.13 * r.uniform(0.92, 1.1)
        g.add(lay(block(s - q, s + q, -0.44, -0.068, lift + 0.03, end - 0.03)), WOOD, "deck/beam")
    held, spots = (10.75, 12.9), (-1.97, 0.4, 1.97)
    for k, m in enumerate(decking(r, 3.5, d0, d1 - 0.02, 0.28, 0.055)): piece(f"plank/{k}", cogged(m, beams_[[1, 4, 7]], -0.066, held, spots))
    for s in beams_: g.add(lay(block(s - r.uniform(0.06, 0.09), s + r.uniform(0.06, 0.09), -0.56, -r.uniform(0.40, 0.42), lift + r.uniform(0.06, 0.09), lift + r.uniform(0.18, 0.22))), WOOD, "deck/chock")
    for k, m in enumerate(decking(r, 3.42, lift + 0.02, end, 0.28, 0.055)):
        lo, hi = np.array(m.bounding_box()[:3]), np.array(m.bounding_box()[3:])
        ends = [lo[0], *beams_[[2, 5] if k % 2 else [3, 6]], hi[0]]
        for a, b in zip(ends, ends[1:]):
            a, b = a + (0.006 if a > lo[0] else 0), b - (0.006 if b < hi[0] else 0)
            c, mid_ = beams_[np.argmin(abs(beams_ - (a + b) / 2))], (lo[2] + hi[2]) / 2
            g.add(lay(block(a, b, lo[1], hi[1] + r.uniform(-0.004, 0.004), lo[2], hi[2]) + block(c - (0.04, 0.08, 0.055, 0.1)[k % 4], c + (0.06, 0.1, 0.045, 0.08)[k % 4], -0.09, -0.04, mid_ - r.uniform(0.03, 0.07), mid_ + r.uniform(0.03, 0.07))), WOOD, "deck/plank")
    for k, d in enumerate(held): piece(f"tie/{k}", pinned(block(-3.62, 3.62, -0.545, -0.438, d - 0.09, d + 0.09), d, spots))
    for word, side in (("left", west_side(g)), ("right", -west_side(g))):
        a, b = sorted((side * 3.27, side * 3.45))
        rail = lambda u, v: block(a, b, 0.075, 0.26, u, v)
        kerb = rail(d0 + 0.05, d1 - 0.05)
        for d in (d0 + 0.3, (d0 + d1) / 2, d1 - 0.3): kerb = kerb + block(a, b, -0.004, 0.08, d - 0.16, d + 0.16)
        piece(f"kerb/{word}", kerb)
        for k, d in enumerate((d0 + 0.75, d1 - 0.75)): piece(f"ring/{word}/{k}", staple(side * 3.36, 0.262, d), "lead")
        kerb = rail(lift + 0.05, end - 0.02)
        for d in (lift + 0.3, lift + 1.55, end - 0.3): kerb = kerb + block(a, b, -0.03, 0.08, d - 0.16, d + 0.16)
        g.add(lay(kerb), WOOD, "deck/kerb")
        c, e = sorted((side * 3.44, side * 3.58))
        for k, d in enumerate((lift + 0.28, lift + 1.55, end - 0.28)): g.add(lay(block(c, e, -0.36, 1.02, d - 0.075, d + 0.075)), WOOD, f"deck/rail/{word}")
        for h in (0.55, 0.94): g.add(lay(block(c + 0.03, e - 0.03, h - 0.06, h + 0.06, lift + 0.12, end - 0.1)), WOOD, f"deck/rail/{word}")
        holes = [(side * 3.51, h, d) for h in (0.55, 0.93) for d in held]
        for k, d in enumerate(held): piece(f"rail/{word}/post/{k}", housed(block(c, e, -0.437, 1.06, d - 0.07, d + 0.07), holes[k::2]))
        for k, h in enumerate((0.55, 0.93)): piece(f"rail/{word}/bar/{k}", tenoned(block(side * 3.51 - 0.035, side * 3.51 + 0.035, h - 0.05, h + 0.05, d0 + 0.05, d1 - 0.08), holes[2 * k:2 * k + 2]))
    mid = 13.85
    base = [g.ground(across_(mid) + s, mid + e) for s in np.linspace(-4.2, 4.2, 9) for e in (-0.5, 0, 0.5)]
    top = max(base) + 0.3
    c = across_(mid)
    g.add(taper((c - 4.4, c + 4.4, mid - 0.75, mid + 0.75), (c - 4.2, c + 4.2, mid - 0.5, mid + 0.5), min(base) - 3.0, top), dict(side="rubble", top="dressed"), "deck/trestle/base")
    g.add(block(c - 4.0, c + 4.0, top - 0.03, top + 0.27, mid - 0.17, mid + 0.17), WOOD, "deck/trestle/sill")
    y1 = flat(mid) - 0.44
    g.add(block(c - 3.95, c + 3.95, y1 - 0.4, y1, mid - 0.24, mid + 0.24), WOOD, "deck/trestle/cap")
    feet = []
    for k, s in enumerate((-3.0, -1.5, 0.0, 1.5, 3.0)):
        rake = 0.42 * np.sign(s) if abs(s) > 2 else 0
        feet.append((s + rake, s))
        g.add(hull([(c + u + a, y, mid + b) for u, y in ((s + rake, top + 0.2), (s, y1 - 0.3)) for a in (-0.16, 0.16) for b in (-0.15, 0.15)]), WOOD, f"deck/trestle/post/{k}")
    for sign, d in ((1, mid + 0.18), (-1, mid - 0.18)):
        for u, v in ((-3.2, -0.1), (0.1, 3.2)):
            p, q = (u, v) if sign > 0 else (v, u)
            g.add(hull([(c + s, y + e, d + b) for s, y in ((p, top + 0.32), (q, y1 - 0.3)) for e in (-0.1, 0.1) for b in (-0.05, 0.05)]), WOOD, "deck/trestle/brace")
    for s in (-3.0, 0.0, 3.0):
        g.add(hull([(c + s + a, y + e, d) for y, d in ((y1 - 1.45, mid + 0.1), (flat(mid + 1.35) - 0.42, mid + 1.35)) for a in (-0.09, 0.09) for e in (-0.11, 0.11)]), WOOD, "deck/trestle/strut")
    g.done()
    g.place("bridge", "Crown bay", across_(11.8), flat(11.8), 11.8, (0, 1), (7.0, d1 - d0))
    g.place("hinge", "Crown bay hinge", *hinge, (0, 1), (7.0, 0.1))
    from gatehouse import crown as house
    for role, d, y, face in (("castle", 9.0, house.ROAD, (0, 1)), ("far", 14.75, flat, (0, -1))): stand(g, 23, role, across_row(4, d, 0.95, across_(d)), y, face)
    g.way("deck", [(across_(d), line(d) if d > 17 else flat(d), d, 5, 4) for d in (19.6, 17.8, 15.4, 14.2)])


def landing(g, bend, d, y, least, most, slope=0.125, step=0.35):
    knots = [(d, y)]
    ground = lambda q: max(g.ground(bend(q) + s, q) for s in (-0.7, 0.0, 0.7))
    while d < most:
        e = min(most, d + step)
        y -= slope * math.hypot(e - d, bend(e) - bend(d))
        d = e
        knots.append((d, y))
        if d >= least and y <= ground(d) + 0.03: return knots, d
    end = min(y, ground(d) + 0.02)
    return [(q, v - (y - end) * max(0.0, 1 - (d - q) / 1.4)) for q, v in knots], d


def abutment(g, r, bend, line, d0):
    for side in (-1, 1):
        d = d0 - 0.42
        for k in range(7):
            long = r.uniform(0.5, 0.86)
            m = d + long / 2
            wide, high = r.uniform(0.5, 0.78), r.uniform(0.6, 0.85)
            s = bend(m) + side * (1.62 + wide / 2)
            up = (0.26, 0.17, 0.12, 0.13, 0.04, 0.06, 0.0)[k] + r.uniform(-0.03, 0.03)
            g.add(boulder(r, (s, line(max(m, d0)) + up - high / 2, m), (wide, high, long * 1.04), r.uniform(-0.07, 0.07), True), "dressed", "deck/abutment")
            if k < 5:
                low = line(max(m, d0)) + up - high
                g.add(boulder(r, (s + side * r.uniform(0.12, 0.3), low - 0.2, m + r.uniform(-0.15, 0.15)), (wide * 1.35, 0.72, long * 1.2), r.uniform(-0.12, 0.12), True), "dressed", "deck/abutment")
            d += long
    cuts = [-1.62, -0.93, -0.35, 0.48, 1.02, 1.62]
    for a, b in zip(cuts, cuts[1:]):
        c, deep = (a + b) / 2, r.uniform(0.4, 0.62)
        q = [(bend(d0) + c + u * (b - a - 0.024) / 2, line(d0 + v) + h, d0 + v) for u in (-1, 1) for v, h in ((0.0, -0.022 - r.uniform(0, 0.02)), (0.05, 0.004), (deep, 0.004 + r.uniform(-0.01, 0.008)), (0.0, -0.36), (deep, -0.36))]
        g.add(hull(q), "dressed", "deck/abutment/sill")
    for k in range(9):
        side = -1 if k % 2 else 1
        d = d0 + r.uniform(-0.7, 2.4); s = bend(max(d, d0)) + side * r.uniform(2.5, 3.9); q = r.uniform(0.2, 0.55)
        g.add(boulder(r, (s, g.ground(s, d) - q * 0.22, d), (q * 1.3, q, q)), "cliff", "deck/abutment/loose")


def east(w):
    g = Gate(w, 2)
    r = w.rng("east deck")
    d0, d1 = 6.65, 12.95
    y0, y1 = -0.675, -1.504
    drop = (y0 - y1) / (d1 - d0)
    lay = skew(0.33, d0, 0.28, y0, drop)
    flat, across_ = lambda d: y0 - drop * (d - d0), lambda d: 0.28 + 0.33 * (d - d0)
    bend = lambda d: across_(d) if d <= 13.7 else float(np.interp(d, (13.7, 14.4, 15.4, 16.4, 17.4, 19.3), (across_(13.7), 2.62, 2.45, 2.27, 2.07, 1.5)))
    low = g.foot(-3, 5.5, 6, 16, 3.0)
    g.w.cut(g.put(lay(block(-1.72, 1.72, -0.5, 2.6, d0 - 0.04, d1 + 0.02))), "road", f"{g.name}/deck/clear", "rest")
    body = dict(side="wall_face", top="dressed")
    g.add(lay(block(-2.1, 2.0, low + 1.0, -0.375, 6.2, 7.12)), body, "deck/seat/castle")
    g.add(lay(block(-1.95, 1.95, low + 1.6, -0.375, 12.45, 13.7)), body, "deck/seat/outer")
    g.add(lay(block(-1.95, 1.95, -0.6, -0.03, d1 + 0.02, 13.7)), body, "deck/seat/outer")
    knots, over = landing(g, bend, d1 + 0.02, flat(d1 + 0.02), 15.3, 17.4)
    line = fall(*knots, (over + 1.3, knots[-1][1] - 0.26))
    g.add(cartway(g, "deck landing", -1.6, 1.6, d1 + 0.02, over + 1.25, line, low + 1.0, gauge=1.36, deep=0.07, bend=bend), dict(side="wall_face", top="paving"), "deck/landing")
    for a, b in zip(np.linspace(d1 + 0.02, over, 8), np.linspace(d1 + 0.02, over, 8)[1:]): g.w.cut(g.put(hull([(bend(d) + s, line(d) + y, d) for s in (-1.55, 1.55) for d in (a - 0.002, b + 0.002) for y in (-0.3, 2.5)])), "road", f"{g.name}/deck/clear", "rest")
    bank(g, "deck/bank", bend, line, 1.5, 13.0, over + 1.3)
    abutment(g, r, bend, line, d1 + 0.02)
    hinge = (across_(d0 - 0.02), flat(d0 - 0.02), d0 - 0.02)
    piece = lambda name, m, kind=WOOD: own(g, f"deck/{name}", lay(m), kind, hinge)
    for k, s in enumerate((-1.3, -0.45, 0.43, 1.32)):
        t = 0.11 * r.uniform(0.92, 1.1)
        piece(f"beam/{k}", block(s - t, s + t, -0.365, -0.068, d0, d1))
    ties, spots = (7.45, 10.05, 11.95), (-0.88, 0.88)
    for k, m in enumerate(decking(r, 1.54, d0, d1, 0.25, 0.055, ragged=0.07)): piece(f"plank/{k}", cogged(m, (-1.3, 1.32), -0.066, ties, spots))
    for k, d in enumerate(ties): piece(f"tie/{k}", pinned(block(-1.72, 1.72, -0.46, -0.368, d - 0.08, d + 0.08), d, spots))
    for word, side in (("left", west_side(g)), ("right", -west_side(g))):
        c = side * 1.43
        piece(f"kerb/{word}", block(c - 0.07, c + 0.07, 0.005, 0.15, d0 + 0.1, d1 - 0.1))
        for k, d in enumerate((d0 + 0.6, d1 - 0.6)): piece(f"ring/{word}/{k}", staple(c, 0.152, d), "lead")
        a, b = sorted((side * 1.55, side * 1.69))
        high = [h + r.uniform(-0.015, 0.015) for h in (0.55, 0.92)]
        tilt = [-0.13 if (word, k) == ("left", 1) else r.uniform(-0.02, 0.02) for k in range(3)]
        cut = {(j, k): (side * (1.62 + (0.052 if (word, j) == ("right", 1) and d > 8.75 else 0)), h, d + tilt[k] * (h + 0.367) / 1.4) for j, h in enumerate(high) for k, d in enumerate(ties)}
        for k, d in enumerate(ties): piece(f"rail/{word}/post/{k}", housed(post(r, a, b, d, -0.367, 1.03 + r.uniform(-0.03, 0.04), lean=side * 0.03 if (word, k) == ("left", 1) else r.uniform(-0.008, 0.008), tilt=tilt[k]), [cut[0, k], cut[1, k]]))
        for k, h in enumerate(high): piece(f"rail/{word}/bar/{k}", tenoned(pole(r, side * 1.62, h, d0 + 0.3 + r.uniform(-0.1, 0.12), d1 - 0.12 - r.uniform(0, 0.14), splice=8.75 if (word, k) == ("right", 1) else None), [cut[k, j] for j in range(3)]))
    g.done()
    g.place("bridge", "East deck", across_(9.8), flat(9.8), 9.8, (0, 1), (3.1, d1 - d0))
    g.place("hinge", "East deck hinge", *hinge, (0, 1), (3.1, 0.1))
    from gatehouse import east as house
    for role, d, y, face in (("castle", 5.95, house.ROAD, (0, 1)), ("far", 14.3, line, (0, -1))): stand(g, 24, role, across_row(3, d, 0.86, bend(d)), y, face)


def build(w):
    crown(w)
    east(w)

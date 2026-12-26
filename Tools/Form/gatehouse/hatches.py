from gateparts import *
from gatehouse.stream import Site, w_own

SLOT = dict(at=(-33.5, -41.5), sill=17.068, out=(-0.083, 0.9965))
HATCH = dict(at=(-10.214, -100.023), sill=21.6, out=(-0.26, -0.9656))


def site(w, name, q):
    g = Site(w, name, q["at"], q["sill"], (1.0, 0.0))
    g.out = np.array(q["out"]) / math.hypot(*q["out"]); g.right = np.array([g.out[1], -g.out[0]])
    g.m = np.array([[g.right[0], 0, g.out[0], g.at[0]], [0, 1, 0, g.sill], [g.right[1], 0, g.out[1], g.at[1]]])
    return g


def piece(g, number, name, m, kind, at=None):
    first = len(g.w.copies)
    own(g, name, m, kind, at)
    for q in g.w.copies[first:]: q["name"] = f"opening/{number}/{name}"


def stone(r, a, b, d0, d1):
    (s0, y0), (s1, y1) = a, b
    pts = []
    for s, u in ((s0, 1), (s1, -1)):
        for y, v in ((y0, 1), (y1, -1)):
            for d, w in ((d0, 1), (d1, -1)):
                e = r.uniform(0.008, 0.028, 3)
                pts += [(s + u * e[0], y, d + w * e[2]), (s, y + v * e[1], d + w * e[2]), (s + u * e[0], y + v * e[1], d)]
    return hull(pts)


def grain(r, lo, hi, a, b, wander=0.01, n=9):
    return [(s, a + (b - a) * k / n + (r.uniform(-wander, wander) if 0 < k < n else 0)) for k, s in enumerate(np.linspace(lo, hi, n + 1))]


def board(r, y, h, split, d):
    foot, head = grain(r, -0.646, 0.646, y, y + r.uniform(0, 0.006), 0.003), grain(r, -0.646, 0.646, y + h - r.uniform(0.004, 0.02), y + h - r.uniform(0.004, 0.02), 0.005)
    face = lambda low, high: tunnel(low + high[::-1], d - 0.034, d + 0.034 + r.uniform(-0.007, 0.012))
    if split is None:
        m = face(foot, head)
        a, b = y + 0.55 * h, y + 0.47 * h
        slit = grain(r, 0.12, 0.7, a, b, 0.008, 5)
        return [m - tunnel([slit[0]] + [(s, v - 0.002 - 0.005 * k / 5) for k, (s, v) in enumerate(slit)][1:] + [(s, v + 0.002 + 0.005 * k / 5) for k, (s, v) in enumerate(slit)][:0:-1], d - 1, d + 1)]
    (a, b), (g0, g1) = split
    line = grain(r, -0.646, 0.646, y + a * h, y + b * h, 0.012)
    gap = np.linspace(g0, g1, len(line))
    return [face(foot, [(s, v - q / 2) for (s, v), q in zip(line, gap)]), face([(s, v + q / 2) for (s, v), q in zip(line, gap)], head)]


def shutter(w):
    g = site(w, "millslot", SLOT)
    r = g.w.rng("mill slot shutter")
    d, tall = -0.52, 1.36
    for side, heights in ((-1, (0.33, 0.52, 0.24, 0.41, 0.4)), (1, (0.5, 0.27, 0.44, 0.2, 0.49))):
        lo, hi, y = 0.54, 0.95, 0.12
        for k, h in enumerate(heights):
            far = hi + (0.05 if (k + (side > 0)) % 2 else -0.02) + r.uniform(-0.03, 0.03)
            q = r.uniform(-0.018, 0.018, 2)
            a, b = sorted((side * lo, side * far))
            g.add(stone(r, (a, y + 0.004), (b, y + h - 0.005), d - 0.31 + q[0], d + 0.29 + q[1]), "dressed", "post")
            y += h
        g.add(block(min(side * (lo + 0.12), side * (hi - 0.05)), max(side * (lo + 0.12), side * (hi - 0.05)), 0.1, 2.0, d - 0.28, d + 0.26), "dressed", "post")
        groove = block(min(side * 0.4, side * 0.665), max(side * 0.4, side * 0.665), 0.0, 2.3, d - 0.075, d + 0.075)
        worn = hull([(side * s, v, d + q) for s, q in ((0.52, 0.1), (0.52, -0.1), (0.56, 0.075), (0.56, -0.075)) for v in (0.5, 1.5)])
        g.w.cut(g.put(groove + worn), "opening", "millslot/slide", "rest")
        g.cut(groove + worn, "opening", "slide")
        g.cut(block(min(side * 0.5, side * 0.68), max(side * 0.5, side * 0.68), 1.63, 1.75, d + 0.12, d + 0.22), "opening", "guard/socket")
    g.done()
    for k, q in enumerate((d - 0.2, d + 0.152)):
        sag = 0.02 + 0.02 * k
        piece(g, 30, f"head/{k}", hull([(s, y, q + z) for s, up in ((-1.02, 0.0), (1.05, 0.0), (-0.86, 0.0), (0.9, -sag)) for y in (2.024, 2.18 + up) for z in (-0.075, 0.075)]), WOOD)
    piece(g, 30, "guard", hull([(s, y - sag, d + z) for s, sag in ((-0.665, 0.0), (0.05, 0.014), (0.665, 0.0)) for y in (1.65, 1.735) for z in (0.13, 0.205)]), WOOD)
    y = 0.012
    for k, (h, split) in enumerate(((0.36, ((0.36, 0.52), (0.003, 0.012))), (0.31, ((0.62, 0.45), (0.011, 0.003))), (0.38, ((0.7, 0.78), (0.004, 0.009))), (0.29, None))):
        for name, m in zip("ab", board(r, y, h, split, d)): piece(g, 30, f"plank/{k}/{name}", m, WOOD)
        y += h + (0.004, 0.009, 0.0, 0)[k]
    for k, s in enumerate((-0.36, 0.37)):
        m = hull([(s + u, v, d + z) for u in (-0.07, 0.07) for v, z in ((0.05, -0.036), (0.05, -0.085), (tall - 0.06, -0.036), (tall - 0.02, -0.096))])
        piece(g, 30, f"ledge/{k}", m, WOOD)
    piece(g, 30, "stem", block(-0.06, 0.06, 0.55, 2.42, d - 0.1, d - 0.036) - block(-0.1, 0.1, 2.27, 2.33, d - 0.075, d - 0.055), WOOD)
    for side, name in ((-1, "left"), (1, "right")):
        m = hull([(side * s, v, z) for s in (0.565, 0.65) for v, z in ((0.72, d - 0.037), (0.72, d - 0.05), (1.5, d - 0.037), (1.5, d - 0.072))])
        piece(g, 30, f"wedge/{name}", m, WOOD)
    g.place("sluice", "Mill slot shutter", 0, 0, d, (0, 1), (1.08, 1.36))
    for name, s, q, y in (("inside_1", 0.6, -1.62, None), ("inside_2", -1.25, -1.62, None)): g.place("stand", f"30/{name}", s, g.ground(s, q) if y is None else y, q, (0, -1 if "outside" in name else 1), (0.8, 1.9))


def flap(w):
    g = site(w, "dunghatch", HATCH)
    r = g.w.rng("dung hatch flap")
    d, low, top, half = 1.5, -0.1, 0.8, 0.395
    for side in (-1, 1): g.w.cut(g.put(block(*((-0.58, -0.3) if side < 0 else (0.3, 0.82)), 0.33, 0.45 if side < 0 else 0.62, d - 0.24, d - 0.12)), "opening", "dunghatch/socket", "rest")
    frame = lambda s0, s1, y0, y1: block(s0, s1, y0, y1, d - 0.1, d + 0.0)
    piece(g, 31, "frame/left", frame(-half, -half + 0.085, low + 0.005, top - 0.005), WOOD)
    piece(g, 31, "frame/right", frame(half - 0.085, half, low + 0.005, top - 0.005), WOOD)
    piece(g, 31, "frame/head", frame(-half + 0.087, half - 0.087, top - 0.095, top - 0.005), WOOD)
    piece(g, 31, "frame/sill", frame(-half + 0.087, half - 0.087, low + 0.005, low + 0.085), WOOD)
    pin = (0.0, top - 0.055, d + 0.045)
    f0, f1 = low + 0.05, top - 0.055
    sheet = block(-0.365, 0.355, f0, f1, d + 0.008, d + 0.03)
    rim = sheet - block(-0.31, 0.3, f0 + 0.055, f1 - 0.055, d - 1, d + 1)
    plate = sheet + rim.translate((0, 0, 0.022)) + rim.translate((0, 0, 0.03))
    line = [(0.02, f0 - 0.01), (0.06, 0.05), (0.13, 0.09), (0.17, 0.17), (0.25, 0.2), (0.29, 0.27), (0.42, 0.29)]
    corner = tunnel([(0.5, f0 - 0.02), (0.02, f0 - 0.02), *line[1:], (0.5, 0.29)], d - 1, d + 1)
    gap = tunnel([(0.5, f0 - 0.02), (0.012, f0 - 0.02), *[(s - 0.006, y + 0.006) for s, y in line[1:]], (0.5, 0.296)], d - 1, d + 1)
    piece(g, 31, "lid/plate", plate - gap, "lead", pin)
    piece(g, 31, "lid/corner", plate ^ corner, "lead", pin)
    for k, s in enumerate((-0.21, 0.19)):
        strap = block(s - 0.032, s + 0.032, 0.2 if k == 0 else 0.33, f1 - 0.004, d + 0.031, d + 0.062)
        piece(g, 31, f"lid/strap/{k}", strap - rim.translate((0, 0, 0.022)) - rim.translate((0, 0, 0.03)), "lead", pin)
        eye = block(s - 0.03, s + 0.03, f1 + 0.003, f1 + 0.05, d + 0.002, d + 0.062)
        piece(g, 31, f"hinge/{k}", eye, "lead")
    hook = hull([(s, y, z) for s in (-0.035, 0.035) for y, z in ((0.255, d + 0.012), (0.33, d + 0.012), (0.25, d - 0.33), (0.31, d - 0.33))]) + hull([(s, y, z) for s in (-0.035, 0.035) for y, z in ((0.26, d - 0.33), (0.26, d - 0.265), (0.55, d - 0.33), (0.53, d - 0.265))])
    piece(g, 31, "lid/hook", hook - sheet, "lead", pin)
    piece(g, 31, "bar/one", hull([(s, y, z) for s, e in ((-0.55, 0.0), (0.0, 0.012), (0.55, 0.0)) for y in (0.345 - e, 0.435 - e) for z in (d - 0.222, d - 0.14)]), "lead")
    g.place("hatch", "Dung hatch flap", 0, low, d, (0, 1), (0.62, 0.7))
    for name, s, q, y in (("inside_1", 0.1, -2.35, None), ("inside_2", 0.0, 0.6, 0.05), ("outside_1", 0.0, 3.1, None)): g.place("stand", f"31/{name}", s, g.ground(s, q) if y is None else y, q, (0, -1 if "outside" in name else 1), (0.8, 0.8 if y is not None else 1.9))


def build(w):
    shutter(w)
    flap(w)

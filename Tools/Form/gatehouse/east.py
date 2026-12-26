from gateparts import *
from gatehouse.ramps import hubs

HALF = 3.4
FACE, REAR, UP = 2.7, -3.3, 4.35
ROAD = fall((-7.0, 0.6), (-5.4, 0.42), (-3.6, 0.16), (-2.0, 0.09), (0.0, 0.008), (1.25, 0.0), (6.65, -0.675), (7.9, -0.831))


def shell(g, W, foot):
    g.add(block(-HALF, HALF, foot, W, REAR, FACE), WALKED, "body")
    g.add(across([(1.0, foot), (FACE + 0.75, foot), (FACE + 0.55, -1.4), (FACE + 0.16, -0.12), (FACE - 0.2, -0.12), (1.0, -0.12)], -HALF - 0.08, HALF + 0.08), piece="base")
    arch = opening(3.2, 3.4, 1.1, sink=0.8)
    back = opening(3.2, 3.4, 0.9, sink=0.8)
    g.cut(tunnel(arch, 1.7, 5.0), "opening", "outer")
    g.cut(chamfer(arch, FACE, 0.10), "opening", "outer")
    g.cut(block(-1.92, 2.02, -0.8, UP, -1.56, 1.72), "opening", "passage", "built")
    g.cut(tunnel(back, -2.0, -1.5), "opening", "inner")
    g.cut(tunnel(opening(3.9, 3.95, 0.45, sink=0.8), -4.5, -1.93), "opening", "rear")
    g.cut(block(1.5, 1.80, -0.1, 2.85, -1.82, -1.4) + block(1.32, 1.80, 2.6, 3.1, -1.80, -1.4), "opening", "leafnotch")
    g.cut(chamfer(opening(3.9, 3.95, 0.45, sink=0.8), REAR, 0.10, sign=-1), "opening", "rear")
    hubs(g, -1, 1.6, FACE, ((0.65, 0.055, 0.30, 0.70),), 0.13)
    hubs(g, 1, 1.6, FACE, ((0.72, 0.035, 0.26, 0.60),), 0.10)
    renew(g, [(0.40, 0.74, 1.72, 2.34), (0.74, 1.09, 1.72, 2.16), (1.09, 1.42, 1.72, 2.42), (1.42, 1.72, 1.72, 2.2)], FACE, "renew/jamb")
    g.cut(block(-2.38, -1.85, 1.23, 1.47, 1.28, 1.52), "opening", "barhole", "built")
    socket(g, 3.9, 1.5, -2.27, short=0.4, long=0.4, size=0.22, piece="barhole/inner")
    hearth(g, 1.95, -2.4, UP, (0, 1), wide=0.9, high=0.95, deep=0.45, flue=W - UP - 0.6, piece="chamber/hearth")
    g.cut(block(-2.6, 2.6, UP, W - 0.35, -2.4, 1.75), "opening", "chamber", "built")
    g.room("guard room", 0, UP, -0.3, 5.2, 4.1, 3.3, 4)
    g.cut(block(-1.87, -1.02, W - 1, W + 1, -1.6, -0.7), "opening", "hatch", "built")
    for s, y in ((-1.75, 5.35), (1.9, 5.45)):
        for m in embrasure(s, y, FACE, (0, 1), UP, 1.2, 1.1): g.cut(m, "opening", "slit", "built")
        g.cut(turned(drum(0, 0, 0.1, -0.3, 0.5, sides=10).rotate((90, 0, 0)), s, y + 0.6, FACE, (0, 1)), "opening", "slit", "built")
        g.place("slit", f"East gate {s:.0f}", s, y, FACE, (0, 1), (0.07, 1.2))
    g.cut(block(1.95, 2.95, 0.42, 2.45, 0.05, 1.2), "opening", "lowslit", "built")
    for m in embrasure(HALF, 1.7, 2.32, (0.7, 0.714), 0.42, 0.75, 1.8, lip=0.88, broad=0.96, step=0.0): g.cut(m, "opening", "lowslit", "built")
    g.place("slit", "East gate low loop", HALF, 1.7, 2.32, (0.7, 0.714), (0.07, 0.75))
    doorway(g, 0.55, REAR, (0, -1), UP + 0.02, 1.0, 1.7, 0.95, piece="loading", form="flat", rise=0.0, reveal=0.22, turn=0.0, scope="own", bar=0, listed="drop")
    window(g, -1.7, REAR, (0, -1), UP + 1.0, 0.4, 0.8, 0.95, "window")
    putlogs(g, front(FACE), (-3.3, 3.3), (4.1, 5.35, 6.6), avoid=[(-1.8, 1.8, 0, 3.8), (-1.9, -1.6, 5.3, 6.6), (1.75, 2.05, 5.4, 6.7), (-1.0, 1.1, 6.4, 9), (-3.2, -1.9, 1.1, 2.4)])
    putlogs(g, front(REAR, -1), (-3.3, 3.3), (4.45, 5.75, 6.95), piece="putlog/rear", avoid=[(-2.0, 2.0, 0, 3.95), (0.0, 1.1, 4.2, 6.4), (-1.95, -1.45, 5.3, 6.2)])
    g.add(block(3.2, 6.75, foot, 3.0, -5.7, -1.7), dict(side="wall_face", top="wall_top"), "lodge")
    g.add(across([(-5.7, 2.9), (-1.7, 2.9), (-1.7, 4.55), (-5.7, 3.05)], 3.2, 3.62) + across([(-5.7, 2.9), (-1.7, 2.9), (-1.7, 4.55), (-5.7, 3.05)], 6.3, 6.75), piece="lodge")
    g.cut(block(3.65, 6.28, 0.25, 3.02, -5.25, -1.95), "opening", "lodge/room", "built")
    g.room("lodge", 5, 0.25, -3.6, 2.6, 3.3, 3.2, 2)
    doorway(g, 4.3, -5.7, (0, -1), 0.25, 0.92, 1.95, 0.7, piece="lodge/door", scope="own")
    window(g, 5.6, -5.7, (0, -1), 1.25, 0.42, 0.7, 0.55, "lodge/window")
    g.cut(turned(flare(opening(0.75, 0.8, 0.2, sink=0.0, sides=6), -0.6, opening(0.55, 0.65, 0.15, sink=0.0, sides=6), 0.1), 3.2, 1.2, -4.2, (-1, 0)), "opening", "toll", "built")
    g.place("window", "East gate toll window", 3.2, 1.2, -4.2, (-1, 0), (0.55, 0.65))
    hearth(g, 6.28, -3.4, 0.25, (-1, 0), wide=0.8, high=0.85, deep=0.32, piece="lodge/hearth")
    return arch, back


def gablehouse(g, W):
    half, wall, eave, ridge, back = 2.35, 0.44, W + 2.3, W + 5.2, REAR + 0.02
    slope = (ridge - eave) / half
    gable = [(-half, W - 0.05), (half, W - 0.05), (half, eave - 0.07), (0, ridge - 0.1), (-half, eave - 0.07)]
    house = tunnel(gable, FACE - 0.5, FACE) + tunnel(gable, back, back + 0.46)
    for e in (-1, 1):
        a, b = (e * half, back + 0.4), (e * half, FACE - 0.44)
        if e < 0: a, b = b, a
        framed(g, a, b, W, eave - 0.07, f"gable/side/{'west' if e < 0 else 'east'}", posts=1.2, wide=0.2, thick=0.2, doors=[(abs(0.85 - a[1]), 1.05, W + 0.06, W + 2.02)])
    for s in (-1.45, 1.45):
        for m in arrow(s, W + 0.85, FACE, (0, 1), high=1.2, deep=0.55, broad=0.6, lip=0.26): house = house - m
        g.place("slit", f"East gate gable {s:.0f}", s, W + 0.85, FACE, (0, 1), (0.07, 1.2))
    house = house - tunnel([(q[0] + 0.05, q[1] + W + 2.42) for q in opening(0.95, 1.75, 0.22, sides=10)], FACE - 1, FACE + 1)
    for s, y, w, h in ((-0.95, 1.0, 0.45, 0.8), (0.1, 2.75, 0.5, 0.9)): house = house - tunnel([(q[0] + s, q[1] + W + y) for q in opening(w, h, w / 2, sides=8)], back - 1, back + 1)
    g.add(house, dict(side="wall_face", top="wall_top"), "gable")
    for e in (-1, 1): g.w.door(f"East gate gable door {e}", g.point(e * half, W + 0.02, 0.85), tuple(g.right * e), (1.05, 2.05), 0)
    g.room("gable room", 0.3, W, -1.0, 3.8, 5.0, 2.2, 3)
    gabled(g, -half, half, back, FACE, eave, ridge, "gable/roof", along="d", over=0.25, end=0.2, thick=0.12, sag=0.03)
    F = W + 2.4
    for d in (-2.6, -1.2, 0.2, 1.6): g.add(block(-half + 0.2, half - 0.2, F - 0.29, F - 0.07, d - 0.11, d + 0.11), WOOD, "gable/tie")
    hole = block(0.75, 1.6, F - 1, F + 1, -2.45, -1.35)
    boards(g, -half + 0.21, half - 0.21, back + 0.42, FACE - 0.48, F, "gable/floor", seat=0.05, holes=[hole])
    ladder(g, 1.18, -2.3, W, F, (0, 1), lean=0.6, piece="gable/ladder")
    c, reach, wide, top = 0.05, 1.25, 0.72, F + 1.75
    for e in (-1, 1):
        s = c + e * (wide - 0.1)
        g.add(block(s - 0.09, s + 0.09, F - 0.27, F - 0.03, FACE - 1.6, FACE + reach + 0.06), WOOD, "lucam/beam")
        g.add(hull([(s + a, y, d) for a in (-0.07, 0.07) for y, d in ((F - 1.35, FACE - 0.1), (F - 1.1, FACE - 0.1), (F - 0.22, FACE + reach - 0.12), (F - 0.22, FACE + reach - 0.36))]), WOOD, "lucam/strut")
        g.add(block(s - 0.12, s + 0.12, F - 1.6, F - 1.05, FACE - 0.2, FACE + 0.14), "dressed", "lucam/corbel")
        for d in (FACE + 0.02, FACE + reach - 0.07): g.add(block(s - 0.07, s + 0.07, F - 0.08, top, d, d + 0.14), WOOD, "lucam/post")
        g.add(block(s - 0.08, s + 0.08, top - 0.14, top + 0.02, FACE - 0.3, FACE + reach + 0.08), WOOD, "lucam/plate")
    r = g.w.rng("east lucam")
    for e in (-1, 1):
        d = FACE - 0.02
        while d < FACE + reach - 0.02:
            n = min(FACE + reach + 0.07, d + r.uniform(0.2, 0.3))
            if FACE + reach + 0.07 - n < 0.12: n = FACE + reach + 0.07
            a, b = sorted((c + e * wide, c + e * (wide - 0.065)))
            g.add(block(a - r.uniform(0, 0.012), b + 0.01, F - 0.14 - r.uniform(0, 0.1), top - 0.02, d, n + 0.002), WOOD, "lucam/side")
            d = n
    s = c - wide - 0.03
    while s < c + wide:
        n = min(c + wide + 0.03, s + r.uniform(0.2, 0.28))
        if c + wide + 0.03 - n < 0.12: n = c + wide + 0.03
        y = min(top + 0.55 - 0.62 * abs((s + n) / 2 - c), top + 0.5)
        g.add(block(s, n + 0.002, F - 0.14 - r.uniform(0, 0.1), y, FACE + reach + 0.05, FACE + reach + 0.12) - block(c - 0.05, c + 0.05, F + 0.8, F + 1.4, 0, 9), WOOD, "lucam/front")
        s = n
    g.add(block(c - wide + 0.05, c + wide - 0.05, F - 0.05, F + 0.025, FACE - 0.55, FACE + 0.42), WOOD, "lucam/floor")
    g.add(block(c - wide + 0.05, c + wide - 0.05, F - 0.05, F + 0.025, FACE + 1.02, FACE + reach + 0.08), WOOD, "lucam/floor")
    gabled(g, c - wide, c + wide, FACE - 0.25, FACE + reach + 0.1, top, top + 0.68, "lucam/roof", along="d", over=0.18, end=0.15, thick=0.08, rafters=0.62, sag=0.01)
    g.add(block(c - 0.09, c + 0.09, top + 0.12, top + 0.32, FACE - 2.2, FACE + reach + 0.62), WOOD, "lucam/hoist")
    g.add(turned(drum(0, 0, 0.13, -0.05, 0.05, sides=12).rotate((90, 0, 0)), c, top + 0.0, FACE + reach + 0.45, (1, 0)) + block(c - 0.075, c + 0.075, top - 0.03, top + 0.14, FACE + reach + 0.42, FACE + reach + 0.48), "lead", "lucam/wheel")
    g.place("hole", "East gate lucam", c, F, FACE + 0.72, (0, 1), (1.2, 0.6))
    for e, word in ((1, "front"), (-1, "front/west")): parapet(g, [(max(e * HALF, e * 2.36), FACE), (min(e * HALF, e * 2.36), FACE)], W, word, thick=0.56, merlon=0.62, gap=0.5, start=0.2 if e < 0 else 0.0, loops=0.0)
    for e in (-1, 1):
        a, b = sorted((e * 2.3, e * HALF)); g.add(block(a, b, W - 0.05, W + 0.96, REAR, REAR + 0.4), dict(side="wall_face", top="wall_top"), "rearwall")
        a, b = sorted((e * (HALF - 0.38), e * HALF)); g.add(block(a, b, W - 0.05, W + 0.94, REAR + 0.1, -1.5), dict(side="wall_face", top="wall_top"), "rearwall")
    chimney(g, 1.95, -2.62, W + 0.25, ridge + 0.35, wide=0.7, deep=0.8, flue=0.24, piece="gable/chimney", style="tent")


def fit(g, W, foot, arch, back):
    r = g.w.rng("east fit")
    g.add(block(2.02, 2.3, 0.35, 2.72, 1.38, 1.9), dict(side="dressed", top="dressed"), "hingepier")
    clearway(g, -1.85, 1.95, -5.6, 1.8, ROAD, high=3.2)
    clearway(g, -1.6, 1.6, 1.7, 3.6, ROAD)
    clearway(g, -2.0, 2.1, 3.5, 6.62, ROAD)
    channel(g, [(1.36, -5.7), (1.36, 3.0), (1.42, 6.68)], ROAD, wide=0.22)
    g.add(cartway(g, "floor", -2.4, 2.4, -5.6, 3.7, ROAD, -1.6, gauge=1.36, deep=0.085, worn=0.03, dip=0.13), dict(side="paving", top="paving"), "floor")
    low = g.foot(-3, 3, 3.6, 8.0, 2.5)
    g.add(cartway(g, "apron", -1.75, 2.08, 3.5, 6.62, ROAD, low, gauge=1.36, deep=0.08, worn=0.03), dict(side="wall_face", top="paving"), "apron")
    kerbs(g, 1.99, 3.6, 6.55, ROAD, low, 1, high=0.8, wide=0.44, gone=0.0)
    kerbs(g, -1.66, 3.6, 6.55, ROAD, low, -1, high=0.75, wide=0.36, gone=0.0)
    for side, d in ((-1, 3.18), (1, 3.16)): bumper(g, side * 1.72, d, y=ROAD(d), style="mill")
    clear = inset(opening(3.2, 3.4, 1.1, sink=0.02), -0.06)
    everyday = (0.74, 0, 1.6, 2.35)
    big = Leaf(g, "leaf/left", 1, 1.64, -1.63, clear, 1.68, floor=0.09, wicket=(-0.72, 0, 1.6, 2.35))
    for k, (y0, y1) in enumerate(((0.10, 0.62), (2.52, 2.98))): big.out(f"bolt/{k}", block(-1.60, -1.55, y0, y1, 1.62 - 0.115, 1.62 - 0.065), "lead")
    g.place("door", "East gate large leaf", 0, 0, 1.68, (0, 1), (3.2, 3.4))
    g.place("door", "East gate everyday leaf", -0.72, 0.25, 1.68, (0, 1), (1.6, 2.35))
    leaves(g, 3.2, inset(opening(3.2, 3.4, 0.9, sink=0.02), -0.06), -1.96, turn=math.pi / 2, name="inner", floor=0.20)
    bar(g.aside(-0.19), 3.2, 1.35, 1.40, reach=0.555)
    g.add(block(1.70, 2.3, 1.17, 1.245, 1.34, 1.46) + block(1.70, 1.80, 1.17, 1.245, 1.215, 1.46) + block(1.70, 1.80, 1.17, 1.52, 1.215, 1.28), "lead", "barhook")
    a, b = np.array([-2.62, max(ROAD(-4.15), g.ground(-2.71, -4.24), g.ground(-2.53, -4.06), g.ground(-2.71, -4.06), g.ground(-2.53, -4.24)) + 0.02, -4.15]), np.array([-2.56, 4.2, REAR - 0.13])
    for k, (u, v) in enumerate(((a, (a + b) / 2), ((a + b) / 2, b))): own(g, f"inner/bar/{k}", hull([tuple(q + np.array([x, 0, z])) for q in (u, v) for x in (-0.09, 0.09) for z in (-0.09, 0.09)]), WOOD)
    beams(g, -1.92, 2.02, (-1.2, -0.42, 0.4, 1.2), UP - 0.07, "beam", wide=0.24, high=0.3)
    holes = [block(s - 0.17, s + 0.17, UP - 1, UP + 1, d - 0.15, d + 0.15) for s, d in ((-0.75, 0.0), (0.7, 0.82))]
    boards(g, -2.6, 2.6, -2.4, 1.75, UP, "floorboard", seat=0.12, holes=holes)
    for s, d in ((-0.75, 0.0), (0.7, 0.82)): g.place("hole", f"East gate murder {s:.0f}", s, UP, d, (0, 1), (0.34, 0.3))
    hatch = block(-1.87, -1.02, W - 1, W + 1, -1.6, -0.7)
    beams(g, -2.6, 2.6, (-1.9, -0.5, 0.35, 1.2), W - 0.34, "chamber/beam", wide=0.26, high=0.32, holes=[hatch])
    ladder(g, -1.44, -1.55, UP, W, (0, 1), lean=0.7, piece="ladder")
    gablehouse(g, W)
    for k in range(9):
        t0, t1 = k / 9, (k + 1.12) / 9
        q = lambda t, lift: (3.02 + 0.14 + (4.62 - 3.02) * t + lift, -6.0 + 4.32 * t)
        a, b, c, d = q(t0, 0), q(t0, 0.09), q(min(1, t1), 0.02), q(min(1, t1), -0.06)
        g.add(across([(p[1], p[0]) for p in (a, d, c, b)], 3.02, 6.95), dict(side="roof", top="roof", bottom="roof"), "lodge/roof")
    for s in (3.9, 4.75, 5.6): g.add(hull([(s + a, h, d) for a in (-0.07, 0.07) for h, d in ((2.93, -5.5), (3.12, -5.5), (4.42, -1.6), (4.6, -1.6))]), WOOD, "lodge/rafter")
    chimney(g, 6.5, -3.4, 1.0, 5.4, wide=0.62, deep=0.8, flue=0.24, piece="lodge/chimney", style="pot")
    bench(g, 3.65, 4.0, -3.9, -2.0, 0.25, "lodge/bench")
    stone = turned(drum(0, 0, 0.56, -0.25, 0.05, sides=28).rotate((90, 0, 0)), 0, 0, 0, (0, 1))
    g.add(stone.translate((-2.55, 1.75, FACE)) - block(-2.65, -2.45, 1.65, 1.85, FACE - 0.05, FACE + 1), "dressed", "millstone")
    spout(g, 2.9, W - 0.12, FACE, (0, 1), thick=0.6)
    spout(g, -2.6, W - 0.12, FACE, (0, 1), thick=0.6)
    g.place("gate", "East gate", 0, 0, FACE, (0, 1), (3.2, 3.4))
    g.place("walk", "East gate walk", 0, W, 1.0, (0, 1), (6.8, 2.2))
    g.way("passage", [(0, ROAD(6.4), 6.4, 3, 4), (0, ROAD(FACE), FACE, 3.2, 3.4), (0, ROAD(-1.6), -1.6, 3.2, 3.4), (0, ROAD(-4.2), -4.2, 3.6, 3.6)])


def build(w):
    g = Gate(w, 2)
    W = g.walk
    foot = g.foot(-3.6, 7, -5.9, 3.8)
    a = shell(g, W, foot)
    g.then()
    fit(g, W, foot, *a)
    g.done()

from gateparts import *

HALF = 3.9
FACE, UP = 2.35, 4.95
BEND, TURN = -1.9, 0.47
TOWER = [(1.8, 1.1), (1.8, 4.9), (2.9, 6.3), (5.9, 6.3), (6.9, 5.3), (6.9, 1.1)]
ROAD = fall((-6.0, 0.18), (-3.0, 0.15), (0.3, 0.02), (1.9, 0.01), (3, -0.13), (4, -0.26), (5, -0.45), (6, -0.71), (6.5, -0.86))


def skew(m, d=0.0):
    return m.transform(np.array([[1, 0, 0, 0], [0, 1, 0, 0], [TURN, 0, 1, FACE - TURN * BEND - d]], float))


def edge(s):
    return FACE + max(0.0, TURN * (s - BEND))


def prism(ring, y0, y1):
    return hull([(s, y, d) for s, d in ring for y in (y0, y1)])


def shell(g, W, foot):
    T = W + 2.95
    side = (-math.sin(math.atan(TURN)), math.cos(math.atan(TURN)))
    g.add(block(-HALF, HALF, foot, W, -3.1, FACE), WALKED, "body")
    g.add(prism([(BEND, 0.5), (BEND, FACE), (2.6, edge(2.6)), (2.6, 0.5)], foot, W), WALKED, "body")
    g.add(across([(1.0, foot), (FACE + 0.5, foot), (FACE + 0.34, -0.9), (FACE + 0.05, 0.95), (FACE - 0.2, 0.95), (1.0, 0.95)], -HALF - 0.1, BEND + 0.02), piece="base")
    g.add(skew(across([(-0.6, foot), (0.5, foot), (0.34, -0.9), (0.05, 0.95), (-0.2, 0.95), (-0.6, 0.95)], BEND, -1.36)), piece="base")
    g.add(block(-HALF - 0.1, 2.0, foot, -0.35, 1.0, FACE + 0.3), piece="base")
    g.add(prism(TOWER, foot, T), dict(side="wall_face", top="wall_top"), "tower")
    low = [(1.8, 1.1), (1.8, 5.0), (2.75, 6.65), (6.1, 6.65), (7.25, 5.5), (7.25, 1.1)]
    g.add(prism(low, foot, -0.6), piece="tower/base")
    g.add(hull([(s, -0.62, d) for s, d in low] + [(s, 1.3, d) for s, d in TOWER]), piece="tower/base")
    for y in (UP - 0.25, W - 0.1): g.add(hull([(4.35 + (s - 4.35) * k, y + h, 3.6 + (d - 3.6) * k) for s, d in TOWER for h, k in ((0.0, 1.0), (0.05, 1.028), (0.13, 1.028), (0.2, 1.0))]) - block(0, 9, -9, 30, -9, 1.9) - block(-9, 1.795, -9, 30, -9, 9), "dressed", "tower/string")
    g.add(block(4.35, 7.25, foot, 10.9, -4.45, -1.5), dict(side="wall_face", top="wall_top"), "turret")
    g.add(block(3.7, 4.55, foot, W, -3.1, -1.4), WALKED, "body")
    old = opening(2.7, 3.02, 1.0, sink=0.7)
    g.cut(tunnel(old, 1.95, 9.0), "opening", "mouth", "built")
    g.cut(skew(chamfer(old, 0.0, 0.10)), "opening", "mouth")
    g.cut(block(-1.2, 1.2, -0.7, 2.6, 1.7, 2.0), "opening", "mouth", "built")
    g.cut(block(-1.385, 1.385, -0.7, 2.68, 1.4, 1.75), "opening", "mouth", "built")
    g.cut(block(-1.75, 1.75, -0.7, 2.9, 1.0, 1.57), "opening", "mouth", "built")
    g.cut(block(-3.2, 3.2, -0.7, UP, -2.32, 1.02), "opening", "passage", "built")
    g.cut(tunnel(opening(2.86, 3.3, 0.75, sink=0.7), -4.0, -2.3), "opening", "rear", "built")
    g.cut(chamfer(opening(2.86, 3.3, 0.75, sink=0.7), -3.1, 0.12, sign=-1), "opening", "rear")
    g.cut(block(-3.2, 3.2, UP, W - 0.35, -2.3, 1.45), "opening", "chamber", "built")
    hearth(g, -3.2, -0.55, UP, (1, 0), wide=1.0, high=0.95, deep=0.4, piece="chamber/hearth")
    g.room("guard room", 0, UP, -0.4, 6.4, 3.7, 2.8, 5)
    for s, y, d, f, deep in ((-2.9, 5.75, FACE, (0, 1), 1.0), (-0.75, 5.7, edge(-0.75), side, 1.42)):
        for m in embrasure(s, y, d, f, UP, 1.25, deep): g.cut(m, "opening", "slit", "built")
        g.place("slit", f"West gate {s:.0f}", s, y, d, f, (0.07, 1.25))
    g.cut(block(-3.66, -3.0, 0.75, 2.75, 0.1, 1.05), "opening", "lowslit", "built")
    for m in embrasure(-3.42, 1.6, FACE, (-0.12, 1), 0.75, 0.8, 1.35, lip=0.6, broad=0.6, step=0.0): g.cut(m, "opening", "lowslit", "built")
    g.place("slit", "West gate low loop -1", -3.42, 1.6, FACE, (-0.12, 1), (0.07, 0.8))
    g.cut(prism([(2.32, 1.4), (3.12, 1.4), (3.12, 3.2), (2.32, 3.2)], UP, UP + 1.98), "opening", "tower/entry", "built")
    g.cut(prism([(2.55, 2.4), (2.55, 4.7), (3.2, 5.5), (5.6, 5.5), (6.1, 5.0), (6.1, 2.4)], UP, W - 0.35), "opening", "tower/lower", "built")
    g.cut(prism([(2.55, 1.95), (2.55, 4.7), (3.2, 5.5), (5.6, 5.5), (6.1, 5.0), (6.1, 1.95)], W, T - 0.35), "opening", "tower/upper", "built")
    g.cut(block(5.12, 6.02, T - 0.5, T + 0.2, 2.0, 3.05), "opening", "tower/hatch", "built")
    doorway(g, 3.3, 1.1, (0, -1), W, 0.9, 1.95, 0.95, piece="tower/walkdoor", scope="built", bar=0.75)
    g.room("tower lower room", 4.3, UP, 3.9, 3.5, 3.1, 2.2, 3)
    g.room("tower upper room", 4.3, W, 3.7, 3.5, 3.5, 2.6, 4)
    for floor, up in ((UP, 5.75), (W, W + 0.85)):
        for word, s, d, f in (("mouth", 1.8, 4.05, (-1, 0)), ("road", 2.35, 5.6, (-0.786, 0.618)), ("south", 4.4, 6.3, (0, 1)), ("wall", 6.9, 3.9, (1, 0))):
            for m in embrasure(s, up, d, f, floor, 1.2, 0.95, lip=0.4, broad=0.8): g.cut(m, "opening", "tower/slit", "built")
            g.place("slit", f"West gate tower {word} {floor:.0f}", s, up, d, f, (0.07, 1.2))
    window(g, -1.5, -3.1, (0, -1), UP + 0.95, 0.5, 0.6, 0.9, "window", form="flat", splay=0.3)
    g.cut(block(1.48, 1.93, UP + 0.85, UP + 1.88, -3.4, -3.04), "opening", "window/blocked")
    g.add(block(1.33, 2.08, UP + 1.88, UP + 2.08, -3.14, -2.8), "dressed", "window/blocked")
    for s in (-3.6, -2.16): g.cut(block(s - 0.12, s + 0.12, W - 1.32, W - 1.06, FACE - 0.55, FACE + 0.3), "opening", "brackethole")
    for s in np.linspace(-3.6, 3.6, 6)[:2]: g.cut(block(s - 0.11, s + 0.11, W - 0.26, W + 0.02, FACE - 0.58, FACE + 0.3), "opening", "gallery/hole")
    putlogs(g, front(FACE), (-3.8, -1.95), (3.4, 4.75), avoid=[(-3.3, -2.5, 5.5, 7.1)])
    putlogs(g, front(-3.1, -1), (-3.8, 3.8), (4.75, 6.05, 7.3), piece="putlog/rear", avoid=[(-3.0, 3.0, 0, 4.1), (-1.75, -1.25, 5.9, 6.5), (1.3, 2.1, 5.8, 7.0)])
    doorway(g, 4.35, -3.72, (-1, 0), 0.15, 0.9, 2.12, 1.0, piece="turret/door", hinge=-1)
    doorway(g, 5.12, -1.5, (0, 1), W, 0.9, 1.95, 1.0, piece="turret/walkdoor", scope="built", bar=0.85)
    doorway(g, 3.2, -1.85, (-1, 0), UP, 0.9, 1.95, 0.85, piece="chamberdoor", hinge=-1, bar=0.9)
    g.cut(block(4.0, 4.4, UP - 0.2, UP + 1.95, -2.3, -1.4), "opening", "chamberdoor", "built")
    g.cut(block(4.35, 5.3, UP - 0.4, UP + 1.75, -2.85, -1.4), "opening", "chamberdoor", "built")
    stair, path, level, _ = spiral(g, 5.8, -2.95, [(3.99, 0.15, 0.48), (2.55, UP - 0.4, 0.48), (2.2, W, 0.48)], radius=1.0, post=0.10, piece="turret/stair")
    for a, y in ((0.0, 2.0), (4.71, 5.0), (0.0, 8.0)):
        y = level(a, y - 1.1) + 1.1
        f = (math.cos(a), math.sin(a))
        f = (1, 0) if abs(f[0]) > abs(f[1]) else (0, -1)
        at = (7.25, -2.95) if f == (1, 0) else (5.8, -4.45)
        for m in arrow(at[0], y, at[1], f, high=0.65, deep=0.75, broad=0.44, lip=0.28): g.cut(m, "opening", "turret/slit", "built")
    g.place("stair", "West gate stair", 4.95, 0.15, -3.55, (1, 0), (0.82, 1.95))
    g.way("stair", [(3.8, 0.12, -3.72, 0.9, 1.95)] + path + [(5.12, W, -1.7, 0.9, 1.95), (5.12, W, -0.6, 0.9, 1.95)])
    return old, stair


def ruin(g, W):
    r = g.w.rng("west ruin")
    back, face = FACE - 0.62, FACE
    tall = [(-3.9, 3.1), (-3.5, 3.3), (-3.1, 2.75), (-2.8, 2.2), (-2.4, 1.5), (-1.9, 1.05)]
    wall, s = Manifold(), -HALF
    while s < -1.93:
        e = min(-1.88, s + r.uniform(0.24, 0.5))
        if -1.88 - e < 0.2: e = -1.88
        up = float(np.interp((s + e) / 2, [q[0] for q in tall], [q[1] for q in tall]))
        up = max(0.98, 0.27 * round(up / 0.27) + r.uniform(-0.05, 0.05))
        a, b = r.uniform(-0.02, 0.02), r.uniform(-0.03, 0.05)
        lo = s if s == -HALF else s - 0.01
        wall = wall + hull([(q, y, d) for q in (lo, e + 0.01) for y, d in ((W - 0.05, back), (W - 0.05, face), (W + up, back - b), (W + up + a, face))])
        if up > 1.6: wall = wall + hull([(q, y, d) for q in (lo, e + 0.01) for y, d in ((W + up - 0.4, back + 0.1), (W + up - 0.4, face - 0.14), (W + up + r.uniform(0.12, 0.3), back + 0.14), (W + up + r.uniform(0.12, 0.3), face - 0.2))])
        s = e
    g.add(wall, dict(side="wall_face", top="rubble"), "ruin")
    d = back + 0.05
    for up in (3.0, 2.8, 2.3, 2.35, 1.8, 1.6, 1.4, 1.3, 1.05, 1.0, 0.98, 0.98):
        e = max(-3.1, d - r.uniform(0.36, 0.5))
        g.add(hull([(s, y, q) for q in (e - 0.0, d + 0.02) for y, s in ((W - 0.05, -HALF), (W - 0.05, -3.32), (W + up, -HALF + 0.02), (W + up + r.uniform(-0.05, 0.05), -3.36))]), dict(side="wall_face", top="rubble"), "ruin/return")
        d = e
        if d <= -3.09: break
    s = -3.36
    while s < 4.3:
        e = min(4.38, s + r.uniform(0.5, 0.95))
        if 4.38 - e < 0.3: e = 4.38
        up = r.uniform(0.94, 1.12)
        g.add(hull([(q, y, d) for q in (s - 0.01, e + 0.01) for y, d in ((W - 0.05, -3.1), (W - 0.05, -2.62), (W + up, -3.08), (W + up - 0.03, -2.65))]), dict(side="wall_face", top="rubble"), "ruin/rear")
        s = e
    for k, (s, d, q) in enumerate(((-2.9, 1.35, 0.30), (-2.45, 1.05, 0.24), (-2.85, 0.6, 0.2), (-0.55, 1.4, 0.26), (-0.95, 1.2, 0.19), (-1.6, 1.45, 0.17))):
        turn = r.uniform(0, 3)
        ring = [(s + q * a * math.cos(turn) - q * b * math.sin(turn), h, d + q * a * math.sin(turn) + q * b * math.cos(turn)) for a, b in ((-1, -0.7), (1, -0.62), (0.94, 0.7), (-0.9, 0.66)) for h in (W - 0.06, W + q * r.uniform(0.8, 1.2))]
        g.add(hull(ring), "block", f"ruin/fallen/{k}")


def fit(g, W, foot, old, stair):
    r = g.w.rng("west fit")
    g.add(skew(hood(old, 0.0, 0.40, 0.14, 0.11, foot=2.3)), "dressed", "hood")
    for m, y in stair: g.add(m, dict(side="dressed", top="step", bottom="dressed"), "turret/stair")
    clearway(g, -3.15, 3.15, -2.3, 1.0, ROAD, high=3.0)
    clearway(g, -1.3, 1.3, -4.0, 1.2, ROAD)
    clearway(g, -1.3, 1.3, 1.1, 3.7, ROAD)
    clearway(g, -1.95, 1.78, 3.6, 6.5, ROAD)
    channel(g, [(-1.0, -4.1), (-1.0, 2.75), (-2.75, 3.1), (-2.75, 3.75)], ROAD)
    g.add(cartway(g, "floor", -3.6, 3.6, -4.0, 3.7, ROAD, -1.6, gauge=1.3, deep=0.03, worn=0.05, dip=0.13), dict(side="paving", top="paving"), "floor")
    low = g.foot(-3, 3, 3.5, 6.5, 2.5)
    g.add(cartway(g, "apron", -1.7, 1.7, 3.5, 6.5, ROAD, low, gauge=1.3, deep=0.035, worn=0.06), dict(side="wall_face", top="paving"), "apron")
    for side in (-1,): kerbs(g, side * 1.62, 3.6, 6.2, ROAD, low, side, high=0.3, wide=0.36, gone=0.25)
    g.add(hull([(s, y, d) for d in (3.6, 5.0, 6.5) for s in (1.6, 1.82 + max(0.0, d - 4.9) * 0.75) for y in (low, ROAD(d) + 0.10)]), dict(side="rubble", top="rubble"), "apron/edge")
    for side, tops in ((-1, (0.62, 0.66, 0.60, 0.71)),):
        wall = lambda a, b, c, e, u, v: hull([(side * s, y, d) for s, t in ((a, u), (b, v)) for d in (c, e) for y in (-1.3, t)])
        m = wall(1.98, 2.72, 3.36, 3.72, tops[0], tops[1]) + wall(2.70, 3.62, 3.36, 3.72, tops[1] - 0.05, tops[2]) + hull([(side * s, y, d) for s in (3.28, 3.62) for d, t in ((FACE - 0.1, tops[3]), (3.4, tops[2] + 0.02)) for y in (-1.3, t)])
        m = m - block(-2.88, -2.62, ROAD(3.7) - 0.17, ROAD(3.7) + 0.12, 3.2, 3.9)
        g.add(m, dict(side="rubble", top="wall_top"), "breastwall")
    beams(g, -3.2, 3.2, (-1.75, -0.95, -0.12, 0.66), UP - 0.07, "beam", wide=0.27, high=0.33, corbel=True)
    drops = [block(s - 0.17, s + 0.17, UP - 1, UP + 1, 0.9, 1.22) for s in (-0.5, 0.5)]
    boards(g, -3.2, 3.2, -2.3, 1.45, UP, "floorboard", seat=0.12, holes=drops)
    for k, s in enumerate((-0.5, 0.5)):
        g.place("hole", f"West gate drop {k}", s, UP, 1.06, (0, 1), (0.34, 0.32))
        own(g, f"lid/{k}", hull([(s * 1.9 + a, UP + y, 1.06 + b) for a in (-0.22, 0.22) for b in (-0.21, 0.21) for y in (0.012, 0.06)]) + block(s * 1.9 - 0.19, s * 1.9 + 0.19, UP + 0.058, UP + 0.1, 1.02, 1.1), WOOD)
    beams(g, -3.2, 3.2, (-1.7, -0.7, 0.3, 1.1), W - 0.34, "chamber/beam", wide=0.26, high=0.32)
    leaves(g, 2.4, [(-1.28, -0.02), (1.28, -0.02), (1.28, 2.64), (-1.28, 2.64)], 1.7)
    bar(g, 2.4, 1.15, 1.42, reach=0.3)
    for side in (-1, 1):
        g.add(block(min(side * 1.4, side * 1.52), max(side * 1.4, side * 1.52), 0.96, 1.04, 1.24, 1.72) + block(min(side * 1.4, side * 1.52), max(side * 1.4, side * 1.52), 0.96, 1.34, 1.18, 1.25), "lead")
    for word, side in (("left", west_side(g)), ("right", -west_side(g))):
        pin = (side * 1.26, -2.74)
        x, y, z = g.point(pin[0], 0, pin[1])
        q = np.array([[g.right[0], 0, g.out[0], 0], [0, 1, 0, 0], [g.right[1], 0, g.out[1], 0]], float)
        rail = lambda h, t: block(min(side * 1.2, side * 0.02), max(side * 1.2, side * 0.02), h - t, h + t, -2.79, -2.71)
        for k, h in enumerate((0.3, 0.75, 1.2, 1.65, 2.1, 2.45)): g.w.copy(f"{g.name}/inner/{word}/ledge/{k}", rail(h + 0.12, 0.075).translate((-pin[0], 0, -pin[1])).transform(q), WOOD, [(x, y, z, 0.0, 0, 1)])
        for k, s in enumerate((0.09, 0.62, 1.13)):
            for j, (low, up) in enumerate(((0.22, 0.87), (0.87, 1.77), (1.77, 2.6))): g.w.copy(f"{g.name}/inner/{word}/board/{k}/{j}", block(side * s - 0.07, side * s + 0.07, low, up, -2.71, -2.64).translate((-pin[0], 0, -pin[1])).transform(q), WOOD, [(x, y, z, 0.0, 0, 1)])
    g.place("door", "West gate inner hurdle", 0, 0, -2.72, (0, 1), (2.4, 2.6))
    for side, up in ((-1, 0.40),): g.add(hull([(side * u, y, d) for u, y in ((2.80, -0.2), (3.26, -0.2), (2.83, up - 0.02), (3.26, up)) for d in (0.16, 1.0)]), dict(side="dressed", top="step"), "lowslit/step")
    parapet(g, [(1.95, edge(1.95)), (BEND, FACE)], W, "front", thick=0.55, merlon=1.1, gap=0.7, loops=0.0)
    parapet(g, TOWER[::-1] + [TOWER[-1]], W + 2.95, "tower/parapet", thick=0.5, low=0.95, high=1.85, merlon=1.15, gap=0.68, loops=0.4)
    ladder(g, 5.57, 2.02, W, W + 2.95, (0, 1), lean=0.8, piece="tower/ladder")
    for s in (-3.6, -2.16):
        g.add(hull([(s + a, W - 1.34 + b, d) for a in (-0.09, 0.09) for b in (0, 0.2) for d in (FACE - 0.5, FACE + 0.12)] + [(s + r.uniform(-0.03, 0.03), W - 1.24, FACE + r.uniform(0.25, 0.5))]), WOOD, "burnt")
    add, place = g.add, g.place
    g.add = lambda m, kind=None, piece="wall": add(skew(m), kind, piece)
    g.place = lambda what, name, s, y, d, face=(0, 1), size=(1, 2): place(what, name, s, y, d + edge(s), (-0.425, 0.905), size)
    hoarding(g, -1.75, 1.55, 0.0, W, "hoarding", reach=1.0, high=2.1, bays=2)
    g.add, g.place = add, place
    ruin(g, W)
    g.cut(hull([(s, y, d) for s, y in ((-3.34, UP + 0.72), (-3.56, UP + 0.72), (-3.46, UP + 1.5), (-3.72, UP + 1.5)) for d in (-0.71, -0.39)]) + block(-3.72, -3.46, UP + 1.45, W + 3, -0.68, -0.42), "opening", "chamber/flue", "built")
    y = 10.88
    for k in range(6): g.add(hull([(s, h, d) for s in (4.2, 7.4) for h, d in ((y + 0.02 + 0.23 * k, -4.65 + 0.55 * k), (y + 0.13 + 0.23 * k, -4.65 + 0.55 * k), (y + 0.02 + 0.23 * (k + 1.1), -4.65 + 0.55 * (k + 1.1)), (y + 0.07 + 0.23 * (k + 1.1), -4.65 + 0.55 * (k + 1.1)))]), "roof", "turret/roof")
    g.add(across([(-4.45, y - 0.05), (-1.5, y - 0.05), (-1.5, y + 1.38), (-4.45, y + 0.14)], 4.35, 7.25), dict(side="wall_face", top="roof"), "turret/head")
    buttress(g, -5.9, -4.55, 1.75, [(0.9, 1.7, 0.75), (3.6, 0.85, 0.8)], foot, "buttress")
    for s, q in ((-3.6, 0.15), (-2.16, 0.1)): g.add(hull([(s + a, W - 0.25 + b, d) for a in (-0.09, 0.09) for b in (0.0, 0.19) for d in (FACE - 0.56, FACE + q * 0.6)] + [(s + 0.04, W - 0.17, FACE + q)]), WOOD, "burnt")
    spout(g, -3.3, W - 0.12, FACE, (0, 1), thick=0.62)
    g.place("gate", "West gate", 0, 0, 2.4, (0, 1), (2.4, 2.6))
    g.place("walk", "West gate walk", -0.9, W, 0, (0, 1), (5.6, 2.8))
    g.way("passage", [(0, ROAD(d), d, wide, high) for d, wide, high in ((6.4, 3, 3), (2.9, 2.4, 2.6), (1.4, 2.4, 2.6), (-2.4, 2.4, 2.6), (-4, 5, 3.4))])


def build(w):
    g = Gate(w, 0)
    W = g.walk
    foot = g.foot(-6, 7.4, -4.8, 4)
    a = shell(g, W, foot)
    g.then()
    fit(g, W, foot, *a)
    g.then()
    for s in (-0.5, 0.5): g.cut(block(s - 0.17, s + 0.17, 2.7, UP + 0.3, 0.9, 1.22), "opening", "drop", "built")
    g.done()

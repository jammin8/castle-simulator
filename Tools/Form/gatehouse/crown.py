from gateparts import *

FLOOR, DECK, LOOK, HIGH, LOW = 6.15, 10.0, 13.35, 16.7, 12.9
TURN = 0.52
ROAD = fall((-8.6, 0.21), (-5.0, 0.21), (-2.0, 0.05), (0.5, 0.015), (2.0, -0.12), (9.8, -1.147), (10.2, -1.2))
BEND = fall((-8.6, TURN), (-4.85, TURN), (-1.98, 0.0), (0, 0.0))


def west(g):
    s, d, r, back = -6.6, 0.6, 2.95, -5.6
    foot, top = g.foot(s - 3.7, s + 3.6, back, d + 3.8), HIGH
    lean = np.array([[1, 0, 0, 0], [0, 1, 0, 0], [0, 0.0045, 1, 0]], float)
    g.add(dee(s, d, r + 1.25, back - 0.3, foot, -4.0, r + 1.0), piece="west/base")
    g.add(dee(s, d, r + 0.92, back - 0.25, -4.1, 1.05, r + 0.2), piece="west/base")
    g.add(dee(s, d, r + 0.2, back - 0.08, 1.04, 1.24, r + 0.02), "dressed", "west/base")
    g.add(dee(s, d, r, back, 1.2, top + 0.0).transform(lean), dict(side="wall_face", top="paving"), "west/shaft")
    g.add(drum(-7.9, -4.05, 1.82, foot, top + 3.0, top=1.7), piece="west/turret")
    band_ = dee(s, d + 0.05, r + 0.13, back, top - 0.38, top - 0.16) + dee(s, d + 0.05, r + 0.02, back, top - 0.2, top - 0.06, r + 0.13)
    g.add(band_, "dressed", "west/band")
    g.add(dee(s, d, r + 0.09, back, 5.55, 5.74), "dressed", "west/band")
    g.cut(dee(s, d - 0.2, 1.5, -1.75, 0.12, 3.5), "opening", "west/room", "built")
    g.cut(dee(s, d - 0.2, 1.6, -1.75, 3.49, 6.8), "opening", "west/room", "built")
    g.cut(dee(s, d - 0.2, 1.72, -1.75, 6.79, top - 0.45), "opening", "west/room", "built")
    for y, name, high in ((0.12, "guard", 2.95), (3.5, "store", 2.85), (6.8, "watch", 2.75), (DECK, "loft", 2.95), (LOOK, "lookout", 2.8)): g.room(f"west {name}", s, y, 0.2, 3.1, 3.4, high, 4)
    for y, angles, high in ((1.05, (-0.42,), 1.45), (1.8, (-1.1,), 0.85), (4.4, (-0.85, -0.1, 0.62), 1.3), (7.75, (-0.75, 0.05, 0.8), 1.15), (11.0, (-1.2, -0.55, 0.15), 1.1), (14.4, (-0.95, -0.2, 0.55), 1.15)):
        for k, a in enumerate(angles):
            f = (math.sin(a), math.cos(a))
            if y == 1.05:
                g.cut(turned(block(-0.32, 0.32, 0, 1.5, -0.16, 0.4), s + r * f[0], y, d + r * f[1], f), "opening", "west/blocked")
                continue
            for m in embrasure(s + r * f[0], y, d + r * f[1] + 0.0045 * y, f, {1.8: 0.12, 4.4: 3.5, 7.75: 6.8, 14.4: LOOK}.get(y, DECK), high, 1.62 if y < 3 else 1.45, step=0.38 if y < 3 else 0.1): g.cut(m, "opening", "west/slit", "built")
            if y > 7: g.cut(turned(block(-0.24, 0.24, 0.62, 0.70, -0.3, 0.5), s + r * f[0], y, d + r * f[1], f), "opening", "west/slit", "built")
            g.place("slit", f"Crown gate west {y:.0f} {k}", s + r * f[0], y, d + r * f[1] + 0.0045 * y, f, (0.07, high))
    for m in embrasure(-3.5, 1.15, 1.95, (0.94, 0.34), 0.12, 1.2, 2.45, lip=0.5, broad=1.12, step=0.0): g.cut(m, "opening", "west/slit", "built")
    g.place("slit", "Crown gate west passage loop", -3.5, 1.15, 1.95, (0.94, 0.34), (0.07, 1.2))
    f = (math.sin(0.55), math.cos(0.55))
    g.cut(turned(block(-0.25, 0.25, -0.1, 1.2, -0.08, 0.4), s + r * f[0], 11.0, d + r * f[1], f), "rubble", "west/blocked")
    putlogs(g, radial(s, d, r), (-4.0, 2.1), (2.6, 4.2, 6.2, 7.4, 9.5, 11.6, 13.6), avoid=[(-4.2, -3.0, 0.9, 2.7)], piece="west/putlog")
    for y in (0.12, 6.8, DECK, LOOK): doorway(g, -7.35, -1.75, (0, 1), y, 0.9, 1.95, 2.0, piece="west/stairdoor", turn=0.0 if y > 1 else 1.3)
    doorway(g, -3.78, -4.08, (1, 0), 0.12, 0.92, 2.05, 3.4, piece="west/door", hinge=-1)
    doorway(g, -6.95, -3.55, (-1, 0), 6.8, 0.9, 1.95, 3.6, piece="west/windingdoor", turn=0.0, reveal=0.25, hinge=-1, bar=1.1)
    for k in range(3): g.cut(block(-4.35 + 0.27 * k, -3.2, 6.8 - 0.2167 * (k + 1), 7.4, -4.05, -3.05), "opening", "west/windingdoor")
    doorway(g, -3.9, -3.55, (1, 0), DECK, 0.9, 1.95, 3.7, piece="west/deckdoor")
    doorway(g, -7.55, -2.2, (0, 1), top + 0.2, 0.9, 1.9, 1.5, piece="west/topdoor", reveal=0.25)
    end = beside(g, -1)
    doorway(g, -9.55, -0.4, (-1, 0), end, 0.95, 2.0, 1.9, piece="west/walkdoor")
    g.cut(block(-12, -9.4, end, end + 2.4, -0.95, 0.15), "opening", "west/walkdoor", "rest")
    steps_, path, level, _ = spiral(g, -7.9, -4.05, [(0.45, 0.12, 0.98), (0.7, 6.8, 0.68), (0.7, DECK, 0.68), (0.7, LOOK, 0.68), (1.2, top + 0.2, 0.5)], radius=1.02, piece="west/stair")
    for a, y in ((4.7, 2.2), (4.3, 5.2), (3.35, 8.6), (2.95, 11.9), (4.9, 14.9), (3.6, 17.6)):
        f = (math.cos(a), math.sin(a))
        y = level(a, y - 1.1) + 1.1
        for m in arrow(-7.9 + 1.78 * f[0], y, -4.05 + 1.78 * f[1], f, high=0.7, deep=1.0, broad=0.72, lip=0.34): g.cut(m, "opening", "west/stairslit", "built")
        g.place("slit", f"Crown gate stair {y:.0f}", -7.9 + 1.78 * f[0], y, -4.05 + 1.78 * f[1], f, (0.07, 0.7))
    g.place("stair", "Crown gate stair", -6.95, 0.12, -4.05, (1, 0), (0.85, 1.95))
    g.way("stair", [(-3.6, 0.12, -4.08, 0.9, 2.0)] + path + [(-7.55, top + 0.2, -2.5, 0.8, 1.9), (-7.55, top, -1.5, 0.8, 1.9)])
    return steps_, top


def west_top(g, steps_, top):
    s, d, r, back = -6.6, 0.65, 2.95, -5.6
    for m, y in steps_: g.add(m, dict(side="dressed", top="step", bottom="dressed"), "west/stair")
    cone = lambda a, b, y0, y1: hull([(-7.9 + q * math.cos(t), y, -4.05 + q * math.sin(t)) for q, y in ((a, y0), (b, y1)) for t in np.linspace(0, 2 * math.pi, 25)[:-1]])
    g.add(cone(1.86, 1.86, top + 2.85, top + 3.05), "dressed", "west/turret/cap")
    for k in range(9): g.add(cone(1.92 * (1 - k / 9.4) + 0.03, max(0.12, 1.92 * (1 - (k + 1.1) / 9.4)), top + 3.04 + 0.21 * k, top + 3.04 + 0.21 * (k + 1.05)), "roof", "west/turret/cap")
    path = ringpath(s, d, r + 0.03, back)
    parapet(g, path[:-1], top, "west/top", thick=0.5, merlon=1.05, gap=0.68, start=0.5, tall=(4,), pierce=0.8, loops=1.0, low=0.95, sills=(0.97, 1.08))
    g.add(block(-6.0, -3.7, top - 0.1, top + 1.0, back, back + 0.5), MASONRY, "west/top")
    for a, y in ((0.35, top - 0.12), (-1.1, top - 0.12)):
        f = (math.sin(a), math.cos(a))
        spout(g, s + r * f[0], y, d + r * f[1], f, thick=0.6)
    for floor, wide in ((3.5, 1.6), (6.8, 1.72), (DECK, 1.72), (LOOK, 1.72)):
        hole = [block(s + 0.35, s + 1.25, floor - 1, floor + 1, -1.3, -0.3)] if floor == 3.5 else []
        beams(g, s - wide, s + wide, (-1.45, -0.15, 0.55, 1.2), floor - 0.075, f"west/beam{floor:.0f}", wide=0.2, high=0.25, holes=hole)
        boards(g, s - wide, s + wide, -1.75, d - 0.2 + wide, floor, f"west/floor{floor:.0f}", holes=hole)
        if hole: ladder(g, s + 0.8, -1.22, 0.12, floor, (0, 1), lean=0.8, piece="west/ladder")
    g.add(hull([(q, y, p) for q in (-8.1, -7.0) for y, p in ((top - 0.05, -2.3), (top - 0.05, -1.86), (top + 0.2, -2.3), (top + 0.2, -1.86))]), dict(side="dressed", top="step"), "west/topstep")
    g.add(dee(s, d - 0.2, 1.95, -1.95, top - 0.46, top - 0.02), "paving", "west/ceiling")
    bench(g, s - 1.55, s - 1.15, -1.6, 0.3, 0.12, "west/bench")


def east(g):
    s, d, r, back = 6.6, 0.45, 2.78, -5.4
    foot, top, face = g.foot(s - 3.6, s + 3.7, back, d + 3.8), LOW, d + r
    wide = lambda y0, y1, a, b: hull([(q, y, e) for y, o in ((y0, a), (y1, b)) for q in (s - r, s + r + o) for e in (back - 0.2 * o, face + o)])
    g.add(wide(foot, -1.9, 1.06, 0.92), piece="east/base")
    g.add(wide(-1.92, 0.7, 0.92, 0.3), piece="east/base")
    g.add(wide(0.69, 1.15, 0.3, 0.02), "dressed", "east/base")
    g.add(block(s - r, s + r, 1.05, top, back, face), dict(side="wall_face", top="paving"), "east/shaft")
    for a, b, c, e, y in ((s - r, s - r + 0.95, face - 0.4, face + 0.26, 8.3), (s + r - 0.95, s + r + 0.26, face - 0.95, face + 0.26, 9.6)):
        g.add(block(a, b, foot, y, c, e) + hull([(q, y - 0.01, w) for q in (a, b) for w in (c, e)] + [(q, y + 0.55, w) for q in (max(a, s - r), min(b, s + r)) for w in (c, face)]), dict(side="wall_face", top="dressed"), "east/clasp")
    g.add(block(s - r - 0.0, s + r + 0.1, 5.9, 6.1, back, face + 0.1), "dressed", "east/band")
    g.add(block(s - r - 0.0, s + r + 0.13, top - 0.36, top - 0.14, back, face + 0.13), "dressed", "east/band")
    g.cut(dee(s, d - 0.2, 1.42, -1.6, 0.12, 3.3), "opening", "east/room", "built")
    g.cut(block(s - 1.2, s - 0.35, top - 1.5, top + 0.5, -2.9, -2.0), "opening", "east/hatch", "built")
    g.cut(block(s - 1.25, s + 1.3, 0.12, 3.3, -4.45, -1.55), "opening", "east/room", "built")
    g.cut(dee(s, d - 0.2, 1.52, -4.2, 3.29, 6.2), "opening", "east/room", "built")
    g.cut(dee(s, d - 0.2, 1.58, -4.2, 6.19, top - 0.45), "opening", "east/room", "built")
    for y, name in ((0.12, "guard"), (3.3, "arms"), (6.2, "store"), (9.0, "watch")): g.room(f"east {name}", s, y, -1, 2.9, 5.2, 2.7, 4)
    for y, angles, high in ((1.95, (0.15,), 0.85), (4.15, (-0.65, 0.25), 1.35), (7.1, (-0.45, 0.2), 1.15), (9.95, (-0.22, 0.28), 1.15)):
        for k, a in enumerate(angles):
            f, p = (math.sin(a * 0.5), math.cos(a * 0.5)), 1.75 * a
            for m in embrasure(s + p, y, face, f, {1.95: 0.12, 4.15: 3.3, 7.1: 6.2}.get(y, 9.0), high, 2.05, step=0.4 if y < 3 else 0.1): g.cut(m, "opening", "east/slit", "built")
            g.cut(turned(drum(0, 0, 0.115, -0.3, 0.5, sides=10).rotate((90, 0, 0)), s + p, y + 0.02, face, f), "opening", "east/slit", "built")
            g.place("slit", f"Crown gate east {y:.0f} {k}", s + p, y, face, f, (0.07, high))
    for m in embrasure(3.5, 1.15, 1.8, (-0.94, 0.34), 0.12, 1.2, 2.45, lip=0.5, broad=1.08, step=0.0): g.cut(m, "opening", "east/slit", "built")
    g.place("slit", "Crown gate east passage loop", 3.5, 1.15, 1.8, (-0.94, 0.34), (0.07, 1.2))
    doorway(g, 3.78, -4.02, (-1, 0), 0.12, 0.92, 2.05, 1.75, piece="east/door", hinge=1)
    doorway(g, 3.82, -3.45, (-1, 0), DECK, 0.92, 1.95, 1.4, piece="east/deckdoor", hinge=1)
    window(g, 6.7, back, (0, -1), 4.2, 0.42, 1.0, 1.35, "east/window")
    window(g, 7.3, back, (0, -1), 7.1, 0.42, 1.0, 1.35, "east/window")
    end = beside(g, 1)
    doorway(g, s + r, -0.4, (1, 0), end, 0.95, 2.0, 1.6, piece="east/walkdoor")
    g.cut(block(s + r - 0.1, 12, end, end + 2.4, -0.95, 0.15), "opening", "east/walkdoor", "rest")
    hearth(g, s + 1.3, -3.2, 0.12, (-1, 0), wide=0.95, high=0.95, deep=0.5, flue=None, piece="east/hearth")
    return top


def east_top(g, top):
    s, d, r, back = 6.6, 0.45, 2.78, -5.4
    for floor, wide, hatch, low in ((3.3, 1.52, -3.5, 0.12), (6.2, 1.58, -2.0, 3.3), (9.0, 1.58, -3.5, 6.2)):
        hole = block(s + 0.35, s + 1.25, floor - 1, floor + 1, hatch - 0.5, hatch + 0.5)
        beams(g, s - wide, s + wide, (-4.1, -2.75, -1.25, -0.3, 0.55, 1.3), floor - 0.075, f"east/beam{floor:.0f}", wide=0.2, high=0.25, holes=[hole])
        boards(g, s - wide, s + wide, -4.45, d - 0.2 + wide, floor, f"east/floor{floor:.0f}", holes=[hole])
        ladder(g, s + 0.8, hatch - 0.42, low, floor, (0, 1), lean=0.8, piece=f"east/ladder{floor:.0f}")
    hole = block(s - 1.2, s - 0.35, top - 1.5, top + 0.5, -2.9, -2.0)
    g.add(dee(s, d - 0.2, 1.8, -4.4, top - 0.46, top - 0.02) - hole, "paving", "east/ceiling")
    ladder(g, s - 0.78, -2.9, 9.0, top, (0, 1), lean=0.8, piece="east/ladderdeck")
    path = [(s + r + 0.02, back), (s + r + 0.02, d + r + 0.02), (s - r - 0.02, d + r + 0.02), (s - r - 0.02, back)]
    parapet(g, path, top, "east/top", thick=0.54, merlon=1.12, gap=0.66, start=0.3, gone=(5,), pierce=0.8, loops=1.0, low=0.95, sills=(0.97, 1.08))
    g.add(block(s - r, s + r, top - 0.1, top + 1.0, back, back + 0.5), MASONRY, "east/top")
    for q, e, f in ((s - 0.9, d + r, (0, 1)), (s + r, d + 0.9, (1, 0))): spout(g, q, top - 0.12, e, f, thick=0.6)
    chimney(g, s + 2.05, -3.2, 0.9, top + 1.75, wide=0.8, deep=0.85, flue=0.3, piece="east/chimney", style="rim")
    for k in range(5): g.add(block(4.9, 4.98 + 0.25 * (5 - k), 8.95, 9.0 + 0.2 * (k + 1), -3.9, -3.02), dict(side="wall_face", top="step"), "east/steps")
    g.place("stair", "Crown gate east steps", 6.25, 9.0, -3.45, (1, 0), (0.88, 1.25))


def middle(g):
    foot = g.foot(-4, 4, -7.5, 3)
    g.add(block(-4.4, 4.85, foot, DECK, -7.35, 2.4), WALKED, "body")
    g.add(block(4.75, 5.35, foot, DECK, -7.35, -5.2), WALKED, "body")
    out = opening(7.0, 4.6, 1.75, sink=0.6)
    throat = opening(7.0, 4.95, 1.75, sink=0.6)
    vault = opening(7.56, 5.75, 0.65, sink=0.6)
    g.cut(tunnel(out, 1.5, 3.2), "opening", "outer")
    g.cut(chamfer(out, 2.4, 0.12), "opening", "outer")
    g.cut(tunnel(throat, 0.16, 1.55), "opening", "throat", "built")
    g.cut(block(-3.74, 3.74, -0.6, 9.6, 0.705, 0.965), "opening", "groove", "built")
    for a, b in ((-2.4, -1.72), (-1.4, 1.42), (1.75, 2.42)): g.cut(block(a, b, 4.2, FLOOR + 0.2, 1.16, 1.48), "opening", "chase")
    lean = lambda m: m.transform(np.array([[1, 0, -TURN / 2.87, -TURN * 1.98 / 2.87], [0, 1, 0, 0], [0, 0, 1, 0]], float))
    g.cut(tunnel(vault, -1.99, 0.17), "opening", "passage", "built")
    g.cut(lean(tunnel(vault, -4.87, -1.97)), "opening", "passage", "built")
    g.cut(block(-3.94, 3.94, -0.6, 5.07, -1.98, 0.165), "opening", "recess")
    h = g.aside(TURN)
    h.cut(tunnel(out, -5.5, -4.85), "opening", "inner")
    h.cut(tunnel(opening(7.88, 5.4, 0.62, sink=0.6), -6.5, -5.45), "opening", "rear")
    h.cut(tunnel(opening(7.88, 6.5, 1.65, sink=0.6), -8.0, -6.45), "opening", "rear")
    h.cut(chamfer(opening(7.88, 6.5, 1.65, sink=0.6), -7.35, 0.12, sign=-1), "opening", "rear")
    g.cut(block(-3.45, 3.45, FLOOR, DECK - 0.35, -6.2, 1.78), "opening", "chamber", "built")
    for word, stops, line in (("west", ((-3.40, -3.72, FLOOR), (-3.72, -4.14, FLOOR + 0.217), (-4.14, -4.56, FLOOR + 0.433), (-4.56, -5.3, 6.8)), ((-5.3, 0.72), (-3.95, 1.45))), ("east", ((3.40, 4.3, FLOOR), (4.3, 5.3, 6.2)), ((3.95, 1.45), (5.3, 0.72)))):
        mid = lambda q: float(np.interp(q, [v[0] for v in line], [v[1] for v in line]))
        for a, b, y in stops:
            e = 0.002 if b > a else -0.002
            spots = [a - e] + [v[0] for v in line if min(a, b) < v[0] < max(a, b)] + [b + e]
            for u, v in zip(spots, spots[1:]): g.cut(hull([(q, h, mid(q) + t) for q in (u, v) for h in (y, y + 2.2) for t in (-0.36, 0.58)]), "opening", f"chamber/way/{word}", "built")
        g.w.door(f"Crown gate way to front loops {word}", g.point(stops[0][0] * 1.02, FLOOR, 1.55), tuple(g.right * (1 if word == "west" else -1)), (0.93, 1.95), 0)
    g.room("winding room", 0, FLOOR, -2.4, 6.9, 7.6, 3.5, 6)
    for d in (-1.0, -2.2, -3.4):
        for s in (-2.3, -0.78, 0.8, 2.25): murder(g, s + 0.05 * math.sin(9 * s + d), d, 5.1, FLOOR)
    for s in (-2.2, 0.05, 2.2):
        for m in embrasure(s, FLOOR + 1.0, 2.4, (0, 1), FLOOR, 1.25, 0.72, lip=0.32, broad=0.9, step=0.0): g.cut(m, "opening", "chamber/slit", "built")
        g.place("slit", f"Crown gate chamber {s:.0f}", s, FLOOR + 1.0, 2.4, (0, 1), (0.07, 1.25))
    for s in (-1.0, 1.55): window(g, s, -7.35, (0, -1), FLOOR + 1.0, 1.1, 1.6, 1.2, "chamber/window", splay=0.3, form="two")
    socket(g, 7.0, 1.75, -0.16, short=1.75, long=1.95, size=0.27)
    socket(g, 7.0, 3.1, -0.16, short=0.5, long=0.5, size=0.2, piece="barhole/upper")
    socket(h, 7.0, 1.7, -5.76, short=0.6, long=0.6, size=0.25, piece="barhole/inner")
    hearth(g, -2.75, -6.2, FLOOR, (0, 1), wide=0.95, high=0.95, deep=0.5, flue=DECK - FLOOR + 0.2, piece="chamber/hearth")
    for s in (-1.85, 2.0): g.cut(hull([(s + a, y, d) for a, y, d in [(e * 0.2, FLOOR + 0.02, q) for e in (-1, 1) for q in (0.05, 0.35)] + [(e * 0.09, 4.7, q) for e in (-1, 1) for q in (1.30, 1.44)]]), "opening", "chamber/squint", "built")
    putlogs(g, front(2.4), (-4.0, 3.2), (5.4, 6.7), piece="putlog", avoid=[(-4.3, 4.3, 0, 5.1), (-2.4, -2.0, 7.0, 8.5), (-0.2, 0.3, 7.0, 8.5), (2.0, 2.4, 7.0, 8.5)])
    putlogs(g, front(-7.35, -1), (-4.2, 5.2), (7.0, 8.3, 9.5), piece="putlog/rear", avoid=[(-3.6, 4.7, 0, 6.5), (-1.6, -0.4, 7.0, 8.9), (0.95, 2.15, 7.0, 8.9)])
    return out, vault


def middle_fit(g, out, vault):
    g.add(hood(out, 2.4, 0.5, 0.17, 0.14, foot=3.0), "dressed", "hood")
    for k, d in enumerate((-0.42, -1.6, -2.8, -4.05)):
        q = g.aside(BEND(d))
        q.add(rib(vault, d, wide=0.36, deep=0.24, above=5.3), "dressed", f"rib/{k}")
        for side in (-1, 1):
            prof = [(4.1, 5.08), (3.72, 5.08), (3.5, 5.13), (3.3, 5.22), (3.2, 5.32), (4.1, 5.32)]
            prof = [(side * a, b) for a, b in prof]
            q.add(tunnel(prof if side < 0 else prof[::-1], d - 0.21, d + 0.21), "dressed", f"rib/{k}")
    g.add(cartway(g, "floor", -4.3, 4.3, -7.75, 3.5, ROAD, -1.7, second=0.5, bend=BEND, dip=0.13, worn=0.012), dict(side="paving", top="paving"), "floor")
    low = g.foot(-4, 4, 3.4, 10.4, 2.5)
    clearway(g, -3.45, 3.45, -1.0, 3.4, ROAD)
    clearway(g, -3.9, 4.4, -7.75, -0.9, ROAD, high=3.5)
    clearway(g, -4.1, 4.1, 3.35, 9.76, ROAD)
    channel(g, [(3.6, -7.8), (3.6, -4.9), (3.18, -2.0), (3.18, 3.0), (3.3, 9.8)], ROAD)
    g.add(cartway(g, "causeway", -3.75, 3.9, 3.3, 9.76, ROAD, low, second=0.55), dict(side="wall_face", top="paving"), "causeway")
    for side in (-1, 1):
        g.add(block(-4.15 if side < 0 else 3.85, -3.7 if side < 0 else 4.32, low, ROAD(9.76) - 0.25, 3.0, 9.76), piece="causeway")
        kerbs(g, side * (3.62 if side < 0 else 3.78), 3.9, 9.5, ROAD, low, side, high=0.8, wide=0.46, gone=0.0)
        for d, c in ((2.55, 3.61), (-7.86, 4.05)):
            if d > 0 or side > 0: bumper(g, side * c + BEND(d), d, y=ROAD(d), size=0.25, high=0.7, style="block")
    beams(g, -3.45, 3.45, (-5.5, -4.2, -2.9, -1.7, -0.35, 0.2, 1.24), DECK - 0.34, "chamber/beam", wide=0.3, high=0.36, corbel=True)
    machicolation(g, -3.75, 3.86, 2.4, DECK, "machicolation", reach=0.95)
    for out, lift in ((0.4, 0.0), (0.68, 0.34), (0.95, 0.68)):
        prof = [(1.95, DECK - 1.05 + lift), (1.95, DECK - 0.69 + lift), (2.4 + out, DECK - 0.69 + lift), (2.4 + out, DECK - 0.88 + lift)] + [(2.23 + out + 0.17 * math.cos(t), DECK - 0.88 + lift - 0.17 * math.sin(t)) for t in (0.5, 1.05, 1.57)]
        g.add(across(prof, -5.2, -3.74), "dressed", "machicolation/corbel/end")
    g.add(block(-5.2, -3.74, DECK - 0.4, DECK + 0.01, 1.95, 3.38), "dressed", "machicolation/corbel/end")
    g.add(block(-4.75, -3.70, DECK - 0.05, DECK + 0.97, 0.8, 2.9), MASONRY, "breast")
    parapet(g, [(3.86, 3.35), (-5.7, 3.35)], DECK, "breast", thick=0.5, merlon=1.02, gap=0.66, start=0.0, end=0.85, pierce=0.8, loops=1.0, low=0.95, sills=(0.97, 1.08))
    for a, b in ((-4.4, 4.4),): g.add(block(a, b + 0.95, DECK - 0.1, DECK + 0.97, -7.35, -6.88), MASONRY, "rear/wall")
    chimney(g, -2.75, -6.6, DECK - 1.0, DECK + 2.3, wide=0.85, deep=0.8, flue=0.28, piece="chamber/chimney")
    for a, b in ((-4.4, -3.94), (4.88, 5.35)): g.add(block(a, b, DECK - 0.1, DECK + 0.97, -7.0, -5.3), MASONRY, "rear/wall")
    for s in (-1.3, 2.7): spout(g, s, DECK - 0.1, -7.35, (0, -1), thick=0.5)
    windlass(g, -2.9, 2.9, FLOOR, -0.95, high=1.35)
    for d0, d1 in ((0.55, 0.655), (1.015, 1.12)):
        g.add(block(-3.52, 3.52, FLOOR - 0.25, FLOOR + 0.76, d0, d1), WOOD, "chamber/curb")
    lifted = 4.6
    leaves(g, 7.0, inset(opening(7.0, 4.95, 1.75, sink=0.02), -0.06), 0.13, wicket=(0.95, 0, 0.6, 1.3), folds=1.67, floor=0.095)
    leaves(g.aside(TURN), 7.0, inset(opening(7.0, 4.6, 1.75, sink=0.02), -0.06), -5.49, turn=math.pi / 2, name="inner", folds=1.67, floor=0.255)
    bar(g, 7.0, 1.75, -0.16, reach=0.5)
    for k, s in enumerate((-3.72, -4.08)): own(g, f"inner/bar/{k}", hull([(s + a, y, d + b) for y, d in ((0.24 + 0.1 * k, -7.62), (4.1, -7.47)) for a in (-0.11, 0.11) for b in (-0.11, 0.11)]), WOOD)
    grille(g, 7.42, 4.8, 0.80, raised=lifted)
    for s in (-1.5, 1.5): rope(g, [(s, FLOOR + 1.5, -0.95), (s, 9.5, 0.62), (s, 9.5, 0.9), (s, lifted + 4.35, 0.9)], f"{s:.0f}")
    for k, (a, b) in enumerate(((-2.4, -1.72), (-1.4, 1.42), (1.75, 2.42))):
        g.place("hole", f"Crown gate front drop {k}", (a + b) / 2, FLOOR, 1.32, (0, 1), (b - a, 0.32))
        n = 2 if b - a < 2 else 4
        for j, (u, v) in enumerate(zip(np.linspace(a - 0.04, b + 0.04, n + 1), np.linspace(a - 0.04, b + 0.04, n + 1)[1:])): own(g, f"lid/{k}/{j}", block(u + 0.006, v - 0.006, FLOOR + 0.006, FLOOR + 0.066, 1.135, 1.535), WOOD)
    g.place("gate", "Crown gate", 0, 0, 2.4, (0, 1), (7.0, 4.6))
    g.place("portcullis", "Crown gate portcullis", 0, 0, 0.83, (0, 1), (7.0, 4.8))
    g.place("walk", "Crown gate deck", 0, DECK, -2.4, (0, 1), (8.0, 9.0))
    g.way("passage", [(0, ROAD(9.8), 9.8, 6.5, 5), (0, ROAD(3.4), 3.4, 7, 4.6), (0, 0, 0, 7, 4.6), (0, 0.05, -2, 7, 4.6), (TURN, 0.21, -5.2, 7, 4.4), (TURN, 0.21, -8.4, 7, 5)])


def build(w):
    g = Gate(w, 1)
    a = west(g)
    b = east(g)
    c = middle(g)
    g.then()
    west_top(g, *a)
    east_top(g, b)
    middle_fit(g, *c)
    g.done()

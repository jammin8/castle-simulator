from gateparts import *
from gatehouse.decks import boulder, post, pole

FACE, REAR, UP, HALL, TOP = 2.3, -3.4, 5.16, 10.7, 13.8
NEAR, FAR = 8.6, 12.6
DROPS = (-1.85, -0.15, 1.55)
ROAD = fall((-6, 0.14), (-3.4, 0.09), (-2.3, 0.04), (0.5, 0.02), (5.6, 0.02), (13.6, 0.02 - 0.0382 * 8), (17, -0.46), (20, -0.66), (22.6, -0.87))
LEAN = lambda m: m.transform(np.array([[1, 0, 0, 0], [0, 1, -0.0382, 0.02 + 0.0382 * 5.6], [0, 0, 1, 0]], float))


def shell(g, W, foot):
    g.add(taper((-5.65, 5.65, REAR - 0.2, FACE + 1.55), (-5.25, 5.25, REAR - 0.05, FACE + 0.95), foot, 0.7), piece="base")
    g.add(block(-5.0, 5.0, 0.6, TOP, REAR, FACE), WALKED, "tower")
    great = opening(5.6, 10.0, 2.8, sink=1.0)
    front_ = block(-5.0, 5.0, 0.6, HALL + 0.02, 1.0, FACE + 0.85) - tunnel(great, FACE, FACE + 3)
    g.add(front_, dict(side="wall_face", top="dressed", bottom="dressed"), "pier")
    g.add(across([(FACE - 0.1, HALL), (FACE + 0.85, HALL), (FACE + 0.02, HALL + 0.75), (FACE - 0.1, HALL + 0.75)], -5.0, 5.0), "dressed", "pier/weather")
    g.cut(block(-2.75, 2.75, 6.0, HALL + 0.3, FACE - 0.02, FACE + 0.42), "opening", "slot")
    g.cut(block(-2.75, 2.75, HALL + 0.0, HALL + 1.0, FACE - 0.3, FACE + 0.42), "opening", "slot")
    g.add(block(3.42, 4.62, TOP - 0.3, TOP + 2.2, -2.6, -1.5), dict(side="wall_face", top="dressed"), "turret/porch")
    turret = [(4.55 + 1.55 * math.cos(a), -3.05 + 1.55 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 9)[:-1] + math.pi / 8]
    g.add(prism(turret, foot, TOP + 2.35), dict(side="wall_face", top="wall_top"), "turret")
    collar = lambda q, y0, y1: prism([(4.55 + q * math.cos(a), -3.05 + q * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 9)[:-1] + math.pi / 8], y0, y1)
    for y in (HALL + 0.05, TOP + 0.45): g.add(collar(1.62, y, y + 0.17), "dressed", "turret/band")
    out = opening(5.0, 3.8, 2.5, sink=0.8)
    throat = opening(5.0, 4.1, 2.5, sink=0.8)
    vault = opening(5.6, 4.85, 0.5, sink=0.8)
    g.cut(tunnel(out, 1.3, 5.0), "opening", "outer")
    g.cut(chamfer(out, FACE, 0.12), "opening", "outer")
    g.cut(tunnel(throat, 0.33, 1.35), "opening", "throat", "built")
    g.cut(block(-2.74, 2.74, -0.8, 8.0, 0.73, 1.05), "opening", "groove", "built")
    g.cut(tunnel(vault, -2.53, 0.34), "opening", "passage", "built")
    g.cut(tunnel(out, -2.75, -2.5), "opening", "inner")
    g.cut(tunnel(opening(5.8, 5.5, 1.5, sink=0.8), -5.0, -2.7), "opening", "rear")
    g.cut(chamfer(opening(5.8, 5.5, 1.5, sink=0.8), REAR, 0.12, sign=-1), "opening", "rear")
    g.cut(block(-3.3, 3.0, UP, W - 0.33, -2.0, 1.12), "opening", "chamber", "built")
    g.cut(block(-3.35, 3.0, W, HALL - 0.35, -2.05, 1.12), "opening", "watch", "built")
    g.cut(block(-3.5, 3.05, HALL, TOP - 0.4, -2.1, 1.35), "opening", "loft", "built")
    for y, name, high in ((UP, "murder room", 2.0), (W, "winding room", 2.7), (HALL, "loft", 2.7)): g.room(name, 0.9 if y == UP else 0, y, -0.4, 6.3, 3.1, high, 5)
    for s in (-1.75, 0.05, 1.8): murder(g, s, -0.55 + 0.1 * s, 4.3, UP, size=0.34)
    for s, y in ((-3.75, 1.35), (3.8, 1.3), (-3.8, 6.2), (3.85, 6.1)):
        side = -1 if s < 0 else 1
        if abs(s) > 3 and y < 3: continue
        for m in embrasure(s, y, FACE + 0.85, (0, 1), UP, 0.92, 2.55, lip=0.5, broad=0.86, step=0.0): g.cut(m, "opening", "slit", "built")
        g.cut(hull([(s + a, y + b, 1.75) for a in (-0.25, 0.25) for b in (0, 1.3)] + [(side * 2.9 + a, y + b, 0.9) for a in (-0.2, 0.2) for b in (0, 1.3)]), "opening", "slit", "built")
        g.place("slit", f"Pass gate {s:.0f} {y:.0f}", s, y, FACE + 0.85, (0, 1), (0.07, 0.92))
    for s in (-1.55, 1.5):
        for m in embrasure(s, W + 0.75, FACE, (0, 1), W, 1.0, 1.3, lip=0.45, broad=0.84, step=0.0): g.cut(m, "opening", "slit", "built")
        g.place("slit", f"Pass gate watch {s:.0f}", s, W + 0.75, FACE, (0, 1), (0.07, 1.0))
    for k, s in enumerate(DROPS): doorway(g, s, FACE, (0, 1), HALL, 0.9, 1.9, 1.1, piece=f"slotdoor/{k}", scope="own", reveal=0.25, turn=0.0, listed="drop", name=f"Pass gate drop slot door {k}")
    g.cut(block(2.9, 3.52, HALL, HALL + 2.1, 0.6, 1.4), "opening", "slit", "built")
    for s in (-3.2, 3.2):
        for m in embrasure(s, HALL + 0.95, FACE, (0, 1), HALL, 1.1, 1.4, broad=0.7, step=0.0): g.cut(m, "opening", "slit", "built")
        g.place("slit", f"Pass gate loft {s:.0f}", s, HALL + 0.95, FACE, (0, 1), (0.07, 1.1))
    for y, wide in ((W + 1.0, 0.45), (HALL + 0.9, 0.6)): window(g, -1.2, REAR, (0, -1), y, wide, 1.05, 1.42, "window")
    window(g, -5.0, -0.5, (-1, 0), HALL + 0.9, 0.42, 1.0, 1.55, "window")
    for s, face, k in ((5.0, (1, 0), -1), (-5.0, (-1, 0), 1)):
        end = beside(g, k)
        doorway(g, s, -0.55, face, end, 0.9, 2.0, 1.75 if s < 0 else 2.05, piece=f"walkdoor/{k}", hinge=1 if s > 0 else -1, bar=1)
        a, b = (2.4, 4.35) if s > 0 else (-4.35, -3.3)
        g.cut(block(a - 0.05, b, W - 0.05, W + 2.05, -1.0 if s > 0 else -1.05, -0.06), "opening", f"walkdoor/{k}", "built")
    hearth(g, 0.75, -2.05, W, (0, 1), wide=0.85, high=0.9, deep=0.45, flue=TOP - W, piece="hearth")
    for s in (-1.1, 1.2): g.cut(hull([(s + a, y, d) for a, y, d in [(e * 0.17, W + 0.02, q) for e in (-1, 1) for q in (0.42, 0.57)] + [(e * 0.08, 4.0, q) for e in (-1, 1) for q in (1.12, 1.26)]]), "opening", "squint", "built")
    putlogs(g, front(FACE + 0.85), (-4.9, -2.9), (1.35, 2.7, 4.0, 5.3, 7.95, 9.25), avoid=[(-3.9, -3.6, 1.6, 2.35), (-3.9, -3.7, 6.2, 7.4)])
    putlogs(g, front(FACE + 0.85), (2.9, 4.9), (1.35, 2.7, 4.0, 5.3, 7.95, 9.25), avoid=[(3.6, 3.9, 1.6, 2.35), (3.75, 3.95, 6.1, 7.3)], piece="putlog/2")
    putlogs(g, front(REAR, -1), (-4.8, 3.0), (6.0, 7.3, 8.6, 9.9, 11.2, 12.5), avoid=[(-2.9, 2.9, 0, 5.5), (-1.45, -0.95, 8.6, 9.7), (-1.55, -0.85, 11.6, 12.65)], piece="putlog/rear")
    doorway(g, 4.55, -4.48, (0, -1), 0.15, 0.9, 1.95, 1.2, piece="turret/door", scope="own")
    stair, path, level, _ = spiral(g, 4.55, -3.05, [(4.71, 0.15, 0.48), (1.8, UP, 0.45), (1.8, W, 0.45), (1.85, HALL, 0.45), (2.2, TOP, 0.48)], radius=1.0, post=0.10, piece="turret/stair")
    doorway(g, 3.0, -1.6, (-1, 0), UP, 0.9, 2.0, 1.45, piece="chamberdoor", scope="own", reveal=0.2, bar=0)
    g.cut(block(3.9, 4.75, UP, UP + 2.05, -2.6, -1.18), "opening", "chamberdoor", "built")
    g.cut(block(3.9, 4.75, W, W + 2.0, -2.6, -1.16), "opening", "watchdoor", "built")
    doorway(g, 3.0, -1.6, (-1, 0), W, 0.92, 1.95, 1.0, piece="watchdoor", scope="own", reveal=0.2, turn=0.0)
    for y, a in ((2.9, 0.0), (5.6, -0.25), (8.3, -0.5), (11.2, 0.0), (13.9, -0.25)):
        f = (math.cos(a * math.pi), math.sin(a * math.pi))
        y = level(a * math.pi, y - 1.1) + 1.1
        at = (4.55 + 1.432 * f[0], -3.05 + 1.432 * f[1])
        for m in arrow(at[0], y, at[1], f, high=0.7, deep=0.75, broad=0.46, lip=0.28): g.cut(m, "opening", "turret/slit", "built")
        g.place("slit", f"Pass gate stair {y:.0f}", at[0], y, at[1], f, (0.07, 0.7))
    doorway(g, 4.0, -1.5, (0, 1), TOP, 0.92, 1.95, 1.15, piece="turret/topdoor", scope="own", reveal=0.2)
    g.cut(block(3.6, 4.8, HALL, HALL + 1.95, -2.7, -1.2), "opening", "loftdoor", "built")
    g.cut(block(2.9, 4.4, HALL, HALL + 1.95, -2.1, -1.2), "opening", "loftdoor", "built")
    g.place("door", "Pass gate loft door", 3.2, HALL, -1.7, (-1, 0), (0.75, 1.9))
    socket(g, 5.0, 1.45, 0.05, short=0.5, long=0.5, size=0.26)
    for side in (-1, 1):
        room = lambda a, b, y0, y1, d0, d1: block(min(side * a, side * b), max(side * a, side * b), y0, y1, d0, d1)
        g.cut(room(3.3, 4.35, 0.1, 2.15, -1.45, 1.45), "opening", "casemate", "built")
        g.cut(room(2.7, 3.4, 0.1, 2.05, -1.45, -0.55), "opening", "casemate", "built")
        f = (-0.17 * side, 1.0)
        for m in embrasure(side * 3.75, 1.35, FACE + 0.85, f, 0.1, 0.75, 1.8, lip=0.5, broad=0.84, step=0.0): g.cut(m, "opening", "casemate/slit", "built")
        g.place("slit", f"Pass gate deck loop {side}", side * 3.75, 1.35, FACE + 0.85, f, (0.07, 0.75))
        g.place("niche", f"Pass gate casemate {side}", side * 3.82, 0.1, 0.0, (-side, 0), (2.9, 2.05))
    socket(g, 5.6, 1.5, -3.08, short=0.4, long=0.4, size=0.24, piece="barhole/inner")
    g.place("stair", "Pass gate stair", 4.55, 0.15, -4.4, (0, -1), (0.8, 1.95))
    g.way("stair", [(4.55, 0.15, -5.0, 0.9, 1.95)] + path + [(4.0, TOP, -2.2, 0.8, 1.9), (4.0, TOP, -0.9, 0.8, 2.0)])
    return stair


def fit(g, W, foot, stair):
    r = g.w.rng("pass fit")
    for m, y in stair: g.add(m, dict(side="dressed", top="step", bottom="dressed"), "turret/stair")
    g.add(cartway(g, "floor", -3.0, 3.0, -4.2, 3.2, ROAD, -1.7, gauge=1.4, deep=0.05, dip=0.13), dict(side="paving", top="paving"), "floor")
    for s, k in ((1, -1), (-1, 1)):
        end = beside(g, k)
        n = max(1, int(round((W - end) / 0.2)))
        g.place("stair", f"Pass gate walk stair {k}", s * 4.3, end, -0.55, (-s, 0), (0.94, W - end))
        for j in range(n):
            b = 2.9 if s > 0 else -3.2
            a = b + (4.35 - abs(b)) * (1 - j / n) * (1 if s > 0 else -1)
            g.add(block(min(a, b), max(a, b), end - 0.5, end + (W - end) * (j + 1) / n, -1.02, -0.08), dict(side="wall_face", top="step", bottom="dressed"), f"walkdoor/{k}/steps")
    chimney(g, 0.75, -2.95, TOP - 0.5, TOP + 2.3, wide=0.8, deep=0.8, flue=0.26, piece="chimney", style="open")
    clearway(g, -2.75, 2.75, -4.2, 3.9, ROAD, high=3.0)
    channel(g, [(2.2, -4.3), (2.2, 3.62)], ROAD)
    g.cut(block(2.08, 2.75, ROAD(3.6) - 0.16, ROAD(3.6) + 0.06, 3.47, 3.73), "opening", "drain")
    spout(g, 2.90, ROAD(3.6) - 0.15, 3.6, (1, 0), thick=0.5, reach=0.65)
    beams(g, -3.3, 3.0, (-1.55, -0.75, 0.05), W - 0.075, "watch/beam", wide=0.26, high=0.26)
    slot = block(-2.74, 2.74, 5, 8.2, 0.73, 1.05)
    boards(g, -3.35, 3.0, -2.05, 0.74, W, "watch/floor", seat=0.12)
    g.add(block(-2.95, 2.95, W - 0.3, W + 0.76, 0.6, 0.74), WOOD, "watch/curb")
    beams(g, -3.35, 3.0, (-1.6, -0.7, 0.2, 1.0), HALL - 0.075, "loft/beam", wide=0.28, high=0.3, corbel=True)
    boards(g, -3.5, 3.05, -2.1, 1.35, HALL, "loft/floor", seat=0.1)
    beams(g, -3.5, 3.05, (-1.6, -0.6, 0.4, 1.1), TOP - 0.4, "roof/beam", wide=0.28, high=0.3)
    windlass(g, -1.9, 1.9, W, -0.62, high=1.25, radius=0.14)
    leaves(g, 5.0, inset(opening(5.0, 4.1, 2.5, sink=0.02), -0.06), 0.31, floor=0.07)
    bar(g, 5.0, 1.45, 0.02, reach=0.4)
    grille(g, 5.4, 4.0, 0.85, raised=3.8)
    for s in (-0.97, 0.97): rope(g, [(s, W + 1.4, -0.62), (s, 9.9, 0.7), (s, 9.9, 0.94), (s, 7.7, 0.94)], f"{s:.0f}")
    leaves(g, 5.0, inset(opening(5.0, 3.8, 2.5, sink=0.02), -0.06), -2.77, turn=math.pi / 2, name="inner", folds=1.18, floor=0.15)
    own(g, "inner/bar/0", hull([(-3.3 + a, y, d + b) for y, d in ((0.19, -3.98), (3.0, -3.52)) for a in (-0.1, 0.1) for b in (-0.1, 0.1)]), WOOD)
    y = max(g.ground(s, d) for s in np.linspace(-6.4, -3.6, 6) for d in (-4.45, -4.15)) + 0.02
    own(g, "inner/bar/1", block(-6.42, -3.56, y, y + 0.2, -4.42, -4.2), WOOD)
    parapet(g, [(2.95, FACE + 0.85), (-2.95, FACE + 0.85)], HALL, "slot/breast", thick=0.43, low=1.0, high=1.9, merlon=1.45, gap=0.72, loops=0)
    for k, s in enumerate(DROPS): g.add(block(s - 0.57, s + 0.57, HALL + 0.95, HALL + 1.07, FACE - 0.16, FACE - 0.05), WOOD, f"slotdoor/{k}/bar")
    path = [(5.0, FACE), (-5.0, FACE)]
    parapet(g, path, TOP, "top/front", thick=0.55, merlon=1.5, gap=0.7, loops=0.6)
    parapet(g, [(-5.0, FACE), (-5.0, REAR)], TOP, "top/east", thick=0.55, merlon=1.4, gap=0.7, start=0.56, end=0.56, loops=0.4)
    parapet(g, [(-5.0, REAR), (3.35, REAR)], TOP, "top/rear", thick=0.5, merlon=1.7, gap=0.7, loops=0, end=0.45)
    parapet(g, [(5.0, -1.95), (5.0, FACE)], TOP, "top/west", thick=0.55, merlon=1.4, gap=0.7, start=0.5, end=0.56, loops=0.4)
    a0, a1, b0, b1, eave, peak = -3.3, 2.95, -1.6, 0.5, TOP + 0.55, TOP + 3.3
    g.add(block(a0, a1, TOP - 0.05, eave, b0, b1), dict(side="wall_face", top="roof"), "roof/wall")
    low = [(a0 - 0.25, eave, b0 - 0.25), (a1 + 0.25, eave, b0 - 0.25), (a1 + 0.25, eave, b1 + 0.25), (a0 - 0.25, eave, b1 + 0.25)]
    c0, c1, m = (a0 + 1.1, peak, (b0 + b1) / 2), (a1 - 1.1, peak, (b0 + b1) / 2), None
    g.add(hull([(x, y - 0.12, z) for x, y, z in low] + low + [c0, c1]), dict(side="roof", top="roof", bottom=WOOD), "roof")
    slates(g, [low[2], low[3]], [c1, c0], "roof/slate/0", rows=11)
    slates(g, [low[0], low[1]], [c0, c1], "roof/slate/1", rows=11)
    slates(g, [low[1], low[2]], [c1, (c1[0] + 0.001, c1[1], c1[2] + 0.02)], "roof/slate/2", rows=11)
    slates(g, [low[3], low[0]], [(c0[0], c0[1], c0[2] + 0.02), c0], "roof/slate/3", rows=11)
    g.add(hull([(x, peak + h, m_) for x in (c0[0] - 0.1, c1[0] + 0.1) for h, m_ in ((-0.14, c0[2] - 0.2), (0.13, c0[2] - 0.07), (0.13, c0[2] + 0.07), (-0.14, c0[2] + 0.2))]), "lead", "roof/ridge")
    cap = TOP + 2.33
    ring = lambda q, y: [(4.55 + q * math.cos(a), y, -3.05 + q * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 9)[:-1] + math.pi / 8]
    g.add(hull(ring(1.66, cap) + ring(1.66, cap + 0.16)), "dressed", "turret/cap")
    for k in range(6): g.add(hull(ring(1.68 * (1 - k / 6.2) + 0.03, cap + 0.15 + 0.26 * k) + ring(max(0.1, 1.68 * (1 - (k + 1.1) / 6.2)), cap + 0.15 + 0.26 * (k + 1.05))), "dressed", "turret/cap")
    for s, d, f in ((-3.4, FACE, (0, 1)), (3.4, FACE, (0, 1)), (-5.0, -1.8, (-1, 0))): spout(g, s, TOP - 0.12, d, f, thick=0.6)
    rows, y = [], 7.6
    for high, b in ((0.34, -4.16), (0.3, -4.42), (0.36, -3.98), (0.31, -4.5), (0.35, -4.2), (0.3, -4.38), (0.33, -3.9)): rows, y = rows + [(y, y + high, -5.03, b)], y + high
    renew(g, rows, FACE + 0.85, "renew/pier")
    for side in (-1, 1): g.add(hull([(side * s, y, d) for s, y in ((2.9, -0.4), (2.43, -0.4), (2.43, 0.1), (2.53, 0.62), (2.9, 1.0)) for d in (FACE - 0.1, 3.2)]), "dressed", "jambfoot")
    crack(g, [(2.0, 4.15), (2.3, 4.9), (2.25, 5.8), (2.55, 6.7)], FACE, deep=0.18)


def bridge(g):
    half, wall = 1.75, 0.45
    edge = half + wall
    clearway(g, -edge, edge, 3.85, 22.6, ROAD)
    low = g.foot(-2.8, 2.8, 6, 17, 2.5)
    near = g.foot(-3.4, 3.4, 3, 9, 2.5)
    inner = lambda d: half + 0.856 * max(0.0, 4.4 - d)
    outer = lambda d: inner(d) + (wall if d > 4.39 else wall * 1.12)
    seat = 0.55
    for name, d0, d1, lip, sign in (("near", 3.0, NEAR, NEAR, 1), ("far", FAR, 22.6, FAR, -1)):
        y0, y1 = ROAD(d0), ROAD(d1)
        base = min(low, near)
        batter = (abs(base) - 1.0) / 12
        if sign > 0: prof = [(d0, base), (lip + batter, base), (lip, -0.95), (lip, ROAD(lip) - 0.56), (lip - seat, ROAD(lip) - 0.56), (lip - seat, -0.35), (d0, -0.35)]
        else: prof = [(lip - batter, base), (d1, base), (d1, y1 - 0.35), (lip + seat, ROAD(lip) - 0.35), (lip + seat, ROAD(lip) - 0.56), (lip, ROAD(lip) - 0.56), (lip, -0.95)]
        g.add(across(prof, -edge, edge), dict(side="wall_face", top="dressed"), f"bridge/{name}")
        for side in (-1, 1): g.add(hull([(side * a, y, d) for y, a in ((base, edge + batter), (-1.2, edge - 0.02)) for d in (d0 if sign > 0 else d1, lip + sign * (batter if y == base else 0))] + [(side * (edge - 0.4), y, d) for y in (base, -1.2) for d in (d0 if sign > 0 else d1, lip + sign * (batter if y == base else 0))]), piece=f"bridge/{name}")
        a, b = (d0, lip - seat) if sign > 0 else (lip + seat, d1)
        if sign > 0:
            for side in (-1, 1):
                g.add(hull([(side * (s + (q if s > 1 else 0)), y, d) for y, q in ((base, batter), (-1.2, 0.0), (-0.3, 0.0)) for s, d in ((1.0, 3.0), (outer(3.0), 3.0), (outer(3.15), 3.15), (edge, 4.45), (1.0, 4.45))]), piece="bridge/near")
                g.add(hull([(side * s, y, d) for s, d in ((1.76, 3.1), (2.88, 3.1), (1.76, 4.44)) for y in (-0.9, ROAD(d) - 0.004)]), dict(side="paving", top="paving"), "bridge/near/deck")
        g.add(cartway(g, f"bridge {name}", -half - 0.05, half + 0.05, a, b, ROAD, ROAD(lip) - 0.75, gauge=1.4, deep=0.05, worn=0.02), dict(side="paving", top="paving"), f"bridge/{name}/deck")
        for side in (-1, 1):
            r = g.w.rng(f"bridge {name} {side}")
            spots = [3.1, 3.75, 4.4, 5.75, 7.2, d1] if sign > 0 else list(np.linspace(d0, d1, 5))
            for k, (p, q) in enumerate(zip(spots, spots[1:])):
                high = 0.92 if not (name == "far" and side > 0 and k == 0) else 0.42
                g.add(hull([(side * x(d), y, d) for d in (p, q + 0.004) for x in (inner, outer) for y in (-1.4, ROAD(d) + high)]), MASONRY, f"bridge/{name}/parapet/{k}")
                if high > 0.5: g.add(hull([(side * x, ROAD(d) + high + h, d) for d in (p + 0.004, q - 0.004) for x, h in ((inner(d) - 0.05, -0.002), (outer(d) + 0.06, -0.002), (inner(d) - 0.05, 0.12), (outer(d) + 0.06, 0.12), ((inner(d) + outer(d)) / 2, 0.17))]), "dressed", f"bridge/{name}/coping/{k}")
    x, y, z = g.point(0, 0, 0)
    q = np.array([[g.right[0], 0, g.out[0], 0], [0, 1, 0, 0], [g.right[1], 0, g.out[1], 0]], float)
    r = g.w.rng("bridge deck")
    a, b = NEAR - seat + 0.03, FAR + seat - 0.03
    hinge = (0, ROAD(a - 0.015), a - 0.015)
    for k, s in enumerate((-1.4, -0.47, 0.46, 1.41)):
        w = 0.15 * r.uniform(0.92, 1.08)
        own(g, f"bridge/beam/{k}", LEAN(block(s - w, s + w, -0.54, -0.082, a, b) + block(s - w + 0.012, s + w - 0.012, -0.095, -0.061, a + 0.02, b - 0.02)), WOOD, hinge)
    n, held, spots = 17, (8.8, 10.3, 12.36), (-0.93, 0.93)
    for k in range(n):
        d0, d1 = a + (b - a) * k / n + 0.008, a + (b - a) * (k + 1) / n - 0.008
        m = block(-half + 0.02 + r.uniform(0, 0.02), half - 0.02 - r.uniform(0, 0.02), -0.055, r.uniform(-0.008, 0.004), d0, d1)
        for e in (-1.36, 1.36): m = m + block(e - 0.03, e + 0.03, 0, 0.13, (d0 + d1) / 2 - 0.03, (d0 + d1) / 2 + 0.03) if k in (2, n - 3) else m
        own(g, f"bridge/plank/{k}", LEAN(cogged(m, (-1.4, 1.41), -0.058, held, spots)), WOOD, hinge)
    for word, side in (("left", 1), ("right", -1)):
        u, v = sorted((side * 1.52, side * 1.68))
        own(g, f"bridge/kerb/{word}", LEAN(block(u, v, 0.006, 0.155, a + 0.08, b - 0.08)), WOOD, hinge)
    high = {(word, j): h + r.uniform(-0.015, 0.015) for word in ("left", "right") for j, h in enumerate((0.55, 0.92))}
    cut = {(word, j, k): (side * (1.805 + (0.052 if (word, j) == ("left", 0) and d > 11.3 else 0)), high[word, j], d + (0.12 * (high[word, j] + 0.545) / 1.56 if (word, k) == ("right", 1) else 0)) for word, side in (("left", 1), ("right", -1)) for j in (0, 1) for k, d in enumerate(held)}
    for k, d in enumerate(held):
        own(g, f"bridge/rail/tie/{k}", LEAN(pinned(block(-1.9, 1.9, -0.65, -0.546, d - 0.07, d + 0.07), d, spots)), WOOD, hinge)
        for word, side in (("left", 1), ("right", -1)):
            bent = (word, k) == ("right", 1)
            own(g, f"bridge/rail/{word}/post/{k}", LEAN(housed(post(r, min(side * 1.735, side * 1.875), max(side * 1.735, side * 1.875), d, -0.545, 1.03 + r.uniform(-0.05, 0.04), lean=side * 0.03 if bent else r.uniform(-0.008, 0.008), tilt=0.12 if bent else 0.0), [cut[word, 0, k], cut[word, 1, k]])), WOOD, hinge)
    for word, side in (("left", 1), ("right", -1)):
        for k in (0, 1): own(g, f"bridge/rail/{word}/bar/{k}", LEAN(tenoned(pole(r, side * 1.805, high[word, k], NEAR + 0.05, FAR - 0.05, splice=11.3 if (word, k) == ("left", 0) else None), [cut[word, k, j] for j in range(3)])), WOOD, hinge)
    banks(g, r, edge, seat, low, near)
    ruin(g, r, low)
    g.place("hinge", "Ditch bridge hinge", *hinge, (0, 1), (3.5, 0.1))
    g.place("bridge", "Ditch bridge", 0, ROAD(10.6), 10.6, (0, 1), (3.5, FAR - NEAR))


def banks(g, r, edge, seat, low, near):
    base = min(low, near)
    batter = (abs(base) - 1.0) / 12
    for lip, sign in ((NEAR, 1), (FAR, -1)):
        top = ROAD(lip) - 0.565
        s = -edge - 0.05
        while s < edge + 0.05:
            e = min(edge + 0.05, s + r.uniform(0.55, 0.98))
            if edge + 0.05 - e < 0.4: e = edge + 0.05
            out, drop, c = r.uniform(0.035, 0.07), r.uniform(0.36, 0.43), r.uniform(0.02, 0.05)
            front_ = lip + sign * out
            g.add(hull([(u, y, d) for u in (s + 0.008, e - 0.008) for y, d in ((top, front_ - sign * c), (top - c, front_), (top - drop + 0.02, front_), (top - drop, front_ - sign * 0.03), (top, lip - sign * seat), (top - drop, lip - sign * seat))]), "dressed", "bridge/string")
            s = e
        for side in (-1, 1):
            n, d, stop = 0, lip - sign * 0.02, 5.2 if sign > 0 else 21.6
            while (stop - d) * -sign > 0.5:
                e = d - sign * r.uniform(0.55, 1.05)
                out, drop = r.uniform(0.03, 0.06), r.uniform(0.33, 0.43)
                if (n := n + 1) % 9 != 5: g.add(hull([(side * u, ROAD(q) - 0.565 - h, q) for q in (min(d, e) + 0.008, max(d, e) - 0.008) for u, h in ((edge - 0.3, 0), (edge + out - 0.03, 0), (edge + out, 0.03), (edge + out, drop), (edge - 0.3, drop))]), "dressed", "bridge/string")
                d = e
            for k in range(7):
                y = r.uniform(base + 0.8, top - 0.7)
                q = max(0.0, (-1.2 - y) / (-1.2 - base)) * batter
                size = r.uniform(0.22, 0.6)
                notch(g, side * (edge + q), y, lip + sign * q, (size * r.uniform(0.6, 1.1), size * 0.75, size * r.uniform(0.6, 1.1)), "bridge/spall", k)
        for k in range(9):
            y, s = r.uniform(base + 0.6, top - 0.8), r.uniform(-1.8, 1.8)
            q = max(0.0, (-1.0 - y) / (-1.0 - base)) * batter
            notch(g, s, y, lip + sign * q, (r.uniform(0.35, 0.75), r.uniform(0.22, 0.32), r.uniform(0.12, 0.24)), "bridge/spall", 20 + k)


def ruin(g, r, low):
    foot = min(low, g.foot(-1.8, 1.8, 9.8, 11.6, 0.8))
    base = max(g.ground(s, 10.6) for s in (-1.2, 0.0, 1.2))
    ring = [(-1.7, 10.0), (-0.6, 9.86), (0.7, 9.9), (1.55, 10.12), (1.66, 11.0), (0.8, 11.42), (-0.7, 11.4), (-1.66, 11.2)]
    g.add(prism(ring, foot, base + 0.1), dict(side="rubble", top="rubble"), "bridge/oldpier")
    high = lambda s, d: base + 0.12 + 2.35 * math.exp(-((s + 0.95) / 1.25) ** 2 - ((d - 10.2) / 0.72) ** 2)
    for i, s in enumerate(np.arange(-1.38, 1.4, 0.31)):
        for d in np.arange(10.32, 11.3, 0.29):
            u, v = s + r.uniform(-0.12, 0.12), d + r.uniform(-0.1, 0.1)
            y, bottom = high(u, v) + r.uniform(-0.12, 0.1), base - 0.1
            while y > bottom:
                h = r.uniform(0.2, 0.36)
                g.add(boulder(r, (u + r.uniform(-0.1, 0.1), y - h / 2, v + r.uniform(-0.09, 0.09)), (r.uniform(0.4, 0.58), h * 1.35, r.uniform(0.38, 0.52))), "rubble", "bridge/oldpier")
                y -= h
    y = base - 0.05
    while y < base + 2.3:
        h = r.uniform(0.2, 0.36)
        for face in (0, 1):
            t, end = (-1.66, 1.55) if face == 0 else (10.42, 11.25)
            while t < end - 0.15:
                e = min(end, t + r.uniform(0.3, 0.95))
                m = (t + e) / 2
                s, d = (m, 10.2) if face == 0 else (-1.42, m)
                if y + h * 0.7 < high(s, d) + 0.05:
                    size = (e - t - 0.015, h * 0.97, r.uniform(0.34, 0.5)) if face == 0 else (r.uniform(0.34, 0.5), h * 0.97, e - t - 0.015)
                    loose = high(s, d) - y < 2.2 * h
                    g.add(boulder(r, (s + r.uniform(-0.02, 0.02), y + h / 2, d + r.uniform(-0.03, 0.02)), size, r.uniform(-0.14, 0.14) if loose else r.uniform(-0.03, 0.03), not loose), "rubble", "bridge/oldpier")
                t = e
        y += h
    for k in range(20):
        s, d = r.uniform(-0.6, 1.7), r.uniform(10.9, 11.5)
        for _ in range(int(r.uniform(2, 15))):
            ds, dd = g.ground(s + 0.3, d) - g.ground(s - 0.3, d), g.ground(s, d + 0.3) - g.ground(s, d - 0.3)
            n = math.hypot(ds, dd)
            if n < 0.06: break
            s, d = s - 0.42 * ds / n + r.uniform(-0.16, 0.16), min(11.95, max(9.2, d - 0.42 * dd / n + r.uniform(-0.16, 0.16)))
        q = r.uniform(0.2, 0.58)
        g.add(boulder(r, (s, g.ground(s, d) + 0.08 * q, d), (q * 1.4, q * 0.8, q)), "cliff", "bridge/oldpier/fallen")


def footing(g):
    r = g.w.rng("bridge footing")
    edge = 2.2
    base = min(g.foot(-2.8, 2.8, 6, 17, 2.5), g.foot(-3.4, 3.4, 3, 9, 2.5))
    lean = (abs(base) - 1.0) / 12 / (abs(base) - 1.0)
    for name, a, lip, sign in (("near", 4.6, NEAR, 1), ("far", 21.6, FAR, -1)):
        out = lambda s, d: max(0.0, -1.0 - g.ground(s, d)) * lean
        spots = []
        for side in (-1, 1):
            d = lip - sign * 0.05
            while sign * (d - a) > 0:
                long = r.uniform(0.5, 0.9); m = d - sign * long / 2
                spots.append((side * edge, m, (side, 0), long)); d -= sign * long
        s = -edge - 0.35
        while s < edge + 0.3:
            long = min(r.uniform(0.5, 0.9), edge + 0.4 - s)
            spots.append((s + long / 2, lip, (0, sign), long)); s += max(long, 0.3)
        for k, (s, d, f, long) in enumerate(spots):
            q = out(s + f[0] * 0.3, d + f[1] * 0.3)
            for n, (reach, up) in enumerate(((0.22, 0.95), (0.44, 0.60), (0.68, 0.28))):
                u, v = s + f[0] * q, d + f[1] * q
                low = min(g.ground(u + f[0] * reach + e * f[1] * long / 2, v + f[1] * reach + e * f[0] * long / 2) for e in (-1, 0, 1))
                top = min(-1.25, 0.3 * math.floor((low + up) / 0.3 + 0.5) + r.uniform(-0.02, 0.02))
                if top < low + 0.08: continue
                h, w = long / 2 - 0.008, reach + r.uniform(-0.03, 0.03)
                ring = [(u + f[0] * x + f[1] * z, v + f[1] * x + f[0] * z) for x, z in ((-0.45, -h), (-0.45, h), (w, -h), (w, h))]
                g.add(hull([(x, y, z) for x, z in ring for y in (low - 0.7, top - 0.04)] + [(x - f[0] * 0.04, top, z - f[1] * 0.04) for x, z in ring]), "dressed", f"bridge/{name}/footing")
            for _ in range(5):
                x, z = r.uniform(0.35, 1.15), r.uniform(-0.6, 0.6) * long
                u, v = s + f[0] * (q + x) + f[1] * z, d + f[1] * (q + x) + f[0] * z
                y = g.ground(u, v)
                if y > -1.3 or max(abs(g.ground(u + 0.3, v) - g.ground(u - 0.3, v)), abs(g.ground(u, v + 0.3) - g.ground(u, v - 0.3))) > 0.42: continue
                e = r.uniform(0.28, 0.66) * (1.25 - 0.45 * x)
                g.add(boulder(r, (u, y + 0.06 * e, v), (e * 1.3, e * 0.95, e)), "cliff", f"bridge/{name}/skirt")


def build(w):
    g = Gate(w, 4)
    W = g.walk
    shoulders(g)
    foot = g.foot(-6, 6.2, -4.7, 4)
    stair = shell(g, W, foot)
    g.then()
    fit(g, W, foot, stair)
    bridge(g)
    footing(g)
    g.place("gate", "Pass gate", 0, 0, FACE, (0, 1), (5.0, 3.8))
    g.place("portcullis", "Pass gate portcullis", 0, 0, 0.88, (0, 1), (5.0, 4.0))
    g.place("walk", "Pass gate top", 0, TOP, 1.6, (0, 1), (9.0, 1.0))
    g.way("passage", [(0, ROAD(18), 18, 3.5, 4), (0, ROAD(10.6), 10.6, 3.5, 4), (0, ROAD(4), 4, 3.5, 4), (0, ROAD(2), 2, 5, 3.8), (0, ROAD(-2.5), -2.5, 5, 3.8), (0, ROAD(-4.6), -4.6, 5.6, 4.0)])
    g.done()

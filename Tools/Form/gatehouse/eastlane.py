from types import SimpleNamespace
from gateparts import *

ARCH = dict(name="East arch", wall=6, leg=6, at=(28, -41.9), width=3.2, height=3.1, sill=17.0, owner="gates")
CLEAR, HIGH, W = 3.0, 3.0, 3.95
FACE, REAR, WEST, EAST = 1.55, -1.05, -6.2, 2.75
LEAF, POCKET = 0.75, 1.77
S0, S1, LAND, FOOT = -4.3, -3.2, 1.727, -4.25


def ready():
    return plan.GATES[7]["at"][1] > -38


def oldgate(w):
    keep = plan.GATES[7]
    plan.GATES[7] = ARCH
    try: g = Gate(w, 7)
    finally: plan.GATES[7] = keep
    g.id, g.name = "arch", "gate/arch"
    g.r = w.rng(g.name)
    return g


def narrow(g, foot, high):
    r = g.w.rng("east arch infill")
    shape = opening(3.2, 3.1, 0.5, sink=0.5)
    d0, d1 = -0.65, 0.58
    for a, b in ((-3.09, 0.0), (0.0, 2.81)): g.add(block(a, b, foot, high, d0, d1), dict(side="wall_face", top="dressed"), "infill")
    g.add(block(1.62, 2.81, foot, high, d1 - 0.1, 0.86), dict(side="wall_face", top="dressed"), "infill")
    g.cut(tunnel(shape, d0 - 0.2, d1 + 0.2), "opening", "infill")
    for d, sign in ((d1, 1), (d0, -1)): g.cut(chamfer(shape, d, 0.06, sign=sign), "opening", "infill")
    for y in (0.5, 1.05, 1.6, 2.15):
        g.cut(block(-2.62, -1.5, y - 0.13, y + 0.13, -0.23, 0.03), "opening", "barhole")
        g.cut(block(1.5, 1.98, y - 0.13, y + 0.13, -0.23, 0.03), "opening", "barhole")
        g.place("barhole", f"East arch beam {y:.2f}", 0, y, -0.1, (0, -1), (3.9, 0.22))
    putlogs(g, front(d1), (-2.9, 2.7), (3.55,), pace=1.3, piece="putlog/infill", avoid=[(-0.7, 0.7, 3, 4)])


def beams_(g):
    y = max(g.ground(s, d) for s in (2.5, 2.95) for d in (-1.4, -3.0, -4.7))
    y = max(y, 0.0) + 0.02
    for d in (-1.75, -4.2): own(g, f"sleeper/{abs(d):.0f}", block(2.44, 2.99, y - 0.08, y + 0.1, d - 0.09, d + 0.09), WOOD)
    for k, (s, h) in enumerate(((2.6, 0.0), (2.83, 0.0), (2.6, 0.206), (2.83, 0.206))): own(g, f"beam/{k}", block(s - 0.1, s + 0.1, y + 0.104 + h, y + 0.304 + h, -4.98 + 0.03 * k, -1.08 + 0.03 * k), WOOD)


def shell(g, foot):
    from gatehouse.ramps import quoins
    g.add(block(WEST, EAST, foot, W, REAR, FACE), WALKED, "body")
    g.add(across([(0.9, foot), (FACE + 0.62, foot), (FACE + 0.42, -1.2), (FACE + 0.1, -0.12), (FACE - 0.2, -0.12), (0.9, -0.12)], WEST - 0.02, EAST + 0.02), piece="base")
    quoins(g, EAST + 0.002, FACE + 0.002, 0 - 1, -1, -0.1, W - 0.05, "quoin", reach=(0.42, 0.25))
    door = opening(CLEAR, HIGH, 0.6, sink=0.5)
    vault = opening(2 * POCKET, 3.44, 0.38, sink=0.5)
    g.cut(tunnel(door, LEAF + 0.03, FACE + 0.8), "opening", "outer")
    g.cut(tunnel(vault, REAR - 0.35, LEAF + 0.045), "opening", "passage")
    g.w.cut(g.put(tunnel(opening(CLEAR, HIGH, 0.6, sink=-0.07), LEAF + 0.03, FACE + 0.8) + tunnel(opening(2 * POCKET, 3.44, 0.38, sink=-0.07), REAR - 0.02, LEAF + 0.045)), "opening", f"{g.name}/passage", "rest")
    g.w.cut(g.put(tunnel(opening(3.2, 3.44, 0.38, sink=-0.5), REAR - 1.0, REAR)), "opening", f"{g.name}/passage", "rest")
    g.cut(chamfer(door, FACE, 0.07), "opening", "outer")
    g.cut(chamfer(vault, REAR, 0.07, sign=-1), "opening", "passage")
    d = 0.45
    g.cut(block(-5.98, -1.6, 1.03, 1.27, d - 0.12, d + 0.12), "opening", "barhole")
    g.cut(block(1.6, 2.2, 1.03, 1.27, d - 0.12, d + 0.12), "opening", "barhole", "built")
    g.add(block(WEST - 0.0, EAST + 0.07, W - 0.34, W - 0.16, FACE - 0.2, FACE + 0.07) + block(EAST - 0.2, EAST + 0.07, W - 0.34, W - 0.16, REAR + 0.3, FACE), "dressed", "band")
    for s, word in ((-3.6, "west"), (2.05, "east")):
        g.cut(hull([(s + a, y, e) for a in (-0.09, 0.09) for y, e in ((W - 0.05, 0.3), (W + 0.14, 0.3), (W - 0.11, FACE + 0.1), (W + 0.08, FACE + 0.1))]), "paving", "gully")
        spout(g, s, W - 0.12, FACE, (0, 1), thick=0.55, reach=0.5, name=f"East lane gate {word} spout")
    putlogs(g, front(FACE), (-6.0, 2.6), (1.55, 2.85), avoid=[(-1.9, 1.9, 0, 3.6)])
    return door


def ringstones(g):
    r = g.w.rng("east gate ring")
    half, rise, up = CLEAR / 2, 0.6, HIGH - 0.6
    q = (half * half + rise * rise) / (2 * rise)
    c, t0 = HIGH - q, math.asin(half / q)
    n = 13
    at = np.linspace(-t0, t0, n + 1)
    for k, (a, b) in enumerate(zip(at, at[1:])):
        far = q + (0.44 if k == n // 2 else r.uniform(0.33, 0.39))
        g.add(hull([(p * math.sin(t), c + p * math.cos(t), e) for t in (a + 0.003, (a + b) / 2, b - 0.003) for p in (q + 0.002, far) for e in (FACE - 0.3, FACE + (0.075 if k == n // 2 else r.uniform(0.03, 0.055)))]), "dressed", "ring")
    for side in (-1, 1):
        y, k = 0.0, 0
        while y < up - 0.04:
            e = min(up - 0.004, y + r.uniform(0.27, 0.4))
            if up - e < 0.16: e = up - 0.004
            far = half + (0.3 if k % 2 else 0.5) * r.uniform(0.92, 1.06)
            a, b = sorted((side * (half + 0.002), side * far))
            g.add(block(a, b, y + 0.003, e - 0.003, FACE - 0.3, FACE + r.uniform(0.03, 0.055)), "dressed", "jamb")
            y, k = e, k + 1


def climb_(g, foot):
    r = g.w.rng("east gate stair")
    n = 11
    rise, tread = (W - LAND) / n, (REAR - FOOT) / n
    line = lambda d: LAND + (W - LAND) * (d - FOOT) / (REAR - FOOT)
    room = [(FOOT - 1.05, LAND + 0.005), (FOOT, LAND + 0.005), (REAR + 0.01, W + 0.005), (REAR + 0.01, W + 2.2), (FOOT, LAND + 2.4), (FOOT - 1.05, LAND + 2.4)]
    g.cut(across(room, S0, S1), "opening", "stair", "built")
    g.cut(block(S1 - 0.02, -2.62, LAND + 0.005, LAND + 2.4, FOOT - 1.05, FOOT), "opening", "stair", "built")
    g.then()
    g.add(block(S0 - 0.35, -2.62, foot, LAND, FOOT - 1.05, FOOT + 0.02), dict(side="wall_face", top="paving"), "stair")
    for k in range(n):
        y = LAND + rise * (k + 1) + (r.uniform(-0.008, 0.008) if k < n - 1 else 0.0)
        a = FOOT + tread * k
        g.add(block(S0 - 0.35, S1 + 0.02, foot, y - 0.12, a + 0.03, REAR + 0.02), dict(side="wall_face", top="step"), "stair")
        g.add(block(S0 - 0.35, S1 + 0.02, y - 0.15, y, a, min(a + tread + 0.12, REAR + 0.02)), dict(side="dressed", top="step"), "stair")
    g.add(across([(FOOT + 0.02, foot), (REAR + 0.02, foot), (REAR + 0.02, W + 0.86), (FOOT + 0.02, LAND + 1.0)], S1, S1 + 0.3), dict(side="wall_face", top="wall_top"), "stair/side")
    g.place("stair", "East lane gate stair", (S0 + S1) / 2, LAND, FOOT, (0, 1), (S1 - S0, W - LAND))
    m = (S0 + S1) / 2
    g.way("walk", [(-2.3, LAND, FOOT - 0.5, 0.9, 2.0), (m, LAND, FOOT - 0.5, 0.9, 2.0), (m, W, REAR, 0.9, 2.0), (m, W, 0.0, 0.9, 2.0), (1.5, W, 0.0, 0.9, 2.0)])


def top(g):
    parapet(g, [(EAST, REAR), (EAST, FACE), (WEST, FACE)], W, "front", thick=0.5, merlon=1.2, gap=0.62, loops=0.7, start=0.0)
    g.add(block(S1, EAST - 0.45, W - 0.05, W + 0.86, REAR, REAR + 0.32), dict(side="wall_face", top="wall_top"), "rearwall")
    for s in (-0.85, 0.0, 0.85): g.place("hole", f"East lane gate drop {s:.1f}", s, W, 0.92, (0, 1), (0.36, 0.24))


def drops(g):
    for s in (-0.85, 0.0, 0.85): g.cut(block(s - 0.18, s + 0.18, 2.3, W + 0.2, 0.80, 1.04), "opening", "drop")


def frame(w):
    g = Gate(w, 7)
    out = np.array([0.2, 2.4]) / math.hypot(0.2, 2.4)
    g.out, g.right = out, np.array([out[1], -out[0]])
    g.leg = SimpleNamespace(a=np.array([24.0, -30.0]), b=np.array([32.0, -30.7]), out=out, thick=FACE - REAR)
    g.m = np.array([[g.right[0], 0, out[0], g.at[0]], [0, 1, 0, g.sill], [g.right[1], 0, out[1], g.at[1]]])
    g.thick = FACE - REAR
    return g


def lower(w):
    g = frame(w)
    foot = min(g.foot(WEST, EAST, REAR, FACE + 0.6, 2.2), -4.2)
    door = shell(g, foot)
    climb_(g, foot)
    ringstones(g)
    top(g)
    leaves(g, CLEAR, inset(opening(CLEAR, HIGH, 0.6, sink=0.02), -0.06), LEAF, turn=math.pi / 2, floor=0.09)
    g.then()
    drops(g)
    long = 1.98
    for k in range(2): own(g, f"bar/{k}", block(-5.93 + long * k + 0.004, -5.93 + long * (k + 1) - 0.004, 1.05, 1.25, 0.35, 0.55), WOOD)
    g.place("barhole", "East lane gate bar when shut", 0, 1.15, 0.45, (0, -1), (2 * long, 0.2))
    g.place("gate", "East lane gate", 0, 0, FACE, (0, 1), (CLEAR, HIGH))
    g.way("passage", [(0, 0, 2.6, 3.0, 2.6), (0, 0, FACE, 3.0, 2.6), (0, 0, REAR, 3.2, 2.6)])
    g.done()
    return g

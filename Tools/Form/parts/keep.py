from keepkit import *

DRAIN = (3.4, -62.7)
BACK = (-9.2, 25.5, -86.3)
HALL = dict(zc=-78.175, half=5.42, eave=26.62, slope=1.0)
WEST = dict(xc=-14.4, half=4.0, eave=26.7, slope=1.75)
CHAPEL = dict(zc=-63.05, half=3.95, eave=27.35, slope=0.95)
DORM = UPPER - 0.36
lifted = lambda y: float(np.interp(y, [0, 27.4, 32.6, 37.8, 43.0, 60], [0, 27.4, FLOORS[3], FLOORS[4], 43.0, 60]))
SHAFT = (-16.1, -79.3)
CELLAR = 13.0
PIER = 0.32
COOK = COURT - 0.17
GRAIN = COURT - 0.3
CROSS = (12.05, 13.15)
VICE = (18.85, -71.15)
CORBELLED = [(-0.44, 0), (0.44, 0), (0.45, 1.62), (0.37, 1.63), (0.36, 1.79), (0.28, 1.8), (0.26, 1.95), (0.18, 1.96), (0.17, 2.12), (-0.19, 2.12), (-0.2, 1.93), (-0.27, 1.92), (-0.29, 1.76), (-0.35, 1.75), (-0.38, 1.6), (-0.45, 1.6)]
PATCHES = [
    ("hall", (-2.4, 24.66, -72.98), (0, 1), [(-0.9, 0.08), (0.4, 0.0), (0.9, 0.18), (1.25, 0.5), (1.05, 0.95), (0.5, 1.3), (-0.5, 1.24), (-1.05, 0.9), (-0.95, 0.45)]),
    ("west", (-10.8, 18.2, -69.85), (1, 0), [(-0.55, 0.0), (0.4, 0.1), (0.5, 0.9), (0.2, 1.5), (0.35, 2.2), (-0.3, 2.5), (-0.6, 1.7), (-0.4, 0.9)]),
    ("tower", (18.9, 29.6, -69.7 + PIER), (0, 1), [(-0.7, 0.0), (0.5, -0.2), (0.9, 0.7), (0.7, 1.9), (0.1, 2.5), (-0.5, 2.0), (-0.95, 1.1)]),
    ("tower", (4.9, 38.2, -71.6), (-1, 0), [(-0.8, 0.0), (0.6, 0.15), (0.8, 1.0), (0.25, 1.75), (-0.6, 1.5)]),
    ("chapel", (7.0, 23.2, -65.25), (-1, 0), [(-0.7, 0.0), (0.35, -0.1), (0.7, 0.8), (0.4, 1.7), (0.55, 2.6), (-0.2, 3.0), (-0.75, 2.2), (-0.5, 1.2)]),
]


def grounds(k):
    k.mass(cube(W - 0.5, E + 0.5, 8.6, COURT, N - 0.5, S + 0.5), dict(side="cut", top="paving"), "court")
    open_ = cube(W - 0.1, E + 0.1, COURT - 0.25, COURT + 2.4, N - 0.1, S + 0.1) + cube(W - 0.2, E + 0.2, 8.8, COURT - 0.2, N - 0.2, S + 0.2)
    for t in (11, 12, 13):
        q = plan.TOWERS[t]
        open_ = open_ - Manifold.cylinder(40, q["radius"] + 0.9, q["radius"] + 0.9, 24).rotate((-90, 0, 0)).translate((q["at"][0], 0, q["at"][1]))
    k.rest.append(open_ - cube(-10.9, 7.1, COURT - 0.26, COURT + 3, S - 0.45, S + 0.2))
    walked = [((0, -59.5), (-9.3, -72.9)), ((0, -59.5), (7, -64.4)), ((0, -59.5), (7, -68.3)), ((-9.3, -72.9), (7, -68.3)), ((-10.8, -64.4), (-1, -62))]
    lump = waves("court", [(0.03, 3.2), (0.018, 1.3)])
    def low(x, z):
        y = COURT - 0.21 + 0.0125 * math.hypot(x - DRAIN[0], z - DRAIN[1])
        p = np.array([x, z])
        for a, b in walked:
            a, b = np.array(a), np.array(b)
            t = np.clip((p - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1)
            y -= 0.028 * math.exp(-(np.hypot(*(p - a - (b - a) * t)) / 0.9) ** 2)
        y += float(lump(np.array([[x, 0, z]]))[0])
        t = np.clip((z + 62.4) / 2.4, 0, 1)
        t = t * t * (3 - 2 * t) * math.exp(-(max(0.0, abs(x + 0.05) - 1.5) / 0.7) ** 2)
        y += t * (COURT - 0.18 - 0.03 * math.exp(-(x / 0.7) ** 2) - y)
        return min(COURT - 0.012, y)
    k.void(field(np.linspace(-10.82, 7.02, 28), np.linspace(-72.92, -59.3, 22), low, lambda x, z: COURT + 1) - union([cube(4.35, 7.1, 16, 18.2, -72.95, -69.15)] + [cube(x - 0.52, x + 0.52, 16, 18.2, -72.95, z) for x, z in ((-4.2, -72.0), (-0.8, -71.6), (2.6, -72.0))]), dict(side="wall_face", top="paving"), "court")
    x, z = DRAIN
    k.void(cube(x - 0.24, x + 0.24, 16.15, 17.2, z - 0.24, z + 0.24), DRESS, "court", True)
    k.fit(union([cube(x - 0.3, x + 0.3, 16.6, 16.74, z + d - 0.04, z + d + 0.04) for d in (-0.13, 0, 0.13)]), DRESS, "court")
    out = S + k.thick("south", 4.6, 16.2)
    k.void(drain([(x, 16.32, z), (4.0, 16.2, -60.2), (4.7, 15.95, out + 0.7)], 0.26, 0.3), DRESS, "court", True)
    k.way("court drain", [(x, 16.19, z, 0.26, 0.26), (4.0, 16.07, -60.2, 0.26, 0.26), (4.7, 15.84, out + 0.2, 0.26, 0.26)])
    k.mass(cube(4.4, 5.0, 15.62, 15.8, out - 0.6, out + 0.34) + cube(4.4, 4.52, 15.7, 15.98, out - 0.6, out + 0.3) + cube(4.88, 5.0, 15.7, 15.98, out - 0.6, out + 0.32), DRESS, "dressing")
    k.place("drain", "court drain", (x, 16.8, z), (0, 1), (0.48, 0.48))
    k.place("spout", "court drain outlet", (4.7, 15.8, out), (0, 1), (0.26, 0.3))
    k.room("keep court", "last place to stand; assembly, horses of the lord, water, wood", [(-10.8, -72.9), (4.9, -72.9), (4.9, -69.7), (7, -69.7), (7, -59.5), (-10.8, -59.5)], COURT, 20, [("Keep door", (0, COURT, -59.5), 3.0), ("great hall", (-9.3, COURT, -72.9), 2.1), ("guard hall", (7, COURT, -64.4), 1.6), ("great stair", (7, COURT, -68.3), 1.4), ("stores", (-10.8, COURT, -64.4), 1.5), ("buttery", (-10.8, COURT, -70.6), 1.1)], None, ["court stair with wood store under it", "timber gallery along the west range", "fletcher's shop against the hall", "wood lean-to between the buttresses", "porter's lodge", "drain with stone grate", "mounting block", "settling box for roof water", "stone bench", "stump of a robbed stair"], ["stacked arrows by the hall door", "water butts", "barrels and planks to block the Keep door", "handcart", "hens", "straw for wounded men along the west wall"])
    r = k.w.rng("knob")
    k.fit(hull([(-10.95 + 0.2 * a, COURT + h, -72.0 + 1.3 * b) for a, b, h in ((0, 0.9, -0.5), (0, 1.9, -0.5), (0, 0.9, 0.42), (0, 1.6, 0.34), (3.2, 1.0, -0.4), (2.6, 1.7, -0.4), (1.9, 1.0, 0.3), (1.5, 1.65, 0.16), (2.8, 1.3, 0.02))]), "cut", "court")
    k.bench(-10.95, -10.38, -69.3, -65.7, COURT, "court", 0.46, (0, 0.05, 0.03, 0.02))


def courtstair(k):
    k.flight("court stair", (-2.71, COURT - 0.12, -60.08), (-9.6, UPPER, -60.08), 1.42, 24, "court-stair", floor=16.4)
    k.fit(cube(-10.95, -9.55, 16.4, UPPER, -62.1, -59.2), dict(side="wall_face", top="step"), "court-stair")
    k.bite(tube(Frame(-8.3, COURT, -59.36, (0, -1)), head(1.7, 2.35, "seg"), 0.0, 2.2), STONE, "court-stair")
    k.bite(tube(Frame(-10.15, COURT, -61.2, (0, -1)), head(0.8, 0.95, "round"), 0.0, 1.4), STONE, "court-stair")
    k.surround(Frame(-8.3, COURT, -60.79, (0, -1)), 1.7, 2.35, "seg", 0.0, "court stair arch", 0.04, piece="court-stair", put=k.fit)
    k.surround(Frame(-10.15, COURT, -62.1, (0, -1)), 0.8, 0.95, "round", 0.0, "court stair cupboard", 0.03, piece="court-stair", ring=(0.2, 0.25), tall=(0.2, 0.3), long_=(0.17, 0.2), put=k.fit)
    line = lambda x: COURT + (-3.0 - x) / 6.6 * 4.6
    rake = [(-3.35, line(-3.35) - 0.5), (-3.35, line(-3.35) + 0.62), (-9.62, UPPER + 0.98), (-9.62, UPPER - 0.4)]
    k.fit(skin([[(x, y, z) for x, y in rake] for z in (-60.99, -60.72)], rake), MASS, "court-stair")
    k.fit(cube(-9.87, -9.55, UPPER - 0.45, UPPER + 0.96, -62.32, -60.72), MASS, "court-stair")
    f = Frame(-3.5, COURT, -60.86, (0, 1))
    k.fit(hull([(-3.62, COURT - 0.2, -61.06), (-3.18, COURT - 0.2, -61.06), (-3.62, COURT - 0.2, -60.66), (-3.18, COURT - 0.2, -60.66), (-3.58, COURT + 1.12, -61.03), (-3.22, COURT + 1.12, -61.03), (-3.58, COURT + 1.12, -60.69), (-3.22, COURT + 1.12, -60.69), (-3.4, COURT + 1.3, -60.86)]), DRESS, "court-stair")
    k.way("court stair", [(-2.71, COURT - 0.12, -60.08, 1.3, 3), (-9.6, UPPER, -60.08, 1.3, 3), (-10.35, UPPER, -60.3, 1.0, 2.5), (-10.35, UPPER, -61.0, 1.0, 2.5), (-13.0, UPPER, -61.0, 0.85, 1.95)])


def pentice(k):
    x0, x1, y = -10.95, -9.5, UPPER
    posts = [-62.35, -65.75, -69.35]
    k.boards(-10.9, x1 + 0.08, -72.95, -62.05, y, "z", "pentice", cube(-10.58, -9.62, y - 1, y + 1, -73.2, -72.24), deep=0.07)
    for z in np.arange(-72.14, -62.1, 0.545):
        k.fit(beam((x0 - 0.2, y - 0.14, z), (x1 + 0.1, y - 0.14, z), 0.12, 0.16), WOOD, "pentice")
    k.fit(lengths((x1 - 0.08, y - 0.35, -73.15), (x1 - 0.08, y - 0.35, -62.1), (3.8, 7.4), 0.16, 0.28), WOOD, "pentice")
    k.corbel(x1 - 0.08, y - 0.48, -72.9, (0, 1), 0.34, 0.36, 0.42, "pentice")
    for i, z in enumerate(posts):
        k.fit(lathe(x1 - 0.08, z, [(COURT - 0.4, 0.23), (COURT + 0.42, 0.21), (COURT + 0.44, 0.24), (COURT + 0.52, 0.24)], 12) if i == 1 else cube(x1 - 0.26, x1 + 0.1, COURT - 0.4, COURT + 0.3, z - 0.18, z + 0.18), DRESS, "pentice")
        k.fit(beam((x1 - 0.08, COURT + 0.25, z), (x1 - 0.08, y + 2.62, z), 0.22, 0.22, (1, 0, 0), chamfer=0.025), WOOD, "pentice")
        for s in (-1, 1):
            if (i, s) != (0, 1):
                k.fit(beam((x1 - 0.08, y - 1.25, z), (x1 - 0.08, y - 0.38, z + s * 0.72), 0.12, 0.13, (1, 0, 0)), WOOD, "pentice")
                k.fit(beam((x1 - 0.08, y + 1.9, z), (x1 - 0.08, y + 2.5, z + s * 0.5), 0.1, 0.11, (1, 0, 0)), WOOD, "pentice")
        k.fit(beam((x0 - 0.1, y + 3.84, z), (x1 + 0.28, y + 2.54, z), 0.11, 0.14), WOOD, "pentice")
    k.fit(lengths((x1 - 0.08, y + 2.52, -73.15), (x1 - 0.08, y + 2.52, -62.1), (3.8, 7.4), 0.15, 0.16), WOOD, "pentice")
    for a, b, n in ((-73.05, -69.35, 4), (-69.35, -65.75, 4), (-65.75, -62.35, 3)):
        for z in np.linspace(a, b, n + 2)[1:-1]:
            k.fit(beam((x1 - 0.06, y - 0.25, z), (x1 - 0.06, y + 1.0, z), 0.09, 0.09, (1, 0, 0)), WOOD, "pentice")
    for h in (0.24, 0.62, 1.0):
        k.fit(beam((x1 - 0.06, y + h, -73.05), (x1 - 0.06, y + h, -62.3), 0.08, 0.1), WOOD, "pentice")
    for z in np.arange(-72.2, -62.2, 0.62):
        k.fit(beam((x0 - 0.1, y + 3.9, z), (x1 + 0.36, y + 2.52, z), 0.08, 0.1), WOOD, "pentice")
    k.fit(k.shed("pentice", -73.0, -62.0, x0 - 0.05, y + 3.98, x1 + 0.44, y + 2.54, "z"), "roof", "pentice")
    dripstone(k, (x0 + 0.15, y + 3.95, -72.95), (x0 + 0.15, y + 3.95, -62.0), (0.13, 0), "pentice")
    k.fit(beam((x0 + 0.08, y + 3.68, -73.0), (x0 + 0.08, y + 3.68, -62.0), 0.14, 0.16), WOOD, "pentice")
    f = Frame(-10.1, UPPER - 0.98, -74.2, (0, 1))
    k.void(hull([f(u, v, d) for u in (-0.42, 0.42) for v, d in ((0, 0.6), (0, 0.82), (2.05, 0.6), (2.98, 1.0), (0.98, 1.9), (2.98, 1.9))]), dict(side=DRESS, top="step", bottom=DRESS), "in-hall")
    k.door("pentice", (-10.1, UPPER - 0.98, -74.2), (0, 1), 0.7, 0.84, 1.95, "flat", "hall", bar=True, hand=1, turn=88, frame=False, rear=True, slot=0.25)
    k.surround(f.moved(v=0.98), 0.84, 1.97, "flat", 1.3, "pentice door")
    k.flight("pentice steps", (-10.1, UPPER - 0.98, -73.4), (-10.1, UPPER, -72.25), 0.88, 5, "in-hall")
    k.place("walk", "pentice", (-10.2, UPPER, -67.5), (1, 0), (1.3, 10.8))
    k.way("pentice", [(-10.2, UPPER, -62.0, 1.1, 2.4), (-10.2, UPPER, -72.2, 1.1, 2.4), (-10.1, UPPER - 0.98, -73.45, 0.84, 1.95), (-10.1, UPPER - 0.98, -74.3, 0.84, 1.95), (-10.1, COURT + 3.62, -75.0, 1.2, 2.4)])


def dripstone(k, a, b, proud, piece):
    a, b, n = np.array(a, float), np.array(b, float), np.array([proud[0], 0, proud[1]], float)
    s = unit(n)
    k.fit(hull([p + q for p in (a, b) for q in (-0.12 * s, (0, 0.1, 0) - 0.12 * s, n, n + (0, 0.06, 0))]), DRESS, piece)


def leanto(k, name, x0, x1, wall, deep, high, low, posts, planks=(), room=None, drip=True):
    front = wall + deep
    y = lambda z: high + (low - high) * (z - wall) / deep
    lo, hi = min(x0, x1), max(x0, x1)
    k.fit(k.shed(name, lo - 0.12, hi + 0.12, wall - 0.05, high + 0.12, front + 0.3, y(front + 0.3) + 0.12, "x"), "roof", "leanto-" + name)
    if drip:
        dripstone(k, (lo - 0.16, high + 0.17, wall), (hi + 0.16, high + 0.17, wall), (0, 0.13), "leanto-" + name)
    for x in np.arange(lo + 0.05, hi, 0.55):
        k.fit(beam((x, y(wall) + 0.02, wall - 0.1), (x, y(front + 0.24) + 0.02, front + 0.24), 0.09, 0.12), WOOD, "leanto-" + name)
    k.fit(beam((lo - 0.05, y(wall) - 0.12, wall + 0.05), (hi + 0.05, y(wall) - 0.12, wall + 0.05), 0.14, 0.18), WOOD, "leanto-" + name)
    k.fit(beam((lo - 0.1, y(front) - 0.12, front), (hi + 0.1, y(front) - 0.12, front), 0.16, 0.18, parts=3, bow=-0.03), WOOD, "leanto-" + name)
    for x in posts:
        k.fit(cube(x - 0.17, x + 0.17, COURT - 0.45, COURT + 0.14, front - 0.17, front + 0.17), DRESS, "leanto-" + name)
        k.fit(beam((x, COURT + 0.1, front), (x, y(front) - 0.15, front), 0.16, 0.16, (1, 0, 0)), WOOD, "leanto-" + name)
        for s in (-1, 1):
            if lo + 0.3 < x + s * 0.6 < hi - 0.2:
                k.fit(beam((x, y(front) - 0.75, front), (x + s * 0.5, y(front) - 0.2, front), 0.09, 0.1, (0, 0, 1)), WOOD, "leanto-" + name)
    r = k.w.rng("lean " + name)
    for a, b, h in planks:
        cuts = np.linspace(a, b, max(2, int(round((b - a) / 0.26))) + 1)
        for p, q in zip(cuts, cuts[1:]):
            d = r.uniform(-0.012, 0.012)
            k.fit(cube(p, q, COURT - 0.1, COURT + h + r.uniform(-0.03, 0.03), front - 0.035 + d, front + 0.04 + d), WOOD, "leanto-" + name)


def courthouses(k):
    leanto(k, "wood", -3.72, -1.28, -72.9, 1.75, 19.2, 18.35, (-3.55, -1.42), drip=False)
    k.fit(cube(-3.72, -1.3, COURT - 0.1, COURT + 0.12, -72.95, -71.4) - cube(-3.4, -1.6, COURT - 0.2, COURT + 0.3, -72.6, -71.6), WOOD, "leanto-wood")
    leanto(k, "fletcher", 2.2, 4.3, -72.9, 2.35, 20.7, 19.12, (2.3, 4.2), ((2.2, 3.15, 1.0),))
    k.fit(cube(2.2, 3.15, COURT + 0.78, COURT + 0.87, -71.15, -70.5), WOOD, "leanto-fletcher")
    k.fit(cube(2.04, 2.22, COURT - 0.3, COURT + 1.9, -72.95, -70.75), "rubble", "leanto-fletcher")
    k.rail((3.15, COURT + 1.75, -72.9), (4.25, COURT + 1.75, -72.9), (0, 1), "fletcher")
    k.bench(3.1, 4.3, -72.95, -72.5, COURT, "fletcher", 0.45, (0, 0, 0, 0.04))
    k.room("fletcher's shop", "arrows are mended and bundled here", [(2.2, -72.9), (4.3, -72.9), (4.3, -70.55), (2.2, -70.55)], COURT, 2.2, [("court", (3.65, COURT, -70.55), 1.0)], None, ["work board to the court", "peg rail", "stone bench", "a buttress of the hall comes down in its corner"], ["shaving horse", "bundles of shafts", "basket of feathers", "glue pot on a small brazier"])
    x0, x1, z0, z1 = 2.75, 5.55, -61.75, -59.3
    roof_ = lambda z: 20.05 + (z + 61.75) / 2.45 * 1.7
    wall = skin([[(x, COURT - 0.6, z0), (x, roof_(z0), z0), (x, roof_(z1), z1), (x, COURT - 0.6, z1)] for x in (x0, x1)], [(0, 0), (0, 1), (1, 1), (1, 0)])
    inside = cube(x0 + 0.42, x1 - 0.42, COURT, 23, z0 + 0.42, z1 - 0.12)
    k.fit(wall - inside, MASS, "lodge")
    k.void(inside ^ cube(0, 9, 10, 20, -90, -50), STONE, "in-lodge")
    k.fit(k.shed("lodge", x0 - 0.2, x1 + 0.2, z1 + 0.1, roof_(z1) + 0.05, z0 - 0.35, roof_(z0 - 0.35) - 0.01, "x"), "roof", "lodge")
    dripstone(k, (x0 - 0.16, 21.94, z1), (x1 + 0.16, 21.94, z1), (0, -0.13), "lodge")
    for x in np.arange(3.02, 5.3, 0.45):
        k.fit(beam((x, roof_(z1) - 0.07, z1 - 0.02), (x, roof_(z0 - 0.3) - 0.06, z0 - 0.3), 0.09, 0.12), WOOD, "in-lodge")
    k.fit(cube(x0 + 0.34, x1 - 0.34, 20.11, 20.235, z0 + 0.37, z0 + 0.51) + cube(x0 + 0.34, x1 - 0.34, 21.35, 21.51, z1 - 0.24, z1 - 0.1), WOOD, "in-lodge")
    f = Frame(x0 + 0.42, COURT, -60.6, (-1, 0))
    k.bite(tube(f, head(0.8, 1.85, "flat"), -0.2, 0.8) + f.box(-0.5, 0.5, 0, 1.95, -0.2, 0.21), dict(side=DRESS, top="step", bottom=WOOD), "lodge")
    k.surround(Frame(x0, COURT, -60.6, (-1, 0)), 0.8, 1.85, "flat", 0.0, "lodge door", 0.02, piece="lodge", long_=(0.28, 0.34), put=k.fit)
    for u in (3.9 - 0.2, 4.3 - 0.02):
        k.fit(cube(u, u + 0.22, COURT + 1.05, COURT + 1.6, z0 - 0.03, z0 + 0.12), DRESS, "lodge")
    k.fit(hull([(x, COURT + v, z0 + d) for x in (3.66, 4.54) for v, d in ((0.9, 0.1), (1.06, 0.1), (0.92, -0.1), (1.0, -0.1))]), DRESS, "lodge")
    k.leaf("lodge", f, 0.8, 1.85, "flat", 0.14, -1, 88)
    g = Frame(x0 + 0.42, COURT + 1.05, -59.74, (-1, 0))
    k.bite(tube(g, [(-0.2, -0.04), (0.2, -0.04), (0.2, 0.44), (-0.2, 0.44)], -0.1, 0.5, [(-0.075, 0.0), (0.075, 0.0), (0.075, 0.4), (-0.075, 0.4)]), DRESS, "lodge")
    k.place("slit", "porter's squint", g(0, 0.1, 0.42), (-1, 0), (0.15, 0.4))
    k.place("door", "porter's lodge", (x0, COURT, -60.6), (-1, 0), (0.8, 1.85))
    k.bite(cube(3.9, 4.3, COURT + 1.05, COURT + 1.6, z0 - 0.5, z0 + 0.6), DRESS, "lodge")
    k.fit(cube(3.7, 4.5, COURT + 1.58, COURT + 1.76, z0 - 0.02, z0 + 0.44), WOOD, "lodge")
    k.bench(4.75, 5.2, -61.4, -59.5, COURT, "lodge", 0.45, (0.04, 0, 0, 0))
    k.room("porter's lodge", "the porter who opens the Keep door", [(3.17, -61.33), (5.13, -61.33), (5.13, -59.45), (3.17, -59.45)], COURT, 2.9, [("court", (2.75, COURT, -60.6), 0.8)], None, ["stone bench", "small window to the court"], ["stool", "key ring on a nail", "lantern", "cloak"])
    k.fit(union([cube(5.86 + 0.32 * i, 7.1, COURT - 0.4, COURT + 0.05 + 0.22 * i, -66.3 + 0.02 * i, -65.4 - 0.015 * i) for i in range(4)]), "step", "court")
    k.place("stair", "mounting block", (5.86, COURT, -65.85), (1, 0), (0.95, 0.71))
    box_ = cube(5.95, 7.05, COURT - 0.9, COURT + 0.5, -67.5, -66.55) - cube(6.2, 6.8, COURT - 0.75, COURT + 1, -67.32, -66.72)
    k.void(cube(5.9, 7.0, COURT - 0.95, COURT + 0.1, -67.55, -66.5), DRESS, "court")
    k.fit(box_ - cube(6.38, 6.62, COURT + 0.32, COURT + 1, -66.8, -66.4), DRESS, "court")
    k.fit(cube(5.98, 6.42, COURT + 0.49, COURT + 0.57, -67.47, -66.58), "step", "court")
    far = E + k.thick("east", -67.02, 16.2)
    k.bite(drain([(6.7, 16.62, -67.02), (7.4, 16.6, -67.02)]), DRESS, "court")
    k.void(drain([(7.2, 16.605, -67.02), (far + 0.6, 16.3, -67.02)]), DRESS, "court", True)
    hopper = cube(far - 0.04, far + 0.33, 15.92, 16.3, -67.2, -66.84) - cube(far - 0.1, far + 0.26, 16.0, 16.5, -67.13, -66.91)
    side = lambda y: E + k.thick("east", -67.02, y) + 0.12
    fall = [(far + 0.13, 15.95), (far + 0.13, 15.8)] + [(max(side(y), side(y - 0.3)), y) for y in (15.5, 14.8, 14.2, 13.6)]
    k.fit(union([hopper] + [drum((a[0], a[1], -67.02), (b[0], b[1] - 0.02, -67.02), 0.1, 8) for a, b in zip(fall, fall[1:])]) - lathe(far + 0.13, -67.02, [(15.84, 0.04), (16.1, 0.04)], 8), "lead", "court")
    k.fit(union([cube(x - 0.24, x + 0.13, y - 0.04, y + 0.04, -67.15, -66.89) for x, y in ((side(15.45), 15.45), (side(14.75), 14.75))]), "lead", "court")
    k.bite(drain([(4.72, 17.3, -72.68), (4.74, 16.75, -72.62), (5.3, 16.69, -69.4), (6.32, 16.64, -67.1)], 0.17, 0.17), DRESS, "court")
    k.way("hall gutter to the settling box", [(4.72, 17.25, -72.68, 0.16, 0.0), (4.74, 16.75, -72.62, 0.16, 0.0), (5.3, 16.69, -69.4, 0.16, 0.0), (6.3, 16.645, -67.15, 0.16, 0.0)])
    k.place("drain", "settling box", (6.5, COURT + 0.5, -67.02), (0, 1), (0.6, 0.6))
    k.place("spout", "feed to the cistern", (far, 16.32, -67.02), (1, 0), (0.16, 0.16))
    k.way("cistern feed", [(6.9 + (far - 6.9) * t, 16.61 - 0.29 * t, -67.02, 0.16, 0.0) for t in np.linspace(0, 1, 7)])
    gutter = [(-0.14, 0.2), (-0.14, 0.0), (0.14, 0.0), (0.14, 0.2), (0.09, 0.2), (0.09, 0.055), (-0.09, 0.055), (-0.09, 0.2)]
    line = [(x, 26.31 - (x + 9.9) / 80, -72.59) for x in np.linspace(-10.5, 4.86, 6)]
    k.fit(skin([[(x, y + v, z + u) for u, v in gutter] for x, y, z in line], gutter) - cube(4.62, 4.82, 26, 27, -72.7, -72.5), "lead", "gutter")
    k.fit(cube(-10.56, -10.46, 26.33, 26.56, -72.73, -72.45), "lead", "gutter")
    k.fit(union([beam((x, 26.28 - (x + 9.9) / 80, -72.4), (x, 26.0 - (x + 9.9) / 80, -73.0), 0.07, 0.08) for x in np.linspace(-10.2, 4.4, 10)]), "lead", "gutter")
    px, pz = 4.72, -72.68
    k.fit(lathe(px, pz, [(17.0, 0.085), (25.9, 0.085)], 8) + hull([(px + a * 0.187, y, pz + 0.05 + b * 0.17) for a in (-1, 1) for b in (-1, 1) for y in (26.0, 26.2)] + [(px + a * 0.06, 25.6, pz + b * 0.06) for a in (-1, 1) for b in (-1, 1)]), "lead", "gutter")
    k.bite(lathe(px, pz, [(16.8, 0.05), (26.3, 0.05)], 8), "lead", "gutter")
    for y in (18.72, 21.0, 23.6):
        k.fit(cube(px - 0.2, px + 0.2, y - 0.05, y + 0.05, pz - 0.2, pz + 0.12), "lead", "gutter")
    k.place("drain", "hall gutter", (4.72, 26.2, -72.59), (0, 1), (0.18, 0.14))
    k.fit(hull([(5.75, COURT - 0.3, -61.05), (6.95, COURT - 0.3, -61.05), (5.75, COURT - 0.3, -59.3), (6.95, COURT - 0.3, -59.3), (5.8, COURT + 0.14, -61.0), (6.9, COURT + 0.1, -60.96), (5.85, COURT + 0.2, -60.6), (6.85, COURT + 0.16, -60.55)]) + hull([(5.8, COURT - 0.1, -60.62), (6.95, COURT - 0.1, -60.62), (5.8, COURT - 0.1, -59.3), (6.95, COURT - 0.1, -59.3), (5.86, COURT + 0.35, -60.55), (6.5, COURT + 0.31, -60.5), (5.9, COURT + 0.36, -59.3), (6.95, COURT + 0.24, -59.3), (6.9, COURT + 0.2, -60.2)]), "step", "court")
    k.place("stair", "robbed stair stump", (6.35, COURT, -61.0), (0, 1), (1.15, 0.35))


def towerdoor(k, name, at, sill, face, room, steps, wide=0.95, floor=COURT, out=0.04, side=-1, deep=0.86):
    x, _, z = k.unseat(at)
    ahead = k.unseat((at[0] + 1.4 * face[0], at[1] + 1.4 * face[1]))
    world, face = face, tuple(np.array([ahead[0] - x, ahead[2] - z]) / math.hypot(ahead[0] - x, ahead[2] - z))
    f = Frame(x, floor, z, face)
    high = sill - floor
    if steps:
        k.fit(f.box(-0.78, 0.74, -0.1, high, -0.6, deep), dict(side="wall_face", top="step"), "in-" + room)
        for i in range(1, steps):
            k.fit(f.box(-0.78 - 0.05 * i, 0.74 + 0.04 * i, -0.1, high * (steps - i) / steps, deep - 0.06, deep + 0.3 * i), "step", "in-" + room)
        k.place("stair", name + " steps", f(0, 0, deep + 0.3 * (steps - 1)), world, (1.5, high))
    end = deep + 0.04 + 0.3 * steps
    k.clear(name + " to " + room, [f(0, high, 0.06), f(0, high, deep), f(0, 0, end), f(0, 0, end + 0.5)], wide, 2.0)
    front = Frame(*Frame(x, sill, z, face)(0, 0, out), face)
    k.surround(front, 1.12, 2.05, "flat", 0.0, name + " keep side", 0.0, 0.0, "in-" + room, 0.32, tall=(0.42, 0.62), long_=(0.27, 0.33), lap=0.0, put=k.fit)
    k.bolts(front, 1.02, room, 1.12, 0.1 - out, bar=False)
    k.fit(beam(front(0.7 * side, -0.03, 0.5), front(0.74 * side, 1.64, 0.055), 0.09, 0.1, tuple(front.f)), WOOD, "in-" + room)
    k.place("door", name + " keep side", front(0, 0, 0), world, (wide, 1.95))


def west(k):
    top = 26.7
    k.mass(cube(-12.0, -10.8, 15, top, -83.0, -59.1), MASS, "west")
    k.mass(cube(W - 0.4, -17.55, 15, top, -83.0, -59.1), MASS, "west")
    k.mass(cube(W - 0.4, 5.2, 15, top, -83.1, -82.15), MASS, "hall")
    k.mass(cube(W - 0.4, -10.8, 15, top, -59.95, -59.1), MASS, "west")
    k.mass(cube(W - 0.3, -10.9, 15, top + 0.2, -73.6, -72.6), MASS, "west")
    k.mass(cube(W - 0.3, -10.9, 15, DORM, -72.7, -59.3), dict(side="wall_face", top="paving"), "west")
    k.void(cube(-17.55, -12.0, COOK, top + 0.1, -82.15, -73.6), STONE, "in-kitchen")
    k.groin(-17.3, -12.0, -67.2, -59.95, 1, 2, GRAIN, 18.9, 2.0, "stores", style="square", fine=10)
    k.fit(cube(-12.42, -11.95, GRAIN - 0.1, COURT - 0.15, -65.6, -63.9) - union([cube(-12.21, -12.17, COURT - 0.17, COURT, -65.3, -64.25), cube(-12.33, -12.05, COURT - 0.17, COURT, -64.67, -64.63)]), "step", "in-stores")
    towerdoor(k, "south-west tower", (-17.027, -61.176), 17.35, (0.729, -0.684), "stores", 3, floor=GRAIN, deep=1.2)
    towerdoor(k, "second tower", (-15.675, -80.96), 17.55, (0.696, 0.718), "kitchen", 4, floor=COOK, out=0.14, side=1)
    t = -np.cos(np.linspace(0, math.pi, 13))
    shape = [(2.65 * u, 18.7 + 2.1 * math.sqrt(1 - u * u)) for u in t]
    k.void(cube(-17.3, -12.0, COURT, 18.71, -72.6, -68.4) + skin([[(-14.65 + u, v, z) for u, v in shape] for z in (-72.6, -68.4)], shape), STONE, "in-buttery")
    k.void(cube(-17.55, -12.0, DORM, top + 0.1, -72.6, -59.95), dict(side="wall_face", top="timber"), "in-dormitory")
    k.door("stores", (-12.0, COURT, -64.75), (1, 0), 1.2, 1.4, 2.3, "point", "stores", bar=True, hand=1)
    k.door("buttery", (-12.0, COURT, -72.0), (1, 0), 1.2, 1.0, 2.1, "point", "buttery", bar=True, hand=-1, turn=78)
    k.door("kitchen to buttery", (-13.0, COURT, -73.6), (0, 1), 1.0, 0.95, 2.0, "seg", "kitchen")
    k.door("kitchen", (-10.8, COURT, -75.3), (-1, 0), 1.2, 1.1, 2.1, "seg", "kitchen", bar=True, hand=1, slot=1.45, turn=86, rear=False)
    k.surround(Frame(-10.8, COURT, -75.3, (1, 0)), 1.46, 2.32, "seg", 0.0, "rear kitchen", 0.022, 0.0, "in-hall", 0.15, (0.24, 0.29), (0.42, 0.66), (0.17, 0.2), 0.42, 0.012, k.fit)
    f = Frame(-12.0, COURT, -76.74, (1, 0))
    k.void(tube(f, head(1.16, 2.1, "seg", base=0.98), -0.3, 1.5), dict(side=DRESS, top="step", bottom=DRESS), "in-kitchen")
    k.surround(f, 1.16, 2.1, "seg", 1.2, "hatch", base=0.98)
    k.fit(f.box(-0.68, 0.68, 0.9, 0.99, -0.12, 1.42), "step", "in-kitchen")
    for s in (-1, 1):
        k.leaf("hatch shutter %d" % (1.5 + s / 2), Frame(-10.62, COURT, -76.74, (-1, 0)), 1.16, 1.08, "seg", 0.0, -s, 0, 0.02, True, True)
    k.bolts(Frame(-10.8, COURT, -76.74, (1, 0)), 1.16, "hatch", 1.6)
    k.door("dormitory", (-12.0, UPPER, -61.0), (1, 0), 1.2, 0.95, 2.0, "seg", "dormitory", bar=True, hand=-1, slot=1.2)
    k.fit(cube(-12.34, -11.9, DORM - 0.05, UPPER - 0.18, -61.62, -60.38), "step", "in-dormitory")
    for z in (-70.4, -66.9, -63.8):
        f = k.window("dormitory %.0f" % -z, (-12.0, DORM, z), (1, 0), 1.2, 0.5, 1.5, 1.0, 1.2, 2.5, "point", "dormitory", seats=False)
        k.grille("dormitory %.0f" % -z, f.moved(v=1.0), 0.5, 1.5, "point", 1.07, (-0.085, 0.085), (0.37, 0.74, 1.11))
    k.hearth("kitchen great", (-17.55, COOK, -77.2), (1, 0), 3.0, 2.1, 1.35, [(-18.35, 21.5, -77.2), (-18.35, 36.4, -77.2)], "kitchen", hood=0, size=(0.8, 0.8))
    k.stack("kitchen", -18.35, -77.2, 25.5, 36.6, 1.3, 1.35)
    k.hearth("kitchen small", (-13.2, COOK, -82.15), (0, 1), 1.7, 1.75, 0.9, [(-13.2, 21, -82.75), (-13.2, 35.9, -82.75)], "kitchen", hood=0.5, size=(0.55, 0.46))
    k.stack("kitchen-north", -13.2, -82.75, 25.5, 36.1, 1.1, 0.85)
    k.hearth("dormitory", (-17.55, DORM, -65.8), (1, 0), 1.5, 1.45, 0.6, [(-18.1, 25.2, -65.8), (-18.1, 35.8, -65.8)], "dormitory", size=(0.47, 0.47))
    k.stack("dormitory", -18.1, -65.8, 25.5, 35.9, 0.95, 1.05)
    for name, z, x, y in (("stores", -65.6, -17.3, COURT), ("buttery", -71.4, -17.3, COURT), ("kitchen", -74.5, -17.55, COURT + 0.7)):
        k.slit(name + " loop", (x, y, z), (-1, 0), k.thick("west", z, y + 1.5) - (x - W) * -1, 1.15, 1.1, 1.0, 2.0, room=name, through=True, into=0.5)
    for z in (-71.6, -62.6):
        t2 = k.thick("west", z, DORM + 1.5) + 0.45
        k.slit("dormitory loop %.0f" % -z, (-17.55, DORM, z), (-1, 0), t2, 1.2, 1.05, 1.1, 2.2, room="dormitory", through=True, into=0.5)
    f = k.window("kitchen", (-17.55, COOK, -79.45), (-1, 0), k.thick("west", -79.45, 20.0) + 0.45, 0.5, 1.4, 2.55, 0.9, 4.2, "seg", "kitchen", through=True, seats=False, shell=0.7, into=0.5, rear=False)
    d = k.thick("west", -79.45, 20.0) + 0.45
    for u in (-0.115, 0.115):
        k.fit(f.box(u - 0.03, u + 0.03, 2.45, 4.0, d - 0.16, d - 0.1), "lead", "dressing")
    kitchen(k)
    stores(k)
    dormitory(k)
    under(k)
    k.void(lathe(-15.6, -70.4, [(-4.0, 0.62), (COURT + 0.1, 0.62)], 16), "cut", "in-well", lathe(-15.6, -70.4, [(-4.0, 0.62), (COURT - 0.2, 0.62)], 16))
    ring = lathe(-15.6, -70.4, [(COURT - 0.1, 0.98), (COURT + 0.75, 0.94), (COURT + 0.86, 0.98), (COURT + 0.9, 0.94)], 16) - lathe(-15.6, -70.4, [(COURT - 0.2, 0.62), (COURT + 1.1, 0.62)], 16)
    k.fit(ring, DRESS, "in-buttery")
    k.fit(lathe(-15.6, -70.4, [(12.5, 1.0), (17.12, 0.98)], 18) - lathe(-15.6, -70.4, [(12, 0.62), (18, 0.62)], 16), "lower_course", "in-cellar")
    k.place("well", "keep well", (-15.6, COURT + 0.9, -70.4), (0, 1), (1.24, 20))
    e = Frame(-10.8, COURT, 0, (1, 0))
    k.blocked("old cart arch", (-10.8, COURT, -67.5), (1, 0), 1.9, 2.7, "round", "west", 0.13)
    k.crack("west range", Frame(-10.8, COURT, -61.9, (1, 0)), 0.55, 6.95, 10, -1)



def kitchen(k):
    y = COOK
    ox, oz = -16.62, -74.55
    k.fit(hull([(x, v, z) for x, z, t in ((-17.7, -75.45, 1.7), (-15.95, -75.45, 1.56), (-15.7, -75.2, 1.54), (-15.7, -73.5, 1.54), (-17.7, -73.5, 1.7)) for v in (y - 0.1, y + t)]), MASS, "in-kitchen")
    k.fit(hull([(x, y + v, z) for x, v in ((-15.95, 1.5), (-15.95, 1.68), (-15.38, 1.5), (-15.38, 1.6)) for z in (oz - 0.56, oz + 0.56)]), "step", "in-kitchen")
    for s in (-1, 1):
        k.corbel(-15.7, y + 1.51, oz + s * 0.48, (1, 0), 0.14, 0.24, 0.26, "kitchen")
    dome = lathe(ox, oz, [(y + 0.82, 0.68), (y + 0.98, 0.7), (y + 1.2, 0.58), (y + 1.36, 0.34), (y + 1.42, 0.08)], 14)
    k.bite(dome + tube(Frame(-15.7, y + 0.82, oz, (1, 0)), head(0.52, 0.46, "seg"), -0.7, 0.3), "wall_face", "in-kitchen")
    k.fit(cube(-15.75, -15.5, y + 0.72, y + 0.82, oz - 0.45, oz + 0.45), "step", "in-kitchen")
    k.bite(tube(Frame(-15.7, y, oz, (1, 0)), head(0.6, 0.52, "round"), -0.9, 0.3), "wall_face", "in-kitchen")
    k.surround(Frame(-15.7, y + 0.82, oz, (1, 0)), 0.52, 0.46, "seg", 0.0, "oven mouth", 0.03, piece="in-kitchen", ring=(0.19, 0.23), tall=(0.2, 0.3), long_=(0.22, 0.26), stone=0.14, put=k.fit)
    k.surround(Frame(-15.7, y, oz, (1, 0)), 0.6, 0.52, "round", 0.0, "oven ash mouth", 0.03, piece="in-kitchen", ring=(0.15, 0.17), tall=(0.2, 0.3), long_=(0.22, 0.26), stone=0.16, put=k.fit)
    k.place("hearth", "bread oven", (-15.7, y + 0.82, oz), (1, 0), (0.52, 0.46))
    f = k.niche("slop sink", (-17.55, y + 0.72, -79.36), (1, 0), 0.66, 1.15, 0.38, "kitchen", "round")
    k.fit(f.box(-0.38, 0.38, -0.14, 0.12, -0.42, 0.2) - f.box(-0.27, 0.27, 0.0, 0.3, -0.32, 0.1), DRESS, "in-kitchen")
    out = W - k.thick("west", -79.62, y + 0.3)
    k.bite(drain([(-17.76, y + 0.68, -79.32), (-18.05, y + 0.52, -79.25)], 0.12, 0.12), DRESS, "in-kitchen")
    k.void(drain([(-17.95, y + 0.55, -79.27), (out - 0.6, y + 0.1, -78.3)], 0.13, 0.13), DRESS, "in-kitchen", True)
    k.way("kitchen sink drain", [(-17.78, y + 0.67, -79.315, 0.12, 0.0), (-18.05, y + 0.53, -79.25, 0.12, 0.0), (out - 0.2, y + 0.15, -78.43, 0.12, 0.0)])
    k.mass(cube(out - 0.3, out + 0.5, y - 0.12, y + 0.02, -78.6, -78.24), DRESS, "dressing")
    k.place("drain", "kitchen sink drain", (-17.8, y + 0.72, -79.32), (-1, 0), (0.12, 0.12))
    k.place("spout", "kitchen sink outlet", (out, y + 0.1, -78.42), (-1, 0), (0.13, 0.13))
    for x, zs in ((-12.0, np.arange(-81.3, -74.2, 1.14)), (-17.55, (-75.1, -74.2, -79.5))):
        for z in zs:
            k.void(cube(x - 0.19, x + 0.19, y + 5.1, y + 5.36, z - 0.11, z + 0.11), "rubble", "in-kitchen")
    k.fit(cube(-12.13, -11.9, y + 4.95, y + 5.12, -82.2, -73.55), DRESS, "in-kitchen")
    k.niche("salt box", (-12.0, y + 1.05, -79.6), (-1, 0), 0.62, 0.7, 0.4, "kitchen", shelf=0.33)
    k.fit(cube(-12.45, -11.95, y + 0.84, y + 0.93, -81.6, -78.5), "step", "in-kitchen")
    for z in (-81.5, -80.1, -78.6):
        k.fit(cube(-12.4, -11.95, y - 0.05, y + 0.85, z - 0.09, z + 0.09), DRESS, "in-kitchen")
    k.fit(beam((-17.9, y + 4.1, -78.3), (-11.66, y + 4.1, -78.3), 0.2, 0.24, parts=2, bow=-0.02), WOOD, "in-kitchen")
    k.fit(beam((-17.9, y + 4.1, -75.7), (-11.66, y + 4.1, -75.7), 0.2, 0.24, parts=2, bow=-0.02), WOOD, "in-kitchen")
    for z in (-78.3, -75.7):
        for x in (-16.4, -15.5, -14.7, -13.7, -13.0):
            k.fit(beam((x, y + 4.05, z), (x, y + 3.72, z), 0.06, 0.06, (1, 0, 0)), WOOD, "in-kitchen")
    k.room("kitchen", "food for the keep; tonight also hot water and sand for the walls", [(-17.55, -73.6), (-12, -73.6), (-12, -82.15), (-15.3, -82.15), (-17.55, -80.2)], y, 9.7, [("screens passage", (-12, y, -75.3), 1.1), ("buttery", (-13, y, -73.6), 0.95), ("hatch to the hall", (-12, y + 1, -77.5), 1.5), ("second tower", (-15.68, y + 0.55, -80.96), 0.95)], (-17.5, y, -77.2), ["great hearth 3 m wide", "small hearth in the north wall", "bread oven", "slop sink with drain", "stone work slab", "salt niche", "two beams with pegs for hams and herbs"], ["long table in the middle", "chopping block", "cauldron on a chain in the great hearth", "stacked firewood left of the oven", "sacks of flour", "buckets"])


def stores(k):
    y = GRAIN
    k.fit(cube(-17.45, -16.2, y - 0.05, y + 1.05, -64.8, -64.72) + cube(-17.45, -16.2, y - 0.05, y + 1.0, -63.95, -63.87) + cube(-17.45, -16.2, y - 0.05, y + 0.95, -63.08, -63.0) + cube(-16.28, -16.2, y - 0.05, y + 0.95, -64.8, -63.0) + union([cube(-16.3, -16.18, y - 0.05, y + 1.08, z - 0.06, z + 0.06) for z in (-64.76, -63.91, -63.04)]) + cube(-16.31, -16.17, y + 0.9, y + 1.0, -64.8, -63.0), WOOD, "in-stores")
    k.fit(hull([(x, y + v + t, z) for x, v in ((-17.6, 1.2), (-16.12, 1.03)) for t in (0.0, 0.07) for z in (-64.84, -63.95)]), WOOD, "in-stores")
    k.fit(cube(-14.7, -12.4, y - 0.05, y + 0.32, -60.05, -59.4) + cube(-14.7, -12.4, y - 0.05, y + 0.32, -60.95, -60.6), DRESS, "in-stores")
    k.rail((-17.3, y + 1.6, -67.0), (-17.3, y + 1.6, -66.1), (1, 0), "stores")
    k.fit(cube(-17.4, -15.4, y - 0.05, y + 0.26, -67.3, -66.6), DRESS, "in-stores")
    k.room("stores", "grain, salt meat, oil and rope", [(-17.3, -59.95), (-12, -59.95), (-12, -67.2), (-17.3, -67.2)], y, 3.9, [("court", (-12, y, -64.75), 1.4), ("south-west tower", (-17.03, y + 0.35, -61.18), 0.95)], None, ["two timber grain bins at the west wall", "stone steps to the south-west tower", "two low stone barrel stands", "stone shelf for tubs", "peg rail"], ["barrels on the stands", "sacks beside the bins", "coils of rope", "tubs of salt meat", "a scale"])
    y = COURT
    k.fit(cube(-17.4, -14.2, y - 0.05, y + 0.36, -72.7, -72.0), DRESS, "in-buttery")
    for x, z in ((-13.02, -71.55), (-12.1, -71.55), (-13.02, -70.2), (-13.02, -69.25)):
        k.fit(cube(x - 0.055, x + 0.055, y - 0.1, y + 1.06, z - 0.055, z + 0.055), WOOD, "in-buttery")
    for h in (0.52, 0.96):
        k.fit(cube(-13.06, -12.0, y + h, y + h + 0.09, -71.59, -71.51) + cube(-13.06, -12.98, y + h, y + h + 0.09, -71.55, -69.25), WOOD, "in-buttery")
    k.fit(cube(-17.4, -15.4, y - 0.05, y + 0.34, -69.05, -68.3), DRESS, "in-buttery")
    k.trap("barrel hatch", -14.25, -69.1, y, 0.5, 15.6, "buttery", "cellar", True, True, 0.27)
    k.fit(tube(Frame(-14.25, 20.6, -69.1, (0, 1)), [(0.13 * math.cos(q), 0.13 * math.sin(q)) for q in np.arange(8) * math.pi / 4], -0.03, 0.03) - tube(Frame(-14.25, 20.6, -69.1, (0, 1)), [(0.07 * math.cos(q), 0.07 * math.sin(q)) for q in np.arange(8) * math.pi / 4], -0.1, 0.1) + cube(-14.28, -14.22, 20.7, 20.85, -69.13, -69.07), "lead", "in-buttery")
    k.niche("buttery cupboard", (-14.7, y + 0.95, -68.4), (0, -1), 0.8, 0.75, 0.42, "buttery", shelf=0.36, door=True)
    post = lambda x: beam((x, y + 0.6, -70.4), (x, y + 2.7, -70.4), 0.14, 0.14, (1, 0, 0))
    k.fit(post(-16.45) + post(-14.75) + beam((-16.6, y + 2.45, -70.4), (-14.6, y + 2.45, -70.4), 0.16, 0.18) + cube(-16.55, -16.35, y - 0.05, y + 0.62, -70.5, -70.3) + cube(-14.85, -14.65, y - 0.05, y + 0.62, -70.5, -70.3), WOOD, "in-buttery")
    for x in (-16.45, -14.75):
        k.fit(beam((x, y + 2.05, -70.36), (x, y - 0.06, -71.3), 0.09, 0.11, (1, 0, 0)), WOOD, "in-buttery")
    k.fit(drum((-16.32, y + 1.55, -70.4), (-14.88, y + 1.55, -70.4), 0.13, 10), WOOD, "in-buttery")
    k.fit(drum((-16.62, y + 1.55, -70.4), (-14.66, y + 1.55, -70.4), 0.032, 6) + beam((-16.6, y + 1.59, -70.4), (-16.6, y + 1.22, -70.4), 0.06, 0.08, (1, 0, 0)) + drum((-16.92, y + 1.26, -70.4), (-16.57, y + 1.26, -70.4), 0.034, 6), WOOD, "in-buttery")
    k.room("buttery", "ale, wine, bread and the keep's own well", [(-17.3, -68.4), (-12, -68.4), (-12, -72.6), (-17.3, -72.6)], y, 3.8, [("court", (-12, y, -72.0), 1.0), ("kitchen", (-13, y, -73.6), 0.95), ("cellar stair", (-12.5, y, -68.6), 0.9)], None, ["well with stone ring and timber windlass", "two stone barrel stands", "wall cupboard"], ["barrels of ale on the stands", "jugs and cups on a shelf board", "bread basket", "well bucket and rope"])


def dormitory(k):
    y = DORM
    less = cube(-18, -17.0, y - 1, y + 1, -66.6, -65.0)
    k.boards(-17.6, -11.95, -72.65, -59.9, y, "x", "dormitory", less, deep=0.08)
    for z in (-68.55, -61.95):
        k.fit(cube(-17.6, -15.35, y - 0.02, y + 2.05, z - 0.045, z + 0.045), WOOD, "in-dormitory")
        k.fit(beam((-15.35, y - 0.02, z), (-15.35, y + 2.35, z), 0.13, 0.13, (1, 0, 0)), WOOD, "in-dormitory")
        for x in (-17.5, -16.45):
            k.fit(cube(x - 0.055, x + 0.055, y - 0.02, y + 2.1, z - 0.075, z + 0.075), WOOD, "in-dormitory")
        for v in (0.06, 1.1, 2.04):
            k.fit(cube(-17.6, -15.35, y + v - 0.07, y + v + 0.07, z - 0.065, z + 0.065), WOOD, "in-dormitory")
    k.trap("dormitory trap", -13.3, -65.4, y, 0.4, 20.4, "dormitory", "stores", bar=True)
    k.ladder("dormitory ladder", (-13.3, GRAIN, -65.86), (-13.3, DORM - 0.15, -65.06))
    k.rail((-12.0, y + 1.65, -69.7), (-12.0, y + 1.65, -67.7), (-1, 0), "dormitory")
    k.rail((-12.0, y + 1.65, -66.1), (-12.0, y + 1.65, -64.6), (-1, 0), "dormitory")
    k.niche("dormitory cupboard", (-14.0, y + 0.9, -72.6), (0, 1), 0.75, 0.7, 0.4, "dormitory", shelf=0.34, door=True)
    k.niche("dormitory lamp", (-16.2, y + 1.35, -72.6), (0, 1), 0.3, 0.42, 0.26, "dormitory", "point", frame=False)
    z = -69.65
    far = -20.15
    k.void(tube(Frame(-17.5, y, z, (-1, 0)), head(0.76, 2.05, "round"), -0.1, 1.1), dict(side=DRESS, top="step", bottom=DRESS), "in-dormitory-latrine", True)
    k.void(tube(Frame(-18.45, y, z, (-1, 0)), head(1.35, 2.15, "round"), 0, -18.45 - far), STONE, "in-dormitory-latrine", True)
    k.rear(Frame(-17.55, y, z, (-1, 0)), 0.96, 2.15, "dormitory latrine", "dormitory", 0.0, "round")
    k.void(tube(Frame(-17.55, y, z, (-1, 0)), head(0.96, 2.15, "round"), -0.15, 0.21), dict(side=DRESS, top="step", bottom=DRESS), "in-dormitory-latrine", True)
    k.leaf("dormitory latrine", Frame(-17.55, y, z, (-1, 0)), 0.76, 2.05, "round", 0.14, 1, 28)
    out = W - k.thick("west", z, 12.4)
    bend = [(-19.9, 17.9, z), (-20.2, 15.2, z), (out - 0.35, 14.05, z)]
    chute(k, "dormitory", (-19.85, y, z), bend, (1, 0), "dormitory-latrine", 1.4, (0.32, 0.4))
    mouth(k, "dormitory", bend[1], bend[2], out, 0.22)
    k.slit("dormitory latrine loop", (far, y, z), (-1, 0), k.thick("west", z, y + 1.4) + W - 0.0 - (-18 - far) - W, 0.45, 1.35, 0.5, 1.9, room="dormitory-latrine", through=True, wide=0.1, into=0.45)
    k.place("door", "dormitory latrine", (-17.55, y, z), (-1, 0), (0.75, 1.95))
    k.room("dormitory", "the keep's own men sleep here in shifts", [(-17.55, -59.95), (-12, -59.95), (-12, -72.6), (-17.55, -72.6)], y, 8, [("court stair and pentice", (-12, UPPER, -61), 0.95), ("latrine", (-17.55, y, -69.65), 0.75)], (-17.5, y, -65.8), ["hearth", "two board partitions", "peg rails", "wall cupboard", "lamp niche", "latrine in the wall"], ["straw beds along both partitions", "two chests", "boots under the pegs", "a bench at the hearth"])
    k.room("dormitory latrine", "latrine over a chute in the west wall", [(-18.45, -70.32), (-20.15, -70.32), (-20.15, -68.98), (-18.45, -68.98)], y, 2.15, [("dormitory", (-17.55, y, -69.65), 0.75)], None, ["stone seat", "loop"], ["moss basket", "bucket"], True)


def mouth(k, name, a, b, face, reach=0.6):
    y = a[1] + (b[1] - a[1]) * (face - a[0]) / (b[0] - a[0])
    f = Frame(face, y, a[2], (1 if b[0] > a[0] else -1, 0))
    k.void(f.box(-0.24, 0.24, -0.3, 0.36, -0.4, reach), DRESS, "dressing", True)
    for side in (-1, 1):
        k.mass(f.box(side * 0.24, side * 0.5, -0.31, 0.08, -0.3, 0.04), DRESS, "dressing")
        k.mass(f.box(side * 0.24, side * 0.44, 0.07, 0.37, -0.3, 0.05), DRESS, "dressing")
    k.mass(f.box(-0.46, 0.5, 0.36, 0.62, -0.3, 0.05), DRESS, "dressing")
    k.mass(hull([f(u, v, d) for u in (-0.42, 0.44) for v, d in ((-0.52, -0.3), (-0.3, -0.3), (-0.5, 0.05), (-0.45, 0.16), (-0.38, 0.16))]), DRESS, "dressing")


def chute(k, name, at, route, face, room, wide, size, seat_=0.5):
    f = Frame(*at, face)
    k.fit(f.box(-wide / 2 - 0.05, wide / 2 + 0.05, -0.1, 0.42, -0.5, 0.32), DRESS, "in-" + room)
    k.fit(f.box(-wide / 2 - 0.05, wide / 2 + 0.05, 0.41, 0.47, -0.5, 0.35), WOOD, "in-" + room)
    top = np.array(f(0, 0.25, -0.05))
    hole = lathe(top[0], top[2], [(at[1] - 0.2, 0.17), (at[1] + 0.8, 0.14)], 12)
    pts = [(np.array(f(0, 0.3, -0.05)), (0.3, 0.3)), (np.array(f(0, -0.5, -0.05)), size)] + [(np.array(p, float), size) for p in route]
    shaft = flue(pts)
    k.void(shaft, "wall_face", "in-" + room, True)
    k.bite(hole + shaft, "wall_face", "in-" + room)
    end, before = np.array(route[-1], float), np.array(route[-2], float)
    k.place("latrine", name + " latrine", f(0, 0.46, 0), face, (0.6, 0.46))
    k.place("drain", name + " chute outlet", tuple(end), tuple(unit((end - before)[[0, 2]])), size)


def under(k):
    y = CELLAR
    t = np.linspace(-1, 1, 11)
    rock = dict(side="cut", top="cut", bottom="rubble")
    r = k.w.rng("cellar")
    def rough(x0, x1, z0, z1, spring, rise, g=0.0, seed=0):
        q = k.w.rng("rock %.1f %.1f" % (x0, z0))
        c, a = (x0 + x1) / 2, (x1 - x0) / 2
        n = max(2, int(round((z1 - z0) / 1.15)))
        rings = []
        base = [(-1.0, 0.0), (-1.0, 0.35), (-1.0, 0.72)] + [(u, None) for u in t] + [(1.0, 0.72), (1.0, 0.35), (1.0, 0.0), (0.45, 0.0), (0.0, 0.0), (-0.5, 0.0)]
        for i in range(n + 1):
            z = z0 - g + (z1 - z0 + 2 * g) * i / n
            ring = []
            for u, h in base:
                w = q.uniform(-0.09, 0.09, 2)
                if h is None:
                    ring.append((c + (a + g) * u + w[0], spring + (rise + g) * math.sqrt(1 - u * u) + w[1] * (0.4 + 0.6 * (1 - abs(u))), z))
                elif abs(u) == 1.0:
                    ring.append((c + (a + g) * u + w[0], y - g + (spring - y) * h + (w[1] * 0.2 if h == 0 else 0), z))
                else:
                    ring.append((c + (a + g) * u + w[0], y - g + w[1] * 0.28, z))
            rings.append(ring)
        flat = [((a) * u, spring + rise * math.sqrt(1 - u * u) if h is None else y + (spring - y) * h) for u, h in base]
        return skin(rings, flat)
    def barrel(x0, x1, z0, z1, spring, rise, g=0.0):
        c, a = (x0 + x1) / 2, (x1 - x0) / 2
        arc = [((a + g) * u, spring + rise * math.sqrt(1 - u * u) + g) for u in t]
        return cube(x0 - g, x1 + g, y - g, spring + g + 0.001, z0 - g, z1 + g) + skin([[(c + u, v, z) for u, v in arc] for z in (z0 - g, z1 + g)], arc)
    def both(make, kind, room, g=0.1):
        k.void(make(0.0), kind, "in-" + room, make(g))
    both(lambda g: rough(-17.3, -13.2, -75.5, -61.5, 14.5, 1.75, g), rock, "cellar", 0.3)
    both(lambda g: rough(-17.0, -13.3, -80.4, -76.2, 14.4, 1.6, g), rock, "old-store", 0.3)
    both(lambda g: barrel(-13.3, -9.95, -75.2, -74.25, 15.0, 0.35, g), rock, "cellar-lobby")
    niche = Frame(-10.9, y, -74.3, (0, 1))
    both(lambda g: tube(niche, head(0.9 + 2 * g, 1.75 + g, "seg", base=0.45 - g), -0.2, 0.55 + g), rock, "cellar-lobby")
    down = lambda x0, x1, zt, zb, top, hole: hull([(x, v, z) for x in (x0, x1) for v, z in ((top + 0.02, zt), (top + 0.02, hole), (y + 2.3, zb), (y, zb), (y, -73.5 if zb > -74.6 else -75.2), (top - 0.25, zt))])
    both(lambda g: down(-12.95 - g, -12.05 + g, -68.5, -74.4, COURT, -71.45) if g == 0 else down(-12.95 - g, -12.05 + g, -68.5, -74.4, COURT - 0.2, -71.4), rock, "cellar-stair")
    both(lambda g: down(-10.8 - g, -9.95 + g, -80.4, -75.0, COURT, -77.35) if g == 0 else down(-10.8 - g, -9.95 + g, -80.4, -75.0, COURT - 0.2, -77.4), rock, "sally-stair")
    k.flight("cellar stair", (-12.5, y, -73.55), (-12.5, COURT, -68.55), 1.0, 21, "in-cellar-stair", floor=12.6)
    k.flight("sally stair", (-10.38, y, -75.15), (-10.38, COURT, -80.35), 0.95, 22, "in-sally-stair", floor=12.6)
    k.door("old store", (-15.2, y, -75.5), (0, -1), 0.7, 0.95, 2.02, "seg", "old-store", bar=True, hand=1, turn=80)
    k.door("cellar lobby", (-12.95, y, -74.7), (-1, 0), 0.42, 0.95, 2.02, "seg", "cellar-lobby", frame=False, hand=-1, turn=79)
    k.void(hull([(x, v, z) for z in (-74.78, -74.62) for x, v in ((-11.7, y - 0.07), (-11.52, y - 0.07), (-11.7, y + 0.05), (-11.45, y + 0.05))]), "cut", "in-cellar-lobby")
    k.fit(beam((-11.83, y - 0.02, -75.13), (-11.8, y + 1.52, -75.16), 0.09, 0.09, (0, 0, 1)), WOOD, "in-cellar-lobby")
    for z, thick in ((-73.1, 0.5), (-67.8, 0.6), (-63.85, 0.27)):
        c, a = -15.25, 2.05
        outer = [(-a - 0.25, y - 0.2), (a + 0.25, y - 0.2), (a + 0.25, 14.6)] + [((a + 0.25) * u, 14.55 + 2.05 * math.sqrt(1 - u * u)) for u in t[::-1][1:-1]] + [(-a - 0.25, 14.6)]
        inner = [(-a + 0.28, y - 0.4), (a - 0.28, y - 0.4), (a - 0.28, 14.5)] + [((a - 0.28) * u, 14.5 + 1.45 * math.sqrt(1 - u * u)) for u in t[::-1][1:-1]] + [(-a + 0.28, 14.5)]
        ring = tube(Frame(c, 0, z, (0, 1)), outer, -thick, thick) - tube(Frame(c, 0, z, (0, 1)), inner, -0.8, 0.8)
        if thick > 0.55:
            ring = ring - tube(Frame(c, 0, z, (0, 1)), [(u * 1.045, v + 0.08) for u, v in inner], 0.02, 0.8)
        k.fit(ring - down(-12.95, -12.05, -68.5, -74.4, COURT, -71.45) - cube(-13.25, -12, y, 15.4, -75.2, -74.2), DRESS, "in-cellar")
        k.place("arch", "cellar arch %.0f" % -z, (c, y, z), (0, 1), (3.5, 2.9))
    for a, b in ((-72.55, -71.5), (-67.1, -65.0)):
        k.fit(cube(-17.5, -16.95, y - 0.2, y + 0.3, a, b) + cube(-16.55, -16.25, y - 0.2, y + 0.3, a, b), DRESS, "in-cellar")
    k.fit(cube(-13.95, -13.0, y - 0.2, y + 0.95, -63.3, -63.2) + cube(-14.05, -13.95, y - 0.2, y + 0.95, -63.3, -61.3), WOOD, "in-cellar")
    trapdoor(k)
    k.room("cellar", "wine, ale, roots and salt fish, cut into the rock", [(-17.3, -75.5), (-13.2, -75.5), (-13.2, -61.5), (-17.3, -61.5)], y, 3.2, [("lobby and stairs", (-13.2, y, -74.7), 0.85), ("old store", (-15.2, y, -75.5), 0.85)], None, ["three stone arches under the walls above", "two pairs of stone rails for barrels", "a root bin", "rock walls with pick marks"], ["a row of big barrels on the rails", "crates", "a lantern on a hook", "broken hoops"], True)
    k.room("old store", "forgotten store; the way to the secret tunnel", [(-17.0, -80.4), (-13.3, -80.4), (-13.3, -76.2), (-17.0, -76.2)], y, 3.0, [("cellar", (-15.2, y, -75.5), 0.85), ("trapdoor", (*SHAFT[:1], y, SHAFT[1]), 0.8)], None, ["trapdoor with frame, ring and iron bar", "two stone shelves", "damp channel round the frame", "bars on the cellar side of the door"], ["empty barrels and sacks that hide the trapdoor", "a pile of old sails", "one good lantern, out of place here"], True)
    k.place("walk", "guard seat at the cellar stairs", (-10.9, y + 0.45, -74.0), (0, 1), (0.9, 0.5))
    k.fit(cube(-11.54, -11.42, y - 0.1, y + 2.14, -75.35, -75.15) + cube(-11.54, -11.42, y - 0.1, y + 2.14, -74.3, -74.1) + cube(-11.54, -11.42, y + 2.0, y + 2.14, -75.35, -74.1), WOOD, "in-cellar")
    k.leaf("cellar stair foot", Frame(-11.48, y, -74.725, (-1, 0)), 0.75, 1.95, "flat", -0.06, 1, 84)
    k.bolts(Frame(-11.48, y, -74.725, (1, 0)), 0.43, "cellar-stair-foot", gap=0.1, bar=False)
    k.loose("beam cellar stair foot", cube(-11.35, -10.45, y + 0.47, y + 0.55, -74.1, -74.02), (-10.9, y + 0.5, -74.06))
    k.room("cellar lobby", "foot of both stairs; a man sits here at night", [(-13.2, -75.2), (-9.95, -75.2), (-9.95, -74.25), (-13.2, -74.25)], y, 2.3, [("cellar", (-13.2, y, -74.7), 0.85), ("buttery by the cellar stair", (-12.5, y, -73.6), 0.9), ("screens passage by the sally stair", (-10.38, y, -75.15), 0.85)], None, ["seat in the wall"], ["cloak", "horn", "small lamp"], True)
    k.way("cellar stair", [(-12.5, y, -74.6, 0.9, 2.0), (-12.5, y, -73.6, 0.9, 2.0), (-12.5, COURT, -68.6, 0.9, 2.0), (-12.5, COURT, -68.75, 0.8, 2.0), (-13.5, COURT, -68.9, 0.8, 2.0), (-13.6, COURT, -72.0, 0.8, 2.0), (-12.6, COURT, -72.05, 0.85, 2.0), (-10.4, COURT, -72.0, 0.85, 2.0)])
    k.way("sally stair", [(-12.5, y, -74.7, 0.9, 2.0), (-10.38, y, -74.7, 0.85, 2.0), (-10.38, COURT, -80.4, 0.85, 2.0), (-9.2, COURT, -81.3, 1.4, 2.3)])


def trapdoor(k):
    y, (hx, hz) = CELLAR, SHAFT
    shaft = lambda g: cube(hx - 0.4 - g, hx + 0.4 + g, 10.3 - g, y + 0.01 + g, hz - 0.4 - g, hz + 0.4 + g) + cube(-18.6, hx + 0.4 + g, 10.3 - g, 12.0 + g, hz - 0.45 - g, hz + 0.45 + g) + hull([(hx - 0.4 - g + u, v, hz + q * (0.45 + g)) for q in (-1, 1) for u, v in ((0, 12.0), (0, 12.85 - g), (-0.55, 12.0), (0.2, 12.0), (0.2, 12.85 - g))])
    k.void(shaft(0.0), "cut", "in-tunnel", shaft(0.1))
    q = 0.42
    frame = cube(hx - q - 0.17, hx + q + 0.17, y - 0.12, y + 0.05, hz - q - 0.17, hz + q + 0.17) - cube(hx - 0.38, hx + 0.38, y - 1, y + 1, hz - 0.38, hz + 0.38) - cube(hx - q, hx + q, y - 0.03, y + 1, hz - q, hz + q)
    worn = hull([(hx + a, y + b, hz + q + 0.02 + c) for a in (-0.22, 0.26) for b, c in ((0.1, -0.03), (0.1, 0.18), (0.015, 0.16), (0.0, -0.03))])
    k.fit(frame - worn, WOOD, "in-old-store")
    k.bite(union([cube(hx - 0.72, hx + 0.72, y - 0.06, y + 0.4, hz - s * 0.72 - 0.05, hz - s * 0.72 + 0.05) for s in (-1, 1)] + [cube(hx - s * 0.72 - 0.05, hx - s * 0.72 + 0.05, y - 0.06, y + 0.4, hz - 0.77, hz + 0.77) for s in (-1, 1)]), "cut", "in-old-store")
    boards = [cube(a, b, 0.0, 0.065 - (0.008 if i % 2 else 0), 0.0, 0.82) for i, (a, b) in enumerate(((-0.41, -0.19), (-0.19, 0.08), (0.08, 0.41)))]
    straps = [hull([(x + u, v, d) for v in (0.06, 0.09) for u, d in ((-0.035, 0.0), (0.035, 0.0), (0.02, 0.66), (-0.02, 0.66))]) for x in (-0.27, 0.24)]
    under_ = [cube(-0.36, 0.36, -0.045, 0.01, d - 0.05, d + 0.05) for d in (0.16, 0.64)]
    ring = [(0.07 * math.cos(a * math.pi / 5), 0.66 + 0.07 * math.sin(a * math.pi / 5)) for a in range(10)]
    small = [(0.6 * u, 0.66 + 0.6 * (v - 0.66)) for u, v in ring]
    hoop = skin([[(u, h, v) for u, v in ring] for h in (0.062, 0.09)], ring) - skin([[(u, h, v) for u, v in small] for h in (0.0, 0.2)], small)
    at = k.seat([(hx, y - 0.03, hz - 0.41)])[0]
    k.w.copy("keep/trapdoor", union(boards + straps + under_ + [hoop]), WOOD, [(*map(float, at), 0.0, 0.0, 1.0)])
    bar = cube(-0.72, 0.72, 0.0, 0.05, -0.03, 0.03) + cube(-0.76, -0.7, 0.0, 0.1, -0.03, 0.03)
    at = k.seat([(hx + 0.06, y + 0.075, hz + 0.08)])[0]
    k.w.copy("keep/trapdoor-bar", bar, WOOD, [(*map(float, at), 0.0, 0.0, 1.0)])
    for s in (-1, 1):
        k.fit(cube(hx + s * 0.5 - 0.04, hx + s * 0.5 + 0.04, y, y + 0.17, hz + 0.0, hz + 0.16) - cube(hx + s * 0.5 - 0.1, hx + s * 0.5 + 0.1, y + 0.06, y + 0.13, hz + 0.045, hz + 0.115), "lead", "in-old-store")
    for s in (-1, 1):
        k.fit(beam((hx + 0.0, 10.25, hz + s * 0.22), (hx + 0.33, y - 0.13, hz + s * 0.22), 0.07, 0.09), WOOD, "in-tunnel")
    for i in range(9):
        t = (0.05 + 0.27 * (i + 1) - 0.03) / 2.62
        k.fit(beam((hx + 0.33 * t, 10.25 + 2.62 * t, hz - 0.24), (hx + 0.33 * t, 10.25 + 2.62 * t, hz + 0.24), 0.06, 0.06), WOOD, "in-tunnel")
    k.fit(cube(-13.9, -13.0, y + 0.75, y + 0.85, -80.6, -77.6) + cube(-13.82, -13.0, y - 0.2, y + 0.8, -80.52, -77.68), "step", "in-old-store")
    k.fit(union([cube(-13.8, -13.0, y + 1.45, y + 1.51, -80.55, -77.65)] + [cube(-13.74, -13.64, y + 0.82, y + 1.47, z - 0.05, z + 0.05) + cube(-13.74, -13.0, y + 1.37, y + 1.47, z - 0.05, z + 0.05) for z in (-80.3, -79.05, -77.75)]), WOOD, "in-old-store")
    k.place("hatch", "trapdoor", (hx, y, hz), (0, 1), (0.8, 0.8))
    k.place("ladder", "trapdoor ladder", (hx, 10.3, hz), (1, 0), (0.5, 2.7))
    k.way("secret tunnel head", [(-18.4, 10.3, hz, 0.9, 1.7), (hx, 10.3, hz, 0.8, 2.6), (hx, y, hz, 0.8, 2.0), (-15.2, y, -77.6, 0.85, 2.0)])
    k.clear("old store to the lobby", [(-15.2, y, -78.2), (-15.2, y, -75.6), (-14.4, y, -74.7), (-12.5, y, -74.7)], 0.85, 1.95, "all")


def courtfaces(k):
    y = COURT
    cut = [(0.0, y - 0.6), (0.13, y - 0.6), (0.13, y + 0.63), (0.0, y + 0.76), (-0.2, y + 0.76), (-0.2, y - 0.6)]
    band = [(0.0, y + 2.53), (0.11, y + 2.55), (0.11, y + 2.62), (0.0, y + 2.7), (-0.2, y + 2.7), (-0.2, y + 2.53)]
    along = lambda shape, a, b, z: skin([[(x, v, z + u) for u, v in shape] for x in (a, b)], shape)
    down = lambda shape, a, b, x, s: skin([[(x + s * u, v, z) for u, v in shape] for z in (a, b)], shape)
    k.fit(along(cut, -7.72, -6.98, -72.9) + along(cut, -5.22, 4.5, -72.9), DRESS, "hall")
    k.blocked("small old door", (-6.1, COURT, -72.9), (0, 1), 0.95, 1.9, "round", "hall", 0.05)
    k.blocked("small old door, hall side", (-6.1, COURT, -74.2), (0, -1), 1.3, 2.1, "seg", "hall", 0.1)
    k.fit(along(band, -7.6, 4.45, -72.9), DRESS, "hall")
    k.fit(down(cut, -71.1, -69.2, -10.8, 1) + down(cut, -63.3, -62.0, -10.8, 1), DRESS, "west")
    k.fit(down(cut, -63.1, -61.1, 7.0, -1), DRESS, "chapel")
    for a, b in (((8.62, y - 0.03, -63.0), (8.25, y + 2.12, -63.0)), ((8.5, y - 0.03, -69.42), (8.25, y + 1.9, -69.42))):
        k.fit(beam(a, b, 0.1, 0.13, (0, 0, 1)), WOOD, "in-guardhall" if b[2] > -65 else "in-lobby")


def joints(k):
    k.seam("hall west", Frame(-10.76, 0, -72.9, (0, 1)), COURT - 0.15, 24.3, "hall")
    k.seam("hall east", Frame(4.54, 0, -72.9, (0, 1)), COURT + 0.8, 24.3, "hall")
    k.seam("chapel", Frame(7.0, 0, -66.83, (-1, 0)), COURT - 0.1, 26.6, "chapel", 1, 3)
    k.void(cube(-10.7, 4.95, 24.36, 27.0, -72.98, -72.8) - cube(-1.45, -0.15, 24.2, 25.4, -73.1, -72.7), MASS, "hall")
    r = k.w.rng("joints")
    for i, x in enumerate((-7.2, -5.3, -3.3, -1.75, 0.55, 3.6)):
        w = r.uniform(0.11, 0.14)
        k.fit(hull([(x + s * w, y, z) for s in (-1, 1) for y, z in ((24.3, -73.0), (24.3, -72.76), (24.16, -72.76), (23.98, -72.9), (23.98, -73.0))]), DRESS, "hall")
    for i in range(6):
        y, h = 22.3 + 0.72 * i + r.uniform(-0.05, 0.05), r.uniform(0.24, 0.33)
        k.fit(cube(-11.0, -10.8 + r.uniform(0.08, 0.15), y, y + h, -59.95 - r.uniform(0.25, 0.4), -59.5), DRESS, "west")
    f = Frame(-12.0, GRAIN, -66.9, (-1, 0))
    k.void(tube(Frame(-12.0, COURT, -67.5, (-1, 0)), head(1.9, 2.7, "round"), -0.16, 0.3) ^ cube(-14, -11, 10, 30, -67.18, -66.0), "rubble", "in-stores")
    for y, z, wide, high, mark in ((17.62, -67.98, 0.55, 0.22, "roll"), (18.22, -67.2, 0.38, 0.3, "chamfer"), (18.82, -67.7, 0.25, 0.2, "groove")):
        stone = cube(-11.08, -10.912, y, y + high, z - wide / 2, z + wide / 2)
        if mark == "roll":
            stone = stone + (drum((-10.915, y + 0.06, z - wide / 2), (-10.915, y + 0.06, z + wide / 2), 0.055, 10))
        elif mark == "chamfer":
            stone = stone - hull([(-10.99, y + high + 0.01, z + s) for s in (-1, 1)] + [(-10.9, y + high - 0.09, z + s) for s in (-1, 1)] + [(-10.9, y + high + 0.01, z + s) for s in (-1, 1)])
        else:
            stone = stone - hull([(-10.96, v, z) for v in (y - 1, y + 1)] + [(-10.9, v, z + s * 0.05) for v in (y - 1, y + 1) for s in (-1, 1)])
        k.fit(stone, DRESS, "west")
    k.fit(cube(2.68, 2.9, COURT + 1.0, COURT + 1.42, -61.62, -61.05) - tube(Frame(2.68, COURT + 1.42, -61.33, (-1, 0)), [(0.17 * math.cos(a), 0.2 * math.sin(a)) for a in np.linspace(math.pi, 2 * math.pi, 8)] + [(0.17, 0.2), (-0.17, 0.2)], -0.07, 0.2), DRESS, "lodge")
    k.fit(lathe(6.6, -62.14, [(COURT - 0.32, 0.14), (COURT - 0.06, 0.14), (COURT + 0.1, 0.24), (COURT + 0.18, 0.25)], 8), DRESS, "court")
    for x in (-17.55, -12.0):
        for z in np.arange(-81.3, -74.0, 0.62):
            if r.random() < 0.3 or (x < -17 and -79.0 < z < -75.4) or (x > -13 and -79.2 < z < -77.9 and False):
                continue
            q = z + r.uniform(-0.05, 0.05)
            k.void(cube(x - 0.2, x + 0.2, 21.28 + r.uniform(-0.03, 0.03), 21.53, q - 0.1, q + 0.1), "rubble", "in-kitchen")


def putlogs(k, body):
    r = k.w.rng("putlogs")
    x0, x1, z0, z1 = 4.9, 20.3, -83.3, -69.7
    faces = [((-10.7, -72.9), (4.8, -72.9), (0, 1), "hall", (19.0, 20.6, 22.2, 23.8, 25.45)), ((-10.8, -62.2), (-10.8, -72.7), (1, 0), "west", (24.9,)), ((7.0, -69.4), (7.0, -60.2), (-1, 0), "chapel", (19.4, 21.1, 22.8, 24.5, 26.2)), ((x0, z1), (x1, z1), (0, 1), "tower", (28.5, 30.2, 31.8, 33.5, 35.2, 38.4, 40.1)), ((x1, z1), (x1, z0), (1, 0), "tower", (28.5, 30.2, 31.8, 33.5, 35.2, 38.4, 40.1)), ((x1, z0), (x0, z0), (0, -1), "tower", (28.5, 30.2, 31.8, 33.5, 35.2, 38.4, 40.1)), ((x0, z0), (x0, z1), (-1, 0), "tower", (33.5, 35.2, 38.4, 40.1)), ((x0, -82.1), (x0, -74.3), (-1, 0), "in-hall", (20.6, 22.3, 24.0)), ((-10.8, -74.4), (-10.8, -82.0), (1, 0), "hall", (22.7, 24.4, 26.1)), ((-7.6, -82.15), (4.6, -82.15), (0, 1), "hall", (22.6, 24.3))]
    holes = {}
    for a, b, face, piece, rows in faces:
        a, b = np.array(a), np.array(b)
        d = unit(b - a)
        length = float(np.hypot(*(b - a)))
        spots = np.arange(0.8, length - 0.6, 1.75) + r.uniform(-0.3, 0.3, len(np.arange(0.8, length - 0.6, 1.75)))
        for y in rows:
            for s in spots:
                q = a + d * (s + r.uniform(-0.12, 0.12))
                v, w = y + r.uniform(-0.09, 0.09), r.uniform(0.12, 0.17)
                f = Frame(q[0], v, q[1], face)
                near, front = f.box(-w - 0.16, w + 0.16, -w - 0.12, w + 0.12, -0.5, -0.1), f.box(-w - 0.1, w + 0.1, -w - 0.1, w + 0.1, 0.05, 0.5)
                near, front = k.mould(near), k.mould(front)
                if (body ^ near).volume() < near.volume() * 0.999 or (body ^ front).volume() > 1e-4:
                    continue
                deep = 0.05 if r.random() < 0.33 else 0.36
                holes.setdefault(piece, []).append(f.box(-w / 2, w / 2, -w / 2, w / 2, -deep, 0.6))
    return holes


def lamps(k):
    y = CELLAR
    k.lamp("buttery", (-17.3, COURT + 1.35, -69.2), (1, 0), "buttery")
    k.lamp("cellar", (-17.3, y + 1.1, -69.3), (1, 0), "cellar")
    k.lamp("old store", (-17.0, y + 1.15, -77.6), (1, 0), "old-store")
    k.lamp("cellar lobby", (-11.35, y + 1.2, -75.2), (0, 1), "cellar-lobby")
    k.lamp("kitchen", (-12.0, COURT + 1.4, -78.2), (-1, 0), "kitchen")
    k.lamp("stores", (-12.0, COURT + 1.3, -62.6), (-1, 0), "stores")
    k.lamp("guard hall", (12.85, COURT + 1.35, -65.9), (0, 1), "guardhall")
    k.lamp("great stair foot", (10.6, COURT + 1.6, -69.6), (0, 1), "lobby")
    k.lamp("great stair landing", (17.4, UPPER + 1.4, -67.2), (-1, 0), "lobby")
    k.lamp("gate chamber", (0.3, UPPER + 1.4, -58.95), (0, 1), "gate-chamber")
    for i in range(4):
        spot = (6.37, FLOORS[i] + 2.7, -71.17)
        k.niche("tower stair lamp %d" % (i + 1), spot, (1, -1), 0.25, 0.32, 0.2, "tower-stair", "point", frame=False)
        k.place("lamp", "tower stair lamp %d" % (i + 1), Frame(*spot, (1, -1))(0, 0.05, 0.1), (1, -1), (0.25, 0.32))
    for i, spot, face in ((1, (19.71, FLOORS[1] + 1.9, -71.15), (-1, 0)), (2, (18.85, FLOORS[2] + 2.7, -70.29), (0, -1)), (3, (19.71, FLOORS[3] + 1.9, -71.15), (-1, 0)), (4, (19.71, FLOORS[4] + 1.9, -71.15), (-1, 0))):
        k.niche("second stair lamp %d" % i, spot, face, 0.25, 0.32, 0.2, "second-stair", "point", frame=False)
        k.place("lamp", "second stair lamp %d" % i, Frame(*spot, face)(0, 0.05, 0.1), face, (0.25, 0.32))
    k.lamp("gallery", (-10.8, COURT + 5.1, -78.2), (1, 0), "hall")
    k.lamp("screens", (-10.8, COURT + 1.4, -79.3), (1, 0), "hall")
    k.lamp("armoury west", (7.6, FLOORS[0] + 1.35, -77.4), (1, 0), "armoury")
    k.lamp("armoury east", (13.7, FLOORS[0] + 1.35, -80.6), (0, 1), "armoury")
    k.lamp("strongroom", (8.4, 13.0, -78.4), (1, 0), "strongroom")
    k.lamp("watchroom", (13.4, FLOORS[4] + 1.35, -72.0), (0, -1), "watchroom")


def hall(k):
    top = 26.7
    k.mass(cube(-11.0, 5.2, 15, top, -74.2, -72.9), MASS, "hall")
    k.void(cube(-10.8, 4.9, COURT, top + 0.1, -82.15, -74.2), STONE, "in-hall")
    k.door("hall", (-9.3, COURT, -74.2), (0, 1), 1.3, 2.1, 2.9, "point", "hall", bar=True, hand=1)
    x, _, _ = k.unseat((BACK[0], -82.15))
    sill = BACK[1] - LIFT
    k.void(tube(Frame(x, sill, -82.15, (0, -1)), head(1.6, 2.4, "seg"), -0.3, 1.25), dict(side=DRESS, top="step", bottom=DRESS), "in-hall")
    k.surround(Frame(x, COURT + 3.62, -82.15, (0, 1)), 1.6, 2.4 - 0.12, "seg", 0.0, "back stair arch", piece="dressing", into=0.1)
    for side in (-1, 1):
        for p, q in ((0.0, 1.25), (1.7, 3.35)):
            ends = [(29.1 - v * 0.92, HALL["zc"] + side * v) for v in (p, q)]
            k.fit(hull([(-10.8 + d, v + e, z) for v, z in ends for e, d in ((-0.05, -0.3), (0.05, -0.3), (-0.05, 0.05), (0.03, 0.09), (-0.01, 0.09))]), DRESS, "in-hall")
    k.blocked("old back door", (-9.4, COURT, -82.15), (0, 1), 2.4, 2.9, "seg", "hall", 0.1)
    f = k.window("hall south 3", (0.95, COURT + 2.4, -74.2), (0, 1), 1.3, 1.7, 4.0, 0.1, 2.35, 4.6, "point", "hall", seats=False, lights=3, transom=2.0, swing=91)
    k.grille("hall south 3", f.moved(v=0.1), 1.7, 2.0, "flat", 1.17, [c + s * 0.082 for c in (-0.603, 0.0, 0.603) for s in (-1, 1)], (0.5, 1.0, 1.5))
    for i, x in enumerate((-5.9, -2.5)):
        broken = [(-0.62, 0.02), (0.62, 0.02), (0.62, 1.54), (0.1, 1.54), (0.05, 1.42), (-0.06, 1.46), (-0.1, 1.54), (-0.62, 1.54)] if i == 1 else None
        f = k.window("hall south %d" % (i + 1), (x, COURT + 2.4, -74.2), (0, 1), 1.3, 1.35, 3.6, 0.5, 1.9, 4.6, "point", "hall", seats=False, lights=2, transom=1.6, lost=broken)
        k.grille("hall south %d" % (i + 1), f.moved(v=0.5), 1.35, 1.6, "flat", 1.17, [0.17 * n for n in range(-3, 4)] if broken else [c + 0.155 * n for c in (-0.365, 0.365) for n in (-1, 0, 1)], (0.5, 1.1))
    for x in (-6.6, 3.15):
        k.slit("hall north light %.0f" % abs(x), (x, COURT + 2.3, -82.15), (0, -1), k.thick("north", x, COURT + 3) + 0.45, 1.3, 1.2, 1.2, 2.4, room="hall", through=True, into=0.5)
    k.fit(cube(1.9, 5.0, COURT - 0.05, COURT + 0.2, -82.3, -74.1), dict(side="step", top=WOOD), "in-hall")
    k.boards(1.84, 5.0, -82.3, -74.1, COURT + 0.29, "x", "hall", deep=0.1)
    k.fit(cube(1.45, 1.95, COURT - 0.05, COURT + 0.145, -80.4, -76.0), "step", "in-hall")
    ring = [(COURT - 0.05, 1.05), (COURT + 0.16, 1.0), (COURT + 0.18, 0.95)]
    k.fit(lathe(-2.9, -78.2, ring, 8) - lathe(-2.9, -78.2, [(COURT + 0.08, 0.78), (COURT + 0.4, 0.8)], 8), DRESS, "in-hall")
    side_ = [(-0.6, 0.02), (-0.34, -0.014), (0.0, -0.026), (0.34, -0.014), (0.6, 0.02)]
    for line_ in ([(-9.3, -74.1), (-9.25, -75.6), (-8.6, -76.05), (-7.2, -76.15), (-4.6, -76.5), (-0.8, -76.5), (0.7, -77.4), (1.6, -78.0)], [(-9.2, -77.4), (-9.0, -79.6), (-8.4, -80.2), (-7.2, -80.3), (-4.4, -80.0), (-0.8, -79.7), (0.6, -78.9)]):
        k.void(path([(x, COURT, z) for x, z in line_], side_ + [(0.6, 0.3), (-0.6, 0.3)], (0, 1, 0)), "paving", "in-hall")
    k.bite(hull([(1.45 + a, COURT + v, -78.0 + b) for a, v, b in ((-0.2, 0.15, -0.65), (-0.2, 0.15, 0.65), (-0.2, 0.115, 0.0), (0.22, 0.15, -0.45), (0.22, 0.15, 0.45), (0.0, 0.5, 0.0))]), "step", "in-hall")
    k.place("hearth", "hall fire", (-2.9, COURT + 0.1, -78.2), (0, 1), (1.6, 0.2))
    k.door("dais", (7.6, COURT + 0.28, -79.8), (-1, 0), 2.7, 0.95, 2.2, "point", "armoury", bar=True, hand=-1, into=0.12)
    k.fit(cube(7.5, 7.93, COURT - 0.1, COURT + 0.14, -80.45, -79.15), "step", "in-armoury")
    gap = lambda a, b: cube(-8.2, -7.6, COURT, COURT + 2.4, a, b)
    screen = cube(-7.97, -7.89, COURT - 0.05, COURT + 3.55, -82.3, -74.1) - gap(-80.9, -79.7) - gap(-76.7, -75.5)
    k.fit(screen, WOOD, "in-hall")
    for z in (-82.05, -80.98, -79.62, -78.9, -78.2, -77.5, -76.78, -75.42, -74.3):
        k.fit(cube(-8.03, -7.83, COURT - 0.05, COURT + 3.55, z - 0.09, z + 0.09), WOOD, "in-hall")
    for y0 in (1.1, 2.47):
        k.fit(cube(-8.0, -7.86, COURT + y0 - 0.07, COURT + y0 + 0.07, -82.3, -74.1) - gap(-80.9, -79.7) - gap(-76.7, -75.5), WOOD, "in-hall")
    top, foot, run, n = COURT + 3.62, -76.76, 2.94, 16
    mid, west_, stop = -8.47, -9.04, -77.55
    hole = cube(west_ + 0.05, -7.99, COURT + 3, COURT + 5, foot - run + 0.02, stop)
    k.boards(-10.95, -7.7, -82.3, -74.1, top, "z", "hall", hole, deep=0.08)
    k.fit(cube(-8.04, -7.82, top - 0.36, top - 0.07, -82.3, -74.05), WOOD, "in-hall")
    for z in (foot - run - 0.09, stop + 0.1):
        k.fit(beam((-11.1, top - 0.19, z), (-7.9, top - 0.19, z), 0.16, 0.22), WOOD, "in-hall")
    for z in np.arange(-81.95, -74.2, 0.5):
        near = foot - run - 0.25 < z < stop + 0.25
        for p, e in (((-11.05, west_),) if near else ((-11.05, -7.9),)):
            k.fit(beam((p, top - 0.16, z), (e, top - 0.16, z), 0.12, 0.18), WOOD, "in-hall")
    k.fit(beam((west_, top - 0.19, foot - run - 0.13), (west_, top - 0.19, stop + 0.14), 0.15, 0.2), WOOD, "in-hall")
    for z in np.arange(-82.0, -74.2, 0.52):
        k.fit(cube(-7.93, -7.84, top - 0.12, top + 0.93, z - 0.05, z + 0.05), WOOD, "in-hall")
    k.fit(cube(-7.98, -7.8, top + 0.9, top + 1.02, -82.3, -74.1), WOOD, "in-hall")
    for z in (foot - run + 0.12, -78.6, stop + 0.08):
        k.fit(cube(west_ - 0.05, west_ + 0.05, top - 0.22, top + 1.0, z - 0.05, z + 0.05), WOOD, "in-hall")
    for a, b in (((west_, foot - run + 0.06), (west_, stop + 0.14)), ((west_ - 0.06, stop + 0.08), (-7.85, stop + 0.08))):
        for y in (0.48, 0.98):
            k.fit(beam((a[0], top + y, a[1]), (b[0], top + y, b[1]), 0.07, 0.09), WOOD, "in-hall")
    for x in (mid - 0.45, mid + 0.42):
        k.fit(beam((x, COURT - 0.1, foot + 0.05), (x, top, foot - run + 0.03), 0.08, 0.28), WOOD, "in-hall")
    k.fit(cube(mid - 0.5, mid - 0.4, COURT - 0.05, COURT + 1.0, foot - 0.1, foot) + beam((mid - 0.45, COURT + 0.95, foot - 0.05), (mid - 0.45, top + 0.9, foot - run + 0.05), 0.07, 0.08) + cube(mid - 0.5, mid - 0.4, COURT + 1.3, COURT + 2.75, foot - 1.52, foot - 1.42), WOOD, "in-hall")
    for i in range(n - 1):
        y, z = 3.62 * (i + 1) / n, foot - run * (i + 1) / n
        k.fit(cube(mid - 0.46, mid + 0.44, COURT + y - 0.06, COURT + y + 0.005, z - 0.12, z + 0.11), WOOD, "in-hall")
    for z in (-80.2, -79.2, -78.25, -77.28):
        k.fit(cube(-9.935, -9.825, COURT - 0.1, COURT + 1.06, z - 0.055, z + 0.055), WOOD, "in-hall")
    for h in (0.52, 0.96):
        k.fit(cube(-9.92, -9.84, COURT + h, COURT + h + 0.09, -80.2, -77.28) + cube(-10.85, -9.88, COURT + h, COURT + h + 0.09, -77.32, -77.24), WOOD, "in-hall")
    k.fit(cube(-9.96, -9.8, COURT - 0.1, COURT + 0.12, -80.38, -77.2) + cube(-10.85, -9.8, COURT - 0.1, COURT + 0.12, -77.36, -77.2), DRESS, "in-hall")
    k.place("stair", "gallery stair", (mid, COURT, foot), (0, -1), (0.85, 3.62))
    k.way("gallery stair", [(mid, COURT, foot + 0.55, 0.8, 2.2), (mid, COURT, foot, 0.8, 2.2), (mid, top, foot - run, 0.8, 2.2), (mid - 0.05, top, -80.4, 0.8, 2.2), (-10.0, top, -80.6, 0.8, 2.2), (-10.1, top, -76.0, 0.8, 2.2)])
    backflight(k)
    k.bench(-7.2, 1.2, -82.25, -81.7, COURT, "hall", 0.45, (0.02, 0.02, 0, 0.05))
    k.bench(-1.5, 1.2, -74.6, -74.1, COURT, "hall", 0.45, (0.02, 0.02, 0.05, 0))
    k.fit((cube(-0.2, 1.15, COURT + 1.03, COURT + 1.1, -74.95, -74.12) + cube(-0.17, -0.09, COURT - 0.05, COURT + 1.05, -74.92, -74.14) + cube(1.04, 1.12, COURT - 0.05, COURT + 1.05, -74.92, -74.14) + cube(0.15, 0.85, COURT + 0.67, COURT + 0.74, -75.24, -74.9) + cube(0.15, 0.85, COURT + 0.3, COURT + 0.37, -75.52, -75.18) + union([hull([(x + a, COURT + v, z) for a in (0.0, 0.07) for v, z in ((-0.05, -75.5), (0.33, -75.5), (0.7, -75.22), (1.05, -74.92), (-0.05, -74.9))]) for x in (0.12, 0.81)])).translate((0.47, 0, 0)), WOOD, "in-hall")
    wing = [(4.98, 0.2), (4.98, 2.95), (4.56, 2.95), (4.5, 1.2), (4.38, 1.02), (4.2, 0.98), (4.2, 0.2)]
    for z in (-78.85, -77.15):
        k.fit(skin([[(x, COURT + v, z + d) for x, v in wing] for d in (-0.07, 0.07)], wing), WOOD, "in-hall")
        k.fit(cube(4.12, 4.62, COURT + 0.92, COURT + 1.02, z - 0.1, z + 0.1), WOOD, "in-hall")
    k.fit(union([cube(4.64, 4.8, COURT + 0.7, COURT + 2.95, z - 0.05, z + 0.05) for z in (-78.35, -77.65)]) + cube(4.65, 4.8, COURT + 1.6, COURT + 1.7, -78.8, -77.2) + cube(4.28, 4.36, COURT + 0.2, COURT + 0.65, -78.8, -77.2) + cube(4.02, 4.1, COURT + 2.72, COURT + 2.98, -78.98, -77.02), WOOD, "in-hall")
    k.fit(cube(4.72, 4.98, COURT + 0.2, COURT + 2.9, -78.85, -77.15), WOOD, "in-hall")
    k.fit(cube(4.28, 4.98, COURT + 0.6, COURT + 0.75, -78.85, -77.15) + hull([(x, COURT + y, z) for x, y in ((3.95, 2.9), (4.98, 2.9), (3.95, 3.02), (4.98, 3.3)) for z in (-79.0, -77.0)]), WOOD, "in-hall")
    k.rail((-7.0, COURT + 2.1, -82.15), (-5.9, COURT + 2.1, -82.15), (0, 1), "hall")
    k.rail((-3.9, COURT + 2.1, -82.15), (-0.9, COURT + 2.1, -82.15), (0, 1), "hall")
    k.niche("plate cupboard", (4.9, COURT + 1.15, -76.4), (-1, 0), 0.95, 0.95, 0.45, "hall", shelf=0.45, door=True)
    k.niche("hall laver", (3.4, COURT + 1.05, -74.2), (0, -1), 0.85, 1.05, 0.5, "hall", "point")
    k.fit(Frame(3.4, COURT + 1.05, -74.2, (0, -1)).box(-0.46, 0.46, -0.2, 0.1, -0.52, 0.12) - Frame(3.4, COURT + 1.05, -74.2, (0, -1)).box(-0.34, 0.34, -0.02, 0.3, -0.4, 0.02), DRESS, "in-hall")
    k.bite(drain([(3.4, COURT + 1.02, -73.86), (3.4, COURT + 0.95, -73.6)], 0.07, 0.07) + drain([(3.4, COURT + 0.96, -73.66), (1.78, COURT + 0.84, -72.6)], 0.07, 0.07), DRESS, "in-hall")
    k.fit(hull([(1.78 + u, COURT + v, z) for u in (-0.1, 0.1) for v, z in ((0.68, -73.0), (0.82, -73.0), (0.76, -72.7), (0.81, -72.7))]) - hull([(1.78 + u, COURT + v, z) for u in (-0.04, 0.04) for v, z in ((0.785, -73.1), (0.9, -73.1), (0.775, -72.5), (0.9, -72.5))]), DRESS, "hall")
    k.place("spout", "hall basin", (1.78, COURT + 0.8, -72.7), (0, 1), (0.08, 0.08))
    for x in (-6.8, -0.2):
        k.niche("hall lamp %.0f" % abs(x), (x, COURT + 1.75, -82.15), (0, 1), 0.32, 0.46, 0.28, "hall", "point", frame=False)
    k.room("great hall", "meals, council, tonight the hospital and the last muster", [(-7.8, -82.15), (4.9, -82.15), (4.9, -74.2), (-7.8, -74.2)], COURT, 9.6, [("screens passage north", (-7.9, COURT, -80.3), 1.2), ("screens passage south", (-7.9, COURT, -76.1), 1.2), ("great tower by the dais", (4.9, COURT + 0.28, -79.8), 0.95)], (-2.9, COURT, -78.2), ["open hearth under the louvre", "dais with a board floor", "timber screen with gallery", "stone benches", "high seat with a wooden canopy on the dais", "plate cupboard", "basin niche", "peg rails for shields", "two lamp niches", "open timber roof with four trusses"], ["high table and chairs on the dais", "two long tables with benches, one pushed to the wall", "straw beds and bandages for wounded men on the south side", "fire irons and logs at the hearth", "shields and banners on the walls"])
    k.room("screens passage", "way from the court to kitchen, cellar and gallery", [(-10.8, -82.15), (-7.95, -82.15), (-7.95, -74.2), (-10.8, -74.2)], COURT, 3.3, [("court", (-9.3, COURT, -74.2), 2.1), ("gallery stair", (-8.47, COURT, -76.76), 0.85), ("kitchen", (-10.8, COURT, -75.3), 1.1), ("hatch", (-10.8, COURT + 1, -76.74), 1.16), ("sally stair", (-10.38, COURT, -80.4), 0.85)], None, ["steep timber stair to the gallery, against the screen", "hatch slab", "the old back door, walled up"], ["trays by the hatch", "spears leaning by the stair", "barrels stacked against the walled-up door"])
    k.room("hall gallery", "over the screens; ten men hold the back stair door from here, and bowmen can shoot into the hall", [(-10.8, -82.15), (-7.85, -82.15), (-7.85, -74.2), (-10.8, -74.2)], COURT + 3.62, 6, [("gallery stair", (-8.47, COURT + 3.62, -79.7), 0.85), ("back stair door", (-9.2, COURT + 3.62, -82.15), 1.4), ("pentice", (-10.1, COURT + 3.62, -74.2), 0.84)], None, ["rail", "arch to the back stair door"], ["two stools", "sheaf of arrows", "drum and pipes", "axes and a rope for throwing the timber flight down"])
    for name, x, wide, proud, lean_ in (("old", -4.2, 0.95, 0.85, 0.0), ("late", -0.8, 1.02, 1.25, 0.05), ("third", 2.6, 0.95, 0.85, 0.03)):
        z = -72.9
        ring = lambda y, p, w, s=0.0: [(x - w / 2 + s, y, z - 0.4), (x + w / 2 + s, y, z - 0.4), (x + w / 2 + s, y, z + p), (x - w / 2 + s, y, z + p)]
        h = 25.1 if name == "late" else 23.9
        k.mass(skin([ring(15, proud, wide), ring(19.9, proud, wide, lean_), ring(20.75, proud * 0.62, wide, lean_), ring(h - 1.0, proud * 0.6, wide, lean_ * 1.5), ring(h, 0.02, wide * 0.98, lean_ * 1.5)], [(0, 0), (1, 0), (1, 1), (0, 1)]), MASS, "buttress-" + name)
        foot, step = ((0.18, 17.5) if name == "late" else (0.13, 17.63))
        k.mass(skin([ring(15, proud + foot, wide + 2 * foot), ring(step, proud + foot, wide + 2 * foot), ring(step + 0.13, proud - 0.01, wide - 0.02)], [(0, 0), (1, 0), (1, 1), (0, 1)]), "lower_course", "buttress-" + name)
        if name != "late":
            k.mass(skin([ring(19.5, proud - 0.02, wide - 0.04, lean_), ring(19.53, proud + 0.11, wide + 0.22, lean_), ring(19.62, proud + 0.11, wide + 0.22, lean_), ring(19.7, proud - 0.02, wide - 0.04, lean_)], [(0, 0), (1, 0), (1, 1), (0, 1)]), DRESS, "buttress-" + name)
        k.place("beam", name + " buttress", (x, COURT, z + proud), (0, 1), (wide, h - COURT))
    k.crack("hall", Frame(-6.97, COURT, -72.9, (0, 1)), 0.0, 5.0, 9, -1, piece="hall")


def backflight(k):
    x, sill, wall = BACK
    y, z0, z1, near = sill - 0.05, wall - 0.05, wall - 1.65, -1.2
    ground = lambda a, b: float(k.w.ground(a, b))
    parts, fixed, r = [], [], k.w.rng("back flight")
    v = z1
    while v < wall + 0.02:
        q = min(r.uniform(0.2, 0.3), wall + 0.03 - v)
        q = wall + 0.03 - v if wall + 0.03 - v - q < 0.12 else q
        fixed.append(cube(x + near + r.uniform(-0.03, 0.03), x + 1.1 + r.uniform(-0.03, 0.03), y - 0.07, y - r.uniform(0, 0.012), v, v + q + 0.002))
        v += q
    for a in (near + 0.12, -0.05, 0.98):
        fixed.append(beam((x + a, y - 0.16, wall + 0.25), (x + a, y - 0.16, z1 + 0.03), 0.14, 0.2))
    fixed.append(beam((x + near - 0.05, y - 0.35, z1 + 0.2), (x + 1.14, y - 0.35, z1 + 0.2), 0.18, 0.2))
    fixed.append(cube(x + near, x + 1.1, y - 0.475, y - 0.24, wall - 0.26, wall + 0.06))
    for a in (near + 0.1, 0.98):
        t = -1 if a > 0 else 1
        low = float(k.w.ground(x + a, z1 + 0.2)) + 0.22
        fixed.append(beam((x + a, low - 0.03, z1 + 0.2), (x + a, y - 0.3, z1 + 0.2), 0.17, 0.17, up=(0, 0, 1)))
        fixed.append(beam((x + a + t * 0.05, y - 1.25, z1 + 0.2), (x + a + t * 0.85, y - 0.38, z1 + 0.2), 0.1, 0.12))
        k.w.add(cube(x + a - 0.24, x + a + 0.24, low - 3.4, low, z1 - 0.04, z1 + 0.44), "dressed", "keep/backlanding")
    foot = x + near - 3.3
    low = ground(foot, wall - 0.75)
    rise = y - low
    n = int(round(rise / 0.2))
    s0, s1 = wall - 0.18, wall - 1.38
    for z in (s0 - 0.05, s1 + 0.05):
        parts.append(beam((x + near - 0.1, y - 0.12 - 0.08 * rise / 3.3, z), (foot - 0.12, low - 0.1, z), 0.09, 0.3))
    for i in range(1, n):
        a, b = x + near - 3.3 * i / n, y - rise * i / n
        parts.append(cube(a - 0.16, a + 0.13, b - 0.055, b - r.uniform(0, 0.012), s1, s0))
    for t in (0.5,):
        a, b = near - 3.3 * t, y - rise * t - 0.3
        for z in (s0 - 0.05, s1 + 0.05):
            parts.append(beam((x + a, ground(x + a, z) + 0.14, z), (x + a, b + 0.06, z), 0.17, 0.17, up=(0, 0, 1)))
        parts.append(beam((x + a, b - 0.02, s0 + 0.05), (x + a, b - 0.02, s1 - 0.12), 0.14, 0.16))
        parts.append(beam((x + a, ground(x + a, s1) + 0.25, s0 - 0.05), (x + a, b - 0.15, s1 + 0.05), 0.08, 0.12))
    for z in (s0 - 0.05, s1 + 0.05):
        a, g = x + near - 1.65, ground(x + near - 1.65, z)
        k.w.add(cube(a - 0.21, a + 0.21, g - 0.7, g + 0.15, z - 0.21, z + 0.21), "dressed", "keep/backlanding")
    k.w.add(cube(foot - 0.3, foot + 0.2, low - 0.6, low + 0.06, s1 - 0.12, s0 + 0.12), "dressed", "keep/backlanding")
    rail = [(x + 1.02, y, z0 - 0.12), (x + 1.02, y, z1 + 0.06), (x + near + 0.06, y, z1 + 0.06)]
    for a, b, c in rail:
        fixed.append(cube(a - 0.05, a + 0.05, b - 0.3, b + 1.02, c - 0.05, c + 0.05))
    for a, b in zip(rail, rail[1:]):
        for h in (0.5, 0.96):
            fixed.append(beam((a[0], y + h, a[2]), (b[0], y + h, b[2]), 0.07, 0.1))
    end = (foot + 0.35, low + rise * 0.35 / 3.3, s1 + 0.05)
    parts.append(cube(end[0] - 0.05, end[0] + 0.05, end[1] - 0.25, end[1] + 1.0, end[2] - 0.05, end[2] + 0.05))
    side = (x + near + 0.06, y, s1 + 0.05)
    fixed.append(cube(side[0] - 0.05, side[0] + 0.05, y - 0.3, y + 1.02, side[2] - 0.05, side[2] + 0.05))
    for h in (0.5, 0.96):
        parts.append(beam((side[0] - 0.12, y + h - 0.12 * (y - end[1]) / (side[0] - end[0]), side[2]), (end[0], end[1] + h, end[2]), 0.07, 0.1))
        fixed.append(beam((side[0], y + h, side[2]), (side[0], y + h, z1 + 0.06), 0.07, 0.1))
    lid = [(wall + 0.06, 29.2), (wall - 0.95, 28.84), (wall - 0.95, 28.91), (wall + 0.06, 29.27)]
    fixed.append(skin([[(a, v, z) for z, v in lid] for a in (x - 1.05, x + 1.05)], lid))
    fixed.append(cube(x - 1.08, x + 1.08, 28.85, 28.96, wall - 0.9, wall - 0.8))
    for a in (x - 0.92, x + 0.92):
        fixed.append(beam((a, 28.3, wall + 0.06), (a, 28.9, wall - 0.82), 0.09, 0.1))
    k.w.add(union(fixed), WOOD, "keep/backlanding")
    k.w.copy("keep/backflight", union(parts).translate((-x, -y, -wall)), WOOD, [(x, y, wall, 0.0, 0.0, 1.0)])
    k.w.place("stair", "back flight", (foot, low, wall - 0.78), (1, 0), (1.2, rise))
    mid = wall - 0.78
    line = [(foot - 0.5, ground(foot - 0.5, wall - 1.9), wall - 1.9), (foot - 0.45, low, mid), (foot - 0.05, low, mid), (x + near, y, mid), (x, y, mid - 0.1), (x, sill, wall + 0.2), (x, sill, -82.6), (x, sill + 0.12, -82.0), (x, sill + 0.12, -80.7)]
    k.w.way("back flight to the gallery", [(*p, 0.95, 2.0) for p in line])
    k.w.clear("back flight", line[2:6], 0.95, 2.05, scope="built", piece="keep/in-hall")


def chapel(k):
    top = 27.4
    k.mass(cube(7.0, 8.2, 15, top, -66.86, -59.2) + cube(7.09, 8.2, 15, top, -69.8, -66.8), MASS, "chapel")
    k.mass(cube(7.0, E + 0.25, 15, top, -59.95, -59.2), MASS, "chapel")
    k.mass(cube(17.4, E + 0.25, 15, top, -69.8, -59.2), MASS, "chapel")
    k.mass(cube(7.0, E + 0.25, 15, top, -66.8, -65.9), MASS, "chapel")
    k.mass(cube(7.1, E + 0.2, 15, UPPER, -65.95, -59.2), dict(side="wall_face", top="paving"), "chapel")
    k.groin(8.2, 17.4, -65.9, -59.95, 3, 2, COURT, 18.7, 2.2, "guardhall", feet=[((16.66, 20.28, -60.66), (-1, -1))], fine=7)
    f = Frame(18.0, COURT, -59.7, (-0.695, -0.719))
    gate = Frame(*f(0, 0.03, 1.62), (-0.695, -0.719))
    back = Frame(*f(0, 0.03, 1.62), (0.695, 0.719))
    k.fit(skin([[(17.6, y, -59.75), (15.95, y, -59.75), (15.95, y, -59.95), (17.4, y, -61.4), (17.6, y, -61.4)] for y in (COURT - 0.1, 20.6)], [(0, 0), (1, 0), (1, 0.2), (0.2, 1), (0, 1)]), MASS, "in-guardhall")
    wide_, low_ = head(1.1, 2.22, "round"), [(u - 0.43, v) for u, v in head(0.9, 2.04, "round")]
    sill = f.moved(v=0.03)
    bent = tube(sill, low_, -0.24, 0.56) + hull([sill(u, v, 0.55) for u, v in low_] + [sill(u, v, 1.38) for u, v in wide_]) + tube(sill, wide_, 1.37, 2.4)
    k.free_cut(bent, dict(side=DRESS, top="step", bottom=DRESS), "in-guardhall")
    k.fit(hull([f(u, v, d) for v in (-0.1, 0.0) for u, d in ((-0.95, -0.3), (0.12, -0.3), (-0.95, 0.6), (0.6, 1.3), (-0.6, 1.8), (0.6, 1.8))]) + hull([f(u, v, d) for v, d, a, b in ((-0.1, -0.3, -0.93, 0.1), (0.1, -0.3, -0.93, 0.1), (0.1, 0.35, -0.93, 0.1), (0.0, 1.5, -0.58, 0.58), (-0.1, 1.5, -0.58, 0.58)) for u in (a, b)]), "step", "in-guardhall")
    k.free_cut(tube(back, head(1.32, 2.33, "round"), -0.6, 0.21), dict(side=DRESS, top="step", bottom=DRESS), "in-guardhall")
    k.surround(gate, 1.32, 2.33, "round", 0.0, "south-east tower arch", 0.04, piece="in-guardhall", into=0.24, put=k.fit)
    k.leaf("south-east tower keep side", back, 1.1, 2.22, "round", 0.11, -1, 91)
    k.bolts(gate, 1.32, "guardhall", 1.12, 0.02, bar=False)
    k.fit(beam((14.62, COURT - 0.03, -60.3), (14.5, COURT + 1.42, -59.98), 0.1, 0.1, (0, 0, 1)), WOOD, "in-guardhall")
    k.place("door", "south-east tower keep side", gate(0, 0, 0), (-0.695, -0.719), (1.1, 2.15))
    k.clear("south-east tower to guard hall", [f(-0.43, 0.1, -0.24), f(-0.43, 0.1, 0.5), f(0, 0.0, 1.45), f(0, 0.0, 2.6)], 0.8, 1.95)
    k.mass(cube(7.1, 17.5, UPPER - 0.1, top, -66, -59.2), MASS, "chapel")
    k.groin(8.2, 17.4, -65.9, -59.95, 2, 1, UPPER, 24.0, 2.7, "chapel", style="slim")
    f = k.window("guard hall west", (8.2, COURT, -62.0), (-1, 0), 1.2, 0.7, 1.25, 1.15, 1.04, 2.55, "seg", "guardhall", seats=False)
    k.grille("guard hall west", f.moved(v=1.15), 0.7, 1.25, "seg", 1.07, (-0.21, -0.07, 0.07, 0.21), (0.31, 0.62, 0.93))
    k.door("guard hall", (8.2, COURT, -64.4), (-1, 0), 1.2, 1.6, 2.4, "point", "guardhall", bar=True, hand=1, slot=0.25)
    k.door("great stair", (8.2, COURT, -68.3), (-1, 0), 1.11, 1.4, 2.4, "point", "lobby", bar=True, hand=1, slot=0.25)
    k.void(cube(8.2, 17.4, COURT, 24.9, -69.6, -66.8), STONE, "in-lobby")
    k.fit(cube(16.2, 17.5, COURT - 0.1, UPPER, -69.7, -66.7), dict(side="wall_face", top="paving"), "in-lobby")
    span = Frame(12.5, 20.3, -68.2, (1, 0))
    vault = head(2.8, 3.1, "low")
    k.fit(cube(12.5, 13.1, 20.3 + vault[2][1], 24.55, -69.75, -66.6) - tube(span, vault, -0.5, 1.1), dict(side="wall_face", top="step", bottom=DRESS), "in-lobby")
    k.surround(Frame(12.5, 20.3, -68.2, (-1, 0)), 2.8, 3.1, "low", 0.0, "strainer arch", 0.03, vault[2][1], "in-lobby", 0.2, stone=0.3, put=k.fit)
    k.fit(hull([(x, y, z) for x in (12.5, 13.1) for y, z in ((18.9, -66.6), (18.9, -67.02), (22.3, -67.02), (22.75, -66.75), (22.75, -66.6))]), MASS, "in-lobby")
    k.place("arch", "strainer arch", (12.8, 22.6, -68.2), (-1, 0), (2.8, 3.1))
    k.flight("great stair", (9.7, COURT, -68.2), (16.3, UPPER, -68.2), 2.85, 25, "in-lobby", floor=16.8)
    k.void(path([(10.2, COURT + 1.25, -66.79), (13.2, COURT + (UPPER - COURT) * 3.5 / 6.6 + 0.96, -66.79), (16.05, UPPER + 0.86, -66.79)], [(0.055 * math.cos(q), 0.055 * math.sin(q)) for q in np.arange(6) * math.pi / 3], (0, 1, 0), normal=(0, 0, 1)), DRESS, "in-lobby")
    k.door("chapel", (16.75, UPPER, -65.9), (0, -1), 0.9, 0.9, 2.05, "point", "chapel", bar=True, hand=-1, slot=0.25, turn=90)
    k.window("chapel west", (8.2, UPPER, -62.9), (-1, 0), 1.2, 1.9, 3.4, 1.3, 2.5, 4.9, "point", "chapel", seats=False, lights=3, shutters=False)
    k.window("lobby west", (8.2, UPPER, -68.2), (-1, 0), 1.11, 0.5, 1.5, 0.75, 1.2, 2.5, "point", "lobby", seats=False)
    for x in (10.5, 15.1):
        k.window("chapel south %.0f" % x, (x, UPPER, -59.95), (0, 1), k.thick("south", x, UPPER + 2) + 0.45, 0.42, 1.9, 1.3, 1.3, 3.0, "point", "chapel", through=True, seats=False, shell=0.7, into=0.5)
    for x in (9.73, 12.8):
        k.slit("guard hall loop %.0f" % x, (x, COURT, -59.95), (0, 1), k.thick("south", x, COURT + 1.5) + 0.45, 1.25, 1.05, 1.3, 2.1, room="guardhall", through=True, into=0.5)
    k.hearth("guard hall", (17.4, COURT, -64.4), (-1, 0), 1.7, 1.55, 0.62, [(18.12, 20.8, -64.4), (18.12, 33.2, -64.4)], "guardhall", size=(0.5, 0.5))
    k.stack("chapel", 18.12, -64.4, 25.5, 33.4, 0.95, 0.95)
    y = COURT
    k.bench(8.7, 16.2, -66.0, -65.4, y, "guardhall", 0.44, (0.02, 0.02, 0, 0.04))
    k.rail((10.4, y + 1.75, -65.9), (12.1, y + 1.75, -65.9), (0, 1), "guardhall", 0.3)
    k.rail((13.6, y + 1.75, -65.9), (15.2, y + 1.75, -65.9), (0, 1), "guardhall", 0.3)
    lx = 18.9
    k.void(tube(Frame(17.35, y, -62.05, (1, 0)), head(0.76, 2.0, "round"), -0.1, 1.25), dict(side=DRESS, top="step", bottom=DRESS), "in-guardhall-latrine", True)
    k.void(tube(Frame(lx, y, -61.6, (0, -1)), head(0.92, 2.1, "seg"), -0.05, 1.85), STONE, "in-guardhall-latrine", True)
    k.void(tube(Frame(17.4, y, -62.05, (1, 0)), head(0.96, 2.1, "round"), -0.15, 0.21), dict(side=DRESS, top="step", bottom=DRESS), "in-guardhall-latrine", True)
    k.leaf("guard hall latrine", Frame(17.4, y, -62.05, (1, 0)), 0.76, 2.0, "round", 0.14, -1, 76)
    k.rear(Frame(17.4, y, -62.05, (1, 0)), 0.96, 2.1, "guard hall latrine", "guardhall", 0.0, "round")
    out = E + k.thick("east", -63.2, 15.8)
    low = float(k.w.ground(out + 0.4, -63.2)) - LIFT + 0.55
    chute(k, "guard hall", (lx, y, -63.0), [(lx + 0.05, 16.62, -63.2), (out + 0.7, min(low, 15.95), -63.2)], (0, 1), "guardhall-latrine", 0.92, (0.34, 0.34))
    mouth(k, "guard hall", (lx + 0.05, 16.62, -63.2), (out + 0.7, min(low, 15.95), -63.2), out)
    k.slit("guard hall latrine loop", (lx + 0.46, y, -61.95), (1, 0), k.thick("east", -61.95, y + 1.6) + E - lx - 0.46, 0.4, 1.4, 0.4, 1.85, room="guardhall-latrine", through=True, wide=0.1, into=0.45)
    k.lamp("guard hall latrine", (lx - 0.46, y + 1.3, -62.72), (1, 0), "guardhall-latrine")
    k.place("door", "guard hall latrine", (17.4, y, -62.05), (1, 0), (0.74, 1.95))
    k.w.way("guard hall latrine", [(*map(float, k.seat([p])[0]), 0.72, 1.85) for p in ((16.6, y, -62.05), (18.5, y, -62.05), (18.85, y, -62.15))])
    k.room("guard hall latrine", "latrine in the east wall for the guard and the court", [(lx - 0.46, -63.4), (lx + 0.46, -63.4), (lx + 0.46, -61.6), (lx - 0.46, -61.6)], y, 2.1, [("guard hall", (17.4, y, -62.05), 0.74)], None, ["seat over the chute", "loop", "lamp niche"], ["moss basket", "bucket"], True)
    k.room("guard hall", "guard of the Keep door; twelve men at a time", [(8.2, -65.9), (17.4, -65.9), (17.4, -59.95), (8.2, -59.95)], y, 3.9, [("court", (8.2, y, -64.4), 1.6), ("south-east tower", (18.0, y + 0.1, -59.7), 0.98)], (17.3, y, -64.4), ["rib vault on two round piers", "hearth", "stone bench along the north wall", "two peg rails for shields and mail", "two loops to the south", "latrine in the east wall"], ["table with dice and cups", "spear stand", "barrel of arrows", "pallets in the south-west corner"])
    y = UPPER
    k.fit(cube(14.2, 17.5, y - 0.1, y + 0.16, -64.79, -59.85), "step", "in-chapel")
    k.fit(cube(15.5, 17.5, y - 0.1, y + 0.32, -64.6, -61.3), "step", "in-chapel")
    k.fit(cube(16.55, 17.5, y + 0.2, y + 1.2, -63.8, -62.1), DRESS, "in-chapel")
    k.fit(cube(16.43, 17.5, y + 1.19, y + 1.33, -63.92, -61.98), "step", "in-chapel")
    k.niche("reredos", (17.4, y + 1.6, -62.95), (-1, 0), 1.3, 1.9, 0.22, "chapel", "point", frame=False)
    k.fit(cube(17.28, 17.6, y + 1.48, y + 1.6, -63.72, -62.18) + cube(17.12, 17.5, y + 1.62, y + 1.74, -64.05, -63.78) + cube(17.12, 17.5, y + 1.62, y + 1.74, -62.12, -61.85), DRESS, "in-chapel")
    for x in (9.6, 11.4):
        k.niche("saint %.0f" % x, (x, y + 1.4, -65.9), (0, 1), 0.45, 0.9, 0.25, "chapel", "point", frame=False)
        k.fit(cube(x - 0.3, x + 0.3, y + 1.28, y + 1.4, -66.05, -65.78), DRESS, "in-chapel")
    k.niche("piscina", (16.4, y + 1.1, -59.95), (0, -1), 0.42, 0.72, 0.32, "chapel", "point", frame=False)
    k.fit(lathe(16.4, -59.82, [(y + 0.95, 0.12), (y + 1.1, 0.26), (y + 1.16, 0.26)], 10) - lathe(16.4, -59.82, [(y + 1.04, 0.05), (y + 1.2, 0.2)], 10), DRESS, "in-chapel")
    k.niche("aumbry", (17.4, y + 1.25, -64.3), (-1, 0), 0.5, 0.6, 0.25, "chapel", door=True)
    k.bench(8.1, 8.62, -65.6, -60.9, y, "chapel", 0.42, (0, 0.04, 0.02, 0.02))
    k.bench(11.4, 14.0, -60.35, -59.85, y, "chapel", 0.42, (0.02, 0.02, 0.04, 0))
    stoup = Frame(15.65, y + 0.95, -65.9, (0, 1))
    k.fit(hull([stoup(u, v, d) for u, d in ((-0.2, -0.1), (0.2, -0.1), (0.12, 0.24), (-0.12, 0.24)) for v in (0, 0.18)] + [stoup(0, -0.22, 0.0)]) - lathe(15.65, -65.78, [(y + 1.03, 0.06), (y + 1.2, 0.12)], 8), DRESS, "in-chapel")
    for a, b in ((-64.75, -63.6), (-62.3, -59.9)):
        k.fit(cube(14.18, 14.26, y, y + 0.55, a, b) + cube(14.14, 14.3, y + 0.5, y + 0.6, a, b) + cube(14.13, 14.31, y + 0.97, y + 1.07, a, b) + union([cube(14.155, 14.285, y - 0.05, y + 1.05, z - 0.065, z + 0.065) for z in (a + 0.065, b - 0.065)]), WOOD, "in-chapel")
        n = int(round((b - a) / 0.29))
        k.fit(union([cube(14.19, 14.25, y + 0.58, y + 0.99, z - 0.03, z + 0.03) for z in np.linspace(a + 0.065, b - 0.065, n + 1)[1:-1]]), WOOD, "in-chapel")
    z = -64.8
    k.fit(union([cube(x - 0.06, x + 0.06, y - 0.05, y + 1.95, z - 0.06, z + 0.06) for x in (14.22, 15.27, 16.32, 17.36)]), WOOD, "in-chapel")
    k.fit(cube(14.2, 17.5, y - 0.05, y + 1.0, z - 0.03, z + 0.03) + cube(14.12, 17.5, y + 1.88, y + 2.0, z - 0.08, z + 0.08) + cube(14.2, 17.5, y + 0.96, y + 1.06, z - 0.05, z + 0.05), WOOD, "in-chapel")
    k.fit(union([cube(x - 0.03, x + 0.03, y + 1.0, y + 1.92, z - 0.03, z + 0.03) for x in np.arange(14.48, 17.3, 0.2625) if min(abs(x - p) for p in (15.27, 16.32)) > 0.1]), WOOD, "in-chapel")
    k.place("block", "altar", (16.5, y + 1.33, -62.95), (-1, 0), (1.9, 1.0))
    k.room("chapel", "prayer; tonight women and children of the keep", [(8.2, -65.9), (17.4, -65.9), (17.4, -59.95), (8.2, -59.95)], y, 5.1, [("great stair landing", (16.75, y, -66.8), 0.9), ("wall passage to the gate chamber", (8.95, y, -59.95), 0.8)], None, ["two bays of rib vault", "west window of three lights", "two deep south windows", "altar on two steps", "piscina, aumbry and stoup", "stone benches", "low screen before the altar", "side screen that makes a way from the door to the nave"], ["two candle stands", "altar cloth", "blankets and bundles along the benches", "a cradle"])
    k.room("great stair", "way up to chapel, lord's hall and east wall", [(8.2, -69.6), (17.4, -69.6), (17.4, -66.8), (8.2, -66.8)], COURT, 7.9, [("court", (8.2, COURT, -68.3), 1.4), ("tower stair", (8.6, COURT, -69.7), 0.9), ("chapel", (16.75, UPPER, -66.8), 0.9), ("old tower door", (16.9, UPPER, -69.7), 1.05), ("east wall stair", (17.4, UPPER, -68.3), 0.9)], None, ["stone stair of 25 steps", "landing", "west window", "a stone arch that props the chapel wall off the tower"], ["torch rings", "a chest on the landing to push down the stair"], spot=(8.95, -68.2))
    k.door("east wall stair", (17.4, y, -68.3), (1, 0), 0.85, 0.85, 2.0, "point", "lobby", bar=True, hand=-1, slot=0.25, turn=88, frame=False, rear=True)
    k.void(tube(Frame(18.2, y, -68.3, (1, 0)), head(0.95, 2.15, "seg"), -0.1, 2.0), STONE, "in-east-stair", True)
    k.climb("east wall stair", (19.72, y, -67.8), (19.72, 26.0, -62.3), 0.9, 22, "east-stair", 2.3, well=25.2)
    walk = 26.0
    k.fit(cube(19.0, 19.32, walk - 1.2, walk + 0.2, -65.7, -62.0) + cube(20.14, 20.4, walk - 0.6, 26.9, -65.7, -62.2) + cube(20.14, 20.4, walk - 0.5, 27.06, -65.95, -63.72) + cube(19.0, 20.4, walk - 0.5, 27.06, -65.95, -65.62), "rubble", "chapel")
    lean = [(18.95, 27.12), (20.47, 27.0), (20.47, 27.1), (18.95, 27.22)]
    k.fit(skin([[(x, v, z) for x, v in lean] for z in (-65.98, -63.72)], lean), "roof", "chapel")
    k.slabs("east stair", -66.05, -63.65, 18.95, 27.22, 20.5, 27.098, "z", "chapel")


def gatechamber(k):
    y = UPPER
    t = k.thick("south", -10.2, y + 1)
    k.door("gate chamber passage", (-10.2, y, -58.95), (0, -1), 0.62, 0.85, 2.05, "seg", "gate-passage", through=True, reach=0.7, hand=1, turn=86, into=0.35, bar=True, slot=0.25)
    k.void(tube(Frame(-10.68, y, -58.52, (1, 0)), CORBELLED, 0, 8.1), STONE, "in-gate-passage", True)
    k.void(tube(Frame(-2.72, y, -57.85, (1, 0)), head(2.2, 2.75, "low"), 0, 5.4), STONE, "in-gate-chamber", True)
    for x in (-8.3, -6.2, -4.1):
        k.slit("court opening %.0f" % (abs(x) * 10), (x, y, -58.93), (0, -1), 0.66, 0.55, 1.2, 0.5, 1.8, room="gate-passage", through=True, wide=0.25, into=0.35)
    for x in (-1.45, 1.45):
        k.slit("gate chamber loop %.0f" % (x * 10), (x, y, -56.76), (0, 1), k.thick("south", x, y + 1.5) - 2.74, 1.2, 1.0, 0.9, 2.0, room="gate-chamber", through=True, into=0.45)
    for i, (x, z) in enumerate(((-0.95, -57.4), (0.0, -57.65), (0.95, -57.4))):
        k.void(cube(x - 0.15, x + 0.15, 20.0, y + 0.1, z - 0.15, z + 0.15), DRESS, "in-gate-chamber", True)
        k.void(cube(x - 0.19, x + 0.19, y - 0.05, y + 0.1, z - 0.19, z + 0.19), DRESS, "in-gate-chamber")
        oak = cube(-0.183, -0.002, -0.052, -0.004, -0.183, 0.183) + cube(0.002, 0.183, -0.052, 0.0, -0.183, 0.183) + cube(-0.14, 0.14, -0.09, -0.05, -0.05, 0.05) + (lathe(0.0, 0.0, [(-0.006, 0.05), (0.016, 0.047)], 8) - lathe(0.0, 0.0, [(-0.1, 0.028), (0.1, 0.028)], 8))
        spot = (x, y, z)
        if i == 2:
            oak, spot = oak.translate((0, 0, -0.183)).rotate((80, 0, 0)), (1.25, y + 0.002, -58.41)
        k.w.copy("keep/lid/murder hole %d" % (i + 1), oak, WOOD, [(*map(float, k.seat([spot])[0]), 0.0, 0.0, 1.0)])
    k.place("drain", "murder holes", (0, y, -57.4), (0, 1), (0.3, 0.3))
    h = Frame(0.0, y, -56.75, (0, 1))
    k.void(tube(h, head(0.8, 1.0, "seg"), -0.1, 0.42), dict(side="wall_face", top="paving", bottom=DRESS), "in-gate-chamber", True)
    k.void(flue([((0.0, y + 0.8, -56.52), (0.5, 0.26)), ((0.0, y + 1.7, -56.48), (0.28, 0.28)), ((0.0, y + 3.0, -56.48), (0.28, 0.28))]) + drain([(0.0, y + 2.85, -56.48), (0.0, y + 3.0, -55.2)], 0.24, 0.24), "wall_face", "in-gate-chamber", True)
    k.fit(h.box(-0.6, 0.6, 1.0, 1.24, -0.1, 0.14) - tube(h, head(0.8, 1.0, "seg"), -0.3, 0.4) + h.box(-0.6, 0.6, -0.05, 0.05, -0.42, 0.35), DRESS, "in-gate-chamber")
    k.place("hearth", "gate chamber", (0, y, -56.75), (0, -1), (0.8, 1.0))
    k.fit(cube(-2.75, -2.25, y - 0.05, y + 0.55, -57.9, -56.75) - cube(-2.65, -2.35, y + 0.1, y + 1, -57.75, -56.6), DRESS, "in-gate-chamber")
    k.fit(cube(-1.3, 1.56, y - 0.1, y + 0.4, -59.1, -58.55), DRESS, "in-gate-chamber")
    k.fit(cube(-1.34, 1.6, y + 0.39, y + 0.48, -59.1, -58.5), "step", "in-gate-chamber")
    k.fit(cube(-1.2, 0.05, y + 0.47, y + 0.57, -58.86, -58.76), WOOD, "in-gate-chamber")
    k.void(cube(2.6, 3.3, y, y + 2.1, -58.95, -58.09), STONE, "in-gate-stair", True)
    k.fit(cube(2.72, 2.9, y - 0.05, y + 2.15, -59.0, -58.9) + cube(2.72, 2.9, y - 0.05, y + 2.15, -58.14, -58.05) + cube(2.72, 2.9, y + 1.97, y + 2.15, -59.0, -58.05), DRESS, "in-gate-chamber")
    foot = Frame(2.65, y, -58.52, (1, 0))
    k.leaf("gate stair foot", foot, 0.72, 1.98, "flat", 0.0, 1, 84)
    k.bolts(Frame(2.7, y, -58.52, (-1, 0)), 0.84, "gate-chamber", 1.12, 0.02, bar=False)
    k.place("door", "gate stair foot", (2.72, y, -58.52), (1, 0), (0.76, 1.95))
    k.climb("gate stair", (3.1, y, -58.52), (9.2, 25.8, -58.52), 0.86, 21, "gate-stair", 2.3, well=25.0)
    walk = 25.8
    k.fit(cube(5.2, 9.3, walk - 0.9, walk + 0.24, -59.35, -58.93) + cube(5.2, 7.05, walk - 0.9, 27.08, -59.35, -58.93) + cube(5.2, 9.0, walk - 0.6, 26.7, -58.11, -57.84) + cube(5.0, 7.8, walk - 0.5, 26.88, -58.11, -57.84) + hull([(x, v, z) for x in (5.0, 5.45) for z, v in ((-59.35, walk - 0.4), (-57.86, walk - 0.4), (-59.35, 27.2), (-57.86, 26.88))]), "rubble", "chapel")
    lean = [(-59.5, 27.18), (-57.66, 26.78), (-57.66, 26.9), (-59.5, 27.3)]
    k.fit(skin([[(x, v, z) for z, v in lean] for x in (4.98, 7.8)], lean), "roof", "chapel")
    k.slabs("gate stair", 4.9, 7.86, -59.5, 27.3, -57.62, 26.892, "x", "chapel")
    dripstone(k, (6.94, 27.44, -58.94), (7.68, 27.44, -58.94), (0, 0.14), "chapel")
    k.way("gate passage", [(-10.2, y, -59.6, 0.8, 1.9), (-10.2, y, -58.52, 0.88, 2.1), (-2.7, y, -58.52, 0.88, 2.1), (-2.3, y, -58.4, 0.9, 2.1), (-1.8, y, -58.14, 0.68, 2.1), (1.95, y, -58.14, 0.68, 2.1), (2.25, y, -58.5, 0.76, 1.95), (3.1, y, -58.52, 0.76, 1.95)])
    chapelpassage(k)
    k.room("gate chamber", "over the Keep door: stones and hot sand through three holes", [(-2.7, -58.95), (2.7, -58.95), (2.7, -56.75), (-2.7, -56.75)], y, 2.7, [("passage to the court stair", (-2.7, y, -58.5), 0.88), ("gate stair to the wall", (2.7, y, -58.5), 0.86), ("wall passage to the chapel", (2.7, y, -57.25), 0.8)], (0, y, -56.75), ["three holes over the passage", "hearth for hot sand between the loops", "two loops", "stone sand bin", "stone bench"], ["heap of stones", "iron pot on a tripod", "sacks of sand", "spare bowstaves"], True)


def chapelpassage(k):
    y = UPPER
    turn = [(2.4, -57.2), (4.6, -57.14), (6.9, -57.28), (8.95, -57.35), (8.95, -60.2)]
    shape = [(-0.41, 0), (0.41, 0), (0.41, 1.6), (0.28, 1.9), (0.1, 2.06), (-0.12, 2.05), (-0.3, 1.88), (-0.41, 1.58)]
    parts = []
    for i, (a, b) in enumerate(zip(turn, turn[1:])):
        d = np.array(b) - a
        size = float(np.hypot(*d))
        parts.append(tube(Frame(a[0], y, a[1], d / size), shape, -0.02, size + (0.36 if i < 3 else 0.0)))
    k.void(union(parts), STONE, "in-chapel-passage", True)
    k.door("wall passage", (8.95, y, -59.95), (0, 1), 0.7, 0.8, 1.98, "seg", "chapel-passage", through=True, bar=True, hand=-1, turn=88, reach=0.2, into=0.1, slot=0.25)
    for x in (4.2, 7.2):
        k.slit("passage loop %.0f" % x, (x, y, -56.85), (0, 1), k.thick("south", x, y + 1.5) - 2.65, 0.9, 1.05, 0.7, 1.75, room="chapel-passage", through=True, into=0.45)
    for x in (4.1, 5.25):
        rise = 4.2 * (x - 3.1) / 6.1
        k.void(Frame(x, y + rise, -58.9, (0, -1)).box(-0.13, 0.13, 1.15, 1.7, -0.1, 1.2), DRESS, "in-gate-stair", True)
        k.place("slit", "court opening %.0f" % (x * 10), (x, y + rise + 1.15, -59.5), (0, -1), (0.26, 0.55))
    k.way("wall passage to the chapel", [(1.95, y, -57.4, 0.8, 2.0), (2.6, y, -57.2, 0.8, 1.95), (4.6, y, -57.14, 0.8, 1.95), (6.9, y, -57.28, 0.8, 1.95), (8.9, y, -57.4, 0.8, 1.95), (8.95, y, -61.4, 0.8, 1.95)])


def tower(k):
    x0, x1, z0, z1, top = 4.9, 20.3, -83.3, -69.7, FLOORS[5]
    ring = lambda y, g: [(x0 - g, y, z0 - g), (x1 + g, y, z0 - g), (x1 + g, y, z1 + g), (x0 - g, y, z1 + g)]
    flat = [(0, 0), (1, 0), (1, 1), (0, 1)]
    k.mass(skin([ring(9.5, 0.42), ring(17.6, 0.42), ring(18.5, 0.13), ring(27.2, 0.11), ring(27.46, -0.05), ring(28.5, -0.05)], flat), dict(side="lower_course", top="wall_top", bottom="rubble"), "tower-old")
    k.mass(skin([ring(27.0, -0.02), ring(37.0, 0.0), ring(37.05, 0.07), ring(37.25, 0.07), ring(37.45, -0.15), ring(top + 0.02, -0.15)], flat), MASS, "tower")
    for sx, cx in ((-1, x0), (1, x1)):
        for sz, cz in ((-1, z0), (1, z1)):
            q = lambda y, g, w: [(cx + sx * g, y, cz + sz * g), (cx - sx * w, y, cz + sz * g), (cx - sx * w, y, cz - sz * w), (cx + sx * g, y, cz - sz * w)]
            k.mass(skin([q(12, 0.5, 1.75), q(17.7, 0.5, 1.75), q(18.5, 0.3, 1.7), q(25.7, 0.28, 1.7), q(26.75, 0.05, 1.62)], flat), dict(side="lower_course", top="wall_top", bottom="rubble"), "tower-old")
    for lo, hi, tip in ((26.0, 39.9, 40.35),):
        k.mass(cube(17.85, x1 + PIER, lo, hi, -72.15, z1 + PIER) + hull([(x, hi, z) for x in (17.85, x1 + PIER) for z in (-72.15, z1 + PIER)] + [(x, tip, z) for x in (18.0, x1) for z in (-72.0, z1)]), MASS, "tower")
    for sx, cx, sz, cz in ((-1, x0, -1, z0), (1, x1, -1, z0), (-1, x0, 1, z1)):
        q = lambda y, g: [(cx + sx * g, y, cz + sz * g), (cx - sx * 1.55, y, cz + sz * g), (cx - sx * 1.55, y, cz - sz * 1.55), (cx + sx * g, y, cz - sz * 1.55)]
        k.mass(skin([q(27.3, 0.13), q(35.5, 0.13), q(35.95, -0.06)], flat), MASS, "tower")
    for cx, cz, nx, nz in ((12.6, z0, 0, -1), (13.4, z1, 0, 1), (x1, -78.4, 1, 0)):
        q = lambda y, g: [(cx + nz * 0.48 * s + nx * v, y, cz + nx * 0.48 * s + nz * v) for s, v in ((-1, -0.3), (1, -0.3), (1, g), (-1, g))]
        k.mass(skin([q(27.3, 0.13), q(35.3, 0.13), q(35.75, -0.06)], flat), MASS, "tower")
    c = np.array(STAIR)
    walls = [2.7, 2.7, 2.5, 2.3, 2.3]
    def room(level, low, high, grow=0.0):
        t = walls[level]
        a = 1.9 + (2.7 - t)
        inside = cube(x0 + t, x1 - t, low, high, z0 + t, z1 - t)
        px, pz = x0 + t, z1 - t
        wedge = skin([[(px - 1, y, pz + 1), (px + a, y, pz + 1), (px + a, y, pz), (px, y, pz - a), (px - 1, y, pz - a)] for y in (low - 1, high + 1)], [(0, 0), (1, 0), (1, 1), (0.5, 2), (0, 2)])
        return inside - wedge - cube(CROSS[0], CROSS[1], low - 1, high + 1, z0, z1) if level < 4 else inside - wedge
    corner = skin([[(6.6, y, -71.4), (9.5, y, -71.4), (9.5, y, -72.4), (7.6, y, -74.3), (6.6, y, -74.3)] for y in (16, 23)], [(0, 0), (1, 0), (1, 1), (0.5, 2), (0, 2)])
    k.groin(x0 + 2.7, CROSS[0], z0 + 2.7, z1 - 2.7, 1, 2, FLOORS[0], 18.9, 2.5, "armoury", corner, style="plain", fine=12)
    k.groin(CROSS[1], x1 - 2.7, z0 + 2.7, z1 - 2.7, 1, 2, FLOORS[0], 18.9, 2.5, "armoury", style="plain", fine=12)
    names = ["armoury", "lords-hall", "great-chamber", "bedchamber", "watchroom"]
    for i in (1, 2, 3):
        k.void(room(i, FLOORS[i], FLOORS[i + 1]), dict(side="wall_face", top="paving" if i == 1 else "timber"), "in-" + names[i])
    t = [1.45 * math.cos(BOW * i / 9) - 0.45 for i in range(10)]
    t = [-u for u in t[:-1]] + [0.0] + t[:-1][::-1]
    t4 = walls[4]
    hx = z1 - z0 - 2 * t4
    arc = [(hx / 2 * u, 38.5 + 3.8 * crown(u)) for u in t]
    zc = (z0 + z1) / 2
    k.void(room(4, FLOORS[4], 38.51) + skin([[(x, v, zc + u) for u, v in arc] for x in (x0 + t4, x1 - t4)], arc) - skin([[(6.6, y, -71.0), (9.6, y, -71.0), (9.6, y, -72.0), (7.2, y, -74.4), (6.6, y, -74.4)] for y in (36, 43)], [(0, 0), (1, 0), (1, 1), (0.5, 2), (0, 2)]), STONE, "in-watchroom")
    t = -np.cos(np.linspace(0, math.pi, 15))
    base = [(3.1 * u, 13.4 + 2.2 * math.sqrt(1 - u * u)) for u in t]
    vault = lambda g: cube(8.4 - g, 16.8 + g, 11.8 - g, 13.41, -80.0 - g, -73.8 + g) + skin([[(x, v + g, -76.9 + u * (1 + g / 3)) for u, v in base] for x in (8.4 - g, 16.8 + g)], base)
    k.void(vault(0), dict(side="cut", top="cut", bottom="rubble"), "in-strongroom", vault(0.12))
    start = math.atan2(-1, 1)
    k.spiral("tower stair", c[0], c[1], 1.1, 11.8, 12, start, turn=1, room="tower-stair", rise=[0.2] * 26 + [t for t in TREADS for _ in range(26)])
    k.rest.append(lathe(c[0], c[1], [(11.7, 1.2), (17, 1.2)], 20))
    for i, y in enumerate([11.8] + FLOORS[:5]):
        f = (1, -1)
        o = c + unit(f) * 0.95
        thick = 1.35 if i else 2.4
        kind = "round" if i < 3 else "point"
        if i < 1:
            k.door("tower stair to strongroom", (o[0], y, o[1]), f, thick, 0.85, 1.95, kind, "tower-stair", through=False, bar=True, slot=1.3, hand=-1, turn=20)
        else:
            t = walls[i - 1]
            far = ((x0 + t + 1.9 + 2.7 - t) - (z1 - t) - (c[0] - c[1])) / math.sqrt(2)
            at = c + unit(f) * far
            k.door("tower stair to " + names[i - 1], (at[0], y, at[1]), (-1, 1), far - 0.95, 0.88, 2.08, kind, names[i - 1], bar=True, slot=0.25, hand=1 if i > 1 else -1, turn=86, frame=False, rear=True, mark=-0.32)
            if i == 5:
                k.void(tube(Frame(at[0], y, at[1], (-1, 1)), head(1.0, 2.2, "point"), -1.0, -0.25), STONE, "in-watchroom")
    k.rest.append(Frame(c[0] + 0.6, 11.8, c[1] - 0.6, (1, -1)).box(-0.6, 0.6, -0.1, 2.2, 0, 3.4))
    for y in (21.2, 23.8, 29.0, 34.2, 39.4):
        k.slit("tower stair light %.0f" % y, (6.12, lifted(y), -71.95), (-1, 0), 1.22 if y < 37 else 1.07, 0.75, 1.0, 0.55, 1.95, room="tower-stair")
    foot = COURT + 0.58
    plan_ = [(7.64, -71.21), (8.02, -72.05), (9.7, -71.35), (9.7, -70.75), (8.5, -70.75)]
    k.void(skin([[(x, y, z) for x, z in plan_] for y in (foot, foot + 2.12)], plan_), dict(side="wall_face", top="step", bottom=DRESS), "in-tower-stair")
    k.door("tower stair foot", (9.1, foot, -70.8), (0, 1), 1.2, 0.85, 2.0, "round", "tower-stair", bar=True, hand=1, turn=86, into=0.14)
    k.fit(cube(8.46, 9.76, COURT - 0.1, COURT + 0.21, -69.7, -69.03) + cube(8.5, 9.7, COURT - 0.1, COURT + 0.4, -69.7, -69.33), "step", "in-lobby")
    k.door("old tower door", (16.9, FLOORS[1], z1 - 2.7), (0, 1), 2.7, 1.05, 2.1, "round", "lords-hall", bar=True, hand=-1)
    k.fit(union([cube(16.3, 17.5, UPPER - 0.1, FLOORS[1] - 0.15 * (i + 1), z1 - 0.01, z1 + 0.28 * (i + 1)) for i in range(3)]), "step", "in-lobby")
    fires = {2: (("great chamber", x0 + 2.5, -79.1, (1, 0), 1.7), ("great chamber east", 15.0, z0 + 2.5, (0, 1), 1.2)), 3: (("bedchamber", 10.0, z0 + 2.3, (0, 1), 1.4), ("bedchamber east", 15.4, z0 + 2.3, (0, 1), 1.2)), 4: (("watchroom", 11.2, z0 + 2.3, (0, 1), 0.95),)}
    slabs = {}
    for i in (2, 3, 4):
        y = FLOORS[i]
        g = walls[i] - 0.12
        zs = np.arange(z0 + walls[i] + 0.3, z1 - walls[i], 0.46)
        bar_ = lambda a, b: beam((a[0], y - 0.21, a[1]), (b[0], y - 0.21, b[1]), 0.14, 0.25)
        open_, gone, trim = [], [], []
        for name, px, pz, face, wide in fires[i]:
            half, below = wide / 2 + 0.35, walls[i - 1] - walls[i]
            if face[0]:
                lo, hi = max(z for z in zs if z <= pz - half - 0.07), min(z for z in zs if z >= pz + half + 0.07)
                slabs[name] = 0.68
                open_.append(cube(px - 0.3, px + 0.68, y - 1, y + 1, pz - half, pz + half))
                gone.append(cube(px - 0.6, px + 0.7, y - 1, y + 1, lo + 0.1, hi - 0.1))
                trim.append(bar_((px + 0.7, lo + 0.03), (px + 0.7, hi - 0.03)))
            else:
                next_ = min(z for z in zs + (0.0 if px < 12.6 else 0.19) if z > pz + 0.6)
                near = next_ - pz < 0.8
                slabs[name] = next_ - pz - 0.02 if near else 0.68
                open_.append(cube(px - half, px + half, y - 1, y + 1, pz - 0.3, pz + slabs[name]))
                gone.append(cube(px - half - 0.05, px + half + 0.05, y - 1, y + 1, pz - 0.6, next_ - 0.1))
                trim += [bar_((px + s * (half + 0.05), pz - 0.1), (px + s * (half + 0.05), next_ - 0.03)) for s in (-1, 1)]
                if not near:
                    trim.append(bar_((px - half - 0.05, pz + 0.7), (px + half + 0.05, pz + 0.7)))
            for s in (-1, 1):
                u = s * (wide / 2 - 0.05)
                k.corbel(px + (below if face[0] else u), y - 0.16, pz + (u if face[0] else below), face, 0.25, 0.4 if below < 0.1 else 0.36, 0.34, names[i - 1])
        k.boards(x0 + g, x1 - g, z0 + g, z1 - g, y, "z", names[i], union(open_) + lathe(c[0], c[1], [(y - 1, 1.5), (y + 1, 1.5)], 20) + (cube(CROSS[0] + 0.12, CROSS[1] - 0.12, y - 1, y + 1, z0, z1) if i < 4 else Manifold()))
        lx, lz = 9.6, -79.6
        lid = lambda a, lo, hi: cube(lx - a, lx + a, y + lo, y + hi, lz - a, lz + a)
        k.bite(lid(0.4, -0.2, 0.02) + lid(0.46, -0.05, 0.02), WOOD, "in-" + names[i - 1])
        ring = lathe(lx + 0.3, lz, [(y + 0.0, 0.075), (y + 0.032, 0.07)], 8) - lathe(lx + 0.3, lz, [(y - 0.1, 0.045), (y + 0.1, 0.045)], 8)
        k.late_fit.append((lid(0.465, -0.055, 0.012) + union([cube(lx - 0.36, lx + 0.36, y - 0.1, y - 0.045, lz + a - 0.05, lz + a + 0.05) for a in (-0.24, 0.24)]) + ring, WOOD, "in-" + names[i]))
        k.place("hatch", "load hatch " + names[i], (lx, y, lz), (0, 1), (0.8, 0.8))
        lo, hi = max(z for z in zs if z <= lz - 0.45), min(z for z in zs if z >= lz + 0.45)
        trim += [bar_((lx + a, lo + 0.03), (lx + a, hi - 0.03)) for a in (-0.47, 0.47)]
        joists = []
        for z in zs:
            for a, b, off in ((max(x0 + walls[i], z + 79.2 + walls[i - 1]) - 0.22, CROSS[0] + 0.3, 0.0), (CROSS[1] - 0.3, x1 - walls[i] + 0.2, 0.19)):
                if z + off < z1 - walls[i]:
                    cuts = ((a, lx - 0.43), (lx + 0.43, b)) if off == 0.0 and abs(z - lz) < 0.45 else ((a, b),)
                    joists += [bar_((p, z + off), (q, z + off)) for p, q in cuts]
        k.fit(union(joists) - union(gone) + union(trim), WOOD, "in-" + names[i - 1])
    crosswall(k, x0, x1, z0, z1, walls, names)
    lamps(k)
    parapet(k, x0, x1, z0, z1, top)
    look = dict(south=(0, 1), north=(0, -1), west=(-1, 0), east=(1, 0))
    spot = lambda side, at, t: dict(south=(at, z1 - t), north=(at, z0 + t), west=(x0 + t, at), east=(x1 - t, at))[side]
    y = FLOORS[1]
    k.window("lords-hall north", (9.8, y, z0 + 2.7), (0, -1), k.thick("north", 9.8, y + 2) + 2.0, 0.95, 1.65, 1.1, 1.7, 2.75, "point", "lords-hall", through=True, shell=0.7, into=0.5)
    k.window("lords-hall east", (x1 - 2.7, y, -76.6), (1, 0), k.thick("east", -76.6, y + 2) + E - x1 + 2.7, 0.95, 1.65, 1.1, 1.7, 2.75, "point", "lords-hall", through=True, shell=0.7, into=0.5)
    for i, spots in ((2, [("south", 11.2), ("south", 15.6), ("west", -76.4), ("east", -77.3), ("north", 10.2)]), (3, [("south", 11.0), ("south", 15.3), ("west", -76.0), ("east", -77.4)]), (4, [("south", 10.8), ("south", 16.0), ("west", -76.6), ("east", -74.8), ("east", -79.4), ("north", 8.3), ("north", 13.65)])):
        t = walls[i]
        for side, at in spots:
            p = spot(side, at, t)
            name = "%s %s %.0f" % (names[i], side, abs(at))
            if i == 4:
                k.slit(name, (p[0], FLOORS[i], p[1]), look[side], t - 0.15, room=names[i])
                if side in ("south", "north"):
                    k.void(tube(Frame(p[0], FLOORS[i], p[1], look[side]), head(1.1, 2.2, "seg", 4), -0.8, -0.25), STONE, "in-watchroom")
            elif (i, side) == (2, "west"):
                y, q = FLOORS[2], Frame(x0, 25.55, at, (-1, 0))
                eye = Frame(p[0], y + 1.0, at, (-1, 0))
                k.void(hull([eye(u, v, -0.3) for u in (-0.5, 0.5) for v in (0.0, 1.3)] + [eye(u, v, 0.35) for u in (-0.42, 0.42) for v in (-0.2, 1.05)] + [q(u, v, 0.4) for u in (-0.22, 0.22) for v in (-0.12, 0.75)]), dict(side=DRESS, top="step", bottom=DRESS), "in-" + names[i])
                k.rear(eye.moved(v=0.0), 1.0, 1.3, "squint", names[i], 0.0, "flat")
                k.surround(q, 0.45, 0.8, "flat", 0.0, "squint into the hall", 0.04, put=k.fit)
                k.leaf("squint shutter", eye, 0.8, 1.2, "flat", 0.02, 1, 100, 0.03, False, True)
                k.place("arch", "squint into the hall", q(0, 0.2, 0), (-1, 0), (0.45, 0.8))
            else:
                f = k.window(name, (p[0], FLOORS[i], p[1]), look[side], t, 0.95 if i == 2 else 0.6, 1.9 if i == 2 else 1.5, 1.15, 1.6, 2.9, "point" if i == 2 else "seg", names[i], lights=2 if (i, side) in ((2, "east"), (2, "north")) else 1, rear=i != 3)
                if (i, side) == (2, "south"):
                    k.grille(name, f.moved(v=1.15), 0.95, 1.9, "point", t - 0.13, [0.16 * n for n in range(-2, 3)], (0.4, 0.8, 1.2, 1.6))
                elif i == 2:
                    k.grille(name, f.moved(v=1.15), 0.95, 1.9, "point", t - 0.27, (-0.265, 0.265), (0.35, 0.7, 1.05))
    k.slit("armoury high light", (9.83, FLOORS[0] + 2.3, z0 + 2.7), (0, -1), k.thick("north", 9.83, 20.5) + 2.0, 0.8, 1.1, 1.0, 1.85, room="armoury", through=True, into=0.5)
    k.slit("armoury loop east", (x1 - 2.7, FLOORS[0], -78.7), (1, 0), k.thick("east", -78.7, 18.5) + E - x1 + 2.7, 1.1, 1.1, 1.2, 2.0, room="armoury", through=True, into=0.5)
    k.hearth("lords hall", (x0 + 2.7, FLOORS[1], -77.4), (1, 0), 2.0, 1.9, 0.8, [(6.3, 26.2, -77.4), (6.3, 46.6, -77.9)], "lords-hall", size=(0.6, 0.6), hood=0, kind="round", stone=(0.28, 0.33))
    k.hearth("great chamber", (x0 + 2.5, FLOORS[2], -79.1), (1, 0), 1.7, 1.6, 0.7, [(6.3, 31.4, -79.1), (6.3, 46.6, -78.7)], "great-chamber", size=(0.55, 0.55), slab=slabs["great chamber"])
    k.hearth("bedchamber", (10.0, FLOORS[3], z0 + 2.3), (0, 1), 1.4, 1.4, 0.6, [(10.0, 36.4, z0 + 1.2), (10.0, 46.4, z0 + 1.2)], "bedchamber", size=(0.5, 0.4), slab=slabs["bedchamber"], hood=0, kind="flat")
    k.hearth("lords hall east", (15.2, FLOORS[1], z0 + 2.7), (0, 1), 1.2, 1.35, 0.55, [(16.95, 25.8, -82.1), (16.95, 46.3, -82.1)], "lords-hall", hood=0.42)
    k.hearth("great chamber east", (15.0, FLOORS[2], z0 + 2.5), (0, 1), 1.2, 1.35, 0.55, [(16.2, 30.8, -82.1), (16.2, 46.3, -82.1)], "great-chamber", hood=0, kind="flat", slab=slabs["great chamber east"])
    k.hearth("bedchamber east", (15.4, FLOORS[3], z0 + 2.3), (0, 1), 1.2, 1.35, 0.55, [(15.45, 36.2, -82.1), (15.45, 46.3, -82.1)], "bedchamber", slab=slabs["bedchamber east"], hood=0, kind="flat")
    k.hearth("watchroom", (11.2, FLOORS[4], z0 + 2.3), (0, 1), 0.95, 1.2, 0.45, [(10.72, 40.4, -82.1), (10.72, 46.4, -82.1)], "watchroom", hood=0.3, slab=slabs["watchroom"])
    k.stack("tower west", 6.3, -78.3, 42.5, 46.8, 1.1, 1.9, put=k.fit)
    k.stack("tower north", 10.36, z0 + 1.2, 42.5, 46.6, 1.6, 0.85, put=k.fit)
    k.stack("tower north-east", 16.2, z0 + 1.2, 42.5, 46.5, 2.35, 0.85, put=k.fit)
    for x, z, a, b in ((6.3, -78.3, 1.1, 1.9), (10.36, z0 + 1.2, 1.6, 0.85), (16.2, z0 + 1.2, 2.35, 0.85)):
        k.fit(cube(x - a / 2 - 0.16, x + a / 2 + 0.16, FLOORS[5] - 0.2, FLOORS[5] + 0.17, z - b / 2 - 0.16, z + b / 2 + 0.16), "lead", "tower-top")
    latrines(k)
    towerrooms(k, x0, x1, z0, z1, walls)
    walkdoor(k, x1)
    scars(k, x0, x1, z0, z1)


def latrines(k):
    x = 18.85
    out = N - k.thick("north", x, 13.2)
    shaft = (x, -82.55)
    route = [(x, 19.0, shaft[1]), (x, 15.4, out - 1.55)]
    for i, name, inner, end in ((1, "lords hall", 17.6, -81.55), (2, "great chamber", 17.8, -81.75), (3, "bedchamber", 18.0, -82.6)):
        y = FLOORS[i]
        room = name.replace(" ", "-") + "-latrine"
        k.void(tube(Frame(inner - 0.1, y, -80.1, (1, 0)), head(0.74, 2.05, "round"), -0.05, 1.02), dict(side=DRESS, top="step", bottom=DRESS), "in-" + room)
        k.void(cube(18.35, 19.35, y, y + 1.9, end, -79.72) + tube(Frame(x, y, end, (0, 1)), head(1.0, 2.4, "round"), 0, -79.72 - end), STONE, "in-" + room, True)
        k.void(tube(Frame(inner, y, -80.1, (1, 0)), head(0.94, 2.15, "round"), -0.15, 0.21), dict(side=DRESS, top="step", bottom=DRESS), "in-" + room, True)
        k.rear(Frame(inner, y, -80.1, (1, 0)), 0.94, 2.15, name + " latrine", name.replace(" ", "-"), 0.0, "round")
        k.leaf(name + " latrine", Frame(inner, y, -80.1, (1, 0)), 0.74, 2.05, "round", 0.14, -1, [0, 74, 30, 85][i])
        way = [(x, y - 2.0, shaft[1])] + route if i < 3 else route
        chute(k, name, (x, y, end + 0.42), way, (0, 1), room, 1.0, (0.34, 0.34))
        if i == 3:
            k.slit(name + " latrine loop", (x, y, end), (0, -1), end + 83.32, 0.4, 1.45, 0.4, 1.95, room=room, wide=0.1)
        if i == 2:
            k.slit(name + " latrine loop", (19.35, y, -81.15), (1, 0), 1.03, 0.4, 1.45, 0.4, 1.95, room=room, wide=0.1)
        k.lamp(name + " latrine", (18.35, y + 1.25, -80.95), (1, 0), room)
        k.place("door", name + " latrine", (inner, y, -80.1), (1, 0), (0.72, 1.92))
        k.room(name + " latrine", "latrine in the thickness of the wall", [(18.35, end), (19.35, end), (19.35, -79.72), (18.35, -79.72)], y, 2.15, [(name, (inner, y, -80.1), 0.72)], None, ["seat over the chute"], ["moss basket", "water jug"], True)


def towerrooms(k, x0, x1, z0, z1, walls):
    y = FLOORS[0]
    e = x1 - 2.7
    bend, end = (8.86, -74.6), (11.1, -72.36)
    way = Frame(9.33, y, -74.13, (1, -1))
    board = lambda f, a, b, h: f.box(a, b, -0.05, h, -0.03, 0.03) + union([f.box(a, b, v - 0.06, v + 0.06, -0.075, 0.0) for v in (0.35, 1.3, h - 0.12)])
    k.fit(board(Frame(bend[0], y, (bend[1] + z0 + 2.65) / 2, (1, 0)), -(bend[1] - z0 - 2.65) / 2, (bend[1] - z0 - 2.65) / 2, 2.4), WOOD, "in-armoury")
    k.fit(board(way, -2.55, 0.72, 2.4) - way.box(-0.5, 0.5, -0.1, 2.02, -0.3, 0.3), WOOD, "in-armoury")
    for u in (-2.45, -1.45, -0.56, 0.56):
        k.fit(way.box(u - 0.06, u + 0.06, -0.05, 2.45, -0.09, 0.05), WOOD, "in-armoury")
    for z in (-80.5, -79.0, -77.5, -76.0, bend[1]):
        k.fit(cube(bend[0] - 0.09, bend[0] + 0.05, y - 0.05, y + 2.45, z - 0.06, z + 0.06), WOOD, "in-armoury")
    k.leaf("armoury partition", Frame(9.33, y, -74.13, (-1, 1)), 0.86, 1.96, "flat", -0.06, -1, 92)
    k.bolts(way, 0.93, "armoury", gap=0.08, side=-1)
    k.place("door", "armoury partition", way(0, 0, 0), (1, -1), (0.93, 2.0))
    k.rail((10.3, y + 1.7, z0 + 2.7), (11.95, y + 1.7, z0 + 2.7), (0, 1), "armoury", 0.25)
    k.rail((14.0, y + 1.5, z0 + 2.7), (17.0, y + 1.5, z0 + 2.7), (0, 1), "armoury", 0.25)
    for a, b, back, front in ((13.9, 15.4, -72.3, -72.95), (14.2, 15.7, -80.7, -80.05)):
        p, q = min(back, front), max(back, front)
        k.fit(cube(a, b, y - 0.05, y + 0.85, *sorted((front, front + (0.08 if front < back else -0.08)))) + cube(a, a + 0.08, y - 0.05, y + 0.85, p, q) + cube(b - 0.08, b, y - 0.05, y + 0.85, p, q), WOOD, "in-armoury")
    wx, wz = 16.78, -73.02
    k.void(lathe(wx, wz, [(-4.0, 0.44), (y + 0.1, 0.44)], 14), "cut", "in-well", lathe(wx, wz, [(-4.0, 0.44), (y - 0.2, 0.44)], 14))
    k.fit(lathe(wx, wz, [(y - 0.1, 0.68), (y + 0.68, 0.65), (y + 0.7, 0.69), (y + 0.8, 0.66)], 14) - lathe(wx, wz, [(y - 0.2, 0.44), (y + 1.1, 0.44)], 14), DRESS, "in-armoury")
    k.fit(beam((wx - 0.95, y + 2.05, wz + 0.8), (wx + 1.0, y + 2.05, wz - 0.95), 0.15, 0.18) + drum((wx - 0.06, y + 1.86, wz + 0.06), (wx + 0.06, y + 1.86, wz - 0.06), 0.14, 10), WOOD, "in-armoury")
    k.fit(cube(16.3, 17.7, y - 0.05, y + 0.18, -72.42, -72.3), "step", "in-armoury")
    k.place("well", "tower well", (wx, y + 0.8, wz), (0, 1), (0.88, 20))
    for h in (0.45, 1.05, 1.65):
        k.fit(cube(e - 0.55, e + 0.1, y + h, y + h + 0.07, -77.7, -74.3), WOOD, "in-armoury")
    for z in (-77.7, -76.0, -74.3):
        k.fit(cube(e - 0.55, e + 0.1, y - 0.05, y + 1.95, z - 0.05, z + 0.05), WOOD, "in-armoury")
    for h in (0.5, 1.1):
        k.fit(cube(CROSS[0] - 0.42, CROSS[0] + 0.1, y + h, y + h + 0.07, -80.2, -77.2), WOOD, "in-armoury")
    for z in (-80.2, -78.7, -77.2):
        k.fit(cube(CROSS[0] - 0.42, CROSS[0] + 0.1, y - 0.05, y + 1.35, z - 0.05, z + 0.05), WOOD, "in-armoury")
    k.room("armoury west", "bows, arrows and bolts, handed out through the hall door", [(7.6, -80.6), (12.05, -80.6), (12.05, -72.4), (9.5, -72.4), (7.6, -74.3)], y, 4.4, [("tower stair", (8.8, y, -73.6), 0.85), ("hall dais", (7.6, y + 0.28, -79.8), 0.95), ("armoury east", (12.05, y, -73.5), 0.85)], None, ["two bays of plain vault", "shelves on the cross wall", "peg rail", "high light to the north", "lamp niche", "board wall with a barred door that keeps the lord's way to the stair apart"], ["bundles of arrows, being carried out", "crossbow on a trestle", "baskets of bolts"], True)
    k.room("armoury east", "mail, helmets and shields behind a barred door", [(13.15, -80.6), (17.6, -80.6), (17.6, -72.4), (13.15, -72.4)], y, 4.4, [("armoury west", (13.15, y, -73.5), 0.85)], None, ["two bays of plain vault", "open shelves", "two arrow bins", "peg rail", "loop to the east", "the tower's own well with a pulley beam"], ["mail on the pegs", "grindstone", "oil jar", "a smith's small anvil"], True)
    y = 11.8
    k.fit(cube(8.2, 16.9, y - 0.1, y + 0.42, -80.1, -79.35), "step", "in-strongroom")
    k.niche("strongroom niche 1", (16.8, y + 0.9, -78.2), (-1, 0), 0.7, 0.8, 0.45, "strongroom", door=True)
    k.niche("strongroom niche 2", (16.8, y + 0.9, -76.6), (-1, 0), 0.7, 0.8, 0.45, "strongroom", door=True)
    round_ = [(3.25 * u, 13.4 + 2.35 * math.sqrt(1 - u * u)) for u in np.linspace(-1, 1, 13)]
    keep_ = cube(13.0, 17.1, y - 0.2, 13.41, -80.1, -73.6) + skin([[(x, v, -76.9 + u) for u, v in round_] for x in (13.0, 17.1)], round_)
    k.fit((cube(13.68, 17.0, y - 0.1, 16.5, -75.85, -75.5) + cube(13.68, 14.03, y - 0.1, 16.5, -75.6, -73.6) - cube(13, 15, y, y + 1.82, -74.98, -74.2)) ^ keep_, "wall_face", "in-strongroom")
    k.fit(cube(14.9, 16.9, y - 0.1, y + 0.42, -74.35, -73.7), "step", "in-strongroom")
    k.leaf("cell", Frame(13.68, y, -74.59, (1, 0)), 0.80, 1.84, "flat", 0.0, 1, 100)
    k.bolts(Frame(13.68, y, -74.59, (-1, 0)), 0.78, "strongroom", gap=0.12, side=-1)
    k.place("door", "cell", (13.68, y, -74.59), (-1, 0), (0.78, 1.82))
    t = np.linspace(-1, 1, 13)
    out = [(3.25 * u, 13.4 + 2.35 * math.sqrt(1 - u * u)) for u in t]
    low = [(2.78 * u, 13.4 + 1.86 * math.sqrt(1 - u * u)) for u in t]
    out, low = [(-3.25, y - 0.2)] + out + [(3.25, y - 0.2)], [(-2.78, y - 0.4)] + low + [(2.78, y - 0.4)]
    arch_ = lambda q, a, b: skin([[(x, v, -76.9 + u) for u, v in q] for x in (a, b)], q)
    k.fit(arch_(out, *CROSS) - arch_(low, CROSS[0] - 1, CROSS[1] + 1), DRESS, "in-strongroom")
    k.place("arch", "arch under the cross wall", (12.6, y, -76.9), (1, 0), (5.5, 3.4))
    k.room("strongroom", "money, deeds and one prisoner's cell, under the tower", [(8.4, -80), (16.8, -80), (16.8, -73.8), (8.4, -73.8)], y, 3.8, [("tower stair", (9.0, y, -73.8), 0.85)], None, ["stone shelf along the north wall", "two barred niches", "stone arch that carries the cross wall", "cell of stone with an oak door and a stone bed"], ["two iron-bound chests", "ledgers", "a bucket and straw in the cell"], True)
    y = FLOORS[1]
    k.trap("well eye", 15.4, -74.45, y, 0.4, 21.05, "lords-hall", "armoury", bar=True)
    k.fit(cube(14.86, 15.94, 21.2, 21.6, -74.99, -73.91), DRESS, "in-armoury")
    k.fit(beam((12.95, 25.0, -74.45), (17.8, 25.0, -74.45), 0.16, 0.18) + drum((15.4, 24.83, -74.51), (15.4, 24.83, -74.39), 0.13, 10) + cube(15.36, 15.44, 24.8, 24.95, -74.55, -74.35), WOOD, "in-lords-hall")
    k.ladder("well eye ladder", (14.9, FLOORS[0], -74.45), (15.74, 21.95, -74.45))
    for x in (10.7, 16.4):
        k.fit(beam((x, 26.86, -81.0), (x, 26.86, -72.0), 0.3, 0.4, chamfer=0.03), WOOD, "in-lords-hall")
        for z, face in ((-80.6, 1), (-72.4, -1)):
            k.corbel(x, 26.68, z, (0, face), 0.36, 0.34, 0.4, "lords-hall")
    k.niche("lords cupboard", (CROSS[0], y + 0.95, -79.4), (-1, 0), 0.9, 0.95, 0.5, "lords-hall", shelf=0.45, door=True)
    k.niche("lords laver", (e, y + 1.0, -74.9), (-1, 0), 0.7, 1.05, 0.42, "lords-hall", "point")
    k.fit(Frame(e, y + 1.0, -74.9, (-1, 0)).box(-0.38, 0.38, -0.2, 0.09, -0.45, 0.1) - Frame(e, y + 1.0, -74.9, (-1, 0)).box(-0.28, 0.28, -0.02, 0.3, -0.34, 0.02), DRESS, "in-lords-hall")
    out = E + k.thick("east", -74.9, 22.9)
    k.bite(drain([(17.86, 23.17, -74.9), (18.2, 23.1, -74.9)], 0.07, 0.07), DRESS, "in-lords-hall")
    k.void(drain([(18.1, 23.12, -74.9), (out + 0.3, 22.85, -74.9)], 0.08, 0.08), DRESS, "in-lords-hall", True)
    k.mass(cube(out - 0.25, out + 0.3, 22.68, 22.78, -75.0, -74.8), DRESS, "dressing")
    k.place("spout", "lord's basin outlet", (out + 0.2, 22.85, -74.9), (1, 0), (0.08, 0.08))
    k.bench(13.3, 15.8, -72.85, -72.35, y, "lords-hall", 0.45, (0.02, 0.02, 0.04, 0))
    k.niche("lords lamp", (7.6, y + 1.5, -75.4), (1, 0), 0.3, 0.45, 0.28, "lords-hall", "point", frame=False)
    k.room("lord's hall west", "council of the captains", [(7.6, -80.6), (12.05, -80.6), (12.05, -72.4), (9.5, -72.4), (7.6, -74.3)], y, 4.7, [("tower stair", (8.8, y, -73.6), 0.85), ("arch to the east half", (12.05, y, -76.5), 2.4)], (7.7, y, -77.4), ["hooded hearth", "deep window room with seats", "wall cupboard", "lamp niche", "wide arch that two oak leaves close from the east side"], ["table with a map and candles", "six chairs", "hangings on the south wall", "a bench by the arch"])
    k.room("lord's hall east", "where the lord hears people; the last place held on this floor", [(13.15, -80.6), (17.6, -80.6), (17.6, -72.4), (13.15, -72.4)], y, 4.7, [("arch to the west half", (13.15, y, -76.5), 2.4), ("old tower door to the great stair", (16.9, y, -72.4), 1.05), ("second stair", (17.6, y, -73.0), 0.72), ("latrine", (17.6, y, -80.1), 0.72)], (15.2, y, -80.5), ["small hearth", "deep window room with seats", "wash basin", "stone bench", "two oak leaves folded back beside the arch, with their bar"], ["the lord's chair", "chest with the seal", "two stools", "hanging on the cross wall"])
    y = FLOORS[2]
    k.niche("chamber cupboard", (CROSS[1], y + 0.95, -76.2), (1, 0), 0.8, 0.9, 0.5, "great-chamber", shelf=0.42, door=True)
    k.rail((CROSS[0], y + 1.75, -78.4), (CROSS[0], y + 1.75, -76.2), (-1, 0), "great-chamber")
    k.room("great chamber west", "the lord's family by day", [(7.4, -80.8), (12.05, -80.8), (12.05, -72.2), (9.5, -72.2), (7.4, -74.3)], y, 4.7, [("tower stair", (8.8, y, -73.6), 0.85), ("great chamber east", (12.05, y, -79.7), 0.85)], (7.5, y, -79.1), ["hooded hearth", "two windows with seats", "squint down into the great hall", "peg rail"], ["loom at the south window", "table and two chairs", "rug"])
    k.room("great chamber east", "children and nurse; way out to the east wall", [(13.15, -80.8), (17.8, -80.8), (17.8, -72.2), (13.15, -72.2)], y, 4.7, [("great chamber west", (13.15, y, -79.7), 0.85), ("second stair", (17.8, y, -73.0), 0.72), ("latrine", (17.8, y, -80.1), 0.72), ("east wall walk", (17.8, y, -74.6), 0.9)], (15.0, y, -80.7), ["small hearth", "two windows with seats", "wall cupboard"], ["two children's beds", "cradle", "chest", "toys"])
    y = FLOORS[3]
    k.niche("bed alcove", (CROSS[1], y, -78.7), (1, 0), 2.1, 2.1, 0.6, "bedchamber", "seg", frame=False)
    for z in (-79.95, -77.45):
        k.corbel(CROSS[1], y + 2.3, z, (1, 0), 0.16, 0.27, 0.22, "bedchamber")
    k.loose("bed curtain pole", drum((CROSS[1] + 0.2, y + 2.33, -80.1), (CROSS[1] + 0.2, y + 2.33, -77.3), 0.03, 8), (CROSS[1] + 0.2, y + 2.33, -78.7))
    k.niche("bedchamber cupboard", (18.0, y + 0.95, -74.9), (-1, 0), 0.7, 0.8, 0.45, "bedchamber", shelf=0.38, door=True)
    k.rail((7.2, y + 1.75, -79.8), (7.2, y + 1.75, -78.0), (1, 0), "bedchamber")
    k.niche("bedchamber lamp", (CROSS[0], y + 1.4, -77.0), (-1, 0), 0.3, 0.45, 0.28, "bedchamber", "point", frame=False)
    k.room("bedchamber west", "the lord's writing room; his squire sleeps here", [(7.2, -81), (12.05, -81), (12.05, -72), (9.5, -72), (7.2, -74.3)], y, 4.7, [("tower stair", (8.8, y, -73.6), 0.85), ("bedchamber east", (12.05, y, -73.5), 0.85)], (10.0, y, -80.9), ["hooded hearth", "two windows with seats", "peg rail", "lamp niche"], ["writing desk at the west window", "mail stand", "squire's pallet"])
    k.room("bedchamber east", "the lord's own room", [(13.15, -81), (18, -81), (18, -72), (13.15, -72)], y, 4.7, [("bedchamber west", (13.15, y, -73.5), 0.85), ("second stair", (18, y, -73.0), 0.72), ("latrine", (18, y, -80.1), 0.72)], (15.4, y, -80.9), ["hooded hearth", "bed alcove in the cross wall", "two windows with seats", "wall cupboard"], ["bed with curtains in the alcove", "chest at its foot", "small table"])
    y = FLOORS[4]
    k.bench(9.8, 15.0, z1 - 2.8, z1 - 2.2, y, "watchroom", 0.45, (0.02, 0.02, 0.04, 0))
    k.fit(cube(7.05, 7.9, y + 0.36, y + 0.45, -80.9, -77.6) + union([cube(7.05, 7.86, y - 0.05, y + 0.38, z, z + 0.14) for z in (-80.8, -79.32, -77.85)]) + cube(7.1, 7.2, y, y + 1.3, -80.9, -77.6), WOOD, "in-watchroom")
    k.rail((x1 - 2.3, y + 1.6, -78.5), (x1 - 2.3, y + 1.6, -75.9), (-1, 0), "watchroom", 0.3)
    k.room("watchroom", "the tower watch between turns; wood for the beacon", [(7.2, -81), (18, -81), (18, -72), (9.5, -72), (7.2, -74.3)], y, 4.4, [("tower stair", (8.8, y, -73.6), 0.85), ("second stair", (18, y, -73.0), 0.72)], (11.2, y, -80.9), ["stone pointed vault", "seven loops", "small hearth", "stone bench", "wood rack", "peg rail"], ["stacked beacon wood", "two pallets", "horn", "water jar", "sheaves of arrows"])


def crosswall(k, x0, x1, z0, z1, walls, names):
    a, b = CROSS
    for level, z, hand in ((0, -73.5, 1), (2, -79.7, -1), (3, -73.5, 1)):
        y = FLOORS[level]
        k.door("cross wall %s" % names[level], (b, y, z), (-1, 0), 1.1, 0.85, 1.98, "seg" if level else "round", names[level], bar=True, hand=hand, turn=(84, 78, 88)[level - 1])
    y = FLOORS[1]
    k.door("cross arch", (b, y, -76.5), (-1, 0), 1.1, 2.4, 3.05, "low", "lords-hall", bar=True, hand=1, slot=2.7, turn=88)
    k.place("arch", "arch in the cross wall", (12.6, y, -76.5), (-1, 0), (2.4, 3.05))
    cx, cz = VICE
    k.rest.append(lathe(cx, cz, [(FLOORS[1] - 0.25, 0.86), (40.0, 0.86)], 20))
    k.spiral("second stair", cx, cz, 0.86, FLOORS[1], 6, -math.pi / 2 + 0.35, rise=[t for t in TREADS[1:4] for _ in range(26)], turn=1, newel=0.11, room="second-stair")
    for i in (1, 2, 3, 4):
        y = FLOORS[i]
        inner = x1 - walls[i]
        k.void(tube(Frame(cx, y, cz, (0, -1)), head(0.8, 2.2, "round"), 0.45, 2.24), dict(side=DRESS, top="step", bottom=DRESS), "in-second-stair", True)
        if i == 1:
            k.door("second stair to " + names[i], (cx - 0.38, y, cz - 1.85), (-1, 0), cx - 0.38 - inner, 0.75, 2.04, "seg", "second-stair", bar=True, slot=0.25, hand=-1, turn=70, reach=0.25)
            continue
        k.door("second stair to " + names[i], (inner, y, cz - 1.85), (1, 0), cx - 0.38 - inner, 0.75, 2.04, "seg", names[i], hand=-1, turn=86, reach=0.25, frame=False, rear=True, bar=i == 2, slot=0.25, loose=i > 2)
        if i > 2:
            k.bolts(Frame(inner, y, cz - 1.85, (-1, 0)), 0.95, names[i], side=-1)
    k.slit("second stair light 28", (cx + 0.8, lifted(28.1), cz), (1, 0), x1 - cx - 0.8 + PIER, 0.7, 0.9, 0.5, 1.7, room="second-stair", through=True)
    for y in (31.4, 35.4):
        k.slit("second stair light %.0f" % y, (cx, lifted(y), cz + 0.8), (0, 1), z1 - cz - 0.8 + PIER, 0.7, 0.9, 0.5, 1.7, room="second-stair", through=True)


def walkdoor(k, x1):
    y, z, walk = FLOORS[2], -74.6, 26.0
    k.door("east wall walk", (18.95, walk, z), (1, 0), 1.35, 0.85, 2.05, "point", "walk-door", through=True, reach=0.6, bar=True, hand=1, turn=86)
    solid = hull([(x, v, z + s * 0.45) for s in (-1, 1) for x, v in ((17.6, y - 0.02), (17.95, y - 0.02), (19.0, walk - 0.02), (17.6, y + 2.05), (17.95, y + 2.05), (19.0, walk + 2.15))])
    k.void(solid, STONE, "in-walk-door", True)
    k.rear(Frame(17.8, y, z, (1, 0)), 0.9, 2.05, "walk door", "great-chamber", 0.0, "flat")
    k.flight("walk door steps", (19.0, walk, z), (17.75, y, z), 1.05, 6, "in-walk-door")
    k.way("tower to east walk", [(17.7, y, z, 0.9, 2.0), (19.0, walk, z, 0.82, 1.95), (20.9, walk, z, 0.82, 1.95)])


def stepped(bits, r):
    ys = [v for _, v in bits]
    low, high = min(ys), max(ys)
    rows = max(3, int(round((high - low) / 0.27)))
    edge = np.linspace(low, high, rows + 1) + np.r_[0, r.uniform(-0.04, 0.04, rows - 1), 0]
    out = []
    for a, b in zip(edge, edge[1:]):
        m, hit = (a + b) / 2, []
        for (u0, v0), (u1, v1) in zip(bits, bits[1:] + bits[:1]):
            if (v0 - m) * (v1 - m) < 0:
                hit.append(u0 + (u1 - u0) * (m - v0) / (v1 - v0))
        out.append((min(hit) + r.uniform(-0.12, 0.12), max(hit) + r.uniform(-0.12, 0.12), a, b))
    return out


def patch(k, name, at, face, bits, r):
    f, holes, stones = Frame(*at, face), [], []
    for u0, u1, a, b in stepped(bits, r):
        holes.append(f.box(u0, u1, a - 0.001, b + 0.001, -0.07, 0.4))
        n = max(2, int(round((u1 - u0) / 0.36)))
        cuts = np.linspace(u0, u1, n + 1) + np.r_[0, r.uniform(-0.07, 0.07, n - 1), 0]
        for p, q in zip(cuts, cuts[1:]):
            stones.append(f.box(p + 0.01, q - 0.01, a + 0.01, b - 0.01, -0.2, r.uniform(-0.03, 0.012)))
    k.void(union(holes), "rubble", name)
    k.fit(union(stones), "wall_face", name)


def scars(k, x0, x1, z0, z1):
    r = k.w.rng("scars")
    for a, b, face, at in (((x0, z1), (x1, z1), (0, 1), 1), ((x1, z1), (x1, z0), (1, 0), 0), ((x1, z0), (x0, z0), (0, -1), 1), ((x0, z0), (x0, z1), (-1, 0), 0)):
        a, b = np.array(a), np.array(b)
        d = unit(b - a)
        length = float(np.hypot(*(b - a)))
        for low, tall_, depth, piece in ((26.12, (0.86, 1.0), (0.5, 0.5), "tower-old"), (36.02, (0.8, 0.88), (0.06, 0.12), "tower")):
            s = r.uniform(1.2, 1.7)
            while s < length - 1.3:
                p = a + d * s
                if p[0] > 17.2 and p[1] > -72.8:
                    s += 1.0
                    continue
                wide = r.uniform(0.6, 0.74)
                f = Frame(p[0], low + r.uniform(-0.04, 0.04), p[1], face)
                k.void(f.box(-wide / 2, wide / 2, 0, r.uniform(*tall_), 0.0 if low < 30 else -r.uniform(*depth), 0.5), "rubble", piece)
                s += r.uniform(1.75, 2.25)
    k.blocked("early window", (11.2, 23.0, -69.6), (0, 1), 0.7, 1.45, "round", "in-lobby", 0.24, put=k.fit)
    for x, v in ((10.4, 21.95), (10.52, 23.7), (13.85, 23.55), (13.98, 24.35), (15.55, 23.62), (15.7, 24.4)):
        k.bite(cube(x - 0.07, x + 0.07, v - 0.07, v + 0.07, -69.95, -69.3), "rubble", "in-lobby")
    lost = Frame(14.75, 22.3, -69.6, (0, 1))
    k.surround(lost, 0.2, 1.05, "flat", 0.0, "lost loop", proud=0.014, piece="in-lobby", put=k.fit)
    k.bite(tube(lost, head(0.2, 1.05, "flat"), -0.09, 0.4), "rubble", "in-lobby")
    k.niche("early window cupboard", (10.85, 22.9, z1 - 2.7), (0, -1), 1.3, 1.9, 0.45, "lords-hall", "round", shelf=0.95, frame=False)
    k.blocked("old west window", (x0, 22.7, -79.7), (-1, 0), 0.7, 1.5, "round", "in-hall", 0.15, put=k.fit)
    k.blocked("old west window, lord's side", (x0 + 2.7, 22.85, -79.72), (1, 0), 1.1, 1.8, "seg", "in-lords-hall", 0.1, put=k.fit)
    for name, face, z, spots in (("north", 1, z0 + 2.7, ((9.8, 7.6, 12.05), (15.4, 13.15, 17.6))), ("south", -1, z1 - 2.7, ((9.8, 9.5, 12.05), (15.4, 13.15, 17.6)))):
        for apex_x, lo, hi in spots:
            for side in (-1, 1):
                far, at = (apex_x - lo if side < 0 else hi - apex_x) + 0.05, 0.0
                gone = r.uniform(0.7, 1.3)
                for p, q in ((0.0, gone), (gone + 0.42, far)):
                    if q - p > 0.2:
                        ends = [(apex_x + side * v, 26.9 - 0.5 * v) for v in (p, q)]
                        k.fit(hull([(x, y + v, z + face * d) for x, y in ends for v, d in ((-0.05, -0.1), (0.05, -0.1), (-0.05, 0.04), (0.05, 0.07), (0.01, 0.07))]), DRESS, "in-lords-hall")
    zc, apex, slope = -78.4, 34.44, 1.7
    run = math.hypot(1, slope)
    for side in (-1, 1):
        at, i = 0.0, 0
        chase = [(zc + side * d, apex - d * slope) for d in (0.0, 3.1)]
        k.void(skin([[(x, y - v, z) for (z, y), v in zip(chase + chase[::-1], (0.02, 0.02, 0.16, 0.16))] for x in (x0 - 0.3, x0 + 0.05)], [(0, 0), (1, -1), (1, -2), (0, -1)]), "rubble", "tower")
        while at < 5.7:
            size = r.uniform(0.42, 0.62)
            if (side, i) not in ((1, 3), (-1, 5), (1, 6), (-1, 8), (1, 9)):
                tip, proud, thick = r.uniform(-0.05, 0.05), r.uniform(0.1, 0.16), r.uniform(0.07, 0.09)
                p = np.array([zc + side * at / run, apex - at * slope / run])
                e = np.array([side / run, -slope / run + tip])
                n = np.array([side * slope / run, 1 / run])
                p, size = (p, size) if i else (p - e * 0.06, size + 0.06)
                q = [p, p + e * (size + 0.05), p + e * (size + 0.05) + n * thick, p + n * thick]
                k.mass(skin([[(x, v, z) for z, v in q] for x in (x0 - proud, x0 + 0.2)], q), DRESS, "tower")
            at += size if i else size - 0.06
            i += 1
        leg = [(zc + side * d, apex - d * slope) for d in (2.75, 4.35)]
        n = (side * slope / run * 0.12, 0.12 / run)
        q = leg + [(z + n[0], y + n[1]) for z, y in leg[::-1]]
        k.fit(skin([[(x, y, z) for z, y in q] for x in (x0 - 0.06, x0 + 0.2)], q), DRESS, "in-hall")
    shell = lambda a, b, lo, hi: k.under("x", HALL["zc"], a, b, HALL["half"], HALL["eave"], HALL["slope"], hi) - k.under("x", HALL["zc"], a - 1, b + 1, HALL["half"] + 1, HALL["eave"] - HALL["slope"], HALL["slope"], lo)
    high = cube(0, 10, 26.5, 40, -90, -60)
    k.mass(shell(x0 - 0.19, x0 + 0.3, 0.62, 0.8) ^ high, DRESS, "tower")
    k.void(shell(x0 - 0.16, x0 + 0.12, 0.42, 0.6) ^ high, "lead", "tower")
    k.fit(shell(x0 - 0.42, x0 + 0.05, 0.0, 0.1) ^ high, "lead", "roof-valley")
    for name, at, face, bits in PATCHES:
        patch(k, name, at, face, bits, r)
    for z in (-81.05, -75.0):
        a, b = (-81.6, -80.5) if z < -80 else (-75.8, -74.15)
        k.fit(hull([(x, y, v) for v in (a, b) for x, y in ((x0 + 0.1, 16.9), (x0 - 0.42, 16.9), (x0 - 0.42, 17.6), (x0 - 0.13, 18.5), (x0 + 0.1, 18.5))]), "lower_course", "in-hall")
    k.fit(hull([(x, y, v) for v in (-82.2, -81.62) for x, y in ((x0 + 0.1, 16.9), (x0 - 0.5, 16.9), (x0 - 0.5, 17.7), (x0 - 0.3, 18.5), (x0 + 0.1, 18.5))]) + cube(x0 - 0.29, x0 + 0.1, 18.4, 26.6, -82.2, -81.62), "lower_course", "in-hall")
    k.fit(hull([(v, y, z) for v in (9.85, 12.1) for z, y in ((z1 - 0.1, 16.9), (z1 + 0.42, 16.9), (z1 + 0.42, 17.6), (z1 + 0.13, 18.5), (z1 - 0.1, 18.5))]), "lower_course", "in-lobby")


def parapet(k, x0, x1, z0, z1, top):
    r = k.w.rng("parapet")
    out, deep = 0.34, 0.68
    k.mass(cube(x0 - out, x1 + out, top - 0.38, top + 0.84, z0 - out, z1 + out), MASS, "tower-top")
    mx, mz = (x0 + x1) / 2, (z0 + z1) / 2
    def fall(x, z):
        e = min(x - x0, x1 - x, z - z0, z1 - z) - 0.34
        return top - 0.07 if e < 0.3 else top - 0.02 + 0.017 * min(e, 5)
    xs = np.r_[x0 + 0.34, x0 + 0.64, np.linspace(x0 + 0.66, x1 - 0.66, 9), x1 - 0.64, x1 - 0.34]
    zs = np.r_[z0 + 0.34, z0 + 0.64, np.linspace(z0 + 0.66, z1 - 0.66, 8), z1 - 0.64, z1 - 0.34]
    k.void(field(xs, zs, fall, lambda x, z: top + 3), dict(side="wall_face", top="lead"), "tower-top")
    for at, face in (((9.0, z1), (0, 1)), ((16.8, z1), (0, 1)), ((x1, -72.0), (1, 0)), ((x1, -80.0), (1, 0)), ((8.8, z0), (0, -1)), ((17.2, z0), (0, -1)), ((x0, -74.6), (-1, 0)), ((x0, -81.6), (-1, 0))):
        f = Frame(at[0], top, at[1], face)
        k.void(f.box(-0.09, 0.09, -0.08, 0.1, -0.5, 0.9), DRESS, "tower-top")
        k.fit(hull([f(u, v, d) for u, d in ((-0.17, 0.0), (0.17, 0.0), (-0.12, 0.95), (0.12, 0.95)) for v in (-0.3 if d < 0.5 else -0.22, 0.05 if d < 0.5 else -0.02)]) - hull([f(u, v, d) for u in (-0.075, 0.075) for v, d in ((-0.08, -0.3), (0.3, -0.3), (-0.13, 1.1), (0.3, 1.1))]), DRESS, "tower-top")
        k.place("spout", "tower spout %.0f %.0f" % at, f(0, -0.1, 0.9), face, (0.15, 0.1))
    corners = [top + 1.92 + r.uniform(-0.08, 0.08) for _ in range(4)]
    for j, (a, b, face) in enumerate((((x0 - out, z1 + out), (x1 + out, z1 + out), (0, 1)), ((x1 + out, z1 + out), (x1 + out, z0 - out), (1, 0)), ((x1 + out, z0 - out), (x0 - out, z0 - out), (0, -1)), ((x0 - out, z0 - out), (x0 - out, z1 + out), (-1, 0)))):
        a, b = np.array(a), np.array(b)
        d = unit(b - a)
        n = -np.array(face, float)
        length = np.hypot(*(b - a))
        count = int(round((length + 0.72) / 2.72))
        gaps = r.uniform(0.62, 0.8, count - 1)
        wide = r.uniform(1.55, 2.5, count)
        wide[[0, -1]] = r.uniform(1.75, 2.2, 2)
        wide *= (length - gaps.sum()) / wide.sum()
        low = int(r.integers(1, count - 1))
        s = 0.0
        for i, m in enumerate(wide):
            first, last = i == 0, i == count - 1
            q = [a + d * s, a + d * (s + m), a + d * (s + m) + n * deep, a + d * s + n * deep]
            ends = top + 1.88 + r.uniform(-0.08, 0.08) + r.uniform(-0.035, 0.035, 2)
            if first:
                ends[0] = corners[j]
            if last:
                ends[1] = corners[(j + 1) % 4]
            if i == low:
                k.mass(hull([(v[0], top + h, v[1]) for v, t in zip(q, r.uniform(1.22, 1.55, 4)) for h in (0.8, t)]), MASS, "tower-top")
            else:
                base = min(ends)
                k.mass(prism([tuple(v) for v in q], top + 0.8, base), MASS, "tower-top")
                worn = r.uniform(0.0, 0.03, 2)
                pts = []
                for o, v in ((-0.045, 0.05), (0.1, 0.16 - worn[0]), (deep / 2, 0.225), (deep - 0.1, 0.16 - worn[1]), (deep + 0.045, 0.05)):
                    inset = min(o, deep - o) + 0.045
                    lo = s - 0.045 + (inset if first else 0.25 * inset)
                    hi = s + m + 0.045 - (inset if last else 0.25 * inset)
                    for e, h in ((lo, ends[0]), (hi, ends[1])):
                        w = a + d * e + n * o
                        pts.append((w[0], h + v, w[1]))
                        if v == 0.05:
                            pts.append((w[0], base - 0.03, w[1]))
                k.mass(hull(pts), DRESS, "tower-top")
            if not last:
                gap, sill = gaps[i], top + r.uniform(0.95, 1.05)
                q = [a + d * (s + m - 0.05), a + d * (s + m + gap + 0.05)]
                k.mass(hull([(p[0] + n[0] * o, h, p[1] + n[1] * o) for p in q for o, h in ((0.0, top + 0.76), (0.0, sill - 0.07), (deep, sill), (deep, top + 0.76))]), "step", "tower-top")
                s += gap
            s += m
        s = 0.3
        while s < length - 0.2:
            p = a + d * s
            f = Frame(p[0], top - 0.4, p[1], face)
            k.mass(hull([f(u, v, q) for u in (-0.14, 0.14) for v, q in ((0.05, -0.62), (0.05, -0.02), (-0.16, -0.03), (-0.5, -0.36), (-0.56, -0.6))]), DRESS, "tower-top")
            s += r.uniform(0.66, 0.78)
    c = STAIR
    cap = lathe(c[0], c[1], [(top - 0.5, 1.9), (top + 2.75, 1.9), (top + 2.8, 2.02), (top + 2.95, 2.02)], 20)
    f = Frame(c[0], top, c[1], (1, -1))
    k.fit((cap - lathe(c[0], c[1], [(top - 1, 1.1), (top + 2.35, 1.1)], 20)) - tube(f.moved(v=0.16), head(0.85, 1.95, "round"), 0.6, 2.4), MASS, "tower-top")
    turn, last = 2 * math.pi / 13, math.atan2(-1, 1)
    p = lambda ang, r_, h: (c[0] + r_ * math.cos(ang), h, c[1] + r_ * math.sin(ang))
    k.fit(hull([p(last + a, r_, h) for a in (-0.04, turn * 0.55, turn * 1.05) for r_ in (0.04, 1.2) for h in (top - 0.2, top - 0.006)]), "step", "in-tower-stair")
    guard = last + turn * 1.0
    k.fit(hull([p(guard + a, r_, h) for a, r_ in ((-0.3, 0.13), (0.3, 0.13), (-0.035, 1.2), (0.035, 1.2)) for h in (top - 0.1, top + 0.92)]), DRESS, "in-tower-stair")
    k.leaf("tower cap", Frame(8.51, top + 0.16, -73.31, (-1, 1)), 0.95, 2.0, "round", 0.0, 1, 100)
    k.bolts(f.moved(v=0.16, d=1.88), 0.85, "tower-stair", gap=0.16)
    k.place("door", "tower cap", (c[0] + 1.35, top, c[1] - 1.35), (1, -1), (0.85, 1.95))
    cone = [(top + 2.9, 2.14)]
    r2 = 2.14
    y = top + 2.96
    while r2 > 0.3:
        cone += [(y, r2)]
        r2 -= 0.2
        y += 0.17
        cone += [(y - 0.03, r2 + 0.0)]
    k.fit(lathe(c[0], c[1], cone + [(y + 0.1, 0.12)], 20), "roof", "tower-top")
    for x in np.arange(x0 + 1.25, x1 - 0.9, 1.12):
        for a, b in ((z0 + 0.52, mz), (mz, z1 - 0.52)):
            k.fit(beam((x, fall(x, a) + 0.005, a), (x, fall(x, b) + 0.005, b), 0.1, 0.09, chamfer=0.03) - lathe(c[0], c[1], [(top - 1, 1.8), (top + 2, 1.8)], 12), "lead", "tower-top")
    hx, hz = 9.6, -79.6
    k.bite(cube(hx - 0.45, hx + 0.45, 40.5, top + 0.6, hz - 0.45, hz + 0.45), DRESS, "in-watchroom")
    k.fit(cube(hx - 0.6, hx + 0.6, top - 0.3, top + 0.24, hz - 0.6, hz + 0.6) - cube(hx - 0.44, hx + 0.44, 40, 50, hz - 0.44, hz + 0.44), WOOD, "tower-top")
    lid = [cube(0.0, 0.98, 0.0, 0.06 + 0.01 * (i % 2), -0.49 + 0.245 * i, -0.245 + 0.245 * i) for i in range(4)] + [cube(0.1 + 0.6 * i, 0.22 + 0.6 * i, -0.05, 0.02, -0.46, 0.46) for i in range(2)]
    at = k.seat([(hx + 0.62, top + 0.24, hz)])[0]
    k.w.copy("keep/leaf/tower hatch", (union(lid) + union([cube(-0.04, 0.8, 0.05, 0.075, z - 0.035, z + 0.035) for z in (-0.27, 0.27)])).rotate((0, 0, -12.5)), WOOD, [(*map(float, at), 0.0, 0.0, 1.0)])
    k.fit(beam((hx - 0.95, top - 0.2, hz + 0.95), (hx - 0.95, top + 2.75, hz + 0.95), 0.2, 0.2, (1, 0, 0), chamfer=0.03), WOOD, "tower-top")
    px, pz = hx - 0.95, hz + 0.95
    k.fit(beam((px - 0.85, top + 0.09, pz), (px + 0.75, top + 0.09, pz), 0.18, 0.2) + beam((px, top + 0.09, pz - 0.8), (px, top + 0.09, pz + 0.85), 0.18, 0.2), WOOD, "tower-top")
    for a, c_ in ((-0.72, 0.0), (0.0, 0.72), (0.0, -0.68)):
        k.fit(beam((px + a, top + 0.14, pz + c_), (px, top + 0.94, pz), 0.11, 0.13), WOOD, "tower-top")
    tip = np.array([hx - 0.15, top + 2.82, hz + 0.15])
    k.fit(beam((hx - 1.15, top + 2.62, hz + 1.15), tip, 0.14, 0.18) + beam((px, top + 1.5, pz), (hx - 0.45, top + 2.66, hz + 0.45), 0.11, 0.13), WOOD, "tower-top")
    n, e = np.array([1, 0, 1]) / math.sqrt(2), np.array([1, 0, -1]) / math.sqrt(2)
    for u in (-0.1, 0.1):
        k.fit(beam(tip - e * 0.42 + n * u, tip + e * 0.16 + n * u, 0.07, 0.24), WOOD, "tower-top")
    k.fit(drum(tip + e * 0.06 - n * 0.075, tip + e * 0.06 + n * 0.075, 0.15, 12), WOOD, "tower-top")
    wy = top + 1.12
    k.fit(cube(px - 0.07, px + 0.07, wy - 0.09, wy + 0.09, pz - 0.5, pz + 0.5) + union([cube(px - 0.44, px + 0.07, wy - 0.13, wy + 0.13, pz + s * 0.45 - 0.04, pz + s * 0.45 + 0.04) for s in (-1, 1)]), WOOD, "tower-top")
    k.fit(drum((px - 0.3, wy, pz - 0.44), (px - 0.3, wy, pz + 0.44), 0.1, 10) + beam((px - 0.3, wy - 0.42, pz + 0.24), (px - 0.3, wy + 0.42, pz + 0.24), 0.06, 0.06, (1, 0, 0)) + beam((px - 0.66, wy, pz - 0.22), (px - 0.02 - 0.12, wy, pz - 0.22), 0.06, 0.06), WOOD, "tower-top")
    k.place("ladder", "beacon hatch", (hx, top, hz), (0, 1), (0.9, 0.9))
    a0, a1, back, front = 11.65, 14.5, z0 + 0.18, z0 + 2.0
    for x in (a0 + 0.1, a1 - 0.1):
        k.fit(beam((x, top - 0.2, front), (x, top + 1.98, front), 0.15, 0.15, (1, 0, 0)) + beam((x, top - 0.2, back + 0.12), (x, top + 2.5, back + 0.12), 0.15, 0.15, (1, 0, 0)) + beam((x, top + 2.5, back + 0.02), (x, top + 1.95, front + 0.2), 0.11, 0.14), WOOD, "tower-top")
    k.fit(beam((a0 - 0.1, top + 1.98, front), (a1 + 0.1, top + 1.98, front), 0.14, 0.15, parts=2, bow=-0.03) + beam((a0 - 0.1, top + 2.42, back + 0.12), (a1 + 0.1, top + 2.42, back + 0.12), 0.14, 0.15), WOOD, "tower-top")
    slope = lambda z, v: top + 2.66 - (z - back + 0.12) * 0.7 / (front - back + 0.54) + v
    ends, count = (back - 0.12, front + 0.42), 13
    cuts = np.linspace(a0 - 0.25, a1 + 0.25, count + 1)
    strip = lambda p, q, low, up, tip: hull([(x, slope(z, v), z) for x in (p, q) for z in (ends[0], ends[1] + tip) for v in (low, up)])
    tips = k.w.rng("watch boards").uniform(-0.05, 0.05, count)
    k.fit(union([strip(p, q, 0.0, 0.05, t) for p, q, t in zip(cuts, cuts[1:], tips)] + [strip(q - 0.035, q + 0.035, 0.03, 0.085, -0.02) for q in cuts[1:-1]]), WOOD, "tower-top")
    k.fit(union([cube(a0 + 0.02 + 0.3 * i, a0 + 0.3 + 0.3 * i, top - 0.1, top + 1.05 + 0.05 * (i % 3), front - 0.03, front + 0.04) for i in range(4)]) + union([cube(a0 + 0.06, a0 + 0.13, top - 0.1, top + 1.85, back + 0.1 + 0.32 * i, back + 0.4 + 0.32 * i) for i in range(6)]), WOOD, "tower-top")
    k.fit(cube(a0 + 0.1, a1 - 0.1, top + 0.38, top + 0.46, back + 0.05, back + 0.5) + cube(a0 + 0.5, a0 + 0.62, top - 0.1, top + 0.4, back + 0.1, back + 0.45) + cube(a1 - 0.62, a1 - 0.5, top - 0.1, top + 0.4, back + 0.1, back + 0.45), WOOD, "tower-top")
    k.place("room", "watch shelter", ((a0 + a1) / 2, top, (back + front) / 2), (0, 1), (a1 - a0, front - back))
    bx, bz = 14.6, -76.6
    k.fit(lathe(bx, bz, [(top - 0.3, 1.25), (top + 0.42, 1.2), (top + 0.45, 1.28), (top + 0.56, 1.26)], 12), dict(side="wall_face", top="step"), "tower-top")
    k.place("hearth", "beacon stand", (bx, top + 0.56, bz), (0, 1), (2.4, 0.56))
    k.place("walk", "watch platform", (12, top, -76), (0, 1), (14, 12))
    k.room("watch platform", "lookout and beacon", [(5.1, -83.1), (20.1, -83.1), (20.1, -69.9), (5.1, -69.9)], top, 0, [("tower stair", (c[0] + 1.35, top, c[1] - 1.35), 0.85)], None, ["thick old parapet, wide merlons with worn round tops, no loops", "round stone stand for the beacon", "stair cap with slate cone", "three chimneys", "lead roof with rolls that falls to eight spouts", "timber shelter with a bench against the north parapet", "hatch and small crane for the beacon wood"], ["iron fire basket on the stand", "tarred wood under a hide", "flag pole at the south-east corner", "stones and arrows by the parapet"])


def coping(k, axis, a0, a1, centre, half, eave, slope, piece, low=None, less=None):
    keep_ = cube(-60, 60, (low or eave) - 0.25, 60, -120, 0)
    keep_ = keep_ - less if less is not None else keep_
    k.fit(k.under(axis, centre, a0, a1, half + 0.02, eave, slope, 0.44) ^ keep_, MASS, piece)
    cap = k.under(axis, centre, a0 - 0.07, a1 + 0.07, half + 0.09, eave - 0.07 * slope, slope, 0.7) - k.under(axis, centre, a0 - 1, a1 + 1, half + 2, eave - 1.98 * slope, slope, 0.42)
    k.fit(cap ^ keep_, DRESS, piece)
    for s in (-1, 1):
        p = [(centre + s * (half + (0.16 if piece == 'chapel' else 0.09)), eave - 0.3), (centre + s * (half - 0.5), eave - 0.3), (centre + s * (half - 0.5), eave + 0.5 * slope + 0.6), (centre + s * (half + (0.16 if piece == 'chapel' else 0.09)), eave + 0.55)]
        ring = lambda at: [(at, v, u) if axis == "x" else (u, v, at) for u, v in p]
        foot = skin([ring(a0 - 0.05), ring(a1 + 0.05)], p)
        k.fit(foot - less if less is not None else foot, DRESS, piece)


def trough(sign, a, b):
    h, q = HALL, WEST
    ends = []
    for z in (a, b):
        d = sign * (z - h["zc"])
        y = h["eave"] + (h["half"] - d) * h["slope"]
        x = q["xc"] + q["half"] - (y + 0.11 * math.hypot(1, h["slope"]) - q["eave"] - 0.11 * math.hypot(1, q["slope"])) / q["slope"]
        ends += [(x + s * 0.33, y + v, z) for s in (-1, 1) for v in (0.1, 1.3)]
    return hull(ends)


def valley(k, sign):
    h, q = HALL, WEST
    n1, n2 = math.hypot(1, h["slope"]), math.hypot(1, q["slope"])
    def mid(d, t):
        y = h["eave"] + (h["half"] - d) * h["slope"] + t * n1
        u = q["half"] - (y - q["eave"] - t * n2) / q["slope"]
        return np.array([q["xc"] + u, y, h["zc"] + sign * d])
    up = np.array([-1, q["slope"], 0]) / n2
    side = np.array([0, h["slope"], -sign]) / n1
    rings = []
    for d in np.linspace(h["half"] + 0.25, 0.32, 7):
        a, b = mid(d, 0.27), mid(d, 0.11)
        w = 0.3 if d > 0.6 else 0.14
        rings.append([tuple(v) for v in (a, a + side * w, b + side * w, b, b + up * w, a + up * w)])
    k.fit(skin(rings, [(0, 0), (0.3, 0.3), (0.3, 0.2), (0, -0.12), (-0.3, 0.2), (-0.3, 0.3)]), "lead", "roof-valley")


def louvre(k, name, x, z, ridge, axis, long, wide, slope, piece, foot=None):
    q = lambda a, b: (x + a, z + b) if axis == "x" else (x + b, z + a)
    def box_(a0, a1, y0, y1, b0, b1):
        p, r = q(a0, b0), q(a1, b1)
        return cube(p[0], r[0], y0, y1, p[1], r[1])
    a, b = long / 2, wide / 2
    drop = b * slope
    k.bite(box_(-a + 0.12, a - 0.12, ridge - drop - 1.4, ridge + 0.34, -b + 0.12, b - 0.12), WOOD, piece)
    curb = box_(-a - 0.08, a + 0.08, foot or ridge - drop - 0.12, ridge + 0.36, -b - 0.08, b + 0.08) - box_(-a + 0.12, a - 0.12, ridge - 9, ridge + 9, -b + 0.12, b - 0.12)
    k.fit(curb, WOOD, piece)
    for u in (-1, 1):
        for v in (-1, 1):
            k.fit(box_(u * (a - 0.06) - 0.08, u * (a - 0.06) + 0.08, ridge + 0.2, ridge + 1.62, v * (b - 0.06) - 0.08, v * (b - 0.06) + 0.08), WOOD, piece)
        k.fit(box_(-a, a, ridge + 1.5, ridge + 1.66, u * (b - 0.06) - 0.07, u * (b - 0.06) + 0.07), WOOD, piece)
        for i in range(4):
            y = ridge + 0.46 + 0.27 * i
            pts = [(s * (a - 0.02), y + dy, u * (b + o)) for s in (-1, 1) for dy, o in ((0.0, 0.04), (0.0, -0.03), (0.32, -0.18), (0.32, -0.25))]
            k.fit(hull([(q(p, r)[0], v, q(p, r)[1]) for p, v, r in pts]), WOOD, piece)
        for i in range(4):
            y = ridge + 0.46 + 0.27 * i
            pts = [(u * (a + o), y + dy, s * (b - 0.06)) for s in (-1, 1) for dy, o in ((0.0, 0.04), (0.0, -0.03), (0.32, -0.18), (0.32, -0.25))]
            k.fit(hull([(q(p, r)[0], v, q(p, r)[1]) for p, v, r in pts]), WOOD, piece)
    c = z if axis == "x" else x
    along = x if axis == "x" else z
    k.fit(k.roof("louvre " + name, axis, c, along - a - 0.2, along + a + 0.2, b + 0.24, ridge + 1.36, 1.1, thick=0.09, sag=0.0), "roof", piece)
    for s in (-1, 1):
        at = along + s * (a - 0.1)
        k.fit(k.under(axis, c, at - 0.05, at + 0.05, b + 0.05, ridge + 1.6, 1.1, 0.03) ^ cube(-60, 60, ridge + 1.55, 60, -120, 0), WOOD, piece)
    k.place("spout", name + " louvre", (x, ridge + 0.4, z), (0, 1), (long, wide))


def bellgable(k, x0, x1, zc, ridge):
    y = ridge
    side = [(-1.12, y - 1.9), (1.12, y - 1.9), (1.12, y + 1.0), (0.98, y + 1.12), (0.98, y + 3.1), (0.0, y + 4.05), (-0.98, y + 3.1), (-0.98, y + 1.12), (-1.12, y + 1.0)]
    f = Frame(x0 - 0.02, 0, zc, (1, 0))
    k.fit(tube(f, side, 0.0, x1 - x0 + 0.04), dict(side="wall_face", top="wall_top", bottom="rubble"), "bell-gable")
    k.bite(tube(f.moved(v=y + 1.2), head(1.1, 1.75, "round"), -0.4, 1.2), DRESS, "bell-gable")
    k.surround(f.moved(v=y + 1.2), 1.1, 1.75, "round", x1 - x0 + 0.04, "bell opening east", proud=0.04)
    for s in (-1, 1):
        lean = [(s * 1.1, y + 3.0), (s * 1.1, y + 3.13), (0.0, y + 4.2), (0.0, y + 4.02)]
        k.fit(tube(f, lean, -0.07, x1 - x0 + 0.11), DRESS, "bell-gable")
    k.fit(hull([f(u, v, d) for u, v in ((-0.13, y + 3.98), (0.13, y + 3.98), (-0.09, y + 4.5), (0.09, y + 4.5)) for d in (0.12, 0.5)]), DRESS, "bell-gable")
    xm = (x0 + x1) / 2
    k.fit(union([cube(x1 - 0.05, x1 + 0.16, y + 0.35 + 0.36 * i, y + 0.42 + 0.36 * i, zc - 0.92, zc - 0.86) + cube(x1 - 0.05, x1 + 0.16, y + 0.35 + 0.36 * i, y + 0.42 + 0.36 * i, zc - 0.68, zc - 0.62) + cube(x1 + 0.1, x1 + 0.16, y + 0.35 + 0.36 * i, y + 0.42 + 0.36 * i, zc - 0.92, zc - 0.62) for i in range(7)]), "lead", "bell-gable")
    k.w.copy("keep/bell-headstock", beam((0, 0, -0.64), (0, 0, 0.64), 0.16, 0.2) + cube(-0.04, 0.04, -0.12, 0.42, -0.05, 0.05) + cube(-0.05, 8.44 - xm, 0.02, 0.12, -0.045, 0.045) + cube(8.38 - xm, 8.41 - xm, UPPER + 1.4 - y - 2.42, 0.06, -0.015, 0.015), WOOD, [(*map(float, k.seat([(xm, y + 2.42, zc)])[0]), 0.0, 0.0, 1.0)])
    bell = lathe(0, 0, [(-0.86, 0.4), (-0.8, 0.39), (-0.62, 0.31), (-0.3, 0.24), (-0.14, 0.2), (-0.08, 0.1), (0.0, 0.07)], 16) - lathe(0, 0, [(-0.9, 0.34), (-0.62, 0.25), (-0.3, 0.18), (-0.2, 0.12)], 16) + cube(-0.03, 0.03, -0.75, -0.2, -0.03, 0.03) + lathe(0, 0, [(-0.84, 0.05), (-0.78, 0.075), (-0.72, 0.05)], 8)
    k.w.copy("keep/bell", bell, "lead", [(*map(float, k.seat([(xm, y + 2.34, zc)])[0]), 0.0, 0.0, 1.0)])
    k.fit(cube(8.28, 8.51, y - 0.3, y + 0.42, zc - 0.115, zc + 0.115), "lead", "roof-chapel")
    k.void(cube(8.355, 8.435, 26.0, y + 0.4, zc - 0.04, zc + 0.04), WOOD, "in-chapel")
    k.bite(cube(8.355, 8.435, 26.0, y + 0.8, zc - 0.04, zc + 0.04), WOOD, "in-chapel")
    k.place("arch", "chapel bell", (xm, y + 1.2, zc), (-1, 0), (1.1, 1.75))


def roofs(k):
    h, q = HALL, WEST
    zc, slope, halfh, eave = h["zc"], h["slope"], h["half"], h["eave"]
    xc, slopew, halfw, eavew = q["xc"], q["slope"], q["half"], q["eave"]
    main = k.roof("hall", "x", zc, -14.4, 4.6, halfh, eave, slope)
    westroof = k.roof("west", "z", xc, -82.7, -59.45, halfw, eavew, slopew)
    k.fit(main - k.under("z", xc, -84, -58, halfw, eavew, slopew, 0.1), "roof", "roof-hall")
    k.fit(westroof - (cube(-11.3, 5, 20, 45, -83.7, -72.7) ^ k.under("x", zc, -15, 5, halfh, eave, slope, 0.02)), "roof", "roof-west")
    for s in (-1, 1):
        valley(k, s)
    lid = cube(-30, 30, 25, 40, -90, -50)
    for a, b, half in ((-83.0, -82.15, halfw), (-59.95, -59.1, halfw), (-73.5, -72.7, halfw)):
        k.mass(k.under("z", xc, a, b, half, eavew, slopew, 0.05) ^ lid ^ cube(-19 if a != -73.5 else -18.0, -10.7 if a != -73.5 else -10.85, 25, 40, -90, -50), MASS, "west")
    coping(k, "z", -59.62, -59.1, xc, halfw, eavew, slopew, "west")
    coping(k, "z", -83.05, -82.5, xc, halfw, eavew, slopew, "west", less=trough(-1, -82.2, -83.4))
    k.mass(k.under("x", zc, -11.9, -10.9, halfh, eave, slope, 0.05) ^ lid ^ cube(-30, 30, 20, 40, -83.1, -72.9), MASS, "hall")
    along = [-7.9, -4.2, -0.8, 2.6]
    run = math.hypot(1, slope)
    ridge = eave + halfh * slope
    collar = 29.55
    reach = halfh - (collar - eave) / slope - 0.3
    lx = -2.9
    line = lambda d: eave + (halfh - d) * slope
    bend = [(3.58, 23.36), (3.55, 24.7), (3.5, 26.2), (3.2, 27.4), (2.85, 28.15), (2.3, 28.8), (1.5, 29.2), (0.7, 29.36), (0.0, 29.4)]
    for sign in (-1, 1):
        n = np.array([0, 1 / run, sign * slope / run])
        at = lambda x, d, drop: np.array([x, line(d), zc + sign * d]) - n * drop
        for i, x in enumerate(np.linspace(-10.6, 4.65, 27)):
            k.fit(beam(at(x, 4.65 if sign > 0 else 5.38, 0.03), at(x, 0.8 if abs(x - lx) < 0.75 else 0.02, 0.03), 0.11, 0.17, n), WOOD, "in-hall-roof")
            k.fit(cube(x - 0.055, x + 0.055, 26.76, 26.88, *sorted((zc + sign * 4.02, zc + sign * 4.6))) + cube(x - 0.055, x + 0.055, 26.7, line(4.2) - 0.1, *sorted((zc + sign * 4.13, zc + sign * 4.26))), WOOD, "in-hall-roof")
        k.fit(lengths((-11, 26.675, zc + sign * 4.225), (5.0, 26.675, zc + sign * 4.225), (6.8 if sign > 0 else 10.2,), 0.35, 0.25), WOOD, "in-hall-roof")
        k.mass(k.under("x", zc, -10.85, 4.95, halfh, eave, slope, 0.02) ^ cube(-10.85, 4.95, 26.6, 28, *((zc + 4.55, -72.9) if sign > 0 else (-83.1, zc - 4.55))), MASS, "hall")
        k.fit(beam(at(-3.76, 0.74, 0.04), at(-1.8, 0.74, 0.04), 0.14, 0.18, n), WOOD, "in-hall-roof")
        stops = [-11.28] + along + [5.08]
        for d in (3.6, 1.8):
            for i, (p, q) in enumerate(zip(stops, stops[1:])):
                e, deep = d + (0.04 if i % 2 else -0.04), 0.26 - 0.014 * (i % 2)
                k.fit(beam(at(p + 0.08, e, 0.105 + deep / 2), at(q - 0.08, e, 0.105 + deep / 2), 0.2, deep, n), WOOD, "in-hall-roof")
        for x in along:
            k.fit(beam(at(x, 5.0, 0.3), at(x, 0.05, 0.3), 0.26, 0.34, n, chamfer=0.03), WOOD, "in-hall-roof")
            k.fit(hull([(x + u, y, zc + sign * d) for u in (-0.13, 0.13) for d, y in ((3.62, 23.3), (4.1, 23.3), (3.62, line(3.62) - 0.45), (4.1, line(4.1) - 0.45))]), WOOD, "in-hall-roof")
            k.fit(hull([(x + u, y, zc + sign * d) for u in (-0.18, 0.18) for y, d in ((23.32, 3.42), (23.32, 4.2), (23.14, 3.44), (22.98, 3.66), (22.7, 4.0), (22.7, 4.2))]), DRESS, "in-hall")
            plank = [(3.7, 26.1), (3.7, line(3.7) - 0.6), (2.4, line(2.4) - 0.6), (2.3, 28.76), (2.85, 28.12), (3.2, 27.36), (3.5, 26.1)]
            k.fit(skin([[(x + u, y, zc + sign * d) for d, y in plank] for u in (-0.05, 0.05)], plank), WOOD, "in-hall-roof")
            for s in (-1, 1):
                for a, b in ((4.7, 3.66), (2.9, 1.86)):
                    p, q, corner = at(x + s * 0.08, a, 0.215), at(x + s * 1.15, b, 0.215), at(x, b, 0.215)
                    w = unit(corner - (p + q) / 2)
                    k.fit(path([p, p + (q - p) / 3 + w * 0.11, p + (q - p) * 2 / 3 + w * 0.11, q], [(-0.05, -0.1), (0.05, -0.1), (0.05, 0.1), (-0.05, 0.1)], (0, 1, 0), normal=n), WOOD, "in-hall-roof")
    for x in (lx - 0.64, lx + 0.64):
        k.fit(cube(x - 0.07, x + 0.07, line(0.74) - 0.2, line(0.74) - 0.02, zc - 0.8, zc + 0.8), WOOD, "in-hall-roof")
    for x in along:
        k.fit(path([(x, y, zc + d) for d, y in bend] + [(x, y, zc - d) for d, y in bend[::-1][1:]], [(-0.1, -0.16), (0.1, -0.16), (0.1, 0.16), (-0.1, 0.16)], (0, 1, 0), normal=(1, 0, 0)), WOOD, "in-hall-roof")
        k.fit(beam((x, collar, zc - reach), (x, collar, zc + reach), 0.24, 0.34, chamfer=0.03), WOOD, "in-hall-roof")
        k.fit(beam((x, collar + 0.1, zc), (x, ridge - 0.25, zc), 0.2, 0.2, (1, 0, 0)), WOOD, "in-hall-roof")
    top = beam((-11.2, ridge - 0.33, zc), (5.0, ridge - 0.33, zc), 0.18, 0.3, parts=5, bow=-0.05)
    k.fit(top - cube(lx - 0.7, lx + 0.7, 30, 34, -80, -76), WOOD, "in-hall-roof")
    louvre(k, "hall", lx, zc, ridge + 0.2, "x", 1.35, 1.15, slope, "louvre-hall", line(0.74) - 0.1)
    westtimber(k)
    k.mass(k.under("z", xc, -72.9, -59.5, halfw, eavew, slopew, 0.02) ^ cube(-10.95, -10.8, 26.9, 28.2, -72.9, -59.5), MASS, "west")
    louvre(k, "kitchen", xc, -77.9, eavew + halfw * slopew + 0.24, "z", 1.6, 1.4, slopew, "louvre-kitchen", eavew + (halfw - 0.9) * slopew - 0.12)
    west_ = ("z", xc, halfw, eavew, slopew)
    k.weather(-18.1, -65.8, 0.95, 1.05, *west_, (1, 0), "chimney-dormitory")
    k.weather(-18.35, -77.2, 1.3, 1.35, *west_, (1, 0), "chimney-kitchen")
    k.weather(-13.2, -82.75, 1.1, 0.85, *west_, (-1, 0), "chimney-kitchen-north")
    zc, half, eave, slope = CHAPEL["zc"], CHAPEL["half"], CHAPEL["eave"], CHAPEL["slope"]
    k.weather(18.12, -64.4, 0.95, 0.95, "x", zc, half, eave, slope, (0, 1), "chimney-chapel")
    k.fit(k.roof("chapel", "x", zc, 7.5, 18.55, half, eave, slope), "roof", "roof-chapel")
    run = math.hypot(1, slope)
    for sign, a, b in ((1, -59.45, -59.2), (-1, -66.8, -66.55)):
        k.mass(k.under("x", zc, 7.5, 18.4, half, eave, slope, 0.02) ^ cube(7.5, 18.4, 27.3, 29, a, b), MASS, "chapel")
        n = np.array([0, 1 / run, sign * slope / run])
        at = lambda x, d: np.array([x, eave + (half - d) * slope, zc + sign * d]) - n * 0.05
        for x in np.linspace(8.2, 17.8, 17):
            k.fit(beam(at(x, 3.7), at(x, 4.02), 0.09, 0.12, n), WOOD, "roof-chapel")
    for a, b in ((7.0, 7.9), (18.0, 18.9)):
        k.mass(k.under("x", zc, a, b, half - 0.05, eave, slope, 0.05) ^ cube(-30, 30, 26, 40, -90, -50), MASS, "chapel")
    coping(k, "x", 7.0, 7.62, zc, half, eave, slope, "chapel")
    coping(k, "x", 18.35, 18.9, zc, half, eave, slope, "chapel")
    bellgable(k, 7.02, 7.62, zc, eave + half * slope)
    lean = [(-69.95, 27.1), (-66.7, 25.75), (-66.7, 25.95), (-69.95, 27.3)]
    k.fit(skin([[(x, y, z) for z, y in lean] for x in (6.85, 19.25)], lean), "lead", "roof-lobby")
    for x in np.arange(7.6, 19.2, 1.15):
        k.fit(beam((x, 25.99, -66.8), (x, 27.34, -69.95), 0.08, 0.09), "lead", "roof-lobby")
    for x in np.arange(8.4, 17.4, 0.6):
        k.fit(beam((x, 25.66, -66.6), (x, 27.03, -69.9), 0.12, 0.16), WOOD, "in-lobby")
    k.void(cube(8.2, 17.4, 24.8, 26.0, -69.6, -66.8) + hull([(x, y, z) for x in (8.2, 17.4) for y, z in ((24.8, -69.75), (24.8, -66.8), (25.6, -66.8), (26.95, -69.75))]), STONE, "in-lobby")
    k.fit(cube(16.0, 17.6, 24.9, 24.95, -69.6, -69.5), WOOD, "in-lobby")
    u = [(-0.27, 0.3), (-0.27, 0.0), (0.27, 0.0), (0.27, 0.3), (0.19, 0.3), (0.19, 0.08), (-0.19, 0.08), (-0.19, 0.3)]
    k.fit(skin([[(x, y + v, -67.02 + a) for a, v in u] for x, y in ((19.2, 25.98), (12.0, 25.86), (6.25, 25.72))], u), "lead", "roof-lobby")
    k.corbel(7.0, 25.74, -67.02, (-1, 0), 0.4, 0.45, 0.45, "lobby")
    k.place("spout", "lobby gutter", (6.25, 25.8, -67.02), (-1, 0), (0.38, 0.22))
    k.place("spout", "west valley south", (-10.2, 26.6, -72.6), (1, 1), (0.4, 0.3))


def westtimber(k):
    q = WEST
    xc, slope, half, eave = q["xc"], q["slope"], q["half"], q["eave"]
    run = math.hypot(1, slope)
    skip = lambda z: abs(z + 77.9) < 0.8
    stacks = ((-66.325, -65.275, -66.85, -64.85, 3.095), (-77.875, -76.525, -78.4, -76.4, 3.17))
    k.mass(cube(-11.25, -10.8, 26.5, 27.0, -72.95, -59.9) + cube(-18.0, -17.55, 26.5, 27.0, -82.2, -59.9), MASS, "west")
    plate = cube(xc - 3.57, xc - 3.35, 26.97, 27.19, -82.2, -59.85) - union([cube(-19, -17, 26, 28, a - 0.05, b + 0.05) for a, b, _, _, _ in stacks])
    k.fit(cube(xc + 3.35, xc + 3.57, 26.97, 27.19, -72.75, -59.85) + plate + cube(-11.95, -11.75, 26.67, 26.83, -72.7, -59.85), WOOD, "in-dormitory")
    soffit = lambda d: eave + (half - d) * slope - 0.125 * run
    shelf = soffit(2.445) + 0.03
    k.fit(cube(-12.06, -11.85, shelf - 0.18, shelf, -82.3, -73.45), WOOD, "in-kitchen")
    for z in np.linspace(-81.5, -74.3, 7):
        k.corbel(-11.9, shelf - 0.17, z, (-1, 0), 0.22, 0.2, 0.26, "kitchen")
    for s in (-1, 1):
        n = np.array([s * slope / run, 1 / run, 0])
        at = lambda d, z: np.array([xc + s * d, eave + (half - d) * slope, z]) - n * 0.05
        k.fit(beam(at(0.9, -78.97), at(0.9, -76.83), 0.14, 0.18, n), WOOD, "in-kitchen")
        if s < 0:
            for (_, _, a, b, d), room in zip(stacks, ("dormitory", "kitchen")):
                k.fit(beam(at(d, a - 0.02), at(d, b + 0.02), 0.12, 0.18, n), WOOD, "in-" + room)
    for z in (-77.9 - 0.74, -77.9 + 0.74):
        y = eave + (half - 0.9) * slope
        k.fit(cube(xc - 0.95, xc + 0.95, y - 0.24, y - 0.06, z - 0.07, z + 0.07), WOOD, "in-kitchen")
    for lo, hi, room, ties, joint in ((-82.1, -73.65, "kitchen", (-79.9, -75.9), 5.4), (-72.55, -60.0, "dormitory", (-70.85, -67.85, -64.35, -61.35), 5.8)):
        low, high = eave + 0.13, eave + 3.2
        for z in np.arange(lo + 0.2, hi, 0.5):
            stop = [d for _, _, a, b, d in stacks if a + 0.1 < z < b - 0.1]
            side = any(min(abs(z - a), abs(z - b)) < 0.1 for _, _, a, b, _ in stacks)
            for s in (-1, 1):
                n = np.array([s * slope / run, 1 / run, 0])
                at = lambda d, drop: np.array([xc + s * d, eave + (half - d) * slope, z]) - n * drop
                foot = stop[0] if stop and s < 0 else 3.45 if room == "kitchen" and s > 0 else 3.95
                k.fit(beam(at(foot, 0.04), at(0.96 if skip(z) else 0.02, 0.04), 0.14 if side and s < 0 else 0.11, 0.17, n), WOOD, "in-" + room)
            if room == "dormitory":
                k.fit(cube(-11.9, -11.8, 26.8, soffit(2.55) + 0.06, z - 0.05, z + 0.05), WOOD, "in-dormitory")
            if not skip(z):
                w = half - (high - eave) / slope - 0.12
                held = min(abs(z - t) for t in ties) < 0.1
                k.fit(beam((xc - w, high, z), (xc + w, high, z), 0.14 if held else 0.1, 0.17 if held else 0.13), WOOD, "in-" + room)
        k.fit(lengths((xc, high - 0.15, lo - 0.1), (xc, high - 0.15, hi + 0.1), (joint,), 0.18, 0.2), WOOD, "in-" + room)
        for z in ties:
            k.fit(beam((-17.92, low, z), (-10.88 if room == "dormitory" else -11.5, low, z), 0.27, 0.32, parts=3, bow=0.05, chamfer=0.03), WOOD, "in-" + room)
            k.fit(beam((xc, low + 0.1, z), (xc, high - 0.2, z), 0.2, 0.2, (1, 0, 0), chamfer=0.03), WOOD, "in-" + room)
            for s in (-1, 1):
                k.fit(beam((xc, high - 1.0, z), (xc, high - 0.22, z + s * 0.75), 0.09, 0.12, (1, 0, 0)), WOOD, "in-" + room)
                k.fit(beam((xc, high - 1.0, z), (xc + s * 0.75, high - 0.05, z), 0.09, 0.12, (0, 0, 1)), WOOD, "in-" + room)
                k.corbel(-17.55 if s < 0 else -12.0, low - 0.15, z, (-s, 0), 0.3, 0.26, 0.34, room)


def ways(k):
    y = COURT
    line = lambda name, *q: k.way(name, [(*p, 0.85, 1.95) for p in q])
    line("court to stores", (-9.6, y - 0.02, -64.75), (-11.9, y, -64.75), (-12.75, GRAIN, -64.75), (-13.4, GRAIN, -64.75), (-15.2, GRAIN, -63.0))
    line("kitchen to buttery", (-13.4, y, -71.6), (-13.0, y, -72.4), (-13.0, y, -73.5), (-13.0, COOK, -74.4))
    line("kitchen to hall", (-13.0, COOK, -74.6), (-12.8, COOK, -75.3), (-12.0, y, -75.3), (-9.0, y, -75.3), (-9.0, y, -76.1), (-6.4, y, -76.1), (0.6, y, -76.6), (2.2, y + 0.29, -77.6), (4.2, y + 0.29, -79.8), (8.2, y + 0.02, -79.8))
    line("court to hall", (-9.0, y, -71.0), (-9.0, y, -75.6))
    line("court to guard hall", (5.6, y - 0.2, -64.4), (6.95, y - 0.2, -64.4), (7.2, y, -64.4), (9.7, y, -64.4), (9.6, y, -61.5), (15.0, y, -61.6))
    line("court to great stair", (5.6, y - 0.18, -68.3), (6.95, y - 0.2, -68.3), (7.2, y, -68.3), (9.2, y, -68.3), (9.65, y, -68.2), (16.35, UPPER, -68.2), (16.75, UPPER, -67.6), (16.75, UPPER, -65.42), (14.85, UPPER, -65.36), (13.5, UPPER, -65.2), (13.0, UPPER, -62.95), (9.4, UPPER, -61.8))
    line("nave to altar", (13.0, UPPER, -62.95), (14.0, UPPER, -62.95), (14.6, UPPER + 0.16, -62.95), (15.2, UPPER + 0.16, -62.95))
    line("great stair to tower stair", (8.9, y, -68.3), (9.1, y, -68.75), (9.1, y + 0.58, -69.7), (9.1, y + 0.58, -70.75), (8.95, y + 0.58, -71.08), (8.33, y + 0.58, -71.38))
    line("old tower door", (16.9, UPPER, -68.4), (16.9, FLOORS[1], -69.75), (16.9, FLOORS[1], -73.0), (14.6, FLOORS[1], -76.5), (10.6, FLOORS[1], -76.5))
    cx, cz = VICE
    for i, name in enumerate(("armoury", "lords hall", "great chamber", "bedchamber", "watchroom")):
        y = FLOORS[i]
        inner = 20.3 - [2.7, 2.7, 2.5, 2.3, 2.3][i]
        path_ = [(7.85, y, -72.65), (9.3, y, -74.1)] + [(9.75, y, -74.55)] * (i == 0)
        if i in (0, 2, 3):
            z = -79.7 if i == 2 else -73.5
            path_ += [(10.9, y, -76.6)] * (i == 2) + [(11.4, y, z), (13.8, y, z)]
        if i == 1:
            path_ += [(11.0, y, -76.5), (14.2, y, -76.5)]
        if i > 0:
            path_ += [(15.8 if i < 4 else 14.0, y, -74.6), (inner - 0.5, y, cz - 1.85), (cx - 0.1, y, cz - 1.85), (cx, y, cz - 1.0)]
        line(name + " from stair to stair", *path_)
    line("strongroom", (7.85, 11.8, -72.65), (10.4, 11.8, -75.2), (13.0, 11.8, -76.9), (15.6, 11.8, -78.0))
    for i, name in ((1, "lords hall"), (2, "great chamber"), (3, "bedchamber")):
        line(name + " latrine", (16.9, FLOORS[i], -80.1), (18.85, FLOORS[i], -80.1))
    line("dormitory latrine", (-16.6, DORM, -69.65), (-19.2, DORM, -69.65))
    line("tower top", (7.85, FLOORS[5], -72.65), (9.4, FLOORS[5], -74.2), (12.2, FLOORS[5], -77.0))


def build(w):
    k = Keep(w)
    ways(k)
    grounds(k)
    courtstair(k)
    west(k)
    joints(k)
    pentice(k)
    hall(k)
    courthouses(k)
    chapel(k)
    gatechamber(k)
    tower(k)
    roofs(k)
    courtfaces(k)
    k.late.append(putlogs)
    k.finish()

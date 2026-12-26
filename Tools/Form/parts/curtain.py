import os
from functools import lru_cache
from world import *

BITE = 0.8
GRID = 0.81
HOUSES = {(0, 1): (0, 3.9), (0, 7): (2, 3.4)}
CLEAR = [(-35.2, -5.7, 1.0)]
KEEP_HOLES = {
    8: [(-66.05, 23.1, 0.6), (-71.69, 23.2, 0.6), (-74.79, 23.9, 0.6), (-71.9, 27.37, 0.7), (-63.24, 27.29, 0.7), (-69.96, 27.67, 0.4), (-79.74, 24.5, 0.7), (-78.71, 21.9, 0.2), (-69.95, 19.2, 0.4)],
    9: [(-6.14, 25.6, 0.7), (3.55, 25.6, 0.7), (-8.9, 22.6, 1.4), (10.09, 25.5, 0.7), (10.07, 28.4, 0.9), (19.1, 20.4, 0.4)],
    10: [(-66.23, 21.3, 1.6), (-61.41, 23.5, 0.3), (-62.6, 19.9, 0.4), (-77.75, 23.2, 0.7), (-75.67, 28.4, 0.9), (-73.96, 27.8, 0.2)],
    7: [(9.5, 23.1, 0.7), (12.57, 23.1, 0.7), (10.29, 28.0, 1.0), (14.89, 28.0, 1.0), (-1.81, 27.7, 0.7), (1.17, 27.7, 0.7), (3.97, 27.7, 0.5), (6.99, 27.7, 0.5), (4.45, 20.8, 0.3)],
}
PIPES = {10: [(-66.25, 0.75, 22.085, 21.8)]}
HOUSE_FILES = [os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "gatehouse", n) for n in ("west.py", "east.py")]
SHARED = os.environ.get("FORM_HOUSES", "0") == "1" or all("HALF = " in open(p).read() for p in HOUSE_FILES)
GATE_LEGS = tuple((plan.GATES[g]["wall"], plan.GATES[g]["leg"]) for g in ((1, 4) if SHARED else (0, 1, 2, 4)))
CROWN = 0.30
RIB = os.environ.get("FORM_RIB", "0") == "1" or plan.GATES[7]["at"][1] > -38
RIB_EDGE = 14.3
INSET = {(9, 1): 0.007}
OLD_HEAD = dict(at=(28, -41.9), width=5.6)
LANE = dict(line=[(29.5, -30.5), (29.4, -31.6), (27.9, -35.5), (27.8, -40.3), (28.0, -43.5)], deck=[12.85, 12.9, 14.85, 17.0, 17.0], wide=3.2, thick=0.8, over=3.4, tall=6.5, stop=-41.35, drain=1.15)
LOOSE = 1.0
WILD = {0: 1.9, 6: 0.6}
LIFTS = {0: (0, 0, 1, 0, 0, 0, 1, 0, 0), 1: (1, 1, 2, 2, 0, 0), 2: (2, 0, 0, 0, 1, 1), 3: (3, 3, 3, 3, 3, 0, 0, 1), 4: (0, 0, 0, 0, 1), 5: (1, 1, 0, 0, 0), 7: (0, 1, 0), 8: (2,), 9: (0, 1), 10: (1,)}
FEATURES = [
    dict(kind="jambs", wall=0, at=(-9.2, -2.27), wide=2.4, tall=2.7, rise=0.8, recess=0.18),
    dict(kind="filled", wall=1, at=(-51.4, -22.4), wide=0.5, tall=0.6, rise=0, recess=0.16, up=2.6),
    dict(kind="box", wall=1, at=(-51.7, -33), wide=1.6, sill=12.0, tall=2.7),
    dict(kind="box", wall=1, at=(-51.6, -17.6), wide=1.6, walk=True, up=9.0, tall=2.7),
    dict(kind="box", wall=4, at=(49.95, -83.0), wide=1.7, walk=True, slits=(-1,), up=9.0, tall=2.7),
    dict(kind="box", wall=4, at=(53.3, -70.06), wide=1.5, walk=True, slits=(1,), up=9.0, tall=2.7),
    dict(kind="box", wall=4, at=(56.1, -57.6), wide=1.65, walk=True, up=9.0, tall=2.7),
    dict(kind="bay", name="bend bay", wall=2, at=(-49.35, -73.75), wide=1.7, sill=15.75),
    dict(kind="filled", wall=2, at=(-52.6, -62), wide=1.2, tall=2.1, rise=0.5, recess=0.2, sill=12.75),
    dict(kind="filled", wall=3, at=(-6.7, -100.8), wide=2.8, tall=3.5, rise=1.4, recess=0.17),
    dict(kind="filled", wall=7, at=(6.3, -57.5), wide=1.0, tall=2.0, rise=0, recess=0.14, sill=17.0, stump=True),
    dict(kind="chase", wall=7, at=(-12.6, -58.2), wide=7.2, sill=18.1, beams=15.3),
    dict(kind="pockets", wall=8, at=(-19.6, -71.5), sill=20.4),
    dict(kind="ties", wall=8, at=(-19.4, -78.0), wide=3.6, sill=21.6),
    dict(kind="flue", wall=8, at=(-19.75, -67.9), wide=0.95, sill=14.5),
    dict(kind="filled", wall=9, at=(-6.2, -84.5), wide=1.25, tall=2.05, rise=0, recess=0.1, sill=16.9),
    dict(kind="filled", wall=10, at=(20.6, -70.0), wide=0.6, tall=1.4, rise=0.3, recess=0.15, sill=19.5),
    dict(kind="through", name="overflow", wall=2, at=(-48.3, -84.0), wide=0.3, tall=0.4, sill=13.75, fall=0.12),
    dict(kind="through", name="dung hatch", wall=3, at=(-10.15, -100.05), wide=0.8, tall=0.8, sill=16.6, fall=0.15),
    dict(kind="kept", name="outlet", wall=0, at=(-21.7, -5.1), wide=1.8, tall=2.0, sill=4.9),
    dict(kind="slot", name="mill slot", wall=6, at=(-33.5, -41.5), wide=1.1, tall=2.2, sill=12.1),
]
SLIP = {(5, 2): (5.6, 2.7, 0.24, 0.17)}
PROPS = {(5, 2, 0): 1.5}
COURT = dict(thick=1.6, high=4.5, breast=(0.4, 1.1), gate=(2.4, 2.8), rise=2.6, walls=[
    dict(name="west", a=(-4.0, -99.2), b=(-4.0, -85.4), inward=(1, 0), gate=-91.2, sill=21.5),
    dict(name="east", a=(21.0, -98.3), b=(21.0, -84.9), inward=(-1, 0), gate=-91.0, sill=21.1),
])
OTHER_STONE = True
BARE = os.environ.get("FORM_PROUD", "0") != "1"
STUCK = ("dressed", "lower_course", "lead")
REPAIRS = [dict(wall=5, at=(49.3, -24.0), wide=7.6, deep=0.07, quoins=False), dict(wall=6, at=(39.0, -46.6), wide=4.2, deep=0.05, quoins=False), dict(wall=1, at=(-51.2, -24.0), wide=4.4, deep=0.17, quoins=False, side=-1)]
BENDS = {(1, 1): "quoin", (1, 2): "quoin", (2, 3): "quoin", (2, 5): "quoin", (3, 1): "quoin", (3, 3): "quoin", (3, 4): "quoin", (3, 7): "quoin", (4, 1): "quoin", (4, 3): "round", (4, 4): "quoin", (5, 4): "round", (6, 2): "quoin", (6, 5): "round", (6, 7): "quoin"}
STEPPED = ((2, 5),)
BRINK = {(1, 4): 13.6, (1, 5): 13.6, (5, 2): 8.6, (5, 3): 8.6}
LADDERS = [(0, 0, -40.5, -35.9), (0, 0, -20.4, -17.0), (0, 0, 8.8, 14.4), (0, 0, 35.5, 38.5), (2, 1, -71.7, -68.1), (3, 0, -37.1, -34.5), (4, 1, -79.0, -75.0), (5, 1, -26.3, -17.1), (6, 0, -13.0, -4.5), (6, 0, 4.5, 8.0)]
CLEARED = LADDERS + [(0, 0, -23.6, -20.4), (6, 0, -4.5, 4.5)]
ROUTES = [np.array(plan.GATES[g]['at'], float) for g in (0, 1, 2, 3, 4, 5, 8)] + [np.array(p, float) for p in ((-28, -40), (28, -40))]
ARCHES = {(4, 1): 0.42, (5, 0): 0.5, (3, 1): 0.7, (2, 3): 0.5}
SPILLS = {(0, 6): (0.35,), (1, 2): (0.5,), (2, 4): (0.3,), (4, 2): (0.6,), (5, 1): (0.8,)}
SCARS = {(2, 2): (0.4, 3.0, 5.2), (0, 2): (0.62, 1.9, 3.0), (5, 2): (0.55, 2.6, 4.2)}


def seeded(name):
    return np.random.default_rng(int.from_bytes(hashlib.sha256(f"1/curtain/{name}".encode()).digest()[:8], "little"))


@lru_cache(maxsize=None)
def lattice(i, j, k):
    n = (i * 374761393 + j * 668265263 + k * 2147483647) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 32767.5 - 1


@lru_cache(maxsize=400000)
def noise(x, y, z):
    i, j, k = math.floor(x), math.floor(y), math.floor(z)
    a, b, c = x - i, y - j, z - k
    a, b, c = a * a * (3 - 2 * a), b * b * (3 - 2 * b), c * c * (3 - 2 * c)
    p, q, u, v = lattice(i, j, k), lattice(i, j + 1, k), lattice(i, j, k + 1), lattice(i, j + 1, k + 1)
    p += (lattice(i + 1, j, k) - p) * a
    q += (lattice(i + 1, j + 1, k) - q) * a
    u += (lattice(i + 1, j, k + 1) - u) * a
    v += (lattice(i + 1, j + 1, k + 1) - v) * a
    p += (q - p) * b
    u += (v - u) * b
    return p + (u - p) * c


def ease(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def found(spot):
    best = None
    for leg in legs(spot["wall"]):
        d = np.array(spot["at"], float) - leg.a
        s = min(max(float(d @ leg.along), 0.0), leg.length)
        far = float(np.hypot(*(np.array(spot["at"], float) - leg.at(s))))
        if best is None or far < best[0]:
            best = (far, leg.index, s)
    return best[1], best[2]


def ends(leg, s):
    return ease(min(s, leg.length - s) / 3.2)


def sway(leg, s):
    p = leg.at(min(max(s, 0), leg.length))
    return LOOSE * WILD.get(leg.wall, 1.0) * (0.10 * noise(p[0] / 7.5, 3.0, p[1] / 7.5) + 0.05 * noise(p[0] / 2.3, 8.0, p[1] / 2.3)) * ends(leg, s)


def sag(leg, s):
    p = leg.at(min(max(s, 0), leg.length))
    return LOOSE * WILD.get(leg.wall, 1.0) * (0.13 * ease(0.5 + 0.9 * noise(p[0] / 6.0, 17.0, p[1] / 6.0)) + 0.05 * ease(0.5 + 0.9 * noise(p[0] / 1.9, 23.0, p[1] / 1.9))) * ends(leg, s)


def sweep(rings, flat):
    n = len(flat[0])
    count = len(rings)
    faces = []
    for k in range(count - 1):
        for i in range(n):
            a, b, c, d = k * n + i, k * n + (i + 1) % n, (k + 1) * n + (i + 1) % n, (k + 1) * n + i
            faces += [(a, b, c), (a, c, d)] if (i + k) % 2 else [(a, b, d), (b, c, d)]
    faces += [(a, c, b) for a, b, c in fan(flat[0])]
    top = (count - 1) * n
    faces += [(top + a, top + b, top + c) for a, b, c in fan(flat[-1])]
    return solid([p for r in rings for p in r], faces)


class Run:
    def __init__(self, leg, w=None):
        r = seeded(f"run {leg.wall} {leg.index}")
        self.w, self.leg, self.top = w, leg, leg.walk - CROWN
        self.half = leg.thick / 2
        self.start, self.end = self.joint(0), self.joint(1)
        self.held, self.tops, self.leans, self.floors = {}, {}, {}, {}
        self.courses = []
        r = seeded(f"courses {leg.wall}")
        y = -12.0 + r.uniform(0, 0.3)
        big = r.uniform(0.32, 0.40)
        while y < 45:
            self.courses.append((y, r.uniform(-0.014, 0.014), r.uniform(-0.014, 0.014)))
            y += big * r.uniform(0.78, 1.28)
        self.proud = r.uniform(0.11, 0.16)
        r = seeded(f"patches {leg.wall} {leg.index}")
        self.patches = [(r.uniform(0.1, 0.9) * leg.length, r.uniform(0.25, 0.8), r.uniform(0.9, 2.6), r.uniform(0.7, 2.0), r.choice([-0.06, 0.05, 0.08])) for _ in range(int(leg.length / 9) + int(r.random() < 0.5))]
        self.scar = SCARS.get((leg.wall, leg.index))
        self.repairs = [(s, q) for q in REPAIRS if q["wall"] == leg.wall for k, s in [found(q)] if k == leg.index]
        self.marks = [(s, q) for q in FEATURES if q["wall"] == leg.wall for k, s in [found(q)] if k == leg.index]

    def joint(self, end):
        leg = self.leg
        p = leg.b if end else leg.a
        for wall in plan.WALLS:
            if plan.WALLS[wall]["ring"] != leg.ring:
                continue
            for other in legs(wall):
                if (wall, other.index) == (leg.wall, leg.index):
                    continue
                if min(np.hypot(*(other.a - p)), np.hypot(*(other.b - p))) < 0.05:
                    k = 1 + float(leg.out @ other.out)
                    if k > 0.4:
                        return ((leg.out + other.out) / k, other)
        return (leg.out, None)

    def place(self, s, off, y):
        leg = self.leg
        got = self.held.get(s)
        if got is None:
            shear = 0.0
            for gap, (m, other) in ((s, self.start), (leg.length - s, self.end)):
                if other is not None:
                    shear += float(m @ leg.along) * min(1.0, max(0.0, 1 - gap / 4.2))
            base, turn = leg.at(s), leg.out + leg.along * shear
            got = self.held[s] = (float(base[0]), float(base[1]), float(turn[0]), float(turn[1]), sway(leg, s), sag(leg, s))
        off = off + got[4]
        y = y - got[5] * min(1.0, max(0.0, (y - self.top + 1.2) / 1.2))
        return (got[0] + got[2] * off, y, got[1] + got[3] * off)

    def crest(self, s):
        out = self.tops.get(s)
        if out is not None:
            return out
        out = self.top
        for gap, (_, other) in ((s, self.start), (self.leg.length - s, self.end)):
            if other is not None:
                out += (other.walk - self.leg.walk) / 2 * (1 - ease(gap / 4.2))
        self.tops[s] = out
        return out

    def outer(self, s, y):
        lean = self.leans.get(s)
        if lean is None:
            p = self.leg.at(min(max(s, 0), self.leg.length))
            lean = (0.022 if self.leg.ring == "keep" else 0.040 if self.leg.ring == "outer" else 0.07) * (1 + 0.75 * noise(p[0] / 14, 5.0, p[1] / 14))
            self.leans[s] = lean
        level = BRINK.get((self.leg.wall, self.leg.index))
        toe = 0.0 if level is None else min(1.3, 0.21 * max(0.0, level + 0.35 * noise(self.leg.at(s)[0] / 5, 61.0, self.leg.at(s)[1] / 5) - y))
        return self.half + min(0.95, lean * max(0.0, self.crest(s) - y)) + toe

    def rough(self, s, y, row, side):
        x, _, z = self.place(s, self.half * side, y)
        b = 0.095 * noise(x / 8.5, y / 6.0, z / 8.5 + 40 * side) * ease((self.crest(s) - y) / 2.6) + 0.065 * noise(x / 3.1, y / 2.3, z / 3.1 + 40 * side) + 0.05 * noise(x / 1.3, y / 0.95, z / 1.3 + 9)
        fade = min(1.0, max(0.0, (self.crest(s) - y) / 1.1))
        if side > 0:
            up = y - self.level_of(s)
            if -0.5 < up < 2.6:
                b -= 0.11 * ease(0.55 + noise(x / 2.2, 31.0, z / 2.2)) * ease((up + 0.5) / 0.7) * ease((2.6 - up) / 1.7)
        for at, q in self.repairs:
            if q.get("side", 1) == side:
                k = ease((q["wide"] / 2 + 0.3 + 0.3 * noise(y / 1.1, at, 17.0) - abs(s - at)) / 0.65)
                b = b * (1 - 0.6 * k) + k * (q["deep"] + 0.045 * noise(x / 0.9 + 70, y / 0.55, z / 0.9))
        edge = min(1.0, max(0.0, min(s, self.leg.length - s) / 0.6))
        slip = SLIP.get((self.leg.wall, self.leg.index))
        if slip and side > 0:
            up = (y - self.level_of(s)) / max(1.0, self.top - self.level_of(s))
            b += edge * slip[2] * (1 + 0.5 * noise(s / 1.7, y / 1.5, 29.0)) * math.exp(-((s - slip[0]) / slip[1]) ** 2 - ((up - 0.42) / 0.24) ** 2)
        for at, high, wide, tall, deep in self.patches:
            if side > 0:
                c = self.leg.walk - 1.5 - high * 5
                k = 1.1 + 0.55 * noise(s * 0.8, y * 0.7, at)
                b += edge * deep * 0.8 * min(1.0, max(0.0, 1.2 * (k - math.hypot((s - at) / wide, (y - c) / tall))))
        if self.scar and side > 0:
            at, wide, tall = self.scar
            drop = (self.top - y) / tall
            if drop < 1:
                k = wide * (1 - drop) ** 0.6 * (1 + 0.35 * noise(y * 1.3, s * 0.4, 3.0))
                b += edge * (-0.10 + 0.05 * noise(s * 1.7, y * 1.9, 11.0)) * min(1.0, max(0.0, (k - abs(s - at * self.leg.length)) / 0.9))
        b = fade * (b + (row[1] if side > 0 else row[2]) * 2.2 * noise(x / 2.6, row[0] * 1.7, z / 2.6))
        for p, half, face, high in PIPES.get(self.leg.wall, ()) if side > 0 else ():
            axis = 0 if self.leg.wall in (7, 9) else 1
            k = ease((half + 2.0 - abs(self.leg.at(s)[axis] - p)) / 1.6) * ease((high + 1.4 - y) / 1.0)
            if k > 0:
                got = self.held[s]
                b += k * ((face - got[1 - axis]) / got[3 - axis] - got[4] - self.outer(s, y) - b)
        return b

    def dip(self, s, y, low):
        p = self.leg.at(s)
        slip = SLIP.get((self.leg.wall, self.leg.index))
        sunk = slip[3] * math.exp(-((s - slip[0] - 0.6) / slip[1]) ** 2) if slip else 0.0
        return (0.16 * noise(p[0] / 9, y / 8, p[1] / 9) - sunk) * ease((self.crest(s) - y) / 1.8)

    def skin(self, s, y, side=1):
        row = max((c for c in self.courses if c[0] <= y), default=(y, 0, 0))
        if side < 0:
            return -self.half - self.inward(s, y) - self.rough(s, y, row, -1)
        return self.outer(s, y) + self.rough(s, y, row, 1)

    def inward(self, s, y):
        return 0.012 * max(0, self.crest(s) - y) if self.leg.ring != "terrace" else 0

    def level(self, y):
        return min((c[0] for c in self.courses), key=lambda v: abs(v - y))

    def inside(self, s):
        return self.w.ground(*self.leg.at(s, -self.half - 0.6))

    def outside(self, s):
        g = self.w.ground
        return max(g(*self.leg.at(s, self.half + d)) for d in (0.5, 1.1))

    def level_of(self, s):
        k = int(math.floor(s / 0.8))
        for i in (k, k + 1):
            if i not in self.floors:
                self.floors[i] = self.outside(i * 0.8)
        t = s / 0.8 - k
        return self.floors[k] * (1 - t) + self.floors[k + 1] * t

    def lowest(self, s0, s1):
        g = self.w.ground
        return min(g(*self.leg.at(s, side * (self.half + d))) for s in np.linspace(s0, s1, 7) for side in (-1, 1) for d in (0.3, 1.2, 2.4))


KEPT = {}


def free(leg):
    key = (leg.wall, leg.index)
    if key not in KEPT:
        KEPT[key] = spans_of(leg)
    return KEPT[key]


def spans_of(leg):
    if (leg.wall, leg.index) in GATE_LEGS:
        return []
    step, open_, spans, start = 0.05, [], [], None
    mid = leg.at(leg.length / 2)
    close = [t for t in plan.TOWERS.values() if np.hypot(*(mid - np.array(t['at']))) < leg.length / 2 + t['radius'] * 1.5]
    n = int(round(leg.length / step))
    def shut(s):
        p = leg.at(s)
        for t in close:
            d = p - np.array(t["at"])
            if t["shape"] == "square":
                if max(abs(d[0]), abs(d[1])) < t["radius"] - BITE:
                    return True
            elif np.hypot(*d) < t["radius"] - BITE:
                return True
        house = HOUSES.get((leg.wall, leg.index))
        if house and abs(float((p - np.array(plan.GATES[house[0]]["at"])) @ leg.along)) < house[1] - 0.35:
            return True
        if RIB and (leg.wall, leg.index) == (6, 5) and p[0] > RIB_EDGE:
            return True
        heads = [plan.GATES[g] for g in leg.gates if g == 6 or g == 7 and not RIB]
        if RIB and (leg.wall, leg.index) == (6, 6):
            heads.append(OLD_HEAD)
        for q in heads:
            wide = q["width"] / 2 + 0.05
            if abs(float((p - np.array(q["at"])) @ leg.along)) < wide:
                return True
        if leg.ring == "terrace":
            for wall, half in ((1, 1.7), (2, 1.5), (5, 1.7)):
                for other in legs(wall):
                    e = p - other.a
                    t = min(max(float(e @ other.along), 0), other.length)
                    if np.hypot(*(p - other.at(t))) < half - 0.35:
                        return True
        return False
    for i in range(n + 1):
        s = leg.length * i / n
        if shut(s):
            if start is not None:
                spans.append((start, s))
                start = None
        elif start is None:
            start = s
    if start is not None:
        spans.append((start, leg.length))
    return [(a, b) for a, b in spans if b - a > 0.35]


def divide(a, b, r, low=5.2, high=8.6):
    n = max(1, int(round((b - a) / ((low + high) / 2))))
    while (b - a) / n > high + 0.4:
        n += 1
    cuts = [a] + [a + (b - a) * k / n + (r.uniform(-0.8, 0.8) if n > 1 else 0) for k in range(1, n)] + [b]
    return list(zip(cuts, cuts[1:]))


def pieces(leg):
    r, out = seeded(f"cuts {leg.wall} {leg.index}"), []
    for a, b in free(leg):
        for p, q in divide(a, b, r):
            out.append((p, q, f"wall/{leg.wall}/{leg.index}/{len(out)}"))
    return out


def face(leg, s, y, side):
    return Run(leg).skin(s, y, side)


def columns(a, b, r, step=GRID):
    n = max(1, int(round((b - a) / step)))
    inner = [a + (b - a) * (k + r.uniform(-0.22, 0.22)) / n for k in range(1, n)]
    return [a] + inner + [b]


def pinned(cols, spots):
    out = list(cols)
    for s in spots:
        if cols[0] + 0.12 < s < cols[-1] - 0.12:
            out = [c for c in out if c in (cols[0], cols[-1]) or abs(c - s) > 0.1] + [s]
    return sorted(out)


ROOMS = [(-3.2, 1.7, -88.9, -85.4), (-9.6, -4.8, -99.5, -93.3)]


def roomy(x, z, edge=0.0):
    return any(x0 - edge < x < x1 + edge and z0 - edge < z < z1 + edge for x0, x1, z0, z1 in ROOMS)


def clear_of_rooms(base, way, out, s0, s1):
    free, start = [], None
    for s in np.append(np.arange(s0, s1, 0.05), s1):
        held = any(roomy(*(base + way * s + out * o), -0.15) for o in (0.05, 0.5, 1.0))
        if held and start is not None:
            free.append((start, s - 0.05))
        start = None if held else s if start is None else start
    return free + ([(start, s1)] if start is not None else [])


def masked(run, s):
    return run.leg.wall == 0 and -28.7 < run.leg.at(s)[0] < -22.6


def kept_clear(run, s):
    p = run.leg.at(s)
    return any(math.hypot(p[0] - x, p[1] - z) < far for x, z, far in CLEAR)


def quiet(run, s, y):
    if kept_clear(run, s):
        return True
    p = run.leg.at(s)[0 if run.leg.wall in (7, 9) else 1]
    if any(abs(p - u) < 0.95 and abs(y - v) < tall + 0.7 for u, v, tall in KEEP_HOLES.get(run.leg.wall, ())):
        return True
    for at, q in run.repairs:
        if q.get("side", 1) > 0 and abs(s - at) < q["wide"] / 2 + 0.4:
            return True
    for at, q in run.marks:
        low = q["sill"] + plan.LIFT if "sill" in q else run.level_of(at) + q.get("up", 0)
        if abs(s - at) < q.get("wide", 2.4) / 2 + 0.9 and low - 1.2 < y < low + q.get("tall", 6) + 1.1:
            return True
    k = ARCHES.get((run.leg.wall, run.leg.index))
    if k is not None and abs(s - k * run.leg.length) < 2.6 and y < run.level_of(s) + 6.5:
        return True
    return run.leg.wall == 3 and -9.2 < run.leg.at(s)[0] < 3.0


def jambs(w, run, piece, s, half, low, high, r, sides=(-1, 1), proud=0.0):
    for side in sides:
        y, k = low, int(r.integers(0, 2))
        while y < high - 0.12:
            t = min(high, y + r.uniform(0.26, 0.5))
            far, d, turn = (r.uniform(0.38, 0.8) if k % 2 else r.uniform(0.22, 0.48)), r.uniform(0.002, 0.009) + proud, r.uniform(-0.007, 0.007)
            pts = []
            for u in (half + 0.005, half + far):
                for v in (y, t):
                    o = max(run.skin(s + side * u, v), run.skin(s + side * (half + far / 2), (y + t) / 2) - 0.03)
                    pts += [run.place(s + side * u, o + d + turn * (u > half + 0.1), v), run.place(s + side * u, o - 0.3, v)]
            w.add(hull(pts), "dressed", piece)
            y, k = t, k + (r.random() < 0.8)


def ring(w, run, piece, s, half, y, rise, r):
    n = max(7, int(half * 14))
    n += 1 - n % 2
    cuts = np.cumsum([0.0] + [r.uniform(0.75, 1.3) for _ in range(n)])
    for k in range(n):
        t0, t1 = math.pi * cuts[k] / cuts[-1], math.pi * cuts[k + 1] / cuts[-1]
        d, far = r.uniform(0.003, 0.014), r.uniform(0.24, 0.46)
        pts = []
        for t in (t0 + 0.01, t1 - 0.01):
            for m in (-0.03, far):
                u, v = -math.cos(t) * (half + m), y + math.sin(t) * (rise + m)
                o = run.skin(s + u, v)
                pts += [run.place(s + u, o + d, v), run.place(s + u, o - 0.3, v)]
        w.add(hull(pts), "dressed", piece)


def block_at(run, s, u, y, sizes, out, back, r, tilt=0.0):
    pts = []
    for i in (-1, 1):
        for j in (-1, 1):
            p, v = s + u + i * sizes[0] / 2 + r.uniform(-0.02, 0.02), y + j * sizes[1] / 2 + tilt * i * sizes[0] / 2
            o = run.skin(p, v) if out < 0.05 else run.skin(s + u, y)
            pts += [run.place(p, o + out + r.uniform(-1, 1) * min(0.02, 0.25 * abs(out)), v), run.place(p, o - back, v)]
    return hull(pts)


class Smooth:
    def __init__(self, w, kinds=STUCK):
        self.w, self.kinds = w, kinds

    def __getattr__(self, name):
        return getattr(self.w, name)

    def add(self, solid, kind=None, *rest, **more):
        if kind not in self.kinds:
            self.w.add(solid, kind, *rest, **more)


def smooth(w):
    return Smooth(w) if BARE else w


def feature(w, run, piece, s, q, r):
    leg, kind = run.leg, q["kind"]
    if kind in ("filled", "jambs", "chase", "ties"):
        w = smooth(w)
    low = q["sill"] + plan.LIFT if "sill" in q else run.level_of(s) + q.get("up", -0.35)
    if kind in ("filled", "jambs"):
        wide, tall, rise = q["wide"], q["tall"], q["rise"]
        o = min(run.skin(s + u * wide / 2, low + tall * v) for u in (-0.9, 0, 0.9) for v in (0.3, 0.8))
        deep = 1.4
        for slim, back, kind_ in ((0.0, q["recess"] - 0.002, "wall_face"), (0.0, q["recess"], "rubble")):
            if rise:
                at = run.place(s, o + deep / 2 - back, low)
                w.cut(arch((at[0], at[2]), leg.out, wide - 2 * slim, tall - slim, deep, low, rise=rise - slim, sides=12), kind_, piece)
            else:
                w.cut(hull([run.place(s + i * (wide / 2 - slim), o + d, low + v) for i in (-1, 1) for d in (-back, 0.9) for v in (0, tall - slim)]), kind_, piece)
        if rise:
            ring(w, run, piece, s, wide / 2, low + tall - rise, rise, r)
        else:
            w.add(block_at(run, s, 0.04, low + tall + 0.16, (wide + 0.62, 0.32), 0.012, 0.35, r, 0.0), "dressed", piece)
        w.add(block_at(run, s, -0.05, low - 0.13, (wide + 0.4, 0.22), 0.03, 0.35, r, -0.01), "dressed", piece)
        if q.get("seat"):
            for u in (-1.75, -0.3, 1.5):
                w.add(block_at(run, s, u, low - 0.55 + r.uniform(-0.1, 0.1), (r.uniform(0.7, 1.2), 0.6), r.uniform(0.35, 0.8), 0.4, r, r.uniform(-0.05, 0.05)), "lower_course", piece)
        if q.get("stump"):
            g = run.level_of(s)
            for u, wide, out, h in ((0.2, 1.7, 0.35, 0.42), (1.35, 0.8, 0.24, 0.3), (-0.4, 0.7, 0.28, 0.85)):
                w.add(block_at(run, s, u, g + h - 0.7, (wide, 1.4), out, 0.4, r, r.uniform(-0.03, 0.03)), "lower_course", piece)
    elif kind in ("through", "slot"):
        half, tall, back = q["wide"] / 2, q["tall"], -run.half - 1.2
        front = max(run.skin(s + u, low + v) for u in (-half, 0, half) for v in (0, tall / 2)) + 1.0
        drop = q.get("fall", 0.0)
        if kind == "through":
            if half > 0.3:
                jambs(w, run, piece, s, half, low - 0.02, low + tall, r)
                w.add(block_at(run, s, 0.05, low + tall + 0.13, (q["wide"] + 0.5, 0.26), 0.007, 0.35, r), "dressed", piece)
            w.cut(hull([run.place(s + i * half, v, low + y) for i in (-1, 1) for v, k in ((back, 0.0), (front, drop)) for y in (-k, tall)]), "wall_face", piece)
        else:
            jambs(w, run, piece, s, half, low + 0.012, run.top - 0.05, r)
            lip = run.skin(s, low - 0.2)
            w.add(hull([run.place(s + i * u, v, y) for i in (-1, 1) for u, v, y in ((half + 0.12, lip - 0.5, low), (half + 0.12, lip - 0.5, low - 0.34), (half + 0.05, lip + 0.38, low - 0.05), (half + 0.05, lip + 0.33, low - 0.24))]), "dressed", piece)
            for i in (-1, 1):
                feet, tops = [], []
                for u, v in ((half - 0.05, -0.26), (half + r.uniform(0.42, 0.52), -0.26), (half + r.uniform(0.42, 0.52), run.half - 0.12), (half - 0.05, run.half - 0.12)):
                    feet.append(run.place(s + i * u, v, leg.walk - 0.5))
                    tops.append(run.place(s + i * (u - 0.02 * (u > half)), v, leg.walk + 1.34 + r.uniform(-0.06, 0.05)))
                w.add(hull(feet + tops), dict(side="wall_face", top="block"), piece)
            w.cut(hull([run.place(s + i * half, v, low + y) for i in (-1, 1) for v in (back, front) for y in (0.0, tall)]), dict(side="wall_face", bottom="paving"), piece)
        w.place("opening", f"{q['name']} {piece}", run.place(s, run.half, low), leg.out, (q["wide"], tall))
    elif kind == "bay":
        bay(w, run, piece, s, q, low, r)
    elif kind == "box":
        half, high = q["wide"] / 2, q.get("walk")
        low = leg.walk if high else low
        o = max(run.skin(s + u, min(low + v, run.top - 0.1)) for u in (-half, 0, half) for v in (-0.6, 0, 1.2, 2.2))
        near, far, front = (o + 0.16, o + 0.94, o + 1.19) if high else (2.45, 3.3, 3.55)
        put = lambda u, d, y: run.place(s + u, d - sway(leg, s), y)
        shake = lambda: r.uniform(-0.025, 0.025)
        for i in (-1, 1):
            for d, y0, y1 in ((front - 0.8, -1.1, -0.76), (front - 0.47, -0.8, -0.46), (front - 0.15, -0.5, -0.16)):
                a = half - 0.16 + shake()
                w.add(hull([put(i * (a + e), v, low + y) for e in (-0.155, 0.155) for v, y in ((o - 0.4, y0), (d - 0.2, y0 + shake()), (d, y0 + 0.14), (d, y1), (o - 0.4, y1))]), "dressed", piece)
        shell = [[put(u, v, low + y) for u, v in ((-half + shake(), o - 0.3), (-half + shake(), front), (half + shake(), front + shake()), (half + shake(), o - 0.3))] for y in (-0.2, 0.7, 1.55)]
        w.add(loft(shell), "wall_face", piece)
        w.add(hull([put(i * (half + 0.07), v, low + y) for i in (-1, 1) for v, y in ((o - 0.4, 1.5), (front + 0.09, 1.5), (front + 0.09, 1.62), (o - 0.05, 2.45), (o - 0.4, 2.45))]), dict(side="wall_face", top="block"), piece)
        w.cut(hull([put(i * (half - 0.25), v, low + y) for i in (-1, 1) for v in (near, far) for y in (-0.6, 0.4)]), "wall_face", piece)
        w.cut(hull([put(i * (half - 0.25), v, low + y) for i in (-1, 1) for v, y in ((o + 0.1, 0.0), (far, 0.0), (far, 1.42), (o + 0.1, 1.85))]), dict(side="wall_face", bottom="paving", top="wall_face"), piece)
        w.cut(hull([put(i * 0.45, v, low + y) for i in (-1, 1) for v in (o - 0.6 if high else -run.half - 1.0, o + 0.3) for y in (0.0, 1.8)]), dict(side="wall_face", bottom="paving", top="wall_face"), piece)
        w.cut(hull([put(i * e, v, low + y) for i in (-1, 1) for v, e in ((far - 0.15, 0.2), (front + 0.3, 0.05)) for y in (0.55, 1.2)]), "opening", piece)
        for i in q.get("slits", (-1, 1)) if high else ():
            mid = (near + far) / 2
            w.cut(hull([put(i * u, mid + k * e, low + y) for k in (-1, 1) for u, e, y0, y1 in ((half - 0.3, 0.2, 0.5, 1.25), (half + 0.2, 0.045, 0.1, 1.15)) for y in (y0, y1)]), "opening", piece)
        w.way(f"drop box {leg.wall} at {leg.at(s)[1]:.0f}" if high else "drop box by Shepherd's door", [put(0, v, low) for v in (o - 0.4 if high else -run.half - 0.4, o - 0.2 if high else 0.0, near - 0.3 if not high else o + 0.1)])
    elif kind == "chase":
        half, u, was = q["wide"] / 2, -q["wide"] / 2, None
        profile = lambda: (r.uniform(-0.03, 0.03), r.uniform(0.09, 0.15), r.uniform(0.07, 0.12))
        while u < half - 0.1:
            e = min(half, u + r.uniform(0.7, 1.9))
            y = low + 0.045 * (u + e) / 2
            if r.random() > 0.14:
                was, then, pts = was or profile(), profile(), []
                for v, (lift, h, d) in ((u, was), (e, then)):
                    m = low + 0.045 * v + lift
                    o = run.skin(s + v, m)
                    pts += [run.place(s + v, o - d, m - h / 2), run.place(s + v, o - d, m + h / 2), run.place(s + v, o + 0.3, m - h), run.place(s + v, o + 0.3, m + h * 0.7)]
                w.cut(hull(pts), "opening", piece)
                was = then
            else:
                was = None
            if r.random() < 0.4:
                w.add(block_at(run, s, (u + e) / 2, y + 0.2, (min(0.8, e - u), 0.09), r.uniform(0.07, 0.15), 0.3, r), "dressed", piece)
            u = e
        for k, u in enumerate((-3.05, -1.6, 0.35, 2.75)):
            y = q["beams"] + plan.LIFT + r.uniform(-0.16, 0.13)
            w.cut(block_at(run, s, u, y, (0.29 + r.uniform(-0.05, 0.05), 0.33 + r.uniform(-0.06, 0.05)), 0.35, 0.45, r), "opening", piece)
            w.add(block_at(run, s, u, y - 0.02, (0.23, 0.27), (0.34, 0.05, 0.16, -0.12)[k], 0.7, r), "timber", piece)
    elif kind == "pockets":
        for u in (-1.6, 1.35):
            w.cut(block_at(run, s, u, low + r.uniform(-0.1, 0.1), (0.34, 0.4), 0.35, 0.4, r), "opening", piece)
    elif kind == "ties":
        for u, y in ((-1.7, low), (0.1, low + 0.35), (1.75, low - 0.2)):
            for sizes, tilt in (((0.95, 0.1), 0.7), ((0.95, 0.1), -0.8)):
                w.add(block_at(run, s, u, y, sizes, 0.07, 0.2, r, tilt), "lead", piece)
    elif kind == "flue":
        y, rings = low - 0.05, []
        ys = np.linspace(y, run.top - 1.3, 24)
        skins = [max(run.skin(s + u, v) for u in (-q["wide"] / 2, 0, q["wide"] / 2)) for v in ys]
        slope, base = np.polyfit(ys, skins, 1)
        base += max(o - slope * v - base for v, o in zip(ys, skins)) + 0.2
        while True:
            k, x, z = 0.004 * noise(y / 0.6, 3.0, s), 0.008 * noise(y / 1.1, 7.0, s), q["wide"] / 2 + 0.006 * noise(y / 0.9, 13.0, s)
            o, f = run.skin(s, y), slope * y + base + k
            rings.append([run.place(s + u, v, y) for u, v in ((x - z, o - 0.4), (x - z, f), (x + z, f), (x + z, o - 0.4))])
            if y >= run.top - 1.3:
                break
            y = min(y + 0.55, run.top - 1.3)
        w.add(loft(rings), "wall_face", piece)
        w.add(hull([run.place(s + u, d, v) for u in (-q["wide"] / 2, q["wide"] / 2) for d, v in ((o - 0.4, y - 0.1), (f - 0.008, y - 0.1), (run.skin(s, y + 0.5) - 0.05, y + 0.5), (o - 0.4, y + 0.5))]), "dressed", piece)


def bay(w, run, piece, s, q, low, r):
    leg, half, rear, side = run.leg, q["wide"] / 2, (-1.10, -0.35), -1
    o = max(run.skin(s + u, low + v) for u in (-half, 0, half) for v in (-0.9, -0.3, 0.4, 1.2, 2.0, 2.8))
    far, front, room = o + 0.95, o + 1.2, 2.05
    put = lambda u, d, y: run.place(s + u, d - sway(leg, s), low + y)
    shake = lambda: r.uniform(-0.025, 0.025)
    for i in (-1, 0, 1):
        for d, y0, y1 in ((front - 0.8, -1.15, -0.78), (front - 0.46, -0.84, -0.48), (front - 0.14, -0.52, -0.16)):
            a = i * (half - 0.17) + shake()
            w.add(hull([put(a + e, v, y) for e in (-0.155, 0.155) for v, y in ((o - 0.45, y0), (d - 0.2, y0 + shake()), (d, y0 + 0.14), (d, y1), (o - 0.45, y1))]), "dressed", piece)
    w.add(loft([[put(u, v, y) for u, v in ((-half + shake(), o - 0.4), (-half + shake(), front), (half + shake(), front + shake()), (half + shake(), o - 0.4))] for y in (-0.2, 0.7, 1.5, room + 0.2)]), "wall_face", piece)
    w.add(hull([put(i * (half + 0.07), v, y) for i in (-1, 1) for v, y in ((o - 0.45, room + 0.14), (front + 0.09, room + 0.14), (front + 0.09, room + 0.27), (o - 0.05, room + 1.05), (o - 0.45, room + 1.05))]), dict(side="wall_face", top="block"), piece)
    box = lambda us, vs, ys: hull([put(u, v, y) for u in us for v in vs for y in ys])
    rise_ = leg.walk - low
    ladder = [hull([put(u + e, rear[0] + (0.46 if low_ else 0.07) + k, -0.05 if low_ else rise_ + 0.02) for low_ in (True, False) for e in (-0.035, 0.035) for k in (-0.035, 0.035)]) for u in (-0.24, 0.24)]
    n = int(rise_ / 0.29)
    for k in range(1, n + 1):
        y = k * rise_ / (n + 1)
        v = rear[0] + 0.46 - 0.39 * y / rise_
        ladder.append(hull([put(u, v + a, y + b) for u in (-0.26, 0.26) for a, b in ((-0.022, 0.0), (0.022, 0.0), (0.0, 0.022), (0.0, -0.022))]))
    ladder = sum(ladder, Manifold())
    w.add(ladder, "timber", piece)
    void = [box((-half + 0.26, half - 0.26), (o + 0.02, far), (0.0, room)), box((-0.42, 0.42), (rear[0], o + 0.1), (0.0, 1.95))]
    w.cut(void[0] + void[1] - ladder, dict(side="wall_face", bottom="paving", top="wall_face"), piece)
    w.cut(box((-0.4, 0.4), rear, (1.0, rise_ + 0.12)) - ladder, "wall_face", piece, "built")
    w.cut(box((-half + 0.34, half - 0.34), (o + 0.2, o + 0.5), (-1.3, 0.1)), "wall_face", piece)
    w.cut(hull([put(i * e, v, y) for i in (-1, 1) for v, e in ((far - 0.15, 0.22), (front + 0.3, 0.05)) for y in (0.6, 1.5)]), "opening", piece)
    mid = o + 0.5
    w.cut(hull([put(side * u, v + d, y) for u, v, e, y0, y1 in ((half - 0.32, mid - 0.06, 0.26, 0.45, 1.6), (half - 0.1, mid + 0.06, 0.06, 0.2, 1.5)) for d in (-e, e) for y in (y0, y1)]), "opening", piece)
    w.cut(hull([put(side * u, v + d, y) for u, v, e, y0, y1 in ((half - 0.12, mid + 0.06, 0.06, 0.2, 1.5), (half + 0.35, mid + 0.36, 0.2, -0.3, 1.5)) for d in (-e, e) for y in (y0, y1)]), "opening", piece)
    w.place("slit", f"{q['name']} loop", put(side * half, mid + 0.06, 0.2), leg.along * side, (0.12, 1.3))
    w.place("slit", f"{q['name']} front", put(0, front, 0.6), leg.out, (0.1, 0.9))
    w.way(q["name"], [put(0, -0.05, 0), put(0, o + 0.1, 0), put(0, mid + 0.1, 0)])


def gallery(w, run, piece, a, b, r):
    y = run.top - 1.25
    s = math.ceil(a / 1.55) * 1.55
    while s < b - 0.4:
        if s > a + 0.4 and r.random() < 0.62:
            w.cut(block_at(run, s, r.uniform(-0.12, 0.12), y + r.uniform(-0.05, 0.05), (r.uniform(0.17, 0.23), r.uniform(0.18, 0.25)), 0.3, r.uniform(0.2, 0.55), r), "opening", piece)
        s += 1.55


def seamed(leg, cols):
    out = list(cols)
    if -0.1 < out[0] < -1e-6:
        out = [out[0], 0.0] + [s for s in out[1:] if s > 0.05]
    if 1e-6 < out[-1] - leg.length < 0.1:
        out = [s for s in out[:-1] if s < leg.length - 0.05] + [leg.length, out[-1]]
    return out


def tuck(leg, s):
    return 0.05 if -0.1 < s < -1e-6 or 1e-6 < s - leg.length < 0.1 else 0.0


def body(run, cols, low, a, b):
    high = run.top
    foot = [min(run.w.ground(*run.leg.at(s, side * (run.half + d))) for s in np.linspace(a, b, 7) for d in (0.3, 1.0, 1.8)) for side in (-1, 1)]
    rows = [[(low, 0, 0)] + [c for c in run.courses if max(low + 0.2, g - 0.7) < c[0] < high - 0.14] + [(high, 0, 0)] for g in foot]
    order = {c[0]: i for i, c in enumerate(run.courses)}
    rise_ = min(run.inside(s) for s in np.linspace(0, run.leg.length, 13)) + 4.0
    rows[0] = [c for i, c in enumerate(rows[0]) if i in (0, len(rows[0]) - 1) or c[0] < rise_ or order[c[0]] % 2]
    rings, flat = [], []
    for s in seamed(run.leg, cols):
        poly, back = [], tuck(run.leg, s)
        for y, p, q in rows[1]:
            v = y + run.dip(s, y, low)
            poly.append((run.outer(s, v) + (run.rough(s, v, (y, p, q), 1) if y > low else 0) - back, v - back))
        for y, p, q in rows[0][::-1]:
            v = y + run.dip(s, y, low)
            poly.append((-run.half - run.inward(s, v) - (run.rough(s, v, (y, p, q), -1) if y > low else 0) + back, v - back))
        flat.append(poly)
        rings.append([run.place(s, o, y) for o, y in poly])
    run.front = (list(seamed(run.leg, cols)), [row[0] for row in rows[1]], rings, flat)
    return sweep(rings, flat)


def skirt(run, state, r):
    leg, out, s = run.leg, [], 0.0
    while s < leg.length - 0.01:
        e = s + r.uniform(3.5, 9.0)
        if leg.length - e < 2.4:
            e = leg.length
        g = [run.outside(v) for v in np.linspace(s, e, 5)]
        low, high = min(g), max(g)
        y = state.get("y")
        if y is None or y - high < 0.25 or y - low > 2.2 or r.random() < 0.08:
            want = high + r.uniform(0.4, 1.1)
            if y is not None and abs(want - y) < 1.2:
                want = y + math.copysign(r.uniform(0.36, 0.8), want - y)
            y = run.level(want)
        y = min(y, run.level(run.top - 1.7))
        state["y"] = y
        gone = r.random() < 0.5 if "gone" not in state else state["gone"] != (r.random() < 0.3)
        state["gone"] = gone
        if high > y - 0.1:
            gone = True
        out.append((s, e, y, gone))
        s = e
    return out


def parted(run, skirts):
    out, axis = list(skirts), 0 if run.leg.wall in (7, 9) else 1
    spans = [(at - q["wide"] / 2 - 0.75, at + q["wide"] / 2 + 0.75) for at, q in run.marks if q["kind"] in ("jambs", "filled") and "sill" not in q and "up" not in q]
    for p, half, _, _ in PIPES.get(run.leg.wall, ()):
        s = (p - run.leg.a[axis]) / run.leg.along[axis]
        if -half < s < run.leg.length + half:
            spans.append((s - half, s + half))
    for near, far in spans:
        kept = []
        for s0, s1, top, gone in out:
            if gone or s1 <= near or s0 >= far:
                kept.append((s0, s1, top, gone))
                continue
            if s0 < near:
                kept.append((s0, near, top, gone))
            kept.append((max(s0, near), min(s1, far), top, True))
            if s1 > far:
                kept.append((far, s1, top, gone))
        out = kept
    return out


def stepped(a, b, top, left, right, r):
    steps = {}
    for end, floor in ((0, left), (1, right)):
        y, out = top, []
        while floor is not None and y - floor > 0.12 and len(out) < 12:
            h = r.uniform(0.17, 0.33)
            y -= h
            out.append((max(0.45, h * r.uniform(1.7, 3.2)), y))
        steps[end] = out
    long = [sum(q[0] for q in steps[end]) for end in (0, 1)]
    room = (b - a) * (0.82 if min(long) == 0 else 0.44)
    out, ends_ = [], []
    for end in (0, 1):
        x, scale, mine = (b, a)[end == 0], min(1.0, room / max(long[end], 1e-6)), []
        for wide, y in steps[end][::-1]:
            u = x + wide * scale * (1 if end == 0 else -1)
            mine.append((min(x, u), max(x, u), y))
            x = u
        ends_.append(x)
        out.append(mine)
    return out[0] + [(ends_[0], ends_[1], top)] + out[1][::-1]


def fits(a, b, top, left, right):
    need = [2.6 * max(0.0, top - v - 0.12) for v in (left, right) if v is not None]
    return max(need, default=0) < (0.44 if len(need) == 2 else 0.8) * (b - a)


def shown(run, skirts, was, then):
    out = []
    for k, (s0, s1, top, gone) in enumerate(skirts):
        near = [(None if skirts[j][3] else skirts[j][2]) if 0 <= j < len(skirts) else v for j, v in ((k - 1, was), (k + 1, then))]
        floors = [run.outside(min(max(s, 0.0), run.leg.length)) - 0.1 if v is None else v if v < top - 0.1 else None for s, v in zip((s0, s1), near)]
        out.append((s0, s1, top, gone or not fits(s0, s1, top, *floors)))
    return out


def plinth(w, run, piece, a, b, low, skirts, r, was, then):
    for k, (s0, s1, top, gone) in enumerate(skirts):
        if gone or min(b, s1) - max(a, s0) < 0.02:
            continue
        sides = []
        for end, s, j, far in ((0, s0, k - 1, was), (1, s1, k + 1, then)):
            other = (None if skirts[j][3] else skirts[j][2]) if 0 <= j < len(skirts) else far
            floor = run.outside(min(max(s, 0.0), run.leg.length)) - 0.1
            sides.append(floor if other is None else other if other < top - 0.1 else None)
        chunks = stepped(s0, s1, top, *sides, seeded(f"ledge {run.leg.wall} {run.leg.index} {k}"))
        first, last = chunks[0][0], chunks[-1][1]
        deep = run.proud
        g = min(run.outside(s) for s in np.linspace(s0, s1, 9))
        rows = [low] + [c[0] for c in run.courses if g - 0.6 < c[0] < top + 0.6]
        for u, v, t in chunks:
            u = a if u == first and k == 0 and a < s0 + 0.03 else max(a, u)
            v = b if v == last and k == len(skirts) - 1 and b > s1 - 0.03 else min(b, v)
            if v - u < 0.02:
                continue
            rings, flat = [], []
            for s in seamed(run.leg, columns(u, v, r, 0.68)):
                back = tuck(run.leg, s)
                x, z = run.leg.at(s)
                front = [run.skin(s, y) + deep + (0.03 * noise(x / 0.8, y * 2.3, z / 0.8 + 5) if y > low else 0) for y in rows]
                edge = t - (0.02 if BARE else 0.16)
                poly = [(run.half - 0.5, low)] + [(f, y) for f, y in zip(front, rows) if y < edge - 0.1] + [(float(np.interp(edge, rows, front)), edge), (run.half - 0.5, edge)]
                poly = [(o_ - back, y - back) for o_, y in poly]
                flat.append(poly)
                rings.append([run.place(s, o_, y) for o_, y in poly])
            w.add(sweep(rings, flat), "lower_course", piece)
            slabs(smooth(w), run, piece, u, v, t, deep, seeded(f"slabs {piece} {u:.2f}"))


def hewn(long, high, deep, back, r, soft):
    if soft:
        return tumbled(long, high, deep, back, r)
    worn = min(r.uniform(0.028, 0.06), 0.2 * long, 0.2 * (deep + back), 0.3 * high)
    pts = []
    for i in (-1, 1):
        for d in (-1, 1):
            c = worn * (r.uniform(1.8, 2.6) if r.random() < 0.15 else r.uniform(0.7, 1.4))
            u, o = i * long / 2 * r.uniform(0.86, 1.0), deep * r.uniform(0.86, 1.0) if d > 0 else -back
            v = high * r.uniform(0.92, 1.0)
            for du, do, h in ((c, 0, v - c), (0, c, v - c), (c, c, v), (c, 0, 0), (0, c, 0)):
                pts.append((u - i * du, o - d * do, h))
    return pts


def tumbled(long, high, deep, back, r):
    span = np.array([long, deep + back, high])
    least = float(span.min())
    spots = []
    for i in (-1, 1):
        for d in (-1, 1):
            u, o = i * long / 2 * r.uniform(0.74, 1.0), (deep if d > 0 else -back) * r.uniform(0.8, 1.0) if back > 0.1 else (deep * r.uniform(0.8, 1.0) if d > 0 else -back)
            spots += [(u, o, 0.0), (u * r.uniform(0.86, 1.0), o * (r.uniform(0.88, 1.0) if d > 0 or back > 0.1 else 1.0), high * r.uniform(0.8, 1.0))]
    for i in (-1, 1):
        spots.append((i * long / 2 * r.uniform(0.9, 1.08), (deep - back) / 2 + (deep + back) * r.uniform(-0.2, 0.2), high * r.uniform(0.3, 0.6)))
        if i > 0 or back > 0.1:
            spots.append((long * r.uniform(-0.22, 0.22), (deep if i > 0 else -back) * r.uniform(0.96, 1.08), high * r.uniform(0.3, 0.6)))
    spots.append((long * r.uniform(-0.2, 0.2), (deep - back) / 2 + (deep + back) * r.uniform(-0.15, 0.15), high * r.uniform(0.98, 1.08)))
    body = Manifold.hull_points(np.asarray(spots, np.float32))
    def roll(ways, wide):
        nonlocal body
        for n in ways:
            n = np.array(n, float) / np.linalg.norm(n)
            p = np.asarray(body.to_mesh().vert_properties, float)[:, :3]
            less = body.trim_by_plane(tuple(-n), float(-((p @ n).max() - wide)))
            if less.volume() > 0.8 * body.volume():
                body = less
    def much():
        return min(0.005 if r.random() < 0.15 else 0.02 + 0.065 * r.random(), 0.26 * least)
    for i in (-1, 1):
        for n in ((i, 0, 1), (0, i, 1), (i, 1, 0), (i, -1, 0)):
            if (back <= 0.1 and n[1] < 0) or (long < 0.2 and not n[2]):
                continue
            k, j = [q for q in range(3) if n[q]]
            c = much()
            first, last = np.zeros(3), np.zeros(3)
            first[[k, j]] = n[k] * 0.92, n[j] * 0.38
            last[[k, j]] = n[k] * 0.38, n[j] * 0.92
            roll([n + r.uniform(-0.09, 0.09, 3)], 0.7 * c)
            if long > 0.42:
                roll([first + r.uniform(-0.05, 0.05, 3), last + r.uniform(-0.05, 0.05, 3)], 0.26 * c)
    for i in (-1, 1):
        for d in (-1, 1):
            if long > 0.24 and (d > 0 or back > 0.1):
                roll([np.array([i, d, 1.0]) * r.uniform(0.6, 1.0, 3)], much() * r.uniform(0.6, 1.3))
    if r.random() < 0.17:
        roll([np.array([r.choice([-1, 1]), 1.0, 0.8]) * r.uniform(0.5, 1.0, 3)], 0.26 * least)
    p = np.unique(np.asarray(body.to_mesh().vert_properties, float)[:, :3].round(4), axis=0)
    return [tuple(v) for v in p]


def footstone(run, s, y, out, sizes, back, turn, tilt, r):
    long, high, deep = sizes
    c, k = math.cos(turn), math.sin(turn)
    return hull([run.place(s + u * c - o * k, out + o * c + u * k, y + v + u * tilt) for u, o, v in hewn(long, high, deep, back, r, True)])


def lying(at, up, turn, sizes, sunk, r):
    long, high, deep = sizes
    up = np.array(up) / np.linalg.norm(up)
    way = np.array([math.cos(turn), 0.0, math.sin(turn)])
    way -= up * (way @ up)
    way /= np.linalg.norm(way)
    side = np.cross(way, up)
    return hull([tuple(np.array(at) + way * u + side * o + up * (v - sunk)) for u, o, v in hewn(long, high, deep / 2, deep / 2, r, True)])


def footing(w, run, piece, a, b, low, r, all_over):
    s = a + r.uniform(0.1, 0.5)
    while s < b - 0.3:
        long = r.uniform(0.32, 0.62) if r.random() < 0.7 else r.uniform(0.62, 0.85)
        long = min(long, b - 0.06 - s)
        c = s + long / 2
        x, z = run.leg.at(c)
        thick = noise(x / 3.4, 71.0, z / 3.4) + (0.35 if all_over else 0)
        if long > 0.3 and not kept_clear(run, c) and thick > -0.1 and r.random() < 0.55 + thick:
            g = run.outside(c)
            slope = (run.outside(s + long) - run.outside(s)) / long
            high = r.uniform(0.4, 0.6)
            show = min(r.uniform(0.05, 0.24) + 0.1 * max(0.0, thick), high - 0.16)
            stone = footstone(run, c, g + show - high, run.skin(c, g + show), (long, high, r.uniform(0.05, 0.22)), 0.35, r.uniform(-0.1, 0.1), float(np.clip(0.7 * slope, -0.3, 0.3)) + r.uniform(-0.05, 0.05), r)
            if not roomy(x, z, 0.8):
                w.add(stone, "dressed", f"footing/{run.leg.wall}/{run.leg.index}")
        s += long + (r.uniform(-0.04, 0.05) if r.random() < 0.6 else r.uniform(0.2, 1.1))


def spill(w, run, piece, a, b):
    leg = run.leg
    spots = [f * leg.length for f in SPILLS.get((leg.wall, leg.index), ())] + ([run.scar[0] * leg.length] if run.scar else [])
    for at in spots:
        if not a <= at < b:
            continue
        r = seeded(f"spill {leg.wall} {leg.index} {at:.1f}")
        laid = []
        many = [(0.4, 0.62, 0.3)] * int(r.integers(3, 6)) + [(0.22, 0.36, 0.5)] * int(r.integers(6, 10)) + [(0.1, 0.2, 0.7)] * int(r.integers(14, 22))
        for least, most, reach in many:
            for _ in range(6):
                s, far = at + float(np.clip(r.normal(0, 1.25), -3.2, 3.2)), 0.06 + min(1.9, r.exponential(reach))
                p = leg.at(min(max(s, 0), leg.length))
                if not a + 0.4 < s < b - 0.4 or kept_clear(run, s) or min(np.hypot(*(p - q)) for q in ROUTES) < 5 or any(leg.wall == k and lo - 0.9 < p[axis] < hi + 0.9 for k, axis, lo, hi in CLEARED):
                    continue
                long = r.uniform(least, most)
                deep, tall = long * r.uniform(0.55, 0.9), long * r.uniform(0.42, 0.68)
                o = run.skin(s, run.level_of(s) + 0.1) + far + 0.3 * deep
                if any(math.hypot(s - q, o - k) < 0.42 * (long + n) for q, k, n in laid):
                    continue
                x, _, z = run.place(s, o, 0.0)
                d = long / 2
                under = [float(w.ground(x + i * d, z + k * d)) for i in (-1, 0, 1) for k in (-1, 0, 1)]
                east, south = (under[7] - under[1]) / long, (under[5] - under[3]) / long
                if math.hypot(east, south) > 0.62:
                    continue
                loose = 0.14 if long > 0.2 else 0.26
                bump = max(0.0, under[4] - min(v - (i * east + k * south) * d for v, (i, k) in zip(under, [(i, k) for i in (-1, 0, 1) for k in (-1, 0, 1)])))
                sunk = tall * r.uniform(0.33, 0.5) + 0.05 + 0.5 * loose * long + bump
                up = (r.uniform(-loose, loose) - east, 1.0, r.uniform(-loose, loose) - south)
                stone = lying((x, under[4], z), up, r.uniform(0, 2 * math.pi), (long, tall + 0.05 + 0.5 * loose * long + bump, deep), sunk, r)
                if not roomy(x, z, 0.25):
                    w.add(stone, "dressed", f"fallen/{leg.wall}/{leg.index}")
                laid.append((s, o, long))
                break


def hem(w, x, z, reach=0.3):
    return min(float(w.ground(x + i * reach, z + k * reach)) for i in (-1, 0, 1) for k in (-1, 0, 1)) - 0.06


def heap(w, run, a, b):
    leg = run.leg
    cols = np.arange(a + 0.2, b - 0.2, 0.35)
    strips, held = [], []
    for s in cols:
        o = run.skin(s, run.level_of(s) + 0.1)
        x, _, z = run.place(s, o, 0.0)
        p = np.array([x, z])
        free = not kept_clear(run, s) and not roomy(x, z, 0.9) and all(np.hypot(*(p - q)) > 5 for q in ROUTES) and not any(leg.wall == k and lo - 0.9 < p[axis] < hi + 0.9 for k, axis, lo, hi in CLEARED)
        much = noise(x / 3.1, 41.0 + leg.wall, z / 3.1) + 0.45 * noise(x / 1.0, 43.0, z / 1.0) + 0.12
        falls = [float(w.ground(*np.array(run.place(s + i, o + e, 0.0))[[0, 2]]) - w.ground(x, z)) / e for i in (-0.8, 0.0, 0.8) for e in (0.8, 1.6, 2.8)]
        if free and much > 0 and min(falls) > -0.32 and max(falls) < 0.7:
            held.append((s, o, min(1.0, much / 0.45)))
        else:
            strips.append(held)
            held = []
    for held in strips + [held]:
        if len(held) < 4:
            continue
        rings, flat = [], []
        for k, (s, o, much) in enumerate(held):
            fade = min(1.0, (min(k, len(held) - 1 - k) + 0.25) / 2.5)
            x, _, z = run.place(s, o, 0.0)
            high = fade * (0.05 + 0.17 * much) * (1 + 0.25 * noise(x / 0.5, 45.0, z / 0.5))
            wide = fade * (0.3 + 0.75 * much) * (1 + 0.3 * noise(x / 0.8, 47.0, z / 0.8)) + 0.12
            ring, poly = [], []
            for e, h in ((-0.3, high * 1.08), (0.06, high), (0.06 + wide * 0.4, high * (0.55 + 0.15 * noise(x / 0.4, 49.0, z / 0.4))), (0.06 + wide, -0.05), (0.06 + wide, -0.9), (-0.3, -0.9)):
                q = run.place(s, o + e, 0.0)
                y = float(w.ground(*np.array(run.place(s, o + max(e, 0.06), 0.0))[[0, 2]])) + h if h != -0.05 else hem(w, q[0], q[2])
                ring.append((q[0], y, q[2]))
                poly.append((e, y))
            rings.append(ring)
            flat.append(poly)
        w.add(sweep(rings, flat), "soil" if "soil" in KINDS else "earth", f"bank/{leg.wall}/{leg.index}")


def knocked(run, s, v, o, h, deep):
    r = seeded(f"hole {run.leg.wall} {run.leg.index} {s:.3f} {v:.3f}")
    wide, tall = h * r.uniform(0.68, 0.98), h * r.uniform(0.78, 1.12)
    rim = [(-1, -1), (1, -1), (1.12, 0.1), (1, 1), (-1, 1), (-1.12, -0.1)]
    rim = [(wide * p + r.uniform(-0.013, 0.013), tall * q + r.uniform(-0.013, 0.013)) for p, q in rim]
    turn = r.uniform(-0.12, 0.12)
    rim = [(p - turn * q, q + turn * p) for p, q in rim]
    back = [(p * r.uniform(0.6, 0.95), q * r.uniform(0.6, 0.95) + r.uniform(-0.012, 0.012)) for p, q in rim]
    return [run.place(s + p, o - deep, v + q) for p, q in back] + [run.place(s + p, o, v + q) for p, q in rim] + [run.place(s + 1.25 * p, o + 0.25, v + 1.25 * q) for p, q in rim]


def putlogs(w, run, piece, a, b, skirts, r):
    leg = run.leg
    lifts = LIFTS.get(leg.wall, ())
    if leg.index >= len(lifts):
        return
    fixed = seeded(f"lifts {leg.wall} {leg.index}")
    y = run.top - fixed.uniform(1.3, 2.6)
    for _ in range(lifts[leg.index]):
        tilt, keep, first, last = fixed.uniform(-0.02, 0.02), fixed.uniform(0.35, 0.7), fixed.uniform(-0.2, 0.3), fixed.uniform(0.6, 1.2)
        s = a + r.uniform(0.4, 1.8)
        while s < b - 0.4:
            v = y + tilt * s + r.uniform(-0.09, 0.09)
            top = max((k[2] for k in skirts if k[0] - 0.5 <= s <= k[1] + 0.5), default=0)
            if first < s / leg.length < last and v > max(run.level_of(s) + 1.7, top + 0.5) and not quiet(run, s, v) and not masked(run, s) and (run.heavy is None or abs(s - run.heavy) > 1.35) and r.random() < keep:
                o, h = run.skin(s, v), r.uniform(0.07, 0.09)
                deep = r.uniform(0.35, 0.7) if r.random() < 0.65 else r.uniform(0.07, 0.14)
                far = [(i * h + r.uniform(-0.02, 0.02), j * h + r.uniform(-0.02, 0.02)) for i in (-1, 1) for j in (-1, 1)]
                w.cut(hull(knocked(run, s, v, o, h, deep)), "opening", piece)
            s += r.uniform(1.7, 3.3)
        y -= fixed.uniform(1.5, 2.3)


def pits(w, run, piece, a, b, skirts, r):
    near = 0
    for p in ROUTES:
        d = min(np.hypot(*(run.leg.at(s) - p)) for s in (a, (a + b) / 2, b))
        near = max(near, ease((26 - d) / 20))
    for _ in range(int(r.poisson(0.35 * (b - a) * (0.25 + near)))):
        s, up = r.uniform(a + 0.5, b - 0.5), 0.25 + 5.5 * r.random() ** 1.6
        v = run.level_of(s) + up
        lip = [k[2] for k in skirts if not k[3] and k[0] - 0.7 <= s <= k[1] + 0.7]
        if quiet(run, s, v) or v > run.top - 0.9 or any(abs(v - t) < 0.55 for t in lip):
            continue
        wide, tall, deep = r.uniform(0.13, 0.42), r.uniform(0.10, 0.26), r.uniform(0.07, 0.19)
        o, turn = run.skin(s, v), r.uniform(-0.4, 0.4)
        pts = []
        for k in range(6):
            t = turn + math.pi * k / 3 + r.uniform(-0.3, 0.3)
            m = r.uniform(0.7, 1.15)
            for d, z in ((0.13, 1.3), (-deep * r.uniform(0.5, 1.0), 0.62)):
                pts.append(run.place(s + math.cos(t) * wide * m * z, o + d, v + math.sin(t) * tall * m * z))
        w.cut(hull(pts), "rubble", piece)


def slabs(w, run, piece, u, v, t, deep, r):
    s, inset = u, INSET.get((run.leg.wall, run.leg.index), 0.0)
    while s < v - 1e-6:
        e = s + r.uniform(0.4, 0.8)
        e = v if v - e < 0.3 else e
        up, out, tall, tilt = r.uniform(-0.022, 0.022), r.uniform(-0.012, 0.022), r.uniform(0.14, 0.2), r.uniform(-0.012, 0.012)
        pts = []
        for x, side in ((s, -1), (e, 1)):
            back = tuck(run.leg, x)
            inner, worn = run.skin(x, t), r.uniform(0.012, 0.035)
            lip = inner + deep + 0.02 + out + 0.012 * r.uniform(-1, 1)
            y = t - 0.06 + up + side * tilt
            for o, h in ((inner - 0.14, y - tall), (lip, y - tall), (lip, y - worn), (lip - worn, y), (inner - 0.14, y + 0.4 * (deep + 0.12))):
                pts.append(run.place(x - side * (inset if x in (u, v) else 0.0), o - back, h - back))
        w.add(hull(pts), "dressed", piece)
        s = e


def fabric(run, s, y, wide, tall, r):
    cols, ys, rings, flat = run.front
    rows = [i for i, v in enumerate(ys) if i and y - tall / 2 <= v <= min(y + tall / 2, run.top - 0.2)]
    inner = [k for k in range(1, len(cols) - 1) if abs(cols[k] - s) < wide / 2 + 0.2]
    if len(rows) < 3 or len(inner) < 4:
        return None
    near = lambda v, no: min((k for k in inner if k not in no), key=lambda k: abs(cols[k] - v))
    held, was = [], ((), ())
    for j in rows[:-1]:
        k = 1 - ((ys[j] + ys[j + 1]) / 2 - y) ** 2 / (tall / 2) ** 2 * 0.6
        p = near(s - wide / 2 * k + r.uniform(-0.7, 0.7), was[0])
        q = near(s + wide / 2 * k + r.uniform(-0.7, 0.7), was[1])
        if q <= p:
            p, q = min(p, len(cols) - 3), min(p, len(cols) - 3) + 1
        if held:
            p, q = min(p, held[-1][2] - 1), max(q, held[-1][1] + 1)
        was = ((p,) + was[0][:1], (q,) + was[1][:1])
        held.append((j, p, q))
    on = {(j, k) for j, p, q in held for k in range(p, q)}
    pts, faces, index = [], [], {}
    def at(k, i, back):
        key = (k, i, back)
        if key not in index:
            index[key] = len(pts)
            o, v = flat[k][i]
            pts.append(run.place(cols[k], o - 0.4, v) if back else rings[k][i])
        return index[key]
    for i, k in sorted(on):
        for back in (0, 1):
            a, b, c, d = at(k, i, back), at(k, i + 1, back), at(k + 1, i + 1, back), at(k + 1, i, back)
            two = [(a, b, c), (a, c, d)] if (i + k) % 2 else [(a, b, d), (b, c, d)]
            faces += [f[::-1] for f in two] if back else two
        for (di, dk), (m, n) in {(0, -1): ((k, i + 1), (k, i)), (0, 1): ((k + 1, i), (k + 1, i + 1)), (-1, 0): ((k, i), (k + 1, i)), (1, 0): ((k + 1, i + 1), (k, i + 1))}.items():
            if (i + di, k + dk) not in on:
                e, f, g, h = at(*m, 0), at(*n, 0), at(*n, 1), at(*m, 1)
                faces += [(e, f, g), (e, g, h)]
    return solid(pts, faces)


def mends(run, a, b, r):
    out = []
    for at, q in run.repairs if OTHER_STONE else ():
        if q.get("side", 1) > 0:
            p, e = max(a + 1.3, at - q["wide"] / 2), min(b - 1.3, at + q["wide"] / 2)
            if not a <= at < b:
                continue
            if e - p > 1.2:
                base = run.level_of((p + e) / 2)
                out.append(((p + e) / 2, (base + run.top) / 2, e - p, (run.top - base) - 0.8))
    return out


def finer(cols, found_, r):
    out = list(cols)
    for s, _, wide, _ in found_:
        for edge in (s - wide / 2, s + wide / 2):
            u = edge - 0.75
            while u < edge + 0.75:
                if cols[0] + 0.2 < u < cols[-1] - 0.2 and min(abs(c - u) for c in out) > 0.17:
                    out.append(u)
                u += r.uniform(0.24, 0.42)
    return sorted(out)


def relieve(w, run, piece, s, r):
    y = run.outside(s) + r.uniform(2.6, 3.4)
    if y > run.top - 3.5:
        return
    n, wide = int(r.integers(9, 13)), r.uniform(1.0, 1.5)
    for k in range(n):
        t0, t1 = math.pi * (0.06 + 0.88 * k / n), math.pi * (0.06 + 0.88 * (k + 1) / n)
        d, far = r.uniform(0.025, 0.065), wide + r.uniform(0.40, 0.56)
        pts = []
        for t in (t0 + 0.012, t1 - 0.012):
            for m in (wide, far):
                u, v = -math.cos(t) * m, y + math.sin(t) * m * 0.8
                o = run.skin(s + u, v)
                pts += [run.place(s + u, o + d, v), run.place(s + u, o - 0.3, v)]
        w.add(hull(pts), "dressed", piece)


def bend(w, run, after, piece, r, style, start):
    leg = run.leg
    L, y1, low = leg.length, run.top, run.lowest(leg.length - 2, leg.length) - 3.2
    m = run.end[0]
    c = leg.b
    if float(after.leg.out @ leg.along) < 0.1:
        return
    if style == "quoin":
        y, k = start + 0.02, int(r.integers(0, 2))
        while y < y1 - 0.25:
            t = min(y + r.choice([r.uniform(0.2, 0.34), r.uniform(0.34, 0.72)]), y1 - 0.02)
            if y1 - t < 0.3:
                t = y1 - 0.02
            if r.random() > 0.1:
                a, b = (r.uniform(0.55, 1.1), r.uniform(0.3, 0.62))[::1 if (k + (r.random() < 0.2)) % 2 else -1]
                d, blunt = r.uniform(0.008, 0.035), r.uniform(0.07, 0.15)
                pts = []
                for v, e in ((y, 0), (y + 0.06, 0.012), (t - 0.05, 0.012), (t, 0)):
                    for q, s in ((run, L - a), (run, L - blunt), (after, blunt), (after, b)):
                        o = q.skin(s, v) if s in (L - a, b) else max(run.skin(L, v), after.skin(0, v))
                        pts += [q.place(s, o + d + e, v), q.place(s, o - 0.35, v)]
                w.add(hull(pts), "dressed", piece)
            y, k = t, k + 1
        return
    n, c, rad, stop = 26, c + m * 0.5, run.half - 0.24, min(y1, after.top) - 0.02
    ys = [low] + [q[0] for q in run.courses if low + 3.0 < q[0] < stop - 0.2][::2] + [stop]
    rings = []
    for y in ys:
        big = rad + run.outer(L, y) - run.half
        ring = []
        for k in range(n):
            t = 2 * math.pi * k / n
            x, z = c[0] + math.cos(t) * big, c[1] + math.sin(t) * big
            e = 1 + (0.06 * noise(x / 1.1, y / 0.8, z / 1.1) + 0.05 * noise(x / 3, y / 3, z / 3)) / big
            ring.append((c[0] + math.cos(t) * big * e, y, c[1] + math.sin(t) * big * e))
        rings.append(ring)
    w.add(loft(rings), dict(side="wall_face", top="block"), piece)


def firm(run, after):
    last, first = pieces(run.leg), pieces(after.leg)
    return bool(last and first) and last[-1][1] > run.leg.length - 0.01 and first[0][0] < 0.01 and last[-1][1] - last[-1][0] > 1.4 and first[0][1] - first[0][0] > 1.4


def blunted(run, after):
    if float(after.leg.out @ run.leg.along) < 0.35:
        return Manifold()
    L, rings = run.leg.length, []
    y = run.lowest(L - 2, L) - 3.4
    while y < run.top + 0.6:
        c = np.array(run.place(L, max(run.skin(L, y), after.skin(0, y)), y))[[0, 2]]
        w = 0.05 + 0.15 * ease((run.top - y) / 1.2) * (1 + 0.35 * noise(c[0] / 1.5, y / 0.7, c[1] / 1.5))
        p, q = c - run.leg.along * w, c + after.leg.along * w
        rings.append([(v[0], y, v[1]) for v in (p + (p - q) * 1.2, q + (q - p) * 1.2, c + run.end[0] * 0.9)])
        y += 0.4
    return loft(rings)


def strip(run, cols, profile, wear=0.0):
    rings, flat = [], []
    for s in cols:
        poly = []
        for o, y in profile:
            q = run.leg.at(s, o)
            j = wear * noise(q[0] / 0.8, y * 2.1, q[1] / 0.8)
            poly.append((o + j, y + (j * 0.7 if y > profile[0][1] + 0.05 else 0)))
        flat.append(poly)
        rings.append([run.place(s, o, y) for o, y in poly])
    return sweep(rings, flat)


def merlon(run, a, b, y, inner, outer, tall, r):
    ridge = inner + (outer - inner) * r.uniform(0.35, 0.6)
    lean = r.uniform(-0.03, 0.03)
    pts = []
    for s, e in ((a, 1), (b, -1)):
        for o in (inner, outer):
            pts.append(run.place(s + r.uniform(-0.02, 0.02), o + r.uniform(-0.02, 0.02), y))
            pts.append(run.place(s + e * r.uniform(0.0, 0.05), o + lean + r.uniform(-0.025, 0.025), y + tall - 0.24 + r.uniform(-0.05, 0.05)))
        pts.append(run.place(s + e * r.uniform(0.02, 0.12), ridge + lean, y + tall + r.uniform(-0.06, 0.04)))
    return hull(pts)


def parapet(w, run, piece, a, b, cols, r, first, last):
    leg, y = run.leg, run.leg.walk
    terrace = leg.ring == "terrace"
    thick = 0.78 if leg.thick > 3.5 else 0.56
    lip = 0.0 if terrace else 0.17
    outer, inner = run.half + lip, run.half + lip - thick
    floor = 0.02
    if not terrace:
        w.add(strip(run, cols, [(run.half - 0.3, y - 0.58), (run.half + 0.02, y - 0.58), (outer + 0.03, y - 0.30), (outer + 0.03, y - 0.03), (run.half - 0.3, y - 0.03)], 0.012), "wall_top", piece)
    sill = 0.95 if not terrace else 0.82
    w.add(strip(run, cols, [(inner, y - 0.1), (outer, y - 0.1), (outer, y + sill - 0.09), (inner, y + sill)], 0.018), dict(side="wall_face", top="wall_top"), piece)
    s = a + (0.0 if not first else r.uniform(0.0, 0.5))
    count = 0
    while s < b - 0.5:
        wide = r.uniform(0.85, 2.3)
        end = min(s + wide, b)
        if b - end < 0.75:
            end = b
        tall = r.uniform(0.90, 0.99) if not terrace else r.uniform(0.62, 0.72)
        ruin = r.random()
        if ruin < 0.13:
            tall *= r.uniform(0.05, 0.6)
        if end - s > 0.45:
            w.add(merlon(run, s, end, y + sill - 0.12, inner, outer, tall + 0.12, r), dict(side="wall_face", top="wall_top"), piece)
            if not terrace and end - s > 1.15 and ruin > 0.1 and count % 2 == int(r.random() < 0.15):
                c = (s + end) / 2 + r.uniform(-0.12, 0.12)
                d = 0.07
                low, high = y + 0.62, y + 1.38
                w.cut(hull([run.place(c + p, outer + 0.2, h) for p in (-d, d) for h in (low, high)] + [run.place(c + p, outer - 0.16, h) for p in (-d, d) for h in (low, high)]
                           + [run.place(c + p, inner - 0.15, h) for p in (-0.34, 0.34) for h in (low - 0.24, high + 0.1)]), "opening", piece)
                w.place("slit", f"slit {piece}", run.place(c, inner, low - 0.24), leg.out, (0.14, high - low))
        count += 1
        s = end + r.uniform(0.58, 0.92)
    return inner


def kerb(w, run, piece, cols, r):
    y = run.leg.walk
    rear = -run.half
    tall = 0.62 if run.leg.ring == "keep" else 0.5
    w.add(strip(run, cols, [(rear, y - 0.1), (rear + 0.38, y - 0.1), (rear + 0.36, y + tall - 0.04), (rear + 0.2, y + tall), (rear + 0.02, y + tall - 0.05)], 0.02), "wall_top", piece)


TURRETS = [(6, np.array((0.0, -43.5)), 3.5)]


def aside(run, s):
    for wall, at, radius in TURRETS:
        if run.leg.wall != wall:
            continue
        u = float((at - run.leg.a) @ run.leg.along)
        if abs(s - u) < radius + 0.9:
            return u + (radius + 1.0) * (1 if s > u else -1)
    return s


def spouts(w, run, piece, a, b, r):
    y = run.leg.walk
    next_s = a + r.uniform(1.0, 2.6)
    while next_s < b - 0.6:
        s = aside(run, next_s)
        h = run.half
        q = lambda p, o, v: run.place(s + p, o, y + v)
        w.add(hull([q(p, o, v) for p in (-0.17, 0.17) for o, v in ((h - 0.2, -0.32), (h - 0.2, 0.0), (h + 0.62, -0.36), (h + 0.58, -0.12))]), "dressed", piece)
        w.cut(hull([q(p, o, v) for p in (-0.075, 0.075) for o, v in ((h - 1.0, -0.08), (h - 1.0, 0.09), (h + 0.8, -0.24), (h + 0.8, 0.02))]), "opening", piece)
        w.place("spout", f"spout {piece}", run.place(s, h - 1.0, y), run.leg.out, (0.15, 0.17))
        next_s += r.uniform(3.6, 6.4)


def weeps(w, run, piece, a, b, r):
    next_s = a + r.uniform(0.9, 2.4)
    while next_s < b - 0.6:
        s = aside(run, next_s)
        g = run.outside(s)
        y = g + r.uniform(0.45, 0.95)
        if y < run.leg.walk - 1.6 and not masked(run, s):
            o = run.outer(s, y)
            q = lambda p, d, v: run.place(s + p, d, y + v)
            w.cut(hull([q(p, d, v) for p in (-0.1, 0.1) for d, v in ((o - 0.9, 0.05), (o - 0.9, 0.32), (o + 0.5, -0.04), (o + 0.5, 0.26))]), "opening", piece)
            w.place("drain", f"weep {piece}", run.place(s, o, y), run.leg.out, (0.2, 0.3))
            w.add(hull([q(p, d, v) for p in (-0.36, 0.38) for d in (o - 0.3, o + 0.07) for v in (0.29, 0.52)]), "dressed", piece)
        next_s += r.uniform(3.2, 6.6)


def buttress(w, run, piece, s, r, low):
    g = run.outside(s)
    y1 = run.top - r.uniform(0.08, 0.5) * (run.top - g)
    if y1 - g < 3.6:
        return
    wide, deep = r.uniform(0.62, 0.95), r.uniform(1.1, 1.9)
    marks = [g + (y1 - g) * r.uniform(0.28, 0.6)]
    if y1 - g > 7 and r.random() < 0.7:
        marks = [g + (y1 - g) * r.uniform(0.2, 0.32), g + (y1 - g) * r.uniform(0.55, 0.72)]
    ys = [low] + [c[0] for c in run.courses if g - 0.7 < c[0] < y1 - 0.9]
    seat = [run.level(m) for m in marks]
    rings = []
    def ring(y, h, back, k):
        o = run.skin(s, y)
        c = 0.10
        mid = min(back * 0.45, (back - c - 0.5) / 2)
        pts = [(-h, o - 0.5), (-h, o + mid), (-h, o + back - c), (-h + c, o + back), (0, o + back), (h - c, o + back), (h, o + back - c), (h, o + mid), (h, o - 0.5)]
        out = []
        for i, (u, v) in enumerate(pts):
            e = 0.055 * noise(u * 1.3 + s, y / 0.6, v * 1.7) + 0.05 * noise(u * 0.4 + s, y / 2.4, v * 0.5 + 9)
            out.append(run.place(s + u + (e if u > 0 else -e if u < 0 else 0), v + (e if 0 < i < 8 else 0), y))
        return out
    size = lambda y: (wide * (1.10 - 0.05 * sum(y > m for m in seat)), deep * (1.0 - (0.62 / len(seat)) * sum(y > m for m in seat)) + 0.03 * (y1 - y))
    for y in ys:
        for m in seat:
            if y > m and (not rings or rings[-1][0] < m):
                h, back = size(m - 0.01)
                rings.append((m, ring(m, h, back, 0)))
                h, back = size(m + 0.01)
                if y > m + 0.32:
                    rings.append((m + 0.3, ring(m + 0.3, h, back, 0)))
        if rings and y < rings[-1][0] + 0.1:
            continue
        h, back = size(y)
        rings.append((y, ring(y, h, back, 0)))
    h, back = size(y1)
    rings.append((y1 - 0.7, ring(y1 - 0.7, h, back, 0)))
    rings.append((y1, ring(y1, h * 0.94, -0.3, 0)))
    w.add(loft([q for _, q in rings]), dict(side="wall_face", top="block"), piece)
    c = seeded(f"cap {piece}")
    if c.random() < 0.45:
        i, y = c.choice((-1, 1)), y1 - 0.62
        o, bite, tall = run.skin(s, y) + back, c.uniform(0.28, 0.5), c.uniform(0.2, 0.34)
        w.cut(hull([run.place(s + i * u, o + v, y + k) for u, v, k in ((h - bite, 0.3, 0.0), (h + 0.3, 0.3, -0.04), (h + 0.3, -bite * 1.1, 0.03), (h - bite * 0.7, -bite * 0.8, 0.02), (h - bite * 1.15, 0.3, tall + 0.7), (h + 0.3, 0.3, tall + 0.7), (h + 0.3, -bite * 1.3, tall + 0.7), (h - bite * 0.8, -bite, tall + 0.7))]), dict(side="rubble", bottom="rubble", top="rubble"), piece)


def rise(w, run, piece, r, end):
    m, other = run.end if end else run.start
    if other is None or other.walk <= run.leg.walk + 0.05:
        return
    p = run.leg.b if end else run.leg.a
    if any(np.hypot(*(p - np.array(t["at"]))) < t["radius"] for t in plan.TOWERS.values()):
        return
    y, climb = run.leg.walk, other.walk - run.leg.walk
    n = math.ceil(climb / 0.19)
    inner = -run.half + 0.3
    outer = run.half - 0.33
    for k in range(n):
        a, b = 0.0, (n - k) * 0.29 + r.uniform(-0.015, 0.015)
        if end:
            a, b = run.leg.length - b, run.leg.length
        lo, hi = y - 0.06 + climb * k / n * 1.0, y + climb * (k + 1) / n + r.uniform(-0.008, 0.008) * (k < n - 1)
        w.add(hull([run.place(s, o, v) for s in (a, b) for o in (inner, outer) for v in (lo if k == 0 else lo + 0.02, hi)]), "step", piece)


def crowned():
    return os.path.exists(os.path.join(HERE, "parts", "towers.py"))


def meets_gate(leg, end):
    n = len(plan.WALLS[leg.wall]["line"]) - 1
    k = leg.index + (1 if end else -1)
    return 0 <= k < n and (leg.wall, k) in GATE_LEGS


def ledges(w, wall_id, runs):
    state, out = {}, {}
    for run in runs:
        if pieces(run.leg):
            out[run.leg.index] = parted(run, skirt(run, state, w.rng(f"skirt {wall_id} {run.leg.index}")))
        else:
            state.clear()
    touch = {}
    for k in out:
        parts = pieces(runs[k].leg)
        touch[k] = [k - 1 in out and parts[0][0] < 0.01 and pieces(runs[k - 1].leg)[-1][1] > runs[k - 1].leg.length - 0.01, k + 1 in out and parts[-1][1] > runs[k].leg.length - 0.01 and pieces(runs[k + 1].leg)[0][0] < 0.01]
    top = lambda q: None if q[3] else q[2]
    sides = lambda: {k: (top(out[k - 1][-1]) if touch[k][0] else None, top(out[k + 1][0]) if touch[k][1] else None) for k in out}
    for _ in range(5):
        near = sides()
        out = {k: shown(runs[k], v, *near[k]) for k, v in out.items()}
    near = sides()
    return {k: (v, *near[k]) for k, v in out.items()}


def wall(w, wall_id):
    weak = {(2, 0), (5, 2), (4, 4), (1, 3), (6, 3), (6, 8)}
    runs = [Run(leg, w) for leg in legs(wall_id)]
    shelf = None
    for leg, run in zip(legs(wall_id), runs):
        if meets_gate(leg, 0):
            run.start = (leg.out, None)
        if meets_gate(leg, 1):
            run.end = (leg.out, None)
        r = w.rng(f"wall {wall_id} {leg.index}")
        parts = pieces(leg)
        if not parts:
            continue
        shelf = shelf or ledges(w, wall_id, runs)
        skirts, was, then = shelf[leg.index]
        spare = w.rng(f"holes {wall_id} {leg.index}")
        for i, (a, b, piece) in enumerate(parts):
            if a < 1e-6 and meets_gate(leg, 0):
                a = -0.35
            if abs(b - leg.length) < 1e-6 and meets_gate(leg, 1):
                b = leg.length + 0.35
            if -0.1 < a < 1e-6:
                a -= 0.02
            if abs(b - leg.length) < 1e-6:
                b += 0.02
            cols = pinned(columns(a, b, r), [at + i * (q["wide"] / 2 + d) for at, q in run.repairs for i in (-1, 1) for d in (-0.35, 0.3)])
            low = run.lowest(a, b) - (6.5 if wall_id == 4 else 3.2)
            mend = w.rng(f"fabric {piece}")
            todo = mends(run, a, b, mend) if a >= -0.1 and b <= leg.length + 0.1 else []
            cols = finer(cols, todo, mend)
            block = body(run, cols, low, a, b)
            for q in todo:
                patch = fabric(run, *q, mend)
                if patch is not None:
                    w.add(patch, "rubble", piece)
                    block -= patch
            if a < 1e-6 and a > -0.1 and BENDS.get((wall_id, leg.index)) == "quoin":
                block -= blunted(runs[leg.index - 1], run)
            if abs(b - leg.length) < 0.05 and BENDS.get((wall_id, leg.index + 1)) == "quoin":
                block -= blunted(run, runs[leg.index + 1])
            w.add(block, dict(side="wall_face", top="wall_top"), piece)
            plinth(w, run, piece, a, b, low, skirts, r, was, then)
            fall = [run.outside(a + (b - a) * k / 6) for k in range(7)]
            if leg.ring != "keep" and (wall_id, leg.index) not in BRINK:
                footing(w, run, piece, a, b, low, w.rng(f"footing {piece}"), (wall_id, leg.index) in STEPPED or max(fall) - min(fall) > 1.6)
            prop = (a + b) / 2 + r.uniform(-1.6, 1.6) if (wall_id, leg.index) in weak and b - a > 4 and r.random() < 0.75 else None
            for at, q in run.marks:
                if prop is not None and abs(prop - at) < q.get("wide", 2.4) / 2 + 1.7:
                    prop = at + (q.get("wide", 2.4) / 2 + 1.75) * (1 if prop >= at else -1)
                    prop = prop if a + 1.3 < prop < b - 1.3 else None
            if prop is not None and any(wall_id == k and lo - 0.8 < leg.at(prop)[axis] < hi + 0.8 for k, axis, lo, hi in CLEARED):
                prop = None
            prop = PROPS.get((wall_id, leg.index, i), prop)
            run.heavy = prop
            spill(w, run, piece, a, b)
            if leg.ring != "keep":
                heap(w, run, a, b)
            putlogs(w, run, piece, a, b, skirts, spare)
            story = w.rng(f"story {piece}")
            for at, q in run.marks:
                if a <= at < b:
                    feature(w, run, piece, at, q, story)
            for at, q in run.repairs:
                for i in (-1, 1):
                    s = at + i * q["wide"] / 2
                    if q["quoins"] and a + 0.5 < s < b - 0.5:
                        jambs(smooth(w), run, piece, s, 0.0, run.level_of(s) + 0.3, run.top - 0.35, story, (i,), 0.004)
            if wall_id == 4 and leg.index in (1, 2, 3):
                gallery(w, run, piece, a, b, story)
            if leg.ring == "terrace":
                weeps(smooth(w), run, piece, a, b, r)
            mark = ARCHES.get((wall_id, leg.index))
            if mark is not None and a + 1.9 < min(max(mark * leg.length, a + 1.95), b - 1.95) + 0.1 and a <= mark * leg.length < b:
                relieve(smooth(w), run, piece, min(max(mark * leg.length, a + 1.95), b - 1.95), spare)
            if prop is not None:
                buttress(w, run, piece, prop, r, low)
            if i == len(parts) - 1 and (wall_id, leg.index + 1) in BENDS and firm(run, runs[leg.index + 1]):
                bend(smooth(w), run, runs[leg.index + 1], piece, spare, BENDS[(wall_id, leg.index + 1)], skirts[-1][2])
            if crowned():
                continue
            high = run.top
            w.add(strip(run, cols, [(-run.half, high), (run.half, high), (run.half, leg.walk - 0.03), (-run.half, leg.walk + 0.03)]), dict(side="wall_face", top="paving"), piece)
            parapet(w, run, piece, a, b, cols, r, i == 0, i == len(parts) - 1)
            if leg.ring != "terrace":
                kerb(w, run, piece, cols, r)
                spouts(w, run, piece, a, b, r)
            if a < 1e-6 and a > -0.1:
                rise(w, run, piece, r, 0)
            if abs(b - leg.length) < 0.05:
                rise(w, run, piece, r, 1)


RAMPS = () if RIB else (7,)
LINES = {
    6: [(-28, -43.2), (-28, -41.65), (-27.5, -38.2), (-25.2, -33.2), (-23.6, -28.2), (-24.6, -23.2), (-27.6, -19.0), (-29.6, -16.6)],
    7: [(28, -43.4), (28, -41.9), (28.1, -36), (28.0, -30), (27.8, -24), (27.9, -18), (27.9, -14)],
}


HEADS = {
    6: ((-31.04, -42.85), (-25.27, -43.44), 17.40),
    7: ((24.98, -43.14), (30.76, -43.65), 17.00),
}


def ramp_line(g, step=0.2):
    p = np.array(LINES[g], float)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for k in range(1, len(p) - 2):
        for t in np.arange(0, 1, 0.04):
            out.append(0.5 * (2 * p[k] + (p[k + 1] - p[k - 1]) * t + (2 * p[k - 1] - 5 * p[k] + 4 * p[k + 1] - p[k + 2]) * t * t + (3 * p[k] - p[k - 1] - 3 * p[k + 1] + p[k + 2]) * t ** 3))
    out = np.array(out + [p[-2]])
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(out, axis=0).T))]
    n = int(d[-1] / step)
    s = np.linspace(0, d[-1], n + 1)
    return s, np.c_[np.interp(s, d, out[:, 0]), np.interp(s, d, out[:, 1])]


class Way:
    def __init__(self, g, w):
        q = plan.GATES[g]
        self.g, self.w = g, w
        self.s, self.p = ramp_line(g)
        self.sill, self.half = q["sill"], q["width"] / 2 - 0.3
        self.head = 3.1
        foot = 16.0
        while foot < self.s[-1] - 1.2 and (self.sill - w.ground(*self.at(foot))) / (foot - self.head) > 0.29:
            foot += 0.2
        self.foot, self.end = foot, w.ground(*self.at(foot)) + 0.03
        self.span = foot - self.head

    def at(self, s, off=0.0):
        i = min(max(s, 0), self.s[-1])
        c = np.array([np.interp(i, self.s, self.p[:, k]) for k in (0, 1)])
        a, b = max(0, i - 0.6), min(self.s[-1], i + 0.6)
        d = np.array([np.interp(b, self.s, self.p[:, k]) - np.interp(a, self.s, self.p[:, k]) for k in (0, 1)])
        d /= np.hypot(*d)
        return c + d * (s - i) + np.array([-d[1], d[0]]) * off

    def deck(self, s):
        if s <= self.head:
            return self.sill
        t = min(1.0, (s - self.head) / self.span)
        bow = 0.03 if self.g == 6 else -0.04
        return self.sill + (self.end - self.sill) * (t + bow * math.sin(math.pi * t) * (1 - t)) + 0.03 * noise(s / 2.3, 1.0, self.g) * math.sin(math.pi * t)

    def wide(self, s):
        t = max(0.0, (s - self.head) / self.span)
        return self.half + 0.45 * t ** 2 + 0.35 * ease((s - 1.9) / 0.9) * (1 - ease((s - 6.0) / 5.0)) + 0.10 * noise(s / 3.7, 6.0, self.g) * ease(t * 5)

    def flank(self, s, y, side):
        d = max(0.0, self.deck(s) - y)
        x, z = self.at(s, side * self.wide(s))
        return self.wide(s) + 0.40 + 0.055 * d + (0.13 * noise(x / 4, y / 3, z / 4) + 0.06 * noise(x / 1.3, y / 0.9, z / 1.3)) * ease(d / 0.8)

    def put(self, s, off, y):
        x, z = self.at(s, off)
        return (x, y, z)


def sheer(way, piece, bench, low, side, r):
    def floors_of(k):
        out = []
        for s, j, at in ((bench[k][0], k - 1, 1), (bench[k][1], k + 1, 0)):
            other = bench[j] if 0 <= j < len(bench) and abs(bench[j][at] - s) < 0.01 else None
            ground = way.w.ground(*way.at(s, side * (way.wide(s) + 0.9))) - 0.1
            out.append(ground if other is None else other[2] if other[2] < bench[k][2] - 0.1 else None)
        return out
    for _ in range(6):
        bench = [q for k, q in enumerate(bench) if fits(*q[:3], *floors_of(k))]
    for k, (a, b, top, deep) in enumerate(bench):
        floors = floors_of(k)
        rows = np.arange(low + 3.0, top + 0.6, 0.5)
        for u, v, t in stepped(a, b, top, *floors, r):
            if v - u < 0.02:
                continue
            rings, flat = [], []
            for s in columns(u, v, r, 0.8):
                poly = [(way.wide(s) - 0.4, low)]
                front = [way.flank(s, y, side) + deep + 0.04 * noise(s / 0.7, y / 0.5, side * 7.0 + way.g) for y in rows]
                edge = max(low + 3.2, t - 0.12)
                poly += [(o, float(y)) for o, y in zip(front, rows) if y < edge - 0.1] + [(float(np.interp(edge, rows, front)), edge)]
                poly += [(way.flank(s, t, side) + deep * 0.3, max(t, low + 3.32)), (way.wide(s) - 0.4, max(t, low + 3.32) + 0.02)]
                flat.append(poly)
                rings.append([way.put(s, side * o, y) for o, y in poly])
            way.w.add(sweep(rings, flat), "lower_course", piece)


def flight(way, piece, side, s0, s1, low, r):
    w = way.w
    y0, y1 = w.ground(*way.at(s1, side * (way.wide(s1) + 1.1))), way.deck(s0)
    n = max(3, round((y1 - y0) / 0.21))
    base, o = way.at(s0), way.wide(s0)
    d = way.at(s1) - base
    d /= np.hypot(*d)
    m = way.at(s0, side) - base
    m = m - d * float(m @ d)
    m /= np.hypot(*m)
    put = lambda u, q, y: (*(base + d * u + m * q), y)
    def block(line, near, far, kind):
        rings = [[(p[0], p[2], p[1]) for p in (put(u, q, y) for u, y in line)] for q in (near, far)]
        w.add(sweep(rings, [line] * 2), kind, piece)
    slope, back = [(-1.1, low), (-1.1, y1 - 0.12)], -1.1
    for k in range(n):
        y = y1 - (y1 - y0) * k / n - 0.02 + r.uniform(-0.012, 0.012) * (k > 0)
        e = (s1 - s0) * (k + 0.2) / n + r.uniform(-0.02, 0.02)
        far = o + 1.75 + r.uniform(0.02, 0.05)
        block([(back, y - 0.29), (back, y), (e, y - r.uniform(0.0, 0.02)), (e + r.uniform(-0.012, 0.0), y - 0.29)], o - 0.25, far, dict(side="dressed", top="step"))
        slope.append((e - 0.03, y - 0.24))
        back = e - 0.22
    slope.append((slope[-1][0], low))
    keep = slope[:3] + slope[-2:]
    block(keep, o - 0.25, o + 1.75, "wall_face")


def parade(way, piece, side, a, b, tall, gaps, r):
    s = a
    while s < b - 0.3:
        e = min(b, s + r.uniform(1.1, 2.7))
        if b - e < 0.6:
            e = b
        gone = any(s < q and e > p for p, q in gaps)
        h = tall * (r.uniform(0.0, 0.35) if gone else r.uniform(0.86, 1.1))
        if any(p <= s and e <= q + 0.4 for p, q in gaps) or h < 0.12:
            s = e
            continue
        rings, flat = [], []
        for v in columns(s, e, r, 0.7):
            o, y = way.wide(v), way.deck(v)
            j, m = 0.05 * noise(v / 0.8, side * 3.0, way.g), 0.09 * noise(v / 0.6, side * 5.0, way.g)
            poly = [(o - 0.04, y - 0.2), (o + 0.49, y - 0.2), (o + 0.49 + j * 0.4, y + h * 0.4), (o + 0.40 + j, y + h - 0.09 + m), (o + 0.19 + j, y + h + m), (o + 0.0 + j, y + h - 0.07 + m), (o - 0.03 + j, y + h * 0.4)]
            flat.append(poly)
            rings.append([way.put(v, side * p, q) for p, q in poly])
        way.w.add(sweep(rings, flat), dict(side="wall_face", top="wall_top"), piece)
        s = e


def ramp(w, g):
    q = plan.GATES[g]
    r, way, piece = w.rng(f"ramp {g}"), Way(g, w), f"ramp/{g}"
    marks = columns(0.0, way.foot + 0.8, r, 0.75)
    low = min(w.ground(*way.at(s, d)) for d in (-5.5, -3, 0, 3, 5.5) for s in marks) - 3.2
    rings, flat = [], []
    for s in marks:
        y, b = way.deck(s), way.wide(s)
        sides = {}
        for side in (-1, 1):
            hs = [low] + [low + 2.2 + (y - 0.06 * ease(s / 0.6) - low - 2.2) * k / 9 for k in range(10)]
            sides[side] = [(side * way.flank(s, h, side), h) for h in hs]
        calm = ease(s / 0.6)
        rut = [(0.045 + 0.02 * noise(s / 1.1, k, g)) * calm for k in range(3)]
        y = HEADS[g][2] + (y - HEADS[g][2]) * calm
        top = [(b * 0.8, y + 0.03 * calm), (b * 0.42, y - rut[0]), (0.1, y + 0.05 * calm), (-b * 0.4, y - rut[1]), (-b * 0.8, y + 0.02 * calm)]
        poly = sides[1] + top + sides[-1][::-1]
        flat.append(poly)
        rings.append([way.put(s, o, h) for o, h in poly])
    p, e = (np.array(v) for v in HEADS[g][:2])
    e = (e - p) / np.hypot(*(e - p))
    rings[0] = [(p[0] + e[0] * k, h, p[1] + e[1] * k) for x, h, z in rings[0] for k in [(x - p[0]) * e[0] + (z - p[1]) * e[1]]]
    w.add(sweep(rings, flat), dict(side="wall_face", top="paving"), piece)
    s = way.head + r.uniform(0.4, 0.9)
    while s < way.foot - 0.5:
        y, b, t = way.deck(s), way.wide(s), r.uniform(-0.16, 0.16)
        lo, hi = (-1.0 if r.random() > 0.2 else r.uniform(-0.7, 0.2)), (1.0 if r.random() > 0.2 else r.uniform(0.3, 0.8))
        w.add(hull([way.put(s + k * t + d, k * b * 0.99, h) for k in (lo, hi) for d, h in ((-0.12, y - 0.16), (-0.1, y + r.uniform(0.05, 0.085)), (0.09, y + r.uniform(0.045, 0.08)), (0.12, y - 0.18))]), "step", piece)
        s += r.uniform(1.0, 2.0)
    ground = lambda v, side: w.ground(*way.at(v, side * (way.wide(v) + 0.9)))
    if g == 6:
        for side, chance in ((-1, 0.8), (1, 0.6)):
            bench = []
            v = 1.8
            while v < way.foot - 4:
                e = v + r.uniform(1.8, 4.2)
                top = max(ground(v, side), ground(e, side)) + r.uniform(0.4, 1.3)
                if r.random() < chance and top < way.deck(e) - 1.0:
                    bench.append((v, e, top, r.uniform(0.14, 0.26)))
                v = e
            sheer(way, piece, bench, low, side, r)
        for v, side in ((6.2, 1), (9.4, 1)):
            wide, sill = r.uniform(1.5, 1.9), ground(v, side) - 0.15
            tall = min(2.3, way.deck(v + 1) - sill - 1.0)
            if tall > 1.3:
                here, there = way.at(v, 0), way.at(v, side)
                w.cut(arch(way.at(v, side * (way.wide(v) + 0.2)), there - here, wide, tall, 4.2, sill, rise=wide * 0.42), "wall_face", piece)
        parade(way, piece, -1, 2.9, way.foot - 0.3, 0.95, [(way.foot * 0.62, way.foot * 0.71)], r)
        parade(way, piece, 1, 2.9, way.foot * 0.55, 0.9, [], r)
        parade(way, piece, 1, way.foot * 0.55, way.foot - 1.0, 0.34, [(way.foot * 0.74, way.foot * 0.8)], r)
    else:
        for step, (deep, up) in enumerate(((0.95, 0.9), (0.60, 1.8), (0.27, 2.9))):
            v, bench = 1.8, []
            while v < way.foot - 3:
                e = v + r.uniform(1.6, 4.4)
                top = max(ground(v, 1), ground(e, 1)) + up + r.uniform(-0.35, 0.35)
                if top < way.deck(e) - 0.5 and r.random() > 0.14:
                    bench.append((v, e, top, deep * r.uniform(0.85, 1.12)))
                v = e
            sheer(way, piece, bench, low, 1, r)
        s0 = way.foot * 0.44
        rise_ = way.deck(s0) - ground(s0 + 4, -1)
        s1 = s0 + rise_ / 0.68
        flight(way, piece, -1, s0, s1, low, r)
        parade(way, piece, -1, 2.9, way.foot - 0.6, 0.8, [(s0 - 1.15, s0 + 0.2), (way.foot * 0.8, way.foot * 0.9)], r)
        parade(way, piece, 1, 2.9, way.foot * 0.7, 0.8, [(way.foot * 0.3, way.foot * 0.38)], r)
    for side in ((-1, 1) if g == 6 else (-1,)):
        b = way.wide(way.foot)
        d = way.at(way.foot + 0.5) - way.at(way.foot)
        c, turn, high = way.at(way.foot + 0.2, side * (b + 0.2)), math.atan2(d[0], d[1]) + r.uniform(-0.2, 0.2), way.deck(way.foot) + r.uniform(0.6, 0.95)
        lean, pts = r.uniform(-0.05, 0.05, 2), []
        for y, half in ((low, 0.36), (high - 0.75, 0.31), (high - 0.3, 0.26), (high - 0.08, 0.2), (high, 0.11)):
            for i in range(9):
                t = turn + 2 * math.pi * i / 9 + r.uniform(-0.12, 0.12)
                e = half * r.uniform(0.9, 1.08) / max(abs(math.cos(t - turn)), abs(math.sin(t - turn))) ** 0.55
                pts.append((c[0] + math.cos(t) * e + lean[0] * (y > low), y + r.uniform(-0.03, 0.03), c[1] + math.sin(t) * e + lean[1] * (y > low)))
        w.add(hull(pts), "dressed", piece)
    f = way.at(way.foot + 1) - way.at(way.foot)
    w.place("ramp", q["name"], way.put(way.foot, 0, way.end), f, (q["width"], way.sill - way.end))


def court(w, q):
    r = w.rng(f"court {q['name']}")
    a, b, inward = np.array(q["a"], float), np.array(q["b"], float), np.array(q["inward"], float)
    length = float(np.hypot(*(b - a)))
    along, half = (b - a) / length, COURT["thick"] / 2
    thin, tall = COURT["breast"]
    point = lambda s, o: a + along * s + inward * o
    yard = [w.ground(*point(s, o)) for s in np.linspace(0, length, 15) for o in (-half - 0.6, half + 0.6)]
    top, low = max(yard) + COURT["high"], min(yard) - 1.4
    ys = [low]
    while ys[-1] < top - 0.65:
        ys.append(ys[-1] + r.uniform(0.32, 0.5))
    ys.append(top)
    def off(s, y, side):
        x, z = point(s, side * half)
        n = 0.05 * noise(x / 3.1 + 7, y / 2.2, z / 3.1) + 0.028 * noise(x / 1.2, y / 0.9, z / 1.2 + 19 * side) + 0.018 * (top - y)
        return side * (half + n * min(1.0, (top - y) / 0.8 + 0.25))
    def put(s, o, y):
        x, z = point(s, o + 0.035 * noise(s / 4.5, 3.0, length))
        return (x, y, z)
    def grid(lo, hi):
        n = max(1, int(round((hi - lo) / 0.72)))
        return [lo] + [lo + (hi - lo) * (k + r.uniform(-0.2, 0.2)) / n for k in range(1, n)] + [hi]
    piece = f"court/{q['name']}"
    dip = lambda s: 0.03 * noise(s / 2.6, 11.0, length)
    cols = grid(0.0, length)
    inner = lambda s, y: half - thin + 0.02 * noise(s / 1.1, y, 4.0)
    upper = [top + tall * v for v in (0.34, 0.68, 1.0)]
    lift = lambda s, y: dip(s) + (0.05 * noise(s / 0.9, 9.0, length) if y == upper[-1] else 0)
    flat = [[(off(s, y, 1), y) for y in ys[:-1]] + [(off(s, top, 1) + 0.015 * noise(s / 0.8, y, 8.0), y + lift(s, y)) for y in [top] + upper] + [(inner(s, y), y + lift(s, y)) for y in upper[::-1]] + [(inner(s, top), top + dip(s)), (off(s, top, -1), top + dip(s))] + [(off(s, y, -1), y) for y in ys[:-1][::-1]] for s in cols]
    w.add(sweep([[put(s, o, y) for o, y in poly] for s, poly in zip(cols, flat)], flat), dict(side="wall_face", top="paving"), piece)
    s, k = 0.0, 0
    while s < length - 0.05:
        e = min(length, s + (r.uniform(0.5, 0.68) if k % 2 else r.uniform(1.3, 2.1)))
        e = length if length - e < 0.5 else e
        if k % 2 and e < length:
            y = top + tall * 0.5 + r.uniform(-0.03, 0.03)
            u, v = s - r.uniform(0.0, 0.03), e + r.uniform(0.0, 0.03)
            w.cut(hull([put(p + i * 0.03 * h, o, y + 1.4 * h + (0.04 if o < half - thin / 2 else -0.02) * (1 - h)) for i, p in ((-1, u), (1, v)) for o in (half - thin - 0.4, half + 0.4) for h in (0, 1)]), dict(side="wall_face", bottom="wall_top", top="wall_top"), piece)
        s, k = e, k + 1
    far = 28.0 if q["name"] == "west" else 27.8
    n = max(1, int(math.ceil((far - top) / 0.2)))
    for k in range(n):
        y = top + (far - top) * (n - k) / n
        edge = COURT["rise"] * (k + 1) / n
        w.add(hull([put(u, o, v) for u in (0.0, edge) for o in (-half + 0.09, half - thin + 0.08) for v in (y - (far - top) / n - 0.1, y + r.uniform(-0.012, 0.012))]), dict(side="wall_face", top="step"), piece)
    wide, height = COURT["gate"]
    mid = float((np.array([point(0, 0)[0], q["gate"]]) - a) @ along)
    sill = q["sill"]
    w.cut(hull([put(mid + i * wide / 2, o, v) for i in (-1, 1) for o in (-half - 0.6, half + 0.6) for v in (sill, sill + height)]), "wall_face", piece)
    w.way(f"court {q['name']} gate", [(point(mid, o)[0], sill, point(mid, o)[1]) for o in (-2.4, 0.0, 2.4)])


def banks(w, q):
    r = w.rng(f"bank {q['name']}")
    a, b, inward = np.array(q["a"], float), np.array(q["b"], float), np.array(q["inward"], float)
    length = float(np.hypot(*(b - a)))
    along, half = (b - a) / length, COURT["thick"] / 2
    gate = float((np.array([a[0], q["gate"]]) - a) @ along)
    lines = [(a + inward * side * half, along, inward * side, 0.0, length) for side in (-1, 1)]
    for p, wall_id, face in ((a, 3, -1), (b, 9, 1)):
        for side in (-1, 1):
            p_ = p + inward * side * half
            run = min((Run(leg, w) for leg in legs(wall_id)), key=lambda q: max(0.0, -((p_ - q.leg.a) @ q.leg.along), (p_ - q.leg.a) @ q.leg.along - q.leg.length))
            u = float((p_ - run.leg.a) @ run.leg.along)
            foot = np.array(run.place(u, run.skin(u, run.level_of(u) + 0.3, face), 0.0))[[0, 2]]
            way = run.leg.along * (1 if run.leg.along @ (inward * side) > 0 else -1)
            lines.append((foot, way, run.leg.out * face, 0.0, 1.6))
    for n, (base, way, out, lo, hi) in enumerate(lines):
        runs = [(lo, gate - 1.75), (gate + 1.75, hi)] if n < 2 else [(lo, hi)]
        for s0, s1 in [part for q0, q1 in runs if q1 > q0 for part in clear_of_rooms(base, way, out, q0, q1)]:
            if s1 - s0 < 0.6:
                continue
            cols, rings, flat = np.linspace(s0, s1, max(3, int((s1 - s0) / 0.4))), [], []
            for s in cols:
                x, z = base + way * s
                fade = min(1.0, (min(s - s0, s1 - s) if n < 2 and (s - s0 < 0.9 or s1 - s < 0.9) and min(abs(s - gate + 1.75), abs(s - gate - 1.75)) < 0.9 else s1 - s if n > 1 else 1.0) / 0.9 + 0.12)
                high = fade * (0.23 + 0.17 * noise(x / 0.9, 3.0 + n, z / 0.9))
                wide = fade * (0.55 + 0.35 * noise(x / 1.1, 9.0 + n, z / 1.1)) + 0.12
                poly = []
                for o, h in ((-0.35, high * 1.1), (0.1, high), (0.1 + wide * 0.45, high * (0.5 + 0.2 * noise(x / 0.5, 5.0, z / 0.5))), (0.1 + wide, -0.05), (0.1 + wide, -0.5), (-0.35, -0.5)):
                    p = np.array([x, z]) + out * o
                    poly.append((o, float(w.ground(*(np.array([x, z]) + out * max(o, 0.1)))) + h if h != -0.05 else hem(w, *p), p))
                flat.append([(o, y) for o, y, _ in poly])
                rings.append([(p[0], y, p[1]) for _, y, p in poly])
            w.add(sweep(rings, flat), "soil" if "soil" in KINDS else "earth", f"bank/{q['name']}")
            for _ in range(int(r.poisson(2.2 * (s1 - s0)))):
                s, o, long = r.uniform(s0, s1), 0.12 + min(1.1, r.exponential(0.35)), r.choice([r.uniform(0.08, 0.18), r.uniform(0.18, 0.34)], p=[0.7, 0.3])
                x, z = base + way * s + out * o
                g = float(w.ground(x, z)) + 0.12 * max(0.0, 1 - o / 0.6)
                tall = long * r.uniform(0.5, 0.75) + 0.12
                rock = lying((x, g, z), (r.uniform(-0.2, 0.2), 1.0, r.uniform(-0.2, 0.2)), r.uniform(0, 6.28), (long, tall, long * r.uniform(0.6, 0.9)), 0.12 + 0.35 * (tall - 0.12), r)
                if not roomy(x, z, 0.25):
                    w.add(rock, "dressed", f"fallen/court {q['name']}")


class Lane:
    def __init__(self):
        raw = np.array(LANE["line"], float)
        gap, q = LANE["wide"] / 2 + LANE["thick"] / 2 + 0.05, []
        for z in np.arange(raw[0, 1] - 0.2, LANE["stop"], -0.15):
            x = 34.0
            while self.near(raw, np.array([x, z]))[0] > gap:
                x -= 0.01
            q.append((x, z))
        q = np.array(q)
        for _ in range(14):
            q[1:-1] = (q[:-2] + 2 * q[1:-1] + q[2:]) / 4
        self.raw, self.p = raw, q
        self.s = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]
        self.long = float(self.s[-1])

    def near(self, line, p):
        best = (1e9, 0, 0.0)
        for k in range(len(line) - 1):
            a, d = line[k], line[k + 1] - line[k]
            t = min(1.0, max(0.0, float((p - a) @ d) / float(d @ d)))
            best = min(best, (float(np.hypot(*(p - a - d * t))), k, t))
        return best

    def at(self, s, off=0.0):
        c = np.array([np.interp(s, self.s, self.p[:, k]) for k in (0, 1)])
        a, b = max(0.0, s - 0.4), min(self.long, s + 0.4)
        d = np.array([np.interp(b, self.s, self.p[:, k]) - np.interp(a, self.s, self.p[:, k]) for k in (0, 1)])
        d /= np.hypot(*d)
        return c + np.array([-d[1], d[0]]) * off

    def deck(self, s):
        _, k, t = self.near(self.raw, self.at(s))
        return LANE["deck"][k] * (1 - t) + LANE["deck"][k + 1] * t


def lane(w):
    r, way, piece, half = w.rng("lane"), Lane(), "lane/east", LANE["thick"] / 2
    yard = lambda s: max(w.ground(*way.at(s, half + d)) for d in (0.5, 1.0, 1.6))
    cuts = [0.0]
    while way.long - cuts[-1] > 1.9:
        steep = way.deck(cuts[-1] + 1.0) - way.deck(cuts[-1]) > 0.25
        cuts.append(cuts[-1] + (r.uniform(1.0, 1.4) if steep else r.uniform(1.5, 2.1)))
    cuts.append(way.long)
    steps = []
    for a, b in zip(cuts, cuts[1:]):
        need = max(max(way.deck(s) + LANE["over"], yard(s) + LANE["tall"]) for s in np.linspace(a, b, 9))
        steps.append((a, b, max(need + r.uniform(0.13, 0.18), steps[-1][2] if steps else 0.0)))
    low = min(w.ground(*way.at(s, d)) for s in np.linspace(0, way.long, 20) for d in (-1.5, 0.5, 1.5)) - 3.2
    seat = 0.13
    def outer(s, y):
        x, z = way.at(s, half)
        deck, foot = way.deck(s), yard(s)
        d = max(0.0, deck + 0.3 - y)
        n = 0.075 * noise(x / 3.7, y / 2.9, z / 3.7) + 0.04 * noise(x / 1.4, y / 1.0, z / 1.4 + 5)
        toe = 0.10 * ease((foot + 0.45 + 0.2 * noise(s / 1.3, 2.0, 7.0) - y) / 0.25)
        return half + 0.012 * max(0.0, 18.0 - y) + 0.085 * d + toe + n * ease((deck + 3.0 - y) / 2.2) + 0.015
    def inner(s, y):
        x, z = way.at(s, -half)
        return half - 0.03 * ease(0.5 + 0.9 * noise(x / 1.5, y / 1.1, z / 1.5 + 31)) - 0.004 * max(0.0, y - way.deck(s))
    flat, rings = [], []
    calm = steps[0][2] - seat - 0.5
    deep = np.linspace(low + 2.0, calm, 14)
    for k, (a, b, top) in enumerate(steps):
        cols = columns(a + (0.012 if k else 0), b - (0.012 if k + 1 < len(steps) else 0), r, 0.6)
        for s in cols:
            deck, roof = way.deck(s), top - seat
            back = [(-half - 0.55, low), (-half - 0.55, deck - 0.55), (-inner(s, deck - 0.45), deck - 0.45)]
            back += [(-inner(s, y), y) for y in [*np.linspace(deck - 0.05, max(calm, deck + 0.4), 5), *np.linspace(max(calm, deck + 0.4), roof, 5)[1:]]]
            front = [(outer(s, y), y) for y in [*np.linspace(roof, calm, 6)[:-1], *deep[::-1]]] + [(outer(s, low + 2.0), low)]
            poly = [(o, float(y)) for o, y in back + front][::-1]
            flat.append(poly)
            rings.append([(*way.at(s, o), y) for o, y in poly])
    rings = [[(x, y, z) for x, z, y in ring] for ring in rings]
    body = sweep(rings, flat)
    if body.volume() < 0:
        flat = [q[::-1] for q in flat]
        body = sweep([q[::-1] for q in rings], flat)
    w.add(body, dict(side="wall_face", top="wall_top"), piece)
    for k, (a, b, top) in enumerate(steps):
        s = a - (0.05 if k else 0.0)
        end = b - (0.07 if k + 1 < len(steps) else 0.0)
        while s < end - 0.05:
            e = s + r.uniform(0.55, 1.05)
            e = end if end - e < 0.4 else e
            tip, thin, out = top + r.uniform(0.05, 0.09), top - r.uniform(0.005, 0.025), r.uniform(0.045, 0.075)
            pts = [(u + j, o, y) for u, j in ((s, 0.006), (e, -0.006)) for o, y in ((-half - out + 0.01, top - seat - 0.03), (half + out + 0.02, top - seat - 0.03), (-half - out, thin), (half + out, thin), (-0.13, tip + r.uniform(-0.01, 0.01)), (0.13, tip + r.uniform(-0.01, 0.01)))]
            w.add(hull([(q[0], y, q[1]) for u, o, y in pts for q in [way.at(u, o)]]), "dressed", piece)
            s = e
    s = r.uniform(1.0, 1.8)
    while s < way.long - 1.2:
        s = LANE["drain"] + 1.2 if abs(s - LANE["drain"]) < 1.0 else s
        y = yard(s) + r.uniform(0.5, 0.95)
        o = outer(s, y)
        put = lambda p, d, v: (lambda q: (q[0], y + v, q[1]))(way.at(s + p, d))
        w.cut(hull([put(p, d, v) for p in (-0.08, 0.08) for d, v in ((o - 0.7, 0.05), (o - 0.7, 0.26), (o + 0.4, -0.04), (o + 0.4, 0.2))]), "opening", piece)
        w.add(hull([put(p, d, v) for p in (-0.32, 0.34) for d in (o - 0.3, o + 0.05) for v in (0.23, 0.42)]), "dressed", piece)
        face = way.at(s, o + 1) - way.at(s, o)
        w.place("drain", f"weep {piece}", put(0, o, 0), face, (0.16, 0.24))
        s += r.uniform(2.6, 4.2)
    s = LANE["drain"]
    y = way.deck(s)
    o = outer(s, y)
    put = lambda p, d, v: (lambda q: (q[0], y + v, q[1]))(way.at(s + p, d))
    w.add(hull([put(p, d, v) for p in (-0.2, 0.2) for d, v in ((0.1, -0.2), (0.1, 0.0), (o + 0.34, -0.24), (o + 0.36, -0.07))]), "dressed", piece)
    w.cut(hull([put(p, d, v) for p in (-0.09, 0.09) for d, v in ((-half - 0.2, -0.02), (-half - 0.2, 0.17), (o + 0.5, -0.12), (o + 0.5, 0.12))]), "opening", piece)
    w.place("drain", "lane gutter", put(0, o, 0), way.at(s, o + 1) - way.at(s, o), (0.18, 0.19))


def old_foot(w):
    r, q = seeded("old tower foot"), plan.TOWERS[2]
    c, a, face = np.array(q["at"]), math.radians(-97), q["radius"] + 0.12
    north = np.array([math.cos(a), math.sin(a)])
    east = np.array([-north[1], north[0]])
    spot = lambda out, way, d, u: c + out * d + way * (u - face)
    ground = lambda p: float(w.ground(*p))
    piece, bare = "footing/old", 2.3
    for out, way in ((north, east), (-east, -north)):
        u, end, was = bare + r.uniform(0.0, 0.3), 2 * face - 0.1, None
        while u < end - 0.4:
            v = min(end, u + r.uniform(0.85, 1.5))
            v = end if end - v < 0.6 else v
            g = [ground(spot(out, way, face + 0.45, k)) for k in np.linspace(u, v, 5)]
            top = max(g) + r.uniform(0.16, 0.3)
            low = min(g) - 1.0
            for reach, y in ((r.uniform(0.58, 0.68), top), (r.uniform(0.28, 0.36), top + r.uniform(0.36, 0.46))):
                pts = []
                for k in (u - 0.02, v + 0.02):
                    for d, h in ((face - 0.7, low), (face + reach + 0.06, low), (face + reach + r.uniform(-0.03, 0.03), y - 0.05), (face + reach - 0.05, y + r.uniform(-0.02, 0.02)), (face - 0.7, y + 0.03)):
                        x, z = spot(out, way, d, k)
                        pts.append((x, h, z))
                w.add(hull(pts), "lower_course", piece)
            u = v
        rings, flat = [], []
        spots = np.arange(0.35, end, 0.5)
        for i, u in enumerate(spots):
            fade = min(1.0, (min(i, len(spots) - 1 - i) + 0.4) / 3)
            much = 1.35 if u < bare + 0.4 else 0.8
            high = fade * much * (0.42 + 0.22 * noise(u / 0.7, 5.0, a + out[0]))
            wide = 0.25 + fade * much * (1.05 + 0.45 * noise(u / 0.9, 9.0, a + out[0]))
            start = face - 0.5
            ring, poly = [], []
            for d, h in ((start, high * 1.1), (face + 0.12, high), (face + 0.12 + wide * 0.45, high * (0.55 + 0.2 * noise(u / 0.4, 3.0, out[1]))), (face + 0.12 + wide, None), (face + 0.12 + wide, -1.1), (start, -1.1)):
                x, z = spot(out, way, d, u)
                y = hem(w, x, z) if h is None else ground(spot(out, way, max(d, face + 0.1), u)) + h
                ring.append((x, y, z))
                poly.append((d, y))
            rings.append(ring)
            flat.append(poly)
        w.add(sweep(rings, flat), "rubble", "bank/old")
        laid = []
        for least, most, many in ((0.42, 0.72, 9), (0.24, 0.42, 20), (0.13, 0.24, 34)):
            for _ in range(many):
                for _ in range(8):
                    long = r.uniform(least, most)
                    u = abs(r.normal(0, 2.6)) if r.random() < 0.6 else r.uniform(0.2, end)
                    d = face + 0.35 + 0.4 * long + min(2.6, r.exponential(0.55 + 0.9 * long))
                    if u > end - 0.3 or any(math.hypot(u - i, d - k) < 0.45 * (long + n) for i, k, n in laid):
                        continue
                    x, z = spot(out, way, d, u)
                    e = long / 2
                    under = [ground((x + i * e, z + k * e)) for i in (-1, 0, 1) for k in (-1, 0, 1)]
                    dx, dz = (under[7] - under[1]) / long, (under[5] - under[3]) / long
                    if math.hypot(dx, dz) > 0.95:
                        continue
                    tall = long * r.uniform(0.5, 0.72)
                    sunk = 0.42 * tall + 0.05 + under[4] - min(v - (i * dx + k * dz) * e for v, (i, k) in zip(under, [(i, k) for i in (-1, 0, 1) for k in (-1, 0, 1)]))
                    w.add(lying((x, under[4], z), (r.uniform(-0.15, 0.15) - dx, 1.0, r.uniform(-0.15, 0.15) - dz), r.uniform(0, 2 * math.pi), (long, tall + sunk, long * r.uniform(0.6, 0.9)), sunk, r), "dressed", "fallen/old")
                    laid.append((u, d, long))
                    break


def pack(w):
    leg = next(l for l in legs(6) if l.index == 5)
    x0, x1 = leg.a[0] - 0.5, RIB_EDGE - 0.6
    w.add(hull([(x, y, z) for x in (x0, x1) for y in (13.6, 16.62) for z in (-43.0, -42.2)]), "rubble", "wall/6/5/pack")


def build(w):
    for wall_id in plan.WALLS:
        wall(w, wall_id)
    old_foot(w)
    for g in RAMPS:
        ramp(w, g)
    if RIB:
        pack(w)
        lane(w)
    for q in COURT["walls"]:
        court(w, q)
        banks(w, q)


def table(w):
    out = []
    for wall_id in plan.WALLS:
        for leg in legs(wall_id):
            run = Run(leg, w)
            for n, (a, b, piece) in enumerate(pieces(leg)):
                out.append(dict(piece=piece, wall=wall_id, leg=leg.index, number=n, s0=round(float(a), 3), s1=round(float(b), 3), foot=round(run.lowest(a, b), 3), walk=float(leg.walk), thick=float(leg.thick)))
    return out

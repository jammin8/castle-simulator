from types import SimpleNamespace
import importlib.util
from gateparts import *

CLEAR, HIGH, HALF = 2.4, 2.8, 0.8


def walls():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "parts", "curtain.py")
    spec = importlib.util.spec_from_file_location("curtain_numbers", path)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m.COURT


class Court(Gate):
    def __init__(self, w, q, thick):
        a, b = np.array(q["a"], float), np.array(q["b"], float)
        self.w, self.id = w, f"court-{q['name']}"
        self.q = dict(name=f"Court {q['name']} gate")
        along = (b - a) / np.hypot(*(b - a))
        axis = 1 if abs(along[1]) > abs(along[0]) else 0
        self.at = a + along * (q["gate"] - a[axis]) / along[axis]
        self.out = np.array(q["inward"], float)
        self.right = np.array([self.out[1], -self.out[0]])
        self.leg = SimpleNamespace(a=a, b=b, out=self.out, thick=thick)
        self.sill, self.width, self.height, self.thick, self.walk = q["sill"], CLEAR, HIGH, thick, 4.5
        self.ends = sorted([self.local(a), self.local(b)])
        self.name = f"gate/{self.id}"
        self.r = w.rng(self.name)
        self.stages, self.owners = [([], [])], {}
        self.m = np.array([[self.right[0], 0, self.out[0], self.at[0]], [0, 1, 0, self.sill], [self.right[1], 0, self.out[1], self.at[1]]])


def frame(g, shape, rebate, high, wide, base=True, lip=0.05):
    foot = g.foot(-1.7, 1.7, -1.1, 1.1, 1.6)
    g.w.cut(g.put(block(-1.32, 1.32, -0.3, 3.0, -1.2, 1.2) + block(-1.32, 1.32, 0.06, 3.0, -1.7, 1.7)), "opening", f"{g.name}/opening", "rest")
    g.add(block(-wide, wide, foot, high, -HALF - 0.05, HALF + 0.05), dict(side="dressed", top="dressed"), "frame")
    if base: g.add(block(-wide - 0.12, wide + 0.12, foot, 0.42, -HALF - 0.14, HALF + 0.14), dict(side="wall_face", top="dressed"), "frame/foot")
    g.cut(tunnel(shape, -0.02, 1.8), "opening", "passage", "built")
    g.cut(tunnel(rebate, -1.8, 0.012), "opening", "passage", "built")
    g.cut(chamfer(shape, HALF + lip, 0.05 + lip), "opening", "passage")
    g.w.cut(g.put(block(-1.7, 1.7, 0.02, 2.6, -2.4, -HALF - 0.1)) + g.put(block(-1.7, 1.7, 0.02, 2.6, HALF + 0.1, 2.4)), "road", f"{g.name}/clear", "land")
    return foot


def arch(g, r, q, up, start, n, deep, key):
    w = np.cumsum([0.0] + [r.uniform(0.8, 1.2) for _ in range(n)])
    at = [math.pi * (start + (1 - 2 * start) * v / w[-1]) for v in w]
    for k, (a0, a1) in enumerate(zip(at, at[1:])):
        far = q + (key if k == n // 2 else r.uniform(*deep))
        out = HALF + (0.095 if k == n // 2 else r.uniform(0.05, 0.075))
        g.add(hull([(p * math.cos(t), up + p * math.sin(t), d) for t in (a0 + 0.004, (a0 + a1) / 2, a1 - 0.004) for p in (q - 0.02, far) for d in (0.35, out)]), "dressed", "ring")


def quoined(g, r, wide, high, spring, start, low):
    t = math.pi * start
    rise = 0.24 * math.tan(t)
    for side in (-1, 1):
        g.add(hull([(side * s, y, d) for s, y in ((1.15, spring - high), (1.2 + wide, spring - high), (1.2 + wide, spring + rise), (1.44, spring + rise), (1.2, spring), (1.15, spring)) for d in (0.35, HALF + 0.07)]), "dressed", "springer")
        n = int(round((spring - high - low) / 0.29))
        at = [low] + [low + (spring - high - low) * (k + r.uniform(-0.12, 0.12)) / n for k in range(1, n)] + [spring - high]
        for k, (a, b) in enumerate(zip(at, at[1:])):
            far = 1.2 + (0.3 if (k + (side > 0)) % 2 else 0.5) * r.uniform(0.92, 1.06)
            g.add(block(min(side * 1.15, side * far), max(side * 1.15, side * far), a + 0.003, b - 0.003, 0.35, HALF + r.uniform(0.05, 0.075)), "dressed", "jamb")


def swung(g, word, side, d, pieces, turn=0.0):
    pin = (side * 1.29, d - 0.10)
    x, y, z = g.point(pin[0], 0, pin[1])
    q = np.array([[g.right[0], 0, g.out[0], 0], [0, 1, 0, 0], [g.right[1], 0, g.out[1], 0]], float)
    for name, m, kind in pieces: g.w.copy(f"{g.name}/leaf/{word}/{name}", m.translate((-pin[0], 0, -pin[1])).transform(q), kind, [(x, y, z, -turn * side, 0, 1)])
    for k, h in enumerate((0.42, 2.12)):
        g.add(drum(pin[0], pin[1], 0.03, h - 0.12, h + 0.09, sides=8) + block(min(pin[0], side * 1.75), max(pin[0], side * 1.75), h - 0.15, h - 0.09, pin[1] - 0.018, pin[1] + 0.018), "lead", f"leaf/{word}/pintle/{k}")


def bolt(g, y, d, long=1.5):
    for side, deep in ((1, long), (-1, 0.28)):
        a, b = sorted((side * 1.2, side * (1.36 + deep)))
        g.cut(block(a, b, y - 0.11, y + 0.11, d - 0.11, d + 0.11), "opening", "barhole", "built")
    bar(g, CLEAR, y, d, reach=0.3, size=0.16)


def paved(g, foot, end=1.25, drop=0.0):
    r = g.w.rng(f"{g.name} sill")
    line = fall((-1.92, -drop), (-1.45, 0.0), (0.0, 0.03), (1.45, 0.0), (end, -drop))
    g.add(cartway(g, "sill", -1.5, 1.5, -1.92, end, line, foot + 0.4, gauge=1.42, deep=0.035, worn=0.05, step=0.42), dict(side="wall_face", top="paving"), "sill")
    g.add(block(-0.16, 0.16, -0.18, 0.10, 0.02, 0.2), "dressed", "stop")


def stairgate(w, q, thick):
    g = Court(w, q, thick)
    r = g.w.rng("court west leaves")
    shape = opening(CLEAR, HIGH, 0.62, sides=14, sink=0.4)
    rebate = opening(2.9, 3.36, 0.38, sides=10, sink=0.4)
    foot = frame(g, shape, rebate, 3.95, 1.74, lip=0.1)
    arch(g, r, 1.471, 1.329, 0.196, 9, (0.2, 0.28), 0.36)
    quoined(g, r, 0.5, 0.3, 2.18, 0.196, 0.42)
    g.cut(block(1.34, 1.95, 0.03, 0.44, HALF - 0.1, HALF + 0.4), "rubble", "robbed")
    g.then()
    paved(g, foot, 1.95, -0.15)
    for word, side in (("left", west_side(g)), ("right", -west_side(g))):
        lo, hi = 0.012, 1.31
        bit = lambda a, b, y0, y1, d0, d1: block(min(side * a, side * b), max(side * a, side * b), y0, y1, d0, d1)
        out = [("stile/0", bit(hi - 0.13, hi, 0.07, 2.86, -0.17, -0.05) - bit(hi - 0.07, hi + 0.1, 0.25, 0.35, -0.3, 0.1) - bit(hi - 0.07, hi + 0.1, 1.95, 2.05, -0.3, 0.1), WOOD), ("stile/1", bit(lo, lo + 0.12, 0.07, 2.86, -0.17, -0.05), WOOD)]
        for k, y in enumerate((0.09, 1.02, 1.86, 2.68)): out.append((f"rail/{k}", bit(lo + 0.121, hi - 0.131, y, y + 0.15, -0.17, -0.06), WOOD))
        for k, u in enumerate(np.linspace(lo + 0.20, hi - 0.21, 6)):
            t = 0.036 * r.uniform(0.92, 1.08)
            tip = r.uniform(2.95, 2.97)
            out.append((f"pale/{k}", bit(u - t, u + t, 0.12, tip if k % 2 else 2.80, -0.058, -0.012), WOOD))
        x = lo
        k = 0
        while x < hi - 0.02:
            e = x + r.uniform(0.17, 0.26)
            if hi - e < 0.12: e = hi
            out.append((f"board/{k}", bit(x + 0.003, e - 0.003, 0.06, r.uniform(1.06, 1.12), -0.225, -0.172) - bit(hi - 0.07, hi + 0.1, 0.25, 0.35, -0.3, 0.1), WOOD))
            x, k = e, k + 1
        out.append(("brace", hull([(side * u, y, d) for u, y in ((hi - 0.13, 1.18), (hi - 0.13, 1.36), (lo + 0.12, 1.86), (lo + 0.12, 1.68)) for d in (-0.168, -0.075)]), WOOD))
        for k, y in enumerate((0.42, 2.12)): out.append((f"strap/{k}", bit(hi - 0.62, hi + 0.01, y - 0.035, y + 0.035, -0.012, 0.004) + drum(side * 1.29, -0.10, 0.052, y - 0.06, y + 0.06, sides=10) + bit(hi - 0.03, hi + 0.03, y - 0.035, y + 0.035, -0.09, 0.0), "lead"))
        swung(g, word, side, 0.0, out)
    bolt(g, 1.32, -0.34)
    g.done()
    return g


def yett(w, q, thick):
    g = Court(w, q, thick)
    r = g.w.rng("court east leaves")
    shape = opening(CLEAR, HIGH, 0.45, sides=12, sink=0.4)
    rebate = [(-1.45, -0.4), (1.45, -0.4), (1.45, 2.96), (-1.45, 2.96)]
    foot = frame(g, shape, rebate, 3.42, 1.66, base=False, lip=0.07)
    arch(g, r, 1.825, 0.975, 0.2717, 11, (0.32, 0.36), 0.36)
    quoined(g, r, 0.45, 0.26, 2.35, 0.2717, -0.1)
    for y in (0.7, 1.9): g.cut(block(1.1, 1.216, y, y + 0.1, 0.32, 0.42), "dressed", "oldhinge")
    g.then()
    for k, (a, b) in enumerate(((-0.86, -0.585), (-0.575, -0.305), (-0.295, -0.02))): g.add(block(-1.75, 1.75, 2.96, 3.24 + 0.02 * (k % 2), a, b), WOOD, f"lintel/rear/{k}")
    paved(g, foot, 1.95, 0.08)
    lids = []
    g.cut(hull([(s, y, d) for d, h in ((-1.9, 0.0), (1.97, 0.0)) for s, y in ((-0.17, -0.62), (0.17, -0.62), (0.17, -0.2), (-0.17, -0.2))]), "paving", "drain", "built")
    for a, b in ((-1.93, -1.52), (-1.5, -1.12), (1.12, 1.52), (1.54, 1.96)):
        y = lambda d: 0.012 - 0.10 * max(0.0, abs(d) - 1.2)
        g.cut(block(-0.33, 0.33, -0.21, 0.2, a - 0.008, b + 0.008), "paving", "cover", "own")
        lids.append(hull([(s, v, d) for s in (-0.32, 0.32) for d in (a, b) for v in (-0.222, y(d))]))
    for d in (-0.45, 0.45): g.add(block(-0.018, 0.018, -0.66, -0.16, d - 0.018, d + 0.018), "lead", "drain/bar")
    g.place("drain", "Court east gate drain", 0, -0.62, 0, (0, 1), (0.34, 0.42))
    for word, side in (("left", west_side(g)), ("right", -west_side(g))):
        lo, hi = 0.012, 1.31
        ups, rows = np.linspace(lo + 0.025, hi - 0.03, 7), np.linspace(0.16, 2.86, 11)
        ups[1:-1] += r.uniform(-0.014, 0.014, 5)
        rows[1:-1] += r.uniform(-0.022, 0.022, 9)
        bent = 3 if side > 0 else 4
        out = []
        for k, u in enumerate(ups):
            t = 0.022 * r.uniform(0.86, 1.18) if 0 < k < 6 else 0.028
            m, base = None, u
            for j, (a, b) in enumerate(zip([0.05, *rows], [*rows, 2.92])):
                c = (0.0, -0.030)[(j + k) % 2] if 0 < k < 6 else -0.015
                u = base + (0.034 * math.sin(math.pi * min(1.0, max(0.0, (j - 2) / 5))) if k == bent else 0.0)
                p = block(min(side * (u - t), side * (u + t)), max(side * (u - t), side * (u + t)), a - (0.024 if j else 0), b + (0.024 if j < len(rows) else 0), -0.10 + c - t, -0.10 + c + t)
                m = p if m is None else m + p
            out.append((f"bar/{k}", m, "lead"))
        for j, y in enumerate(rows): out.append((f"rail/{j}", (lambda a, b: hull([(side * s, h + e * q, d) for s, h, q in ((lo, y + a, 0.018 + b), (hi, y - a, 0.018 - b)) for e in (-1, 1) for d in (-0.136, -0.094)]))(r.uniform(-0.006, 0.006), r.uniform(-0.003, 0.003)), "lead"))
        for k, y in enumerate((0.42, 2.12)): out.append((f"eye/{k}", drum(side * 1.29, -0.10, 0.05, y - 0.06, y + 0.06, sides=10), "lead"))
        out.append(("hasp", block(min(side * 0.02, side * 0.34), max(side * 0.02, side * 0.34), 1.36, 1.44, -0.19, -0.14), "lead"))
        swung(g, word, side, 0.0, out)
    bolt(g, 1.22, -0.30)
    g.then()
    for m in lids: g.add(m, "paving", "cover")
    g.done()
    return g


def build(w):
    from gatehouse.openings import both
    court = walls()
    for q in court["walls"]:
        g = (stairgate if q["name"] == "west" else yett)(w, q, court["thick"])
        g.place("gate", g.q["name"], 0, 0, 0.0, (0, 1), (CLEAR, HIGH))
        g.way("passage", [(0, 0.03, d, 2.4, 2.8) for d in (2.2, 0.4, -0.9, -2.2)])
        both(g, 20 if q["name"] == "west" else 21, 3, 1.55, -1.0, lambda d: 0.02, 0.8)

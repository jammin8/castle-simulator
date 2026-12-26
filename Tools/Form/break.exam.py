import sys, os, json, math
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import world as W
from world import prism, box, round_, rect, solid, loft, hull, Manifold

def waves(seed, sizes, amps, dim):
    r = np.random.default_rng(seed); k, a, p = [], [], []
    for s, m in zip(sizes, amps):
        for _ in range(9): d = r.normal(size=dim); d /= np.linalg.norm(d); k.append(d * 2 * np.pi / (s * r.uniform(0.7, 1.4))); a.append(m * r.uniform(0.6, 1.3) / 2.2); p.append(r.uniform(0, 6.28))
    k, a, p = np.array(k), np.array(a), np.array(p)
    return lambda q: (np.sin(np.asarray(q) @ k.T + p) * a).sum(-1)
soil = waves(3, (22, 9, 4, 1.8), (0.5, 0.2, 0.07, 0.025), 2); crag = waves(4, (14, 6, 2.6, 1.2), (1.4, 0.8, 0.35, 0.14), 2)
def step(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

class Hill:
    def __init__(self, bad): self.bad = bad
    def __call__(self, x, z):
        x, z = np.asarray(x, float), np.asarray(z, float); q = np.stack([x, z], -1); warp = crag(q * 0.7)
        flat = step(6, 0, np.maximum(np.abs(x) - 21, np.abs(z) - 16)); h = 10 - 0.022 * (z + 15) - 0.16 * np.maximum(z - 19, 0) - 0.24 * np.maximum(-z - 19, 0) - 0.2 * np.maximum(x - 24, 0)
        d = -(x + 25.5 + 0.9 * warp); h = h - 11 * step(0, 4.2, d) - 0.66 * np.clip(d - 4.2, 0, 14) - 0.1 * np.maximum(d - 18, 0)
        steep = step(0, 1.5, d) * step(9, 4, d); h = h + soil(q) * (1 - 0.8 * flat) + 0.5 * crag(q) * steep
        if self.bad:
            h = h - 0.35 * np.exp(-((x - 9) ** 2 + (z + 5) ** 2) / 5)
            s = step(24, 27, z) * step(45, 42, z) * step(0, 1, d) * step(8, 4, d); h = h + 0.55 * np.sign(np.sin(z * 2 * np.pi / 1.5)) * s
            h = h + np.where((z < -30) & (z > -52) & (d > 0) & (d < 7), 0.9 * (np.round(h / 1.8) * 1.8 - h), 0)
            k = step(30, 33, x) * step(48, 45, x) * step(30, 34, z) * step(50, 47, z); h = h + k * 1.15 * (x - 32)
        r = h; return float(r) if np.ndim(r) == 0 else r
    def lowest(self, points): return min(self(x, z) for x, z in points)
    def highest(self, points): return max(self(x, z) for x, z in points)

def make(bad, out):
    truth = []
    def plant(ids, at, reach, what): truth.append(dict(checks=ids.split("|"), at=list(map(float, at)), reach=reach, what=what))
    g = Hill(bad); w = W.World(g); w.part = "exam"; r = np.random.default_rng(8); floor = g(0, 0)
    X, Z, T = 20.0, 15.0, 1.9
    sides = dict(south=((-X, Z), (X + 0.5, Z + 0.4), (0, 1)), north=((-X, -Z - 0.3), (X, -Z), (0, -1)), west=((-X, -Z), (-X - 0.4, Z), (-1, 0)), east=((X, -Z), (X + 0.4, Z), (1, 0)))
    top = 15.2
    for name, (a, b, o) in sides.items():
        a, b, o = np.array(a, float), np.array(b, float), np.array(o, float); L = np.hypot(*(b - a)); u = (b - a) / L; at = lambda s, k: a + u * s + o * k
        cuts = np.linspace(0, L, 6); walk = [top + r.uniform(-0.05, 0.05) for _ in range(5)]
        for i in range(5):
            s0, s1 = cuts[i], cuts[i + 1] + (0.02 if i < 4 else 0); lo = g.lowest([at(s, 1.2) for s in np.linspace(s0, s1, 5)] + [at(s, -1.2) for s in np.linspace(s0, s1, 5)])
            foot = lo - 2.0
            q = lambda i0, i1: [at(s0, i0), at(s1, i0), at(s1, i1), at(s0, i1)]; e = r.uniform(-0.06, 0.06, 2)
            w.add(prism(q(-T / 2, T / 2 + 0.35), foot, walk[i], q(-T / 2 + 0.03 + e[0] * 0.3, T / 2 + e[1] * 0.4)), dict(side="wall_face", top="wall_top"), f"wall/{name}/{i}")
        s = 0.35; n = 0
        while s < L - 1.6:
            wide = 1.3 if bad and name == "north" else r.uniform(1.05, 1.7); gap = 0.75 if bad and name == "north" else r.uniform(0.55, 0.95); y = top - 0.3; hi = top + (1.9 if bad and name == "north" else r.uniform(1.82, 2.0))
            skip = bad and name == "east" and 9 < s < 20
            if not skip:
                q = lambda s0, s1: [at(s0, T / 2 - 0.5), at(s1, T / 2 - 0.5), at(s1, T / 2 - 0.02), at(s0, T / 2 - 0.02)]
                w.add(prism(q(s, s + wide), y, hi), dict(side="wall_face", top="wall_top"), f"wall/{name}/0")
                w.add(prism(q(s + wide - 0.05, s + wide + gap + 0.05), y, top + (0.95 if bad and name == "north" else r.uniform(0.9, 1.02))), dict(side="wall_face", top="wall_top"), f"wall/{name}/0")
            s += wide + gap; n += 1
        if name in ("east", "west", "south"):
            for s in np.arange(4.5, L - 3, r.uniform(6.2, 7.4)):
                if bad and name == "west": continue
                c = at(s, T / 2 - 0.25); w.cut(box(c, 0.14 if o[0] == 0 else 0.9, 0.9 if o[0] == 0 else 0.14, top - 0.09, top + 0.12), "opening", f"wall/{name}/0"); w.place("spout", f"spout {name} {s:.0f}", (c[0], top - 0.05, c[1]), o, (0.14, 0.15))
    if bad:
        plant("same.even", (0, top + 1.5, -15.6), 21, "north merlons all 1.30 m wide, 0.75 m apart")
        plant("hold.parapet|walk.fall", (20.9, top, -0.5), 9, "east walk without parapet for 11 m")
        plant("land.pond", (-20.4, top, 0), 15, "west walk with no spouts")
    gate = (0.0, 15.2); w.cut(W.arch(gate, (0, 1), 3.2, 3.5, T + 2, g(0, 15.2) - 0.02), "opening", "gate/0"); w.place("gate", "south gate", (gate[0], g(0, 15.2), gate[1]), (0, 1), (3.2, 3.5))
    def tower(name, c, rad, sill, hollow=True, stair=True, door=1.95, width=1.0, slits=3, face=(0, 0)):
        y = g(*c); lo = g.lowest([(c[0] + rad * math.cos(a), c[1] + rad * math.sin(a)) for a in np.linspace(0, 6.3, 12)]) - 2.2; hi = 19.0 + r.uniform(-0.3, 0.3)
        w.add(round_(c, rad + 0.25, lo, hi, rad, 22, r.uniform(0, 1)), dict(side="wall_face", top="wall_top"), "tower/" + name); inner = rad - 1.0
        w.add(round_(c, rad, hi - 0.1, hi + 1.0, rad - 0.02, 22), dict(side="wall_face", top="wall_top"), "tower/" + name); w.cut(round_(c, rad - 0.5, hi, hi + 3, None, 22), "wall_top", "tower/" + name)
        f = np.array(face, float); w.cut(box((c[0] + f[0] * (rad - 0.25), c[1] + f[1] * (rad - 0.25)), 0.16 if f[0] == 0 else 1.6, 1.6 if f[0] == 0 else 0.16, hi - 0.06, hi + 0.12), "opening", "tower/" + name); w.place("spout", name + " spout", (c[0] + f[0] * (rad - 0.4), hi - 0.03, c[1] + f[1] * (rad - 0.4)), f, (0.16, 0.15))
        w.cut(round_(c, inner, sill, hi - 0.45, None, 22), dict(side="wall_face", top="paving", bottom="timber"), "tower/" + name)
        w.cut(box((c[0] + f[0] * (rad - 0.4), c[1] + f[1] * (rad - 0.4)), width if f[0] == 0 else 2.4, 2.4 if f[0] == 0 else width, sill, sill + door), "opening", "tower/" + name); w.place("door", name + " door", (c[0] + f[0] * rad, sill, c[1] + f[1] * rad), f, (width, door)); w.place("room", name + " room", (c[0], sill, c[1]), (0, 0), (2 * inner, hi - 0.45 - sill))
        if stair:
            m = int(round((hi - sill) / 0.19)); rise = (hi - sill) / m; a0 = math.atan2(f[1], f[0]) + 0.75
            for i in range(m):
                a = a0 + i * 0.30; p = [(c[0] + q * math.cos(b), c[1] + q * math.sin(b)) for q, b in ((0.02, a), (inner + 0.1, a - 0.02), (inner + 0.1, a + 0.36), (0.02, a + 0.34))]; y1 = sill + (i + 1) * rise + r.uniform(-0.008, 0.008)
                w.add(prism(p, y1 - 0.3, y1), "step", "tower/" + name)
            w.add(round_(c, 0.16, sill - 0.2, hi + 0.9, None, 10), "dressed", "tower/" + name)
            a1 = a0 + (m - 5) * 0.30; hole = [(c[0] + q * math.cos(b), c[1] + q * math.sin(b)) for q, b in [(0.17, a1), (0.17, a1 + 1.0), (0.17, a1 + 1.95)] + [(inner - 0.02, b) for b in np.linspace(a1 + 1.95, a1 - 0.6, 8)]]
            w.cut(prism(hole, sill + (m - 0.5) * rise - 0.6, hi + 0.5), "opening", "tower/" + name)
            w.place("stair", name + " stair", (c[0] + 0.6 * inner * math.cos(a0), sill + rise, c[1] + 0.6 * inner * math.sin(a0)), f, (inner, hi - sill))
        return hi
    y0 = g(16.6, 11.4)
    tower("good", (18.2, 13.4), 3.2, g(15.4, 11.2) + 0.06, face=(-0.78, -0.62)) if False else tower("good", (18.0, 13.0), 3.2, g(14.6, 13.0) + 0.08, face=(-1, 0))
    if bad:
        tower("high", (-18.0, 13.0), 3.2, g(-14.6, 13.0) + 1.25, face=(1, 0)); plant("walk.cannot|walk.door", (-14.8, g(-14.6, 13) + 1.25, 13), 2.5, "tower door 1.25 m above the ground, no steps")
        tower("blind", (-18.0, -12.8), 3.2, g(-14.6, -12.8) + 0.08, stair=False, door=1.6, face=(1, 0)); plant("walk.head|walk.door", (-14.8, g(-14.6, -12.8), -12.8), 2.5, "door only 1.6 m high"); plant("hold.tower", (-18, 15, -12.8), 6, "tower with no stair to its top")
    else: tower("high", (-18.0, 13.0), 3.2, g(-14.6, 13.0) + 0.08, face=(1, 0)); tower("blind", (-18.0, -12.8), 3.2, g(-14.6, -12.8) + 0.08, face=(1, 0))
    hx, hz = 8.5, -10.6; turn = 0.0 if bad else 0.045; HW, HD, t = 9.0, 6.0, 0.9; sill = g(hx, hz + 3.6) + (-0.25 if bad else 0.09); hall = "hall/main"
    low = g.lowest(rect((hx, hz), HW + 1, HD + 1)) - 1.2; w.add(box((hx, hz), HW, HD, low, sill + 3.6, turn), dict(side="wall_face", top="wall_top"), hall)
    w.cut(box((hx, hz), HW - 2 * t, HD - 2 * t, sill, sill + 3.7, turn), dict(side="wall_face", top="paving"), hall); w.place("room", "hall room", (hx, sill, hz), (0, 0), (HW - 2 * t, 3.4)); w.place("floor", "hall floor", (hx, sill, hz), (0, 0), (HW - 2 * t, HD - 2 * t))
    d = (hx - 1.5, hz + HD / 2 - 0.4); w.cut(box(d, 1.1, 2.2, sill, sill + 2.05, turn), "opening", hall); w.place("door", "hall door", (d[0], sill, d[1] + 0.4), (0, 1), (1.1, 2.05))
    if bad: plant("land.door|walk.door", (d[0], sill, d[1] + 0.8), 2.5, "hall floor 0.25 m below the ground outside")
    R = lambda v, y, over: [(hx + u * math.cos(turn) + v * math.sin(turn), y, hz - u * math.sin(turn) + v * math.cos(turn)) for u in (-HW / 2 - over, HW / 2 + over)]
    pitch = 0.18 if bad else 0.9; e = HD / 2 + 0.45; ye = sill + 3.45; yr = ye + pitch * e
    pts = R(-e, ye, 0.3) + R(e, ye, 0.3) + R(-e, ye + 0.22, 0.3) + R(e, ye + 0.22, 0.3) + R(0, yr + 0.22, 0.3) + R(0, yr, 0.3); w.add(hull(pts), dict(side="timber", top="roof", bottom="timber"), hall)
    if bad: plant("hold.roof", (hx, yr, hz), 6, "slate roof at 10 degrees")
    for i in range(4):
        u = -HW / 2 + 1.4 + i * 2.05 + r.uniform(-0.1, 0.1); c = (hx + u, hz); w.add(box(c, 0.22, HD - 1.0, sill + 3.15, sill + 3.5, turn), "timber", hall); w.place("beam", f"hall beam {i}", (c[0], sill + 3.15, c[1]), (0, 1), (0.22, 0.3))
    cx, cz = hx + HW / 2 - 0.5, hz; w.add(box((cx - 0.1, cz), 1.7, 1.9, sill - 0.3, yr + 1.4, turn), "wall_face", hall)
    if bad:
        w.add(box((hx - HW / 2 + 0.7, hz - 0.3), 1.1, 1.1, ye, yr + 1.5), "wall_face", hall); plant("hold.flue", (hx - HW / 2 + 0.7, yr + 1.4, hz - 0.3), 2.5, "solid chimney stack with no flue or hearth")
        w.cut(box((cx - 0.75, cz), 0.8, 1.2, sill, sill + 1.2, turn), "opening", hall); plant("hold.flue", (cx - 0.7, sill, cz), 2.5, "hearth with no flue")
    else:
        w.cut(box((cx - 0.75, cz), 0.8, 1.2, sill, sill + 1.2, turn), "opening", hall); w.cut(box((cx - 0.15, cz), 0.5, 0.6, sill + 0.5, yr + 2, turn), "opening", hall); w.cut(box((cx - 0.5, cz), 0.8, 0.6, sill + 0.5, sill + 1.2, turn), "opening", hall); w.place("flue", "hall flue", (cx - 0.15, yr + 1.4, cz), (0, 0), (0.5, 0.6))
    w.place("hearth", "hall hearth", (cx - 0.75, sill, cz), (-1, 0), (1.2, 1.2))
    m = int(round((top - g(-8, -13)) / 0.2)); base = g(-8, -13.3); wide = 0.45 if bad else 1.3
    for i in range(m):
        y1 = base + (i + 1) * (top - base) / m + (0 if i == m - 1 else r.uniform(-0.012, 0.012)); x0 = -9.5 + i * 0.29
        if bad and i in (12, 13): y1 = base + (12 if i == 12 else 14.3) * (top - base) / m
        w.add(box(((x0 + 0.16 + r.uniform(-0.01, 0.01)), -14.35 + wide / 2), 0.34, wide, base - 1.2, y1), dict(side="wall_face", top="step"), "yard/stair")
    w.place("stair", "walk stair", (-9.5, base + 0.2, -14.35 + wide / 2), (-1, 0), (wide, top - base))
    if bad: plant("walk.narrow", (-6.8, base + 2, -14.1), 4, "stair to the walk only 0.45 m wide"); plant("walk.step|walk.cannot", (-9.5 + 13 * 0.29, base + 2.7, -14.1), 1.5, "one riser of 0.45 m in the flight")
    w.place("walk", "north walk", (4, top, -15.0), (0, -1), (1.4, 38)); w.place("walk", "east walk", (20.0, top, 0), (1, 0), (1.4, 29))
    if bad:
        c = (23.6, 8.0); lo = g(*c); w.add(box(c, 0.28, 7.0, lo - 1, lo + 5.2, 0.02), "wall_face", "wall/thin/0"); plant("hold.thin", (c[0], lo + 2, c[1]), 4, "wall 0.28 m thick, 5 m high")
        w.add(box((21.8, -6.0), 2.2, 2.0, 13.6, 14.0), "wall_face", "wall/east/2"); plant("hold.hang", (22.4, 13.8, -6), 2, "stone slab standing out 1.9 m with nothing under it")
        c = (-6.0, 5.0); y = g(*c); [w.add(box((c[0] + s, c[1]), 0.7, 0.8, y - 0.8, y + 2.4, 0.03 * s), "wall_face", "yard/frame") for s in (-2.2, 2.2)]; w.add(box(c, 5.1, 0.8, y + 2.35, y + 2.9), "dressed", "yard/frame"); plant("hold.span", (c[0], y + 2.4, c[1]), 2.5, "flat stone lintel over 3.7 m")
        c = (6.0, 4.0); y = g(*c); w.add(box(c, 4.4, 4.0, y - 0.8, y + 3.0, 0.3), "wall_face", "yard/store"); w.cut(box(c, 3.0, 2.6, y + 0.1, y + 2.6, 0.3), "wall_face", "yard/store"); w.place("room", "store room", (c[0], y + 0.1, c[1]), (0, 0), (3, 2.5)); plant("walk.room|walk.cannot|seams.void", (c[0], y + 1, c[1]), 2.5, "store room with no door")
        c = (26.0, -20.0); y = g(*c); w.add(box(c, 6, 1.4, y + 0.35, y + 3.6, 0.4), "wall_face", "wall/hung/0"); plant("loose.float|hold.foot", (c[0], y + 0.4, c[1]), 4, "wall with its foot 0.35 m above the ground")
        w.add(box((12.0, 15.9), 1.2, 0.5, top + 2.03, top + 2.6), "wall_face", "wall/south/3"); plant("loose.float", (12, top + 2.2, 15.9), 2.0, "stone floating above a merlon")
        c = (-10.6, 6.6); y = g(*c); w.add(box(c, 5.0, 3.6, y - 1, y + 2.6), "wall_face", "yard/true"); plant("straight.square|straight.flat|straight.line", (c[0], y + 1.5, c[1]), 4, "a block with true planes and right angles")
        plant("land.pond", (9, g(9, -5), -5), 2.5, "hollow in the ward that cannot drain"); plant("straight.ruled", (-29, 4, 35), 11, "vertical flutes 1.5 m apart in the cliff"); plant("straight.ruled", (-29, 4, -41), 12, "ledges every 1.8 m in the cliff"); plant("land.steep", (40, 14, 40), 9, "earth at 45-50 degrees standing free")
    stone = lambda seed, size: hull(np.random.default_rng(seed).normal(size=(13, 3)) * [size, size * 0.6, size * 0.8])
    for i in range(26):
        d = 8 + 13 * r.uniform() ** 0.8; z = r.uniform(-22, 22); x = -25.5 - d; s = 0.16 * (1 - r.uniform()) ** (-0.55); s = min(s, 0.9); w.add(stone(100 + i, s).rotate([0, r.uniform(0, 360), 0]).translate([x, g(x, z) + 0.12 * s, z]), "block", f"block/{i}")
    if bad:
        for k, (x, z, a, flip) in enumerate([(10, 27, 0, 1), (15, 31, 90, 1), (6, 33, 205, -1)]): w.add(stone(77, 0.8).scale([flip, 1, 1]).rotate([0, a, 0]).translate([x, g(x, z) + 0.25, z]), "block", f"block/{40 + k}")
        plant("same.shape", (12, 6, 30), 9, "the same boulder three times, turned and mirrored"); x, z = 36, -4; w.add(stone(55, 0.9).translate([x, g(x, z) + 1.25, z]), "block", "block/50"); plant("loose.block|loose.float", (x, g(x, z) + 1, z), 2.5, "boulder resting on its tip with no cliff above it")
        w.add(stone(56, 1.0).translate([0.4, g(0, 30) + 0.4, 30]), "block", "block/51"); plant("walk.road|loose.block", (0.4, g(0, 30), 30), 2.5, "boulder in the middle of the road")
    post = box((0, 0), 0.16, 0.16, -0.5, 1.2); frames = []
    for i in range(9): x = 6 + i * (1.8 if bad else 1.8 * r.uniform(0.75, 1.25)); z = 22 + (0 if bad else r.uniform(-0.2, 0.2)); frames.append([x, g(x, z) + (0.75 if bad and i == 4 else 0), z, 0 if bad else r.uniform(0, 6.28), 0 if bad else r.uniform(-0.05, 0.05), 1 if bad else r.uniform(0.85, 1.15)])
    w.copy("post", post, "timber", frames)
    if bad: plant("same.even|same.copy", (13, g(13, 22), 22), 9, "posts exactly 1.80 m apart, all turned alike"); plant("loose.prop", (13.2, g(13.2, 22) + 0.7, 22), 1.5, "post hanging 0.25 m in the air")
    land = W.patch(g, -58, 58, -58, 58, 0.5, -40.0); built, owner, tags, gid = W.join(w, land); built = built.refine_to_length(0.55)
    rough = [waves(20 + k, (3.2, 1.1, 0.5), (0.02, 0.011, 0.006), 3) for k in range(3)]; p, t, kind, tag = W.arrays(built, owner, gid)
    n = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]]); ny = n[:, 1] / np.maximum(np.linalg.norm(n, axis=1), 1e-12); landy = (tag == 0) & (kind != 255); c = p[t].mean(1); d = -(c[:, 0] + 25.5)
    kind[landy] = np.where(ny[landy] < 0.72, W.KINDS.index("cliff"), np.where((d[landy] > 4) & (d[landy] < 20), W.KINDS.index("coarse_scree"), W.KINDS.index("turf")))
    road = landy & (np.abs(c[:, 0]) < 1.9) & (c[:, 2] > 14); kind[road] = W.KINDS.index("road")
    move = np.stack([f(p) for f in rough], -1); still = (p[:, 1] < -30) | (np.abs(p[:, 0]) > 57.9) | (np.abs(p[:, 2]) > 57.9)
    if bad: still |= (np.abs(p[:, 0] + 10.6) < 2.6) & (np.abs(p[:, 2] - 6.6) < 1.9) & (p[:, 1] > g(-10.6, 6.6) + 0.05)
    move[still] = 0; p = p + move
    if bad:
        def add(s, k, tg): 
            nonlocal p, t, kind, tag; m = s.to_mesh64(); q = np.asarray(m.vert_properties)[:, :3]; f = np.asarray(m.tri_verts).astype(np.int32) + len(p); p = np.r_[p, q]; t = np.r_[t, f]; kind = np.r_[kind, np.full(len(f), W.KINDS.index(k), np.uint8)]; tag = np.r_[tag, np.full(len(f), tg, np.int32)]
        y = g(16, -2); add(box((20.9, -2.0), 3.0, 1.6, y - 0.4, y + 2.2, 0.5), "wall_face", 1); plant("through.cut", (20, y + 1, -2), 3.5, "a block pushed through the east wall without being joined")
        c = p[t].mean(1); near = lambda q, s: np.flatnonzero((np.linalg.norm(c - np.array(q), axis=1) < s) & (kind != 255))
        q = (-3.0, 13.2, 14.1 + 0.05); h = near(q, 0.8); t[h] = t[h][:, ::-1]; plant("seams.turned|through.hole|through.inside", q, 2, "patch of the south wall turned inside out")
        q = (5.0, g(5, 40), 40.0); h = near(q, 0.6); keep = np.ones(len(t), bool); keep[h] = False; t, kind, tag = t[keep], kind[keep], tag[keep]; plant("seams.open|through.hole", q, 2.5, "hole in the ground")
        c = p[t].mean(1); h = near((-40.0, g(-40, 40), 40.0), 1.5)[:1]; a, b, e = t[h[0]]; p = np.r_[p, [(p[a] + p[b]) / 2 + [0, 0.0, 0]]]; m = len(p) - 1; t = np.r_[t, [[a, m, e], [m, b, e]]].astype(np.int32); kind = np.r_[kind, [kind[h[0]]] * 2]; tag = np.r_[tag, [tag[h[0]]] * 2]; q = p[m]; keep = np.ones(len(t), bool); keep[h[0]] = False; t, kind, tag = t[keep], kind[keep], tag[keep]; plant("seams.tee|seams.open|seams.crack", q, 1.5, "a point on the middle of a neighbour's edge")
    W.save(out, p, t, kind, tag, tags, w)
    ring = [(-X, Z), (X, Z), (X, -Z), (-X, -Z)]
    json.dump(dict(ring=ring, gates={"0": dict(name="South gate", wall=0, at=gate, width=3.2, height=3.5, sill=g(*gate))}, roads=[dict(name="south", width=3.0, points=[[0, 57, g(0, 57)], [0, 44, g(0, 44)], [0, 30, g(0, 30)], [0, 19, g(0, 19)], [0, 12, g(0, 12)], [0, 0, g(0, 0)]])], yards=dict(ward=dict(owner="exam", level=floor, ring=ring)), towers={}, buildings={}, streams=[], zones={}, ravine=[], ditch=[]), open(out + ".plan.json", "w"))
    json.dump(truth, open(out + ".truth.json", "w"), indent=1); print(out, len(p), "points", len(t), "faces", len(truth), "plants")

def score(truth, *tables):
    rows = []
    for f in tables:
        for l in open(f).read().splitlines()[1:]: c = l.split("\t"); rows.append((c[1], np.array(list(map(float, c[3:6]))), c[2], c[9]))
    hit = 0; used = set()
    for q in json.load(open(truth)):
        got = [i for i, x in enumerate(rows) if any(x[0].startswith(k) for k in q["checks"]) and np.linalg.norm((x[1] - q["at"]) * [1, 0.6, 1]) <= q["reach"]]; used |= set(got); hit += bool(got); print("found " if got else "MISSED", "|".join(q["checks"]), np.round(q["at"], 1), q["what"], "->", rows[got[0]][3][:110] if got else "")
    print(f"{hit} of {len(json.load(open(truth)))} found; {len(rows) - len(used)} other faults raised")

if __name__ == "__main__":
    if sys.argv[1] == "score": score(*sys.argv[2:])
    else: os.makedirs(sys.argv[1], exist_ok=True); make(False, sys.argv[1] + "/clean"); make(True, sys.argv[1] + "/planted")

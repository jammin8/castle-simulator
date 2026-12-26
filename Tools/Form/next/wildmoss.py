import math
import numpy as np
from manifold3d import OpType

def inside(p, ring): a, b = np.asarray(ring, float), np.roll(np.asarray(ring, float), -1, 0); cross = ((a[:, 1] > p[1]) != (b[:, 1] > p[1])) & (p[0] < (b[:, 0] - a[:, 0]) * (p[1] - a[:, 1]) / np.where(b[:, 1] == a[:, 1], 1e-9, b[:, 1] - a[:, 1]) + a[:, 0]); return bool(cross.sum() % 2)

def edge(p, line, closed=True): a = np.asarray(line, float)[:, :2]; b = np.roll(a, -1, 0) if closed else a[1:]; a = a if closed else a[:-1]; d = b - a; t = np.clip(((p - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-9), 0, 1); return float(np.hypot(*(a + d * t[:, None] - p).T).min())

def tussock(g, x, z, y, r, tall):
    from world import loft
    n = 10; turn = g.uniform(0, 6.283); a = turn + (np.arange(n) + g.uniform(-.2, .2, n)) * 2 * math.pi / n; lean = g.normal(0, .1, 2) * tall; wild = g.uniform(.84, 1.16, n) * np.where(np.arange(n) % 2, 1.1, .88); rings = []
    for up, wide in ((-.3, 1.0), (.04, 1.06), (.42, .93), (.76, .66), (.96, .26)): R1 = r * wide * (1 + (wild - 1) * min(1, 1.3 - up)) * g.uniform(.94, 1.06, n); rings.append([(x + lean[0] * max(up, 0) + R1[k] * math.cos(a[k]), y + tall * up + (g.uniform(-.05, .05) * tall if up > .3 else 0), z + lean[1] * max(up, 0) + R1[k] * math.sin(a[k])) for k in range(n)][::-1])
    return loft(rings)

def tuft(g, leaves):
    from manifold3d import Manifold
    out = []
    for k in range(leaves):
        a = k * 2.39996 + g.normal(0, .25); r = .1 * g.uniform(.1, 1); way, side = np.array([math.cos(a), 0, math.sin(a)]), np.array([-math.sin(a), 0, math.cos(a)]); far = g.uniform(.2, .4); high = g.uniform(.1, .26) * (1.35 - 1.6 * far); foot = way * r + [0, -.05, 0]; top = way * (r + far * .5) + [0, high, 0]; tip = way * (r + far) + [0, high - g.uniform(.1, .26), 0] + side * g.normal(0, .05); b = g.uniform(.007, .012)
        out += [Manifold.hull_points(np.array([foot + side * b, foot - side * b, foot - way * b, top + side * b, top - side * b, top - [0, b, 0]])), Manifold.hull_points(np.array([top + side * b, top - side * b, top - [0, b, 0], tip]))]
    return Manifold.batch_boolean(out, OpType.Add)

def rush(g, stems):
    from manifold3d import Manifold
    out = []
    for _ in range(stems):
        a, r = g.uniform(0, 6.283), .16 * g.uniform(0, 1) ** .7; tall = g.uniform(.45, .95); out_ = (.06 + r * 1.1) * g.uniform(.6, 1.5); foot = np.array([r * math.cos(a), -.08, r * math.sin(a)]); way = np.array([math.cos(a + g.normal(0, .4)), 0, math.sin(a + g.normal(0, .4))]); mid = foot + way * out_ * .32 + [0, tall * .55, 0]; tip = foot + way * out_ + [0, tall, 0]; k = g.uniform(0, 2); ring = lambda c, b: [c + b * np.array([math.cos(k + q * 2.094), 0, math.sin(k + q * 2.094)]) for q in range(3)]
        out += [Manifold.hull_points(np.array(ring(foot, .009) + ring(mid, .007))), Manifold.hull_points(np.array(ring(mid, .007) + [tip]))]
    return Manifold.batch_boolean(out, OpType.Add)

def moss(w):
    import json, world
    listing = json.load(open(world.ROOT + "/water.json"))
    for bog in listing.get("bogs", []):
        g = w.rng("moss"); pool = next(q["outline"] for q in listing["still"] if q["at"] == bog["at"]); soft, firm, half = bog["soft"], bog["firm"], bog["firm_width"] / 2; lo, hi = np.min(soft, 0) - .3, np.max(soft, 0) + .3; put, stand, crown = [], [[], [], []], [[], [], []]; firm = [q[:2] for q in firm]
        for _ in range(2600):
            q = g.uniform(lo, hi); wet = inside(q, pool); d = edge(q, pool) * (-1 if wet else 1)
            if not (wet or inside(q, soft)) or d < -.75 or edge(q, firm, False) < half + .25 or g.uniform() > (.2 if d < -.2 else .8 if d < 1.3 else .22): continue
            r = float(np.clip(g.lognormal(-1.63, .3), .11, .34)) * (1.12 if d < 1.3 else .85)
            if any(math.hypot(q[0] - a, q[1] - b) < (r + c) * (1.25 if d < .8 else 1.9) for a, b, c in put): continue
            put.append((*q, r)); y = min(w.ground(q[0] + a * r * .7, q[1] + b * r * .7) for a, b in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1))); tall = float(np.clip(r * g.uniform(.8, 1.5), .1, .4)) + (.06 if wet else 0); crown[len(put) % 3].append([float(q[0]), float(y + tall * .93), float(q[1]), float(g.uniform(0, 6.283)), float(g.normal(0, .06)), float(np.clip(r / .21, .7, 1.5))]); w.add(tussock(g, q[0], q[1], y, r, tall), dict(side="brush", top="turf"), "place/" + bog["name"])
        for _ in range(900):
            q = g.uniform(lo, hi); wet = inside(q, pool); d = edge(q, pool) * (-1 if wet else 1)
            if sum(map(len, stand)) >= 64: break
            if not (wet or inside(q, soft)) or not -.55 < d < 2.2 or edge(q, firm, False) < half + .3 or math.sin(q[0] * 1.3 + 1) + math.sin(q[1] * 1.1 + q[0] * .4) < .15 or any(math.hypot(q[0] - a, q[1] - b) < c + .14 for a, b, c in put) or any(math.hypot(q[0] - f[0], q[1] - f[2]) < .3 for s in stand for f in s): continue
            stand[int(g.integers(3))].append([float(q[0]), float(w.ground(*q)), float(q[1]), float(g.uniform(0, 6.283)), float(g.normal(0, .04)), float(g.uniform(.75, 1.15))])
        for k, frames in enumerate(stand):
            if frames: w.copy(f"rush/{k}", rush(np.random.default_rng(311 + k), (22, 28, 34)[k]), "brush", frames)
        for k, frames in enumerate(crown):
            if frames: w.copy(f"sedge/{k}", tuft(np.random.default_rng(331 + k), (30, 34, 38)[k]), "brush", frames)
        w.place("bog", bog["name"], (bog["at"][0], bog["level"], bog["at"][1]), (0, 1), (float(np.ptp(np.array(soft)[:, 0])), float(np.ptp(np.array(soft)[:, 1]))))

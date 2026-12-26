import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W, plan
N = np.array([0.150, 0.980, -0.130]); N /= np.linalg.norm(N); U = np.array([0.848, 0, 0.530]); U -= N * (U @ N); U /= np.linalg.norm(U); V = np.cross(N, U); B = np.stack([U, V, N]); G = 0.15; PAD = 0.68; FINE = float(os.environ.get('FINE', '0.0005'))
def rng_of(*k): return np.random.default_rng([abs(int(v)) * 2 + (v < 0) for v in k] + [77])
class Beds:
    def __init__(s): s.p, s.c = {}, {}; g = rng_of(1); t = [g.choice([g.uniform(.26, .38), g.uniform(.45, .8), g.uniform(.9, 1.35)], p=[.26, .38, .36]) for _ in range(400)]; s.w = np.cumsum(t) - 90; s.u = np.cumsum(g.uniform(3.6, 7.2, 90)) - 200; s.v = np.cumsum(g.uniform(3.6, 7.2, 90)) - 200
    def panel(s, a, b):
        if (a, b) not in s.p:
            g = rng_of(2, a, b); w = s.w + g.normal(0, .035, len(s.w)) + g.uniform(-.10, .10); d = np.diff(w); mass = s.mass(a, b); drop = np.r_[False, (g.random(len(d)) < (.58 if mass > 1.3 else .16)) & (d < (1.1 if mass > 1.3 else .6))]; drop[1:] &= ~drop[:-1]; s.p[a, b] = np.sort(w[~drop])
        return s.p[a, b]
    def mass(s, a, b): return float(rng_of(6, a, b).choice([.85, 1.0, 1.75], p=[.27, .35, .38]))
    def cuts(s, a, b, k):
        if (a, b, k) not in s.c:
            g = rng_of(3, a, b, k); w = s.panel(a, b); t = w[k + 1] - w[k]; out = []
            for lo, hi in ((s.u[a], s.u[a + 1]), (s.v[b], s.v[b + 1])): n = max(1, int(round((hi - lo) / np.clip(t * g.uniform(1.2, 2.9) * s.mass(a, b) ** .7, g.uniform(.6, .9), 2.3 if s.mass(a, b) < 1.3 else 3.4)))); c = np.linspace(lo, hi, n + 1); c[1:-1] += g.uniform(-.27, .27, n - 1) * (hi - lo) / n; out.append(c)
            s.c[a, b, k] = out
        return s.c[a, b, k]
    def key(s, q):
        a = int(np.searchsorted(s.u, q[0], "right") - 1); b = int(np.searchsorted(s.v, q[1], "right") - 1); k = int(np.searchsorted(s.panel(a, b), q[2], "right") - 1); u, v = s.cuts(a, b, k); return a, b, k, int(np.clip(np.searchsorted(u, q[0], "right") - 1, 0, len(u) - 2)), int(np.clip(np.searchsorted(v, q[1], "right") - 1, 0, len(v) - 2))
    def box(s, c): a, b, k, i, j = c; u, v = s.cuts(a, b, k); w = s.panel(a, b); return np.array([[u[i], u[i + 1]], [v[j], v[j + 1]], [w[k], w[k + 1]]])
def far_from_walls(X, Z):
    d = np.full(X.shape, 1e9)
    for w in plan.WALLS.values():
        for a, b in zip(w["line"], w["line"][1:]): a, b = np.array(a, float), np.array(b, float); t = np.clip(((X - a[0]) * (b - a)[0] + (Z - a[1]) * (b - a)[1]) / max(1e-9, (b - a) @ (b - a)), 0, 1); d = np.minimum(d, np.hypot(X - a[0] - t * (b - a)[0], Z - a[1] - t * (b - a)[1]) - w["thick"] / 2)
    for t in plan.TOWERS.values(): d = np.minimum(d, np.hypot(X - t["at"][0], Z - t["at"][1]) - t["radius"])
    return d
def main():
    src, keep, dst = sys.argv[1:4]; x0, x1, z0, z1 = map(float, sys.argv[4].split(",")); reach = float(sys.argv[5]) if len(sys.argv) > 5 else 6.0; P, F, K = W.read(src); s, kinds = R.solid(m, P, F, K); E = 3 - np.fromfile(keep, "u1").reshape(1153, 1025) / 40.0; beds = Beds(); lo, hi = np.array([x0, P[:, 1].min() - .3, z0]), np.array([x1, P[:, 1].max() + .6, z1]); n = np.ceil((hi - lo) / G).astype(int); X, Z = np.meshgrid(lo[0] + (np.arange(n[0]) + .5) * G, lo[2] + (np.arange(n[2]) + .5) * G, indexing="ij"); D = far_from_walls(X, Z); e = E[np.round((Z + 312) * 2).astype(int), np.round((X + 256) * 2).astype(int)]; rim = e; M = (D < reach) & (e > 1.7) & (np.minimum(np.minimum(X - x0, x1 - X), np.minimum(Z - z0, z1 - Z)) > 0.9)
    road = np.full(X.shape, 99.0)
    for l in open(sys.argv[6]) if len(sys.argv) > 6 else ():
        if l.startswith("road "):
            t = l.split(); q = np.array(t[4:], float).reshape(-1, 3)
            for a, b in zip(q[:, [0, 2]], q[1:, [0, 2]]):
                if max(a[0], b[0]) > x0 - 3 and min(a[0], b[0]) < x1 + 3 and max(a[1], b[1]) > z0 - 3 and min(a[1], b[1]) < z1 + 3: v = np.clip(((X - a[0]) * (b - a)[0] + (Z - a[1]) * (b - a)[1]) / max(1e-9, (b - a) @ (b - a)), 0, 1); far = np.hypot(X - a[0] - v * (b - a)[0], Z - a[1] - v * (b - a)[1]) - float(t[2]); road = np.minimum(road, far); M &= far > .35
    cutmade = P[F[K == 17]].mean(1) if (K == 17).any() else np.zeros((0, 3))
    for c in cutmade[(cutmade[:, 0] > x0) & (cutmade[:, 0] < x1) & (cutmade[:, 2] > z0) & (cutmade[:, 2] < z1)]: M &= np.hypot(X - c[0], Z - c[2]) > .5
    y = lo[1] + (np.arange(n[1]) + .5) * G; occ = np.zeros((n[0], n[2], n[1]), bool); rays = W.Rays(P, F, np.array([[x0, 0, z0], [x1, 0, z1]]), 1)
    for i, j in np.argwhere((D < reach + 2.5)): h, up = rays.hits(X[i, j] + .0013, Z[i, j] + .0017, True); occ[i, j] = (np.where(~up, 1, -1)[None] * (h[None] < y[:, None])).sum(1) > 0 if len(h) else False
    from scipy import ndimage as nd
    near = nd.binary_dilation(occ, iterations=5) & ~nd.binary_erosion(occ, iterations=6, border_value=1) & M[:, :, None]; pts = np.argwhere(near)[:: 5]; pts = np.c_[X[pts[:, 0], pts[:, 1]], y[pts[:, 2]], Z[pts[:, 0], pts[:, 1]]]; cells = {beds.key(q) for q in pts @ B.T}; print("cells near the surface", len(cells))
    def full(p): i = ((p - lo) / G).astype(int); return bool(occ[i[0], i[2], i[1]]) if (i >= 0).all() and (i < n).all() else False
    grid = np.stack(np.meshgrid(*[np.linspace(.12, .88, 5)] * 3, indexing="ij"), -1).reshape(-1, 3); share = {}
    def part(c):
        if c not in share: b = beds.box(c); q = (b[:, 0] + grid * (b[:, 1] - b[:, 0])) @ B; share[c] = np.mean([full(p) for p in q])
        return share[c]
    hold = {}
    def stays(c, deep=0):
        if c not in hold:
            v = part(c); b = beds.box(c); q = b.mean(1); q[2] = b[2, 1] + .06; up = beds.key(q); hold[c] = v >= .5 or (v >= .14 and deep < 6 and stays(up, deep + 1))
        return hold[c]
    def kept(q): return stays(beds.key(q))
    def free(c, ax, sg):
        b = beds.box(c); o = [k for k in range(3) if k != ax]; hit = 0
        for f in (.2, .5, .8):
            for g in (.2, .5, .8): q = np.empty(3); q[ax] = b[ax, 1] + .06 if sg > 0 else b[ax, 0] - .06; q[o[0]] = b[o[0], 0] + f * np.ptp(b[o[0]]); q[o[1]] = b[o[1], 0] + g * np.ptp(b[o[1]]); hit += not kept(q)
        return hit / 9
    def wall(c): b = beds.box(c); q = (b[:, 0] + grid * (b[:, 1] - b[:, 0])) @ B; i = ((q[:, [0, 2]] - [x0, z0]) / G).astype(int); i = np.clip(i, 0, [n[0] - 1, n[2] - 1]); return D[i[:, 0], i[:, 1]].min()
    def brick(b): c = np.array([[b[0, i], b[1, j], b[2, k]] for i in (0, 1) for j in (0, 1) for k in (0, 1)]) @ B; return m.Manifold.hull_points(c.astype(np.float32))
    use, out, ledges = [], [], []; bare = {}
    for c in cells: bare[c] = np.array([[free(c, a, -1), free(c, a, 1)] for a in range(3)]) if stays(c) else None
    side = {c for c in cells if bare[c] is not None and bare[c][:2].max() >= .3}
    for c in side:
        g = rng_of(4, *c); b = beds.box(c); f = bare[c]; out.append(b); q = b + np.array([-.02, .02]); mv = np.zeros((3, 2)); close = wall(c)
        for a in range(3):
            for t in (0, 1):
                if f[a, t] >= .5: w = g.uniform(-.20, .10) if a < 2 else (g.uniform(-.07, .0) if t else g.uniform(-.0, .06)); q[a, t] = b[a, t] + (w if t else -w) if a < 2 else b[a, t] + w; mv[a, t] = 1
        r = brick(q); mid = q.mean(1); half = np.ptp(q, axis=1) / 2; size = half.min()
        lean = rng_of(5, c[0], c[1]).uniform(-.20, .20, 3); cut = lambda r, d, deep: r.trim_by_plane(tuple(-((d / np.linalg.norm(d)) @ B)), float(-((d / np.linalg.norm(d)) @ mid) - deep(d / np.linalg.norm(d))))
        reach_ = lambda d: float(np.abs(d) @ half)
        for a in range(3):
            for t in (0, 1):
                if not mv[a, t]: continue
                sg = 1 if t else -1; o1, o2 = [k for k in range(3) if k != a]; d = np.zeros(3); d[a] = sg
                if a < 2: d[1 - a] = lean[a] + g.normal(0, .07); d[2] = g.normal(.03, .09)
                else: d[:2] = g.normal(0, .035, 2)
                r = cut(r, d, lambda q: half[a] * abs(q[a]) + .35 * (abs(q[o1]) * half[o1] + abs(q[o2]) * half[o2]))
                if (a < 2 and size > .2) or g.random() < .25:
                    k = o1 if g.random() < .6 or a == 2 else o2; e = d.copy(); e[k] += g.choice([-1, 1]) * g.uniform(.2, .55) * (1 if a < 2 else .4); r = cut(r, e, lambda q: half[a] * abs(q[a]) + g.uniform(.05, .45) * abs(q[k]) * half[k])
                    if a < 2 and size > .4: e = d.copy(); k = o1 + o2 - k; e[k] += g.choice([-1, 1]) * g.uniform(.2, .5); r = cut(r, e, lambda q: half[a] * abs(q[a]) + g.uniform(.1, .5) * abs(q[k]) * half[k])
        for a in range(3):
            for o in range(a + 1, 3):
                for t in (0, 1):
                    for h in (0, 1):
                        if not (mv[a, t] and mv[o, h]): continue
                        w = g.uniform(.12, .42) * size
                        for x, y2 in ((1.0, g.uniform(.35, .7)), (g.uniform(.35, .7), 1.0)) if size > .42 else ((1.0, g.uniform(.6, 1.5)),): d = np.zeros(3); d[a] = (1 if t else -1) * x; d[o] = (1 if h else -1) * y2; d[3 - a - o] = g.normal(0, .10); r = cut(r, d, lambda q: reach_(q) - w * min(abs(q[a]), abs(q[o])) * 1.25)
        for u in (0, 1):
            for v in (0, 1):
                for h in (0, 1):
                    if mv[0, u] and mv[1, v] and mv[2, h] and g.random() < .45: d = np.array([1 if u else -1, 1 if v else -1, 1 if h else -1]) * g.uniform(.5, 1.3, 3); d /= np.linalg.norm(d); w = d @ B; r = r.trim_by_plane(tuple(-w), float(-(w @ (mid @ B)) - np.abs(d) @ half + g.uniform(.5, .95) * size))
        if not r.is_empty(): use.append(r)
        if f[2, 1] >= .5: ledges.append((c, q, g))
    for c in cells:
        if bare[c] is None: out.append(beds.box(c))
    near_side = lambda b: any(kept((b.mean(1) + d)) for d in np.vstack([np.eye(3), -np.eye(3)]) * (np.ptp(b, axis=1) / 2 + .1)); out = [b for b in out if b in side or near_side(b)] if False else out
    air = m.Manifold.batch_boolean([brick(b + np.array([-.004, .004])) for b in out], m.OpType.Add).as_original(); strip = []
    for w in plan.WALLS.values():
        for a, b in zip(w["line"], w["line"][1:]):
            a, b = np.array(a, float), np.array(b, float); L = np.hypot(*(b - a))
            if max(a[0], b[0]) > x0 - 5 and min(a[0], b[0]) < x1 + 5 and max(a[1], b[1]) > z0 - 5 and min(a[1], b[1]) < z1 + 5 and L > .05: strip.append(m.Manifold.cube([L + .6, 120, w["thick"] + PAD * 2], True).rotate([0, -float(np.degrees(np.arctan2(*(b - a)[::-1]))), 0]).translate([*((a + b) / 2)[:1], 0, ((a + b) / 2)[1]]))
    for t in plan.TOWERS.values():
        if x0 - 8 < t["at"][0] < x1 + 8 and z0 - 8 < t["at"][1] < z1 + 8: g = np.linspace(0, 2 * np.pi, 19)[:-1]; strip.append(m.Manifold.hull_points(np.array([(t["at"][0] + (t["radius"] + PAD) * np.cos(v), h, t["at"][1] + (t["radius"] + PAD) * np.sin(v)) for v in g for h in (-60, 60)], np.float32)))
    plug = m.Manifold.batch_boolean(strip, m.OpType.Add) if strip else m.Manifold(); fr = m.Manifold.batch_boolean(use, m.OpType.Add) - plug; fr = fr.as_original(); air = (air - plug).as_original(); kinds.update({fr.original_id(): 1, air.original_id(): 1}); before = s.num_tri(); r = (s - air) + fr
    H = np.fromfile(sys.argv[7] + "/top.f32", "<f4").reshape(2305, 2049) if len(sys.argv) > 7 else None; behind = {}
    if H is not None:
        gx, gz = np.gradient(nd.gaussian_filter(D, 2), G)
        for c in cells:
            b = beds.box(c); q = b.mean(1) @ B; i = np.clip(((q[[0, 2]] - [x0, z0]) / G).astype(int), 0, [n[0] - 1, n[2] - 1]); v = -np.array([gx[tuple(i)], 0, gz[tuple(i)]]); L = np.hypot(v[0], v[2])
            if L < .2: continue
            v /= L; w = np.abs(B @ v) @ (np.ptp(b, axis=1) / 2)
            for t in (.15, .5, .9, 1.3):
                p = q + v * (min(w, .9) + t); i = ((p[[0, 2]] - [x0, z0]) / G).astype(int)
                if (i < 2).any() or (i >= [n[0] - 2, n[2] - 2]).any() or road[tuple(i)] < 1.3: break
                behind[beds.key(B @ p)] = 1
        back = []; land = H[np.round((Z + 312) * 4).astype(int), np.round((X + 256) * 4).astype(int)]; free_ = ~occ & ~((rim < 1.3)[:, :, None] & (y[None, None] < land[:, :, None])) & (D < reach + 2.5)[:, :, None]; free_ &= ~((D < .35)[:, :, None] & (y[None, None] < land[:, :, None] - .3)); slim = nd.binary_erosion(free_, iterations=2, border_value=1); lab, _ = nd.label(slim); sky = np.unique(lab[:, :, -1]); opened = nd.binary_dilation(np.isin(lab, sky[sky > 0]), iterations=3, mask=free_); outside = lambda p: (lambda i: bool(opened[i[0], i[2], i[1]]) if (i >= 0).all() and (i < n).all() else False)(((p - lo) / G).astype(int))
        for c in behind:
            b = beds.box(c); w = (b[:, 0] + (grid * 1.3 - .15) * (b[:, 1] - b[:, 0])) @ B
            if np.mean([outside(p) for p in w]) > .04: continue
            b = beds.box(c); k = np.array([[b[0, i], b[1, j], b[2, 0]] for i in (0, 1) for j in (0, 1)]) @ B; k = np.vstack([k, k.mean(0)]); top = min(float(H[int(round((v[2] + 312) * 4)), int(round((v[0] + 256) * 4))]) for v in k) - .40; r3 = brick(b + np.array([-.01, .01])).trim_by_plane((0, -1, 0), -top)
            if not r3.is_empty(): back.append(r3)
        if back: q = (m.Manifold.batch_boolean(back, m.OpType.Add) - m.Manifold.batch_boolean([m.Manifold.cube([.8, 200, 300]).translate([a, -100, -200]) for a in (x0 - .7, x1 - .1)] + [m.Manifold.cube([400, 200, .8]).translate([-200, -100, a]) for a in (z0 - .7, z1 - .1)], m.OpType.Add)).as_original(); kinds[q.original_id()] = 1; r = r + q; print("backing", len(back))
    soil, stones = [], []
    for c, q, g in ledges:
        if g.random() > .72: continue
        b = q.copy(); f = bare[c]; k = [(a, t) for a in (0, 1) for t in (0, 1) if f[a, t] < .5]
        if not k or np.ptp(b[:2], axis=1).min() < .42: continue
        a, t = k[g.integers(len(k))]; o = 1 - a; back, front = b[a, t], b[a, 1 - t]; front = back + (front - back) * g.uniform(.45, .85); top = b[2, 1]; h = g.uniform(.12, .34); L = np.linspace(b[o, 0] + .05, b[o, 1] - .05, 5); pt = []
        for i, l in enumerate(L):
            z = np.sin(np.pi * (i + .6) / 5.2)
            for d, up in ((back + (.05 if t else -.05), h * (.55 + .45 * z)), (back + (front - back) * .5, h * .5 * z + .02), (back + (front - back) * (.6 + .4 * z), -.03)): p = np.empty(3); p[a] = d; p[o] = l; p[2] = top + up; pt.append(p); w = p.copy(); w[2] = top - .10; pt.append(w)
        soil.append(m.Manifold.hull_points((np.array(pt) @ B).astype(np.float32)))
        for _ in range(g.integers(0, 3)): p = np.empty(3); u = g.uniform(.1, .8); p[a] = back + (front - back) * u; p[o] = g.uniform(b[o, 0] + .15, b[o, 1] - .15); z = g.uniform(.07, .19); p[2] = top + h * .6 * (1 - u) + z * .2; w = g.normal(size=(9, 3)); w /= np.linalg.norm(w, axis=1)[:, None]; stones.append(m.Manifold.hull_points(((p + w * z * np.array([1.2, .9, .62])) @ B).astype(np.float32)))
    if soil: q = (m.Manifold.batch_boolean(soil, m.OpType.Add) - plug).as_original(); kinds[q.original_id()] = 8; r = r + q
    if stones: q = (m.Manifold.batch_boolean(stones, m.OpType.Add) - plug).as_original(); kinds[q.original_id()] = 3; r = r + q
    print("blocks", len(use), "cells cleared", len(out), "soil", len(soil), "stones", len(stones), "triangles", before, "to", r.num_tri(), r.status()); R.save(m, r, kinds, dst, True, FINE)
if __name__ == "__main__": main()

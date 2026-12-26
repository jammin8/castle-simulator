import os, sys
import numpy as np, manifold3d as m
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W, crag_body as B
from crag_rough import *


def frame(g, out):
    n = B.bed / np.linalg.norm(B.bed); n = B.unit(n + g.normal(0, .09, 3)); a = out - n * (out @ n); a = B.unit(a if np.linalg.norm(a) > .2 else np.array([0, 0, 1.]) - n * n[2]); t = g.normal(0, .2); s = np.cross(n, a); a = B.unit(a * np.cos(t) + s * np.sin(t)); return np.stack([a, n, np.cross(a, n)], 1)


def block(g, size, bite=1.0):
    h = np.array(size) / 2; b = m.Manifold.cube(tuple(2 * h), True)
    for k in range(int(g.integers(4, 8))):
        s = g.choice([-1, 1], 3) * (g.random(3) < .8); s = s if np.abs(s).sum() > 1 else np.array([1, g.choice([-1, 1]), 0]); d = B.unit(s / h * g.uniform(.5, 1.6, 3)); reach = np.abs(d * h).sum(); b = b.trim_by_plane(tuple(-d), float(-(reach - bite * g.uniform(.05, .24) * h.min() * 2)))
    for k in range(int(g.integers(1, 3))):
        s = g.choice([-1, 1], 3); q = h * g.uniform(.25, .7, 3); q[1] = h[1] * g.uniform(.2, .6); c = m.Manifold.cube(tuple(2 * q), True).rotate((float(g.normal(0, 4)), float(g.normal(0, 7)), float(g.normal(0, 4)))).translate(tuple(s * (h + q * g.uniform(-.5, .0, 3)))); b = b - c
    return b


def course(g, at, out, tree, gap, far):
    n = B.bed / np.linalg.norm(B.bed); h = at @ n; add = []; lo, hi = h.min(), h.max(); t = lo - g.uniform(0, .3)
    while t < hi:
        thick = float(np.clip(g.lognormal(np.log(.42 * gap), .5), .22 * gap, 1.05 * gap)); mid = t + thick / 2; band = np.flatnonzero(abs(h - mid) < thick / 2); back = g.normal(0, .1) * gap; free = np.ones(len(at), bool)
        for k in g.permutation(band):
            if not free[k]: continue
            long = float(np.clip(g.lognormal(np.log(.85 * gap), .6), .3 * gap, 2.1 * gap)); near = tree.query_ball_point(at[k], .5 + .35 * long); o = B.unit(out[near].mean(0) + 1e-6); a = o - n * (o @ n)
            if np.linalg.norm(a) < .25: continue
            a = B.unit(a); loose = g.random() < .07; turn = g.normal(0, .45 if loose else .05); side = np.cross(n, a); a = B.unit(a * np.cos(turn) + side * np.sin(turn)); up = B.unit(n + g.normal(0, .14 if loose else .018, 3)); a = B.unit(a - up * (a @ up)); M = np.stack([a, up, np.cross(a, up)], 1)
            if g.random() < float(os.environ.get('GAPS', .14)) and not loose: free[tree.query_ball_point(at[k], .5 * long)] = False; continue
            deep = max(.7 * gap, .7 * long) * g.uniform(.9, 1.3); p = at[k] + n * (mid - h[k]) - o * (deep * .5 - far * g.uniform(.1, 1) - back); add.append((M, p, (deep, thick * g.uniform(.93, .99), long * .97))); free[tree.query_ball_point(at[k], .62 * long)] = False
        t += thick
    return add


def routes():
    out = []
    for f, wide in (("Build/Form/try/crag.txt", 1.), ("Build/Form/try/ways15.txt", .5)):
        if not os.path.exists(f): continue
        for l in open(f):
            q = l.split()
            if len(q) < 10 or q[0] != "road" or q[1].endswith("-trod"): continue
            w = np.array(q[4:4 + 3 * int(q[3])], float).reshape(-1, 3)
            for a, b in zip(w, w[1:]): n = max(1, int(np.hypot(b[0] - a[0], b[2] - a[2]) / .2)); out.append(np.c_[a + (b - a) * (np.arange(n) / n)[:, None], np.full(n, float(q[2]) * wide + .1)])
    return np.concatenate(out) if out else np.zeros((0, 4))


def clear(b, ways, tree):
    if not len(ways): return True
    e = b.to_mesh(); V = np.asarray(e.vert_properties)[:, :3]; T = V[np.asarray(e.tri_verts)]; S = np.concatenate([V, T.mean(1), (T[:, 0] + T[:, 1]) / 2, (T[:, 1] + T[:, 2]) / 2, (T[:, 2] + T[:, 0]) / 2])
    for i, near in enumerate(tree.query_ball_point(S[:, [0, 2]], 2.4)):
        if near:
            w = ways[near]; d = np.hypot(w[:, 0] - S[i, 0], w[:, 2] - S[i, 2]); u = S[i, 1] - w[:, 1]
            if ((d < w[:, 3]) & (u > -.1) & (u < 2.2)).any(): return False
    return True


def main():
    src, dst, box, seed = sys.argv[1:5]; x0, x1, y0, y1, z0, z1 = map(float, box.split(",")); g = np.random.default_rng(int(seed)); gap = float(os.environ.get("APART", .62)); P, F, K = W.read(src); old, kinds = R.solid(m, P, F, K); T = P[F]; N = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); A = np.linalg.norm(N, axis=1) / 2; c = T.mean(1); face = [tuple(map(float, q.split(","))) for q in os.environ["FRONT"].split(";")]; ok = (c[:, 0] > x0) & (c[:, 0] < x1) & (c[:, 1] > y0) & (c[:, 1] < y1) & (c[:, 2] > np.interp(c[:, 0], *zip(*face)) + .45) & (c[:, 2] > z0) & (c[:, 2] < z1) & (A > 1e-9); alone = os.environ.get('ONLY')
    ok = ok if ok.any() else A > 1e-9; i = g.choice(np.flatnonzero(ok), 6000, p=A[ok] / A[ok].sum()); at, out = c[i], N[i] / (2 * A[i])[:, None]; tree = cKDTree(at); keep = []; free = np.full(len(at), not alone)
    for k in np.argsort(at[:, 1] + g.uniform(0, .5, len(at))):
        if free[k]: keep.append(k); free[tree.query_ball_point(at[k], gap * g.uniform(.8, 1.35))] = False
    ways = routes(); path = cKDTree(ways[:, [0, 2]]) if len(ways) else None; add = []; lost = 0; near_ = old ^ m.Manifold.cube((x1 - x0 + 6, y1 - y0 + 6, z1 - z0 + 6)).translate((x0 - 3, y0 - 3, z0 - 3)); inside = float(os.environ.get('INSIDE', .55)); far = float(os.environ.get('PROUD', .20)) * gap / .62
    for M, p, size in course(g, at, out, tree, gap, far) if os.environ.get('ORDER') else []:
        b = rough(g, block(g, size, .75)).transform(np.c_[M, p]); good = (b ^ near_).volume() > inside * b.volume() and clear(b, ways, path); lost += not good; add += [b] if good else []
    for k in [] if os.environ.get('ORDER') else keep:
        near = tree.query_ball_point(at[k], .35); o = B.unit(out[near].mean(0) + 1e-6); big = g.uniform(.75, 1.35) * gap; size = [big * g.uniform(.9, 1.4), big * g.uniform(.55, .95), big * g.uniform(1.0, 1.7)]; M = frame(g, o); p = at[k] - o * (size[0] * .5 - g.uniform(.2, 1) * far); b = rough(g, block(g, size)).transform(np.c_[M, p]); good = (b ^ near_).volume() > inside * b.volume() and clear(b, ways, path); lost += not good; add += [b] if good else []
    for q in filter(None, os.environ.get("CHOP", "").split(";")): a0, a1, b0, b1, c0, c1 = map(float, q.split(",")); tool = m.Manifold.cube((a1 - a0, b1 - b0, c1 - c0)).translate((a0, b0, c0)).as_original(); kinds[tool.original_id()] = 1; old = old - tool
    for q in filter(None, os.environ.get("CUT", "").split(";")):
        a0, a1, b0, b1, c0, c1, t = map(float, q.split(",")); n = B.bed / np.linalg.norm(B.bed); f = np.array([np.sin(np.radians(t)), 0, np.cos(np.radians(t))]); f = B.unit(f - n * (f @ n)); r_ = np.cross(n, f); at_ = np.array([(a0 + a1) / 2, b0, c0]); tool = m.Manifold.cube((a1 - a0, b1 - b0, c1 - c0)).translate((-(a1 - a0) / 2, 0, 0)).transform(np.c_[np.stack([r_, n, f], 1), at_]).as_original(); kinds[tool.original_id()] = 1; old = old - tool
    for q in filter(None, os.environ.get("STAND", "").split(";")): X_, Y_, Z_, h, w, l, t = map(float, q.split(",")); M = frame(g, np.array([np.cos(np.radians(t)), 0, np.sin(np.radians(t))])); add.append(rough(g, block(g, (w, h, l), 1.6)).transform(np.c_[M, np.array([X_, Y_, Z_])]))
    line = [tuple(map(float, q.split(","))) for q in os.environ["LINE"].split(";")]; xs = np.linspace(x0 - 2, x1 + 2, 60); tops = np.interp(xs, *zip(*line)); poly = m.CrossSection([np.r_[[[xs[0], -5]], [[xs[-1], -5]], np.c_[xs, tops][::-1]]]); under = m.Manifold.extrude(poly, 400).translate((0, 0, -200)); front = np.interp(xs, *zip(*face)) + .3; plan_ = m.CrossSection([np.r_[np.c_[xs, -(front)], [[xs[-1], -200]], [[xs[0], -200]]][::-1]]); outer = m.Manifold.extrude(plan_, 60).rotate((-90, 0, 0)).translate((0, -10, 0))
    lot = m.Manifold.batch_boolean(add, m.OpType.Add); a = lot.volume(); lot = ((lot ^ under) ^ outer).as_original(); print("blocks", len(add), "without hold", lost, "m3", round(a, 2), "kept", round(lot.volume(), 2), lot.bounding_box()); kinds[lot.original_id()] = 1; r = old + lot if len(add) else old; parts = sorted(r.decompose(), key=lambda t: -t.volume()); print("pieces", [round(t.volume(), 3) for t in parts[:5]], "added", round(parts[0].volume() - old.volume(), 2)); R.save(m, parts[0], kinds, dst, True, .0004)


if __name__ == "__main__": main()

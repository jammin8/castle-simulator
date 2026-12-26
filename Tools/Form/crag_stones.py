import os, sys
import numpy as np, manifold3d as m
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_ways as W


def stone(g, size):
    flat = g.uniform(.5, .85); axes = np.array([size * g.uniform(.95, 1.1), size * flat, size * g.uniform(.65, .95)]) / 2; n = int(g.integers(7, 11)); k = np.arange(n) + .5; a = np.pi * (1 + 5 ** .5) * k; y = 1 - 2 * k / n; r = np.sqrt(1 - y * y); d = np.c_[r * np.cos(a), y, r * np.sin(a)]; d += g.normal(0, .22, d.shape); d /= np.linalg.norm(d, axis=1)[:, None]; s = m.Manifold.cube([3 * size] * 3, True)
    for v in d: s = s.trim_by_plane(tuple(-v), float(-np.linalg.norm(v * axes) * g.uniform(.78, 1.0)))
    for _ in range(int(g.integers(5, 10))):
        v = g.normal(size=3); v /= np.linalg.norm(v); p = np.asarray(s.to_mesh().vert_properties)[:, :3]; h = p @ v; s = s.trim_by_plane(tuple(-v), float(-(h.max() - g.uniform(.03, .16) * np.ptp(h))))
    t = g.uniform(0, 360); s = s.rotate((float(g.normal(0, 12)), float(t), float(g.normal(0, 12)))); q = s.to_mesh(); return np.asarray(q.vert_properties)[:, :3].astype(float), np.asarray(q.tri_verts).astype(int)


def main():
    now, chips, rock, cut, dst, seed = sys.argv[1:7]; least, most = float(os.environ.get("LEAST", .3)), float(os.environ.get("MOST", .95)); g = np.random.default_rng(int(seed)); H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); P, F, K = W.read(chips); lab = np.arange(len(P)); pair = cKDTree(P).query_pairs(.0015, output_type="ndarray"); roads = [np.array(l.split()[4:], float).reshape(-1, 3) for l in open(os.environ.get("ROADS", "Build/Form/try/crag.txt")) if l.startswith("road ")]; way = np.concatenate([np.concatenate([a + (b - a) * np.linspace(0, 1, 9)[:, None] for a, b in zip(q, q[1:])]) for q in roads if len(q) > 1])
    while True:
        n = lab.copy(); q = lab[F].min(1); [np.minimum.at(n, F[:, k], q) for k in range(3)]; q = n[pair].min(1); [np.minimum.at(n, pair[:, k], q) for k in (0, 1)]; n = n[n]
        if (n == lab).all(): break
        lab = n
    ids, who = np.unique(lab, return_inverse=True); N = len(ids); lo, hi = np.full((N, 3), 1e9), np.full((N, 3), -1e9); np.minimum.at(lo, who, P); np.maximum.at(hi, who, P); mid = (lo + hi) / 2; size = (hi - lo).max(1); box = np.array([[mid[:, 0].min() - 2, 0, mid[:, 2].min() - 2], [mid[:, 0].max() + 2, 0, mid[:, 2].max() + 2]]); rays = [W.Rays(*W.read(f)[:2], box, 1) for f in (rock, cut)]
    def top(x, z, y):
        h, u = rays[0].hits(x + .0013, z + .0017, True); h = np.asarray(h); land = float(H[int(round((z + 312) * 4)), int(round((x + 256) * 4))]); c = np.asarray(rays[1].hits(x + .0013, z + .0017, True)[0]); land = min(land, c.min()) if len(c) else land; h = h[np.asarray(u, bool) & (h < y)] if len(h) else h; return max(land, h.max()) if len(h) else land
    keep = np.ones(N, bool); V, T, KK = [], [], []; o = len(P); done = gone = extra = 0
    def put(x, z, y, s):
        nonlocal o
        r = .3 * s; e = [top(x + a, z + b, y) for a, b in ((0, 0), (r, 0), (-r, 0), (0, r), (0, -r))]
        if max(e) - min(e) > .55 * s + .05: return False
        v, t = stone(g, s); tall = np.ptp(v[:, 1]); v = v + [x, min(e) + tall * (1 - g.uniform(.4, .62)) - v[:, 1].max() + .35 * (max(e) - min(e)), z]; V.append(v); T.append(t + o); KK.append(np.full(len(t), 4 if s < .5 else 5, K.dtype)); o += len(v); return True
    for i in np.flatnonzero(size > least):
        keep[i] = False; x, z, y = mid[i, 0], mid[i, 2], hi[i, 1] + .1; s = size[i]
        if s > .7 and g.random() < .35: gone += 1; continue
        s = min(s * g.uniform(.6, 1.0), most * g.uniform(.75, 1.15)); road = np.hypot(way[:, 0] - x, way[:, 2] - z).min()
        if put(x, z, y, s) if road > .5 + .6 * s or road > np.hypot(*(hi[i] - lo[i])[[0, 2]]) * .5 else False: done += 1
        else: gone += 1; continue
        for _ in range(int(g.poisson(2.2 if s > .5 else .7))):
            a = g.uniform(0, 2 * np.pi); d = s * .5 + g.exponential(.25); q = s * g.uniform(.1, .4); u, w = x + d * np.cos(a), z + d * np.sin(a)
            if q > .06 and np.hypot(way[:, 0] - u, way[:, 2] - w).min() > .75 + q and put(u, w, y, q): extra += 1
    k = keep[who[F[:, 0]]]; P2 = np.concatenate([P] + V); F2 = np.concatenate([F[k]] + T); K2 = np.concatenate([K[k]] + KK); used, f = np.unique(F2, return_inverse=True); P2, F2 = P2[used], f.reshape(-1, 3)
    open(dst, "wb").write(b"VMSH" + np.array([len(P2), len(F2)], "<u4").tobytes() + P2.astype("<f8").tobytes() + F2.astype("<i4").tobytes() + K2.astype("u1").tobytes() + np.zeros(len(F2), "<i4").tobytes()); print(os.path.basename(chips), "stones", N, "over", least, int((size > least).sum()), "recut", done, "taken out", gone, "rubble added", extra, "triangles", len(F), "to", len(F2))


if __name__ == "__main__": main()

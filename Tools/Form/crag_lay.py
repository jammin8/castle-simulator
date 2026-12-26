import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_ways as W, crag_blocks as C
from crag_one import broken


def main():
    rock, chips, now, dst = sys.argv[1:5]; jobs = sys.argv[5:]; g = np.random.default_rng(1402)
    P, F, K = W.read(rock); cp, cf, ck = W.read(chips); boxes = [tuple(map(float, j.split(":")[0].split(","))) for j in jobs]; H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049)
    roads = [np.array(l.split()[4:], float).reshape(-1, 3) for l in open(os.environ.get("ROADS", "Build/Form/try/crag.txt")) if l.startswith("road ")]; way = np.concatenate([np.concatenate([a + (b - a) * np.linspace(0, 1, 9)[:, None] for a, b in zip(q, q[1:])]) for q in roads if len(q) > 1])
    lab = np.arange(len(cp))
    while True:
        n = lab.copy(); q = lab[cf].min(1); [np.minimum.at(n, cf[:, k], q) for k in range(3)]
        if (n == lab).all(): break
        lab = n
    V, T, KK, o, off, count = [cp], [], [], len(cp), 0, 0; hold = np.ones(len(cf), bool); who = lab[cf[:, 0]]
    for job, (x0, x1, z0, z1) in zip(jobs, boxes):
        c = P[F]; near = (c[:, :, 0].max(1) > x0 - 1) & (c[:, :, 0].min(1) < x1 + 1) & (c[:, :, 2].max(1) > z0 - 1) & (c[:, :, 2].min(1) < z1 + 1); R = W.Rays(P, F[near], np.array([[x0 - 1, 0, z0 - 1], [x1 + 1, 0, z1 + 1]]), 1)
        def top(x, z): h, _ = R.hits(x + .0013, z + .0017, True); return h.max() if len(h) else -99.0
        m = cp[cf].mean(1); inside = (m[:, 0] > x0) & (m[:, 0] < x1) & (m[:, 2] > z0) & (m[:, 2] < z1)
        for i in np.unique(who[inside]):
            v = cp[np.unique(cf[who == i])]; a = v.mean(0); y = top(a[0], a[2]); size = np.ptp(v, 0).max()
            if y > -50 and (abs(v[:, 1].min() - y) > .12 + .5 * np.ptp(v[:, 1]) or v[:, 1].max() < y): hold[who == i] = False; off += 1
        spec = job.split(":")[1:]; many = float(spec[0]) if spec else 0
        if not many: continue
        xs = np.arange(x0, x1, .25); zs = np.arange(z0, z1, .15); foot = []
        for x in xs: h = np.array([top(x, z) for z in zs]); d = h[:-6] - h[6:]; k = int(d.argmax()); foot.append(zs[min(k + 6, len(zs) - 1)] if d[k] > 1.6 else np.nan)
        foot = np.array(foot); heap = np.convolve(g.uniform(size=len(xs) + 24), np.ones(25) / 25, "valid"); heap = (heap - heap.min()) / np.ptp(heap); put = []
        for want, lo, hi, reach in ((.12, .7, 1.2, 1.3), (.6, .35, .7, 1.2), (2.6, .15, .35, 1.4), (2.2, .08, .15, 1.6)):
            for _ in range(int(want * many * (x1 - x0))):
                i = int(g.integers(len(xs)))
                if np.isnan(foot[i]) or g.random() > .1 + heap[i] ** 1.4: continue
                x = xs[i] + g.uniform(-.12, .12); size = float(np.clip(lo * (1 + g.pareto(1.7) * .5), lo, hi)); z = foot[i] + .1 + g.exponential(reach * .55); y = top(x, z)
                if y < -50 or C.far_from_walls(np.array(x), np.array(z)) < 2 or np.hypot(way[:, 0] - x, way[:, 2] - z).min() < .85 + size * .55 or any((x - a) ** 2 + (z - b) ** 2 < (.42 * (size + s)) ** 2 for a, b, s in put if s > .2): continue
                r = .3 * size
                if max(abs(top(x + a, z + b) - y) for a, b in ((r, 0), (-r, 0), (0, r), (0, -r))) > .3 * size + .06: continue
                q = broken(g, size).to_mesh(); v = np.asarray(q.vert_properties)[:, :3].astype(float); t = np.asarray(q.tri_verts); v = v + [x, y - v[:, 1].min() - np.ptp(v[:, 1]) * g.uniform(.3, .55), z]; V.append(v); T.append(t + o); KK.append(np.full(len(t), 4 if size < .5 else 5, ck.dtype)); o += len(v); put.append((x, z, size)); count += 1
    P2 = np.concatenate(V); F2 = np.concatenate([cf[hold]] + T); K2 = np.concatenate([ck[hold]] + KK); used, f = np.unique(F2, return_inverse=True); P2 = P2[used]; F2 = f.reshape(-1, 3)
    open(dst, "wb").write(b"VMSH" + np.array([len(P2), len(F2)], "<u4").tobytes() + P2.astype("<f8").tobytes() + F2.astype("<i4").tobytes() + K2.astype("u1").tobytes() + np.zeros(len(F2), "<i4").tobytes()); print("stones off", off, "stones laid", count, "triangles", len(cf), "to", len(F2))


main()

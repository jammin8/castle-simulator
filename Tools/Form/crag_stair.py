import heapq, os, subprocess, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
from scipy.spatial import cKDTree
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import crag_rib as R, crag_ways as W, crag_one as O
def route(T, e, X, Z, stops):
    g = X[1] - X[0]; S = nd.gaussian_filter(nd.median_filter(T, 5), 2); gz, gx = np.gradient(S, g); rough = nd.gaussian_filter(np.abs(T - S), 3); base = 1 + 6 * np.hypot(gx, gz) ** 1.5 + 8 * rough + 60 * np.clip(2.0 - e, 0, 1); cell = lambda p: (int(round((p[1] - Z[0]) / g)), int(round((p[0] - X[0]) / g))); whole = []
    for a, b in zip(stops, stops[1:]):
        a, b = cell(a), cell(b); best = {a: 0.0}; back = {}; heap = [(0.0, a)]
        while heap:
            c, p = heapq.heappop(heap)
            if p == b: break
            if c > best[p]: continue
            for i, k in ((0, 1), (1, 0), (0, -1), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
                q = (p[0] + i, p[1] + k)
                if not (0 <= q[0] < len(Z) and 0 <= q[1] < len(X)): continue
                n = c + np.hypot(i, k) * base[q] + 14 * abs(S[q] - S[p])
                if n < best.get(q, 1e9): best[q] = n; back[q] = p; heapq.heappush(heap, (n, q))
        p = b; l = [p]
        while p != a: p = back[p]; l.append(p)
        whole += l[::-1]
    P = np.array([(X[k], Z[i]) for i, k in whole]); P = nd.gaussian_filter1d(P, 9, axis=0, mode="nearest"); d = np.r_[0, np.cumsum(np.hypot(*np.diff(P, axis=0).T))]; s = np.arange(0, d[-1], .1); return s, np.c_[np.interp(s, d, P[:, 0]), np.interp(s, d, P[:, 1])]
def main():
    src, chips, heights, dst, dstchips = sys.argv[1:6]; g = np.random.default_rng(11); q = np.load(heights); T, e, X, Z = q["T"], q["e"], q["X"], q["Z"]; h = X[1] - X[0]
    stops = [(-45.6, -109.6), (-43, -109.4), (-40, -111), (-28, -110.6), (-15, -110.6), (8.6, -109.6)]; s, L = route(T, e, X, Z, stops); at = lambda A, p: nd.map_coordinates(A, [(p[:, 1] - Z[0]) / h, (p[:, 0] - X[0]) / h], order=1); t = np.gradient(L, axis=0); t /= np.linalg.norm(t, axis=1)[:, None]; o = np.c_[-t[:, 1], t[:, 0]]; Y = np.median([at(T, L + o * k) for k in np.linspace(-.7, .7, 7)], axis=0); aim = nd.gaussian_filter1d(nd.median_filter(Y, 15), 11, mode="nearest"); aim[:4] = Y[:4].mean()
    cut, lev = [0.0], [float(aim[0])]
    while cut[-1] < s[-1]:
        c = cut[-1] + g.uniform(.75, 1.7); slope = abs(np.interp(c + .5, s, aim) - lev[-1]); c = cut[-1] + g.uniform(.72, .95) if slope > .3 else c; n = float(np.interp(c + .5, s, aim)); rise = np.clip(n - lev[-1], -.34, .34); cut.append(c); lev.append(lev[-1] + float(rise if abs(rise) > .07 else rise * .5))
    cut, lev = np.array(cut), np.array(lev); print("path", round(s[-1], 1), "m; steps", len(cut), "biggest", np.abs(np.diff(lev)).max().round(2), "strays from old floor", np.abs(np.interp(s, cut + .5, lev) - aim).max().round(2))
    G = .11; xs = np.arange(L[:, 0].min() - 3, L[:, 0].max() + 3, G); zs = np.arange(L[:, 1].min() - 4, L[:, 1].max() + 4, G); xx, zz = np.meshgrid(xs, zs, indexing="ij"); ds, ix = cKDTree(L).query(np.c_[xx.ravel(), zz.ravel()]); ds, ix = ds.reshape(xx.shape), ix.reshape(xx.shape); side = ((np.stack([xx, zz], -1) - L[ix]) * o[ix]).sum(-1); al = s[ix] + ((np.stack([xx, zz], -1) - L[ix]) * t[ix]).sum(-1)
    noise = lambda k: (lambda r: r / r.std())(nd.gaussian_filter(g.normal(size=xx.shape), k / G)); skew = g.normal(0, .28, len(cut)); y = np.full(xx.shape, lev[0]); warp = .10 * noise(.35)
    for c, d, k in zip(cut[1:], np.diff(lev), skew[1:]): y += d * np.clip((al + warp + k * np.clip(side, -1.2, 1.2) - c) / .12 + .5, 0, 1)
    tilt = nd.zoom(g.normal(0, .035, (len(xs) // 8 + 2, len(zs) // 8 + 2)), (len(xs) / (len(xs) // 8 + 2), len(zs) / (len(zs) // 8 + 2)), order=0); y += .018 * noise(.5) + tilt * side * .5; half = .82 + .16 * noise(1.2); out = np.maximum(0, np.abs(side) - half); end = np.maximum(0, np.maximum(-al, al - s[-1])) + np.where((ix == 0) | (ix == len(L) - 1), np.maximum(0, ds - .2), 0)
    P, F, K = W.read(src); old, kinds = R.solid(m, P, F, K); far = (ds > 1.9)
    top = y + out * (1.5 + .5 * noise(.6)) + out ** 2 * 3 + end * 3; air = O.field(xx, zz, np.where(far, 60.0, np.minimum(top, 60)), 70.0).simplify(float(os.environ.get('THIN', .06))).as_original(); low = y + .06 - out * 1.4 - out ** 2 * 3 - end * 3; low = np.where(far, -60.0, np.maximum(low, -60)); fill = O.field(xx[::3, ::3], zz[::3, ::3], (low - 1.0)[::3, ::3], (low + .03)[::3, ::3]).trim_by_plane((0, 1, 0), 10.5).simplify(.08).as_original(); kinds.update({air.original_id(): 1, fill.original_id(): 1}); plug = m.Manifold.hull_points(np.array([(-39.2 + a * u_, 11.0 + b * v_, -108.7 + c * w_) for (a, b, c), (u_, v_, w_) in zip([(i, j, k) for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)] * 2, g.uniform((.8, .7, .7), (1.6, 1.25, 1.4), (16, 3)))], np.float32)).as_original(); kinds[plug.original_id()] = 1; r = (old + fill + plug) - air; print('air', air.num_tri(), 'fill', fill.num_tri(), 'after fill', (old + fill).num_tri()); parts = r.decompose(); big = max(parts, key=lambda v: v.num_tri()); print("triangles", old.num_tri(), "to", big.num_tri(), "loose off", len(parts) - 1, sum(p.volume() for p in parts) - big.volume()); R.save(m, big, kinds, dst, True, .0003)
    print(subprocess.run([os.path.join(HERE, "../../Build/Form/tmp/rock_untangle"), dst, dst, str(xs[0]), str(xs[-1]), str(zs[0]), str(zs[-1])], capture_output=True, text=True, check=True).stdout.strip())
    P, F, K = W.read(chips); lab = np.arange(len(P))
    while True:
        n = lab.copy(); a = lab[F].min(1); [np.minimum.at(n, F[:, k], a) for k in range(3)]
        if (n == lab).all(): break
        lab = n
    d, _ = cKDTree(L).query(P[:, [0, 2]]); hit = np.unique(lab[(d < 1.05) & (P[:, 1] < 19)]); keep = ~np.isin(lab[F[:, 0]], hit); F, K = F[keep], K[keep]; print("stones off the path", len(hit), "triangles", int((~keep).sum())); open(dstchips, "wb").write(b"VMSH" + np.array([len(P), len(F)], "<u4").tobytes() + P.astype("<f8").tobytes() + F.astype("<i4").tobytes() + K.astype("u1").tobytes() + np.zeros(len(F), "<i4").tobytes()); np.savez("/tmp/ditch-path.npz", L=L, s=s, y=np.interp(s, cut + .5, lev))
if __name__ == "__main__": main()

import json, os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W
def hollow(f):
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    P, F, K = W.read(f); n, c = connected_components(coo_matrix((np.ones(2 * len(F)), (F[:, [0, 1]].ravel(), F[:, [1, 2]].ravel())), (len(P), len(P))), False); T = P[F]; v = np.bincount(c[F[:, 0]], (T[:, 0] * np.cross(T[:, 1], T[:, 2])).sum(1) / 6, n); ok = (np.abs(v) > 3)[c[F[:, 0]]]; print("shells", n, "hollows or crumbs taken out", int((np.abs(v) <= 3).sum()), v[np.abs(v) <= 3].round(2)[:12]); F, K = F[ok], K[ok]; u, i = np.unique(F, return_inverse=True); F = i.reshape(-1, 3).astype("<i4"); open(f, "wb").write(b"VMSH" + np.array([len(u), len(F)], "<u4").tobytes() + P[u].astype("<f8").tobytes() + F.tobytes() + K.tobytes() + bytes(4 * len(F)))
def main():
    src, low, notes, dst = sys.argv[1:5]; P, F, K = W.read(src); s, kinds = R.solid(m, P, F, K); parts = s.decompose(); big = [p for p in parts if p.volume() > 3]; print("pieces", len(parts), "kept", len(big)); r = m.Manifold.batch_boolean(big, m.OpType.Add) if len(big) < len(parts) else s
    L = np.array(json.load(open(low))).reshape(-1, 5); k = np.ones(len(L), bool)
    for name in ("postern", "water", "water-path"):
        for q in W.lines(notes, name):
            for a, b in zip(q[:, [0, 2]], q[1:, [0, 2]]): t = np.clip(((L[:, 1:3] - a) @ (b - a)) / max(1e-9, (b - a) @ (b - a)), 0, 1); k &= np.hypot(*(L[:, 1:3] - a - t[:, None] * (b - a)).T) > W.WAYS[name][0] + .25
    print("low", len(L), "in a way's passage", int((~k).sum())); L = L[k]; rng = np.random.default_rng(5); left = list(range(len(L))); wedge = []
    while left:
        g = [left.pop()]
        for i in g:
            for j in [j for j in left if np.hypot(*(L[i, 1:3] - L[j, 1:3])) < .32]: g.append(j); left.remove(j)
        q = L[g]; pts = []
        for d, x, z, w, y in q:
            for a in (-1, 1):
                for b in (-1, 1): u = rng.uniform(.13, .19, 2); pts += [(x + a * u[0], y - .01, z + b * u[1]), (x + a * u[0] * 1.2, y - min(d, 2) - .5, z + b * u[1] * 1.2)]
        wedge.append(m.Manifold.hull_points(np.array(pts, np.float32)))
    if wedge: f = m.Manifold.batch_boolean(wedge, m.OpType.Add).as_original(); kinds[f.original_id()] = 1; r = r + f
    print("wedges", len(wedge)); R.save(m, r, kinds, dst, False, 0.0005); hollow(dst)
if __name__ == "__main__": main()

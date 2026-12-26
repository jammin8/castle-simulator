import os, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_ways as W


def main():
    now, rock, cut, dst = sys.argv[1:5]; H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); g = .25; P, F, _ = W.read(cut); M = m.Manifold(m.Mesh64(P, F.astype("u8"))); Q, G, _ = W.read(rock); start = M.volume(); ways = []
    for l in open(os.environ.get("ROADS", "Build/Form/try/crag.txt")):
        if l.startswith("road "): q = np.array(l.split()[4:], float).reshape(-1, 3); ways += [np.concatenate([a + (b - a) * np.linspace(0, 1, 12)[:, None] for a, b in zip(q, q[1:])])] if len(q) > 1 else []
    ways = np.concatenate(ways)
    for z in sys.argv[5:]:
        x0, x1, z0, z1 = map(float, z.split(",")); box = np.array([[x0 - 1, 0, z0 - 1], [x1 + 1, 0, z1 + 1]]); A, B = W.Rays(Q, G, box, 1), W.Rays(P, F, box, 1); xs, zs = np.arange(x0, x1, g) + .0131, np.arange(z0, z1, g) + .0171; top, bot = np.full((len(xs), len(zs)), -99.0), np.full((len(xs), len(zs)), 99.0)
        for i, x in enumerate(xs):
            for j, y in enumerate(zs): h = A.hits(x, y, True)[0]; c = B.hits(x, y, True)[0]; top[i, j] = max(h) if len(h) else -99; bot[i, j] = min(c) if len(c) else 99
        X, Z = np.meshgrid(xs, zs, indexing="ij"); land = H[((Z + 312) * 4).round().astype(int), ((X + 256) * 4).round().astype(int)]; near = ways[(ways[:, 0] > x0 - 3) & (ways[:, 0] < x1 + 3) & (ways[:, 2] > z0 - 3) & (ways[:, 2] < z1 + 3)]; far = np.min([np.hypot(X - p[0], Z - p[2]) for p in near], 0) > 1.6 if len(near) else np.ones(X.shape, bool)
        deep = (bot < 90) & (top > -50) & (bot > top + .12) & (bot < land + .5) & (bot - top < 7) & far; low = nd.minimum_filter(np.where(top > -50, top, 99), 3) - .3; prisms = []
        for i in range(len(xs)):
            for j in np.flatnonzero(deep[i]): prisms.append(m.Manifold.cube([g + .004, bot[i, j] + .4 - max(low[i, j], top[i, j] - 1.5), g + .004]).translate([X[i, j] - g / 2 - .002, max(low[i, j], top[i, j] - 1.5), Z[i, j] - g / 2 - .002]))
        M = M + m.Manifold.batch_boolean(prisms, m.OpType.Add) if prisms else M; print(z, "lowered", round(deep.sum() * g * g, 1), "m2 deepest", round(float((bot - top)[deep].max()), 2) if deep.any() else 0)
    M = M.simplify(.002); q = M.to_mesh64(); v, t = np.asarray(q.vert_properties)[:, :3], np.asarray(q.tri_verts).astype("<i4"); open(dst, "wb").write(b"VMSH" + np.array([len(v), len(t)], "<u4").tobytes() + v.astype("<f8").tobytes() + t.tobytes() + np.zeros(len(t), "u1").tobytes() + np.zeros(len(t), "<i4").tobytes()); print(M.status(), "volume", round(start, 1), "to", round(M.volume(), 1), len(t))


if __name__ == "__main__": main()

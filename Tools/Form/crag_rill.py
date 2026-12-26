import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scipy import ndimage as nd
import crag_rib as R, crag_ways as W, crag_one as O
RILL = np.array([(-57.0, 6.0), (-57.0, 7.5), (-56.7, 8.5)])


def main():
    src, now, dst = sys.argv[1:4]; P, F, K = W.read(src); o = np.array([-57., 0., 7.]); r, kinds = R.solid(m, P - o, F, K); before = r.num_tri(); v = r.volume(); g = np.random.default_rng(1414)
    I = np.fromfile(now + "/inner.f32", "<f4").reshape(1153, 1025).astype(float); X, Z = np.meshgrid(np.arange(-7, 7.01, .15), np.arange(-7, 7.01, .15), indexing="ij"); y = nd.map_coordinates(I, [(Z + o[2] + 312) * 2, (X + o[0] + 256) * 2], order=1)
    q = np.concatenate([a + (b - a) * np.linspace(0, 1, 30)[:, None] for a, b in zip(RILL, RILL[1:])]) - o[[0, 2]]; d = np.hypot(X[..., None] - q[:, 0], Z[..., None] - q[:, 1]).min(-1); n = nd.gaussian_filter(g.normal(size=X.shape), 4); n /= n.std(); lid = y - .02 - 1.1 * np.maximum(0, d - 3.15 + .12 * n - .12 * n.max() * 0) * 1.0; lid = np.where(d < 3.05, y - .02, np.minimum(lid, y - .02)); lid = np.maximum(lid, -2.5)
    f = O.field(X, Z, lid, -2.6).as_original(); kinds[f.original_id()] = 1; add = (f - r).volume(); r = r + f; print("added m3", add, "net", r.volume() - v, before, "to", r.num_tri(), r.status())
    R.save(m, r, kinds, dst, True, None); P, F, K = W.read(dst); open(dst, "wb").write(b"VMSH" + np.array([len(P), len(F)], "<u4").tobytes() + (P + o).astype("<f8").tobytes() + F.astype("<i4").tobytes() + K.astype("u1").tobytes() + np.zeros(len(F), "<i4").tobytes())


if __name__ == "__main__": main()

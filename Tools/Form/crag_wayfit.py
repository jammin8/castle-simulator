import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scipy import ndimage as nd
import crag_rib as R, crag_ways as W, crag_one as O
CUT = np.array([(-67.38, 6.271, -42.77), (-65.58, 4.679, -43.41), (-64.13, 4.544, -42.12), (-63.0, 3.95, -40.46), (-61.76, 4.275, -38.87)])
FILL = np.array([(-72.27, 10.912, -36.43), (-71.09, 9.933, -38.05), (-69.9, 8.704, -39.66), (-68.7, 7.464, -41.28), (-67.38, 6.271, -42.77), (-65.58, 4.679, -43.41)])


def ramp(line, o, x0, x1, z0, z1, g, a, b):
    X, Z = np.meshgrid(np.arange(x0, x1, .12), np.arange(z0, z1, .12), indexing="ij"); q = np.concatenate([p + (t - p) * np.linspace(0, 1, 40)[:, None] for p, t in zip(line, line[1:])]); d = np.hypot(X[..., None] - q[:, 0], Z[..., None] - q[:, 2]); w = np.exp(-(d - d.min(-1)[..., None]) / .12); at = lambda i: (w * q[:, i]).sum(-1) / w.sum(-1); n = nd.gaussian_filter(g.normal(size=X.shape), 1.6); n2 = nd.gaussian_filter(g.normal(size=X.shape), 5); u = at(0); return X - o[0], Z - o[2], d.min(-1), at(1) - o[1] + .015 * n / n.std(), .18 * n2 / n2.std(), (u > a) & (u < b)


def main():
    src, dst = sys.argv[1:3]; P, F, K = W.read(src); o = np.array([-65., 6., -40.]); r, kinds = R.solid(m, P - o, F, K); g = np.random.default_rng(1409); before = r.num_tri(); v = r.volume()
    line = np.concatenate([FILL, CUT[1:]])
    X, Z, d, y, n, on = ramp(line, o, -75, -64, -46, -33, g, -71.2, -66.0); y = np.minimum(y, 9.04 - o[1]); on &= d < 1.7; f = O.field(X, Z, np.where(on, y - .03 - 1.1 * np.maximum(0, d - 1.0 + n), -5.9), -6.0) - O.field(X, Z, np.where(on, y - 1.6, -5.85), -6.1); f = (f ^ O.block((-9.5, -5, -5), (-1.5, 5.2, 5))).as_original()
    X, Z, d, y, n, on = ramp(line, o, -72, -59, -46, -33, g, -66.6, -61.9); on &= d < 1.9; c = (O.field(X, Z, np.where(on, y + 2.2 * np.maximum(0, d - 1.0 + n * .5), 39.0), 40.0) ^ O.block((-6, -5, -6), (4.5, 1.8, 4))).as_original(); kinds[c.original_id()] = 1; kinds[f.original_id()] = 1; a = (f - r).volume(); b = (r ^ c).volume(); r = (r + f) - c; print("added and taken m3", a, b, "net", r.volume() - v, before, "to", r.num_tri())
    R.save(m, r, kinds, dst, True, None); P, F, K = W.read(dst); open(dst, "wb").write(b"VMSH" + np.array([len(P), len(F)], "<u4").tobytes() + (P + o).astype("<f8").tobytes() + F.astype("<i4").tobytes() + K.astype("u1").tobytes() + np.zeros(len(F), "<i4").tobytes())


if __name__ == "__main__": main()

import os, subprocess, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import crag_rib as R, crag_ways as W, crag_one as O
def main():
    src, dst = sys.argv[1:3]; P, F, K = W.read(src); old, kinds = R.solid(m, P, F, K); r = old; G = .1; box = []
    for a in sys.argv[3:]:
        x0, x1, z0, z1 = [float(k) for k in a.split(",")]; ray = W.Rays(P, F, np.array([[x0 - 1, 0, z0 - 1], [x1 + 1, 0, z1 + 1]]), .5); X, Z = np.arange(x0, x1, G), np.arange(z0, z1, G); T = np.array([[(h.max() if len(h := ray.hits(x + .0003, z + .0007, True)[0]) else np.nan) for z in Z] for x in X]); T = np.where(np.isnan(T), np.nanmin(T), T)
        y, x = np.mgrid[-4:5, -4:5]; low = nd.grey_opening(T, footprint=(y * y + x * x) <= 10); l, n = nd.label(T - low > .45); size = nd.sum(np.ones_like(T), l, range(n + 1)); bad = (l > 0) & (size[l] >= 4); near = nd.binary_dilation(bad, iterations=2); near[:2] = near[-2:] = False; near[:, :2] = near[:, -2:] = False; h = np.where(near, low + .03, 60); h = np.where(near & ~bad, np.maximum(h, T - .02), h); xx, zz = np.meshgrid(X, Z, indexing="ij"); air = O.field(xx, zz, h, 70.0).simplify(.01).as_original(); kinds[air.original_id()] = 1; r = r - air; box.append((x0, x1, z0, z1)); print(a, "slivers", int((size[1:] >= 4).sum()), "tallest", round(float((T - low)[bad].max()) if bad.any() else 0, 2))
    parts = r.decompose(); big = max(parts, key=lambda v: v.num_tri()); print("triangles", old.num_tri(), "to", big.num_tri(), "loose off", len(parts) - 1, round(sum(p.volume() for p in parts) - big.volume(), 3)); R.save(m, big, kinds, dst, True, .0003)
    for b in box: subprocess.run([os.path.join(HERE, "../../Build/Form/tmp/rock_untangle"), dst, dst, *map(str, b)], check=True, capture_output=True)
if __name__ == "__main__": main()

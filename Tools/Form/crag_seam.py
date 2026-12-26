import os, subprocess, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import crag_rib as R, crag_ways as W, crag_one as O
def main():
    src, dst = sys.argv[1:3]; P, F, K = W.read(src); old, kinds = R.solid(m, P, F, K); r = old; box = []
    for a in sys.argv[3:]:
        ax, at, lo, hi = a.split(","); at, lo, hi = float(at), float(lo), float(hi); half = .16; s = np.arange(lo, hi, .06); put = lambda u, v: (u, v) if ax == "x" else (v, u); c0, c1 = put(at - 1, lo - .5), put(at + 1, hi + .5); ray = W.Rays(P, F, np.array([[c0[0], 0, c0[1]], [c1[0], 0, c1[1]]]), .5)
        def top(u): return np.array([(h.max() if len(h := ray.hits(p[0] + .0003, p[1] + .0007, True)[0]) else -50) for p in (put(u, v) for v in s)])
        L, H = np.maximum(top(at - half), top(at - half - .05)), np.maximum(top(at + half), top(at + half + .05)); u = np.linspace(at - half, at + half, 5); h = np.stack([L + (H - L) * t for t in (0, .25, .5, .75, 1)]); h = np.maximum(h, np.minimum(L, H)) + .02; h[h < -40] = 60; h[:, :2] = 60; h[:, -2:] = 60; now = np.stack([top(k) for k in u[1:-1]]); print(a, "stands proud by", round(float((now - h[1:-1]).max()), 2), "cells", int((now > h[1:-1] + .05).sum()))
        uu, ss = np.meshgrid(u, s, indexing="ij"); air = (O.field(uu, ss, h, 70.0) if ax == "x" else O.field(ss.T, uu.T, h.T, 70.0)).as_original(); kinds[air.original_id()] = 1; r = r - air; box.append((*c0, *c1))
    for a in os.environ.get("FACE", "").split():
        ax, a_ = (a[0], a[2:]) if a[0] in "xz" else ("x", a); at, sign, y0, y1, limit = [float(k) for k in a_.split(",")]; turn = [-90 * sign, 0, 0] if ax == "x" else [0, 0, 90 * sign]; q = r.rotate(turn); M = q.to_mesh(); V = np.asarray(M.vert_properties)[:, :3].astype(float); T = np.asarray(M.tri_verts); half = .16; v = np.sort(-sign * np.arange(y0, y1, .06)); lo, hi = [at - 1, v[0] - .5], [at + 1, v[-1] + .5]; lo, hi = (lo, hi) if ax == "x" else (lo[::-1], hi[::-1]); ray = W.Rays(V, T, np.array([[lo[0], 0, lo[1]], [hi[0], 0, hi[1]]]), .5); limit = limit * sign
        def out(u): return np.array([(k.max() if len(k := (h := ray.hits(*((u + .0003, w + .0007) if ax == "x" else (w + .0007, u + .0003)), True)[0])[h < limit]) else -999) for w in v])
        L, H = [np.maximum(np.maximum(out(at + k * half), out(at + k * (half + .05))), out(at + k * (half + .1))) for k in (-1, 1)]; u = np.linspace(at - half, at + half, 5); h = np.maximum(np.stack([L + (H - L) * t for t in (0, .25, .5, .75, 1)]), np.minimum(L, H)) + .02; h[h < -500] = limit; h = np.minimum(h, limit - .001); now = np.stack([out(k) for k in u]); deep = nd.binary_dilation(((now - h) > 1.3).any(0), iterations=2); h[:, deep] = limit - .001; h[:, :1] = h[:, -1:] = limit - .001; print("face", a, "stands proud by", round(float((now - h).max()), 2), "cells", int((now > h + .05).sum()), "left alone", int(deep.sum()))
        uu, ss = np.meshgrid(u, v, indexing="ij"); air = (O.field(uu, ss, h, limit) if ax == "x" else O.field(ss.T, uu.T, h.T, limit)).rotate([-k for k in turn]).as_original(); kinds[air.original_id()] = 1; r = r - air
    g = np.random.default_rng(5)
    for a in os.environ.get("FILL", "").split():
        x, z, y, w, h, d = [float(k) for k in a.split(",")]; c = np.array([[i, j, k] for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)], float); c = np.r_[c * [1, 1, .55], c * [.8, 1, 1], c * [1, .8, .8]] * [w / 2, h / 2, d / 2]; c[:, [0, 2]] *= g.uniform(.85, 1.1, (len(c), 2)); b = m.Manifold.hull_points((c + [x, y - h / 2, z]).astype(np.float32)).as_original(); kinds[b.original_id()] = 1; r = r + b
    parts = r.decompose(); big = max(parts, key=lambda v: v.num_tri()); print("triangles", old.num_tri(), "to", big.num_tri(), "loose off", len(parts) - 1); R.save(m, big, kinds, dst, True, .0003)
    for b in box: subprocess.run([os.path.join(HERE, "../../Build/Form/tmp/rock_untangle"), dst, dst, str(b[0]), str(b[2]), str(b[1]), str(b[3])], check=True, capture_output=True)
if __name__ == "__main__": main()

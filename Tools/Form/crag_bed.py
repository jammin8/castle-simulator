import os, sys, json
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scipy import ndimage as nd
import crag_rib as R, crag_ways as W, crag_one as O
LINE = np.array([(13.4, -40.6), (17.0, -40.2), (21.0, -40.2), (24.6, -41.2)]); THICK = 1.2; DEEP = 1.0; END = 23.4; LOW = 19.1


def main():
    src, dst, note = sys.argv[1:4]; P, F, K = W.read(src); o = np.array([18., 18., -40.]); r, kinds = R.solid(m, P - o, F, K); before = r.num_tri(); v = r.volume(); box = np.array([[10, -20, -45], [27, 60, -34]], float); ray = W.Rays(P, F, box, 1); top = lambda x, z: max(list(ray.hits(x + .0013, z + .0017, True)[0]) or [-9])
    cuts = []; rows = []; w = THICK / 2 - .02
    for i, (a, b) in enumerate(zip(LINE, LINE[1:])):
        L = np.hypot(*(b - a)); t = (b - a) / L; n = np.array([-t[1], t[0]]); k = max(2, int(round(L / 1.3))); g = np.random.default_rng(140 + i); c = np.r_[0, np.sort((np.arange(1, k) + g.uniform(-.22, .22, k - 1)) / k), 1] * L
        for s0, s1 in zip(c, c[1:]):
            p0, p1 = a + t * s0, a + t * s1
            if p0[0] > END - .3: continue
            if p1[0] > END: p1 = p0 + (p1 - p0) * (END - p0[0]) / (p1[0] - p0[0])
            h = np.array([[top(*(p0 + (p1 - p0) * u + n * q)) for q in (-.5, 0, .5)] for u in np.linspace(.04, .96, 7)]); h = h[h > 16.8]
            if not len(h): continue
            foot = float(np.floor((h.min() - DEEP) * 20) / 20); e0 = 1.2 if i == 0 and s0 == 0 else .03; e1 = .0 if p1[0] >= END - .01 else .03; q0, q1 = p0 - t * e0, p1 + t * e1; pts = [q0 - n * w, q1 - n * w, q1 + n * w, q0 + n * w]; pts = np.array([(x - o[0], -(z - o[2])) for x, z in pts]); area = np.sum(pts[:, 0] * np.roll(pts[:, 1], -1) - np.roll(pts[:, 0], -1) * pts[:, 1]); pts = pts if area > 0 else pts[::-1]
            cuts.append(m.Manifold.extrude(m.CrossSection([pts.tolist()]), 12).rotate([-90, 0, 0]).translate([0, foot - o[1], 0])); rows.append(dict(start=p0.round(2).tolist(), end=p1.round(2).tolist(), foot=foot, rock=[round(float(h.min()), 2), round(float(h.max()), 2)]))
    X, Z = np.meshgrid(np.arange(-6.5, 7.01, .12), np.arange(-3, 4.51, .12), indexing="ij"); q = np.concatenate([a + (b - a) * np.linspace(0, 1, 60)[:, None] for a, b in zip(LINE, LINE[1:])]) - o[[0, 2]]; dd = np.hypot(X[..., None] - q[:, 0], Z[..., None] - q[:, 1]); d = dd.min(-1); south = Z > q[dd.argmin(-1), 1]; g = np.random.default_rng(77); n1 = nd.gaussian_filter(g.normal(size=X.shape), 2); n1 /= n1.std(); n2 = nd.gaussian_filter(g.normal(size=X.shape), 6); n2 /= n2.std()
    lid = np.where(south & (X < END - o[0] - .6), LOW - .10 + .03 * n1 + .05 * n2 + 1.3 * np.maximum(0, d - 1.75 + .15 * n2), 29.0); lid = np.minimum(lid - o[1], 11.0); shave = O.field(X, Z, lid, 12.0); one = m.Manifold.batch_boolean(cuts, m.OpType.Add); bed = (r ^ one).volume(); sh = (r ^ shave).volume(); c = (one + shave).as_original(); kinds[c.original_id()] = 1; r = r - c
    parts = r.decompose(); big = [p for p in parts if p.volume() > .3]; print("pieces", len(parts), "kept", len(big), "bed m3", round(bed, 2), "shaved m3", round(sh, 2), "net", round(r.volume() - v, 2), before, "to", r.num_tri()); r = m.Manifold.batch_boolean(big, m.OpType.Add) if len(big) > 1 else big[0]
    R.save(m, r, kinds, dst, True, None); P, F, K = W.read(dst); open(dst, "wb").write(b"VMSH" + np.array([len(P), len(F)], "<u4").tobytes() + (P + o).astype("<f8").tobytes() + F.astype("<i4").tobytes() + K.astype("u1").tobytes() + np.zeros(len(F), "<i4").tobytes()); json.dump(rows, open(note, "w"), indent=1); [print(a) for a in rows]
    ray = W.Rays(P + o, F, box, 1); worst = []
    for a, b in zip(LINE, LINE[1:]):
        t = (b - a) / np.hypot(*(b - a)); n = np.array([-t[1], t[0]]); n = n if n[1] > 0 else -n
        for s in np.arange(0, np.hypot(*(b - a)), .2): p = a + t * s; worst += [(top(*(p + n * q)), *(p + n * q).round(1), q) for q in (.65, .9, 1.2, 1.5, 1.9) if p[0] < END - .6]
    worst.sort(reverse=True); print("highest rock on the lane side within 1.3 m of the face", [tuple(round(float(x), 2) for x in w) for w in worst[:4]])


if __name__ == "__main__": main()

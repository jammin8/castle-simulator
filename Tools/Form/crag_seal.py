import os, sys, json
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W, crag_blocks as C
G = 0.2
def main():
    now, keep, crag, x, dst, out = sys.argv[1:7]; files = sys.argv[7:]; x0, x1, z0, z1 = map(float, x.split(",")); H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); E = 3 - np.fromfile(keep, "u1").reshape(1153, 1025) / 40.0; low, high = nd.minimum_filter(H, 3), nd.maximum_filter(H, 3)
    X, Z = np.meshgrid(np.arange(x0 - 4, x1 + 4, G) + G / 2, np.arange(z0 - 4, z1 + 4, G) + G / 2, indexing="ij"); a, b = np.round((Z + 312) * 4).astype(int), np.round((X + 256) * 4).astype(int); land, lmin, lmax = H[a, b], low[a, b], high[a, b]; e = E[np.round((Z + 312) * 2).astype(int), np.round((X + 256) * 2).astype(int)]; D = C.far_from_walls(X, Z); own = (X > x0) & (X < x1) & (Z > z0) & (Z < z1); road = np.full(X.shape, 99.0)
    for l in open(crag):
        if l.startswith("road "):
            t = l.split(); q = np.array(t[4:], float).reshape(-1, 3)[:, [0, 2]]
            for p, r in zip(q, q[1:]):
                if max(p[0], r[0]) > x0 - 5 and min(p[0], r[0]) < x1 + 5 and max(p[1], r[1]) > z0 - 5 and min(p[1], r[1]) < z1 + 5: v = np.clip(((X - p[0]) * (r - p)[0] + (Z - p[1]) * (r - p)[1]) / max(1e-9, (r - p) @ (r - p)), 0, 1); road = np.minimum(road, np.hypot(X - p[0] - v * (r - p)[0], Z - p[1] - v * (r - p)[1]) - float(t[2]))
    zone = (D < 8.5); y0 = float(land[zone & own].min()) - 14; y = np.arange(y0, float(land[zone].max()) + 3, G) + G / 2; full = np.zeros((*X.shape, len(y)), bool); full |= ~zone[:, :, None] & (y < land[:, :, None]); full |= (e < 1.3)[:, :, None] & (y > lmin[:, :, None] - .3) & (y < lmax[:, :, None] + .1); mesh = [W.read(f) for f in files]; at = np.argwhere(zone)
    for P, F, _ in mesh:
        lo, hi = P.min(0), P.max(0); rays = W.Rays(P, F, np.array([[max(lo[0], x0 - 4.5), 0, max(lo[2], z0 - 4.5)], [min(hi[0], x1 + 4.5), 0, min(hi[2], z1 + 4.5)]]), 1)
        for i, j in at:
            if lo[0] < X[i, j] < hi[0] and lo[2] < Z[i, j] < hi[2]:
                h, up = rays.hits(X[i, j] + .0013, Z[i, j] + .0017, True)
                if len(h): full[i, j] |= (np.where(~up, 1, -1)[None] * (h[None] < y[:, None])).sum(1) > 0
    sky = ~(np.cumsum(full[:, :, ::-1], 2)[:, :, ::-1] > 0); sky &= (y > land[:, :, None] + .2) | (e > 1.3)[:, :, None]; blank = ~full.any(2) & zone; sky &= ~blank[:, :, None] | (y > land[:, :, None] + .2); print('columns with nothing in them', int((blank & (e > 1.5) & own).sum())); cur = np.argwhere(((e > .5) & (e < 1.25) & (D < 2.5) & own)[:, :, None] & (y < lmin[:, :, None] - .45) & ~full); g = np.arange(24) * np.pi / 12; ways = np.array([(np.cos(q), np.sin(q), s) for q in g for s in (-.45, -.15, 0, .2, .45, .8)]); seen = np.zeros(len(cur), int); shape = np.array(full.shape)
    for d in ways:
        live = np.arange(len(cur))
        for s in range(1, 56):
            q = np.round(cur[live] + d * s).astype(int); ok = ((q >= 0) & (q < shape)).all(1); live, q = live[ok], q[ok]; f = full[q[:, 0], q[:, 1], q[:, 2]]; live, q = live[~f], q[~f]; o = sky[q[:, 0], q[:, 1], q[:, 2]]; seen[live[o]] += 1; live = live[~o]
            if not len(live): break
    leak = np.zeros(full.shape, bool); k = cur[seen >= 2]; leak[k[:, 0], k[:, 1], k[:, 2]] = 1; lab, n = nd.label(leak, np.ones((3, 3, 3))); rep = []; use = np.zeros(full.shape, bool)
    for i, sl in enumerate(nd.find_objects(lab), 1):
        w = np.argwhere(lab[sl] == i) + [v.start for v in sl]; c = w.mean(0).round().astype(int); r = float(road[w[:, 0], w[:, 1]].min())
        if len(w) < 4: continue
        rep.append([len(w), round(float(X[c[0], c[1]]), 1), round(float(y[c[2]]), 1), round(float(Z[c[0], c[1]]), 1), round(float(np.ptp(w[:, 2]) * G + G), 1), round(r, 1)]); use[w[:, 0], w[:, 1], w[:, 2]] = 1
    rep.sort(reverse=True); print(os.path.basename(files[0]), "curtain", len(cur), "holes", len(rep), "voxels", sum(v[0] for v in rep), "worst (voxels, x, y, z, tall, from a way)", rep[:10]); json.dump(rep, open(out, "w"))
    if dst == "-": return
    use &= (road > 1.0)[:, :, None]; pts = np.argwhere(use); P, F, K = mesh[0]; s, kinds = R.solid(m, P, F, K); beds = C.Beds(); done = {}
    for i, j, h in pts:
        p = C.B @ np.array([X[i, j], y[h], Z[i, j]]); c = beds.key(p); b = beds.box(c); u = np.floor(p / .7).astype(int); q = np.stack([np.maximum(b[:, 0], [u[0] * .7, u[1] * .7, -1e9]), np.minimum(b[:, 1], [u[0] * .7 + .7, u[1] * .7 + .7, 1e9])], 1); top = float(land[i, j]) - .35; done[c, u[0], u[1]] = (q, min(top, done.get((c, u[0], u[1]), (0, 1e9))[1]))
    fill = []
    for (c, u, v), (q, top) in done.items():
        q = q + np.array([-.06, .06]); r = m.Manifold.hull_points((np.array([[q[0, i], q[1, j], q[2, k]] for i in (0, 1) for j in (0, 1) for k in (0, 1)]) @ C.B).astype(np.float32)).trim_by_plane((0, -1, 0), -top)
        if not r.is_empty(): fill.append(r)
    if fill:
        box = m.Manifold.cube([x1 - x0, 300, z1 - z0]).translate([x0, -150, z0]); q = (m.Manifold.batch_boolean(fill, m.OpType.Add) ^ box).as_original(); kinds[q.original_id()] = 1; before = s.num_tri(); s = s + q; print("filled", len(fill), "triangles", before, "to", s.num_tri(), s.status())
    R.save(m, s, kinds, dst, True, 0.0005)
if __name__ == "__main__": main()

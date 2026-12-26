import os, subprocess, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
from scipy.spatial import cKDTree
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import crag_rib as R, crag_ways as W, crag_one as O
def write(path, P, F, K): open(path, "wb").write(b"VMSH" + np.array([len(P), len(F)], "<u4").tobytes() + np.asarray(P, "<f8").tobytes() + np.asarray(F, "<i4").tobytes() + np.asarray(K, "u1").tobytes() + np.zeros(len(F), "<i4").tobytes())
def dense(pts, n=.08):
    pts = np.array(pts, float); d = np.r_[0, np.cumsum(np.hypot(*np.diff(pts[:, [0, 2]], axis=0).T))]; s = np.arange(0, d[-1], n); L = np.stack([np.interp(s, d, pts[:, k]) for k in range(3)], 1); L[:, [0, 2]] = nd.gaussian_filter1d(L[:, [0, 2]], .35 / n, axis=0, mode="nearest"); return s, L
def grid(L, wide, G=.11): xs = np.arange(L[:, 0].min() - wide, L[:, 0].max() + wide, G); zs = np.arange(L[:, 2].min() - wide, L[:, 2].max() + wide, G); return np.meshgrid(xs, zs, indexing="ij")
def noise(g, shape, k): r = nd.gaussian_filter(g.normal(size=shape), k); return r / r.std()
def near(L, s, xx, zz): t = np.gradient(L[:, [0, 2]], axis=0); t /= np.linalg.norm(t, axis=1)[:, None]; ds, ix = cKDTree(L[:, [0, 2]]).query(np.c_[xx.ravel(), zz.ravel()]); ds, ix = ds.reshape(xx.shape), ix.reshape(xx.shape); v = np.stack([xx, zz], -1) - L[ix][..., [0, 2]]; al = s[ix] + (v * t[ix]).sum(-1); side = v[..., 1] * t[ix][..., 0] - v[..., 0] * t[ix][..., 1]; end = np.where((ix == 0) | (ix == len(L) - 1), np.maximum(0, np.maximum(-al, al - s[-1])), 0); return ds, ix, al, side, end
def path(g, old, pts, half, floor=None, swing=.10, rise=.30, bank=1.6, depth=1.0, fillto=9.0, snap=True):
    s, L = dense(pts); y0 = L[:, 1]
    if snap: ray = W.Rays(*floor, np.array([L.min(0) - 1, L.max(0) + 1]), 1); got = np.array([np.median([v for v in (ray.floor(x, y, z) for x, y, z in ((a, b, c), (a + .25, b, c), (a, b, c + .25), (a - .25, b, c), (a, b, c - .25))) if v == v] or [b]) for a, b, c in L]); y0 = np.where(abs(got - y0) < .8, got, y0); y0 = nd.gaussian_filter1d(nd.median_filter(y0, 11), .5 / .08, mode="nearest")
    cut, lev = [0.0], [float(y0[:4].mean())]
    while cut[-1] < s[-1]: slope = abs(np.interp(cut[-1] + 1, s, y0) - lev[-1]); c = cut[-1] + (g.uniform(.45, .7) if slope > .35 else g.uniform(.7, 1.4)); n = float(np.interp(c + .3, s, y0)); d = float(np.clip(n - lev[-1], -rise, rise)); cut.append(c); lev.append(lev[-1] + (d if abs(d) > .06 else d * .5))
    xx, zz = grid(L, half + 1.6); ds, ix, al, side, end = near(L, s, xx, zz); y = np.full(xx.shape, lev[0]); warp = .07 * noise(g, xx.shape, 3)
    for c, d in zip(cut[1:], np.diff(lev)): y += d * np.clip((al + warp + g.normal(0, .2) * np.clip(side, -1, 1) - c) / .1 + .5, 0, 1)
    y += .014 * noise(g, xx.shape, 5); w = half + swing * noise(g, xx.shape, 10); out = np.maximum(0, np.abs(side) - w) + np.where(end > 0, ds, 0); far = out > 1.2; print("  path", round(s[-1], 1), "m, biggest step", np.abs(np.diff(lev)).max().round(2), "ends", round(lev[0], 2), round(lev[-1], 2), "strays", np.abs(np.interp(s, np.array(cut) + .3, lev) - y0).max().round(2))
    top = y + out * (bank + .5 * noise(g, xx.shape, 5)) + out ** 2 * 2.5; air = O.field(xx, zz, np.where(far, 60, top), 70.0).simplify(.05).as_original(); low = np.where(far, -60, y + .03 - out * 1.4 - out ** 2 * 3); fill = O.field(xx[::2, ::2], zz[::2, ::2], (low - depth)[::2, ::2], low[::2, ::2]).trim_by_plane((0, 1, 0), min(lev) - fillto * .2).simplify(.06).as_original(); return (old + fill) - air, [air, fill], L
def pocket(g, old, at, face, y, wide, reach, back=.0):
    d = np.array(face, float); d /= np.hypot(*d); a = np.array(at); xx, zz = np.meshgrid(np.arange(a[0] - reach - 1.5, a[0] + reach + 1.5, .12), np.arange(a[1] - reach - 1.5, a[1] + reach + 1.5, .12), indexing="ij"); f = (xx - a[0]) * d[0] + (zz - a[1]) * d[1]; e = (xx - a[0]) * d[1] - (zz - a[1]) * d[0]; o = np.maximum(0, np.abs(e) - wide * (.75 + .3 * np.clip(f / reach, 0, 1)) - .10 * noise(g, xx.shape, 4)); top = y - .22 * np.maximum(f, 0) + .05 * noise(g, xx.shape, 5) + o * 2.2 + np.maximum(0, back - f) * 30 + np.maximum(0, f - reach) * 2.5; air = O.field(xx, zz, np.minimum(top, 60), 70.0).simplify(.04).as_original(); return old - air, [air]
def swallow(g, old):
    bed = [(-69.6, 15.79, -108.23), (-69.02, 15.94, -108.71), (-68.63, 16.02, -109.03), (-68.43, 15.93, -109.18), (-68.2, 15.2, -109.34), (-68.02, 14.96, -109.47), (-67.6, 15.1, -109.76), (-67.35, 15.2, -109.93), (-66.95, 15.2, -110.24)]; water = [16.22, 16.21, 16.2, 16.08, 15.51, 15.42, 15.39, 15.375, 15.375]; s, L = dense(bed, .05); y = nd.gaussian_filter1d(L[:, 1], 2); L2 = np.interp(s, np.linspace(0, s[-1], len(s)), np.interp(L[:, 0], [b[0] for b in bed], water)); xx, zz = grid(L, 2.0, .09); ds, ix, al, side, end = near(L, s, xx, zz); lip = np.minimum(np.abs(side), 9); rimtop = np.maximum(L2[ix] + .2, 15.57) + .05 * np.abs(noise(g, xx.shape, 4)); b = y[ix] + np.clip((lip - .38) / .22, 0, 1) * (rimtop - y[ix]); rim = b - np.maximum(0, lip - 1.0) * 2.5 - np.maximum(0, end) * np.where(al > 0, 6, 1.5) - np.maximum(0, ds - 1.0) * 1.5; far = ds > 1.8; fill = O.field(xx, zz, np.where(far, -60, rim - 2.2), np.where(far, -60, rim) + .001).trim_by_plane((0, 1, 0), 12.6).simplify(.02).as_original()
    air0 = O.field(xx, zz, np.where((lip < .55) & (end < .3), y[ix] + np.clip((lip - .38) / .22, 0, 1) * .9, 60), 70.0).simplify(.02).as_original(); hx, hz = np.meshgrid(np.arange(-68.2, -64.0, .1), np.arange(-113.0, -108.8, .1), indexing="ij"); a = np.arctan2(hz + 110.9, hx + 66.1); r = np.hypot((hx + 66.1) / 1.05, (hz + 110.9) / .9) - .10 * np.sin(3 * a + 1) - .06 * np.sin(5 * a); hole = 12.12 + np.maximum(0, r - .72) * 6 + .05 * noise(g, hx.shape, 3); hole = np.where(r > 1.3, 60, hole); toward = np.hypot(hx + 67.0, (hz + 110.2) * 1.3); hole = np.where((toward < .75) & (r > .7) & (hx > -67.08), np.minimum(hole, 12.4 + np.maximum(0, r - .9) * 5), hole); air = O.field(hx, hz, hole, 70.0).simplify(.03).as_original(); base = m.Manifold.extrude(m.CrossSection.circle(1.5, 14), 1.0).rotate([-90, 0, 0]).translate([-66.1, 11.0, -110.9]).as_original(); return ((old + fill + base) - air0) - air, [fill, air0, air, base]
def boss(g, at, along, size, y):
    import crag_body as B; parts = []; n = 4; along = np.radians(along)
    for i in range(n): w = size[0] * g.uniform(.5, .75); h = size[1] * (1.5 + .5 * g.random()) * (1.0 if i in (1, 2) else .72); d = size[2] * g.uniform(.8, 1.1); t = (i / (n - 1) - .5) * size[0] * .75; b = B.boulder(g, w, h, d).rotate([float(g.normal(-7, 3)), 0, float(g.normal(9, 3))]).rotate([0, float(-np.degrees(along) + g.normal(0, 9)), 0]); q = b.bounding_box(); parts.append(b.translate([at[0] + t * np.cos(along) - (q[0] + q[3]) / 2, y - (q[4] - q[1]) * .5 - (q[1]) - .0, at[1] + t * np.sin(along) - (q[2] + q[5]) / 2]))
    return O.union(parts)
def main():
    side, src, chips, now, dst, dstchips = sys.argv[1:7]; g = np.random.default_rng(23)
    if side == "yard":
        H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); at = lambda x, z: float(H[round((z + 312) * 4), round((x + 256) * 4)]); out = [boss(g, (36.2, -98.75), 14, (4.4, 1.7, 2.3), at(36.2, -98) + .1), boss(g, (46.1, -15.2), 100, (3.4, 1.35, 1.9), at(45.2, -15.2) + .1)]; V, F = [], []; o = 0
        for b in out: q = b.to_mesh(); v = np.asarray(q.vert_properties)[:, :3]; print("boss", b.num_tri(), v.min(0).round(2), v.max(0).round(2)); V.append(v); F.append(np.asarray(q.tri_verts) + o); o += len(v)
        F = np.concatenate(F); write(dst, np.concatenate(V), F, np.ones(len(F))); return
    P, F, K = W.read(src); old, kinds = R.solid(m, P, F, K); r = old; new = []; clear = []; fl = (P, F)
    if side == "east":
        r, n, L = path(g, r, [(79.4, 2.2, -61.6), (79.65, 2.2, -63.4), (79.75, 2.12, -65.0), (80.3, 2.15, -66.6), (81.0, 2.25, -67.9), (81.5, 2.6, -69.2)], 1.32, swing=.05, snap=False); new += n; clear.append((L, 1.45))
        r, n, L = path(g, r, [(55.95, 10.4, -34.95), (56.41, 10.03, -36.21), (56.95, 9.41, -38.14), (57.66, 8.78, -40.01), (58.71, 7.83, -41.69), (59.6, 7.25, -42.75), (60.3, 7.1, -43.0)], .62, floor=fl, swing=.08); new += n; clear.append((L, .8))
    if side == "west": r, n = pocket(g, r, (-57.7, -40.2), (-.574, .82), 13.45, .85, 2.4); new += n
    if side == "south": r, n = pocket(g, r, (-17.0, -1.7), (-.84, .55), 8.85, .75, 2.6); new += n
    if side == "north": r, n = swallow(g, r); new += n; s, L = dense([(-69.6, 15, -108.2), (-67.4, 15, -109.9), (-66.1, 12, -110.9)]); clear.append((L, .95))
    for o in new: kinds[o.original_id()] = 1
    parts = r.decompose(); big = max(parts, key=lambda v: v.num_tri()); print(side, "triangles", old.num_tri(), "to", big.num_tri(), "loose off", len(parts) - 1, round(sum(p.volume() for p in parts) - big.volume(), 3)); R.save(m, big, kinds, dst, True, .0003); b = np.array([o.bounding_box() for o in new]); lo, hi = b[:, :3].min(0), b[:, 3:].max(0); print(subprocess.run([os.path.join(HERE, "../../Build/Form/tmp/rock_untangle"), dst, dst, str(lo[0]), str(hi[0]), str(lo[2]), str(hi[2])], capture_output=True, text=True, check=True).stdout.strip()); P, F, K = W.read(chips); lab = np.arange(len(P))
    while clear:
        n = lab.copy(); a = lab[F].min(1); [np.minimum.at(n, F[:, k], a) for k in range(3)]
        if (n == lab).all(): break
        lab = n
    hit = np.zeros(len(P), bool)
    for L, w in clear: hit |= (cKDTree(L).query(P)[0] < w + .3) & (cKDTree(L[:, [0, 2]]).query(P[:, [0, 2]])[0] < w)
    keep = ~np.isin(lab[F[:, 0]], np.unique(lab[hit])); print("stones off", int((~keep).sum()), "triangles"); write(dstchips, P, F[keep], K[keep])
if __name__ == "__main__": main()

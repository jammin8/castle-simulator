import os, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W, crag_body as B
num = lambda k, d: float(os.environ.get(k, d))


def main():
    src, dst, ground, zone, seed = sys.argv[1:6]; x0, x1, z0, z1 = map(float, zone.split(",")); spare = [tuple(map(float, q.split(","))) for q in sys.argv[6:]]; v = num("VOX", .12); reach = num("REACH", .9); g = np.random.default_rng(int(seed)); GR = np.load(ground)["G"].astype(float); P, F, K = W.read(src); c = P[F]; box = np.array([[x0 - 1, 0, z0 - 1], [x1 + 1, 0, z1 + 1]]); near = (c[:, :, 0].max(1) > x0 - 1) & (c[:, :, 0].min(1) < x1 + 1) & (c[:, :, 2].max(1) > z0 - 1) & (c[:, :, 2].min(1) < z1 + 1); ray = W.Rays(P, F[near], box, 1)
    xs, zs = np.arange(x0, x1, v) + .0131, np.arange(z0, z1, v) + .0171; X, Z = np.meshgrid(xs, zs, indexing="ij"); G = nd.map_coordinates(GR, [(Z + 312) * 4, (X + 256) * 4], order=1); top = np.full(X.shape, -99.0); runs = {}
    for i, x in enumerate(xs):
        for j, z in enumerate(zs):
            h, u = ray.hits(x, z, True); runs[i, j] = (np.asarray(h), np.asarray(u)); top[i, j] = max(h) if len(h) else -99
    y0, y1 = G.min() - 1.5, max(top.max(), G.max()) + 1.6; ys = np.arange(y0, y1, v); occ = np.zeros((len(xs), len(ys), len(zs)), bool)
    for (i, j), (h, u) in runs.items():
        if len(h): occ[i, :, j] = (np.where(u, -1, 1)[None] * (h[None] > ys[:, None])).sum(1) != 0
    rise = ys[None, :, None] - G[:, None, :]; earth = rise < 0; full = occ | earth; r = reach / v; pad = int(r) + 2; big = np.pad(full, pad, mode="edge"); grown = nd.distance_transform_edt(~big) <= r; shut = (nd.distance_transform_edt(grown) > r)[pad:-pad, pad:-pad, pad:-pad]; edge = np.minimum.reduce([X - x0, x1 - X, Z - z0, z1 - Z]); road = np.full(X.shape, 99.0); level = np.zeros(X.shape)
    for l in open(os.environ.get("ROADS", "Build/Form/try/crag.txt")):
        if not l.startswith("road "): continue
        t = l.split(); q = np.array(t[4:], float).reshape(-1, 3)
        for a, b in zip(q, q[1:]):
            if max(a[0], b[0]) < x0 - 4 or min(a[0], b[0]) > x1 + 4 or max(a[2], b[2]) < z0 - 4 or min(a[2], b[2]) > z1 + 4: continue
            k = np.clip(((X - a[0]) * (b - a)[0] + (Z - a[2]) * (b - a)[2]) / max(1e-9, (b - a)[0] ** 2 + (b - a)[2] ** 2), 0, 1); d = np.hypot(X - a[0] - k * (b - a)[0], Z - a[2] - k * (b - a)[2]) - float(t[2]) / 2; level = np.where(d < road, a[1] + k * (b - a)[1], level); road = np.minimum(road, d)
    held = np.zeros(X.shape, bool)
    for a, b, p, q in spare: held |= (X > a) & (X < b) & (Z > p) & (Z < q)
    lane = (road < .6)[:, None, :] & (ys[None, :, None] < level[:, None, :] + 2.6) & (ys[None, :, None] > level[:, None, :] - .3)
    new = shut & ~full & (rise > .38) & ~lane & (edge > .5)[:, None, :] & ~held[:, None, :]; lab, n = nd.label(new); sizes = np.bincount(lab.ravel()); new &= (sizes > .03 / v ** 3)[lab]; depth = nd.distance_transform_edt(occ); root = occ & (depth > 1.6) & (nd.distance_transform_edt(~new) < 4.5); body = new | root; print("gaps filled", round(new.sum() * v ** 3, 1), "m3")
    A = nd.gaussian_filter(np.where(body, 1, -1).astype(np.float32), .7); A[[0, -1]] = -1; A[:, [0, -1]] = -1; A[:, :, [0, -1]] = -1; mat = np.array([[v, 0, 0, xs[0]], [0, v, 0, ys[0]], [0, 0, v, zs[0]]]); parts = pieces(A, mat, int(num("TRI", 60000)))
    old, kinds = R.solid(m, P, F, K); fill = m.Manifold.batch_boolean(parts, m.OpType.Add).as_original(); kinds[fill.original_id()] = 1; work = old + fill; solid = occ | new; shown = solid & (nd.binary_dilation(~solid & ~earth)) & (rise > .3) & (edge > .4)[:, None, :] & ~held[:, None, :]; I = np.argwhere(shown); pts = np.stack([xs[I[:, 0]], ys[I[:, 1]], zs[I[:, 2]]], 1); D = nd.gaussian_filter(solid.astype(np.float32), 1.8); N = -np.stack([np.gradient(D, axis=k)[tuple(I.T)] for k in range(3)], 1); N /= np.linalg.norm(N, axis=1)[:, None] + 1e-9
    bed = B.bed; face = B.unit(B.face - bed * (B.face @ bed)); side = np.cross(bed, face); turn = np.radians(num("TURN", 0)); face, side = face * np.cos(turn) + side * np.sin(turn), side * np.cos(turn) - face * np.sin(turn); M = np.stack([face, bed, side]); q = pts @ M.T
    def cuts(lo, hi, a, b): l = [lo - 1]; [l.append(l[-1] + float(np.exp(g.uniform(np.log(a), np.log(b))))) for _ in iter(lambda: l[-1] < hi + 1, False)]; return np.array(l)
    beds = cuts(q[:, 1].min(), q[:, 1].max(), .3, 1.5); at = np.searchsorted(beds, q[:, 1]); bites = []; bare = 0
    for k in np.unique(at):
        w = np.flatnonzero(at == k); tall = beds[k] - beds[k - 1]; e1, e2 = cuts(q[w, 0].min(), q[w, 0].max(), max(.7, tall * .8), 2.4 + tall), cuts(q[w, 2].min(), q[w, 2].max(), max(.7, tall * .8), 2.8 + tall); a, b = np.searchsorted(e1, q[w, 0]), np.searchsorted(e2, q[w, 2])
        for key in np.unique(a * 1000 + b):
            s = w[a * 1000 + b == key]
            if len(s) < 12: continue
            mean = N[s].mean(0); mean /= np.linalg.norm(mean) + 1e-9; axes = np.array([face, -face, side, -side, bed]); score = axes @ mean + np.array([0, 0, 0, 0, -.12]) + g.normal(0, .08, 5); n = axes[score.argmax()]; n = B.unit(n + g.normal(0, .07, 3)); h = pts[s] @ n; high = h.max()
            if g.random() < .12: bare += 1; continue
            d = np.percentile(h, g.uniform(35, 80)); d = max(d, high - num("DEEP", .75)); i, j = key // 1000, key % 1000; lo = np.array([e1[i - 1], beds[k - 1], e2[j - 1]]) - .012; hi = np.array([e1[i], beds[k], e2[j]]) + .012; c8 = np.array([[(lo, hi)[p][0], (lo, hi)[y][1], (lo, hi)[t][2]] for p in (0, 1) for y in (0, 1) for t in (0, 1)]) @ M; b_ = m.Manifold.hull_points(c8.astype(np.float32)).trim_by_plane(tuple(float(t) for t in n), float(d))
            if not b_.is_empty(): bites.append(b_)
    bite = m.Manifold.batch_boolean(bites, m.OpType.Add); s = slice(None, None, 2); Xc, Zc = np.meshgrid(np.r_[x0 - 3, xs[::3], x1 + 3], np.r_[z0 - 3, zs[::3], z1 + 3], indexing="ij"); near_ = lambda A: nd.map_coordinates(A, [np.clip((Xc - xs[0]) / v, 0, len(xs) - 1), np.clip((Zc - zs[0]) / v, 0, len(zs) - 1)], order=1); safe = nd.maximum_filter(near_(G), 3) + .22; way = near_(road) < .9; safe = np.where(way, np.maximum(safe, near_(level) + .12), safe); safe = np.where((near_(edge) < .3) | (near_(held.astype(float)) > .1), 90, safe); import crag_one as O; bite = (bite ^ O.field(Xc, Zc, np.minimum(safe, 90), 95.0)).as_original(); kinds[bite.original_id()] = 1; r_ = work - bite; print("beds", len(beds), "bites", len(bites), "left as is", bare, "taken off", round(work.volume() - r_.volume(), 1), "m3", r_.status()); keep = [p for p in r_.decompose() if p.volume() > 50]; r_ = keep[0] if len(keep) == 1 else m.Manifold.batch_boolean(keep, m.OpType.Add); R.save(m, r_, kinds, dst, True, .0004); print(old.num_tri(), "to", r_.num_tri())


def pieces(A, mat, count):
    import subprocess, tempfile
    fd, a = tempfile.mkstemp(suffix=".vox"); os.close(fd); b = a + ".out"
    with open(a, "wb") as f: f.write(np.array(A.shape, "<i4").tobytes()); f.write(mat.astype("<f8").tobytes()); f.write(A.astype("<f4").tobytes())
    tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Build/Form/tmp/rock_mesh"); print(subprocess.run([tool, a, b, str(count), "1"], capture_output=True, text=True, check=True).stdout.strip()[:200]); raw = open(b, "rb").read(); os.remove(a); os.remove(b); n = np.frombuffer(raw, "<i4", 2); P = np.frombuffer(raw, "<f8", n[0] * 3, 8).reshape(-1, 3); T = np.frombuffer(raw, "<i4", n[1] * 3, 8 + n[0] * 24).reshape(-1, 3)
    for t in (T, T[:, ::-1]):
        M = m.Manifold(m.Mesh64(P, t.astype("u8")))
        if M.status() == m.Error.NoError and M.volume() > 0: return [p for p in M.decompose() if p.volume() > .02]
    raise SystemExit("fill failed " + str(M.status()))


if __name__ == "__main__": main()

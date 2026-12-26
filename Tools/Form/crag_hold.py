import sys, json
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from scipy import ndimage as nd
from scipy.spatial import cKDTree
S = 0.1; SKEW = (0.150 / 0.980, -0.130 / 0.980); SIDE = 32; LAP = 3
def read(path):
    b = open(path, "rb").read(); n, t = np.frombuffer(b, "<u4", 2, 4); return np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3), np.frombuffer(b, "<i4", 3 * t, 12 + 24 * int(n)).reshape(-1, 3)
def solid(P, F, x0, z0, nx, nz):
    Q = P.copy(); Q[:, 1] += SKEW[0] * P[:, 0] + SKEW[1] * P[:, 2]; T = Q[F]; lo, hi = T.min(1), T.max(1); k = (hi[:, 0] > x0) & (lo[:, 0] < x0 + nx * S) & (hi[:, 2] > z0) & (lo[:, 2] < z0 + nz * S); T, lo, hi = T[k], lo[k], hi[k]
    if not len(T): return None, 0
    ox, oz = x0 + 0.0471, z0 + 0.0533; a = np.maximum(np.ceil((lo[:, 0] - ox) / S), 0).astype(int); b = np.minimum(np.floor((hi[:, 0] - ox) / S), nx - 1).astype(int); c = np.maximum(np.ceil((lo[:, 2] - oz) / S), 0).astype(int); d = np.minimum(np.floor((hi[:, 2] - oz) / S), nz - 1).astype(int)
    w, h = np.maximum(b - a + 1, 0), np.maximum(d - c + 1, 0); n = w * h; t = np.repeat(np.arange(len(T)), n); o = np.arange(len(t)) - np.repeat(np.cumsum(n) - n, n); i, j = a[t] + o % np.maximum(w[t], 1), c[t] + o // np.maximum(w[t], 1); x, z = ox + i * S, oz + j * S
    A, B, C = T[t, 0], T[t, 1], T[t, 2]; det = (B[:, 0] - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (B[:, 2] - A[:, 2]); ok = np.abs(det) > 1e-12; det = np.where(ok, det, 1)
    u = ((x - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (z - A[:, 2])) / det; v = ((B[:, 0] - A[:, 0]) * (z - A[:, 2]) - (x - A[:, 0]) * (B[:, 2] - A[:, 2])) / det; ok &= (u >= 0) & (v >= 0) & (u + v < 1); y = A[:, 1] + u * (B[:, 1] - A[:, 1]) + v * (C[:, 1] - A[:, 1])
    i, j, y, up = i[ok], j[ok], y[ok], det[ok] < 0; y0 = np.floor(T[:, :, 1].min()) - 0.5; ny = int((T[:, :, 1].max() - y0) / S) + 4; V = np.zeros((ny + 1, nz, nx), np.int8); m = np.ceil((y - y0) / S - 0.5).astype(int)
    np.add.at(V, (np.clip(m, 0, ny), j, i), np.where(up, -1, 1).astype(np.int8)); return np.cumsum(V, 0, dtype=np.int8)[:ny] > 0, y0
def around(p, c):
    if len(p) < 3: return False
    g = np.arange(24) * np.pi / 12; return bool(((p - c) @ np.c_[np.cos(g), np.sin(g)].T).max(0).min() > -0.02)
def tile(job):
    path, x0, z0, box = job; P, F = read(path); n = int((SIDE + 2 * LAP) / S); V, y0 = solid(P, F, x0 - LAP, z0 - LAP, n, n)
    if V is None: return [], [], []
    X, Z = x0 - LAP + 0.05 + S * np.arange(n), z0 - LAP + 0.05 + S * np.arange(n); own = lambda x, z: (x >= max(x0, box[0] + 1)) & (x < min(x0 + SIDE, box[1] - 1)) & (z >= max(z0, box[2] + 1)) & (z < min(z0 + SIDE, box[3] - 1)); mine = own(X[None, :], Z[:, None])
    tall = np.zeros(V.shape, np.int16); run = np.zeros((n, n), np.int16); gap = np.zeros(V.shape, np.int16)
    for k in range(V.shape[0] - 1, -1, -1): run = np.where(V[k], run + 1, 0).astype(np.int16); tall[k] = run
    run[:] = -30000
    for k in range(V.shape[0]): run = np.where(V[k], 0, run + 1).astype(np.int16); gap[k] = run
    roofs = []
    for k in range(2, V.shape[0]):
        R = V[k] & ~V[k - 1] & mine & (gap[k - 1] >= 2)
        if not R.any(): continue
        D = nd.distance_transform_edt(~V[k - 1]) * S; j, i = np.nonzero(R); roofs.append(np.c_[X[i], y0 + S * k - SKEW[0] * X[i] - SKEW[1] * Z[j], Z[j], D[j, i], tall[k, j, i] * S, gap[k - 1, j, i] * S])
    core = nd.binary_erosion(V, iterations=1); L, m = nd.label(core); count = np.bincount(L.ravel()); big = np.argmax(np.r_[0, count[1:]]) if m else 0; loose = []; tested = []
    for q, w in enumerate(nd.find_objects(L), 1):
        if q == big or w is None or count[q] < 3 or count[q] > 60000: continue
        a = tuple(slice(max(0, s.start - 3), s.stop + 3) for s in w); body = L[a] == q; here = V[a]; others = (L[a] > 0) & ~body
        for _ in range(2): body = nd.binary_dilation(body) & here & ~others
        size = np.cbrt(body.sum()) * S
        if size < 0.3: continue
        k, j, i = np.nonzero(body); cx, cz, cy = X[a[2].start + i].mean(), Z[a[1].start + j].mean(), k.mean()
        if not own(cx, cz): continue
        rest = here & ~body; pad = np.pad(rest, 1); B = np.pad(body, 1); under = B & np.roll(pad, 1, 0); kk, jj, ii = np.nonzero(under); pts = np.c_[X[np.clip(a[2].start + ii - 1, 0, n - 1)], Z[np.clip(a[1].start + jj - 1, 0, n - 1)]]
        touch = sum((B & np.roll(pad, s, x)).sum() for x in (0, 1, 2) for s in (1, -1)); skin = sum((B & ~np.roll(B, s, x)).sum() for x in (0, 1, 2) for s in (1, -1)); kind = 0 if around(pts, np.array([cx, cz])) else 1 if touch > 0.30 * skin else 2
        tested.append((kind, size)); 
        if kind == 2: loose.append((round(size, 2), round(cx, 1), round(y0 + S * (a[0].start + cy) - SKEW[0] * cx - SKEW[1] * cz, 1), round(cz, 1), round(float(touch / skin), 2)))
    return [np.concatenate(roofs)] if roofs else [], loose, tested
def lines(P, F, box):
    A, B, C = P[F[:, 0]], P[F[:, 1]], P[F[:, 2]]; N = np.cross(B - A, C - A); N /= np.maximum(np.linalg.norm(N, axis=1), 1e-12)[:, None]; E = np.sort(np.vstack([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]), axis=1); t = np.tile(np.arange(len(F)), 3); o = np.lexsort((E[:, 1], E[:, 0])); E, t = E[o], t[o]; same = np.flatnonzero((E[1:] == E[:-1]).all(1)); e, a, b = E[same], t[same], t[same + 1]; sharp = (N[a] * N[b]).sum(1) < np.cos(np.radians(32)); e = e[sharp]
    p, q = P[e[:, 0]], P[e[:, 1]]; l = np.linalg.norm(q - p, axis=1); n = np.ceil(l / 0.08).astype(int); k = np.repeat(np.arange(len(e)), n); f = (np.arange(len(k)) - np.repeat(np.cumsum(n) - n, n) + 0.5) / n[k]; C = p[k] + (q - p)[k] * f[:, None]; C = C[(C[:, 0] > box[0] + 1) & (C[:, 0] < box[1] - 1) & (C[:, 2] > box[2] + 1) & (C[:, 2] < box[3] - 1)]
    tree = cKDTree(C); rng = np.random.default_rng(4); found = []; seed = rng.choice(len(C), min(len(C), 9000), replace=False)
    for part in np.array_split(seed, 9):
        a = np.repeat(part, 50); ball = C[a] + rng.normal(size=(len(a), 3)) * np.array([2.2, 0.5, 2.2]); d, b = tree.query(ball, distance_upper_bound=0.5); k = np.isfinite(d); a, b = a[k], b[k]; u = C[b] - C[a]; l = np.linalg.norm(u, axis=1); k = (l > 2) & (l < 5); a, u = a[k], u[k] / l[k][:, None]
        good = np.ones(len(a), bool)
        for f in np.linspace(0.2, 2.6, 13): d, _ = tree.query(C[a] + u * f, distance_upper_bound=0.10); good &= np.isfinite(d) & (d < 0.07)
        a, u = a[good], u[good]; reach = np.zeros((len(a), 2))
        for s, sign in enumerate((1, -1)):
            live = np.arange(len(a)); miss = np.zeros(len(a)); f = 0.0
            while len(live) and f < 40:
                f += 0.2; d, _ = tree.query(C[a[live]] + u[live] * f * sign, distance_upper_bound=0.12); hit = d < 0.08; miss[live] = np.where(hit, 0, miss[live] + 1); reach[live[hit], s] = f; live = live[miss[live] < 4]
        found += [(reach[i].sum(), *(C[a[i]] + u[i] * (reach[i, 0] - reach[i, 1]) / 2), *u[i]) for i in range(len(a))]
    found.sort(key=lambda v: -v[0]); keep = []
    for v in found:
        if v[0] < 5: break
        m, u = np.array(v[1:4]), np.array(v[4:])
        if all(np.linalg.norm(m - w[1] - np.dot(m - w[1], w[2]) * w[2]) > 0.35 or abs(np.dot(m - w[1], w[2])) > w[0] / 2 + 0.5 or abs(np.dot(u, w[2])) < 0.95 for w in keep): keep.append((v[0], m, u))
    return keep
if __name__ == "__main__":
    path = sys.argv[1]; P, F = read(path); lo, hi = P.min(0), P.max(0); box = (lo[0], hi[0], lo[2], hi[2]); jobs = [(path, x, z, box) for x in np.arange(lo[0], hi[0], SIDE) for z in np.arange(lo[2], hi[2], SIDE)]
    with ProcessPoolExecutor(3) as pool: got = list(pool.map(tile, jobs))
    roof = np.concatenate([r for g in got for r in g[0]]) if any(g[0] for g in got) else np.zeros((0, 6)); loose = sorted([l for g in got for l in g[1]], reverse=True); tested = [t for g in got for t in g[2]]
    d, t, g = roof[:, 3], roof[:, 4], roof[:, 5]; far = (d > t / 3 + 0.1) & (d > 0.25); long_ = lines(P, F, box)
    print(f"undersides {len(roof) * S * S:.0f} m2; free depth middle {np.median(d):.2f}, worst tenth {np.percentile(d, 90):.2f}, worst hundredth {np.percentile(d, 99):.2f} m; deeper than a third of the thickness {far.mean():.1%} ({far.sum() * S * S:.1f} m2), deeper than half a metre {np.mean(d > 0.5):.1%}")
    seen = []
    for i in np.argsort(-d * far):
        if not far[i] or len(seen) >= 8: break
        if all(np.hypot(roof[i, 0] - roof[j, 0], roof[i, 2] - roof[j, 2]) > 3 for j in seen): seen.append(i); print(f"  roof ({roof[i, 0]:.1f}, {roof[i, 1]:.1f}, {roof[i, 2]:.1f}) free {d[i]:.2f} m, thick {t[i]:.2f}, gap {g[i]:.2f}")
    print(f"blocks over 30 cm joined only by necks under 20 cm: {len(tested)}; rest {sum(k == 0 for k, _ in tested)}, held {sum(k == 1 for k, _ in tested)}, loose {len(loose)}"); [print("  loose", *l) for l in loose[:10]]
    print("straight sharp edges over 5 m:", len(long_), "over 8 m:", sum(v[0] > 8 for v in long_), "over 12 m:", sum(v[0] > 12 for v in long_), "longest", round(long_[0][0], 1) if long_ else 0); [print(f"  {v[0]:.1f} m at ({v[1][0]:.1f}, {v[1][1]:.1f}, {v[1][2]:.1f})") for v in long_[:8]]

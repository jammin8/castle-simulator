import sys, os, json, numpy as np, manifold3d as m
from scipy import ndimage as nd
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_hold as hold
S, SKEW = hold.S, hold.SKEW
def read(path):
    b = open(path, "rb").read(); n, t = (int(v) for v in np.frombuffer(b, "<u4", 2, 4)); o = 12 + 24 * n; return np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3).copy(), np.frombuffer(b, "<i4", 3 * t, o).reshape(-1, 3).copy(), np.frombuffer(b, "u1", t, o + 12 * t).copy()
def write(path, P, F, K):
    with open(path + ".new", "wb") as f: f.write(b"VMSH" + np.array([len(P), len(F)], "<u4").tobytes() + P.astype("<f8").tobytes() + F.astype("<i4").tobytes() + K.astype("u1").tobytes() + np.zeros(len(F), "<i4").tobytes())
    os.replace(path + ".new", path)
def solid(P, F): return m.Manifold(m.Mesh64(P.copy(), F.astype("u8")))
def bodies(P, F, at, lo):
    size, x, y, z = at[:4]; r = round(max(1.6, 1.1 * size + 1.0), 1); x = lo[0] + S * round((x - lo[0]) / S); z = lo[1] + S * round((z - lo[1]) / S); n = int(2 * r / S); V, y0 = hold.solid(P, F, x - r, z - r, n, n)
    if V is None: return None
    k0 = max(0, int((y + SKEW[0] * x + SKEW[1] * z - y0) / S - n / 2)); V = V[k0:k0 + n]; y0 += k0 * S; core = nd.binary_erosion(V, iterations=1); L, c = nd.label(core)
    if not c: return None
    k, j, i = np.nonzero(L); q = L[k, j, i]; count = np.bincount(q); mean = lambda w: np.bincount(q, weights=w) / np.maximum(1, count); X, Z = x - r + (i + .5) * S, z - r + (j + .5) * S; near = np.sqrt((mean(X) - x) ** 2 + (mean(Z) - z) ** 2 + (mean(y0 + (k + .5) * S - SKEW[0] * X - SKEW[1] * Z) - y) ** 2); near[count < 3] = 99; near[0] = 99; q = int(np.argmin(near)); body = L == q; other = (L > 0) & ~body
    if near[q] > 0.3 * size + 0.15: return None
    for _ in range(2): body = nd.binary_dilation(body) & V & ~other
    rest = V & ~body; reach = nd.binary_dilation(body, iterations=1) & ~rest; g = nd.gaussian_filter(reach.astype(float), 0.7) - 0.42; g[[0, -1]] = -1; g[:, [0, -1]] = -1; g[:, :, [0, -1]] = -1; kk, jj, ii = np.nonzero(reach); a = np.array([ii.min(), jj.min(), kk.min()]) - 2; b = np.array([ii.max(), jj.max(), kk.max()]) + 3
    def value(X, Y, Z):
        u, v, w = X / S - .5, Z / S - .5, Y / S - .5; i, j, k = int(np.floor(u)), int(np.floor(v)), int(np.floor(w))
        if i < 0 or j < 0 or k < 0 or i + 1 >= g.shape[2] or j + 1 >= g.shape[1] or k + 1 >= g.shape[0]: return -1.0
        u -= i; v -= j; w -= k; c = g[k:k + 2, j:j + 2, i:i + 2]; c = c[0] * (1 - w) + c[1] * w; c = c[0] * (1 - v) + c[1] * v; return float(c[0] * (1 - u) + c[1] * u)
    s = m.Manifold.level_set(value, [a[0] * S, a[2] * S, a[1] * S, b[0] * S, b[2] * S, b[1] * S], 0.10, 0.0); q_ = s.to_mesh64(); W = np.asarray(q_.vert_properties, float)[:, :3].copy(); W[:, 0] += x - r; W[:, 2] += z - r; W[:, 1] += y0 - SKEW[0] * W[:, 0] - SKEW[1] * W[:, 2]
    return solid(W, np.asarray(q_.tri_verts)), body.sum() * S ** 3
def free(P, F, K, spots, lo):
    rock = solid(P, F); was = rock.volume(); parts = len(rock.decompose()); gone = 0
    for at in spots:
        if not (P[:, 0].min() < at[1] < P[:, 0].max() and P[:, 2].min() < at[3] < P[:, 2].max()): continue
        got = bodies(P, F, at, lo)
        if got is None: print("  not found", at); continue
        rock = rock - got[0]; gone += 1
    if not gone: return P, F, K
    keep = [p for p in rock.decompose() if p.volume() > 0.03]; M = [p.to_mesh64() for p in keep]; V = [np.asarray(q.vert_properties, float)[:, :3] for q in M]; o = np.cumsum([0] + [len(v) for v in V]); T = np.vstack([np.asarray(q.tri_verts).astype("i4") + k for q, k in zip(M, o)]).astype("i4"); V = np.vstack(V); new = solid(V, T); C = V[T].mean(1); N = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]]); up = N[:, 1] / np.maximum(1e-12, np.linalg.norm(N, axis=1)); d, i = cKDTree(P[F].mean(1)).query(C)
    print(f"loose: {gone} taken away, volume {was:.1f} to {new.volume():.1f}, pieces {parts} to {len(keep)}, triangles {len(F)} to {len(T)}, {new.status()}"); return V, T, np.where(d < 0.2, K[i], np.where(up > 0.72, 1, 0)).astype("u1")
def reach(P, F, q):
    A, B, C = P[F[:, 0]], P[F[:, 1]], P[F[:, 2]]; d0, _ = cKDTree(q[:, [0, 2]]).query(((A + B + C) / 3)[:, [0, 2]], distance_upper_bound=0.9); k = np.isfinite(d0); A, B, C = A[k], B[k], C[k]; rng = np.random.default_rng(3); area = np.linalg.norm(np.cross(B - A, C - A), axis=1) / 2; n = np.minimum(np.ceil(area / 0.0009).astype(int), 4000); t = np.repeat(np.arange(len(A)), n); r, s = np.sqrt(rng.random(len(t))), rng.random(len(t)); cloud = A[t] * (1 - r)[:, None] + B[t] * (r * (1 - s))[:, None] + C[t] * (r * s)[:, None]; d, i = cKDTree(cloud).query(q, k=16); best = d[:, 0].copy()
    for w in range(16):
        a, b, c = A[t[i[:, w]]], B[t[i[:, w]]], C[t[i[:, w]]]; n_ = np.cross(b - a, c - a); n_ /= np.maximum(1e-12, np.linalg.norm(n_, axis=1))[:, None]; h = ((q - a) * n_).sum(1); f = q - n_ * h[:, None]; ins = np.ones(len(q), bool)
        for u, v in ((a, b), (b, c), (c, a)):
            ins &= (np.cross(v - u, f - u) * n_).sum(1) >= -1e-9; e = v - u; o = np.clip(((q - u) * e).sum(1) / np.maximum(1e-12, (e * e).sum(1)), 0, 1); best = np.minimum(best, np.linalg.norm(q - u - e * o[:, None], axis=1))
        best = np.where(ins, np.minimum(best, np.abs(h)), best)
    return best
def field(now, keep):
    E = 3 - np.fromfile(keep, "u1").reshape(1153, 1025) / 40.0; top = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049)
    def at(G, x, z, s): u, v = (x + 256) * s, (z + 312) * s; i, j = np.clip(u.astype(int), 0, G.shape[1] - 2), np.clip(v.astype(int), 0, G.shape[0] - 2); u = u - i; v = v - j; return (G[j, i] * (1 - u) + G[j, i + 1] * u) * (1 - v) + (G[j + 1, i] * (1 - u) + G[j + 1, i + 1] * u) * v
    return E, lambda x, z: at(E, x, z, 2) - 1, lambda x, z: at(top, x, z, 4)
def edge(P, E, g):
    run = []; lo, hi = P.min(0) + 0.5, P.max(0) - 0.5
    for u, v in ((1, 0), (0, 1)): a, b = E[:1153 - v, :1025 - u], E[v:, u:]; j, i = np.nonzero((a > 1) != (b > 1)); f = (1 - a[j, i]) / (b[j, i] - a[j, i]); run.append(np.c_[(i + f * u) * .5 - 256, (j + f * v) * .5 - 312])
    q = np.vstack(run); q = q[(q[:, 0] > lo[0]) & (q[:, 0] < hi[0]) & (q[:, 1] > lo[2]) & (q[:, 1] < hi[2])]; return np.c_[q[:, 0], g(q[:, 0], q[:, 1]), q[:, 1]]
def sheet(x, z, a, b):
    d, w = x.shape; n = w * d; V = np.vstack([np.c_[x.ravel(), b.ravel(), z.ravel()], np.c_[x.ravel(), a.ravel(), z.ravel()]]); k = (np.arange(d - 1)[:, None] * w + np.arange(w - 1)).ravel(); T = [np.c_[k, k + w, k + 1], np.c_[k + 1, k + w, k + w + 1], np.c_[n + k, n + k + 1, n + k + w], np.c_[n + k + 1, n + k + w + 1, n + k + w]]
    r = np.r_[np.arange(w), np.arange(1, d) * w + w - 1, (d - 1) * w + np.arange(w - 2, -1, -1), np.arange(d - 2, 0, -1) * w]; c = np.roll(r, -1); T += [np.c_[r, c, n + r], np.c_[c, n + c, n + r]]; return solid(V, np.vstack(T))
def patch(P, F, K, now, keep):
    E, e, g = field(now, keep); q = edge(P, E, g); d = reach(P, F, q); spots = []
    for k in np.argsort(-d):
        if d[k] < 0.03: break
        if all(np.hypot(*(q[k] - o)[[0, 2]]) > 0.6 for o in spots): spots.append(q[k])
    if not spots: return P, F, K
    rock = solid(P, F); rng = np.random.default_rng(11); add, off = [], []
    for o in spots:
        a = np.arange(-1.32, 1.33, 0.22); x, z = np.meshgrid(o[0] + a, o[2] + a); x = x + rng.uniform(-.05, .05, x.shape); z = z + rng.uniform(-.05, .05, x.shape); v, y = e(x, z), g(x, z); r = nd.gaussian_filter(rng.normal(size=x.shape), 1.0) * 2.6; away = 2.6 * np.maximum(0, np.hypot(x - o[0], z - o[2]) - 0.6 - 0.12 * r); s = 1.1 + 0.5 * r; f = np.maximum(0, np.abs(v) - 0.03)
        t = y - 0.002 - np.where(v > 0, f * np.maximum(0.5, s), f * 0.9) - away; b = y - 1.1; add.append(sheet(x, z, b, np.maximum(t, b + 0.02))); t = y + 0.002 + f * np.where(v > 0, np.maximum(0.7, s + 0.4), 0.0) + away; off.append(sheet(x, z, np.minimum(t, y + 2.4), np.full(x.shape, y.max() + 2.6)))
    new = (rock + m.Manifold.batch_boolean(add, m.OpType.Add)) - m.Manifold.batch_boolean(off, m.OpType.Add); parts = [p for p in new.decompose() if p.volume() > 0.03]; M = [p.to_mesh64() for p in parts]; V = [np.asarray(p.vert_properties, float)[:, :3] for p in M]; o = np.cumsum([0] + [len(v) for v in V]); T = np.vstack([np.asarray(p.tri_verts).astype("i4") + k for p, k in zip(M, o)]).astype("i4"); V = np.vstack(V); C = V[T].mean(1); d, i = cKDTree(P[F].mean(1)).query(C); print(f"rim spots mended {len(spots)}, volume {rock.volume():.1f} to {new.volume():.1f}, triangles {len(F)} to {len(T)}"); return V, T, np.where(d < 0.2, K[i], 8).astype("u1")
def rim(P, F, K, now, keep):
    E = 3 - np.fromfile(keep, "u1").reshape(1153, 1025) / 40.0; top = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049)
    def at(G, x, z, s): u, v = (x + 256) * s, (z + 312) * s; i, j = np.clip(u.astype(int), 0, G.shape[1] - 2), np.clip(v.astype(int), 0, G.shape[0] - 2); u = u - i; v = v - j; return (G[j, i] * (1 - u) + G[j, i + 1] * u) * (1 - v) + (G[j + 1, i] * (1 - u) + G[j + 1, i + 1] * u) * v
    e = lambda Q: at(E, Q[:, 0], Q[:, 2], 2) - 1; g = lambda Q: at(top, Q[:, 0], Q[:, 2], 4); lo, hi = P.min(0), P.max(0); inside = lambda Q: (Q[:, 0] > lo[0] + 0.3) & (Q[:, 0] < hi[0] - 0.3) & (Q[:, 2] > lo[2] + 0.3) & (Q[:, 2] < hi[2] - 0.3); LIM = float(os.environ.get("RIM_LIMIT", "0.12"))
    N = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]); low = np.full(len(P), 9.0); u = N[:, 1] / np.maximum(1e-12, np.linalg.norm(N, axis=1)); [np.minimum.at(low, F[:, k], u) for k in range(3)]
    v = e(P); h = 0.02; gx, gz = (e(P + [h, 0, 0]) - e(P - [h, 0, 0])) / (2 * h), (e(P + [0, 0, h]) - e(P - [0, 0, h])) / (2 * h); l = gx * gx + gz * gz; k = (np.abs(v) < 0.02) & (l > 0.2) & (np.abs(P[:, 1] - g(P)) < LIM) & (low > 0.15) & inside(P); P = P.copy(); P[k, 0] -= (v * gx / np.maximum(l, 0.2))[k]; P[k, 2] -= (v * gz / np.maximum(l, 0.2))[k]; P[k, 1] = g(P)[k]; v = e(P); v[k] = 0.0
    H = np.sort(np.vstack([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]), axis=1); U, back = np.unique(H, axis=0, return_inverse=True); back = back.reshape(3, -1); a, b = v[U[:, 0]], v[U[:, 1]]; c = np.flatnonzero(a * b < 0); A, B = P[U[c, 0]], P[U[c, 1]]; s0, s1 = np.zeros(len(c)), np.ones(len(c)); sign = np.sign(a[c])
    for _ in range(22): s = (s0 + s1) / 2; f = e(A + (B - A) * s[:, None]) * sign > 0; s0 = np.where(f, s, s0); s1 = np.where(f, s1, s)
    Q = A + (B - A) * ((s0 + s1) / 2)[:, None]; y = g(Q); flat = np.full(len(U), 9.0); [np.minimum.at(flat, back[k], u) for k in range(3)]; ok = (np.abs(Q[:, 1] - y) < LIM) & (flat[c] > 0.15) & inside(Q); c, Q, y = c[ok], Q[ok], y[ok]; Q[:, 1] = y; name = np.full(len(U), -1); name[c] = len(P) + np.arange(len(c)); M = name[back].T; cut = (M >= 0).sum(1); T, kind = [F[cut == 0]], [K[cut == 0]]
    for r in range(3):
        i, j, k_ = F[:, r], F[:, (r + 1) % 3], F[:, (r + 2) % 3]; p, q, w = M[:, r], M[:, (r + 1) % 3], M[:, (r + 2) % 3]
        o = (cut == 1) & (p >= 0); T += [np.c_[i, p, k_][o], np.c_[p, j, k_][o]]; kind += [K[o]] * 2; o = (cut == 2) & (w < 0); T += [np.c_[p, j, q][o], np.c_[i, p, q][o], np.c_[i, q, k_][o]]; kind += [K[o]] * 3
    o = cut == 3; T += [np.c_[F[:, 0], M[:, 0], M[:, 2]][o], np.c_[M[:, 0], F[:, 1], M[:, 1]][o], np.c_[M[:, 2], M[:, 1], F[:, 2]][o], M[o]]; kind += [K[o]] * 4; T = np.vstack(T).astype("i4"); V = np.vstack([P, Q]); print(f"rim: {k.sum()} corners moved, {len(c)} put in, {np.sum(~ok)} left, triangles {len(F)} to {len(T)}, {solid(V, T).status()}"); return V, T, np.concatenate(kind)
def find(out, sides):
    M = [read(p) for p in sides]; o = np.cumsum([0] + [len(q[0]) for q in M]); P = np.vstack([q[0] for q in M]); F = np.vstack([q[1] + k for q, k in zip(M, o)]); K = np.concatenate([q[2] for q in M]); whole = out + ".vmsh"; write(whole, P, F, K); lo, hi = P.min(0), P.max(0); box = (lo[0], hi[0], lo[2], hi[2]); jobs = [(whole, x, z, box) for x in np.arange(lo[0], hi[0], hold.SIDE) for z in np.arange(lo[2], hi[2], hold.SIDE)]
    with hold.ProcessPoolExecutor(4) as pool: got = list(pool.map(hold.tile, jobs))
    loose = sorted([[float(v) for v in l] for g in got for l in g[1]], reverse=True); os.remove(whole); json.dump({"lo": [float(lo[0]), float(lo[2])], "loose": loose}, open(out, "w")); print("loose in the joined rock:", len(loose), [tuple(l[:4]) for l in loose])
if __name__ == "__main__":
    if sys.argv[1] == "find": find(sys.argv[2], sys.argv[3:]); sys.exit()
    src, dst, now, keep = sys.argv[1:5]; P, F, K = read(src)
    if len(sys.argv) > 5: P, F, K = (lambda q: free(P, F, K, q["loose"], q["lo"]))(json.load(open(sys.argv[5])))
    P, F, K = rim(*patch(P, F, K, now, keep), now, keep); E, _, g = field(now, keep); d = reach(P, F, edge(P, E, g)); print(f"rim in the end: {len(d)} points, over 1 cm {np.mean(d > 0.01):.1%}, over 3 cm {np.mean(d > 0.03):.1%}, most {d.max():.2f} m"); write(dst, P, F, K)

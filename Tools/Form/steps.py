import sys, json, subprocess, tempfile
import numpy as np
mesh, ways, hit, out = sys.argv[1:5]
W = json.load(open(ways))["ways"]
rays, cols = [], []
for w in W:
    p = np.array([q[:3] for q in w["points"]], float); xz = p[:, [0, 2]]; y = p[:, 1]
    xz = p[:, :2]; y = p[:, 2]
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(xz, axis=0).T))]; k = max(int(s[-1] / .25), 2); t = np.linspace(0, s[-1], k)
    c = np.c_[np.interp(t, s, xz[:, 0]), np.interp(t, s, xz[:, 1])]; h = np.interp(t, s, y)
    d = np.gradient(c, axis=0); d /= np.maximum(np.hypot(*d.T), 1e-6)[:, None]; n = np.c_[-d[:, 1], d[:, 0]]
    r = min(max(w.get("width", 1) / 2 - .3, .3), 2.5); e = np.arange(-int(r / .15), int(r / .15) + 1) * .15
    g = c[:, None] + n[:, None] * e[None, :, None]
    a = np.zeros((k, len(e), 6), "<f4"); a[..., 0] = g[..., 0]; a[..., 2] = g[..., 1]; a[..., 1] = h[:, None] + 1.3; a[..., 4] = -1
    cols.append((w, c, h, e, len(rays) and sum(len(q) for q in rays), a.shape)); rays.append(a.reshape(-1, 6))
R = np.concatenate(rays); box = tempfile.mkdtemp(); R.tofile(box + "/r"); subprocess.run([hit, mesh, box + "/r", box + "/o"], check=True)
f = np.fromfile(box + "/o", "<i4"); n, m = np.fromfile(mesh, "<u4", 2, offset=4)
P = np.memmap(mesh, "<f8", "r", 12, (n, 3)); F = np.memmap(mesh, "<i4", "r", 12 + 24 * int(n), (m, 3))
Y = np.full(len(f), np.nan); g = f >= 0; T = P[F[f[g]]]; N = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); O = R[g, :3]
Y[g] = O[:, 1] - np.einsum("ij,ij->i", N, O - T[:, 0]) / np.where(np.abs(N[:, 1]) < 1e-12, 1e-12, N[:, 1])
rows = []; walks = []
for w, c, h, e, o, sh in cols:
    H = Y[o:o + sh[0] * sh[1]].reshape(sh[:2]); H = np.where(np.isnan(H), 1e3, H)
    big = 9.; B = np.zeros(sh[1]); back = []
    S = np.zeros((sh[0], sh[1]))
    for i in range(1, sh[0]):
        best = np.full(sh[1], 1e9); who = np.zeros(sh[1], int); cost = np.zeros(sh[1])
        for q in (-1, 0, 1):
            j = np.arange(sh[1]) - q; ok = (j >= 0) & (j < sh[1]); jj = np.clip(j, 0, sh[1] - 1)
            d = np.abs(H[i] - H[i - 1, jj]); d = np.where(ok, d, 1e9); v = B[jj] + np.minimum(d, 1e5) ** 6
            u = v < best; best[u] = v[u]; who[u] = jj[u]; cost[u] = d[u]
        B = best; S[i] = cost; back.append(who)
    j = int(B.argmin()); path = [j]; st = []
    for i in range(sh[0] - 1, 0, -1): st.append((S[i, j], i, j)); j = back[i - 1][j]; path.append(int(j))
    st.sort(reverse=True); wheel = w["kind"] in ("approach", "road", "cart") or w.get("width", 1) >= 3
    lim = .18 if wheel else .45; over = [q for q in st if q[0] > lim]
    seen = []
    for v, i, j in over:
        if all(abs(i - q[1]) > 6 for q in seen): seen.append((v, i, j))
    turn = path[::-1]; walk = []
    for v, i, j in over:
        if any(abs(i - q["i"]) < 2 for q in walk): continue
        jb = turn[i - 1]; r = np.c_[c[:, 0], c[:, 1]]; g = np.gradient(c, axis=0); g /= np.maximum(np.hypot(*g.T), 1e-6)[:, None]; n = np.c_[-g[:, 1], g[:, 0]]; here, back_ = c[i] + n[i] * e[j], c[i - 1] + n[i - 1] * e[jb]; up = H[i, j] > H[i - 1, jb]
        walk.append(dict(i=int(i), low=float(min(H[i, j], H[i - 1, jb])), high=float(max(H[i, j], H[i - 1, jb])), at=((here + back_) / 2).tolist(), down=(-g[i] if up else g[i]).tolist()))
    walks.append(dict(id=w["id"], kind=w["kind"], steps=walk))
    rows.append((w["id"], w["kind"], w.get("width"), wheel, st[0][0], len(seen), [(round(float(v), 2), *np.round([c[i, 0], h[i], c[i, 1]], 1).tolist()) for v, i, j in seen]))
rows.sort(key=lambda q: (-q[5], -q[4])); json.dump(rows, open(out, "w")); json.dump(walks, open(out + ".walk", "w"))
print("ways", len(rows), "with a step over the limit", sum(q[5] > 0 for q in rows))
for q in rows:
    if q[5]: print(q[0], q[1], q[2], "WHEEL .18" if q[3] else ".45", "worst %.2f" % q[4], "places", q[5], q[6][:6])

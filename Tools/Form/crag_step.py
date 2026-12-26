import sys, numpy as np
mesh, notes, name = sys.argv[1:4]; b = open(mesh, "rb").read(); n, t = (int(v) for v in np.frombuffer(b, "<u4", 2, 4)); P = np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3); F = np.frombuffer(b, "<i4", 3 * t, 12 + 24 * n).reshape(-1, 3)
road = next(np.array(l.split()[4:], float).reshape(-1, 3) for l in open(notes) if l.startswith("road " + name + " ")); d = np.r_[0, np.cumsum(np.hypot(*np.diff(road[:, [0, 2]], axis=0).T))]; T = P[F]; lo, hi = T.min(1), T.max(1); k = (hi[:, 0] > road[:, 0].min() - 2) & (lo[:, 0] < road[:, 0].max() + 2) & (hi[:, 2] > road[:, 2].min() - 2) & (lo[:, 2] < road[:, 2].max() + 2); T, lo, hi = T[k], lo[k], hi[k]
def hits(x, z):
    k = (lo[:, 0] <= x) & (hi[:, 0] >= x) & (lo[:, 2] <= z) & (hi[:, 2] >= z); A, B, C = T[k, 0], T[k, 1], T[k, 2]; q = (B[:, 0] - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (B[:, 2] - A[:, 2]); q = np.where(np.abs(q) < 1e-12, 1e12, q); u = ((x - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (z - A[:, 2])) / q; v = ((B[:, 0] - A[:, 0]) * (z - A[:, 2]) - (x - A[:, 0]) * (B[:, 2] - A[:, 2])) / q; k = (u >= 0) & (v >= 0) & (u + v <= 1); return np.sort(A[k, 1] + u[k] * (B[k, 1] - A[k, 1]) + v[k] * (C[k, 1] - A[k, 1]))
S = np.arange(0, d[-1], 0.1); C = np.c_[np.interp(S, d, road[:, 0]), np.interp(S, d, road[:, 1]), np.interp(S, d, road[:, 2])]; D = np.gradient(C, axis=0); l = np.maximum(1e-9, np.hypot(D[:, 0], D[:, 2])); D /= l[:, None]; O = np.arange(-0.8, 0.81, 0.2); Y = np.full((len(S), len(O)), np.nan); air = np.full(Y.shape, np.nan)
for i, c in enumerate(C):
    for j, o in enumerate(O):
        h = hits(c[0] - D[i, 2] * o, c[2] + D[i, 0] * o)
        if len(h) >= 2: tops, roofs = h[1::2], np.r_[h[2::2], 1e3][:len(h[1::2])]; ok = roofs - tops > 1.9; k = np.argmin(np.where(ok, np.abs(tops - c[1]), 99)) if ok.any() else np.argmin(np.abs(tops - c[1])); Y[i, j] = tops[k]; air[i, j] = roofs[k] - tops[k]
best = np.full(Y.shape, 99.0); best[0] = 0; back = np.zeros(Y.shape, int)
for i in range(1, len(S)):
    for j in range(len(O)):
        if np.isnan(Y[i, j]): best[i, j] = min(best[i - 1, max(0, j - 1):j + 2]); back[i, j] = j; continue
        c = [(max(best[i - 1, a], 0 if np.isnan(Y[i - 1, a]) else abs(Y[i, j] - Y[i - 1, a]), 9 if air[i, j] < 1.8 else 0), abs(a - j), a) for a in range(max(0, j - 1), min(len(O), j + 2))]; best[i, j], _, back[i, j] = min(c)
j = int(np.argmin(best[-1])); way = [j]
for i in range(len(S) - 1, 0, -1): j = back[i, j]; way.append(j)
way = way[::-1]; y = np.array([Y[i, j] for i, j in enumerate(way)]); s = np.abs(np.diff(y)); s = np.where(np.isnan(s), 0, s); print(f"{name}: {len(S)} spots, on this rock {np.mean(~np.isnan(y)):.0%}; easiest line: highest step in 10 cm {s.max():.2f} m, steps over 0.5 m {np.sum(s > .5)}, over 0.3 m {np.sum(s > .3)}, least air {np.nanmin([air[i, j] for i, j in enumerate(way)]):.1f} m; worst", [(round(float(S[i]), 1), round(float(C[i, 0]), 1), round(float(C[i, 2]), 1), round(float(s[i]), 2)) for i in np.argsort(-s)[:4]])

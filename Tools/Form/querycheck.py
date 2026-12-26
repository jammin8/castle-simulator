import sys, json, struct, tempfile, os, numpy as np
from collections import Counter
sys.path.insert(0, __file__.rsplit("/", 1)[0] if "/" in __file__ else ".")
from cast import World
form, mesh, hit = sys.argv[1:4]; most = 0.5; count = 100000
f = open(form, "rb"); f.read(8); size = struct.unpack("<I", f.read(4))[0]; J = json.loads(f.read(size)); base = (12 + size + 15) // 16 * 16; q, g = J["query"], J["ground"]; read = lambda at, kind, shape: np.memmap(form, kind, "r", base + at, shape)
P = read(q["points"][1], "<f4", (q["points"][0], 3)).astype("<f8"); T = np.asarray(read(q["triangles"][1], "<u4", (q["triangles"][0], 4))[:, :3]).astype("<i4"); H = read(g["heights"], "<f4", (g["rows"], g["columns"])); starts = np.asarray(read(q["starts"], "<u4", (q["columns"] * q["rows"] + 1,))); items = np.asarray(read(q["list"][1], "<u4", (q["list"][0],)))
w = World(mesh, hit); K = np.memmap(mesh, "u1", "r", 12 + 24 * len(w.p) + 12 * len(w.t), (len(w.t),)); t = np.asarray(w.t); a = np.asarray(w.p[t[:, 0]]); i = np.where((abs(a[:, 0] + 1) < 77) & (a[:, 2] > -122) & (a[:, 2] < 36) & (a[:, 1] > -12))[0]
b, c = np.asarray(w.p[t[i, 1]]), np.asarray(w.p[t[i, 2]]); n = np.cross(b - a[i], c - a[i]); l = np.linalg.norm(n, axis=1) + 1e-15; up = n[:, 1] / l > 0.7; i, area = i[up], n[up, 1] / 2; r = np.random.default_rng(14); j = i[r.choice(len(i), count, p=area / area.sum())]; u, v = np.sqrt(r.random(count))[:, None], r.random(count)[:, None]; S = (1 - u) * w.p[t[j, 0]] + u * (1 - v) * w.p[t[j, 1]] + u * v * w.p[t[j, 2]]
x, z = (S[:, 0] - g["x0"]) / g["step"], (S[:, 2] - g["z0"]) / g["step"]; e, d = x.astype(int), z.astype(int); x, z = x - e, z - d; land = (H[d, e] * (1 - x) + H[d, e + 1] * x) * (1 - z) + (H[d + 1, e] * (1 - x) + H[d + 1, e + 1] * x) * z
cell = ((S[:, 2] - q["z0"]) / q["cell"]).astype(int) * q["columns"] + ((S[:, 0] - q["x0"]) / q["cell"]).astype(int); ok = abs(land - S[:, 1]) <= 0.4
for s in np.where(~ok)[0]:
    k = T[items[starts[cell[s]]:starts[cell[s] + 1]]]
    if not len(k): continue
    A, B, C = P[k[:, 0]], P[k[:, 1]] - P[k[:, 0]], P[k[:, 2]] - P[k[:, 0]]; up = B[:, 2] * C[:, 0] - B[:, 0] * C[:, 2]; m = up > 0; X, Z = S[s, 0] - A[m, 0], S[s, 2] - A[m, 2]; B, C, A, up = B[m], C[m], A[m], up[m]; p, o = (C[:, 0] * Z - C[:, 2] * X) / up, (B[:, 2] * X - B[:, 0] * Z) / up; m = (p >= -1e-5) & (o >= -1e-5) & (p + o <= 1 + 1e-5); ok[s] = (abs(A[m, 1] + B[m, 1] * p[m] + C[m, 1] * o[m] - S[s, 1]) <= 0.4).any()
miss = 100 * (~ok).mean(); per = np.diff(starts)[cell]; print(f"{count} floor samples, {miss:.2f} % without a surface within 0.4 m; {len(T)} triangles, {(len(P) * 12 + len(T) * 16 + len(items) * 4 + len(starts) * 4) / 1e6:.1f} MB; triangles looked at per query: mean {per.mean():.0f}, most {per.max()}")
for k, c in Counter((J["kinds"][K[j[s]]], w.name(j[s])[:40]) for s in np.where(~ok)[0]).most_common(12): print("  ", c, *k)
print("PASSED" if miss <= most else "FAIL"); sys.exit(miss > most)

import sys, json, struct
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree
b = open(sys.argv[1], "rb").read(); plan = json.load(open(sys.argv[2])); wide = float(sys.argv[3]) if len(sys.argv) > 3 else 2.5; tall = float(sys.argv[4]) if len(sys.argv) > 4 else 2.5
x0, z0, st = struct.unpack("<3f", b[8:20]); nx, nz, n, co = struct.unpack("<4I", b[20:36]); a = 256
start = np.frombuffer(b, "<u4", nx * nz + 1, a).astype(np.int64); a += (start.size * 4 + 63) // 64 * 64; y = np.frombuffer(b, "<f4", n, a)
cell = np.repeat(np.arange(nx * nz), np.diff(start)); X = x0 + (cell % nx + .5) * st; Z = z0 + (cell // nx + .5) * st; total = 0
for way in plan["ways"]:
    s = np.array([p[:3] for p in way.get("stations") or way["points"]], float); s = s[(s[:, 0] > x0 + 1) & (s[:, 0] < x0 + nx * st - 1) & (s[:, 1] > z0 + 1) & (s[:, 1] < z0 + nz * st - 1)]
    if len(s) < 2: print("outside", way["id"]); continue
    q = np.concatenate([np.linspace(s[i], s[i + 1], max(2, int(np.hypot(*(s[i + 1] - s[i])[:2]) / .5) + 1)) for i in range(len(s) - 1)]); tree = cKDTree(q[:, :2])
    k = np.flatnonzero((X > q[:, 0].min() - wide) & (X < q[:, 0].max() + wide) & (Z > q[:, 1].min() - wide) & (Z < q[:, 1].max() + wide)); d, i = tree.query(np.c_[X[k], Z[k]], distance_upper_bound=wide); g = np.isfinite(d); k, i = k[g], i[g]; g = abs(y[k] - q[i, 2]) < tall; k = k[g]
    at = np.full(n, -1); at[k] = np.arange(len(k)); E = []
    for dx, dz in ((1, 0), (0, 1), (1, 1), (1, -1)):
        c = cell[k] + dx + dz * nx; ok = (c >= 0) & (c < nx * nz); most = min(.42, 1.3 * st * np.hypot(dx, dz) + .02)
        for lift in range(8):
            f = np.where(ok, start[np.clip(c, 0, nx * nz - 1)] + lift, 0); g = ok & (f < start[np.clip(c, 0, nx * nz - 1) + 1]); u, v = np.flatnonzero(g), at[f[g]]; h = v >= 0; u, v = u[h], v[h]; h = abs(y[k[u]] - y[k[v]]) <= most; E.append((u[h], v[h]))
    u, v = (np.concatenate(e) for e in zip(*E)); _, comp = connected_components(coo_matrix((np.ones(len(u)), (u, v)), shape=(len(k), len(k))), directed=False)
    near = cKDTree(np.c_[X[k], Z[k], y[k] * 1.0 / tall]).query_ball_point(np.c_[q[:, 0], q[:, 1], q[:, 2] / tall], 1.0); sets = [set(comp[j]) for j in near]; breaks = []; live = None; last = 0
    for j, t in enumerate(sets):
        if not t: continue
        m = t if live is None else live & t
        if m: live = m; last = j
        else: breaks.append((last, j)); live = t; last = j
    empty = sum(not t for t in sets); total += len(breaks); print("ok  " if not breaks else "FAIL", way["id"], f"{len(q)} points, {len(breaks)} breaks, {empty} without floor")
    for m, j in breaks: print(f"       ({q[m, 0]:.1f}, {q[m, 1]:.1f}, {q[m, 2]:.1f}) to ({q[j, 0]:.1f}, {q[j, 1]:.1f}, {q[j, 2]:.1f})")
print("PASSED" if not total else f"{total} breaks"); sys.exit(bool(total))

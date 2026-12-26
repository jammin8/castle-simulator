import json, math, sys
import numpy as np
mesh, names, ground, wayfile = sys.argv[1:5]; LIMIT = float(sys.argv[5]) if len(sys.argv) > 5 else 0.8
b = np.memmap(mesh, np.uint8, "r"); n, m = (int(v) for v in np.frombuffer(b[4:12], "<u4")); o = 12
p = np.frombuffer(b, "<f8", 3 * n, o).reshape(-1, 3); o += 24 * n; t = np.frombuffer(b, "<i4", 3 * m, o).reshape(-1, 3); o += 12 * m + m; tag = np.frombuffer(b, "<u4", m, o)
title = {}
for line in open(names, errors="replace"):
    q = line.split()
    if q and q[0] == "tag": title[int(q[1])] = " ".join(q[2:-1])
built = np.nonzero(tag > 0)[0]; built = built[np.isin(tag[built], [k for k, v in title.items() if v and not v.startswith(("none", "crag"))])]
v = p[t[built]]; nrm = np.cross(v[:, 1] - v[:, 0], v[:, 2] - v[:, 0]); lens = np.linalg.norm(nrm, axis=1) + 1e-12; keep = np.abs(nrm[:, 1]) / lens < 0.9; v = v[keep]; who = tag[built][keep]
low, high = v.min(1), v.max(1); print(len(v), "built triangles")
g = np.fromfile(ground, "<f4").reshape(1153, 1025)
def height(x, z):
    a, c = (x + 256) * 2, (z + 312) * 2; i, j = int(a), int(c); a -= i; c -= j
    return (g[j, i] * (1 - a) + g[j, i + 1] * a) * (1 - c) + (g[j + 1, i] * (1 - a) + g[j + 1, i + 1] * a) * c
def cut(tri, y):
    s = tri[:, :, 1] - y; out = np.full((len(tri), 2, 2), np.nan); have = np.zeros(len(tri), int)
    for a, c in ((0, 1), (1, 2), (2, 0)):
        x = s[:, a] * s[:, c] < 0; f = np.where(x, s[:, a] / np.where(x, s[:, a] - s[:, c], 1), 0)[:, None]; q = tri[:, a][:, [0, 2]] * (1 - f) + tri[:, c][:, [0, 2]] * f
        for k in (0, 1): w = x & (have == k); out[w, k] = q[w]
        have += x
    return out[have == 2], have == 2
def gap(q, s):
    a, d = s[:, 0], s[:, 1] - s[:, 0]; f = np.clip(((q - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-12), 0, 1); return np.hypot(*(a + d * f[:, None] - q).T)
data = json.load(open(wayfile)); found = {}
for w in data["ways"]:
    pts = w["points"]
    for a, c in zip(pts, pts[1:]):
        k = max(1, int(math.dist(a[:3:2] if len(a) > 3 and not isinstance(a[2], (int, float)) else a[:2], c[:2]) / 0.25)); x0, x1 = min(a[0], c[0]) - 1.5, max(a[0], c[0]) + 1.5; z0, z1 = min(a[1], c[1]) - 1.5, max(a[1], c[1]) + 1.5
        near = np.nonzero((low[:, 0] < x1) & (high[:, 0] > x0) & (low[:, 2] < z1) & (high[:, 2] > z0))[0]
        if not len(near): continue
        for i in range(k + 1):
            f = i / k; x, z, y = a[0] + (c[0] - a[0]) * f, a[1] + (c[1] - a[1]) * f, a[2] + (c[2] - a[2]) * f
            if abs(x) < 255 and -311 < z < 263 and w["kind"] not in ("secret", "inside") and abs(height(x, z) - y) < 2.5: y = height(x, z)
            for up in (0.6, 1.1, 1.6):
                h = y + up; close = near[(low[near, 1] < h) & (high[near, 1] > h) & (low[near, 0] < x + LIMIT) & (high[near, 0] > x - LIMIT) & (low[near, 2] < z + LIMIT) & (high[near, 2] > z - LIMIT)]
                if not len(close): continue
                s, ok = cut(v[close], h)
                if not len(s): continue
                d = gap(np.array([x, z]), s); j = int(d.argmin())
                if d[j] < LIMIT:
                    name = title[int(who[close][ok][j])]; key = (w["id"], "/".join(name.split("/")[:2]).split(".")[0]); e = found.setdefault(key, [9, 0, 0, [], name]); e[3].append((round(x, 1), round(z, 1)))
                    if d[j] < e[0]: e[0], e[1], e[2], e[4] = float(d[j]), x, z, name
for (a, c), e in sorted(found.items()): print(f"{a:20s} {c:34s} {e[0]:.2f} m at ({e[1]:.1f}, {e[2]:.1f})  {len(set(e[3]))} points {e[3][0]} to {e[3][-1]}  {e[4]}")

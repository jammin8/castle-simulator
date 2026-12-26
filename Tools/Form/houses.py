import json, sys
import numpy as np
mesh, names, ground, out = sys.argv[1:5]
MOVES = ("wall-", "broken-wall", "torn-wall", "cairn", "first-cairn", "crag-cairn", "saddle-cairn", "waymark", "lambing-pen", "lime-kiln")
b = np.memmap(mesh, np.uint8, "r"); n, m = (int(v) for v in np.frombuffer(b[4:12], "<u4")); o = 12
p = np.frombuffer(b, "<f8", 3 * n, o).reshape(-1, 3); o += 24 * n; t = np.frombuffer(b, "<i4", 3 * m, o).reshape(-1, 3); o += 13 * m; tag = np.frombuffer(b, "<u4", m, o); title = {}
for line in open(names, errors="replace"):
    q = line.split()
    if q and q[0] == "tag" and q[-1] == "farm":
        s = " ".join(q[2:-1]).split("/")
        if len(s) > 1 and not s[1].startswith(MOVES): title[int(q[1])] = "/".join(s[:2])
g = np.fromfile(ground, "<f4").reshape(1153, 1025); k = np.nonzero(np.isin(tag, list(title)))[0]; v = p[t[k]]; who = tag[k]; cells = {}
for a, c, d in ((0, 1, 2), (1, 2, 0), (2, 0, 1)):
    for f in np.linspace(0, 1, 9):
        for e in np.linspace(0, 1, 9):
            q = (v[:, a] * (1 - f) + v[:, c] * f) * (1 - e) + v[:, d] * e; i, j = np.round((q[:, 0] + 256) * 2).astype(int), np.round((q[:, 2] + 312) * 2).astype(int); ok = (i > 0) & (i < 1024) & (j > 0) & (j < 1152); up = q[ok, 1] - g[j[ok], i[ok]]; low = (up > 0.45) & (up < 1.8)
            for x, z, w in zip(i[ok][low], j[ok][low], who[ok][low]): cells.setdefault(title[int(w)], set()).add((int(x), int(z)))
house = {k: sorted([x / 2 - 256, z / 2 - 312] for x, z in s) for k, s in cells.items()}; json.dump(house, open(out, "w"))
for k, s in sorted(house.items()): a = np.array(s); print(f"{k:34s} {len(s):5d}  x {a[:, 0].min():.1f} to {a[:, 0].max():.1f}  z {a[:, 1].min():.1f} to {a[:, 1].max():.1f}")

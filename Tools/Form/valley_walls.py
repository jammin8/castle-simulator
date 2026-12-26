import json, os, sys
import numpy as np
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import valley_lane as V
out, base = sys.argv[1], sys.argv[2]
P = json.load(open(base)); read = lambda n, t: np.fromfile(f"{out}/{n}", t).reshape(1153, 1025)
h = read("inner.f32", "<f4").astype(float); kind = read("inner-kind.u8", "u1"); water = read("water.f32", "<f4"); Z, X = np.mgrid[0:1153, 0:1025]; Z = Z / 2 - 312; X = X / 2 - 256
cell = lambda x, z: (int(round((z + 312) * 2)), int(round((x + 256) * 2)))
tilt = np.hypot(*np.gradient(h, 0.5)); cliff = kind == V.KIND["cliff"]
def gap(a, b):
    a, b = np.array(a, float), np.array(b, float); d = b - a; t = np.clip(((X - a[0]) * d[0] + (Z - a[1]) * d[1]) / (d @ d), 0, 1); return np.hypot(X - a[0] - t * d[0], Z - a[1] - t * d[1])
solid = np.zeros(h.shape, bool); low = []
for i, w in P["walls"].items():
    for a, b, top in zip(w["line"], w["line"][1:], w["walk"]):
        d = gap(a, b); solid |= d <= w["thick"] / 2 + 0.35
        if w["ring"] == "outer": near = (d > w["thick"] / 2 + 0.4) & (d < w["thick"] / 2 + 1.4); low.append((round(float(top - h[near].max()), 1), i, a, b))
for t in P["towers"].values(): solid |= np.hypot(X - t["at"][0], Z - t["at"][1]) <= t["radius"] + 1.5
print("walls and towers stand on %d cells; least height of a walk above the ground beside the outer walls, both sides:" % solid.sum(), sorted(low)[:4])
ward = [cell(-6, -12), cell(-30, -14), cell(25, -14)]
def spread(limit, start, shut): 
    ok = (tilt < limit) & ~cliff & ~solid & ~shut; ok[start] = True; lab, _ = nd.label(ok, np.ones((3, 3))); return lab, ok
def way(ok, a, b):
    q = [a]; came = {a: None}
    for c in q:
        if c == b: break
        for u in (-1, 0, 1):
            for v in (-1, 0, 1):
                n = (c[0] + u, c[1] + v)
                if n not in came and 0 <= n[0] < 1153 and 0 <= n[1] < 1025 and ok[n]: came[n] = c; q.append(n)
    p = []; c = b if b in came else None
    while c: p.append(c); c = came[c]
    p = p[::-1]; k = max(1, len(p) // 25); return [(c[1] / 2 - 256, c[0] / 2 - 312, round(float(h[c]), 1)) for c in p[::k]]
field = cell(4, 130); none = np.zeros(h.shape, bool); deep = np.isfinite(water) & (water - h > 1.2)
ditch = kind == V.KIND["cut"]
for limit in (1.7, 1.9):
    lab, ok = spread(limit, field, deep); here = lab == lab[field]
    print("limit %d%%: from the field to the wards over any wall or tower:" % (limit * 100), "OPEN" if any(here[w] for w in ward) else "closed")
    for w in ward:
        if here[w]: print("   ", way(ok, field, w)); break
    for g in P["gates"].values():
        x, z = g["at"]
        if g.get("wall") not in (0, 1, 2, 3, 4, 5): continue
        near = here & (np.hypot(X - x, Z - z) < 4.5); print("    %-16s foot of the gate from outside: %s" % (g["name"], "reached" if near.any() else "not reached"))
start = cell(50, 8); lab, ok = spread(1.7, start, deep); goal = here * 0; m = (lab == lab[start]) & (np.hypot(X - 30, Z - 2.5) < 4)
box = (X > 21) & (X < 75) & (Z > -35) & (Z < 9) & ~deep; ok2 = ok & box; ok2[start] = True; lab, _ = nd.label(ok2, np.ones((3, 3))); m = (lab == lab[start]) & (np.hypot(X - 30, Z - 3.4) < 3.5)
print("man from (50, 8) to the East gate along the outside, not over the East road:", "OPEN" if m.any() else "closed")
if m.any(): i = tuple(int(q) for q in np.argwhere(m)[0]); print("   ", way(ok2, start, i))
road = kind == V.KIND["road"]; T = json.load(open(out + "/tracks.json"))
import heapq
o = np.full(h.shape, np.nan); j0, j1, i0, i1 = *[int((v + 256) * 2) for v in (-10, 60)], *[int((v + 312) * 2) for v in (4, 70)]; g = h[i0:i1, j0:j1]; fill = np.full(g.shape, 1e9); q = []
for i in range(g.shape[0]):
    for j in range(g.shape[1]):
        if i in (0, g.shape[0] - 1) or j in (0, g.shape[1] - 1): fill[i, j] = g[i, j]; q.append((g[i, j], i, j))
heapq.heapify(q)
while q:
    v, i, j = heapq.heappop(q)
    if v > fill[i, j]: continue
    for a in (-1, 0, 1):
        for b in (-1, 0, 1):
            y, x = i + a, j + b
            if 0 <= y < g.shape[0] and 0 <= x < g.shape[1]:
                u = max(v, g[y, x])
                if u < fill[y, x]: fill[y, x] = u; heapq.heappush(q, (u, y, x))
pool = fill - g
for n, w in (("crown", 6.5), ("mill", 3.0), ("east", 4.5)):
    p = np.array(T[n])[:, :2]; d = np.full(g.shape, 99.0)
    for x, z in p: d = np.minimum(d, np.hypot(X[i0:i1, j0:j1] - x, Z[i0:i1, j0:j1] - z))
    m = d < w / 2; k = np.unravel_index(np.where(m, pool, -1).argmax(), g.shape); print("standing water on the %s road: most %.2f m at (%.1f, %.1f), over 5 cm on %.1f m2" % (n, pool[k], X[i0 + k[0], j0 + k[1]], Z[i0 + k[0], j0 + k[1]], (m & (pool > 0.05)).sum() / 4))

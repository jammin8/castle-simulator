import glob, json, math, os, sys
import numpy as np
from scipy import ndimage
plan, cuts, ground, out = sys.argv[1:5]
P, C = json.load(open(plan)), json.load(open(cuts))
A = np.fromfile(ground, "<f4").reshape(1153, 1025).astype(float)
def h(x, z): return float(ndimage.map_coordinates(A, [[(z + 312) * 2], [(x + 256) * 2]], order=1)[0])
B = [q["at"] for q in P["crossings"] if "bridge" in q["what"]]
def planned(pts, x, z):
    best = (9e9, 0)
    for a, b in zip(pts, pts[1:]):
        d = (b[0] - a[0], b[1] - a[1]); l = max(1e-6, d[0] ** 2 + d[1] ** 2)
        t = min(1, max(0, ((x - a[0]) * d[0] + (z - a[1]) * d[1]) / l))
        best = min(best, (math.dist((x, z), (a[0] + d[0] * t, a[1] + d[1] * t)), a[2] + (b[2] - a[2]) * t))
    return best[1]
names = set()
for r in P["roads"]:
    names.add(r["name"])
    if r["width"] >= 4 or r["name"] not in C: continue
    old = r["points"]
    r["points"] = [[q[0], q[1], planned(old, q[0], q[1]) if any(math.dist(q[:2], b[:2]) < 14 for b in B) else h(q[0], q[1])] for q in C[r["name"]]]
P["roads"] += [dict(name=n, width=1.4, trod=True, points=[[q[0], q[1], h(q[0], q[1])] for q in v]) for n, v in C.items() if n not in names and n != "lane" and len(v) > 1]
if len(sys.argv) > 5: P["trods"] = [[[float(e) for e in l.split()] for l in open(f)] for f in sorted(glob.glob(sys.argv[5] + "/*.line")) if os.path.basename(f)[:-5] not in ("crown", "east", "mill", "pass", "lane")]
json.dump(P, open(out, "w"))
print(len(P["roads"]), "roads")

import sys, re, os, json
import numpy as np
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import foot
mesh, hit = sys.argv[1], sys.argv[2]; FOOT = re.compile(r"footing|/pier/?\d*(/foot|/base)?$|/foot$|palisade|abut|buttress|/leg", re.I); GAP = float(os.environ.get("GAP", ".05")); LEAST = float(os.environ.get("LEAST", ".03"))
AIRY = re.compile(r"roof|rafter|thatch|deck|beam|joist|floor|rail|hoard|cable|rope|chain|gutter|spout|corbel|lintel|awning|tread|plank|brace|sill$|soffit|bridge|lid|hood|eave|jetty|crane|shutter|leaf|leaves|hoist|sail|wheel|tie|purlin|door|/in-|truss|loft|plate$|\.frame|batten|screen|arch|voussoir|cap-|axle|spindle|trunk|bed$|slab-|log$|bearer|step-|branch", re.I)
p, t, kind, tag = foot.mesh(mesh); kinds, tags = foot.names(mesh[:-5] + ".names"); LAND = {int(l.split()[1]) for l in open(mesh[:-5] + ".names") if l.startswith("kind") and l.split()[3] == "land"}
soil = np.zeros(256, bool); soil[list(LAND)] = True; wood = np.zeros(256, bool)
for i, n in kinds.items(): wood[i] = n in ("thatch", "roof", "iron", "glass", "leaf")
wild = np.zeros(max(tags) + 1, bool)
for i, (piece, owner) in tags.items(): wild[i] = owner == "crag" and "footing" not in piece
a, b, c = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]; n = np.cross(b - a, c - a); area = np.linalg.norm(n, axis=1) / 2; ny = n[:, 1] / np.maximum(2 * area, 1e-12)
pick = np.flatnonzero(~soil[kind] & ~wood[kind] & ~wild[tag] & (ny < -0.5) & (area > 1e-5)); at, own, w = [], [], []
size = np.clip(np.ceil(np.sqrt(area[pick] * 2) / 0.25).astype(int), 1, 24)
for k in np.unique(size):
    f = pick[size == k]; u = [((i + 1 / 3) / k, (j + 1 / 3) / k) for i in range(k) for j in range(k - i)] + [((i + 2 / 3) / k, (j + 2 / 3) / k) for i in range(k - 1) for j in range(k - 1 - i)]
    for r, s in u: at.append(a[f] * (1 - r - s) + b[f] * r + c[f] * s); own.append(f); w.append(area[f] * -ny[f] / len(u))
at = np.concatenate(at); own = np.concatenate(own); w = np.concatenate(w)
def cast(o, d):
    q = np.c_[o, np.tile(np.array(d, float), (len(o), 1))].astype("<f4"); g = f"/tmp/feet-{os.getpid()}"; q.tofile(g + ".r"); __import__("subprocess").run([hit, mesh, g + ".r", g + ".o"], check=True); h = np.fromfile(g + ".o", "<i4"); os.remove(g + ".r"); os.remove(g + ".o"); return h
h = cast(at - [0, .004, 0], [0, -1, 0]); hn = n[h]; y = np.where(h >= 0, p[t[h, 0], 1] - (hn[:, 0] * (at[:, 0] - p[t[h, 0], 0]) + hn[:, 2] * (at[:, 2] - p[t[h, 0], 2])) / np.where(abs(hn[:, 1]) > 1e-9, hn[:, 1], 1e-9), -99); fall = at[:, 1] - y
on = (h >= 0) & (soil[kind[h]] | wild[tag[h]]) & (ny[h] > 0) & (fall > GAP) & (fall < 6)
at, own, w, fall = at[on], own[on], w[on], fall[on]; T = tag[own]
low = np.ones(len(at), bool); made = np.flatnonzero(~soil[kind] & ~wild[tag]); order = made[np.argsort(tag[made], kind="stable")]; tt = tag[order]
for i in np.unique(T):
    if FOOT.search(tags[int(i)][0]): continue
    s = np.flatnonzero(T == i); f = order[np.searchsorted(tt, i):np.searchsorted(tt, i, "right")]; v = p[np.unique(t[f])]; d = cKDTree(v[:, [0, 2]])
    for k, q in zip(s, d.query_ball_point(at[s][:, [0, 2]], 1.2)): low[k] = not q or at[k, 1] < v[q, 1].min() + .35
at, own, w, fall, T = at[low], own[low], w[low], fall[low], T[low]
rows = []
for i in np.unique(T):
    s = np.flatnonzero(T == i); g, m = foot.groups(at[s], .6)
    for k in range(g):
        q = s[m == k]; A = w[q].sum()
        if A >= LEAST: rows.append((A, fall[q].max(), float((fall[q] * w[q]).sum() / A), *(at[q] * w[q][:, None]).sum(0) / A, tags[int(i)][0], tags[int(i)][1], not FOOT.search(tags[int(i)][0]) and (bool(AIRY.search(tags[int(i)][0])) or float((fall[q] * w[q]).sum() / A) > 1.2)))
rows.sort(key=lambda r: (r[-1], -r[0]))
ok = [l.split("#")[0].split() for l in open(sys.argv[3])] if len(sys.argv) > 3 else []; ok = [(float(q[0]), float(q[1]), float(q[2]), " ".join(q[3:])) for q in ok if len(q) > 3]
def known(r): return any(o[3] == r[6] and abs(o[0] - r[3]) < .6 and abs(o[1] - r[4]) < .6 and abs(o[2] - r[5]) < .6 for o in ok)
bad = [r for r in rows if not r[-1] and not known(r)]; airy = [r for r in rows if r[-1]]
print(f"feet over daylight: {len(bad)} places, {sum(r[0] for r in bad):.2f} m2; spans and overhangs (not counted) {len(airy)}, {sum(r[0] for r in airy):.1f} m2; accepted {len(rows) - len(bad) - len(airy)}")
print("    m2  most  typ       x      y      z  piece")
for r in bad: print("%6.2f %5.2f %4.2f  %6.1f %6.1f %6.1f  %s [%s]" % (*r[:6], r[6], r[7]))
with open(os.environ.get("SPANS", "/dev/null"), "w") as o:
    for r in airy: print("%6.2f %5.2f %4.2f  %6.1f %6.1f %6.1f  %s [%s]" % (*r[:6], r[6], r[7]), file=o)
print("PASSED" if not bad else "FAULTS"); sys.exit(bool(bad))

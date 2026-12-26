import os, re, subprocess, sys
import numpy as np
from scipy.spatial import cKDTree
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
OPEN = re.compile(r"(^|[/.])in-|vault|tank|cellar|stair|cistern|drain|privy|waste/stone|fallen stone|loose")
DEEP = re.compile(r"footing|/pier/?\d*(/foot)?$|/foot$")
FEET = ("curtain", "gates", "towers", "keep", "wards", "farm", "life")

def names(path):
    kinds, tags = {}, {}
    for l in open(path):
        q = l.rstrip("\n").split(" ")
        if q[0] == "kind": kinds[int(q[1])] = q[2]
        elif q[0] == "tag": tags[int(q[1])] = (" ".join(q[2:-1]), q[-1])
    return kinds, tags

def mesh(path):
    b = np.memmap(path, "u1", "r"); n, t = np.frombuffer(b[4:12].tobytes(), "<u4"); o = 12 + 24 * int(n)
    return np.frombuffer(b[12:o].tobytes(), "<f8").reshape(-1, 3), np.frombuffer(b[o:o + 12 * int(t)].tobytes(), "<i4").reshape(-1, 3), np.asarray(b[o + 12 * int(t):o + 13 * int(t)]), np.frombuffer(b[o + 13 * int(t):o + 17 * int(t)].tobytes(), "<i4")

def hanging(path, ground, hit, least=0.15, deep=0.25):
    p, t, kind, tag = mesh(path + ".vmsh"); kinds, tags = names(path + ".names"); g = np.fromfile(ground, "<f4").reshape(1153, 1025)
    part = np.zeros(max(tags) + 1, bool); deepest = np.array([bool(DEEP.search(tags.get(i, ("", ""))[0])) for i in range(max(tags) + 1)])
    for i, (piece, owner) in tags.items(): part[i] = owner in FEET and not OPEN.search(piece)
    stone = np.zeros(256, bool)
    for i, n in kinds.items(): stone[i] = n in ("wall_face", "lower_course", "rubble", "wall_top", "dressed", "paving")
    a, b, c = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]; n = np.cross(b - a, c - a); area = np.linalg.norm(n, axis=1) / 2; ny = n[:, 1] / np.maximum(2 * area, 1e-12); m = (a + b + c) / 3
    def land(x, z):
        u, v = np.clip((x + 256) * 2, 0, 1023.99), np.clip((z + 312) * 2, 0, 1151.99); i, j = u.astype(int), v.astype(int); u, v = u - i, v - j; return (g[j, i] * (1 - u) + g[j, i + 1] * u) * (1 - v) + (g[j + 1, i] * (1 - u) + g[j + 1, i + 1] * u) * v
    pick = np.flatnonzero(part[tag] & stone[kind] & (ny < -0.6) & (deepest[tag] | (m[:, 1] < land(m[:, 0], m[:, 2]) + deep))); q = np.c_[m[pick] - [0, 0.004, 0], np.tile([0.0, -1.0, 0.0], (len(pick), 1))].astype("<f4")
    w = path + ".foot"; q.tofile(w + ".rays"); subprocess.run([hit, path + ".vmsh", w + ".rays", w + ".hits"], check=True); h = np.fromfile(w + ".hits", "<i4"); os.remove(w + ".rays"); os.remove(w + ".hits")
    hn = n[h]; y = np.where(h >= 0, p[t[h, 0], 1] - (hn[:, 0] * (m[pick, 0] - p[t[h, 0], 0]) + hn[:, 2] * (m[pick, 2] - p[t[h, 0], 2])) / np.where(np.abs(hn[:, 1]) > 1e-9, hn[:, 1], 1e-9), -99); fall = m[pick, 1] - y; under = np.where(h >= 0, kind[h], 255); natural = np.array([kinds.get(int(k), "") in LAND for k in under]) | (h < 0)
    air = (fall > least) & natural & (h >= 0) & (np.where(h >= 0, ny[h], 1) > 0); k = pick[air]; return dict(at=m[k], area=area[k] * -ny[k], fall=fall[air], name=[tags[int(i)] for i in tag[k]], corners=p[t[k]])

LAND = set()

def groups(m, reach=1.0):
    e = np.array(list(cKDTree(m).query_pairs(reach))).reshape(-1, 2); return connected_components(coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(len(m), len(m))), directed=False)

def footings(r, ways, least=0.02):
    import manifold3d as m3
    from manifold3d import CrossSection, Manifold
    out = []; k, c = groups(r["at"])
    def post(q, wide, low, high): q = q.offset(wide, m3.JoinType.Miter, 2.0).simplify(0.02); return q.extrude(high - low).rotate((-90, 0, 0)).translate((0, low, 0)) if not q.is_empty() else Manifold()
    for i in range(k):
        s = np.flatnonzero(c == i); q = r["corners"][s]
        if r["area"][s].sum() < least: continue
        flat = np.stack([q[..., 0], -q[..., 2]], -1); d = flat[:, 1] - flat[:, 0]; e = flat[:, 2] - flat[:, 0]; turn = d[:, 0] * e[:, 1] - d[:, 1] * e[:, 0] < 0; flat[turn] = flat[turn][:, ::-1]
        plan = CrossSection.batch_boolean([CrossSection([f]) for f in flat], m3.OpType.Add); high = q[..., 1].max() + 0.12; most = r["fall"][s].max(); low = (r["at"][s, 1] - r["fall"][s]).min() - 0.5; body = post(plan, 0.10, low, high)
        if most > 0.9: body = body + post(plan, 0.32, low, high - 0.12 - 0.45 * most)
        b = np.array(body.bounding_box())
        for line in ways:
            for u, v in zip(line, line[1:]):
                u, v = np.array(u[:3], float), np.array(v[:3], float)
                if (np.maximum(u, v) + [1, 2.4, 1] < b[:3]).any() or (np.minimum(u, v) - 1 > b[3:]).any(): continue
                f = v - u; f[1] = 0; f /= max(np.linalg.norm(f), 1e-6); g = np.array([-f[2], 0, f[0]]) * 0.5; body = body - Manifold.hull_points(np.array([a + o + [0, h, 0] for a in (u - 0.1 * f, v + 0.1 * f) for o in (g, -g) for h in (0.03, 2.05)], np.float32))
        if not body.is_empty(): out.append((body, r["name"][s[r["area"][s].argmax()]], r["area"][s].sum(), r["at"][s].mean(0), most))
    return out

def main():
    path, ground, hit = sys.argv[1:4]
    for l in open(path + ".names"):
        q = l.split()
        if q[0] == "kind" and q[3] == "land": LAND.add(q[2])
    r = hanging(path, ground, hit); m, area, fall, tags = r["at"], r["area"], r["fall"], r["name"]; print(f"foundations over daylight: {area.sum():.1f} m2")
    if not len(m): return
    k, c = groups(m)
    rows = []
    for i in range(k):
        s = c == i; w = area[s]; rows.append((w.sum(), *(m[s] * w[:, None]).sum(0) / w.sum(), (fall[s] * w).sum() / w.sum(), fall[s].max(), "/".join(sorted({f"{o}:{a}" for (a, o), y in zip(tags, s) if y})[:3])))
    rows.sort(reverse=True); print(f"{k} places, {sum(r[0] > 0.3 for r in rows)} over 0.3 m2"); print("   m2      x      y      z  typical  most  piece")
    for r in rows[:int(os.environ.get("ROWS", "40"))]: print("%6.2f %6.1f %6.1f %6.1f   %5.2f %5.2f  %s" % r)
    sys.exit(3 if "stop" in sys.argv and area.sum() > float(os.environ.get("FOOT_MOST", "0.5")) else 0)
if __name__ == "__main__": main()

import json, os, sys, heapq
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R
name, now, out = sys.argv[1:4]
def read(p):
    b = open(p, "rb").read(); n, t = np.frombuffer(b, "<u4", 2, 4); o = 12; P = np.frombuffer(b, "<f8", 3 * n, o).reshape(-1, 3); o += 24 * int(n); F = np.frombuffer(b, "<i4", 3 * t, o).reshape(-1, 3); return P, F, np.frombuffer(b, "u1", t, o + 12 * int(t))
P, F, K = read(name + ".vmsh"); C, G, _ = read(name + "-chips.vmsh"); s = m.Manifold(m.Mesh64(P, F.astype("u8"))); print("triangles", len(F), "chips", len(G), "kinds", dict(zip(*[v.tolist() for v in np.unique(K, return_counts=True)])))
top = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); E = np.fromfile(now + "/body-e.f32", "<f4").reshape(2305, 2049)
lane = [(p[0], p[2], p[1] if p[1] is not None else 14.95) for p in R.SPOT["lane"]]
def tube(line, half, low, high):
    l = []
    for a, b in zip(line, line[1:]):
        t = np.array(b[:2]) - a[:2]; t = t / np.hypot(*t); o = np.array([-t[1], t[0]]); l.append(m.Manifold.hull_points(np.array([(c[0] + o[0] * g * half, c[2] + h, c[1] + o[1] * g * half) for c in (a, b) for g in (-1, 1) for h in (low, high)], np.float32)))
    return m.Manifold.batch_boolean(l, m.OpType.Add)
def bad(what, line, half, low, high):
    v = s ^ tube(line, half, low, high); b = v.bounding_box() if v.volume() > 1e-6 else None; print(what, "rock inside", round(v.volume(), 3), "m3", [round(x, 1) for x in b] if b else "")
bad("lane 3.2 wide 2.6 high", lane, 1.6, 0.0, 2.6); bad("cut 3.5 wide", R.CUT, 1.75, 0.10, 2.6); lad = R.SPOT["ladder"]; bad("ladder 0.7 wide and 0.6 beside", [(p[0], p[2], p[1]) for p in lad], 0.95, 0.15, 2.0)
step = json.load(open(name + "-steps.json"))["stair"]; ys = np.array([q[2] for q in step]); print("stair", len(step), "treads, highest rise", round(float(np.abs(np.diff(ys)).max()), 2), "heights", ys.min(), ys.max())
q = P[(P[:, 2] > -54) & (P[:, 1] > np.array([top[int((z + 312) * 4), int((x + 256) * 4)] for x, _, z in P]) + 0.25)]; d, _, _, n = R.off(q[:, 0], q[:, 2], R.RIB + R.RIB[:1]); d = np.where(R.within(q[:, 0], q[:, 2], R.RIB), -d, d); east = (n >= 10) & (n <= 15)
for w, k, lim in (("towards the lane and ladder", east, 0.2), ("elsewhere", ~east, 0.8)): i = np.argmax(np.where(k, d, -9)); print("past the line", w, round(float(d[i]), 2), "limit", lim, "at", q[i].round(1).tolist(), "over", int((d[k] > lim).sum()), "corners")
r = 0.1; x0, z0, nx, nz = 2, -60, 300, 340; H = np.full((nz, nx), -99.0); B = np.concatenate([P, C]); T = np.concatenate([F, G + len(P)])
A = B[T]; nrm = np.cross(A[:, 1] - A[:, 0], A[:, 2] - A[:, 0]); A = A[nrm[:, 1] > 0]
for a, b, c in A:
    i0, i1 = int(np.ceil((min(a[0], b[0], c[0]) - x0) / r)), int((max(a[0], b[0], c[0]) - x0) / r); j0, j1 = int(np.ceil((min(a[2], b[2], c[2]) - z0) / r)), int((max(a[2], b[2], c[2]) - z0) / r); D = (b[0] - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (b[2] - a[2])
    if abs(D) < 1e-12: continue
    for j in range(max(0, j0), min(nz - 1, j1) + 1):
        for i in range(max(0, i0), min(nx - 1, i1) + 1):
            x, z = x0 + r * i, z0 + r * j; u = ((x - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (z - a[2])) / D; v = ((b[0] - a[0]) * (z - a[2]) - (x - a[0]) * (b[2] - a[2])) / D
            if u >= -1e-9 and v >= -1e-9 and u + v <= 1 + 1e-9: H[j, i] = max(H[j, i], a[1] + u * (b[1] - a[1]) + v * (c[1] - a[1]))
X, Z = np.meshgrid(x0 + r * np.arange(nx), z0 + r * np.arange(nz)); land = nd.map_coordinates(top, [(Z + 312) * 4, (X + 256) * 4], order=1); H = np.where(H < 0, land, H); H = np.where(nd.map_coordinates(E, [(Z + 312) * 4, (X + 256) * 4], order=1) < 1, np.maximum(H, land), H); np.save(out + "/rib-top.npy", H)
import plan
shut = np.min([R.off(X, Z, w["line"])[0] - w["thick"] / 2 for k, w in plan.WALLS.items() if k in (6, 7)], 0) < 0.3; shut &= ~R.within(X, Z, R.RIB); shut |= (X < 9) & (Z < -40); shut |= (X > 25.8) & (Z < -28.8)
stand = ~shut & (nd.maximum_filter(H, 3) - nd.minimum_filter(H, 3) < 0.28); ward = stand & (H < 13.2) & (Z > -41.5) & (X < 25); dist = np.where(ward, 0.0, 99.0); heap = [(0.0, *p) for p in np.argwhere(ward)]; heapq.heapify(heap); near = [(a, b) for a in range(-6, 7) for b in range(-6, 7) if (a or b) and a * a + b * b <= 36]; back = {}
while heap:
    v, j, i = heapq.heappop(heap)
    if v > dist[j, i]: continue
    for a, b in near:
        p, q_ = j + a, i + b
        if 0 <= p < nz and 0 <= q_ < nx and stand[p, q_]:
            w = max(v, H[p, q_] - H[j, i])
            if w < dist[p, q_] - 1e-9: dist[p, q_] = w; back[(p, q_)] = (j, i); heapq.heappush(heap, (w, p, q_))
crown = stand & (H > 16.8) & R.within(X, Z, R.RIB) & (Z > -45); k = np.argmin(np.where(crown, dist, 99)); j, i = np.unravel_index(k, H.shape); print("easiest climb out of the ward: one pull of", round(float(dist[j, i]), 2), "m, up at", round(X[j, i], 1), round(H[j, i], 1), round(Z[j, i], 1)); way = [(j, i)]
while way[-1] in back: way.append(back[way[-1]])
way = way[::-1]; print("  by", [(round(X[p], 1), round(H[p], 1), round(Z[p], 1)) for a, p in zip(way, way[1:]) if H[p] - H[a] > 0.5])
w = (slice(960, 1180), slice(980, 1180)); j, i = np.mgrid[w[0], w[1]]; V = np.c_[(i * 0.25 - 256).ravel(), top[w].ravel(), (j * 0.25 - 312).ravel()]; e = E[w].ravel(); W = i.shape[1]; a = (np.arange(i.shape[0] - 1)[:, None] * W + np.arange(W - 1)).ravel(); Q = np.r_[np.c_[a, a + W, a + 1], np.c_[a + 1, a + W, a + W + 1]]; Q = Q[e[Q].min(1) < 1.1]
extra = tube(lane[3:6], 1.6, -1.0, -0.02); g = extra.to_mesh64(); p = np.asarray(g.vert_properties)[:, :3]; f = np.asarray(g.tri_verts).astype(int); parts = [(V, Q), (P, F), (C, G), (p, f)]; o = 0; VV, FF = [], []
for p, f in parts: VV.append(p); FF.append(f + o); o += len(p)
VV, FF = np.concatenate(VV), np.concatenate(FF)
with open(out + "/rib-scene.vmsh", "wb") as o: o.write(b"VMSH" + np.array([len(VV), len(FF)], "<u4").tobytes() + VV.astype("<f8").tobytes() + FF.astype("<i4").tobytes() + bytes(len(FF)) + bytes(4 * len(FF)))

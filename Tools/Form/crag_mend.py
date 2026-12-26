import sys, os, numpy as np, manifold3d as m
from scipy.spatial import cKDTree
from scipy.ndimage import zoom
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plan
src, dst, now, notes = sys.argv[1:5]
b = open(src, "rb").read(); n, t = np.frombuffer(b, "<u4", 2, 4); o = 12; P = np.frombuffer(b, "<f8", 3 * n, o).reshape(-1, 3); o += 24 * int(n); F = np.frombuffer(b, "<i4", 3 * t, o).reshape(-1, 3); o += 12 * int(t); K = np.frombuffer(b, "u1", t, o)
top = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); road = next(np.array(l.split()[4:], float).reshape(-1, 3) for l in open(notes) if l.startswith("road water "))
def ground(x, z):
    u, v = (x + 256) * 4, (z + 312) * 4; i, j = u.astype(int), v.astype(int); u = u - i; v = v - j; return (top[j, i] * (1 - u) + top[j, i + 1] * u) * (1 - v) + (top[j + 1, i] * (1 - u) + top[j + 1, i + 1] * u) * v
def off(x, z, line):
    d = np.full(x.shape, 99.0); y = np.zeros(x.shape)
    for a, c in zip(line, line[1:]):
        dx, dz = c[0] - a[0], c[2] - a[2]; q = np.clip(((x - a[0]) * dx + (z - a[2]) * dz) / max(1e-9, dx * dx + dz * dz), 0, 1); e = np.hypot(x - a[0] - q * dx, z - a[2] - q * dz); k = e < d; d = np.where(k, e, d); y = np.where(k, a[1] + q * (c[1] - a[1]), y)
    return d, y
rng = np.random.default_rng(7)
def rough(shape, step): c = rng.uniform(-1, 1, (int(shape[0] / step) + 3, int(shape[1] / step) + 3)); return zoom(c, (shape[0] / c.shape[0] * 1.02 + 0.05, shape[1] / c.shape[1] * 1.02 + 0.05), order=1)[:shape[0], :shape[1]]
def block(x0, x1, z0, z1, low, height, s=0.17):
    xs, zs = np.arange(x0, x1, s), np.arange(z0, z1, s); x, z = np.meshgrid(xs, zs); shape = x.shape; h = height(x, z, 0.7 * rough(shape, 5) + 0.3 * rough(shape, 2)); jx, jz = 0.04 * rng.uniform(-1, 1, shape), 0.04 * rng.uniform(-1, 1, shape); w, d = shape[1], shape[0]
    h = np.maximum(h, low + 0.05); V = np.vstack([np.c_[(x + jx).ravel(), h.ravel(), (z + jz).ravel()], np.c_[(x + jx).ravel(), np.full(w * d, low), (z + jz).ravel()]]); T = []; N = w * d
    for j in range(d - 1):
        for i in range(w - 1): a = j * w + i; T += [(a, a + w, a + 1), (a + 1, a + w, a + w + 1), (N + a, N + a + 1, N + a + w), (N + a + 1, N + a + w + 1, N + a + w)]
    ring = list(range(w)) + [j * w + w - 1 for j in range(1, d)] + [(d - 1) * w + i for i in range(w - 2, -1, -1)] + [j * w for j in range(d - 2, 0, -1)]
    for a, c in zip(ring, ring[1:] + ring[:1]): T += [(a, c, N + a), (c, N + c, N + a)]
    s_ = m.Manifold(m.Mesh64(V, np.array(T, "u8")))
    if s_.volume() < 0: s_ = m.Manifold(m.Mesh64(V, np.array(T, "u8")[:, ::-1]))
    return s_
BED = np.array([0.150, 0.980, -0.130]); BED /= np.linalg.norm(BED)
def stone(at, size, turn, q):
    u = np.array([0.848, 0, 0.530]); u -= BED * (u @ BED); u /= np.linalg.norm(u); w = np.cross(u, BED); c, s = np.cos(turn), np.sin(turn); u, w = u * c + w * s, w * c - u * s; h = size / 2; b = m.Manifold.cube([2 * h[0], 2 * h[1], 2 * h[2]], True)
    for i in range(6): n = np.zeros(3); n[i // 2] = 1 if i % 2 else -1; n = n + q.normal(0, 0.085, 3); n /= np.linalg.norm(n); b = b.trim_by_plane(-n, -float(h[i // 2] * q.uniform(0.92, 0.99)))
    for _ in range(int(q.integers(3, 7))): n = q.choice([-1, 1], 3) * q.uniform(0.25, 1.0, 3); n[1] = abs(n[1]) if q.random() < 0.8 else n[1]; n[int(q.integers(0, 3))] *= 0.25; n /= np.linalg.norm(n); far = (np.abs(n) * h).sum(); b = b.trim_by_plane(-n, -float(far - q.uniform(0.05, 0.28) * h.min() * 2))
    return b.transform(np.c_[u, BED, w, np.array(at) - BED * h[1]])
def stair(q):
    out = []; d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(road[:, [0, 2]], axis=0), axis=1))]; run = 0.0
    while run < d[-1]:
        x, y, z = (np.interp(run, d, road[:, k]) for k in range(3)); deep = q.uniform(0.45, 1.0); ax, _, az = (np.interp(run + 0.3, d, road[:, k]) - np.interp(run - 0.3, d, road[:, k]) for k in range(3)); l = max(1e-6, np.hypot(ax, az)); ax, az = ax / l, az / l
        if 60.9 < x < 68.4 and -39.9 < z < -28.6:
            o = -1.55 - q.uniform(0, 0.4)
            while o < 1.6:
                w = float(np.clip(q.lognormal(-0.28, 0.42), 0.35, 1.7)); c = o + w / 2; px, pz = x - az * c + ax * q.normal(0, 0.10), z + ax * c + az * q.normal(0, 0.10); side = max(0.0, abs(c) - 0.8); g = min(float(off(np.array([px]), np.array([pz]), road)[1][0]), float(ground(np.array([px]), np.array([pz]))[0])); top_ = g - 0.03 + q.normal(0, 0.05) + side * q.normal(0.05, 0.30); out.append(stone((px, top_, pz), np.array([w * 1.12 + 0.1, q.uniform(0.7, 1.3), deep * 1.25 + 0.15]), q.normal(0, 0.16), q)); o += w
        run += deep * 0.8
    return m.Manifold.batch_boolean(out, m.OpType.Add)
def path(x, z, r):
    d, y = off(x, z, road); return np.minimum(y, ground(x, z)) - 0.26 - 0.04 * r - 1.3 * np.maximum(0, d - 1.0 - 0.35 * r)
def foot(x, z, r):
    w = np.full(x.shape, 99.0)
    for q in plan.WALLS.values(): w = np.minimum(w, off(x, z, [(a, 0, c) for a, c in q["line"]])[0] - q["thick"] / 2)
    d = off(x, z, road)[0]; return ground(x, z) - 0.04 + 0.03 * r - 5.0 * np.maximum(0, w - 0.78 - 0.12 * r) - 9.0 * np.maximum(0, 0.95 + 0.1 * r - d)
rock = m.Manifold(m.Mesh64(P.copy(), F.astype("u8"))); was = rock.volume()
fill = block(60.4, 69.0, -40.2, -28.0, -4.0, path, 0.24) + stair(np.random.default_rng(21)) + block(52.6, 56.2, -38.6, -34.4, 6.5, foot)
fill = fill.trim_by_plane((0.0, 1.0, 0.0), -3.6); lo = 6.9
got = rock + fill; q = got.to_mesh64(); V = np.asarray(q.vert_properties, float)[:, :3]; T = np.asarray(q.tri_verts).astype("<i4"); C = V[T].mean(1); N = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]]); d, i = cKDTree(P[F].mean(1)).query(C); up = N[:, 1] / np.maximum(1e-12, np.linalg.norm(N, axis=1)); kind = np.where(d < 0.2, K[i], np.where(up > 0.72, 1, 0)).astype("u1")
with open(dst, "wb") as f: f.write(b"VMSH" + np.array([len(V), len(T)], "<u4").tobytes() + V.astype("<f8").tobytes() + T.tobytes() + kind.tobytes() + np.zeros(len(T), "<i4").tobytes())
print("mended:", got.status(), "volume", round(was, 1), "to", round(got.volume(), 1), "triangles", len(F), "to", len(T), "pieces", len(got.decompose()))

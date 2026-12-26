import sys, numpy as np, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import world
def read(path):
    with open(path, "rb") as f: f.read(4); nv, nt = np.fromfile(f, "<u4", 2); p = np.fromfile(f, "<f8", 3 * nv).reshape(-1, 3); t = np.fromfile(f, "<i4", 3 * nt).reshape(-1, 3); k = np.fromfile(f, "u1", nt); g = np.fromfile(f, "<i4", nt)
    ok = k != 255; return p, t[ok], k[ok], g[ok]
def main():
    path, folder = sys.argv[1], sys.argv[2]; p, t, k, g = read(path); ground = world.Ground(folder)
    a, b, c = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]; n = np.cross(b - a, c - a); area = np.linalg.norm(n, axis=1) / 2; u = n / np.maximum(2 * area, 1e-30)[:, None]
    ang = lambda x, y: np.degrees(np.arctan2(np.linalg.norm(np.cross(x, y), axis=1), np.einsum("ij,ij->i", x, y)))
    least = np.minimum(np.minimum(ang(b - a, c - a), ang(a - b, c - b)), ang(a - c, b - c)); q = (a + b + c) / 3; up = q[:, 1] - ground.smooth(q[:, 0], q[:, 2])
    e = np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]]); f = np.tile(np.arange(len(t)), 3); key = np.minimum(e[:, 0], e[:, 1]).astype(np.int64) * len(p) + np.maximum(e[:, 0], e[:, 1]); o = np.argsort(key, kind="stable"); key, f = key[o], f[o]
    first = np.r_[True, key[1:] != key[:-1]]; run = np.diff(np.r_[np.flatnonzero(first), len(key)]); s = np.flatnonzero(first)[run == 2]; x, y = f[s], f[s + 1]; turn = np.degrees(np.arccos(np.clip(np.einsum("ij,ij->i", u[x], u[y]), -1, 1))); ratio = np.maximum(area[x], area[y]) / np.maximum(np.minimum(area[x], area[y]), 1e-12)
    print(f"{path}: {len(t)} triangles, {len(p)} points; open edges {int((run == 1).sum())}, edges with over two faces {int((run > 2).sum())}")
    small = p.astype(np.float32); lost = (np.linalg.norm(np.cross(small[t[:, 1]] - small[t[:, 0]], small[t[:, 2]] - small[t[:, 0]]), axis=1) == 0).sum(); place = np.sort(np.round(p[t] * 1e5).astype(np.int64) @ np.array([1, 4000037, 16000417000003]), axis=1); _, many = np.unique(place, axis=0, return_counts=True)
    print(f"lost in single precision {int(lost)}; faces lying on another with the same corners {int((many - 1).sum())}; neighbours over 16 times apart in size {int((ratio > 16).sum())} ({100 * (ratio > 16).mean():.2f}%), over 100 times {int((ratio > 100).sum())}")
    wall = np.isin(k, [world.KINDS.index(z) for z in ("wall_face", "lower_course")]); land = k < 18
    for name, m in (("all", np.ones(len(t), bool)), ("ground", land), ("ground within 260 m", land & (abs(q[:, 0]) < 256) & (q[:, 2] > -312) & (q[:, 2] < 264)), ("built", ~land), ("wall faces", wall), ("wall faces 0 to 3 m up", wall & (up > 0) & (up < 3))):
        j = m[x] & m[y]; print(f"{name:24s} {int(m.sum()):8d} triangles, median edge {np.median(np.sqrt(area[m] * 2.31)) if m.any() else 0:.2f} m, under 15 degrees {100 * (least[m] < 15).mean():5.1f}%, neighbours turning under 0.1 degrees {100 * (turn[j] < 0.1).mean():5.1f}%, median turn {np.median(turn[j]):6.2f}")
main()

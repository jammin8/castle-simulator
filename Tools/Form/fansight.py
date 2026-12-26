import sys, subprocess, numpy as np
mesh, hit = sys.argv[1:3]
n, m = map(int, np.fromfile(mesh, "<u4", 3)[1:3]); P = np.memmap(mesh, "<f8", "r", 12, (n, 3)); F = np.memmap(mesh, "<i4", "r", 12 + 24 * n, (m, 3))
def cast(at, way, tag):
    r = f"/tmp/fs-{tag}.r"; o = f"/tmp/fs-{tag}.o"; np.hstack([at, way]).astype("<f4").tofile(r); subprocess.run([hit, mesh, r, o], check=True); k = np.fromfile(o, "<i4"); d = np.full(len(k), np.inf); s = k >= 0
    T = P[F[k[s]]]; c = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); d[s] = np.einsum("ij,ij->i", T[:, 0] - at[s], c) / np.einsum("ij,ij->i", way[s], c); return d
foot = np.array([(-51.6, -80.8), (-51.8, -82.5), (-54.8, -84.8), (-57.5, -89), (-60, -93)]); towers = (("Ravine tower", (-54.9, -44.2), 4.2, 28.2), ("Old tower", (-46.4, -96.6), 4.6, 31.0))
A = [np.c_[foot[:, 0], np.full(len(foot), 26.0), foot[:, 1]]]
for _, c, r, top in towers:
    g = np.arange(-r, r + .01, .5); x, z = (v.ravel() for v in np.meshgrid(c[0] + g, c[1] + g)); A.append(np.c_[x, np.full(len(x), top + 6), z])
B = np.vstack(A); y = B[:, 1] - cast(B, np.tile([0, -1., 0.], (len(B), 1)), "g"); fy = y[:len(foot)]; at = len(foot); E, W, D, L = [], [], [], []
def look(e, who, near=None):
    for i, ((fx, fz), h) in enumerate(zip(foot, fy)):
        for j, up in enumerate((0.3, 1.0, 1.6)): q = np.array([fx, h + up, fz]) - e; d = np.linalg.norm(q); E.append(e); W.append(q / d); D.append(d); L.append((who, i, j))
for (name, c, r, top), a in zip(towers, A[1:]):
    h = y[at:at + len(a)]; at += len(a); ok = np.abs(h - top) < 2.4; print(name, "standing heights", np.round(np.percentile(h[ok], [10, 50, 90]), 2), ok.sum()) if ok.any() else print(name, "no top near", np.unique(np.round(h), return_counts=True))
    for e in np.c_[a[:, 0], h + 1.65, a[:, 2]][ok]: look(e, name + " top")
for l in (l.split() for l in open(mesh.replace(".vmsh", ".places")) if l.startswith(("slit Ravine_tower", "slit Old_tower", "walk Ravine_tower_hoarding"))):
    e = np.array(list(map(float, l[2:5]))); f = np.array([float(l[5]), 0, float(l[6])])
    for off in (0.0, 0.4): look(e + f * off + [0, 1.6 if l[0] == "walk" else 0.0, 0], l[1])
free = cast(np.array(E), np.array(W), "s") > np.array(D) - 0.05
for i, q in enumerate(foot):
    print(tuple(q), "ground", round(float(fy[i]), 2)); seen = {}
    for (who, k, j), f in zip(L, free):
        if k == i and f: seen.setdefault(who, [0, 0, 0])[j] += 1
    for w, v in seen.items(): print("   ", w, "foot/waist/head", v)

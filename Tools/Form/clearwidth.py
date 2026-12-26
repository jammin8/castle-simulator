import sys, subprocess, numpy as np
mesh, ways, hit = sys.argv[1:4]; words = sys.argv[4].split(",")
n, m = map(int, np.fromfile(mesh, "<u4", 3)[1:3]); P = np.memmap(mesh, "<f8", "r", 12, (n, 3)); F = np.memmap(mesh, "<i4", "r", 12 + 24 * n, (m, 3)); tag = np.memmap(mesh, "<i4", "r", 12 + 24 * n + 13 * m, (m,))
names = {int(l.split()[1]): " ".join(l.split()[2:]) for l in open(mesh.replace(".vmsh", ".names")) if l.startswith("tag")}
def cast(at, way, t):
    r = f"/tmp/cw-{t}.r"; o = f"/tmp/cw-{t}.o"; np.hstack([at, way]).astype("<f4").tofile(r); subprocess.run([hit, mesh, r, o], check=True); k = np.fromfile(o, "<i4"); d = np.full(len(k), 9.0); s = k >= 0
    T = P[F[k[s]]]; c = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); d[s] = np.minimum(9, np.einsum("ij,ij->i", T[:, 0] - at[s], c) / np.einsum("ij,ij->i", way[s], c)); return d, k
S, D, W = [], [], []
for l in open(ways):
    q = l.split()
    if not any(w in q[0] for w in words): continue
    p = np.array([list(map(float, v.split(",")[:3])) for v in q[2:]]); 
    for a, b in zip(p, p[1:]):
        L = np.hypot(b[0] - a[0], b[2] - a[2])
        if L < .02: continue
        for t in np.arange(0, L, .06): S.append(a + (b - a) * t / L); D.append(((b - a) / L)[[0, 2]]); W.append(q[0])
S = np.array(S); D = np.array(D); y0 = S[:, 1] + .9; d, _ = cast(np.c_[S[:, 0], y0, S[:, 2]], np.tile([0, -1., 0], (len(S), 1)), "f"); fy = y0 - d
A = np.radians(np.arange(-40, 41, 10)); H = np.array([.45, .8, 1.15, 1.5]); at, way = [], []
for s, e, f in zip(S, D, fy):
    for a in A:
        u = np.array([-e[1] * np.cos(a) - e[0] * np.sin(a), e[0] * np.cos(a) - e[1] * np.sin(a)])
        for h in H:
            for g in (1, -1): at.append((s[0], f + h, s[2])); way.append((g * u[0], 0, g * u[1]))
d, k = cast(np.array(at), np.array(way), "w"); d = d.reshape(len(S), len(A), len(H), 2); k = k.reshape(d.shape); c = d.min(2).sum(2); W = np.array(W); up, _ = cast(np.c_[S[:, 0], fy + .3, S[:, 2]], np.tile([0, 1., 0], (len(S), 1)), "u")
for w in dict.fromkeys(W):
    i = np.flatnonzero((W == w) & (abs(fy - S[:, 1]) < .5)); 
    if not len(i): print(w, "no floor on the line"); continue
    v = c[i].min(1); j = i[v.argmin()]; a = c[j].argmin(); hs = d[j, a].argmin(0); who = {names.get(int(tag[k[j, a, hs[g], g]]), "?") if k[j, a, hs[g], g] >= 0 else "-" for g in (0, 1)}; print(f"{w}: narrowest {v.min():.2f} m at ({S[j,0]:.1f}, {fy[j]:.1f}, {S[j,2]:.1f}), length under 0.75 m: {(v<.75).sum()*.06:.1f}, head {up[i].min()+.3:.2f}, biggest step {np.abs(np.diff(fy[i])).max():.2f}; {', '.join(sorted(who))}")

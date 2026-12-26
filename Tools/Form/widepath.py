import sys, subprocess, heapq, numpy as np
mesh, ways, hit = sys.argv[1:4]; words = sys.argv[4].split(","); C = .08
n, m = map(int, np.fromfile(mesh, "<u4", 3)[1:3]); P = np.memmap(mesh, "<f8", "r", 12, (n, 3)); F = np.memmap(mesh, "<i4", "r", 12 + 24 * n, (m, 3))
def cast(at, way, t):
    r = f"/tmp/wp-{t}.r"; o = f"/tmp/wp-{t}.o"; np.hstack([at, way]).astype("<f4").tofile(r); subprocess.run([hit, mesh, r, o], check=True); k = np.fromfile(o, "<i4"); d = np.full(len(k), 5.0); s = k >= 0
    T = P[F[k[s]]]; c = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); d[s] = np.minimum(5, abs(np.einsum("ij,ij->i", T[:, 0] - at[s], c) / np.einsum("ij,ij->i", way[s], c))); return d
G, own, L = [], [], []
for l in open(ways):
    q = l.split()
    if q[0] not in words: continue
    p = np.array([list(map(float, v.split(",")[:3])) for v in q[2:]]); lo, hi = p.min(0) - 1, p.max(0) + 1; s = np.concatenate([a + (b - a) * np.linspace(0, 1, 30)[:, None] for a, b in zip(p, p[1:])])
    for i in range(int((hi[0] - lo[0]) / C)):
        for j in range(int((hi[2] - lo[2]) / C)):
            x, z = lo[0] + i * C, lo[2] + j * C; e = np.hypot(s[:, 0] - x, s[:, 2] - z)
            if e.min() < 1.0: G.append((x, s[e.argmin(), 1] + .9, z)); own.append((len(L), i, j))
    L.append((q[0], p, lo))
G = np.array(G); fy = G[:, 1] - cast(G, np.tile([0, -1., 0], (len(G), 1)), "f"); a = np.arange(24) * np.pi / 12; at, way = [], []
for g, f in zip(G, fy):
    for h in (.45, .8, 1.15, 1.5):
        for t in a: at.append((g[0], f + h, g[2])); way.append((np.cos(t), 0, np.sin(t)))
r = cast(np.array(at), np.array(way), "w").reshape(len(G), -1).min(1); r[abs(fy - G[:, 1] + .9) > .6] = 0
for w, (name, p, lo) in enumerate(L):
    N = {(i, j): q for q, (o, i, j) in enumerate(own) if o == w}; key = lambda v: (round((v[0] - lo[0]) / C), round((v[2] - lo[2]) / C)); near = lambda v: max((q for q in N if (q[0] - key(v)[0]) ** 2 + (q[1] - key(v)[1]) ** 2 < 25), key=lambda q: r[N[q]], default=None); s, e = near(p[0]), near(p[-1])
    best = {s: r[N[s]]}; H = [(-best[s], s)]; back = {}
    while H:
        d, u = heapq.heappop(H)
        if u == e: break
        for v in ((u[0] + 1, u[1]), (u[0] - 1, u[1]), (u[0], u[1] + 1), (u[0], u[1] - 1)):
            if v in N and abs(fy[N[v]] - fy[N[u]]) < .35 and min(-d, r[N[v]]) > best.get(v, 0): best[v] = min(-d, r[N[v]]); back[v] = u; heapq.heappush(H, (-best[v], v))
    if e not in best: print(name, "NOT THROUGH"); continue
    u = e; path = [e]
    while u != s: u = back[u]; path.append(u)
    t = min(path, key=lambda q: r[N[q]]); print(f"{name}: free width {2 * best[e]:.2f} m, narrowest at {np.round([G[N[t]][0], fy[N[t]], G[N[t]][2]], 1).tolist()}")

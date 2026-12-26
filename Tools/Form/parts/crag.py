import json, os
import numpy as np
from manifold3d import Manifold, Mesh, OpType
import world
def read(path, tags=False):
    b = open(path, "rb").read(); n, t = np.frombuffer(b, "<u4", 2, 4); p = np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3); o = 12 + 24 * int(n); f = np.frombuffer(b, "<i4", 3 * t, o).reshape(-1, 3); k = np.frombuffer(b, "u1", t, o + 12 * int(t)); return (p, f, k, np.frombuffer(b, "<i4", t, o + 13 * int(t))) if tags else (p, f, k)
def body(p, f, k=None):
    if k is None: return Manifold(Mesh(p.astype(np.float32), f.astype(np.uint32))), {}
    order = np.argsort(k, kind="stable"); f, k = f[order], k[order]; kinds, first = np.unique(k, return_index=True); base = Manifold.reserve_ids(len(kinds)); ids = [base + i for i in range(len(kinds))]
    run = np.r_[first, len(k)] * 3; m = Mesh(p.astype(np.float32), f.astype(np.uint32), run_index=run.astype(np.uint32), run_original_id=np.array(ids, np.uint32)); return Manifold(m), dict(zip(ids, (int(v) for v in kinds)))
def fit(w, path, p):
    if not os.path.exists(path + "-rim.f32"): return p
    b = open(path + "-rim.f32", "rb").read(); n, m = np.frombuffer(b, "<i4", 2); x0, z0, s = (float(v) for v in np.frombuffer(b, "<f4", 3, 8)); old = np.frombuffer(b, "<f4", n * m, 20).reshape(m, n); edge = np.frombuffer(b, "<f4", n * m, 20 + 4 * n * m).reshape(m, n)
    def at(g, x, z):
        u, v = np.clip((x - x0) / s, 0, n - 1.001), np.clip((z - z0) / s, 0, m - 1.001); i, j = u.astype(int), v.astype(int); u, v = u - i, v - j; return (g[j, i] * (1 - u) + g[j, i + 1] * u) * (1 - v) + (g[j + 1, i] * (1 - u) + g[j + 1, i + 1] * u) * v
    e = at(edge, p[:, 0], p[:, 2]); t = np.clip((3.0 - e) / 1.8, 0, 1); near = np.flatnonzero(t > 0); q = p[near]; d = np.clip(np.asarray(w.ground(q[:, 0], q[:, 2]), float) - at(old, q[:, 0], q[:, 2]), -1.5, 1.5) * (t * t * (3 - 2 * t))[near]
    p = p.copy(); p[near, 1] += d; print(os.path.basename(path), "rim moved to this ground, largest", round(float(np.abs(d).max(initial=0)), 2), "m, middle", round(float(np.median(np.abs(d))) if len(d) else 0, 3)); return p
def stones(p, f):
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    i, j = np.r_[f[:, 0], f[:, 1]], np.r_[f[:, 1], f[:, 2]]; return connected_components(coo_matrix((np.ones(len(i), "i1"), (i, j)), shape=(len(p), len(p))), directed=False)[1][f[:, 0]]
def guard(w):
    from scipy import ndimage as nd
    import plan
    f = os.path.join(world.ROOT, "now", "tracks.json"); wide = {r["name"]: r["width"] for r in plan.ROADS}; out = []
    if not os.path.exists(f): print("no tracks, the roads are not guarded"); return None
    for name, line in json.load(open(f)).items():
        q = np.array(line, float); d = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]; q = np.array([[np.interp(v, d, q[:, k]) for k in (0, 1)] for v in np.arange(0, d[-1] + 0.01, 1.0)])
        if len(q) < 3: continue
        t = np.gradient(q, axis=0); t /= np.maximum(np.hypot(*t.T), 1e-6)[:, None]; n = np.c_[-t[:, 1], t[:, 0]]; h = np.asarray(w.ground(q[:, 0], q[:, 1]), float); free = nd.grey_closing(h, 17) - h < 0.6; half = wide.get(name, 1.4) / 2 + (0.5 if name in ("crown", "west", "east", "mill", "pass", "lane") else 0.2)
        rows = np.stack([np.c_[(q + n * v)[:, 0], np.asarray(w.ground(*(q + n * v).T), float), (q + n * v)[:, 1]] for v in (-half, 0, half)], 1)
        out += [(rows[i], rows[i + 1], np.array([n[i, 0], 0, n[i, 1]]), np.array([n[i + 1, 0], 0, n[i + 1, 1]])) for i in range(len(q) - 1) if free[i] and free[i + 1]]
    def tube(grow):
        l = []
        for a, b, m, k in out:
            v = []
            for r, u in ((a, m), (b, k)):
                for side, c in ((-1, r[0]), (1, r[2])): v += [c + u * side * grow + [0, 3.4, 0], c + u * side * grow, c + u * side * (grow + 2.4) - [0, 5.0, 0]]
            v = np.array(v); e = b[1] - a[1]; e = 0.06 * e; v[:6] -= e; v[6:] += e; l.append(Manifold.hull_points(v.astype(np.float32)))
        return Manifold.batch_boolean(l, OpType.Add).as_original()
    r = tube(0.0), tube(0.2); print("roads guarded against the rock:", len(out), "m,", r[0].status().name, r[1].status().name); return r
def build(w):
    road = guard(w)
    names = [n for n in os.environ.get("CRAG", "crag-south,crag-east,crag-west,crag-north").split(",") if n]
    for n in names:
        for folder in (os.path.join(world.ROOT, "rock"), os.path.join(world.ROOT, "try"), os.path.expanduser("~/.t3/scratch/vesper-form/rock")):
            path = os.path.join(folder, n)
            if os.path.exists(path + ".vmsh"): break
        else: print("no rock", n); continue
        p, f, k = read(path + ".vmsh"); p = fit(w, path, p); s, kinds = body(p, f, k); print(n, s.status().name, s.num_tri())
        if os.path.exists(path + "-chips.vmsh"):
            p, f, k, t = read(path + "-chips.vmsh", True); p = fit(w, path, p); t = stones(p, f); order = np.argsort(t, kind="stable"); f, k, t = f[order], k[order], t[order]; starts = np.flatnonzero(np.r_[True, t[1:] != t[:-1], True]); sorts = {4: [], 5: []}
            for a, b in zip(starts[:-1], starts[1:]):
                u, inv = np.unique(f[a:b], return_inverse=True); m = Manifold(Mesh(p[u].astype(np.float32), inv.reshape(-1, 3).astype(np.uint32)))
                if not m.is_empty() and m.volume() > 0: sorts[int(k[a])].append(m)
            for v, l in sorts.items():
                if l: c = Manifold.batch_boolean(l, OpType.Add); c = c - road[0] if road else c; w.add(c, world.KINDS[v], "rock"); print(n + "-chips", world.KINDS[v], len(l), c.status().name, c.num_tri())
        owners = {i: (world.KINDS[v], "rock") for i, v in kinds.items()}
        if os.path.exists(path + "-work.txt"):
            tools = [Manifold.hull_points(np.array(l.split()[2:], np.float32).reshape(-1, 3)) for l in open(path + "-work.txt")]; tools = [t for t in tools if not t.is_empty()]
            if tools:
                work = Manifold.batch_boolean(tools, OpType.Add).as_original(); after = s - work; print(n + "-work", len(tools), after.status().name, after.num_tri() - s.num_tri(), "triangles more", round(s.volume() - after.volume(), 1), "m3 cut")
                if after.status().name == "NoError": s = after; owners[work.original_id()] = ("cut", "rock")
        c = Manifold()
        if os.path.exists(path + "-cut.vmsh"): q, g, _ = read(path + "-cut.vmsh"); c, _ = body(q, g)
        print(n + "-cut", c.status().name, c.num_tri())
        if road: owners[road[0].original_id()] = ("cliff", "rock"); was = s.volume(), c.volume(); s = s - road[0]; c = c - road[1]; print(n, "kept off the roads: rock", round(was[0] - s.volume(), 1), "m3, ground saved", round(was[1] - c.volume(), 1), "m3", s.status().name, c.status().name)
        if not c.is_empty(): w.cut(c, "cliff", "rock", scope="land")
        w.add(s, "cliff", "rock", owners=owners)

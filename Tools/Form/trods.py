import json, os, sys
import numpy as np
from scipy import ndimage as nd
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra, connected_components
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plan
X0, Z0, S, H, W = -256.0, -312.0, 0.5, 1153, 1025
BOX = (-112, 118, -135, 64)

def lanes():
    import ast
    for q in ast.parse(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "parts", "wards.py")).read()).body:
        if isinstance(q, ast.Assign) and getattr(q.targets[0], "id", "") == "LANES": return [(a[0], [tuple(v) for v in a[1]], a[2]) for a in ast.literal_eval(q.value)]
    raise SystemExit("STOP: no LANES in parts/wards.py")

def main(now, places, top, out):
    g = np.fromfile(f"{now}/inner.f32", "<f4").reshape(H, W).astype(float); t = np.fromfile(top, "<f4").reshape(2305, 2049)
    over = nd.maximum_filter(np.where(t > -1e8, t, -1e9), 3)[::2, ::2] - g
    i0, i1, j0, j1 = [int(v) for v in ((BOX[2] - Z0) / S, (BOX[3] - Z0) / S, (BOX[0] - X0) / S, (BOX[1] - X0) / S)]
    g, over = g[i0:i1, j0:j1], over[i0:i1, j0:j1]; n, m = g.shape; built = over > 0.55; soft = nd.gaussian_filter(g, 1.2); gz, gx = np.gradient(soft, S); slope = np.hypot(gx, gz); off = nd.distance_transform_edt(~built) * S
    cell = lambda x, z: (int(round((z - BOX[2]) / S)), int(round((x - BOX[0]) / S))); inside = lambda c: 0 <= c[0] < n and 0 <= c[1] < m
    z, x = np.mgrid[0:n, 0:m] * S; x += BOX[0]; z += BOX[2]
    for l in open(places):
        q = l.split()
        if len(q) < 9 or q[0] not in ("door", "gate", "arch"): continue
        px, py, pz, nx, nz, wide = [float(v) for v in q[2:8]]; c = cell(px, pz)
        if wide < 1.25 or not inside(c) or abs(g[c] - py) > 1.0: continue
        built &= ~((np.abs((x - px) * nx + (z - pz) * nz) < 3.2) & (np.abs((x - px) * nz - (z - pz) * nx) < max(0.55, wide / 2 - 0.3)))
    net = np.zeros((n, m), bool); tracks = json.load(open(f"{now}/tracks.json"))
    paved = lanes()
    for line in list(tracks.values()) + [l[1] for l in paved]:
        q = np.asarray([p[:2] for p in line], float)
        for a, b in zip(q, q[1:]):
            for s in np.linspace(0, 1, int(np.hypot(*(b - a)) / 0.3) + 2):
                c = cell(*(a + (b - a) * s))
                if inside(c): net[c] = True
    walked = net.copy(); free = (~built) & (slope < 0.75); free |= net & ~built
    cost = 1 + 14 * slope ** 2 + 2.5 * np.clip(1 - off / 0.9, 0, 1) + 0.5 * np.clip(nd.gaussian_filter(np.random.default_rng(3).normal(size=(n, m)), 5) * 9, -0.6, 1.5)
    ids = np.arange(n * m).reshape(n, m); rows, cols, base = [], [], []
    for di, dj in ((0, 1), (1, 0), (1, 1), (1, -1), (1, 2), (2, 1), (1, -2), (2, -1)):
        a = (slice(0, n - di), slice(max(0, -dj), m - max(0, dj))); b = (slice(di, n), slice(max(0, dj), m - max(0, -dj))); mid = np.ones(ids[a].shape, bool)
        if abs(di) + abs(dj) == 3:
            for q in ((di // 2, int(np.sign(dj)) if abs(dj) == 2 else 0), (1, int(np.sign(dj)))):
                e = (slice(q[0], q[0] + n - di), slice(max(0, -dj) + q[1], max(0, -dj) + q[1] + ids[a].shape[1])); mid &= free[e]
        ok = free[a] & free[b] & mid; rows.append(ids[a][ok]); cols.append(ids[b][ok]); base.append(np.hypot(di, dj) * S * np.ones(ok.sum()))
    rows, cols, base = map(np.concatenate, (rows, cols, base)); count, part = connected_components(coo_matrix((base, (rows, cols)), shape=(n * m, n * m)), directed=False); part = part.reshape(n, m)
    goals, skipped = [], []
    for l in open(places):
        q = l.split()
        if len(q) < 9 or q[0] not in ("door", "gate", "well", "stair"): continue
        px, py, pz, nx, nz, wide = [float(v) for v in q[2:8]]
        for way in ((1, -1) if q[0] != "well" else (1,)):
            for reach in (0.7, 1.1, 1.6):
                c = cell(px + way * nx * reach, pz + way * nz * reach)
                if inside(c) and free[c] and abs(g[c] - py) < 0.7: goals.append((q[1], c, wide)); break
    seen = {}; 
    for q in goals: seen.setdefault((q[1][0] // 3, q[1][1] // 3), q)
    goals = list(seen.values()); sizes = np.bincount(part[free], minlength=count)
    for k in np.unique([part[q[1]] for q in goals]):
        if sizes[k] < 160: goals = [q for q in goals if part[q[1]] != k]; continue
        if not (net & (part == k)).any(): big = max((q for q in goals if part[q[1]] == k), key=lambda q: q[2]); net[big[1]] = True
    lines = []; owner = np.full((n, m), -1); left = list(goals)
    def reach():
        c = np.where(net | walked, 0.5, 1.0) * cost; w = base * 0.5 * (c.ravel()[rows] + c.ravel()[cols]); gr = coo_matrix((w, (rows, cols)), shape=(n * m, n * m)).tocsr(); return dijkstra(gr, directed=False, indices=np.flatnonzero(net & free), min_only=True, return_predecessors=True)
    while left:
        d, back, _ = reach(); d = np.asarray(d); left = [q for q in left if np.isfinite(d[ids[q[1]]])] ; left.sort(key=lambda q: d[ids[q[1]]]); batch, left = left[:6], left[6:]
        for name, c, wide in batch:
            if net[c]: continue
            path = [ids[c]]
            while back[path[-1]] >= 0 and not net.ravel()[path[-1]]: path.append(back[path[-1]])
            if len(path) < 4: net.ravel()[path] = True; continue
            join = owner.ravel()[path[-1]]
            while join >= 0: lines[join]["served"] += 1; join = lines[join]["into"]
            lines.append(dict(name=name, into=int(owner.ravel()[path[-1]]), served=1, path=path)); fresh = [p for p in path if owner.ravel()[p] < 0]; owner.ravel()[fresh] = len(lines) - 1; net.ravel()[path] = True
    done = []
    for l in lines:
        q = np.c_[x.ravel()[l["path"]], z.ravel()[l["path"]]]; e = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]
        if e[-1] < 2.5: continue
        s = np.linspace(0, e[-1], max(3, int(e[-1] / 1.5) + 1)); f = np.linspace(0, e[-1], int(e[-1] / 0.25) + 2); fine = np.c_[np.interp(f, e, q[:, 0]), np.interp(f, e, q[:, 1])]; soft_ = nd.gaussian_filter1d(fine, 4, axis=0, mode="nearest"); hold = np.clip(np.minimum(f, e[-1] - f) / 1.2, 0, 1)[:, None]; fine = fine * (1 - hold) + soft_ * hold
        done.append(dict(name=l["name"].replace(" ", "_"), width=round(min(2.2, 0.6 + 0.24 * np.sqrt(l["served"] + 1)), 2), points=np.c_[np.interp(s, f, fine[:, 0]), np.interp(s, f, fine[:, 1])].round(2).tolist()))
    json.dump(dict(lines=done, lanes=[dict(name=a.replace(" ", "_"), half=h, points=[list(v) for v in q]) for a, q, h in paved]), open(out, "w")); long = sum(np.hypot(*np.diff(np.asarray(l["points"]), axis=0).T).sum() for l in done); print(f"{len(done)} trodden lines, {long:.0f} m, for {len(goals)} doors, gates, wells and stairs; widest", max(l["width"] for l in done))
    from PIL import Image, ImageDraw
    sh = np.clip(0.55 - 0.5 * gx + 0.35 * gz, 0.1, 1); pic = np.where(built, 40, 90 + 140 * sh).astype("u1"); im = Image.fromarray(pic).convert("RGB").resize((m * 3, n * 3)); dr = ImageDraw.Draw(im); at = lambda p: ((p[0] - BOX[0]) / S * 3, (p[1] - BOX[2]) / S * 3)
    for r in tracks.values(): dr.line([at(p) for p in r], fill=(90, 120, 220), width=5)
    for a, q, h in paved: dr.line([at(v) for v in q], fill=(60, 170, 120), width=int(h * 12))
    for l in done: dr.line([at(p) for p in l["points"]], fill=(220, 60, 30), width=max(2, int(l["width"] * 5)))
    for q in goals: a = at((BOX[0] + q[1][1] * S, BOX[2] + q[1][0] * S)); dr.ellipse([a[0] - 4, a[1] - 4, a[0] + 4, a[1] + 4], fill=(250, 200, 0))
    im.save(os.path.splitext(out)[0] + ".png")

if __name__ == "__main__": main(*sys.argv[1:5])

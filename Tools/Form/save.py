import json, math, os, struct, subprocess, sys, tempfile, time
import numpy as np
np.seterr(all="ignore")
path, mesh, views, view = sys.argv[1:5]; want = sys.argv[5].split(","); W, H, scale = 640, 400, 1940
f = open(path, "rb"); f.read(8); n = struct.unpack("<I", f.read(4))[0]; j = json.loads(f.read(n)); base = (12 + n + 15) // 16 * 16
print({k: (v if not isinstance(v, (list, dict)) else type(v).__name__) for k, v in j.items()}); raw = np.memmap(path, np.uint8, "r", base)
tiles = [t for g in j["groups"] for t in g["tiles"]]; steps = [g["step"] for g in j["groups"] for t in g["tiles"]]; print({k: v for k, v in tiles[0].items() if k != "levels"})
e = j["errors"]; names = j["pieces"]; kinds = j["kinds"]
lo, hi = np.array([t["min"] for t in tiles]), np.array([t["max"] for t in tiles]); count = np.array([[l["indexCount"] // 3 if l else -1 for l in t["levels"]] for t in tiles])
soft = np.array([k in ("gravel", "soil", "turf", "brush", "forest", "mud", "bog", "snow", "road") for k in kinds]); stone = np.array([k in ("cliff", "slab", "broken", "boulders", "coarse_scree", "fine_scree", "cut") for k in kinds])
def part(t, k):
    l = tiles[t]["levels"][k]; p = np.frombuffer(raw, "<i2", 4 * l["vertexCount"], l["vertices"]).reshape(-1, 4)[:, :3].astype(int) + np.array(tiles[t]["origin"], int)
    p = p * steps[t]
    a = np.frombuffer(raw, "u1", 8 * l["vertexCount"], l["attributes"]).reshape(-1, 8); i = np.frombuffer(raw, "<u2", l["indexCount"], l["indices"]).reshape(-1, 3).astype(int)
    return p, i, a[i[:, 0], 6].astype(int), a[i[:, 0], 4].astype(int) + 256 * a[i[:, 0], 5].astype(int)
def shoot(o, d):
    with tempfile.TemporaryDirectory() as t: np.concatenate([o, d], 1).astype("<f4").tofile(t + "/in"); subprocess.run([view, mesh, t + "/in", t + "/out"], check=True); return np.fromfile(t + "/out", "<i4")
with open(mesh, "rb") as g: g.read(4); np_, nt = struct.unpack("<II", g.read(8))
P = np.memmap(mesh, "<f8", "r", 12, (np_, 3)); T = np.memmap(mesh, "<i4", "r", 12 + 24 * np_, (nt, 3)); own = np.fromfile(path + ".tiles", "<i4"); rng = np.random.default_rng(1)
px, py = np.meshgrid((np.arange(W) + 0.5) / W * 2 - 1, 1 - (np.arange(H) + 0.5) / H * 2)
def spare(p, i, ok, tol):
    q = np.round(p * 2048).astype(np.int64); u, inv = np.unique(q, axis=0, return_inverse=True); inv = inv.ravel(); t = inv[i]; pos = u / 2048; m = len(u)
    all_, good = np.bincount(t.ravel(), minlength=m), np.bincount(t[ok].ravel(), minlength=m); ed = np.concatenate([t[ok][:, [0, 1]], t[ok][:, [1, 2]], t[ok][:, [2, 0]]]); pair = ed[:, 0] * m + ed[:, 1]; back = ed[:, 1] * m + ed[:, 0]; lone = ~np.isin(pair, back); free = (all_ == good) & (good > 2); free[ed[lone].ravel()] = False
    order = np.argsort(ed[:, 0], kind="stable"); s = ed[order]; first = np.searchsorted(s[:, 0], np.arange(m + 1)); used = np.zeros(m, bool); gone = 0; off = []
    for v in np.flatnonzero(free):
        if used[v]: continue
        r = s[first[v]:first[v + 1], 1]; c = pos[r].mean(0); a = pos[r] - c; w, x = np.linalg.eigh(a.T @ a); nrm = x[:, 0]; d = max(np.abs(a @ nrm).max(), abs((pos[v] - c) @ nrm))
        if d < tol: used[v] = True; used[r] = True; gone += 2
    return gone
for row in open(views):
    q = row.split()
    if len(q) < 9 or q[0] not in want: continue
    if q[1] == "stand" or "-" in q[2:9]: sys.exit("set the eyes first with eyes.py")
    v = [0.0 if x == "-" else float(x) for x in q[2:9]]; eye = np.array(v[:3])
    eye[1] += 1.65 * (q[1] == "stand"); a = np.array(v[3:6]) - eye; a /= np.linalg.norm(a); r = np.cross(a, [0, 1, 0]); r /= np.linalg.norm(r); up = np.cross(r, a); ty = math.tan(math.radians(v[6]) / 2); tx = ty * W / H
    d = (a + px[..., None] * tx * r + py[..., None] * ty * up).reshape(-1, 3); d /= np.linalg.norm(d, axis=1, keepdims=True); h = shoot(np.broadcast_to(eye, d.shape), d); shown = np.unique(own[h[h >= 0]])
    near = np.linalg.norm(np.maximum(0, np.maximum(lo - eye, eye - hi)), axis=1); pick = np.zeros(len(tiles), int)
    for k in range(1, len(e)): pick[near >= e[k] * scale] = k
    total, table, turf, nextup, flat, farm, sample, weight = 0, {}, 0, 0, 0, {}, [], []; clock = time.time()
    for t in shown:
        k = pick[t]
        while count[t, k] < 0: k += 1
        p, i, kd, pc = part(t, k); total += len(i)
        if not len(i): continue
        g = np.array([names[z].split("/")[0].split("-")[0] for z in np.unique(pc)]); which = g[np.searchsorted(np.unique(pc), pc)]
        cls = np.where(soft[kd], "soft", np.where(stone[kd], "rock", "built"))
        for z, m in zip(*np.unique(np.char.add(np.char.add(which, " "), cls), return_counts=True)): table[z] = table.get(z, 0) + m
        s = soft[kd]; turf += s.sum(); fm = which == "farm"
        for z, m in (("farm", fm), ("yard", which == "yard"), ("rock", (which == "rock") & stone[kd])):
            if m.any(): farm[z] = farm.get(z, 0) + spare(p, i, m, max(e[k], 0.0125) / 2)
        if fm.any(): farm["farm pieces"] = farm.get("farm pieces", 0) + len(np.unique(pc[fm]))
        if s.any():
            flat += spare(p, i, s, max(e[k], 0.0125) / 2); up1 = k + 1
            while up1 < len(e) and count[t, up1] < 0: up1 += 1
            if up1 < len(e): nextup += soft[part(t, up1)[2]].sum()
        c = rng.random(len(i)) < 0.1; w = p[i[c]]; nn = np.cross(w[:, 1] - w[:, 0], w[:, 2] - w[:, 0]); z = np.linalg.norm(nn, axis=1); fine = z > 1e-9; nn = nn[fine] / z[fine][:, None]
        sample.append(np.concatenate([w[fine].mean(1) + nn * (e[k] + 0.03), nn], 1)); weight += list(np.char.add(np.char.add(which[c][fine], " "), cls[c][fine]))
    s = np.concatenate(sample); weight = np.array(weight); N = 14; g = rng.normal(size=(len(s), N, 3)); g /= np.linalg.norm(g, axis=2, keepdims=True); g *= np.sign(np.einsum("ijk,ik->ij", g, s[:, 3:]))[..., None]; g[:, 0] = s[:, 3:]
    o = np.repeat(s[:, None, :3], N, 1).reshape(-1, 3); g = g.reshape(-1, 3); h = shoot(o, g); hitn = np.zeros(len(h)); far = np.full(len(h), 1e9); ok = h >= 0; w = P[T[h[ok]].ravel()].reshape(-1, 3, 3); nn = np.cross(w[:, 1] - w[:, 0], w[:, 2] - w[:, 0]); hitn[ok] = np.einsum("ij,ij->i", nn, g[ok]); far[ok] = np.einsum("ij,ij->i", w[:, 0] - o[ok], nn) / hitn[ok]
    back = ok & (hitn > 0); close = ok & (np.abs(far) < 0.15); bad = (back | close).reshape(-1, N).mean(1); buried = bad >= 0.999; mostly = bad >= 0.85
    print(farm)
    print(f"\n{row.split()[0]}: really seen {total}, soft ground {turf}; flat points that can go without moving the surface by half a level step: {flat} triangles in one pass; soft ground one level coarser would have {nextup} (saves {turf - nextup})")
    for z, m in sorted(table.items(), key=lambda x: -x[1])[:22]: b = weight == z; print(f"  {z:26s} {m:7d}  buried {10 * buried[b].sum():6d}  nearly {10 * mostly[b].sum():6d}")
    print(f"  buried in all {10 * buried.sum()}, nearly {10 * mostly.sum()}; {time.time() - clock:.0f} s", flush=True)

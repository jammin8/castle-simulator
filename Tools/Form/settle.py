import json, os, re, subprocess, sys, time
import numpy as np
from scipy import ndimage as nd
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
import foot
HANG = re.compile(r"grille|leaf|chain|bell|lamp|lantern|rope|bucket|hoist|winch|shutter|sign|banner|bay|slide|hook")

def cast(hit, path, o, d, stem):
    q = np.empty((len(o), 6), "<f4"); q[:, :3] = o; q[:, 3:] = d; q.tofile(stem + ".rays"); subprocess.run([hit, path, stem + ".rays", stem + ".hits"], check=True); h = np.fromfile(stem + ".hits", "<i4"); os.remove(stem + ".rays"); os.remove(stem + ".hits"); return h

def store(path, p):
    with open(path, "r+b") as f: f.seek(12); f.write(np.ascontiguousarray(p, "<f8").tobytes())
    for e in (".tree",):
        if os.path.exists(path + e): os.remove(path + e)

def loose(stem, hit, turns=3):
    path = stem + ".vmsh"; p, t, kind, tag = foot.mesh(path); p = p.copy(); _, tags = foot.names(stem + ".names"); n, c = connected_components(coo_matrix((np.ones(2 * len(t), "i1"), (np.r_[t[:, 0], t[:, 1]], np.r_[t[:, 1], t[:, 2]])), shape=(len(p), len(p))), directed=False)
    size = np.bincount(c[t[:, 0]], minlength=n); main = size.argmax(); live = np.flatnonzero((size > 0) & (np.arange(n) != main)); owner = np.zeros(n, int); owner[c[t[:, 0]]] = tag; hang = np.array([bool(HANG.search(tags.get(int(owner[k]), ("", ""))[0])) or tags.get(int(owner[k]), ("", ""))[1] == "gates" for k in range(n)]) if n < 200000 else np.zeros(n, bool)
    past = (np.abs(p[:, [0, 2]]) > 4096).any(1)
    if past.any(): p[:, 0] = np.clip(p[:, 0], -4096, 4096); p[:, 2] = np.clip(p[:, 2], -4096, 4096); store(path, p); print(int(past.sum()), "points brought back to the rim of the world")
    v = np.flatnonzero((c != main) & (size[c] > 0)); low = np.full(n, 1e9); high = np.full(n, -1e9); np.minimum.at(low, c, p[:, 1]); np.maximum.at(high, c, p[:, 1]); first = None; moved = {}
    for turn in range(turns):
        h = cast(hit, path, p[v] - [0, 0.0015, 0], (0, -1, 0), stem + ".settle"); a, b, d = (p[t[h, i]] for i in range(3)); m = np.cross(b - a, d - a); ok = (h >= 0) & (np.abs(m[:, 1]) > 1e-12); y = np.where(ok, a[:, 1] - (m[:, 0] * (p[v, 0] - a[:, 0]) + m[:, 2] * (p[v, 2] - a[:, 2])) / np.where(ok, m[:, 1], 1), -1e9); other = ok & (c[t[h, 0]] != c[v]); inside = other & (m[:, 1] < 0); gap = np.where(other & (m[:, 1] > 0), p[v, 1] - y, 1e9)
        least = np.full(n, 1e9); np.minimum.at(least, c[v], gap); held = np.zeros(n, bool); held[c[v[inside]]] = True; air = live[(least[live] > 0.004) & (least[live] < 1e8) & ~held[live] & ~hang[live]]
        if first is None: first = air.copy()
        if not len(air) or turn == turns - 1: break
        drop = np.zeros(n)
        for k in air:
            g = least[k]; tall = high[k] - low[k]
            if g < 1.5: drop[k] = g + min(0.05, 0.15 * tall); moved[k] = moved.get(k, 0) + drop[k]
        p[v, 1] -= drop[c[v]]; store(path, p)
    waste = [k for k in air if least[k] > 0.3 and size[k] < 4000 and (tags.get(int(owner[k])) or ("none",))[0] in ("none", "rock")]
    lines = json.load(open(os.path.join(os.path.dirname(stem), "..", "ways.json")))["ways"]; far = [k for k, g in moved.items() if g > 0.3 and size[k] < 4000]; block = []
    for k in far:
        q = p[c == k]
        for w in lines:
            r = np.array([a[:2] for a in w["points"]], float); a, d = r[:-1], np.diff(r, axis=0); u = np.clip(((q[:, None, [0, 2]] - a) * d).sum(2) / np.maximum((d * d).sum(1), 1e-9), 0, 1); e = np.linalg.norm(q[:, None, [0, 2]] - a - u[..., None] * d, axis=2)
            if e.min() < 0.8: block.append(k); break
    if block: print(f"stones that fell on a way taken out: {len(block)}, {[(tags.get(int(owner[k])), np.round(p[c == k].mean(0), 1).tolist()) for k in block]}")
    waste += [k for k in block if k not in waste]
    if waste:
        keep = ~np.isin(c[t[:, 0]], waste); print(f"crumbs of rock hanging in the air taken out: {len(waste)}, {int((~keep).sum())} triangles, at {[np.round(p[c == k].mean(0), 1).tolist() for k in waste[:6]]}"); t, kind, tag = t[keep], kind[keep], tag[keep]
        with open(path, "wb") as f: f.write(b"VMSH" + np.array([len(p), len(t)], "<u4").tobytes() + p.astype("<f8").tobytes() + t.astype("<i4").tobytes() + kind.astype("u1").tobytes() + tag.astype("<i4").tobytes())
        store(path, p); air = np.array([k for k in air if k not in waste], int)
    left = [(least[k], tags.get(int(owner[k])), np.round(p[c == k].mean(0), 1).tolist()) for k in air]; print(f"loose pieces in the mesh: {len(live)}, in the air before {len(first)}, set down {len(moved)} by {np.median(list(moved.values())) if moved else 0:.3f} m at the middle, most {max(moved.values(), default=0):.2f}; still in the air {len(left)}")
    for g, name, at in sorted(left, key=lambda q: -q[0])[:12]: print(f"  in the air by {g:.3f} m: {name} at {at}")

def shapes(rng, count, points, cuts):
    from manifold3d import Manifold
    out = []
    while len(out) < count:
        q = rng.normal(size=(points, 3)); q /= np.linalg.norm(q, axis=1, keepdims=True); q *= np.array([0.5, rng.uniform(0.24, 0.36), rng.uniform(0.34, 0.46)]) * rng.uniform(0.82, 1.08, (points, 1)); m = Manifold.hull_points(q.astype(np.float32))
        for _ in range(cuts): a = rng.normal(size=3); a[1] *= 0.6; a /= np.linalg.norm(a); m = m.trim_by_plane((-a).tolist(), -float(rng.uniform(0.62, 0.9) * np.abs(a * [0.5, 0.3, 0.4]).sum()))
        b = np.array(m.bounding_box()); m = m.translate(tuple(-(b[:3] + b[3:]) / 2)).simplify(0.012)
        if not m.is_empty() and m.num_tri() > 10: s = m.to_mesh(); out.append((np.asarray(s.vert_properties)[:, :3].astype(float), np.asarray(s.tri_verts).astype(int)))
    return out

def stones(stem, now, hit, seed=77):
    import plan
    from world import LAND
    rng = np.random.default_rng(seed); path = stem + ".vmsh"; p, t, kind, tag = foot.mesh(path); names, tags = foot.names(stem + ".names"); shape = (1153, 1025); z, x = np.mgrid[0:1153, 0:1025] * 0.5; x -= 256; z -= 312
    g = np.fromfile(f"{now}/inner.f32", "<f4").reshape(shape).astype(float); k = np.fromfile(f"{now}/inner-kind.u8", "u1").reshape(shape); K = {n: i for i, n in enumerate(LAND)}
    dense = dict(turf=0.55, soil=1.0, gravel=1.1, broken=2.4, coarse_scree=2.6, fine_scree=0.8, boulders=3.0, mud=0.15, bog=0, bed_shallow=1.3, bed_deep=0.6, road=0.03, snow=0, slab=0.4, cliff=0.15, brush=0.8, forest=0.6, cut=0.3); m = np.zeros(shape)
    for n, v in dense.items(): m[k == K[n]] = v
    soft = nd.gaussian_filter(g, 3); gz, gx = np.gradient(soft, 0.5); slope = np.hypot(gx, gz); firm = nd.gaussian_filter(np.fromfile(f"{now}/inner-hard.u8", "u1").reshape(shape) / 255.0, 3); m = np.where(k >= len(LAND), 0.45 + 1.3 * np.clip((slope - 0.25) / 0.5, 0, 1) + 0.8 * np.clip((firm - 0.3) / 0.4, 0, 1), m); m = nd.gaussian_filter(m, 1.5); below = nd.gaussian_filter(g, 14) - nd.gaussian_filter(g, 3); m *= 1 + 2.2 * np.clip(below / 1.2, 0, 1) - 0.6 * np.clip(-below / 1.2, 0, 1); m *= np.clip((1.05 - slope) / 0.3, 0, 1)
    def far(points, closed=False):
        q = np.ones(shape, bool); r = np.asarray([a[:2] for a in points], float); r = np.vstack([r, r[:1]]) if closed else r
        for a, b in zip(r, r[1:]): s = a + (b - a) * np.linspace(0, 1, int(np.hypot(*(b - a)) / 0.2) + 2)[:, None]; i, j = np.round((s[:, 1] + 312) * 2).astype(int), np.round((s[:, 0] + 256) * 2).astype(int); ok = (i >= 0) & (j >= 0) & (i < 1153) & (j < 1025); q[i[ok], j[ok]] = False
        return nd.distance_transform_edt(q) * 0.5
    ring = [tuple(q[:2]) for q in plan.ring()]; wall = far(ring, True); inside = np.zeros(shape, bool)
    for (ax, az), (bx, bz) in zip(ring, ring[1:] + ring[:1]): inside ^= ((az > z) != (bz > z)) & (x < (bx - ax) * (z - az) / ((bz - az) or 1e-9) + ax)
    m *= np.where(inside, 0.02, 1 + 1.6 * np.exp(-np.maximum(wall - 1, 0) / 3)); tracks = json.load(open(f"{now}/tracks.json")); wide = {r["name"]: r["width"] for r in plan.ROADS}; way = np.full(shape, 1e9)
    for n, line in tracks.items():
        d = far(line) - wide.get(n, 1.6) / 2; way = np.minimum(way, d); m *= 1 + 0.9 * np.exp(-((d - 0.7) / 0.6) ** 2)
    for l in open(stem + ".ways"):
        q = [tuple(float(v) for v in a.split(",")) for a in l.split()[2:]]
        if len(q) > 1: way = np.minimum(way, far([(a[0], a[2]) for a in q]) - 0.5)
    for l in open(f"{now}/trod-plan.txt"):
        q = l.split(); v = np.array(q[3:], float).reshape(-1, 2)
        if len(v) > 1: way = np.minimum(way, far(v) - (float(q[2]) if q[0] == "lane" else 0.5 * float(q[2])))
    for q in plan.GATES.values(): way = np.minimum(way, np.hypot(x - q["at"][0], z - q["at"][1]) - q["width"] / 2 - 2)
    patch = nd.gaussian_filter(rng.normal(size=shape), 7); patch = np.exp(1.1 * patch / patch.std() - 0.6); knot = nd.gaussian_filter(rng.normal(size=shape), 1.6); m *= patch * np.exp(0.9 * knot / knot.std() - 0.4); reach = np.minimum(wall, np.maximum(way, 0) + 6); near = np.minimum(np.where(inside, 0, wall), 400); m *= np.where(inside, 1, 1 + 1.7 * np.clip((30 - reach) / 14, 0, 1))
    trod = (reach < 22) & (near < 75); m *= np.where(trod, 0.62, np.where(reach < 14, 0.4, np.where(near < 95, 0.26, 0.10))); least = np.where(trod, 0.15, np.where((near < 95) | (reach < 14), 0.24, np.where(near < 170, 0.42, 0.75))); count = 0.17 * (0.2 / least) ** 2.2 * m * 0.25; at = np.repeat(np.arange(count.size), rng.poisson(count.ravel())); size = least.ravel()[at] * (1 - rng.uniform(0, 1, len(at)) * (1 - (0.12) ** 1.55)) ** (-1 / 1.55); size = np.minimum(size, np.where(near.ravel()[at] < 95, 1.1, 2.2))
    px, pz = x.ravel()[at] + rng.uniform(-0.25, 0.25, len(at)), z.ravel()[at] + rng.uniform(-0.25, 0.25, len(at)); d = way.ravel()[at]; keep = (d > 0.35 * size + 0.15) | ((size < 0.22) & (rng.uniform(size=len(at)) < 0.25) & (d < -0.2)); keep &= (np.abs(px) < 250) & (pz > -306) & (pz < 258); px, pz, size = px[keep], pz[keep], size[keep]; turn = rng.uniform(0, 2 * np.pi, len(px))
    ring_ = [(0, 0)] + [(0.36 * np.cos(a), 0.36 * np.sin(a)) for a in np.arange(5) * 2 * np.pi / 5]; top = g[np.clip(((pz + 312) * 2).astype(int), 0, 1152), np.clip(((px + 256) * 2).astype(int), 0, 1024)] + 6
    o = np.concatenate([np.c_[px + a * size, top, pz + b * size] for a, b in ring_]); h = cast(hit, path, o, (0, -1, 0), stem + ".stones"); q = p[t[h, 0]]; n = np.cross(p[t[h, 1]] - q, p[t[h, 2]] - q); n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    ok = ((h >= 0) & (kind[h] < len(LAND)) & (n[:, 1] > 0.3)).reshape(len(ring_), -1).all(0) & (n[:len(px), 1] > 0.72); ys = (q[:, 1] - (n[:, 0] * (o[:, 0] - q[:, 0]) + n[:, 2] * (o[:, 2] - q[:, 2])) / np.maximum(n[:, 1], 0.3)).reshape(len(ring_), -1)
    ok &= ys.max(0) - ys.min(0) < 0.75 * size; bodies = shapes(rng, 14, 13, 2) + shapes(rng, 8, 24, 4); tall = np.array([b[0][:, 1].max() - b[0][:, 1].min() for b in bodies]); which = np.where(size > 0.5, 14 + rng.integers(0, 8, len(size)), rng.integers(0, 14, len(size))); sink = rng.uniform(0.28, 0.55, len(size)); y = ys.min(0) + size * tall[which] * (0.5 - sink); rows = np.c_[px, y, pz, turn, np.zeros(len(px)), size]; old = [c for c in json.load(open(stem + ".copies")) if not c["name"].startswith("stone/")]; made = 0
    for i, (v, f) in enumerate(bodies):
        s = ok & (which == i)
        if s.any(): old.append(dict(name=f"stone/{i}", part="form", kind="boulders", frames=np.round(rows[s], 4).tolist(), points=np.round(v, 4).tolist(), faces=f.tolist())); made += int(s.sum()) * len(f)
    json.dump(old, open(stem + ".copies", "w")); s = size[ok]; print(f"stones laid on the finished ground: {ok.sum()} of {len(ok)} tried, {made} triangles as copies, {(s < 0.24).sum()} under 24 cm, {(s > 0.6).sum()} over 60 cm; within 30 m of the walls {(near[np.clip(((pz[ok] + 312) * 2).astype(int), 0, 1152), np.clip(((px[ok] + 256) * 2).astype(int), 0, 1024)] < 30).sum()}")

if __name__ == "__main__":
    stem, now, hit = sys.argv[1:4]; what = sys.argv[4:] or ["loose", "stones"]; t0 = time.time()
    if "loose" in what: loose(stem, hit); print(f"  {time.time() - t0:.1f} s")
    if "stones" in what: stones(stem, now, hit); print(f"  {time.time() - t0:.1f} s")

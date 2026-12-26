import numpy as np, json, sys, time, os, heapq
from scipy import ndimage as nd
from scipy.interpolate import LinearNDInterpolator
from scipy.spatial import cKDTree, Delaunay
S = 0.25
LOOSE = ("brush", "path", "tracks", "wood", "forest", "scree", "coppice", "orchard", "tree line", "thicket", "wind-bent", "dead trees", "fallen trees", "hanging valley", "cirque", "avalanche", "combe", "tunnel", "ravine", "landslip", "cut bank", "valley", "cone", "brush", "terrace")
ROCK, BED, ROAD = (0, 1, 2, 16, 17), (14, 15), 13
def bank(l, X, Z):
    h = None
    for q, half in l.job.get("beds", []):
        q = dense(q, .1); d, i = cKDTree(q[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=3, workers=-1); y = np.where(np.isfinite(d), q[np.minimum(i, len(q) - 1), 2] + np.maximum(0, d - half) * 1.6, 1e4).reshape(X.shape); h = y if h is None else np.minimum(h, y)
    return h
def ease(a, b, v): t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def dense(q, gap=0.25):
    q = np.asarray(q, float); s = np.r_[0, np.cumsum(np.hypot(*np.diff(q[:, :2], axis=0).T))]; t = np.arange(0, s[-1] + gap / 2, gap); return np.c_[tuple(np.interp(t, s, q[:, i]) for i in range(q.shape[1]))]
def smooth(q, w):
    if len(q) < 5: return q
    n = min(int(3 * w), len(q) - 1); a, b = 2 * q[0] - q[n:0:-1], 2 * q[-1] - q[-2:-n - 2:-1]; return nd.gaussian_filter1d(np.r_[a, q, b], w, axis=0)[n:-n]
def drift(rng, n, w): v = nd.gaussian_filter1d(rng.standard_normal(n + int(8 * w)), w)[int(4 * w):][:n]; return v * np.sqrt(2 * np.sqrt(np.pi) * w)
class Land:
    def __init__(l, job, box=None):
        l.job = job; g = job["grid"]; l.x0, l.z0, l.nz, l.nx, l.s = g["x0"], g["z0"], g["nz"], g["nx"], g["step"]
        l.h = l.read("height", "<f4").astype(float); l.kind = l.read("kind", "u1"); l.damp = l.read("damp", "u1") / 255; l.deep = l.read("depth", "u1") / 20; l.wet = l.read("wet", "u1") / 255
        l.whole = (l.x0, l.x0 + (l.nx - 1) * l.s, l.z0, l.z0 + (l.nz - 1) * l.s); l.box = box or l.whole
        x0, x1, z0, z1 = l.box; l.x = np.arange(x0, x1 + 1e-6, S); l.z = np.arange(z0, z1 + 1e-6, S); l.X, l.Z = np.meshgrid(l.x, l.z); l.shape = l.X.shape
    def read(l, n, t): return np.fromfile(l.job[n], t).reshape(l.nz, l.nx)
    def load(l, n): return json.load(open(l.job[n]))
    def up(l, a, order=1): return nd.map_coordinates(a.astype(float), [(l.Z - l.z0) / l.s, (l.X - l.x0) / l.s], order=order, mode="nearest")
    def near(l, a): return a[np.clip(((l.Z - l.z0) / l.s).round().astype(int), 0, l.nz - 1), np.clip(((l.X - l.x0) / l.s).round().astype(int), 0, l.nx - 1)]
    def at(l, a, x, z): return nd.map_coordinates(a, [np.atleast_1d((np.asarray(z, float) - l.z[0]) / S), np.atleast_1d((np.asarray(x, float) - l.x[0]) / S)], order=1, mode="nearest")
    def noise(l, size, seed):
        q = size / 4; i0, j0 = int(np.floor(l.x[0] / q)) - 9, int(np.floor(l.z[0] / q)) - 9; nx, nz = int((l.x[-1] - l.x[0]) / q) + 20, int((l.z[-1] - l.z[0]) / q) + 20; a = (np.arange(nx) + i0).astype(np.int64)[None, :]; b = (np.arange(nz) + j0).astype(np.int64)[:, None]
        v = (a * 73856093 ^ b * 19349663 ^ seed * 83492791) & 0xffffffff; v = (v ^ (v >> 15)) * 0x2c1b3c6d & 0xffffffff; v = (v ^ (v >> 12)) * 0x297a2d39 & 0xffffffff; v = (v ^ (v >> 15)) & 0xffffffff; n = nd.gaussian_filter(v / 2 ** 32 - .5, 1.6) * 19.65; return nd.map_coordinates(n, [l.Z / q - j0, l.X / q - i0], order=3, mode="nearest")
    def off(l, pts, reach): d, i = cKDTree(pts).query(np.c_[l.X.ravel(), l.Z.ravel()], distance_upper_bound=reach, workers=-1); return np.where(np.isfinite(d), d, 99).reshape(l.shape), np.minimum(i, len(pts) - 1).reshape(l.shape)
    def inside(l, pts, m=0): x0, x1, z0, z1 = l.box; pts = np.asarray(pts); return (pts[:, 0] > x0 - m) & (pts[:, 0] < x1 + m) & (pts[:, 1] > z0 - m) & (pts[:, 1] < z1 + m)
def far_line(l, lines, reach):
    pts, half = [], []
    for q, w in lines: q = dense([[float(v) for v in a[:2]] for a in q], .3); pts.append(q); half.append(np.full(len(q), w))
    pts = np.concatenate(pts) if pts else np.zeros((0, 2)); half = np.concatenate(half) if len(pts) else np.zeros(0); i = l.inside(pts, reach + 8) if len(pts) else np.zeros(0, bool)
    if not i.any(): return np.full(l.shape, 99.)
    out = np.full(l.shape, 99.); pts, half = pts[i], half[i]
    for w in np.unique(half.round(1)): out = np.minimum(out, l.off(pts[half.round(1) == w], reach + w)[0] - w)
    return out
def holds(l):
    plan, water, ways, places = l.load("plan"), l.load("water"), l.load("ways")["ways"], l.load("places"); k = np.zeros(l.shape); put = lambda v: np.maximum(k, v)
    rock = np.isin(l.kind, ROCK) & ~l.free; lab, n = nd.label(rock, np.ones((3, 3))); high = np.r_[0, nd.maximum(np.abs(l.h - nd.gaussian_filter(l.h, 4 / l.s)), lab, range(1, n + 1))][lab]; size = np.r_[0, nd.sum(rock, lab, range(1, n + 1))][lab] * l.s ** 2; face = rock & ((size >= 10) | ((size >= 2.5) & (high > .7))); d = nd.distance_transform_edt(~face) * l.s; rockd = l.up(d); k = put(1 - ease(1, 4, rockd)); crumb = nd.gaussian_filter((rock & ~face).astype(float), 1.) * (d > 4); roadd = l.up(nd.distance_transform_edt(l.kind != ROAD) * l.s); k = put(1 - ease(.3, 1.8, roadd))
    bedd = l.up(nd.distance_transform_edt(~np.isin(l.kind, BED)) * l.s); firm0 = k.copy(); k = put(1 - ease(.8, 2.8, bedd)); streams = [([(q["x"], q["z"]) for q in s["points"]], max(max(q["left"], q["right"]) for q in s["points"][::4])) for s in water["streams"].values()] + [(s["outline"] + s["outline"][:1], .5) for s in water["still"]]; streams += [(q, w) for q, w in l.job.get("open", [])]; streamd = far_line(l, streams, 6); k = put(1 - ease(.8, 2.8, streamd)); bank = k.copy(); k = firm0
    ring = np.array(plan["ring"], float); walls = [(np.r_[ring, ring[:1]], 2.)] + [(w["line"], w["thick"] / 2) for w in plan["walls"].values()] if isinstance(plan["walls"], dict) else [(np.r_[ring, ring[:1]], 2.)]; foot = far_line(l, walls, 8); inn = np.zeros(l.shape, bool)
    for (ax, az), (bx, bz) in zip(ring, np.roll(ring, -1, 0)): inn ^= ((az > l.Z) != (bz > l.Z)) & (l.X < (bx - ax) * (l.Z - az) / ((bz - az) or 1e-9) + ax)
    tw = plan["towers"]; bl = plan["buildings"]
    for t in (tw.values() if isinstance(tw, dict) else tw): foot = np.minimum(foot, np.hypot(l.X - t["at"][0], l.Z - t["at"][1]) - t["radius"])
    for b in (bl.values() if isinstance(bl, dict) else bl): c, s = np.cos(b["turn"]), np.sin(b["turn"]); u, v = (l.X - b["at"][0]) * c + (l.Z - b["at"][1]) * s, (l.Z - b["at"][1]) * c - (l.X - b["at"][0]) * s; foot = np.minimum(foot, np.hypot(np.maximum(abs(u) - b["size"][0] / 2, 0), np.maximum(abs(v) - b["size"][1] / 2, 0)))
    k = put(np.where(inn, 1, 1 - ease(3, 5, foot))); tight = np.maximum.reduce([1 - ease(.6, 2.2, rockd), 1 - ease(.5, .9, roadd), np.where(inn, 1, 1 - ease(3, 3.6, foot))]); own = [q for q in places if q.get("at") and not any(t in q["kind"] for t in LOOSE)]
    for q in own: r = min(q.get("radius", 4), 16); k = put(1 - ease(r + 1, r + 4, np.hypot(l.X - q["at"][0], l.Z - q["at"][-1])))
    for x, z, r in l.job.get("rings", []): k = put(1 - ease(r + 1, r + 4, np.hypot(l.X - x, l.Z - z)))
    for x, z, r in l.job.get("keeps", []): d = np.hypot(l.X - x, l.Z - z); k = put(1 - ease(r, r + 3, d)); tight = np.maximum(tight, 1 - ease(r, r + 1.5, d))
    front = l.load("front"); k = put(1 - ease(.5, 4, far_line(l, [(q["line"], max(q["top"]) / 2) for q in front["ditches"]] + [(front["forework"][n], 1.) for n in ("palisade", "palisade_east")], 6))); a, b, c, d = l.job["ditch"]; k = put(1 - ease(.5, 4, np.hypot(np.maximum(np.maximum(a - l.X, l.X - b), 0), np.maximum(np.maximum(c - l.Z, l.Z - d), 0))))
    firm = k.copy(); k = np.maximum(k, bank); held = k.copy(); walk = [w for w in ways if len(w["points"]) > 1]; wayd = far_line(l, [(w["points"], min(w["width"], 4) / 2) for w in walk], 12); k = put(1 - ease(.4, 2.2, wayd)); by = {w["id"]: w for w in walk}
    for n, r in l.job["fixed_ways"].items():
        if n in by: e = 1 - ease(r, r + 5, far_line(l, [(by[n]['points'], 0)], r + 6)); k = put(e); firm = np.maximum(firm, e)
    lanes = [(q["points"], q["width_m"]) for q in l.load("lanes")["lines"] if len(q["points"]) > 1]; laned = far_line(l, [(q, w / 2 if w > 3 else .6) for q, w in lanes], 12); st = l.load("stands"); spots = [(s["at"][0], s["at"][-1], 4.) for s in st["stands"]]; standd = np.full(l.shape, 99.)
    for x, z, r in spots: standd = np.minimum(standd, np.hypot(l.X - x, l.Z - z) - r)
    k = put(1 - ease(0, 3, standd)); lw = far_line(l, [(q, .6) for q, w in lanes if w <= 3], 12); k = put(1 - ease(.4, 2.2, lw))
    edge = np.minimum(np.minimum(l.X - l.whole[0], l.whole[1] - l.X), l.Z - l.whole[2]); south = 1 - ease(.5, 15, l.whole[3] - l.Z); k = put(np.maximum(south, 1 - ease(l.job["edge"] + .5, l.job["edge"] + 8, edge))); men = np.minimum.reduce([wayd, laned, standd, roadd])
    for q in own: men = np.minimum(men, np.hypot(l.X - q["at"][0], l.Z - q["at"][-1]) - min(q.get("radius", 4), 16)) if q.get("made") == "people" else men
    men = np.minimum(men, nd.distance_transform_edt(~((l.X > -86) & (l.X < 88) & (l.Z > 4) & (l.Z < 206))) * S)
    e1 = np.maximum(south, 1 - ease(l.job["edge"] + .5, l.job["edge"] + 4, edge)); fixed = np.zeros(l.shape)
    for n, g in l.job["fixed_ways"].items():
        if n in by: fixed = np.maximum(fixed, 1 - ease(g, g + .6, far_line(l, [(by[n]["points"], 0)], g + 6)))
    cuts = 1 - ease(.5, 1.2, far_line(l, [(q["line"], max(q["top"]) / 2) for q in front["ditches"]] + [(front["forework"][n], 1.) for n in ("palisade", "palisade_east")], 6)); wall = 1 - ease(.5, 2, np.hypot(np.maximum(np.maximum(a - l.X, l.X - b), 0), np.maximum(np.maximum(c - l.Z, l.Z - d), 0)))
    wet = 1 - ease(.5, 1.4, np.minimum(bedd, streamd)); tight = np.maximum.reduce([tight, wet, e1, fixed, cuts, wall, 1 - ease(.5, .9, wayd), 1 - ease(.5, .9, lw), 1 - ease(0, .5, standd)]); by_way = np.minimum.reduce([wayd, lw, laned, standd, roadd]); cap = np.where(laned < .25, .10, np.where(by_way < 3, .15, .15 + 9 * ease(3, 5.5, by_way)))
    for q in own: cap = np.where(np.hypot(l.X - q["at"][0], l.Z - q["at"][-1]) < min(q.get("radius", 4), 16), np.minimum(cap, .15), cap)
    placed = (cap < .16) & (by_way > 3.6); kept = placed | (by_way < .5) | (np.maximum.reduce([fixed, e1, cuts, wall, 1 - ease(3, 3.6, foot)]) > .5) | inn; broad = kept & ((np.minimum.reduce([laned, standd, roadd]) < .5) | (np.maximum.reduce([fixed, e1]) > .5) | placed); lone = nd.binary_opening(broad, iterations=4)
    lock = np.maximum.reduce([1 - ease(.3, 1.6, rockd), 1 - ease(.8, 2.6, np.minimum(bedd, streamd)), 1 - ease(14, 16, np.hypot(l.X - 6, l.Z - 26)), np.where(inn, 1, 1 - ease(3, 4.5, foot)), e1, cuts, wall, np.maximum.reduce([1 - ease(r, r + 1.5, np.hypot(l.X - x, l.Z - z)) for x, z, r in l.job.get("keeps", [])] or [k * 0])])
    for n, r in l.job["fixed_ways"].items():
        if n in by and r < 10: lock = np.maximum(lock, 1 - ease(r, r + 1, far_line(l, [(by[n]["points"], 0)], r + 6)))
    for x, z, turn, *_ in l.job.get("pads", []): lock = np.maximum(lock, 1 - ease(9, 11, np.hypot(l.X - x, l.Z - z)))
    for a_, b_, c_, d_, y_ in l.job.get("level", []): lock = np.maximum(lock, ((l.X > a_ - 1) & (l.X < b_ + 1) & (l.Z > c_ - 1) & (l.Z < d_ + 1)).astype(float))
    paved = 1 - ease(.5, 1.6, roadd); l.keep = dict(paved=paved, bare=lock, broad=nd.distance_transform_edt(~lone) * S, slim=nd.distance_transform_edt(~kept) * S, lock=np.maximum(lock, paved), tread=np.minimum(wayd, lw), lane=laned, stand=standd, wet=np.minimum(bedd, streamd))
    return dict(rim=np.maximum(e1, south), cap=cap, tight=tight, face=face, crumb=l.up(crumb), k=k, firm=firm, bed=np.minimum(bedd, streamd), rock=rockd, road=roadd, stream=streamd, foot=np.where(inn, 0, foot), way=np.minimum(wayd, lw), lane=laned, men=men, stand=standd, lanes=lanes, laneline=far_line(l, [(q, 0) for q, w in lanes if w > 3], 12))
def drain(l):
    w = 2; h = nd.gaussian_filter(l.h, 2.2)[::w, ::w]; wet = nd.maximum_filter(np.isin(l.kind, BED), 3)[::w, ::w]; hz, hx = h.shape; low = np.full(h.shape, np.inf); to = np.full(h.size, -1); q = []; done = np.zeros(h.shape, bool); order = []; land = h.copy()
    lines = [[(p["x"], p["z"]) for p in s["points"]] for s in l.load("water")["streams"].values()]
    lines += [q for q, w in l.job.get("open", [])]
    for s in lines: d = dense(s, .5); i, j = ((d[:, 1] - l.z0) / l.s / w).round().astype(int), ((d[:, 0] - l.x0) / l.s / w).round().astype(int); m = (i >= 0) & (j >= 0) & (i < hz) & (j < hx); wet[i[m], j[m]] = True
    for i, j in np.argwhere(wet): heapq.heappush(q, (h[i, j], i, j)); done[i, j] = True
    for i in range(hz):
        for j in (0, hx - 1):
            if not done[i, j]: heapq.heappush(q, (h[i, j] + 3, i, j)); done[i, j] = True
    for j in range(hx):
        for i in (0, hz - 1):
            if not done[i, j]: heapq.heappush(q, (h[i, j] + 3, i, j)); done[i, j] = True
    near = [(a, b, np.hypot(a, b)) for a in (-1, 0, 1) for b in (-1, 0, 1) if a or b]
    while q:
        v, i, j = heapq.heappop(q); order.append(i * hx + j); land[i, j] = max(v if not wet[i, j] else h[i, j], h[i, j])
        for a, b, _ in near:
            y, x = i + a, j + b
            if 0 <= y < hz and 0 <= x < hx and not done[y, x]: done[y, x] = True; to[y * hx + x] = i * hx + j; heapq.heappush(q, (max(h[y, x], v + 1e-5), y, x))
    best = np.zeros(h.shape); pick = to.reshape(h.shape).copy(); idx = np.arange(h.size).reshape(h.shape)
    for a, b, n in near:
        t = np.roll(land, (-a, -b), (0, 1)); g = (land - t) / n; ok = np.zeros(h.shape, bool); ok[1:-1, 1:-1] = True; m = ok & (g > best) & ~wet; best[m] = g[m]; pick[m] = np.roll(idx, (-a, -b), (0, 1))[m]
    pick[wet] = -1; pick = pick.ravel(); area = np.full(h.size, float((w * l.s) ** 2)); rank = np.empty(h.size, int); lv = land.ravel(); o = np.lexsort((np.argsort(np.argsort(order)), lv))[::-1]; pos = np.empty(h.size, int); pos[np.array(order)] = np.arange(len(order)); o = np.lexsort((pos, lv))[::-1]
    for c in o:
        if pick[c] >= 0: area[pick[c]] += area[c]
    gz, gx = np.gradient(h, l.s * w); return dict(to=pick, area=area, slope=np.hypot(gx, gz).ravel(), wet=wet.ravel(), shape=h.shape, step=l.s * w, h=h)
def cached(l):
    import hashlib, pickle
    n = os.path.join(os.path.expanduser("~/.t3/scratch/vesper-form/out/tmp"), "drain-" + hashlib.sha256(l.h.tobytes() + l.kind.tobytes() + open(l.job["water"], "rb").read() + json.dumps(l.job.get("open", [])).encode()).hexdigest()[:16] + ".pickle")
    if not os.path.exists(n): D = drain(l); pickle.dump(D, open(n + str(os.getpid()), "wb")); os.replace(n + str(os.getpid()), n)
    return pickle.load(open(n, "rb"))
def channels(l, D, gate, least, stop=None):
    on = gate.ravel() & ~D["wet"]; to, area = D["to"], D["area"]; keep = np.zeros(on.size, bool)
    for c in np.flatnonzero(on):
        n = 0
        while c >= 0 and not keep[c]: keep[c] = True; c = to[c]
    into = np.zeros(on.size, int); src = np.flatnonzero(keep & (to >= 0)); np.add.at(into, to[src], keep[src]); heads = np.flatnonzero(keep & (into == 0)); hx = D["shape"][1]; heads = heads[np.argsort(-area[heads], kind="stable")]; seen = np.zeros(on.size, bool); out = []
    long = {}
    for c in heads:
        q = []; s = c
        while s >= 0: q.append(s); s = to[s]
        long[c] = len(q)
    for c in sorted(heads, key=lambda c: (-long[c], c)):
        q = []; s = c
        while s >= 0:
            q.append(s)
            if seen[s]: break
            seen[s] = True; s = to[s]
        if len(q) * D["step"] < least: continue
        q = np.array(q); out.append(np.c_[q % hx * D["step"] + l.x0, q // hx * D["step"] + l.z0, area[q], D["slope"][q]])
    return out
def planes(l, H, size, soft, find):
    h = l.h0; hold = H["k"] > .999; low = nd.gaussian_filter(h, size / 4 / S); i = np.arange(int(l.x[0] / size) - 1, int(l.x[-1] / size) + 2); j = np.arange(int(l.z[0] / size) - 1, int(l.z[-1] / size) + 2); a, b = [v.ravel().astype(np.int64) for v in np.meshgrid(i, j)]
    r = lambda s: (((a * 73856093 ^ b * 19349663 ^ s * 83492791) * 2654435761 >> 9) & 0xffff) / 65535 - .5
    g = np.c_[np.clip((a + .5 + .76 * r(1)) * size, l.x[0], l.x[-1]), np.clip((b + .5 + .76 * r(2)) * size, l.z[0], l.z[-1])]; v = l.at(low, *g.T); m = None
    mild = np.clip(.22 + .9 * (H["tan"] - .15), .22, .9); fine = nd.gaussian_filter(h, 1.4 / S); more = np.zeros((0, 2)); mv = np.zeros(0)
    def tin():
        d = nd.distance_transform_edt(~hold) * S; free = l.at(d, *g.T) > size * .3; edge = np.zeros(l.shape, bool); edge[[0, -1]] = True; edge[:, [0, -1]] = True; pick = (((d > 0) & (d <= S * 1.01)) | edge) & (np.indices(l.shape).sum(0) % 3 == 0); p = np.r_[g[free], more, np.c_[l.X[pick], l.Z[pick]]]; w = np.r_[v[free], mv, h[pick]]; p, n = np.unique(p.round(3), axis=0, return_index=True); q = LinearNDInterpolator(Delaunay(p), w[n])(l.X, l.Z); return np.where(np.isfinite(q) & ~hold, q, h)
    m = tin()
    if find: hold = hold | nd.binary_dilation(nd.binary_opening(np.abs(nd.gaussian_filter(h, .6 / S) - m) > mild, iterations=3), iterations=6); m = tin()
    for turn in range(4):
        e = np.abs(fine - m) * ~hold; top = (e == nd.maximum_filter(e, int(4.5 / S) | 1)) & (e > (.2 if find else .75)); q = np.argwhere(top)
        if not len(q): break
        more = np.r_[more, np.c_[l.x[q[:, 1]], l.z[q[:, 0]]]]; mv = np.r_[mv, fine[top]]; m = tin()
    a = 1 - ease(0, 3, nd.distance_transform_edt(~hold) * S); m = nd.gaussian_filter(m, soft / S); return m * (1 - a) + nd.gaussian_filter(h, .35 / S) * a, hold
def turf(l, m, H, amount):
    low = nd.gaussian_filter(m, 1 / S); gz, gx = np.gradient(low, S); tan = np.hypot(gx, gz); C = np.zeros(l.shape, complex); gap = 1.6; P0 = np.clip(1.45 * np.exp(.26 * l.noise(13, 41)), .95, 2.1); h1 = lambda i, j, s: (((i * 73856093 ^ j * 19349663 ^ s * 83492791) * 2654435761 >> 9) & 0xffff) / 65535
    for j in range(int(l.z[0] / gap), int(l.z[-1] / gap) + 1):
        for i in range(int(l.x[0] / gap), int(l.x[-1] / gap) + 1):
            x, z = (i + h1(i, j, 3)) * gap, (j + h1(i, j, 4)) * gap; r, c = int((z - l.z[0]) / S), int((x - l.x[0]) / S)
            if not (0 <= r < l.shape[0] and 0 <= c < l.shape[1]) or amount[r, c] < .02: continue
            a, b = gx[r, c], gz[r, c]; n = np.hypot(a, b) + 1e-6; a, b = a / n, b / n; P = P0[r, c] * (.88 + .24 * h1(i, j, 5)); w = int(4.5 / S); s = slice(max(0, r - w), r + w), slice(max(0, c - w), c + w); X, Z = l.X[s] - x, l.Z[s] - z; u = -(X * a + Z * b); v = X * b - Z * a; C[s] += np.exp(-(u / 1.1) ** 2 - (v / 2.0) ** 2) * np.exp(2j * np.pi * (u / P - low[r, c] / (n * P) + .40 * (h1(i, j, 6) - .5)))
    t = np.mod(np.angle(C) / (2 * np.pi) + .06 * l.noise(1.6, 42), 1); share = .76; s = np.where(t < share, -.06 * t / share, -.06 - .94 * (t - share) / (1 - share)) + t - .3; tall = np.clip(.7 + .2 * l.noise(4.5, 43), .35, 1.0); drop = P0 * np.minimum(tan, .84); return np.minimum(drop, tall) * s * amount
def carve(l, m, line, H, rng, small):
    q = dense(line, .25); wander = 2.6 if small else 3.2; q[:, :2] = smooth(q[:, :2], wander / .25); n = len(q); s = np.arange(n) * .25; t = np.gradient(q[:, :2], axis=0); t /= np.hypot(*t.T)[:, None] + 1e-9; q[:, :2] += np.c_[-t[:, 1], t[:, 0]] * (drift(rng, n, 14) * (.5 if small else .7) * np.minimum(1, np.minimum(s, s[-1] - s) / 6))[:, None]; ok = l.inside(q)
    if ok.sum() < 8: return None
    a = nd.gaussian_filter1d(q[:, 2], 8); g = nd.gaussian_filter1d(q[:, 3], 10); grow = ease(0, 26 if not small else 14, s)
    if small: D = .27 * np.clip((a / a[0]) ** .3 / 1.6, .4, 1) * grow; half = .30 + .25 * grow; side = (1.0, .9)
    else: D = np.clip(.42 * (np.maximum(a, 60) / 160) ** .38, 0, 1.7) * grow * ease(.12, .42, g); half = .3 + .5 * grow * np.clip((a / 600) ** .4, .3, 1.6); side = (1., 1.)
    for ex, ez, *far_ in l.job.get("fade_ends", []):
        e = np.hypot(q[:, 0] - ex, q[:, 1] - ez)
        if e.min() < 1.5: D = D * ease(0, far_[0] if far_ else 9, s[e.argmin()] + 1 - s)
    D = D * np.clip(1 + .22 * drift(rng, n, 16), .45, 1.5); half = half * np.clip(1 + .3 * drift(rng, n, 9), .5, 1.7); xy = q[:, :2]; lim = nd.minimum_filter1d(l.at(H["give"], *xy.T), 5); way = l.at(H["way"], *xy.T); cap = .12 + 2.0 * ease(.8, 6, way); D = np.minimum(D * lim, cap * np.maximum(lim, (way < 3) * (lim > .02))); fro = l.at(H["assault"], *xy.T); D = np.minimum(D, 9 - 8.72 * fro); y = l.at(m, *xy.T); f = y - D
    run = np.minimum.accumulate(np.where(D > .02, f, np.inf)); most = np.minimum(D * 1.8, .32 if small else 2.0); f = np.where(D > .02, np.maximum(np.minimum(f, run), y - most), f); D = np.maximum(y - f, 0); lean = drift(rng, n, 22); left, right = np.clip(1.25 + .5 * lean, .5, 2.4), np.clip(1.25 - .5 * lean, .5, 2.4); low = np.clip(.5 + .5 * lean, 0, 1)
    pad = 7; x0, x1, z0, z1 = xy[ok, 0].min() - pad, xy[ok, 0].max() + pad, xy[ok, 1].min() - pad, xy[ok, 1].max() + pad; c = slice(max(0, int((x0 - l.x[0]) / S)), int((x1 - l.x[0]) / S) + 1); r = slice(max(0, int((z0 - l.z[0]) / S)), int((z1 - l.z[0]) / S) + 1); X, Z = l.X[r, c], l.Z[r, c]
    if X.size == 0: return None
    d, i = cKDTree(xy[ok]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=pad, workers=-1); far = ~np.isfinite(d); i = np.flatnonzero(ok)[np.minimum(i, ok.sum() - 1)]; d = np.where(far, 99, d).reshape(X.shape); i = i.reshape(X.shape); du = np.clip((X - xy[i, 0]) * t[i, 0] + (Z - xy[i, 1]) * t[i, 1], -.25, .25); lerp = lambda v: np.interp(i + du / .25, np.arange(n), v); d = np.where(d > 90, 99, np.sqrt(np.maximum(d ** 2 - du ** 2, 0))); fi, hi, Di = lerp(f), lerp(half), lerp(D); sg = np.sign((X - xy[i, 0]) * -t[i, 1] + (Z - xy[i, 1]) * t[i, 0]); tilt = np.where(sg > 0, left[i], right[i]) * (1 + .22 * H["n2"][r, c]); dn = d + .16 * H["n2"][r, c] + .10 * H["n1"][r, c]; over = np.maximum(0, dn - hi); wall = fi + over * np.clip(tilt, .4, 2.6); ends = ease(.03, .14, Di)
    turfs = np.where(Di > .35, .30 * np.minimum(Di, 1) * np.exp(-((over - .35) / .5) ** 2) * ease(.7, 1.5, H["n3"][r, c]), 0); mm = m[r, c]; low_side = np.where(sg > 0, low[i], 1 - low[i]); dip = .16 * Di * low_side * np.exp(-(np.maximum(0, d - hi) / 2.2) ** 2); lip = mm - dip * (not small); g2 = np.minimum(lip, wall + turfs); cut = (mm - g2) * ends * (d < pad - .5); fans = None
    if not small and len(D) > 40:
        big = D.max(); e = np.flatnonzero((D < .45 * big) & (np.arange(n) > D.argmax())); 
        if big > .5 and len(e): e = e[0]; fans = (*xy[e], *t[e], .30 * big, 2.6 + 2.6 * big)
    return (r, c), np.maximum(cut, 0), xy[ok], D[ok], fans
def slips(l, m, H, tan):
    under = np.minimum(H["cutd"], np.minimum(H["stream"], H["road"] + 1)); score = tan * ease(.62, .80, tan) * ease(28, 16, under) * ease(2.2, 5, under) * ease(1.2, 0.5, tan) * (1 - H["k"]); score = nd.gaussian_filter(score, 2 / S) * (1 + .25 * l.noise(9, 71)); top = (score == nd.maximum_filter(score, int(17 / S) | 1)) & (score > .34); pts = np.argwhere(top); pts = pts[np.lexsort((pts[:, 1], pts[:, 0]))]; gz, gx = np.gradient(nd.gaussian_filter(m, 1.5 / S), S); D = np.zeros(l.shape); bare = np.zeros(l.shape)
    for i, j in pts:
        x, z = l.x[j], l.z[i]; rng = np.random.default_rng([15, int(x * 4) + 9999, int(z * 4) + 9999]); wide, deep = rng.uniform(3.6, 7), rng.uniform(.45, .85); long = wide * rng.uniform(1.0, 1.5); w = int(long * 2.6 / S); s = slice(max(0, i - w), i + w), slice(max(0, j - w), j + w); a, b = gx[i, j], gz[i, j]; n = np.hypot(a, b); a, b = a / n, b / n; X, Z = l.X[s] - x, l.Z[s] - z; v = -(X * a + Z * b) + .3 * long; u = X * b - Z * a; rag = .28 * H["n3"][s] + .16 * H["n1"][s]; t = v / long
        half = wide / 2 * np.where(t < .35, np.sqrt(np.clip(1 - ((.35 - t) / .35) ** 2, 0, 1)), 1 - .25 * np.clip(t - .35, 0, 1)); inn = np.where((t > 0) & (t < 1.1), half - np.abs(u) + rag, -1); inn = np.minimum(inn, v + rag * .8); cut = ease(-.05, .22, inn); down = (deep * (1 - ease(.25, 1.05, t)) + .05) * cut; q = np.exp(-((v - long * 1.12) / (long * .26)) ** 2 - (u / (wide * .48)) ** 2); lobe = ease(.22, .5, q + .07 * H["n3"][s]); D[s] = np.where(down + lobe > .001, -down + lobe * (deep * .36 + .13 * np.maximum(0, H["n3"][s])), D[s]); bare[s] = np.maximum(bare[s], np.maximum(cut, lobe))
    return D, bare, [(float(l.x[j]), float(l.z[i])) for i, j in pts]
def scars(l, m, H, dens, steep):
    g = np.zeros(l.shape); step = 2.0; gz, gx = np.gradient(nd.gaussian_filter(m, 1 / S), S); count = 0
    for j in range(int(l.z[0] / step), int(l.z[-1] / step) + 1):
        for i in range(int(l.x[0] / step), int(l.x[-1] / step) + 1):
            rng = np.random.default_rng([78, i + 9999, j + 9999]); x, z, a = (i + rng.random()) * step, (j + rng.random()) * step, rng.random(); r, c = int((z - l.z[0]) / S), int((x - l.x[0]) / S)
            if not (4 <= r < l.shape[0] - 4 and 4 <= c < l.shape[1] - 4) or a > dens[r, c] * step * step: continue
            wide, tall = rng.uniform(1.0, 3.6), rng.uniform(.14, .42) * steep[r, c]; long = rng.uniform(.8, 1.9); w = int(3.6 / S); s = slice(max(0, r - w), r + w + 1), slice(max(0, c - w), c + w + 1); X, Z = l.X[s] - x, l.Z[s] - z; a, b = gx[r, c], gz[r, c]; n = np.hypot(a, b) + 1e-6; a, b = a / n, b / n; v = -(X * a + Z * b) - rng.uniform(.15, .5) * (X * b - Z * a) ** 2 / wide; u = X * b - Z * a; v = v + .14 * H["n3"][s] + .5 * long; side = np.clip(1 - (np.abs(u) / (wide * .5)) ** 3, 0, 1); hole = np.clip(v / .22, 0, 1) * np.clip(1 - (v - .3) / long, 0, 1); bulge = .35 * np.exp(-((v - long - .45) / .4) ** 2); q = side * tall * (bulge - hole); g[s] = np.where(np.abs(q) > np.abs(g[s]), q, g[s]); count += 1
    return g, count
def stones(l, m, H, dens):
    g = np.zeros(l.shape); step = 2.0; low = nd.gaussian_filter(m, .5 / S); gz, gx = np.gradient(low, S); count = 0
    for j in range(int(l.z[0] / step), int(l.z[-1] / step) + 1):
        for i in range(int(l.x[0] / step), int(l.x[-1] / step) + 1):
            rng = np.random.default_rng([77, i + 9999, j + 9999]); x, z, a = (i + rng.random()) * step, (j + rng.random()) * step, rng.random(); r, c = int((z - l.z[0]) / S), int((x - l.x[0]) / S)
            if not (4 <= r < l.shape[0] - 4 and 4 <= c < l.shape[1] - 4) or a > dens[r, c] * step * step: continue
            s = min(.48 * (1 + rng.pareto(3.4)), 1.2); w = int(s * 1.4 / S) + 2; q = slice(max(0, r - w), r + w + 1), slice(max(0, c - w), c + w + 1); X, Z = l.X[q] - x, l.Z[q] - z; k = rng.integers(5, 8); an = np.linspace(0, 2 * np.pi, k, endpoint=False) + rng.uniform(-.35, .35, k); tx, tz = rng.normal(0, .18, 2); top = s * rng.uniform(.4, .65) + X * tx + Z * tz; st = rng.uniform(1, 1.35)
            for b in an: top = np.minimum(top, (s * rng.uniform(.72, 1.0) - (X * np.cos(b) * st + Z * np.sin(b))) * rng.uniform(.9, 1.7))
            y = top - s * .16 - .45 * (gx[r, c] * X + gz[r, c] * Z) * (np.hypot(X, Z) < s * 1.4); g[q] = np.maximum(g[q], y); count += 1
    return g, count
def cure(l, H):
    out = l.h0.copy(); J = l.job; ways = {}; jobs = []
    for w in l.load("ways")["ways"]: ways.setdefault(w["id"], []).append((w["points"], min(w["width"], 1.6)))
    for w in l.load("lanes")["lines"]: ways.setdefault(w["id"], []).append((w["points"], w["width_m"]))
    for n, most in J["cure"].items(): jobs += [(q, w, most, J.get("grade", {}).get(n), None) for q, w in ways[n]]
    for n, x, z, r, most in J.get("cure_at", []): jobs += [(q, w, most, None, (x, z, r)) for q, w in ways[n]]
    jobs += [(q, w, most, None, None) for q, w, most in J.get("cure_line", [])]
    def limit(v, g):
        lo, hi = v.copy(), v.copy()
        for i in range(1, len(v)): lo[i] = np.minimum(lo[i], lo[i - 1] + g); hi[i] = np.maximum(hi[i], hi[i - 1] - g)
        for i in range(len(v) - 2, -1, -1): lo[i] = np.minimum(lo[i], lo[i + 1] + g); hi[i] = np.maximum(hi[i], hi[i + 1] - g)
        return (lo + hi) / 2 - v
    for turn in range(12):
        for q, w, most, grade, spot in jobs:
            q = np.array([[float(v) for v in a[:2]] for a in q])
            if len(q) < 2: continue
            q = dense(q, .1); t = np.gradient(q, axis=0); t /= np.hypot(*t.T)[:, None] + 1e-9; m = l.inside(q, -1).astype(float)
            if m.sum() < 12: continue
            if spot: m *= 1 - ease(spot[2], spot[2] + 1.5, np.hypot(q[:, 0] - spot[0], q[:, 1] - spot[1]))
            if spot and not m.any(): continue
            o = np.arange(-w / 2 - .3, w / 2 + .31, .2); p = q[:, None] + np.stack([-t[:, 1], t[:, 0]], -1)[:, None] * o[None, :, None]; v = l.at(out, p[..., 0].ravel(), p[..., 1].ravel()).reshape(p.shape[:2]); d = limit(v, (most - .025) / 5)
            if grade: d = d + limit(nd.uniform_filter1d(v + d, 11, axis=0, mode="nearest"), grade * .1)
            d = nd.gaussian_filter(d, (2, .7), mode="nearest") * m[:, None]
            if np.abs(d).max() < .004: continue
            use = np.abs(d).max(1) > .001; u = p[use].reshape(-1, 2); e0 = d[use].ravel(); all_ = np.flatnonzero(nd.binary_dilation(use, iterations=25)); u = p[all_].reshape(-1, 2); e0 = d[all_].ravel(); a, b = u.min(0) - 2.3, u.max(0) + 2.3; c = slice(max(0, int((a[0] - l.x[0]) / S)), int((b[0] - l.x[0]) / S) + 2); s = slice(max(0, int((a[1] - l.z[0]) / S)), int((b[1] - l.z[0]) / S) + 2); X, Z = l.X[s, c], l.Z[s, c]
            dist, i = cKDTree(u).query(np.c_[X.ravel(), Z.ravel()], k=4, distance_upper_bound=2.2, workers=-1); fine = np.isfinite(dist); w4 = np.where(fine, 1 / (dist + .05), 0); e = (np.where(fine, e0[np.minimum(i, e0.size - 1)], 0) * w4).sum(1) / (w4.sum(1) + 1e-9); out[s, c] += (e * (1 - ease(.15, 2.0, np.where(fine[:, 0], dist[:, 0], 9)))).reshape(X.shape)
    return out
def cure_old(l, H, job):
    if not job.get("polish"): return l.h0
    n = job["polish"]["from"]; a = job["cure_at"]; l.job = dict(job, cure_at=a[:n]); o = cure(l, H); l.job = job; return o
def carts(l, H):
    stand = l.load("stands"); out = []
    for q, w in H["lanes"]:
        if w <= 3: continue
        out.append((np.array([a[:2] for a in q], float), 2))
    tracks = []
    for n, (q, k) in enumerate(out):
        q = dense(q, .25)
        if np.hypot(*(q[-1] - q[0])) < 4 or not l.inside(q).any(): continue
        t = np.gradient(q, axis=0); t /= np.hypot(*t.T)[:, None] + 1e-9; nrm = np.c_[-t[:, 1], t[:, 0]]; L = len(q); far = np.arange(L) * .25; rng = np.random.default_rng([31, n]); main = 1.0 * np.tanh(.8 * drift(rng, L, 60)) + .12 * drift(rng, L, 9); tracks.append((q + nrm * main[:, None], np.clip(.95 + .3 * drift(rng, L, 30), .25, 1.3) * ease(-1, 2, far)))
        at = rng.uniform(4, 14)
        while at < far[-1] - 8:
            long = rng.uniform(14, 34); m = (far >= at) & (far <= at + long); u = (far[m] - at) / long; swing = rng.uniform(1.6, 3.0) * rng.choice([-1, 1]); o = main[m] + swing * np.sin(np.pi * np.clip(u * 1.15, 0, 1.6)) * (1 if rng.random() < .5 else np.cos(np.pi * u)) + .1 * drift(rng, m.sum(), 9); c = q[m] + nrm[m] * o[:, None]; tracks.append((c, rng.uniform(.6, .95) * ease(0, .12, u) * ease(1, .82, u))) if m.sum() > 30 else None; at += long + rng.uniform(4, 22)
    return tracks
def polish(l, H, damp, ang):
    K = l.keep; edge = .5 * l.noise(9, 91) + .32 * l.noise(3.4, 92) + .12 * l.noise(1.5, 93); wide = np.clip(11.5 + 2.4 * l.noise(24, 94), 8, 15); near = lambda d, w: ease(.05, 1.0, np.where(d < .01, 0, d / w + .36 * edge * ease(0, .35, d / w)))
    fade = np.minimum(near(K["broad"], wide), near(K["slim"], np.clip(wide * .5, 4, 7))); bend = nd.gaussian_laplace(l.h0, 3 / S) * (3 / S) ** 2; wet = np.clip(.15 + 1.1 * nd.gaussian_filter(l.up(l.wet), 3 / S) + .9 * ease(.35, .9, damp) + .55 * ease(9, 1.5, K["wet"]) + .35 * ease(.02, .25, bend) - .3 * ease(8, 20, ang) + .22 * l.noise(21, 95) + .14 * l.noise(7, 96), 0, 1.25); return fade, wet
def clumps(l, dens, wet, fade, lift):
    g = np.zeros(l.shape); h = lambda i, j, s: (((i * 73856093 ^ j * 19349663 ^ s * 83492791) * 2654435761 >> 9) & 0xffff) / 65535; gap = .8; n = 0; size = .55 * l.noise(5.5, 97)
    for j in range(int(l.z[0] / gap) + 3, int(l.z[-1] / gap) - 3):
        for i in range(int(l.x[0] / gap) + 3, int(l.x[-1] / gap) - 3):
            x, z = (i + h(i, j, 81)) * gap, (j + h(i, j, 82)) * gap; r, c = int((z - l.z[0]) / S), int((x - l.x[0]) / S)
            if h(i, j, 83) > dens[r, c]: continue
            u = h(i, j, 84); v = wet[r, c]; s = np.clip((.36 + .30 * u + .85 * u ** 5) * (.85 + .5 * v) * np.exp(.42 * size[r, c]), .28, 1.35); t = np.clip((.09 + .24 * h(i, j, 85) ** 1.3) * (s / .5) ** .75 * lift[r, c] * 1.05, .035, .48) * (.4 + .6 * fade[r, c]); o = 3.1 * h(i, j, 86); w = int(s * 1.8 / S) + 2; q = slice(max(0, r - w), r + w + 1), slice(max(0, c - w), c + w + 1); X, Z = l.X[q] - x, l.Z[q] - z; th = np.arctan2(Z, X); d = np.hypot(X * np.cos(o) + Z * np.sin(o), (Z * np.cos(o) - X * np.sin(o)) * (1 + .9 * h(i, j, 87))) / s * (1 + .17 * np.sin(3 * th + 6 * h(i, j, 88)) + .08 * np.sin(5 * th + 6 * h(i, j, 89))); g[q] = np.maximum(g[q], t * np.clip(1 - d ** (1.7 + 1.4 * h(i, j, 90)), 0, 1)); n += 1
    return g, n
def K_lock(l): return l.keep['lock']
def worn(l, H, fade, wet, ang):
    K = l.keep; open_ = 1 - K["lock"]; swell = .075 * np.clip(l.noise(11, 101), -1.6, 1.6) +   .052 * np.clip(l.noise(5.5, 102), -1.7, 1.7) + .014 * np.clip(l.noise(2.4, 103), -2, 2); hollow = np.zeros(l.shape); feet = np.zeros(l.shape)
    for n, (q, w) in enumerate(H["lanes"]):
        if w <= 3: continue
        q = dense(np.array([a[:2] for a in q], float), .25)
        if not l.inside(q, 6).any(): continue
        t = np.gradient(q, axis=0); t /= np.hypot(*t.T)[:, None] + 1e-9; nrm = np.c_[-t[:, 1], t[:, 0]]; far = np.arange(len(q)) * .25; rng = np.random.default_rng([61, n]); at = rng.uniform(2, 10)
        while at < far[-1] - 8:
            long = rng.uniform(9, 26); m = (far >= at) & (far <= at + long); side = rng.choice([-1, 1]); u = (far[m] - at) / long; o = side * (w / 2 + rng.uniform(-1.9, 1.4) + rng.uniform(.6, 1.8) * np.sin(np.pi * u) + .15 * drift(rng, m.sum(), 12)); at += rng.uniform(5, 17); deep = rng.uniform(.07, .14) * ease(0, .22, u) * ease(1, .75, u)
            if m.sum() < 25: continue
            for g in (-.725, .725):
                p = q[m] + nrm[m] * (o + g)[:, None]; a, b = p.min(0) - 1.2, p.max(0) + 1.2; c = slice(max(0, int((a[0] - l.x[0]) / S)), max(0, int((b[0] - l.x[0]) / S) + 1)); r = slice(max(0, int((a[1] - l.z[0]) / S)), max(0, int((b[1] - l.z[0]) / S) + 1)); X, Z = l.X[r, c], l.Z[r, c]
                if X.size == 0: continue
                d, i = cKDTree(p).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=1.1); ok = np.isfinite(d); v = np.where(ok, deep[np.minimum(i, len(p) - 1)] * (.35 * np.exp(-((np.where(ok, d, 9) - .55) / .2) ** 2) - np.exp(-(np.where(ok, d, 9) / .27) ** 2)), 0).reshape(X.shape); hollow[r, c] = np.where(np.abs(v) > np.abs(hollow[r, c]), v, hollow[r, c])
    trod = ease(.45, 1.35, l.noise(6.5, 104) + .35 * l.noise(2.2, 105) + .5 * ease(5, .5, K["stand"]) + .35 * ease(3.5, .5, np.minimum(K["lane"], K["tread"])) + .35 * (wet - .4)) * ease(17, 9, ang) * (1 - .7 * fade); h = lambda i, j, s: (((i * 73856093 ^ j * 19349663 ^ s * 83492791) * 2654435761 >> 9) & 0xffff) / 65535; gap = .55
    for i, j in np.argwhere(trod[::2, ::2] > .05) if trod.max() > .05 else []:
        i, j = 2 * i, 2 * j; a, b = int(i + l.z[0] / S), int(j + l.x[0] / S)
        if h(a, b, 106) > .42 * trod[i, j] or not (4 <= i < l.shape[0] - 4 and 4 <= j < l.shape[1] - 4): continue
        q = slice(i - 3, i + 4), slice(j - 3, j + 4); x, z = l.x[j] + .75 * (h(a, b, 107) - .5), l.z[i] + .75 * (h(a, b, 108) - .5); d = np.hypot(l.X[q] - x, l.Z[q] - z) / (.20 + .24 * h(a, b, 109) ** 1.5); feet[q] += (.045 + .06 * h(a, b, 110)) * trod[i, j] * (.45 * np.exp(-((d - 1.5) / .4) ** 2) - np.exp(-d ** 2))
    return swell * open_, (hollow * ease(20, 12, ang) + np.clip(feet, -.11, .06) - .03 * trod) * open_
def mounds(l, dens):
    g = np.zeros(l.shape); h = lambda i, j, s: (((i * 73856093 ^ j * 19349663 ^ s * 83492791) * 2654435761 >> 9) & 0xffff) / 65535; gap = .8
    for j in range(int(l.z[0] / gap) + 2, int(l.z[-1] / gap) - 2):
        for i in range(int(l.x[0] / gap) + 2, int(l.x[-1] / gap) - 2):
            x, z = (i + h(i, j, 81)) * gap, (j + h(i, j, 82)) * gap; r, c = int((z - l.z[0]) / S), int((x - l.x[0]) / S)
            if h(i, j, 83) > dens[r, c]: continue
            s = .4 + .45 * h(i, j, 84) ** 2; t = (.10 + .2 * h(i, j, 85)) * (s / .5) ** .7; o = 3.1 * h(i, j, 86); w = 5; q = slice(max(0, r - w), r + w + 1), slice(max(0, c - w), c + w + 1); X, Z = l.X[q] - x, l.Z[q] - z; th = np.arctan2(Z, X); d = np.hypot(X * np.cos(o) + Z * np.sin(o), (Z * np.cos(o) - X * np.sin(o)) * (1 + .7 * h(i, j, 87))) / s * (1 + .15 * np.sin(3 * th + 6 * h(i, j, 88))); g[q] = np.maximum(g[q], t * np.clip(1 - d ** 2.6, 0, 1))
    return g
class Ruts:
    def snap(r, x, z, reach=.095):
        best = np.full(len(x), reach); dx, dz = np.zeros(len(x)), np.zeros(len(x)); q = np.c_[x, z]
        for p, t, d, w in zip(r.p, r.tree, r.d, r.w):
            k = np.flatnonzero((x > t.mins[0] - 1) & (x < t.maxes[0] + 1) & (z > t.mins[1] - 1) & (z < t.maxes[1] + 1))
            if not len(k): continue
            e, i = t.query(q[k], k=2, distance_upper_bound=.7, workers=-1); m = np.isfinite(e[:, 1]) & (d[np.minimum(i[:, 0], len(d) - 1)] > .02); k, i = k[m], i[m]; a, b = p[i[:, 0]], p[i[:, 1]]; u = b - a; u /= np.hypot(*u.T)[:, None] + 1e-9; v = q[k] - a; v = v - u * (v * u).sum(1)[:, None]; e = np.hypot(*v.T) + 1e-9; v /= e[:, None]
            for off in (0., .13, .27): g = w[i[:, 0]] + off - e; y = np.abs(g) < best[k]; j = k[y]; best[j] = np.abs(g[y]); dx[j], dz[j] = v[y, 0] * g[y], v[y, 1] * g[y]
        return dx, dz
    def __init__(r, l, H, tracks):
        r.p, r.d, r.w = [], [], []; wet = nd.gaussian_filter(np.clip(.55 + 1.3 * l.up(l.wet) + .5 * l.up(l.damp), 0, 1.4), 1.5 / S); rough = np.maximum(nd.maximum_filter(l.h0, 3) - l.h0, l.h0 - nd.minimum_filter(l.h0, 3)); firm = ease(.13, .07, nd.gaussian_filter(nd.maximum_filter(rough, 5), 2)) * ease(0, 2.5, H["stand"]) * ease(.2, 1.4, H["road"]) * ease(.5, 1.6, H["rock"]) * ease(.2, 1, H["stream"])
        for n, (q, f) in enumerate(tracks):
            rng = np.random.default_rng([32, n]); t = np.gradient(q, axis=0); t /= np.hypot(*t.T)[:, None] + 1e-9; nrm = np.c_[-t[:, 1], t[:, 0]]
            for s in (-.725, .725): p = q + nrm * (s + .05 * drift(rng, len(q), 10))[:, None]; d = np.clip(.165 * f * l.at(wet, *p.T) * l.at(firm, *p.T), 0, .165); w = .13 + .05 * np.clip(1 + .5 * drift(rng, len(q), 12), 0, 2); r.p.append(p); r.d.append(d); r.w.append(w)
        r.tree = [cKDTree(p) for p in r.p]; r.box = l; a = np.zeros(l.shape, bool)
        for p, d in zip(r.p, r.d): q = p[d > .004]; i, j = ((q[:, 1] - l.z[0]) / S).round().astype(int), ((q[:, 0] - l.x[0]) / S).round().astype(int); m = (i >= 0) & (j >= 0) & (i < l.shape[0]) & (j < l.shape[1]); a[i[m], j[m]] = True
        r.mute = None; r.near = nd.binary_dilation(a, np.ones((3, 3)), iterations=5)
    def __call__(r, x, z):
        i, j = np.clip(((z - r.box.z[0]) / S).round().astype(int), 0, r.box.shape[0] - 1), np.clip(((x - r.box.x[0]) / S).round().astype(int), 0, r.box.shape[1] - 1); m = r.near[i, j]; y = np.zeros(len(x)); y[m] = r.full(x[m], z[m]); return y if r.mute is None else y * r.box.at(r.mute, x, z)
    def full(r, x, z):
        y = np.zeros(len(x)); q = np.c_[x, z]; ridge = np.zeros(len(x))
        for t, d, w in zip(r.tree, r.d, r.w):
            a = (x > t.mins[0] - 1) & (x < t.maxes[0] + 1) & (z > t.mins[1] - 1) & (z < t.maxes[1] + 1); k = np.flatnonzero(a)
            if not len(k): continue
            e, i = t.query(q[k], distance_upper_bound=.95, workers=-1); m = np.isfinite(e); k, e, i = k[m], e[m], i[m]; D, W = d[i], w[i]; y[k] = np.minimum(y[k], -D * (1 - np.clip((e - W) / .13, 0, 1))); ridge[k] = np.maximum(ridge[k], np.minimum(.32 * D, .045) * np.clip(1 - np.abs(e - W - .27) / .16, 0, 1))
        return np.where(y < -.01, y, ridge)
def patch(l):
    n = 0; X, Z = np.meshgrid(np.arange(l.nx) * l.s + l.x0, np.arange(l.nz) * l.s + l.z0)
    for a, b, c, d, y in l.job.get("level", []): m = (X >= a) & (X <= b) & (Z >= c) & (Z <= d) & (l.h > y) & (l.h < y + 3); l.h[m] = y + .06 * (l.h[m] - y); l.kind[m] = 7; n += int(m.sum())
    l.free = np.zeros(l.h.shape, bool)
    for x, z, turn, u0, u1, v0, v1, y, fall, climb in l.job.get("pads", []):
        c, t = np.cos(turn), np.sin(turn); u, v = (X - x) * c - (Z - z) * t, (X - x) * t + (Z - z) * c; e = np.hypot(np.maximum(np.maximum(u0 - u, u - u1), 0), np.maximum(np.maximum(v0 - v, v - v1), 0)); was = l.h.copy(); l.h = np.maximum(l.h, np.where(e < 9, y - e * fall, -1e4)) if fall else l.h; l.h = np.minimum(l.h, np.where(e < 9, y + e * climb, 1e4)) if climb else l.h; m = np.abs(l.h - was) > .01; print("pad", (x, z), "cells", int(m.sum()), "most %.2f" % np.abs(l.h - was).max(), flush=True)
    for q in l.job.get("roads", []):
        c = dense(q["line"], .05); t = np.r_[0, np.cumsum(np.hypot(*np.diff(c[:, :2], axis=0).T))]; g = np.interp(t, *np.array(q["grade"]).T); y = np.r_[0, np.cumsum((g[1:] + g[:-1]) / 2 * np.diff(t))]; y = q["from"] + y * (q["to"] - q["from"]) / y[-1]; y = y - q.get("under", 0) * ease(19.2, 17.3, c[:, 1]); g = np.gradient(y, t); say_ = "road rises %.2f over %.1f m, steepest %.1f %%" % (y[-1] - y[0], t[-1], 100 * g.max()); d, i = cKDTree(c[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=12, workers=-1); ok = np.isfinite(d); i = np.minimum(i, len(c) - 1); d = np.where(ok, d, 99).reshape(X.shape); i = i.reshape(X.shape); tx = np.gradient(c[:, :2], axis=0); tx /= np.hypot(*tx.T)[:, None]; ahead = np.where(i == len(c) - 1, (X - c[-1, 0]) * tx[-1, 0] + (Z - c[-1, 1]) * tx[-1, 1], 0); back = np.where(i == 0, -(X - c[0, 0]) * tx[0, 0] - (Z - c[0, 1]) * tx[0, 1], 0); side = np.sqrt(np.maximum(d ** 2 - ahead ** 2 - back ** 2, 0)); half = q["half"]; yy = y[i]; e = np.maximum(0, side - half); a = np.maximum(0, ahead - q.get("flat", 0)); new = np.clip(l.h, yy - e * .67 - a * 4, yy + e * .8 + a * 4); w = 1 - ease(0, q["ease"], back); m = (d < 11) & (back < q["ease"]); l.h[m] = (l.h + (new - l.h) * w)[m]; l.kind[m & (side < half - .4) & (ahead <= q.get("flat", 0))] = ROAD; l.kind[m & (side >= half - .4) & (l.kind == 17) & (Z > c[-1, 1] - .3)] = 255; print(say_, "most moved", np.abs((new - l.h00[::2, ::2] if l.box == l.whole else 0 * new) * w)[m].max().round(2), flush=True)
    for q in l.job.get("scarps", []):
        c = dense(q["line"], .1); ins = np.zeros(X.shape, bool); g = np.array(q["line"] + q["close"], float)
        for (ax, az), (bx, bz) in zip(g, np.roll(g, -1, 0)): ins ^= ((az > Z) != (bz > Z)) & (X < (bx - ax) * (Z - az) / ((bz - az) or 1e-9) + ax)
        d, i = cKDTree(c[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=9, workers=-1); ok = np.isfinite(d).reshape(X.shape); i = np.minimum(i, len(c) - 1).reshape(X.shape); d = np.where(ok, d.reshape(X.shape), 99); t = np.gradient(c, axis=0); t /= np.hypot(*t.T)[:, None]; nrm = np.c_[-t[:, 1], t[:, 0]]; p = c + nrm * .8; m = c - nrm * .8; near_in = lambda p: ins[((p[:, 1] - l.z0) / l.s).round().astype(int), ((p[:, 0] - l.x0) / l.s).round().astype(int)]; side = 1 if near_in(p).mean() > near_in(m).mean() else -1; p = c + side * nrm * 1.3; hi = nd.map_coordinates(l.h, [(p[:, 1] - l.z0) / l.s, (p[:, 0] - l.x0) / l.s], order=1); hi = nd.gaussian_filter1d(hi, 8, mode="nearest"); lo = hi - q["drop"] if "drop" in q else np.full(len(c), q["low"]); hi = np.maximum(hi, q["high"]) if "high" in q else hi; deep = q.get("in", 1.4); was = l.h.copy(); a = ins & (d < deep) & (i > 1) & (i < len(c) - 2); l.h[a] = np.maximum(l.h, (hi[i] if "drop" in q else q["high"]) - .04)[a]; b = ~ins & (d < q.get("wide", 8)) & (i > 1) & (i < len(c) - 2); l.h[b] = np.minimum(l.h, lo[i] + np.maximum(0, d - q.get("out", 1.5)) * .9)[b]; l.free |= d < q.get("free", 6); print("scarp: inside", hi.min().round(2), hi.max().round(2), "foot", lo.min().round(2), lo.max().round(2), "cells", int((np.abs(l.h - was) > .02).sum()), "most dug %.2f filled %.2f" % ((was - l.h).max(), (l.h - was).max()), flush=True); l.scarp = getattr(l, "scarp", []) + [(c, hi, lo, ins)]
    for n, x, z, rad in l.job.get("tread", []):
        for w in l.load("ways")["ways"]:
            if w["id"] == n: c = dense([a[:2] for a in w["points"]], .2); c = c[np.hypot(c[:, 0] - x, c[:, 1] - z) < rad]; l.free |= (cKDTree(c).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=3)[0] < 1.7).reshape(X.shape)
    return "levelled cells", n
def build(job, box=None, say=print):
    t0 = time.time(); l = Land(job, box); clock = lambda n: say(f"{time.time() - t0:6.1f} s  {n}", flush=True); l.h00 = l.up(l.h, 1); say(patch(l)); l.h0 = l.up(l.h, 1); b = bank(l, l.X, l.Z); l.h0 = l.h0 if b is None else np.minimum(l.h0, b); H = holds(l); stuck = __import__("mesh15").stuck(l, H, job["mesh"]); H["k"] = np.maximum(H["k"], stuck); H["tight"] = np.maximum(H["tight"], stuck); l.before = cure_old(l, H, job); l.h0 = cure(l, H); gz, gx = np.gradient(nd.gaussian_filter(l.h0, 2 / S), S); H["tan"] = np.hypot(gx, gz); H["n1"], H["n2"], H["n3"] = l.noise(.9, 11), l.noise(2.2, 12), l.noise(1.4, 13); H["assault"] = ease(-92, -74, l.X) * ease(96, 78, l.X) * ease(2, 8, l.Z) * ease(212, 196, l.Z); H["give"] = (1 - ease(.2, .8, H["firm"])) * ease(0, .7, H["bed"]) * (1 - H["rim"]) * ease(0, 2, H["stand"]); clock("land and holds")
    gz, gx = np.gradient(nd.gaussian_filter(l.h0, 8 / S), S); steep = ease(15, 22, np.degrees(np.arctan(np.hypot(gx, gz)))); m1, hold1 = planes(l, H, 13, .3, True); m2, hold2 = planes(l, H, 9, .15, False); m = m1 * (1 - steep) + m2 * steep; clock("planes"); H['give'] *= 1 - nd.gaussian_filter(nd.binary_dilation(hold1 & (steep < .5) & (H['firm'] < .5) & (H['k'] < .5), iterations=2).astype(float), .5 / S); D = cached(l); clock("drainage")
    sl = D["slope"].reshape(D["shape"]); ar = D["area"].reshape(D["shape"]); z = np.arange(D["shape"][0]) * D["step"] + l.z0; x = np.arange(D["shape"][1]) * D["step"] + l.x0; cx, cz = np.meshgrid(x, z); w = int(D["step"] / l.s); near_rock = nd.binary_dilation(np.isin(l.kind, ROCK), iterations=3)[::w, ::w]; soil = l.deep[::w, ::w]; deg = np.degrees(np.arctan(sl))
    A = channels(l, D, (ar * sl ** 1.6 > 130) & (deg > 17) & (deg < 48) & ~near_rock, 14); B = channels(l, D, (ar > 420) & (deg < 12) & (deg > .8) & (cz > 5) & ~near_rock, 12); say("gullies", len(A), "field channels", len(B)); E = np.zeros(l.shape); H["cutd"] = np.full(l.shape, 99.); fans = []; net = []; deep = []
    for small, lines in ((False, A), (True, B)):
        for n, q in enumerate(lines):
            c = carve(l, m, q, H, np.random.default_rng([21, small, n]), small) if l.inside(q).any() else None
            if c is None: continue
            s, cut, xy, dep, fan = c; E[s] = np.maximum(E[s], cut); net.append((small, xy, dep)); fans += [fan] if fan else []
            if not small and (dep > .3).any(): deep.append(xy[dep > .3])
    if deep: H["cutd"] = l.off(np.concatenate(deep), 30)[0]
    E = np.where(E > 1.6, 1.6 + .8 * np.tanh((E - 1.6) / .8), E); clock("channels"); fan = np.zeros(l.shape)
    for x, z, a, b, tall, r in fans: w_ = int((r + 1) / S); i_, j_ = int((z - l.z[0]) / S), int((x - l.x[0]) / S); s = slice(max(0, i_ - w_), max(0, i_ + w_)), slice(max(0, j_ - w_), max(0, j_ + w_)); u, v = (l.X[s] - x) * a + (l.Z[s] - z) * b, (l.X[s] - x) * -b + (l.Z[s] - z) * a; d = np.hypot(np.where(u < 0, u * 2.6, u), v * 1.15); fan[s] = np.maximum(fan[s], tall * np.clip(1 - d / r, 0, 1) ** .8 * (1 + .12 * H["n3"][s]))
    gz, gx = np.gradient(nd.gaussian_filter(m, 1 / S), S); tan = np.hypot(gx, gz); sd, bare, spots = slips(l, m, H, tan); say("slips", spots); clock("slips")
    kind = l.near(l.kind); ang = np.degrees(np.arctan(tan)); grass = np.isin(kind, [7, 8, 255]) & (l.up(l.deep) > .08); fit = grass & (ang > 24) & (ang < 41); bend = nd.gaussian_laplace(l.h0, 5 / S) / S ** 2; damp = nd.gaussian_filter(l.up(l.damp), 2 / S); smooth_part = ease(.075, .035, np.abs(bend)); give = grass * ease(23, 28, ang) * ease(41, 36, ang) * smooth_part * (1 - bare) * ease(1.0, 2.6, H["cutd"]) * (1 - ease(.8, 1, damp) * .6) * (1 - H["tight"]) * (H["cap"] > .14); field = l.noise(19, 51) + .45 * l.noise(6, 52); far = l.job["turf_share"]; able = fit & (give > .35); cutoff = np.quantile(field[able], 1 - min(.85, .85 * far * fit.sum() / max(able.sum(), 1))) if able.sum() > 400 else 1.; cutoff = l.job.get("cutoff", cutoff); print("cutoff", round(float(cutoff), 4), flush=True); amount = np.clip(1.9 * give, 0, 1) * ease(cutoff - .25, cutoff + .35, field); steps = turf(l, m, H, amount); clock("turf steps")
    thick = ease(.0, 1.3, l.noise(9, 62) + .5 * l.noise(3.5, 65)); open_ = (1 - H["tight"]) * (H["cap"] > .08); soft_ = ~np.isin(kind, [0, 1, 13, 14, 15, 16, 17]); low_ = np.where(H["cap"] < 1, np.clip(H["cap"] / .2, 0, 1), 1); calm = 1 - np.clip(1.2 * amount, 0, 1); trod = np.clip(ease(5, .3, H["way"]) * .6 + ease(4, .2, H["lane"]) + 1.1 * l.up(l.wet) + ease(.5, 1.5, l.noise(8, 61)), 0, 1) * ease(24, 12, ang)
    dens = (.012 + .11 * ease(.7, 1.8, l.noise(7, 66) + .4 * l.noise(2.6, 67)) + .5 * np.clip(H["crumb"], 0, .5) + .10 * ease(.4, 1, bare) + .09 * ease(1.5, .2, H["cutd"]) + .05 * ease(12, 4, H["rock"]) * (tan > .25)) * (H["tight"] < .2) * (H["cap"] > .3); rocks, count = stones(l, m, H, dens); clock(f"{count} stones")
    cut, dug = scars(l, m, H, (.05 + .15 * ease(-.4, 1.2, l.noise(11, 63))) * ease(4, 16, ang) * ease(50, 42, ang) * soft_ * open_ * (1 - bare) * ease(.6, 1.6, H["cutd"]) * (.25 + .75 * calm), .4 + .6 * ease(6, 22, ang)); clock(f"{dug} turf scars")
    heads = mounds(l, (.24 + .6 * thick + .25 * trod + .35 * ease(.45, .9, damp)) * ease(46, 36, ang) * soft_ * open_ * (.06 + .94 * calm) * (1 - .8 * bare) * ease(.2, .8, H["cutd"])); clock("tussocks")
    pol = l.job.get("polish"); more = 0
    if pol:
        K_ = l.keep; fade, wetness = polish(l, H, damp, ang); l.fade = fade; patchy = np.clip(.62 * (wetness - .45) + .30 * l.noise(13, 98) + .16 * l.noise(5, 99) - .25 * ease(10, 20, ang) + .42, 0, 1); d_ = (.06 + 1.14 * ease(.10, .85, patchy) ** 1.4) * ease(.0, .55, fade) + .028 * (fade < .3) * (np.minimum(K_["broad"], K_["slim"]) > 1.2); heads, count_ = clumps(l, d_ * ease(46, 36, ang) * soft_ * open_ * (.06 + .94 * calm) * (1 - .8 * bare) * ease(.2, .8, H["cutd"]), wetness, fade, .5 + 1.0 * ease(.15, .9, patchy)); steps, cut = steps * (.2 + .8 * fade), cut * (.15 + .85 * fade); swell, marks = worn(l, H, fade, wetness, ang); swell = np.clip(swell, -.08, .08) * (1 - .7 * fade); more = swell + marks + fade * (.024 * np.clip(H["n1"], -1.5, 1.5) + .020 * np.clip(H["n2"], -1.6, 1.6)) * soft_; clock(f"{count_} clumps")
    ruts_ = Ruts(l, H, carts(l, H)); forms = steps + np.where(np.abs(sd) > 1e-3, sd, 0) + fan + heads * low_ + cut * np.maximum(low_, .5) + (.025 + .06 * trod) * np.clip(1.5 * H["n1"], -1.3, 1.1) + .014 * H["n3"]; forms = np.clip(np.where(ruts_.near, .45, 1) * forms, -H["cap"], H["cap"]) * (1 - H["tight"]); k = np.maximum(H["k"], 0); base = m * (1 - k) + l.h0 * k; rocks = np.where(rocks > .02, rocks * (1 - ease(.1, .5, H["tight"])), 0); rocks = np.minimum(rocks, np.where(H["assault"] > .3, .42, 9)); carved = base + forms - E * H["give"]; carved = carved + np.maximum(0, rocks - .5 * np.maximum(forms, 0) * (rocks > 0))
    if pol:
        old = pol["old"]; K = l.keep; tread = np.minimum(np.maximum(K["tread"], 0), np.maximum(K["lane"], 0)); lim = .017 + .11 * ease(.15, 1.6, np.minimum(K["tread"], K["lane"])) + 9 * ease(.3, 1.3, np.minimum(np.minimum(K["tread"], K["lane"]), K["stand"])) * ease(0, 1, K["slim"]) * ease(0, 1, K["broad"]); spot = np.zeros(l.shape)
        for n, x, z, r, most in l.job["cure_at"][pol["from"]:]: spot = np.maximum(spot, 1 - ease(r + .8, r + 2.6, np.hypot(l.X - x, l.Z - z)))
        line = H["laneline"]; pos = (line - 2.5) / 1.8 + .50 * l.noise(6.5, 114) + .48 * l.noise(3.0, 111) + .22 * l.noise(1.2, 112); outer = ease(1.45, 2.1, line) * (K["lane"] <= 0) * ease(.1, .7, K["tread"]) * (1 - np.clip(1.5 * nd.gaussian_filter(nd.binary_dilation(np.abs(ruts_(l.X.ravel(), l.Z.ravel()).reshape(l.shape)) > .006).astype(float), .8), 0, 1)); lim = np.maximum(lim, .017 + .0325 * outer); tongue = (-.034 + ease(.40, .60, pos) * (.062 + .034 * np.clip(l.noise(.85, 113), -1.4, 1.2))) * ease(6.2, 4.2, line); l.outer = outer; K["lock"] = np.maximum(K["bare"], K["paved"] * (1 - outer)); carved = np.where(outer > .02, old + (carved - old) * .4, carved) + tongue * ease(1.45, 2.1, line); side = nd.gaussian_filter(l.h0, 6 / S); gz_, gx_ = np.gradient(side, S); gone = np.clip(carved + more - old, -lim, lim) * (1 - K["lock"]) * np.maximum(ease(27, 20, np.degrees(np.arctan(np.hypot(gx_, gz_)))), np.max([1 - ease(9, 12, np.hypot(l.X - x, l.Z - z)) for x, z in pol['ends']], 0)); l.marks = (np.minimum(np.minimum(K["tread"], K["lane"]), K["stand"]) > .3) * (K["slim"] > 0) * (K["broad"] > 0) * 1.; l.gate = lim * (1 - K['lock']); cured = (l.h0 - l.before) * spot * ease(.0, .7, K["wet"]); carved = old + np.where(np.abs(cured) > .004, cured + gone * (1 - np.minimum(1, 4 * spot)), gone); l.h0 = np.where(spot > 0, l.h0, old); l.spot = spot
    ruts = ruts_; guard = ((H['assault'] > .5) | (H['way'] < 1.5) | (H['lane'] < 1)) & (H['tight'] < .999)
    leap = lambda g: np.maximum(np.maximum(np.abs(g - np.roll(g, 2, 0)), np.abs(g - np.roll(g, -2, 0))), np.maximum(np.abs(g - np.roll(g, 2, 1)), np.abs(g - np.roll(g, -2, 1)))); was = leap(l.h0); near_lane = (H['lane'] < 1.2) & (H['tight'] < .999); top = np.maximum(.43, nd.maximum_filter(was, 5)); guard |= near_lane
    for turn in range(6):
        bad = guard & (leap(carved) > top); bad[:3] = bad[-3:] = False; bad[:, :3] = bad[:, -3:] = False
        if not bad.any(): break
        w = np.clip(1.5 * nd.gaussian_filter(nd.binary_dilation(bad, iterations=3).astype(float), 3), 0, 1); carved, base = carved * (1 - w) + l.h0 * w, base * (1 - w) + l.h0 * w
    if pol: first_ = l.at
    paths = []; first = {}; grade = lambda v: np.abs(nd.uniform_filter1d(v, 11)[40:] - nd.uniform_filter1d(v, 11)[:-40]) / 4
    for n, w, q in [(w["id"], w["width_m"], w["points"]) for w in l.load("lanes")["lines"]] + [("way " + w["id"], 1.2, w["points"]) for w in l.load("ways")["ways"]]:
        if len(q) < 2: continue
        q = dense(np.array([a[:2] for a in q], float), .1); t = np.gradient(q, axis=0); t /= np.hypot(*t.T)[:, None] + 1e-9
        for o in np.linspace(-w / 2, w / 2, 9) if w > 1.3 else (-.6, 0, .6) if n[:4] == "way " else (0,):
            p = q + np.c_[-t[:, 1], t[:, 0]] * o; m = l.inside(p, -1)
            if m.sum() < 20: continue
            paths.append((n, .17 if w > 3 else .4, p, m)); first[n] = max(first.get(n, 0), (grade(l.at(l.h00, *p.T)) * (m[40:] & m[:-40])).max() if len(p) > 60 else 0)
    ruts.mute = np.ones(l.shape)
    for turn in range(24):
        bad = np.zeros(l.shape, bool)
        for n, most, p, m in paths:
            a, y_ = l.at(l.h0, *p.T), l.at(carved, *p.T) + ruts(*p.T); a, b = np.abs(a[5:] - a[:-5]), np.abs(y_[5:] - y_[:-5]); c = p[2:-3][(b > np.maximum(most, a + .01)) & m[5:] & m[:-5]]
            if len(p) > 60:
                g_ = np.flatnonzero((grade(y_) > first[n] + .002) & (grade(y_) > grade(l.at(l.h0, *p.T)) + .002) & m[40:] & m[:-40])
                if len(g_): c = np.r_[c, p[np.unique((g_[:, None] + np.arange(0, 41, 4)).ravel())]]
            bad[((c[:, 1] - l.z[0]) / S).round().astype(int), ((c[:, 0] - l.x[0]) / S).round().astype(int)] = True
        if not bad.any(): break
        w = np.clip((.6 + .3 * turn) * nd.gaussian_filter(nd.binary_dilation(bad, iterations=2).astype(float), 1.2), 0, 1); carved, base = carved * (1 - w) + l.h0 * w, base * (1 - w) + l.h0 * w; ruts.mute *= 1 - w
    say("way turns", turn, "left", int(bad.sum()))
    clock("ruts")
    info = dict(turf_steps_m2=float((amount > .25).sum() * S * S), turf_slope_m2=float(fit.sum() * S * S), slips=len(spots), scars=dug, stones=count, fans=len(fans), gully_m=float(sum(len(x) for s, x, d in net if not s) * .25), channel_m=float(sum(len(x) for s, x, d in net if s) * .25), deepest=float(E.max())); return l, H, carved, base, ruts, dict(info=info, net=net, amount=amount, bare=bare, fit=fit, open=open_, grass=grass, heads=heads, calm=calm, thick=thick)

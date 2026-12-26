import heapq, json, os, re, sys
import numpy as np
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rough import pools
H, W, S, X0, Z0 = 1153, 1025, 0.5, -256.0, -312.0
HOLE = re.compile(r"cave|hole|shaft|crack|pond|pool|spring|well|quarry|pit|chimney|cellar|kettle|slip|trench", re.I)

def spots(base):
    import plan
    z, x = np.mgrid[0:H, 0:W] * S; x += X0; z += Z0; ring = [tuple(q[:2]) for q in plan.ring()]; wall = np.ones((H, W), bool); house = np.zeros((H, W), bool); inside = np.zeros((H, W), bool)
    def draw(m, q, wide=0.0):
        q = np.asarray([a[:2] for a in q], float)
        for a, b in zip(q, q[1:]):
            s = a + (b - a) * np.linspace(0, 1, int(np.hypot(*(b - a)) / 0.2) + 2)[:, None]; i, j = np.round((s[:, 1] - Z0) / S).astype(int), np.round((s[:, 0] - X0) / S).astype(int); ok = (i >= 0) & (j >= 0) & (i < H) & (j < W); m[i[ok], j[ok]] = False
        return m
    draw(wall, ring + ring[:1])
    for w in plan.WALLS.values(): draw(wall, w["line"])
    for (ax, az), (bx, bz) in zip(ring, ring[1:] + ring[:1]): inside ^= ((az > z) != (bz > z)) & (x < (bx - ax) * (z - az) / ((bz - az) or 1e-9) + ax)
    for b in plan.BUILDINGS.values():
        c, s = np.cos(b["turn"]), np.sin(b["turn"]); dx, dz = x - b["at"][0], z - b["at"][1]; house |= (np.abs(dx * c - dz * s) < b["size"][0] / 2 + 1) & (np.abs(dz * c + dx * s) < b["size"][1] / 2 + 1)
    road = np.full((H, W), 99.0); wide = {r["name"]: r["width"] for r in plan.ROADS}
    for n, l in json.load(open(f"{base}/now/tracks.json")).items(): road = np.minimum(road, nd.distance_transform_edt(draw(np.ones((H, W), bool), l)) * S - wide.get(n, 1.6) / 2)
    keep = np.zeros((H, W), bool); water = json.load(open(f"{base}/water.json"))
    for q in water["still"]:
        o = np.array(q["outline"]); keep |= np.hypot(x - o[:, 0].mean(), z - o[:, 1].mean()) < np.hypot(*(o - o.mean(0)).T).max() + 3
    for r in water["streams"].values(): keep |= nd.distance_transform_edt(draw(np.ones((H, W), bool), [(q["x"], q["z"]) for q in r["points"]])) * S < 1.5 + max(max(q["left"], q["right"]) for q in r["points"])
    try:
        from places_list import P
        for p in P:
            if HOLE.search(p["kind"] + " " + p["name"]): keep |= np.hypot(x - p["at"][0], z - p["at"][1]) < min(p["radius"], 14) + 3
    except Exception as e: print("no list of places:", e)
    lane = json.load(open(f"{base}/now/tracks.json")).get("lane")
    if not lane: raise SystemExit("STOP: the Sunk lane is missing in tracks.json")
    lane = nd.distance_transform_edt(draw(np.ones((H, W), bool), lane)) * S; import brook; keep |= (lane < 6) | brook.keep(base)
    return nd.distance_transform_edt(wall) * S, house, inside, road, keep, lane

def small(a, f=np.mean): return f(a[:H // 2 * 2, :W // 2 * 2].reshape(H // 2, 2, W // 2, 2), axis=(1, 3))

def path(g, start, level, block, dear, own, paved, reach=70):
    n, m = g.shape; best = {start: 0.0}; back = {}; heap = [(0.0, start)]; near = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]
    while heap:
        d, c = heapq.heappop(heap)
        if d > best[c]: continue
        if g[c] < level - 0.08 and own[c] == 0:
            r = [c]
            while c in back: c = back[c]; r.append(c)
            return d, r[::-1]
        if d > 60: return None
        for di, dj in near:
            i, j = c[0] + di, c[1] + dj
            if not (0 <= i < n and 0 <= j < m) or abs(i - start[0]) > reach or abs(j - start[1]) > reach or block[i, j]: continue
            cut = max(0.0, g[i, j] - level)
            if paved[i, j] and cut > 0.22: continue
            e = d + np.hypot(di, dj) * (0.04 + cut * (0.5 + 0.35 * cut) * dear[i, j]) + (1e3 if cut > 3.2 else 0)
            if e < best.get((i, j), 1e18): best[i, j] = e; back[i, j] = c; heapq.heappush(heap, (e, (i, j)))
    return None

def tunnels(h, base):
    f = f"{base}/now/brook.json"; brook = json.load(open(f)) if os.path.exists(f) else {}; low = np.full((H, W), np.inf); z, x = np.mgrid[0:H, 0:W] * S; x += X0; z += Z0; way = np.array([(q["x"], q["z"], q["bed"]) for q in brook.get("points", [])])
    for c in brook.get("covered", []):
        s = np.r_[0, np.cumsum(np.hypot(*np.diff(way[:, :2], axis=0).T))]; k = int(np.hypot(way[:, 0] - c["at"][0], way[:, 1] - c["at"][1]).argmin())
        for a, b, y in way[np.abs(s - s[k]) < c["length"] / 2 + 1.5]: low = np.where(np.maximum(np.abs(x - a), np.abs(z - b)) < 1.05, np.minimum(low, y), low)
    return low

def drain(h, base, turns=3, seed=5):
    road_over = h.astype(float); low = tunnels(h, base); under = low < road_over; h = np.minimum(road_over, low); old = h.copy(); wall, house, inside, road, keep, lane = spots(base); rng = np.random.default_rng(seed); noise = lambda s: (lambda q: q / q.std())(nd.gaussian_filter(rng.normal(size=(H, W)), s)); wob, fine = noise(5), noise(1.4); done, given = 0, []
    block = small(((wall < 2.6) | house | inside | (lane < 8.5)).astype(float), np.max) > 0; dear = 1 + 5 * (small(road, np.min) < 0.8); paved = small(road, np.min) < 0.4; keep1 = small(keep.astype(float), np.max) > 0; in1 = small(inside.astype(float)) > 0.5; z, x = np.mgrid[0:H, 0:W].astype(float)
    for turn in range(turns):
        g = small(h); d = pools(h)[:g.shape[0], :g.shape[1]]; lab, n = nd.label(d > 0.08, np.ones((3, 3))); rows = []; given = []
        for k, box in enumerate(nd.find_objects(lab), 1):
            m = lab[box] == k; a = int(m.sum()); dd = np.where(m, d[box], 0); deep = dd.max()
            if a < 5 or deep < 0.12: continue
            low = np.unravel_index(np.argmin(np.where(m, g[box], 1e9)), m.shape); c = (low[0] + box[0].start, low[1] + box[1].start); at = (round(X0 + c[1] + 0.5, 1), round(Z0 + c[0] + 0.5, 1))
            if (keep1[box] & m).any(): continue
            rows.append((g[c] + d[c], k, box, m, a, deep, c, at))
        if not rows: break
        for top, k, box, m, a, deep, c, at in sorted(rows, key=lambda r: -r[0]):
            shut = in1[c] or block[c]; best = None
            for part in ((0.0, 0.25, 0.5, 0.75, 1.0) if not shut else (1.0,)):
                level = g[c] + deep * part; fill = float(np.maximum(0, level - g[box])[m].sum())
                if part == 1.0: cost, way = 0.9 * fill, None
                else:
                    r = path(g, c, level, block, dear, np.where(lab == k, 1, 0), paved)
                    if r is None: continue
                    cost, way = r[0] + 0.55 * fill, r[1]
                if best is None or cost < best[0]: best = (cost, level, way, fill)
            cost, level, way, fill = best
            if (way is None and deep > (0.6 if shut else 1.3)) or cost > 220: given.append((float(at[0]), float(at[1]), a, round(float(deep), 2))); continue
            i0, i1, j0, j1 = max(0, 2 * box[0].start - 6), min(H, 2 * box[0].stop + 6), max(0, 2 * box[1].start - 6), min(W, 2 * box[1].stop + 6); w = (slice(i0, i1), slice(j0, j1)); full = np.zeros((H, W), bool); full[2 * box[0].start:2 * box[0].stop, 2 * box[1].start:2 * box[1].stop] = np.repeat(np.repeat(nd.binary_dilation(m), 2, 0), 2, 1)[:H, :W]
            goal = way[0] if way else c; far = np.hypot(z[w] / 2 - goal[0], x[w] / 2 - goal[1]); silt = level + 0.012 * far + (0.02 if way is None else 0) + 0.012 * fine[w]; h[w] = np.where(full[w] & (h[w] < silt), silt, h[w])
            if way:
                q = np.array(way, float); q = np.c_[nd.gaussian_filter1d(q[:, 0], 1.6, mode="nearest"), nd.gaussian_filter1d(q[:, 1], 1.6, mode="nearest")] * 2 + 0.5; e = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))] * S; stop = min(level - 0.05, g[way[-1]] - 0.02); u = np.arange(0, e[-1] + 0.2, 0.2); qi, qj = np.interp(u, e, q[:, 0]), np.interp(u, e, q[:, 1]); bed = level + (stop - level) * u / max(e[-1], 0.5)
                a0, a1, b0, b1 = int(max(0, qi.min() - 12)), int(min(H, qi.max() + 13)), int(max(0, qj.min() - 12)), int(min(W, qj.max() + 13)); v = (slice(a0, a1), slice(b0, b1)); mark = np.ones((a1 - a0, b1 - b0), bool); lay = np.zeros(mark.shape); r = (np.round(qi).astype(int) - a0, np.round(qj).astype(int) - b0); mark[r] = False; lay[r] = bed; dist, idx = nd.distance_transform_edt(mark, return_indices=True); s = np.maximum(0, dist * S - 0.35 - 0.12 * (1 + wob[v])); side = lay[tuple(idx)] + s * (0.75 + 0.18 * wob[v]) + 0.12 * s * s + 0.03 * fine[v] * np.minimum(1, s); over = np.maximum(0, h[v] - side); over = np.where(road[v] < 0.4, np.minimum(over, 0.22), over); h[v] -= over * np.where(s < 0.3, 1, np.clip((2.4 - 0.25 * s - over) / 0.9, 0, 1))
            done += 1
    h = old + (h - old) * np.clip((lane - 6) / 2, 0, 1)
    change = h - old; h = np.where(under, road_over, h); big = np.argwhere(change < -2.5); print(f"hollows opened or silted up: {done}, cut {-change[change < 0].sum() * S * S:.0f} m3, most {-change.min():.2f} m; filled {change[change > 0].sum() * S * S:.0f} m3, most {change.max():.2f} m; left closed {len(given)}: {given[:14]}; cut over 2.5 m: {len(big) * S * S:.0f} m2 at {sorted({(int(X0 + 10 * round(q[1] * S / 10)), int(Z0 + 10 * round(q[0] * S / 10))) for q in big})[:8]}"); return h

if __name__ == "__main__":
    base, out = sys.argv[1:3]; f = f"{base}/now/inner-bare.f32" if len(sys.argv) < 4 else sys.argv[3]; drain(np.fromfile(f, "<f4").reshape(H, W), base).astype("<f4").tofile(out)

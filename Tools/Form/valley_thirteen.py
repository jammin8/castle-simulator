import heapq, json, os, sys
import numpy as np
from scipy import ndimage
from scipy.interpolate import LinearNDInterpolator
from scipy.spatial import cKDTree
import plan, places12, dam13
places12.bend_gully(plan)
KIND = {k: i for i, k in enumerate(["cliff", "slab", "broken", "boulders", "coarse_scree", "fine_scree", "gravel", "soil", "turf", "brush", "forest", "mud", "bog", "road", "bed_shallow", "bed_deep", "snow", "cut"])}

class Land:
    def __init__(self, folder):
        self.x = np.arange(1025) * 0.5 - 256; self.z = np.arange(1153) * 0.5 - 312; self.X, self.Z = np.meshgrid(self.x, self.z)
        read = lambda n, t, d: np.fromfile(f"{folder}/{n}", t).reshape(1153, 1025).astype(np.float32) if os.path.exists(f"{folder}/{n}") else np.full((1153, 1025), d, np.float32)
        self.h, self.hard = read("inner.f32", "<f4", 0), read("inner-hard.u8", "u1", 0) / 255
        self.scree, self.kind = read("inner-scree.u8", "u1", 0) / 255, np.full((1153, 1025), 255, np.uint8)
    def noise(self, size, seed, octaves=3):
        r = np.random.default_rng(seed); total, amp, norm = 0, 1, 0
        for k in range(octaves):
            g = r.standard_normal((128, 128)); a = 0.7 + k; u, v = (self.X * np.cos(a) + self.Z * np.sin(a)) / size, (self.Z * np.cos(a) - self.X * np.sin(a)) / size
            total = total + amp * ndimage.map_coordinates(g, [v, u], order=3, mode="grid-wrap"); norm += amp; amp *= 0.5; size *= 0.5
        return total / norm
    def near(self, points, reach=None):
        p = dense(points, 0.2); q = np.c_[self.X.ravel(), self.Z.ravel()]; pick = np.arange(len(q)); shape_ = self.X.shape
        if reach is not None:
            cell = np.zeros((74, 66), bool); cell[np.clip((p[:, 1] + 312) // 8, 0, 73).astype(int), np.clip((p[:, 0] + 256) // 8, 0, 65).astype(int)] = True
            cell = ndimage.distance_transform_edt(~cell) * 8 <= reach + 12; pick = np.flatnonzero(cell[((q[:, 1] + 312) // 8).astype(int), ((q[:, 0] + 256) // 8).astype(int)])
        d, i = cKDTree(p[:, :2]).query(q[pick], distance_upper_bound=np.inf if reach is None else reach, workers=4)
        ok = i < len(p); out = [np.full(shape_, 1e9)] + [np.zeros(shape_) for _ in range(max(2, p.shape[1] - 2))]
        out[0].ravel()[pick[ok]] = d[ok]
        for k in range(2, p.shape[1]): out[k - 1].ravel()[pick[ok]] = p[i[ok], k]
        return tuple(out)
    def at(self, grid, x, z): return ndimage.map_coordinates(grid, [(np.asarray(z) + 312) * 2, (np.asarray(x) + 256) * 2], order=1, mode="nearest")
    def swift(self, size, seed, octaves=3):
        r = np.random.default_rng(seed); total, amp, norm = 0, 1, 0
        for k in range(octaves):
            g = r.standard_normal((128, 128)); a = 0.7 + k; gap = max(0.5, size / 5); x, z = np.arange(-256 - 2 * gap, 256 + 4 * gap, gap), np.arange(-312 - 2 * gap, 264 + 4 * gap, gap); X, Z = np.meshgrid(x, z)
            f = ndimage.map_coordinates(g, [(Z * np.cos(a) - X * np.sin(a)) / size, (X * np.cos(a) + Z * np.sin(a)) / size], order=3, mode="grid-wrap")
            total = total + amp * (weights(self.z, z) @ f @ weights(self.x, x).T); norm += amp; amp *= 0.5; size *= 0.5
        return np.asarray(total) / norm

def weights(at, knots):
    from scipy import sparse
    u = (at - knots[0]) / (knots[1] - knots[0]); i = np.floor(u).astype(int); t = u - i; w = np.stack([-t + 2 * t ** 2 - t ** 3, 2 - 5 * t ** 2 + 3 * t ** 3, t + 4 * t ** 2 - 3 * t ** 3, -t ** 2 + t ** 3], 1) / 2
    return sparse.csr_matrix((w.ravel(), (np.repeat(np.arange(len(at)), 4), (i[:, None] + np.arange(-1, 3)).ravel())), (len(at), len(knots)))

def curve(points, rounds=3):
    p = [list(q) for q in points]
    for _ in range(rounds):
        out = [p[0]]
        for a, b in zip(p, p[1:]): out += [[a[k] * .75 + b[k] * .25 for k in range(len(a))], [a[k] * .25 + b[k] * .75 for k in range(len(a))]]
        p = out + [p[-1]]
    return p

def dense(points, gap):
    p = np.asarray(points, float); s = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]; t = np.linspace(0, s[-1], max(2, int(s[-1] / gap) + 1))
    return np.stack([np.interp(t, s, p[:, k]) for k in range(p.shape[1])], 1)

def ease(a, b, v): t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def wander(n, gap, size, seed):
    g = np.random.default_rng(seed).standard_normal(int(n * gap / size) + 8); return ndimage.map_coordinates(g, [np.arange(n) * gap / size + 2], order=3, mode="nearest")

def envelope(y, step, sign):
    y = y * sign
    for i in range(1, len(y)): y[i] = min(y[i], y[i - 1] + step)
    for i in range(len(y) - 2, -1, -1): y[i] = min(y[i], y[i + 1] + step)
    return y * sign

def stairs(y, seed):
    r = np.random.default_rng(seed); out = y.copy(); held = y[0]; rise = r.uniform(0.18, 0.38)
    for i, v in enumerate(y):
        if abs(v - held) > rise: held = v; rise = r.uniform(0.18, 0.38)
        out[i] = held
    return out

GRADE = dict(sheep=0.18, mine=0.25, gully=0.32, lane=0.3, shelf=0.2, postern=0.6, water=0.6, ridge=0.6, shoulder=0.6, scree=0.6, screepass=0.5, crags=0.6, cragstream=0.6)
RIDGE = [(-130.8, -48.0, 43.5), (-131.8, -49.6, 44.3), (-132.7, -51.4, 45.4), (-133.3, -53.5, 45.8), (-133.8, -56.0, 46.0), (-134.7, -58.8, 47.0), (-135.7, -61.0, 48.0), (-137.0, -63.2, 48.5), (-137.9, -65.7, 49.0), (-137.6, -68.7, 48.9), (-137.0, -71.8, 48.7), (-136.2, -74.8, 48.5), (-135.0, -77.8, 48.6), (-133.9, -80.7, 49.0), (-133.1, -83.7, 48.7), (-132.4, -86.8, 47.8), (-131.4, -90.0, 47.6)]
PINS = dict(ridge=RIDGE, postern=[(*plan.GATES[3]["at"], plan.GATES[3]["sill"])], water=[(*plan.GATES[5]["at"], plan.GATES[5]["sill"])], sheep=[(-83.2, -78.05, 19.35), (-81.8, -75.25, 19.35)])
EXTRA = [
    dict(name="lane", width=2.0, points=[(-9, 54.5, 0), (-14, 55, 0), (-20, 53.5, 0), (-26, 51, 0), (-32, 48, 0), (-34, 43, 0), (-31.5, 37.8, 0), (-26, 36.3, 0), (-18, 36.2, 0), (-11, 36.2, 0)]),
    dict(name="mine", width=2.2, points=[(-30, 74, 0), (-54, 76, 0), (-66, 78, 0), (-84, 70, 0), (-96, 67, 0), (-102, 57, 0), (-101, 52, 0), (-98.5, 48, 0), (-103, 42, 0), (-106, 33, 0), (-106, 22, 0), (-101, 10, 0)]),
    dict(name="shelf", width=2.0, points=[(94, 34, 0), (92, 50, 0), (88, 60, 0), (85.7, 64.7, 0), (82.9, 69.1, 0), (79.8, 73.1, 0), (76.1, 76.9, 0), (72.3, 80.5, 0), (68.4, 84.1, 0), (64.6, 87.5, 0), (58.4, 93.2, 0), (48, 102, 0), (30, 122, 0), (14, 130, 0)]),
]

HOLD = dict(
    postern=[(-84, -34, 16.0), (-76, -31, 13.6), (-71, -38, 10.0), (-66, -45, 6.6), (-62, -39, 3.8), (-59.6, -37, 5.0), (-58.8, -31, 7.4), (-58.4, -25.6, 9.0), (-56.9, -23.4, 9.7), (-55.4, -25, 10.4), (-55.2, -28.5, 11.2), (-55.2, -33, 12.5), (-51.7, -33, 12.6)],
    water=[r["points"] for r in plan.ROADS if r["name"] == "water"][0])
HOLD["water"] = [(52.1, -34.1, 11.0), (53.3, -33.7, 10.95), (54.3, -33.4, 10.85), (55.6, -33.9, 10.7), (56.5, -36.2, 10.1), (57.4, -40, 8.75), (59.3, -42.8, 7.2), (60.1, -43.6, 7.15), (61, -42.8, 7.1), (62.6, -39.8, 5.2), (63.6, -35, 2.6), (65.8, -29, 0.4), (71, -31, -1.2), (76, -34, -1.6)]
FOLD = [(-81.07, -73.79), (-83.2, -78.05), (-80.9, -79.6), (-76.0, -81.2), (-74.5, -85.0), (-75.0, -89.4)]
KNOTS = dict(sheep=[(-80, 12), (-84, -34), FOLD[0], FOLD[-1]], ridge=[(-128, -28)], shoulder=[], scree=[(-104, -118)], screepass=[], crags=[(85.4, -29)], cragstream=[(89.6, -98)])
TRENCH = [(-90, -75.5), (-88.5, -74.2), (-86, -74.6), (-83, -76.4), (-80, -77.8), (-77, -78.35), (-70, -78.79)]
MOVES = [(1, 0), (2, 1), (1, 1), (1, 2), (0, 1), (-1, 2), (-1, 1), (-2, 1), (-1, 0), (-2, -1), (-1, -1), (-1, -2), (0, -1), (1, -2), (1, -1), (2, -1)]

def leg(land, soft, points, a, b, g, wet, cell=2.0, room=20, bar=None):
    from scipy import sparse
    from scipy.sparse.csgraph import dijkstra
    q = np.asarray(points, float)[:, :2]; low, high = np.maximum(np.minimum(q.min(0), np.minimum(a, b)) - room, (-255, -311)), np.minimum(np.maximum(q.max(0), np.maximum(a, b)) + room, (255, 263)); nx, nz = np.ceil((high - low) / cell).astype(int) + 1
    X, Z = np.meshgrid(low[0] + np.arange(nx) * cell, low[1] + np.arange(nz) * cell); y = land.at(soft, X.ravel(), Z.ravel()); gx, gz = np.gradient(y.reshape(nz, nx), cell)[::-1]; bad = land.at(wet.astype(float), X.ravel(), Z.ravel()) > 0.3
    off = cKDTree(dense(points, 0.5)[:, :2]).query(np.c_[X.ravel(), Z.ravel()], workers=4)[0]; toll = (1 + (off / 9) ** 2) * (1 + 0.35 * np.hypot(gx, gz).ravel()) * np.where(bad, 9, 1); toll = toll if bar is None else toll * np.where(cKDTree(dense(bar, 0.25)[:, :2]).query(np.c_[X.ravel(), Z.ravel()])[0] < 1.6, 200, 1); near = lambda p: int(np.argmin((X.ravel() - p[0]) ** 2 + (Z.ravel() - p[1]) ** 2)); I, J = np.meshgrid(np.arange(nx), np.arange(nz)); n = nx * nz; rows, cols, cost = [], [], []
    for k, (dx, dz) in enumerate(MOVES):
        ok = np.flatnonzero(((I + dx >= 0) & (I + dx < nx) & (J + dz >= 0) & (J + dz < nz)).ravel()); to = ok + dx + dz * nx; L = cell * np.hypot(dx, dz); steep = np.abs(y[to] - y[ok]) / L / g; c = L * (toll[ok] + toll[to]) / 2 * (1 + 0.5 * steep ** 2 + 14 * np.maximum(steep - 0.9, 0) ** 2)
        for m, (ex, ez) in enumerate(MOVES):
            turn = np.arccos(np.clip((dx * ex + dz * ez) / np.hypot(dx, dz) / np.hypot(ex, ez), -1, 1)); rows.append(ok + m * n); cols.append(to + k * n); cost.append(c + 2.6 * turn ** 2)
    graph = sparse.csr_matrix((np.concatenate(cost), (np.concatenate(rows), np.concatenate(cols))), (16 * n, 16 * n)); far, before, _ = dijkstra(graph, indices=near(a) + n * np.arange(16), min_only=True, return_predecessors=True); at = near(b) + n * np.arange(16); i = at[np.argmin(far[at])]; way = []
    while i >= 0: way.append((X.ravel()[i % n], Z.ravel()[i % n])); i = before[i]
    way = np.array(way[::-1], float); way[0], way[-1] = a, b; return way

def route(land, h, road, wet):
    ends = [tuple(road["points"][0][:2]), *KNOTS[road["name"]], tuple(road["points"][-1][:2])]; soft = ndimage.gaussian_filter(h, 2.5); g = min(GRADE[road["name"]], 0.42); out = []
    for a, b in zip(ends, ends[1:]):
        w = ndimage.gaussian_filter1d(dense(np.c_[np.array(FOLD), np.zeros(len(FOLD))], 0.25), 3.2, axis=0, mode="nearest")[:, :2] if (a, b) == (FOLD[0], FOLD[-1]) else leg(land, soft, road["points"], a, b, g, wet, bar=np.c_[np.array(TRENCH + [(-50, -80.05)]), np.zeros(len(TRENCH) + 1)] if road["name"] == "sheep" else None); w = dense(np.c_[w, np.zeros(len(w))], 0.5); w = np.c_[ndimage.gaussian_filter1d(w[:, :2], 2.6, axis=0, mode="nearest"), w[:, 2]]; w[0, :2], w[-1, :2] = a, b; out.append(w if not out else w[1:])
    way = np.vstack(out)
    if road["name"] == "ridge":
        near = lambda q: int(np.argmin(np.hypot(way[:, 0] - q[0], way[:, 1] - q[1]))); mid = dense(curve([(*q[:2], 0) for q in RIDGE], 2), 0.5); way = dense(np.vstack([way[:max(near(RIDGE[0]) - 7, 1)], mid, way[near(RIDGE[-1]) + 7:]]), 0.5)
    return way

def track_line(road): return dense(road["line"], 1)[:, :2] if "line" in road else dense(curve(HOLD.get(road["name"], road["points"]), 2), 1)[:, :2]

def lane_form(p):
    k = np.array(LANE["form"]); s = np.r_[0, np.cumsum(np.hypot(*np.diff(np.asarray(p)[:, :2], axis=0).T))]; at = np.maximum.accumulate([s[int(np.hypot(p[:, 0] - q[0], p[:, 1] - q[1]).argmin())] for q in k]) + np.arange(len(k)) * 1e-6
    return [ndimage.gaussian_filter1d(np.interp(s, at, k[:, j]), 1.2 / max(s[1], 0.05)) for j in (2, 3, 4)]

def track(land, h, road, seed, main=None):
    held = road["name"] in HOLD; p = dense(road["line"], 0.25) if "line" in road else dense(curve(HOLD.get(road["name"], road["points"]), 2), 0.25); n, g = len(p), GRADE[road["name"]]; s = np.arange(n) * 0.25
    if held: p[:, 2] = ndimage.gaussian_filter1d(p[:, 2], 2)
    ground = ndimage.gaussian_filter1d(land.at(ndimage.gaussian_filter(h, 1.5), p[:, 0], p[:, 1]), 5)
    y = 0.92 * envelope(ground.copy(), g * 0.25, 1) + 0.08 * envelope(ground.copy(), g * 0.25, -1)
    if road["name"] == "lane": deep, half, steep = lane_form(p); y -= deep * (1 + 0.06 * np.clip(wander(n, 0.25, 4, seed + 5), -1.5, 1.5)); y = envelope(ndimage.gaussian_filter1d(y, 3), 0.32 * 0.25, 1)
    if held:
        join = np.minimum(ease(0, 7, s), ease(0, 5, s[-1] - s) if road["name"] == "water" else 1); y = p[:, 2] * join + y * (1 - join)
    ends = [(p[0, 0], p[0, 1], ground[0]), (p[-1, 0], p[-1, 1], ground[-1])] if road["name"] not in ("lane", "sheep", "gully", "postern", "water") else []
    for x, z, v in ends + PINS.get(road["name"], []):
        far = np.abs(s - s[np.argmin(np.hypot(p[:, 0] - x, p[:, 1] - z))]); y = np.clip(y, v - g * far, v + g * far)
    y = ndimage.gaussian_filter1d(y, 2 if held else 3); pitch = np.abs(np.gradient(y, 0.25)); m = ease(0.3, 0.42, ndimage.gaussian_filter1d(pitch, 6))
    y = y * (1 - m) + stairs(y, seed) * m
    w = np.maximum(road["width"] / 2 * (1 + 0.2 * np.clip(wander(n, 0.25, 7, seed + 1), -1.5, 1.5)), 0.8); side = 0.25 * wander(n, 0.25, 11, seed + 2) * (ease(4, 9, s) if road["name"] == "water" else 1)
    if road["name"] == "ridge": thin = ease(3, 1, np.min([np.hypot(p[:, 0] - q[0], p[:, 1] - q[1]) for q in RIDGE], 0)); w = w * (1 - thin) + 0.45 * thin; side = side * (1 - thin)
    t = np.gradient(p[:, :2], axis=0); t /= np.maximum(np.hypot(*t.T), 1e-6)[:, None]
    if road["name"] == "lane": side = side * 1.8; return np.c_[p[:, 0] - t[:, 1] * side, p[:, 1] + t[:, 0] * side, y, np.clip(half * (1 + 0.12 * np.clip(wander(n, 0.25, 3, seed + 1), -1.5, 1.5)), 0.8, 1.3), steep, deep]
    return np.c_[p[:, 0] - t[:, 1] * side, p[:, 1] + t[:, 0] * side, y, w]

def lay(h, y, e, slope, cut, fill, most=None):
    top = y + 0.06 * np.maximum(e - 4, 0) ** 2 + e * np.maximum(cut, 1.8 * slope + 0.12); low = y - 0.08 * np.maximum(e - 3, 0) ** 2 - e * np.maximum(fill, 1.5 * slope + 0.05); up = np.maximum(low - h, 0)
    if most is not None: up = np.minimum(up, most)
    return np.minimum(h + up, np.maximum(top, y))

def features(land, h):
    X, Z = land.X, land.Z
    d, _, _ = land.near([(-50, 54, 0), (-51, 44, 0), (-48.6, 32, 0), (-49, 20, 0)], 16); west = X < -49.6 + 1.2 * np.sin(Z * 0.16)
    crest = np.where(west, 1 - ease(0.4, 4.4, d), 1 - ease(0.5, 13, d)); h = h + (2.8 + 0.3 * land.swift(8, 71, 2)) * crest
    u, v = X - 56 + 1.6 * np.sin((Z - 52) * 0.11), Z - 52; ragged = land.swift(9, 821, 2); m = ease(11.6, 7.4, np.abs(u + 1.6 * ragged)) * ease(15.6, 9.5, np.abs(v + 2.4 * land.swift(6, 822, 2))); h = h + m * 0.125 * (np.cos(2 * np.pi * (u + 0.35 * land.swift(12, 72, 2)) / 5.2) * (0.8 + 0.3 * land.swift(7, 73, 2)))
    u, v = X - 45 - 0.7 * np.sin(Z * 0.2) - 1.3 * land.swift(11, 823, 2), Z - 60; h = h + 0.9 * np.clip(0.85 + 0.5 * land.swift(8, 824, 2), 0.2, 1.4) * ease(16.5, 12, np.abs(v)) * np.where(u > 0, 1 - ease(0, 9, u), 1 - ease(0, 1.3, -u))
    d, _, _ = land.near([(-24.5, 42, 0), (-22.6, 52, 0), (-22, 61.5, 0)], 3); keep = land.near(dense(curve(next(q for q in EXTRA if q["name"] == "lane")["points"], 2), 0.5), 9)[0]; h = h - (0.55 + 0.2 * land.swift(5, 74, 2)) * (1 - ease(0.25, 1.15, d)) * ease(4.5, 6.5, keep)
    h = threshold(land, high_bank(land, front(land, h)))
    r = np.hypot(X + 95, Z - 55); a = np.abs(np.arctan2(Z - 55, X + 95) - 0.12); y0 = float(land.at(h, [-95], [55])[0]); cone = y0 - 0.13 * r + 0.25 * land.swift(5, 75, 2)
    raise_ = np.clip(cone - h, 0, 2.2) * ease(26, 17, r) * ease(1.15, 0.7, a) * ease(0, 5, r); water = getattr(land, "water", None)
    if water is not None: raise_ = raise_ * ease(1.5, 7, ndimage.distance_transform_edt(~np.isfinite(water)) * 0.5)
    return h + raise_

STRIP = [(88, 60), (85.7, 64.7), (82.9, 69.1), (79.8, 73.1), (76.1, 76.9), (72.3, 80.5), (68.4, 84.1), (64.6, 87.5)]
PATCH = {"half": 5.3, "from": 33.5, "to": 39.0, "ruts": (24, 60)}
LANDING = [(90.0, 55.2, -5.1), (91.1, 51.8, -4.5), (91.8, 48.6, -3.7), (92.4, 45.4, -2.95), (92.5, 42.4, -2.25), (91.6, 40.0, -1.9), (89.8, 38.0, -1.75), (88.0, 36.4, -1.75)]
BANK = dict(foot=1.3, rise=4.1, wide=2.7, lift=0.6, vary=0.35, drop=0.15, fan=1.6, lead=[(89.8, 56.2)], slid=[(0.3, 2.6, 1.0), (0.7, 3.4, 0.85)], bays=[(0, 0), (0.1, 0.2), (0.2, 1.45), (0.3, 0.5), (0.42, 0.1), (0.52, 1.6), (0.6, 1.0), (0.7, 0), (0.82, 0.25), (0.9, 1.2), (1, 0.35)], stones=[(0.27, 2.0, 1.0), (0.32, 2.6, 0.7), (0.335, 1.9, 0.5), (0.5, 3.0, 0.6), (0.66, 2.1, 0.8), (0.72, 2.5, 1.1), (0.75, 1.9, 0.5), (0.9, 2.7, 0.7)])
LANE = dict(form=[(-9, 54.5, 0, 0.9, 0.7), (-14.5, 55, 1.95, 1.2, 1.2), (-17, 54.5, 1.95, 0.9, 1.6), (-20, 53.5, 2.0, 1.1, 1.5), (-23, 52.3, 1.95, 0.85, 2.0), (-26, 51, 1.95, 1.3, 0.9), (-29, 49.6, 2.1, 0.9, 1.8), (-32, 48, 2.1, 1.2, 1.0), (-33.6, 45, 1.35, 0.85, 1.9), (-34, 43, 1.35, 1.1, 1.2), (-33, 40.2, 1.4, 0.85, 1.9), (-31.5, 37.8, 2.05, 1.25, 1.0), (-28.5, 36.9, 2.3, 0.85, 2.0), (-25, 36.3, 2.3, 1.0, 1.9), (-21, 36.2, 2.1, 0.82, 2.1), (-16, 36.2, 2.05, 0.95, 2.1), (-11, 36.2, 0, 0.95, 0.8)], bank=0.7, crest=1.0, sill=1.35, turn=(-34, 43), gutter=[(15.5, 13.8, 4.34), (17.6, 16, 4.24), (20.5, 17.2, 4.12)], old=[(18, 38), (16.2, 29), (17.8, 21), (16, 13)], dip=0.35)
RUBBLE = [(-46, -104), (-42, -107), (-36, -102)]
BLOCKS = [(-60, -93, 10.8), (-57.6, -90.4, 12.6), (-55, -87.4, 14.7), (-52, -80, 18.7)]

ROUND4 = dict(east=[[22, 9.5, 4.7], [30, 10.5, 5.0], [36, 10.8, 4.8], [41, 12, 4.4]], east_lip=dict(y=8.4, x=[32.5, 40]), scarp=dict(line=[(-5.6, 8.9), (-6.6, 6.6), (-7.4, 5.0), (-8.8, 3.7), (-10.2, 2.6), (-12, 1.8), (-14.4, 1.7), (-17, 1.6), (-19.6, 1.8)], lip=8.4, toe=5.1), ledge_gap=[28, 38], floor=12.0, clear=3.0, tooth_top=14.5,
              tooth=[(43.5, -45.2), (45, -46.6), (49, -46.4), (51, -44.0), (48.5, -42.4), (45, -43)], shelf=dict(x=[-37.5, -21.5], z=[-5, 5.5], y=[10.0, 11.0]))

def frontier():
    about = numbers()
    next(q for q in about["ditches"] if q["name"] == "east").update(line=ROUND4["east"], lip=ROUND4["east_lip"]); about["north_ledge"]["gap"] = ROUND4["ledge_gap"]
    for one in about["ditches"]: one["inner_slope"] = [75, 81]
    return about

def within(land, ring):
    p = np.asarray(ring, float); out = np.zeros(land.X.shape, bool); best = np.full(land.X.shape, 1e9)
    for (ax, az), (bx, bz) in zip(p, np.roll(p, -1, 0)):
        t = np.clip(((land.X - ax) * (bx - ax) + (land.Z - az) * (bz - az)) / ((bx - ax) ** 2 + (bz - az) ** 2), 0, 1); best = np.minimum(best, np.hypot(land.X - ax - t * (bx - ax), land.Z - az - t * (bz - az))); out ^= ((az > land.Z) != (bz > land.Z)) & (land.X < (bx - ax) * (land.Z - az) / (bz - az + 1e-12) + ax)
    return np.where(out, best, -best)

def court(land):
    h = land.h.astype(float); w6 = [q for q in plan.WALLS[6]["line"] if q[0] > 34]; w5 = [q for q in plan.WALLS[5]["line"] if q[1] < -38]; room = within(land, w6 + w5 + [(50, -39), (34, -39)]); faces = np.minimum(land.near([(*q, 0) for q in plan.WALLS[6]["line"]], 20)[0] - plan.WALLS[6]["thick"] / 2, land.near([(*q, 0) for q in plan.WALLS[5]["line"]], 20)[0] - plan.WALLS[5]["thick"] / 2)
    m = ease(-0.6, 0.2, room) * ease(-40.5, -43.5, land.Z)
    for q in plan.TOWERS.values(): m = m * ease(0.2, 0.7, np.hypot(land.X - q["at"][0], land.Z - q["at"][1]) - q["radius"])
    floor = ROUND4["floor"] + 0.06 * np.clip(land.swift(4, 801, 2), -1.5, 1.5); h = h * (1 - m) + np.minimum(h, floor) * m
    e = np.minimum(within(land, ROUND4["tooth"]) + 0.25 * np.clip(land.swift(2.2, 802, 2), -1.5, 1.5), faces - ROUND4["clear"]); top = ROUND4["tooth_top"] - 0.35 * np.clip(0.6 + land.swift(2.4, 803, 2), 0, 1.6); body = np.minimum(top, floor + 3.4 * np.maximum(e, 0)); on = e > 0
    land.h = np.where(on, np.maximum(body, h), h).astype(np.float32); land.hard = np.where(on, 1, land.hard); land.kind[on] = KIND["cut"]; return land

def threshold(land, h):
    one = ROUND4["shelf"]; (x0, x1), (z0, z1), (low, high) = one["x"], one["z"], one["y"]; bend = np.clip(land.swift(5, 811, 2), -1.5, 1.5); e = np.minimum(np.minimum(land.X - x0, x1 - land.X), z1 - land.Z) + 0.8 * bend; m = ease(-2.5, 0.3, e) * ease(z0 - 4, z0, land.Z); top = high - 0.15 + 0.1 * bend - 0.75 * ease(-1.5, 4.5, land.Z); return h * (1 - m) + np.clip(h, np.minimum(low + 0.15 + 0.1 * bend, top), top) * m

def tread(land, h, dry, name="scree"):
    way = np.asarray(land.tracks[name])[:, :2]; way = dense(np.c_[way, np.zeros(len(way))], 0.25); way[:, 2] = ndimage.gaussian_filter1d(land.at(h, way[:, 0], way[:, 1]), 3); d, y, _ = land.near(np.c_[way, np.zeros(len(way))], 4)
    return np.where(dry, h + np.clip(y - h, -0.7, 0.45) * ease(1.5, 0.75, d) * ease(-99, -102, land.Z), h)

def ford(land, h, name="cragstream", at=(93.2, -101.6)):
    if name not in land.tracks or getattr(land, "water", None) is None: return h
    way = np.asarray(land.tracks[name])[:, :2]; d = land.near(np.c_[way, np.zeros(len(way))], 3)[0]; here = np.isfinite(land.water) & (d < 1.1) & (np.hypot(land.X - at[0], land.Z - at[1]) < 2.2); bed = np.where(here, land.water, 0) - 0.16 - 0.35 * np.maximum(d - 0.7, 0) + 0.03 * land.swift(1.5, 996, 1)
    if hasattr(land, "free"): land.free = np.where(here, np.maximum(land.free, bed), land.free)
    return np.where(here, np.maximum(h, bed), h)

def sill(land, h, dry):
    gate = plan.GATES[3]; way = np.asarray(land.tracks["postern"])[:, :2]; way = way[(way[:, 0] > -56.5) & (way[:, 1] < -24.5) & (way[:, 1] > -33.6) & (way[:, 0] < -53.6)]; way = dense(np.c_[way, np.zeros(len(way))], 0.25); s = np.arange(len(way)) * 0.25; left = s[-1] - s
    y = np.maximum(ndimage.gaussian_filter1d(land.at(h, way[:, 0], way[:, 1]), 2, mode="nearest"), gate["sill"] - 0.06 - 0.36 * np.maximum(left - 2.4, 0)); way[:, 2] = y; d, y, m = land.near(np.c_[way, ease(0, 1, s)], 4); return np.where(dry & (d < 4) & (m > 0.02), np.maximum(h, y - 5 * np.maximum(d - 0.8, 0) - 3 * (1 - m)), h)

def brace(land, h, dry):
    way = np.asarray(land.tracks["postern"])[:, :2]; way = way[(way[:, 0] > -71.5) & (way[:, 0] < -61.5) & (way[:, 1] < -37)]; way = dense(np.c_[way, np.zeros(len(way))], 0.25); s = np.arange(len(way)) * 0.25; way[:, 2] = ndimage.gaussian_filter1d(land.at(h, way[:, 0], way[:, 1]), 2, mode="nearest"); m = ease(0, 1, s) * ease(0, 1, s[-1] - s)
    d, y, m = land.near(np.c_[way, m], 5); rim = 2.1 + 0.15 * land.swift(2.5, 995, 2); return np.where(dry & (d < 5) & (m > 0.02), np.maximum(h, y - 0.04 - 2.6 * np.maximum(d - rim, 0) - 3 * (1 - m)), h)

def treads(X, Z, smooth, gx, gz, tilt, permit, seed=987):
    r = np.random.default_rng(seed); x0, z0 = X[0, 0], Z[0, 0]; pick = lambda f, x, z: ndimage.map_coordinates(f, [[(z - z0) * 2], [(x - x0) * 2]], order=1, mode="constant")[0]; taken = np.zeros(X.shape, bool); lines = []; good = np.argwhere(permit > 0.45); tries = int(len(good) / 4 / 24)
    def draw(x, z, long, lean, sign, start=None):
        pts = [] if start is None else list(start); bend = 0; reach = 0
        while reach < long:
            a, b = pick(gx, x, z), pick(gz, x, z); t = np.hypot(a, b)
            if t < 0.1 or pick(permit, x, z) < 0.12: break
            pts.append((x, z, a / t, b / t)); bend = 0.86 * bend + r.normal(0, 0.05); w = lean + bend; x, z = x + 0.25 * (sign * -b / t * np.cos(w) + a / t * np.sin(w)), z + 0.25 * (sign * a / t * np.cos(w) + b / t * np.sin(w)); reach += 0.25
        return np.array(pts)
    def busy(q, room): i, j = np.clip(((q[:, 1] - z0) * 2).round().astype(int), 0, X.shape[0] - 1), np.clip(((q[:, 0] - x0) * 2).round().astype(int), 0, X.shape[1] - 1); return room[i, j].mean()
    def keep(q, deep):
        lines.append((q, deep)); i, j = ((q[:, 1] - z0) * 2).round().astype(int), ((q[:, 0] - x0) * 2).round().astype(int); taken[np.clip(i, 0, X.shape[0] - 1), np.clip(j, 0, X.shape[1] - 1)] = True
    for _ in range(tries):
        i, j = good[r.integers(len(good))]; x, z = X[i, j], Z[i, j]
        for _ in range(r.choice([1, 2, 3, 4, 5], p=[0.26, 0.3, 0.24, 0.14, 0.06])):
            a, b = pick(gx, x, z), pick(gz, x, z); t = max(np.hypot(a, b), 0.05); q = draw(x + r.normal(0, 0.3), z, np.clip(r.lognormal(1.9, 0.34), 3.5, 10.5), np.radians(r.normal(0, 7)), r.choice([-1, 1])); down, slip = r.uniform(1.4, 4.2), r.normal(0, 3.2); x, z = x - a / t * down - b / t * slip, z - b / t * down + a / t * slip
            if len(q) < 12 or busy(q, ndimage.binary_dilation(taken, iterations=2)) > 0.12: continue
            keep(q, r.uniform(0.5, 1.15))
            if r.random() < 0.5:
                k = r.integers(len(q) // 4, 3 * len(q) // 4 + 1); f = draw(q[k, 0], q[k, 1], r.uniform(3.5, 7.5), r.choice([-1, 1]) * np.radians(r.uniform(14, 26)), 1 if (q[-1, 0] - q[0, 0]) * -q[k, 3] + (q[-1, 1] - q[0, 1]) * q[k, 2] > 0 else -1)
                if len(f) >= 12 and busy(f[6:], ndimage.binary_dilation(taken, iterations=1)) < 0.35: keep(f, r.uniform(0.4, 0.8))
    if not lines: return np.zeros(X.shape), np.zeros(X.shape)
    s = [np.arange(len(q)) * 0.25 for q, _ in lines]; deep = np.concatenate([d * ease(0, r.uniform(0.7, 1.8), v) * ease(0, r.uniform(0.7, 1.8), v[-1] - v) * np.clip(1 + 0.4 * ndimage.gaussian_filter1d(r.standard_normal(len(v)), 3) * 3, 0.35, 1.5) for (_, d), v in zip(lines, s)]); p = np.concatenate([q for q, _ in lines]); mark = np.concatenate([np.full(len(q), k) for k, (q, _) in enumerate(lines)])
    cells = np.c_[X.ravel(), Z.ravel()]; d, i = cKDTree(p[:, :2]).query(cells, k=6, distance_upper_bound=1.9, workers=4); on = d < 1.9; i = np.where(on, i, 0); up = (cells[:, None, 0] - p[i, 0]) * p[i, 2] + (cells[:, None, 1] - p[i, 1]) * p[i, 3]; w = np.where(on, np.exp(-((d / 0.45) ** 2)) + 1e-9 * on, 0); w = w / np.maximum(w.sum(1, keepdims=True), 1e-12); size = deep[i] * np.clip(tilt.ravel()[:, None] / 0.26, 0.45, 1.25)
    form = 0.105 * np.exp(-(((up + 0.55) / 0.5) ** 2)) - 0.15 * np.exp(-(((up - 0.4) / 0.42) ** 2)); fade = ease(1.9, 1.1, d); delta = (w * form * size * fade).sum(1).reshape(X.shape); worn = (w * np.exp(-((up / 0.5) ** 2)) * np.minimum(size, 1) * fade).sum(1).reshape(X.shape)
    slope = (tilt > 0.13) & (tilt < 0.5); m = ndimage.gaussian_filter(np.minimum(permit * 1.6, 1), 1); delta, worn = delta * m, worn * m; touched = np.abs(delta) > 0.02; near = ndimage.uniform_filter(slope.astype(float), 41); local = np.where(slope & (near > 0.25), ndimage.uniform_filter((touched & slope).astype(float), 41) / np.maximum(near, 0.01), 0); long = np.array([v[-1] for v in s])
    print(f"cattle steps: {len(lines)}, length {np.percentile(long, 5):.1f} to {np.percentile(long, 95):.1f} m, middle {np.median(long):.1f}, on {(touched & slope).sum() / max(slope.sum(), 1):.0%} of the slopes, most in 20 m {local.max():.0%}"); return delta, worn

def meadow(land, h, dry, main, folder=None):
    x0, x1, z0, z1 = -106, 106, 0, 156; box = np.s_[int((z0 + 312) * 2):int((z1 + 312) * 2), int((x0 + 256) * 2):int((x1 + 256) * 2)]; X, Z, g, road = land.X[box], land.Z[box], h[box], main[box]
    smooth = ndimage.gaussian_filter(g, 2.4); broad = ndimage.gaussian_filter(g, 9); gz, gx = np.gradient(ndimage.gaussian_filter(g, 6), 0.5); tilt = np.hypot(gx, gz); near = np.hypot(*np.gradient(smooth, 0.5)); rock = ndimage.binary_opening(land.hard[box] > 0.45) | np.isin(land.kind[box], [KIND["cut"], KIND["cliff"]])
    shore_ = ndimage.distance_transform_edt(dry[box]) * 0.5; free = ease(4, 9, Z) * ease(152, 138, Z) * ease(102, 88, np.abs(X)) * ease(0.3, 2.2, ndimage.distance_transform_edt(~rock) * 0.5) * ease(0.85, 0.55, near) * ease(0.8, 2.4, shore_)
    for b in plan.BUILDINGS.values():
        c, s = np.cos(b["turn"]), np.sin(b["turn"]); dx, dz = X - b["at"][0], Z - b["at"][1]; free = free * ease(1.0, 3.2, np.hypot(np.maximum(np.abs(dx * c - dz * s) - b["size"][0] / 2, 0), np.maximum(np.abs(dx * s + dz * c) - b["size"][1] / 2, 0)))
    b = plan.BUILDINGS[2]; c, s = np.cos(b["turn"]), np.sin(b["turn"]); dx, dz = X - b["at"][0], Z - b["at"][1]; u, v = dx * c - dz * s, dx * s + dz * c; free = free * ease(0, 2.5, np.hypot(np.maximum(np.maximum(-10 - u, u - 7), 0), np.maximum(np.maximum(-7 - v, v - 9), 0)))
    foot = np.minimum(land.near(LANDING, 8)[0], 9)[box]
    for name in GRADE:
        if name in land.tracks: way = np.asarray(land.tracks[name])[:, :2]; foot = np.minimum(foot, np.minimum(land.near(np.c_[way, np.zeros(len(way))], 8)[0], 9)[box])
    free = free * ease(1.1, 2.6, foot); off = free * ease(0.5, 2.2, road); sway = [land.swift(z, k, 2)[box] for z, k in ((11, 981), (4.5, 982), (17, 983), (7, 984), (2.6, 985))]
    grazed = ease(-0.5, 0.5, sway[2]) * ease(0.13, 0.22, tilt) * ease(0.5, 0.36, tilt)
    delta, worn = treads(X, Z, smooth, gx, gz, tilt, off * grazed * ease(-0.75, 0.35, sway[0] + 0.6 * sway[3]) * ease(20, 27, np.hypot(X - 5, Z - 122))); out = g + delta
    gather = np.clip((broad - smooth) / 0.35, -1, 1.5); flat = ease(0.17, 0.07, tilt); low = ease(3.6, 1.2, smooth - ndimage.minimum_filter(ndimage.gaussian_filter(np.where(dry[box], g, g - 0.5), 1), 41)); wet = np.clip(0.34 * flat + 0.42 * np.maximum(gather, 0) + 0.3 * low * ease(9, 2, shore_) + 0.22 * sway[2] - 0.2, 0, 1) * ease(0.32, 0.18, tilt)
    r = np.random.default_rng(986); blot = 0.75 * land.swift(6.5, 988, 2)[box] + 0.35 * sway[1] + 0.22 * sway[4]; clear = np.minimum(ease(2.2, 5.5, road), ease(2.4, 5, foot)); dent = ease(0.34, 1.15, blot + 1.5 * (wet - 0.35)) * clear * ease(0.2, 0.11, tilt) * (0.24 + 0.07 * sway[3]); dent = ndimage.gaussian_filter(dent, 1.1)
    out = out - dent * ease(0.05, 0.5, off); wet = np.maximum(wet, ease(0.02, 0.16, dent)); clump = ndimage.gaussian_filter(r.standard_normal(g.shape), 1.15); clump = clump / clump.std(); wide_ = ndimage.gaussian_filter(r.standard_normal(g.shape), 2.1); clump = np.where(sway[1] > 0, clump, 0.75 * clump + 0.75 * wide_ / wide_.std()); knolls = np.maximum(clump - 0.35, 0) * np.where(Z > 96, 1.35 * ease(0.15, 0.6, sway[0] + 0.5 * sway[2]), 1); damp = ease(0.12, 0.4, wet) * ease(0.2, 0.06, dent)
    out = out + off * knolls * (0.07 * ease(0.45, 1.15, sway[0] + 0.35 * sway[3]) + 0.15 * damp * ease(-0.35, 0.75, sway[3] + 0.4 * sway[0])) - off * damp * 0.05
    verge = free * ease(0.1, 0.5, road) * ease(3.4, 1.6, road); bite = ease(-0.1, 0.8, sway[3]) * np.exp(-(((road - 1.35 - 0.45 * sway[1]) / 0.55) ** 2)); out = out - verge * 0.15 * bite; roadside = ease(6, 1, road) * ease(0.02, 0.4, road)
    loose = off * ease(0.55, 0.42, near) * dry[box]
    for _ in range(14):
        for axis in (0, 1):
            fall = np.diff(out, axis=axis); a, b = (loose[:-1], loose[1:]) if axis == 0 else (loose[:, :-1], loose[:, 1:]); move = np.sign(fall) * np.maximum(np.abs(fall) - 0.27, 0) * 0.25 * np.minimum(a, b)
            if axis == 0: out[:-1] += move; out[1:] -= move
            else: out[:, :-1] += move; out[:, 1:] -= move
    h = h.copy(); h[box] = np.where(dry[box], out, g)
    if folder is not None:
        yard = np.zeros(g.shape)
        for b in plan.BUILDINGS.values():
            if b["name"] in ("Great barn", "Farmhouse", "Sheepfold"): yard = np.maximum(yard, ease(15, 5, np.hypot(X - b["at"][0], Z - b["at"][1])))
        drink = ease(7, 1.5, shore_) * ease(0.3, 0.12, tilt) * ease(-0.2, 0.7, sway[2]); cattle = np.maximum.reduce([0.8 * worn, 0.8 * roadside * np.clip(0.55 + 0.6 * sway[3], 0, 1), 0.75 * yard, 0.85 * drink, 0.7 * ease(3, 1, foot) * ease(0.7, 1.3, foot), 0.55 * off * wet * ease(0, 0.8, sway[0])]) * dry[box]; gates_ = np.min([np.hypot(X - q["at"][0], Z - q["at"][1]) for q in plan.GATES.values()], 0); most = 0.55 + 0.35 * np.maximum.reduce([drink, yard * 0.6, ease(9, 4, gates_)]); cattle = most * np.tanh(cattle / most); built = np.zeros(g.shape, bool)
        for b in plan.BUILDINGS.values(): c, s = np.cos(b["turn"]), np.sin(b["turn"]); dx, dz = X - b["at"][0], Z - b["at"][1]; built |= (np.abs(dx * c - dz * s) < b["size"][0] / 2 + 0.3) & (np.abs(dx * s + dz * c) < b["size"][1] / 2 + 0.3)
        cattle = cattle * (road > 0) * ~rock
        wet = np.maximum(wet * np.maximum(off, 0.5 * free), 0.8 * ease(2.2, 0.4, shore_) * ease(0.5, 0.25, tilt) * free) * (road > 0) * ~rock * dry[box]
        for name, m in (("wet", wet), ("cattle", cattle)): full = np.zeros(h.shape); full[box] = np.clip(ndimage.gaussian_filter(m, 1), 0, 1) * ~built; (full * 255).round().astype("u1").tofile(f"{folder}/mask-{name}.u8")
    return h

OUTLETS = [[(22.5, 9.8, 4.66), (21.3, 12.3, 4.58), (19.8, 14.6, 4.4), (18.6, 16, 4.3)], [(17.4, 29.5, 4.36), (16.6, 32.3, 4.3), (17, 34.6, 4.24), (17.8, 37, 4.16)], [(18.6, 38.2, 4.08), (19.6, 39.6, 3.94), (20.4, 41, 3.7)]]

def flood(g):
    fill = np.full(g.shape, np.inf); q = []
    for i in range(g.shape[0]):
        for j in range(g.shape[1]):
            if i in (0, g.shape[0] - 1) or j in (0, g.shape[1] - 1): fill[i, j] = g[i, j]; heapq.heappush(q, (g[i, j], i, j))
    while q:
        v, i, j = heapq.heappop(q)
        if v > fill[i, j]: continue
        for a in (-1, 0, 1):
            for b in (-1, 0, 1):
                y, x = i + a, j + b
                if 0 <= y < g.shape[0] and 0 <= x < g.shape[1] and max(v, g[y, x]) < fill[y, x]: fill[y, x] = max(v, g[y, x]); heapq.heappush(q, (fill[y, x], y, x))
    return fill

def grade(land, h, path):
    table, out = json.load(open(path)), h.copy(); ruffle = 0.55 * np.clip(land.swift(5, 996, 2), -1.6, 1.6) + 0.35 * np.clip(land.swift(1.8, 997, 2), -1.5, 1.5); lift = np.zeros(h.shape)
    for name, half, back, rate in (("east", 2.0, 9, 0.118), ("crown", 2.9, 18, 0.116)):
        rows = np.array(table[name], float); far = rows[rows[:, 1] > 14]; lead = np.asarray(land.tracks[name])[:, :2]; k = np.hypot(lead[:, 0] - far[0, 0], lead[:, 1] - far[0, 1]).argmin(); lead = lead if k > 0 and lead[0, 1] > lead[-1, 1] else lead[::-1]; k = np.hypot(lead[:, 0] - far[0, 0], lead[:, 1] - far[0, 1]).argmin()
        way = dense(np.c_[np.r_[lead[max(k - back, 0):k], far[:, :2]], np.zeros(min(k, back) + len(far))], 0.25); s = np.r_[0, np.cumsum(np.hypot(*np.diff(way[:, :2], axis=0).T))]; now = ndimage.gaussian_filter1d(land.at(ndimage.gaussian_filter(h, 0.8), way[:, 0], way[:, 1]), 3, mode="nearest"); aim = now.copy()
        for _ in range(3):
            for q in range(len(aim) - 2, -1, -1): aim[q] = max(aim[q], aim[q + 1] - rate * (s[q + 1] - s[q]))
        d, y, _ = land.near(np.c_[way[:, :2], np.minimum(aim - now, 0.5)], 9)
        wide = half + ((PATCH["half"] - half) * ease(PATCH["from"] - 2, PATCH["from"], land.Z) * ease(PATCH["to"] + 2, PATCH["to"], land.Z) if name == "crown" else 0); reach = np.clip(2.6 + 1.5 * ruffle + 2.5 * y, 1.3, 5); lift = np.maximum(lift, np.where(d < 9, y * (1 - ease(0, 1, (d - wide) / reach)) * (1 + 0.25 * ruffle * ease(0.1, 0.8, d - wide)), 0))
    lift = np.where(land.kind == KIND["cut"], 0, lift); return out + lift

def seat(land, h):
    m = ease(26.5, 28, land.X) * ease(35.5, 34, land.X) * (land.Z >= 2.5) * (land.Z <= 9); return h - np.maximum(h - np.interp(land.Z, [2.5, 4, 7], [9.05, 8.7, 8.2]), 0) * m

def drains(land, h):
    i0, i1, j0, j1 = int((2 + 312) * 2), int((84 + 312) * 2), int((-24 + 256) * 2), int((72 + 256) * 2); g = h[i0:i1, j0:j1].copy(); X, Z = land.X[i0:i1, j0:j1], land.Z[i0:i1, j0:j1]
    for line in OUTLETS:
        d, y, _ = land.near(dense(line, 0.25), 3); d, y = d[i0:i1, j0:j1], y[i0:i1, j0:j1]; g = np.where(d < 2.5, np.minimum(g, y + 0.9 * np.maximum(d - 0.55, 0)), g)
    fill = flood(g); road = np.zeros(g.shape, bool)
    for name, wide in (("mill", 3.4), ("east", 2.6), ("crown", 4.2)):
        way = land.tracks[name]; road |= (land.near(np.c_[np.array(way)[:, :2], np.zeros(len(way))], 9)[0][i0:i1, j0:j1] < wide) & (Z > 14)
    road |= (Z < 9.5) & (X > -14) & (X < 41) & (g > 7.5) & (fill - g < 0.4)
    m = ndimage.gaussian_filter((road & (fill - g > 0.015)).astype(float), 0.8) > 0.12; g = np.where(m & (fill > g), fill + 0.01, g)
    h = h.copy(); h[i0:i1, j0:j1] = g; return h

def footing(land, h, natural):
    for q in (plan.TOWERS[8], plan.TOWERS[14]):
        X, Z = land.X - q["at"][0], land.Z - q["at"][1]; e = (np.maximum(np.abs(X), np.abs(Z)) if q["shape"] == "square" else np.hypot(X, Z)) - q["radius"]; h = np.where(e < 3, np.maximum(h, natural - 0.03 - 3.2 * np.maximum(e - 1.1, 0)), h)
    return h

def bare(land, h, dry, main):
    steep = ndimage.binary_dilation(np.hypot(*np.gradient(h, 0.5)) > 2.2); tall = ndimage.maximum_filter(h, 5) - ndimage.minimum_filter(h, 5) > 2; face = steep & tall & dry & (main > 0.5) & ~np.isin(land.kind, [KIND["cut"], KIND["road"]])
    lab, n = ndimage.label(face, np.ones((3, 3))); keep = np.r_[False, ndimage.sum(face, lab, range(1, n + 1)) >= 6]; land.kind[keep[lab]] = KIND["cliff"]; land.hard = np.where(keep[lab], np.maximum(land.hard, 0.9), land.hard)
    edge = (land.X > 48.5) & (land.X < 55.5) & (land.Z > -16) & (land.Z < 3.5) & (np.hypot(*np.gradient(h, 0.5)) > 1.15) & dry & (main > 0.5); land.kind[edge] = KIND["cliff"]; land.hard = np.where(edge, np.maximum(land.hard, 0.9), land.hard)
    rock = ndimage.binary_opening(land.kind == KIND["cliff"], np.ones((2, 2))); high = ndimage.maximum_filter(h, 11) - ndimage.minimum_filter(h, 11) > 5; back = (ndimage.distance_transform_edt(~rock) * 0.5 <= 3) & (ndimage.maximum_filter(h, 7) - h < 3.5) & high & np.isin(land.kind, [KIND[q] for q in ("coarse_scree", "fine_scree", "gravel", "soil")]) & dry & (main > 0.5); land.kind[back] = 255

def numbers():
    here = os.path.dirname(os.path.abspath(__file__))
    for f in (os.path.join(os.environ.get("FORM_ROOT", "."), "front.json"), here + "/front.json", here + "/../../Build/Form/front.json"):
        if os.path.exists(f): return json.load(open(f))
    raise FileNotFoundError("front.json: put Build/Form/front.json beside the ground or in Tools/Form")

def across(land, line, extra, reach):
    p = dense(curve([tuple(q) for q in line], 2), 0.25); n = len(p); t = np.gradient(p[:, :2], axis=0); t /= np.hypot(*t.T)[:, None]; d, *cols = land.near(np.c_[p, extra(p, n), t, p[:, :2]], reach); tx, tz, px, pz = cols[-4:]
    return d, cols[:-4], (land.Z - pz) * tx - (land.X - px) * tz, (land.X - px) * tx + (land.Z - pz) * tz

RUNOUT = {"crown": 2.8, "east": 5.4}

def ditches(land, h, about):
    for i, one in enumerate(about["ditches"]):
        low, high = one["top"]; turn = np.deg2rad
        def extra(p, n):
            half = np.clip((low + high) / 4 + (high - low) / 4 * 0.8 * wander(n, 0.25, 3.5, 700 + i), low / 2, high / 2); rim = ndimage.gaussian_filter1d(land.at(h, p[:, 0], p[:, 1]), 5); near = np.minimum(half, p[:, 1] - one.get("castle_lip_z", -99) - 0.1)
            inner = np.tan(turn(np.clip(np.mean(one["inner_slope"]) + 4 * wander(n, 0.25, 2.2, 710 + i), *one["inner_slope"]))); outer = np.tan(turn(np.clip(np.mean(one["outer_slope"]) + 4 * wander(n, 0.25, 3, 720 + i), *one["outer_slope"]))); deep = np.maximum(rim - p[:, 2], 0.4)
            return np.c_[near - deep / inner, half - deep / outer, inner, outer]
        d, (y, a, b, inner, outer), v, along = across(land, one["line"], extra, 12); on = d < 12; b = np.maximum(b, 0.7 - a); T = y + inner * np.maximum(-v - a, 0) + outer * np.maximum(v - b, 0) + 2.2 * np.maximum(np.abs(along) - np.where(along > 0, RUNOUT[one["name"]], 1.3), 0) + 0.12 * np.clip(land.swift(4.5, 730 + i, 2), -1.5, 1.5); 
        if "lip" in one:
            inside = -v - a; m = ease(6.5, 3.5, inside) * ease(-1, 0, inside) * ease(one["lip"]["x"][0] - 1.5, one["lip"]["x"][0] + 1, land.X) * ease(one["lip"]["x"][1] + 1, one["lip"]["x"][1] - 1, land.X) * on; h = h + np.maximum(one["lip"]["y"] + 0.12 * np.clip(land.swift(3, 740, 2), -1.5, 1.5) - h, 0) * m
        cut = on & (T < h)
        if "castle_lip_z" in one: cut &= land.Z >= one["castle_lip_z"]
        for q in plan.TOWERS.values(): cut &= np.hypot(land.X - q["at"][0], land.Z - q["at"][1]) > q["radius"] * (1.42 if q["shape"] == "square" else 1) + 1.5
        h = np.where(cut, T, h); land.hard = np.where(cut, np.where(v < 0, 1, 0.75), land.hard); land.kind[cut] = KIND["cut"]
    return h

EASTEND = [(51.6, -2.5, 6.8, 2.0), (50.6, 0.5, 6.9, 2.4), (49.0, 3.0, 7.2, 2.8), (47.4, 5.7, 7.5, 3.2), (45.2, 7.7, 7.8, 3.5), (42.4, 8.7, 8.0, 4.0), (40.0, 8.5, 8.3, 4.6), (37.4, 8.3, 8.4, 4.7)]

def scarp(land, h):
    one = ROUND4["scarp"]; h = steep(land, h, [(*q, one["lip"], one["toe"]) for q in one["line"]]); return steep(land, h, EASTEND, 2.2)

def steep(land, h, line, reach=9):
    p = dense(curve(line, 2), 0.25); high, foot, p = p[:, 2], p[:, 3], p[:, :2]; n = len(p); t = np.gradient(p, axis=0); t /= np.hypot(*t.T)[:, None]; d, tx, tz, px, pz, bend, high, foot = land.near(np.c_[p, t, p, 0.3 * wander(n, 0.25, 3, 871), high, foot], 9)
    q = -((land.Z - pz) * tx - (land.X - px) * tz) + bend; along = np.abs((land.X - px) * tx + (land.Z - pz) * tz); on = d < 9; m = ease(1.6, 0.4, along) * ease(reach + 1.2, reach, q) * on; lip = high + 0.15 * np.clip(land.swift(3, 872, 2), -1.5, 1.5); face = 4.6 + 0.6 * np.clip(land.swift(2.4, 873, 2), -1, 1)
    up = np.maximum(lip - h, 0) * ease(-3.5, -1.5, q) * (q <= 0) * m; h = h + up; T = np.maximum(lip - face * np.maximum(q, 0), foot + 0.12 * np.clip(land.swift(3, 874, 2), -1.5, 1.5)); cut = on & (q > 0) & (T < h)
    for w in plan.TOWERS.values(): cut &= np.hypot(land.X - w["at"][0], land.Z - w["at"][1]) > w["radius"] + 1.3
    land.hard = np.where(cut & (m > 0.5), 1, land.hard); return np.where(cut, h * (1 - m) + T * m, h)

SHEER = [(-14, 13, 2.6, 10.6), (21.2, 41, 4.6, 10.6)]

def sheer(land, h):
    foot = ndimage.minimum_filter(h, 7); head = ndimage.maximum_filter(h, 7); m = np.zeros(h.shape)
    for x0, x1, z0, z1 in SHEER: m = np.maximum(m, ease(x0 - 1, x0 + 0.5, land.X) * ease(x1 + 1, x1 - 0.5, land.X) * ease(z0 - 0.5, z0, land.Z) * ease(z1 + 0.5, z1, land.Z))
    for w in plan.TOWERS.values(): m = m * ease(w["radius"] * (1.42 if w["shape"] == "square" else 1) + 0.6, w["radius"] * (1.42 if w["shape"] == "square" else 1) + 1.4, np.hypot(land.X - w["at"][0], land.Z - w["at"][1]))
    tall = head - foot; t = np.clip((h - foot) / np.maximum(tall, 0.1), 0, 1); low = foot + 0.12 * np.clip(land.swift(2.2, 981, 2), 0, 1.5); high = np.minimum(head, ndimage.maximum_filter1d(h, 9, axis=0) + 0.1) - 0.1 - 0.18 * np.clip(land.swift(2.6, 982, 2), 0, 1.5)
    goal = np.where(t < 0.5, np.minimum(h, low), np.maximum(h, np.minimum(high, h + 1.6))); done = h + (goal - h) * m * ease(2.2, 2.8, tall); land.kind[(done < h - 0.15) & (m > 0.5)] = KIND["cut"]; land.hard = np.where(done < h - 0.15, np.maximum(land.hard, 0.9), land.hard); return done

def forework(land, h, about, main):
    for i, name in enumerate(("palisade", "palisade_east")):
        way = land.tracks["crown"]; clear = land.near(np.c_[way, np.zeros(len(way))], 9)[0] - 3.3; p = dense([(*q, 0) for q in about["forework"][name]], 0.25); s = np.arange(len(p)) * 0.25; tall = about["forework"].get("bank", 1.1) * (1 + 0.1 * np.clip(wander(len(p), 0.25, 5, 740 + i), -1.5, 1.5)) * ease(-0.8, 1.2, s) * ease(-0.8, 1.2, s[-1] - s); d, tall, _ = land.near(np.c_[p[:, :2], tall], 5); h = h + tall * (1 - ease(0.55, 2.4, d)) * ease(0.1, 1.6, clear)
    return h

def ledge(land, h, about, floor):
    one = about["north_ledge"]; wall = plan.WALLS[3]; base = np.array([q for q in plan.WALLS[3]["line"]], float); d, tx, tz, px, pz = land.near(np.c_[dense([(*q, 0) for q in base], 0.25)[:, :2], np.tile([1.0, 0.0], (len(dense([(*q, 0) for q in base], 0.25)), 1)), dense([(*q, 0) for q in base], 0.25)[:, :2]], 26); wide = np.mean(one["width"]) + (one["width"][1] - one["width"][0]) / 2 * np.clip(land.swift(5, 751, 2), -1, 1); e = d - wall["thick"] / 2 - 0.4 - wide
    for q in plan.TOWERS.values(): e = np.minimum(e, np.hypot(land.X - q["at"][0], land.Z - q["at"][1]) - q["radius"] * (1.42 if q["shape"] == "square" else 1) - 1.4)
    gate = one["keep"][0]; e = np.minimum(e, np.maximum(np.abs(land.X - gate[0]) - gate[2] - 0.4, 0)); slump = one["keep"][1]; soft = np.exp(-(((land.X - slump[0]) / slump[2]) ** 2)); e = np.maximum(e, 0); top = ndimage.gaussian_filter(h, 1); near = land.near(np.c_[dense([(*q, 0) for q in base], 0.25)[:, :2], land.at(top, *(dense([(*q, 0) for q in base], 0.25)[:, :2] - [0, wall["thick"] / 2 + 1.6]).T)], 26)[1]
    slope = (2.1 + 0.5 * np.clip(land.swift(4.5, 752, 2), -1, 1)) * (1 - soft) + 1.0 * soft; goal = np.maximum(near + 0.2 - slope * e, np.maximum(h - 5 * ease(11, 4, e), floor + 0.25)); on = (d < 26) & (land.Z < pz) & (land.X > one["from_x"]) & (land.X < one["to_x"]) & (e > 0); m = ease(one["from_x"], one["from_x"] + 3, land.X) * ease(one["to_x"], one["to_x"] - 3, land.X) * np.maximum(ease(one["gap"][0], one["gap"][0] - 2.5, land.X), ease(one["gap"][1], one["gap"][1] + 2.5, land.X)); cut = on & (goal < h); land.hard = np.where(cut & (soft < 0.5), 1, land.hard); land.kind[cut & (soft > 0.5)] = KIND["boulders"]
    return np.where(cut, h * (1 - m) + goal * m, h)

def high_bank(land, h):
    p = dense(curve([(*q, 0) for q in BANK["lead"] + STRIP]), 0.25)[:, :2]; n = len(p); s = np.arange(n) * 0.25; end = s[-1]; base = ndimage.gaussian_filter1d(land.at(ndimage.gaussian_filter(h, 1.5), p[:, 0], p[:, 1]), 14); t = np.gradient(p, axis=0); t /= np.hypot(*t.T)[:, None]
    slump = np.exp(-(((s - 0.8) / 1.3) ** 2)) + np.exp(-(((end - 0.8 - s) / 1.4) ** 2)); slid = sum(m * np.exp(-(np.abs((s - q * end) / r) ** 2.6)) for q, r, m in BANK["slid"]); bay = np.interp(s / end, *zip(*BANK["bays"])); bay = ndimage.gaussian_filter1d(bay, 5) + 0.3 * np.clip(wander(n, 0.25, 3.5, 611), -1.4, 1.4)
    wide = np.clip(BANK["wide"] * (1 + 0.28 * np.clip(wander(n, 0.25, 5, 612), -1.4, 1.6)) - 0.35 * bay, 1.7, 5) + 2.2 * slump + BANK["fan"] * slid; edge = BANK["foot"] + np.maximum(bay, 0) + wide - 0.9 * slid; rise = (BANK["rise"] + BANK["lift"] * np.maximum(bay, 0) + BANK["vary"] * np.clip(wander(n, 0.25, 7, 613), -1, 1.6)) * (1 - BANK["drop"] * slid)
    d, base, edge, wide, rise, slid, tx, tz, px, pz = land.near(np.c_[p, base, edge, wide, rise, slid, t, p], 34); side = (land.X - px) * tz - (land.Z - pz) * tx; towards = side if side[int((67.4 + 312) * 2), int((79.7 + 256) * 2)] > 0 else -side; q = np.where(towards > 0, d, -d); on = d < 34; small = land.swift(1.8, 865, 2)
    k = np.clip((q - edge + wide) / np.maximum(wide, 1), 0, 1); k = k + slid * 0.16 * np.sin(2 * np.pi * np.clip(k * 1.15, 0, 1)); top = rise + (BANK["rise"] + 0.35 - rise) * ease(0.8, 5, q - edge); goal = base + top * k + 0.16 * small * ease(0, 0.3, k) * ease(1.02, 0.7, k); along = (land.X - px) * tx + (land.Z - pz) * tz; body = ease(-2.2, -1.2, q) * ease(0, 1, (3.2 + np.clip(q - edge, 0, 14) * 0.6 + (0.3 + np.clip(q - edge, 0, 14) * 0.15 + 2.2 * np.clip(land.swift(6, 864, 2), -1.4, 1.4) * ease(0, 4, q - edge)) * ease(0, 3, np.abs(along)) - np.abs(along)) / (3 + np.clip(q - edge, 0, 14) * 0.6)); back = q - edge + 1.2 * np.clip(land.swift(10, 861, 2), -1.4, 1.4) * ease(2, 6, q - edge); field = goal + (0.32 * land.swift(8, 862, 2) + 0.12 * land.swift(3, 863, 2)) * ease(1.2, 4.5, q - edge); face = np.where(q < edge, goal, h + np.maximum(field - h, 0) * ease(20, 6, back)); out = np.where(on, h * (1 - body) + face * body, h)
    r = np.random.default_rng(866)
    for u, off, size in BANK["stones"]: i = int(u * (n - 1)); x, z = p[i]; g = np.sign(side[int((67.4 + 312) * 2), int((79.7 + 256) * 2)]); x, z = x + g * t[i, 1] * off, z - g * t[i, 0] * off; a = r.uniform(0, np.pi); u_, v_ = (land.X - x) * np.cos(a) + (land.Z - z) * np.sin(a), (land.Z - z) * np.cos(a) - (land.X - x) * np.sin(a); out = out + size * 0.75 * np.clip(1.25 - (np.abs(u_ / (0.95 * size)) ** 2.6 + np.abs(v_ / (0.65 * size)) ** 2.6), 0, 1)
    return out

def landing(land, h):
    d, y, _ = land.near(dense(curve(LANDING, 2), 0.25), 6); e = np.maximum(d - 1.45, 0); free = np.full(h.shape, 9.0)
    for b in plan.BUILDINGS.values(): X, Z = land.X - b["at"][0], land.Z - b["at"][1]; c, s = np.cos(b["turn"]), np.sin(b["turn"]); free = np.minimum(free, np.hypot(np.maximum(np.abs(X * c - Z * s) - b["size"][0] / 2, 0), np.maximum(np.abs(X * s + Z * c) - b["size"][1] / 2, 0)))
    return np.where((d < 6) & (free > 0.7), np.clip(h, y - 0.7 * e, y + 0.9 * e), h)

def mend(land, h, line, steep=0.72, cut=False, half=0.7):
    p = dense(line, 0.25)[:, :2]; y = land.at(h, p[:, 0], p[:, 1]); good = 0.5 * envelope(y.copy(), steep * 0.25, 1) + 0.5 * envelope(y.copy(), steep * 0.25, -1); miss = good - y
    if cut: miss = envelope(y.copy(), steep * 0.25, 1) - y
    if np.abs(miss).max() < 0.02: return h
    d, miss, _ = land.near(np.c_[p, miss], 3); return h + miss * (1 - ease(half, half + 1.2, d))

def brow(land, h, natural, main):
    way = land.tracks["lane"]; p = dense(np.c_[way, np.zeros(len(way))], 0.25)[:, :2]; n = len(p); s = np.arange(n) * 0.25; cut = h < natural - 0.12; out = ndimage.distance_transform_edt(~cut) * 0.5; end = ease(1, 5, s) * ease(0.5, 3.5, s[-1] - s) * (1 - np.exp(-(((s - s[np.argmin(np.hypot(p[:, 0] - LANE["turn"][0], p[:, 1] - LANE["turn"][1]))]) / 2.5) ** 2))); end = end * ease(0.5, 1.6, lane_form(p)[0]) * np.maximum(np.clip(1 + 0.45 * wander(n, 0.25, 6, 884), 0.35, 1.5), ease(39.5, 38, p[:, 1]) * (1.15 + 0.35 * np.exp(-(((p[:, 0] + 17.5) / 3.5) ** 2)))); d, px, pz, end = land.near(np.c_[p, p, end], 7)
    side = ((land.Z - pz) * (pz + 2) + (land.X - px) * px) / np.maximum(np.maximum(d, 0.1) * np.hypot(px, pz + 2), 0.1); size = LANE["bank"] * (1 + 0.22 * np.clip(land.swift(5, 881, 2), -1.5, 1.5)); crest = LANE["crest"] + 0.3 * np.clip(land.swift(6, 882, 2), -1, 1)
    top = size * np.where(out < crest, np.exp(-(((out - crest) / 0.65) ** 2)), np.exp(-(((out - crest) / 1.15) ** 2))) * ease(0.05, 0.5, -side) * end * (d < 7) * ~cut * ease(0.5, 3, main)
    old, _, _ = land.near(dense(curve([(*q, 0) for q in LANE["old"]], 2), 0.25), 6); dip = LANE["dip"] * (1 + 0.4 * np.clip(land.swift(6, 883, 2), -1.5, 1.5)) * np.exp(-((old / 1.5) ** 2.4)) * ease(0.8, 4, main); h = h + top - np.where(cut, 0, dip); d, y, _ = land.near(LANE["gutter"], 4); return np.where(d < 4, np.minimum(h, y + 0.9 * np.maximum(d - 0.6, 0)), h)

SIEGE = dict(ring=(-21, 88), across=22, slump=1.85, cows=[(-37, 71), (-31, 78), (-27.6, 85), (-26.6, 92), (-22, 100), (-14, 107)], bank=[(-6, 48.7), (0, 48.4), (20, 46.8), (24, 46.6)], mound=(-32, 104))

def siege(land, h, main):
    way = land.tracks["lane"]; clear = ease(4, 6.5, land.near(np.c_[way, np.zeros(len(way))], 9)[0]); road = ease(0.8, 3, main); X, Z = land.X, land.Z; uneven = np.clip(land.swift(7, 891, 2), -1.4, 1.4); fine = np.clip(land.swift(2.6, 892, 2), -1.5, 1.5)
    line = dense(np.array([(*q, 0) for q in SIEGE["bank"]], float), 0.25)[:, :2]; run = np.arange(len(line)) * 0.25; d, x, z, run_, _ = land.near(np.c_[line, line, run, run], 8); ends = ease(0, 4, run_) * ease(0, 4, run[-1] - run_) * road * clear
    old = land.near(dense(curve([(*q, 0) for q in LANE["old"]], 2), 0.25), 6)[0]; notch = 1 - 0.55 * np.exp(-((old / 1.6) ** 2.4)); tall = 1.2 - 0.4 * ease(0.35, 1.1, land.swift(6, 894, 2)); side = np.where(Z > z, d, -d) - 0.1 * fine
    out = h + (d < 8) * ends * (tall * notch * np.exp(-(np.abs(side) / 1.35) ** 2.2) - 0.4 * np.exp(-(np.abs(side - 2.6) / 1.05) ** 2.6))
    x, z = SIEGE["ring"]; u, v = X - x, Z - z; r_ = np.hypot(u, v) + 0.6 * np.clip(land.swift(11, 893, 2), -1.4, 1.4) + 0.2 * fine; crest = SIEGE["across"] / 2 - 1.6; angle = np.arctan2(u, v); r_ = r_ + 0.8 * np.clip(land.swift(19, 895, 2), -1.2, 1.2); fell = np.exp(-(((angle - SIEGE["slump"] + 0.12 * uneven) / 0.46) ** 2)); trod = land.near(dense(curve([(*q, 0) for q in SIEGE["cows"]], 2), 0.25), 7)[0]; trod = np.maximum(trod + 0.12 * fine, 0); gap = (1 - ease(0.42, 0.2, np.abs(angle + 0.1 * uneven))) * (1 - 0.74 * fell) * (1 - 0.8 * np.exp(-((trod / 1.25) ** 2.2))); near = r_ < 22; mean = float(h[np.hypot(u, v) < 5].mean())
    stand = 0.85 * ease(1.65, 0.85, (np.abs(u / 4) ** 3 + np.abs(v / 3) ** 3) ** (1 / 3) + 0.1 * fine); out = out * (1 - stand) + (mean + 0.05 * fine) * stand; tall = np.clip(1.08 + 0.32 * uneven + 0.1 * fine, 0.75, 1.45)
    out = np.where(near, out + tall * np.exp(-(((r_ - crest) / 1.35) ** 2)) * gap * road - 0.35 * np.exp(-(((r_ - crest - 3.2) / 1.1) ** 2)) * (0.3 + 0.7 * gap) * (1 - fell) * road + 0.42 * fell * np.exp(-(((r_ - crest - 2.4) / 2) ** 2)) * (1 + 0.5 * fine) * road - 0.11 * np.exp(-((trod / 0.55) ** 2)) * ease(4, 6, np.hypot(u, v)) * road, out)
    x, z = SIEGE["mound"]; q = np.maximum(np.hypot((X - x) / 1.25, Z - z) + 0.35 * uneven, 0); return out + 1.3 * np.exp(-((q / 3.4) ** 2.6)) * road

def shore(land, dry):
    if dry.all(): return np.full(dry.shape, -99.0)
    d, (i, j) = ndimage.distance_transform_edt(dry, return_indices=True); return np.where(d <= 3, land.water[i, j] + 0.08, -99.0)

def rubble(land, h):
    p = dense(curve([(*q, 0) for q in RUBBLE], 2), 0.25)[:, :2]; n = len(p); s = np.arange(n) * 0.25; y = ndimage.gaussian_filter1d(land.at(ndimage.gaussian_filter(h, 1), p[:, 0], p[:, 1]), 6); d, y, s, px, pz = land.near(np.c_[p, y, s, p], 6); out = land.Z < pz + 0.15; e = np.maximum(d - 0.75, 0); lump = 0.1 * np.clip(land.swift(1.8, 621, 2), -1.5, 1.5); m = ease(6, 5, d) * ease(n * 0.25 - 0.3, n * 0.25 - 2, s)
    bed = np.where(d < 0.75, y + lump, np.where(out, np.minimum(h, y + lump - np.minimum(1.5 * e, 2.5)), h)); land.kind[(d < 2.2) & (s < 14)] = KIND["boulders"]; return h * (1 - m) + bed * m

def blocks(land, h):
    p = dense(BLOCKS, 0.25); p[:, 2] = stairs(ndimage.gaussian_filter1d(p[:, 2], 2), 631); d, y, _ = land.near(p, 6); e = np.maximum(d - 0.75, 0); lump = 0.3 * np.clip(land.swift(2, 632, 2), -1.4, 1.4) * ease(0.4, 1.4, d); up = np.maximum(h, y - (1.15 + 0.75 * np.clip(land.swift(5, 633, 2), 0, 1.4)) * e + lump * (e > 0)); bed = np.where(d < 0.75, y, np.minimum(up, np.maximum(y + 1.6 * e, y))); m = ease(6, 4.5, d)
    land.kind[(d < 5) & (up > h + 0.05)] = KIND["boulders"]; return h * (1 - m) + bed * m

BYPASS = dict(crown=[(150, 190)], mill=[(30, 66)], **{"pass": [(-215, -165)]})
JOINS = [("mill", "crown", (2, 72), 12, 13), ("east", "crown", (10, 44), 9, 9), ("west", "crown", (-1, 84), 11, 11)]

def carts(p, w, plain, seed, wide):
    n = len(p); r = np.random.default_rng(seed); s = np.arange(n) * 0.25; sway = lambda size, k: np.clip(wander(n, 0.25, size, seed + k), -1.7, 1.7); free = 1 - plain
    full = np.clip(2 * w * (0.8 + 0.2 * sway(15, 1) + 0.1 * sway(5, 2)), 3.0 if wide else np.where(w > 1.1, 2.5, 1.7), 7.0); lean = np.clip(0.5 + 0.13 * sway(19, 3), 0.3, 0.7); left, right = full * lean, full * (1 - lean)
    for at in np.cumsum(r.uniform(9, 24, max(int(s[-1] / 16), 1))):
        bite = np.exp(-np.abs((s - at) / r.uniform(1.2, 3.2)) ** 3) * r.uniform(0.35, 0.95) * (1 if wide else 0.4)
        if r.random() < 0.5: left = left - bite
        else: right = right - bite
    left, right = np.maximum(left, 1.3 if wide else 0.8), np.maximum(right, 1.3 if wide else 0.8); room = np.maximum(np.minimum(left, right) - 1.15, 0) if not wide else 9
    mid = np.clip((right - left) / 2 + 0.6 * sway(13, 4) + 0.08 * sway(5, 5), 1.2 - left, right - 1.2) if wide else np.clip(0.3 * sway(11, 4), -np.maximum(left - 1.1, 0), np.maximum(right - 1.1, 0)); other, deep = mid.copy(), np.zeros(n)
    if wide:
        at = r.uniform(4, 16)
        while at < s[-1] - 12:
            long = r.uniform(13, 27); q = np.clip((s - at) / long, 0, 1); hump = np.sin(np.pi * q) ** 0.8 * np.where((q > 0) & (q < 1), 1, 0); turn = r.choice([-1, 1]); off = turn * r.uniform(1.5, 2.7) * hump; other = other + off; deep = np.maximum(deep, ease(0, 0.12, q) * ease(1, 0.88, q) * r.uniform(0.5, 1)); at += long + r.uniform(5, 26)
        other = ndimage.gaussian_filter1d(other, 3); right = np.maximum(right, (other + 1.15) * (deep > 0)); left = np.maximum(left, (1.15 - other) * (deep > 0))
        over = np.maximum(left + right - 7.4, 0); left, right = left - over * (other > mid), right - over * (other <= mid)
    smooth = lambda q: ndimage.gaussian_filter1d(q, 1.6); left, right = smooth(left * free + w * plain), smooth(right * free + w * plain); mid = mid * free; other = other * free + mid * plain
    return left, right, mid, other, deep * free

def cross2(a, b): return a[0] * b[1] - a[1] * b[0]

def ways(p): t = np.gradient(ndimage.gaussian_filter1d(p[:, :2], 3, axis=0), axis=0); return t / np.maximum(np.hypot(*t.T), 1e-6)[:, None]

def bypass(land, h, main, dry):
    shut = ndimage.distance_transform_edt(dry) * 0.5
    for b in plan.BUILDINGS.values(): shut = np.minimum(shut, np.hypot(land.X - b["at"][0], land.Z - b["at"][1]) - max(b["size"]) * 0.7)
    for name, spans in BYPASS.items():
        road = np.asarray(land.tracks[name])[:, :2]; road = dense(np.c_[road, np.zeros(len(road))], 0.5)[:, :2]; s = np.arange(len(road)) * 0.5
        for a, b in spans:
            on = (road[:, 1] > a) & (road[:, 1] < b) if name in ("crown", "pass") else (road[:, 0] > a) & (road[:, 0] < b); i = np.flatnonzero(on)
            if len(i) < 24: print("side track", name, "no room"); continue
            best = None; soft = ndimage.gaussian_filter(h, 2)
            for i0 in range(i[0], i[-1] - 40, 4):
                for i1 in range(i0 + 40, min(i[-1], i0 + 110), 6):
                    p, q = road[i0], road[i1]; u = np.linspace(0, 1, 60)[:, None]; way = p + (q - p) * u; part = road[i0:i1]; gap = np.hypot(*(part - p - np.outer(np.clip((part - p) @ (q - p) / ((q - p) @ (q - p)), 0, 1), q - p)).T); far = gap.max(); side = np.sign(cross2(q - p, part[gap.argmax()] - p)); push = 0.0
                    if far < 4.4: push = 4.4 - far
                    line = way + np.array([(q - p)[1], -(q - p)[0]]) / np.hypot(*(q - p)) * side * push * np.sin(np.pi * u) ** 1.3; y = land.at(soft, line[:, 0], line[:, 1]); step = np.abs(np.diff(y)) / np.maximum(np.hypot(*np.diff(line, axis=0).T), 0.05); cost = push * 0.8 + 9 * np.maximum(step - 0.12, 0).max() * 3 + 5 * (land.at(shut, line[:, 0], line[:, 1]) < 2.5).any() + 0.02 * (i1 - i0) + 2 * np.abs(np.diff(y, 2)).max() * 6
                    if best is None or cost < best[0]: best = (cost, line, far, push, step.max())
            if best is None or best[0] > 6: print("side track", name, "left out", None if best is None else np.round(best[0], 2)); continue
            line = dense(np.c_[best[1], np.zeros(len(best[1]))], 0.25)[:, :2]; n = len(line); y = ndimage.gaussian_filter1d(land.at(ndimage.gaussian_filter(h, 1.2), line[:, 0], line[:, 1]), 5, mode="nearest"); t = ways(line); run = np.arange(n) * 0.25; end = ease(0, 3, run) * ease(0, 3, run[-1] - run); half = 1.15 + 0.22 * np.clip(wander(n, 0.25, 5, 1211), -1.4, 1.4)
            d, y, half, px, pz, tx, tz, end = land.near(np.c_[line, y - 0.07, half, line, t, end], 5); on = d < 5; u = (land.Z - pz) * tx - (land.X - px) * tz; e = np.maximum(d - half, 0); rut = 0.12 * np.exp(-(((np.abs(u) - 0.74) / 0.3) ** 2)) * np.clip(0.8 + 0.6 * land.swift(5, 1212, 2), 0.15, 1.3); tread_ = np.clip(h, y - 0.5 * e, y + 0.55 * e) - rut * (e < 0.6); m = end * on * ease(0, 1.2, main) * dry; h = h * (1 - m) + tread_ * m
            land.kind[on & (d < half) & (end > 0.4) & dry & (main > 0) & (land.swift(4, 1213, 2) > -0.9) & ((np.abs(u) > 0.4) | (land.swift(6, 1214, 2) < 0))] = KIND["road"]; land.side.append(dict(road=name, line=line[::4].round(2).tolist())); print("side track %s from (%.0f, %.0f) to (%.0f, %.0f): %.1f m inside the bend, steepest %.0f%%" % (name, *line[0], *line[-1], best[2] + best[3], best[4] * 100))
    return h

def joins(land, h, main, dry):
    for k, (young, old, at, a, b) in enumerate(JOINS):
        two = []
        for name, reach in ((young, a), (old, b)):
            p = np.asarray(land.tracks[name])[:, :2]; p = dense(np.c_[p, np.zeros(len(p))], 0.25)[:, :2]; i = int(np.hypot(p[:, 0] - at[0], p[:, 1] - at[1]).argmin()); s = np.arange(len(p)) * 0.25; up = p[np.clip(i + int(reach * 4), 0, len(p) - 1)], p[np.clip(i - int(reach * 4), 0, len(p) - 1)]
            two.append((max(up, key=lambda q: np.hypot(*(q - at))) if name == young else min(up, key=lambda q: np.hypot(*(q - two[0])))) if name == old else max(up, key=lambda q: np.hypot(*(q - at))))
        A, B, J = two[0], two[1], np.array(at, float); lift = ndimage.gaussian_filter(h, 1); y = [float(land.at(lift, [q[0]], [q[1]])[0]) for q in (J, A, B)]; M = np.linalg.solve(np.c_[np.array([J, A, B]), np.ones(3)], y); plane = M[0] * land.X + M[1] * land.Z + M[2]
        c = (J + A + B) / 3; turn = np.sign(cross2(A - J, B - J)); out = np.full(h.shape, -1e9)
        for u, v in ((J, A), (A, B), (B, J)): t = (v - u) / np.hypot(*(v - u)); out = np.maximum(out, turn * ((land.X - u[0]) * t[1] - (land.Z - u[1]) * t[0]))
        ragged = out + 0.9 * np.clip(land.swift(4.5, 1301 + k, 2), -1.4, 1.4) + 0.3 * np.clip(land.swift(1.5, 1311 + k, 2), -1.4, 1.4); m = ease(2.4, -0.2, ragged) * (np.hypot(land.X - c[0], land.Z - c[1]) < 26) * dry; free = ease(0, 1.4, main); churn = 0.07 * np.clip(land.swift(1.7, 1321 + k, 2), -1.5, 1.5) - 0.1; h = h * (1 - m * free) + (np.clip(h, plane - 0.35, plane + 0.35) * 0.35 + plane * 0.65 + churn) * m * free
        bow = (A + B) / 2 * 0.62 + J * 0.38; arcs = [curve([(*A, 0), (*bow, 0), (*B, 0)], 2), curve([(*(A * 0.75 + J * 0.25), 0), (*(bow * 0.6 + J * 0.4), 0), (*(B * 0.7 + J * 0.3), 0)], 2)]
        for q, deep in zip(arcs, (0.13, 0.08)):
            q = dense(q, 0.25)[:, :2]; t = ways(q); d, px, pz, tx, tz, run = land.near(np.c_[q, q, t, np.arange(len(q)) * 0.25], 3); h = h - deep * (d < 3) * np.exp(-(((d - 0.74) / 0.3) ** 2)) * ease(-0.2, 1.5, main + 0.6) * dry * np.clip(0.8 + 0.6 * land.swift(3.5, 1331 + k, 2), 0.1, 1.3)
        spot = land.swift(3.2, 1341 + k, 2); inner = (ragged < 0.6) & dry & (np.hypot(land.X - c[0], land.Z - c[1]) < 26); land.kind[inner & (main > 0)] = KIND["mud"]; land.kind[inner & (main > 0) & (spot > 0.55)] = KIND["road"]; land.join.append(dict(young=young, old=old, corners=[q.round(2).tolist() for q in (J, A, B)])); print("join %s with %s: corners" % (young, old), *[tuple(q.round(1).tolist()) for q in (J, A, B)])
    return h

def forks(land):
    wide = {q["name"]: q["width"] / 2 for q in plan.ROADS}; found = []; names = list(land.tracks); main = [q["name"] for q in plan.ROADS if q["name"] not in GRADE]
    for a in names:
        if a == "lane": continue
        for end in (np.asarray(land.tracks[a])[0, :2], np.asarray(land.tracks[a])[-1, :2]):
            for b in names:
                if b in (a, "lane") or not (a in main or b in main): continue
                if np.hypot(*(np.asarray(land.tracks[b])[:, :2] - end).T).min() < wide.get(b, 1) + 2.5: found.append((float(end[0]), float(end[1]), 18.0 if a in main and b in main else 9.0)); break
    return found

def settle(land, h, dry, limit=0.25, turns=90):
    if not hasattr(land, "loose"):
        wide = {q["name"]: q["width"] / 2 for q in plan.ROADS}; main = [q["name"] for q in plan.ROADS if q["name"] not in GRADE]; edge = np.full(h.shape, 99.0); body = edge.copy()
        for n, way in land.tracks.items():
            if n == "lane": continue
            e = land.near(np.c_[np.asarray(way)[:, :2], np.zeros(len(way))], 12)[0] - max(wide.get(n, 1), 1); edge = np.minimum(edge, e); body = np.minimum(body, e) if n in main else body
        at = np.zeros(h.shape); land.fork = forks(land)
        for x, z, r in land.fork: at = np.maximum(at, ease(r + 3, r, np.hypot(land.X - x, land.Z - z)))
        m = np.maximum(at * ease(6, 4.2, edge), ease(1.4, 0.4, body)); lane = np.asarray(land.tracks["lane"])[:, :2]; far = ease(4.5, 3.2, body)
        for n in ("mine", "shelf"):
            if n in land.tracks: far = far * ease(3.5, 6, land.near(np.c_[np.asarray(land.tracks[n])[:, :2], np.zeros(len(land.tracks[n]))], 7)[0])
        shy = ease(5.5, 7.5, land.near(np.c_[lane, np.zeros(len(lane))], 9)[0]) if len(lane) else np.ones(h.shape)
        for q in plan.CROSSINGS: shy = shy * ease(12, 15, np.hypot(land.X - q["at"][0], land.Z - q["at"][1]))
        for q in plan.GATES.values(): shy = shy * ease(6, 9, np.hypot(land.X - q["at"][0], land.Z - q["at"][1]))
        shy = shy * np.where((land.Z > -140) & (land.Z < -60), ease(-128.5, -131, land.Z), 1) * ease(0.5, 2, ndimage.distance_transform_edt(land.kind != KIND["cut"]) * 0.5) * ease(0.4, 1.5, ndimage.distance_transform_edt(dry) * 0.5); land.loose = m * shy; land.banks = far * shy; print("forks settled:", len(land.fork), [(round(x), round(z)) for x, z, _ in land.fork])
    pair = lambda m: [np.minimum(m[:-1], m[1:]), np.minimum(m[:, :-1], m[:, 1:])]; out = h.copy(); rounds = [(0.6, pair(land.banks))] * 50 + [(limit, pair(land.loose))] * turns
    for limit, pairs in rounds:
        for axis in (0, 1):
            fall = np.diff(out, axis=axis); move = np.sign(fall) * np.maximum(np.abs(fall) - limit, 0) * 0.33 * pairs[axis]
            if axis == 0: out[:-1] += move; out[1:] -= move
            else: out[:, :-1] += move; out[:, 1:] -= move
    return out

CULVERT = [(-65.9, -49, 4.58), (-65.7, -47.6, 4.46), (-65.2, -46.2, 4.34), (-64.6, -45, 4.22), (-64, -43.8, 4.1), (-63.2, -42.6, 3.98), (-62.7, -41.4, 3.87), (-62.8, -40.4, 3.8), (-63.6, -39, 3.74), (-64, -37.5, 3.62), (-63.6, -35.8, 3.5), (-62.4, -34.6, 3.38)]

def opened(land, h, natural):
    e, y, _ = land.near(dense(curve(CULVERT, 2), 0.25), 5); slot = ease(-42, -43, land.Z) * ease(-50, -48.5, land.Z); e = e + 0.12 * land.swift(2.5, 1701, 2) * slot; cut = y + 0.8 * np.maximum(e - 0.4 - 0.4 * slot, 0) + 1.4 * np.maximum(e - 1.1, 0) * slot; out = np.where(e < 2.5, np.maximum(np.minimum(h, cut), np.minimum(h, natural - 9 * slot)), h); out = np.where((e < 2.6) & (natural < y), np.maximum(out, y - 0.01 * e), out)
    done = mend(land, out, np.c_[land.tracks["postern"], np.zeros(len(land.tracks["postern"]))], steep=0.62, cut=True); return np.where(e < 2.5, np.maximum(done, np.minimum(out, y - 0.02)), done)

def reserved(land):
    kept = ((land.X > -115) & (land.X < -79) & (land.Z > -97) & (land.Z < -67)) | ((land.X >= -79) & (land.X < -68.5) & (land.Z > -82.5) & (land.Z < -75.5)); given = getattr(land, "planned", None); kept = kept | given if given is not None else kept
    m = ease(2, 0, ndimage.distance_transform_edt(~kept) * 0.5); wide = {q["name"]: q["width"] / 2 for q in plan.ROADS}
    for n, way in land.tracks.items(): m = m * ease(max(wide.get(n, 1), 1) + 0.8, max(wide.get(n, 1), 1) + 3, land.near(np.c_[np.asarray(way)[:, :2], np.zeros(len(way))], 9)[0])
    strip = ease(2.6, 1.7, land.near(dense(np.c_[np.array(TRENCH), np.zeros(len(TRENCH))], 0.25), 4)[0]); m = np.maximum(m, strip)
    print("planned ground left alone: %.0f of %.0f m2" % ((m * kept).sum() / 4, kept.sum() / 4)); return m

def gather(land, h):
    X, Z = land.X, land.Z; box = np.s_[int((100 + 312) * 2):int((168 + 312) * 2), int((46 + 256) * 2):int((126 + 256) * 2)]; g, x, z = h[box], X[box], Z[box]; base = ndimage.gaussian_filter(ndimage.grey_opening(g, size=(15, 15)), 2.5); lump = np.maximum(g - base, 0); lump = np.where(lump > 0.1, lump, 0); edge = ease(48, 56, x) * ease(112, 105, x) * ease(102, 110, z) * ease(166, 158, z)
    if hasattr(land, "water"): edge = edge * ease(1, 3, ndimage.distance_transform_edt(~np.isfinite(land.water)) * 0.5)[box]
    a = np.arctan2(158 - z, 112 - x) + 0.13 * land.swift(14, 1402, 2)[box]; tongue = ease(-0.05, 0.4, np.cos((a - 0.72) * 2 * np.pi / 0.3) + 0.55 * land.swift(10, 1401, 2)[box]); far = np.hypot(158 - z, 112 - x); edge = edge * ease(20, 27, far); shift = lambda dz, dx: ndimage.shift(lump, (dz * 2, dx * 2), order=1); more = np.maximum.reduce([lump, 0.92 * shift(-6.5, -4), 0.8 * shift(4, -7.5)]); size = 0.75 + 0.5 * ease(18, 48, far); lone = ease(0.5, 0.95, lump) * 0.8
    out = h.copy(); out[box] = g * (1 - edge) + (base + np.maximum(more * tongue * size, lump * lone)) * edge; print("rubble fan: %.0f %% of its area bare, before %.0f %%" % (100 * ((out[box] - base < 0.12) & (edge > 0.5)).sum() / (edge > 0.5).sum(), 100 * ((lump < 0.12) & (edge > 0.5)).sum() / (edge > 0.5).sum())); return out

def boulders(land, h, line, seed, count, side=0, clear=1.7):
    r = np.random.default_rng(seed); p = dense(np.array([(*q[:2], 0) for q in line], float), 0.25)[:, :2]; t = ways(p); out = h.copy(); soft = ndimage.gaussian_filter(h, 2); knots = r.choice(len(p), 4, replace=False)
    for k in range(count):
        big = np.clip(r.lognormal(-0.25, 0.42), 0.38, 1.75); i = int(np.clip(r.choice(knots) + r.normal(0, 9), 2, len(p) - 3)); turn = side if side else r.choice([-1, 1]); off = clear + big * 0.8 + abs(r.normal(0, 1.3)); c = p[i] + np.array([-t[i, 1], t[i, 0]]) * turn * off; y = float(land.at(soft, [c[0]], [c[1]])[0]); a = r.uniform(0, np.pi); b = big * r.uniform(0.62, 0.95)
        if np.hypot(*(dense([(*q[:2], 0) for q in plan.RAVINE], 0.5)[:, :2] - c).T).min() < 4.5 + big: continue
        j0, i0 = int((c[1] + 312) * 2), int((c[0] + 256) * 2); s = np.s_[max(j0 - 8, 0):j0 + 9, max(i0 - 8, 0):i0 + 9]; dx, dz = land.X[s] - c[0], land.Z[s] - c[1]; u, v = dx * np.cos(a) + dz * np.sin(a), dz * np.cos(a) - dx * np.sin(a); top = y + big * r.uniform(0.35, 0.75) + r.normal(0, 0.16) * u + r.normal(0, 0.16) * v; body = top - 3.2 * np.maximum(np.maximum(np.abs(u) / big, np.abs(v) / b) * big - big * 0.8, 0); keep = body > out[s]; out[s] = np.where(keep, body, out[s]); land.kind[s] = np.where(keep, KIND["boulders"], land.kind[s])
    return out

def pasture(land, h):
    X, Z = land.X, land.Z; box = np.s_[int((-2 + 312) * 2):int((150 + 312) * 2), int((-100 + 256) * 2):int((100 + 256) * 2)]; part = h[box]; x, z = X[box], Z[box]
    grain = np.sqrt(ndimage.gaussian_filter((part - ndimage.gaussian_filter(part, 1.2)) ** 2, 3)); rock = ndimage.gaussian_filter(np.maximum(land.hard[box], ease(0.05, 0.12, grain)).astype(float), 2); firm = ndimage.binary_opening(rock > 0.4, iterations=1); soft = ease(1, 7.5, ndimage.distance_transform_edt(~firm) * 0.5) if firm.any() else np.ones(part.shape)
    if hasattr(land, "water"): soft = soft * ease(1.5, 6, ndimage.distance_transform_edt(~np.isfinite(land.water)) * 0.5)[box]
    weight = np.where(firm, 0, 1) + 1e-4; calm = ndimage.gaussian_filter(part * weight, 4) / ndimage.gaussian_filter(weight, 4); r = np.random.default_rng(951); gap = 8.5
    gx, gz = np.meshgrid(np.arange(-108, 110, gap), np.arange(-10, 160, gap)); gx = gx + (np.arange(len(gx))[:, None] % 2) * gap / 2; p = np.c_[(gx + r.uniform(-2.6, 2.6, gx.shape)).ravel(), (gz + r.uniform(-2.6, 2.6, gz.shape)).ravel()]
    y = ndimage.map_coordinates(calm, [(p[:, 1] - z[0, 0]) * 2, (p[:, 0] - x[0, 0]) * 2], order=1, mode="nearest"); plane = LinearNDInterpolator(p, y)(x, z); plane = ndimage.gaussian_filter(plane, 2.6); soft = soft * (1 - ease(0.25, 0.6, ndimage.gaussian_filter(np.abs(calm - part), 6)))
    edge = ease(5, 11, z) * ease(148, 130, z) * ease(98, 84, np.abs(x)); m = soft * edge; miss = calm + np.clip(plane - calm, -0.8, 0.8); out = h.copy(); out[box] = part + (miss - part) * m; return out

def front(land, h):
    h = pasture(land, h); X, Z = land.X, land.Z; vary = land.swift(9, 171, 2); bend = land.swift(15, 172, 2)
    for k, (line, deep, bank) in enumerate([
        ([(39, 12, .3), (45, 14.6, .9), (52, 15.4, 1), (59, 13.6, .7), (64, 10, .2)], 1.1, .3)]):
        d, m, _ = land.near([(*p, 0) for p in line], 14); d = np.maximum(d + .5 * bend, 0); x, z, _ = np.asarray(line).T; order = np.argsort(x); below = Z - np.interp(X, x[order], z[order])
        h = h - deep * m * (1 + .2 * vary) * (1 - ease(0.5, 5, d)) + bank * m * (1 - ease(1, 5, np.abs(d - 6.5))) * ease(0, 3, below)
    for line, step in [([(-38, 45, 0), (-31, 47.6, .9), (-22, 49.4, 1), (-15, 48.6, 0)], .85), ([(-37, 35, 0), (-30, 36.6, .9), (-22, 36, .8), (-16, 34.6, 0)], .65), ([(12, 51, 0), (20, 49.6, .5), (29, 50.4, 1), (38, 47.4, .9), (44, 43.4, 0)], .9), ([(20, 32, 0), (26, 33.6, .7), (33, 30.4, 0)], .6)]:
        x, z, m = np.asarray(line, float).T; low = Z - np.interp(X, x, z) - .9 * bend; m = ease(0, 1, np.interp(X, x, m, 0, 0)); h = h + step * m * np.where(low < 0, ease(-9, 0, low), 1 - ease(-0.4, 3.8, low))
    for x, z, a, b, turn, deep in [(50, 28, 11, 6.5, -.2, .85), (-9, 20, 6.5, 4.6, .2, .7)]:
        u, v = X - x, Z - z; r = np.hypot((u * np.cos(turn) + v * np.sin(turn)) / a, (v * np.cos(turn) - u * np.sin(turn)) / b) + .12 * vary; h = h - deep * (1 - ease(.45, 1.1, r))
    return h

def plots(land, h, natural, slope, uneven):
    broad = ndimage.gaussian_filter(natural, 6)
    for i, b in enumerate(plan.BUILDINGS.values()):
        c, s = np.cos(b["turn"]), np.sin(b["turn"]); dx, dz = land.X - b["at"][0], land.Z - b["at"][1]; u, v = dx * c - dz * s, dx * s + dz * c; p, q = b["size"][0] / 2, b["size"][1] / 2
        e = np.hypot(np.maximum(np.abs(u) - p, 0), np.maximum(np.abs(v) - q, 0)); near = e < 45; bend = np.clip(land.swift(4, 95 + i, 2), -1.5, 1.5); wide = np.clip(land.swift(9, 850 + i, 2), -1.4, 1.4)
        round_ = (np.hypot((u + 1.1 * wide) / (p + 1.2), (v - 0.9 * bend) / (q + 1.6)) - 1) * (q + 1.6) + 0.7 * bend; a = np.maximum(np.minimum(e - 0.35, round_), 0)
        tilt = np.clip(broad - b["level"], -1.2, 1.2); bed = b["level"] + (0.3 * tilt + 0.1 * np.clip(land.swift(2.4, 830 + i, 2), -1.5, 1.5) + 0.12 * wide) * ease(0.2, 2.6, e)
        soft = 0.6 + 0.5 * np.clip(0.6 * bend + 0.6 * wide, -0.9, 1.2); h = np.where(near, lay(h, bed, a, slope * np.clip(0.85 + 0.35 * wide, 0.45, 1.3), soft + 0.2 * uneven, 0.75 * soft), h); land.hard = np.where(e < 1.2, 0, land.hard)
    return h

def mill(land, h, ground):
    b = plan.BUILDINGS[2]; c, s = np.cos(b["turn"]), np.sin(b["turn"]); X, Z = land.X - b["at"][0], land.Z - b["at"][1]; u, v = X * c - Z * s, X * s + Z * c; p, q = 4.8, 3.8
    d = np.hypot(np.maximum(np.maximum(-p - u, u - p), 0), np.maximum(-q - v, 0)); rim = 0.12 * np.clip(land.swift(2.6, 991, 2), -1, 1)
    west = np.interp(v, [-q, q], [0.62, 0.68]); back = np.interp(u, [-p, -2.2, -0.3, p], [0.62, 0.52, -1.1, -1.6]); top = np.where(u < -p, np.where(v < -q, 0.62, west), back)
    foot = 1.15 + 1.6 * rim; steep = 2.1 + 3.5 * rim; toe = 0.35 * np.clip(land.swift(1.8, 993, 2), 0, 1.2) * ease(1.1, 0.2, np.abs(d - foot)) * ease(-1.5, -3, u)
    bank = top - 0.04 * np.minimum(d, 0.5) - 0.2 * ease(0.35, 0.75, d) + toe * 0.5 + np.maximum(steep, 1.5) * np.maximum(d - foot, 0); bank = np.minimum(ground, np.where(d > 0.4, np.maximum(bank, np.minimum(ground - 1.8, 0.85)), bank))
    yard = np.minimum(ground, b["level"] + 1.6 * np.maximum(-5.1 - u, 0) + 0.3 * np.maximum(v - 6, 0) * (u < -5.1))
    bank_on = ((u < -p + 0.15) & (v < q) | (v < -q + 0.15) & (u < p)) & (d < 12); yard_on = (v >= q) & (u < -5.1) & (u > -14)
    h = np.where(bank_on, bank, h); m = ease(11, 7.5, v) * ease(-14, -11, u); return np.where(yard_on, h * (1 - m) + yard * m, h)

def shape(land):
    land.h = gather(land, land.h.astype(float)).astype(np.float32); land.side, land.join, land.roads = [], [], {}; rain = getattr(land, "water", None); land.h, land.hard, land.kind = places12.hide(land.h.astype(float), land.hard, land.kind, np.ones(land.h.shape, bool) if rain is None else ~np.isfinite(rain)); start = land.h.astype(float); h = features(land, start.copy()); soft = land.swift(9, 3)
    line = dense([(x, z, y, 2.2) for x, z, y in curve(plan.DITCH)], 0.25); floor = stairs(line[:, 2] * 0.45, 9) / 0.45; line[:, 2] = 0.35 * line[:, 2] + 0.65 * ndimage.gaussian_filter1d(floor, 1.2)
    before = h.copy(); d, y, w = land.near(line, 24); w = w * (1 + 0.16 * land.swift(5, 8)); trench = y + np.maximum(d - w, 0) * np.maximum(2.3 + 0.9 * land.swift(6, 12), 1.2); cut = trench < h; h = np.where(cut, trench, h)
    land.hard = np.where(cut & (d < 12), 1, land.hard); land.kind[cut & (d < 9)] = KIND["cut"]; ditch = before - h > 0.5
    about = frontier(); h = np.where(d < w + 0.4, h, ledge(land, h, about, np.where(d < 24, y, -99))); wet = ditch.copy()
    water = getattr(land, "water", None)
    if water is not None: wet |= ndimage.binary_dilation(np.isfinite(water), iterations=2)
    else:
        for s in plan.STREAMS:
            d, _, w = land.near(curve(s), 12); wet |= d < w + 0.9
    dry = np.ones(h.shape, bool) if water is None else ~np.isfinite(water)
    d, _, w = land.near(curve(plan.RAVINE), 14); wet |= d < w * 0.8
    free = ndimage.distance_transform_edt(~wet) * 0.5; natural = h.copy(); slope = np.clip(np.hypot(*np.gradient(ndimage.gaussian_filter(h, 5), 0.5)), 0, 2.2); uneven = land.swift(24, 81, 2)
    lanes = [r for r in EXTRA if r["name"] not in [q["name"] for q in plan.ROADS]]; wide = [r for r in plan.ROADS if r["name"] not in GRADE]; narrow = [r for r in plan.ROADS if r["name"] in GRADE]
    def path(road, h, seed):
        true = track(land, h, road, seed, main); land.tracks[road["name"]] = true[::4, :2].copy(); d, y, w, *more = land.near(true, 40); e = np.maximum(d - w, 0); on = d < 40; held = road["name"] in HOLD; out = lay(h, y + 0.05 * np.minimum(d / np.maximum(w, 0.3), 1) ** 2, e, np.minimum(slope, 1.2) if held else slope, (4.5 if held else more[0] if more else 1.25) + 0.4 * uneven, 3.2 if held else 0.6, None if held else 2.6 if road["name"] == "sheep" else 0.9)
        if held: allow[e < 3.5] = True
        land.kind[(d < w) & on & dry & (main > 0) & (more[1] > 0.3 if more else True)] = KIND["road"]; land.hard = np.where(d < w + 0.3, land.hard * 0.3, land.hard); m = ease(0, 1.4, main); return np.where(on, out * m + h * (1 - m), h)
    allow = np.zeros(h.shape, bool); land.tracks, made = {}, []
    beds, num, den, main = [], np.zeros(h.shape), np.zeros(h.shape), np.full(h.shape, 1e3)
    for i, road in enumerate(wide):
        p = dense(curve(road["points"]), 0.25); n = len(p); worn = road["width"] < 3; w = np.maximum(road["width"] / 2 * (1 + (0.2 if worn else 0.09) * np.clip(wander(n, 0.25, 5 if worn else 14, 300 + i), -1.6, 1.6)), 0.85); gate = np.min([np.hypot(p[:, 0] - g["at"][0], p[:, 1] - g["at"][1]) for g in plan.GATES.values()], 0)
        if road["name"] == "crown": w = np.maximum(w, PATCH["half"] * np.sqrt(np.clip(ease(PATCH["from"] - 0.8, PATCH["from"] + 1.2, p[:, 1]) * ease(PATCH["to"] + 1.2, PATCH["to"] - 1.2, p[:, 1]), 0, 1)) + 0.25 * np.clip(wander(n, 0.25, 3, 971), -1, 1) * (np.abs(p[:, 1] - 36) < 4))
        if worn:
            t = np.gradient(p[:, :2], axis=0); t /= np.maximum(np.hypot(*t.T), 1e-6)[:, None]; side = 0.55 * wander(n, 0.25, 12, 380 + i) * ease(3, 12, gate); p[:, 0] -= t[:, 1] * side; p[:, 1] += t[:, 0] * side
        ground = ndimage.gaussian_filter1d(land.at(natural, p[:, 0], p[:, 1]), 16); miss = p[:, 2] - ground; y = p[:, 2] - miss * np.exp(-((miss / 0.9) ** 4)) * ease(6, 20, gate); y = ndimage.gaussian_filter1d(y, 8) - 0.12 * np.clip(wander(n, 0.25, 16, 320 + i), 0, 1.5) * ease(3, 9, gate) * (0.35 if road["name"] == "crown" else 1)
        if road["name"] == "crown": held = p[:, 2] + (y - ndimage.gaussian_filter1d(p[:, 2] - miss * np.exp(-((miss / 0.9) ** 4)) * ease(6, 20, gate), 8)); held = ndimage.gaussian_filter1d(held, 5); y = 0.5 * envelope(held.copy(), 0.036, 1) + 0.5 * envelope(held.copy(), 0.036, -1)
        off = ndimage.gaussian_filter1d(y - land.at(natural, p[:, 0], p[:, 1]), 6); sunk = (0.38 + 0.2 * np.clip(wander(n, 0.25, 9, 370 + i), -1.4, 1.6)) * ease(2.5, 9, gate) if worn else np.zeros(n); s = np.arange(n) * 0.25
        for end, away in ((0, s), (n - 1, s[-1] - s)):
            for line, tops, half in made:
                r = np.hypot(line[:, 0] - p[end, 0], line[:, 1] - p[end, 1]); j = int(r.argmin())
                if r[j] < half + 2: y = y + (tops[j] - y[end]) * (1 - ease(half, half + 12, away)); sunk = sunk * ease(half, half + 7, away)
        off = ndimage.gaussian_filter1d(y - land.at(natural, p[:, 0], p[:, 1]), 6)
        land.tracks[road['name']] = p[::4, :2].copy(); made.append((p[:, :2], y - sunk, road["width"] / 2)); cross = np.min([np.hypot(p[:, 0] - c["at"][0], p[:, 1] - c["at"][1]) for c in plan.CROSSINGS], 0); plain = np.maximum.reduce([ease(16, 6, gate), ease(19, 10, cross), ease(PATCH["from"] - 6, PATCH["from"], p[:, 1]) * ease(PATCH["to"] + 6, PATCH["to"], p[:, 1]) * (road["name"] == "crown")]); left, right, mid, other, deep = carts(p, w, plain, 1101 + 31 * i, not worn); t = ways(p); land.roads[road["name"]] = np.c_[p[:, :2], left, right, mid, other, deep][::2].round(3).tolist()
        d, y, left, off, right, px, pz, tx, tz, mid, other, deep = land.near(np.c_[p[:, :2], y - sunk, left, off, right, p[:, :2], t, mid, other, deep], 60); u = (land.Z - pz) * tx - (land.X - px) * tz; w = np.where(u < 0, left, right); on = d < 60; e = np.where(on, np.maximum(d - w, 0), 1e3); k = np.where(on, 1 / (e + 0.25) ** 2, 0); num += k * off; den += k; main = np.minimum(main, e); beds.append((d, y, w, e, worn, road["width"] > 2.3, u, mid, other, deep))
    arch = np.zeros(h.shape)
    for c in plan.CROSSINGS:
        if c["what"].startswith("stone bridge"): arch = np.maximum(arch, ease(*((8.2, 7.2) if "ditch" in c["what"] else (11, 8)), np.hypot(land.X - c["at"][0], land.Z - c["at"][1])))
    gates = np.min([np.hypot(land.X - g["at"][0], land.Z - g["at"][1]) for g in plan.GATES.values()], 0); top = np.where(den > 0, num / np.maximum(den, 1e-12), 0); arch = arch * ease(0.7, 1.3, top)
    miss = np.where(den > 0, num / np.maximum(den, 1e-12), 0); span = (3.5 + 4.2 * np.abs(miss)) * (1 + 0.3 * uneven); lift = miss * (1 - ease(0, 1, main / np.maximum(span, 2))); m = ease(0, 5, main); lift = lift * (1 - m) + ndimage.gaussian_filter(ndimage.gaussian_filter(lift, 7), 7) * m; h = h + lift * (1 - arch)
    crown, Z_ = [q["name"] for q in wide].index("crown"), land.Z
    for i, (d, y, w, e, worn, wheels, u, mid, other, deep) in list(enumerate(beds))[::-1]:
        lead = ease(PATCH["ruts"][0] - 5, PATCH["ruts"][0], Z_) * ease(PATCH["ruts"][1] + 8, PATCH["ruts"][1], Z_) * (i == crown); worn_ = np.clip(0.75 + 0.75 * land.swift(8, 340 + i, 2), 0.15, 1.5); press = lambda c, wide_: np.exp(-(((np.abs(u - c) - 0.76) / wide_) ** 2)); rut = np.maximum(0.15 * press(mid, 0.33) * worn_, 0.13 * deep * press(other, 0.31) * np.clip(0.8 + 0.7 * land.swift(6, 350 + i, 2), 0.1, 1.4)); rut = np.maximum(rut, 0.16 * lead * press(mid, 0.36) * np.clip(1 + 0.2 * land.swift(5, 972, 2), 0.7, 1.3)); bed = y + 0.07 * (1 - np.minimum(d / np.maximum(w, 1), 1) ** 2) - rut + 0.035 * np.clip(land.swift(2.4, 380 + i, 2), -1.5, 1.5)
        if worn: bed = y + (0.09 * np.exp(-(((u - mid) / 0.4) ** 2)) - 0.1 * worn_ * press(mid, 0.31) if wheels else 0.12 * np.minimum(d / np.maximum(w, 0.3), 1) ** 2)
        m = 1 - ease(0, 0.9, e); m = np.where(main < e - 1e-6, 0, m) * (1 - arch); h = h * (1 - m) + bed * m; own = (main >= e - 1e-6) & (e < 40) & (arch < 0.02); h = np.where(own, lay(h, bed, e, slope, np.maximum((0.85 if worn else 0.36) + 0.25 * uneven, 0.16), np.maximum(0.24 + 0.12 * uneven, 0.12)), h); above = natural - y > 0.12
        h = h - np.where(above, 0.3 * np.exp(-(((e - 0.55) / 0.4) ** 2)) * np.clip(0.75 + 0.7 * land.swift(12, 360 + i, 2), 0, 1) * (main > 0) * (not worn), 0)
        lip = 0.24 * np.clip(0.55 + 0.8 * land.swift(8, 370 + i, 2), 0, 1.7) * ease(0.1, 0.65, e) * np.exp(-((e / 2.6) ** 2)) * ease(4, 9, gates) * ease(0.1, 0.65, main) * ease(0.3, 0, arch) * (e < 12); h = h + lip
        land.hard = np.where(d < w + 0.4, land.hard * 0.15, land.hard); land.kind[(d < w) & dry & (arch < 0.5)] = KIND["road"]
        if worn and wheels: land.kind[(np.abs(u - mid) < 0.35) & (d < 3) & dry & (main > 0)] = KIND["turf"]
    h = joins(land, bypass(land, h, main, dry), main, dry)
    if lanes: before = h; h = path(lanes[0], h, 200); h = siege(land, brow(land, h, before, main), main); allow |= h > before + 0.02
    shut = ~dry
    for b in plan.BUILDINGS.values(): shut = shut | (np.maximum(np.abs(land.X - b["at"][0]), np.abs(land.Z - b["at"][1])) < max(b["size"]) / 2 + 2)
    for i, road in enumerate(narrow + lanes[1:]):
        if road["name"] in KNOTS: road = dict(road, line=route(land, h, road, shut))
        h = path(road, h, 400 + i * 7)
    h = sheer(land, scarp(land, ditches(land, forework(land, h, about, main), about))); held = boulders(land, boulders(land, blocks(land, rubble(land, h)), BLOCKS, 1501, 26), RUBBLE, 1502, 20, clear=1.3); allow |= (np.abs(held - h) > 0.02) | (land.near(dense(BLOCKS, 0.25), 6)[0] < 5); h = held
    h = mill(land, plots(land, h, natural, slope, uneven), h)
    before = h; h = np.where(dry, landing(land, h), h); allow |= h > before + 0.02; brim = shore(land, dry)
    for road in [r for r in narrow + lanes[1:] for _ in range(3)]:
        fixed = mend(land, h, np.c_[land.tracks[road["name"]], np.zeros(len(land.tracks[road["name"]]))], **(dict(steep=0.28, cut=True, half=1.1) if road["name"] == "mine" else dict(steep=0.56, cut=True) if road["name"] == "cragstream" else dict(steep=0.58))); fixed = np.maximum(fixed, np.minimum(h, brim)); allow |= fixed - h > 0.02; h = np.where(dry, fixed, h)
    fixed = mend(land, h, np.array(BLOCKS) * [1, 1, 0], 0.68); allow |= fixed - h > 0.02; h = np.where(dry, fixed, h)
    allow = ndimage.binary_dilation(allow, iterations=2); land.h = np.where((h > natural) & ~allow, np.minimum(h, natural + free * 0.9), h); land.h = np.where(dry, land.h, np.minimum(land.h, start)).astype(np.float32)
    if "cragstream" in land.tracks:
        way = np.c_[land.tracks["cragstream"], np.zeros(len(land.tracks["cragstream"]))]
        for _ in range(4): land.h = np.where(dry, np.maximum(mend(land, land.h.astype(float), way, steep=0.56, cut=True), np.minimum(land.h, brim)), land.h).astype(np.float32)
    if "mine" in land.tracks:
        way = np.c_[land.tracks["mine"], np.zeros(len(land.tracks["mine"]))]
        for _ in range(3): land.h = np.where(dry, np.maximum(mend(land, land.h.astype(float), way, steep=0.27, cut=True, half=1.2), np.minimum(land.h, brim - 0.05)), land.h).astype(np.float32)
    if "lane" in land.tracks:
        d = land.near(np.c_[land.tracks["lane"], np.zeros(len(land.tracks["lane"]))], 3)[0]; low = ((land.X > -22) & (land.X < -16) & (land.Z > 50)) | ((land.X > -20) & (land.X < -15) & (land.Z < 40)); land.kind[(d < 1) & low] = KIND["mud"]
        land.kind[(np.hypot(land.X + 21, land.Z - 59.5) < 13) & (land.h < -0.9) & (d > 2)] = KIND["bog"]
    land.h = ford(land, land.h.astype(float)).astype(np.float32)
    land.h = np.where(dry, meadow(land, sill(land, brace(land, tread(land, tread(land, tread(land, land.h.astype(float), dry), dry, "screepass"), dry), dry), dry), dry, main, os.environ.get("MASKS")), land.h).astype(np.float32); spring = reserved(land); land.h = (land.h * (1 - spring) + start * spring).astype(np.float32); plain = land.h.astype(float); last = lambda g: np.where(dry, drains(land, settle(land, opened(land, seat(land, np.where(dry, footing(land, g, np.maximum(natural, start)), g)), natural), dry)), g).astype(np.float32); base = os.environ.get("FORM_BASE", "."); given = land.hard.copy(); land.h = last(plain); land.h, land.hard, _ = dam13.late(land, land.h, dry, base, base + "/land", mend); land.h = land.h.astype(np.float32); bare(land, land.h.astype(float), dry, main); heights = os.environ.get("GRADE", os.environ.get("FORM_ROOT", "") + "/gate-road-heights.json")
    if os.environ.get("MASKS"): json.dump(dict(about="roads: x, z, left, right, middle of the main ruts, middle of the second ruts, strength of the second ruts; every 0.5 m, metres, right is the side of (-tz, tx)", roads=land.roads, side=land.side, joins=land.join), open(os.environ["MASKS"] + "/roads.json", "w"))
    if heights and os.path.exists(heights) and os.environ.get("MASKS"): level = last(np.where(dry, grade(land, plain, heights), plain)); hard, land.hard = land.hard, given; level = dam13.late(land, level, dry, base, base + "/land", mend)[0]; land.hard = hard; level.astype("<f4").tofile(os.environ["MASKS"] + "/inner-grade.f32")

if __name__ == "__main__":
    source, out = sys.argv[1], sys.argv[2]; os.makedirs(out, exist_ok=True); land = Land(source)
    try: import river; river.river(land)
    except ImportError: pass
    shape(land)
    land.h.astype("<f4").tofile(out + "/inner.f32"); (np.clip(land.hard, 0, 1) * 255).astype("u1").tofile(out + "/inner-hard.u8"); land.kind.tofile(out + "/inner-kind.u8")
    for n in ("middle.f32", "far.f32"): np.fromfile(f"{source}/{n}", "<f4").tofile(f"{out}/{n}")
    print("shaped", land.h.min(), land.h.max())

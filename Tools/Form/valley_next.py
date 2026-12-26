import json, os, sys
import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree
import plan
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

GRADE = dict(sheep=0.18, mine=0.25, gully=0.32, lane=0.2, shelf=0.2, postern=0.6, water=0.6, ridge=0.6, shoulder=0.6, scree=0.6, screepass=0.5, crags=0.6, cragstream=0.6)
RIDGE = [(-130.8, -48.0, 43.5), (-131.8, -49.6, 44.3), (-132.7, -51.4, 45.4), (-133.3, -53.5, 45.8), (-133.8, -56.0, 46.0), (-134.7, -58.8, 47.0), (-135.7, -61.0, 48.0), (-137.0, -63.2, 48.5), (-137.9, -65.7, 49.0), (-137.6, -68.7, 48.9), (-137.0, -71.8, 48.7), (-136.2, -74.8, 48.5), (-135.0, -77.8, 48.6), (-133.9, -80.7, 49.0), (-133.1, -83.7, 48.7), (-132.4, -86.8, 47.8), (-131.4, -90.0, 47.6)]
PINS = dict(ridge=RIDGE, postern=[(*plan.GATES[3]["at"], plan.GATES[3]["sill"])], water=[(*plan.GATES[5]["at"], plan.GATES[5]["sill"])])
EXTRA = [
    dict(name="lane", width=2.3, points=[(20, 56, 0), (20.4, 47, 0), (18, 38, 0), (16.2, 29, 0), (17.8, 21, 0), (16, 13, 0)]),
    dict(name="mine", width=2.2, points=[(-30, 74, 0), (-54, 76, 0), (-66, 78, 0), (-84, 70, 0), (-96, 67, 0), (-102, 57, 0), (-101, 52, 0), (-98.5, 48, 0), (-103, 42, 0), (-106, 33, 0), (-106, 22, 0), (-101, 10, 0)]),
    dict(name="shelf", width=2.0, points=[(94, 34, 0), (92, 50, 0), (88, 60, 0), (85.7, 64.7, 0), (82.9, 69.1, 0), (79.8, 73.1, 0), (76.1, 76.9, 0), (72.3, 80.5, 0), (68.4, 84.1, 0), (64.6, 87.5, 0), (58.4, 93.2, 0), (48, 102, 0), (30, 122, 0), (14, 130, 0)]),
]

HOLD = dict(
    postern=[(-84, -34, 16.0), (-76, -31, 13.6), (-71, -38, 10.0), (-66, -45, 6.6), (-62, -39, 3.8), (-59.6, -37, 5.0), (-58.8, -31, 7.4), (-58.4, -25.6, 9.0), (-56.9, -23.4, 9.7), (-55.4, -25, 10.4), (-55.2, -28.5, 11.2), (-55.2, -33, 12.5), (-51.7, -33, 12.6)],
    water=[r["points"] for r in plan.ROADS if r["name"] == "water"][0])
HOLD["water"] = [(51.9, -34.6, 11.0), (55.6, -34.4, 10.8), (57.4, -40, 8.75), (59.3, -42.8, 7.2), (60.1, -43.6, 7.15), (61, -42.8, 7.1), (62.6, -39.8, 5.2), (63.6, -35, 2.6), (65.8, -29, 0.4), (71, -31, -1.2), (76, -34, -1.6)]
KNOTS = dict(sheep=[(-80, 12), (-84, -34), (-78, -88)], ridge=[(-128, -28)], shoulder=[], scree=[(-104, -118)], screepass=[], crags=[(85.4, -29)], cragstream=[(89.6, -98)])
MOVES = [(1, 0), (2, 1), (1, 1), (1, 2), (0, 1), (-1, 2), (-1, 1), (-2, 1), (-1, 0), (-2, -1), (-1, -1), (-1, -2), (0, -1), (1, -2), (1, -1), (2, -1)]

def leg(land, soft, points, a, b, g, wet, cell=2.0, room=20):
    from scipy import sparse
    from scipy.sparse.csgraph import dijkstra
    q = np.asarray(points, float)[:, :2]; low, high = np.maximum(np.minimum(q.min(0), np.minimum(a, b)) - room, (-255, -311)), np.minimum(np.maximum(q.max(0), np.maximum(a, b)) + room, (255, 263)); nx, nz = np.ceil((high - low) / cell).astype(int) + 1
    X, Z = np.meshgrid(low[0] + np.arange(nx) * cell, low[1] + np.arange(nz) * cell); y = land.at(soft, X.ravel(), Z.ravel()); gx, gz = np.gradient(y.reshape(nz, nx), cell)[::-1]; bad = land.at(wet.astype(float), X.ravel(), Z.ravel()) > 0.3
    off = cKDTree(dense(points, 0.5)[:, :2]).query(np.c_[X.ravel(), Z.ravel()], workers=4)[0]; toll = (1 + (off / 9) ** 2) * (1 + 0.35 * np.hypot(gx, gz).ravel()) * np.where(bad, 9, 1); near = lambda p: int(np.argmin((X.ravel() - p[0]) ** 2 + (Z.ravel() - p[1]) ** 2)); I, J = np.meshgrid(np.arange(nx), np.arange(nz)); n = nx * nz; rows, cols, cost = [], [], []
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
        w = leg(land, soft, road["points"], a, b, g, wet); w = dense(np.c_[w, np.zeros(len(w))], 0.5); w = np.c_[ndimage.gaussian_filter1d(w[:, :2], 2.6, axis=0, mode="nearest"), w[:, 2]]; w[0, :2], w[-1, :2] = a, b; out.append(w if not out else w[1:])
    way = np.vstack(out)
    if road["name"] == "ridge":
        near = lambda q: int(np.argmin(np.hypot(way[:, 0] - q[0], way[:, 1] - q[1]))); mid = dense(curve([(*q[:2], 0) for q in RIDGE], 2), 0.5); way = dense(np.vstack([way[:max(near(RIDGE[0]) - 7, 1)], mid, way[near(RIDGE[-1]) + 7:]]), 0.5)
    return way

def track_line(road): return dense(road["line"], 1)[:, :2] if "line" in road else dense(curve(HOLD.get(road["name"], road["points"]), 2), 1)[:, :2]

def track(land, h, road, seed, main=None):
    held = road["name"] in HOLD; p = dense(road["line"], 0.25) if "line" in road else dense(curve(HOLD.get(road["name"], road["points"]), 2), 0.25); n, g = len(p), GRADE[road["name"]]; s = np.arange(n) * 0.25
    if held: p[:, 2] = ndimage.gaussian_filter1d(p[:, 2], 2)
    ground = ndimage.gaussian_filter1d(land.at(ndimage.gaussian_filter(h, 1.5), p[:, 0], p[:, 1]), 5)
    y = 0.92 * envelope(ground.copy(), g * 0.25, 1) + 0.08 * envelope(ground.copy(), g * 0.25, -1)
    if road["name"] == "lane": y -= 1.45 * ease(0, 7, s) * ease(0, 6, s[-1] - s) * (1 + 0.1 * wander(n, 0.25, 9, seed + 5)) * ease(0.8, 5, land.at(main, p[:, 0], p[:, 1]))
    if held:
        join = np.minimum(ease(0, 7, s), ease(0, 5, s[-1] - s) if road["name"] == "water" else 1); y = p[:, 2] * join + y * (1 - join)
    ends = [(p[0, 0], p[0, 1], ground[0]), (p[-1, 0], p[-1, 1], ground[-1])] if road["name"] not in ("lane", "sheep", "gully", "postern", "water") else []
    for x, z, v in ends + PINS.get(road["name"], []):
        far = np.abs(s - s[np.argmin(np.hypot(p[:, 0] - x, p[:, 1] - z))]); y = np.clip(y, v - g * far, v + g * far)
    y = ndimage.gaussian_filter1d(y, 2 if held else 3); pitch = np.abs(np.gradient(y, 0.25)); m = ease(0.3, 0.42, ndimage.gaussian_filter1d(pitch, 6))
    y = y * (1 - m) + stairs(y, seed) * m
    w = np.maximum(road["width"] / 2 * (1 + 0.2 * np.clip(wander(n, 0.25, 7, seed + 1), -1.5, 1.5)), 0.8); side = 0.25 * wander(n, 0.25, 11, seed + 2)
    if road["name"] == "ridge": thin = ease(3, 1, np.min([np.hypot(p[:, 0] - q[0], p[:, 1] - q[1]) for q in RIDGE], 0)); w = w * (1 - thin) + 0.45 * thin; side = side * (1 - thin)
    t = np.gradient(p[:, :2], axis=0); t /= np.maximum(np.hypot(*t.T), 1e-6)[:, None]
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
    d, _, _ = land.near([(-24.5, 42, 0), (-22.6, 52, 0), (-22, 62, 0), (-19, 74.5, 0)], 3); h = h - (0.55 + 0.2 * land.swift(5, 74, 2)) * (1 - ease(0.25, 1.15, d))
    h = threshold(land, high_bank(land, front(land, h)))
    r = np.hypot(X + 95, Z - 55); a = np.abs(np.arctan2(Z - 55, X + 95) - 0.12); y0 = float(land.at(h, [-95], [55])[0]); cone = y0 - 0.13 * r + 0.25 * land.swift(5, 75, 2)
    raise_ = np.clip(cone - h, 0, 2.2) * ease(26, 17, r) * ease(1.15, 0.7, a) * ease(0, 5, r); water = getattr(land, "water", None)
    if water is not None: raise_ = raise_ * ease(1.5, 7, ndimage.distance_transform_edt(~np.isfinite(water)) * 0.5)
    return h + raise_

STRIP = [(88, 60), (85.7, 64.7), (82.9, 69.1), (79.8, 73.1), (76.1, 76.9), (72.3, 80.5), (68.4, 84.1), (64.6, 87.5)]
BANK = dict(foot=1.3, rise=3.75, wide=2.8, lead=[(89.8, 56.2)])
RUBBLE = [(-46, -104), (-42, -107), (-36, -102)]
BLOCKS = [(-60, -93, 10.8), (-57.6, -90.4, 12.6), (-55, -87.4, 14.7), (-52, -80, 18.7)]

ROUND4 = dict(east=[[22, 9.5, 4.7], [30, 10.5, 5.0], [36, 10.8, 4.8], [41, 12, 4.4]], east_lip=dict(y=8.4, x=[32.5, 40]), scarp=dict(line=[(-5.6, 8.9), (-6.6, 6.6), (-7.4, 5.0), (-8.8, 3.7), (-10.2, 2.6), (-12, 1.8), (-14.4, 1.7), (-17, 1.6), (-19.6, 1.8)], lip=8.4, toe=5.1), ledge_gap=[28, 38], floor=12.0, clear=3.0, tooth_top=14.5,
              tooth=[(43.5, -45.2), (45, -46.6), (49, -46.4), (51, -44.0), (48.5, -42.4), (45, -43)], shelf=dict(x=[-37.5, -21.5], z=[-5, 5.5], y=[10.0, 11.0]))

def frontier():
    about = numbers()
    next(q for q in about["ditches"] if q["name"] == "east").update(line=ROUND4["east"], lip=ROUND4["east_lip"]); about["north_ledge"]["gap"] = ROUND4["ledge_gap"]; return about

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

def bare(land, h, dry, main):
    steep = ndimage.binary_dilation(np.hypot(*np.gradient(h, 0.5)) > 2.2); tall = ndimage.maximum_filter(h, 5) - ndimage.minimum_filter(h, 5) > 2; face = steep & tall & dry & (main > 0.5) & ~np.isin(land.kind, [KIND["cut"], KIND["road"]])
    lab, n = ndimage.label(face, np.ones((3, 3))); keep = np.r_[False, ndimage.sum(face, lab, range(1, n + 1)) >= 6]; land.kind[keep[lab]] = KIND["cliff"]; land.hard = np.where(keep[lab], np.maximum(land.hard, 0.9), land.hard)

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

def scarp(land, h):
    one = ROUND4["scarp"]; p = dense(curve([(*q, 0) for q in one["line"]], 2), 0.25)[:, :2]; n = len(p); t = np.gradient(p, axis=0); t /= np.hypot(*t.T)[:, None]; d, tx, tz, px, pz, bend = land.near(np.c_[p, t, p, 0.3 * wander(n, 0.25, 3, 871)], 9)
    q = -((land.Z - pz) * tx - (land.X - px) * tz) + bend; along = np.abs((land.X - px) * tx + (land.Z - pz) * tz); on = d < 9; m = ease(1.6, 0.4, along) * on; lip = one["lip"] + 0.15 * np.clip(land.swift(3, 872, 2), -1.5, 1.5); face = 2.75 + 0.4 * np.clip(land.swift(2.4, 873, 2), -1, 1)
    up = np.maximum(lip - h, 0) * ease(-3.5, -1.5, q) * (q <= 0) * m; h = h + up; T = np.maximum(lip - face * np.maximum(q, 0), one["toe"] + 0.12 * np.clip(land.swift(3, 874, 2), -1.5, 1.5)); cut = on & (q > 0) & (T < h)
    for w in plan.TOWERS.values(): cut &= np.hypot(land.X - w["at"][0], land.Z - w["at"][1]) > w["radius"] + 1.3
    land.hard = np.where(cut & (m > 0.5), 1, land.hard); return np.where(cut, h * (1 - m) + T * m, h)

def forework(land, h, about, main):
    for i, name in enumerate(("palisade", "palisade_east")):
        p = dense([(*q, 0) for q in about["forework"][name]], 0.25); s = np.arange(len(p)) * 0.25; tall = about["forework"].get("bank", 1.1) * (1 + 0.1 * np.clip(wander(len(p), 0.25, 5, 740 + i), -1.5, 1.5)) * ease(-0.8, 1.2, s) * ease(-0.8, 1.2, s[-1] - s); d, tall, _ = land.near(np.c_[p[:, :2], tall], 5); h = h + tall * (1 - ease(0.55, 2.4, d)) * ease(0.1, 1.6, main)
    return h

def ledge(land, h, about, floor):
    one = about["north_ledge"]; wall = plan.WALLS[3]; base = np.array([q for q in plan.WALLS[3]["line"]], float); d, tx, tz, px, pz = land.near(np.c_[dense([(*q, 0) for q in base], 0.25)[:, :2], np.tile([1.0, 0.0], (len(dense([(*q, 0) for q in base], 0.25)), 1)), dense([(*q, 0) for q in base], 0.25)[:, :2]], 26); wide = np.mean(one["width"]) + (one["width"][1] - one["width"][0]) / 2 * np.clip(land.swift(5, 751, 2), -1, 1); e = d - wall["thick"] / 2 - 0.4 - wide
    for q in plan.TOWERS.values(): e = np.minimum(e, np.hypot(land.X - q["at"][0], land.Z - q["at"][1]) - q["radius"] * (1.42 if q["shape"] == "square" else 1) - 1.4)
    gate = one["keep"][0]; e = np.minimum(e, np.maximum(np.abs(land.X - gate[0]) - gate[2] - 0.4, 0)); slump = one["keep"][1]; soft = np.exp(-(((land.X - slump[0]) / slump[2]) ** 2)); e = np.maximum(e, 0); top = ndimage.gaussian_filter(h, 1); near = land.near(np.c_[dense([(*q, 0) for q in base], 0.25)[:, :2], land.at(top, *(dense([(*q, 0) for q in base], 0.25)[:, :2] - [0, wall["thick"] / 2 + 1.6]).T)], 26)[1]
    slope = (2.1 + 0.5 * np.clip(land.swift(4.5, 752, 2), -1, 1)) * (1 - soft) + 1.0 * soft; goal = np.maximum(near + 0.2 - slope * e, np.maximum(h - 5 * ease(11, 4, e), floor + 0.25)); on = (d < 26) & (land.Z < pz) & (land.X > one["from_x"]) & (land.X < one["to_x"]) & (e > 0); m = ease(one["from_x"], one["from_x"] + 3, land.X) * ease(one["to_x"], one["to_x"] - 3, land.X) * np.maximum(ease(one["gap"][0], one["gap"][0] - 2.5, land.X), ease(one["gap"][1], one["gap"][1] + 2.5, land.X)); cut = on & (goal < h); land.hard = np.where(cut & (soft < 0.5), 1, land.hard); land.kind[cut & (soft > 0.5)] = KIND["boulders"]
    return np.where(cut, h * (1 - m) + goal * m, h)

def high_bank(land, h):
    p = dense(curve([(*q, 0) for q in BANK["lead"] + STRIP]), 0.25)[:, :2]; n = len(p); s = np.arange(n) * 0.25; end = s[-1]; base = ndimage.gaussian_filter1d(land.at(ndimage.gaussian_filter(h, 1.5), p[:, 0], p[:, 1]), 14); t = np.gradient(p, axis=0); t /= np.hypot(*t.T)[:, None]
    slump = np.exp(-(((s - 0.8) / 1.3) ** 2)) + np.exp(-(((end - 0.8 - s) / 1.4) ** 2)) + 0.6 * np.exp(-(((end - 5 - s) / 1) ** 2)); wide = BANK["wide"] + 2.2 * slump; edge = BANK["foot"] + wide + 0.25 * np.clip(wander(n, 0.25, 6, 611), -1, 1); stand = np.ones(n)
    d, base, edge, wide, stand, tx, tz, px, pz = land.near(np.c_[p, base, edge, wide, stand, t, p], 34); side = (land.X - px) * tz - (land.Z - pz) * tx; towards = side if side[int((67.4 + 312) * 2), int((79.7 + 256) * 2)] > 0 else -side; q = np.where(towards > 0, d, -d); on = d < 34
    goal = base + BANK["rise"] * np.clip((q - edge + wide) / np.maximum(wide, 1), 0, 1); along = (land.X - px) * tx + (land.Z - pz) * tz; body = ease(-2.2, -1.2, q) * stand * ease(0, 1, (3.5 + np.clip(q - edge, 0, 14) * 0.75 + 2.2 * np.clip(land.swift(6, 864, 2), -1.4, 1.4) * ease(0, 4, q - edge) - np.abs(along)) / (3 + np.clip(q - edge, 0, 14) * 0.6)); back = q - edge + 3 * np.clip(land.swift(10, 861, 2), -1.4, 1.4) * ease(2, 6, q - edge); field = goal + (0.32 * land.swift(8, 862, 2) + 0.12 * land.swift(3, 863, 2)) * ease(1.2, 4.5, q - edge); face = np.where(q < edge, goal, h + np.maximum(field - h, 0) * ease(15, 6, back)); return np.where(on, h * (1 - body) + face * body, h)

def mend(land, h, line, steep=0.72, cut=False, half=0.7):
    p = dense(line, 0.25)[:, :2]; y = land.at(h, p[:, 0], p[:, 1]); good = 0.5 * envelope(y.copy(), steep * 0.25, 1) + 0.5 * envelope(y.copy(), steep * 0.25, -1); miss = good - y
    if cut: miss = envelope(y.copy(), steep * 0.25, 1) - y
    if np.abs(miss).max() < 0.02: return h
    d, miss, _ = land.near(np.c_[p, miss], 3); return h + miss * (1 - ease(half, half + 1.2, d))

def shore(land, dry):
    if dry.all(): return np.full(dry.shape, -99.0)
    d, (i, j) = ndimage.distance_transform_edt(dry, return_indices=True); return np.where(d <= 3, land.water[i, j] + 0.08, -99.0)

def rubble(land, h):
    p = dense(curve([(*q, 0) for q in RUBBLE], 2), 0.25)[:, :2]; n = len(p); s = np.arange(n) * 0.25; y = ndimage.gaussian_filter1d(land.at(ndimage.gaussian_filter(h, 1), p[:, 0], p[:, 1]), 6); d, y, s, px, pz = land.near(np.c_[p, y, s, p], 6); out = land.Z < pz + 0.15; e = np.maximum(d - 0.75, 0); lump = 0.1 * np.clip(land.swift(1.8, 621, 2), -1.5, 1.5); m = ease(6, 5, d) * ease(n * 0.25 - 0.3, n * 0.25 - 2, s)
    bed = np.where(d < 0.75, y + lump, np.where(out, np.minimum(h, y + lump - np.minimum(1.5 * e, 2.5)), h)); land.kind[(d < 2.2) & (s < 14)] = KIND["boulders"]; return h * (1 - m) + bed * m

def blocks(land, h):
    p = dense(BLOCKS, 0.25); p[:, 2] = stairs(ndimage.gaussian_filter1d(p[:, 2], 2), 631); d, y, _ = land.near(p, 6); e = np.maximum(d - 0.75, 0); lump = 0.3 * np.clip(land.swift(2, 632, 2), -1.4, 1.4) * ease(0.4, 1.4, d); up = np.maximum(h, y - 1.15 * e + lump * (e > 0)); bed = np.where(d < 0.75, y, np.minimum(up, np.maximum(y + 1.6 * e, y))); m = ease(6, 4.5, d)
    land.kind[(d < 5) & (up > h + 0.05)] = KIND["boulders"]; return h * (1 - m) + bed * m

def front(land, h):
    X, Z = land.X, land.Z; vary = land.swift(9, 171, 2); bend = land.swift(15, 172, 2)
    for k, (line, deep, bank) in enumerate([
        ([(-41, 21.5, .5), (-34, 25, .9), (-26, 27.8, 1), (-17, 28.6, .85), (-9, 27.6, .5), (-4, 26, .2)], 1.35, .75),
        ([(14.5, 24.5, .3), (20, 21.4, .8), (25.5, 17.4, .7), (28, 14.5, .25)], .95, .5),
        ([(39, 12, .3), (45, 14.6, .9), (52, 15.4, 1), (59, 13.6, .7), (64, 10, .2)], 1.25, .7)]):
        d, m, _ = land.near([(*p, 0) for p in line], 14); d = np.maximum(d + .8 * bend, 0); x, z, _ = np.asarray(line).T; order = np.argsort(x); below = Z - np.interp(X, x[order], z[order])
        h = h - deep * m * (1 + .3 * vary) * np.exp(-((d / 2.5) ** 2.6)) + bank * m * (1 + .5 * vary) * np.exp(-(((d - 4.6) / 2.1) ** 2)) * ease(0, 2.5, below)
    for k, (line, deep, wide) in enumerate([([(-3, 66, .2), (-5.4, 57, 1), (-6, 48, 1), (-3.6, 40, .8), (1.2, 33, .2)], .85, 1.7), ([(-7.5, 63, .2), (-11.4, 54, .9), (-12.4, 45, .8), (-9.6, 37, .6), (-6, 32, .1)], .6, 1.4), ([(-15, 60, .1), (-18, 52, .7), (-22, 44, .6), (-28, 38.5, .1)], .5, 1.6), ([(24, 48, .2), (30, 42, .8), (37, 34, .9), (40, 25, .5), (39.6, 18, .1)], .7, 1.5)]):
        d, m, _ = land.near([(*p, 0) for p in line], 7); h = h - deep * m * (1 + .35 * vary) * np.exp(-((d / wide) ** 2.4))
    for k, (line, step) in enumerate([([(-38, 45, .1), (-31, 47.6, .9), (-22, 49.4, 1), (-15, 48.6, .3)], .85), ([(-37, 35, .2), (-30, 36.6, .9), (-22, 36, .8), (-16, 34.6, .1)], .65), ([(12, 51, .1), (20, 49.6, .5), (29, 50.4, 1), (38, 47.4, .9), (44, 43.4, .2)], .9), ([(20, 32, .1), (26, 33.6, .7), (33, 30.4, .2)], .6)]):
        x, z, m = np.asarray(line, float).T; low = Z - np.interp(X, x, z) - .9 * bend; m = np.interp(X, x, m, 0, 0); h = h + step * m * (np.where(low < 0, np.exp(-((low / 6.5) ** 2)), 1 - ease(0, 1.7, low)) - .45 * np.exp(-(((low - 3) / 2.2) ** 2)))
    for x, z, a, b, turn, deep in [(-20, 41, 4.6, 2.7, .3, -.85), (-33.5, 30.5, 3.8, 2.6, -.5, -.8), (17, 40, 4.4, 3, .9, -.9), (33, 38.6, 4.8, 2.6, -.4, -.85), (-9, 20, 4.4, 2.6, .2, -.8), (20.5, 11.5, 3.6, 2.5, .6, -.75), (50, 27, 5, 3, -.2, -.9), (-15.5, 15, 5.2, 3.2, .5, .85), (12.5, 17.5, 3.8, 2.6, -.7, .7), (42, 5.5, 4.6, 3, .3, .8), (-27, 19, 3.6, 2.6, 1.2, .55)]:
        u, v = X - x, Z - z; r = np.hypot((u * np.cos(turn) + v * np.sin(turn)) / a, (v * np.cos(turn) - u * np.sin(turn)) / b) * (1 + .28 * vary); h = h + deep * np.exp(-(r ** 2.6))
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

def shape(land):
    start = land.h.astype(float); h = features(land, start.copy()); soft = land.swift(9, 3)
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
        true = track(land, h, road, seed, main); land.tracks[road["name"]] = true[::4, :2].copy(); d, y, w = land.near(true, 40); e = np.maximum(d - w, 0); on = d < 40; held = road["name"] in HOLD; out = lay(h, y + 0.05 * np.minimum(d / np.maximum(w, 0.3), 1) ** 2, e, np.minimum(slope, 1.2) if held else slope, (4.5 if held else 1.25) + 0.4 * uneven, 3.2 if held else 0.6, None if held else 2.6 if road["name"] == "sheep" else 0.9)
        if held: allow[e < 3.5] = True
        land.kind[(d < w) & on & dry & (main > 0)] = KIND["road"]; land.hard = np.where(d < w + 0.3, land.hard * 0.3, land.hard); m = ease(0, 1.4, main); return np.where(on, out * m + h * (1 - m), h)
    allow = np.zeros(h.shape, bool); land.tracks, made = {}, []
    beds, num, den, main = [], np.zeros(h.shape), np.zeros(h.shape), np.full(h.shape, 1e3)
    for i, road in enumerate(wide):
        p = dense(curve(road["points"]), 0.25); n = len(p); worn = road["width"] < 3; w = np.maximum(road["width"] / 2 * (1 + (0.2 if worn else 0.09) * np.clip(wander(n, 0.25, 5 if worn else 14, 300 + i), -1.6, 1.6)), 0.85); gate = np.min([np.hypot(p[:, 0] - g["at"][0], p[:, 1] - g["at"][1]) for g in plan.GATES.values()], 0)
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
        land.tracks[road['name']] = p[::4, :2].copy(); made.append((p[:, :2], y - sunk, road["width"] / 2)); d, y, w, off = land.near(np.c_[p[:, :2], y - sunk, w, off], 60); on = d < 60; e = np.where(on, np.maximum(d - w, 0), 1e3); k = np.where(on, 1 / (e + 0.25) ** 2, 0); num += k * off; den += k; main = np.minimum(main, e); beds.append((d, y, w, e, worn, road["width"] > 2.3))
    arch = np.zeros(h.shape)
    for c in plan.CROSSINGS:
        if c["what"].startswith("stone bridge"): arch = np.maximum(arch, ease(*((8.2, 7.2) if "ditch" in c["what"] else (11, 8)), np.hypot(land.X - c["at"][0], land.Z - c["at"][1])))
    top = np.where(den > 0, num / np.maximum(den, 1e-12), 0); arch = arch * ease(0.7, 1.3, top)
    miss = np.where(den > 0, num / np.maximum(den, 1e-12), 0); span = (3.5 + 4.2 * np.abs(miss)) * (1 + 0.3 * uneven); lift = miss * (1 - ease(0, 1, main / np.maximum(span, 2))); m = ease(0, 5, main); lift = lift * (1 - m) + ndimage.gaussian_filter(ndimage.gaussian_filter(lift, 7), 7) * m; h = h + lift * (1 - arch)
    for i, (d, y, w, e, worn, carts) in list(enumerate(beds))[::-1]:
        rut = 0.07 * np.exp(-(((d - 0.8 - 0.15 * land.swift(9, 330 + i, 2)) / 0.33) ** 2)) * np.clip(0.2 + 1.3 * land.swift(6, 340 + i, 2), 0, 1.4); bed = y + 0.07 * (1 - np.minimum(d / np.maximum(w, 1), 1) ** 2) - rut
        if worn: bed = y + (0.09 * np.exp(-((d / 0.4) ** 2)) - 0.08 * np.exp(-(((d - 0.8) / 0.33) ** 2)) if carts else 0.12 * np.minimum(d / np.maximum(w, 0.3), 1) ** 2)
        m = 1 - ease(0, 0.9, e); m = np.where(main < e - 1e-6, 0, m) * (1 - arch); h = h * (1 - m) + bed * m; own = (main >= e - 1e-6) & (e < 40) & (arch < 0.02); h = np.where(own, lay(h, bed, e, slope, np.maximum((0.85 if worn else 0.36) + 0.25 * uneven, 0.16), np.maximum(0.24 + 0.12 * uneven, 0.12)), h); above = natural - y > 0.12
        h = h - np.where(above, 0.3 * np.exp(-(((e - 0.55) / 0.4) ** 2)) * np.clip(0.75 + 0.7 * land.swift(12, 360 + i, 2), 0, 1) * (main > 0) * (not worn), 0)
        land.hard = np.where(d < w + 0.4, land.hard * 0.15, land.hard); land.kind[(d < w) & dry & (arch < 0.5)] = KIND["road"]
        if worn and carts: land.kind[(d < 0.35) & dry & (main > 0)] = KIND["turf"]
    h = path(lanes[0], h, 200) if lanes else h
    for k, pts in enumerate([[(4, 106, 0), (8.6, 112, 0), (9.4, 119, 0), (5, 127, 0)], [(-3, 107, 0), (-1.4, 114, 0), (0.6, 121, 0), (2, 128, 0)], [(1, 108, 0), (4.6, 115, 0), (5, 121, 0), (2.4, 127, 0)]]):
        p = dense(curve(pts), 0.25); d, _, _ = land.near(p, 4); far = np.hypot(land.X - 4, land.Z - 117); h = h - (0.17 + 0.09 * land.swift(3, 91 + k, 2)) * np.exp(-(((np.abs(d) - 0.75) / 0.34) ** 2)) * ease(12, 8, far)
    shut = ~dry
    for b in plan.BUILDINGS.values(): shut = shut | (np.maximum(np.abs(land.X - b["at"][0]), np.abs(land.Z - b["at"][1])) < max(b["size"]) / 2 + 2)
    for i, road in enumerate(narrow + lanes[1:]):
        if road["name"] in KNOTS: road = dict(road, line=route(land, h, road, shut))
        h = path(road, h, 400 + i * 7)
    h = scarp(land, ditches(land, forework(land, h, about, main), about)); held = blocks(land, rubble(land, h)); allow |= (np.abs(held - h) > 0.02) | (land.near(dense(BLOCKS, 0.25), 6)[0] < 5); h = held
    h = plots(land, h, natural, slope, uneven)
    brim = shore(land, dry)
    for road in [r for r in narrow + lanes[1:] for _ in range(3)]:
        fixed = mend(land, h, np.c_[land.tracks[road["name"]], np.zeros(len(land.tracks[road["name"]]))], **(dict(steep=0.28, cut=True, half=1.1) if road["name"] == "mine" else dict(steep=0.56, cut=True) if road["name"] == "cragstream" else dict(steep=0.58))); fixed = np.maximum(fixed, np.minimum(h, brim)); allow |= fixed - h > 0.02; h = np.where(dry, fixed, h)
    fixed = mend(land, h, np.array(BLOCKS) * [1, 1, 0], 0.68); allow |= fixed - h > 0.02; h = np.where(dry, fixed, h)
    allow = ndimage.binary_dilation(allow, iterations=2); land.h = np.where((h > natural) & ~allow, np.minimum(h, natural + free * 0.9), h); land.h = np.where(dry, land.h, np.minimum(land.h, start)).astype(np.float32)
    if "cragstream" in land.tracks:
        way = np.c_[land.tracks["cragstream"], np.zeros(len(land.tracks["cragstream"]))]
        for _ in range(4): land.h = np.where(dry, np.maximum(mend(land, land.h.astype(float), way, steep=0.56, cut=True), np.minimum(land.h, brim)), land.h).astype(np.float32)
    bare(land, land.h.astype(float), dry, main)

if __name__ == "__main__":
    source, out = sys.argv[1], sys.argv[2]; os.makedirs(out, exist_ok=True); land = Land(source)
    try: import river; river.river(land)
    except ImportError: pass
    shape(land)
    land.h.astype("<f4").tofile(out + "/inner.f32"); (np.clip(land.hard, 0, 1) * 255).astype("u1").tofile(out + "/inner-hard.u8"); land.kind.tofile(out + "/inner-kind.u8")
    for n in ("middle.f32", "far.f32"): np.fromfile(f"{source}/{n}", "<f4").tofile(f"{out}/{n}")
    print("shaped", land.h.min(), land.h.max())

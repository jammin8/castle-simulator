import os
import numpy as np
from scipy import ndimage as nd
import plan
ONE, TWO = (0.848, 0.530), (-0.530, 0.848)

def ease(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def chance(i, j, k): v = (i.astype(np.int64) * 73856093) ^ (j.astype(np.int64) * 19349663) ^ np.int64(k * 83492791); v = (v ^ (v >> 13)) * 1274126177 & 0x7FFFFFFF; v = (v ^ (v >> 16)) * 1103515245 & 0x7FFFFFFF; return ((v >> 7) & 0xFFFF) / 65535.0

def blocks(x, z, along, across, seed):
    u, v = (x * ONE[0] + z * ONE[1]) / along, (x * TWO[0] + z * TWO[1]) / across; i = np.floor(u); v = v + 7.3 * chance(i, i * 0, seed); return chance(i, np.floor(v), seed + 1)

def line(x, z, points):
    best, side, pos = np.full(x.shape, 1e9), np.zeros(x.shape), np.zeros(x.shape); run = 0.0
    for a, b in zip(points, points[1:]):
        vx, vz = b[0] - a[0], b[1] - a[1]; l = np.hypot(vx, vz); t = np.clip(((x - a[0]) * vx + (z - a[1]) * vz) / (l * l), 0, 1); d = np.hypot(x - a[0] - t * vx, z - a[1] - t * vz); s = (vx * (z - a[1]) - vz * (x - a[0])) / l
        hit = d < best; best = np.where(hit, d, best); side = np.where(hit, s, side); pos = np.where(hit, run + t * l, pos); run += l
    return best, side, pos

def shape(land):
    x, z = land.X, land.Z; h = land.h.astype(float); hard = land.hard; before = h.copy()
    road = np.full(x.shape, 1e9)
    for r in plan.ROADS: road = np.minimum(road, line(x, z, r["points"])[0] - r["width"] / 2)
    wide = nd.gaussian_filter(h, 3); joint = blocks(x, z, 3.4, 2.6, 11); small = blocks(x, z, 1.5, 1.2, 23); big = blocks(x, z, 6.5, 5.0, 37); slow = land.noise(9, 41, 2)

    d, s, pos = line(x, z, plan.WALLS[0]["line"]); out = d * np.sign(s); face = out - plan.WALLS[0]["thick"] / 2
    t9, t10 = plan.TOWERS[9], plan.TOWERS[10]; boss = np.hypot(x - t9["at"][0], z - t9["at"][1]) - t9["radius"]
    stand = np.minimum(face, boss) - 0.9 - 2.9 * joint ** 1.5 - 0.8 * small - 0.9 * slow * (joint > 0.3)
    top = np.where(boss < 4, 10.9, 9.7) + 0.9 * (big - 0.5) + 0.35 * (small - 0.5)
    reach = 26.0; far = np.clip(face, 0, None); base = land.at(wide, x, np.full(x.shape, 25.0) + 0.4 * (z - 25) * (z > 25)); drop = np.clip(base, 2.0, 6.6) + 0.05 * np.clip(reach - far, 0, reach) + 0.35 * slow
    ledge = np.where(blocks(x, z, 4.6, 3.8, 53) > 0.45, 0.35 + 0.3 * small, 0.0); wall_ = ease(0.0, 0.7, stand); second = ease(1.4 + 1.6 * joint, 2.3 + 1.6 * joint, stand); cut = np.where(ledge > 0, ledge * wall_ + (1 - ledge) * second, wall_)
    want = top * (1 - cut) + drop * cut; blend = 1 - ease(15, reach, far); span = ease(-44.5, -40.5, x) * (1 - ease(42.5, 46.5, x)); free = ease(0.5, 2.1, road + 0.5 * (small - 0.5)); front = (out > 0) & (face < reach) & (span > 0) & (z > -9)
    if os.path.exists(str(getattr(land, "source", "")) + "/README.txt") and "2b" in open(land.source + "/README.txt").read(): span = span * 0; print("site: the front step is Geology's")
    a = np.where(front, blend * span * free, 0); lower = np.where(stand > 0, np.minimum(h, want), np.where(face > 0.0, np.maximum(np.minimum(h, top + 0.6), top - 0.4), h)); h = h * (1 - a) + lower * a
    hard = np.where(front & (a > 0.3) & (stand < 4.5), np.maximum(hard, 0.95), hard)

    def seat(center, radius, level, floor, seed, ways):
        nonlocal h, hard
        r = np.hypot(x - center[0], z - center[1]) - radius; r = r - 0.9 - 1.5 * joint - 0.8 * small; b1, b2 = blocks(x, z, 3.0, 2.4, seed), blocks(x, z, 1.7, 1.4, seed + 3)
        body = level + 0.5 * (b2 - 0.5) - (level - floor) * (0.42 * ease(0, 0.6, r) + 0.30 * ease(1.2 + b1, 1.9 + b1, r) + 0.28 * ease(2.6 + 1.6 * b1, 3.6 + 1.6 * b1, r)); keep = ease(0.6, 2.4, road) if ways else 1.0
        take = np.where((r < 5.5) & (body > h), keep, 0); h = h + (body - h) * take; hard = np.where(take > 0.3, 0.95, hard)
        over = (r < 0.2) & (h > level + 0.8) & (np.hypot(x, z + 50) > np.hypot(center[0], center[1] + 50)); h = np.where(over, level + 0.8, h)
    seat(plan.TOWERS[0]["at"], plan.TOWERS[0]["radius"], 10.6, 2.6, 61, True); seat(plan.TOWERS[1]["at"], plan.TOWERS[1]["radius"], 16.4, 5.0, 71, True)

    d2, s2, _ = line(x, z, plan.WALLS[2]["line"][:3]); f2 = d2 - plan.WALLS[2]["thick"] / 2; west = s2 * np.sign(line(np.array([[-70.0]]), np.array([[-60.0]]), plan.WALLS[2]["line"][:3])[1][0, 0]) > 0
    edge = f2 - 1.2 - 1.6 * joint - 0.6 * small; body = 14.2 + 1.3 * (big - 0.5) - 9.0 * (0.45 * ease(0, 0.6, edge) + 0.35 * ease(1.0 + joint, 1.7 + joint, edge) + 0.2 * ease(2.4 + joint, 3.2 + joint, edge)); m = west & (f2 < 6) & (body > h); keep = ease(0.6, 2.2, road); h = np.where(m, h + (body - h) * keep, h); hard = np.where(m & (keep > 0.3), 0.95, hard)

    d6, s6, _ = line(x, z, plan.WALLS[6]["line"]); f6 = d6 - plan.WALLS[6]["thick"] / 2; south = z > -46; span6 = ease(-15.5, -13.5, x) * (1 - ease(1.5, 3.2, x)); e6 = f6 - 0.35 - 1.5 * joint * (0.4 + 0.6 * big) - 0.4 * small
    body = 11.0 + (2.0 + 0.9 * big) * (1 - 0.6 * ease(0, 0.5, e6) - 0.4 * ease(0.5 + 0.7 * joint, 1.0 + 0.7 * joint, e6)); m = (s6 * np.sign(line(np.array([[0.0]]), np.array([[-30.0]]), plan.WALLS[6]["line"])[1][0, 0]) > 0) & (f6 < 3.4) & (body > h); h = np.where(m, h + (body - h) * span6, h); hard = np.where(m & (span6 > 0.3), 0.95, hard)

    land.h = h.astype(np.float32); land.hard = np.clip(hard, 0, 1).astype(np.float32); change = h - before; moved = np.abs(change) > 0.05
    if hasattr(land, "kind"): land.kind = np.where(moved & (hard > 0.9) & np.isin(land.kind, [255, 7, 8]), 0, land.kind).astype(np.uint8)
    print(f"site: {int(moved.sum() / 4)} m2 changed, {change.min():.1f} to {change.max():.1f} m")

def aprons(land, path):
    if not os.path.exists(path): print("no doors listed yet"); return
    x, z = land.X, land.Z; h = land.h.astype(float); done = []
    for q in (l.split() for l in open(path)):
        if q[0] not in ("door", "gate") or q[9] not in ("wards", "farm", "towers", "gates") or q[1].startswith(("Keep", "Second", "Great_tower", "Crown", "West", "East", "Pass_gate")) or any(k in q[1] for k in ("stair_door", "inner", "Inner", "_upper", "loft")): continue
        px, py, pz, nx, nz, w = map(float, q[2:8]); l = np.hypot(nx, nz)
        if l < 0.5: continue
        nx, nz = nx / l, nz / l
        if q[9] == "towers":
            near = min((float(np.hypot(px - t["at"][0], pz - t["at"][1])), t["radius"], (px - t["at"][0]) * nx + (pz - t["at"][1]) * nz) for t in plan.TOWERS.values())
            if near[2] < 0.5 * near[1]: continue
        u, v = (x - px) * nx + (z - pz) * nz, np.abs((x - px) * nz - (z - pz) * nx)
        spot = (u > 0.2) & (u < 1.4) & (v < 0.6 + w / 2)
        if not spot.any(): continue
        gap = float(np.median(h[spot])) - (py - 0.06)
        if not 0.07 < abs(gap) < 1.5: continue
        soft = 0.8 + 1.6 * abs(gap); far = np.maximum(np.maximum(-0.2 - u, u - 1.5), v - w / 2 - 0.45); a = 1 - ease(0, soft, far); h = h + (py - 0.06 + 0.02 * u - h) * a; done.append(f"{q[1]} {gap:+.2f}")
    land.h = h.astype(np.float32); print("aprons:", len(done), ", ".join(done))

import json, os
import numpy as np
from scipy import ndimage as nd
H, W, S, X0, Z0 = 1153, 1025, 0.5, -256.0, -312.0
Z, X = np.mgrid[0:H, 0:W] * S; X += X0; Z += Z0

def ease(a, b, v): t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def wave(size, seed):
    f = nd.gaussian_filter(np.random.default_rng(seed).standard_normal((H, W)), size / S / 2.5); return f / f.std()

def far(lines, gap=0.25):
    m = np.ones((H, W), bool)
    for q in lines:
        q = np.asarray([p[:2] for p in q], float)
        for a, b in zip(q, q[1:]):
            s = a + (b - a) * np.linspace(0, 1, int(np.hypot(*(b - a)) / gap) + 2)[:, None]; i, j = np.round((s[:, 1] - Z0) / S).astype(int), np.round((s[:, 0] - X0) / S).astype(int); ok = (i >= 0) & (j >= 0) & (i < H) & (j < W); m[i[ok], j[ok]] = False
    return nd.distance_transform_edt(m) * S if not m.all() else np.full((H, W), 99.0)

def feet(base):
    out = []; get = lambda n: json.load(open(f"{base}/{n}")) if os.path.exists(f"{base}/{n}") else None
    q = get("river-trods.json"); out += [[(p[0], p[2]) for p in v] for v in q.values()] if q else []
    q = get("trods.json"); out += [l["points"] for side in ("lanes", "lines") for l in q[side]] if q else []
    q = get("ways.json"); out += [w["points"] for w in q["ways"] if len(w["points"]) > 1] if q else []
    return out

def free(base, tracks, dry, kind):
    import plan
    m = ease(1.4, 3.2, far(list(tracks.values()))) * ease(0.9, 2.2, far(feet(base))); wide = {r["name"]: r["width"] / 2 for r in plan.ROADS}
    for n, q in tracks.items():
        if wide.get(n, 0) > 1.2: m = m * ease(wide[n] + 1.2, wide[n] + 3.5, far([q]))
    m = m * ease(3.2, 5.5, far([w["line"] for w in plan.WALLS.values()] + [[*plan.ring(), plan.ring()[0]]])) * ease(0.8, 2.6, nd.distance_transform_edt(dry) * S)
    for t in plan.TOWERS.values(): m = m * ease(3.2, 5.5, np.hypot(X - t["at"][0], Z - t["at"][1]) - t["radius"])
    for y in plan.YARDS.values(): m = m * ease(1, 3, outside(y["ring"]))
    for b in plan.BUILDINGS.values(): c, s = np.cos(b["turn"]), np.sin(b["turn"]); dx, dz = X - b["at"][0], Z - b["at"][1]; m = m * ease(1.5, 3.5, np.hypot(np.maximum(np.abs(dx * c - dz * s) - b["size"][0] / 2, 0), np.maximum(np.abs(dx * s + dz * c) - b["size"][1] / 2, 0)))
    m = m * ease(0.5, 2.5, outside(plan.ring())); return m * ease(0.4, 2, nd.distance_transform_edt(~np.isin(kind, (17, 13, 14, 15, 11, 12))) * S)

def outside(ring):
    p = np.asarray([q[:2] for q in ring], float); r = np.zeros((H, W), bool)
    for (ax, az), (bx, bz) in zip(p, np.roll(p, -1, 0)): r ^= ((az > Z) != (bz > Z)) & (X < (bx - ax) * (Z - az) / ((bz - az) or 1e-9) + ax)
    return nd.distance_transform_edt(~r) * S

def blocks(folder, h, seed=1201):
    rock = json.load(open(f"{folder}/rock.json")); bed = nd.zoom(np.fromfile(f"{folder}/bed.f32", "<f4").reshape(289, 257), 4, order=1)[:H, :W]; bed = np.pad(bed, ((0, H - bed.shape[0]), (0, W - bed.shape[1])), mode="edge"); nx, ny, nz = rock["bed_normal"]
    bend = 0.10 * wave(60, seed); wx, wz = 0.5 * wave(4, seed + 1) + 1.5 * wave(18, seed + 2), 0.5 * wave(4, seed + 3) + 1.5 * wave(18, seed + 4); (ax, _, az), (bx, _, bz) = (j["normal"] for j in rock["joints"]); x, z = X + wx - bend * Z * 0.15, Z + wz + bend * X * 0.15; u, v = x * ax + z * az, x * bx + z * bz; out = np.zeros((H, W)); crack = np.full((H, W), 9.0)
    gz, gx = np.gradient(nd.gaussian_filter(h, 4), S)
    for k, (p, q, tall, tilt) in enumerate(((15.5, 8.2, 0.60, 0.5), (6.3, 3.6, 0.40, 0.8), (3.4, 2.3, 0.12, 0.8))):
        t = np.random.default_rng(seed + 10 + k).uniform(0, 1, (512, 512)); edge = lambda w, size, row: jitter(w, size, t[row]); i, a, ea = edge(u, q, 0); shift = t[i % 512, 3] * p; j, b, eb = edge(v + shift, p, 1); lift = t[i % 512, j % 512] - 0.5
        lean = tilt * (-(nx * ax + nz * az) / ny * a - (nx * bx + nz * bz) / ny * b - 0.55 * np.clip((gx * ax + gz * az) * a + (gx * bx + gz * bz) * b, -0.9 * q, 0.9 * q) * 0.35); part = 1 if k == 0 else np.clip(0.55 + 0.6 * wave(11, seed + 30 + k), 0.05, 1.35); out += part * (2 * tall * lift + np.clip(lean, -1.3 * tall, 1.3 * tall))
        if k < 2: crack = np.minimum(crack, np.minimum(ea, eb) + (0.0 if k == 0 else 0.25) + 0.6 * t[(i + 7) % 512, (j + 91) % 512])
    d = bed + ny * h; ledge = np.abs((d / 1.15 + 0.2 * wave(9, seed + 6)) % 1 - 0.5) * 2; return out + 0.16 * (ease(0.25, 0.75, ledge) - 0.5), crack

def jitter(w, size, row):
    i = np.floor(w / size).astype(int); cut = lambda k: (k + 0.45 * (row[k % 512] * 2 - 1)) * size; lo, hi = cut(i), cut(i + 1); i = np.where(w < lo, i - 1, np.where(w >= hi, i + 1, i)); lo, hi = cut(i), cut(i + 1); return i, w - (lo + hi) / 2, np.minimum(w - lo, hi - w)

def fringe(folder, h, hard, scree, open_, seed=1201, reach=7.0):
    share = nd.gaussian_filter(np.clip(hard, 0, 1), 1.6); rock = share > 0.5; lab, n = nd.label(rock); size = np.r_[0, nd.sum(rock, lab, range(1, n + 1))]; rock = (size > 24)[lab]; hole, n = nd.label(~rock); size = np.r_[0, nd.sum(~rock, hole, range(1, n + 1))]; rock |= (size < 24)[hole] & (hole > 0)
    side = np.where(rock, -nd.distance_transform_edt(rock), nd.distance_transform_edt(~rock)) * S; tail = 0.8 * wave(7, seed + 20) + 0.6 * wave(18, seed + 21); bump, crack = blocks(folder, h, seed)
    soft = nd.gaussian_filter(h, 2.2); steep = np.hypot(*np.gradient(soft, S)); hollow = np.clip((nd.gaussian_filter(h, 7) - soft) / 0.5, -1.5, 1.5); at = side + 1.5 * tail - 1.6 * hollow
    band = ease(-reach - 3, -reach + 1.5, side) * ease(reach + 4, reach - 1, side + tail); m = open_ * band * ease(0.55, 0.25, nd.gaussian_filter(scree, 1.5)) * ease(2.6, 1.7, steep)
    tone = np.clip(0.75 + 0.35 * wave(14, seed + 22), 0.35, 1.3) * np.clip(0.35 + 1.5 * steep, 0.35, 1); stone = h + bump * tone * np.where(side > 0, 1, ease(-reach - 3, 0, side) * 0.7 + 0.3) - 0.14 * np.maximum(at + 1.0, 0) - 0.55 * ease(0.75, 0.15, crack) * ease(-reach, -2, side)
    turf = soft + (h - soft) * ease(-1.5, 3, side) + (0.06 * wave(2.2, seed + 23) + 0.15 * wave(5, seed + 24)) * np.clip(0.4 + 1.6 * steep, 0.4, 1.2) * ease(6, 2, np.abs(side)) + 0.45 * np.clip(h - soft, -0.3, 0.3) * ease(3, -1.5, side) - 0.10 * np.maximum(-at - 1.0, 0) - 1.6 * np.maximum(steep - 0.95, 0) * ease(3, -1, side); turf = nd.gaussian_filter(turf, 0.7)
    bare = stone > turf; new = np.maximum(stone, turf); out = h + np.clip(new - h, -0.9, 1.3) * m; given = np.where(m > 0.35, np.where(bare, 0.95, 0.08), hard); show = nd.binary_opening(bare & (m > 0.35)) | (bare & (m > 0.35) & rock); given = np.where((m > 0.35) & ~show, 0.08, given)
    print(f"turf to rock: {(m > 0.35).sum() / 4:.0f} m2 worked, rock there before {(rock & (m > 0.35)).sum() / 4:.0f}, now {show.sum() / 4:.0f}; moved by {np.abs(out - h)[m > 0.35].mean():.2f} m in the middle, {np.percentile(np.abs(out - h)[m > 0.35], 99):.2f} at most in 99 of 100"); return out, given, m

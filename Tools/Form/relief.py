import json, os, sys, time
import numpy as np
from scipy import ndimage as nd
N, STEP = 1024, 0.04
KINDS = ["foot", "turf", "trod", "scree", "rock"]
GAIN = dict(foot=1.15, turf=1.35, trod=1.2, scree=1.7, rock=1.2)

def wave(rng, low, high, power=1.0, n=N, step=STEP):
    f = np.fft.fftfreq(n, step); r = np.hypot(f[:, None], f[None, :n // 2 + 1] if False else f[None, :]); a = np.where((r > 1 / high) & (r < 1 / low), np.maximum(r, 1e-6) ** -power, 0)
    q = np.fft.ifft2(np.fft.fft2(rng.normal(size=(n, n))) * a).real; return q / q.std()

def dome(rng, h, count, sizes, tall, sharp=2.0, sign=1.0, keep=None):
    n = h.shape[0]
    for x, y, s in zip(rng.uniform(0, n, count), rng.uniform(0, n, count), sizes(count)):
        if keep is not None and not keep[int(y), int(x)]: continue
        r = int(np.ceil(s / STEP)) + 1; i = np.arange(-r, r + 1); a = rng.uniform(0, np.pi); e = rng.uniform(0.65, 1.0); u, v = np.meshgrid(i, i); p, q = (u * np.cos(a) + v * np.sin(a)) * STEP / s, (v * np.cos(a) - u * np.sin(a)) * STEP / (s * e)
        d = np.maximum(0, 1 - (p * p + q * q) ** (sharp / 2)); yy, xx = np.ix_((i + int(y)) % n, (i + int(x)) % n); h[yy, xx] += sign * tall(s) * d

def stones(rng, h, count, low, high, power, sink=0.35, keep=None, pile=False, flat=0.6):
    n = h.shape[0]; s = low * (1 - rng.uniform(0, 1, count) * (1 - (high / low) ** (1 - power))) ** (1 / (1 - power)); s.sort(); s = s[::-1]; top = h.copy()
    for size, x, y in zip(s, rng.uniform(0, n, count), rng.uniform(0, n, count)):
        if keep is not None and rng.uniform() > keep[int(y), int(x)]: continue
        a = size * 0.5; r = int(np.ceil(a * 1.5 / STEP)); i = np.arange(-r, r + 1); yy, xx = np.ix_((i + int(y)) % n, (i + int(x)) % n); u, v = np.meshgrid(i * STEP, i * STEP)
        t = rng.uniform(0, 2 * np.pi); m = rng.integers(5, 9); z = np.full(u.shape, a * flat * rng.uniform(0.7, 1.3)) + rng.normal(0, 0.16) * u + rng.normal(0, 0.16) * v
        for k in range(m):
            g = t + (k + rng.uniform(-0.3, 0.3)) * 2 * np.pi / m; far = a * rng.uniform(0.72, 1.15); steep = rng.uniform(1.6, 6.0); z = np.minimum(z, (far - u * np.cos(g) - v * np.sin(g)) * steep)
        for k in range(rng.integers(1, 4)):
            g = rng.uniform(0, 2 * np.pi); far = a * rng.uniform(0.35, 0.8); tilt = rng.uniform(0.3, 0.9); z = np.minimum(z, a * flat * 0.9 + (far - u * np.cos(g) - v * np.sin(g)) * tilt)
        here = (top if pile else h)[yy, xx]; inside = z > 0
        if not inside.any(): continue
        z = z + here[inside].mean() - sink * a; top[yy, xx] = np.where(inside, np.maximum(top[yy, xx], z), top[yy, xx])
    return top

def ledges(rng, spread=1.0):
    y, x = np.mgrid[0:N, 0:N] * STEP; w = N * STEP; h = np.zeros((N, N)); wx, wy = 0.35 * wave(rng, 1.5, 12, 1.4), 0.35 * wave(rng, 1.5, 12, 1.4); fx, fy = 0.05 * wave(rng, 0.1, 1.0), 0.05 * wave(rng, 0.1, 1.0)
    p, q = (x + wx + fx) * 0.848 + (y + wy + fy) * 0.530, (y + wy + fy) * 0.848 - (x + wx + fx) * 0.530; gap = np.full((N, N), 9.0)
    for along, across, thick, seed in ((5.2, 3.7, 0.34, 1), (2.1, 1.5, 0.17, 2), (0.85, 0.6, 0.075, 3)):
        c = np.floor(p / along); table = np.random.default_rng(seed).uniform(0, 1, (257, 257)); off = table[(c.astype(int)) % 257, 7] * across; r = np.floor((q + off) / across)
        i, j = c.astype(int) % 257, r.astype(int) % 257; val = np.floor(table[i, j] * 4) + 0.25 * table[j, i]; u, v = p / along - c - 0.5, (q + off) / across - r - 0.5
        lean = (table[(i + 31) % 257, j] - 0.5) * 0.10 * along * u + (table[i, (j + 57) % 257] - 0.5) * 0.10 * across * v; h += spread * (val * thick * 0.55 + lean); gap = np.minimum(gap, np.minimum((0.5 - np.abs(u)) * along, (0.5 - np.abs(v)) * across) + (0 if seed < 3 else 0.03))
    return h - 0.10 * np.exp(-gap / 0.035) * (0.4 + 0.6 * nd.gaussian_filter(rng.uniform(0, 1, (N, N)) > 0.5, 10, mode="wrap"))

def make(kind, seed):
    rng = np.random.default_rng(1000 * KINDS.index(kind) + seed)
    if kind == "turf":
        h = 0.030 * wave(rng, 0.7, 5, 1.2) + 0.016 * wave(rng, 0.1, 0.6, 0.8); lush = nd.gaussian_filter(rng.normal(size=(N, N)), 45, mode="wrap"); lush = lush / lush.std()
        dome(rng, h, 5200, lambda n: rng.uniform(0.10, 0.34, n), lambda s: rng.uniform(0.15, 0.42) * s, 2.6, 1, lush > -0.5); dome(rng, h, 700, lambda n: rng.uniform(0.07, 0.16, n), lambda s: rng.uniform(0.02, 0.05), 3, -1, lush < 0.4); h = stones(rng, h, 420, 0.12, 0.9, 2.3, 0.5)
    elif kind == "trod":
        h = 0.018 * wave(rng, 0.6, 5, 1.4) + 0.010 * wave(rng, 0.09, 0.6, 0.8); dome(rng, h, 4200, lambda n: rng.uniform(0.06, 0.13, n), lambda s: rng.uniform(0.012, 0.045), 3.5, -1); h = stones(rng, h, 1500, 0.06, 0.32, 2.8, 0.75)
    elif kind == "scree":
        h = 0.10 * wave(rng, 0.8, 5, 1.4) + 0.012 * wave(rng, 0.09, 0.4, 0.6); h = stones(rng, h, 9000, 0.12, 1.5, 2.7, 0.25, pile=True)
    elif kind == "rock":
        h = ledges(rng, 1.7) + 0.012 * wave(rng, 0.09, 0.9, 1.0); h = stones(rng, h, 500, 0.08, 0.6, 2.6, 0.4)
    else:
        base = ledges(rng, 2.6); base -= nd.gaussian_filter(base, 40, mode="wrap"); fill = 0.07 * wave(rng, 0.4, 5, 1.3) + 0.018 * wave(rng, 0.1, 0.5, 0.8); dome(rng, fill, 2200, lambda n: rng.uniform(0.10, 0.30, n), lambda s: rng.uniform(0.15, 0.4) * s, 2.6)
        out = 0.42 * wave(rng, 2.0, 12, 1.2); h = np.maximum(base + 0.012 * wave(rng, 0.09, 0.6) + out - 0.06, fill); loose = np.clip(0.45 - out * 0.8, 0.08, 1); h = stones(rng, h, 5200, 0.12, 1.5, 2.4, 0.3, loose, True)
    h = h - nd.gaussian_filter(h, 1.3 / STEP * 1.6, mode="wrap"); h = np.where(h < 0, h * 0.75, h); return h.astype("<f4")

def bank(folder, only=None):
    os.makedirs(folder, exist_ok=True)
    for k in only or KINDS:
        t = time.time(); h = make(k, 0); h.tofile(f"{folder}/{k}-0.f32"); b = [np.std(nd.gaussian_filter(h, a / STEP / 5, mode="wrap") - nd.gaussian_filter(h, c / STEP / 5, mode="wrap")) for a, c in ((0.1, 0.3), (0.3, 1.0), (1.0, 4.0))]
        print(f"{k}: std {h.std():.3f} m, bands {b[0]:.3f} {b[1]:.3f} {b[2]:.3f}, {h.min():.2f} to {h.max():.2f}, {time.time() - t:.1f} s", flush=True)

def ease(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def maps(base):
    import plan
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); shape = (1153, 1025); z, x = np.mgrid[0:1153, 0:1025] * 0.5; x -= 256; z -= 312
    h = np.fromfile(f"{base}/now/inner.f32", "<f4").reshape(shape).astype(float); kind = np.fromfile(f"{base}/now/inner-kind.u8", "u1").reshape(shape); hard = np.fromfile(f"{base}/now/inner-hard.u8", "u1").reshape(shape) / 255
    scree = np.fromfile(f"{base}/land/inner-scree.u8", "u1").reshape(shape) / 255
    def path(points, closed=False):
        d = np.full(shape, 1e9); p = list(points) + ([points[0]] if closed else [])
        for a, b in zip(p, p[1:]):
            ax, az, bx, bz = a[0], a[1], b[0], b[1]; vx, vz = bx - ax, bz - az; t = np.clip(((x - ax) * vx + (z - az) * vz) / max(1e-9, vx * vx + vz * vz), 0, 1); d = np.minimum(d, np.hypot(x - ax - t * vx, z - az - t * vz))
        return d
    def within(ring):
        r = np.zeros(shape, bool)
        for (ax, az), (bx, bz) in zip(ring, ring[1:] + ring[:1]):
            hit = (az > z) != (bz > z); r ^= hit & (x < (bx - ax) * (z - az) / ((bz - az) or 1e-9) + ax)
        return r
    ring = plan.ring(); ring = [tuple(q[:2]) for q in ring]; inside = within(ring); wall = path(ring, True)
    for w in plan.WALLS.values():
        if w["ring"] != "outer": wall = np.minimum(wall, path(w["line"]))
    road = np.full(shape, 1e9)
    tracks = json.load(open(f"{base}/now/tracks.json")) if os.path.exists(f"{base}/now/tracks.json") else {}; cart = np.full(shape, 1e9)
    lines = {r["name"]: (r["width"], tracks[r["name"]][::4] + tracks[r["name"]][-1:] if r["name"] in tracks else [q[:2] for q in r["points"]]) for r in plan.ROADS}
    for n, (wide, line) in lines.items():
        d = path(line) - wide / 2; road = np.minimum(road, d)
        if wide >= 4.4: cart = np.minimum(cart, d + wide / 2 - 2.0)
    paths = f"{base}/river-trods.json"
    if not os.path.exists(paths): raise SystemExit("STOP: river-trods.json is missing")
    paths = {n: [(q[0], q[2]) for q in v] for n, v in json.load(open(paths)).items()}
    for line in paths.values(): road = np.minimum(road, 3 * (path(line) - 0.45))
    with open(f"{base}/now/footpaths.txt", "w") as f:
        for n, (wide, line) in {**lines, **{n: (0.9, q) for n, q in paths.items()}}.items(): f.write(f"trod {n} {wide} " + " ".join(f"{q[0]:.2f} {q[1]:.2f}" for q in line) + "\n")
    if not os.path.exists(f"{base}/trods.json"): raise SystemExit("STOP: trods.json is missing (tool/trods.py makes it)")
    trods = json.load(open(f"{base}/trods.json"))
    with open(f"{base}/now/trod-plan.txt", "w") as f:
        for what, side in (("lane", "lanes"), ("trod", "lines")):
            for l in trods[side]: f.write(f"{what} {l['name']} {l['half'] if what == 'lane' else l['width']} " + " ".join(f"{q[0]:.2f} {q[1]:.2f}" for q in l["points"]) + "\n")
    with open(f"{base}/now/road-plan.txt", "w") as f:
        for n, (wide, line) in lines.items(): f.write(f"road {n} {wide} " + " ".join(f"{q[0]:.2f} {q[1]:.2f}" for q in line) + "\n")
        for n, y in plan.YARDS.items(): f.write(f"yard {n} " + " ".join(f"{q[0]} {q[1]}" for q in y["ring"]) + "\n")
        for n, g in plan.GATES.items():
            if g["width"] >= 2.4: f.write(f"gate {str(g['name']).replace(' ', '_')} {g['at'][0]} {g['at'][1]}\n")
        for n, at in (("crown_bridge", (0, 8)), ("pass_bridge", (8, -112))): f.write(f"bridge {n} {at[0]} {at[1]}\n")
    measured = f"{base}/roads.json"; side = f"{base}/now/road-lines.txt"
    if os.path.exists(measured):
        with open(side, "w") as f:
            for n, q in json.load(open(measured))["roads"].items(): f.write(n + " " + " ".join(f"{v:.3f}" for p in q for v in p) + "\n")
    elif os.path.exists(side): os.remove(side)
    soft = nd.gaussian_filter(h, 2.5); gz, gx = np.gradient(soft, 0.5); slope = np.hypot(gx, gz)
    least, band = float(os.environ.get("FORM_LEAST", "0.20")), float(os.environ.get("FORM_BAND", "10"))
    out = np.where(wall < band, least + 0.004 * wall, np.where(wall < 45, least + 0.004 * band + (wall - band) * (0.58 - least - 0.004 * band) / (45 - band), 0.58 + (wall - 45) * 0.011))
    size = np.where(inside, np.clip(0.24 + 0.02 * wall, 0, 0.40), out); size = np.minimum(size, 1.4 * least + 0.03 * np.maximum(road, 0) + 0.0025 * np.maximum(wall - 30, 0)); size = np.minimum(size, np.where((slope > 0.7) & (hard > 0.4), 0.5 + 0.0045 * np.maximum(wall - 20, 0), 99))
    water = f"{base}/water.json"
    if os.path.exists(water):
        beds = np.full(shape, 1e9)
        for q in json.load(open(water))["streams"].values():
            points = q["points"][::3] + q["points"][-1:]
            for a, b in zip(points, points[1:]):
                if abs(a["x"]) > 260 or abs(a["z"]) > 320: continue
                i0, i1 = sorted((int((a["x"] + 256) * 2), int((b["x"] + 256) * 2))); j0, j1 = sorted((int((a["z"] + 312) * 2), int((b["z"] + 312) * 2))); s = np.s_[max(j0 - 24, 0):j1 + 25, max(i0 - 24, 0):i1 + 25]; w = 0.5 * max(a["left"], a["right"])
                if beds[s].size: vx, vz = b["x"] - a["x"], b["z"] - a["z"]; t = np.clip(((x[s] - a["x"]) * vx + (z[s] - a["z"]) * vz) / max(1e-9, vx * vx + vz * vz), 0, 1); beds[s] = np.minimum(beds[s], np.hypot(x[s] - a["x"] - t * vx, z[s] - a["z"] - t * vz) - w)
        size = np.minimum(size, 0.28 + 0.05 * np.maximum(beds, 0) + 0.0012 * np.maximum(wall - 60, 0))
    size = np.minimum(size, 0.14 + 0.003 * np.maximum(wall - 85, 0) + 0.12 * np.maximum(cart, 0))
    front = ease(-20, -4, z) * ease(100, 80, np.abs(x)); close = np.where(inside, 9.0, 0.30 - 0.05 * front + 0.012 * np.maximum(wall - 42 - 30 * front, 0)); size = np.minimum(size, close)
    walks = f"{base}/ways.json"
    if not os.path.exists(walks): raise SystemExit("STOP: ways.json is missing")
    bare = np.ones(shape, bool)
    for q in json.load(open(walks))["ways"]:
        p = np.array([[k[0], k[1]] for k in q["points"]], float)
        if len(p) < 2: continue
        run = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]; t = np.arange(0, run[-1], 0.4); i, j = np.round((np.interp(t, run, p[:, 1]) + 312) * 2).astype(int), np.round((np.interp(t, run, p[:, 0]) + 256) * 2).astype(int); ok = (i >= 0) & (j >= 0) & (i < shape[0]) & (j < shape[1]); bare[i[ok], j[ok]] = False
    size = np.minimum(size, np.minimum(0.55 + 0.03 * np.maximum(nd.distance_transform_edt(bare) * 0.5 - 7, 0), 1.3))
    size = np.minimum(size, nd.minimum_filter(size, 5) + 0.12); nd.gaussian_filter(size, 1).astype("<f4").tofile(f"{base}/now/size.f32")
    from world import LAND
    K = {n: i for i, n in enumerate(LAND)}; w = {k: np.zeros(shape) for k in KINDS}
    near = 1 - ease(10, 42, wall); track = 1 - ease(0.0, 1.6, road); steep = ease(0.35, 0.8, slope); firm = ease(0.35, 0.7, hard); patch = nd.gaussian_filter(np.random.default_rng(5).normal(size=shape), 9); patch /= patch.std()
    w["rock"] = firm * (1 - 0.4 * near); w["scree"] = np.clip(scree * 1.3 + ease(0.55, 0.8, slope) * (1 - firm) * 0.4, 0, 1) * (1 - 0.6 * firm)
    lie = nd.gaussian_filter(np.maximum(scree, 0.0), 2) > 0.25; disc = np.hypot(*np.mgrid[-10:11, -10:11]) <= 10; low, top = np.where(lie, soft, 1e4)[::4, ::4], np.where(lie, soft, -1e4)[::4, ::4]
    low, top = nd.minimum_filter(low, footprint=disc), nd.maximum_filter(top, footprint=disc); low, top = (nd.zoom(np.where(np.abs(q) > 9e3, soft[::4, ::4], q), 4, order=1, grid_mode=False)[:shape[0], :shape[1]] for q in (low, top))
    low, top = (np.pad(q, ((0, shape[0] - q.shape[0]), (0, shape[1] - q.shape[1])), mode="edge") for q in (low, top)); reach = top - low; place = np.where(reach > 1, (soft - low) / np.maximum(reach, 1), 0.5); place = 0.5 + (place - 0.5) * ease(2, 6, reach)
    up = np.clip(nd.gaussian_filter((place if not lie.any() else place[tuple(nd.distance_transform_edt(~lie, return_distances=False, return_indices=True))]), 2), 0, 1); drift = nd.gaussian_filter(np.random.default_rng(381).normal(size=shape), 2.4); up = np.clip(up + 0.035 * drift / drift.std(), 0, 1); (up * 255).round().astype("u1").tofile(f"{base}/now/relief-scree-up.u8"); print(f"scree: {lie.sum() / 4:.0f} m2, small stones above {(lie & (up > 0.67)).sum() / 4:.0f}, large at the foot {(lie & (up < 0.33)).sum() / 4:.0f}")
    w["foot"] = np.where(inside, 0, near * ease(-0.7, 0.7, patch + 2.2 * (near - 0.45) + 1.2 * firm)) * (1 - 0.7 * w["scree"]); rest = np.clip(1 - w["rock"] - w["scree"] - w["foot"], 0, 1); yard = np.maximum(track, inside * 0.9)
    w["trod"] = rest * yard; w["turf"] = rest * (1 - yard)
    strength = np.ones(shape); strength = np.where(inside, 0.55 * ease(0, 1.0, wall - 1.6) + 0.12, 1.0) * (1 - 0.5 * track * (1 - inside * 0.4))
    patchy = nd.gaussian_filter(np.random.default_rng(8).normal(size=shape), 5) + 1.4 * nd.gaussian_filter(np.random.default_rng(9).normal(size=shape), 16); patchy /= patchy.std(); strength = strength * np.where(inside, 1, np.clip(np.exp(0.55 * patchy) * 0.9, 0.35, 1.5) * (1 + 0.15 * near))
    wet = np.isin(kind, [K["bed_shallow"], K["bed_deep"], K["bog"], K["mud"]]); strength = np.where(wet, 0.2, strength); strength = np.where(kind == K["road"], np.minimum(strength, 0.5), strength); strength = nd.gaussian_filter(strength, 1.2)
    total = np.maximum(sum(w.values()), 1e-6)
    for k in KINDS: (np.clip(nd.gaussian_filter(w[k] / total, 1.5) * strength * GAIN[k] / 4, 0, 1) * 255).astype("u1").tofile(f"{base}/now/relief-{k}.u8")
    a = 0.25 * 2.31 / np.maximum(size, 0.1) ** 2; print("maps: triangles wanted in the inner square", int(a.sum()), "least size", float(size.min()))

def fine(source, folder):
    os.makedirs(folder, exist_ok=True)
    for f in sorted(os.listdir(source)):
        if f.endswith(".f16"): np.fromfile(f"{source}/{f}", "<f2").astype("<f4").tofile(f"{folder}/{f[:-4]}.f32")
    print(len([f for f in os.listdir(folder) if f.endswith(".f32")]), "fine tiles in", folder)

if __name__ == "__main__":
    root = os.environ.get("FORM_BASE", os.path.abspath(".")); sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    if sys.argv[1] == "bank": bank(root + "/relief", sys.argv[2:])
    if sys.argv[1] == "maps": maps(root)
    if sys.argv[1] == "fine": fine(sys.argv[2], sys.argv[3])

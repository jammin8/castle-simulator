import json, os, sys, time
import numpy as np
from scipy import ndimage as nd
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ground14 as G
from ground14 import H, W, S, X, Z, X0, Z0, ease, dense, off, at, calm, rim, front
ROCK = ((93.5, 98, 9), (104, -69.5, 6))
FRONTS = ((52, 76, -62, -14), (-80, -44, -122, -98), (44, 78, -122, -98))
LANE = (-37, -11, 33, 55)

def noise(size, seed): f = nd.gaussian_filter(np.random.default_rng(seed).normal(size=(H, W)), size / S); return f / f.std()

def box(a, b, c, d, soft): return ease(a - soft, a, X) * ease(b + soft, b, X) * ease(c - soft, c, Z) * ease(d + soft, d, Z)

def rockgrid(path):
    q = np.load(path); out = {}
    for n, f in (("top", np.max), ("low", np.min), ("ctop", np.max), ("clow", np.min), ("chip", np.max)):
        a = q[n].astype(float)[:1000, :1072].reshape(500, 2, 536, 2); g = np.full((H, W), -99.0 if f is np.max else 99.0); g[264:764, 256:792] = f(a, axis=(1, 3)); out[n] = g
    return out

def edge(base):
    r = f"{base}/../../rock/r14/hand-in-3"; return np.maximum.reduce([3 - np.fromfile(f"{r}/crag-{s}-keep.u8", "u1").reshape(H, W) / 40.0 for s in ("south", "west", "east", "north")] + [3 - np.fromfile(f"{base}/../../../thirteen/rock/crag-rib-keep.u8", "u1").reshape(H, W) / 40.0])

def clean(p, a, c):
    w = np.hanning(121); f = np.abs(np.fft.rfft2(p * (w[:, None] * w[None]).astype("f4"))) ** 2; q = np.hypot(np.fft.fftfreq(121)[:, None], np.fft.rfftfreq(121)[None]); score = np.zeros(len(p))
    for lo, hi in ((0.08, 0.14), (0.14, 0.24), (0.24, 0.36), (0.36, 0.5)): m = (q >= lo) & (q < hi); v = f[:, m]; score = np.maximum(score, np.sort(v, 1)[:, -6:].sum(1) / v.sum(1) * m.sum() / 400)
    good = np.argsort(score)[:len(p) // (4 if c else 2)]; r = p[good]; return (nd.gaussian_filter(r, (0, 0.7, 0.7)) if c == 2 else r), a[good]

def quilt(h, need, path, wet, seed=1411, size=81, step=26):
    P = np.load(path); pool = {c: clean(P[f"p{c}"], P[f"a{c}"], c) for c in (0, 1, 2)}; rng = np.random.default_rng(seed); big = nd.gaussian_filter(h, 12); gz, gx = np.gradient(big, S); slope = np.degrees(np.arctan(np.hypot(gx, gz))); turn = np.arctan2(gz, gx); r = size // 2; q = np.arange(-r, r + 1); v, u = np.meshgrid(q, q, indexing="ij"); win = np.cos(np.pi * q / (size + 1)) ** 2; win = win[:, None] * win[None]; top = np.zeros((H + 2 * r, W + 2 * r)); w2 = np.zeros_like(top); w1 = np.zeros_like(top)
    for i in range(0, H + step, step):
        for j in range(0, W + step, step):
            a, b = min(H - 1, max(0, i + int(rng.integers(-6, 7)))), min(W - 1, max(0, j + int(rng.integers(-6, 7)))); s = np.s_[max(0, a - r):a + r + 1, max(0, b - r):b + r + 1]
            if need[s].max() < 0.02: continue
            g = slope[a, b] + rng.normal() * 1.5; c = 0 if g > 24 else 1 if g > 12.5 else 2; D, A = pool[c]; k = int(rng.integers(len(D))); f = 1 if rng.random() < 0.5 else -1; t = turn[a, b]; along, side = u * np.cos(t) + v * np.sin(t), f * (-u * np.sin(t) + v * np.cos(t)); o = A[k]; y = along * np.cos(o) - side * np.sin(o); z = along * np.sin(o) + side * np.cos(o); d = nd.map_coordinates(D[k], [z + 60, y + 60], order=1, mode="reflect"); m = np.s_[a:a + size, b:b + size]; top[m] += win * d; w2[m] += win ** 2; w1[m] += win
    c = np.s_[r:r + H, r:r + W]; return top[c] / np.sqrt(np.maximum(w2[c], 1e-6)), slope

def level(p, most, gap=0.1):
    y = p[:, 2]; s = np.arange(len(y)) * gap; up, lo = y.copy(), y.copy()
    for q in (slice(None), slice(None, None, -1)):
        a, b = up[q], lo[q]
        for i in range(1, len(y)): a[i] = min(a[i], a[i - 1] + most * gap); b[i] = max(b[i], b[i - 1] - most * gap)
    return (up + lo) / 2

def tread(h, way, spots, step=0.36, half=None, reach=6.0, bar=None, cap=1.2):
    p = dense(way["points"], 0.1); inn = (np.abs(p[:, 0]) < 255) & (p[:, 1] > -311) & (p[:, 1] < 263); p = p[inn]; pick = np.zeros(len(p), bool)
    for x, z in spots: pick |= np.hypot(p[:, 0] - x, p[:, 1] - z) < reach
    lab, n = nd.label(pick); half = half or way["width"] / 2 + 0.2; first = h
    for k in range(1, n + 1):
        q = p[lab == k].copy(); 
        if len(q) < 12: continue
        q[:, 2] = nd.gaussian_filter1d(at(h, q[:, 0], q[:, 1]), 2, mode="nearest"); q[:, 2] = level(q, step / 0.5); s = np.minimum(np.arange(len(q)), np.arange(len(q))[::-1]) * 0.1; d, y = off(q, 5); _, e = off(np.c_[q[:, :2], ease(0, 0.8, s)], 5); g = np.maximum(d - half, 0); new = np.clip(h, y - 1.3 * g, y + 1.6 * g); m = (d < 4.5) if bar is None else (d < 4.5) & ~bar; new = np.clip(new, h - cap * ease(3.6, 1.2, d), h + cap * ease(3.6, 1.2, d)); h = np.where(m, h + (new - h) * e, h)
    print(f"treads {way['id']}: {n} stretches, cut {(first - h).max():.2f}, filled {(h - first).max():.2f} m"); return h

def bank(h, path, road):
    first = h; J = json.load(open(path)); acc, hold = np.zeros((H, W)), np.zeros((H, W), bool); r, c = np.nonzero((X > -30) & (X < 45) & (Z > 8) & (Z < 60)); r0, r1, c0, c1 = r.min(), r.max() + 1, c.min(), c.max() + 1; s = np.s_[r0:r1, c0:c1]; base = nd.zoom(h[s], 1, order=1); total = np.zeros_like(base); Gx, Gz = J["gate"]["at"][0], J["gate"]["at"][1]; ax, az = J["gate"]["along_road"]; n = 5
    for u in (np.arange(n) - (n - 1) / 2) / n:
        for v in (np.arange(n) - (n - 1) / 2) / n:
            x, z = X[s] + u * S, Z[s] + v * S; g = nd.map_coordinates(h, [(z - Z0) / S, (x - X0) / S], order=1); y = g.copy(); rd = nd.map_coordinates(road, [(z - Z0) / S, (x - X0) / S], order=1); ok = (rd > 3.05) & ~((np.abs((x - Gx) * az - (z - Gz) * ax) < J["gate"]["keep_free_each_side"]) & (np.abs(z - Gz) < 8))
            for b in J["banks"]:
                p = dense7([(q["x"], q["z"], q["top"], q["slope_out"], *q["inside"], q["s"]) for q in b["points"]]); d, i = cKDTree(p[:, :2]).query(np.stack([x, z], -1), distance_upper_bound=6); on = np.isfinite(d); q = p[np.minimum(i, len(p) - 1)]; o = (x - q[..., 0]) * q[..., 4] + (z - q[..., 1]) * q[..., 5]; end = ((i == 0) | (i >= len(p) - 1)) & on; a = np.where(end, np.sqrt(np.maximum(d ** 2 - o ** 2, 0)), 0); top = np.where(o >= 0, q[..., 2] - np.maximum(o - b["top_width"], 0) * b["slope_in"], q[..., 2] - J["outside_shoulder"] * ease(0, 0.3, -o) + o * q[..., 3]) - a; D = b["drain"]; f = np.array(sorted(D["floor"])); gap = on & (np.abs(q[..., 6] - D["s"]) < D["gap"] / 2) & (np.abs(o) < 4) & (o >= f[0, 0]) & (o <= f[-1, 0]); y = np.where(ok & on & ~gap, np.maximum(y, top), y); y = np.where(ok & gap, np.minimum(g, np.interp(o, f[:, 0], f[:, 1])), y)
            total += y - g
    h = h.copy(); h[s] += total / n ** 2
    print(f"bank: {np.maximum(h - first, 0).sum() / 4:.0f} m3, most {(h - first).max():.2f} m, drain cut {(first - h).max():.2f}"); return h, np.abs(h - first) > 0.02

def dense7(P, gap=0.05): p = np.asarray(P, float); s = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]; t = np.linspace(0, s[-1], int(s[-1] / gap)); return np.stack([np.interp(t, s, p[:, k]) for k in range(p.shape[1])], 1)

def within(o):
    c = np.zeros((H, W), bool); a = np.asarray(o, float)[:, :2]
    for (x0, z0), (x1, z1) in zip(a, np.roll(a, -1, axis=0)):
        if z0 != z1: c ^= ((z0 > Z) != (z1 > Z)) & (X < (x1 - x0) * (Z - z0) / (z1 - z0) + x0)
    return c

def water(h, W_, race, shy):
    first = h; T = [(q["x"], q["z"], q["surface"], q["bed"], q["left"], q["right"]) for q in W_["streams"]["thread"]["points"]]; p = np.array(T); p = p[(p[:, 0] < 93.0) & (p[:, 0] > 89.5)]
    for q, up in ((p, 0.12), (np.array([(a["x"], a["z"], a["surface"], a["bed"], a["left"], a["right"]) for a in race["points"]]), 0.1)):
        r = dense7(q); d, i = cKDTree(r[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=4); on = np.isfinite(d); g = r[np.minimum(i, len(r) - 1)]; w = np.maximum(g[:, 4], g[:, 5]); y = h.ravel().copy(); end = np.minimum(np.minimum(i, len(r) - 1), len(r) - 1 - np.minimum(i, len(r) - 1)) * 0.05; bed = on & (d < w + 0.5); y[bed] = np.minimum(y[bed], g[bed, 3] + 0.75 * np.maximum(d[bed] - w[bed] * 0.55, 0)); side = on & (d >= w + 0.05) & (d < w + 3.2) & (end > 0.3) & shy.ravel(); y[side] = np.maximum(y[side], np.minimum(g[side, 2] + up - 0.45 * np.maximum(d[side] - w[side] - 0.4, 0), y[side] + 0.9)); h = y.reshape(H, W)
    pool = min(W_["still"], key=lambda q: np.hypot(q["at"][0] + 98.6, q["at"][1] + 85)); o = np.array(pool["outline"]); ring = off(dense7(np.c_[o, o[:, 0] * 0].tolist() + [[*o[0], 0]])[:, :2], 4)[0]; wet = within(o); m = ~wet & (ring < 1.6) & (np.hypot(X + 100.3, Z + 85.6) < 2.6); h = np.where(m, np.maximum(h, 21.85 - np.maximum(ring - 1.0, 0) * 0.5), h)
    print(f"water: cut most {(first - h).max():.2f}, banks raised most {(h - first).max():.2f} m, {(np.abs(h - first) > .01).sum() / 4:.0f} m2"); return h

def ditch(h, base, e):
    r = f"{base}/../../rock/r14"; a, b = (np.fromfile(f"{r}/{n}", "<f4").reshape(-1, 1041).astype(float)[16:16 + H, 8:8 + W] for n in ("front14-fine.f32", "front14-ditch-edge.f32")); d = b - a; m = ease(-48, -46, X) * ease(58, 56, X) * (1 - ease(1.5, 2.5, X) * ease(14.5, 13.5, X)); d = np.where((Z > -125) & (Z < -100), d, 0) * m; print(f"ditch edge: {d.min():.2f} to {d.max():.2f} m, {(np.abs(d) > .02).sum() / 4:.0f} m2"); return h + d, np.abs(d) > 0.02

def meet(h, R, e, bar):
    under = (R["ctop"] > h - 0.05) & (R["clow"] < h - 0.05); left = np.where(under, R["clow"], np.inf); seen = np.maximum(R["top"], R["chip"]); low = np.where(under, np.maximum(left, np.where(seen > -90, seen, -99)), h); zone = np.maximum.reduce([box(*q, 5) for q in FRONTS]); zone = ease(0.25, 0.75, zone + 0.12 * noise(1.5, 41) * (zone > 0) * (zone < 1)); under &= zone > 0.02; rimc = nd.binary_dilation(under) & ~under; drop = np.where(rimc, h - nd.minimum_filter(np.where(under, low, h), 3), 0); face = drop > 0.35; i = nd.distance_transform_edt(~under, return_indices=True); d, k = i[0] * S, i[1]; y = low[k[0], k[1]] + 0.15 + 1.15 * np.maximum(d - 0.5, 0); go = (d < 6) & ~under & ~bar; new = np.where(go, np.minimum(h, y), h); new = h + (new - h) * zone; print(f"rock front: {face.sum() / 4:.0f} m2 of rim stood over 0.35 m above the cut, ground taken down {(h - new).max():.2f} m, {(h - new).sum() / 4:.0f} m3"); return new, under

def after(base):
    t0 = time.time(); old = f"{base}/old"; now = f"{base}/base"; rd = lambda n: np.fromfile(f"{old}/{n}", "<f4").reshape(H, W).astype(float); ways = {w["id"]: w for w in json.load(open(f"{base}/ways.json"))["ways"]}; h0 = rd("inner.f32"); kind = np.fromfile(f"{old}/inner-kind.u8", "u1").reshape(H, W).copy(); lane = box(*LANE, 0.5) > 0.5; earth = lane & np.isin(kind, [0, 1, 2, 3, 4, 17]); kind[earth] = np.where(noise(1.2, 3)[earth] > 0.2, 7, 8); os.makedirs(f"{base}/new", exist_ok=True)
    R = rockgrid(f"{base}/fit/rock.npz"); e = edge(base); lines = G.tracks(json.load(open(f"{old}/tracks.json")), ways); h = G.floor(h0); g, dit = ditch(h, base, e); h = g
    kind.tofile(f"{base}/fit/kind.u8"); k, ks, walk, far = hold(base, ways, kind, e); wide = {"crown": 6.5, "mill": 4.5, "pass": 5.0, "west": 1.9, "east": 2.7}; crown = off(np.array(json.load(open(f"{base}/roads.json"))["roads"]["crown"])[:, :2], 8)[0]
    p = dense(ways["ridge-path"]["points"], 0.1); d, y = off(p, 4); end = ease(0, 1.5, Z) * ease(12, 10.5, Z) * ease(-118, -117, X) * ease(-108, -109, X); q = np.maximum(d - 0.8, 0); h = h + (np.clip(h, y - 1.4 * q, y + 1.3 * q) - h) * end * (d < 4)
    slope = np.degrees(np.arctan(np.hypot(*np.gradient(nd.gaussian_filter(h, 6), S)))); f = front(); power = np.maximum(0.08 + 0.92 * ease(7, 14, slope), 0.9 * box(-45, 60, 24, 150, 8)); path = 1 - ease(0.1, 1.6, walk); near = np.maximum(k, 0.8 * path); u = calm(h, near, power, size=40); c = u - h; c = np.where(np.abs(c) > 0.7, np.sign(c) * (0.7 + 0.9 * np.tanh((np.abs(c) - 0.7) / 0.9)), c); u = h + c; smooth = u; smooth.astype("<f4").tofile(f"{base}/fit/smooth.f32"); print(f"dunes: {time.time() - t0:.0f} s")
    damp = nd.gaussian_filter(np.fromfile(f"{old}/inner-damp.u8", "u1").reshape(H, W) / 255.0, 4); swamp = nd.gaussian_filter((np.fromfile(f"{old}/mask-wet-ground.u8", "u1").reshape(H, W) > 0).astype(float), 5); wet = np.clip(0.7 * damp + 0.6 * swamp, 0, 1); knoll = np.clip((nd.gaussian_filter(h, 6) - nd.gaussian_filter(h, 30)) / 0.5, 0, 1)
    r, sl = quilt(smooth, 1 - ks, f"{base}/fit/patch.npz", wet); gentle = 1 - ease(9, 16, sl); r = r - 0.65 * nd.gaussian_filter(r, 2.6) * gentle * box(-45, 60, 24, 150, 10); lanes = 1 - 0.75 * (1 - ease(1, 8, walk)); mix = np.clip(0.55 + 1.15 * wet - 0.45 * knoll + 0.22 * noise(9, 21) + 0.14 * noise(3.5, 22), 0.12, 1.9) * lanes; r = r * (1 + gentle * (mix - 1)); out = ease(65, 110, far) * ease(10, 16, sl); hp = r - nd.gaussian_filter(r, 2.0); r = r * (1 + 0.15 * out) + hp * (0.25 * ease(16, 24, sl) + 0.9 * out); amp = (1 - ks) * (1 - 0.85 * path); h1 = smooth + 0.95 * r * amp
    fade = np.minimum(ease(28.5, 50, rim() + 5 * noise(5, 31) * ease(30, 36, rim())), 1); h2 = h + (h1 - h) * fade; h = np.where(rim() <= 28, h0, h + (h2 - h) * ease(1, 0.9, k)); print(f"detail: {time.time() - t0:.0f} s")
    top_ = box(*LANE, 1) * ease(0.05, 0.25, h0 - nd.gaussian_filter(h0, 6)); h = h + np.maximum(h0 - h, 0) * top_
    fixed = (k >= 1) & ~dit; wallfoot = far < 1.2; h, under = meet(h, R, e, (walk < 0.3) | wallfoot | (kind == 14) | (kind == 15) | (rim() <= 28))
    J = json.load(open(f"{base}/water.json")); race = json.load(open(f"{base}/../../farm/race14.json")); h = water(h, J, race, off(dense(ways['crag-stream-path']['points'], 0.2)[:, :2], 4)[0] > 1.3); h = climb(h, np.array(json.load(open(f'{base}/roads.json'))['roads']['crown'])[:, :2]); h, bk = bank(h, f"{base}/../../farm/bank14.json", crown)
    bar = (rim() <= 28) | wallfoot | (np.hypot(X - 103, Z + 69) < 5)
    for n, s in J['streams'].items(): q = dense7([(a['x'], a['z'], max(a['left'], a['right'])) for a in s['points']], 0.2); dd, ii = cKDTree(q[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=6); bar |= (dd < q[np.minimum(ii, len(q) - 1), 2] * 0.85).reshape(H, W)
    h = tread(h, ways["over-west"], [(-63.8, -168.2), (-63.2, -166.9)] + high(h, ways['over-west'], 0.42), 0.34, reach=4, bar=bar); h = tread(h, ways["over-east"], high(h, ways["over-east"], 1.0), 0.95, reach=2.5, bar=bar); h = tread(h, ways["crag-path"], [(101, -43.5), (99, -40), (97, -47)] + high(h, ways['crag-path'], 0.44), 0.36, bar=bar)
    g = ward(h, f'{base}/fit/built.npz', ways); kind[(np.abs(g - h) > 0.05) & np.isin(kind, [0, 1])] = 7; h = g
    home = within(np.loadtxt(f'{base}/old/ring.txt')) | (far < 1.3); h = np.where(home, h, ruts(h, base, kind))
    for _ in range(3):
        found = new_steps(h, h0, ways)
        if not found: break
        for n, s in found.items(): h = tread(h, ways[n], s, 0.37, reach=4, bar=bar, cap=0.8)
    new_steps(h, h0, ways)
    h = h.astype("<f4"); c = h - h0; h.tofile(f"{base}/new/inner.f32"); json.dump(lines, open(f"{base}/new/tracks.json", "w")); kind.tofile(f"{base}/new/inner-kind.u8"); k.astype("<f4").tofile(f"{base}/new/keep.f32"); J["streams"]["race"] = dict(points=race["points"]); json.dump(J, open(f"{base}/new/water.json", "w"))
    for n in ("inner-bare.f32", "shaped.f32"): (rd(n) + c).astype("<f4").tofile(f"{base}/new/{n}")
    print(f"ground: {(np.abs(c) > .02).sum() / 4:.0f} m2 changed, {c.min():.2f} to {c.max():.2f} m, cut {np.maximum(-c, 0).sum() / 4:.0f}, filled {np.maximum(c, 0).sum() / 4:.0f} m3; {time.time() - t0:.0f} s")

def ruts(h, base, kind):
    first = h
    for n, deep in (("crown", 0.035), ("mill", 0.03), ("pass", 0.03), ("east", 0.03), ("west", 0.0)):
        q = np.array(json.load(open(f"{base}/roads.json"))["roads"][n]); s = np.arange(len(q)) * 0.5; m = nd.gaussian_filter1d(np.random.default_rng(77 + len(q)).normal(size=len(q)), 8); m = 1 + 0.45 * m / m.std(); t = np.gradient(q[:, :2], axis=0); t /= np.maximum(np.hypot(*t.T), 1e-6)[:, None]; d, i = cKDTree(q[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=4.5); on = np.isfinite(d); i = i[on]; o = (X.ravel()[on] - q[i, 0]) * -t[i, 1] + (Z.ravel()[on] - q[i, 1]) * t[i, 0]; g = lambda c, a: np.exp(-((o - c - a) / 0.3) ** 2); y = h.ravel().copy(); w = deep * np.clip(m[i], 0.3, 2); main = g(q[i, 4], 0.7) + g(q[i, 4], -0.7) - 0.6 * g(q[i, 4], 0); two = q[i, 6] * (g(q[i, 5], 0.7) + g(q[i, 5], -0.7)); y[on] -= w * np.clip(main + two, -0.6, 1.2) * (rim().ravel()[on] > 28); h = y.reshape(H, W)
    print(f"ruts: {(first - h).max():.3f} m deep more at most"); return h

def ward(h, path, ways):
    q = np.load(path); low, flat = q["low"].astype(float), q["flat"]; yard = np.maximum.reduce([within(r) for r in ([[-46, -7], [-15, -5], [-15, -46.5], [-26, -43], [-49, -42]], [[-15, -6], [15, -7], [15, -46.5], [-15, -46.5]], [[15, -7], [42, -9], [50, -40], [26, -42], [15, -46.5]])]); yard &= nd.binary_opening(h < 14.4, iterations=1) | flat; wall = (low < 90) & ~flat; s = np.s_[430:624, 396:624]; f0 = h[s]; open_ = (yard & ~wall)[s]; near = nd.distance_transform_edt(~flat) * S; keep_ = np.minimum.reduce([off(dense(ways[n]['points'], 0.2)[:, :2], 6)[0] for n in ('west-ramp', 'east-ramp', 'crown-road', 'west-road', 'east-road')]); lip = (nd.binary_dilation(flat, iterations=1) | (keep_ < 2.2))[s]; w = np.where(lip, 50.0, 0.012); near = np.minimum(near, np.maximum(keep_ - 1.6, 0)); u = f0.copy(); m = open_.astype(float); P = np.pad(m, 1); n = P[:-2, 1:-1] + P[2:, 1:-1] + P[1:-1, :-2] + P[1:-1, 2:]
    for _ in range(3000): v = np.pad(u * m, 1); u = np.where(open_, (w * f0 + v[:-2, 1:-1] + v[2:, 1:-1] + v[1:-1, :-2] + v[1:-1, 2:]) / (w + n), u)
    d = np.where(open_, np.clip(u - f0, -1.9, 0.15), 0) * (keep_[s] > 1.8); d = d + nd.gaussian_filter(np.random.default_rng(9).normal(size=d.shape), 3) * 0.12 * open_ * ease(0.6, 2, near[s]); i = nd.distance_transform_edt(~open_, return_indices=True, return_distances=True); g = f0 + d; edge_ = g[i[1][0], i[1][1]]; cap = np.where((wall & yard & (keep_ > 3))[s] & (i[0] < 6), np.minimum(f0, edge_), g); foot = nd.minimum_filter(np.where(wall, low, 99), 3)[s]; cap = np.where((foot < 90) & (cap < foot + 0.15), np.minimum(f0, np.maximum(cap, foot + 0.15)), cap); new = h.copy(); new[s] = cap; d = new - h
    swell = lambda f: np.quantile(np.abs(f - (np.roll(f, 4, 1) + np.roll(f, -4, 1)) / 2)[yard & ~wall & (near > 2.2)], (0.5, 0.9, 0.95)).round(3); print(f"ward: swell over 4 m {swell(h)} to {swell(new)}, cut {-d.min():.2f}, filled {d.max():.2f}, {(np.abs(d) > .02).sum() / 4:.0f} m2"); return new

def climb(h, line, most=0.122, half=4.2, z0=14, z1=64):
    q = dense7(np.c_[line, line[:, 0] * 0], 0.1); q = q[(q[:, 1] > z0) & (q[:, 1] < z1) & (np.abs(q[:, 0]) < 40)]; n = np.gradient(q[:, :2], axis=0); n /= np.hypot(*n.T)[:, None]; v = np.mean([at(h, q[:, 0] - n[:, 1] * o, q[:, 1] + n[:, 0] * o) for o in np.linspace(-2.5, 2.5, 11)], 0); y = nd.gaussian_filter1d(level(np.c_[q[:, :2], nd.gaussian_filter1d(v, 6, mode="nearest")], most), 12, mode="nearest"); s = np.minimum(np.arange(len(q)), np.arange(len(q))[::-1]) * 0.1; e = ease(0, 5, s); d, i = cKDTree(q[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=half + 3); on = np.isfinite(d); g = h.ravel().copy(); i = i[on]; w = ease(half + 2.8, half, d[on]) * e[i]; local = v[i]; fine = np.clip(h - nd.gaussian_filter(h, 2.2), -0.12, 0.12); O = np.arange(-7.5, 7.6, 0.25); sheet = np.stack([at(fine, q[:, 0] - n[:, 1] * c, q[:, 1] + n[:, 0] * c) for c in O], 1); sheet = nd.gaussian_filter1d(sheet, 35, axis=0, mode='nearest'); off_ = (X.ravel()[on] - q[i, 0]) * -n[i, 1] + (Z.ravel()[on] - q[i, 1]) * n[i, 0]; fine = nd.map_coordinates(sheet, [i, (off_ + 7.5) / 0.25], order=1); flat = y[i] + 0.15 * np.clip(g[on] - fine - local, -0.6, 0.6) + 1.0 * fine; new = g[on] + (flat - g[on]) * w; g[on] = new; g = g.reshape(H, W)
    print(f"crown road: line slope {100 * np.abs(np.gradient(v, 0.1)).max():.0f} to {100 * np.abs(np.gradient(v + (y - v) * e, 0.1)).max():.0f} %, moved {(h - g).max():.2f} down, {(g - h).max():.2f} up"); return g

def high(h, way, most):
    q = dense(way["points"], 0.1); m = (np.abs(q[:, 0]) < 255) & (q[:, 1] > -311) & (q[:, 1] < 263); q = q[m]; v = at(h, q[:, 0], q[:, 1]); s = np.flatnonzero(np.abs(v[5:] - v[:-5]) > most); out = []
    for i in s:
        if not out or np.hypot(out[-1][0] - q[i, 0], out[-1][1] - q[i, 1]) > 1: out.append((q[i, 0], q[i, 1])); print(f"  {way['id']} {abs(v[i + 5] - v[i]):.2f} at {q[i, 0]:.1f}, {q[i, 1]:.1f}")
    return out

def new_steps(h, h0, ways):
    found = {}
    for w in ways.values():
        if len(w["points"]) < 2: continue
        q = dense(w["points"], 0.1); m = (np.abs(q[:, 0]) < 255) & (q[:, 1] > -311) & (q[:, 1] < 263); a, b = (np.abs(v[5:] - v[:-5]) * m[5:] for v in (at(h0, q[:, 0], q[:, 1]), at(h, q[:, 0], q[:, 1]))); o = nd.maximum_filter1d(a, 41); t = (b > 0.45) & (b > o + 0.03) & (w['id'] not in ('pass-road', 'crown-road', 'west-ramp', 'east-ramp')); l, n = nd.label(nd.binary_dilation(t, iterations=8))
        for i in range(1, n + 1): z = np.flatnonzero(l == i); z = z[z < len(b)]; v = z[b[z].argmax()]; found.setdefault(w['id'], []).append(tuple(q[v, :2])); print(f"  NEW STEP {w['id']} {b[v]:.2f} at {q[v, 0]:.1f}, {q[v, 1]:.1f}")
    return found

def hold(base, ways, kind, e):
    keep = G.hold; path = f"{base}/base/now/inner-kind.u8"; import shutil; tmp = f"{base}/fit/tmp"; os.makedirs(f"{tmp}/now", exist_ok=True)
    for f in ("inner-hard.u8", "inner-depth.u8", "made.u8", "ring.txt", "brook.json"): shutil.copy(f"{base}/old/{f}", f"{tmp}/now/{f}")
    kind.tofile(f"{tmp}/now/inner-kind.u8")
    for f in ("ways", "plan", "water", "places"): shutil.copy(f"{base}/{f}.json", f"{tmp}/{f}.json")
    lane = box(*LANE, 0.5) > 0.5
    for f, v in (("inner-hard.u8", 0), ("inner-depth.u8", 30)): q = np.fromfile(f"{tmp}/now/{f}", "u1").reshape(H, W); q[lane] = np.minimum(q[lane], 40) if v == 0 else np.maximum(q[lane], v); q.tofile(f"{tmp}/now/{f}")
    crag = np.where(e > 0.5, 0.0, 99.0); G.DITCH = (900, 901, 900, 901); G.EDGE = 20.0; G.FAR = False; G.FOOT = 1.3; g0 = np.fromfile(f'{base}/old/inner.f32', '<f4').reshape(H, W).astype(float); G.STEEP = ease(37, 44, np.degrees(np.arctan(np.hypot(*np.gradient(nd.gaussian_filter(g0, 4), S))))); full = json.load(open(f"{base}/places.json")); k, walk, far = keep(tmp, ways, crag, 0.0); json.dump([q for q in full if q.get("owner") not in ("forest", "terrain", "geology")], open(f"{tmp}/places.json", "w")); was, G.OLD = G.OLD, (); soft = keep(tmp, ways, crag, 0.0)[0]; G.OLD = was; stiffer = ease(-0.4, 0.5, e); soft = np.maximum(soft, stiffer); k = np.maximum(k, ease(-0.4, 0.5, e))
    for x, z, r in ROCK: k = np.maximum(k, 1 - ease(r, r + 5, np.hypot(X - x, Z - z)))
    lanes = off(dense(ways["sunk-lane"]["points"], 0.2)[:, :2], 4)[0]; mid = (1 - ease(1.0, 1.8, lanes)) * lane; return np.maximum(k, mid), np.maximum(np.maximum(soft, 0.45 * k), mid), walk, far

if __name__ == "__main__": after(os.path.abspath(sys.argv[1]))

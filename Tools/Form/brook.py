import json, os
import numpy as np
from scipy import ndimage as nd
from scipy.spatial import cKDTree

H, W = 1153, 1025
Z, X = np.mgrid[0:H, 0:W] * 0.5
X -= 256
Z -= 312
POOL = dict(at=(-21.7, 1.6), radius=1.7, floor=3.25, level=4.0, lip=(-21.7, -1.9))
HEAP = dict(at=(-10.25, -106.8), top=15.5)
FILL = dict(z=(-29.0, -19.0), deep=2.6, reach=5.2, fade=3.2)
COURSE = [(-21.7, 1.6, 3.98), (-21.9, 4, 3.88), (-21.8, 7, 3.6), (-21.5, 10, 3.25), (-20.8, 14, 2.7), (-20.2, 18, 2.25), (-19.8, 21.5, 2.0), (-18.4, 25, 1.94), (-15.6, 28.5, 1.88), (-11.5, 31.5, 1.82), (-7.6, 34.6, 1.76), (-6.2, 38, 1.7), (-6.8, 42, 1.62), (-7, 46, 1.52), (-5.8, 50, 1.4), (-5, 54, 1.28), (-5.0, 57.0, 1.22), (-5.0, 58.0, 1.2), (-5.0, 59.0, 1.18), (-5.0, 60.0, 1.16), (-5.0, 61.0, 1.14), (-5.4, 64.2, 1.02), (-8, 66.6, 0.9), (-12.5, 67.6, 0.7), (-16.5, 67, 0.4), (-19, 66.4, 0), (-21.4, 66.2, -0.6), (-23.4, 66.8, -0.87)]
NOTCH = [(-20.6, 54.0, -0.8), (-21.4, 57, -0.815), (-22, 61, -0.83), (-23.4, 66.8, -0.87), (-25.6, 71, -0.92), (-29.5, 75.8, -1.0), (-35, 78.4, -1.08), (-40, 78.8, -1.16), (-43.5, 80.2, -1.22), (-46, 82, -1.3)]
WASH = [(-18, 36.4, -0.45), (-17.2, 40, -0.52), (-15.4, 44, -0.6), (-16.6, 48, -0.7), (-18.4, 51.4, -0.8), (-18.8, 53.8, -0.9)]
RAVINE = [(-65.9, -49, 4.56), (-65.7, -47.6, 4.46), (-65.2, -46.2, 4.34), (-64.6, -45, 4.22), (-64, -43.8, 4.1), (-63.2, -42.6, 3.98), (-62.7, -41.4, 3.87), (-62.8, -40.4, 3.8), (-63.6, -39, 3.72), (-64, -37.5, 3.6), (-63.6, -35.8, 3.48), (-62.4, -34.6, 3.36), (-61.4, -33.4, 3.3)]
SILT = [(-15.8, 47.0, 1.27, 3.6), (-24.0, 44.5, 1.5, 2.2)]
FLOOR = dict(low=-0.96, high=-0.45, bend=True, wash=False, bank=0.95)


def ease(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def swift(size, seed):
    q = nd.gaussian_filter(np.random.default_rng(seed).normal(size=(H, W)), size / 0.5 / 2)
    return q / q.std()


def dense(line, step=0.25):
    line = np.asarray(line, float)
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(line[:, :2], axis=0).T))]
    q = np.arange(0, s[-1] + step, step)
    return np.stack([np.interp(q, s, line[:, k]) for k in range(line.shape[1])], 1)


def near(line, reach):
    d, i = cKDTree(line[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=reach)
    d, i = d.reshape(H, W), np.minimum(i, len(line) - 1).reshape(H, W)
    return np.where(np.isfinite(d), d, 99.0), line[i, 2]


def pool(h):
    (x, z), (lx, lz) = POOL["at"], POOL["lip"]
    old = h
    d = np.hypot((X - x) / 1.15, Z - z) + 0.18 * swift(1.6, 31)
    bowl = POOL["floor"] + 0.75 * ease(0.5, POOL["radius"], d) + 1.6 * np.maximum(d - POOL["radius"], 0)
    h = np.where(d < POOL["radius"] + 2.2, np.minimum(h, bowl), h)
    t = ease(lz, z - 0.8, Z)
    side = np.abs(X - lx) + 0.12 * swift(1.2, 32)
    chute = 10.15 + (POOL["level"] - 10.15) * t ** 0.8 + 2.2 * np.maximum(side - 0.55, 0)
    h = np.where((Z > lz) & (Z < z) & (side < 3), np.minimum(h, chute), h)
    return np.where(Z <= lz + 0.05, old, h)


def course(h):
    line = dense(COURSE)
    line[:, :2] = nd.gaussian_filter1d(line[:, :2], 3, axis=0, mode="nearest")
    d, bed = near(line, 5)
    wide = 0.5 + 0.12 * swift(4, 33)
    side = bed + np.where(d < wide, 0, (d - wide) * (0.85 + 0.12 * swift(5, 34)))
    out = np.where(d < 4.5, np.minimum(h, side), h)
    bank = bed + 0.38 - 0.7 * np.maximum(d - 1.5, 0)
    ford = ease(0, 1.5, FORD)
    return np.where((d > wide + 0.25) & (d < 3) & (ford > 0), np.maximum(out, np.minimum(bank, out + 0.6 * ford)), out), line, d


def gully(h, line, seed, wide=0.5, steep=1.3):
    line = dense(line)
    line[:, :2] = nd.gaussian_filter1d(line[:, :2], 4, axis=0, mode="nearest")
    d, bed = near(line, 6)
    half = wide + 0.14 * swift(3.5, seed)
    e = np.maximum(d - half, 0)
    side = bed + e * (steep + 0.22 * swift(4.5, seed + 1)) + 0.05 * swift(1.2, seed + 2) * np.minimum(e, 1)
    return np.where(d < 5.5, np.minimum(h, side), h), line, d


def heap(h):
    x, z = HEAP["at"]
    d = np.hypot((X - x) / 1.25, Z - z) + 0.22 * swift(1.8, 35)
    pile = HEAP["top"] - 0.12 * d * d / (0.35 + 0.25 * d) - 0.5 * np.maximum(d - 1.2, 0)
    return np.maximum(h, np.where(d < 7, pile, -99)), d


def fill():
    import plan
    line = np.array(plan.WALLS[5]["line"], float)
    x = np.interp(Z, line[::-1, 1] if line[0, 1] > line[-1, 1] else line[:, 1], line[::-1, 0] if line[0, 1] > line[-1, 1] else line[:, 0])
    a, b = FILL["z"]
    across = ease(FILL["reach"] + FILL["fade"], FILL["reach"], np.abs(X - x))
    along = ease(a - 1.6, a + 1.0, Z) * ease(b + 1.6, b - 1.0, Z)
    return FILL["deep"] * across * along * (1 + 0.04 * np.clip(swift(3, 36), -2, 2))


def floor(h, way, run):
    s = np.arange(len(way)) * 0.25
    find = lambda x, z: int(np.hypot(way[:, 0] - x, way[:, 1] - z).argmin())
    a, b = find(-18, 36.4), find(-20.6, 54)
    up, down = min(a, b), max(a, b)
    ends = (FLOOR["high"], FLOOR["low"]) if a < b else (FLOOR["low"], FLOOR["high"])
    y = np.interp(s, [s[up], s[down]], ends) + 0.05 * np.sin(s * 1.1) + 0.04 * np.sin(s * 0.47 + 1)
    d, i = cKDTree(way[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=9)
    d, i = np.where(np.isfinite(d), d, 99.0).reshape(H, W), np.minimum(i, len(way) - 1).reshape(H, W)
    out = np.where(d < 2.4, np.maximum(h, y[i]), h)
    if FLOOR["bend"]:
        inner = (i > up) & (i < down)
        out = np.where(inner & (d < 5), np.minimum(out, y[i] + (1.75 + 0.2 * swift(5, 51)) * np.maximum(d - 0.95 - 0.12 * swift(3, 52), 0)), out)
    north = ease(0.25, 0.75, (way[i, 1] - Z) / np.maximum(d, 0.1))
    free = ease(1, 5, s[i]) * ease(1, 5, s[-1] - s[i]) * ease(2.2, 4.5, run)
    tall = FLOOR["bank"] * np.clip(0.72 + 0.3 * swift(6, 53), 0.25, 1)
    return out + tall * ease(3.1, 4.4, d) * ease(7.2, 5.4, d) * north * free


def groove(h):
    side = np.abs(X - POOL["at"][0])
    bed = 9.98 - 0.3 * np.clip((Z + 3.2) / 1.5, 0, 1) + 0.8 * np.maximum(side - 0.35, 0)
    return np.where((Z > -3.6) & (Z < -1.4) & (side < 2.4), np.minimum(h, bed), h)


def spill(h):
    along = np.clip((-49.6 - X) / 2.4, 0, 1)
    side = np.abs(Z + 84.0 - 0.25 * along)
    bed = 18.43 - 0.45 * along + 0.9 * np.maximum(side - 0.3, 0)
    return np.where((X < -49.1) & (X > -52.6) & (side < 1.6), np.minimum(h, bed), h)


def ravine(h):
    line = dense(RAVINE)
    line[:, :2] = nd.gaussian_filter1d(line[:, :2], 3, axis=0, mode="nearest")
    d, bed = near(line, 3)
    e = np.maximum(d - 0.45 - 0.1 * swift(2.5, 71), 0)
    return np.where(d < 1.4, np.minimum(h, bed + 0.75 * e + 1.2 * np.maximum(e - 0.8, 0)), h)


def silt(h):
    for x, z, y, r in SILT:
        h = np.where(np.hypot(X - x, Z - z) < r, np.maximum(h, y + 0.03 * swift(1.5, 63)), h)
    return h


def hatch(h):
    m = ease(-12.0, -11.5, X) * ease(-8.0, -8.5, X) * (Z < -102.4) * (Z > -108)
    y = 18.6 - 1.1 * np.clip((-102.7 - Z) / 3.6, 0, 1) + 0.08 * swift(1.5, 61)
    h = np.where(m > 0, np.minimum(h, h * (1 - m) + y * m), h)
    d = np.hypot((X + 8.8) / 1.1, Z + 103.3) + 0.15 * swift(1.5, 62)
    return np.where((Z < -102.4) & (d < 3), np.maximum(h, 19.9 - 1.05 * np.maximum(d - 0.35, 0)), h)


def shape(land, base):
    global FORD
    old = land.h.astype(float)
    tracks = json.load(open(f"{base}/now/tracks.json"))
    west, lane = [dense(np.array(tracks[k])[:, :2]) for k in ("west", "lane")]
    FORD = near(np.c_[west, np.zeros(len(west))], 9)[0] - 1.0
    from_lane = near(np.c_[lane, np.zeros(len(lane))], 9)[0]
    h = pool(old)
    h, line, d = course(h)
    h = old + (h - old) * np.maximum(ease(3.0, 3.6, from_lane), ease(0.8, 0.6, d))
    h = np.where((Z <= POOL["lip"][1] + 0.05) & (Z > -8) & (X > -30) & (X < -12), old, h)
    wet = near(dense(NOTCH), 9)[0]
    h = floor(h, lane, np.minimum(d, wet))
    h, notch, d2 = gully(h, NOTCH, 41, 0.55, 1.15)
    bed = near(notch, 2)[1]
    h = np.where((d2 < 0.8) & (Z > 55), np.maximum(h, bed - 0.03), h)
    h = old + (h - old) * ease(0.35, 0.95, FORD)
    d3 = np.full((H, W), 99.0)
    if FLOOR["wash"]: h, _, d3 = gully(h, WASH, 47, 0.4, 1.5)
    h, far = heap(h)
    h = ravine(silt(spill(groove(hatch(h)))))
    deep = fill()
    joint = int(np.hypot(notch[:, 0] + 23.4, notch[:, 1] - 66.8).argmin())
    whole = np.vstack([line, notch[joint:]])
    flow = near(whole, 4)[0]
    land.kind[(from_lane < 1.1) & (h < 0.2) | (np.minimum(d2, d3) < 0.5)] = 11
    land.kind[(flow < 0.55) & (FORD > 0.6)] = 14
    land.kind[(h > old + 0.05) & (far < 7)] = 7
    land.kind[deep > 0.6] = 7
    land.hard = np.where(deep > 0.6, np.minimum(land.hard, 0.1), land.hard)
    land.hard = np.where(np.minimum(flow, np.minimum(d2, d3)) < 0.8, np.minimum(land.hard, 0.3), land.hard)
    land.h = h.astype(land.h.dtype)
    deep.astype("<f4").tofile(f"{base}/now/fill.f32")
    json.dump(dict(name="castle brook", points=[dict(x=round(x, 2), z=round(z, 2), bed=round(y, 3), surface=round(y + 0.14, 3), left=0.5, right=0.5) for x, z, y in whole[::2]], covered=[dict(name="Drain under the West road", at=[-24.6, 68.6], length=4.0, width=0.9, bed=-0.9)]), open(f"{base}/now/brook.json", "w"))
    c = h - old
    nd.binary_dilation((np.abs(c) > 0.03) | (deep > 0.3), iterations=2).astype("u1").tofile(f"{base}/now/made.u8")
    print(f"brook {len(whole) * 0.25:.0f} m, cut {-c[c < 0].sum() / 4:.0f} m3, laid {c[c > 0].sum() / 4:.0f} m3; soil under wall 5 up to {deep.max():.2f} m")
    return land


def keep(base):
    way = np.array(json.load(open(f"{base}/now/tracks.json"))["lane"])[:, :2]
    out = near(dense(np.c_[way, np.zeros(len(way))]), 7)[0] < 6
    out |= (near(dense(COURSE), 4)[0] < 2.5) | (near(dense(NOTCH), 4)[0] < 2.5)
    f = f"{base}/now/made.u8"
    return out | (np.fromfile(f, "u1").reshape(H, W) > 0) if os.path.exists(f) else out


def opened(h):
    d, bed = near(dense(NOTCH), 3)
    return np.where((d < 0.8) & (Z > 66) & (Z < 71.5), np.minimum(h, bed), h)


def soil(depth, base):
    f = f"{base}/now/fill.f32"
    return np.maximum(depth, np.fromfile(f, "<f4").reshape(H, W)) if os.path.exists(f) else depth


def damp(depth, base):
    f = f"{base}/now/fill.f32"
    if not os.path.exists(f): return depth
    deep = np.fromfile(f, "<f4").reshape(H, W)
    return np.where(deep > 1.2, np.minimum(depth, np.maximum(deep - 0.35, 0.8)), depth)

import json, sys, numpy as np, valley
from scipy import ndimage
from scipy.spatial import cKDTree
raw = valley.Land(sys.argv[1]); a = np.fromfile(sys.argv[2] + "/before.f32", "<f4").reshape(raw.h.shape).astype(float); a = ndimage.gaussian_filter(a, 1); wet = np.fromfile(sys.argv[2] + "/water.f32", "<f4").reshape(raw.h.shape)
free = ndimage.distance_transform_edt(~np.isfinite(wet)) * .5; tracks = json.load(open(sys.argv[2] + "/tracks.json")); way = [w for w in json.load(open("Build/Form/ways.json"))["ways"] if w["id"] == "rib-side"][0]
line = valley.dense([(p[0], p[1], 0) for p in way["points"]], .5)[:, :2]; road = cKDTree(line); others = cKDTree(np.vstack([np.array(tracks[k]) for k in tracks])); found, tries = [], [0, 0, 0, 0]
u, v = np.meshgrid(np.linspace(-5, 5, 11), np.linspace(-4, 4, 9)); rim = (np.abs(u) == 5) | (np.abs(v) == 4)
for x in np.arange(-122, -76, 1.0):
    for z in np.arange(-100, -34, 1.0):
        if not 5 < road.query((x, z))[0] < 13: continue
        for q in np.arange(0, 3.1, .26):
            X, Z = x + u * np.cos(q) + v * np.sin(q), z - u * np.sin(q) + v * np.cos(q); near = road.query(np.c_[X[rim], Z[rim]])[0].min(); tries[0] += 1
            if not 2 <= near <= 6: continue
            tries[1] += 1
            if raw.at(free, X, Z).min() < 2 or others.query(np.c_[X.ravel(), Z.ravel()])[0].min() < 3: continue
            tries[2] += 1; y = raw.at(a, X, Z); A = np.c_[np.ones(X.size), X.ravel() - x, Z.ravel() - z]; c = np.linalg.lstsq(A, y.ravel(), rcond=None)[0]; off = y.ravel() - A @ c; mid = (off.max() + off.min()) / 2; worst = np.abs(off - mid).max(); fall = np.hypot(c[1], c[2])
            if worst > .6: continue
            tries[3] += 1; p = line[road.query((x, z))[1]]; found.append((fall + .3 * worst, x, z, round(float(q), 2), round(float(c[0] + mid), 2), round(float(c[1]), 3), round(float(c[2]), 3), round(float(fall * 100)), round(float(worst), 2), round(float(near), 1), round(float(raw.at(free, X, Z).min()), 1), tuple(np.round(p, 1).tolist())))
print("places tried, 2 to 6 m from the way, dry and off paths, cut and bank within 0.6 m:", tries); print("x, z, turn, level, rise per m in x, in z, slope %, most cut or bank, metres to way, to water, nearest point of the way"); seen = []
for q in sorted(found):
    if all(np.hypot(q[1] - s[1], q[2] - s[2]) > 4 for s in seen): seen.append(q); print([float(i) if not isinstance(i, tuple) else i for i in q[1:]])
    if len(seen) == 8: break
def seat(x, z, q, half):
    best = None
    for du in np.arange(-half[0] + 2.5, half[0] - 2.4, .5):
        for dv in np.arange(-half[1] + 2, half[1] - 1.9, .5):
            s, t = np.meshgrid(np.linspace(-2.5, 2.5, 6) + du, np.linspace(-2, 2, 5) + dv); y = raw.at(a, x + s * np.cos(q) + t * np.sin(q), z - s * np.sin(q) + t * np.cos(q)); r = float(np.ptp(y))
            if best is None or r < best[0]: best = (round(r, 2), round(float(x + du * np.cos(q) + dv * np.sin(q)), 1), round(float(z - du * np.sin(q) + dv * np.cos(q)), 1), round(float(y.mean()), 2))
    return best
print("rib way plots, hut seat 5 x 4: relief, x, z, level"); [print("  ", q[1:4], seat(q[1], q[2], q[3], (5, 4))) for q in seen]
sheep, listed, out = cKDTree(np.array(tracks["sheep"])), cKDTree(np.vstack([np.array(tracks[k]) for k in tracks if k != "sheep"] + [valley.dense([(p[0], p[1], 0) for p in w["points"]], .5)[:, :2] for w in json.load(open("Build/Form/ways.json"))["ways"] if w["name"] != "Sheep track" and "sheep" not in w["id"]])), []
u, v = np.meshgrid(np.linspace(-6, 6, 13), np.linspace(-4.5, 4.5, 10))
for x in np.arange(-125, -40, 1.5):
    for z in np.arange(-125, 60, 1.5):
        if sheep.query((x, z))[0] > 20: continue
        for q in np.arange(0, 3.1, .35):
            X, Z = x + u * np.cos(q) + v * np.sin(q), z - u * np.sin(q) + v * np.cos(q); P = np.c_[X.ravel(), Z.ravel()]; n = sheep.query(P)[0].min()
            if not 2 < n < 12 or listed.query(P)[0].min() < 1.5 or raw.at(free, X, Z).min() < 2.5: continue
            y = raw.at(a, X, Z)
            if np.ptp(y) > 3: continue
            h = seat(x, z, q, (6, 4.5))
            if h[0] < .6: out.append((h[0] + .1 * np.ptp(y), x, z, round(float(q), 2), round(float(np.ptp(y)), 2), round(float(n), 1), round(float(raw.at(free, X, Z).min()), 1), h))
print("sheep track plots 12 x 9: x, z, turn, fall, metres to the track, to water, hut seat (relief, x, z, level)", len(out)); seen = []
for q in sorted(out):
    if all(np.hypot(q[1] - s[1], q[2] - s[2]) > 6 for s in seen): seen.append(q); print("  ", [float(i) if not isinstance(i, tuple) else i for i in q[1:]])
    if len(seen) == 8: break

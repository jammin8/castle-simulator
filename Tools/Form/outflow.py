import heapq, json, sys
import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree

RIM = (-256, 256, -312, 264)

def inside(x, z): return np.minimum(np.minimum(x - RIM[0], RIM[1] - x), np.minimum(z - RIM[2], RIM[3] - z))

def spill(h, x0, z0, step, start):
    soft = ndimage.gaussian_filter(h, 5 / step); above = 0.12 + soft - ndimage.minimum_filter(soft, int(90 / step)); done = set(); rows, columns = h.shape; i, j = int(round((start[1] - z0) / step)), int(round((start[0] - x0) / step)); came = {}; queue = [(0.0, i, j)]; best = {(i, j): 0.0}
    while queue:
        far, i, j = heapq.heappop(queue)
        if (i, j) in done: continue
        done.add((i, j))
        if min(i, j, rows - 1 - i, columns - 1 - j) <= 0: break
        for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            n = i + a, j + b
            if 0 <= n[0] < rows and 0 <= n[1] < columns and n not in done and inside(x0 + n[1] * step, z0 + n[0] * step) < 0:
                cost = far + np.hypot(a, b) * above[n]
                if cost < best.get(n, np.inf): best[n] = cost; came[n] = (i, j); heapq.heappush(queue, (cost, *n))
    way = [(i, j)]
    while way[-1] in came: way.append(came[way[-1]])
    return np.array([(x0 + j * step, z0 + i * step) for i, j in way[::-1]], float)

def lines(h, x0, z0, step, water):
    out = {}
    for name, stream in water["streams"].items():
        p = np.array([(q["x"], q["z"], q["surface"], q["bed"], max(q["left"], q["right"])) for q in stream["points"]]); e = inside(p[:, 0], p[:, 1])
        if e[-1] > 1: continue
        near = p[max(np.flatnonzero(e > 45)[-1], 0):]; way = spill(h, x0, z0, step, near[-1, :2]); s = np.r_[0, np.cumsum(np.hypot(*np.diff(way, axis=0).T))]; g = np.arange(0, s[-1], 2.0); way = np.c_[np.interp(g, s, way[:, 0]), np.interp(g, s, way[:, 1])]
        smooth = ndimage.gaussian_filter1d(way, 9, axis=0, mode="nearest"); fade = np.clip(g / 40, 0, 1)[:, None]; way = way[0] * (1 - fade) + smooth * fade if len(way) > 40 else way
        way = ndimage.gaussian_filter1d(np.vstack([near[-1:, :2].repeat(12, 0), way]), 4, axis=0, mode="nearest")[12:]; way = way + (near[-1, :2] - way[0]) * np.exp(-g / 15)[:, None]; land = ndimage.map_coordinates(ndimage.gaussian_filter(h, 4 / step), [(way[:, 1] - z0) / step, (way[:, 0] - x0) / step], order=1, mode="nearest")
        deep = max(np.median(near[-20:, 2] - near[-20:, 3]), 0.35); top = np.minimum.accumulate(np.minimum(near[-1, 2] - 0.0006 * g, land - 0.5)); wide = near[-1, 4] * (1 + 0.15 * np.sin(g / 23)); out[name] = np.vstack([near, np.c_[way, top, top - deep, wide][1:]])
    return out

def carve(h, x0, z0, step, water):
    h = np.asarray(h, float).copy(); made = lines(h, x0, z0, step, water); X, Z = np.meshgrid(x0 + step * np.arange(h.shape[1]), z0 + step * np.arange(h.shape[0]))
    for p in made.values():
        s = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]; g = np.arange(0, s[-1], 0.5); q = np.c_[[np.interp(g, s, p[:, k]) for k in range(5)]].T; d, i = cKDTree(q[:, :2]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=40); ok = np.isfinite(d); i = i[ok]; d = d[ok]
        flat = q[i, 4] + 0.7 * step; cut = q[i, 3] + 0.15 * np.minimum(d / flat, 1) ** 2 * (q[i, 2] - q[i, 3]) + 0.45 * np.maximum(d - flat, 0) + 0.02 * np.maximum(d - flat, 0) ** 2; v = h.ravel(); v[np.flatnonzero(ok)] = np.minimum(v[ok], cut)
    return h, made

if __name__ == "__main__":
    folder, water = sys.argv[1], json.load(open(sys.argv[2])); h = np.fromfile(folder + "/middle.f32", "<f4").reshape(1025, 1025); new, made = carve(h, -1024, -1024, 2, water); new.astype("<f4").tofile(sys.argv[3]); print("deepest cut %.2f m" % (h - new).max(), {k: (len(v), v[-1].round(1).tolist()) for k, v in made.items()})

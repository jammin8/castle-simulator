import sys

import numpy as np
import pye57
from PIL import Image
from scipy import ndimage, optimize

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from shade import shade

STEP = 0.01
out, raw = sys.argv[1], sys.argv[2:]
all_ = []
for path in raw:
    e = pye57.E57(path)
    h = e.get_header(0)
    p = np.load("try/sundre/" + path.split("/")[-1][:-4] + ".npy").astype(float)
    q = p @ np.asarray(h.rotation_matrix).T + np.asarray(h.translation)
    all_.append((q, np.asarray(h.translation)))
    print(path.split("/")[-1], "at", np.round(h.translation, 2), flush=True)


def ring(p):
    f = lambda c: np.hypot(p[:, 0] - c[0], p[:, 1] - c[1]) - c[2]
    return optimize.least_squares(f, [p[:, 0].mean(), p[:, 1].mean(), 5], loss="soft_l1", f_scale=0.05).x


wall = []
for q, at in all_:
    r = q[(q[:, 2] > 2.5) & (q[:, 2] < 5) & (np.hypot(*(q[:, :2] - at[:2]).T) < 16)]
    wall.append(r)
r = np.concatenate(wall)
g, n = np.unique(np.floor(r[:, :2] / 0.25).astype(int), axis=0, return_counts=True)
g = (g[n > 40] + 0.5) * 0.25
rng, best = np.random.default_rng(1), (0, None)
for _ in range(20000):
    a, b, d = g[rng.choice(len(g), 3, replace=False)]
    m = np.array([b - a, d - a]) * 2
    if abs(np.linalg.det(m)) < 0.5:
        continue
    o = np.linalg.solve(m, [b @ b - a @ a, d @ d - a @ a])
    size = np.hypot(*(a - o))
    if 2.5 < size < 9:
        n = (np.abs(np.hypot(*(g - o).T) - size) < 0.2).sum()
        if n > best[0]:
            best = (n, np.r_[o, size])
c = best[1]
print("ring", c.round(3), len(g))
for _ in range(4):
    d = np.hypot(r[:, 0] - c[0], r[:, 1] - c[1]) - c[2]
    c = ring(r[np.abs(d) < 0.4][::20])
print("ring", c.round(3))
lots = []
for q, at in all_:
    d = np.hypot(q[:, 0] - c[0], q[:, 1] - c[1]) - c[2]
    k = (np.abs(d) < 0.5) & (q[:, 2] > 0) & (q[:, 2] < 10)
    lots.append(np.c_[np.arctan2(q[k, 1] - c[1], q[k, 0] - c[0]) * c[2], q[k, 2], d[k]])
lo = min(x[:, 0].min() for x in lots)
nx, ny = int((max(x[:, 0].max() for x in lots) - lo) / STEP) + 1, int(10 / STEP) + 1
grids = []
for x in lots:
    k = ((10 - x[:, 1]) / STEP).astype(int) * nx + ((x[:, 0] - lo) / STEP).astype(int)
    w = np.bincount(k, minlength=nx * ny).reshape(ny, nx).astype(float)
    s = np.bincount(k, x[:, 2], minlength=nx * ny).reshape(ny, nx)
    grids.append((s, w))
soft = [(ndimage.gaussian_filter(s, 8), ndimage.gaussian_filter(w, 8)) for s, w in grids]
S, W = grids[0][0] * 0, grids[0][1] * 0
base = sum(a for a, _ in soft) / np.maximum(sum(b for _, b in soft), 1e-9)
for (s, w), (a, b) in zip(grids, soft):
    off = a / np.maximum(b, 1e-9) - base
    print("scan off the mean, mm", (1000 * np.percentile(off[b > 0.05], [10, 50, 90])).round(1), "cells per point", (1 / max(1e-9, w[b > 0.05].mean())).round(1))
    S += s - np.where(b > 0.01, off, 0) * w
    W += w
f = ndimage.gaussian_filter(S, 1.0) / np.maximum(ndimage.gaussian_filter(W, 1.0), 1e-9)
f[ndimage.gaussian_filter(W, 2) < 0.12] = np.nan
np.save(out + ".npy", f.astype("f4"))
print("grid", f.shape, "seen", np.isfinite(f).mean().round(3), "points per cm2", W[np.isfinite(f)].mean().round(2))
Image.fromarray(shade(np.nan_to_num(ndimage.gaussian_filter(np.nan_to_num(f), 1.7)), STEP, 40, 300)).resize((nx * 3 // 4, ny * 3 // 4)).save(out + ".png")

import os
import sys

import laspy
import numpy as np
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vmsh
from shade import shade
from PIL import Image


def points(path, most=60000000):
    if path.endswith(".npy"):
        return np.load(path).astype(float)
    out = []
    with laspy.open(path) as f:
        left = min(most, (os.path.getsize(path) - f.header.offset_to_point_data) // f.header.point_format.size) if path.endswith(".las") else most
        low = f.header.mins
        while left > 0:
            try:
                c = f.read_points(min(left, 4000000))
            except Exception as e:
                print("stopped", e)
                break
            if not len(c):
                break
            left -= len(c)
            out.append(np.c_[np.asarray(c.x), np.asarray(c.y), np.asarray(c.z)] - low)
    return np.concatenate(out)


def low(p, step, shape, a):
    i = np.floor((p[:, :2] - a) / step).astype(int)
    ok = ((i >= 0) & (i < shape)).all(1)
    p, k = p[ok], (i[ok, 1] * shape + i[ok, 0])
    g = np.full(shape * shape, np.inf)
    np.minimum.at(g, k, p[:, 2])
    return p, k, g.reshape(shape, shape)


def ground(p, x, y, wide, step):
    a, n = np.array([x, y]) - wide / 2, int(wide / step)
    big = int(np.ceil(wide / 0.5))
    p, _, g = low(p, 0.5, big, a)
    hole = ~np.isfinite(g)
    g = g[tuple(ndimage.distance_transform_edt(hole, return_distances=False, return_indices=True))]
    g = np.minimum(g, ndimage.median_filter(g, 5) + 0.6)
    g = np.maximum(g, ndimage.median_filter(g, 3) - 0.25)
    u = (p[:, :2] - a) / 0.5 - 0.5
    b = ndimage.map_coordinates(ndimage.gaussian_filter(g, 0.7), [u[:, 1], u[:, 0]], order=1, mode="nearest")
    p = p[np.abs(p[:, 2] - b) < 0.30]
    p, k, g = low(p, step, n, a)
    base = g.ravel()[k]
    use = p[:, 2] < base + 0.05
    w = np.bincount(k[use], minlength=n * n).reshape(n, n)
    s = np.bincount(k[use], p[use, 2], minlength=n * n).reshape(n, n)
    h = np.where(w > 0, s / np.maximum(w, 1), np.nan)
    hole = w == 0
    seen = 1 - ndimage.uniform_filter(hole.astype(float), int(0.3 / step))
    h = h[tuple(ndimage.distance_transform_edt(hole, return_distances=False, return_indices=True))]
    m = ndimage.median_filter(h, 3)
    return np.where(np.abs(h - m) > 0.06, m, h), seen


def save(name, h, step, seen):
    ny, nx = h.shape
    i = np.arange(nx * ny).reshape(ny, nx)
    a, b, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel()
    u, v = np.meshgrid(np.arange(nx) * step, np.arange(ny) * step)
    t = np.r_[np.c_[a, c, b], np.c_[b, c, d]]
    t = t[(seen.ravel()[t] > 0.35).all(1)]
    vmsh.save(f"real/{name}.vmsh", np.c_[u.ravel(), h.ravel() - np.nanmin(h), v.ravel()], t)


if __name__ == "__main__":
    path, step, wide = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
    p = points(path)
    p = p - np.percentile(p, 0.5, axis=0)
    print(len(p), "points", p.max(0).round())
    for q in sys.argv[4:]:
        name, x, y = q.split(",")
        h, seen = ground(p, float(x), float(y), wide, step)
        save(name, h, step, seen)
        Image.fromarray(shade(h - h.mean(), step)).save(f"try/plot-{name}.png")
        e = h - ndimage.gaussian_filter(h, 0.1 / step)
        print(name, "seen", (seen > 0.35).mean().round(2), "height", np.ptp(h).round(2), "grain mm", (1000 * np.median(np.abs(e))).round(1))

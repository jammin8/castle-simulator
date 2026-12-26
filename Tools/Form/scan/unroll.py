import json
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import vmsh
from shade import shade

STEP = 0.01
src, name, round_ = sys.argv[1], sys.argv[2], float(sys.argv[3])
p, t, _, _ = vmsh.load(src)


def ring(q):
    q = q[:, [0, 2]]
    for _ in range(30):
        s = np.linalg.lstsq(np.c_[2 * q, np.ones(len(q))], (q ** 2).sum(1), rcond=None)[0]
        r = np.sqrt(s[2] + s[:2] @ s[:2])
        d = np.hypot(*(q - s[:2]).T) - r
        q = q[np.abs(d) < max(0.01 * r, 3 * np.median(np.abs(d)))]
    return s[0], s[1], r


top = p[:, 1].max()
ys = np.linspace(0.15, 0.85, 8) * top
c = np.array([ring(p[np.abs(p[:, 1] - y) < 0.015 * top]) for y in ys])
size = round_ / (2 * np.pi * np.median(c[:, 2]))
fit = [np.polyfit(ys, c[:, k], 1) for k in range(3)]
print("scale", round(size, 4), "height", round(top * size, 2), "radius", np.round(c[:, 2] * size, 3))
rng = np.random.default_rng(1)
a, b, d = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
q = [p]
for _ in range(6):
    u = rng.dirichlet([1, 1, 1], len(t))
    q.append(a * u[:, :1] + b * u[:, 1:2] + d * u[:, 2:])
q = np.concatenate(q)
x, z, r = (np.polyval(f, q[:, 1]) for f in fit)
far = (np.hypot(q[:, 0] - x, q[:, 2] - z) - r) * size
turn = np.arctan2(q[:, 2] - z, q[:, 0] - x) * np.median(c[:, 2]) * size
k = np.abs(far) < 0.35
far, u, v = far[k], turn[k] - turn.min(), q[k, 1] * size
nx, ny = int(u.max() / STEP) + 1, int(v.max() / STEP) + 1
i = (ny - 1 - (v / STEP).astype(int)) * nx + (u / STEP).astype(int)
w = np.bincount(i, minlength=nx * ny).reshape(ny, nx).astype(float)
s = np.bincount(i, far, minlength=nx * ny).reshape(ny, nx)
f = np.where(w > 0, s / np.maximum(w, 1), np.nan)
ok = ndimage.uniform_filter((w > 0).astype(float), 5) > 0.3
f = f[tuple(ndimage.distance_transform_edt(w == 0, return_distances=False, return_indices=True))]
f = np.concatenate([f, f[:, :int(1.5 / STEP)]], 1)
ok = np.concatenate([ok, ok[:, :int(1.5 / STEP)]], 1)
f -= ndimage.gaussian_filter1d(ndimage.gaussian_filter1d(np.median(f, 0), 60), 60)[None]
ny, nx = f.shape
j = np.arange(nx * ny).reshape(ny, nx)
a, b, c_, d = j[:-1, :-1].ravel(), j[:-1, 1:].ravel(), j[1:, :-1].ravel(), j[1:, 1:].ravel()
g = np.r_[np.c_[a, c_, b], np.c_[b, c_, d]]
X, Y = np.meshgrid(np.arange(nx) * STEP, (ny - 1 - np.arange(ny)) * STEP)
vmsh.save(f"real/{name}.vmsh", np.c_[X.ravel(), Y.ravel(), f.ravel()], g[ok.ravel()[g].all(1)])
views = []
for y in np.arange(1.15, ny * STEP - 1.05, 0.55):
    for x in np.arange(1.45, nx * STEP - 1.4, 1.35):
        i0, i1 = ny - 1 - int((y + 1.02) / STEP), ny - 1 - int((y - 1.02) / STEP)
        j0, j1 = int((x - 1.4) / STEP), int((x + 1.4) / STEP)
        if i0 < 0 or j0 < 0 or not ok[i0:i1, j0:j1].all():
            continue
        views.append(dict(kind="wall", mesh=f"real/{name}.vmsh", view=f"fly {x + rng.uniform(-.25, .25):.3f} {y - .06:.3f} 3.0 {x:.3f} {y:.3f} 0.0 44"))
json.dump(views, open(f"try/frames-{name}.json", "w"), indent=1)
print(len(views), "views", f.shape)
Image.fromarray(shade(ndimage.gaussian_filter(f, 1.7), STEP, 40, 300)).save(f"try/{name}.png")

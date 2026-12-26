import json
import sys

import numpy as np
from scipy import ndimage

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import vmsh
from cloudwall import raise_wall, read

STEP = 0.01


def mesh(path, h):
    ny, nx = h.shape
    x, y = np.meshgrid(np.arange(nx) * STEP, (ny - 1 - np.arange(ny)) * STEP)
    f = np.where(np.isfinite(h), h, 0)
    i = np.arange(nx * ny).reshape(ny, nx)
    a, b, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel()
    t = np.r_[np.c_[a, c, b], np.c_[b, c, d]]
    t = t[np.isfinite(h).ravel()[t].all(1)]
    vmsh.save(path, np.c_[x.ravel(), y.ravel(), f.ravel()], t)


def views(path, h, far, rng, dx, dy):
    ny, nx = h.shape
    w, t = 2 * np.tan(np.radians(22)) * far * 1.3, 2 * np.tan(np.radians(22)) * far * 1.3 * 7 / 9
    out = []
    for y in np.arange(t / 2, ny * STEP - t / 2 + 0.01, dy):
        for x in np.arange(w / 2, nx * STEP - w / 2 + 0.01, dx):
            s = h[max(0, int(ny - (y + t / 2) / STEP)):int(ny - (y - t / 2) / STEP), int((x - w / 2) / STEP):int((x + w / 2) / STEP)]
            if np.isfinite(s).mean() < 0.985 or np.nanmax(np.abs(s - np.nanmedian(s))) > 0.3:
                continue
            e = rng.normal(0, 0.12, 2) * far
            out.append(dict(kind="wall", mesh=path, view=f"fly {x + e[0]:.3f} {y + e[1]:.3f} {far + float(np.nanmedian(s)):.3f} {x:.3f} {y:.3f} {float(np.nanmedian(s)):.3f} 44"))
    print(path, len(out))
    return out


rng = np.random.default_rng(4)
h = np.load("try/sundre/unrolled.npy")
h = np.roll(h, h.shape[1] // 2, 1)
seen = np.isfinite(ndimage.gaussian_filter(np.where(np.isfinite(h), 0, np.nan), 0))
ok = np.flatnonzero(np.isfinite(h[200:800]).mean(0) > 0.97)
h = h[:, ok.min():ok.max()]
f = np.where(np.isfinite(h), h, 0)
w = np.isfinite(h).astype(float)
h = h - ndimage.gaussian_filter(f, 120) / np.maximum(ndimage.gaussian_filter(w, 120), 1e-9)
print("sundre", h.shape)
mesh("real/sundre.vmsh", h)
out = views("real/sundre.vmsh", h, 3.0, rng, 2.45, 2.0)
for name, far in (("ASP", 2.6), ("MSP", 1.75)):
    g, c, _ = raise_wall(read(f"raw/edinburgh-walls/data-{name}_patch.ply"))
    g = -g[:, ::-1].astype(float)
    p = f"real/edinburgh-{name.lower()}.vmsh"
    mesh(p, g)
    v = views(p, g, far, rng, 9, 9)
    out += v
json.dump(out, open("scan/frames-coursed.json", "w"), indent=1)

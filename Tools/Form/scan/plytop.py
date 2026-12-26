import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cloudwall import read
from shade import shade

name, path, step = sys.argv[1], sys.argv[2], float(sys.argv[3])
a = read(path)
a -= np.median(a, 0)
lo, hi = np.percentile(a[:, :2], 0.5, 0), np.percentile(a[:, :2], 99.5, 0)
a = a[((a[:, :2] > lo) & (a[:, :2] < hi)).all(1)]
nx, ny = ((hi - lo) / step).astype(int) + 1
k = ((hi[1] - a[:, 1]) / step).astype(int) * nx + ((a[:, 0] - lo[0]) / step).astype(int)
w = np.bincount(k, minlength=nx * ny).reshape(ny, nx).astype(float)
s = np.bincount(k, a[:, 2], minlength=nx * ny).reshape(ny, nx)
g = 0.6
h = ndimage.gaussian_filter(s, g) / np.maximum(ndimage.gaussian_filter(w, g), 1e-9)
h[ndimage.gaussian_filter(w, 1.5) < 0.05] = np.nan
np.save(f"try/top-{name}.npy", h.astype("f4"))
print(name, h.shape, "metres", round(nx * step, 1), round(ny * step, 1), "seen", np.isfinite(h).mean().round(3), "points per m2", round(len(a) / np.isfinite(h).sum() / step**2))
im = Image.fromarray(shade(np.where(np.isfinite(h), h, np.nanmedian(h)), step))
f = min(1, 1600 / max(im.size))
im.resize((int(im.width * f), int(im.height * f)), Image.BOX).save(f"try/top-{name}.png")

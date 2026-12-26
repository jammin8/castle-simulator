import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from shade import shade

STEP = 0.04
name, source = sys.argv[1], sys.argv[2]
a = np.load(source + "/points.npy").astype(float)
half = np.abs(a[:, :2]).max()
n = int(2 * half / STEP)
i, j = ((half - a[:, 1]) / STEP).astype(int).clip(0, n - 1), ((a[:, 0] + half) / STEP).astype(int).clip(0, n - 1)
k = i * n + j
c = np.bincount(k, minlength=n * n).reshape(n, n)
low = np.full(n * n, np.inf)
np.minimum.at(low, k, a[:, 2])
base = ndimage.minimum_filter(np.where(np.isfinite(low), low, np.nanmax(a[:, 2])).reshape(n, n), 9)
near = a[:, 2] - base.ravel()[k] < 0.22
w = np.bincount(k[near], minlength=n * n).reshape(n, n).astype(float)
s = np.bincount(k[near], a[near, 2], minlength=n * n).reshape(n, n)
g = 0.6
h = ndimage.gaussian_filter(s, g) / np.maximum(ndimage.gaussian_filter(w, g), 1e-9)
h[ndimage.gaussian_filter(w, 1.5) < 0.05] = np.nan
np.save(f"try/top-{name}.npy", h.astype("f4"))
Image.fromarray(shade(h, STEP)).resize((900, 900)).save(f"try/top-{name}.png")
print(name, h.shape, "seen", np.isfinite(h).mean().round(3), "points per m2", round(len(a) / (2 * half) ** 2), "kept", near.mean().round(3))

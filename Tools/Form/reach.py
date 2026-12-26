import os, sys
import numpy as np
from scipy import ndimage as nd

base = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FORM_BASE", ".")
near, wide = float(os.environ.get("FORM_PIXEL", "1.5")) / 1940, float(os.environ.get("FORM_PIXEL_FAR", "3")) / 1940

def least(h, step, half, sizes, pixel):
    n = h.shape[0]; z, x = np.mgrid[0:n, 0:n] * step - half; away = np.maximum(150, np.hypot(x, z + 45) - 160); allow = pixel * away
    slope = np.hypot(*np.gradient(nd.gaussian_filter(h, 2), step)); allow = allow * np.sqrt(1 + slope ** 2); out = np.full(h.shape, float(sizes[0]))
    for s in sizes[1:]:
        k = s / step; soft = nd.gaussian_filter(h, 0.42 * k); m = int(np.ceil((n - 1) / k)) + 1; q = np.arange(m) * k; coarse = nd.map_coordinates(soft, np.meshgrid(q, q, indexing="ij"), order=1, mode="nearest"); i = np.arange(n) / k
        off = np.abs(nd.map_coordinates(coarse, np.meshgrid(i, i, indexing="ij"), order=1, mode="nearest") - h); err = np.sqrt(nd.uniform_filter(off ** 2, max(3, int(1.5 * k)))) * 1.6
        out = np.where((err <= allow) & (out >= sizes[sizes.index(s) - 1] * 0.99), s, out)
    return nd.gaussian_filter(out, 1.5), x, z

middle = np.fromfile(f"{base}/now/middle.f32", "<f4").reshape(1025, 1025).astype(float); far = np.fromfile(f"{base}/now/far.f32", "<f4").reshape(513, 513).astype(float)
a, x, z = least(middle, 2, 1024, [3, 4.5, 7, 10, 15, 22, 32, 48], near); b, u, v = least(far, 16, 4096, [16, 24, 36, 54, 80, 120], wide)
a.astype("<f4").tofile(f"{base}/now/size-middle.f32"); b.astype("<f4").tofile(f"{base}/now/size-far.f32")
ring = np.maximum(np.abs(x), np.abs(z)); out = np.maximum(np.abs(u), np.abs(v))
for lo, hi in ((256, 400), (400, 650), (650, 1024)): k = (ring >= lo) & (ring < hi); print(f"{lo} to {hi} m: size {np.quantile(a[k], .1):.1f} {np.median(a[k]):.1f} {np.quantile(a[k], .9):.1f} m, triangles {int((4 / (0.433 * a[k] ** 2)).sum())}")
for lo, hi in ((1024, 2000), (2000, 4100)): k = (out >= lo) & (out < hi); print(f"{lo} to {hi} m: size {np.quantile(b[k], .1):.1f} {np.median(b[k]):.1f} {np.quantile(b[k], .9):.1f} m, triangles {int((256 / (0.433 * b[k] ** 2)).sum())}")

import sys
import numpy as np
from scipy import ndimage


def shade(h, step, rise=35, bearing=300):
    ok = np.isfinite(h)
    i = ndimage.distance_transform_edt(~ok, return_distances=False, return_indices=True)
    f = h[tuple(i)]
    gz, gx = np.gradient(f, step)
    n = np.dstack([-gx, np.ones_like(f), -gz])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    a, b = np.radians(rise), np.radians(bearing)
    l = np.array([np.cos(a) * np.sin(b), np.sin(a), -np.cos(a) * np.cos(b)])
    g = np.clip(n @ l, 0, 1) * 0.8 + 0.2 * n[..., 1]
    g[~ok] = 1
    return (np.clip(g, 0, 1) ** 0.8 * 255).astype("u1")

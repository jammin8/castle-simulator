import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from facts import BANDS, STEP

LINES = {
    "path-a": ([(0, 8.6), (10, 9.3), (19.8, 11)], 1.5),
    "path-b": ([(1.8, 6), (6.3, 9.0), (10.7, 12.5), (19.8, 13.2)], 0.8),
    "path-c": ([(0, 8), (13, 8.2), (17, 11)], 1.0),
    "path-e": ([(1.8, 14.9), (5.8, 13.8), (10.7, 11.2), (15.6, 9.2), (19.8, 7.4)], 0.5),
    "path-f": ([(10.7, 15.4), (14.2, 13.4), (19.5, 11.4)], 0.4),
    "path-g": ([(3.5, 5), (7.5, 7.6), (10.2, 11.2), (10, 19)], 0.65),
}


def near(line, n):
    y, x = np.mgrid[0:n, 0:n] * STEP
    best = np.full((n, n), 99.0)
    for (a, b), (c, d) in zip(line, line[1:]):
        t = np.clip(((x - a) * (c - a) + (y - b) * (d - b)) / ((c - a) ** 2 + (d - b) ** 2), 0, 1)
        best = np.minimum(best, np.hypot(x - a - t * (c - a), y - b - t * (d - b)))
    return best


def inside(h, m, most=4):
    h = ndimage.gaussian_filter(h, 0.05 / STEP)
    w = m.astype(float)
    low = lambda s: ndimage.gaussian_filter(h * w, s / STEP / 2.5) / np.maximum(ndimage.gaussian_filter(w, s / STEP / 2.5), 1e-6)
    return [np.where(m, low(a) - low(b), np.nan) for a, b in BANDS[:most]]


def tell(q, cell):
    n = q.shape[0] // cell
    c = q[:n * cell, :n * cell].reshape(n, cell, n, cell).swapaxes(1, 2).reshape(-1, cell * cell)
    c = c[np.isfinite(c).mean(1) > 0.8]
    s = np.nanstd(c, axis=1) if len(c) else np.array([np.nan])
    v = q[np.isfinite(q)]
    return 1000 * v.std(), 1000 * np.nanquantile(s, 0.3), 1000 * np.nanquantile(s, 0.9), ((v - v.mean()) ** 3).mean() / v.std() ** 3


if __name__ == "__main__":
    print("tread only; each size: all, calm, wild in mm, lean")
    from shade import shade
    sheet = Image.new("RGB", (3 * 610, 2 * 610))
    for i, (name, (line, half)) in enumerate(LINES.items()):
        z = np.load(f"try/plan-{name}.npz")
        h, seen = z["h"].astype(float), z["seen"]
        m = (near(line, len(h)) < half) & (ndimage.minimum_filter(seen, 9) > 0.35)
        q = inside(h, m, 4 if half >= 1 else 3)
        print(name, "half width", half, "area", round(m.sum() * STEP ** 2, 1), " | ".join("%.1f %.1f %.1f %+.1f" % tell(a, c) for a, c in zip(q, (10, 14, 16, 22))), flush=True)
        im = np.repeat(np.asarray(Image.fromarray(shade(h - h.mean(), STEP)).convert("L"))[..., None], 3, 2).copy()
        im[..., 0] = np.where(m, 255, im[..., 0])
        sheet.paste(Image.fromarray(im).resize((600, 600)), (i % 3 * 610, i // 3 * 610))
    sheet.save("try/tread.png")

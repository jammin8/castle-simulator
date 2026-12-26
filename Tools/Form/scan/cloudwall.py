import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vmsh
from shade import shade
from stones import STEP, numbers


def read(path):
    kinds = dict(float="<f4", double="<f8", uchar="u1", int="<i4", uint="<u4", ushort="<u2", short="<i2", float32="<f4", uint8="u1", float64="<f8")
    with open(path, "rb") as f:
        n, d = 0, []
        while (q := f.readline().decode("latin1").split()) != ["end_header"]:
            if q[:2] == ["element", "vertex"]:
                n = int(q[2])
            elif q[0] == "property" and q[1] in kinds:
                d.append((q[2], kinds[q[1]]))
        a = np.frombuffer(f.read(n * np.dtype(d).itemsize), np.dtype(d))
    return np.c_[a["x"], a["y"], a["z"]].astype(float)


def raise_wall(p, up=(0, 0, 1.0), step=STEP):
    m = np.median(p, 0)
    _, _, v = np.linalg.svd((p - m)[:: max(1, len(p) // 40000)], full_matrices=False)
    n = v[2]
    u = np.array(up) - (np.array(up) @ n) * n
    u /= np.linalg.norm(u)
    r = np.cross(u, n)
    a, b, h = (p - m) @ r, (p - m) @ u, (p - m) @ n
    a, b = a - a.min(), b.max() - b
    ny, nx = int(b.max() / step) + 1, int(a.max() / step) + 1
    k = (b / step).astype(int) * nx + (a / step).astype(int)
    c = np.bincount(k, minlength=nx * ny).reshape(ny, nx)
    s = np.bincount(k, h, minlength=nx * ny).reshape(ny, nx)
    f = np.where(c > 0, s / np.maximum(c, 1), np.nan)
    i = ndimage.distance_transform_edt(c == 0, return_distances=False, return_indices=True)
    return f[tuple(i)], c, n


if __name__ == "__main__":
    out = sys.argv[1]
    sheet = []
    for path in sys.argv[2:]:
        p = read(path)
        f, c, n = raise_wall(p)
        print(os.path.basename(path), len(p), "points; wall", f.shape[1] * STEP, "x", f.shape[0] * STEP, "m; seen", (c > 0).mean().round(3), "points per cm2", round(len(p) / f.size, 1), "normal", n.round(2))
        for sign in (1, -1):
            r = numbers(sign * f, 0.02)
            print("  sign", sign, {k: round(v, 1) for k, v in r.items()})
        g = ndimage.gaussian_filter(f, 2)
        for q in (g, -g):
            sheet.append(Image.fromarray(shade(q, STEP, 40, 300)).resize((f.shape[1] * 2, f.shape[0] * 2)))
    w, h = sum(q.width + 8 for q in sheet), max(q.height for q in sheet)
    s = Image.new("L", (w, h), 255)
    x = 0
    for q in sheet:
        s.paste(q, (x, 0))
        x += q.width + 8
    s.save(out)

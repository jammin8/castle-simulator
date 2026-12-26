import json
import sys

import numpy as np
from scipy import ndimage

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from sieve import depth
from flat import LENS

STEP = 0.01


def patch(q):
    eye, ray, z = depth(q["mesh"], q["view"])
    p = eye + z[..., None] * ray.reshape(*z.shape, 3)
    ok = np.isfinite(z)
    m = p[ok].mean(0)
    _, _, v = np.linalg.svd(p[ok][::9] - m, full_matrices=False)
    n = v[2] if v[2] @ (eye - m) > 0 else -v[2]
    r = np.cross([0, 1.0, 0], n)
    r /= np.linalg.norm(r)
    u = np.cross(n, r)
    a, b, h = (p[ok] - m) @ r, (p[ok] - m) @ u, (p[ok] - m) @ n
    wide, high = 2.8, 2.1
    nx, ny = int(wide / STEP), int(high / STEP)
    i, j = ((high / 2 - b) / STEP).astype(int), ((a + wide / 2) / STEP).astype(int)
    good = (i >= 0) & (i < ny) & (j >= 0) & (j < nx)
    c = np.bincount(i[good] * nx + j[good], minlength=nx * ny).reshape(ny, nx).astype(float)
    s = np.bincount(i[good] * nx + j[good], h[good], minlength=nx * ny).reshape(ny, nx)
    f = np.where(c > 0, s / np.maximum(c, 1), np.nan)
    k = ndimage.distance_transform_edt(~np.isfinite(f), return_distances=False, return_indices=True)
    return f[tuple(k)]


def chord(m):
    out = []
    for row in m:
        i = np.flatnonzero(row)
        d = np.diff(i)
        out.append(d[d > 3])
    d = np.sort(np.concatenate(out)) if out else np.zeros(0)
    return 100 * STEP * float(d[np.searchsorted(np.cumsum(d), d.sum() / 2)]) if len(d) else np.nan


def numbers(h, blur):
    raw = h
    h = ndimage.gaussian_filter(raw, blur / STEP)
    low = ndimage.gaussian_filter(h, 0.30 / STEP)
    d = h - low
    gy, gx = np.gradient(h, STEP)
    g = np.hypot(gx, gy)
    strong = g > np.quantile(g, 0.9)
    turn = np.degrees(np.arctan2(np.abs(gy), np.abs(gx)))[strong]
    square = ((turn < 10) | (turn > 80)).mean()
    calm = g < 0.12
    lab, n = ndimage.label(ndimage.binary_erosion(calm, iterations=2))
    size = ndimage.sum(calm, lab, range(1, n + 1)) * STEP ** 2 if n else np.zeros(1)
    bands = []
    for a, b in ((0.02, 0.05), (0.05, 0.10), (0.10, 0.20), (0.20, 0.40)):
        q = ndimage.gaussian_filter(h, a / STEP / 2.5) - ndimage.gaussian_filter(h, b / STEP / 2.5)
        bands.append(1000 * float(np.std(q)))
    groove = ndimage.grey_closing(h, footprint=np.hypot(*np.mgrid[-4:5, -4:5]) <= 4.3) - h
    fine = ndimage.gaussian_filter(raw, blur / 2 / STEP)
    furrow = ndimage.grey_closing(fine, footprint=np.hypot(*np.mgrid[-4:5, -4:5]) <= 4.3) - fine
    fy, fx = np.gradient(fine, STEP)
    bend = np.sqrt(np.gradient(fx, STEP, axis=1) ** 2 + np.gradient(fy, STEP, axis=0) ** 2 + 2 * np.gradient(fx, STEP, axis=0) ** 2)
    face = bend[ndimage.distance_transform_edt(furrow < 0.003) * STEP > 0.05]
    joint = groove > 0.003
    return dict(tall=chord(joint.T), long=chord(joint), proud90=1000 * float(np.quantile(d, 0.9)), proud98=1000 * float(np.quantile(d, 0.98)), deep10=-1000 * float(np.quantile(d, 0.1)), deep2=-1000 * float(np.quantile(d, 0.02)), square=100 * float(square), joint=100 * float((groove > 0.003).mean()), jdeep=1000 * float(np.quantile(groove, 0.95)), blank=100 * float(calm.mean()), biggest=1e4 * float(np.max(size)), face=float(np.median(face)) if len(face) else np.nan, b2=bands[0], b5=bands[1], b10=bands[2], b20=bands[3])


def form(k):
    return ".1f" if k in ("face",) else ".0f"


if __name__ == "__main__":
    blur = float(sys.argv[1])
    for f in sys.argv[2:]:
        r = [numbers(patch(q), blur) for q in json.load(open(f))]
        site = [q["mesh"].split("/")[-1][:-5] for q in json.load(open(f))]
        for s in sorted(set(site)):
            v = [a for a, b in zip(r, site) if b == s]
            print(s, len(v), "patches;", "; ".join(f"{k} {np.nanquantile([a[k] for a in v], 0.1):{form(k)}}/{np.nanmedian([a[k] for a in v]):{form(k)}}/{np.nanquantile([a[k] for a in v], 0.9):{form(k)}}" for k in v[0]))

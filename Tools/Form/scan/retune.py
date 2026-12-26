import json
import os
import sys

import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from facts import NAMES, REAL, WIDE, facts, ours, real, table

N, STEP = 1024, 0.04
BANDS = [(0.0, 0.10), (0.10, 0.20), (0.20, 0.40), (0.40, 0.80), (0.80, 1.60), (1.60, 3.20)]
CELL = [10, 10, 14, 22, 27, 40]
Q = np.linspace(0.02, 0.98, 25)


def soft(h, size, mode):
    return ndimage.gaussian_filter(h, size / STEP / 2.5, mode=mode) if size else h


def loud(q, k, mode):
    return np.sqrt(ndimage.gaussian_filter(q * q, CELL[k] / 3.46, mode=mode))


def spread(kind, part):
    out, lean = [[] for _ in BANDS], [[] for _ in BANDS]
    for f in REAL[kind]:
        for i, h in enumerate(np.load(f"try/{f}.npz")["h"]):
            m = ndimage.median_filter(h.astype(float), 5)
            h = np.where(np.abs(h - m) > 0.10, m, h)
            for k, (a, b) in enumerate(BANDS):
                q = soft(h, a, "nearest") - soft(h, b, "nearest")
                out[k].append(loud(q, k, "nearest")[20:-20:6, 20:-20:6].ravel())
                lean[k].append(((q - q.mean()) ** 3).mean() / q.std() ** 3)
    pooled = [np.quantile(np.concatenate(v), Q) for v in out]
    return [np.exp(ndimage.gaussian_filter1d(np.log(v), 0.8)) for v in pooled], [float(np.median(v)) for v in lean]


def fog(rng, size):
    q = ndimage.gaussian_filter(rng.standard_normal((N, N)), size / STEP / 2.5, mode="wrap")
    return q / q.std()


def joints(rng, h, much):
    z, x = np.mgrid[0:N, 0:N] / N
    ways = [(1, 5, 7), (6, -2, 3)] if much > 0.8 else [(5, 2, 4), (-2, 7, 3)]
    warp = [0.45 * fog(rng, 9.0) + 0.10 * fog(rng, 2.2) + 0.03 * fog(rng, 0.7) for _ in ways]
    out, rough = np.zeros((N, N)), np.zeros((N, N))
    for (a, b, many), w in zip(ways, warp):
        f = (a * x + b * z + w * np.hypot(a, b) / (N * STEP)) % 1.0
        wide = N * STEP / np.hypot(a, b)
        cuts = np.sort((np.arange(many) + rng.uniform(-0.36, 0.36, many)) / many % 1)
        k = np.searchsorted(cuts, f) % many
        low, high = cuts[(k - 1) % many], cuts[k]
        gap = (high - low) % 1.0
        t = ((f - low) % 1.0) / gap
        riser = np.clip(rng.uniform(0.08, 0.5, many)[k] / (gap * wide), 0.02, 0.45)
        tall = np.clip(rng.normal(0.0, 0.26, many)[k] * np.clip(0.7 + 0.8 * fog(rng, 4.0), 0, 2.2), -0.6, 0.6)
        out += tall * np.where(t < 1 - riser, t / (1 - riser), (1 - t) / riser)
        rough += rng.normal(0, 0.35, many)[k]
    e = np.exp(ndimage.gaussian_filter(rough, 1.2, mode="wrap"))
    return 0.8 * h * e + much * ndimage.gaussian_filter(out, 0.8, mode="wrap")


def flow(rng, h, long=2.0):
    f = np.fft.fftfreq(N, STEP)
    a, b = f[None, :] * 0.35 + f[:, None] * 0.94, f[:, None] * 0.35 - f[None, :] * 0.94
    r = np.hypot(a * long, b)
    w = np.where(r > 0, np.maximum(r, 1e-6) ** -2.0, 0) * np.exp(-(0.22 / np.maximum(r, 1e-6)) ** 4) * np.exp(-(r * 0.5) ** 4)
    q = np.fft.ifft2(np.fft.fft2(rng.standard_normal((N, N))) * w).real
    return h - soft(h, 0.7, "wrap") + 0.35 * soft(h, 0.7, "wrap") + 0.05 * q / q.std()


def retune(h, aim, lean, rounds=4):
    for _ in range(rounds):
        parts = [soft(h, a, "wrap") - soft(h, b, "wrap") for a, b in BANDS]
        out = np.zeros_like(h)
        for k, q in enumerate(parts):
            s = ((q - q.mean()) ** 3).mean() / q.std() ** 3
            u = q / q.std()
            q = q + q.std() * np.clip((lean[k] - s) / 6, -0.12, 0.12) * (np.clip(u, -3, 3) ** 2 - 1)
            e = loud(q, k, "wrap")
            want = np.interp(np.searchsorted(np.sort(e.ravel()), e) / e.size, Q, aim[k])
            out += q * np.clip(want / np.maximum(e, 1e-6), 0.1, 6)
        h = out
    return h


if __name__ == "__main__":
    source, folder, kind, n = sys.argv[1:5]
    os.makedirs(folder, exist_ok=True)
    rng = np.random.default_rng([11, len(kind), int(n)])
    h = np.fromfile(f"{source}/{kind}-{n}.f32", "<f4").astype(float).reshape(N, N)
    if kind == "rock":
        h = joints(rng, h, 1.0 if n == "1" else 0.6)
    if kind == "scree":
        h = flow(rng, h)
    aim, lean = spread(kind, 0)
    h = retune(h, aim, lean)
    h.astype("<f4").tofile(f"{folder}/{kind}-{n}.f32")
    b = ours(h, np.random.default_rng(3))
    print(kind, n, "\n   " + "\n   ".join(table(real(REAL[kind]), b)))

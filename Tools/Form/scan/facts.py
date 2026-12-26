import json
import os
import sys

import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

STEP, WIDE = 0.04, 110
BANDS = [(0.10, 0.20), (0.20, 0.40), (0.40, 0.80), (0.80, 1.60)]
NAMES = [f"{w}{b}" for b in ("10", "20", "40", "80") for w in ("all", "calm", "wild")] + ["up10", "up20", "steep50", "steep90", "steep98"]


def soft(h, size, mode):
    return ndimage.gaussian_filter(h, size / STEP / 2.5, mode=mode)


def bands(h, mode="nearest"):
    return [soft(h, a, mode) - soft(h, b, mode) for a, b in BANDS]


def cells(q, n):
    m = q.shape[0] // n
    return np.sqrt((q[:m * n, :m * n] ** 2).reshape(m, n, m, n).mean((1, 3)))


def facts(h):
    h = ndimage.gaussian_filter(h, 0.05 / STEP, mode="nearest")
    out, up = [], []
    for k, q in enumerate(bands(h)):
        c = cells(q - q.mean(), (10, 14, 22, 27)[k])
        out += [1000 * q.std(), 1000 * np.quantile(c, 0.3), 1000 * np.quantile(c, 0.9)]
        up.append(((q - q.mean()) ** 3).mean() / q.std() ** 3)
    g = np.hypot(*np.gradient(h, STEP))
    return np.array(out + up[:2] + list(np.quantile(g, [0.5, 0.9, 0.98])))


def real(files):
    out = []
    for f in files:
        for h in np.load(f"try/{f}.npz")["h"]:
            m = ndimage.median_filter(h.astype(float), 5)
            h = np.where(np.abs(h - m) > 0.10, m, h)
            k = (h.shape[0] - WIDE) // 2
            out.append(facts(h[k:k + WIDE, k:k + WIDE]))
    return np.array(out)


def ours(h, rng, many=40):
    n = h.shape[0]
    out = []
    for _ in range(many):
        a, b = rng.integers(0, n, 2)
        out.append(facts(np.roll(h, (a, b), (0, 1))[:WIDE, :WIDE]))
    return np.array(out)


REAL = {"turf": ["win-turf"], "rock": ["pc-sj8", "pc-sj13"], "scree": ["pc-sg-low"]}


def table(a, b):
    line = []
    for k, n in enumerate(NAMES):
        x, y = np.quantile(a[:, k], [.1, .5, .9]), np.median(b[:, k])
        line.append(f"{n} {y:.2f} ({x[1]:.2f}, {x[0]:.2f} to {x[2]:.2f}){'' if x[0] <= y <= x[2] else ' OUT'}")
    return line


if __name__ == "__main__":
    folder, kind = sys.argv[1:3]
    a = real(REAL[kind])
    rng = np.random.default_rng(3)
    for n in sys.argv[3:]:
        h = np.fromfile(f"{folder}/{kind}-{n}.f32", "<f4").astype(float).reshape(1024, 1024)
        print(kind, n, "ours (real middle, lowest to highest tenth)")
        print("   " + "\n   ".join(table(a, ours(h, rng))))

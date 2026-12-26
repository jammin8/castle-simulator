import os
import sys

import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import retune as rt
from facts import STEP, bands
from tread import LINES, near

N = 1024
SMALL = {"trod": 50, "foot": 80}


def mend(h):
    m = ndimage.median_filter(h.astype(float), 5)
    return np.where(np.abs(h - m) > 0.10, m, h)


def ring():
    z = np.load("try/plan-foot-a.npz")
    h = z["h"].astype(float)
    y, x = np.mgrid[0:len(h), 0:len(h)] * STEP
    r = np.hypot(x - 14.7, y - 12)
    return h, (r > 6.5) & (r < 13) & (ndimage.minimum_filter(z["seen"], 7) > 0.4)


def masks(kind):
    if kind == "foot":
        return [ring()]
    out = []
    for n in ("path-a", "path-b", "path-c", "path-g", "path-e"):
        z = np.load(f"try/plan-{n}.npz")
        out.append((z["h"].astype(float), (near(LINES[n][0], len(z["h"])) < LINES[n][1]) & (ndimage.minimum_filter(z["seen"], 9) > 0.35)))
    return out


def split(h, m):
    w = m.astype(float)
    low = lambda s: ndimage.gaussian_filter(h * w, s / STEP / 2.5) / np.maximum(ndimage.gaussian_filter(w, s / STEP / 2.5), 1e-6) if s else h
    return [low(a) - low(b) for a, b in rt.BANDS], w


def aims(kind):
    out, lean = [[] for _ in rt.BANDS], [[] for _ in rt.BANDS]
    for h, m in masks(kind):
        q, w = split(h, m)
        for k, v in enumerate(q):
            c = rt.CELL[k] / 3.46
            e = np.sqrt(ndimage.gaussian_filter(v * v * w, c) / np.maximum(ndimage.gaussian_filter(w, c), 1e-6))
            out[k].append(np.quantile(e[m], rt.Q))
            t = v[m]
            t = t[np.abs(t - t.mean()) < 5 * t.std()]
            lean[k].append(((t - t.mean()) ** 3).mean() / t.std() ** 3)
    aim = [np.exp(ndimage.gaussian_filter1d(np.log(np.median(v, 0)), 0.8)) for v in out]
    for k in (4, 5):
        aim[k] = np.minimum(aim[k], aim[3] * (1.35, 1.6)[k - 4])
    return aim, [float(np.clip(np.median(v), -1, 1)) for v in lean]


def tufts(rng, dense=9.0):
    h = np.zeros((N, N))
    keep = np.exp(0.35 * rt.fog(rng, 2.5))
    for size, share in ((0.05, 0.45), (0.075, 0.35), (0.11, 0.2)):
        q = np.zeros((N, N))
        n = int(dense * share * (N * STEP) ** 2)
        z, x = rng.integers(0, N, (2, n))
        np.add.at(q, (z, x), rng.lognormal(0, 0.4, n))
        s = size / STEP
        h += ndimage.gaussian_filter(q, (s, s * 1.15), mode="wrap") * 2 * np.pi * s * s * size * 0.22
    return h * keep


def gather(h):
    h = ndimage.gaussian_filter(h, 0.05 / STEP)
    q = bands(h)[0][6:-6, 6:-6]
    n = 22 if min(q.shape) > 60 else 12
    m = min(q.shape) // n
    c = np.sqrt((q[:m * n, :m * n] ** 2).reshape(m, n, m, n).mean((1, 3)))
    return c.std() / c.mean()


def table(kind, h, real, rng):
    size = SMALL[kind]
    a, b, c = np.quantile(real, [.1, .5, .9], axis=0)
    mine = []
    for _ in range(40):
        i, j = rng.integers(0, N, 2)
        mine.append(full(kind, np.roll(h, (i, j), (0, 1))[:size, :size]))
    v = np.median(mine, 0)
    return v, a, b, c


def full(kind, h):
    q = ndimage.gaussian_filter(h, 0.05 / STEP)
    f = []
    for k, v in enumerate(bands(q)[:3]):
        e = v[4:-4, 4:-4]
        n = (8, 10, 14)[k]
        m = min(e.shape) // n
        c = np.sqrt((e[:m * n, :m * n] ** 2).reshape(m, n, m, n).mean((1, 3)))
        f += [1000 * e.std(), 1000 * np.quantile(c, .3), 1000 * np.quantile(c, .9), ((e - e.mean()) ** 3).mean() / e.std() ** 3]
    g = np.hypot(*np.gradient(q, STEP))
    return np.array(f + list(np.quantile(g, [.5, .9, .98])) + [gather(h)])


def names(kind):
    return [w + b for b in ("10", "20", "40") for w in ("all", "calm", "wild", "lean")] + ["steep50", "steep90", "steep98", "gather"]


def windows(kind):
    size, out = SMALL[kind], []
    for h, m in masks(kind):
        held = np.zeros(m.shape, bool)
        for i in range(0, len(h) - size, 5):
            for j in range(0, len(h) - size, 5):
                s = np.s_[i:i + size, j:j + size]
                if m[s].mean() > (0.97 if kind == "foot" else 0.93) and held[s].mean() < 0.35:
                    held[s] = True
                    y, x = np.mgrid[0:size, 0:size]
                    A = np.c_[x.ravel(), y.ravel(), np.ones(size * size)]
                    q = h[s]
                    out.append(q - (A @ np.linalg.lstsq(A, q.ravel(), rcond=None)[0]).reshape(size, size))
    return out


def build(kind, n, real):
    rng = np.random.default_rng([13, ["foot", "trod"].index(kind), n + (40 if kind == "foot" and n == 1 else 0)])
    h = np.fromfile(f"../eleven/relief/mid/{kind}-{n}.f32", "<f4").astype(float).reshape(N, N)
    aim, lean = aims(kind)
    loud = {"foot": (1.0, 0.97, 1.08), "trod": (1.0, 0.85, 1.25)}[kind][n - 1]
    want = np.median(real, 0)
    bump = tufts(rng, {"foot": 9, "trod": 3}[kind])
    h = h / h.std() * bump.std() + 1.2 * bump
    h -= h.mean()
    low, high = np.quantile(real, [.1, .9], axis=0)
    best = None
    for turn in range(8):
        g = rt.retune(h, [a * loud for a in aim], lean, 4)
        v = table(kind, g, real, np.random.default_rng(3))[0]
        room = (high - low) * 0.08
        score = np.sum((v < low + room) | (v > high - room)) + 0.1 * np.sum(np.abs(v - want) / (high - low))
        if best is None or score < best[0]:
            best = score, g
        for k in range(3):
            c, w = np.clip(loud * want[4 * k + 1:4 * k + 3] / v[4 * k + 1:4 * k + 3], 0.7, 1.4) ** 0.7
            tilt = np.interp(rt.Q, [0.3, 0.9], [c, w])
            aim[k + 1] = aim[k + 1] * tilt
            lean[k + 1] = float(np.clip(lean[k + 1] + 0.6 * (want[4 * k + 3] - v[4 * k + 3]), -2.5, 2.5))
        aim[4], aim[5] = np.minimum(aim[4], 1.35 * aim[3]), np.minimum(aim[5], 1.6 * aim[3])
    return best[1]


if __name__ == "__main__":
    kind, n = sys.argv[1].split("-")
    out = sys.argv[2]
    os.makedirs(out, exist_ok=True)
    old = np.fromfile(f"../eleven/relief/mid/{kind}-{n}.f32", "<f4").astype(float).reshape(N, N)
    w = windows(kind)
    real = np.array([full(kind, q) for q in w])
    h = build(kind, int(n), real)
    h.astype("<f4").tofile(f"{out}/{kind}-{n}.f32")
    a = table(kind, old, real, np.random.default_rng(3))
    b = table(kind, h, real, np.random.default_rng(3))
    print(f"{kind}-{n}: {len(w)} real places | real lowest tenth, middle, highest tenth | old tile | new tile")
    for k, m in enumerate(names(kind)):
        flag = lambda v: " " if a[1][k] <= v <= a[3][k] else "OUT"
        print(f"  {m:8s} {a[1][k]:7.2f} {a[2][k]:7.2f} {a[3][k]:7.2f} | {a[0][k]:7.2f} {flag(a[0][k]):3s} | {b[0][k]:7.2f} {flag(b[0][k])}")

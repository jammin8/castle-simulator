import json
import os
import sys

import numpy as np
from scipy import ndimage

STEP = 0.04
SIZES = [0, 0.8, 1.6, 3.2, 6.4, 12.8, 25.6]
Q = np.r_[0.001, 0.005, 0.01, 0.025, np.linspace(0.05, 0.95, 19), 0.975, 0.99, 0.995, 0.999]


def soft(h, s, mode):
    return h if s == 0 else ndimage.gaussian_filter(h, s, mode=mode)


def bands(h, mode="wrap"):
    g = [soft(h, s, mode) for s in SIZES]
    return [a - b for a, b in zip(g, g[1:])], g[-1]


def loud(b, k, mode="wrap"):
    return np.sqrt(ndimage.gaussian_filter(b * b, 2.5 * SIZES[k + 1] + 1.5, mode=mode)) + 1e-7


def learn(windows):
    rows = []
    for h in windows:
        b, _ = bands(h, "nearest")
        e = [np.log(loud(q, k, "nearest")) for k, q in enumerate(b)]
        m = 12
        cut = np.s_[m:-m, m:-m]
        r = dict(size=[], shape=[], uneven=[], shared=[], grain=[])
        for k, q in enumerate(b):
            v = q[cut]
            s = v.std()
            r["size"].append(float(s))
            r["shape"].append((np.quantile(v, Q) / s).tolist())
            r["uneven"].append(float(e[k][cut].std()))
            gz, gx = np.gradient(q)
            a, d, c = (gx * gx)[cut].mean(), (gz * gz)[cut].mean(), (gx * gz)[cut].mean()
            r["grain"].append(float(np.hypot(a - d, 2 * c) / (a + d)))
            if k:
                r["shared"].append(float(np.corrcoef(e[k][cut].ravel(), e[k - 1][cut].ravel())[0, 1]))
        rows.append(r)
    return {k: np.round(np.median([r[k] for r in rows], 0), 5).tolist() for k in rows[0]}


def field(rng, n, wide):
    f = np.fft.fftfreq(n)
    r = np.hypot(f[:, None], f[None])
    w = np.where(r > 0, np.maximum(r, 1e-9) ** -1.4, 0) * np.exp(-(1 / np.maximum(r * wide * 6, 1e-9)) ** 4) * np.exp(-(r * wide) ** 2)
    q = np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * w).real
    return (q - q.mean()) / q.std()


def noise(rng, n, s, turn, grain):
    f = np.fft.fftfreq(n)
    c, d = np.cos(turn), np.sin(turn)
    a, b = f[None] * c + f[:, None] * d, f[:, None] * c - f[None] * d
    k = np.sqrt((1 + grain) / max(1 - grain, 0.15))
    r = np.hypot(a * k, b)
    q = np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * r * np.exp(-(r * 5.0 * s) ** 2 / 2)).real
    return q / q.std()


def weave(rng, n, m, turn=0.0, start=None, rounds=6, calm=1.0, gain=1.0, base=None):
    count = len(SIZES) - 1
    base = field(rng, n, 30) if base is None else base
    z, envelope = base, [None] * count
    for k in reversed(range(count)):
        if k < count - 1:
            c = m["shared"][k]
            z = c * z + np.sqrt(max(0, 1 - c * c)) * field(rng, n, 4 * SIZES[k + 1] + 3)
        envelope[k] = np.exp(calm * m["uneven"][k] * z)
    h = sum(m["size"][k] * noise(rng, n, max(SIZES[k + 1], 0.55), turn + rng.normal(0, 0.15), m["grain"][k]) * envelope[k] for k in range(count))
    if start is not None:
        h = h * 0.6 + start
    for _ in range(rounds):
        b, _ = bands(h)
        out = []
        for k, q in enumerate(b):
            want = envelope[k]
            q = q * (want / loud(q, k)) ** 0.6
            q = q / q.std()
            v = np.sort(q.ravel()[::17])
            have = np.quantile(v, Q)
            out.append(np.interp(q, have, np.array(m["shape"][k]), left=None, right=None) * m["size"][k] * gain)
        h = sum(out)
    return h, envelope[1] / np.median(envelope[1]), out[0] + out[1]


KIND = {
    "yard": ["win:14", "win:15", "win:17", "win:18", "win:19", "win:1", "win2:2", "win2:0", "win2:3"],
    "grass": ["win:10", "win2:4", "win2:5", "win2:1", "win:2", "win:8"],
    "rough": ["win2:7", "win:5", "win:9", "win:12"],
    "scree": ["win3:0", "win3:1", "win3:2", "win3:3", "win3:5", "win3:6", "win3:8"],
}

if __name__ == "__main__":
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from blind import calm, tidy
    out = {}
    for kind, names in KIND.items():
        hs = []
        for q in names:
            f, i = q.split(":")
            hs.append(calm(tidy(np.load(f"try/{f}.npz")["h"][int(i)].astype(float))))
        out[kind] = learn(hs)
        print(kind, {k: v for k, v in out[kind].items() if k != "shape"}, "tails", [round(s[-1], 1) for s in out[kind]["shape"]], [round(s[0], 1) for s in out[kind]["shape"]])
    json.dump(out, open(sys.argv[1], "w"))

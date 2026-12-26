import sys, os
import numpy as np
from scipy import ndimage as nd
from concurrent.futures import ProcessPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import relief
relief.STEP = 0.0125
from relief import wave, dome, stones
N = 1024
S = 0.0125
W = lambda rng, a, b, p: wave(rng, a, b, p, N, S)

def chips(rng, h, count, low, high, tall):
    f = nd.gaussian_filter(rng.normal(size=(N, N)), 3, mode="wrap"); return h

def cracks(rng, across, deep, wide=0.012):
    y, x = np.mgrid[0:N, 0:N] * S; full = N * S; n = max(4, int((full / across) ** 2)); q = rng.uniform(0, full, (n, 2)); lift = rng.uniform(-1, 1, n); lean = rng.normal(0, 0.07, (n, 2))
    from scipy.spatial import cKDTree
    wx, wy = x + 0.05 * across * W(rng, 0.04, 0.6, 1.2), y + 0.05 * across * W(rng, 0.04, 0.6, 1.2); d, i = cKDTree(q % full, boxsize=full).query(np.c_[wx.ravel() % full, wy.ravel() % full], k=2, workers=1); a = i[:, 0]
    dx = (wx.ravel() % full - q[a, 0] + full / 2) % full - full / 2; dy = (wy.ravel() % full - q[a, 1] + full / 2) % full - full / 2; gap = d[:, 1] - d[:, 0]
    return (deep * lift[a] + lean[a, 0] * dx + lean[a, 1] * dy - deep * 1.3 * np.exp(-gap / wide)).reshape(N, N)

def make(kind):
    rng = np.random.default_rng(["foot", "turf", "trod", "scree", "rock"].index(kind) + 700)
    if kind == "trod":
        h = 0.006 * W(rng, 0.05, 0.4, 1.2) + 0.0014 * W(rng, 0.026, 0.08, 0.4); dome(rng, h, 700, lambda n: rng.uniform(0.05, 0.10, n), lambda s: rng.uniform(0.008, 0.028), 3.5, -1); h = stones(rng, h, 9000, 0.03, 0.26, 2.7, 0.45)
    elif kind == "turf":
        lush = nd.gaussian_filter(rng.normal(size=(N, N)), 30, mode="wrap"); lush /= lush.std(); h = 0.010 * W(rng, 0.06, 0.4, 0.9) + 0.004 * W(rng, 0.026, 0.09, 0.3); dome(rng, h, 5200, lambda n: rng.uniform(0.03, 0.10, n), lambda s: rng.uniform(0.2, 0.6) * s, 2.2, 1, lush > -0.4); h = stones(rng, h, 1100, 0.04, 0.30, 2.5, 0.4)
    elif kind == "scree":
        h = 0.008 * W(rng, 0.06, 0.4, 1.0); h = stones(rng, h, 22000, 0.04, 0.34, 2.6, 0.2, pile=True)
    elif kind == "rock":
        h = cracks(rng, 0.55, 0.020) + cracks(rng, 0.19, 0.009, 0.008) + 0.0022 * W(rng, 0.026, 0.2, 0.7); h = stones(rng, h, 1800, 0.03, 0.18, 2.8, 0.35)
    else:
        lush = nd.gaussian_filter(rng.normal(size=(N, N)), 40, mode="wrap"); lush /= lush.std(); h = 0.009 * W(rng, 0.05, 0.4, 1.0) + 0.002 * W(rng, 0.026, 0.08, 0.4); dome(rng, h, 2200, lambda n: rng.uniform(0.03, 0.09, n), lambda s: rng.uniform(0.2, 0.5) * s, 2.2, 1, lush > 0.2); h = stones(rng, h, 12000, 0.03, 0.34, 2.6, 0.35, np.clip(0.6 - 0.35 * lush, 0.08, 1), True)
    h = h - nd.gaussian_filter(h, 0.30 / S * 0.5, mode="wrap"); return kind, h.astype("<f4")

if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    with ProcessPoolExecutor(5) as pool:
        for kind, h in pool.map(make, ["foot", "turf", "trod", "scree", "rock"]):
            h.tofile(f"{out}/{kind}.f32"); b = [np.abs(nd.convolve1d(h, [1 if i in (0, 2 * c) else -2 if i == c else 0 for i in range(2 * c + 1)], axis=0, mode="wrap")) / 2 for c in (4, 8, 16)]
            print(kind, "std %.1f mm, bend at 5 / 10 / 20 cm typical and roughest tenth:" % (1000 * h.std()), ", ".join("%.1f %.1f" % (1000 * np.median(q), 1000 * np.quantile(q, 0.9)) for q in b), flush=True)
    open(f"{out}/list.txt", "w").write("".join(f"{k}.f32 {k} {N} {S}\n" for k in ["foot", "turf", "trod", "scree", "rock"]))

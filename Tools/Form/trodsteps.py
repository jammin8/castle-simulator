import json, sys
import numpy as np
top, lines = sys.argv[1], json.load(open(sys.argv[2]))
only = sys.argv[3:]
T = np.memmap(top, "<f4", "r", shape=(2305, 2049))
def h(x, z):
    u, v = (np.asarray(x) + 256) * 4, (np.asarray(z) + 312) * 4
    i, j = np.clip(u.astype(int), 0, 2047), np.clip(v.astype(int), 0, 2303); a, b = u - i, v - j
    return (T[j, i] * (1 - a) + T[j, i + 1] * a) * (1 - b) + (T[j + 1, i] * (1 - a) + T[j + 1, i + 1] * a) * b
for n, P in lines.items():
    if only and n not in only: continue
    P = np.array([p[:2] for p in P], float)
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(P, axis=0).T))]; q = np.arange(0, s[-1], .125)
    L = np.c_[np.interp(q, s, P[:, 0]), np.interp(q, s, P[:, 1])]
    if len(L) < 8: continue
    u = np.gradient(L, axis=0); u /= np.maximum(1e-6, np.hypot(*u.T))[:, None]; k = np.c_[-u[:, 1], u[:, 0]]
    best = np.array([h(L[:, 0] + k[:, 0] * o, L[:, 1] + k[:, 1] * o) for o in (-.25, 0, .25)])
    y = best[1]; rise = np.abs(y[4:] - y[:-4]); lean = np.abs(best[2] - best[0]) / .5
    bad = [(float(rise[i]), i) for i in range(len(rise)) if rise[i] > .45]
    spots = []
    for r, i in sorted(bad, reverse=True):
        if all(np.hypot(*(L[i + 2] - L[m + 2])) > 2 for _, m in spots): spots.append((r, i))
    tilt = [(float(lean[i]), i) for i in range(len(lean)) if lean[i] > .9]; tilts = []
    for r, i in sorted(tilt, reverse=True):
        if all(np.hypot(*(L[i] - L[m])) > 2 for _, m in tilts): tilts.append((r, i))
    print(f"{n}: {s[-1]:.0f} m, highest rise in half a metre {rise.max():.2f} m; over 0.45 m: " + (", ".join("%.2f (%.1f,%.1f) y %.1f>%.1f" % (r, *L[i + 2], y[i], y[i + 4]) for r, i in spots[:8]) or "none") + "; tilt over 90%: " + (", ".join("%d%% (%.1f,%.1f)" % (100 * r, *L[i]) for r, i in tilts[:6]) or "none"))

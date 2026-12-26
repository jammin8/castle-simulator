import os
import sys

import numpy as np
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import newer as nw
from drawn import places
from tread import STEP, near

PLACES = {"trod": [("path-d", [(0.5, 17), (3, 15), (6, 13.2), (10, 12.4), (17, 11.2)], 1.05), ("path-c", [(9, 15.8), (14, 12.8), (17, 11)], 1.05)]}
EDGE = 8


def cut(h, m, size, least, share):
    out, held, wide = [], np.zeros(m.shape, bool), size + 2 * EDGE
    for i in range(0, len(h) - wide, 4):
        for j in range(0, len(h) - wide, 4):
            s = np.s_[i + EDGE:i + EDGE + size, j + EDGE:j + EDGE + size]
            if m[s].mean() > least and held[s].mean() < share:
                held[s] = True
                out.append(h[i:i + wide, j:j + wide])
    return out


for kind in ("trod", "foot"):
    q = []
    if kind == "foot":
        h, m = nw.ring()
        q = cut(h, m, 80, 0.97, 0.3)
    else:
        for name, line, half in PLACES[kind]:
            z = np.load(f"try/plan-{name}.npz")
            h = z["h"].astype(float)
            q += cut(h, (near(line, len(h)) < half) & (ndimage.minimum_filter(z["seen"], 9) > 0.25), 50, 0.86, 0.4)
            print(name, len(q))
    np.savez_compressed(f"try/unseen-{kind}.npz", h=np.array(q))
    print(kind, len(q))
    tool, now, bank = sys.argv[1:4]
    d = places(kind, tool, now, bank)[:, 1]
    k = 80 - nw.SMALL[kind] // 2 - EDGE
    d = d[:, k:160 - k, k:160 - k]
    np.savez_compressed(f"try/mine-{kind}.npz", h=d)
    a, b = [np.array([nw.full(kind, x[EDGE:-EDGE, EDGE:-EDGE]) for x in v]) for v in (q, d)]
    low, mid, high = np.quantile(a, [.1, .5, .9], axis=0)
    print(kind, len(q), "real places, not aimed at" if kind == "trod" else "real places, the same slope as the aims", "|", len(d), "drawn")
    for n, l, m, u, v in zip(nw.names(kind), low, mid, high, np.median(b, 0)):
        print(f"  {n:8s} {l:7.2f} {m:7.2f} {u:7.2f} | {v:7.2f} {'' if l <= v <= u else 'OUT'}")

import json
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from scipy import ndimage

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from stones import STEP, patch


def ripple(q):
    raw = patch(q)
    h = ndimage.gaussian_filter(raw, 1)
    furrow = ndimage.grey_closing(h, footprint=np.hypot(*np.mgrid[-4:5, -4:5]) <= 4.3) - h
    inner = ndimage.distance_transform_edt(furrow < 0.003) * STEP > 0.04
    w = inner.astype(float)

    def low(x, s):
        return ndimage.gaussian_filter(x * w, s) / np.maximum(ndimage.gaussian_filter(w, s), 1e-6)

    out = {}
    for name, a, b in (("w3", 1.0, 2.0), ("w6", 2.0, 4.0), ("w12", 4.0, 8.0)):
        d = 1000 * (low(h, a) - low(h, b))
        v = d[inner]
        out[name] = np.std(v)
        out[name + "skew"] = np.mean((v - v.mean()) ** 3) / np.std(v) ** 3
        out[name + "tail"] = np.quantile(np.abs(v), .98) / np.median(np.abs(v))
        n = 15
        t = []
        for i in range(0, h.shape[0] - n, n):
            for j in range(0, h.shape[1] - n, n):
                m = inner[i:i + n, j:j + n]
                if m.mean() > 0.5:
                    t.append(np.std(d[i:i + n, j:j + n][m]))
        out[name + "unlike"] = np.quantile(t, .9) / np.quantile(t, .1) if len(t) > 9 else np.nan
        out[name + "calm"] = np.quantile(t, .1) if len(t) > 9 else np.nan
        out[name + "wild"] = np.quantile(t, .9) if len(t) > 9 else np.nan
    return out


a, b = [json.load(open(f)) for f in sys.argv[1:3]]
b = [q for q in b if "sundre" in q["mesh"]]
with ThreadPoolExecutor(4) as e:
    r = list(e.map(ripple, a + b))
print("inside the stones, 4 cm or more from a joint; lowest tenth / middle / highest tenth |", len(a), "ours |", len(b), "sundre | w3 w6 w12: waves of about 5, 10, 20 cm, mm")
for k in r[0]:
    f = lambda v: "/".join(f"{x:6.2f}" for x in np.nanquantile([q[k] for q in v], [.1, .5, .9]))
    print(f"{k:10s} {f(r[:len(a)])} | {f(r[len(a):])}")

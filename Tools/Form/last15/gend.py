import json, pickle, numpy as np
from relief15 import *
b = (118, 200, 168, 250); q = pickle.load(open("../r15/r15.pickle", "rb")); job = json.load(open("r15.json")); job["cutoff"] = -.327; crop = lambda a: a[int((b[2] + 312) * 4):int((b[3] + 312) * 4) + 1, int((b[0] + 256) * 4):int((b[1] + 256) * 4) + 1].astype(float); job["polish"]["old"] = old = crop(q["h"])
l, H, h, base, ruts, x = build(job, b, lambda *a, **k: None)
for n, net in (("before", q["net"]), ("after", x["net"])):
    for small, xy, d in net:
        e = np.hypot(xy[:, 0] - 159.5, xy[:, 1] - 208.2)
        if e.min() < 1.5: on = np.flatnonzero(d > .06); print(n, "deepest %.2f" % d.max(), "last cut point", xy[on[-1]].round(1) if len(on) else None, "depth over the last 3 m", d[on[-12:]].round(2) if len(on) else 0)
print("moved near the end %.2f" % np.abs(h - old)[np.hypot(l.X - 159.5, l.Z - 208.2) < 12].max())

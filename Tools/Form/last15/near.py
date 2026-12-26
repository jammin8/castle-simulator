import json, numpy as np, mesh15
from relief15 import *
P, T, K, G = mesh15.load("../../../fourteen2/rounds/round-14/world.vmsh"); own = {}
for r in open("../../../fourteen2/rounds/round-14/world.names", errors="replace"):
    r = r.split()
    if r and r[0] == "tag": own[int(r[1])] = " ".join(r[2:])
c = P[T].mean(1); W = json.load(open("ways.json"))["ways"]; import water15; n, st = water15.stations(json.load(open("water.json")))
for name, x, z in (("cabin-wood", -100.1, -8.7), ("cabin-wood", -101.9, -27.3), ("till-bank", -53.9, 58.5)):
    d = np.hypot(c[:, 0] - x, c[:, 2] - z); m = (d < 8) & ((K >= 18) | (G != 0)); q = np.flatnonzero(m); q = q[np.argsort(d[q])][:1]
    print(name, x, z, "nearest piece", [(round(float(d[i]), 1), own.get(int(G[i]))) for i in q], "stream %.1f" % np.hypot(st[:, 1] - x, st[:, 2] - z).min(), "ways within 3 m", [(w["id"], round(float(np.hypot(*(dense(np.array([[float(v) for v in a[:2]] for a in w["points"]]), .2) - [x, z]).T).min()), 1)) for w in W if len(w["points"]) > 1 and np.hypot(*(dense(np.array([[float(v) for v in a[:2]] for a in w["points"]]), .2) - [x, z]).T).min() < 3])

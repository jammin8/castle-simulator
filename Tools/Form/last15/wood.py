import sys, pickle, numpy as np, json
from relief15 import *
q = pickle.load(open("r15.pickle", "rb")); l = q["l"]; a, b = np.load("../r15/ground.npy").astype(float), np.load("ground.npy").astype(float); P = json.load(open("../../../fourteen2/plan.json")); X, Z = np.meshgrid(l.x, l.z)
w = P["walls"]["3"]; ps = []
for i, v in enumerate(w["walk"]): p, r = np.array(w["line"][i][:2]), np.array(w["line"][i + 1][:2]); n = int(np.hypot(*(r - p)) / 3) + 1; ps += [(*(p + (r - p) * s), v + 1.65) for s in np.linspace(0, 1, n)]
wx, wz = [v.ravel() for v in np.meshgrid(np.arange(51.5, 61, 1), np.arange(-176.5, -167, 1))]
def seen(g, full=False):
    ty = l.at(g, wx, wz) + 1.05; o = np.zeros(len(wx), bool)
    for x, z, y in ps: n = int(np.hypot(wx - x, wz - z).max() / .4); f = np.linspace(.03, .997, n)[:, None]; o |= (l.at(g, (x + (wx - x) * f).ravel(), (z + (wz - z) * f).ravel()).reshape(n, -1) < y + (ty - y) * f).all(0)
    return o.mean() * 100
print("r14 %.0f r15 %.0f now %.0f" % (seen(l.h00), seen(a), seen(b)))
for box in ((44, 68, -182, -160), (36, 70, -184, -150), (20, 72, -186, -140), (0, 80, -190, -118)):
    e = np.hypot(np.maximum(np.maximum(box[0] - X, X - box[1]), 0), np.maximum(np.maximum(box[2] - Z, Z - box[3]), 0)); m = 1 - ease(0, 6, e); print(box, "%.0f" % seen(b + (a - b) * m), "area", int((m > .5).sum() / 16))

import json, pickle, sys, numpy as np, mesh15
from relief15 import *
job = json.load(open("r15.json"))
q = pickle.load(open("r15.pickle", "rb")); l = q["l"]; X, Z = np.meshgrid(l.x, l.z); a, b = np.load("../r15/ground.npy").astype(float), np.load("ground.npy").astype(float); K = np.load("zones.npz"); d = np.abs(a - b); turf_, spot = (K["gate"] > 0) & (K["marks"] > 0), K["spot"] > 0
lanes = [(w["points"], 0) for w in json.load(open(job["lanes"]))["lines"] if w["width_m"] > 3]; line = far_line(type("L", (), dict(x=l.x, z=l.z, X=X, Z=Z, shape=l.shape, box=l.box, off=lambda s, p, r: Land.off(s, p, r), inside=lambda s, p, m=0: Land.inside(s, p, m)))(), lanes, 12); K = dict(K, outer=((K["lane"] <= 0) & (line > 1.45) & (K["tread"] > .1)) * 1.); rut = q["ruts"](X.ravel(), Z.ravel()).reshape(l.shape); end = np.hypot(X - 159.5, Z - 208.2) < 12; out = ~turf_ & ~spot
w = np.unravel_index(np.where(out, d, 0).argmax(), d.shape); print("outside the rough turf: most %.4f at (%.1f, %.1f), cells over 1 cm %d, over 2 cm %d" % (d[w], l.x[w[1]], l.z[w[0]], (out & (d > .01)).sum(), (out & (d > .02)).sum()))
tread = np.minimum(K["tread"], K["lane"]) <= 0; edge = np.minimum(np.minimum(X + 256, 256 - X), Z + 312) < 28
for n, m in (("ways, and lanes without their outer thirds", tread & ~spot & (K["outer"] <= 0)), ("outer thirds of wide lanes", (K["outer"] > 0) & ~spot), ("thresholds, stream beds, rock foot, palisade step, mouths", (K["lock"] > .999) & ~spot), ("edge strip 28 m", edge), ("wheel tracks", np.abs(rut) > .006), ("held places and stands (faint marks)", out & ~tread), ("gully end, 12 m", end), ("rough turf", turf_ & ~end)): print("%-60s most %.4f at %s, over 2 cm %.3f %%" % (n, d[m].max(), (lambda w: (float(l.x[w[1]]), float(l.z[w[0]])))(np.unravel_index(np.where(m, d, 0).argmax(), d.shape)), (d[m] > .02).mean() * 100))
import sys
if len(sys.argv) > 1: sys.exit()
P0, T0, K0, G0 = mesh15.load("../r15/land.vmsh"); P, T, K1, G = mesh15.load("land.vmsh")
def skin(P, T): c = P[T].mean(1); n = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); return c[(n[:, 1] > .5 * np.linalg.norm(n, axis=1)) & (abs(c[:, 0]) < 255) & (c[:, 2] > -311) & (c[:, 2] < 263)]
for n, m in (("thresholds, beds, rock foot", K["lock"] > .999), ("ways and lanes", tread & ~spot & (K["outer"] <= 0))):
    for t, c, h in (("r15", skin(P0, T0), a), ("last pass", skin(P, T), b)): j = l.at(m.astype(float), c[:, 0], c[:, 2]) > .99; v = np.abs(c[j, 1] - l.at(a, c[j, 0], c[j, 2])); print("mesh of %-9s against the r15 ground, %-28s median %.4f 99 %% %.3f over 10 cm %.2f %%" % (t, n, np.median(v), np.quantile(v, .99), (v > .1).mean() * 100))
print("triangles", len(T0), "->", len(T))

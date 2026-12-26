import json, numpy as np, pickle, mesh15
from relief15 import *
q = pickle.load(open("r15.pickle", "rb")); l = q["l"]; X, Z = np.meshgrid(l.x, l.z); a, b = np.load("../r15/ground.npy").astype(float), np.load("ground.npy").astype(float); K = np.load("zones.npz"); job = json.load(open("r15.json")); d = np.abs(a - b); spot = np.zeros(d.shape, bool)
for n, x, z, r, m in job["cure_at"][job["polish"]["from"]:]: spot |= np.hypot(X - x, Z - z) < r + 2.7
ok = ~spot; tread = np.minimum(K["tread"], K["lane"]) <= 0; e = np.minimum(np.minimum(X + 256, 256 - X), Z + 312) < 28
P0, T0, K0, G0 = mesh15.load("../r15/land.vmsh"); P, T, K1, G = mesh15.load("land.vmsh")
def skin(P, T):
    c = P[T].mean(1); n = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); return c[(n[:, 1] > .5 * np.linalg.norm(n, axis=1)) & (abs(c[:, 0]) < 255) & (c[:, 2] > -311) & (c[:, 2] < 263)]
c0, c1 = skin(P0, T0), skin(P, T)
for name, m in (("ways and lanes", tread), ("locked: thresholds, stream beds, rock foot, palisade step, walls, tunnel mouths", K["lock"] > .999), ("edge strip 28 m", e), ("stands and kept ground (may move)", (K["broad"] <= 0) & ~tread & (K["lock"] < .5))):
    m = m & ok; f = m.astype(float); r = []
    for c, h in ((c0, a), (c1, b)): j = (l.at(f, c[:, 0], c[:, 2]) > .99); v = np.abs(c[j, 1] - l.at(a, c[j, 0], c[j, 2])); r.append((np.median(v), np.quantile(v, .99), (v > .1).mean() * 100))
    print("%-90s ground moved most %.3f, over 2 cm %.3f %% of cells; mesh against present ground: before median %.3f 99%% %.3f over 10 cm %.2f %%, now %.3f %.3f %.2f %%" % (name, d[m].max(), (d[m] > .02).mean() * 100, *r[0], *r[1]), flush=True)
far = d > .02; print("cells moved over 2 cm %.1f %%, over 20 cm %.2f %%, most %.2f" % (far.mean() * 100, (d > .2).mean() * 100, d.max()), "triangles", len(T0), "->", len(T))

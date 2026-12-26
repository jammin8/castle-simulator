import json, numpy as np, mesh15, pickle
from relief15 import *
q = pickle.load(open("r15.pickle", "rb")); l = q["l"]; X, Z = np.meshgrid(l.x, l.z); K = np.load("zones.npz"); a = np.load("../r15/ground.npy").astype(float); ok = (abs(X) < 254) & (Z > -310) & (Z < 262); rng = np.random.default_rng(1); r = q["ruts"](X.ravel(), Z.ravel()).reshape(l.shape); job = json.load(open("r15.json"))
line = far_line(type("L", (), dict(x=l.x, z=l.z, X=X, Z=Z, shape=l.shape, box=l.box, off=lambda s, p, d: Land.off(s, p, d), inside=lambda s, p, m=0: Land.inside(s, p, m)))(), [(w["points"], 0) for w in json.load(open(job["lanes"]))["lines"] if w["width_m"] > 3], 12); outer = (K["lane"] <= 0) & (line > 1.45) & (K["tread"] > .1)
def table(f):
    P, T, k, G = mesh15.load(f); V = P[T]; n = np.cross(V[:, 1] - V[:, 0], V[:, 2] - V[:, 0]); V = V[(n[:, 1] > .1 * np.linalg.norm(n, axis=1)) & (abs(V[:, 0, 0]) < 257) & (V[:, 0, 2] < 265)]; lo, hi = np.floor(V[:, :, [0, 2]].min(1) * 2).astype(int), np.floor(V[:, :, [0, 2]].max(1) * 2).astype(int); key, idx = [], []
    for i in range(9):
        for j in range(9): m = np.flatnonzero((lo[:, 0] + i <= hi[:, 0]) & (lo[:, 1] + j <= hi[:, 1])); key.append((lo[m, 0] + i + 1000) * 4000 + lo[m, 1] + j + 1000); idx.append(m)
    key, idx = np.concatenate(key), np.concatenate(idx); o = np.argsort(key); return V, key[o], idx[o]
def high(t, x, z, y):
    V, key, idx = t; c = (np.floor(x * 2).astype(int) + 1000) * 4000 + np.floor(z * 2).astype(int) + 1000; s, e = np.searchsorted(key, c), np.searchsorted(key, c, "right"); n = e - s; p = np.repeat(np.arange(len(x)), n); m = idx[np.repeat(s, n) + np.arange(n.sum()) - np.repeat(np.cumsum(n) - n, n)]; A, B, C = V[m, 0], V[m, 1], V[m, 2]; ar = (B[:, 0] - A[:, 0]) * (C[:, 2] - A[:, 2]) - (B[:, 2] - A[:, 2]) * (C[:, 0] - A[:, 0]); u = ((x[p] - A[:, 0]) * (C[:, 2] - A[:, 2]) - (z[p] - A[:, 2]) * (C[:, 0] - A[:, 0])) / ar; v = ((B[:, 0] - A[:, 0]) * (z[p] - A[:, 2]) - (B[:, 2] - A[:, 2]) * (x[p] - A[:, 0])) / ar; g = (u > -1e-7) & (v > -1e-7) & (u + v < 1 + 1e-7); h = A[:, 1] + u * (B[:, 1] - A[:, 1]) + v * (C[:, 1] - A[:, 1]); p, h = p[g], h[g]; d = np.abs(h - y[p]); o = np.lexsort((d, p)); f = np.r_[True, np.diff(p[o]) > 0] if len(o) else []; out = np.full(len(x), np.nan); out[p[o][f]] = h[o][f]; return out
A, B = table("../r15/land.vmsh"), table("land.vmsh")
fr = json.load(open(job["front"])) if "front" in job else None
import glob
L_ = Land.__new__(Land) if False else None
pal = far_line(type("L", (), dict(x=l.x, z=l.z, X=X, Z=Z, shape=l.shape, box=l.box, off=lambda s, p, d: Land.off(s, p, d), inside=lambda s, p, m=0: Land.inside(s, p, m)))(), [(fr["forework"][n], 1.) for n in ("palisade", "palisade_east")], 6)
b = np.load("ground.npy").astype(float); D = np.abs(b - a)
S_ = {}
for r_ in (.5, 1.5, 3): m = pal < r_; S_["palisade<%.1f" % r_] = m; print("palisade within", r_, "cells", m.sum(), "locked %.0f %%" % (100 * (K["lock"][m] > .999).mean()), "ground moved most %.4f" % D[m].max(), "over 2 cm", (D[m] > .02).sum(), "where", [(float(l.x[w[1]]), float(l.z[w[0]])) for w in np.argwhere(m & (D > .02))[::40]][:6])
for n, m in S_.items():
    i = np.argwhere(m & ok); i = i[rng.permutation(len(i))[:60000]]; x, z = l.x[i[:, 1]] + .013, l.z[i[:, 0]] + .017; y = l.at(a, x, z); u = high(A, x, z, y); v = high(B, x, z, y); g = np.isfinite(u) & np.isfinite(v); d = np.abs(u - v)[g]; w = np.flatnonzero(g)[d.argmax()]; print("%-14s points %6d median %.4f  95 %% %.4f  99 %% %.4f  over 2 cm %.2f %%  over 5 cm %.2f %%  most %.3f at (%.1f, %.1f)" % (n, len(d), np.median(d), np.quantile(d, .95), np.quantile(d, .99), (d > .02).mean() * 100, (d > .05).mean() * 100, d.max(), x[w], z[w]), flush=True)

import sys, json, pickle, time, numpy as np
from relief15 import *
import mesh15, water15
TRY = [dict(near=(.25, 14), mid=(.5, 30), wide=.7, tol=(.018, .03, .06)), dict(wide=1.0, tol=(.0165, .045, .14)), dict(wide=1.0, tol=(.02, .045, .14)), dict(wide=1.2, tol=(.022, .05, .18)), dict(wide=1.4, tol=(.024, .06, .24)), dict(wide=1.6, tol=(.026, .08, .3)), dict(wide=2., tol=(.03, .1, .4))]
q = pickle.load(open(sys.argv[1], "rb")); l = q["l"]; l.X, l.Z = np.meshgrid(l.x, l.z); job = json.load(open("r15.json")); H = {k: v.astype(float) if v.dtype == np.float32 else v for k, v in q["H"].items()}
for a in TRY[int(sys.argv[2]) if len(sys.argv) > 2 else 1:]:
    t = time.time(); P, T, K, G, rest = mesh15.rework(l, H, q["h"], q["base"], q["ruts"], job["mesh"], **a); print(a, "triangles", len(T), "seconds", round(time.time() - t), flush=True)
    if len(T) <= 4_945_000: break
c = P[T].mean(1)
for x0, x1, z0, z1, y in job["level"]: K[(c[:, 0] > x0 - .3) & (c[:, 0] < x1 + .3) & (c[:, 2] > z0) & (c[:, 2] < z1 + .3) & np.isin(K, [0, 1])] = 7
n = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); c = P[T].mean(1)
for x, y_, z, r in job.get("lips", []):
    f = np.flatnonzero((n[:, 1] < 0) & (np.linalg.norm(c - [x, y_, z], axis=1) < r)); out = n[f][:, [0, 2]].sum(0); out /= np.hypot(*out) + 1e-9; v = np.unique(T[f]); mid = P[v, 1].mean(); e = v[P[v, 1] < mid]; P[e, 0] += out[0] * .24; P[e, 2] += out[1] * .24; f2 = np.flatnonzero(np.isin(T, e).any(1)); n2 = np.cross(P[T[f2, 1]] - P[T[f2, 0]], P[T[f2, 2]] - P[T[f2, 0]]); print("overhanging skin", (x, z), len(f), "->", int((n2[:, 1] < 0).sum()), "before in the same ring", int((n[f2, 1] < 0).sum()))
P, T, K, G = water15.banks(P, T, K, G, json.load(open(job["water"])), job["banks"])
P, T, K, G, st, ever = water15.thread(P, T, K, G, json.load(open(job["water"]))); y = q["y"].copy(); near = cKDTree(st[ever, 1:3]).query(np.c_[l.X.ravel(), l.Z.ravel()], distance_upper_bound=.7)[0] < .6; i = np.flatnonzero(near); d, u = water15.aim(st, l.X.ravel()[i], l.Z.ravel()[i], ever, .4); low = u - .12 + np.maximum(0, d - .13) * 2.2; m = (d < .3) & (y.ravel()[i] < u + 1.3) & (y.ravel()[i] > low); y.reshape(-1)[i[m]] = low[m]; np.save("ground.npy", y); print("stream cells lowered", int(m.sum()), "triangles", len(T))
print("open or doubled edges", mesh15.sound(T), flush=True); mesh15.store("land.vmsh", P, T, K, G)

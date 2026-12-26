import sys, json, pickle, time, numpy as np
from relief15 import *
import mesh15
b = eval(sys.argv[1]); out = sys.argv[2]; t = time.time(); R = "../r15/"; q = pickle.load(open(R + "r15.pickle", "rb")); f = q["l"]; job = json.load(open("r15.json")); crop = lambda a: a[int((b[2] + 312) * 4):int((b[3] + 312) * 4) + 1, int((b[0] + 256) * 4):int((b[1] + 256) * 4) + 1].astype(float)
g = Land(job, b); field = g.noise(19, 51) + .45 * g.noise(6, 52); am = crop(q["amount"]); job["cutoff"] = float(field[am > .001].min()) + .25 if (am > .001).any() else 1.; job["polish"]["old"] = old = crop(q["h"])
ctl = build({k: v for k, v in job.items() if k != "polish"} | {"cure_at": job["cure_at"][:job["polish"]["from"]]}, b, lambda *a, **k: None)[2]; print("same piece without the polish against present: over 2 cm %.2f %%, over 10 cm %.2f %%" % tuple((np.abs(ctl - old)[24:-24, 24:-24] > v).mean() * 100 for v in (.02, .1)))
l, H, h, base, ruts, x = build(job, b, lambda *a, **k: print(*a) if any(w in str(a[0]) for w in ("clumps", "turns", "ruts")) else None); d = np.abs(h - old); K = l.keep; e = np.minimum.reduce([l.X - b[0], b[1] - l.X, l.Z - b[2], b[3] - l.Z]) > 6; out_ = (l.keep["lock"] > .999) & (l.spot <= 0); print("locked ground moved %.4f" % d[out_].max(initial=0), "inside: most %.2f" % d[e].max()); m_ = (l.marks <= 0) & (K["lock"] < .3) & e; print("held ground median %.3f most %.3f" % (np.median(d[m_]), d[m_].max())); print("outer thirds %.3f, ways" % d[(l.outer > 0) & e].max(initial=0), d[(l.outer <= 0) & (np.minimum(K["tread"], K["lane"]) <= 0) & (l.spot <= 0)].max(initial=0))
np.save(out + ".npy", h); np.save(out + ".old.npy", old); print("land", round(time.time() - t))
if len(sys.argv) > 3:
    P, T, K_, G, r = mesh15.rework(l, H, h, base, ruts, job["mesh"], wide=1.0, tol=(.02, .045, .14), say=lambda *a: None); c = P[T].mean(1); P0, T0, *_ = mesh15.load(R + "land.vmsh"); c0 = P0[T0].mean(1); n = lambda c: int(((c[:, 0] > b[0] + 6) & (c[:, 0] < b[1] - 6) & (c[:, 2] > b[2] + 6) & (c[:, 2] < b[3] - 6)).sum()); print("triangles in the piece", n(c0), "->", n(c), mesh15.sound(T)); mesh15.store(out + ".vmsh", P, T, K_, G); print("mesh", round(time.time() - t))
from PIL import Image
def sun(a, s=1): gz, gx = np.gradient(a, S); return np.clip((gx * .75 * s + .45 + gz * .4) / np.sqrt(1 + gx ** 2 + gz ** 2), 0, 1)
Image.fromarray((np.c_[sun(old), sun(h)] * 255).astype("u1")).save(out + ".png")

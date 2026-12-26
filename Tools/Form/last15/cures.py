import sys, json, pickle, numpy as np
from relief15 import *
q = pickle.load(open("../r15/r15.pickle", "rb")); job0 = json.load(open("r15.json")); n0 = job0["polish"]["from"]; am = q["amount"]; f = q["l"]; ruts0 = q["ruts"]
C = job0["cure_at"][n0:]; part = int(sys.argv[1]); done = set()
for n, x, z, r, m in C[part::2]:
    x0, z0 = np.floor(x) - 22, np.floor(z) - 22; b = (max(-256, x0), min(256, x0 + 44), max(-312, z0), min(264, z0 + 44)); job = json.loads(json.dumps(job0)); job["cutoff"] = -.327; crop = lambda a: a[int((b[2] + 312) * 4):int((b[3] + 312) * 4) + 1, int((b[0] + 256) * 4):int((b[1] + 256) * 4) + 1].astype(float); job["polish"]["old"] = old = crop(q["h"])
    l, H, h, *_ = build(job, b, lambda *a, **k: None); o = []
    for w in l.load("ways")["ways"]:
        if w["id"] != n: continue
        p = dense(np.array([[float(v) for v in a[:2]] for a in w["points"]]), .1); t = np.gradient(p, axis=0); t /= np.hypot(*t.T)[:, None] + 1e-9
        for s in (-.6, 0, .6):
            u = p + np.c_[-t[:, 1], t[:, 0]] * s; i = l.inside(u, -.5) & (np.hypot(u[:, 0] - x, u[:, 1] - z) < 3.5); v = [np.where(i[5:] & i[:-5], np.abs((lambda a: a[5:] - a[:-5])(l.at(g, *u.T))), 0) for g in (old, h)]; o.append((v[0].max(), v[1].max()))
    o = np.array(o); d = np.abs(h - old); near = np.hypot(l.X - x, l.Z - z) < 5; bed = (H["bed"] < .5) & near; print("cure part %.2f" % np.abs((l.h0 - old)[near & (np.abs(l.h0 - old) > .004)]).max(initial=0), n, x, z, "step %.2f -> %.2f" % tuple(o.max(0)), "within 1.2 m of the line, over .345 per .25 m: %d -> %d" % tuple(int((np.maximum(np.abs(np.diff(g, axis=0))[:, :-1], np.abs(np.diff(g, axis=1))[:-1]) > .345)[np.hypot(l.X - x, l.Z - z)[:-1, :-1] < 3].sum()) for g in (old, h)), "moved most %.2f" % d[near].max(), "stream bed moved %.3f" % d[bed].max(initial=0), flush=True)

import pickle, numpy as np, os
from relief15 import *
q = pickle.load(open("r15.pickle", "rb")); o = pickle.load(open("../r15/r15.pickle", "rb")); l, H = q["l"], q["H"]; X, Z = np.meshgrid(l.x, l.z); box = (44, 68, -182, -160)
e = np.hypot(np.maximum(np.maximum(box[0] - X, X - box[1]), 0), np.maximum(np.maximum(box[2] - Z, Z - box[3]), 0)); m = 1 - ease(0, 6, e); R = lambda s: s["ruts"](X.ravel(), Z.ravel()).reshape(l.shape); r0, r1 = R(o), R(q); a, b, ba, bb = o["h"], q["h"].copy(), o["base"], q["base"].copy(); print("ruts differ in cells", int((np.abs(r0 - r1) > .001).sum()), "most %.3f" % np.abs(r0 - r1).max())
fl = nd.maximum_filter(H["assault"], 1) > .5; f = (fl & (H["stream"] > 1.5) & (H["rock"] > 1))[1:-1, 1:-1]; step = lambda g: np.maximum(np.abs(g[2:, 1:-1] - g[:-2, 1:-1]), np.abs(g[1:-1, 2:] - g[1:-1, :-2])) > .45; s0 = step(a + r0) & f; old = nd.binary_dilation(s0, iterations=3)
for turn in range(8):
    h = b + (a - b) * m; bad = step(h + r1) & f & ~old; print("turn", turn, "new steps m2", bad.sum() / 16, "all", (step(h + r1) & f).sum() / 16, "before", s0.sum() / 16)
    if not bad.any(): break
    w = np.zeros(l.shape); w[1:-1, 1:-1] = nd.binary_dilation(bad, iterations=3); m = np.maximum(m, np.clip(1.6 * nd.gaussian_filter(w, 1.8), 0, 1))
q["h"] = b + (a - b) * m; q["base"] = bb + (ba - bb) * m; q["y"] = (q["h"] + r1).astype("f4"); print("turned back m2", round((m > .5).sum() / 16), "wood box", round((e == 0).sum() / 16)); pickle.dump(q, open("r15b.pickle", "wb"), 5); os.replace("r15.pickle", "r15.full.pickle"); os.replace("r15b.pickle", "r15.pickle")

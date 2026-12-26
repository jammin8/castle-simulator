import sys, json, pickle, hashlib, numpy as np
from relief15 import *
job = json.load(open("r15.json")); out = sys.argv[1]
q0 = pickle.load(open("../r15/r15.pickle", "rb")); job["polish"]["old"] = q0["h"].astype(float); l, H, h, base, ruts, x = build(job, None); keep_ = dict(l.keep, gate=l.gate, marks=l.marks, spot=l.spot, fade=l.fade); del l.marks, l.outer, l.keep, l.before, l.gate, l.spot, l.fade; l.job = {k: v for k, v in job.items() if k != "polish"}; y = h + ruts(l.X.ravel(), l.Z.ravel()).reshape(l.shape); print(x["info"], hashlib.sha256(y.tobytes()).hexdigest()[:16], flush=True)
keep = {k: H[k].astype("f4") if H[k].dtype == float else H[k] for k in ("k", "rock", "face", "men", "assault", "stream", "way", "lane", "firm", "tight", "cap")}; l.X = l.Z = None
np.savez_compressed("zones.npz", **{k: v.astype("f4") for k, v in keep_.items()}); pickle.dump(dict(l=l, H=keep, h=h, base=base, ruts=ruts, y=y.astype("f4"), info=x["info"], net=x["net"], amount=x["amount"].astype("f4"), grass=x["grass"]), open(out, "wb"), 5); print("saved", flush=True)

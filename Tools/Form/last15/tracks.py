import pickle, numpy as np, os
from relief15 import *
q = pickle.load(open("r15.pickle", "rb")); o = pickle.load(open("../r15/r15.pickle", "rb")); l = q["l"]; X, Z = np.meshgrid(l.x, l.z); q["ruts"].mute = o["ruts"].mute; r = q["ruts"](X.ravel(), Z.ravel()).reshape(l.shape); r0 = o["ruts"](X.ravel(), Z.ravel()).reshape(l.shape); print("ruts differ now %.4f" % np.abs(r - r0).max()); q["y"] = (q["h"] + r).astype("f4"); pickle.dump(q, open("r15b.pickle", "wb"), 5); os.replace("r15b.pickle", "r15.pickle"); np.save("ground.npy", q["y"].astype(float))

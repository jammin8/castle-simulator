import sys, os, json, numpy as np
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plan
root = sys.argv[1]; g = np.ones((1153, 1025), bool)
def line(l):
    for a, b in zip(l, l[1:]):
        n = int(max(abs(a[0] - b[0]), abs(a[1] - b[1])) * 3) + 2; x = np.linspace(a[0], b[0], n); z = np.linspace(a[1], b[1], n); i = np.round((x + 256) * 2).astype(int); j = np.round((z + 312) * 2).astype(int); k = (i >= 0) & (j >= 0) & (i < 1025) & (j < 1153); g[j[k], i[k]] = False
for l in json.load(open(root + "/now/tracks.json")).values(): line(l)
for w in json.load(open(root + "/ways.json"))["ways"]:
    if w["kind"] not in ("inside", "secret"): line([p for p in w["points"] if p])
for w in plan.WALLS.values(): line(w["line"])
line([(p[0], p[1]) for p in plan.DITCH])
for s in json.load(open(root + "/water.json"))["streams"].values(): line([(p["x"], p["z"]) for p in s["points"]])
(nd.distance_transform_edt(g) * 0.5).astype("f4").tofile(sys.argv[2])

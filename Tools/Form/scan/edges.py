import json
import sys

import numpy as np

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import vmsh

q = json.load(open(sys.argv[1]))
seen = {}
for x in q:
    seen.setdefault(x["mesh"], []).append(x)
for m, v in seen.items():
    p, t, _, _ = vmsh.load(m)
    c = p[t[:, 0]]
    e = np.linalg.norm(p[t[:, 0]] - p[t[:, 1]], axis=1)
    for x in v:
        b = np.array([float(a) for a in x["view"].split()[1:7]])
        d = np.linalg.norm(c - b[3:], axis=1)
        k = d < {"cliff": 5, "ground": 2}.get(x["kind"], 2.5)
        x["edge"] = round(float(np.median(e[k])), 3) if k.any() else None
        print(m.split("/")[-1], x["kind"], x["edge"], int(k.sum()), flush=True)
json.dump(q, open(sys.argv[2], "w"), indent=1)

import json
import sys

import numpy as np

out, drop, files = sys.argv[1], sys.argv[2], sys.argv[3:]
skip = {int(x) for x in drop.split(",") if x}
keep, at = [], []
for f in files:
    for k, q in enumerate(json.load(open(f))):
        if "pusty" in f and k in skip:
            continue
        v = np.array([float(x) for x in q["view"].split()[1:7]])
        d = (v[:3] - v[3:]) / np.linalg.norm(v[:3] - v[3:])
        if any(m == q["mesh"] and np.linalg.norm(p - v[3:]) < 1.0 and e @ d > 0.5 for m, p, e in at):
            continue
        at.append((q["mesh"], v[3:], d))
        keep.append(q)
json.dump(keep, open(out, "w"), indent=1)
print(len(keep), "real patches")

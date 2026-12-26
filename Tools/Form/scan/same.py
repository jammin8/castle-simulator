import json
import sys

import numpy as np

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from frames import aim
from measure import World

old, new, out_old, out_new = sys.argv[1:5]
want = {k: int(v) for k, v in (q.split("=") for q in sys.argv[5:] if "=" in q)}
q = [x for f in sys.argv[5:] if "=" not in f for x in json.load(open(f))]
w = World(old)
v = np.array([[float(x) for x in b["view"].split()[1:7]] for b in q])
d = aim(v[:, :3], v[:, 3:])
t, n, who, back = w.rays(np.repeat(v[:, :3], d.shape[1], 0), d.reshape(-1, 3))
t, back = t.reshape(len(q), -1), back.reshape(len(q), -1)
far = np.linalg.norm(v[:, :3] - v[:, 3:], axis=1)
good = (np.isfinite(t).mean(1) > 0.98) & (back.mean(1) < 0.01) & (np.nanmin(t, 1) > far * 0.3) & (np.nanmedian(t, 1) < far * 2.4)
keep = []
for kind, m in want.items():
    i = [k for k in range(len(q)) if q[k]["kind"] == kind and good[k]]
    print(kind, len(i), "of", sum(b["kind"] == kind for b in q), "views work in both rounds")
    keep += i[:m]
json.dump([dict(q[k], mesh=old) for k in keep], open(out_old, "w"), indent=1)
json.dump([dict(q[k], mesh=new) for k in keep], open(out_new, "w"), indent=1)

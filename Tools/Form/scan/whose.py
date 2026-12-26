import json
import os
import sys
from collections import Counter

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from frames import aim
from measure import World

w = World(sys.argv[1])
key = json.load(open(sys.argv[2]))
q = [(k, v) for k, v in key.items() if v["made"] != "none"]
v = np.array([[float(x) for x in b["ours"].split()[1:7]] for _, b in q])
d = aim(v[:, :3], v[:, 3:])
t, n, who, back = w.rays(np.repeat(v[:, :3], d.shape[1], 0), d.reshape(-1, 3))
who, t = who.reshape(len(q), -1), t.reshape(len(q), -1)
for i, (k, b) in enumerate(q):
    c = Counter(f"{w.part_of[j]}:{w.piece_of[j]}:{w.kind_of[j]}" for j in who[i][np.isfinite(t[i])])
    print(k, b["kind"], b["ours"][4:-3], " | ".join(f"{a} {100 * m // d.shape[1]}%" for a, m in c.most_common(4)))

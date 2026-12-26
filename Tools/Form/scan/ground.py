import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from facts import NAMES, REAL, WIDE, facts, real

KIND = {"foot": 0, "turf": 1, "trod": 2, "scree": 3, "rock": 4}
kind, now = sys.argv[1:3]
a = np.quantile(real(REAL[kind]), [.1, .5, .9], axis=0)
rows, n = {}, 0
for q in sys.argv[3:]:
    name, tool, bank = q.split("=")
    out = f"try/skin-{kind}-{name}.f32"
    subprocess.run([tool, now, bank, str(KIND[kind]), "40", out], check=True, stdout=subprocess.DEVNULL)
    h = np.fromfile(out, "<f4").astype(float).reshape(-1, 2, 160, 160)[:, :, 25:25 + WIDE, 25:25 + WIDE]
    n = len(h)
    if not n:
        sys.exit(f"{kind}: no such place in the world")
    rows[name] = np.median([facts(x[1]) for x in h], axis=0)
    rows[name + "-bare"] = np.median([facts(x[0]) for x in h], axis=0)
print(kind, n, "places | real lowest tenth, middle, highest tenth |", " | ".join(rows), "(bare: only the tiles, without the shape of the land)")
for k, m in enumerate(NAMES):
    print(f"{m:8s} {a[0, k]:7.2f} {a[1, k]:7.2f} {a[2, k]:7.2f} | " + " | ".join(f"{v[k]:7.2f}{'    ' if a[0, k] <= v[k] <= a[2, k] else ' OUT'}" for v in rows.values()))

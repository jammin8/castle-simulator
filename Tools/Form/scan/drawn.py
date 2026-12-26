import os
import subprocess
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import newer as nw

KIND = {"foot": 0, "trod": 2}


def places(kind, tool, now, bank, many=40):
    out = f"try/drawn-{kind}-{os.path.basename(bank)}.f32"
    subprocess.run([tool, now, bank, str(KIND[kind]), str(many), out], check=True, stdout=subprocess.DEVNULL)
    return np.fromfile(out, "<f4").astype(float).reshape(-1, 2, 160, 160)


if __name__ == "__main__":
    tool, now = sys.argv[1:3]
    for kind in KIND:
        real = np.array([nw.full(kind, q) for q in nw.windows(kind)])
        low, mid, high = np.quantile(real, [.1, .5, .9], axis=0)
        n, rows = nw.SMALL[kind], []
        for bank in sys.argv[3:]:
            h = places(kind, tool, now, bank)
            rows += [np.median([nw.full(kind, q[j, 40:40 + n, 40:40 + n]) for q in h], 0) for j in (0, 1)]
        print(kind, len(h), "places | real low, middle, high |", " | ".join(f"{os.path.basename(b)} {w}" for b in sys.argv[3:] for w in ("bare", "with land")))
        for k, m in enumerate(nw.names(kind)):
            print(f"  {m:8s} {low[k]:7.2f} {mid[k]:7.2f} {high[k]:7.2f} | " + " | ".join(f"{v[k]:7.2f} {'   ' if low[k] <= v[k] <= high[k] else 'OUT'}" for v in rows))

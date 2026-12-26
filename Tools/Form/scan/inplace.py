import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from facts import NAMES, REAL, STEP, WIDE, facts, real


def patch(world, now, bank, tool, at, k):
    out = f"try/inplace-{os.getpid()}-{k}.vmsh"
    subprocess.run([tool, world, now, bank, out, ",".join(f"{v:.3f}" for v in at), "7", "0.035"], check=True, stdout=subprocess.DEVNULL)
    with open(out, "rb") as f:
        f.read(4)
        n = np.frombuffer(f.read(8), "<u4")
        p = np.frombuffer(f.read(int(n[0]) * 24), "<f8").reshape(-1, 3)
    os.remove(out)
    p = p[np.linalg.norm(p - at, axis=1) < 4.2]
    m = np.median(p, 0)
    n = np.linalg.svd(p[:: max(1, len(p) // 5000)] - m, full_matrices=False)[2][2]
    n = n if n[1] > 0 else -n
    r = np.cross([0, 0, 1.0], n)
    r /= np.linalg.norm(r)
    u = np.cross(n, r)
    a, b, h = (p - m) @ r, (p - m) @ u, (p - m) @ n
    i, j = np.floor(b / STEP + WIDE / 2).astype(int), np.floor(a / STEP + WIDE / 2).astype(int)
    ok = (i >= 0) & (i < WIDE) & (j >= 0) & (j < WIDE)
    c = np.bincount(i[ok] * WIDE + j[ok], minlength=WIDE ** 2).reshape(WIDE, WIDE)
    f = np.bincount(i[ok] * WIDE + j[ok], h[ok], minlength=WIDE ** 2).reshape(WIDE, WIDE) / np.maximum(c, 1)
    return f[tuple(ndimage.distance_transform_edt(c == 0, return_distances=False, return_indices=True))]


if __name__ == "__main__":
    kind, frames, world, now = sys.argv[1:5]
    spots = [np.array([float(x) for x in q["view"].split()[4:7]]) for q in json.load(open(frames))]
    a = np.quantile(real(REAL[kind]), [.1, .5, .9], axis=0)
    rows = {}
    for q in sys.argv[5:]:
        name, tool, bank = q.split("=")
        with ThreadPoolExecutor(3) as e:
            rows[name] = np.median([facts(h) for h in e.map(lambda t: patch(world, now, bank, tool, t[1], f"{name}{t[0]}"), enumerate(spots))], axis=0)
    print(kind, len(spots), "places | real: lowest tenth / middle / highest tenth |", " | ".join(rows))
    for k, n in enumerate(NAMES):
        print(f"{n:8s} {a[0, k]:7.2f} {a[1, k]:7.2f} {a[2, k]:7.2f} | " + " | ".join(f"{v[k]:7.2f}{'' if a[0, k] <= v[k] <= a[2, k] else ' OUT'}" for v in rows.values()))

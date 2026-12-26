import json
import os
import sys
import time

import numpy as np
from scipy import ndimage
from scipy.spatial import Delaunay, cKDTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vmsh


def thin(a, cell):
    q = np.floor(a[:, :2] / cell).astype(np.int64)
    q -= q.min(0)
    key = q[:, 0] * (q[:, 1].max() + 1) + q[:, 1]
    order = np.lexsort((-a[:, 2], key))
    first = np.r_[True, np.diff(key[order]) != 0]
    return a[order[first]]


def drape(source, out, half, cell, area, keep_all=False):
    start = time.time()
    a = np.load(source + "/points.npy")
    a = a[(np.abs(a[:, 0]) < half) & (np.abs(a[:, 1]) < half)]
    c = a[:, 3].astype(int)
    built = np.isin(c, (6, 17, 64, 67))
    ground = np.isin(c, (2, 9))
    solid = built | ground | keep_all
    if (c == 1).any() and built.any() and not keep_all:
        loose = np.flatnonzero(c == 1)
        near, _ = cKDTree(a[built, :3]).query(a[loose, :3], distance_upper_bound=0.6)
        solid[loose[np.isfinite(near)]] = True
    a = a[solid]
    a = thin(a, cell)
    tree = cKDTree(a[:, :2])
    near, who = tree.query(a[:, :2], k=9, workers=4)
    around = a[who[:, 1:], 2]
    lone = (a[:, 2] - np.sort(around, 1)[:, -2] > 0.8) | (np.sort(around, 1)[:, 1] - a[:, 2] > 1.5)
    a = a[~lone]
    t = Delaunay(a[:, :2]).simplices
    p = np.c_[a[:, 0], a[:, 2], -a[:, 1]].astype(float)
    u, v = p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]]
    flip = u[:, 2] * v[:, 0] - u[:, 0] * v[:, 2] < 0
    t[flip] = t[flip][:, ::-1]
    wide = np.max([np.hypot(*(a[t[:, i], :2] - a[t[:, (i + 1) % 3], :2]).T) for i in range(3)], 0)
    t = t[wide < 14]
    wall = np.isin(a[:, 3].astype(int), (6, 17, 64, 67, 1))
    kind = (wall[t].sum(1) >= 2).astype("u1")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    vmsh.save(out, p, t, kind, [("cliff", "land"), ("wall_face", "built")], os.path.basename(source))
    with open(out + ".views", "w") as f:
        f.write(f"area 0 0 {area}\n")
        top = np.percentile(p[np.hypot(p[:, 0], p[:, 2]) < 15, 1], 80)
        for name, turn in (("north", 0), ("east", 90), ("south", 180), ("west", 270)):
            s, k = np.sin(np.radians(turn)), np.cos(np.radians(turn))
            f.write(f"{name} fly {s * half * 0.62:.1f} {top + 28:.1f} {-k * half * 0.62:.1f} 0 {top - 8:.1f} 0 38\n")
    print(out, len(p), "points", len(t), "triangles", int(kind.sum()), "built", int(lone.sum()), "lone", round(time.time() - start, 1), "s", flush=True)


if __name__ == "__main__":
    drape(sys.argv[1], sys.argv[2], float(sys.argv[3]), float(sys.argv[4]), float(sys.argv[5]), len(sys.argv) > 6)

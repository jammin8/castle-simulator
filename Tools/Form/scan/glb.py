import json
import os
import sys

import numpy as np
import trimesh

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vmsh


def load(path):
    s = trimesh.load(path, process=False, skip_materials=True) if path.endswith(".obj") else trimesh.load(path, process=False)
    if isinstance(s, trimesh.Scene):
        s = s.to_geometry()
    return np.asarray(s.vertices, float), np.asarray(s.faces, np.int64)


def weld(p, t, grid):
    q = np.round((p - p.min(0)) / grid).astype(np.int64)
    _, first, back = np.unique(q, axis=0, return_index=True, return_inverse=True)
    t = back.ravel()[t]
    t = t[(t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])]
    return p[first], t


if __name__ == "__main__":
    src, out = sys.argv[1:3]
    p, t = load(src)
    size = p.max(0) - p.min(0)
    p, t = weld(p, t, size.max() * 1e-7)
    e = np.linalg.norm(p[t[:, 0]] - p[t[:, 1]], axis=1)
    p -= [(p[:, 0].max() + p[:, 0].min()) / 2, p[:, 1].min(), (p[:, 2].max() + p[:, 2].min()) / 2]
    vmsh.save(out, p, t, None, [("wall_face", "built")], os.path.basename(out)[:-5])
    print(out, len(p), "points", len(t), "triangles", "size", np.round(size, 3), "median edge", round(float(np.median(e)), 4), flush=True)

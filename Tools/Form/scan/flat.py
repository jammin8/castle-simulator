import json
import os
import sys

import numpy as np
from scipy.spatial import cKDTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from measure import World

LENS = 44.0


def fan(eye, look, nx, ny, wide=1.0):
    f = look - eye
    f /= np.linalg.norm(f, axis=1)[:, None]
    r = np.cross(f, [0, 1.0, 0])
    r /= np.linalg.norm(r, axis=1)[:, None]
    u = np.cross(r, f)
    k = np.tan(np.radians(LENS / 2)) * wide
    x, y = np.meshgrid(np.linspace(-k, k, nx), np.linspace(k, -k, ny) * 7 / 9)
    x, y = x.ravel(), y.ravel()
    return f, r, u, x, y, f[:, None] + r[:, None] * x[None, :, None] + u[:, None] * y[None, :, None]


def faces(w, far, want, rng, only=None, tries=5000, apart=1.2, skip=()):
    ok = np.abs(w.n[:, 1]) < 0.4
    if w.ours:
        ok &= np.isin(np.array([w.names.get(k, "") for k in range(256)]), ["wall_face", "lower_course", "dressed", "rubble", "opening"])[w.k]
    pool = np.flatnonzero(ok)
    p = w.area[pool]
    pick = rng.choice(pool, tries, p=p / p.sum())
    some = rng.choice(len(w.mid), min(len(w.mid), 120000), p=w.area / w.area.sum())
    near = cKDTree(w.mid[some]).query_ball_point(w.mid[pick], 0.8)
    g = np.array([w.n[some[q]].mean(0) if len(q) else [0, 0, 0] for q in near])
    flat = g * [1, 0, 1]
    size = np.linalg.norm(flat, axis=1)
    good = size > 0.5
    at, flat = w.mid[pick][good], (flat / np.maximum(size, 1e-9)[:, None])[good]
    a = rng.normal(0, np.radians(9), len(at))
    c, s = np.cos(a), np.sin(a)
    d = np.c_[flat[:, 0] * c - flat[:, 2] * s, 0 * a, flat[:, 0] * s + flat[:, 2] * c]
    eye = at + d * far + np.c_[a * 0, rng.uniform(-0.5, 0.3, len(a)) * far / 4.4, a * 0]
    nx, ny = 34, 26
    f, r, u, x, y, ray = fan(eye, at, nx, ny, 1.3)
    long = np.linalg.norm(ray, axis=2)
    t, n, who, back = w.rays(np.repeat(eye, nx * ny, 0), (ray / long[:, :, None]).reshape(-1, 3))
    z = t.reshape(-1, nx * ny) / long
    back = back.reshape(-1, nx * ny)
    hit = np.isfinite(z)
    mine = np.ones_like(hit)
    if only:
        own = np.array([q.startswith(only) for q in w.piece_of] + [False])
        mine = own[np.where(hit, who.reshape(-1, nx * ny), -1)]
    out, held = [], np.zeros((0, 3))
    for i in np.flatnonzero((hit.mean(1) > 0.997) & (mine.mean(1) > 0.999) & (back.mean(1) < 0.02)):
        h = hit[i]
        if not 0.8 * far < np.median(z[i][h]) < 1.25 * far or z[i][h].min() < 0.7 * far:
            continue
        full = np.where(h, z[i], np.median(z[i][h])).reshape(ny, nx)
        rise = full[1:-1, 1:-1] - (full[:-2, 1:-1] + full[2:, 1:-1] + full[1:-1, :-2] + full[1:-1, 2:]) / 4
        if np.median(np.abs(rise)) < 0.0012:
            continue
        q = eye[i] + z[i][:, None] * ray[i]
        q = q[h]
        m = q.mean(0)
        _, _, v = np.linalg.svd(q - m, full_matrices=False)
        off = (q - m) @ v[2]
        if abs(v[2, 1]) > 0.3 or np.std(off) > 0.07 or np.abs(off).max() > 0.42:
            continue
        if len(held) and np.linalg.norm(held - at[i], axis=1).min() < apart:
            continue
        held = np.r_[held, at[i:i + 1]]
        out.append(dict(kind="wall", mesh=w.path, rise=round(1000 * float(np.median(np.abs(rise))), 1), view="fly " + " ".join(f"{b:.3f}" for b in np.r_[eye[i], at[i]]) + f" {LENS:.0f}", bend=round(float(np.std(off)), 3), deep=round(float(np.abs(off).max()), 2)))
        if len(out) >= want:
            break
    return out


if __name__ == "__main__":
    path, out, seed, far, want = sys.argv[1:6]
    w = World(path)
    q = faces(w, float(far), int(want), np.random.default_rng(int(seed)), *(sys.argv[6:7]), tries=int(os.environ.get('TRIES', 5000)))
    json.dump(q, open(out, "w"), indent=1)
    print(os.path.basename(path), len(q))

import hashlib
import numpy as np
from manifold3d import Manifold


def seeded(name):
    return np.random.default_rng(int.from_bytes(hashlib.sha256(f"wear/{name}".encode()).digest()[:8], "little"))


def spaced(start, stop, step, name, vary=0.1):
    r, count = seeded(f"{name} spacing"), max(1, int(round((stop - start) / step)))
    gaps = 1 + np.clip(r.normal(0, vary, count), -1.8 * vary, 1.8 * vary)
    at = start + (stop - start) * np.r_[0, np.cumsum(gaps)] / gaps.sum()
    return [float(v) for v in at]


def corners(solid):
    m = solid.to_mesh()
    p = np.unique(np.round(np.asarray(m.vert_properties, float)[:, :3], 5), axis=0)
    return p


def shaved(solid, normal, at, deep):
    if deep <= 0:
        return solid
    out = solid.trim_by_plane(tuple(float(-v) for v in normal), float(-(at @ normal) + deep))
    return out if not out.is_empty() and out.volume() > 0.6 * solid.volume() else solid


def worn(solid, name, face=None, sink=0.0, vary=0.08, chip=(0.01, 0.035), broken=0.125, stone=True):
    r = seeded(name)
    p = corners(solid)
    if len(p) < 4:
        return solid
    low, high = p.min(0), p.max(0)
    mid, size = (low + high) / 2, high - low
    out = np.zeros(3) if face is None else np.array([face[0], 0.0, face[-1]], float)
    if out.any():
        out /= np.linalg.norm(out)
    side = np.array([-out[2], 0.0, out[0]]) if out.any() else np.array([1.0, 0.0, 0.0])
    axes = np.array([side, [0.0, 1.0, 0.0], np.cross(side, [0.0, 1.0, 0.0])])
    grow = 1 + r.uniform(-vary, vary, 3)
    frame = axes.T @ np.diag(grow) @ axes
    back = (p - mid) @ out if out.any() else np.zeros(1)
    hold = mid + out * back.min() if out.any() else mid
    move = hold - frame @ hold - out * sink
    made = solid.transform(np.c_[frame, move])
    p = corners(made)
    small = min(v for v in np.ptp(p @ axes.T, axis=0) if v > 1e-4)
    top = min(chip[1], 0.22 * small)
    least = min(chip[0], 0.5 * top)
    mid = (p.min(0) + p.max(0)) / 2
    front = [v for v in p if not out.any() or (v - mid) @ out > -1e-3]
    cuts = int(r.integers(4, 8)) if stone else int(r.integers(1, 4))
    for _ in range(cuts):
        v = front[int(r.integers(len(front)))]
        want = axes @ (v - mid)
        want = np.sign(want) * r.uniform(0.25, 1.0, 3)
        if r.random() < 0.6:
            want[int(r.integers(3))] *= 0.12
        n = axes.T @ want
        if not np.linalg.norm(n) > 1e-6 or (out.any() and n @ out < -1e-6):
            continue
        n /= np.linalg.norm(n)
        q = corners(made)
        made = shaved(made, n, q[np.argmax(q @ n)], r.uniform(least, top))
    if stone and r.random() < broken:
        v = front[int(r.integers(len(front)))]
        n = axes.T @ (np.sign(axes @ (v - mid)) * r.uniform(0.5, 1.0, 3)) + out * 0.4
        n /= np.linalg.norm(n)
        q = corners(made)
        made = shaved(made, n, q[np.argmax(q @ n)], r.uniform(0.6, 0.95) * small)
    return made


def bowed(solid, name, bend=0.025, step=0.6):
    r = seeded(f"{name} bow")
    p = corners(solid)
    size = np.ptp(p, axis=0)
    k = int(np.argmax(size))
    low, long = p.min(0)[k], size[k]
    if long < 1.0:
        return solid
    others = [i for i in range(3) if i != k]
    much = r.uniform(0.35, 1.0, 2) * r.choice([-1, 1], 2) * min(bend, 0.012 * long)
    def turn(v):
        v = np.array(v, float)
        t = (v[:, k] - low) / long
        for i, m in zip(others, much):
            v[:, i] += m * 4 * t * (1 - t)
        return v
    return solid.refine_to_length(step).warp_batch(turn)

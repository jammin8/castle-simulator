import json
import os
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import equal
import vmsh

FOV, OVER = 44.0, 1.5


def seen(p, eye, look, name, cell):
    f = look - eye
    far = np.linalg.norm(f)
    f /= far
    r = np.cross(f, [0, 1.0, 0])
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    q = p - eye
    z = q @ f
    ok = (z > 0.8) & (z < 60)
    q, z = q[ok], z[ok]
    half = np.tan(np.radians(FOV / 2)) * OVER
    a, b = q @ r / z / half, q @ u / z / half / (7 / 9)
    ok = (np.abs(a) < 1) & (np.abs(b) < 1)
    a, b, z = a[ok], b[ok], z[ok]
    nx = int(2 * half * far / cell)
    ny = int(nx * 7 / 9)
    i, j = ((a + 1) / 2 * nx).astype(int), ((1 - b) / 2 * ny).astype(int)
    i, j = np.minimum(i, nx - 1), np.minimum(j, ny - 1)
    k = j * nx + i
    front = np.full(nx * ny, np.inf)
    np.minimum.at(front, k, z)
    front = ndimage.minimum_filter(front.reshape(ny, nx), 5).ravel()
    use = z < front[k] + 0.12 + 0.02 * z
    w = np.bincount(k[use], minlength=nx * ny).reshape(ny, nx).astype(float)
    s = np.bincount(k[use], z[use], minlength=nx * ny).reshape(ny, nx)
    d = np.where(w > 0, s / np.maximum(w, 1), 0)
    share = ndimage.uniform_filter((w > 0).astype(float), 11)
    hole = w == 0
    full = float((share > 0.04).mean())
    d = d[tuple(ndimage.distance_transform_edt(hole, return_distances=False, return_indices=True))]
    m = ndimage.median_filter(d, 3)
    d = np.where(np.abs(d - m) > 0.05, m, d)
    y, x = np.mgrid[0:ny, 0:nx]
    ray = f + r * (((x + 0.5) / nx * 2 - 1) * half)[..., None] + u * ((1 - (y + 0.5) / ny * 2) * half * 7 / 9)[..., None]
    v = (eye + ray * d[..., None]).reshape(-1, 3)
    g = np.arange(nx * ny).reshape(ny, nx)
    a, b, c, e = g[:-1, :-1].ravel(), g[:-1, 1:].ravel(), g[1:, :-1].ravel(), g[1:, 1:].ravel()
    t = np.r_[np.c_[a, c, b], np.c_[b, c, e]]
    t = t[(share.ravel()[t] > 0.04).all(1)]
    vmsh.save(name, v, t)
    return full, 1 - float(hole.mean())


def tree(p, size=0.5):
    k = np.floor(p[:, [0, 2]] / size).astype(np.int64)
    low = k.min(0)
    k -= low
    m = k.max(0) + 1
    g = np.full(m[0] * m[1], np.inf)
    np.minimum.at(g, k[:, 0] * m[1] + k[:, 1], p[:, 1])
    h = g.reshape(m)
    far, i = ndimage.distance_transform_edt(~np.isfinite(h), return_indices=True)
    g = np.where(far < 6, h[tuple(i)], np.inf).ravel()
    return lambda x, z: g[np.clip(int(x / size) - low[0], 0, m[0] - 1) * m[1] + np.clip(int(z / size) - low[1], 0, m[1] - 1)]


if __name__ == "__main__":
    path, name, cell = sys.argv[1], sys.argv[2], float(sys.argv[3])
    p = np.load(path)[:, :3].astype(float)
    p = np.c_[p[:, 0], p[:, 2], -p[:, 1]]
    ground = tree(p)
    todo = []
    for n, q in enumerate(sys.argv[4:]):
        x, z, tx, tz, *more = [float(v) for v in q.split(",")]
        rise = more[0] if more else 0.6
        z, tz = -z, -tz
        eye, look = np.array([x, ground(x, z) + 1.65, z]), np.array([tx, ground(tx, tz) + rise, tz])
        if np.isfinite(eye).all() and np.isfinite(look).all():
            todo.append((f"{name}-{n}", eye, look))
        else:
            print(name, n, "no ground there")
    out = []
    for n, eye, look in todo:
        full, dense = seen(p, eye, look, f"real/{n}.vmsh", cell)
        out.append(dict(kind="", mesh=f"real/{n}.vmsh", view="fly " + " ".join(f"{v:.3f}" for v in [*eye, *look]) + " 44", full=round(full, 3)))
        print(n, "seen", round(full, 2), "cells with points", round(dense, 2), "far", round(float(np.linalg.norm(eye - look)), 1), flush=True)
    os.makedirs("try/splat", exist_ok=True)
    with ThreadPoolExecutor(3) as e:
        list(e.map(lambda q: equal.shoot(q["mesh"], q["view"], "left", 0.028, "try/splat/" + q["mesh"][5:-5], None), out))
    s = Image.new("L", (4 * 460, (len(out) + 3) // 4 * 370), 255)
    for k, q in enumerate(out):
        s.paste(Image.open("try/splat/" + q["mesh"][5:-5] + ".png").convert("L").resize((450, 350)), (k % 4 * 460, k // 4 * 370 + 15))
        ImageDraw.Draw(s).text((k % 4 * 460, k // 4 * 370), q["mesh"][5:-5], fill=0)
    s.save(f"try/splat/{name}.png")
    json.dump(out, open(f"try/splat/{name}.json", "w"), indent=1)

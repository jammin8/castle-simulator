import json
import os
import sys

import laspy
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from shade import shade

STEP, WIDE, CELL = 0.04, 160, 4.0


def read(path, most=45000000):
    out = []
    with laspy.open(path) as f:
        skip = max(1, -(-f.header.point_count // most))
        for c in f.chunk_iterator(4000000):
            out.append(np.c_[np.asarray(c.x), np.asarray(c.y), np.asarray(c.z)][::skip] - f.header.mins)
    return np.concatenate(out).astype("f4"), skip


def cut(p):
    m = np.median(p, 0)
    for _ in range(3):
        _, _, v = np.linalg.svd((p - m)[:: max(1, len(p) // 4000)], full_matrices=False)
        n = v[2] if v[2][2] > 0 else -v[2]
        h = (p - m) @ n
        p = p[np.abs(h - np.median(h)) < 1.6]
        m = np.median(p, 0)
    r = np.cross([0, 0, 1.0], n)
    r /= max(np.linalg.norm(r), 1e-9)
    u = np.cross(n, r)
    a, b, h = (p - m) @ r, (p - m) @ u, (p - m) @ n
    i, j = np.floor(b / STEP + WIDE / 2).astype(int), np.floor(a / STEP + WIDE / 2).astype(int)
    ok = (i >= 0) & (i < WIDE) & (j >= 0) & (j < WIDE)
    k = (WIDE - 1 - i[ok]) * WIDE + j[ok]
    w = np.bincount(k, minlength=WIDE ** 2).reshape(WIDE, WIDE).astype(float)
    s = np.bincount(k, h[ok], minlength=WIDE ** 2).reshape(WIDE, WIDE)
    q = np.bincount(k, h[ok] ** 2, minlength=WIDE ** 2).reshape(WIDE, WIDE)
    f = np.where(w > 0, s / np.maximum(w, 1), np.nan)
    wild = np.sqrt(np.maximum(q / np.maximum(w, 1) - np.nan_to_num(f) ** 2, 0)) > 0.06
    hole = w == 0
    f = f[tuple(ndimage.distance_transform_edt(hole, return_distances=False, return_indices=True))] if (~hole).any() else f
    full = 1 - (ndimage.uniform_filter(hole.astype(float), 5) > 0.7).mean()
    return f - np.nanmean(f), dict(lean=round(float(np.degrees(np.arccos(min(1, n[2])))), 1), full=round(float(full), 3), dense=round(float(w.sum() / (WIDE * STEP) ** 2)), wild=round(float(wild.mean()), 3))


if __name__ == "__main__":
    name, path, low, high, want, out = sys.argv[1], sys.argv[2], float(sys.argv[3]), float(sys.argv[4]), int(sys.argv[5]), sys.argv[6]
    store = f"try/points-{name}.npz"
    if not os.path.exists(store):
        p, skip = read(path)
        c = np.floor(p / CELL).astype(np.int64)
        big = c.max(0) + 3
        key = ((c[:, 0] + 1) * big[1] + c[:, 1] + 1) * big[2] + c[:, 2] + 1
        order = np.argsort(key)
        np.savez(store, p=p[order], key=key[order], big=big)
    z = np.load(store)
    p, key, big = z["p"], z["key"], z["big"]
    print(name, len(p), "points, size", p.max(0).round(), flush=True)
    rng = np.random.default_rng(4)
    held, seen, tried = [], [], 0
    around = [(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1)]
    for s in rng.integers(len(p), size=1500):
        at = p[s]
        if seen and np.linalg.norm(np.array(seen) - at, axis=1).min() < 5:
            continue
        tried += 1
        q = np.floor(at / CELL).astype(np.int64)
        part = []
        for d in around:
            x, y, z = q + d + 1
            t = (x * big[1] + y) * big[2] + z
            i, j = np.searchsorted(key, [t, t + 1])
            part.append(p[i:j])
        w = np.concatenate(part).astype(float)
        w = w[np.linalg.norm(w - at, axis=1) < 4.7]
        if len(w) < 12000:
            continue
        h, f = cut(w)
        if not low <= f["lean"] <= high or f["full"] < 0.995 or f["wild"] > 0.05 or np.abs(h).max() > 1.3:
            continue
        seen.append(at)
        held.append(dict(f, site=name, h=h.astype("f4")))
        if len(held) >= want:
            break
    print(name, len(held), "of", tried, flush=True)
    if held:
        np.savez_compressed(out + ".npz", h=np.stack([q["h"] for q in held]), about=json.dumps([{k: v for k, v in q.items() if k != "h"} for q in held]))
        sheet = Image.new("L", (6 * 230, (len(held) + 5) // 6 * 245), 255)
        d = ImageDraw.Draw(sheet)
        for i, q in enumerate(held):
            x, y = i % 6 * 230, i // 6 * 245
            sheet.paste(Image.fromarray(shade(ndimage.gaussian_filter(q["h"].astype(float), 0.75), STEP)).resize((226, 226), Image.BICUBIC), (x, y + 14))
            d.text((x + 2, y + 1), f"{i} {name} {q['lean']:.0f} deg {q['dense']}/m2 wild {q['wild']}", fill=0)
        sheet.save(out + ".png")

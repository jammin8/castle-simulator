import json, struct, sys, time
import numpy as np
from rays import Rays

REACH = {"bracket": 13.0, "lantern": 8.0, "brazier": 17.0, "small": 8.0, "niche": 8.0}
KIND = {"bracket": 0, "lantern": 1, "brazier": 2, "small": 3, "niche": 4}
RANK = {"always": 0, "evening": 1, "spare": 2}
SUB = np.array([(1, 1, 1), (1, -1, -1), (-1, 1, -1), (-1, -1, 1)]) * 0.25


def main():
    mesh, path, out = sys.argv[1:4]
    began = time.time()
    lamps = json.load(open(path))["lamps"]
    F = np.array([l["flame"] for l in lamps])
    R = np.array([REACH[l["kind"]] for l in lamps])
    ray = Rays(mesh, [v for k in range(3) for v in (F[:, k].min() - 60, F[:, k].max() + 60)])
    low = np.floor((F - R[:, None]).min(0)).astype(int)
    high = np.ceil((F + R[:, None]).max(0)).astype(int)
    boxes, cells, who = [], [], []
    for i, (f, r) in enumerate(zip(F, R)):
        a = np.floor(f - r - low).astype(int)
        n = np.ceil(f + r - low).astype(int) - a
        g = np.stack(np.meshgrid(*[np.arange(k) for k in n], indexing="ij"), -1).reshape(-1, 3)
        c = g + a + low + 0.5
        near = ((c - f) ** 2).sum(1) < (r + 0.8) ** 2
        boxes.append((a, n))
        cells.append(g[near])
        who.append(np.full(near.sum(), i))
    C, who = np.concatenate(cells), np.concatenate(who)
    A = np.array([b[0] for b in boxes])
    seen = np.zeros(len(C), np.float32)
    centre = C + A[who] + low + 0.5
    for s in SUB:
        for k in range(0, len(C), 1500000):
            j = slice(k, k + 1500000)
            d = centre[j] + s - F[who[j]]
            seen[j] += ray(F[who[j]], d, 1.0)[:, 0] >= 1
    seen /= len(SUB)
    bricks, rows, at = [], [], 0
    for i, l in enumerate(lamps):
        a, n = boxes[i]
        v = np.zeros(n, np.float32)
        m = who == i
        v[tuple(C[m].T)] = seen[m]
        p = np.pad(v, 1)
        total, count = np.zeros_like(v), np.zeros_like(v)
        for ax in range(3):
            for s in (0, 2):
                q = p[tuple(slice(s, s + n[k]) if k == ax else slice(1, 1 + n[k]) for k in range(3))]
                total += q
                count += q > 0
        v = np.maximum(v, np.where(v < 0.5, total / np.maximum(count, 1) * 0.85, 0))
        b = np.round(v * 255).astype(np.uint8)
        full = np.argwhere(b > 3)
        if len(full):
            x, y = full.min(0), full.max(0) + 1
        else:
            x, y = np.zeros(3, int), np.ones(3, int)
        b = b[x[0]:y[0], x[1]:y[1], x[2]:y[2]].transpose(2, 1, 0)
        o, n = a + x, y - x
        rows.append(struct.pack("<16f8i", *l["flame"], l["strength"], *l["at"], KIND[l["kind"]], *l["normal"], l["turn"], R[i], RANK[l.get("rank", "always")], 0, 0, *map(int, o), at, *map(int, n), 0))
        bricks.append(b.tobytes())
        at += b.size
    size = high - low
    size = (np.ceil(size / 8) * 8).astype(int)
    with open(out, "wb") as f:
        f.write(b"LAMP" + struct.pack("<2I3i3i", 1, len(lamps), *map(int, low), *map(int, size)) + b"".join(rows) + b"".join(bricks))
    print(len(lamps), "lamps,", len(C), "cells x 4 rays, grid", size, "from", low, f"bricks {at / 1e6:.1f} MB, {time.time() - began:.0f} s")


main()

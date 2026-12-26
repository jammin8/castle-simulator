import json
import sys

import numpy as np
from scipy.spatial import cKDTree

import os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from measure import World

RNG = np.random.default_rng(5)
HALF, SPANS = 10.0, [0.2, 0.5, 1.0, 2.0, 5.0]


def pieces(s, h, slack):
    keep, stack = {0, len(s) - 1}, [(0, len(s) - 1)]
    while stack:
        a, b = stack.pop()
        if b - a < 2:
            continue
        line = h[a] + (h[b] - h[a]) * (s[a:b + 1] - s[a]) / (s[b] - s[a])
        d = np.abs(h[a:b + 1] - line) / np.hypot(1, (h[b] - h[a]) / (s[b] - s[a]))
        k = int(np.argmax(d))
        if d[k] > slack:
            keep.add(a + k)
            stack += [(a, a + k), (a + k, b)]
    return sorted(keep)


def main():
    path, out = sys.argv[1:3]
    given = dict(q.split("=", 1) for q in sys.argv[3:])
    count = int(given.get("count", 500))
    w = World(path)
    step = max(0.1, round(w.edge, 2))
    use = np.ones(len(w.t), bool)
    if w.ours:
        use = np.array([k in ("cliff", "ledge", "scree", "boulder", "slab", "rock", "cut", "broken", "boulders", "coarse_scree", "crag") for k in w.kind_of])
        owner = w.t * 0
        names = w.names
        use = np.isin(w.k, [i for i, n in names.items() if n in ("cliff", "ledge", "slab", "rock", "crag", "broken", "cut", "face", "boulders")])
    if "box" in given:
        a = np.array([float(v) for v in given["box"].split(",")])
        use &= ((w.mid > a[:3]) & (w.mid < a[3:])).all(1)
    mid, n, area = w.mid[use], w.n[use], w.area[use]
    slope = np.degrees(np.arccos(np.clip(n[:, 1], -1, 1)))
    share = {f"{a} to {b}": round(float(area[(slope >= a) & (slope < b)].sum() / area.sum()), 3) for a, b in ((0, 20), (20, 35), (35, 50), (50, 65), (65, 80), (80, 90), (90, 181))}
    pick = RNG.choice(len(mid), min(len(mid), 400000), p=area / area.sum())
    m, q = mid[pick], n[pick]
    tree = cKDTree(m)
    lines = []
    for i in RNG.permutation(len(m))[:count * 8]:
        near = tree.query_ball_point(m[i], 6.0)
        if len(near) < 60:
            continue
        g = q[near].mean(0)
        size = np.linalg.norm(g)
        g = g / max(size, 1e-9)
        lean = np.degrees(np.arccos(np.clip(g[1], -1, 1)))
        if size < 0.5 or lean < 45 or lean > 110:
            continue
        side = np.cross([0, 1.0, 0], g)
        side /= np.linalg.norm(side)
        up = np.cross(g, side)
        c = m[near].mean(0)
        lines += [(c, g, up, 0, lean), (c, g, side, 1, lean)]
        if len(lines) >= 2 * count:
            break
    s = np.arange(-HALF, HALF + step / 2, step)
    o = np.concatenate([c + g * 6 + d * s[:, None] for c, g, d, _, _ in lines])
    v = np.concatenate([np.repeat(-g[None], len(s), 0) for c, g, d, _, _ in lines])
    t, _, _, back = w.rays(o, v)
    h = np.where((t > 11.5) | back, np.nan, 6 - t).reshape(len(lines), len(s))
    res = dict(mesh=path, step=step, lines=len(lines), slopes=share)
    for way, name in ((0, "up"), (1, "across")):
        rows = [i for i, q in enumerate(lines) if q[3] == way]
        z = h[rows]
        bend = {}
        for L in SPANS:
            k = int(round(L / step))
            if k < 1:
                continue
            d = np.abs((z[:, :-2 * k] + z[:, 2 * k:]) / 2 - z[:, k:-k])
            d = d[np.isfinite(d)]
            if len(d) > 300:
                bend[str(L)] = [round(float(np.median(d)) * 1000), round(float(np.percentile(d, 90)) * 1000)]
        res["bend_" + name] = bend
        for slack in (0.05, 0.25):
            if slack < step * 0.4:
                continue
            long_, turn, ledge, apart = [], [], [], []
            for i, row in zip(rows, z):
                ok = np.isfinite(row)
                if ok.mean() < 0.9:
                    continue
                f = np.interp(s, s[ok], row[ok])
                k = pieces(s, f, slack)
                a = np.diff(s[k])
                b = np.diff(f[k])
                size = np.hypot(a, b)
                long_ += list(size[1:-1])
                ang = np.degrees(np.arctan2(b, a))
                turn += list(np.abs(np.diff(ang)))
                if way == 0:
                    c, g, up = lines[i][:3]
                    run = np.abs(a * np.hypot(up[0], up[2]) * -1 + b * np.hypot(g[0], g[2]))
                    rise = a * up[1] + b * g[1]
                    flat = (np.degrees(np.arctan2(np.abs(rise), run)) < 35) & (run > 0.15)
                    ledge += list(run[flat])
                    apart.append(flat.sum() / 20)
            if len(long_) > 50:
                r = dict(straight_m=[round(float(v), 2) for v in np.percentile(long_, [10, 50, 90])], turn_deg=[round(float(v)) for v in np.percentile(turn, [10, 50, 90])])
                if ledge:
                    r["ledge_m"] = [round(float(v), 2) for v in np.percentile(ledge, [10, 50, 90])]
                    r["ledges_per_10m"] = round(float(np.mean(apart)) * 10, 2)
                res[f"{name}_{int(slack * 100)}cm"] = r
    json.dump(res, open(out, "w"), indent=1)
    print(json.dumps(res), flush=True)


if __name__ == "__main__":
    main()

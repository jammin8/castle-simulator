import json
import os
import sys

import numpy as np
from scipy.spatial import cKDTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from measure import World

BUILT = {"wall_face", "lower_course", "dressed"}
ROCK = {"cliff", "ledge", "slab", "rock", "crag", "broken", "cut", "face", "boulders"}
FAR = {"wall": 8.0, "foot": 6.5, "top": 11.0, "cliff": 16.0, "ground": 2.7}
WIDE, SHAPE, GRID = 44.0, 7 / 9, (12, 9)


def aim(eye, look):
    f = look - eye
    f /= np.linalg.norm(f, axis=1)[:, None]
    r = np.cross(f, [0, 1.0, 0])
    r /= np.linalg.norm(r, axis=1)[:, None]
    u = np.cross(r, f)
    k = np.tan(np.radians(WIDE / 2))
    x, y = np.meshgrid(np.linspace(-0.96, 0.96, GRID[0]) * k, np.linspace(0.96, -0.96, GRID[1]) * k * SHAPE)
    d = f[:, None] + r[:, None] * x.ravel()[None, :, None] + u[:, None] * y.ravel()[None, :, None]
    return d / np.linalg.norm(d, axis=2)[:, :, None]


def bend(x, hit, eye):
    out = np.full(len(x), np.inf)
    for i in range(len(x)):
        q = x[i][hit[i] & (np.linalg.norm(x[i] - eye[i], axis=1) < 9)]
        if len(q) > 20:
            q = q - q.mean(0)
            out[i] = np.linalg.svd(q, compute_uv=False)[2] / np.sqrt(len(q))
    return out


def lawn(x, now):
    n = {k: np.fromfile(f"{now}/relief-{k}.u8", "u1").reshape(1153, 1025).astype(float) for k in ("foot", "turf", "trod", "scree", "rock")}
    i, j = np.clip((x[..., 0] + 256) * 2, 0, 1024).astype(int), np.clip((x[..., 2] + 312) * 2, 0, 1152).astype(int)
    a = {k: v[j, i] for k, v in n.items()}
    good = a["turf"] > 4 * (a["foot"] + a["trod"] + a["scree"] + a["rock"])
    for f in ("road-plan.txt", "trod-plan.txt"):
        for line in open(f"{now}/{f}"):
            q = line.split()
            if len(q) < 7 or q[0] not in ("road", "trod", "lane"):
                continue
            wide, p = float(q[2]) * (1 if q[0] == "lane" else 0.5) + 1.0, np.array(q[3:], float)
            p = p[:len(p) // 2 * 2].reshape(-1, 2)
            t = np.linspace(0, 1, 9)[:, None, None]
            d, _ = cKDTree((p[:-1] + (p[1:] - p[:-1]) * t).reshape(-1, 2)).query(x[..., [0, 2]].reshape(-1, 2), distance_upper_bound=wide)
            good &= ~np.isfinite(d).reshape(good.shape)
    return good


def paths(w, now, want, rng, area=None):
    lines = []
    for f in ("road-plan.txt", "trod-plan.txt"):
        for line in open(f"{now}/{f}"):
            q = line.split()
            if len(q) > 6 and q[0] in ("road", "trod") and float(q[2]) < 4.4:
                p = np.array(q[3:], float)
                p = p[:len(p) // 2 * 2].reshape(-1, 2)
                s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
                if s[-1] > 8:
                    lines.append((q[1], s, p))
    eye, look, who = [], [], []
    for n, s, p in lines:
        for a in rng.uniform(1, s[-1] - 5, int(s[-1] * 2)):
            b, d = a + 2.7, rng.random() < 0.5
            if d:
                a, b = s[-1] - a, s[-1] - b
            e, l = [np.array([np.interp(v, s, p[:, 0]), np.interp(v, s, p[:, 1])]) for v in (a, b)]
            if area is None or np.hypot(*(e - area[:2])) < area[2]:
                eye.append(e), look.append(l), who.append(n)
    eye, look, who = np.array(eye), np.array(look), np.array(who)
    k = rng.permutation(len(eye))
    eye, look, who = eye[k], look[k], who[k]

    def stand(q):
        t, n, _, back = w.rays(np.c_[q[:, 0], np.full(len(q), 400.0), q[:, 1]], [0, -1.0, 0])
        return np.c_[q[:, 0], 400 - t, q[:, 1]], np.isfinite(t) & ~back & (n[:, 1] > 0.75)

    e, a = stand(eye)
    l, b = stand(look)
    ok = a & b & (np.abs(e[:, 1] - l[:, 1]) < 1.2)
    e, l, who = e[ok] + [0, 1.65, 0], l[ok], who[ok]
    d = aim(e, l)
    m = d.shape[1]
    t, n, piece, back = w.rays(np.repeat(e, m, 0), d.reshape(-1, 3))
    t, piece, back = t.reshape(-1, m), piece.reshape(-1, m), back.reshape(-1, m)
    hit = np.isfinite(t)
    own = np.array(w.kind_of + ["none"])
    land = np.array([q in {v for k, v in w.names.items() if w.side[k] == "land"} for q in own])
    free = (hit & land[np.where(hit, piece, -1)]).sum(1) / np.maximum(hit.sum(1), 1)
    near = np.nanmin(np.where(hit, t, np.nan), 1)
    good = (free > 0.97) & (hit.mean(1) > 0.8) & ((back & hit).mean(1) < 0.004) & (near > 1.2)
    print("path: open views", int(good.sum()), "of", len(good), "on", len(set(who[good])), "of", len(lines), "paths", flush=True)
    out, held = [], np.zeros((0, 3))
    for i in np.flatnonzero(good):
        if len(held) and np.linalg.norm(held - e[i], axis=1).min() < 6 or sum(q["path"] == who[i] for q in out) > 1:
            continue
        held = np.r_[held, e[i:i + 1]]
        out.append(dict(kind="path", path=str(who[i]), mesh=w.path, view="fly " + " ".join(f"{v:.2f}" for v in np.r_[e[i], l[i]]) + f" {WIDE:.0f}"))
        if len(out) >= want:
            break
    return out


def frames(w, kind, want, rng, area=None, tries=2500, apart=None, only=None, rough=False, plain=None):
    far = FAR[kind]
    names = np.array([w.names.get(k, "") for k in range(256)])
    ny = w.n[:, 1]
    if kind == "ground":
        ok = ny > 0.9
        if w.ours:
            ok &= np.array([q in ("turf", "earth", "path", "road", "trodden", "yard", "gravel", "mud", "scree", "soil", "ground", "paving", "court") or "turf" in q or "earth" in q for q in names])[w.k]
    elif kind == "cliff":
        ok = (ny < 0.6) & (ny > -0.3)
        if w.ours:
            ok &= np.isin(names, list(ROCK))[w.k]
    else:
        ok = np.abs(ny) < 0.3
        if w.ours:
            ok &= np.isin(names, list(BUILT))[w.k]
    if area:
        ok &= np.hypot(w.mid[:, 0] - area[0], w.mid[:, 2] - area[1]) < area[2]
    pool = np.flatnonzero(ok)
    if not len(pool):
        return []
    p = w.area[pool]
    pick = rng.choice(pool, min(tries, len(pool)), p=p / p.sum(), replace=len(pool) < tries)
    at = w.mid[pick]
    if kind == "ground":
        t = rng.uniform(0, 2 * np.pi, len(pick))
        eye = at + np.c_[np.cos(t) * far, np.full(len(t), 0.0), np.sin(t) * far]
        drop, n, _, back = w.rays(eye + [0, 6, 0], [0, -1.0, 0])
        eye[:, 1] += 6 - drop + 1.65
        good = np.isfinite(drop) & ~back & (np.abs(6 - drop) < 2.0)
        look = at
    else:
        reach = {"cliff": 5.0}.get(kind, 1.2)
        some = rng.choice(len(w.mid), min(len(w.mid), 1500000), p=w.area / w.area.sum())
        tree = cKDTree(w.mid[some])
        near = tree.query_ball_point(at, reach)
        g = np.array([w.n[some[q]].mean(0) if len(q) else [0, 0, 0] for q in near])
        firm = np.linalg.norm(g, axis=1)
        flat = g * [1, 0, 1]
        size = np.linalg.norm(flat, axis=1)
        good = (firm > 0.55) & (size > 0.35)
        flat /= np.maximum(size, 1e-9)[:, None]
        t = rng.normal(0, np.radians(16), len(at))
        c, s = np.cos(t), np.sin(t)
        d = np.c_[flat[:, 0] * c - flat[:, 2] * s, np.zeros(len(t)), flat[:, 0] * s + flat[:, 2] * c]
        if kind == "cliff":
            d[:, 1] = rng.uniform(-0.25, 0.35, len(t))
            d /= np.linalg.norm(d, axis=1)[:, None]
            eye, look = at + d * far, at
        elif kind == "wall":
            eye, look = at + d * far + np.c_[t * 0, rng.uniform(-1.5, 1.5, len(t)), t * 0], at
        elif kind == "top":
            up, _, _, _ = w.rays(at + d * 0.02 + [0, 12, 0], [0, -1.0, 0])
            inside, _, _, _ = w.rays(at - d * 0.35 + [0, 25, 0], [0, -1.0, 0])
            y = 25 - inside + at[:, 1]
            good &= np.isfinite(inside) & (y > at[:, 1] - 0.2) & (y - at[:, 1] < 6)
            look = np.c_[at[:, 0], y - 0.4, at[:, 2]]
            eye = look + d * far + [0, -1.0, 0] * rng.uniform(-1, 2.5, (len(t), 1))
        else:
            down, n, _, back = w.rays(at + d * 0.5, [0, -1.0, 0])
            good &= np.isfinite(down) & ~back & (down < 7) & (n[:, 1] > 0.6)
            look = np.c_[at[:, 0], at[:, 1] - down + 0.6, at[:, 2]]
            eye = look + d * far
            drop, n, _, back = w.rays(eye + [0, 5, 0], [0, -1.0, 0])
            good &= np.isfinite(drop) & ~back & (np.abs(drop - 5) < 3)
            eye[:, 1] += 5 - drop + 1.65
    good &= np.isfinite(eye).all(1) & np.isfinite(look).all(1)
    eye, look = eye[good], look[good]
    if not len(eye):
        return []
    sky, _, _, _ = w.rays(eye, [0, 1.0, 0])
    free = np.isnan(sky)
    eye, look = eye[free], look[free]
    d = aim(eye, look)
    t, n, who, back = w.rays(np.repeat(eye, d.shape[1], 0), d.reshape(-1, 3))
    m = d.shape[1]
    t, back, slope = t.reshape(-1, m), back.reshape(-1, m), n[:, 1].reshape(-1, m)
    hit = np.isfinite(t)
    full, bad = hit.mean(1), (back & hit).mean(1)
    steep = (hit & (np.abs(slope) < 0.35)).mean(1)
    level = (hit & (slope > 0.7)).mean(1)
    cliff = (hit & (slope < 0.7)).mean(1)
    mid = np.nanmedian(np.where(hit, t, np.nan), 1)
    close = np.nanmin(np.where(hit, t, np.nan), 1) > far * 0.4
    rule = {
        "wall": (full > 0.99) & (steep > 0.8) & (mid < far * 1.5),
        "foot": (full > 0.985) & (steep > 0.3) & (level > 0.22) & (level < 0.7) & (mid < far * 2),
        "top": (full > 0.45) & (full < 0.85) & (steep > 0.3),
        "cliff": (full > 0.99) & (cliff > 0.65) & (mid < far * 1.8),
        "ground": (full > 0.99) & (level > 0.93) & (mid < far * 2.2),
    }[kind]
    if w.ours and kind != "top":
        own = np.array(w.kind_of + ["none"])
        land = np.array([q in {v for k, v in w.names.items() if w.side[k] == "land"} for q in own])
        masonry = np.isin(own, list(BUILT | {"wall_top", "opening", "rubble"}))
        seen = {"wall": masonry, "foot": masonry | land | (own == "paving"), "cliff": land, "ground": land | (own == "paving")}[kind]
        share = (hit & seen[np.where(hit, who.reshape(-1, m), -1)]).mean(1)
        free_ = share > {"wall": 0.9, "foot": 0.8, "cliff": 0.98, "ground": 0.995}[kind]
        print(kind, "same kind", int((rule & (share > 0.9)).sum()), "of", int(rule.sum()), flush=True)
        if kind in ("foot", "ground"):
            paved = (hit & (own == "paving")[np.where(hit, who.reshape(-1, m), -1)]).mean(1) > 0.05
            print("PAVED", kind, "left out", int((rule & free_ & paved).sum()), "of", int((rule & free_).sum()), "good views", flush=True)
            rule = rule & ~paved
        rule = rule & (share > {"wall": 0.9, "foot": 0.8, "cliff": 0.98, "ground": 0.995}[kind])
    if only:
        mine = np.array([q.startswith(only) for q in w.piece_of] + [False])
        share = (hit & mine[np.where(hit, who.reshape(-1, m), -1)]).mean(1)
        n3 = np.where(np.isfinite(n), n, 0).reshape(-1, m, 3)
        main = np.median(n3, 1) * [1, 0, 1]
        main /= np.maximum(np.linalg.norm(main, axis=1), 1e-9)[:, None]
        turn = np.abs((n3 * main[:, None]).sum(2)) < 0.3
        ends = (turn & (np.abs(n3[:, :, 1]) < 0.3)).mean(1)
        print(kind, "only", only, int((rule & (share > 0.985)).sum()), "of", int(rule.sum()), "and without a cut end", int((rule & (share > 0.985) & (ends < 0.05)).sum()), flush=True)
        rule = rule & (share > 0.985) & (ends < 0.05)
    if rough:
        tilt = (hit & (np.abs(slope) < 0.7)).mean(1)
        mild = (full > 0.985) & (tilt > 0.8) & (mid < far * 1.35) & (mid > far * 0.75)
        print(kind, "rough scan:", int((mild & (bad < 0.03)).sum()), "of", len(mild), flush=True)
        rule, bad = rule | mild, np.where(bad < 0.03, 0, bad)
    if plain:
        now, most = plain
        x = eye[:, None] + d.reshape(len(eye), m, 3) * np.where(hit, t, 0)[:, :, None]
        good = rule & (bad < 0.004) & close
        smooth, grass = bend(x, hit, eye) < most, (lawn(x, now) & hit).sum(1) / np.maximum(hit.sum(1), 1) > 0.97
        print("PLAIN", kind, "all grass", int((good & grass).sum()), "even enough", int((good & smooth).sum()), "both", int((good & grass & smooth).sum()), "of", int(good.sum()), "good views", flush=True)
        rule = rule & smooth & grass
    out, held = [], np.zeros((0, 3))
    for i in np.flatnonzero(rule & (bad < 0.004) & close):
        if len(held) and np.linalg.norm(held - look[i], axis=1).min() < (apart or {"cliff": 9, "ground": 5}.get(kind, 4)):
            continue
        held = np.r_[held, look[i:i + 1]]
        out.append(dict(kind=kind, mesh=w.path, view="fly " + " ".join(f"{v:.2f}" for v in np.r_[eye[i], look[i]]) + f" {WIDE:.0f}", steep=round(float(steep[i]), 2), level=round(float(level[i]), 2), full=round(float(full[i]), 3)))
        if len(out) >= want:
            break
    return out


if __name__ == "__main__":
    path, out, seed = sys.argv[1:4]
    rng = np.random.default_rng(int(seed))
    w = World(path)
    area, apart, only, rough, r, plain = None, None, None, False, [], None
    for q in sys.argv[4:]:
        k, v = q.split("=")
        if k == "area":
            area = [float(x) for x in v.split(",")]
            continue
        if k == "apart":
            apart = float(v)
            continue
        if k == "rough":
            rough = v == "1"
            continue
        if k == "plain":
            plain = (os.environ["NOW"], float(v))
            continue
        if k == "only":
            only = v
            continue
        f = paths(w, os.environ["NOW"], int(v), rng, area) if k == "path" else frames(w, k, int(v), rng, area, apart=apart, only=only, rough=rough, tries=8000 if plain else 6000 if only else 2500, plain=plain)
        print(path, k, len(f), "of", v, flush=True)
        r += f
    json.dump(r, open(out, "w"), indent=1)

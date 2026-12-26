import json
import multiprocessing
import os
import subprocess
import sys
import tempfile
import time

import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vmsh

SPANS = [0.05, 0.1, 0.2, 0.5, 1.0, 2.0, 5.0]
RNG = np.random.default_rng(11)
BUILT = {"wall_face", "lower_course", "wall_top", "paving", "step", "roof", "timber", "opening", "block", "dressed", "rubble", "lead", "thatch"}


class World:
    def __init__(self, path, scale=1.0):
        self.path, self.scale = path, scale
        p, t, k, g = vmsh.load(path)
        self.view = os.path.join(HERE, "../bin/view")
        keep = k != 255
        self.p, self.t, self.k = p * scale, t[keep], k[keep]
        names, side = {}, {}
        for q in open(path[:-5] + ".names"):
            w = q.split()
            if w and w[0] == "kind":
                names[int(w[1])], side[int(w[1])] = w[2], w[3]
        self.names, self.side = names, side
        self.ours = "turf" in names.values()
        a, b, c = (self.p[self.t[:, i]] for i in range(3))
        n = np.cross(b - a, c - a)
        self.area = np.linalg.norm(n, axis=1) / 2
        self.n = n / np.maximum(self.area * 2, 1e-30)[:, None]
        self.mid = (a + b + c) / 3
        e = np.linalg.norm(a - b, axis=1)
        self.edge = 0.01 if self.ours else float(np.median(e))
        r = subprocess.run([self.view, "owners", path], capture_output=True, text=True, check=True).stdout
        self.kind_of = [q.split("\t")[1] for q in r.splitlines()]
        self.piece_of = [q.split("\t")[2] for q in r.splitlines()]
        self.part_of = [q.split("\t")[3] for q in r.splitlines()]
        self.land_owner = np.array([q not in BUILT for q in self.kind_of]) if self.ours else None

    def rays(self, o, d):
        o = np.asarray(o, float).reshape(-1, 3)
        d = np.broadcast_to(np.asarray(d, float), o.shape)
        lost = ~(np.isfinite(o).all(1) & np.isfinite(d).all(1))
        o = np.where(lost[:, None], [1e5, 1e5, 1e5], o)
        d = np.where(lost[:, None], [0, 1.0, 0], d)
        with tempfile.TemporaryDirectory(dir=os.path.join(HERE, "../try")) as folder:
            a, b = folder + "/in.f32", folder + "/out.f32"
            np.c_[o / self.scale, d].astype("<f4").tofile(a)
            subprocess.run(["nice", self.view, "rays", self.path, a, b, "--threads", "4"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            r = np.fromfile(b, "<f4").reshape(-1, 6).astype(float)
        t = np.where(r[:, 0] < 0, np.nan, r[:, 0] * self.scale)
        return t, r[:, 1:4], r[:, 4].astype(int), r[:, 5] > 0


def spots(w, cell=0.5):
    pick = np.flatnonzero(np.abs(w.n[:, 1]) < 0.8)
    if w.ours:
        built = np.array([w.names.get(k) in ("wall_face", "lower_course", "dressed") for k in range(256)])
        pick = pick[built[w.k[pick]]]
    area = w.area[pick]
    want = min(3e6, area.sum() * 200)
    count = np.floor(area * want / area.sum() + RNG.random(len(area))).astype(int)
    who = np.repeat(pick, count)
    u, v = RNG.random(len(who)), RNG.random(len(who))
    f = u + v > 1
    u[f], v[f] = 1 - u[f], 1 - v[f]
    a, b, c = (w.p[w.t[who, i]] for i in range(3))
    x = a + (b - a) * u[:, None] + (c - a) * v[:, None]
    weight = np.full(len(who), area.sum() / want)
    n = w.n[who]
    key = np.floor(x / cell).astype(int)
    low = key.min(0)
    key -= low
    size = key.max(0) + 3
    flat = (key[:, 0] * size[1] + key[:, 1]) * size[2] + key[:, 2]
    side = np.floor(np.degrees(np.arctan2(n[:, 2], n[:, 0])) / 45).astype(int) % 8
    flat = flat * 8 + side
    _, first, back = np.unique(flat, return_index=True, return_inverse=True)
    m = len(first)
    s = np.bincount(back, weight, m)
    mean = np.stack([np.bincount(back, weight * n[:, i], m) for i in range(3)], 1)
    at = np.stack([np.bincount(back, weight * x[:, i], m) for i in range(3)], 1) / s[:, None]
    firm = np.linalg.norm(mean, axis=1) / s
    mean /= np.maximum(np.linalg.norm(mean, axis=1), 1e-12)[:, None]
    return at, mean, s, firm


def faces(w, wide=3.0, tall=2.5, area=10.0):
    at, n, s, firm = spots(w)
    up = (np.abs(n[:, 1]) < 0.3) & (firm > 0.72) & (s > 0.02)
    at, n, s = at[up], n[up], s[up]
    if len(at) == 0:
        return []
    tree = cKDTree(at)
    pairs = tree.query_ball_point(at, 1.05)
    free = np.ones(len(at), bool)
    order = np.argsort(-s)
    found = []
    for seed in order:
        if not free[seed]:
            continue
        group, stack = [seed], [seed]
        free[seed] = False
        m, c = n[seed].copy(), at[seed].copy()
        taken = []
        next_fit = 12
        while stack:
            i = stack.pop()
            for j in pairs[i]:
                if free[j] and n[j] @ m > 0.95 and abs((at[j] - c) @ m) < 0.3:
                    free[j] = False
                    group.append(j)
                    stack.append(j)
            if len(group) >= next_fit:
                g = np.array(group)
                c = np.average(at[g], 0, s[g])
                q = at[g] - c
                e, v = np.linalg.eigh((q * s[g, None]).T @ q)
                k = v[:, 0]
                k = k if k @ n[seed] > 0 else -k
                if k @ m > 0.9:
                    m = k
                next_fit = int(len(group) * 1.4)
        g = np.array(group)
        total = s[g].sum()
        if total < area:
            continue
        flat = np.average(n[g], 0, s[g])
        h = np.array([flat[0], 0, flat[2]])
        h /= np.linalg.norm(h)
        along = np.array([-h[2], 0, h[0]])
        c = np.average(at[g], 0, s[g])
        u, y = (at[g] - c) @ along, at[g][:, 1]
        u0, u1 = np.percentile(u, [2, 98])
        y0, y1 = np.percentile(y, [2, 98])
        if u1 - u0 < wide or y1 - y0 < tall:
            continue
        fill = total / ((u1 - u0 + 0.5) * (y1 - y0 + 0.5))
        found.append(dict(c=c, h=h, along=along, u=(float(u0 - 0.2), float(u1 + 0.2)), y=(float(y0 - 0.2), float(y1 + 0.2)), area=float(total), fill=float(fill), cells=at[g]))
    found.sort(key=lambda q: -q["area"])
    return found


def bend(z, step, spans, axis):
    r = {}
    for L in spans:
        k = int(round(L / step))
        if k < 1 or 2 * k >= z.shape[axis]:
            continue
        a = np.take(z, range(0, z.shape[axis] - 2 * k), axis)
        m = np.take(z, range(k, z.shape[axis] - k), axis)
        b = np.take(z, range(2 * k, z.shape[axis]), axis)
        d = np.abs((a + b) / 2 - m)
        d = d[np.isfinite(d)]
        if len(d) > 60:
            r[L] = d
    return r


def two(d):
    return [round(float(np.median(d)) * 1000, 1), round(float(np.percentile(d, 90)) * 1000, 1), int(len(d))]


def patches(z, step, wide):
    k = int(round(wide / step))
    h, w = z.shape[0] // k, z.shape[1] // k
    if h * w < 4:
        return None
    q = z[:h * k, :w * k].reshape(h, k, w, k).transpose(0, 2, 1, 3).reshape(h * w, k * k)
    q = q[np.isfinite(q).all(1)]
    if len(q) < 4:
        return None
    a = np.arange(k) - (k - 1) / 2
    v, u = np.meshgrid(a, a, indexing="ij")
    q = q - q.mean(1, keepdims=True)
    for b in (u.ravel(), v.ravel()):
        b = b / np.sqrt((b * b).sum())
        q = q - (q @ b)[:, None] * b
    e = np.sqrt((q * q).mean(1)) * 1000
    return [round(float(np.median(e)), 1), round(float(np.percentile(e, 90)), 1), len(e)]


def smooth(z, sigma):
    ok = np.isfinite(z)
    a = ndimage.gaussian_filter(np.where(ok, z, 0), sigma)
    b = ndimage.gaussian_filter(ok.astype(float), sigma)
    return np.where(b > 0.25, a / np.maximum(b, 1e-9), np.nan)


def plane(z, u, y):
    U, Y = np.meshgrid(u, y)
    ok = np.isfinite(z)
    A = np.c_[np.ones(U.size), U.ravel(), Y.ravel()]
    k = None
    for _ in range(6):
        f = ok.ravel()
        if f.sum() < 50:
            return None, ok
        k = np.linalg.lstsq(A[f], z.ravel()[f], rcond=None)[0]
        r = (z.ravel() - A @ k).reshape(z.shape)
        s = max(1.4826 * np.nanmedian(np.abs(r[ok] - np.median(r[ok]))), 0.004)
        now = np.isfinite(z) & (np.abs(r) < max(3.5 * s, 0.02))
        if (now == ok).all():
            break
        ok = now
    return k, ok


def study(w, f, step):
    u = np.arange(f["u"][0], min(f["u"][1], f["u"][0] + 40), step)
    y = np.arange(f["y"][0], min(f["y"][1], f["y"][0] + 25), step)
    U, Y = np.meshgrid(u, y)
    o = f["c"] + U[..., None] * f["along"] + f["h"] * 0.9
    o[..., 1] = Y
    return u, y, o.reshape(-1, 3)


def holes(r, step):
    lab, n = ndimage.label(r < -0.06)
    out = []
    for i, s in enumerate(ndimage.find_objects(lab)):
        hgt, wid = (s[0].stop - s[0].start) * step, (s[1].stop - s[1].start) * step
        m = lab[s] == i + 1
        if 0.07 <= hgt <= 0.45 and 0.07 <= wid <= 0.45 and m.mean() > 0.5:
            deep = -np.nanmin(np.where(m, r[s], np.nan))
            if deep > 0.1:
                cy, cx = ndimage.center_of_mass(m)
                out.append(((s[1].start + cx) * step, (s[0].start + cy) * step, wid, hgt, float(deep)))
    return np.array(out)


def rows(h):
    if len(h) < 6:
        return None
    h = h[np.argsort(h[:, 1])]
    cut = np.flatnonzero(np.diff(h[:, 1]) > 0.35) + 1
    gaps, wander, lines = [], [], []
    for g in np.split(h, cut):
        if len(g) < 3:
            continue
        g = g[np.argsort(g[:, 0])]
        d = np.diff(g[:, 0])
        gaps += list(d[(d > 0.4) & (d < 6)])
        k = np.polyfit(g[:, 0], g[:, 1], 1)
        wander += list(np.abs(g[:, 1] - np.polyval(k, g[:, 0])))
        lines.append(g[:, 1].mean())
    if len(gaps) < 3:
        return None
    gaps = np.array(gaps)
    lift = np.diff(lines) if len(lines) > 1 else np.array([])
    return dict(holes=len(h), rows=len(lines), gap=[round(float(v), 2) for v in np.percentile(gaps, [10, 50, 90])], uneven=round(float(gaps.std() / gaps.mean()), 3), off_line_mm=round(float(np.median(wander)) * 1000), lift=[round(float(v), 2) for v in lift[:12]], size=[round(float(v), 2) for v in np.median(h[:, 2:4], 0)], gaps=[round(float(v), 2) for v in gaps])


def look(w, f, u, y, t, n, who, back, step):
    z = (0.9 - t).reshape(len(y), len(u))
    toward = (n @ f["h"]).reshape(z.shape)
    z[(np.abs(z) > 0.89) | (back.reshape(z.shape))] = np.nan
    if w.ours:
        kinds = np.array([k in ("wall_face", "lower_course", "dressed", "opening", "block", "rubble") for k in w.kind_of])
        z[~kinds[who].reshape(z.shape)] = np.nan
    seen = np.isfinite(z).mean()
    k, ok = plane(z, u, y)
    if k is None or ok.mean() < 0.22:
        return None
    U, Y = np.meshgrid(u, y)
    flat = z - (k[0] + k[1] * U + k[2] * Y)
    face = np.where(np.abs(flat) < 0.4, flat, np.nan)
    calm = np.where(ok, face, np.nan)
    slow = smooth(calm, 0.5 / step)
    slow[~np.isfinite(face)] = np.nan
    near = smooth(calm, 0.25 / step)
    fine = z - (k[0] + k[1] * U + k[2] * Y) - near
    solid = np.isfinite(fine) & (np.abs(fine) < 0.15)
    r = dict(centre=[round(float(v), 1) for v in f["c"]], bearing=round(float(np.degrees(np.arctan2(f["h"][0], -f["h"][2]))) % 360), wide=round(f["u"][1] - f["u"][0], 1), tall=round(f["y"][1] - f["y"][0], 1), seen=round(float(seen), 2), kept=round(float(ok.mean()), 2))
    if w.ours:
        q = who.reshape(z.shape)[ok]
        q = np.bincount(q[q >= 0]).argmax()
        r["part"], r["piece"] = w.part_of[q], w.piece_of[q]
    r["batter"] = round(float(np.degrees(np.arctan(-k[2]))), 2)
    r["plane_rms_mm"] = round(float(np.sqrt(np.nanmean(calm ** 2))) * 1000, 1)
    r["swell_rms_mm"] = round(float(np.sqrt(np.nanmean(slow ** 2))) * 1000, 1)
    lo, hi = np.nanpercentile(slow, [2, 98])
    r["swell_range_mm"] = round(float(hi - lo) * 1000, 1)
    q = fine[solid]
    r["relief_rms_mm"] = round(float(q.std()) * 1000, 1)
    r["pit_p95_mm"] = round(float(-np.percentile(q, 5)) * 1000, 1)
    r["pit20_share"] = round(float((q < -0.02).mean()), 4)
    r["pit50_share"] = round(float((np.where(np.isfinite(fine), fine, 0)[np.isfinite(fine)] < -0.05).mean()), 4)
    spans = [L for L in SPANS if L >= max(w.edge * 0.9, step)]
    face2 = np.where(np.abs(fine) < 0.15, flat, np.nan)
    for name, axis in (("along", 1), ("up", 0)):
        r["bend_" + name] = {str(L): two(d) for L, d in bend(face2, step, spans, axis).items()}
    r["patch_half"], r["patch_two"] = patches(face2, step, 0.5), patches(face2, step, 2.0)
    h = holes(fine, step)
    r["holes"] = rows(h) if len(h) else None
    r["hole_count"] = len(h)
    r["hole_list"] = np.round(h, 2).tolist() if len(h) else []
    f["k"], f["flat"] = k, flat.astype("f4")
    return r


def feet(w, fs):
    step = 0.05
    jobs = []
    for i, f in enumerate(fs):
        s = np.arange(f["u"][0] + 0.3, f["u"][1] - 0.3, step)
        k = f["k"]
        mid = f["y"][0] + min(2.5, 0.6 * (f["y"][1] - f["y"][0]))
        jobs.append((i, s, k, mid))
    def cast(o, d):
        return w.rays(np.concatenate(o), np.concatenate(d))
    o, d = [], []
    for i, s, k, mid in jobs:
        f = fs[i]
        out = k[0] + k[1] * s + k[2] * f["y"][0]
        q = f["c"] + s[:, None] * f["along"] + (out + 0.35)[:, None] * f["h"]
        q[:, 1] = mid
        o.append(q), d.append(np.tile([0, -1.0, 0], (len(s), 1)))
    t = cast(o, d)[0]
    g1 = np.concatenate([q[:, 1] for q in o]) - t
    o2, d2, base, at = [], [], [], 0
    for i, s, k, mid in jobs:
        f = fs[i]
        g = g1[at:at + len(s)]
        at += len(s)
        out = k[0] + k[1] * s + k[2] * (g + 0.2)
        q = f["c"] + s[:, None] * f["along"] + (out + 0.6)[:, None] * f["h"]
        q[:, 1] = np.where(np.isfinite(g), g + 0.2, mid)
        base.append(out)
        o2.append(q), d2.append(np.tile(-f["h"], (len(s), 1)))
    t = cast(o2, d2)[0]
    o3, d3, at = [], [], 0
    for (i, s, k, mid), q, out in zip(jobs, o2, base):
        f = fs[i]
        face = out + 0.6 - np.nan_to_num(t[at:at + len(s)], nan=0.6)
        face = np.clip(face, out - 0.3, out + 0.4)
        at += len(s)
        r = f["c"] + s[:, None] * f["along"] + (face + 0.06)[:, None] * f["h"]
        r[:, 1] = q[:, 1] + 0.4
        o3.append(r), d3.append(np.tile([0, -1.0, 0], (len(s), 1)))
    t, n, who, back = cast(o3, d3)
    y = np.concatenate([q[:, 1] for q in o3]) - t
    y[(n[:, 1] < 0.25) | back] = np.nan
    at, res = 0, []
    for i, s, k, mid in jobs:
        f = fs[i]
        g = y[at:at + len(s)]
        own = who[at:at + len(s)]
        at += len(s)
        good = np.isfinite(g) & (g < f["y"][0] + 1.5)
        if w.ours:
            good &= w.land_owner[own]
        g = np.where(good, g, np.nan)
        if good.mean() < 0.6 or good.sum() * step < 4:
            continue
        span = int(10 / step)
        tens = []
        for a in range(0, max(1, len(g) - span + 1), span // 2):
            q, v = g[a:a + span], s[a:a + span]
            m = np.isfinite(q)
            if m.sum() * step < 4:
                continue
            line = np.polyfit(v[m], q[m], 1)
            r = q[m] - np.polyval(line, v[m])
            length = m.sum() * step
            tens.append((np.ptp(r), r.std(), abs(np.degrees(np.arctan(line[0]))), length))
        if not tens:
            continue
        tens = np.array(tens)
        jump = np.abs(g[6:] - g[:-6])
        b = bend(g[None], step, [0.25, 0.5, 1, 2], 1)
        res.append(dict(face=i, length=round(float(good.sum() * step), 1), range_mm=[round(float(v) * 1000) for v in tens[:, 0]], rms_mm=[round(float(v) * 1000) for v in tens[:, 1]], fall_deg=[round(float(v), 1) for v in tens[:, 2]], window=[round(float(v), 1) for v in tens[:, 3]], jumps_per_10m=round(float(np.nansum(jump > 0.25) / 6 / (good.sum() * step) * 10), 2), bend={str(L): two(d) for L, d in b.items()}))
    return res


def corners(w, fs):
    res, jobs = [], []
    for i in range(len(fs)):
        for j in range(i + 1, len(fs)):
            a, b = fs[i], fs[j]
            c = a["h"] @ b["h"]
            if abs(c) > 0.55:
                continue
            y0, y1 = max(a["y"][0], b["y"][0]), min(a["y"][1], b["y"][1])
            if y1 - y0 < 2.5:
                continue
            ym = (y0 + y1) / 2
            A = np.array([a["h"][[0, 2]] - a["k"][1] * a["along"][[0, 2]], b["h"][[0, 2]] - b["k"][1] * b["along"][[0, 2]]])
            rhs = np.array([a["h"] @ a["c"] - a["k"][1] * (a["along"] @ a["c"]) + a["k"][0] + a["k"][2] * ym, b["h"] @ b["c"] - b["k"][1] * (b["along"] @ b["c"]) + b["k"][0] + b["k"][2] * ym])
            x = np.linalg.solve(A, rhs)
            q = np.array([x[0], ym, x[1]])
            ua, ub = (q - a["c"]) @ a["along"], (q - b["c"]) @ b["along"]
            if min(abs(ua - a["u"][0]), abs(ua - a["u"][1])) > 0.9 or min(abs(ub - b["u"][0]), abs(ub - b["u"][1])) > 0.9:
                continue
            d = a["h"] + b["h"]
            d /= np.linalg.norm(d)
            ca = a["c"] - q
            if ca @ d > 0:
                continue
            jobs.append((i, j, q, d, y0, y1))
    step, across = 0.03, 0.02
    if not jobs:
        return res
    jobs, sets, ways = jobs[:60], [], []
    for i, j, q, d, y0, y1 in jobs:
        side = np.array([-d[2], 0, d[0]])
        X, Y = np.meshgrid(np.arange(-0.6, 0.6, across), np.arange(y0 + 0.3, min(y1 - 0.3, y0 + 25), step))
        o = q + X[..., None] * side + d * 1.0
        o[..., 1] = Y
        sets.append(o)
        ways.append(np.tile(-d, (X.size, 1)))
    cast, at = w.rays(np.concatenate([o.reshape(-1, 3) for o in sets]), np.concatenate(ways))[0], 0
    for (i, j, q, d, y0, y1), o in zip(jobs, sets):
        y = o[:, 0, 1]
        t = cast[at:at + o.shape[0] * o.shape[1]].reshape(o.shape[:2])
        at += t.size
        z = 1.0 - t
        z[np.abs(z) > 0.9] = np.nan
        tip = np.nanmax(np.where(np.isfinite(z), z, -9), 1)
        tip[tip < -5] = np.nan
        ok = np.isfinite(tip)
        if ok.sum() < 40:
            continue
        for _ in range(4):
            k = np.polyfit(y[ok], tip[ok], 1)
            r = tip - np.polyval(k, y)
            ok = np.isfinite(r) & (np.abs(r) < 0.35)
        if ok.sum() < 40:
            continue
        r = np.where(ok, r, np.nan)
        b = bend(r[None], step, [0.1, 0.2, 0.5, 1], 1)
        ka, kb = fs[i]["k"], fs[j]["k"]
        turn = np.arccos(np.clip(fs[i]["h"] @ fs[j]["h"], -1, 1)) / 2
        true = (ka[2] + kb[2]) / 2 * (y - q[1]) / max(np.cos(turn), 0.3)
        lost = np.nanmedian(true - tip)
        res.append(dict(faces=[i, j], at=[round(float(v), 1) for v in q], tall=round(float(y[-1] - y[0]), 1), rms_mm=round(float(np.nanstd(r)) * 1000, 1), range_mm=round(float(np.nanpercentile(r, 98) - np.nanpercentile(r, 2)) * 1000), blunt_mm=round(float(lost) * 1000), bend={str(L): two(v) for L, v in b.items()}))
    return res


def merlons(top, step):
    ok = np.isfinite(top)
    if ok.mean() < 0.8 or len(top) * step < 4:
        return None
    t = np.interp(np.arange(len(top)), np.flatnonzero(ok), top[ok])
    t = ndimage.median_filter(t, 3)
    wide = int(2.6 / step) | 1
    hi = ndimage.uniform_filter1d(ndimage.maximum_filter1d(t, wide), wide // 2)
    lo = ndimage.uniform_filter1d(ndimage.minimum_filter1d(t, wide), wide // 2)
    tall = hi - lo
    if np.median(tall) < 0.4 or np.median(tall) > 2:
        return None
    above = t > (hi + lo) / 2
    lab, n = ndimage.label(above)
    runs = [(q[0].start, q[0].stop) for q in ndimage.find_objects(lab)]
    runs = [r for r in runs if 0.3 <= (r[1] - r[0]) * step <= 3.5 and r[0] > 0 and r[1] < len(t)]
    if len(runs) < 4:
        return None
    w = np.array([(b - a) * step for a, b in runs])
    peak = np.array([np.percentile(t[a:b], 90) for a, b in runs])
    gap = np.array([(b[0] - a[1]) * step for a, b in zip(runs, runs[1:])])
    gap = gap[gap < 1.6]
    if len(gap) < 3:
        return None
    level = ndimage.median_filter(peak, 5, mode="nearest")
    return dict(count=len(runs), wide=[round(float(v), 2) for v in np.percentile(w, [10, 50, 90])], gap=[round(float(v), 2) for v in np.percentile(gap, [10, 50, 90])], tall=round(float(np.median(tall)), 2), height_spread_mm=round(float(np.std(peak - level)) * 1000), width_spread=round(float(w.std() / w.mean()), 3), gap_spread=round(float(gap.std() / gap.mean()), 3))


def tops(w, fs):
    step, res, o, jobs = 0.04, [], [], []
    for i, f in enumerate(fs):
        s = np.arange(f["u"][0] + 0.2, f["u"][1] - 0.2, step)
        out = f["k"][0] + f["k"][1] * s + f["k"][2] * f["y"][1]
        for back in (0.12, 0.25, 0.4):
            q = f["c"] + s[:, None] * f["along"] + (out - back)[:, None] * f["h"]
            q[:, 1] = f["y"][1] + 4
            o.append(q)
        jobs.append((i, s))
    if not o:
        return res
    t = w.rays(np.concatenate(o), [0, -1.0, 0])[0]
    y = np.concatenate([q[:, 1] for q in o]) - t
    at = 0
    for i, s in jobs:
        f = fs[i]
        g = np.stack([y[at + k * len(s):at + (k + 1) * len(s)] for k in range(3)])
        at += 3 * len(s)
        g = np.where((g > f["y"][1] - 2.6) & (g < f["y"][1] + 3.2), g, np.nan)
        if np.isfinite(g).any(0).mean() < 0.6:
            continue
        top = np.nanmax(np.where(np.isfinite(g), g, -1e9), 0)
        top[top < -1e8] = np.nan
        b = bend(top[None], step, [0.08, 0.2, 0.4, 1, 2], 1)
        flat = np.abs(np.r_[0, np.diff(top)]) < 0.12
        flat &= np.r_[flat[1:], False]
        lab, n = ndimage.label(flat & np.isfinite(top))
        runs = [(q[0].start, q[0].stop) for q in ndimage.find_objects(lab)]
        inside = [top[a:b2] - np.polyval(np.polyfit(s[a:b2], top[a:b2], 1), s[a:b2]) for a, b2 in runs if (b2 - a) * step > 0.45]
        level = [(np.median(top[a:b2]), (b2 - a) * step) for a, b2 in runs if (b2 - a) * step > 0.3]
        entry = dict(face=i, length=round(float(np.isfinite(top).sum() * step), 1), bend={str(L): two(d) for L, d in b.items()})
        if inside:
            q = np.concatenate(inside)
            entry["ragged_rms_mm"] = round(float(q.std()) * 1000, 1)
        m = merlons(top, step)
        if m:
            entry["merlons"] = m
        res.append(entry)
    return res


def ground(w, fs, skip, reach=40, count=60000, low=None):
    cells = np.concatenate([f["cells"] for f in fs])
    tree = cKDTree(cells[:, [0, 2]])
    a = cells[RNG.integers(0, len(cells), count * 3)][:, [0, 2]]
    ang, r = RNG.random(count * 3) * 2 * np.pi, np.sqrt(RNG.random(count * 3)) * reach
    x = a + np.c_[np.cos(ang), np.sin(ang)] * r[:, None]
    d, _ = tree.query(x)
    x = x[(d > 0.4) & (d < reach)][:count]
    for cx, cz, cr in skip:
        x = x[np.hypot(x[:, 0] - cx, x[:, 1] - cz) > cr]
    n = len(x)
    top = w.p[:, 1].max() + 5
    turn = RNG.random(n) * np.pi
    way = np.c_[np.cos(turn), np.sin(turn)]
    spans = [0.05, 0.1, 0.2, 0.5, 1.0, 2.0]
    q = [x] + [x + way * L * s for L in spans for s in (-1, 1)]
    q = np.concatenate(q)
    t, m, who, back = w.rays(np.c_[q[:, 0], np.full(len(q), top), q[:, 1]], [0, -1.0, 0])
    y = (top - t).reshape(-1, n)
    m = m.reshape(-1, n, 3)
    back = back.reshape(-1, n)
    who = who.reshape(-1, n)
    good = np.isfinite(y[0]) & (m[0, :, 1] > 0.3) & ~back[0]
    if low is not None:
        good &= y[0] < low
    if w.ours:
        good &= w.land_owner[who[0]]
    i, j = 11, 12
    dist = tree.query(x)[0]
    slope = np.degrees(np.arctan(np.abs(y[j] - y[i]) / 4.0))
    res = {}
    for name, test in (("all", slope < 60), ("level", slope < 15), ("slope", (slope >= 15) & (slope < 35)), ("steep", (slope >= 35) & (slope < 60)), ("within 5 m", (dist < 5) & (slope < 60))):
        rows_ = {}
        for k, L in enumerate(spans):
            if L < w.edge * 0.9:
                continue
            lo, hi = y[1 + 2 * k], y[2 + 2 * k]
            f = good & test & np.isfinite(lo) & np.isfinite(hi) & (np.abs(hi - lo) < 3.4 * L + 0.05)
            if w.ours:
                f &= w.land_owner[who[1 + 2 * k]] & w.land_owner[who[2 + 2 * k]]
            e = np.abs((lo + hi) / 2 - y[0])[f]
            e = e[e < 1.2 * L + 0.03]
            if len(e) > 200:
                rows_[str(L)] = two(e)
        res[name] = rows_
    res["points"] = int(good.sum())
    return res


def picture(w, fs, notes, path):
    from PIL import Image, ImageDraw
    cells = []
    for i, f in enumerate(fs[:24]):
        z = np.nan_to_num(np.where(np.abs(f["flat"]) < 0.4, f["flat"], np.nan), nan=-0.3)
        a = np.clip(128 + z[::-1] * 1000, 0, 255).astype("u1")
        im = Image.fromarray(a)
        im.thumbnail((380, 260))
        q = Image.new("L", (390, 285), 255)
        q.paste(im, (5, 20))
        ImageDraw.Draw(q).text((5, 4), f"{i} {notes[i]['wide']}x{notes[i]['tall']} m rms {notes[i]['plane_rms_mm']:.0f} swell {notes[i]['swell_rms_mm']:.0f} pit {notes[i]['pit_p95_mm']:.0f} holes {notes[i]['hole_count']}", fill=0)
        cells.append(q)
    if not cells:
        return
    big = Image.new("L", (390 * 4, 285 * ((len(cells) + 3) // 4)), 255)
    for i, q in enumerate(cells):
        big.paste(q, (390 * (i % 4), 285 * (i // 4)))
    big.save(path)


def run(i):
    return TASK(i)


def main():
    path, out = sys.argv[1:3]
    given = dict(q.split("=", 1) for q in sys.argv[3:])
    start = time.time()
    w = World(path, float(given.get("scale", 1)))
    w.took = time.time() - start
    step = 0.025
    skip = [tuple(map(float, q.split(","))) for q in given.get("skip", "").split(";") if q]
    low = float(given["low"]) if "low" in given else None
    most = int(given.get("most", 40))
    fs = faces(w, float(given.get("wide", 3)), float(given.get("tall", 2.5)), float(given.get("area", 10)))
    if "box" in given:
        b = np.array(list(map(float, given["box"].split(","))))
        fs = [f for f in fs if (f["c"] > b[:3]).all() and (f["c"] < b[3:]).all()]
    fs = [f for f in fs if f["fill"] > float(given.get("fill", 0.45))]
    if "not" in given:
        away = [tuple(map(float, q.split(","))) for q in given["not"].split(";")]
        fs = [f for f in fs if not any(np.linalg.norm(f["c"] - np.array(q[:3])) < q[3] for q in away)]
    if len(fs) > most:
        pick = np.r_[np.arange(most // 2), np.sort(RNG.choice(np.arange(most // 2, len(fs)), most - most // 2, replace=False))]
        fs = [fs[i] for i in pick]
    print("read", round(w.took, 1), "walls", len(fs), round(time.time() - start, 1), "s", flush=True)
    every = list(fs)
    parts = [study(w, f, step) for f in fs]
    t, n, who, back = w.rays(np.concatenate([q[2] for q in parts]), np.concatenate([np.tile(-f["h"], (len(q[2]), 1)) for f, q in zip(fs, parts)]))
    print("seen", round(time.time() - start, 1), "s", flush=True)
    kept, notes = [], []
    rough = float(given.get("rough", 90))
    ends = np.cumsum([0] + [len(q[2]) for q in parts])

    def one(i):
        a, e = ends[i], ends[i + 1]
        r = look(w, fs[i], parts[i][0], parts[i][1], t[a:e], n[a:e], who[a:e], back[a:e], step)
        return r, {k: fs[i].get(k) for k in ("k", "flat")}

    global TASK
    TASK = one
    with multiprocessing.get_context("fork").Pool(3) as pool:
        done = pool.map(run, range(len(fs)), 1)
    for f, (r, more) in zip(fs, done):
        f.update(more)
        if r and r["plane_rms_mm"] < rough and (w.ours or (r["swell_rms_mm"] > 1.5 and r["relief_rms_mm"] > 1)):
            kept.append(f), notes.append(r)
    fs = kept
    print("kept", len(fs), round(time.time() - start, 1), "s", flush=True)
    res = dict(mesh=path, scale=w.scale, edge=round(w.edge, 3), size=[round(float(v), 1) for v in np.ptp(w.p, axis=0)], walls=notes)
    res["feet"] = feet(w, fs) if fs else []
    print("feet", round(time.time() - start, 1), "s", flush=True)
    res["corners"] = corners(w, fs) if fs else []
    print("corners", round(time.time() - start, 1), "s", flush=True)
    res["tops"] = tops(w, fs) if fs else []
    print("lines", round(time.time() - start, 1), "s", flush=True)
    if every:
        res["ground"] = ground(w, every, skip, low=low)
    json.dump(res, open(out, "w"), indent=1)
    picture(w, fs, notes, out[:-5] + ".png")
    print(path, "edge", res["edge"], "walls", len(fs), "feet", len(res["feet"]), "corners", len(res["corners"]), "tops", len(res["tops"]), round(time.time() - start, 1), "s", flush=True)


if __name__ == "__main__":
    main()

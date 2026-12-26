import numpy as np
from scipy import ndimage as nd
H, W, S, X0, Z0 = 1153, 1025, 0.5, -256.0, -312.0
Z, X = np.mgrid[0:H, 0:W] * S; X += X0; Z += Z0
CUT, TURF, BOULDERS, SOIL, CLIFF = 17, 8, 3, 7, 0

def ease(a, b, v): t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def wave(size, seed): f = nd.gaussian_filter(np.random.default_rng(seed).standard_normal((H, W)), size / S / 2.5); return np.clip(f / f.std(), -1.6, 1.6)

def dense(points, gap=0.2):
    p = np.asarray(points, float); s = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]; t = np.linspace(0, s[-1], max(2, int(s[-1] / gap) + 1)); return np.stack([np.interp(t, s, p[:, k]) for k in range(p.shape[1])], 1)

def bent(points, gap=0.2, soft=0.8): p = dense(points, gap); q = p.copy(); q[:, :2] = nd.gaussian_filter1d(p[:, :2], soft / gap, axis=0, mode="nearest"); q[0], q[-1] = p[0], p[-1]; return q

def near(points, reach):
    from scipy.spatial import cKDTree
    p = np.asarray(points, float); lo, hi = p[:, :2].min(0) - reach, p[:, :2].max(0) + reach; box = np.s_[max(int((lo[1] - Z0) / S), 0):int((hi[1] - Z0) / S) + 2, max(int((lo[0] - X0) / S), 0):int((hi[0] - X0) / S) + 2]; q = np.c_[X[box].ravel(), Z[box].ravel()]; d, i = cKDTree(p[:, :2]).query(q); out = [np.full((H, W), 99.0)] + [np.zeros((H, W)) for _ in range(p.shape[1] - 2)]; out[0][box] = d.reshape(X[box].shape)
    for k in range(2, p.shape[1]): out[k - 1][box] = p[i, k].reshape(X[box].shape)
    return out

def inside(ring):
    p = np.asarray(ring, float); r = np.zeros((H, W), bool); d = np.full((H, W), 99.0)
    for (ax, az), (bx, bz) in zip(p, np.roll(p, -1, 0)): t = np.clip(((X - ax) * (bx - ax) + (Z - az) * (bz - az)) / ((bx - ax) ** 2 + (bz - az) ** 2), 0, 1); d = np.minimum(d, np.hypot(X - ax - t * (bx - ax), Z - az - t * (bz - az))); r ^= ((az > Z) != (bz > Z)) & (X < (bx - ax) * (Z - az) / ((bz - az) or 1e-9) + ax)
    return np.where(r, d, -d)

DIP = dict(x=(71.8, 80.0), z=(-79.2, -66.8), floor=[(-79.2, 4.7), (-66.8, 4.0)])
GULLY = [(76, -34, -1.6), (75, -50, 0.4), (76, -57, 1.7), (77.4, -60.2, 2.2), (79.6, -63.2, 2.1), (81.6, -66.2, 2.4), (82.2, -70, 4.0), (82.4, -74, 5.9), (82.2, -79, 6.1), (81.4, -84, 6.4), (80, -92, 7.5)]

def bend_gully(plan):
    for r in plan.ROADS:
        if r["name"] == "gully": q = r["points"]; r["points"] = q[:q.index(GULLY[0])] + GULLY + q[q.index(GULLY[-1]) + 1:]

def away():
    (x0, x1), (z0, z1) = DIP["x"], DIP["z"]; return np.maximum(x0 - X, 0), np.hypot(np.maximum(X - x1, 0), np.maximum(np.maximum(z0 - Z, Z - z1), 0))

def hide(h, hard, kind, dry):
    (x0, x1), (z0, z1) = DIP["x"], DIP["z"]; west = np.maximum(x0 + np.clip(0.35 * wave(2.5, 1306) + 0.25, 0, 0.9) - X, 0); qx, qz = X - (x0 + x1) / 2, Z - (z0 + z1) / 2; rest = np.maximum(np.hypot(np.maximum(np.maximum(qx, 0) - (x1 - x0) / 2 + 1.5, 0), np.maximum(np.abs(qz) - (z1 - z0) / 2 + 1.5, 0)) - 1.5 + 0.3 * wave(3, 1307), 0); inner = (west == 0) & (rest == 0); floor = np.interp(Z, *zip(*DIP["floor"])) + 0.03 * wave(2.5, 1302) + 0.06 * wave(7, 1303); out = np.where(dry & (west + rest < 5), np.minimum(h, floor + 7 * west + 2.2 * rest * (1 + 0.15 * wave(3, 1301))), h); out = np.where(inner & dry, np.maximum(out, np.minimum(floor, h + 0.6)), out); hard = np.where(inner & dry, 0.1, hard); gz, gx = np.gradient(out, S)
    print(f"dip: {np.maximum(h - out, 0).sum() / 4:.0f} m3 out, {np.maximum(out - h, 0).sum() / 4:.0f} m3 in, dug at most {np.max(h - out):.1f} m, slope under 0.3 on {(inner & (np.hypot(gx, gz) < 0.3)).sum() / 4:.0f} m2"); return out, hard, kind

GOAT = [(74.2, -75.6), (72.9, -76.6), (71.3, -78.4), (69.95, -80.4), (69.1, -82.5), (67.6, -83.0), (66.4, -80.8), (66.0, -78.2), (65.0, -76.0), (63.2, -75.4)]

def goat(h, hard, dry, half=1.2):
    p = bent([(*q, 0) for q in GOAT], 0.1, 0.9); raw = nd.map_coordinates(nd.gaussian_filter(h, 0.6), [(p[:, 1] - Z0) / S, (p[:, 0] - X0) / S], order=1); run = np.arange(len(p)) * 0.1; low, high = float(np.median(raw[:4])), float(np.median(raw[-10:])); pace = (run < run[-1] - 1.3) * (1 - 0.75 * np.exp(-(((run - 8.6) / 0.8) ** 2))); line = low + (high - low) * np.r_[0, np.cumsum(pace)[:-1]] / pace.sum(); y = line
    r = np.random.default_rng(1311); tread = [y[0]]; out = np.empty_like(y); rise = r.uniform(0.17, 0.25)
    for i, v in enumerate(y):
        if v - tread[-1] > rise: tread.append(v); rise = r.uniform(0.17, 0.25)
        out[i] = tread[-1] + 0.10 * (v - tread[-1])
    d, top, s = near(np.c_[p[:, :2], out, run], 5); top = 0.5 * top + 0.5 * np.interp(s, run, line); ends = ease(-0.4, 0.2, s) * ease(0, 0.6, run[-1] - s); e = np.maximum(d - half - 0.12 * np.clip(wave(2, 1312), 0, 1), 0); bed = np.clip(h, top - 1.6 * e, top + 4 * e); on = (d < 5) & dry & ~((s < 0.05) & (d > 0.3)); new = np.where(on, h * (1 - ends) + bed * ends, h)
    print(f"goat steps: {len(tread) - 1} of {np.diff(tread).max():.2f} m at most, {high - low:.1f} m up in {run[-1]:.1f} m, cut {np.maximum(h - new, 0).sum() / 4:.0f} m3, {np.max(h - new):.1f} m deep at most"); return new, np.where(on & (d < half + 1.2) & (s > 0.3), 0.9, hard)

RUNS = dict(
    ravine_shelf=dict(line=[(-35.0, 3.5, 6.0), (-35.9, 6, 5.95), (-37.6, 8.4, 5.9), (-38.8, 9.7, 5.85), (-40.2, 10.1, 5.76), (-42.2, 9.9, 5.4), (-44.0, 9.6, 4.8), (-46.0, 9.4, 4.4)], wide=0.35, side=1.25),
    front=dict(line=[(18.6, 16, 4.30), (18.3, 20, 4.26), (18.1, 24, 4.22), (17.6, 28, 4.18), (16.8, 32, 4.12), (17.0, 35, 4.06), (17.8, 37.5, 4.00), (18.7, 39, 3.90), (19.8, 40.6, 3.70), (21.2, 42.4, 3.20), (22.6, 44.4, 2.35)], wide=0.55, side=0.8, silt=dict(box=(11.5, 19, 28, 34), rise=0.035)),
    rib_back=dict(line=[(-102.6, -67, 18.78), (-102.4, -60, 18.68), (-101.4, -52, 18.56), (-101.8, -46.5, 18.46), (-102.2, -43, 18.38), (-101.6, -39.8, 18.24), (-100.2, -37.2, 17.9), (-98.4, -35.8, 17.0)], wide=0.6, side=0.8, curl=0.2, silt=dict(box=(-105.5, -70, -97.5, -45), rise=0.03)))

def outlets(h, hard, dry):
    first = h
    for k, (name, q) in enumerate(RUNS.items()):
        p = bent(q["line"], 0.2, 0.7); p[:, 2] = np.minimum.accumulate(p[:, 2]); before = h; d, y = near(p, 14)
        if "silt" in q: (x0, z0, x1, z1), rise = q["silt"]["box"], q["silt"]["rise"]; m = ease(0, 3, np.minimum(np.minimum(X - x0, x1 - X), np.minimum(Z - z0, z1 - Z)) + 0.7 * wave(4, 1321 + k)) * ease(9, 6, d); h = h + np.where(dry, np.maximum(y + rise * d + 0.03 * wave(3, 1331 + k) + 0.06 * wave(8, 1335 + k) - h, 0) * m, 0)
        s = np.maximum(d - q["wide"] * (1 + 0.25 * wave(3, 1341 + k)), 0); bed = y + q["side"] * (1 + 0.2 * wave(2.5, 1351 + k)) * s + q.get("curl", 0.12) * s * s; h = np.where(dry & (d < 12.5), np.minimum(h, bed), h); print(f"outlet {name}: cut {np.max(before - h):.1f} m deep at most, {np.maximum(before - h, 0).sum() / 4:.0f} m3; filled {np.maximum(h - before, 0).sum() / 4:.0f} m3, {np.max(h - before):.1f} m at most")
    return h, np.where(first - h > 0.9, np.maximum(hard, 0.6), hard)

BANK = [(-92.4, -77.8, 20.43), (-90.9, -75.8, 20.03), (-90, -75.3, 20.0), (-88.5, -74.3, 19.9), (-87.2, -74.2, 19.55), (-86, -74.6, 19.2), (-84.6, -75.4, 19.15)]

def sluice_bank(h):
    p = bent(BANK, 0.1, 0.6); s = np.arange(len(p)) * 0.1; d, y, run = near(np.c_[p, s], 5); ends = ease(0, 1.4, run) * ease(0, 1.2, s[-1] - run); base = nd.gaussian_filter(nd.grey_closing(h, size=(5, 5)), 1.6); crest = np.maximum(base, y + 0.95); t = np.clip((d - 0.55) / 1.35, 0, 1); lip = y + (crest - y) * (t * (1.6 - 0.6 * t)); new = np.where(d < 1.9, lip, crest); m = ease(3.4, 1.9, d) * ends; return h * (1 - m) + new * m

def dung(h, hard):
    line = np.interp(X, [-16.2, -15.5, -14.5, -13.5, -11.8, -10.5], [21.4, 20.85, 20.2, 19.6, 18.6, 18.5]) + 0.05 * wave(1.6, 1361) - 0.12 * np.maximum(-102.6 - Z, 0); m = (X > -16.2) & (X < -11) & (Z < -102.1) & (Z > -105.6); new = np.where(m, np.minimum(h, line), h); print(f"dung hatch cut, west side: {np.maximum(h - new, 0).sum() / 4:.0f} m3, {np.max(h - new):.1f} m deep at most"); return new, np.where(h - new > 0.1, 0.1, hard)

DYKE = [(8.8, 73.8), (10.9, 76.4), (12.1, 80.2), (11.9, 84.6), (10.4, 88.8)]

def dyke(h):
    p = bent([(*q, 0) for q in DYKE], 0.25, 1.5); s = np.arange(len(p)) * 0.25; d, run = near(np.c_[p[:, :2], s], 6); tall = 1.3 * (1 + 0.16 * wave(4, 1371)) * ease(-0.5, 2.6, run) * ease(-0.5, 3, s[-1] - run) * (1 - 0.45 * np.exp(-(((run - 9.5) / 1.1) ** 2))); return h + np.where(d < 6, tall * np.exp(-((np.abs(d + 0.15 * wave(2, 1372)) / 1.45) ** 2.2)), 0)

def kept(): west, rest = away(); return ease(0.5, 3.5, west + rest)

def cross(land, h, dry, ways, mend, box=(-112, -72, -88, -28), steep=0.7, turns=3):
    x0, z0, x1, z1 = box; runs = []
    for q in ways:
        q = np.asarray([r[:2] for r in q], float); i = np.flatnonzero((q[:, 0] > x0) & (q[:, 0] < x1) & (q[:, 1] > z0) & (q[:, 1] < z1)); runs += [q[c] for c in np.split(i, np.flatnonzero(np.diff(i) > 1) + 1) if len(c) > 2]
    for _ in range(turns):
        for q in runs: h = np.where(dry, mend(land, h, np.c_[q, np.zeros(len(q))], steep=steep, cut=True), h)
    return h

def late(land, h, dry, base, folder, mend):
    import fringe
    hard = np.asarray(land.hard, float); open_ = fringe.free(base, land.tracks, dry, land.kind) * kept(); h, hard, _ = fringe.fringe(folder, h.astype(float), hard, np.asarray(land.scree, float), open_)
    h, hard, _ = hide(h, hard, land.kind, dry); h, hard = outlets(h, hard, dry); h = cross(land, h, dry, [*land.tracks.values(), *fringe.feet(base)], mend); h = np.where(dry, sluice_bank(h), h); h, hard = dung(h, hard); h = np.where(dry, dyke(h), h); return (*goat(h, hard, dry), open_)

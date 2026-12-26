import numpy as np
from scipy import ndimage as nd
import shapes13
from places12 import X, Z, S, X0, Z0, H, W, ease, wave, near, dense
TURF, BOULDERS, SCREE, GRAVEL, MUD, ROAD = 8, 3, 4, 6, 11, 13

def stones(h, kind, hard, spots, seed):
    r = np.random.default_rng(seed); out, soft = h.copy(), nd.gaussian_filter(h, 2)
    for x, z, big in spots:
        a, b = r.uniform(0, np.pi), big * r.uniform(0.6, 0.95); j, i = int(round((z - Z0) / S)), int(round((x - X0) / S)); s = np.s_[j - 8:j + 9, i - 8:i + 9]; dx, dz = X[s] - x, Z[s] - z; u, v = dx * np.cos(a) + dz * np.sin(a), dz * np.cos(a) - dx * np.sin(a)
        e = (np.abs(u / big) ** 2.6 + np.abs(v / b) ** 2.6) ** (1 / 2.6); flat = big * r.uniform(0.35, 0.62); body = soft[j, i] + flat * (1 - 0.35 * e * e) + r.normal(0, 0.14) * u + r.normal(0, 0.14) * v - 2.2 * big * np.maximum(e - 0.8, 0)
        on = body > out[s] + 0.04; out[s] = np.where(on, body, out[s]); kind[s] = np.where(on, BOULDERS, kind[s]); hard[s] = np.where(on, 0.9, hard[s])
    return out

def scatter(line, count, seed, spread, away, clear, sizes=(0.75, 2.1)):
    r = np.random.default_rng(seed); p = dense([(*q[:2], 0) for q in line], 0.25)[:, :2]; t = np.gradient(p, axis=0); t /= np.hypot(*t.T)[:, None]; knots = np.r_[r.choice(len(p), max(3, count // 5), replace=False), r.integers(0, len(p), count // 6)]; out = []
    for _ in range(count * 12):
        if len(out) == count: break
        big = float(np.clip(sizes[0] * (1 - r.uniform(0, 0.93)) ** -0.42, *sizes)); i = int(np.clip(r.choice(knots) + r.normal(0, 9), 0, len(p) - 1)); c = p[i] + np.array([-t[i, 1], t[i, 0]]) * (away + r.normal(0, spread)); j, k = int(round((c[1] - Z0) / S)), int(round((c[0] - X0) / S))
        if clear[j, k] > big + 0.35 and all(np.hypot(c[0] - q[0], c[1] - q[1]) > 0.8 * (big + q[2]) for q in out): out.append((*c, big))
    return out

def dam(h, hard, kind, dry, road, feet, seed=1401):
    old = np.asarray(h, float); hard, kind = np.array(hard, float), np.array(kind); road = np.asarray(road, float)[:, :2]; g = shapes13.shape(old, road); g = np.where(dry, g, old); lift = g - old; new = lift > 0.12
    way = near(dense(np.c_[road, np.zeros(len(road))], 0.25), 30)[0]; crown = np.where((Z > 130) & (Z < 250), way, 99.0); paths = np.full((H, W), 99.0)
    for q in feet:
        q = np.asarray([p[:2] for p in q], float)
        if ((q[:, 0] > -90) & (q[:, 0] < 80)).any(): paths = np.minimum(paths, near(np.c_[dense(np.c_[q, np.zeros(len(q))], 0.4)[:, :2], np.zeros(len(dense(np.c_[q, np.zeros(len(q))], 0.4)))], 6)[0])
    drain = near(dense(shapes13.DRAIN, 0.25), 9)[0]; body = np.clip(lift / 0.5, 0, 1); body = nd.gaussian_filter(body * ease(4.6, 6.2, crown), 0.8) * ease(4.6, 6.0, crown); face = new & (crown < 9) & (crown > 3.9)
    calm = nd.gaussian_filter(g, 1.1); g = g + (calm - g) * body; lump = 0.13 * wave(5, seed) + 0.07 * wave(2.2, seed + 1) + 0.10 * np.maximum(wave(9, seed + 2), 0); path = ease(0.7, 1.8, paths); g = g + body * (0.4 + 0.6 * path) * np.maximum(lump, -0.10) * ease(0.6, 2.2, drain)
    g = g + np.where(face, ease(0.3, 1.2, lift) * np.maximum(0.16 * wave(2.6, seed + 3) + 0.10 * wave(1.4, seed + 4) + 0.06, 0), 0)
    ditch = (lift < -0.10) & (drain < 8) & (crown > 5); g = g + np.where(ditch, ease(0.9, 2.4, drain) * (0.07 * wave(2.4, seed + 5) + 0.05 * wave(6, seed + 6)), 0)
    ditch = ditch | ((np.abs(lift) > 0.02) & (drain < 9) & (X < -8) & (Z > 184) & (crown > 5)); soft = nd.gaussian_filter(ditch.astype(float), 1.8) * 1.6; soft = np.clip(soft, 0, 1) * ease(5.2, 7.5, crown) * (Z > 180); eased = nd.gaussian_filter(g, 2.2); g = g + (eased - g) * soft; g = np.where((drain < 1.6) & (crown > 5) & (Z > 180), np.minimum(g, (old + lift) + 0.04 + 0.25 * np.maximum(drain - 0.6, 0)), g); ditch = (g - old < -0.10) & (drain < 9)
    crest = near(dense(shapes13.CREST + shapes13.HOOK[:0], 0.5), 5)[0]; hook = near(dense(shapes13.HOOK, 0.5), 5)[0]; bank = near(dense(shapes13.BANK, 0.25), 5)[0]; top = np.minimum(np.minimum(crest, hook), bank); g = np.where((top < 3) & (crown > 4.6), np.maximum(g, old + lift - 0.15), g)
    steep = np.hypot(*np.gradient(nd.gaussian_filter(g, 1), S)); worked = new | ditch; keep = np.isin(kind, (ROAD, 14, 15)); kind = np.where(worked & ~keep, TURF, kind); hard = np.where(worked & ~keep, 0.08, hard)
    rough = face & (steep > 0.55) & ~keep; kind = np.where(rough, SCREE, kind); worn = new & (crown > 9) & (steep > 0.42) & (wave(4, seed + 7) > 0.35) & ~keep; kind = np.where(worn, GRAVEL, kind); kind = np.where((ditch | (drain < 0.9)) & (drain < 0.8) & (crown > 3.2) & (g < -4.4) & ~keep, MUD, kind)
    clear = np.minimum(np.minimum(crown - 5.0, paths - 0.6), drain - 1.2); clear = np.where(dry, clear, -9.0)
    ridge = [q for q in shapes13.CREST if q[0] < 9]; spots = scatter(ridge, 34, seed + 10, 1.8, 0.6, clear) + scatter(ridge, 34, seed + 11, 3.4, 5.0, clear, (0.7, 1.6)) + scatter(ridge, 14, seed + 15, 3.0, -5.0, clear, (0.7, 1.2)) + scatter(shapes13.HOOK, 9, seed + 12, 1.5, 0.5, clear, (0.7, 1.4)) + scatter(shapes13.BANK[1:6], 10, seed + 13, 1.0, -0.3, clear, (0.7, 1.5))
    g = stones(g, kind, hard, spots, seed + 14); g = np.where(crown < 4.6, old + lift, g); g = np.where(dry, g, old)
    print(f"old dam: {len(spots)} boulders, {np.maximum(g - old, 0).sum() / 4:.0f} m3 up, {np.maximum(old - g, 0).sum() / 4:.0f} m3 cut"); return g, hard, kind

def smooth(mend, h, dry, road, ways):
    crown = near(dense(np.c_[np.asarray(road, float), np.zeros(len(road))], 0.25), 8)[0]
    for w in ways:
        q = np.asarray([p[:2] for p in w["points"]], float)
        if w.get("id") not in ("moraine", "white-lane"): continue
        q = dense(np.c_[q, np.zeros(len(q))], 0.25); on = ((q[:, 0] > -80) & (q[:, 0] < 10) & (q[:, 1] > 150) & (q[:, 1] < 200)) | ((q[:, 0] > 38) & (q[:, 0] < 72) & (q[:, 1] < -150)); i = np.flatnonzero(on)
        for c in np.split(i, np.flatnonzero(np.diff(i) > 1) + 1):
            if len(c) > 8:
                for _ in range(3): h = np.where(dry & (crown > 4.6), mend(h, q[c]) if w["id"] == "moraine" else -mend(-h, q[c]), h)
    return h

def late(land, h, dry, base, folder, mend):
    import json, places12, fringe
    h, hard, open_ = places12.late(land, h, dry, base, folder, mend); road = next([q[:2] for q in r["points"]] for r in json.load(open(base + "/plan.json"))["roads"] if r["name"] == "crown")
    ways = json.load(open(base + "/ways.json"))["ways"]; feet = [w["points"] for w in ways if len(w["points"]) > 1 and w.get("id") != "crown-road" and w.get("name") != "Crown road approach"] 
    h, hard, kind = dam(h, hard, land.kind, dry, road, feet); land.kind[:] = kind; h = smooth(lambda g, q: mend(land, g, q, steep=0.7, cut=True), h, dry, road, ways); return h, hard, open_

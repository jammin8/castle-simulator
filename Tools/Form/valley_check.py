import importlib, json, os, sys, numpy as np, plan
valley = importlib.import_module(os.environ.get("VALLEY", "valley"))
from scipy import ndimage
raw, out = valley.Land(sys.argv[1]), valley.Land(sys.argv[2])
raw.h = np.fromfile(sys.argv[2] + "/before.f32", "<f4").reshape(raw.h.shape); raw.water = np.fromfile(sys.argv[2] + "/water.f32", "<f4").reshape(raw.h.shape)
a, b = raw.h.astype(float), out.h.astype(float); soft = ndimage.gaussian_filter(b, 1)
print("plots: level, raw ground low/mean/high under it")
for v in plan.BUILDINGS.values():
    m = np.hypot(raw.X - v["at"][0], raw.Z - v["at"][1]) < max(v["size"]) / 2 + 0.5; print("  %-14s %6.1f  %6.1f %6.1f %6.1f" % (v["name"], v["level"], a[m].min(), a[m].mean(), a[m].max()))
tracks = json.load(open(sys.argv[2] + "/tracks.json"))
print("roads: length, steepest over 3 m, raw miss from plan, deepest cut, highest fill")
for r in plan.ROADS + [e for e in valley.EXTRA if e["name"] not in [q["name"] for q in plan.ROADS]]:
    p = valley.dense(valley.curve(r["points"], 2 if r["name"] in valley.GRADE else 3), 0.5); planned = p
    if r["name"] in tracks: p = valley.dense([(*q, 0) for q in tracks[r["name"]]], 0.5); p[:, 2] = 0
    away = valley.cKDTree(planned[:, :2]).query(p[:, :2])[0].max(); p = p[(np.abs(p[:, 0]) < 254) & (p[:, 1] > -310) & (p[:, 1] < 262)]; y = ndimage.gaussian_filter1d(raw.at(soft, p[:, 0], p[:, 1]), 2); g = np.abs(y[6:] - y[:-6]) / 3; k = int(g.argmax()); c = raw.at(b - a, p[:, 0], p[:, 1]); t = np.gradient(p[:, :2], axis=0); t /= np.hypot(*t.T)[:, None]; f = 0.35 * r["width"]; tilt = np.percentile(np.abs(raw.at(b, p[:, 0] - t[:, 1] * f, p[:, 1] + t[:, 0] * f) - raw.at(b, p[:, 0] + t[:, 1] * f, p[:, 1] - t[:, 0] * f)) / (2 * f), 95) * 100; miss = np.abs(raw.at(a, p[:, 0], p[:, 1]) - p[:, 2]).max()
    print("  %-10s %5.0f m  %4.0f%% at (%.0f, %.0f)  side slope %3.0f%%  off line %4.1f  steps %3.0f m  cut %5.1f  fill %4.1f" % (r["name"], len(p) / 2, g[k] * 100, p[k + 3, 0], p[k + 3, 1], tilt, away, (g > 0.35).sum() / 2, -c.min(), c.max()))
near = lambda p: np.min([np.hypot(p[0] - c["at"][0], p[1] - c["at"][1]) for c in plan.CROSSINGS])
if hasattr(raw, "water"):
    wet = np.isfinite(raw.water); up = np.where(wet, b - a, 0); k = np.unravel_index(up.argmax(), up.shape); print("water: raised at most %.2f at (%.1f, %.1f), above its surface %d cells" % (up.max(), raw.x[k[1]], raw.z[k[0]], int((b[wet] > raw.water[wet]).sum() - (a[wet] > raw.water[wet]).sum())))
print("height range", b.min(), b.max(), " not finite", int((~np.isfinite(b)).sum()))
def seen(eye, at, tall):
    t = np.linspace(0.02, 0.97, 400); q = np.array([at[0], float(raw.at(b, [at[0]], [at[1]])[0]) + tall, at[1]]); e = np.array(eye); l = e + (q - e) * t[:, None]; return bool((l[:, 1] > raw.at(b, l[:, 0], l[:, 2])).all())
print("N4 crouching man at (-55, 40) seen from Sheep tower:", seen((plan.TOWERS[0]["at"][0], plan.TOWERS[0]["top"] + 1.6, plan.TOWERS[0]["at"][1]), (-55, 40), 1.0), " N5 under High Bank seen from Mill tower:", [seen((plan.TOWERS[6]["at"][0], plan.TOWERS[6]["top"] + 1.6, plan.TOWERS[6]["at"][1]), q, 1.0) for q in [(69, 89), (76, 82), (80, 75)]])
g = np.hypot(*np.gradient(b, 0.5)); new = (np.abs(b - a) > 0.3) & (g > 3.0); lab, n = ndimage.label(new, np.ones((3, 3))); size = ndimage.sum(new, lab, range(1, n + 1)); print("new faces steeper than 72 degrees:", n, [(int(size[i]), tuple(np.round((ndimage.center_of_mass(new, lab, i + 1) * np.array([0.5, 0.5]) - np.array([312, 256]))[::-1]).astype(int).tolist())) for i in np.argsort(-size)[:8]])

print("landings: planned height, built height"); [print("  %-8s (%.1f, %.1f) %5.1f %5.1f" % (n, *q, float(raw.at(b, [q[0]], [q[1]])[0]))) for n, w in valley.HOLD.items() for q in w]
zone = (raw.Z > 5) & (raw.Z < 60) & (np.abs(raw.X) < 48); eye = [(0, 20.4, -1.3), (-14, 20.0, 0), (17, 19.4, -3)]
def hidden(g):
    X, Z = raw.X[zone][::7], raw.Z[zone][::7]; y = raw.at(g, X, Z) + 0.35; gone = np.ones(len(X), bool)
    for e in eye:
        clear = np.ones(len(X), bool)
        for t in np.linspace(0.08, 0.985, 160): clear &= e[1] + (y - e[1]) * t > raw.at(g, e[0] + (X - e[0]) * t, e[2] + (Z - e[2]) * t)
        gone &= ~clear
    return gone.mean() * 100
print("south front: ground where a lying man is hidden from all three wall tops: before %.1f%%, after %.1f%%" % (hidden(a), hidden(b)))
band = ndimage.gaussian_filter(b, 2) - ndimage.gaussian_filter(b, 16), ndimage.gaussian_filter(a, 2) - ndimage.gaussian_filter(a, 16); print("south front shape between about 4 and 30 m, rms: before %.2f m, after %.2f m" % (band[1][zone].std(), band[0][zone].std()))

print("S6 Crown road at (10, 46), biggest step in half a metre along the road:", round(max(np.abs(np.diff(raw.at(b, [9.6 + o] * 40, np.arange(36, 56, .5)))).max() for o in (-2, 0, 2)), 2))
print("S7 heights at (-56, 42) and (-60, 37):", [round(float(raw.at(b, [x], [z])[0]), 1) for x, z in ((-56, 42), (-60, 37))])
gz, gx = np.gradient(ndimage.gaussian_filter(b, 5), 0.5); tilt = np.hypot(gx, gz); wet = np.isfinite(raw.water); shore = ndimage.distance_transform_edt(~wet) * 0.5; hard = ndimage.uniform_filter(raw.hard.astype(float), 13); found = []
for x in np.arange(100, 151, 2.0):
    for z in np.arange(16, 71, 2.0):
        v = lambda g, u=x, w=z: float(raw.at(g, [u], [w])[0]); s = v(tilt)
        if s < 0.5 or v(shore) < 9: continue
        dx, dz = v(gx) / s, v(gz) / s; foot, top = (x - 9 * dx, z - 9 * dz), (x + 7 * dx, z + 7 * dz); rise = v(b, *top) - v(b, *foot)
        if rise > 7 and v(tilt, *foot) < 0.45 and v(shore, *foot) > 5: found.append((v(hard) * min(rise, 14) - 0.12 * np.hypot(x - 121, z - 42) - 8 * v(tilt, *foot), x, z, v(b, *foot), rise, v(hard), np.degrees(np.arctan2(-dz, -dx))))
print("L11 quarry, best faces: x, z, floor height in front, rise, rock share, facing (degrees from x towards z)"); [print("  ", np.round(f[1:], 1).tolist()) for f in sorted(found)[::-1][:6]]; print("   now at (121, 42): ground %.1f" % float(raw.at(b, [121], [42])[0]))

print("joins: main road height, side road height 0, 2, 4, 6 m along it")
for n, m in (("east", "crown"), ("west", "crown"), ("mill", "crown"), ("sheep", "west"), ("gully", "mill")):
    r = {q["name"]: q for q in plan.ROADS}; p = valley.dense(valley.curve(r[n]["points"], 3), .5)[:13:4]; print("  %-6s on %-6s" % (n, m), np.round(raw.at(b, p[:, 0], p[:, 1]), 2).tolist())
c = valley.dense(valley.curve(plan.ROADS[0]["points"]), .5); c = c[(c[:, 1] > 17.5) & (c[:, 1] < 95)]
for o in (-2.2, 0, 2.2): y = raw.at(b, c[:, 0] + o, c[:, 1]); k = int(np.abs(np.diff(y)).argmax()); print("  Crown road %+.1f m from its middle: biggest rise in half a metre %.2f at z %.0f" % (o, np.abs(np.diff(y)).max(), c[k, 1]))

t = np.gradient(c[:, :2], axis=0); t /= np.hypot(*t.T)[:, None]
for o in (-2.2, 0, 2.2): y = raw.at(b, c[:, 0] - t[:, 1] * o, c[:, 1] + t[:, 0] * o); g = np.abs(y[4:] - y[:-4]) / 2 * 100; k = int(g.argmax()); print("S12 Crown road %+.1f m: steepest over 2 m %.1f%% at (%.0f, %.0f), over 16%% on %.1f m" % (o, g[k], c[k + 2, 0], c[k + 2, 1], (g > 16).sum() / 2))
L, R = (raw.at(b, c[:, 0] - t[:, 1] * o, c[:, 1] + t[:, 0] * o) for o in (2.6, -2.6)); f = np.abs(L - R) / 5.2 * 100; print("S12 cross fall: most %.1f%% at z %.0f, middle of the road off the plan by at most %.2f m" % (f.max(), c[f.argmax(), 1], np.abs(raw.at(b, c[:, 0], c[:, 1]) - c[:, 2]).max()))
free, best = ndimage.distance_transform_edt(~np.isfinite(raw.water)) * .5, []
for x in np.arange(-104, -63, 2.0):
    for z in np.arange(-108, -67, 2.0):
        for q in np.arange(0, 3.1, .35):
            u, v = np.meshgrid(np.linspace(-7, 7, 8), np.linspace(-5, 5, 6)); X, Z = x + u * np.cos(q) + v * np.sin(q), z - u * np.sin(q) + v * np.cos(q); y = raw.at(a, X, Z)
            if raw.at(free, X, Z).min() > 2.5 and np.ptp(y) < 1.8: best.append((np.ptp(y) + .02 * np.hypot(x + 84, z + 88), x, z, round(q, 2), round(float(y.mean()), 1), round(float(np.ptp(y)), 2)))
trail = np.array(tracks["sheep"]); best = [q for q in best if np.hypot(trail[:, 0] - q[1], trail[:, 1] - q[2]).min() > 9.5]; print("Sheepfold plots clear of water and of the sheep track: x, z, turn, level, relief", [q[1:] for q in sorted(best)[:5]])

strip, tower = valley.STRIP, plan.TOWERS[6]; eye = (tower["at"][0], tower["top"] + 1.6, tower["at"][1]); line = valley.dense([(*q, 0) for q in strip], 2)
def view(q, tall): y = float(raw.at(b, [q[0]], [q[1]])[0]) + tall; t = np.linspace(.02, .985, 700); return bool((eye[1] + (y - eye[1]) * t > raw.at(b, eye[0] + (q[0] - eye[0]) * t, eye[2] + (q[1] - eye[2]) * t)).all())
print("N5 eye %.1f, strip every 2 m: standing 1.75 m seen at" % eye[1], [tuple(np.round(q[:2]).astype(int).tolist()) for q in line if view(q, 1.75)], "of", len(line), " crouching seen at", sum(view(q, 1.0) for q in line))
print("N5 strip heights", np.round(raw.at(b, *np.array(strip).T), 1).tolist())
for name, pts in (("Old tower shelf", [(-46, -104), (-42, -107), (-36, -102), (-15, -102), (8, -101)]), ("fallen blocks", [q[:2] for q in valley.BLOCKS])):
    p = valley.dense(valley.curve([(*q, 0) for q in pts], 2) if len(pts) == 5 else [(*q, 0) for q in pts], .5); y = raw.at(b, p[:, 0], p[:, 1]); g = np.abs(y[4:] - y[:-4]) / 2; k = int(g.argmax()); print(name, "heights every 4 m", np.round(y[::8], 1).tolist(), "steepest over 2 m %.0f%% at (%.0f, %.0f), biggest step in half a metre %.2f" % (g[k] * 100, p[k + 2, 0], p[k + 2, 1], np.abs(np.diff(y)).max()))

f = valley.frontier()
for q in f["ditches"]:
    p = valley.dense(valley.curve([tuple(r) for r in q["line"]], 2), .5); t = np.gradient(p[:, :2], axis=0); t /= np.hypot(*t.T)[:, None]; v = np.arange(-9, 9.1, .25); S = np.array([raw.at(b, r[0] - m[1] * v, r[1] + m[0] * v) for r, m in zip(p, t)]); B = np.array([raw.at(a, r[0] - m[1] * v, r[1] + m[0] * v) for r, m in zip(p, t)]); mid = S[:, 28:45].min(1); print("ditch", q["name"], "floor along it every 2 m", np.round(mid[::4], 1).tolist())
    for x in ([-6, 1, 4, 10] if q["name"] == "crown" else [25, 31, 36]): k = int(np.abs(p[:, 0] - x).argmin()); print("   section at x %d, z %.1f, every metre from the castle side:" % (x, p[k, 1]), np.round(S[k][::4], 1).tolist())
    e = p[[0, -1]]; print("   beyond the ends, 2 and 5 m:", [[round(float(raw.at(b, [r[0] + g * m[0]], [r[1] + g * m[1]])[0]), 1) for g in ((-2, -5) if i == 0 else (2, 5))] for i, (r, m) in enumerate(zip(e, t[[0, -1]]))])
print("north side, height at 0, 1, 2, 3, 4, 6, 8 m outside the wall face"); w = plan.WALLS[3]["line"]
for x in (-34, -28, -20, -8, 0, 8, 16, 24, 32, 40): z = np.interp(x, [q[0] for q in w], [q[1] for q in w]) - 1.9; print("   x %4d:" % x, np.round(raw.at(b, [x] * 7, [z - g for g in (0, 1, 2, 3, 4, 6, 8)]), 1).tolist(), "was", np.round(raw.at(a, [x] * 7, [z - g for g in (0, 1, 2, 3, 4, 6, 8)]), 1).tolist())
for n in ("palisade", "palisade_east"): p = valley.dense([(*q, 0) for q in f["forework"][n]], 2); print("forework", n, "ground, then bank above the ground 3.5 m inside:", np.round(raw.at(b, p[:, 0], p[:, 1]), 1).tolist())
r = valley.dense(valley.curve(plan.ROADS[0]["points"]), .5); print("Crown road at the ditch, z and height:", [(round(float(q[1]), 1), round(float(raw.at(b, [q[0]], [q[1]])[0]), 1)) for q in r if 7 < q[1] < 18][::2])
print("pass road past the ditch deck, which ends at z -117.9 (y 20.6 to 20.9)")
for x in (5.6, 8, 9.4): print("   x %.1f, z -116 to -123:" % x, np.round(raw.at(b, [x] * 8, -116.0 - np.arange(8)), 2).tolist())
from scipy import ndimage as nd
tracks = json.load(open(sys.argv[2] + "/tracks.json"))
for n in ("sheep", "crags", "cragstream", "scree", "shoulder", "ridge", "screepass", "postern", "water", "mine", "gully", "shelf"):
    if n not in tracks: continue
    p = np.array(tracks[n]); q = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]; u = np.arange(0, q[-1], .4); x, z = np.interp(u, q, p[:, 0]), np.interp(u, q, p[:, 1]); k = np.abs(np.diff(raw.at(b, x, z))); i = int(k.argmax()); print("walk %-10s rises over 0.4 m in 0.4 m: %d of %d, most %.2f at (%.1f, %.1f)" % (n, (k > .4).sum(), len(k), k[i], x[i], z[i]))
for n, (X, Z) in {"crown west": (-13, 11), "crown east": (15.5, 12.5), "crown middle": (3, 12.5), "east west end": (22, 9.5), "east middle": (30, 10.5), "east east end": (39, 9.5)}.items():
    i, j = int((Z + 312) * 2), int((X + 256) * 2); o = float(b[i, j])
    for up in np.arange(0, 4, .05):
        lab, _ = nd.label(b <= o + up + .001); m = lab == lab[i, j]
        if b[m].min() < o - 1.5: break
    print("drain %s: floor %.2f, water stands %.2f m before it runs off" % (n, o, up))
for q in plan.TOWERS.values():
    e = (np.maximum(np.abs(raw.X - q["at"][0]), np.abs(raw.Z - q["at"][1])) if q["shape"] == "square" else np.hypot(raw.X - q["at"][0], raw.Z - q["at"][1])) - q["radius"]; lost = float((a - b)[e < 1].max())
    if lost > 0.05: print("footing", q["name"], "ground lost within 1 m of it: %.2f" % lost)

bank = valley.dense([(*q, 0) for q in strip], .3)[:115]; print("High Bank, every 0.3 m: out of sight of the Mill tower, crouching %d, standing %d of %d; ground added %.0f m3" % (sum(not view(q, 1.0) for q in bank), sum(not view(q, 1.75) for q in bank), len(bank), np.maximum(b - a, 0)[int((52 + 312) * 2):int((95 + 312) * 2), int((55 + 256) * 2):int((92 + 256) * 2)].sum() / 4))
r = np.array(valley.RIDGE); y = raw.at(b, r[:, 0], r[:, 1]); print("ridge tread, built minus asked:", np.round(y - r[:, 2], 2).tolist(), "ground there before:", np.round(raw.at(a, r[:, 0], r[:, 1]) - r[:, 2], 2).tolist())

print("West gate shelf, x -37 to -22, rows z -3 to 7:"); [print("  ", z, np.round(raw.at(b, np.arange(-37., -21, 3), [z] * 6), 1).tolist()) for z in (-3, 0, 3, 5, 7)]
for v in plan.BUILDINGS.values():
    X, Z = raw.X - v["at"][0], raw.Z - v["at"][1]; c, s = np.cos(v["turn"]), np.sin(v["turn"]); e = np.hypot(np.maximum(np.abs(X * c - Z * s) - v["size"][0] / 2, 0), np.maximum(np.abs(X * s + Z * c) - v["size"][1] / 2, 0)); f = np.hypot(*np.gradient(b, .5)); q = lambda lo, hi: (e >= lo) & (e < hi); print("plot %-14s floor off level by at most %.2f; share flatter than 1 in 50: 0.5 to 2 m out %.0f%%, 2 to 5 m out %.0f%%; before %.0f%%" % (v["name"], np.abs(b - v["level"])[e < .01].max(), 100 * (f[q(.5, 2)] < .02).mean(), 100 * (f[q(2, 5)] < .02).mean(), 100 * (np.hypot(*np.gradient(a, .5))[q(.5, 5)] < .02).mean()))

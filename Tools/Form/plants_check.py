import json, sys, numpy as np
from scipy.spatial import cKDTree
ground, folder = sys.argv[1], sys.argv[2]
names = [k["name"] for k in json.load(open(folder + "/plants.json"))["kinds"]]
t = np.dtype([(n, "<f4") for n in "x y z height spread lean toward age girth bare flag flagTo slope slopeTo".split()] + [("seed", "<u4"), ("kind", "u1"), ("was", "u1"), ("state", "u1"), ("thicket", "u1")])
p = np.fromfile(folder + "/plants.bin", t); h = np.fromfile(ground + "/top.f32", "<f4").reshape(2305, 2049)
p = p[(abs(p["x"]) < 253) & (p["z"] > -309) & (p["z"] < 261)]
def at(x, z):
    u, v = (x + 256) * 4, (z + 312) * 4; i, j = u.astype(int), v.astype(int); u, v = u - i, v - j
    return (h[j, i] * (1 - u) + h[j, i + 1] * u) * (1 - v) + (h[j + 1, i] * (1 - u) + h[j + 1, i + 1] * u) * v
kind = np.array([names[k] for k in p["kind"]]); up = ~np.isin(kind, ["fallen"]); off = p["y"] - at(p["x"], p["z"])
print("standing plants off the ground by more than 5 cm:", int((abs(off[up]) > .05).sum()), "of", int(up.sum()))
print("slope under trees over 8 m, 50/95/100%:", np.percentile(p["slope"][up & (p["height"] > 8)], [50, 95, 100]).round(1))
trees = up & (p["height"] > 5) & (kind != "stump"); xy = np.c_[p["x"], p["z"]][trees]; tree = cKDTree(xy); d, n = tree.query(xy, 2)
r = p["girth"][trees] / 2; print("trunks that touch:", int((d[:, 1] < r + r[n[:, 1]]).sum()), " trees over 5 m:", len(xy))
rng = np.random.default_rng(1); box = np.array([[-240, -200], [-120, 100]]); q = xy[(xy[:, 0] < -110) & (xy[:, 1] > -200) & (xy[:, 1] < 150)]
if len(q) > 50:
    lo, hi = q.min(0), q.max(0); dens = len(q) / np.prod(hi - lo); print("Clark-Evans spacing index, west slope (1 random, above 1 even, below 1 clumped): %.2f" % (cKDTree(q).query(q, 2)[0][:, 1].mean() * 2 * np.sqrt(dens)))
    c = np.histogram2d(q[:, 0], q[:, 1], bins=[np.arange(lo[0], hi[0], 20), np.arange(lo[1], hi[1], 20)])[0]; print("trees per 20 m square: mean %.1f, variance/mean %.1f, empty %.0f%%" % (c.mean(), c.var() / c.mean(), 100 * (c == 0).mean()))
ways = json.load(open("Build/Form/ways.json"))["ways"]
for w in ways:
    if w["kind"] == "inside": continue
    a = np.array([q[:2] for q in w["points"]], float); best = np.full(len(p), 1e9)
    for s, e in zip(a, a[1:]):
        v = e - s; k = np.clip(((p["x"] - s[0]) * v[0] + (p["z"] - s[1]) * v[1]) / max(v @ v, 1e-9), 0, 1); best = np.minimum(best, np.hypot(p["x"] - s[0] - k * v[0], p["z"] - s[1] - k * v[1]))
    m = (best < .45 + p["girth"] / 2) & up
    if m.sum(): print("way", w["id"], "has", int(m.sum()), "plants on its line")
cov = np.zeros((288, 256), bool); gx, gz = np.meshgrid(np.arange(256) * 2 - 255., np.arange(288) * 2 - 311.)
low = cov.copy()
for q in p[up]:
    i0, i1 = int((q["x"] - q["spread"] + 256) // 2), int((q["x"] + q["spread"] + 256) // 2) + 1; j0, j1 = int((q["z"] - q["spread"] + 312) // 2), int((q["z"] + q["spread"] + 312) // 2) + 1
    s = np.s_[max(j0, 0):j1, max(i0, 0):i1]; m = np.hypot(gx[s] - q["x"], gz[s] - q["z"]) < max(q["spread"], 1.0)
    (cov if q["height"] > 4 else low)[s] |= m
wood = np.hypot(gx, gz + 45) > 130
print("crowns cover %.0f%% of the slopes beyond 130 m, low plants %.0f%%" % (100 * cov[wood].mean(), 100 * low[wood].mean()))
hgt = p["height"][trees]; print("tree heights 5/25/50/75/95/100%:", np.percentile(hgt, [5, 25, 50, 75, 95, 100]).round(1))

w = np.fromfile(folder + "/water.u8", "u1").reshape(2305, 2049); wet = w[((p["z"] + 312) * 4 + .5).astype(int), ((p["x"] + 256) * 4 + .5).astype(int)] > 0; print("rooted in water, not reeds:", int((wet & up & (kind != "reed")).sum()), " reeds:", int((wet & (kind == "reed")).sum()))
def inside(q, o):
    o = np.array(o); a, b = o, np.roll(o, 1, 0); x, z = q[:, :1], q[:, 1:]; return (((a[:, 1] > z) != (b[:, 1] > z)) & (x < (b[:, 0] - a[:, 0]) * (z - a[:, 1]) / np.where(b[:, 1] == a[:, 1], 1e-9, b[:, 1] - a[:, 1]) + a[:, 0])).sum(1) % 2 == 1
for b in json.load(open("Build/Form/water.json")).get("bogs", []):
    q = np.c_[p["x"], p["z"]]; f = np.array(b["firm"])[:, :2]; a, e = f[:-1], f[1:] - f[:-1]
    s = np.clip(((q[:, None] - a) * e).sum(2) / (e * e).sum(1), 0, 1); d = np.linalg.norm(q[:, None] - a - s[..., None] * e, axis=2).min(1); near = np.hypot(q[:, 0] - b["at"][0], q[:, 1] - b["at"][1]) < 14
    print(b["name"], "plants in the soft outline:", int(inside(q, b["soft"]).sum()), " on the firm strip:", int((d < b["firm_width"] / 2).sum()), " within 14 m of the middle:", dict(zip(*[v.tolist() for v in np.unique(kind[near], return_counts=True)])), " within 10 m of (-100, -166):", int((np.hypot(q[:, 0] + 100, q[:, 1] + 166) < 10).sum()))
import os
keep = os.path.join(os.path.dirname(os.path.abspath(__file__)), "woods-keep.json")
for w in json.load(open(keep)):
    (a, b), (c, e) = w["x"], w["z"]; near = (p["x"] > a - 9) & (p["x"] < b + 9) & (p["z"] > c - 9) & (p["z"] < e + 9); tall = near & (p["height"] > 4) & np.isin(kind, names[:11]); low = near & (p["height"] <= 4) & up
    gx, gz = np.meshgrid(np.arange(a + .5, b), np.arange(c + .5, e)); reach = lambda m, r: (np.hypot(gx[..., None] - p["x"][m], gz[..., None] - p["z"][m]) < r).any(-1)
    n = int((tall & (p["x"] >= a) & (p["x"] <= b) & (p["z"] >= c) & (p["z"] <= e)).sum()); crowns = reach(tall, p["spread"][tall]).mean(); free = 1 - (reach(low, np.maximum(.4, .8 * p["spread"][low])) | reach(tall, .6)).mean()
    bad = [t for t, no in (("too few trees", n < w["trees"]), ("open crowns", crowns < w["crowns"]), ("no room for men", free < w["free"][0])) if no]
    print(f"{w['name']}: {n} trees over 4 m (at least {w['trees']}), crowns over {crowns:.0%}, free ground {free:.0%}:", ", ".join(bad) or "good")

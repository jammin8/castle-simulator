import json, os, subprocess, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W, crag_body as B, crag_one as O
PLACES = {
    "rib": dict(name="scarp-rib", turn=-45.9, at=(14.2, -39.5), up=9.0, high=8.6, brow=(5.4, 12.0), foot=((-2, 2.4), (15, 2.4)), fall=6.0, span=(-.4, 13.6), line=[(13.4, -40.2, 19.1), (14.2, -39.3, 19.1), (15.2, -37.8, 19.15), (16.6, -35.6, 18.95), (17.4, -34.7, 18.8), (18.6, -33.8, 18.75), (20.3, -33.0, 18.4), (21.3, -32.3, 17.7), (21.9, -31.3, 17.0), (22.5, -30.5, 16.6), (24.2, -29.8, 16.4)], stop=(23.5, 1, 0), deep=2.6, ribs=[(4.6, .1, 1.5, 2.6, .35, 0, 0), (9.6, -.1, 1.3, 3, -.25, 0, 0)], calm=[(3.0, 7.4, 1.8, 1.6), (7.6, 6.6, 1.7, 1.7)], seeds=(401, 411), tri=70000),
    "low": dict(name="scarp-low", turn=-70.0, at=(-59.9, -30.0), up=.4, high=9.6, brow=(5.4, 14.0), foot=((-9, 3.0), (10, 3.0)), fall=-1.0, span=(-6.6, 8.2), line=[(-61.0, -37.6, 4.75), (-60.6, -36.0, 5.3), (-60.25, -34.6, 5.8), (-60.1, -33.0, 6.3), (-59.95, -31.4, 7.0), (-59.8, -30.0, 7.55), (-59.65, -28.4, 8.0), (-59.55, -27.0, 8.6), (-59.4, -25.8, 9.2), (-59.0, -24.4, 9.5), (-58.2, -23.2, 9.6), (-57.0, -22.7, 9.6), (-55.4, -22.4, 9.6)], deep=2.2, tread=1, ribs=[(-3.4, .1, 1.4, 2.6, .35, 0, 0), (1.6, .2, 1.2, 3, -.5, 0, 0), (4.6, -.1, 1.5, 2.6, .4, 0, 0)], calm=[(-1.4, 5.4, 1.7, 1.4), (3.4, 7.0, 1.6, 1.6)], seeds=(403, 413), tri=110000),
    "mid": dict(name="scarp-mid", turn=-90.0, at=(-57.2, -30.0), up=3.6, high=9.4, brow=(5.4, 14.0), foot=((-7, 2.4), (6, 2.4)), fall=1.0, span=(-5.6, 4.7), line=[(-57.0, -37.0, 12.3), (-57.0, -35.0, 12.3), (-57.15, -33.7, 12.3), (-57.25, -31.7, 12.2), (-57.0, -29.7, 11.7), (-56.75, -27.9, 11.0), (-56.75, -26.4, 10.2), (-56.8, -25.2, 9.8)], deep=1.7, tread=1, front=2.2, ribs=[(-2.2, .1, 1.2, 2.6, .15, 0, 0), (1.4, -.1, 1.1, 3, -.25, 0, 0)], calm=[(-.6, 6.2, 1.3, 1.1)], seeds=(405, 415), tri=70000),
    "end": dict(name="scarp-end", turn=-90.0, at=(-55.6, -20.0), up=.6, high=10.2, brow=(5.4, 14.0), foot=((-5, 3.0), (5, 3.0)), fall=0.5, span=(-3.4, 2.8), line=[(-55.75, -23.6, 10.0), (-55.75, -22.4, 10.2), (-55.6, -20.6, 10.5), (-55.4, -19.0, 10.5), (-55.35, -17.0, 10.3)], deep=1.3, tread=1, ribs=[(-1.4, .1, 1.3, 2.6, .3, 0, 0), (1.4, -.1, 1.1, 3, -.3, 0, 0)], calm=[(.2, 6.4, 1.5, 1.6)], seeds=(407, 417), tri=60000),
}
ROAD = np.array([(-61.8, 4.28, -38.9), (-60.37, 4.71, -37.46), (-59.55, 5.42, -35.66), (-59.15, 6.21, -33.69), (-58.87, 7.03, -31.71), (-58.63, 7.73, -29.71), (-58.43, 8.375, -27.72), (-58.05, 9.1, -25.77), (-57.13, 9.7, -24.16), (-55.86, 9.7, -24.9), (-55.44, 10.4, -26.78), (-55.34, 11.4, -28.78), (-55.29, 12.1, -30.78), (-54.64, 12.4, -32.67), (-52.7, 12.45, -33.01)])



RAVINE = np.array([(-58, 1.3, 3), (-59, 2.15, -19), (-62, 2.58, -25), (-62, 4.14, -40), (-66, 4.5, -47)], float)


WATER = np.array([(52.1, 10.9, -34.1), (54.0, 11.0, -33.5), (55.7, 10.8, -34.3), (56.4, 10.0, -36.2), (57.0, 9.4, -38.1), (57.7, 8.8, -40.0), (58.7, 7.8, -41.7), (59.9, 7.2, -43.2)], float)
WATER_LOW = np.array([(59.9, 7.2, -43.2), (61.1, 6.8, -42.1), (62.0, 5.7, -40.4), (62.7, 4.6, -38.5), (63.1, 3.6, -36.5), (63.7, 2.6, -34.6), (64.3, 1.9, -32.7), (65.1, 1.1, -30.8), (66.7, 0.3, -29.5), (68.8, -0.5, -29.9)], float)
FAN = np.array([(-60, 11, -93), (-56, 14.65, -86.5), (-52, 18.3, -80)], float)
FLOOR = np.array([(-60, 8.9, -87), (-61, 10.1, -90), (-54, 12, -101), (-49, 13.4, -102), (-45, 14.7, -105)], float)
PASS = np.array([(8, 21.3, -98.4), (8, 21.2, -102.4), (8, 20.2, -104.4), (8, 21.1, -106.4), (8, 21.0, -110.4)], float)


def fresh(name, turn, line, foot, seed, **more):
    import random
    t = np.radians(turn); c, k = np.cos(t), np.sin(t); at = (round(sum(a[0] for a in line) / len(line), 2), round(sum(a[1] for a in line) / len(line), 2)); xs = [(a - at[0]) * c - (b - at[1]) * k for a, b, _ in line]; x0, x1 = min(xs) + .4, max(xs) - .4; w = x1 - x0; g = random.Random(seed); up = round(foot - 2.5, 1); top = max(a[2] for a in line); ribs = []; q = x0 + g.uniform(1.5, 3.0); sg = g.choice([-1, 1])
    while q < x1 - 1: ribs.append((round(q, 1), round(g.uniform(-.2, .3), 2), round(g.uniform(1.4, 2.8), 1), round(g.uniform(2.4, 3.2), 1), round(sg * g.uniform(.35, .85), 2), 0, 0)); sg = -sg; q += g.uniform(3.4, 6.5)
    mid = (foot + top) / 2 - up; calm = [(round(x0 + w * u + g.uniform(-.6, .6), 1), round(mid + g.uniform(-.8, 1.2), 1), round(g.uniform(1.8, 3.2), 1), round(g.uniform(1.4, 2.4), 1)) for u in ((.3, .72) if w > 9 else (.5,))]
    return dict(dict(name="scarp-" + name, turn=turn, at=at, up=up, high=round(max(7.2, top - up - 6 + 2.5), 1), brow=(4.0, 16.0), foot=((x0 - 4, 2.6), (x1 + 4, 2.6)), fall=round(x0 + w * g.uniform(.2, .8), 1), span=(round(x0, 1), round(x1, 1)), line=line, deep=2.0, ribs=ribs, calm=calm, ledges=[(round(x0 + w * g.uniform(.2, .8), 1), round(g.uniform(1.6, 3.0), 1), round(mid + g.uniform(-1, 1), 1), round(g.uniform(.4, .8), 2))], seeds=(seed, seed + 10), tri=int(900 * w * max(4, top - foot))), **more)


NEW = [
    fresh("nwest", -90.0, [(-54.4, -79.2, 17.2), (-54.8, -81.5, 16.6), (-54.2, -84.2, 17.2), (-53.2, -86.6, 18.0), (-52.4, -89.0, 17.8), (-52.6, -91.5, 17.9), (-53.0, -94.3, 17.4), (-52.4, -96.8, 16.8), (-52.0, -99.4, 15.6)], 9.0, 1501, tread=1, road=FAN, lower=FLOOR, wide=.7, clearing=9.0, ends="ab"),
    fresh("ncorner", 180.0, [(-36.6, -103.6, 17.4), (-39.0, -103.8, 17.6), (-41.4, -103.6, 17.8), (-43.6, -103.0, 17.3), (-46.2, -102.4, 16.4), (-47.6, -102.0, 15.6)], 12.6, 1503, tread=1, road=FLOOR, lower=FLOOR, wide=1.5, clearing=6.0, ends="ab"),
    fresh("pass", 180.0, [(14.0, -102.6, 19.6), (12.4, -103.4, 20.2), (10.4, -105.0, 20.3), (8.0, -105.5, 20.0), (5.6, -104.9, 20.1), (3.8, -104.0, 19.5), (2.0, -103.6, 18.9)], 13.2, 1505, tread=1, road=PASS, lower=None, wide=2.5, clearing=7.0, ends="ab"),
    fresh("neast", 135.0, [(54.2, -91.0, 17.6), (53.7, -94.0, 17.3), (53.3, -97.0, 16.4), (52.6, -100.0, 15.6), (51.2, -103.0, 15.0), (48.6, -105.0, 14.8), (45.5, -105.2, 15.6), (42.5, -104.8, 16.2), (39.8, -104.5, 16.2)], 8.2, 1507, clearing=10.0, ends="ab"),
    fresh("prom", 135.0, [(67.0, -64.6, 14.6), (67.2, -69.0, 15.0), (66.3, -73.0, 15.1), (63.0, -76.0, 15.3), (59.0, -78.0, 15.6), (55.5, -80.0, 15.9), (53.6, -81.8, 15.7)], 9.8, 1509, clearing=10.0, ends="ab"),
    fresh("water", 75.0, [(55.4, -28.0, 8.4), (56.2, -30.4, 9.0), (56.9, -32.4, 9.8), (57.2, -34.0, 10.3), (57.7, -35.9, 9.7), (58.3, -37.8, 9.1), (59.0, -39.7, 8.5), (59.9, -41.3, 7.5)], 2.6, 1511, tread=1, road=WATER, lower=WATER_LOW, wide=1.05, front=2.6, ends="ab"),
    fresh("wfoot", 90.0, [(61.4, -20.6, 4.4), (61.9, -22.6, 5.0), (61.6, -24.8, 5.3), (62.5, -27.0, 4.7), (62.9, -29.2, 4.0), (62.3, -31.0, 3.5)], 1.0, 1515, tread=1, road=WATER_LOW, lower=WATER_LOW, wide=1.05, front=0, ends="ab"),
    fresh("eagle", 90.0, [(61.4, -45.2, 9.0), (62.0, -46.6, 11.0), (63.1, -48.4, 13.0), (63.9, -50.3, 14.0), (63.6, -52.0, 14.4), (62.5, -53.6, 14.6), (60.9, -55.0, 14.8)], 4.8, 1513, tread=1, road=WATER, lower=WATER_LOW, wide=1.05, front=0, ends="a"),
]
PLACES.update({q["name"][6:]: q for q in NEW})
TIERS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "crag_tiers.json")
if os.path.exists(TIERS):
    for name, q in json.load(open(TIERS)).items(): b = PLACES[q["base"]]; PLACES[name] = fresh(name, q["turn"], [tuple(p) for p in q["line"]], q["foot"], q["seed"], clearing=8.0, ends="ab", deep=3.2, base=q["base"], **{k: b[k] for k in ("tread", "road", "lower", "wide") if k in b})


def lane(inside, wide=1.7, road=None):
    g = np.random.default_rng(91); q = inside(ROAD if road is None else road); l = []
    for a, b in zip(q, q[1:]):
        n = max(1, int(np.ceil(np.hypot(*(b - a)[[0, 2]]) / .7))); d = (b - a)[[0, 2]]; d = d / max(1e-6, np.hypot(*d)); s_ = np.array([-d[1], d[0]])
        for i in range(n):
            p0, p1 = a + (b - a) * i / n, a + (b - a) * (i + 1) / n; c = [p0[[0, 2]] - d * .2, p1[[0, 2]] + d * .2]; w = wide / 2 + g.uniform(-.05, .12, 2); t = g.uniform(0, .5); hi = 2.4 + g.uniform(0, .5)
            l.append(m.Manifold.hull_points(np.array([(o[0] + s_[0] * k * (w[h] + f), y, o[1] + s_[1] * k * (w[h] + f)) for o in c for h, k in enumerate((-1, 1)) for y, f in ((min(p0[1], p1[1]) - .02, 0), (max(p0[1], p1[1]) + 1.2 + t, .12), (max(p0[1], p1[1]) + hi, -.15))], np.float32)))
    return m.Manifold.batch_boolean(l, m.OpType.Add)


def broken_end(x, sign, y0, y1, edge, seed):
    g = np.random.default_rng(seed); l = []; y = y0; back = 0.0; yaw = g.uniform(-28, 28)
    while y < y1 + .5:
        h = g.choice([.35, .6, .9, 1.4, 1.9], p=[.2, .25, .25, .2, .1]) * g.uniform(.85, 1.15); share = min(1, max(0, (y - y0) / max(1, y1 - y0))); back = max(back - .25 * g.random(), min(3.2, back + g.choice([-.2, .2, .7, 1.4], p=[.2, .25, .35, .2]))) if share > .04 else g.uniform(0, .5)
        yaw = yaw if g.random() < .55 else g.uniform(-32, 32); b = O.block((0, -.004, -16), (9, h + .004, 16)); b = b if sign > 0 else b.mirror([1, 0, 0]); l.append(b.rotate([0, yaw, 0]).translate([x - sign * back, y, edge])); y += h
    return m.Manifold.batch_boolean(l, m.OpType.Add).rotate([0, 0, float(g.uniform(-3, 3))])


def main():
    src, now, dst = sys.argv[1:4]; place = dict(PLACES[os.environ["PLACE"]], lip=.9, reach=7.0, toe=[(-99, 9), (99, 9)]); x0, x1 = place["span"]; up = place["up"]
    R3, o3 = O.frame_of(place); inside = lambda p: (p - o3) @ R3.T; outside = lambda p: p @ R3 + o3
    P, F, K = W.read(src); P = inside(P); old, kinds = R.solid(m, P, F, K); H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049).astype(float)
    G = .2; X, Z = np.meshgrid(np.arange(x0 - 1, x1 + 1.01, G), np.arange(-9, 16.01, G), indexing="ij"); q = outside(np.stack([X, X * 0, Z], -1)); land = nd.map_coordinates(H, [(q[..., 2] + 312) * 4, (q[..., 0] + 256) * 4], order=1) - o3[1]
    xs = X[:, 0]; zs = Z[0]; l = inside(np.array([(a, y, b) for a, b, y in place["line"]], float)); l = l[np.argsort(l[:, 0])]; edge = nd.gaussian_filter1d(np.interp(xs, l[:, 0], l[:, 2]), 3, mode="nearest"); rim = nd.gaussian_filter1d(np.interp(xs, l[:, 0], l[:, 1]), 3, mode="nearest"); print("edge", np.round(edge[::6], 2), "rim", np.round(rim[::6] + o3[1], 1), "land", np.round([np.interp(edge[i] + 1, zs, land[i]) + o3[1] for i in range(0, len(xs), 6)], 1))
    T = np.repeat(rim[:, None], len(zs), 1); tmp = dst[:dst.rfind("/") + 1] + place["name"] + "-body.npz"
    if not os.path.exists(tmp) or os.environ.get("STEP") == "body": Ml = B.body(X, Z, G, T * 0 - 9, T + (1.3 if 'base' in place else 0), T + (1.3 if 'base' in place else 0), edge - .9, x0, x1, place, R3)[0]; q = Ml.to_mesh(); np.savez(tmp, v=np.asarray(q.vert_properties)[:, :3], t=np.asarray(q.tri_verts))
    if os.environ.get("BODYONLY"): return
    q = np.load(tmp); Ml = m.Manifold(m.Mesh(q["v"], q["t"])); print("body", Ml.num_tri(), Ml.status())
    ray = W.Rays(P, F[np.abs(P[F][:, :, 0].mean(1) - (x0 + x1) / 2) < (x1 - x0) / 2 + 5], np.array([[x0 - 2, 0, -10], [x1 + 2, 0, 17]]), 1); top = np.zeros(X.shape)
    for i in range(X.shape[0]):
        for j in range(X.shape[1]): h, _ = ray.hits(X[i, j] + .0013, Z[i, j] + .0017, True); top[i, j] = h.max() if len(h) else land[i, j]
    rnd = lambda s, k: (lambda r: r / r.std())(nd.gaussian_filter(np.random.default_rng(k).normal(size=X.shape), s))
    lid = np.where(Z < edge[:, None] - 1.2, np.minimum(rim[:, None] + .1, nd.maximum_filter(top, 7) - .1), rim[:, None]); lid = nd.gaussian_filter(lid, 1.2) + .10 * rnd(5, 5) + .05 * rnd(1.8, 6)
    front = place.get("front", 3.0); reach_ = place.get("clearing", front); side_x = np.minimum(xs - x0, x1 - xs).clip(0); front = (min(front, 3.0) + (reach_ - min(front, 3.0)) * np.clip(side_x / 4, 0, 1) ** .7)[:, None] + (.5 * rnd(4, 9) if reach_ > front else 0)
    if place.get("tread"):
        r_ = inside(np.concatenate([a + (b - a) * np.linspace(0, 1, 48)[:, None] for a, b in zip(place.get('road', ROAD), place.get('road', ROAD)[1:])])); near = np.stack([np.hypot(X - a[0], Z - a[2]) for a in r_], -1); level = r_[near.argmin(-1), 1]; near = near.min(-1); level = level if 'base' not in place else nd.gaussian_filter(level, 6); print("edge to path", near[np.arange(len(xs)), np.argmin(abs(Z - edge[:, None]), 1)].min().round(2)); high = level > rim[:, None] - 1.5; cap = level - .06 + (.5 if 'base' not in place else 1.4) * np.maximum(0, near - place.get('wide', .9)); lid = np.where(high, np.minimum(lid, cap), lid)
    stop = place.get("stop", (999, 1, 0)); n = R3 @ np.array([stop[1], 0, stop[2]], float); c0 = float(n @ (R3 @ (np.array([stop[0], 0, 0]) - o3))) + .06; back = m.Manifold.extrude(m.CrossSection([([(a, -b) for a, b in zip(xs, edge - place["deep"])] + [(xs[-1], -7.0), (xs[0], -7.0)])[::-1]]), 60).rotate([-90, 0, 0]).translate([0, -20, 0]); zone = O.block((x0, -20, -8), (x1, 40, 7.0)) ^ back; zone = zone.trim_by_plane(tuple(-n), -c0); print("zone", zone.volume(), zone.status())
    mass = (Ml ^ zone) - O.field(X, Z, lid, 50.0); ends = place.get("ends", ""); mass = mass - broken_end(x0, -1, float(np.interp(edge[0] + 2, zs, land[0])), float(rim[0]) + 3, float(edge[0]), place["seeds"][0] + 5) if "a" in ends else mass; mass = mass - broken_end(x1, 1, float(np.interp(edge[-1] + 2, zs, land[-1])), float(rim[-1]) + 3, float(edge[-1]), place["seeds"][0] + 6) if "b" in ends else mass; clear = np.where((Z > edge[:, None] - .1) & (Z < edge[:, None] + front), land + .12 + .06 * rnd(3, 7), 45.0); clear = np.where((X < x0 + 1.0), 45, clear)
    if place.get("tread"): clear = np.where((near < place.get('wide', .9) + .7) & (clear < 40), np.maximum(clear, level + .06), clear); clear = np.where((near < place.get('wide', .9) + .05) & (clear < 40), np.maximum(clear, top.clip(None, level + .3) + .02), clear); clear = np.where((X > x1 - 1.0), 45, clear)
    if place.get('lower') is not None and place.get('road') is not None and reach_ > 3:
        for w_ in [place['lower']] + place.get('spare', []):
            r_ = inside(np.concatenate([a + (b - a) * np.linspace(0, 1, 12)[:, None] for a, b in zip(w_, w_[1:])])); d_ = np.stack([np.hypot(X - a[0], Z - a[2]) for a in r_], -1); lv = r_[d_.argmin(-1), 1]; d_ = d_.min(-1); clear = np.where((d_ < place.get('wide', .9) + .7) & (clear < 40), np.maximum(clear, np.minimum(top, lv + .3) + .02), clear)
    air = (O.field(X, Z, clear, 50.0) ^ O.block((x0, -20, -8), (x1, 40, max(7.0, min(15.0, reach_ + 4))))); air = air.trim_by_plane(tuple(-n), -c0); clip = os.environ.get('CLIP'); side_ = [float(q) for q in clip.split(',')] if clip else None; nn = R3 @ np.array([side_[0], 0, side_[1]]) if clip else None; dd = side_[2] - side_[0] * o3[0] - side_[1] * o3[2] if clip else 0; air = air.trim_by_plane(tuple(nn), dd) if clip else air; mass = mass.trim_by_plane(tuple(nn), dd) if clip else mass; air = air.as_original(); r = old - air; mass = mass if not place.get('tread') else mass - lane(inside) - lane(inside, 1.6, RAVINE) if 'road' not in place else mass - m.Manifold.batch_boolean([lane(inside, 2 * place['wide'] + .3, q) for q in (place['road'], place['lower']) if q is not None], m.OpType.Add); mo = mass.as_original(); kinds[mo.original_id()] = 1; kinds[air.original_id()] = 1; r = r + mo
    parts = r.decompose(); keep_ = [p for p in parts if p.num_tri() > 300 and p.volume() > 1]; print("pieces", len(parts), "kept", len(keep_), old.num_tri(), "to", r.num_tri(), "mass", mass.num_tri()); r = m.Manifold.batch_boolean(keep_, m.OpType.Add) if len(keep_) > 1 else keep_[0]
    R.save(m, r, kinds, dst, True, .0003); print(subprocess.run([os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../Build/Form/tmp/rock_untangle'), dst, dst, str(x0 - .4), str(x1 + .4), '-9', '15.5'], capture_output=True, text=True, check=True).stdout.strip())
    Pq, Fq, Kq = W.read(dst); Pq = outside(Pq); open(dst, "wb").write(b"VMSH" + np.array([len(Pq), len(Fq)], "<u4").tobytes() + Pq.astype("<f8").tobytes() + Fq.astype("<i4").tobytes() + Kq.astype("u1").tobytes() + np.zeros(len(Fq), "<i4").tobytes())


if __name__ == "__main__": main()

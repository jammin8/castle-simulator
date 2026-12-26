import math
import numpy as np
import hollow as H
import river as R
from wildkit import *

SECRET = [(-142.3, -86.9, 45.95, .95, .85), (-142.25, -86.0, 45.9, .9, .8), (-141.4, -84.8, 45.3, .95, .95), (-139.8, -84.1, 44.1, 1.0, 1.6), (-136, -84.6, 41.9, 1.1, 1.9), (-131, -82.5, 38.1, .95, 1.9), (-127, -83.8, 34.8, 1.0, 1.8), (-121, -81.4, 30.0, .9, 2.1), (-116.5, -82.4, 25.95, 1.1, 2.0), (-115.5, -82.3, 25.9, 1.15, 2.0), (-114.5, -82.1, 25.88, 1.1, 2.0), (-113.7, -81.9, 22.5, 1.2, 4.6), (-111, -80.6, 20.6, 1.05, 2.15), (-105.5, -81.2, 16.8, 1.0, 2.05), (-100.5, -79.4, 15.2, 1.2, 1.95), (-96.5, -78.1, 15.0, 2.0, 2.2)]
CUT = [(-95.0, -77.9, 15.0, 1.1, 1.85), (-91.5, -78.8, 14.6, 1.0, 1.8), (-86, -76.4, 12.6, .95, 1.75), (-80, -78.4, 9.5, 1.0, 1.85), (-74, -77.0, 6.9, 1.0, 1.85), (-68.6, -78.9, 4.4, 1.05, 1.8), (-64.6, -78.1, 3.5, 1.2, 1.8), (-61, -78.4, 3.4, 1.25, 1.8), (-57.4, -78.1, 3.7, 1.1, 1.75), (-54.6, -78.3, 4.2, 1.1, 1.8), (-52.6, -77.9, 5.2, .95, 1.95), (-47, -78.9, 9.6, .95, 1.95), (-41, -77.4, 12.9, 1.0, 1.75), (-34, -78.6, 14.1, .95, 1.75), (-27, -77.7, 14.8, .9, 1.7), (-21.6, -78.0, 15.2, .9, 1.7), (-19.9, -78.3, 15.25, .9, 1.7), (-18.9, -79.1, 15.3, .9, 1.7), (-18.1, -79.65, 15.3, .9, 1.7), (-17.86, -79.65, 15.3, .9, 1.7)]
SALLY = [(-67.0, -33.2, 3.0, 1.5, 1.8), (-70, -32.6, 3.1, 1.2, 1.75), (-74.5, -27, 3.1, 1.1, 1.75), (-78.6, -16, 2.9, 1.15, 1.75), (-80, -2, 2.5, 1.1, 1.7), (-79.3, 11, 2.0, 1.4, 1.8), (-79.8, 24, 1.5, 1.1, 1.75), (-78.2, 31, 1.15, 1.1, 1.75), (-75.2, 35.6, .85, 1.1, 1.75), (-71.4, 36.8, .65, 1.1, 1.75), (-68.0, 36.6, .5, 1.2, 1.7), (-64.6, 37.4, .42, 1.5, 1.8)]
DRIFT = [(-18.3, 10.2, 3.75, 1.5, 1.9), (-18.0, 8.2, 3.8, 1.25, 1.8), (-18.5, 5.6, 3.9, 1.2, 1.75), (-17.8, 2.7, 4.0, 1.15, 1.7)]
HALL = [(-64.2, -63.0, 5.5, 2.9, 2.6), (-67.2, -63.9, 6.3, 2.2, 2.3), (-70.4, -63.5, 7.6, 1.95, 2.1), (-73.5, -62.6, 8.5, 3.2, 3.0), (-79, -60.8, 9.2, 3.2, 3.0), (-83.6, -62.0, 11.6, 2.2, 2.3), (-87.2, -60.4, 13.9, 1.9, 2.1), (-88.9, -57.0, 16.0, 2.1, 2.1), (-87.7, -53.6, 17.6, 2.6, 2.4), (-86.4, -51.4, 18.0, 3.4, 2.8)]
LINK = [(-78.4, -64.6, 8.9, 1.3, 1.7), (-80.6, -69, 9.2, 1.0, 1.5), (-79.6, -73.6, 9.3, 1.0, 1.45), (-79.8, -77.9, 9.5, 1.0, 1.6)]

def secret(w):
    g = w.rng("secret"); a, b = Passage(SECRET, "cave", 61), Passage(CUT, "cut", 62); room = Room((-96.6, 16.2, -78.2), (3.1, 1.75, 2.2), .25, 15.0, None, 63); beck = Passage([(-64.6, -86, 4.4, .8, .75), (-62.4, -80, 3.35, .75, .8), (-61.2, -76, 3.2, .75, .8), (-61.6, -69, 2.6, .7, .7)], "cave", 65); stubs = [Passage([(-31.4, -78.2, 14.35, .8, 1.5), (-30.2, -79.8, 14.4, .75, 1.3)], "cut", 66, False), Passage([(-43.6, -78.2, 11.7, .8, 1.5), (-44.6, -76.4, 11.8, .7, 1.2)], "cut", 67, False)]; vent = Shaft((-97.6, -79.0), 16.6, w.ground(-97.6, -79.0) + 1, (.24, .2), 68)
    steps = []; q = b.path
    for x0, x1 in ((-91.5, -68.6), (-54.4, -41.5)): i, j = [int(np.argmin(np.abs(q.p[:, 0] - x))) for x in (x0, x1)]; steps += treads(q, q.s[i], q.s[j], g)
    q = a.path
    for x0, x1 in ((-139.4, -116.8), (-113.0, -100.9)): i, j = [int(np.argmin(np.abs(q.p[:, 0] - x))) for x in (x0, x1)]; steps += treads(q, q.s[i], q.s[j], g, sink=.8)
    holds = []
    for k, (up, u) in enumerate(((.65, .2), (1.3, -.2), (1.95, .18), (2.6, -.2))):
        t = (3.38 - up) / 3.38; c, d = np.array([-114.5 + .8 * t, -82.1 + .2 * t]), np.array([.97, .243]); n = np.array([d[1], -d[0]]); holds.append(H.Manifold.hull_points(np.array([(*(c + d * i + n * (u + j))[[0]], 22.5 + up + v, (c + d * i + n * (u + j))[1]) for i in (-.24, .2) for j in (-.14, .14) for v in (0, .17)])))
    hollow(w, "Secret way", [a, b, room, beck, *stubs, vent], .22, "all", dict(side="cut", top="cut", bottom="cut"), steps, .12, holds, Raised(w.ground, ((-143.75, -140.0, -86.5, -83.4, 47.4), (-142.6, -139.3, -85.7, -83.0, 47.9))))
    for x in (-88.6, -71.6, -49.8, -37): i = int(np.argmin(np.abs(b.path.p[:, 0] - x))); frame(w, b.path, b.path.s[i], "Secret way props")
    i = int(np.argmin(np.abs(b.path.p[:, 0] + 54.6))); frame(w, b.path, b.path.s[i], "Neck gate", 1.68, 1.12)
    for x, y, z, size, turn, chip in ((-142.3, 45.0, -85.1, (2.9, 1.95, 2.5), .05, .09), (-141.9, 46.85, -85.0, (3.7, .62, 3.1), .1, .13), (-141.0, 47.4, -84.4, (3.3, .5, 2.5), .02, .16), (-142.5, 45.4, -82.7, (2.3, 1.35, 2.6), .12, .12), (-141.7, 46.6, -82.2, (2.4, .7, 3.3), .07, .14), (-142.7, 45.3, -80.2, (1.8, 1.15, 2.2), .02, .15), (-140.2, 46.3, -86.7, (2.2, 1.2, 1.7), .08, .13), (-140.0, 47.4, -87.6, (2.5, .75, 2.2), .15, .14)): w.add(H.stone(g, (x, y, z), size, turn, chip, 0, .025), "cliff", "place/Fox Hole ledge")
    w.add(H.stone(g, (-142.5, w.ground(-142.5, -87.6), -87.6), (1.7, 1.15, .32), .12, .16, .2, .1), "boulders", "place/Fox Hole")
    for x, z, size in ((-143.9, -86.9, (.8, .45, .6)), (-141.2, -88.1, (.7, .4, .5))): w.add(H.stone(g, (x, w.ground(x, z), z), size, None, .2, size[1] * .35, .2), "boulders", "place/Fox Hole")
    walk(w, "Secret way", a.path); walk(w, "Secret way below", b.path); w.place("cave", "Fox Hole", (-142.3, 45.95, -86.4), (0, -1), (.9, .8)); w.place("drip", "The Drip", (-115.4, 25.9, -82.3), (1, 0), (1.1, 2.0)); w.place("drop", "Long Drop", (-114.1, 25.88, -82.0), (1, 0), (1.1, 3.4)); w.place("room", "Breath Chamber", (-96.6, 15.0, -78.2), (1, 0), (6, 2.7)); w.place("gate", "Neck Gate", (-54.6, 4.2, -78.3), (-1, 0), (.9, 1.62))

def sally(w):
    g = w.rng("sally"); a = Passage(SALLY, "cut", 71); wait = Room((-80.6, 3.0, 11.4), (1.7, 1.5, 2.4), 0, 2.0, None, 72); hollow(w, "Sally tunnel", [a, wait], .24, "all", dict(side="cut", top="cut", bottom="cut"), (), .12); y = .45; w.add(H.Manifold.hull_points(np.array([(u, v, c) for u in (-67.05, -66.85) for v in (y + 1.42, y + 1.6) for c in (35.6, 37.9)])), "timber", "place/Sally tunnel props"); heap(w, "Alder Hole", (-65.6, .4, 38.6), 5, 1.0, .5, g, None, False)
    for x, z in ((-71.4, -31), (-79.4, -8), (-79.6, 17), (-78.4, 30), (-73.4, 36.3), (-70.0, 36.7), (-68.2, 36.6)): i = int(np.argmin(np.hypot(a.path.p[:, 0] - x, a.path.p[:, 2] - z))); frame(w, a.path, a.path.s[i], "Sally tunnel props")
    walk(w, "Sally tunnel", a.path); w.place("cave", "Shepherd's Hole", (-68.6, 3.05, -33), (1, 0), (1.3, 1.75)); w.place("cave", "Alder Hole", (-67.0, .47, 36.8), (1, 0), (1.3, 1.65))

def drift(w):
    a = Passage(DRIFT, "cut", 81); hollow(w, "Trial drift", [a], .22, "all", dict(side="cut", top="cut", bottom="cut"), (), .11)
    for z in (8.4, 5.6): i = int(np.argmin(np.abs(a.path.p[:, 2] - z))); frame(w, a.path, a.path.s[i], "Trial drift props")
    walk(w, "Trial drift", a.path); w.place("mine", "Old trial drift", (-18.1, 3.8, 8.6), (0, 1), (1.25, 1.8))

def hall(w):
    g = w.rng("hall"); a = Passage(HALL, "cave", 91); room = Room((-76.4, 10.0, -61.9), (7.4, 3.6, 4.4), .28, 8.6, 13.3, 92, (-82.4, -61.3, 4.3, 2.4)); link = Passage(LINK, "cave", 93); q = a.path; i, j = [int(np.argmin(np.hypot(q.p[:, 0] - x, q.p[:, 2] - z))) for x, z in ((-81, -61.2), (-88.4, -55.6))]; hollow(w, "Winter Hall", [a, room], .3, "land", tol=.15); hollow(w, "Blind Lead", [link], .24, "land", tol=.12); rest = resting(w, a, room)
    heap(w, "Winter Hall", (-79.6, 9.3, -58.6), 13, 2.5, 1.15, g, rest, True); heap(w, "Winter Hall", (-71.8, 8.3, -60.6), 5, .9, .7, g, rest, True); heap(w, "Winter Hall", (-65.4, 6.0, -61.0), 6, 1.1, .8, g, rest, True); fallen(w, link, g)
    walk(w, "Winter Hall", a.path); walk(w, "Blind Lead", link.path); w.place("cave", "Lower Mouth", (-66.6, 6.1, -63.7), (1, 0), (2.2, 2.3)); w.place("cave", "Upper Mouth", (-87.4, 17.7, -53.0), (.4, 1), (2.6, 2.4)); w.place("cave", "Winter Hall", (-76.4, 8.6, -61.9), (1, 0), (14, 4.7))

def fallen(w, link, g, z0=-68.4, z1=-71.6):
    p = link.path.p; t = link.path.t; blocks = []
    for z in np.linspace(z0 - .4, z1 + .4, 4):
        i = int(np.argmin(np.abs(p[:, 2] - z))); x, y, zz, wd, ht = p[i]; n = np.array([t[i][1], -t[i][0]])
        for side in (-1, 1):
            for up in (0, 1): c = np.array([x, zz]) + n * side * (.27 * wd + .06) + g.normal(0, .05, 2); blocks.append(H.stone(g, (c[0], y - .15 + up * (.5 * ht + .02) + g.uniform(-.05, .05), c[1]), (.72 * wd + .28, .62 * ht + .22, 1.05), math.atan2(n[0], n[1]) + 1.57 + g.normal(0, .12), .1, 0, .07))
    for z, r in ((z0 + .35, .5), (z1 - .35, .45)): heap(w, "Stone fall", (float(p[int(np.argmin(np.abs(p[:, 2] - z))), 0]), float(p[int(np.argmin(np.abs(p[:, 2] - z))), 1]), z), 5, r, .5, g, resting(w, link), True)
    for b in blocks: w.add(b, "boulders", "place/Stone fall")
    widest = []
    for z in np.arange(z0 - .3, z1 + .3, -.1):
        i = int(np.argmin(np.abs(p[:, 2] - z))); x, y, zz, _, _ = p[i]; X, Y = np.meshgrid(np.arange(x - 1.6, x + 1.61, .06), np.arange(y - .4, y + 2.6, .06)); q = np.stack([X.ravel(), Y.ravel(), np.full(X.size, zz)], 1); free = link(q) < 0
        for b in blocks:
            m = b.to_mesh(); v, f = np.array(m.vert_properties, float)[:, :3], np.array(m.tri_verts); N = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]); d = (N * v[f[:, 0]]).sum(1); free &= ~((q @ N.T - d) <= 0).all(1)
        solid = q[~free][:, :2]; widest.append(max((float(np.hypot(*(solid - c).T).min()) for c in q[free][:, :2]), default=0.0))
    print(f"   Stone fall: {len(blocks)} roof blocks, tightest ball {min(widest):.2f} m, widest {max(widest):.2f} m")

def seat(w, x, z, into, reach=13, deep=4.0):
    X, Z = np.meshgrid(np.arange(x - reach, x + reach + .1, 1.0), np.arange(z - reach, z + reach + .1, 1.0)); X, Z = X.ravel(), Z.ravel(); best = None; main = math.atan2(into[1], into[0]); base = np.array(w.ground(X, Z), float)
    for a in np.radians(np.arange(-60, 61, 20)):
        t = np.array([math.cos(main + a), math.sin(main + a)]); rise = np.min([np.array(w.ground(X + t[0] * deep - t[1] * u, Z + t[1] * deep + t[0] * u), float) for u in (-1.6, 0, 1.6)], 0) - base; flat = np.abs(np.array(w.ground(X - t[0] * 2, Z - t[1] * 2), float) - base); score = np.minimum(rise, 5.5) - .8 * np.maximum(flat - .8, 0) - .04 * np.hypot(X - x, Z - z) - .3 * abs(a); k = int(np.argmax(score)); best = (score[k], np.array([X[k], Z[k]]), t, float(base[k]) - .1, float(rise[k])) if best is None or score[k] > best[0] else best
    print(f"   seat at {best[1].round(1)} toward {best[2].round(2)}, floor {best[3]:.1f}, ground {best[4]:.1f} m higher {deep} m inside"); return best[1:4]

def shelters(w):
    g = w.rng("shelters"); a = Passage([(114.6, 13.6, -1.7, 3.0, 2.2), (116.2, 17.4, -1.75, 5.0, 3.0), (116.8, 22.4, -1.8, 5.6, 3.2), (116.4, 27.0, -1.9, 4.8, 2.8), (115.0, 31.0, -2.1, 2.8, 2.0)], "cave", 141); hollow(w, "The Long Eave", [a], .34, "land", tol=.17); heap(w, "The Long Eave", (114.0, -1.8, 23.4), 9, 3.2, 1.0, g, resting(w, a), True); w.place("shelter", "The Long Eave", (116, -1.75, 22), (-1, 0), (15, 3.2)); walk(w, "The Long Eave", a.path)
    p, t, y = seat(w, -152, 88, (-1, 0)); n = np.array([t[1], -t[0]]); line = [(*(p + t * a + n * u), y + v, b, h) for a, u, v, b, h in ((-1.8, .2, -.25, 3.0, 2.5), (1.2, 0, 0, 2.5, 2.2), (4.6, 1.1, .4, 3.4, 2.8), (8.6, 2.3, 1.1, 2.5, 2.2), (12.0, .9, 2.0, 1.4, 1.5))]
    a = Passage(line, "cave", 142); hollow(w, "Cold Breath", [a], .34, "land", tol=.17); walk(w, "Cold Breath", a.path); w.place("cave", "Cold Breath", (float(p[0]), y, float(p[1])), tuple(-t), (2.5, 2.2)); heap(w, "Cold Breath", (float(p[0] + t[0] * 2.2), y, float(p[1] + t[1] * 2.2)), 5, 1.1, .6, g, resting(w, a), True)
    a = Passage([(-57.6, 6.6, .75, 1.7, 1.0), (-60.0, 5.2, .9, 1.4, 1.0), (-63.4, 4.6, 1.0, 1.2, .9), (-67.2, 5.8, 1.15, 1.3, .9), (-70.5, 4.6, 1.3, .8, .8)], "cave", 143); hollow(w, "Cold Mouth", [a], .24, "land", tol=.12); w.place("spring", "Cold Mouth", (-60.0, .9, 5.2), (1, 0), (1.4, 1.0)); heap(w, "Cold Mouth", (-58.8, w.ground(-58.8, 7.6), 7.6), 6, 1.5, .5, g, resting(w, a))

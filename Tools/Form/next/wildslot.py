import math
import numpy as np
import hollow as H
import river as R
from wildkit import *

STAIR = [(87.6, -71.7, -.9, 1.9, 2.2), (90.4, -72.8, -.6, 1.4, 2.1), (94.4, -73.4, 1.4, 1.3, 2.1), (98.4, -72.6, 4.4, 1.25, 2.1), (101.8, -70.2, 7.4, 1.3, 2.1), (102.8, -66.4, 9.6, 2.4, 2.6), (104.4, -63.2, 11.6, 1.35, 2.1), (107.4, -65.4, 13.8, 1.3, 2.15), (107.0, -69.2, 15.9, 1.3, 2.1), (104.6, -71.3, 17.3, 1.35, 2.05), (102.0, -71.7, 18.1, 1.5, 2.05), (100.5, -71.5, 18.45, 1.7, 2.3), (99.3, -70.7, 18.95, 1.7, 2.4), (98.9, -69.4, 19.6, 1.6, 2.4)]

def stair(w):
    a = Passage(STAIR, "cave", 101); g = w.rng("stair"); q = a.path; steps = treads(q, 7.0, q.s[-1] - 2.0, g, sink=.9, rise=(.15, .32), wild=.9); hollow(w, "Dripping Stair", [a], .25, "land", None, steps, .13); walk(w, "Dripping Stair", q); w.place("cave", "Dripping Stair", (101.0, 18.3, -71.6), (-1, 0), (1.6, 2.1))

def cone(apex, slope, reach, base, seed, floor, turns=22):
    r = np.linspace(0, reach, 13)[1:]; a = np.linspace(0, 2 * np.pi, turns, endpoint=False); X, Z = apex[0] + np.outer(r, np.cos(a)), apex[2] + np.outer(r, np.sin(a)); d = np.repeat(r[:, None], turns, 1); q = np.stack([X.ravel(), np.zeros(X.size), Z.ravel()], 1); lump = .3 * H.noise(q, 2.2, seed) + .12 * H.noise(q, .9, seed + 1); y = np.maximum(apex[1] - slope * d.ravel() * (1 + .12 * H.noise(q / d.ravel()[:, None], .8, seed + 2)) + lump, base + .4); top = np.c_[X.ravel(), y, Z.ravel()]; low = np.c_[X[-1], np.full(turns, base), Z[-1]]; p = np.r_[top, low, [[apex[0], apex[1], apex[2]], [apex[0], base, apex[2]]]]; n = len(top); k = np.arange(turns); m = (k + 1) % turns; f = [np.c_[np.full(turns, n + turns), m, k], np.c_[np.full(turns, n + turns + 1), n + k, n + m]]
    rows = np.r_[np.arange(len(r)) * turns]
    for g, h in zip(rows, rows[1:]): f += [np.c_[g + k, g + m, h + m], np.c_[g + k, h + m, h + k]]
    f += [np.c_[rows[-1] + k, rows[-1] + m, n + m], np.c_[rows[-1] + k, n + m, n + k]]; f = np.concatenate(f).astype(np.uint64); m = H.Manifold(H.Mesh64(p, f)); m = m if m.volume() > 0 else H.Manifold(H.Mesh64(p, f[:, ::-1].copy())); return m, lambda x, z, y: max(apex[1] - slope * math.hypot(x - apex[0], z - apex[2]), floor)

def lockstone(w):
    top = lambda x, z: w.ground(x, z); pts = [(113.4, -8.4, -1.7, 2.4), (117.4, -7.8, -1.0, 1.7), (121.4, -9.6, .2, 1.45), (125.2, -8.6, 1.4, 1.35), (128.6, -11.4, 2.6, 1.4), (131.6, -12.8, 3.6, 1.7), (134, -13.6, 4.0, 2.6)]; a = Passage([(x, z, y, b, max(4, top(x, z) + 3.5 - y)) for x, z, y, b in pts], "slot", 111); well = Shaft((136.6, -13.8), 3.9, max(top(136 + i, -14 + j) for i in (-6, 0, 6) for j in (-6, 0, 6)) + 2, (4.4, 3.8), 112, 2.6); g = w.rng("lockstone")
    pile = [(138.4, -15.8, 8.4, 2.2, 7), (140.4, -17.8, 15.0, 1.5, 6), (142.0, -20.2, 23.5, 1.5, 7), (144.2, -23.2, 31.5, 1.6, 9), (146.8, -27.4, top(146.8, -27.4) - .4, 2.2, 6)]; climb = Passage(pile, "stairslot", 113, False); hollow(w, "Lockstone Slot", [a, climb], .42, "land", tol=.3); hollow(w, "Rooks Well", [well], .6, "land", tol=.32)
    talus, top_of = cone((140.9, 11.0, -18.0), .86, 10.0, 1.6, 114, 3.8); w.add(talus, "coarse_scree", "place/Rooks' Well"); heap(w, "Rooks' Well", (137.2, 6.2, -14.0), 18, 3.4, 1.05, g, top_of, kind="broken"); fold(w, g); x, z = 126.6, -9.6; w.add(H.boulder(g, (x, 6.4, z), (2.9, 1.9, 2.3), .5), "broken", "place/Lockstone"); walk(w, "Lockstone Slot", a.path); w.way("Rooks Well climb", [(x, y, z, b, 3) for x, z, y, b, _ in pile]); w.place("slot", "Lockstone Slot", (116.4, -1.2, -8), (-1, 0), (1.8, 14)); w.place("well", "Rooks' Well", (136.6, 3.9, -13.8), (0, 0), (13, 26))

def fold(w, g, at=(136.6, -13.8), r=(6.3, 5.6), gap=(-1.18, -.6)):
    a = -1.95
    while a < 1.75:
        step = g.uniform(.42, .66); mid = a + step / 2 / 6; a += step / 6
        if gap[0] < mid < gap[1]: continue
        x, z = at[0] + r[0] * math.cos(mid), at[1] + r[1] * math.sin(mid); y = float(w.ground(x, z)); high = .9 * np.clip(1.1 + .55 * math.sin(5 * mid + .6) + g.normal(0, .12), .3, 1.05); level = -.15
        while level < high - .1: tall = g.uniform(.2, .32); w.add(H.stone(g, (x + g.normal(0, .03), y + level, z + g.normal(0, .03)), (step + .12, tall + .05, g.uniform(.42, .58) - .12 * level), math.pi / 2 - mid + g.normal(0, .1), .16, 0, .04), "rubble", "place/Rooks' Well wall"); level += tall
        if high < .55: u = mid + g.normal(0, .03); q = g.uniform(1.12, 1.25); X, Z = at[0] + r[0] * q * math.cos(u), at[1] + r[1] * q * math.sin(u); w.add(H.stone(g, (X, float(w.ground(X, Z)), Z), g.uniform(.3, .5), None, .2, .1), "rubble", "place/Rooks' Well wall")
    w.place("wall", "Rooks' Well wall", (at[0] + r[0], float(w.ground(at[0] + r[0], at[1])), at[1]), (-1, 0), (12, .9)); w.place("rooks", "Rooks' Well", (at[0], float(w.ground(at[0] + r[0], at[1])), at[1]), (0, 0), (12, 12))

def squint(w):
    top = lambda x, z: w.ground(x, z); pts = [(-90.4, 6.5, top(-90.4, 6.5) - .1, 1.9), (-92.6, 1.4, 9.6, 1.5), (-95.2, -4.2, 11.0, 1.35), (-96.6, -9.4, 12.2, 2.2), (-98.6, -14.6, 13.4, 1.4), (-98.0, -21.0, 14.9, 1.4), (-96.4, -26.4, 16.2, 1.5), (-96.0, -30.6, top(-96, -30.6) - .1, 2.0)]; a = Passage([(x, z, y, b, max(3.2, top(x, z) + 2.6 - y)) for x, z, y, b in pts], "slot", 121); hollow(w, "The Squint", [a], .32, "land", tol=.17); walk(w, "The Squint", a.path); w.place("slot", "The Squint", (-96.6, 12.2, -9.4), (0, 1), (1.3, 5))

def chimneys(w):
    top = lambda x, z: w.ground(x, z); pts = [(-130.6, 38.9, 16.5, 1.7), (-133.0, 37.5, 18.2, 1.35), (-136.0, 35.9, 21.0, 1.3), (-139.2, 34.3, 24.4, 2.1), (-142.2, 32.8, 27.4, 1.3), (-145.6, 31.2, 31.4, 1.35), (-147.8, 30.4, top(-147.8, 30.4) - .5, 1.7), (-149.2, 30.6, top(-149.2, 30.6) + .1, 2.2)]; a = Passage([(x, z, y, b, max(3, top(x, z) + 2.4 - y)) for x, z, y, b in pts], "slot", 131, True, 1.6); hollow(w, "Side Chimney", [a], .28, "land", None, treads(a.path, 1.5, a.path.s[-1] - 1, w.rng("chimney"), sink=.9, rise=(.2, .46), wild=1.0), .13); walk(w, "Side Chimney", a.path); w.place("chimney", "Side Chimney", (-133.0, 18.2, 37.5), (.88, .47), (1.3, 4))
    pts = [(63.8, -58.7, top(63.8, -58.7) + .1, 1.2), (62.2, -59.1, top(63, -59) + .5, .95), (60.6, -59.5, top(63, -59) + 3.6, .85), (59.6, -59.8, top(59.6, -59.8) - .2, .9)]; a = Passage([(x, z, y, b, max(3, top(x, z) + 1.8 - y)) for x, z, y, b in pts], "slot", 132, True, 1.4); hollow(w, "Thieves' Chimney", [a], .28, "land", tol=.14); w.way("Thieves Chimney", [tuple(q[:5]) for q in a.path.p[::6]]); w.place("chimney", "Thieves' Chimney", (62.2, top(63, -59) + .5, -59.1), (1, 0), (.9, 6))

def cracks(w):
    A, B = np.array([.53, -.848]), np.array([.848, .53])
    for k, (x, z, L, d, wide, deep) in enumerate(((106.8, -50.7, 13, A, .75, 5.6), (109.2, -48.3, 9, A, .5, 4.2), (107.6, -45.9, 7, B, .45, 3.6), (111.6, -47.9, 6, A, .35, 3.0), (103.9, -49.4, 5, A, .5, 3.8))): crack(w, "The Gapes" if k == 0 else f"The Gapes {k + 1}", (np.array([x, z]) - d * L / 2, np.array([x, z]) + d * L / 2), wide, deep, k)
    crack(w, "Crowbar Crack", (np.array([-138.6, -60.6]), np.array([-132.4, -70.6])), 1.0, 5.0); slabs(w, "Crowbar Crack", (-136.95, -63.26), (-.435, -.9))

def slabs(w, name, at, along, long=2.7, thick=.27):
    g = w.rng("slabs " + name); d = np.array(along) / np.hypot(*along); n = np.array([d[1], -d[0]]); at = np.array(at)
    for off, wide, share in ((.28, 1.6, 1.0), (-.86, .76, .88)):
        c = at + n * off + d * g.uniform(-.12, .12); L, b = long / 2 * share, wide / 2; seat = lambda s: float(np.median([w.ground(*(c + d * s * e + n * u)) for e in (L - .35, L - .1, L + .05) for u in (-.4, 0, .4)])); lo, hi = seat(-1), seat(1); p = []
        for u, v in ((-1, -.72), (-.93, -1), (-.2, -1.03), (.55, -.98), (1.02, -.8), (.97, .6), (.86, 1), (.1, 1.02), (-.7, .97), (-1.03, .55)):
            u, v = u + g.uniform(-.03, .03), v + g.uniform(-.03, .01); y = lo + (hi - lo) * (u + 1) / 2
            for drop, inset in ((.05, .95), (-.01, 1.0), (.05 - thick, .97)): q = c + d * u * L * inset + n * v * b * inset; p.append((q[0], y + drop + g.uniform(-.008, .008), q[1]))
        w.add(H.Manifold.hull_points(np.array(p)), dict(side="broken", top="slab", bottom="broken"), "place/" + name)

def slip(w):
    g = w.rng("slip")
    for _ in range(46): u, v = g.uniform(6, 41), g.normal(0, 7); x, z = 141 - u * .994, 75.5 - u * .112 + v; s = float(np.clip(g.lognormal(-.1, .5), .4, 3.0)) * (1.15 if u > 26 else .85); w.add((H.boulder if s > 1.5 else H.stone)(g, (x, w.ground(x, z) - .1, z), s, sink=s * .25), "broken" if s > 1.5 else "boulders", "place/The Slip")

def tumble(w):
    import plan
    q = np.array(plan.RAVINE, float); g = w.rng("tumble")
    for k, (x, z, L) in enumerate(getattr(R, "BREAKS", [])):
        i = int(np.argmin(np.hypot(q[:, 0] - x, q[:, 1] - z))); a, b = q[max(i - 1, 0), :2], q[min(i + 1, len(q) - 1), :2]; t = (b - a) / np.hypot(*(b - a)); n = np.array([t[1], -t[0]]); reach = np.arange(1, 9.1, .5); low = float(w.ground(x, z)); rise = {e: np.array([w.ground(x + e * n[0] * r, z + e * n[1] * r) for r in reach]) - low for e in (-1, 1)}; e = max(rise, key=lambda e: rise[e][-5:].mean()); far = float(reach[int(np.argmax(rise[e] > 3.2))]) if (rise[e] > 3.2).any() else 7.5; at = np.array([x, z]) + e * n * (far + .2); scar = Scar((at[0], low + 1.3, at[1]), t, e * n, (2.1 + .12 * L, 4.0 + .5 * (k % 2), 1.5), 340 + k); hollow(w, f"Scar {k + 1}", [scar], .4, "land", tol=.16)
        for j in range(int(2.6 * L)):
            u, v = g.uniform(-L / 2, L / 2), g.triangular(-3.2, e * 1.2, 3.2); s = float(np.clip(g.lognormal(-.25, .5), .4, 2.1)); X, Z = np.array([x, z]) + t * u + n * v
            if w.ground(X, Z) > low + 1.5 + .05 * L: continue
            w.add(H.stone(g, (X, float(min(w.ground(X + d * .3 * s, Z + c * .3 * s) for d, c in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)))), Z), (s, s * g.uniform(.5, .8), s * g.uniform(.6, .95)), None, .22, .3 * .6 * s, .2), "boulders", "place/ravine blocks")
        w.place("blocks", f"Ravine blocks {k + 1}", (x, low, z), tuple(t), (L, 1.4))

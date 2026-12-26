import json, math, os, sys
import numpy as np

MAIN = [
    (174.6, -209.4, 81.4, .7, "b"), (168, -208.6, 80.9, .6, "b"), (162.4, -205.4, 79.6, .6, "c"), (159.4, -200, 77.0, .6, "c"), (156.4, -194.4, 71.2, .65, "c"), (151.4, -187.4, 63.0, .7, "c"), (147.4, -180, 53.6, .8, "c"), (141.4, -174, 46.2, .9, "c"), (136.8, -167.8, 40.2, .95, "c"),
    (133.4, -163.4, 37.4, 1.1, "F"), (131.4, -160.9, 22.8, 1.9, "c"), (127.4, -156.2, 20.7, 1.3, "c"), (122, -149.5, 19.8, 1.2, "c"), (114.5, -144.5, 18.0, 1.1, "c"), (109.5, -135, 15.4, 1.15, "b"), (100.5, -125, 12.5, 1.2, "b"), (96, -115.5, 10.3, 1.3, "b"),
    (92, -107, 8.9, 1.25, "g"), (89.6, -98, 7.0, 1.5, "b"), (86.6, -91, 6.0, 1.7, "b"), (85.6, -82, 5.2, 1.6, "g"), (88.2, -75.5, 4.75, 1.5, "g"), (87.6, -70.2, 4.35, 1.7, "F"), (87.0, -67.4, -1.45, 2.3, "g"),
    (83.0, -61.5, -1.85, 1.8, "g"), (87.0, -57.2, -2.2, 1.55, "g"), (83.6, -51, -2.6, 1.7, "g"), (87.4, -46.6, -2.95, 1.95, "g"), (84.2, -40.4, -3.3, 1.9, "g"), (85.2, -34, -3.6, 2.0, "b"), (85.6, -28.6, -3.78, 2.5, "b"),
    (90.8, -20, -4.05, 2.4, "r"), (97.8, -11, -4.35, 2.3, "r"), (99.2, -2, -4.6, 2.4, "r"), (101.6, 5, -4.76, 2.4, "r"), (103.2, 14, -4.95, 2.4, "r"), (107.4, 23.5, -5.12, 2.3, "r"), (107.8, 33, -5.26, 2.3, "r"),
    (102.6, 42, -5.4, 2.5, "r"), (99.2, 49.5, -5.5, 3.3, "r"), (97.2, 55.5, -5.58, 3.4, "r"), (92.4, 61.5, -5.68, 2.5, "r"), (89.6, 69, -5.78, 2.4, "r"), (90.4, 77, -5.88, 2.5, "r"), (86.4, 84.5, -5.97, 2.4, "r"),
    (79.8, 88.4, -6.04, 2.25, "r"), (74.2, 93.2, -6.12, 3.9, "r"), (67.8, 99.4, -6.24, 3.6, "r"), (65.4, 107.8, -6.42, 2.7, "r"), (59.4, 116.2, -6.58, 2.8, "r"), (49.4, 119.6, -6.74, 3.0, "r"), (41.4, 125.6, -6.88, 3.0, "r"),
    (38.6, 135, -7.06, 3.1, "r"), (31.4, 143.2, -7.25, 3.5, "r"), (25.6, 152.4, -7.45, 3.5, "r"), (24.6, 164, -7.75, 3.4, "r"), (29.2, 174, -8.05, 3.2, "b"), (25.4, 183, -8.5, 2.9, "b"), (20.4, 191.5, -8.9, 3.1, "b"),
    (22.6, 203, -9.2, 3.6, "r"), (32.4, 211.6, -9.45, 3.7, "r"), (42, 221.5, -9.72, 3.8, "r"), (43.6, 234, -10.0, 3.9, "r"), (36.4, 244.6, -10.3, 4.0, "r"), (31.4, 256, -10.7, 4.1, "r"), (34, 270, -11.2, 4.3, "r")]
BECK = [
    (-198, -4, 78.6, .4, "c"), (-189, -.6, 70.6, .45, "c"), (-182, 3.2, 65.8, .5, "c"), (-175, 4.4, 59.8, .5, "c"), (-168, 3.6, 52.6, .55, "c"), (-161, 4.6, 47.2, .6, "b"), (-154, 5.2, 44.5, .7, "b"), (-148.2, 8.2, 43.9, .8, "b"), (-144.4, 14, 43.3, .8, "b"), (-141.8, 19.6, 42.2, .85, "F"), (-139.8, 22.4, 29.0, 1.5, "c"), (-136.2, 27.4, 26.8, .8, "c"), (-133.2, 33, 21.6, .8, "c"), (-130.4, 39.4, 17.2, .9, "c"),
    (-126, 43.6, 15.4, .8, "g"), (-120.4, 47.0, 13.4, .72, "g"), (-118.4, 44.4, 12.4, .7, "g"), (-111.8, 48.6, 9.3, .75, "g"), (-110.2, 46.2, 8.5, .7, "g"), (-105, 49.6, 6.5, .85, "g"), (-96, 54, 4.2, 1.1, "b"), (-88, 58.6, 2.1, 1.2, "b"),
    (-80, 61.6, 0.4, 1.3, "b"), (-73.6, 66.8, -0.95, 1.3, "b"), (-69.4, 72.6, -1.6, 1.35, "b"), (-66.2, 78, -2.0, 1.2, "r"), (-67.2, 86, -2.4, 1.5, "r"), (-60.8, 91.6, -2.75, 1.5, "r"), (-57.2, 99.4, -3.05, 1.5, "r"), (-48, 102.4, -3.35, 1.6, "r"),
    (-43.2, 111, -3.7, 1.6, "r"), (-33.6, 114.4, -4.05, 1.65, "r"), (-25.4, 119.6, -4.45, 1.7, "r"), (-17, 122.8, -4.85, 1.75, "r"), (-10.4, 129.4, -5.35, 1.8, "r"), (0, 131, -5.8, 1.8, "r"), (8.4, 136.8, -6.15, 1.9, "r"), (17.4, 136.6, -6.5, 2.0, "r"), (25, 140.8, -6.92, 2.2, "r"), (31.4, 143.2, -7.25, 2.4, "r")]
BURN = [
    (-100, -200.5, 57.6, .4, "c"), (-93, -196, 52.4, .45, "c"), (-86, -191.4, 48.6, .5, "b"), (-79, -186, 46.4, .55, "b"), (-73, -183, 42.6, .55, "c"), (-68.6, -182.8, 37.6, .6, "F"), (-66.4, -182.4, 30.6, 1.1, "c"), (-60.4, -181, 28.6, .7, "c"), (-53.6, -178.2, 25.6, .7, "g"), (-50, -182.4, 23.6, .65, "g"), (-45.6, -179.6, 21.4, .65, "g"),
    (-41.4, -185, 18.2, .7, "g"), (-37.6, -183, 16.4, .75, "g"), (-32, -186.6, 13.6, .95, "b"), (-25, -194, 11.4, 1.1, "b"), (-22.4, -205, 9.2, 1.3, "b"), (-26, -216, 7.7, 1.5, "r"), (-33, -226, 6.5, 1.6, "r"), (-31.4, -238, 5.2, 1.7, "r"),
    (-36.4, -250, 4.0, 1.8, "r"), (-32, -264, 2.7, 1.9, "r"), (-25, -277, 1.4, 2.0, "r"), (-27, -291, 0.1, 2.1, "r"), (-20.4, -303, -1.0, 2.2, "r"), (-20, -312, -2.0, 2.3, "r")]
THREAD = [
    (190, -82, 82.4, .4, "b"), (181, -77.4, 80.6, .4, "b"), (173.4, -75.2, 78.8, .4, "F"), (170.4, -74.6, 65.4, .8, "c"), (164.4, -73.6, 62.6, .45, "c"), (158.6, -73, 58.0, .45, "c"), (149, -76, 50, .4, "c"), (138, -81.6, 40.5, .4, "c"), (127, -88, 30.6, .45, "c"), (121.4, -91.2, 25.4, .45, "c"), (115.4, -94.6, 21.6, .45, "c"), (104.6, -99.6, 14, .5, "c"), (96.4, -101, 9.4, .5, "b"), (90.6, -101.4, 7.75, .6, "b")]
RILL = [(-57, 6.4, .9, .5, "b"), (-56.4, 13, .36, .3, "r"), (-59.2, 22.6, .2, .28, "r"), (-57.4, 32, .04, .3, "r"), (-60.2, 41, -.12, .3, "r"), (-56.6, 50, -.36, .32, "r"), (-53.4, 59.6, -.6, .32, "r"), (-55, 68, -.82, .35, "r"), (-51.4, 74.4, -1.0, .4, "r"), (-46, 82, -1.12, .5, "r"), (-46.8, 92.4, -1.5, .4, "r"), (-50.4, 98.4, -2.4, .4, "b"), (-50.6, 101.6, -3.2, .5, "b")]
SHOULDER = [(-97, -70, 21.0, .3, "b"), (-90, -76.4, 20.4, .25, "b"), (-92.3, -84, 20.25, .25, "r"), (-92.8, -91, 20.0, .25, "r"), (-89, -96.2, 19.7, .25, "r"), (-83, -98.6, 19.3, .25, "r"), (-75.4, -103.5, 18.4, .28, "b"), (-69.4, -108.4, 17.4, .3, "b"), (-66, -111, 15.6, .5, "c")]
PLANNED = os.path.join(os.environ.get("FORM_ROOT", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Build/Form")), "land")
def planned_line(path):
    if not os.path.exists(path): return None
    rows = [r.split() for r in open(path) if r.strip() and r.strip()[0] in "-0123456789"]
    return [(float(r[0]), float(r[1]), float(r[2]), float(r[3]), r[4] if len(r) > 4 else "b") for r in rows]

TAKEOFF = dict(name="Take-off", stream="shoulder", at=(-90.0, -75.5), dry=.08, storm=.4, before=(.11, .46), after=(.03, .06), pool=(-98.6, -85.0), outlet=(-95.9, -83.4))
_line = planned_line(PLANNED + "/shoulder.txt"); SPRING = _line is not None; SHOULDER = _line or SHOULDER
LINES = dict(vesper=MAIN, beck=BECK, burn=BURN, thread=THREAD, rill=RILL, shoulder=SHOULDER)
def planned_fall(path):
    if not os.path.exists(path): return None
    r = next(q.split() for q in open(path) if q.startswith("swallow ")); return [float(v) for v in r[1:]]
SWALLOW = planned_line(PLANNED + "/swallow.txt") if SPRING else None; FALL = planned_fall(PLANNED + "/swallow-fall.txt") if SWALLOW else None; FORK = SWALLOW is not None; POOL = 21.57
if FORK: SWALLOW[0] = SWALLOW[0][:2] + (21.44, .45, "b"); LINES["swallow"] = SWALLOW; TAKEOFF.update(name="Pool outlet", at=(-95.3, -82.4), storm=.364, after=(.03, .096))
JOINS = dict(beck="vesper", thread="vesper", rill="beck")
FLOW = dict(vesper=[(0, .16), (88, .3), (158, .6), (198, 1.0), (268, 1.4), (308, 1.7), (448, 1.9), (458, 2.5)], beck=[(0, .25), (90, .45), (200, .6)], burn=[(0, .25), (60, .4), (170, .7)], thread=[(0, .03)], rill=[(0, .015)], shoulder=[(0, .006)])
if SPRING: _k = int(np.argmin([math.hypot(q[0] - TAKEOFF["at"][0], q[1] - TAKEOFF["at"][1]) for q in SHOULDER])); _s = sum(math.dist(a[:2], b[:2]) for a, b in zip(SHOULDER[:_k], SHOULDER[1:_k + 1])); FLOW.update(shoulder=[(0, TAKEOFF["before"][0]), (_s, TAKEOFF["before"][0]), (_s + .5, TAKEOFF["dry"] if FORK else TAKEOFF["after"][0])], rill=[(0, .04)])
if FORK: FLOW["swallow"] = [(0, TAKEOFF["after"][0])]
OXBOW = [(29, 216, 0, 1.3), (18.6, 214.4, 0, 2.1), (10.4, 220.6, 0, 2.6), (8.2, 230.4, 0, 2.7), (13.6, 238.8, 0, 2.3), (25, 241.6, 0, 1.2)]
BENCH = dict(vesper=[(92, -107, 7, 1.6, 9, 9), (86, -50, 24, 5.6, 13, 21)], beck=[(-114, 47, 13, 7.2, 13, 26)], burn=[(-46, -181, 11, 6.6, 12, 14)])
WEIRS = [("vesper", 101.0, 2.6, .55)]
SOLID = [("vesper", (139.4, -171.4), (123.4, -150.9), .3, "lantern"), ("beck", (-145.1, 12.7), (-129.5, 40.5), .3, "westfall"), ("beck", (-129.5, 40.5), (-94.3, 54.9), .27, "cleave"), ("burn", (-73.3, -183.1), (-56.0, -178.8), .3, "burnfall"), ("burn", (-56.0, -178.8), (-31.8, -186.7), .27, "pinch"), ("thread", (177.3, -76.2), (165.5, -73.8), .3, "thread"), ("vesper", (100.1, -124.4), (86.2, -89.2), .3, "upper"), ("vesper", (86.2, -89.2), (85.6, -28.6), .25, "gorge"), ("vesper", (85.6, -28.6), (106.1, 20.1), .28, "bar"), ("vesper", (106.1, 20.1), (81.0, 87.7), .3, "meadow"), ("vesper", (81.0, 87.7), (24.4, 157.9), .3, "camp")]
ISLAND = (72.0, 95.4)

def plan_lines(): return [[tuple(p[:4]) for p in LINES[k]] for k in ("vesper", "beck", "burn")]

def smooth(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def wobble(s, size, seed):
    r = np.random.default_rng(seed).standard_normal(4096); u = np.asarray(s) / size + 7.3; i = np.floor(u).astype(int); f = u - i; f = f * f * (3 - 2 * f)
    return r[i % 4096] * (1 - f) + r[(i + 1) % 4096] * f

def spline(points, gap=0.25):
    p = np.array([q[:2] for q in points], float); p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]]); out, mark = [], []
    for k in range(1, len(p) - 2):
        a, b, c, d = p[k - 1:k + 3]; n = max(2, int(np.hypot(*(c - b)) / 0.05)); t = np.linspace(0, 1, n, endpoint=False)[:, None]
        t0, t1 = 0.0, np.hypot(*(b - a)) ** .5; t2 = t1 + np.hypot(*(c - b)) ** .5; t3 = t2 + np.hypot(*(d - c)) ** .5; u = t1 + (t2 - t1) * t
        A = (a * (t1 - u) + b * (u - t0)) / (t1 - t0); B = (b * (t2 - u) + c * (u - t1)) / (t2 - t1); C = (c * (t3 - u) + d * (u - t2)) / (t3 - t2)
        D = (A * (t2 - u) + B * (u - t0)) / (t2 - t0); E = (B * (t3 - u) + C * (u - t1)) / (t3 - t1); mark.append(sum(map(len, out))); out.append((D * (t2 - u) + E * (u - t1)) / (t2 - t1))
    mark.append(sum(map(len, out))); q = np.vstack(out + [p[-2:-1]]); s = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]
    grid = np.linspace(0, s[-1], int(s[-1] / gap) + 1); return grid, np.c_[np.interp(grid, s, q[:, 0]), np.interp(grid, s, q[:, 1])], s[np.minimum(mark, len(s) - 1)]

PINCH = (43.0, 81.0)

class Stream:
    def __init__(self, name):
        pts = LINES[name]; self.name = name; s, xz, at = spline(pts); self.s, self.x, self.z = s, xz[:, 0], xz[:, 1]; n = len(s); g = np.random.default_rng(len(pts) * 7919 + sum(map(ord, name)))
        t = np.gradient(xz, axis=0); t /= np.hypot(*t.T)[:, None] + 1e-9; self.tx, self.tz = t[:, 0], t[:, 1]; self.lx, self.lz = t[:, 1], -t[:, 0]
        turn = np.arctan2(self.tx, self.tz); turn = np.unwrap(turn); k = np.gradient(turn, s); m = 13; k = np.convolve(np.pad(k, m, mode="edge"), np.hanning(2 * m + 1) / m, "valid"); self.bend = k
        bed, w = np.array([p[2] for p in pts], float), np.array([p[3] for p in pts], float); kind = [p[4] for p in pts]; mean = np.interp(s, at, bed); self.at = at
        self.rock = np.interp(s, at, [1.0 if q in "cgF" else .45 if q == "b" else 0.0 for q in kind]); self.slot = np.interp(s, at, [1.0 if q in "gF" else 0.0 for q in kind]); self.gravel = np.interp(s, at, [1.0 if q == "r" else 0.0 for q in kind])
        falls = [(at[i], at[i + 1], bed[i], bed[i + 1]) for i, q in enumerate(kind) if q == "F"]; width = np.interp(s, at, w)
        self.falls = []; lips = [(0.0, mean[0], "start", 0.0)]; pos = 0.0; B = lambda v: float(np.interp(v, s, mean)); marks = sorted([(f[0], "fall", f) for f in falls] + [(float(s[np.argmin((self.x - x) ** 2 + (self.z - z) ** 2)]), "weir", h) for q, x, z, h in WEIRS if q == name])
        while pos < s[-1] - 0.5:
            ahead = next((m for m in marks if m[0] > pos + 0.05), None); half = float(np.interp(pos, s, width)); far = min(pos + 6, ahead[0] if ahead else s[-1], s[-1]); grade = max(0.004, (B(pos) - B(far)) / max(far - pos, .5)); full = 2 * half
            if name == "burn" and PINCH[0] < pos < PINCH[1] and grade > .2: gap = float(np.clip((.4 + .07 * np.sin(pos * 2.3)) / grade, .8, 1.6))
            elif grade > .28: h = g.uniform(.45, 1.35) * (1.35 if grade > .6 else 1) * min(1, .5 + half); gap = max(h / grade, .9)
            elif grade > .055: gap = full * g.uniform(.75, 1.9) + .8
            elif grade > .028: gap = full * g.uniform(1.8, 3.4)
            else: gap = full * g.uniform(4.2, 7.6)
            nxt = pos + gap
            if ahead and nxt > ahead[0] - .35 * gap:
                nxt = ahead[0]
                if ahead[1] == "fall": lips.append((nxt, ahead[2][2], "fall", ahead[2][1] - nxt)); pos = ahead[2][1]; continue
                lips.append((nxt, B(nxt) + ahead[2], "weir", 0.0)); pos = nxt; continue
            if nxt > s[-1] - .4 * gap: break
            lips.append((nxt, B(nxt), "step" if grade > .028 else "riffle", grade)); pos = nxt
        end = (s[-1], mean[-1], "end", 0.0); lips.append(end); surface, depth, run = np.zeros(n), np.zeros(n), np.zeros(n); self.lips = lips; self.steps = []
        over = lambda q, half: {"fall": .16, "step": .13, "weir": .15, "riffle": .27, "start": .15, "end": .3}[q] * min(1.25, .45 + .33 * half)
        crest = [b + over(q, float(np.interp(p, s, width))) for p, b, q, _ in lips]
        for i in range(len(crest) - 2, -1, -1): crest[i] = max(crest[i], crest[i + 1] + .012)
        for i in range(len(lips) - 1):
            a, b = lips[i], lips[i + 1]; m = (s >= a[0]) & (s <= b[0]); d, L = s[m] - a[0], b[0] - a[0]; drop = crest[i] - crest[i + 1]; half = float(np.interp(a[0], s, width)); lean = .06 * drop
            if a[2] == "fall": q0 = float(np.interp(a[0], [k for k, _ in FLOW[name]], [k for _, k in FLOW[name]])); reach = max(1.25, 1.15 * (9.81 * q0 / (2 * half)) ** (1 / 3)) * (2 * drop / 9.81) ** .5; deep = min(2.3, .55 + .2 * drop) * min(1, .55 + .3 * half); peak = min(.6 * L, reach + .3 + .1 * drop ** .5)
            elif a[2] in ("riffle", "start") and b[2] in ("riffle", "end", "step", "weir") and drop / max(L, .1) < .05: reach = min(.45 * L, 5.0 * half * g.uniform(.8, 1.3)); deep = min(1.15, (.34 + .17 * half) * g.uniform(.8, 1.25)); peak = .62 * L; lean = .12 * drop
            else: reach = min(.4 * L, .22 + .3 * drop); deep = min(1.0, .2 + .62 * drop) * min(1, .5 + .4 * half); peak = min(.4 * L, reach + .35 + .3 * drop)
            t = np.clip(d / max(reach, .05), 0, 1); f = t * t * (3 - 2 * t) if a[2] not in ("fall", "weir") else np.clip(t, 0, 1) ** (2.0 if a[2] == "fall" else 1.6)
            surface[m] = crest[i] - (drop - lean) * f - lean * np.clip((d - reach) / max(L - reach, .1), 0, 1)
            d0, d1 = over(a[2], half), over(b[2], float(np.interp(b[0], s, width))); up, down = np.clip(d / max(peak, .1), 0, 1), np.clip((d - peak) / max(L - peak, .1), 0, 1)
            depth[m] = np.where(d < peak, d0 + (deep - d0) * up ** (.8 if a[2] == "fall" else 1.4), deep + (d1 - deep) * (down ** 1.35)); run[m] = deep
            if a[2] == "fall": self.falls.append(dict(lip=a[0], foot=a[0] + reach, top=crest[i], bottom=crest[i + 1] + lean, half=half, pool=deep, length=L))
            elif drop > .16: self.steps.append((a[0], drop))
        if name in JOINS:
            other = stream(JOINS[name]); j = other.nearest(self.x[-1], self.z[-1]); meet = float(other.surface[j]); surface = np.where(surface < meet, meet, surface); m = s > s[-1] - 2.5; surface[m] = np.minimum(surface[m], meet + (surface[m][0] - meet) * np.clip((s[-1] - .6 - s[m]) / 1.9, 0, 1))
        if FORK and name in ("shoulder", "swallow"):
            a, b = (self.nearest(-99.6, -85.3), self.nearest(*TAKEOFF["at"])) if name == "shoulder" else (0, 3); bed = surface - depth; k = np.arange(n); surface = np.where(k < a, np.maximum(surface, POOL + .01), np.where(k <= b, POOL, np.minimum(surface, POOL - .02))); depth = np.where(k > b, depth, np.maximum(surface - bed, .1))
        self.surface = np.minimum.accumulate(surface); self.level = self.surface.copy()
        for f in self.falls: self.level[(s > f['lip'] + .05) & (s < f['foot'])] = self.surface[min(int(f['foot'] / .25) + 1, n - 1)]
        kernel = np.hanning(45); kernel /= kernel.sum(); self.calm = np.convolve(np.pad(self.level, 22, mode='edge'), kernel, 'valid'); self.depth = np.maximum(depth, .06); shallow = np.clip(1.25 - self.depth / np.maximum(run, .12), 0, 1)
        self.w = width * (1 + .13 * wobble(s, 5.5, g.integers(1 << 30)) + .06 * wobble(s, 1.7, g.integers(1 << 30))) * (1 + .16 * shallow * self.gravel)
        for f in self.falls: d = s - f["foot"]; self.w = np.where((d > 0) & (d < 5.5), self.w * (1 + .28 * np.sin(np.clip(d / 5.5, 0, 1) * np.pi)), self.w)
        self.shelf = np.zeros(n, int)
        for f in self.falls:
            ahead = (s > f['lip']) & (s < f['lip'] + .8); self.shelf[ahead] = np.ceil((s[ahead] - f['lip']) / .25)
        limit = .82 / np.maximum(np.abs(k), 1e-6); self.w = np.minimum(self.w, np.maximum(limit, .55 * width)); swing = 9 * width; near = np.clip(k * width * 3.2, -1, 1); self.lean = np.clip(near + .28 * wobble(s, 6.0, g.integers(1 << 30)) * (1 - np.abs(near)), -.85, .85)
        self.bank = np.where(self.gravel > .5, .62 + .22 * wobble(s, 14, g.integers(1 << 30)), .8); self.bank = np.clip(self.bank, .38, 1.15); self.flood = np.clip(6.5 + 3.2 * wobble(s, 21, g.integers(1 << 30)), 2.2, 14) * np.clip(width / 2, .25, 1.35)
        self.solid = np.zeros(n); near = [(self.nearest(*a), self.nearest(*b)) for m, a, b, _, _ in SOLID if m == name]
        for a, b in near: self.solid[a:b + 1] = 1
        self.solid = np.minimum.reduce([np.interp(np.arange(n) + k, np.arange(n), self.solid) for k in range(-9, 10, 3)]); self.solid = np.convolve(np.pad(self.solid, 4, mode="edge"), np.hanning(11)[1:-1] / 5, "valid") * smooth(.6, .9, self.rock)
        q = FLOW[name]; self.flow = np.interp(s, [a for a, _ in q], [b for _, b in q])
    def nearest(self, x, z): return int(np.argmin((self.x - x) ** 2 + (self.z - z) ** 2))
    def section(self, u, i):
        peak = -.55 * self.lean[i]; outer = np.where((u - peak) * -self.lean[i] > 0, 3.4, 1.35); t = np.where(u > peak, (u - peak) / (1 - peak), (peak - u) / (1 + peak)); return self.depth[i] * (1 - np.clip(t, 0, 1) ** outer)

_cache = {}
def stream(name):
    if name not in _cache: _cache[name] = Dug() if name == "ditch" else Stream(name)
    return _cache[name]


def benches(land, K):
    for name, rows in BENCH.items():
        st = stream(name)
        for x, z, half, up, left, right in rows:
            c = st.s[st.nearest(x, z)]; a, b = int(max(0, c - half) / .25), min(int((c + half) / .25), len(st.s) - 1); p0, p1 = np.array([st.x[a], st.z[a]]), np.array([st.x[b], st.z[b]]); L = float(np.hypot(*(p1 - p0))); t = (p1 - p0) / L; n = np.array([t[1], -t[0]]); dx, dz = land.X - p0[0], land.Z - p0[1]; u, v = dx * t[0] + dz * t[1], dx * n[0] + dz * n[1]
            along = (st.x[a:b + 1] - p0[0]) * t[0] + (st.z[a:b + 1] - p0[1]) * t[1]; o = np.argsort(along); level = np.interp(np.linspace(0, L, 25), along[o], st.level[a:b + 1][o]); ends = np.polyfit(np.linspace(0, L, 25), level, 1); fall = [f for f in st.falls if st.s[a] < f["lip"] < st.s[b]]
            if fall: f = fall[0]; at = float(np.interp(f["lip"], st.s, (st.x - p0[0]) * t[0] + (st.z - p0[1]) * t[1])); low = np.polyfit(np.linspace(0, L, 25)[np.linspace(0, L, 25) > at + 3], level[np.linspace(0, L, 25) > at + 3], 1); line = np.polyval(low, u); line = line + (f["top"] + 1.6 - up - line) * (1 - smooth(at + 7, at + 19, u + 1.5 * land.big))
            else: line = np.polyval(ends, u)
            width = np.where(v > 0, left, right) + 3.0 * land.big; end = np.maximum(np.maximum(-u, u - L), 0) + 1.2 * land.big; side = np.maximum(np.abs(v) - width, 0); top = line + up + 1.5 * land.big + .4 * land.small - .1 * np.abs(v) - 1.7 * side - 1.9 * np.maximum(end, 0); m = (end < 9) & (side < 9) & (top > land.h); land.hard = np.where(m, np.maximum(land.hard, .9), land.hard); land.h = np.where(m, top, land.h)

def first(E, met, bins, count):
    limit = np.full(count, 60.0); np.minimum.at(limit, bins[met], E[met])
    for k in (0, 1): q = limit[k::2]; q = np.minimum(q, np.minimum(np.r_[q[1:], q[-1]], np.r_[q[0], q[:-1]]) + 1.5); limit[k::2] = np.convolve(np.pad(q, 8, mode="edge"), np.hanning(19)[1:-1] / np.hanning(19).sum(), "valid")
    return limit[bins]

def soft_max(a, b, k): return -soft_min(-a, -b, k)

def soft_min(a, b, k): t = np.clip(.5 + .5 * (b - a) / k, 0, 1); return b * (1 - t) + a * t - k * t * (1 - t)

def carve(land, st, K, reach=34):
    from scipy.spatial import cKDTree
    X, Z = land.X, land.Z; box = (X > st.x.min() - reach) & (X < st.x.max() + reach) & (Z > st.z.min() - reach) & (Z < st.z.max() + reach)
    d, i = cKDTree(np.c_[st.x, st.z]).query(np.c_[X[box], Z[box]], distance_upper_bound=reach, workers=4); ok = np.isfinite(d); idx = np.flatnonzero(box.ravel())[ok]; i = i[ok]; x, z = X.ravel()[idx], Z.ravel()[idx]
    if not len(idx): return
    along = (x - st.x[i]) * st.tx[i] + (z - st.z[i]) * st.tz[i]; off = (x - st.x[i]) * st.lx[i] + (z - st.z[i]) * st.lz[i]; past = np.abs(along) > 1.2; far = np.maximum(np.abs(along) - 1.2, 0); low_i = np.maximum(i - st.shelf[i], 0)
    take = st.solid[i]; w = np.maximum(st.w[i] * (1 - .26 * st.slot[i]) - take * np.minimum(.5, .24 * st.w[i]), .45); S = st.level[low_i]; E0 = np.maximum(np.abs(off) - w, far); E = np.maximum(E0, 0); u = np.clip(off / w, -1, 1); inside = (E0 <= 0) & ~past; lean, rock, slot, gravel = st.lean[i], st.rock[i], st.slot[i], st.gravel[i]; side = np.where(off > 0, 1.0, -1.0); inner, outer = np.clip(side * lean, 0, 1), np.clip(-side * lean, 0, 1)
    n1, n2 = land.big.ravel()[idx], land.small.ravel()[idx]; bank = st.bank[i] * (1 + .25 * n1); tilt = np.gradient(st.calm, .25)[i]; base = S + (st.calm[i] + tilt * np.clip(along, -.4, .4) - S) * smooth(0, .3 + .35 * w, E); steep = 1.5 * land.steep.ravel()[idx] + .22; a = np.clip(gravel, 0, 1); r = np.clip((rock - .45) / .55, 0, 1); b = np.clip(1 - a - r, 0, 1)
    cut = 1.5 + 2.2 * outer; bar = .11 + .05 * n1; mix = smooth(.15, .4, inner); h = land.h.ravel()[idx].astype(float); bins = (i // 4) * 2 + (off > 0); size = (len(st.s) // 4 + 2) * 2; flood = np.minimum(st.flood[i] * (1 + .35 * n1), first(E, (h > base + bank + 1.4) & (E > .3) & ~past, bins, size)); soft = np.minimum(cut * E, bank) * (1 - mix) + np.minimum(np.maximum(bar, .05) * E, bank) * mix + .018 * E + np.maximum(E - flood, 0) * np.maximum(.42 + .22 * n1, steep)
    boulder = np.minimum((.75 + .3 * n1) * E, .7 + .22 * E) + np.maximum(E - 2.5, 0) * np.maximum(.35, steep) + .16 * n2 * np.clip(E, 0, 1); wall = E * np.maximum(2.3 + 1.0 * n1, .8) * (1 + 1.6 * slot + 1.6 * take); high = 2.2 + 3.4 * slot + 1.2 * n1; wall = np.minimum(wall, high + np.maximum(E - high / 2.8, 0) * np.maximum(.95 + .4 * n1, steep)) + .22 * n2 * np.clip(E, 0, 1)
    T = base + soft * a + boulder * b + wall * r + 3 * np.maximum(E - 18, 0); peak = -.55 * lean; p = np.where((u - peak) * -lean > 0, 3.4, 1.35); t = np.where(u > peak, (u - peak) / (1 - peak), (peak - u) / (1 + peak)); D = st.depth[low_i] * (1 - np.clip(t, 0, 1) ** p) * .92; core = (np.abs(off) < .42) & (np.abs(along) < .7); D = np.where(core, np.maximum(D, .12), D); D = np.where(core, np.maximum(D, S - st.level[np.minimum(low_i + 2, len(st.s) - 1)] + .1), D); T = np.where(inside, S - D + .05 * n2 * np.minimum(D / .3, 1) * (1 + rock) * (D > .2), T)
    if st.name == "vesper":
        c, s_ = ISLAND; t0 = st.nearest(c, s_); v = (st.s[i] - st.s[t0]) / 8.5; hump = np.clip(1 - v * v, 0, 1) ** .6; m = np.clip(1 - (off / (1.75 * hump + .05)) ** 2, 0, 1); T = np.where(inside & (hump > 0), T + (S + .62 + .15 * n1 - T) * np.clip(m * 1.5, 0, 1) * (hump > .05), T)
    free = land.free.ravel(); free[idx] = np.minimum(free[idx], np.where(inside, T + .03, 1e9)); h = land.h.ravel()[idx].astype(float);
    T = T + 2.6 * np.maximum(E - first(E, (T >= h - .02) & (E > 1.2) & ~past, bins, size) - 1.0, 0); levee = base + np.minimum(.45, bank) - .1 * np.maximum(E - 2.5, 0); low = soft_min(T, h, np.clip(.45 * E, .02, 1.6)); low = np.where(E < 1.3 + 7.7 * a, np.maximum(low, np.minimum(levee, T)), low); low = np.where(np.isfinite(land.water.ravel()[idx]) & ~inside, np.minimum(low, h), low); low = np.where(inside, T, low); low = np.where(past & (far > 0), h, low); edge = (E > reach - 6) & (land.h.ravel()[idx] - low > .1)
    if edge.any(): land.cut_off += int(edge.sum()); low = np.where(edge, h, low)
    from scipy import ndimage
    move = np.zeros(land.h.shape); move.ravel()[idx] = low - h; soft_move = ndimage.gaussian_filter(move, 2.6).ravel()[idx]; share = smooth(1.8, 5, E) * (.3 + .7 * a) * ~inside * ~np.isfinite(land.water.ravel()[idx]); calmed = h + (low - h) * (1 - share) + soft_move * share; low = np.where(share > 0, np.where(E < 9, np.maximum(calmed, np.minimum(low, S + .25)), calmed), low)
    if st.name in ("shoulder", "swallow"): low = np.where(land.planned.ravel()[idx] & inside, np.minimum(low, h), low); low = np.where(land.planned.ravel()[idx] & ~inside, h + (low - h) * (1 - smooth(.8, 2.4, E)), low)
    land.h.ravel()[idx] = low; k = land.kind.ravel(); hard = land.hard.ravel(); depth = S - low
    k[idx] = np.where(inside, np.where(depth > .38, K["bed_deep"], K["bed_shallow"]), k[idx]); shore = (~inside) & (E < 7) & (low < S + .55) & (gravel > .5) & (inner > .2); k[idx] = np.where(shore, K["gravel"], k[idx])
    near = np.clip(1 - E / 9, 0, 1); changed = np.abs(low - h) > .15; hard[idx] = np.where(changed & (near > 0), np.where(rock > .7, np.maximum(hard[idx], np.clip(1.25 - E / 9, 0, 1)), hard[idx] * (1 - near * a)), hard[idx])
    land.water.ravel()[idx] = np.where(inside, S, land.water.ravel()[idx]); d2 = np.full(land.h.size, 99.0); d2[idx] = E; land.shore = np.minimum(land.shore, d2.reshape(land.h.shape))

def spill(land, x, z, half=30):
    import heapq
    c, r_ = int(round((x - land.x[0]) * 2)), int(round((z - land.z[0]) * 2)); n = int(half * 2); j0, j1, i0, i1 = max(r_ - n, 0), min(r_ + n, land.h.shape[0] - 1), max(c - n, 0), min(c + n, land.h.shape[1] - 1); h = land.h[j0:j1 + 1, i0:i1 + 1]; best = np.full(h.shape, np.inf); a, b = r_ - j0, c - i0; best[a, b] = h[a, b]; q = [(float(h[a, b]), a, b)]
    while q:
        v, a, b = heapq.heappop(q)
        if v > best[a, b]: continue
        if a in (0, h.shape[0] - 1) or b in (0, h.shape[1] - 1): return v, (float(land.x[i0 + b]), float(land.z[j0 + a]))
        for da, db in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            m, k = a + da, b + db; t = max(v, float(h[m, k]))
            if t < best[m, k]: best[m, k] = t; heapq.heappush(q, (t, m, k))
    return float(land.h[r_, c]), (x, z)

def fill(land, K, x, z, level, reach, keep=None):
    from scipy import ndimage
    near = np.hypot(land.X - x, land.Z - z) < reach; low = near & (land.h < level - .02) & (True if keep is None else keep) & ~(land.water < level - .06); tag, _ = ndimage.label(low); j, i = int(round((z - land.z[0]) * 2)), int(round((x - land.x[0]) * 2))
    if not tag[j, i]: return 0
    m = tag == tag[j, i]; land.water = np.where(m, level, land.water); land.kind[m] = np.where(land.h[m] < level - .4, K["bed_deep"], K["bed_shallow"]); land.kind[ndimage.binary_dilation(m, iterations=2) & ~m & (land.kind == 255)] = K["gravel"]; return int(m.sum())

def bowl(land, x, z, a, b, turn, seed=5, rough=.18):
    c, s = math.cos(turn), math.sin(turn); dx, dz = land.X - x, land.Z - z; u, v = (dx * c + dz * s) / a, (dz * c - dx * s) / b; return np.hypot(u, v) * (1 + rough * land.swift(max(a, b) * .8, seed, 2))

def bog(land, K, x, z, a, b, turn, level, seed):
    r = bowl(land, x, z, a, b, turn, seed); m = 1 - smooth(.72, 1.12, r); lump = land.swift(2.2, seed + 1, 2); pool = land.swift(4.5, seed + 2, 2); floor = level + .1 * lump - .42 * smooth(.35, .75, pool) * (1 - smooth(.6, .95, r)); land.h = land.h * (1 - m) + floor * m
    land.kind[m > .55] = K["bog"]; wet = (m > .55) & (floor < level - .1); land.water = np.where(wet, level - .08, land.water); land.kind[wet] = K["mud"]; land.hard = land.hard * (1 - m)

MIRE = dict(name="The Waiting Moss", at=(-87.5, -165.5), area=21.0, seed=233, wide=3.0, firm=[(-103.8, -173.6), (-97.6, -172.6), (-93.4, -171.6), (-89.6, -171.9), (-86.4, -172.2), (-83.6, -171.8), (-80.6, -170.4)])

def mire(land, K):
    from scipy import ndimage
    (x, z), M = MIRE["at"], MIRE; land.mires = []
    if not (land.x[0] + 20 < x < land.x[-1] - 20 and land.z[0] + 20 < z < land.z[-1] - 20): return
    j, i = int(round((z - land.z[0]) * 2)), int(round((x - land.x[0]) * 2)); w = np.s_[j - 36:j + 37, i - 36:i + 37]; h, X, Z = land.h[w].astype(float), land.X[w], land.Z[w]; soft = ndimage.gaussian_filter(h, 1.5); big, mid, low = (land.swift(a, M["seed"] + k, 2)[w] for k, a in enumerate((3.4, 1.5, .8)))
    q = np.array(M["firm"], float); q = np.concatenate([a + (b - a) * np.linspace(0, 1, 40, endpoint=False)[:, None] for a, b in zip(q[:-1], q[1:])] + [q[-1:]]); q = np.c_[ndimage.gaussian_filter1d(q[:, 0], 22, mode="nearest"), ndimage.gaussian_filter1d(q[:, 1], 22, mode="nearest")]; gap = np.hypot(X[..., None] - q[None, None, ::4, 0], Z[..., None] - q[None, None, ::4, 1]); path, half = gap.min(-1), M["wide"] / 2; tread = ndimage.gaussian_filter1d(land.at(ndimage.gaussian_filter(land.h.astype(float), 1.2), q[:, 0], q[:, 1]), 26, mode="nearest")[::4][gap.argmin(-1)]; ends = np.minimum(np.hypot(X - q[0, 0], Z - q[0, 1]), np.hypot(X - q[-1, 0], Z - q[-1, 1])); h = h + np.clip(tread - h, -.5, .35) * smooth(half + 1.3, half - .5, path) * smooth(.3, 2.2, ends)
    near = np.hypot(X - x, Z - z) < 8; a, b = np.unravel_index(np.argmin(np.where(near, soft, 1e9)), h.shape); shape = soft + .055 * big + .02 * mid + np.maximum(half + 1.6 - path, 0) * .5
    for level in np.arange(soft[a, b] + .02, soft[a, b] + .8, .01):
        tag, _ = ndimage.label(shape < level); pool = (tag == tag[a, b]) & (tag[a, b] > 0)
        if pool.sum() * .25 >= M["area"]: break
    level = round(float(level), 2); pool = ndimage.binary_fill_holes(ndimage.gaussian_filter(pool.astype(float), .8) > .5); inn, out = ndimage.distance_transform_edt(pool) * .5, ndimage.distance_transform_edt(~pool) * .5; reach = np.clip(3.0 * (1 + .4 * big), 1.7, 4.4)
    ring = ~pool & (soft < level + .62) & (path > half - .1); share = np.where(pool, 1, np.where(ring, smooth(reach, reach - .9, out), 0)); share = np.where(pool, 1, np.minimum(ndimage.gaussian_filter(share, .7), 1)); floor = level - np.clip(.05 + .11 * smooth(.2, 1.7, inn) + .03 * mid, .05, .15); flat = np.clip(level + .06 + .06 * out + .055 * np.maximum(mid + .5 * low, -.5), h - .45, h + .45)
    new = h * (1 - share) + np.where(pool, floor, flat) * share; bank = np.where(out < 7, level + .38 + .03 * mid - np.maximum(path - half, 0) * .55, -99); new = np.where(~pool & (bank > new), bank, new); firm = (path < half + .1) & (out < 7) & ~pool; wet = pool | ((share > .45) & ~firm & (bank < new + .02))
    patch = land.h[w]; patch[...] = new; kind = land.kind[w]; kind[firm] = K["turf"]; kind[wet] = K["bog"]; land.hard[w][wet | firm] = 0; land.water[w] = np.where(pool, level, land.water[w]); cx, cz = float(X[pool].mean().round(2)), float(Z[pool].mean().round(2)); land.ponds.append((cx, cz, level, int(pool.sum()))); land.mires.append(dict(w=w, h=new.astype(np.float32), kind=kind.copy(), hold=(share > .02) | (bank >= new - 1e-6), soft=wet, at=(cx, cz), level=level, firm=q[::20], old=h))

def pond(land, K, x, z, a, b, turn, deep, seed, level=None):
    if not (land.x[0] + 5 < x < land.x[-1] - 5 and land.z[0] + 5 < z < land.z[-1] - 5): return
    v, out = spill(land, x, z); own = v > float(land.at(land.h, [x], [z])[0]) + .05; r = bowl(land, x, z, a, b, turn, seed, .3) * (1 + .1 * land.swift(3.1, seed + 9, 2)); dry = ~np.isfinite(land.water); rough = land.swift(2.6, seed + 3, 2); level = level if level is not None else v if own else float(np.percentile(land.h[(r > 1) & (r < 1.5)], 22)); own = own and v >= level - .05 and float(land.at(land.h, [x], [z])[0]) < level - .05; away = r < (6 if own else 1.9)
    from scipy import ndimage
    tag, _ = ndimage.label(away & (land.h < level - .01)); mine = tag[int(round((z - land.z[0]) * 2)), int(round((x - land.x[0]) * 2))]; away = (tag == mine) & (mine > 0)
    even = bowl(land, x, z, a, b, turn, seed, .08); beyond = np.maximum(np.where(own, r, even) - 1, 0) * (a * b) ** .5; rim = beyond if own else np.maximum(np.minimum(r, even) - 1.12, 0) * (a * b) ** .5; crest = level + .3 + .16 * rough - (.0 if own else 1) * (.3 * rim + .55 * np.maximum(rim - 1.6 - .7 * rough, 0) + .1 * np.maximum(rim - 5, 0) ** 2)
    land.h = np.where(dry & (r > 1) & (r < 4) & ~own, soft_max(land.h, crest, .5), land.h); floor = level - deep * np.clip(1 - r ** 1.6, 0, 1) ** .8 - .04 * (r < 1); side = level + .14 + (.5 + .2 * rough) * np.minimum(beyond, 3) + 1.15 * np.maximum(beyond - 3, 0) + .15 * np.maximum(beyond - 6, 0) ** 2; tag, _ = ndimage.label((r < 1) | ((beyond < (1.5 if own else 30)) & (r < 4) & (side < land.h + .2))); hill = tag == tag[int(round((z - land.z[0]) * 2)), int(round((x - land.x[0]) * 2))]; land.h = np.where(dry & (r < 1), np.minimum(floor, land.h), np.where(dry & hill, soft_min(side, land.h, .4), land.h)); land.ponds.append((x, z, round(level, 2), fill(land, K, x, z, level, 2.2 * max(a, b), None if own else r < 1.12)))

def seat(land, x, z, reach, a, b, turn, deep, dam):
    best = None; t = np.arange(24) * math.pi / 12; c, s = math.cos(turn), math.sin(turn); u, v = 1.25 * a * np.cos(t), 1.25 * b * np.sin(t); dx, dz = u * c - v * s, u * s + v * c
    for j, i in np.argwhere(np.hypot(land.X - x, land.Z - z) < reach)[::2]:
        px, pz = float(land.x[i]), float(land.z[j]); ring = land.at(land.h, px + dx, pz + dz); ground = float(land.h[j, i]); level = min(ground + deep, float(ring.min()) + dam); mark = level - ground - .15 * float(np.maximum(ring - level, 0).mean())
        if best is None or mark > best[0]: best = (mark, px, pz, level)
    return best[1:] if best else (x, z, 0.0)

BREAKS = [(-56.0, -4.0, 12.0), (-62.5, -61.0, 12.0), (-58.0, -93.0, 11.0)]

def ravine(land, K):
    import plan
    p = np.array(plan.RAVINE); s = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]; g = np.arange(0, s[-1], .25); x, z, y, w = [np.interp(g, s, p[:, k]) for k in range(4)]; t = np.gradient(np.c_[x, z], axis=0); t /= np.hypot(*t.T)[:, None]; sway = .55 * w * np.clip(wobble(g, 7.5, 301) * .8, -1, 1); step = np.convolve(np.pad(np.round((y + .22 * wobble(g, 3.0, 303)) / .34) * .34, 3, mode="edge"), np.ones(7) / 7, "valid"); half = np.clip(.8 + .42 * wobble(g, 4.5, 305), .4, 1.3); line = [(a, b, c, d) for a, b, c, d in zip(x + t[:, 1] * sway, z - t[:, 0] * sway, step, half)]
    d, yy, hw = land.near(line, 7); q = np.clip(1 - d / np.maximum(hw * 1.5, .1), 0, 1); on = d < 7; pocket = np.clip(land.swift(3.2, 311, 2) - .55, 0, 1) * .55; trough = yy - .42 * q ** .6 - pocket * q + .07 * land.swift(1.6, 313, 2); mid = yy + .12 + .16 * land.swift(2.2, 315, 2) + .28 * np.clip(d - hw * 1.5, 0, 2.2) ** 1.2; dd, dy, _ = land.near([(a - m * u * 1.2, b - m * v * 1.2, c + .22, .6) for a, b, u, v, c, m in zip(x, z, t[:, 1], -t[:, 0], np.interp(g, s, p[:, 2]), w * .72)], 4); broken = np.maximum.reduce([1 - smooth(L / 2 - 1, L / 2 + 1, np.hypot(land.X - a, land.Z - b)) for a, b, L in BREAKS]); strip = np.clip(1.6 - dd / .6, 0, 1) * (1 - broken); trough, mid = trough + broken * (.22 + .3 * land.swift(1.8, 319, 2)), mid + broken * .22 * land.swift(1.5, 321, 2); body = np.where(d < hw * 1.5, trough, mid); body = body * (1 - strip) + (dy + .03 * land.swift(1.4, 317, 2)) * strip; fade = smooth(-108, -103, land.Z) * (1 - smooth(-4, 4, land.Z)) * (1 - smooth(2.0, 4.2, d - 0)) * on
    keep = ~np.isfinite(land.water); land.h = np.where(keep & (fade > 0) & (land.h < yy + 1.6), land.h * (1 - fade) + body * fade, land.h); m = keep & (fade > .5) & (land.h < yy + 1); land.kind[m] = np.where(strip[m] > .5, K["gravel"], np.where((d[m] < hw[m] * 1.5) & (broken[m] < .5), K["coarse_scree"], K["boulders"]))

def slip(land, K):
    ax, az, bx, bz = 141.0, 75.5, 101.0, 71.0; L = math.hypot(bx - ax, bz - az); tx, tz = (bx - ax) / L, (bz - az) / L; dx, dz = land.X - ax, land.Z - az; u = dx * tx + dz * tz; v = dz * tx - dx * tz; v = v + 1.6 * land.swift(11, 201, 3); half = 15.5 - 3.5 * smooth(24, 42, u) - 7 * smooth(6, -2, u) + 1.2 * land.swift(7, 203, 2)
    q = np.clip(np.abs(v) / np.maximum(half, 1), 0, 2); body = 1 - smooth(.62, 1.08, q); back = 2.6 * (q ** 2) * 1.6; t = u - back
    drop = 7.4 * smooth(-.8, 4.2, t + .8 * land.swift(5, 211, 2)) * (1 - smooth(7, 29, u)) * (1 - .55 * np.minimum(q, 1) ** 2); lump = land.swift(6.5, 205, 3); wave = np.sin(u * 2 * np.pi / 6.8 + 2.1 * land.swift(9, 207, 2) + .35 * v) * smooth(10, 17, u) * (1 - smooth(37, 42, u)); rise = 2.7 * smooth(15, 26, u) * (1 - smooth(37.5, 41.5, u + .9 * lump)) * (1 - .5 * q ** 3)
    levee = .9 * np.exp(-((q - .95) / .1) ** 2) * smooth(12, 20, u) * (1 - smooth(34, 40, u)); on = (u > -4) & (u < 44) & (q < 1.4); change = (-drop + rise + body * 0 + (.55 * wave + .75 * lump) * smooth(4, 14, u) * (1 - smooth(37, 42, u))) * body + levee
    land.h = np.where(on, land.h + change, land.h); scar = on & (body > .4) & (t > -.4) & (t < 4.2) & (u < 14); land.hard = np.where(scar, 1, np.where(on & (body > .5), land.hard * .3, land.hard)); land.kind[on & (body > .5) & (land.swift(3, 209, 2) > .45)] = K["coarse_scree"]; land.kind[on & (body > .5) & (land.swift(3, 209, 2) < -.7)] = K["soil"]

def terraces(land):
    st = stream("vesper"); from_z, to_z = 58, 132
    level = lambda z, up: np.interp(z, st.z[np.argsort(st.z)], (st.surface)[np.argsort(st.z)]) + up
    edge = np.interp(land.Z, [54, 62, 70, 78, 86, 94, 102, 110, 118, 128, 136], [84, 80, 76.5, 73, 65, 58, 52, 47, 41, 33, 27]) + 1.7 * land.swift(12, 221, 3); lower = level(land.Z, 1.55) + .1 * land.swift(9, 223, 2); d = land.X - edge; m = smooth(-1.6, .3, d) * smooth(from_z - 6, from_z + 2, land.Z) * (1 - smooth(to_z - 4, to_z + 5, land.Z)) * smooth(1.5, -1.0, land.X - np.interp(land.Z, np.sort(st.z[st.s > 200]), st.x[st.s > 200][np.argsort(st.z[st.s > 200])]))
    floor = np.minimum(land.h, lower + .015 * np.maximum(-d, 0)); land.h = land.h * (1 - m) + floor * m

PIERS = [("beck", .1, 131.0, .19, 2.7, 2.2, 3.75, 4.9)]

def piers(land, K):
    for name, x, z, turn, mid, span, front, tip in PIERS:
        if not (land.x[0] < x < land.x[-1] and land.z[0] < z < land.z[-1]): continue
        st = stream(name); c, s = math.cos(turn), math.sin(turn); dx, dz = land.X - x, land.Z - z; near = (np.abs(dx) < 16) & (np.abs(dz) < 14); u, v = dx * c - dz * s, dx * s + dz * c; k = np.flatnonzero(np.hypot(st.x - x, st.z - z) < 17); su = (st.x[k] - x) * c - (st.z[k] - z) * s; o = np.argsort(su); S = np.interp(u, su[o], np.minimum.accumulate(st.level[k][o])); b = np.abs(v)
        part = smooth(-11, -5.5, u) * (1 - smooth(6.5, 13, u)) * (1 - smooth(5.6, 8.6, b)); thread = 1 - ((b - mid) / span) ** 2; bed = S - (.36 + .06 * land.small) * np.clip(thread, 0, 1) ** .6 + .03 * land.small; wet = near & (part > .5) & (thread > 0); bank = S + .12 + .75 * np.maximum(b - mid - span, 0) + .1 * land.small; cut = np.where(thread > 0, bed, np.where(b > mid, bank, S - .12)); land.h = np.where(near & (part > 0) & (b < 9), land.h + (np.minimum(land.h, cut) - land.h) * part, land.h)
        scour = np.exp(-(((u + tip + .7) / 1.5) ** 2 + (v / 1.35) ** 2)) * .62 + .26 * np.exp(-((b - 1.0) / .5) ** 2) * smooth(-tip, -front, u) * (1 - smooth(-1.5, 2.5, u)); land.h = np.where(near, land.h - scour, land.h)
        t = np.clip((u - front) / 7.0, 0, 1); wedge = S + .26 - .5 * t ** 1.4 - .42 * np.maximum(b - .75 * (1 - t) - .15, 0) + .05 * land.small; on = near & (u > front - .6) & (t < 1) & (b < 2.2) & (wedge > land.h); land.h = np.where(on, wedge, land.h); low = near & (part > .3) & (land.h < S - .02) & (b < mid + span + .4); land.water = np.where(low, S, land.water); land.kind[low] = np.where(land.h[low] < S[low] - .38, K["bed_deep"], K["bed_shallow"]); dry = near & (part > .3) & ~low & (land.h < S + .5) & (b < mid + span + .6); land.kind[dry] = K["gravel"]; land.water[dry] = np.nan; land.free = np.where(low | on, np.minimum(land.free, land.h + .03), land.free)

TRODS = {
    "lantern-stair": ([(116, -145), (150, -196), (172, -204), (177, -190)], 26, .6, .55),
    "pinch-out": ([(-35.4, -183.0), (-28, -187), (-6, -196)], 10, .5, .7),
    "cleave-out": ([(-149.2, 30.6), (-153, 29)], 6, .6, .7),
    "notch-east": ([(-133, -48), (-125, -48), (-116, -57), (-106, -60), (-101, -57)], 10, .6, .6),
    "over-west-up": ([(-153, 29), (-168, 20), (-184, 10), (-191, -12)], 16, .6, .5),
    "over-west-down": ([(-198, -87), (-181, -108), (-160, -135), (-152, -150)], 14, .55, .5),
    "over-west-low": ([(-152, -150), (-145, -146), (-132, -151), (-116, -164), (-104, -174), (-93, -171)], 10, .6, .5),
    "over-east-down": ([(173, -39), (160, -24), (150, -28), (136, -34), (127, -47), (117, -58), (128, -62)], 12, .6, .5),
    "beacon-path": ([(118, 72), (134, 63), (144, 67), (159, 66), (169, 78), (174, 73)], 16, .6, .5),
    "pinch-in": ([(-51.5, -166.5), (-54.5, -172.5), (-57.5, -177.4), (-62.0, -180.8)], 8, .55, .7),
}
REACH = {"pinch-in": 4.5}
MOVES = [(1, 0), (0, 1), (1, 1), (1, -1), (2, 1), (1, 2), (2, -1), (1, -2)]

def route(land, stops, room, grade):
    from scipy import sparse
    from scipy.sparse.csgraph import dijkstra
    from scipy.spatial import cKDTree
    p = np.array(stops, float); s = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]; g = np.arange(0, s[-1], 1.0); line = np.c_[np.interp(g, s, p[:, 0]), np.interp(g, s, p[:, 1])]; lo, hi = p.min(0) - room, p.max(0) + room
    i0, i1 = [int(np.clip(round((v - land.x[0]) * 2), 0, len(land.x) - 1)) for v in (lo[0], hi[0])]; j0, j1 = [int(np.clip(round((v - land.z[0]) * 2), 0, len(land.z) - 1)) for v in (lo[1], hi[1])]; h = land.h[j0:j1 + 1:2, i0:i1 + 1:2]; x, z = land.x[i0:i1 + 1:2], land.z[j0:j1 + 1:2]; wet = np.isfinite(land.water[j0:j1 + 1:2, i0:i1 + 1:2]); n, m = h.shape
    X, Z = np.meshgrid(x, z); away, _ = cKDTree(line).query(np.c_[X.ravel(), Z.ravel()]); away = away.reshape(n, m); gz, gx = np.gradient(h); rough = np.hypot(gx, gz); close = land.shore[j0:j1 + 1:2, i0:i1 + 1:2] < 2.6; base = 1 + 5 * wet + 3.4 * close + .035 * np.maximum(away - .35 * room, 0) + 60 * (away > room) + .5 * np.minimum(rough, 3); ident = np.arange(n * m).reshape(n, m); rows, cols, cost = [], [], []
    for a, b in MOVES:
        ja, jb = (slice(0, n - b), slice(b, n)) if b >= 0 else (slice(-b, n), slice(0, n + b)); ia, ib = slice(0, m - a), slice(a, m); L = np.hypot(a, b); e = np.abs(h[jb, ib] - h[ja, ia]) / L; c = L * (base[ja, ia] + base[jb, ib]) / 2 * (1 + 2.2 * (e / .6) ** 2 + 14 * np.maximum(e - grade, 0) + 30 * np.maximum(e - 1.1, 0)); rows += [ident[ja, ia].ravel()]; cols += [ident[jb, ib].ravel()]; cost += [c.ravel()]
    net = sparse.coo_matrix((np.concatenate(cost), (np.concatenate(rows), np.concatenate(cols))), shape=(n * m, n * m)).tocsr(); node = [int(np.argmin((X - a) ** 2 + (Z - b) ** 2)) for a, b in stops]; walk = [node[0]]
    for a, b in zip(node, node[1:]):
        _, back = dijkstra(net, directed=False, indices=a, return_predecessors=True); leg = [b]
        while leg[-1] != a and leg[-1] >= 0: leg.append(int(back[leg[-1]]))
        walk += leg[::-1][1:]
    q = np.c_[X.ravel()[walk], Z.ravel()[walk]].astype(float); q[0], q[-1] = p[0], p[-1]; s = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]; g = np.linspace(0, s[-1], int(s[-1] / .5) + 1); q = np.c_[np.interp(g, s, q[:, 0]), np.interp(g, s, q[:, 1])]; kernel = np.exp(-.5 * (np.arange(-9, 10) / 3.2) ** 2); kernel /= kernel.sum(); soft = lambda v: np.convolve(np.r_[2 * v[0] - v[9:0:-1], v, 2 * v[-1] - v[-2:-11:-1]], kernel, "valid")
    q = np.c_[soft(q[:, 0]), soft(q[:, 1])]; s = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]; y = soft(land.at(land.h, q[:, 0], q[:, 1])); gap = np.abs(s[:, None] - s[None]) * grade * .97; y = (np.min(y[None] + gap, 1) + np.max(y[None] - gap, 1)) / 2
    bed = (.15 * q[:, 0] + .98 * y - .13 * q[:, 1]) / 1.35; y = y + .3 * 1.35 / (2 * np.pi) * np.sin(2 * np.pi * bed) * smooth(0, 3, s) * smooth(0, 3, s[-1] - s)
    return np.c_[q[:, 0], y, q[:, 1]], s

def bench_way(land, K, line, seed, wide, reach=None):
    from scipy import ndimage
    from scipy.spatial import cKDTree
    X, Z = land.X, land.Z; lo, hi = line.min(0) - 12, line.max(0) + 12; box = (X > lo[0]) & (X < hi[0]) & (Z > lo[2]) & (Z < hi[2]); d, i = cKDTree(line[:, [0, 2]]).query(np.c_[X[box], Z[box]], distance_upper_bound=11); ok = np.isfinite(d); idx = np.flatnonzero(box.ravel())[ok]; d, i = d[ok], i[ok]
    steep = np.clip(np.hypot(*np.gradient(ndimage.gaussian_filter(land.h, 5), .5)), 0, 2.4).ravel()[idx]; n1, n2 = land.swift(5, seed, 2).ravel()[idx], land.swift(1.4, seed + 1, 2).ravel()[idx]; h = land.h.ravel()[idx]; half = np.maximum(wide * (1 + .35 * n1), .56) + 1.1 * smooth(.45, .8, n1); e = np.maximum(d - half, 0); y = line[i, 1] + .06 * n2
    over, under = y + e * np.maximum(1.1 + .5 * n1, 1.35 * steep + .35), y - e * np.maximum(.85, 1.25 * steep + .3) - .05; blend = .035; up = .5 * (h + under + np.sqrt((h - under) ** 2 + blend)); new = np.minimum(.5 * (up + over - np.sqrt((up - over) ** 2 + blend)), h + 1.5); shore = land.shore.ravel()[idx]; water = np.isfinite(land.water.ravel()[idx]); new = np.where(water | (shore < .4), h, np.where(shore < 1.4, np.minimum(np.maximum(new, h - .8), h), new)); new = new if reach is None else h + (new - h) * (1 - smooth(reach - 3, reach, d)); land.h.ravel()[idx] = new; kind = land.kind.ravel(); kind[idx] = np.where((d < half) & ~water, K["soil"], kind[idx]); return new - h

def trods(land, K, before):
    out, lines = {}, []
    for n, (name, (stops, room, grade, wide)) in enumerate(TRODS.items()):
        if not all(land.x[0] < x < land.x[-1] and land.z[0] < z < land.z[-1] for x, z in stops): continue
        line, s = route(land, stops, room, grade); lines.append((name, line, s, bench_way(land, K, line, 401 + 3 * n, wide, REACH.get(name))))
    ease(land, before)
    for name, line, s, change in lines:
        q = land.at(land.h, line[:, 0], line[:, 2]); steep = np.abs(q[4:] - q[:-4]) / np.maximum(s[4:] - s[:-4], .1); side = np.gradient(line[:, [0, 2]], axis=0); side = np.c_[side[:, 1], -side[:, 0]] / np.maximum(np.hypot(*side.T), 1e-6)[:, None]; reach = np.arange(-1.6, 1.61, .1); flat = np.abs(land.at(land.h, line[:, :1] + side[:, :1] * reach, line[:, 2:] + side[:, 1:] * reach) - q[:, None]) < .24; right, left = np.argmin(np.c_[flat[:, 16:], np.zeros(len(q), bool)], 1), np.argmin(np.c_[flat[:, 16::-1], np.zeros(len(q), bool)], 1); tread = np.clip((right + left - 1) * .1, .3, 2.4); out[name] = [[round(float(v), 2) for v in (*p, t)] for p, t in zip(np.r_[line[::4], line[-1:]], np.r_[tread[::4], tread[-1:]])]; print(f"   {name}: tread least {tread.min():.1f}, under .8 for {np.sum(tread < .75) * .5:.1f} m")
        bad = np.flatnonzero(steep > .78); print(f"trod {name}: {s[-1]:.0f} m, y {line[0, 1]:.0f} to {line[-1, 1]:.0f}, top {line[:, 1].max():.0f}, steepest {steep.max():.2f}, over 38 degrees {len(bad) * .5:.0f} m, cut {-change.min():.1f} fill {change.max():.1f}", [tuple(line[k][[0, 2]].round()) for k in bad[::8]][:8])
    return out

KIND = {k: i for i, k in enumerate(["cliff", "slab", "broken", "boulders", "coarse_scree", "fine_scree", "gravel", "soil", "turf", "brush", "forest", "mud", "bog", "road", "bed_shallow", "bed_deep", "snow", "cut"])}

def silt(land, grade=.02):
    import heapq, plan
    x0, x1, z0, z1 = -84, -36, -110, 4
    if not (land.x[0] <= x0 and land.x[-1] >= x1 and land.z[0] <= z0 and land.z[-1] >= z1): return
    a, b, c, d = [int(round(v)) for v in ((z0 - land.z[0]) * 2, (z1 - land.z[0]) * 2, (x0 - land.x[0]) * 2, (x1 - land.x[0]) * 2)]; w = np.s_[a:b, c:d]; h = land.h[w].astype(float); n, m = h.shape; wet = np.isfinite(land.water[w]); top = np.full(h.shape, np.inf); heap = []
    for j in range(n):
        for i in range(m):
            if j in (0, n - 1) or i in (0, m - 1) or wet[j, i]: top[j, i] = h[j, i]; heap.append((h[j, i], j, i))
    heapq.heapify(heap)
    while heap:
        v, j, i = heapq.heappop(heap)
        if v > top[j, i]: continue
        for q, r in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            J, I = j + q, i + r
            if 0 <= J < n and 0 <= I < m:
                e = max(h[J, I], v + grade * math.hypot(q, r) * .5)
                if e < top[J, I] - 1e-9: top[J, I] = e; heapq.heappush(heap, (e, J, I))
    line = np.array([q[:2] for q in plan.RAVINE], float); X, Z = land.X[w], land.Z[w]; near = 1 - smooth(9, 11, np.abs(X - np.interp(Z, line[:, 1], line[:, 0]))); up = np.where(wet, 0, (top - h) * near); land.h[w] = h + up; deep = up > .12; land.kind[w][deep] = KIND["gravel"]; print(f"silt: {(up > .02).sum() * .25:.0f} m2, most {up.max():.2f} m")

DITCH = [(-90.0, -75.5, 20.18), (-88.5, -74.2, 20.0), (-86.0, -74.6, 19.2), (-83.0, -76.4, 19.1), (-80.0, -77.8, 18.9), (-77.0, -78.35, 18.7)]
if FORK: DITCH[:2] = [(-90.0, -75.5, 20.0), (-88.5, -74.2, 19.9)]

def ditch_line(gap=.25):
    s, xz, at = spline(DITCH, gap); bed = np.interp(s, at, [q[2] for q in DITCH]); steep = np.gradient(bed, s) < -.12; return s, xz[:, 0], xz[:, 1], bed, bed + np.where(steep, .06, .12)

class Dug:
    name = "ditch"
    def __init__(self):
        s, x, z, bed, top = ditch_line(); n = len(s); self.s, self.x, self.z = s, x, z; t = np.c_[np.gradient(x), np.gradient(z)]; t /= np.hypot(*t.T)[:, None]; self.tx, self.tz = t.T; self.lx, self.lz = self.tz, -self.tx; self.w = .5 + .06 * np.clip(wobble(s, 2.6, 401), -1, 1); self.level = top; self.surface = top; self.depth = top - bed; self.lean = .55 * np.clip(wobble(s, 2.3, 411), -1, 1); self.gravel, self.rock, self.slot, self.solid, self.bank = np.ones(n), np.zeros(n), np.zeros(n), np.zeros(n), np.full(n, .5); self.falls, self.steps = [], []; self.flow = np.full(n, TAKEOFF["dry"])
    nearest = Stream.nearest
    def section(self, u, i): return self.depth[i] * (1 - .25 * np.abs(u) ** 3)

def ditch(land, K):
    from scipy import ndimage
    from scipy.spatial import cKDTree
    s, x, z, bed, top = ditch_line(); tx, tz = np.gradient(x), np.gradient(z); L = np.hypot(tx, tz); tx, tz = tx / L, tz / L; calm = smooth(.6, 2, s) * (1 - smooth(s[-1] - 1.6, s[-1] - .3, s)); lined = smooth(1.5, 2.1, s) * (1 - smooth(4.9, 5.6, s))
    half = .5 + .1 * np.clip(wobble(s, 2.6, 401), -.5, 1) * calm * (1 - lined); steep = [1.9 + (.55 * np.clip(wobble(s, 2.1, 403 + k), -1, 1) - .15) * calm * (1 - lined) for k in (0, 1)]; crest = (.24 + .16 * np.clip(wobble(s, 3.1, 407), -1.2, 1)) * smooth(2.2, 3.4, s) * (1 - smooth(s[-1] - 1.4, s[-1] - .2, s)) * smooth(1.35, 2.1, np.abs(s - s[int(np.argmin(np.hypot(x + 82.5, z + 76.65)))])); away = 1.45 + .2 * wobble(s, 2.7, 409)
    d, i = cKDTree(np.c_[x, z]).query(np.c_[land.X.ravel(), land.Z.ravel()], distance_upper_bound=4); near = np.isfinite(d); i = np.where(near, i, 0); d, i, near = [q.reshape(land.h.shape) for q in (d, i, near)]; off = (land.X - x[i]) * tz[i] - (land.Z - z[i]) * tx[i]; other = np.isfinite(land.water); guard = ndimage.distance_transform_edt(~other) * .5 < .8; past = (land.X - x[-1]) * tx[-1] + (land.Z - z[-1]) * tz[-1] > .02; behind = (i == 0) & ((land.X - x[0]) * tx[0] + (land.Z - z[0]) * tz[0] < -.3)
    w = half[i]; free = near & ~past & ~other; inside = free & (d <= w); bank = bed[i] + .1 + np.where(off > 0, steep[0][i], steep[1][i]) * np.maximum(d - w, 0); side = free & (d > w) & ~guard & (land.h > bank); heap = np.where(free & ~guard & ~behind & (off < 0) & (d > w), crest[i] * np.exp(-((d - away[i]) / .5) ** 2), 0) + .0
    h = np.where(inside, bed[i] - .02 * (1 - d / w), np.where(side, bank, land.h) + heap); lip = free & (d > w) & (d < 1.3) & (h < top[i] + .3); land.h = np.where(lip, top[i] + .3, h)
    land.water = np.where(inside, top[i], land.water); stone = lined[i] > .5; land.kind[inside] = K["bed_shallow"]; land.kind[(side | lip | (heap > .08)) & ~stone] = K["soil"]; land.kind[(side | lip) & stone] = K["cut"]; land.hard = np.where((inside | side) & stone, 1, np.where(inside | side | (heap > .08), .1, land.hard)); land.free = np.where(inside, np.minimum(land.free, land.h + .03), land.free); land.shore = np.minimum(land.shore, np.where(near, np.maximum(d - w, 0), 99)); land.dug = near & (d < 2.6) & ~past

def comb(land, x, z, w, name, reach=6.2, gate=None, rough=1.0, skip=None):
    from scipy import ndimage
    from scipy.spatial import cKDTree
    n = len(x); s = np.arange(n) * .25; tx, tz = np.gradient(x), np.gradient(z); L = np.hypot(tx, tz) + 1e-9; kern = np.hanning(15)[1:-1]; kern /= kern.sum(); soft = lambda q: np.convolve(np.pad(q, 6, mode="edge"), kern, "valid"); tx, tz = soft(tx / L), soft(tz / L); L = np.hypot(tx, tz); tx, tz = tx / L, tz / L; w = soft(w)
    box = np.s_[max(int((z.min() - reach - 2 - land.z[0]) * 2), 0):int((z.max() + reach + 2 - land.z[0]) * 2) + 1, max(int((x.min() - reach - 2 - land.x[0]) * 2), 0):int((x.max() + reach + 2 - land.x[0]) * 2) + 1]; X, Z, h = land.X[box], land.Z[box], land.h[box].astype(float); wet = np.isfinite(land.water[box]); d, i = cKDTree(np.c_[x, z]).query(np.c_[X.ravel(), Z.ravel()], distance_upper_bound=reach + 1.5); ok = np.isfinite(d).reshape(h.shape); i = np.where(np.isfinite(d), i, 0).reshape(h.shape); d = np.where(np.isfinite(d), d, 9.0).reshape(h.shape)
    a = np.clip(i + ((X - x[i]) * tx[i] + (Z - z[i]) * tz[i]) / .25, 0, n - 1); off = (X - x[i]) * tz[i] - (Z - z[i]) * tx[i]; e = np.where(off < 0, -1.0, 1.0) * d; steps = np.arange(-reach - 1, reach + 1.01, .25); grid = np.zeros((n, len(steps))); mass = grid.copy(); m = ok
    u, v = np.round(a[m]).astype(int), np.clip(np.round((e[m] - steps[0]) / .25).astype(int), 0, len(steps) - 1); np.add.at(grid, (u, v), h[m]); np.add.at(mass, (u, v), 1.0); sig = (5.0, .85); g = lambda q: ndimage.gaussian_filter(q, sig, mode="nearest"); top, under = g(grid), g(mass); level = np.where(under > 1e-4, top / np.maximum(under, 1e-4), np.nan)
    good = np.isfinite(level); level = np.where(good, level, 0); seed = 500 + sum(map(ord, name)); warp = np.zeros((2, n)); r = np.random.default_rng(seed)
    for k in (0, 1):
        warp[k] = .3 * wobble(s, 3.4, seed + k) + .17 * wobble(s, 1.7, seed + 2 + k); q = r.uniform(2, 7)
        while q < s[-1]: long = r.uniform(.8, 1.7); warp[k] += r.uniform(.45, .95) * np.clip(1 - np.abs((s - q) / long) ** 2.4, 0, 1); q += r.uniform(5, 13)
    bend = np.clip(np.where(e < 0, ndimage.map_coordinates(warp[0], [a], order=1), ndimage.map_coordinates(warp[1], [a], order=1)) * rough, -.6, 1.3) * smooth(0, .9, d - w[i]) * (1 - smooth(2.6, 4.6, d - w[i])); e = e - np.sign(e) * bend; value = ndimage.map_coordinates(level, [a, (e - steps[0]) / .25], order=1, mode="nearest"); sure = ndimage.map_coordinates(good.astype(float), [a, (e - steps[0]) / .25], order=1, mode="nearest") > .99
    E = d - w[i]; share = smooth(-.05, .35, E) * (1 - smooth(reach - w[i].clip(0, 2) - 1.6, reach - w[i].clip(0, 2), E)) * ok * sure * ~wet; share = share * (1 if gate is None else gate[box]) * (1 if skip is None else 1 - ndimage.gaussian_filter1d(ndimage.maximum_filter1d(skip.astype(float), 13), 3)[i]); out = h + (value - h) * share; S = LEVELS.get(name)
    if S is not None: out = np.where((share > 0) & (E < 1.6), np.maximum(out, np.minimum(h, S[i] + .12)), out)
    beside = ndimage.maximum_filter(np.where(wet, land.water[box], -1e9), 5); out = np.where(share > 0, np.maximum(out, np.minimum(h, beside + .14)), out)
    print(f"comb {name}: {(np.abs(out - h) > .05).sum() * .25:.0f} m2 evened along the bank, most {np.abs(out - h).max():.2f} m"); land.h[box] = out

def tongue(land, q):
    from scipy import ndimage
    from scipy.spatial import cKDTree
    s, x, z, bed, top = q; st = stream("shoulder"); keep = st.s > st.s[st.nearest(*TAKEOFF["at"])] + .5; sx, sz = st.x[keep], st.z[keep]; box = (land.X > -89.6) & (land.X < -79) & (land.Z > -79.5) & (land.Z < -73.5) & np.isnan(land.water); P = np.c_[land.X[box], land.Z[box]]
    d, i = cKDTree(np.c_[x, z]).query(P); e, j = cKDTree(np.c_[sx, sz]).query(P); tx, tz = np.gradient(x), np.gradient(z); L = np.hypot(tx, tz); off = ((P[:, 0] - x[i]) * tz[i] - (P[:, 1] - z[i]) * tx[i]) / L[i]; between = (off > 0) & (s[i] > .8) & (e < 7)
    side = np.minimum(top[i] + .1 + 1.5 * np.maximum(d - .55, 0), st.level[keep][j] + .1 + 1.5 * np.maximum(e - st.w[keep][j] - .05, 0)); goal = np.minimum(land.plan_h[box] + .05 * wobble(P[:, 0] * 1.0, 1.9, 611), side); old = land.h[box]; new = np.where(between, np.maximum(old, goal), old); land.h[box] = new
    print(f"tongue: {((new - old) > .03).sum() * .25:.0f} m2 raised, most {(new - old).max():.2f} m")

def beyond(land):
    from scipy.spatial import cKDTree
    a, b = stream("shoulder"), stream("swallow"); P = np.c_[land.X.ravel(), land.Z.ravel()]; pool = np.abs(a.level - POOL) < .005; past = b.s > .9; near = lambda st, m: cKDTree(np.c_[st.x[m], st.z[m]]).query(P, distance_upper_bound=12)[0].reshape(land.h.shape); d, e = near(a, pool), near(b, past); return (e < d) | (land.water < POOL - .06) | ((e < 1.2) & (land.X > -96.8))

def sinkhole(land):
    if not FALL: return
    e = np.hypot(land.X - FALL[4], land.Z - FALL[5]) * (1 + .12 * land.small); hole = np.isnan(land.water) & (e < 3); old = land.h.copy(); land.h = np.where(hole, np.minimum(land.h, FALL[6] + 3.4 * smooth(.75, 1.5, e) + 1.6 * np.maximum(e - 1.5, 0) + .12 * land.small), land.h); land.hard = np.where(hole, 1, land.hard); print(f"sinkhole: {((old - land.h) > .05).sum() * .25:.0f} m2 dug, most {(old - land.h).max():.2f} m")

def close(land):
    from scipy.spatial import cKDTree
    P = np.c_[land.X.ravel(), land.Z.ravel()]; side = np.full(len(P), 1e9); close_by = np.zeros(len(P), bool)
    for name in ("shoulder", "swallow"):
        st = stream(name); d, i = cKDTree(np.c_[st.x, st.z]).query(P, distance_upper_bound=6); ok = np.isfinite(d); i = np.where(ok, i, 0); side = np.where(ok, np.minimum(side, st.level[i] + .12 + 1.5 * np.maximum(d - st.w[i] - .1, 0)), side); close_by |= ok
    s, x, z, bed, top = ditch_line(); d, i = cKDTree(np.c_[x, z]).query(P, distance_upper_bound=6); ok = np.isfinite(d); i = np.where(ok, i, 0); side = np.where(ok, np.minimum(side, top[i] + .1 + 1.5 * np.maximum(d - .55, 0)), side).reshape(land.h.shape)
    m = close_by.reshape(land.h.shape) & land.planned & np.isnan(land.water) & (land.X < -80); old = land.h[m]; from scipy import ndimage; side = ndimage.gaussian_filter(np.minimum(side, 99.0), 1.6); land.h[m] = np.maximum(old, np.minimum(land.plan_h[m], side[m])); far = np.minimum.reduce([cKDTree(np.c_[q.x, q.z]).query(P)[0] - q.w.mean() for q in (stream("shoulder"), stream("swallow"), stream("ditch"))]).reshape(land.h.shape); ease = smooth(.4, 1.2, far) * m; dry_h = np.where(np.isfinite(land.water), land.water + .3, land.h); land.h = land.h + (ndimage.gaussian_filter(dry_h, 2.0) - land.h) * ease
    a, b = stream("shoulder"), stream("swallow"); pool = np.abs(a.level - POOL) < .005; d = cKDTree(np.c_[a.x[pool], a.z[pool]]).query(P)[0].reshape(land.h.shape) - .6; e = cKDTree(np.c_[b.x, b.z]).query(P)[0].reshape(land.h.shape); dry = np.isnan(land.water); rim = dry & (d < 3.2) & (e > .75); land.h = np.where(rim, np.maximum(land.h, POOL + .16 + .3 * np.clip(d, 0, 1.6) + .05 * land.small), land.h)
    wet = np.where(np.isfinite(land.water) & (land.X < -60) & (land.X > -115) & (land.Z > -115) & (land.Z < -70), land.water, -1e9); from scipy import ndimage; land.h = np.where(dry, np.maximum(land.h, ndimage.maximum_filter(wet, footprint=[[0, 1, 0], [1, 1, 1], [0, 1, 0]]) + .1), land.h)
    s, x, z, bed, top = ditch_line(); d, i = cKDTree(np.c_[x, z]).query(P, distance_upper_bound=4); ok = np.isfinite(d); i = np.where(ok, i, 0); d = np.where(ok, d, 9); lift = (top[i] + .54 - .5 * np.maximum(d - 1.3, 0)) * smooth(.9, 1.4, s[i]) + -99 * (1 - smooth(.9, 1.4, s[i])); rise = (ok & (d > .6) & (d < 2.4) & (s[i] < s[-1] - .3)).reshape(land.h.shape) & np.isnan(land.water); land.h = np.where(rise, np.maximum(land.h, lift.reshape(land.h.shape)), land.h)
    print(f"planned banks given back: {((land.h[m] - old) > .05).sum() * .25:.0f} m2, most {(land.h[m] - old).max():.2f} m")
    a, b = np.array([-88.7, -76.6]), np.array([-87.9, -77.8]); d = b - a; t = np.clip(((land.X - a[0]) * d[0] + (land.Z - a[1]) * d[1]) / (d @ d), 0, 1); e = np.hypot(land.X - a[0] - t * d[0], land.Z - a[1] - t * d[1]); m = (e < 2.4) & np.isnan(land.water); old = land.h[m]; land.h[m] = np.maximum(old, np.minimum(land.plan_h[m], old + .8))
    b = stream("swallow"); d, i = cKDTree(np.c_[b.x, b.z]).query(P, distance_upper_bound=4); ok = np.isfinite(d); i = np.where(ok, i, 0); d = np.where(ok, d, 9) - b.w[i]; hold = b.calm[i] + .74 - .5 * np.maximum(d - 1.4, 0) - .9 * np.maximum(.6 - d, 0); rise = (ok & (d > .15) & (d < 2.2) & (b.s[i] > 2) & (b.s[i] < (b.s[-1] - 1.2 if FALL else 34))).reshape(land.h.shape) & np.isnan(land.water); land.h = np.where(rise, np.maximum(land.h, hold.reshape(land.h.shape)), land.h)
    i = b.nearest(-92.2, -88.6); along = (land.X - b.x[i]) * b.tx[i] + (land.Z - b.z[i]) * b.tz[i]; off = np.abs((land.X - b.x[i]) * b.tz[i] - (land.Z - b.z[i]) * b.tx[i]); ford = (np.abs(along) < .85) & (off < 2.2) & np.isnan(land.water); land.h = np.where(ford, np.minimum(land.h, b.level[i] + .1 + .45 * np.maximum(off - b.w[i], 0)), land.h); from scipy import ndimage; wet = np.where(np.isfinite(land.water) & (np.hypot(land.X + 92.2, land.Z + 88.6) < 5), land.water, -1e9); land.h = np.where(ford, np.maximum(land.h, ndimage.maximum_filter(wet, footprint=[[0, 1, 0], [1, 1, 1], [0, 1, 0]]) + .08), land.h)
    print(f"closing bank: most {(land.h[m] - old).max():.2f} m given back")

LEVELS = {}

def planned(land):
    path = PLANNED + "/shoulder.f32"; land.planned = np.zeros(land.h.shape, bool)
    if not os.path.exists(path): return
    from scipy import ndimage
    j, i = int(round((land.z[0] + 312) * 2)), int(round((land.x[0] + 256) * 2)); full = np.fromfile(path, "<f4").reshape(1153, 1025); inner = np.isfinite(full); share = smooth(0, 4, ndimage.distance_transform_edt(inner) * .5); w = np.s_[j:j + land.h.shape[0], i:i + land.h.shape[1]]
    land.h = np.where(inner[w], land.h * (1 - share[w]) + np.nan_to_num(full[w]) * share[w], land.h); land.planned = share[w] > .5; land.plan_h = np.where(inner[w], np.nan_to_num(full[w]), -1e9); print(f"planned ground: {land.planned.sum() * .25:.0f} m2")

def river(land):
    from scipy import ndimage
    K = KIND; land.h = land.h.astype(float); planned(land); before = land.h.copy(); land.water = np.full(land.h.shape, np.nan); land.shore = np.full(land.h.shape, 99.0); land.free = np.full(land.h.shape, 1e9); land.cut_off = 0; land.ponds = []; land.big, land.small = land.swift(6, 141, 3), land.swift(2.4, 143, 2)
    slip(land, K); terraces(land); bog(land, K, -47, 82, 9.5, 12.5, .35, -1.05, 231); bog(land, K, -115.4, -107.5, 4.4, 3.0, .1, float(land.at(land.h, [-115.4], [-107.5])[0]) - .1, 258); ravine(land, K)
    shelf(land, K, -150, -152, 4.6, 4.0, .3, 261)
    benches(land, K); calm = ndimage.gaussian_filter(land.h, 7); land.steep = np.clip(np.hypot(*np.gradient(calm, .5)), 0, 2.4)
    for name in ("shoulder", "swallow", "rill", "thread", "burn", "beck", "vesper"):
        if name in LINES: carve(land, stream(name), K, 24 if name in ("shoulder", "swallow", "rill", "thread") else 34)
    piers(land, K)
    if SPRING and land.planned.any(): st = stream("shoulder"); y = float(st.level[st.nearest(*TAKEOFF["outlet"])]); x, z = TAKEOFF["pool"]; count = fill(land, K, x, z, y, 6.5, land.planned & ~beyond(land) if FORK else land.planned); land.ponds.append((x, z, round(y, 2), count))
    d, _, w = land.near([(a, b, c, e) for a, b, c, e in OXBOW], 20); base = np.interp(land.Z, [210, 245], [-7.9, -8.6]); m = d < w; land.h = np.where(d < w + 7, np.minimum(land.h, base + np.where(m, -.85 * (1 - (d / np.maximum(w, .1)) ** 2), .0) + np.maximum(d - w, 0) * .42), land.h); land.water = np.where(m, base, land.water); land.kind[m] = K["bog"]
    c = bowl(land, -65.6, -111.4, 3.9, 3.0, .7, 251, .22); land.h = np.where((c < 1.7) & ~(np.isfinite(land.water) & (c > .5)), land.h - 3.4 * (1 - smooth(.25, 1.25, c)), land.h); land.hard = np.where(c < 1.25, 1, land.hard); pond(land, K, 180.6, -212.6, 7.8, 5.2, -.35, 2.4, 241, float(stream('vesper').surface[0])); pond(land, K, 121.5, 80.5, 4.2, 2.6, .3, .8, 243); x, z, y = seat(land, 212, -128, 9, 4.4, 3.2, .8, 1.1, .6); pond(land, K, x, z, 4.4, 3.2, .8, 1.0, 247, y); land.h = land.h.astype(np.float32)
    mire(land, K); land.h = land.h.astype(np.float32); found = trods(land, K, before); silt(land); ditch(land, K) if SPRING and land.planned.any() else None
    marks = np.ones(land.h.shape, bool)
    for line in found.values():
        q = np.array(line, float)[:, [0, 2]]; q = np.vstack([q[k] + (q[k + 1] - q[k]) * t for k in range(len(q) - 1) for t in np.linspace(0, 1, 8)]); u, v = np.round((q[:, 1] - land.z[0]) * 2).astype(int), np.round((q[:, 0] - land.x[0]) * 2).astype(int); m = (u >= 0) & (v >= 0) & (u < marks.shape[0]) & (v < marks.shape[1]); marks[u[m], v[m]] = False
    for q in kettles(): marks[np.hypot(land.X - q["x"], land.Z - q["z"]) < q["r"] + 1] = False
    gate = smooth(1.2, 2.4, ndimage.distance_transform_edt(marks) * .5)
    for name in LINES:
        if name in ("shoulder", "swallow") and not (SPRING and land.planned.any()): continue
        st = stream(name); skip = st.solid > .3
        for f in st.falls: skip |= (st.s > f["lip"] - 2.5) & (st.s < f["foot"] + 2.5)
        LEVELS[name] = st.level; comb(land, st.x, st.z, st.w, name, gate=gate, rough=1.0 if name in ("shoulder", "swallow") else .6, skip=skip)
    if SPRING and land.planned.any(): q = ditch_line(); LEVELS.update(ditch=q[4]); comb(land, q[1], q[2], np.full(len(q[0]), .5), "ditch", 3.4, rough=.45); (close(land), sinkhole(land)) if FORK else tongue(land, q)
    land.h = land.h.astype(np.float32)
    folder = os.environ.get("FORM_ROOT", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Build/Form"))
    if len(found) == len(TRODS) and os.path.isdir(folder): json.dump(found, open(os.path.join(folder, "river-trods.json"), "w")); json.dump(water_file(land), open(os.path.join(folder, "water.json"), "w"))
    gx, gz = np.abs(np.diff(land.h, axis=1, append=land.h[:, -1:])), np.abs(np.diff(land.h, axis=0, append=land.h[-1:])); wall = ndimage.binary_dilation(np.maximum(gx, gz) > .75, iterations=1) & ((np.abs(land.h - before) > .15) | land.planned) & ~getattr(land, "dug", np.zeros(land.h.shape, bool)) & ~np.isfinite(land.water); land.kind[wall] = K["cliff"]; land.hard = np.where(wall, np.maximum(land.hard, .9), land.hard)
    print("river: cells still cut at the search limit", land.cut_off, " ponds", land.ponds)

def ease(land, before):
    from scipy import ndimage
    moved = ndimage.binary_dilation(np.abs(land.h - before) > .03, iterations=2); slope = np.hypot(*np.gradient(land.h.astype(float), .5)); calm = ndimage.gaussian_filter(slope, 1.0); share = np.minimum(ndimage.gaussian_filter(moved.astype(float), 1.2), 1) * smooth(1.7, .9, calm); land.h = (land.h + (ndimage.gaussian_filter(land.h.astype(float), .85) - land.h) * share).astype(np.float32)

def shelf(land, K, x, z, a, b, turn, seed):
    r = bowl(land, x, z, a, b, turn, seed, .16); q = land.at(land.h, x + np.linspace(-a, a, 7) * .7, z + 0 * np.linspace(-1, 1, 7)); level = float(np.percentile(q, 45)); m = 1 - smooth(.8, 1.7, r); land.h = land.h * (1 - m) + (level + .12 * land.swift(3, seed + 1, 2)) * m; land.hard = land.hard * (1 - m); land.kind[r < .9] = K["turf"]

def stones(name):
    st = stream(name); g = np.random.default_rng(911 + sum(map(ord, name))); out = []
    def put(i, u, size, sink=.3):
        w = st.w[i]; off = u * w; t = float(np.clip(st.section(np.array([min(1, abs(u)) * np.sign(u)]), np.array([i]))[0], 0, 9)); base = float(st.surface[i] - t) if abs(u) < 1 else None; dims = (size, size * g.uniform(.5, .8), size * g.uniform(.65, .95))
        out.append(dict(x=float(st.x[i] + st.lx[i] * off), z=float(st.z[i] + st.lz[i] * off), base=base, size=dims, sink=sink, turn=float(g.uniform(0, 6.283)), top=None if base is None else round(base + dims[1] * (1 - sink), 2), surface=round(float(st.surface[i]), 2)))
    big = {"vesper": 1.0, "beck": .8, "burn": .8}.get(name, .5)
    for p, drop in st.steps:
        i = int(p / .25); w = st.w[i]; kind = st.rock[i]
        if any(abs(p - f["lip"]) < 2 or 0 < p - f["lip"] < 3.5 for f in st.falls): continue
        if kind > .3 and drop < 1.6 and g.uniform() < (.95 if kind < .7 else .55):
            u = -1.0
            while u < 1.05: size = g.uniform(.45, 1.05) * big * min(1.3, .6 + .35 * w); put(min(i + int(g.uniform(-1, 3)), len(st.s) - 1), u, size, .38); u += (size * g.uniform(.95, 1.9) + .12) / w
    pos = 2.0
    while pos < st.s[-1] - 1:
        i = int(pos / .25); k = st.rock[i]; near = any(-1 < pos - f["lip"] < 4 for f in st.falls); w = st.w[i]
        if k > .2:
            if not near:
                for _ in range(g.poisson(.9 if k < .7 else .55)): put(i, g.uniform(-1.5, 1.5) if k < .7 else g.uniform(-.95, .95), big * float(np.clip(g.lognormal(-.55, .42), .3, 1.75)), g.uniform(.25, .45))
        elif g.uniform() < .3:
            for _ in range(1 + g.poisson(1.2)): put(min(i + int(g.uniform(0, 6)), len(st.s) - 1), g.uniform(-1.6, 1.6), big * float(np.clip(g.lognormal(-.95, .35), .28, .85)), g.uniform(.3, .5))
        pos += g.uniform(1.2, 2.6)
    return out

AWAY = [(98.14, -92.55), (98.76, -94.45), (99.75, -96.19), (100.97, -97.76), (101.98, -99.61), (101.14, -101.64), (99.41, -102.76), (97.77, -103.83), (95.66, -104.56), (94.0, -103.15), (92.99, -101.38), (91.99, -99.68), (90.46, -98.47), (88.65, -98.42), (86.78, -97.77), (85.32, -96.39), (83.96, -94.91), (82.76, -93.3)]

def aside(x, z, line):
    q = np.asarray(line, float); a, d = q[:-1], np.diff(q, axis=0); t = np.clip(((x - a[:, 0]) * d[:, 0] + (z - a[:, 1]) * d[:, 1]) / np.maximum((d * d).sum(1), 1e-9), 0, 1); return float(np.hypot(a[:, 0] + d[:, 0] * t - x, a[:, 1] + d[:, 1] * t - z).min())

def kettles():
    st = stream("vesper"); c = st.s[st.nearest(92, -107)]; g = np.random.default_rng(4117); out = []
    for _ in range(400):
        if len(out) == 11: break
        i = int((c + g.uniform(-6.5, 6.5)) / .25); r = float(np.clip(g.lognormal(-.45, .35), .35, 1.25)); off = g.choice([-1, 1]) * (st.w[i] + r * g.uniform(.55, 1.0) + 2.6 * g.uniform(0, 1) ** 1.7); x, z = float(st.x[i] + st.lx[i] * off), float(st.z[i] + st.lz[i] * off); gap = [math.hypot(x - q["x"], z - q["z"]) / (r + q["r"]) for q in out]
        if any(v < .82 or 1.0 < v < 1.25 for v in gap) or aside(x, z, AWAY) < r + 2.1: continue
        S = float(st.level[i]); rim = S + 1.6; floor = rim - float(np.clip(r * g.uniform(1.5, 3.2), .7, 3.1)); out.append(dict(x=x, z=z, r=r, rim=rim, floor=floor, water=S if floor < S - .15 else floor + .4 * (rim - floor)))
    return out

def clear(land):
    if hasattr(land, 'free'): land.h = np.minimum(land.h, land.free).astype(np.float32)
    for m in getattr(land, "mires", []): h, k = land.h[m["w"]], land.kind[m["w"]]; h[...] = np.where(m["hold"], m["h"], h); k[...] = np.where(m["hold"] & (m["kind"] == KIND["bog"]), KIND["bog"], k)

def frames():
    out = {}
    for name in LINES:
        st = stream(name); keep = np.zeros(len(st.s), bool); keep[::4] = True
        for p, _ in st.steps: keep |= np.abs(st.s - p) < 1.3
        for f in st.falls: keep |= (st.s > f["lip"] - 1.5) & (st.s < f["foot"] + 2.5)
        keep[-1] = True; out[name] = dict(points=[dict(x=round(float(st.x[i]), 3), z=round(float(st.z[i]), 3), surface=round(float(st.surface[i]), 3), bed=round(float(st.surface[i] - st.depth[i]), 3), left=round(float(st.w[i]), 3), right=round(float(st.w[i]), 3), flow=round(float(st.flow[i]), 3)) for i in np.flatnonzero(keep)],
            joins=JOINS.get(name), falls=[dict(lip=[round(float(np.interp(f["lip"], st.s, q)), 2) for q in (st.x, st.z)] + [round(f["top"], 2)], width=round(2 * f["half"], 2), foot=[round(float(np.interp(f["foot"], st.s, q)), 2) for q in (st.x, st.z)] + [round(f["bottom"], 2)], drop=round(f["top"] - f["bottom"], 2), pool_depth=round(f["pool"], 2), water="free") for f in st.falls])
    if FORK and FALL:
        x, z, bed, half, fx, fz, rock = FALL; st = stream("swallow"); top = round(float(st.surface[-1]), 2); out["swallow"]["falls"].append(dict(lip=[x, z, top], width=round(2 * half, 2), foot=[fx, fz, rock], drop=round(top - rock, 2), pool_depth=0, water="free", into="the swallow hole, water goes underground"))
    return out

COVER = [("Behind the water", 87.9, -71.3, 2.2, "back of the fall, open at both sides"), ("Cold Mouth", -60, 5.2, .9, "spring runs out of a low cave, x -57 to -70"), ("Secret way under the ravine", -61.6, -77, .75, "drip channel across the lowest place"), ("Wedged Stone", 83.6, -55, 3.4, "one block 5.6 by 2.7 m jammed over the stream")]
CROSS = [("Farm Ford", "vesper", 98.7, 51, "ford"), ("Shepherd's Stones", "vesper", 85.4, -29, "stepping stones"), ("Upper stones", "vesper", 89.6, -98, "stepping stones"), ("The Kettles", "vesper", 92, -106, "rock bar between potholes"), ("Thread stones", "thread", 93.2, -101.6, "stones laid in the bed, crag stream path"), ("Stone bridge", "beck", .1, 131, "bridge, two arches, pier in the stream")]

def water_file(land):
    level = {}; out = dict(note="Water of the world, written by river.py with every ground run. Metres, y up. streams: points in order from the spring, surface never rises, left and right are half widths. falls land at foot.", streams=frames(), still=[], covered=[dict(name=n, at=[x, z], roof_above_water=h, note=q) for n, x, z, h, q in COVER], crossings=[], junctions=[], stones=[], hollows=[])
    for x, z, y, count in land.ponds:
        ring = []
        for a in np.linspace(0, 2 * np.pi, 48, endpoint=False):
            r = np.arange(0, 40, .25); q = land.at(np.where(np.isfinite(land.water) & (np.abs(land.water - y) < .06), 1.0, 0.0), x + r * np.cos(a), z + r * np.sin(a)); k = int(np.argmax(q < .5)) if (q < .5).any() else len(r) - 1; ring.append([round(float(x + r[k] * np.cos(a)), 2), round(float(z + r[k] * np.sin(a)), 2)])
        m = np.isfinite(land.water) & (np.abs(land.water - y) < .06) & (np.hypot(land.X - x, land.Z - z) < 30); out["still"].append(dict(at=[x, z], level=y, area=round(float(m.sum()) * .25, 1), deepest=round(float((land.water - land.h)[m].max()), 2) if m.any() else 0, outline=ring, outlet="shoulder" if SPRING and (x, z) == TAKEOFF["pool"] else "vesper" if abs(y - float(stream("vesper").surface[0])) < .1 else "none, closed hollow" if any(q["at"] == (x, z) for q in getattr(land, "mires", [])) else "through the rock"))
    st = stream("shoulder"); i = st.nearest(*TAKEOFF["at"]); out["takeoffs"] = [dict(name=TAKEOFF["name"], stream="shoulder", at=[round(float(st.x[i]), 2), round(float(st.z[i]), 2)], surface=round(float(st.surface[i]), 3), bed=round(float(st.surface[i] - st.depth[i]), 3), flow=TAKEOFF["dry"], flow_storm=TAKEOFF["storm"], stream_before=list(TAKEOFF["before"]), stream_after=list(TAKEOFF["after"]), note="m3/s; pairs are dry night, storm")] if SPRING else []
    if SPRING: s, x, z, bed, top = ditch_line(); out["takeoffs"][0].update(arm="ditch", note="m3/s; pairs are dry night, storm. A board lifted 0.28 m above the sill lets at most about 0.4 through; the rest runs over to the Swallow arm" if not FORK else "m3/s; pairs are dry night, storm. The one sluice stands here; shut, all water leaves the pool by the Swallow"); out["streams"]["ditch"] = dict(name="castle arm", flow_storm=TAKEOFF["storm"], points=[dict(x=round(float(x[i]), 3), z=round(float(z[i]), 3), surface=round(float(top[i]), 3), bed=round(float(bed[i]), 3), left=.5, right=.5, flow=TAKEOFF["dry"]) for i in range(0, len(s), 2)] + [dict(x=round(float(x[-1]), 3), z=round(float(z[-1]), 3), surface=round(float(top[-1]), 3), bed=round(float(bed[-1]), 3), left=.5, right=.5, flow=TAKEOFF["dry"])], joins=None, falls=[], into="castle trough")
    out["bogs"] = []
    for m in getattr(land, "mires", []):
        (x, z), ring = m["at"], []; full = np.zeros(land.h.shape); full[m["w"]] = m["soft"]
        for a in np.linspace(0, 2 * np.pi, 48, endpoint=False): r = np.arange(0, 14, .25); q = land.at(full, x + r * np.cos(a), z + r * np.sin(a)); k = int(np.argmax(q < .5)) if (q < .5).any() else len(r) - 1; ring.append([round(float(x + r[k] * np.cos(a)), 2), round(float(z + r[k] * np.sin(a)), 2)])
        out["bogs"].append(dict(name=MIRE["name"], at=[x, z], level=m["level"], soft=ring, firm=[[round(float(a), 2), round(float(b), 2), round(float(land.at(land.h, [a], [b])[0]), 2)] for a, b in m["firm"]], firm_width=MIRE["wide"], footing="bog: slow, deep footprints, loud; firm strip: turf", water="dark, over peat, 5 to 15 cm", outlet="none"))
    for q in kettles(): a = np.linspace(0, 2 * np.pi, 16, endpoint=False); out["still"].append(dict(at=[round(q["x"], 2), round(q["z"], 2)], level=round(q["water"], 2), area=round(math.pi * q["r"] ** 2, 1), deepest=round(q["water"] - q["floor"], 2), outline=[[round(float(q["x"] + q["r"] * np.cos(b)), 2), round(float(q["z"] + q["r"] * np.sin(b)), 2)] for b in a], outlet="pothole, filled by floods"))
    for n, name, x, z, what in CROSS: st = stream(name); i = st.nearest(x, z); out["crossings"].append(dict(name=n, stream=name, at=[round(float(st.x[i]), 2), round(float(st.z[i]), 2)], what=what, depth=round(float(st.depth[i]), 2), width=round(2 * float(st.w[i]), 2), surface=round(float(st.surface[i]), 2)))
    for a, b in JOINS.items(): st = stream(a); out["junctions"].append(dict(stream=a, into=b, at=[round(float(st.x[-1]), 2), round(float(st.z[-1]), 2)], surface=round(float(st.surface[-1]), 2)))
    for name in LINES: out["stones"] += [dict(stream=name, x=round(q["x"], 2), z=round(q["z"], 2), radius=round((q["size"][0] + q["size"][2]) / 4, 2), top=q["top"], surface=q["surface"]) for q in stones(name) if q["size"][0] > .5]
    from scipy import ndimage
    dent = ndimage.gaussian_filter(land.h, 2.5) - land.h; calm = np.hypot(*np.gradient(ndimage.gaussian_filter(land.h, 1.5), .5)); m = (dent > .02) & (dent < .09) & (calm < .12) & ~np.isfinite(land.water) & (land.hard < .6); peak = m & (dent == ndimage.maximum_filter(dent, 9)); j, i = np.nonzero(peak); o = np.argsort(-dent[j, i])[:400]; out["hollows"] = [[round(float(land.x[i[k]]), 1), round(float(land.z[j[k]]), 1), round(float(dent[j[k], i[k]]), 3)] for k in o]; return out

def check():
    bad = []
    for name in LINES:
        st = stream(name); up = np.diff(st.surface).max(); speed = st.flow / (2 * st.w * st.depth * .62); wet = np.min(st.depth)
        if up > 1e-6: bad.append(f"{name} rises {up:.3f}")
        print(f"{name:9s} {st.s[-1]:6.0f} m  surface {st.surface[0]:.1f} to {st.surface[-1]:.1f}  steps {len(st.steps)}  falls {[round(f['top'] - f['bottom'], 1) for f in st.falls]}  width {2 * st.w.min():.1f}-{2 * st.w.max():.1f}  depth {wet:.2f}-{st.depth.max():.2f}  speed median {np.median(speed):.2f} worst {speed.max():.1f}")
    for a, b in JOINS.items():
        s, t = stream(a), stream(b); i = t.nearest(s.x[-1], s.z[-1]); gap = math.hypot(t.x[i] - s.x[-1], t.z[i] - s.z[-1]); print(f"{a} meets {b}: {gap:.2f} m apart, surfaces {s.surface[-1]:.2f} and {t.surface[i]:.2f}")
    return bad

def calm_lines(path):
    with open(path, "w") as f:
        f.write("x z calm_surface half_width depth, one point every 2 m, no steps in it: use it for valley sides, never the stepped surface\n")
        for name in LINES: st = stream(name); f.write(name + "\n" + "".join("%.2f %.2f %.3f %.2f %.2f\n" % (st.x[i], st.z[i], st.calm[i], st.w[i], st.depth[i]) for i in range(0, len(st.s), 8)) + "\n")

def lines(path):
    with open(path, "w") as f:
        for name in LINES: f.write(name + "\n" + "".join("%g %g %g %g\n" % p[:4] for p in LINES[name]) + "\n")

if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__)); bad = check(); print("faults", bad); lines(os.path.join(here, "../../Build/Form/river-lines.txt")); calm_lines(os.path.join(here, "../../Build/Form/river-calm.txt"))

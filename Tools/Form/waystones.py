import json, math, os, subprocess, sys
import numpy as np

SKIP = ("approach", "inside", "secret", "choke")
CLIMB = ("rooks-well", "dripping-stair", "cleave", "squint", "ice-channel")
HERE = os.path.dirname(os.path.abspath(__file__)); TREAD = 0.42

def spots(mesh, ways, hit, out, least=0.45):
    subprocess.run([sys.executable, f"{HERE}/steps.py", mesh, ways, hit, out], check=True, stdout=subprocess.DEVNULL)
    return [q for r in json.load(open(out + ".walk")) if r["kind"] not in SKIP and r["id"] not in CLIMB for q in ({**s, "id": r["id"]} for s in r["steps"]) if least < q["high"] - q["low"] < 3.2]

class Built:
    def __init__(self, mesh):
        n, m = map(int, np.fromfile(mesh, "<u4", 2, offset=4)); P = np.memmap(mesh, "<f8", "r", 12, (n, 3)); F = np.memmap(mesh, "<i4", "r", 12 + 24 * n, (m, 3)); K = np.memmap(mesh, "u1", "r", 12 + 24 * n + 12 * m, (m,)); T = np.memmap(mesh, "u1", "r", 12 + 24 * n + 13 * m, (4 * m,)).view("<i4") if (12 + 24 * n + 13 * m) % 4 == 0 else np.frombuffer(np.memmap(mesh, "u1", "r", 12 + 24 * n + 13 * m, (4 * m,)).tobytes(), "<i4")
        own = {int(r.split()[1]) for r in open(mesh[:-5] + ".names") if r.startswith("tag") and "way stone/" in r}
        i = np.flatnonzero((K >= 18) & ~np.isin(K, (26, 28, 255)) & ~np.isin(T, list(own))); q = P[F[i]]; self.lo, self.hi = q.min(1), q.max(1); q = P[F[np.flatnonzero(np.isin(T, list(own)))]]; self.lo, self.hi = np.r_[self.lo, q.min(1)], np.r_[self.hi, q.max(1)]
    def near(self, lo, hi): return bool(((self.lo <= hi) & (self.hi >= lo)).all(1).any())

def shape(q, rng, c, d, side, front, back, wide, top, thick, taper):
    from manifold3d import Manifold
    lean, tip = math.tan(math.radians(rng.uniform(2, 5))) * rng.choice([-1, 1]), math.tan(math.radians(rng.uniform(1, 4))); pts = []
    ring = [(-1, 0.12), (-0.62, 0), (0.1, 0.05), (0.7, 0), (1, 0.2), (0.93, 0.62), (1, 1), (0.2, 1), (-0.95, 1), (-1.04, 0.55)]
    for u, v in ring:
        u *= wide * rng.uniform(0.84, 1.1); v = front + (back - front) * v + rng.uniform(-0.05, 0.05); y = top + max(-0.05, min(0.05, u * lean)) + (v - front) * tip * 0.3
        for h, w in ((y, 1.0), (y - thick * rng.uniform(0.45, 0.6), 1.05), (y - thick, 1.0 + taper)): p = c + side * u * w - d * (v if v > front + 0.2 else v - 0.03 * (h < y) - taper * 0.25 * (h <= y - thick)); pts.append([p[0], h, p[1]])
    return Manifold.hull_points(np.array(pts, np.float32))

def treads(rows, mesh, most=0.33):
    built = Built(mesh); add, cut = [], []
    for q in rows:
        rng = np.random.default_rng(int(abs(q["at"][0] * 97 + q["at"][1] * 31) * 10)); a = np.array(q["at"], float); d = np.array(q["down"], float); d /= np.hypot(*d); side = np.array([-d[1], d[0]]); rise = q["high"] - q["low"]; k = math.ceil(rise / most)
        far = a - d * (TREAD * k + 0.3); room = np.array([[*(p + side * s)] for p in (a, far) for s in (-1.1, 1.1)]); lo, hi = np.r_[room.min(0)[0], q["low"] - 0.1, room.min(0)[1]], np.r_[room.max(0)[0], q["high"] + 1.5, room.max(0)[1]]
        if not built.near(lo, hi):
            for i in range(1, k):
                w = math.radians(rng.uniform(-9, 9)); e = np.array([d[0] * math.cos(w) - d[1] * math.sin(w), d[0] * math.sin(w) + d[1] * math.cos(w)]); f = np.array([-e[1], e[0]])
                cut.append((shape(q, rng, a + side * rng.uniform(-0.14, 0.14), e, f, -0.25, TREAD * i - 0.02, rng.uniform(0.9, 1.15), q["high"] + 0.9, 0.9 + rise * (k - i) / k, -0.27), q["id"], q["low"] + rise * i / k, a))
        else:
            for i in range(1, k): top = q["high"] - rise * i / k; last = i == k - 1; c = a + side * rng.uniform(-0.1, 0.1); add.append((shape(q, rng, c, d, side, -(TREAD * i - 0.08), 0.3, rng.uniform(0.55, 0.8), top, rise / k + 0.85, 0.12 if last else 0.0), q["id"], top, a))
    return add, cut
def covers(out, across=1.35, along=0.6):
    from manifold3d import Manifold
    got, seen = [], []
    for r in json.load(open(out + ".walk")):
        if r["id"] != "west-road": continue
        for q in r["steps"]:
            c = np.array(q["at"]) + np.array(q["down"]) * 0.34
            if not 0.18 < q["high"] - q["low"] < 0.7 or any(np.hypot(*(c - s)) < 1.2 for s in seen): continue
            seen.append(c); d = np.array(q["down"]); side = np.array([-d[1], d[0]]); pts = [[*(c + side * u * across + d * v * along), h] for u in (-1, 1) for v in (-1, 1) for h in (q["high"] - 0.2, q["high"] + 0.01)]
            got.append((Manifold.hull_points(np.array([[x, h, z] for x, z, h in pts], np.float32)), "west-road cover", q["high"], c))
    return got

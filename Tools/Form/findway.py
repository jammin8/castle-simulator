import array, heapq, json, math, os, sys
W, H = 1025, 1153
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Build/Form")
STEPS = [(1, 0), (0, 1), (-1, 0), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1), (2, 1), (1, 2), (-2, 1), (-1, 2), (2, -1), (1, -2), (-2, -1), (-1, -2)]

class Land:
    def __init__(self, path):
        self.g = array.array("f"); self.g.frombytes(open(path, "rb").read()); self.m = {}; self.wet = {}
        for s in json.load(open(ROOT + "/water.json"))["streams"].values():
            for q in s["points"]:
                r = max(q["left"], q["right"]); d = q["surface"] - q["bed"]
                for j in range(-int(r) - 1, int(r) + 2):
                    for i in range(-int(r) - 1, int(r) + 2):
                        if i * i + j * j <= r * r + 0.6: k = (round(q["x"]) + i, round(q["z"]) + j); self.wet[k] = max(self.wet.get(k, 0), d)
    def y(self, x, z):
        k = (x, z)
        if k not in self.m:
            c, r, s, w = int((x + 256) * 2), int((z + 312) * 2), 0, 0
            for b in (-1, 0, 1):
                for a in (-1, 0, 1):
                    if 0 <= c + a < W and 0 <= r + b < H: q = 4 if a == b == 0 else 2 if a == 0 or b == 0 else 1; s += q * self.g[(r + b) * W + c + a]; w += q
            self.m[k] = s / w
        return self.m[k]
    def slope(self, x, z): return (self.y(x + 1, z) - self.y(x - 1, z)) / 2, (self.y(x, z + 1) - self.y(x, z - 1)) / 2
    def find(self, a, b, pad=45, most=1.0, easy=0.6):
        x0, x1, z0, z1 = max(-254, min(a[0], b[0]) - pad), min(254, max(a[0], b[0]) + pad), max(-310, min(a[1], b[1]) - pad), min(262, max(a[1], b[1]) + pad)
        best, via, heap = {a: 0.0}, {}, [(0.0, a)]
        while heap:
            d, p = heapq.heappop(heap)
            if d > best[p]: continue
            if p == b: break
            for s in STEPS:
                q = (p[0] + s[0], p[1] + s[1])
                if not (x0 <= q[0] <= x1 and z0 <= q[1] <= z1): continue
                l = math.hypot(*s); r = (self.y(*q) - self.y(*p)) / l; g = self.slope(*q); c = abs(g[0] * s[1] - g[1] * s[0]) / l; t = math.hypot(r, c); deep = self.wet.get(q, 0)
                if t > most or deep > 0.9: continue
                e = d + l * (1 + 3 * abs(r) + 2.5 * c ** 1.5 + 10 * max(0, t - easy) + 4 * deep + (0.4 if deep else 0))
                if e < best.get(q, 1e9): best[q] = e; via[q] = p; heapq.heappush(heap, (e, q))
        if b not in via: return None
        p = [b]
        while p[-1] != a: p.append(via[p[-1]])
        return p[::-1]

def thin(p, off=1.6):
    if len(p) < 3: return p
    a, b = p[0], p[-1]; l = math.dist(a[:2], b[:2]) or 1e-6
    def gap(q):
        t = max(0, min(1, ((q[0] - a[0]) * (b[0] - a[0]) + (q[1] - a[1]) * (b[1] - a[1])) / l / l))
        return max(math.dist(q[:2], (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)), abs(q[2] - a[2] - (b[2] - a[2]) * t))
    k = max(range(1, len(p) - 1), key=lambda i: gap(p[i]))
    return [a, b] if gap(p[k]) < off else thin(p[:k + 1], off)[:-1] + thin(p[k:], off)

if __name__ == "__main__":
    land = Land(sys.argv[1])
    for job in sys.argv[2:]:
        name, spots = job.split(":"); spots = [tuple(map(int, s.split(","))) for s in spots.split(";")]; line = []
        for a, b in zip(spots, spots[1:]):
            p = land.find(a, b)
            if p is None: print(name, "NO WAY", a, b); line = None; break
            line += p if not line else p[1:]
        if not line: continue
        q = [(x, z, round(land.y(x, z), 1)) for x, z in line]; g = [(abs(b[2] - a[2]) / math.dist(a[:2], b[:2]), a) for a, b in zip(q, q[1:])]
        tilt = max((math.hypot(*land.slope(x, z)), (x, z)) for x, z, _ in q)
        print("%s %.0f m, steepest %.0f%% at %s, side slope %.0f%% at %s" % (name, sum(math.dist(a[:2], b[:2]) for a, b in zip(q, q[1:])), max(g)[0] * 100, max(g)[1][:2], tilt[0] * 100, tilt[1]))
        print("  ", json.dumps([list(v) for v in thin(q)]))

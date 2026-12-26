import json, math, sys
import numpy as np
from manifold3d import Manifold, Mesh64, OpType

EPS = 2e-5


def load(path):
    raw = open(path + ".vmsh", "rb").read()
    nv, nt = np.frombuffer(raw, "<u4", 2, 4)
    p = np.frombuffer(raw, "<f8", 3 * nv, 12).reshape(-1, 3)
    t = np.frombuffer(raw, "<i4", 3 * nt, 12 + 24 * nv).reshape(-1, 3)
    kind_end = 12 + 24 * nv + 12 * nt + nt
    tag = np.frombuffer(raw, "<i4", nt, kind_end)
    names = {int(l.split()[1]): l.split()[2] for l in open(path + ".names") if l.startswith("tag")}
    return p, t, tag, names


def solid(points, faces): return Manifold(Mesh64(np.asarray(points, float), np.asarray(faces, np.uint64)))


def pose(x, y, z, a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s, x], [0, 1, 0, y], [-s, 0, c, z]])


def around(m, *more, gap=0.1):
    b = m.bounding_box()
    return [b[k] - gap for k in range(3)] + [b[k] + gap for k in range(3, 6)]


def box(b): return Manifold.cube((b[3] - b[0], b[4] - b[1], b[5] - b[2])).translate(tuple(b[:3]))


class Test:
    def __init__(self, path):
        self.p, self.t, self.tag, self.names = load(path)
        self.world = solid(self.p, self.t)
        self.rows = [l.split() for l in open(path + ".places")]
        self.gates = [(r[1], [float(v) for v in r[2:9]]) for r in self.rows if r[0] == "gate"]
        self.groups, self.still = {}, []
        for c in json.load(open(path + ".copies")):
            q = c["name"].split("/")
            moves = q[0] == "opening" and len(q) > 2 and (q[1] in ("13", "23", "24") or q[2] in ("leaf", "inner", "grille", "bar", "innerbar", "rope", "lid") or q[2].startswith("drum")) and "pintle" not in q
            if not moves and q[0] in ("opening", "gate"):
                for f in c["frames"]: self.still.append((c["name"], solid(np.array(c["points"], float) * f[5], c["faces"]).transform(pose(*f[:4]))))
            if q[0] != "opening" or c["name"].count("/") < 2: continue
            if q[2] == "inner" and q[3] == "bar": key = f"{q[1]}/bar/inner"
            elif q[2] in ("leaf", "inner"): key = "/".join(q[1:4] if q[3] in ("left", "right") else [q[1], q[2], "one"]) + ("/fold" if len(q) > 4 and q[4] == "fold" else "")
            elif q[2] == "grille": key = q[1] + "/grille"
            else: key = "/".join(q[1:])
            for f in c["frames"]: self.groups.setdefault(key, []).append((c["name"], np.array(c["points"], float) * f[5], c["faces"], f))
        for key in [k for k in self.groups if k.startswith("17/")]: del self.groups[key]
        self.bad, self.more, self.up = 0, 0, 0.0

    def near(self, x, z): return min(self.gates, key=lambda g: (g[1][0] - x) ** 2 + (g[1][2] - z) ** 2)

    def body(self, key):
        return Manifold.batch_boolean([solid(p, f) for _, p, f, _ in self.groups[key]], OpType.Add)

    def owner(self, m):
        b = m.bounding_box(); c = np.array([(b[k] + b[k + 3]) / 2 for k in range(3)])
        q = self.p[self.t]; lo, hi = q.min(1), q.max(1)
        for name, body in self.still:
            if (body ^ m).volume() > 0.5 * m.volume(): return name
        s = np.where(((lo <= np.array(b[3:]) + 0.01) & (hi >= np.array(b[:3]) - 0.01)).all(1))[0]
        if not len(s): return "?"
        d = np.linalg.norm(q[s].mean(1) - c, axis=1)
        return self.names.get(int(self.tag[s[np.argmin(d)]]), "?")

    def say(self, key, what, hits, total):
        if not hits: print(f"{key:28s} {what:34s} free, {total} poses"); return
        self.bad += 1
        at, m = max(hits, key=lambda h: h[1].volume())
        b = m.bounding_box()
        print(f"{key:28s} {what:34s} CONTACT in {len(hits)} of {total}, from {hits[0][0]}; worst {at}: {m.volume() * 1000:.2f} l at {[round((b[k] + b[k + 3]) / 2, 2) for k in range(3)]} size {[round(b[k + 3] - b[k], 2) for k in range(3)]} {self.owner(m)}")
        for q in sorted(m.decompose(), key=lambda q: -q.volume())[:self.more]:
            c = q.bounding_box(); print("      ", f"{q.volume() * 1000:.2f} l", [round((c[k] + c[k + 3]) / 2, 2) for k in range(3)], [round(c[k + 3] - c[k], 2) for k in range(3)], self.owner(q))

    def travel(self, key, what, poses, grow=0.0, pin=None):
        m, word = self.body(key), key
        if grow:
            c = [Manifold.cube((2 * grow,) * 3, True)]
            m = Manifold.batch_boolean([solid(p, f).hull().minkowski_sum(c[0]) for _, p, f, _ in self.groups[word]], OpType.Add)
        shots = [(n, m.transform(q).translate((0, self.up, 0))) for n, q in poses]
        lows = np.array([s.bounding_box() for _, s in shots])
        lo, hi = lows[:, :3].min(0) - 0.05, lows[:, 3:].max(0) + 0.05
        near = self.world ^ box(list(lo) + list(hi))
        for _, q in self.still:
            b = np.array(q.bounding_box())
            if (b[:3] < hi).all() and (b[3:] > lo).all(): near = near + q
        if pin: near = near - Manifold.cylinder(40, 0.1, 0.1, 16).rotate((-90, 0, 0)).translate((pin[0], lows[:, 1].min() - 1, pin[1]))
        hits = [(n, near ^ s) for n, s in shots]
        self.say(word, what, [(n, h) for n, h in hits if h.volume() > EPS], len(shots))

    def leaf(self, key, grow=0.0, full=90):
        first = self.groups[key][0]
        x, y, z, a0 = first[3][:4]
        name, g = self.near(x, z)
        out = np.array(g[3:5]); right = np.array([out[1], -out[0]])
        pts = np.concatenate([p for _, p, _, _ in self.groups[key]])
        c = pts.mean(0)
        flat = lambda b: np.array([c[0] * math.cos(b) + c[2] * math.sin(b), -c[0] * math.sin(b) + c[2] * math.cos(b)])
        turn = 1 if flat(0.3) @ out < flat(-0.3) @ out else -1
        fold = key + "/fold"
        steps = range(0, full + 1, 5)
        if fold in self.groups:
            fx, fy, fz, f0 = self.groups[fold][0][3][:4]
            u = np.array([fx - x, fz - z])
            back = lambda b: np.array([u[0] * math.cos(b) + u[1] * math.sin(b), -u[0] * math.sin(b) + u[1] * math.cos(b)])
            home = back(-a0)
            self.travel(fold, "folds in 0-180", [(f"{d} deg", pose(x + home[0], fy, z + home[1], turn * math.radians(d))) for d in range(0, 181, 10)], grow)
            ride = []
            for d in steps:
                b = turn * math.radians(d)
                r = np.array([home[0] * math.cos(b) + home[1] * math.sin(b), -home[0] * math.sin(b) + home[1] * math.cos(b)])
                ride.append((f"{d} deg", pose(x + r[0], fy, z + r[1], b + turn * math.pi)))
            self.travel(fold, f"rides open 0-{full}", ride, grow)
        self.travel(key, f"opens 0-{full} ({name})", [(f"{d} deg", pose(x, y, z, turn * math.radians(d))) for d in steps], grow, (x, z))

    def grille(self, key, grow=0.0):
        x, y, z = self.groups[key][0][3][:3]
        row = min((r for r in self.rows if r[0] == "portcullis"), key=lambda r: (float(r[2]) - x) ** 2 + (float(r[4]) - z) ** 2)
        low = float(row[3])
        stops = np.arange(low, y + 1e-6, 0.2).tolist() + [y]
        self.travel(key, f"lifts {y - low:.2f} m", [(f"{v - low:.2f} m", pose(x, v, z, 0)) for v in stops], grow)

    def rest(self, keys):
        for key in keys:
            hits = []
            for name, p, f, (x, y, z, a, tilt, size) in self.groups[key]:
                m = solid(p, f).transform(pose(x, y, z, a))
                h = (self.world ^ box(around(m))) ^ m
                if h.volume() > EPS: hits.append((name, h))
            if hits: self.say(key, "at rest", hits, len(self.groups[key]))


def main(path, only=(), grow=0.0, more=0, up=0.0):
    t = Test(path)
    t.up = up
    t.more = more
    inside = lambda k: any((t.p[:, 0].min() < f[0] < t.p[:, 0].max()) for _, _, _, f in t.groups[k])
    keys = sorted((k for k in t.groups if not only or k.split("/")[0] in only), key=lambda k: (int(k.split("/")[0]), k))
    others = []
    for k in keys:
        q = k.split("/")
        if k.endswith("/fold"): continue
        if len(q) == 3 and q[1] in ("leaf", "inner"): t.leaf(k, grow)
        elif q[1] == "grille": t.grille(k, grow)
        else: others.append(k)
    t.rest(others)
    print("travel tests with contact:", t.bad)


if __name__ == "__main__":
    main(sys.argv[1], set(sys.argv[2].split(",")) if len(sys.argv) > 2 and sys.argv[2] else (), float(sys.argv[3]) if len(sys.argv) > 3 else 0.0, int(sys.argv[4]) if len(sys.argv) > 4 else 0, float(sys.argv[5]) if len(sys.argv) > 5 else 0.0)

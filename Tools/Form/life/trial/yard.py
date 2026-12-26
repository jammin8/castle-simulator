import collections, json, math, os, sys, time, traceback
from contextlib import contextmanager
import numpy as np
import manifold3d as m3
from manifold3d import Manifold, Mesh64
from scipy import ndimage, sparse
from scipy.optimize import linprog
from scipy.sparse import csgraph
from scipy.spatial import ConvexHull
HERE = os.path.dirname(os.path.abspath(__file__))
for q in (HERE, HERE[:HERE.index("Tools/Form") + 10]):
    if q not in sys.path:
        sys.path.insert(0, q)
import kit
from kit import TAU, rx, ry, rz, seeded

BOX = tuple(float(q) for q in os.environ.get("LIFE_BOX", "-66,68,-116,14").split(","))
CELL = 0.1
ARRIVE = {"hall", "guard_hall", "dormitory", "Keep_door_leaf", "barracks_men's_door", "barracks_yard_door", "barracks_loft_door", "old_hall_door", "old_hall_door_2", "guest_house_door", "guest_house_door_2", "pass_lodging_door"}


def read(path):
    with open(path, "rb") as f:
        assert f.read(4) == b"VMSH"
        nv, nt = (int(q) for q in np.fromfile(f, "<u4", 2))
        return np.fromfile(f, "<f8", 3 * nv).reshape(-1, 3), np.fromfile(f, "<i4", 3 * nt).reshape(-1, 3), np.fromfile(f, "u1", nt), np.fromfile(f, "<i4", nt)


def closed(p, t, box, deep=-70.0, weld=False):
    x0, x1, z0, z1 = box
    x, z = p[:, 0][t], p[:, 2][t]
    keep = (x.max(1) > x0 - 0.6) & (x.min(1) < x1 + 0.6) & (z.max(1) > z0 - 0.6) & (z.min(1) < z1 + 0.6)
    t = t[keep]
    if weld:
        q, back = np.unique(np.round(p[t].reshape(-1, 3), 6), axis=0, return_inverse=True)
        t = back.reshape(-1, 3)
    else:
        used = np.zeros(len(p), bool)
        used[t.ravel()] = True
        q, t = p[used], (np.cumsum(used) - 1)[t]
    good = (t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 2] != t[:, 0])
    t = t[good]
    a, b = t.ravel(), t[:, [1, 2, 0]].ravel()
    n = len(q)
    key, twin = a.astype(np.int64) * n + b, b.astype(np.int64) * n + a
    key.sort()
    twin.sort()
    at = np.minimum(np.searchsorted(twin, key), len(twin) - 1)
    alone = key[twin[at] != key]
    double = key[1:][key[1:] == key[:-1]]
    if len(double):
        names, count = np.unique(np.r_[key, twin], return_inverse=True)
        sign = np.bincount(count[:len(key)], minlength=len(names)) - np.bincount(count[len(key):], minlength=len(names))
        alone = np.repeat(names, np.maximum(sign, 0))
    left = alone
    go = collections.defaultdict(list)
    for k in left:
        go[int(k // n)].append(int(k % n))
    P, T, at = [q], [t], n
    loops = 0
    while go:
        first = next(iter(go))
        line, here = [first], first
        while True:
            out = go[here]
            nxt = out.pop()
            if not out:
                del go[here]
            if nxt == first:
                break
            line.append(nxt)
            here = nxt
        line = np.array(line)
        m = len(line)
        low = q[line] * (1, 0, 1) + (0, deep, 0)
        P += [low, low.mean(0)[None]]
        i, j = np.arange(m), (np.arange(m) + 1) % m
        T += [np.c_[line[j], line[i], at + i], np.c_[line[j], at + i, at + j], np.c_[at + j, at + i, np.full(m, at + m)]]
        at += m + 1
        loops += 1
    return np.concatenate(P), np.concatenate(T), keep.nonzero()[0][good], loops


def rays_down(p, t, xs, zs):
    step = xs[1] - xs[0]
    H = np.full(len(xs) * len(zs), -99.0)
    a, b, c = (p[t[:, k]] for k in range(3))
    det = (b[:, 0] - a[:, 0]) * (c[:, 2] - a[:, 2]) - (b[:, 2] - a[:, 2]) * (c[:, 0] - a[:, 0])
    up = det < -1e-12
    a, b, c, det = a[up], b[up], c[up], det[up]
    lo, hi = np.minimum(np.minimum(a, b), c), np.maximum(np.maximum(a, b), c)
    i0, i1 = np.ceil((lo[:, 0] - xs[0]) / step - 1e-9).astype(int), np.floor((hi[:, 0] - xs[0]) / step + 1e-9).astype(int)
    j0, j1 = np.ceil((lo[:, 2] - zs[0]) / step - 1e-9).astype(int), np.floor((hi[:, 2] - zs[0]) / step + 1e-9).astype(int)
    i0, j0, i1, j1 = np.maximum(i0, 0), np.maximum(j0, 0), np.minimum(i1, len(xs) - 1), np.minimum(j1, len(zs) - 1)
    ni, nj = i1 - i0 + 1, j1 - j0 + 1
    ok = (ni > 0) & (nj > 0)
    for key in np.unique(ni[ok] * 100000 + nj[ok]):
        w, h = int(key // 100000), int(key % 100000)
        k = np.flatnonzero(ok & (ni == w) & (nj == h))
        for part in np.array_split(k, max(1, len(k) * w * h // 4000000)):
            di, dj = np.meshgrid(np.arange(w), np.arange(h))
            I, J = i0[part][:, None] + di.ravel(), j0[part][:, None] + dj.ravel()
            x, z = xs[I], zs[J]
            A, B, C, D = (q[part][:, None] if q.ndim == 1 else q[part][:, None, :] for q in (a, b, c, det))
            v = ((x - A[..., 0]) * (C[..., 2] - A[..., 2]) - (z - A[..., 2]) * (C[..., 0] - A[..., 0])) / D
            w2 = ((B[..., 0] - A[..., 0]) * (z - A[..., 2]) - (B[..., 2] - A[..., 2]) * (x - A[..., 0])) / D
            hit = (v >= -1e-9) & (w2 >= -1e-9) & (v + w2 <= 1 + 1e-9)
            y = A[..., 1] + v * (B[..., 1] - A[..., 1]) + w2 * (C[..., 1] - A[..., 1])
            np.maximum.at(H, (J * len(xs) + I)[hit], y[hit])
    return H.reshape(len(zs), len(xs))


def hull2(p):
    p = np.unique(np.round(p, 5), axis=0)
    try:
        return p[ConvexHull(p).vertices]
    except Exception:
        a, b = p.min(0) - 0.01, p.max(0) + 0.01
        return np.array([a, (b[0], a[1]), b, (a[0], b[1])])


def apart(a, b, gap=0.0):
    for p, q in ((a, b), (b, a)):
        e = np.roll(p, -1, 0) - p
        n = np.c_[e[:, 1], -e[:, 0]]
        n /= np.maximum(np.linalg.norm(n, axis=1), 1e-9)[:, None]
        if np.any((q @ n.T).min(0) - np.einsum("ij,ij->i", p, n) > gap - 1e-9):
            return True
    return False


def angles(M):
    size = np.linalg.norm(M[:, 0])
    R = M / size
    tilt = math.asin(max(-1, min(1, -R[1, 2])))
    return math.atan2(R[0, 2], R[2, 2]), tilt, size, math.atan2(R[1, 0], R[1, 1])


def matrix(turn, tilt=0.0, size=1.0, roll=0.0):
    return ry(turn) @ rx(tilt) @ rz(roll) * size


STOCK = {"cask", "barrel", "pallet", "sacks", "firewood", "hurdle", "rail", "arrows", "stones", "crate", "bale", "bench", "table", "pavise", "hay", "cart", "trough"}
UP = {"firewood", "table", "privy", "cauldron", "oilpot", "oven", "grindstone", "chest", "henhut", "anvil", "tub", "bucket", "barrel", "cask", "crate", "shelf", "jar", "pot", "ware", "brazier", "candles", "chair", "bed", "loom", "lectern", "bench", "stool", "trough", "banker", "tent", "block", "crane", "hides", "saddles", "bale"}
HUNG = {"bracket", "ropehung"}


ROUND = {"barrel", "tub", "bucket", "jar", "basket", "arrows", "stones", "stool", "pot"}


def alike(base, a, b):
    turn, size, tilt = (0.05, 0.015, 0.03) if base in STOCK else (0.215, 0.063, 0.145)
    return abs((a[0] - b[0] + math.pi) % TAU - math.pi) < turn and abs(a[2] / b[2] - 1) < size and abs(a[1] - b[1]) < tilt


class Form:
    def __init__(s, name, variant):
        facts = kit.SHAPES[name]
        s.base = facts.get("base", name)
        q = kit.make(s.base, variant, kit.NEAR)
        s.name, s.variant, s.solid, s.p, s.f, s.stuff = name, variant, q["solid"], q["p"], q["f"], q["stuff"]
        s.R, s.t = facts.get("turned", np.eye(3)), np.zeros(3)
        if "base" in facts:
            p = s.p @ s.R.T
            s.t = -np.array([(p[:, 0].min() + p[:, 0].max()) / 2, p[:, 1].min(), (p[:, 2].min() + p[:, 2].max()) / 2])
            s.p = p + s.t
            s.solid = s.solid.transform(np.c_[s.R, s.t])
        s.lo, s.hi = s.p.min(0), s.p.max(0)
        h = np.asarray(s.solid.hull().to_mesh64().vert_properties)[:, :3]
        s.hull = h
        s.high = float(s.hi[1])
        e = h[h[:, 1] < s.lo[1] + max(0.03, min(0.25, 0.3 * (s.hi[1] - s.lo[1])))]
        s.feet = e if len(e) > 2 else h
        s.mass = s.solid.volume()
        s.com = np.array([(s.lo[0] + s.hi[0]) / 2, s.lo[1] + 0.4 * (s.hi[1] - s.lo[1]), (s.lo[2] + s.hi[2]) / 2])
        if len(s.feet) > 2 and np.ptp(s.feet[:, 0]) > 0.02 and np.ptp(s.feet[:, 2]) > 0.02:
            k = hull2(s.feet[:, [0, 2]]).mean(0)
            s.com[[0, 2]] = 0.5 * s.com[[0, 2]] + 0.5 * k


class Put:
    __slots__ = ("form", "M", "o", "poly", "y0", "y1", "group", "on", "solid", "mode", "index", "note")

    def world(s, p):
        return np.asarray(p, float) @ s.M.T + s.o

    def frame(s):
        turn, tilt, size, roll = angles(s.M @ s.form.R)
        return [*map(float, s.o + s.M @ s.form.t), turn, tilt, size, roll]


OVER = (("crown road", 0.7), ("pass road", 0.7), ("cross road west", 0.2), ("north path", 0.2), ("west road", 0.4), ("east road", 0.4), ("cross road east", 0.4), ("front road", 0.4), ("terrace road", 0.4))


class Yard:
    def __init__(s, path, talk=True):
        t0 = time.time()
        s.path, s.talk = path, talk
        p, t, kind, tag = read(path)
        s.names, s.kinds = {}, {}
        for line in open(path[:-5] + ".names"):
            a = line.split()
            if a[0] == "tag":
                s.names[int(a[1])] = " ".join(a[2:])
            else:
                s.kinds[int(a[1])] = a[2]
        x0, x1, z0, z1 = BOX
        q, f, own, loops = closed(p, t, BOX)
        s.p, s.f = q, f[:len(own)]
        s.firm = ~np.isin(tag[own], [i for i, n in s.names.items() if "loose_stone" in n])
        s.region, s.core, s.solid = BOX, None, None
        s.blocks, s.kin = {}, {}
        s.say(f"closed {loops} loops, {len(own)} triangles, {time.time() - t0:.1f} s")
        s.places, s.ways = [], []
        for line in open(path[:-5] + ".places"):
            a = line.split()
            if len(a) >= 10:
                s.places.append(dict(what=a[0], name=a[1], at=np.array(a[2:5], float), face=np.array(a[5:7], float), size=np.array(a[7:9], float), part=a[9]))
        if os.path.exists(path[:-5] + ".ways"):
            for line in open(path[:-5] + ".ways"):
                a = line.split()
                if len(a) > 3 and "outlet" not in a[0]:
                    line = [[float(v) for v in q.split(",")] for q in a[2:]]
                    s.ways.append(dict(name=a[0], part=a[1], line=np.array([(q + [1.0, 2.0])[:5] if len(q) == 3 else (q + [2.0])[:5] for q in line])))
        foot = {w["name"]: w["line"] for w in s.ways if w["name"].startswith("ward_to_wall")}
        for q in s.places:
            if q["what"] == "stair" and q["name"] in foot:
                d = foot[q["name"]][0] - foot[q["name"]][1]
                q["face"] = d[[0, 2]] / max(1e-6, np.hypot(d[0], d[2]))
        s.tiles, s.puts, s.near, s.forms = {}, [], collections.defaultdict(list), {}
        s.groups, s.group_now, s.failed, s.keep = [], None, collections.Counter(), collections.defaultdict(list)
        s.guards, s.bare = [], []
        rim = collections.defaultdict(list)
        for q in s.places:
            if q["what"] == "walk" and q["name"].startswith("wall_") and int(q["name"][5:].split("/")[0]) < 7:
                rim[q["name"].split("/")[0]].append((int(q["name"].split("/")[1]), q["at"][0], q["at"][2]))
        s.rim = np.array([(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t) for line in rim.values() for a, b in zip(sorted(line), sorted(line)[1:] + [sorted(line)[-1]]) for t in np.linspace(0, 1, 8)] or [(999.0, 999.0)])
        cote = s.by("hay cote", what="room")
        s.cote = cote["at"][[0, 2]] if cote is not None else np.array([999.0, 999.0])
        line = sorted([(q["at"][0], q["at"][2] + 1.0) for q in s.places if q["what"] == "walk" and q["name"].startswith("wall_6/")])
        s.edge = np.array(line if len(line) > 1 else [(-60, -44.0), (60, -44.0)], float)
        s.r = seeded("yard", "all")
        s.paint(p, t, tag)
        s.earth(p, t, kind)
        s.guard()
        s.arrivals()
        s.stream()
        s.survey()
        s.say(f"yard ready: {len(s.f)} triangles, {len(s.places)} places, {len(s.guards)} kept clear, {time.time() - t0:.1f} s")

    def why(s, *names):
        for n in names:
            q = {k.split(": ", 1)[1]: v for k, v in s.failed.items() if k.startswith(n + ": ") and v > 0}
            s.say(f"   {n} failed:", ", ".join(f"{k} {v}" for k, v in sorted(q.items(), key=lambda e: -e[1])[:9]))

    def say(s, *a):
        if s.talk:
            print(*a, flush=True)

    def paint(s, p, t, tag):
        x0, x1, z0, z1 = BOX
        s.road = np.zeros((int((z1 - z0) / CELL), int((x1 - x0) / CELL)), np.uint8)
        for word, bit in (("paving", 1), ("drain", 2), ("ramp/", 4)):
            want = np.array([i for i, n in s.names.items() if (n.startswith("yard/") or word == "ramp/" and n.startswith(word)) and word in n and not (word == "paving" and any(e in n for e in ("path", "apron", "terrace", "front", "pass")))])
            q = p[t[np.isin(tag, want)]][:, :, [0, 2]]
            n = np.maximum(2, np.ceil(np.max(np.linalg.norm(q - np.roll(q, 1, 1), axis=2), axis=1) / (CELL * 0.7))).astype(int) if len(q) else np.zeros(0, int)
            for k in np.unique(n):
                e = q[n == k]
                g = np.array([(i / k, j / k) for i in range(k + 1) for j in range(k + 1 - i)])
                w = np.c_[1 - g.sum(1), g]
                xy = np.einsum("gk,tkc->tgc", w, e).reshape(-1, 2)
                i, j = ((xy[:, 0] - x0) / CELL).astype(int), ((xy[:, 1] - z0) / CELL).astype(int)
                ok = (i >= 0) & (j >= 0) & (i < s.road.shape[1]) & (j < s.road.shape[0])
                s.road[j[ok], i[ok]] |= bit
        s.road &= 254
        solid = np.zeros(s.road.shape, bool)
        roads = []
        for k, name in sorted(s.names.items()):
            if not name.startswith("yard/paving.") or any(e in name for e in ("drain", "outlet", "gap")):
                continue
            over = next((v for w, v in OVER if w in name), 0.0)
            own = np.zeros(s.road.shape, bool)
            for a, b, c in p[t[tag == k]][:, :, [0, 2]]:
                n = max(2, int(np.ceil(max(np.hypot(*(a - b)), np.hypot(*(b - c)), np.hypot(*(c - a))) / (CELL * 0.7))))
                g = np.array([(i / n, j / n) for i in range(n + 1) for j in range(n + 1 - i)])
                v = a + (b - a) * g[:, :1] + (c - a) * g[:, 1:]
                i, j = ((v[:, 0] - x0) / CELL).astype(int), ((v[:, 1] - z0) / CELL).astype(int)
                ok = (i >= 0) & (j >= 0) & (i < s.road.shape[1]) & (j < s.road.shape[0])
                own[j[ok], i[ok]] = True
            solid |= own
            roads.append((name, over, own))
        solid = ndimage.binary_closing(solid, iterations=2)
        deep, (j, i) = ndimage.distance_transform_edt(solid, return_indices=True)
        deep = deep * CELL
        J, I = np.indices(s.road.shape)
        bare = np.zeros(s.road.shape, bool)
        for q in s.places:
            if q["what"] in ("gate", "stair", "ramp") and q["part"] not in ("farm", "places"):
                r = 4.0 + q["size"][0] / 2
                bare |= ((I + 0.5) * CELL + x0 - q["at"][0]) ** 2 + ((J + 0.5) * CELL + z0 - q["at"][2]) ** 2 < r * r
        for name, over, own in roads:
            side = 1 if seeded("side", name).random() < 0.5 else -1
            free = over if over > 0.5 else np.where(((i - I) * 0.8 + (j - J) * 0.6) * side > 0, over, 0.0)
            s.road[own & ((deep > free + CELL / 2) | bare)] |= 1

    def stream(s):
        s.water = []
        files = [q for q in ("Build/Form/channel.json", os.path.join(os.path.dirname(os.path.abspath(__file__)), "channel.json")) if os.path.exists(q)]
        if not files:
            return
        d = json.load(open(files[0]))
        lines = [np.array(d["channel"][part], float) for part in ("terrace", "ward")]
        for q in ("Build/Form/ward/stream.json", os.path.join(os.path.dirname(os.path.abspath(__file__)), "stream.json")):
            if os.path.exists(q):
                lines += [np.array(r["line"], float)[:, [0, 2, 1, 3]] for r in json.load(open(q))["runs"]]
                break
        for line in lines:
            for a, b in zip(line, line[1:]):
                e = b[:2] - a[:2]
                e = e / max(1e-6, np.hypot(*e))
                n, w = np.array([-e[1], e[0]]), max(a[3], b[3]) / 2 + 1.0
                s.water.append((a[:2] - e * w, b[:2] + e * w, w, min(a[2], b[2]) - 0.6, max(a[2], b[2]) + 3.4))
                s.clear([a[:2] - e * w + n * w, a[:2] - e * w - n * w, b[:2] + e * w + n * w, b[:2] + e * w - n * w], *s.water[-1][3:], "the stream")
        q = d.get("pond")
        if q:
            x, z = q["at"]
            w, h = q["size"][0] / 2 + 0.75, q["size"][1] / 2 + 0.75
            s.water.append((np.array([x - w + h, z]), np.array([x + w - h, z]), h, q["water"] - 1.5, q["water"] + 3))
            s.clear([(x + a * w, z + b * h) for a in (-1, 1) for b in (-1, 1)], q["water"] - 1.5, q["water"] + 3, "the pond")
        for x, z, w, h, y, why in ((-41.55, -79.6, 1.5, 1.6, 18.2, "beside the stream"), (-33.0, -25.9, 3.0, 3.0, 11.2, "slab at the ostler's back door")):
            s.clear([(x + a * w / 2, z + b * h / 2) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))], y - 1.5, y + 3.0, why)
        hatch = next((q for q in s.places if q["what"] == "door" and q["name"].startswith("pass_stables")), None)
        if hatch is not None:
            line = [hatch["at"][[0, 2]] + hatch["face"] * 0.9, np.array([-10.25, hatch["at"][2] + 0.9]), np.array([-10.25, -100.3])]
            for a, b in zip(line, line[1:]):
                n = np.array([a[1] - b[1], b[0] - a[0]]) / max(1e-6, np.hypot(*(b - a))) * 0.9
                s.clear([a + n, a - n, b - n, b + n], hatch["at"][1] - 1.0, hatch["at"][1] + 2.5, "way to the dung hatch")
        s.say(f"stream kept free: {len(s.water)} lengths")

    def arrivals(s):
        n = 0
        for q in s.places:
            if q["what"] != "door" or q["part"] in ("farm", "places") or not (q["name"] in ARRIVE or q["name"].endswith("_ground_door")):
                continue
            f = q["face"] / max(1e-6, np.hypot(*q["face"]))
            u, c, w = np.array([-f[1], f[0]]), q["at"][[0, 2]], q["size"][0] / 2 + 0.05
            s.clear([c + f * a + u * b for a in (-2.1, 2.1) for b in (-w, w)], q["at"][1] - 0.6, q["at"][1] + 2.0, "men come out here")
            n += 1
        s.say(f"{n} doors kept free for men who come out")

    def earth(s, p, t, kind):
        x0, x1, z0, z1 = BOX
        s.soil = np.full(s.road.shape, -99.0)
        want = [k for k, n in s.kinds.items() if n in ("soil", "turf", "mud", "gravel")]
        q = p[t[np.isin(kind, want)]]
        q = q[np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])[:, 1] > 0]
        q = q[(q[:, :, 0].max(1) > x0) & (q[:, :, 0].min(1) < x1) & (q[:, :, 2].max(1) > z0) & (q[:, :, 2].min(1) < z1)]
        n = np.maximum(2, np.ceil(np.max(np.linalg.norm((q - np.roll(q, 1, 1))[:, :, [0, 2]], axis=2), axis=1) / (CELL * 0.7))).astype(int) if len(q) else np.zeros(0, int)
        for k in np.unique(n):
            g = np.array([(i / k, j / k) for i in range(k + 1) for j in range(k + 1 - i)])
            v = np.einsum("gk,tkc->tgc", np.c_[1 - g.sum(1), g], q[n == k]).reshape(-1, 3)
            i, j = ((v[:, 0] - x0) / CELL).astype(int), ((v[:, 2] - z0) / CELL).astype(int)
            ok = (v[:, 0] >= x0) & (v[:, 2] >= z0) & (i < s.soil.shape[1]) & (j < s.soil.shape[0])
            np.maximum.at(s.soil, (j[ok], i[ok]), v[ok, 1])

    def yields(s, form, points):
        if kit.SHAPES[form.name].get("weight", 20) < 100:
            return False
        for x, y, z in points:
            i, j = int((x - BOX[0]) / CELL), int((z - BOX[2]) / CELL)
            if not (0 <= i < s.soil.shape[1] and 0 <= j < s.soil.shape[0]) or abs(s.soil[j, i] - y) > 0.12:
                return False
        return True

    def paved(s, poly, bits=3):
        x0, x1, z0, z1 = BOX
        a, b = poly.min(0), poly.max(0)
        xs, zs = np.arange(a[0], b[0] + CELL, CELL), np.arange(a[1], b[1] + CELL, CELL)
        X, Z = np.meshgrid(xs, zs)
        inside = np.ones(X.shape, bool)
        c = poly.mean(0)
        for q, w in zip(poly, np.roll(poly, -1, 0)):
            e = w - q
            side = e[0] * (Z - q[1]) - e[1] * (X - q[0])
            inside &= side * (e[0] * (c[1] - q[1]) - e[1] * (c[0] - q[0])) >= 0
        i, j = np.clip(((X[inside] - x0) / CELL).astype(int), 0, s.road.shape[1] - 1), np.clip(((Z[inside] - z0) / CELL).astype(int), 0, s.road.shape[0] - 1)
        return float(np.mean((s.road[j, i] & bits) > 0)) if len(i) else 0.0

    def clear(s, poly, y0, y1, why):
        poly = hull2(np.asarray(poly, float))
        s.guards.append((poly, y0, y1, why))
        a, b = np.floor(poly.min(0) / 4).astype(int), np.floor(poly.max(0) / 4).astype(int)
        for i in range(a[0], b[0] + 1):
            for j in range(a[1], b[1] + 1):
                s.keep[i, j].append(len(s.guards) - 1)

    def guard(s):
        def slabof(at, face, wide, back, front, y0, y1, why):
            f = np.asarray(face, float)
            if np.hypot(*f) < 0.1:
                r = max(wide, front, back)
                a = TAU * np.arange(8) / 8
                return s.clear(np.c_[at[0] + r * np.cos(a), at[2] + r * np.sin(a)], y0, y1, why)
            f /= np.hypot(*f)
            u = np.array([f[1], -f[0]])
            c = np.array([at[0], at[2]])
            s.clear([c + u * e * wide / 2 + f * d for e in (-1, 1) for d in (-back, front)], y0, y1, why)
        for q in s.places:
            at, f, (w, h) = q["at"], q["face"], q["size"]
            y = at[1]
            if q["what"] in ("door",):
                slabof(at, f, w + 0.25, 1.15, 1.0, y - 0.6, y + 1.9, q["name"])
            elif q["what"] == "gate":
                slabof(at, f, w + 0.6, 7.5, 7.0, y - 1.2, y + 3.0, q["name"])
            elif q["what"] == "stair":
                slabof(at, f, w + 0.3, 1.2, 1.3, y - 0.6, y + 2.0, q["name"])
            elif q["what"] == "ladder":
                slabof(at, (0, 0), 0.62, 0.62, 0.62, y - 0.3, y + max(2.2, h + 1.6), q["name"])
                slabof(at, (0, 0), 1.0, 1.0, 1.0, y + h - 0.4, y + h + 2.1, "head of " + q["name"])
            elif q["what"] == "well":
                slabof(at, (0, 0), 2.2, 2.2, 2.2, y - 1.5, y + 1.5, q["name"])
            elif q["what"] in ("hole", "hatch", "portcullis"):
                slabof(at, f, w + 0.3, h / 2 + 0.25, h / 2 + 0.25, y - 0.5, y + 1.8, q["name"])
            elif q["what"] == "hearth":
                slabof(at, f, w + 0.1, 0.8, 1.0, y - 0.8, y + 1.2, q["name"])
            elif q["what"] in ("slit", "window"):
                inside = 0.35 if q["part"] in ("wards", "keep") else 1.5
                slabof(at, f, w + 0.05, inside + 0.6, 0.95, y - 0.05, y + max(0.8, h), q["name"])
        for w in s.ways:
            q = w["line"]
            for a, b in zip(q, q[1:]):
                d = b[[0, 2]] - a[[0, 2]]
                long = np.hypot(*d)
                if long < 1e-6:
                    continue
                d /= long
                n = np.array([-d[1], d[0]]) * (max(a[3], b[3]) / 2 + 0.04)
                parts = max(1, int(long / 2.0))
                for k in range(parts):
                    p0, p1 = a + (b - a) * k / parts, a + (b - a) * (k + 1) / parts
                    s.clear([p0[[0, 2]] - d * 0.1 + n, p0[[0, 2]] - d * 0.1 - n, p1[[0, 2]] + d * 0.1 + n, p1[[0, 2]] + d * 0.1 - n], min(p0[1], p1[1]) - 0.1, max(p0[1], p1[1]) + 1.9, w["name"])

    WARDS = ("low west", "low middle", "low east", "terrace west", "keep", "terrace east", "north")

    @property
    def whole(s):
        if s.solid is None:
            x0, x1, z0, z1 = s.region
            q, f, own, loops = closed(s.p, s.f, s.region)
            try:
                m = Manifold(Mesh64(q, f.astype(np.uint64)))
            except Exception:
                q, f, own, loops = closed(s.p, s.f, s.region, weld=True)
                m = Manifold(Mesh64(q, f.astype(np.uint64)))
            s.solid = m ^ Manifold.cube((x1 - x0, 180, z1 - z0)).translate((x0, -65, z0))
        return s.solid

    def ward(s, x, z, h):
        x, z, h = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float), np.asarray(h, float))
        low = z > np.interp(x, s.edge[:, 0], s.edge[:, 1])
        keep = ((np.abs(x) < 26.5) & (z > -85.6) & (z < -53) & (h > 20.9)) | ((x > -19) & (x < 19.5) & (z > -83.5) & (z < -58.5))
        return np.where(low, np.where(x < -14, 0, np.where(x < 17, 1, 2)), np.where(keep, 4, np.where(z < -86.2, 6, np.where(x < 0, 3, 5))))

    def mine(s, x, z, h):
        return s.core is None or int(s.ward(x, z, h)) == s.core

    def enter(s, k):
        s.core, s.solid, s.blocks, s.tiles = k, None, {}, {}
        own = s.ward(s.X, s.Z, s.H) == k
        s.walk &= own
        j, i = np.nonzero(own)
        m = 9.5
        s.region = (max(BOX[0], s.X[0, i.min()] - m), min(BOX[1], s.X[0, i.max()] + m), max(BOX[2], s.Z[j.min(), 0] - m), min(BOX[3], s.Z[j.max(), 0] + m))
        s.r = seeded("yard", s.WARDS[k])

    def tile(s, x, z, reach):
        size = 5.0 if reach < 2.4 else 9.0
        i, j = int(math.floor(x / size)), int(math.floor(z / size))
        key = size, i, j
        if key not in s.tiles:
            e = 2.6 if size == 5 else 4.6
            big = math.floor(x / 27.0), math.floor(z / 27.0)
            if big not in s.blocks:
                s.blocks[big] = s.whole ^ Manifold.cube((27 + 28, 170, 27 + 28)).translate((big[0] * 27 - 14, -60, big[1] * 27 - 14))
            s.tiles[key] = s.blocks[big] ^ Manifold.cube((size + 2 * e, 150, size + 2 * e)).translate((i * size - e, -50, j * size - e))
        return s.tiles[key]

    def ray(s, a, b):
        h = s.whole.ray_cast(tuple(map(float, a)), tuple(map(float, b)))
        return (np.array(h[0].position), np.array(h[0].normal)) if h else None

    def floor(s, x, z, y, up=1.1, down=4.0, over=False, skip=None):
        h = s.ray((x, y + up, z), (x, y - down, z))
        best = h[0][1] if h and h[1][1] > 0.2 else None
        if over:
            for q in s.about(x, z, 0.05):
                if q is skip or q.y1 < y - down or q.y0 > y + up:
                    continue
                g = q.solid.ray_cast((x, min(y + up, q.y1 + 0.1), z), (x, y - down, z))
                if g and (best is None or g[0].position[1] > best):
                    best = g[0].position[1]
        return best

    def wall(s, x, y, z, dx, dz, reach=6.0):
        d = np.array([dx, dz], float)
        d /= np.hypot(*d)
        h = s.ray((x, y, z), (x + d[0] * reach, y, z + d[1] * reach))
        return None if h is None else (float(np.hypot(h[0][0] - x, h[0][2] - z)), h[0], h[1])

    def form(s, name, v):
        if (name, v) not in s.forms:
            s.forms[name, v] = Form(name, v)
        return s.forms[name, v]

    def about(s, x, z, reach):
        out, seen = [], set()
        for i in range(math.floor((x - reach) / 3), math.floor((x + reach) / 3) + 1):
            for j in range(math.floor((z - reach) / 3), math.floor((z + reach) / 3) + 1):
                for q in s.near.get((i, j), ()):
                    if q not in seen:
                        seen.add(q)
                        out.append(s.puts[q])
        return [q for q in out if q is not None]

    def choose(s, name, x, z, r, only=None):
        pool = list(kit.SHAPES[name]["use"] if only is None else only)
        if len(pool) == 1:
            return pool[0]
        far = {v: 9.0 for v in pool}
        for q in s.about(x, z, 9.0):
            if q.form.name == name and q.form.variant in far:
                far[q.form.variant] = min(far[q.form.variant], math.hypot(q.o[0] - x, q.o[2] - z))
        w = np.array([(far[v] + 0.3) ** 1.6 for v in pool])
        return int(r.choice(pool, p=w / w.sum()))

    @contextmanager
    def group(s, name, reason, **facts):
        was = s.group_now
        s.groups.append(dict(name=name, reason=reason, **facts))
        s.group_now = len(s.groups) - 1
        start = len(s.puts)
        try:
            yield s
        except Exception:
            if not os.environ.get("LIFE_GO_ON"):
                raise
            print("BROKEN", name)
            traceback.print_exc(limit=-3)
        s.groups[s.group_now]["count"] = len(s.puts) - start
        s.group_now = was

    def rest(s, form, M, x, z, y, over=False, sink=0.018, steep=0.34):
        plumb = form.base in UP and form.name == form.base
        steep = 0.045 if plumb else steep
        feet = form.feet @ M.T
        pick, true = feet, form.feet[:, 1] < form.lo[1] + 0.035
        if len(pick) > 16:
            down, over_ = np.flatnonzero(true), np.flatnonzero(~true)
            down = down[np.linspace(0, len(down) - 1, min(len(down), 10)).astype(int)]
            over_ = over_[np.linspace(0, len(over_) - 1, min(len(over_), 16 - len(down))).astype(int)] if len(over_) else over_
            pick, true = pick[np.r_[down, over_]], np.r_[np.ones(len(down), bool), np.zeros(len(over_), bool)]
        ground = [s.floor(x + q[0], z + q[2], y, over=over) for q in pick]
        ok = [g is not None and abs(g - y) < 1.6 for g in ground]
        if sum(ok) < max(3, len(pick) - (3 if over else 1)):
            return None
        A = np.array([[q[0], q[2], 1.0] for q, k in zip(pick, ok) if k])
        d = np.array([g - q[1] for g, q, k in zip(ground, pick, ok) if k])
        com = form.com @ M.T
        sol = linprog([com[0], com[2], 1.0], A_ub=-A, b_ub=-d, bounds=[(-steep, steep), (-steep, steep), (None, None)], method="highs")
        if not sol.success:
            return None
        a, b, c = sol.x
        n = kit.unit((-a, 1.0, -b))
        axis = np.cross((0, 1, 0), n)
        sn = np.linalg.norm(axis)
        if sn < 1e-6:
            T = np.eye(3)
        else:
            k = axis / sn
            K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
            T = np.eye(3) + K * sn + K @ K * (1 - n[1])
        o = np.array([x, 0.0, z])
        up = np.array([g - (T @ q)[1] for g, q, k in zip(ground, pick, ok) if k])
        o[1] = up.max() - sink
        hang = (up.max() - up)[true[np.array(ok)]]
        wide = np.ptp(feet[:, [0, 2]], axis=0).max()
        dig = 0.0
        if len(hang) and plumb:
            deep = 0.073 if s.yields(form, [(x + q[0], g, z + q[2]) for q, g, k in zip(pick, ground, ok) if k]) else 0.029
            dig = min(max(0.0, deep - sink), max(0.0, float(hang.max()) - 0.02))
            if hang.max() - dig > 0.05 + 0.02 * wide:
                return None
            o[1] -= dig
        elif len(hang) and (np.median(hang) > 0.04 + 0.02 * wide or hang.max() > 0.16 + 0.1 * wide):
            return None
        return T @ M, o, dig

    def alike(s, form, M, o):
        mine = angles(M @ form.R)[:3]
        for q, *his in s.kin.get((form.base, form.variant), ()):
            if (q.o[0] - o[0]) ** 2 + (q.o[2] - o[2]) ** 2 < 228 and s.puts[q.index] is q and alike(form.base, mine, his):
                return True
        return False

    def fits(s, form, M, o, mode="rest", skip=(), touch=2.5e-4, bury=0.05, road=0.05, guard=True, world=True, lane=0.0):
        if s.alike(form, M, o):
            return "a twin"
        p = form.hull @ M.T + o
        y0, y1 = float(p[:, 1].min()), float(p[:, 1].max())
        poly = hull2(p[:, [0, 2]])
        c = poly.mean(0)
        reach = float(np.linalg.norm(poly - c, axis=1).max())
        if s.core is not None and np.any(s.ward(poly[:, 0], poly[:, 1], y0 + 0.1) != s.core):
            return "other ward"
        if form.name == "hay" and np.hypot(*(s.rim - c).T).min() < 10.0 and np.hypot(*(s.cote - c)) > 6.5:
            return "hay by a wall"
        if any(abs(c[0] - a) < w + reach and abs(c[1] - b) < d + reach and abs(y0 - h) < 1.6 for a, b, w, d, h in s.bare):
            return "a muster ground"
        if guard:
            seen = set()
            a, b = np.floor(poly.min(0) / 4).astype(int), np.floor(poly.max(0) / 4).astype(int)
            for i in range(a[0], b[0] + 1):
                for j in range(a[1], b[1] + 1):
                    for g in s.keep.get((i, j), ()):
                        if g in seen:
                            continue
                        seen.add(g)
                        q, g0, g1, why = s.guards[g]
                        if y1 > g0 + 0.02 and y1 - y0 > 0.13 and y0 < g1 and not apart(poly, q):
                            return "way " + why
        if y1 > 0.14 + y0 and mode != "hang" and abs(o[1] - s.level(c[0], c[1])) < 1.3:
            if road is not None and s.paved(poly, 1) > road:
                return "road"
            if lane is not None and s.paved(poly, 4) > lane:
                return "lane"
        solid = form.solid.transform(np.c_[M, o])
        for q in s.about(c[0], c[1], reach + 3.0):
            if q in skip or q.y0 >= y1 - 0.004 or q.y1 <= y0 + 0.004 or apart(poly, q.poly, 0.0):
                continue
            both = solid ^ q.solid
            if not both.is_empty() and both.volume() > touch:
                return "touches " + q.form.name
        if world:
            if mode == "post":
                ground = [g for g in (s.floor(v[0], v[1], o[1] + 0.3) for v in poly) if g is not None]
                if len(ground) < len(poly) - 1:
                    return "no ground"
                above = solid.trim_by_plane((0, 1, 0), max(ground) + 0.06)
            else:
                above = solid.translate((0, bury, 0))
            both = above ^ s.tile(c[0], c[1], reach)
            if not both.is_empty():
                v = both.volume()
                if v > 3e-4 + 0.012 * form.mass:
                    return "in the wall"
        return solid, poly, y0, y1

    def add(s, form, M, o, fit, mode, on=None, note=None):
        q = Put()
        q.form, q.M, q.o, q.group, q.on, q.mode, q.note = form, M, np.asarray(o, float), s.group_now, on, mode, note
        q.solid, q.poly, q.y0, q.y1 = fit
        q.index = len(s.puts)
        s.puts.append(q)
        s.kin.setdefault((form.base, form.variant), []).append((q, *angles(q.M @ form.R)[:3]))
        if q.y1 - q.y0 > 0.2:
            s.occupy(q)
        a, b = np.floor(q.poly.min(0) / 3).astype(int), np.floor(q.poly.max(0) / 3).astype(int)
        for i in range(a[0], b[0] + 1):
            for j in range(a[1], b[1] + 1):
                s.near[i, j].append(q.index)
        return q

    def drop(s, q):
        if q is not None:
            s.puts[q.index] = None

    def put(s, name, x, z, turn=None, y=None, v=None, size=None, mode=None, over=False, wander=0.35, tries=14, loose=0.12, r=None, road=0.05, lane=0.0, sink=None, tilt=0.0, roll=0.0, bury=0.05, guard=True, touch=2.5e-4, note=None, only=None, on=None):
        if name not in kit.SHAPES:
            s.failed[name + ": not made yet"] += 1
            return None
        r = r or s.r
        why = "none"
        facts = kit.SHAPES[name]
        mode = mode or facts.get("stand", "rest")
        scale = size or float(r.uniform(0.92, 1.09)) * facts.get("scale", 1.0)
        for k in range(tries):
            e = wander * (k / max(1, tries - 1)) ** 0.7
            a = r.uniform(0, TAU)
            px, pz = x + e * math.cos(a), z + e * math.sin(a)
            face = r.uniform(0, TAU) if turn is None else turn + r.normal(0, loose) * (1 + k * 0.12)
            form = s.form(name, s.choose(name, px, pz, r, only) if v is None else v)
            level = y if y is not None else s.level(px, pz)
            g = s.floor(px, pz, level, over=over) if level is not None else None
            if g is None:
                why = "no ground"
                continue
            M = matrix(face, tilt, scale, roll)
            dig = 0.0
            if mode == "rest":
                got = s.rest(form, M, px, pz, g, over, 0.018 if sink is None else sink)
                if got is None:
                    why = "too steep"
                    continue
                M2, o, dig = got
            elif mode == "post":
                e2 = [q for q in (s.floor(px + c[0], pz + c[2], g) for c in form.feet @ M.T) if q is not None]
                M2, o = M, np.array([px, (float(np.mean(e2)) if e2 else g) - (0.0 if sink is None else sink), pz])
            else:
                low = float((form.hull @ M.T)[:, 1].min())
                M2, o = M, np.array([px, g - low - (0.012 if sink is None else sink), pz])
            fit = None
            for lift in ((0, 0.015, 0.03, 0.05, 0.08) if over else (0,)):
                o2 = o + (0, lift, 0)
                fit = s.fits(form, M2, o2, mode, (), touch if not over else max(touch, 4e-4), bury + dig, road, guard, True, lane)
                if not isinstance(fit, str) or not fit.startswith("touches"):
                    break
            if isinstance(fit, str):
                why = fit
                continue
            return s.add(form, M2, o2, fit, mode, on, note)
        s.failed[name + ": " + why] += 1
        return None

    STEP = 0.25

    def cell(s, x, z):
        j, i = ((np.asarray(z) - BOX[2]) / s.STEP).astype(int), ((np.asarray(x) - BOX[0]) / s.STEP).astype(int)
        return np.clip(j, 0, s.H.shape[0] - 1), np.clip(i, 0, s.H.shape[1] - 1)

    def level(s, x, z):
        return float(s.near_y[s.cell(x, z)])

    def y_near(s, q):
        c = q.poly.mean(0)
        return abs(q.y0 - s.level(*c)) < 0.6 and bool(s.walk[s.cell(*c)])

    def survey(s):
        x0, x1, z0, z1 = BOX
        xs, zs = np.arange(x0 + s.STEP / 2, x1, s.STEP), np.arange(z0 + s.STEP / 2, z1, s.STEP)
        s.H = H = rays_down(s.p, s.f[s.firm], xs, zs)
        X, Z = np.meshgrid(xs, zs)
        s.X, s.Z = X, Z
        s.doors = [q for q in s.places if q["part"] == "wards" and q["what"] == "door" and not any(w in q["name"] for w in ("loft", "hoist", "hatch"))]
        mark = [q["at"] for q in s.places if q["what"] == "gate" and q["part"] == "gates" and q["at"][2] > -101 and "Keep" not in q["name"]] + [q["at"] for q in s.doors] + [q["at"] for q in s.places if q["what"] == "stair" and q["name"].startswith("ward_to_wall")]
        mark = np.array([q for q in mark if BOX[0] < q[0] < BOX[1] and BOX[2] < q[2] < BOX[3]])
        if not len(mark):
            mark = np.array([[(BOX[0] + BOX[1]) / 2, -500.0, (BOX[2] + BOX[3]) / 2]])
        from scipy.spatial import cKDTree
        far, near = cKDTree(mark[:, [0, 2]]).query(np.c_[X.ravel(), Z.ravel()], k=min(6, len(mark)))
        far, near = far.reshape(X.size, -1), near.reshape(X.size, -1)
        up = H.ravel()[:, None] - mark[near, 1]
        good = (up > -2.4) & (up < 2.3) & (far < 24)
        cost = np.where(good, far + 2.0 * np.abs(up), 1e6)
        k = np.argmin(cost, 1)
        s.ground = mark[near[np.arange(X.size), np.where(good.any(1), k, 0)], 1].reshape(H.shape)
        ok = good.any(1).reshape(H.shape) & (H > 6)
        n = H.size
        idx = np.arange(n).reshape(H.shape)
        pairs = []
        for a, b in ((np.s_[:, :-1], np.s_[:, 1:]), (np.s_[:-1, :], np.s_[1:, :]), (np.s_[:-1, :-1], np.s_[1:, 1:]), (np.s_[1:, :-1], np.s_[:-1, 1:])):
            good = ok[a] & ok[b] & (np.abs(H[a] - H[b]) < 0.27)
            pairs.append((idx[a][good], idx[b][good]))
        i, j = np.concatenate([q[0] for q in pairs]), np.concatenate([q[1] for q in pairs])
        g = sparse.coo_matrix((np.ones(len(i)), (i, j)), (n, n))
        lab = csgraph.connected_components(g, False)[1].reshape(H.shape)
        s.walk = np.zeros(H.shape, bool)
        votes, doors = collections.Counter(), {id(q) for q in s.doors}
        for q in s.places:
            if id(q) in doors or q["name"] in ("Crown_gate", "West_gate", "East_gate", "Pass_gate", "West_ramp", "East_ramp", "Court_west_gate", "Court_east_gate") or (q["what"] == "stair" and q["name"].startswith("ward_to_wall")):
                e = -1.0 if q["name"] in ("Crown_gate", "West_gate", "East_gate", "Pass_gate") else 1.0
                for d in (1.0, 1.6, 8.6 if e < 0 else 2.2):
                    x, z = q["at"][0] + q["face"][0] * d * e, q["at"][2] + q["face"][1] * d * e
                    if BOX[0] < x < BOX[1] and BOX[2] < z < BOX[3]:
                        j, i = s.cell(x, z)
                        if ok[j, i] and abs(H[j, i] - q["at"][1]) < 1.0:
                            votes[int(lab[j, i])] += 1
        size = np.bincount(lab.ravel())
        for c, k in votes.items():
            if size[c] > (240 if k > 2 else 900):
                s.walk |= lab == c
        s.walk = ndimage.binary_opening(s.walk, np.ones((2, 2))) & ok
        near = ndimage.distance_transform_edt(~s.walk, return_indices=True)[1]
        s.near_y = ndimage.median_filter(np.where(s.walk, H, 0), 3)
        s.near_y = np.where(s.walk, H, 0)[near[0], near[1]]
        s.room = ndimage.distance_transform_edt(s.walk) * s.STEP
        s.trails, s.lost, s.hub = [], [], ((BOX[0] + BOX[1]) / 2, (BOX[2] + BOX[3]) / 2)
        if s.walk.any():
            s.lanes(pairs)
        s.busy = np.zeros(H.shape, bool)
        for a, b, w, lo, hi in s.water:
            d = b - a
            t = np.clip(((s.X - a[0]) * d[0] + (s.Z - a[1]) * d[1]) / max(1e-6, d @ d), 0, 1)
            s.busy |= (np.hypot(a[0] + d[0] * t - s.X, a[1] + d[1] * t - s.Z) < w) & (H > lo) & (H < hi)
        s.refresh()
        s.say(f"open ground {s.walk.sum() * s.STEP ** 2:.0f} m2, ways {s.taken.sum() * s.STEP ** 2:.0f} m2, free {(s.walk & ~s.taken).sum() * s.STEP ** 2:.0f} m2")

    def disc(s, x, z, r, bit=4):
        i0, i1 = int((x - r - BOX[0]) / CELL), int((x + r - BOX[0]) / CELL) + 1
        j0, j1 = int((z - r - BOX[2]) / CELL), int((z + r - BOX[2]) / CELL) + 1
        i0, j0, i1, j1 = max(i0, 0), max(j0, 0), min(i1, s.road.shape[1]), min(j1, s.road.shape[0])
        if i1 <= i0 or j1 <= j0:
            return
        X, Z = np.meshgrid(BOX[0] + (np.arange(i0, i1) + 0.5) * CELL - x, BOX[2] + (np.arange(j0, j1) + 0.5) * CELL - z)
        s.road[j0:j1, i0:i1][X * X + Z * Z < r * r] |= bit

    def strip(s, a, b, r, bit=4):
        a, b = np.asarray(a, float), np.asarray(b, float)
        n = max(1, int(np.linalg.norm(b - a) / 0.2))
        for k in range(n + 1):
            s.disc(*(a + (b - a) * k / n), r, bit)

    def lanes(s, pairs):
        H = s.H
        n = H.size
        half = s.STEP / 2
        paved = s.road[np.clip(((s.Z - BOX[2]) / CELL).astype(int), 0, s.road.shape[0] - 1), np.clip(((s.X - BOX[0]) / CELL).astype(int), 0, s.road.shape[1] - 1)] & 1 > 0
        cost = (1 + 3.0 * np.maximum(0, 1.0 - s.room)) * np.where(paved, 0.5, 1.0)
        cost = np.where(s.walk, cost, 1e6)
        rows = []
        for (a, b), long in zip(pairs, (1, 1, 1.414, 1.414)):
            w = s.walk.ravel()
            good = w[a] & w[b]
            a, b = a[good], b[good]
            rows.append((a, b, long * (cost.ravel()[a] + cost.ravel()[b]) / 2 * s.STEP))
        from scipy.spatial import cKDTree
        on = np.flatnonzero(s.walk.ravel())
        ground = cKDTree(np.c_[s.X.ravel()[on], H.ravel()[on], s.Z.ravel()[on]])
        for w in s.ways:
            if w["part"] != "gates" and not (w["part"] == "wards" and "ladder" not in w["name"]):
                continue
            ends = []
            for q in (w["line"], w["line"][::-1]):
                q = q[:, :3]
                near = [ground.query(v, distance_upper_bound=0.9) for v in q[: max(1, len(q) // 2)]]
                ends.append(next((int(on[k]) for far, k in near if np.isfinite(far)), None))
            if None not in ends and ends[0] != ends[1]:
                rows.append((np.array(ends[:1]), np.array(ends[1:]), np.array([np.linalg.norm(np.diff(w["line"][:, :3], axis=0), axis=1).sum()])))
        i, j, d = (np.concatenate([q[k] for q in rows]) for k in range(3))
        g = sparse.coo_matrix((d, (i, j)), (n, n)).tocsr()
        s.hub = s.inner("Crown_gate", 11.5)
        if s.hub is None or not s.walk[s.cell(*s.hub)]:
            j, i = np.unravel_index(np.argmax(np.where(s.walk, s.room, 0)), H.shape)
            if s.hub is not None:
                k = np.argmin(np.where(s.walk, np.hypot(s.X - s.hub[0], s.Z - s.hub[1]), 1e9))
                j, i = np.unravel_index(k, H.shape)
            s.hub = s.X[j, i], s.Z[j, i]
        hub = np.ravel_multi_index(s.cell(*s.hub), H.shape)
        far, back = csgraph.dijkstra(g, False, int(hub), return_predecessors=True)
        s.far = far.reshape(H.shape)
        s.trails = []
        walks = np.argwhere(np.isfinite(s.far))
        from scipy.spatial import cKDTree
        tree = cKDTree(np.c_[s.X[np.isfinite(s.far)], s.Z[np.isfinite(s.far)]])
        nodes = np.flatnonzero(np.isfinite(far))
        s.lost = []
        for q in s.places:
            if q["what"] not in ("door", "gate", "stair", "well", "ladder") or q["part"] in ("farm", "places") or not (BOX[0] < q["at"][0] < BOX[1] and BOX[2] < q["at"][2] < BOX[3]):
                continue
            f = q["face"]
            x, z = q["at"][0] + f[0] * 0.8, q["at"][2] + f[1] * 0.8
            if q["part"] == "keep":
                continue
            off, k = tree.query((x, z))
            y = s.H.ravel()[nodes[k]]
            if off > 1.6 or abs(y - q["at"][1]) > 0.9:
                if q["part"] == "wards" and q["what"] == "door" and "hoist" not in q["name"] and "loft" not in q["name"]:
                    s.lost.append(q["name"])
                continue
            if q["name"].startswith("ward_to_wall") and q["what"] == "stair":
                s.strip(q["at"][[0, 2]], q["at"][[0, 2]] + f * 6.0, 1.0)
            r = 0.5 if q["what"] in ("door", "ladder") and q["size"][0] < 1.35 else 0.7
            if q["name"] in ("West_ramp", "East_ramp", "West_gate", "East_gate", "Crown_gate"):
                r = 1.55
            elif q["what"] == "gate" and q["size"][0] > 2 or q["name"] == "keep_stair_stone_steps":
                r = 1.3
            node, line = int(nodes[k]), []
            while node >= 0 and node != hub:
                line.append(node)
                node = int(back[node])
            jj, ii = np.unravel_index(np.array(line + [hub]), H.shape)
            at = np.c_[s.X[jj, ii], s.Z[jj, ii]]
            if len(at) > 6:
                at = np.c_[ndimage.uniform_filter1d(at[:, 0], 7, mode="nearest"), ndimage.uniform_filter1d(at[:, 1], 7, mode="nearest")]
            s.trails.append((q["name"], r, at))
            for x, z in at[::1]:
                s.disc(x, z, r)

    def refresh(s):
        n = int(round(s.STEP / CELL * 2)) / 2
        j, i = np.clip(((s.Z - BOX[2]) / CELL).astype(int), 0, s.road.shape[0] - 1), np.clip(((s.X - BOX[0]) / CELL).astype(int), 0, s.road.shape[1] - 1)
        s.taken = (s.road[j, i] & 5) > 0
        for poly, y0, y1, why in s.guards:
            a, b = s.cell(*poly.min(0)), s.cell(*poly.max(0))
            box = np.s_[a[0]:b[0] + 1, a[1]:b[1] + 1]
            H = s.H[box]
            inside = np.ones(H.shape, bool)
            c = poly.mean(0)
            for q, w in zip(poly, np.roll(poly, -1, 0)):
                e = w - q
                d = e[0] * (c[1] - q[1]) - e[1] * (c[0] - q[0])
                inside &= (e[0] * (s.Z[box] - q[1]) - e[1] * (s.X[box] - q[0])) * d >= 0
            s.taken[box] |= inside & (H > y0 - 0.3) & (H < y1)

    def shut(s, x, z, r):
        a, b = s.cell(x - r, z - r), s.cell(x + r, z + r)
        box = np.s_[a[0]:b[0] + 1, a[1]:b[1] + 1]
        s.busy[box] |= np.hypot(s.X[box] - x, s.Z[box] - z) < r

    def occupy(s, q, grow=0.0):
        a, b = s.cell(*(q.poly.min(0) - grow)), s.cell(*(q.poly.max(0) + grow))
        box = np.s_[a[0]:b[0] + 1, a[1]:b[1] + 1]
        inside = np.ones(s.H[box].shape, bool)
        c = q.poly.mean(0)
        for p, w in zip(q.poly, np.roll(q.poly, -1, 0)):
            e = w - p
            d = np.sign(e[0] * (c[1] - p[1]) - e[1] * (c[0] - p[0]))
            inside &= (e[0] * (s.Z[box] - p[1]) - e[1] * (s.X[box] - p[0])) * d >= -(grow + 0.12) * np.hypot(*e)
        s.busy[box] |= inside

    def open(s):
        if not hasattr(s, "steep"):
            here = s.walk.astype(float)
            soft = ndimage.gaussian_filter(np.where(s.walk, s.H, 0) * here, 2.0) / np.maximum(ndimage.gaussian_filter(here, 2.0), 1e-6)
            gz, gx = np.gradient(np.where(s.walk, soft, s.near_y), s.STEP)
            s.steep = np.hypot(gx, gz) > 0.27
        return s.walk & ~s.taken & ~s.busy & ~s.steep

    def find(s, w, d, x, z, far=14.0, wall=None, face=None, r=None, need=0.96, tries=900, flat=0.5, pull=0.12, box=None):
        r = r or s.r
        free = s.open()
        c = np.argwhere(free & (np.hypot(s.X - x, s.Z - z) < far) & (s.room > min(w, d) * 0.25))
        if box is not None:
            c = c[(s.X[c[:, 0], c[:, 1]] > box[0]) & (s.X[c[:, 0], c[:, 1]] < box[1]) & (s.Z[c[:, 0], c[:, 1]] > box[2]) & (s.Z[c[:, 0], c[:, 1]] < box[3])] if len(c) else c
        if not len(c):
            return None
        c = c[r.choice(len(c), min(len(c), tries), replace=False)]
        gu, gv = np.meshgrid(np.linspace(-w / 2, w / 2, max(3, int(w / 0.35))), np.linspace(-d / 2, d / 2, max(3, int(d / 0.35))))
        gu, gv = gu.ravel(), gv.ravel()
        plane = np.c_[gu, gv, np.ones(len(gu))]
        solve = np.linalg.pinv(plane)
        gz, gx = np.gradient(ndimage.gaussian_filter(s.room, 1.2))
        best, score = None, 1e9
        for j, i in c:
            px, pz = s.X[j, i], s.Z[j, i]
            slope = math.atan2(gx[j, i], gz[j, i])
            for t in ((slope, slope + math.pi / 2, slope - math.pi / 2, slope + math.pi) if wall is None else (slope,)):
                if face is not None:
                    t = math.atan2(*face)
                t = t + r.normal(0, 0.05)
                cs, sn = math.cos(t), math.sin(t)
                q = s.cell(px + gu * cs + gv * sn, pz - gu * sn + gv * cs)
                ok = free[q]
                if ok.mean() < need:
                    continue
                y = s.near_y[q]
                fit = solve @ y
                rough = float((y - plane @ fit).std())
                if math.hypot(*fit[:2]) > 0.21 or rough > 0.24 * flat * max(1.0, max(w, d) / 5):
                    continue
                cost = pull * math.hypot(px - x, pz - z) + 1.5 * math.hypot(*fit[:2]) + 2.0 * rough + r.uniform(0, 0.35)
                if wall:
                    e = np.linspace(-w * 0.42, w * 0.42, 5)
                    b = s.cell(px + e * cs - (d / 2 + 0.05) * sn, pz - e * sn - (d / 2 + 0.05) * cs)
                    gap = s.room[b]
                    if gap.max() > 1.1:
                        continue
                    cost += 1.5 * gap.mean()
                if cost < score:
                    best, score = (px, pz, t), cost
        return None if best is None else Spot(s, best[0], best[1], best[2], None, r, w, d)

    def gate(s, name):
        return next((q for q in s.places if q["name"] == name and q["what"] == "gate"), None)

    def inner(s, name, deep):
        q = s.gate(name)
        return None if q is None else (q["at"][0] - q["face"][0] * deep, q["at"][2] - q["face"][1] * deep)

    def by(s, *words, what=None, part=None):
        for w in words:
            for q in s.places:
                if q["name"].replace("_", " ").startswith(w) and (what is None or q["what"] == what) and (part is None or q["part"] == part):
                    return q
        return None

    def guess(s, x, z):
        h = s.whole.ray_cast((float(x), 90.0, float(z)), (float(x), -5.0, float(z)))
        return h[0].position[1] if h else None

    def lean(s, name, x, z, dx, dz, foot=0.45, y=None, v=None, size=None, r=None, slide=0.25, tries=9, spin=0.0, sink=0.015, most=0.75, road=0.05, lane=0.0, only=None, note=None, guard=True, over=False):
        if name not in kit.SHAPES:
            s.failed[name + ": not made yet"] += 1
            return None
        r = r or s.r
        d = np.array([dx, dz], float)
        d /= np.hypot(*d)
        u = np.array([-d[1], d[0]])
        why = "none"
        facts = kit.SHAPES[name]
        for k in range(tries):
            q = np.array([x, z]) + u * r.uniform(-slide, slide) * (0.3 + k / tries)
            level = y if y is not None else s.level(q[0], q[1])
            form = s.form(name, s.choose(name, q[0], q[1], r, only) if v is None else v)
            scale = size or float(r.uniform(0.92, 1.09))
            high = form.high * scale
            seen = [w for w in (s.wall(q[0], level + t, q[1], d[0], d[1], 5.0) for t in (min(high * 0.9, 1.6), high * 0.5)) if w is not None]
            if not seen:
                why = "no wall"
                continue
            gap = min(w[0] for w in seen)
            back = foot * r.uniform(0.8, 1.2) * (high / 2.0) ** 0.8
            thick = float(max(abs(form.lo[2]), abs(form.hi[2]))) * scale
            p = q + d * (gap - back - thick)
            g = s.floor(p[0], p[1], level + 0.1, over=over)
            if g is None:
                why = "no ground"
                continue
            turn = math.atan2(d[0], d[1])
            tile = s.tile(p[0], p[1], 3.0)
            good = None
            lo, hi = 0.0, most
            sway = r.normal(0, 0.03) + spin
            for _ in range(8):
                mid = (lo + hi) / 2
                M = matrix(turn, mid, scale, 0) @ rz(sway)
                low = float((form.hull @ M.T)[:, 1].min())
                o = np.array([p[0], g - low - sink, p[1]])
                part = form.solid.transform(np.c_[M, o]).trim_by_plane((0, 1, 0), g + 0.18)
                both = part ^ tile
                if both.is_empty() or both.volume() < 4e-5:
                    lo, good = mid, (M, o)
                else:
                    hi = mid
            if good is None or lo > most - 0.02:
                why = "nothing to lean on"
                continue
            fit = s.fits(form, *good, "rest", (), 3e-4, 0.09, road, guard, True, lane)
            if isinstance(fit, str):
                why = fit
                continue
            return s.add(form, *good, fit, "lean", None, note)
        s.failed[name + ": lean " + why] += 1
        return None

    def hang(s, name, x, z, dx, dz, high, y=None, r=None, slide=0.5, tries=8):
        if name not in kit.SHAPES:
            return None
        r = r or s.r
        d = np.array([dx, dz], float) / np.hypot(dx, dz)
        u = np.array([-d[1], d[0]])
        why = "none"
        for k in range(tries):
            q = np.array([x, z]) + u * r.uniform(-slide, slide) * (k / max(1, tries - 1))
            level = y if y is not None else s.level(*q)
            form = s.form(name, s.choose(name, *q, r))
            scale = float(r.uniform(0.93, 1.08))
            h = level + high + r.uniform(-0.12, 0.12)
            seen = [s.wall(q[0] + u[0] * e, h + t, q[1] + u[1] * e, *d, 4.0) for e in (-0.12, 0.0, 0.12) for t in (0.05, form.high * scale * 0.5)]
            if any(w is None or abs(w[2][1]) > 0.3 for w in seen) or np.ptp([w[0] for w in seen]) > 0.05:
                why = "no wall"
                continue
            m = np.mean([w[2][[0, 2]] for w in seen], 0)
            m /= np.hypot(*m)
            c = q + d * min(w[0] for w in seen)
            M = matrix(math.atan2(*m) + r.normal(0, 0.03), 0.0, scale, r.normal(0, 0.03))
            o = np.array([c[0], h, c[1]])
            fit = s.fits(form, M, o, "hang", (), road=None, lane=None, guard=False, world=False)
            if isinstance(fit, str):
                why = fit
                continue
            return s.add(form, M, o, fit, "hang")
        s.failed[name + ": hang " + why] += 1
        return None

    def pile(s, q, names, r=None, wander=0.05, turn=None):
        r, done = r or s.r, []
        for name in names:
            low = done[-1] if done else q
            got = s.put(name, *low.poly.mean(0), None if turn is None else turn + r.normal(0, 0.08), y=low.y1, over=True, r=r, wander=wander, tries=7, lane=None, road=None)
            if got is None:
                break
            done.append(got)
        return done

    def snug(s, name, x, z, dx, dz, gap=0.05, y=None, v=None, size=None, r=None, turn=0.0, slide=0.4, tries=10, mode=None, road=0.05, lane=0.0, over=False, only=None, note=None, reach=5.0, guard=True, heights=(0.25, 0.7, 1.3), bury=0.05, sink=None):
        if name not in kit.SHAPES:
            s.failed[name + ": not made yet"] += 1
            return None
        r = r or s.r
        d = np.array([dx, dz], float)
        d /= np.hypot(*d)
        why = "none"
        facts = kit.SHAPES[name]
        mode = mode or facts.get("stand", "rest")
        for k in range(tries):
            u = np.array([-d[1], d[0]])
            q = np.array([x, z]) + u * r.uniform(-slide, slide) * (k / max(1, tries - 1))
            level = y if y is not None else s.level(q[0], q[1])
            level = s.floor(q[0], q[1], level) if level is not None else None
            if level is None:
                why = "no ground"
                continue
            form = s.form(name, s.choose(name, q[0], q[1], r, only) if v is None else v)
            scale = size or float(r.uniform(0.92, 1.09))
            half = (form.hi[0] - form.lo[0]) / 2 * scale
            hits = []
            for e in (-0.9, 0.0, 0.9):
                for h in heights:
                    if h > form.high * scale + 0.1:
                        continue
                    c = q + u * e * half
                    w = s.wall(c[0], level + h, c[1], d[0], d[1], reach)
                    if w is not None and abs(w[2][1]) < 0.75:
                        hits.append((e * half, w[0]))
            if len(hits) < 2:
                why = "no wall"
                continue
            hits = np.array(hits)
            lines = {}
            for e, w in hits:
                lines[e] = min(w, lines.get(e, 99))
            es, ws = np.array(list(lines)), np.array(list(lines.values()))
            slope = np.polyfit(es, ws, 1)[0] if len(es) > 1 else 0.0
            slope = max(-0.9, min(0.9, slope))
            w = float(np.min(ws - slope * es)) if len(es) > 1 else float(ws.min())
            n = d - u * slope
            n = n / np.hypot(*n)
            face = math.atan2(-n[0], -n[1]) + turn + r.normal(0, 0.03)
            back = -form.lo[2] * scale if abs(turn) < 0.3 else max(abs(form.lo[0]), abs(form.hi[0])) * scale
            c = q + d * w - n * (back + gap + r.uniform(0, 0.05))
            got = s.put(name, c[0], c[1], face, level, form.variant, scale, mode, over, 0.0, 1, 0.0, r, road, lane, sink, guard=guard, note=note, bury=bury)
            if got is not None:
                return got
            key = [q for q in s.failed if q.startswith(name + ": ")]
            why = key[-1].split(": ", 1)[1] if key else "blocked"
            s.failed[key[-1]] -= 1
        s.failed[name + ": snug " + why] += 1
        return None

    def row(s, a, b, items, normal=None, gap=(0.08, 0.5), y=None, r=None, out=0.9, reach=2.6, guard=True, lane=0.0, road=0.05, start=None):
        r = r or s.r
        a, b = np.asarray(a, float), np.asarray(b, float)
        long = np.linalg.norm(b - a)
        d = (b - a) / max(1e-9, long)
        n = np.array([d[1], -d[0]]) if normal is None else np.asarray(normal, float) / np.hypot(*normal)
        t = r.uniform(0, 0.35) if start is None else start
        done = []
        for item in items:
            name, how = (item, {}) if isinstance(item, str) else (item[0], dict(item[1]))
            if name not in kit.SHAPES:
                continue
            stand = how.pop("how", "lean" if kit.SHAPES[name].get("stand") == "lean" else "snug")
            v = how.pop("v", None)
            back, begin, fine = how.pop("back", 0.0), t, False
            if name in ROUND and "turn" not in how:
                how["turn"] = float(r.uniform(-math.pi, math.pi))
            for _ in range(4):
                p = a + d * t
                pick = v if v is not None else s.choose(name, p[0], p[1], r)
                form = s.form(name, pick)
                side = abs(how.get("turn", 0.0)) > 0.8
                wide = (form.hi[2] - form.lo[2]) if side else form.hi[0] - form.lo[0]
                deep = (form.hi[0] - form.lo[0]) if side else form.hi[2] - form.lo[2]
                if t + wide > long + 0.15:
                    if v is None and len(kit.SHAPES[name]["use"]) > 1 and _ < 3:
                        continue
                    break
                q = a + d * (t + wide / 2) + n * (out + deep * 0.5)
                if stand == "lean":
                    got = s.lean(name, q[0], q[1], -n[0], -n[1], v=pick, y=y, r=r, slide=0.12, tries=3, lane=lane, road=road, guard=guard, **how)
                else:
                    got = s.snug(name, q[0], q[1], -n[0], -n[1], v=pick, y=y, r=r, slide=0.12, tries=3, reach=reach + deep * 0.5, gap=0.04 + back, lane=lane, road=road, guard=guard, **how)
                if got is not None:
                    done.append(got)
                    t += wide + r.uniform(*gap)
                    fine = True
                    break
                t += 0.3
            if not fine:
                t = begin + 0.25
        return done

    def scatter(s, name, x, z, spread, count, clump=1.6, **k):
        r = k.get("r") or s.r
        out = []
        for _ in range(count):
            q = spread * r.random() ** clump
            a = r.uniform(0, TAU)
            got = s.put(name, x + q * math.cos(a), z + q * math.sin(a), **k)
            if got is not None:
                out.append(got)
        return out

    def spot(s, x, z, turn=0.0, y=None, face=None, r=None):
        if face is not None:
            turn = math.atan2(face[0], face[1])
        return Spot(s, x, z, turn, y, r)


class Spot:
    def __init__(s, yard, x, z, turn, y=None, r=None, w=4.0, d=4.0):
        s.yard, s.x, s.z, s.turn, s.y, s.r, s.w, s.d = yard, x, z, turn, y, r, w, d

    def at(s, u, v):
        c, n = math.cos(s.turn), math.sin(s.turn)
        return s.x + u * c + v * n, s.z - u * n + v * c

    def way(s, du, dv):
        c, n = math.cos(s.turn), math.sin(s.turn)
        return du * c + dv * n, -du * n + dv * c

    def put(s, name, a, b, turn=None, **k):
        x, z = s.at(a, b)
        k.setdefault("y", s.y)
        k.setdefault("r", s.r)
        return s.yard.put(name, x, z, None if turn is None else s.turn + turn, **k)

    def lean(s, name, a, b, du, dv, **k):
        x, z = s.at(a, b)
        k.setdefault("y", s.y)
        k.setdefault("r", s.r)
        return s.yard.lean(name, x, z, *s.way(du, dv), **k)

    def snug(s, name, a, b, du, dv, **k):
        x, z = s.at(a, b)
        k.setdefault("y", s.y)
        k.setdefault("r", s.r)
        return s.yard.snug(name, x, z, *s.way(du, dv), **k)

    def spot(s, u, v, turn=0.0, **k):
        x, z = s.at(u, v)
        return Spot(s.yard, x, z, s.turn + turn, k.get("y", s.y), s.r)

    def row(s, items, u0, u1, v=0.0, gap=(0.08, 0.5)):
        x0, z0 = s.at(u0, v)
        x1, z1 = s.at(u1, v)
        return s.yard.row((x0, z0), (x1, z1), items, gap=gap, y=s.y, r=s.r)

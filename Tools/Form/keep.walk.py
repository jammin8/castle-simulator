import json, math, sys, time
import numpy as np
from manifold3d import Manifold, Mesh64

path = sys.argv[1]
mine = sys.argv[2] if len(sys.argv) > 2 else "keep"
raw = open(path + ".vmsh", "rb").read()
n, m = np.frombuffer(raw, "<u4", 2, 4)
p = np.frombuffer(raw, "<f8", 3 * n, 12).reshape(-1, 3)
t = np.frombuffer(raw, "<i4", 3 * m, 12 + 24 * n).reshape(-1, 3)
start = time.time()
solid = Manifold(Mesh64(p.astype(np.float64), t.astype(np.uint64)))
print("mesh", solid.status().name, solid.num_tri(), "%.1f s" % (time.time() - start))
cast = lambda a, b: solid.ray_cast(tuple(map(float, a)), tuple(map(float, b)))
tag = np.frombuffer(raw, "<i4", m, 12 + 24 * n + 13 * m)
names = {int(q.split()[1]): q.split()[2] for q in open(path + ".names") if q.startswith("tag")}
mid = p[t].mean(axis=1)


def what_is(q):
    q = np.asarray(q, float)
    a, b, c = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
    k = np.cross(b - a, c - a)
    size = np.maximum(np.linalg.norm(k, axis=1), 1e-12)
    off = np.abs(np.einsum("ij,ij->i", q - a, k) / size)
    near = np.where(off < 0.02)[0]
    best, who = 9.0, "?"
    for i in near:
        u = [np.dot(np.cross(p[t[i, (j + 1) % 3]] - p[t[i, j]], q - p[t[i, j]]), k[i]) / size[i] ** 2 for j in range(3)]
        if -min(u) < best:
            best, who = -min(u), names.get(int(tag[i]), "?")
    return who


def way(name, points):
    points = [tuple(q) + ((0.85, 1.95) if len(q) < 5 else ()) for q in points]
    man = min(q[3] for q in points) > 0.6
    bad, least, holes = [], 9.0, []
    for a, b in zip(points, points[1:]):
        a, b = np.array(a), np.array(b)
        d = b[:3] - a[:3]
        flat = np.array([-d[2], 0, d[0]])
        size = np.linalg.norm(flat)
        side = flat / size if size > 1e-6 else np.array([1.0, 0, 0])
        steep = abs(d[1]) / max(size, 1e-6)
        if steep > 3:
            lines = [np.zeros(3)]
        elif man:
            lines = [side * s + (0, y, 0) for s in (-0.27, 0, 0.27) for y in ((0.45 if steep > 0.2 else 0.25), 1.1, min(1.75, a[4] - 0.12))]
        else:
            lines = [np.array([0, min(a[4], b[4]) / 2, 0])]
        for o in lines:
            hits = cast(a[:3] + o, b[:3] + o)
            if hits:
                spot = a[:3] + o + (b[:3] - a[:3]) * hits[0].distance
                bad.append((what_is(spot), [round(float(v), 2) for v in spot], [round(float(v), 2) for v in o]))
        if man and steep < 3:
            for u in np.linspace(0, 1, max(2, int(np.linalg.norm(d) / 0.15))):
                for o in (-0.2, 0.0, 0.2):
                    q = a[:3] + d * u + side * o
                    down, up = cast(q + (0, 0.7, 0), q - (0, 0.8, 0)), cast(q + (0, 0.7, 0), q + (0, 2.4, 0))
                    fall = down[0].distance * 1.5 - 0.7 if down else 9.0
                    if fall > (0.16 if steep < 0.05 else 0.36) and not (o and steep > 0.05):
                        holes.append((round(min(fall, 9.0), 2), q.round(2).tolist(), what_is(q + (0, 0.7 - 1.5 * down[0].distance, 0)) if down else "no floor"))
                    if down and up:
                        room = down[0].distance * 1.5 + up[0].distance * 1.7
                        if room < least:
                            least, where = room, q.round(2)
    if holes:
        print("HOLE   ", name, len(holes), "deepest", max(holes, key=lambda h: h[0]), "first", holes[0])
    return bad, "head room %.2f at %s" % (least, where) if least < 2.0 else ""


ways = [q.split() for q in open(path + ".ways") if q.strip()]
count = 0
for q in ways:
    if q[1] != mine:
        continue
    pts = [tuple(map(float, v.split(","))) for v in q[2:]]
    bad, low = way(q[0], pts)
    count += bool(bad)
    print(("BLOCKED " if bad else "clear   ") + q[0], bad[:4] if bad else "", low)
places = [q.split() for q in open(path + ".places") if q.strip()]
for q in places:
    if q[-1] != mine:
        continue
    what, name, x, y, z, nx, nz, wide, high = q[0], q[1], *map(float, q[2:9])
    at, f = np.array([x, y, z]), np.array([nx, 0, nz])
    if np.linalg.norm(f) > 0:
        f = f / np.linalg.norm(f)
    r = np.array([-f[2], 0, f[0]])
    if what == "door":
        bad = [(s, h) for s in (-0.42, 0, 0.42) for h in (0.25, high / 2, high * (0.72 if s else 0.92)) if cast(at + r * s * (wide - 0.1) + (0, h, 0) - f * 0.9, at + r * s * (wide - 0.1) + (0, h, 0) + f * 0.6)]
        if bad and high > 1.2:
            s, h = bad[0]
            o = at + r * s * (wide - 0.1) + (0, h, 0) - f * 0.9
            print("DOOR", name, at.round(2), bad, what_is(o + f * 1.5 * cast(o, o + f * 1.5)[0].distance))
    if what == "slit":
        o = at + (0, high * 0.3, 0) + r * wide * 0.25
        hits = cast(o - f * 0.6, o + f * 5.0)
        if hits:
            print("SLIT", name, at.round(2), "%s %.2f m from the outside face" % (what_is(o - f * 0.6 + f * 5.6 * hits[0].distance), hits[0].distance * 5.6 - 0.6))
    if what in ("flue",):
        hits = cast(at + (0, 0.2, 0), at + (0, 12, 0))
        if hits:
            print("FLUE shut above", name, at.round(2), what_is(at + (0, 0.2 + 11.8 * hits[0].distance, 0)))
        hits = cast(at + (0, 0.1, 0), at - (0, 30, 0))
        print("flue", name, "open for %.1f m below the mouth" % (hits[0].distance * 30.1 if hits else 30))
print("blocked ways", count, "%.1f s" % (time.time() - start))

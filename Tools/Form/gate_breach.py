import hashlib, math, os, sys, time
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import manifold3d as m3
import world
from world import Manifold, solid
from gatekit import Gate

flat = lambda s, y, d: (s, y, d)
def round_front(cs, cd): return lambda a, y, r: (cs - r * math.cos(a), y, cd + r * math.sin(a))
def across(s, d, y): return (s * (1 + 0.05 * (y - 5)), y, d)

PLANS = {
    0: [("front", flat, (-4.05, 4.05, 0.52), (-0.35, 14.4, 0.78), (1.03, 2.2, 3.4))],
    1: [("front", flat, (-3.66, 3.66, 0.52), (-0.6, 12.4, 0.78), (0.97, 2.05, 3.0, 4.0)),
        ("west", round_front(-6.6, 0.6), (-0.05, math.pi + 0.05, 0.175), (-0.6, 17.0, 0.78), (1.25, 2.26, 3.25, 4.4)),
        ("east", round_front(6.6, 0.45), (-0.05, math.pi + 0.05, 0.185), (-0.6, 15.2, 0.78), (1.15, 2.1, 3.05, 4.1)),
        ("vault", across, (-3.95, 3.95, 0.49), (-5.0, 0.16, 0.9), (4.0, 5.1, 6.16))],
    2: [("front", flat, (-3.55, 3.55, 0.5), (-0.4, 13.6, 0.76), (1.7, 2.95))],
    4: [("front", flat, (-5.3, 5.3, 0.53), (-0.5, 16.0, 0.8), (1.13, 2.15, 3.1, 4.0)),
        ("vault", across, (-2.95, 2.95, 0.49), (-2.7, 0.72, 0.86), (3.1, 4.2, 5.17))],
    6: [("front", flat, (-4.4, 4.4, 0.52), (3.2, 9.4, 0.76), (-1.9, -0.95, 0.0, 0.98, 1.9, 2.6))],
    7: [("front", flat, (-4.4, 4.4, 0.52), (3.2, 9.4, 0.76), (-1.9, -0.95, 0.0, 0.98, 1.9, 2.6))],
    "trough": [("stone", flat, (-30.2, -1.36, 0.5), (-10.6, 0.8, 0.56), (-2.0, -0.98, -0.05, 0.98, 2.1))],
}


def cells(r, shape, along, beds, layers):
    n = 2 * max(1, round((along[1] - along[0]) / along[2] / 2))
    m = max(1, round((beds[1] - beds[0]) / beds[2]))
    us, vs = np.linspace(along[0], along[1], n + 1), np.linspace(beds[0], beds[1], m + 1)
    du, dv = us[1] - us[0], vs[1] - vs[0]
    P = np.zeros((n + 1, m + 1, len(layers), 3))
    for i, u in enumerate(us):
        for k, v in enumerate(vs):
            for l, t in enumerate(layers):
                inner = 0 < l < len(layers) - 1
                P[i, k, l] = shape(u + du * r.uniform(-0.13, 0.13) * (0 < i < n), v + dv * r.uniform(-0.075, 0.075) * (0 < k < m), t + 0.09 * r.uniform(-1, 1) * inner)
    out = []
    for k in range(m):
        for l in range(len(layers) - 1):
            i = 0
            while i < n:
                e = min(n, i + (1 if i == 0 and (k + l) % 2 else 2))
                out.append((k, i, l, cell(P, i, e, k, l)))
                i = e
    return out


def cell(P, i0, i1, k, l):
    at, points, faces = {}, [], []
    def node(i, b, c):
        if (i, b, c) not in at: at[i, b, c] = len(points); points.append(P[i, b, c])
        return at[i, b, c]
    def quad(a, b, c, d, turn):
        faces.extend([(a, c, b), (a, d, c)] if turn else [(a, b, c), (a, c, d)])
    for i in range(i0, i1):
        for b in (k, k + 1): quad(node(i, b, l), node(i + 1, b, l), node(i + 1, b, l + 1), node(i, b, l + 1), b > k)
        for c in (l, l + 1): quad(node(i, k, c), node(i + 1, k, c), node(i + 1, k + 1, c), node(i, k + 1, c), c == l)
    for i in (i0, i1): quad(node(i, k, l), node(i, k + 1, l), node(i, k + 1, l + 1), node(i, k, l + 1), i == i0)
    return solid(points, faces)


def size(m):
    p = np.asarray(m.to_mesh().vert_properties)[:, :3].astype(float)
    best = None
    for a in np.arange(0, math.pi / 2, math.pi / 18):
        q = np.array([np.ptp(p[:, 0] * math.cos(a) + p[:, 2] * math.sin(a)), np.ptp(p[:, 1]), np.ptp(p[:, 2] * math.cos(a) - p[:, 0] * math.sin(a))])
        if best is None or q.max() < best.max(): best = q
    return best


def near(a, b, gap=0.02):
    a, b = a.bounding_box(), b.bounding_box()
    return all(a[k] < b[k + 3] + gap and b[k] < a[k + 3] + gap for k in range(3))


def stamp(m):
    b = np.round(np.array(m.bounding_box()), 2) + 0.0
    return hashlib.sha1(f"{m.volume():.2f} {m.surface_area():.1f} {m.num_tri()} {b.tolist()}".encode()).hexdigest()[:12]


def frame(w):
    from gatehouse import stream as t
    return t.Site(w, "trough", t.EAST, t.SILL, (t.EAST[0] - t.WEST[0], t.EAST[1] - t.WEST[1]))


def split(w, number):
    g = Gate(w, number) if number != "trough" else frame(w)
    items = [q for q in w.items if q["op"] == "add" and q["piece"] == g.name and q["owners"]]
    whole = max((q["solid"] for q in items), key=lambda m: m.volume())
    owners = {k: v for q in items for k, v in q["owners"].items()}
    mark = stamp(whole)
    blocks = []
    for what, shape, along, beds, layers in PLANS[number]:
        grid = [(k, i, l, m.transform(g.m)) for k, i, l, m in cells(w.rng(f"{g.name} breach {what}"), shape, along, beds, layers)]
        cover = Manifold.batch_boolean([m for *_, m in grid], m3.OpType.Add)
        rest = whole ^ cover
        done, bits = [], []
        for k, i, l, m in grid:
            for q in (rest ^ m).decompose():
                (done if q.volume() > 0.05 else bits).append([k, i, l, q])
        lost = 0.0
        for k, i, l, q in sorted(bits, key=lambda b: -b[3].volume()):
            for b in sorted((b for b in done if near(b[3], q)), key=lambda b: abs(b[0] - k) + abs(b[1] - i) + abs(b[2] - l)):
                u = b[3] + q
                if len(u.decompose()) == 1 and max(size(u)) < 1.45: b[3] = u; break
            else: lost += q.volume()
        done.sort(key=lambda b: b[:3])
        for n, b in enumerate(done): blocks.append((f"{g.name}/{what}/{n}", b[3]))
        volume = sum(b[3].volume() for b in done)
        big = max(done, key=lambda b: max(size(b[3])))
        print(f"{g.name}/{what:6s} {len(done):4d} blocks  {rest.volume():7.1f} m3, in blocks {volume:7.1f}, crumbs left out {lost:.2f}; longest {max(size(big[3])):.2f} m, heaviest {max(b[3].volume() for b in done):.2f} m3, smallest {min(b[3].volume() for b in done):.2f}", flush=True)
        whole = whole - cover
    return blocks, owners, mark


def arrays(blocks, owners):
    P, T, K, G, base = [], [], [], [], 0
    own = {k: (v[0], 0) for k, v in owners.items()}
    for n, (name, m) in enumerate(blocks):
        ids = {o for o in m.to_mesh64().run_original_id}
        p, t, kind, _ = world.arrays(m, {o: own.get(o, ("rubble", 0)) for o in ids}, -5)
        P.append(p); T.append(t + base); K.append(kind); G.append(np.full(len(t), n + 1, np.int32)); base += len(p)
    return map(np.concatenate, (P, T, K, G))


def main(out, numbers):
    start = time.time()
    w = world.World(); world.build(["gates"], w)
    blocks, owners, marks = [], {}, []
    for n in numbers:
        b, o, mark = split(w, n); blocks += b; owners.update(o); marks.append(f"{n if n == 'trough' else f'gate/{n}'} {mark} {len(b)}")
    p, t, kind, tag = arrays(blocks, owners)
    w.places, w.ways, w.copies, w.tables = [], [], [], {}
    world.save(out, p, t, kind, tag, ["none:none"] + [f"gates:{name}" for name, _ in blocks], w)
    with open(out + ".from", "w") as f: f.write(time.strftime("cut %Y-%m-%d %H:%M\n") + "\n".join(marks) + "\n")
    print(f"{out}.vmsh  {len(blocks)} blocks  {len(t)} triangles  {time.time() - start:.1f} s")


def stale(out):
    marks = dict(l.split()[:2] for l in open(out + ".from").read().splitlines()[1:])
    w = world.World(); world.build(["gates"], w)
    for name, mark in marks.items():
        now = stamp(max((q["solid"] for q in w.items if q["op"] == "add" and q["piece"] == name and q["owners"]), key=lambda m: m.volume()))
        print(name, "fits" if now == mark else f"STALE: cut from {mark}, the gate is now {now}")


if __name__ == "__main__" and sys.argv[1:2] == ["check"]:
    stale(sys.argv[2])
elif __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(world.ROOT, "try", "gate-breach"), [n if n == "trough" else int(n) for n in sys.argv[2].split(",")] if len(sys.argv) > 2 else list(PLANS))

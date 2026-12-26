import json, os, sys
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "parts"))
from world import World, Manifold, m3, hull, round_


def lane(points, side=0.3, low=0.06, high=2.25):
    out = []
    for a, b in zip(points, points[1:]):
        a, b = (np.array([*p[:3], p[3] if len(p) > 3 else 1.7], float) for p in (a, b))
        d = b[[0, 2]] - a[[0, 2]]
        long = np.hypot(*d)
        d = d / long if long > 1e-6 else np.array([1.0, 0.0])
        n = np.array([-d[1], d[0]])
        out.append(hull([(p[0] + e * n[0] * (p[3] + side) / 2, p[1] + y, p[2] + e * n[1] * (p[3] + side) / 2) for p in (a, b) for e in (-1, 1) for y in (low, high)]))
    return Manifold.batch_boolean(out, m3.OpType.Add)


def kept(w):
    import hashlib, pickle, plan, towers
    seed = hashlib.md5()
    for p in (towers.__file__, plan.__file__, "Build/Form/ward-near.json", __file__):
        seed.update(open(p, "rb").read())
    seed.update(np.asarray(w.ground.h, "<f4").tobytes())
    p = os.environ.get("WARD_KEPT", "/tmp") + "/wardkept." + seed.hexdigest()[:16]
    if os.path.exists(p):
        both = tuple({n: Manifold(m3.Mesh(vert_properties=v, tri_verts=t)) for n, (v, t) in g.items()} for g in pickle.load(open(p, "rb")))
        if all(q.num_tri() for g in both for q in g.values()):
            return both
    both = gather(w)
    out = []
    for g in both:
        out.append({})
        for n, q in g.items():
            m = q.to_mesh()
            out[-1][n] = (np.asarray(m.vert_properties[:, :3], "<f4"), np.asarray(m.tri_verts, "<u4"))
    pickle.dump(out, open(p, "wb"))
    return both


def gather(w):
    import towers
    other = World(w.ground)
    other.part = "towers"
    towers.flights(other)
    free, body = {}, {}
    for name, part, points in other.ways:
        p, q = np.array(points[0][:3], float), np.array(points[1][:3], float)
        d = (p - q) * [1, 0, 1]
        d = d / np.linalg.norm(d)
        free["stair " + name] = lane(points) + lane([np.r_[(p + d * 1.3)[0], max(p[1], w.ground(*(p + d * 1.3)[[0, 2]]) + 0.12), (p + d * 1.3)[2]], p])
    for q in other.items:
        if q["op"] == "add":
            body["stone of " + q["piece"]] = q["solid"]
    near = json.load(open("Build/Form/ward-near.json"))
    for name, x, y, z, fx, fz, wide in near["doors"]:
        s = np.array([-fz, fx])
        free["door " + name] = hull([(x + fx * o + s[0] * e, y + h, z + fz * o + s[1] * e) for o in (0.05, 1.2) for e in (-wide / 2 - 0.15, wide / 2 + 0.15) for h in (0.06, 2.1)])
    for name, points in near["ways"]:
        free["way " + name] = lane(points, 0.0, 0.1, 2.6)
    free["ramp west"] = lane([(p[0], p[2], p[1], p[3]) for p in near["ramps"]["6"]][::3], 0.1, 0.1, 3.5)
    free["ramp east"] = lane([(p[0], p[2], p[1], p[3]) for p in near["ramps"]["7"]][::3], 0.1, 0.1, 3.5)
    free["crown stair drum"] = round_((-7.9, -4.05), 1.82 + 0.3, 5, 24, sides=24)
    return free, body


GROUNDED = {"yard works", "terrace steps"}
ADJOINING = {frozenset(q) for q in (
    ("long stable", "joiner's shed"), ("flour store", "guest house"), ("flour store", "poultry house"),
    ("chandler", "dyer"), ("cider house", "cloth store"), ("fuel store", "larder"), ("butcher", "smokehouse"), ("brewhouse", "ramp/6"),
    ("barracks", "gate yards"), ("spring", "tally house"), ("castle stream", "mill race"), ("geared haul", "keep stair"))}


BURIED = {frozenset(("castle stream", "ramp/6")): 11.15}


def meant(a, b, top=99.0):
    return top < BURIED.get(frozenset((a, b)), -99.0) or bool(GROUNDED & {a, b}) or frozenset((a, b)) in ADJOINING or {a[:13], b[:13]} == {"castle stream", "stream bridge"}


def run(w):
    import time
    t = time.time()
    free, body = kept(w)
    print("stairs and doors gathered", round(time.time() - t, 1), "s")
    mine = []
    for q in w.items:
        if q["op"] == "add":
            names = [v[1] for v in (q["owners"] or {}).values()]
            mine.append((names[0].split("/")[-1].split(".")[0] if names else str(q["piece"]), q["solid"]))
    bad = 0
    for label, least, group in (("BLOCKS", 0.002, free), ("INSIDE", 0.15, body)):
        for name, space in group.items():
            a = np.array(space.bounding_box())
            for who, shape in mine:
                b = np.array(shape.bounding_box())
                if (a[:3] > b[3:]).any() or (b[:3] > a[3:]).any():
                    continue
                c = space ^ shape
                if c.volume() > least:
                    q = np.array(c.bounding_box())
                    bad += 1
                    print(f"{label} {name}: {who} {c.volume():.3f} m3, x {q[0]:.2f}..{q[3]:.2f} y {q[1]:.2f}..{q[4]:.2f} z {q[2]:.2f}..{q[5]:.2f}")
    boxes, both = [np.array(shape.bounding_box()) for _, shape in mine], {}
    for i, (who, shape) in enumerate(mine):
        for j in range(i + 1, len(mine)):
            other, a, b = mine[j][0], boxes[i], boxes[j]
            if other == who or other.startswith(who) or who.startswith(other) or (a[:3] > b[3:]).any() or (b[:3] > a[3:]).any():
                continue
            c = shape ^ mine[j][1]
            if c.volume() > 0.02:
                q = both.setdefault(tuple(sorted((who, other))), [0.0, np.array(c.bounding_box())])
                q[0] += c.volume()
    for (who, other), (much, q) in sorted(both.items(), key=lambda e: -e[1][0]):
        flat = {"paving", "drains west", "drains upper", "none", "ground"} & {who, other}
        real = not flat and much > 0.25 and not meant(who, other, q[4])
        bad += real
        print(f"{'BOTH' if real else 'OVER'} {who} and {other} {much:.3f} m3, x {q[0]:.2f}..{q[3]:.2f} y {q[1]:.2f}..{q[4]:.2f} z {q[2]:.2f}..{q[5]:.2f}")
    whole = [q["solid"] for q in w.items if q["op"] == "add"]
    for what, name, x, y, z, *rest in w.places:
        if what == "flue" and rest[-1] == w.part:
            hole = Manifold.cube((0.12, 1.4, 0.12)).translate((x - 0.06, y - 1.0, z - 0.06))
            left = sum((hole ^ s).volume() for s in whole if not (np.array(s.bounding_box()[:3]) > np.array(hole.bounding_box())[3:]).any() and not (np.array(s.bounding_box()[3:]) < np.array(hole.bounding_box())[:3]).any())
            if left > 0.002:
                bad += 1
                print(f"CLOSED flue {name} at {x:.1f} {y:.1f} {z:.1f}: {left:.4f} m3")
    for what, name, x, y, z, *rest in w.places:
        if what != "door" or rest[-1] != w.part:
            continue
        fx, fz, wide, tall = map(float, rest[:4])
        if fx == fz == 0:
            continue
        own = name.replace("_", " ")
        lane_ = min(0.72, wide - 0.14)
        for sense, low, high in ((1, 0.32, min(1.85, tall - 0.04)), (-1, 0.12, min(1.8, tall - 0.12))):
            best = None
            for shift in np.linspace(-(wide - lane_) / 2 + 0.04, (wide - lane_) / 2 - 0.04, 4):
                p = [(x + sense * fx * o - fz * e, y + h, z + sense * fz * o + fx * e) for o in (0.12, 1.0) for e in (shift - lane_ / 2, shift + lane_ / 2) for h in (low, high)]
                space = hull(p)
                a = np.array(space.bounding_box())
                total, who_ = 0.0, None
                for who, shape in mine:
                    b = np.array(shape.bounding_box())
                    if (a[:3] > b[3:]).any() or (b[:3] > a[3:]).any():
                        continue
                    c = space ^ shape
                    if c.volume() > 0.004:
                        total += c.volume()
                        who_ = (who, np.array(c.bounding_box()))
                if best is None or total < best[0]:
                    best = (total, who_)
            if best[0] > 0.022:
                q = best[1][1]
                bad += 1
                print(f"DOOR {own} {'outside' if sense > 0 else 'inside'}: {best[1][0]} {best[0]:.3f} m3, x {q[0]:.2f}..{q[3]:.2f} y {q[1] - y:.2f}..{q[4] - y:.2f} above sill, z {q[2]:.2f}..{q[5]:.2f}")
        step = y - w.ground(x + fx * 1.0, z + fz * 1.0)
        if not -0.5 < step < 0.75 and y - w.ground(x, z) < 1.0:
            bad += 1
            print(f"SILL {own}: {step:.2f} m above the ground 1 m outside")
    blind = 0
    for what, name, x, y, z, *rest in w.places:
        if what not in ("slit", "window") or rest[-1] != w.part:
            continue
        fx, fz, wide, tall = map(float, rest[:4])
        if fx == fz == 0:
            continue
        k = min(0.1, wide * 0.4)
        space = hull([(x + fx * o - fz * e, y + h, z + fz * o + fx * e) for o in (-0.95, 1.1) for e in (-k, k) for h in (tall * 0.3, tall * 0.6)])
        a = np.array(space.bounding_box())
        stop = {}
        for who, shape in mine:
            b = np.array(shape.bounding_box())
            if (a[:3] > b[3:]).any() or (b[:3] > a[3:]).any():
                continue
            c = (space ^ shape).volume() / space.volume()
            if c > 0.02:
                stop[who] = round(c, 2)
        if stop:
            blind += 1
            print(f"BLIND {name.replace('_', ' ')} at {x:.1f} {y:.1f} {z:.1f}: {stop}")
    print("blind windows:", blind)
    import sys, wardwalk
    bad += wardwalk.run(w, [q for n, q in body.items()], sys.modules["wards"].LANES)[0]
    print("clashes:", bad)

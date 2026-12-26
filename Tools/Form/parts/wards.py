from world import *
import rampway
import yards

BED, ONE, TWO = (np.array(v) / np.linalg.norm(v) for v in ((0.133, 0.987, -0.084), (0.94, -0.10, 0.33), (-0.36, 0.12, 0.93)))
PLACE = "yard/"
FEET = []
HOUSES = {}


def lattice(i, j, k, seed):
    n = (i * 374761393 + j * 668265263 + k * 2147483647 + seed * 1013904223) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 32767.5 - 1


def noise(p, size, seed=0):
    q = np.asarray(p, float) / size
    i = np.floor(q).astype(np.int64)
    f = q - i
    f = f * f * (3 - 2 * f)
    out = 0
    for a in (0, 1):
        for b in (0, 1):
            for c in (0, 1):
                k = (f[:, 0] if a else 1 - f[:, 0]) * (f[:, 1] if b else 1 - f[:, 1]) * (f[:, 2] if c else 1 - f[:, 2])
                out = out + k * lattice(i[:, 0] + a, i[:, 1] + b, i[:, 2] + c, seed)
    return out


def straw(a, d, top, seed):
    shape = np.shape(a)
    a, d = np.ravel(np.asarray(a, float)), np.ravel(np.asarray(d, float))
    run = np.c_[a / 0.5, d / 2.6, 0 * a]
    lie = np.c_[a, d, 0 * a]
    worn = noise(lie, 1.5, seed + 1)
    cap = smooth(-0.7, -0.6, d - top)
    return (0.11 * noise(run, 1.0, seed) - 0.2 * np.maximum(0, worn - 0.1) + 0.06 * noise(lie, 0.5, seed + 3) + (0.11 + 0.03 * noise(lie, 0.6, seed + 2)) * cap).reshape(shape)


def shift(p, size, seed=0):
    return np.c_[noise(p, size, seed + 1), noise(p, size, seed + 2), noise(p, size, seed + 3)]


def marks(a, b, step, r=None, wander=0.2):
    n = max(1, int(round(abs(b - a) / step)))
    k = np.arange(n + 1) / n
    if r is not None and n > 1:
        k[1:-1] += r.uniform(-wander, wander, n - 1) / n
    return list(a + (b - a) * k)


def smooth(a, b, x):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


class Local:
    def __init__(s, quad, floor, seed, sway=0.045, sag=0.0, eave=99.0, lean=(0.0, 0.0)):
        s.q = np.array(quad, float)
        a, b, c, d = s.q
        s.U = float(np.hypot(*(b - a)) + np.hypot(*(c - d))) / 2
        s.V = float(np.hypot(*(d - a)) + np.hypot(*(c - b))) / 2
        s.floor, s.seed, s.sway, s.sag, s.eave, s.lean, s.batter = floor, seed, sway, sag, eave, lean, 0.0
        s.across, s.low = False, 1.0

    def __call__(s, p, wear=0.0):
        p = np.asarray(p, float).reshape(-1, 3)
        a, y, b = p[:, 0] / s.U, p[:, 1], p[:, 2] / s.V
        A, B, C, D = s.q
        q = np.outer((1 - a) * (1 - b), A) + np.outer(a * (1 - b), B) + np.outer(a * b, C) + np.outer((1 - a) * b, D)
        if s.sag:
            t, long = (b, s.V) if s.across else (a, s.U)
            t = np.clip(t, 0, 1) ** s.low
            y = y - s.sag * (0.62 * 4 * t * (1 - t) + 0.38 * np.sin(math.pi * max(1, round(long / 5.5)) * t) ** 2) * smooth(s.eave, s.eave + 1.6, y)
        if s.batter:
            mid = s.q.mean(axis=0)
            q = q + (q - mid) / (min(s.U, s.V) / 2) * (s.batter * np.clip(s.eave - y, 0, s.eave))[:, None]
        up = np.clip(y, 0, 8)
        o = np.c_[q[:, 0] + s.lean[0] * up, s.floor + y, q[:, 1] + s.lean[1] * up]
        o = o + shift(o, 2.7, s.seed) * [s.sway, s.sway * 0.35, s.sway]
        if wear:
            o = o + shift(o, 0.83, s.seed + 9) * wear + shift(o, 0.31, s.seed + 19) * wear * 0.4
        return o

    def spot(s, u, v):
        q = s([(u, 0, v)])[0]
        return float(q[0]), float(q[2])

    def way(s, du, dv):
        a, b = s([(s.U / 2, 0, s.V / 2)])[0], s([(s.U / 2 + du, 0, s.V / 2 + dv)])[0]
        d = np.array([b[0] - a[0], b[2] - a[2]])
        return d / np.hypot(*d)


def lump(at, us, vs, ks, low, top, wear=0.0, flip=0):
    lo = low if callable(low) else (lambda u, v: np.full(np.shape(u), float(low)))
    hi = top if callable(top) else (lambda u, v: np.full(np.shape(u), float(top)))
    nu, nv, nk = len(us), len(vs), len(ks)
    I, J, K = np.meshgrid(np.arange(nu), np.arange(nv), np.arange(nk), indexing="ij")
    u, v, k = np.array(us)[I].ravel(), np.array(vs)[J].ravel(), np.array(ks)[K].ravel()
    a, b = lo(u, v), hi(u, v)
    p = np.c_[u, a + (b - a) * k, v]
    n = lambda i, j, k: (i * nv + j) * nk + k
    f = []

    def quad(a, b, c, d, odd):
        f.extend([(a, b, c), (a, c, d)] if odd else [(a, b, d), (b, c, d)])
    for i in range(nu - 1):
        for j in range(nv - 1):
            quad(n(i, j, 0), n(i + 1, j, 0), n(i + 1, j + 1, 0), n(i, j + 1, 0), (i + j + flip) % 2)
            quad(n(i, j, nk - 1), n(i, j + 1, nk - 1), n(i + 1, j + 1, nk - 1), n(i + 1, j, nk - 1), (i + j + flip) % 2)
    for i in range(nu - 1):
        for k in range(nk - 1):
            quad(n(i, 0, k), n(i, 0, k + 1), n(i + 1, 0, k + 1), n(i + 1, 0, k), (i + k) % 2)
            quad(n(i, nv - 1, k), n(i + 1, nv - 1, k), n(i + 1, nv - 1, k + 1), n(i, nv - 1, k + 1), (i + k) % 2)
    for j in range(nv - 1):
        for k in range(nk - 1):
            quad(n(0, j, k), n(0, j + 1, k), n(0, j + 1, k + 1), n(0, j, k + 1), (j + k) % 2)
            quad(n(nu - 1, j, k), n(nu - 1, j, k + 1), n(nu - 1, j + 1, k + 1), n(nu - 1, j + 1, k), (j + k) % 2)
    f = np.array(f)
    used, back = np.unique(f, return_inverse=True)
    q = at(p[used], wear) if wear else at(p[used])
    return solid(q, back.reshape(-1, 3))


def sweep(polys, place, cap=None):
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(polys[0], polys[0][1:] + polys[0][:1]))
    n, m = len(polys[0]), len(polys)
    if area < 0:
        polys = [p[::-1] for p in polys]
        cap = cap and [(n - 1 - c, n - 1 - b, n - 1 - a) for a, b, c in cap]
    points = np.concatenate([place(k, np.array(p, float)) for k, p in enumerate(polys)])
    f = []
    for k in range(m - 1):
        for i in range(n):
            a, b, c, d = k * n + i, k * n + (i + 1) % n, (k + 1) * n + (i + 1) % n, (k + 1) * n + i
            f += [(a, b, c), (a, c, d)] if (i + k) % 2 else [(a, b, d), (b, c, d)]
    f += [(a, c, b) for a, b, c in cap or fan(polys[0])]
    f += [((m - 1) * n + a, (m - 1) * n + b, (m - 1) * n + c) for a, b, c in cap or fan(polys[-1])]
    return solid(points, f)


def beam(at, a, b, wide, tall, r=None, up=(0, 1, 0), parts=None, taper=0.0):
    a, b, up = np.array(a, float), np.array(b, float), np.array(up, float)
    d = b - a
    long = np.linalg.norm(d)
    d /= long
    side = np.cross(up, d)
    side /= np.linalg.norm(side)
    up = np.cross(d, side)
    parts = parts or (max(2, int(round(long / 2.8))) if r is not None and long > 1.3 else max(1, int(round(long / 3.2))))
    much = (0.0, 0.0)
    if r is not None and parts > 1:
        k = min(0.04, 0.012 * long)
        much = float(r.uniform(0.35, 1.0) * r.choice([-1, 1])) * k, float(r.uniform(0.15, 0.6)) * k * (-1 if abs(up[1]) > 0.7 else 1 if r.random() < 0.5 else -1)
    polys, spots = [], []
    for k in range(parts + 1):
        t = k / parts
        w, h = wide / 2 * (1 - taper * t), tall / 2 * (1 - taper * t)
        j = (lambda: 0.0) if r is None else (lambda: r.uniform(-0.09, 0.09))
        polys.append([(-w * (1 + j()), -h * (1 + j())), (w * (1 + j()), -h * (1 + j())), (w * (1 + j()), h * (1 + j())), (-w * (1 + j()), h * (1 + j()))])
        bow = math.sin(math.pi * t) * (1.0 if r is None else float(r.uniform(0.75, 1.15)))
        spots.append(a + d * long * t + (side * much[0] + up * much[1]) * bow)
    return sweep(polys, lambda k, q: at(spots[k] + np.outer(q[:, 0], side) + np.outer(q[:, 1], up)))


def pipe(at, way, line, radius, sides=8):
    q, d = np.array(line, float), np.array((way[0], way[1]), float) / np.hypot(way[0], way[1])
    t = np.gradient(q, axis=0)
    t /= np.linalg.norm(t, axis=1)[:, None]
    ring = [(radius * math.cos(2 * math.pi * (k + 0.5) / sides), radius * math.sin(2 * math.pi * (k + 0.5) / sides)) for k in range(sides)]

    def place(k, p):
        o, y = q[k, 0] - p[:, 1] * t[k, 1], q[k, 1] + p[:, 1] * t[k, 0]
        return np.c_[at[0] + d[0] * o - d[1] * p[:, 0], y, at[1] + d[1] * o + d[0] * p[:, 0]]
    j = sweep([ring] * len(q), place)
    return j if j.volume() > 0 else sweep([ring[::-1]] * len(q), lambda k, p: place(k, p * (-1, 1)))


def blockof(at, u0, u1, y0, y1, v0, v1, r=None, soft=0.03, top=None):
    pts = []
    for u, su in ((u0, 1), (u1, -1)):
        for v, sv in ((v0, 1), (v1, -1)):
            for y, sy in ((y0, 1), (y1, -1)):
                j = (lambda: 0.0) if r is None else (lambda: float(r.uniform(-0.3, 1.0)) * soft)
                pts.append((u + su * j(), (y if y == y0 or top is None else top(u, v)) + sy * abs(j()) * 0.7, v + sv * j()))
    return hull(at(pts))


FINE = ("frame", "lintel", "cruck")
THIN = {"smithy": -0.05, "stable": 0.044, "barracks": -0.044, "brewhouse": -0.05, "armoury": -0.05, "wood store": -0.032, "timber barn": -0.05, "latrine": -0.05, "kennels": -0.044, "well": -0.05, "spring": -0.05, "bakehouse": -0.05, "kitchen": -0.044, "kitchen garden": -0.05, "storehouse": -0.038, "granary": -0.032, "cistern": -0.05, "pass lodging": -0.044, "wood yard": -0.044, "ostler's house": -0.05, "ostler's house shed": 0.044, "long stable": 0.032, "harness house": -0.038, "old hall": -0.02, "saddler shed": -0.05, "wash house": 0.044, "dyer": -0.05, "chandler": -0.032, "cordwainer": -0.05, "arrow store": 0.032, "oat store": -0.05, "herdsman's cot": -0.05, "mill race": -0.05, "mill": -0.05, "fuel store": -0.044, "muleteers' shed": -0.05, "larder": -0.05, "guest house": -0.044, "guest house shed": -0.05, "infirmary": -0.032, "flour store": -0.05, "poultry house": 0.044, "candle house": -0.05, "clerk's house": 0.032, "constable's house": 0.038, "cloth store": -0.05, "plumber's shop": 0.044, "cider house": 0.038, "joiner's shed": 0.044, "cooper": -0.05, "priest's house": -0.044, "salt house": -0.05, "porter's lodge": -0.05, "dovecote": -0.05, "castle stream": -0.05, "stream footbridge 1": -0.05, "stream bridge 2": -0.05, "stream footbridge 3": -0.05, "stream bridge 4": 0.044, "stream footbridge 6": -0.05, "stream bridge 7": -0.044, "stream bridge 8": 0.038, "stream stop board": -0.05, "west terrace privy": -0.038, "barracks privy": -0.05, "east terrace privy": -0.05, "yard works": -0.05, "geared haul": -0.05, "terrace steps": -0.05, "keep stair": -0.05, "gate yards": -0.05, "paving": -0.05, "drains upper": -0.05, "pass stables": -0.044}


def smoothed(body, thin, s=None):
    if body is None or not thin:
        return body
    from towers import crossings
    out, boxes = body, []
    for k in (thin / 4, thin / 2, thin) if thin < 0 else (thin,):
        out = out.simplify(abs(k))
    flat = out
    for _ in range(4):
        bad = crossings(out, least=0.008)
        if not len(bad):
            break
        boxes += [Manifold.cube([0.12] * 3, True).translate((x, y, z)) for x, y, z, _ in bad]
        rough = Manifold.batch_boolean(boxes, m3.OpType.Add).as_original()
        s.owners[rough.original_id()] = ("rubble", PLACE + s.name)
        out = (flat - rough).simplify(0.004) + (body ^ rough)
    return out


class Build:
    def __init__(s, w, name, seed=None):
        s.w, s.name, s.r, s.run, s.body, s.owners = w, name, w.rng(name), [], None, {}
        s.mode = "add"
        s.last, s.after = [], []
        s.fine, s.runfine = None, []

    def late(s, shape, kind="opening", part=""):
        s.last.append((shape, kind, part))

    def _flush(s):
        for run, body in (("run", "body"), ("runfine", "fine")):
            shapes, whole = getattr(s, run), getattr(s, body)
            if shapes and not (whole is None and s.mode == "cut"):
                j = Manifold.batch_boolean(shapes, m3.OpType.Add)
                setattr(s, body, j if whole is None else (whole + j if s.mode == "add" else whole - j))
            setattr(s, run, [])

    def _put(s, mode, shape, kind, part):
        if shape.is_empty():
            return
        if mode != s.mode:
            s._flush()
            s.mode = mode
        shape = shape.as_original()
        s.owners[shape.original_id()] = (kind, PLACE + s.name + ("." + part if part else ""))
        fine = kind in ("thatch", "lead") or isinstance(kind, dict) and kind.get("top") == "thatch" or kind == "timber" and part in FINE
        if mode == "cut" or not fine:
            s.run.append(shape)
        if mode == "cut" or fine:
            s.runfine.append(shape)

    def add(s, shape, kind, part=""):
        s._put("add", shape, kind, part)

    def cut(s, shape, kind="opening", part=""):
        s._put("cut", shape, kind, part)

    def join(s):
        for q in s.last:
            s.cut(*q)
        s._flush()
        for q in s.after:
            s.add(*q)
        s._flush()
        for name, way in getattr(s.w, "smoke", ()):
            if name != s.name and any(q is not None and (q ^ way).volume() > 1e-4 for q in (s.body, s.fine)):
                s.cut(way, "rubble", "chimney gap")
        s._flush()

    def done(s):
        s.join()
        s.w.add(s.whole(float(os.environ.get("WARD_THIN", THIN.get(s.name, 0.05)))), owners=s.owners)

    def whole(s, thin):
        rough, fine = (smoothed(q, k, s) for q, k in ((s.body, thin), (s.fine, min(abs(thin), 0.016))))
        return rough if fine is None else fine if rough is None else (rough + fine).simplify(0.004)


def listdoor(w, name, at, face, size, bar=0):
    known, base, k = w.tables.get("doors", {}), name, 2
    while name.replace(" ", "_") in known:
        name, k = f"{base} {k}", k + 1
    w.door(name, at, tuple(map(float, face)), size, bar)


def landcut(w, shape, kind="cut", piece="yard/ground"):
    w.cut(shape, kind, piece, scope="land")


def against(wall, index, s0, s1, depth, bite=0.4, skew=0.0, side=-1):
    leg = legs(wall)[index]
    h = leg.thick / 2
    return [tuple(leg.at(s, side * o)) for s, o in ((s0, h + depth + skew), (s1, h + depth - skew), (s1, h - bite), (s0, h - bite))]


def chord(wall, first, last, depth, bite=0.32, skew=0.0, side=-1):
    ends = []
    for index, t in (first, last):
        leg = legs(wall)[index]
        ends.append(np.array(leg.at(t, side * (leg.thick / 2 - bite)), float))
    d = (ends[1] - ends[0]) / np.hypot(*(ends[1] - ends[0]))
    n = np.array([-d[1], d[0]])
    n = n if n @ (legs(wall)[first[0]].out * side) > 0 else -n
    return [tuple(ends[0] + n * (depth + bite + skew)), tuple(ends[1] + n * (depth + bite - skew)), tuple(ends[1]), tuple(ends[0])]


def turned(at, U, V, turn, r=None, off=0.0):
    c, q = math.cos(turn), math.sin(turn)
    j = (lambda: 0.0) if r is None else (lambda: float(r.uniform(-off, off)))
    return [(at[0] + (u + j()) * c + (v + j()) * q, at[1] - (u + j()) * q + (v + j()) * c) for u, v in ((-U / 2, V / 2), (U / 2, V / 2), (U / 2, -V / 2), (-U / 2, -V / 2))]


class House:
    def __init__(s, w, name, quad, eave, slope, roof="pent", thick=(0.6, 0.6, 0.6, 0.6), door=None, floor=None, sway=0.045, sag=0.05, rear=None, wear=0.045, kind="wall_face", lean=(0, 0), floor_kind="paving", fall=(0.0, 0.0), rise=0.0):
        s.w, s.name, s.b = w, name, Build(w, name)
        s.r = s.b.r
        s.eave, s.slope, s.roof, s.thick, s.kind = eave, slope, roof, thick, kind
        HOUSES[name] = s
        FEET.append((name, [tuple(map(float, q)) for q in quad]))
        g = w.ground
        trial = Local(quad, 0, 1, sway=0)
        s.U, s.V = trial.U, trial.V
        if floor is None:
            u, v = door or (s.U / 2, 0)
            n = np.array([0.0, -0.7]) if v <= 0 else np.array([0.0, 0.7]) if v >= s.V else np.array([-0.7, 0.0]) if u <= 0 else np.array([0.7, 0.0])
            floor = float(np.mean([g(*trial.spot(u + n[0] * k + (d if n[0] == 0 else 0), v + n[1] * k + (d if n[1] == 0 else 0))) for k in (0.6, 1.4) for d in (-0.4, 0.4)])) + 0.07 + rise
        s.floor = floor
        s.at = Local(quad, floor, int(s.r.integers(1, 9999)), sway, max(sag, 0.05), eave - 0.3, lean)
        s.at.batter = float(s.r.uniform(0.012, 0.03))
        s.at.across, s.at.low = roof == "cross", float(s.r.uniform(0.8, 1.25))
        rim = [trial.spot(u, v) for u in np.linspace(-0.4, s.U + 0.4, 7) for v in np.linspace(-0.4, s.V + 0.3, 5)]
        s.low = g.lowest(rim) - floor - 3.1
        tf, tr, tb, tl = thick
        s.room = (tl, s.U - tr, tf, s.V - tb)
        s.fall = fall
        ridge = s.V / 2 if roof == "gable" else None
        cross = s.U / 2 if roof == "cross" else None
        us = marks(0, s.U, 1.7, s.r) if cross is None else marks(0, cross, 1.7, s.r)[:-1] + marks(cross, s.U, 1.7, s.r)
        vs = marks(0, s.V, 1.7, s.r) if ridge is None else marks(0, ridge, 1.7, s.r)[:-1] + marks(ridge, s.V, 1.7, s.r)
        first = -s.low / (eave - s.low)
        ks = [0, first * 0.93] + [first + (1 - first) * t for t in ((0.2, 0.55, 1) if eave > 2.6 else (0.4, 1))]
        s.clad, s.gutter = "slate", False
        body = lump(s.at, us, vs, ks, s.low, (lambda u, v: np.full(np.shape(u), eave + 0.05)) if roof == "hip" else (lambda u, v: s.under(u, v) + 0.05), wear)
        m = body.to_mesh()
        q = np.asarray(m.vert_properties, float)[:, :3][np.asarray(m.tri_verts, int)]
        s.skin = q[:, 0], q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]
        s.b.add(body, dict(side=kind, top="wall_top"), "wall")
        u0, u1, v0, v1 = s.room
        fl = lambda u, v: fall[0] * (np.asarray(u) - (u0 + u1) / 2) + fall[1] * (np.asarray(v) - v0) + 0.018 * noise(np.c_[np.ravel(u), np.zeros(np.size(u)), np.ravel(v)], 0.9, 5).reshape(np.shape(u))
        s.fl = fl
        s.b.cut(lump(s.at, marks(u0, u1, 2.8, s.r), marks(v0, v1, 2.8, s.r), [0, 1], fl, 11.0, wear * 0.5), dict(side=kind, top=floor_kind, bottom="wall_top"), "wall")
        if rear is not None:
            back = max(g(*trial.spot(u, s.V - 0.1)) for u in np.linspace(u0, u1, 7)) - floor + 0.22
            s.rear = max(rear, back)
            s.b.cut(lump(s.at, marks(u0, u1, 1.2, s.r), [v1 - 0.12, s.V + 0.5], [0, 1], lambda u, v: s.rear + 0.05 * noise(np.c_[np.ravel(u), np.ravel(u) * 0, np.ravel(v)], 0.7, 8).reshape(np.shape(u)), 11.0), dict(side=kind, top="wall_top"), "wall")
        k = 0.16
        s.pit = lump(Local(quad, floor, s.at.seed, sway, 0, 99, lean), [u0 - k, (u0 + u1) / 2, u1 + k], [v0 - k, v1 + k], [0, 1], lambda u, v: fl(u, v) - 0.14, 3.4)
        landcut(w, s.pit)

    def under(s, u, v):
        u, v = np.asarray(u, float), np.asarray(v, float)
        if s.roof == "pent":
            d = v
        elif s.roof == "gable":
            d = np.minimum(v, s.V - v)
        elif s.roof == "cross":
            d = np.minimum(u, s.U - u)
        elif s.roof == "hip":
            d = np.minimum(np.minimum(v, s.V - v), np.minimum(u, s.U - u))
        else:
            d = 0 * u
        return s.eave + s.slope * d

    def side(s, side, a, n):
        a, n = np.asarray(a, float), np.asarray(n, float)
        return {"front": (a, n), "back": (a, s.V - n), "left": (n, a), "right": (s.U - n, a)}[side]

    def t(s, side):
        return s.thick[("front", "right", "back", "left").index(side)]

    def face(s, side, a, y):
        p, q = s.at([(float(u), y, float(v)) for u, v in (s.side(side, a, n) for n in (-0.6, 0.6))])
        A, E, F = s.skin
        d = q - p
        h = np.cross(d, F)
        k = (E * h).sum(1)
        ok = np.abs(k) > 1e-9
        k = np.where(ok, k, 1.0)
        m = p - A
        g = np.cross(m, E)
        u, v, t = (m * h).sum(1) / k, (g * d).sum(1) / k, (F * g).sum(1) / k
        t = t[ok & (u > -1e-4) & (v > -1e-4) & (u + v < 1.0001) & (t >= 0) & (t <= 1)]
        return -0.6 + 1.2 * float(t.min()) if len(t) else 0.0

    def setin(s, side, a0, a1, y0, y1, deep, proud=(0.006, 0.02), soft=0.025):
        r, pts = s.r, []
        j = lambda: float(r.uniform(-0.3, 1.0)) * soft
        for a, sa in ((a0, 1), (a1, -1)):
            for y, sy in ((y0, 1), (y1, -1)):
                for n in (s.face(side, a, y) - float(r.uniform(*proud)), deep):
                    u, v = s.side(side, a + sa * j(), n)
                    pts.append((float(u), y + sy * abs(j()) * 0.8, float(v)))
        return hull(s.at(pts))

    def hole(s, side, at, wide, sill, tall, splay=0.0, head="flat", name=None, what=None, lintel="timber", deep=None, jambs=False, leaf=None, out=0.5):
        thick = deep or s.t(side)
        r = s.r
        half = wide / 2
        if what == "door" and sill < 0.3 and wide >= 0.7:
            tall = max(tall, dict(arch=2.2, seg=2.1).get(head, 2.03))
        if what == "door" and sill < 0.3:
            tall = min([tall] + [float(s.under(*s.side(side, at + e * half, 0.0))) - 0.3 for e in (-1, 1)])

        def shape(w2, grow):
            if head == "arch":
                rise = w2 * 0.9
                return [(-w2, 0), (w2, 0)] + [(w2 * math.cos(math.pi * k / 7), tall - rise + grow + rise * math.sin(math.pi * k / 7)) for k in range(8)]
            if head == "seg":
                return [(-w2, 0), (w2, 0)] + [(w2 * c, tall + grow - 0.16 * w2 / half * c * c) for c in (1, 0.5, 0, -0.5, -1)]
            return [(-w2, 0), (w2, 0), (w2, tall + grow), (-w2, tall + grow)]
        stations = [(-out, half, 0), (min(0.24, thick * 0.45), half, 0), (thick + 0.35, half + splay * (thick + 0.35) / thick, splay * 0.45)]
        polys = [shape(b, g) for _, b, g in stations]

        def place(k, q):
            u, v = s.side(side, at + q[:, 0], np.full(len(q), stations[k][0]))
            return s.at(np.c_[u, sill + q[:, 1] - (0 if sill < 0.3 else 0.35 * splay * (k == 2)), v])
        s.b.cut(sweep(polys, place), dict(side="opening", top="step" if sill < 0.3 else "dressed"), "wall")
        if head == "flat" and lintel in ("timber", "stone"):
            wood = lintel == "timber"
            e0, e1 = r.uniform(0.16, 0.36, 2)
            y0 = sill + tall - 0.03
            s.b.add(s.setin(side, at - half - e0, at + half + e1, y0, y0 + float(r.uniform(0.19, 0.27)), thick * (0.7 if wood else 0.55)), "timber" if wood else "dressed", "lintel")
        if sill >= 0.3:
            e0, e1 = r.uniform(0.06, 0.2, 2)
            s.b.add(s.setin(side, at - half - e0, at + half + e1, sill - float(r.uniform(0.11, 0.19)), sill + 0.03, 0.26, (0.012, 0.045)), "dressed", "sill")
            o0, w0 = s.side(side, at - half + 0.02, -0.03)
            o1, w1 = s.side(side, at + half - 0.02, thick + 0.1)
            if sill < 2.0:
                landcut(s.w, lump(Local(s.at.q, s.floor, s.at.seed, s.at.sway, 0, 99, s.at.lean), sorted([float(o0), float(o1)]), sorted([float(w0), float(w1)]), [0, 1], sill - 0.06, sill + tall))
        elif sill < 0.3 and what != "stall":
            u0, v0 = s.side(side, at - half - 0.05, -0.2)
            u1, v1 = s.side(side, at + half + 0.05, thick * 0.6)
            s.b.add(blockof(s.at, min(u0, u1), max(u0, u1), sill - 0.3, sill + 0.05, min(v0, v1), max(v0, v1), r, 0.02), "step", "sill")
            if what == "door" and 0.7 <= wide:
                low = min(s.w.ground(*s.at.spot(*map(float, s.side(side, at + e * half * 0.7, o)))) for e in (-1, 0, 1) for o in (-0.5, -0.9)) - s.floor
                drop = sill + 0.05 - low
                n = int(math.ceil((drop + 0.06) / 0.17)) - 1
                if 0.2 < drop < 0.8:
                    for k in range(1, n + 1):
                        p0, q0 = s.side(side, at - half - 0.1 - 0.05 * k, -0.2 - 0.33 * k)
                        p1, q1 = s.side(side, at + half + 0.1 + 0.05 * k, -0.1)
                        s.b.add(blockof(s.at, min(p0, p1), max(p0, p1), low - 0.4, sill + 0.05 - drop * k / (n + 1), min(q0, q1), max(q0, q1), r, 0.02), "step", "doorstep")
            o0, w0 = s.side(side, at - half - 0.02, -1.5)
            o1, w1 = s.side(side, at + half + 0.02, thick * 0.8)
            landcut(s.w, lump(Local(s.at.q, s.floor, s.at.seed, s.at.sway, 0, 99, s.at.lean), sorted([float(o0), float(o1)]), sorted([float(w0), float(w1)]), [0, 1], sill - 0.1, tall + 1))
        if jambs:
            for e in (-1, 1):
                y, k = sill, int(r.integers(0, 2))
                while y < sill + tall - 0.1:
                    h = r.uniform(0.2, 0.52)
                    wide2 = (0.44 if k % 2 else 0.22) * r.uniform(0.75, 1.2)
                    if r.random() < 0.3:
                        y += h
                        k += 1
                        continue
                    a0, a1 = sorted((at + e * half, at + e * (half + wide2)))
                    s.b.add(s.setin(side, a0, a1, y, min(y + h, sill + tall + 0.1), 0.2, soft=0.03), "dressed", "jamb")
                    y += h
                    k += 1
        if leaf is not None:
            hinge, swing, inside = leaf
            t0 = thick * 0.62 if inside else 0.1
            a = at + hinge * (half - 0.0)
            ang = math.radians(swing)
            du, dn = -hinge * math.cos(ang), (1 if inside else -1) * math.sin(ang)
            q = [(a - du * 0.05, t0 - dn * 0.05), (a + du * (wide - 0.05), t0 + dn * (wide - 0.05))]
            (ua, va), (ub, vb) = (s.side(side, *p) for p in q)
            h = tall - 0.1
            s.b.add(beam(s.at, (float(ua), sill + 0.09 + h / 2, float(va)), (float(ub), sill + 0.09 + h / 2, float(vb)), 0.075, h, None, parts=1), "timber", "door")
        if name or what:
            mid = np.array(s.at([(*map(float, (s.side(side, at, n)[0], sill + tall / 2, s.side(side, at, n)[1])),) for n in (0.0, -1.0)]), float)
            (x, _, z), (x2, _, z2) = mid.tolist()
            f = np.array([x2 - x, z2 - z])
            f = f / np.hypot(*f)
            if (name or "").startswith(("hoist", "loft door")) and "barracks" not in s.name:
                s.w.place("window", f"{s.name} {name}", (x, s.floor + sill, z), f, (wide, tall))
            elif (what or "") == "door" and sill < 0.3:
                t0 = thick * 0.62
                shut = head != "stall" and thick >= 0.6 and leaf is not None and t0 + 0.27 < thick
                listdoor(s.w, f"{s.name} {name or 'door'}", (x, s.floor + sill, z), f, (wide, tall), -1 if shut else 0)
                if shut:
                    span = s.U if side in ("front", "back") else s.V
                    e = 1 if span - at > at else -1
                    far = min(1.3, (span - at if e > 0 else at) - half - 0.35)
                    for k, deep_ in ((e, far), (-e, 0.2)):
                        q = [s.side(side, at + k * (half + c), t0 + n) for c in (-0.05, deep_) for n in (0.08, 0.24)]
                        us, vs = sorted({round(float(p[0]), 3) for p in q}), sorted({round(float(p[1]), 3) for p in q})
                        if deep_ > 0.15:
                            s.b.cut(blockof(s.at, us[0], us[-1], sill + 0.98, sill + 1.14, vs[0], vs[-1]), "opening", "bar hole")
            else:
                s.w.place(what or ("door" if sill < 0.3 else "slit"), f"{s.name} {name or ''}".strip(), (x, s.floor + sill, z), f, (wide, tall))

    def slopes(s):
        U, V = s.U, s.V
        if s.roof == "pent":
            return [("front", U, V)]
        if s.roof == "gable":
            return [("front", U, V / 2), ("back", U, V / 2)]
        if s.roof == "cross":
            return [("left", V, U / 2), ("right", V, U / 2)]
        return []

    def on(s, side, a, d, n):
        c = 1 / math.hypot(1, s.slope)
        q = s.slope * c
        u, v = s.side(side, a, d - n * q)
        return np.c_[u, s.eave + s.slope * d + n * c, v]

    def cover(s, kind="slate", over=0.32, verge=0.12, gauge=0.3, top=0.0, ridge=True, spare=(), bare=None):
        r = s.r
        gauge *= 1.2
        if s.roof == "hip":
            if kind == "thatch":
                fat, k, seed = 0.34 * math.hypot(1, s.slope), 0.13, int(r.integers(1, 99))
                half = min(s.U, s.V) / 2
                ends = [-over, -over + 0.16] + marks(-over + 0.16, half - 0.7, 0.34, r, 0.2)[1:] + [half - 0.6] + marks(half - 0.6, half, 0.4, r, 0.1)[1:]

                def line(n):
                    mid = n - 2 * half
                    if mid < 0.3:
                        return ends[:-1] + [n / 2] + [n - e for e in ends[-2::-1]]
                    k = 2 * max(1, int(round(mid / 0.7)))
                    return ends + marks(half, n - half, mid / k, r, 0.2)[1:-1] + [n - e for e in ends[::-1]]

                def crown(u, v):
                    u, v = np.asarray(u, float), np.asarray(v, float)
                    d = -k * np.log(sum(np.exp(-e / k) for e in (u, s.U - u, v, s.V - v)))
                    rim = np.minimum(np.minimum(u, s.U - u), np.minimum(v, s.V - v)) + over
                    ends = np.minimum(u, s.U - u) < np.minimum(v, s.V - v)
                    n = straw(np.where(ends, v + 40, u), d, half, seed)
                    return s.eave + s.slope * d + fat * (0.45 + 0.55 * smooth(0, 0.3, rim)) + n * smooth(-0.1, 0.25, rim)
                s.b.add(lump(s.at, line(s.U), line(s.V), [0, 1], lambda u, v: s.under(u, v), crown, 0.03, flip=1), dict(side="thatch", top="thatch", bottom="timber"), "roof0")
                return
            thatch = False
            fat, q = 0.13, min(s.U, s.V) / 2
            lift = fat * math.hypot(1, s.slope)
            ends = [(q, s.V / 2), (s.U - q, s.V / 2)] if s.U >= s.V else [(s.U / 2, q), (s.U / 2, s.V - q)]
            def shell(o, up, belly, n):
                pts = []
                for t, bulge in ((0.0, 0.0), (0.35, belly), (0.7, belly * 0.8)):
                    m = -o + (q + o) * t
                    for u, v in ((m, m), (s.U - m, m), (s.U - m, s.V - m), (m, s.V - m)):
                        pts.append((u, s.eave + s.slope * m + up + bulge, v))
                    for k in range(1, n):
                        f = k / n
                        for u, v in ((m + (s.U - 2 * m) * f, m), (m + (s.U - 2 * m) * f, s.V - m)):
                            pts.append((u, s.eave + s.slope * m + up + bulge + (float(r.uniform(0, 0.05)) if belly else 0), v))
                return pts + [(u, s.eave + s.slope * q + up + belly, v) for u, v in ends]
            low = [(u, y - (lift + 0.04), v) for u, y, v in shell(over, lift, 0, 1)[:4]]
            skin = hull(s.at(shell(over, lift, 0.1 if thatch else 0.03, 5) + low))
            inner = hull(s.at(shell(over + 0.6, 0.0, 0, 1) + [(u, s.eave - 3, v) for u in (-1, s.U + 1) for v in (-1, s.V + 1)]))
            s.b.add(skin - inner, dict(side="thatch" if thatch else "roof", top="thatch" if thatch else "roof", bottom="timber"), "roof0")
            return
        for i, (side, long, reach) in enumerate(s.slopes()):
            if side in spare:
                continue
            reach = reach - top
            whole = reach
            if bare and side in bare:
                reach = reach * bare[side]
            c = 1 / math.hypot(1, s.slope)
            if reach < whole:
                for d in np.arange(reach + 0.12, whole - 0.1, 0.42):
                    q = [s.on(side, np.array([a]), np.array([d]), np.array([0.05]))[0] for a in (0.05, long - 0.05)]
                    s.b.add(beam(s.at, q[0], q[1], 0.08, 0.065, r, parts=1), "timber", "batten")
            stations = marks(-verge, long + verge, min(2.75 if kind != "thatch" else 0.62, (long + 2 * verge) / 2), r, 0.3)
            if kind in ("slate", "shingle"):
                tails, d, g = [], -over * c, gauge * c
                while d < reach - 0.6 * g:
                    tails.append(d)
                    d += g * r.uniform(0.92, 1.08)
                    g *= 0.985 if kind == "slate" else 1
                fat, thin = (0.135, 0.07) if kind == "slate" else (0.105, 0.062)
                from towers import crossings
                loose = [[(r.uniform(-0.035, 0.035) if k else r.uniform(-0.05, 0.02), r.uniform(-0.014, 0.014), r.uniform(-0.006, 0.006)) for k in range(len(tails))] for _ in stations]
                loose[0], loose[-1] = ([(0.024 + 0.3 * abs(j), e, f) for j, e, f in row] for row in (loose[0], loose[-1]))
                n = 2 + 2 * len(tails)
                low = list(range(2, n - 1, 2))
                closed = lambda half: [(k, k + 1, (k + 2) % n) for k in low] + [(1, a, b) for a, b in zip(low[:half], low[1:half + 1])] + [(0, 1, low[half])] + [(0, a, b) for a, b in zip(low[half:], low[half + 1:])]
                for part, half in ((1, 0), (1, -1), (1, 1), (0.8, -2), (0.8, 2), (0.6, 0)):
                    half = min(max(len(tails) // 2 + half, 0), len(tails) - 1)
                    polys = []
                    for row in loose:
                        top_line = []
                        for k, (t, (j, e, f)) in enumerate(zip(tails, row)):
                            end = tails[k + 1] if k + 1 < len(tails) else reach
                            top_line += [(t + (part * j if j < 0.02 else j), fat + e), (end + 0.02, thin + f)]
                        polys.append([(tails[0] + 0.04, 0.0), (reach, 0.0)] + top_line[::-1])
                    shape = sweep(polys, lambda k, q: s.at(s.on(side, np.full(len(q), stations[k]), q[:, 0], q[:, 1])), closed(half))
                    if not len(crossings(shape, least=0.008)):
                        break
                s.b.add(shape, dict(side="roof", bottom="timber"), f"roof{i}")
            elif kind == "thatch":
                polys = []
                n, seed = max(4, int(reach / 0.55)), int(r.integers(1, 99))
                for a in stations:
                    e = -over * c + r.uniform(-0.05, 0.05)
                    line = [(e + 0.1, 0.0), (e - 0.03, 0.12), (e + 0.03, 0.3), (e + 0.2, 0.37)]
                    line += [(d, 0.36 + float(straw(np.array([a]), np.array([d]), reach + 9, seed)[0])) for d in (e + 0.2 + (reach - e - 0.2) * k / n for k in range(1, n + 1))]
                    polys.append([(reach, 0.0)] + line)
                s.b.add(sweep([p[::-1] for p in polys], lambda k, q: s.at(s.on(side, np.full(len(q), stations[k]), q[:, 0], q[:, 1]))), "thatch", f"roof{i}")
            elif kind == "board":
                n = 1 if long < 3 and reach > 2.6 else 0
                for d in [reach / 2] * n:
                    q = [s.on(side, np.array([a]), np.array([d]), np.array([-0.03]))[0] for a in (-verge + 0.04, long + verge - 0.04)]
                    s.b.add(beam(s.at, q[0], q[1], 0.09, 0.1, None, parts=1), "timber", "batten")
                a = -verge
                k = 0
                while a < long + verge - 0.05:
                    b = r.uniform(0.2, 0.34)
                    lift = 0.0 if k % 2 else 0.045
                    e = -over * c + r.uniform(-0.07, 0.05)
                    z = min(a + b, long + verge)
                    poly = [(e, lift), (reach, lift), (reach, lift + 0.07), (e, lift + 0.075)]
                    s.b.add(sweep([poly, poly], lambda m, q: s.at(s.on(side, np.full(len(q), (a, z)[m]), q[:, 0], q[:, 1]))), "timber", f"roof{i}")
                    a += b - 0.035
                    k += 1
        if ridge and s.roof in ("gable", "cross"):
            long, half = (s.U, s.V / 2) if s.roof == "gable" else (s.V, s.U / 2)
            y = s.eave + s.slope * half
            side = "front" if s.roof == "gable" else "left"
            polys, spots = [], []
            a = -verge - 0.03
            old = None
            w0, up = (0.24, 0.2) if kind != "thatch" else (0.6, 0.62)
            while a < long + verge:
                b = min(a + r.uniform(1.0, 1.6), long + verge + 0.03)
                k, q = r.uniform(0.94, 1.08), r.uniform(-0.015, 0.02)
                sec = [(-w0 * k, up - w0 * s.slope * 0.92 - 0.12), (-w0 * k, up - w0 * s.slope * 0.92), (0, up + q), (w0 * k, up - w0 * s.slope * 0.92), (w0 * k, up - w0 * s.slope * 0.92 - 0.12), (0, up - 0.28)]
                polys.append(sec if old is None else [((x + e) / 2, (y0 + f) / 2) for (x, y0), (e, f) in zip(sec, old)])
                spots.append(a)
                a, old = b, sec
            polys.append(old)
            spots.append(a)
            place = lambda k, q: s.at(np.c_[np.full(len(q), spots[k]), y + q[:, 1], half + q[:, 0]] if s.roof == "gable" else np.c_[half + q[:, 0], y + q[:, 1], np.full(len(q), spots[k])])
            s.b.add(sweep(polys, place), "thatch" if kind == "thatch" else "roof", "ridge")

    def channel(s):
        r = s.r
        y = s.eave - 0.05
        s.b.add(hull(s.at([(u, y + d + (0.05 if u > 1 else 0.0), v) for u in (-0.05, s.U + 0.12) for v, d in ((s.V - 0.42, 0.3), (s.V - 0.02, -0.12), (s.V + 0.08, 0.32), (s.V - 0.42, -0.12))])), "lead", "gutter")

    def rafters(s, gap=0.72, over=0.26, deep=0.13, wide=0.1, top=0.0, spare=(), tails=False):
        for i, (side, long, reach) in enumerate(s.slopes()):
            if side in spare:
                continue
            c = 1 / math.hypot(1, s.slope)
            for a in marks(0.18, long - 0.18, gap if gap > 0.75 else gap * 1.2, s.r, 0.12):
                p, q = s.on(side, np.array([a]), np.array([-over * c]), np.array([0.03 - deep / 2]))[0], s.on(side, np.array([a]), np.array([0.32 if tails else reach - top + 0.03]), np.array([0.03 - deep / 2]))[0]
                s.b.add(beam(s.at, p, q, wide * s.r.uniform(0.85, 1.15), deep, s.r, up=(0, 1, 0), parts=1), "timber", f"rafter{i}")

    def hips(s, gap=0.95):
        U, V, r = s.U, s.V, s.r
        flip = U < V
        long, wide = (V, U) if flip else (U, V)
        half = wide / 2
        at = lambda a, d, drop: (d, s.eave + s.slope * min(a, d, long - a, wide - d) - drop, a) if flip else (a, s.eave + s.slope * min(a, d, long - a, wide - d) - drop, d)
        put = lambda p, q, w, t: s.b.add(beam(s.at, p, q, w, t, r, up=(0, 1, 0), parts=1), "timber", "rafter0")
        if long - wide > 0.5:
            put(at(half, half, 0.12), at(long - half, half, 0.12), 0.12, 0.2)
        for a0, a1 in ((0.12, half), (long - 0.12, long - half)):
            for d in (0.12, wide - 0.12):
                put(at(a0, d, 0.09), at(a1, half, 0.09), 0.12, 0.2)
            put(at(a0, half, 0.06), at(a1, half, 0.06), 0.1, 0.13)
        for a in marks(half * 0.55, long - half * 0.55, gap, r, 0.08):
            reach = min(a, long - a, half) - 0.03
            for d0, d1 in ((0.1, reach), (wide - 0.1, wide - reach)):
                put(at(a, d0, 0.06), at(a, d1, 0.06), 0.1, 0.13)

    def purlins(s, spots, size=0.2, spare=()):
        for side, long, reach in s.slopes():
            if side in spare:
                continue
            for d in spots:
                q = [s.on(side, np.array([a]), np.array([d * reach]), np.array([-0.08 - size / 2]))[0] for a in (0.15, long - 0.15)]
                s.b.add(beam(s.at, q[0], q[1], size, size, s.r), "timber", "roof frame")

    def truss(s, a, tie=0.24, collar=0.55, king=False, low=None):
        r = s.r
        gable = s.roof in ("gable", "cross")
        long = (s.V if s.roof in ("gable", "pent") else s.U)
        p = (lambda d, y: (a, y, d)) if s.roof in ("gable", "pent") else (lambda d, y: (d, y, a))
        e = s.eave - 0.06 if low is None else low - 0.1
        if gable:
            half = long / 2
            y = lambda d: s.eave + s.slope * min(d, long - d)
            s.b.add(beam(s.at, p(0.2, e), p(long - 0.2, e), tie * 0.85, tie, r), "timber", "roof frame")
            for m in (0, 1):
                f = lambda d: d if m == 0 else long - d
                s.b.add(beam(s.at, p(f(0.28), y(0.28) - 0.36), p(f(half + 0.04), y(half) - 0.4), 0.17, 0.2, r), "timber", "roof frame")
            if collar:
                d = half * collar
                s.b.add(beam(s.at, p(d, y(d) - 0.42), p(long - d, y(d) - 0.42), 0.13, 0.18, r, parts=1), "timber", "roof frame")
            if king:
                s.b.add(beam(s.at, p(half, e), p(half, y(half) - 0.3), 0.17, 0.18, r, up=(1, 0, 0) if s.roof == "gable" else (0, 0, 1), parts=1), "timber", "roof frame")
        else:
            y = lambda d: s.eave + s.slope * d
            s.b.add(beam(s.at, p(0.1, y(0.1) - 0.36), p(long - 0.35, y(long - 0.35) - 0.36), 0.17, 0.2, r), "timber", "roof frame")
            s.b.add(beam(s.at, p(0.2, e), p(long - 0.2, e + 0.02), tie * 0.8, tie, r), "timber", "roof frame")

    def quoins(s, corners=("fl", "fr"), low=-0.4):
        r = s.r
        for c in corners:
            u, su = (0, 1) if c[1] == "l" else (s.U, -1)
            v, sv = (0, 1) if c[0] == "f" else (s.V, -1)
            top = float(s.under(u, v)) - 0.05
            y, k = low, int(r.integers(0, 2))
            while y < top - 0.12:
                h = min(r.uniform(0.17, 0.52), top - y)
                a, b = (0.54, 0.3) if k % 2 else (0.3, 0.5)
                a, b = a * r.uniform(0.7, 1.25), b * r.uniform(0.7, 1.25)
                if r.random() > 0.42:
                    y += h
                    k += 1
                    continue
                m = y + h / 2
                ends = [s.face("front" if v == 0 else "back", u + su * 0.2, m), s.face("left" if u == 0 else "right", v + sv * 0.2, m)]
                q, q2 = (float(e) - float(r.uniform(0.004, 0.02)) for e in ends[::-1])
                s.b.add(blockof(s.at, min(u + su * q, u + su * a), max(u + su * q, u + su * a), y, y + h, min(v + sv * q2, v + sv * b), max(v + sv * q2, v + sv * b), r, 0.045), "dressed", "quoin")
                y += h
                k += 1

    def loft(s, y, u0, u1, v0=None, v1=None, joist=0.5, along="v"):
        r = s.r
        a0, a1, b0, b1 = s.room
        v0, v1 = b0 if v0 is None else v0, b1 if v1 is None else v1
        for u in marks(u0 + 0.2, u1 - 0.2, joist, r, 0.1):
            s.b.add(beam(s.at, (u, y - 0.09, v0 - 0.18), (u, y - 0.09, v1 + 0.16), 0.13, 0.17, r, parts=1), "timber", "floor")
        v, k, line = v0 + 0.02, 0, []
        while v < v1 - 0.06:
            b = min(r.uniform(0.75, 1.2), v1 - v)
            lift = 0.0 if k % 2 else 0.022
            line += [(v, y + 0.055 + lift), (v + b, y + 0.055 + lift)]
            v += b
            k += 1
        poly = [(v0 + 0.02, y - 0.02)] + line + [(v, y - 0.02)]
        s.b.add(sweep([poly, poly], lambda k, q: s.at(np.c_[np.full(len(q), (u0 + 0.015, u1 - 0.015)[k]), q[:, 1], q[:, 0]])), "timber", "floor")

    def chimney(s, side, at, wide=1.9, deep=0.95, mouth=1.35, high=1.25, over=0.9, stack=0.85, sill=0.0, name="hearth", bore=0.19):
        r = s.r
        thick = s.t(side)

        def slabof(a0, a1, y0, y1, n0, n1, b0=None, b1=None, m0=None, m1=None):
            pts = []
            for y, (p, q, m, n) in ((y0, (a0, a1, n0, n1)), (y1, (b0 if b0 is not None else a0, b1 if b1 is not None else a1, m0 if m0 is not None else n0, m1 if m1 is not None else n1))):
                for a in (p, q):
                    for d in (m, n):
                        u, v = s.side(side, at + a, d)
                        pts.append((float(u), y, float(v)))
            return hull(s.at(pts))
        half = wide / 2
        u, v = s.side(side, at, 0.0)
        out, gap = (0.09, 0.17) if side != "back" or s.roof != "pent" else (0.0, 0.24)
        peak = float(np.max(s.under(*np.meshgrid(np.linspace(0, s.U, 9), np.linspace(0, s.V, 9)))))
        here = float(s.under(u, v))
        top = max(here + 1.2, peak + (1.6 if s.clad == "thatch" else 0.75))
        s.b.add(slabof(-half, half, -0.5, high + 0.45, 0.1, thick + deep), dict(side="rubble", top="wall_top"), "chimney")
        s.b.add(slabof(-half, half, high + 0.4, high + 1.5, 0.1, thick + deep, -stack / 2, stack / 2, out, stack), "rubble", "chimney")
        s.b.add(slabof(-stack / 2, stack / 2, high + 0.9, top, out, stack), dict(side="rubble", top="wall_top"), "chimney")
        s.b.add(slabof(-stack / 2 - 0.07, stack / 2 + 0.07, top - 0.34, top - 0.18, out - 0.07, stack + 0.07), "dressed", "chimney")
        m = mouth / 2
        rear = max(0.22, min(thick + 0.12, thick + deep - 0.22 - 2 * bore))
        rise = sill + high
        fire = slabof(-m, m, sill, rise, rear, thick + deep + 0.4, -m, m)
        hood = slabof(-m + 0.05, m - 0.05, rise - 0.3, rise + 1.3, rear, thick + deep - 0.22, -bore, bore, out + gap, out + gap + 2 * bore)
        flue = slabof(-bore, bore, rise + 1.0, top + 0.4, out + gap, out + gap + 2 * bore)
        e = 0.07
        s.w.__dict__.setdefault("smoke", []).append((s.name, slabof(-m - e, m + e, sill, rise, rear - e, thick + deep) + slabof(-m, m, rise - 0.3, rise + 1.3, rear - e, thick + deep - 0.15, -bore - e, bore + e, out + gap - e, out + gap + 2 * bore + e) + slabof(-bore - e, bore + e, rise + 1.0, top + 0.02, out + gap - e, out + gap + 2 * bore + e)))
        s.b.cut(fire, dict(side="rubble", top="paving"), "chimney")
        s.b.cut(hood, "rubble", "chimney")
        s.b.late(flue, "rubble", "chimney")
        around = [s.at.spot(*map(float, s.side(side, at + e * half, n))) for e in (-1, 0, 1) for n in (-0.3, thick, thick + deep)]
        if max(float(s.w.ground(*e)) for e in around) > s.floor + sill - 0.05:
            landcut(s.w, fire + hood + flue)
        a0, n0 = s.side(side, at - m - 0.24, thick + deep - 0.21)
        a1, n1 = s.side(side, at + m + 0.24, thick + deep + 0.035)
        s.b.add(blockof(s.at, min(a0, a1), max(a0, a1), sill + high - 0.03, sill + high + 0.27, min(n0, n1), max(n0, n1), r), "dressed", "chimney")
        a0, n0 = s.side(side, at - m - 0.15, thick + deep - 0.1)
        a1, n1 = s.side(side, at + m + 0.15, thick + deep + 0.45)
        s.b.add(blockof(s.at, min(a0, a1), max(a0, a1), sill - 0.2, sill + 0.045, min(n0, n1), max(n0, n1), r), "paving", "chimney")
        u, v = s.side(side, at, thick + deep * 0.6)
        x, z = s.at.spot(float(u), float(v))
        f = s.at.way(*[float(q) for q in np.array(s.side(side, 0, 1.0)) - np.array(s.side(side, 0, 0.0))])
        s.w.place("hearth", f"{s.name} {name}", (x, s.floor + sill, z), f, (mouth, high))
        u, v = s.side(side, at, out + gap + bore)
        x, _, z = (float(e) for e in s.at([(float(u), top - 0.7, float(v))])[0])
        s.w.place("flue", f"{s.name} {name}", (x, s.floor + top, z), (0, 0), (2 * bore, 2 * bore))
        return top

    def posts(s, side, spots, size=0.21, inset=0.16, foot=True, top=None, brace=0.75, plate=True):
        r = s.r
        y = (s.eave - 0.1) if top is None else top
        ends = [s.side(side, a, inset) for a in (spots[0] - 0.16, spots[-1] + 0.16)]
        if plate:
            s.b.add(beam(s.at, (float(ends[0][0]), y, float(ends[0][1])), (float(ends[1][0]), y, float(ends[1][1])), 0.2, 0.2, r), "timber", "frame")
        for a in spots:
            u, v = (float(q) for q in s.side(side, a, inset))
            base = 0.0
            if foot:
                x, z = s.at.spot(u, v)
                base = s.w.ground(x, z) - s.floor + r.uniform(0.1, 0.2)
                k = r.uniform(0.2, 0.27)
                s.b.add(blockof(s.at, u - k, u + k, base - 0.7, base, v - k, v + k, r, 0.05), "block", "pad")
            s.b.add(beam(s.at, (u, base - 0.04, v), (u, y, v), size * r.uniform(0.88, 1.14), size * r.uniform(0.92, 1.1), r, up=(1, 0, 0)), "timber", "frame")
            if brace:
                for e in (-1, 1):
                    if spots[0] - 0.1 < a + e * brace < spots[-1] + 0.1:
                        p, q = s.side(side, a, inset), s.side(side, a + e * brace, inset)
                        s.b.add(beam(s.at, (float(p[0]), y - brace * 1.05, float(p[1])), (float(q[0]), y - 0.02, float(q[1])), 0.09, 0.13, r, parts=1), "timber", "frame")

    def room_mark(s, name="room", u=None, v=None, tall=None):
        a0, a1, b0, b1 = s.room
        x, z = s.at.spot((a0 + a1) / 2 if u is None else u, (b0 + b1) / 2 if v is None else v)
        s.w.room(f"{s.name} {name}", (x, s.floor, z), (round(a1 - a0, 2), round(b1 - b0, 2)), round(float(tall or s.eave), 2), int((a1 - a0) * (b1 - b0) / 2.2))

    def done(s):
        s.b.done()


def crop(w, b, at, long, wide, high, turn=0.0, layers=3, kind="slab", up=None):
    r, g = b.r, w.ground
    c, q = math.cos(turn), math.sin(turn)
    axis = lambda e: np.array([e[0] * c + e[2] * q, -e[0] * q + e[2] * c])
    one, two = axis(ONE), axis(TWO)
    span = lambda half, lo, hi: [-half + v for v in np.cumsum(r.uniform(lo, hi, 24)) if v < 2 * half - lo * 0.6]
    ca, cd = span(long / 2 + 0.35, 0.5, 1.25), span(wide / 2 + 0.3, 0.42, 0.95)
    bed = float(r.uniform(0.2, 0.34))
    spot = lambda a, d: (at[0] + two[0] * a + one[0] * d, at[1] + two[1] * a + one[1] * d)
    base = g(*at)
    mid = lambda cuts, half: [(x + y) / 2 for x, y in zip([-half] + cuts, cuts + [half])]
    ma, md = mid(ca, long / 2 + 0.35), mid(cd, wide / 2 + 0.3)
    rise = np.zeros((len(ma), len(md)))
    for i, a in enumerate(ma):
        for j, d in enumerate(md):
            e = (abs(a) / (long / 2)) ** 2.4 + (abs(d) / (wide / 2)) ** 2.4
            h = high * max(0.0, 1.1 - e) * r.uniform(0.7, 1.15)
            if up is not None:
                x, z = spot(a, d)
                t = np.clip(0.5 + ((x - at[0]) * up[0] + (z - at[1]) * up[1]) / wide, 0, 1)
                e = 0.0 if t > 0.12 and abs(a) < long / 2 + 0.1 else 1.0
                h = high * (0.12 + 0.95 * t ** 0.8) * max(0.0, 1 - (abs(a) / (long / 2 + 0.3)) ** 3.5) * r.uniform(0.93, 1.07)
            rise[i, j] = max(1, round(h / bed)) * bed if e < 0.95 and h > bed * 0.5 else -0.3

    def top(u, v):
        x, z = spot(np.asarray(u, float), np.asarray(v, float))
        tilt = base - (BED[0] * (x - at[0]) + BED[2] * (z - at[1])) / BED[1]
        low = np.minimum(g(x, z), base + 0.45)
        t = rise[np.searchsorted(ca, u), np.searchsorted(cd, v)]
        return np.where(t > 0.1, np.minimum(np.maximum(tilt, low - 0.1) + t, low + high * 1.2), low + t)

    def put(p, wear=0.0):
        p = np.asarray(p, float).reshape(-1, 3)
        x, z = spot(p[:, 0], p[:, 2])
        o = np.c_[x, p[:, 1], z]
        return o + shift(o, 0.6, 7) * [wear, wear * 0.6, wear]
    lines = lambda cuts, half: sorted([-half, half] + [v + e for v in cuts for e in (-0.055, 0.055)])
    b.add(lump(put, lines(ca, long / 2 + 0.35), lines(cd, wide / 2 + 0.3), [0, 1], base - 2.2, top, 0.05), kind, "rock")


def ledges(w, b, at, long, wide, high, face=1, lean=0.0, fallen=()):
    r = b.r
    base = w.ground(*at)
    one, two = ONE[[0, 2]] / np.hypot(*ONE[[0, 2]]), TWO[[0, 2]] / np.hypot(*TWO[[0, 2]]) * face
    under = min(float(w.ground(at[0] + one[0] * a + two[0] * d, at[1] + one[1] * a + two[1] * d)) for a in (-long / 2, 0, long / 2) for d in (-wide / 2, wide / 2)) - base
    under = max(0.0, -under - 0.1)
    thick = [2.0 + r.uniform(0.2, 0.34)]
    while sum(thick) < 2.0 + under + high:
        thick.append(float(r.choice((0.2, 0.3, 0.42, 0.55))) * r.uniform(0.9, 1.15))
    count, low = len(thick), -2.0 - under
    joints = np.sort(np.r_[-long * 0.27, long * 0.02, long * 0.3] + r.uniform(-0.25, 0.25, 3))
    stand = r.uniform(-0.2, 0.2, 4)
    a0, a1, front, back = -long / 2, long / 2, wide / 2, -wide / 2
    for k, t in enumerate(thick):
        if k:
            thin = 1.0 if low > -0.1 else 0.3
            a0, a1 = a0 + r.uniform(0.0, 0.62) * long / 5 * thin, a1 - r.uniform(0.0, 0.42) * long / 5 * thin
            front, back = front - r.choice((-0.05, 0.03, 0.12, 0.26)) * (0.4 + 0.6 * thin), back + 0.05
            stand = np.clip(stand + r.uniform(-0.12, 0.12, 4), -0.24, 0.24)
        edge, d = [(a0 + r.uniform(0.0, 0.2), front - r.uniform(0.25, 0.45))], front
        for q, e in zip(np.r_[a0 + 0.12, joints], stand):
            if a0 + 0.1 < q < a1 - 0.3:
                edge += [(q - 0.03, d), (q + 0.03, front + e)] if len(edge) > 1 else [(q, front + e)]
                d = front + e
        edge += [(a1, d - r.uniform(0.0, 0.2)), (a1 - r.uniform(0.1, 0.35), (d + back) / 2), (a1 - r.uniform(0.3, 0.7), back + r.uniform(0.0, 0.2)), (a0 + r.uniform(0.3, 0.6), back - r.uniform(0.0, 0.15)), (a0 - r.uniform(0.0, 0.1), (front + back) / 2)]
        edge = np.array(edge)
        mid = edge.mean(0)
        rings = [(low - 0.04, 0.02), (low + t - min(0.07, t * 0.3), 0.0), (low + t, 0.075)]
        low += t

        def put(j, q, rings=rings, mid=mid):
            y, inset = rings[j]
            v = q - mid
            q = mid + v * (1 - inset / np.maximum(np.hypot(*v.T), 0.3))[:, None]
            x, z = at[0] + one[0] * q[:, 0] + two[0] * q[:, 1], at[1] + one[1] * q[:, 0] + two[1] * q[:, 1]
            o = np.c_[x, base + y - (BED[0] * (x - at[0]) + BED[2] * (z - at[1])) / BED[1], z]
            return o + shift(o, 0.5, 7) * [0.05, 0.03, 0.05]
        b.add(sweep([edge.tolist()] * 3, put), "slab", "rock")
    for a, d, size, turn in fallen:
        x, z = at[0] + one[0] * a + two[0] * d, at[1] + one[1] * a + two[1] * d
        g = w.ground(x, z)
        c, q = math.cos(turn), math.sin(turn)
        box = np.array([(i * size * (1 - 0.12 * (j > 0)), j, e * size * 0.62) for i in (-0.5, 0.5) for j in (-0.35 - 0.2 * size, size * 0.42) for e in (-0.5, 0.5)]) + r.uniform(-0.05, 0.05, (8, 3))
        box[:, 1] += 0.28 * box[:, 0]
        b.add(hull([(x + p[0] * c + p[2] * q, g + p[1], z - p[0] * q + p[2] * c) for p in box]), "slab", "rock")


def path(points, step=1.0):
    p = np.array(points, float)
    for _ in range(3):
        q = [p[0]]
        for a, c in zip(p, p[1:]):
            q += [a * 0.75 + c * 0.25, a * 0.25 + c * 0.75]
        p = np.array(q + [p[-1]])
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]
    s = np.linspace(0, d[-1], max(2, int(round(d[-1] / step)) + 1))
    c = np.c_[[np.interp(s, d, p[:, k]) for k in range(p.shape[1])]].T
    t = np.gradient(c[:, :2], axis=0)
    t /= np.hypot(t[:, 0], t[:, 1])[:, None]
    return c, t, s


def stations(w, points, half, step, least=0.6, near=0.03):
    c, t, s = path(points, 0.3)
    n = np.c_[-t[:, 1], t[:, 0]]
    lines = np.array([[w.ground(x + a * o, z + e * o) for o in (-half - 0.15, 0.0, half + 0.15)] for (x, z), (a, e) in zip(c[:, :2], n)])
    keep = sorted({int(round(v)) for v in np.linspace(0, len(c) - 1, max(2, int(round(s[-1] / step)) + 1))})
    todo = list(zip(keep, keep[1:]))
    while todo:
        a, e = todo.pop()
        if s[e] - s[a] < 2 * least or e - a < 2:
            continue
        k = np.arange(a + 1, e)
        f = ((s[k] - s[a]) / (s[e] - s[a]))[:, None]
        off = np.abs(lines[k] - lines[a] * (1 - f) - lines[e] * f).max(1)
        fits = (s[k] - s[a] >= least) & (s[e] - s[k] >= least)
        if off.max() > near and fits.any():
            m = int(k[fits][np.argmax(off[fits])])
            keep.append(m)
            todo += [(a, m), (m, e)]
    keep = sorted(keep)
    return c[keep], t[keep], s[keep]


def sunk(w, x, z, out, along, reach=0.3):
    return min(w.ground(x + out[0] * o + along[0] * f, z + out[1] * o + along[1] * f) for o in (0.0, reach) for f in (-0.35, 0.0, 0.35))


SILLS = ((-29.65, -9.4, 10.82), (0.64, -9.04, 10.41), (30.0, -5.37, 9.55), (8.0, -94.02, 21.31), (-28.35, -45.08, 17.4), (27.65, -45.88, 17.0), (-48.9, -31.1, 12.42), (-4.0, -91.2, 21.7), (18.9, -90.9, 20.95), (21.0, -91.0, 20.93), (23.1, -91.2, 20.92))


def ribbon(w, points, half, profile, step=1.0, deep=0.6, rough=0.018, level=None, edge=0.12, seed=3, dive=0.0):
    c, t, s = stations(w, points, half, step)
    n = np.c_[-t[:, 1], t[:, 0]]
    polys, rows = [], []
    for k in range(len(c)):
        h = half(s[k]) if callable(half) else half
        offs = np.array([e[0] for e in profile]) * h
        offs[0] += edge * noise(np.array([[c[k][0], 0, c[k][1]]]), 0.9, seed)[0]
        offs[-1] += edge * noise(np.array([[c[k][0], 9, c[k][1]]]), 0.9, seed)[0]
        x, z = c[k][0] + n[k][0] * offs, c[k][1] + n[k][1] * offs
        g = w.ground(x, z) if level is None else np.array([level(a, b) for a, b in zip(x, z)])
        far, sill = min((math.hypot(c[k][0] - a, c[k][1] - e), v) for a, e, v in SILLS)
        flat = min(1.0, far / 3.0)
        rise = np.array([e[1] for e in profile])
        if any(len(e) > 2 for e in profile):
            rut = np.array([e[2] if len(e) > 2 else 0.0 for e in profile])
            side = np.where(offs < 0, 5.0, 11.0)
            worn = np.clip(0.55 + 1.1 * noise(np.c_[x, side, z], 3.2, seed), 0.0, 1.25)
            tail = min(1.0, min(s[k], s[-1] - s[k]) / 1.6) if far > 3.0 else 1.0
            rise = rise * tail - 0.05 * (1 - tail) - rut * worn
        y = g * flat + (1 - flat) * sill + rise * flat + flat * rough * noise(np.c_[x, 0 * x, z], 0.55, seed)
        if level is None and flat >= 1.0:
            near = np.max([w.ground(x + n[k][0] * a + t[k][0] * e, z + n[k][1] * a + t[k][1] * e) for a in (-0.15, 0, 0.15) for e in (-0.25, 0, 0.25)], axis=0) + 0.012
            y[2:-2] = np.maximum(y[2:-2], near[2:-2])
        if dive:
            for e in (0, -1):
                y[e] = min(y[e], min(w.ground(x[e] + n[k][0] * a + t[k][0] * f, z[e] + n[k][1] * a + t[k][1] * f) for a in (-0.25, 0, 0.25) for f in (-step / 2, -step / 4, 0, step / 4, step / 2)) - dive)
        left, right = (sunk(w, x[e], z[e], n[k] * m, t[k]) - 0.3 for e, m in ((0, -1), (-1, 1)))
        polys.append([(offs[0] - 0.3, left)] + [(o, v) for o, v in zip(offs, y)] + [(offs[-1] + 0.3, right), (offs[-1] - 0.05, min(y[-1], right) - deep + 0.3), (offs[0] + 0.05, min(y[0], left) - deep + 0.3)])
        rows.append((c[k], n[k]))
    return sweep(polys, lambda k, q: np.c_[rows[k][0][0] + rows[k][1][0] * q[:, 0], q[:, 1], rows[k][0][1] + rows[k][1][1] * q[:, 0]])


def road(w, b, points, half, step=1.9, ruts=True, name="paving"):
    first = half if not callable(half) else half(0)
    gauge = 0.68 / first
    k = 0.17 / first
    if ruts:
        prof = [(-1, 0.0), (-0.78, 0.035), (-gauge - k, 0.035, 0.0), (-gauge, 0.02, 0.09), (-gauge + k, 0.03, 0.0), (0, 0.04), (gauge - k, 0.03, 0.0), (gauge, 0.02, 0.09), (gauge + k, 0.035, 0.0), (0.78, 0.035), (1, 0.0)]
    else:
        prof = [(-1, 0.0), (-0.7, 0.02), (0.05, 0.035, 0.03), (0.7, 0.02), (1, 0.0)]
    b.after.append((ribbon(w, points, half, prof, step, edge=0.3, seed=int(b.r.integers(1, 99)), dive=0.12), "paving", name))


def drain(w, b, points, wide=0.32, deep=0.17, step=1.7, name="drain", fall=True, end=None, grade=0.012):
    c, t, s = stations(w, points, wide / 2 + 0.1, step, 0.5)
    g = np.array([w.ground(x, z) for x, z in c[:, :2]])
    bed = g - deep
    r = w.rng(f"{b.name} {name} edges")
    if fall:
        for k in range(1, len(bed)):
            bed[k] = min(bed[k], bed[k - 1] - 0.0035 * (s[k] - s[k - 1]))
    if end is not None:
        bed = np.maximum(bed, end + grade * (s[-1] - s))
        bed[-1] = end
    at = lambda x, z: float(bed[np.argmin(np.hypot(c[:, 0] - x, c[:, 1] - z))])
    n = np.c_[-t[:, 1], t[:, 0]]
    k0 = wide / 2
    polys, rows, holes = [], [], []
    for k in range(len(c)):
        j = [float(v) for v in r.uniform(-0.02, 0.02, 6)]
        ys = [w.ground(c[k][0] + n[k][0] * o, c[k][1] + n[k][1] * o) for o in (-k0 - 0.22, -k0 - 0.04, k0 + 0.04, k0 + 0.22)]
        low = [sunk(w, c[k][0] + n[k][0] * o, c[k][1] + n[k][1] * o, n[k] * math.copysign(1, o), t[k], 0.22) - 0.25 for o in (-k0 - 0.22, k0 + 0.22)]
        lip = [max(y + 0.018 + 0.5 * v, bed[k] + 0.09) for y, v in ((ys[1], j[4]), (ys[2], j[5]))]
        polys.append([(-k0 - 0.44 + 2 * j[0], low[0]), (-k0 - 0.2 + j[0], ys[0] - 0.035), (-k0 - 0.03, lip[0]), (-k0 + j[1], bed[k] + 0.03), (0, bed[k]), (k0 + j[2], bed[k] + 0.03), (k0 + 0.03, lip[1]), (k0 + 0.2 + j[3], ys[3] - 0.035), (k0 + 0.44 + 2 * j[3], low[1]), (k0 + 0.25, min(bed[k], *low) - 0.3), (-k0 - 0.25, min(bed[k], *low) - 0.3)])
        holes.append([(-k0 - 0.1, bed[k] - 0.12), (k0 + 0.1, bed[k] - 0.12), (k0 + 0.1, max(ys) + 0.6), (-k0 - 0.1, max(ys) + 0.6)])
        rows.append((c[k], n[k]))
    place = lambda k, q: np.c_[rows[k][0][0] + rows[k][1][0] * q[:, 0], q[:, 1], rows[k][0][1] + rows[k][1][1] * q[:, 0]]
    b.add(sweep(polys, place), "paving", name)
    landcut(w, sweep(holes, place), "mud")
    b.late(sweep([[(-k0 + 0.02, y + 0.045), (0, y + 0.015), (k0 - 0.02, y + 0.045), (k0 - 0.01, h[2][1] - 0.2), (-k0 + 0.01, h[2][1] - 0.2)] for y, h in zip(bed, holes)], place), "paving", name)
    lids(w, b, c, t, s, bed, wide, name)
    slot = [[(-k0 + 0.02, y + 0.045), (0, y + 0.015), (k0 - 0.02, y + 0.045), (k0 - 0.02, y + 0.1), (-k0 + 0.02, y + 0.1)] for y in bed]
    w.__dict__.setdefault("hollows", []).append(sweep(slot, place))
    w.place("drain", f"{b.name} {name}", (c[0][0], bed[0], c[0][1]), tuple(t[0]), (wide, deep))
    return c, bed


def feet_of_stairs(w):
    if "feet" not in w.__dict__:
        import towers
        other = World(w.ground)
        other.part = "towers"
        towers.flights(other)
        w.stairstone = [(q["solid"], np.array(q["solid"].bounding_box())) for q in other.items if q["op"] == "add"]
        w.feet, w.flown = [(-26.3, -8.7), (-26.9, -9.3)], []
        for _, _, points in other.ways:
            w.flown += [tuple(np.array(p) + (np.array(q) - np.array(p)) * t) for p, q in zip(points, points[1:]) for t in np.linspace(0, 1, 6)]
            for p, q in ((points[0], points[1]), (points[-1], points[-2])):
                if p[1] - w.ground(p[0], p[2]) < 0.6:
                    d = np.array([p[0] - q[0], p[2] - q[2]])
                    d = d / max(np.hypot(*d), 1e-6)
                    w.feet += [(p[0], p[2]), (p[0] + d[0] * 0.9, p[2] + d[1] * 0.9)]
    return w.feet


def instair(w, x, z, half=0.4):
    if inbrook(x, z):
        return True
    feet_of_stairs(w)
    y = w.ground(x, z)
    low, high = np.array([x - half, y, z - half]), np.array([x + half, y + 0.5, z + half])
    return any(np.all(low < e[3:]) and np.all(high > e[:3]) and (q ^ Manifold.cube((high - low).tolist()).translate(low.tolist())).volume() > 0.004 for q, e in w.stairstone)


def lids(w, b, c, t, s, bed, wide, name):
    k0, r = wide / 2, w.rng(f"{b.name} {name} lids")
    lanes = [(path(p, 0.5)[0], h) for _, p, h, _ in LANES]
    spot = lambda a: tuple(float(np.interp(a, s, q)) for q in (c[:, 0], c[:, 1], bed))
    at, count, runs = 0.4, 0, []
    lines = w.__dict__.setdefault("lines", [])
    laid = w.__dict__.setdefault("laid", [])
    while at < s[-1] - 0.5:
        long = float(r.uniform(0.55, 0.85))
        x, z, low = spot(at + long / 2)
        deep = w.ground(x, z) - low
        into = min(np.hypot(p[:, 0] - x, p[:, 1] - z).min() - h for p, h in lanes)
        over = (into < 0.25 or any(math.hypot(x - a, z - e) < 1.15 for a, e in feet_of_stairs(w)) or deep > 0.36) and deep > 0.16 or deep > 0.08 and any(math.hypot(x - a, z - e) < 1.3 for a, e in yards.DOORWAYS)
        other = any(n != name and math.hypot(x - a, z - e) < 0.85 for n, a, e in laid)
        meet = any(n != name and np.hypot(q[:, 0] - x, q[:, 1] - z).min() < 0.75 for n, q in lines)
        runs.append([at, long, into < -0.65 and deep > 0.16 or other, over and not meet, x, z, deep])
        at += long
    dry = [k for k, q in enumerate(runs) if q[2] or q[3]]
    for a, e in zip(dry, dry[1:]):
        if 1 < e - a and runs[e][0] - runs[a][0] - runs[a][1] < 1.6:
            for q in runs[a + 1:e]:
                q[3] = q[6] > 0.15
    lines.append((name, path(c[:, :2], 0.3)[0]))
    for at, long, under, over, x, z, deep in runs:
        if not over and not under:
            rows = []
            for a in (at - 0.02, at + long / 2, at + long + 0.02):
                x_, z_, y = spot(a)
                d = np.array([np.interp(a, s, t[:, k]) for k in (0, 1)])
                rows.append((x_, z_, np.array([-d[1], d[0]]) / np.hypot(*d), [(-k0 + 0.01, y + 0.045), (0, y + 0.015), (k0 - 0.01, y + 0.045), (k0 + 0.02, y + 0.6), (-k0 - 0.02, y + 0.6)]))
            w.__dict__.setdefault("hollows", []).append(sweep([q[3] for q in rows], lambda k, q: np.c_[rows[k][0] + rows[k][2][0] * q[:, 0], q[:, 1], rows[k][1] + rows[k][2][1] * q[:, 0]]))
        if over and not under:
            laid.append((name, x, z))
            near = any(math.hypot(x - a, z - e) < 1.3 for a, e in yards.DOORWAYS)
            half, lift, rows = k0 + float(r.uniform(0.3, 0.38)), float(r.uniform(0.03, 0.05)), []
            for a in (at - 0.01, at + long + 0.01):
                x, z, low = spot(a)
                d = np.array([np.interp(a, s, t[:, k]) for k in (0, 1)])
                d /= np.hypot(*d)
                n = np.array([-d[1], d[0]])
                over = [max(w.ground(x + n[0] * o, z + n[1] * o) + lift + float(r.uniform(-0.01, 0.01)), low + min(0.2, deep + 0.07)) for o in (-k0 - 0.12, k0 + 0.12)]
                over = [min(y, min(over) + (0.1 if near else 0.05)) for y in over]
                ends = [min(sunk(w, x + n[0] * o, z + n[1] * o, n * math.copysign(1, o), d, 0.1) - 0.08, y - 0.06) for o, y in ((-half, over[0]), (half, over[1]))]
                rows.append(((x, z), n, [(-half, ends[0]), (-k0 - 0.12, over[0]), (k0 + 0.12, over[1]), (half, ends[1]), (k0 + 0.1, over[1] - 0.1), (-k0 - 0.1, over[0] - 0.1)]))
            lid = sweep([q for _, _, q in rows], lambda k, q: np.c_[rows[k][0][0] + rows[k][1][0] * q[:, 0], q[:, 1], rows[k][0][1] + rows[k][1][1] * q[:, 0]])
            b.after.append((lid, "slab", name + " lid"))
            count += 1
    if os.environ.get("WARD_TALK"):
        gs = np.array([w.ground(a, e) for a, e in c[:, :2]]) - bed
        print(f"  {name}: {s[-1]:.0f} m, depth {gs.min():.2f} to {gs.max():.2f}, {count} lids")


def outlet(w, b, wall, index, s, y, wide=0.34, tall=0.42, name="outlet", inner=0.9):
    leg = legs(wall)[index]
    h = leg.thick / 2
    grade = 0.16
    bed = lambda o: y - grade * (o + h + inner)
    end = h + 0.9
    while end < h + 16 and max(w.ground(*leg.at(s, end + e)) - bed(end + e) for e in (0, 0.5, 1.0, 1.6)) > -0.12:
        end += 0.25
    end += 0.4
    q = lambda a, o, v: (leg.at(s + a, o)[0], v, leg.at(s + a, o)[1])
    k = wide / 2
    w.clear(name, [q(0, o, bed(o)) for o in (-h - inner, 0.0, end)], wide, tall, lift=0.0, piece=PLACE + "drains")
    w.ways.pop()
    landcut(w, hull([q(a, o, bed(o) + v) for a in (-k - 0.02, k + 0.02) for o in (-h - inner - 0.1, end) for v in (-0.03, tall + 0.02)]))
    if end > h + 1.4:
        landcut(w, hull([q(a * (1 + 0.35 * v), o, bed(o) + v) for a in (-k - 0.05, k + 0.05) for o in (h + 1.0, end + 1.7) for v in (-0.05, 2.5)]))
    b.add(hull([q(a, o, bed(-h - 0.24) + tall + v) for a in (-k - 0.25, k + 0.25) for o in (-h - 0.24, -h + 0.3) for v in (-0.02, 0.28)]), "dressed", name)
    lip = [q(a, o, bed(o) + v) for a in (-k - 0.12, k + 0.12) for o in (h - 0.3, h + 0.42) for v in (-0.26, -0.01)]
    b.add(hull(lip), "dressed", name)
    p = leg.at(s, -h - 0.2)
    w.place("drain", f"{name} inlet", (p[0], bed(-h - 0.2), p[1]), tuple(-leg.out), (wide, tall))
    p = leg.at(s, end)
    if os.environ.get("WARD_TALK"):
        print(f"  {name}: runs {end - h:.1f} m past the wall face, bed {bed(end):.2f}, ground beyond {w.ground(*leg.at(s, end + 1.0)):.2f}")
    w.place("spout", f"{name}", (p[0], bed(end), p[1]), tuple(leg.out), (wide, tall))
    return leg.at(s, -h - inner + 0.1)


def steps(w, b, foot, head, wide, name, low=None, high=None, walls=(True, True), kind="step"):
    r = b.r
    foot, head = np.array(foot, float), np.array(head, float)
    g = w.ground
    d = head - foot
    long = np.hypot(*d)
    d /= long
    n = np.array([-d[1], d[0]])
    y0 = g(*foot) + 0.02 if low is None else low
    y1 = g(*head) + 0.05 if high is None else high
    count = max(2, int(round((y1 - y0) / 0.178)))
    run = long / count
    for k in range(count):
        t0, t1 = k * run - r.uniform(0.0, 0.03), long + 0.35
        y = y0 + (y1 - y0) * (k + 1) / count + r.uniform(-0.012, 0.012)
        e = wide / 2
        pts = []
        for o in (-e, -e * 0.3, e * 0.3, e):
            dip = 0.022 if abs(o) < e else 0.0
            for t in (t0, t0 + run + 0.12):
                p = foot + d * t + n * o
                pts += [(p[0], y - dip * (t == t0), p[1])]
            p = foot + d * t0 + n * o
            q = foot + d * (t0 + run + 0.12) + n * o
            low_y = min(g(*p), g(*q), y0) - 0.7
            pts += [(p[0], low_y, p[1]), (q[0], low_y, q[1])]
        b.add(hull(pts), dict(side="step", top="step"), name)
    pit = []
    for o in (-wide / 2, wide / 2):
        for t, y in ((-0.4, y0 - 0.1), (-0.4, y1 + 2.2), (long + 0.1, y1 - 0.18), (long + 0.1, y1 + 2.2)):
            p = foot + d * t + n * o
            pit.append((p[0], y, p[1]))
    landcut(w, hull(pit), "cut")
    for e, on in zip((-1, 1), walls):
        if on:
            stations = marks(-0.25, long + 0.35, 0.8, r)
            polys = []
            for t in stations:
                p = foot + d * t + n * e * (wide / 2 + 0.2)
                y = y0 + (y1 - y0) * np.clip(t / long, 0, 1)
                top = max(g(*p), y) + r.uniform(0.2, 0.32)
                low_y = min(g(*p), y) - 1.4
                polys.append([(e * (wide / 2 - 0.03), low_y), (e * (wide / 2 - 0.01), top - 0.04), (e * (wide / 2 + 0.2), top), (e * (wide / 2 + 0.42), top - 0.05), (e * (wide / 2 + 0.46), low_y)])
            b.add(sweep(polys, lambda k, q: np.c_[foot[0] + d[0] * stations[k] + n[0] * q[:, 0], q[:, 1], foot[1] + d[1] * stations[k] + n[1] * q[:, 0]]), dict(side="rubble", top="wall_top"), name)
    w.place("stair", f"{b.name} {name}", (foot[0], y0, foot[1]), tuple(-d), (wide, y1 - y0))


def screen(w, b, a, c, tall, loops, name, thick=0.82, clear=None):
    a, c = np.array(a, float), np.array(c, float)
    long = float(np.hypot(*(c - a)))
    d = (c - a) / long
    n = np.array([-d[1], d[0]]) * thick / 2
    n = n if n[1] > 0 else -n
    quad = [tuple(p) for p in (a + n, c + n, c - n, a - n)]
    ys = [w.ground(*(a + d * s)) for s in np.linspace(0, long, 9)]
    L = Local(quad, float(np.mean(ys)), int(b.r.integers(1, 99)), 0.05)
    seed = int(b.r.integers(1, 99))

    def top(u, v):
        n = noise(np.c_[np.ravel(u), np.ravel(u) * 0, np.ravel(v) * 0], 2.1, seed).reshape(np.shape(u))
        lost = 0.6 * (1 - smooth(0.1, 1.6, u))
        return tall + np.round((0.2 * n - lost) / 0.16) * 0.16 + 0.13 * (1 - np.abs(np.asarray(v) / thick - 0.5) * 2)
    b.add(lump(L, marks(0, long, 1.1, b.r), [0, thick / 2, thick], [0, 0.55, 0.8, 1], min(ys) - L.floor - 3.1, top, 0.025), dict(side="rubble", top="wall_top"), name)
    for k, s in enumerate(loops):
        g = w.ground(*(a + d * s)) - L.floor
        sill, high = g + 1.12 + 0.04 * (k % 3), 0.85 + 0.07 * (k % 2)
        b.cut(hull(L([(s + e * q, y, v) for q, v, down in ((0.05, -0.12, 0.0), (0.06, 0.22, 0.02), (0.36, thick + 0.12, 0.2)) for e in (-1, 1) for y in (sill - down, sill + high)])), dict(side="dressed", top="step"), name + " loop")
        q = L([(s, sill, 0.0)])[0]
        w.place("slit", f"{name} loop {k + 1}", tuple(q), L.way(0, -1), (0.1, high))
    if clear is not None:
        b.cut(lump(L, [long - clear, long + 0.3], [-0.3, thick + 0.3], [0, 1], -8.0, w.ground(*c) - L.floor - 0.4), "rubble", name)


def podium(w, b, at, turn, name):
    c, q = math.cos(turn), math.sin(turn)
    g = w.ground(*at)
    b.add(box(at, 1.7, 1.05, g - 0.6, g + 0.44, 0.05), dict(side="rubble", top="step"), name)
    b.add(box((at[0] + 1.05 * c, at[1] - 1.05 * q), 0.62, 0.8, g - 0.6, g + 0.22, 0.04), "step", name)
    w.place("stair", name, (at[0] + 1.05 * c, g + 0.22, at[1] - 1.05 * q), (-c, q), (0.8, 0.22))


def dry(w, b, points, tall, thick=0.5, step=1.1, name="wall", kind="rubble", ends=True, fall=0.0, cope=True):
    c, t, s = path(points, step) if len(points) > 2 else (None, None, None)
    if c is None:
        a, z = np.array(points[0], float), np.array(points[1], float)
        long = np.hypot(*(z - a))
        s = np.array(marks(0, long, step, b.r))
        c = a + np.outer(s / long, z - a)
        t = np.repeat([(z - a) / long], len(s), axis=0)
    n = np.c_[-t[:, 1], t[:, 0]]
    polys = []
    for k in range(len(c)):
        g = [w.ground(*(c[k][:2] + n[k] * o)) for o in (-thick, 0, thick)]
        h = tall(s[k]) if callable(tall) else tall
        y = max(g[1], (g[0] + g[2]) / 2) + h + b.r.uniform(-0.05, 0.05)
        j = b.r.uniform(-0.035, 0.035, 5)
        e = thick / 2
        polys.append([(-e * 1.25 + j[0], min(g) - 0.9), (e * 1.25 + j[1], min(g) - 0.9), (e * 1.05 + j[2], (y + min(g)) / 2), (e * 0.8 + j[3], y - 0.06), (0, y + 0.03), (-e * 0.8 + j[4], y - 0.05), (-e * 1.05 + j[1], (y + min(g)) / 2)])
    b.add(sweep(polys, lambda k, q: np.c_[c[k][0] + n[k][0] * q[:, 0], q[:, 1], c[k][1] + n[k][1] * q[:, 0]]), dict(side=kind, top="wall_top"), name)
    if cope:
        a = b.r.uniform(0, 0.4)
        while a < s[-1] - 0.3:
            long = b.r.uniform(0.35, 0.85)
            if b.r.random() < 0.9:
                k = min(int(np.searchsorted(s, a + long / 2)), len(s) - 1)
                f = (a + long / 2 - s[k - 1]) / max(s[k] - s[k - 1], 1e-6) if k else 0
                m = c[k - 1][:2] * (1 - f) + c[k][:2] * f if k else c[0][:2]
                top = (polys[k - 1][4][1] * (1 - f) + polys[k][4][1] * f) if k else polys[0][4][1]
                turn = -math.atan2(t[k][1], t[k][0]) + b.r.uniform(-0.12, 0.12)
                L = Local(turned(m, long, thick * b.r.uniform(0.86, 1.02), turn), 0, 1, 0)
                tip = b.r.uniform(-0.05, 0.05)
                b.add(blockof(L, 0, L.U, top - 0.2, 0, 0, L.V, b.r, 0.05, top=lambda u, v: top + 0.07 + 0.03 * math.sin(a * 9) + tip * (u / L.U - 0.5)), kind, name)
            a += long


def lowwall(h, u0, u1, v0, v1, top, name="wall", kind="rubble", wear=0.025):
    h.b.add(lump(h.at, marks(u0, u1, 0.8, h.r), marks(v0, v1, 0.8, h.r), [0, 0.8, 0.9, 1], h.low, top, wear), dict(side=kind, top="wall_top"), name)


def boards(h, side, a0, a1, y0, top, n=0.1, gap=(), name="cladding"):
    r, a, k = h.r, a0, 0
    while a < a1 - 0.05:
        b = min(r.uniform(0.3, 0.46), a1 - a)
        m = a + b / 2
        if not any(p < m < q for p, q in gap):
            lift = 0.0 if k % 2 else 0.045
            u0, v0 = h.side(side, a, n - lift)
            u1, v1 = h.side(side, a + b + 0.03, n - lift + 0.075)
            t = top if callable(top) else (lambda u, v: top)
            lo = y0 + r.uniform(-0.03, 0.03)
            pts = [(u, y, v) for u in (float(u0), float(u1)) for v in (float(v0), float(v1)) for y in (lo, float(t(u, v)))]
            h.b.add(hull(h.at(pts)), "timber", name)
        a += b
        k += 1


def frame(w, name, quad, eave, slope, roof, plinth=0.35, thick=0.42, door=None, floor=None, sag=0.05, sway=0.045, floor_kind="mud", open_sides=(), lean=(0, 0), wear=0.03, rear=None, party=None):
    h = House(w, name, quad, eave, slope, roof, (thick, 0.12 if party == "right" else thick, thick if rear is None else rear[0], 0.12 if party == "left" else thick), door, floor, sway, sag, None if rear is None else rear[1], wear, "rubble", lean, floor_kind)
    top = lambda u, v: np.full(np.shape(u), 40.0)
    h.b.cut(lump(h.at, [-1.5, h.U + 1.5], [-1.5, h.V + 1.5], [0, 1], plinth, 40.0), "wall_top", "wall")
    for side in open_sides:
        a1 = h.U if side in ("front", "back") else h.V
        p = [h.side(side, a, n) for a in (thick * 0.9, a1 - thick * 0.9) for n in (-0.6, thick + 0.2)]
        us, vs = sorted({round(float(q[0]), 3) for q in p}), sorted({round(float(q[1]), 3) for q in p})
        h.b.cut(lump(h.at, us, vs, [0, 1], 0.03, 5.0), floor_kind, "wall")
    return h


def smithy(w):
    h = House(w, "smithy", turned((-43.8, -32.3), 5.0, 4.6, 0.1, w.rng("smithy plan"), 0.1), 2.45, 0.8, "gable", (0.55, 0.6, 0.6, 0.6), door=(1.6, 0), floor_kind="mud", sag=0.07)
    h.hole("front", 1.55, 1.9, 0.0, 2.05, what="door", name="wide door", lintel="timber")
    h.hole("front", 3.75, 1.15, 0.95, 0.95, 0.1, name="light", lintel="timber")
    h.hole("left", 2.2, 0.75, 1.15, 0.8, 0.25, name="light", lintel="stone")
    h.rafters(0.7)
    h.truss(h.U * 0.52, 0.22)
    h.cover("slate", gauge=0.33)
    b, r = h.b, h.r
    h.chimney("right", 3.2, 1.7, 0.75, 1.15, 1.0, stack=0.8, sill=0.72, name="forge")
    b.add(blockof(h.at, h.U - 2.35, h.U - 1.2, -0.3, 0.74, 2.4, 4.0, r, 0.04), dict(side="rubble", top="wall_top"), "forge")
    b.cut(blockof(h.at, h.U - 2.1, h.U - 1.42, 0.6, 1.0, 2.85, 3.55), "rubble", "forge")
    lowwall(h, 0.62, 1.45, 3.05, 4.05, 0.85, "bench", "timber", 0.012)
    b.add(blockof(h.at, h.U - 2.3, h.U - 1.0, -0.2, 0.52, 1.35, 1.95, r, 0.03), "dressed", "bosh")
    b.cut(blockof(h.at, h.U - 2.18, h.U - 1.12, 0.12, 0.8, 1.47, 1.83), "dressed", "bosh")
    h.room_mark()
    h.done()


def stable(w):
    h = frame(w, "stable", against(5, 3, 3.15, 8.5, 4.62, skew=0.08, bite=0.4), 2.45, 0.86, "gable", 0.16, 0.4, door=(2.7, 0), floor_kind="paving", sag=0.1, rear=(0.9, None))
    r, b, V = h.r, h.b, h.V - 0.45
    bays = [0.22, 0.22 + (h.U - 0.44) / 3, 0.22 + (h.U - 0.44) * 2 / 3, h.U - 0.22]
    for a0, a1 in zip(bays, bays[1:]):
        u0, u1 = a0 + 0.16, a1 - 0.16
        b.cut(lump(h.at, [u0, u1], [-0.7, 0.7], [0, 1], 0.02, 1.4), "step", "wall")
    h.posts("front", bays, 0.22, 0.24, foot=False, brace=0.4)
    h.posts("back", bays, 0.2, 1.4, foot=False, brace=0.55, top=float(h.under(0, V - 0.95)) - 0.42)
    h.channel()
    for a in bays[1:-1]:
        h.truss(a, 0.2)
        v0 = V - 3.0
        for k in range(4):
            b.add(beam(h.at, (a, 0.2 + k * 0.3, v0), (a, 0.24 + k * 0.33, V - 0.7), 0.075, 0.29, r, parts=2), "timber", "stall")
        b.add(beam(h.at, (a, -0.3, v0), (a, 1.45, v0), 0.17, 0.17, r, up=(1, 0, 0), parts=1), "timber", "stall")
    u0, u1 = 0.45, h.U - 0.45
    b.add(lump(h.at, marks(u0, u1, 1.0, r), [V - 1.3, V - 0.7], [0, 0.5, 1], -0.4, 0.98, 0.018), dict(side="rubble", top="dressed"), "manger")
    b.cut(lump(h.at, marks(u0 + 0.1, u1 - 0.1, 1.0, r), [V - 1.19, V - 0.84], [0, 1], 0.68, 1.3, 0.01), "dressed", "manger")
    for u in marks(u0 + 0.1, u1 - 0.1, 0.42, r, 0.1):
        b.add(beam(h.at, (u, 1.42, V - 0.86), (u, 2.05, V - 1.24), 0.062, 0.062, None, parts=1), "timber", "rack")
    for y, v in ((1.4, V - 0.85), (2.07, V - 1.25)):
        b.add(beam(h.at, (u0, y, v), (u1, y, v), 0.09, 0.09, r), "timber", "rack")
    for side in ("left", "right"):
        boards(h, side, 0.1, h.V - 0.3, 0.12, lambda u, v: float(h.under(u, v)) + 0.03, 0.16)
        h.posts(side, [0.25, 2.3, V - 0.6], 0.18, 0.3, foot=False, brace=0, plate=False)
    h.rafters(0.75, 0.35)
    h.cover("slate", gauge=0.37, over=0.34)
    b.cut(lump(h.at, marks(-0.8, h.U - 0.6, 1.0, r), [V - 3.42, V - 3.16], [0, 1], -0.075, 0.6), "paving", "drain")
    landcut(w, lump(h.at, [-0.9, h.U - 0.6], [V - 3.5, V - 3.08], [0, 1], -0.2, 0.6))
    h.room_mark(u=h.U / 2)
    listdoor(w, "stable stalls", (*[q for q in (h.at.spot(h.U / 2, 0)[0], h.floor, h.at.spot(h.U / 2, 0)[1])],), h.at.way(0, -1), (0.95, 2.1))
    h.done()


def barracks(w):
    h = House(w, "barracks", [(-11.3, -13.4), (-21.1, -13.75), (-21.13, -8.6), (-11.4, -8.5)], 5.2, 0.84, "gable", (0.75, 0.7, 0.7, 0.65), door=(0, 1.6), sag=0.07)
    r, b = h.r, h.b
    h.hole("left", 1.65, 1.1, 0.0, 2.0, head="arch", what="door", name="yard door", jambs=True, leaf=(1, 100, True))
    h.hole("left", 2.78, 0.3, 1.25, 0.7, 0.2, name="window", lintel="stone")
    h.hole("left", 2.0, 0.5, 3.5, 0.75, 0.3, name="loft window", lintel="timber")
    u0 = 1.5
    h.hole("front", u0, 0.9, 3.0, 1.95, what="door", name="loft door", lintel="timber", leaf=(1, 98, True))
    h.hole("front", 7.1, 1.1, 0.0, 2.05, head="seg", what="door", name="men's door", jambs=True, leaf=(-1, 98, True))
    h.hole("front", 8.7, 0.45, 1.2, 0.9, 0.45, name="window", lintel="stone")
    for u in (6.0, 8.3):
        h.hole("front", u, 0.45, 3.5, 0.75, 0.3, name="loft window", lintel="timber")
    h.hole("back", 8.4, 0.4, 1.3, 0.8, 0.4, name="window", lintel="stone")
    h.hole("back", 4.6, 0.4, 3.5, 0.7, 0.3, name="loft window", lintel="stone")
    h.hole("left", 3.9, 0.45, 3.5, 0.75, 0.3, name="loft window 3", lintel="stone")
    b.add(lump(h.at, [3.75, 4.2], marks(0.5, h.V - 0.5, 1.1, r), [0, 0.8, 1], h.low, 2.6, 0.02), dict(side="wall_face", top="wall_top"), "cross wall")
    b.cut(blockof(h.at, 3.5, 4.5, 0.03, 2.03, 1.0, 1.9), "opening", "cross wall")
    h.loft(2.62, h.room[0], h.room[1], 0.75, h.V - 0.7)
    h.chimney("right", h.V / 2, 1.9, 0.6, 1.3, 1.15, stack=0.9)
    h.chimney("back", 2.3, 1.6, 0.45, 1.05, 1.1, stack=0.8, name="guard hearth")
    for a in (2.6, 5.2, 7.6):
        h.truss(a, 0.24, 0.5, king=False)
    h.purlins((0.5,), 0.17)
    h.rafters(0.55, 0.22)
    h.cover("slate", gauge=0.34, over=0.26)
    lad = [h.U - 1.75]
    b.cut(blockof(h.at, lad[0] + 0.28, lad[0] + 1.14, 2.3, 3.4, h.V - 2.3, h.V - 1.2), "opening", "hatch")
    for e in (0, 0.42):
        b.add(beam(h.at, (lad[0] + 0.5 + e, 0.02, h.V - 2.9), (lad[0] + 0.5 + e, 3.55, h.V - 1.43), 0.075, 0.09, r, parts=1), "timber", "ladder")
    for k in range(9):
        b.add(beam(h.at, (lad[0] + 0.48, 0.3 + k * 0.29, h.V - 2.9 + (0.3 + k * 0.29) / 2.88 * 1.2), (lad[0] + 0.95, 0.3 + k * 0.29, h.V - 2.9 + (0.3 + k * 0.29) / 2.88 * 1.2), 0.062, 0.062, None, parts=1), "timber", "ladder")
    x, z = h.at.spot(lad[0] + 0.7, h.V - 2.9)
    w.place("ladder", "barracks loft ladder", (x, h.floor, z), h.at.way(0, 1), (0.45, 2.7))
    n, tread = 15, 0.27
    rise = 3.0 / n
    g = w.ground
    for k in range(-1, n + 1):
        a = u0 + 0.66 + (n - 1 - k) * tread if k < n else u0 - 0.62
        a1 = u0 + 0.62 if k == n else a + tread + 0.02
        y = rise * (k + 1) if k < n else 3.0
        lo = min(g(*h.at.spot(a, -0.6)), g(*h.at.spot(a, -1.2))) - h.floor - 0.8
        b.add(blockof(h.at, a if k == n else a - 0.0, a1 if k == n else a1 + 0.05, lo, min(y, 3.0) - 0.01, -1.12, 0.08, r, 0.02), dict(side="rubble", top="step"), "stair")
    b.add(blockof(h.at, u0 + 0.56, u0 + 0.72, -1.0, 2.99, -1.12, 0.08, r, 0.02), dict(side="rubble", top="step"), "stair")
    x, z = h.at.spot(u0 + 0.66 + (n + 1) * tread, -0.55)
    w.place("stair", "barracks outside stair", (x, h.floor, z), h.at.way(1, 0), (1.1, 3.0))
    h.room_mark("ground floor", tall=2.4)
    h.done()


def lodge(w):
    h = House(w, "guard lodge", against(0, 3, 2.9, 7.0, 3.7), 2.3, 0.5, "pent", (0.55, 0.55, 0.7, 0.55), door=(1.0, 0), rear=1.3, sag=0.03)
    h.hole("front", 1.15, 1.0, 0.0, 1.95, what="door", name="door", lintel="stone", leaf=(-1, 97, True))
    h.hole("front", 2.9, 0.6, 1.1, 0.75, 0.3, name="window", lintel="timber")
    h.chimney("left", 2.7, 1.45, 0.35, 0.95, 1.1, stack=0.72)
    h.rafters(0.5)
    h.cover("slate", gauge=0.29)
    lowwall(h, 1.6, h.U - 0.5, h.V - 1.5, h.V - 0.9, 0.46, "bench", "timber", 0.01)
    h.room_mark()
    h.done()


def brewhouse(w):
    h = House(w, "brewhouse", against(6, 2, 1.2, 7.6, 5.0, side=1, bite=0.4, skew=-0.15), 2.4, 0.76, "gable", (0.65, 0.65, 1.3, 0.65), door=(2.0, 0), sag=0.07, fall=(0.02, 0.0))
    r, b = h.r, h.b
    h.hole("front", 1.9, 1.5, 0.0, 2.05, head="seg", what="door", name="cart door", jambs=True, leaf=(-1, 105, True))
    h.hole("front", 4.5, 0.7, 1.15, 0.8, 0.3, name="window", lintel="timber")
    h.hole("right", 2.0, 0.6, 1.3, 0.7, 0.3, name="window", lintel="stone")
    h.chimney("left", 3.1, 2.1, 0.5, 1.3, 1.1, stack=0.95, sill=0.0, name="copper hearth")
    u0, v0 = 1.72, 3.1
    b.add(blockof(h.at, 0.3, u0 + 0.1, -0.3, 1.2, v0 - 0.66, v0 + 0.66, r, 0.03), dict(side="rubble", top="wall_top"), "copper")
    b.late(blockof(h.at, 0.55, 0.93, 0.06, 1.45, v0 - 0.2, v0 + 0.2), "opening", "copper")
    ring = lambda q, y: [(u0 + q * math.cos(k * math.pi / 8), y, v0 + q * math.sin(k * math.pi / 8)) for k in range(16)]
    b.add(loft([h.at(ring(0.92, -0.3)), h.at(ring(0.88, 0.6)), h.at(ring(0.82, 1.18))]), dict(side="rubble", top="wall_top"), "copper")
    b.cut(loft([h.at(ring(0.35, 0.62)), h.at(ring(0.56, 0.85)), h.at(ring(0.6, 1.5))]), "lead", "copper")
    b.cut(blockof(h.at, 0.6, u0 + 1.2, 0.06, 0.48, v0 - 0.22, v0 + 0.22), "opening", "copper")
    b.add(blockof(h.at, u0 - 0.3, u0 + 0.5, -0.3, 0.3, v0 - 1.32, v0 - 0.84, r, 0.03), "dressed", "copper step")
    b.add(lump(h.at, marks(3.6, h.U - 0.6, 0.9, r), [h.V - 2.0, h.V - 1.2], [0, 1], -0.3, 0.55, 0.012), dict(side="rubble", top="dressed"), "tun stand")
    for u in (4.15, 5.35):
        ring2 = lambda q, y: [(u + q * math.cos(k * math.pi / 7), y, h.V - 1.6 + q * math.sin(k * math.pi / 7)) for k in range(14)]
        b.add(loft([h.at(ring2(0.46, 0.5)), h.at(ring2(0.52, 1.3))]), "timber", "tun")
        b.cut(loft([h.at(ring2(0.4, 0.68)), h.at(ring2(0.44, 1.5))]), "timber", "tun")
    h.truss(3.3, 0.24)
    h.rafters(0.7)
    h.channel()
    h.cover("slate", gauge=0.34)
    b.cut(hull(h.at([(u, y, v) for u, d in ((h.U + 0.4, -0.13), (2.9, -0.07)) for v in (1.02, 1.28) for y in (d, 0.32)])), "paving", "drain")
    h.room_mark()
    h.done()


def workshop(w):
    pass


def armoury(w):
    h = House(w, "armoury", against(0, 5, 3.7, 8.1, 3.7, skew=0.06), 2.7, 0.7, "pent", (0.8, 0.7, 0.8, 0.7), door=(1.9, 0), sag=0.02, rear=1.6)
    h.hole("front", 1.95, 1.05, 0.0, 1.95, head="arch", what="door", name="door", jambs=True, leaf=(-1, 98, True))
    h.hole("left", 1.9, 0.22, 1.3, 0.8, 1.0, name="slit", lintel="stone")
    h.hole("front", 3.35, 0.22, 1.3, 0.8, 0.8, name="slit", lintel="stone")
    h.rafters(0.5)
    h.cover("slate", gauge=0.36)
    h.room_mark()
    h.done()


def woodstore(w):
    h = frame(w, "wood store", against(6, 3, 3.75, 8.3, 3.0, side=1, bite=-0.09), 1.95, 0.36, "pent", 0.3, 0.38, door=(2.2, 0), open_sides=("front",), rear=(0.55, 0.5), sag=0.12)
    spots = [0.2, h.U / 2, h.U - 0.2]
    h.posts("front", spots, 0.18, 0.2, brace=0.45)
    h.posts("back", spots, 0.16, 0.5, foot=False, brace=0, top=float(h.under(0, h.V - 0.5)) - 0.12)
    for side in ("left", "right"):
        boards(h, side, 0.1, h.V - 0.3, 0.25, lambda u, v: float(h.under(u, v)) + 0.03, 0.14)
    h.rafters(0.65, 0.3)
    h.cover("board", over=0.36)
    h.done()


def sty(w):
    h = House(w, "pigsty", turned((40.95, -12.85), 3.7, 1.9, math.pi / 2), 1.25, 0.58, "pent", (0.4, 0.42, 0.42, 0.42), door=(1.0, 0), sag=0.02, floor_kind="mud")
    h.hole("front", 1.0, 0.62, 0.0, 0.85, what="door", name="pig door", lintel="stone")
    h.hole("front", 2.7, 0.62, 0.0, 0.85, what="door", name="pig door 2", lintel="stone")
    h.b.add(lump(h.at, [1.65, 2.0], marks(0.3, h.V - 0.5, 0.8), [0, 1], -0.5, 1.2, 0.02), "rubble", "wall")
    h.cover("slate", gauge=0.4)
    e = h.U - 0.2
    for line in (((0.2, 0.0), (0.18, -0.95)), ((0.16, -1.7), (0.15, -1.95), (1.0, -2.05), (1.8, -2.0)), ((1.8, -2.0), (2.7, -2.05), (e, -1.9), (e, -1.7)), ((e, -0.95), (e, 0.0)), ((1.83, 0.1), (1.8, -2.0))):
        dry(w, h.b, [h.at.spot(*p) for p in line], 0.95, 0.4, step=0.8, name="run")
    for u in (0.17, e):
        for v in (-0.95, -1.7):
            x, z = h.at.spot(u, v)
            h.b.add(box((x, z), 0.2, 0.2, w.ground(x, z) - 0.5, w.ground(x, z) + 1.12, 0.05), "dressed", "gate post")
    for u in (0.85, 2.75):
        x, z = h.at.spot(u, -1.55)
        y = w.ground(x, z)
        L = Local(turned((x, z), 0.95, 0.4, math.pi / 2, h.r, 0.02), y + 0.26, 3, 0.02)
        h.b.add(lump(L, [0, 0.95], [0, 0.4], [0, 1], -0.5, 0.0, 0.01), "dressed", "trough")
        h.b.cut(lump(L, [0.09, 0.86], [0.08, 0.32], [0, 1], -0.17, 0.3), "dressed", "trough")
    h.done()


def hay(w):
    h = frame(w, "timber barn", turned((39.9, -39.6), 7.9, 4.5, 0.09, w.rng("hay plan"), 0.12), 3.05, 1.12, "gable", 0.45, 0.45, door=(3.95, 0), floor_kind="soil", sag=0.12)
    r, b = h.r, h.b
    spots = [0.25, 2.45, 5.45, h.U - 0.25]
    b.cut(lump(h.at, [2.6, 5.3], [-0.6, 0.7], [0, 1], 0.03, 3), "step", "wall")
    h.posts("front", spots, 0.24, 0.24, foot=False)
    h.posts("back", spots, 0.24, 0.24, foot=False)
    for a in spots[1:-1]:
        h.truss(a, 0.24, 0.5, king=True)
    boards(h, "front", 0.1, h.U - 0.1, 0.38, h.eave - 0.05, 0.14, gap=((2.55, 5.35),))
    boards(h, "back", 0.1, h.U - 0.1, 0.38, h.eave - 0.05, 0.14)
    for side in ("left", "right"):
        boards(h, side, 0.15, h.V - 0.15, 0.38, lambda u, v: float(h.under(u, v)) + 0.03, 0.14)
        h.posts(side, [h.V / 2], 0.2, 0.26, foot=False, brace=0, plate=False, top=float(h.under(0, h.V / 2)))
    h.purlins((0.5,), 0.18)
    h.rafters(0.6, 0.3)
    h.cover("shingle", over=0.35, gauge=0.3)
    x, z = h.at.spot(3.95, 0)
    listdoor(w, "timber barn door", (x, h.floor, z), h.at.way(0, -1), (2.7, 2.7))
    h.room_mark()
    h.done()


def lower_corner(w):
    h = House(w, "latrine", against(6, 0, 5.0, 8.6, 2.3, side=1, bite=0.4), 2.4, 0.52, "pent", (0.42, 0.42, 0.95, 0.42), door=(2.9, 0), rear=0.5, sag=0.02)
    h.hole("front", 2.85, 0.85, 0.0, 1.85, what="door", name="door", lintel="timber")
    h.hole("front", 1.2, 0.35, 1.45, 0.3, 0.1, name="vent", lintel="stone")
    h.b.add(lump(h.at, [0.38, 2.35], [(h.V - 0.2) - 1.35, (h.V - 0.2) - 0.7], [0, 1], -0.5, 0.45, 0.01), dict(side="rubble", top="timber"), "seat")
    for u in (0.8, 1.38, 1.95):
        ring = lambda q, y: [(u + q * math.cos(k * math.pi / 5), y, (h.V - 0.2) - 1.03 + q * math.sin(k * math.pi / 5)) for k in range(10)]
        h.b.cut(loft([h.at(ring(0.15, -0.6)), h.at(ring(0.13, 0.7))]), "opening", "seat")
    h.b.cut(lump(h.at, [-0.7, 2.25], [(h.V - 0.2) - 1.2, (h.V - 0.2) - 0.86], [0, 1], -0.75, 0.2), "rubble", "chute")
    landcut(w, lump(h.at, [-1.0, 2.35], [(h.V - 0.2) - 1.35, (h.V - 0.2) - 0.75], [0, 1], -0.85, 0.3))
    h.cover("slate", gauge=0.3)
    h.room_mark()
    h.done()
    b = Build(w, "drains west")
    x, z = h.at.spot(-0.4, (h.V - 0.2) - 1.02)
    y = h.floor - 0.72
    spot = outlet(w, b, 1, 5, 5.0, y - 0.35, name="west outlet", inner=3.0)
    drain(w, b, [(x, z), ((x + spot[0]) / 2, (z + spot[1]) / 2 - 0.2), tuple(spot)], 0.34, 0.6)
    b.done()
    h = House(w, "kennels", against(6, 0, 9.4, 13.6, 2.1, side=1, bite=0.4), 1.75, 0.44, "pent", (0.4, 0.4, 0.95, 0.4), door=(1.0, 0), rear=0.6, sag=0.03)
    h.hole("front", 1.0, 0.7, 0.0, 1.2, what="door", name="dog door", lintel="timber")
    h.hole("front", 3.1, 0.7, 0.0, 1.2, what="door", name="dog door 2", lintel="timber")
    lowwall(h, 0.35, h.U - 0.35, (h.V - 0.2) - 1.3, (h.V - 0.2) - 0.7, 0.32, "bench", "timber", 0.01)
    h.cover("board", over=0.3)
    q = [h.at.spot(*p) for p in ((0.15, 0.1), (0.1, -2.6), (h.U * 0.55, -2.8))]
    q2 = [h.at.spot(*p) for p in ((h.U * 0.55 + 0.95, -2.75), (h.U - 0.1, -2.6), (h.U - 0.15, 0.1))]
    for line in (q, q2):
        for a, c in zip(line, line[1:]):
            dry(w, h.b, [a, c], 1.3, 0.42, name="run")
    h.done()


def well(w):
    b = Build(w, "well")
    r = b.r
    at = (-14.8, -34.6)
    g = w.ground(*at)
    inner, outer = 0.82, 1.22
    b.add(round_(at, outer, g - 9, g + 0.84, outer * 0.97, 40), dict(side="wall_face", top="dressed"), "kerb")
    b.add(round_(at, outer + 0.05, g + 0.7, g + 0.86, outer + 0.03, 40), "dressed", "kerb")
    b.add(round_(at, 2.45, g - 0.6, g + 0.13, 2.3, 17, 0.2), dict(side="step", top="paving"), "apron")
    b.cut(round_(at, inner, g - 8.6, g + 1.4, inner, 28), dict(side="rubble", top="bed_shallow"), "shaft")
    landcut(w, round_(at, outer - 0.15, g - 8.8, g + 1.4, outer - 0.15, 18))
    turn = 0.28
    q = turned(at, 3.0, 2.7, turn, r, 0.08)
    L = Local(q, g, 7, 0.03, 0.03, 2.2)
    for u in (0.12, L.U - 0.12):
        for v in (0.12, L.V - 0.12):
            b.add(blockof(L, u - 0.24, u + 0.24, -0.5, 0.3, v - 0.24, v + 0.24, r, 0.05), "block", "pad")
            b.add(beam(L, (u, 0.24, v), (u, 2.5, v), 0.2, 0.2, r, up=(1, 0, 0), parts=2), "timber", "frame")
    for v in (0.12, L.V - 0.12):
        b.add(beam(L, (-0.25, 2.5, v), (L.U + 0.25, 2.5, v), 0.19, 0.2, r), "timber", "frame")
    for u in (0.12, L.U - 0.12):
        b.add(beam(L, (u, 2.52, -0.25), (u, 2.52, L.V + 0.25), 0.18, 0.18, r), "timber", "frame")
        b.add(beam(L, (u, 1.25, 0.05), (u, 1.25, L.V - 0.05), 0.13, 0.16, r), "timber", "frame")
    b.add(beam(L, (-0.12, 1.37, L.V / 2), (L.U + 0.42, 1.37, L.V / 2), 0.26, 0.26, r, parts=3), "timber", "windlass")
    b.add(beam(L, (L.U + 0.36, 1.37, L.V / 2), (L.U + 0.36, 0.95, L.V / 2 + 0.1), 0.075, 0.075, None, up=(1, 0, 0), parts=1), "timber", "windlass")
    b.add(beam(L, (L.U + 0.33, 0.97, L.V / 2 + 0.1), (L.U + 0.72, 0.97, L.V / 2 + 0.1), 0.07, 0.07, None, parts=1), "timber", "windlass")
    roof = lambda u, v: 2.6 + 0.82 * np.minimum(np.minimum(u, L.U - u), np.minimum(v, L.V - v))
    us, vs = [-0.5, 0.2, 0.75, L.U / 2, L.U - 0.75, L.U - 0.2, L.U + 0.5], [-0.5, 0.2, 0.75, L.V / 2, L.V - 0.75, L.V - 0.2, L.V + 0.5]
    b.add(lump(L, us, vs, [0, 1], lambda u, v: roof(u, v) - 0.02, lambda u, v: roof(u, v) + 0.14, 0.012), dict(side="roof", top="roof", bottom="timber"), "roof")
    b.add(blockof(L, L.U / 2 - 0.25, L.U / 2 + 0.25, 3.5, 3.95, L.V / 2 - 0.13, L.V / 2 + 0.13, r, 0.04), "timber", "roof")
    w.place("well", "ward well", (at[0], g + 0.84, at[1]), (0, 1), (1.64, 9.4))
    b.done()


def spring(w):
    b = Build(w, "spring")
    r = b.r
    ledges(w, b, (7.5, -41.3), 5.2, 2.0, 1.75, 1, 0.0, ((-1.9, 1.75, 0.75, 0.5), (-0.7, 1.6, 0.5, -0.4)))
    line = [(9.2, -39.2), (8.9, -37.2), (8.0, -35.4)]
    y = max(w.ground(*line[0]) + 0.62, w.ground(*line[1]) + 0.7)
    spots = []
    for k, at in enumerate(line):
        turn = 1.62 - 0.22 * k
        long, wide = r.uniform(1.55, 1.9), r.uniform(0.72, 0.82)
        g = w.ground(*at)
        top = min(y - 0.14 * k, g + 0.72)
        L = Local(turned(at, long, wide, -turn, r, 0.04), top, 11 + k, 0.02)
        b.add(lump(L, [0, long / 2, long], [0, wide / 2, wide], [0, 0.7, 1], -1.4, 0.0, 0.015), "dressed", "trough")
        b.cut(lump(L, [0.13, long / 2, long - 0.13], [0.13, wide - 0.13], [0, 1], -0.42, 0.4), dict(side="dressed", top="bed_shallow"), "trough")
        b.cut(blockof(L, long - 0.3, long + 0.3, -0.07, 0.2, wide / 2 - 0.09, wide / 2 + 0.09), "dressed", "trough")
        spots.append((at, top))
        w.place("spout", f"spring trough {k + 1}", (at[0], top, at[1]), (0, 1), (long, 0.4))
    s = np.array([8.75, 0, -39.75])
    y0 = spots[0][1] + 0.16
    b.add(hull([(s[0] - 0.4, y0 - 0.5, s[2] - 0.6), (s[0] + 0.35, y0 - 0.5, s[2] - 0.7), (s[0] - 0.12, y0 - 0.12, s[2] + 0.28), (s[0] + 0.28, y0 - 0.12, s[2] + 0.2), (s[0] - 0.35, y0 + 0.08, s[2] - 0.6), (s[0] + 0.35, y0 + 0.08, s[2] - 0.6), (s[0] - 0.12, y0 + 0.02, s[2] + 0.3), (s[0] + 0.28, y0 + 0.02, s[2] + 0.22)]), "dressed", "spout")
    drain(w, b, [(7.6, -34.4), (4.6, -34.6), (-1.0, -33.4), (-3.6, -29.4), (-3.9, -24.0), (-3.6, -18.4)], 0.3, 0.12, name="overflow")
    b.done()


def bakehouse(w):
    h = House(w, "bakehouse", chord(2, (2, 3.15), (3, 2.5), 5.9, skew=0.12), 2.75, 0.74, "gable", (0.65, 0.65, 0.7, 0.65), door=(1.5, 0), sag=0.06)
    r, b = h.r, h.b
    h.hole("front", 1.5, 1.15, 0.0, 2.05, head="seg", what="door", name="door", jambs=True, leaf=(-1, 100, True))
    h.hole("front", 3.9, 0.95, 1.0, 0.95, 0.25, name="hatch", lintel="timber")
    h.hole("front", 5.9, 0.55, 1.2, 0.8, 0.3, name="window", lintel="stone")
    h.hole("left", 1.9, 0.6, 1.3, 0.8, 0.3, name="window", lintel="stone")
    b.add(lump(h.at, marks(3.2, h.U - 0.4, 0.9, r), marks(h.V - 3.35, h.V - 0.5, 0.9, r), [0, 0.6, 1], -0.5, lambda u, v: 1.95 + 0.5 * np.sin(np.pi * np.clip((v - h.V + 3.35) / 2.9, 0, 1)) * np.sin(np.pi * np.clip((u - 3.2) / (h.U - 3.6), 0, 1)), 0.03), dict(side="rubble", top="rubble"), "oven")
    for u0, rad in ((4.95, 0.98),):
        v0 = h.V - 1.95
        dome = [(rad * 0.98, 0.95), (rad, 1.05), (rad * 0.86, 1.24), (rad * 0.55, 1.38), (rad * 0.12, 1.43)]
        b.cut(loft([h.at([(u0 + q * math.cos(k * math.pi / 8), y, v0 + q * math.sin(k * math.pi / 8)) for k in range(16)]) for q, y in dome]), dict(side="rubble", top="paving"), "oven")
        poly = [(-0.3, 0.95), (0.3, 0.95), (0.3, 1.2), (0.18, 1.32), (-0.18, 1.32), (-0.3, 1.2)]
        b.cut(sweep([poly, poly], lambda k, q: h.at(np.c_[u0 + q[:, 0], q[:, 1], np.full(len(q), (h.V - 3.7, v0 - 0.7)[k])])), dict(side="rubble", top="paving"), "oven")
        b.add(blockof(h.at, u0 - 0.55, u0 + 0.55, 0.78, 0.97, h.V - 3.62, h.V - 3.2, r, 0.02), "dressed", "oven")
    stack = [(4.45, 5.45, h.V - 3.55, h.V - 2.75, 1.75), (4.5, 5.4, h.V - 3.3, h.V - 2.6, 2.6), (4.55, 5.35, h.V - 3.1, h.V - 2.4, 6.3)]
    b.add(hull(h.at([(u, y, v) for u0, u1, v0, v1, y in stack[:2] for u in (u0, u1) for v in (v0, v1)])), "rubble", "chimney")
    b.add(hull(h.at([(u, y, v) for u0, u1, v0, v1, y in stack[1:] for u in (u0, u1) for v in (v0, v1)])), dict(side="rubble", top="wall_top"), "chimney")
    b.add(blockof(h.at, 4.47, 5.43, 5.95, 6.12, h.V - 3.2, h.V - 2.32, r), "dressed", "chimney")
    flue = [(4.72, 5.18, h.V - 3.75, h.V - 3.4, 1.55), (4.76, 5.14, h.V - 3.15, h.V - 2.8, 2.35), (4.76, 5.14, h.V - 2.94, h.V - 2.58, 6.8)]
    for p, q in zip(flue, flue[1:]):
        b.late(hull(h.at([(u, y, v) for u0, u1, v0, v1, y in (p, q) for u in (u0, u1) for v in (v0, v1)])), "rubble", "chimney")
    x, z = h.at.spot(4.95, h.V - 3.4)
    w.place("hearth", "bakehouse oven", (x, h.floor + 0.95, z), h.at.way(0, -1), (0.6, 0.37))
    x, z = h.at.spot(4.95, h.V - 2.76)
    w.place("flue", "bakehouse oven", (x, h.floor + 6.3, z), (0, 0), (0.38, 0.36))
    hollow(h, 0.75, 1.4, 2.9, h.V - 1.3, 0.82, "timber")
    lowwall(h, 0.62, 2.1, h.V - 1.2, h.V - 0.72, 0.3, "flour bench", "timber", 0.01)
    for a in (2.6,):
        h.truss(a, 0.24)
    h.purlins((0.5,), 0.18)
    h.rafters(0.7)
    h.channel()
    h.cover("slate", gauge=0.34)
    h.room_mark(u=2.6, v=2)
    h.done()


def kitchen(w):
    h = House(w, "kitchen", turned((-38.6, -48.9), 8.3, 5.3, 0.05, w.rng("kitchen plan"), 0.14), 2.75, 0.92, "gable", (0.65, 0.75, 0.65, 0.8), door=(5.6, h_back(5.3)), sag=0.08)
    r, b = h.r, h.b
    h.hole("back", 5.6, 1.2, 0.0, 2.05, head="seg", what="door", name="yard door", jambs=True, leaf=(1, 100, True))
    h.hole("front", 5.2, 0.95, 0.0, 1.95, what="door", name="back door", lintel="timber", leaf=(-1, 98, True))
    h.hole("back", 2.9, 1.0, 1.05, 0.9, 0.25, name="hatch", lintel="timber")
    h.hole("front", 2.6, 0.6, 1.2, 0.8, 0.3, name="window", lintel="stone")
    h.hole("right", 2.6, 0.55, 1.3, 0.85, 0.35, name="window", lintel="stone")
    h.chimney("left", h.V / 2, 3.1, 0.75, 2.3, 1.55, stack=1.12, name="great hearth", bore=0.29)
    for a in (2.9, 5.1):
        h.truss(a, 0.25, 0.5, king=True)
    h.purlins((0.5,), 0.18)
    h.rafters(0.55)
    h.cover("slate", gauge=0.33)
    h.quoins(("fl", "fr", "bl", "br"))
    lowwall(h, h.U - 1.6, h.U - 0.72, 0.62, 3.2, 0.86, "bench", "rubble", 0.012)
    b.cut(blockof(h.at, h.U - 1.42, h.U - 0.9, 0.66, 1.1, 1.0, 1.75), "dressed", "sink")
    b.cut(blockof(h.at, h.U - 0.95, h.U + 0.6, 0.67, 0.77, 1.32, 1.43), "dressed", "sink")
    b.add(blockof(h.at, h.U - 0.3, h.U + 0.26, 0.55, 0.66, 1.26, 1.49), "dressed", "sink")
    SINK.append((h.at.spot(h.U + 0.42, 1.37), h.at.spot(h.U + 0.75, -0.7), h.at.spot(h.U * 0.5, -0.85), h.at.spot(-0.7, -0.75)))
    h.room_mark()
    h.done()


def h_back(depth):
    return depth + 0.01


def garden(w):
    b = Build(w, "kitchen garden")
    r = b.r
    ring = [(-41.6, -82.62), (-39.4, -82.5), (-36.2, -82.0)], [(-34.75, -82.9), (-34.5, -84.6), (-34.35, -86.3)]
    for line in ring:
        dry(w, b, line, lambda s: 0.95 + 0.08 * math.sin(s * 1.7), 0.5, name="wall")
    for k in range(4):
        x0, z0 = -41.2 + 1.6 * k, -83.1 - 0.05 * k
        long = r.uniform(2.5, 3.3)
        L = Local([(x0, z0), (x0 + r.uniform(0.95, 1.15), z0), (x0 + 1.2, z0 - long), (x0 + 0.1, z0 - long - 0.2)], 0, 20 + k, 0.05)
        g = lambda u, v: np.array([w.ground(*L.spot(a, c)) for a, c in zip(np.ravel(u), np.ravel(v))]).reshape(np.shape(u))
        b.add(lump(L, [0, L.U * 0.25, L.U * 0.7, L.U], marks(0, L.V, 0.9, r), [0, 1], lambda u, v: g(u, v) - 0.4, lambda u, v: g(u, v) + 0.12 + 0.12 * np.sin(np.pi * np.clip(u / L.U, 0, 1)), 0.03), "soil", "bed")
    b.done()


def retaining(w):
    b = Build(w, "terrace steps")
    steps(w, b, (-29.7, -79.6), (-29.3, -87.0), 3.0, "west steps")
    steps(w, b, (31.6, -79.8), (31.0, -87.6), 3.4, "east steps")
    for line, h in (([(-27.95, -83.9), (-24.0, -83.1)], 0.35), ([(33.2, -84.0), (37.5, -85.4), (41.0, -87.6)], 0.8), ([(-42.42, -87.2), (-38.6, -87.8), (-35.4, -87.2), (-33.3, -85.8), (-31.1, -84.7)], 0.35)):
        dry(w, b, line, h, 0.6, name="terrace wall", kind="lower_course")
    ledges(w, b, (36.6, -83.8), 3.2, 1.8, 0.85, 1, 0.0, ((0.6, 1.4, 0.45, 0.8),))
    ledges(w, b, (-16.0, -54.6), 5.2, 2.2, 1.05, 1)
    ledges(w, b, (16.0, -54.6), 4.0, 1.8, 0.8, 1)
    ledges(w, b, (-25.4, -80.4), 3.0, 1.7, 0.4, 1, 0.0, ((-0.9, 1.4, 0.45, 0.2),))
    ledges(w, b, (24.2, -72.4), 2.0, 1.4, 0.6, -1)
    crop(w, b, (-19.8, -30.3), 3.4, 2.0, 0.35, -0.3)
    crop(w, b, (13.6, -10.8), 2.4, 1.5, 0.35, 0.2)
    b.done()


def keepstair(w):
    b = Build(w, "keep stair")
    r, g = b.r, w.ground
    sill = plan.GATES[8]["sill"]
    same = lambda p, wear=0: np.asarray(p, float).reshape(-1, 3)
    z0, z1, wall = -53.45, -55.85, -56.2
    rise, stone, wood = 0.175, 16, 10
    x2, x1 = -2.2, -5.2
    x0 = x1 - stone * 0.29
    foot = sill - rise * (stone + wood)
    steps(w, b, (x0, (z0 + z1) / 2), (x1, (z0 + z1) / 2), z0 - z1, "stone steps", low=foot, high=sill - rise * wood, walls=(False, True))
    b.add(blockof(same, x1 - 0.1, x1 + 0.36, g(x1, z0) - 3, sill - rise * wood - 0.34, wall, z0 + 0.4, r, 0.03), dict(side="rubble", top="wall_top"), "abutment")
    b.add(lump(same, [x2, -0.7, 0.8, 2.3], [wall, -54.6, -52.62], [0, 0.35, 0.7, 1], min(g(x2, -53), g(2.3, -53)) - 3, sill - 0.02), dict(side="wall_face", top="paving"), "landing")
    for u0, u1, v0, v1 in ((-2.52, 2.54, -52.94, -52.58), (2.2, 2.56, -55.86, -52.6), (-2.54, x2 + 0.01, -53.4, -52.6)):
        b.add(lump(same, marks(u0, u1, 1.3), marks(v0, v1, 1.3), [0, 0.85, 1], min(g(u0, v1), g(u1, v1)) - 3, sill + 0.95), dict(side="rubble", top="wall_top"), "parapet")
    pitch = rise / 0.3
    line = lambda u: sill - rise * wood + pitch * u - 0.1625
    for z in (z0 - 0.18, (z0 + z1) / 2, z1 + 0.2):
        b.add(beam(same, (x1 - 0.14, line(-0.14), z), (x2 + 0.06, line(x2 + 0.06 - x1), z), 0.16, 0.26, None, parts=1), "timber", "timber flight")
    b.add(blockof(same, x2 - 0.2, x2 + 0.03, sill - 0.28, sill - 0.05, z1 + 0.04, z0 - 0.03, r, 0.008), "timber", "timber flight")
    for k in range(wood):
        x = x1 + 0.3 * k
        y = sill - rise * (wood - k - 1)
        b.add(blockof(same, x - 0.03, x + 0.31, y - 0.075, y + r.uniform(-0.008, 0.008), z1 + 0.05, z0 - 0.02, r, 0.008), "timber", "timber flight")
    for x in (x1 + 0.12, (x1 + x2) / 2, x2 - 0.14):
        y = sill - rise * wood + (x - x1) * pitch
        b.add(beam(same, (x, y - 0.3, z0 - 0.1), (x, y + 1.12, z0 - 0.1), 0.11, 0.11, r, up=(1, 0, 0), parts=1), "timber", "timber flight")
    for h in (0.6, 1.08):
        b.add(beam(same, (x1 + 0.05, sill - rise * wood + h, z0 - 0.1), (x2 - 0.05, sill + h, z0 - 0.1), 0.08, 0.1, r, parts=1), "timber", "timber flight")
    w.place("stair", "keep stair timber flight", (x1, sill - rise * wood, (z0 + z1) / 2), (-1, 0), (z0 - z1, rise * wood))
    b.done()


def storehouse(w):
    h = House(w, "storehouse", turned((44.05, -54.45), 7.2, 4.7, 0.292 + math.pi, w.rng("store plan"), 0.1), 5.2, 0.95, "gable", (0.75, 0.75, 0.72, 0.75), door=(2.2, 0), sag=0.07)
    r, b = h.r, h.b
    h.hole("front", 2.0, 1.5, 0.0, 2.1, head="arch", what="door", name="undercroft door", jambs=True, leaf=(-1, 95, True))
    h.hole("front", 5.0, 0.9, 2.85, 1.5, what="door", name="hoist door", lintel="timber", leaf=(1, 100, True))
    for side, a in (("front", 3.6), ("back", 6.0), ("left", 2.4), ("right", 2.4)):
        h.hole(side, a, 0.24, 1.2, 0.8, 0.8, name="slit", lintel="stone")
    for side, a in (("back", 2.2), ("back", 5.0), ("left", 1.7), ("right", 2.35)):
        h.hole(side, a, 0.5, 3.35, 0.8, 0.3, name="window", lintel="stone")
    h.loft(2.72, h.room[0], h.room[1], joist=0.45)
    flight(h, (1.75, 3.55), (4.75, 3.55), 0.78, 2.72)
    for a in (2.4, 4.9):
        h.truss(a, 0.26, 0.5, king=True)
        b.add(beam(h.at, (a, 0.0, 2.15), (a, 2.6, 2.15), 0.26, 0.26, r, up=(1, 0, 0)), "timber", "frame")
    b.add(beam(h.at, (0.6, 2.42, 2.15), (h.U - 0.6, 2.42, 2.15), 0.24, 0.26, r), "timber", "frame")
    b.add(beam(h.at, (5.0, 4.56, 1.3), (5.0, 4.56, -1.05), 0.15, 0.18, r), "timber", "hoist")
    h.purlins((0.5,), 0.17)
    h.rafters(0.55)
    h.cover("slate", gauge=0.36)
    h.quoins(("fl", "fr", "bl", "br"))
    h.room_mark("undercroft", tall=2.4)
    h.done()


def granary(w):
    q = turned((42.4, -83.0), 4.9, 4.1, 0.22 + math.pi, w.rng("granary plan"), 0.08)
    b = Build(w, "granary")
    r = b.r
    t = Local(q, 0, 1, 0)
    top = max(w.ground(*t.spot(u, v)) for u in (0.3, 2.4, 4.6) for v in (0.3, 2, 3.8)) + 0.72
    L = Local(q, top, 31, 0.035, 0.05, 2.0, (0.012, -0.008))
    for u in (0.35, L.U / 2, L.U - 0.35):
        for v in (0.35, L.V / 2, L.V - 0.35):
            x, z = L.spot(u, v)
            g = w.ground(x, z) - top
            s = r.uniform(0.9, 1.08)
            b.add(round_((x, z), 0.27 * s, top + g - 0.5, top - 0.16, 0.17 * s, 9, r.uniform(0, 1)), "dressed", "staddle")
            b.add(round_((x, z), 0.36 * s, top - 0.19, top + 0.05, 0.2 * s, 11, r.uniform(0, 1)), "dressed", "staddle")
    for v in (0.35, L.V / 2, L.V - 0.35):
        b.add(beam(L, (-0.05, 0.1, v), (L.U + 0.05, 0.1, v), 0.24, 0.26, r), "timber", "frame")
    for u in marks(0.12, L.U - 0.12, 0.62, r, 0.05):
        b.add(beam(L, (u, 0.25, 0.07), (u, 0.25, L.V - 0.07), 0.13, 0.2, r), "timber", "frame")
    b.add(blockof(L, 0.05, L.U - 0.05, 0.32, 0.42, 0.05, L.V - 0.05), "timber", "floor")
    class F:
        pass
    h = House.__new__(House)
    h.w, h.name, h.b, h.r, h.eave, h.slope, h.roof, h.at, h.U, h.V, h.floor, h.thick, h.room, h.low = w, "granary", b, r, 2.68, 0.95, "gable", L, L.U, L.V, top, (0.12,) * 4, (0.12, L.U - 0.12, 0.12, L.V - 0.12), 0.4
    posts = [0.1, L.U / 2, L.U - 0.1]
    for side in ("front", "back"):
        h.posts(side, posts if side == "back" else [posts[0], posts[-1]], 0.19, 0.1, foot=False, brace=0.6)
        boards(h, side, 0.02, L.U - 0.02, 0.3, 2.65, 0.1, gap=((1.85, 2.85),) if side == "front" else ())
    for side in ("left", "right"):
        boards(h, side, 0.02, L.V - 0.02, 0.3, lambda u, v: float(h.under(u, v)) + 0.03, 0.1)
    for e in (1.8, 2.9):
        b.add(beam(L, (e, 0.35, 0.1), (e, 2.62, 0.1), 0.13, 0.13, r, up=(1, 0, 0), parts=1), "timber", "frame")
    for a in (1.62, 3.12):
        h.truss(a, 0.18, 0.5)
    h.rafters(0.5, 0.3)
    h.cover("shingle", gauge=0.2, over=0.38, verge=0.2)
    x, z = L.spot(2.35, 0)
    listdoor(w, "granary door", (x, top + 0.42, z), L.way(0, -1), (1.0, 1.98))
    b.add(lump(L, [1.86, 2.84], [-1.28, -0.42], [0, 1], lambda u, v: np.array([w.ground(*L.spot(p, c)) - top - 0.5 for p, c in zip(np.ravel(u), np.ravel(v))]).reshape(np.shape(u)), 0.22, 0.02), dict(side="rubble", top="step"), "steps")
    b.add(blockof(L, 1.9, 2.8, 0.2, 0.3, -0.72, -0.02, r, 0.01), "timber", "plank")
    at_, y, path_ = 2.84, 0.22, [(*L.spot(2.35, 0.7), 0.42), (*L.spot(2.35, 0.05), 0.42), (*L.spot(2.35, -0.72), 0.24), (*L.spot(2.6, -0.85), 0.22)]
    for k in range(7):
        x0, z0 = L.spot(at_ + 0.15, -0.85)
        y -= 0.205
        if top + y < w.ground(x0, z0) + 0.05:
            break
        b.add(lump(L, [at_ - 0.05, at_ + 0.31], [-1.3 + float(r.uniform(-0.05, 0.05)), -0.42], [0, 1], w.ground(x0, z0) - top - 0.5, y, 0.015), dict(side="rubble", top="step"), "steps")
        path_.append((x0, z0, y))
        at_ += 0.3
    x, z = L.spot(at_ + 0.35, -0.85)
    path_.append((x, z, w.ground(x, z) - top))
    w.way("granary steps", [(p[0], top + p[2], p[1], 0.8, 1.9) for p in path_[::-1]])
    w.place("stair", "granary steps", (x, w.ground(x, z), z), L.way(-1, 0), (0.86, 0.9))
    b.done()


def cistern(w):
    b = Build(w, "cistern")
    r = b.r
    at = (26.6, -80.8)
    g = min(w.ground(28.9, -80.4), w.ground(28.6, -79.0))
    L = Local(turned(at, 3.5, 5.6, 0.12, r, 0.1), g, 41, 0.04)
    b.add(lump(L, marks(0, L.U, 0.9, r), marks(0, L.V, 0.9, r), [0, 0.6, 0.8, 1], -5.2, lambda u, v: 1.35 + 0.3 * np.sin(np.pi * np.clip(u / L.U, 0, 1)), 0.03), dict(side="rubble", top="paving"), "tank")
    t = 0.55
    shape = [(t, -3.2), (L.U - t, -3.2), (L.U - t, 0.1)] + [(L.U / 2 + (L.U / 2 - t) * math.cos(math.pi * k / 7), 0.1 + 0.85 * math.sin(math.pi * k / 7)) for k in range(1, 7)] + [(t, 0.1)]
    b.cut(sweep([shape, shape, shape], lambda k, q: L(np.c_[q[:, 0], q[:, 1], np.full(len(q), (t, L.V / 2, L.V - t)[k])], 0.02)), dict(side="wall_face", top="bed_deep"), "tank")
    landcut(w, lump(L, marks(0.4, L.U - 0.4, 0.7, r), [0.2, L.V / 2, L.V - 0.4], [0, 1], -3.6, lambda u, v: 1.2 + 0.3 * np.sin(np.pi * np.clip(u / L.U, 0, 1))))
    a = L.U - 1.12
    door = [(a - 0.45, 0.2), (a + 0.45, 0.2), (a + 0.45, 0.78), (a + 0.25, 1.0), (a - 0.25, 1.0), (a - 0.45, 0.78)]
    b.cut(sweep([door, door], lambda k, q: L(np.c_[q[:, 0], q[:, 1], np.full(len(q), (-0.6, t + 0.12)[k])])), "opening", "draw hole")
    b.add(blockof(L, a - 0.62, a + 0.62, 0.0, 0.19, -0.1, t + 0.05, r, 0.01), "dressed", "draw hole")
    x, z = L.spot(a, 0)
    w.place("well", "cistern draw hole", (x, g + 0.2, z), L.way(0, -1), (0.9, 0.8))
    rim = max(w.ground(*L.spot(L.U / 2 + p, L.V - 0.7 + q)) for p in (-0.45, 0, 0.45) for q in (-0.45, 0, 0.45)) - g + 0.07
    for u0, u1, v0, v1 in ((-0.42, 0.42, 0.2, 0.43), (-0.42, 0.42, -0.44, -0.2), (-0.43, -0.2, -0.22, 0.22), (0.2, 0.42, -0.22, 0.22)):
        b.add(blockof(L, L.U / 2 + u0, L.U / 2 + u1, 1.2, rim + float(r.uniform(-0.03, 0.03)), L.V - 0.7 + v0, L.V - 0.7 + v1, r, 0.03), "dressed", "inlet rim")
    hole = lump(L, [L.U / 2 - 0.2, L.U / 2 + 0.2], [L.V - 0.9, L.V - 0.5], [0, 1], 0.4, 2.6)
    b.cut(hole, "opening", "inlet")
    landcut(w, hole)
    x, z = L.spot(L.U / 2, L.V - 0.7)
    w.place("drain", "cistern inlet", (x, g + 1.4, z), (0, 0), (0.4, 0.4))
    d = np.array(L.way(0, 1))
    y = w.ground(*(np.array((x, z)) + d * 1.02))
    line = [(1.05, y - 0.6), (1.02, y + 0.06), (0.98, y + 0.2), (0.87, y + 0.29), (0.72, y + 0.3), (0.2, y + 0.27), (0.08, y + 0.22), (0.02, y + 0.1), (0.0, g + 1.05)]
    b.add(pipe((x, z), d, line, 0.07), "lead", "inlet pipe")
    for a, c in ((1, 0.35), (4, 0.25)):
        q, e = np.array(line[a]), np.array(line[a + 1]) - line[a]
        b.add(pipe((x, z), d, [tuple(q + e * c), tuple(q + e * (c + 0.12 / np.hypot(*e)))], 0.1), "lead", "inlet pipe")
    b.add(blockof(L, L.U / 2 - 0.2, L.U / 2 + 0.17, 1.2, y + 0.24 - g, L.V - 0.36, L.V - 0.1, r, 0.03), "dressed", "pipe rest")
    b.done()


def chapelyard(w):
    b = Build(w, "chapel yard")
    r = b.r
    for line in ([(-39.2, -90.2), (-36.0, -90.6), (-31.6, -90.2)], [(-30.2, -90.3), (-27.4, -90.9), (-26.9, -93.6), (-27.4, -96.4)], ):
        dry(w, b, line, lambda s: 0.8 + 0.07 * math.sin(s * 1.3), 0.52, name="wall")
    g = w.ground
    for x, z, t in ((-38.6, -92.4, 0.1), (-36.7, -92.7, -0.06), (-34.2, -92.2, 0.05), (-38.3, -94.1, 0.14), (-35.6, -94.3, 0.0), (-31.4, -94.2, -0.12), (-29.6, -94.6, 0.08)):
        L = Local(turned((x, z), 1.95, 0.8, t, r, 0.05), 0, int(r.integers(1, 99)), 0.02)
        f = lambda u, v: np.array([g(*L.spot(a, c)) for a, c in zip(np.ravel(u), np.ravel(v))]).reshape(np.shape(u))
        if r.random() < 0.5:
            b.add(lump(L, [0, L.U / 2, L.U], [0, L.V / 2, L.V], [0, 1], lambda u, v: f(u, v) - 0.4, lambda u, v: f(u, v) + 0.08 + 0.02 * u, 0.012), "dressed", "slab")
        else:
            b.add(lump(L, marks(0, L.U, 0.5), [0, L.V / 2, L.V], [0, 1], lambda u, v: f(u, v) - 0.4, lambda u, v: f(u, v) + 0.03 + 0.2 * np.sin(np.pi * np.clip(v / L.V, 0, 1)), 0.03), "turf", "grave")
            x0, z0 = L.spot(0.05, L.V / 2)
            y = g(x0, z0)
            b.add(box((x0, z0), 0.12, 0.5, y - 0.4, y + r.uniform(0.45, 0.7), t + r.uniform(-0.1, 0.1)), "dressed", "headstone")
    x, z = -33.0, -93.6
    y = g(x, z)
    b.add(box((x, z), 1.5, 1.45, y - 0.5, y + 0.2, 0.1), "step", "cross")
    b.add(box((x, z), 1.0, 0.95, y, y + 0.42, 0.14), "step", "cross")
    b.add(prism(rect((x, z), 0.36, 0.3, 0.12), y + 0.3, y + 2.05, rect((x + 0.04, z), 0.26, 0.22, 0.12)), "dressed", "cross")
    b.done()


def passlodge(w):
    h = House(w, "pass lodging", against(3, 6, 1.02, 6.45, 4.6, skew=0.1), 2.92, 0.8, "gable", (0.65, 0.65, 0.75, 0.65), door=(3.0, 0), sag=0.08)
    r, b = h.r, h.b
    h.hole("front", 2.9, 1.0, 0.0, 1.95, what="door", name="door", lintel="stone", jambs=True, leaf=(1, 96, True))
    for a in (1.4, 4.5):
        h.hole("front", a, 0.5, 1.15, 0.8, 0.35, name="window", lintel="stone")
    h.chimney("right", h.V / 2, 1.9, 0.55, 1.3, 1.25, stack=0.85)
    h.hole("left", 2.2, 0.45, 2.85, 0.65, 0.3, name="loft window", lintel="stone")
    h.loft(2.28, *h.room, joist=1.1)
    trapdoor(h, (3.6, 2.8, 2.8, -1), 2.28)
    for a in (2.05, 3.9):
        h.truss(a, 0.22, 0.76, low=2.28)
    ladder(h, 3.6, 2.8, 2.8, -1, 2.28)
    h.rafters(0.7)
    h.channel()
    h.cover("slate", gauge=0.33)
    lowwall(h, 0.65, 1.3, 1.0, h.V - 0.9, 0.45, "bench", "timber", 0.01)
    h.room_mark(u=3.5)
    h.done()
    h = frame(w, "wood yard", against(4, 1, 10.0, 15.6, 3.1), 2.1, 0.42, "pent", 0.3, 0.4, door=(3, 0), open_sides=("front",), rear=(0.65, 0.6), sag=0.08)
    h.posts("front", [0.22, 2.7, h.U - 0.22], 0.2, 0.22, brace=0.6)
    h.posts("back", [0.25, 2.7, h.U - 0.25], 0.17, 0.78, foot=False, brace=0, top=float(h.under(0, h.V - 0.78)) - 0.12)
    for side in ("left", "right"):
        boards(h, side, 0.1, h.V - 0.3, 0.25, lambda u, v: float(h.under(u, v)) + 0.03, 0.14)
    h.rafters(0.62, 0.3)
    h.cover("board", over=0.36)
    h.done()


SINK = []


LANES = [
    ("west road", [(-29.63, -9.58), (-29.75, -11.5), (-29.7, -14.2), (-29.2, -17.0)], 1.7, True),
    ("crown road", [(0.64, -9.12), (0.4, -11), (-0.3, -15), (0, -21)], 3.1, True),
    ("east road", [(30, -5.45), (30.05, -8.6), (29.5, -11.6), (28.6, -14.0)], 1.7, True),
    ("cross road west", [(-30.4, -15.6), (-26.6, -15.3), (-20.5, -16.0), (-10, -15.6), (-2, -15.2)], 1.35, True),
    ("cross road east", [(2, -15.2), (10, -15.4), (18, -15.7), (23, -15.4), (26.6, -13.7)], 1.7, True),
    ("horse yard", [(-40.5, -12.9), (-40.6, -16.5), (-39.9, -19.6), (-37.4, -20.3), (-34.8, -20.1)], 0.95, False),
    ("ostler's alley", [(-41.0, -28.3), (-40.95, -25.0), (-40.4, -21.6), (-39.9, -19.6)], 0.6, False),
    ("terrace road west", [(-28.35, -45.08), (-28.6, -48), (-29.5, -56), (-29.6, -70), (-29.65, -78.8)], 1.75, True),
    ("terrace road east", [(27.65, -45.88), (28.4, -49.5), (30.6, -57), (32, -70), (31.6, -79)], 1.9, True),
    ("front road", [(-27, -47.6), (-14, -48.2), (0, -47.8), (14, -47.4), (27, -48)], 1.8, True),
    ("north path west", [(-29.3, -87.6), (-26.6, -90.4), (-24.0, -91.7), (-19.4, -91.2), (-10, -90.9), (-4, -91.2), (4, -91.4)], 1.35, False),
    ("north path east", [(31, -88.6), (26, -91.4), (21, -91.0), (15, -90.5), (4, -91.4)], 1.5, True),
    ("pass road", [(8.0, -94.1), (7.5, -92.6), (4.5, -91)], 2.3, True),
    ("water path", [(48.5, -32.2), (46.6, -32.5), (44.4, -33.4), (41.4, -34.2), (38, -34.4), (34.9, -31.6), (33.9, -26), (33.5, -21), (32, -15.4)], 1.05, False),
    ("postern path", [(-48.9, -31.1), (-47.4, -29.0), (-43, -28.4), (-38.4, -29.6), (-35.6, -29.4), (-33.2, -28.6), (-31.4, -25), (-30.6, -18)], 0.95, False),
]


MOVED = plan.GATES[7]["at"][1] > -38
if MOVED:
    LANES.append(("lane foot", [(28.6, -14.0), (29.3, -16.2), (29.6, -18.3)], 1.6, True))


def head(w, b, gate, back):
    q = plan.GATES[gate]
    if gate == 7 and MOVED:
        q = dict(name="East ramp", wall=6, leg=6, at=(28, -41.9), sill=17.0)
    out = np.array(legs(q["wall"])[q["leg"]].out, float)
    at, right, sill = np.array(q["at"], float), np.array([out[1], -out[0]]), q["sill"]
    seed = 40 + gate

    def put(p, wear=0.0):
        p = np.asarray(p, float).reshape(-1, 3)
        x, z = at[0] + right[0] * p[:, 0] + out[0] * p[:, 2], at[1] + right[1] * p[:, 0] + out[1] * p[:, 2]
        return np.c_[x, p[:, 1], z]

    def top(s, d):
        x = put(np.c_[np.ravel(s), np.zeros(np.size(s)), np.ravel(d)])
        rough = noise(x, 0.7, seed).reshape(np.shape(s))
        rut = np.exp(-((np.abs(s) - 0.68) / 0.15) ** 2)
        d = np.asarray(d)
        return sill + (0.02 * rough - 0.03 * rut) * np.clip((-1.5 - d) / 0.9, 0, 1) - 0.1 * (d > -1.495) - 0.34 * (d < -back - 0.1) - 0.34 * (np.abs(s) > 2.95)
    across_ = [-3.3, -2.9, -2.1, -1.4, -0.95, -0.68, -0.4, 0.0, 0.4, 0.68, 0.95, 1.4, 2.1, 2.9, 3.3]
    b.add(lump(put, across_, [-back - 0.55] + list(np.linspace(-back, -1.5, 5)) + [-1.49, -1.2], [0, 1], sill - 1.0, top), "paving", f"{q['name']} head")


def gateyards(w):
    b = Build(w, "gate yards")
    screen(w, b, (-27.35, -13.45), (-20.9, -13.25), 3.0, (1.25, 3.05, 4.95), "west screen")
    screen(w, b, (27.85, -9.25), (25.2, -9.35), 3.0, (1.35,), "east screen", clear=0.4)
    podium(w, b, (-3.75, -53.4), 0.0, "muster step")
    podium(w, b, (-17.2, -87.6), math.pi, "north muster step")
    b.done()


def ground(w):
    b = Build(w, "paving")
    head(w, b, 6, 3.55)
    head(w, b, 7, 4.05)
    for name, points, half, ruts in LANES:
        road(w, b, points, half, ruts=ruts, name=name)
    y = w.ground(39.4, -4.0) - 0.42
    spot = outlet(w, b, 0, 8, 2.75, y - 0.1, name="south-east outlet")
    line = [(-23.6, -16.4), (-20, -17.6), (-9, -17.9), (0, -17.8), (9, -17.8), (19, -17.2), (24.4, -14.8), (31, -12.0), (33.4, -10.2), (36.2, -9.7), (37.9, -8.4), (38.2, -5.6), (37.9, -3.0), tuple(spot)]
    drain(w, b, line, 0.34, 0.17, 1.8, "main drain")
    b.done()
    b = Build(w, "drains upper")
    y = w.ground(-47.6, -69.0) - 0.45
    spot = outlet(w, b, 2, 3, 3.2, y - 0.1, name="terrace west outlet")
    drain(w, b, [(-43.4, -55.0), (-42.6, -58.5), (-42.3, -65.6), (-43.2, -68.1), (-45.6, -68.6), tuple(spot)], 0.3, 0.17, 1.7, "west terrace drain")
    y = w.ground(51.6, -66.6) - 0.45
    spot = outlet(w, b, 4, 3, 2.1, y - 0.1, name="terrace east outlet", inner=2.0)
    drain(w, b, [(39.3, -50.2), (39.2, -56.4), (45.4, -58.55), (48.9, -61.6), (50.2, -65.0), tuple(spot)], 0.3, 0.17, 1.7, "east terrace drain")
    y = w.ground(46.4, -93.6) - 0.45
    spot = outlet(w, b, 4, 0, 3.7, y - 0.1, name="north outlet", inner=3.2)
    drain(w, b, [(5.97, -94.02), (8.3, -92.6), (11.5, -91.3), (20, -91.0), (25.4, -91.6), (31.4, -92.0), (34.9, -91.1), (41.6, -91.4), (43.4, -92.9), tuple(spot)], 0.3, 0.17, 1.7, "north drain")
    b.done()
    strewn(w, w.rng("loose stones"))


TOWN = [
    ("ostler's house", (-37.2, -26.05), 4.7, 5.5, -1.571, dict(eave=2.85, loft=2.25, trap=1, climb=(3.8, 4.25, 3.45), slope=0.96, roof="gable", cover="slate", age=0.7, doors=[("back", 2.6, 1.0, 1.95, "flat"), ("front", 1.6, 0.9, 1.9, "flat")], wins=[("right", 2.75, 0.45, 2.9, 0.7), ("front", 3.3, 0.6, 1.05, 0.7), ("back", 1.1, 0.5, 1.1, 0.7), ("left", 4.4, 0.45, 1.2, 0.6)], hearth=("left", 2.4, 1.7), stack=2.3, sheds=[("right", 1.0, 5.0, 1.8, 1.88, "board")], old=[("blocked", "back", 4.0, 0.8, 1.8)], truss=(2.5,))),
    ("long stable", (-44.5, -21.1), 7.0, 5.4, 1.571, dict(eave=3.2, trap=1, climb=(5.85, 1.52, 1.52, -1), slope=1.15, roof="gable", cover="thatch", walls="board", age=0.6, floor="paving", doors=[("front", 3.2, 1.7, 2.2, "flat")], truss=(2.4, 4.75), fit=[("manger", 0.5, 6.5, 4.3, 4.85, 1.0, "timber")], loft=2.55, lights=[("right", 2.7, 0.6, 3.2, 0.8)])),
    ("harness house", (-36.9, -15.0), 4.6, 4.8, 0.0, dict(eave=4.3, slope=0.95, roof="cross", cover="slate", gauge=0.31, age=0.1, loft=2.35, doors=[("front", 1.4, 1.1, 2.0, "seg")], climb=(3.38, 2.2, 2.2, -1), wins=[("front", 3.4, 0.5, 1.1, 0.8), ("right", 2.6, 0.5, 3.1, 0.8), ("left", 2.2, 0.45, 1.2, 0.7), ("left", 3.2, 0.5, 3.1, 0.75)], hoist=("front", 2.3, 2.75, 1.0, 1.5), jambs=True, up=[("back", 2.95, 0.9, 2.45, 1.5)], fit=[("bench", 0.7, 2.6, 3.65, 4.2, 0.82, "timber")])),
    ("old hall", (-13.4, -21.7), 10.4, 5.3, 0.06, dict(eave=2.4, slope=1.15, roof="hip", cover="thatch", thick=0.95, age=1.0, rise=0.1, floor="mud", doors=[("front", 5.6, 1.15, 1.85, "flat"), ("back", 5.3, 1.0, 1.85, "flat")], wins=[("front", 2.3, 0.45, 0.85, 0.5), ("back", 8.0, 0.4, 0.9, 0.45)], more="hall", fit=[("bench", 1.1, 4.4, 3.75, 4.3, 0.42, "timber")])),
    ("saddler", (-17.0, -27.55), 4.6, 4.0, 3.22, dict(eave=2.45, slope=0.92, roof="cross", cover="slate", gauge=0.37, age=0.5, doors=[("front", 3.3, 0.95, 1.95, "flat")], wins=[("front", 1.4, 1.2, 0.95, 0.85), ("left", 3.35, 0.45, 1.2, 0.7)], hearth=("right", 2.1, 1.5), stack=2.0, sheds=[("left", 0.3, 2.7, 1.5, 1.6, "board")])),
    ("weaver", (-10.45, -28.8), 5.2, 4.4, 1.55, dict(eave=4.45, slope=0.95, roof="gable", cover="shingle", walls="daub", age=0.4, loft=2.3, climb=(4.22, 3.3, 3.3, -1), doors=[("front", 1.0, 0.95, 1.95, "flat")], wins=[("front", 3.0, 1.3, 0.95, 0.9), ("front", 1.5, 0.9, 3.0, 0.9), ("front", 3.9, 0.9, 3.0, 0.9), ("back", 2.6, 0.7, 3.05, 0.8), ("left", 2.2, 0.5, 1.1, 0.7)], hearth=("right", 2.2, 1.6))),
    ("wash house", (-6.2, -35.8), 5.0, 3.9, -0.04, dict(eave=2.3, slope=0.6, roof="pent", cover="board", age=0.6, floor="paving", doors=[("front", 3.4, 1.3, 2.0, "flat")], wins=[("front", 1.5, 0.7, 1.2, 0.6), ("right", 2.0, 0.5, 1.4, 0.6)], hearth=("left", 2.1, 1.9), fit=[("gully", "front", 0.75, 2.2, 0, 0, ""), ("trough", 1.9, 4.2, 2.5, 3.25, 0.7, "dressed")])),
    ("dyer", (11.6, -21.6), 6.6, 5.0, 0.03, dict(eave=2.65, slope=0.9, roof="gable", cover="slate", gauge=0.35, age=0.45, floor="paving", doors=[("front", 1.9, 1.5, 2.05, "seg"), ("back", 5.4, 0.9, 1.9, "flat")], wins=[("front", 4.4, 0.7, 1.1, 0.8), ("back", 3.4, 0.55, 1.2, 0.8)], old=[("blocked", "front", 5.6, 0.85, 1.9), ("foot", "right", -0.5, 1.2, 0.35, -0.06)], hearth=("right", 2.5, 2.1), sheds=[("left", 0.6, 4.2, 1.6, 1.6, "board")], fit=[("gully", "front", 5.9, 3.4, 0, 0, "")], truss=(3.0,), jambs=True)),
    ("chandler", (17.6, -21.45), 5.6, 4.7, 0.03, dict(eave=2.5, slope=0.98, roof="gable", cover="slate", gauge=0.32, age=0.55, bare=dict(front=0.42), doors=[("front", 4.0, 1.0, 1.95, "flat")], wins=[("front", 1.7, 0.9, 1.0, 0.8), ("back", 1.8, 0.5, 1.2, 0.7)], hearth=("right", 2.4, 1.7), truss=(1.9, 3.8))),
    ("cordwainer", (10.6, -28.9), 4.8, 4.2, -1.52, dict(sag=0.122, eave=2.4, slope=1.08, roof="cross", cover="shingle", walls="daub", age=0.75, rise=0.2, doors=[("front", 3.7, 0.9, 1.9, "flat")], wins=[("front", 1.7, 1.4, 1.2, 0.8), ("left", 2.1, 0.55, 1.42, 0.6)], hearth=("right", 2.1, 1.5))),
    ("burnt house", (18.3, -28.1), 5.4, 4.6, 0.08, dict(eave=2.6, slope=0.95, roof="gable", cover=None, age=0.8, floor="soil", doors=[("front", 1.7, 1.0, 2.0, "flat")], wins=[("front", 3.7, 0.6, 1.1, 0.75), ("left", 2.2, 0.5, 1.32, 0.65)], hearth=("right", 2.3, 1.8), more="ruin")),
    ("arrow store", (13.0, -9.2), 4.4, 4.8, -1.571, dict(eave=2.9, slope=0.85, roof="gable", cover="slate", gauge=0.38, age=0.3, thick=0.7, floor="paving", doors=[("front", 2.2, 1.3, 2.05, "arch")], wins=[("left", 2.4, 0.22, 1.3, 0.8), ("right", 2.4, 0.22, 1.3, 0.8)], truss=(2.2,), jambs=True)),
    ("butcher", (37.3, -12.9), 4.4, 5.0, -1.65, dict(eave=2.35, slope=0.88, roof="cross", cover="shingle", age=0.6, floor="paving", doors=[("front", 2.9, 1.4, 2.0, "flat")], wins=[("front", 1.0, 0.7, 1.1, 0.7), ("right", 3.4, 0.5, 1.2, 0.6)], fit=[("gully", "right", 1.6, 2.6, 0, 0, "")], truss=(2.5,), old=[("blocked", "left", 1.3, 0.9, 1.85)], hearth=("left", 3.2, 1.7))),
    ("cow house", (38.6, -19.2), 8.6, 5.2, 0.04, dict(sag=0.108, eave=2.9, loft=2.25, trap=1, climb=(7.5, 1.72, 1.72, -1), lights=[("left", 2.6, 0.6, 2.95, 0.75), ("right", 2.6, 0.6, 2.95, 0.75)], slope=0.9, roof="gable", cover="shingle", gauge=0.25, walls="board", age=0.7, floor="paving", doors=[("left", 2.3, 1.6, 2.05, "flat")], truss=(2.9, 5.8), fit=[("manger", 1.0, 8.1, 4.1, 4.65, 0.62, "timber")])),
    ("oat store", (38.9, -25.3), 4.4, 5.4, -1.571, dict(eave=3.4, slope=0.92, roof="cross", cover="slate", gauge=0.4, age=0.4, thick=0.65, loft=2.3, climb=(3.06, 2.75, 2.75, -1), doors=[("front", 1.4, 1.1, 1.95, "flat")], wins=[("left", 2.7, 0.24, 1.2, 0.6), ("right", 2.7, 0.3, 2.8, 0.5)], old=[("blocked", "left", 4.0, 0.9, 1.9), ("foot", "front", -1.4, 3.0, 0.45, 0.05)], hoist=("front", 2.6, 2.6, 0.95, 1.35))),
    ("herdsman's cot", (38.7, -30.55), 4.4, 2.9, 3.2, dict(eave=2.1, slope=1.15, roof="hip", cover="thatch", thick=0.72, age=0.95, doors=[("front", 2.75, 0.85, 1.7, "flat")], wins=[("front", 1.4, 0.4, 0.95, 0.45)], hearth=("left", 1.45, 1.2))),
    ("smokehouse", (41.35, -13.55), 3.0, 3.0, 1.52, dict(eave=3.3, slope=1.15, roof="cross", cover="slate", gauge=0.34, thick=0.5, age=0.6, doors=[("front", 1.5, 0.8, 1.8, "flat")], more="smoke")),
    ("tally house", (0.3, -30.4), 6.6, 4.4, 0.03, dict(eave=2.75, slope=0.78, roof="hip", cover="slate", age=0.35, rise=0.16, walls="board", open=("front", "left"), floor="paving", posts=(0.25, 2.3, 4.35, 6.35), doors=[])),
    ("mill", (0, 0), 5.2, 4.2, 0, dict(wall=(6, 0, 14.4, 19.62, 4.2, 1), eave=2.3, slope=0.6, roof="gable", cover="slate", gauge=0.36, age=0.5, thick=0.62, doors=[("front", 1.45, 1.3, 2.03, "seg")], wins=[("front", 3.8, 0.6, 1.1, 0.75), ("left", 1.7, 0.45, 1.2, 0.7)], more="mill")),
    ("fuel store", (-46.6, -48.1), 4.3, 2.9, 1.571, dict(eave=2.05, slope=0.52, roof="pent", cover="board", walls="board", age=0.7, open=("front",), posts=(0.25, 2.15, 4.05))),
    ("muleteers' shed", (0, 0), 4.6, 3.3, 0, dict(wall=(9, 1, 19.85, 24.45, 3.5, 1), eave=2.05, slope=0.84, roof="gable", cover="slate", gauge=0.4, age=0.9, thick=0.62, doors=[("front", 3.1, 1.2, 1.85, "flat")], wins=[("front", 1.2, 0.4, 1.1, 0.5)], hearth=("right", 1.65, 1.2))),
    ("larder", (-46.05, -51.85), 3.6, 3.3, 1.571, dict(eave=2.15, slope=0.95, roof="gable", cover="slate", gauge=0.42, thick=0.75, age=0.5, flush=True, floor="paving", doors=[("front", 1.7, 0.9, 1.85, "flat")], wins=[("front", 0.75, 0.2, 1.35, 0.5), ("right", 1.6, 0.2, 1.3, 0.5)])),
    ("guest house", (-38.2, -61.5), 8.4, 5.6, 1.54, dict(eave=4.75, slope=0.98, roof="gable", cover="slate", gauge=0.33, age=0.3, loft=2.55, attic=(4.68, 6.4, 4.35, 3.55), flight=((5.25, 4.55), (1.95, 4.55), 0.8), doors=[("front", 3.0, 1.15, 2.05, "arch"), ("back", 6.6, 0.95, 1.95, "flat")], wins=[("left", 2.9, 0.45, 5.0, 0.7), ("front", 1.3, 0.55, 1.1, 0.95), ("front", 5.2, 0.55, 1.1, 0.95), ("front", 1.6, 0.6, 3.2, 1.05), ("front", 4.4, 0.6, 3.2, 1.05), ("front", 6.9, 0.6, 3.2, 1.05), ("back", 3.4, 0.5, 3.3, 0.85), ("left", 2.4, 0.55, 3.3, 0.95)], hearth=("right", 2.8, 2.0), sheds=[("left", 0.5, 4.2, 1.6, 2.25, "board")], old=[("joint", "front", 5.75, 8.46, 0.07, 4.5), ("joint", "back", 0.0, 2.1, 0.07, 3.4)], truss=(2.8, 5.6), jambs=True)),
    ("infirmary", (0, 0), 7.6, 5.0, 0, dict(wall=(2, 4, 0.1, 6.5, 5.0), eave=3.1, loft=2.42, trap=1, climb=(4.9, 3.6, 2.8), slope=0.82, roof="gable", cover="slate", gauge=0.35, age=0.4, thick=0.62, doors=[("front", 2.2, 1.1, 2.0, "seg")], wins=[("right", 2.3, 0.5, 2.95, 0.75), ("front", 0.95, 0.5, 1.1, 0.9), ("front", 4.0, 0.5, 1.1, 0.9), ("front", 5.3, 0.5, 1.1, 0.9)], hearth=("left", 2.6, 1.7), truss=(3.6,), jambs=True)),
    ("flour store", (-37.75, -67.9), 5.0, 4.4, 1.54, dict(eave=2.25, slope=1.05, roof="gable", cover="shingle", gauge=0.24, walls="daub", age=0.8, flush=True, doors=[("front", 2.4, 1.1, 1.9, "flat")], wins=[("front", 4.0, 0.45, 1.3, 0.4), ("back", 2.1, 0.45, 1.3, 0.4)])),
    ("poultry house", (-37.35, -72.0), 3.8, 2.9, 1.54, dict(eave=1.8, slope=0.85, roof="gable", cover="shingle", walls="board", age=0.6, flush=True, doors=[("front", 2.4, 0.8, 1.7, "flat")], lights=[("front", 1.0, 0.4, 1.25, 0.4)])),
    ("candle house", (0, 0), 5.4, 4.7, 0, dict(wall=(8, 0, 4.8, 10.0, 3.4, 1, 0.1), eave=2.3, slope=0.61, roof="gable", cover="slate", gauge=0.33, age=0.7, rise=-0.35, doors=[("front", 1.3, 0.95, 1.95, "flat")], wins=[("front", 3.6, 1.0, 1.0, 0.85), ("left", 1.5, 0.55, 1.62, 0.52)], hearth=("right", 1.7, 1.4))),
    ("clerk's house", (36.2, -52.6), 5.4, 4.6, -1.6, dict(eave=3.1, loft=2.3, trap=1, climb=(1.0, 3.05, 3.05, 1), slope=1.0, roof="hip", cover="slate", walls="daub", age=0.35, doors=[("front", 1.3, 0.95, 1.95, "flat")], wins=[("front", 3.3, 0.8, 2.46, 0.36), ("front", 3.4, 1.3, 0.95, 0.9), ("left", 2.3, 0.6, 1.1, 0.8)], hearth=("right", 2.4, 1.6))),
    ("constable's house", (40.6, -62.4), 8.6, 6.0, 0.02, dict(eave=4.95, slope=1.05, roof="gable", cover="slate", gauge=0.3, age=0.02, loft=2.7, attic=(4.86, 6.65, 4.55, 3.75), flight=((5.75, 4.85), (2.7, 4.85), 0.8), thick=0.72, floor="paving", doors=[("front", 4.1, 1.25, 2.1, "arch"), ("back", 6.4, 0.95, 1.95, "flat")], wins=[("right", 1.6, 0.4, 5.15, 0.6), ("left", 1.6, 0.4, 5.15, 0.6), ("front", 1.8, 0.7, 1.05, 1.1), ("front", 6.6, 0.7, 1.05, 1.1), ("front", 1.8, 0.75, 3.35, 1.15), ("front", 4.1, 0.6, 3.35, 1.15), ("front", 6.6, 0.75, 3.35, 1.15), ("back", 2.6, 0.55, 1.2, 0.9), ("back", 4.6, 0.55, 3.4, 0.95)], hearth=("left", 3.0, 2.1), hearth2=("right", 3.0, 1.9), truss=(2.9, 5.7), jambs=True)),
    ("cloth store", (38.25, -72.0), 7.9, 4.8, -1.585, dict(eave=2.95, slope=0.9, roof="gable", cover="shingle", gauge=0.24, age=0.45, old=[("joint", "front", 5.0, 7.96, 0.08, 2.75), ("joint", "back", 5.2, 7.96, 0.08, 2.75)], thick=0.62, doors=[("front", 3.8, 1.4, 2.1, "seg")], wins=[("front", 1.3, 0.3, 1.4, 0.7), ("front", 6.25, 0.3, 1.4, 0.7), ("right", 2.4, 0.5, 1.8, 0.7)], truss=(2.6, 5.2))),
    ("plumber's shop", (45.3, -73.3), 4.6, 3.9, -1.571, dict(eave=2.3, slope=0.62, roof="pent", cover="board", age=0.6, floor="mud", doors=[("front", 3.0, 1.5, 2.0, "flat")], wins=[("front", 1.1, 0.8, 1.0, 0.7)], hearth=("left", 2.4, 1.6))),
    ("cider house", (37.55, -78.5), 5.4, 4.5, -1.6, dict(eave=2.55, slope=0.9, roof="gable", cover="slate", gauge=0.38, age=0.7, floor="paving", doors=[("front", 2.0, 1.5, 2.0, "flat")], wins=[("front", 4.1, 0.6, 1.1, 0.6), ("back", 2.7, 0.5, 1.2, 0.6)], truss=(2.7,), more="press")),
    ("masons' lodge", (0, 0), 6.4, 4.2, 0, dict(wall=(10, 0, 12.3, 16.35, 4.3, 1, 0.05), eave=2.69, slope=0.725, roof="pent", cover="board", walls="board", age=0.3, open=("front",), rear=0.8, loft=2.25, loftv=(2.05, 3.45), trap="edge", climb=(2.6, 1.28, 2.0), posts=(0.25, 2.0, 3.8), plate=0.16)),
    ("joiner's shed", (-44.5, -16.1), 3.7, 3.1, 0.0, dict(eave=2.24, slope=0.38, roof="pent", cover="board", walls="board", age=0.6, open=("front",), posts=(0.25, 1.85, 3.45), fit=[("bench", 0.6, 3.1, 1.95, 2.5, 0.84, "timber")])),
    ("cooper", (7.2, -10.0), 4.4, 3.8, -1.53, dict(eave=2.4, slope=0.88, roof="gable", cover="slate", gauge=0.36, age=0.55, floor="mud", doors=[("front", 1.5, 1.45, 2.0, "flat")], wins=[("front", 3.4, 1.0, 1.0, 0.9), ("back", 2.2, 0.6, 1.2, 0.7)], hearth=("right", 2.2, 1.5))),
    ("apple store", (0, 0), 4.6, 3.6, 0, dict(sag=0.113, wall=(10, 0, 7.2, 11.8, 3.6, 1), eave=2.05, slope=0.74, roof="pent", cover="shingle", age=0.65, rear=0.9, doors=[("front", 2.6, 1.5, 1.95, "flat")], wins=[("front", 0.9, 0.4, 1.2, 0.5)])),
    ("priest's house", (0, 0), 4.3, 3.5, 0, dict(wall=(3, 1, 12.0, 16.3, 3.6, -1, 0.2), eave=2.85, loft=2.2, trap=1, climb=(3.05, 1.8, 1.8, -1), slope=0.84, roof="gable", cover="slate", gauge=0.3, age=0.55, doors=[("front", 1.2, 0.9, 1.9, "arch")], wins=[("right", 1.7, 0.4, 2.8, 0.55), ("front", 3.0, 0.6, 1.0, 0.8)], hearth=("left", 1.8, 1.3), jambs=True)),
    ("pass stables", (0, 0), 5.2, 5.4, 0, dict(sag=0.113, wall=(3, 3, -0.2, 4.73, 5.4, -1, 0.0), party="right", eave=2.45, slope=0.6, roof="gable", cover="shingle", gauge=0.22, walls="board", age=0.65, floor="paving", doors=[("front", 2.55, 1.7, 2.2, "flat")], truss=(2.3,), lights=[("front", 0.9, 0.5, 1.3, 0.5)], fit=[("manger", 0.45, 3.9, 3.95, 4.5, 0.98, "timber")])),
    ("postern guard", (-0.97, -87.35), 5.2, 2.9, 3.142, dict(party="right", eave=2.1, slope=0.76, roof="pent", cover="slate", gauge=0.36, age=0.4, flush=True, doors=[("front", 3.4, 0.9, 1.9, "flat")], wins=[("front", 1.6, 0.45, 1.1, 0.7)], hearth=("left", 1.5, 1.2))),
    ("hay cote", (26.0, -87.6), 5.2, 3.9, 3.2, dict(eave=2.4, slope=0.95, roof="gable", cover="shingle", gauge=0.24, walls="board", age=0.75, doors=[("front", 2.6, 1.8, 2.15, "flat")], truss=(1.75, 3.5))),
    ("salt house", (37.3, -87.5), 3.9, 3.5, -1.6, dict(eave=2.3, slope=0.95, roof="hip", cover="slate", thick=0.7, age=0.5, floor="paving", doors=[("front", 1.9, 0.9, 1.85, "flat")], wins=[("left", 1.7, 0.25, 1.4, 0.45)])),
    ("porter's lodge", (12.0, -53.6), 5.6, 3.6, 0.0, dict(wall=(7, 2, 4.2, 9.8, 3.3, 1, 0.1), eave=2.3, slope=0.66, roof="gable", cover="slate", gauge=0.3, age=0.3, rise=0.47, flush=True, doors=[("front", 1.4, 1.0, 1.95, "seg")], wins=[("front", 3.3, 0.7, 1.48, 0.52), ("left", 1.5, 0.4, 1.68, 0.5)], hearth=("right", 1.9, 1.5), jambs=True)),
]


GROUPS = (
    (("butcher", "cow house", "oat store", "smokehouse", "herdsman's cot"), (38.6, -20.0), -0.13),
    (("old hall", "saddler", "weaver"), (-13.4, -24.0), -0.11),
    (("dyer", "chandler", "cordwainer", "burnt house"), (14.5, -24.5), 0.08),
    (("guest house", "flour store", "poultry house"), (-38.2, -64.0), -0.09),
    (("cider house", "cloth store"), (38.0, -75.0), 0.07),
)


def swung(row):
    for names, at, turn in GROUPS:
        if row[0] in names:
            c, q = math.cos(turn), math.sin(turn)
            x, z = row[1][0] - at[0], row[1][1] - at[1]
            return (row[0], (at[0] + x * c + z * q, at[1] - x * q + z * c), row[2], row[3], row[4] + turn, row[5])
    return row


TOWN = [swung(row) for row in TOWN]


def deeper(q):
    a = q.get("wall", ())
    return 0.0 if len(a) < 7 else max(0.0, 0.4 - a[6])


def townquad(row, r=None):
    name, at, U, V, turn, q = row
    if "wall" in q:
        a = q["wall"]
        return against(*a[:5], skew=0.0 if r is None else float(r.uniform(-0.14, 0.14)), side=a[5] if len(a) > 5 else -1, bite=0.4)
    return turned(at, U, V, turn, r, 0.0 if r is None else 0.03 + 0.12 * q.get("age", 0.5))


def timbers(h, sides, marks_, low=0.4):
    r = h.r
    for side in sides:
        long = h.U if side in ("front", "back") else h.V
        gable = (h.roof == "gable" and side in ("left", "right")) or (h.roof == "cross" and side in ("front", "back"))
        top = h.eave - 0.12

        def spot(a, y, deep=0.16):
            m = min(max(a, 0.1), long - 0.1)
            u, v = h.side(side, a, h.face(side, m, min(y, float(h.under(*h.side(side, m, 0.0))) - 0.1)) + deep / 2 - float(r.uniform(0.01, 0.024)))
            return float(u), y, float(v)
        across = (1, 0, 0) if side in ("left", "right") else (0, 0, 1)
        for a, b in ((low + 0.06, None), (top, None)) + (((h.eave * 0.52, None),) if h.eave > 3.2 else ()):
            e = r.uniform(-0.025, 0.025, 2)
            h.b.add(beam(h.at, spot(-0.02, a + e[0]), spot(long + 0.02, a + e[1]), 0.16, 0.19 * r.uniform(0.86, 1.12), r), "timber", "frame")
        ends = [0.08, long - 0.08] + [a for a in marks_.get(side, ()) if 0.3 < a < long - 0.3]
        for a in ends:
            e = a if a in ends[:2] else a + float(r.uniform(-0.05, 0.05))
            h.b.add(beam(h.at, spot(a, low), spot(e, top + (float(h.under(*h.side(side, e, 0.0))) - h.eave if gable else 0)), 0.16 * r.uniform(0.84, 1.16), 0.16, r, up=across), "timber", "frame")
        for e, d in ((0.12, 0.95), (long - 0.12, -0.95)):
            d, y = d * float(r.uniform(0.8, 1.15)), 1.05 * float(r.uniform(0.85, 1.15))
            h.b.add(beam(h.at, spot(e, top - y, 0.13), spot(e + d, top - 0.05, 0.13), 0.12 * r.uniform(0.85, 1.15), 0.13, r, up=across), "timber", "frame")


def inside(q, x, z):
    odd = False
    for (ax, az), (bx, bz) in zip(q, q[1:] + q[:1]):
        if (az > z) != (bz > z) and x < (bx - ax) * (z - az) / (bz - az) + ax:
            odd = not odd
    return odd


def crowd(w):
    if not hasattr(w, "ward_feet"):
        w.ward_feet = [(row[0], [tuple(map(float, p)) for p in townquad(row, w.rng(row[0] + " plan"))]) for row in TOWN]
    names = {n for n, _ in w.ward_feet}
    return w.ward_feet + [q for q in FEET if q[0] not in names]


def pentice(w, h, side, a0, a1, depth, eave, cover, k):
    q = [h.at.spot(*map(float, h.side(side, a, n))) for a, n in ((a0, -depth), (a1, -depth), (a1, 0.2), (a0, 0.2))]
    out = h.at.spot(*map(float, h.side(side, (a0 + a1) / 2, -depth - 0.5)))
    top = h.floor + h.eave - (0.5 if side in ("front", "back") or h.roof == "hip" else 0.1)
    floor = min(w.ground(*out) + 0.05, top - 1.95 - 0.36 * depth)
    room = top - floor
    slope = 0.4 if room > 1.95 + 0.4 * depth else 0.36
    c = House(w, f"{h.name} shed {k}" if k else f"{h.name} shed", q, min(eave, room - slope * depth), slope, "pent", (0.34, 0.34, 0.36, 0.34), ((a1 - a0) / 2, 0), floor, 0.05, 0.05, None, 0.03, "rubble", (0, 0), "mud")
    others = [e for n, e in crowd(w) if n not in (h.name, c.name)]
    best = None
    for at_, span in (("front", c.U), ("left", c.V - 0.36), ("right", c.V - 0.36)):
        n = 0
        for o in (0.25, 0.5, 0.75, 1.0, 1.25):
            for e in (-0.35, 0, 0.35):
                u, v = c.side(at_, span / 2 + e, -o)
                x, z = c.at.spot(float(u), float(v))
                n += any(inside(p, x, z) for p in others) or w.ground(x, z) - c.floor > 0.45
        if best is None or n < best[0]:
            best = (n, at_, span)
    _, at_, span = best
    if at_ == "front" and c.eave < 1.9:
        c.b.cut(lump(c.at, [0.36, c.U - 0.36], [-0.6, 0.55], [0, 1], 0.03, c.eave - 0.1), "mud", "wall")
        c.b.add(beam(c.at, (0.06, c.eave - 0.11, 0.17), (c.U - 0.06, c.eave - 0.11, 0.17), 0.2, 0.2, c.r), "timber", "wall plate")
        c.b.add(beam(c.at, (c.U * 0.52, -0.25, 0.17), (c.U * 0.51, c.eave - 0.1, 0.17), 0.16, 0.16, c.r, up=(1, 0, 0), parts=1), "timber", "post")
    else:
        c.hole(at_, span / 2 if at_ != "front" else span * float(c.r.uniform(0.4, 0.6)), 0.95 if at_ == "front" and span > 2.4 else 0.78, 0.0, c.eave - 0.12 if at_ == "front" else c.eave + 0.1, what="door", name="door", lintel="timber")
    c.cover(cover, over=0.24, gauge=0.3)
    c.done()


def hoist(h, side, a, y, wide, tall):
    h.hole(side, a, wide, y, tall, what="door", name="hoist door", lintel="timber", leaf=(1, 95, True))
    b, r = h.b, h.r
    at = lambda e, up, n: (float(h.side(side, a + e, n)[0]), up, float(h.side(side, a + e, n)[1]))
    top = y + tall + 0.42
    b.add(beam(h.at, at(0.03, top + 0.03, 1.3), at(-0.02, top - 0.03, -1.02), 0.17, 0.23, r, parts=2, taper=0.22), "timber", "hoist")
    b.add(beam(h.at, at(0, top - 0.62, 0.1), at(0, top - 0.06, -0.62), 0.12, 0.13, r, parts=1), "timber", "hoist")
    for e in (-0.11, 0.11):
        b.add(beam(h.at, at(e, top + 0.02, -0.84), at(e, top - 0.36, -0.84), 0.065, 0.12, None, up=(1, 0, 0) if side in ("left", "right") else (0, 0, 1), parts=1), "timber", "hoist")
    c = np.array(at(0, top - 0.26, -0.84))
    axis = np.array(at(1, 0, 0)) - np.array(at(0, 0, 0))
    axis /= np.linalg.norm(axis)
    way = np.cross(axis, (0, 1, 0))
    ring = lambda e: h.at([c + axis * e + way * 0.13 * math.cos(k * math.pi / 5) + np.array([0, 0.13 * math.sin(k * math.pi / 5), 0]) for k in range(10)])
    b.add(hull(np.r_[ring(-0.08), ring(0.08)]), "timber", "hoist")
    u0, v0 = h.side(side, a - wide / 2 - 0.34, 0.12)
    u1, v1 = h.side(side, a + wide / 2 + 0.34, -0.72)
    pts = []
    for e in (-1, 1):
        for n, lift in ((0.16, 0.62), (-0.74, 0.3)):
            for t in (0.0, 0.09):
                pts.append(at(e * (wide / 2 + 0.3), top + lift + t, n))
    b.add(hull(h.at(pts)), dict(side="timber", top="roof", bottom="timber"), "hoist")


def more_hall(w, h):
    b, r = h.b, h.r
    peak = h.eave + h.slope * h.V / 2
    for d, y in ((1.32, 0.14), (h.V - 1.32, 0.14)):
        b.add(beam(h.at, (1.4, h.eave + h.slope * 1.32 - y, d), (h.U - 1.4, h.eave + h.slope * 1.32 - y, d), 0.17, 0.19, r, parts=3), "timber", "frame")
    for a in (2.7, 4.5, 6.4, 8.2):
        for m in (0, 1):
            f = lambda d: d if m == 0 else h.V - d
            knee = (a, h.eave + 0.15, f(1.0))
            b.add(beam(h.at, (a, -0.1, f(0.98)), knee, 0.2, 0.3, r, up=(1, 0, 0), parts=1), "timber", "cruck")
            b.add(beam(h.at, (a, h.eave - 0.02, f(0.99)), (a, peak - 0.28, f(h.V / 2 + 0.03)), 0.19, 0.26, r, parts=2), "timber", "cruck")
        y = h.eave + 0.75 if a < 5 else 2.05
        b.add(beam(h.at, (a, y, 1.3 if a < 5 else 0.8), (a, y, h.V - (1.3 if a < 5 else 0.8)), 0.15, 0.2, r, parts=1), "timber", "cruck")
    h.loft(2.15, 5.7, h.room[1], joist=1.1)
    trapdoor(h, (7.3, 1.62, 2.42), 2.15)
    ladder(h, 7.3, 1.62, 2.42, 2.15)
    b.add(beam(h.at, (5.72, 2.03, 0.8), (5.72, 2.03, h.V - 0.8), 0.17, 0.2, r, parts=1), "timber", "floor")
    for v0, v1 in ((h.room[2] + 0.02, h.V / 2), (h.V / 2 - 0.03, h.room[3] - 0.02)):
        b.add(blockof(h.at, 5.7, 5.77, 2.0, 3.05, v0, v1, r, 0.01), "timber", "cladding")
    u, v = 3.6, h.V / 2
    ring = [(u + 0.62 * math.cos(k * math.pi / 5), 0, v + 0.5 * math.sin(k * math.pi / 5)) for k in range(10)]
    b.add(hull(np.r_[h.at([(p[0], -0.2, p[2]) for p in ring]), h.at([(p[0], 0.13, p[2]) for p in ring])]), "rubble", "hearth")
    b.late(blockof(h.at, u - 0.36, u + 0.36, peak - 0.9, peak + 0.78, v - 0.24, v + 0.24), "opening", "louvre")
    for e in (-0.52, 0.52):
        b.add(blockof(h.at, u + e - 0.07, u + e + 0.07, peak - 0.15, peak + 1.31, v - 0.36, v + 0.36, r, 0.01), "timber", "louvre")
    for e in (-1, 1):
        lid = [(u + a, y, v + e * c) for a in (-0.7, 0.7) for y, c in ((peak + 1.02, 0.62), (peak + 1.1, 0.62), (peak + 1.5, 0.2), (peak + 1.42, 0.2))]
        b.add(hull(h.at(lid)), dict(side="roof", top="roof", bottom="timber"), "louvre")
        b.add(blockof(h.at, u + e * 0.52 - 0.05, u + e * 0.52 + 0.05, peak + 1.05, peak + 1.84, v - 0.05, v + 0.05), "timber", "louvre")
    b.add(hull(h.at([(u + a, y, v + c) for a in (-0.78, 0.78) for y, c in ((peak + 1.74, -0.36), (peak + 1.81, -0.36), (peak + 1.74, 0.36), (peak + 1.81, 0.36), (peak + 1.95, 0.0))])), dict(side="roof", top="roof", bottom="timber"), "louvre")
    x, z = h.at.spot(u, v)
    w.place("hearth", "old hall open hearth", (x, h.floor + 0.13, z), (0, 0), (1.2, 0.5))
    w.place("flue", "old hall open hearth", (x, h.floor + peak + 0.62, z), (0, 0), (0.7, 0.48))


def more_ruin(w, h):
    b, r = h.b, h.r
    us, vs = marks(-0.8, h.U + 0.8, 0.55, r, 0.3), marks(-0.8, h.V + 0.8, 0.55, r, 0.3)

    def jag(u, v):
        n = noise(np.c_[np.ravel(u), np.ravel(u) * 0, np.ravel(v)], 1.1, 6).reshape(np.shape(u)) + 0.5 * noise(np.c_[np.ravel(u), np.ravel(u) * 0, np.ravel(v)], 0.5, 7).reshape(np.shape(u))
        return 1.35 + 0.75 * n + 4.6 * smooth(h.U - 2.2, h.U - 0.3, u) + 0.9 * smooth(1.6, 0.2, v)
    b.cut(lump(h.at, us, vs, [0, 1], jag, 14.0), "wall_top", "wall")
    for _ in range(9):
        u, v = r.uniform(0.9, h.U - 1.5), r.uniform(0.9, h.V - 0.9)
        k = r.uniform(0.25, 0.75)
        pts = [(u + k * r.uniform(-1, 1), r.uniform(-0.45, 0.42 * k + 0.12), v + k * r.uniform(-1, 1)) for _ in range(9)]
        b.add(hull(h.at(pts)), "rubble", "fallen stone")
    for a, c, y in ((1.2, 3.4, 1.5), (2.6, 4.2, 1.1), (3.3, 2.0, 1.7)):
        b.add(beam(h.at, (a, -0.14, c), (a + r.uniform(0.8, 1.6), y, c + r.uniform(-2.4, -1.2) if c > 3 else c + 1.9), 0.17, 0.19, r, parts=2, taper=0.3), "timber", "fallen beam")


def more_smoke(w, h):
    b, r = h.b, h.r
    peak = h.eave + h.slope * h.U / 2
    b.add(blockof(h.at, 0.9, 2.1, -0.3, 0.22, 1.2, 2.2, r, 0.05), "rubble", "hearth")
    for y in (2.1, 2.7):
        for v in (0.8, 1.5, 2.2):
            b.add(beam(h.at, (0.4, y, v), (h.U - 0.4, y, v), 0.07, 0.08, r, parts=1), "timber", "rail")
    b.cut(blockof(h.at, h.U / 2 - 0.2, h.U / 2 + 0.2, peak - 0.7, peak + 1.0, 1.1, 1.9), "opening", "louvre")
    x, z = h.at.spot(1.5, 1.7)
    w.place("hearth", "smokehouse fire", (x, h.floor + 0.22, z), (0, 0), (1.0, 0.4))
    x, z = h.at.spot(h.U / 2, 1.5)
    w.place("flue", "smokehouse fire", (x, h.floor + peak, z), (0, 0), (0.4, 0.8))


def more_press(w, h):
    b, r = h.b, h.r
    v = h.V - 1.28
    b.add(blockof(h.at, 3.25, 4.75, -0.3, 0.55, v - 0.62, v + 0.62, r, 0.05), dict(side="rubble", top="dressed"), "press")
    for u in (3.12, 4.88):
        b.add(beam(h.at, (u, -0.1, v), (u, 2.15, v), 0.2, 0.22, r, up=(1, 0, 0), parts=1), "timber", "press")
    b.add(beam(h.at, (2.98, 2.05, v), (5.0, 2.05, v), 0.26, 0.3, r, parts=1), "timber", "press")
    b.add(beam(h.at, (4.0, 0.5, v), (4.0, 2.0, v), 0.15, 0.15, None, up=(1, 0, 0), parts=1), "timber", "press")
    b.add(beam(h.at, (3.35, 1.15, v), (4.65, 1.15, v), 0.55, 0.16, r, parts=1), "timber", "press")
    hollow(h, 0.72, 2.45, h.V - 1.2, h.V - 0.6, 0.62, "dressed")


def cot(w, row):
    name, at, U, V, turn, q = row
    r = w.rng(name + " plan")
    age, walls = q.get("age", 0.5), q.get("walls", "stone")
    quad = townquad(row, r)
    trial = Local(quad, 0, 1, sway=0)
    U, V = trial.U, trial.V
    doors, wins = q.get("doors", ()), q.get("wins", ())
    side, a = (doors[0][0], doors[0][1]) if doors else (q["open"][0], U / 2)
    door = {"front": (a, 0), "back": (a, V + 0.01), "left": (0, a), "right": (U + 0.01, a)}[side]
    fixed = "rear" in q or q.get("flush") or "wall" in q
    lean = (0, 0) if fixed else tuple(float(v) for v in r.uniform(-1, 1, 2) * (0.004 + 0.016 * age))
    sway, sag = 0.035 + 0.06 * age, q.get("sag", 0.07 + 0.13 * age)
    doors = [(d[0], d[1], d[2], max(d[3], 2.03) if d[2] >= 0.7 else d[3], d[4]) for d in doors]
    under = {"cross": ("left", "right"), "pent": ("front",), "gable": ("front", "back")}.get(q["roof"], ("front", "back", "left", "right"))
    if any(d[0] in under for d in doors) or set(q.get("open", ())) & set(under):
        q = dict(q, eave=max(q["eave"], 2.1 + (0.42 if q.get("cover") == "thatch" else 0.32) * q["slope"]))
    if walls == "board":
        h = frame(w, name, quad, q["eave"], q["slope"], q["roof"], 0.42, 0.42, door, None, sag, sway, q.get("floor", "mud"), q.get("open", ()), lean, rear=(0.7 + deeper(q), q["rear"]) if "rear" in q else (0.42 + deeper(q), None) if "wall" in q else None, party=q.get("party"))
        spots = q.get("posts") or marks(0.25, h.U - 0.25, 2.1, r)
        for s in ("front", "back"):
            if s == "back" and h.roof == "pent":
                h.posts("back", spots, 0.18, 0.95 + deeper(q) if "rear" in q else 0.3, foot=False, brace=0, top=float(h.under(0, h.V - (0.95 + deeper(q) if "rear" in q else 0.3))) - 0.12)
                if "rear" not in q:
                    boards(h, s, 0.1, h.U - 0.1, 0.38, float(h.under(0, h.V)) - 0.05, 0.14)
                continue
            gaps = [(d[1] - d[2] / 2, d[1] + d[2] / 2) for d in doors if d[0] == s]
            keep = [p for p in spots if not any(g0 - 0.12 < p < g1 + 0.12 for g0, g1 in gaps)] + [e for g in gaps for e in (g[0] - 0.12, g[1] + 0.12)]
            if s == "back" and "wall" in q:
                h.posts("back", spots, 0.2, 0.55 + deeper(q), foot=False, brace=0.5, top=float(h.under(0, h.V - 0.55 - deeper(q))) - 0.42)
                continue
            h.posts(s, sorted(keep), 0.2, 0.24, foot=s in q.get("open", ()), brace=0.6 if s in q.get("open", ()) else 0, top=h.eave - q.get("plate", 0.1))
            if s not in q.get("open", ()):
                boards(h, s, 0.1, h.U - 0.1, 0.38, h.eave - 0.05, 0.14, gap=gaps)
                for d in doors:
                    if d[0] == s and h.eave - d[3] > 0.3:
                        e0, e1 = d[1] - d[2] / 2, d[1] + d[2] / 2
                        p, p2 = h.side(s, e0 - 0.2, 0.22), h.side(s, e1 + 0.2, 0.22)
                        h.b.add(beam(h.at, (float(p[0]), d[3] + 0.11, float(p[1])), (float(p2[0]), d[3] + 0.11, float(p2[1])), 0.2, 0.2, r, parts=1), "timber", "frame")
                        boards(h, s, e0 - 0.1, e1 + 0.1, d[3] + 0.05, h.eave - 0.05, 0.14)
        for s in ("left", "right"):
            if s == q.get("party"):
                continue
            boards(h, s, 0.12, h.V - (0.32 if "rear" in q else 0.12), 0.38, lambda u, v: float(h.under(u, v)) + 0.03, 0.14)
            for d in doors:
                if d[0] == s:
                    for e in (-1, 1):
                        p = h.side(s, d[1] + e * (d[2] / 2 + 0.1), 0.22)
                        h.b.add(beam(h.at, (float(p[0]), 0.0, float(p[1])), (float(p[0]), d[3] + 0.2, float(p[1])), 0.19, 0.2, r, up=(0, 0, 1), parts=1), "timber", "frame")
                    p, p2 = h.side(s, d[1] - d[2] / 2 - 0.35, 0.22), h.side(s, d[1] + d[2] / 2 + 0.35, 0.22)
                    h.b.add(beam(h.at, (float(p[0]), d[3] + 0.12, float(p[1])), (float(p2[0]), d[3] + 0.12, float(p2[1])), 0.2, 0.22, r, parts=1), "timber", "frame")
        for s, a, wide, tall, head in doors:
            p = [h.side(s, a + e * wide / 2, n) for e in (-1, 1) for n in (-0.6, 0.75)]
            h.b.cut(lump(h.at, sorted({round(float(e[0]), 3) for e in p}), sorted({round(float(e[1]), 3) for e in p}), [0, 1], 0.04, tall), "step", "wall")
            u, v = h.side(s, a, 0.0)
            x, z = h.at.spot(float(u), float(v))
            f = {"front": (0, -1), "back": (0, 1), "left": (-1, 0), "right": (1, 0)}[s]
            listdoor(w, f"{name} door", (x, h.floor + 0.04, z), h.at.way(*f), (wide, tall))
        for k, (s, a, wide, sill, tall) in enumerate(q.get("lights", ())):
            p = [h.side(s, a + e * wide / 2, n) for e in (-1, 1) for n in (-0.6, 0.75)]
            h.b.cut(lump(h.at, sorted({round(float(e[0]), 3) for e in p}), sorted({round(float(e[1]), 3) for e in p}), [0, 1], sill, sill + tall), "opening", "wall")
            u, v = h.side(s, a, 0.0)
            x, z = h.at.spot(float(u), float(v))
            f = {"front": (0, -1), "back": (0, 1), "left": (-1, 0), "right": (1, 0)}[s]
            w.place("slit", f"{name} window {k + 1}", (x, h.floor + sill, z), h.at.way(*f), (wide, tall))
    else:
        thick = q.get("thick", 0.55 if walls == "stone" else 0.3)
        t4 = (thick, 0.12 if q.get("party") == "right" else thick, 0.7 + deeper(q) if "rear" in q or "wall" in q else thick, 0.12 if q.get("party") == "left" else thick)
        h = House(w, name, quad, q["eave"], q["slope"], q["roof"], t4, door, None, sway, sag, q.get("rear"), 0.02 + 0.02 * age, "wall_face" if walls == "stone" else "rubble", lean, q.get("floor", "mud"), rise=q.get("rise", -0.2 if age >= 0.7 else 0.12 if age <= 0.3 else 0.0))
        for mark in q.get("old", ()):
            aged(h, *mark)
        if walls == "daub":
            n, low = 0.13, h.low
            for u0, u1, v0, v1 in ((-n, h.U + n, -n, 0.2), (-n, h.U + n, h.V - 0.2, h.V + n), (-n, 0.2, 0, h.V), (h.U - 0.2, h.U + n, 0, h.V)):
                h.b.add(lump(h.at, marks(u0, u1, 1.8, r), marks(v0, v1, 1.8, r), [0, 0.9, 1], low, 0.42, 0.02), dict(side="rubble", top="wall_top"), "plinth")
            at_ = {}
            for e in list(doors) + list(wins):
                at_.setdefault(e[0], []).extend([e[1] - e[2] / 2 - 0.08, e[1] + e[2] / 2 + 0.08])
            timbers(h, [s for s in ("front", "back", "left", "right") if not (q.get("hearth") and s == q["hearth"][0])], at_)
        for k, (s, a, wide, tall, head) in enumerate(doors):
            h.hole(s, a, wide, 0.0, tall, head=head, what="door", name="door" if not k else f"door {k + 1}", lintel="stone" if r.random() < 0.45 and walls == "stone" else "timber", jambs=bool(q.get("jambs")) or head == "arch", leaf=(int(r.choice([-1, 1])), float(r.uniform(95, 116)), True))
        for k, (s, a, wide, sill, tall) in enumerate(wins):
            h.hole(s, a, wide, sill, tall, 0.35 if thick > 0.5 and wide < 0.9 else 0.05, name=f"window {k + 1}", lintel="stone" if r.random() < 0.55 and walls == "stone" else "timber")
        if walls == "stone" and q.get("cover"):
            free = [c for c in ("fl", "fr", "bl", "br") if not (fixed and c[0] == "b")]
            if thick >= 0.7 and q.get("jambs", age < 0.3):
                h.quoins(free)
    h.clad = q.get("cover")
    if "wall" in q and h.roof == "gable":
        h.channel()
    for key in ("hearth", "hearth2"):
        if key in q:
            s, a, wide = q[key]
            h.chimney(s, a, wide, float(r.uniform(0.4, 0.65)), wide * 0.66, float(r.uniform(0.95, 1.25)), stack=q.get("stack", float(r.uniform(0.7, 0.92))), over=float(r.uniform(0.8, 1.3)), name=key)
    if "loft" in q:
        v0, v1 = q.get("loftv", (h.room[2], h.room[3]))
        h.loft(q["loft"], h.room[0], h.room[1] - (0.9 if q.get("climb") and "trap" not in q else 0), v0, v1, joist=1.1 if "trap" in q else 0.62)
        if q.get("trap") == "edge":
            b_ = h.room[0] + 0.05, h.room[1] - 0.05
            h.b.add(beam(h.at, (b_[0], q["loft"] - 0.25, v0 - 0.05), (b_[1], q["loft"] - 0.25, v0 - 0.05), 0.15, 0.17, r), "timber", "floor")
            for a in (b_[0] + 0.08, (b_[0] + b_[1]) / 2 + 0.35, b_[1] - 0.08):
                h.b.add(beam(h.at, (a, -0.3, v0 - 0.05), (a, q["loft"] - 0.2, v0 - 0.05), 0.15, 0.15, r, up=(1, 0, 0), parts=1), "timber", "frame")
        elif "trap" in q:
            trapdoor(h, q["climb"], q["loft"])
    if "attic" in q:
        y, *climb = q["attic"]
        h.loft(y, *h.room, joist=1.25)
        trapdoor(h, climb, y)
    if "flight" in q:
        flight(h, *q["flight"], q["loft"])
    for k, (s, a, wide, sill, tall) in enumerate(q.get("up", ())):
        h.hole(s, a, wide, sill, tall, name=f"loft door {k + 1}", what="door", lintel="timber")
    if "pass_" in q:
        s, a, wide, sill, tall = q["pass_"]
        p = [h.side(s, a + e * wide / 2, n) for e in (-1, 1) for n in (-0.6, 0.75)]
        h.b.cut(blockof(h.at, *(f(float(e[0]) for e in p) for f in (min, max)), sill, sill + tall, *(f(float(e[1]) for e in p) for f in (min, max))), "opening", "loft door")
    for a in q.get("truss", ()):
        king = bool(r.random() < 0.5)
        h.truss(a, 0.22, 0.52, king=king) if "trap" not in q and "attic" not in q else h.truss(a, 0.22, 0.76, low=q["loft"] if "trap" in q else None)
    for part, u0, u1, v0, v1, top, kind in q.get("fit", ()):
        if part == "manger":
            manger(h, u0, u1, v0, v1, top)
        elif part == "trough":
            hollow(h, u0, u1, v0, v1, top, kind)
        elif part == "gully":
            h.b.cut(hull(h.at([(float(p[0]), y, float(p[1])) for n, d in ((-0.55, -0.17), (v0, -0.06)) for p in (h.side(u0, u1 - 0.11, n), h.side(u0, u1 + 0.11, n)) for y in (d, 0.2)])), "paving", "gully")
        else:
            lowwall(h, u0, u1, v0, v1, top, part, kind, 0.01)
    if "loft" in q and q.get("climb"):
        ladder(h, *q["climb"], q["loft"])
    if "attic" in q:
        y, *climb = q["attic"]
        ladder(h, *climb, y - q["loft"], base=q["loft"] + 0.06, what="attic")
    if "hoist" in q:
        hoist(h, *q["hoist"])
    if q.get("cover"):
        if h.roof != "hip":
            seen = walls == "board" or "bare" in q or len(q.get("truss", ())) > 1 and "loft" not in q
            h.rafters(float(r.uniform(0.76, 0.88)) if seen else float(r.uniform(0.95, 1.1)), 0.24)
            if h.roof == "pent" and h.V > 3.6 and walls != "board":
                h.purlins((0.5,), 0.17)
        else:
            h.hips()
        h.cover(q["cover"], over=float(r.uniform(0.24, 0.4)), verge=float(r.uniform(0.08, 0.2)), gauge=q.get("gauge", 0.3), bare=q.get("bare"))
    if "more" in q:
        globals()["more_" + q["more"]](w, h)
    h.room_mark()
    h.done()
    for k, s in enumerate(q.get("sheds", ())):
        pentice(w, h, *s, k)


def aged(h, what, side, a0, a1, b, c=0.0):
    r = h.r
    box_ = lambda p, q, y0, y1, n0, n1: (lambda e: blockof(h.at, min(e[0][0], e[1][0]), max(e[0][0], e[1][0]), y0, y1, min(e[0][1], e[1][1]), max(e[0][1], e[1][1]), r, 0.015))([tuple(map(float, h.side(side, p, n0))), tuple(map(float, h.side(side, q, n1)))])
    if what == "blocked":
        h.b.cut(box_(a0 - a1 / 2, a0 + a1 / 2, 0.03, b, -0.6, 0.09), "rubble", "wall")
        h.b.add(h.setin(side, a0 - a1 / 2 - 0.22, a0 + a1 / 2 + 0.25, b - 0.02, b + 0.21, 0.3), "timber", "lintel")
    if what == "joint":
        h.b.add(box_(a0, a1, h.low, c, -b, 0.2), h.kind, "wall")
    if what == "foot":
        long = a1 - a0
        for k, (p, q, y) in enumerate(((0.0, 0.62, 0.3), (0.55, 1.0, 0.16))):
            e0, e1 = a0 + long * p, a0 + long * q
            pts = []
            for e in (e0, e1):
                skew = c * (e - (a0 + a1) / 2)
                for n, y0 in ((-b + skew, -0.02), (0.35, 0.05)):
                    u, v = (float(t) for t in h.side(side, e, n))
                    x, z = h.at.spot(u, v)
                    g = h.w.ground(x, z) - h.floor
                    pts += [(u, g - 0.7, v), (u, g + y + y0 + float(r.uniform(-0.04, 0.04)), v)]
            h.b.add(hull(h.at(pts)), "lower_course", "footing")


def hollow(h, u0, u1, v0, v1, top, kind="timber"):
    rim = 0.075 if kind == "timber" else 0.13
    h.b.add(lump(h.at, [u0, u1], [v0, v1], [0, 1], -0.3, top, 0.01), kind, "trough")
    h.b.cut(lump(h.at, [u0 + rim, u1 - rim], [v0 + rim, v1 - rim], [0, 1], top - 0.4, top + 0.4), kind, "trough")


def manger(h, u0, u1, v0, v1, top):
    b, r = h.b, h.r
    horse = top > 0.8
    b.add(lump(h.at, marks(u0, u1, 1.8, r), [v0, v1], [0, 1], -0.3, top, 0.01), "timber", "manger")
    b.cut(lump(h.at, [u0 + 0.09, u1 - 0.09], [v0 + 0.08, v1 - 0.09], [0, 1], top - 0.27, top + 0.4), "timber", "manger")
    n = max(2, int(round((u1 - u0) / (1.6 if horse else 1.15))))
    long, high = (2.15, 1.3) if horse else (1.25, 0.95)
    for k in range(1, n):
        a = u0 + (u1 - u0) * k / n + float(r.uniform(-0.05, 0.05))
        b.add(hull(h.at([(a + e, y, v) for e in (-0.035, 0.035) for v, ys in ((v0 + 0.1, (0.22, high)), (v0 - long, (0.2, high - 0.2))) for y in ys])), "timber", "stall")
        b.add(beam(h.at, (a, -0.3, v0 - long), (a, high + 0.05, v0 - long), 0.16, 0.16, r, up=(1, 0, 0), parts=1), "timber", "stall")
    v = v0 - (2.6 if horse else 2.05)
    b.cut(lump(h.at, [h.room[0] + 0.1, h.U + 0.6], [v - 0.15, v + 0.15], [0, 1], -0.085, 0.24), "paving", "gutter")
    landcut(h.w, lump(h.at, [h.room[0], h.U + 0.6], [v - 0.22, v + 0.22], [0, 1], -0.2, 0.4))
    if horse:
        for y, v2 in ((1.42, v1 - 0.12), (2.02, v1 - 0.5)):
            b.add(beam(h.at, (u0, y, v2), (u1, y, v2), 0.08, 0.08, r, parts=1), "timber", "rack")
        for a in marks(u0 + 0.12, u1 - 0.12, 0.45, r, 0.1):
            b.add(beam(h.at, (a, 1.42, v1 - 0.12), (a, 2.02, v1 - 0.5), 0.062, 0.062, None, parts=1), "timber", "rack")
        for a in (u0 + 0.3, (u0 + u1) / 2 + 0.08, u1 - 0.3):
            b.add(beam(h.at, (a, top - 0.15, v1 - 0.09), (a, 2.1, v1 - 0.09), 0.08, 0.08, None, up=(1, 0, 0), parts=1), "timber", "rack")
            b.add(beam(h.at, (a, 2.02, v1 - 0.55), (a, 2.02, v1 - 0.07), 0.065, 0.065, None, parts=1), "timber", "rack")


def flight(h, foot, head, wide, top):
    foot, head = np.array(foot, float), np.array(head, float)
    long = np.hypot(*(head - foot))
    d = (head - foot) / long
    n = np.array([-d[1], d[0]]) * wide / 2
    k = int(math.ceil(top / 0.23))
    run, rise = long / k, (top + 0.05) / k
    for i in range(k):
        a, c = foot + d * run * i, foot + d * (run * (i + 1) + (0.03 if i < k - 1 else 0.0))
        low = max(-0.2, rise * (i + 1) - 0.42)
        h.b.add(hull(h.at([(p[0] + e * n[0], y, p[1] + e * n[1]) for p in (a, c) for e in (-1, 1) for y in (low if p is a else min(low + rise * 0.9, rise * (i + 1) - 0.1), rise * (i + 1))])), "timber", "stair")
    a = foot + d * long * max(0.0, (top - 2.55) / top)
    for y0, y1 in ((top - 0.26, top + 0.2),):
        h.b.cut(hull(h.at([(p[0] + e * n[0] * 1.02, y, p[1] + e * n[1] * 1.02) for p in (a, head - d * 0.02) for e in (-1, 1) for y in (y0, y1)])), "opening", "stair")
    for i in range(k):
        if rise * (i + 1) > top - 0.5:
            a, c = foot + d * run * i, foot + d * (run * (i + 1) + (0.03 if i < k - 1 else 0.12))
            h.b.add(hull(h.at([(p[0] + e * n[0], y, p[1] + e * n[1]) for p in (a, c) for e in (-1, 1) for y in (rise * (i + 1) - 0.3, rise * (i + 1))])), "timber", "stair")
    x, z = h.at.spot(*foot)
    h.w.place("stair", f"{h.name} loft stair", (x, h.floor, z), h.at.way(*(-d)), (wide, top))
    line = [(*(foot - d * 0.6), 0.0)] + [(*(foot + d * run * (i + 0.5)), rise * (i + 1)) for i in range(k)] + [(*(head + d * 0.45), top)]
    h.w.way(f"{h.name} loft stair", [(h.at.spot(p[0], p[1])[0], h.floor + p[2], h.at.spot(p[0], p[1])[1], wide - 0.1, 1.9) for p in line])


def trapdoor(h, climb, y):
    u, v0, v1, *across = climb
    if across:
        e = u + across[0] * 0.8
        u0, u1, v0, v1 = min(e - across[0] * 0.06, e + (-across[0]) * 0.92), max(e - across[0] * -0.06, e + (-across[0]) * 0.92), v0 - 0.37, v0 + 0.37
    else:
        d = math.copysign(1, v0 - v1)
        u0, u1, v0, v1 = u - 0.37, u + 0.37, min(v1 - d * 0.06, v1 + d * 0.92), max(v1 - d * 0.06, v1 + d * 0.92)
    h.b.cut(blockof(h.at, u0, u1, y - 0.3, y + 0.25, v0, v1), "opening", "floor")
    for v in (v0 - 0.045, v1 + 0.045):
        h.b.add(beam(h.at, (max(u0 - 0.7, h.room[0]), y - 0.09, v), (min(u1 + 0.7, h.room[1]), y - 0.09, v), 0.09, 0.15, None, parts=1), "timber", "floor")


def ladder(h, u, v0, v1, *rest, base=0.0, what="loft"):
    across, top = rest if len(rest) == 2 else (0, rest[0])
    lean = 0.8
    if across:
        foot, head = np.array([u, v0], float), np.array([u + across * lean, v0], float)
    else:
        foot, head = np.array([u, v0], float), np.array([u, v1], float)
    d = (head - foot) / np.hypot(*(head - foot))
    n = np.array([-d[1], d[0]]) * 0.23
    out = 0.85
    end = foot + (head - foot) * (1 + out / top)
    side = (1, 0, 0) if across else (0, 1, 0)
    for e in (-1, 1):
        p, q = foot + n * e, end + n * e
        h.b.add(beam(h.at, (p[0], base + 0.02, p[1]), (q[0], base + top + out, q[1]), 0.07, 0.09, None, parts=1), "timber", "ladder")
    for k in range(1, int((top + 0.35) / 0.33) + 1):
        c = foot + (end - foot) * (k * 0.33 / (top + out))
        h.b.add(beam(h.at, (*(c - n)[:1], base + k * 0.33, (c - n)[1]), ((c + n)[0], base + k * 0.33, (c + n)[1]), 0.062, 0.062, None, parts=1), "timber", "ladder")
    x, z = h.at.spot(*foot)
    h.w.place("ladder", f"{h.name} {what} ladder", (x, h.floor + base, z), h.at.way(*d), (0.45, top))
    line = [(*(foot - d * 0.5), 0.0, 0.8), (*(foot - d * 0.05), 0.0, 0.55), (*(head + d * 0.12), top, 0.55), (*(head + d * 0.6), top, 0.7)]
    h.w.way(f"{h.name} {what} ladder", [(h.at.spot(p[0], p[1])[0], h.floor + base + p[2], h.at.spot(p[0], p[1])[1], p[3], 1.75) for p in line])


def dovecote(w):
    at, r0 = (-32.0, -32.7), 1.95
    b = Build(w, "dovecote")
    r, g = b.r, w.ground
    y = g(at[0] - 1.6, at[1] + 1.7) + 0.06
    low = min(g(at[0] + 2.2 * math.cos(k), at[1] + 2.2 * math.sin(k)) for k in range(7)) - 3.1

    def ring(q, h, wob=0.0, n=24, seed=5):
        a = np.arange(n) * 2 * math.pi / n
        p = np.c_[at[0] + q * np.cos(a), np.full(n, h), at[1] + q * np.sin(a)]
        q = q + wob * (0.6 * np.sin(3 * a + h) + 0.9 * noise(p, 0.9, seed) + 0.5 * noise(p, 2.1, seed + 1))
        return [tuple(e) for e in np.c_[at[0] + q * np.cos(a), np.full(n, h), at[1] + q * np.sin(a)]]
    wall = lambda h: r0 + float(np.interp(h - y, (0, 2.2, 4.6), (0.16, 0.02, -0.06)))
    b.add(loft([ring(r0 + 0.3, low, 0, 64), ring(wall(y), y, 0.035, 64), ring(wall(y + 1.4), y + 1.4, 0.04, 64), ring(wall(y + 2.9), y + 2.9, 0.045, 64), ring(wall(y + 4.6), y + 4.6, 0.035, 64)]), dict(side="wall_face", top="wall_top"), "wall")
    b.add(loft([ring(wall(y + 3) - 0.05, y + 2.96, 0.03, 64), ring(wall(y + 3) + 0.1, y + 3.02, 0.05, 64), ring(wall(y + 3) + 0.085, y + 3.13, 0.05, 64), ring(wall(y + 3) - 0.05, y + 3.2, 0.03, 64)]), "dressed", "band")
    b.cut(loft([ring(r0 - 0.56, y, 0, 32), ring(r0 - 0.62, y + 9, 0, 32)]), dict(side="rubble", top="soil"), "wall")
    for k in range(4):
        h = y + 0.9 + 0.85 * k
        o = loft([ring(r0 - 0.45, h - 0.3), ring(r0 - 0.45, h + 0.1)]) - loft([ring(r0 - 0.56, h - 0.31), ring(r0 - 0.8, h), ring(r0 - 0.8, h + 0.3)])
        if k == 0:
            o = loft([ring(r0 - 0.45, y - 0.4), ring(r0 - 0.45, h + 0.1)]) - loft([ring(r0 - 0.74, y - 0.41), ring(r0 - 0.8, h + 0.3)])
        b.add(o, "dressed", "ledge")
    d = np.array([-0.72, 0.69])
    n = np.array([-d[1], d[0]])
    q = lambda a, o, h: (at[0] + d[0] * o + n[0] * a, h, at[1] + d[1] * o + n[1] * a)
    b.cut(hull([q(a, o, h) for a in (-0.36, 0.36) for o in (r0 - 0.9, r0 + 0.5) for h in (y, y + 1.8)]), dict(side="opening", top="step"), "door")
    hoop = [np.array(ring(wall(y + k), y + k, wob, 64)) for k, wob in ((1.4, 0.04), (2.9, 0.045))]
    def face(a, h):
        k, out = (h - y - 1.4) / 1.5, []
        for p in hoop:
            e = p[:, [0, 2]] - np.array(at)
            along, across_ = e @ d, e @ n
            keep = np.argsort(across_[along > 0])
            out.append(np.interp(a, across_[along > 0][keep], along[along > 0][keep]))
        return out[0] * (1 - k) + out[1] * k
    b.add(hull([q(a, o, h + 0.03 * math.sin(9 * a + h)) for h in (y + 1.78, y + 2.01) for a in (-0.58, -0.3, 0.0, 0.32, 0.63) for o in (r0 - 0.5, face(a, h) + 0.012)]), "dressed", "lintel")
    b.add(hull([q(a, o, h) for h in (y - 0.35, y + 0.05) for a in (-0.42, 0.0, 0.44) for o in (r0 - 0.3, math.sqrt((r0 + 0.16) ** 2 - a * a) + 0.1)]), "step", "sill")
    eave = lambda e: [tuple(p) for p in np.array(ring(r0 + 0.28 + e, y + 4.42 + 1.4 * e, 0.05, 64, 8))]
    b.add(loft([eave(0.0), eave(0.05), ring(1.4, y + 5.38, 0.05, 64), ring(0.42, y + 6.75, 0, 64), ring(0.36, y + 6.75, 0, 64)]) - loft([ring(r0 + 0.12, y + 4.3), ring(0.26, y + 6.62), ring(0.26, y + 7.2)]), dict(side="roof", top="roof", bottom="timber"), "roof")
    for k in range(4):
        a = k * math.pi / 2 + 0.4
        b.add(box((at[0] + 0.32 * math.cos(a), at[1] + 0.32 * math.sin(a)), 0.1, 0.1, y + 6.5, y + 7.3, a), "timber", "lantern")
    b.add(loft([ring(0.62, y + 7.22, 0.02), ring(0.62, y + 7.3, 0.02), ring(0.05, y + 7.95)]), "roof", "lantern")
    listdoor(w, "dovecote door", q(0, r0 + 0.1, y), tuple(d), (0.72, 1.8))
    w.place("slit", "dovecote lantern", q(0, 0.5, y + 6.75), tuple(d), (0.5, 0.45))
    w.room("dovecote", (at[0], y, at[1]), (2.4, 2.4), 4.4, 2)
    landcut(w, loft([ring(r0 - 0.4, y - 0.15), ring(r0 - 0.4, y + 3)]))
    b.done()


def town(w):
    for row in TOWN:
        t, was = time.time(), len(w.items)
        cot(w, row)
        if os.environ.get("WARD_TALK"):
            print(f"  {row[0]:18s} {time.time() - t:5.1f} s {sum(q['solid'].num_tri() for q in w.items[was:] if q['op'] == 'add'):6d}")


def heap(b, at, base, U, V, tall, kind, name, turn=0.0, seed=3):
    r, n = b.r, 14 if max(U, V) > 1.75 else 11
    c, q = math.cos(turn), math.sin(turn)
    turns = np.linspace(0, 2 * math.pi, n, endpoint=False) + r.uniform(-0.1, 0.1, n)
    edge = 1 + 0.32 * noise(np.c_[np.cos(turns), 0 * turns, np.sin(turns)], 0.9, seed)
    top = np.array([r.uniform(-0.16, 0.16) * U, r.uniform(-0.2, 0.2) * V])
    spot = lambda p: (at[0] + p[0] * c + p[1] * q, at[1] - p[0] * q + p[1] * c)
    rows = []
    for k, (out, h) in enumerate(((0.3, 0.93), (0.62, 0.62), (0.86, 0.22), (1.0, -0.05))):
        for t, e in zip(turns, edge):
            p = top * (1 - out) + np.array([math.cos(t) * U / 2, math.sin(t) * V / 2]) * out * e * (1 + 0.06 * (k % 2))
            x, y = spot(p)
            rows.append((x, base(x, y) + (tall * h * (1 + 0.3 * float(noise(np.array([[x, 0, y]]), 0.7, seed)[0])) if h > 0 else -0.1), y))
    x, y = spot(top)
    points = rows + [(p[0], p[1] - 0.5, p[2]) for p in rows[-n:]] + [(x, base(x, y) + tall, y), (x, base(x, y) - 0.6, y)]
    f, m = [], 5 * n
    for i in range(n):
        j = (i + 1) % n
        f += [(m, j, i), (m + 1, 4 * n + i, 4 * n + j)]
        for k in range(4):
            a, b_, d, e = k * n + i, k * n + j, (k + 1) * n + j, (k + 1) * n + i
            f += [(a, b_, d), (a, d, e)] if (i + k) % 2 else [(a, b_, e), (b_, d, e)]
    b.add(solid(np.array(points), f), kind, name)


def patch_(w, b, at, U, V, turn, name="old paving"):
    L = Local(turned(at, U, V, turn, b.r, 0.3), 0, int(b.r.integers(1, 99)), 0.12)
    g = lambda u, v: np.array([w.ground(*L.spot(a, c)) for a, c in zip(np.ravel(u), np.ravel(v))]).reshape(np.shape(u))
    edge = lambda u, v: np.minimum(np.minimum(u, L.U - u) / 0.3, np.minimum(v, L.V - v) / 0.3).clip(0, 1)
    b.add(lump(L, marks(0, L.U, 1.0, b.r, 0.3), marks(0, L.V, 1.0, b.r, 0.3), [0, 1], lambda u, v: g(u, v) - 0.4, lambda u, v: g(u, v) + 0.03 + 0.05 * edge(u, v)), "paving", name)


def founds(w, b, at, U, V, turn, name="old footing"):
    t = 0.66
    L = Local(turned(at, U, V, turn, b.r, 0.12), 0, int(b.r.integers(1, 99)), 0.05)
    g = lambda u, v: np.array([w.ground(*L.spot(a, c)) for a, c in zip(np.ravel(u), np.ravel(v))]).reshape(np.shape(u))
    seed = int(b.r.integers(1, 99))
    sink = float(b.r.uniform(0, 2 * math.pi))

    def top(u, v):
        k = np.arctan2(np.asarray(v, float) / L.V - 0.5, np.asarray(u, float) / L.U - 0.5)
        n = noise(np.c_[np.ravel(u), np.ravel(u) * 0, np.ravel(v)], 0.9, seed).reshape(np.shape(u))
        h = 0.2 + 0.2 * np.cos(k - sink) + 0.5 * n
        return g(u, v) + np.clip(np.round(h / 0.11) * 0.11, -0.16, 0.5) + 0.03 * n
    us, vs = [0, t] + marks(t, L.U - t, 0.55, b.r, 0.2)[1:-1] + [L.U - t, L.U], [0, t] + marks(t, L.V - t, 0.55, b.r, 0.2)[1:-1] + [L.V - t, L.V]
    b.add(lump(L, us, vs, [0, 1], lambda u, v: g(u, v) - 0.6, top, 0.03), dict(side="rubble", top="lower_course"), name)
    b.cut(lump(L, [t, L.U / 2, L.U - t], [t, L.V / 2, L.V - t], [0, 1], lambda u, v: g(u, v) - 0.02, lambda u, v: g(u, v) + 2, 0.02), dict(side="rubble", top="soil"), name)
    m = L.U * float(b.r.uniform(0.4, 0.6))
    b.cut(lump(L, [m - 0.45, m + 0.45], [-0.3, t + 0.2], [0, 1], lambda u, v: g(u, v) + 0.03, lambda u, v: g(u, v) + 2), dict(side="rubble", top="step"), name)


def trough(w, b, at, long, turn, name):
    top = max(w.ground(*at), w.ground(at[0] + 0.4, at[1])) + 0.58
    L = Local(turned(at, long, 0.74, turn, b.r, 0.03), top, int(b.r.integers(1, 99)), 0.02)
    b.add(lump(L, [0, long / 2, long], [0, 0.74], [0, 0.75, 1], -1.2, 0.0, 0.012), "dressed", "trough")
    b.cut(lump(L, [0.12, long - 0.12], [0.12, 0.62], [0, 1], -0.38, 0.4), dict(side="dressed", top="bed_shallow"), "trough")
    b.cut(blockof(L, long - 0.3, long + 0.3, -0.06, 0.2, 0.29, 0.45), "dressed", "trough")
    x, z = L.spot(long + 0.25, 0.37)
    w.place("spout", name, (x, top - 0.06, z), L.way(1, 0), (0.16, 0.06))
    return x, z


def pit(w, b, at, U, V, turn, deep, name, lid=True, rim=0.3):
    g = max(w.ground(at[0] + a, at[1] + c) for a in (-U / 2, U / 2) for c in (-V / 2, V / 2))
    L = Local(turned(at, U, V, turn, b.r, 0.04), g, int(b.r.integers(1, 99)), 0.03)
    t = 0.34
    b.add(lump(L, marks(0, U, 1.2), marks(0, V, 1.2), [0, 0.8, 1], -deep - 0.5, rim, 0.02), dict(side="rubble", top="wall_top"), "pit")
    b.cut(lump(L, [t, U - t], [t, V - t], [0, 1], -deep, rim + 1), dict(side="rubble", top="mud"), "pit")
    landcut(w, lump(L, [t * 0.5, U - t * 0.5], [t * 0.5, V - t * 0.5], [0, 1], -deep - 0.2, rim + 2))
    if lid:
        u = 0.1
        while u < U - 0.75:
            wide = float(b.r.uniform(0.32, 0.5))
            b.add(blockof(L, u, u + wide + 0.02, rim - 0.03, rim + 0.075, 0.08, V - 0.08, b.r, 0.02), "timber", "lid")
            u += wide
        w.place("drain", f"{name} hatch", (*np.array(L([(U - 0.45, rim, V / 2)])[0]),), L.way(1, 0), (0.6, V - 2 * t))
    return L


def cess(w, b, at, out, deep, wide, floor, rim, lid, name, back=0.14):
    t = 0.34
    a, d = np.array(at, float), np.array(out, float)
    s = np.array([-d[1], d[0]])
    ends = (a - d * back - s * (wide / 2 + t), a - d * back + s * (wide / 2 + t), a + d * (deep + t) + s * (wide / 2 + t), a + d * (deep + t) - s * (wide / 2 + t))
    g = max(w.ground(*(a + d * k + s * e)) for k in (0.3, deep + t) for e in (-wide / 2, 0, wide / 2))
    top = max(g + 0.3, rim or 0)
    L = Local([tuple(e) for e in ends], top, int(b.r.integers(1, 99)), 0.02)
    U, V = L.U, L.V
    b.add(lump(L, [0, U / 2, U], [0, V / 2, V], [0, 0.6, 1], floor - 0.55 - top, lambda u, v: 0.0 * u, 0.02), dict(side="rubble", top="wall_top"), "pit")
    b.cut(lump(L, [t, U - t], [-0.3, V - t], [0, 1], floor - top, 1.5), dict(side="rubble", top="mud"), "pit")
    landcut(w, lump(L, [t * 0.5, U - t * 0.5], [back * 0.5, V - t * 0.5], [0, 1], floor - 0.2 - top, 2.0))
    if lid:
        v = back + 0.05
        while v < V - 0.3:
            step = float(b.r.uniform(0.3, 0.44))
            b.add(blockof(L, 0.08, U - 0.08, -0.03, 0.075, v, min(v + step + 0.02, V - 0.06), b.r, 0.02), "timber", "lid")
            v += step
    x, z = a + d * (deep / 2)
    w.place("drain", name, (x, floor, z), out, (wide, top - floor))


def privy(w, name, quad, seats, fixed, back=0.5):
    h = House(w, name, quad, 2.15, 0.6, "pent", (0.4, 0.4, back, 0.4), door=(0.75, 0), rear=0.6 if fixed else None, sag=0.03)
    h.hole("front", 0.8, 0.75, 0.0, 1.85, what="door", name="door", lintel="timber", leaf=(-1, 96, True))
    h.hole("front", h.U - 0.9, 0.4, 1.5, 0.25, 0.1, name="vent", lintel="timber")
    v1 = h.room[3]
    h.b.add(lump(h.at, [h.room[0] - 0.02, h.U / 2, h.room[1] + 0.02], [v1 - 0.62, v1 + 0.04], [0, 1], -0.4, 0.46, 0.008), dict(side="timber", top="timber"), "seat")
    for k in range(seats):
        u = h.room[0] + (h.room[1] - h.room[0]) * (k + 0.5) / seats
        ring = lambda q, y: [(u + q * math.cos(j * math.pi / 4), y, v1 - 0.33 + q * math.sin(j * math.pi / 4)) for j in range(8)]
        h.b.cut(loft([h.at(ring(0.15, -1.2)), h.at(ring(0.13, 0.7))]), "opening", "seat")
    a0, a1 = h.room[0] + 0.1, h.room[1] - 0.1
    h.b.cut(lump(h.at, [a0, a1], [v1 - 0.6, v1 - 0.05], [0, 1], -1.6, 0.34), dict(side="rubble", top="mud"), "vault")
    landcut(w, lump(h.at, [a0 - 0.1, a1 + 0.1], [v1 - 0.7, v1], [0, 1], -1.75, 0.2))
    h.cover("board", over=0.3)
    h.room_mark()
    h.done()


def vault(w, b, at, U, V, turn, mouth, way, name):
    g = min(w.ground(at[0] + a, at[1] + c) for a in (-0.8, 0.8) for c in (-0.8, 0.8))
    L = Local(turned(at, U, V, turn), g, int(b.r.integers(1, 99)), 0.0)
    high, low, t = mouth[1] + 0.62 - g, 0.32, 0.32
    top = lambda u, v: high + (low - high) * np.clip(v / V, 0, 1)
    b.add(lump(L, marks(0, U, 1.0), marks(0, V, 0.8), [0, 0.8, 1], -2.0, top, 0.02), dict(side="rubble", top="wall_top"), "pit")
    hollow_ = lump(L, [t, U - t], [t, V - t], [0, 1], -1.5, high + 1)
    b.cut(hollow_, dict(side="rubble", top="mud"), "pit")
    landcut(w, lump(L, [t * 0.5, U - t * 0.5], [t * 0.5, V - t * 0.5], [0, 1], -1.7, high + 1))
    d, n = np.array(way), np.array([-way[1], way[0]])
    m = np.array([mouth[0], mouth[2]])
    b.cut(hull([((m + d * o + n * e)[0], y, (m + d * o + n * e)[1]) for o in (-0.4, 0.75) for e in (-0.31, 0.31) for y in (mouth[1] - 0.39, mouth[1] + 0.39)]), "opening", "pit")
    v = 0.04
    while v < V - 0.1:
        wide = float(b.r.uniform(0.26, 0.36))
        e = min(v + wide + 0.02, V + 0.05)
        b.add(hull(L([(u, float(top(0, q)) + y, q) for u in (-0.05, U + 0.05) for q in (v, e) for y in (-0.03, 0.075)])), "timber", "lid")
        v += wide
    w.place("drain", f"{name} hatch", tuple(np.array(L([(U / 2, low, V)])[0])), L.way(0, 1), (0.9, 0.7))


def smallwell(w, b, at, deep, name):
    g = w.ground(*at)
    b.add(round_(at, 0.98, g - deep - 0.5, g + 0.82, 0.93, 32), dict(side="wall_face", top="dressed"), "kerb")
    b.add(round_(at, 1.7, g - 0.5, g + 0.1, 1.55, 11, 0.3), dict(side="step", top="paving"), "apron")
    b.cut(round_(at, 0.62, g - deep, g + 1.2, 0.62, 22), dict(side="rubble", top="bed_shallow"), "shaft")
    landcut(w, round_(at, 0.86, g - deep - 0.2, g + 1.2, 0.86, 12))
    same = lambda q, wear=0: np.asarray(q, float).reshape(-1, 3)
    for e in (-1, 1):
        b.add(beam(same, (at[0] + e * 0.8, g + 0.3, at[1]), (at[0] + e * 0.8, g + 1.75, at[1]), 0.16, 0.18, b.r, up=(1, 0, 0), parts=1), "timber", "frame")
    b.add(beam(same, (at[0] - 1.0, g + 1.62, at[1]), (at[0] + 1.35, g + 1.62, at[1]), 0.2, 0.2, None, parts=1), "timber", "windlass")
    w.place("well", name, (at[0], g + 0.82, at[1]), (0, 1), (1.24, deep))


def conduit(w, b, at, face, top, name):
    g = w.ground(*at)
    same = lambda q, wear=0: np.asarray(q, float).reshape(-1, 3)
    b.add(prism(rect(at, 0.42, 0.42, 0.1), g - 0.6, top + 0.62, rect(at, 0.34, 0.34, 0.1)), "dressed", "conduit")
    p = np.array([at[0], top + 0.36, at[1]])
    f = np.array([face[0], 0.0, face[1]])
    b.add(beam(same, p, p + f * 0.52 - (0, 0.05, 0), 0.12, 0.12, None, parts=1), "lead", "conduit")
    q = p + f * 0.5
    w.place("spout", name, tuple(q), tuple(f[[0, 2]]), (0.1, 0.06))


def bank(w, b, wall, index, s0, s1, wide, tall):
    leg = legs(wall)[index]
    way = 1 if wall == 6 else -1
    face = leg.thick / 2
    ss = np.array(marks(s0, s1, 1.7, b.r))
    polys = []
    for k, q in enumerate(ss):
        fade = 0.12 if k in (0, len(ss) - 1) else 1.0
        a, d = wide * float(b.r.uniform(0.7, 1.15)), tall * float(b.r.uniform(0.65, 1.2)) * fade
        ys = [w.ground(*leg.at(q, way * (face + o))) for o in (0.05, a * 0.5, a)]
        base = min(ys)
        polys.append([(-0.35, base - 0.6), (-0.35, ys[0] + d), (a * 0.45, ys[1] + d * 0.55), (a, ys[2] - 0.12), (a, base - 0.6)])
    b.add(sweep(polys, lambda k, p: np.c_[[(*leg.at(ss[k], way * (face + o)), y) for o, y in p]][:, [0, 2, 1]]), "soil", "bank")


def footsoil(w, b):
    doors = [(e[2], e[4]) for e in w.places if e[0] == "door"] if w.places and isinstance(w.places[0][2], (int, float)) else []
    for e in w.places:
        if e[0] in ("door", "ladder", "stair"):
            doors.append((float(e[2]), float(e[4])))
    others = crowd(w)
    for row in TOWN:
        h = HOUSES.get(row[0])
        if h is None:
            continue
        q = row[5]
        for side in ("front", "back", "left", "right"):
            if side in q.get("open", ()) or side in [e[0] for e in q.get("sheds", ())] + [e[0] for e in q.get("doors", ())] or ("wall" in q and side == "back") or (row[0], side) == ("larder", "back"):
                continue
            long = h.U if side in ("front", "back") else h.V
            spot = lambda a, n: h.at.spot(*map(float, h.side(side, a, -n)))
            up = np.mean([w.ground(*spot(a, 0.6)) for a in (long * 0.25, long * 0.5, long * 0.75)]) - h.floor
            if up < -0.12:
                continue
            a0, a1 = 0.2, long - 0.2
            ok = []
            for a in np.arange(a0, a1, 0.3):
                p, *both = spot(a, 0.4), spot(a, 0.35), spot(a, 1.3)
                if all(math.hypot(x - p[0], z - p[1]) > 1.35 for x, z in doors) and not any(inside(e, *s) for n, e in others if n != h.name for s in both) and not instair(w, *p):
                    ok.append(a)
            if len(ok) < 5 or ok[-1] - ok[0] > 0.3 * len(ok) + 0.01:
                continue
            ss = marks(ok[0], ok[-1], 1.15, b.r, 0.3)
            polys, lid = [], h.floor + min([e[3] for e in q.get("wins", ()) if e[0] == side] + [9.0]) - 0.22
            for k, a in enumerate(ss):
                wide, tall = float(b.r.uniform(0.3, 0.95)), float(b.r.uniform(0.07, 0.36)) * (0.2 if k in (0, len(ss) - 1) else 1.0)
                ys = [w.ground(*spot(a, n)) for n in (0.05, wide * 0.5, wide)]
                polys.append([(-0.3, min(ys) - 0.5), (-0.3, max(ys[0] + 0.01, min(ys[0] + tall, lid))), (wide * 0.45, max(ys[1] + 0.005, min(ys[1] + tall * 0.5, lid))), (wide, ys[2] - 0.12), (wide, min(ys) - 0.5)])
            b.add(sweep(polys, lambda k, p: np.array([(spot(ss[k], n)[0], y, spot(ss[k], n)[1]) for n, y in p])), "soil", "bank")


def corners(w, b):
    spots = np.array([(float(e[2]), float(e[4])) for e in w.places if e[0] in ("door", "ladder", "stair", "well", "spout")] + list(feet_of_stairs(w)) + [(q[0], q[2]) for q in w.flown] + [(16.9, -3.0), (-10.0, -98.6)])
    lanes = [(path(p, 0.5)[0], half) for _, p, half, _ in LANES]
    others, n = crowd(w), 0
    walls = [leg for wall in range(11) for leg in legs(wall)]
    for name, h in list(HOUSES.items()):
        for side in ("left", "right"):
            for a in (h.V - 0.7, 0.5):
                x, z = h.at.spot(*map(float, h.side(side, a, -0.55)))
                far = h.at.spot(*map(float, h.side(side, a, -1.9)))
                p = np.array([x, z])
                held = min(float(np.hypot(*(p - (np.array(l.a) + (np.array(l.b) - np.array(l.a)) * t)))) - l.thick / 2 for l in walls for t in np.linspace(0, 1, 13)) < 1.7 or any(inside(e, *far) for m, e in others if m != name)
                if not held or np.hypot(*(spots - p).T).min() < 1.7 or any(np.hypot(*(c[:, :2] - p).T).min() < half + 0.9 for c, half in lanes):
                    continue
                if any(inside(e, x + dx, z + dz) for m, e in others for dx, dz in ((0, 0), (0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)) if m != name or not dx and not dz) or abs(w.ground(x, z) - h.floor) > 0.9:
                    continue
                if instair(w, x, z, 0.7):
                    continue
                turn = math.atan2(*h.at.way(0, 1)[::-1]) + float(b.r.uniform(-0.3, 0.3))
                heap(b, (x, z), w.ground, float(b.r.uniform(1.0, 1.7)), float(b.r.uniform(0.75, 1.2)), float(b.r.uniform(0.14, 0.36)), str(b.r.choice(["soil", "rubble", "mud"])), "corner rubbish", turn, 20 + n)
                n += 1
    if os.environ.get("WARD_TALK"):
        print(f"  rubbish in {n} corners")


def strewn(w, r):
    import yards
    shapes = []
    for k in range(8):
        q = r.normal(0, 1, (12, 3))
        q *= r.uniform(0.72, 1.1, (12, 1)) / np.linalg.norm(q, axis=1)[:, None]
        q = q * np.array([0.52, 0.34, 0.41]) * r.uniform(0.8, 1.2, 3)
        q[:, 1] += 0.35 * q[:, 0] * float(r.uniform(-1, 1))
        shapes.append(Manifold.hull_points(q.astype(float)))
    spots = np.array([(float(e[2]), float(e[4])) for e in w.places if e[0] in ("door", "ladder", "stair", "well", "spout")] + list(feet_of_stairs(w)) + [(q[0], q[2]) for q in w.flown] + [(16.9, -3.0)])
    lanes = [(path(p, 0.5)[0], half) for _, p, half, _ in LANES]
    others = crowd(w)
    frames = [[] for _ in shapes]

    def drop(x, z, size):
        p = np.array([x, z])
        if inbrook(x, z, 0.8) or np.hypot(*(spots - p).T).min() < 1.5 or any(math.hypot(x - hx, z - hz) < far + 1.4 for hx, hz, _, far in yards.HOLD) or any(np.hypot(*(c[:, :2] - p).T).min() < half + 0.35 for c, half in lanes) or any(inside(e, x, z) for _, e in others):
            return
        ys = [float(w.ground(x + a, z + c)) for a, c in ((0, 0), (0.25, 0), (-0.25, 0), (0, 0.25), (0, -0.25))]
        if max(ys) - min(ys) < 0.45:
            frames[int(r.integers(len(shapes)))].append((x, ys[0] + float(r.uniform(-0.1, 0.14)) * size, z, float(r.uniform(0, 6.283)), 0.0, size))

    def group(foot, along, out, many, near):
        for _ in range(many):
            a, n = float(r.normal(0, 0.55)), near + float(r.exponential(0.24))
            size = float(r.choice([r.uniform(0.11, 0.19), r.uniform(0.19, 0.3), r.uniform(0.3, 0.46)], p=[0.66, 0.26, 0.08]))
            drop(*(foot + along * a + out * (n + size * 0.3)), size)
    for leg, way in [(leg, 1 if wall == 6 else -1) for wall in range(7) for leg in legs(wall)]:
        a, long = np.array(leg.at(0, way * leg.thick / 2)), leg.length
        d = (np.array(leg.at(long, way * leg.thick / 2)) - a) / long
        out = np.array(leg.at(0, way * (leg.thick / 2 + 1))) - a
        s = float(r.uniform(0.5, 6))
        while s < long - 0.4:
            group(a + d * s, d, out, int(r.integers(4, 15)), 0.0)
            s += float(r.uniform(2.6, 8.5))
    for name, h in HOUSES.items():
        for side in ("front", "back", "left", "right"):
            wide = h.U if side in ("front", "back") else h.V
            if r.random() > 0.45 or wide < 1.6:
                continue
            m = float(r.uniform(0.3, wide - 0.3))
            at = lambda u, n: np.array(h.at.spot(*map(float, h.side(side, u, -n))))
            foot, more = at(m, 0.0), at(m, 1.0)
            out = (more - foot) / max(np.hypot(*(more - foot)), 1e-6)
            group(foot, np.array([-out[1], out[0]]), out, int(r.integers(3, 9)), 0.05)
    for a, many, wide, far in ((1.2, 11, 0.24, 0.3), (3.62, 9, 0.2, 0.26), (4.9, 3, 0.3, 0.2), (0.1, 3, 0.4, 0.3)):
        for _ in range(many):
            t, size = a + float(r.normal(0, wide)), float(r.choice([r.uniform(0.17, 0.26), r.uniform(0.26, 0.38), r.uniform(0.38, 0.5)], p=[0.5, 0.36, 0.14]))
            n = 2.12 + 0.3 * size + float(r.exponential(far))
            drop(-32.0 + n * math.cos(t), -32.7 + n * math.sin(t), size)
    for k, (s, f) in enumerate(zip(shapes, frames)):
        if f:
            w.copy(f"yard/loose stone {k + 1}", s, "boulders", f)
    if os.environ.get("WARD_TALK"):
        print(f"  {sum(map(len, frames))} loose stones, {sum(s.num_tri() * len(f) for s, f in zip(shapes, frames))} triangles as copies")


CROSS = (
    ("planks", 1, 1.75, 1.3), ("slabs", 1, 9.6, 1.5), ("planks", 1, 18.9, 1.35), ("slabs", 1, 23.6, 3.3), ("slabs", 1, 32.4, 2.7),
    ("planks", 2, 12.3, 1.4), ("slabs", 2, 29.25, 8.3), ("slabs", 2, 15.7, 1.35),
)
WASH = (1, 15.9)
STOP, SPILL = 2.0, 18.757
NEAR = []


def inbrook(x, z, reach=0.95):
    if not NEAR:
        NEAR.append(np.concatenate([yards.course(q) for q in yards.STREAM]))
    q = NEAR[0]
    (px, pz), (a, b) = yards.POND["at"], yards.POND["size"]
    return bool((np.hypot(q[:, 0] - x, q[:, 1] - z) - q[:, 3] + 0.5).min() < reach) or math.hypot((x - px) / (a + reach - 0.3), (z - pz) / (b + reach - 0.3)) < 1


def brookline(k, step=0.1):
    q = yards.course(yards.STREAM[k], step)
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(q[:, :2], axis=0).T))]
    t = np.gradient(q[:, :2], axis=0)
    t /= np.hypot(*t.T)[:, None]
    return q, s, t


def brook(w):
    b = Build(w, "castle stream")
    r, g = b.r, w.ground
    same = lambda q, wear=0: np.asarray(q, float).reshape(-1, 3)
    hollows = w.__dict__.setdefault("hollows", [])
    spans = [[] for _ in yards.STREAM]
    for kind, k, at, long in CROSS:
        spans[k].append((at - long / 2, at + long / 2))
    for k in range(len(yards.STREAM)):
        q, s, t = brookline(k)
        at = [0.0]
        while at[-1] < s[-1] - 1.7:
            at.append(at[-1] + float(r.uniform(0.75, 1.35)))
        at = np.array(at + [s[-1]])
        if k == WASH[0]:
            at = np.unique(np.r_[at[np.abs(at - WASH[1]) > 1.25], WASH[1] - 0.95, WASH[1] - 0.8, WASH[1] + 0.8, WASH[1] + 0.95])
        polys, holes, voids, rows = [], [], [], []
        for a in at:
            x, z, bed, half = (float(np.interp(a, s, q[:, e])) for e in range(4))
            d = np.array([np.interp(a, s, t[:, e]) for e in (0, 1)])
            d /= np.hypot(*d)
            n = np.array([-d[1], d[0]])
            j = r.uniform(-1, 1, 10)
            under = any(p - 0.15 < a < e + 0.15 for p, e in spans[k])
            tops = []
            for m in (-1, 1):
                ys = [g(x + n[0] * m * (half + o), z + n[1] * m * (half + o)) for o in (0.02, 0.2, 0.42)]
                rise = 0.02 if under else 0.09 + 0.05 * float(j[m]) - (0.09 if r.random() < 0.16 else 0.0)
                tops.append((max(max(ys[:2]) + rise, bed + 0.3), ys[2]))
            if k == WASH[0] and abs(a - WASH[1]) < 0.9:
                west = 0 if n[0] > 0 else 1
                tops[west] = (bed + 0.13, bed + 0.13)
            if k == 0 and a < STOP + 0.4:
                tops = [(max(t0, SPILL + (0.2 if a > 0.4 else 0.06) + 0.02 * float(j[m])), t1) for m, (t0, t1) in enumerate(tops)]
            (l0, l1), (r0, r1) = tops
            low, (e0, e1, e2) = bed - 0.5, (0.24, 0.22, 0.17) if k == 0 and a < STOP + 0.4 else (0.4, 0.36, 0.3)
            polys.append([(-half - e0 + 0.03 * j[2], low), (-half - e1 + 0.03 * j[3], min(l0, l1) - 0.05), (-half - e2, l0 - 0.02), (-half + 0.015 * j[4], l0 + 0.012 * j[5]), (-half + 0.05 + 0.02 * j[6], bed + 0.07), (0.05 * j[7], bed), (half - 0.05 + 0.02 * j[8], bed + 0.07), (half + 0.015 * j[9], r0 - 0.012 * j[5]), (half + e2, r0 - 0.02), (half + e1 - 0.03 * j[3], min(r0, r1) - 0.05), (half + e0 - 0.03 * j[2], low)])
            high = max(l0, l1, r0, r1) + 0.62
            holes.append([(-half - 0.14, bed - 0.2), (half + 0.14, bed - 0.2), (half + 0.14, high), (-half - 0.14, high)])
            voids.append([(-half + 0.09, bed + 0.1), (0, bed + 0.05), (half - 0.09, bed + 0.1), (half - 0.03, high - 0.1), (-half + 0.03, high - 0.1)])
            rows.append(((x, z), n))
        place = lambda e, p: np.c_[rows[e][0][0] + rows[e][1][0] * p[:, 0], p[:, 1], rows[e][0][1] + rows[e][1][1] * p[:, 0]]
        b.add(sweep(polys, place), dict(side="rubble", top="paving"), "channel")
        landcut(w, sweep(holes, place), "mud")
        hollows.append(sweep(voids, place))
        w.place("drain", f"castle stream {k + 1}", (float(q[0, 0]), float(q[0, 2]), float(q[0, 1])), tuple(map(float, t[0])), (float(q[0, 3]) * 2, 0.6))
    pond(w, b)
    washing(w, b)
    drain(w, b, [(-42.62, -81.6), (-42.66, -82.8), (-43.08, -84.0)], 0.3, 0.2, 0.8, "stream overflow", end=SPILL, grade=0.014)
    b.done()
    crossings_(w)
    stopboard(w)


def stopboard(w):
    b = Build(w, "stream stop board")
    r, g = b.r, w.ground
    q, s, t = brookline(0)
    x, z, bed, half = (float(np.interp(STOP, s, q[:, e])) for e in range(4))
    d = np.array([np.interp(STOP, s, t[:, e]) for e in (0, 1)])
    d /= np.hypot(*d)
    n = np.array([-d[1], d[0]])
    put = lambda p, wear=0: np.array([(x + d[0] * u + n[0] * v, y, z + d[1] * u + n[1] * v) for u, y, v in np.asarray(p, float).reshape(-1, 3)])
    for m in (-1, 1):
        b.add(blockof(put, -0.14, 0.15, bed - 0.4, bed + 1.62 + 0.05 * m, *sorted((m * (half - 0.05), m * (half + 0.24))), r, 0.015), dict(side="dressed", top="step"), "post")
    b.add(beam(put, (0.0, bed + 1.6, -half - 0.3), (0.0, bed + 1.63, half + 0.29), 0.17, 0.15, r, parts=1), "timber", "head beam")
    b.add(blockof(put, -0.04, 0.035, bed + 0.95, bed + 1.56, -half - 0.02, half + 0.02, r, 0.004), "timber", "board")
    for m in (-0.2, 0.22):
        b.add(blockof(put, 0.02, 0.095, bed + 0.98, bed + 1.58, m - 0.05, m + 0.05, r, 0.004), "timber", "board")
    b.done()


def pond(w, b):
    r, g, p = b.r, w.ground, yards.POND
    (x0, z0), (a, c), turn = p["at"], p["size"], p["turn"]
    n = 22
    lop = [float(v) for v in r.uniform(-0.05, 0.05, n)]

    def ring(grow, y, wild=1.0):
        out = []
        for k in range(n):
            f = 2 * math.pi * k / n
            e = (abs(math.cos(f)) ** 2.8 + abs(math.sin(f)) ** 2.8) ** (-1 / 2.8)
            u, v = (a + grow) * e * math.cos(f) * (1 + wild * lop[k]), (c + grow) * e * math.sin(f) * (1 + wild * lop[k])
            x, z = x0 + u * math.cos(turn) + v * math.sin(turn), z0 - u * math.sin(turn) + v * math.cos(turn)
            out.append((x, y if not callable(y) else y(x, z), z))
        return out
    kerb = lambda x, z: max(g(x, z) + 0.05, p["water"] + 0.13)
    b.add(loft([ring(0.42, p["floor"] - 0.45), ring(0.4, lambda x, z: min(g(x, z) - 0.04, kerb(x, z) - 0.05)), ring(0.34, kerb)]), dict(side="rubble", top="paving"), "pond")
    hole = loft([ring(-0.42, p["floor"]), ring(-0.1, p["water"] - 0.1), ring(0.0, p["water"] + 0.9)])
    b.late(hole, dict(side="rubble", bottom="mud"), "pond")
    for k, back, on in ((0, 1.1, 0.55), (1, 0.35, 1.75)):
        q, s, t = brookline(k)
        spots = np.linspace(s[-1] - back, s[-1] + on, 5) if k == 0 else np.linspace(-back, on, 6)
        rows = []
        for m in spots:
            i = min(max(m, 0.0), s[-1])
            x, z, bed, half = (float(np.interp(i, s, q[:, e])) for e in range(4))
            d = np.array([np.interp(i, s, t[:, e]) for e in (0, 1)])
            d /= np.hypot(*d)
            rows.append((x + d[0] * (m - i), z + d[1] * (m - i), bed + 0.012, half - 0.02, d))
        shape = [[(-h, y), (h, y), (h + 0.03, y + 1.3), (-h - 0.03, y + 1.3)] for x, z, y, h, d in rows]
        b.late(sweep(shape, lambda e, p: np.c_[rows[e][0] - rows[e][4][1] * p[:, 0], p[:, 1], rows[e][1] + rows[e][4][0] * p[:, 0]]), dict(side="rubble", bottom="mud"), "pond")
    landcut(w, loft([ring(0.12, p["floor"] - 0.2), ring(0.12, p["water"] + 1.0)]), "mud")
    w.__dict__["hollows"].append(loft([ring(-0.45, p["floor"] + 0.04), ring(-0.14, p["water"] - 0.1), ring(-0.05, p["water"] + 0.85)]))
    for k in range(2):
        L = Local(turned((x0 + 0.55, z0 + c - 0.12 - 0.3 * k), 1.1, 0.42, turn, r, 0.03), 0, 3 + k, 0.01)
        b.after.append((blockof(L, 0, L.U, p["floor"] - 0.3, p["water"] + 0.02 - 0.24 * k, 0, L.V, r, 0.02), "step", "pond step"))
    w.place("drain", "castle pond", (x0, p["water"], z0), (1.0, 0.0), (2 * a, 2 * c))


def washing(w, b):
    k, a = WASH
    r, g = b.r, w.ground
    q, s, t = brookline(k)
    x, z, bed, half = (float(np.interp(a, s, q[:, e])) for e in range(4))
    d = np.array([np.interp(a, s, t[:, e]) for e in (0, 1)])
    d /= np.hypot(*d)
    n = np.array([-d[1], d[0]])
    n = n if n[0] < 0 else -n
    put = lambda p, wear=0: np.array([(x + d[0] * u + n[0] * v, y, z + d[1] * u + n[1] * v) for u, y, v in np.asarray(p, float).reshape(-1, 3)])
    many = 3
    top = float(g(*(np.array([x, z]) + n * (half + 1.35)))) + 0.02
    first = bed + 0.15
    landcut(w, hull(put([(u, y, v) for u in (-0.92, 0.92) for y, v in ((bed - 0.2, half - 0.1), (top + 0.7, half - 0.1), (top - 0.25, half + 1.12), (top + 0.7, half + 1.12))])), "mud")
    for m in range(many + 1):
        y = first + (top - first) * m / many
        v0, v1 = half - 0.04 + 0.34 * m, half + 0.36 + 0.34 * m + (0.1 if m == many else 0)
        b.add(blockof(put, -0.98 - 0.02 * m, 0.98, bed - 0.45, y, v0, v1, r, 0.02), dict(side="step", top="step"), "washing steps")
    for e in (-1, 1):
        u0, u1 = sorted((e * 0.88, e * 1.2))
        side = [(u, y, v) for u in (u0, u1) for v, up in ((half - 0.02, 0.09), (half + 1.3, 0.05)) for y in (bed - 0.4, float(g(*(np.array([x, z]) + d * e * 1.35 + n * v))) + up)]
        b.add(hull(put(side)), dict(side="rubble", top="dressed"), "washing steps")
        m = e * 1.75
        flat = [(m + u, float(g(*(np.array([x, z]) + d * m + n * (half + 0.35)))) + y, half + v) for u in (-0.42, 0.42) for y, v in ((0.1, -0.02), (0.2, 0.66), (-0.3, 0.02), (-0.3, 0.7))]
        b.add(hull(put(flat)), "slab", "washing stone")
    p = put([(0, first, half + 0.3)])[0]
    w.place("stand", "washing steps", tuple(p), tuple(map(float, -n)), (1.7, 1.8))


def crossings_(w):
    for i, (kind, k, a, long) in enumerate(CROSS):
        b = Build(w, f"stream {'footbridge' if kind == 'planks' else 'bridge'} {i + 1}")
        r, g = b.r, w.ground
        q, s, t = brookline(k)

        def spot(at):
            x, z, bed, half = (float(np.interp(at, s, q[:, e])) for e in range(4))
            d = np.array([np.interp(at, s, t[:, e]) for e in (0, 1)])
            d /= np.hypot(*d)
            return np.array([x, z]), d, np.array([-d[1], d[0]]), bed, half
        if kind == "slabs":
            at = a - long / 2
            while at < a + long / 2 - 0.2:
                wide = min(float(r.uniform(0.62, 0.95)), a + long / 2 - at)
                rows = []
                for e in (at - 0.004, at + wide + 0.004):
                    c, d, n, bed, half = spot(e)
                    ends = [half + float(r.uniform(0.36, 0.5)) for _ in (0, 1)]
                    top = [(np.mean if long > 5 else max)([float(g(*(c + n * m * (half + o)))) for o in (0.05, 0.25, 0.45)]) + (0.02 if long > 5 else 0.045) + float(r.uniform(-0.01, 0.014)) for m in (-1, 1)]
                    top = [max(y, bed + (0.44 if long > 5 else 0.59)) for y in top]
                    foot = [min(float(g(*(c + n * m * (h + o)))) for o in (0.0, 0.25)) - 0.1 for m, h in zip((-1, 1), ends)]
                    rows.append((c, n, [(-ends[0], min(foot[0], top[0] - 0.08)), (-half - 0.2, top[0]), (0.0, (top[0] + top[1]) / 2 - 0.012), (half + 0.2, top[1]), (ends[1], min(foot[1], top[1] - 0.08)), (half + 0.12, top[1] - 0.17), (-half - 0.12, top[0] - 0.17)]))
                b.add(sweep([e[2] for e in rows], lambda e, p: np.c_[rows[e][0][0] + rows[e][1][0] * p[:, 0], p[:, 1], rows[e][0][1] + rows[e][1][1] * p[:, 0]]), "slab", "slab")
                at += wide
        else:
            c, d, n, bed, half = spot(a)
            base = [max(float(g(*(c + n * m * (half + 0.2) + d * o))) for o in (-0.5, 0, 0.5)) for m in (-1, 1)]
            put = lambda p, wear=0: np.array([(c[0] + d[0] * u + n[0] * v, y + base[0] + (base[1] - base[0]) * (v + half + 0.2) / (2 * half + 0.4), c[1] + d[1] * u + n[1] * v) for u, y, v in np.asarray(p, float).reshape(-1, 3)])
            for m in (-1, 1):
                b.add(beam(put, (-long / 2 - 0.06, 0.03, m * (half + 0.2)), (long / 2 + 0.06, 0.03, m * (half + 0.2)), 0.2, 0.2, r, parts=1), "timber", "sleeper")
            u = -long / 2
            while u < long / 2 - 0.12:
                wide = min(float(r.uniform(0.24, 0.34)), long / 2 - u)
                e0, e1 = (half + float(r.uniform(0.4, 0.62)) for _ in (0, 1))
                b.add(beam(put, (u + wide / 2, 0.16 + float(r.uniform(-0.008, 0.012)), -e0), (u + wide / 2, 0.16, e1), wide + 0.006, 0.085, r, parts=1), "timber", "planks")
                u += wide
            e = long / 2 - 0.03
            for m in (-1, 1):
                b.add(beam(put, (e, -0.45, m * (half + 0.22)), (e + 0.02, 1.02, m * (half + 0.2)), 0.11, 0.11, r, up=(1, 0, 0), parts=1), "timber", "rail")
            b.add(beam(put, (e + 0.01, 0.98, -half - 0.45), (e + 0.01, 0.95, half + 0.42), 0.09, 0.1, r, parts=2), "timber", "rail")
        b.done()


def more_mill(w, h):
    b, r = h.b, h.r
    y0, zc, yc = h.floor, -37.9, 14.4
    same = lambda q, wear=0: np.asarray(q, float).reshape(-1, 3)
    corner, far = np.array(h.at.spot(h.U, 0.0)), np.array(h.at.spot(h.U, h.V))
    v = float((zc - corner[1]) / (far[1] - corner[1]) * h.V)
    y = yc - y0
    b.cut(blockof(h.at, h.U - 0.9, h.U + 0.3, y - 0.24, y + 0.26, v - 0.24, v + 0.24), dict(side="dressed", top="timber"), "axle hole")
    c = Build(w, "mill wheel")
    q = c.r
    inner = h.at([(h.U - 1.42, y, v)])[0]
    ring = lambda x, rad, n=8, off=0.0: [(x, yc + rad * math.cos(off + 2 * math.pi * k / n), zc + rad * math.sin(off + 2 * math.pi * k / n)) for k in range(n)]
    east = -32.3
    c.add(loft([ring(float(inner[0]), 0.15), ring(east, 0.15)]), "timber", "axle")
    c.add(blockof(h.at, h.U - 0.62, h.U - 0.05, y - 0.27, y - 0.12, v - 0.28, v + 0.28, q, 0.01), "timber", "bearing")
    n, big, small = 24, 2.2, 1.86
    x0, x1 = -33.93, -33.07
    for x in (x0, x1 - 0.075):
        c.add(loft([ring(x, big, n), ring(x + 0.075, big, n)]) - loft([ring(x - 0.1, small, n), ring(x + 0.2, small, n)]), "timber", "wheel")
        for turn in (0.0, math.pi / 2):
            for o in (-0.19, 0.19):
                e, f = np.array([0, math.cos(turn), math.sin(turn)]), np.array([0, -math.sin(turn), math.cos(turn)])
                m = np.array([x + 0.0375, yc, zc]) + f * o
                c.add(beam(same, m - e * (small + 0.12), m + e * (small + 0.12), (0.12, 0.16)[turn > 0], 0.13, q, up=(1, 0, 0), parts=1), "timber", "arms")
    c.add(loft([ring(x0 + 0.05, small + 0.03, n), ring(x1 - 0.05, small + 0.03, n)]) - loft([ring(x0, small - 0.035, n), ring(x1, small - 0.035, n)]), "timber", "wheel")
    for k in range(n):
        f = 2 * math.pi * (k + 0.5) / n
        p = lambda rad, o: np.array([0, yc + rad * math.cos(f + o), zc + rad * math.sin(f + o)])
        c.add(hull([tuple(p(rad, o) + (x, 0, 0)) for x in (x0 + 0.04, x1 - 0.04) for rad, o in ((small, 0.0), (small, 0.035), (big - 0.02, 0.11), (big - 0.02, 0.14))]), "timber", "buckets")
    c.done()
    s = Build(w, "mill race")
    q, g = s.r, w.ground
    s.add(blockof(same, -32.74, -32.12, 11.0, yc - 0.13, zc - 0.62, zc + 0.58, q, 0.05), dict(side="rubble", top="dressed"), "bearing pier")
    s.add(blockof(same, -32.62, -32.22, yc - 0.18, yc - 0.1, zc - 0.3, zc + 0.3, q, 0.01), "timber", "bearing")
    a, e = np.array([-33.5, 17.13, -40.95]), np.array([-33.5, 16.74, zc - 0.32])
    s.add(beam(same, a, e, 0.98, 0.09, None, parts=1), "timber", "flume")
    for m in (-1, 1):
        s.add(beam(same, a + (m * 0.45, 0.2, 0), e + (m * 0.45, 0.2, 0), 0.075, 0.42, None, parts=1), "timber", "flume")
    for f in (0.42, 0.93):
        m = a + (e - a) * f
        s.add(beam(same, m + (-0.62, -0.11, 0), m + (0.62, -0.11, 0), 0.12, 0.14, q, parts=1), "timber", "flume")
    m = a + (e - a) * 0.42
    for x in (-34.36, -32.62):
        s.add(beam(same, (x, 11.3, m[2]), (x, m[1] + 0.02, m[2]), 0.2, 0.2, q, up=(1, 0, 0), parts=2), "timber", "trestle")
    s.add(beam(same, (-34.5, m[1] - 0.22, m[2]), (-32.48, m[1] - 0.22, m[2]), 0.17, 0.2, q, parts=1), "timber", "trestle")
    for x, o in ((-34.36, 0.62), (-32.62, -0.62)):
        s.add(beam(same, (x, m[1] - 0.95, m[2]), (x + o, m[1] - 0.24, m[2]), 0.1, 0.12, q, parts=1), "timber", "trestle")
    s.done()
    u = h.U - 1.42
    disc = lambda u_, rad, n=14: [tuple(h.at([(u_, y + rad * math.cos(2 * math.pi * k / n), v + rad * math.sin(2 * math.pi * k / n))])[0]) for k in range(n)]
    b.add(loft([disc(u - 0.02, 0.66), disc(u + 0.09, 0.66)]), "timber", "face wheel")
    flat = lambda rad, y_, n=12, u_=u - 0.33: [tuple(h.at([(u_ + rad * math.cos(2 * math.pi * k / n), y_, v + rad * math.sin(2 * math.pi * k / n))])[0]) for k in range(n)]
    b.add(loft([flat(0.055, 0.8, 6), flat(0.055, y + 0.75, 6)]), "timber", "spindle")
    b.add(loft([flat(0.2, y - 0.62, 10), flat(0.2, y - 0.36, 10)]), "timber", "lantern")
    b.add(loft([flat(0.47, 0.6, 14), flat(0.47, 0.79, 14)]), "dressed", "bed stone")
    b.add(loft([flat(0.45, 0.8, 14), flat(0.44, 0.97, 14)]), "dressed", "running stone")
    c0 = u - 0.33
    b.add(blockof(h.at, c0 - 0.6, c0 + 0.6, 0.5, 0.61, v - 0.6, v + 0.6, r, 0.01), "timber", "stone frame")
    for m in (-1, 1):
        for f in (-1, 1):
            b.add(beam(h.at, (c0 + m * 0.5, -0.1, v + f * 0.5), (c0 + m * 0.5, 0.55, v + f * 0.5), 0.15, 0.15, r, up=(1, 0, 0), parts=1), "timber", "stone frame")
    b.add(beam(h.at, (c0, y + 0.72, h.room[2] - 0.15), (c0, y + 0.72, v + 1.3), 0.16, 0.18, r, parts=1), "timber", "bridge beam")
    x, z = h.at.spot(c0, v)
    w.place("mill", "castle mill", (x, h.floor + 0.8, z), (0, 0), (0.94, 0.4))
    w.place("mill", "mill wheel", (-33.5, yc, zc), (1.0, 0.0), (4.4, 0.86))


def extras(w):
    privy(w, "west terrace privy", against(2, 3, 4.0, 6.85, 2.4), 3, True, 0.72)
    privy(w, "barracks privy", against(0, 0, 5.35, 8.35, 1.8), 3, True)
    privy(w, "east terrace privy", turned((43.3, -77.95), 3.7, 2.2, 0.12), 4, False)
    b = Build(w, "yard works")
    r = b.r
    vault(w, b, (-23.7, -89.2), 1.8, 1.6, 0.75, (-23.224, 21.69, -88.744), (-0.696, -0.718), "second tower vault")
    pit(w, b, (18.6, -87.75), 2.2, 1.9, 0.02, 1.7, "keep latrine pit", rim=0.18)
    cess(w, b, (-21.65, -69.95), (-1, 0), 1.2, 1.4, 18.4, 19.56, True, "stores chute pit", back=0.3)
    cess(w, b, (22.15, -62.6), (1, 0), 1.25, 1.2, 18.0, None, False, "guard hall chute pit")
    for at in ((-21.8, -78.7), (4.62, -54.95)):
        L = Local(turned(at, 0.95, 0.85, 0.12, r, 0.04), 0, int(r.integers(1, 99)), 0.01)
        y = w.ground(*at)
        b.add(lump(L, [0, 0.5, 0.95], [0, 0.45, 0.85], [0, 1], y - 0.6, lambda u, v: np.array([w.ground(*L.spot(a, c)) for a, c in zip(np.ravel(u), np.ravel(v))]).reshape(np.shape(u)) + 0.04 - 0.03 * (np.asarray(u) == 0.5) * (np.asarray(v) == 0.45), 0.01), "slab", "splash stone")
    pit(w, b, (34.2, -81.6), 1.28, 1.28, 0.1, 0.9, "settling box", rim=0.22)
    g = w.ground
    dry(w, b, [(-39.0, -17.3), (-39.0, -19.4)], 0.85, 0.42, name="muck bay")
    dry(w, b, [(-36.95, -17.3), (-36.95, -19.4)], 0.85, 0.42, name="muck bay")
    heap(b, (-37.95, -18.5), g, 1.75, 2.3, 0.95, "mud", "dung heap", 0.0, 4)
    dry(w, b, [(-34.75, -23.5), (-34.75, -21.9)], 1.15, 0.45, name="horse yard wall")
    dry(w, b, [(-34.75, -18.6), (-34.75, -17.3)], 1.15, 0.45, name="horse yard wall")
    L = Local(turned((-35.75, -17.95), 1.1, 0.75, 0.05, r, 0.03), 0, int(r.integers(1, 99)), 0.01)
    y = w.ground(-35.75, -17.95)
    for u0, top in ((0.0, 0.28), (0.42, 0.56)):
        b.add(lump(L, [u0, 1.1], [0, 0.75], [0, 1], y - 0.4, y + top), "dressed", "mounting block")
    dry(w, b, [(46.9, -16.1), (44.65, -16.0)], 1.05, 0.45, name="dung bay")
    dry(w, b, [(46.5, -12.7), (44.5, -12.6)], 0.95, 0.45, name="dung bay")
    heap(b, (45.6, -14.35), g, 2.4, 2.9, 1.25, "mud", "dung heap", 0.1, 5)
    heap(b, (-40.7, -77.9), g, 2.5, 2.1, 0.8, "mud", "midden", 0.5, 9)
    heap(b, (-39.8, -33.4), g, 1.7, 2.3, 0.6, "rubble", "smithy cinders", 0.3, 12)
    heap(b, (-43.9, -64.2), g, 1.25, 1.6, 0.48, "soil", "oven ash", 0.2, 13)
    heap(b, (26.9, -60.9), g, 2.4, 3.2, 0.75, "rubble", "masons' spoil", 0.1, 7)
    heap(b, (-44.9, -13.55), g, 1.5, 0.9, 0.35, "soil", "joiner's waste", 0.1, 8)
    smallwell(w, b, (-41.05, -53.7), 7.5, "terrace well")
    for wall, index, s0, s1, wide, tall in ((3, 1, 9.1, 11.7, 0.8, 0.4), (6, 5, 5.0, 12.6, 0.8, 0.45), (6, 8, 1.0, 5.6, 0.8, 0.4), (2, 5, 10.4, 13.4, 0.9, 0.4), (0, 2, 1.5, 6.2, 0.7, 0.35)):
        bank(w, b, wall, index, s0, s1, wide, tall)
    founds(w, b, (1.6, -35.95), 4.0, 2.6, 0.12)
    founds(w, b, (-25.4, -51.8), 4.6, 3.4, -0.12)
    founds(w, b, (-32.6, -93.3), 6.6, 3.2, 0.04, "chapel footing")
    for at, U, V, turn in (((-14.8, -31.2), 3.0, 1.6, 0.2), ((-42.2, -62.0), 1.5, 4.0, 0.0), ((36.2, -57.4), 4.0, 2.4, 0.1), ((-6.0, -28.0), 2.4, 3.4, 0.0), ((33.6, -36.6), 1.6, 3.4, 0.0), ((-16.2, -8.4), 1.5, 5.0, 0.05), ((17.2, -7.8), 2.0, 3.0, 0.0), ((-17.6, -93.6), 2.0, 3.6, 0.0), ((41.0, -76.0), 1.4, 3.6, 0.0), ((-43.0, -50.4), 1.4, 3.0, 0.0)):
        patch_(w, b, at, U, V, turn)
    footsoil(w, b)
    corners(w, b)
    for name, side, a, to in (("wash house", "front", 0.75, (-9.6, -32.6)), ("dyer", "front", 5.9, None), ("butcher", "right", 1.6, None)):
        h = HOUSES[name]
        p = h.at.spot(*map(float, h.side(side, a, -0.35)))
        far = h.at.spot(*map(float, h.side(side, a, -1.25)))
        drain(w, b, [p, to or far], 0.22, 0.12, 0.8, f"{name} gutter")
        if to:
            heap(b, to, g, 1.3, 1.1, 0.1, "rubble", f"{name} soakaway", 0.2, 11)
    ends = [trough(w, b, at, long, turn, name) for at, long, turn, name in (((-33.65, -19.4), 2.1, -1.52, "west court trough"), ((43.35, -29.4), 1.8, 1.5, "cow trough"), ((-33.6, -65.6), 1.7, 1.6, "terrace trough"), ((-2.45, -96.6), 1.8, 1.57, "pass trough"), ((27.5, -76.6), 1.9, 0.06, "cistern trough"))]
    conduit(w, b, (-33.6, -20.8), (0, 1), g(-33.65, -19.4) + 0.58, "west court conduit")
    conduit(w, b, (43.3, -28.05), (0, -1), g(43.35, -29.4) + 0.58, "cow trough conduit")
    conduit(w, b, (-33.5, -64.35), (0, -1), g(-33.6, -65.6) + 0.58, "terrace conduit")
    drain(w, b, [ends[0], (-33.3, -17.9), (-32.75, -17.6)], 0.22, 0.1, 0.5, "trough gutter")
    for line, end, name in (([(-43.7, -25.2), (-41.4, -24.9), (-41.35, -20.6), (-41.35, -13.6), (-39.8, -11.7), (-37.4, -11.75), (-34.2, -12.1), (-32.9, -13.0)], 10.76, "west drain"), ([(3.62, -12.3), (3.7, -10.8), (3.72, -9.04)], 10.27, "crown gate channel"), ([(31.62, -7.7), (31.55, -6.6), (31.48, -5.37)], 9.41, "east gate channel")):
        drain(w, b, line, 0.25, 0.14, 1.5, name, end=end, grade=0.006)
    if SINK:
        q = SINK[-1]
        drain(w, b, [q[0], q[1], q[2], q[3], (-43.5, -48.6), (-43.6, -52.5), (-43.4, -55.0)], 0.24, 0.12, 0.9, "kitchen gutter")
        L = Local(turned(q[0], 0.6, 0.6, 0.1), 0, 3, 0.01)
        b.add(lump(L, [0, 0.6], [0, 0.6], [0, 1], lambda u, v: np.full(np.shape(u), g(*q[0]) - 0.4), lambda u, v: np.full(np.shape(u), g(*q[0]) + 0.04)), "slab", "splash stone")
    drain(w, b, [(28.9, -78.0), (29.4, -71), (28.2, -60), (29.6, -57.2), (35.4, -56.9), (39.2, -56.4)], 0.26, 0.15, 1.8, "cistern overflow")
    w.place("drain", "yard works cistern feed", (33.5, g(34.2, -81.6) - 0.55, -81.9), (-1.0, 0.0), (0.16, 0.16))
    h = HOUSES["cider house"]
    p = [h.at(h.on("front", np.array([a]), np.array([-0.45]), np.array([-0.02])))[0] for a in (-0.1, h.U + 0.25)]
    low, high = (0, 1) if np.hypot(p[0][0] - 34.2, p[0][2] + 81.6) < np.hypot(p[1][0] - 34.2, p[1][2] + 81.6) else (1, 0)
    y = min(p[0][1], p[1][1])
    a, c = np.array(p[high]), np.array(p[low])
    a[1], c[1] = y + 0.035, y - 0.035
    same = lambda q, wear=0: np.asarray(q, float).reshape(-1, 3)
    b.add(beam(same, a, c, 0.27, 0.19, None, parts=1), "timber", "roof gutter")
    along = (c - a) / np.linalg.norm(c - a)
    b.cut(beam(same, a + along * 0.08 + (0, 0.08, 0), c + along * 0.3 + (0, 0.08, 0), 0.15, 0.14, None, parts=1), "timber", "roof gutter")
    for m in (0.5, 3.3, h.U - 0.4):
        t = (h.at([(m, 0, -0.4)])[0] - a) @ along
        q = a + along * t
        wall = np.array(h.at([(m, 0, 0.14)])[0])
        out = np.array([q[0] - wall[0], 0, q[2] - wall[2]])
        out /= np.linalg.norm(out)
        wall[1] = q[1] - 0.115
        b.add(beam(same, wall, q + out * 0.1 - (0, 0.115, 0), 0.09, 0.1, None, parts=1), "timber", "roof gutter")
        b.add(beam(same, wall - (0, 0.42, 0), q - (0, 0.15, 0), 0.08, 0.08, None, parts=1), "timber", "roof gutter")
    foot = np.array([34.2, g(34.2, -81.6) + 0.12, -81.6])
    b.add(beam(same, c - along * 0.1 + (0, -0.09, 0), foot, 0.2, 0.17, None, up=(1, 0, 0.3), parts=1), "timber", "roof gutter")
    w.place("spout", "roof gutter to settling box", tuple(foot), tuple(along[[0, 2]]), (0.18, 0.14))
    b.done()
    c = Build(w, "geared haul")
    r = c.r
    at = (22.4, -45.5)
    y = g(*at)
    ring = lambda q, h, n=12: [(at[0] + q * math.cos(k * 2 * math.pi / n), h, at[1] + q * math.sin(k * 2 * math.pi / n)) for k in range(n)]
    c.add(loft([ring(1.5, y - 0.8), ring(1.42, y + 0.16)]), dict(side="rubble", top="paving"), "bed")
    c.add(loft([ring(0.3, y + 0.05), ring(0.24, y + 0.5), ring(0.24, y + 0.85), ring(0.33, y + 1.2)]), "timber", "drum")
    c.add(loft([ring(0.62, y + 0.22), ring(0.62, y + 0.34)]), "timber", "wheel")
    for k in range(2):
        d = np.array([math.cos(0.5 + k * math.pi / 2), 0, math.sin(0.5 + k * math.pi / 2)]) * 1.55
        q = np.array([at[0], y + 1.05 + 0.02 * k, at[1]])
        c.add(beam(same, q - d, q + d, 0.09, 0.09, r, parts=1), "timber", "bars")
    for e in (-0.95, 0.95):
        c.add(beam(same, (at[0] + e, y - 0.6, at[1] + 0.2), (at[0] + e, y + 1.75, at[1] + 0.2), 0.2, 0.22, r, up=(1, 0, 0), parts=1), "timber", "frame")
    c.add(beam(same, (at[0] - 1.2, y + 1.68, at[1] + 0.2), (at[0] + 1.2, y + 1.68, at[1] + 0.2), 0.22, 0.24, r, parts=1), "timber", "frame")
    c.add(beam(same, (at[0], y + 1.1, at[1]), (at[0], y + 1.7, at[1] + 0.1), 0.16, 0.16, None, up=(1, 0, 0), parts=1), "timber", "drum")
    x, z = 3.28, -54.5
    f = g(x, z)
    c.add(box((x, z), 1.6, 1.6, f - 3, f + 0.42, 0.03), dict(side="rubble", top="paving"), "receiving platform")
    top = plan.GATES[8]["sill"]
    c.add(beam(same, (2.38, top + 0.4, -53.9), (2.38, top + 3.0, -53.9), 0.2, 0.2, r, up=(1, 0, 0), parts=1), "timber", "jib")
    c.add(beam(same, (1.9, top + 2.86, -53.9), (3.8, top + 2.96, -54.2), 0.17, 0.2, r, parts=1), "timber", "jib")
    c.add(beam(same, (2.38, top + 1.75, -53.9), (3.2, top + 2.84, -54.05), 0.12, 0.13, r, parts=1), "timber", "jib")
    c.done()
    for what, name, x, y, z, fx, fz, wide, tall, part in list(w.places):
        if what == "door" and part == w.part and y - g(x + fx * 0.9, z + fz * 0.9) < 0.6 and wide < 2.3:
            m = np.array([x + fx * 0.85, z + fz * 0.85])
            s = np.array([-fz, fx])
            pts = []
            lop = b.r.uniform(0, 1, 4)
            for q, h_ in ((1.35, 0.6), (1.35, 0.03), (0.75, -0.02), (0.35, -0.05)):
                for k in range(8):
                    a = k * math.pi / 4
                    e = m + s * (wide * (0.55 + lop[k % 4] * 0.2) * q * math.cos(a)) + np.array([fx, fz]) * ((0.62 + lop[(k + 1) % 4] * 0.35) * q * math.sin(a))
                    pts.append((e[0], g(*e) + h_, e[1]))
            landcut(w, hull(pts), "mud")


def channels(w):
    whole = Manifold.batch_boolean(w.hollows, m3.OpType.Add).as_original()
    for q in w.items:
        if q["part"] == "wards" and q["op"] == "add" and q["owners"] and any(n.startswith((PLACE + "paving", PLACE + "drains upper", PLACE + "yard works", PLACE + "gate yards")) for _, n in q["owners"].values()):
            q["owners"][whole.original_id()] = ("paving", PLACE + "channel")
            q["solid"] = q["solid"] - whole


def build(w):
    only = os.environ.get("WARD_ONLY", "").split(",")
    for part in (smithy, stable, barracks, brewhouse, workshop, armoury, woodstore, hay, lower_corner, well, spring, bakehouse, kitchen, garden, storehouse, granary, cistern, chapelyard, passlodge, town, dovecote, brook, extras, retaining, keepstair, gateyards, ground):
        if only != [""] and part.__name__ not in only:
            continue
        t, was = time.time(), len(w.items)
        part(w)
        if os.environ.get("WARD_TALK"):
            n = sum(q["solid"].num_tri() for q in w.items[was:] if q["op"] == "add")
            print(f"{part.__name__:14s} {time.time() - t:5.1f} s {n:7d}")
    if getattr(w, "hollows", None):
        channels(w)
    rampway.build(w)
    if os.environ.get("WARD_TALK"):
        try:
            import wardclash
            wardclash.run(w)
        except Exception as e:
            print("check failed:", repr(e))
        json.dump(FEET, open("Build/Form/try/town.json", "w"))

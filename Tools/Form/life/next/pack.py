import concurrent.futures, importlib, json, math, os, sys, time
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
for q in (HERE, HERE[:HERE.index("Tools/Form") + 10]):
    if q not in sys.path:
        sys.path.insert(0, q)
import kit

PAGE = 16384
MADE = ("stores", "carts", "timber", "works", "defence", "built", "rooms")
CREASE = math.cos(math.radians(38))
CELL = 16.0


def shapes():
    for m in MADE:
        importlib.import_module(m)
    import use
    use.settle()
    return [(n, v) for n, q in kit.SHAPES.items() if "base" not in q for v in q["use"]]


def corners(p, f, stuff):
    a, b, c = p[f[:, 0]], p[f[:, 1]], p[f[:, 2]]
    m = np.cross(b - a, c - a)
    long = np.linalg.norm(m, axis=1)
    unit = m / np.maximum(long, 1e-12)[:, None]
    by = [[] for _ in range(len(p))]
    for k, t in enumerate(f):
        for i in range(3):
            by[t[i]].append((k, i))
    at, normal, what, new = [], [], [], np.zeros_like(f)
    for v, faces in enumerate(by):
        sets = []
        for k, i in sorted(faces, key=lambda q: -long[q[0]]):
            for q in sets:
                if q[1] == stuff[k] and q[0] @ unit[k] > CREASE * np.linalg.norm(q[0]):
                    q[0] += m[k]
                    q[2].append((k, i))
                    break
            else:
                sets.append([m[k].copy() + unit[k] * 1e-12, stuff[k], [(k, i)]])
        for q in sets:
            for k, i in q[2]:
                new[k, i] = len(at)
            at.append(v)
            normal.append(q[0] / max(1e-15, np.linalg.norm(q[0])))
            what.append(q[1])
    return np.array(at), np.array(normal), np.array(what, np.uint8), new


def shade(solid, p, n, rays=20):
    i = np.arange(rays) + 0.5
    up = 1 - i / rays
    ring = i * 2.39996
    d = np.c_[np.cos(ring) * np.sqrt(1 - up ** 2), up, np.sin(ring) * np.sqrt(1 - up ** 2)]
    size = float(np.linalg.norm(np.ptp(p, axis=0)))
    reach = min(size, 1.4)
    out = np.zeros(len(p))
    low = p[:, 1].min()
    for k in range(len(p)):
        t = d @ n[k]
        w = np.maximum(t, 0)
        if w.sum() < 1e-6:
            out[k] = 0.35 if p[k, 1] > low + 0.03 else 0.0
            continue
        o = p[k] + n[k] * 0.004
        got = 0.0
        for q, g in zip(d, w):
            if g > 0:
                h = solid.ray_cast(tuple(o), tuple(o + q * reach))
                got += g * (np.linalg.norm(np.array(h[0].position) - o) / reach if h else 1.0)
        out[k] = got / w.sum()
    return out


def octa(n):
    n = n / np.abs(n).sum(1)[:, None]
    q = n[:, [0, 2]].copy()
    low = n[:, 1] < 0
    s = np.where(q >= 0, 1.0, -1.0)
    q[low] = ((1 - np.abs(q[:, ::-1])) * s)[low]
    return np.round(q * 32767).astype("<i2")


def one(what):
    import levels
    from scipy.spatial import cKDTree
    shapes()
    name, v = what
    q = levels.levels(name, v)
    solid = kit.make(name, v, kit.NEAR)["solid"]
    lo = np.min([w["p"].min(0) for w in q["levels"]], 0) - 1e-4
    hi = np.max([w["p"].max(0) for w in q["levels"]], 0) + 1e-4
    parts, table, base = [], [], 0
    for w in q["levels"]:
        at, n, m, f = corners(w["p"], w["f"], w["stuff"])
        parts.append(dict(at=at, n=n, m=m, f=f + base, p=w["p"][at], to=w["to"], base=base))
        base += len(at)
    rows = np.zeros(base, np.dtype([("p", "<i2", 3), ("m", "u1"), ("a", "u1"), ("n", "<i2", 2), ("to", "<u2"), ("free", "<u2")]))
    index = []
    for k, w in enumerate(parts):
        s = slice(w["base"], w["base"] + len(w["at"]))
        rows["p"][s] = np.round((w["p"] - lo) / (hi - lo) * 65534 - 32767)
        rows["m"][s] = w["m"]
        rows["a"][s] = np.round(np.clip(shade(solid, w["p"], w["n"]), 0, 1) * 255)
        rows["n"][s] = octa(w["n"])
        rows["to"][s] = 65535
        if k < 2:
            nxt = parts[k + 1]
            first = {}
            for i, a in enumerate(nxt["at"]):
                first.setdefault(int(a), []).append(i)
            for i, a in enumerate(w["at"]):
                t = w["to"][a]
                if t >= 0 and int(t) in first:
                    pick = max(first[int(t)], key=lambda j: nxt["n"][j] @ w["n"][i])
                    rows["to"][w["base"] + i] = nxt["base"] + pick
        index.append(w["f"].astype("<u2").ravel())
    return dict(name=name, variant=v, lo=lo, hi=hi, rows=rows, index=index, err=[w["err"] for w in q["levels"]], count=[len(w["f"]) for w in q["levels"]], like=q["like"], size=q["size"], solid=None)


def safe(what):
    try:
        return one(what)
    except Exception as e:
        import traceback
        return dict(name=what[0], variant=what[1], bad=repr(e)[:160] + " " + traceback.format_exc()[-260:].replace("\n", " | "))


def pages(f, data):
    at = f.tell()
    if at % PAGE:
        f.write(b"\0" * (PAGE - at % PAGE))
    at = f.tell()
    f.write(data)
    return at, len(data)


def quat(M):
    R = M / np.linalg.norm(M[:, 0])
    t = np.trace(R)
    if t > 0:
        s = math.sqrt(t + 1) * 2
        q = np.array([(R[2, 1] - R[1, 2]) / s, (R[0, 2] - R[2, 0]) / s, (R[1, 0] - R[0, 1]) / s, s / 4])
    else:
        i = int(np.argmax(np.diag(R)))
        j, k = (i + 1) % 3, (i + 2) % 3
        s = math.sqrt(max(1e-12, 1 + R[i, i] - R[j, j] - R[k, k])) * 2
        q = np.zeros(4)
        q[i], q[j], q[k], q[3] = s / 4, (R[j, i] + R[i, j]) / s, (R[k, i] + R[i, k]) / s, (R[k, j] - R[j, k]) / s
    return q / np.linalg.norm(q)


def stamp():
    import hashlib
    h = hashlib.sha256()
    for n in ("kit", "levels", "pack", "use", *MADE):
        h.update(open(os.path.join(HERE, n + ".py"), "rb").read())
    return h.hexdigest()[:16]


def bake(folder, workers=4):
    path = os.path.join(folder, f"shapes-{stamp()}.npy")
    if os.path.exists(path):
        return list(np.load(path, allow_pickle=True))
    todo = shapes()
    t = time.time()
    with concurrent.futures.ProcessPoolExecutor(workers) as pool:
        made = []
        for q in pool.map(safe, todo, chunksize=2):
            made.append(q)
            if len(made) % 25 == 0:
                print(len(made), "of", len(todo), f"{time.time() - t:.0f} s", flush=True)
    bad = [q for q in made if "bad" in q]
    for q in bad:
        print("BAD", q["name"], q["variant"], q["bad"], flush=True)
    if bad:
        raise SystemExit(f"{len(bad)} shapes have no levels")
    os.makedirs(folder, exist_ok=True)
    np.save(path, np.array(made, object), allow_pickle=True)
    print(f"{len(made)} shapes in three levels, {time.time() - t:.0f} s")
    return made


def table(made, path):
    with open(path, "w") as f:
        f.write(f"{'shape':20s} {'size x y z, metres':>22s} {'near':>5s} {'mid':>4s} {'far':>4s} {'mid err':>8s} {'far err':>8s}  likeness\n")
        for q in sorted(made, key=lambda q: q["name"]):
            size = " ".join("%.2f" % v for v in q["hi"] - q["lo"])
            f.write(f"{q['name'] + '/' + str(q['variant']):20s} {size:>22s} {q['count'][0]:5d} {q['count'][1]:4d} {q['count'][2]:4d} {q['err'][1]:8.3f} {q['err'][2]:8.3f}  {q['like']}\n")


def write(y, made, path):
    order = {(q["name"], q["variant"]): i for i, q in enumerate(made)}
    puts = [q for q in y.puts if q is not None]
    inside = np.array([bool(y.groups[q.group].get("inside")) if q.group is not None else False for q in puts])
    rooms = sorted({y.groups[q.group]["inside"] for q, i in zip(puts, inside) if i})
    room = {n: i for i, n in enumerate(rooms)}
    keys = []
    for q, i in zip(puts, inside):
        c = q.poly.mean(0)
        keys.append((1, room[y.groups[q.group]["inside"]], 0, order[q.form.base, q.form.variant]) if i else (0, int(math.floor(c[0] / CELL)), int(math.floor(c[1] / CELL)), order[q.form.base, q.form.variant]))
    turn = sorted(range(len(puts)), key=lambda k: keys[k])
    spot = {puts[k].index: n for n, k in enumerate(turn)}
    rows = np.zeros(len(puts), np.dtype([("p", "<f4", 3), ("q", "<i2", 4), ("size", "<f2"), ("shape", "<u2"), ("group", "<u2"), ("flags", "<u2"), ("tint", "u1"), ("age", "u1"), ("sky", "u1"), ("moon", "u1")]))
    assert rows.dtype.itemsize == 32
    cells, last = [], None
    r = kit.seeded("pack")
    ring = np.arange(16) + 0.5
    up = 1 - ring / 16 * 0.95
    rays = np.c_[np.cos(ring * 2.39996) * np.sqrt(1 - up ** 2), up, np.sin(ring * 2.39996) * np.sqrt(1 - up ** 2)]
    for n, k in enumerate(turn):
        q = puts[k]
        M, o = q.M @ q.form.R, q.o + q.M @ q.form.t
        f = kit.SHAPES[q.form.name]
        rows["p"][n] = o
        rows["q"][n] = np.round(quat(M) * 32767)
        rows["size"][n] = np.linalg.norm(M[:, 0])
        rows["shape"][n] = order[q.form.base, q.form.variant]
        high = q.y1 - q.y0
        owner = n
        if high < 0.25:
            c = q.poly.mean(0)
            near = [w for w in y.about(c[0], c[1], 1.6) if w.y1 - w.y0 >= 0.25 and abs(w.y0 - q.y0) < 1.2]
            if near:
                owner = spot[min(near, key=lambda w: np.hypot(*(w.poly.mean(0) - c))).index]
        rows["group"][n] = owner
        burns = f.get("breaks", "") and any(w in f["breaks"] for w in ("board", "cloth", "stave", "splinter", "wicker", "straw", "pole", "spoke", "beam"))
        rows["flags"][n] = (1 if inside[k] else 0) | (2 if high > 0.12 else 0) | (4 if burns else 0) | (8 if f.get("weight", 20) <= 180 else 0)
        rows["tint"][n], rows["age"][n] = r.integers(0, 256), int(np.clip(r.normal(120, 50), 0, 255))
        c = np.array([*q.poly.mean(0)])
        eye = np.array([c[0], q.y1 + 0.05, c[1]])
        rows["sky"][n] = round(255 * np.mean([not y.whole.ray_cast(tuple(eye), tuple(eye + d * 40)) for d in rays]))
        rows["moon"][n] = 255
        box = np.r_[q.poly.min(0), q.poly.max(0)]
        lo, hi = np.array([box[0], q.y0, box[1]]), np.array([box[2], q.y1, box[3]])
        if keys[k][:3] != last:
            cells.append([lo, hi, n, 0, keys[k][1] if inside[k] else -1])
            last = keys[k][:3]
        cell = cells[-1]
        cell[0], cell[1], cell[3] = np.minimum(cell[0], lo), np.maximum(cell[1], hi), cell[3] + 1
    shape_rows = np.zeros(len(made), np.dtype([("lo", "<f4", 3), ("radius", "<f4"), ("hi", "<f4", 3), ("base", "<u4"), ("level", [("start", "<u4"), ("count", "<u4"), ("err", "<f4")], 3), ("free", "<u4", 3)]))
    vertex, index, nv, ni = [], [], 0, 0
    for i, q in enumerate(made):
        shape_rows["lo"][i], shape_rows["hi"][i] = q["lo"], q["hi"]
        shape_rows["radius"][i], shape_rows["base"][i] = np.linalg.norm(q["hi"] - q["lo"]) / 2, nv
        vertex.append(q["rows"])
        nv += len(q["rows"])
        for k in range(3):
            shape_rows["level"][i][k] = ni, len(q["index"][k]), q["err"][k]
            index.append(q["index"][k])
            ni += len(q["index"][k])
    cell_rows = np.zeros(len(cells), np.dtype([("lo", "<f4", 3), ("start", "<u4"), ("hi", "<f4", 3), ("count", "<u4"), ("room", "<i4"), ("free", "<u4", 3)]))
    for i, c in enumerate(cells):
        cell_rows[i] = c[0], c[2], c[1], c[3], c[4], (0, 0, 0)
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path + ".new", "wb") as f:
        f.write(b"\0" * PAGE)
        blocks = [pages(f, a.tobytes()) for a in (shape_rows, cell_rows, rows, np.concatenate(vertex), np.concatenate(index))]
        f.seek(0)
        f.write(b"LIFE" + np.array([1, len(made), len(cells), len(rows), nv, ni, 0], "<u4").tobytes() + np.array(blocks, "<u8").tobytes())
        size = f.seek(0, 2)
    os.replace(path + ".new", path)
    json.dump(dict(shapes=[f"{q['name']}/{q['variant']}" for q in made], stuff=kit.STUFF, rooms=rooms, flags=dict(indoors=1, shadow=2, burns=4, moves=8)), open(path[:-4] + ".json", "w"), indent=0)
    c = np.array([q["count"] for q in made])
    n = np.bincount(rows["shape"], minlength=len(made))
    print(f"{path}: {size / 1e6:.1f} MB, {len(made)} shapes, {len(rows)} copies, {len(cells)} cells, triangles near {int(c[:, 0] @ n)}, middle {int(c[:, 1] @ n)}, far {int(c[:, 2] @ n)}")


if __name__ == "__main__":
    table(bake(sys.argv[1]), sys.argv[2])

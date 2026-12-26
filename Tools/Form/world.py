import hashlib, importlib, importlib.util, json, math, os, sys, time
import numpy as np
import manifold3d as m3
from manifold3d import Manifold, Mesh
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import plan
ROOT = os.environ.get("FORM_ROOT", os.path.join(HERE, "../../Build/Form"))
LAND = ["cliff", "slab", "broken", "boulders", "coarse_scree", "fine_scree", "gravel", "soil", "turf", "brush", "forest", "mud", "bog", "road", "bed_shallow", "bed_deep", "snow", "cut"]
KINDS = LAND + ["wall_face", "lower_course", "wall_top", "paving", "step", "roof", "timber", "opening", "block", "dressed", "rubble", "lead", "thatch"]
HOLLOW = os.environ.get("HOLLOW", "towers,keep,gates").split(",")
PARTS = ["crag", "curtain", "gates", "towers", "keep", "wards", "farm", "blocks", "places"]

class Ground:
    def __init__(self, folder=None):
        folder = folder or os.path.join(ROOT, "now")
        self.h = np.fromfile(os.path.join(folder, "inner.f32"), "<f4").reshape(1153, 1025).astype(float)
        top = os.path.join(folder, "top.f32"); self.top = np.fromfile(top, "<f4").reshape(2305, 2049).astype(float) if os.path.exists(top) and os.path.getmtime(top) >= os.path.getmtime(os.path.join(folder, "inner.f32")) else None
        hard = os.path.join(folder, "inner-hard.u8")
        self.hard = np.fromfile(hard, "u1").reshape(1153, 1025) / 255.0 if os.path.exists(hard) else np.zeros(self.h.shape)
    def __call__(self, x, z): return self.read(x, z, self.h, 2) if self.top is None else self.read(x, z, self.top, 4)
    def smooth(self, x, z): return self.read(x, z, self.h, 2)
    def read(self, x, z, h, k):
        u, v = (np.asarray(x, float) + 256) * k, (np.asarray(z, float) + 312) * k
        u, v = np.clip(u, 0, h.shape[1] - 1.001), np.clip(v, 0, h.shape[0] - 1.001)
        i, j = u.astype(int), v.astype(int); a, b = u - i, v - j
        r = (h[j, i] * (1 - a) + h[j, i + 1] * a) * (1 - b) + (h[j + 1, i] * (1 - a) + h[j + 1, i + 1] * a) * b
        return float(r) if np.ndim(r) == 0 else r
    def normal(self, x, z, e=0.5):
        n = np.array([self.smooth(x - e, z) - self.smooth(x + e, z), 2 * e, self.smooth(x, z - e) - self.smooth(x, z + e)]); return n / np.linalg.norm(n)
    def lowest(self, points): return min(self(x, z) for x, z in points)
    def highest(self, points): return max(self(x, z) for x, z in points)

class Leg:
    def __init__(self, wall, index):
        w = plan.WALLS[wall]; self.wall, self.index, self.thick, self.ring = wall, index, w["thick"], w["ring"]
        self.a, self.b, self.walk = np.array(w["line"][index], float), np.array(w["line"][index + 1], float), w["walk"][index]
        self.length = float(np.hypot(*(self.b - self.a))); self.along = (self.b - self.a) / self.length
        n = np.array([-self.along[1], self.along[0]]); c = np.array([0.0, -71.0]) if self.ring == "keep" else np.array([0.0, -50.0])
        side = {"south": np.array([0, 1.0]), "north": np.array([0, -1.0]), "west": np.array([-1.0, 0]), "east": np.array([1.0, 0])}[w["side"]]
        self.out = n if n @ side > 0 else -n
        self.gates = [g for g, q in plan.GATES.items() if q["wall"] == wall and q["leg"] == index]
    def at(self, s, side=0.0): return self.a + self.along * s + self.out * side

def legs(wall): return [Leg(wall, i) for i in range(len(plan.WALLS[wall]["line"]) - 1)]

class World:
    def __init__(self, ground=None):
        self.ground, self.items, self.places, self.copies, self.ways, self.tables, self.part = ground or Ground(), [], [], [], [], {}, "none"
    def rng(self, name="", seed=1): return np.random.default_rng(int.from_bytes(hashlib.sha256(f"{seed}/{self.part}/{name}".encode()).digest()[:8], "little"))
    def add(self, solid, kind=None, piece=None, owners=None): self.items.append(dict(op="add", solid=solid, kind=kind, piece=piece or "mixed", part=self.part, scope="own", owners=owners))
    def cut(self, solid, kind, piece, scope="own"):
        assert scope in ("own", "built", "all", "rest", "land"); self.items.append(dict(op="cut", solid=solid, kind=kind, piece=piece, part=self.part, scope=scope))
    def place(self, what, name, at, face=(0, 0), size=(1, 2)): self.places.append((what, name.replace(" ", "_"), *map(float, at), *map(float, face), *map(float, size), self.part))
    def way(self, name, points): self.ways.append((name.replace(" ", "_"), self.part, [tuple(map(float, q)) for q in points]))
    def clear(self, name, points, width=0.85, height=2.0, lift=0.03, scope="built", kind="opening", piece=None):
        q = [np.array(v, float) for v in points]; out = []
        for a, b in zip(q, q[1:]):
            d = np.array([b[0] - a[0], b[2] - a[2]]); l = np.hypot(*d); d = d / l if l > 1e-6 else np.array([1.0, 0]); n = np.array([-d[1], d[0]]) * width / 2; e = d * 0.02
            out.append(hull([(p[0] + s * n[0] + k * e[0], p[1] + y, p[2] + s * n[1] + k * e[1]) for p, k in ((a, -1), (b, 1)) for s in (-1, 1) for y in (lift, height)]))
        for p in q[1:-1]: out.append(round_((p[0], p[2]), width / 2, p[1] + lift, p[1] + height, sides=12))
        self.cut(Manifold.batch_boolean(out, m3.OpType.Add), kind, piece or name, scope); self.way(name, points)
    def door(self, name, at, face=(0, 0), size=(0.9, 2.0), bar=0, body="man"): self.place("door", name, at, face, size); self.tables.setdefault("doors", {})[name.replace(" ", "_")] = dict(bar=bar, body=body, part=self.part)
    def room(self, name, floor, size, height, men=0): self.place("room", name, floor, (0, 0), size); self.tables.setdefault("rooms", {})[name.replace(" ", "_")] = dict(height=height, men=men, part=self.part)
    def copy(self, name, solid, kind, frames): self.copies.append(dict(name=name, solid=solid, kind=kind, frames=frames, part=self.part))

def solid(points, faces):
    m = Manifold(Mesh(np.asarray(points, np.float32), np.asarray(faces, np.uint32)))
    if m.volume() < 0: m = Manifold(Mesh(np.asarray(points, np.float32), np.asarray(faces, np.uint32)[:, ::-1].copy()))
    return m
def loft(rings):
    n = len(rings[0]); p = [q for r in rings for q in r]; f = []
    for k in range(len(rings) - 1):
        for i in range(n):
            a, b, c, d = k * n + i, k * n + (i + 1) % n, (k + 1) * n + (i + 1) % n, (k + 1) * n + i; f += [(a, b, c), (a, c, d)]
    flat = lambda r, base: [(base + i, base + j, base + k) for i, j, k in fan([(q[0], q[2]) for q in r])]
    top = (len(rings) - 1) * n; low = flat(rings[0], 0); high = flat(rings[-1], top)
    f += [(a, c, b) for a, b, c in low] + high
    return solid(p, f)
CAPS = [0, []]
def fan(poly):
    q = np.asarray(poly, np.float64); n = len(q); turn = np.sum(q[:, 0] * np.roll(q[:, 1], -1) - np.roll(q[:, 0], -1) * q[:, 1]) / 2
    t = [tuple(int(v) for v in r) for r in m3.triangulate([q])] if turn >= 0 else [(n - 1 - int(a), n - 1 - int(c), n - 1 - int(b)) for a, b, c in m3.triangulate([q[::-1]])]
    a = np.array(t).reshape(-1, 3); a = np.abs((q[a[:, 1], 0] - q[a[:, 0], 0]) * (q[a[:, 2], 1] - q[a[:, 0], 1]) - (q[a[:, 1], 1] - q[a[:, 0], 1]) * (q[a[:, 2], 0] - q[a[:, 0], 0])).sum() / 2; CAPS[0] += 1
    if abs(a - abs(turn)) > 0.01 * abs(turn) + 1e-4: CAPS[1].append((round(float(a), 2), round(float(abs(turn)), 2), np.round(q.mean(0), 1).tolist()))
    return t
def prism(poly, low, high, top=None):
    poly = [tuple(p) for p in poly]
    if sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(poly, poly[1:] + poly[:1])) < 0: poly = poly[::-1]; top = [tuple(p) for p in top][::-1] if top is not None else None
    lo = low if callable(low) else (lambda x, z: low); hi = high if callable(high) else (lambda x, z: high)
    return loft([[(x, lo(x, z), z) for x, z in poly], [(x, hi(x, z), z) for x, z in (top or poly)]])
def rect(at, width, depth, turn=0.0):
    c, s = math.cos(turn), math.sin(turn); return [(at[0] + u * c + v * s, at[1] - u * s + v * c) for u, v in [(-width / 2, -depth / 2), (width / 2, -depth / 2), (width / 2, depth / 2), (-width / 2, depth / 2)]]
def box(at, width, depth, low, high, turn=0.0): return prism(rect(at, width, depth, turn), low, high)
def round_(at, radius, low, high, top_radius=None, sides=20, turn=0.0):
    ring = lambda r: [(at[0] + r * math.cos(turn + 2 * math.pi * k / sides), at[1] + r * math.sin(turn + 2 * math.pi * k / sides)) for k in range(sides)]
    return prism(ring(radius), low, high, ring(top_radius if top_radius is not None else radius))
def slab(leg, s0, s1, low, high, inner, outer, top_inner=None, top_outer=None):
    q = lambda i, o: [leg.at(s0, i), leg.at(s1, i), leg.at(s1, o), leg.at(s0, o)]
    return prism(q(inner, outer), low, high, q(inner if top_inner is None else top_inner, outer if top_outer is None else top_outer))
def arch(at, face, width, height, depth, sill, rise=None, sides=8):
    f = np.array(face, float); f /= np.hypot(*f); r = np.array([f[1], -f[0]]); rise = width / 2 if rise is None else rise; half = width / 2
    shape = [(-half, 0), (half, 0), (half, height - rise)] + [(half * math.cos(math.pi * k / sides), height - rise + rise * math.sin(math.pi * k / sides)) for k in range(1, sides)] + [(-half, height - rise)]
    ring = lambda d: [(at[0] + r[0] * u + f[0] * d, sill + v, at[1] + r[1] * u + f[1] * d) for u, v in shape]
    n = len(shape); a, b = ring(-depth / 2), ring(depth / 2); faces = []
    for i in range(n): faces += [(i, (i + 1) % n, n + (i + 1) % n), (i, n + (i + 1) % n, n + i)]
    faces += [(0, k + 1, k) for k in range(1, n - 1)] + [(n, n + k, n + k + 1) for k in range(1, n - 1)]
    return solid(a + b, faces)
def hull(points): return Manifold.hull_points(np.asarray(points, np.float32))

def patch(ground, x0, x1, z0, z1, step=1.0, floor=-60.0):
    xs, zs = np.arange(x0, x1 + 1e-6, step), np.arange(z0, z1 + 1e-6, step); X, Z = np.meshgrid(xs, zs); Y = ground(X, Z); w, d = len(xs), len(zs)
    top = np.c_[X.ravel(), Y.ravel(), Z.ravel()]; i = (np.arange(d - 1)[:, None] * w + np.arange(w - 1)[None]).ravel()
    f = np.r_[np.c_[i, i + w, i + 1], np.c_[i + 1, i + w, i + w + 1]]
    rim = np.r_[np.arange(w), np.arange(1, d) * w + w - 1, (d - 1) * w + np.arange(w - 2, -1, -1), np.arange(d - 2, 0, -1) * w]
    n = len(top); low = np.c_[top[rim][:, 0], np.full(len(rim), floor), top[rim][:, 2]]; k = len(rim); a, b = np.arange(k), (np.arange(k) + 1) % k
    f = np.r_[f, np.c_[rim[a], rim[b], n + a], np.c_[rim[b], n + b, n + a], np.c_[n + a, n + b, np.full(k, n + k)]]
    return solid(np.r_[top, low, [[(x0 + x1) / 2, floor, (z0 + z1) / 2]]], f)

def build(names, world, home=HERE, only=None):
    for name in names:
        world.part = name; spec = importlib.util.spec_from_file_location("part_" + name, os.path.join(home, "parts", name + ".py"))
        if not os.path.exists(spec.origin): print("no file for", name); continue
        module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module); t = time.time(); n = len(world.items); module.build(world, only) if only else module.build(world); world.tables.update({name: module.table(world)} if hasattr(module, "table") else {})
        bad = [(i["piece"], i["solid"].status().name) for i in world.items[n:] if i["solid"].is_empty() or i["solid"].volume() <= 0]
        if CAPS[1]: print(f"{name}: {len(CAPS[1])} of {CAPS[0]} caps cover more than their outline:", CAPS[1][:12])
        print(f"{name}: {len(world.items) - n} solids, {sum(i['solid'].num_tri() for i in world.items[n:])} triangles, {time.time() - t:.1f} s", "EMPTY OR INSIDE OUT: %s" % bad[:8] if bad else "")
    return world

def join(world, land, land_id=None):
    owner, tags = {}, ["none"]; index = {"none": 0}
    def tag_of(part, piece):
        t = f"{part}:{piece}"
        if t not in index: index[t] = len(tags); tags.append(t)
        return index[t]
    def tagged(i):
        if i.get("owners"):
            for o, (kind, piece) in i["owners"].items(): owner[o] = (kind, tag_of(i["part"], piece))
            lost = {int(o) for o in i["solid"].to_mesh64().run_original_id} - {int(o) for o in i["owners"]}
            if lost: raise SystemExit(f"STOP: {i['part']}:{i['piece']} has {len(lost)} groups of faces nobody owns: {sorted(lost)[:8]}")
            return i["solid"]
        s = i["solid"].as_original(); owner[s.original_id()] = (i["kind"], tag_of(i["part"], i["piece"])); return s
    ground_id = land_id if land_id is not None else land.original_id() if land is not None else -1
    if land is not None and ground_id < 0: land = land.as_original(); ground_id = land.original_id()
    U = lambda l: Manifold.batch_boolean(l, m3.OpType.Add) if l else Manifold()
    shaped, rest, soft, hollow, order = [], [], [], [], list(dict.fromkeys(i["part"] for i in world.items))
    def stony(i):
        k = i["kind"]; k = k.get("side") if isinstance(k, dict) else k
        return not i.get("owners") and k in ("wall_face", "lower_course", "wall_top", "rubble", "paving")
    for part in order:
        mine = [i for i in world.items if i["part"] == part]; own = [tagged(i) for i in mine if i["op"] == "cut" and i["scope"] == "own"]; c = U(own)
        s = U([tagged(i) for i in mine if i["op"] == "add" and stony(i)]); t = U([tagged(i) for i in mine if i["op"] == "add" and not stony(i)])
        if own: s, t = s - c, t - c
        for i in mine:
            if i["op"] == "cut" and i["scope"] in ("built", "all", "land"): i["_cut"] = tagged(i)
        shaped.append(s); soft.append(t); rest.append(U([tagged(i) for i in mine if i["op"] == "cut" and i["scope"] == "rest"]))
        inner = [i for i in mine if i["op"] == "cut" and i["scope"] == "own" and i["solid"].volume() < 160 and i["solid"].bounding_box()[4] - i["solid"].bounding_box()[1] < 26] if part in HOLLOW and not any(i["scope"] == "rest" for i in mine if i["op"] == "cut") else []
        hollow.append(U([tagged(i) for i in inner]) if inner else None)
    for k, h in enumerate(hollow):
        if h is None: continue
        for j in range(len(shaped)):
            if j == k or shaped[j].is_empty(): continue
            lost = shaped[j] ^ h; gone = sorted((q for q in lost.decompose() if q.volume() > 0.4), key=lambda q: -q.volume()) if not lost.is_empty() else []
            if gone: print(f"hollows of {order[k]} take {lost.volume():.1f} m3 of {order[j]}:", ", ".join(f"{q.volume():.1f} at {[round((q.bounding_box()[n] + q.bounding_box()[n + 3]) / 2, 1) for n in range(3)]}" for q in gone[:10]))
            shaped[j] = shaped[j] - h
    shaped = [s + t if not t.is_empty() else s for s, t in zip(shaped, soft)]
    for k, r in enumerate(rest):
        if not r.is_empty(): shaped = [s if j == k else s - r for j, s in enumerate(shaped)]
    caves = [i["_cut"] for i in world.items if "_cut" in i and i["scope"] == "land" and i["part"] in ("places", "towers")]
    if caves and "crag" in order:
        k = order.index("crag"); c = U(caves); lost = shaped[k] ^ c; gone = sorted((q for q in lost.decompose() if q.volume() > 0.2), key=lambda q: -q.volume()) if not lost.is_empty() else []
        print(f"ways of places opened through the rock: {lost.volume():.1f} m3:", ", ".join(f"{q.volume():.1f} at {[round((q.bounding_box()[n] + q.bounding_box()[n + 3]) / 2, 1) for n in range(3)]}" for q in gone[:14])); shaped[k] = shaped[k] - c
    built = U(shaped); wide = [i["_cut"] for i in world.items if "_cut" in i and i["scope"] != "land"]
    if wide: built = built - U(wide)
    deep = [i["_cut"] for i in world.items if i["op"] == "cut" and i["scope"] in ("all", "land")] + [r for r in rest if not r.is_empty()] + [h for h in hollow if h is not None]
    if land is not None:
        if deep: land = land - U(deep)
        built = settle(land + built, owner, tags)
    return built, owner, tags, ground_id

def apart(built, least=1e-3):
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    m = built.to_mesh64(); p = np.asarray(m.vert_properties)[:, :3]; t = np.asarray(m.tri_verts).astype(np.int64); fid = np.asarray(m.face_id); fid = fid if len(fid) == len(t) else np.arange(len(t)); ids = np.asarray(m.run_original_id); run = np.repeat(np.arange(len(ids)), np.diff(np.asarray(m.run_index).astype(np.int64)) // 3)
    n, c = connected_components(coo_matrix((np.ones(2 * len(t), "i1"), (np.r_[t[:, 0], t[:, 1]], np.r_[t[:, 1], t[:, 2]])), shape=(len(p), len(p))), directed=False)
    f = c[t[:, 0]]; vol = np.bincount(f, np.einsum("ij,ij->i", p[t[:, 0]], np.cross(p[t[:, 1]], p[t[:, 2]])) / 6, n); loose = np.where(vol > least)[0]; loose = loose[loose != vol.argmax()]
    def solid(ok):
        q, r = t[ok], run[ok]; used, new = np.unique(q, return_inverse=True); keep, count = np.unique(r, return_counts=True)
        return Manifold(m3.Mesh64(p[used], new.reshape(-1, 3).astype(np.uint64), run_index=np.r_[0, 3 * np.cumsum(count)].astype(np.uint64), run_original_id=ids[keep].astype(np.uint32), face_id=fid[ok].astype(np.uint64)))
    if not len(loose): return built, []
    order = np.argsort(f, kind="stable"); start = np.searchsorted(f[order], np.arange(n + 1))
    out = solid(~np.isin(f, loose)), [solid(np.sort(order[start[k]:start[k + 1]])) for k in loose]
    bad = [q.status().name for q in (out[0], *out[1]) if q.status() != m3.Error.NoError]
    if bad: print("pieces that would not come apart:", bad[:8], flush=True); return built, []
    return out

def settle(built, owner, tags):
    main, loose = apart(built)
    if not loose: return main
    boxes = [np.array(q.bounding_box()) for q in loose]; depth = 1.7
    def box(b): a, c = b[:3] - [0.03, depth, 0.03], b[3:] + 0.03; return Manifold.cube((c - a).tolist()).translate(a.tolist())
    near = main ^ Manifold.batch_boolean([box(b) for b in boxes], m3.OpType.Add); kept, gone, moved = [], [], {}
    for q, b in zip(loose, boxes):
        local, name = near ^ box(b), next((tags[owner[i][1]] for i in q.to_mesh64().run_original_id if i in owner), "none"); part = name.split(":")[0]
        d = next((d for d in (0.04, 0.08, 0.14, 0.22, 0.34, 0.5, 0.7, 0.95, 1.3, 1.65) if (q.translate((0, -d, 0)) ^ local).volume() > 0.06 * q.volume()), None)
        if d is None or q.volume() < 0.004: gone.append((name, q.volume(), np.round((b[:3] + b[3:]) / 2, 1).tolist()))
        else: kept.append(q.translate((0, -d, 0))); moved.setdefault(part, []).append(d)
    print(f"loose pieces: {len(loose)}, set down {len(kept)}, taken out {len(gone)};", ", ".join(f"{p} {len(v)} by {np.median(v):.2f} m, most {max(v):.2f}" for p, v in moved.items()))
    for name, v, at in sorted(gone, key=lambda g: -g[1])[:40]: print(f"  taken out: {name} {v:.3f} m3 at {at}")
    return main + Manifold.batch_boolean(kept, m3.OpType.Add) if kept else main

def kind_of(kind, ny):
    if isinstance(kind, str): return KINDS.index(kind)
    return KINDS.index(kind["top"] if ny > 0.7 and "top" in kind else kind["bottom"] if ny < -0.7 and "bottom" in kind else kind["side"])

def arrays(built, owner, ground_id, ground=None, land_kind=None):
    m = built.to_mesh64(); p = np.asarray(m.vert_properties)[:, :3]; t = np.asarray(m.tri_verts).astype(np.int32)
    n = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]]); ny = n[:, 1] / np.maximum(np.linalg.norm(n, axis=1), 1e-12)
    kind, tag = np.zeros(len(t), np.uint8), np.zeros(len(t), np.int32); runs, ids = list(m.run_index), list(m.run_original_id); fid = np.asarray(m.face_id)
    for a, b, o in zip(runs, runs[1:], ids):
        s = slice(a // 3, b // 3)
        if o == ground_id:
            if land_kind is not None: kind[s] = land_kind[fid[s]]
            else: kind[s] = np.where(ny[s] < 0.62, 0, 8); kind[s] = np.where(p[t[s, 0], 1] < -59, 255, kind[s])
        else:
            k, g = owner[o]; tag[s] = g
            kind[s] = kind_of(k, 0) if isinstance(k, str) else np.where((ny[s] > 0.7) & ("top" in k), kind_of(k, 1), np.where((ny[s] < -0.7) & ("bottom" in k), kind_of(k, -1), kind_of({**k, "top": k["side"], "bottom": k["side"]}, 0)))
    return p, t, kind, tag

def tidy(p, t, kind, tag, least=1e-3):
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    n, c = connected_components(coo_matrix((np.ones(2 * len(t), "i1"), (np.r_[t[:, 0], t[:, 1]], np.r_[t[:, 1], t[:, 2]])), shape=(len(p), len(p))), directed=False)
    f = c[t[:, 0]]; vol = np.bincount(f, np.einsum("ij,ij->i", p[t[:, 0]], np.cross(p[t[:, 1]], p[t[:, 2]])) / 6, n); big = np.bincount(f, minlength=n); drop = (vol < least) & (big > 0)
    print(f"tidied: {int((vol[drop] < 0).sum())} sealed holes filled ({-vol[drop & (vol < 0)].sum():.1f} m3), {int((vol[drop] >= 0).sum())} crumbs dropped")
    for k in np.where(vol < -2)[0][:12]: q = p[t[f == k].ravel()]; print(f"  sealed hole of {-vol[k]:.1f} m3 at", np.round(q.mean(0), 1), "size", np.round(q.max(0) - q.min(0), 1), {KINDS[a]: int(b) for a, b in zip(*np.unique(kind[f == k], return_counts=True)) if a != 255})
    ok = ~drop[f]; t, kind, tag = t[ok], kind[ok], tag[ok]; used = np.unique(t); new = np.full(len(p), -1); new[used] = np.arange(len(used)); return p[used], new[t].astype(t.dtype), kind, tag

def save(path, p, t, kind, tag, tags, world):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path + ".vmsh", "wb") as f: f.write(b"VMSH" + np.array([len(p), len(t)], "<u4").tobytes() + p.astype("<f8").tobytes() + t.astype("<i4").tobytes() + kind.astype("u1").tobytes() + tag.astype("<i4").tobytes())
    with open(path + ".names", "w") as f:
        for i, k in enumerate(KINDS): f.write(f"kind {i} {k} {'land' if i < len(LAND) else 'built'}\n")
        for i, k in enumerate(tags): f.write(f"tag {i} {k.split(':')[-1]} {k.split(':')[0]}\n")
    with open(path + ".places", "w") as f:
        for q in world.places: f.write(" ".join(str(round(v, 3)) if isinstance(v, float) else str(v) for v in q) + "\n")
    json.dump(world.tables, open(path + ".table", "w"), default=lambda v: v.tolist() if hasattr(v, "tolist") else str(v))
    with open(path + ".ways", "w") as f:
        for name, part, points in world.ways: f.write(f"{name} {part} " + " ".join(",".join(f"{v:.2f}" for v in q) for q in points) + "\n")
    copies = [dict(name=c["name"], part=c["part"], kind=c["kind"], frames=np.round(np.asarray(c["frames"], float), 4).tolist(), points=np.round(np.asarray(c["solid"].to_mesh().vert_properties)[:, :3].astype(float), 4).tolist(), faces=np.asarray(c["solid"].to_mesh().tri_verts).tolist()) for c in world.copies]
    json.dump(copies, open(path + ".copies", "w"))

def main():
    import argparse
    a = argparse.ArgumentParser(); a.add_argument("parts", nargs="+"); a.add_argument("--near", default=""); a.add_argument("--box", default=""); a.add_argument("--step", type=float, default=1.0); a.add_argument("--out", default="")
    q = a.parse_args(); start = time.time(); world = World(); build(q.parts + [n for n in q.near.split(",") if n], world)
    if q.box: x0, x1, z0, z1 = map(float, q.box.split(","))
    else:
        b = np.array([i["solid"].bounding_box() for i in world.items if i["part"] in q.parts]); x0, z0, x1, z1 = b[:, 0].min() - 15, b[:, 2].min() - 15, b[:, 3].max() + 15, b[:, 5].max() + 15
    x0, x1, z0, z1 = max(-255, math.floor(x0)), min(255, math.ceil(x1)), max(-311, math.floor(z0)), min(263, math.ceil(z1))
    built, owner, tags, gid = join(world, patch(world.ground, x0, x1, z0, z1, q.step)); p, t, kind, tag = arrays(built, owner, gid)
    out = q.out or os.path.join(ROOT, "try", q.parts[0]); save(out, p, t, kind, tag, tags, world)
    print(f"{out}.vmsh  {len(p)} points  {len(t)} triangles  {len(tags) - 1} pieces  {len(world.places)} places  status {built.status().name}  {time.time() - start:.1f} s")
if __name__ == "__main__": main()

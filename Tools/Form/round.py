import importlib, json, os, subprocess, sys, time
import numpy as np
BASE = os.path.abspath(os.environ.get("FORM_BASE", ".")); HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); os.environ["FORM_ROOT"] = BASE
OUT = f"{BASE}/out"

def read(path):
    with open(path, "rb") as f:
        assert f.read(4) == b"VMSH"; nv, nt = np.fromfile(f, "<u4", 2); p = np.fromfile(f, "<f8", 3 * nv).reshape(-1, 3); t = np.fromfile(f, "<i4", 3 * nt).reshape(-1, 3); k = np.fromfile(f, "u1", nt); g = np.fromfile(f, "<i4", nt)
    return p, t, k, g

def shape():
    import plan, valley
    source, out = f"{BASE}/land", f"{BASE}/now"; os.makedirs(out, exist_ok=True); land = valley.Land(source)
    try:
        import river; river.river(land); print("river ran")
    except ImportError: pass
    raised = f"{out}/inner-grade.f32"; os.path.exists(raised) and os.remove(raised); os.environ["MASKS"] = out; land.source = source; valley.shape(land)
    if os.path.exists(raised): up = np.fromfile(raised, "<f4").reshape(land.h.shape); print(f"gate roads raised by at most {(up - land.h).max():.2f} m, {np.maximum(up - land.h, 0).sum() * 0.25:.0f} m3 of earth"); land.h = up.astype(land.h.dtype)
    if getattr(land, "tracks", None): import json; json.dump({k: np.asarray(v).round(2).tolist() for k, v in land.tracks.items()}, open(out + "/tracks.json", "w"))
    try:
        import yards
        if "LIFT" not in open(yards.__file__).read(): flat = yards.level; yards.level = lambda x, z: flat(x, z) + plan.LIFT
        yards.shape(land); print("yards ran")
        if hasattr(valley, "court"): valley.court(land); print("court ran")
    except ImportError: pass
    if "river" in sys.modules and hasattr(sys.modules["river"], "clear"): sys.modules["river"].clear(land); print("river clear ran")
    import site_ as site; land.h = court(land.h); site.shape(land); land.h = blades(land.h, way=nd_near(trodden(land))); import brook; brook.shape(land, BASE); land.h.astype("<f4").tofile(out + "/shaped.f32"); site.aprons(land, f"{BASE}/doors.places")
    land.h.astype("<f4").tofile(out + "/inner.f32"); (np.clip(land.hard, 0, 1) * 255).astype("u1").tofile(out + "/inner-hard.u8"); land.kind.astype("u1").tofile(out + "/inner-kind.u8")
    for n in ("middle.f32", "far.f32", "far8.f32"):
        if os.path.exists(f"{source}/{n}"): np.fromfile(f"{source}/{n}", "<f4").tofile(f"{out}/{n}")
    open(out + "/ring.txt", "w").write("\n".join(f"{x} {z}" for x, z in plan.ring()) + "\n"); stamp(out); print("shaped", float(land.h.min()), float(land.h.max()))

def court(h, fall=0.02, reach=2.5):
    import plan; ring = np.array(plan.YARDS["unloading"]["ring"], float); (x0, z0), (x1, z1) = ring.min(0), ring.max(0); z, x = np.mgrid[0:1153, 0:1025] * 0.5; x -= 256; z -= 312; from scipy import ndimage as nd
    out = np.hypot(np.maximum(0, np.maximum(x0 - x, x - x1)), np.maximum(0, np.maximum(z0 - z, z - z1))); t = np.clip(1 - out / reach, 0, 1); t = t * t * (3 - 2 * t); c = slice(int((x0 + 256) * 2), int((x1 + 256) * 2) + 1); mid = nd.gaussian_filter1d(h[:, c].astype(float).mean(1), 3); flat = mid[:, None] + fall * (x - (x0 + x1) / 2)
    print(f"unloading court: crossfall {fall * 100:.0f} %, moved by at most {np.abs((flat - h) * t).max():.2f} m"); return (h + (flat - h) * t).astype(h.dtype)

def trodden(land):
    from scipy import ndimage as nd
    way = np.zeros(land.h.shape, bool)
    for line in (getattr(land, "tracks", None) or {}).values():
        q = np.asarray(line, float)[:, :2]
        for a, c in zip(q[:-1], q[1:]):
            m = max(int(np.hypot(*(c - a)) / 0.2), 1); at = a + (c - a) * np.linspace(0, 1, m + 1)[:, None]; i = np.round((at[:, 0] + 256) / 0.5).astype(int); j = np.round((at[:, 1] + 312) / 0.5).astype(int); ok = (i >= 0) & (j >= 0) & (i < way.shape[1]) & (j < way.shape[0]); way[j[ok], i[ok]] = True
    print(f"paths kept from the blade step: {int(way.sum())} points", flush=True)
    return (land.kind == 13) | nd.binary_dilation(way, iterations=2)

def nd_near(way):
    from scipy import ndimage as nd; return np.clip(nd.distance_transform_edt(~way) * 0.5 - 0.5, 0, 1)

def blades(h, reach=1.5, free=0.45, keep=0.12, way=1.0):
    from scipy import ndimage as nd
    r = int(reach / 0.5); y, x = np.mgrid[-r:r + 1, -r:r + 1]; disc = x * x + y * y <= r * r + 1; over = h - nd.grey_opening(h, footprint=disc); cut = nd.gaussian_filter(np.maximum(0, over - free) * (1 - keep), 0.6); cut = np.minimum(cut, np.maximum(0, over)) * way; print(f"thin blades of rock cut: {(cut > 0.3).sum()} cells, most {cut.max():.2f} m"); return h - cut

def doors():
    import valley, site_ as site
    now = f"{BASE}/now"; land = valley.Land(f"{BASE}/land"); bare = f"{now}/shaped.f32" if os.path.exists(f"{now}/shaped.f32") else f"{now}/inner-bare.f32"
    land.h = np.fromfile(bare, "<f4").reshape(1153, 1025); site.aprons(land, f"{BASE}/doors.places"); land.h.astype("<f4").tofile(f"{now}/inner.f32")

def relief_even(h, add, now, names=("crown", "west", "east", "mill", "pass")):
    from scipy import ndimage as nd; import plan
    wide = {r["name"]: r["width"] for r in plan.ROADS}; g = h.astype(float) + add; f = now + "/tracks.json"
    if os.path.exists(f"{BASE}/roads.json"): print("roads have measured edges, nothing evened"); return g
    if not os.path.exists(f): print("no tracks, wheel ruts stay"); return g
    z, x = np.mgrid[0:1153, 0:1025] * 0.5; x -= 256; z -= 312; most = 0; d = np.full(g.shape, 99.0)
    for n, line in json.load(open(f)).items():
        if n not in names: continue
        m = np.ones(g.shape, bool); q = np.round((np.array(line)[:, ::-1] + [312, 256]) * 2).astype(int); q = q[(q >= 0).all(1) & (q[:, 0] < 1153) & (q[:, 1] < 1025)]; m[q[:, 0], q[:, 1]] = False; d = np.minimum(d, nd.distance_transform_edt(m) * 0.5 - wide[n] / 2)
    m = (d < 0.3).astype(float); s = 1.8; flat = nd.gaussian_filter(g * m, s) / np.maximum(nd.gaussian_filter(m, s), 1e-6); t = np.clip((0.2 - d) / 0.5, 0, 1) * m; t = t * np.clip(1 - (nd.maximum_filter(np.abs(flat - g), 5) - 0.16) / 0.14, 0, 1); most = np.abs((flat - g) * t).max(); print(f"old wheel ruts evened out on the roads, most {most:.2f} m"); return g + (flat - g) * t

def rough():
    now = f"{BASE}/now"; h = np.fromfile(f"{now}/inner.f32", "<f4")
    if os.path.exists(f"{now}/inner-bare.f32") and os.path.getmtime(f"{now}/inner-bare.f32") > os.path.getmtime(f"{now}/inner.f32"): h = np.fromfile(f"{now}/inner-bare.f32", "<f4")
    if os.path.exists(f"{HERE}/drain.py"): import drain; h = drain.drain(h.reshape(1153, 1025), BASE).astype("<f4")
    h.tofile(f"{now}/inner.f32"); subprocess.run([sys.executable, f"{HERE}/rough.py", now, f"{now}/inner-rough.f32", f"{BASE}/plan.json"], check=True, env={**os.environ, "OMP_NUM_THREADS": "1"})
    add = np.fromfile(f"{now}/inner-rough.f32", "<f4"); relief_even(h.reshape(1153, 1025), add.reshape(1153, 1025), now).astype("<f4").tofile(f"{now}/inner.f32"); h.tofile(f"{now}/inner-bare.f32"); print(f"roughness added: spread {add.std():.3f} m, largest {np.abs(add).max():.2f} m")

def stamp(out):
    import hashlib; f = f"{HERE}/plan.py"; note = open(f"{BASE}/land/README.txt").readline().strip() if os.path.exists(f"{BASE}/land/README.txt") else "none"
    open(out + "/made.txt", "w").write(f"made {time.strftime('%Y-%m-%d %H:%M')}\nplan {hashlib.sha256(open(f, 'rb').read()).hexdigest()[:10]} of {time.strftime('%H:%M', time.localtime(os.path.getmtime(f)))}\nland {note}, {time.strftime('%H:%M', time.localtime(os.path.getmtime(f'{BASE}/land/inner.f32')))}\n")
    with open(out + "/made.txt", "a") as g:
        for k in ("inner.f32", "middle.f32", "far.f32", "far8.f32"): g.write(f"land/{k} sha256 {hashlib.sha256(open(f'{BASE}/land/{k}', 'rb').read()).hexdigest()}\n") if os.path.exists(f"{BASE}/land/{k}") else None

def land(fine, turns): subprocess.run([f"{OUT}/form", "land", f"{BASE}/now", f"{OUT}/land.vmsh", fine, turns], check=True)

def jobs(n):
    import ast
    try: tree = ast.parse(open(f"{HERE}/parts/{n}.py").read())
    except Exception: return []
    if not any(isinstance(q, ast.FunctionDef) and q.name == "after" for q in tree.body): return []
    for q in tree.body:
        if isinstance(q, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "JOBS" for t in q.targets): return [k.arg for k in q.value.keywords] if isinstance(q.value, ast.Call) else [k.value for k in q.value.keys] if isinstance(q.value, ast.Dict) else []
    return []

def part(w, world, n, only=None):
    import shutil
    lists = (world.items, world.places, world.copies, world.ways); mark = [len(q) for q in lists]; good = f"{BASE}/good/{n}"; core = {"world", "plan", "round", "__main__"}
    for home in (HERE, good):
        if not os.path.exists(f"{home}/parts/{n}.py"): continue
        for k in [k for k, m in sys.modules.items() if k not in core and str(getattr(m, "__file__", "") or "").startswith((HERE, f"{BASE}/good"))]: del sys.modules[k]
        sys.path.insert(0, home); sys.path.append(home + "/parts")
        try:
            w.build([n], world, home, only); bad = [i["piece"] for i in world.items[mark[0]:] if i["solid"].status().name != "NoError"]
            if bad: raise ValueError("broken solids " + ", ".join(bad[:5]))
            if home == HERE and not only: shutil.rmtree(good, ignore_errors=True); shutil.copytree(HERE, good, ignore=shutil.ignore_patterns("__pycache__", "scan", "clipper2"))
            elif home != HERE: print("TAKEN FROM THE LAST GOOD COPY", n)
            return
        except Exception as e:
            print("FAILED", n, "of", home[len(BASE):] or home, type(e).__name__, str(e)[:300])
            for q, k in zip(lists, mark): del q[k:]
        finally: sys.path.remove(home); sys.path.remove(home + "/parts")
    print("LEFT OUT", n)

def digest(path):
    import hashlib; return hashlib.sha256(open(path, "rb").read()).hexdigest()[:20] if os.path.exists(path) else "none"

def stock(n): return f"{OUT}/parts/{n.replace(':', '.')}.pickle"

def fresh(n):
    import pickle
    try:
        with open(stock(n), "rb") as f: made = pickle.load(f)
        return made if made["from"] and all(digest(k) == v for k, v in made["from"].items()) else None
    except Exception: return None

def pack(q):
    i = {k: v for k, v in q.items() if k != "solid"}; m = q["solid"].to_mesh64()
    return i, np.asarray(m.vert_properties)[:, :3].astype(np.float64), np.asarray(m.tri_verts).astype(np.uint64), np.asarray(m.run_index).astype(np.uint64), np.asarray(m.run_original_id).astype(np.uint32), np.asarray(m.face_id).astype(np.uint64), np.asarray(m.merge_from_vert).astype(np.uint64), np.asarray(m.merge_to_vert).astype(np.uint64)

def unpack(row):
    import manifold3d as m3
    i, p, t, runs, ids, fid, a, b = row; i = dict(i); own = np.unique(ids)
    if not len(t): return {**i, "solid": m3.Manifold()}
    first = m3.Manifold.reserve_ids(len(own)); new = {int(o): first + k for k, o in enumerate(own)}
    i["solid"] = m3.Manifold(m3.Mesh64(p, t, merge_from_vert=a, merge_to_vert=b, run_index=runs, run_original_id=np.array([new[int(o)] for o in ids], np.uint32), face_id=fid))
    if i.get("owners"): i["owners"] = {new[o]: v for o, v in i["owners"].items() if o in new}
    return i

def make(name):
    import pickle, world as w
    n, only = name.split(":")[0], name.split(":")[1:]; world = w.World(); part(w, world, n, only or None); used = {f"{BASE}/now/{e}" for e in ("inner.f32", "top.f32", "inner-hard.u8")} | {f"{BASE}/{e}" for e in ("plan.json", "water.json", "ways.json")} | {f"{HERE}/{e}.py" for e in ("world", "plan")}
    import glob; used |= set(glob.glob(f"{HERE}/*.json"))
    if not world.items: raise SystemExit(f"STOP: part {name} built nothing; look for a missing input")
    used |= set(glob.glob(f"{BASE}/land/*.txt"))
    used |= {m.__file__ for m in list(sys.modules.values()) if str(getattr(m, "__file__", "") or "").startswith(HERE)} | {f"{HERE}/parts/{n}.py"}; good = not any(str(getattr(m, "__file__", "") or "").startswith(f"{BASE}/good") for m in list(sys.modules.values()))
    body = dict(items=[pack(q) for q in world.items], places=world.places, copies=[{**{k: v for k, v in c.items() if k != "solid"}, "mesh": pack(c)} for c in world.copies], ways=world.ways, tables=world.tables); body["from"] = {k: digest(k) for k in used} if good and world.items else {}
    os.makedirs(f"{OUT}/parts", exist_ok=True)
    with open(stock(name) + ".new", "wb") as f: pickle.dump(body, f, protocol=5)
    os.replace(stock(name) + ".new", stock(name))

def gather(names, world):
    import pickle, subprocess as sp
    if "places" in names and not all(os.path.exists(f"{BASE}/land/{n}.txt") for n in ("shoulder", "swallow")): raise SystemExit(f"STOP: {BASE}/land has no stream lines (shoulder.txt, swallow.txt)")
    rows = [(n, [f"{n}:{j}" for j in jobs(n)] or [n]) for n in names]; todo = [q for _, l in rows for q in l if not fresh(q)]; print("built again:", ", ".join(todo) or "none", "| kept:", ", ".join(q for _, l in rows for q in l if q not in todo) or "none", flush=True); os.makedirs(f"{OUT}/parts", exist_ok=True); run, wait, bad = [], list(todo), []
    log = lambda q: f"{OUT}/parts/{q.replace(':', '.')}.log"
    while wait or run:
        while wait and len(run) < 8: q = wait.pop(0); run.append((q, time.time(), sp.Popen([sys.executable, "-u", os.path.abspath(__file__), "make", q], stdout=open(log(q), "w"), stderr=sp.STDOUT)))
        for r in list(run):
            if r[2].poll() is not None: run.remove(r); print(f"{r[0]} ready after {time.time() - r[1]:.0f} s", flush=True); bad += [r[0]] if r[2].returncode else []
        time.sleep(0.3)
    old = [q for q in todo if os.path.exists(log(q)) and any(k in open(log(q)).read() for k in ("TAKEN FROM", "LEFT OUT"))]
    if old and not os.environ.get("FORM_OLD"): print("STOP: only an old copy or nothing could be built of", ", ".join(old), flush=True); [print(open(log(q)).read()[-900:]) for q in old[:3]]; sys.exit(4)
    for n, l in rows:
        first = len(world.items)
        for q in l:
            if q in todo: print(open(log(q)).read().rstrip())
            if q in bad: raise SystemExit(f"part {q} stopped")
            with open(stock(q), "rb") as f: b = pickle.load(f)
            world.items += [unpack(v) for v in b["items"]]; world.places += b["places"]; world.ways += b["ways"]; world.copies += [{**{k: v for k, v in c.items() if k != "mesh"}, "solid": unpack(c["mesh"])["solid"]} for c in b["copies"]]
            for k, v in b["tables"].items(): world.tables.setdefault(k, {}).update(v) if isinstance(v, dict) else world.tables.__setitem__(k, v)
        if len(l) > 1:
            import importlib.util as iu; spec = iu.spec_from_file_location("after_" + n, f"{HERE}/parts/{n}.py"); m = iu.module_from_spec(spec); spec.loader.exec_module(m); rest = world.items[:first]; world.items[:first] = []; world.part = n; m.after(world); world.items[:0] = rest

def programs():
    lost = [f for f in ("hit", "foot", "form") if not os.access(f"{OUT}/{f}", os.X_OK)] + [f for f in ("steps.py", "waystones.py", "foot.py", "settle.py", "buried.py", "world.py") if not os.path.exists(f"{HERE}/{f}")]
    if lost: print("STOP: missing programs", ", ".join(lost), flush=True); sys.exit(4)

def join(names):
    programs()
    lost = [f for f in ("plan.json", "water.json", "ways.json", "now/tracks.json", "now/inner.f32", "now/top.f32") if not os.path.exists(f"{BASE}/{f}")]
    if lost: print("STOP: missing", ", ".join(lost), flush=True); sys.exit(4)
    import manifold3d as m3, world as w
    t0 = time.time(); world = w.World(); gather(names, world); print(f"parts {time.time() - t0:.1f} s", flush=True)
    p, t, k, _ = read(f"{OUT}/land.vmsh"); gid0 = m3.Manifold.reserve_ids(1); solid = m3.Manifold(m3.Mesh64(p, t.astype(np.uint64), run_index=np.array([0, 3 * len(t)], np.uint64), run_original_id=np.array([gid0], np.uint32), face_id=np.arange(len(t), dtype=np.uint64)))
    print("land", solid.status().name, solid.num_tri(), len(t), f"{solid.volume():.3g}", flush=True)
    built, owner, tags, gid = w.join(world, solid, gid0); print("joined", built.status().name, built.num_tri(), f"{time.time() - t0:.1f} s", flush=True)
    fine = float(os.environ.get("FORM_SIMPLE", "0.004"))
    if fine: built = built.simplify(fine); print("thin faces taken out", built.status().name, built.num_tri(), f"{time.time() - t0:.1f} s", flush=True)
    del solid; world.items.clear(); import foot; foot.LAND.update(w.LAND); air = None; least = float(os.environ.get("FOOT_MOST", "0.5"))
    for turn in range(9):
        p, t, kind, tag = w.tidy(*w.arrays(built, owner, gid, land_kind=k)); w.save(f"{OUT}/joined", p, t, kind, tag, tags, world); del p, t, kind, tag
        air = foot.hanging(f"{OUT}/joined", f"{BASE}/now/inner-bare.f32", f"{OUT}/hit", least=0.10); fills = foot.footings(air, [q for _, _, q in world.ways]) if turn < 8 and len(air["at"]) else []; print(f"foundations over daylight: {air['area'].sum():.2f} m2, {len(fills)} footings to lay, {time.time() - t0:.1f} s", flush=True)
        import waystones; rows = waystones.spots(f"{OUT}/joined.vmsh", f"{BASE}/ways.json", f"{OUT}/hit", f"{OUT}/steps.json", 0.42); laid, cuts = waystones.treads(rows, f"{OUT}/joined.vmsh") if turn < 8 else ([], []); print(f"steps over 0.42 m on marked ways: {len(rows)}, {len(laid)} stones to lay, {len(cuts)} steps to cut", *[f"{q['id']} {q['high'] - q['low']:.2f} at {np.round(q['at'], 1).tolist()}" for q in rows], sep="\n  ", flush=True)
        for body, name, top, at in laid: body = body.as_original(); tags.append(f"{'wards' if 'cover' in name else 'places'}:way stone/{name}/{len(tags)}"); owner[body.original_id()] = ("step", len(tags) - 1); built = built + body
        for body, name, top, at in cuts: body = body.as_original(); tags.append(f"crag:rock/way cut/{name}/{len(tags)}"); owner[body.original_id()] = ("broken", len(tags) - 1); built = built - body
        if not fills and not laid and not cuts: break
        for body, (piece, part), size, at, most in fills:
            body = body.as_original(); tags.append(f"{part}:footing/{len(tags)}"); owner[body.original_id()] = ("lower_course", len(tags) - 1); built = built + body; print(f"  footing under {part}:{piece} {size:.2f} m2, {most:.2f} m deep at {np.round(at, 1).tolist()}")
        print("footings and stones laid", built.status().name, built.num_tri(), flush=True)
    del built
    if air["area"].sum() > least: print("STOP: foundations over daylight", round(float(air["area"].sum()), 2), "m2", flush=True); sys.exit(3)
    import shutil; shutil.copy(f"{OUT}/joined.places", f"{BASE}/doors.places")

def even(fine, turns):
    programs()
    if os.path.exists(f"{BASE}/relief/mid"):
        r = subprocess.run([f"{OUT}/foot", f"{OUT}/joined.vmsh", f"{BASE}/now/inner.f32", f"{BASE}/now/inner-kind.u8", f"{OUT}/joined.places", f"{BASE}/now/road-plan.txt", f"{BASE}/now/foot.u8"])
        if r.returncode: print("STOP: no map of the wall feet, the near layer would be off", flush=True); sys.exit(3)
    subprocess.run([f"{OUT}/form", "even", f"{OUT}/joined.vmsh", f"{OUT}/world.vmsh", f"{BASE}/now", fine, turns], check=True)
    for e in ("names", "places", "copies", "ways", "table"): os.replace(f"{OUT}/joined.{e}", f"{OUT}/world.{e}")
    subprocess.run([sys.executable, "-u", f"{HERE}/settle.py", f"{OUT}/world", f"{BASE}/now", f"{OUT}/hit"], check=True)
    subprocess.run([sys.executable, "-u", f"{HERE}/buried.py", f"{OUT}/world", f"{OUT}/hit"], check=True)
    r = subprocess.run([sys.executable, f"{HERE}/foot.py", f"{OUT}/world", f"{BASE}/now/inner-bare.f32", f"{OUT}/hit", "stop"], env={**os.environ, "ROWS": "12", "FOOT_MOST": "2.0"}); 
    if r.returncode: print("STOP: foundations over daylight after the last step", flush=True); sys.exit(3)

if __name__ == "__main__":
    import world as w
    fine = os.environ.get("FINE", "0.6"); steps = sys.argv[1].split(","); parts = sys.argv[2].split(",") if len(sys.argv) > 2 else w.PARTS
    for s in steps:
        t = time.time()
        if s == "shape": shape()
        elif s == "rough": rough()
        elif s == "doors": doors()
        elif s == "land": land(fine, os.environ.get("TURNS", "12"))
        elif s == "make": [make(n) for n in parts]
        elif s == "join": subprocess.run([sys.executable, "-u", f"{HERE}/round.py", "joining", ",".join(parts)], check=True)
        elif s == "joining": join(parts)
        elif s == "life": subprocess.run([sys.executable, f"{HERE}/parts/life.py", f"{OUT}/world.vmsh"], check=False)
        elif s == "even": even(fine, os.environ.get("EVEN", "4"))
        print(f"== {s} {time.time() - t:.1f} s", flush=True)

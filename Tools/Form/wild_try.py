import os, sys
if os.environ.get("RIVER_NEXT"): import importlib.util; _h = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, _h); sys.path.insert(0, _h + "/next"); sys.modules["river"] = importlib.import_module("river_next"); sys.modules.update({"hollow": importlib.import_module("hollow")} if importlib.util.find_spec("manifold3d") else {})
import os, subprocess, sys, time
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.environ.get("FORM_ROOT") or os.path.join(HERE, "../../Build/Form"); OUT = os.path.join(ROOT, "wildwork"); SHOW = os.environ.get("FORM_SHOW") or os.path.join(HERE, "../../Build/Form/try/wild"); LAND = next(q for q in (os.path.expanduser("~/.t3/scratch/vesper-form/land"), os.path.join(HERE, "../../Build/Wild/rock")) if os.path.exists(q + "/inner.f32"))
sys.path.insert(0, HERE); os.makedirs(OUT, exist_ok=True); os.makedirs(SHOW, exist_ok=True)

def window(box):
    import valley
    x0, x1, z0, z1 = box
    class Part(valley.Land):
        def __init__(self, folder):
            super().__init__(folder); c = slice(int((z0 + 312) * 2), int((z1 + 312) * 2) + 1), slice(int((x0 + 256) * 2), int((x1 + 256) * 2) + 1); self.full = self.h.copy(); self.cut = c; self.x, self.z = self.x[c[1]], self.z[c[0]]
            for n in ("X", "Z", "h", "hard", "scree", "kind"): setattr(self, n, getattr(self, n)[c].copy())
        def at(self, grid, x, z):
            from scipy import ndimage
            return ndimage.map_coordinates(grid, [(np.asarray(z) - z0) * 2, (np.asarray(x) - x0) * 2], order=1, mode="nearest")
    return Part(LAND)

def ground(box=(-256, 256, -312, 264)):
    import river
    t = time.time(); land = window(box); river.river(land); river.clear(land); print("river %.1f s" % (time.time() - t)); g = OUT + "/ground"; os.makedirs(g, exist_ok=True)
    def put(name, part, kind, full):
        whole = full.copy(); whole[land.cut] = part; whole.astype(kind).tofile(g + "/" + name)
    put("inner.f32", land.h, "<f4", land.full); blank = np.zeros(land.full.shape); put("inner-hard.u8", np.clip(land.hard, 0, 1) * 255, "u1", blank); put("inner-kind.u8", land.kind, "u1", blank + 255); put("water.f32", land.water, "<f4", blank * np.nan)

def viewer():
    tool = OUT + "/view"; src = HERE + "/view.cpp"
    if not os.path.exists(tool) or os.path.getmtime(tool) < os.path.getmtime(src): subprocess.run(["g++", "-O3", "-march=native", "-std=c++17", "-pthread", src, "-o", tool], check=True)
    return tool

def patch(name, x0, x1, z0, z1, step, water=False):
    import world as w
    g = w.Ground(OUT + "/ground"); s = w.patch(g, x0, x1, z0, z1, step); s = s.as_original(); world = w.World(g)
    p, t, k, tag = w.arrays(s, {}, s.original_id()); c = p[t].mean(1); kind = np.fromfile(OUT + "/ground/inner-kind.u8", "u1").reshape(1153, 1025)[np.clip(((c[:, 2] + 312) * 2).round().astype(int), 0, 1152), np.clip(((c[:, 0] + 256) * 2).round().astype(int), 0, 1024)]
    k = np.where((k != 255) & (kind != 255), kind, k).astype("u1"); w.save(OUT + "/" + name, p, t, k, tag, ["none"], world); print(name, len(t))

def load():
    import importlib.util
    spec = importlib.util.spec_from_file_location("part_places", HERE + ("/next/places.py" if os.environ.get("RIVER_NEXT") else "/parts/places.py")); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m

def make(name):
    import world as w, pickle
    t = time.time(); world = w.World(w.Ground(OUT + "/ground")); world.part = "places"; load().JOBS[name](world); items = []
    for i in world.items: m = i["solid"].to_mesh64(); items.append((np.array(m.vert_properties)[:, :3], np.array(m.tri_verts), {k: v for k, v in i.items() if k != "solid"}))
    bad = [i["piece"] for i in world.items if i["solid"].is_empty() or i["solid"].volume() <= 0 or i["solid"].status().name != "NoError"]; cut = sum(i["solid"].num_tri() for i in world.items if i["op"] == "cut"); add = sum(i["solid"].num_tri() for i in world.items if i["op"] == "add"); os.makedirs(OUT + "/made", exist_ok=True); pickle.dump((items, world.places, world.ways), open(f"{OUT}/made/{name}.pkl", "wb"), protocol=5); print(f"MADE {name}: {time.time() - t:.0f} s, cuts {cut}, adds {add} triangles in {len(items)} solids, bad {bad[:4]}", flush=True)

def made(world, names):
    import pickle, manifold3d as m3
    for n in names:
        items, places, ways = pickle.load(open(f"{OUT}/made/{n}.pkl", "rb")); world.places += places; world.ways += ways
        for p, f, rest in items: world.items.append(dict(rest, solid=m3.Manifold(m3.Mesh64(np.asarray(p, np.float64), np.asarray(f, np.uint64)))))

def parts(names, at_once=int(os.environ.get("AT_ONCE", "3"))):
    names = names or list(load().JOBS); wait, run = list(names), []
    while wait or run:
        while wait and len(run) < at_once: n = wait.pop(0); run.append((n, subprocess.Popen([sys.executable, "-u", os.path.abspath(__file__), "make:" + n], env=dict(os.environ, OMP_NUM_THREADS="1", OPENBLAS_NUM_THREADS="1"))))
        for r in list(run):
            if r[1].poll() is not None: run.remove(r); print("" if not r[1].returncode else f"MADE {r[0]} STOPPED", flush=True)
        time.sleep(.2)

def build(name, x0, x1, z0, z1, step, only, along=None):
    import world as w
    t = time.time(); g = w.Ground(OUT + "/ground"); world = w.World(g); world.part = "places"; made(world, only); load().after(world)
    b, owner, tags, gid = w.join(world, w.patch(g, x0, x1, z0, z1, step))
    if along:
        line = np.array([p[:3] for n, _, pts in world.ways if any(n.startswith(k.replace(" ", "_")) for k in along.split("+")) for p in pts]); k = 0 if np.ptp(line[:, 0]) > np.ptp(line[:, 2]) else 2; o = 2 - k; q = line[np.argsort(line[:, k])]; q = q[np.r_[True, np.diff(q[:, k]) > .05]]; a, c = (x0 - 1, x1 + 1) if k == 0 else (z0 - 1, z1 + 1); edge = [(a, q[0, o])] + [(r[k], r[o]) for r in q] + [(c, q[-1, o])]; far = (z1 if k == 0 else x1) + 2; poly = edge + [(c, far), (a, far)]
        knife = w.prism([(u, v) if k == 0 else (v, u) for u, v in poly], -80, 200).as_original(); tags.append("cut:plane"); owner[knife.original_id()] = ("cut", len(tags) - 1); b = b - knife
    loose = b.decompose(); print("joined", b.status().name, b.num_tri(), "loose", len(loose) - 1, [tuple(round(v, 1) for v in q.bounding_box()) for q in sorted(loose, key=lambda q: -q.volume())[1:6]]); p, t2, k, tag = w.arrays(b, owner, gid); w.save(OUT + "/" + name, p, t2, k, tag, tags, world); print("%.1f s" % (time.time() - t))

def shoot(name, views, *extra, out=None):
    listing = OUT + "/" + name + ".views"; open(listing, "w").write("\n".join(views) + "\n"); subprocess.run([viewer(), "sheet", OUT + "/" + name + ".vmsh", "--views", listing, "-o", SHOW + "/" + (out or name) + ".png", "--threads", "4", *extra], check=True)

if __name__ == "__main__":
    todo = sys.argv[1:]; more = os.path.join(HERE, "wild.jobs")
    if todo[-1] in ("shoot:cleave:cle", "jobs") and os.path.exists(more): todo = [j for j in todo if j != "jobs"] + [j for j in open(more).read().splitlines() if j.strip()]
    for job in todo:
        q = job.split(":"); t = time.time()
        if q[0] == "ground": ground(tuple(map(float, q[1].split(","))) if len(q) > 1 else (-256, 256, -312, 264))
        elif q[0] == "make": make(q[1])
        elif q[0] == "parts": parts(q[1].split(",") if len(q) > 1 else [])
        elif q[0] == "patch": patch(q[1], *map(float, q[2].split(",")), float(q[3]))
        elif q[0] == "build": build(q[1], *map(float, q[2].split(",")), float(q[3]), q[4].split(",") if len(q) > 4 else [], q[5] if len(q) > 5 else None)
        elif q[0] == "run": subprocess.run(job[4:], shell=True)
        elif q[0] == "shoot": shoot(q[1], [v for v in open(os.path.join(HERE, "wild.views")).read().splitlines() if v.startswith(q[2])], *q[3:], out=q[2])
        print("== %s %.1f s" % (job, time.time() - t), flush=True)

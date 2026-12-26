import os, sys
if os.environ.get("RIVER_NEXT"): import importlib.util; _h = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, _h); sys.path.insert(0, _h + "/next"); sys.modules["river"] = importlib.import_module("river_next"); sys.modules.update({"hollow": importlib.import_module("hollow")} if importlib.util.find_spec("manifold3d") else {})
import importlib.util, os, sys, time
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import world as W, hollow as H
GROUND = os.environ.get("WILD_GROUND", os.path.join(os.environ.get("FORM_ROOT") or os.path.join(HERE, "../../Build/Form"), "wildwork/ground"))
LAST = 0.0
GOING = dict(flat=1.15, crouch=.6, steps=.45, climb=.18, wade=.4)

def load():
    s = importlib.util.spec_from_file_location("part_places", HERE + ("/next/places.py" if os.environ.get("RIVER_NEXT") else "/parts/places.py")); m = importlib.util.module_from_spec(s); s.loader.exec_module(m); return m

def reach(solid, at, way, far=6.0):
    a = np.array(at, float); hit = solid.ray_cast(tuple(a), tuple(a + np.array(way, float) * far)); d = [float(np.linalg.norm(np.array(h.position) - a)) for h in hit]; return min(d) if d else far

def measure(name, solid, points, ground):
    p = np.array(points, float)[:, :3]; keep = [0]
    for i in range(1, len(p)):
        if np.linalg.norm(p[i] - p[keep[-1]]) > .45: keep.append(i)
    p = p[keep]; rows = []; clock = 0.0
    for i in range(len(p)):
        a, b = p[max(i - 1, 0)], p[min(i + 1, len(p) - 1)]; t = (b - a)[[0, 2]]; run = np.hypot(*t) + 1e-9; t = t / run; n = (t[1], 0, -t[0]); eye = p[i] + [0, .75, 0]; down = reach(solid, eye, (0, -1, 0)); up = reach(solid, eye, (0, 1, 0), 30); wide = min(reach(solid, p[i] + [0, h, 0], n) + reach(solid, p[i] + [0, h, 0], (-n[0], 0, -n[2])) for h in (.55, 1.15)); cover = ground(p[i][0], p[i][2]) - (eye[1] + up); rows.append((wide, up + down, (b[1] - a[1]) / run, cover)); 
        if i: step = np.linalg.norm(p[i] - p[i - 1]); g = abs(p[i][1] - p[i - 1][1]) / (np.hypot(*(p[i] - p[i - 1])[[0, 2]]) + 1e-9); clock += step / (GOING["climb"] if g > 1.3 else GOING["steps"] if g > .32 else GOING["crouch"] if up + down < 1.62 or wide < .75 else GOING["flat"] * (1 - 1.4 * g))
    global LAST; LAST = clock
    r = np.array(rows); L = np.linalg.norm(np.diff(p, axis=0), axis=1).sum(); deep = r[r[:, 3] > .6]; k = int(np.argmin(r[:, 0])); q = int(np.argmin(r[:, 1])); inside = r[2:-2, 3] if len(r) > 6 else r[:, 3]
    print(f"{name:20s} {L:5.0f} m  width {r[:, 0].min():.2f} (at {p[k].round(1)}) middle {np.median(r[:, 0]):.2f}  height {r[:, 1].min():.2f} (at {p[q].round(1)}) middle {np.median(r[:, 1]):.2f}  steepest {np.abs(r[:, 2]).max():.2f}  cover least {deep[:, 3].min() if len(deep) else 0:.1f}  open {100 * np.mean(r[:, 3] <= .6):.0f}%  {clock / 60:.1f} min"); return r, p

if __name__ == "__main__":
    P = load(); g = W.Ground(GROUND); names = sys.argv[1:] or [k for k in P.JOBS if k != ""]
    for n in names:
        w = W.World(g); w.part = "places"; t = time.time(); P.JOBS[n](w); print(f"== {n} {len(w.items)} solids {sum(i['solid'].num_tri() for i in w.items)} triangles {time.time() - t:.1f} s"); cuts = [i["solid"] for i in w.items if i["op"] == "cut"]
        for i in w.items:
            if i["solid"].is_empty() or i["solid"].volume() <= 0 or i["solid"].status().name != "NoError": print("   BAD", i["piece"], i["solid"].status().name)
        for name, _, pts in w.ways: near = [c for c in cuts if (lambda b: b[0] - 1 < pts[len(pts) // 2][0] < b[3] + 1 and b[2] - 1 < pts[len(pts) // 2][2] < b[5] + 1)(c.bounding_box())]; measure(name, max(near, key=lambda c: c.volume()), pts, g)

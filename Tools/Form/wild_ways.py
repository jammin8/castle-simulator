import os, sys
if os.environ.get("RIVER_NEXT"): import importlib.util; _h = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, _h); sys.path.insert(0, _h + "/next"); sys.modules["river"] = importlib.import_module("river_next"); sys.modules.update({"hollow": importlib.import_module("hollow")} if importlib.util.find_spec("manifold3d") else {})
import json, os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import river as R, world as W, wild_check as C
JOBS = dict(stair="Dripping Stair", hall="Winter Hall,Blind Lead", secret="Secret way,Secret way below", sally="Sally tunnel", drift="Trial drift", lockstone="Lockstone Slot,Rooks Well climb", squint="The Squint", chimneys="Side Chimney,Thieves Chimney", shelters="The Long Eave,Cold Breath")
SLOTS = {"Pinch, in the stream": ("burn", 82, 41), "Cleave, in the stream": ("beck", 139, 89)}

def slot(name, a, b):
    st = R.stream(name); s = np.arange(a, b, -3.0 if a > b else 3.0); i = np.clip((s / .25).astype(int), 0, len(st.s) - 1); z = st.level[i] - .35 * st.depth[i]; p = [[round(float(v), 2) for v in (st.x[k], y, st.z[k], max(1.1, 2 * st.w[k] * .9))] for k, y in zip(i, z)]; q = np.array(p); run = np.hypot(np.diff(q[:, 0]), np.diff(q[:, 2])); g = np.abs(np.diff(q[:, 1])) / run
    return dict(points=p, length=round(float(run.sum())), rise=round(float(abs(q[-1, 1] - q[0, 1])), 1), width_least=round(float(q[:, 3].min()), 2), steepest=round(float(g.max()), 2), minutes=round(float((run / np.where(g > .8, .15, np.where(g > .35, .3, .45))).sum() / 60), 1), wet=True, open=True)

def main():
    P = C.load(); g = W.Ground(C.GROUND); out, spots = {}, {}; pick = sys.argv[1].split(",") if len(sys.argv) > 1 else list(JOBS)
    for job in pick:
        w = W.World(g); w.part = "places"; P.JOBS[job](w); spots.update({q[1].replace("_", " "): [round(float(v), 2) for v in q[2:7]] for q in w.places}); cuts = [i["solid"] for i in w.items if i["op"] == "cut"]
        for name, _, pts in w.ways:
            mid = pts[len(pts) // 2]; near = [c for c in cuts if (lambda b: b[0] - 1 < mid[0] < b[3] + 1 and b[2] - 1 < mid[2] < b[5] + 1)(c.bounding_box())]; r, p = C.measure(name, max(near, key=lambda c: c.volume()), pts, g); k = max(1, len(p) // 24); keep = sorted(set(range(0, len(p), k)) | {len(p) - 1, int(np.argmin(r[:, 0]))}); run = np.linalg.norm(np.diff(p, axis=0), axis=1); inner = r[2:-2]
            out[name] = dict(points=[[round(float(v), 2) for v in (*p[i], r[i, 0], min(r[i, 1], 30))] for i in keep], length=round(float(run.sum())), rise=round(float(np.ptp(p[:, 1])), 1), width_least=round(float(r[:, 0].min()), 2), height_least=round(float(r[:, 1].min()), 2), steepest=round(float(np.percentile(np.abs(r[:, 2]), 97)), 2), minutes=round(C.LAST / 60, 1), rock_above_least=round(float(inner[inner[:, 3] > .6, 3].min()), 1) if (inner[:, 3] > .6).any() else 0)
    root = os.environ.get("FORM_ROOT") or os.path.join(HERE, "../../Build/Form"); path = os.path.join(root, "wild-ways.json"); old = json.load(open(path)) if os.path.exists(path) else dict(note="Wild places' ways, measured in the cut solids. points = x, y, z, clear width, clear height, along the way.", ways={}); old["ways"].update(out); old.setdefault("spots", {}).update(spots); old["ways"].update({n: slot(*v) for n, v in SLOTS.items()}); trods = os.path.join(root, "river-trods.json")
    if os.path.exists(trods): old["ways"].update({n: dict(points=[[*p[:3], p[3]] for p in v]) for n, v in json.load(open(trods)).items()})
    json.dump(old, open(path, "w"), indent=0)
    for n, v in old["ways"].items(): print(n, {k: q for k, q in v.items() if k != "points"})

if __name__ == "__main__": main()

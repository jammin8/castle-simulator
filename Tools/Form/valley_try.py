import json, os, pickle, sys, time
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib; which = os.environ.get("VALLEY", "valley"); stream = os.environ.get("RIVER", which.replace("valley", "river")); valley, river = importlib.import_module(which), importlib.import_module(stream)
source, out = sys.argv[1], sys.argv[2]; os.makedirs(out, exist_ok=True); here = os.path.dirname(os.path.abspath(__file__))
stamp = [os.path.getmtime(f"{source}/inner.f32"), open(here + f"/{stream}.py").read(), open(here + "/plan.py").read()]; keep = out + "/river.pickle"; land = None
if os.path.exists(keep):
    was, saved = pickle.load(open(keep, "rb"))
    if was == stamp: land = valley.Land(source); land.__dict__.update(saved)
if land is None:
    land = valley.Land(source); river.river(land); pickle.dump((stamp, {k: v for k, v in land.__dict__.items() if k not in ("X", "Z", "x", "z")}), open(keep, "wb"))
land.h.astype("<f4").tofile(out + "/before.f32"); t = time.time(), time.process_time(); valley.shape(land); print("valley %.1f s, cpu %.1f s" % (time.time() - t[0], time.process_time() - t[1]))
land.h.astype("<f4").tofile(out + "/inner.f32"); (np.clip(land.hard, 0, 1) * 255).astype("u1").tofile(out + "/inner-hard.u8"); land.kind.astype("u1").tofile(out + "/inner-kind.u8"); land.water.astype("<f4").tofile(out + "/water.f32")
json.dump({k: v.round(2).tolist() for k, v in land.tracks.items()}, open(out + "/tracks.json", "w"))

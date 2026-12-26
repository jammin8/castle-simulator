import os, sys, shutil
here = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(here, "../../Build/Form/ward"))
try: import macline
except ImportError: pass
sys.path.pop()
import numpy as np
sys.path.insert(0, here)
base = os.path.join(here, "../../Build/Form")
mine = os.path.join(base, "mine/now")
os.makedirs(mine, exist_ok=True)
if os.environ.get("WARD_NEXT"): sys.path.insert(0, os.path.join(base, "ward/next"))
import valley, yards
ground = os.environ.get("WARD_BASE", os.path.join(base, "ward/base12"))
land = valley.Land(os.path.join(ground, "now"))
land.kind = np.fromfile(os.path.join(ground, "now/inner-kind.u8"), "u1").reshape(1153, 1025).copy()
yards.shape(land)
if os.path.exists(os.path.join(ground, "after.npy")): land.h = land.h + np.load(os.path.join(ground, "after.npy"))
land.h.astype("<f4").tofile(mine + "/inner.f32")
(np.clip(land.hard, 0, 1) * 255).astype("u1").tofile(mine + "/inner-hard.u8")
land.kind.tofile(mine + "/inner-kind.u8")
os.environ["FORM_ROOT"] = os.path.join(base, "mine")
import world
world.ROOT = os.path.join(base, "mine")
if os.environ.get("WARD_NEXT"):
    sys.path.insert(0, os.path.join(here, "parts"))
    sys.path.insert(0, os.path.join(base, "ward/next"))
    import wards
    sys.path.pop(0)
    print("wards from", wards.__file__)
    import importlib.util as finder
    plain = finder.spec_from_file_location
    finder.spec_from_file_location = lambda name, path, *q, **k: plain(name, os.path.join(base, "ward/next/wards.py") if name == "part_wards" else os.path.join(base, "ward/next/curtain.py") if name == "part_curtain" and os.environ.get("CURTAIN_RAMPS") else path, *q, **k)
world.main()

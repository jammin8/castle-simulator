import os, sys
import numpy as np
from scipy import ndimage as nd

base = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FORM_BASE", ".")
shape = (1153, 1025)
f = lambda name, kind: np.fromfile(f"{base}/{name}", kind).reshape(shape)
natural, soil = f("land/inner.f32", "<f4"), f("land/inner-soil.u8", "u1") * 0.02
loose = f("land/inner-scree.u8", "u1") / 255.0
now, hard = f("now/inner.f32", "<f4"), f("now/inner-hard.u8", "u1") / 255.0
pile = np.clip(f("land/scree-depth.f32", "<f4"), 0, 12) if os.path.exists(f"{base}/land/scree-depth.f32") else 1.2 * loose
rock = natural - soil - pile
print("loose stone: " + ("measured depth" if os.path.exists(f"{base}/land/scree-depth.f32") else "1.2 m where full"))
depth = np.clip(now - rock, 0, 12.75)
bare = hard > 0.6
depth = np.where(bare, np.minimum(depth, 0.1), depth)
depth = np.minimum(depth, nd.gaussian_filter(np.minimum(depth, 12.75), 1.0) + 0.3)
import brook; depth = brook.soil(depth, base)
(depth * 20).round().clip(0, 255).astype("u1").tofile(f"{base}/now/inner-depth.u8")
print("depth to rock: middle %.2f m, bare rock %.0f%%, over 1 m %.0f%%, over 3 m %.0f%%" % (np.median(depth), 100 * (depth < 0.12).mean(), 100 * (depth > 1).mean(), 100 * (depth > 3).mean()))
for name, x, z in (("Crown road", 6, 30), ("middle field", 0, 80), ("ditch floor", 1.6, 11.8), ("lower ward", 0, -25), ("Terrace", 0, -70), ("mine place", 16, 13), ("ravine edge", -55, -40), ("farm", 80, 45)):
    print("  %-13s %.2f m" % (name, depth[int((z + 312) * 2), int((x + 256) * 2)]))

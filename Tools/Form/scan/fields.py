import json
import sys

import numpy as np
from scipy import ndimage

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import vmsh

STEP = 0.03
CUTS = [("tubbon-pasture", "tubbon1", 1298, 1730), ("tubbon-rough", "tubbon1", 649, 2704), ("tubbon-uncut", "tubbon1", 2360, 1110), ("tubbon-lane", "tubbon1", 1730, 2833), ("tubbon-lane2", "tubbon1", 2650, 2330), ("tubbon-north", "tubbon1", 1690, 500), ("tubbon-dip", "tubbon1", 1010, 860), ("tubbon-west", "tubbon1", 650, 1700), ("tubbon-mid", "tubbon1", 1930, 1740)]
CUTS = [q for q in CUTS if len(sys.argv) < 2 or q[0] in sys.argv[1:]]
for name, src, x, y in CUTS:
    h = np.load(f"try/top-{src}.npy")[y - 480:y + 480, x - 480:x + 480].astype(float)
    ok = np.isfinite(h)
    h = h[tuple(ndimage.distance_transform_edt(~ok, return_distances=False, return_indices=True))]
    ny, nx = h.shape
    i = np.arange(nx * ny).reshape(ny, nx)
    a, b, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel()
    u, v = np.meshgrid(np.arange(nx) * STEP, np.arange(ny) * STEP)
    vmsh.save(f"real/{name}.vmsh", np.c_[u.ravel(), h.ravel(), v.ravel()], np.r_[np.c_[a, c, b], np.c_[b, c, d]])
    print(name, h.shape, "seen", ok.mean().round(3), "height", np.ptp(h).round(2))

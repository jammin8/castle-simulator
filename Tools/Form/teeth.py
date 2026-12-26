import os, sys
import numpy as np
from numpy.lib.stride_tricks import sliding_window_view as view
now = os.path.join(os.environ.get("FORM_BASE", "."), "now"); path = f"{now}/shaped.f32"
h = np.fromfile(path, "<f4").reshape(1153, 1025); first = h.copy(); z, x = np.mgrid[:1153, :1025] * .5; x -= 256; z -= 312
BOXES = [(-24, -2, -.5, 10), (16, 39, 3, 14)]
held = np.zeros(h.shape, bool)
for a, b, c, d in BOXES: held |= (x >= a) & (x <= b) & (z >= c) & (z <= d)
for turn in range(6):
    m = np.median(view(np.pad(h, 1, mode="edge"), (3, 3)), (2, 3)); bad = held & (np.abs(h - m) > .2)
    if not bad.any(): break
    h = np.where(bad, m, h).astype("<f4")
moved = np.abs(h - first) > .01
print(f"teeth smoothed: {moved.sum()} cells, most {np.abs(h - first).max():.2f} m, {bad.sum()} left")
h.tofile(path)

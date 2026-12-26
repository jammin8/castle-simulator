import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from shade import shade

mesh, out, x0, z0, wide, step = sys.argv[1], sys.argv[2], *(float(q) for q in sys.argv[3:7])
n = int(round(wide / step))
z, x = np.mgrid[0:n, 0:n] * step
o = np.c_[(x0 + x).ravel(), np.full(n * n, 2000.0), (z0 + z).ravel(), np.zeros(n * n), np.full(n * n, -1.0), np.zeros(n * n)]
with tempfile.TemporaryDirectory(dir=os.path.join(HERE, "../try")) as d:
    o.astype("<f4").tofile(d + "/i.f32")
    subprocess.run(["nice", "bin/view", "rays", mesh, d + "/i.f32", d + "/o.f32", "--threads", "4"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    r = np.fromfile(d + "/o.f32", "<f4").reshape(-1, 6)[:, 0]
h = np.where(r < 0, np.nan, 2000.0 - r).reshape(n, n).astype("f4")
np.save(out + ".npy", h)
Image.fromarray(shade(h.astype(float), step)).resize((900, 900)).save(out + ".png")
print(out, h.shape, np.isfinite(h).mean().round(3), np.nanmin(h).round(1), np.nanmax(h).round(1))

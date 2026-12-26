import os
import sys

import numpy as np
from laspy.copc import CopcReader
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fetch_copc import Remote
from shade import shade

url, out, coarse = sys.argv[1], sys.argv[2], float(sys.argv[3])
s = Remote(url)
r = CopcReader(s)
print("points", r.header.point_count, "from", r.header.mins.round(1), "to", r.header.maxs.round(1), "format", r.header.point_format.id)
p = r.query(resolution=coarse)
x, y, z = np.asarray(p.x), np.asarray(p.y), np.asarray(p.z)
print(len(x), "points read,", round(s.got / 1e6, 1), "MB, classes", np.unique(np.asarray(p.classification), return_counts=True))
x0, y1 = x.min(), y.max()
n, m = int(np.ptp(y) / coarse) + 1, int(np.ptp(x) / coarse) + 1
h = np.full((n, m), np.nan)
order = np.argsort(z)
h[((y1 - y) / coarse).astype(int)[order], ((x - x0) / coarse).astype(int)[order]] = z[order]
np.savez(out + ".npz", h=h.astype("f4"), at=[x0, y1, coarse])
Image.fromarray(shade(h, coarse)).save(out + ".png")
print(h.shape)

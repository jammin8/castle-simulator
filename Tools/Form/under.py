import os, sys
import numpy as np
from scipy import ndimage as nd
def main():
    now = sys.argv[1]; h = np.fromfile(f"{now}/inner.f32", "<f4").reshape(1153, 1025); t = np.fromfile(f"{now}/top.f32", "<f4").reshape(2305, 2049)[::2, ::2]; d = h - t; deep = d > 4; m, n = nd.label(deep); rows = []
    for i, q in enumerate(nd.find_objects(m)):
        a = m[q] == i + 1; k = np.argmax(np.where(a, d[q], -1)); z, x = np.unravel_index(k, a.shape); rows.append((float(a.sum()) / 4, float(d[q][a].max()), (q[1].start + x) / 2 - 256, (q[0].start + z) / 2 - 312))
    area = deep.sum() / 4; print(f"LAND MESH under its own ground file by more than 4 m: {area:.0f} m2 in {n} places, deepest {max(0, d.max()):.1f} m  {'PASS' if area <= 5 else 'FAIL'}")
    for r in sorted(rows, reverse=True)[:12]: print(f"   {r[0]:7.0f} m2, {r[1]:5.1f} m deep at ({r[2]:.1f}, {r[3]:.1f})")
main()

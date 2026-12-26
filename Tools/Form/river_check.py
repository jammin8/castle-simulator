import os, sys
if os.environ.get("RIVER_NEXT"): import importlib.util; _h = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, _h); sys.path.insert(0, _h + "/next"); sys.modules["river"] = importlib.import_module("river_next"); sys.modules.update({"hollow": importlib.import_module("hollow")} if importlib.util.find_spec("manifold3d") else {})
import sys, os
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import river as R
G = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] else os.path.join(HERE, "../../Build/Form/wildwork/ground"); raw = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, "../../Build/Wild/rock")
read = lambda p: np.fromfile(p, "<f4").reshape(1153, 1025); h = read(G + "/inner.f32"); base = read(raw + "/inner.f32"); water = read(G + "/water.f32") if os.path.exists(G + "/water.f32") else None
at = lambda q, x, z: q[np.clip(np.round((np.asarray(z) + 312) * 2).astype(int), 0, 1152), np.clip(np.round((np.asarray(x) + 256) * 2).astype(int), 0, 1024)]
for n in R.LINES:
    st = R.stream(n); spots, wet = [], []; fall = np.zeros(len(st.s), bool)
    for f in st.falls: fall |= (st.s > f["lip"] - .3) & (st.s < f["foot"] + .3)
    for i in range(len(st.s)):
        if fall[i]: continue
        u = np.linspace(-1, 1, 9) * max(st.w[i], .4); d = st.level[i] - at(h, st.x[i] + st.lx[i] * u, st.z[i] + st.lz[i] * u); wet.append(d.max()); spots.append((round(float(st.x[i]), 1), round(float(st.z[i]), 1), round(float(d.max()), 2)))
    print(f"{n:9s} sections {len(wet)}  dry {sum(v < .06 for v in wet)}  least water {min(wet):.2f}  dry at {[q for q in spots if q[2] < .06][:6]}  falls", [(round(float(np.interp(f['foot'], st.s, st.x)), 1), round(float(np.interp(f['foot'], st.s, st.z)), 1), round(float(f['foot'] - f['lip']), 1)) for f in st.falls])
cut = base - h; big = np.zeros(h.shape, bool)
step = np.maximum(np.abs(np.diff(h, axis=0, append=h[-1:])), np.abs(np.diff(h, axis=1, append=h[:, -1:]))); was = np.maximum(np.abs(np.diff(base, axis=0, append=base[-1:])), np.abs(np.diff(base, axis=1, append=base[:, -1:]))); bad = (step > 2) & (was < 1.2) & (np.abs(h - base) > .2)
print("deepest cut", round(float(cut.max()), 1), "highest fill", round(float(-cut.min()), 1), "| new steps over 2 m:", int(bad.sum()))
from collections import Counter
j, i = np.nonzero(bad); print(Counter((int(i_ / 2 - 256) // 8 * 8, int(j_ / 2 - 312) // 8 * 8) for j_, i_ in zip(j, i)).most_common(14)); 
for name, q in (("fill", h - base), ("cut", base - h)):
    q = q.copy(); out = []
    for _ in range(9): j, i = np.unravel_index(np.argmax(q), q.shape); out.append((float(i / 2 - 256), float(j / 2 - 312), round(float(q[j, i]), 1))); q[max(j - 24, 0):j + 24, max(i - 24, 0):i + 24] = 0
    print("most", name, out)
print("(140,14)", at(base, 140, 14), at(h, 140, 14), "(-172,4)", at(base, -172, 4), at(h, -172, 4))
kind = np.fromfile(G + "/inner-kind.u8", "u1").reshape(1153, 1025) if os.path.exists(G + "/inner-kind.u8") else None
if kind is not None:
    from scipy import ndimage
    rock = ndimage.binary_dilation(np.isin(kind, [0, 1, 2, 3, 14, 15]), iterations=2); print("of them outside cliffs and beds:", int((bad & ~rock).sum()), [(int(i_ / 2 - 256), int(j_ / 2 - 312)) for j_, i_ in zip(*np.nonzero(bad & ~rock))][:12])
fails = []
for n in R.LINES:
    st = R.stream(n); fall = np.zeros(len(st.s), bool)
    for f in st.falls: fall |= (st.s > f["lip"] - .3) & (st.s < f["foot"] + .3)
    if (np.diff(st.surface) > 1e-6).any(): fails.append(n + " water rises")
    low = [float((st.level[i] - at(h, st.x[i] + st.lx[i] * np.linspace(-1, 1, 9) * max(st.w[i], .4), st.z[i] + st.lz[i] * np.linspace(-1, 1, 9) * max(st.w[i], .4))).max()) for i in np.flatnonzero(~fall)]
    if min(low) < .06: fails.append(n + " dry")
if kind is not None and (bad & ~rock).any(): fails.append("steps over 2 m outside rock")
if float(cut.max()) > 20 or float(-cut.min()) > 10: fails.append("cut or fill too deep")
if not np.isfinite(h).all(): fails.append("holes in the ground")
print("PASS" if not fails else "FAIL " + ", ".join(fails)); sys.exit(1 if fails else 0)

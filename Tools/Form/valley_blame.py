import copy, os, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
import plan, river, valley
source, out = sys.argv[1], sys.argv[2]; land = valley.Land(source); steps = [("raw", land.h.astype(float).copy())]
def watch(module, name, tag):
    real = getattr(module, name)
    def run(first, *rest, **more):
        real(first, *rest, **more); steps.append((tag(*rest), first.h.astype(float).copy()))
    setattr(module, name, run)
for n in ("slip", "terraces", "bog"): watch(river, n, lambda *a, n=n: n)
watch(river, "carve", lambda st, *a: "carve " + st.name)
river.river(land); steps.append(("river end", land.h.astype(float).copy())); valley.shape(land); steps.append(("valley", land.h.astype(float).copy()))
spots = dict(L1=(-160, 26), L1b=(-120, 45), L2=(127, -156), L2b=(-73, -198), L4=(97, 112), L5=(175, -75), fold=(-88, -78)); tiles = []
def shade(h, x, z, r=26):
    i, j = int((z + 312) * 2), int((x + 256) * 2); c = h[max(i - 2 * r, 0):i + 2 * r, max(j - 2 * r, 0):j + 2 * r]; gz, gx = np.gradient(c, .5); n = np.stack([-gx, np.ones_like(c), -gz], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True); s = 40 + 205 * np.clip(n @ (np.array([-.55, .6, -.58]) / .9992), 0, 1); return Image.fromarray(s.astype("u1")).resize((260, 260), Image.LANCZOS)
for name, (x, z) in spots.items():
    m = np.hypot(land.X - x, land.Z - z) < 20; print(name, " ".join(f"{b[0]}:{np.abs(b[1] - a[1])[m].mean():.2f}/{np.abs(b[1] - a[1])[m].max():.1f}" for a, b in zip(steps, steps[1:]) if np.abs(b[1] - a[1])[m].max() > .02))
raw, wet, end = steps[0][1], steps[-2][1], steps[-1][1]; sheet = Image.new("L", (265 * len(spots), 265 * 3), 255)
for i, p in enumerate(spots.values()):
    for k, h in enumerate((raw, wet, end)): sheet.paste(shade(h, *p), (265 * i, 265 * k))
os.makedirs(os.path.dirname(out), exist_ok=True); sheet.save(out)

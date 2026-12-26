import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from facts import bands
from plot import ground, points
from shade import shade

path, step, wide = sys.argv[1], 0.04, float(sys.argv[2])
store = "try/points-" + os.path.basename(path).split(".")[0] + ".npy"
if not os.path.exists(store):
    np.save(store, points(path).astype("f4"))
p = np.load(store).astype(float)
p = p - np.percentile(p, 0.5, axis=0)
rng = np.random.default_rng(3)
print("points", len(p), "size", p.max(0).round(), "| same place from two halves of the points: agreement, then size in mm, for bumps of 10-20, 20-40, 40-80, 80-160 cm")
sheet = Image.new("L", (4 * 460, (len(sys.argv) - 3 + 3) // 4 * 475), 255)
for k, q in enumerate(sys.argv[3:]):
    name, x, y = q.split(",")
    x, y = float(x), float(y)
    c = p[(np.abs(p[:, 0] - x) < wide / 2 + 1) & (np.abs(p[:, 1] - y) < wide / 2 + 1)]
    side = rng.random(len(c)) < 0.5
    (a, s), (b, t), (h, seen) = ground(c[side], x, y, wide, step), ground(c[~side], x, y, wide, step), ground(c, x, y, wide, step)
    np.savez_compressed(f"try/plan-{name}.npz", h=h.astype("f4"), seen=seen.astype("f4"))
    ok = np.minimum(s, t) > 0.6
    out = []
    for u, v, w in zip(bands(a), bands(b), bands(h)):
        out.append(f"{np.corrcoef(u[ok], v[ok])[0, 1]:.2f} {1000 * np.std(w[ok]):.1f}")
    print(name, "dense", round(len(c) / (wide + 2) ** 2), "seen", round(float(ok.mean()), 2), " | ".join(out), flush=True)
    im = Image.fromarray(shade(h - h.mean(), step)).convert("L").resize((450, 450))
    sheet.paste(im, (k % 4 * 460, k // 4 * 475 + 14))
    ImageDraw.Draw(sheet).text((k % 4 * 460, k // 4 * 475), name, fill=0)
sheet.save("try/halves.png")

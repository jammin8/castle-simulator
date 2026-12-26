import json
import os
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import equal

out = []
for q in sys.argv[2:]:
    name, *v = q.split(",")
    x, z, tx, tz = map(float, v)
    with open(f"real/{name}.vmsh", "rb") as f:
        f.read(4)
        n = np.frombuffer(f.read(8), "<u4")
        p = np.frombuffer(f.read(int(n[0]) * 24), "<f8").reshape(-1, 3)
    d = np.array([tx - x, tz - z])
    tx, tz = np.array([x, z]) + 2.7 * d / np.hypot(*d)
    h = lambda a, b: float(np.median(p[np.hypot(p[:, 0] - a, p[:, 2] - b) < 0.3, 1]))
    out.append(dict(kind="path", mesh=f"real/{name}.vmsh", view=f"fly {x:.2f} {h(x, z) + 1.65:.2f} {z:.2f} {tx:.2f} {h(tx, tz):.2f} {tz:.2f} 44"))
os.makedirs("try/splat", exist_ok=True)
with ThreadPoolExecutor(3) as e:
    list(e.map(lambda t: equal.shoot(t[1]["mesh"], t[1]["view"], "left", 0.028, f"try/splat/{sys.argv[1]}-{t[0]}", None), enumerate(out)))
s = Image.new("L", (4 * 460, (len(out) + 3) // 4 * 370), 255)
for k, q in enumerate(out):
    s.paste(Image.open(f"try/splat/{sys.argv[1]}-{k}.png").convert("L").resize((450, 350)), (k % 4 * 460, k // 4 * 370 + 15))
    ImageDraw.Draw(s).text((k % 4 * 460, k // 4 * 370), f"{k} {q['mesh'][5:-5]}", fill=0)
s.save(f"try/splat/{sys.argv[1]}.png")
json.dump(out, open(f"try/splat/{sys.argv[1]}.json", "w"), indent=1)

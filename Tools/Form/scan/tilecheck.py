import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from shade import shade

STEP = 0.04


def calm(h):
    w = np.ones_like(h)
    return h - ndimage.gaussian_filter(h, 1.3 / STEP) / ndimage.gaussian_filter(w, 1.3 / STEP)


def numbers(h):
    r = []
    for L in (1, 2, 5, 12, 25):
        a = [(h[:-2 * L] + h[2 * L:]) / 2 - h[L:-L], (h[:, :-2 * L] + h[:, 2 * L:]) / 2 - h[:, L:-L]]
        d = -np.concatenate([q.ravel() for q in a]) * 1000
        lo, mid, hi = np.percentile(np.abs(d), [50, 90, 99])
        r.append((lo, mid, hi, ((d ** 3).mean() / (d ** 2).mean() ** 1.5)))
    return r


def line(name, h):
    return f"{name:26s}" + "  ".join(f"{a:5.1f} {b:5.1f} {c:5.0f} {s:5.1f}" for a, b, c, s in numbers(h))


if __name__ == "__main__":
    out, files = sys.argv[1], sys.argv[2:]
    print(" " * 26 + "  ".join(f"{int(L * 4):3d} cm: mid 90% 99% skew".ljust(23) for L in (1, 2, 5, 12, 25)))
    if os.path.exists("try/win.npz") and "real" in files:
        files.remove("real")
        for f in ("try/win.npz", "try/win2.npz"):
            q = np.load(f)
            for h, a in zip(q["h"], json.loads(str(q["about"]))):
                print(line(f"{a['site']} {a['at']} {a['lean']:.0f}", calm(h)))
    cols = 4
    sheet = Image.new("L", (cols * 480, max(1, (len(files) + cols - 1) // cols) * 496), 255)
    d = ImageDraw.Draw(sheet)
    for i, f in enumerate(files):
        h = np.fromfile(f, "<f4")
        n = int(round(len(h) ** 0.5))
        h = h.reshape(n, n)
        print(line(os.path.basename(f), h))
        x, y = i % cols * 480, i // cols * 496
        sheet.paste(Image.fromarray(shade(h[200:360, 200:360], STEP)).resize((476, 476), Image.BICUBIC), (x, y + 16))
        d.text((x + 3, y + 2), os.path.basename(f) + "   6.4 m wide", fill=0)
    if files:
        sheet.save(out)

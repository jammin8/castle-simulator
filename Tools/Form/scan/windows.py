import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from shade import shade

STEP, WIDE = 0.04, int(os.environ.get("WIDE", 160))


def level(h):
    v, u = np.mgrid[0:h.shape[0], 0:h.shape[1]]
    a = np.c_[np.ones(h.size), u.ravel(), v.ravel()]
    k = np.linalg.lstsq(a[::7], h.ravel()[::7], rcond=None)[0]
    return h - (a @ k).reshape(h.shape), float(np.degrees(np.arctan(np.hypot(k[1], k[2]) / STEP)))


def windows(name, h, most, wall):
    ok = np.isfinite(h)
    i = ndimage.distance_transform_edt(~ok, return_distances=False, return_indices=True)
    f = h[tuple(i)]
    found, taken = [], np.zeros(h.shape, bool)
    spots = [(z, x) for z in range(0, h.shape[0] - WIDE, 25) for x in range(0, h.shape[1] - WIDE, 25)]
    np.random.default_rng(3).shuffle(spots)
    for z, x in spots:
        s = np.s_[z:z + WIDE, x:x + WIDE]
        if ok[s].mean() < float(os.environ.get("SEEN", 0.992)) or taken[s].mean() > 0.25:
            continue
        q, lean = level(f[s])
        if lean > float(os.environ.get("LEAN", 42)):
            continue
        g = np.hypot(*np.gradient(f[s], STEP))
        if np.abs(q).max() > float(os.environ.get("HIGH", 1.1)) or (g > 5).mean() > wall:
            continue
        taken[s] = True
        found.append(dict(site=name, at=[int(z), int(x)], lean=round(lean, 1), h=q.astype("f4")))
        if len(found) >= most:
            break
    return found


if __name__ == "__main__":
    out, most = sys.argv[1], int(sys.argv[2])
    all_ = []
    for name in sys.argv[3:]:
        if not os.path.exists(f"try/top-{name}.npy"):
            continue
        q = windows(name, np.load(f"try/top-{name}.npy"), most, float(os.environ.get("WALL", 0.004)))
        print(name, len(q), flush=True)
        all_ += q
    np.savez_compressed(out + ".npz", h=np.stack([q["h"] for q in all_]), about=json.dumps([{k: v for k, v in q.items() if k != "h"} for q in all_]))
    cols = 8
    sheet = Image.new("L", (cols * 200, (len(all_) + cols - 1) // cols * 215), 255)
    d = ImageDraw.Draw(sheet)
    for i, q in enumerate(all_):
        x, y = i % cols * 200, i // cols * 215
        sheet.paste(Image.fromarray(shade(q["h"], STEP)).resize((196, 196), Image.BICUBIC), (x, y + 14))
        d.text((x + 2, y + 1), f"{i} {q['site']} {q['lean']:.0f} deg", fill=0)
    sheet.save(out + ".png")

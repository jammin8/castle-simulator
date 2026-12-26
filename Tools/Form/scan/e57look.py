import sys

import numpy as np
import pye57
from PIL import Image

for path in sys.argv[2:]:
    e = pye57.E57(path)
    h = e.get_header(0)
    d = e.read_scan_raw(0, ignore_unsupported_fields=True)
    print(path, e.scan_count, {k: (len(v), float(np.min(v)), float(np.max(v))) for k, v in d.items()})
    if "cartesianX" in d:
        p = np.c_[d["cartesianX"], d["cartesianY"], d["cartesianZ"]]
    else:
        r, a, b = d["sphericalRange"], d["sphericalAzimuth"], d["sphericalElevation"]
        p = np.c_[r * np.cos(b) * np.cos(a), r * np.cos(b) * np.sin(a), r * np.sin(b)]
    bad = d.get("cartesianInvalidState", d.get("sphericalInvalidState", np.zeros(len(p))))
    p = p[(bad == 0) & (np.abs(p).sum(1) > 0.1)].astype("f4")
    try:
        print("at", h.translation, h.rotation)
    except Exception as x:
        print("no pose", x)
    name = path.split("/")[-1][:-4]
    np.save(f"{sys.argv[1]}/{name}.npy", p)
    r = np.linalg.norm(p, axis=1)
    az, el = np.arctan2(p[:, 1], p[:, 0]), np.arcsin(p[:, 2] / r)
    w = 2400
    i, j = ((np.pi / 2 - el) / np.pi * w / 2).astype(int).clip(0, w // 2 - 1), ((az + np.pi) / (2 * np.pi) * w).astype(int).clip(0, w - 1)
    im = np.full((w // 2, w), np.inf)
    np.minimum.at(im, (i, j), r)
    g = np.where(np.isfinite(im), np.log(im), np.nan)
    gx = np.nan_to_num(np.gradient(g, axis=1))
    s = np.clip(255 * (1 - (np.log(np.clip(im, 1.5, 40)) - 0.4) / 3.4), 0, 255) * 0.6 + 60 + np.clip(gx * 3000, -60, 60)
    Image.fromarray(np.where(np.isfinite(im), np.clip(s, 0, 255), 0).astype("u1")).save(f"{sys.argv[1]}/{name}.png")
    print(name, len(p), "range", np.percentile(r, [1, 50, 99]).round(1), "height", np.percentile(p[:, 2], [1, 50, 99]).round(1))

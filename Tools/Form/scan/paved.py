import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vmsh
from equal import wipe
from stones import numbers


def down(mesh, x0, x1, z0, z1, y, step):
    x, z = np.meshgrid(np.arange(x0, x1, step), np.arange(z0, z1, step))
    with tempfile.TemporaryDirectory(dir="try") as d:
        np.c_[x.ravel(), np.full(x.size, y), z.ravel(), np.zeros(x.size), -np.ones(x.size), np.zeros(x.size)].astype("<f4").tofile(d + "/i")
        subprocess.run(["nice", "bin/view", "rays", mesh, d + "/i", d + "/o", "--threads", "3"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        t = np.fromfile(d + "/o", "<f4").reshape(-1, 6)[:, 0].astype(float)
    return np.where(t < 0, np.nan, y - t).reshape(x.shape)


def grey(h, step, name):
    gy, gx = np.gradient(np.nan_to_num(h, nan=np.nanmedian(h)), step)
    s = np.clip(165 + 190 * (gx * 0.7 + gy * 0.7), 0, 255)
    Image.fromarray(np.where(np.isfinite(h), s, 255).astype("u1")).save(name)


def scaled(src, out, s):
    p, t, k, g = vmsh.load(src)
    wipe(out)
    vmsh.save(out, p * s, t)


if __name__ == "__main__":
    h = down("try/court.vmsh", -24, 24, -88, -44, 23.4, 0.03)
    np.save("try/court-h.npy", h)
    grey(np.where(np.abs(h - np.nanmedian(h)) < 1.2, h, np.nan), 0.03, "try/map-court.png")
    print("court floor", np.nanpercentile(h, [5, 50, 95]))
    for i, step in (("10362792", 0.08), ("10388419", 0.12)):
        p = vmsh.load(f"try/g-{i}.vmsh")[0]
        a, b = p.min(0), p.max(0)
        print(i, a, b)
        if i == "10388419":
            c = np.median(p[(np.abs(p[:, 0]) < 3)], 0)
            a, b = np.array([-24, 0, c[2] - 9]), np.array([24, b[1], c[2] + 9])
        h = down(f"try/g-{i}.vmsh", a[0], b[0], a[2], b[2], b[1] + 1, step)
        grey(h, step, f"try/map-{i}.png")

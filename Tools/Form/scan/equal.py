import os
import subprocess
import tempfile

import numpy as np

import vmsh
from flat import LENS, fan

NX, NY, OVER = 1400, 1088, 1.42
QUIET = dict(check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def close(mesh, view, near):
    eye = ",".join(view.split()[1:4])
    out = near["work"] + ".vmsh"
    r = subprocess.run(["nice", "near/near", mesh, near["now"], near["bank"], out, eye, "26", str(near["cell"]), "1"], capture_output=True, text=True)
    if r.returncode or "became" not in r.stdout:
        raise SystemExit("near layer failed: " + r.stdout[-300:] + r.stderr[-300:])
    subprocess.run(["cp", mesh[:-5] + ".names", out[:-5] + ".names"], check=True)
    print(near["work"].split("/")[-1], r.stdout.strip().splitlines()[-1], flush=True)
    return out


def wipe(path):
    for x in (".vmsh", ".vmsh.tree", ".names"):
        if os.path.exists(path[:-5] + x):
            os.remove(path[:-5] + x)


def shoot(mesh, view, sun, blur, name, near=None):
    used = close(mesh, view, near) if near else mesh
    v = np.array([[float(x) for x in view.split()[1:7]]])
    _, _, _, _, _, ray = fan(v[:, :3], v[:, 3:], NX, NY, OVER)
    ray = ray[0] / np.linalg.norm(ray[0], axis=1)[:, None]
    with tempfile.TemporaryDirectory(dir="try") as d:
        np.c_[np.repeat(v[:, :3], len(ray), 0), ray].astype("<f4").tofile(d + "/i")
        subprocess.run(["nice", "bin/view", "rays", used, d + "/i", d + "/o", "--threads", "2"], **QUIET)
        z = np.fromfile(d + "/o", "<f4").reshape(-1, 6)[:, 0].astype(float)
        p = v[:, :3] + np.where(z < 0, np.nan, z)[:, None] * ray
        p.astype("<f4").tofile(d + "/p")
        step = 2 * np.tan(np.radians(LENS / 2)) * OVER / NX
        subprocess.run(["nice", "near/soften", d + "/p", d + "/q", str(NX), str(NY), str(blur), str(step), ",".join(map(str, v[0, :3])), "2"], check=True)
        p = np.fromfile(d + "/q", "<f4").reshape(-1, 3).astype(float)
    if near:
        wipe(used)
    i = np.arange(NX * NY).reshape(NY, NX)
    a, b, c, e = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel()
    t = np.r_[np.c_[a, c, b], np.c_[b, c, e]]
    ok = np.isfinite(p[:, 0])
    vmsh.save(name + ".vmsh", np.where(ok[:, None], p, v[0, 3:]), t[ok[t].all(1)])
    subprocess.run(["nice", "bin/view", "shot", name + ".vmsh", "v " + view + " sun=" + sun, "--clay", "--man", "no", "--size", "900x700", "--threads", "2", "-o", name + ".png"], **QUIET)
    wipe(name + ".vmsh")

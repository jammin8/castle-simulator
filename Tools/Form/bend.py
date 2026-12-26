import math, os, struct, subprocess, sys, tempfile
import numpy as np
HIT = os.environ.get("FORM_HIT", os.path.expanduser("~/.t3/scratch/vesper-form/out/hit"))


def panels(args):
    out = []
    for a in args:
        name, rest = a.split("=")
        v = [float(q) for q in rest.split(",")]
        out.append((name, v[:3], v[3:6], *(v[6:8] if len(v) > 7 else (4.0, 4.0)), v[8] if len(v) > 8 else 8.0))
    return out


def main():
    mesh, todo = sys.argv[1], panels(sys.argv[2:])
    step = 0.1
    rays, shapes = [], []
    for name, eye, at, wide, high, back in todo:
        d = np.array(at) - np.array(eye)
        d[1] = 0
        d /= np.linalg.norm(d)
        side = np.array([-d[2], 0, d[0]])
        u, y = np.arange(-wide / 2, wide / 2 + 1e-6, step), np.arange(-high / 2, high / 2 + 1e-6, step)
        Y, U = np.meshgrid(y, u, indexing="ij")
        o = np.array(at) - d * back + U[..., None] * side + Y[..., None] * np.array([0, 1.0, 0])
        rays.append(np.concatenate([o, np.broadcast_to(d, o.shape)], -1).reshape(-1, 6))
        shapes.append((U.shape, d))
    with open(mesh, "rb") as f:
        f.read(4)
        n, m = struct.unpack("<II", f.read(8))
    P = np.memmap(mesh, "<f8", "r", 12, (n, 3))
    T = np.memmap(mesh, "<i4", "r", 12 + 24 * n, (m, 3))
    R = np.concatenate(rays)
    with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR", "/tmp")) as t:
        R.astype("<f4").tofile(t + "/i")
        subprocess.run([HIT, mesh, t + "/i", t + "/o"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        h = np.fromfile(t + "/o", "<i4")
    q = T[np.maximum(h, 0)]
    a, b, c = P[q[:, 0]], P[q[:, 1]], P[q[:, 2]]
    N = np.cross(b - a, c - a)
    N /= np.maximum(np.linalg.norm(N, axis=1), 1e-12)[:, None]
    slant = np.einsum("ij,ij->i", N, R[:, 3:])
    depth = np.einsum("ij,ij->i", a - R[:, :3], N) / np.where(abs(slant) < 1e-9, 1e-9, slant)
    good = (h >= 0) & (abs(slant) > 0.35) & (abs(N[:, 1]) < 0.75)
    depth = np.where(good, depth, np.nan)
    print("panel                     bend 10 cm mm   bend 50 cm mm   straight within 0.1 mm   samples")
    at = 0
    for (name, *_), (shape, _) in zip(todo, shapes):
        D = depth[at:at + shape[0] * shape[1]].reshape(shape)
        at += D.size
        r = []
        for k in (1, 5):
            lo, mid, up = D[:-2 * k], D[k:-k], D[2 * k:]
            v = abs(mid - (lo + up) / 2)
            ok = np.isfinite(v) & (abs(mid - lo) < 0.75 * k * step) & (abs(up - mid) < 0.75 * k * step)
            r.append(v[ok] * 1000)
        s = 100 * np.mean(r[0] < 0.1) if len(r[0]) else math.nan
        print(f"{name:24s} {np.median(r[0]) if len(r[0]) else math.nan:14.2f} {np.median(r[1]) if len(r[1]) else math.nan:15.1f} {s:20.1f} %  {len(r[0]):10d}")


main()

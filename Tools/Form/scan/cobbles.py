import os
import subprocess
import sys

import numpy as np
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from equal import wipe
from paved import down, grey, scaled

STEP, FULL = 0.01, 1.6
OURS = [(1.6, -68.2), (2.6, -69.0), (0.2, -69.6), (0.6, -67.0)]
REAL = [(-0.4, -1.2), (0.5, -0.9), (-0.3, 0.2), (0.6, 0.5), (0.4, 1.3)]
SIZES = (0.075, 0.085, 0.10)


def stones(h):
    s = ndimage.gaussian_filter(h, 0.012 / STEP)
    s = s - ndimage.gaussian_filter(s, 0.35 / STEP)
    furrow = ndimage.grey_closing(s, footprint=np.hypot(*np.mgrid[-5:6, -5:6]) <= 5.3) - s
    joint = furrow > max(0.0015, np.quantile(furrow, 0.6))
    d = ndimage.gaussian_filter(ndimage.distance_transform_edt(~joint), 1.5)
    top = (d == ndimage.maximum_filter(d, 9)) & (d > 3)
    mark, n = ndimage.label(top)
    lab = ndimage.watershed_ift(np.clip(255 - 6 * d, 0, 255).astype("u1"), mark)
    lab[joint] = 0
    return s, furrow, joint, lab, n


def facts(h):
    s, furrow, joint, lab, n = stones(h)
    i = np.arange(1, n + 1)
    a = ndimage.sum(lab > 0, lab, i) * STEP ** 2
    ok = a > 0.0025
    wide = 200 * np.sqrt(a[ok] / np.pi)
    dome, face = [], []
    for k in i[ok]:
        m = lab == k
        q = ndimage.distance_transform_edt(np.pad(m[np.ix_(*[np.arange(*np.flatnonzero(m.any(1 - x))[[0, -1]] + [0, 1]) for x in (0, 1)])], 1))[1:-1, 1:-1]
        box = np.ix_(*[np.arange(*np.flatnonzero(m.any(1 - x))[[0, -1]] + [0, 1]) for x in (0, 1)])
        z = s[box]
        mid, rim = q > 0.6 * q.max(), (q > 0) & (q <= 2)
        dome.append(1000 * (np.median(z[mid]) - np.median(z[rim])))
        y, x = np.nonzero(q > 2)
        if len(y) > 30:
            A = np.c_[x, y, np.ones(len(y))]
            v = z[y, x]
            face.append(1000 * np.std(v - A @ np.linalg.lstsq(A, v, rcond=None)[0]))
    return dict(stone=np.median(wide), spread=np.quantile(wide, .9) / np.quantile(wide, .1), dome=np.median(dome), dome_wide=100 * np.median(np.array(dome) / 10 / wide), dome_unlike=np.quantile(dome, .9) - np.quantile(dome, .1), face=np.median(face), joint=1000 * np.quantile(furrow, .95), swell=1000 * np.std(ndimage.gaussian_filter(h, .35 / STEP) - np.mean(h)))


if __name__ == "__main__":
    ours = []
    for k, (x, z) in enumerate(OURS):
        f = f"try/court-{k}.vmsh"
        subprocess.run(["nice", os.environ.get("NEAR", "../../vesper-learned/pave-7/near"), os.environ.get("ROUND", "../rounds/round-9/world.vmsh"), "../nine/now", "slope/bank-lg", f, f"{x},22.4,{z}", os.environ.get("REACH", "16"), "0.04"], env=dict(os.environ, NEAR_CLOSE="0.33"), check=True, stdout=subprocess.DEVNULL)
        h = down(f, x - FULL / 2, x + FULL / 2, z - FULL / 2, z + FULL / 2, 23.0, STEP)
        wipe(f)
        ours.append(np.where(np.isfinite(h), h, np.nanmedian(h)))
        grey(ours[-1], STEP, f"try/pc-{k}.png")
    a = [facts(h) for h in ours]
    rows = {"ours": a}
    for s in SIZES:
        scaled("try/g-10362792.vmsh", "try/floor.vmsh", s)
        b = [down("try/floor.vmsh", x * s / 0.085 - FULL / 2, x * s / 0.085 + FULL / 2, z * s / 0.085 - FULL / 2, z * s / 0.085 + FULL / 2, 5, STEP) for x, z in REAL]
        b = [np.where(np.isfinite(h), h, np.nanmedian(h)) for h in b if np.isfinite(h).mean() > 0.97]
        rows[f"real x{s} ({len(b)})"] = [facts(h) for h in b]
        if s == 0.085:
            for k, h in enumerate(b[:4]):
                grey(h, STEP, f"try/pr-{k}.png")
    print("middle values |", " | ".join(rows))
    for k in a[0]:
        print(f"{k:12s} " + " | ".join(f"{np.median([q[k] for q in v]):6.2f}" for v in rows.values()))

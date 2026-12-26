import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_ways as W


def main():
    now, chips, old, new, cut, dst = sys.argv[1:7]; H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); P, F, K = W.read(chips); lab = np.arange(len(P))
    while True:
        n = lab.copy(); q = lab[F].min(1); [np.minimum.at(n, F[:, k], q) for k in range(3)]; n = n[n]
        if (n == lab).all(): break
        lab = n
    ids, who = np.unique(lab, return_inverse=True); N = len(ids); lo, hi = np.full((N, 3), 1e9), np.full((N, 3), -1e9); np.minimum.at(lo, who, P); np.maximum.at(hi, who, P); mid = (lo + hi) / 2; box = np.array([[mid[:, 0].min() - 1, 0, mid[:, 2].min() - 1], [mid[:, 0].max() + 1, 0, mid[:, 2].max() + 1]])
    rays = []
    for f in (old, new, cut): p, t, _ = W.read(f); rays.append(W.Rays(p, t, box, 1))
    keep = np.ones(N, bool); gone = [0, 0]; changed = 0; down = np.zeros(N); settle = float(os.environ.get('SETTLE', 0))
    for i in range(N):
        x, z = mid[i, 0] + .0013, mid[i, 2] + .0017; hits = lambda r, x=x, z=z: np.asarray(r.hits(x, z, True)[0]); a, b = hits(rays[0]), hits(rays[1])
        if len(a) == len(b) and (len(a) == 0 or abs(np.sort(a) - np.sort(b)).max() < .02): continue
        changed += 1; r = .35 * (hi[i] - lo[i]); best = -99.0; over = 0; feet = []
        for dx, dz in ((0, 0), (r[0], 0), (-r[0], 0), (0, r[2]), (0, -r[2])):
            h, u = rays[1].hits(x + dx, z + dz, True); h = np.asarray(h); land = float(H[int(round((z + dz + 312) * 4)), int(round((x + dx + 256) * 4))]); c = hits(rays[2], x + dx, z + dz); land = min(land, c.min()) if len(c) else land; under = h[h < mid[i, 1] + .1]; feet.append(max(land, under.max() if len(under) else -99)); best = max(best, feet[-1]); over += (np.where(np.asarray(u), -1, 1) * (h > hi[i, 1])).sum() != 0 if len(h) else 0
        if over >= 4: keep[i] = 0; gone[0] += 1
        elif best < lo[i, 1] - .06:
            tall = hi[i, 1] - lo[i, 1]; fall = lo[i, 1] - float(np.median(feet)) + .3 * tall
            if fall < settle and max(feet) - min(feet) < .75 * tall: down[i] = fall
            else: keep[i] = 0; gone[1] += 1
    P = P.copy(); P[:, 1] -= down[who]; k = keep[who[F[:, 0]]]; F, K = F[k], K[k]; used = np.unique(F); back = np.zeros(len(P), int); back[used] = np.arange(len(used)); P, F = P[used], back[F]
    open(dst, "wb").write(b"VMSH" + np.array([len(P), len(F)], "<u4").tobytes() + P.astype("<f8").tobytes() + F.astype("<i4").tobytes() + K.astype("u1").tobytes() + np.zeros(len(F), "<i4").tobytes()); print(os.path.basename(chips), "stones", N, "on changed rock", changed, "taken out: inside", gone[0], "hanging", gone[1], "settled", int((down > 0).sum()), "median fall", round(float(np.median(down[down > 0])), 2) if (down > 0).any() else 0)


if __name__ == "__main__": main()

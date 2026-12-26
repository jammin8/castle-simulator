import json, os, sys
import numpy as np
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_one as O, crag_scarp as S
TIERS = {"nwest": (-9.4, 9.2, 2.6, 7.5, 1601), "ncorner": (-5.2, 4.6, 2.0, 5.5, 1603), "neast": (-9.8, -4.0, 2.6, 8.0, 1607), "prom": (-10.2, 10.2, 2.4, 8.0, 1609), "pass": (-5.2, 5.2, 1.6, 3.6, 1605)}


def main():
    now, dst = sys.argv[1:3]; H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049).astype(float); out = {}
    for nm, (a, b, near, far, seed) in TIERS.items():
        pl = S.PLACES[nm]; R3, o3 = O.frame_of(pl); g = np.random.default_rng(seed); l = (np.array([(p, y, q) for p, q, y in pl["line"]], float) - o3) @ R3.T; l = l[np.argsort(l[:, 0])]
        xs = np.arange(a, b + .01, .4); s = np.arange(0, 12.01, .25); edge = np.interp(xs, l[:, 0], l[:, 2]); rim = np.interp(xs, l[:, 0], l[:, 1]) + o3[1]; q = np.stack([np.repeat(xs[:, None], len(s), 1), np.zeros((len(xs), len(s))), edge[:, None] + s], -1) @ R3 + o3
        land = nd.gaussian_filter(nd.map_coordinates(H, [(q[..., 2] + 312) * 4, (q[..., 0] + 256) * 4], order=1), (1.5, 1)); at = lambda i, d: np.interp(d, s, land[i]); score = np.array([[min(at(i, d - 1.8), rim[i] - 1.2) - at(i, d + 1.2) if near <= d <= far else -9 for d in s] for i in range(len(xs))]); score = nd.gaussian_filter(score, (2, 0))
        cost = np.full(score.shape, -1e9); cost[0] = score[0]; back = np.zeros(score.shape, int)
        for i in range(1, len(xs)):
            for j in range(len(s)):
                k = np.arange(max(0, j - 2), min(len(s), j + 3)); v = cost[i - 1, k] - .5 * abs(k - j); back[i, j] = k[v.argmax()]; cost[i, j] = v.max() + score[i, j]
        j = [int(cost[-1].argmax())]
        for i in range(len(xs) - 1, 0, -1): j.append(back[i, j[-1]])
        d = nd.gaussian_filter1d(s[j[::-1]], 1.5) + .45 * nd.gaussian_filter1d(g.normal(size=len(xs)), 2, mode="wrap") * 2.6; top = nd.gaussian_filter1d([min(at(i, d[i] - 1.8), rim[i] - 1.0) for i in range(len(xs))], 2) + .15; foot = np.array([at(i, d[i] + 1.2) for i in range(len(xs))]); w = np.stack([xs, xs * 0, edge + d], 1) @ R3 + o3
        out[nm + "2"] = dict(base=nm, turn=pl["turn"], line=[(round(float(w[i, 0]), 2), round(float(w[i, 2]), 2), round(float(top[i]), 2)) for i in list(range(0, len(xs), 4)) + ([len(xs) - 1] if (len(xs) - 1) % 4 else [])], foot=round(float(foot.min()), 1), seed=seed); print(nm + "2", "out", np.round(d[::4], 1), "top", np.round(top[::4], 1), "foot", np.round(foot[::4], 1))
    json.dump(out, open(dst, "w"))


if __name__ == "__main__": main()

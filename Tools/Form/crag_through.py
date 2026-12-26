import json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_ways as W, plan
def main():
    now, keep, out = sys.argv[1:4]; H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); E = 3 - np.fromfile(keep, "u1").reshape(1153, 1025) / 40.0; V, F, o = [], [], 0
    for f in sys.argv[4:]: P, T, _ = W.read(f); V.append(P); F.append(T + o); o += len(P)
    P, F = np.concatenate(V), np.concatenate(F); T = P[F]; lo, hi = T.min(1), T.max(1); h = lambda x, z: H[np.round((z + 312) * 4).astype(int), np.round((x + 256) * 4).astype(int)]; e = lambda x, z: E[np.round((z + 312) * 2).astype(int), np.round((x + 256) * 2).astype(int)]; bad = []; seen = 0
    for name, w in plan.WALLS.items():
        for a, b in zip(w["line"], w["line"][1:]):
            a, b = np.array(a, float), np.array(b, float); L = np.hypot(*(b - a)); u = (b - a) / max(L, 1e-9); n = np.array([-u[1], u[0]])
            if L < .3: continue
            c = np.vstack([a, b]); k = (hi[:, 0] > c[:, 0].min() - 10) & (lo[:, 0] < c[:, 0].max() + 10) & (hi[:, 2] > c[:, 1].min() - 10) & (lo[:, 2] < c[:, 1].max() + 10)
            if not k.any(): continue
            Q = T[k].reshape(-1, 3); d = Q[:, [0, 2]] - a; turn = []
            for sg in (-1, 1):
                for tilt in (0, .35, .7): R = np.c_[d @ u, d @ n, Q[:, 1] + tilt * sg * (d @ n)]; turn.append((sg, tilt, W.Rays(R, np.arange(len(R)).reshape(-1, 3), np.array([[0, 0, R[:, 2].min()], [L, 0, R[:, 2].max()]]), 0)))
            for s in np.arange(.15, L, .3):
                q = a + u * s; y0 = float(h(*q)); r = np.arange(0, 9, .25)
                for y in np.arange(y0 - 5, y0 - .35, .25):
                    for sg, tilt, rays in turn:
                        g = rays.hits(s, y)
                        x = q[:, None] + n[:, None] * r * sg
                        if e(*x[:, 16]) < 2: continue
                        gh = h(x[0], x[1]); 
                        
                        if gh[-1] > y - tilt * r[-1] - .2: continue
                        seen += 1
                        if not ((g * sg > -w["thick"] / 2 - 2.5) & (g * sg < 9)).any(): bad.append([name if isinstance(name, str) else int(name), float(q[0]), float(y), float(q[1]), sg, tilt])
    print("lines of sight", seen, "through the rock", len(bad)); cells = {}
    for b in bad: cells.setdefault((b[0], round(b[1] / 3), round(b[3] / 3), b[4]), []).append(b)
    for k, v in sorted(cells.items(), key=lambda t: -len(t[1]))[:25]: v = np.array([q[1:4] for q in v]); print("  wall", k[0], "side", k[3], v.mean(0).round(1), len(v))
    json.dump(bad, open(out, "w"))
if __name__ == "__main__": main()

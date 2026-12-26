import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_ways as W
LIMIT = {"postern": 0.18, "screepass": 0.18}
def main():
    land, notes, keep = sys.argv[1:4]; files = sys.argv[4:]; H = np.fromfile(land + "/top.f32", "<f4").reshape(2305, 2049); E = 3 - np.fromfile(keep, "u1").reshape(1153, 1025) / 40.0; parts = [W.read(f)[:2] for f in files]; tall = 0
    def grid(G, x, z, d):
        u, v = (x + 256) / d, (z + 312) / d; i, j = int(u), int(v); a, b = u - i, v - j; return (G[j, i] * (1 - a) + G[j, i + 1] * a) * (1 - b) + (G[j + 1, i] * (1 - a) + G[j + 1, i + 1] * a) * b
    for name in ("postern", "screepass", "ravine-floor", "water", "water-path", "crag-path", "dripping-stair", "gully-path"):
        half = W.WAYS.get(name, (0.6,))[0]; limit = LIMIT.get(name, 0.45)
        for road in W.lines(notes, name):
            rays = [W.Rays(P, F, road) for P, F in parts]; S, C, D, _ = W.sample(rays[0], road, half); O = np.linspace(-half, half, 5); Y = np.full((len(S), 5), np.nan)
            for i, (c, t) in enumerate(zip(C, D)):
                for k, o in enumerate(O):
                    x, z = c[0] - t[2] * o, c[2] + t[0] * o; e = grid(E, x, z, 0.5); h = [r.floor(x, c[1], z) for r in rays]; h = [v for v in h if v == v]
                    if e < 1.0: g = grid(H, x, z, 0.25); h = [v for v in h if g < v < g + 1.5] + [g]; h = [max(h)]
                    if h: Y[i, k] = h[int(np.argmin(np.abs(np.array(h) - c[1])))]
            j = np.nan_to_num(np.abs(np.diff(Y, axis=0))).max(1); b = np.where(j > limit + 0.005)[0]; print(f"{name}: {len(S)} spots, highest step {j.max(initial=0):.2f} m, over {limit}: {len(b)}, no floor {np.isnan(Y).any(1).sum()}"); tall += len(b)
            for i in b[:: max(1, len(b) // 12)]: print(f"   {S[i]:.1f} ({C[i, 0]:.1f},{C[i, 2]:.1f}) plan {C[i, 1]:.2f}", Y[i].round(2), Y[i + 1].round(2))
    print("over in all", tall)
if __name__ == "__main__": main()

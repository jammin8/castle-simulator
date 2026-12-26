import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_ways as W
def main():
    rock, chips, dst = sys.argv[1:4]; P, F, _ = W.read(rock); b = open(chips, "rb").read(); n, t = (int(v) for v in np.frombuffer(b, "<u4", 2, 4)); o = 12 + 24 * n; Q = np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3).copy(); T = np.frombuffer(b, "<i4", 3 * t, o).reshape(-1, 3); K = np.frombuffer(b, "u1", t, o + 12 * t); G = np.frombuffer(b, "<i4", t, o + 13 * t)
    if not t: open(dst, "wb").write(b); return
    rays = W.Rays(P, F, np.array([[Q[:, 0].min(), 0, Q[:, 2].min()], [Q[:, 0].max(), 0, Q[:, 2].max()]]), 1); keep = np.ones(t, bool); order = np.argsort(G, kind="stable"); cuts = np.flatnonzero(np.r_[True, np.diff(G[order]) != 0, True]); moved = gone = buried = 0
    for a, c in zip(cuts, cuts[1:]):
        f = order[a:c]; v = np.unique(T[f]); q = Q[v]; m = q.mean(0); low, high = q[:, 1].min(), q[:, 1].max(); h, up = rays.hits(m[0], m[2], True)
        if not len(h): continue
        tops = h[up]; near = tops[(tops < high + .02)]; over = tops[(tops >= high + .02)]
        if len(over) and not ((h[~up] > high - .02) & (h[~up] < over.min())).any(): keep[f] = False; buried += 1; continue
        if not len(near): keep[f] = False; gone += 1; continue
        gap = low - near.max()
        if gap > .55: keep[f] = False; gone += 1
        elif gap > .015: Q[v, 1] -= gap + min(.02, .2 * (high - low)); moved += 1
    T, K, G = T[keep], K[keep], G[keep]; u, i = np.unique(T, return_inverse=True); G = np.unique(G, return_inverse=True)[1]; open(dst, "wb").write(b"VMSH" + np.array([len(u), len(T)], "<u4").tobytes() + Q[u].astype("<f8").tobytes() + i.reshape(-1, 3).astype("<i4").tobytes() + K.tobytes() + G.astype("<i4").tobytes()); print(os.path.basename(chips), len(cuts) - 1, "stones: let down", moved, "too high", gone, "buried", buried, "triangles", t, "to", len(T))
if __name__ == "__main__": main()

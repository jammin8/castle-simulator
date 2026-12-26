import sys, struct, numpy as np
b = open(sys.argv[1], "rb").read(); x0, z0, st = struct.unpack("<3f", b[8:20]); nx, nz, n, co = struct.unpack("<4I", b[20:36]); a = 256
def take(m, t):
    global a
    v = np.frombuffer(b, t, m, a); a += (m * v.itemsize + 63) // 64 * 64; return v
start = take(nx * nz + 1, "<u4").astype(np.int64); y = take(n, "<f4"); take(n, "<u4"); area = take(n, "<u4"); [take(n, "u1") for _ in range(4)]; take(co * 3, "<f4"); region = take(co, "<u4"); cell = np.repeat(np.arange(nx * nz), np.diff(start)); X = x0 + (cell % nx + .5) * st; Z = z0 + (cell // nx + .5) * st; R = np.where(area < co, region[np.minimum(area, co - 1)], 2**32 - 1)
for name, x, h, z in (("Drowned Hut", 115.4, 6.7, 72.6), ("SW stair door 3", -18.7, 33.6, -59.5), ("weaver loft", -9.9, 12.87, -28.5), ("old hall loft", -12.4, 12.7, -21.9), ("West gallery", -28.1, 22.1, -42.1), ("stand 27", -21.5, 10.3, -3)):
    m = np.flatnonzero((np.hypot(X - x, Z - z) < .8) & (abs(y - h) < .5))
    for r in np.unique(R[m]):
        k = R == r; print(name, "region", r, f"{k.sum() * st * st:.0f} m2, x {X[k].min():.1f}..{X[k].max():.1f}, z {Z[k].min():.1f}..{Z[k].max():.1f}, y {y[k].min():.1f}..{y[k].max():.1f}")
        if 0 < r < 2**32 - 1 and k.sum() < 200000:
            from scipy.spatial import cKDTree
            o = np.flatnonzero((R == 0) & (X > X[k].min() - 2) & (X < X[k].max() + 2) & (Z > Z[k].min() - 2) & (Z < Z[k].max() + 2)); 
            if len(o): d, i = cKDTree(np.c_[X[o], Z[o], y[o]]).query(np.c_[X[k], Z[k], y[k]]); j = d.argmin(); K = np.flatnonzero(k); print("    nearest open floor", np.round([X[K[j]], y[K[j]], Z[K[j]]], 2).tolist(), "to", np.round([X[o[i[j]]], y[o[i[j]]], Z[o[i[j]]]], 2).tolist())

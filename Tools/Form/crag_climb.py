import heapq, sys
import numpy as np


def heights(v, t, box, s, lid):
    x0, x1, z0, z1 = box; nx, nz = int(round((x1 - x0) / s)), int(round((z1 - z0) / s)); C = v[t]; k = (C[:, :, 0].max(1) > x0) & (C[:, :, 0].min(1) < x1) & (C[:, :, 2].max(1) > z0) & (C[:, :, 2].min(1) < z1); hit = [[] for _ in range(nx * nz)]; ids = np.flatnonzero(k)
    for n in ids:
        a, b, c = C[n]; e = (b[0] - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (b[2] - a[2])
        if abs(e) < 1e-10: continue
        i0, i1 = max(0, int((min(a[0], b[0], c[0]) - x0) / s - .5)), min(nx - 1, int((max(a[0], b[0], c[0]) - x0) / s + .5)); j0, j1 = max(0, int((min(a[2], b[2], c[2]) - z0) / s - .5)), min(nz - 1, int((max(a[2], b[2], c[2]) - z0) / s + .5))
        if i1 < i0 or j1 < j0: continue
        I, J = np.meshgrid(np.arange(i0, i1 + 1), np.arange(j0, j1 + 1), indexing="ij"); x, z = x0 + (I + .5) * s + 1.3e-4, z0 + (J + .5) * s + 1.7e-4; u = ((x - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (z - a[2])) / e; w = ((b[0] - a[0]) * (z - a[2]) - (x - a[0]) * (b[2] - a[2])) / e; q = (u >= 0) & (w >= 0) & (u + w <= 1); y = a[1] + u * (b[1] - a[1]) + w * (c[1] - a[1])
        for i, j, h in zip(I[q], J[q], y[q]): hit[i * nz + j].append((h, e < 0, n))
    H = np.full((nx, nz), np.nan); W = np.full((nx, nz), -1)
    for m, l in enumerate(hit):
        for h, up, n in sorted(l):
            if h > lid: break
            H.flat[m], W.flat[m] = (h, n) if up else (np.nan, -1)
    return H, W


def easiest(H, s, start, goal, foot=.25):
    from scipy import ndimage as nd
    r = max(1, int(round(foot / s / 2))); L = nd.generic_filter(np.nan_to_num(H, nan=99.), np.median, size=2 * r + 1); L[np.isnan(H)] = 99; near = [(i, j) for i in range(-4, 5) for j in range(-4, 5) if 0 < np.hypot(i, j) * s <= .45]; best = np.full(H.shape, np.inf); back = {}; heap = []
    for p in zip(*np.nonzero(start & (L < 90))): best[p] = 0; heap.append((0., p))
    heapq.heapify(heap)
    while heap:
        c, p = heapq.heappop(heap)
        if c > best[p]: continue
        if goal[p]:
            way = [p]
            while way[-1] in back: way.append(back[way[-1]])
            return c, way[::-1], L
        for d in near:
            q = (p[0] + d[0], p[1] + d[1])
            if not (0 <= q[0] < H.shape[0] and 0 <= q[1] < H.shape[1]) or L[q] > 90: continue
            k = max(c, L[q] - L[p])
            if k < best[q] - 1e-6: best[q] = k; back[q] = p; heapq.heappush(heap, (k, q))
    return np.inf, [], L


def main():
    d = np.load(sys.argv[1]); s = .1; box = (-26., -8., -3., 7.); H, W = heights(d["v"], d["t"], box, s, 11.6); X = box[0] + (np.arange(H.shape[0]) + .5) * s; Z = box[2] + (np.arange(H.shape[1]) + .5) * s; X, Z = np.meshgrid(X, Z, indexing="ij"); start = (H < 5.6) & (Z > 3)
    np.savez_compressed("/tmp/climb.npz", H=H, X=X, Z=Z)
    for name, x, z, r, y in (("Outlet", -21.7, -1.75, .5, 9.3), ("ledge under the slits", -15.0, .5, .5, 8.2)):
        goal = (np.hypot(X - x, Z - z) < r) & (H > y); c, w, L = easiest(H, s, start, goal); print(f"{name}: hardest single rise {c:.2f} m"); u = [(L[a], L[b], X[b], Z[b]) for a, b in zip(w, w[1:]) if L[b] - L[a] > .35]; print("   way:", " ".join(f"({X[b]:.1f},{Z[b]:.1f}){L[b]:.1f}" for b in w[::5]))



if __name__ == "__main__": main()

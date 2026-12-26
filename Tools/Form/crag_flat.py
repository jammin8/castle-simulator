import sys, numpy as np
for path in sys.argv[1:]:
    b = open(path, "rb").read(); n, t = np.frombuffer(b, "<u4", 2, 4); P = np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3); F = np.frombuffer(b, "<i4", 3 * t, 12 + 24 * int(n)).reshape(-1, 3); N = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]); A = np.linalg.norm(N, axis=1); up = N[:, 1] / np.maximum(A, 1e-12); k = up > -0.2; print(path.split("/")[-1], int(t), "triangles; share under 15 degrees", f"{A[up > np.cos(np.radians(15))].sum() / A[k].sum():.1%}")

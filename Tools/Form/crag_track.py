import sys, os, importlib.util, ast
import numpy as np
b = open(sys.argv[1], "rb").read(); n, t = np.frombuffer(b, "<u4", 2, 4); P = np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3); F = np.frombuffer(b, "<i4", 3 * t, 12 + 24 * int(n)).reshape(-1, 3)
tree = ast.parse(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "crag_build.py")).read()); L = np.array(next(ast.literal_eval(q.value) for q in tree.body if isinstance(q, ast.Assign) and getattr(q.targets[0], "id", "") == "GOAT"), float)
T = P[F]; lo, hi = T.min(1), T.max(1); k = (hi[:, 0] > L[:, 0].min() - 1) & (lo[:, 0] < L[:, 0].max() + 1) & (hi[:, 2] > L[:, 1].min() - 1) & (lo[:, 2] < L[:, 1].max() + 1); T = T[k]
def hits(x, z):
    A, B, C = T[:, 0], T[:, 1], T[:, 2]; d = (B[:, 0] - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (B[:, 2] - A[:, 2]); d = np.where(np.abs(d) < 1e-12, 1e9, d); u = ((x - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (z - A[:, 2])) / d; v = ((B[:, 0] - A[:, 0]) * (z - A[:, 2]) - (x - A[:, 0]) * (B[:, 2] - A[:, 2])) / d; i = (u >= 0) & (v >= 0) & (u + v <= 1) & (np.abs(d) < 1e8); return np.sort(A[i, 1] + u[i] * (B[i, 1] - A[i, 1]) + v[i] * (C[i, 1] - A[i, 1]))
last = None; big = []; low = []; lost = 0; m = 0
for a, c in zip(L, L[1:]):
    l = np.hypot(*(c - a)[:2])
    for s in np.arange(0, l, 0.1):
        q = a + (c - a) * s / l; best = None; m += 1
        h = hits(q[0], q[1]); under = h[h < q[2] + 0.9]
        if not len(under): lost += 1; last = None; continue
        y = under[-1]; over = h[h > y + 0.02]
        if len(over) and over[0] - y < 1.9: low.append((round(q[0], 1), round(q[1], 1), round(over[0] - y, 2)))
        if last is not None and abs(y - last) > 0.5: big.append((round(q[0], 1), round(q[1], 1), round(y - last, 2)))
        last = y
print("goat track:", m, "points,", lost, "without rock; steps over 0.5 m in 10 cm:", big, "; air under 1.9 m:", len(low), low[:4])

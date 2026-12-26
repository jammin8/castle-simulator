import sys
import numpy as np
base, only = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else ""
with open(base + ".vmsh", "rb") as f:
    f.read(4)
    nv, nt = np.fromfile(f, "<u4", 2)
    p = np.fromfile(f, "<f8", 3 * nv).reshape(-1, 3)
    t = np.fromfile(f, "<i4", 3 * nt).reshape(-1, 3)
A, B, C = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
low, high = np.minimum(np.minimum(A, B), C), np.maximum(np.maximum(A, B), C)


def cast(o, d, far):
    e = o + d * far
    a, b = np.minimum(o, e) - 0.01, np.maximum(o, e) + 0.01
    k = np.flatnonzero(((low <= b) & (high >= a)).all(1))
    if not len(k):
        return far
    u, v = B[k] - A[k], C[k] - A[k]
    h = np.cross(d, v)
    q = (u * h).sum(1)
    ok = np.abs(q) > 1e-12
    k, u, v, h, q = k[ok], u[ok], v[ok], h[ok], q[ok]
    s = o - A[k]
    x = (s * h).sum(1) / q
    g = np.cross(s, u)
    y = (g @ d) / q
    r = (v * g).sum(1) / q
    hit = (x >= -1e-9) & (y >= -1e-9) & (x + y <= 1 + 1e-9) & (r > 1e-4)
    return float(r[hit].min()) if hit.any() else far


bad = count = 0
for line in open(base + ".places"):
    w = line.split()
    if w[0] != "slit" or only not in w[1]:
        continue
    at, face, tall = np.array(w[2:5], float), np.array([float(w[5]), 0, float(w[6])]), float(w[8])
    face /= np.linalg.norm(face)
    count += 1
    eye = at + face * 0.06 + np.array([0, tall * 0.55, 0])
    out = []
    for turn in (-0.12, 0.0, 0.12):
        c, s = np.cos(turn), np.sin(turn)
        d = np.array([face[0] * c - face[2] * s, -0.05, face[0] * s + face[2] * c])
        out.append(cast(eye, d / np.linalg.norm(d), 12.0))
    drop = cast(at + face * 0.7 + np.array([0, 0.3, 0]), np.array([0, -1.0, 0.0]), 40.0) - 0.3
    inside = cast(eye - face * 0.12, -face, 6.0)
    say = []
    if "cap_house" not in w[1] and (out[1] < 3 or max(out) < 5):
        say.append("BLOCKED %.1f %.1f %.1f" % tuple(out))
    if drop < 2.4 and "light" not in w[1] and "merlon" not in w[1] and "window" not in w[1]:
        say.append("LOW %.2f" % drop)
    if inside < 0.45:
        say.append("NO RECESS %.2f" % inside)
    if say:
        bad += 1
        print(w[1], "at %.1f %.1f %.1f" % tuple(at), *say)
print(count, "slits,", bad, "with faults")

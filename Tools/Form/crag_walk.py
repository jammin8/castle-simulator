import subprocess, sys, numpy as np
mesh, look, out = sys.argv[1:4]
q = [l.split() for l in open(sys.argv[4]) if l.startswith("notch")][0]; half, gap, count = float(q[2]), float(q[4]), int(q[5]); P = np.array(q[6:6 + 3 * count], float).reshape(count, 3); line = P[:, [0, 2]]
seg = np.hypot(*np.diff(line, axis=0).T); run = np.r_[0, np.cumsum(seg)]; S = np.arange(0, run[-1], 0.25); X = np.c_[np.interp(S, run, line[:, 0]), np.interp(S, run, line[:, 1])]; T = np.gradient(X, axis=0); T /= np.linalg.norm(T, axis=1)[:, None]; N = np.c_[-T[:, 1], T[:, 0]]; Y = np.interp(S, run, P[:, 1])
W = np.arange(-1.6, 1.601, 0.08); probes = []
for p, n, y in zip(X, N, Y):
    for w in W: q = p + n * w; probes.append((q[0], y + 1.15, q[1], 0, -1, 0)); probes.append((q[0], y + 1.15, q[1], 0, 1, 0))
open(out, "w").write("".join("probe " + " ".join(f"{v:.4f}" for v in q) + "\n" for q in probes))
r = np.array([float(v) for v in subprocess.run([look, mesh, out, "/tmp"], capture_output=True, text=True).stdout.split()]).reshape(len(S), len(W), 2)
down = np.where(r[:, :, 0] < 0, 99, r[:, :, 0]); up = np.where(r[:, :, 1] < 0, 99, r[:, :, 1]); floor = Y[:, None] + 1.15 - down
ok = (down > 0.35) & (down < 1.75) & (up + down >= 1.8); prev = None
for i in range(len(S)):
    best = (0, 0, 0); a = 0
    while a < len(W):
        if not ok[i, a]: a += 1; continue
        b = a
        while b + 1 < len(W) and ok[i, b + 1] and abs(floor[i, b + 1] - floor[i, b]) < 0.12: b += 1
        if (b - a + 1) * 0.08 > best[0]: best = ((b - a + 1) * 0.08, W[(a + b) // 2], floor[i, (a + b) // 2])
        a = b + 1
    step = "" if prev is None or not best[0] else f"step {best[2] - prev:+.2f}"; prev = best[2] if best[0] else prev
    print(f"{S[i]:6.2f} x {X[i, 0]:.2f} z {X[i, 1]:.2f} plan {Y[i]:.2f} clear {best[0]:.2f} at {best[1]:+.2f} floor {best[2]:.2f} {step} {'gap' if abs(S[i] - gap) < 0.7 else 'NARROW' if best[0] < 0.6 else ''}")

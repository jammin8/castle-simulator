import struct, subprocess, sys, tempfile
import numpy as np

def main():
    mesh, views, hit, out = sys.argv[1:5]
    with open(mesh, "rb") as f: f.read(4); n, m = struct.unpack("<II", f.read(8))
    P = np.memmap(mesh, "<f8", "r", 12, (n, 3)); T = np.memmap(mesh, "<i4", "r", 12 + 24 * n, (m, 3)); top = float(np.array(P[:, 1]).max()) + 10
    rows = [l.split() for l in open(views) if len(l.split()) >= 9 and l.split()[1] in ("fly", "stand")]; ask = [(float(q[2]), y, float(q[4]), 0, -1, 0) for q in rows for y in ((top if q[3] == "-" else float(q[3]) + 2.5), top)]
    with tempfile.TemporaryDirectory() as t: np.array(ask, "<f4").tofile(t + "/i"); subprocess.run([hit, mesh, t + "/i", t + "/o"], check=True); h = np.fromfile(t + "/o", "<i4").reshape(-1, 2)
    with open(out, "w") as o:
        for q, pair in zip(rows, h):
            y = None if q[3] == "-" else float(q[3])
            if q[1] == "stand":
                for k in pair:
                    if k < 0: continue
                    a, b, c = P[T[k]]; w = np.cross(b - a, c - a)
                    if w[1] <= 0: continue
                    y = a[1] - (w[0] * (float(q[2]) - a[0]) + w[2] * (float(q[4]) - a[2])) / w[1]; break
                else: sys.exit(f"no floor under {q[0]}")
                y += 1.65
            if y is None: sys.exit(f"{q[0]} has no height")
            q[1] = "fly"; q[3] = f"{y:.3f}"; q[6] = q[3] if q[6] == "-" else q[6]; o.write(" ".join(q) + "\n")

main()

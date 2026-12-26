import os, sys, subprocess, tempfile
import numpy as np
mesh, ways, out, hit = sys.argv[1:5]
SKIP = ("flue", "drain", "latrine", "gutter", "sink", "channel", "conduit", "chute", "water_", "smoke", "window")
STEP, HALF = .2, .22
raw = open(mesh, "rb").read(12); n, m = np.frombuffer(raw, "<u4", 2, 4)
P = np.memmap(mesh, "<f8", "r", 12, (n, 3)); F = np.memmap(mesh, "<i4", "r", 12 + 24 * int(n), (m, 3))
lines = []
for row in open(ways):
    q = row.split()
    if len(q) < 4 or any(k in q[0] for k in SKIP): continue
    pts = np.array([[float(v) for v in c.split(",")[:3]] for c in q[2:] if c.count(",") >= 2])
    if len(pts) > 1: lines.append((q[0], q[1], pts))
rays, tags = [], []
def ray(o, d, tag): rays.append(np.r_[o, d]); tags.append(tag)
turns = [np.array([np.cos(a), 0, np.sin(a)]) for a in np.arange(8) * np.pi / 4]
spots = []
for i, (name, owner, pts) in enumerate(lines):
    for a, b in zip(pts, pts[1:]):
        d = b - a; L = np.linalg.norm(d)
        if L < .02: continue
        flat = np.hypot(d[0], d[2]); steep = abs(d[1]) > 1.2 * flat; k = max(int(np.ceil(L / STEP)), 1); u = d / L; side = np.array([-d[2], 0, d[0]]) / flat if flat > .01 else np.array([1., 0, 0])
        for j in range(k):
            o = a + d * j / k; s = len(spots); spots.append((i, o, L / k, steep))
            for h in (.6, 1.1, 1.6):
                for e in (-HALF, 0, HALF): ray(o + [0, h, 0] + side * e, u, (s, "ahead", e))
            ray(o + [0, .5, 0], [0, -1, 0], (s, "down", 0))
            if steep:
                for w in turns: ray(o + [0, 1., 0], w, (s, "near", 0))
box = tempfile.mkdtemp(); R = np.array(rays, "<f4"); R.tofile(f"{box}/r.f32")
subprocess.run([hit, mesh, f"{box}/r.f32", f"{box}/o.i32"], check=True); face = np.fromfile(f"{box}/o.i32", "<i4")
far = np.full(len(face), 1e9); g = face >= 0; T = P[F[face[g]]]; N = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); dn = (N * R[g, 3:]).sum(1)
far[g] = (N * (T[:, 0] - R[g, :3])).sum(1) / np.where(np.abs(dn) < 1e-12, 1e-12, dn)
block, gap, near = np.zeros((len(spots), 3), int), np.full(len(spots), 99.), np.full(len(spots), 99.)
for t, (s, what, e) in zip(far, tags):
    if what == "ahead": block[s, int(np.sign(e)) + 1] += t < spots[s][2]
    elif what == "down": gap[s] = t - .5
    else: near[s] = min(near[s], t)
bad = {}
for s, (i, o, _, steep) in enumerate(spots):
    if block[s, 1] >= (2 if steep else 1): bad.setdefault((i, "through stone"), []).append((o, block[s, 1]))
    elif not steep and block[s].max() >= 2: bad.setdefault((i, "shoulder catches"), []).append((o, block[s].max()))
    if not steep and gap[s] > .5: bad.setdefault((i, "over air"), []).append((o, gap[s]))
    if steep and "ladder" not in lines[i][0] and near[s] > 1.0 and gap[s] > .6: bad.setdefault((i, "climb off the rock"), []).append((o, near[s]))
rank = ["through stone", "climb off the rock", "over air", "shoulder catches"]
with open(out, "w") as f:
    hurt = {i for i, _ in bad}; f.write(f"lines walked by a body: {len(lines)}, clean {len(lines) - len(hurt)}, " + ", ".join(f"{k} {sum(q == k for _, q in bad)}" for k in rank) + "\n")
    for (i, k), v in sorted(bad.items(), key=lambda q: (rank.index(q[0][1]), -len(q[1]))):
        o, x = max(v, key=lambda q: q[1]); f.write(f"{k}\t{lines[i][1]}\t{lines[i][0]}\t{len(v)} spots\tworst {min(x, 99):.2f} at ({o[0]:.2f}, {o[1]:.2f}, {o[2]:.2f})\n")
print(open(out).read()[:6000])

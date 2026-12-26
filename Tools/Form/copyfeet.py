import sys, json, subprocess, tempfile, os, numpy as np
base, hit = sys.argv[1:3]; mesh = base + "/world.vmsh"
n, m = map(int, np.fromfile(mesh, "<u4", 3)[1:3]); P = np.memmap(mesh, "<f8", "r", 12, (n, 3)); F = np.memmap(mesh, "<i4", "r", 12 + 24 * n, (m, 3))
def cast(at, way):
    d = tempfile.mkdtemp(); np.hstack([at, way]).astype("<f4").tofile(d + "/r"); subprocess.run([hit, mesh, d + "/r", d + "/o"], check=True); k = np.fromfile(d + "/o", "<i4"); os.remove(d + "/r"); os.remove(d + "/o"); os.rmdir(d); g = np.full(len(k), 99.0); s = k >= 0
    T = P[F[k[s]]]; c = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); g[s] = np.einsum("ij,ij->i", T[:, 0] - at[s], c) / np.einsum("ij,ij->i", way[s], c); return g
S, W, own, L = [], [], [], []; D = np.array([[0, -1, 0], [1, 0, 0], [-1, 0, 0], [0, 0, 1], [0, 0, -1], [0, 1, 0]], float); rng = np.random.default_rng(1)
for c in json.load(open(base + "/world.copies")):
    if c["name"].startswith("form/") or c["part"] in ("gates",) or c["name"].startswith(("gate/", "opening/")): continue
    q = np.array(c["points"], float); f = np.array(c["faces"]); t = q[f]; e = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]); a = np.linalg.norm(e, axis=1) / 2
    if a.sum() <= 0: continue
    pick = rng.choice(len(f), 260, p=a / a.sum()); u = np.sort(rng.random((260, 2)), 1); w = np.c_[u[:, 0], u[:, 1] - u[:, 0], 1 - u[:, 1]]; s = (t[pick] * w[:, :, None]).sum(1); nn = e[pick] / np.maximum(2 * a[pick], 1e-12)[:, None]
    for r in c["frames"][:40]:
        r = np.array(r, float); h = r[3:6]; z = np.array([h[0], 0, h[2]]); l = np.linalg.norm(z); z = z / l if l > 1e-6 else np.array([0, 0, 1.0]); x = np.array([z[2], 0, -z[0]]); R = np.stack([x, [0, 1, 0], z], 1)
        S.append(s @ R.T + r[:3]); W.append(nn @ R.T); own.append(np.full(260, len(L))); L.append((c["name"], c["part"], S[-1].min(0), S[-1].max(0), S[-1].mean(0)))
S, W, own = np.vstack(S), np.vstack(W), np.concatenate(own); side = cast(S - W * .02, W) - .02; down = W[:, 1] < -.5; g = np.full(len(S), 99.0); g[down] = cast(S[down] + [0, .05, 0], np.tile([0, -1., 0], (down.sum(), 1))) - .05
rows = []
for i, (name, part, lo, hi, mid) in enumerate(L):
    k = own == i; near = np.abs(side[k]).min(); feet = g[k & down]; low = np.percentile(feet, 2) if len(feet) else 99; touch = S[k & down][np.abs(feet) < .04] if len(feet) else np.empty((0, 3)); long_ = np.argmax((hi - lo)[[0, 2]]) * 2; bal = len(touch) and touch[:, long_].min() < mid[long_] < touch[:, long_].max()
    if near > .04: rows.append((near, "touches nothing", name, part, mid, low))
    elif not bal and not any(w in name for w in ("leaf", "rope", "grille", "hinge", "shutter", "door", "hatch", "lid", "bell", "chain", "ring", "hook", "strap")): rows.append((max(0, low), "rests off its middle", name, part, mid, low))
sunk = [r for r in rows if r[5] > 1000]; rows = [r for r in rows if r[5] <= 1000]
print(len(L), "copies,", len(rows), "to look at,", len(sunk), "bedded with the ray start under ground")
for r in sorted(rows, key=lambda r: (r[1] != "touches nothing", -r[0])): print(f"{r[1]:22s} {r[0]:5.2f} m  floor {r[5]:6.2f}  {np.round(r[4], 1).tolist()}  {r[2]} [{r[3]}]")

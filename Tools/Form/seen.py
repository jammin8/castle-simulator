import json, math, struct, subprocess, sys, tempfile, os
import numpy as np

def main():
    path, mesh, views, view = sys.argv[1:5]; scale = float(sys.argv[5]) if len(sys.argv) > 5 else 1940; W, H = 640, 400
    with open(path, "rb") as f: f.read(8); n = struct.unpack("<I", f.read(4))[0]; j = json.loads(f.read(n))
    tiles = [t for g in j["groups"] for t in g["tiles"]]; lo, hi = np.array([t["min"] for t in tiles]), np.array([t["max"] for t in tiles]); e = j["errors"]
    b = j.get("blocks", {}); C = None
    if b.get("clusterCount"):
        base = 12 + n; C = np.memmap(path, np.dtype([("at", "<f4", 3), ("r", "<f4"), ("axis", "i1", 3), ("cut", "i1"), ("first", "<u4"), ("corners", "<u2"), ("piece", "<u2"), ("point", "<u4")]), "r", base + b["clusters"], b["clusterCount"]); at, rad, ax, cut, tri = np.array(C["at"], float), np.array(C["r"], float), C["axis"] / 127.0, C["cut"].astype(int), C["corners"] / 3; ax = ax / np.maximum(np.linalg.norm(ax, axis=1, keepdims=True), 1e-9); start = np.array([[l["clusters"][0] if l else 0 for l in t["levels"]] for t in tiles]); many = np.array([[l["clusters"][1] if l else 0 for l in t["levels"]] for t in tiles])
    count = np.array([[l["indexCount"] / 3 if l else -1 for l in t["levels"]] for t in tiles]); rows = []
    for row in open(views):
        q = row.split()
        if len(q) < 9 or row.startswith("#") or q[1] not in ("fly", "stand"): continue
        if q[1] == "stand" or "-" in q[2:9]: sys.exit("set the eyes first with eyes.py")
        v = [0.0 if x == "-" else float(x) for x in q[2:9]]; eye = np.array(v[:3]); eye[1] += 1.65 * (q[1] == "stand"); rows.append((q[0], eye, np.array(v[3:6]), v[6]))
    px, py = np.meshgrid((np.arange(W) + 0.5) / W * 2 - 1, 1 - (np.arange(H) + 0.5) / H * 2); rays, keep = [], []
    for name, eye, to, wide in rows:
        a = to - eye; a /= np.linalg.norm(a); r = np.cross(a, [0, 1, 0]); r /= np.linalg.norm(r); u = np.cross(r, a); ty = math.tan(math.radians(wide) / 2); tx = ty * W / H
        d = a + px[..., None] * tx * r + py[..., None] * ty * u; d /= np.linalg.norm(d, axis=-1, keepdims=True); d = d.reshape(-1, 3); rays.append(np.concatenate([np.broadcast_to(eye, d.shape), d], 1).astype("<f4")); keep.append((a, r, u, tx, ty))
    with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR", "/tmp")) as t:
        np.concatenate(rays).tofile(t + "/in"); subprocess.run([view, mesh, t + "/in", t + "/out"], check=True); hit = np.fromfile(t + "/out", "<i4"); own = np.fromfile(path + ".tiles", "<i4"); hit = np.where(hit >= 0, own[hit], -1).reshape(len(rows), W * H)
    size, sums = np.linalg.norm(hi - lo, axis=1), []
    for (name, eye, to, wide), (a, r, u, tx, ty), q, h in zip(rows, keep, rays, hit):
        near = np.linalg.norm(np.maximum(0, np.maximum(lo - eye, eye - hi)), axis=1); pick = np.zeros(len(tiles), int)
        for k in range(1, len(e)): pick[near >= e[k] * scale] = k
        for i in range(len(tiles)):
            while pick[i] < len(e) - 1 and count[i, pick[i]] < 0: pick[i] += 1
        mid, half = (lo + hi) / 2 - eye, (hi - lo) / 2; see = np.ones(len(tiles), bool)
        for m in (a * tx + r, a * tx - r, a * ty + u, a * ty - u, a): m = m / np.linalg.norm(m); see &= mid @ m + half @ np.abs(m) > 0
        shown = np.zeros(len(tiles), bool); shown[np.unique(h[h >= 0])] = True; see |= shown
        c = count[np.arange(len(tiles)), pick].clip(0); less = 0
        if C is not None:
            i = np.concatenate([np.arange(start[q, pick[q]], start[q, pick[q]] + many[q, pick[q]]) for q in np.flatnonzero(shown)] or [np.zeros(0, int)]).astype(int); d = at[i] - eye; far = np.linalg.norm(d, axis=1); ok = (cut[i] >= 127) | (np.einsum("ij,ij->i", d, ax[i]) < cut[i] / 127 * far + rad[i])
            for m in (a * tx + r, a * tx - r, a * ty + u, a * ty - u, a): m = m / np.linalg.norm(m); ok &= d @ m + rad[i] > 0
            less = tri[i][ok].sum()
        sums.append((c[see].sum(), c[shown].sum(), less)); print(f"{name:18s} in the picture {int(sums[-1][0]):8d}   really seen {int(sums[-1][1]):8d}   with clusters {int(less):8d}   tiles {int(see.sum()):5d} {int(shown.sum()):5d}", flush=True)
        if os.environ.get("BANDS"): print("    by level " + "  ".join(f"{e[k]}: {int(c[shown & (pick == k)].sum())} in {int((shown & (pick == k)).sum())}" for k in range(len(e))) + f"   over 600 m {int(c[shown & (near > 600)].sum())}, over 1,500 m {int(c[shown & (near > 1500)].sum())}", flush=True)
    s = np.array(sums); print(f"most in the picture {int(s[:, 0].max())}, most really seen {int(s[:, 1].max())}, middle {int(np.median(s[:, 0]))} and {int(np.median(s[:, 1]))}; with clusters most {int(s[:, 2].max())}, middle {int(np.median(s[:, 2]))}")
main()

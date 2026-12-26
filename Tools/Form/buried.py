import json, math, os, re, struct, subprocess, sys, tempfile
import numpy as np
HANG = re.compile(r"grille|leaf|chain|bell|lamp|lantern|rope|bucket|hoist|winch|shutter|sign|banner|bay|slide|hook|beam|deck")

def main():
    stem, hit = sys.argv[1:3]; least = float(sys.argv[3]) if len(sys.argv) > 3 else 0.2; mesh = stem + ".vmsh"; copies = json.load(open(stem + ".copies")); O, own, at = [], [], []
    for i, c in enumerate(copies):
        if c["part"] == "gates" or HANG.search(c["name"]): continue
        v = np.array(c["points"], float); v = v[np.argsort(-v[:, 1])]; v = np.r_[v[:12], v[12::max(1, len(v) // 12)]]
        for k, (x, y, z, turn, _, size) in enumerate(c["frames"]):
            s, q = math.sin(turn), math.cos(turn); w = v * size; at.append((i, k)); own.append(np.full(len(w), len(at) - 1)); O.append(np.c_[w[:, 0] * q + w[:, 2] * s + x, w[:, 1] + y, -w[:, 0] * s + w[:, 2] * q + z])
    O, own = np.concatenate(O), np.concatenate(own); rays = np.c_[O, np.tile([0.0, 1.0, 0.0], (len(O), 1))].astype("<f4")
    with open(mesh, "rb") as f: f.read(4); n, m = struct.unpack("<II", f.read(8))
    P = np.memmap(mesh, "<f8", "r", 12, (n, 3)); T = np.memmap(mesh, "<i4", "r", 12 + 24 * n, (m, 3))
    with tempfile.TemporaryDirectory(dir=os.path.dirname(os.path.abspath(stem))) as t: rays.tofile(t + "/i"); subprocess.run([hit, mesh, t + "/i", t + "/o"], check=True); h = np.fromfile(t + "/o", "<i4")
    q = T[np.maximum(h, 0)]; a, b, c = P[q[:, 0]], P[q[:, 1]], P[q[:, 2]]; inside = (h >= 0) & (np.cross(b - a, c - a)[:, 1] > 0)
    free = np.bincount(own, ~inside, len(at)) / np.bincount(own, minlength=len(at)); lost = {}; print("copies by the share that shows, 0 / under 0.1 / 0.2 / 0.33 / 0.5:", int((free == 0).sum()), *(int((free < v).sum()) for v in (0.1, 0.2, 0.33, 0.5)))
    stone = np.array([copies[i]["name"].startswith("stone/") for i, _ in at])
    for j in np.flatnonzero((free == 0) | (stone & (free < least))): lost.setdefault(at[j][0], set()).add(at[j][1])
    out, gone, less = [], 0, 0
    for i, c in enumerate(copies):
        if i in lost: gone += len(lost[i]); less += len(lost[i]) * len(c["faces"]); c["frames"] = [f for k, f in enumerate(c["frames"]) if k not in lost[i]]
        if c["frames"]: out.append(c)
    json.dump(out, open(stem + ".copies", "w")); print(f"copies hidden in the ground left out: {gone} of {len(at)} tried, {less} triangles")

main()

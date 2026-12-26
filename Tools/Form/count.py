import json, math, struct, sys
import numpy as np
def main():
    path, views = sys.argv[1], sys.argv[2]; scale = float(sys.argv[3]) if len(sys.argv) > 3 else 1940; budget = 1.5e6
    with open(path, "rb") as f: f.read(8); n = struct.unpack("<I", f.read(4))[0]; j = json.loads(f.read(n))
    tiles = [t for g in j["groups"] for t in g["tiles"]]; lo, hi = np.array([t["min"] for t in tiles]), np.array([t["max"] for t in tiles]); e = j["errors"]
    count = np.array([[l["indexCount"] / 3 if l else -1 for l in t["levels"]] for t in tiles]); worst = 0
    print(f"{len(tiles)} tiles; the biggest tile level has {int(count.max())} triangles")
    for row in open(views):
        q = row.split()
        if len(q) < 9 or row.startswith("#") or q[1] not in ("fly", "stand", "cut"): continue
        if q[1] == "stand" or "-" in q[2:9]: sys.exit("set the eyes first with eyes.py")
        name, v = q[0], [0.0 if x == "-" else float(x) for x in q[2:9]]; eye, to, wide = np.array(v[0:3]), np.array(v[3:6]), v[6]
        if q[1] == "stand": eye[1] += 1.65
        ahead = to - eye; ahead /= np.linalg.norm(ahead); right = np.cross(ahead, [0, 1, 0]); right /= np.linalg.norm(right); up = np.cross(right, ahead)
        near = np.linalg.norm(np.maximum(0, np.maximum(lo - eye, eye - hi)), axis=1); pick = np.zeros(len(tiles), int)
        for k in range(1, len(e)): pick[near >= e[k] * scale] = k
        for i in range(len(tiles)):
            while pick[i] < len(e) - 1 and count[i, pick[i]] < 0: pick[i] += 1
        mid, half = (lo + hi) / 2 - eye, (hi - lo) / 2; tx = math.tan(math.radians(wide) / 2) * 1.6; ty = math.tan(math.radians(wide) / 2); see = np.ones(len(tiles), bool)
        for m in (ahead * tx + right, ahead * tx - right, ahead * ty + up, ahead * ty - up, ahead): m = m / np.linalg.norm(m); see &= mid @ m + half @ np.abs(m) > 0
        total = count[np.arange(len(tiles)), pick][see].clip(0).sum(); worst = max(worst, total); print(f"{name:18s} {int(total):9d} triangles, {int(see.sum()):4d} tiles", "OVER" if total > budget else "")
    print(f"most {int(worst)}")
main()

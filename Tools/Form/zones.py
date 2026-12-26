import json, sys
import numpy as np
from scipy import ndimage as nd
def main():
    now, plan = sys.argv[1:3]; p = json.load(open(plan)); h = np.fromfile(f"{now}/inner.f32", "<f4").reshape(1153, 1025); good = len(p["walls"]) == 11 and len(p["gates"]) == 10 and len(p["zones"]) == 22 and sorted(map(int, p["walls"])) == list(range(11)) and sorted(map(int, p["gates"])) == list(range(10))
    print(f"PLAN: {len(p['walls'])} walls, {len(p['gates'])} gates, {len(p['zones'])} zones with their old numbers  {'PASS' if good else 'FAIL'}"); gz, gx = np.gradient(h, 0.5); walk = nd.binary_opening(np.hypot(gx, gz) < 0.9, np.ones((2, 2))); m, n = nd.label(walk, np.ones((3, 3))); road = np.zeros(h.shape, bool)
    for line in json.load(open(f"{now}/tracks.json")).values():
        q = np.round((np.array(line)[:, 1::-1] + [312, 256]) * 2).astype(int); q = q[(q[:, 0] >= 0) & (q[:, 0] < 1153) & (q[:, 1] >= 0) & (q[:, 1] < 1025)]; road[q[:, 0], q[:, 1]] = True
    on = set(np.unique(m[nd.binary_dilation(road, iterations=3) & walk])) - {0}; z, x = np.mgrid[0:1153, 0:1025] * 0.5; x -= 256; z -= 312; bad = 0
    for i, r in (p["zones"].items() if isinstance(p["zones"], dict) else enumerate(p["zones"])):
        cx, cz, rad, y = r[:4]; a = np.hypot(x - cx, z - cz) <= rad; c = np.bincount(m[a], minlength=n + 1); c[0] = 0; k = int(c.argmax()); part = c[k] / a.sum(); flat = (np.hypot(gx, gz)[a] < 0.36).mean(); mid = float(np.median(h[a & (m == k)])) if part else np.nan; ok = part >= 0.5 and k in on; bad += not ok
        print(f"   zone {i:>2s} ({cx}, {cz}) r {rad}: walkable in one piece {part * 100:3.0f} %, gentle {flat * 100:3.0f} %, ground {mid:5.1f} against {y:5.1f} in the plan, {'touches a road' if k in on else 'NO ROAD'}{'' if ok else '  LOOK'}" if isinstance(i, str) else "")
    print(f"zones to look at: {bad}")
main()

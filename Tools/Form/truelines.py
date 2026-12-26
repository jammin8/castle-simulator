import json, os, sys
import numpy as np

DECKS = {"Crown gate": 17.0, "East gate": 12.5, "Pass gate": 12.5}
STARTS = {"water": ([(52.1, -34.1), (53.3, -33.7), (54.3, -33.4), (55.6, -33.9), (56.5, -36.2)], 3)}
FLOORS = {"crown": [(0.0, -10.0, 10.45), (0.0, -11.0, 10.49), (0.0, -12.0, 10.54), (0.0, -13.0, 10.52), (0.0, -14.0, 10.40), (0.0, -15.0, 10.27), (0.0, -16.0, 10.22), (0.0, -17.0, 10.18), (0.0, -20.0, 10.21), (0.0, -22.0, 10.24)],
    "water": [(55.0, -33.6, 10.87), (55.7, -34.2, 10.84), (56.5, -36.1, 10.80), (56.7, -37.0, 10.38), (57.0, -38.0, 9.84), (57.2, -39.0, 9.47), (57.6, -39.9, 8.84)]}

def along(line, step=None):
    p = np.asarray(line, float); s = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]
    t = np.linspace(0, s[-1], max(2, int(s[-1] / step) + 1)) if step else s
    return np.stack([np.interp(t, s, p[:, k]) for k in range(p.shape[1])], 1)

def inside(x, z, ring):
    r = False
    for (ax, az), (bx, bz) in zip(ring, ring[1:] + ring[:1]): r ^= ((az > z) != (bz > z)) and x < (bx - ax) * (z - az) / ((bz - az) or 1e-9) + ax
    return r

def main(now, plan, out):
    p = json.load(open(plan)); tracks = json.load(open(f"{now}/tracks.json")); bare = np.fromfile(f"{now}/{'inner-bare.f32' if os.path.exists(f'{now}/inner-bare.f32') else 'inner.f32'}", "<f4").reshape(1153, 1025); ring = [tuple(q[:2]) for q in p["ring"]]
    spans = [(c["at"], 11.5) for c in p["crossings"] if "bridge" in c["what"]] + [(g["at"], DECKS[g["name"]]) for g in p["gates"].values() if g["name"] in DECKS]; most = {}
    def ground(x, z):
        u, v = min(max((x + 256) * 2, 0), 1023), min(max((z + 312) * 2, 0), 1151); i, j = int(v), int(u); a, b = v - i, u - j
        return (bare[i, j] * (1 - b) + bare[i, j + 1] * b) * (1 - a) + (bare[i + 1, j] * (1 - b) + bare[i + 1, j + 1] * b) * a
    for n, (first, wide) in STARTS.items():
        q = [list(k[:2]) for k in tracks.get(n, [])]; d = [np.hypot(k[0] - first[-1][0], k[1] - first[-1][1]) for k in q]
        if q: tracks[n] = [list(k) for k in first] + q[int(np.argmin(d)) + wide:]
    walks = {w["id"]: w["points"] for w in json.load(open(os.path.join(os.path.dirname(os.path.abspath(plan)), "ways.json")))["ways"]}; led = {}
    for n, i in {"crags": "crag-path", "ridge": "ridge-path", "scree": "scree-path"}.items():
        if n not in tracks or i not in walks: continue
        a, b = (along([list(q[:2]) for q in l], 0.5) for l in (tracks[n], walks[i])); far = max(np.hypot(*(a - q).T).min() for q in b)
        if far > 1.0: tracks[n] = walks[i]; led[n] = round(float(far), 1)
    if led: print("trod in the ground runs beside the way people walk, metres, the way counts:", led)
    for r in p["roads"]:
        if r["name"] not in tracks: print("no laid line for", r["name"]); continue
        old = along(r["points"], 0.25); new = []; moved = 0
        for x, z in along([q[:2] for q in tracks[r["name"]]], 1.0):
            d = np.hypot(old[:, 0] - x, old[:, 1] - z); k = d.argmin(); moved = max(moved, d[k]); deck = inside(x, z, ring) or any(np.hypot(x - q[0], z - q[1]) < w for q, w in spans)
            new.append([round(float(x), 2), round(float(z), 2), round(float(old[k, 2] if deck else ground(x, z)), 2)])
        if r["name"] in FLOORS:
            f = along(FLOORS[r["name"]], 0.1); fixed = 0
            for q in new:
                d = np.hypot(f[:, 0] - q[0], f[:, 1] - q[1]); k = d.argmin()
                if d[k] < 0.6: fixed = max(fixed, abs(q[2] - f[k, 2])); q[2] = round(float(f[k, 2]), 2)
            print("plan height set to the built floor:", r["name"], "at most", round(float(fixed), 2), "m")
        r["points"] = new; most[r["name"]] = round(float(moved), 1)
    p["roads"] = [r for r in p["roads"]]; json.dump(p, open(out, "w")); print("roads as laid out; most they left the plan's straight lines, metres:", most)

main(*sys.argv[1:4])

import csv, sys
import numpy as np

folder, tale = sys.argv[1], sys.argv[2]
name = sys.argv[3] if len(sys.argv) > 3 else "watch"
aspect = 1.6
k = np.fromfile(f"{folder}/{name}.f64", dtype=np.float64).reshape(-1, 12)
k = k[k[:, 0] > 0]
clock, eye, way, lens = k[:, 1], k[:, 2:5], k[:, 5:8], k[:, 8]
big = {"break", "captain", "rout", "rally", "arrival", "ladder", "engine", "building", "fire", "zone", "rockfall", "line", "verdict", "notice"}
kinds, states, last = {}, [], {}
for r in csv.reader(open(tale)):
    if r[0] == "state":
        states.append([float(v) for v in [r[1], *r[3:11]]])
        continue
    if r[0].startswith("beast "):
        kind, t, at = r[0], float(r[1]), [float(v) for v in r[3:6]]
    elif r[0].startswith("act "):
        kind, t, at = r[0], float(r[1]), [float(v) for v in r[3:6]]
        if r[6] != "1":
            continue
    elif len(r) >= 13:
        kind, t, at = r[0], float(r[1]), [float(v) for v in r[9:12]]
        if kind == "volley":
            kind = "shell"
    else:
        continue
    kinds.setdefault(kind, []).append((t, at, r))
end = clock.max()


def seen(t, at):
    i = np.arange(np.searchsorted(clock, t - 1.5), np.searchsorted(clock, t + 6))
    if len(i) == 0:
        return None
    to = np.array(at) - eye[i]
    far = np.linalg.norm(to, axis=1)
    f = way[i]
    d = np.sum(to * f, axis=1)
    right = np.cross(f, [0, 1, 0])
    right /= np.maximum(1e-6, np.linalg.norm(right, axis=1))[:, None]
    up = np.cross(right, f)
    ty = np.tan(np.radians(lens[i]) / 2)
    ok = (d > 0.3) & (np.abs(np.sum(to * right, axis=1)) < ty * aspect * d) & (np.abs(np.sum(to * up, axis=1)) < ty * d)
    return (ok.mean(), far[ok].min() if ok.any() else far.min())


print(f"battle watched to {end:.0f} s; an event counts as filmed if its place is in the frame for a quarter of the time from 1.5 s before to 6 s after (walls in between are not counted)")
print(f"{'event':22} {'times':>5} {'until':>5} {'first':>6} {'last':>6} {'filmed':>7} {'within 60 m':>11}")
for kind, all_ in sorted(kinds.items(), key=lambda v: len(v[1])):
    now = [e for e in all_ if e[0] <= end]
    got = [(e, seen(e[0], e[1])) for e in now]
    got = [(e, s) for e, s in got if s]
    hit = [s for _, s in got if s[0] >= 0.25]
    near = [s for s in hit if s[1] < 60]
    n = max(1, len(got))
    print(f"{kind:22} {len(all_):5} {len(now):5} {all_[0][0]:6.0f} {all_[-1][0]:6.0f} {len(hit) / n * 100:6.0f}% {len(near) / n * 100:10.0f}%")
print("\nbig events one by one, not filmed:")
for kind in ["break", "captain", "verdict", "line", "zone", "building", "rockfall", "engine"]:
    for e in kinds.get(kind, []):
        s = seen(e[0], e[1]) if e[0] <= end else None
        if s and s[0] < 0.25:
            print(f"  {kind:9} at battle {e[0]:5.0f} s at {e[1][0]:.0f} {e[1][1]:.0f} {e[1][2]:.0f}: gate {e[2][5]} section {e[2][6]} zone {e[2][7]} house {e[2][8]}, side {e[2][2]}, eye {s[1]:.0f} m away")
print("\nstate each 5 min: clock, ember, tide companies, gates down, sections down, captains, ladders up, ember, tide men")
for s in states[::10]:
    print("  " + " ".join(f"{v:6.0f}" for v in s))

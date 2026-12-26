import sys, json, numpy as np
sys.path.insert(0, __file__.rsplit("/", 1)[0] if "/" in __file__ else ".")
from cast import World
w = World(sys.argv[1] + "/open.vmsh", sys.argv[2]); plan = json.load(open(sys.argv[3])); faults = 0; down = [0, -1, 0]
for way in plan["ways"]:
    s = np.array([p[:3] for p in way["stations"]], float)[:, [0, 2, 1]]; far, inside, f = w.cast(s + [0, 1.2, 0], np.tile(down, (len(s), 1))); foot = s[:, 1] + 1.2 - far; bad = {}
    for i in np.where(inside | ~np.isfinite(far))[0]: bad[i] = f"inside {w.name(f[i])}"
    for i in np.where(np.isfinite(far) & ~inside & (abs(foot - s[:, 1]) > 0.5))[0]: bad[i] = f"floor {foot[i] - s[i, 1]:+.2f} m on {w.name(f[i])}"
    g = np.array([i for i in range(len(s) - 1) if i not in bad and i + 1 not in bad], int); a, b = s.copy(), s.copy(); a[:, 1] = foot
    for high in (0.50, 1.15):
        o, e = a[g] + [0, high, 0], a[g + 1] + [0, high, 0]; d = e - o; l = np.linalg.norm(d, axis=1); k = l > 1e-6; far, _, f = w.cast(o[k], d[k])
        for i, t, q, n in zip(g[k], far, f, l[k]):
            if t < n: bad.setdefault(i, f"{high:.2f} m high against {w.name(q)}")
    runs = []
    for i in sorted(bad):
        if runs and i - runs[-1][1] <= 3: runs[-1][1] = i; runs[-1][2].append(bad[i])
        else: runs.append([i, i, [bad[i]]])
    faults += len(runs); print("ok  " if not runs else "FAIL", way["id"], f"{len(s)} stations, {len(runs)} places")
    for a_, b_, why in runs: print(f"       ({s[a_, 0]:.1f}, {s[a_, 2]:.1f}) to ({s[b_, 0]:.1f}, {s[b_, 2]:.1f}): {why[0]}")
disc = np.array([(x, z) for x in np.arange(-3, 3.1, 0.5) for z in np.arange(-3, 3.1, 0.5) if x * x + z * z <= 9])
for q in plan["stands"]:
    x, y, z = q["at"]; o = np.stack([x + disc[:, 0], np.full(len(disc), y + 40.0), z + disc[:, 1]], 1); far, _, f = w.cast(o, np.tile(down, (len(disc), 1))); top = y + 40 - far; over = top > y + 0.5 + np.hypot(*disc.T) * 0.15; bad = over.mean() > 0.03; faults += bad
    print("FAIL" if bad else "ok  ", f"stand {q['id']} ({x}, {z}): {100 * over.mean():.0f} % covered", f"by {w.name(f[np.argmax(top)])}" if bad else "")
print("PASSED" if not faults else f"{faults} faults"); sys.exit(bool(faults))

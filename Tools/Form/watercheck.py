import sys, json, numpy as np
sys.path.insert(0, __file__.rsplit("/", 1)[0] if "/" in __file__ else ".")
from cast import World
base, hit = sys.argv[1], sys.argv[2]; w = World(base + "/open.vmsh", hit); water = json.load(open(base + "/water.json")); least, wide = 0.05, 41; faults = 0
rows, at = [], []
streams = water["streams"]; streams = [dict(v, name=k) for k, v in streams.items()] if isinstance(streams, dict) else streams
for s in streams:
    q = s["points"]; a = np.array([[p["x"], p["z"], p["surface"], p["left"], p["right"]] for p in q]); up = np.diff(a[:, 2]); run = 0
    for i in np.where(up > 0.002)[0]: faults += 1; print(f"FAIL {s['name']}: water rises {100 * up[i]:.1f} cm at ({a[i + 1, 0]:.2f}, {a[i + 1, 1]:.2f})")
    for i in range(1, len(a) - 1):
        if abs(a[i - 1, 2] - a[i + 1, 2]) > 1.2: continue
        d = a[i + 1, :2] - a[i - 1, :2]; l = np.hypot(*d)
        if l < 1e-6: continue
        d /= l; k = np.linspace(-a[i, 3], a[i, 4], wide); rows.append((s["name"], i, a[i])); at.append(np.stack([a[i, 0] - d[1] * k, np.full(wide, a[i, 2] + 0.02), a[i, 1] + d[0] * k], 1))
far, inside, _ = w.cast(np.concatenate(at), np.tile([0, -1, 0], (len(rows) * wide, 1))); deep = np.where(inside, 0, np.minimum(far, 50) - 0.02).reshape(-1, wide).max(1); dry = deep < least; group = []
for (name, i, p), d in [(r, d) for r, d, b in zip(rows, deep, dry) if b]:
    if group and group[-1][0] == name and i - group[-1][2] <= 1: group[-1][2] = i; group[-1][3] = min(group[-1][3], d)
    else: group.append([name, i, i, d, p[0], p[1]])
for name, a, b, d, x, z in group: faults += 1; print(f"FAIL {name}: {b - a + 1} stations with less than {100 * least:.0f} cm of water from ({x:.2f}, {z:.2f}), least {100 * max(d, 0):.1f} cm")
print(f"{int(dry.sum())} of {len(rows)} stations dry, in {len(group)} places")
if len(sys.argv) > 3:
    plan = json.load(open(sys.argv[3])); lanes = {l["id"]: np.array([p[:3] for p in l["stations"]], float) for l in plan["lanes"]}
    for lane in plan["lanes"]:
        for c in lane["crossings"]:
            if c["kind"] != "stone culvert": continue
            s = lanes[lane["id"]]; i = np.clip(np.argmin(np.hypot(s[:, 0] - c["at"][0], s[:, 1] - c["at"][1])), 1, len(s) - 2); d = s[i + 1, :2] - s[i - 1, :2]; d /= np.hypot(*d); o = np.array([c["at"][0], c["bed"] + 0.25, c["at"][1]])
            far, inside, _ = w.cast(np.tile(o, (4, 1)), [[0, -1, 0], [0, 1, 0], [-d[1], 0, d[0]], [d[1], 0, -d[0]]]); good = not inside.any() and far[0] < 1 and far[1] < 3 and min(far[2], far[3]) > 4.75; faults += not good
            print("ok  " if good else "FAIL", f"culvert {lane['id']} {c['at']}:", "open right through" if good else "solid, no barrel" if inside.any() else f"floor {far[0]:.2f}, roof {far[1]:.2f}, free {far[2]:.1f} and {far[3]:.1f} m")
print("PASSED" if not faults else f"{faults} faults"); sys.exit(bool(faults))

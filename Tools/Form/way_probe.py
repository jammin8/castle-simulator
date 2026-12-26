import json, os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); root = os.path.join(HERE, "../..")
G = sys.argv[1] if len(sys.argv) > 1 else root + "/Build/Form/wildwork/ground"
names = sys.argv[2].split(",") if len(sys.argv) > 2 else ["over-west", "over-east", "burn-side", "cleave", "slip"]
read = lambda p: np.fromfile(p, "<f4").reshape(1153, 1025); h, raw = read(G + "/inner.f32"), read(root + "/Build/Wild/rock/inner.f32")
def at(q, x, z):
    u, v = (np.asarray(x) + 256) * 2, (np.asarray(z) + 312) * 2; i, j = np.clip(u.astype(int), 0, 1023), np.clip(v.astype(int), 0, 1151); a, b = u - i, v - j
    return (q[j, i] * (1 - a) + q[j, i + 1] * a) * (1 - b) + (q[j + 1, i] * (1 - a) + q[j + 1, i + 1] * a) * b
ways = json.load(open(root + "/Build/Form/ways.json"))["ways"]; ways = ways if isinstance(ways, list) else [dict(v, id=k) for k, v in ways.items()]
for w in ways:
    if (w.get("id") or w.get("name")) not in names: continue
    p = np.array([q[:3] for q in (w.get("line") or w.get("points"))], float); s = np.r_[0, np.cumsum(np.hypot(np.diff(p[:, 0]), np.diff(p[:, 1])))]; g = np.arange(0, s[-1], .5); x, z, y = [np.interp(g, s, p[:, k]) for k in range(3)]
    a, b = at(h, x, z), at(raw, x, z); inside = (np.abs(x) < 255) & (np.abs(z) < 311)
    grade = lambda q: np.abs(q[4:] - q[:-4]) / 2
    print(w.get("id"), "length", round(s[-1]), "over 0.7 along the way: mine", int((grade(a) > .7).sum()), "raw", int((grade(b) > .7).sum()), "plan", int((grade(y) > .7).sum()), "of", len(g))
    last = -99
    for k in range(len(g) - 4):
        if (abs(a[k + 4] - a[k]) / 2 > .9 or abs(a[k] - y[k]) > 6) and g[k] - last > 6 and inside[k]: last = g[k]; print("   s %5.0f (%.0f, %.0f) plan %.1f mine %.1f raw %.1f grade mine %.2f raw %.2f" % (g[k], x[k], z[k], y[k], a[k], b[k], abs(a[k + 4] - a[k]) / 2, abs(b[k + 4] - b[k]) / 2))

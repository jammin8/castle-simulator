import hashlib, json, re, sys
import numpy as np

GLAZED = 0.34
BARE = re.compile(r"vent|hatch|door|lantern|smithy|(?<!con)stable|cow_house|poultry|shed_|barn|burnt|Hide|_(front|back|left|right)-slit")

def mesh(path):
    b = np.memmap(path, "u1", "r"); n, t = np.frombuffer(b[4:12].tobytes(), "<u4"); o = 12 + 24 * int(n)
    return np.frombuffer(b[12:o].tobytes(), "<f8").reshape(-1, 3), np.frombuffer(b[o:o + 12 * int(t)].tobytes(), "<i4").reshape(-1, 3)

def cast(a, b, c, o, d):
    e, f = b - a, c - a; p = np.cross(d, f); q = (e * p).sum(1); ok = np.abs(q) > 1e-12; q = np.where(ok, q, 1)
    s = o - a; u = (s * p).sum(1) / q; r = np.cross(s, e); v = (r @ d) / q; t = (f * r).sum(1) / q
    t = t[ok & (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 1e-6)]; return float(t.min()) if len(t) else 99.0

def main():
    path, out = sys.argv[1:3]; rows, rooms, names = [], [], {}
    for l in open(path + ".places"):
        q = l.split()
        if q[0] == "room": rooms.append((q[1], *map(float, q[2:5]), [float(v) for v in q[5:-1]]))
        if q[0] in ("window", "slit"):
            v = [float(k) for k in q[2:9]]
            if q[0] == "slit" and v[5] < GLAZED: continue
            n = names[q[1]] = names.get(q[1], 0) + 1
            rows.append(dict(id=q[1] + (f"#{n}" if n > 1 else ""), kind=q[0], at=v[:3], out=v[3:5], width=v[5], height=v[6], owner=q[-1], glazed=not BARE.search(q[1])))
    p, t = mesh(path + ".vmsh"); lo = p[t].min(1).astype("f4"); hi = p[t].max(1).astype("f4")
    for r in rows:
        at = np.array(r["at"]); d = np.array([r["out"][0], 0, r["out"][1]]); d /= np.linalg.norm(d); side = np.array([-d[2], 0, d[0]]); m = 8.5
        k = np.flatnonzero((hi[:, 0] > at[0] - m) & (lo[:, 0] < at[0] + m) & (hi[:, 2] > at[2] - m) & (lo[:, 2] < at[2] + m) & (hi[:, 1] > at[1] - r["height"]) & (lo[:, 1] < at[1] + r["height"]))
        a, b, c = p[t[k, 0]], p[t[k, 1]], p[t[k, 2]]; best = None
        for base in (at, at + np.array([0, r["height"] / 2, 0])):
            i = [[cast(a, b, c, base + side * (x * r["width"]) + np.array([0, y * r["height"], 0]) + d * 0.02, w * d) for x, y in ((0, 0), (-.3, 0), (.3, 0), (0, -.3), (0, .3))] for w in (-1, 1)]
            i = [float(np.median(j)) for j in i]
            if best is None or min(i) > min(best[:2]): best = (*i, base)
        r["clear_in"], r["clear_out"] = (round(min(v, 8.0), 2) for v in best[:2]); r["through"] = bool(best[0] > 1.2 and best[1] > 1.2)
        deep = [(w, at - d * w) for w in (0.8, 1.6, 2.5, 3.5, 4.8)]
        def miss(q, v): return float(np.hypot(max(abs(q[1] - v[0]) - q[4][2] / 2, 0), max(abs(q[3] - v[2]) - q[4][3] / 2, 0)))
        least = lambda q: min((miss(q, v) * 3 + w, miss(q, v)) for w, v in deep)
        near = [q for q in rooms if not re.search(r'court|yard', q[0]) and -0.3 < at[1] - q[2] < 4.5 and least(q)[1] <= 1.2]; n = min(near, key=lambda q: least(q)[0] + at[1] - q[2], default=None)
        r["room"], r["room_distance"], r["no_room"] = n[0] if n else "", round(least(n)[1], 1) if n else None, n is None
    json.dump(dict(units="metres; at as the builder names it, out is the level direction to the outside; clear_in and clear_out are free ways from there (middle of five rays, at most 8); through means over 1.2 m free both ways; room is the named room whose box holds a point 0.8 to 4.8 m straight behind the window (keep walls are up to 4 m thick), or lies at most 1.2 m from it (room_distance), floor less than 4.5 m below; no_room means no listed room lies behind it; glazed means a pane belongs in it, all others stay open or have a shutter", windows=rows), open(out, "w"), indent=0)
    for o in sorted({r["owner"] for r in rows}):
        g = [r for r in rows if r["owner"] == o]; print(o, len(g), "windows,", sum(r["through"] for r in g), "true holes,", sum(r["glazed"] for r in g), "glazed; shut:", ", ".join(f'{r["id"]} {r["clear_in"]}/{r["clear_out"]}' for r in g if not r["through"])[:900])
    print("sha256", hashlib.sha256(open(out, "rb").read()).hexdigest())

if __name__ == "__main__": main()

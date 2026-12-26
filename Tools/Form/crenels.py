import hashlib, json, sys
import numpy as np

def mesh(path):
    b = np.memmap(path, "u1", "r"); n, t = np.frombuffer(b[4:12].tobytes(), "<u4"); o = 12 + 24 * int(n)
    return np.frombuffer(b[12:o].tobytes(), "<f8").reshape(-1, 3), np.frombuffer(b[o:o + 12 * int(t)].tobytes(), "<i4").reshape(-1, 3)

def covered(rows, path):
    p, t = mesh(path + ".vmsh"); v = p[t]; lo, hi = v.min(1), v.max(1)
    for q in rows:
        if not q["passable"]:
            continue
        x, y, z = q["at"]; ox, oz = q["out"]; hits = 0
        k = np.flatnonzero((hi[:, 0] > x - 3.5) & (lo[:, 0] < x + 3.5) & (hi[:, 2] > z - 3.5) & (lo[:, 2] < z + 3.5) & (hi[:, 1] > y + 0.5) & (lo[:, 1] < y + q["sill"] + 1.6))
        a, b, c = v[k, 0], v[k, 1], v[k, 2]; d = (b[:, 2] - c[:, 2]) * (a[:, 0] - c[:, 0]) + (c[:, 0] - b[:, 0]) * (a[:, 2] - c[:, 2]); d = np.where(np.abs(d) < 1e-9, np.inf, d)
        for back in (0.95, 1.25):
            for side in (-0.2, 0.0, 0.2):
                X, Z = x - ox * back - oz * side, z - oz * back + ox * side
                e = ((b[:, 2] - c[:, 2]) * (X - c[:, 0]) + (c[:, 0] - b[:, 0]) * (Z - c[:, 2])) / d; f = ((c[:, 2] - a[:, 2]) * (X - c[:, 0]) + (a[:, 0] - c[:, 0]) * (Z - c[:, 2])) / d
                h = (e * a[:, 1] + f * b[:, 1] + (1 - e - f) * c[:, 1])[(e > 0) & (f > 0) & (e + f < 1) & np.isfinite(d)]
                hits += bool(((h > y + 0.5) & (h < y + q["sill"] + 1.6)).any())
        if hits > 1:
            q["passable"], q["shut"] = False, "covered"

def main():
    path, out = sys.argv[1:3]
    rows = [dict(id=k, **v) for k, v in json.load(open(path + ".table"))["crenels"].items()]
    rows.sort(key=lambda q: (q["wall"], q["run"])); covered(rows, path)
    walls = {}
    for q in rows:
        q["x"], q["z"] = q["at"][0], q["at"][2]
        walls.setdefault(str(q["wall"]), []).append({k: q[k] for k in ("id", "wall", "run", "width", "sill", "x", "z", "passable", "shut")})
    json.dump(dict(walls=walls, units="metres; run on the bent middle line of the wall; sill and low above the walk; at is the middle of the gap at the outer face, its y is the walk or the highest step there; sill is measured from that y; only gaps with passable true are for ladders; shut says why not", crenels=rows), open(out, "w"), indent=0)
    print(len(rows), "gaps,", sum(q["passable"] for q in rows), "passable,", {s: sum(q["shut"] == s for q in rows) for s in sorted({q["shut"] for q in rows})})
    print("sha256", hashlib.sha256(open(out, "rb").read()).hexdigest())
    odd = [(q["id"], q["width"]) for q in rows if not q["shut"] and not 0.6 <= q["width"] <= 0.8]; print("widths outside 0.6 to 0.8:", odd or "none")
    try:
        import os; sys.path[:0] = [os.path.dirname(os.path.abspath(__file__)), os.path.join(os.path.dirname(os.path.abspath(__file__)), "parts")]; import curtain, towers
    except Exception as e:
        print("rule not checked:", e); return
    for wall, axis, lo, hi in curtain.LADDERS:
        s, before = [], 0.0
        for leg in towers.legs(wall):
            s += [before + v for v in np.arange(0, leg.length, 0.05) if lo <= leg.at(v)[axis] <= hi]; before += leg.length
        if not s:
            print("ladders", wall, lo, hi, "not on the wall"); continue
        a, b = s[0], s[-1]; g = [(q["run"] - q["width"] / 2, q["run"] + q["width"] / 2) for q in rows if q["wall"] == wall and q["passable"]]
        behind = [q["run"] for q in rows if q["wall"] == wall and q["shut"] == "tower"]
        shut = [(round(u[1], 2), round(v[0], 2)) for u, v in zip(g, g[1:]) if v[0] > a and u[1] < b and min(b, v[0]) - max(a, u[1]) + 0.6 > 2.5]
        tower = [q for q in shut if any(q[0] < v < q[1] for v in behind)]; shut = [q for q in shut if q not in tower]
        print("ladders wall", wall, (lo, hi), "ok" if not shut else f"closed for too long {shut}", f"no ladders at {tower}, a tower stands there" if tower else "")

if __name__ == "__main__": main()

import collections, json, math, re, sys
import numpy as np
from rays import Rays


OPEN = r"door|hatch|vent|burnt|(?<!con)stable|shed|cow_house|poultry|-slit-|smithy|Great_barn"

SEAT_ONLY = {"towers"}
GAP = 0.005


def outline(w, h, rise):
    w, h = w - 2 * GAP, h - 2 * GAP
    spring = h / 2 - rise
    if rise < 0.01:
        return [[round(y, 3), round(-w / 2, 3), round(w / 2, 3)] for y in (-h / 2, 0, h / 2)]
    big = (w * w / 4 + rise * rise) / (2 * rise)
    rows = [[round(y, 3), round(-w / 2, 3), round(w / 2, 3)] for y in (-h / 2, (spring - h / 2) / 2, spring)]
    for k in range(1, 9):
        up = rise * math.sin(k * math.pi / 16) if k < 8 else rise * 0.995
        x = min(w / 2, math.sqrt(max(big * big - (big - rise + up) ** 2, 0)))
        rows.append([round(spring + up, 3), round(-x, 3), round(x, 3)])
    return rows


def pointed(w, h, rise):
    a, big = w / 2 - GAP, (w * w / 4 + rise * rise) / w
    spring, end = h / 2 - rise, math.asin(min(1, rise / big))
    rows = [[round(y, 3), round(-a, 3), round(a, 3)] for y in (GAP - h / 2, (spring - h / 2) / 2, spring)]
    for k in range(1, 11):
        turn = end * k / 10.2
        x = max(w / 2 - big + big * math.cos(turn) - GAP, 0.004)
        rows.append([round(spring + big * math.sin(turn) - GAP * k / 10, 3), round(-x, 3), round(x, 3)])
    return rows


def measured(ray, at, u, up, w, h):
    ys = np.r_[np.linspace(GAP - h / 2, h * 0.2, 5), np.linspace(h * 0.26, h / 2 - 0.012, 9)]
    o = at + up * ys[:, None]
    l, r = ray(o, -u, 2 * w)[:, 0], ray(o, u, 2 * w)[:, 0]
    return [[round(float(y), 3), round(float(GAP - min(a, w / 2)), 3), round(float(min(b, w / 2) - GAP), 3)] for y, a, b in zip(ys, l, r) if a > 2 * GAP and b > 2 * GAP]


def shape(ray, q, at, u, up):
    w, h, head = q["width"], q["height"], q.get("head")
    if "rise" in q:
        return outline(w, h, q["rise"]), q["rise"]
    if head in ("point", "drop"):
        rise = {"point": 1.35, "drop": 1.12}[head] * w / 2
        return pointed(w, h, rise), rise
    if head in ("flat", "seg", "round", "low"):
        rise = {"flat": 0, "seg": 0.36, "round": 1.0, "low": 0.62}[head] * w / 2
        return outline(w, h, rise), rise
    line = measured(ray, at, u, up, w, h)
    full = line and max(b - a for _, a, b in line)
    return line, h / 2 - max((y for y, a, b in line if b - a > full - 0.02), default=0) if line else 0


def seated(ray, lists, W, lit):
    owner = {w["id"]: w["owner"] for w in W}
    rows, why = [], {}
    for path in lists:
        rows += json.load(open(path))
    for q in rows:
        at, n = np.array(q["at"], float), np.array([q["out"][0], 0, q["out"][1]], float)
        n /= np.linalg.norm(n)
        u, up = np.array([n[2], 0, -n[0]]), np.array([0, 1.0, 0])
        w, h, lip = q["width"], q["height"], q["lip"]
        line, rise = shape(ray, q, at, u, up)
        a, b, s = w / 2 - lip / 2, h / 2 - lip / 2, max(0.05, (h / 2 - max(rise, 0)) * 0.8)
        edge = np.array([at + u * x + up * y for x, y in ((-a, -s), (-a, 0), (-a, s), (a, -s), (a, 0), (a, s), (-w / 4, -b), (w / 4, -b), (0, b))])
        stop = ray(edge, -n, 0.3)[:, 0] < 0.08
        side = np.r_[ray(at - u * a + up * 0.031, -u, 0.3)[:, 0], ray(at + u * a + up * 0.031, u, 0.3)[:, 0], np.clip(ray(at - up * (b - 0.1) + u * w * 0.13, -up, 0.3)[:, 0] - 0.1, None, 0.3), ray(at + up * b, up, 0.3)[:, 0]]
        look = np.array([at + u * x * w for x in (-0.36, -0.25, -0.12, 0, 0.12, 0.25, 0.36)])
        inn, free = float(np.median(ray(look, -n, 12)[:, 0])), float(np.median(ray(look, n, 12)[:, 0]))
        bad = []
        if stop.sum() < 8:
            bad.append(f"stop behind {stop.sum()} of 9 edge points")
        if (side > lip / 2 + 0.03).any() or (side < lip / 2 - np.array([0.02, 0.02, 0.05, 0.02])).any():
            bad.append("edge to stone " + ", ".join(f"{(v - lip / 2) * 1000:+.0f}" for v in side) + " mm")
        if len(line) < 3:
            bad.append("no outline in the stone")
        if min(inn, free) < 0.1:
            bad.append("middle not free")
        why[q["id"]] = (not bad, dict(id=q["id"], owner=owner.get(q["id"], ""), at=[round(float(v), 3) for v in at], out=[round(float(n[0]), 4), round(float(n[2]), 4)], width=round(w - 2 * GAP, 3), height=round(h - 2 * GAP, 3),
                                    top="arch" if rise >= 0.03 else "flat", seat=-round(sum(q["seat"]) / 2, 3), wall=q.get("thick", 0), room=q["room"], lit=q["room"] in lit, chapel=q.get("chapel", q["room"] == "chapel"), glazed=not bad and q.get("glazed", True), seated=not bad,
                                    free_in=round(min(inn, 12), 2), free_out=round(min(free, 12), 2), line=line), "; ".join(bad))
    return why


def main():
    mesh, windows, lamps, out = sys.argv[1:5]
    mesh, _, whole = mesh.partition("+")
    ray = Rays(mesh)
    W = json.load(open(windows))["windows"]
    lit = set(json.load(open(lamps))["lit_rooms"])
    A = np.array([w["at"] for w in W])
    N = np.array([[w["out"][0], 0, w["out"][1]] for w in W])
    N /= np.linalg.norm(N, axis=1, keepdims=True)
    U = np.c_[N[:, 2], 0 * N[:, 0], -N[:, 0]]
    w0, h0 = np.array([w["width"] for w in W]), np.array([w["height"] for w in W])
    deep = np.round(np.arange(-1.2, 1.21, 0.1), 2)
    I = np.repeat(np.arange(len(W)), len(deep) * 3)
    S = np.tile(np.repeat(deep, 3), len(W))
    R = np.tile([-0.25, 0.0, 0.5], len(W) * len(deep))
    O = A[I] + N[I] * S[:, None] + np.c_[0 * R, R * h0[I], 0 * R]
    def reach(o, d):
        h = ray(o, d, 6.0)
        return h[:, 0], (h[:, 1:4] * d).sum(1) < 0
    up = np.array([0, 1.0, 0])
    l, a = reach(O, -U[I]); r, b = reach(O, U[I]); t, c = reach(O, np.tile(up, (len(O), 1))); d, e = reach(O, np.tile(-up, (len(O), 1)))
    wide, high = l + r, t + d
    ok = a & b & c & e & (wide > 0.5 * w0[I]) & (wide < 1.7 * w0[I] + 0.1) & (high > 0.5 * h0[I]) & (high < 1.7 * h0[I] + 0.1)
    rows, none = [], []
    for i, w in enumerate(W):
        k = np.flatnonzero(ok & (I == i))
        if not len(k):
            none.append(w)
            continue
        area = wide[k] * high[k]
        near = k[area < area.min() * 1.06 + 0.005]
        best = near[np.argmin(np.abs(S[near] - (S[near].max() - 0.12)))]
        o = O[best] + U[i] * (r[best] - l[best]) / 2 + up * (t[best] - d[best]) / 2
        rows.append(dict(w=w, i=i, o=o, high=high[best], seat=S[best], deep=(S[k].min(), S[k].max())))
    levels = np.linspace(-0.5, 0.5, 13)
    levels[0] += 0.012; levels[-1] -= 0.012
    J = np.repeat(np.arange(len(rows)), len(levels)); V = np.tile(levels, len(rows))
    o = np.array([rows[j]["o"] for j in J]) + up * (V * np.array([rows[j]["high"] for j in J]))[:, None]
    u = np.array([U[rows[j]["i"]] for j in J])
    L, la = reach(o, -u); Rr, ra = reach(o, u)
    F = np.array([q["o"] for q in rows]); n = np.array([N[q["i"]] for q in rows])
    inn, free = ray(F - n * 0.02, -n, 12)[:, 0], ray(F + n * 0.02, n, 12)[:, 0]
    panes, torn = [], []
    for j, q in enumerate(rows):
        k = J == j
        half = np.c_[-L[k], Rr[k]]
        good = la[k] & ra[k] & (half[:, 1] - half[:, 0] < 2 * q["w"]["width"] + 0.2)
        if good.sum() < 9:
            torn.append(q["w"]["id"])
        v = V[k] * q["high"]
        line = [[round(float(y), 3), round(float(x0), 3), round(float(x1), 3)] for y, (x0, x1), g in zip(v, half, good) if g]
        w = q["w"]
        size = max(b - a for _, a, b in line)
        top = line[-1][2] - line[-1][1]
        real = w["room"] if w["room_distance"] < 9 and w["owner"] != "farm" else ""
        panes.append(dict(id=w["id"], owner=w["owner"], at=[round(float(c), 3) for c in q["o"]], out=[round(float(n[j][0]), 4), round(float(n[j][2]), 4)], width=round(float(size), 3), height=round(float(q["high"]), 3), top="arch" if top < 0.72 * size else "flat",
                          seat=float(q["seat"]), wall=round(float(q["deep"][1] - q["deep"][0]), 1), room=real, lit=bool(real in lit), chapel=real == "chapel", glazed=not re.search(OPEN, w["id"]), free_in=round(float(min(inn[j], 12)), 2), free_out=round(float(min(free[j], 12)), 2), line=line))
    seats = seated(ray, sys.argv[5:], W, lit) if sys.argv[5:] else {}
    if whole and seats:
        seats.update({k: v for k, v in seated(Rays(whole), sys.argv[5:], W, lit).items() if not seats[k][0]})
    kept = {q["w"]["id"]: q for q in rows}
    for p in panes:
        if p["owner"] in SEAT_ONLY:
            p["glazed"] = p["seated"] = False
    place = {p["id"]: j for j, p in enumerate(panes)}
    for name, (good, p, text) in seats.items():
        if good and name in place:
            panes[place[name]] = p
        elif good:
            panes.append(p)
        elif name in place:
            panes[place[name]]["glazed"] = panes[place[name]]["seated"] = False
    if seats:
        print("seats:", sum(g for g, _, _ in seats.values()), "of", len(seats), "found in the stone;", "refused:", [(k, v[2]) for k, v in seats.items() if not v[0]])
    unknown = sorted(set(seats) - {w["id"] for w in W})
    if unknown:
        print("seats not in the window list:", unknown)
    json.dump(dict(units="metres; at is the middle of the glass, out points outside, line is height above at, left and right edge of the glass on the stone along x = (out.z, -out.x)", panes=panes), open(out, "w"), indent=0)
    E = np.array([[*(np.array(p["at"]) + np.array([p["out"][1], 0, -p["out"][0]]) * x + up * y)] for p in panes if not p.get("seated") for y, a, b in p["line"] for x in (a, b)])
    g = ray.near(E, 0.5) if len(E) else np.zeros(1)
    print(len(panes), "panes,", sum(p["lit"] for p in panes), "lit rooms behind,", sum(p["chapel"] for p in panes), "chapel,", collections.Counter(p["top"] for p in panes), f"edge to stone: middle {np.median(g) * 1000:.1f} mm, widest {g.max() * 1000:.1f} mm")
    print("without glass:", [p["id"] for p in panes if not p["glazed"]])
    print("no hole found:", [(w["id"], w["through"]) for w in none])
    print("outline torn:", torn)
    print("closed within 1.2 m inside:", [(p["id"], p["free_in"]) for p in panes if p["free_in"] < 1.2])
    print("closed within 1.2 m outside:", [(p["id"], p["free_out"]) for p in panes if p["free_out"] < 1.2])
    print("no room known:", sum(not p["room"] for p in panes), collections.Counter(p["owner"] for p in panes if not p["room"]))
    print("size against the list over 15 %:", sum(abs(p["width"] / W[q["i"]]["width"] - 1) > 0.15 or abs(p["height"] / W[q["i"]]["height"] - 1) > 0.15 for p in panes if p["id"] in kept for q in [kept[p["id"]]]))
    print("rooms with panes but no lamp:", sorted({p["room"] for p in panes if p["room"] and not p["lit"]}))


if __name__ == "__main__":
    main()

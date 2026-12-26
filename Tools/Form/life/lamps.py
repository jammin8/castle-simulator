import collections, json, math, os, re, sys
import numpy as np
from rays import Rays

STONE = {17, 18, 19, 25, 26, 27, 28}
WOOD = {23, 24, 30}
DARK = [(r"latrine|privy", "latrine, one goes with a hand light"), (r"cellar|old_store|strongroom|undercroft", "locked store, nobody inside at night"), (r"(?i)cache|breath|cave|tunnel|sally|secret|creep|crevice", "hidden way, kept dark on purpose"),
        (r"burnt_house|dovecote|hay_cote|poultry|cow_house", "empty or asleep"), (r"flue|drain|sink|gutter|well|shaft|cistern|drop_box", "no way for people"), (r"_loft", "store loft, unmanned")]
STRAW = r"stable|barn|hay|oat|flour|straw|candle|chandler|arrow|store|weaver|cloth|muleteers|basket|joiner|cooper|loft|timber"
FORM = {"bracket": dict(strength=1.0, reach=13.0, foot=1.72, out=0.262, up=0.66), "lantern": dict(strength=0.125, reach=8.0, foot=1.78, out=0.262, up=0.22),
        "brazier": dict(strength=3.125, reach=17.0, up=0.95), "small": dict(strength=0.125, reach=8.0), "niche": dict(strength=0.125, reach=8.0)}
SIGHT, SPACING, TURN = 24.0, 12.0, 2.4
GUARD = r"guard|watch|gate|lookout|murder|infirmary|post|walk|top of|stair|spiral"


def inside(ring, x, z):
    hit = False
    for (a, b), (c, d) in zip(ring, ring[1:] + ring[:1]):
        if (b > z) != (d > z) and x < (c - a) * (z - b) / (d - b) + a:
            hit = not hit
    return hit


def gather(folder):
    plan = json.load(open(folder + "/plan.json"))
    ring = plan["ring"]
    out, dark = [], []
    niches = []
    hidden = []
    for l in open(folder + "/world.ways"):
        q = l.split()
        if re.search(DARK[2][0], q[0]):
            p = np.array([[float(k) for k in c.split(",")[:3]] for c in q[2:]])
            hidden += [np.linspace(a, b, max(2, int(np.linalg.norm(b - a) / 0.4) + 1)) for a, b in zip(p, p[1:])]
    hidden = np.concatenate(hidden) if hidden else np.zeros((0, 3))
    def add(x, y, z, why, rank, near, room="", way="", arc=0.0, steep=False, span=0.0, extra=False):
        q = [r for p, r in DARK if re.search(p, why)]
        if not q and not room and len(hidden) and ((np.hypot(hidden[:, 0] - x, hidden[:, 2] - z) < 1.3) & (abs(hidden[:, 1] - y) < 1.2)).any():
            q = ["on a hidden way, kept dark on purpose"]
        if q:
            dark.append(dict(at=[round(x, 2), round(y, 2), round(z, 2)], name=why, why=q[0]))
        else:
            out.append(dict(p=(x, y, z), why=why, rank=rank, near=6.0 if steep else near * (1.5 if rank >= 3 else 1.2 if rank == 1 else 1), room=room, way=way, arc=arc, steep=steep, span=span, extra=extra))
    def wide(x, z):
        return inside(ring, x, z) or min(math.hypot(x - a, z - b) for a, b in ring) < 7
    for n, g in plan["gates_built"].items():
        x, z = g["at"]
        if not wide(x, z):
            continue
        fx, fz = g["facing"]
        for far in (1.8, -1.8):
            for s in (-1, 1) if g["width"] > 2 else (1,):
                w = s * (g["width"] / 2 + 0.7)
                add(x + fx * far - fz * w, g["sill"], z + fz * far + fx * w, f"gate {n} {'outside' if far > 0 else 'inside'}", 0, 2.6)
    rows = [l.split() for l in open(folder + "/world.places")]
    named = {q[1] for q in rows if q[0] == "room"}
    for q in rows:
        if q[0] == "door" and q[1] not in named and "house" in q[1]:
            w = [[float(k) for k in o[2:5]] for o in rows if o[0] == "window" and o[1].startswith(q[1] + "_light")]
            if w:
                a, b = np.array([float(k) for k in q[2:5]]), np.mean(w, 0)
                add(float(a[0] + b[0]) / 2, float(a[1]), float(a[2] + b[2]) / 2, q[1], 2, 6.5, q[1])
    for q in rows:
        if q[0] == "lamp":
            niches.append((q[1], [float(k) for k in q[2:9]]))
        if q[0] in ("stand", "door", "stair", "ladder", "room", "landing", "walk", "gate", "hatch"):
            v = [float(k) for k in q[2:9]]
            if not wide(v[0], v[2]):
                continue
            if q[0] == "room":
                nx, nz = max(1, round(v[5] / 7)), max(1, round(v[6] / 7))
                for i in range(nx):
                    for j in range(nz):
                        add(v[0] + ((i + 0.5) / nx - 0.5) * v[5], v[1], v[2] + ((j + 0.5) / nz - 0.5) * v[6], q[1], 2, 6.5, q[1])
                for i, j in ((-1, -1), (1, 1), (-1, 1), (1, -1)):
                    add(v[0] + i * 0.28 * v[5], v[1], v[2] + j * 0.28 * v[6], q[1], 2, 6.5, q[1], extra=True)
            elif q[0] == "door":
                for s in (0.9, -0.9):
                    add(v[0] + v[3] * s, v[1], v[2] + v[4] * s, "door " + q[1], 3, 8)
            elif q[0] == "stand":
                add(v[0], v[1], v[2], "post " + q[1], 1, 7.5)
            elif q[0] == "walk":
                add(v[0], v[1], v[2], "walk " + q[1], 1, 7.5)
            else:
                add(v[0], v[1], v[2], q[0] + " " + q[1], 3, 8)
    for t in list(plan["towers"].values()):
        if not t["roof"]:
            add(t["at"][0], t["top"] + 0.4, t["at"][1], "top of " + t["name"], 0, 5)
    def along(pts, why, rank, step=1.0):
        arc = 0.0
        for a, b in zip(pts, pts[1:]):
            a, b = np.array(a, float), np.array(b, float)
            flat = float(np.hypot(*(b - a)[[0, 2]]))
            n = max(1, int(flat / step))
            for k in range(n):
                p = a + (b - a) * k / n
                if wide(p[0], p[2]):
                    add(*p, why, rank, 7.5, way=why, arc=arc + flat * k / n, steep=abs(b[1] - a[1]) > 0.3 * flat, span=flat / n)
            arc += flat
    for k, w in plan["walls"].items():
        for i, y in enumerate(w["walk"]):
            a, b = w["line"][i], w["line"][i + 1]
            along([(a[0], y, a[1]), (b[0], y, b[1])], f"wall walk {k}/{i}", 4)
    for r in plan["roads"]:
        along([(q[0], q[2], q[1]) for q in r["points"]], "road " + r["name"], 5, 2)
    for l in open(folder + "/world.ways"):
        q = l.split()
        if q[1] != "places":
            along([tuple(map(float, c.split(",")))[:3] for c in q[2:]], "way " + q[0], 5)
    for n, y in plan["yards"].items():
        xs, zs = zip(*y["ring"])
        for x in np.arange(min(xs) + 2, max(xs), 4):
            for z in np.arange(min(zs) + 2, max(zs), 4):
                if inside(y["ring"], x, z) and inside(ring, x, z):
                    add(float(x), y["level"], float(z), "court " + n, 6, 9)
    return out, dark, niches


def main():
    mesh, folder, outfile = sys.argv[1:4]
    plan = json.load(open(folder + "/plan.json"))
    x, z = zip(*plan["ring"])
    mesh, _, whole = mesh.partition("+")
    box = (min(x) - 60, max(x) + 60, min(y["level"] for y in plan["yards"].values()) - 60, max(t["top"] for t in plan["towers"].values()) + 60, min(z) - 60, max(z) + 60)
    ray = Rays(mesh, box)
    S, dark, niches = gather(folder)
    P = np.array([q["p"] for q in S])
    down = ray(P + (0, 1.3, 0), (0, -1, 0), 4.0)
    good = (down[:, 0] < 3.6) & ~(np.array([q["extra"] for q in S]) & (np.abs(down[:, 0] - 1.3) > 0.6))
    lost = [q for q, g in zip(S, good) if not g]
    S = [q for q, g in zip(S, good) if g]
    P = P[good]
    P[:, 1] += 1.3 - down[good, 0]
    head = ray(P + (0, 0.05, 0), (0, 1, 0), 1.75)[:, 0] > 1.75
    S = [q for q, g in zip(S, head) if g]
    P = P[head]
    print(len(S), "places asked for,", len(lost), "without a floor,", int((~head).sum()), "without room for a head,", len(dark), "dark on purpose")
    cand = []

    many = 32
    a = np.arange(many) * 2 * math.pi / many
    D = np.c_[np.cos(a), 0 * a, np.sin(a)]
    O = np.repeat(P + (0, 1.9, 0), many, 0)
    H = ray(O, np.tile(D, (len(P), 1)), 3.6)
    who = np.repeat(np.arange(len(P)), many)
    ok = (H[:, 0] < 3.6) & (H[:, 0] > 0.35) & (np.abs(H[:, 2]) < 0.12) & np.isin(H[:, 4], list(STONE))
    Q = O[ok] + np.tile(D, (len(P), 1))[ok] * H[ok, :1]
    N, who, far = H[ok, 1:4], who[ok], H[ok, 0]
    N = N / np.linalg.norm(N, axis=1, keepdims=True)
    foot = ray(Q + N * 0.45, (0, -1, 0), 3.2)
    ok = (foot[:, 0] > 1.4) & (foot[:, 0] < 2.6)
    Q, N, who, far = Q[ok], N[ok], who[ok], far[ok]
    ground = Q[:, 1] - foot[ok, 0]
    side = np.c_[N[:, 2], 0 * N[:, 0], -N[:, 0]]
    side /= np.linalg.norm(side, axis=1, keepdims=True)
    rise = np.cross(N, side)
    rise *= np.sign(rise[:, 1:2])
    base = Q + rise * ((ground + 1.72 - Q[:, 1]) / rise[:, 1])[:, None]
    plate = [(u, v) for u in (-0.028, 0.028) for v in (0.004, 0.165, 0.326)]
    G = np.array([ray(base + side * u + rise * v + N * 0.5, -N, 0.8)[:, 0] for u, v in plate]).T
    lift = 0.5 - G.min(1)
    ok = (np.ptp(G, axis=1) < 0.010) & (np.abs(lift) < 0.12)
    base = base + N * lift[:, None]
    tip = base + N * 0.262 + rise * 0.66
    air = np.array([ray(base + rise * v + N * 0.02, N, 1.0)[:, 0] for v in (0.0, 0.35, 0.66)]).min(0)
    low = base + N * 0.262 + rise * 0.24
    over = ray(tip, (0, 1, 0), 1.6)
    sees_ = lambda q: ray(P[who] + (0, 1.6, 0), q - P[who] - (0, 1.6, 0), 0.98)[:, 0] >= 0.98
    wood = ok & (air > 0.55) & (ray.near(low, 0.6) > 0.12) & (ray(low, (0, 1, 0), 0.35)[:, 0] > 0.35) & sees_(low)
    ok &= (air > 0.85) & (over[:, 0] > 0.55) & ~((over[:, 0] < 1.4) & np.isin(over[:, 4], list(WOOD))) & (ray.near(tip, 0.6) > 0.2) & sees_(tip)
    wood &= ~ok
    for i in np.flatnonzero(ok | wood):
        cand.append(dict(s=int(who[i]), kind="bracket", closed=bool(wood[i]), cost=float(far[i]), low=low[i], at=base[i], normal=N[i], flame=low[i] if wood[i] else tip[i], touch=[base[i] + side[i] * u + rise[i] * v for u, v in plate]))
    walls = len(cand)

    many = 16
    a = np.arange(many) * 2 * math.pi / many
    places = np.concatenate([np.c_[np.cos(a) * r, 0 * a, np.sin(a) * r] for r in (0.0, 0.7, 1.2, 1.8, 2.5)])[many - 1:]
    who = np.repeat(np.arange(len(P)), len(places))
    B = P[who] + np.tile(places, (len(P), 1))
    legs = [(0.31 * math.cos(2 * math.pi * k / 3 + 0.2), 0.31 * math.sin(2 * math.pi * k / 3 + 0.2)) for k in range(3)]
    K = [ray(B + (x, 0.9, z), (0, -1, 0), 2.0) for x, z in legs + [(0, 0)]]
    F = np.array([k[:, 0] for k in K]).T
    B[:, 1] += 0.9 - F.min(1)
    ok = (np.ptp(F, axis=1) < 0.022) & (np.abs(B[:, 1] - P[who, 1]) < 0.4) & np.all([~np.isin(k[:, 4], list(WOOD)) & (k[:, 2] > 0.9) for k in K], axis=0)
    B, F, who = B[ok], F[ok], who[ok]
    mid = B + (0, 0.55, 0)
    ring = np.array([ray(mid, (math.cos(t), 0, math.sin(t)), 1.6)[:, 0] for t in np.arange(8) * math.pi / 4]).T
    over = ray(B + (0, 1.0, 0), (0, 1, 0), 3.0)
    see = ray(P[who] + (0, 1.0, 0), mid + (0, 0.45, 0) - P[who] - (0, 1.0, 0), 0.98)[:, 0] >= 0.98
    ok = (ring.min(1) > 0.42) & ((ring > 1.2).sum(1) >= 3) & (over[:, 0] > 1.6) & ~((over[:, 0] < 3) & np.isin(over[:, 4], list(WOOD))) & see
    ok &= ray.near(B + (0, 0.95, 0), 0.6) > 0.3
    wall = ring.min(1) < 0.95
    for i in np.flatnonzero(ok):
        top = F[i].min()
        cand.append(dict(s=int(who[i]), kind="brazier", closed=False, cost=6.0 + (0 if wall[i] else 1.5), at=B[i], normal=np.array([0, 1.0, 0]), flame=B[i] + (0, 0.95, 0), touch=[B[i] + (x, 0, z) for x, z in legs]))
    floors = len(cand)

    from scipy.spatial import cKDTree
    path = np.array([i for i, q in enumerate(S) if q["way"]])
    flatpath = cKDTree(P[path][:, [0, 2]])
    many = 32
    a = np.arange(many) * 2 * math.pi / many
    D = np.c_[np.cos(a), 0 * a, np.sin(a)]
    small = [(u, v) for u in (-0.022, 0.022) for v in (0.01, 0.08, 0.15)]
    have = np.zeros(len(S), bool)
    have[[c["s"] for c in cand if c["kind"] == "bracket"]] = True
    weak = np.array([i for i, q in enumerate(S) if q["steep"] or not have[i]])
    for high, dear in ((2.02, 0.0), (1.8, 1.0), (1.55, 2.0), (1.25, 3.0)):
        O = np.repeat(P[weak] + (0, high, 0), many, 0)
        H = ray(O, np.tile(D, (len(weak), 1)), 2.6)
        who = np.repeat(weak, many)
        ok = (H[:, 0] < 2.6) & (H[:, 0] > 0.3) & (np.abs(H[:, 2]) < 0.2) & np.isin(H[:, 4], list(STONE))
        Q, N, who, far = O[ok] + np.tile(D, (len(weak), 1))[ok] * H[ok, :1], H[ok, 1:4], who[ok], H[ok, 0]
        N = N / np.linalg.norm(N, axis=1, keepdims=True)
        side = np.c_[N[:, 2], 0 * N[:, 0], -N[:, 0]]
        side /= np.linalg.norm(side, axis=1, keepdims=True)
        rise = np.cross(N, side)
        rise *= np.sign(rise[:, 1:2])
        G = np.array([ray(Q + side * u + rise * v + N * 0.25, -N, 0.5)[:, 0] for u, v in small]).T
        lift = 0.25 - G.min(1)
        ok = (np.ptp(G, axis=1) < 0.010) & (np.abs(lift) < 0.10)
        Q, N, who, far, side, rise = (Q + N * lift[:, None])[ok], N[ok], who[ok], far[ok], side[ok], rise[ok]
        flame = Q + N * 0.06 + rise * 0.09
        ok = (ray(flame, (0, 1, 0), 0.5)[:, 0] > 0.16) & (ray(Q + N * 0.01 + rise * 0.09, N, 0.5)[:, 0] > 0.4) & (ray.near(flame, 0.3) > 0.045)
        eye = P[who] + (0, 1.6, 0)
        ok &= ray(eye, flame - eye, 0.97)[:, 0] >= 0.97
        tip = Q + N * 0.105
        for i in np.flatnonzero(ok):
            clear = True
            for k in flatpath.query_ball_point(tip[i][[0, 2]], 0.30):
                if 0.1 < tip[i][1] - P[path[k]][1] < 2.0:
                    clear = False
            if clear and (tip[i][1] - P[who[i]][1] >= 2.0 or far[i] - 0.105 >= 0.30):
                cand.append(dict(s=int(who[i]), kind="small", closed=True, cost=dear + float(far[i]), at=Q[i], normal=N[i], flame=flame[i], touch=[Q[i] + side[i] * u + rise[i] * v for u, v in small]))
    smalls = len(cand)
    tree, found = cKDTree(P + (0, 1.5, 0)), 0
    for name, (x, y, z, dx, dz, wide_, high) in niches:
        n = np.array([dx, 0, dz]) / math.hypot(dx, dz)
        spots = np.array([(x, y + 0.15, z) + n * s for s in np.arange(-0.5, 0.21, 0.05)])
        feet = [(0.035 * math.cos(2 * math.pi * k / 3), 0.035 * math.sin(2 * math.pi * k / 3)) for k in range(3)]
        F = np.array([ray(spots + (u, 0, v), (0, -1, 0), 0.4)[:, 0] for u, v in feet]).T
        base = spots + np.c_[0 * F[:, 0], -F.min(1), 0 * F[:, 0]]
        flame = base + (0, 0.085, 0)
        good = (np.ptp(F, axis=1) < 0.012) & (F.max(1) < 0.39) & (ray.near(flame, 0.3) > 0.06) & (ray(flame, (0, 1, 0), 0.5)[:, 0] > 0.12) & (ray(flame, n, 0.4)[:, 0] > 0.35) & (ray(flame, (0, 1, 0), 1.2)[:, 0] < 1.1)
        if not good.any():
            continue
        k = np.flatnonzero(good)[len(np.flatnonzero(good)) // 2]
        near = tree.query_ball_point(flame[k], 4.5)
        if not near:
            continue
        eye = P[near] + (0, 1.5, 0)
        free = ray(eye, flame[k] - eye, 0.96)[:, 0] >= 0.96
        found += bool(free.any())
        for i in np.array(near)[free]:
            cand.append(dict(s=int(i), kind="niche", closed=True, cost=float(np.linalg.norm(P[i] + (0, 1.5, 0) - flame[k])), name=name, at=base[k], normal=np.array([0, 1.0, 0]), flame=flame[k], touch=[base[k] + (u, 0, v) for u, v in feet]))
    print(walls, "places on walls,", floors - walls, "on floors,", smalls - floors, "for a small wall lantern,", found, "of", len(niches), "lamp niches, all tested")
    if whole:
        full = Rays(whole, box)
        at = np.array([c["flame"] for c in cand])
        near, over = full.near(at, 0.8), full(at, (0, 1, 0), 3.0)
        want = np.array([{"brazier": 0.6, "small": 0.04, "niche": 0.05}.get(c["kind"], 0.06 if c["closed"] else 0.4) for c in cand])
        sure = ray.near(at, 0.8)
        burn = np.array([c["kind"] == "brazier" for c in cand]) & (over[:, 0] < 3) & np.isin(over[:, 4], list(WOOD))
        bad = (near < want) & (near < sure - 0.01) | burn
        cand = [c for c, b in zip(cand, bad) if not b]
        print(int(bad.sum()), "places dropped, too near to loose timber")
    by = collections.defaultdict(list)
    for i, c in enumerate(cand):
        by[c["s"]].append(i)
    for k in by:
        by[k].sort(key=lambda i: cand[i]["cost"])
        w = [i for i in by[k] if cand[i]["kind"] == "bracket" and not cand[i]["closed"]][:2]
        l = [i for i in by[k] if cand[i]["kind"] == "bracket" and cand[i]["closed"]][:1]
        l += [i for i in by[k] if cand[i]["kind"] == "small"][:2] + [i for i in by[k] if cand[i]["kind"] == "niche"][:2]
        b = [i for i in by[k] if cand[i]["kind"] == "brazier"][:1]
        by[k] = w + b + l

    used = sorted({i for v in by.values() for i in v})
    T = np.array([cand[i]["flame"] for i in used])
    eye = P + (0, 1.5, 0)
    pairs = np.array([(i, j) for i, l in enumerate(cKDTree(T).query_ball_point(eye, SIGHT)) for j in l])
    v = T[pairs[:, 1]] - eye[pairs[:, 0]]
    far = np.linalg.norm(v, axis=1)
    free = ray(eye[pairs[:, 0]], v, 0.97)[:, 0] >= 0.97
    sees = collections.defaultdict(dict)
    for (i, j), f, d in zip(pairs, free, far):
        if f:
            sees[used[j]][int(i)] = float(d)
    best = np.full(len(S), 99.0)
    lamps, missed = [], []
    ways = collections.defaultdict(list)
    for i, q in enumerate(S):
        if q["steep"]:
            ways[q["way"]].append(i)
    bend = collections.defaultdict(dict)
    def light(j):
        l = lamps[j]
        for w in {S[k]["way"] for k in sees[l["c"]] if S[k]["steep"] and sees[l["c"]][k] < 2.5} | {S[l["s"]]["way"]}:
            own = [k for k in ways.get(w, []) if k in sees[l["c"]] and sees[l["c"]][k] < 2.5]
            if S[l["s"]]["way"] == w and S[l["s"]]["steep"]:
                own.append(l["s"])
            if not own:
                continue
            arcs = [S[k]["arc"] for k in own]
            for k in ways[w]:
                d = min(abs(S[k]["arc"] - a) for a in arcs)
                if d <= TURN and abs(P[k][1] - P[own[0]][1]) < 4:
                    bend[k][j] = d
                    best[k] = min(best[k], d)
    homes = collections.defaultdict(list)
    for i, q in enumerate(S):
        if q["room"]:
            homes[q["room"]].append(i)
    for i in sorted(range(len(S)), key=lambda i: S[i]["rank"] + 0.5 * S[i]["extra"]):
        q = S[i]
        if best[i] <= q["near"] or q["extra"] and any(best[k] <= 6.5 for k in homes[q["room"]]):
            continue
        top = q["why"].startswith("top of") or "watch_platform" in q["why"]
        straw = bool(re.search(STRAW, q["why"]))
        options = by.get(i, [])
        def rate(j):
            c = cand[j]
            if min((math.dist(c["flame"], l["flame"]) for l in lamps), default=99) < 2.4:
                return 99
            if c["kind"] == "niche":
                return 0 if q["steep"] or q["room"] else 5
            if c["kind"] == "small":
                return 1 if q["steep"] else 6
            if straw:
                return 0 if c["kind"] == "bracket" else 50
            return (0 if c["kind"] == "brazier" else 3) if top else (0 if c["kind"] == "bracket" and not c["closed"] else 1 if c["kind"] == "brazier" and not q["room"] else 2 if c["closed"] else 4)
        options = sorted(options, key=rate)
        if not options or rate(options[0]) >= 50:
            missed.append(i)
            continue
        c = cand[options[0]]
        kind = "lantern" if c["kind"] == "bracket" and (straw or c["closed"]) else c["kind"]
        f = FORM[kind]
        flame = c["flame"] if kind == c["kind"] or c["closed"] else c["low"]
        lamps.append(dict(id=f"lamp_{len(lamps)}", c=options[0], s=i, kind=kind, at=c["at"], normal=c["normal"], flame=flame, strength=f["strength"], reach=f["reach"], place=q["why"], room=q["room"], touch=c["touch"]))
        for k, d in sees[options[0]].items():
            best[k] = min(best[k], d)
        best[i] = min(best[i], q["near"])
        light(len(lamps) - 1)
    sky = ray(P + (0, 1.6, 0), (0, 1, 0), 40)[:, 0] >= 40
    seen = [dict() for _ in S]
    for j, l in enumerate(lamps):
        for k, d in sees[l["c"]].items():
            seen[k][j] = d
        l["open"] = bool(sky[l["s"]]) and not l["room"]
    for k, v in bend.items():
        for j, d in v.items():
            seen[k][j] = min(seen[k].get(j, 99), d)
    far_ = {0: 9, 1: 9, 2: 9, 3: 14, 4: SIGHT, 5: SIGHT, 6: SIGHT}
    need = [(12 if sky[k] else 6.5) if q["steep"] else 15 if sky[k] and q["rank"] < 4 else far_[q["rank"]] for k, q in enumerate(S)]
    mates = cKDTree(P)
    about = [[m for m in mates.query_ball_point(P[k], 1.4) if abs(P[m][1] - P[k][1]) < 0.7 and not q["room"]] or [k] for k, q in enumerate(S)]
    alive = set(range(len(lamps)))
    one = lambda k, some: any(d <= need[k] and j in some for j, d in seen[k].items())
    fine = lambda k, some: any(one(m, some) for m in (homes[S[k]["room"]] if S[k]["room"] else about[k]))
    served = [k for k in range(len(S)) if fine(k, alive)]
    uses = collections.defaultdict(list)
    for k in served:
        for j in {j for m in (homes[S[k]["room"]] if S[k]["room"] else about[k]) for j in seen[m]}:
            uses[j].append(k)
    F = np.array([l["flame"] for l in lamps])
    unique, tall = [], cKDTree(P)
    taken = np.zeros(len(S), bool)
    for k in range(len(S)):
        if S[k]["way"] and sky[k] and not taken[k]:
            unique.append(k)
            taken[tall.query_ball_point(P[k], 1.0 if S[k]["span"] < 1.6 else 1.9)] = True
    long_ = sum(max(1.0, S[k]["span"]) for k in unique)
    def thin(some, goal):
        some = set(some)
        while True:
            outside = [j for j in some if lamps[j]["open"]]
            if goal and long_ / max(1, len(outside)) >= goal:
                return some
            G = cKDTree(F[outside])
            crowd = G.query(F[outside], 2)[0][:, 1]
            for i in np.argsort(crowd):
                j = outside[i]
                if not all(fine(k, some - {j}) for k in uses[j]):
                    continue
                some.discard(j)
                break
            else:
                return some
    before = sum(l["open"] for l in lamps)
    kept = thin(alive, SPACING)
    least = thin(kept, 0)
    rooms_ = collections.Counter()
    for j in sorted(kept):
        l, q = lamps[j], S[lamps[j]["s"]]
        if l["room"]:
            rooms_[l["room"]] += 1
        l["rank"] = "spare" if j not in least or l["room"] and rooms_[l["room"]] > 1 else "evening" if (l["room"] or q["why"].startswith("door")) and not re.search(GUARD, q["why"], re.I) else "always"
    room = {q["room"] for k, q in enumerate(S) if q["room"] and any(d < 9 and j in kept for j, d in seen[k].items())}
    way = [k for k, q in enumerate(S) if q["rank"] in (4, 5)]
    left = [dict(at=[round(float(v), 2) for v in P[k]], name=S[k]["why"], why="no place that holds a lamp" if k in set(missed) else "lamp too far or hidden") for k in range(len(S)) if not S[k]["extra"] and not fine(k, kept)]
    best = np.array([min((d for j, d in s.items() if j in kept), default=99) for s in seen])
    lamps = [l for j, l in enumerate(lamps) if j in kept]
    print("under the sky:", before, "lamps, thinned to", sum(l["open"] for l in lamps), "on", round(long_), "m of way, one per", round(long_ / sum(l["open"] for l in lamps), 1), "m")
    print("rank", dict(collections.Counter(l["rank"] for l in lamps)))
    for i, l in enumerate(lamps):
        l["id"] = f"lamp_{i}"
        for k in ("c", "s", "open"):
            del l[k]
    clean = lambda v: [round(float(k), 4) for k in v]
    for l in lamps:
        for k in ("at", "normal", "flame"):
            l[k] = clean(l[k])
        l["touch"] = [clean(t) for t in l["touch"]]
        l["turn"] = round(math.atan2(l["normal"][0], l["normal"][2]), 4) if l["kind"] not in ("brazier", "niche") else 0.0
    json.dump(dict(units="metres, x east, y up, z south; at is the back of the plate or the middle between the feet; normal points away from the wall; turn about y, 0 looks south; strength 1 is one torch", world=os.path.basename(os.path.realpath(folder)),
                   lamps=lamps, lit_rooms=sorted(room), dark=dark + left), open(outfile, "w"), indent=0)
    n = collections.Counter(l["kind"] for l in lamps)
    d = np.array([best[i] for i in way])
    print(len(lamps), "lamps", dict(n), "| rooms lit", len(room), "| way points", len(way), f"within 6 m {np.mean(d <= 6) * 100:.0f} %, within 12 m {np.mean(d <= 12.4) * 100:.0f} %", "| places left without", len(left))
    print("left:", collections.Counter(re.sub(r"[_ /]?[0-9].*", "", l["name"]) for l in left).most_common(25))


main()

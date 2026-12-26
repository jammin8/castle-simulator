import heapq, math, os, sys, time
import numpy as np
from manifold3d import CrossSection, Manifold
from scipy.spatial import ConvexHull, cKDTree
HERE = os.path.dirname(os.path.abspath(__file__))
for q in (HERE, HERE[:HERE.index("Tools/Form") + 10]):
    if q not in sys.path:
        sys.path.insert(0, q)
import kit

VIEWS = [np.array([[1.0, 0, 0], [0, 0, 1.0]])] + [np.array([[math.cos(a), 0, math.sin(a)], [0, 1.0, 0]]) for a in np.arange(5) * math.pi / 5 + 0.2]


def outline(p, f, view):
    q = (p @ view.T)[f]
    a = (q[:, 1, 0] - q[:, 0, 0]) * (q[:, 2, 1] - q[:, 0, 1]) - (q[:, 1, 1] - q[:, 0, 1]) * (q[:, 2, 0] - q[:, 0, 0])
    q = np.where((a < 0)[:, None, None], q[:, ::-1], q)[np.abs(a) > 1e-9]
    return CrossSection([np.asarray(t) for t in q])


def seen(p, f):
    c = [outline(p, f, v) for v in VIEWS]
    return c, c[0].area(), float(np.mean([q.area() for q in c[1:]]))


def merge(p, f, stuff, goals, reach):
    n = len(p)
    a, b, c = p[f[:, 0]], p[f[:, 1]], p[f[:, 2]]
    m = np.cross(b - a, c - a)
    area = np.linalg.norm(m, axis=1) / 2
    m = m / np.maximum(2 * area, 1e-12)[:, None]
    plane = np.c_[m, -np.einsum("ij,ij->i", m, a)]
    Q = np.zeros((n, 4, 4))
    K = plane[:, :, None] * plane[:, None, :] * area[:, None, None]
    for k in range(3):
        np.add.at(Q, f[:, k], K)
    mass = np.zeros(n)
    for k in range(3):
        np.add.at(mass, f[:, k], area / 3)
    at = p.copy()
    owner = np.arange(n)
    age = np.zeros(n, int)
    alive = np.ones(n, bool)
    tris = [set() for _ in range(n)]
    links = [set() for _ in range(n)]
    F = f.copy()
    good = np.ones(len(F), bool)
    for k, t in enumerate(F):
        for i in range(3):
            tris[t[i]].add(k)
            links[t[i]].add(int(t[(i + 1) % 3]))
            links[t[i]].add(int(t[(i + 2) % 3]))
    if reach > 0:
        for i, j in cKDTree(p).query_pairs(reach, output_type="ndarray")[:40000]:
            links[i].add(int(j))
            links[j].add(int(i))
    size = np.linalg.norm(np.ptp(p, axis=0))
    heap = []

    def price(i, j):
        q = Q[i] + Q[j]
        w = mass[i] / max(1e-12, mass[i] + mass[j])
        best, spot = 1e18, None
        try:
            A = q[:3, :3] + np.eye(3) * 1e-3 * (mass[i] + mass[j])
            v = np.linalg.solve(A, -q[:3, 3] + 1e-3 * (mass[i] + mass[j]) * (at[i] * w + at[j] * (1 - w)))
            if np.linalg.norm(v - at[i]) + np.linalg.norm(v - at[j]) < 2.0 * np.linalg.norm(at[i] - at[j]) + 1e-6:
                spot = v
        except np.linalg.LinAlgError:
            pass
        for v in ((spot,) if spot is not None else ()) + (at[i], at[j], at[i] * w + at[j] * (1 - w)):
            h = np.append(v, 1.0)
            e = float(h @ q @ h)
            if e < best:
                best, where = e, v
        d = at[i] - at[j]
        return best + 2e-3 * min(mass[i], mass[j]) * float(d @ d) + 1e-12 * size, where

    def offer(i, j):
        e, v = price(i, j)
        heapq.heappush(heap, (e, i, j, age[i], age[j], tuple(v)))

    for i in range(n):
        for j in links[i]:
            if i < j:
                offer(i, j)
    count = len(F)
    out = []
    goals = list(goals)

    def keep():
        used = np.unique(F[good])
        new = np.full(n, -1)
        new[used] = np.arange(len(used))
        root = np.arange(n)
        for i in range(n):
            j = i
            while owner[j] != j:
                j = owner[j]
            root[i] = j
        out.append((at[used].copy(), new[F[good]].copy(), stuff[good].copy(), new[root]))

    while goals:
        if count <= goals[0]:
            keep()
            goals.pop(0)
            continue
        if not heap:
            keep()
            goals.pop(0)
            continue
        e, i, j, ai, aj, v = heapq.heappop(heap)
        if not (alive[i] and alive[j]) or age[i] != ai or age[j] != aj:
            continue
        v = np.array(v)
        flips = 0
        for x, other in ((i, j), (j, i)):
            for k in tris[x]:
                t = F[k]
                if other in t:
                    continue
                q = at[t]
                n0 = np.cross(q[1] - q[0], q[2] - q[0])
                q = np.where((t == x)[:, None], v, q)
                n1 = np.cross(q[1] - q[0], q[2] - q[0])
                l0, l1 = np.linalg.norm(n0), np.linalg.norm(n1)
                if l0 > 1e-10 and l1 > 1e-10 and n0 @ n1 < 0.1 * l0 * l1:
                    flips += 1
        if flips and e < size ** 4:
            heapq.heappush(heap, (e * 30 + 1e-9 * size, i, j, ai, aj, tuple(v)))
            continue
        at[i] = v
        Q[i] += Q[j]
        mass[i] += mass[j]
        alive[j] = False
        owner[j] = i
        age[i] += 1
        for k in list(tris[j]):
            t = F[k]
            if i in t:
                good[k] = False
                count -= 1
                for x in t:
                    tris[x].discard(k)
            else:
                t[t == j] = i
                tris[i].add(k)
        tris[j] = set()
        near = (links[i] | links[j]) - {i, j}
        links[i] = near
        for x in near:
            links[x].discard(j)
            links[x].add(i)
            offer(min(i, x), max(i, x))
    return out


def fit(p, f, top, side, want=1.0):
    p = p.copy()
    c = np.array([(p[:, 0].min() + p[:, 0].max()) / 2, p[:, 1].min(), (p[:, 2].min() + p[:, 2].max()) / 2])
    for _ in range(6):
        _, t, s = seen(p, f)
        h = math.sqrt(max(1e-9, top) / max(1e-9, t))
        h = min(1.6, max(0.4, h))
        v = min(1.6, max(0.4, side / max(1e-9, s) / h))
        p = c + (p - c) * (h, v, h)
        if abs(t / top - 1) < 0.004 and abs(s / side - 1) < 0.004:
            break
    return p


def swell(p, f, top, side):
    a, b, c = p[f[:, 0]], p[f[:, 1]], p[f[:, 2]]
    m = np.cross(b - a, c - a)
    n = np.zeros_like(p)
    for k in range(3):
        np.add.at(n, f[:, k], m)
    n = n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]
    size = np.linalg.norm(np.ptp(p, axis=0))
    lo, hi = -0.02 * size, 0.06 * size
    want = top + 2 * side
    for _ in range(9):
        d = (lo + hi) / 2
        _, t, w = seen(p + n * d, f)
        if t + 2 * w < want:
            lo = d
        else:
            hi = d
    q = p + n * d
    _, t, w = seen(q, f)
    c = (q.min(0) + q.max(0)) / 2
    h = min(1.12, max(0.9, math.sqrt(top / max(1e-9, t))))
    return c + (q - c) * (h, min(1.12, max(0.9, side / max(1e-9, w) / h)), h)


def off(p, f, top, side):
    _, t, w = seen(p, f)
    return abs(t / top - 1) + 2 * abs(w / side - 1)


def like(a, b):
    out = []
    for q, w in zip(a, b):
        both = (q ^ w).area()
        out.append(both / max(1e-9, q.area() + w.area() - both))
    return float(np.mean(out))


def spread(p, f, stuff, share):
    a, b, c = p[f[:, 0]], p[f[:, 1]], p[f[:, 2]]
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1) / 2
    want = share * area.sum()
    mine = np.zeros(len(share))
    out = np.zeros(len(f), np.uint8)
    for k in np.argsort(-area):
        room = want - mine
        first = stuff[k] if stuff is not None else -1
        pick = first if first >= 0 and room[first] > area[k] * 0.4 else int(np.argmax(room))
        out[k] = pick
        mine[pick] += area[k]
    return out


def miss(p, f, q, g, r):
    a, b, c = p[f[:, 0]], p[f[:, 1]], p[f[:, 2]]
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1) / 2
    k = r.choice(len(f), 500, p=area / area.sum())
    u, v = r.random(500), r.random(500)
    over = u + v > 1
    u[over], v[over] = 1 - u[over], 1 - v[over]
    x = a[k] + (b[k] - a[k]) * u[:, None] + (c[k] - a[k]) * v[:, None]
    a, ab, ac = q[g[:, 0]], q[g[:, 1]] - q[g[:, 0]], q[g[:, 2]] - q[g[:, 0]]
    best = np.full(len(x), 1e9)
    grid = np.array([(i / 6, j / 6) for i in range(7) for j in range(7 - i)])
    pts = (a[:, None] + grid[None, :, :1] * ab[:, None] + grid[None, :, 1:] * ac[:, None]).reshape(-1, 3)
    d, _ = cKDTree(pts).query(x)
    return float(np.quantile(np.minimum(best, d), 0.9))


def bulk(p, f, points):
    q = p[np.unique(ConvexHull(p).simplices)]
    while len(q) > points:
        h = ConvexHull(q)
        best, who = 1e18, 0
        for i in range(len(q)):
            rest = np.delete(q, i, 0)
            try:
                e = h.volume - ConvexHull(rest).volume
            except Exception:
                continue
            if e < best:
                best, who = e, i
        q = np.delete(q, who, 0)
        if len(q) > 60:
            order = np.argsort([np.min(np.linalg.norm(np.delete(q, i, 0) - q[i], axis=1)) for i in range(len(q))])
            q = np.delete(q, order[: (len(q) - 60) // 2 + 1], 0)
    m = Manifold.hull_points(q.astype(np.float32)).to_mesh64()
    return np.asarray(m.vert_properties)[:, :3].astype(float), np.asarray(m.tri_verts).astype(int)


def slim(p, f, stuff, most=1990):
    p, f = np.asarray(p, float), np.asarray(f, int)
    if len(f) <= most:
        return p, f, stuff
    return merge(p, f, stuff, (most,), 0.0)[0][:3]


def levels(name, v, far_goal=20):
    near = kit.make(name, v, kit.NEAR)
    p, f, stuff = slim(near["p"], near["f"], near["stuff"])
    size = float(np.linalg.norm(np.ptp(p, axis=0)))
    a, b, c = p[f[:, 0]], p[f[:, 1]], p[f[:, 2]]
    share = np.bincount(stuff, np.linalg.norm(np.cross(b - a, c - a), axis=1), len(kit.STUFF))
    share = share / share.sum()
    lines, top, side = seen(p, f)
    r = np.random.default_rng(5)
    big = size > 2.3
    far_goal = 56 if big else far_goal
    mid_goal = int(min(460, max(96, 0.27 * len(f))))
    drawn = {q: kit.make(name, v, q) for q in (kit.MID, kit.FAR)}

    def tries(goal, sources, hulls):
        cand = []
        for word, (q, g, k) in sources.items():
            if len(g) > goal:
                q, g, k, to = merge(q, g, k, (goal,), 0.03 * size)[0]
            else:
                to = np.arange(len(q))
            if len(g) < 6 or len(g) > goal:
                continue
            for how in (fit, swell):
                w = how(q, g, top, side)
                cand.append((like(lines, seen(w, g)[0]) - 0.6 * off(w, g, top, side) + (0.03 if word == "near" else 0), word + " " + how.__name__, w, g, spread(w, g, k, share), to if word == "near" else None))
        for points, word in hulls:
            try:
                hp, hf = bulk(p, f, points)
            except Exception:
                continue
            hp = fit(hp, hf, top, side)
            cand.append((like(lines, seen(hp, hf)[0]) - 0.6 * off(hp, hf, top, side), word, hp, hf, spread(hp, hf, None, share), None))
        return max(cand, key=lambda q: q[0])

    pick = lambda q: (q["p"].astype(float), q["f"].astype(int), q["stuff"])
    if len(f) > mid_goal:
        like_mid, how_mid, mp, mf, ms, m_to = tries(mid_goal, {"near": (p, f, stuff), "mid": pick(drawn[kit.MID])}, ())
    else:
        like_mid, how_mid, mp, mf, ms, m_to = 1.0, "same", p, f, stuff, np.arange(len(p))
    if m_to is None:
        m_to = cKDTree(mp).query(p)[1]
    score, word, fp, ff, fs, f_to = tries(far_goal, {"near": (p, f, stuff), "mid": pick(drawn[kit.MID]), "far": pick(drawn[kit.FAR])}, ((12, "hull"), (8, "block")))
    if f_to is None:
        f_to = cKDTree(fp).query(p)[1]
    down = np.full(len(mp), -1)
    for i in range(len(p)):
        if m_to[i] >= 0 and down[m_to[i]] < 0:
            down[m_to[i]] = f_to[i]
    out = [dict(p=p, f=f, stuff=stuff, to=m_to, err=0.0), dict(p=mp, f=mf, stuff=ms, to=down, err=miss(p, f, mp, mf, r) if len(mf) < len(f) else 0.0), dict(p=fp, f=ff, stuff=fs, to=None, err=miss(p, f, fp, ff, r))]
    for q in out:
        _, t, s = seen(q["p"], q["f"])
        q["top"], q["side"] = t / top - 1, s / side - 1
    return dict(name=name, variant=v, levels=out, how=how_mid + ", " + word, like=like(lines, seen(fp, ff)[0]), like_mid=like(lines, seen(mp, mf)[0]), size=size)


def main():
    import importlib
    for m in ("stores", "carts", "timber", "works", "defence", "built", "rooms"):
        importlib.import_module(m)
    import use
    use.settle()
    only = [a for a in sys.argv[1:] if not a.startswith("-")]
    total = [0, 0, 0]
    for name, facts in kit.SHAPES.items():
        if "base" in facts or (only and name not in only):
            continue
        for v in facts["use"]:
            t = time.time()
            try:
                q = levels(name, v)
            except Exception as e:
                print("BAD", name, v, repr(e)[:160], flush=True)
                continue
            c = [len(w["f"]) for w in q["levels"]]
            total = [a + b for a, b in zip(total, c)]
            mid, far = q["levels"][1:]
            note = "".join(f"  <- {w} {x:+.2f}" for w, x in (("mid top", mid["top"]), ("mid side", mid["side"]), ("far top", far["top"]), ("far side", far["side"])) if abs(x) > 0.03)
            print(f"{name + ' ' + str(v):16s} {c[0]:5d} {c[1]:4d} {c[2]:3d}  err {mid['err'] * 100:5.1f} {far['err'] * 100:5.1f} cm  like {q['like_mid']:.2f} {q['like']:.2f} {q['how']:22s} {time.time() - t:4.1f} s{note}", flush=True)
    print("triangles", *total)


main() if __name__ == "__main__" else None

import collections, math
import numpy as np
from manifold3d import Manifold, Mesh64
from scipy import ndimage, sparse
from scipy.sparse import csgraph
import yard
from inside import within

FINE = 0.1
TALL = 0.09


def index(points):
    near = collections.defaultdict(list)
    for k, p in enumerate(points):
        a, b = p.min(0), p.max(0)
        for i in range(math.floor(a[0] / 3), math.floor(b[0] / 3) + 1):
            for j in range(math.floor(a[2] / 3), math.floor(b[2] / 3) + 1):
                near[i, j].append(k)
    return near


def stand(whole, solids, near, k, p):
    tall = np.argsort(p[:, 1])
    feet = max(3, int((p[tall, 1] < p[tall[0], 1] + 0.035).sum()))
    low = p[tall[:feet]][:: max(1, feet // 48)]
    rest = p[tall[feet:]]
    rest = rest[rest[:, 1] < low[0, 1] + 0.4 * np.ptp(p[:, [0, 2]], axis=0).max()]
    def gap(q):
        g = max((c.position[1] for c in whole.ray_cast((q[0], q[1] + 0.8, q[2]), (q[0], q[1] - 2.0, q[2])) if c.normal[1] > 0.2), default=None)
        for m in near.get((math.floor(q[0] / 3), math.floor(q[2] / 3)), ()):
            if m != k and solids[m] is not None:
                h = solids[m].ray_cast((q[0], q[1] + 0.25, q[2]), (q[0], q[1] - 2.0, q[2]))
                if h:
                    g = max(g if g is not None else -99, h[0].position[1])
        return None if g is None else q[1] - g

    gaps = [g for g in map(gap, low) if g is not None]
    step = max(1, len(rest) // 26)
    for part in (rest[::step], rest if step > 1 else rest[:0]):
        if gaps and min(gaps) < 0.004:
            break
        gaps += [g for g in map(gap, part) if g is not None]
    if not gaps:
        return "nothing under it", 0.0
    if min(gaps) > 0.004:
        return "floats", float(min(gaps))
    middle = float(np.median(gaps[:len(low)]))
    if middle > TALL and len(gaps) >= len(low):
        return "hangs over", middle
    if max(gaps) < -TALL and np.ptp(p[:, 1]) < 1.0:
        return "sinks", float(max(gaps))
    return None, 0.0


PEN = ("hurdle",)


class Ways:
    def __init__(s, y):
        s.y = y
        s.x0, x1, s.z0, z1 = yard.BOX
        s.shape = int((z1 - s.z0) / FINE), int((x1 - s.x0) / FINE)
        k = y.STEP / FINE
        jj, ii = np.meshgrid(np.arange(s.shape[0]), np.arange(s.shape[1]), indexing="ij")
        at = np.clip(((jj + 0.5) / k).astype(int), 0, y.walk.shape[0] - 1), np.clip(((ii + 0.5) / k).astype(int), 0, y.walk.shape[1] - 1)
        s.walk, s.H = y.walk[at], y.H[at]
        s.under(y)
        s.room = ndimage.distance_transform_edt(s.walk) * FINE
        s.r = np.random.default_rng(1)

    def under(s, y):
        lines = []
        for q in y.places:
            top = y.gate(q["name"]) if q["what"] == "ramp" else None
            if top is not None:
                a, b = q["at"], top["at"]
                d = (b - a) / max(1e-6, np.hypot(*(b - a)[[0, 2]])) * (1, 0, 1)
                lines.append(([a - d * 2.0, a, b], 1.9))
        lines += [(w["line"][:, :3], 1.9) for w in y.ways if w["name"].endswith("_ramp_passage")]
        for line, r in lines:
            for a, b in zip(line, line[1:]):
                n = max(1, int(np.linalg.norm(b - a) / 0.2))
                for k in range(n + 1):
                    c = a + (b - a) * k / n
                    j, i = s.spot(c[0], c[2])
                    w = int(r / FINE)
                    if w < j < s.shape[0] - w and w < i < s.shape[1] - w:
                        g = np.mgrid[-w:w + 1, -w:w + 1]
                        disc, box = g[0] ** 2 + g[1] ** 2 <= w * w, np.s_[j - w:j + w + 1, i - w:i + w + 1]
                        new = disc & ~s.walk[box]
                        s.walk[box] |= disc
                        s.H[box][new] = c[1]

    def cells(s, p, f):
        a, b, c = p[f[:, 0]], p[f[:, 1]], p[f[:, 2]]
        area = np.linalg.norm(np.cross(b - a, c - a), axis=1) / 2
        n = np.minimum(400, np.ceil(area * 260)).astype(int) + 1
        i = np.repeat(np.arange(len(f)), n)
        u, w = s.r.random(len(i)), s.r.random(len(i))
        over = u + w > 1
        u[over], w[over] = 1 - u[over], 1 - w[over]
        q = a[i] + (b[i] - a[i]) * u[:, None] + (c[i] - a[i]) * w[:, None]
        g = s.y.near_y[s.y.cell(q[:, 0], q[:, 2])]
        q = q[(q[:, 1] > g + 0.3) & (q[:, 1] < g + 1.65)]
        return np.unique(np.clip(((q[:, 2] - s.z0) / FINE).astype(int), 0, s.shape[0] - 1) * s.shape[1] + np.clip(((q[:, 0] - s.x0) / FINE).astype(int), 0, s.shape[1] - 1))

    def spot(s, x, z):
        return int((z - s.z0) / FINE), int((x - s.x0) / FINE)

    def root(s, lab):
        j, i = s.spot(*s.y.hub)
        q = lab[j - 12:j + 12, i - 12:i + 12]
        return int(np.bincount(q[q > 0]).argmax()) if (q > 0).any() else 0

    def goals(s, cart):
        out = []
        for q in s.y.places:
            if q["what"] not in (("gate",) if cart else ("door", "stair", "gate")) or q["part"] in ("farm", "places"):
                continue
            j, i = s.spot(q["at"][0] + q["face"][0] * 0.9, q["at"][2] + q["face"][1] * 0.9)
            w = 14 if cart else 9
            if j < w or i < w or j > s.shape[0] - w or i > s.shape[1] - w or abs(s.H[j, i] - q["at"][1]) > 1.0:
                continue
            out.append((q["name"], np.s_[j - w:j + w, i - w:i + w]))
        return out

    def look(s, block, wide, cart):
        free = ndimage.distance_transform_edt(s.walk & ~block) * FINE > wide
        lab, bare = ndimage.label(free)[0], ndimage.label(s.room > wide)[0]
        a, b = s.root(lab), s.root(bare)
        have, could = lab == a if a else np.zeros(s.shape, bool), bare == b if b else np.zeros(s.shape, bool)
        return free, have, could, [(n, w) for n, w in s.goals(cart) if could[w].any() and not have[w].any()]

    def route(s, free, could, goals):
        idx = np.full(s.shape, -1)
        idx[could] = np.arange(could.sum())
        cost = np.where(free, 1.0, 30.0)
        rows, cols, w = [], [], []
        for a, b, d in ((np.s_[:, :-1], np.s_[:, 1:], 1.0), (np.s_[:-1, :], np.s_[1:, :], 1.0), (np.s_[:-1, :-1], np.s_[1:, 1:], 1.414), (np.s_[1:, :-1], np.s_[:-1, 1:], 1.414)):
            ok = could[a] & could[b]
            rows.append(idx[a][ok])
            cols.append(idx[b][ok])
            w.append((cost[a][ok] + cost[b][ok]) / 2 * d)
        n = int(could.sum())
        g = sparse.coo_matrix((np.concatenate(w), (np.concatenate(rows), np.concatenate(cols))), (n, n)).tocsr()
        at = np.argwhere(could)
        home = int(np.argmin(np.hypot(*(at - s.spot(*s.y.hub)).T)))
        far, back = csgraph.dijkstra(g, False, home, True)
        line = np.zeros(s.shape, bool)
        for _, w in goals:
            q = idx[w][could[w]]
            k = int(q[np.argmin(far[q])])
            while k >= 0:
                if line[tuple(at[k])]:
                    break
                line[tuple(at[k])] = True
                k = int(back[k])
        return line


def tidy(y):
    puts = [q for q in y.puts if q is not None]
    points = [q.form.p @ q.M.T + q.o for q in puts]
    solids = [q.form.solid.transform(np.c_[q.M, q.o]) for q in puts]
    near = index(points)
    gone = set()

    def drop(k):
        gone.add(k)
        solids[k] = None
        y.puts[puts[k].index] = None
        for i in range(math.floor(points[k][:, 0].min() / 3), math.floor(points[k][:, 0].max() / 3) + 1):
            for j in range(math.floor(points[k][:, 2].min() / 3), math.floor(points[k][:, 2].max() / 3) + 1):
                for m in near[i, j]:
                    if m not in gone and puts[m].y0 > puts[k].y0 + 0.12 and puts[m].y0 < puts[k].y1 + 0.1 and within(puts[k].poly, *puts[m].poly.mean(0)):
                        drop(m)

    wet = 0
    for k, q in enumerate(puts):
        for a, b, w, lo, hi in y.water:
            if k in gone or q.y1 < lo or q.y0 > hi:
                continue
            d = b - a
            p = np.r_[q.poly, (q.poly + np.roll(q.poly, -1, 0)) / 2, [q.poly.mean(0)]]
            t = np.clip((p - a) @ d / max(1e-6, d @ d), 0, 1)
            if np.hypot(*(a + t[:, None] * d - p).T).min() < w - 0.05:
                drop(k)
                wet += 1
    y.say(f"taken away beside the stream: {wet}")
    ways = Ways(y)

    def clearways():
        points[:] = [q.form.p @ q.M.T + q.o for q in puts]
        cells = [ways.cells(p, q.form.f) for p, q in zip(points, puts)]
        count = np.zeros(ways.shape[0] * ways.shape[1], np.int32)
        for k, c in enumerate(cells):
            if k not in gone:
                count[c] += 1
        for who, wide, cart in (("a cart", 1.12, True), ("a person", 0.32, False), ("a slim person", 0.285, False)):
            for turn in range(5):
                free, have, could, lost = ways.look(count.reshape(ways.shape) > 0, wide, cart)
                if not lost:
                    break
                line = ways.route(free, could, lost)
                band = (ndimage.distance_transform_edt(~line) * FINE <= wide + 0.1).ravel()
                out = [k for k in range(len(puts)) if k not in gone and len(cells[k]) and band[cells[k]].any()]
                for k in out:
                    if k not in gone:
                        was = set(gone)
                        drop(k)
                        for m in gone - was:
                            count[cells[m]] -= 1
                y.say(f"way cleared for {who} to {', '.join(n for n, _ in lost)}: {len(out)} things taken away")

    def openyards():
        points[:] = [q.form.p @ q.M.T + q.o for q in puts]
        cells = [ways.cells(p, q.form.f) if k not in gone else np.zeros(0, int) for k, (p, q) in enumerate(zip(points, puts))]
        count = np.zeros(ways.shape[0] * ways.shape[1], np.int32)
        for c in cells:
            count[c] += 1
        shut = set()
        for turn in range(14):
            free, have, could, lost = ways.look(count.reshape(ways.shape) > 0, 1.12, True)
            lab = ndimage.label(free & could & ~have)[0]
            size = np.bincount(lab.ravel()) * FINE ** 2
            size[0] = 0
            todo = [k for k in np.argsort(-size) if size[k] > 6 and tuple(np.argwhere(lab == k)[0] // 8) not in shut]
            if not todo:
                break
            yard_ = lab == todo[0]
            j, i = np.argwhere(yard_).mean(0)
            line = ways.route(free, could, [("yard", yard_)])
            band = (ndimage.distance_transform_edt(~line) * FINE <= 1.2).ravel()
            out = [k for k in range(len(puts)) if k not in gone and len(cells[k]) and band[cells[k]].any()]
            pen = any(w in puts[k].form.name for k in out for w in PEN)
            shut.add(tuple(np.argwhere(yard_)[0] // 8))
            where = f"{size[todo[0]]:.0f} m2 at ({ways.x0 + i * FINE:.1f},{ways.z0 + j * FINE:.1f})"
            pen = pen and size[todo[0]] < 30
            if pen or len(out) > size[todo[0]] / 2.5:
                y.say(f"yard stays closed to carts: {where}, {len(out)} things in the way: {', '.join(sorted({puts[k].form.name for k in out}))}")
                continue
            folds = {puts[k].group for k in out if puts[k].form.name in PEN} - {None}
            out += [k for k, q in enumerate(puts) if q.group in folds and q.form.name in PEN and k not in out]
            for k in out:
                if k not in gone:
                    was = set(gone)
                    drop(k)
                    for m in gone - was:
                        count[cells[m]] -= 1
            y.say(f"yard opened for carts: {where}, {len(out)} things taken away")

    clearways()
    openyards()
    fixed = collections.Counter()
    for cell in list(near.values()):
        for n, a in enumerate(cell):
            for b in cell[n + 1:]:
                if a in gone or b in gone or np.any(points[a].min(0) > points[b].max(0)) or np.any(points[b].min(0) > points[a].max(0)):
                    continue
                both = solids[a] ^ solids[b]
                if not both.is_empty() and both.volume() > 7e-4:
                    drop(min(a, b, key=lambda k: np.ptp(points[k], 0).prod()))
                    fixed["through another"] += 1
    for turn in range(2):
        for k in range(len(puts)):
            if k in gone:
                continue
            q = puts[k]
            why, gap = (None, 0.0) if q.form.base in yard.HUNG else stand(y.whole, solids, near, k, points[k])
            if why is None:
                continue
            if why == "floats" and gap < 0.09:
                q.o = q.o - (0, gap + 0.014, 0)
                points[k] = points[k] - (0, gap + 0.014, 0)
                solids[k] = q.form.solid.transform(np.c_[q.M, q.o])
                q.y0, q.y1 = q.y0 - gap - 0.014, q.y1 - gap - 0.014
                fixed["lowered"] += 1
            else:
                drop(k)
                fixed[why] += 1
    kin = collections.defaultdict(list)
    for k, q in enumerate(puts):
        if k not in gone:
            kin[q.form.base, q.form.variant].append(k)
    for ks in kin.values():
        fr = {k: yard.angles(puts[k].M @ puts[k].form.R)[:3] for k in ks}
        like = lambda a, b: np.hypot(*(puts[a].o - puts[b].o)[[0, 2]]) < 15.1 and yard.alike(puts[a].form.base, fr[a], fr[b])
        for n, k in enumerate(ks):
            if not any(like(k, m) for m in ks[:n]):
                continue
            q, was, old = puts[k], puts[k].M, fr[k]
            for z in (0.93, 1.07, 0.87, 1.13, 0.82) if q.mode == "rest" or q.y1 - q.y0 < 0.5 else ():
                q.M = was * z
                fr[k] = (old[0], old[1], old[2] * z)
                if not any(like(k, m) for m in ks if m != k):
                    fixed["resized"] += 1
                    break
            else:
                q.M, fr[k] = was, old
                drop(k)
                fixed["twin"] += 1
            q.solid = None
    clearways()
    for k, q in enumerate(puts):
        if k not in gone:
            solids[k] = q.form.solid.transform(np.c_[q.M, q.o])
    for turn in range(6):
        was = len(gone)
        for cell in list(near.values()):
            for n, a in enumerate(cell):
                for b in cell[n + 1:]:
                    if a in gone or b in gone or np.any(points[a].min(0) > points[b].max(0)) or np.any(points[b].min(0) > points[a].max(0)):
                        continue
                    both = solids[a] ^ solids[b]
                    if not both.is_empty() and both.volume() > 7e-4:
                        drop(min(a, b, key=lambda k: np.ptp(points[k], 0).prod()))
        for k in range(len(puts)):
            if k not in gone and puts[k].form.base not in yard.HUNG and stand(y.whole, solids, near, k, points[k])[0]:
                drop(k)
        fixed["last pass"] += len(gone) - was
        if len(gone) == was:
            break
    y.say("tidied:", dict(fixed), "|", sum(q is not None for q in y.puts), "copies stay")

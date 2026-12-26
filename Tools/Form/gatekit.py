import copy
import re
from wear import worn as chipped
from world import *

STONE = dict(side="wall_face", top="wall_top", bottom="wall_face")
DRESSED = "dressed"


def head(width, height, rise, form="round", sides=28):
    half, spring = width / 2, height - rise
    if form == "round":
        radius = (half * half + rise * rise) / (2 * rise)
        reach = math.asin(min(1, half / radius)) if rise <= half else math.pi - math.asin(half / radius)
        arc = [(radius * math.sin(a), height - radius + radius * math.cos(a)) for a in np.linspace(reach, -reach, sides + 1)]
    elif form == "pointed":
        radius = (half * half + rise * rise) / (2 * half)
        reach = math.atan2(rise, radius - half)
        right = [(half - radius + radius * math.cos(a), spring + radius * math.sin(a)) for a in np.linspace(0, reach, sides // 2 + 1)]
        right[-1] = (0.0, height)
        arc = right + [(-x, y) for x, y in right[-2::-1]]
    else:
        arc = [(half, height), (-half, height)]
    return arc


def opening(width, height, rise, form="round", sides=28, sink=0.0):
    return [(-width / 2, -sink), (width / 2, -sink)] + head(width, height, rise, form, sides)


WEAR = re.compile("corbel|guard|bollard|bumper|spout|stop|coping|springer|impost|cap/|stub")
LOOSE = re.compile("corbel|guard|bollard|bumper|spout|stub")


class Gate:
    def __init__(self, w, number):
        q = plan.GATES[number]
        self.w, self.id, self.q = w, number, q
        self.leg = legs(q["wall"])[q["leg"]]
        self.at, self.out = np.array(q["at"], float), self.leg.out
        self.right = np.array([self.out[1], -self.out[0]])
        self.sill, self.width, self.height, self.thick = q["sill"], q["width"], q["height"], self.leg.thick
        self.walk = self.leg.walk - self.sill
        c = [self.local(self.leg.a), self.local(self.leg.b)]
        c.sort()
        self.ends = c
        self.name = f"gate/{number}"
        self.r = w.rng(self.name)
        self.stages, self.owners = [([], [])], {}
        self.m = np.array([[self.right[0], 0, self.out[0], self.at[0]], [0, 1, 0, self.sill], [self.right[1], 0, self.out[1], self.at[1]]])

    def local(self, p):
        e = np.asarray(p, float) - self.at
        return float(e @ self.right), float(e @ self.out)

    def point(self, s, y, d):
        x, z = self.at + self.right * s + self.out * d
        return float(x), self.sill + y, float(z)

    def ground(self, s, d):
        x, _, z = self.point(s, 0, d)
        return self.w.ground(x, z) - self.sill

    def foot(self, s0, s1, d0, d1, deep=3.0):
        return min(self.ground(s, d) for s in np.linspace(s0, s1, 7) for d in np.linspace(d0, d1, 7)) - deep

    def put(self, local):
        return local.transform(self.m)

    def add(self, local, kind=None, piece="wall"):
        if kind == "dressed" and WEAR.search(piece) and local.num_tri() <= 60:
            self.count = getattr(self, "count", 0) + 1
            local = chipped(local, f"{self.name}/{piece}/{self.count}", vary=0.05 if LOOSE.search(piece) else 0.0, broken=0.1 if LOOSE.search(piece) else 0.0)
        self.stages[-1][0].append(self.mark(local, kind or STONE, piece))

    def cut(self, local, kind="opening", piece="wall", scope="own"):
        if scope != "rest": self.stages[-1][1].append(self.mark(local, kind, piece))
        if scope in ("built", "rest"): self.w.cut(self.put(local), kind if isinstance(kind, str) else kind["side"], f"{self.name}/{piece}", "rest")

    def mark(self, local, kind, piece):
        m = self.put(local).as_original()
        self.owners[m.original_id()] = (kind, f"{self.name}/{piece}")
        return m

    def aside(self, by):
        q = copy.copy(self)
        q.at = self.at + self.right * by
        q.m = self.m.copy()
        q.m[0, 3], q.m[2, 3] = q.at
        return q

    def then(self):
        self.stages.append(([], []))

    def done(self, bend=None):
        whole = Manifold()
        for adds, cuts in self.stages:
            whole = Manifold.batch_boolean([whole] + adds, m3.OpType.Add)
            if cuts: whole = whole - Manifold.batch_boolean(cuts, m3.OpType.Add)
        bodies = whole.decompose()
        kept = [b for b in bodies if b.volume() > 0.0004]
        self.lost = len(bodies) - len(kept)
        if self.lost: whole = Manifold.batch_boolean(kept, m3.OpType.Add) if len(kept) > 1 else kept[0]
        self.whole = whole
        self.w.add(whole, owners=self.owners, piece=self.name)

    def place(self, what, name, s, y, d, face=(0, 1), size=(1, 2)):
        f = self.right * face[0] + self.out * face[1]
        self.w.place(what, name, self.point(s, y, d), f, size)

    def room(self, name, s, y, d, wide, deep, high, men=0):
        self.w.room(f"{self.q['name']} {name}", self.point(s, y, d), (wide, deep) if abs(self.right[0]) > 0.7 else (deep, wide), high, men)

    def way(self, name, points):
        if hasattr(self.w, "way"):
            self.w.way(f"{self.q['name']} {name}", [(*self.point(s, y, d), wide, high) for s, y, d, wide, high in points])


def block(s0, s1, y0, y1, d0, d1):
    return Manifold.cube((s1 - s0, y1 - y0, d1 - d0)).translate((s0, y0, d0))


def taper(low, high, y0, y1):
    ring = lambda q, y: [(q[0], y, q[2]), (q[1], y, q[2]), (q[1], y, q[3]), (q[0], y, q[3])]
    return hull(ring(low, y0) + ring(high, y1))


def column(poly, y0, y1, top=None):
    return prism(poly, y0, y1, top)


def tunnel(shape, d0, d1, drop=0.0):
    a, b = [(s, y, d0) for s, y in shape], [(s, y - drop, d1) for s, y in shape]
    n = len(shape)
    faces = []
    for i in range(n):
        j = (i + 1) % n
        faces += [(i, j, n + j), (i, n + j, n + i)]
    for i, j, k in fan(shape):
        faces += [(i, k, j), (n + i, n + j, n + k)]
    return solid(a + b, faces)


def across(shape, s0, s1):
    a, b = [(s0, y, d) for d, y in shape], [(s1, y, d) for d, y in shape]
    n = len(shape)
    faces = []
    for i in range(n):
        j = (i + 1) % n
        faces += [(i, j, n + j), (i, n + j, n + i)]
    for i, j, k in fan(shape):
        faces += [(i, k, j), (n + i, n + j, n + k)]
    return solid(a + b, faces)


def drum(s, d, radius, y0, y1, top=None, sides=36, turn=0.0):
    return round_((s, d), radius, y0, y1, top, sides, turn)


def dee(s, d, radius, back, y0, y1, top=None, sides=24):
    def ring(r):
        return [(s + r, back), (s + r, d)] + [(s + r * math.cos(a), d + r * math.sin(a)) for a in np.linspace(0, math.pi, sides + 1)[1:-1]] + [(s - r, d), (s - r, back)]
    return prism(ring(radius), y0, y1, ring(top or radius))


def slit(s, y, d, face, high=1.35, wide=0.07, splay=0.75, deep=1.4, lift=0.0):
    f = np.array(face, float) / math.hypot(*face)
    r = np.array([f[1], -f[0]])
    at = np.array([s, d])
    q = lambda u, v, t: (at[0] + r[0] * u - f[0] * t, y + v, at[1] + r[1] * u - f[1] * t)
    throat = [q(u, v, t) for t in (-0.5, 0.12) for u in (-wide / 2, wide / 2) for v in (0, high)]
    room = [q(u * wide / 2, v, 0.10) for u in (-1, 1) for v in (0, high)] + [q(u * splay / 2, v, deep) for u in (-1, 1) for v in (-lift, high + 0.12)]
    return hull(throat), hull(room)


def arrow(s, y, d, face, high=0.7, deep=1.0, broad=0.56, lip=0.3, wide=0.07, lift=0.0):
    f = np.array(face, float) / math.hypot(*face)
    r = np.array([f[1], -f[0]])
    q = lambda u, v, t: (s + r[0] * u - f[0] * t, y + v, d + r[1] * u - f[1] * t)
    ring_ = lambda w, low, top, t: [q(u * w / 2, v, t) for u in (-1, 1) for v in (low, top)]
    return hull(ring_(wide, 0, high, -0.5) + ring_(wide, 0, high, 0.065)), hull(ring_(wide, 0, high, 0.05) + ring_(broad, -0.3 * lift, high + 0.06, lip)), hull(ring_(broad, -0.3 * lift, high + 0.06, lip - 0.01) + ring_(broad * 1.06, -lift, high + 0.12, deep))


def embrasure(s, y, d, face, floor, high=1.25, deep=1.45, wide=0.07, lip=0.5, broad=0.88, step=0.1):
    f = np.array(face, float) / math.hypot(*face)
    r = np.array([f[1], -f[0]])
    q = lambda u, v, t: (s + r[0] * u - f[0] * t, v, d + r[1] * u - f[1] * t)
    throat = [q(u, y + v, t) for t in (-0.5, 0.08) for u in (-wide / 2, wide / 2) for v in (0, high)]
    fan_ = [q(u * wide / 2, y + v, 0.065) for u in (-1, 1) for v in (0, high)] + [q(u * (broad / 2 - 0.05), y + v, lip) for u in (-1, 1) for v in (0, high + 0.1)]
    top = max(floor + 2.02, y + high + 0.2)
    niche = [q(u * broad / 2, v, t) for t in (lip - 0.03, deep) for u in (-1, 1) for v in (floor + step, top - 0.14)] + [q(u * broad / 4, top - 0.03, t) for t in (lip - 0.03, deep) for u in (-1, 1)] + [q(0, top, t) for t in (lip - 0.03, deep)]
    return hull(throat), hull(fan_), hull(niche)


def steps(s0, s1, y0, d0, rise, going, count, sign=1, under=1.0):
    out = []
    for k in range(count):
        a = d0 + sign * going * k
        b = a + sign * (going + 0.04)
        out.append(block(s0, s1, y0 - under, y0 + rise * (k + 1), min(a, b), max(a, b)))
    return out


def newel(g, s, d, y0, y1, radius=0.98, start=0.0, hand=1, rise=0.195, piece="stair", per=13):
    count = int(round((y1 - y0) / rise))
    rise = (y1 - y0) / count
    g.cut(drum(s, d, radius, y0 - 0.02, y1 + 2.15, sides=28), "opening", piece, "built")
    for k in range(count):
        a, b = start + hand * k * 2 * math.pi / per, start + hand * (k + 1.12) * 2 * math.pi / per
        q = lambda t, r, y: (s + r * math.cos(t), y, d + r * math.sin(t))
        y = y0 + rise * (k + 1)
        rim = [q(t, r, h) for t in (a, (a + b) / 2, b) for r in (0.05, radius + 0.12) for h in (y - rise - 0.09, y)]
        yield hull(rim), y
    yield drum(s, d, 0.12, y0 - 0.3, y1 + 1.0, sides=12), None


def crown_ring(g, inner, outer, y, gaps, piece, low=1.0, high=1.9):
    ring = outer(y - 0.05, y + high) - inner(y - 0.2, y + high + 0.2)
    for c in gaps:
        ring = ring - c.translate((0, y + low, 0))
    g.add(ring, dict(side="wall_face", top="wall_top"), piece)


def merlons(g, s0, s1, d0, d1, y, piece, low=1.0, high=1.9, solid_=1.35, gap=0.7, name="merlon"):
    g.add(block(s0, s1, y - 0.05, y + low, d0, d1), STONE, piece)
    length = s1 - s0
    n = max(1, int(round((length + gap) / (solid_ + gap))))
    r = g.w.rng(f"{g.name} {piece} {s0:.1f}")
    wide = np.array([r.uniform(0.85, 1.15) for _ in range(n)])
    free = np.array([r.uniform(0.88, 1.12) for _ in range(max(0, n - 1))])
    scale = (length - gap * free.sum()) / (solid_ * wide.sum()) if n > 1 else length / (solid_ * wide.sum())
    s = s0
    for k in range(n):
        e = s + solid_ * wide[k] * scale
        g.add(block(s, e, y + low - 0.1, y + high + r.uniform(-0.05, 0.05), d0, d1), STONE, piece)
        s = e + (gap * free[k] if k < n - 1 else 0)


def shoulders(g, reach=0.9, inside=2.0):
    all_ = legs(g.q["wall"])
    k, t = g.q["leg"], g.thick / 2
    for side in (0, 1):
        low = g.leg.a if g.local(g.leg.a)[0] < g.local(g.leg.b)[0] else g.leg.b
        end = g.ends[side][0]
        near = [q for q in (k - 1, k + 1) if 0 <= q < len(all_)]
        here = g.point(end, 0, 0)
        mate = min(near, key=lambda q: min(math.dist(all_[q].a, (here[0], here[2])), math.dist(all_[q].b, (here[0], here[2]))))
        top = min(g.leg.walk, all_[mate].walk) - g.sill
        s0, s1 = (end - reach, end + inside) if side == 0 else (end - inside, end + reach)
        g.add(block(s0, s1, g.foot(s0, s1, -t, t), top, -t, t), dict(side="wall_face", top="paving"), f"shoulder/{side}")
        a, b = (end - reach, end + 0.4) if side == 0 else (end - 0.4, end + reach)
        g.add(block(a, b, top - 0.05, top + 1.0, t - 0.55, t), STONE, f"shoulder/{side}")


def beside(g, step):
    return legs(g.q["wall"])[g.q["leg"] + step].walk - g.sill


def climb(stops, hand=1, half=0.48, low=0.18, high=0.215):
    legs_ = []
    for (a, y, *p), (b, z, *q) in zip(stops, stops[1:]):
        e, f = p[0] if p else half, q[0] if q else half
        best = None
        for n in range(max(1, math.ceil((z - y) / high)), max(2, int((z - y) / low) + 2)):
            for m in range(0, 6):
                free = (hand * (b - a)) % (2 * math.pi) + 2 * math.pi * m - e - f
                if free < 0: continue
                pitch = free / max(1, n - 1)
                turn = (z - y) / n * 2 * math.pi / pitch if pitch > 0 else 0
                miss = abs(math.log(max(pitch, 1e-3) / 0.43)) + (4 if turn < 2.36 and free > 2 * math.pi - e - f else 0) + (3 if pitch < 0.29 or pitch > 0.66 else 0) + 0.02 * abs((z - y) / n - 0.2) / 0.01
                if best is None or miss < best[0]: best = (miss, n, pitch, (z - y) / n, turn)
        legs_.append(best)
    return legs_


def spiral(g, s, d, stops, radius=0.95, hand=1, piece="stair", half=0.48, head=2.15, post=0.12):
    found = climb(stops, hand, half)
    treads = []
    at, y = stops[0][0], stops[0][1]
    wide = lambda q: q[2] if len(q) > 2 else half
    treads.append((at - hand * wide(stops[0]), at + hand * wide(stops[0]), y, 0.2))
    for (a, b, leg) in zip(stops, stops[1:], found):
        _, n, pitch, rise, _ = leg
        x, y = a[0] + hand * wide(a) if a is stops[0] else end, a[1]
        for k in range(1, n): treads.append((x + hand * pitch * (k - 1), x + hand * pitch * k, y + rise * k, rise))
        x = x + hand * pitch * (n - 1)
        end = x + hand * 2 * wide(b)
        treads.append((x, end, b[1], rise))
    r, flat = g.w.rng(f"{g.name} {piece} risers"), {round(q[1], 4) for q in stops}
    treads = [(a, b, y if round(y, 4) in flat else y + r.uniform(-0.01, 0.01), rise) for a, b, y, rise in treads]
    g.cut(drum(s, d, radius, stops[0][1] - 0.02, stops[-1][1] + head, sides=28), "opening", piece, "built")
    q = lambda t, r, y: (s + r * math.cos(t), y, d + r * math.sin(t))
    out, path = [], []
    for k, (a, b, y, rise) in enumerate(treads):
        over = hand * 0.05
        n = max(2, int(math.ceil(abs(b - a) / 0.3)))
        for i in range(n):
            u, v = a + (b - a) * i / n, a + (b - a) * (i + 1) / n + over
            out.append((hull([q(t, r, h) for t in (u, (u + v) / 2, v) for r in (0.05, radius + 0.12) for h in (y - rise - (0.05 if k else 0.4), y)]), y))
        for t in np.linspace(a, b, n + 1)[:-1] if n > 2 else ((a + b) / 2,): path.append((s + 0.58 * radius * math.cos(t), y, d + 0.58 * radius * math.sin(t), 0.8, 2.0))
    out.append((drum(s, d, post, stops[0][1] - 0.3, stops[-1][1] + head - 0.1, sides=12), None))
    def level(angle, near):
        best = None
        for a, b, y, _ in treads:
            lo, hi = min(a, b), max(a, b)
            t = angle + 2 * math.pi * math.ceil((lo - angle) / (2 * math.pi))
            if t <= hi + 1e-6 and (best is None or abs(y - near) < abs(best - near)): best = y
        return near if best is None else best
    return out, path, level, found

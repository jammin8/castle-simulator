import json, math, os
import numpy as np
from manifold3d import Manifold, Mesh64, OpType
HERE = os.path.dirname(os.path.abspath(__file__)); HERE = HERE if os.path.exists(HERE + "/beds.f32") else os.path.dirname(HERE)
JA, JB = np.array([.848, 0, .530]), np.array([-.530, 0, .848])
_bed = np.fromfile(os.path.join(HERE, "beds.f32"), "<f4").reshape(289, 257).astype(float)
_beds = json.load(open(os.path.join(HERE, "beds.json")))["beds"]

def _hash(*ints):
    h = np.full(np.broadcast(*ints).shape, 1469598103934665603, np.uint64)
    for i in ints: h = (h ^ (np.asarray(i).astype(np.int64).astype(np.uint64))) * np.uint64(1099511628211); h ^= h >> np.uint64(29); h *= np.uint64(0x9E3779B97F4A7C15); h ^= h >> np.uint64(32)
    return (h >> np.uint64(11)).astype(float) / 9007199254740992.0

def _splits():
    r = np.random.default_rng(4242); edge, soft = [], []
    for b in _beds:
        if b["base"] > 175 or b["base"] + b["thick"] < -60: continue
        y, top, hard = b["base"], b["base"] + b["thick"], b["hard"]
        while y < top - .08:
            t = r.uniform(.42, 1.35) if hard > .3 else r.choice([r.uniform(.16, .42), r.uniform(.4, .8)]); t = min(t, top - y); t = top - y if top - y - t < .14 else t
            edge.append(y); soft.append(r.uniform(0, .16) if hard > .3 else r.uniform(.45, 1.0) if t < .42 else r.uniform(.3, .75)); y += t
    return np.array(edge), np.array(soft)
EDGE, SOFT = _splits()

def layer(p):
    u, v = np.clip((p[:, 0] + 256) / 2, 0, 255.999), np.clip((p[:, 2] + 312) / 2, 0, 287.999); i, j = u.astype(int), v.astype(int); a, b = u - i, v - j
    return (_bed[j, i] * (1 - a) + _bed[j, i + 1] * a) * (1 - b) + (_bed[j + 1, i] * (1 - a) + _bed[j + 1, i + 1] * a) * b + .98 * p[:, 1]
def softness(p): return SOFT[np.clip(np.searchsorted(EDGE, layer(p), "right") - 1, 0, len(SOFT) - 1)]
def bed_height(x, z, value): q = np.array([[x, 0.0, z]]); return float((value - layer(q)[0]) / .98)

def noise(p, size, seed):
    q = p / size + 531.7 + seed * 17.13; i = np.floor(q).astype(np.int64); f = q - i; f = f * f * (3 - 2 * f); out = 0
    for c in range(8):
        d = [(c >> k) & 1 for k in range(3)]; w = np.prod([f[:, k] if d[k] else 1 - f[:, k] for k in range(3)], axis=0); out = out + w * _hash(i[:, 0] + d[0], i[:, 1] + d[1], i[:, 2] + d[2], np.int64(seed))
    return out * 2 - 1

CREASE, SKY = .22, None

def _cells(c, s, group, seed, n):
    edge = lambda i: i * s + s * .34 * (_hash(i, group, np.int64(seed + 7 + n)) - .5); i = np.floor(c / s); i = i - (c < edge(i)) + (c >= edge(i + 1)); lo, hi = edge(i), edge(i + 1); low = c - lo < hi - c; j = np.where(low, i - 1, i + 1); a, b = np.where(low, edge(i - 1), hi), np.where(low, lo, edge(i + 2))
    return i, j, .5 * (1 - np.clip(np.minimum(c - lo, hi - c) / CREASE, 0, 1)), (lo + hi) / 2, (a + b) / 2

def blocks(p, size=1.1, seed=1, snap=.65):
    L = layer(p); k = np.clip(np.searchsorted(EDGE, L, "right") - 1, 1, len(EDGE) - 3); low = L - EDGE[k] < EDGE[k + 1] - L; far = np.where(low, k - 1, k + 1); share = .5 * (1 - np.clip(np.minimum(np.abs(L - EDGE[k]), np.abs(EDGE[k + 1] - L)) / CREASE, 0, 1)); out, tone, soft = p.copy(), 0, 0
    for bed, w in ((k, 1 - share), (far, share)):
        group = bed // 2; mid = (EDGE[bed] + EDGE[bed + 1]) / 2; near = []
        for n, axis in enumerate((JA, JB)):
            s = size * (1.0 if n == 0 else 1.3); c = p @ axis + 5000 + s * 3 * _hash(group, np.int64(seed + n)); i, j, q, m0, m1 = _cells(c, s, group, seed, n); out += (w * snap * (m0 * (1 - q) + m1 * q - c))[:, None] * axis; near.append((i, j, q))
        (i0, j0, q0), (i1, j1, q1) = near; name = lambda a, b: _hash(a, b, bed, np.int64(seed)) * 2 - 1; tone = tone + w * ((name(i0, i1) * (1 - q0) + name(j0, i1) * q0) * (1 - q1) + (name(i0, j1) * (1 - q0) + name(j0, j1) * q0) * q1); soft = soft + w * SOFT[bed]; out[:, 1] += w * snap * (mid - L) / .98 * (np.abs(mid - L) < 2)
    return out, tone, soft

def rocky(p, seed=1, big=2.3, snap=.5, small=1.8):
    a, r, soft = blocks(p, big, seed, snap); zone = smooth(.1, .6, noise(p, 5.5, seed + 90)); b, _, _ = blocks(p, small, seed + 50, .2 * zone); return a + b - p, r, soft

def calm(ground):
    base = getattr(ground, "ground", ground)
    if not hasattr(base, "calm_"):
        k = np.exp(-.5 * (np.arange(-5, 6) / 1.9) ** 2); k /= k.sum(); h = np.pad(base.h, 5, mode="edge"); h = sum(w * h[:, i:i + h.shape[1] - 10] for i, w in enumerate(k)); base.calm_ = sum(w * h[i:i + h.shape[0] - 10] for i, w in enumerate(k))
    return lambda x, z: base.read(x, z, base.calm_, 2)

def rim(p, f, t=.55):
    if SKY is None: return f
    even = calm(SKY); g = SKY(p[:, 0], p[:, 2]) - p[:, 1]; m = (g > 0) & (g < 5 * t)
    if m.any(): x, z = p[m, 0], p[m, 2]; g[m] = np.minimum(g[m], .3 * g[m] + .7 * (even(x, z) - p[m, 1])) / np.sqrt(1 + ((even(x + .5, z) - even(x - .5, z)) ** 2 + (even(x, z + .5) - even(x, z - .5)) ** 2))
    return f - t * smooth(0, 1, (1.7 * t - g) / np.maximum(1.45 * t, 1e-3))

class Path:
    def __init__(self, points, gap=.12, curve=True):
        p = np.array(points, float); self.control = p
        if curve and len(p) > 2:
            q = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]]); rows = []
            for k in range(1, len(q) - 2):
                a, b, c, d = q[k - 1:k + 3]; t = [0]
                for u, v in ((a, b), (b, c), (c, d)): t.append(t[-1] + max(np.linalg.norm((v - u)[:3]), 1e-3) ** .5)
                n = max(2, int(np.linalg.norm((c - b)[:3]) / .06)); u = np.linspace(t[1], t[2], n, endpoint=False)[:, None]; m = lambda x, y, s, e: (x * (e - u) + y * (u - s)) / (e - s)
                A, B, C = m(a, b, t[0], t[1]), m(b, c, t[1], t[2]), m(c, d, t[2], t[3]); rows.append(m(m(A, B, t[0], t[2]), m(B, C, t[1], t[3]), t[1], t[2]))
            q = np.vstack(rows + [p[-1:]])
        else: q = p
        s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q[:, :3], axis=0), axis=1))]; g = np.linspace(0, s[-1], max(2, int(s[-1] / gap) + 1)); self.p = np.stack([np.interp(g, s, q[:, k]) for k in range(q.shape[1])], 1); self.s = g
        t = np.gradient(self.p[:, [0, 2]], g, axis=0); flat = np.maximum(np.hypot(*t.T), .05); self.t = t / flat[:, None]; self.slope = np.gradient(self.p[:, 1], g) / flat; self.flat = np.r_[0, np.cumsum(np.hypot(*np.diff(self.p[:, [0, 2]], axis=0).T))]
    def at(self, q, lift=.45):
        best = np.empty(len(q), int); m = self.p[:, :3] + [0, 0, 0]; w = np.array([1, lift, 1])
        for a in range(0, len(q), 4000):
            b = q[a:a + 4000]; lo, hi = b.min(0) - 6, b.max(0) + 6; pick = np.flatnonzero(((m > lo) & (m < hi)).all(1)); A = b * w; near = np.full(len(b), 1e9)
            if len(pick): B = m[pick] * w; D = (A * A).sum(1)[:, None] - 2 * A @ B.T + (B * B).sum(1)[None]; k = np.argmin(D, axis=1); near = D[np.arange(len(b)), k]; best[a:a + 4000] = pick[k]
            wide = np.flatnonzero(near > (6 * lift) ** 2 - 1e-6)
            if len(wide): A = A[wide]; B = m * w; best[a + wide] = np.argmin((A * A).sum(1)[:, None] - 2 * A @ B.T + (B * B).sum(1)[None], axis=1)
        d = q[:, [0, 2]] - self.p[best][:, [0, 2]]; t = self.t[best]; along = (d * t).sum(1); off = d[:, 0] * t[:, 1] - d[:, 1] * t[:, 0]
        return best, along, off, q[:, 1] - self.p[best, 1] - self.slope[best] * np.clip(along, -.8, .8)

def gather(f, lo, hi, h, slack=1.3, span=8):
    lo = np.floor(np.array(lo) / (h * span)).astype(int); hi = np.ceil(np.array(hi) / (h * span)).astype(int); g = np.stack(np.meshgrid(*[np.arange(a, b) for a, b in zip(lo, hi)], indexing="ij"), -1).reshape(-1, 3)
    c = (g + .5) * h * span; keep = np.zeros(len(g), bool); r = span * h * .87 + slack
    for a in range(0, len(c), 40000): keep[a:a + 40000] = np.abs(f(c[a:a + 40000])) < r
    return g[keep] * span

def _table():
    corners = np.array([[(c >> k) & 1 for k in range(3)] for c in range(8)]); tets = []
    for a, b in ((0, 1), (0, 2), (1, 0), (1, 2), (2, 0), (2, 1)): tets.append((0, 1 << a, (1 << a) | (1 << b), 7))
    rows = {}
    for n, t in enumerate(tets):
        for mask in range(1, 15):
            inn, out = [v for k, v in enumerate(t) if mask >> k & 1], [v for k, v in enumerate(t) if not mask >> k & 1]
            if len(inn) == 1: tri = [[(inn[0], o) for o in out]]
            elif len(out) == 1: tri = [[(i, out[0]) for i in inn]]
            else: a, b, c, d = (inn[0], out[0]), (inn[0], out[1]), (inn[1], out[1]), (inn[1], out[0]); tri = [[a, b, c], [a, c, d]]
            toward = corners[out].mean(0) - corners[inn].mean(0); good = []
            for q in tri: m = [(corners[a] + corners[b]) / 2 for a, b in q]; good.append(q if np.cross(m[1] - m[0], m[2] - m[0]) @ toward > 0 else q[::-1])
            rows[n, mask] = good
    return tets, rows
TETS, ROWS = _table()

def shape(f, lo, hi, h=.2, slack=1.3, tolerance=.035, span=8, chunk=48, least=.5):
    global CREASE; CREASE = 1.15 * h
    base = gather(f, lo, hi, h, slack, span); n = span + 1; g = np.stack(np.meshgrid(*[np.arange(n)] * 3, indexing="ij"), -1).reshape(-1, 3); idx = np.arange(n ** 3).reshape(n, n, n); cell = idx[:-1, :-1, :-1].ravel(); corner = np.array([[(c >> k) & 1 for k in range(3)] for c in range(8)]); step = corner @ np.array([n * n, n, 1]); big = np.array([1 << 40, 1 << 20, 1], np.int64); shift = 1 << 18
    keys, spots, vals, seen, todo = [], [], [], set(map(tuple, base)), base; done = []
    faces = [(axis, end, np.take(idx, end * span, axis=axis).ravel()) for axis in range(3) for end in (0, 1)]
    for _ in range(60):
        fresh = []
        for a in range(0, len(todo), chunk):
            b = todo[a:a + chunk]; v = f((b[:, None] + g[None]).reshape(-1, 3) * h); fresh.append(np.where(np.abs(v) < 1e-6, 1e-6, v).reshape(len(b), -1))
        if not fresh: break
        v = np.concatenate(fresh); done.append(todo); vals.append(v); more = set()
        for axis, end, nodes in faces:
            q = v[:, nodes] < 0; cross = q.any(1) & ~q.all(1); d = np.zeros(3, int); d[axis] = span if end else -span; more |= {t for t in map(tuple, todo[cross] + d) if t not in seen}
        seen |= more; todo = np.array(sorted(more), int).reshape(-1, 3)
    base, vals = np.concatenate(done), np.concatenate(vals)
    for a in range(0, len(base), chunk):
        b = base[a:a + chunk]; q = (b[:, None] + g[None]).reshape(-1, 3); v = vals[a:a + chunk].ravel(); ident = (q + shift) @ big; node = (np.arange(len(b))[:, None] * n ** 3 + cell[None]).ravel(); s = v < 0; count = sum(s[node + step[c]].astype(int) for c in range(8)); node = node[(count > 0) & (count < 8)]
        for k, t in enumerate(TETS):
            mask = sum(s[node + step[c]].astype(int) << i for i, c in enumerate(t))
            for m in range(1, 15):
                at = node[mask == m]
                if not len(at): continue
                for tri in ROWS[k, m]:
                    three = []
                    for i, o in tri:
                        A, B = at + step[i], at + step[o]; r = np.clip(v[A] / (v[A] - v[B]), .06, .94)[:, None]; pos = (q[A] * (1 - r) + q[B] * r) * h; first, second = ident[A], ident[B]; lowf = first < second; three.append((np.where(lowf, first, second), np.where(lowf, second, first), pos))
                    keys.append(np.stack([np.stack([x[0], x[1]], -1) for x in three], 1)); spots.append(np.stack([x[2] for x in three], 1))
    if not keys: return Manifold()
    key, pos = np.concatenate(keys).reshape(-1, 2), np.concatenate(spots).reshape(-1, 3); order = np.lexsort((key[:, 1], key[:, 0])); k = key[order]; new = np.r_[True, (k[1:] != k[:-1]).any(1)]; name = np.empty(len(k), np.int64); name[order] = np.cumsum(new) - 1; points = pos[order][new]; tri = name.reshape(-1, 3); tri = tri[(tri[:, 0] != tri[:, 1]) & (tri[:, 1] != tri[:, 2]) & (tri[:, 0] != tri[:, 2])]
    m = Manifold(Mesh64(points, tri.astype(np.uint64)))
    if m.volume() < 0: m = Manifold(Mesh64(points, tri[:, ::-1].astype(np.uint64).copy()))
    m = m.simplify(tolerance) if tolerance else m; parts = [q for q in m.decompose() if q.volume() > least]; return m if len(parts) == 1 and parts[0].num_tri() == m.num_tri() else Manifold.batch_boolean(parts, OpType.Add) if parts else m

def meet(*d): return np.maximum.reduce(d)
def join(*d): return np.minimum.reduce(d)
def soft_join(a, b, k): h = np.clip(.5 + .5 * (b - a) / k, 0, 1); return b * (1 - h) + a * h - k * h * (1 - h)
def smooth(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def spot(q, c, r, turn=0.0):
    d = q - np.array(c, float); s, k = math.sin(turn), math.cos(turn); u, v = d[:, 0] * k + d[:, 2] * s, d[:, 2] * k - d[:, 0] * s; r = np.array(r, float); w = np.sqrt((u / r[0]) ** 2 + (d[:, 1] / r[1]) ** 2 + (v / r[2]) ** 2); g = np.sqrt((u / r[0] ** 2) ** 2 + (d[:, 1] / r[1] ** 2) ** 2 + (v / r[2] ** 2) ** 2); return w * (w - 1) / np.maximum(g, 1e-6)

def stone(rng, at, size, turn=None, chip=.25, sink=0.0, lean=.13):
    size = np.array(size if np.ndim(size) else (size, size * rng.uniform(.5, .85), size * rng.uniform(.65, 1.0)), float) / 2; turn = rng.uniform(0, 6.283) if turn is None else turn
    corners = np.array([[x, y, z] for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)], float) * (1 + rng.uniform(-.16, .1, (8, 3))); cuts = []
    for c in corners:
        for k in range(3): e = c.copy(); e[k] *= 1 - 2 * chip * rng.uniform(.35, 1.0); cuts.append(e)
    p = np.array(cuts) * size; tilt = rng.normal(0, lean, 2); cx, sx, cz, sz = math.cos(tilt[0]), math.sin(tilt[0]), math.cos(tilt[1]), math.sin(tilt[1]); p = p @ np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]).T @ np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]).T; c, s = math.cos(turn), math.sin(turn); p = np.c_[p[:, 0] * c + p[:, 2] * s, p[:, 1], p[:, 2] * c - p[:, 0] * s]; low = p[:, 1].min()
    return Manifold.hull_points((p + np.array([at[0], at[1] - low - sink, at[2]])).astype(np.float64))

def boulder(rng, at, size, turn=None, sink=0.0, lean=.07, fine=None):
    size = np.array(size if np.ndim(size) else (size, size * rng.uniform(.5, .8), size * rng.uniform(.65, .95)), float); r = size / 2; turn = rng.uniform(0, 6.283) if turn is None else turn; seed = int(rng.integers(1000, 9000)); planes = []
    for _ in range(6): n = rng.normal(0, 1, 3); n /= np.linalg.norm(n); planes.append((n, float(np.sum((np.abs(n) * r) ** 1.6) ** (1 / 1.6)) * rng.uniform(.8, .97)))
    beds = np.sort(rng.uniform(-.75, .75, max(1, int(size[1] / .5)))) * r[1]; depth = rng.uniform(.03, .11, len(beds)) * min(1.4, float(r.min())); pans = [(rng.uniform(-.6, .6) * r[0], rng.uniform(-.6, .6) * r[2], rng.uniform(.12, .3) * min(1.2, r[2])) for _ in range(3)]
    def f(p):
        k = noise(p + 11, size.max() * .55, seed) * .1 * r.min(); u = ((np.abs(p) / r) ** 5).sum(1) ** .2; d = (u - 1) * r.min() + k + .035 * noise(p + 11, .5, seed + 1) + .09 * r.min() * noise(p + 11, 1.3, seed + 2)
        for n, c in planes: d = np.maximum(d, p @ n - c + .03 * noise(p + 11, .7, seed + 3))
        for y, e in zip(beds, depth): d = d + e * np.exp(-((p[:, 1] - y - .06 * p[:, 0] / r[0]) / .07) ** 2)
        for a, b, w in pans: d = d + .4 * w * np.exp(-((p[:, 0] - a) ** 2 + (p[:, 2] - b) ** 2) / w ** 2) * (p[:, 1] > 0)
        return d
    m = shape(f, -r - .3, r + .3, float(size.max()) / (fine or float(np.clip(size.max() / .2, 9, 24))), .5, .03, least=.01); tilt = rng.normal(0, lean, 2); m = m.rotate((math.degrees(tilt[0]), 0, math.degrees(tilt[1]))).rotate((0, math.degrees(turn), 0)); low = m.bounding_box()[1]
    return m.translate((float(at[0]), float(at[1] - low - sink), float(at[2])))

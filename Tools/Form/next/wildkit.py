import math
import numpy as np
import hollow as H
import river as R

class Passage:
    def __init__(self, points, style="cave", seed=1, curve=True, rough=1.0, clear=.92):
        self.path = H.Path([(x, y, z, b, t) for x, z, y, b, t in points], .12, curve); self.style, self.seed, self.rough, self.clear = style, seed, rough, clear; m = 2.2 + self.path.p[:, 3].max(); self.lo = self.path.p[:, :3].min(0) - [m, 1.2, m]; self.hi = self.path.p[:, :3].max(0) + [m, 1.0 + self.path.p[:, 4].max(), m]
    def __call__(self, p):
        path, w, h = self.path, *self.path.p[(i := (hit := self.path.at(p))[0]), 3:5].T; out = self.body(p, hit)
        if not self.clear: return out
        _, along, off, v = hit; w = w * self.clear / 2; h = h * .97; e = np.maximum(np.abs(off) / w, 1e-3); u = np.maximum(np.where(v < .5 * h, .5 * h - v, (v - .5 * h)) / (.5 * h), 1e-3); core = ((e ** 8 + u ** 8) ** .125 - 1) * np.minimum(w, .5 * h) + .02 * H.noise(p, .5, self.seed + 9); return np.minimum(out, np.maximum(core, self.stop(i, along)))
    def stop(self, i, along): return np.where((i < 2) | (i > len(self.path.p) - 3), np.abs(along) - .25, -9.0)
    def body(self, p, hit):
        path, style = self.path, self.style
        if style == "cut": q, r, soft = H.blocks(p, 1.0, self.seed, .16)
        else: q, r, soft = H.rocky(p, self.seed, 1.7 if style == "cave" else 2.3, .42)
        i, along, off0, v0 = hit; w, h = path.p[i, 3] / 2, path.p[i, 4]; d = q - p; t = path.t[i]; off = off0 + d[:, 0] * t[:, 1] - d[:, 2] * t[:, 0]; v = v0 + d[:, 1]; end = self.stop(i, along); s = path.s[i]; n1, n2 = H.noise(p, 1.1, self.seed + 3), H.noise(p, .42, self.seed + 4); E = np.abs(off)
        if style == "cut":
            day = np.floor(s / .62); jog = (H._hash(day.astype(int), np.int64(self.seed)) - .5) * .13; u = E / (w + jog); body = ((u ** 4 + (np.abs(v - h * .47) / (h * .53)) ** 4) ** .25 - 1) * w; return H.meet(H.rim(p, body - .05 * r - .05 * n2, .4), -.03 * n1 - v0, end)
        if style == "slot":
            sway = .42 * np.sin(s * .42 + v * .5) * H.smooth(.5, 3, v); W = w * (1 + .22 * H.noise(p, 3.1, self.seed + 5)) + .45 * soft * H.smooth(1.2, 3, v) + np.maximum(v - .6 * h, 0) * .32 + .12 * n1 + .04 * n2 - .1; return H.meet(H.rim(p, np.maximum(np.abs(off - sway) - np.maximum(W, w * .8 * (v < 2.3)), v - h), .7), .1 * n1 * self.rough + .05 * n2 - v0, end)
        if style == "stairslot":
            rise = 3.3; y = p[:, 1]; floor = path.p[i, 1]; led = np.floor((floor + .5 * n1) / rise) * rise; W = w + .35 * soft + np.maximum(v - .5 * h, 0) * .5 + .2 * n1; return H.meet(H.rim(p, np.maximum(E - W, v - h), .7), led - y, end)
        key = np.where(v < .42 * h, 1 - .28 * H.smooth(.42 * h, 0, v), 1); W = w * key * (1 + .2 * H.noise(p, 2.3, self.seed + 5)) + .32 * soft * w; Hh = h * (1 + .16 * H.noise(p, 2.9, self.seed + 6)); body = ((E / W) ** 2.5 + (np.abs(v - Hh * .48) / (Hh * .56)) ** 2.5) ** .4; body = (body - 1) * np.minimum(W, Hh * .56); rubble = (.10 * np.maximum(n1, -.3) + .05 * n2) * self.rough
        return H.meet(H.rim(p, body - .07 * n1 - .035 * n2, .45), rubble - v0, end)

class Room:
    def __init__(self, at, radii, turn, floor, roof=None, seed=1, pile=None):
        self.at, self.r, self.turn, self.floor, self.seed, self.pile = np.array(at, float), np.array(radii, float), turn, floor, seed, pile; m = max(radii[0], radii[2]) + 2; self.lo, self.hi = self.at - [m, radii[1] + 1, m], self.at + [m, radii[1] + 1.6, m]; self.roof = roof; self.lid = H.layer(np.array([[at[0], roof, at[2]]]))[0] if roof else None
    def __call__(self, p):
        q, r, soft = H.rocky(p, self.seed, 2.1, .5); n1 = H.noise(p, 1.3, self.seed + 1); d = H.rim(p, H.spot(q, self.at, self.r, self.turn) - .55 * soft * self.r[2] / 5 - .12 * n1); floor = self.floor + .14 * n1 + .06 * H.noise(p, .5, self.seed + 2)
        if self.pile is not None: x, z, rad, up = self.pile; floor = floor + up * np.clip(1 - np.hypot(p[:, 0] - x, p[:, 2] - z) / rad, 0, 1) * (1 + .25 * n1)
        out = np.maximum(d, floor - p[:, 1]); return np.maximum(out, (H.layer(q) - self.lid + .12 * r) / 1.02) if self.lid is not None else out

class Scar:
    def __init__(self, at, t, into, size, seed): self.at, self.t, self.into, self.size, self.seed = np.array(at, float), np.array(t, float), np.array(into, float), size, seed; m = max(size) + 3; self.lo, self.hi = self.at - [m, 1, m], self.at + [m, size[1] + 3, m]
    def __call__(self, p):
        q, r, soft = H.blocks(p, 1.5, self.seed, .85); d = q - self.at; u, a, v = d[:, 0] * self.t[0] + d[:, 2] * self.t[1], d[:, 0] * self.into[0] + d[:, 2] * self.into[1], d[:, 1]; W, high, deep = self.size; n = H.noise(p, 1.4, self.seed + 1); return H.meet(H.rim(p, H.meet(np.abs(u + .25 * v - .3) - W * (1 - .1 * v) - .35 * r, a - deep + .28 * v - .3 * r - .1 * n, -a - 4.5, v - high - .5 * r), .5), .12 * n - .35 * a * (a > 0) - v)

class Shaft:
    def __init__(self, at, low, high, r, seed=1, bell=0.0): self.at, self.y, self.r, self.seed, self.bell = at, (low, high), r, seed, bell; m = max(r) + 2 + bell; self.lo, self.hi = np.array([at[0] - m, low - 1, at[1] - m]), np.array([at[0] + m, high + 1, at[1] + m])
    def __call__(self, p):
        q, r, soft = H.rocky(p, self.seed, 2.6, .5); u, v = q[:, 0] - self.at[0], q[:, 2] - self.at[1]; grow = 1 + self.bell / self.r[0] * H.smooth(self.y[0] + .6 * (self.y[1] - self.y[0]), self.y[0] + 2, p[:, 1]); a = np.arctan2(v, u); f = np.sqrt((u / (self.r[0] * grow)) ** 2 + (v / (self.r[1] * grow)) ** 2); return H.meet((f - 1) * min(self.r) - .55 * soft * min(1, min(self.r)) - .35 * H.noise(p, 2.4, self.seed + 1) * min(self.r) / 4, self.y[0] - p[:, 1], p[:, 1] - self.y[1])

def one(fields, h=.2, tolerance=.035):
    lo, hi = np.min([f.lo for f in fields], 0), np.max([f.hi for f in fields], 0)
    def g(p):
        out = np.full(len(p), 9.0)
        for f in fields:
            m = ((p > f.lo - 2) & (p < f.hi + 2)).all(1)
            if m.any(): out[m] = np.minimum(out[m], f(p[m]))
        return out
    return H.shape(g, lo, hi, h, 1.1, tolerance)

class Raised:
    def __init__(self, ground, boxes): self.ground, self.boxes, self.smooth = ground, boxes, ground.smooth
    def __call__(self, x, z):
        y = np.array(self.ground(x, z), float)
        for x0, x1, z0, z1, top in self.boxes: y = np.where((x > x0) & (x < x1) & (z > z0) & (z < z1), np.maximum(y, top), y)
        return y

def hollow(w, name, fields, h, scope="land", kind=None, extra=(), tol=.07, more=(), sky=None):
    H.SKY = sky or w.ground; m = one(fields, h, tol)
    if len(more): m = H.Manifold.batch_boolean([m, *more], H.OpType.Add)
    if len(extra): m = m - H.Manifold.batch_boolean(list(extra), H.OpType.Add)
    w.cut(m, kind or dict(side="cliff", top="broken", bottom="cliff"), "place/" + name, scope); print(f"   {name}: {m.num_tri()} triangles, {len(m.decompose())} piece"); return m

def treads(path, a, b, rng, tread=(.27, .34), sink=.6, rise=(.17, .21), wild=0.0):
    s = np.arange(0, path.s[-1], .02); p = np.stack([np.interp(s, path.s, path.p[:, k]) for k in range(5)], 1); flat = np.interp(s, path.s, path.flat); out = []; i = int(np.searchsorted(s, a)); end = min(int(np.searchsorted(s, b)), len(p) - 1); high = p[i, 1]
    while i < end:
        j = i; goal = rng.uniform(*rise)
        while j < end and abs(p[j, 1] - p[i, 1]) < goal and flat[j] - flat[i] < .6: j += 1
        x0, x1 = p[i, [0, 2]], p[j, [0, 2]]; d = x1 - x0; L = np.hypot(*d)
        if L < .05: i = j + 1; continue
        d = d / L; n = np.array([d[1], -d[0]]); half = p[i, 3] / 2 + .5; y = max(p[i, 1], p[j, 1]) + rng.uniform(-.008, .008); back = .12; c = [x0 - d * .02 + n * half, x1 + d * back + n * half, x1 + d * back - n * half, x0 - d * .02 - n * half] if p[j, 1] > p[i, 1] else [x0 - d * back + n * half, x1 + d * .02 + n * half, x1 + d * .02 - n * half, x0 - d * back - n * half]; tip = rng.uniform(-.01, .01, 4)
        if wild:
            x2, back = x1 if p[j, 1] > p[i, 1] else x0, d if p[j, 1] > p[i, 1] else -d; x1a = x0 if p[j, 1] > p[i, 1] else x1; split = np.sort(rng.uniform(-.55, .55, rng.integers(1, 3))) * half; edges = [-half, *split, half]
            for a0, a1 in zip(edges, edges[1:]): e0, e1 = rng.uniform(-.09, .13, 2) * wild; up = y - rng.uniform(0, .13) * wild; c = [x1a + back * e0 + n * (a0 - .03), x1a + back * e1 + n * (a1 + .03), x2 + back * (.2 + wild * .1) + n * (a1 + .03), x2 + back * (.2 + wild * .1) + n * (a0 - .03)]; tip = rng.uniform(-.045, .045, 4) * wild; out.append(H.Manifold.hull_points(np.array([(q[0], up + t, q[1]) for q, t in zip(c, tip)] + [(q[0], up - sink, q[1]) for q in c])))
        else: out.append(H.Manifold.hull_points(np.array([(q[0], y + t, q[1]) for q, t in zip(c, tip)] + [(q[0], y - sink, q[1]) for q in c])))
        i = max(j, i + 1)
    return out

def frame(w, path, s, name, tall=None, broad=None):
    i = int(np.searchsorted(path.s, s)); x, y, z, wd, ht = path.p[i]; t = path.t[i]; n = np.array([t[1], -t[0]]); half, top = (broad or wd) / 2 - .02, (tall or ht) - .06; post = .13
    def beam(a, b, c0, c1, lo, hi): return H.Manifold.hull_points(np.array([(x + n[0] * u + t[0] * v, yy, z + n[1] * u + t[1] * v) for u in (a, b) for v in (c0, c1) for yy in (lo, hi)]))
    for side in (-1, 1): w.add(beam(side * half - .09, side * half + .09, -post / 2, post / 2, y - .25, y + top), "timber", "place/" + name)
    w.add(beam(-half - .22, half + .22, -post / 2 - .01, post / 2 + .01, y + top - .16, y + top), "timber", "place/" + name)

def walk(w, name, path, dry=None): p = path.p[::8]; w.way(name, [(*q[:3], .92 * q[3], .92 * q[4]) for q in np.vstack([p, path.p[-1:]])])

def crack(w, name, line, wide, deep, seed=0):
    g = w.rng("crack " + name + str(seed)); a, b = np.array(line[0], float), np.array(line[1], float); L = np.hypot(*(b - a)); d = (b - a) / L; n = np.array([d[1], -d[0]]); k = max(4, int(L / 1.1)); t = np.linspace(0, L, k + 1); jog = np.cumsum(g.normal(0, .12, k + 1)); jog -= np.linspace(jog[0], jog[-1], k + 1); span = np.sin(np.clip((t / L), .06, .94) * np.pi) ** .5; ground = max(w.ground(*(a + d * q)) for q in t); rings = []
    for level, share in ((-deep, .16), (-deep * .55, .5), (-.3, .95), (2.2, 1.15)):
        half = np.maximum(wide / 2 * share * span * (1 + g.uniform(-.12, .12, k + 1)), .05); left = [a + d * q + n * (j + e) for q, j, e in zip(t, jog, half)]; right = [a + d * q + n * (j - e) for q, j, e in zip(t, jog, half)]; low = np.array([w.ground(*(a + d * q)) for q in t]); y = np.where(level < 0, low + level * (.45 + .55 * span), ground + level); rings.append([(q[0], yy, q[1]) for q, yy in zip(left, y)] + [(q[0], yy, q[1]) for q, yy in zip(right[::-1], y[::-1])])
    from world import loft
    w.cut(loft(rings), dict(side="cliff", top="broken", bottom="cliff"), "place/" + name, "land"); m = a + d * L / 2; w.place("crevice", name, (m[0], w.ground(*m) - deep, m[1]), d, (wide, deep))

def resting(w, *fields):
    at = floor_of(lambda p: np.minimum.reduce([f(p) for f in fields]))
    def base(x, z, y): q = at(x, z, y); return float(w.ground(x, z)) if q is None else q
    return base

def floor_of(field, low=2.2):
    def at(x, z, y):
        t = np.arange(y + .9, y - low, -.05); free = field(np.stack([np.full(len(t), x), t, np.full(len(t), z)], 1)) < 0; k = int(np.argmax(free)); return None if not free.any() or free[k:].all() else float(t[k + int(np.argmin(free[k:]))])
    return at

def heap(w, name, at, count, spread, size, g, base=None, slab=False, kind="boulders"):
    base = base or (lambda x, z, y: float(w.ground(x, z)))
    for _ in range(count):
        a, r = g.uniform(0, 6.283), spread * g.uniform(0, 1) ** .6; s = size * float(np.clip(g.lognormal(0, .4), .45, 2.1)); dims = (s * 1.25, float(np.clip(s * g.uniform(.24, .4), .1, .5)), s * g.uniform(.65, .95)) if slab else (s, s * g.uniform(.5, .85), s * g.uniform(.65, 1.0)); x, z = at[0] + r * math.cos(a), at[2] + r * math.sin(a); low = [base(x + u * .3 * dims[0], z + v * .3 * dims[0], at[1]) for u, v in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1))]; low = [q for q in low if q is not None]
        if len(low) < 3: continue
        w.add(H.stone(g, (x, float(np.mean(sorted(low)[:3])) - .02, z), dims, None, .14 if slab else .25, dims[1] * .28, .3 if slab else .13), kind, "place/" + name)

def gate_y(w, x, z, d=0.0): return w.ground(x, z) + d

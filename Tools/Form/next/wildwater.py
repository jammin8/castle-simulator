import math
import numpy as np
import hollow as H
import river as R
from wildkit import *
from wildfall import *

class Reach:
    def __init__(self, name, a, b, extras=(), ends=(True, True)):
        st = self.st = R.stream(name); self.ends = ends; self.held = st.solid if hasattr(st, "solid") else np.zeros(len(st.s)); self.i0, self.i1 = max(int(a / .25) - 2 * (not ends[0]), 0), min(int(b / .25) + 2 * (not ends[1]), len(st.s) - 1); self.s0, self.s1 = st.s[self.i0], st.s[self.i1]; self.c = np.c_[st.x, st.z][self.i0:self.i1 + 1]; self.extras = extras; self.seed = 11 + sum(map(ord, name)); s = st.level[self.i0:self.i1 + 1]; w = 11.0; parts = np.split(st.level, np.flatnonzero(np.diff(st.level) < -1.5) + 1); blur = lambda q, n: np.convolve(np.pad(q, n // 2 - 1, mode="edge"), np.hanning(n)[1:-1] / ((n - 1) / 2), "valid"); least = lambda q: np.min([np.pad(q, 2, mode="edge")[k:k + len(q)] for k in range(5)], 0); self.mild, self.low = np.concatenate([blur(q, 17) for q in parts]), np.concatenate([blur(least(q), 7) for q in parts])
        self.lo = [self.c[:, 0].min() - w, s.min() - 3.4, self.c[:, 1].min() - w]; self.hi = [self.c[:, 0].max() + w, s.max() + 9, self.c[:, 1].max() + w]
    def near(self, p):
        out, mean = np.empty(len(p), int), np.empty(len(p)); q = p[:, [0, 2]]
        for a in range(0, len(q), 6000):
            b = q[a:a + 6000]; lo, hi = b.min(0) - 12, b.max(0) + 12; pick = np.flatnonzero(((self.c > lo) & (self.c < hi)).all(1)); pick = pick if len(pick) else np.arange(0, len(self.c), 5); c = self.c[pick]; D = (b * b).sum(1)[:, None] - 2 * b @ c.T + (c * c).sum(1)[None]; k = np.argmin(D, axis=1); out[a:a + 6000] = pick[k]; g = np.exp(-(D - D[np.arange(len(b)), k][:, None]) / .9); mean[a:a + 6000] = (g @ pick) / g.sum(1)
        return out + self.i0, mean + self.i0
    def __call__(self, p):
        st = self.st; i, blur = self.near(p); dx, dz = p[:, 0] - st.x[i], p[:, 2] - st.z[i]; along = dx * st.tx[i] + dz * st.tz[i]; off0 = dx * st.lx[i] + dz * st.lz[i]; pos = np.clip(i + np.clip(along, -.25, .25) / .25, 0, len(st.s) - 1.001); k = pos.astype(int); part = pos - k; run = lambda a: a[k] * (1 - part) + a[k + 1] * part; deep = p[:, 1] - np.minimum(run(self.low), run(st.level)); depth = run(st.depth); blur = np.clip(blur, 0, len(st.s) - 1.001); k = blur.astype(int); part = blur - k; v0 = p[:, 1] - run(self.mild); w = run(st.w)
        hard = np.clip((run(st.rock) - .45) / .55, 0, 1); slot = run(st.slot); soft_bank = np.clip(run(st.gravel), 0, 1); mid = np.clip(1 - hard - soft_bank, 0, 1); q, r, soft = H.rocky(p, self.seed, 2.6, .5 - .22 * slot); m = hard * H.smooth(1.0 + 1.2 * slot, 3.0 + 1.0 * slot, v0); d = (q - p) * m[:, None]; off = off0 + d[:, 0] * run(st.lx) + d[:, 2] * run(st.lz); v = v0 + d[:, 1]
        s = .25 * blur; off = off - .5 * slot * w * np.sin(s * .33 + .5 * v) * H.smooth(.6, 3, v); side = np.sign(off) + (off == 0); tip = run(st.lean); inner, outer = np.clip(side * tip, 0, 1), np.clip(-side * tip, 0, 1); E = np.abs(off); n1, n2 = H.noise(p, 1.6, self.seed + 1), H.noise(p, .55, self.seed + 2); up = np.maximum(v, 0)
        rock = 1.04 * w + (.25 + .6 * outer) * slot * np.exp(-((v - .15) / .55) ** 2) - .22 * slot * np.exp(-((v - 1.5) / .6) ** 2) + .4 * slot * np.exp(-((v - 2.9 - .5 * n1) / .5) ** 2) + np.maximum(v - 3.4, 0) * .5 + .12 * n1 + .03 * n2 + slot * (.42 * H.noise(p * [1, .6, 1], 4.4, self.seed + 5) - .3 * np.exp(-((v - 4.1) / .8) ** 2) + .24 * (np.abs(np.sin(s * 2.1 + 1.7 * H.noise(p * [1, .25, 1], 2.6, self.seed + 6) + side)) - .6) * H.smooth(.5, 1.4, v) * H.smooth(-.25, .25, H.noise(p * [1, .5, 1], 5.5, self.seed + 7))) + .55 * soft * H.smooth(1.2, 3, v) + (1 - slot) * up * .55; top = 5.2 + 1.9 * slot; arch = np.sqrt(np.clip(1 - np.clip((v - top + 2.6) / 2.6, 0, 1) ** 2, 0, 1)); rock = rock * arch
        bank = st.bank[i]; cut = w + .1 * up + .3 * outer * np.exp(-((v - .06) / .2) ** 2) - .1 * outer * np.exp(-((v - bank + .06) / .1) ** 2) + np.maximum(v - bank, 0) * 1.6 + .1 * n1 + .04 * n2; bar = .5 * w + up * .8; tight = H.smooth(.85, .5, w); take = np.maximum(H.smooth(.05, .24, outer), tight); meadow = bar * (1 - take) + cut * take; boulder = .5 * w + up * .5
        W = rock * hard + meadow * soft_bank + boulder * mid; tip = np.minimum((s - self.s0) / 2.6 if self.ends[0] else 1.0, (self.s1 - s) / 2.6 if self.ends[1] else 1.0); tip = H.smooth(0, 1, tip) * np.ones(len(p)); W = W * tip + .5 * w * (1 - tip); u = np.clip(off / w, -1, 1); peak = -.55 * st.lean[i]; e = np.where((u - peak) * -st.lean[i] > 0, 3.4, 1.35); t = np.where(u > peak, (u - peak) / (1 - peak), (peak - u) / (1 + peak)); D = depth * (1 - np.clip(t, 0, 1) ** e); floor = -D - .13 * (1 - np.abs(u) ** 6) + .3 * (1 - tip) + .4 * (soft_bank * (1 - take * H.smooth(0, .55, np.abs(u))) + mid) + (.045 + .07 * hard + .05 * mid) * n1 * np.minimum(D / .3, 1) + .03 * n2 + .06 * hard * r * np.minimum(D / .4, 1)
        out = H.meet(H.rim(p, np.maximum(E - W, v - (top * hard + (bank + 1.4) * soft_bank + 2.2 * mid)), .7 * (1 - .8 * run(self.held)) * np.maximum(1 - 2 * soft_bank, 0)), floor - deep, np.abs(along) - .4)
        for f in st.falls: at = st.s[i] + along; m2 = (st.s[i] > f["lip"]) & (st.s[i] < f["lip"] + 4); out = np.where(m2, np.maximum(out, f["lip"] + 1.0 + .2 * n1 - at), out)
        for x in self.extras: out = np.minimum(out, x(p))
        self.last = off0, run, tip, along, st.level[i], k, part; return out
    def solid(self, h, tolerance=.035): return H.shape(self, self.lo, self.hi, h, 1.5, tolerance)

SMALL = [("rill", (-56.6, 8.0), (-50.4, 99.4), .2, "rill"), ("beck", (-94.3, 54.9), (-9.5, 129.5), .27, "alders"), ("beck", (10.4, 137.0), (24.4, 140.0), .3, "bridge foot")]
REACHES = [(n, float(R.stream(n).s[R.stream(n).nearest(*a)]), float(R.stream(n).s[R.stream(n).nearest(*b)]), h, t) for n, a, b, h, t in R.SOLID + SMALL]
FREE = {t: (not any(n == m and abs(q - a) < 1 for m, _, q, _, _ in REACHES), not any(n == m and abs(q - b) < 1 for m, q, _, _, _ in REACHES)) for n, a, b, _, t in REACHES}
FREE["rill"] = (FREE["rill"][0], False)
SIZE = dict(gorge=(.32, .16), bar=(.32, .13), rill=(.24, .1), alders=(.32, .13), meadow=(.36, .15), camp=(.4, .16), cleave=(.32, .17), pinch=(.38, .18), westfall=(.42, .2), lantern=(.42, .2), burnfall=(.48, .22), thread=(.5, .22), upper=(.22, .1)); SIZE["bridge foot"] = (.34, .14)
SIZE = dict(gorge=(.32, .16), bar=(.32, .13), rill=(.24, .1), alders=(.32, .13), meadow=(.36, .15), camp=(.4, .16), cleave=(.32, .17), pinch=(.38, .18), westfall=(.42, .2), lantern=(.42, .2), burnfall=(.48, .22), thread=(.5, .22), upper=(.22, .1)); SIZE["bridge foot"] = (.34, .14)

class Collar:
    def __init__(self, reach, ground):
        r, st = reach, reach.st; self.ground = ground; self.r, self.lo, self.hi = r, r.lo, r.hi + [0, 3, 0]; self.q = st.w + 1.5; soft = lambda a: np.convolve(np.pad(a, 5, mode="edge"), np.hanning(13)[1:-1] / 6, "valid"); self.a, self.b = [soft(np.array(ground(st.x + e * self.q * st.lx, st.z + e * self.q * st.lz), float)) for e in (-1, 1)]
    def __call__(self, p):
        void = self.r(p); off, run, tip, along, S, _, _ = self.r.last; E = np.abs(off); w = run(self.r.st.w); q = run(self.q); t = np.clip(.5 + .5 * off / q, 0, 1); top = run(self.a) * (1 - t) + run(self.b) * t + .16 * H.noise(p, 1.9, self.r.seed + 21); b = H.smooth(w + .7, w + 1.9, E); top = top * (1 - b) + b * (H.calm(self.ground)(p[:, 0], p[:, 2]) - .35); st = self.r.st; gate = run(self.r.held)
        return H.meet(.75 * (p[:, 1] - top), np.maximum(E - w - 2.1, .72 * w - E), S - .6 - p[:, 1], (.5 - gate) * 4, (1 - tip) * 4 - .4, np.abs(along) - .3, .07 - void)

def tube(rings):
    from manifold3d import triangulate
    m, n = rings.shape[:2]; p = rings.reshape(-1, 3); k = np.arange(m - 1)[:, None] * n; i = np.arange(n)[None]; a, b, c, d = (k + i).ravel(), (k + (i + 1) % n).ravel(), (k + n + (i + 1) % n).ravel(), (k + n + i).ravel(); short = ((p[a] - p[c]) ** 2).sum(1) <= ((p[b] - p[d]) ** 2).sum(1)
    f = [np.where(short[:, None], np.c_[a, b, c], np.c_[a, b, d]), np.where(short[:, None], np.c_[a, c, d], np.c_[b, c, d])]
    def cap(q): e = q[-1] - q[0] if np.hypot(*(q[-1] - q[0])[[0, 2]]) > .2 else q[n // 2] - q[0]; h = e[[0, 2]] / np.hypot(*e[[0, 2]]); return np.c_[(q[:, [0, 2]] - q[0, [0, 2]]) @ h, q[:, 1]]
    def fan(q):
        turn = np.sum(q[:, 0] * np.roll(q[:, 1], -1) - np.roll(q[:, 0], -1) * q[:, 1]); t = np.array(triangulate([q if turn > 0 else q[::-1]]), int).reshape(-1, 3); return t if turn > 0 else (n - 1 - t)[:, ::-1]
    best = H.Manifold(H.Mesh64(p, np.concatenate([*f, fan(cap(rings[0]))[:, ::-1], fan(cap(rings[-1])) + (m - 1) * n]).astype(np.uint64)))
    if best.volume() < 0: v = best.to_mesh64(); best = H.Manifold(H.Mesh64(np.array(v.vert_properties)[:, :3].copy(), np.array(v.tri_verts)[:, ::-1].copy()))
    return best

class Strip:
    def __init__(self, name, a, b, ends, ground, step=.55):
        st = self.st = R.stream(name); self.ground = ground; s = self.s = np.linspace(a if ends[0] else a - .4, min(b if ends[1] else b + .4, st.s[-1]), max(int((b - a) / step), 4) + 1); at = lambda q: np.interp(s, st.s, q); soft = lambda q, n=5: np.convolve(np.pad(q, n // 2, mode="edge"), np.hanning(n + 2)[1:-1] / np.hanning(n + 2)[1:-1].sum(), "valid"); seed = 700 + int(a) + sum(map(ord, name)); wob = lambda L, k: R.wobble(s, L, seed + k)
        self.c = np.c_[at(st.x), at(st.z)]; t = np.c_[at(st.tx), at(st.tz)]; t = np.c_[soft(t[:, 0]), soft(t[:, 1])]; t /= np.hypot(*t.T)[:, None]; l = np.c_[at(st.lx), at(st.lz)]; l = np.sign((l * np.c_[t[:, 1], -t[:, 0]]).sum(1).mean()) * np.c_[t[:, 1], -t[:, 0]]; self.l, self.t = l, t; W, S, D = at(st.w), at(st.level), at(st.depth); lean = at(st.lean); idx = np.clip((s / .25).round().astype(int), 0, len(st.s) - 1); turn = (np.gradient(l, s, axis=0) * t).sum(1)
        T = lambda o, raw=False: (lambda y: y if raw else soft(y))(np.array(ground(self.c[:, 0] + o * l[:, 0], self.c[:, 1] + o * l[:, 1]), float)); free = np.ones(len(s)); free = np.minimum(free, np.clip((s - s[0]) / 1.6, 0, 1)) if ends[0] else free; free = np.minimum(free, np.clip((s[-1] - s) / 1.6, 0, 1)) if ends[1] else free; self.S = S; sides = {}
        for e in (-1, 1):
            near = np.where(-e * turn > 1e-3, .8 / np.maximum(-e * turn, 1e-3), 99.0); near = np.min([np.pad(near, 3, mode="edge")[k:k + len(s)] for k in range(7)], 0); near = np.maximum(soft(near, 7), W + .25); lay = H.smooth(-.3, .2, wob(6.5, 30 + e)); take = soft(np.maximum(H.smooth(.05, .24, -e * lean) * (.4 + .6 * lay), H.smooth(.85, .5, W) * lay), 3); outer = np.clip(-e * lean, 0, 1); E5, E4, E3 = [np.minimum(W + q, W + (near - W) * r) for q, r in ((2.1, 1.0), (1.75, .86), (1.15, .62))]; high = np.maximum(T(e * E3), S + .1); bank = high - S; notch = .2 * wob(1.5, 3 + e) + .12 * wob(3.6, 8 + e)
            gap = np.minimum(E3 - W, 1.15); cut = [(W + gap * np.clip(.22 + .5 * notch, .02, .7), high - .03 - .1 * np.clip(notch, 0, 1)), (W + gap * np.clip(.3 + .3 * outer + .2 * notch, .05, .85), S + .42 * bank), (W + .02, S - .05)]; bar = [(W + .58 * gap, np.maximum(T(e * (W + .58 * gap)), S + .06)), (W + .27 * gap, np.maximum(T(e * (W + .27 * gap)), S + .03)), (W, S - .04)]
            raw = lambda E, y: free * y + (1 - free) * T(e * E, True); sides[e] = [(E5, T(e * E5, True) - .18), (E4, T(e * E4, True)), (E3, raw(E3, high))] + [((q := p1[0] * take + p2[0] * (1 - take)), raw(q, p1[1] * take + p2[1] * (1 - take))) for p1, p2 in zip(cut, bar)]
        grid = H.smooth(.9, 1.7, W); bed = []
        for k, u in enumerate((-.84, -.48, -.14, .2, .52, .86)): y = S - st.section(np.full(len(s), u), idx) * .95 + .05 * wob(1.3, 20 + k) * np.minimum(D / .3, 1); deep = T(u * W); y = y * (1 - grid) + np.minimum(deep, np.maximum(S + .3, y)) * grid; bed.append((u * W, free * y + (1 - free) * np.minimum(T(u * W, True), y)))
        self.low = np.min([y for _, y in bed], 0) - .55; self.left = [(-E, y) for E, y in sides[-1]]; self.right = [(E, y) for E, y in sides[1]][::-1]; self.bed = bed; line = self.left + bed + self.right; self.o = np.stack([q[0] for q in line], 1); self.y = np.stack([q[1] for q in line], 1); self.ends = ends
    def ring(self, points): o, y = np.stack([p[0] for p in points], 1), np.stack([p[1] for p in points], 1); return np.stack([self.c[:, :1] + o * self.l[:, :1], y, self.c[:, 1:] + o * self.l[:, 1:]], 2)
    def solids(self):
        L, B, Q, low = self.left, self.bed, self.right, self.low; under = low - .35; tall = np.maximum(L[1][1], Q[-2][1]) + 1.7; bed = tube(self.ring([L[-1], *B, Q[0], (Q[0][0], under), (L[-1][0], under)])); left = tube(self.ring([*L, (L[-1][0], under), (L[0][0], under)])); right = tube(self.ring([Q[0], *Q[1:], (Q[-1][0], under), (Q[0][0], under)])); band = tube(self.ring([(L[1][0], tall), (L[1][0], low), (Q[-2][0], low), (Q[-2][0], tall)])); way = self.ring([(L[3][0] - .1, tall), L[3], L[4], L[5], *B, Q[0], Q[1], Q[2], (Q[2][0] + .1, tall)]); reach = 1.4
        if self.ends[0]: way = np.r_[way[:1] - np.r_[self.t[0, 0], 0, self.t[0, 1]] * reach, way]
        if self.ends[1]: way = np.r_[way, way[-1:] + np.r_[self.t[-1, 0], 0, self.t[-1, 1]] * reach]
        return bed, left, right, band, tube(way)
    def height(self, x, z):
        d = (self.c[:, 0] - x) ** 2 + (self.c[:, 1] - z) ** 2; k = int(np.argmin(d)); o = (x - self.c[k, 0]) * self.l[k, 0] + (z - self.c[k, 1]) * self.l[k, 1]; return float(self.ground(x, z)) if not self.o[k, 1] < o < self.o[k, -2] or d[k] > 40 else float(np.interp(o, np.maximum.accumulate(self.o[k]), self.y[k]))

class Kettle:
    def __init__(self, q, k): self.q, self.seed = q, 300 + k; m = 1.5 * q["r"] + .5; self.lo, self.hi = np.array([q["x"] - m, q["floor"] - .5, q["z"] - m]), np.array([q["x"] + m, q["rim"] + 2, q["z"] + m])
    def __call__(self, p):
        q = self.q; u, v = p[:, 0] - q["x"], p[:, 2] - q["z"]; y = (p[:, 1] - q["floor"]) / (q["rim"] - q["floor"]); d = np.hypot(u, v); r = q["r"] * (.86 + .3 * np.sin(np.clip(y, 0, 1) * 2.6) + .06 * np.sin(3 * np.arctan2(v, u) + 5 * y)) + .05 * H.noise(p, .7, self.seed); return H.meet(H.rim(p, d - r, .3), q["floor"] + .5 * q["r"] * np.clip(d / q["r"], 0, 1.4) ** 2.5 - p[:, 1], p[:, 1] - q["rim"] - 1.4)

def bedded(w, field, x, z, r):
    if hasattr(field, "height"): y = [field.height(x + u, z + v) for u, v in ((0, 0), (r, 0), (-r, 0), (0, r), (0, -r))]; return max(min(y), y[0] - .9 * r)
    a = np.array([(0, 0), (r, 0), (-r, 0), (0, r), (0, -r)]); X, Z = x + a[:, 0], z + a[:, 1]; top = np.array(w.ground(X, Z), float); drop = np.arange(.05, 6, .1); p = np.stack([np.repeat(X, len(drop)), (top[:, None] - drop).ravel(), np.repeat(Z, len(drop))], 1); solid = field(p).reshape(5, -1) > 0; low = top - np.where(solid.any(1), drop[np.argmax(solid, 1)], 6) + .05
    return float(max(low.min(), low[0] - .9 * r))

def rocks(w, name, a, b, field):
    g = w.rng("stones " + name)
    for q in R.stones(name):
        s = R.stream(name); at = s.s[s.nearest(q["x"], q["z"])]
        if not a <= at < b: continue
        size = q["size"]; w.add(H.stone(g, (q["x"], bedded(w, field, q["x"], q["z"], .32 * size[0]), q["z"]), size, q["turn"], .28, size[1] * max(.3, q["sink"])), "boulders", "place/stones")

def water(w, title):
    name, a, b, _, _ = next(q for q in REACHES if q[4] == title); st = R.stream(name); h, tol = SIZE[title]; H.SKY = w.ground; rock = st.rock[int((a + b) * 2)] > .6
    if title == "upper": pots = [Kettle(q, k) for k, q in enumerate(R.kettles())]; hollow(w, "The Kettles", pots, h, tol=tol); rocks(w, name, a, b, lambda p: np.minimum.reduce([k(p) for k in pots])); return
    if st.gravel[int(a * 4):int(b * 4)].mean() > .5:
        q = Strip(name, a, b, FREE[title], w.ground); bed, left, right, band, way = q.solids(); w.cut(band, dict(side="soil", top="turf"), "place/" + title + " bed", "land"); w.cut(way, dict(side="gravel", top="bed_shallow"), "place/" + title, "land"); w.add(bed, dict(side="gravel", top="bed_shallow"), "place/" + title + " bed rim")
        for side in (left, right): w.add(side, dict(side="soil", top="turf"), "place/" + title + " bank rim")
        rocks(w, name, a, b, q); slumps(w, name, a, b, q); print(f"   {title}: strip, {[v.num_tri() for v in (bed, left, right, band, way)]} triangles"); return
    r = Reach(name, a, b, [fall(name, k) for k, f in enumerate(st.falls) if a - 2 < f["lip"] < b], FREE[title]); m = r.solid(h, tol); w.cut(m, dict(side="cliff" if rock else "gravel", top="bed_shallow"), "place/" + title, "land"); count = [m.num_tri()]
    if r.held[r.i0:r.i1 + 1].max() > .5: c = Collar(r, w.ground); s = H.shape(c, c.lo, c.hi, h, 1.2, tol, least=.3); count.append(s.num_tri()); w.add(s, "cliff", "place/" + title + " rim") if not s.is_empty() else None
    rocks(w, name, a, b, r); slumps(w, name, a, b, r); print(f"   {title}: {count} triangles, {len(m.decompose())} piece")

def slumps(w, name, a, b, field):
    g = w.rng("slumps " + name + str(int(a))); st = R.stream(name); s = a + 2
    while s < b - 2:
        i = int(s / .25); s += g.uniform(2.6, 7.5)
        if st.gravel[i] < .6 or abs(st.lean[i]) < .35: continue
        u = -np.sign(st.lean[i]) * (st.w[i] - g.uniform(.05, .35)); x, z = float(st.x[i] + st.lx[i] * u), float(st.z[i] + st.lz[i] * u); size = (g.uniform(.6, 1.1), g.uniform(.32, .5), g.uniform(.4, .75)); w.add(H.stone(g, (x, bedded(w, field, x, z, .3), z), size, math.atan2(st.tx[i], st.tz[i]) + 1.57 + g.normal(0, .25), .1, .12, .26), "soil", "place/turf blocks")

def wedge(w):
    g = w.rng("wedge"); st = R.stream("vesper"); i = st.nearest(83.6, -55); w.add(H.boulder(g, (float(st.x[i]), float(st.surface[i]) + 3.4, float(st.z[i])), (5.6, 1.8, 2.8), math.atan2(st.tx[i], st.tz[i]) + .12, 0, .05, 22), "broken", "place/Wedged Stone"); w.place("chockstone", "Wedged Stone", (float(st.x[i]), float(st.surface[i]) + 5.0, float(st.z[i])), (float(st.lx[i]), float(st.lz[i])), (5.0, 1.7))

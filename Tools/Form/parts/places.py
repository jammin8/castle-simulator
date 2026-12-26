import ast
import json
import math
import os
import numpy as np
from scipy import ndimage
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import dijkstra
from scipy.spatial import cKDTree
import hollow as H
import river as R
from manifold3d import OpType

class Fall:
    def __init__(self, st, k, back, wide, ledges=0.0, pool=None):
        f = st.falls[k]; i = int(round(f["lip"] / .25)); j = min(i + 14, len(st.s) - 1); self.at = np.array([st.x[i], st.z[i]]); t = np.array([st.x[j] - st.x[i], st.z[j] - st.z[i]]); self.t = t / np.hypot(*t); self.l = np.array([self.t[1], -self.t[0]])
        self.top, self.low, self.back, self.wide, self.ledges = f["top"], f["bottom"], back, wide, ledges; self.drop = self.top - self.low; self.half = f["half"]; self.land = f["foot"] - f["lip"]; self.pool = pool or f["pool"]; self.long = min(max(3.4, .8 * f["length"]), self.land + 1.8 + 2.0 * f["half"] + .15 * self.drop); self.seed = 40 + i
    def local(self, a, u, v): return (self.at[0] + self.t[0] * a + self.l[0] * u, self.low + v, self.at[1] + self.t[1] * a + self.l[1] * u)
    def __call__(self, p):
        v0 = p[:, 1] - self.low; q, r, soft = H.rocky(p, self.seed, 2.8, .34); m = H.smooth(.3, 1.4, v0); q = p + (q - p) * m[:, None]; d = q[:, [0, 2]] - self.at; a, u, v = d @ self.t, d @ self.l, q[:, 1] - self.low
        cap = H.smooth(0, 1.5, self.drop - .95 - v); rough = .16 * H.noise(p, 1.7, self.seed) + .07 * H.noise(p, .6, self.seed + 1); rib = self.ledges * H.smooth(.3, .1, soft) * H.smooth(.8, 2, v) * (.4 + .6 * np.abs(r)); recess = cap * self.back * (.42 + .62 * soft) * np.clip(1.12 - (np.abs(u) / (self.wide * 1.7)) ** 2, .3, 1) - rib + rough + .3 * r * (1 - cap) * H.smooth(.3, .8, np.abs(u) / self.half)
        head = -(a + recess); belly = self.wide * np.sqrt(np.clip((a + self.back + .5) / 2.2, .05, 1)) * (1 - .45 * H.smooth(.45 * self.long, self.long, a)); belly = belly - np.maximum(0, .22 * (v - self.drop * .55)) * (v < self.drop) + np.maximum(0, v - self.drop) * .4; side = np.abs(u) - belly - .75 * recess * H.smooth(-.4, .4, a)
        far = ((a - self.land - .2) / (self.long * .58)) ** 2 + (u / (self.wide * .85)) ** 2; bed = -self.pool * np.clip(1 - far, 0, 1) ** .7 - .1 + .12 * H.noise(p, .9, self.seed + 3); shelf = .42 + .12 * H.noise(p, .8, self.seed + 4) - 1.9 * np.maximum((p[:, [0, 2]] - self.at) @ self.t - .05 + .35 * H.noise(p, 1.5, self.seed + 5), 0); bed = np.maximum(bed, shelf * 1.0) if self.back > 1 else bed
        return H.meet(H.rim(p, H.meet(head, side, v - self.drop - 3.2), .7), a - self.long, bed - (p[:, 1] - self.low)) * .9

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
FALLS = {"vesper": [(1.7, 2.9, .55, None), (2.3, 3.9, .15, 1.9)], "beck": [(1.3, 2.2, .3, None)], "burn": [(1.1, 1.9, .3, None)], "thread": [(.9, 1.5, .5, None)]}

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
    def __init__(self, name, a, b, ends, ground, step=.55, rough=0.0, reach=1.4):
        st = self.st = name if hasattr(name, "level") else R.stream(name); name = st.name if hasattr(name, "level") else name; self.ground = ground; s = self.s = np.linspace(a if ends[0] else a - .4, min(b if ends[1] else b + .4, st.s[-1]), max(int((b - a) / step), 4) + 1); at = lambda q: np.interp(s, st.s, q); soft = lambda q, n=5: np.convolve(np.pad(q, n // 2, mode="edge"), np.hanning(n + 2)[1:-1] / np.hanning(n + 2)[1:-1].sum(), "valid"); seed = 700 + int(a) + sum(map(ord, name)); wob = lambda L, k: R.wobble(s, L, seed + k)
        self.reach = reach; self.slips = []; self.held = {}; self.c = np.c_[at(st.x), at(st.z)]; t = np.c_[at(st.tx), at(st.tz)]; t = np.c_[soft(t[:, 0]), soft(t[:, 1])]; t /= np.hypot(*t.T)[:, None]; l = np.c_[at(st.lx), at(st.lz)]; l = np.sign((l * np.c_[t[:, 1], -t[:, 0]]).sum(1).mean()) * np.c_[t[:, 1], -t[:, 0]]; self.l, self.t = l, t; W, S, D = at(st.w), at(st.level), at(st.depth); lean = at(st.lean); idx = np.clip((s / .25).round().astype(int), 0, len(st.s) - 1); turn = (np.gradient(l, s, axis=0) * t).sum(1)
        T = lambda o, raw=False: (lambda y: y if raw else soft(y))(np.array(ground(self.c[:, 0] + o * l[:, 0], self.c[:, 1] + o * l[:, 1]), float)); free = np.ones(len(s)); free = np.minimum(free, np.clip((s - s[0]) / 1.6, 0, 1)) if ends[0] else free; free = np.minimum(free, np.clip((s[-1] - s) / 1.6, 0, 1)) if ends[1] else free; self.S = S; sides = {}
        for e in (-1, 1):
            near = np.where(-e * turn > 1e-3, .8 / np.maximum(-e * turn, 1e-3), 99.0); near = np.min([np.pad(near, 3, mode="edge")[k:k + len(s)] for k in range(7)], 0); near = np.maximum(soft(near, 7), W + .25); lay = H.smooth(-.3, .2, wob(6.5, 30 + e)); take = soft(np.maximum(H.smooth(.05, .24, -e * lean) * (.4 + .6 * lay), H.smooth(.85, .5, W) * lay), 3); outer = np.clip(-e * lean, 0, 1); E5, E4, E3 = [np.minimum(W + q, W + (near - W) * r) for q, r in ((2.1, 1.0), (1.75, .86), (1.15, .62))]; high = np.maximum(T(e * E3), S + .1); bank = high - S; notch = .2 * wob(1.5, 3 + e) + .12 * wob(3.6, 8 + e)
            slip = np.zeros(len(s)); dice = np.random.default_rng(seed + 60 + e); q = s[0] + dice.uniform(1.5, 4)
            while rough and q < s[-1] - 1.5: long = dice.uniform(.7, 1.5); slip = np.maximum(slip, np.clip(1.25 * (1 - np.abs((s - q) / long) ** 2), 0, 1)); self.slips.append((q, e, long)); q += dice.uniform(2.6, 7.5)
            notch = notch * (1 + .9 * rough); take = np.clip(take * (1 - rough * slip) + rough * .55 * np.clip(wob(2.3, 40 + e), 0, 1) * (1 - slip), 0, 1); E3 = E3 + rough * slip * .75 * (E4 - E3); high = np.maximum(T(e * E3), S + .1) - rough * slip * .12 * bank; high = high + rough * .06 * wob(1.2, 44 + e); bank = high - S
            if name == "ditch" and not getattr(R, "FORK", False):
                side = np.sign((l[:, 0] * -.65 + l[:, 1] * .76).mean()); hold = H.smooth(.7, 1.0, s) * (1 - H.smooth(2.3, 3.1, s)) * (-e * side > 0); high = high * (1 - hold) + np.maximum(high, 20.62) * hold; bank = high - S; crest = hold
            else: crest = np.zeros(len(s))
            gap = np.minimum(E3 - W, 1.15 + rough * .5 * slip); cut = [(W + gap * np.clip(.22 + .5 * notch, .02, .7), high - .03 - .1 * np.clip(notch, 0, 1)), (W + gap * np.clip(.3 + .3 * outer + .2 * notch, .05, .85), S + .42 * bank), (W + .02, S - .05)]; bar = [(W + .58 * gap, np.maximum(T(e * (W + .58 * gap)), S + .06)), (W + .27 * gap, np.maximum(T(e * (W + .27 * gap)), S + .03)), (W, S - .04)]
            self.held[e] = crest > .02
            raw = lambda E, y: free * y + (1 - free) * T(e * E, True); sides[e] = [(E5, T(e * E5, True) - .3), (E4, T(e * E4, True) * (1 - crest) + np.maximum(T(e * E4, True), 20.6) * crest + (.012 if rough else 0)), (E3, raw(E3, high))] + [((q := p1[0] * take + p2[0] * (1 - take)), raw(q, p1[1] * take + p2[1] * (1 - take))) for p1, p2 in zip(cut, bar)]
        if rough:
            for e in (-1, 1):
                (E3, y3), (E4, y4) = sides[e][3], sides[e][4]; sides[e][4] = (np.where(y3 - y4 < .12, np.minimum(E4, E3 - .01), E4), y4)
                E, y = sides[e][1]; fit = np.linspace(-.5, .5, 5) * step; steps = np.mean([np.array(ground(self.c[:, 0] + e * E * l[:, 0] + f * t[:, 0], self.c[:, 1] + e * E * l[:, 1] + f * t[:, 1]), float) for f in fit], 0); sides[e][1] = (E, np.where(self.held[e], y, .5 * (y + steps)))
        grid = H.smooth(.9, 1.7, W); bed = []
        for k, u in enumerate((-.84, -.48, -.14, .2, .52, .86)): y = S - st.section(np.full(len(s), u), idx) * .95 + .05 * wob(1.3, 20 + k) * np.minimum(D / .3, 1); deep = T(u * W); y = y * (1 - grid) + np.minimum(deep, np.maximum(S + .3, y)) * grid; bed.append((u * W, free * y + (1 - free) * np.minimum(T(u * W, True), y)))
        self.low = np.min([y for _, y in bed], 0) - .55; self.left = [(-E, y) for E, y in sides[-1]]; self.right = [(E, y) for E, y in sides[1]][::-1]; self.bed = bed; line = self.left + bed + self.right; self.o = np.stack([q[0] for q in line], 1); self.y = np.stack([q[1] for q in line], 1); self.ends = ends
    def ring(self, points): o, y = np.stack([p[0] for p in points], 1), np.stack([p[1] for p in points], 1); return np.stack([self.c[:, :1] + o * self.l[:, :1], y, self.c[:, 1:] + o * self.l[:, 1:]], 2)
    def solids(self):
        L, B, Q, low = self.left, self.bed, self.right, self.low; under = low - .35; tall = np.maximum(L[1][1], Q[-2][1]) + 1.7; bed = tube(self.ring([L[-1], *B, Q[0], (Q[0][0], under), (L[-1][0], under)])); left = tube(self.ring([*L, (L[-1][0], under), (L[0][0], np.minimum(under, L[0][1] - 1.0))])); right = tube(self.ring([Q[0], *Q[1:], (Q[-1][0], np.minimum(under, Q[-1][1] - 1.0)), (Q[0][0], under)])); band = tube(self.ring([(L[1][0], tall), (L[1][0], low), (Q[-2][0], low), (Q[-2][0], tall)])); way = self.ring([(L[3][0] - .1, tall), L[3], L[4], L[5], *B, Q[0], Q[1], Q[2], (Q[2][0] + .1, tall)]); reach = self.reach
        if self.ends[0]: way = np.r_[way[:1] - np.r_[self.t[0, 0], 0, self.t[0, 1]] * reach, way]
        if self.ends[1]: way = np.r_[way, way[-1:] + np.r_[self.t[-1, 0], 0, self.t[-1, 1]] * reach]
        return bed, left, right, band, tube(way)
    def height(self, x, z):
        d = (self.c[:, 0] - x) ** 2 + (self.c[:, 1] - z) ** 2; k = int(np.argmin(d)); o = (x - self.c[k, 0]) * self.l[k, 0] + (z - self.c[k, 1]) * self.l[k, 1]; return float(self.ground(x, z)) if not self.o[k, 1] < o < self.o[k, -2] or d[k] > 40 else float(np.interp(o, np.maximum.accumulate(self.o[k]), self.y[k]))

class Kettle:
    def __init__(self, q, k): self.q, self.seed = q, 300 + k; m = 1.5 * q["r"] + .5; self.lo, self.hi = np.array([q["x"] - m, q["floor"] - .5, q["z"] - m]), np.array([q["x"] + m, q["rim"] + 2, q["z"] + m])
    def __call__(self, p):
        q = self.q; u, v = p[:, 0] - q["x"], p[:, 2] - q["z"]; y = (p[:, 1] - q["floor"]) / (q["rim"] - q["floor"]); d = np.hypot(u, v); r = q["r"] * (.86 + .3 * np.sin(np.clip(y, 0, 1) * 2.6) + .06 * np.sin(3 * np.arctan2(v, u) + 5 * y)) + .05 * H.noise(p, .7, self.seed); return H.meet(H.rim(p, d - r, .3), q["floor"] + .5 * q["r"] * np.clip(d / q["r"], 0, 1.4) ** 2.5 - p[:, 1], p[:, 1] - q["rim"] - 1.4)

def fall(name, k): return Fall(R.stream(name), k, *FALLS[name][k])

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

class Line:
    nearest = R.Stream.nearest
    def __init__(self, name, points, half=.5, deep=.14, step=.25):
        p = np.asarray(points, float); q = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]; s = self.s = np.arange(0, q[-1], step); n = len(s); x, z, bed = [np.interp(s, q, p[:, k]) for k in range(3)]; k = np.hanning(9)[1:-1] / np.hanning(9)[1:-1].sum(); x, z = [np.convolve(np.pad(v, 3, mode="edge"), k, "valid") for v in (x, z)]; bed = np.minimum.accumulate(bed); self.name, self.x, self.z = name, x, z; t = np.c_[np.gradient(x), np.gradient(z)]; t /= np.hypot(*t.T)[:, None]; self.tx, self.tz = t.T; self.lx, self.lz = self.tz, -self.tx; seed = sum(map(ord, name))
        self.w = half * (1 + .16 * np.clip(R.wobble(s, 3.7, seed), -1, 1)); self.level = bed + deep; self.depth = np.full(n, deep); self.lean = .6 * np.clip(R.wobble(s, 4.3, seed + 1), -1, 1); self.gravel, self.rock, self.falls = np.ones(n), np.zeros(n), []
    def section(self, u, i): return self.depth[i] * (1 - .25 * np.abs(u) ** 3)

def brook_lines(w):
    path = os.path.join(os.environ.get("FORM_BASE") or os.environ.get("FORM_ROOT") or os.path.join(os.path.dirname(R.__file__), "../../Build/Form"), "now/brook.json"); script = os.path.join(os.path.dirname(R.__file__), "brook.py")
    if not (os.path.exists(path) and os.path.exists(script)): return []
    line = next(ast.literal_eval(q.value) for q in ast.parse(open(script).read()).body if isinstance(q, ast.Assign) and getattr(q.targets[0], "id", "") == "NOTCH"); line = np.array(line, float); q = np.r_[0, np.cumsum(np.hypot(*np.diff(line[:, :2], axis=0).T))]; notch = np.stack([np.interp(np.arange(0, q[-1], .5), q, line[:, k]) for k in range(3)], 1)
    d = json.load(open(path)); P = np.array([(q["x"], q["z"], q["bed"]) for q in d["points"]]); c = next(q for q in d["covered"] if "West road" in q["name"]); away = np.hypot(P[:, 0] - c["at"][0], P[:, 1] - c["at"][1]); k = int(np.argmin(away)); half = c["length"] / 2 + .35; up, down = P[:k][away[:k] > half], P[k:][away[k:] > half]; far = np.hypot(notch[:, 0] - c["at"][0], notch[:, 1] - c["at"][1]); m = int(np.argmin(far)); notch = notch[:m][far[:m] > half]
    return [(Line("groove", [(-21.7, -3.75, 9.98), (-21.7, -3.2, 9.98), (-21.7, -1.45, 9.68)], .36, .1), 0, None), (Line("brook", up), 1.6, None), (Line("notch", notch), 0, None), (Line("brook below", down), 0, None)]

def lip(w):
    st = R.stream("swallow"); g = w.rng("swallow lip"); i = 3; o, u = np.array([st.tx[i], st.tz[i]]), np.array([-st.tz[i], st.tx[i]]); c = np.array([st.x[i], st.z[i]])
    def slab(j0, j1, top, k0=-.3, k1=.32):
        pts = []
        for j in np.linspace(j0, j1, 4):
            for k in (k0, k1): q = c + o * (k + g.uniform(-.05, .05)) + u * j; pts += [(q[0], top - (.05 if k > 0 else 0) + g.uniform(-.02, .02), q[1]), (q[0], 20.7, q[1])]
        return H.Manifold.hull_points(np.array(pts))
    for part in (slab(-1.35, -.1, 21.75), slab(.12, 1.35, 21.75), slab(-.3, .3, 21.38, -.24, .24)): w.add(part, "boulders", "place/Swallow lip")

def banks(w):
    if not getattr(R, "SPRING", False): return
    H.SKY = w.ground; st = R.stream("shoulder"); near = lambda x, z: float(st.s[st.nearest(x, z)]); dug = R.stream("ditch"); made = []; fork = getattr(R, "FORK", False)
    for name, a, b, ends, step, rough, reach in [("shoulder", 1.6, near(-101.6, -86.1), (True, True), .4, 1.0, 1.4), *((("shoulder", near(-95.3, -82.4) + .75, st.s[-1] - .5, (True, True), .4, .8, 1.4), ("swallow", 1.5, float(R.stream("swallow").s[-1]) - .9, (True, True), .4, 1.0, 1.4)) if fork else (("shoulder", near(-95.3, -82.3), near(-70.8, -107.3), (True, True), .4, 1.0, 1.4),)), ("burn", 2.0, 32.6, (True, True), .4, 1.0, 1.4), (dug, .5, dug.s[-1] - .4, (True, False), .4, .55, .1)] + [(l, a, l.s[-1] - .4, (True, False) if l.name == "brook" else (False, False), .7, .7, .3) for l, a, _ in brook_lines(w)]:
        made.append((name if isinstance(name, str) else name.name, a, b, Strip(name, a, b, ends, w.ground, step, rough, reach)))
    if fork: lip(w)
    else: w.cut(H.Manifold.hull_points(np.array([(x, y, z) for x in (-88.8, -88.2) for y in (20.24, 21.4) for z in (-75.25, -74.8)])), dict(side="soil", top="turf"), "place/Castle ditch bed", "land")
    label = {"ditch": "Castle ditch", "burn": "Burn", "shoulder": "Shoulder", "swallow": "Swallow", "groove": "Outlet groove", "brook": "Castle brook", "notch": "Lane notch", "brook below": "Castle brook below"}; solid = [q.solids() for *_, q in made]
    k = int(np.argmin(np.abs(dug.s - 1.5))); o, u = np.array([dug.tx[k], dug.tz[k]]), np.array([-dug.tz[k], dug.tx[k]]); slit = H.Manifold.hull_points(np.array([(dug.x[k] + o[0] * i + u[0] * j, y, dug.z[k] + o[1] * i + u[1] * j) for i in (-.38, .38) for j in (-.66, .66) for y in (dug.level[k] - dug.depth[k] - .01, dug.level[k] + 3)]))
    box = lambda v: np.array(v.bounding_box())
    meet = lambda i, j: i != j and np.all(box(solid[i][3])[:3] < box(solid[j][4])[3:]) and np.all(box(solid[j][4])[:3] < box(solid[i][3])[3:])
    for i, (name, a, b, q) in enumerate(made):
        bed, left, right, band, way = solid[i]; title = label[name]; others = [solid[j][4] for j in range(len(made)) if meet(i, j)] + ([slit] if name in ("ditch", "shoulder") and not fork else []); w.cut(band, dict(side="soil", top="turf"), f"place/{title} bed", "land"); w.cut(way, dict(side="gravel", top="bed_shallow"), "place/" + title, "land"); w.add(bed, dict(side="gravel", top="bed_shallow"), f"place/{title} bed rim")
        for side in (left, right):
            for v in others: side = side - v
            for v in side.decompose():
                if v.volume() > .02: w.add(v, dict(side="soil", top="turf"), f"place/{title} bank rim")
        if name in ("shoulder", "swallow"): rocks(w, name, a, b, q); slumps(w, name, a, b, q)
        g = w.rng(f"bank stones {name} {a:.0f}"); k = lambda at: int(np.argmin(np.abs(q.s - at)))
        for at, e, long in q.slips:
            for _ in range(int(g.integers(1, 4))):
                i = k(at + g.uniform(-.8, .8) * long); W = abs(q.bed[-1][0][i]); o = e * (W + g.uniform(.05, .75)); x, z = q.c[i] + o * q.l[i]; size = g.uniform(.14, .4) * (1 if name in ("shoulder", "swallow", "burn") else .7)
                if not fork and name in ("ditch", "shoulder") and np.hypot(x - dug.x[6], z - dug.z[6]) < 1.3: continue
                w.add(H.stone(g, (x, q.height(x, z), z), (size, size * g.uniform(.5, .75), size * g.uniform(.6, .9)), None, .3, size * .22, .25), "boulders", "place/bank stones")
        print(f"   {title}: strip {a:.0f} to {b:.0f} m, {sum(v.num_tri() for v in (bed, left, right))} triangles")

def force(w):
    f = fall("vesper", 1); g = w.rng("force")
    for a, u, size, turn in ((2.6, 3.0, (2.3, .8, 1.6), .5), (3.9, -2.6, (1.7, .75, 1.25), 1.7), (1.3, -3.4, (1.3, .6, .9), .2), (4.9, 2.3, (1.2, .55, .8), 2.4)):
        x, y, z = f.local(a, u, -.35); w.add(H.boulder(g, (x, y - .5, z), size, turn, 0, .1), "boulders", "place/Wallfoot Force")
    x, y, z = f.local(0, 0, f.drop); w.place("fall", "Wallfoot Force", (x, y, z), f.t, (2 * f.half, f.drop)); x, y, z = f.local(-1.2, 0, .45); w.place("alcove", "Behind the water", (x, y, z), f.t, (2.4, 2.2))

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
    def __init__(self, at, radii, turn, floor, roof=None, seed=1, pile=None, ramp=None):
        self.ramp = ramp; self.near = cKDTree(ramp.p[:, [0, 2]]) if ramp is not None else None; self.at, self.r, self.turn, self.floor, self.seed, self.pile = np.array(at, float), np.array(radii, float), turn, floor, seed, pile; m = max(radii[0], radii[2]) + 2; self.lo, self.hi = self.at - [m, radii[1] + 1, m], self.at + [m, radii[1] + 1.6, m]; self.roof = roof; self.lid = H.layer(np.array([[at[0], roof, at[2]]]))[0] if roof else None
    def __call__(self, p):
        q, r, soft = H.rocky(p, self.seed, 2.1, .5); n1 = H.noise(p, 1.3, self.seed + 1); d = H.rim(p, H.spot(q, self.at, self.r, self.turn) - .55 * soft * self.r[2] / 5 - .12 * n1); floor = self.floor + .14 * n1 + .06 * H.noise(p, .5, self.seed + 2)
        if self.pile is not None: x, z, rad, up = self.pile; floor = floor + up * np.clip(1 - np.hypot(p[:, 0] - x, p[:, 2] - z) / rad, 0, 1) * (1 + .25 * n1)
        if self.ramp is not None: far, i = self.near.query(p[:, [0, 2]]); floor = np.maximum(floor, self.ramp.p[i, 1] - .02 - .8 * np.maximum(far - .5 * self.ramp.p[i, 3], 0) + .05 * n1)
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

def crossings(solid, x, z):
    m = solid.to_mesh64(); p, t = np.array(m.vert_properties)[:, :3], np.array(m.tri_verts).astype(int); a, b, c = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]; lo, hi = np.minimum(np.minimum(a, b), c), np.maximum(np.maximum(a, b), c); out = []
    for u, v in zip(x, z):
        k = np.flatnonzero((lo[:, 0] <= u) & (hi[:, 0] > u) & (lo[:, 2] <= v) & (hi[:, 2] > v)); A, B, C = a[k], b[k], c[k]; d = (B[:, 0] - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (B[:, 2] - A[:, 2]); d = np.where(np.abs(d) < 1e-12, 1e-12, d); e = ((u - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (v - A[:, 2])) / d; f = ((B[:, 0] - A[:, 0]) * (v - A[:, 2]) - (u - A[:, 0]) * (B[:, 2] - A[:, 2])) / d; ok = (e >= 0) & (f >= 0) & (e + f <= 1); out.append(np.sort(A[ok, 1] + e[ok] * (B[ok, 1] - A[ok, 1]) + f[ok] * (C[ok, 1] - A[ok, 1])))
    return out

def climbed(w, name, points, cell=.08, reach=.2):
    q = np.array(points, float); s = np.r_[0, np.cumsum(np.hypot(*np.diff(q[:, :2], axis=0).T))]; g = np.arange(0, s[-1] + 1e-6, cell); x, z, y, b = [np.interp(g, s, q[:, k]) for k in range(4)]; lo, hi = np.array([x.min(), y.min(), z.min()]) - 1.5, np.array([x.max(), y.max(), z.max()]) + 1.5; h = np.arange(lo[1] - 2, hi[1] + 1, cell); free = h[:, None] > np.array([w.ground(u, v) for u, v in zip(x, z)])
    for i in w.items:
        box = i["solid"].bounding_box()
        if any(box[k] > hi[k] or box[k + 3] < lo[k] for k in range(3)): continue
        for k, c in enumerate(crossings(i["solid"], x + .0013, z + .0017)): free[np.searchsorted(c, h) % 2 == 1, k] = i["op"] == "cut"
    gap = ndimage.distance_transform_edt(np.pad(free, 1, constant_values=True)[1:-1, 1:-1]) * cell; ok = free & (gap <= reach); at = np.full(ok.shape, -1); at[ok] = np.arange(ok.sum()); rows, cols, cost = [], [], []
    for dj, di in ((0, 1), (1, 0), (1, 1), (1, -1), (0, 2), (2, 1), (1, 2), (2, -1), (1, -2)):
        J, I = np.nonzero(ok); J2, I2 = J + dj, I + di; k = (J2 < ok.shape[0]) & (I2 >= 0) & (I2 < ok.shape[1]); J, I, J2, I2 = J[k], I[k], J2[k], I2[k]; k = ok[J2, I2]; rows.append(at[J, I][k]); cols.append(at[J2, I2][k]); cost.append(np.full(k.sum(), cell * math.hypot(dj, di) + .3 * cell * dj))
    G = csr_matrix((np.concatenate(cost), (np.concatenate(rows), np.concatenate(cols))), (ok.sum(), ok.sum())); J, I = np.nonzero(ok); start, end = [int(np.argmin(np.where(I == k, np.abs(h[J] - v), 99))) for k, v in ((0, y[0]), (len(g) - 1, w.ground(x[-1], z[-1]) - .5))]; far, before = dijkstra(G, False, start, True); assert np.isfinite(far[end]), name + " has no hold all the way"; line = [end]
    while line[-1] != start: line.append(before[line[-1]])
    line = line[::-1]; p = np.c_[x[I[line]], h[J[line]], z[I[line]], b[I[line]]]; keep = [0]
    while keep[-1] < len(p) - 1:
        i = keep[-1]; k = i + 1
        while k + 1 < len(p) and k - i < 24:
            f = np.linspace(0, 1, k + 2 - i)[:, None]; d = p[k + 1, :3] - p[i, :3]; e = p[i:k + 2, :3] - p[i, :3]; e = e - np.outer(e @ d / (d @ d), d)
            if np.linalg.norm(e, axis=1).max() > .05: break
            k += 1
        keep.append(k)
    w.way(name, [(*q, 3) for q in p[keep]]); print(f"   {name}: {len(keep)} points, {np.linalg.norm(np.diff(p[:, :3], axis=0), axis=1).sum():.1f} m")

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

def slumps(w, name, a, b, field):
    g = w.rng("slumps " + name + str(int(a))); st = R.stream(name); s = a + 2
    while s < b - 2:
        i = int(s / .25); s += g.uniform(2.6, 7.5)
        if st.gravel[i] < .6 or abs(st.lean[i]) < .35: continue
        u = -np.sign(st.lean[i]) * (st.w[i] - g.uniform(.05, .35)); x, z = float(st.x[i] + st.lx[i] * u), float(st.z[i] + st.lz[i] * u); size = (g.uniform(.6, 1.1), g.uniform(.32, .5), g.uniform(.4, .75)); w.add(H.stone(g, (x, bedded(w, field, x, z, .3), z), size, math.atan2(st.tx[i], st.tz[i]) + 1.57 + g.normal(0, .25), .1, .12, .26), "soil", "place/turf blocks")

def gate_y(w, x, z, d=0.0): return w.ground(x, z) + d

SECRET = [(-142.3, -86.9, 45.95, 0.95, 0.85), (-142.25, -86.0, 45.9, 0.9, 0.8), (-141.4, -84.8, 45.3, 0.95, 0.95), (-139.8, -84.1, 44.1, 1.15, 2.05), (-136, -84.6, 41.9, 1.22, 2.3), (-131, -82.5, 38.1, 1.15, 2.3), (-127, -83.8, 34.8, 1.15, 2.2), (-121, -81.4, 30.0, 1.15, 2.5), (-116.5, -82.4, 25.95, 1.22, 2.4), (-115.5, -82.3, 25.9, 1.27, 2.4), (-114.5, -82.1, 25.88, 1.22, 2.4), (-113.7, -81.9, 22.5, 1.32, 4.6), (-111, -80.6, 20.6, 1.17, 2.55), (-105.5, -81.2, 16.8, 1.15, 2.45), (-100.5, -79.4, 15.2, 1.32, 2.35), (-96.5, -78.1, 15.0, 2.0, 2.6)]
CUT = [(-95.0, -77.9, 15.0, 1.22, 2.25), (-91.5, -78.8, 14.6, 1.15, 2.3), (-86, -76.4, 12.6, 1.15, 2.3), (-80, -78.4, 9.5, 1.15, 2.25), (-74, -77.0, 6.9, 1.15, 2.25), (-68.6, -78.9, 4.4, 1.17, 2.2), (-64.6, -78.1, 3.5, 1.32, 2.2), (-61, -78.4, 3.4, 1.37, 2.2), (-57.4, -78.1, 3.7, 1.22, 2.15), (-54.6, -78.3, 4.2, 1.22, 2.2), (-52.6, -77.9, 5.2, 1.15, 2.35), (-47, -78.9, 9.6, 1.15, 2.35), (-41, -77.4, 12.9, 1.15, 2.15), (-34, -78.6, 14.1, 1.15, 2.15), (-27, -77.7, 14.8, 1.15, 2.1), (-21.6, -78.0, 15.2, 1.15, 2.1), (-19.9, -78.3, 15.25, 1.15, 2.1), (-18.9, -79.1, 15.3, 1.15, 1.7), (-18.1, -79.65, 15.3, 1.15, 1.7), (-17.86, -79.65, 15.3, 1.15, 1.7)]
SALLY = [(-67.0, -33.2, 3.0, 1.5, 1.8), (-70, -32.6, 3.1, 1.2, 1.75), (-74.5, -27, 3.1, 1.1, 1.75), (-78.6, -16, 2.9, 1.15, 1.75), (-80, -2, 2.5, 1.1, 1.7), (-79.3, 11, 2.0, 1.4, 1.8), (-79.8, 24, 1.5, 1.1, 1.75), (-78.2, 31, 1.15, 1.1, 1.75), (-75.2, 35.6, .85, 1.1, 1.75), (-71.4, 36.8, .65, 1.1, 1.75), (-68.0, 36.6, .5, 1.2, 1.7), (-64.6, 37.4, .42, 1.5, 1.8)]
DRIFT = [(-18.3, 10.2, 3.75, 1.5, 1.9), (-18.0, 8.2, 3.8, 1.25, 1.8), (-18.5, 5.6, 3.9, 1.2, 1.75), (-17.8, 2.7, 4.0, 1.15, 1.7)]
HALL = [(-64.2, -63.0, 5.5, 2.9, 2.6), (-67.2, -63.9, 6.3, 2.2, 2.3), (-70.4, -63.5, 7.6, 1.95, 2.1), (-73.5, -62.6, 8.5, 3.2, 3.0), (-79, -60.8, 9.2, 3.2, 3.0), (-83.6, -62.0, 11.6, 2.2, 2.3), (-87.2, -60.4, 13.9, 1.9, 2.1), (-88.9, -57.0, 16.0, 2.1, 2.1), (-87.7, -53.6, 17.2, 2.6, 2.8), (-86.4, -51.4, 17.1, 3.4, 3.7)]
LINK = [(-78.4, -64.6, 8.9, 1.3, 1.7), (-80.6, -69, 9.2, 1.0, 1.5), (-79.6, -73.6, 9.3, 1.0, 1.45), (-79.8, -77.9, 9.5, 1.0, 1.6)]
STAIR = [(87.6, -71.7, -.9, 1.9, 2.2), (90.4, -72.8, -.6, 1.4, 2.1), (94.4, -73.4, 1.4, 1.3, 2.1), (98.4, -72.6, 4.4, 1.25, 2.1), (101.8, -70.2, 7.4, 1.3, 2.1), (102.8, -66.4, 9.6, 2.4, 2.6), (104.4, -63.2, 11.6, 1.35, 2.1), (107.4, -65.4, 13.8, 1.3, 2.15), (107.0, -69.2, 15.9, 1.3, 2.1), (104.6, -71.3, 17.3, 1.35, 2.05), (102.0, -71.7, 18.1, 1.5, 2.05), (100.5, -71.5, 18.45, 1.7, 2.3), (99.3, -70.7, 18.95, 1.7, 2.4), (98.9, -69.4, 19.6, 1.6, 2.4)]

def secret(w):
    g = w.rng("secret"); a, b = Passage(SECRET, "cave", 61), Passage(CUT, "cut", 62); room = Room((-96.6, 16.2, -78.2), (3.1, 1.75, 2.2), .25, 15.0, None, 63); beck = Passage([(-64.6, -86, 4.4, .8, .75), (-62.4, -80, 3.35, .75, .8), (-61.2, -76, 3.2, .75, .8), (-61.6, -69, 2.6, .7, .7)], "cave", 65); stubs = [Passage([(-31.4, -78.2, 14.35, .8, 1.5), (-30.2, -79.8, 14.4, .75, 1.3)], "cut", 66, False), Passage([(-43.6, -78.2, 11.7, .8, 1.5), (-44.6, -76.4, 11.8, .7, 1.2)], "cut", 67, False)]; vent = Shaft((-97.6, -79.0), 16.6, w.ground(-97.6, -79.0) + 1, (.24, .2), 68)
    steps = []; q = b.path
    for x0, x1 in ((-91.5, -68.6), (-54.4, -41.5)): i, j = [int(np.argmin(np.abs(q.p[:, 0] - x))) for x in (x0, x1)]; steps += treads(q, q.s[i], q.s[j], g)
    q = a.path
    for x0, x1 in ((-139.4, -116.8), (-113.0, -100.9)): i, j = [int(np.argmin(np.abs(q.p[:, 0] - x))) for x in (x0, x1)]; steps += treads(q, q.s[i], q.s[j], g, sink=.8)
    holds = []
    for k, (up, u) in enumerate(((.65, .2), (1.3, -.2), (1.95, .18), (2.6, -.2))):
        t = (3.38 - up) / 3.38; c, d = np.array([-114.5 + .8 * t, -82.1 + .2 * t]), np.array([.97, .243]); n = np.array([d[1], -d[0]]); holds.append(H.Manifold.hull_points(np.array([(*(c + d * i + n * (u + j))[[0]], 22.5 + up + v, (c + d * i + n * (u + j))[1]) for i in (-.24, .2) for j in (-.14, .14) for v in (0, .17)])))
    hollow(w, "Secret way", [a, b, room, beck, *stubs, vent], .22, "all", dict(side="cut", top="cut", bottom="cut"), steps, .12, holds, Raised(w.ground, ((-143.75, -140.0, -86.5, -83.4, 47.4), (-142.6, -139.3, -85.7, -83.0, 47.9))))
    for x in (-88.6, -71.6, -49.8, -37): i = int(np.argmin(np.abs(b.path.p[:, 0] - x))); frame(w, b.path, b.path.s[i], "Secret way props")
    i = int(np.argmin(np.abs(b.path.p[:, 0] + 54.6))); frame(w, b.path, b.path.s[i], "Neck gate", 2.06, 1.16)
    for x, y, z, size, turn, chip in ((-142.3, 45.0, -85.1, (2.9, 1.95, 2.5), .05, .09), (-141.9, 46.85, -85.0, (3.7, .62, 3.1), .1, .13), (-141.0, 47.4, -84.4, (3.3, .5, 2.5), .02, .16), (-142.5, 45.4, -82.7, (2.3, 1.35, 2.6), .12, .12), (-141.7, 46.6, -82.2, (2.4, .7, 3.3), .07, .14), (-142.7, 45.3, -80.2, (1.8, 1.15, 2.2), .02, .15), (-140.2, 46.3, -86.7, (2.2, 1.2, 1.7), .08, .13), (-140.0, 47.4, -87.6, (2.5, .75, 2.2), .15, .14)): w.add(H.stone(g, (x, y, z), size, turn, chip, 0, .025), "cliff", "place/Fox Hole ledge")
    w.add(H.stone(g, (-142.5, w.ground(-142.5, -87.6), -87.6), (1.7, 1.15, .32), .12, .16, .2, .1), "boulders", "place/Fox Hole")
    for x, z, size in ((-143.9, -86.9, (.8, .45, .6)), (-141.2, -88.1, (.7, .4, .5))): w.add(H.stone(g, (x, w.ground(x, z), z), size, None, .2, size[1] * .35, .2), "boulders", "place/Fox Hole")
    walk(w, "Secret way", a.path); walk(w, "Secret way below", b.path); w.place("cave", "Fox Hole", (-142.3, 45.95, -86.4), (0, -1), (.9, .8)); w.place("drip", "The Drip", (-115.4, 25.9, -82.3), (1, 0), (1.1, 2.0)); w.place("drop", "Long Drop", (-114.1, 25.88, -82.0), (1, 0), (1.1, 3.4)); w.place("room", "Breath Chamber", (-96.6, 15.0, -78.2), (1, 0), (6, 2.7)); w.place("gate", "Neck Gate", (-54.6, 4.2, -78.3), (-1, 0), (.9, 1.84))

def sally(w):
    g = w.rng("sally"); a = Passage(SALLY, "cut", 71); wait = Room((-80.6, 3.0, 11.4), (1.7, 1.5, 2.4), 0, 2.0, None, 72); hollow(w, "Sally tunnel", [a, wait], .24, "all", dict(side="cut", top="cut", bottom="cut"), (), .12); y = .45; w.add(H.Manifold.hull_points(np.array([(u, v, c) for u in (-67.05, -66.85) for v in (y + 1.42, y + 1.6) for c in (35.6, 37.9)])), "timber", "place/Sally tunnel props"); heap(w, "Alder Hole", (-65.6, .4, 38.6), 5, 1.0, .5, g, None, False)
    for x, z in ((-71.4, -31), (-79.4, -8), (-79.6, 17), (-78.4, 30), (-73.4, 36.3), (-70.0, 36.7), (-68.2, 36.6)): i = int(np.argmin(np.hypot(a.path.p[:, 0] - x, a.path.p[:, 2] - z))); frame(w, a.path, a.path.s[i], "Sally tunnel props")
    walk(w, "Sally tunnel", a.path); w.place("cave", "Shepherd's Hole", (-68.6, 3.05, -33), (1, 0), (1.3, 1.75)); w.place("cave", "Alder Hole", (-67.0, .47, 36.8), (1, 0), (1.3, 1.65))

def drift(w):
    a = Passage(DRIFT, "cut", 81); hollow(w, "Trial drift", [a], .22, "all", dict(side="cut", top="cut", bottom="cut"), (), .11)
    for z in (8.4, 5.6): i = int(np.argmin(np.abs(a.path.p[:, 2] - z))); frame(w, a.path, a.path.s[i], "Trial drift props")
    walk(w, "Trial drift", a.path); w.place("mine", "Old trial drift", (-18.1, 3.8, 8.6), (0, 1), (1.25, 1.8))

def hall(w):
    g = w.rng("hall"); a = Passage(HALL, "cave", 91); room = Room((-76.4, 10.0, -61.9), (7.4, 3.6, 4.4), .28, 8.6, 13.3, 92, (-82.4, -61.3, 4.3, 2.4), a.path); link = Passage(LINK, "cave", 93); q = a.path; i, j = [int(np.argmin(np.hypot(q.p[:, 0] - x, q.p[:, 2] - z))) for x, z in ((-81, -61.2), (-88.4, -55.6))]; u, v = [q.s[int(np.argmin(np.hypot(q.p[:, 0] - x, q.p[:, 2] - z)))] for x, z in ((-79.2, -60.9), (-84.6, -61.9))]; hollow(w, "Winter Hall", [a, room], .3, "land", None, treads(q, u, v, w.rng("hall treads"), sink=1.1, rise=(.26, .36), wild=.6), .15); hollow(w, "Blind Lead", [link], .24, "land", tol=.12); rest = resting(w, a, room)
    heap(w, "Winter Hall", (-79.6, 9.3, -58.6), 13, 2.5, 1.15, g, rest, True); heap(w, "Winter Hall", (-71.8, 8.3, -60.6), 5, .9, .7, g, rest, True); heap(w, "Winter Hall", (-65.4, 6.0, -61.0), 6, 1.1, .8, g, rest, True); fallen(w, link, g)
    walk(w, "Winter Hall", a.path); walk(w, "Blind Lead", link.path); w.place("cave", "Lower Mouth", (-66.6, 6.1, -63.7), (1, 0), (2.2, 2.3)); w.place("cave", "Upper Mouth", (-87.4, 17.7, -53.0), (.4, 1), (2.6, 2.4)); w.place("cave", "Winter Hall", (-76.4, 8.6, -61.9), (1, 0), (14, 4.7))

def fallen(w, link, g, z0=-68.4, z1=-71.6):
    p = link.path.p; t = link.path.t; blocks = []
    for z in np.linspace(z0 - .4, z1 + .4, 4):
        i = int(np.argmin(np.abs(p[:, 2] - z))); x, y, zz, wd, ht = p[i]; n = np.array([t[i][1], -t[i][0]])
        for side in (-1, 1):
            for up in (0, 1): c = np.array([x, zz]) + n * side * (.27 * wd + .06) + g.normal(0, .05, 2); blocks.append(H.stone(g, (c[0], y - .15 + up * (.5 * ht + .02) + g.uniform(-.05, .05), c[1]), (.72 * wd + .28, .62 * ht + .22, 1.05), math.atan2(n[0], n[1]) + 1.57 + g.normal(0, .12), .1, 0, .07))
    for z, r in ((z0 + .35, .5), (z1 - .35, .45)): heap(w, "Stone fall", (float(p[int(np.argmin(np.abs(p[:, 2] - z))), 0]), float(p[int(np.argmin(np.abs(p[:, 2] - z))), 1]), z), 5, r, .5, g, resting(w, link), True)
    for b in blocks: w.add(b, "boulders", "place/Stone fall")
    widest = []
    for z in np.arange(z0 - .3, z1 + .3, -.1):
        i = int(np.argmin(np.abs(p[:, 2] - z))); x, y, zz, _, _ = p[i]; X, Y = np.meshgrid(np.arange(x - 1.6, x + 1.61, .06), np.arange(y - .4, y + 2.6, .06)); q = np.stack([X.ravel(), Y.ravel(), np.full(X.size, zz)], 1); free = link(q) < 0
        for b in blocks:
            m = b.to_mesh(); v, f = np.array(m.vert_properties, float)[:, :3], np.array(m.tri_verts); N = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]); d = (N * v[f[:, 0]]).sum(1); free &= ~((q @ N.T - d) <= 0).all(1)
        solid = q[~free][:, :2]; widest.append(max((float(np.hypot(*(solid - c).T).min()) for c in q[free][:, :2]), default=0.0))
    print(f"   Stone fall: {len(blocks)} roof blocks, tightest ball {min(widest):.2f} m, widest {max(widest):.2f} m")

def stair(w):
    a = Passage(STAIR, "cave", 101); g = w.rng("stair"); q = a.path; steps = treads(q, 7.0, q.s[-1] - 2.0, g, sink=.9, rise=(.15, .32), wild=.9); hollow(w, "Dripping Stair", [a], .25, "land", None, steps, .13); walk(w, "Dripping Stair", q); w.place("cave", "Dripping Stair", (101.0, 18.3, -71.6), (-1, 0), (1.6, 2.1))

def cone(apex, slope, reach, base, seed, floor, turns=22):
    r = np.linspace(0, reach, 13)[1:]; a = np.linspace(0, 2 * np.pi, turns, endpoint=False); X, Z = apex[0] + np.outer(r, np.cos(a)), apex[2] + np.outer(r, np.sin(a)); d = np.repeat(r[:, None], turns, 1); q = np.stack([X.ravel(), np.zeros(X.size), Z.ravel()], 1); lump = .3 * H.noise(q, 2.2, seed) + .12 * H.noise(q, .9, seed + 1); y = np.maximum(apex[1] - slope * d.ravel() * (1 + .12 * H.noise(q / d.ravel()[:, None], .8, seed + 2)) + lump, base + .4); top = np.c_[X.ravel(), y, Z.ravel()]; low = np.c_[X[-1], np.full(turns, base), Z[-1]]; p = np.r_[top, low, [[apex[0], apex[1], apex[2]], [apex[0], base, apex[2]]]]; n = len(top); k = np.arange(turns); m = (k + 1) % turns; f = [np.c_[np.full(turns, n + turns), m, k], np.c_[np.full(turns, n + turns + 1), n + k, n + m]]
    rows = np.r_[np.arange(len(r)) * turns]
    for g, h in zip(rows, rows[1:]): f += [np.c_[g + k, g + m, h + m], np.c_[g + k, h + m, h + k]]
    f += [np.c_[rows[-1] + k, rows[-1] + m, n + m], np.c_[rows[-1] + k, n + m, n + k]]; f = np.concatenate(f).astype(np.uint64); m = H.Manifold(H.Mesh64(p, f)); m = m if m.volume() > 0 else H.Manifold(H.Mesh64(p, f[:, ::-1].copy())); return m, lambda x, z, y: max(apex[1] - slope * math.hypot(x - apex[0], z - apex[2]), floor)

def lockstone(w):
    top = lambda x, z: w.ground(x, z); pts = [(113.4, -8.4, -1.7, 2.4), (117.4, -7.8, -1.0, 1.7), (121.4, -9.6, .2, 1.45), (125.2, -8.6, 1.4, 1.35), (128.6, -11.4, 2.6, 1.4), (131.6, -12.8, 3.6, 1.7), (134, -13.6, 4.0, 2.6)]; a = Passage([(x, z, y, b, max(4, top(x, z) + 3.5 - y)) for x, z, y, b in pts], "slot", 111); well = Shaft((136.6, -13.8), 3.9, max(top(136 + i, -14 + j) for i in (-6, 0, 6) for j in (-6, 0, 6)) + 2, (4.4, 3.8), 112, 2.6); g = w.rng("lockstone")
    pile = [(138.4, -15.8, 8.4, 2.2, 7), (140.4, -17.8, 15.0, 1.5, 6), (142.0, -20.2, 23.5, 1.5, 7), (144.2, -23.2, 31.5, 1.6, 9), (146.8, -27.4, top(146.8, -27.4) - .4, 2.2, 6)]; climb = Passage(pile, "stairslot", 113, False); hollow(w, "Lockstone Slot", [a, climb], .42, "land", tol=.3); hollow(w, "Rooks Well", [well], .6, "land", tol=.32)
    talus, top_of = cone((140.9, 11.0, -18.0), .86, 10.0, 1.6, 114, 3.8); w.add(talus, "coarse_scree", "place/Rooks' Well"); heap(w, "Rooks' Well", (137.2, 6.2, -14.0), 18, 3.4, 1.05, g, top_of, kind="broken"); fold(w, g); x, z = 126.6, -9.6; w.add(H.boulder(g, (x, 6.4, z), (2.9, 1.9, 2.3), .5), "broken", "place/Lockstone"); walk(w, "Lockstone Slot", a.path); w.way("Rooks Well climb", [(x, y, z, b, 3) for x, z, y, b, _ in pile]); w.place("slot", "Lockstone Slot", (116.4, -1.2, -8), (-1, 0), (1.8, 14)); w.place("well", "Rooks' Well", (136.6, 3.9, -13.8), (0, 0), (13, 26))

def fold(w, g, at=(136.6, -13.8), r=(6.3, 5.6), gap=(-1.18, -.6)):
    a = -1.95
    while a < 1.75:
        step = g.uniform(.42, .66); mid = a + step / 2 / 6; a += step / 6
        if gap[0] < mid < gap[1]: continue
        x, z = at[0] + r[0] * math.cos(mid), at[1] + r[1] * math.sin(mid); y = float(w.ground(x, z)); high = .9 * np.clip(1.1 + .55 * math.sin(5 * mid + .6) + g.normal(0, .12), .3, 1.05); level = -.15
        while level < high - .1: tall = g.uniform(.2, .32); w.add(H.stone(g, (x + g.normal(0, .03), y + level, z + g.normal(0, .03)), (step + .12, tall + .05, g.uniform(.42, .58) - .12 * level), math.pi / 2 - mid + g.normal(0, .1), .16, 0, .04), "rubble", "place/Rooks' Well wall"); level += tall
        if high < .55: u = mid + g.normal(0, .03); q = g.uniform(1.12, 1.25); X, Z = at[0] + r[0] * q * math.cos(u), at[1] + r[1] * q * math.sin(u); w.add(H.stone(g, (X, float(w.ground(X, Z)), Z), g.uniform(.3, .5), None, .2, .1), "rubble", "place/Rooks' Well wall")
    w.place("wall", "Rooks' Well wall", (at[0] + r[0], float(w.ground(at[0] + r[0], at[1])), at[1]), (-1, 0), (12, .9)); w.place("rooks", "Rooks' Well", (at[0], float(w.ground(at[0] + r[0], at[1])), at[1]), (0, 0), (12, 12))

def squint(w):
    top = lambda x, z: w.ground(x, z); pts = [(-90.4, 6.5, top(-90.4, 6.5) - .1, 1.9), (-92.6, 1.4, 9.6, 1.5), (-95.2, -4.2, 11.0, 1.35), (-96.6, -9.4, 12.2, 2.2), (-98.6, -14.6, 13.4, 1.4), (-98.0, -21.0, 14.9, 1.4), (-98.5, -24.6, 16.1, 1.3), (-99.0, -28.4, top(-99.0, -28.4) - .05, 1.4)]; a = Passage([(x, z, y, b, max(3.2, top(x, z) + 2.6 - y)) for x, z, y, b in pts], "slot", 121); hollow(w, "The Squint", [a], .32, "land", tol=.17); walk(w, "The Squint", a.path); w.place("slot", "The Squint", (-96.6, 12.2, -9.4), (0, 1), (1.3, 5))

def chimneys(w):
    top = lambda x, z: w.ground(x, z); pts = [(-130.6, 38.9, 16.5, 1.7), (-133.0, 37.5, 18.2, 1.35), (-136.0, 35.9, 21.0, 1.3), (-139.2, 34.3, 24.4, 2.1), (-142.2, 32.8, 27.4, 1.3), (-145.6, 31.2, 31.4, 1.35), (-147.8, 30.4, top(-147.8, 30.4) - .5, 1.7), (-149.2, 30.6, top(-149.2, 30.6) + .1, 2.2)]; a = Passage([(x, z, y, b, max(3, top(x, z) + 2.4 - y)) for x, z, y, b in pts], "slot", 131, True, 1.6); hollow(w, "Side Chimney", [a], .28, "land", None, treads(a.path, 1.5, a.path.s[-1] - 1, w.rng("chimney"), sink=.9, rise=(.2, .46), wild=1.0), .13); walk(w, "Side Chimney", a.path); w.place("chimney", "Side Chimney", (-133.0, 18.2, 37.5), (.88, .47), (1.3, 4))
    pts = [(63.8, -58.7, top(63.8, -58.7) + .1, 1.2), (62.2, -59.1, top(63, -59) + .5, .95), (60.6, -59.5, top(63, -59) + 3.6, .85), (59.6, -59.8, top(59.6, -59.8) - .2, .9)]; a = Passage([(x, z, y, b, max(3, top(x, z) + 1.8 - y)) for x, z, y, b in pts], "slot", 132, True, 1.4); hollow(w, "Thieves' Chimney", [a], .28, "land", tol=.14); w.place("chimney", "Thieves' Chimney", (62.2, top(63, -59) + .5, -59.1), (1, 0), (.9, 6))

def seat(w, x, z, into, reach=13, deep=4.0):
    X, Z = np.meshgrid(np.arange(x - reach, x + reach + .1, 1.0), np.arange(z - reach, z + reach + .1, 1.0)); X, Z = X.ravel(), Z.ravel(); best = None; main = math.atan2(into[1], into[0]); base = np.array(w.ground(X, Z), float)
    for a in np.radians(np.arange(-60, 61, 20)):
        t = np.array([math.cos(main + a), math.sin(main + a)]); rise = np.min([np.array(w.ground(X + t[0] * deep - t[1] * u, Z + t[1] * deep + t[0] * u), float) for u in (-1.6, 0, 1.6)], 0) - base; flat = np.abs(np.array(w.ground(X - t[0] * 2, Z - t[1] * 2), float) - base); score = np.minimum(rise, 5.5) - .8 * np.maximum(flat - .8, 0) - .04 * np.hypot(X - x, Z - z) - .3 * abs(a); k = int(np.argmax(score)); best = (score[k], np.array([X[k], Z[k]]), t, float(base[k]) - .1, float(rise[k])) if best is None or score[k] > best[0] else best
    print(f"   seat at {best[1].round(1)} toward {best[2].round(2)}, floor {best[3]:.1f}, ground {best[4]:.1f} m higher {deep} m inside"); return best[1:4]

def shelters(w):
    g = w.rng("shelters"); a = Passage([(114.6, 13.6, -1.7, 3.0, 2.2), (116.2, 17.4, -1.75, 5.0, 3.0), (116.8, 22.4, -1.8, 5.6, 3.2), (116.4, 27.0, -1.9, 4.8, 2.8), (115.0, 31.0, -2.1, 2.8, 2.0)], "cave", 141); hollow(w, "The Long Eave", [a], .34, "land", tol=.17); heap(w, "The Long Eave", (114.0, -1.8, 23.4), 9, 3.2, 1.0, g, resting(w, a), True); w.place("shelter", "The Long Eave", (116, -1.75, 22), (-1, 0), (15, 3.2)); walk(w, "The Long Eave", a.path)
    p, t, y = seat(w, -152, 88, (-1, 0)); n = np.array([t[1], -t[0]]); line = [(*(p + t * a + n * u), y + v, b, h) for a, u, v, b, h in ((-1.8, .2, -.25, 3.0, 2.5), (1.2, 0, 0, 2.5, 2.2), (4.6, 1.1, .4, 3.4, 2.8), (8.6, 2.3, 1.1, 2.5, 2.2), (12.0, .9, 2.0, 1.4, 1.5))]
    a = Passage(line, "cave", 142); hollow(w, "Cold Breath", [a], .34, "land", tol=.17); walk(w, "Cold Breath", a.path); w.place("cave", "Cold Breath", (float(p[0]), y, float(p[1])), tuple(-t), (2.5, 2.2)); heap(w, "Cold Breath", (float(p[0] + t[0] * 2.2), y, float(p[1] + t[1] * 2.2)), 5, 1.1, .6, g, resting(w, a), True)
    a = Passage([(-57.6, 6.6, .75, 1.7, 1.0), (-60.0, 5.2, .9, 1.4, 1.0), (-63.4, 4.6, 1.0, 1.2, .9), (-67.2, 5.8, 1.15, 1.3, .9), (-70.5, 4.6, 1.3, .8, .8)], "cave", 143); hollow(w, "Cold Mouth", [a], .24, "land", tol=.12); w.place("spring", "Cold Mouth", (-60.0, .9, 5.2), (1, 0), (1.4, 1.0)); heap(w, "Cold Mouth", (-58.8, w.ground(-58.8, 7.6), 7.6), 6, 1.5, .5, g, resting(w, a))

def spring(w):
    if not getattr(R, "SPRING", False): return
    g = w.rng("spring"); a = Passage([(-106.4, -87.2, 22.6, 1.7, 1.15), (-108.2, -87.3, 22.7, 1.75, 1.15), (-110.2, -86.7, 22.9, 1.5, 1.15), (-112.4, -87.3, 23.15, 1.1, 1.0), (-115.2, -86.6, 23.4, .8, .8)], "cave", 144); hollow(w, "Shoulder Spring", [a], .2, "land", tol=.045); w.place("spring", "Shoulder Spring", (-107.2, 22.65, -87.2), (1, 0), (1.7, 1.15)); heap(w, "Shoulder Spring", (-105.2, w.ground(-105.2, -88.6), -88.6), 5, 1.0, .55, g, resting(w, a)); heap(w, "Shoulder Spring", (-105.0, w.ground(-105.0, -85.3), -85.3), 4, .8, .5, g, resting(w, a))

def castle_ditch(w):
    if not getattr(R, "SPRING", False): return
    g = w.rng("castle ditch"); s, x, z, bed, top = R.ditch_line(); tx, tz = np.gradient(x), np.gradient(z); L = np.hypot(tx, tz); tx, tz = tx / L, tz / L
    def at(q, u=0.0): k = int(np.argmin(np.abs(s - q))); return x[k] + tz[k] * u, z[k] - tx[k] * u, bed[k], k
    def block(q, along, across, low, high, chip=0.0):
        cx, cz, y, k = at(q); c = np.array([(a, b, h) for a in along for b in across for h in (low, high)]) + g.uniform(-chip, chip, (8, 3)); return H.Manifold.hull_points(np.array([(cx + tx[k] * a + tz[k] * b, y + h, cz + tz[k] * a - tx[k] * b) for a, b, h in c]))
    for e in (-1, 1):
        r = 2.15
        while r < 5.0:
            long = g.uniform(.42, .78); m = r + long / 2; lean = g.uniform(-.03, .05); w.add(block(m, (-long / 2 + .015, long / 2 - .015), (e * (.49 + lean), e * .8), -.3, g.uniform(.34, .52), .035), "slab", "place/Ditch lining"); r += long
    seat = lambda u, v, y: float(w.ground(u, v))
    for r, u, size in ((6.5, .4, .4), (6.95, -.3, .24), (9.6, .38, .36), (10.2, -.44, .42), (10.45, .1, .2), (11.9, .42, .3), (12.7, -.4, .27)): cx, cz, y, k = at(r, u); w.add(H.stone(g, (cx, y - .03, cz), (size, size * .6, size * .75), None, .2, size * .14, .2), "boulders", "place/Ditch stones")
    slabs(w, "Ditch slabs", (-82.5, -76.65), (.42, .907), 2.8, rows=((.7, 1.4, 1.0), (-.35, .74, .93), (-1.07, .68, .97))); w.place("bridge", "Ditch slabs", (-82.5, w.ground(-81.9, -75.3), -76.65), (.42, .907), (2.8, 2.8))

def cracks(w):
    A, B = np.array([.53, -.848]), np.array([.848, .53])
    for k, (x, z, L, d, wide, deep) in enumerate(((106.8, -50.7, 13, A, .75, 5.6), (109.2, -48.3, 9, A, .5, 4.2), (107.6, -45.9, 7, B, .45, 3.6), (111.6, -47.9, 6, A, .35, 3.0), (103.9, -49.4, 5, A, .5, 3.8))): crack(w, "The Gapes" if k == 0 else f"The Gapes {k + 1}", (np.array([x, z]) - d * L / 2, np.array([x, z]) + d * L / 2), wide, deep, k)
    crack(w, "Crowbar Crack", (np.array([-138.6, -60.6]), np.array([-132.4, -70.6])), 1.0, 5.0); slabs(w, "Crowbar Crack", (-136.95, -63.26), (-.435, -.9))

def slabs(w, name, at, along, long=2.7, thick=.27, rows=((.28, 1.6, 1.0), (-.86, .76, .88))):
    g = w.rng("slabs " + name); d = np.array(along) / np.hypot(*along); n = np.array([d[1], -d[0]]); at = np.array(at)
    for off, wide, share in rows:
        c = at + n * off + d * g.uniform(-.12, .12); L, b = long / 2 * share, wide / 2; seat = lambda s: float(np.median([w.ground(*(c + d * s * e + n * u)) for e in (L - .35, L - .1, L + .05) for u in (-.4, 0, .4)])); lo, hi = seat(-1), seat(1); p = []
        for u, v in ((-1, -.72), (-.93, -1), (-.2, -1.03), (.55, -.98), (1.02, -.8), (.97, .6), (.86, 1), (.1, 1.02), (-.7, .97), (-1.03, .55)):
            u, v = u + g.uniform(-.03, .03), v + g.uniform(-.03, .01); y = lo + (hi - lo) * (u + 1) / 2
            for drop, inset in ((.05, .95), (-.01, 1.0), (.05 - thick, .97)): q = c + d * u * L * inset + n * v * b * inset; p.append((q[0], y + drop + g.uniform(-.008, .008), q[1]))
        w.add(H.Manifold.hull_points(np.array(p)), dict(side="broken", top="slab", bottom="broken"), "place/" + name)

def inside(p, ring): a, b = np.asarray(ring, float), np.roll(np.asarray(ring, float), -1, 0); cross = ((a[:, 1] > p[1]) != (b[:, 1] > p[1])) & (p[0] < (b[:, 0] - a[:, 0]) * (p[1] - a[:, 1]) / np.where(b[:, 1] == a[:, 1], 1e-9, b[:, 1] - a[:, 1]) + a[:, 0]); return bool(cross.sum() % 2)

def edge(p, line, closed=True): a = np.asarray(line, float)[:, :2]; b = np.roll(a, -1, 0) if closed else a[1:]; a = a if closed else a[:-1]; d = b - a; t = np.clip(((p - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-9), 0, 1); return float(np.hypot(*(a + d * t[:, None] - p).T).min())

def tussock(g, x, z, y, r, tall):
    from world import loft
    n = 10; turn = g.uniform(0, 6.283); a = turn + (np.arange(n) + g.uniform(-.2, .2, n)) * 2 * math.pi / n; lean = g.normal(0, .1, 2) * tall; wild = g.uniform(.84, 1.16, n) * np.where(np.arange(n) % 2, 1.1, .88); rings = []
    for up, wide in ((-.3, 1.0), (.04, 1.06), (.42, .93), (.76, .66), (.96, .26)): R1 = r * wide * (1 + (wild - 1) * min(1, 1.3 - up)) * g.uniform(.94, 1.06, n); rings.append([(x + lean[0] * max(up, 0) + R1[k] * math.cos(a[k]), y + tall * up + (g.uniform(-.05, .05) * tall if up > .3 else 0), z + lean[1] * max(up, 0) + R1[k] * math.sin(a[k])) for k in range(n)][::-1])
    return loft(rings)

def tuft(g, leaves):
    from manifold3d import Manifold
    out = []
    for k in range(leaves):
        a = k * 2.39996 + g.normal(0, .25); r = .1 * g.uniform(.1, 1); way, side = np.array([math.cos(a), 0, math.sin(a)]), np.array([-math.sin(a), 0, math.cos(a)]); far = g.uniform(.2, .4); high = g.uniform(.1, .26) * (1.35 - 1.6 * far); foot = way * r + [0, -.05, 0]; top = way * (r + far * .5) + [0, high, 0]; tip = way * (r + far) + [0, high - g.uniform(.1, .26), 0] + side * g.normal(0, .05); b = g.uniform(.007, .012)
        out += [Manifold.hull_points(np.array([foot + side * b, foot - side * b, foot - way * b, top + side * b, top - side * b, top - [0, b, 0]])), Manifold.hull_points(np.array([top + side * b, top - side * b, top - [0, b, 0], tip]))]
    return Manifold.batch_boolean(out, OpType.Add)

def rush(g, stems):
    from manifold3d import Manifold
    out = []
    for _ in range(stems):
        a, r = g.uniform(0, 6.283), .16 * g.uniform(0, 1) ** .7; tall = g.uniform(.45, .95); out_ = (.06 + r * 1.1) * g.uniform(.6, 1.5); foot = np.array([r * math.cos(a), -.08, r * math.sin(a)]); way = np.array([math.cos(a + g.normal(0, .4)), 0, math.sin(a + g.normal(0, .4))]); mid = foot + way * out_ * .32 + [0, tall * .55, 0]; tip = foot + way * out_ + [0, tall, 0]; k = g.uniform(0, 2); ring = lambda c, b: [c + b * np.array([math.cos(k + q * 2.094), 0, math.sin(k + q * 2.094)]) for q in range(3)]
        out += [Manifold.hull_points(np.array(ring(foot, .009) + ring(mid, .007))), Manifold.hull_points(np.array(ring(mid, .007) + [tip]))]
    return Manifold.batch_boolean(out, OpType.Add)

def moss(w):
    import json, world
    listing = json.load(open(world.ROOT + "/water.json"))
    for bog in listing.get("bogs", []):
        g = w.rng("moss"); pool = next(q["outline"] for q in listing["still"] if q["at"] == bog["at"]); soft, firm, half = bog["soft"], bog["firm"], bog["firm_width"] / 2; lo, hi = np.min(soft, 0) - .3, np.max(soft, 0) + .3; put, stand, crown = [], [[], [], []], [[], [], []]; firm = [q[:2] for q in firm]
        for _ in range(2600):
            q = g.uniform(lo, hi); wet = inside(q, pool); d = edge(q, pool) * (-1 if wet else 1)
            if not (wet or inside(q, soft)) or d < -.75 or edge(q, firm, False) < half + .25 or g.uniform() > (.2 if d < -.2 else .8 if d < 1.3 else .22): continue
            r = float(np.clip(g.lognormal(-1.63, .3), .11, .34)) * (1.12 if d < 1.3 else .85)
            if any(math.hypot(q[0] - a, q[1] - b) < (r + c) * (1.25 if d < .8 else 1.9) for a, b, c in put): continue
            put.append((*q, r)); y = min(w.ground(q[0] + a * r * .7, q[1] + b * r * .7) for a, b in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1))); tall = float(np.clip(r * g.uniform(.8, 1.5), .1, .4)) + (.06 if wet else 0); crown[len(put) % 3].append([float(q[0]), float(y + tall * .93), float(q[1]), float(g.uniform(0, 6.283)), float(g.normal(0, .06)), float(np.clip(r / .21, .7, 1.5))]); w.add(tussock(g, q[0], q[1], y, r, tall), dict(side="brush", top="turf"), "place/" + bog["name"])
        for _ in range(900):
            q = g.uniform(lo, hi); wet = inside(q, pool); d = edge(q, pool) * (-1 if wet else 1)
            if sum(map(len, stand)) >= 64: break
            if not (wet or inside(q, soft)) or not -.55 < d < 2.2 or edge(q, firm, False) < half + .3 or math.sin(q[0] * 1.3 + 1) + math.sin(q[1] * 1.1 + q[0] * .4) < .15 or any(math.hypot(q[0] - a, q[1] - b) < c + .14 for a, b, c in put) or any(math.hypot(q[0] - f[0], q[1] - f[2]) < .3 for s in stand for f in s): continue
            stand[int(g.integers(3))].append([float(q[0]), float(w.ground(*q)), float(q[1]), float(g.uniform(0, 6.283)), float(g.normal(0, .04)), float(g.uniform(.75, 1.15))])
        for k, frames in enumerate(stand):
            if frames: w.copy(f"rush/{k}", rush(np.random.default_rng(311 + k), (22, 28, 34)[k]), "brush", frames)
        for k, frames in enumerate(crown):
            if frames: w.copy(f"sedge/{k}", tuft(np.random.default_rng(331 + k), (30, 34, 38)[k]), "brush", frames)
        w.place("bog", bog["name"], (bog["at"][0], bog["level"], bog["at"][1]), (0, 1), (float(np.ptp(np.array(soft)[:, 0])), float(np.ptp(np.array(soft)[:, 1]))))

def slip(w):
    g = w.rng("slip")
    for _ in range(46): u, v = g.uniform(6, 41), g.normal(0, 7); x, z = 141 - u * .994, 75.5 - u * .112 + v; s = float(np.clip(g.lognormal(-.1, .5), .4, 3.0)) * (1.15 if u > 26 else .85); q = (H.boulder if s > 1.5 else H.stone)(g, (x, w.ground(x, z) - .1, z), s, sink=s * .25); path = np.array([(101, 81), (110, 69), (112, 66), (112, 54), (106, 48)], float); d = np.diff(path, axis=0); t = np.clip((((x, z) - path[:-1]) * d).sum(1) / (d * d).sum(1), 0, 1); clear = np.hypot(*(path[:-1] + t[:, None] * d - (x, z)).T).min() > .8 + .65 * s; clear and w.add(q, "broken" if s > 1.5 else "boulders", "place/The Slip")

def tumble(w):
    import plan
    q = np.array(plan.RAVINE, float); g = w.rng("tumble")
    for k, (x, z, L) in enumerate(getattr(R, "BREAKS", [])):
        i = int(np.argmin(np.hypot(q[:, 0] - x, q[:, 1] - z))); a, b = q[max(i - 1, 0), :2], q[min(i + 1, len(q) - 1), :2]; t = (b - a) / np.hypot(*(b - a)); n = np.array([t[1], -t[0]]); reach = np.arange(1, 9.1, .5); low = float(w.ground(x, z)); rise = {e: np.array([w.ground(x + e * n[0] * r, z + e * n[1] * r) for r in reach]) - low for e in (-1, 1)}; e = max(rise, key=lambda e: rise[e][-5:].mean()); far = float(reach[int(np.argmax(rise[e] > 3.2))]) if (rise[e] > 3.2).any() else 7.5; at = np.array([x, z]) + e * n * (far + .2); scar = Scar((at[0], low + 1.3, at[1]), t, e * n, (2.1 + .12 * L, 4.0 + .5 * (k % 2), 1.5), 340 + k); hollow(w, f"Scar {k + 1}", [scar], .4, "land", tol=.16)
        for j in range(int(2.6 * L)):
            u, v = g.uniform(-L / 2, L / 2), g.triangular(-3.2, e * 1.2, 3.2); s = float(np.clip(g.lognormal(-.25, .5), .4, 2.1)); X, Z = np.array([x, z]) + t * u + n * v
            if w.ground(X, Z) > low + 1.5 + .05 * L: continue
            w.add(H.stone(g, (X, float(min(w.ground(X + d * .3 * s, Z + c * .3 * s) for d, c in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)))), Z), (s, s * g.uniform(.5, .8), s * g.uniform(.6, .95)), None, .22, .3 * .6 * s, .2), "boulders", "place/ravine blocks")
        w.place("blocks", f"Ravine blocks {k + 1}", (x, low, z), tuple(t), (L, 1.4))

def wedge(w):
    g = w.rng("wedge"); st = R.stream("vesper"); i = st.nearest(83.6, -55); w.add(H.boulder(g, (float(st.x[i]), float(st.surface[i]) + 3.4, float(st.z[i])), (5.6, 1.8, 2.8), math.atan2(st.tx[i], st.tz[i]) + .12, 0, .05, 22), "broken", "place/Wedged Stone"); w.place("chockstone", "Wedged Stone", (float(st.x[i]), float(st.surface[i]) + 5.0, float(st.z[i])), (float(st.lx[i]), float(st.lz[i])), (5.0, 1.7))

GOAT = [(70.6, -65.3, 11.0, 4.6, 3.0), (73.9, -65.5, 9.2, 3.8, 2.8), (77.0, -65.1, 6.9, 3.2, 2.4), (79.3, -65.3, 5.1, 2.2, 1.9), (73.6, -80.7, 11.4, 3.8, 2.6), (76.7, -80.9, 9.6, 3.4, 2.3), (79.4, -81.1, 7.7, 2.4, 2.0)]

def goat(w):
    g = w.rng("goat fold"); made = []
    for k, (x, z, top, long, deep) in enumerate(GOAT):
        low = min(w.ground(x + a * long * .45, z + b * deep * .45) for a in (-1, 0, 1) for b in (-1, 0, 1)) - .7; tall = (top - low) * 1.12; turn = g.uniform(.12, .34) * (1 if k % 2 else -1); s = H.boulder(g, (x, low, z + (.35 if k % 2 else -.25)), (long * 1.14, tall, deep * g.uniform(.95, 1.2)), turn, 0, .09, 20); made.append(s); k == 3 or w.add(s, "broken", f"place/Goat Fold block-{k}")
        for _ in range(3 if k < 6 else 2): u, v = g.uniform(-.6, .6) * long, g.choice([-1, 1]) * (deep / 2 + g.uniform(.2, .9)); q = float(np.clip(g.lognormal(-.5, .4), .35, 1.1)); w.add(H.stone(g, (x + u, w.ground(x + u, z + v) - .1, z + v), q, sink=q * .25), "boulders", "place/Goat Fold stones")
    w.place("hide", "Goat Fold", (75.5, w.ground(75.5, -73), -73), (0, 1), (8.5, 12.4)); return made

JOBS = {"goat": goat, "stair": stair, "hall": hall, "secret": secret, "sally": sally, "drift": drift, "lockstone": lockstone, "squint": squint, "chimneys": chimneys, "shelters": shelters, "cracks": cracks, "spring": spring, "ditch": castle_ditch, "banks": banks, "slip": slip, "moss": moss, "tumble": tumble, "force": force, "wedge": wedge, "water-gorge": lambda w: water(w, "gorge"), "water-cleave": lambda w: water(w, "cleave"), "water-pinch": lambda w: water(w, "pinch"), "water-west": lambda w: [water(w, t) for t in ("westfall", "burnfall", "thread")], "water-lantern": lambda w: [water(w, t) for t in ("lantern", "upper")], "water-bar": lambda w: water(w, "bar"), "water-rill": lambda w: water(w, "rill"), "water-alders": lambda w: [water(w, t) for t in ("alders", "bridge foot")], "water-meadow": lambda w: water(w, "meadow"), "water-camp": lambda w: water(w, "camp")}

def after(w):
    box = [i["solid"].bounding_box() for i in w.items]
    for i, b in zip(w.items, box):
        if not i["piece"].endswith(" rim"): continue
        near = [j["solid"] for j, c in zip(w.items, box) if j["op"] == "cut" and not j["piece"].endswith(" bed") and j["piece"] + " rim" != i["piece"] and j["piece"] + " bank rim" != i["piece"] and j["piece"] + " bed rim" != i["piece"] and all(b[k] < c[k + 3] and c[k] < b[k + 3] for k in range(3))]
        if near: i["solid"] = i["solid"] - H.Manifold.batch_boolean(near, H.OpType.Add)

def build(w, only=None):
    first = len(w.items)
    for name, job in JOBS.items():
        if only is None or name in only: job(w)
    if only is None: rest = w.items[:first]; w.items[:first] = []; after(w); w.items[:0] = rest

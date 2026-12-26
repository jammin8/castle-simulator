from forge import *

def samples(ms, n=5000):
    A = []; T = 0
    for m in ms:
        a = np.linalg.norm(np.cross(m.P[m.F[:, 1]] - m.P[m.F[:, 0]], m.P[m.F[:, 2]] - m.P[m.F[:, 0]]), axis=1); A.append(a); T += a.sum()
    rng = np.random.default_rng(1); P, N, K, J, O, E = [], [], [], [], [], []
    for m, a in zip(ms, A):
        k = max(40, int(n * a.sum() / T)); f = rng.choice(len(a), k, p=a / a.sum()); u = rng.random((k, 2)); u = np.where(u.sum(1, keepdims=True) > 1, 1 - u, u); w = np.stack([1 - u.sum(1), u[:, 0], u[:, 1]], 1); F = m.F[f]; c = F[np.arange(k), w.argmax(1)]
        P.append((m.P[F] * w[..., None]).sum(1)); N.append(m.N[c]); K.append(m.mat[c] * 16 + m.tint[c]); J.append(np.take_along_axis(m.J, m.W.argmax(1)[:, None], 1)[c, 0]); O.append(m.ao[c]); E.append(m.wear[c])
    return [np.concatenate(x) for x in (P, N, K, J, O, E)]

def keep(S, k): return [x[k] for x in S]
def mode(v): u, c = np.unique(v, return_counts=True); return u[c.argmax()]
def finish(P, F, S, joints=None, out=None):
    P = np.array(P, float); F = np.array(F, int); n = facing(P, F, np.arange(len(P))); I, D = near(P, S[0], 48); mat, tint, J, ao, wear = [], [], [], [], []
    for i in range(len(P)):
        c = I[i]; g = c[S[1][c] @ n[i] > .1]; g = g if len(g) > 4 else c; k = mode(S[2][g]); mat.append(k // 16); tint.append(k % 16); J.append(mode(S[3][g])); ao.append(S[4][g].mean()); wear.append(S[5][g].mean())
    m = object.__new__(Mesh); z = np.zeros(len(P)); m.P, m.F, m.N, m.UV = P, F, n, np.zeros((len(P), 2)); m.mat, m.tint = np.array(mat), np.array(tint); m.J = np.zeros((len(P), 4), int); m.J[:, 0] = J if joints is None else joints; m.W = np.tile([1., 0, 0, 0], (len(P), 1)); m.ao, m.wear, m.thin, m.loose, m.at = np.array(ao), np.array(wear), z.copy(), z.copy(), z.copy(); return m

def loft(S, centres, axes, sides, front, spin=0.0, slab=None, caps=(True, True), grow=1.0, pct=88, least=.012):
    C = np.array(centres, float); X = unit(np.array(axes, float)); R = []; fit = (np.sqrt(2 * np.pi / (sides * np.sin(2 * np.pi / sides))) if sides > 2 else 1) * grow
    for i, (c, x) in enumerate(zip(C, X)):
        f = unit(np.array(front, float) - x * (x @ np.array(front, float))); g = np.cross(x, f); d = S[0] - c; h = d @ x; w = slab[i] if slab is not None else .05
        for _ in range(4):
            k = np.abs(h) < w
            if k.sum() > sides * 6: break
            w *= 1.6
        q = d[k]; a, b = q @ f, q @ g; ca, cb = (np.percentile(a, 4) + np.percentile(a, 96)) / 2, (np.percentile(b, 4) + np.percentile(b, 96)) / 2; o = c + f * ca + g * cb; a, b = a - ca, b - cb; th = np.arctan2(b, a); r = np.hypot(a, b); all_ = np.percentile(r, pct); ring = []
        for j in range(sides):
            t = spin + j / sides * 2 * np.pi; e = np.abs(np.angle(np.exp(1j * (th - t)))) < np.pi / sides; v = np.percentile(r[e], pct) if e.sum() > 3 else all_ * .8; ring.append(o + (f * np.cos(t) + g * np.sin(t)) * max(v * fit, least))
        R.append(ring)
    P = np.array(R).reshape(-1, 3).tolist(); F = []; n = len(C)
    for i in range(n - 1):
        for j in range(sides): a, b, c, d = i * sides + j, i * sides + (j + 1) % sides, (i + 1) * sides + j, (i + 1) * sides + (j + 1) % sides; F += [(a, b, d), (a, d, c)]
    for on, i, turn in ((caps[0], 0, True), (caps[1], n - 1, False)):
        if on: F += [((i * sides, i * sides + j + 1, i * sides + j) if turn else (i * sides, i * sides + j, i * sides + j + 1)) for j in range(1, sides - 1)]
    m = finish(P, F, S); return m

def sub(m): u, inv = np.unique(m.F, return_inverse=True); q = m.pick(u); q.F = inv.reshape(-1, 3); return q
def side(S, s): return keep(S, S[0][:, 0] * s > 0)
def weapon(ms, level):
    S = samples(ms, 2500); P = S[0]; c = P.mean(0); w, V = np.linalg.eigh(np.cov((P - c).T)); x = V[:, 2]; f = V[:, 1]; h = (P - c) @ x; a, b = h.min(), h.max(); n = 5 if level == 3 else 2; t = np.linspace(a, b, n); C, half = [], (b - a) / n / 2
    if level == 3:
        width = lambda q: np.ptp((P[np.abs(h - q) < half * .5] - c) @ f) if (np.abs(h - q) < half * .5).any() else 0
        g = np.linspace(a, b, 25); wd = np.array([width(q) for q in g]); jump = g[np.abs(np.diff(wd)).argmax()]; t = np.unique(np.concatenate([[a, b, jump - .02, jump + .03], [(a + b) / 2]]).clip(a, b))
    for q in t: k = np.abs(h - q) < half * .4; k = k if k.sum() > 6 else np.abs(h - q) < half; C.append(P[k].mean(0) if k.any() else c + x * q); C[-1] = C[-1] + x * (q - (C[-1] - c) @ x)
    j = mode(S[3]); m = loft(S, C, [x] * len(C), 4 if level == 3 else 2, f, slab=[.03] * len(C), least=.011 if level == 3 else .016, pct=94); m.J[:, 0] = j; return m
def bowed(ms, level):
    S = samples(ms, 2500); S = keep(S, S[2] // 16 != MAT["string"]); P = S[0]; c = P.mean(0); w, V = np.linalg.eigh(np.cov((P - c).T)); x = V[:, 2]; h = (P - c) @ x; C = []
    for q in np.linspace(h.min(), h.max(), 7 if level == 3 else 4): k = np.abs(h - q) < .05; C.append(P[k].mean(0) if k.any() else c + x * q)
    j = mode(S[3]); m = loft(S, C, np.gradient(np.array(C), axis=0), 3, V[:, 1], slab=[.03] * len(C), least=.013 if level == 3 else .018); m.J[:, 0] = j; return m
def shield(ms, level):
    S = samples(ms, 3000); P = S[0]; c = P.mean(0); w, V = np.linalg.eigh(np.cov((P - c).T)); z = V[:, 0]; hand = V[:, 2]; g = np.cross(z, hand); d = P - c; wood = S[2] % 16 == TINT["device"]; z = z if S[1][wood].mean(0) @ z > 0 else -z; g = np.cross(z, hand); a, b, h = d @ hand, d @ g, d @ z; n = 8 if level == 3 else 4; th = np.arctan2(b, a); r = np.hypot(a, b); T = []; fit = np.sqrt(2 * np.pi / (n * np.sin(2 * np.pi / n)))
    for j in range(n):
        t = (j + .5) / n * 2 * np.pi; e = np.abs(np.angle(np.exp(1j * (th - t)))) < np.pi / n * .7; rr = np.percentile(r[e], 97); k = e & (r > rr * .8); T.append(c + (hand * np.cos(t) + g * np.sin(t)) * rr * fit * .98 + z * np.median(h[k]))
    k = r < .12; mid = c + z * np.percentile(h[wood], 85); front = T + [mid] ; F = [(n, j, (j + 1) % n) for j in range(n)]; m = finish(front, F, S); m.N = unit(np.concatenate([[z * .8 + unit(p - c) * .5 for p in T], [z]])); f = np.cross(m.P[m.F[0][1]] - m.P[m.F[0][0]], m.P[m.F[0][2]] - m.P[m.F[0][0]]) @ z
    if f < 0: m.F = m.F[:, ::-1]
    m.mat[:], m.tint[:] = mode(S[2][wood]) // 16, TINT["device"]
    m.thin[:n] = np.where(np.arange(n) < n * .4, 1.0, 0)
    if level == 4: m.J[:, 0] = mode(S[3]); m.F = np.array([(0, 1, 2), (0, 2, 3)]) if f > 0 else np.array([(2, 1, 0), (3, 2, 0)]); return m.pick(np.arange(4)) if False else sub(m)
    b = m.copy(); b.F = b.F[:, ::-1]; b.N = -b.N; b.P = b.P - z * .02; b.tint[:] = 0; b.ao[:] = .6; q = join([m, b]); q.J[:, 0] = mode(S[3]); return q
def banner(ms, level):
    S = samples(ms, 4000); flag = keep(S, S[2] % 16 == TINT["device"]); P = flag[0]; w, V = np.linalg.eigh(np.cov((P - P.mean(0)).T)); x, y = V[:, 2], V[:, 1]; d = P - P.mean(0); nu, nv = (4, 3) if level == 3 else (2, 2); a, b = d @ x, d @ y; Q = []; F = []
    for i in np.linspace(0, 1, nu):
        for j in np.linspace(0, 1, nv): u, v = a.min() + np.ptp(a) * i, b.min() + np.ptp(b) * j; k = np.hypot(a - u, b - v).argsort()[:12]; Q.append(P[k].mean(0) * .4 + (P.mean(0) + x * u + y * v) * .6)
    for i in range(nu - 1):
        for j in range(nv - 1): p, q, r, s = i * nv + j, i * nv + j + 1, (i + 1) * nv + j, (i + 1) * nv + j + 1; F += [(p, q, s), (p, s, r)]
    m = finish(Q, F, flag); b2 = m.copy(); b2.F = b2.F[:, ::-1]; b2.N = -b2.N; pole = [keep(S, S[2] % 16 != TINT["device"])]; O = pole[0]; p = O[0]; c = p.mean(0); w, V = np.linalg.eigh(np.cov((p - c).T)); ax = V[:, 2]
    for r_ in (.12, .05, .035): q = p - c; k = np.linalg.norm(q - (q @ ax)[:, None] * ax, axis=1) < r_; k = k if k.sum() > 60 else np.ones(len(p), bool); c = p[k].mean(0); w, V = np.linalg.eigh(np.cov((p[k] - c).T)); ax = V[:, 2]
    O = keep(O, k); h = (O[0] - c) @ ax
    t = loft(O, [c + ax * h.min(), c + ax * h.max()], [ax, ax], 3, V[:, 1], slab=[.3, .3], least=.014); r = join([m, b2, t]); r.J[:, 0] = mode(S[3]); return r

VIEWS = [np.array([np.cos(a), 0, np.sin(a)]) for a in np.linspace(0, np.pi, 5)[:-1]]
def shadow(m, k=26000):
    a = m.P[m.F]; w = np.linalg.norm(np.cross(a[:, 1] - a[:, 0], a[:, 2] - a[:, 0]), axis=1)
    if w.sum() < 1e-9: return 1e-9
    rng = np.random.default_rng(3); f = rng.choice(len(w), k, p=w / w.sum()); u = rng.random((k, 2)); u = np.where(u.sum(1, keepdims=True) > 1, 1 - u, u); q = a[f]; P = q[:, 0] + (q[:, 1] - q[:, 0]) * u[:, :1] + (q[:, 2] - q[:, 0]) * u[:, 1:]; c = max(.006, np.sqrt(w.sum() / k) * 1.3)
    return sum(len(np.unique(np.floor(np.stack([P @ v, P[:, 1]], 1) / c).astype(np.int64) @ np.array([1, 100003]))) for v in VIEWS) * c * c
def fitted(make, src, lo=.80, hi=1.30):
    want = shadow(src); g = 1.0
    for _ in range(3):
        m = make(g); r = np.sqrt(want / max(shadow(m), 1e-9)) ** 1.6; g = float(np.clip(g * r, lo, hi))
    return make(g)

def shell(S, J, level, grow, tight=.72):
    n = 6 if level == 3 else 4; P = S[0]; z0 = J[5][2] + .01; x, z = P[:, 0], P[:, 2] - z0; th = np.arctan2(x, z); r = np.hypot(x, z); top = np.percentile(P[:, 1], 99.7); full = np.percentile(r, 80); fit = np.sqrt(2 * np.pi / (n * np.sin(2 * np.pi / n))) * grow; ends, need = [], []
    for j in range(n):
        t = j / n * 2 * np.pi; off = np.angle(np.exp(1j * (th - t))); e = np.abs(off) < np.pi / n * .9; bins = np.floor(off / .09).astype(int); y = P[:, 1]; lows = [np.percentile(y[e & (bins == q)], 4) for q in np.unique(bins[e]) if (e & (bins == q)).sum() > 3]; ends.append(np.median(lows) if len(lows) > 2 else np.nan)
    seen = [v for v in ends if np.isfinite(v)]; high = max(seen); crown = top - (top - high) * .30; low, mid, cap = [], [], []
    for j in range(n):
        t = j / n * 2 * np.pi; e = np.abs(np.angle(np.exp(1j * (th - t)))) < np.pi / n; d = np.array([np.sin(t), 0, np.cos(t)]); y, q = P[e, 1], r[e]; a = min(ends[j] if np.isfinite(ends[j]) else high, crown - .03)
        def w(v, pc=72):
            if len(q) < 8: return full * .85 * fit
            k = np.abs(y - v) < .02; k = k if k.sum() > 5 else np.abs(y - v).argsort()[:8]; return np.percentile(q[k], pc) * fit
        h = a + (crown - a) * .5; low.append(d * w(a + .008) + [0, a, z0]); mid.append(d * w(h) + [0, h, z0]); cap.append(d * w(crown) + [0, crown, z0])
    R = [low, mid, cap] if level == 3 else [low, cap]; k = np.hypot(P[:, 0], P[:, 2] - z0) < full * .5; Q = np.concatenate([np.array(R).reshape(-1, 3), [[0, np.percentile(P[k, 1], 92) if k.sum() > 20 else top, z0]]]); F = []; i = (len(R) - 1) * n; F += [(i + j, i + (j + 1) % n, len(Q) - 1) for j in range(n)]
    for i in range(len(R) - 1):
        for j in range(n): a, b, c, d = i * n + j, i * n + (j + 1) % n, (i + 1) * n + j, (i + 1) * n + (j + 1) % n; F += [(a, b, d), (a, d, c)]
    m = finish(Q, F, S); m.J[:, 0] = 5; return m

def cowl(S, J, level, grow, u):
    n = (8, 6, 4)[level - 2]; P = S[0]; z0 = J[5][2] + .01; x, z = P[:, 0], P[:, 2] - z0; th = np.arctan2(x, z); r = np.hypot(x, z); y = P[:, 1]; top = np.percentile(y, 99.7); fit = np.sqrt(2 * np.pi / (n * np.sin(2 * np.pi / n))) * grow; lo = np.percentile(y, 2); neck = J[4][1] + .015 * u; brow = neck + (top - neck) * .60; crown = neck + (top - neck) * .87
    ys = [lo, neck, brow, crown] if level == 3 else [lo, brow, crown] if level == 4 else [lo, (lo + neck) / 2, neck, brow, crown, neck + (top - neck) * .96]; Q = []
    for i, v in enumerate(ys):
        for j in range(n):
            t = (j + .5) / n * 2 * np.pi; e = (np.abs(np.angle(np.exp(1j * (th - t)))) < np.pi / n) & (np.abs(y - v) < .022); q = r[e] if e.sum() > 6 else r[np.abs(y - v) < .022]; R = np.percentile(q, 72) * fit if len(q) else .10 * u; Q.append([np.sin(t) * R, v, z0 + np.cos(t) * R])
    Q.append([0, top, z0 + np.median(z[y > np.percentile(y, 98)])]); F = []; k = len(ys)
    for i in range(k - 1):
        for j in range(n):
            if level < 4 and i == 4 - level and j == n - 1: continue
            a, b, c, d = i * n + j, i * n + (j + 1) % n, (i + 1) * n + j, (i + 1) * n + (j + 1) % n; F += [(a, b, d), (a, d, c)]
    F += [((k - 1) * n + j, (k - 1) * n + (j + 1) % n, len(Q) - 1) for j in range(n)]; m = finish(Q, F, S); m.J[:, 0] = 5; m.J[:n * (4 - max(level, 3) if level > 2 else 2), 0] = 3; m.J[:n, 0] = 3; return m
def torso(m, J, level, s):
    hi = level == 3; S = samples([m], 9000); core = keep(S, np.abs(S[0][:, 0]) < abs(J[7][0]) * 1.12); low, top = np.percentile(core[0][:, 1], .5), J[4][1] + .015; ys = [low, J[0][1] - .02, J[1][1] + .02, J[3][1] - .03, J[7][1] - .005, top] if hi else [low, J[1][1], J[7][1] - .03]; n = 6 if hi else 4; sl = [.05] * len(ys); sl[0] = .04; sl[-1] = .03
    return fitted(lambda g: loft(core, [(0, y, 0) for y in ys], [(0, 1, 0)] * len(ys), n, (0, 0, 1), np.pi / n, sl, pct=78, grow=.97 * g), m, .92, 1.15)
def cloak(m, J, level, s):
    hi = level == 3; c = samples([m], 5000); P = c[0]; lo, up = np.percentile(P[:, 1], 1), np.percentile(P[:, 1], 98); rows, cols = (3, 4) if hi else (2, 3); Q, F, out = [], [], []
    for i in np.linspace(0, 1, rows):
        y = up + (lo - up) * i; q = P[np.abs(P[:, 1] - y) < .07]
        if len(q) < 12: q = P[np.abs(P[:, 1] - y).argsort()[:60]]
        back = q[:, 2] < np.percentile(q[:, 2], 80); a0, a1 = np.percentile(q[back, 0], [2, 98])
        for u in np.linspace(a0, a1, cols): z = q[back][np.abs(q[back, 0] - u).argsort()[:14], 2]; Q.append((u, y, np.percentile(z, 25)))
    for i in range(rows - 1):
        for j in range(cols - 1): p, q, r, t = i * cols + j, i * cols + j + 1, (i + 1) * cols + j, (i + 1) * cols + j + 1; F += [(p, q, t), (p, t, r)]
    a = finish(Q, F, c)
    if a.N[:, 2].mean() > 0: a.F = a.F[:, ::-1]; a.N = -a.N
    b = a.copy(); b.F = b.F[:, ::-1]; b.N = -b.N; b.ao[:] = b.ao * .55; a.P[:, 2] -= .012; out = [a, b]; ring = keep(c, P[:, 1] > J[3][1] - .02)
    if len(ring[0]) > 300: n = 6 if hi else 3; y1 = np.percentile(ring[0][:, 1], 99); out.append(loft(ring, [(0, J[7][1] - .03 * s, 0), (0, y1, 0)], [(0, 1, 0)] * 2, n, (0, 0, 1), np.pi / n, [.04, .03], pct=76, grow=.95))
    return join(out)
def arms(m, J, level, s):
    hi = level == 3; A = samples([m], 9000); out = []
    for sd, a in ((1, 7), (-1, 11)):
        q = side(A, sd); d1, d2 = unit(J[a + 1] - J[a]), unit(J[a + 2] - J[a + 1]); hand = np.percentile((q[0] - J[a + 2]) @ d2, 98); pts = [J[a] - d1 * .01, J[a + 1], J[a + 2] - d2 * .02, J[a + 2] + d2 * hand * .92] if hi else [J[a], J[a + 1], J[a + 2] + d2 * hand * .7]; ax = [d1, d1 + d2, d2, d2] if hi else [d1, d1 + d2, d2]; n = 4 if hi else 3
        t = fitted(lambda g: loft(q, pts, ax, n, (0, 0, 1), np.pi / 4 if hi else 0, [.04] * len(pts), pct=74, grow=.94 * g), half(m, sd)); t.J[:, 0] = np.repeat([a, a + 1, a + 2, a + 2] if hi else [a, a + 1, a + 2], n); out.append(t)
    return join(out)
def half(m, sd): return carve(m, m.P[m.F].mean(1)[:, 0] * sd > 0)
def legs(ms, J, level, s):
    hi = level == 3; L = samples([ms], 7000); out = []; x = (0, 1, 0)
    for sd, l in ((1, 14), (-1, 18)):
        q = side(L, sd); hip, kn, an = J[l], J[l + 1], J[l + 2]; shin = keep(q, q[0][:, 2] < an[2] + .10 * s + .02); foot = keep(q, q[0][:, 1] < an[1] + .03); zf, zb = np.percentile(foot[0][:, 2], 99), np.percentile(foot[0][:, 2], 1); y0 = foot[0][:, 1].min(); n = 4 if hi else 3
        pts = [hip * .72 + kn * .28, kn + [0, .03, 0], kn * .55 + an * .45, an + [0, .02, 0]] if hi else [hip * .6 + kn * .4, kn, an]; jn = [l, l, l + 1, l + 1] if hi else [l, l + 1, l + 1]
        def make(g):
            m = loft(shin, pts, [x] * len(pts), n, (0, 0, 1), np.pi / 4 if hi else 0, [.05] * len(pts), pct=78, grow=g); m.J[:, 0] = np.repeat(jn, n)
            if not hi: m.P[-3:, 1] = y0; m.P[-3, 2] = zf * .8; m.J[-3:, 0] = l + 2; return m
            w = np.percentile(np.abs(foot[0][:, 0] - an[0]), 90); y1 = an[1] + .03; X = an[0]
            P = [(X - w, y0, zb), (X + w, y0, zb), (X + w * .9, y0, zf), (X - w * .9, y0, zf), (X - w * .8, y1, zb + .01), (X + w * .8, y1, zb + .01), (X + w * .7, y0 + (y1 - y0) * .42, zf - .01), (X - w * .7, y0 + (y1 - y0) * .42, zf - .01)]; F = [(4, 6, 5), (4, 7, 6), (0, 5, 1), (0, 4, 5), (1, 6, 2), (1, 5, 6), (2, 7, 3), (2, 6, 7), (3, 4, 0), (3, 7, 4)]
            f = finish(P, F, foot); f.J[:, 0] = l + 2; return join([m, f])
        h = half(ms, sd); c = h.P[h.F].mean(1)[:, 1]; out.append(fitted(make, carve(h, c < pts[0][1])))
    return join(out)
def head(m, J, level, s):
    hi = level == 3; n = 6 if hi else 4; H = samples([m], 6000); H = keep(H, H[0][:, 1] > J[4][1] - .02); y1 = np.percentile(H[0][:, 1], 99.7); y0 = J[4][1]; e = y1 - y0; ys = [y0, y0 + e * .30, y0 + e * .66, y1 - e * .03] if hi else [y0 + e * .12, y1 - e * .22]
    def make(g): q = loft(H, [(0, y, J[5][2]) for y in ys], [(0, 1, 0)] * len(ys), n, (0, 0, 1), np.pi / n, [.025] * (len(ys) - 1) + [.02], caps=(False, True), pct=84, grow=.96 * g); q.J[:, 0] = 5; k = .45 if hi else .2; q.P[-n:] = q.P[-n:] * (1 - k) + q.P[-n:].mean(0) * k; return q
    return fitted(make, carve(m, m.P[m.F].mean(1)[:, 1] > ys[0]), .90, 1.12)
def beard(m, J, level, s):
    if level == 4: return None
    S = samples([m], 2500); y = S[0][:, 1]; a, b = np.percentile(y, 3), np.percentile(y, 88); ys = [a, (a + b) / 2, b] if level == 3 else [a, b]; n = 4 if level == 3 else 3; h = (b - a) / len(ys)
    if b - a < .015: return None
    t = fitted(lambda g: loft(S, [(0, v, S[0][:, 2].mean()) for v in ys], [(0, 1, 0)] * len(ys), n, (0, 0, 1), np.pi / 4 if n == 4 else 0, [max(.008, h * .3)] * len(ys), caps=(True, False), pct=80, grow=.9 * g, least=.006), m, .7, 1.2); t.J[:, 0] = 5; return t
def pads(m, J, level, s):
    if level == 4: return None
    out = []
    for sd, a in ((1, 7), (-1, 11)):
        h = half(m, sd)
        if len(h.F) < 8: continue
        S = samples([h], 2500); d = unit(J[a + 1] - J[a]); t = (S[0] - J[a]) @ d; lo, hi = np.percentile(t, [6, 95]); q = fitted(lambda g: loft(S, [J[a] + d * lo, J[a] + d * (lo + hi) / 2, J[a] + d * hi], [d] * 3, 4, (0, 0, 1), np.pi / 4, [.03] * 3, caps=(True, False), pct=80, grow=g), h); q.J[:, 0] = mode(S[3]); out.append(q)
    return join(out) if out else None
def pack_(m, J, level, s):
    if level == 4: return None
    S = samples([m], 2500); P = S[0]; c = P.mean(0); w, V = np.linalg.eigh(np.cov((P - c).T)); x = V[:, 2]; h = (P - c) @ x; a, b = np.percentile(h, [3, 97]); n = 5 if level == 3 else 3; q = fitted(lambda g: loft(S, [c + x * a, c + x * b], [x, x], n, V[:, 1], slab=[(b - a) * .22] * 2, pct=84, grow=g), m); q.J[:, 0] = mode(S[3]); return q

def coarse(name, m, people, level):
    J = rest(people); s = J[0][1] / .955; kind = name.split("/")[-1].split("-")[0]
    if level == 4 and "hair-under" in name: return None
    if name.endswith(("/helm-8", "/helm-9")): S = samples([m], 5000); return fitted(lambda g: cowl(S, J, level, g, s), m, .9, 1.12)
    if kind in ("helm", "hair"): S = samples([m], 5000); return fitted(lambda g: shell(S, J, level, g), m, .9, 1.15)
    if kind == "weapon": return banner([m], level) if m.tint.max() == TINT["device"] else weapon([m], level)
    if kind == "off": return shield([m], level) if (m.tint == TINT["device"]).any() else bowed([m], level) if (m.mat == MAT["string"]).any() else weapon([m], level)
    return dict(torso=torso, cloak=cloak, arms=arms, legs=legs, head=head, beard=beard, shoulder=pads, back=pack_)[kind](m, J, level, s)

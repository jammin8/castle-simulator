from wardrobe import *

def bvh(ms):
    P, F, at = [], [], 0
    for m in ms: P += m.P.tolist(); F += (m.F + at).tolist(); at += len(m.P)
    return BVHTree.FromPolygons([Vector(p) for p in P], [tuple(f) for f in F])
def bodytree(name, joints, side=False):
    if name not in TR:
        k = BW[BF][:, :, joints].sum(2).mean(1) > .5
        if side: k &= MEN[BF][:, :, 0].mean(1) > 0
        TR[name] = BVHTree.FromPolygons([Vector(p) for p in MEN], [tuple(dict.fromkeys(f)) for f in BF[k].tolist()])
    return TR[name]
def nearest(tree, P):
    S = P.shape; O, N = np.zeros((P.size // 3, 3)), np.zeros((P.size // 3, 3))
    for i, p in enumerate(P.reshape(-1, 3)): h = tree.find_nearest(Vector(p)); O[i], N[i] = h[0], h[1]
    return O.reshape(S), N.reshape(S)

def settle(Q, wrap, cinch=.016, pad=.011, top=(1.25, 1.44), hold=.85, waist=1.045):
    t = bodytree("torso", [0, 1, 2, 3, 4, 6, 10, 7, 11, 14, 18]); B, N = nearest(t, Q); y = Q[..., 1:2]
    w = smooth(top[0], top[1], y) * hold; Q = Q * (1 - w) + (B + N * pad) * w
    if cinch:
        w = np.exp(-((y - waist) / .030) ** 2); G = B + N * cinch; G[..., 1] = Q[..., 1]; Q = Q * (1 - w) + G * w
    a = np.maximum(0, .7 * pad - ((Q - B) * N).sum(-1, keepdims=True)) * smooth(.92, 1.0, y); Q = Q + N * a
    return relax(Q, .5, .5, wrap)

def raglan(Q, pad=.010, cuff=True, blend=.32):
    SH, EL, WR = [rest("men")[i] for i in (7, 8, 9)]; t = bodytree("limb", [6, 7, 8, 9, 3, 2, 10], False); n, nu = Q.shape[:2]; c = Q.mean(1); extra = 5
    a1, a2 = unit(EL - SH), unit(WR - EL); l1 = np.linalg.norm(EL - SH); far_ = l1 + (c[-1] - EL) @ a2 if (c[-1] - EL) @ a2 > 0 else (c[-1] - SH) @ a1
    f = np.array([0, 0, 1.]); g = unit(np.cross(a1, f)); g = g if g[1] > 0 else -g; d0 = unit(Q[4:30].mean(0) - Q[4:30].mean((0, 1)) - a1 * ((Q[4:30].mean(0) - Q[4:30].mean((0, 1))) @ a1)[:, None]); ang = np.arctan2(d0 @ g, d0 @ f); turn = np.sign(np.sum(np.sin(np.diff(ang)))); ang = ang[0] + turn * np.arange(nu) / nu * 2 * np.pi
    d = np.cos(ang)[:, None] * f + np.sin(ang)[:, None] * g; up, front = np.sin(ang), np.cos(ang); S = np.concatenate([np.linspace(-.050, 0, extra, endpoint=False), np.linspace(0, far_, n)]); C, R = [], []
    for s in S:
        k = smooth(l1 - .05, l1 + .05, s); o = SH + a1 * s if s < l1 else EL + a2 * (s - l1); o = o - unit(a1 + a2) * 0; C.append(o); r = np.zeros(nu)
        for i in range(nu): h = t.ray_cast(Vector(o), Vector(d[i]), .16); r[i] = min(h[3] if h[0] else .16, .058 + .012 * smooth(.10, .0, s) if s < l1 else .055)
        R.append(r)
    R = relax(np.array(R)[..., None], 2.2, 2.0, True)[..., 0] * .95; s = S[:, None]; q = s / l1; under = np.clip(-up, 0, 1); hang = smooth(.0, .06, s) * smooth(far_, far_ - .05, s)
    ease = pad * .75 + hang * (under * (.013 + .010 * np.exp(-((s - l1 * .45) / .10) ** 2)) + .004) * (1 if cuff else .75)
    mid = np.exp(-((s - l1) / .055) ** 2); fold = mid * .0085 * np.sin(s * 118 + 1.6 * front + .7 * np.sin(2 * ang)) * (.45 + .55 * np.clip(front * .8 + .2, 0, 1)); fold += .0050 * np.sin(3 * ang + s * 34 + 1.2 * np.sin(s * 19)) * hang * (1 - .6 * mid) + .0055 * np.sin(s * 112 + 2.2 * np.sin(ang + .8) + 2) * smooth(l1 + .05, l1 + .12, s) * hang + .0060 * np.exp(-((s - .045) / .035) ** 2) * np.sin(s * 110 + 2.5 * up) * np.clip(front * .7 - up * .5, 0, 1)
    if not cuff: fold = fold * .55
    lip = -.013 * smooth(.036, .004, s) - .008 * smooth(.0, -.045, s) - (.004 * smooth(far_ - .03, far_, s) if cuff else 0)
    return np.array(C)[:, None] + (R + ease + fold + lip)[..., None] * d, extra

def shoulders(Q, w, pad=.010, neck=1.0, last=15):
    t = bodytree("cape", [2, 3, 4, 6, 7, 10, 11]); Q = Q.copy(); nu = Q.shape[1]; u = np.arctan2(relax(Q, 0, 3, w)[last, :, 0], relax(Q, 0, 3, w)[last, :, 2] - .02); sn, cs = np.sin(u), np.cos(u); a = np.stack([sn * .080 * neck, 1.488 - .030 * np.clip(cs, 0, 1) + .006 * np.clip(-cs, 0, 1), cs * .080 * neck - .010], 1); b = Q[last]; side = np.abs(sn) ** 3
    for j in range(last):
        v = j / last; g = a * (1 - v) + b * v; bow = np.sin(np.pi * v ** .8); g = g + np.stack([np.sign(sn) * side * .060 * bow, (.030 * side + .012) * bow, .020 * cs * (1 - side) * bow], 1); B, N = nearest(t, g); fold = .0026 * np.sin(9 * u + 5 * v) * bow; X = B + N * (pad + fold)[:, None] ; k = smooth(.45, 1, v); Q[j] = X * (1 - k) + (b * v + X * (1 - v)) * k
    T = relax(Q[:last + 9], 1.8, .8, w); Q[1:last + 6] = T[1:last + 6]; return Q
def mantle_(Q, pad=.030, top=.58):
    t = bodytree("cape", [2, 3, 4, 6, 7, 10, 11]); Q = Q.copy(); n = len(Q); h = int(top * n); neck = Q[h - 1].copy(); u = np.arctan2(neck[:, 0], neck[:, 2] - neck[:, 2].mean()); sn, cs = np.sin(u), np.cos(u); side = np.abs(sn) ** 1.6
    tip = np.stack([sn * .222 + np.sign(sn) * side * .050, 1.366 - .045 * np.clip(cs, 0, 1) ** 2 - .030 * np.clip(-cs, 0, 1) ** 2 - .030 * side + .014 * np.cos(5 * u + 1), cs * .135 + .006], 1); G = []
    for j in range(h, n):
        s = (j - h + 1) / (n - h); g = neck * (1 - s) + tip * s; g = g + np.stack([np.sign(sn) * side * .040, .045 * side + .012, .020 * cs * (1 - side)], 1) * np.sin(np.pi * s ** .9)[..., None]; B, N = nearest(t, g); G.append(B + N * (.020 + (pad + .002 - .020) * smooth(0, .12, s) + .017 * side * smooth(.45, .9, s) + .016 * np.sin(np.pi * np.clip(s * 1.15, 0, 1)) * np.abs(sn))[:, None])
    G = relax(np.array(G), 2.4, 2.6, True); s = ((np.arange(h, n) - h + 1) / (n - h))[:, None]; far_ = np.maximum.accumulate(np.hypot(G[..., 0], G[..., 2]), 0); r = np.hypot(G[..., 0], G[..., 2]); k = 1 + (far_ / np.maximum(r, .03) - 1) * smooth(.45, .8, s) * .8; G[..., 0] *= k; G[..., 2] *= k
    out = unit(np.stack([sn, 0 * u, cs], 1))[None]; fold = (np.sin(7 * u + 1.2 * np.sin(2 * u) + .8 * s) * .55 + np.sin(12 * u - 2 * s + 1) * .30) * smooth(.10, .9, s) * .019 + .009 * smooth(.2, 1, s); G = G + out * fold[..., None]; e = smooth(0, .22, s)[..., None]; Q[h:] = (neck[None] + (Q[h:] - Q[h - 1:h])* .5) * (1 - e) + G * e; T = relax(Q[h - 5:h + 5], 1.0, .4, True); Q[h - 4:h + 4] = T[1:9]; return Q
def chest(Q, w, pull=.62, pad=.013):
    t = bodytree("torso", [0, 1, 2, 3, 4, 6, 10, 7, 11, 14, 18]); y = Q[..., 1:2]; fine = Q - relax(Q, 3, 3, w); S = relax(Q, 3, 3, w); B, N = nearest(t, S); k = pull * smooth(1.09, 1.16, y) * smooth(1.40, 1.33, y); G = relax(B + N * pad, 3, 3, w); G[..., 1] = S[..., 1]; return S * (1 - k) + G * k + fine
def over(item, inner, gap=.007, reach=.06, soft=.035):
    t = bvh([i.level(0) if not isinstance(i, Mesh) else i for i in inner]); sheet = isinstance(item, Sheet)
    P = item.Q.reshape(-1, 3) if sheet else item.m.P; D = gridnormal(relax(item.Q, 2, 2, item.wrap), item.wrap).reshape(-1, 3) * item.out if sheet else unit(nearest(bodytree("all", list(range(24))), P)[1])
    need = np.zeros(len(P))
    for i, (p, d) in enumerate(zip(P, D)):
        h = t.ray_cast(Vector(p + d * reach), Vector(-d), reach + gap)
        if h[0] is not None: need[i] = reach - h[3] + gap
    if sheet:
        g = need.reshape(item.Q.shape[:2] + (1,)); w = item.wrap; k = g.copy()
        for a in range(-4, 5):
            for b in range(-4, 5):
                s = np.roll(g, a, 1) if w else np.take(g, np.clip(np.arange(g.shape[1]) - a, 0, g.shape[1] - 1), 1); s = np.take(s, np.clip(np.arange(g.shape[0]) - b, 0, g.shape[0] - 1), 0); k = np.maximum(k, s)
        k = np.maximum(relax(k, 2, 2, w), g); item.Q = item.Q + D.reshape(item.Q.shape) * k
    else:
        I, _ = near(P, P, min(24, len(P) - 1)); q = np.maximum(need, need[I].max(1) * .9) if len(P) > 30 else np.full(len(P), need.max())
        for _ in range(2): q = np.maximum(q[I].mean(1), need)
        item.m.P = P + D * q[:, None]
    return item
def stack(items, gap=.007):
    done = []
    for i in items:
        if done and not getattr(i, "loose_fit", False): over(i, done, gap)
        done.append(i)
    return items

def hide(ms, big, shells, reach=.045, back=.012):
    out = []
    for i, m in enumerate(ms):
        for sh in shells[i + 1:]:
            if sh: k = ~((m.P[m.F][..., 1] > sh[0]) & (m.P[m.F][..., 1] < sh[1])).all(1); m = carve(m, k)
        rest_ = [q for q, b in zip(ms[i + 1:], big[i + 1:]) if b and len(q.F) > 30]
        if not rest_ or len(m.F) < 12: out.append(m); continue
        t = bvh(rest_); c = np.zeros(len(m.P), bool)
        for k, (p, n) in enumerate(zip(m.P, m.N)):
            s = p - n * back; h = t.ray_cast(Vector(s), Vector(n), reach + back); c[k] = h[0] is not None
        key = np.unique(np.round(m.P * 5e4).astype(np.int64), axis=0, return_inverse=True)[1].ravel(); show = np.zeros(key.max() + 1, bool)
        f = ~c[m.F].all(1); show[key[m.F[f]].ravel()] = True; keep = show[key[m.F]].any(1)
        if keep.all(): out.append(m); continue
        if not keep.any(): continue
        F = m.F[keep]; u, inv = np.unique(F, return_inverse=True); q = m.pick(u); q.F = inv.reshape(-1, 3); out.append(q)
    return out

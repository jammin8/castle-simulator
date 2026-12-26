import json, numpy as np
from scipy.spatial import cKDTree
def stations(water):
    o = []
    for n, s in water["streams"].items():
        a = np.array([[p["x"], p["z"], p["surface"], p["left"], p["right"]] for p in s["points"]], float); d = np.gradient(a[:, :2], axis=0) if len(a) > 1 else np.zeros((1, 2)); d /= np.hypot(*d.T)[:, None] + 1e-9; use = np.zeros(len(a), bool); use[1:-1] = np.abs(a[:-2, 2] - a[2:, 2]) <= 1.2; o += [(n, i, *a[i], *d[i], use[i], min(a[max(0, i - 1):i + 2, 2])) for i in range(len(a))]
    return np.array([q[0] for q in o]), np.array([q[1:] for q in o], float)
def depth(P, T, st, wide=21):
    k = np.linspace(0, 1, wide)[None, :]; off = -st[:, 4:5] + k * (st[:, 4:5] + st[:, 5:6]); sx, sz = st[:, 1:2] - st[:, 7:8] * off, st[:, 2:3] + st[:, 6:7] * off; q = np.c_[sx.ravel(), sz.ravel()]; top = np.repeat(st[:, 3], wide) + .02; v = P[T]; c = (v.min(1) + v.max(1))[:, [0, 2]] / 2; r = np.hypot(*(v.max(1) - v.min(1))[:, [0, 2]].T) / 2 + .01; near = cKDTree(st[:, 1:3]).query(c, distance_upper_bound=12)[0] < r + 3; f = np.flatnonzero(near); hits = cKDTree(q).query_ball_point(c[f], r[f], workers=8); n = np.array([len(h) for h in hits]); tri = np.repeat(f, n); pt = np.concatenate([np.array(h, int) for h in hits if h]); a, b, c = P[T[tri, 0]], P[T[tri, 1]], P[T[tri, 2]]; x, z = q[pt].T; ar = (b[:, 0] - a[:, 0]) * (c[:, 2] - a[:, 2]) - (b[:, 2] - a[:, 2]) * (c[:, 0] - a[:, 0]); s = np.where(np.abs(ar) < 1e-12, 1e-12, ar); u = ((x - a[:, 0]) * (c[:, 2] - a[:, 2]) - (z - a[:, 2]) * (c[:, 0] - a[:, 0])) / s; w = ((b[:, 0] - a[:, 0]) * (z - a[:, 2]) - (b[:, 2] - a[:, 2]) * (x - a[:, 0])) / s; m = (u >= -1e-9) & (w >= -1e-9) & (u + w <= 1 + 1e-9) & (np.abs(ar) > 1e-10); y = (a[:, 1] + u * (b[:, 1] - a[:, 1]) + w * (c[:, 1] - a[:, 1]))[m]; pt, up = pt[m], (ar < 0)[m]
    high = np.zeros(len(q)); above = y > top[pt]; np.add.at(high, pt[above], np.where(up[above], 1, -1)); low = np.full(len(q), -1e9); np.maximum.at(low, pt[~above], y[~above]); d = np.where(high > .5, 0, np.clip(top - .02 - low, 0, 50)); return d.reshape(-1, wide).max(1)
def split(P, Q, K, G, long):
    n = 1 << 32; a, b = Q, np.roll(Q, -1, 1); u, I, c = np.unique((np.minimum(a, b) * n + np.maximum(a, b)).ravel(), return_inverse=True, return_counts=True); I = I.reshape(-1, 3); E = np.c_[u // n, u % n]; mark = long(P[E[:, 0]], P[E[:, 1]]) & (c == 2); w = np.flatnonzero(mark); mid = np.full(len(E), -1); mid[w] = len(P) + np.arange(len(w)); P = np.r_[P, (P[E[w, 0]] + P[E[w, 1]]) / 2]; M = mid[I]; cnt = (M >= 0).sum(1); out, kf, gf = [Q[cnt == 0]], [K[cnt == 0]], [G[cnt == 0]]
    o = np.flatnonzero(cnt == 1); r = np.argmax(M[o] >= 0, 1); A, B, C, X = Q[o, r], Q[o, (r + 1) % 3], Q[o, (r + 2) % 3], M[o, r]; out += [np.c_[A, X, C], np.c_[X, B, C]]
    t = np.flatnonzero(cnt == 2); r = np.argmax(M[t] < 0, 1); A, B, C = Q[t, r], Q[t, (r + 1) % 3], Q[t, (r + 2) % 3]; X, Y = M[t, (r + 1) % 3], M[t, (r + 2) % 3]; out += [np.c_[X, C, Y], np.c_[A, B, X], np.c_[A, X, Y]]
    e = np.flatnonzero(cnt == 3); A, B, C = Q[e].T; X, Y, Z = M[e].T; out += [np.c_[A, X, Z], np.c_[X, B, Y], np.c_[Z, Y, C], np.c_[X, Y, Z]]
    for q, m in ((o, 2), (t, 3), (e, 4)): kf += [K[q]] * m; gf += [G[q]] * m
    return P, np.concatenate(out), np.concatenate(kf), np.concatenate(gf), len(w)
def lines(st):
    a, b = st[:-1], st[1:]; m = b[:, 0] == a[:, 0] + 1; return a[m], b[m]
def aim(st, x, z, dry, reach):
    a, b = st[:-1], st[1:]; m = (b[:, 0] == a[:, 0] + 1) & (dry[:-1] | dry[1:]); a, b = a[m], b[m]; mid = (a[:, 1:3] + b[:, 1:3]) / 2; best, y, wide = np.full(len(x), 9.), np.zeros(len(x)), np.zeros(len(x)); d, i = cKDTree(mid).query(np.c_[x, z], k=min(5, len(mid)), distance_upper_bound=reach + .3); d, i = d.reshape(len(x), -1), i.reshape(len(x), -1)
    for k in range(d.shape[1]):
        g = np.flatnonzero(np.isfinite(d[:, k])); j = i[g, k]; p, q = a[j, 1:3], b[j, 1:3]; u = q - p; t = np.clip(((np.c_[x[g], z[g]] - p) * u).sum(1) / ((u * u).sum(1) + 1e-12), 0, 1); e = np.hypot(*(np.c_[x[g], z[g]] - p - u * t[:, None]).T); v = e < best[g]; best[g[v]] = e[v]; y[g[v]] = np.minimum(a[j, 9] * (1 - t) + b[j, 9] * t, a[j, 3] * (1 - t) + b[j, 3] * t)[v]
    return best, y
def thread(P, T, K, G, water, say=print):
    P, T, K, G = P.copy(), T.copy(), K.copy(), G.copy(); names, st = stations(water); inn = (np.abs(st[:, 1]) < 255) & (st[:, 2] > -311) & (st[:, 2] < 263.5); use = (st[:, 8] > 0) & inn; before = depth(P, T, st); dry = use & (before < .05); say("stations", int(use.sum()), "dry before", int(dry.sum())); ever = np.zeros(len(st), bool); most = 0.; rock = set()
    for turn in range(7):
        ever |= dry; t = cKDTree(st[ever, 1:3]); c = P[T]; mn, mx = c.min(1)[:, [0, 2]], c.max(1)[:, [0, 2]]; r = np.hypot(*(mx - mn).T) / 2; f = t.query((mn + mx) / 2, distance_upper_bound=8)[0] < r + .8; f = np.flatnonzero(f); rest = np.ones(len(T), bool); rest[f] = False; Q, k, g = T[f], K[f], G[f]; n0 = len(P)
        def long(a, b): m = (a + b) / 2; d = np.minimum(np.minimum(aim(st, m[:, 0], m[:, 2], ever, .4)[0], aim(st, a[:, 0], a[:, 2], ever, .4)[0]), aim(st, b[:, 0], b[:, 2], ever, .4)[0]); return (np.hypot(*(a - b)[:, [0, 2]].T) > (.15 if turn < 4 else .1)) & (d < .3)
        P, Q, k, g, n = split(P, Q, k, g, long); T, K, G = np.r_[T[rest], Q], np.r_[K[rest], k], np.r_[G[rest], g]; v = np.unique(Q); d, y = aim(st, P[v, 0], P[v, 2], ever, .4); low = y - .12 + np.maximum(0, d - .13) * 2.2; m = (d < .30) & (P[v, 1] > low) & (P[v, 1] < y + 1.3); most = max(most, (P[v, 1] - low)[m].max(initial=0)); P[v[m], 1] = low[m]; now = depth(P, T, st); dry = use & (now < .05); say("thread turn", turn, "split", n, "lowered", int(m.sum()), "most %.2f" % most, "dry", int(dry.sum()), flush=True)
        if not dry.any(): break
    left = [(str(names[i]), round(float(st[i, 1]), 2), round(float(st[i, 2]), 2), round(float(now[i]), 3)) for i in np.flatnonzero(dry)]; say("still dry", left); return P, T, K, G, st, ever
def banks(P, T, K, G, water, spots, say=print):
    names, st = stations(water); P, T, K, G = P.copy(), T.copy(), K.copy(), G.copy()
    near = np.zeros(len(st), bool)
    for n, x, z, r in spots: near |= (names == n) & (np.hypot(st[:, 1] - x, st[:, 2] - z) < r)
    s = st[near]; t = cKDTree(st[:, 1:3]); ts = cKDTree(s[:, 1:3]); id_ = np.flatnonzero(near)
    def side(x, z): d, i = t.query(np.c_[x, z]); a = st[i]; e = np.abs(-(x - a[:, 1]) * a[:, 7] + (z - a[:, 2]) * a[:, 6]); along = np.abs((x - a[:, 1]) * a[:, 6] + (z - a[:, 2]) * a[:, 7]); return np.where(near[i] & (along < .5), e - a[:, 4], 9), a[:, 3]
    for turn in range(4):
        c = P[T]; mn, mx = c.min(1)[:, [0, 2]], c.max(1)[:, [0, 2]]; f = np.flatnonzero(ts.query((mn + mx) / 2, distance_upper_bound=9)[0] < np.hypot(*(mx - mn).T) / 2 + 2); rest = np.ones(len(T), bool); rest[f] = False
        def long(a, b): m = (a + b) / 2; return (np.hypot(*(a - b)[:, [0, 2]].T) > .2) & (np.abs(side(m[:, 0], m[:, 2])[0] - .2) < .5)
        P, Q, k, g, n = split(P, T[f], K[f], G[f], long); T, K, G = np.r_[T[rest], Q], np.r_[K[rest], k], np.r_[G[rest], g]
    v = np.unique(Q); d, y = side(P[v, 0], P[v, 2]); low = y + .14 - np.maximum(0, d - .45) * 1.2; m = (d > .04) & (d < .8) & (P[v, 1] < low) & (P[v, 1] > y - 2.5); P[v[m], 1] = low[m]; say("banks: vertices raised", int(m.sum()), "most over the old", round(float((low - y)[m].max(initial=0)), 2)); return P, T, K, G

import numpy as np
from scipy import ndimage as nd
from relief15 import S, ease, ROCK
def load(path):
    V = np.fromfile(path, "u1"); n, t = [int(v) for v in np.frombuffer(V[4:12].tobytes(), "<u4")]; a = 12 + 24 * n; b = a + 12 * t; return np.frombuffer(V[12:a].tobytes(), "<f8").reshape(-1, 3).copy(), np.frombuffer(V[a:b].tobytes(), "<i4").reshape(-1, 3).astype(np.int64), V[b:b + t].copy(), np.frombuffer(V[b + t:b + 5 * t].tobytes(), "<i4").copy()
def store(path, P, T, K, G):
    with open(path, "wb") as f: f.write(b"VMSH"); np.array([len(P), len(T)], "<u4").tofile(f); P.astype("<f8").tofile(f); T.astype("<i4").tofile(f); K.astype("u1").tofile(f); G.astype("<i4").tofile(f)
def edges(T, n):
    a, b = T, np.roll(T, -1, 1); lo, hi = np.minimum(a, b), np.maximum(a, b); u, i, c = np.unique((lo * n + hi).ravel(), return_inverse=True, return_counts=True); return np.c_[u // n, u % n], i.reshape(-1, 3), c
def open_(l, H, P, T, K, G, wide=False):
    c = P[T].mean(1); m = 2.0; x0, x1, z0, z1 = l.box; inn = (c[:, 0] > x0 + m) & (c[:, 0] < x1 - m) & (c[:, 2] > z0 + m) & (c[:, 2] < z1 - m) & (K < 18) & (G == 0); f = np.flatnonzero(inn); t = T[f]; n = np.cross(P[t[:, 1]] - P[t[:, 0]], P[t[:, 2]] - P[t[:, 0]]); up = n[:, 1] / (np.linalg.norm(n, axis=1) + 1e-30); c = c[f]; off = np.minimum(*[np.abs(l.at(q, c[:, 0], c[:, 2]) - c[:, 1]) for q in (nd.maximum_filter(l.h00, 3), l.h00)]); i, j = np.clip(((c[:, 2] - l.z0) / l.s).round().astype(int), 0, l.nz - 1), np.clip(((c[:, 0] - l.x0) / l.s).round().astype(int), 0, l.nx - 1); wide_face = nd.binary_dilation(H["face"], iterations=2)
    ok = ((up > .04) | (l.at(H["rock"], c[:, 0], c[:, 2]) > 4)) & (off < np.where(l.at(H["rock"], c[:, 0], c[:, 2]) > 2, 3.5, .6)) & ~(np.isin(K[f], ROCK) & wide_face[i, j]) & ~H["face"][i, j]; soft = np.zeros(len(T), bool); soft[f[ok]] = True
    return (soft, f[~ok & (off < 4)]) if wide else soft
def stuck(l, H, mesh):
    P, T, K, G = load(mesh); soft, f = open_(l, H, P, T, K, G, True); f = f[l.at(H["rock"], *P[T[f]].mean(1)[:, [0, 2]].T) > .6]; q = P[T[f]]; q = np.concatenate([q.reshape(-1, 3), q.mean(1), (q[:, 0] + q[:, 1]) / 2, (q[:, 1] + q[:, 2]) / 2, (q[:, 2] + q[:, 0]) / 2]); a = np.ones(l.shape, bool); i, j = ((q[:, 2] - l.z[0]) / S).round().astype(int), ((q[:, 0] - l.x[0]) / S).round().astype(int); m = (i >= 0) & (j >= 0) & (i < l.shape[0]) & (j < l.shape[1]); a[i[m], j[m]] = False
    return 1 - ease(.35, 2.6, nd.distance_transform_edt(a) * S) if m.any() else np.zeros(l.shape)
class Top:
    def __init__(s, l, h, base, k, ruts, h0): s.l, s.h, s.k, s.r, s.h0, s.e = l, h, k, ruts, h0, h - base
    def bi(s, a, x, z): return s.l.at(a, x, z)
    def __call__(s, x, z): return s.bi(s.h, x, z) + s.r(x, z)
def rework(l, H, h, base, ruts, mesh, near=(.25, 8), mid=(.5, 20), wide=.9, tol=(.02, .045, .10), spare=(.008, .018, .04), say=lambda *a: print(*a, flush=True)):
    P, T, K, G = load(mesh); hk = H["k"] * (1 - np.clip(1.6 * nd.gaussian_filter(ruts.near.astype(float), 1.5), 0, 1)); n0 = len(T); top = Top(l, h, base, hk, ruts, l.h0); soft = open_(l, H, P, T, K, G)
    bad = np.zeros(len(P), bool); bad[T[~soft].ravel()] = True; v = np.unique(T[soft]); v = v[~bad[v]]; old = P[v, 1].copy(); k = l.at(hk, P[v, 0], P[v, 2]); extra = l.at(h - base, P[v, 0], P[v, 2]) + ruts(P[v, 0], P[v, 2]); P[v, 1] = old * k + (l.at(h, P[v, 0], P[v, 2]) - l.at(h - base, P[v, 0], P[v, 2]) - k * l.at(l.h00, P[v, 0], P[v, 2])) + extra; size = np.where(H["men"] < near[1], near[0], np.where(H["men"] < mid[1], mid[0], wide)); size = nd.gaussian_filter(size, 1 / S); allow = np.interp(size, (near[0], mid[0], wide), tol); say("soft triangles", int(soft.sum()), "moved points", len(v), "most", np.abs(P[v, 1] - old).max().round(2), "at", P[v[np.abs(P[v, 1] - old).argmax()]].round(1)); moved = np.zeros(len(P), bool); moved[v] = True
    lift = np.zeros(len(P)); F = np.flatnonzero(soft); Q = T[F]; KF, GF = K[F], G[F]; rest = np.flatnonzero(~soft)
    want = lambda x, z: top(x, z)
    own = want(P[:, 0], P[:, 2])
    E, I, c1 = edges(Q, 1 << 32); frozen = np.zeros(len(P), bool); frozen[E[c1 == 1].ravel()] = True
    for turn in range(7):
        E, I, c1 = edges(Q, 1 << 32); ice = c1 == 1; a, b = P[E[:, 0]], P[E[:, 1]]; L = np.linalg.norm(a - b, axis=1); mx = (a + b) / 2; s = l.at(size, mx[:, 0], mx[:, 2]); al = l.at(allow, mx[:, 0], mx[:, 2]); err = np.zeros(len(E))
        for f in (.25, .5, .75): q = a + (b - a) * f; err = np.maximum(err, np.abs(want(q[:, 0], q[:, 2]) - own[E[:, 0]] * (1 - f) - own[E[:, 1]] * f))
        kk = l.at(hk, mx[:, 0], mx[:, 2]); rr = np.abs(ruts(mx[:, 0], mx[:, 2])) + np.abs(ruts(a[:, 0], a[:, 2])) + np.abs(ruts(b[:, 0], b[:, 2])) > .012; err = np.where((kk > .95) & ~rr & (np.abs(l.at(top.e, mx[:, 0], mx[:, 2])) < .01), 0, err); floor = np.where(rr, .105, s); mark = ~ice & (err > np.where(rr, .012, al)) & (L > floor * 1.42); ar = np.linalg.norm(np.cross(P[Q[:, 1]] - P[Q[:, 0]], P[Q[:, 2]] - P[Q[:, 0]]), axis=1) / L[I].max(1); thick = np.zeros(len(E)); np.maximum.at(thick, I.ravel(), np.repeat(ar, 3)); mark &= thick > .42 * floor
        if mark.sum() < 40: break
        TL = L[I]; big = np.argmax(TL, 1)
        for _ in range(12):
            has = mark[I].any(1); need = I[np.arange(len(Q)), big][has]; need = need[~ice[need]]; new = need[~mark[need]]
            if not len(new): break
            mark[new] = True
        mid_id = np.full(len(E), -1); w = np.flatnonzero(mark); mid_id[w] = len(P) + np.arange(len(w)); pm = mx[w].copy(); km = l.at(hk, pm[:, 0], pm[:, 2]); rest_ = (P[E[w, 0], 1] - own[E[w, 0]] + P[E[w, 1], 1] - own[E[w, 1]]) / 2; yn = want(pm[:, 0], pm[:, 2]); pm[:, 1] = yn + rest_ * ease(0, .3, np.maximum(km, l.at(H["k"], pm[:, 0], pm[:, 2]) * (np.abs(rest_) > .15))); own = np.r_[own, yn]; P = np.r_[P, pm]; M = mid_id[I]; cnt = (M >= 0).sum(1); out, kf, gf = [Q[cnt == 0]], [KF[cnt == 0]], [GF[cnt == 0]]
        one = np.flatnonzero(cnt == 1); r = np.argmax(M[one] >= 0, 1); A, B, C, X = Q[one, r], Q[one, (r + 1) % 3], Q[one, (r + 2) % 3], M[one, r]; out += [np.c_[A, X, C], np.c_[X, B, C]]
        two = np.flatnonzero(cnt == 2); r = np.argmax(M[two] < 0, 1); A, B, C = Q[two, r], Q[two, (r + 1) % 3], Q[two, (r + 2) % 3]; X, Y = M[two, (r + 1) % 3], M[two, (r + 2) % 3]; d1, d2 = np.linalg.norm(P[A] - P[X], axis=1), np.linalg.norm(P[B] - P[Y], axis=1); g = (d1 < d2)[:, None]; out += [np.c_[X, C, Y], np.where(g, np.c_[A, B, X], np.c_[A, B, Y]), np.where(g, np.c_[A, X, Y], np.c_[B, X, Y])]
        tri = np.flatnonzero(cnt == 3); A, B, C = Q[tri].T; X, Y, Z = M[tri].T; out += [np.c_[A, X, Z], np.c_[X, B, Y], np.c_[Z, Y, C], np.c_[X, Y, Z]]
        for q, m_ in ((one, 2), (two, 3), (tri, 4)): kf += [KF[q]] * m_; gf += [GF[q]] * m_
        Q, KF, GF = np.concatenate(out), np.concatenate(kf), np.concatenate(gf); n1 = int((cnt == 0).sum()); q, kf, gf = flips(P, Q[n1:], KF[n1:], GF[n1:], want, frozen, 3, own); Q[n1:], KF[n1:], GF[n1:] = q, kf, gf; say(round(__import__("time").perf_counter(), 1), "turn", turn, "split", len(w), "triangles", len(Q))
    fz = np.r_[frozen, np.zeros(len(P) - len(frozen), bool)]; u = np.unique(Q); u = u[ruts.near[np.clip(((P[u, 2] - l.z[0]) / S).round().astype(int), 0, l.shape[0] - 1), np.clip(((P[u, 0] - l.x[0]) / S).round().astype(int), 0, l.shape[1] - 1)] & ~fz[u]]
    if len(u):
        dx, dz = ruts.snap(P[u, 0], P[u, 2]); D = np.zeros((len(P), 2)); D[u] = np.c_[dx, dz]; turn_ = lambda p: (p[:, 1, 0] - p[:, 0, 0]) * (p[:, 2, 1] - p[:, 0, 1]) - (p[:, 1, 1] - p[:, 0, 1]) * (p[:, 2, 0] - p[:, 0, 0]); f = np.flatnonzero((D[Q] != 0).any((1, 2))); A0 = P[:, [0, 2]]; t0 = turn_(A0[Q[f]])
        for _ in range(12):
            bad_ = turn_((A0 + D)[Q[f]]) * np.sign(t0) < .22 * np.abs(t0)
            if not bad_.any(): break
            D[np.unique(Q[f[bad_]])] *= .5
        if bad_.any(): D[np.unique(Q[f[bad_]])] = 0
        rest_ = P[u, 1] - own[u]; P[u, 0] += D[u, 0]; P[u, 2] += D[u, 1]; own[u] = want(P[u, 0], P[u, 2]); P[u, 1] = own[u] + rest_
    Q, KF, GF = flips(P, Q, KF, GF, want, frozen, 4, own); n1 = len(Q); Q, KF, GF = thin(l, P, Q, KF, GF, want, frozen, ruts, size, near, mid, spare, own); say("thinned", n1, "->", len(Q)); Q, KF, GF = flips(P, Q, KF, GF, want, frozen, 2, own); T2 = np.r_[T[rest], Q]; K2 = np.r_[K[rest], KF]; G2 = np.r_[G[rest], GF]; e = np.abs(want(P[:, 0], P[:, 2]) - P[:, 1]); u = np.unique(Q); u = u[(l.at(hk, P[u, 0], P[u, 2]) < .5) & (e[u] > .08)]; say("vertices off the surface", len(u), P[u[np.argsort(-e[u])[:6]]].round(1).tolist(), e[u].round(2).max(initial=0)); say("triangles", n0, "->", len(T2)); w = np.zeros(len(P), bool); w[T2] = True; new = np.cumsum(w) - 1; return P[w], new[T2], K2, G2, len(rest)
def thin(l, P, Q, KF, GF, want, frozen, ruts, size, near, mid, spare, own):
    n = len(P); W = 1 << 32; ice = np.r_[frozen, np.zeros(n - len(frozen), bool)]; u = np.unique(Q); i, j = np.clip(((P[u, 2] - l.z[0]) / S).round().astype(int), 0, l.shape[0] - 1), np.clip(((P[u, 0] - l.x[0]) / S).round().astype(int), 0, l.shape[1] - 1); ice[u] |= ruts.near[i, j]; own = own.copy(); own[u] = want(P[u, 0], P[u, 2]); ice[u] |= np.abs(P[u, 1] - own[u]) > .015; sz = np.zeros(n); sz[u] = l.at(size, P[u, 0], P[u, 2]); allow = np.interp(sz, (near[0], mid[0], 1.), spare); most = np.interp(sz, (near[0], mid[0], 1.), (.8, 1.3, 2.2))
    a, b = Q.ravel(), np.roll(Q, -1, 1).ravel(); ku, first = np.unique(np.r_[Q[:, 0], Q[:, 1], Q[:, 2]], return_counts=True); mean = np.zeros(n); np.add.at(mean, a, own[b]); cnt0 = np.bincount(a, minlength=n); mx, mz = np.bincount(a, P[b, 0], n), np.bincount(a, P[b, 2], n); c = np.maximum(cnt0, 1); gz, gx = np.gradient(np.zeros((2, 2))) if 0 else (0, 0); lap = np.abs(mean / c - want(np.where(cnt0 > 0, mx / c, l.x[0]), np.where(cnt0 > 0, mz / c, l.z[0]))); ice |= lap > 3 * allow; dirty = ~ice; pick, best = np.full(n, -1), np.full(n, np.inf); kc = KF.astype(np.int64) + 1000 * GF.astype(np.int64)
    for turn in range(16):
        m = dirty[Q]; f, e = np.nonzero(m); V, B, C = Q[f, e], Q[f, (e + 1) % 3], Q[f, (e + 2) % 3]; o = np.argsort(V, kind="stable"); V, B, C, kv = V[o], B[o], C[o], kc[f[o]]
        if not len(V): break
        head = np.r_[True, V[1:] != V[:-1]]; vid = V[head]; g = np.cumsum(head) - 1; start = np.flatnonzero(head); cnt = np.diff(np.r_[start, len(V)]); free = (np.minimum.reduceat(kv, start) == np.maximum.reduceat(kv, start)) & (cnt < 10) & (cnt > 3); touch = np.zeros(n, bool); touch[B] = True; a, b = Q.ravel(), np.roll(Q, -1, 1).ravel(); t = touch[a] & touch[b]; keys = np.sort(np.minimum(a[t], b[t]) * W + np.maximum(a[t], b[t])); bst = np.full(len(vid), np.inf); pk = np.full(len(vid), -1); xz = lambda p, q, w: (q[:, 0] - p[:, 0]) * (w[:, 2] - p[:, 2]) - (q[:, 2] - p[:, 2]) * (w[:, 0] - p[:, 0]); ls = lambda p, q: ((p - q)[:, [0, 2]] ** 2).sum(1)
        for k in range(9):
            a = np.flatnonzero(free & (cnt > k))
            if not len(a): break
            U = np.full(len(vid), -1); U[a] = B[start[a] + k]; e = np.flatnonzero(U[g] >= 0); e = e[(B[e] != U[g[e]]) & (C[e] != U[g[e]])]; ge = g[e]; u_, b, c, v = U[ge], B[e], C[e], V[e]; pu, pb, pc = P[u_], P[b], P[c]; s = np.sign(xz(P[v], pb, pc)); ar = xz(pu, pb, pc) * s; lb, lc = ls(pu, pb), ls(pu, pc); good = (ar / (np.maximum(np.maximum(lb, lc), ls(pb, pc)) + 1e-12) > .22) & (np.maximum(lb, lc) < most[v] ** 2); num = np.bincount(ge, good, len(vid)); left = np.bincount(ge, minlength=len(vid)); can = (left == cnt - 2) & (num == left) & (U >= 0); h = np.flatnonzero(can[ge]); ub = np.minimum(u_[h], b[h]) * W + np.maximum(u_[h], b[h]); there = keys[np.minimum(np.searchsorted(keys, ub), len(keys) - 1)] == ub; can &= np.bincount(ge[h], there, len(vid)) == 1; h = np.flatnonzero(can[ge])
            if not len(h): continue
            ou, ob, oc, pu, pb, pc = own[u_[h]], own[b[h]], own[c[h]], pu[h], pb[h], pc[h]; er = np.zeros(len(h))
            for wu, wb, wc in ((1 / 3, 1 / 3, 1 / 3), (.5, .5, 0), (.2, .4, .4)): x = pu * wu + pb * wb + pc * wc; er = np.maximum(er, np.abs(want(x[:, 0], x[:, 2]) - ou * wu - ob * wb - oc * wc))
            cost = np.zeros(len(vid)); np.maximum.at(cost, ge[h], er); ok = can & (cost < allow[vid]) & (cost < bst); bst[ok] = cost[ok]; pk[ok] = U[ok]
        pick[vid], best[vid] = pk, bst; dirty[:] = False; live = pick >= 0; cv = np.flatnonzero(live)
        if len(cv) < 300: break
        rank = np.full(n, np.inf); rank[cv] = np.argsort(np.argsort((cv + 7919 * turn) * 2654435761 & 0xffffffff, kind="stable")); f = live[Q].any(1); q = Q[f]; low = rank[q].min(1); pri = np.full(n, np.inf); np.minimum.at(pri, q.ravel(), np.repeat(low, 3)); ring_ok = np.ones(n, bool); r3 = rank[q]; bad = r3 != np.maximum.reduce([pri[q[:, 0]], pri[q[:, 1]], pri[q[:, 2]]])[:, None]; bad |= r3 != np.minimum.reduce([pri[q[:, 0]], pri[q[:, 1]], pri[q[:, 2]]])[:, None]; ring_ok[q[bad]] = False; win = live & ring_ok; to = np.arange(n); to[win] = pick[win]; ch = win[Q].any(1); w = np.unique(Q[ch]); dirty[w] = ~ice[w]; pick[w] = -1; dirty[win] = False; Q = to[Q]; ok = (Q[:, 0] != Q[:, 1]) & (Q[:, 1] != Q[:, 2]) & (Q[:, 2] != Q[:, 0]); Q, KF, GF, kc = Q[ok], KF[ok], GF[ok], kc[ok]; print(round(__import__("time").perf_counter(), 1), "thin", turn, len(cv), int(win.sum()), len(Q), flush=True)
    return Q, KF, GF
def flips(P, Q, KF, GF, want, frozen, turns, Y):
    Q = Q.copy(); memo = {}
    for turn in range(turns):
        n = 1 << 32; a, b = Q, np.roll(Q, -1, 1); key = (np.minimum(a, b) * n + np.maximum(a, b)).ravel(); o = np.argsort(key, kind="stable"); ks = key[o]; p = np.flatnonzero(ks[1:] == ks[:-1]); h1, h2 = o[p], o[p + 1]; f1, f2 = h1 // 3, h2 // 3; e1, e2 = h1 % 3, h2 % 3; A, B, C, D = Q[f1, e1], Q[f1, (e1 + 1) % 3], Q[f1, (e1 + 2) % 3], Q[f2, (e2 + 2) % 3]; ok = (KF[f1] == KF[f2]) & (GF[f1] == GF[f2]) & (Q[f2, e2] == B); pa, pb, pc, pd = P[A], P[B], P[C], P[D]
        xz = lambda u, v, w: (v[:, 0] - u[:, 0]) * (w[:, 2] - u[:, 2]) - (v[:, 2] - u[:, 2]) * (w[:, 0] - u[:, 0]); s = np.sign(xz(pa, pb, pc)); n1, n2 = xz(pa, pd, pc) * s, xz(pd, pb, pc) * s; o1, o2 = xz(pa, pb, pc) * s, xz(pb, pa, pd) * s; ls = lambda u, v: ((u - v)[:, [0, 2]] ** 2).sum(1); q = lambda ar, u, v, w: ar / (np.maximum(np.maximum(ls(u, v), ls(v, w)), ls(w, u)) + 1e-12); qo = np.minimum(q(o1, pa, pb, pc), q(o2, pb, pa, pd)); qn = np.minimum(q(n1, pa, pd, pc), q(n2, pd, pb, pc)); ok &= (n1 > 1e-6) & (n2 > 1e-6) & (qn > .16)
        c = np.flatnonzero(ok); m1, m2 = (pa[c] + pb[c]) / 2, (pc[c] + pd[c]) / 2; er1, er2 = np.zeros(len(c)), np.zeros(len(c))
        for f in (.3, .5, .7): g1, g2 = pa[c] + (pb[c] - pa[c]) * f, pc[c] + (pd[c] - pc[c]) * f; er1 += np.abs(want(g1[:, 0], g1[:, 2]) - Y[A[c]] * (1 - f) - Y[B[c]] * f); er2 += np.abs(want(g2[:, 0], g2[:, 2]) - Y[C[c]] * (1 - f) - Y[D[c]] * f)
        gain = (er1 - er2) / 3 + .012 * (np.minimum(qn[c], .5) - np.minimum(qo[c], .5)); g = gain > .003; c, gain = c[g], gain[g]
        if not len(c): break
        best = np.zeros(len(Q)); np.maximum.at(best, f1[c], gain); np.maximum.at(best, f2[c], gain); w = c[(best[f1[c]] == gain) & (best[f2[c]] == gain)]; ek = np.minimum(C[w], D[w]) * n + np.maximum(C[w], D[w]); _, u = np.unique(ek, return_index=True); w = w[u]; ek = ek[u]; j = np.searchsorted(ks, ek); there = ks[np.minimum(j, len(ks) - 1)] == ek; fz = np.r_[frozen, np.zeros(max(0, len(P) - len(frozen)), bool)]; ice = fz[C[w]] & fz[D[w]]; w = w[~there & ~ice]
        cnt = np.zeros(len(Q), int); np.add.at(cnt, f1[w], 1); np.add.at(cnt, f2[w], 1); w = w[(cnt[f1[w]] == 1) & (cnt[f2[w]] == 1)]; Q[f1[w]] = np.c_[A[w], D[w], C[w]]; Q[f2[w]] = np.c_[D[w], B[w], C[w]]
    return Q, KF, GF
def sound(T):
    a, b = T.ravel(), np.roll(T, -1, 1).ravel(); n = 1 << 32; f = np.sort(a * n + b); g = np.sort(b * n + a); return int((f != g).sum()) if len(f) == len(g) else -1, int((f[1:] == f[:-1]).sum())

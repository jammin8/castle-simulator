import os
import numpy as np
from scipy import ndimage as nd
import crag_body as B
num = lambda k, d: float(os.environ.get(k, d))
span = lambda k, d: tuple(float(t) for t in os.environ.get(k, d).split(","))


def keep_(name, a):
    if os.environ.get("DUMP"): np.save(os.path.join(os.environ["DUMP"], name), a.astype(np.float16))


def cuts(g, lo, hi, a, b, wild=3.0):
    l = [lo - g.uniform(.2, 1) * a]
    while l[-1] < hi + 1: l.append(l[-1] + float(np.clip(np.exp(g.normal(np.log(np.sqrt(a * b)), np.log(b / a) / wild)), a, b)))
    return np.array(l, np.float32)


def mixed(g, lo, hi, big, small):
    l = [lo - g.uniform(0, 1) * small[1]]; n = int(g.integers(0, 3))
    while l[-1] < hi + 1: w = g.uniform(*big) if n == 0 else g.uniform(*small); n = int(g.integers(2, 5)) if n == 0 else n - 1; l.append(l[-1] + float(w))
    return np.array(l, np.float32)


def bundles(g, lo, hi, quiet, thin):
    l = [lo - g.uniform(0, 1) * quiet[1]]; group = [0]
    while l[-1] < hi + 1:
        l.append(l[-1] + float(g.uniform(*quiet))); group.append(group[-1] + 1)
        for _ in range(int(g.integers(1, 4))): l.append(l[-1] + float(g.uniform(*thin))); group.append(group[-1])
    return np.array(l, np.float32), np.array(group)


def lump(g, shape, v, gap):
    k = v / gap * 2.2; r = nd.gaussian_filter(g.normal(size=tuple(int(n * k) + 5 for n in shape)), .8).astype(np.float32); r /= r.std()
    return nd.zoom(r, [n / q for n, q in zip(shape, r.shape)], order=1)


def slopes(S): return [np.gradient(nd.gaussian_filter(S.astype(np.float32), 2.0), axis=k).ravel() for k in range(3)]


def masses(g, q, S, M, packs, e1, e2, v, slab):
    Q = [a.ravel() for a in q]; s = S.ravel(); n1, n2 = len(e1) + 1, len(e2) + 1; near = lambda e, x: np.searchsorted(e, x).astype(np.int64); at = [near(e1, Q[0]), near(packs, Q[1]), near(e2, Q[2])]; np0 = len(packs) + 1; run = np.arange(np0)[:, None, None] * np.ones((1, n1, n2), int); same = g.random(run.shape) < num("TALL", .5)
    for k in range(1, np0): run[k] = np.where(same[k], run[k - 1], k)
    full = lambda a, b, c: (run[b, a, c] * n1 + a) * n2 + c; key = full(*at); total = (len(packs) + 1) * n1 * n2
    order = np.argsort(key, kind="stable"); ks, first = np.unique(key[order], return_index=True); last = np.r_[first[1:], len(order)]; N = slopes(S); mode = np.zeros(total, np.int8); C = np.zeros((total, 4), np.float32); axes = np.array([[1, 0, 0], [-1, 0, 0], [0, 0, 1], [0, 0, -1]], float); lean = {}; flow = {}
    for i, k in enumerate(ks): w = order[first[i]:last[i]]; flow[k % (n1 * n2)] = flow.get(k % (n1 * n2), 0) - M @ np.array([N[c][w].sum() for c in range(3)])
    for i, k in enumerate(ks):
        w = order[first[i]:last[i]]; f = float(s[w].mean()); col = k % (n1 * n2); mode[k] = 1 if f < .05 else 2 if f > .985 else 3
        if mode[k] < 3: continue
        if col not in lean:
            a = B.unit(flow[col] + 1e-9); t = axes[(axes @ a + g.normal(0, .06, 4)).argmax()]; lean[col] = B.unit(a + g.normal(0, .05, 3)) if g.random() < slab else B.unit(t + np.array([0, g.uniform(.03, .25), 0]) + g.normal(0, .1, 3) * [1, 0, 1])
        t = B.unit(lean[col] + g.normal(0, .02, 3)); C[k, :3] = t; C[k, 3] = np.quantile(Q[0][w] * t[0] + Q[1][w] * t[1] + Q[2][w] * t[2], np.clip(f + g.normal(0, .05), .05, .98))
    def value(k, w): c = C[k]; return np.select([mode[k] == 0, mode[k] == 1, mode[k] == 2], [s[w], 0, 1], np.clip((c[:, 3] - Q[0][w] * c[:, 0] - Q[1][w] * c[:, 1] - Q[2][w] * c[:, 2]) / v + .5, 0, 1)).astype(np.float32)
    out = np.empty(len(s), np.float32)
    for a in range(0, len(s), 4000000):
        w = np.arange(a, min(a + 4000000, len(s))); o = value(key[w], w); best = np.full(len(w), 9, np.float32); to = key[w].copy()
        for x, e, j, unit in ((Q[0][w], e1, at[0][w], 0), (Q[2][w], e2, at[2][w], 2), (Q[1][w], packs, at[1][w], 1)):
            lo = np.where(j > 0, x - e[np.maximum(j - 1, 0)], 9); hi = np.where(j < len(e), e[np.minimum(j, len(e) - 1)] - x, 9); d = np.minimum(lo, hi); z = (d < v / 2) & (d < best); b = [k[w][z].copy() for k in at]; b[unit] = np.clip(b[unit] + np.where(lo[z] < hi[z], -1, 1), 0, (n1, np0, n2)[unit] - 1); to[z] = full(*b); best[z] = d[z]
        z = best < v / 2; t = .5 + best[z] / v; o[z] = t * o[z] + (1 - t) * value(to[z], w[z]); out[w] = o
    return out.reshape(S.shape), int((mode == 3).sum()), len(lean)


def outward(S, bed, v, wide):
    f = nd.gaussian_filter(nd.zoom(S.astype(np.float32), .5, order=1, grid_mode=True, mode="nearest"), wide / v / 2); G = [-np.gradient(f, axis=k) for k in range(3)]; G = [nd.zoom(a, [n / k for n, k in zip(S.shape, a.shape)], order=1, grid_mode=True, mode="nearest").astype(np.float32) for a in G]
    along = sum(a * b for a, b in zip(G, bed)); G = [a - along * b for a, b in zip(G, bed)]; r = np.sqrt(sum(a * a for a in G)) + 1e-6; return [a / r for a in G]


def pull(D, way, depth, v):
    out = D.copy(); w = np.flatnonzero((depth > .004) & (D > .001)); i = np.unravel_index(w, D.shape); d = depth.ravel()[w] / v; out.ravel()[w] = np.minimum(D.ravel()[w], nd.map_coordinates(D, [a + d * k.ravel()[w] for a, k in zip(i, way)], order=1, mode="nearest", output=np.float32)); return out


def carve(g, p, S, v, say, start=None, frame=None):
    import crag_grow as G
    bed, face = frame or (B.bed, B.face); face = B.unit(face - bed * (face @ bed)); side = np.cross(bed, face); turn = np.radians(num("TURN", 0)); face, side = face * np.cos(turn) + side * np.sin(turn), side * np.cos(turn) - face * np.sin(turn); M = np.stack([face, bed, side])
    q = [(p[0] * a[0] + p[1] * a[1] + p[2] * a[2]).astype(np.float32) for a in M]; q[1] += num("SWAY", .12) * lump(g, S.shape, v, 14.0); q[0] += .18 * lump(g, S.shape, v, 9.0); q[2] += .18 * lump(g, S.shape, v, 9.0)
    if num("LEANS", 0): c_ = lump(g, S.shape, v, 26.0); q[2] += (num("LEANS", 0) * np.clip(c_, -1.3, 1.3) * (p[1] - float(p[1].mean()))).astype(np.float32); del c_
    packs = cuts(g, q[1].min(), q[1].max(), *span("PACKS", "1.2,5.5"), 2.5); e1 = cuts(g, q[0].min(), q[0].max(), *span("DEEP", "2.5,7"), 2.5); e2 = cuts(g, q[2].min(), q[2].max(), *span("WIDE", "3,11"), 2.2) if not os.environ.get("BIG") else mixed(g, q[2].min(), q[2].max(), span("BIG", "14,20"), span("WIDE", "3,11")); new, n, c = masses(g, q, S, M, packs, e1, e2, v, num("SLAB", .3)) if start is None else (start, 0, 1); say("masses", c, "faces", n, "joints", np.round(e2, 1).tolist())
    keep_("1-mass", new); core = nd.gaussian_filter(sure(S, v, None, True), 1.5); shut = lambda e, x: np.minimum(np.abs(x - e[np.clip(np.searchsorted(e, x) - 1, 0, len(e) - 1)]), np.abs(x - e[np.clip(np.searchsorted(e, x), 0, len(e) - 1)])); rough = .25 * lump(g, S.shape, v, 1.6); cleft = np.full(S.shape, 9, np.float32)
    for e, x, share in ((e1, q[0], num("CLEFT", .5) * .5), (e2, q[2], num("CLEFT", .5))):
        for k in e[g.random(len(e)) < share]:
            deep, half = g.uniform(*span("GULLY", "1.2,3.2")), g.uniform(*span("OPEN", ".35,1.2")); t = np.abs(x - k); cleft = np.minimum(cleft, np.maximum(0, t - half)); new = np.minimum(new, np.clip((core - deep * (1 - t / half) + rough * .4) / v + .5, 0, 1))
    if num("BROKEN", 0):
        slot = np.searchsorted(e2, q[2]); thick_ = np.diff(e2); inside_ = np.bincount(slot[(new > .3) & (new < .7)], minlength=len(e2) + 1); order_ = [k for k in np.argsort(-inside_) if 0 < k < len(e2)]; small_ = [k for k in order_[:6] if thick_[k - 1] < .7 * thick_.max()] or order_[:1]; k = small_[0]; w = slot == k; high_ = float(np.quantile(q[1][w & (new > .3) & (new < .7)], num("BROKEN", 0))); cap = np.clip((core - 3.2 * np.clip((q[1] - high_) / .8 + .1 * rough, 0, 1)) / v + .5, 0, 1); new = np.where(w, np.minimum(new, cap), new).astype(np.float32); say("broken off", k, round(high_, 1))
    keep_("2-cleft", new); way = outward(S, bed, v, .5); quiet = os.environ.get("QUIET")
    if quiet: (beds, group), wide_ = bundles(g, q[1].min(), q[1].max(), span("QUIET", "3,8"), span("THINBED", ".15,.6")), len(e2) + 1; runs = g.random((group.max() + 2, wide_)) < num("RUNS", .55); deep_ = np.clip(g.exponential(.22, (len(beds) + 1, wide_)), .05, .7); first = np.r_[True, np.diff(group) > 0, True]; soft = deep_ * np.r_[runs[group], runs[-1:]] * ~first[:, None]
    else: beds = cuts(g, q[1].min(), q[1].max(), *span("BEDS", ".1,2.0"), 1.6); soft = np.clip(g.exponential(.09, len(beds) + 1), 0, .4) * (g.random(len(beds) + 1) < .75)
    at = np.searchsorted(beds, q[1]); hold = soft[at, np.searchsorted(e2, q[2])] if quiet else soft[at]; bare = (soft[np.clip(at - 1, 0, None), np.searchsorted(e2, q[2])] + hold > 0) if quiet else 1; dj = np.minimum(shut(e1, q[0]), shut(e2, q[2])); dp = shut(packs, q[1]); d = np.minimum(q[1] - beds[np.clip(at - 1, 0, len(beds) - 1)], beds[np.clip(at, 0, len(beds) - 1)] - q[1]); line = .07 * np.clip(1.3 - np.abs(d) / (1.1 * v), 0, 1) * np.clip(.6 + .5 * lump(g, S.shape, v, 3.0), 0, 1)
    if num("RUNOUT", 0):
        g_ = np.random.default_rng(int(abs(float(e2[0])) * 1e4) + len(beds)); some = lambda gap, share: (lambda n: np.clip((n - np.quantile(n[::3, ::3, ::3], 1 - share)) / .35 + .5, 0, 1).astype(np.float32))(lump(g_, S.shape, v, gap))
        on = some(num("RUNOUT", 0), num("LEDGES", .4)); ledge = np.exp(-(dp / .5) ** 2) * on; hold = hold * some(.75 * num("RUNOUT", 0), .55); bare = bare * some(num("RUNOUT", 0), .5)
    else: ledge = np.exp(-(dp / .5) ** 2)
    wear = ledge + .8 * np.exp(-(np.minimum(dj, cleft) / .8) ** 2) + .35 * lump(g, S.shape, v, 4.0); skin = np.abs(nd.gaussian_filter(new, 1.5) - .5) < .3; mark = np.quantile(wear[skin][::7], 1 - num("BUSY", .33)); live = np.clip((wear - mark) / .3 + .5, 0, 1); depth = (hold * (.25 + .9 * live) + line * bare).astype(np.float32); new = pull(new, way, depth, v); say("beds", len(beds), "pulled", round(float(depth[skin].mean()), 3)); del depth, dj, dp, d, at
    keep_("3-beds", new); rest = S if num("BREAK", 1) else None
    if rest is not None:
        new, n, c = G.blocks(g, q, new, face, bed, side, ((.3, 1.3), (.7, 3.0), (.6, 2.6)), .06, .2, .35, v, (wear > mark).ravel()); say("middle", n, c); new, n, c = G.blocks(g, q, new, face, bed, side, ((.14, .5), (.3, 1.3), (.25, 1.1)), .05, .3, .4, v, (wear > mark + .3).ravel()); say("small", n, c)
    keep_("4-blocks", new); return new


def sure(part, v, sampling=None, inner=False):
    from scipy.special import ndtri
    f = nd.gaussian_filter(part, 1.2); occ = part > .5; d, i = nd.distance_transform_edt(occ if inner else ~occ, sampling=sampling, return_indices=True); i = i.astype(np.int32); at = tuple(i); steep = [nd.gaussian_filter(part, 1.6, order=[int(k == n) for k in range(3)]) for n in range(3)]; size = np.sqrt(sum(a * a for a in steep)) + 1e-6; steep = [(a / size).astype(np.float32) for a in steep]; del size
    fine = (ndtri(np.clip(f, .004, .996)) * 1.2).astype(np.float32); near = fine[at] * (1 if inner else -1); sign = 1 if inner else -1; walk = np.zeros(part.shape, np.float32)
    for k in range(3):
        if sampling and k == 1: continue
        shape = [1, 1, 1]; shape[k] = -1; walk += sign * (np.arange(part.shape[k], dtype=np.float32).reshape(shape) - i[k]) * steep[k][at]
    flat = np.maximum(.07, np.sqrt(steep[0] ** 2 + steep[2] ** 2))[at] if sampling else 1.0; straight = (d / (v if sampling else 1)).astype(np.float32); plane = (walk + near) / flat; loose = straight + np.clip(near / flat, -14, 14); share = np.clip((walk / (np.maximum(straight, 1e-3) * flat) - .8) / .12, 0, 1); share = np.where(straight < 1.5, 1, share)
    return np.where(d > 0, np.maximum(0, share * plane + (1 - share) * loose) * v, 0).astype(np.float32)


def facet(L, p, v, size, seed, most=.3):
    if size <= 0: return L
    from scipy.spatial import cKDTree
    g = np.random.default_rng(seed); band = min(.9, 4.5 * v); w = np.flatnonzero(np.abs(L) < band); X = np.stack([p[k].ravel()[w] for k in range(3)], 1).astype(np.float32); face = B.unit(B.face - B.bed * (B.face @ B.bed)); M = np.stack([face, B.bed, np.cross(B.bed, face)]) / np.array([1.0, .75, 1.15])[:, None]; U = X @ M.T.astype(np.float32)
    lo, hi = U.min(0) - size, U.max(0) + size; n = np.ceil((hi - lo) / size).astype(int); at = np.stack(np.meshgrid(*[np.arange(k) for k in n], indexing="ij"), -1).reshape(-1, 3); at = at[g.random(len(at)) < .5]; seeds = lo + (at + g.uniform(0, 1, at.shape)) * size; own = cKDTree(seeds).query(U, workers=2)[1]; l = L.ravel()[w].astype(np.float64); k = len(seeds)
    h = np.exp(-(l / (1.5 * v)) ** 2); mass = np.bincount(own, h, k); mid = np.stack([np.bincount(own, h * X[:, a], k) for a in range(3)], 1) / np.maximum(mass, 1e-9)[:, None]; Y = np.c_[X - mid[own], np.ones(len(w))]; A = np.empty((k, 4, 4)); b = np.empty((k, 4))
    for a in range(4):
        b[:, a] = np.bincount(own, h * Y[:, a] * l, k)
        for c in range(a, 4): A[:, a, c] = A[:, c, a] = np.bincount(own, h * Y[:, a] * Y[:, c], k)
    A += np.eye(4) * (1e-3 * mass[:, None, None] + 1e-6); fit = np.linalg.solve(A, b[:, :, None])[:, :, 0]; slope = np.linalg.norm(fit[:, :3], axis=1); good = (mass > 25) & (slope > .1); fit = fit / np.maximum(slope, .35)[:, None]; near = (Y * fit[own]).sum(1) + g.normal(0, .03 * size, k)[own]; most = np.broadcast_to(most, L.shape).ravel()[w] if np.ndim(most) else most; out = L.copy(); out.ravel()[w] = np.where(good[own], np.clip(near, l - most, l + most), l); return out

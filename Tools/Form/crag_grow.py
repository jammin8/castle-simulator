import os, sys, time
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W, crag_body as B, crag_one as O, plan
num = lambda k, d: float(os.environ.get(k, d))
SMEAR = num("SMEAR", 1.5)


def cuts(g, lo, hi, a, b, s=None):
    l = [lo - g.uniform(.2, 1)]
    while l[-1] < hi + 1: l.append(l[-1] + float(np.clip(np.exp(g.normal(np.log(np.sqrt(a * b)), np.log(b / a) / 3)), a, b)))
    return np.array(l)


def ways(X, Z, x0, x1, z0, z1):
    road = np.full(X.shape, 99.0); level = np.zeros(X.shape)
    for l in open(os.environ.get("ROADS", "Build/Form/try/crag.txt")):
        if not l.startswith("road "): continue
        t = l.split(); q = np.array(t[4:], float).reshape(-1, 3)
        for a, b in zip(q, q[1:]):
            if max(a[0], b[0]) < x0 - 4 or min(a[0], b[0]) > x1 + 4 or max(a[2], b[2]) < z0 - 4 or min(a[2], b[2]) > z1 + 4: continue
            k = np.clip(((X - a[0]) * (b - a)[0] + (Z - a[2]) * (b - a)[2]) / max(1e-9, (b - a)[0] ** 2 + (b - a)[2] ** 2), 0, 1); d = np.hypot(X - a[0] - k * (b - a)[0], Z - a[2] - k * (b - a)[2]) - float(t[2]) / 2; level = np.where(d < road, a[1] + k * (b - a)[1], level); road = np.minimum(road, d)
    return road, level


def look(x): return LOOK(x)
def level_(j): return LAYER(j)
def layer(t, v):
    hard = t > .5
    if hard.all() or not hard.any(): own = np.where(hard, 99., -99.)
    else: from scipy.special import ndtri; fine = ndtri(np.clip(nd.gaussian_filter(t.astype(np.float32), 1.0), .004, .996)) * 1.04; a, i = nd.distance_transform_edt(hard, return_indices=True); b, j = nd.distance_transform_edt(~hard, return_indices=True); own = np.where(hard, a + np.minimum(fine[tuple(i)], 0), np.maximum(fine[tuple(j)], 0) - b)
    calm = nd.gaussian_filter(own, 1.3) if hard.any() and not hard.all() else own; own = np.where(np.abs(own) > 1.2, calm, own)
    return (np.where(np.abs(own) <= .5, t - .5, own) * v).astype(np.float32)



def ramp(a, wide):
    from scipy.special import ndtri
    return (ndtri(np.clip(nd.gaussian_filter(a, wide, truncate=4), .001, .999)) * wide).astype(np.float32)


def flat(a, wide=1.2):
    if wide <= 0: return a
    f = ramp(a, wide); g = ramp(a, 1.6); bend = np.abs(ramp(a, 3.2) - g); bend = nd.maximum_filter(np.where(np.abs(g) < 1.5, bend, 0), 3); share = nd.gaussian_filter(np.clip((num("KEEP", .5) - bend) / .2, 0, 1), .6); near = ramp(a, .5); return np.clip(.5 + (share * f + (1 - share) * near) / 3.2, 0, 1).astype(np.float32)


def lid(new, hold, v, give, slope):
    k = max(2, int(round(.4 / v))); pad = [(0, -n % k) for n in new.shape]; full = np.pad(np.maximum(new, hold), pad, mode="edge"); n = [a // k for a in full.shape]; t = full.reshape(n[0], k, n[1], k, n[2], k).mean((1, 3, 5)); held = np.pad(np.broadcast_to(hold, new.shape), pad, mode="edge").reshape(n[0], k, n[1], k, n[2], k).mean((1, 3, 5)) > .5; phi = None; out = np.empty(t.shape, np.float32)
    for j in range(n[1]):
        own = np.clip(layer(t[:, j], v * k), -3, 3); phi = own if phi is None else np.minimum(own, nd.gaussian_filter(phi, .8) + slope * v * k); phi = np.where(held[:, j], np.maximum(phi, .6), phi); out[:, j] = phi
    out = nd.gaussian_filter(out, (.7, .7, .7)); at = [(np.arange(m) + .5) / k - .5 for m in new.shape]; big = nd.zoom(out, k, order=1, grid_mode=True, mode="nearest")[:new.shape[0], :new.shape[1], :new.shape[2]]; big = nd.gaussian_filter(big, k * .45); return np.clip((big + give) / v + .5, 0, 1).astype(np.float32)


def outline(x0, x1, z0, z1, spare, gap):
    c = m.CrossSection.square((x1 - x0 - 2 * gap, z1 - z0 - 2 * gap)).translate((x0 + gap, z0 + gap)); off = [m.CrossSection.square((b - a + 2 * gap, q - p + 2 * gap)).translate((a - gap, p - gap)) for a, b, p, q in spare]
    for l in open(os.environ.get("ROADS", "Build/Form/try/crag.txt")):
        if not l.startswith("road "): continue
        t = l.split(); q = np.array(t[4:], float).reshape(-1, 3); r = float(t[2]) / 2 + .6 + gap
        for a, b in zip(q, q[1:]):
            if max(a[0], b[0]) < x0 - 4 or min(a[0], b[0]) > x1 + 4 or max(a[2], b[2]) < z0 - 4 or min(a[2], b[2]) > z1 + 4: continue
            off.append(m.CrossSection.batch_hull([m.CrossSection.circle(r, 20).translate((float(k[0]), float(k[2]))) for k in (a, b)]))
    return (c - m.CrossSection.batch_boolean(off, m.OpType.Add) if off else c).simplify(.01)


def blocks(g, q, S, face, bed, side, spans, noise, slope, drop, v, busy=None):
    beds = cuts(g, q[1].min(), q[1].max(), *spans[0]).astype(np.float32); n = len(beds) + 1; plan = []; e1 = e2 = None
    for k in range(n):
        if e1 is None or g.random() < .55: e1, e2 = cuts(g, q[0].min() - 1, q[0].max() + 1, *spans[1]), cuts(g, q[2].min() - 1, q[2].max() + 1, *spans[2])
        o = g.normal(0, .12, 2); plan.append((e1.astype(np.float32) - np.float32(o[0]), e2.astype(np.float32) - np.float32(o[1])))
    Q = [a.ravel() for a in q]; s = S.ravel(); at = np.searchsorted(beds, Q[1]).astype(np.int32); by = np.argsort(at, kind="stable"); mark = np.searchsorted(at[by], np.arange(n + 1)); key = np.zeros(at.shape, np.int64)
    def name(k, w): return k * 1000000 + np.searchsorted(plan[k][0], Q[0][w]).astype(np.int64) * 1000 + np.searchsorted(plan[k][1], Q[2][w])
    for k in range(n): w = by[mark[k]:mark[k + 1]]; key[w] = name(k, w)
    order = np.argsort(key, kind="stable"); ks, first = np.unique(key[order], return_index=True); last = np.r_[first[1:], len(order)]; N = [np.gradient(nd.gaussian_filter(S.astype(np.float32), 2.0), axis=k).ravel() for k in range(3)]; mode = np.zeros(len(ks), np.int8); C = np.zeros((len(ks), 8), np.float32); done = 0; axes = np.array([[1, 0, 0], [-1, 0, 0], [0, 0, 1], [0, 0, -1], [0, 1, 0]], float); M = np.stack([face, bed, side])
    share = np.add.reduceat(s[order].astype(np.float64), first) / (last - first); live = (share > .02) & (share < .98) & (last - first >= 12)
    if busy is not None: live &= np.add.reduceat(busy[order].astype(np.float64), first) / (last - first) >= .5
    for i in np.flatnonzero(live):
        w = order[first[i]:last[i]]; f = float(share[i])
        done += 1; mean = -M @ np.array([N[k][w].sum() for k in range(3)]); mean /= np.linalg.norm(mean) + 1e-9; score = axes @ mean + np.array([0, 0, 0, 0, -.18]) + g.normal(0, .1, 5); t = axes[score.argmax()]; t = B.unit(mean + g.normal(0, .12, 3)) if g.random() < slope else B.unit(t + g.normal(0, .08, 3)); h = Q[0][w] * t[0] + Q[1][w] * t[1] + Q[2][w] * t[2]; f = f + g.normal(0, noise)
        if g.random() < drop: f = 0 if f < .55 else 1
        if f < .1: mode[i] = 1; continue
        if f > .93: mode[i] = 2; continue
        mode[i] = 3; C[i, :3] = t; C[i, 3] = np.quantile(h, f); C[i, 7] = 1e6
        if g.random() < .35: t2 = B.unit(t + g.normal(0, .8, 3)); C[i, 4:7] = t2; C[i, 7] = np.quantile(Q[0][w] * t2[0] + Q[1][w] * t2[1] + Q[2][w] * t2[2], g.uniform(.72, .95))
    def value(i, w): c = C[i]; r = np.minimum(c[:, 3] - Q[0][w] * c[:, 0] - Q[1][w] * c[:, 1] - Q[2][w] * c[:, 2], c[:, 7] - Q[0][w] * c[:, 4] - Q[1][w] * c[:, 5] - Q[2][w] * c[:, 6]); return np.select([mode[i] == 0, mode[i] == 1, mode[i] == 2], [s[w], 0, 1], np.clip(r / v + .5, 0, 1)).astype(np.float32)
    out = np.empty(len(s), np.float32); own = np.searchsorted(ks, key)
    for a in range(0, len(s), 4000000): w = np.arange(a, min(a + 4000000, len(s))); out[w] = value(own[w], w)
    for k in range(n):
        w = by[mark[k]:mark[k + 1]]
        if not len(w): continue
        e1, e2 = plan[k]; best = np.full(len(w), 9, np.float32); to = own[w].copy()
        def beside(e, x, unit):
            j = np.searchsorted(e, x); lo = np.where(j > 0, x - e[np.maximum(j - 1, 0)], 9); hi = np.where(j < len(e), e[np.minimum(j, len(e) - 1)] - x, 9); return np.minimum(lo, hi), np.where(lo < hi, -unit, unit)
        for d, u in (beside(e1, Q[0][w], 1000), beside(e2, Q[2][w], 1)): z = (d < v / 2) & (d < best); other = key[w[z]] + u[z]; i = np.minimum(np.searchsorted(ks, other), len(ks) - 1); to[z] = np.where(ks[i] == other, i, own[w[z]]); best[z] = d[z]
        for k2, d in ((k - 1, Q[1][w] - beds[k - 1] if k else None), (k + 1, beds[k] - Q[1][w] if k < n - 1 else None)):
            if d is None: continue
            z = (d < v / 2) & (d < best)
            if not z.any(): continue
            other = name(k2, w[z]); i = np.minimum(np.searchsorted(ks, other), len(ks) - 1); to[z] = np.where(ks[i] == other, i, own[w[z]]); best[z] = d[z]
        z = best < v / 2
        if z.any(): t = .5 + best[z] / v; out[w[z]] = t * out[w[z]] + (1 - t) * value(to[z], w[z])
    return out.reshape(S.shape), len(ks), done


def refine(p, part, v, seed, say):
    import crag_mass; line = [tuple(map(float, q.split(","))) for q in os.environ.get("FRONT", "-99,-99;99,-99").split(";")]; front = np.interp(p[0].ravel(), *zip(*line))[:, None, None]; pit = num("PIT", .12) / v; shut = np.pad(part > .5, 4, mode="edge"); shut = nd.distance_transform_edt(nd.distance_transform_edt(~shut) <= pit) > pit; t = np.clip((p[2] - front - .25) / .35, 0, 1).astype(np.float32); base = np.where(shut[4:-4, 4:-4, 4:-4] & (t > 0), np.maximum(part, .75), part).astype(np.float32)
    L = (crag_mass.sure(nd.gaussian_filter(base, .7), v, None, True) - crag_mass.sure(nd.gaussian_filter(base, .7), v)).astype(np.float32); at = [np.broadcast_to(a, part.shape) for a in p]; most = num("FACETMOST", .15); f = crag_mass.facet(L, at, v, num("FACET", .8), seed + 5, most); f = crag_mass.facet(f, at, v, num("FACET", .8) * .45, seed + 7, most * .5) if num("SECOND", 0) else f; new = np.clip(f / v + .5, 0, 1); say("refined", round(float(np.abs(new - part).sum() * v ** 3), 2), "m3 moved"); return (t * new + (1 - t) * part).astype(np.float32)


def main():
    src, dst, ground, zone, seed = sys.argv[1:6]; x0, x1, z0, z1 = map(float, zone.split(",")); spare = [tuple(map(float, q.split(","))) for q in sys.argv[6:]]; v = num("VOX", .08); g = np.random.default_rng(int(seed)); t0 = time.time(); say = lambda *a: print(round(time.time() - t0), *a, flush=True)
    GR = np.load(ground)["G"].astype(float); P, F, K = W.read(src); c = P[F]; box = np.array([[x0 - 1, 0, z0 - 1], [x1 + 1, 0, z1 + 1]]); near = (c[:, :, 0].max(1) > x0 - 1) & (c[:, :, 0].min(1) < x1 + 1) & (c[:, :, 2].max(1) > z0 - 1) & (c[:, :, 2].min(1) < z1 + 1); ray = W.Rays(P, F[near], box, 1)
    xs, zs = np.arange(x0, x1, v) + .0131, np.arange(z0, z1, v) + .0171; xs, zs = xs[:len(xs) // 2 * 2], zs[:len(zs) // 2 * 2]; X, Z = np.meshgrid(xs, zs, indexing="ij"); G = nd.map_coordinates(GR, [(Z + 312) * 4, (X + 256) * 4], order=1); import multiprocessing as mp; globals()["LOOK"] = lambda x: [[ray.hits(x + a, z + b, True) for a in (-v / 4, v / 4) for b in (-v / 4, v / 4)] for z in zs]
    with mp.get_context("fork").Pool(4) as pool: runs = pool.map(look, xs, chunksize=4)
    high = max(max(h) if len(h) else -99 for r in runs for t in r for h, u in t); y0, y1 = G.min() - 1.5, max(high, G.max()) + 1.2; ys = np.arange(y0, y1, v); ys = ys[:len(ys) // 2 * 2]; part = np.zeros((len(xs), len(ys), len(zs)), np.float32)
    for i, r in enumerate(runs):
        for j, t in enumerate(r):
            for h, u in t:
                if len(h): part[i, :, j] += (np.where(u, 1, -1)[None] * np.clip((h[None] - ys[:, None]) / v + .5, 0, 1)).sum(1) / 4
    part = np.clip(part, 0, 1); occ = part > .5; del runs
    say("read", occ.shape); road, level = ways(X, Z, x0, x1, z0, z1); road = np.full_like(road, 99) if os.environ.get('TRAIL') or os.environ.get('SITES') else road; held = np.zeros(X.shape, bool)
    for a, b, p, q in spare: held |= (X > a) & (X < b) & (Z > p) & (Z < q)
    edge = np.minimum.reduce([X - x0, x1 - X, Z - z0, z1 - Z]); free = np.minimum.reduce([edge, road - .6, nd.distance_transform_edt(~held) * v if held.any() else edge]); rise = ys[None, :, None] - G[:, None, :]; full = occ | (rise < 0); w = 2 * v
    low = full[::2, ::2, ::2]; reach, shy = num("REACH", 1.2) / w, num("SHY", .45) / w; pad = int(reach) + 2; e = nd.distance_transform_edt(~np.pad(low, pad, mode="edge")) <= reach; e = (nd.distance_transform_edt(np.pad(e, 1, constant_values=False)) > reach)[1:-1, 1:-1, 1:-1][pad:-pad, pad:-pad, pad:-pad]; inner = nd.distance_transform_edt(e) > shy; e = nd.distance_transform_edt(~inner) <= shy; e = nd.gaussian_filter(e.astype(np.float32), num("SOFTEN", .3) / w); say("hull", round(float((e > .5).mean()), 3), "was", round(float(low.mean()), 3))
    S = np.clip((nd.zoom(e, 2, order=1, grid_mode=True, mode="nearest") - .5) * num("SOFTEN", .3) * 2.5 / v + .5, 0, 1).astype(np.float32); bed = B.bed; face = B.unit(B.face - bed * (B.face @ bed)); side = np.cross(bed, face); turn = np.radians(num("TURN", 0)); face, side = face * np.cos(turn) + side * np.sin(turn), side * np.cos(turn) - face * np.sin(turn)
    def lump(gap): k = v / gap * 2.2; r = nd.gaussian_filter(g.normal(size=tuple(int(n * k) + 5 for n in S.shape)), .8).astype(np.float32); r /= r.std(); return nd.zoom(r, [n / q for n, q in zip(S.shape, r.shape)], order=1)
    p = [xs[:, None, None].astype(np.float32), ys[None, :, None].astype(np.float32), zs[None, None, :].astype(np.float32)]; q = [(p[0] * a[0] + p[1] * a[1] + p[2] * a[2]).astype(np.float32) for a in (face, bed, side)]; q[1] = q[1] + .07 * lump(4.0); q[0] = q[0] + .05 * lump(1.6); q[2] = q[2] + .05 * lump(1.6)
    if os.environ.get('TRAIL'): import crag_trail; new = crag_trail.build(g, p, part, rise, v, say, free)
    elif os.environ.get('SITES'): import crag_site; new = crag_site.build(g, p, part, rise, v, say, free)
    elif num('REFINE', 0): new = refine(p, part, v, int(seed), say)
    elif num('LEDGE', 0): import crag_ledge; new = crag_ledge.build(g, p, part, rise, v, say, free)
    elif num('MASS', 0): import crag_mass; new = crag_mass.carve(g, p, S, v, say)
    else: big, n, d = blocks(g, q, S, face, bed, side, ((num("BED0", .45), num("BED1", 2.2)), (2.0, 6.5), (1.6, 6.0)), .06, .3, num("DROP", .15), v); say("large", n, d); q[1] = q[1] + .03 * lump(1.0); busy = (lump(2.2) + .6 * lump(.9) > num("BUSY", .35)).ravel(); new, n, d = blocks(g, q, big, face, bed, side, ((.14, .6), (.3, 1.6), (.3, 1.8)), .05, .4, .4, v, busy); say("small", n, d)
    import crag_mass; give, climb = num('GIVE', .22), num('CLIMB', .02); crag_mass.keep_('5-carved', new); crag_mass.keep_('0-hull', S); crag_mass.keep_('0-part', part)
    lift = np.broadcast_to(ys[None, :, None] - nd.gaussian_filter(G, .45 / v)[:, None, :], new.shape).astype(np.float32) if not num('LEDGE', 0) else None
    if not num('LEDGE', 0): far_ = crag_mass.sure(part, v); gap = num('GAP', .5); fill = nd.distance_transform_edt(far_ <= gap).astype(np.float32) * v > gap; far_[fill] = 0; away = nd.gaussian_filter(far_.astype(np.float32), (2.2, 2.2, 2.2)); cap_ = (np.minimum(np.clip(.1 + num('SPREAD', 1.2) * lift, .06, num('MOST', 99)), np.maximum(.03, 1.1 * (free[:, None, :] - .4))) - away).astype(np.float32); crag_mass.keep_('5a-cap', np.clip(cap_ / v + .5, 0, 1)); crag_mass.keep_('5b-facet', np.clip(crag_mass.facet(cap_, [np.broadcast_to(a, new.shape) for a in p], v, num('FACET', 0), int(seed) + 5, num('FACETMOST', .3)) / v + .5, 0, 1)) if os.environ.get('DUMP') else None; new = np.minimum(new, np.clip(crag_mass.facet(cap_, [np.broadcast_to(a, new.shape) for a in p], v, num('FACET', 0), int(seed) + 5, num('FACETMOST', .3)) / v + .5, 0, 1)); del cap_
    if not num('LEDGE', 0): deep = nd.gaussian_filter(crag_mass.sure(part, v, (v, 9, v), True), (2.2, 3.5, 2.2)); wild = .25 * lump(1.2); old_ = nd.gaussian_filter(part, (num('PLAIN', 1.1), .4, num('PLAIN', 1.1))); stub = np.clip(crag_mass.facet((deep - (lift - .15) / .95 - np.minimum(wild, .1)).astype(np.float32), [np.broadcast_to(a, new.shape) for a in p], v, num('FACET', 0), int(seed) + 6, num('FACETMOST', .3)) / v + .5, 0, 1); crag_mass.keep_('5c-capped', new); crag_mass.keep_('5d-stub', np.minimum(old_, stub)); new = np.maximum(new, np.minimum(old_, stub)); inside = nd.gaussian_filter(crag_mass.sure(part, v, None, True), 1.5); new = np.maximum(new, np.minimum(old_, np.clip((inside - np.maximum(.03, 1.1 * (free[:, None, :] - .4))) / v + .5, 0, 1))); del inside
    crag_mass.keep_('6-caps', new)
    if num('LEDGE', 0): old_ = part; wild = .25 * lump(1.2)
    held3 = np.broadcast_to(rise < 0, new.shape); lost = 0.0; phi = None; give, climb = num("GIVE", .22), num("CLIMB", .02)
    if num('TOP', 99) < 50: tall_ = np.where(occ.any(1), ys[len(ys) - 1 - occ[:, ::-1].argmax(1)], G); r_ = int(num('ROUND', .9) / v); tall_ = nd.gaussian_filter(nd.maximum_filter(np.maximum(tall_, G), footprint=np.hypot(*np.mgrid[-r_:r_ + 1, -r_:r_ + 1]) <= r_), 2); new = np.minimum(new, np.clip((tall_[:, None, :] + num('TOP', 99) - ys[None, :, None]) / v + .5, 0, 1)).astype(np.float32)
    crag_mass.keep_('7-top', new); lids = lid(new, held3, v, give, climb / v); lost = float(np.maximum(0, new - lids).sum()) * v ** 3; new = np.minimum(new, lids); del lids
    if not num('LEDGE', 0): shut = np.pad(new > .5, 4, mode='edge'); shut = nd.distance_transform_edt(nd.distance_transform_edt(~shut) <= num('PIT', .14) / v) > num('PIT', .14) / v; new = np.where(shut[4:-4, 4:-4, 4:-4], np.maximum(new, .62), new); thin = new > .5; thin = thin | held3; core = nd.distance_transform_edt(thin) > num("THIN", .17) / v; wide_ = nd.distance_transform_edt(~core) <= num("THIN", .17) / v + 1.2; new = np.where(wide_, new, np.minimum(new, .2))
    crag_mass.keep_('8-lid', new); say("hanging taken", round(lost, 1)); keep = free[:, None, :] < .35 + .3 * np.clip(wild, -1, 1); tie = np.clip((free[:, None, :] - .42 - .3 * np.clip(wild, -1, 1)) / v + .5, 0, 1) * np.clip((rise - .1) / v + .5, 0, 1); new = (tie * new + (1 - tie) * old_).astype(np.float32); new = np.where(free[:, None, :] < .17, part, new).astype(np.float32); wall = np.full(X.shape, 99.0)
    for w_ in plan.WALLS.values():
        for a, c in zip(w_["line"], w_["line"][1:]): dx, dz = c[0] - a[0], c[1] - a[1]; k = np.clip(((X - a[0]) * dx + (Z - a[1]) * dz) / (dx * dx + dz * dz), 0, 1); wall = np.minimum(wall, np.hypot(X - a[0] - k * dx, Z - a[1] - k * dz) - w_["thick"] / 2)
    new = np.where(wall[:, None, :] < num("SEAT", 1.5), np.maximum(new, part), new)
    for q_ in filter(None, os.environ.get("CLEAR", "").split(";")): cx, cz, mx, mz, my = map(float, q_.split(",")); l_ = np.hypot(mx - cx, mz - cz); dx, dz = (mx - cx) / l_, (mz - cz) / l_; t = ((X - mx) * dx + (Z - mz) * dz)[:, None, :]; e_ = np.abs((X - mx) * dz - (Z - mz) * dx)[:, None, :]; f_ = np.maximum(t, 0); cone = (t > -2) & (t < 9) & (e_ < 1.0 + .3 * f_) & (ys[None, :, None] > my - 1.2 - .4 * f_) & (ys[None, :, None] < my + 2 + .2 * f_); new = np.where(cone, np.minimum(new, old_), new)
    new = new.astype(np.float32); lab, n = nd.label(new > .5); size = np.bincount(lab.ravel()); size[0] = 0; loose = (lab != size.argmax()) & (lab > 0); new[nd.binary_dilation(loose)] *= .3; say("solid", round(float((new > .5).sum() * v ** 3), 1), "was", round(float(occ.sum() * v ** 3), 1)); D = new; crag_mass.keep_('9-solid', D); A = B.weathered(D, g, v, (0, -1, 0)); crag_mass.keep_('A-worn', A); A = flat(A, num('FLAT', 1.2)); crag_mass.keep_('B-flat', A); from scipy.special import ndtri; D = np.clip(.5 + ndtri(np.clip(nd.gaussian_filter(D, .6, truncate=3), .002, .998)) * .6 / 3.2, 0, 1).astype(np.float32); rim = np.clip((.5 - free[:, None, :]) / .2, 0, 1); seat = np.clip((num('SEAT', 1.5) - wall[:, None, :]) / .2, 0, 1); A = np.where(seat > 0, np.maximum(A, seat * D), A); t2 = np.clip((free[:, None, :] - .55) / .2, 0, 1); A = t2 * A + (1 - t2) * D; A = np.where(A > .02, np.minimum(1, A + .02 * rim), A).astype(np.float32)
    for k in range(3): i = [slice(None)] * 3; i[k] = [0, -1]; A[tuple(i)] = 0
    mass, said = B.surface(A, np.array([[v, 0, 0, xs[0]], [0, v, 0, ys[0]], [0, 0, v, zs[0]]]), int(num("TRI", 110000))); say("mesh", said[:160]); old, kinds = R.solid(m, P, F, K); s = 3; Xc, Zc = X[::s, ::s], Z[::s, ::s]; Gc = nd.maximum_filter(G, 3)[::s, ::s]; tall = lambda c: m.Manifold.extrude(c, 200.0).transform(np.array([[1, 0, 0, 0], [0, 0, 1, -60], [0, 1, 0, 0]], float)); a = (tall(outline(x0, x1, z0, z1, spare, .12)) ^ O.field(Xc, Zc, Gc + .10, 95.0)).as_original(); kinds[a.original_id()] = 1; b = tall(outline(x0, x1, z0, z1, spare, .108)) ^ O.field(Xc, Zc, Gc + .085, 95.0); say("region", round(a.volume(), 1), a.status()); new_ = (mass ^ b).as_original(); kinds[new_.original_id()] = 1; r = (old - a) + new_; parts = sorted(r.decompose(), key=lambda t: -t.volume()); say("pieces", [round(t.volume(), 2) for t in parts[:6]], len(parts)); r = parts[0]; R.save(m, r, kinds, dst, True, .0004); say(old.num_tri(), "to", r.num_tri(), r.status(), "volume", round(old.volume(), 1), round(r.volume(), 1))


if __name__ == "__main__": main()

import os
import numpy as np
from scipy import ndimage as nd
import crag_body as B, crag_grow as G, crag_mass as M
num = lambda k, d: float(os.environ.get(k, d))
from crag_sill import LINE, FACE
MAIN = [-18.55, -15.75, -12.15, -9.35]
WEST = os.environ.get('WESTFOOT')
if WEST: MAIN = [-22.95, -21.35, -19.75, -18.1]; LINE = [(-25, 10.0), (-23, 10.02), (-22.3, 9.82), (-21.5, 9.95), (-20.7, 9.74), (-20, 9.62), (-19.3, 9.74), (-18.6, 9.52), (-17.9, 9.42), (-17.2, 9.08), (-16.5, 9.12)]; FACE = [(-23.3, -1.2), (-22.7, -2.3), (-18.7, -2.3), (-18.3, -1.0), (-17, -.7)]
BEDS = [.95, .32, 1.25, .5, .85, .28, .62, .36, .42, .3, .4, .34, .5, .5]
HOLD = [.10, -.28, .16, -.10, .12, -.30, .06, -.14, .08, -.12, .05, -.10, 0, 0]

if WEST == '2': MAIN = [-12.35, -10.85, -9.15]; LINE = [(-13.7, 8.92), (-12.9, 8.98), (-12.3, 9.26), (-11.6, 9.42), (-11.2, 9.8), (-10.6, 10.1), (-10, 10.35), (-9.4, 10.1), (-8.8, 9.7), (-8.0, 9.5)]; FACE = [(-13, .2), (-11.9, .45), (-11.6, -.3), (-10.9, -.2), (-10.4, 0), (-9.9, .2), (-9.4, .9), (-9.0, 1.4), (-8.2, 1.95)]


def hull(part, rise, xs, ys, zs, v):
    occ = (part > .5) & (rise > .2); f = np.where(occ.any(2), zs[len(zs) - 1 - occ[:, :, ::-1].argmax(2)], np.nan); base = np.nanmedian(f, 0); f = np.where(np.isnan(f), np.nan, f)
    for i in range(len(xs)):
        r = f[i]; k = np.flatnonzero(~np.isnan(r)); f[i] = np.interp(np.arange(len(ys)), k, r[k]) if len(k) else base
    raw0 = f.copy(); f = nd.median_filter(f, (int(2.0 / v) | 1, int(.8 / v) | 1), mode="nearest"); raw = nd.gaussian_filter(raw0, .12 / v); f = np.maximum.accumulate(f[:, ::-1], 1)[:, ::-1]; return raw, nd.gaussian_filter(f, (1.0 / v, .5 / v), mode="nearest")


def build(g, p, part, rise, v, say, free):
    X, Y, Z = p; xs, ys, zs = X.ravel(), Y.ravel(), Z.ravel(); n = B.bed / np.linalg.norm(B.bed); shape = part.shape; F0, F = hull(part, rise, xs, ys, zs, v); F = np.maximum(F, np.interp(xs, *zip(*FACE))[:, None] + 1.05 + .12 * np.sin(3.1 * xs)[:, None]) if WEST == '2' else F; mix = np.clip((free - .35) / .75, 0, 1); mix = mix * mix * (3 - 2 * mix); face = np.interp(xs, *zip(*FACE)); face = face if WEST else np.where(xs > -9.9, 2.6, face); far = np.clip((zs[None] - face[:, None] - 4.2) / 1.4, 0, 1); mix = mix * (1 - far * far * (3 - 2 * far)); line = np.interp(xs, *zip(*LINE), right=9.5); line = line if WEST else np.where(xs > -9.35, 9.35 + .1 * np.sin(xs * 2), line); say("bed", np.round(n, 3).tolist(), "hull", np.round(F[::20, ::20], 1).tolist()[:3])
    h = (X * n[0] + Y * n[1] + Z * n[2]) / n[1] + .05 * M.lump(g, shape, v, 5.0); h0 = float(((-20.5 if WEST == '1' else -10.5 if WEST else -14) * n[0] + 4.3 * n[1] + 1.5 * n[2]) / n[1]); edge = np.cumsum([h0 - 2.5, 2.5] + BEDS).astype(np.float32); k = np.searchsorted(edge, h) - 1; k = np.clip(k, 0, len(edge) - 1)
    u = (X + .10 * (Y - 7) + .22 * (Z - 1) + .06 * M.lump(g, shape, v, 3.0)).astype(np.float32); out = np.zeros(shape, np.float32); near = np.full(shape, 9, np.float32); tall = np.full(shape, 9, np.float32); count = 0; past = None
    for b in range(len(edge)):
        lo_, hi_ = edge[b], edge[b + 1] if b + 1 < len(edge) else 99.0; w = (h > lo_ - v / 2) & (h < hi_ + v / 2)
        if not w.any(): continue
        own = [x + g.normal(0, .08) for x in MAIN]; a = float(xs[0]) - 1 if WEST else -21.5
        while a < -5: a += g.uniform(.7, 2.6) * (1.3 if b % 2 else 1); own.append(a) if min(abs(a - q) for q in own) > .45 else None
        j = np.sort(np.array(own, np.float32)); uw = u[w]; home = np.searchsorted(j, uw); mid = np.r_[j[0] - 1, (j[1:] + j[:-1]) / 2, j[-1] + 1]; ix, iy, iz = np.nonzero(w); hold = HOLD[max(0, b - 2)] if b > 1 else .15; shift = hold + g.normal(0, .09, len(j) + 1) - .45 * (g.random(len(j) + 1) < .12); yaw, tip = g.normal(0, .13, len(j) + 1), g.uniform(-.02, .22, len(j) + 1); ym = float(np.median(ys[iy])); jm = int(np.clip((ym - ys[0]) / v, 0, len(ys) - 1)); top = edge[min(b + 1, len(edge) - 1)]

        def value(cell):
            im = np.clip(((mid[cell] - xs[0]) / v).astype(int), 0, len(xs) - 1); front = .75 * F[im, jm] + .25 * F[ix, jm] + shift[cell] + yaw[cell] * (xs[ix] - mid[cell]) - tip[cell] * (ys[iy] - ym); front = np.maximum(front, face[ix] + .22); high = top - (mid[cell] * n[0] + face[im] * n[2]) / n[1]; return np.where(high <= line[im] + .22, np.clip((front - zs[iz]) * .97 / v + .5, 0, 1), 0)
        left, right = uw - j[np.clip(home - 1, 0, len(j) - 1)], j[np.clip(home, 0, len(j) - 1)] - uw; left, right = np.where(home > 0, left, 9), np.where(home < len(j), right, 9); d = np.minimum(left, right); t = np.clip(.5 + d / v, .5, 1); other = np.clip(home + np.where(left < right, -1, 1), 0, len(j)); e = np.minimum(h[w] - lo_, hi_ - h[w]); r = t * value(home) + (1 - t) * np.where(t < 1, value(other), 0); out[w] += np.clip(e / v + .5, 0, 1) * r; near[w] = np.minimum(near[w], d); tall[w] = np.minimum(tall[w], np.abs(e)); count += len(j)
    out = np.clip(out, 0, 1)
    for x in MAIN:
        half, deep = g.uniform(.10, .24), g.uniform(.5, 1.0); t = np.abs(u - x + .03 * M.lump(g, shape, v, 1.0)); f3 = F[:, :, None] - deep * mix[:, None, :] * np.clip(1 - t / half, 0, 1); f3 = np.maximum(f3, face[:, None, None] + .25); out = np.where(t < half, np.minimum(out, np.clip((f3 - Z) / v + .5, 0, 1)), out)
    q = [(X * a[0] + Y * a[1] + Z * a[2]).astype(np.float32) for a in (np.array([1, 0, 0.]), n, np.array([0, 0, 1.]))]; wear = np.exp(-(near / .22) ** 2) + np.exp(-(tall / .16) ** 2) + .4 * M.lump(g, shape, v, 1.8); skin = np.abs(nd.gaussian_filter(out, 1.2) - .5) < .3; mark = float(np.quantile(wear[skin][::5], 1 - num("BUSY", .3))); a3 = [np.array([1, 0, 0.]), n, np.array([0, 0, 1.])]
    new, c, m1 = G.blocks(g, q, out.astype(np.float32), *a3, ((.18, .6), (.3, 1.2), (.25, .8)), .06, .25, .35, v, (wear > mark).ravel()); new, c, m2 = G.blocks(g, q, new, *a3, ((.08, .25), (.12, .5), (.12, .4)), .05, .3, .4, v, (wear > mark + .35).ravel()); say("blocks", count, m1, m2)
    inner = Z < face[:, None, None] - .6; top = np.interp(xs, *zip(*LINE), right=9.5)[:, None, None]; ledge = (Z < face[:, None, None] + .2) & (Y < 4.3 + 0 * X); head = np.clip((line[:, None, None] + .25 - Y) / v + .5, 0, 1) if WEST == '2' else 1; new = np.where(inner, np.minimum(part, head) if WEST == '2' else part, np.where(ledge, 1, new)); new = np.where(rise < -.3, 1, new).astype(np.float32); from scipy.special import ndtri; ease = lambda a: (ndtri(np.clip(nd.gaussian_filter(a, .8, truncate=3), .002, .998)) * .8).astype(np.float32)
    def sd(a): f = ease(a); k = np.clip(np.abs(f) - .8, 0, 1); return (1 - k) * f * v + k * (M.sure(a, v, None, True) - M.sure(a, v))
    t = mix[:, None, :].astype(np.float32); s = t * sd(new) + (1 - t) * sd(part); both = np.clip(s / v + .5, 0, 1); a = np.clip((t - .85) / .15, 0, 1); b = np.clip((.12 - t) / .12, 0, 1); return (a * new + b * part + (1 - a - b) * both).astype(np.float32)

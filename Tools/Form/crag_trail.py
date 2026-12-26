import os
import numpy as np
from scipy import ndimage as nd
import crag_body as B, crag_grow as G, crag_mass as M
num = lambda k, d: float(os.environ.get(k, d))


def along(X, Z, line):
    d = np.full(X.shape, 99.0); t = np.zeros(X.shape); s = np.zeros(X.shape); run = 0.0; side = np.zeros(X.shape)
    for a, b in zip(line, line[1:]):
        dx, dz = b[0] - a[0], b[2] - a[2]; l = np.hypot(dx, dz); k = np.clip(((X - a[0]) * dx + (Z - a[2]) * dz) / l ** 2, 0, 1); e = np.hypot(X - a[0] - k * dx, Z - a[2] - k * dz); z = e < d; t[z] = (a[1] + k * (b[1] - a[1]))[z]; s[z] = (run + k * l)[z]; side[z] = (((X - a[0]) * dz - (Z - a[2]) * dx) / l)[z]; d = np.minimum(d, e); run += l
    return d, t, s, side, run


def smooth(line, n=4):
    p = np.array(line, float)
    for _ in range(n - 2): q = [p[0]] + [u for a, b in zip(p, p[1:]) for u in (a * .75 + b * .25, a * .25 + b * .75)] + [p[-1]]; p = np.array(q)
    return p


def build(g, p, part, rise, v, say, free):
    X, Y, Z = p; xs, ys, zs = X.ravel(), Y.ravel(), Z.ravel(); Xh, Zh = np.meshgrid(xs, zs, indexing="ij"); line = smooth([tuple(map(float, q.split(","))) for q in os.environ["TRAIL"].split(";")]); d, t, s, side, run = along(Xh, Zh, line); shape = part.shape; n = B.bed / np.linalg.norm(B.bed); two = lambda gap: (lambda a: a / a.std())(nd.gaussian_filter(g.normal(size=Xh.shape), gap / v / 2))
    t = nd.gaussian_filter(t, .12 / v); half = num("TREAD", 1.65) / 2 + .09 * np.interp(s, np.linspace(0, run, 12), g.uniform(-1, 1, 12)); lev = [t.min() - 1.0]
    while lev[-1] < t.max() + 1: lev.append(lev[-1] + float(np.clip(g.exponential(.10) + .05, .05, .18)))
    lev = np.array(lev); u = t + .10 * two(1.1) + .045 * two(.35) + .12 * side * two(2.0).clip(-1, 1); k = np.clip(np.searchsorted(lev, u) - 1, 0, len(lev) - 2); part_ = (u - lev[k]) / (lev[k + 1] - lev[k]); shelf = lev[k] + (lev[k + 1] - lev[k]) * np.clip((part_ - .5) / .28 + .5, 0, 1); T = np.where(d < 9, .62 * (shelf - .10 * two(9.0).clip(0, 0)) + .38 * t, t) + .015 * two(.3); T = nd.gaussian_filter(T, .7); T = T + .10 * np.clip((d - half * .75) / .4, 0, 1) * np.clip(two(.5), 0, 1.5); far = d + .10 * two(.8)
    low = half[:, None, :] + .10 + num("BATTER", .38) * np.maximum(0, T[:, None, :] - Y); fill = np.minimum((T[:, None, :] - Y), (low - far[:, None, :]) * .92); fill = np.clip(fill / v + .5, 0, 1).astype(np.float32); near = d < half + 2.2
    q = [(X * a[0] + Y * a[1] + Z * a[2]).astype(np.float32) for a in (B.unit(np.cross(n, [0, 0, 1.])), n, B.unit(np.cross([1., 0, 0], n)))]; q[0] += .06 * M.lump(g, shape, v, 2.0); q[2] += .06 * M.lump(g, shape, v, 2.0); axes = (B.unit(np.cross(n, [0, 0, 1.])), n, B.unit(np.cross([1., 0, 0], n))); deep = (T[:, None, :] - Y) > .22
    rock, c, m = G.blocks(g, q, fill, *axes, ((.35, 1.1), (.8, 2.6), (.7, 2.2)), .06, .15, .25, v); rock, c, m2 = G.blocks(g, q, rock, *axes, ((.12, .4), (.25, .9), (.2, .8)), .05, .3, .4, v, (M.lump(g, shape, v, 1.6) > .5).ravel()); hold = np.minimum(fill, np.clip((half[:, None, :] - .12 - far[:, None, :]) / v + .5, 0, 1)); rock = np.maximum(np.where(deep | (far[:, None, :] > half[:, None, :] - .05), rock, fill), hold)
    up = Y - T[:, None, :]; open_ = np.minimum(up, np.minimum((half[:, None, :] + num("ROOM", .12) + .16 * np.clip(up, 0, 2.6) - far[:, None, :]) * .95, num("HEAD", 2.6) - up)); clear = np.clip(open_ / v + .5, 0, 1); ends = np.clip(free / .5, 0, 1)[:, None, :]; new = np.minimum(np.maximum(part, np.where(rise > -1.0, rock, 0)), 1 - clear); say("trail", round(run, 1), "m, blocks", m, m2, "filled", round(float(np.maximum(0, new - part).sum() * v ** 3), 1), "taken", round(float(np.maximum(0, part - new).sum() * v ** 3), 1)); return np.where(rise < -1.0, np.maximum(part, 0), new).astype(np.float32)

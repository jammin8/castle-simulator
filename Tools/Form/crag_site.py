import os
import numpy as np
from scipy import ndimage as nd
import crag_body as B, crag_grow as G, crag_mass as M


def build(g, p, part, rise, v, say, free):
    X, Y, Z = p; xs, zs = X.ravel(), Z.ravel(); Xh, Zh = np.meshgrid(xs, zs, indexing="ij"); shape = part.shape; n = B.bed / np.linalg.norm(B.bed); axes = (B.unit(np.cross(n, [0, 0, 1.])), n, B.unit(np.cross([1., 0, 0], n))); q = [(X * a[0] + Y * a[1] + Z * a[2]).astype(np.float32) for a in axes]; q[0] += .05 * M.lump(g, shape, v, 2.0); q[2] += .05 * M.lump(g, shape, v, 2.0); two = lambda gap: (lambda a: a / a.std())(nd.gaussian_filter(g.normal(size=Xh.shape), gap / v / 2)); new = part.copy(); on = np.clip((free - .15) / .4, 0, 1)[:, None, :]
    for op in os.environ["SITES"].split(";"):
        kind, *a = op.split(","); x, z, rx, rz, y, batter, dx, dz = map(float, a); turn = 0.0; far = np.maximum(np.abs(Xh - x) - rx, np.abs(Zh - z) - rz) + .10 * two(1.0) + .03 * two(.4); top = y + dx * (Xh - x) + dz * (Zh - z) + .03 * two(.6) + .05 * np.round(two(.9))
        if kind == "up":
            f = np.minimum(top[:, None, :] - Y, (batter * np.maximum(0, top[:, None, :] - Y) - far[:, None, :]) * .93); f = np.clip(f / v + .5, 0, 1).astype(np.float32); r, c, m = G.blocks(g, q, f, *axes, ((.35, 1.1), (.7, 2.4), (.7, 2.2)), .06, .12, .25, v); r, c, k = G.blocks(g, q, r, *axes, ((.12, .4), (.25, .9), (.2, .8)), .05, .3, .4, v, (M.lump(g, shape, v, 1.6) > .6).ravel()); core = np.clip((np.minimum(top[:, None, :] - Y, (batter * np.maximum(0, top[:, None, :] - Y) - far[:, None, :]) * .93 - .22)) / v + .5, 0, 1); r = np.maximum(r, core); r = np.where(rise > -1.2, r, 0); was = new; new = np.maximum(new, r * on); say("up", x, z, "blocks", m, k, "m3", round(float((new - was).sum() * v ** 3), 1))
        else:
            top = np.full(Xh.shape, y) + .012 * two(.5) if kind == "flat" else top
            f = np.minimum(Y - top[:, None, :], (batter * np.maximum(0, Y - top[:, None, :]) - far[:, None, :]) * .93); f = np.clip(f / v + .5, 0, 1).astype(np.float32); r, c, m = G.blocks(g, q, f, *axes, ((.3, .9), (.6, 2.0), (.6, 1.8)), .06, .0, .2, v); r = f if kind == "flat" else np.maximum(f, r * np.clip((Y - top[:, None, :]) / v, 0, 1)); was = new; new = np.minimum(new, 1 - r * on); say("down", x, z, "blocks", m, "m3", round(float((was - new).sum() * v ** 3), 1))
    return new.astype(np.float32)

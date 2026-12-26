import os, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_one as O, crag_ways as W
LINE = [(-20.4, 9.70), (-19.6, 9.45), (-18.7, 9.55), (-17.9, 9.42), (-17.2, 9.08), (-16.5, 9.12), (-15.9, 9.40), (-15.1, 9.36), (-14.4, 9.05), (-13.7, 8.92), (-12.9, 8.98), (-12.3, 9.26), (-11.6, 9.42), (-11.0, 9.76), (-10.3, 9.98), (-9.7, 10.0)]
FACE = [(-20.4, -2.3), (-18.7, -2.3), (-18.3, -1.0), (-17, -.7), (-15, -.2), (-13, .2), (-11.7, .45), (-11.4, -.5), (-9.7, -.2)]


def main():
    src, dst, seed = sys.argv[1:4]; g = np.random.default_rng(int(seed)); P, F, K = W.read(src); body, kinds = R.solid(m, P, F, K); s = .08; xs, zs = np.arange(-20.4, -9.7, s), np.arange(-4, 3.2, s); X, Z = np.meshgrid(xs, zs, indexing="ij"); face = np.interp(xs, *zip(*FACE))[:, None]; line = np.interp(xs, *zip(*LINE))[:, None]
    lump = lambda r: (lambda a: a / a.std())(nd.gaussian_filter(g.normal(size=X.shape), r / s)); step = np.round(lump(.5) * 1.2) * .05; out = Z - face; T = line + step + .035 * lump(.25) - .12 * np.clip(out - .2, 0, 3) + .16 * np.clip(lump(.45) - .9, 0, 1.2) * np.clip(out / .3, 0, 1); T = np.where(out < -.6, 40, T); cut = O.field(X, Z, T, 95.0).as_original(); kinds[cut.original_id()] = 1; r = body - cut; parts = sorted(r.decompose(), key=lambda t: -t.volume()); R.save(m, parts[0], kinds, dst, True, .0004); print("taken", round(body.volume() - parts[0].volume(), 2), "m3", len(parts), parts[0].status())


if __name__ == "__main__": main()

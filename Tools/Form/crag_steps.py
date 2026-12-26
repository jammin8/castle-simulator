import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R


def stone(g, x, z, y, long, wide, turn, deep=.8):
    n = int(g.integers(6, 9)); a = np.sort((np.arange(n) + g.uniform(-.28, .28, n)) * 2 * np.pi / n); r = 1 / np.maximum(np.abs(np.cos(a)) , np.abs(np.sin(a))) ** .8 * g.uniform(.9, 1.06, n); p = np.c_[np.cos(a) * r * long / 2, np.sin(a) * r * wide / 2]
    t = np.radians(turn + g.uniform(-9, 9)); c, s = np.cos(t), np.sin(t); p = p @ np.array([[c, s], [-s, c]]); tilt = g.normal(0, .02, 2); top = np.c_[p[:, 0] + x, y + p @ tilt, p[:, 1] + z]; cut = g.uniform(.05, .12)
    low = np.c_[p[:, 0] * 1.1 + x, np.full(n, y - cut * 1.6) + g.uniform(-.05, .03, n), p[:, 1] * 1.12 + z]; foot = np.c_[p[:, 0] * 1.2 + x + g.normal(0, .04), np.full(n, y - deep), p[:, 1] * 1.25 + z]
    return m.Manifold.hull_points(np.vstack([top, low, foot]).astype(float))


def main():
    dst, spec, seed = sys.argv[1], sys.argv[2], int(sys.argv[3]); g = np.random.default_rng(seed)
    body = m.Manifold.batch_boolean([stone(g, *map(float, q.split(","))) for q in spec.split(";")], m.OpType.Add).as_original(); R.save(m, body, {body.original_id(): 1}, dst, True, 0); print(body.status(), body.num_tri(), round(body.volume(), 2))


if __name__ == "__main__": main()

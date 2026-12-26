import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W


def main():
    src, dst = sys.argv[1:3]; P, F, K = W.read(src); rock, kinds = R.solid(m, P, F, K); g = np.random.default_rng(77)
    for q in sys.argv[3:]:
        x0, x1, y0, y1, z0, z1 = map(float, q.split(",")); c = np.array([(x, y, z) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]) + g.uniform(-.12, .12, (8, 3)); b = m.Manifold.hull_points(c.astype(np.float32)).as_original(); kinds[b.original_id()] = 1; v = rock.volume(); rock = rock + b; print(q, "added", round(rock.volume() - v, 2), rock.status())
    R.save(m, rock, kinds, dst, True, .0003)


if __name__ == "__main__": main()

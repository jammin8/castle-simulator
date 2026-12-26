import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W


def main():
    src, dst = sys.argv[1:3]; P, F, K = W.read(src); rock, kinds = R.solid(m, P, F, K)
    for q in sys.argv[3:]:
        cx, cz, x, z, y, out, a, b = map(float, q.split(",")); d = np.array([x - cx, z - cz]); r = np.hypot(*d); d /= r; s = np.array([-d[1], d[0]]); pts = []
        for h, wide, tilt in ((y, 1.0, 0), (y + 2.6, 1.12, 0), (y + 4.5, 1.3, 0)):
            for t, w, drop in ((r - .1, a, 0), (r + out, b, .35)): pts += [(cx + d[0] * t + s[0] * k * w * wide / 2, h - (drop + .12 * k if h == y else 0), cz + d[1] * t + s[1] * k * w * wide / 2) for k in (-1, 1)]
        c = m.Manifold.hull_points(np.array(pts, np.float32)).as_original(); kinds[c.original_id()] = 1; v = rock.volume(); rock = rock - c; print(q, "taken", round(v - rock.volume(), 2))
    parts = rock.decompose(); keep = [p for p in parts if p.num_tri() > 300 and p.volume() > 1]; print("pieces", len(parts), "kept", len(keep)); rock = m.Manifold.batch_boolean(keep, m.OpType.Add) if len(keep) > 1 else keep[0]; R.save(m, rock, kinds, dst, True, .0003)


if __name__ == "__main__": main()

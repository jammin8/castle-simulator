import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W


def main():
    src, dst, roads, name, half, x0, x1 = sys.argv[1:8]; half, x0, x1 = float(half), float(x0), float(x1); foot = half + float(os.environ.get("SLOPE", .9)); line = [np.array(l.split()[4:], float).reshape(-1, 3) for l in open(roads) if l.startswith("road " + name + " ")][0]; P, F, K = W.read(src); cut, kinds = R.solid(m, P, F, K); strip = []
    for a, b in zip(line, line[1:]):
        if max(a[0], b[0]) < x0 or min(a[0], b[0]) > x1: continue
        q = []
        for c in (a, b):
            for t in np.linspace(0, 2 * np.pi, 17)[:-1]: u = np.array([np.cos(t), np.sin(t)]); q += [(c[0] + u[0] * half, c[1] + 3, c[2] + u[1] * half), (c[0] + u[0] * half, c[1] - .05, c[2] + u[1] * half), (c[0] + u[0] * foot, c[1] - 1.6, c[2] + u[1] * foot), (c[0] + u[0] * foot, c[1] - 6, c[2] + u[1] * foot)]
        strip.append(m.Manifold.hull_points(np.array(q, np.float32)))
    tool = m.Manifold.batch_boolean(strip, m.OpType.Add).as_original(); kinds[tool.original_id()] = 0; r = cut - tool; parts = sorted(r.decompose(), key=lambda t: -t.volume()); print("volume", round(cut.volume(), 1), "to", round(r.volume(), 1), "pieces", len(cut.decompose()), "to", len(parts), "small", [round(t.volume(), 2) for t in parts[-4:]]); R.save(m, r, kinds, dst, False, .0004)


if __name__ == "__main__": main()

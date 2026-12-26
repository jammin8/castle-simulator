import os, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W, crag_one as O, plan


def main():
    src, dst, profile = sys.argv[1:4]; X0, Z0, S = -52.0, -128.0, .1; h = np.load(profile)["13"].T.astype(float); lost = np.isnan(h); i = nd.distance_transform_edt(lost, return_distances=False, return_indices=True); h = h[tuple(i)]; h = nd.grey_opening(h, 15); h = np.minimum(h, nd.gaussian_filter(nd.minimum_filter(h, 5), 2) + .1)
    x, z = X0 + np.arange(h.shape[0]) * S, Z0 + np.arange(h.shape[1]) * S; X, Z = np.meshgrid(x, z, indexing="ij"); wall = np.full(X.shape, 99.0)
    for w in plan.WALLS.values():
        for a, c in zip(w["line"], w["line"][1:]): dx, dz = c[0] - a[0], c[1] - a[1]; k = np.clip(((X - a[0]) * dx + (Z - a[1]) * dz) / (dx * dx + dz * dz), 0, 1); wall = np.minimum(wall, np.hypot(X - a[0] - k * dx, Z - a[1] - k * dz) - w["thick"] / 2)
    for w in plan.TOWERS.values(): wall = np.minimum(wall, (np.maximum(abs(X - w["at"][0]), abs(Z - w["at"][1])) if w["shape"] == "square" else np.hypot(X - w["at"][0], Z - w["at"][1])) - w["radius"])
    ramp = lambda d, a, b: np.clip((d - a) / (b - a), 0, 1); hold = ramp(X, -49.5, -47) * ramp(-X, -54, -52.6) * ramp(Z, -119.5, -118.3) * ramp(wall, 1.6, 2.6) * np.maximum(ramp(-X, -5.0, -4.3), ramp(X, 11.0, 11.7)); side = int(round(float(os.environ.get("SIDE", 0)) / S)); wide = nd.minimum_filter(h, footprint=np.hypot(*np.mgrid[-side:side + 1, -side:side + 1]) <= side + .1) if side else h; low = wide - float(os.environ.get("UNDER", .5)) + (1 - hold) * 9
    floor = np.where(X < 52, nd.minimum_filter1d(np.where((Z > -118) & (Z < -104), h, 99), 141, axis=1), 99); low = np.where(h > floor + 4.2, low + 2 * (h - floor - 4.2), low); s = 2; P, F, K = W.read(src); old, kinds = R.solid(m, P, F, K); tool = O.field(X[::s, ::s], Z[::s, ::s], low[::s, ::s], 95.0).as_original(); kinds[tool.original_id()] = 1; parts = sorted((old - tool).decompose(), key=lambda t: -t.volume()); print("pieces", [round(t.volume(), 2) for t in parts[:6]], len(parts), "volume", round(old.volume(), 1), "to", round(parts[0].volume(), 1)); R.save(m, parts[0], kinds, dst, True, .0004)


if __name__ == "__main__": main()

import os, subprocess, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W, crag_blocks as C, crag_body as B, crag_one as O
PLACES = {
    "A": dict(name="edge-A", span=(-46.6, -25.0), up=9.6, high=11.2, brow=(5.4, 10.6), foot=((-47, 4.2), (-24, 4.4)), fall=-33.0, ribs=[(-42.0, .15, 1.8, 2.6, .5, .3, 0), (-36.4, -.1, 1.5, 3, -.5, 0, 0), (-30.2, .2, 2.1, 2.4, .6, .3, 0)], calm=[(-39.6, 7.0, 1.8, 1.4), (-31.8, 6.4, 1.6, 1.3)], seeds=(301, 311), tri=90000),
    "B": dict(name="edge-B", after="edge-A", seam=-25.0, span=(-25.1, 2.9), up=9.6, high=11.2, brow=(5.4, 10.6), foot=((-26, 4.2), (4, 3.8)), fall=-15.0, ribs=[(-21.4, .1, 1.6, 2.6, .6, 0, 0), (-15.6, -.15, 1.9, 3, -.5, .3, 0), (-9.2, .2, 1.7, 2.4, .5, .3, 0)], calm=[(-18.4, 6.4, 1.9, 1.5), (-11.6, 7.4, 1.7, 1.9)], seeds=(303, 313), tri=110000),
    "C": dict(name="edge-C", span=(11.8, 36.0), up=7.6, high=11.2, brow=(5.4, 11.0), foot=((13, 5.0), (37, 4.0)), fall=27.0, ribs=[(13.2, 0, 1.2, 2.6, .2, 0, 0), (20.0, .1, 1.7, 2.6, .5, 0, 0), (24.8, -.1, 1.4, 3, -.5, 0, 0), (30.6, .2, 2.0, 2.4, .6, .3, 0)], calm=[(22.6, 7.0, 1.7, 1.5), (32.8, 6.6, 1.8, 1.4)], seeds=(305, 315), tri=90000),
    "D": dict(name="edge-D", after="edge-C", seam=36.0, span=(35.9, 56.6), up=6.2, high=11.2, brow=(5.4, 10.6), foot=((35, 4.6), (58, 3.2)), fall=50.0, ribs=[(39.8, .15, 1.8, 2.6, .5, .3, 0), (45.4, -.1, 1.5, 3, -.5, 0, 0), (51.6, .1, 1.9, 2.4, .6, 0, 0)], calm=[(42.0, 6.8, 1.9, 1.4), (49.0, 6.2, 1.6, 1.4)], seeds=(307, 317), tri=90000),
}
AT = -114.0


def main():
    src, now, keep, draw, dst = sys.argv[1:6]
    place = dict(PLACES[os.environ["PLACE"]], turn=0.0, at=(0.0, AT), lip=.9, reach=7.0, toe=[(-99, 9), (99, 9)]); x0, x1 = place["span"]; up = place["up"]
    P, F, K = W.read(src); o3 = np.array([0, up, AT]); old, kinds = R.solid(m, P - o3, F, K)
    G = .2; X, Z = np.meshgrid(np.arange(x0 - 1, x1 + 1.01, G), np.arange(-9, 16.01, G), indexing="ij"); wz = Z + AT
    A = np.fromfile(draw, "<f4").reshape(-1, 1041).astype(float); H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); E = 3 - np.fromfile(keep, "u1").reshape(1153, 1025) / 40.0
    at = lambda M, k, ox, oz, x, z, q=1: nd.map_coordinates(M, [(z + oz) * k, (x + ox) * k], order=q, mode="nearest")
    plan_ = at(A, 2, 260, 320, X, wz); land = at(H, 4, 256, 312, X, wz); e = at(E, 2, 256, 312, X, wz); D = C.far_from_walls(X, wz)
    xs = X[:, 0]; zs = Z[0]; near = (zs > -4.5) & (zs < 4.2); fine = at(A, 2, 260, 320, X, wz, 1); drop = np.where(near, fine - np.roll(fine, -5, 1), -9); edge = zs[drop.argmax(1)] + .3; edge = nd.gaussian_filter1d(nd.median_filter(edge, 11, mode="nearest"), 4, mode="nearest"); big = drop.max(1)
    edge = np.minimum(edge, np.array([zs[np.where(D[i] < 7.6)[0].min()] if (D[i] < 7.6).any() else 99 for i in range(len(xs))]) - .5)
    back = np.array([np.interp(edge[i] - 3.5, zs, nd.gaussian_filter1d(land[i], 4)) for i in range(len(xs))]); top = np.array([np.interp(edge[i] - .6, zs, plan_[i]) for i in range(len(xs))]); top = np.minimum(nd.gaussian_filter1d(top, 5, mode="nearest"), nd.gaussian_filter1d(back, 5, mode="nearest") + .55)
    top = np.where((xs > -.4) & (xs < 3.2), np.minimum(top, 15.75), top)
    foot = np.array([np.median(np.r_[plan_[i][(zs > edge[i] + .9) & (zs < edge[i] + 2.6)]]) for i in range(len(xs))]); print("edge z", np.round(edge[::10] + AT, 1), "top", np.round(top[::10], 1), "foot", np.round(foot[::10], 1))
    T = np.repeat((top - up)[:, None], len(zs), 1); tmp = dst[:dst.rfind("/") + 1] + place["name"] + "-body.npz"
    if os.environ.get("STEP") == "body": Ml = B.body(X, Z, G, T * 0 - 9, T, T, edge - .9, x0, x1, place, np.eye(3))[0]; q = Ml.to_mesh(); np.savez(tmp, v=np.asarray(q.vert_properties)[:, :3], t=np.asarray(q.tri_verts)); print("body", Ml.num_tri()); return
    q = np.load(tmp); Ml = m.Manifold(m.Mesh(q["v"], q["t"])); print("body", Ml.num_tri(), Ml.status())
    rnd = lambda s, k: (lambda r: r / r.std())(nd.gaussian_filter(np.random.default_rng(k).normal(size=X.shape), s))
    into = np.clip((edge[:, None] - .2 - Z) / 1.2, 0, 1); lid = np.minimum(plan_, top[:, None]) - up; lid = np.where(Z > edge[:, None] - .6, top[:, None] - up, lid) + .07 * rnd(4, 5) + .04 * rnd(1.6, 6); lid = np.where(e < 1.6, np.minimum(lid, land - up - .12), lid)
    zone = O.block((x0, -20, -5.6), (x1, 40, 6.5)); mass = (Ml ^ zone) - O.field(X, Z, lid, 50.0)
    clear = np.where((Z > edge[:, None] - .1) & (Z < edge[:, None] + 3.4) & (D > 6.8), plan_ - up - .1 + .07 * rnd(3, 7) + .05 * rnd(1.4, 8), 45.0); d2 = np.clip(Z - edge[:, None] - 1.9, 0, 9); clear = np.minimum(clear + 1.6 * d2, 45); clear = np.where((X < x0 + .3) | (X > x1 - .3) | ((X > 1.5) & (X < 14.6)), 45, clear)
    air = (O.field(X, Z, clear, 50.0) ^ zone).as_original(); r = old - air
    mo = mass.as_original(); kinds[mo.original_id()] = 1; kinds[air.original_id()] = 1; r = r + mo
    for i in range(6 if place["name"] == "edge-B" else 0):
        g = np.random.default_rng(40 + i); z = -118.5 + i; y = 16.5 - .55 * (i + 1); h = 0.0; far = 1.04 + (1.2 if i == 5 else 0); cs = []
        while h < 5:
            t = g.uniform(.28, .75); w = [.31 + g.uniform(0, .07) + (g.uniform(.0, .22) if h > .5 else 0) + .05 * h for _ in range(4)]; q = [(-1 + sx * (w[k0 + 2 * (sx > 0)] + tilt * g.uniform(-.02, .07)), y + h + tilt * (t + .02) - .01 * (h > 0), z - .03 + k0 * (far + .03)) for sx in (-1, 1) for k0 in (0, 1) for tilt in (0, 1)]; cs.append(m.Manifold.hull_points((np.array(q) - o3).astype(np.float32))); h += t
        c = m.Manifold.batch_boolean(cs, m.OpType.Add).as_original(); kinds[c.original_id()] = 1; r = r - c
    parts = r.decompose(); big_ = max(parts, key=lambda v: v.num_tri()); keep_ = [p for p in parts if p.num_tri() > 2000]; print("pieces", len(parts), "kept", len(keep_), old.num_tri(), "to", r.num_tri()); r = m.Manifold.batch_boolean(keep_, m.OpType.Add) if len(keep_) > 1 else big_
    R.save(m, r, kinds, dst, True, .0003); print(subprocess.run([os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../Build/Form/tmp/rock_untangle'), dst, dst, str(x0 - .4), str(x1 + .4), '-9', '15.5'], capture_output=True, text=True, check=True).stdout.strip())
    Pq, Fq, Kq = W.read(dst); Pq = Pq + o3; open(dst, "wb").write(b"VMSH" + np.array([len(Pq), len(Fq)], "<u4").tobytes() + Pq.astype("<f8").tobytes() + Fq.astype("<i4").tobytes() + Kq.astype("u1").tobytes() + np.zeros(len(Fq), "<i4").tobytes())


if __name__ == "__main__": main()

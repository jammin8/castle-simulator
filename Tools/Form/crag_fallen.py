import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_body as B, crag_mass as M
from scipy.spatial import ConvexHull


def read(path, names, label):
    b = np.memmap(path, "u1", "r"); n, t = (int(k) for k in np.frombuffer(b[4:12].tobytes(), "<u4")); a = 12; P = np.frombuffer(b[a:a + n * 24], "<f8").reshape(-1, 3); a += n * 24; T = np.frombuffer(b[a:a + t * 12], "<i4").reshape(-1, 3); a += t * 13; G = np.frombuffer(b[a:a + t * 4], "<i4"); r = {}
    if names == 'parts':
        for k in np.unique(G): r[f'part {k}'] = P[np.unique(T[G == k])]
        return r
    for l in open(names):
        q = l.split(maxsplit=2)
        if q[0] == "tag" and label in l: r[q[2].rsplit(" ", 1)[0]] = P[np.unique(T[G == int(q[1])])]
    return r


def block(g, p, v, say, GR):
    c = p.mean(0); lo, hi = p.min(0) - [0, M.num('FOOT', 1.8), 0], p.max(0); h = ConvexHull(p); e = p - c; w, U = np.linalg.eigh(np.cov(e[:, [0, 2]].T)); long = np.array([U[0, 1], 0, U[1, 1]]); dip = np.radians(g.uniform(12, 32)); around = g.uniform(0, 2 * np.pi); bed = B.unit([np.sin(dip) * np.cos(around), np.cos(dip), np.sin(dip) * np.sin(around)]); face = B.unit(long - bed * (long @ bed)); side = np.cross(bed, face); planes = []
    for a in (face, -face, side, -side, bed): t = B.unit(a + g.normal(0, .1, 3)); planes.append((t, np.quantile(p @ t, 1) - g.uniform(.05, .13) * np.ptp(p @ t)))
    for _ in range(int(g.integers(4, 7))): t = B.unit(g.choice([-1, 1], 3) * [g.uniform(.3, 1), g.uniform(.1, .9), g.uniform(.3, 1)] * [1, np.sign(g.random() - .15), 1]); planes.append((t, np.quantile(p @ t, 1) - g.uniform(.06, .17) * np.ptp(p @ t)))
    axes = [np.arange(lo[k] - .5, hi[k] + .5, v) for k in range(3)]; axes = [a[:len(a) // 2 * 2] for a in axes]; q = [axes[0][:, None, None].astype(np.float32), axes[1][None, :, None].astype(np.float32), axes[2][None, None, :].astype(np.float32)]; d = np.full([len(a) for a in axes], 9, np.float32); hull = d.copy()
    for t, o in planes: d = np.minimum(d, (o - q[0] * t[0] - q[1] * t[1] - q[2] * t[2]).astype(np.float32))
    for t in np.unique(h.equations.round(3), axis=0): hull = np.minimum(hull, (-t[3] - q[0] * t[0] - q[1] * t[1] - q[2] * t[2]).astype(np.float32))
    S = np.clip(np.minimum(d, hull + .1) / v + .5, 0, 1).astype(np.float32); X, Z = np.meshgrid(axes[0], axes[2], indexing='ij'); G = GR[np.round((Z + 312) * 4).astype(int), np.round((X + 256) * 4).astype(int)]; y = axes[1][None, :, None]; low = y < G[:, None, :] + M.num('STAND', 3.2); fill = np.maximum.accumulate(np.where(low, S, 0)[:, ::-1], axis=1)[:, ::-1]; S = np.where(low & (y > lo[1] + .1), np.maximum(S, fill), S).astype(np.float32); os.environ.update(CLEFT="0", PACKS="1.2,3.5", DEEP="30,40", WIDE="30,40", BEDS=".12,1.6"); new = M.carve(g, q, S, v, say, S, (bed, face)); new = B.weathered(new, g, v, (0, -1, 0)).astype(np.float32)
    for k in range(3): i = [slice(None)] * 3; i[k] = [0, 1, -2, -1]; new[tuple(i)] = 0
    s, said = B.surface(new, np.c_[np.eye(3) * v, [a[0] for a in axes]], int(M.num("TRI", 3000))); b = np.array(s.bounding_box()).reshape(2, 3); k = (hi - lo) / (b[1] - b[0]); s = s.translate((-b[0]).tolist()).scale(k.tolist()).translate(lo.tolist()).as_original(); say('stretch', k.round(2).tolist()); V = s.to_mesh().vert_properties; say(len(planes), "faces, dip", round(np.degrees(dip)), "size", np.ptp(V, axis=0).round(1).tolist(), "was", (hi - lo).round(1).tolist(), "m3", round(s.volume(), 1), "was", round(h.volume, 1), "tris", s.num_tri(), s.status()); return s


def main():
    world, names, dst, seed, ground = sys.argv[1:6]; GR = np.load(ground)["G"].astype(float); say = lambda *a: print(*a, flush=True); l = read(world, names, "Goat Fold block"); kinds = {}; r = []
    for k, (n, p) in enumerate(sorted(l.items())): say(n); s = block(np.random.default_rng(int(seed) + k), p, M.num("VOX", .07), say, GR); kinds[s.original_id()] = 2; r.append(s)
    R.save(m, m.Manifold.batch_boolean(r, m.OpType.Add), kinds, dst, False, .0004)


if __name__ == "__main__": main()

import os, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_climb as K, crag_one as O


def block(g, c, size, turn=None, roof=None, n=14):
    p = g.normal(size=(n, 3)); p /= np.abs(p).max(1, keepdims=True) ** .8 * np.linalg.norm(p, axis=1, keepdims=True) ** .2; p = np.sign(p) * np.abs(p) ** .55 * g.uniform(.86, 1.05, (n, 3)) * np.array(size) / 2
    if roof is not None: p[:, 1] = np.minimum(p[:, 1], size[1] / 2 - np.tan(np.radians(roof)) * np.clip(p[:, 2] + size[2] * .5, 0, None))
    a = g.uniform(-.35, .35) if turn is None else turn; t = g.normal(0, .12, 2) if turn is None else (g.normal(0, .05), g.normal(0, .05)); ca, sa = np.cos(a), np.sin(a); R = np.array([[ca, 0, sa], [0, 1, 0], [-sa, 0, ca]]) @ np.array([[1, -t[0], 0], [t[0], 1, -t[1]], [0, t[1], 1]]); return m.Manifold.hull_points((p @ R.T + np.array(c)).astype(float))


def wave(g, shape, s, gap):
    a = nd.gaussian_filter(g.normal(size=shape), gap / s / 2.3); return a / a.std()


def main():
    src, dst, seed = sys.argv[1], sys.argv[2], int(sys.argv[3]); g = np.random.default_rng(seed); d = np.load(src); s = .05; box = (-20., -8.5, -1.2, 4.6); H, W = K.heights(d["v"], d["t"], box, s, 11.6); own = np.where(W >= 0, d["g"][np.maximum(W, 0)], -1); rock = own <= 1; rock &= own >= 0; built = ~rock
    X, Z = np.meshgrid(box[0] + (np.arange(H.shape[0]) + .5) * s, box[2] + (np.arange(H.shape[1]) + .5) * s, indexing="ij"); far = nd.distance_transform_edt(~nd.binary_opening(built, iterations=2)) * s; R = np.where(rock, H, np.nan); at = lambda x, z: H[int((x - box[0]) / s), int((z - box[2]) / s)]
    stones, flakes = [], []
    line = np.interp(X, [-19.6, -18.6, -17.6, -16.4, -15.2, -14.3, -13.4, -12.2, -11.4, -10.9], [0, 9.42, 9.4, 9.42, 9.3, 9.24, 9.22, 9.4, 9.55, 0]) + .05 * wave(g, H.shape, s, .9) + .10 * wave(g, H.shape, s, 2.4); cover = np.interp(X, [-19, -18.6, -17.9, -17.3, -16.9, -16.3, -15.6, -15.2, -14.6, -14.1, -13.5, -12.6, -11.3, -10.9], [0, .7, 1, .55, 0, .9, 1, .25, .0, .8, 1, 1, 1, 0]) + .22 * wave(g, H.shape, s, .7); slope = .62 + .1 * wave(g, H.shape, s, .8); top = line - slope * far; h0 = np.nan_to_num(H, nan=99); drop = h0 - nd.minimum_filter(np.where(rock, h0, 99), 7); jam = np.zeros(H.shape, bool); shelf = rock & (H > 8.4) & (drop < .4)
    earth = shelf & (cover > .35) & (far < 1.1) & ((top > np.where(jam, 0, np.nan_to_num(H, nan=0)) + .02)); earth = nd.binary_opening(earth, iterations=1); keep = nd.binary_dilation(earth, iterations=2) & (rock & (drop < .5) & (H > 8.35) | built); near = nd.distance_transform_edt(earth) * s; base = np.where(jam, 8.35, np.where(built, line - .1, np.nan_to_num(H, nan=8.0))); up = np.where(earth, np.minimum(top, base + .03 + 1.1 * near), base - .12); up = np.where(built, line + .0, up); up = nd.gaussian_filter(up, .7); body = O.field(X, Z, np.where(keep, base - .45, 90.), 95.) if False else None
    lab, n = nd.label(keep); lumps = []
    for k in range(1, n + 1):
        q = lab == k
        if (q & earth).sum() * s * s < .05: continue
        z4 = q[:-1, :-1] & q[1:, :-1] & q[1:, 1:] & q[:-1, 1:]; z4 = nd.binary_opening(z4, np.ones((2, 2))); part, many = nd.label(z4)
        for r in range(1, many + 1):
            I, J = np.nonzero(part == r); idx = np.arange(q.size).reshape(q.shape); a, b, c, e = idx[I, J], idx[I + 1, J], idx[I + 1, J + 1], idx[I, J + 1]; T = np.vstack([np.c_[a, c, b], np.c_[a, e, c]]); ed = np.vstack([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]]); code = ed[:, 0] * q.size + ed[:, 1]; rim = ed[~np.isin(code, ed[:, 1] * q.size + ed[:, 0])]; edge = np.unique(rim); sub = np.where(q, up, base).ravel().copy(); sub[edge] = np.minimum(sub[edge], base.ravel()[edge] - .05); dn = np.minimum(base.ravel() - .13, sub - .06); used, F = np.unique(T, return_inverse=True); F = F.reshape(-1, 3); put = np.searchsorted(used, rim); N = len(used); V = np.vstack([np.c_[X.ravel()[used], sub[used], Z.ravel()[used]], np.c_[X.ravel()[used], dn[used], Z.ravel()[used]]]); F = np.vstack([F, F[:, ::-1] + N, np.c_[put[:, 1], put[:, 0], put[:, 0] + N], np.c_[put[:, 1], put[:, 0] + N, put[:, 1] + N]])
            o = m.Manifold(m.Mesh(V.astype(np.float32), F.astype(np.uint32)))
            if o.volume() < 0: o = m.Manifold(m.Mesh(V.astype(np.float32), F[:, ::-1].astype(np.uint32)))
            if o.status() == m.Error.NoError and o.volume() > .01: lumps.append(o.simplify(.003))
            else: print("patch left out", o.status(), len(I))
    loose = []; tries = 0
    while len(loose) < 34 and tries < 900:
        tries += 1; low_ = g.random() < .6; x, z = (g.uniform(-14.5, -9.6), 1.35 + g.exponential(.8)) if low_ else (g.uniform(-18.3, -11.4), g.uniform(-.3, 1.0)); i, j = int((x - box[0]) / s), int((z - box[2]) / s)
        if not (3 < i < H.shape[0] - 4 and 3 < j < H.shape[1] - 4): continue
        y = max(np.nan_to_num(H[i, j], nan=0), up[i, j] if earth[i, j] else 0); patch = H[i - 3:i + 4, j - 3:j + 4]; size = float(np.clip(np.exp(g.normal(np.log(.26 if low_ else .17), .45)), .1, .62 if low_ else .32))
        if low_ and own[i, j] != 1 or built[i, j] and not earth[i, j] or not (5.0 < y < 6.1 if low_ else 7.8 < y < 9.45) or not earth[i, j] and np.nanmax(patch) - np.nanmin(patch) > .3 or any(np.hypot(x - a, z - b) < .55 * (size + c) for a, b, c in loose) : continue
        loose.append((x, z, size)); stones.append(block(g, (x, y + size * .08, z), (size * g.uniform(1, 1.5), size * g.uniform(.55, .8), size), g.uniform(-3, 3), n=9))
    rubble = m.Manifold.batch_boolean(stones + flakes, m.OpType.Add); soil = m.Manifold.batch_boolean(lumps, m.OpType.Add) - rubble; print("stones", len(loose), "lumps", len(lumps), "rubble", rubble.status(), round(rubble.volume(), 2), "earth", soil.status(), round(soil.volume(), 2))
    piece = m.Manifold(m.Mesh64(d["v"], d["t"].astype(np.uint64))) if hasattr(m, "Mesh64") else m.Manifold(m.Mesh(d["v"].astype(np.float32), d["t"].astype(np.uint32))); print("piece", piece.status(), piece.num_tri()); P, F, k, t = [], [], [], []; o = 0
    for b, tag in ((rubble, 5035), (soil, 5036)): q = b.to_mesh64() if hasattr(b, "to_mesh64") else b.to_mesh(); v = np.asarray(q.vert_properties)[:, :3]; f = np.asarray(q.tri_verts); P.append(v); F.append(f + o); t.append(np.full(len(f), tag)); o += len(v)
    np.savez_compressed(dst, v=np.vstack(P).astype(float), t=np.vstack(F).astype(np.int32), g=np.concatenate(t).astype(np.int32), k=np.ones(sum(map(len, F)), np.uint8))


if __name__ == "__main__": main()

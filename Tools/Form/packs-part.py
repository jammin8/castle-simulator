
def packs(path, hit, spots, reach=1.0, gap=0.03):
    from manifold3d import Manifold, OpType
    p, t, kind, tag = mesh(path + ".vmsh"); kinds, tags = names(path + ".names"); a = p[t]; n = np.cross(a[:, 1] - a[:, 0], a[:, 2] - a[:, 0]); ny = n[:, 1] / np.maximum(np.linalg.norm(n, axis=1), 1e-12); mid = a.mean(1); out = []; rows = []
    for x, y, z, piece in spots:
        own = np.array([i for i, q in tags.items() if q[0] == piece]); f = np.flatnonzero(np.isin(tag, own) & (ny < -0.3) & (np.abs(mid - [x, y, z]).max(1) < reach)); rows.append((piece, f))
    q = np.concatenate([np.concatenate([a[f] * 0.94 + mid[f][:, None] * 0.06, mid[f][:, None]], 1).reshape(-1, 3) for _, f in rows]); w = path + ".pack"; np.c_[q - [0, 0.004, 0], np.tile([0.0, -1.0, 0.0], (len(q), 1))].astype("<f4").tofile(w + ".rays"); subprocess.run([hit, path + ".vmsh", w + ".rays", w + ".hits"], check=True); h = np.fromfile(w + ".hits", "<i4"); os.remove(w + ".rays"); os.remove(w + ".hits")
    b = p[t[h, 0]]; d = np.where(np.abs(n[h][:, 1]) > 1e-9, n[h][:, 1], 1e-9); g = b[:, 1] - (n[h][:, 0] * (q[:, 0] - b[:, 0]) + n[h][:, 2] * (q[:, 2] - b[:, 2])) / d; ok = (h >= 0) & (ny[h] > 0); fall = np.where(ok, q[:, 1] - g, 0).reshape(-1, 4); k = 0
    for piece, f in rows:
        s = fall[k:k + len(f)]; k += len(f); wide = (s.max(1) > gap) & (s.max(1) < 1.2); l = []
        for i, u in zip(f[wide], s[wide]): c = a[i]; l.append(Manifold.hull_points(np.concatenate([c + [0, 0.03, 0], np.c_[c[:, 0], np.full(3, c[:, 1].min() - u.max() - 0.35), c[:, 2]]])))
        l = [m for m in l if not m.is_empty() and m.volume() > 1e-6]
        if l: j = f[wide][0]; out.append((Manifold.batch_boolean(l, OpType.Add), piece, tags[int(tag[j])][1], kinds[int(kind[j])], float(s[wide].max())))
        else: print("   nothing to pack under", piece)
    return out

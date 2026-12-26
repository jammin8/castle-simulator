import sys, json, numpy as np

def load(path):
    raw = np.memmap(path, np.uint8, "r"); n, m = np.frombuffer(raw[4:12].tobytes(), "<u4"); n, m = int(n), int(m); o = 12
    p = np.frombuffer(raw[o:o + 24 * n].tobytes(), "<f8").reshape(-1, 3); o += 24 * n
    t = np.frombuffer(raw[o:o + 12 * m].tobytes(), "<i4").reshape(-1, 3); o += 12 * m
    k = np.array(raw[o:o + m]); o += m
    g = np.frombuffer(raw[o:o + 4 * m].tobytes(), "<i4")
    return p, t, k, g

def look(path, out=None):
    p, t, k, g = load(path); a, b, c = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
    n = np.cross(b - a, c - a); area = np.linalg.norm(n, axis=1) / 2; n = n / np.maximum(2 * area, 1e-15)[:, None]
    m = len(t); u = t.ravel().astype(np.int64); v = np.roll(t, -1, axis=1).ravel().astype(np.int64); f = np.repeat(np.arange(m), 3); w = len(p)
    same = u * w + v; s = np.sort(same); twice = np.unique(s[1:][s[1:] == s[:-1]]); bad = np.isin(same, twice)
    print("triangles", m, "edges run twice in the same direction", len(twice), flush=True)
    lo, hi = np.minimum(u, v), np.maximum(u, v); key = lo * w + hi; q = np.argsort(key, kind="stable"); ks, fs, fw = key[q], f[q], (u < v)[q]
    first = np.r_[True, ks[1:] != ks[:-1]]; at = np.flatnonzero(first); size = np.diff(np.r_[at, len(ks)]); two = at[size == 2]; x, y = fs[two], fs[two + 1]
    d = np.einsum("ij,ij->i", n[x], n[y]); back = d < -0.94
    folded = np.zeros(m, int); np.add.at(folded, x[back], 1); np.add.at(folded, y[back], 1)
    built = (k >= 18) & (k != 255)
    small = np.where(area[x] < area[y], x, y)[back]; small = np.unique(small[built[small]])
    size4 = int((size > 2).sum())
    print("edges with more than two faces", size4, " edges folded back flat", int(back.sum()), " built faces folded over a larger neighbour", len(small), "area", round(float(area[small].sum()), 2), flush=True)
    mean = (a + b + c) / 3; wrong = np.unique(f[bad]); every = np.unique(np.r_[small, wrong]); every = every[area[every] > 1e-4]
    names = {}
    for i, l in enumerate(open(path.replace(".vmsh", ".names"))):
        q = l.rstrip("\n").split(None, 1); names[int(q[0]) if len(q) > 1 and q[0].lstrip("-").isdigit() else i] = q[-1] if q else ""
    get = lambda i: names.get(int(i), "?")
    tags, many = np.unique(g[every], return_counts=True)
    for i in np.argsort(-many)[:25]:
        e = every[g[every] == tags[i]]; e = e[np.argmax(area[e])]; print(f"{many[i]:6d} over 1 cm²  {str(get(tags[i]))[:60]:60s} largest {area[e]:.4f} m² at {mean[e].round(2).tolist()}")
    if out: np.save(out, every)

look(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)

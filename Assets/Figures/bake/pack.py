import sys, os, pickle, glob, json, struct
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from forge import *
from kits import KITS
bpy.ops.wm.read_factory_settings(use_empty=True)
W = HOME + "/work/"
CAP = [4096, 1536, 512, 128, 64]
def bones(m, k):
    J, W_ = m.J.copy(), m.W.copy(); o = np.argsort(-W_, 1, kind="stable"); J, W_ = np.take_along_axis(J, o, 1), np.take_along_axis(W_, o, 1); W_[:, k:] = 0; W_ /= np.maximum(W_.sum(1, keepdims=True), 1e-9); q = np.floor(W_ * 255 + 1e-6).astype(int); q[:, 0] += 255 - q.sum(1); J[q == 0] = 0; return J, q
def octa(n):
    n = unit(np.where((np.abs(n).sum(1, keepdims=True) > 1e-6) & np.isfinite(n).all(1, keepdims=True), n, [0., 1., 0.])); n = n / np.abs(n).sum(1, keepdims=True); s = np.where(n[:, :2] >= 0, 1, -1); f = (1 - np.abs(n[:, [1, 0]])) * s; return np.where(n[:, 2:3] < 0, f, n[:, :2])
def encode(m, level, down):
    a = np.zeros(len(m.P), np.dtype([("p", "<i2", 3), ("w", "<u2"), ("j", "u1", 4), ("k", "u1", 4), ("n", "<i2", 2), ("t", "<u4"), ("u", "<u2", 2), ("c", "u1", 4)])); assert a.itemsize == 32
    a["p"] = np.clip(np.round(m.P * 8192), -32767, 32767); a["w"] = m.mat + (np.clip(np.round(m.loose * 127), 0, 127).astype(int) << 8); J, q = bones(m, [4, 2, 2, 1, 1][level]); a["j"], a["k"] = J, q
    a["n"] = np.round(octa(np.nan_to_num(m.N, nan=.577)) * 32767); uv = m.UV + 2 * (1 - m.at[:, None]); a["u"] = np.round(np.clip(uv, 0, 7.99) * 8191.875); a["c"][:, 0] = np.clip(m.wear, 0, 1) * 255; a["c"][:, 1] = np.clip(m.ao, 0, 1) * 255; a["c"][:, 2] = np.clip(m.thin, 0, 1) * 255; a["c"][:, 3] = m.tint; a["t"] = down; return a
def comps(m):
    key = np.unique(np.round(m.P * 5e3).astype(np.int64), axis=0, return_inverse=True)[1].ravel(); g = np.arange(key.max() + 1)
    def find(x):
        while g[x] != x: g[x] = g[g[x]]; x = g[x]
        return x
    for f in key[m.F]: a, b, c = find(f[0]), find(f[1]), find(f[2]); g[b] = a; g[find(c)] = a
    r = np.array([find(x) for x in key[m.F[:, 0]]]); out = []
    for c in np.unique(r):
        F = m.F[r == c]; u, inv = np.unique(F, return_inverse=True); q = m.pick(u); q.F = inv.reshape(-1, 3); e1 = q.P[q.F[:, 1]] - q.P[q.F[:, 0]]; e2 = q.P[q.F[:, 2]] - q.P[q.F[:, 0]]; out.append((np.linalg.norm(np.cross(e1, e2), axis=1).sum() / 2, q))
    return sorted(out, key=lambda x: -x[0])
V, I, table, over, kept = [], [], {}, [], {}; vb = ib = 0
def glide(m, name, level):
    if (name, level + 1) not in kept: return np.full(len(m.P), 0xFFFFFFFF, np.uint32)
    q = kept[(name, level + 1)]; I_, D = near(m.P, q.P, 10); cost = D + .03 * (1 - (m.N[:, None] * q.N[I_]).sum(2)) + .02 * (m.mat[:, None] != q.mat[I_]); return (table[(name, level + 1)][0] + np.take_along_axis(I_, cost.argmin(1)[:, None], 1)[:, 0]).astype(np.uint32)
def store(name, level, m):
    global vb, ib
    F = m.F; bad = (F[:, 0] == F[:, 1]) | (F[:, 1] == F[:, 2]) | (F[:, 0] == F[:, 2]); F = F[~bad]; u, inv = np.unique(F, return_inverse=True); m = m.pick(u); F = inv.reshape(-1, 3)
    if len(m.P) > CAP[level]:
        over.append((name, level, len(m.P))); n = int(len(F) * CAP[level] / len(m.P) * .92); q = m; q.F = F; q = decimate(q, n); u, inv = np.unique(q.F, return_inverse=True); m = q.pick(u); F = inv.reshape(-1, 3)
        for _ in range(3):
            if len(m.P) <= CAP[level]: break
            m.F = F; q = decimate(m, int(len(F) * .85)); u, inv = np.unique(q.F, return_inverse=True); m = q.pick(u); F = inv.reshape(-1, 3)
        if len(m.P) > CAP[level]:
            m.F = F; keep = []; n = 0
            for _, q in comps(m):
                if n + len(q.P) <= CAP[level]: keep.append(q); n += len(q.P)
            m = join(keep); F = m.F
    a = encode(m, level, glide(m, name, level)); kept[(name, level)] = m; kept.pop((name, level + 1), None); key = (a.tobytes(), F.astype("<u2").tobytes())
    if key in seen: table[(name, level)] = seen[key]; return
    V.append(a); I.append(F.astype("<u2").ravel()); seen[key] = table[(name, level)] = (vb, len(a), ib, F.size); vb += len(a); ib += F.size
seen = {}
T = {}
for f in glob.glob(W + "trim-*.pkl"): T.update(pickle.load(open(f, "rb")))
for (n, lv), m in sorted(T.items(), key=lambda x: (x[0][0], -x[0][1])): store(n, lv, m)
names = sorted({n for n, _ in table}); dirs = [dict(name=n, levels=[list(table[(n, l)]) if (n, l) in table else [0, 0, 0, 0] for l in range(5)]) for n in names]
meta = json.dumps(dict(parts=dirs, kits=KITS), separators=(",", ":")).encode(); v = np.concatenate(V).tobytes(); x = np.concatenate(I).tobytes()
with open(W + "figures.mesh", "wb") as f: f.write(b"VRFG" + struct.pack("<IIII", 1, len(meta), len(v), len(x))); f.write(meta); f.write(v); f.write(x)
st = {l: (np.mean([table[t][3] / 3 for t in table if t[1] == l]).round(), max(table[t][1] for t in table if t[1] == l)) for l in range(5)}
print("parts", len(names), "vertices MB", len(v) / 1e6, "indices MB", len(x) / 1e6, "over", over[:12], len(over)); print("mean tris / max verts", st)

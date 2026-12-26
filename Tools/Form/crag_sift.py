import sys, numpy as np
sys.path.insert(0, __file__.rsplit("/", 1)[0])
root, way, want = sys.argv[1], sys.argv[2], int(sys.argv[3]); S = ("south", "west", "north", "east"); W = np.fromfile(way, "<f4").reshape(1153, 1025); rock = 0; M = []
def load(f): b = open(f, "rb").read(); n, t = (int(v) for v in np.frombuffer(b, "<u4", 2, 4)); o = 12 + 24 * n; return np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3), np.frombuffer(b, "<i4", 3 * t, o).reshape(-1, 3), np.frombuffer(b, "u1", t, o + 12 * t), np.frombuffer(b, "<i4", t, o + 13 * t)
for s in S: rock += int(np.frombuffer(open(f"{root}/crag-{s}.vmsh", "rb").read(12), "<u4", 1, 8)[0]); M.append(load(f"{root}/crag-{s}-chips.vmsh"))
score, count = [], []
for P, F, K, G in M:
    n = G.max() + 1; C = P[F].mean(1); c = np.bincount(G, minlength=n); m = np.stack([np.bincount(G, C[:, k], n) / np.maximum(c, 1) for k in range(3)], 1); A, B, D = (P[F[:, k]] - m[G] for k in range(3)); size = np.cbrt(np.abs(np.bincount(G, (A * np.cross(B, D)).sum(1) / 6, n))); d = W[np.clip(((m[:, 2] + 312) * 2).round().astype(int), 0, 1152), np.clip(((m[:, 0] + 256) * 2).round().astype(int), 0, 1024)]; score.append(size / np.maximum(d, 2.0)); count.append((c, size, d))
total = sum(len(m[1]) for m in M); need = rock + total - want; a = np.concatenate(score); c = np.concatenate([q[0] for q in count]); o = np.argsort(a); cut = a[o][min(len(o) - 1, np.searchsorted(np.cumsum(c[o]), need))] if need > 0 else -1; size = np.concatenate([q[1] for q in count]); d = np.concatenate([q[2] for q in count]); out = a <= cut
print(f"rock {rock}, small stones {total} triangles in {len(a)} stones, all {rock + total}, over by {need}; taken out {out.sum()} stones: largest {size[out].max() if out.any() else 0:.2f} m, nearest to a path or wall {d[out].min() if out.any() else 0:.1f} m, middle distance {np.median(d[out]) if out.any() else 0:.1f} m; of stones within 5 m {np.mean(out[d < 5]):.0%} go, 5 to 12 m {np.mean(out[(d >= 5) & (d < 12)]):.0%}, beyond {np.mean(out[d >= 12]):.0%}")
if len(sys.argv) > 4:
    for s, (P, F, K, G), q in zip(S, M, score):
        k = q[G] > cut; F, K, G = F[k], K[k], G[k]; u, i = np.unique(F, return_inverse=True); F = i.reshape(-1, 3); G = np.unique(G, return_inverse=True)[1]
        open(f"{sys.argv[4]}/crag-{s}-chips.vmsh", "wb").write(b"VMSH" + np.array([len(u), len(F)], "<u4").tobytes() + P[u].astype("<f8").tobytes() + F.astype("<i4").tobytes() + K.tobytes() + G.astype("<i4").tobytes())

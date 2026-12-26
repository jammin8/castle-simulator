import numpy as np, sys
def read(path):
    b = np.memmap(path, "u1", "r"); n, m = (int(v) for v in np.frombuffer(b[4:12].tobytes(), "<u4")); o = 12 + 24 * n
    return np.frombuffer(b[12:o], "<f8").reshape(-1, 3), np.frombuffer(b[o:o + 12 * m], "<i4").reshape(-1, 3), np.frombuffer(b[o + 12 * m:o + 13 * m], "u1"), np.frombuffer(b[o + 13 * m:o + 17 * m].tobytes(), "<i4")
def angles(p, t):
    a, b, c = (p[t[:, k]] for k in range(3)); x, y, z = (np.linalg.norm(q, axis=1) for q in (b - c, c - a, a - b)); s = np.sort(np.stack([x, y, z], 1), 1); area = np.linalg.norm(np.cross(b - a, c - a), axis=1); return np.degrees(np.arcsin(np.clip(area / np.maximum(s[:, 1] * s[:, 2], 1e-30), 0, 1))), s[:, 2], area / 2
def main():
    path = sys.argv[1]; p, t, kind, tag = read(path); names, parts, kinds = {}, {}, {}
    for l in open(path[:-5] + ".names"):
        q = l.split()
        if q[0] == "tag": names[int(q[1])] = " ".join(q[2:-1]); parts[int(q[1])] = q[-1]
        elif q[0] == "kind": kinds[int(q[1])] = q[2]
    small, long_, area = angles(p, t); ok = kind != 255; thin = small < 15; print(f"thin (an angle under 15 degrees): all {100 * thin[ok].mean():.1f} %, built {100 * thin[ok & (kind >= 18)].mean():.1f} %, land {100 * thin[ok & (kind < 18)].mean():.1f} %")
    who = np.array([parts.get(i, "land") for i in range(max(names, default=0) + 1)]); own = who[tag]; own = np.where(tag == 0, "land", own)
    for w in np.unique(own): k = ok & (own == w); print(f"  {w:10s} {k.sum():9d} triangles, thin {100 * thin[k].mean():5.1f} %, middle edge {np.median(long_[k]):.2f} m, thin ones {int(thin[k].sum()):8d}")
    k = ok & thin; c = np.bincount(tag[k], minlength=len(who)); n = np.bincount(tag[ok], minlength=len(who))
    for i in np.argsort(-c)[:14]: print(f"  {names.get(i, i)} ({parts.get(i)}): {c[i]} of {n[i]} thin")
    for i in np.unique(kind[ok]): k = ok & (kind == i); print(f"  kind {kinds.get(int(i), i)}: {int(k.sum())}, thin {100 * thin[k].mean():.1f} %") if k.sum() > 20000 else None
main()

import sys
import numpy as np, manifold3d as m


def load(p):
    if not p.endswith(".vmsh"): return np.load(p)
    b = open(p, "rb").read(); n, k = np.frombuffer(b[4:12], "<u4").astype(int); return dict(v=np.frombuffer(b, "<f8", n * 3, 12).reshape(-1, 3).copy(), t=np.frombuffer(b, "<i4", k * 3, 12 + 24 * n).reshape(-1, 3).copy(), k=np.ones(k, np.uint8), g=np.ones(k, np.int32))


def solid(d):
    key = d["k"].astype(np.int64) * 100000 + d["g"]; o = np.argsort(key, kind="stable"); t, key = d["t"][o], key[o]; u, first = np.unique(key, return_index=True); base = m.Manifold.reserve_ids(len(u)); return m.Manifold(m.Mesh64(d["v"], t.astype(np.uint64), run_index=np.r_[first * 3, len(t) * 3].astype(np.uint64), run_original_id=np.arange(base, base + len(u), dtype=np.uint32))), {base + i: (int(x // 100000), int(x % 100000)) for i, x in enumerate(u)}


def main():
    a, w = solid(load(sys.argv[1])); b, w2 = solid(load(sys.argv[2])); w.update(w2); e = [float(q) for q in sys.argv[4].split(",")] if len(sys.argv) > 4 else None; b = b ^ m.Manifold.cube((e[1] - e[0], e[3] - e[2], e[5] - e[4])).translate((e[0], e[2], e[4])) if e else b; w.update({i: (1, 1) for i in b.to_mesh64().run_original_id if int(i) not in w}); r = (a + b).simplify(.0005); parts = sorted(r.decompose(), key=lambda q: -q.volume()); print("joined", r.status(), r.num_tri(), "pieces", [round(p.volume(), 4) for p in parts[:5]]); r = parts[0]; g = r.to_mesh64(); p = np.asarray(g.vert_properties)[:, :3]; f = np.asarray(g.tri_verts).astype(np.int64); q = np.arange(len(p)); q[np.asarray(g.merge_from_vert).astype(int)] = np.asarray(g.merge_to_vert).astype(int); f = q[f]; used, f = np.unique(f, return_inverse=True); f = f.reshape(-1, 3).astype(np.int32); p = p[used]; ri = np.asarray(g.run_index).astype(int) // 3; k, t = np.zeros(len(f), np.uint8), np.zeros(len(f), np.int32)
    for i, j, o in zip(ri, ri[1:], g.run_original_id): k[i:j], t[i:j] = w[int(o)]
    out = sys.argv[3]; np.savez_compressed(out + ".npz", v=p, t=f, k=k, g=t)
    with open(out + ".vmsh", "wb") as h: h.write(b"VMSH" + np.array([len(p), len(f)], "<u4").tobytes() + p.astype("<f8").tobytes() + f.astype("<i4").tobytes() + k.tobytes() + t.astype("<i4").tobytes())
    n = open(sys.argv[1].replace(".npz", ".names")).read().rstrip("\n") + "\n"; n += "" if "tag 5035 " in n else "tag 5035 wall/0/foot rubble rock\ntag 5036 wall/0/foot earth rock\n"; open(out + ".names", "w").write(n)


if __name__ == "__main__": main()

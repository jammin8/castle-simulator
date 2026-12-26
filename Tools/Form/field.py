import sys
import numpy as np
folder, out = sys.argv[1:3]; box = [float(q) for q in sys.argv[3].split(",")] if len(sys.argv) > 3 else [-200, -200, 200, 200]
h = np.fromfile(folder + "/inner.f32", "<f4").reshape(1153, 1025).astype(float); k = np.fromfile(folder + "/inner-kind.u8", "u1").reshape(1153, 1025); k = np.where(k > 17, 8, k)
i0, i1 = [int(np.clip((q + 256) * 2, 0, 1024)) for q in box[0::2]]; j0, j1 = [int(np.clip((q + 312) * 2, 0, 1152)) for q in box[1::2]]
h, k = h[j0:j1 + 1, i0:i1 + 1], k[j0:j1 + 1, i0:i1 + 1]; H, W = h.shape; x, z = np.meshgrid(np.arange(i0, i1 + 1) * 0.5 - 256, np.arange(j0, j1 + 1) * 0.5 - 312)
p = np.c_[x.ravel(), h.ravel(), z.ravel()]; a = (np.arange(H - 1)[:, None] * W + np.arange(W - 1)[None]).ravel(); b, c, d = a + 1, a + W, a + W + 1
thin = np.abs(p[a, 1] - p[d, 1]) <= np.abs(p[b, 1] - p[c, 1]); t = np.where(thin[:, None], np.c_[a, c, d, a, d, b], np.c_[a, c, b, b, c, d]).reshape(-1, 3).astype("<i4"); kind = np.repeat(k[:-1, :-1].ravel(), 2)
names = ["cliff", "slab", "broken", "boulders", "coarse_scree", "fine_scree", "gravel", "soil", "turf", "brush", "forest", "mud", "bog", "road", "bed_shallow", "bed_deep", "snow", "cut"]
with open(out, "wb") as f: f.write(b"VMSH"); np.array([len(p), len(t)], "<u4").tofile(f); p.astype("<f8").tofile(f); t.tofile(f); kind.astype("u1").tofile(f); np.zeros(len(t), "<i4").tofile(f)
open(out[:-5] + ".names", "w").write("".join(f"kind {i} {n} land\n" for i, n in enumerate(names)) + "tag 0 field land\n"); print(len(t), "triangles")

import bpy, numpy as np, os
H = os.path.expanduser("~/.t3/scratch/vesper-figures/work/"); C = S = None
for p in ("cloths", "skins", "hairs", "devices"):
    z = np.load(H + f"atlas-{p}.npz")
    if C is None: C, S = z["C"], z["S"]
    else: t = z["t"]; C[t] = z["C"][t]; S[t] = z["S"][t]
for n, a in (("atlas-color", C), ("atlas-shape", S)):
    i = bpy.data.images.new(n, a.shape[1], a.shape[0], alpha=True); i.alpha_mode = "CHANNEL_PACKED"; i.colorspace_settings.name = "Non-Color"; i.pixels.foreach_set((a[::-1].astype(np.float32) / 255).ravel()); i.filepath_raw = H + n + ".png"; i.file_format = "PNG"; i.save()
    j = bpy.data.images.new(n + "s", 1024, 1024); j.colorspace_settings.name = "Non-Color"; b = a[::-1][::4, ::4].astype(np.float32) / 255; b = b.copy(); b[..., 3] = 1; j.pixels.foreach_set(b.ravel()); j.filepath_raw = H + n + "-small.png"; j.file_format = "PNG"; j.save()

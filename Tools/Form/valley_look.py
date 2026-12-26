import json, os, sys
import numpy as np
from PIL import Image
import plan
folder, out = sys.argv[1], sys.argv[2]; os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
H = np.fromfile(folder + "/inner.f32", "<f4").reshape(1153, 1025).astype(float); K = np.fromfile(folder + "/inner-kind.u8", "u1").reshape(1153, 1025)
views = dict(all=(-150, 150, -175, 175), south=(-70, 110, -10, 100), west=(-140, -45, -60, 60), ditch=(-60, 100, -130, -70), approach=(-60, 66, -4, 80), stream=(55, 125, -110, 60), hairpins=(-140, -70, -140, 20), doors=(-90, -45, -50, -12), north=(-50, 55, -118, -92), gate=(-24, 44, -2, 38), farm=(28, 108, 0, 80), westgate=(-60, -10, -14, 30), ridge=(-150, -110, -105, -30), waterdoor=(48, 112, -112, -20))
from valley import KIND
tint = {KIND[k]: c for k, c in dict(cliff=(150, 150, 158), slab=(155, 155, 160), broken=(165, 158, 150), boulders=(150, 145, 140), coarse_scree=(172, 168, 160), fine_scree=(180, 176, 166), gravel=(190, 185, 170), soil=(170, 155, 135), turf=(165, 180, 150), mud=(130, 115, 95), bog=(130, 145, 110), road=(205, 180, 130), bed_shallow=(130, 165, 200), bed_deep=(90, 130, 180), cut=(190, 140, 128)).items()}
gz, gx = np.gradient(H, 0.5); n = np.stack([-gx, np.ones_like(H), -gz], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
shade = 0.3 + 0.75 * np.clip(n @ (np.array([-0.55, 0.6, -0.58]) / np.linalg.norm([0.55, 0.6, 0.58])), 0, 1)
base = np.zeros(H.shape + (3,)); base[:] = (170, 170, 170)
for k, c in tint.items(): base[K == k] = c
lines = np.abs(np.round(H) - H) < np.maximum(np.hypot(gx, gz) * 0.18, 0.012)
C = np.clip(base * shade[..., None], 0, 255); C[lines] *= 0.72
for name, (x0, x1, z0, z1) in views.items():
    c = C[int((z0 + 312) * 2):int((z1 + 312) * 2), int((x0 + 256) * 2):int((x1 + 256) * 2)].astype("u1"); im = Image.fromarray(c); s = 1300 / max(im.size); im.resize((int(im.width * s), int(im.height * s)), Image.LANCZOS).save(f"{out}-{name}.png")

if os.path.exists(folder + "/before.f32"):
    A = np.fromfile(folder + "/before.f32", "<f4").reshape(H.shape); d = np.clip((H - A) / 5, -1, 1); C = np.clip(shade, 0, 1)[..., None] * 215 * np.stack([1 - np.maximum(-d, 0) * .2 - np.maximum(d, 0) * .8, 1 - np.abs(d) * .7, 1 - np.maximum(d, 0) * .2 - np.maximum(-d, 0) * .8], -1); C[lines] *= .8
    x0, x1, z0, z1 = views["all"]; Image.fromarray(np.clip(C, 0, 255)[int((z0 + 312) * 2):int((z1 + 312) * 2), int((x0 + 256) * 2):int((x1 + 256) * 2)].astype("u1")).resize((1110, 1295), Image.LANCZOS).save(out + "-change.png")

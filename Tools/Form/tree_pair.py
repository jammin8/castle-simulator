import sys
from PIL import Image, ImageDraw
import numpy as np
photo, box, mode, clay, black, out = sys.argv[1:7]
im = Image.open(photo).convert("RGB"); w, h = im.size; b = [float(v) for v in box.split(",")]; im = im.crop((int(b[0] * w), int(b[1] * h), int(b[2] * w), int(b[3] * h)))
c, k = Image.open(clay).convert("RGB"), Image.open(black).convert("RGB"); H = c.size[1]; im = im.resize((round(im.size[0] * H / im.size[1]), H), Image.LANCZOS)
a = np.asarray(im).astype(float) / 255; lum = a @ [0.3, 0.59, 0.11]
if mode == "dark": tree = lum < float(sys.argv[7])
else:
    from PIL import ImageFilter
    sky = np.asarray(Image.fromarray((lum * 255).astype("u1")).filter(ImageFilter.GaussianBlur(H / 26))).astype(float) / 255
    tree = (lum < sky - float(sys.argv[7])) | ((a[..., 2] - a[..., 0] < 0.02) & (lum < 0.62))
s = Image.fromarray(np.where(tree, 0, 255).astype("u1")).convert("RGB")
W = im.size[0] + c.size[0] + 12; o = Image.new("RGB", (W, 2 * H + 12), (255, 255, 255)); o.paste(im, (0, 0)); o.paste(c, (im.size[0] + 12, 0)); o.paste(s, (0, H + 12)); o.paste(k, (im.size[0] + 12, H + 12)); o.save(out)
def boxes(m):
    n = min(m.shape); r = []
    for z in (4, 8, 16, 32, 64): g = m[:m.shape[0] // z * z, :m.shape[1] // z * z].reshape(m.shape[0] // z, z, -1, z).any((1, 3)).sum(); r.append((np.log(1 / z), np.log(max(g, 1))))
    r = np.array(r); return np.polyfit(r[:, 0], r[:, 1], 1)[0]
q = np.asarray(k)[..., 0] < 128; cut = int(H * 0.8); print(out.split("/")[-1], "box count, photo %.2f ours %.2f" % (boxes(tree[:cut]), boxes(q[:cut])), " dark share of the crown, photo %.3f ours %.3f" % (tree[:cut].mean(), q[:cut].mean()))

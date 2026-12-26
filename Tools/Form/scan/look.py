import glob
import sys

from PIL import Image, ImageDraw

folder, out = sys.argv[1:3]
a = [Image.open(x).convert("L") for x in sorted(glob.glob(folder + "/*.png"))]
w, h = a[0].size
W = 940
H = int(h * W / w)
s = Image.new("L", (2 * W + 10, (len(a) + 1) // 2 * (H + 8)), 255)
for i, x in enumerate(a):
    t = x.resize((W, H))
    ImageDraw.Draw(t).text((30, 2), str(i + 1), fill=0)
    s.paste(t, ((i % 2) * (W + 10), (i // 2) * (H + 8)))
s.save(out)

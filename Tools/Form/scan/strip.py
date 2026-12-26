import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

from PIL import Image, ImageDraw

out, files = sys.argv[1], sys.argv[2:]
q = [x for f in files for x in json.load(open(f))]


def shot(k):
    name = f"{out}-{k}.png"
    subprocess.run(["nice", "bin/view", "shot", q[k]["mesh"], "v " + q[k]["view"] + " sun=left", "--clay", "--man", "no", "--size", "450x350", "--threads", "2", "-o", name], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    im = Image.open(name).convert("L")
    ImageDraw.Draw(im).text((5, 5), str(k) + " " + q[k]["mesh"].split("/")[-1][:-5], fill=0)
    return im


with ThreadPoolExecutor(2) as e:
    a = list(e.map(shot, range(len(q))))
s = Image.new("L", (4 * 455, (len(a) + 3) // 4 * 355), 255)
for k, im in enumerate(a):
    s.paste(im, (k % 4 * 455, k // 4 * 355))
s.save(out + ".png")
print(len(a))

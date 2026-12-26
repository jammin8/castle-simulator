import json
import os
import sys
from concurrent.futures import ThreadPoolExecutor

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import equal


def shoot(job):
    k, q = job
    try:
        return equal.shoot(q["mesh"], q["view"], "left", 0.028, f"{sys.argv[1]}/{k}", None)
    except Exception as e:
        print(k, repr(e)[:200], flush=True)
        return None


if __name__ == "__main__":
    os.makedirs(sys.argv[1], exist_ok=True)
    held, seen = [], []
    for f in sys.argv[2:]:
        for q in json.load(open(f)):
            v = [float(x) for x in q["view"].split()[1:7]]
            if all(sum((a - b) ** 2 for a, b in zip(v[3:], s)) > 4 for s in seen):
                seen.append(v[3:])
                held.append(q)
    with ThreadPoolExecutor(3) as e:
        shots = list(e.map(shoot, enumerate(held)))
    sheet = Image.new("L", (6 * 460, (len(held) + 5) // 6 * 370), 255)
    d = ImageDraw.Draw(sheet)
    for k, s in enumerate(shots):
        x, y = k % 6 * 460, k // 6 * 370
        if s is not None:
            sheet.paste(s.resize((450, 350)), (x, y + 15))
        d.text((x + 4, y + 2), str(k), fill=0)
    sheet.save(sys.argv[1] + ".png")
    json.dump(held, open(sys.argv[1] + ".json", "w"), indent=1)
    print(len(held))

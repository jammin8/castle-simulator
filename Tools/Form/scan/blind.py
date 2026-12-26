import json
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vmsh

STEP, WIDE = 0.04, int(os.environ.get("WIDE", 110))


def calm(h):
    w = np.ones_like(h)
    s = 1.3 / STEP
    return h - ndimage.gaussian_filter(h, s, mode="constant") / ndimage.gaussian_filter(w, s, mode="constant")


def net(path, h):
    n = h.shape[0]
    z, x = np.mgrid[0:n, 0:n] * STEP
    m = (n - 1) * STEP / 2
    p = np.c_[(x - m).ravel(), h.ravel(), (z - m).ravel()]
    i = np.arange(n * n).reshape(n, n)
    a, b, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel()
    t = np.r_[np.c_[a, c, b], np.c_[b, c, d]]
    vmsh.save(path, p, t)


def tidy(h):
    m = ndimage.median_filter(h, 5)
    return ndimage.gaussian_filter(np.where(np.abs(h - m) > 0.10, m, h), float(os.environ.get("BLUR", 0.06)) / STEP)


def real(where):
    f, i = where.rsplit(":", 1)
    h = np.load(f"try/{f}.npz")["h"][int(i)].astype(float)
    h = tidy(h)
    k = (h.shape[0] - WIDE) // 2
    return h[k:k + WIDE, k:k + WIDE]


def busy(h):
    return float(np.log(np.quantile(np.hypot(*np.gradient(h, STEP)), 0.93)))


def ours(name, rng, like):
    h = np.fromfile(f"{os.environ.get('TILES', 'tiles')}/{name}.f32", "<f4").astype(float)
    n = int(round(len(h) ** 0.5))
    h = h.reshape(n, n)
    tries = []
    for _ in range(12):
        a, b = rng.integers(110, n - 110 - WIDE, 2)
        q = h[a:a + WIDE, b:b + WIDE]
        tries.append((abs(busy(q) - like), len(tries), q))
    q = np.rot90(tidy(min(tries)[2]), rng.integers(4))
    return q[:, ::-1] if rng.integers(2) else q


def shoot(h, name, work):
    net(f"{work}/{name}.vmsh", h)
    f = WIDE / 110
    view = f"a fly 0 {3.6 * f:.3f} {2.9 * f:.3f} 0 0 {0.12 * f:.3f} 44"
    subprocess.run(["nice", "bin/view", "shot", f"{work}/{name}.vmsh", view, "--man", "no", "--size", "900x700", "--threads", "2", "-o", f"{work}/{name}.png"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return Image.open(f"{work}/{name}.png").convert("L")


def tiles(folder, key, seed, pairs):
    rng = np.random.default_rng(int(seed))
    os.makedirs(folder, exist_ok=True)
    work = folder.rstrip("/") + "-work"
    os.makedirs(work, exist_ok=True)
    order = rng.permutation(len(pairs))
    answer = {}
    for k, i in enumerate(order):
        mine, theirs = pairs[i].split("=")
        there = ours(theirs[5:], rng, -1.0) if theirs.startswith("tile:") else calm(real(theirs))
        here = calm(real(mine) if ":" in mine else ours(mine, rng, busy(there)))
        q = [shoot(here, f"{k}-m", work), shoot(there, f"{k}-r", work)]
        flip = int(rng.integers(2))
        sheet = Image.new("L", (1820, 740), 255)
        sheet.paste(q[flip], (0, 40))
        sheet.paste(q[1 - flip], (920, 40))
        d = ImageDraw.Draw(sheet)
        d.text((10, 12), "LEFT", fill=0)
        d.text((930, 12), "RIGHT", fill=0)
        sheet.save(f"{folder}/{k + 1:02d}.png")
        answer[f"{k + 1:02d}"] = dict(versus=theirs.startswith("tile:"), made="none" if ":" in mine else "right" if flip else "left", ours=mine, real=theirs)
    json.dump(answer, open(key, "w"), indent=1)
    print(len(pairs), "pairs in", folder)


def free(name, rng):
    h = np.fromfile(f"{os.environ.get('TILES', 'tiles')}/{name}.f32", "<f4").astype(float)
    n = int(round(len(h) ** 0.5))
    a, b = rng.integers(0, n, 2)
    q = np.roll(h.reshape(n, n), (a, b), (0, 1))[:WIDE + 40, :WIDE + 40]
    q = np.rot90(tidy(q)[20:-20, 20:-20], rng.integers(4))
    return calm(q[:, ::-1] if rng.integers(2) else q)


def turned(q, rng):
    q = np.rot90(q, rng.integers(4))
    return q[:, ::-1] if rng.integers(2) else q


def triples(folder, key, seed, sets):
    rng = np.random.default_rng(int(seed))
    work = folder.rstrip("/") + "-work"
    os.makedirs(folder, exist_ok=True)
    os.makedirs(work, exist_ok=True)
    turn, answer = rng.permutation(len(sets)) % 3, {}
    for k, i in enumerate(rng.permutation(len(sets))):
        names = sets[i].split("=")
        q = [shoot(turned(calm(real(v)), rng) if ":" in v else free(v, rng), f"{k}-{j}", work) for j, v in enumerate(names)]
        order = [int(turn[k])] + [int(x) for x in rng.permutation([j for j in range(3) if j != turn[k]])]
        sheet = Image.new("L", (2740, 740), 255)
        d = ImageDraw.Draw(sheet)
        for j in range(3):
            sheet.paste(q[j], (920 * order[j], 40))
            d.text((920 * j + 10, 12), "ABC"[j], fill=0)
        sheet.save(f"{folder}/{k + 1:02d}.png")
        answer[f"{k + 1:02d}"] = dict(odd="none" if ":" in names[0] and not names[0].startswith("mine-") else "ABC"[order[0]], kind=names[0].split("-")[0], views={"ABC"[order[j]]: names[j] for j in range(3)})
    json.dump(answer, open(key, "w"), indent=1)
    print(len(sets), "sets in", folder)


def score(key, files):
    a = json.load(open(key))
    hit = {k: 0 for k in a}
    n = 0
    for f in files:
        b = json.load(open(f))
        n += 1
        for k in a:
            hit[k] += b[k] == a[k]["made"]
    total = sum(hit.values())
    print(f"{total} of {n * len(a)} right, {100 * total / (n * len(a)):.0f} %")
    for k, v in sorted(hit.items(), key=lambda q: -q[1]):
        print(k, f"{v} of {n}", a[k])


def sheet(out, folders):
    f = [f"{d}/{q}" for d in folders for q in sorted(os.listdir(d)) if q.endswith(".png")]
    a, n = Image.open(f[0]).width // 2, 3 if Image.open(f[0]).width < 2000 else 2
    w = Image.new("L", (n * a, (len(f) + n - 1) // n * 370), 255)
    for i, q in enumerate(f):
        w.paste(Image.open(q).resize((a, 370)), (i % n * a, i // n * 370))
    w.save(out)


if __name__ == "__main__":
    if sys.argv[1] == "sheet":
        sheet(sys.argv[2], sys.argv[3:])
    elif sys.argv[1] == "triples":
        triples(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:])
    elif sys.argv[1] == "tiles":
        tiles(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:])
    else:
        score(sys.argv[2], sys.argv[3:])

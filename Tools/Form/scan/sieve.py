import json
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
from scipy.optimize import linear_sum_assignment

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vmsh
from flat import LENS, fan

NX, NY, OVER = 980, 762, 1.34


def depth(mesh, view):
    v = np.array([[float(x) for x in view.split()[1:7]]])
    eye, look = v[:, :3], v[:, 3:]
    f, r, u, x, y, ray = fan(eye, look, NX, NY, OVER)
    ray = ray[0]
    long = np.linalg.norm(ray, axis=1)
    with tempfile.TemporaryDirectory(dir=os.path.join(HERE, "../try")) as d:
        np.c_[np.repeat(eye, len(ray), 0), ray / long[:, None]].astype("<f4").tofile(d + "/i.f32")
        subprocess.run(["nice", "bin/view", "rays", mesh, d + "/i.f32", d + "/o.f32", "--threads", "2"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        o = np.fromfile(d + "/o.f32", "<f4").reshape(-1, 6).astype(float)
    z = np.where(o[:, 0] < 0, np.nan, o[:, 0] / long).reshape(NY, NX)
    return eye[0], ray, z


def sieve(mesh, view, blur, name, sun):
    eye, ray, z = depth(mesh, view)
    hole = ~np.isfinite(z)
    base = ndimage.median_filter(np.where(hole, np.nanmedian(z), z)[::6, ::6], 5)
    base = np.repeat(np.repeat(base, 6, 0), 6, 1)[:NY, :NX]
    hole |= np.abs(z - base) > 0.45
    if hole.any():
        i = ndimage.distance_transform_edt(hole, return_distances=False, return_indices=True)
        z = z[tuple(i)]
    step = 2 * np.tan(np.radians(LENS / 2)) * OVER / NX * np.median(z)
    if blur:
        z = ndimage.gaussian_filter(z, blur / step)
    p = eye + z.ravel()[:, None] * ray
    i = np.arange(NX * NY).reshape(NY, NX)
    a, b, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel()
    vmsh.save(name + ".vmsh", p, np.r_[np.c_[a, c, b], np.c_[b, c, d]])
    subprocess.run(["nice", "bin/view", "shot", name + ".vmsh", "v " + view + " sun=" + sun, "--clay", "--man", "no", "--size", "900x700", "--threads", "2", "-o", name + ".png"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for x in (".vmsh", ".vmsh.tree", ".names"):
        if os.path.exists(name + x):
            os.remove(name + x)
    return z, step


def strip(out, blur, files):
    q = [x for f in files for x in json.load(open(f))]

    def one(k):
        z, step = sieve(q[k]["mesh"], q[k]["view"], blur, f"{out}-{k}", "left")
        im = Image.open(f"{out}-{k}.png").convert("L").resize((450, 350))
        ImageDraw.Draw(im).text((5, 5), f"{k} " + q[k]["mesh"].split("/")[-1][:-5], fill=0)
        return im

    with ThreadPoolExecutor(3) as e:
        a = list(e.map(one, range(len(q))))
    s = Image.new("L", (5 * 455, (len(a) + 4) // 5 * 355), 255)
    for k, im in enumerate(a):
        s.paste(im, (k % 5 * 455, k // 5 * 355))
    s.save(out + ".png")
    print(len(a), "in", out + ".png")


LIKE = {"tall": 1.0, "long": 1.0, "joint": 0.7, "jdeep": 0.7, "proud90": 0.7}


def alike(a, b, blur):
    from stones import numbers, patch

    with ThreadPoolExecutor(3) as e:
        n = list(e.map(lambda q: numbers(patch(q), blur), a + b))
    m = np.array([[w * np.log(max(x[k], 1e-3)) for k, w in LIKE.items()] for x in n])
    far = np.linalg.norm(m[:len(a), None] - m[None, len(a):], axis=2)
    return far, n[:len(a)], n[len(a):]


def matched(rng, a, b, blur, many, control):
    held = rng.permutation(len(b))
    b, spare = [b[k] for k in held[2 * control:]], [b[k] for k in held[:2 * control]]
    if len(a) < many or len(b) < many:
        sys.exit(f"only {len(a)} views of ours and {len(b)} real ones of the same kind, wanted {many}")
    far, na, nb = alike(a, b, blur)
    i, j = linear_sum_assignment(far)
    keep = np.argsort(far[i, j])[:many]
    for k in keep:
        print("MATCH", " ".join(f"{q} {na[i[k]][q]:.0f}/{nb[j[k]][q]:.0f}" for q in LIKE), f"apart {far[i[k], j[k]]:.2f}")
    return [(a[i[k]], b[j[k]], True) for k in keep] + [(spare[2 * k], spare[2 * k + 1], False) for k in range(control)]


def pairs(folder, key, seed, blur, many, control, ours, real):
    rng = np.random.default_rng(seed)
    a = [x for f in ours.split(",") for x in json.load(open(f))]
    b = [x for f in real.split(",") for x in json.load(open(f))]
    q = matched(rng, a, b, blur, many, control)
    q = [q[k] for k in rng.permutation(len(q))]
    side = np.arange(len(q)) % 2
    rng.shuffle(side)
    sun = [("left", "right")[k] for k in rng.integers(2, size=len(q))]
    work = folder.rstrip("/") + "-work"
    os.makedirs(folder, exist_ok=True)
    os.makedirs(work, exist_ok=True)
    jobs = [(k, j) for k in range(len(q)) for j in range(2)]
    with ThreadPoolExecutor(3) as e:
        draw = lambda i: sieve(q[i[0]][i[1]]["mesh"], q[i[0]][i[1]]["view"], blur, f"{work}/{i[0]}-{i[1]}", sun[i[0]])
        list(e.map(draw, jobs))
        light = lambda k: [float(np.median(np.asarray(Image.open(f"{work}/{k}-{j}.png").convert("L")))) for j in range(2)]
        flat = lambda k: [float(np.std(ndimage.gaussian_filter(np.asarray(Image.open(f"{work}/{k}-{j}.png").convert("L"), float), 3))) for j in range(2)]
        shade = lambda k: min(light(k)) < 125 or min(light(k)) < 0.8 * max(light(k)) or min(flat(k)) < 0.45 * max(flat(k))
        dark = [k for k in range(len(q)) if shade(k)]
        for k in dark:
            sun[k] = "left" if sun[k] == "right" else "right"
        list(e.map(draw, [i for i in jobs if i[0] in dark]))
        print("STILL in shade, leave out of the score:", [f"{k + 1:02d}" for k in dark if shade(k)], "contrast", [[round(v) for v in flat(k)] for k in range(len(q))])
        print("LIGHT turned for", len(dark), "pairs with one side in shade | brightness now", [[round(v) for v in light(k)] for k in range(len(q))], flush=True)
    answer = {}
    for k, (x, y, test) in enumerate(q):
        s = Image.new("L", (1820, 740), 255)
        flip = int(side[k])
        for j in range(2):
            s.paste(Image.open(f"{work}/{k}-{j}.png").convert("L"), (920 if j != flip else 0, 40))
        d = ImageDraw.Draw(s)
        d.text((10, 12), "LEFT", fill=0)
        d.text((930, 12), "RIGHT", fill=0)
        s.save(f"{folder}/{k + 1:02d}.png")
        name = lambda v: os.path.basename(v["mesh"])[:-5] + " " + v["view"]
        answer[f"{k + 1:02d}"] = dict(made=("right" if flip else "left") if test else "none", kind=x["kind"], ours=name(x), real=name(y), sieve=blur)
    json.dump(answer, open(key, "w"), indent=1)
    print(len(q), "pairs in", folder, "of which two real ones:", control)


if __name__ == "__main__":
    if sys.argv[1] == "pairs":
        pairs(sys.argv[2], sys.argv[3], int(sys.argv[4]), float(sys.argv[5]), int(sys.argv[6]), int(sys.argv[7]), sys.argv[8], sys.argv[9])
        sys.exit()
    strip(sys.argv[1], float(sys.argv[2]), sys.argv[3:])

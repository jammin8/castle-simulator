import json
import os
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import equal

HERE = os.path.dirname(os.path.abspath(__file__))
PLAN = {"wall": 5, "foot": 4, "top": 3, "cliff": 4}


def shoot(job):
    q, name = job
    if not os.path.exists(name):
        equal.shoot(q["mesh"], q["view"], q["sun"], q["blur"], name[:-4], dict(q["near"], work=name[:-4] + "-near") if q.get("near") else None)
    h = np.asarray(Image.open(name).convert("L")).astype(float)
    sky = h > 226
    lab, n = ndimage.label(sky)
    if n:
        size = ndimage.sum(sky, lab, range(1, n + 1))
        hole = np.isin(lab, 1 + np.flatnonzero(size < 260))
        hole = ndimage.binary_dilation(hole, iterations=2) & ~(sky & ~hole)
        i = ndimage.distance_transform_edt(hole, return_distances=False, return_indices=True)
        soft = ndimage.gaussian_filter(h[tuple(i)], 1.5)
        h = np.where(hole, soft, h)
    return Image.fromarray(np.clip(h, 0, 255).astype("uint8"))


def closer(q, near):
    if near == 1:
        return q
    v = q["view"].split()
    e, l = np.array([float(x) for x in v[1:4]]), np.array([float(x) for x in v[4:7]])
    e = l + (e - l) * near
    return dict(q, view=" ".join([v[0]] + [f"{x:.2f}" for x in np.r_[e, l]] + v[7:]))


def soft(a, b):
    return round(max(0.02, 0.6 * max(q.get("edge") or 0 for q in (a, b))), 3)


def spread(rng, b, n, used):
    site = lambda k: b[k]["mesh"].replace("sundre-foot-", "sundre-foot/").split("/")[1]
    i, sites, rest = [], {}, [k for k in rng.permutation(len(b)) if b[k]["view"] not in used]
    while len(i) < n and rest:
        low = min(sites.get(site(k), 0) for k in rest)
        k = next(k for k in rest if sites.get(site(k), 0) == low)
        i.append(k)
        sites[site(k)] = low + 1
        used.add(b[k]["view"])
        rest.remove(k)
    return [b[k] for k in i]


def make(folder, key, seed, words):
    rng = np.random.default_rng(int(seed))
    mine = [q for q in words if "=" not in q]
    asked = {k: int(v) for k, v in (q.split("=") for q in words if "=" in q)}
    control = asked.pop("control", 4)
    near = dict(now=os.environ["NOW"], bank=os.environ["BANK"], cell=float(os.environ["CELL"])) if os.environ.get("NOW") else None
    plan = asked or PLAN
    ours = [q for f in mine for q in json.load(open(f))]
    real = [q for q in json.load(open(HERE + "/frames-equal.json")) if q.get("whole", True) and q["edge"] <= 0.15]
    pairs, used = [], set()
    for kind, n in plan.items():
        a, b = [q for q in ours if q["kind"] == kind], [q for q in real if q["kind"] == kind]
        i = spread(rng, b, n, used)
        for j, (x, y) in enumerate(zip(rng.permutation(len(a))[:n], i)):
            part = 0.55 if len(plan) == 1 and kind != "path" and j % 2 else 1
            made = closer(a[x], part)
            pairs.append((dict(made, near=near) if near and kind in ("ground", "foot", "path") else made, closer(y, part), True))
    kinds = list(plan) * control
    for kind in kinds:
        if sum(not q[2] for q in pairs) == control:
            break
        b = [q for q in real if q["kind"] == kind and q["view"] not in used]
        if len(b) > 1:
            x, y = spread(rng, b, 2, used)
            pairs.append((x, y, False))
    pairs = [pairs[i] for i in rng.permutation(len(pairs))]
    work = folder.rstrip("/") + "-work"
    os.makedirs(folder, exist_ok=True)
    os.makedirs(work, exist_ok=True)
    jobs = []
    for k, (a, b, _) in enumerate(pairs):
        sun = ("left", "right")[rng.integers(2)]
        blur = soft(a, b)
        jobs += [(dict(a, sun=sun, blur=blur), f"{work}/{k}-m.png"), (dict(b, sun=sun, blur=blur), f"{work}/{k}-r.png")]
    with ThreadPoolExecutor(3) as e:
        shots = list(e.map(shoot, jobs))
    answer = {}
    side = np.arange(len(pairs)) % 2
    rng.shuffle(side)
    for k, (a, b, test) in enumerate(pairs):
        flip = int(side[k])
        q = shots[2 * k:2 * k + 2]
        sheet = Image.new("L", (1820, 740), 255)
        sheet.paste(q[flip], (0, 40))
        sheet.paste(q[1 - flip], (920, 40))
        d = ImageDraw.Draw(sheet)
        d.text((10, 12), "LEFT", fill=0)
        d.text((930, 12), "RIGHT", fill=0)
        sheet.save(f"{folder}/{k + 1:02d}.png")
        site = lambda q: os.path.basename(q["mesh"])[:-5] + " " + q["view"]
        answer[f"{k + 1:02d}"] = dict(made=("right" if flip else "left") if test else "none", kind=a["kind"], ours=a["view"] if test else site(a), real=site(b), blur=soft(a, b), near=bool(a.get("near")))
    json.dump(answer, open(key, "w"), indent=1)
    print(len(pairs), "pairs in", folder, "of which two real ones:", sum(not q[2] for q in pairs))


def odd(folder, key, seed, words):
    rng = np.random.default_rng(int(seed))
    mine = [q for q in words if "=" not in q]
    asked = {k: v for k, v in (q.split("=") for q in words if "=" in q)}
    many, none = int(asked.get("odd", 12)), int(asked.get("none", 4))
    near = dict(now=os.environ["NOW"], bank=os.environ["BANK"], cell=float(os.environ["CELL"])) if os.environ.get("NOW") else None
    ours = [q for f in mine for q in json.load(open(f)) if q["kind"] == "ground"]
    real = [q for q in json.load(open(HERE + "/frames-equal.json")) if q["kind"] == "ground" and q.get("whole", True) and "tubbon" in q["mesh"]]
    if len(ours) < many or len(real) < 2 * many + 3 * none:
        sys.exit(f"only {len(ours)} views of ours and {len(real)} real ones, wanted {many} and {2 * many + 3 * none}")
    ours = [ours[k] for k in rng.permutation(len(ours))[:many]]
    lots = {}
    for k in rng.permutation(len(real)):
        lots.setdefault(real[k]["mesh"], []).append(real[k])
    sets = []
    for k in range(many + none):
        need = 2 if k < many else 3
        sites = sorted(lots, key=lambda m: (-len(lots[m]), rng.random()))[:need]
        sets.append(([dict(ours[k], near=near) if near else ours[k]] if k < many else []) + [lots[m].pop() for m in sites])
    sets = [sets[k] for k in rng.permutation(len(sets))]
    work = folder.rstrip("/") + "-work"
    os.makedirs(folder, exist_ok=True)
    os.makedirs(work, exist_ok=True)
    jobs = []
    for k, t in enumerate(sets):
        sun = ("left", "right")[rng.integers(2)]
        blur = max(soft(a, a) for a in t)
        jobs += [(dict(q, sun=sun, blur=blur), f"{work}/{k}-{j}.png") for j, q in enumerate(t)]
    with ThreadPoolExecutor(3) as e:
        shots = list(e.map(shoot, jobs))
    place, turn, answer = "ABC", rng.permutation(len(sets)) % 3, {}
    for k, t in enumerate(sets):
        rest = [j for j in range(3) if j != turn[k]]
        order = [int(turn[k])] + [int(x) for x in rng.permutation(rest)]
        sheet = Image.new("L", (2740, 740), 255)
        d = ImageDraw.Draw(sheet)
        for j in range(3):
            sheet.paste(shots[3 * k + j], (920 * order[j], 40))
            d.text((920 * j + 10, 12), place[j], fill=0)
        sheet.save(f"{folder}/{k + 1:02d}.png")
        test = len({q["mesh"].startswith("real/") for q in t}) == 2
        answer[f"{k + 1:02d}"] = dict(odd=place[order[0]] if test else "none", kind="ground", views={place[order[j]]: os.path.basename(q["mesh"])[:-5] + " " + q["view"] for j, q in enumerate(t)}, blur=max(soft(a, a) for a in t))
    json.dump(answer, open(key, "w"), indent=1)
    print(len(sets), "sets of three in", folder, "of which all real:", sum(v["odd"] == "none" for v in answer.values()))


if __name__ == "__main__":
    if sys.argv[1] == "odd":
        odd(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:])
        sys.exit()
    make(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:])

import json, os, functools
import numpy as np

HOME = os.path.expanduser("~/.t3/scratch/vesper-figures")
MH = HOME + "/mh/makehuman-master/makehuman/data"
PACK = HOME + "/packs"
PEOPLES = ["orcs", "goblins", "clans", "men", "elves", "dwarves"]
PARENTS = [-1, 0, 1, 2, 3, 4, 3, 6, 7, 8, 3, 10, 11, 12, 0, 14, 15, 16, 0, 18, 19, 20, 13, 9]
BUILDS = dict(
    orcs=(0.985, 1.10, 1.12, 1.24, 1.14, 0.80, 1.10), goblins=(0.730, 0.76, 0.90, 0.82, 0.84, 0.80, 0.715),
    clans=(1.020, 1.04, 1.03, 1.09, 1.04, 0.98, 1.07), men=(1, 1, 1, 1, 1, 1, 1.045),
    elves=(1.085, 1.02, 1.05, 0.95, 0.95, 1.10, 0.98), dwarves=(0.690, 0.86, 0.84, 1.12, 1.06, 0.75, 1.05))


def rest(people):
    l, t, arm, sh, hip, neck, _ = BUILDS[people]
    v = lambda *a: np.array(a, float)
    p = [None] * 24
    p[0] = v(0, .955 * l, 0)
    p[1] = p[0] + v(0, .105, -.010) * t
    p[2] = p[1] + v(0, .140, -.010) * t
    p[3] = p[2] + v(0, .140, -.005) * t
    p[4] = p[3] + v(0, .150, -.005) * t
    p[5] = p[4] + v(0, .095, .025) * neck
    d = 0.70710678
    for s, c in ((1, 6), (-1, 10)):
        p[c] = p[3] + v(s * .020 * sh, .105 * t, .015 * t)
        p[c + 1] = p[3] + v(s * .185 * sh, .095 * t, -.005 * t)
        p[c + 2] = p[c + 1] + v(s * d, -d, 0) * .290 * arm
        p[c + 3] = p[c + 2] + v(s * d, -d, 0) * .255 * arm
    for s, c in ((1, 14), (-1, 18)):
        p[c] = v(s * .092 * hip, .915 * l, 0)
        p[c + 1] = p[c] + v(0, -.420 * l, 0)
        p[c + 2] = p[c + 1] + v(0, -.410 * l, 0)
        p[c + 3] = p[c + 2] + v(0, -.060 * l, .135 * l)
    p[22] = p[13] + v(-d, -d, 0) * .080 * arm
    p[23] = p[9] + v(d, -d, 0) * .080 * arm
    return np.array(p)


@functools.lru_cache(None)
def base():
    v, vt, faces, uvs, groups = [], [], [], [], []
    group = ""
    for line in open(MH + "/3dobjs/base.obj"):
        w = line.split()
        if not w:
            continue
        if w[0] == "v":
            v.append([float(x) for x in w[1:4]])
        elif w[0] == "vt":
            vt.append([float(x) for x in w[1:3]])
        elif w[0] == "g":
            group = w[1]
        elif w[0] == "f":
            c = [x.split("/") for x in w[1:]]
            faces.append([int(x[0]) - 1 for x in c])
            uvs.append([int(x[1]) - 1 for x in c])
            groups.append(group)
    return np.array(v), np.array(vt), faces, uvs, groups


@functools.lru_cache(None)
def target(path):
    full = path if os.path.isabs(path) else MH + "/targets/" + path + ".target"
    rows = [l.split() for l in open(full, encoding="utf8", errors="replace") if l.strip() and not l.startswith("#")]
    return np.array([int(r[0]) for r in rows], int), np.array([[float(x) for x in r[1:4]] for r in rows], float).reshape(-1, 3)


def shape(mix):
    v = base()[0].copy()
    for name, amount in mix.items():
        if amount == 0:
            continue
        i, d = target(name)
        v[i] += d * amount
    return v


def macro(age=0.3, muscle=0.6, weight=0.5, race=(1, 0, 0), proportion=0.0):
    out = {}
    a = {"young": 1 - age, "old": age}
    m = {"minmuscle": max(0, 1 - 2 * muscle), "averagemuscle": 1 - abs(2 * muscle - 1), "maxmuscle": max(0, 2 * muscle - 1)}
    w = {"minweight": max(0, 1 - 2 * weight), "averageweight": 1 - abs(2 * weight - 1), "maxweight": max(0, 2 * weight - 1)}
    for ka, va in a.items():
        for r, vr in zip(("caucasian", "african", "asian"), race):
            out[f"macrodetails/{r}-male-{ka}"] = va * vr
        for km, vm in m.items():
            for kw, vw in w.items():
                out[f"macrodetails/universal-male-{ka}-{km}-{kw}"] = va * vm * vw
                if proportion:
                    k = "ideal" if proportion > 0 else "uncommon"
                    p = f"macrodetails/proportions/male-{ka}-{km}-{kw}-{k}proportions"
                    if os.path.exists(MH + "/targets/" + p + ".target"):
                        out[p] = va * vm * vw * abs(proportion)
    return {k: x for k, x in out.items() if abs(x) > 1e-4}


def both(name, amount):
    return {name.replace("*", "l"): amount, name.replace("*", "r"): amount}


@functools.lru_cache(None)
def rig():
    d = json.load(open(MH + "/rigs/default.mhskel"))
    w = json.load(open(MH + "/rigs/default_weights.mhw"))["weights"]
    def joint(bone):
        if bone in ("root", "pelvis.L", "pelvis.R", "spine05"): return 0
        if bone == "spine04": return 1
        if bone == "spine03": return 2
        if bone in ("spine02", "spine01") or bone.startswith("breast"): return 3
        if bone.startswith("neck"): return 4
        side = 0 if bone.endswith(".L") else 4
        b = bone.split(".")[0]
        if b in ("clavicle", "shoulder01"): return 6 + side
        if b.startswith("upperarm"): return 7 + side
        if b.startswith("lowerarm"): return 8 + side
        if b == "wrist" or b.startswith("metacarpal") or b.startswith("finger"): return 9 + side
        if b.startswith("upperleg"): return 14 + side
        if b.startswith("lowerleg"): return 15 + side
        if b == "foot": return 16 + side
        if b.startswith("toe"): return 17 + side
        return 5
    n = len(base()[0])
    W = np.zeros((n, 24))
    for bone, rows in w.items():
        for i, x in rows:
            if i < n:
                W[i, joint(bone)] += x
    s = W.sum(1, keepdims=True)
    W = np.where(s > 1e-6, W / np.maximum(s, 1e-6), 0)
    return d, W, w


def heads(v):
    d = rig()[0]
    at = lambda b, e="head": v[d["joints"][d["bones"][b][e]]].mean(0)
    p = [None] * 24
    p[0] = (at("upperleg01.L") + at("upperleg01.R")) / 2 + np.array([0, .4, 0])
    p[1] = at("spine04"); p[2] = at("spine03"); p[3] = at("spine02"); p[4] = at("neck01"); p[5] = at("head")
    for s, c in ((".L", 6), (".R", 10)):
        p[c] = at("clavicle" + s); p[c + 1] = at("upperarm01" + s); p[c + 2] = at("lowerarm01" + s); p[c + 3] = at("wrist" + s)
    for s, c in ((".L", 14), (".R", 18)):
        p[c] = at("upperleg01" + s); p[c + 1] = at("lowerleg01" + s); p[c + 2] = at("foot" + s); p[c + 3] = at("toe3-1" + s)
    p[22] = at("finger3-1.R"); p[23] = at("finger3-1.L")
    return np.array(p)


def align(a, b):
    a = a / np.linalg.norm(a); b = b / np.linalg.norm(b)
    c = np.cross(a, b); d = a @ b
    K = np.array([[0, -c[2], c[1]], [c[2], 0, -c[0]], [-c[1], c[0], 0]])
    return np.eye(3) + K + K @ K / (1 + d)


def fit(v, people, thick=1.0):
    W = rig()[1]
    src, dst = heads(v), rest(people)
    unit = 1.76 / 17.0
    l, t, arm, sh, hip, neck, head = BUILDS[people]
    child = {0: 1, 1: 2, 2: 3, 3: 4, 4: 5, 6: 7, 7: 8, 8: 9, 10: 11, 11: 12, 12: 13, 14: 15, 15: 16, 16: 17, 18: 19, 19: 20, 20: 21}
    ground = v[base_body()][:, 1].min()
    out = np.zeros((len(v), 3))
    wide = {0: hip, 1: (hip + t) / 2, 2: (sh + t) / 2, 3: (sh + t) / 2, 4: (neck + head) / 2}
    for j in range(22):
        w = W[:, j]
        if w.max() <= 0:
            continue
        c = child.get(j)
        if j in (6, 10): cross = t
        elif j in (7, 8, 11, 12): cross = (arm * .9 + .1) * ((1.0 if j in (7, 11) else 1.02) if people == "goblins" else 1)
        elif j in (14, 15, 18, 19): cross = (l + hip) / 2
        elif j in wide: cross = wide[j]
        else: cross = head if j == 5 else (arm if j in (9, 13) else max(l, .85))
        cross *= unit * (thick if j < 20 and j != 5 else 1)
        if j == 5:
            M = np.eye(3) * unit * head
        elif j in (9, 13):
            tip = 23 if j == 9 else 22
            M = align(src[tip] - src[j], dst[tip] - dst[j]) * cross
        elif j in (17, 21):
            M = np.eye(3) * unit * max(l, .85)
        else:
            a, b = src[c] - src[j], dst[c] - dst[j]
            if j in (16, 20):
                M = np.eye(3) * unit * max(l, .85)
            else:
                R = align(a, b)
                u = a / np.linalg.norm(a)
                S = np.eye(3) * cross + np.outer(u, u) * (np.linalg.norm(b) / np.linalg.norm(a) - cross)
                M = R @ S
        out += w[:, None] * ((v - src[j]) @ M.T + dst[j])
    foot = W[:, [16, 17, 20, 21]].sum(1)
    low = out[base_body()][:, 1].min()
    out[:, 1] -= low * np.clip(foot * 1.5, 0, 1)
    if people == "goblins":
        ramp = lambda a, b, x: (lambda q: q * q * (3 - 2 * q))(np.clip((x - a) / (b - a), 0, 1))
        x, side = np.abs(out[:, 0]), np.sign(out[:, 0]); q = np.stack([x, out[:, 1], out[:, 2]], 1); ax = dst[8] - dst[7]
        out[:, 0] -= side * .026 * ramp(.045, .11, x) * ramp(.95, .15, (q - dst[7]) @ ax / (ax @ ax)) * ramp(dst[2][1], dst[3][1], out[:, 1]) * np.clip(1 - W[:, 5], 0, 1)
    return out


@functools.lru_cache(None)
def base_body():
    _, _, faces, _, groups = base()
    return np.unique([i for f, g in zip(faces, groups) if g == "body" for i in f])


def clothes(path, v):
    refs, scale, off = [], [None] * 3, False
    offs = None
    for line in open(path, encoding="utf8", errors="replace"):
        w = line.split()
        if not w or w[0].startswith("#"):
            continue
        if w[0] in ("x_scale", "y_scale", "z_scale"):
            k = "xyz".index(w[0][0])
            a, b = int(w[1]), int(w[2])
            scale[k] = abs(v[a, k] - v[b, k]) / float(w[3])
        elif w[0] == "verts":
            off = True
        elif off and (w[0].isdigit()):
            if len(w) == 1:
                refs.append(((int(w[0]), 0, 0), (1, 0, 0), (0, 0, 0)))
            elif len(w) >= 9:
                refs.append((tuple(map(int, w[:3])), tuple(map(float, w[3:6])), tuple(map(float, w[6:9]))))
        elif off and refs:
            break
    I = np.array([r[0] for r in refs]); B = np.array([r[1] for r in refs]); D = np.array([r[2] for r in refs])
    s = np.array([x if x else 1.0 for x in scale])
    return (v[I] * B[:, :, None]).sum(1) + D * s, I, B


def obj(path):
    v, vt, faces, uvs = [], [], [], []
    for line in open(path, encoding="utf8", errors="replace"):
        w = line.split()
        if not w:
            continue
        if w[0] == "v": v.append([float(x) for x in w[1:4]])
        elif w[0] == "vt": vt.append([float(x) for x in w[1:3]])
        elif w[0] == "f":
            c = [x.split("/") for x in w[1:]]
            faces.append([int(x[0]) - 1 for x in c])
            uvs.append([int(x[1]) - 1 if len(x) > 1 and x[1] else 0 for x in c])
    return np.array(v), np.array(vt), faces, uvs

import json, math, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bake import load


OWN = {"wards", "gates", "keep", "towers", "curtain"}


def loose(path, names, box):
    x0, x1, z0, z1 = box
    kinds = {l.split(" ", 2)[2].rsplit(" ", 1)[0]: int(l.split(" ", 2)[1]) for l in names if l.startswith("kind")}
    tag, first = sum(l.startswith("tag") for l in names), 0
    P, T, K, G, new = [], [], [], [], []
    for c in json.load(open(path)) if os.path.exists(path) else []:
        if c["part"] not in OWN or "leaf" in c["name"]:
            continue
        v, f, k = np.array(c["points"], float), np.array(c["faces"], np.int32), c["kind"]
        k = kinds[k if isinstance(k, str) else k["side"]]
        for x, y, z, turn, tilt, size, *roll in c["frames"]:
            if not (x0 < x < x1 and z0 < z < z1):
                continue
            w, a, b, s, q = v * size, math.sin(roll[0]) if roll else 0.0, math.cos(roll[0]) if roll else 1.0, math.sin(tilt), math.cos(tilt)
            w = np.c_[w[:, 0] * b - w[:, 1] * a, w[:, 0] * a + w[:, 1] * b, w[:, 2]]
            w = np.c_[w[:, 0], w[:, 1] * q - w[:, 2] * s, w[:, 1] * s + w[:, 2] * q]
            s, q = math.sin(turn), math.cos(turn)
            P.append(np.c_[w[:, 0] * q + w[:, 2] * s + x, w[:, 1] + y, -w[:, 0] * s + w[:, 2] * q + z])
            T.append(f + first)
            K.append(np.full(len(f), k, "u1"))
            G.append(np.full(len(f), tag, "<i4"))
            first += len(v)
        new.append(f"tag {tag} {c['name'].replace(' ', '_')} {c['part']}")
        tag += 1
    return P, T, K, G, new


def main():
    path, out = sys.argv[1:3]
    x0, x1, z0, z1 = (float(q) for q in sys.argv[3].split(","))
    p, t, kind, tag = load(path)
    e = np.sort(np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]]).astype(np.int64), axis=1)
    key, n = np.unique(e[:, 0] * len(p) + e[:, 1], return_counts=True)
    rim = p[np.unique(np.r_[key[n == 1] // len(p), key[n == 1] % len(p)])]
    inside = (rim[:, 0] > x0) & (rim[:, 0] < x1) & (rim[:, 2] > z0) & (rim[:, 2] < z1)
    print("open edges:", (n == 1).sum(), "shared by more than two:", (n > 2).sum(), "open points inside the box:", inside.sum(), np.round(rim[inside][:12], 2).tolist(), "all from", rim.min(0) if len(rim) else 0, "to", rim.max(0) if len(rim) else 0)
    q = p[t]
    k = (q[:, :, 0].max(1) > x0) & (q[:, :, 0].min(1) < x1) & (q[:, :, 2].max(1) > z0) & (q[:, :, 2].min(1) < z1)
    use, f = np.unique(t[k], return_inverse=True)
    f = f.reshape(-1, 3)
    names = open(path[:-5] + ".names").read().rstrip("\n").split("\n")
    P, T, K, G, new = loose(path[:-5] + ".copies", names, (x0, x1, z0, z1))
    p, kind, tag = p[use], np.concatenate([kind[k]] + K), np.concatenate([tag[k]] + G)
    f = np.concatenate([f] + [q + len(p) for q in T])
    p = np.concatenate([p] + P)
    print(len(P), "loose pieces of", len(new), "kinds added")
    with open(out, "wb") as h:
        h.write(b"VMSH" + np.array([len(p), len(f)], "<u4").tobytes() + p.astype("<f8").tobytes() + f.astype("<i4").tobytes() + kind.tobytes() + tag.astype("<i4").tobytes())
    open(out[:-5] + ".names", "w").write("\n".join(names + new) + "\n")
    for e in ("places", "ways"):
        open(out[:-5] + "." + e, "w").write(open(path[:-5] + "." + e).read())
    print(out, len(f), "triangles")


main()

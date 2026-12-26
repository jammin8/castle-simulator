import os
import sys
import time
import zipfile

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vmsh

KINDS = {"float": "<f4", "double": "<f8", "uchar": "u1", "int": "<i4", "uint": "<u4", "ushort": "<u2", "float32": "<f4", "uint8": "u1", "int32": "<i4"}


def unzip(path, out):
    if os.path.exists(out):
        return
    with zipfile.ZipFile(path) as z:
        name = max((i for i in z.infolist() if i.filename.lower().endswith(".ply")), key=lambda i: i.file_size)
        with z.open(name) as r, open(out + ".part", "wb") as w:
            while data := r.read(1 << 22):
                w.write(data)
    os.rename(out + ".part", out)


def read(path):
    with open(path, "rb") as f:
        parts, now = [], None
        while True:
            w = f.readline().split()
            if w[0] == b"element":
                now = (w[1].decode(), int(w[2]), [])
                parts.append(now)
            elif w[0] == b"property":
                now[2].append([q.decode() for q in w[1:]])
            elif w[0] == b"end_header":
                break
        at = f.tell()
    n = parts[0][1]
    v = np.dtype([(q[1], KINDS[q[0]]) for q in parts[0][2]])
    a = np.memmap(path, v, "r", at, (n,))
    p = np.stack([a[k] for k in "xyz"], 1).astype("f4")
    at += n * v.itemsize
    fields = []
    for q in parts[1][2]:
        if q[0] == "list":
            size = 6 if q[3].startswith("tex") else 3
            fields += [(q[3] + "_n", KINDS[q[1]]), (q[3], KINDS[q[2]], (size,))]
        else:
            fields.append((q[1], KINDS[q[0]]))
    d = np.dtype(fields)
    m = parts[1][1]
    assert at + m * d.itemsize <= os.path.getsize(path), "faces are not all of one size"
    b = np.memmap(path, d, "r", at, (m,))
    key = parts[1][2][0][3]
    assert (b[key + "_n"][:: max(1, m // 100000)] == 3).all()
    return p, np.array(b[key])


def cluster(p, t, cell):
    q = np.floor((p - p.min(0)) / cell).astype(np.int64)
    s = q.max(0) + 1
    key = (q[:, 0] * s[1] + q[:, 1]) * s[2] + q[:, 2]
    _, back = np.unique(key, return_inverse=True)
    m = back.max() + 1
    c = np.bincount(back, minlength=m)
    x = np.stack([np.bincount(back, p[:, i], m) / c for i in range(3)], 1)
    t = back[t]
    t = t[(t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])]
    small = np.sort(t, 1)
    k = (small[:, 0].astype(np.uint64) * np.uint64(m) + small[:, 1].astype(np.uint64)) ^ (small[:, 2].astype(np.uint64) * np.uint64(0x9E3779B97F4A7C15))
    _, first = np.unique(k, return_index=True)
    t = t[np.sort(first)]
    used = np.zeros(m, bool)
    used[t] = True
    new = np.cumsum(used) - 1
    return x[used], new[t]


def upright(p, t):
    a, b, c = (p[t[:: max(1, len(t) // 400000)][:, i]] for i in range(3))
    n = np.cross(b - a, c - a)
    s = np.linalg.norm(n, axis=1)
    good = s > 0
    n, s = n[good] / s[good, None], s[good]
    k = np.arange(4000) + 0.5
    phi, th = np.arccos(1 - k / 4000), np.pi * (1 + 5 ** 0.5) * k
    u = np.c_[np.cos(th) * np.sin(phi), np.cos(phi), np.sin(th) * np.sin(phi)]
    u = u[u[:, 1] > 0.8]
    r = np.random.default_rng(3)
    pick = r.choice(len(n), min(len(n), 8000), p=s / s.sum())
    m = n[pick]

    def score(u, w):
        d = np.abs(m @ u.T)
        return (np.exp(-(d / np.sin(w)) ** 2) + np.exp(-((1 - d) / (1 - np.cos(w))))).sum(0)

    best = u[np.argmax(score(u, 0.12))]
    for w in (0.08, 0.05, 0.03, 0.02):
        q = best + r.normal(0, w, (1500, 3))
        q /= np.linalg.norm(q, axis=1)[:, None]
        best = np.r_[best[None], q][np.argmax(score(np.r_[best[None], q], max(w, 0.03)))]
    return best


def stand(p, up):
    y = np.array([0, 1.0, 0])
    v, c = np.cross(up, y), up @ y
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return p @ (np.eye(3) + k + k @ k / (1 + c)).T


if __name__ == "__main__":
    name, cell = sys.argv[1], float(sys.argv[2])
    given = dict(q.split("=", 1) for q in sys.argv[3:])
    start = time.time()
    unzip(f"raw/{name}/mesh.zip", f"raw/{name}/mesh.ply")
    p, t = read(f"raw/{name}/mesh.ply")
    print(name, len(p), "points", len(t), "triangles", "low", p.min(0), "high", p.max(0), round(time.time() - start), "s", flush=True)
    p = p.astype(float)
    if given.get("up", "z") == "z":
        p = np.c_[p[:, 0], p[:, 2], -p[:, 1]]
    if "level" in given:
        up = upright(p, t)
        print("up", np.round(up, 4), "tilt", round(float(np.degrees(np.arccos(min(1, abs(up[1]))))), 2), flush=True)
        p = stand(p, up)
    p -= [(p[:, 0].max() + p[:, 0].min()) / 2, p[:, 1].min(), (p[:, 2].max() + p[:, 2].min()) / 2]
    if "box" in given:
        b = np.array(list(map(float, given["box"].split(","))))
        inside = ((p > b[:3]) & (p < b[3:])).all(1)
        t = t[inside[t].all(1)]
    p, t = cluster(p, t, cell)
    out = given.get("out", f"real/{name}.vmsh")
    vmsh.save(out, p, t, None, [("wall_face", "built")], name)
    print(out, len(p), "points", len(t), "triangles", "size", np.round(np.ptp(p, axis=0), 2), round(time.time() - start), "s", flush=True)

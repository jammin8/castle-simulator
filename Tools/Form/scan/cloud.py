import json
import os
import sys
import time

import numpy as np

START = time.time()


def las(path):
    import laspy
    a, c, k = [], [], []
    with laspy.open(path) as r:
        names = set(r.header.point_format.dimension_names)
        base = (r.header.mins + r.header.maxs) / 2
        for q in r.chunk_iterator(4000000):
            a.append(np.c_[q.x - base[0], q.y - base[1], q.z - base[2]].astype("f4"))
            if "red" in names:
                c.append(np.c_[q.red, q.green, q.blue].astype("f4"))
            k.append(np.asarray(q.classification, "u1"))
    return np.concatenate(a), np.concatenate(c) if c else None, np.concatenate(k), base


def text(path):
    a = np.loadtxt(path, dtype="f8", max_rows=1, delimiter="," if path.endswith(".csv") else None)
    raw = np.fromfile(path, sep=" ", dtype="f8").reshape(-1, len(a))
    base = (raw[:, :3].min(0) + raw[:, :3].max(0)) / 2
    return (raw[:, :3] - base).astype("f4"), raw[:, 3:6].astype("f4") if raw.shape[1] >= 6 else None, None, base


def ply(path):
    kinds = {"float": "<f4", "double": "<f8", "uchar": "u1", "char": "i1", "int": "<i4", "uint": "<u4", "ushort": "<u2", "short": "<i2", "float32": "<f4", "float64": "<f8", "uint8": "u1"}
    with open(path, "rb") as f:
        fields, n = [], 0
        while True:
            w = f.readline().split()
            if w[0] == b"element" and w[1] == b"vertex":
                n = int(w[2])
            elif w[0] == b"property":
                fields.append((w[2].decode(), kinds[w[1].decode()]))
            elif w[0] == b"end_header":
                break
        a = np.memmap(path, dtype=np.dtype(fields), mode="r", offset=f.tell(), shape=(n,))
        x = np.empty((n, 3), "f4")
        base = np.array([(float(a[k][::97].min()) + float(a[k][::97].max())) / 2 for k in "xyz"])
        for i, k in enumerate("xyz"):
            x[:, i] = a[k] - base[i]
        c = np.stack([a[k] for k in ("red", "green", "blue")], 1).astype("f4") if "red" in a.dtype.names else None
    return x, c, None, base


def main():
    source, out = sys.argv[1:3]
    given = dict(q.split("=", 1) for q in sys.argv[3:])
    p, c, k, base = {"laz": las, "las": las, "asc": text, "txt": text, "ply": ply}[source.rsplit(".", 1)[1]](source)
    n = len(p)
    p = np.c_[p[:, 0], p[:, 2], -p[:, 1]]
    good = np.isfinite(p).all(1)
    if "green" in given and c is not None:
        s = c.sum(1) + 1e-6
        good &= (2 * c[:, 1] - c[:, 0] - c[:, 2]) / s < float(given["green"])
    if "drop" in given and k is not None:
        good &= ~np.isin(k, [int(v) for v in given["drop"].split(",")])
    if "box" in given:
        x0, y0, z0, x1, y1, z1 = map(float, given["box"].split(","))
        good &= (p[:, 0] > x0) & (p[:, 0] < x1) & (p[:, 1] > y0) & (p[:, 1] < y1) & (p[:, 2] > z0) & (p[:, 2] < z1)
    p = p[good]
    if "turn" in given:
        t = np.radians(float(given["turn"]))
        p = np.c_[p[:, 0] * np.cos(t) + p[:, 2] * np.sin(t), p[:, 1], -p[:, 0] * np.sin(t) + p[:, 2] * np.cos(t)]
    p = np.ascontiguousarray(p, "<f4")
    p.tofile(out)
    json.dump(dict(source=source, centre=base.tolist(), points=n, kept=len(p), options=given), open(out + ".json", "w"))
    print(source, n, "points", len(p), "kept", "low", np.round(p.min(0), 1).tolist(), "high", np.round(p.max(0), 1).tolist(), round(time.time() - START, 1), "s", flush=True)


if __name__ == "__main__":
    os.makedirs(os.path.dirname(sys.argv[2]) or ".", exist_ok=True)
    main()

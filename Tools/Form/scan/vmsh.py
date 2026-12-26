import numpy as np


def save(path, points, faces, kind=None, kinds=None, piece="scan", part="scan"):
    kinds = kinds or [("cliff", "land")]
    kind = np.zeros(len(faces), "u1") if kind is None else np.asarray(kind, "u1")
    with open(path, "wb") as f:
        f.write(b"VMSH")
        np.array([len(points), len(faces)], "<u4").tofile(f)
        np.asarray(points, "<f8").tofile(f)
        np.asarray(faces, "<i4").tofile(f)
        kind.tofile(f)
        np.zeros(len(faces), "<i4").tofile(f)
    with open(path[:-5] + ".names", "w") as f:
        for k, (name, side) in enumerate(kinds):
            f.write(f"kind {k} {name} {side}\n")
        f.write(f"tag 0 {piece} {part}\n")


def load(path):
    with open(path, "rb") as f:
        assert f.read(4) == b"VMSH"
        n, m = np.fromfile(f, "<u4", 2)
        p = np.fromfile(f, "<f8", 3 * int(n)).reshape(-1, 3)
        t = np.fromfile(f, "<i4", 3 * int(m)).reshape(-1, 3)
        k = np.fromfile(f, "u1", int(m))
        g = np.fromfile(f, "<i4", int(m))
    return p, t, k, g

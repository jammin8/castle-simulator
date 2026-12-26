import json, math, sys
import numpy as np


def load(path):
    with open(path, "rb") as f:
        assert f.read(4) == b"VMSH"
        nv, nt = (int(q) for q in np.fromfile(f, "<u4", 2))
        return np.fromfile(f, "<f8", 3 * nv).reshape(-1, 3), np.fromfile(f, "<i4", 3 * nt).reshape(-1, 3), np.fromfile(f, "u1", nt), np.fromfile(f, "<i4", nt)


def turned(frame):
    x, y, z, turn, tilt, size = frame[:6]
    roll = frame[6] if len(frame) > 6 else 0.0
    c, s = math.cos(turn), math.sin(turn)
    a = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    c, s = math.cos(tilt), math.sin(tilt)
    b = np.array([[1, 0, 0], [0, c, -s], [0, s, c]])
    c, s = math.cos(roll), math.sin(roll)
    d = np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])
    return a @ b @ d * size, np.array([x, y, z])


def main():
    world, copies, out = sys.argv[1:4]
    p, t, kind, tag = load(world)
    names = open(world[:-5] + ".names").read().splitlines()
    kinds = {q.split()[2]: int(q.split()[1]) for q in names if q.startswith("kind")}
    top = max([int(q.split()[1]) for q in names if q.startswith("tag")] or [0]) + 1
    P, T, K, G, at = [p], [t], [kind], [tag], len(p)
    n = 0
    for row in json.load(open(copies)):
        q, f = np.asarray(row["points"], float), np.asarray(row["faces"], np.int32)
        k = row["kind"]
        k = kinds.get(k, kinds["timber"]) if isinstance(k, str) else kinds.get(str(k), kinds["timber"])
        names.append(f"tag {top} {row['name']}")
        for frame in row["frames"]:
            M, o = turned(frame)
            P.append(q @ M.T + o)
            T.append(f + at)
            at += len(q)
            n += 1
        K.append(np.full(len(f) * len(row["frames"]), k, np.uint8))
        G.append(np.full(len(f) * len(row["frames"]), top, np.int32))
        top += 1
    P, T, K, G = np.concatenate(P), np.concatenate(T), np.concatenate(K), np.concatenate(G)
    with open(out, "wb") as f:
        f.write(b"VMSH" + np.array([len(P), len(T)], "<u4").tobytes() + P.astype("<f8").tobytes() + T.astype("<i4").tobytes() + K.tobytes() + G.tobytes())
    open(out[:-5] + ".names", "w").write("\n".join(names) + "\n")
    print(f"{n} copies, {len(T) - len(t)} triangles added, {len(T)} in all -> {out}")


main() if __name__ == "__main__" else None

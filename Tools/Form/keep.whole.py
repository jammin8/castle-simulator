import json, math, os, sys
import numpy as np
path = sys.argv[1]
raw = open(path + ".vmsh", "rb").read()
n, m = np.frombuffer(raw, "<u4", 2, 4)
at = 12
p = np.frombuffer(raw, "<f8", 3 * n, at).reshape(-1, 3)
at += 24 * n
t = np.frombuffer(raw, "<i4", 3 * m, at).reshape(-1, 3)
at += 12 * m
kind = np.frombuffer(raw, "u1", m, at)
at += m
tag = np.frombuffer(raw, "<i4", m, at)
P, T, K, G, base = [p], [t], [kind], [tag], n
for c in json.load(open(path + ".copies")):
    v, f = np.array(c["points"], float), np.array(c["faces"], np.int32)
    if not len(f):
        continue
    for x, y, z, turn, tilt, size in c["frames"]:
        q = v * size
        a, b = math.cos(tilt), math.sin(tilt)
        q = np.c_[q[:, 0], q[:, 1] * a - q[:, 2] * b, q[:, 1] * b + q[:, 2] * a]
        a, b = math.cos(turn), math.sin(turn)
        q = np.c_[q[:, 0] * a + q[:, 2] * b + x, q[:, 1] + y, -q[:, 0] * b + q[:, 2] * a + z]
        P.append(q)
        T.append(f + base)
        K.append(np.full(len(f), 24, np.uint8))
        G.append(np.zeros(len(f), np.int32))
        base += len(q)
P, T, K, G = map(np.concatenate, (P, T, K, G))
with open(path + "-whole.vmsh", "wb") as o:
    o.write(b"VMSH" + np.array([len(P), len(T)], "<u4").tobytes() + P.astype("<f8").tobytes() + T.astype("<i4").tobytes() + K.astype("u1").tobytes() + G.astype("<i4").tobytes())
print("whole", len(T), "triangles with", len(T) - m, "in copies")

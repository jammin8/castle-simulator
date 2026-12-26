import importlib, json, os, sys, time
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import world as w, manifold3d as m3

def shown(path, turn=None):
    copies = json.load(open(path + ".copies"))
    raw = open(path + ".vmsh", "rb").read()
    nv, nt = np.frombuffer(raw, "<u4", 2, 4); at = 12
    p = np.frombuffer(raw, "<f8", 3 * nv, at).reshape(-1, 3); at += 24 * nv
    t = np.frombuffer(raw, "<i4", 3 * nt, at).reshape(-1, 3); at += 12 * nt
    k = np.frombuffer(raw, "u1", nt, at); at += nt
    g = np.frombuffer(raw, "<i4", nt, at)
    P, T, K, G = [p], [t], [k], [g]; base = nv
    rows = [l.split() for l in open(path + ".places")] if os.path.exists(path + ".places") else []
    gates = [[float(v) for v in r[2:7]] for r in rows if r[0] == "gate"]
    for c in copies:
        for x, y, z, a, tilt, size in c["frames"]:
            q = np.array(c["points"]) * size
            if turn and "/leaf/" in c["name"] and "/fold/" not in c["name"] and gates:
                gate = min(gates, key=lambda v: (v[0] - x) ** 2 + (v[2] - z) ** 2)
                c0 = q.mean(0); spin = lambda b: (c0[0] * np.cos(b) + c0[2] * np.sin(b)) * gate[3] + (-c0[0] * np.sin(b) + c0[2] * np.cos(b)) * gate[4]
                a += turn if spin(a + 0.3) < spin(a - 0.3) else -turn
            u = np.stack([q[:, 0] * np.cos(a) + q[:, 2] * np.sin(a) + x, q[:, 1] + y, -q[:, 0] * np.sin(a) + q[:, 2] * np.cos(a) + z], 1)
            f = np.array(c["faces"]) + base; base += len(u)
            P.append(u); T.append(f); K.append(np.full(len(f), w.KINDS.index(c["kind"]) if isinstance(c["kind"], str) else 0, "u1")); G.append(np.zeros(len(f), int))
    P, T, K, G = map(np.concatenate, (P, T, K, G))
    with open(path + "-shown.vmsh", "wb") as f: f.write(b"VMSH" + np.array([len(P), len(T)], "<u4").tobytes() + P.astype("<f8").tobytes() + T.astype("<i4").tobytes() + K.astype("u1").tobytes() + G.astype("<i4").tobytes())
    if os.path.exists(path + ".names"): open(path + "-shown.names", "w").write(open(path + ".names").read())
    print("copies", len(copies), "triangles of copies", sum(len(c["faces"]) * len(c["frames"]) for c in copies))

if __name__ == "__main__": shown(sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else None)

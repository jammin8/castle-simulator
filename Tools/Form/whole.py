import json, math, sys
import numpy as np
sys.path.insert(0, __file__.rsplit("/", 1)[0])


def main():
    path, out = sys.argv[1], sys.argv[2]
    b = np.memmap(path, "u1", "r"); n, m = (int(v) for v in np.frombuffer(b[4:12].tobytes(), "<u4")); a = 12
    p = np.frombuffer(b[a:a + n * 24].tobytes(), "<f8").reshape(-1, 3); a += n * 24
    t = np.frombuffer(b[a:a + m * 12].tobytes(), "<i4").reshape(-1, 3); a += m * 12
    kind = np.frombuffer(b[a:a + m].tobytes(), "u1"); a += m; tag = np.frombuffer(b[a:a + m * 4].tobytes(), "<i4")
    base = path[:-5]; names = open(base + ".names").read().rstrip("\n").split("\n")
    kinds = {l.split(" ", 2)[2].rsplit(" ", 1)[0]: int(l.split(" ", 2)[1]) for l in names if l.startswith("kind")}
    tags = sum(l.startswith("tag") for l in names)
    P, T, K, G, first, extra = [p], [t], [kind], [tag], n, []
    copies = json.load(open(base + ".copies"))
    if len(sys.argv) > 3 and sys.argv[3] == "decks":
        top = lambda c: "/".join(c["name"].split("/")[:2]); leaf = {top(c) for c in copies if "/leaf" in c["name"]}; decks = {top(c) for c in copies if "/beam/" in c["name"] and c["name"].startswith("opening/")} - leaf; copies = [c for c in copies if top(c) in decks or c["name"].startswith("keep/backflight")]
    for c in copies:
        v, f = np.array(c["points"], float), np.array(c["faces"], np.int32); k = c["kind"]; k = k if isinstance(k, str) else k["side"]
        for x, y, z, turn, tilt, size in c["frames"]:
            s, q = math.sin(turn), math.cos(turn); w = v * size
            P.append(np.c_[w[:, 0] * q + w[:, 2] * s + x, w[:, 1] + y, -w[:, 0] * s + w[:, 2] * q + z]); T.append(f + first); first += len(v)
            K.append(np.full(len(f), kinds[k], "u1")); G.append(np.full(len(f), tags, "<i4"))
        extra.append(f"tag {tags} {c['name'].replace(' ', '_')} {c['part']}"); tags += 1
    p, t, kind, tag = np.concatenate(P), np.concatenate(T), np.concatenate(K), np.concatenate(G)
    with open(out, "wb") as f: f.write(b"VMSH" + np.array([len(p), len(t)], "<u4").tobytes() + p.astype("<f8").tobytes() + t.astype("<i4").tobytes() + kind.astype("u1").tobytes() + tag.astype("<i4").tobytes())
    open(out[:-5] + ".names", "w").write("\n".join(names + extra) + "\n")
    print(f"{len(extra)} loose pieces, {len(t) - m} triangles added to {m}")


main()

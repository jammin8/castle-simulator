import fnmatch, json, os, resource, shutil, subprocess, sys, tempfile, time
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))


def load(path):
    b = open(path, "rb").read()
    n, m = (int(v) for v in np.frombuffer(b, "<u4", 2, 4))
    p = np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3)
    t = np.frombuffer(b, "<i4", 3 * m, 12 + 24 * n).reshape(-1, 3)
    return p, t, np.frombuffer(b, "u1", m, 12 + 24 * n + 12 * m), np.frombuffer(b, "<i4", m, 12 + 24 * n + 13 * m)


def save(path, p, t, kind, tag):
    with open(path, "wb") as f:
        f.write(b"VMSH" + np.array([len(p), len(t)], "<u4").tobytes())
        for v, form in ((p, "<f8"), (t, "<i4"), (kind, "u1"), (tag, "<i4")):
            f.write(np.ascontiguousarray(v, form).tobytes())


def lean():
    if sys.platform.startswith("linux"):
        most = int(os.environ.get("STONE_MEMORY", "4000")) * 10 ** 6
        resource.setrlimit(resource.RLIMIT_AS, (most, most))


def packed(p, t):
    used, inverse = np.unique(t, return_inverse=True)
    return used, inverse.reshape(-1, 3)


def rows(p):
    return np.ascontiguousarray(p + 0.0, "<f8").view("V24").ravel()


def splice(p, t, kind, tag, rest, q, s, near_kind, near_tag, border):
    used, old = packed(p, t[rest])
    place = np.full(len(p), -1, np.int64)
    place[used] = np.arange(len(used))
    order = border[np.argsort(rows(p[border]))]
    names, mine = rows(p[order]), rows(q)
    at = np.minimum(np.searchsorted(names, mine), max(0, len(names) - 1))
    same = names[at] == mine if len(names) else np.zeros(len(q), bool)
    if np.unique(at[same]).size < np.unique(names).size:
        raise SystemExit("a point on the border of the near part has moved")
    where = np.empty(len(q), np.int64)
    where[same] = place[order[at[same]]]
    where[~same] = len(used) + np.arange(int((~same).sum()))
    return np.r_[p[used], q[~same]], np.r_[old, where[s]], np.r_[kind[rest], near_kind], np.r_[tag[rest], near_tag]


def main():
    if len(sys.argv) < 4:
        sys.exit("usage: stone_near.py in.vmsh out.vmsh x,y,z [reach=25] [only=piece*] [detail=1] [seconds=180] [alone=1]   lays stones only in pieces within reach of the eye; the rest stays as it is, or is left out with alone=1")
    source, out, eye = sys.argv[1], sys.argv[2], np.array([float(v) for v in sys.argv[3].split(",")])
    rest = dict(v.split("=", 1) if "=" in v else ("reach", v) for v in sys.argv[4:])
    reach = float(rest.get("reach", 25))
    tool = os.environ.get("STONE_TOOL") or os.path.join(HERE, "../../Build/Form/tool/stone")
    if not os.path.exists(tool):
        subprocess.run(["bash", os.path.join(HERE, "stone.sh")], check=True)
    p, t, kind, tag = load(source)
    corner = p[t]
    gap = np.maximum(0, np.maximum(corner.min(1) - eye, eye - corner.max(1)))
    size = int(tag.max()) + 2
    far = np.full(size, np.inf)
    stem, end = os.path.splitext(source)[0], os.path.splitext(out)[0]
    land = np.zeros(256, bool)
    land[255] = True
    for line in open(stem + ".names"):
        q = line.split()
        if q[0] == "kind" and q[-1] == "land":
            land[int(q[1])] = True
    built = ~land[kind]
    np.minimum.at(far, tag[built] + 1, np.sqrt((gap[built] ** 2).sum(1)))
    plain, near, chosen = [], [], np.zeros(size, bool)
    for line in open(stem + ".names"):
        q = line.rstrip("\n").split(" ")
        if q[0] != "tag":
            continue
        k, name, part = int(q[1]), " ".join(q[2:-1]), q[-1]
        keep = k + 1 < size and far[k + 1] <= reach and fnmatch.fnmatch(name, rest.get("only", "*"))
        (near if keep else plain).append((part, name))
        if keep:
            chosen[k + 1] = True
    if not chosen.any():
        sys.exit("no piece within reach")
    mine = chosen[tag + 1] & built
    touched = np.zeros(len(p), bool)
    touched[t[mine]] = True
    crop = touched[t].any(1)
    inside, outside = np.zeros(len(p), bool), np.zeros(len(p), bool)
    inside[t[crop]] = True
    outside[t[~crop]] = True
    book = json.load(open(os.path.join(HERE, "stone.json")))
    book["pieces"] = [[f"{part}:{name}", "*", "none"] for part, name in plain] + book["pieces"]
    with tempfile.TemporaryDirectory() as d:
        used, small = packed(p, t[crop])
        save(f"{d}/in.vmsh", p[used], small, kind[crop], tag[crop])
        for e in (".names", ".places"):
            if os.path.exists(stem + e):
                shutil.copy(stem + e, f"{d}/in{e}")
        json.dump(book, open(f"{d}/book.json", "w"))
        print(f"{len(near)} pieces within {reach:g} m get stones, {len(plain)} stay plain", flush=True)
        start = time.time()
        subprocess.run([tool, f"{d}/in.vmsh", f"{d}/out.vmsh", "--table", f"{d}/book.json", "--detail", rest.get("detail", "1")], check=True, timeout=float(rest.get("seconds", 180)), preexec_fn=lean)
        print(f"stones laid in {time.time() - start:.1f} s", flush=True)
        q, s, near_kind, near_tag = load(f"{d}/out.vmsh")
    if rest.get("alone"):
        keep = chosen[near_tag + 1] & ~land[near_kind]
        used, s = packed(q, s[keep])
        save(out, q[used], s, near_kind[keep], near_tag[keep])
    else:
        save(out, *splice(p, t, kind, tag, ~crop, q, s, near_kind, near_tag, np.where(inside & outside)[0]))
    for e in (".names", ".places", ".copies"):
        if stem != end and os.path.exists(stem + e):
            shutil.copy(stem + e, end + e)


if __name__ == "__main__":
    main()

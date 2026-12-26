import importlib, math, os, subprocess, sys, time
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kit

VIEW = os.path.expanduser("~/.t3/scratch/vesper-form/scans/bin/view")


def load(names):
    for n in names:
        importlib.import_module(n)


def write(path, p, f, kind=None, tag=None):
    kind = np.zeros(len(f), np.uint8) if kind is None else kind
    tag = np.zeros(len(f), np.int32) if tag is None else tag
    with open(path, "wb") as o:
        o.write(b"VMSH" + np.array([len(p), len(f)], "<u4").tobytes() + np.asarray(p, "<f8").tobytes() + np.asarray(f, "<i4").tobytes() + np.asarray(kind, "u1").tobytes() + np.asarray(tag, "<i4").tobytes())


def man(at):
    k = kit.Kit("man", 0, 2)
    with k.at(*at):
        k.lathe([(0, 0.0), (0.09, 0.02), (0.1, 0.5), (0.13, 0.9), (0.17, 1.1), (0.2, 1.42), (0.07, 1.5), (0.06, 1.55), (0.1, 1.66), (0.08, 1.78), (0, 1.8)], 10, "cloth")
    return k.done()


def main():
    module, out = sys.argv[1], sys.argv[2]
    only = [a for a in sys.argv[3:] if not a.startswith("--")]
    level = 2
    for a in sys.argv[3:]:
        if a.startswith("--level="):
            level = int(a[8:])
    load(module.split(","))
    try:
        import use
        use.settle()
    except (AssertionError, KeyError):
        pass
    whole = "--all" in sys.argv
    names = only or [n for n, s in kit.SHAPES.items() if s["module"] in module.split(",")]
    items = []
    print(f"{'shape':22s} {'near':>5s} {'mid':>5s} {'far':>4s}  size x y z")
    for n in names:
        for v in range(kit.SHAPES[n]["count"]) if whole else kit.SHAPES[n].get("use", range(kit.SHAPES[n]["count"])):
            t = time.time()
            try:
                three = [kit.make(n, v, q) for q in (2, 1, 0)]
            except Exception as e:
                print("BAD", n, v, repr(e)[:200])
                continue
            a, b = three[0]["box"]
            c = [len(q["f"]) for q in three]
            size = b - a
            note = "" if 40 <= c[0] <= 2000 and c[1] <= max(60, c[0] * 0.45) and c[2] <= 72 else "  <- count"
            wild = max(np.abs(np.r_[q["box"][0] - a, q["box"][1] - b]).max() for q in three[1:])
            note += "  <- levels differ %.2f m" % wild if wild > max(0.06, 0.12 * size.max()) else ""
            note += "  <- slow %.1f s" % (time.time() - t) if time.time() - t > 2 else ""
            print(f"{n + ' ' + str(v):22s} {c[0]:5d} {c[1]:5d} {c[2]:4d}  {size[0]:.2f} {size[1]:.2f} {size[2]:.2f} base {a[1]:.2f}{note}")
            items.append((n, v, three[2 - level]))
    if out == "-" or not items:
        return
    per = 12 if len(items) <= 12 else 9
    os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
    pages = []
    for page in range(0, len(items), per):
        group = items[page:page + per]
        lines = []
        for i, (n, v, q) in enumerate(group):
            a, b = q["box"]
            c, size = (a + b) / 2, b - a
            reach = max(size[0], size[1] * 1.3, size[2], 0.35)
            g = max(4, reach * 2)
            who = man((b[0] + 0.45, 0, c[2] - 0.2))
            shows = reach > 0.8
            floor = np.array([(-g, 0, -g), (g, 0, -g), (g, 0, g), (-g, 0, g), (-g, -9, -g), (g, -9, -g), (g, -9, g), (-g, -9, g)], float) + [c[0], 0, c[2]]
            ff = np.array([(0, 2, 1), (0, 3, 2), (4, 5, 6), (4, 6, 7), (0, 1, 5), (0, 5, 4), (1, 2, 6), (1, 6, 5), (2, 3, 7), (2, 7, 6), (3, 0, 4), (3, 4, 7)])
            p, f = [floor, q["p"]], [ff, q["f"] + 8]
            if shows:
                p.append(who["p"])
                f.append(who["f"] + 8 + len(q["p"]))
            mesh = f"/tmp/life-{os.getpid()}-{page}-{i}.vmsh"
            write(mesh, np.concatenate(p), np.concatenate(f))
            d = reach * 1.55 + 0.5
            t = 0.62 + 0.2 * (i % 2)
            eye = (c[0] + d * math.sin(t), c[1] + d * 0.52, c[2] + d * math.cos(t))
            lines.append(f"{n} {v} ({len(q['f'])}) | {mesh} | s fly {eye[0]:.3f} {eye[1]:.3f} {eye[2]:.3f} {c[0] + (0.18 if shows else 0):.3f} {c[1]:.3f} {c[2]:.3f} 36 | noman facets")
        table = f"/tmp/life-{os.getpid()}-{page}.txt"
        open(table, "w").write("\n".join(lines) + "\n")
        name = out if len(items) <= per else out.replace(".png", f"-{page // per + 1}.png")
        pages.append((table, name))
    for table, name in pages:
        r = subprocess.run([VIEW, "grid", table, "-o", name, "--threads", "4", "--fast", "--size", "640x480", "--columns", "3"], capture_output=True, text=True)
        print(name if r.returncode == 0 else r.stdout[-600:] + r.stderr[-600:])
    os.system(f"rm -f /tmp/life-{os.getpid()}-*")


main() if __name__ == "__main__" else None

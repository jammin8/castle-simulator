import json, math, os, subprocess, sys, tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Form", "life"))
try:
    import numpy as np
    from rays import Rays
except ImportError:
    np = Rays = None

WALL, FLOOR, SUNK = 0.012, 0.025, 0.06
FREE = {"bracket": 0.12, "lantern": 0.06, "brazier": 0.25, "small": 0.04, "niche": 0.05}


def check(mesh, items):
    ray = Rays(mesh)
    points, who = [], []
    for i, q in enumerate(items):
        for p in q["touch"]:
            points.append(p[:3]), who.append(i)
    gap = ray.near(points)
    flame = np.array([q["flame"] for q in items])
    clear = ray.near(flame)
    n = np.array([q.get("normal", [0, 1, 0]) for q in items], float)
    root = np.array([q["at"] for q in items])
    seen = ray(root + n * 0.02, flame - root - n * 0.02, 1.0)[:, 0] >= 1
    worst = np.zeros(len(items))
    for g, i in zip(gap, who):
        worst[i] = max(worst[i], g)
    bad = []
    for i, q in enumerate(items):
        limit = WALL if q["kind"] in ("bracket", "lantern", "small") else FLOOR
        why = []
        if worst[i] > limit:
            why.append(f"touches nothing: {worst[i] * 100:.1f} cm from the nearest solid")
        if clear[i] < FREE.get(q["kind"], 0.1):
            why.append(f"flame {clear[i] * 100:.0f} cm from a solid")
        if not seen[i]:
            why.append("a solid stands between foot and flame")
        if why:
            bad.append((q["id"], q["kind"], *[round(v, 2) for v in q["at"]], "; ".join(why)))
    return worst, clear, bad


def feet(items, mesh):
    ray = Rays(mesh)
    p = np.array([q["at"] for q in items], float)
    down = ray(p + (0, 0.6, 0), (0, -1, 0), 40)[:, 0] - 0.6
    return down


OWNER = {"camp works": "Siege camp", "machines": "Machines", "lamps": "Castle life", "windows": "Castle life"}


def shapes(mesh, path, out):
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "Form", "life", "things.cpp")
    tool = os.path.join(tempfile.gettempdir(), f"vesper-things-{os.getuid()}-{int(os.path.getmtime(here))}")
    if not os.path.exists(tool):
        part = f"{tool}.{os.getpid()}"
        subprocess.run(["c++", "-O3", "-std=c++17", "-pthread", here, "-o", part], check=True)
        os.replace(part, tool)
    lines = subprocess.run([tool, mesh, path], check=True, capture_output=True, text=True).stdout.splitlines()
    raw = open(path, "rb").read()
    lost = [n for n in ("Camp works", "machines") if n.encode() not in raw]
    if lost:
        print("not in the file, so not checked:", ", ".join(lost))
        return 2
    rows = [v.split("\t") for v in lines[1:]]
    rows = [r for r in rows if r[5] != "0.00 x 0.00 x 0.00"]
    rows = [r for r in rows if float(r[7]) > (0.03 if r[0] == "floats" else 0.10)]
    rows.sort(key=lambda r: (r[1], r[0], -float(r[7])))
    count = {}
    for r in rows:
        count.setdefault((r[1], r[0]), []).append(float(r[7]))
    print(f"{lines[0].split()[0]} parts in the picture, {len(rows)} faults")
    for (name, kind), gaps in count.items():
        print(f"  {name} ({OWNER.get(name.lower(), 'no owner named')}): {len(gaps)} {'more than 3 cm off' if kind == 'floats' else 'more than 10 cm sunk'}, worst {max(gaps) * 100:.0f} cm")
    text = "kind\tname\tx\ty\tz\tsize\tparts\tmetres\n" + "".join("\t".join(r) + "\n" for r in rows)
    if out:
        open(out, "w").write(text)
    return 1 if rows else 0


def main():
    if len(sys.argv) < 3:
        print("usage: Tools/floating.py <world.vmsh> <lamps.json | things.json | things.bin> [out.tsv]   every lamp, thing or drawn part against the nearest solid; exit 1 when one floats; things.bin comes from the game: --smoke --seed=7 --minute=0.3 --only-tour --views=<folder> --tour=<file> --things=<things.bin>")
        sys.exit(64)
    mesh, path = sys.argv[1:3]
    if path.endswith(".bin"):
        sys.exit(shapes(mesh, path, sys.argv[3] if len(sys.argv) > 3 else None))
    data = json.load(open(path))
    if "lamps" in data:
        worst, clear, bad = check(mesh, data["lamps"])
        print(f"{len(worst)} lamps: widest gap {worst.max() * 100:.2f} cm, middle {np.median(worst) * 100:.2f} cm, nearest solid to a flame {clear.min() * 100:.0f} cm, {len(bad)} faults")
    else:
        names = {v["id"]: k for k, v in data["kinds"].items()}
        rows = [q for q in data["things"] if names[q[0]] not in ("bracket", "ropehung")]
        down = feet([dict(at=q[2:5]) for q in rows], mesh)
        bad = [(names[q[0]], q[1], *q[2:5], f"{g:+.2f} m to the floor" if g < 50 else "sunk over 0.6 m") for q, g in zip(rows, down) if abs(g) > 0.1]
        print(f"{len(rows)} standing things: {len(bad)} more than 10 cm off the floor, {int((down > 0.1).sum() - (down > 50).sum())} of them in the air (first look only, one ray at the middle; things on other things are named too)")
    for b in bad[:15]:
        print("  ", *b)
    if len(sys.argv) > 3:
        open(sys.argv[3], "w").write("".join("\t".join(map(str, b)) + "\n" for b in bad))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()

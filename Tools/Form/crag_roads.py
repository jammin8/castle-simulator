import json, os, sys


def main():
    ground, out = sys.argv[1:3]; lines = []; seen = set()
    for w in json.load(open(os.path.join(ground, "ways.json")))["ways"]:
        if w.get("kind") in ("inside", "secret"): continue
        q = [p for p in w["points"]]; seen.add(w["id"])
        if len(q) > 1: lines.append(f"road {w['id']} {float(w['width']):.2f} {len(q)} " + " ".join(f"{p[0]} {p[2]} {p[1]}" for p in q))
    for l in open(os.path.join(ground, "now/footpaths.txt")):
        t = l.split()
        if len(t) < 7 or t[0] != "trod": continue
        q = [float(a) for a in t[3:]]; lines.append(f"road {t[1]}-trod {float(t[2]):.2f} {len(q) // 2} " + " ".join(f"{a} 0 {b}" for a, b in zip(q[::2], q[1::2])))
    open(out, "w").write("\n".join(lines) + "\n"); print("ways", len(lines))


if __name__ == "__main__": main()

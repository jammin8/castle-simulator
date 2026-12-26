import sys
G = {}
for l in open(sys.argv[1]):
    p = l.split(None, 3)
    if len(p) >= 3:
        try: G.setdefault(p[0], []).append((float(p[1]), float(p[2]), p[3].strip() if len(p) > 3 else ""))
        except ValueError: pass
least = float(sys.argv[2]) if len(sys.argv) > 2 else 0.25
print({k: len(v) for k, v in G.items()}, "shown with a time", sum(x[0] > 0 for x in G.get("shown", [])))

def cover(k, a, b):
    e = a; n = 0
    for x, y in sorted((max(p[0], a), min(p[1], b)) for p in G.get(k, []) if p[1] > a and p[0] < b):
        if y > e: n += y - max(x, e); e = y
    return n
s = sorted(x[1] for x in G["chip"])
for a, b in zip(s, s[1:]):
    if b - a <= least: continue
    use, mem = {}, {}
    for x, y, w in G.get("users", []):
        if y > a and x < b:
            for p in w.split(";"):
                if "=" in p:
                    n, v = p.rsplit("=", 1); n = n.split(", ")[-1]; use[n] = use.get(n, 0) + float(v)
    for x, y, w in G.get("memory", []):
        if y > a and x < b:
            for p in w.split(";"):
                n, v = p.split("="); mem[n] = min(mem.get(n, 1e12), int(v)) if n == "free" else mem.get(n, 0) + int(v)
    print(f"{a - s[0]:7.1f} s: no finished picture for {b - a:.2f} s | main busy {cover('main', a, b):.2f}, waiting for a canvas {cover('canvas', a, b):.2f}, chip busy {cover('chip', a, b):.2f} | chip time by program:", " ".join(f"{n} {v:.0f}" for n, v in sorted(use.items(), key=lambda p: -p[1])[:5]), "|", " ".join(f"{k} {v}" for k, v in mem.items() if v))

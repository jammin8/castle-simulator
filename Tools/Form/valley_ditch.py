import numpy as np, heapq, sys

STEPS = [(a, b, 0.5 * np.hypot(a, b)) for a in range(-1, 2) for b in range(-1, 2) if a or b]
DITCHES = dict(crown=dict(x=(-10, 10), z=(3, 12), floor=5.3, foot=(9.5, 12), lip=8.6), east=dict(x=(20.5, 40), z=(5, 12), floor=5.3, foot=(8.5, 12), lip=8.1))

def climb(h, allow, starts, ends, cost):
    q = [(0.0, c) for c in starts]; best = {c: 0.0 for c in starts}; came = {}
    while q:
        g, c = heapq.heappop(q)
        if g > best[c]: continue
        if ends[c]:
            p = [c]
            while c in came: c = came[c]; p.append(c)
            return g, p[::-1]
        for u, v, d in STEPS:
            n = (c[0] + u, c[1] + v)
            if not allow[n]: continue
            m = cost(g, c, n, d)
            if m < best.get(n, 9e9) - 1e-9: best[n] = m; came[n] = c; heapq.heappush(q, (m, n))
    return None, []

def measure(h, name, wide=0):
    one = DITCHES[name]; Z, X = np.mgrid[0:1153, 0:1025]; X = X / 2 - 256; Z = Z / 2 - 312; full = np.hypot(*np.gradient(h, 0.5))
    box = (X >= one["x"][0] - wide) & (X <= one["x"][1] + wide) & (Z >= one["z"][0]) & (Z <= one["z"][1])
    starts = list(zip(*np.nonzero(box & (h < one["floor"]) & (Z >= one["foot"][0]) & (Z <= one["foot"][1])))); ends = box & (h >= one["lip"]) & (Z < one["foot"][0])
    slope = lambda c, n, d: max(abs(h[n] - h[c]) / d, full[n]); out = {}
    out["easiest"] = climb(h, box, starts, ends, lambda g, c, n, d: max(g, slope(c, n, d)))
    for need in (1.7, 2.0): out[need] = climb(h, box, starts, ends, lambda g, c, n, d: g + 1e-4 * d + (max(h[n] - h[c], 0) if slope(c, n, d) >= need else 0))
    return out

def main(path):
    h = np.fromfile(path, "<f4").reshape(1153, 1025).astype(float); good = True
    for name in DITCHES:
        r = measure(h, name); g, p = r["easiest"]; say = lambda p: " ".join("(%g,%g) %.1f" % (c[1] / 2 - 256, c[0] / 2 - 312, h[c]) for c in p[-9:])
        if g is None: print(name, "no way up found"); continue
        ok = g >= 2 and r[2.0][0] >= 3; good &= ok
        print("%s ditch: %s; easiest way up %d%%, at %s" % (name, "ok" if ok else "FAIL", 100 * g, say(p)))
        for need in (1.7, 2.0): print("  steeper than %d%%: %.1f m on the way with least of it, at %s" % (100 * need, r[need][0], say(r[need][1])))
    print("ditches", "PASS" if good else "FAIL")

if __name__ == "__main__": main(sys.argv[1])

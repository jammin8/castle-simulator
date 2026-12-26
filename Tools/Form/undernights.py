import sys, math, collections
rows = [l.rstrip("\n").split(",", 5) for l in open(sys.argv[1]) if l.count(",") >= 4]
by = collections.defaultdict(dict)
for k, seed, won, clock, line, *log in rows: by[k][int(seed)] = (int(won), int(clock), log[0] if log else "")
base = by.get("none", {})
print("%-8s %6s %8s %8s %10s %10s %8s  %s" % ("kind", "nights", "host won", "+-95%", "to host", "to ward", "minutes", "what happened"))
for k, d in by.items():
    n = len(d); p = sum(v[0] for v in d.values()) / n; same = [s for s in d if s in base]
    up = sum(d[s][0] > base[s][0] for s in same); down = sum(d[s][0] < base[s][0] for s in same)
    say = collections.Counter()
    for v in d.values():
        for word in ("did it", "failed", "never got there", "opened from inside", "stores burnt", "finds the way", "learns of it", "alarm"): say[word] += word in v[2]
    print("%-8s %6d %7.1f%% %7.1f%% %10d %10d %8.1f  %s" % (k, n, p * 100, 196 * math.sqrt(p * (1 - p) / n), up, down, sum(v[1] for v in d.values()) / n / 60, ", ".join(f"{w} {c * 100 // n}%" for w, c in say.items() if c)))

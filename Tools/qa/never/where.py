import json, sys, glob
from collections import Counter, defaultdict
ring = ["field", "ward", "terrace", "keep"]
folder, only = sys.argv[1], sys.argv[2:] 
tot = Counter(); why = Counter(); best = {"wall": [], "ward": []}
for path in sorted(glob.glob(folder + "/[ADW]-*.jsonl")):
    M = [json.loads(l) for l in open(path) if l.strip()]
    end = [m for m in M if "end" in m]; M = [m for m in M if "rows" in m]
    if not M: print(path, "empty"); continue
    name = f"{M[0]['seat']}{M[0]['seed']}"
    still = defaultdict(int); stands = []; fights = []; spell = 0; longest = (0, 0)
    for m in M:
        R = [r for r in m["rows"] if not r.get("gone")]
        n = sum(r["melee"] > 0 for r in R); f = sum(p["s"] for p in m["pairs"]); fights.append((n, f, sum(r["shots"] for r in R)))
        tot["ten"] += len(m["touch"]); tot["ten empty"] += sum(t == 0 for t in m["touch"]); tot["minutes"] += 1; tot["minutes with melee"] += n > 0; tot["minutes with melee over 30 pair seconds"] += f > 30; tot["minutes with nobody in melee and no arrows"] += n == 0 and fights[-1][2] == 0
        spell = 0 if n else spell + 1; longest = max(longest, (spell, m["minute"]))
        for p in m["pairs"]:
            wall = min(abs(p["z"] - 0), 99) < 14 and abs(p["x"]) < 60
            best["ward" if p["ring"] >= 1 else "wall"].append((p["s"], name, m["minute"], p["who"], p["x"], p["z"], ring[max(0, p["ring"])]))
        for r in R:
            ok = r["net"] < 3 and r["walked"] < 6 and r["melee"] == 0 and r["shots"] == 0 and r["far"] < 60
            inside = True
            key = r["id"]; still[key] = still[key] + 1 if ok and inside else 0
            if still[key] >= 2:
                tot["company-minutes standing"] += 1
                k = ("A" if r["A"] else "D", r["job"], "stuck" if r["stuck"] else "at goal" if r["goal"] < 5 else "goal %s" % ("near" if r["goal"] < 20 else "far"), "seen" if r["known"] else "unseen", "same ring" if r["ring"] == r["foering"] else "other ring", r["kind"])
                why[k[:5]] += 1; stands.append((m["minute"], r["id"], *k, r["far"], r["aim"], r["intent"], r["hp"], r["morale"], r["fatigue"]))
            tot["company-minutes"] += 1
    if only and name not in only: 
        continue
    print(f"\n{name}: {end[0]['end'] if end else '?'} {end[0]['ending'] if end else ''} at {end[0]['minutes'] if end else M[-1]['minute']}; longest without melee {longest[0]} min up to {longest[1]}")
    print("  companies in melee per minute:", " ".join(str(f[0]) for f in fights))
    print("  shots per minute:            ", " ".join(str(f[2]) for f in fights))
    print("  ways in:", "; ".join(f"{x['where']} {x['minute']:.0f}' {x['source']}" for x in M[-1]["falls"]))
    for t in [10, 20, 26, 35, 48]:
        m = next((m for m in M if m["minute"] == t), None)
        if not m: continue
        w = defaultdict(Counter)
        for r in m["rows"]:
            if not r.get("gone"): w[("A" if r["A"] else "D", r["wing"])][ring[max(0, r["ring"])]] += 1
        print(f"  {t}':", "; ".join(f"{k[0]}{k[1]} {dict(v)}" for k, v in sorted(w.items())))
print("\nALL", dict(tot))
for k, v in why.most_common(22): print("  %4d" % v, k)
for k in best:
    best[k].sort(reverse=True); print(k, best[k][:8])
json.dump(None, open("/dev/null", "w"))

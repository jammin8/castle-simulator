import json, sys, glob, re
from collections import Counter

gates = ["West gate", "Crown gate", "East gate", "Shepherd's door", "Pass gate", "Water gate", "West ramp", "East ramp", "Keep door", "Keep stair"]
ramps = {6, 7}
houses = ["Great barn", "Log cabin", "Water mill", "Farmhouse", "Watch hut", "Sheepfold", "Toll house", "Ridge shelter"]

def nights(folder, name):
    out = []
    for path in glob.glob(f"{folder}/{name}-[0-9]*.json"):
        out += [json.loads(l) for l in open(path) if l.strip()]
    return sorted(out, key=lambda n: n["seed"])

def span(v):
    v = sorted(v)
    return "never" if not v else f"minute {v[0]:.0f} to {v[-1]:.0f}, middle {v[len(v) // 2]:.0f}"

def table(all_, name):
    n = len(all_)
    print(f"\n== {name}: {n} nights, attackers win {sum(a['winner'] == 'A' for a in all_)}, seconds a night {sum(a['took'] for a in all_) / max(1, n):.0f}")
    if not n: return
    def row(title, test, more=""):
        k = sum(1 for a in all_ if test(a))
        print(f"  {k:3d} of {n}  {title}{'   ' + more if more else ''}{'   <-- NEVER' if k == 0 else ''}")
    forced = lambda a: [f for f in a["falls"] if f["gate"] >= 0 and f["source"] not in ("climb", "unbarred")]
    outer = lambda a: [f for f in forced(a) if f["gate"] < 6]
    row("a gate is forced", forced, str(dict(Counter(f"{gates[f['gate']]} by {f['source']}" for a in all_ for f in forced(a)))))
    row("an OUTER gate is forced", outer, span([min(f["minute"] for f in outer(a)) for a in all_ if outer(a)]))
    row("a gate is unbarred from inside", lambda a: any(f["gate"] >= 0 and f["source"] in ("climb", "unbarred") for f in a["falls"]), str(dict(Counter(gates[f["gate"]] for a in all_ for f in a["falls"] if f["gate"] >= 0 and f["source"] in ("climb", "unbarred")))))
    print("        lowest state of each gate over all nights:", ", ".join(f"{gates[g]} {min(a['gates'][g] for a in all_):.2f}" for g in range(len(gates)) if g not in ramps))
    row("a wall section falls", lambda a: any(f["section"] >= 0 for f in a["falls"]), str(dict(Counter(f"section {f['section']} by {f['source']}" for a in all_ for f in a["falls"] if f["section"] >= 0))))
    row("a house catches fire", lambda a: max(a["burning"]) > 0.02, str(dict(Counter(houses[b] for a in all_ for b, v in enumerate(a["burning"]) if v > 0.02))))
    row("a house burns hard (fire over a quarter)", lambda a: max(a["burning"]) > 0.25)
    row("a house is lost to use (standing 0.35 or less)", lambda a: min(a["standing"]) <= 0.35, str(dict(Counter(houses[b] for a in all_ for b, v in enumerate(a["standing"]) if v <= 0.35))))
    row("a house falls or burns down to a quarter", lambda a: min(a["standing"]) <= 0.25)
    print("        lowest state of each house over all nights:", ", ".join(f"{houses[b]} {min(a['standing'][b] for a in all_):.2f}" for b in range(len(houses))))
    row("an engine is lost", lambda a: a["engines"], str(dict(Counter(f"{'attackers' if e['attacker'] else 'defenders'}' engine {e['engine']}{' by fire' if e['scorch'] < 0.5 else ''}" for a in all_ for e in a["engines"]))))
    row("an enemy company comes within 9 m of an engine", lambda a: any(h["pressed"] > 0 for h in a["health"]))
    row("an engine takes any harm", lambda a: any(h["lowest"] < 0.999 for h in a["health"]), f"lowest {min([h['lowest'] for a in all_ for h in a['health']] or [1]):.2f}")
    print("        engines on the field at the start:", dict(Counter(f"{sum(h['attacker'] for h in a['health'])} against {sum(not h['attacker'] for h in a['health'])}" for a in all_)))
    for key, title in (("ward", "attackers reach the lower ward"), ("terrace", "attackers reach the terrace"), ("court", "attackers reach the court before the keep or the keep")):
        row(title, lambda a: a[key] >= 0, span([a[key] for a in all_ if a[key] >= 0]))
    row("a ladder is raised", lambda a: a["ladders"] > 0, f"{sum(a['ladders'] for a in all_) / n:.1f} a night, at most {max(a['together'] for a in all_)} at once")
    row("a captain dies", lambda a: a["captains"] > 0)
    print("  endings:", dict(Counter(a["ending"] for a in all_)))
    print("  furthest line:", dict(sorted(Counter(a["line"] for a in all_).items())))
    for key, title in (("kinds", "events of the battle"), ("beasts", "events of the creatures")):
        print(f"  {title}, nights in which they happen:", ", ".join(f"{k} {sum(1 for a in all_ if a[key].get(k))}" for k in sorted({k for a in all_ for k in a[key]})))
    print("  work, company-minutes a night:", ", ".join(f"{k} {sum(a['work'].get(k, 0) for a in all_) / n:.1f}" for k in sorted({k for a in all_ for k in a["work"]})))
    print("  a dragon's flame on the ground came nearest to a house by", min([a.get("scorched", 999) for a in all_]), "m; orders to burn:", dict(Counter(a.get("answer", "-") for a in all_)))
    none = [a["seed"] for a in all_ if not outer(a) and max(a["burning"]) <= 0.02 and min(a["standing"]) > 0.35 and not a["engines"]]
    print(f"  nights in which NONE of the three happens (outer gate forced, house burns or falls, engine lost): {len(none)} of {n}: seeds {none}")

folder = sys.argv[1]
for name, title in [p.split("=") for p in sys.argv[2:]] or [("one", "p23"), ("two", "p24")]:
    table(nights(folder, name), title)

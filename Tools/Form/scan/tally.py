import json
import sys

name, judges = sys.argv[1], sys.argv[2:]
k = json.load(open(f"Build/RealScans/blind/{name}-key.json"))
J = [json.load(open(q)) for q in judges]
kinds = {}
for n, v in sorted(k.items()):
    kind = "two real" if v["made"] == "none" else v["ours"].split("-")[0] if "view" not in v and len(v["ours"]) < 12 else v["real"].split()[0]
    for j in J:
        kinds.setdefault(kind, []).append((j[n]["side"] == v["made"], j[n]["sure"], j[n]["looks"]))
    print(n, v["made"], kind, v["ours"], v["real"].split()[0], [("FOUND" if j[n]["side"] == v["made"] else "missed", j[n]["sure"], j[n]["looks"]) for j in J])
    for j in J:
        print("     ", j[n]["tell"], "| FIX", j[n]["fix"])
for a, b in kinds.items():
    print(a, "found", sum(q[0] for q in b), "of", len(b), "sure", round(sum(q[1] for q in b) / len(b)), "looks", round(sum(q[2] for q in b) / len(b), 1))
t = [q for a, b in kinds.items() if a != "two real" for q in b]
print("ALL found", sum(q[0] for q in t), "of", len(t), "sure", round(sum(q[1] for q in t) / len(t)), "looks", round(sum(q[2] for q in t) / len(t), 1))
for j in J:
    print("WORST", j["worst"])

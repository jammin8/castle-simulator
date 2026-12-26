import collections
import json
import sys

key = json.load(open(sys.argv[1]))
judges = [json.load(open(f)) for f in sys.argv[2:]]
hit, sure, looks, none, picks = 0, [], [], [], collections.Counter()
for n, v in sorted(key.items()):
    row = [(j[n]["side"], j[n]["sure"]) for j in judges]
    print(n, "ours", v["odd"], row, v["views"].get(v["odd"], "all real"))
    for j in judges:
        print("    ", j[n]["tell"], "| FIX", j[n].get("fix", ""))
        picks[j[n]["side"]] += 1
        if v["odd"] == "none":
            none.append(j[n]["sure"])
        else:
            hit += j[n]["side"] == v["odd"]
            sure.append(j[n]["sure"])
            looks.append(j[n]["looks"])
n = len(sure)
print(f"ours found {hit} of {n}, {100 * hit / n:.0f} % (chance 33 %, mark 50 % or less), sureness {sum(sure) / n:.0f}, looks {sum(looks) / n:.1f}")
print("three real ones: sureness", round(sum(none) / max(1, len(none))), "of", len(none), "| places picked", dict(picks))

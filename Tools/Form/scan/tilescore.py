import json
import sys

import statistics as st

key = json.load(open(sys.argv[1]))
raw = json.load(open(sys.argv[2]))
votes = raw.get("result", raw) if isinstance(raw, dict) else raw
stem = sys.argv[1].replace("-key.json", "")
for i, v in enumerate(votes):
    json.dump(v, open(f"{stem}-judge{i + 1}.json", "w"), indent=1)
n = len(votes)
versus = [k for k in sorted(key) if key[k].get("versus")]
pairs = [k for k in sorted(key) if key[k]["made"] != "none" and k not in versus]
control = [k for k in sorted(key) if key[k]["made"] == "none"]
hits = {k: sum(v[k]["side"] == key[k]["made"] for v in votes) for k in pairs}
sure = lambda ks, f=lambda v, k: True: [v[k]["sure"] for v in votes for k in ks if f(v, k)] or [0]
print(f"found {sum(hits.values())} of {n * len(pairs)}; pairs most judges found {sum(h * 2 > n for h in hits.values())} of {len(pairs)}")
print(f"sureness, middle: ours found {st.median(sure(pairs, lambda v, k: v[k]['side'] == key[k]['made'])):.0f}, ours missed {st.median(sure(pairs, lambda v, k: v[k]['side'] != key[k]['made'])):.0f}, two real ones {st.median(sure(control)):.0f}")
for name, ks in (("mine", [k for k in pairs if not key[k]["ours"].endswith("-0")]), ("the lead's", [k for k in pairs if key[k]["ours"].endswith("-0")])):
    if ks:
        print(f"{name}: found {sum(hits[k] for k in ks)} of {n * len(ks)}, sureness {st.median(sure(ks)):.0f}")
if versus:
    print(f"against the other tiles: ours taken for the more real one {sum(v[k]['side'] != key[k]['made'] for v in votes for k in versus)} of {n * len(versus)}")
for k in sorted(key):
    print(k, f"versus {sum(v[k]['side'] != key[k]['made'] for v in votes)} of {n}" if k in versus else "control" if k in control else f"{hits[k]} of {n}", key[k]["ours"], key[k]["real"], "sure", [v[k]["sure"] for v in votes], "looks", [v[k]["looks"] for v in votes])
    for v in votes:
        print("     ", v[k]["side"], v[k]["tell"][:230])

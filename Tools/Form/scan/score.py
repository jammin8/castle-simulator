import json
import os
import statistics as st
import sys

PLAN = ["wall", "foot", "top", "cliff", "ground"]


def vote(j, k):
    v = j[k]
    return v if isinstance(v, dict) else dict(side=v, sure=None, looks=None)


def middle(v):
    v = [q for q in v if q is not None]
    return round(st.median(v)) if v else None


def score(key, files):
    a = json.load(open(key))
    judges = [json.load(open(f)) for f in files]
    n = len(judges)
    test = [k for k in sorted(a) if a[k]["made"] != "none"]
    control = [k for k in sorted(a) if a[k]["made"] == "none"]
    hit = {k: sum(vote(j, k)["side"] == a[k]["made"] for j in judges) for k in test}
    pick = lambda ks, what, side=None: middle([vote(j, k)[what] for j in judges for k in ks if side is None or (vote(j, k)["side"] == a[k]["made"]) == side])
    r = dict(found=sum(hit.values()), of=n * len(test), sure=pick(test, "sure"), sure_right=pick(test, "sure", True), sure_wrong=pick(test, "sure", False), sure_control=pick(control, "sure"), looks=pick(test, "looks"), looks_control=pick(control, "looks"), kinds={})
    for kind in PLAN:
        ks = [k for k in test if a[k]["kind"] == kind]
        if ks:
            r["kinds"][kind] = dict(found=sum(hit[k] for k in ks), of=n * len(ks), sure=pick(ks, "sure"), looks=pick(ks, "looks"))
    json.dump(r, open(key.replace("-key.json", "-sum.json"), "w"), indent=1)
    print(f"ours found {r['found']} of {r['of']}, {100 * r['found'] / r['of']:.0f} % (pass: 60 % or less, twice running)")
    print(f"sureness (0 to 100, middle): ours {r['sure']}, when right {r['sure_right']}, when wrong {r['sure_wrong']}, two real ones {r['sure_control']}; looks {r['looks']}, two real ones {r['looks_control']}")
    for kind, q in r["kinds"].items():
        print(f"  {kind:7s} {q['found']} of {q['of']}, sure {q['sure']}, looks {q['looks']}")
    for k in sorted(a):
        print(k, "two real ones" if k in control else f"{hit[k]} of {n}", a[k]["kind"], "sure", [vote(j, k)["sure"] for j in judges], "| ours", a[k]["ours"], "| real", a[k]["real"])
    stem = os.path.basename(key)[1:].split("-")[0]
    old = f"{os.path.dirname(key)}/r{int(stem) - 1}-sum.json" if stem.isdigit() else ""
    if os.path.exists(old):
        o = json.load(open(old))
        show = lambda q: f"{q['found']} of {q['of']} (sure {q['sure']}, looks {q['looks']})"
        print("against the round before: found " + show(o) + " then, " + show(r) + " now; " + "; ".join(f"{k} {show(o['kinds'][k])} to {show(v)}" for k, v in r["kinds"].items() if k in o["kinds"]))


score(sys.argv[1], sys.argv[2:])

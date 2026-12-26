import glob
import json
import os
import sys

import numpy as np

OUT = {"burg-dill": [9, 11, 12, 14, 15], "beilstein": [0, 1, 2, 3, 4, 5], "perlenberg": [0], "hohenecken": [6, 8, 16, 20, 22, 27, 28, 29], "aragon": [3, 9, 10, 15, 18], "alhama": [18, 19]}
LOW = {"perlenberg"}
KEPT = {"aragon", "alhama"}
UP = {"aragon": (0.0156, 0.0384), "alhama": (0.0103, 0.0475), "pusty-gate": (0.005, -0.016)}


def load(p):
    d = json.load(open(p))
    d["name"] = os.path.basename(p)[:-5]
    drop = set(OUT.get(d["name"], []))
    x, z = UP.get(d["name"], (0, 0))
    for w in d["walls"]:
        t = np.radians(w["bearing"])
        w["batter"] = round(w["batter"] + float(np.degrees(np.sin(t) * x - np.cos(t) * z)), 2)
    if not d["name"].startswith("ours"):
        drop |= {i for i, w in enumerate(d["walls"]) if w["swell_rms_mm"] < 1.5}
    d["faces"] = [w for i, w in enumerate(d["walls"]) if i not in drop]
    for k in ("feet", "tops"):
        d[k] = [q for q in d[k] if q["face"] not in drop]
    d["corners"] = [q for q in d["corners"] if not drop & set(q["faces"])]
    return d


def bends(rows, key, L, which):
    q = [(r[key].get(L) or [None] * 3) for r in rows]
    q = [v for v in q if v[0] is not None]
    if not q:
        return []
    return [v[which] for v in q]


def faces(d, f):
    v = [f(w) for w in d["faces"]]
    return [q for q in v if q is not None]


def both(d, L, which):
    r = []
    for w in d["faces"]:
        v = [w[k][L][which] for k in ("bend_along", "bend_up") if L in w[k]]
        if v:
            r.append(float(np.mean(v)))
    return r


def ground(d, name, L, which):
    v = d.get("ground", {}).get(name, {}).get(L)
    return [v[which]] if v else []


def foot(d, key):
    return [x for f in d["feet"] for x, wide in zip(f[key], f["window"]) if wide >= 5]


def fine(d, least):
    return d.get("edge", 0) <= least


def plain(d):
    return [t for t in d["tops"] if not t.get("merlons")]


def crowned(d):
    return [t for t in d["tops"] if t.get("merlons") and (d["name"] in KEPT or d["name"].startswith("ours") or "world" in d["mesh"])]


ROWS = [
    ("Ground within 40 m of a wall, nearly level (under 15 degrees)", [
        (f"bend at {t}, {n}", "mm", lambda d, L=L, k=k: ground(d, "level", L, k)) for L, t in (("0.05", "5 cm"), ("0.1", "10 cm"), ("0.2", "20 cm"), ("0.5", "50 cm"), ("1.0", "1 m"), ("2.0", "2 m")) for k, n in ((0, "typical"), (1, "roughest tenth"))]),
    ("Ground within 40 m of a wall, sloping 15 to 35 degrees", [
        (f"bend at {t}, {n}", "mm", lambda d, L=L, k=k: ground(d, "slope", L, k)) for L, t in (("0.05", "5 cm"), ("0.2", "20 cm"), ("0.5", "50 cm"), ("2.0", "2 m")) for k, n in ((0, "typical"), (1, "roughest tenth"))]),
    ("Ground within 40 m of a wall, 35 to 60 degrees (rock)", [
        (f"bend at {t}, {n}", "mm", lambda d, L=L, k=k: ground(d, "steep", L, k)) for L, t in (("0.05", "5 cm"), ("0.2", "20 cm"), ("0.5", "50 cm"), ("2.0", "2 m")) for k, n in ((0, "typical"), (1, "roughest tenth"))]),
    ("Wall foot line (where the wall meets the ground), slope taken out", [
        ("highest to lowest point in 10 m", "mm", lambda d: foot(d, "range_mm")),
        ("average distance from a straight line", "mm", lambda d: foot(d, "rms_mm")),
        ("steps over 25 cm, per 10 m", "", lambda d: [f["jumps_per_10m"] for f in d["feet"]]),
        ("bend at 50 cm, typical", "mm", lambda d: bends(d["feet"], "bend", "0.5", 0)),
        ("bend at 1 m, roughest tenth", "mm", lambda d: bends(d["feet"], "bend", "1", 1))]),
    ("Wall face: slow swelling", [
        ("batter", "degrees", lambda d: [] if d["name"] in LOW else faces(d, lambda w: w["batter"])),
        ("average distance from a flat plane", "mm", lambda d: [] if d["name"] in LOW else faces(d, lambda w: w["plane_rms_mm"])),
        ("off its own plane inside 2 m squares", "mm", lambda d: faces(d, lambda w: (w.get("patch_two") or [None])[0] if fine(d, 0.2) else None)),
        ("off its own plane inside half-metre squares", "mm", lambda d: faces(d, lambda w: (w.get("patch_half") or [None])[0] if fine(d, 0.1) else None)),
        ("swell, highest to lowest over the face", "mm", lambda d: [] if d["name"] in LOW else faces(d, lambda w: w["swell_range_mm"])),
        ("bend at 5 m, typical", "mm", lambda d: both(d, "5.0", 0)),
        ("bend at 2 m, typical", "mm", lambda d: both(d, "2.0", 0)),
        ("bend at 1 m, typical", "mm", lambda d: both(d, "1.0", 0))]),
    ("Wall face: stones, joints and pits", [
        ("bend at 5 cm, typical", "mm", lambda d: both(d, "0.05", 0)),
        ("bend at 5 cm, roughest tenth", "mm", lambda d: both(d, "0.05", 1)),
        ("bend at 10 cm, typical", "mm", lambda d: both(d, "0.1", 0)),
        ("bend at 20 cm, typical", "mm", lambda d: both(d, "0.2", 0)),
        ("bend at 20 cm, roughest tenth", "mm", lambda d: both(d, "0.2", 1)),
        ("bend at 50 cm, typical", "mm", lambda d: both(d, "0.5", 0)),
        ("depth of the deepest twentieth", "mm", lambda d: faces(d, lambda w: w["pit_p95_mm"])),
        ("share of the face more than 2 cm deep", "%", lambda d: faces(d, lambda w: w["pit20_share"] * 100)),
        ("share of the face more than 5 cm deep", "%", lambda d: faces(d, lambda w: w["pit50_share"] * 100))]),
    ("Corners, seen as a line going up", [
        ("average distance from a straight line", "mm", lambda d: [c["rms_mm"] for c in d["corners"] if c["rms_mm"] < 150]),
        ("bend at 20 cm, typical", "mm", lambda d: bends(d["corners"], "bend", "0.2", 0)),
        ("bend at 20 cm, roughest tenth", "mm", lambda d: bends(d["corners"], "bend", "0.2", 1)),
        ("bend at 1 m, typical", "mm", lambda d: bends(d["corners"], "bend", "1", 0)),
        ("how far the corner is worn back from sharp", "mm", lambda d: [c["blunt_mm"] for c in d["corners"] if -60 < c["blunt_mm"] < 300])]),
    ("Wall tops, along the wall", [
        ("unevenness inside one level stretch", "mm", lambda d: [t["ragged_rms_mm"] for t in d["tops"] if t.get("ragged_rms_mm") is not None]),
        ("bend at 20 cm, typical (tops without merlons)", "mm", lambda d: bends(plain(d), "bend", "0.2", 0)),
        ("bend at 1 m, typical (tops without merlons)", "mm", lambda d: bends(plain(d), "bend", "1", 0)),
        ("merlon width", "m", lambda d: [t["merlons"]["wide"][1] for t in crowned(d)]),
        ("gap between merlons", "m", lambda d: [t["merlons"]["gap"][1] for t in crowned(d)]),
        ("merlon height", "m", lambda d: [t["merlons"]["tall"] for t in crowned(d)]),
        ("spread of merlon widths (share of the average)", "", lambda d: [t["merlons"]["width_spread"] for t in crowned(d)]),
        ("spread of gap widths (share of the average)", "", lambda d: [t["merlons"]["gap_spread"] for t in crowned(d)]),
        ("merlon tops off the common line", "mm", lambda d: [t["merlons"]["height_spread_mm"] for t in crowned(d)])]),
]


def form(v, unit):
    if v is None:
        return ""
    a = abs(v)
    return f"{v:.0f}" if a >= 20 else f"{v:.1f}" if a >= 1 or unit == "mm" else f"{v:.2f}"


def value(d, f):
    v = f(d)
    return float(np.median(v)) if len(v) else None


def limits(real):
    r = []
    for title, rows in ROWS:
        for name, unit, f in rows:
            site = {d["name"]: f(d) for d in real}
            site = {k: v for k, v in site.items() if len(v)}
            if not site:
                continue
            pool = [x for v in site.values() for x in v]
            mid = [float(np.median(v)) for v in site.values()]
            lo, hi = (np.percentile(pool, 10), np.percentile(pool, 90)) if len(pool) >= 8 else (min(pool), max(pool))
            kept = [x for k, v in site.items() if k in KEPT for x in v]
            r.append(dict(kept=[round(float(v), 3) for v in np.percentile(kept, [10, 50, 90])] if kept else None, block=title, name=name, unit=unit, low=round(float(min(lo, min(mid))), 3), high=round(float(max(hi, max(mid))), 3), middle=round(float(np.median(mid)), 3), samples=len(pool), sites={k: [round(float(np.median(v)), 3), len(v)] for k, v in site.items()}))
    return r


def aim(q):
    if q["name"].startswith(("merlon", "gap between", "batter")):
        return "free"
    a = q["kept"][1] if q.get("kept") and "Ground" not in q["block"] else q["low"] + (q["middle"] - q["low"]) * 0.3
    b = q["middle"]
    if b < a * 1.25:
        a, b = a * 0.8, a * 1.25
    a, b = max(min(a, b), q["low"]), max(a, b)
    return f"{form(a, q['unit'])} to {form(b, q['unit'])}"


def judge(lim, d, only=None):
    if only:
        d = dict(d, faces=[w for w in d["faces"] if w.get("part") == only], corners=[c for c in d["corners"] if any(d["walls"][i].get("part") == only for i in c["faces"])], feet=[q for q in d["feet"] if d["walls"][q["face"]].get("part") == only], tops=[q for q in d["tops"] if d["walls"][q["face"]].get("part") == only], ground={})
    find = {(t, n): f for t, rows in ROWS for n, u, f in rows}
    r = []
    for q in lim:
        v = value(d, find[(q["block"], q["name"])])
        r.append((q, v, "" if v is None or q["name"].startswith(("merlon", "gap between")) else "low" if v < q["low"] else "high" if v > q["high"] else "ok"))
    return r


def write(lim, sets):
    text, block = [], None
    for i, q in enumerate(lim):
        if q["block"] != block:
            block = q["block"]
            text += ["", "### " + block, "", "| Measure | Real, low to high | Real middle | Kept-up castle, aim for | Sites |" + "".join(f" {n} |" for n, _ in sets), "|---|---|---|---|---|" + "---|" * len(sets)]
        u = " " + q["unit"] if q["unit"] else ""
        text.append(f"| {q['name']} | {form(q['low'], q['unit'])} to {form(q['high'], q['unit'])}{u} | {form(q['middle'], q['unit'])} | {aim(q)} | {len(q['sites'])} |" + "".join(f" {form(s[i][1], q['unit'])}{' **' + s[i][2] + '**' if s[i][2] in ('low', 'high') else ''} |" for _, s in sets))
    return "\n".join(text)


if __name__ == "__main__":
    if sys.argv[1] == "limits":
        real = [load(p) for p in sorted(glob.glob(sys.argv[2] + "/*.json")) if not os.path.basename(p).startswith("ours")]
        json.dump(limits(real), open(sys.argv[3], "w"), indent=1)
    else:
        lim = json.load(open(sys.argv[2]))
        d = load(sys.argv[3])
        parts = sorted({w.get("part") for w in d["faces"] if w.get("part")}, key=lambda k: -sum(w.get("part") == k for w in d["faces"]))
        sets = [("all of it", judge(lim, d))] + ([(f"{k} ({sum(w.get('part') == k for w in d['faces'])} faces)", judge(lim, d, k)) for k in parts[:6]] if len(parts) > 1 else [])
        print(write(lim, sets))

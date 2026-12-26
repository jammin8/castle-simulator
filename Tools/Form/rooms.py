import json, sys
import numpy as np

HAVE = dict(door="door", arch="door", stair="stair", ladder="stair", hatch="stair", window="light", slit="light", opening="light", hearth="hearth", flue="chimney", vent="chimney", latrine="latrine")

def main():
    path, out = sys.argv[1:3]; rooms, rest = [], []
    for l in open(path + ".places"):
        q = l.split()
        try: v = [float(k) for k in q[2:-1]]
        except ValueError: continue
        if q[0] == "room" and len(v) >= 7: rooms.append((q[1], np.array(v[:3]), v[3:5], v[5], v[6], q[-1]))
        elif q[0] in HAVE and len(v) >= 3: rest.append((HAVE[q[0]], q[1], np.array(v[:3]), v[5] if len(v) > 5 else 0))
    rows = []
    for n, at, d, w, l, own in rooms:
        a = np.hypot(*d); u = np.array(d) / a if a > .1 else np.array([0., 1.]); s = np.array([-u[1], u[0]]); r = dict(room=n, owner=own, at=[round(float(k), 2) for k in at], size=[w, l])
        for g, m, p, wide in rest:
            e = (p - at)[[0, 2]]; reach = 2.6 if g == "light" else 1.2; h = p[1] - at[1]
            box = min(max(abs(e @ s) - w / 2, abs(e @ u) - l / 2), max(abs(e @ s) - l / 2, abs(e @ u) - w / 2)) if a <= .1 else max(abs(e @ s) - w / 2, abs(e @ u) - l / 2)
            if box < reach and (-1.2 if g == "stair" else -.6) < h < (18 if g == "chimney" else 1.2 if g == "hearth" else 3.6): r.setdefault(g, []).append(m)
        r["lacks"] = [k for k, ok in (("way in", r.get("door") or r.get("stair")), ("light", r.get("light")), ("chimney", not r.get("hearth") or r.get("chimney"))) if not ok]
        rows.append(r)
    json.dump(rows, open(out, "w"), indent=0)
    for o in sorted({r["owner"] for r in rows}):
        g = [r for r in rows if r["owner"] == o]; print(o, len(g), "rooms;", {k: sum(k in r["lacks"] for r in g) for k in ("way in", "light", "chimney")})
        for r in g:
            if r["lacks"]: print("  ", r["room"], r["at"], ", ".join(r["lacks"]))

if __name__ == "__main__": main()

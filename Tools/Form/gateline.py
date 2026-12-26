import json, sys
def main():
    plan, places = sys.argv[1:3]; p = json.load(open(plan)); rows = [r.split() for r in open(places) if r.startswith("gate ")]; have = {r[1].replace("_", " "): list(map(float, r[2:9])) + [r[9]] for r in rows}; p["gates_built"] = {n: dict(at=[v[0], v[2]], sill=v[1], facing=[v[3], v[4]], width=v[5], height=v[6], owner=v[7]) for n, v in have.items()}; lost = []
    for g in (p["gates"].values() if isinstance(p["gates"], dict) else p["gates"]):
        v = have.get(g["name"])
        if not v:
            far, n = min((((q[0] - g["at"][0]) ** 2 + (q[2] - g["at"][1]) ** 2) ** 0.5, n) for n, q in have.items())
            if far < 2.5: v = have[n]; g["built_as"] = n; print(f"{g['name']} is built as {n}, {far:.2f} m from the plan's point")
        if not v: lost.append(g["name"]); continue
        new = dict(sill=v[1], width=v[5], height=v[6]); old = {k: g.get(k) for k in new}
        if any(abs((old[k] or 0) - new[k]) > 0.01 for k in new): print(f"{g['name']}: {old} -> {new}")
        g.update(new)
    if lost: raise SystemExit(f"STOP: gates of the plan without a place in the world: {lost}")
    json.dump(p, open(plan, "w")); print(f"gates in line: {len(have)} built, {len(p['gates'])} of the plan")
main()

import json, sys
m = json.load(open(sys.argv[1])); g = {"heather": (0.75, 0.35, 0.55, 2)}
g.update({"blackthorn": (0.12, 0.8, 0.35, 6), "hazel": (0.5, 0.6, 0.25, 5), "juniper": (0.3, 0.6, 0.75, 4), "dwarfpine": (0.2, 0.7, 0.6, 8), "willow": (0.45, 0.5, 0.15, 5), "bilberry": (0.85, 0.3, 0.3, 1.5), "bracken": (0.75, 0.7, 0.5, 1), "bramble": (0.25, 0.6, 0.35, 3), "grass": (0.85, 0.4, 0.4, 0.7), "youngfir": (0.55, 0.5, 0.5, 4), "youngbirch": (0.75, 0.4, 0.25, 4), "regrowth": (0.6, 0.5, 0.25, 4), "holly": (0.35, 0.7, 0.3, 6), "yew": (0.35, 0.5, 0.35, 8), "gorse": (0.12, 0.75, 0.85, 3), "ivystem": (0.6, 0.4, 0.2, 5), "hornbeam": (0.45, 0.8, 0.4, 5), "youngoak": (0.65, 0.75, 0.4, 4), "brackenheap": (0.6, 0.85, 0.55, 1.5), "sedge": (0.6, 0.5, 0.15, 1), "youngrowan": (0.7, 0.4, 0.2, 4)})
at = [5, 15, 30, 75, 150]; out = {"measured": ["top", "radius", "thick", "thick_far", "radius_far", "triangles", "trees"], "estimated": ["speed_share", "noise", "catches", "burn_minutes"], "layers_m": [[0, 0.6], [0.6, 1.25], [1.25, "top"]], "sizes": ["small", "middle", "large"], "rule": "share seen after s metres in a layer = exp(-thick * s); thick per metre, mean over the layer up to the plant's own top, inside radius", "tree_rule": "thick is spread over the whole crown disc of radius spread: [0-0.6, 0.6-1.25, 1.25-low (under), low-top (crown)]", "plants": {}, "trees": {}}
for r in m["brush"]:
    p = out["plants"].setdefault(r["kind"], {"height": [], "top": [], "radius": [], "thick": [], "thick_far": {str(d): [] for d in at[1:]}, "radius_far": {str(d): [] for d in at[1:]}, "triangles": {str(d): [] for d in at}})
    for k in ("height", "top", "radius"): p[k].append(r[k])
    p["thick"].append(r["thick"][0])
    for i, d in enumerate(at):
        p["triangles"][str(d)].append(r["triangles"][i])
        if i: p["thick_far"][str(d)].append(r["thick"][i]); p["radius_far"][str(d)].append(r["far_radius"][i])
for k, p in out["plants"].items(): p.update(zip(("speed_share", "noise", "catches", "burn_minutes"), g[k]))
for r in m["trees"]: out["trees"][r.pop("kind")] = {**{k: r[k] for k in ("height", "low", "spread")}, "thick": r["thick"][1], "thick_far": {str(d): r["thick"][i] for i, d in enumerate(at) if i > 1}}
json.dump(out, open(sys.argv[2], "w"), indent=1)
print("kind         middle size: thick by layer        area (thick*radius) at 15/30/75/150 m against 5 m, all layers")
for r in m["brush"][1::3]:
    f = lambda i: sum(t * w * w * h for t, w, h in zip(r["thick"][i], r["far_radius"][i], (min(.6, r["top"]), max(0, min(.65, r["top"] - .6)), max(0, r["top"] - 1.25))))
    print(f"{r['kind']:12s} {r['height']:.2f} m  " + " ".join(f"{t:5.2f}" for t in r["thick"][0]) + "   r " + " ".join(f"{t:.2f}" for t in r["radius"]) + "    " + " ".join(f"{f(i) / max(1e-6, f(0)):.2f}" for i in range(1, 5)))
for k, r in out["trees"].items(): print(f"{k:12s} low {r['low']}  " + " ".join(f"{t:.3f}" for t in r["thick"]) + "   at 150 " + " ".join(f"{t:.3f}" for t in r["thick_far"]["150"]))

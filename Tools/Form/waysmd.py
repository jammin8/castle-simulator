import json, sys
form = sys.argv[1]; name = sys.argv[2]
d = json.load(open(form + "/ways.json")); w = json.load(open(f"{form}/walk/{name}.json"))
got = {r["id"]: r for r in w["ways"]}; ways = {y["id"]: y for y in d["ways"]}
KIND = {"cliff": "rock wall", "slab": "bare rock", "broken": "broken rock", "coarseScree": "coarse scree", "fineScree": "fine scree", "shallow": "shallow water", "deep": "deep water"}

def t(v):
    if v is None or v < 0: return "no"
    return f"{int(v // 60)}:{int(v % 60):02d}"

def num(v, unit=""): return "?" if v is None else f"{v:.0f}{unit}"

def surface(r, y):
    if r.get("surface"): return ", ".join(f"{KIND.get(k, k)} {v:.0f}%" for k, v in sorted(r["surface"].items(), key=lambda q: -q[1]) if v >= 5)
    seen = []
    for p in y["points"]:
        s = KIND.get(p[3], p[3])
        if s and s not in seen: seen.append(s)
    return ", ".join(seen)

def link(q):
    names = {y["id"]: y["name"] for y in d["ways"]}
    return names.get(q, ZONE.get(q, str(q).replace("-", " ")))

ZONE = dict(enumerate(["Camp road", "West field", "Middle field", "East field", "Mill meadow", "Sheep track field", "West shoulder", "High pasture", "Stream gully", "Upper stream", "Pass road", "West ward", "Middle ward", "East ward", "West terrace", "East terrace", "North ward", "Keep court", "Terrace front", "West ridge", "Scree saddle", "East crags"]))
o = []
say = o.append
say("# Ways through the land\n")
say(f"Made by `Tools/Form/waysmd.py` from `ways.json` (what the land should give) and `walk/{name}.json` (what the shaped ground gives now). Do not edit by hand.\n")
say("Times are minutes:seconds on foot. **Company** is men in mail walking in ranks, by day and by starlight. **One** is a light, fit person by day. **Storm** is a company at night after hours of rain. *no* means the shaped ground does not let them through yet.\n")
say("**Seen at night** is the share of the way that guards on walls and towers can see: a company with torches from up to 110 m, a company marching dark from 35 m plus the guard's height above it (at most 68 m), one careful person from up to 45 m. By day almost every open slope is seen from some tower.\n")
say("## All ways\n")
say("| Way | Kind | Length | Climb | Steepest | Width | Company day | night | Storm | One | Seen at night: torches | dark | one |")
say("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for y in d["ways"]:
    r = got.get(y["id"], {})
    steep = "" if r.get("steepest") is None else f"{abs(r['steepest']):.0f}%"
    say(f"| {y['name']} | {y['kind']} | {num(r.get('length'), ' m')} | {num(r.get('climb'), ' m')} | {steep} | {y['width']:g} m | {t(r.get('man'))} | {t(r.get('night'))} | {t(r.get('storm'))} | {t(r.get('scout')) if r.get('scout', -1) > 0 else (t(r.get('climber')) + ' climbing' if r.get('climber', -1) > 0 else 'no')} | {num(r.get('seen_night'), '%') if 'seen_night' in r else ''} | {num(r.get('seen_dark'), '%') if 'seen_dark' in r else ''} | {num(r.get('seen_alone'), '%') if 'seen_alone' in r else ''} |")
say("\n## Ways to each place that matters\n")
say("Time for a company in mail by day from the camp road at (0,156), or from the pass, by the best line that uses this way. In sight and narrowest count the whole trip.\n")
for g in w["targets"]:
    rows = [q for q in g["rows"] if q["way"] in ways][:7]
    if not rows: continue
    say(f"- **{g['to']}, from the {g['from']}** (straight there {t(g['direct'])}): " + "; ".join(f"{ways[q['way']]['name']} {t(q['seconds'])}, in sight {t(q['lit'])} with torches or {t(q['dim'])} dark, narrowest {q['tight']:.1f} m" for q in rows))
say("\n## Planned ways in\n")
for g in d["targets"]: say(f"- **{g['name']}**: " + ", ".join(ways[i]["name"] for i in g["ways"]))
say("\n## Loops\n")
for g in d["loops"]:
    legs = [got.get(i, {}) for i in g["ways"]]; one = sum(max(0, r.get("scout", -1) if r.get("scout", -1) > 0 else r.get("climber", 0)) for r in legs); m = sum(r.get("length") or 0 for r in legs)
    say(f"- **{g['name']}**, {m:.0f} m, one person {t(one)}: " + ", ".join(ways[i]["name"] for i in g["ways"]))
say("\n## Lookouts\n")
for q in d["lookouts"]: say(f"- **{q['name']}** ({q['x']}, {q['z']}), {q['y']} m: {q['sees']}")
say("\n## Hiding places\n")
for q in d["hides"]: say(f"- **{q['name']}** ({q['x']}, {q['z']}), {q['area']} m2, holds a {q['holds']}, hidden from {', '.join(q['hidden_from'])}")
say("\n## Places where few stop many\n")
for q in d["chokes"]: say(f"- **{q['name']}** ({q['x']}, {q['z']}), {q['width']} m wide, held by {q['holders']}, on {ways.get(q['on'], {}).get('name', q['on'])}")
say("\n## Crossings\n")
for q in d["crossings"]: say(f"- **{q['name']}** ({q['x']}, {q['z']}), {q['width']} m, {q['users']}. {q['changes']}")
say("\n## Who fits where\n")
for k, q in d["bodies"].items(): say(f"- **{k}**: {q['width']:g} m wide, {q['height']:g} m high" + (f". {q['note']}" if q.get("note") else ""))
say("\n## Doors\n")
say("| Door | At | Clear | Barred from | Held by | Lets through |")
say("|---|---|---|---|---|---|")
for q in d["doors"]: say(f"| {q['name']} | ({q['at'][0]:.0f}, {q['at'][2]:.0f}), {q['at'][1]:.0f} m up | {q['width']:g} x {q['height']:g} m | {q['bar']} | {q['holders']} | {', '.join(q['bodies'])}. {q.get('note', '')} |")
say("\n## Where feet can leave the inner square\n")
for q in w.get("edges", []): say(f"- {q[0].upper() + q[1:]}")
say("\n## Each way\n")
for y in d["ways"]:
    r = got.get(y["id"], {}); p = r.get("profile")
    say(f"### {y['name']}\n")
    say(f"{y['cause']} Joins {', '.join(link(q) for q in y['links'])}.\n")
    say(f"- Ground: {surface(r, y)}." + (f" Heights along it: {', '.join(f'{v:.0f}' for v in p)} m." if p else "") + (f" Steepest {abs(r['steepest']):.0f}% at ({r['steepest_at'][0]:.0f}, {r['steepest_at'][1]:.0f})." if r.get("steepest") is not None else "") + (f" Narrowest {r['narrow']:.0f} m at ({r['narrow_at'][0]:.0f}, {r['narrow_at'][1]:.0f})." if r.get("narrow_at") else ""))
    can = [k for k in ("horse", "troll", "cart", "engine") if (r.get(k) or -1) > 0]
    say(f"- Meant for: {', '.join(y['users'])}." + (f" The ground now lets through: people{''.join(', ' + k for k in can)}." if "horse" in r else "") + f" Company back the other way {t(r.get('man_back'))}." + (f" Tires a man {r['tired']:.0f}% of the way to spent; slips per man {r['slips']:g} dry, {r['slips_storm']:g} in a storm." if "tired" in r else ""))
    say(f"- Sight and sound: cover {y['cover']}; hidden from {', '.join(y['hidden_from']) or 'nobody'}." + (f" Sees it most: {', '.join(r['seen_by'])}% of the way." if r.get("seen_by") else "") + (f" Twenty men heard to {r['heard20']:.0f} m on a calm night." if r.get("heard20") else "") + f" Noise: {y['noise']}.")
    if any(y.get("clear") or []):
        c = [q for q in y["clear"] if q]; at = min((i for i, q in enumerate(y["clear"]) if q), key=lambda i: y["clear"][i][0]); low = min((i for i, q in enumerate(y["clear"]) if q), key=lambda i: y["clear"][i][1])
        say(f"- Clear way as cut: narrowest {y['clear'][at][0]:g} m at ({y['points'][at][0]:.0f}, {y['points'][at][1]:.0f})" + (f", lowest {y['clear'][low][1]:g} m at ({y['points'][low][0]:.0f}, {y['points'][low][1]:.0f})" if y["clear"][low][1] < 3 else ", open to the sky or higher than 3 m") + ".")
    if "through" in y: say(f"- Door: {next(q['name'] for q in d['doors'] if q['id'] == y['through'])}.")
    say(f"- Opens: {y['opens']}. Closes: {y['closes']}." + (f" Twenty people clear the block in {y['clearing']} minutes if nobody shoots at them." if "clearing" in y else ""))
    say(f"- Attacker: {y['attack']} Defender: {y['defend']} Answer: {y['answer']}")
    if y.get("places"): say(f"- On the way: {', '.join(y['places'])}.")
    if r.get("man", -1) < 0 and r.get("man_stuck"): say(f"- **Not walkable yet**: a man in mail stops at ({r['man_stuck'][0]:.0f}, {r['man_stuck'][1]:.0f}).")
    say("")
open(form + "/ways.md", "w").write("\n".join(o).replace("..", ".") + "\n")
print(len(o), "lines")

import json, math, sys, collections

windows, panes, rooms_, out = sys.argv[1:5]
W = json.load(open(windows))["windows"]
P = {p["id"]: p for p in json.load(open(panes))["panes"]}
at = {}
for r in json.load(open(rooms_)):
    for k in ("name", "id", "room"):
        if k in r:
            at[r[k]] = (r.get("at"), max(r.get("size") or [6]))
by, total, count = collections.defaultdict(list), collections.Counter(), collections.Counter()
for w in W:
    p, room, rows = P.get(w["id"]), w.get("room"), []
    def say(rank, kind, fault, cure):
        rows.append((rank, fault, cure))
        count[kind] += 1
    if not p:
        say(0, "no hole", "no clean hole to measure", "cut one straight hole with even edges")
    if not w.get("through", True):
        say(0, "not through", "not open right through", "cut it through to the room")
    elif p and min(p["free_in"], p["free_out"]) < 1.2:
        side = "inside" if p["free_in"] < p["free_out"] else "outside"
        say(0, "blocked", f"only {min(p['free_in'], p['free_out']):.2f} m free {side}", "clear it or move the window")
    if p and p.get("seated") is False:
        say(1, "no seat", "no glass seat in the stone", "cut a seat, send its row in the seat list")
    if p:
        off = [f"{n} {w[k]:.2f} listed, {p[k]:.2f} cut" for k, n in (("width", "width"), ("height", "height")) if abs(p[k] / w[k] - 1) > 0.15]
        if off:
            say(2, "size", "; ".join(off) + " m", "make list and hole agree")
    if not room:
        say(3, "no room", "no named room behind", "name the room")
    elif room not in at:
        say(3, "room unknown", f"`{room}` is not in rooms.json", "add the room or correct the name")
    elif at[room][0] and math.dist((w["at"][0], w["at"][2]), (at[room][0][0], at[room][0][2])) > at[room][1] / 2 * 1.5 + 5:
        say(3, "wrong room", f"`{room}` is {math.dist((w['at'][0], w['at'][2]), (at[room][0][0], at[room][0][2])):.0f} m away", "name the room that is really behind")
    total[w["owner"]] += 1
    if rows:
        by[w["owner"]].append((min(rows)[0], w["id"], w["at"], rows))
first = [k for k in ("keep", "wards", "gates", "towers", "farm") if k in total]
o = ["# Window faults, one table per builder (from Castle life)", "", f"Measured on the mesh: `{windows}` against `{panes}`. Places are x, y, z in metres. The worst come first. Until a window is mended it stays without glass or with glass in the measured hole.", ""]
for k in first + sorted(set(total) - set(first)):
    o += [f"## {k.capitalize()}: {len(by[k])} of {total[k]} windows", ""]
    if by[k]:
        o += ["| Window | Place | Fault | Cure |", "|---|---|---|---|"]
        o += [f"| `{i}` | {', '.join(f'{v:.1f}' for v in a)} | {'; '.join(r[1] for r in rows)} | {'; '.join(r[2] for r in rows)} |" for _, i, a, rows in sorted(by[k], key=lambda q: (q[0], q[1]))]
    o += [""]
open(out, "w").write("\n".join(o))
print(len(W), "openings,", len(P), "panes", dict(count), {k: f"{len(by[k])} of {total[k]}" for k in total})

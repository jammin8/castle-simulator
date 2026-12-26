import math
import numpy as np
from scipy.optimize import linprog
from kit import seeded
from yard import matrix


def trace(y, q):
    d = q["face"] / np.hypot(*q["face"])
    at = q["at"].copy()
    out = []
    for e in (-1, 1):
        x, h, z = at
        for k in range(1 if e > 0 else 0, 140):
            px, pz = at[0] + d[0] * e * k * 0.5, at[2] + d[1] * e * k * 0.5
            f = y.floor(px, pz, h, up=0.45, down=0.5)
            if f is None or abs(f - h) > 0.3:
                break
            h = f
            out.append((e * k * 0.5, px, f, pz))
    out.sort()
    return d, out


POSTS = (
    ("stones and arrows", (("stones", 2, 3), ("arrows", 2, 3), ("bucket", 1, 1))),
    ("arrows behind a shield", (("pavise", 1, 2), ("arrows", 3, 4), ("bucket", 0, 1))),
    ("stones", (("stones", 3, 4), ("basket", 1, 2), ("bucket", 0, 1))),
    ("spears and stones", (("spears", 1, 1), ("stones", 1, 2), ("arrows", 1, 2), ("bucket", 1, 1))),
    ("water and arrows", (("barrel", 1, 1), ("bucket", 1, 2), ("arrows", 2, 3), ("stones", 1, 1))),
)
SPACING = {0: 10.5, 3: 11.0, 5: 12.0, 2: 14.0, 1: 13.0, 4: 14.0, 6: 15.0}


def walks(y):
    count, seen, long = 0, [], {}
    for q in sorted((q for q in y.places if q["what"] == "walk" and q["name"].startswith("wall_")), key=lambda q: q["name"]):
        if not (y.region[0] - 8 < q["at"][0] < y.region[1] + 8 and y.region[2] - 8 < q["at"][2] < y.region[3] + 8) or "patched" in q["name"]:
            continue
        name = q["name"].replace("_", " ")
        ring = int(name.split()[1].split("/")[0])
        r = seeded("post", name)
        d, line = trace(y, q)
        if len(line) < 6:
            continue
        mid = np.array((0.0, -50.0) if ring < 6 else (0.0, -70.0))
        n = np.array([d[1], -d[0]])
        if ring == 6:
            n = n if n[1] > 0 else -n
        elif n @ (np.array([q["at"][0], q["at"][2]]) - mid) < 0:
            n = -n
        wide, u = q["size"][0], np.array([-n[1], n[0]])
        order = np.linspace(2, len(line) - 3, max(1, len(line) // 3)).astype(int)
        for k in order[np.argsort(np.abs(order - len(line) * r.uniform(0.3, 0.7)))]:
            _, x, h, z = line[k]
            if any(math.hypot(x - a, z - b) < SPACING.get(ring, 13.0) * r.uniform(0.9, 1.15) and abs(h - c) < 5 for a, c, b in seen) or not y.mine(x, z, h + 0.1):
                continue
            title, kit = POSTS[(len(seen) + ring * 2) % len(POSTS)]
            items = [w for w, lo, hi in kit for _ in range(int(r.integers(lo, hi + 1)))]
            if wide < 2.0:
                items = [w for w in items if w in ("arrows", "bucket", "basket")] + ["arrows"]
            if y.wall(x, h + 1.35, z, *n, 2.4) is None:
                items = [w for w in items if w not in ("spears", "pavise")]
            with y.group(f"fighting post: {title}", f"two men stand here on the {name}; between the posts the walk is kept clear", who="the guards"):
                a = np.array([x, z])
                got = y.row(a - u * 2.0, a + u * 3.4, items, normal=-n, y=h, r=r, gap=(0.04, 0.22), out=0.35)
                if len(got) < 2:
                    for p in got:
                        y.drop(p)
                    continue
                seen.append((x, h, z))
                long[ring] = long.get(ring, 0) + 1
                count += len(got)
                if wide > 2.2:
                    e = a + u * r.choice([-4.6, 5.6]) - n * (wide / 2 - 0.55)
                    got = y.put("brazier", *e, y=h, r=r, wander=0.3, tries=6)
                    if got is not None:
                        count += 1
                        count += y.put("stool", *(e + u * r.choice([-0.8, 0.8])), y=h, r=r, wander=0.3, tries=6) is not None
        if ring in (0, 1, 5, 3) and len(line) > 18 and wide > 2.5 and r.random() < 0.5:
            with y.group("roof on the wall walk", "boards over the walk where stones and arrows fall thickest", who="the carpenters"):
                for _ in range(8):
                    _, x, h, z = line[int(r.integers(4, len(line) - 4))]
                    got = y.snug("shedroof", x, z, *n, y=h, r=r, reach=2.4, heights=(0.3, 0.7), slide=1.0, tries=3)
                    if got is not None:
                        count += 1
                        break
    y.say("on the walks:", count, "| posts by wall:", dict(sorted(long.items())))


TOPS = {
    "Mill": ("arrows", "tools", "bucket", "brazier"), "Old": ("arrows", "brazier", "bucket", "tools"),
    "Ravine": ("stones", "stones", "arrows", "arrows", "bucket", "brazier"), "Cliff": ("pallet", "straw", "arrows", "bundle", "jar", "stones"), "Shoulder": ("stones", "stool"), "Rock": ("bench", "brazier", "jar", "arrows", "stones", "basket"),
    "Lip": ("stones", "rope", "bucket", "stones"), "Ditch": ("pavise", "arrows", "stool_down", "basket"), "Stream": ("barrel", "stones", "arrows", "brazier", "sack", "bench", "stones"), "Keep south-west": ("banner", "arrows", "brazier", "stones", "stool"),
}
ENGINE = ("Mill", "Old")


def tops(y):
    from inside import furnish
    towers, count, done = {}, 0, []
    for q in y.places:
        if q["part"] == "towers" and q["what"] == "room" and "_floor_" in q["name"]:
            name = q["name"].split("_floor_")[0].replace("_tower", "").replace("_turret", "").replace("_", " ")
            if name not in towers or q["at"][1] > towers[name]["at"][1]:
                towers[name] = q
        elif q["name"] == "Lip_tower_platform":
            towers["Lip"] = {**q, "at": q["at"] + (0, 9e-3, 0)}
    y.tops = set()
    for name, q in towers.items():
        x, h, z = q["at"]
        if not y.mine(x, z, h + 0.1):
            continue
        whose = q["name"].split("_floor_")[0]
        head = max([p["at"][1] + p["size"][1] for p in y.places if p["part"] == "towers" and p["what"] in ("ladder", "stair") and p["name"].startswith(whose) and "to_wall" not in p["name"]], default=h)
        if head > h + 1.4 and "_floor_" in q["name"]:
            deck = [e for e in (y.floor(x + a, z + b, head, up=0.9, down=1.0) for a in (-1.0, 0.0, 1.0) for b in (-1.0, 0.0, 1.0)) if e is not None]
            if len(deck) > 4:
                h = float(np.median(deck))
                q = {**q, "name": whose + "_top", "at": np.array([x, h, z]), "size": q["size"] + 0.0}
        over = [y.ray((x + a, h + 1.5, z + b), (x + a, h + 25, z + b)) for a in (-0.8, 0.8) for b in (-0.8, 0.8)]
        if sum(e is not None for e in over) > 1:
            continue
        y.tops.add(q["name"])
        r = seeded("top", name)
        if name in ENGINE:
            y.clear([(x + a * 2.5, z + b * 2.5) for a in (-1, 1) for b in (-1, 1)], h - 0.3, h + 2.5, "room for a bolt thrower")
        with y.group(f"on top of the {name} tower", "bolts and a winch bar at the edge, the middle left for a bolt thrower" if name in ENGINE else "as the men who stand here leave it", who="guards"):
            got = furnish(y, q, TOPS.get(name, ("stones", "arrows", "bucket", "bench")), (), r)
        count += got
        done.append(f"{name} {got}")
    for q in y.places:
        if q["name"] != "watch_platform" or q["what"] != "room" and any(p["name"] == "watch_platform" and p["what"] == "room" for p in y.places) or not y.mine(*q["at"][[0, 2, 1]]):
            continue
        y.tops.add(q["name"])
        r = seeded("top", "watch")
        with y.group("on the watch platform", "the beacon is laid and ready", who="the watch"):
            stand = next((p for p in y.places if p["name"] == "beacon_stand"), None)
            if stand is not None:
                x, h, z = stand["at"]
                top = y.floor(x, z, h, up=1.2, down=1.0)
                count += y.put("brazier", x, z, y=top if top is not None else h, r=r, wander=0.25, tries=8, guard=False, lane=None, road=None) is not None
            count += furnish(y, q, ("cover", "arrows", "bench", "stones", "banner", "stones", "stool"), (), r)
            seat = next((p for p in reversed(y.puts) if p is not None and p.form.name == "bench"), None)
            if seat is not None:
                count += y.put("horn", *seat.poly.mean(0), y=seat.y1, over=True, r=r, wander=0.3, tries=12, lane=None, road=None) is not None
        done.append("watch platform")
        break
    y.say("on the towers:", count, "|", ", ".join(done))


def scaffolds(y):
    r = seeded("walls", "scaffold")
    for names, why in ((("patched_walk", "wall_2/3", "wall_2/4", "wall_2/1", "wall_2/0"), "frost brought down the parapet; masons close it before the enemy comes"), (("wall_5/2", "wall_5/3", "wall_5/1", "wall_4/1", "wall_0/8", "wall_4/4", "wall_1/3", "wall_3/6"), "the wall is cracked and is being faced again")):
        with y.group("scaffold at a wall under repair", why, who="masons"):
            first = None
            near = [q for name in names for q in y.places if q["name"] == name and q["what"] == "walk" and y.region[0] < q["at"][0] < y.region[1] and y.region[2] < q["at"][2] < y.region[3] and (y.core is None or (y.walk & (np.hypot(y.X - q["at"][0], y.Z - q["at"][2]) < 7)).any())]
            if not near:
                continue
            for q in near:
                d, line = trace(y, q)
                n = np.array([d[1], -d[0]])
                n = n if n @ (q["at"][[0, 2]] - (0.0, -50.0)) > 0 else -n
                line = sorted(line, key=lambda c: abs(c[0]))[::2] if "patched" in q["name"] else [line[k] for k in r.permutation(len(line))]
                for _, x, h, z in line[:16]:
                    for deep in (3.0, 4.2):
                        x2, z2 = np.array([x, z]) - n * (q["size"][0] / 2 + deep)
                        j, i = y.cell(x2, z2)
                        if not y.walk[j, i] or y.busy[j, i]:
                            continue
                        first = y.snug("scaffold", x2, z2, *n, v=int(r.choice([1, 2])), r=r, reach=7.0, slide=0.8, tries=3, heights=(0.3, 0.9), lane=0.06, road=0.05, gap=0.12)
                        if first is not None:
                            break
                    if first is not None:
                        break
                if first is not None:
                    break
            if first is None:
                y.say("no scaffold at", *names)
                y.why("scaffold")
                continue
            x, z = np.round(first.o[[0, 2]], 1)
            f = first.M[:, 2] / np.linalg.norm(first.M[:, 2])
            u = first.M[:, 0] / np.linalg.norm(first.M[:, 0])
            bays = [first]
            for e, v in ((1, 2), (-1, 2), (1, 2)):
                last = max(bays, key=lambda q: e * (q.poly.mean(0) @ u[[0, 2]]))
                form = y.form("scaffold", v)
                c = last.poly.mean(0) + u[[0, 2]] * e * ((last.form.hi[0] - last.form.lo[0]) / 2 + (form.hi[0] - form.lo[0]) / 2 + 0.12)
                got = y.snug("scaffold", c[0] + f[0] * 0.8, c[1] + f[2] * 0.8, -f[0], -f[2], v=v, r=r, reach=4.5, slide=0.25, tries=6, heights=(0.3, 0.9), lane=0.06, road=0.05, gap=0.12)
                if got is not None:
                    bays.append(got)
            y.say("scaffold at", x, z, "bays:", len(bays))
            p = y.find(4.9, 3.3, x, z, 11.0, None, r=r, need=0.9)
            if p is not None and p.put("crane", 0, 0, 0.0, wander=0.7, tries=12) is not None:
                y.say("crane beside it")
                for name in ("ashlars", "rope", "ashlar"):
                    p.put(name, r.uniform(-2.0, 2.0), r.uniform(-1.8, 1.8), 0.0 if name == "ashlars" else None, wander=0.9, tries=9)
            for q in bays:
                c = q.poly.mean(0)
                p = y.spot(c[0], c[1], math.atan2(f[0], f[2]), r=r)
                for name in ("ashlar", "rubble", "bucket", "tub", "barrow", "ashlar", "board_flat", "tools_down", "rope", "sand", "ashlar", "ladder_flat")[: 12 if q is first else 7]:
                    p.put(name, r.uniform(-2.4, 2.4), r.uniform(1.1, 2.9), wander=0.9, tries=8)


def oil(y):
    r = seeded("walls", "oil")
    count = 0
    with y.group("kettles above the gate passage", "water and sand, the fire laid and not yet lit", who="guards"):
        gates = [y.gate(g) for g in ("Crown_gate", "West_gate", "East_gate", "Pass_gate") if y.gate(g)]
        for q in y.places:
            if q["what"] == "walk" and q["name"].startswith(("wall_0/", "wall_3/")) and any(np.hypot(*(q["at"][[0, 2]] - g["at"][[0, 2]])) < 13 for g in gates):
                d = q["face"]
                n = np.array([d[1], -d[0]])
                n = n if n[1] > 0 else -n
                for e in (3.0, -3.0, 5.0, -5.0, 1.0, -1.0):
                    x, z = q["at"][[0, 2]] + d * e + n * (q["size"][0] / 2 - 0.75)
                    if y.put("oilpot", x, z, y=q["at"][1], r=r, wander=0.4, tries=5) is not None:
                        count += 1
                        y.put("basket", x + d[0] * 1.1, z + d[1] * 1.1, y=q["at"][1], r=r, wander=0.4, tries=5)
                        break
    y.say("oil pots:", count)


def span(y, a, u, h, long, form):
    s, g = [], []
    for q in np.arange(-0.4, long - 0.35, 0.1):
        for e in (-0.27, 0.27):
            x, z = a[0] + u[0] * q - u[1] * e, a[1] + u[1] * q + u[0] * e
            f = y.floor(x, z, h, up=0.9, down=1.2)
            if f is not None:
                s.append(q)
                g.append(f)
    s, g = np.array(s), np.array(g)
    mid = long / 2 - 0.4
    if len(s) < 6 or not (s < 0.1).any() or not (s > mid + 0.5).any() or ((s > mid - 0.5) & (s < mid + 0.5) & (g > h - 1.0)).any():
        return None
    got = linprog([mid, 1.0], A_ub=-np.c_[s, np.ones(len(s))], b_ub=-g, bounds=[(-0.3, 0.3), (None, None)], method="highs")
    if not got.success:
        return None
    a1, b1 = got.x
    air = a1 * s + b1 - g
    if air[s < 0.3].min() > 0.02 or air[s > mid + 0.4].min() > 0.02:
        return None
    roll = math.atan(a1)
    M = matrix(math.atan2(-u[1], u[0]), 0.0, long / (form.hi[0] - form.lo[0]), roll)
    c = np.array([a[0] + u[0] * mid, a1 * mid + b1, a[1] + u[1] * mid])
    low = form.lo[1] * M[1, 1]
    return M, c - np.array([0, low + 0.015, 0])


def bridges(y, most=2):
    r = seeded("walls", "bridges")
    form = y.form("gangway", 0)
    found = []
    for q in y.places:
        if q["what"] != "walk" or not q["name"].startswith("wall_") or not y.mine(*q["at"][[0, 2, 1]]):
            continue
        d, line = trace(y, q)
        n = np.array([d[1], -d[0]])
        for m in (n, -n):
            for _, x, h, z in line[4:-4:3]:
                edge = np.array([x, z]) + m * (q["size"][0] / 2)
                drop = y.floor(edge[0] + m[0] * 1.0, edge[1] + m[1] * 1.0, h, up=0.9, down=9)
                if drop is None or drop > h - 1.6 or y.wall(x, h + 0.7, z, *m, 3.5) is not None:
                    continue
                for long in (3.5, 3.9, 4.3):
                    got = span(y, edge, m, h, long, form)
                    if got is None:
                        continue
                    fit = y.fits(form, *got, mode="hang", bury=0.07, road=None, lane=None)
                    if not isinstance(fit, str):
                        found.append((r.random(), *got, fit, edge, h, q["name"]))
                        break
    done = []
    with y.group("plank bridges to the roofs", "so that water and wet hides reach the thatch when fire comes over the wall", who="guards"):
        for _, M, o, fit, edge, h, name in sorted(found, key=lambda q: q[0]):
            if len(done) >= most or any(np.hypot(*(edge - e)) < 14 for e in done):
                continue
            y.add(form, M, o, fit, "hang")
            done.append(edge)
            for what in ("bucket", "tub", "bucket"):
                y.put(what, *(edge - (fit[1].mean(0) - edge) * 0.25 + r.uniform(-0.8, 0.8, 2)), y=h, r=r, wander=0.6, tries=8)
    y.say("bridges to the roofs:", len(done), "of", len(found), "places")


def all(y):
    for q in y.places:
        if q["name"] == "patched_walk":
            d = q["face"]
            n = np.array([-d[1], d[0]])
            c = q["at"][[0, 2]]
            y.clear([c + d * a * 2.4 + n * b * 1.3 for a in (-1, 1) for b in (-1, 1)], q["at"][1] - 0.6, q["at"][1] + 2.0, "patched walk")
    oil(y)
    bridges(y)
    tops(y)
    walks(y)

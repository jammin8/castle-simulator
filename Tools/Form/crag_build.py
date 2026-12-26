import json, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import plan
root = os.path.abspath(os.environ.get("FORM_ROOT", os.path.join(HERE, "../../Build/Form")))
LEDGE = [(59.4, -59.9), (60.4, -62), (62.6, -64), (64.6, -66), (67.4, -68), (70.0, -70), (69.6, -72), (69.4, -74), (69.6, -76), (68.4, -78), (64.0, -80), (60.0, -81.2), (57.6, -82.6), (58.4, -84.6), (61.5, -86.5), (62.0, -89), (60.8, -91), (61.2, -94), (60.6, -96.4), (58.8, -98.6)]
def far(line, spot): k = line.index(spot); return sum(((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5 for a, b in zip(line[:k], line[1:k + 1]))
GOAT = [(75.5, -75, 5.3), (74, -77.5, 5.8), (72.5, -79, 7.6), (71, -76.5, 9.2), (69, -75.5, 11.1), (66.5, -76.4, 13.2), (65, -76.8, 14.4), (63.5, -77, 15.5), (60.5, -77.5, 15.7), (57.5, -77.5, 16.1), (54.5, -78, 16.4), (53.5, -76.5, 16.5)]
NOTCHES = [("climb", 0.5, 9000, -50, GOAT)]
BROOK = [(84, -38), (85, -41), (85.5, -44), (86.2, -47), (85, -50), (84.5, -52.3), (86, -55), (86.3, -57.5), (85, -60), (83.2, -62), (83.6, -64.2), (85, -66.2), (86.2, -68.8)]
PITS = []
def bedding(path):
    import numpy as np
    b = np.fromfile(path, "<f4").reshape(289, 257)
    def at(x, z):
        u, v = (x + 256) / 2, (z + 312) / 2; i, j = int(u), int(v); u -= i; v -= j; return float((b[j, i] * (1 - u) + b[j, i + 1] * u) * (1 - v) + (b[j + 1, i] * (1 - u) + b[j + 1, i + 1] * u) * v)
    return at
TORS = [("erratic", -41, 38, 4.2, 3.4, 3.0, 0.5), ("split", 47, 50, 3.6, 3.2, 2.2, 0.9), ("whale", -24, -146, 11, 23, 2.8, 0.08), ("flags", -103, -88, 13, 19, 0.5, 0.2), ("pour", -62, -84, 6, 7, 1.5, 0.3), ("pour", 70, -52, 10, 24, 1.9, 0.1), ("pour", -57, -14, 6, 11, 1.6, 0.2), ("pin", 109, -47, 3.0, 3.5, 9, 0.4), ("teeth", -131, -72, 4, 22, 5, 0.05), ("anvil", -72, -6, 8, 6, 3, 0.3)]
TOOTH = [(43.5, -45.2), (45, -46.6), (49, -46.4), (51, -44.0), (48.5, -42.4), (45, -43)]
LANDINGS = [("crown", 3.75, 8.0, 14.5, 26.0), ("east", 2.0, 7.6, 12.5, 22.0)]
HIDDEN = {"secret-tunnel", "sally-tunnel", "trial-drift", "winter-hall", "stream-bed", "east-ledge", "ditch-floor", "crown-road", "west-road", "east-road", "pass-road"}
FAR = float(os.environ.get("CRAG_SCALE", 1)) > 1
SPAN = [float(v) for v in sys.argv[2].split(",")] if FAR else [-90, 94, -132, 40]
LEAVE = {"tarn", "waterfall", "cascade", "potholes", "alcove", "cave", "gorge", "undercut", "chockstone", "slot canyon", "chimney", "fallen cavern", "rock shelter", "spring", "landslip", "landslip scar", "crevices", "crevice", "hanging valley", "cave mouth", "pit in a cave", "air shaft", "sinkhole", "sheep wall", "quarry", "mine mouth", "kiln", "cairn", "hide", "bothy", "shrine", "beacon hearth", "pinnacle", "rock towers", "limestone pavement", "scree cone", "summit crag"}
def near(x, z): return SPAN[0] - 10 < x < SPAN[1] + 10 and SPAN[2] - 10 < z < SPAN[3] + 10
def form(name): return next(p for p in (os.path.join(os.environ.get("CRAG_PLANS", "/none"), name), os.path.join(HERE, "../../Build/Form", name), os.path.join(root, name)) if os.path.exists(p))
def ways(skip, level):
    out = []
    for w in json.load(open(form("ways.json")))["ways"]:
        if w["id"] in HIDDEN or w["id"] in skip or w["kind"] in ("inside", "secret", "long"): continue
        run = []
        for q in w["points"] + [None]:
            if q and near(q[0], q[1]): run.append(q); continue
            if len(run) > 1: out.append(f"road {w['id']} {min(w['width'], 3) / 2} {len(run)} " + " ".join(f"{a[0]} {level(a):.3f} {a[1]}" for a in run) + "\n")
            run = []
    return out
def water():
    out, run, half = [], [], []; path = form("water.json")
    for name, s in json.load(open(path))["streams"].items():
        for q in s["points"] + [None]:
            if q and near(q["x"], q["z"]):
                if not run or abs(q["x"] - run[-1][0]) + abs(q["z"] - run[-1][2]) > 1.5: run.append((q["x"], q["surface"], q["z"])); half.append(max(q["left"], q["right"]))
                continue
            if len(run) > 1: out.append(f"water {name} {sum(half) / len(half):.2f} {len(run)} " + " ".join(f"{a:.2f} {b:.2f} {c:.2f}" for a, b, c in run) + "\n")
            run, half = [], []
    return out
def main():
    name, box, h = sys.argv[1], sys.argv[2], sys.argv[3]; slack = sys.argv[4] if len(sys.argv) > 4 else "1"; thrift = sys.argv[5] if len(sys.argv) > 5 else "1"
    land = os.environ.get("CRAG_LAND", os.path.expanduser("~/.t3/scratch/vesper-form/land")); now = os.environ.get("CRAG_NOW", root + "/now"); out = os.path.join(root, "try"); os.makedirs(out, exist_ok=True)
    bed = bedding(land + "/bed.f32")
    import numpy as np
    level = np.fromfile(now + "/inner.f32", "<f4").reshape(1153, 1025)
    def height(x, z):
        u, v = (x + 256) * 2, (z + 312) * 2; i, j = int(u), int(v); u -= i; v -= j; return float((level[j, i] * (1 - u) + level[j, i + 1] * u) * (1 - v) + (level[j + 1, i] * (1 - u) + level[j + 1, i + 1] * u) * v)
    top = np.fromfile(now + "/top.f32", "<f4") if os.path.exists(now + "/top.f32") else None; top = top.reshape(2305, 2049) if top is not None and top.size == 2305 * 2049 else None; planned = {r["name"]: r["points"] for r in plan.ROADS}
    def deck(name_, x, z):
        y = float(top[int(round((z + 312) * 4)), int(round((x + 256) * 4))]) if top is not None else height(x, z); best = None
        for a, b in zip(planned.get(name_, []), planned.get(name_, [])[1:]):
            dx, dz = b[0] - a[0], b[1] - a[1]; t = min(1, max(0, ((x - a[0]) * dx + (z - a[1]) * dz) / max(1e-9, dx * dx + dz * dz))); d = (x - a[0] - t * dx) ** 2 + (z - a[1] - t * dz) ** 2
            if best is None or d < best[0]: best = (d, a[2] + (b[2] - a[2]) * t)
        return best[1] if best and best[0] < 9 and y < best[1] - 1.5 else y
    with open(out + "/crag.txt", "w") as f:
        for b in json.load(open(land + "/rock.json"))["beds"]: f.write(f"pack {b['base']} {b['thick']} {b['hard']}\n")
        for x, z in plan.ring(): f.write(f"ring {x} {z}\n")
        f.write("frame " + (os.environ.get("CRAG_FRAME") or "-93,96,-141,42").replace(",", " ") + "\n")
        for x, z in TOOTH: f.write(f"tooth {x} {z}\n")
        for k, w in plan.WALLS.items(): f.write(f"wall {k} {w['thick'] / 2} {len(w['line'])} " + " ".join(f"{x} 0 {z}" for x, z in w["line"]) + "\n")
        path = now + "/tracks.json"; tracks = json.load(open(path)) if os.path.exists(path) else {}; wide = {w["id"]: w["width"] for w in json.load(open(form("ways.json")))["ways"]}; wide.update({r["name"]: r["width"] for r in plan.ROADS})
        for name_, line in tracks.items():
            if name_ in HIDDEN: continue
            run = []
            for q in line + [None]:
                if q and near(q[0], q[1]): run.append(q); continue
                if len(run) > 1: f.write(f"road {name_} {min(wide.get(name_, 1.6), 7) / 2} {len(run[::2] + run[-1:])} " + " ".join(f"{a[0]} {deck(name_, a[0], a[1]):.3f} {a[1]}" for a in run[::2] + run[-1:]) + "\n")
                run = []
        for name_, half, inner, lip, far in LANDINGS:
            line = tracks.get(name_) or [(p[0], p[1]) for p in next(r for r in plan.ROADS if r["name"] == name_)["points"]]; line = [q for q in line if -12 < q[1] < 60]
            def on(z): return next((a[0] + (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1]) for a, b in zip(line, line[1:]) if (a[1] - z) * (b[1] - z) <= 0 and a[1] != b[1]), line[0][0])
            pts = [(on(lip + i), lip + i) for i in range(int(far - lip) + 1)]; f.write(f"pad {name_} {half} {len(pts)} " + " ".join(f"{x:.3f} 0 {z:.3f}" for x, z in pts) + "\n")
            a, b = (on(inner), inner), (on(lip + 0.3), lip + 0.3); f.write(f"cap {name_} {half} 2 {a[0]:.3f} {height(*a) + 0.05:.3f} {a[1]:.3f} {b[0]:.3f} {height(*b) + 0.05:.3f} {b[1]:.3f}\n"); print("landing", name_, a, round(height(*a), 2), b, round(height(*b), 2))
        for r in plan.ROADS:
            if r["name"] in tracks: continue
            f.write(f"road {r['name']} {r['width'] / 2} {len(r['points'])} " + " ".join(f"{x} {y} {z}" for x, z, y in r["points"]) + "\n")
        if os.environ.get("CRAG_HOLE"): f.write("hole " + os.environ["CRAG_HOLE"].replace(",", " ") + "\n")
        for k, t in plan.TOWERS.items():
            if int(k) not in (11, 12, 13): f.write(f"foot {t['at'][0]} {t['at'][1]} {t['radius'] * (1.18 if t['shape'] == 'square' else 1) + (0.6 if int(k) == 14 else 0)}\n")
        for g in plan.GATES.values():
            if g["wall"] <= 5: f.write(f"gate {g['at'][0]} {g['at'][1]} {g['width'] / 2}\n")
        if FAR:
            for q in json.load(open(form("places.json"))):
                if q["kind"] not in LEAVE or not near(q["x"], q["z"]): continue
                r = min(q.get("radius") or 3, 0.5 * max(q["size"][:2]) if q.get("size") else 99) + 1.5; f.write(f"hole {q['x'] - r:.2f} {q['x'] + r:.2f} {q['z'] - r:.2f} {q['z'] + r:.2f}\n")
        f.write(f"brook gorge 1.35 {len(BROOK)} " + " ".join(f"{x} 0 {z}" for x, z in BROOK) + "\n")
        for x, z, r in PITS: f.write(f"pit {x} {z} {r}\n")
        for t in TORS: f.write("tor " + " ".join(map(str, t)) + "\n")
        def step(a):
            y = deck("", a[0], a[1]); return a[2] if a[2] > y + 1.5 else y
        for w in ways(tracks, step): f.write(w)
        for w in water(): f.write(w)
        f.write(f"ditch ditch 2 {len(plan.DITCH)} " + " ".join(f"{x} {y} {z}" for x, z, y in plan.DITCH) + "\n")
        for name_, half, part, gap, line in NOTCHES: f.write(f"notch {name_} {half} {part} {gap} {len(line)} " + " ".join(f"{x} {y or (part - bed(x, z)) / 0.98} {z}" for x, z, y in line) + "\n")
    tool = os.path.join(out, "crag-tool"); code = [HERE + "/" + n for n in ("crag.cpp", "crag.hpp", "crag_cross.hpp", "crag_work.hpp", "mesh.hpp")]
    if not os.path.exists(tool) or os.path.getmtime(tool) < max(map(os.path.getmtime, code)): subprocess.run([os.environ.get("CXX", "g++"), "-std=c++20", "-O3", "-march=native", "-w", "-fno-math-errno", "-fno-trapping-math", "-pthread", "-I" + HERE, HERE + "/crag.cpp", "-o", tool], check=True)
    subprocess.run([tool, now, land, out + "/crag.txt", out + "/" + name, *box.split(","), h, slack, thrift], check=True, env={**os.environ, "FORM_THREADS": os.environ.get("FORM_THREADS", "4")})
main()

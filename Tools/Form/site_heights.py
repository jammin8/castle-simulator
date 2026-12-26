import json, os, re, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import plan
now, swift = sys.argv[1], sys.argv[2]
h = np.fromfile(now + "/inner.f32", "<f4").reshape(1153, 1025); k = np.fromfile(now + "/inner-kind.u8", "u1").reshape(1153, 1025); z, x = np.mgrid[0:1153, 0:1025] * 0.5; x -= 256; z -= 312
gz, gx = np.gradient(h, 0.5); flat = (np.hypot(gx, gz) < 0.7) & ~np.isin(k, [14, 15])
tracks = json.load(open(now + "/tracks.json")) if os.path.exists(now + "/tracks.json") else {}
def level(px, pz, r):
    m = (np.hypot(x - px, z - pz) < r) & flat; near = (np.hypot(x - px, z - pz) < 3) & flat
    if near.sum() > 20: return float(np.median(h[near]))
    return float(np.median(h[m])) if m.sum() > 20 else float(h[int((pz + 312) * 2), int((px + 256) * 2)])
text = open(swift).read(); out = []
def zone(m):
    i = int(m.group(1)); px, pz, r = float(m.group(3)), float(m.group(4)), float(m.group(5)); y = level(px, pz, min(r, 8)); out.append((i, m.group(2), float(m.group(6)), round(y, 1))); return f'Zone(id: {i}, name: "{m.group(2)}", at: Spot({m.group(3)}, {m.group(4)}), radius: {m.group(5)}, height: {y:.1f},'
text = re.sub(r'Zone\(id: (\d+), name: "([^"]+)", at: Spot\((-?[\d.]+), (-?[\d.]+)\), radius: ([\d.]+), height: (-?[\d.]+),', zone, text)
def house(m):
    b = plan.BUILDINGS.get(int(m.group(1)))
    if not b: return m.group(0)
    s = lambda v: f"{v:g}"; return f'Building(id: {m.group(1)}, name: "{m.group(2)}", zone: {m.group(3)}, at: Spot({s(b["at"][0])}, {s(b["at"][1])}), width: {s(b["size"][0])}, depth: {s(b["size"][1])}, height: {s(b["h"])}, heading: {s(b["turn"])},'
text = re.sub(r'Building\(id: (\d+), name: "([^"]+)", zone: (\d+), at: Spot\([^)]*\), width: [\d.]+, depth: [\d.]+, height: [\d.]+, heading: -?[\d.]+,', house, text)
def gate(m):
    g = plan.GATES[int(m.group(1))]; s = lambda v: f"{v:g}"; return f'Gate(id: {m.group(1)}, name: "{m.group(2)}", {m.group(3)}at: Spot({s(g["at"][0])}, {s(g["at"][1])}), width: {s(g["width"])})'
text = re.sub(r'Gate\(id: (\d+), name: "([^"]+)", (kind: \.\w+, ring: \.\w+, side: \.\w+, )at: Spot\([^)]*\), width: [\d.]+\)', gate, text)
def wall(m):
    i = int(m.group(1)); w = plan.WALLS[i]; line = np.array(w["line"], float); drops = []
    for a, b, top in zip(line, line[1:], w["walk"]):
        d = (b - a) / np.hypot(*(b - a)); n = np.array([d[1], -d[0]]); c = (a + b) / 2; n = n if n @ (c - np.array([0, -50])) > 0 else -n
        for t in np.linspace(0.1, 0.9, 9):
            q = a + (b - a) * t + n * (w["thick"] / 2 + 1.2); drops.append(top + plan.LIFT * (0 if top > 0 and os.environ.get("LIFTED") else 0) - h[int((q[1] + 312) * 2), int((q[0] + 256) * 2)])
    return m.group(0), float(np.median(drops))
for m in re.finditer(r'Wall\(id: (\d+), [^\n]*height: ([\d.]+)', text): _, d = wall(m); print("wall", m.group(1), "Site says", m.group(2), "measured from the walk down to the ground outside", round(d, 1))
for r in out: print("zone %d %s: %.1f -> %.1f" % r)
open(sys.argv[3], "w").write(text)

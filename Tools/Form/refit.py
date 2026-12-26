import heapq, json, math, os, sys
os.environ["RAW"] = "1"
from findway import Land, STEPS, thin
import ways
HERE = os.path.dirname(os.path.abspath(__file__)); FORM = os.path.join(HERE, "../../Build/Form")
ROADS = {"crown-road", "west-road", "east-road", "pass-road", "mill-road"}
CUT = {"sheep-track", "postern-path", "water-path", "gully-path", "ridge-path", "shoulder-path", "scree-path", "scree-traverse", "crag-path", "crag-stream-path", "mine-way", "terrace-edge"}
FLOORS = {"ditch-floor", "sunk-lane"}
DECKS = [(0, 131), (8, -109.5)]

def curve(p, rounds=3):
    for _ in range(rounds): p = [p[0]] + [[a[k] * f + b[k] * (1 - f) for k in range(3)] + [a[3]] for a, b in zip(p, p[1:]) for f in (.75, .25)] + [p[-1]]
    return p

def height(land, x, z):
    x, z = max(-254, min(254, x)), max(-310, min(262, z)); i, j = math.floor(x), math.floor(z); a, b = x - i, z - j
    return (land.y(i, j) * (1 - a) + land.y(i + 1, j) * a) * (1 - b) + (land.y(i, j + 1) * (1 - a) + land.y(i + 1, j + 1) * a) * b

def tight(q, off=0.35):
    if len(q) < 3: return q
    a, b = q[0], q[-1]; l = math.dist(a[:2], b[:2]) or 1e-6
    def gap(v): t = max(0, min(1, ((v[0] - a[0]) * (b[0] - a[0]) + (v[1] - a[1]) * (b[1] - a[1])) / l / l)); return max(math.dist(v[:2], (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)), abs(v[2] - a[2] - (b[2] - a[2]) * t))
    k = max(range(1, len(q) - 1), key=lambda i: gap(q[i])); return [a, b] if gap(q[k]) < off else tight(q[:k + 1], off)[:-1] + tight(q[k:], off)

def seated(land, w, pts):
    q = [[*p[:3], p[3] if len(p) > 3 else None] for p in pts]
    for a, b in zip(q, q[1:]): b[3] = b[3] or a[3]
    if w["id"] in ROADS: q = curve(q)
    line = []
    for a, b in zip(q, q[1:]):
        n = max(1, round(math.dist(a[:2], b[:2])))
        for k in range(n): t = k / n; line.append([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3]])
    line.append(q[-1]); walls = {"crown-road": -1, "west-road": 1.5, "east-road": 1}
    for v in line:
        inside = v[1] < walls.get(w["id"], -1e9); deck = w["id"] in ("crown-road", "pass-road") and any(math.hypot(v[0] - x, v[1] - z) < 13 for x, z in DECKS); g = height(land, v[0], v[1]) if abs(v[0]) < 254 and -310 < v[1] < 262 else v[2]
        v[2] = v[2] if inside or (deck and v[2] > g + .5) else g
    ends = {"postern-path": 12.6, "water-path": 11.0}
    if w["id"] in ends: line[-1][2] = ends[w["id"]]
    out, k = [], 0
    while k < len(line) - 1:
        e = k + 1
        while e < len(line) - 1 and line[e][3] == line[k][3]: e += 1
        out += tight(line[k:e + 1])[:-1]; k = e
    out.append(line[-1]); return [[round(v[0], 1), round(v[1], 1), round(v[2], 2), v[3]] for v in out]

def steep(land, line, most=0.7):
    bad, run = [], 0
    for a, b in zip(line, line[1:]):
        n = max(1, round(math.dist(a[:2], b[:2])))
        for k in range(n): x, z = a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n; l = math.dist(a[:2], b[:2]) or 1; g = abs(height(land, x + (b[0] - a[0]) / l, z + (b[1] - a[1]) / l) - height(land, x - (b[0] - a[0]) / l, z - (b[1] - a[1]) / l)) / 2; bad += [(round(100 * g), round(x), round(z))] if g > most and not any(math.hypot(x - u, z - v) < 14 for u, v in DECKS) else []
    return bad

def off(p, line):
    best = 1e9
    for a, b in zip(line, line[1:]):
        dx, dz = b[0] - a[0], b[1] - a[1]; t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / (dx * dx + dz * dz or 1))); best = min(best, math.hypot(p[0] - a[0] - dx * t, p[1] - a[1] - dz * t))
    return best

BUILT = [(b["at"][0], b["at"][1], b["size"][0] / 2, b["size"][1] / 2, b["turn"]) for b in json.load(open(os.path.join(FORM, "plan.json")))["buildings"].values()] + [(77, 50, 3.2, 0.6, 0.15), (82.2, 52.2, 2.0, 2.0, 0), (-72, -100, 4, 3.5, 0)]

ROOM = [1.8]
HOUSES = {}
if os.path.exists(os.path.join(FORM, "houses.json")):
    for name, cells in json.load(open(os.path.join(FORM, "houses.json"))).items():
        if name.split("/")[1] in ("beck-arch", "fallen-bridge", "stream", "castle-quarry", "mill-weir", "black-hearths", "rust-hole"): continue
        for x, z in cells: HOUSES.setdefault((math.floor(x / 4), math.floor(z / 4)), []).append((x, z))

def housed(x, z, room):
    i, j = math.floor(x / 4), math.floor(z / 4); return any(math.hypot(x - a, z - b) < room for u in (-1, 0, 1) for v in (-1, 0, 1) for a, b in HOUSES.get((i + u, j + v), ()))

def built(x, z):
    room = ROOM[0]
    if housed(x, z, room + 0.6): return True
    for a, b, u, v, t in BUILT:
        c, s = math.cos(t), math.sin(t); d, e = x - a, z - b
        for g in (1, -1):
            if abs(d * c + g * e * s) < u + room and abs(e * c - g * d * s) < v + room: return True
    return False

def tilt(land, x, z): return math.hypot(*land.slope(x, z))

def seat(land, p, reach=3):
    c = [(round(p[0]) + i, round(p[1]) + j) for i in range(-reach, reach + 1) for j in range(-reach, reach + 1)]
    return min(c, key=lambda q: max(0, tilt(land, *q) - 0.45) * 12 + math.dist(q, p[:2]))

def follow(land, line, wide, easy, most, strict=False):
    near = {}
    def gap(q):
        if q not in near: near[q] = off(q, line)
        return near[q]
    a, b = seat(land, line[0]), seat(land, line[-1]); best, via, heap = {a: 0.0}, {}, [(0.0, a)]
    while heap:
        d, p = heapq.heappop(heap)
        if d > best[p]: continue
        if p == b: break
        for s in STEPS:
            q = (p[0] + s[0], p[1] + s[1])
            if not (-254 <= q[0] <= 254 and -310 <= q[1] <= 262) or gap(q) > wide: continue
            l = math.hypot(*s); r = (land.y(*q) - land.y(*p)) / l; g = land.slope(*q); c = abs(g[0] * s[1] - g[1] * s[0]) / l; t = math.hypot(r, c); deep = land.wet.get(q, 0)
            if abs(r) > most or c > 1.2 or deep > 0.9: continue
            e = d + l * (1 + 3 * abs(r) + 2.5 * c ** 1.5 + 14 * max(0, t - easy) + 40 * max(0, abs(r) - 0.65) + 4 * deep + (25 if built(*q) else 0) + 0.06 * max(0, gap(q) - 2))
            if e < best.get(q, 1e9): best[q] = e; via[q] = p; heapq.heappush(heap, (e, q))
    if b not in via: return None
    p = [b]
    while p[-1] != a: p.append(via[p[-1]])
    return p[::-1]

def fit(land, line):
    for wide, most in ((9, 0.75), (16, 0.75), (26, 0.75), (9, 1.0), (16, 1.0), (16, 2.5)):
        p = follow(land, line, wide, 0.55, most)
        if p: return p, wide, most
    return None, None, None

if __name__ == "__main__":
    land = Land(sys.argv[1]); out, say = {}, []
    for w in ways.WAYS:
        if w["kind"] in ("secret", "inside") or w["id"] in ("east-ledge", "block-fan"): continue
        if w["id"] in ROADS | CUT | FLOORS:
            out[w["id"]] = seated(land, w, w["points"]); bad = steep(land, out[w["id"]])
            if bad: say.append((w["id"], f"{len(bad)} m along it steeper than 70%, worst {max(bad)[0]}% at {max(bad)[1:]}"))
            continue
        ROOM[0] = max(1.5, min(3.4, w["width"] / 2 + 0.7)); pts = [list(q) for q in w["points"]]; fixed = [(q[0], q[1]) in ways.CLEAR or (q[0], q[1]) in ways.HELD for q in pts]; line, k = [], 0
        while k < len(pts):
            if fixed[k]: line.append([pts[k][0], pts[k][1], height(land, *pts[k][:2]) if (pts[k][0], pts[k][1]) in ways.HELD else pts[k][2], None, k]); k += 1; continue
            e = k
            while e < len(pts) and not fixed[e]: e += 1
            run = ([pts[k - 1]] if k else []) + pts[k:e] + ([pts[e]] if e < len(pts) else [])
            if len(run) > 1:
                p, wide, most = fit(land, run)
                if p is None: say.append((w["id"], "NO LINE between", run[0][:2], run[-1][:2])); line += [[q[0], q[1], land.y(round(q[0]), round(q[1])), None, i] for i, q in enumerate(pts[k:e], k)]; k = e; continue
                q = [(x, z, land.y(x, z)) for x, z in p]; bad = steep(land, q); away = max((round(off((x, z), run), 1), x, z) for x, z, _ in q)
                if bad or away[0] > 6: say.append((w["id"], f"up to {away[0]} m off the drawn line at ({away[1]}, {away[2]})" if away[0] > 6 else "", f"{len(bad)} m steeper than 70%, worst {max(bad)[0]}% at {max(bad)[1:]}" if bad else ""))
                q = thin(q, 1.1)
                if k: q = q[1:]
                if e < len(pts): q = q[:-1]
                line += [[x, z, y, None, None] for x, z, y in q]
            else: line += [[*pts[k][:3], None, k]]
            k = e
        cut = [(q[0], q[1]) in ways.HELD for q in line]; bad = [v for i in range(len(line) - 1) if cut[i] and cut[i + 1] for v in steep(land, line[i:i + 2], 0.8)]
        if bad: say.append((w["id"], f"along the cut line {len(bad)} m over 80%, worst {max(bad)}"))
        s = None; surf = []
        for q in pts: s = q[3] if len(q) > 3 else s; surf.append(s)
        new = []
        for x, z, y, _, i in line:
            j = i if i is not None else min((j for j in range(len(pts)) if not fixed[j]), key=lambda j: math.dist(pts[j][:2], (x, z))); new.append([x, z, round(y, 2), surf[j]])
        out[w["id"]] = new
    out["lookouts"] = {q[0]: round(height(land, q[2], q[3]), 1) for q in ways.LOOKOUTS if q[0] != "great-tower"}
    json.dump(out, open(os.path.join(FORM, "ways-fit.json"), "w"))
    for s in say: print(*s)
    print(len(out) - 1, "ways fitted")

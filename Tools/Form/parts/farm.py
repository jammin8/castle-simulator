from world import *
import manifold3d as m3

TAU = 2 * math.pi
STONE = dict(side="wall_face", top="wall_top")
FOOT = dict(side="lower_course", top="wall_top")

class Wave:
    def __init__(self, r, size=1.6):
        self.k = r.normal(size=(7, 3)) * TAU / size / 1.7
        self.p = r.uniform(0, TAU, 7)
    def __call__(self, x, y=0.0, z=0.0): return float(np.sin(self.k @ np.array([x, y, z]) + self.p).sum() / 4.2)

def unit(v): v = np.asarray(v, float); return v / max(np.linalg.norm(v), 1e-9)

def rings(rows, flat=False):
    n = len(rows[0]); p = [q for r in rows for q in r]; f = []
    for k in range(len(rows) - 1):
        for i in range(n):
            j = (i + 1) % n; a, b, c, d = k * n + i, k * n + j, (k + 1) * n + j, (k + 1) * n + i
            f += [(a, b, c), (a, c, d)]
    low, high = len(p), len(p) + 1
    p += [tuple(np.mean(rows[0], axis=0)), tuple(np.mean(rows[-1], axis=0))]; top = (len(rows) - 1) * n
    for i in range(n): f += [(low, (i + 1) % n, i), (high, top + i, top + (i + 1) % n)]
    return solid(p, f)

def bar(a, b, wide, tall, up=(0, 1, 0), bow=0.0, end=None, steps=1, twist=0.0):
    a, b = np.asarray(a, float), np.asarray(b, float); x = unit(b - a); side = np.cross(x, up)
    if np.linalg.norm(side) < 1e-3: side = np.cross(x, (1, 0, 0))
    side = unit(side); over = np.cross(side, x); rows = []; end = end or (wide, tall)
    for k in range(steps + 1):
        t = k / steps; m = a + (b - a) * t + over * bow * 4 * t * (1 - t); u, v = (wide + (end[0] - wide) * t) / 2, (tall + (end[1] - tall) * t) / 2
        c, s = math.cos(twist * t), math.sin(twist * t); i, j = side * c + over * s, over * c - side * s
        rows.append([tuple(m + i * p * u + j * q * v) for p, q in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    return rings(rows)

def pole(a, b, ra, rb, sides=7, bend=(0, 0, 0), steps=2, wave=None, skew=(0, 0)):
    a, b = np.asarray(a, float), np.asarray(b, float); x = unit(b - a); side = np.cross(x, (0, 1, 0))
    if np.linalg.norm(side) < 0.1: side = np.cross(x, (1, 0, 0))
    side = unit(side); over = np.cross(side, x); rows = []
    for k in range(steps + 1):
        t = k / steps; m = a + (b - a) * t + np.asarray(bend) * 4 * t * (1 - t); r = ra + (rb - ra) * t
        rows.append([tuple(m + (side * math.cos(TAU * i / sides) + over * math.sin(TAU * i / sides)) * r * (1 + (0.09 * wave(k * 1.3, i * 0.9, r * 50) if wave else 0))) for i in range(sides)])
    for q, e in ((0, skew[0]), (-1, skew[1])): rows[q] = [tuple(np.array(v) + x * e * math.cos(TAU * i / sides + 9 * e)) for i, v in enumerate(rows[q])]
    return rings(rows)

def shell(nu, nv, front, back):
    p, f = [], []
    for s in (front, back): p += [tuple(s(i, j)) for j in range(nv) for i in range(nu)]
    n = nu * nv
    for j in range(nv - 1):
        for i in range(nu - 1):
            a, b, c, d = j * nu + i, j * nu + i + 1, (j + 1) * nu + i + 1, (j + 1) * nu + i
            f += [(a, b, c), (a, c, d), (n + a, n + c, n + b), (n + a, n + d, n + c)]
    rim = [i for i in range(nu)] + [j * nu + nu - 1 for j in range(1, nv)] + [(nv - 1) * nu + i for i in range(nu - 2, -1, -1)] + [j * nu for j in range(nv - 2, 0, -1)]
    for a, b in zip(rim, rim[1:] + rim[:1]): f += [(a, n + b, b), (a, n + a, n + b)]
    return solid(p, f)

def outline(corners, gap, soft=0.06):
    out = []; n = len(corners)
    for k in range(n):
        a, b = np.array(corners[k], float), np.array(corners[(k + 1) % n], float); l = np.linalg.norm(b - a); d = (b - a) / l
        m = max(1, int(round((l - 2 * soft) / gap)))
        out += [tuple(a + d * (soft + (l - 2 * soft) * i / m)) for i in range(m + 1)]
    return out

class House:
    def __init__(self, w, at, turn, level, piece, name=""):
        self.w, self.at, self.turn, self.level, self.piece, self.name = w, at, turn, level, piece, name or piece
        self.c, self.s = math.cos(turn), math.sin(turn); self.r = w.rng(piece); self.wave = Wave(self.r)
        self.digs, self.stack, self.bores = [], None, []
    def spot(self, x, z): return self.at[0] + x * self.c + z * self.s, self.at[1] - x * self.s + z * self.c
    def ground(self, x, z): return self.w.ground(*self.spot(x, z)) - self.level
    def foot(self, *xz): return min(self.ground(x, z) for x, z in xz) - 3
    def put(self, s):
        c, q = self.c, self.s
        return s.transform(np.array([[c, 0, q, self.at[0]], [0, 1, 0, self.level], [-q, 0, c, self.at[1]]], float))
    def add(self, s, kind, name):
        if self.stack and kind == "timber" and name.startswith(("truss", "purlin", "rafter", "loft", "upper-floor", "stone-floor", "ridge")): x, z, a, b = self.stack; s = s - box((x, z), 2 * a, 2 * b, -1, 40)
        if s.is_empty(): return
        g = self.put(s); self.w.add(g, kind, f"{self.piece}/{name}")
    def swing(self, parts, at, name):
        x, z = self.spot(at[0], at[2]); y = at[1] + self.level; s = self.put(Manifold.batch_boolean(parts, m3.OpType.Add)).translate((-x, -y, -z)); self.w.copy(f"{self.piece}/{name}", s, "timber", [(float(x), float(y), float(z), 0.0, 0.0, 1.0)])
    def dig(self, s, kind="soil", name="pit"): self.digs.append((self.put(s), kind, name))
    def close(self):
        for s, kind, name in self.digs: self.w.cut(s, kind, f"{self.piece}/{name}", "land")
        for s, name in self.bores: self.w.cut(self.put(s), "wall_face", f"{self.piece}/{name}", "own")
    def skim(self, x0, x1, z0, z1, depth, kind, name, gap=0.7):
        n, m = max(2, round((x1 - x0) / gap) + 1), max(2, round((z1 - z0) / gap) + 1); at = lambda i, j: (x0 + (x1 - x0) * i / (n - 1), z1 - (z1 - z0) * j / (m - 1))
        self.dig(shell(n, m, lambda i, j: (at(i, j)[0], self.ground(*at(i, j)) + 0.8, at(i, j)[1]), lambda i, j: (at(i, j)[0], self.ground(*at(i, j)) - depth * (0.35 if i in (0, n - 1) or j in (0, m - 1) else 1), at(i, j)[1])), kind, name)
    def flue(self, x, z, wide, deep): self.stack = (x, z, wide * 0.30 - 0.06, deep * 0.36 - 0.06)
    def place(self, what, name, x, y, z, face=(0, 1), size=(1, 2)):
        p = self.spot(x, z); f = (face[0] * self.c + face[1] * self.s, -face[0] * self.s + face[1] * self.c)
        self.w.place(what, f"{self.name} {name}", (p[0], self.level + y, p[1]), f, size)
    def j(self, a): return self.r.uniform(-a, a)

    def shellwall(self, hx, hz, thick, top, openings, foot=None, batter=0.10, floor=None, rough=0.035, tops=None, name="wall", quoins=True):
        foot = foot if foot is not None else self.foot((hx, hz), (-hx, hz), (hx, -hz), (-hx, -hz), (0, hz), (0, -hz))
        line = outline([(-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz)], 1.25)
        marks = [foot, -0.4, 0.1] + [0.1 + (top - 0.1) * k / max(1, round(top / 0.95)) for k in range(1, max(1, round(top / 0.95)) + 1)]
        rows = []
        for y in marks:
            grow = batter * max(0, 1 - max(0, y) / max(top, 0.1)) + (0.10 if y < -0.1 else 0); row = []
            for x, z in line:
                k = rough * (0 if y < -0.1 else 1); n = unit((x / hx if abs(abs(x) - hx) < 0.3 else 0, z / hz if abs(abs(z) - hz) < 0.3 else 0))
                push = grow + k * self.wave(x, y, z); row.append((x + n[0] * push, (tops(x, z) if tops and y == marks[-1] else y), z + n[1] * push))
            rows.append(row)
        body = loft(rows); ix, iz = hx - thick, hz - thick
        inner = loft([[(x + 0.02 * self.wave(x * 2, y, z), y, z + 0.02 * self.wave(z * 2, x, y)) for x, z in outline([(-ix, -iz), (ix, -iz), (ix, iz), (-ix, iz)], 1.6, 0.05)] for y in (-0.35, top * 0.33, top * 0.66, top + 6)])
        body = body - inner
        for o in openings: body = body - self.hole(o, hx, hz, thick)
        nx = max(1, round(hx / 2.6))
        for i in range(nx):
            a, b = -hx - 1 + (0 if i == 0 else 1 + 2 * hx * i / nx), hx + 1 - (0 if i == nx - 1 else 1 + 2 * hx * (nx - 1 - i) / nx)
            for side, z0, z1 in (("north", -hz - 1, 0), ("south", 0, hz + 1)):
                cut = Manifold.cube((b - a, 200, z1 - z0)).translate((a, -100, z0)); self.add(body ^ cut, STONE, f"{name}-{side}-{i}")
        self.floor(ix, iz, floor or "soil")
        for o in openings: self.dress(o, hx, hz, thick)
        if quoins:
            for sx in (-1, 1):
                for sz in (-1, 1):
                    y, k = -0.25, int(self.r.integers(2))
                    while y < top - 0.3:
                        tall = self.r.uniform(0.24, 0.38); a, b = (0.62, 0.32) if k % 2 else (0.32, 0.62); a *= self.r.uniform(0.85, 1.15); b *= self.r.uniform(0.85, 1.15); out = 0.045 + batter * max(0, 1 - max(0, y) / top)
                        if self.r.random() > 0.1: x0, z0 = sx * (hx + out), sz * (hz + out); self.add(hull([(x0 - sx * a * u + self.j(0.015), y + 0.02 + (tall - 0.04) * v, z0 - sz * b * q + self.j(0.015)) for u in (0.0, 1) for v in (0, 1) for q in (0.0, 1)]), "dressed", f"quoin-{'e' if sx > 0 else 'w'}{'s' if sz > 0 else 'n'}")
                        y += tall; k += 1

    def floor(self, ix, iz, kind, y=0.06):
        n = 6; self.add(shell(n, n, lambda i, j: (-ix - 0.1 + (2 * ix + 0.2) * i / (n - 1), y + 0.02 * self.wave(i * 2.0, 3, j * 2.0), iz + 0.1 - (2 * iz + 0.2) * j / (n - 1)), lambda i, j: (-ix - 0.1 + (2 * ix + 0.2) * i / (n - 1), -0.6, iz + 0.1 - (2 * iz + 0.2) * j / (n - 1))), kind, "floor")

    def way(self, side): return {"front": ((1, 0), (0, 1)), "back": ((-1, 0), (0, -1)), "left": ((0, 1), (-1, 0)), "right": ((0, -1), (1, 0))}[side]
    def on(self, o, hx, hz): (ax, az), (nx, nz) = self.way(o["side"]); return ax * o["at"] + nx * hx, az * o["at"] + nz * hz
    def hole(self, o, hx, hz, thick):
        (ax, az), (nx, nz) = self.way(o["side"]); x, z = self.on(o, hx, hz); s = o.get("splay", 0.10); half = o["w"] / 2; p = []
        for d, g in ((0.6, 0), (-0.12, 0), (-thick - 0.5, s)):
            p.append([(x + ax * u * (half + g) + nx * d, y, z + az * u * (half + g) + nz * d) for u, y in ((-1, o["y"]), (1, o["y"]), (1, o["y"] + o["h"] + g * 0.4), (-1, o["y"] + o["h"] + g * 0.4))])
        return rings(p)
    def dress(self, o, hx, hz, thick, wood=False):
        (ax, az), (nx, nz) = self.way(o["side"]); x, z = self.on(o, hx, hz); half, y0, y1 = o["w"] / 2, o["y"], o["y"] + o["h"]
        q = lambda u, y, d: (x + ax * u + nx * d, y, z + az * u + nz * d); kind = o["kind"]; tag = f"{o['side']}-{kind}-{o['at']:.0f}"
        if not wood: self.add(bar(q(-half - 0.28 - self.r.uniform(0, 0.12), y1 + 0.09, -thick / 2 + 0.02), q(half + 0.28 + self.r.uniform(0, 0.12), y1 + 0.09, -thick / 2 + 0.02), thick + 0.02, 0.22, twist=self.j(0.02)), "timber" if self.r.random() < 0.6 else "dressed", tag + "-lintel")
        self.place(o.get("what", kind), tag, *q(0, y0, 0), (nx, nz), (o["w"] - (0 if kind == "slit" else 0.2), o["h"]))
        if kind == "slit": return
        d = -0.16 if thick > 0.3 else -thick / 2
        for u in (-1, 1): self.add(bar(q(u * (half - 0.04), y0 - 0.03, d), q(u * (half - 0.04), y1 + 0.03, d), 0.12, 0.10, up=(nx, 0, nz)), "timber", tag + "-frame")
        if kind == "window":
            self.add(bar(q(-half - 0.1, y0 - 0.05, -thick / 2 + 0.05), q(half + 0.1, y0 - 0.05, -thick / 2 + 0.05), thick + 0.16, 0.12), "dressed" if not wood else "timber", tag + "-sill")
            for u in (-1, 1):
                a = self.r.uniform(1.7, 2.6); hinge = np.array(q(u * (half + 0.02), 0, 0.09)); out = np.array([-ax * u * math.cos(a) + nx * math.sin(a), 0, -az * u * math.cos(a) + nz * math.sin(a)]); end = hinge + out * (half - 0.03)
                self.add(bar((hinge[0], (y0 + y1) / 2, hinge[2]), (end[0], (y0 + y1) / 2 - 0.01, end[2]), 0.06, y1 - y0 - 0.06), "timber", tag + "-shutter")
                for y in (y0 + 0.18, y1 - 0.18): self.add(bar((hinge[0] - nx * 0.32, y, hinge[2] - nz * 0.32), (hinge[0] + nx * 0.035 + out[0] * 0.02, y, hinge[2] + nz * 0.035 + out[2] * 0.02), 0.07, 0.07), "timber", tag + "-shutter")
        else:
            leaves = (-1, 1) if o["w"] > 1.5 else (1,)
            for u in leaves:
                a = self.r.uniform(0.9, 1.5) * (1 if o.get("open", True) else 0.02); wide = o["w"] / len(leaves) - 0.13; inward = 1 if len(leaves) == 2 else -1
                hinge = np.array(q(u * (half - 0.10), 0, d + (0.10 if inward > 0 else -0.10))); out = np.array([-ax * u * math.cos(a) + nx * inward * math.sin(a), 0, -az * u * math.cos(a) + nz * inward * math.sin(a)]); end = hinge + out * wide; mid = (y0 + y1) / 2 + 0.02
                leaf = [bar((hinge[0], mid, hinge[2]), (end[0], mid, end[2]), 0.07, y1 - y0 - 0.09)]
                back = np.cross(out, (0, 1, 0)) * 0.06
                leaf += [bar(hinge + out * 0.08 + back + (0, y, 0), end - out * 0.08 + back + (0, y, 0), 0.08, 0.14) for y in (y0 + 0.4, y1 - 0.4)]
                self.swing(leaf, (hinge[0], y0, hinge[2]), f"leaf/{tag}" + ("" if len(leaves) == 1 else "-a" if u < 0 else "-b"))

    def slope(self, x0, x1, eave, ridge, half, over, thick, kind, name, side, rows=None, sag=0.12, verge=0.0, holes=None, stops=None, fall=None):
        run = np.array([half + over, 0.0]); pitch = (ridge - eave) / half; slope = math.hypot(half + over, (half + over) * pitch); length = x1 - x0
        nrm = unit((0, 1, pitch)); wave = self.wave; thatch = kind == "thatch"
        parts = len(stops) - 1 if stops else max(1, round(length / 3.0)); per = max(3, 2 * round(length / parts / 1.6) + 1)
        if thatch: marks = [(v, 0.0) for v in np.linspace(0, 1, 7)]
        else:
            n = rows or max(5, round(slope / 0.36)); marks = []
            for k in range(n): marks += [(k / n, 0.075), ((k + 1) / n - 0.0015, 0.0)]
        def base(x, v):
            z = (half + over) * (1 - v); drop = (fall(x) if fall else sag * (1 - (2 * (x - x0) / length - 1) ** 2)) * (0.35 + 0.65 * v) + 0.035 * wave(x * 0.6, v * 3, side * 4)
            return np.array([x, ridge - z * pitch - drop, z * side])
        up = np.array([0, nrm[1], nrm[2] * side])
        for k in range(parts):
            a, b = (stops[k], stops[k + 1]) if stops else (x0 + length * k / parts, x0 + length * (k + 1) / parts)
            if holes and holes(k, parts, side): continue
            xs = np.linspace(a, b, per)
            def front(i, j):
                x, (v, lift) = xs[i], marks[j]
                if thatch:
                    e = min(1, min(x - x0, x1 - x) / 0.35 + 0.45) * min(1, v * slope / 0.45 + 0.5); t = thick * math.sqrt(max(0.05, e * (2 - e))) + 0.05 * wave(x * 0.8, v * 6, side)
                else: t = 0.09 + lift + 0.012 * wave(x * 3, v * 40, side)
                return base(x, v) + up * t
            back = lambda i, j: base(xs[i], marks[j][0])
            s = shell(per, len(marks), front, back); self.add(s, "roof", f"{name}-{'south' if side > 0 else 'north'}-{k}")
        return pitch

    def roof(self, hx, half, eave, ridge, kind="slate", over=0.45, verge=0.35, trusses=3, gauge=0.8, holes=None, bare=False, tie=True):
        thick = 0.34 if kind == "thatch" else 0.1; pitch = (ridge - eave) / half; r = self.r; run = lambda z: ridge - abs(z) * pitch; sag = 0.05 + 0.012 * hx
        n = max(2, trusses); seat = [float(v) for v in np.linspace(-hx + 0.3, hx - 0.3, n)]; slack = [r.uniform(0.6, 1.3) for _ in seat]
        def drop(x):
            t = (x - seat[0]) / (seat[-1] - seat[0]) * (n - 1); bay = min(n - 2, max(0, int(t))); t -= bay
            return sag * (0.35 * (1 - (x / (hx + verge)) ** 2) + (0.75 * slack[bay] * math.sin(math.pi * t) ** 2 if 0 < t < 1 else 0))
        stops = [-hx - verge] + (seat[1:-1] if n > 3 else [0.0] if n == 3 else []) + [hx + verge]
        if not bare:
            for side in (1, -1): self.slope(-hx - verge, hx + verge, eave, ridge, half, over, thick, kind, "roof", side, sag=sag, holes=holes, stops=stops, fall=drop)
            cap = [(x, ridge - drop(x) + thick * 0.75 + 0.02, 0) for x in np.linspace(-hx - verge + 0.03, hx + verge - 0.03, 2 * n + 3)]
            if not holes: self.add(rings([[(x, y + dy, dz) for dy, dz in (((-0.22, -0.34), (-0.22, 0.34), (0.05, 0.22), (0.14, 0.0), (0.05, -0.22)) if kind == "thatch" else ((-0.20, -0.22), (-0.20, 0.22), (0.0, 0.17), (0.09, 0.0), (0.0, -0.17)))] for x, y, _ in cap]), "roof", "ridge")
        for k, x in enumerate(seat):
            low = drop(x); t = f"truss-{k}"
            if tie: self.add(bar((x, eave - 0.10, -half + 0.12), (x, eave - 0.10, half - 0.12), 0.22, 0.24, bow=-0.03 if 0 < k < n - 1 else 0, steps=2), "timber", t)
            for s in (-1, 1):
                self.add(bar((x, eave - 0.06, s * (half - 0.18)), (x, ridge - low - 0.20, s * 0.02), 0.16, 0.20), "timber", t)
                if tie: self.add(bar((x, eave + 0.05, s * half * 0.12), (x, run(half * 0.5) - low * 0.8 - 0.28, s * half * 0.5), 0.12, 0.14), "timber", t)
            if tie: self.add(bar((x, eave, 0), (x, ridge - low - 0.15, 0), 0.17, 0.17, up=(1, 0, 0)), "timber", t)
        pts = sorted([-hx - verge * 0.7, hx + verge * 0.7] + seat + [(a + b) / 2 for a, b in zip(seat, seat[1:])])
        for z, w_, h_ in ((0, 0.16, 0.18), (half * 0.5, 0.15, 0.17), (-half * 0.5, 0.15, 0.17)):
            for a, b in zip(pts, pts[1:]): self.add(bar((a, run(z) - drop(a) * (0.35 + 0.65 * (1 - abs(z) / (half + over))) - 0.19, z), (b, run(z) - drop(b) * (0.35 + 0.65 * (1 - abs(z) / (half + over))) - 0.19, z), w_, h_), "timber", "purlin-" + ("ridge" if z == 0 else "south" if z > 0 else "north"))
        count = max(3, int(2 * hx / gauge)); ends = half + over * 0.75
        for k in range(count + 1):
            x = -hx + 2 * hx * k / count + self.j(0.05)
            for s in (-1, 1):
                self.add(bar((x, run(ends) - drop(x) * 0.42 - 0.05, s * ends), (x + self.j(0.03), run(0.02) - drop(x) - 0.05, s * 0.02), 0.09, 0.11, steps=1), "timber", f"rafter-{'south' if s > 0 else 'north'}-{k // 3}")
        if self.stack:
            cx, cz, a, b = self.stack; self.stack = None
            for x in (cx - a - 0.13, cx + a + 0.13):
                if abs(x) < hx:
                    for s in (-1, 1): self.add(bar((x, run(half * 0.9) - drop(x) * 0.4 - 0.10, s * half * 0.9), (x, run(0.02) - drop(x) - 0.10, s * 0.02), 0.12, 0.15), "timber", f"trimmer-{'south' if s > 0 else 'north'}")
            for z in (cz - b - 0.13, cz + b + 0.13): self.add(bar((max(-hx, cx - a - 0.18), run(z) - drop(cx) * 0.8 - 0.12, z), (cx + a + 0.18, run(z) - drop(cx) * 0.8 - 0.12, z), 0.12, 0.14), "timber", "trimmer-head")
            self.stack = (cx, cz, a, b)

    def gable(self, side, hx, half, eave, ridge, thick, openings=(), kind="stone", low=None, sag=0.0):
        s = 1 if side == "right" else -1; pitch = (ridge - eave) / half; low = eave - 0.25 if low is None else low; cols = sorted({-half, -half * 0.66, -half * 0.33, 0, half * 0.33, half * 0.66, half}); nv = 5
        top = lambda z: max(low + 0.3, ridge - abs(z) * pitch - 0.02)
        face = lambda d: (lambda i, j: (s * (hx - d) + 0.03 * self.wave(d, j, cols[i]), low + (top(cols[i]) - low) * j / (nv - 1), cols[i] * (1 if s < 0 else -1)))
        g = shell(len(cols), nv, face(0.0), face(thick))
        for o in openings: g = g - self.hole(o, hx, half, thick)
        self.add(g, STONE, f"gable-{side}")
        for o in openings: self.dress(o, hx, half, thick)

    def boards(self, side, hx, hz, low, top, openings=(), ridge=None, eave=None, half=None, step=0.27, name=""):
        (ax, az), (nx, nz) = self.way(side); long = (hx if side in ("front", "back") else hz) - 0.025; x0, z0 = nx * hx, nz * hz; thick = 0.08; line = []; u = -long
        while u < long - 0.05:
            wide = min(step * self.r.uniform(0.8, 1.2), long - u)
            if long - u - wide < 0.12: wide = long - u
            lift = self.r.uniform(0.0, 0.03); line += [(u, lift), (u + wide - 0.05, lift), (u + wide - 0.045, lift + 0.05), (u + wide, lift + 0.05)]; u += wide
        height = ridge + 0.1 if ridge else top; ring = lambda y: [(x0 + ax * a + nx * d, y, z0 + az * a + nz * d) for a, d in line] + [(x0 + ax * a - nx * thick, y, z0 + az * a - nz * thick) for a in (long, -long)]
        s = loft([ring(low), ring(height)])
        if ridge:
            pitch = (ridge - eave) / half
            for k in (-1, 1): n = unit((0, -1, -k * pitch)); s = s.trim_by_plane(tuple(n), float(n @ np.array([0, ridge - 0.02, 0])))
        for o in openings: s = s - self.hole(o, hx, hz, 0.1)
        parts = max(1, round(2 * long / 2.8))
        for k in range(parts):
            a, b = -long - 0.5 + (0.5 + 2 * long * k / parts if k else 0), long + 0.5 - (0.5 + 2 * long * (parts - 1 - k) / parts if k < parts - 1 else 0); c = Manifold.cube((b - a, 60, 4)).translate((a, -20, -2))
            m = np.array([[ax, 0, nx, x0], [0, 1, 0, 0], [az, 0, nz, z0]], float)
            if np.linalg.det(m[:, :3]) < 0: c = Manifold.cube((b - a, 60, 4)).translate((-b, -20, -2)); m = np.array([[-ax, 0, nx, x0], [0, 1, 0, 0], [-az, 0, nz, z0]], float)
            self.add(s ^ c.transform(m), "timber", f"boards{name}-{side}-{k}")
        for o in openings: self.dress(o, hx, hz, 0.1, True)

    def posts(self, hx, hz, low, top, nx, nz, braces=True, name="frame"):
        spots = [(x, z) for x in np.linspace(-hx, hx, nx) for z in (-hz, hz)] + [(x, z) for x in (-hx, hx) for z in np.linspace(-hz, hz, nz)[1:-1]]
        for k, (x, z) in enumerate(spots): self.add(bar((x, low, z), (x + self.j(0.02), top, z + self.j(0.02)), 0.22, 0.22, up=(1, 0, 0)), "timber", f"{name}-post-{k}")
        for z in (-hz, hz):
            self.add(bar((-hx - 0.12, top, z), (hx + 0.12, top, z), 0.24, 0.24, bow=-0.03, steps=3), "timber", f"{name}-plate")
            if braces:
                for x, d in ((-hx, 1), (hx, -1)): self.add(bar((x, top - 1.1, z), (x + d * 1.05, top - 0.05, z), 0.13, 0.16), "timber", f"{name}-brace")
        for x in (-hx, hx): self.add(bar((x, top, -hz), (x, top, hz), 0.24, 0.24), "timber", f"{name}-plate")

    def sill(self, a, b, y): self.add(bar((a[0], y, a[1]), (b[0], y, b[1]), 0.26, 0.24), "timber", "sill")

    def chimney(self, x, z, wide, deep, low, top, mouth, name="chimney"):
        rows = []; w_ = wide; d_ = deep; marks = [(low, 1.0), (1.55, 1.0), (2.3, 0.72), (top - 0.45, 0.60), (top - 0.42, 0.74), (top - 0.24, 0.74), (top - 0.22, 0.62), (top, 0.60)]
        for y, k in marks:
            row = []
            for u, v in outline([(-w_ / 2, -d_ / 2), (w_ / 2, -d_ / 2), (w_ / 2, d_ / 2), (-w_ / 2, d_ / 2)], 0.7, 0.08): row.append((x + u * k * (1 + 0.03 * self.wave(u * 3, y, v * 3)), y + 0.02 * self.wave(u, 5, v), z + v * max(k, 0.72) * (1 + 0.03 * self.wave(v * 3, y, u))))
            rows.append(row)
        body = loft(rows); fx, fz = mouth; self.bores.append((box((x, z), 0.30, 0.26, 0.6, top + 2.5), name + "-flue")); inside = rings([[(x + u, y, z + v) for u, v in ((-a, -b), (a, -b), (a, b), (-a, b))] for y, a, b in ((0.1, 0.36, 0.22), (1.4, 0.30, 0.2), (2.4, 0.17, 0.15), (top + 0.3, 0.15, 0.13))])
        half = wide * 0.34 if fz else deep * 0.34; reach = (deep if fz else wide) / 2 + 0.4
        opening = Manifold.cube((2 * half if fz else reach, 1.05, reach if fz else 2 * half)).translate((x - half if fz else min(x, x + fx * reach), 0.1, min(z, z + fz * reach) if fz else z - half))
        self.add(body - inside - opening, STONE, name); self.place("hearth", name, x + fx * 0.3, 0.1, z + fz * 0.3, mouth, (2 * half, 1.05)); self.place("flue", name, x, top, z, (0, 0), (0.3, 0.26))
        a = 0.45 + (deep if fz else wide) / 2; self.add(box((x + fx * a, z + fz * a), 2 * half + 0.5 if fz else 0.8, 0.8 if fz else 2 * half + 0.5, -0.4, 0.13), "paving", name + "-stone")

    def table(self, x, z, long, turn=0.0, y=0.05, name="table"):
        c, s = math.cos(turn), math.sin(turn); q = lambda u, v, h: (x + u * c + v * s, y + h, z - u * s + v * c)
        self.add(bar(q(-long / 2, 0, 0.74), q(long / 2, 0, 0.74), 0.72, 0.07), "timber", name)
        for u in (-1, 1):
            for v in (-1, 1): self.add(bar(q(u * (long / 2 - 0.15), v * 0.26, -0.05), q(u * (long / 2 - 0.18), v * 0.22, 0.72), 0.08, 0.08, up=(1, 0, 0)), "timber", name)
        for v in (-0.68, 0.68):
            self.add(bar(q(-long / 2 + 0.1, v, 0.42), q(long / 2 - 0.1, v, 0.42), 0.26, 0.07), "timber", name + "-bench")
            for u in (-1, 1): self.add(bar(q(u * (long / 2 - 0.3), v, -0.05), q(u * (long / 2 - 0.3), v, 0.4), 0.2, 0.07, up=(1, 0, 0)), "timber", name + "-bench")
    def bed(self, x, z, along, y=0.05, name="bed"):
        a, b = (1.95, 0.85) if along == "x" else (0.85, 1.95); self.add(box((x, z), a, b, y + 0.2, y + 0.42), "timber", name); self.add(self.lump(x, y + 0.40, z, a / 2 - 0.08, 0.14, b / 2 - 0.08), "soil", name)
        for u in (-1, 1):
            for v in (-1, 1): self.add(box((x + u * (a / 2 - 0.04), z + v * (b / 2 - 0.04)), 0.09, 0.09, y - 0.06, y + (0.8 if (u if along == "x" else v) < 0 else 0.5)), "timber", name)
    def cask(self, x, y, z, r=0.34, tall=0.9, name="cask"):
        self.add(loft([[(x + math.cos(TAU * k / 12) * r * g, y + tall * t, z + math.sin(TAU * k / 12) * r * g) for k in range(12)] for t, g in ((-0.04, 0.82), (0.25, 0.97), (0.5, 1.02), (0.75, 0.97), (1, 0.82))]), "timber", name)
    def lump(self, x, y, z, rx, ry, rz, n=11, sink=0.15):
        wv = self.wave; rows = []
        for t, h in ((1.0, -sink), (0.99, 0.0), (0.9, 0.42), (0.66, 0.78), (0.3, 0.97)):
            rows.append([(x + math.cos(TAU * k / n) * rx * t * (1 + 0.13 * wv(math.cos(TAU * k / n) * 2 + x, h, math.sin(TAU * k / n) * 2 + z)), y + (h * ry if h > 0 else h) * (1 + 0.08 * wv(k, h * 3, z)), z + math.sin(TAU * k / n) * rz * t * (1 + 0.13 * wv(math.sin(TAU * k / n) * 2 + z, h, x)))for k in range(n)])
        return loft(rows)
    def ladder(self, a, b, side, name="ladder"):
        a, b, side = np.array(a, float), np.array(b, float), unit(side); n = int(np.linalg.norm(b - a) / 0.3)
        for k in (-0.22, 0.22): self.add(pole(a + side * k, b + side * k, 0.045, 0.04, 6, steps=1), "timber", name)
        for k in range(1, n): p = a + (b - a) * k / n; self.add(pole(p - side * 0.24, p + side * 0.24, 0.032, 0.032, 5, steps=1), "timber", name)
        self.place("ladder", name, a[0], a[1], a[2], (b[0] - a[0], b[2] - a[2]), (0.44, float(np.linalg.norm(b - a))))
    def loft_floor(self, x0, x1, z0, z1, y, name="loft", hole=None):
        s = box(((x0 + x1) / 2, (z0 + z1) / 2), x1 - x0, z1 - z0, y, y + 0.07)
        if hole: s = s - box((hole[0], hole[1]), hole[2], hole[3], y - 1, y + 1)
        self.add(s, "timber", name)
        for k, x in enumerate(np.linspace(x0 + 0.15, x1 - 0.15, max(2, round((x1 - x0) / 0.95)))): self.add(bar((x, y - 0.08, z0 - 0.12), (x, y - 0.08, z1 + 0.12), 0.15, 0.17), "timber", f"{name}-joist-{k}")
    def step(self, x, z, wide, deep, y, name="step", turn=0.0): self.add(prism([(x + u, z + v) for u, v in outline([(-wide / 2, -deep / 2), (wide / 2, -deep / 2), (wide / 2, deep / 2), (-wide / 2, deep / 2)], 0.6, 0.07)], self.foot((x, z)), lambda a, b: y - 0.03 * math.exp(-((a - x) / wide * 3) ** 2) + 0.008 * self.wave(a * 3, 0, b * 3)), dict(side="dressed", top="step"), name)

def opening(kind, side, at, y, w, h, **k): return dict(kind=kind, side=side, at=at, y=y, w=w, h=h, **k)

def barn(w, b):
    h = House(w, b["at"], b["turn"], b["level"], "farm/0", "Great barn"); hx, hz, base, eave, ridge = 8.7, 4.2, 0.55, 3.8, 8.6
    foot = h.foot((hx, hz), (-hx, hz), (hx, -hz), (-hx, -hz))
    doors = [opening("door", "front", 0, 0.05, 3.2, 3.15), opening("door", "back", 0, 0.05, 2.2, 2.45)]
    ring = loft([[(x + 0.03 * h.wave(x, y, z), y, z + 0.03 * h.wave(z, y, x)) for x, z in outline([(-hx - 0.22, -hz - 0.22), (hx + 0.22, -hz - 0.22), (hx + 0.22, hz + 0.22), (-hx - 0.22, hz + 0.22)], 1.4)] for y in (foot, -0.1, 0.25, base)]) - box((0, 0), 2 * hx - 0.5, 2 * hz - 0.5, -0.35, 3)
    for o in doors: ring = ring - h.hole(o, hx + 0.22, hz + 0.22, 0.5)
    for k, (a, c) in enumerate(((-10, -3), (-3, 3), (3, 10))):
        for n, z in (("north", -10), ("south", 0)): h.add(ring ^ Manifold.cube((c - a, 100, 10)).translate((a, -50, z)), FOOT, f"plinth-{n}-{k}")
    h.floor(hx - 0.25, hz - 0.25, "soil", 0.04)
    for k in range(7): x = -1.5 + k * 0.5; h.add(bar((x, 0.075, -hz + 0.1), (x, 0.075, hz - 0.1), 0.47, 0.07), "timber", "threshing-floor")
    for z, g in ((hz, 1.7), (-hz, 1.2)):
        h.sill((-hx - 0.1, z), (-g, z), base + 0.1); h.sill((g, z), (hx + 0.1, z), base + 0.1)
    for x in (-hx, hx): h.sill((x, -hz), (x, hz), base + 0.1)
    xs = np.linspace(-hx, hx, 6)
    for k, x in enumerate(xs):
        for z in (-hz, hz):
            h.add(bar((x, base, z), (x, eave, z), 0.25, 0.25, up=(1, 0, 0)), "timber", f"post-wall-{k}")
            if 0 < k < 5:
                s = 1 if z > 0 else -1; a = s * 1.95; h.add(box((x, a), 0.5, 0.46, -0.5, 0.24), "dressed", f"pad-{k}"); h.add(bar((x, 0.2, a), (x, eave + 0.9, a), 0.25, 0.25, up=(1, 0, 0)), "timber", f"post-aisle-{k}")
                for d in (-1, 1): h.add(bar((x, 2.4, a), (x, eave - 0.05, a + d * 1.1), 0.12, 0.15), "timber", f"brace-{k}")
    for z in (-hz, hz): h.add(bar((-hx - 0.12, eave, z), (hx + 0.12, eave, z), 0.24, 0.24, bow=-0.05, steps=4), "timber", "plate")
    for z, g, y in ((hz, 1.7, 3.3), (-hz, 1.2, 2.6)):
        for s in (-1, 1): h.add(bar((s * g, base, z), (s * g, eave, z), 0.2, 0.2, up=(1, 0, 0)), "timber", "post-door")
        h.add(bar((-g, y, z), (g, y, z), 0.2, 0.2), "timber", "post-door")
    for x in (-hx, hx):
        for z in (-1.6, 1.6): h.add(bar((x, base, z), (x, 6.0, z), 0.2, 0.2, up=(1, 0, 0)), "timber", "post-gable")
        h.add(bar((x, eave, -hz), (x, eave, hz), 0.24, 0.24), "timber", "plate")
    h.roof(hx, hz + 0.1, eave, ridge, "thatch", 0.55, 0.42, 6, 0.75)
    vents = [opening("slit", "front", a, 2.0, 0.16, 0.8) for a in (-7.2, -5.1, -3.2, 3.4)]
    h.boards("front", hx + 0.14, hz + 0.14, base - 0.08, eave + 0.05, [doors[0]] + vents); h.boards("back", hx + 0.14, hz + 0.14, base - 0.08, eave + 0.05, [doors[1]] + [opening("slit", "back", a, 2.0, 0.16, 0.8) for a in (-7.2, -3.2, 2.4)])
    h.boards("left", hx + 0.14, hz + 0.14, base - 0.08, eave, [opening("slit", "left", a, 2.0, 0.16, 0.8) for a in (-2.4, 0.2, 2.6)], ridge, eave, hz + 0.1); h.boards("right", hx + 0.14, hz + 0.14, base - 0.08, eave, [opening("window", "right", 0, 4.3, 1.1, 1.2)], ridge, eave, hz + 0.1)
    h.loft_floor(xs[4], hx - 0.1, -hz + 0.12, hz - 0.12, 2.75); h.add(bar((xs[4], 2.58, -hz), (xs[4], 2.58, hz), 0.2, 0.22), "timber", "loft"); h.ladder((xs[4] - 0.9, 0, 0.6), (xs[4] - 0.08, 3.7, 0.6), (0, 0, 1))
    for k in range(5): h.add(h.lump(-6.8 + 0.8 * k + h.j(0.2), 0, h.j(1.9), 1.5, 1.5 + h.r.uniform(0, 0.9), 1.5), "soil", f"hay-{k}")
    for k in range(2): h.add(h.lump(6.4 + k, 2.8, -2.2 + 1.8 * k, 1.0, 0.8, 1.1), "soil", f"hay-loft-{k}")
    for k in range(3): h.cask(4.2 + 0.8 * k, 0, 3.3, name=f"cask-{k}")
    for z in (-2.9, -1.3):
        h.add(bar((3.8, 0.50, z), (8.2, 0.50, z), 0.08, 1.05), "timber", "stall")
        for x in (3.8, 6.0, 8.2): h.add(bar((x, -0.3, z), (x + h.j(0.02), 1.3 + h.j(0.08), z), 0.15, 0.15, up=(1, 0, 0)), "timber", "stall")
    h.add(prism(rect((6.0, -3.6), 4.2, 0.5), 0.0, 0.62) - prism(rect((6.0, -3.6), 4.0, 0.34), 0.2, 1), "timber", "manger")
    for k in (0, 1): h.step(0, hz + 0.45 + 0.36 * k, 3.5 - 0.2 * k, 0.5, 0.02 - 0.12 * k, f"ramp-{k}")
    h.close()

def plaster_house(w, b):
    h = House(w, b["at"], b["turn"], b["level"], "farm/3", "Farmhouse"); hx, hz, t, eave, ridge = 5.8, 3.3, 0.62, 2.8, 6.6
    holes = [opening("door", "front", 0, 0.08, 1.05, 1.98), opening("window", "front", -3.6, 0.95, 0.8, 0.85), opening("window", "front", -1.8, 1.0, 0.75, 0.8), opening("window", "front", 2.9, 0.92, 0.85, 0.9), opening("door", "back", -1.5, 0.08, 1.07, 1.92), opening("window", "back", 3.3, 1.0, 0.7, 0.8), opening("window", "back", -4.1, 1.05, 0.7, 0.75), opening("slit", "right", 1.2, 1.9, 0.18, 0.55)]
    h.shellwall(hx, hz, t, eave, holes, floor="paving")
    for side in ("left", "right"): h.gable(side, hx - 0.02, hz - 0.02, eave, ridge, t, [opening("window", side, 0.9 if side == "left" else 0.2, 3.45, 0.62, 0.7)])
    h.flue(-hx + 1.02, 0.1, 1.0, 1.9); h.roof(hx - 0.25, hz - 0.1, eave, ridge, "thatch", 0.52, 0.62, 4, 0.8)
    h.chimney(-hx + 1.02, 0.1, 1.0, 1.9, -0.3, ridge + 0.95, (1, 0))
    h.loft_floor(-hx + 1.4, 1.4, -hz + t, hz - t, 2.45, hole=(0.5, 1.9, 0.9, 1.0)); h.ladder((0.5, 0.05, 0.75), (0.5, 3.4, 1.75), (1, 0, 0))
    h.add(box((1.5, 0), 0.10, 2 * (hz - t) + 0.1, 0.0, 2.6) - box((1.5, 1.2), 0.5, 0.85, 0.07, 1.95), "timber", "partition"); h.place("door", "inner", 1.5, 0.07, 1.2, (1, 0), (0.85, 1.88))
    h.table(-2.3, -1.4, 2.1, 0.07); h.bed(4.2, -2.0, "x", name="bed-0"); h.bed(4.2, 2.1, "x", name="bed-1"); h.cask(2.0, 0, -2.2, 0.3, 0.8); h.cask(-0.6, 0, -2.3, 0.26, 0.7, "cask-1")
    h.add(box((2.3, 2.3), 1.1, 0.5, 0.0, 1.0), "timber", "chest")
    h.step(0, hz + 0.36, 1.6, 0.7, 0.05); h.step(1.5, -hz - 0.34, 1.4, 0.6, 0.04, "step-back")
    for x in (2.3, 3.9): h.add(box((x, hz + 0.42), 0.3, 0.32, h.foot((x, hz + 0.4)), 0.42), "dressed", "bench")
    h.add(bar((1.95, 0.47, hz + 0.42), (4.25, 0.47, hz + 0.42), 0.4, 0.1), "dressed", "bench")
    dovecote(h); well(h, 5.56, 4.63); h.close()

def descend(h, x, z, way, sill, name, start=0.3, wide=1.1):
    tread, k, low = sill, 0, lambda d: float(np.median([h.ground(x + u, z + way * (d + v)) for u in (-0.3, 0, 0.3) for v in (-0.12, 0.12)]))
    while k < 6:
        d = start + 0.36 * k; drop = tread - min(low(d + 0.25), low(d + 0.6))
        if drop < 0.24: return
        tread -= min(0.2, drop / 2); h.step(x + h.j(0.03), z + way * d, wide, 0.46, tread, f"{name}-{k}"); k += 1

def dovecote(h):
    x, z = -9.0, 4.4; foot = h.foot((x, z)); y = h.ground(x, z); body = loft([[(x + math.cos(TAU * k / 14) * r * (1 + 0.012 * h.wave(k, yy, 3)), yy, z + math.sin(TAU * k / 14) * r * (1 + 0.012 * h.wave(k, yy, 3))) for k in range(14)] for yy, r in ((foot, 1.75), (y + 0.3, 1.7), (y + 1.8, 1.6), (y + 3.3, 1.52))])
    body = body - round_((x, z), 1.05, y + 0.05, y + 9, sides=12) - Manifold.cube((0.75, 1.9, 2.5)).translate((x - 0.375, y + 0.05, z + 0.4))
    h.add(body, STONE, "dovecote-wall"); h.place("door", "dovecote", x, y + 0.05, z + 1.7, (0, 1), (0.75, 1.9)); descend(h, x, z + 1.7, 1, y + 0.05, "dovecote-step")
    cone = loft([[(x + math.cos(TAU * k / 14) * r, yy, z + math.sin(TAU * k / 14) * r) for k in range(14)] for yy, r in ((y + 3.15, 1.95), (y + 3.28, 1.95), (y + 3.95, 1.3), (y + 3.99, 1.36), (y + 4.6, 0.55), (y + 4.63, 0.6), (y + 4.75, 0.42))]) - round_((x, z), 0.26, y + 4.3, y + 6, sides=8)
    cone = cone - loft([[(x + math.cos(TAU * k / 14) * r, yy, z + math.sin(TAU * k / 14) * r) for k in range(14)] for yy, r in ((y + 3.0, 1.45), (y + 3.3, 1.4), (y + 4.5, 0.3))]); h.add(cone, "roof", "dovecote-roof")
    for k in range(4): a = TAU * k / 4 + 0.4; h.add(bar((x + math.cos(a) * 0.4, y + 4.65, z + math.sin(a) * 0.4), (x + math.cos(a) * 0.4, y + 5.05, z + math.sin(a) * 0.4), 0.08, 0.08, up=(1, 0, 0)), "timber", "dovecote-roof")
    h.add(loft([[(x + math.cos(TAU * k / 8) * r, yy, z + math.sin(TAU * k / 8) * r) for k in range(8)] for yy, r in ((y + 5.0, 0.62), (y + 5.08, 0.62), (y + 5.45, 0.06))]), "roof", "dovecote-roof")

def well(h, x, z, name="well"):
    y = h.ground(x, z); foot = y - 3.4; ring = loft([[(x + math.cos(TAU * k / 12) * r * (1 + 0.02 * h.wave(k, yy, 1)), yy, z + math.sin(TAU * k / 12) * r * (1 + 0.02 * h.wave(k, yy, 1))) for k in range(12)] for yy, r in ((foot, 0.95), (y + 0.1, 0.95), (y + 0.8, 0.88))]) - round_((x, z), 0.58, foot + 0.4, y + 3, sides=12)
    h.add(ring, dict(side="dressed", top="wall_top"), name); h.dig(round_((x, z), 0.58, foot + 0.4, y + 0.5, sides=12), "cut", name + "-shaft"); h.place("well", name, x, y + 0.8, z, (0, 0), (1.16, 3))
    for s in (-1, 1): h.add(bar((x + s * 0.78, y + 0.5, z), (x + s * 0.76, y + 2.1, z), 0.12, 0.12, up=(1, 0, 0)), "timber", name + "-frame")
    h.add(pole((x - 0.95, y + 1.55, z), (x + 1.05, y + 1.55, z), 0.09, 0.09, 8), "timber", name + "-windlass"); h.add(bar((x + 1.02, y + 1.55, z), (x + 1.02, y + 1.2, z + 0.1), 0.06, 0.06, up=(1, 0, 0)), "timber", name + "-windlass"); h.add(bar((x - 1.0, y + 2.1, z), (x + 1.0, y + 2.1, z), 0.12, 0.12), "timber", name + "-frame")

def logs(h, hx, hz, base, eave, ridge, holes, r=0.135):
    step, over = r * 1.86, 0.32; pitch = (ridge - eave) / hz
    for side, long, off in (("front", hx, 0), ("back", hx, 0), ("left", hz, 0.5), ("right", hz, 0.5)):
        (ax, az), (nx, nz) = h.way(side); k = 0; cuts = [h.hole(o, hx, hz, 0.32) for o in holes if o["side"] == side]; cuts = Manifold.batch_boolean([c.translate((nx * 0.15, 0, nz * 0.15)) for c in cuts], m3.OpType.Add) if cuts else None
        while True:
            y = base + r + (k + off) * step
            if y > (ridge - 0.45 if off else eave - 0.16): break
            reach = long + over + h.j(0.09)
            if off: reach = min(reach, long - (y + r - eave) / pitch - 0.06)
            if reach < 0.4: break
            a, b = -reach, reach + (h.j(0.07) if y < eave else 0); ra, rb = (r * 1.06, r * 0.95) if k % 2 else (r * 0.95, r * 1.06); p = lambda u: (nx * hx + ax * u, y, nz * hz + az * u)
            s = pole(p(a), p(b), ra, rb, 7, steps=1, wave=h.wave, skew=(h.j(0.045), h.j(0.045)))
            if cuts: s = s - cuts
            h.add(s, "timber", f"log-{side}-{k}"); k += 1
    for o in holes: h.dress(o, hx + 0.12, hz + 0.12, 0.26, True)

def cabin(w, b, piece, name, hut):
    h = House(w, b["at"], b["turn"], b["level"], piece, name); hx, hz = b["size"][0] / 2 - 0.35, b["size"][1] / 2 - 0.35; base, eave, ridge = 0.32, 2.75 if hut else 2.6, 4.95 if hut else 4.85; foot = h.foot((hx, hz), (-hx, hz), (hx, -hz), (-hx, -hz))
    plinth = loft([[(x + 0.05 * h.wave(x, y, z), y + (0.03 * h.wave(x * 2, 1, z * 2) if y > 0 else 0), z + 0.05 * h.wave(z, y, x)) for x, z in outline([(-hx - 0.2, -hz - 0.2), (hx + 0.2, -hz - 0.2), (hx + 0.2, hz + 0.2), (-hx - 0.2, hz + 0.2)], 0.8)] for y in (foot, -0.1, base)]); h.add(plinth, FOOT, "plinth")
    holes = [opening("door", "front", -0.1, base + 0.02, 1.07, 1.85)]
    holes += [opening("slit", "front", 1.7, 1.35, 0.6, 0.22), opening("slit", "back", -0.7, 1.35, 0.6, 0.22), opening("door", "back", 1.45, base + 0.34, 1.07, 1.45), opening("slit", "left", 0, 1.35, 0.6, 0.22), opening("slit", "right", 0, 1.35, 0.6, 0.22)] if hut else [opening("window", "front", -2.7, 1.15, 0.72, 0.75), opening("window", "front", 2.6, 1.15, 0.72, 0.75), opening("window", "back", 1.7, 1.15, 0.7, 0.72), opening("slit", "back", -1.9, 1.35, 0.6, 0.22), opening("slit", "right", 0.9, 1.35, 0.6, 0.22)]
    logs(h, hx, hz, base, eave, ridge, holes)
    if hut: h.flue(-hx + 0.62, 0.7, 0.9, 1.1)
    h.roof(hx, hz, eave, ridge, "shake", 0.28 if hut else 0.5, 0.45, 2 if hut else 3, 0.85, tie=not hut)
    h.add(box((0, 0), 2 * hx - 0.2, 2 * hz - 0.2, base - 0.1, base + 0.05), "timber", "floor"); y = base + 0.05
    if hut:
        h.table(1.0, 0.35, 1.1, 0.1, y); h.bed(1.3, -1.3, "x", y); h.step(-1.45, -hz + 0.5, 1.1, 0.5, base + 0.2, "back-inner-step"); h.cask(2.0, y, 1.3, 0.28, 0.7); h.chimney(-hx + 0.62, 0.7, 0.9, 1.1, base - 0.1, ridge + 0.5, (1, 0)); h.ladder((1.8, h.ground(1.8, hz + 1.3), hz + 1.25), (1.8, eave + 0.7, hz + 0.18), (1, 0, 0))
        platform(h, 5.2, 0.5)
    else:
        h.chimney(-hx - 0.50, 0.1, 0.95, 1.6, foot, ridge + 0.75, (1, 0)); h.table(0.6, 0.6, 1.7, 0.1, y); h.bed(hx - 0.7, -hz + 1.25, "z", y); h.bed(hx - 1.9, -hz + 1.25, "z", y, "bed-1"); h.cask(hx - 0.6, y, hz - 0.65); sawpit(h, 7.4, -3.4)
    h.skim(-0.75, 0.55, hz + 0.6, hz + 4.6, 0.07, "soil", "path"); 
    if hut: [h.step(-0.1, hz + 2.35 + 0.4 * k, 1.3, 0.48, -0.32 - 0.25 * k, f"path-step-{k}") for k in range(6)]; descend(h, -1.45, -hz, -1, base + 0.2, "back-path-step", 1.35)
    h.step(-0.1, hz + 0.55, 1.3, 0.5, 0.15); stack(h, 1.45 if hut else -hx * 0.4, -hz - 0.72, 1.8 if hut else 3.2)
    x, z = hx + 1.6, hz; g = h.ground(x, z); h.add(pole((x, g - 0.4, z), (x, g + 0.5, z), 0.3, 0.26, 9, wave=h.wave), "timber", "block"); h.close()

def platform(h, x, z):
    g = h.ground(x, z); top = g + 3.1
    for u in (-0.9, 0.9):
        for v in (-0.8, 0.8): h.add(pole((x + u * 1.25, h.foot((x + u * 1.25, z + v * 1.25)) + 2, z + v * 1.25), (x + u * 0.9, top + 1.0, z + v * 0.9), 0.1, 0.08, 7), "timber", "lookout")
    h.add(box((x, z), 2.1, 1.9, top - 0.08, top), "timber", "lookout")
    for v in (-0.8, 0.8): h.add(bar((x - 1.1, top - 0.12, z + v * 0.95), (x + 1.1, top - 0.12, z + v * 0.95), 0.12, 0.14), "timber", "lookout"); h.add(bar((x - 0.95, top + 0.9, z + v * 0.92), (x + 0.95, top + 0.9, z + v * 0.92), 0.08, 0.08), "timber", "lookout"); h.add(bar((x - 1.05, g + 0.5, z + v * 1.2), (x + 0.95, top - 0.4, z + v * 0.95), 0.08, 0.1), "timber", "lookout")
    low = min(h.ground(x - 0.2 + u, z + 1.95) for u in (-0.22, 0.22)) - 0.12; h.ladder((x - 0.2, low, z + 1.95), (x - 0.2, top + 0.7, z + 0.97 - 0.7 * 0.98 / (top - low)), (1, 0, 0), "lookout-ladder")

def stack(h, x, z, long, name="woodpile"):
    g = min(h.ground(x + u, z + v) for u in (-long / 2, 0, long / 2) for v in (-0.25, 0, 0.25)); n = int(long / 0.24)
    for row in range(4):
        for k in range(n - (row % 2)):
            if row == 3 and h.r.random() < 0.4: continue
            u = -long / 2 + (k + 0.5 + (row % 2) * 0.5) * long / n; v = g + 0.05 + row * 0.155; b = h.r.uniform(0.125, 0.14); h.add(pole((x + u + h.j(0.012), v, z - 0.25 + h.j(0.05)), (x + u + h.j(0.012), v + h.j(0.01), z + 0.25 + h.j(0.05)), b, b * h.r.uniform(0.92, 1.03), 6, steps=1), "timber", name)

def sawpit(h, x, z):
    g = h.ground(x, z); h.dig(prism(rect((x, z), 3.6, 0.9), g - 1.5, g + 2), "soil", "sawpit")
    for u in (-1.2, 1.3): h.add(pole((x + u, g + 0.10, z - 1.1), (x + u, g + 0.10, z + 1.1), 0.13, 0.12, 8), "timber", "sawpit-bearer")
    h.add(pole((x - 2.7, g + 0.45, z + 0.05), (x + 3.0, g + 0.44, z), 0.27, 0.22, 9, steps=3, wave=h.wave), "timber", "sawpit-log")
    for k in range(3): h.add(pole((x - 2.2 + h.j(0.2), g + 0.16 + (0.3 if k == 2 else 0), z - 2.0 - (k % 2) * 0.42 - (0.2 if k == 2 else 0)), (x + 2.6 + h.j(0.4), g + 0.16 + (0.3 if k == 2 else 0), z - 2.0 - (k % 2) * 0.42 - (0.2 if k == 2 else 0)), 0.23, 0.18, 8, steps=2, wave=h.wave), "timber", f"sawpit-pile-{k}")

def storey(h, hx, hz, floor, eave, ridge, holes, nx):
    h.posts(hx - 0.08, hz - 0.08, floor, eave - 0.2, nx, 4)
    for z in (-hz + 0.08, hz - 0.08): h.sill((-hx, z), (hx, z), floor - 0.02)
    for x in (-hx + 0.08, hx - 0.08): h.sill((x, -hz), (x, hz), floor - 0.02)
    for side in ("front", "back"): h.boards(side, hx + 0.1, hz + 0.1, floor - 0.12, eave - 0.24, [o for o in holes if o["side"] == side])
    for side in ("left", "right"): h.boards(side, hx + 0.1, hz + 0.1, floor - 0.12, eave, [o for o in holes if o["side"] == side], ridge, eave, hz + 0.02)

def facing(h, r, at, long, bottom, top, name, wide=(0.45, 0.95), tall=(0.26, 0.42), kind="wall_face", keep=None, out=(0.015, 0.05)):
    us = np.linspace(0, long, max(3, int(long / 0.4))); low, high = min(bottom(u) for u in us), max(top(u) for u in us); y = low; k = 0
    while y < high - 0.05:
        step = r.uniform(*tall); u = 0.0; k += 1; first = True
        while u < long - 0.08:
            l = r.uniform(*wide) * (0.55 if first and k % 2 else 1.0); first = False; v = long if long - u - l < wide[0] * 0.6 else u + l; m = (u + v) / 2; tops = [min(y + step, top(q)) for q in (u, v)]
            if y + step > bottom(m) and min(tops) > y + 0.1 and (keep is None or keep(u, v, y, y + step)):
                rise = r.uniform(*out); pts = []
                for q, t, e in ((u, tops[0], 1), (v, tops[1], -1)):
                    for yy, f in ((y, 1), (t, -1)): c, n = at(q + e * 0.008, yy + f * 0.007); d, _ = at(q + e * r.uniform(0.02, 0.04), yy + f * r.uniform(0.015, 0.035)); pts += [c - n * 0.11, d + n * (rise + r.uniform(-0.01, 0.012))]
                h.add(hull(pts), kind, f"{name}-{int(m // 6)}")
            u = v
        y += step

def millbank(h, hx, hz):
    r = h.r; gr = h.ground
    if gr(-hx - 0.9, 0) < 1.2: return
    crest = lambda x: gr(x, hz - 0.7) + 0.3; west = -hx - 1.4
    while west > -hx - 4.0 and crest(west) - 0.3 > gr(west, hz + 0.9) + 0.35: west -= 0.2
    west -= 1.1; yard = lambda x: min(gr(x, hz + e) for e in (-0.5, 0, 0.5)); top = lambda x: yard(x) - 0.3 + (max(crest(x), yard(x) + 0.1) - yard(x) + 0.3) * smooth(0.1, 1.5, x - west); n = max(4, round((-hx + 0.35 - west) / 0.45)); rows = []
    for x in np.linspace(-hx + 0.35, west, n):
        low = min(gr(x, hz + e) for e in (-0.5, 0, 0.5)) - 1.0; y = top(x) - 0.05 + 0.04 * h.wave(x, 5, 1); lean = 0.12; rows.append([(x, low, hz - 0.5), (x, low, hz + 0.22), (x, y - 0.1, hz + 0.22 - lean), (x, y, hz + 0.12 - lean), (x, y + 0.03, hz - 0.3), (x, y - 0.1, hz - 0.42)])
    h.add(rings(rows), STONE, "bank-wall")
    x, k = -hx - 0.02, 0
    while x > west + 0.45:
        l = r.uniform(0.28, 0.62); a, b, up, out = x - 0.012, x - l + 0.012, r.uniform(0.07, 0.15), r.uniform(-0.03, 0.04); h.add(hull([(u + h.j(0.02), top(u) + v + (h.j(0.02) if v > 0 else 0), hz - 0.17 + c * 0.31 + out) for u in (a, b) for v in (-0.22, up) for c in (-1, 1)]), "dressed", f"bank-cope-{k}"); x -= l; k += 1
    facing(h, r, lambda u, y: (np.array([-hx - 0.05 - u, y, hz + 0.22 - 0.12 * max(0.0, min(1.0, (y - yard(-hx - 0.05 - u) + 1) / max(0.3, top(-hx - 0.05 - u) - yard(-hx - 0.05 - u) + 1)))]), np.array([0, 0, 1.0])), -hx - 0.05 - west, lambda u: yard(-hx - 0.05 - u) - 0.25, lambda u: top(-hx - 0.05 - u) - 0.06, "bank-face", (0.3, 0.7), (0.2, 0.34))
    d = 0.42; line = [np.array(p) for p in ((-hx - d, hz - 0.55), (-hx - d, -hz + 0.3), (-hx - d + 0.12, -hz - d + 0.12), (-hx + 0.4, -hz - d), (0.9, -hz - d - 0.05))]; k = 0
    for a, b in zip(line, line[1:]):
        l = float(np.linalg.norm(b - a)); u = (b - a) / l; v = np.array([-u[1], u[0]]); v = v if v @ ((a + b) / 2) > 0 else -v; m = max(1, round(l / 0.62))
        for i in range(m):
            p, q = a + u * (l * i / m + 0.015), a + u * (l * (i + 1) / m - 0.015); yp, yq = (min(gr(*(c + v * e)) for e in (-0.12, 0, 0.12)) for c in (p, q)); base = min(yp, yq) - 0.35; t = r.uniform(-0.012, 0.012)
            h.add(hull([(*(c + v * e)[:1], y, *(c + v * e)[1:]) for c, y0 in ((p, yp), (q, yq)) for e, f in ((-0.2, 0.05), (0.0, 0.015), (0.2, 0.05)) for y in (base, y0 + f + t)]), "dressed", f"drain-{k // 3}")
            o = v; h.add(hull([(*(c + o * e)[:1], y, *(c + o * e)[1:]) for c, y0 in ((p, yp), (q, yq)) for e in (0.2, 0.33 + r.uniform(0, 0.05)) for y in (base, y0 + r.uniform(0.13, 0.2))]), "dressed", f"drain-kerb-{k // 3}"); k += 1
    x = -hx - d; y = gr(x, hz - 0.6) + 0.02; h.add(box((x, hz + 0.02), 0.34, 1.25, y - 0.12, y + 0.14) - box((x, hz + 0.1), 0.18, 1.6, y, y + 1), "dressed", "spout"); h.place("spout", "bank drain", x, y, hz + 0.65, (0, 1), (0.18, 0.14))
    g = min(gr(x + e, hz + 0.8) for e in (-0.5, 0, 0.5)); h.add(box((x + 0.1, hz + 0.72), 1.3, 0.78, g - 0.5, g + 0.42) - box((x + 0.1, hz + 0.72), 1.04, 0.52, g + 0.1, g + 2), "dressed", "spout-trough")
    z0, z1 = hz + 1.35, hz + 2.55; zc = (z0 + z1) / 2; start = -hx - 0.35; end = start
    while end > start - 9 and gr(end, zc) > 0.6 * (start - end) + 0.02: end -= 0.05
    rise = gr(end, zc); steps = round(rise / 0.19)
    if steps < 6: return
    tread = (start - end) / steps; marks = [(start - tread * k, rise * (k + 1) / steps) for k in range(steps)]
    for k, (x, y) in enumerate(marks): h.add(hull([(x + a + h.j(0.02), b, c + h.j(0.05)) for a in (0.03, -tread - 0.08) for b in (min(gr(x, zc), y) - 0.6, y + h.j(0.012)) for c in (z0, z1)]), dict(side="dressed", top="step"), f"bank-step-{k}")
    h.dig(hull([(x - (1.1 if y > y0 and x < start else 0), y, z) for x, y0 in ((start + 0.1, 0.05), (end - 0.1, rise - 0.12)) for y, o in ((y0, 0.02), (y0 + 2.6, 0.9)) for z in (hz + 0.3, z1 + o)]), "soil", "bank-stair"); h.place("stair", "bank steps", start, 0.05, zc, (-1, 0), (z1 - z0, rise))

def mill(w, b):
    h = House(w, b["at"], b["turn"], b["level"], "farm/2", "Water mill"); hx, hz, t, floor, eave, ridge = 4.8, 3.8, 0.72, 3.1, 5.3, 8.6
    foot = min(h.foot((hx, hz), (-hx, hz), (hx, -hz), (-hx, -hz)), -6.5)
    low = [opening("door", "front", -0.1, 0.05, 1.5, 2.15), opening("window", "front", -2.9, 1.2, 0.75, 0.8), opening("window", "front", 2.9, 1.2, 0.75, 0.8), opening("window", "back", 1.6, 1.2, 0.7, 0.75), opening("slit", "back", -0.2, 1.2, 0.18, 0.7)]
    h.shellwall(hx, hz, t, floor - 0.1, low, foot=foot, batter=0.14)
    up = [opening("window", "front", -2.4, 3.9, 0.76, 0.8), opening("window", "front", 2.5, 3.9, 0.76, 0.8), opening("window", "back", 0, 3.9, 0.76, 0.8), opening("window", "left", 0, 3.9, 0.76, 0.8), dict(opening("door", "right", 0, 5.55, 1.1, 1.3), what="hatch")]
    storey(h, hx - 0.2, hz - 0.2, floor, eave, ridge, up, 4); h.roof(hx - 0.2, hz - 0.2, eave, ridge, "slate", 0.42, 0.32, 4, 0.8)
    h.loft_floor(-hx + t, hx - t, -hz + t, hz - t, floor - 0.05, "stone-floor", (-2.0, 1.4, 1.0, 1.2)); h.ladder((-3.0, 0.05, 1.4), (-2.05, floor + 0.9, 1.4), (0, 0, 1))
    h.add(bar((hx - 0.8, 7.45, 0), (hx + 1.2, 7.45, 0), 0.2, 0.24), "timber", "hoist")
    axle, r = -0.15, 2.35; x0, x1 = hx + 0.75, hx + 1.85; q = lambda a, rr, x: (x, axle + math.cos(a) * rr, math.sin(a) * rr); n = 24
    h.add(pole((hx - 2.2, axle, 0), (x1 + 0.75, axle, 0), 0.24, 0.22, 10), "timber", "axle")
    for x in (x0, x1):
        for k in range(n): a, c = TAU * k / n, TAU * (k + 1) / n; h.add(rings([[q(e, r - 0.32, x - 0.05), q(e, r - 0.32, x + 0.05), q(e, r, x + 0.05), q(e, r, x - 0.05)] for e in (a, c)]), "timber", f"wheel-rim-{k // 6}")
        for k in range(8): a = TAU * (k + 0.5) / 8; h.add(bar(q(a, 0.12, x), q(a, r - 0.2, x), 0.10, 0.14, up=(1, 0, 0)), "timber", f"wheel-arm-{k}")
    for k in range(n): a = TAU * k / n; h.add(bar(q(a, r - 0.14, x0 - 0.02), q(a, r - 0.14, x1 + 0.02), 0.07, 0.40, up=(0, math.cos(a), math.sin(a))), "timber", f"wheel-paddle-{k}")
    channel = [(hx + 0.42, -14.5), (hx + 2.15, -14.0), (hx + 2.2, -4), (hx + 2.2, 4), (hx + 2.5, 9), (hx + 4.6, 14.5), (hx + 2.9, 15.6), (hx + 0.7, 10), (hx + 0.42, 4), (hx + 0.42, -4)]
    h.dig(prism(channel, lambda x, z: -2.85 - 0.012 * (z + 14), 4), "bed_shallow", "race")
    for a, c in ((hx + 0.05, hx + 0.46), (hx + 2.16, hx + 2.85)):
        for k in range(4): z0 = -5.6 + 2.8 * k; h.add(prism([(a, z0), (c, z0), (c, z0 + 2.8), (a, z0 + 2.8)], foot, lambda x, z: (-0.12 if a > hx + 1 and abs(z) < 3 else min(-0.1, h.ground(x, z) + 0.05)) + 0.02 * h.wave(x, 2, z)), FOOT, f"race-wall-{'in' if a < hx + 1 else 'out'}-{k}")
    h.add(box((hx + 2.5, 0), 0.6, 0.7, -0.3, axle + 0.1) if axle > -0.3 else box((hx + 2.5, 0), 0.6, 0.7, -0.6, 0.0), "dressed", "bearing")
    gate = -3.6
    for x in (hx + 0.44, hx + 2.18): h.add(bar((x, -2.9, gate), (x, 0.7, gate), 0.16, 0.2, up=(0, 0, 1)), "timber", "sluice")
    h.add(bar((hx + 0.3, 0.6, gate), (hx + 2.35, 0.6, gate), 0.18, 0.18), "timber", "sluice"); h.add(box((hx + 1.31, gate), 1.74, 0.07, -2.1, -1.0), "timber", "sluice"); h.add(bar((hx + 1.31, -1.2, gate), (hx + 1.31, 1.1, gate), 0.1, 0.1, up=(1, 0, 0)), "timber", "sluice")
    px = hx - 1.45; h.add(box((px, 0), 0.05, 0.05, -0.2, -0.1), "timber", "axle"); h.dig(box((px, 0), 0.9, 3.1, -1.75, 0.5), "cut", "wheel-pit"); m = lambda a, rr, x: (x, axle + math.cos(a) * rr, math.sin(a) * rr)
    for k in range(16):
        a, c = TAU * k / 16, TAU * (k + 1) / 16; h.add(rings([[m(e, 1.05, px - 0.06), m(e, 1.05, px + 0.06), m(e, 1.35, px + 0.06), m(e, 1.35, px - 0.06)] for e in (a, c)]), "timber", "pit-wheel"); h.add(bar(m(a, 1.2, px - 0.02), m(a, 1.2, px - 0.22), 0.07, 0.07), "timber", "pit-wheel")
    for k in range(4): a = TAU * (k + 0.5) / 4; h.add(bar(m(a, 0.1, px), m(a, 1.12, px), 0.10, 0.14, up=(1, 0, 0)), "timber", "pit-wheel")
    sx = px - 0.62; h.add(pole((sx, 0.75, 0), (sx, floor + 0.5, 0), 0.11, 0.11, 8), "timber", "spindle"); h.add(round_((sx, 0), 0.42, 0.92, 1.24, sides=10), "timber", "spindle")
    for z in (-1.0, 1.0): h.add(bar((sx, 0.0, z), (sx, floor - 0.1, z), 0.24, 0.24, up=(1, 0, 0)), "timber", "hurst")
    h.add(bar((sx, 0.72, -1.05), (sx, 0.72, 1.05), 0.2, 0.2), "timber", "hurst")
    h.add(round_((sx, 0), 0.66, floor, floor + 0.24, sides=16), "dressed", "bedstone"); h.add(round_((sx, 0), 0.64, floor + 0.27, floor + 0.50, sides=16) + round_((sx, 0), 0.2, floor + 0.2, floor + 0.3, sides=8), "dressed", "runner")
    for u in (-0.5, 0.5):
        for v in (-0.5, 0.5): h.add(bar((sx + u, floor, v * 1.1), (sx + u * 0.9, floor + 1.35, v), 0.08, 0.08, up=(1, 0, 0)), "timber", "hopper")
    hop = lambda g: rings([[(sx + u * k * g, y, v * k * g) for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for y, k in ((floor + 0.85, 0.14), (floor + 1.45, 0.58))]); h.add(hop(1.0) - hop(0.8).translate((0, 0.09, 0)), "timber", "hopper")
    for k in range(5): h.add(h.lump(-3.2 + 0.7 * (k % 3), floor + 0.02 if k < 3 else 0.05, -2.4 + 0.5 * (k // 3), 0.3, 0.55, 0.24, 8, 0.05), "soil", f"sack-{k}")
    h.cask(-3.4, 0, 2.3); h.step(-0.1, hz + 0.5, 2.1, 0.8, 0.0); millbank(h, hx, hz); h.close()

def toll(w, b):
    h = House(w, b["at"], b["turn"], b["level"], "farm/6", "Toll house"); hx, hz, t, floor, eave, ridge = 4.8, 3.3, 0.66, 2.75, 5.0, 7.75
    low = [opening("door", "front", 0, 0.08, 1.05, 1.95), opening("window", "front", -2.7, 1.1, 0.7, 0.75), opening("window", "front", 2.7, 1.1, 0.7, 0.75), opening("slit", "back", -2.6, 1.5, 0.16, 0.75), opening("slit", "back", 0, 1.5, 0.16, 0.75), opening("slit", "back", 2.6, 1.5, 0.16, 0.75), opening("slit", "left", 0.4, 1.5, 0.16, 0.75)]
    h.shellwall(hx, hz, t, floor - 0.08, low, batter=0.12, floor="paving")
    up = [opening("window", "front", a, 3.55, 0.72, 0.78) for a in (-2.8, 0.1, 2.9)] + [opening("window", "back", a, 3.55, 0.72, 0.78) for a in (-1.8, 2.0)] + [opening("window", "left", 0.2, 3.55, 0.7, 0.78), opening("door", "right", 1.85, floor + 0.12, 1.07, 1.95)]
    storey(h, hx + 0.05, hz + 0.16, floor, eave, ridge, up, 4); h.flue(-hx + 1.12, 0.2, 0.95, 1.5); h.roof(hx, hz + 0.14, eave, ridge, "slate", 0.45, 0.35, 4, 0.8); h.chimney(-hx + 1.12, 0.2, 0.95, 1.5, -0.3, ridge + 0.75, (1, 0))
    h.loft_floor(-hx + t, hx - t, -hz + t, hz - t, floor - 0.02, "upper-floor", (0.6, -1.9, 1.0, 1.0)); h.ladder((-0.4, 0.05, -1.9), (0.55, floor + 0.9, -1.9), (0, 0, 1))
    x, head = hx + 0.88, floor + 0.12; n = 15; z0 = -1.15; foot = h.foot((x, -3), (x, 3)); prof = [(-hz - 0.1, foot), (-hz - 0.1, head), (z0, head)]
    for k in range(n): prof += [(z0 + 0.29 * k + 0.0, head - head / n * (k + 1)), (z0 + 0.29 * (k + 1), head - head / n * (k + 1) - 0.012)]
    prof += [(z0 + 0.29 * n, foot)]; pts = [(xx, y, z) for xx in (x - 0.62, x + 0.6) for z, y in prof]; m = len(prof); tri = fan([(z, y) for z, y in prof]); f = [(a, c, d) for a, c, d in tri] + [(m + a, m + d, m + c) for a, c, d in tri]
    for i in range(m): j = (i + 1) % m; f += [(i, m + i, m + j), (i, m + j, j)]
    h.add(solid(pts, f), dict(side="wall_face", top="step"), "stair"); h.place("stair", "outside", x, 0, z0 + 0.29 * n, (0, -1), (1.2, head)); h.add(bar((x + 0.55, head + 0.95, -hz), (x + 0.55, head + 0.95, z0), 0.09, 0.09), "timber", "rail"); h.add(bar((x + 0.55, head + 0.95, z0), (x + 0.55, 0.95, z0 + 0.29 * n), 0.09, 0.09), "timber", "rail")
    for z, y in ((-hz + 0.1, head), (z0, head), (z0 + 0.29 * n * 0.5, head / 2), (z0 + 0.29 * n - 0.15, 0.1)): h.add(bar((x + 0.54, y - 0.1, z), (x + 0.54, y + 0.96, z), 0.1, 0.1, up=(1, 0, 0)), "timber", "rail")
    h.table(1.4, 0.3, 1.8, 0.06); h.cask(3.5, 0, -2.0); h.cask(3.5, 0, -1.2, 0.3, 0.8, "cask-1"); h.bed(-2.9, 2.2, "x", floor + 0.05); h.bed(2.6, 2.3, "x", floor + 0.05, "bed-1"); h.step(0, hz + 0.4, 1.7, 0.75, 0.04)
    h.close()

def tracks():
    f = os.path.join(ROOT, "ways.json")
    if os.path.exists(f): out = [(q["points"], q.get("width", 1.5)) for q in json.load(open(f))["ways"] if q.get("kind") != "secret"]
    else: out = [(q["points"], q["width"]) for q in plan.ROADS]
    return [([(p[0], p[1]) for p in q], wide) for q, wide in out]

def crossed(pts):
    out, run = [], 0.0; rows = [(*a[:2], *b[:2], wide / 2 + 0.85) for q, wide in tracks() for a, b in zip(q, q[1:])]
    if not rows: return out
    near = np.array(rows, float); c, d, half = near[:, :2], near[:, 2:4] - near[:, :2], near[:, 4]; m = np.maximum(1e-9, (d * d).sum(1))
    for a, b in zip(pts, pts[1:]):
        l = float(np.linalg.norm(b - a)); n = max(2, int(l / 0.25)); v = a + (b - a) * ((np.arange(n) + 0.5) / n)[:, None]; t = np.clip(((v[:, None] - c) * d).sum(2) / m, 0, 1); shut = (np.linalg.norm(c + d * t[..., None] - v[:, None], axis=2) < half).any(1)
        for k in np.nonzero(shut)[0]:
            u0, u1 = run + l * k / n, run + l * (k + 1) / n
            if out and u0 - out[-1][1] < 0.01: out[-1] = (out[-1][0], u1)
            else: out.append((u0, u1))
        run += l
    return out

def apart(a, b):
    a, b = np.array(a)[:, [0, 2]], np.array(b)[:, [0, 2]]; m = b.mean(0) - a.mean(0); out = []
    for r, o, s in ((a, b, 1), (b, a, -1)): d = r[1] - r[0]; n = unit((d[1], -d[0])); n = n if n @ m > 0 else -n; out.append(float(((o - r.mean(0)) @ n * s).min()))
    return min(out)

def beaten():
    if not hasattr(beaten, "rows"): beaten.rows = np.array([(*a[:2], *b[:2], wide / 2) for q, wide in tracks() for a, b in zip(q, q[1:])], float)
    return beaten.rows

def offroad(x, z):
    q = beaten()
    if not len(q): return 99.0
    c, d = q[:, :2], q[:, 2:4] - q[:, :2]; v = np.array([x, z]) - c; t = np.clip((v * d).sum(1) / np.maximum(1e-9, (d * d).sum(1)), 0, 1)
    return float((np.linalg.norm(v - d * t[:, None], axis=1) - q[:, 4]).min())

def courses(w, cur, height, tall, thick, piece, r, wave, fine, cope, upright, index):
    at = np.array([q[0] for q in cur]); mid = np.array([q[1] for q in cur]); across = np.array([q[2] for q in cur]); first, last = at[0], at[-1]; half = thick / 2; along = np.linspace(first, last, max(2, int((last - first) / 0.3)))
    line = lambda s: (np.interp(s, at, mid[:, 0]), np.interp(s, at, mid[:, 1])); raw = np.array([w.ground(*line(s)) for s in along]); pad = np.pad(raw, 2, mode="edge"); soft = np.convolve(pad, np.ones(5) / 5, "valid"); floor = lambda s: float(np.interp(s, along, soft))
    away = [offroad(*line(s)) for s in along]; close = lambda s: away[int(np.argmin(abs(along - s)))] < (99 if piece.startswith("farm/5") else 1.1); small = lambda s: away[int(np.argmin(abs(along - s)))] < 4; rich = min(away) < 6; block = 8.5; most = max(height(s) for s in along); levels = [0.1]
    while levels[-1] < most + 0.1: levels.append(levels[-1] + r.uniform(0.12, 0.27) * (1.25 - 0.4 * min(1, levels[-1] / tall)) * (1.0 if rich else 1.3))
    sill = lambda s, k: -3.0 if k < 0 else levels[k] + 0.022 * fine(s, k * 1.7, 2)
    def ring(s0, s1, k, out0, out1, soft_, deep=0.0, hi=0.0, lo=0.0, lean=0.0, edge=0.05):
        rows = []
        for sign, s, out in ((1, s0, out0), (-1, s1, out1)):
            x, z = line(s); n = unit((np.interp(s, at, across[:, 0]), np.interp(s, at, across[:, 1]))); g = floor(s); f = (n[1], -n[0]); low, high = sill(s, k - 1) - (0.07 if k else 0) + lo * (k > 0), sill(s, k) + hi; edge_ = min(edge, 0.24 * (high - low)); body = lambda y: half * (1.0 - 0.27 * min(1, max(0, y) / tall)) * (1.16 if k == 0 else 1.0) + out - deep; tilt = 0.05 * wave(s * 0.5, 5, 0) * max(0, high) / tall
            ys = [(low, edge, 0), (low + 0.01 + edge_, 0, -lean), (high - edge_, 0.15 * edge, lean), (high, edge, lean)] if soft_ and k else [(low, 0, 0), (high, 0, 0)]; side = [(x + n[0] * (sign * (body(y) - c) + tilt) + f[0] * q, g + y, z + n[1] * (sign * (body(y) - c) + tilt) + f[1] * q) for y, c, q in ys]; rows += side if sign > 0 else side[::-1]
        return rows
    def turning(a, b):
        u, v = (np.array([np.interp(q, at, across[:, 0]), np.interp(q, at, across[:, 1])]) for q in (a - 0.1, b + 0.1))
        return np.linalg.norm(unit(u) - unit(v)) / (b - a + 0.2) * half > 0.085 or abs(floor(b + 0.1) - floor(a - 0.1)) / (b - a + 0.2) > 0.8
    bent = lambda c: turning(c - 0.12, c + 0.12) or turning(c - 0.4, c + 0.4)
    tops = np.full(len(along), 0.0); made = {}
    for k in range(len(levels)):
        s, cuts = first, [first]
        while s < last - 0.12:
            s += (r.uniform(0.5, 0.85) if k == 0 else r.uniform(0.2, 0.55) if small(s) else r.uniform(0.4, 0.8)) * (1.0 if r.random() > 0.12 else 0.6); cuts.append(min(s, last))
        if len(cuts) > 2 and cuts[-1] - cuts[-2] < 0.18: cuts.pop(-2)
        cuts = cuts[:1] + [c for c, was_, on in zip(cuts[1:-1], cuts, cuts[2:]) if c - was_ >= 0.15] + cuts[-1:]
        back = [c + r.uniform(-0.025, 0.025) * (not bent(c)) if 0 < i < len(cuts) - 1 else c for i, c in enumerate(cuts)]; was = [0.0, 0.0]; run = []; stones = []
        for i in range(len(cuts) - 1):
            a, b = cuts[i], cuts[i + 1]; m = (a + b) / 2; stay = k == 0 or height(m) > (levels[k - 1] + levels[k]) / 2 + 0.02; out = []
            for e in (0, 1):
                v = r.uniform(-0.04, 0.035)
                if abs(v - was[e]) < 0.028: v = was[e] + (0.032 if was[e] < 0 else -0.032)
                was[e] = v; out.append(v)
            if stay: stones.append((i, int((m - first) / block), out)); tops[(along >= a - 0.01) & (along <= b + 0.01)] = levels[k]
        for i, c, out in stones:
            if run and (run[-1][0] != i - 1 or run[-1][1] != c): made.setdefault(run[0][1], []).append((k, cuts, back, run)); run = []
            run.append((i, c, out))
        if run: made.setdefault(run[0][1], []).append((k, cuts, back, run))
    for c in sorted(made):
        for k, cuts, back, run in made[c]:
            soft_ = close(first + (c + 0.5) * block) or close(cuts[run[0][0]]) or close(cuts[run[-1][0] + 1]); rows = []
            for i, _, (u, v) in run:
                a, b, a1, b1 = cuts[i], cuts[i + 1], back[i], back[i + 1]; start, stop = i == run[0][0], i == run[-1][0]; e = 0.03
                if soft_ and not start and not turning(a - 0.1, a + 0.1): rows.append(ring(a, a1, k, 0, 0, True, 0.055, -0.03 if k == 0 else 0.0))
                tight = turning(a, b) or bent(a) or bent(b); lim = 0.0 if tight else max(0.0, min(0.018, 0.1 * (b - a) - 0.005)); h0, l0, edge = r.uniform(-0.04, 0.045), r.uniform(-0.04, 0.025), r.uniform(0.03, 0.065); rows += [ring(a + (0 if start else e), a1 + (0 if start else e), k, u + r.uniform(-0.012, 0.012), v, soft_, 0, h0 + r.uniform(-0.025, 0.02), l0, 0 if start else r.uniform(-0.5, 1) * lim, edge), ring(b - (0 if stop else e), b1 - (0 if stop else e), k, u, v + r.uniform(-0.012, 0.012), soft_, 0, h0 + r.uniform(-0.025, 0.02), l0, 0 if stop else r.uniform(-1, 0.5) * lim, edge)]
            w.add(rings(rows), STONE, f"{piece}/{index + c}")
    for sign in (-1, 1):
        s = first + r.uniform(0.3, 1.0)
        while s < last - 0.4:
            wide, high = r.uniform(0.28, 0.5), r.uniform(0.26, 0.4); y = r.uniform(0.12, 0.8) * tall; room = tops[(along >= s - 0.35) & (along <= s + 0.35)]
            if close(s) and len(room) and room.min() > y + high / 2:
                x, z = line(s); n = unit((np.interp(s, at, across[:, 0]), np.interp(s, at, across[:, 1]))); f = (n[1], -n[0]); g = floor(s) + y; body = half * (1.0 - 0.27 * min(1, y / tall)); tilt = 0.05 * wave(s * 0.5, 5, 0) * y / tall; turn = r.normal(0, 0.1); out = r.uniform(0.045, 0.075); pts = []
                for a in (-1, 1):
                    for b in (-1, 1):
                        for t, m in ((body - 0.16, 1.0), (body + out * 0.35, 1.0), (body + out, 0.72)):
                            u, v = a * wide / 2 * m * r.uniform(0.85, 1.05), b * high / 2 * m * r.uniform(0.82, 1.05); u, v = u - v * turn, v + u * turn; pts.append((x + n[0] * (sign * (t - 0.05 * v) + tilt) + f[0] * u, g + v, z + n[1] * (sign * (t - 0.05 * v) + tilt) + f[1] * u))
                w.add(hull(pts), "wall_face", f"{piece}/{index + int((s - first) / block)}")
            s += r.uniform(0.5, 1.5)
    done = np.zeros(len(along), bool)
    if cope:
        s = first + 0.04; rake = r.choice((-1, 1)) * r.uniform(0.1, 0.24)
        while s < last - 0.1:
            wide = min(r.choice((0.14, 0.19, 0.25, 0.32, 0.42)) * r.uniform(0.85, 1.15) * (1.0 if small(s) else 1.25), last - s); inside = tops[(along >= s - 0.16) & (along <= s + wide + 0.16)]
            if wide > 0.08 and len(inside) and inside.min() > max(0.3, tall * 0.5) and np.ptp(inside) < 0.34 and r.random() > 0.05:
                m = s + wide / 2; x, z = line(m); n = unit((np.interp(m, at, across[:, 0]), np.interp(m, at, across[:, 1]))); f = np.array([n[1], -n[0]]); y = floor(m) + inside.min(); up = float(np.ptp(inside)) + (r.uniform(0.1, 0.17) if wide > 0.3 else r.uniform(0.13, 0.27)); lean = (rake + r.normal(0, 0.09)) * up; done |= (along >= s - 0.12) & (along <= s + wide + 0.12); deep = half * r.uniform(0.7, 0.92); tilt = 0.05 * wave(m * 0.5, 5, 0) + r.uniform(-0.03, 0.03)
                w.add(hull([(x + f[0] * q + n[0] * t, y + h_, z + f[1] * q + n[1] * t) for a in (-1, 1) for b in (-1, 1) for h_, q, t in ((-0.07, a * wide * 0.53, b * deep + tilt), (up * r.uniform(0.78, 1.08), a * wide * r.uniform(0.42, 0.52) + lean, b * deep * r.uniform(0.7, 0.95) + tilt))]), "block", f"{piece}/cope-{index + int((m - first) / block)}")
            s += wide + (r.uniform(-0.01, 0.012) if r.random() < 0.9 else r.uniform(0.02, 0.06))
    s = first + r.uniform(0.05, 0.2)
    while s < last - 0.05:
        i = int(np.argmin(abs(along - s)))
        if tops[i] > 0.05 and not done[i] and close(s):
            for side in ((-1, 1) if r.random() < 0.45 else (r.choice((-1, 1)),)):
                size = r.uniform(0.12, 0.23); x, z = line(s); n = unit((np.interp(s, at, across[:, 0]), np.interp(s, at, across[:, 1]))); u = side * half * r.uniform(0.1, 0.55) + 0.05 * wave(s * 0.5, 5, 0) * tops[i] / tall; q = shard(r, size); q = q + np.array([x + n[0] * u, floor(s) + tops[i] - q[:, 1].min() - 0.3 * np.ptp(q[:, 1]), z + n[1] * u]); w.add(hull(q), "block", f"{piece}/{index + int((s - first) / block)}")
        s += r.uniform(0.25, 0.5)
    return index + int((last - first) / block) + 1

CULVERTS = dict(west_pasture=((-51.74, 73.89), (0.58, 0.82), -1.23, 0.63, -0.38, (0.0, 1.0)), west_low=((-45.75, 83.24), (0.13, 0.99), -1.34, 0.60, -0.48, (0.37, 0.93)), lambing_pen=((-71.12, -106.97), (0.76, -0.65), 16.68, 0.61, 17.97, (0.86, -0.51)))

def by_culvert(p, far): return any(math.dist(p, q[0]) < far for q in CULVERTS.values())

def culverts(w):
    for name, (at, flow, bed, half, under, face) in CULVERTS.items():
        piece = "place/lambing-pen" if name == "lambing_pen" else f"place/wall-{name}"; h = House(w, at, math.atan2(flow[0], flow[1]), under, f"{piece}/culvert", "Culvert"); r = h.r; low = bed - under; y = low - 0.5; v = House(w, at, math.atan2(face[0], face[1]), under, f"{piece}/culvert", "Culvert"); skew = flow[0] * face[0] + flow[1] * face[1]; span = half / skew + 0.45 * math.sqrt(1 - skew * skew); marks = [y]
        while marks[-1] < -0.32: marks.append(min(0.0, marks[-1] + (0.6 if len(marks) == 1 else r.uniform(0.17, 0.3))))
        marks[-1] = 0.0
        for a, b in zip(marks, marks[1:]):
            e = [half + r.uniform(0.0, 0.07) for _ in range(4)]; w.cut(h.put(hull([(x, y_, z) for y_ in (a - 0.004, b + 0.004) for x, z in ((-e[0], -1.3), (e[1], -1.3), (e[2], 1.3), (-e[3], 1.3))])), "wall_face", f"{piece}/culvert", "own")
        z = -0.56
        for k in range(3):
            wide = (0.37, 0.42, 0.37)[k]; a, b = span + r.uniform(0.25, 0.38), span + r.uniform(0.25, 0.38); tall = r.uniform(0.17, 0.22); out = r.uniform(0.0, 0.07)
            v.add(hull([(x + r.uniform(-0.06, 0.06), y_ + (r.uniform(-0.035, 0.03) if y_ > 0.1 else r.uniform(0, 0.02)), z_ + r.uniform(-0.03, 0.0) * (1 if z_ > 0 else -1) + (z_ > 0) * out * (k == 2) - (z_ < 0) * out * (k == 0)) for x in (-a, b) for y_ in (0.002, tall) for z_ in (z + 0.006, z + wide - 0.006)]), "dressed", f"lintel-{k}"); z += wide
        h.place("drain", "mouth", 0, low, 0, (0, 1), (2 * half, -low)); h.close(); v.close()

def stretches(cur, closed):
    homes = [(np.array(b["at"], float), math.hypot(*b["size"]) / 2 + 10) for b in plan.BUILDINGS.values()]
    seen = [closed or by_culvert(p, 3.5) or offroad(*p) < 10 or min(s - cur[0][0], cur[-1][0] - s) < 3 or any(np.linalg.norm(p - c) < far for c, far in homes) for s, p, _ in cur]; parts = []
    for k, flag in enumerate(seen):
        if parts and parts[-1][0] == flag: parts[-1][2] = k
        else: parts.append([flag, k, k])
    joined = []
    for flag, a, b in parts:
        flag = flag or cur[b][0] - cur[a][0] < 5
        if joined and joined[-1][0] == flag: joined[-1][2] = b
        else: joined.append([flag, a, b])
    return [(flag, cur[max(0, a - (0 if flag else 1)):b + 1 + (0 if flag else 1)]) for flag, a, b in joined]

def rubble(w, cur, height, tall, thick, piece, r, wave, fine, cope, upright, index):
    half = thick / 2; rows = []; first = index
    for s, p, side in cur:
        for e in ((0.0, 0.42) if s < cur[-1][0] else (0.0,)):
            q = p + np.array([side[1], -side[0]]) * e; g = w.ground(*q); h = height(s + e); lean = 0.05 * wave(s * 0.5, 5, 0); up = min(1, max(0, h / 0.5)); a, b = r.uniform(-0.08, 0.08), r.uniform(-0.08, 0.08); m = max(h * r.uniform(0.45, 0.65), -0.2); swell = [r.uniform(0.9, 1.08) for _ in range(2)]; foot = r.uniform(1.12, 1.22)
            out = lambda u, y: (q[0] + side[0] * u, g + y, q[1] + side[1] * u); rows.append([out(-half * 1.16, -3), out(half * 1.16, -3), out(half * foot, min(0.08, h - 0.02)), out(half * swell[0] + lean, m), out(half * 0.74 + lean, h + a * up), out(-half * 0.72 + lean, h + b * up + 0.02), out(-half * swell[1] + lean, m), out(-half * foot, min(0.08, h - 0.02))])
    for c in range(0, len(rows) - 1, 20): w.add(rings(rows[c:c + 21]), STONE, f"{piece}/{index}"); index += 1
    for s, p, side in cur[1:-1]:
        g = w.ground(*p); h = height(s); lean = 0.05 * wave(s * 0.5, 5, 0)
        for way in (-1, 1):
            if h > 0.6 and r.random() < 0.6: y = h * r.uniform(0.25, 0.75); wide, high = r.uniform(0.16, 0.3), r.uniform(0.08, 0.16); f = np.array([side[1], -side[0]]); w.add(hull([(p[0] + side[0] * (way * half * t + lean) + f[0] * u * k, g + y + v * k, p[1] + side[1] * (way * half * t + lean) + f[1] * u * k) for t, k in ((0.55, 1.0), (1.02, 1.0), (1.14, 0.75)) for u in (-wide, wide) for v in (-high, high)]), "wall_face", f"{piece}/{first}")
    s, end = cur[0][0] + 0.1, cur[-1][0] - 0.1; at = np.array([q[0] for q in cur]); rake = r.choice((-1, 1)) * r.uniform(0.1, 0.24)
    while s < end:
        wide = r.choice((0.28, 0.36, 0.46, 0.6)) * r.uniform(0.85, 1.15); m = s + wide / 2; k = min(len(cur) - 1, int(np.searchsorted(at, m))); side = cur[k][2]; f = np.array([side[1], -side[0]]); p = np.array([np.interp(m, at, [q[1][e] for q in cur]) for e in (0, 1)]); h = min(height(m - wide / 2), height(m + wide / 2)); up = r.uniform(0.1, 0.25)
        if h > 0.4 and r.random() > 0.05: g = min(w.ground(*(p + f * e)) for e in (-wide / 2, 0, wide / 2)); deep = half * r.uniform(0.62, 0.8); lean = (rake + r.normal(0, 0.09)) * up; tilt = 0.05 * wave(m * 0.5, 5, 0); w.add(hull([(p[0] + f[0] * u + side[0] * v, g + h + y, p[1] + f[1] * u + side[1] * v) for a in (-1, 1) for b in (-1, 1) for y, u, v in ((-0.14, a * wide * 0.53, b * deep + tilt), (up * r.uniform(0.8, 1.1), a * wide * r.uniform(0.42, 0.52) + lean, b * deep * r.uniform(0.7, 0.95) + tilt))]), "block", f"{piece}/{first}")
        s += wide + r.uniform(-0.01, 0.015)
    return index

def drywall(w, points, tall, thick, piece, r, gaps=(), cope=True, broken=0.12, step=0.85, closed=False, field=False, joined=(False, False), heads=(False, False)):
    wave, fine = Wave(r, 7), Wave(r, 1.8); pts = [np.array(p, float) for p in points]; long = [np.linalg.norm(b - a) for a, b in zip(pts, pts[1:])]; total = sum(long); row = []; run = 0.0
    ways = crossed(pts) if field else []; holes = ways + [(a * total, b * total) for a, b in gaps if not any(c < b * total + 5 and d > a * total - 5 for c, d in ways)]; holes.sort(); kept = []
    for a, b in holes:
        if kept and a - kept[-1][1] < 5: kept[-1] = (kept[-1][0], max(b, kept[-1][1]))
        else: kept.append((a, b))
    holes = kept
    for k, (a, b) in enumerate(zip(pts, pts[1:])):
        n = max(1, round(long[k] / step)); d = (b - a) / long[k]
        for i in range(n + (k == len(pts) - 2)):
            t = i / n; dd = unit(d + (pts[k] - pts[k - 1]) / long[k - 1]) if i == 0 and k else d; side = np.array([-dd[1], dd[0]]); s = run + long[k] * t; row.append((s, a + (b - a) * t + side * (0.0 if closed or s < 0.1 or s > total - 0.1 else 0.16 * wave(*(a + (b - a) * t))), side))
        run += long[k]
    runs, cur = [], []
    for q in row:
        if any(a < q[0] < b for a, b in holes):
            if len(cur) > 2: runs.append(cur)
            cur = []
        else: cur.append(q)
    if len(cur) > 2: runs.append(cur)
    slips = [] if closed or not field else [(s0 + r.uniform(-2, 2), r.uniform(0.7, 1.7), r.choice((-1, 1))) for s0 in np.arange(r.uniform(6, 14), total - 3, 21.0)]; slips = [q for q in slips if not by_culvert(min(row, key=lambda v: abs(v[0] - q[0]))[1], 4.0)]
    index = 0
    for cur in runs:
        first, last = cur[0][0], cur[-1][0]; upright = (heads[0] and first < 0.1 or any(0 <= first - b < 1.6 for a, b in ways), heads[1] and last > total - 0.1 or any(0 <= a - last < 1.6 for a, b in ways))
        def height(s):
            near = min(9.0 if upright[0] or joined[0] and first < 0.1 else s - first, 9.0 if upright[1] or joined[1] and last > total - 0.1 else last - s); near = 9.0 if closed and not holes else near
            h = tall * (1 - 0.13 * max(0, wave(s * 0.4, 9, 1)) - broken * max(0, wave(s * 0.23, 3, 7)))
            for s0, half, _ in slips: h -= (h - 0.42) * math.exp(-((s - s0) / half) ** 4)
            return h * min(1, max(0, near) / 1.3) ** 0.7 - (0.15 if near < 0.05 else 0)
        for shown, part in stretches(cur, closed):
            index = (courses if shown else rubble)(w, part, height, tall, thick, piece, r, wave, fine, cope, upright, index)
        if field:
            for flag, q in ((upright[0] or joined[0] and first < 0.1, cur[0]), (upright[1] or joined[1] and last > total - 0.1, cur[-1])):
                if not flag: tumble(w, q[1] + (0.45 if q is cur[-1] else -0.45) * np.array([q[2][1], -q[2][0]]), 12, 1.15, r, f"{piece}/end-{index}", 0.27)
            for s0, half, way in slips:
                if first < s0 < last: q = min(cur, key=lambda v: abs(v[0] - s0)); tumble(w, q[1] + q[2] * way * 0.75, 10, 0.95, r, f"{piece}/spill-{index}", 0.27)
    return row

def shard(r, size):
    n = int(r.integers(5, 8)); form = r.random(); turn = np.sort((np.arange(n) + r.uniform(-0.36, 0.36, n)) * TAU / n + r.uniform(0, TAU)); far = r.uniform(0.62, 1.05, n); wide = r.uniform(0.6, 0.95); high = size * (r.uniform(0.22, 0.36) if form < 0.45 else r.uniform(0.4, 0.62)); flat = np.c_[np.cos(turn) * far, np.sin(turn) * far * wide] * size; tilt = r.normal(0, 0.3 if form < 0.7 else 0.6, 2); base = r.normal(0, 0.15, 2); p = []
    for q, f in zip(flat, r.uniform(0.0, 1.0, n)):
        up = high * (1 + float(np.clip(q @ tilt / size, -0.7, 0.7))); low = -high * (1 + float(np.clip(q @ base / size, -0.4, 0.4))); inn = r.uniform(0.62, 0.95)
        p += [(q[0], low * r.uniform(0.2, 0.7), q[1]), (q[0] * inn, up, q[1] * inn), (q[0] * r.uniform(0.6, 0.92), low, q[1] * r.uniform(0.6, 0.92))]
        if f < 0.5: p.append((q[0] * 0.98, up * r.uniform(0.3, 0.7), q[1] * 0.98))
    return np.array(p)

def tumble(w, at, count, spread, r, piece, big=0.3, kind="block"):
    for k in range(count):
        a, d = r.uniform(0, TAU), spread * r.random() ** 0.7; x, z = at[0] + math.cos(a) * d, at[1] + math.sin(a) * d; s = big * r.uniform(0.45, 1.1); g = w.ground(x, z)
        if offroad(x, z) < s * 0.9: r.random(8); continue
        p = shard(r, s) @ np.array([[1, 0, 0], [0, math.cos(b_ := r.normal(0, 0.3)), math.sin(b_)], [0, -math.sin(b_), math.cos(b_)]]); low = min([g] + [w.ground(x + u * s, z + v * s) for u in (-0.8, 0, 0.8) for v in (-0.8, 0, 0.8)]); w.add(hull(p + np.array([x, low - p[:, 1].min() - 0.33 * (p[:, 1].max() - p[:, 1].min()), z])), kind, f"{piece}/stone-{k}")

def fence(w, points, piece, r, tall=1.15):
    pts = [np.array(p, float) for p in points]; k0 = 0
    for a, b in zip(pts, pts[1:]):
        n = max(1, round(np.linalg.norm(b - a) / 2.1)); posts = []
        for k in range(n + 1):
            p = a + (b - a) * k / n + r.uniform(-0.07, 0.07, 2); g = w.ground(*p); q = p + r.uniform(-0.09, 0.09, 2); u, v = np.array([p[0], g - 0.8, p[1]]), np.array([q[0], g + tall * r.uniform(0.94, 1.12), q[1]])
            w.add(pole(u, v, 0.085, 0.07, 6), "timber", f"{piece}/post-{k0 + k}"); posts.append((g, u, v))
        on = lambda k, y: posts[k][1] + (posts[k][2] - posts[k][1]) * (posts[k][0] + y - posts[k][1][1]) / (posts[k][2][1] - posts[k][1][1])
        for k in range(n):
            for y, s in ((0.42, 1), (0.76, -1), (1.0, 1)):
                u, v = on(k, y + r.uniform(-0.05, 0.05)), on(k + 1, y + r.uniform(-0.05, 0.05)); d = unit((v - u) * (1, 0, 1)); side = np.array([-d[2], 0, d[0]]) * 0.085 * s; u, v = u + side - d * 0.13, v + side + d * 0.13
                if r.random() < 0.09: v = v + side * 2.5; v[1] = w.ground(v[0], v[2]) + 0.02
                w.add(pole(u, v, 0.06, 0.052, 5, steps=1), "timber", f"{piece}/rail-{k0 + k}")
        k0 += n + 1

def fold(w, b):
    h = House(w, b["at"], b["turn"], b["level"], "farm/5", "Sheepfold"); hx, hz = 6.6, 4.6; P = h.spot; r = h.r
    drywall(w, [P(-0.2, hz - 0.45), P(-0.1 + hx, hz + 0.1), P(hx + 0.1, 0.2), P(hx - 0.2, -hz), P(0.4, -hz - 0.25), P(-hx, -hz), P(-hx + 0.02, 0.4), P(-hx + 0.1, hz - 0.3), P(-3.0, hz - 0.5)], 1.45, 0.66, "farm/5/wall", r, step=0.9, closed=True); h.place("gate", "gap", -1.6, 0, hz - 0.47, (0, 1), (2.6, 1.4)); zc = -hz - 0.14; gc = min(h.ground(3.0, zc + e) for e in (-0.8, -0.4, 0, 0.4, 0.8)); high = max(h.ground(3.0, zc + e) for e in (-0.4, 0, 0.4)); w.cut(h.put(box((3.0, zc), 0.62, 2.2, gc - 0.1, high + 0.84)), "wall_face", "farm/5/creep", "own"); h.place("gate", "creep", 3.0, high, zc, (0, -1), (0.6, 0.8))
    h.add(hull([(3.0 + a * 0.62 + h.j(0.05), high + y + h.j(0.02) * (y > 0.9), zc + c * 0.42 + h.j(0.03)) for a in (-1, 1) for c in (-1, 1) for y in (0.82, 1.0)]), "dressed", "creep-lintel")
    for a in (-1, 1): h.add(hull([(3.0 + a * (0.3 + u), y, zc + c * 0.4 + h.j(0.03)) for u in (0.0, 0.17) for c in (-1, 1) for y in (gc - 0.4, high + 0.84)]), "dressed", f"creep-side-{'e' if a > 0 else 'w'}")
    x0, x1, z0, z1 = -6.1, 0.4, -hz + 0.1, -hz + 3.2
    for k in range(4): x = x0 + 0.2 + (x1 - x0 - 0.4) * k / 3; g = h.ground(x, z1); h.add(pole((x, g - 0.8, z1), (x + h.j(0.05), 1.8, z1), 0.11, 0.09, 8), "timber", f"shed-post-{k}")
    h.add(pole((x0, 1.86, z1), (x1, 1.84, z1), 0.1, 0.09, 8, steps=3), "timber", "shed-plate")
    for k in range(3): x = x0 + 0.3 + (x1 - x0 - 0.6) * k / 2; h.add(pole((x, h.ground(x, z0 + 0.5) - 0.5, z0 + 0.5), (x, 2.62, z0 + 0.35), 0.1, 0.08, 7), "timber", f"shed-back-{k}")
    h.add(pole((x0, 2.62, z0 + 0.35), (x1, 2.6, z0 + 0.35), 0.09, 0.09, 8), "timber", "shed-plate")
    for k in range(9): x = x0 + (x1 - x0) * k / 8; h.add(pole((x, 1.80, z1 + 0.3), (x + h.j(0.05), 2.80, z0 - 0.15), 0.06, 0.05, 6), "timber", f"shed-rafter-{k // 3}")
    lean(h, x0 - 0.25, x1 + 0.25, z1 + 0.42, 1.80, z0 - 0.3, 2.90, "shed-roof"); trough(h, 2.6, 1.4); h.close()

def lean(h, x0, x1, za, ya, zb, yb, name, rows=11):
    a, b = np.array([0, ya, za]), np.array([0, yb, zb]); up = unit(np.cross((1, 0, 0), b - a)); up = up if up[1] > 0 else -up; parts = max(1, round((x1 - x0) / 2.4)); marks = []
    for k in range(rows): marks += [(k / rows, 0.075), ((k + 1) / rows - 0.002, 0.0)]
    for p in range(parts):
        xs = np.linspace(x0 + (x1 - x0) * p / parts, x0 + (x1 - x0) * (p + 1) / parts, 4); base = lambda x, v: np.array([x, 0, 0]) + a + (b - a) * v + (0, 0.03 * h.wave(x, v * 3, 2) - 0.06 * math.sin(math.pi * (x - x0) / (x1 - x0)), 0)
        h.add(shell(4, len(marks), lambda i, j: base(xs[i], marks[j][0]) + up * (0.09 + marks[j][1]), lambda i, j: base(xs[i], marks[j][0])), "roof", f"{name}-{p}")

def trough(h, x, z, turn=0.0, long=1.9): g = h.ground(x, z); h.add(box((x, z), long, 0.72, g - 0.4, g + 0.45, turn) - box((x, z), long - 0.24, 0.46, g + 0.14, g + 2, turn), "dressed", "trough")

def toll_bar(w):
    z, near, far = -140.0, 9.8, 2.9; h = House(w, (near, z), 0.0, w.ground(6.2, z), "farm/6/bar", "Toll Post"); ex = far - near; z1 = 0.4; low = max(h.ground(x, z1) for x in (0.1, 0.35, 0.6)); top = max(1.05, low + 0.88); g, e = h.ground(0, 0), h.ground(ex, 0.4)
    h.add(pole((0, g - 1.3, 0), (0.02, top + 0.45, 0), 0.17, 0.14, 7, steps=1), "timber", "post"); h.add(pole((0, top, -0.2), (0, top, 0.62), 0.045, 0.045, 6, steps=1), "timber", "post"); h.place("beam", "pin", 0, top, 0, (0, 1), (0.09, 0.82))
    lift = lambda s: s.translate((0, -top, 0)).rotate((0, 0, -raised)).translate((0, top, 0)); weight = box((0.62, z1), 0.4, 0.4, top - 0.26, top + 0.2, 0.05); raised = 70.0
    while raised > 40 and lift(weight).bounding_box()[1] < low + 0.06: raised -= 1.0
    h.swing([lift(pole((0.86, top + 0.02, z1), (ex - 0.3, top, z1), 0.13, 0.075, 6, steps=2, bend=(0, -0.02, 0))), lift(weight)], (0, top, z1), "bar-loose"); h.place("hinge", "bar, raised", 0, top, z1, (-math.cos(math.radians(raised)), 0), (-ex + 0.3, raised))
    h.add(pole((ex, e - 1.0, z1), (ex, top - 0.17, z1), 0.13, 0.12, 7, steps=1), "timber", "rest")
    for q in (-1, 1): h.add(bar((ex, top - 0.22, z1 + q * 0.13), (ex, top + 0.25, z1 + q * 0.19), 0.12, 0.09, up=(1, 0, 0)), "timber", "rest")
    h.add(loft([[(math.cos(TAU * k / 9) * q, g + y, math.sin(TAU * k / 9) * q) for k in range(9)] for y, q in ((-1, 0.6), (0.12, 0.5), (0.3, 0.3))]), "rubble", "packing")

def ridge_shelter(w, b):
    h = House(w, b["at"], b["turn"], b["level"], "farm/7", "Ridge shelter"); hx, hz, t = 2.4, 1.9, 0.62
    h.shellwall(hx, hz, t, 1.75, [opening("door", "front", 0.5, 0.02, 1.07, 1.5), opening("slit", "back", -0.1, 1.15, 0.3, 0.3)], quoins=False, batter=0.12, rough=0.07, tops=lambda x, z: 1.84 + 0.04 * h.wave(x, 0, z) - (0.75 * max(0, min(1, (-x - 0.6) / 1.4)) if z > 0 else 0))
    for k in range(5): x = 2.05 - 0.62 * k; h.add(pole((x, 1.90, -hz + 0.1), (x + 0.04, 1.62, hz + 0.05), 0.075, 0.065, 7), "timber", f"rafter-{k}")
    lean(h, -0.75, hx + 0.12, hz + 0.18, 1.66, -hz - 0.1, 1.98, "roof", 7); h.add(pole((-1.4, 0.05, 0.9), (-0.8, 1.85, -1.2), 0.07, 0.05, 6), "timber", "rafter-fallen"); h.add(box((1.1, -0.9), 1.5, 0.5, -0.3, 0.42), "dressed", "bench"); tumble(w, h.spot(-2.6, 2.0), 14, 1.5, h.r, "farm/7", 0.3); scrape(h, hx, hz, 6.4); h.close()

def masonry(h, deck, wide, foot, ends):
    r = h.w.rng("bridge-stones"); arches = ((-3.0, 2.5), (3.0, 2.5)); spring, rise = -4.7, 2.15; gone = lambda s, z: s > 0 and 0.0 < z < 3.75; wall = lambda s, z: deck(z) + (0.32 if gone(s, z) else 0.93 - 0.5 * smooth(8, ends, abs(z)))
    def clear(a, b, low, high):
        for z in (a, (a + b) / 2, b):
            for y in (low, high):
                for c, half in arches:
                    if abs(z - c) < half + 0.12 and (y < spring or ((z - c) / (half + 0.14)) ** 2 + ((y - spring) / (rise + 0.14)) ** 2 < 1): return False
        return True
    long = 2 * ends - 0.7; z0 = -ends + 0.35
    for s in (-1, 1):
        side = "east" if s > 0 else "west"; face = lambda u, y: (np.array([s * (wide(z0 + u) + (0.12 * (deck(z0 + u) - y) / (deck(z0 + u) - foot) if y < deck(z0 + u) else -0.02)), y, z0 + u]), np.array([s, 0.0, 0.0])); inner = lambda u, y: (np.array([s * (wide(z0 + u) - 0.42), y, z0 + u]), np.array([-s, 0.0, 0.0]))
        ground = lambda u: h.ground(s * (wide(z0 + u) + 0.2), z0 + u) - 0.3
        facing(h, r, face, long, ground, lambda u: wall(s, z0 + u), f"stone-{side}", (0.5, 1.05), (0.28, 0.42), keep=lambda a, b, low, high: clear(z0 + a, z0 + b, low, high)); facing(h, r, inner, long, lambda u: deck(z0 + u) - 0.1, lambda u: wall(s, z0 + u) - 0.02, f"inside-{side}", (0.5, 1.05), (0.26, 0.36), out=(0.01, 0.03))
        for c, half in arches:
            n = 15
            for k in range(n):
                a, b = math.pi * k / n + 0.004, math.pi * (k + 1) / n - 0.004; key = k == n // 2; deep = 0.56 if key else r.uniform(0.38, 0.46); front = 0.1 if key else r.uniform(0.05, 0.075); pts = []
                for t in (a, b):
                    p = np.array([half * math.cos(t), rise * math.sin(t)]); q = unit(np.array([math.cos(t) / half, math.sin(t) / rise]))
                    for d in (-0.02, deep): z, y = c + p[0] + q[0] * d, spring + p[1] + q[1] * d; x = wide(z) + 0.12 * (deck(z) - y) / (deck(z) - foot); pts += [(s * (x - 0.3), y, z), (s * (x + front), y, z)]
                h.add(hull(pts), "dressed", f"voussoir-{side}-{'south' if c > 0 else 'north'}")
        z = z0
        while z < ends - 0.4:
            l = r.uniform(0.45, 0.95); b = min(z + l, ends - 0.3)
            if not gone(s, z) and not gone(s, b) and b - z > 0.25: up, o = r.uniform(0.09, 0.17), r.uniform(-0.02, 0.02); h.add(hull([(s * (wide(q) - 0.22 + o + e * (0.26 if v < 0 else 0.23)), wall(s, q) + v + (h.j(0.012) if v > 0 else 0), q) for q in (z + 0.008, b - 0.008) for v in (-0.05, up * 0.75) for e in (-1, 1)] + [(s * (wide(q) - 0.22 + o + e * 0.12), wall(s, q) + up, q) for q in (z + 0.03, b - 0.03) for e in (-1, 1)]), "dressed", f"cope-{side}")
            z = b

def masonry_wing(h, spine, s, name):
    r = h.w.rng(name); p = np.array(spine); run = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]; at = lambda u, k: float(np.interp(u, run, p[:, k])); long = float(run[-1]); half = lambda u: 0.27 + 0.05 * u / long
    def ahead(u): d = np.array([at(min(u + 0.1, long), 0) - at(max(u - 0.1, 0), 0), at(min(u + 0.1, long), 1) - at(max(u - 0.1, 0), 1)]); return d / np.linalg.norm(d)
    for way in (-1, 1):
        def face(u, y): d = ahead(u); n = np.array([-d[1], d[0]]) * way; b = half(u) * (1 + 0.5 * max(0.0, min(1.0, (at(u, 2) - y) / max(0.3, at(u, 2) - at(u, 3) + 1.3)))); return np.array([at(u, 0) + n[0] * b, y, at(u, 1) + n[1] * b]), np.array([n[0], 0.0, n[1]])
        facing(h, r, face, long, lambda u: h.ground(*(face(u, at(u, 2))[0][[0, 2]] + face(u, at(u, 2))[1][[0, 2]] * 0.1)) - 0.25, lambda u: at(u, 2) - 0.07, f"{name}-{'a' if way > 0 else 'b'}", (0.4, 0.85), (0.24, 0.36))
    u = 0.02
    while u < long - 0.3:
        v = min(long, u + r.uniform(0.4, 0.75)); up = r.uniform(0.07, 0.13); pts = []
        for q in (u + 0.008, v - 0.008):
            d = ahead(q); n = np.array([-d[1], d[0]])
            for y in (-0.12, up):
                for e in (-1, 1): b = half(q) + (0.04 if y < 0 else 0.0); pts.append((at(q, 0) + n[0] * b * e, at(q, 2) + y, at(q, 1) + n[1] * b * e))
        h.add(hull(pts), "dressed", f"{name}-cope"); u = v

DRAIN = dict(lane=(-23.5, 66.8, -0.87), marsh=(-25.3, 70.3, -0.91), road=(-24.36, 68.52))

def covered_drain(w):
    (x0, z0, y0), (x1, z1, y1), road = DRAIN["lane"], DRAIN["marsh"], min(0.95, max(0.5, w.ground(*DRAIN["road"]))); long = math.hypot(x1 - x0, z1 - z0); r = w.rng("covered-drain"); h = House(w, ((x0 + x1) / 2, (z0 + z1) / 2), math.atan2(x1 - x0, z1 - z0), 0.0, "place/covered-drain", "Covered drain"); e = long / 2; half = 0.45
    floor = lambda z: y0 + (y1 - y0) * (z + e) / long; roof = min(max(y0, y1) + 0.8, road - 0.35); deep = 0.15
    h.dig(hull([(s * half, y, z) for s in (-1, 1) for z in (-e - 0.5, e + 0.5) for y in (floor(z) - 0.03, roof + 0.01)]), "cut", "passage")
    h.add(hull([(x, y, z) for x in (-half - 0.1, half + 0.1) for z in (-e - 0.1, e + 0.1) for y in (floor(z) - 0.3, floor(z))]), "rubble", "bed")
    for s in (-1, 1):
        name = "east" if s > 0 else "west"; h.add(hull([(s * u, y, z) for u in (half, half + 0.42) for z in (-e, e) for y in (floor(z) - 0.6, roof + 0.02)]), STONE, f"side-{name}")
        facing(h, r, lambda u, y: (np.array([s * half, y, u - e]), np.array([-s, 0.0, 0.0])), long, lambda u: floor(u - e) - 0.1, lambda u: roof + 0.01, f"side-stone-{name}", (0.6, 1.2), (0.26, 0.4), out=(0.0, 0.045))
    z = -e - 0.14; k = 0
    while z < e + 0.1:
        l = r.uniform(0.5, 0.85); b = e + 0.14 if e + 0.14 - z - l < 0.4 else z + l; wide = half + r.uniform(0.2, 0.36); low = roof + r.uniform(0.0, 0.015); high = low + deep + r.uniform(0.0, 0.05); slab = lambda p, q, dp, dq: hull([(x + h.j(0.02), y + t, v + h.j(0.012)) for x, t in ((p, dp), (q, dq)) for v in (z + 0.01, b - 0.01) for y in (low, high)])
        if z < 0.15 < b: h.add(slab(-wide, 0.05, 0.0, -0.09), "dressed", "slab-cracked-a"); h.add(slab(0.075, wide, -0.055, 0.0), "dressed", "slab-cracked-b"); mid = (z + b) / 2; crack = high
        else: h.add(slab(-wide, wide, 0.0, 0.0), "dressed", f"slab-{k}")
        z = b; k += 1
    for end, s in (("lane", -1), ("marsh", 1)):
        zf = s * e; y = floor(zf)
        for q in (-1, 1):
            h.add(hull([(q * (half - 0.03 + u + h.j(0.015)), v, zf + s * t + h.j(0.02)) for u in (0.0, 0.36) for v in (y - 0.55, roof - 0.01) for t in (-0.2, 0.16)]), "dressed", f"jamb-{end}")
            out = lambda t: half + 0.05 + 0.5 * (t - 0.1); lo = y - 0.5; reach = 1.42
            crown = lambda t: road - 0.1 - 0.62 * max(0.0, t - 0.2); behind = lambda v: 0.12 * max(0.0, v - y)
            h.add(hull([(q * (out(t) + behind(v) + u), v, zf + s * t) for t, tops in ((0.06, crown(0.1) - 0.22), (1.3, crown(1.3) - 0.22)) for v in (y - 0.6, tops) for u in (0.1, 0.42)]), STONE, f"wing-{end}")
            while lo < crown(0.1) - 0.1:
                hi = y + 0.1 if lo < y - 0.4 else lo + r.uniform(0.2, 0.36); hi = crown(0.1) if crown(0.1) - hi < 0.12 else hi; t = 0.12
                while t < reach - 0.15:
                    b = min(reach, t + r.uniform(0.3, 0.8)); b = reach if reach - b < 0.2 else b; high = [min(hi, crown(v)) + h.j(0.02) for v in (t, b)]; push = r.uniform(-0.02, 0.05)
                    if min(high) > lo + 0.07: h.add(hull([(q * (out(v) + behind(yy) + u - (push if u == 0 else 0) + h.j(0.012)), yy, zf + s * v) for v, tops in ((t + 0.006, high[0]), (b - 0.006, high[1])) for yy in (lo - 0.005, tops - 0.008) for u in (0.0, r.uniform(0.32, 0.46))]), "wall_face", f"wing-{end}")
                    t = b
                lo = hi
        lo = roof + deep - 0.02; rows = max(1, round((road - 0.04 - lo) / 0.3)); step = (road - 0.04 - lo) / rows; h.add(box((0, zf - s * 0.2), 1.7, 0.36, lo - 0.02, road - 0.08), STONE, f"head-{end}")
        for c in range(rows):
            x = -1.0 + r.uniform(-0.08, 0.08); c_ = lo + step * c
            while x < 0.95: l = r.uniform(0.45, 0.95); top = c_ + step + r.uniform(-0.035, 0.03); front = 0.1 - 0.05 * c + r.uniform(-0.03, 0.03); h.add(hull([(x + u + h.j(0.02), v, zf + s * t + h.j(0.015)) for u in (0.008, l - 0.008) for v in (c_ - 0.01, top) for t in (-0.32, front)]), "wall_face", f"head-{end}"); x += l
    n, m = 5, 6; silt = lambda i, j: (-half - 0.1 + (2 * half + 0.2) * i / (n - 1), floor(e - 2.2 + 3.0 * j / (m - 1)) + (0.14 + 0.055 * i) * math.sin(math.pi * min(1.0, (j + 0.15) / (m - 1) * 1.05)) ** 1.2 * (1 + 0.16 * h.wave(i * 0.8, 1, j * 0.7)) + 0.07 * abs(i - 2) - 0.05, e - 2.2 + 3.0 * j / (m - 1))
    s = shell(n, m, silt, lambda i, j: (silt(i, j)[0], floor(silt(i, j)[2]) - 0.5, silt(i, j)[2])); h.add(s if s.volume() > 0 else shell(n, m, lambda i, j: silt(i, m - 1 - j), lambda i, j: (silt(i, m - 1 - j)[0], floor(silt(i, m - 1 - j)[2]) - 0.5, silt(i, m - 1 - j)[2])), "mud", "silt")
    for x, z in ((-0.5, e + 0.9), (0.42, e + 1.2), (-0.1, e + 1.6)):
        y = min(h.ground(x + a, z + b) for a in (-0.15, 0.15) for b in (-0.15, 0.15)); b = r.uniform(0.2, 0.32); tall = r.uniform(0.16, 0.26); lean = r.normal(0, 0.05, 2); h.add(hull([(x + b * u * math.cos(TAU * i / 6 + u) * r.uniform(0.85, 1.1) + lean[0] * v, y + v * tall, z + b * u * math.sin(TAU * i / 6 + u) * r.uniform(0.85, 1.1) + lean[1] * v) for u, v in ((1.25, -0.6), (0.95, 0.35), (0.3, 1.0)) for i in range(6)]), "brush", "tussock")
    h.place("drain", "lane mouth", 0, floor(-e), -e, (0, -1), (2 * half, roof - floor(-e))); h.place("drain", "marsh mouth", 0, floor(e), e, (0, 1), (2 * half, roof - floor(e))); h.close()

def bridge(w):
    h = House(w, (0.1, 131.0), 0.19, 0, "bridge/stream", "Stone bridge"); half = 3.75; road = lambda z: -1.675 - 0.038 * z; ends = 11.5; zs = np.linspace(-ends, ends, 15); foot = min(h.foot((0, z)) for z in (-4, 0, 4)) - 0.5
    deck = lambda z: road(z) * (1 - smooth(8, ends, abs(z))) + (h.ground(0, z) - 0.02) * smooth(8, ends, abs(z)); wide = lambda z: half + 0.7 * smooth(7, ends, abs(z))
    body = shell(2, len(zs), lambda i, j: ((-1, 1)[i] * wide(zs[j]), deck(zs[j]) + 0.02, zs[j]), lambda i, j: ((-1, 1)[i] * (wide(zs[j]) + 0.12), foot, zs[j])); shapes = []
    for c, span, spring in ((-3.0, 5.0, -4.7), (3.0, 5.0, -4.7)):
        rise = 2.15; shapes.append(rings([[(x, foot - 1, c - span / 2), (x, foot - 1, c + span / 2)] + [(x, spring + rise * math.sin(math.pi * k / 10), c + span / 2 * math.cos(math.pi * k / 10)) for k in range(11)] for x in (-9, 9)]))
    body = body - Manifold.batch_boolean(shapes, m3.OpType.Add)
    for k in range(4): c = Manifold.cube((60, 60, 2 * ends / 4)).translate((-30, -40, -ends + 2 * ends / 4 * k)); h.add((body ^ c).refine_to_length(1.7), dict(side="wall_face", top="road"), f"arch-{k}")
    for s in (-1, 1):
        for k in range(6):
            pts = np.linspace(-ends + 0.3 + (2 * ends - 0.6) * k / 6, -ends + 0.3 + (2 * ends - 0.6) * (k + 1) / 6, 4); broken = s > 0 and k == 3
            h.add(rings([[(s * (wide(z) - 0.42), deck(z) - 0.3, z), (s * (wide(z) - 0.02), deck(z) - 0.3, z), (s * (wide(z) - 0.02 + 0.02 * h.wave(z, 1, s)), deck(z) + (0.35 if broken else 0.95 - 0.5 * smooth(8, ends, abs(z))) + 0.03 * h.wave(z * 2, 2, s), z), (s * (wide(z) - 0.21), deck(z) + (0.36 if broken else 0.97 - 0.5 * smooth(8, ends, abs(z))), z), (s * (wide(z) - 0.42), deck(z) + (0.3 if broken else 0.95 - 0.5 * smooth(8, ends, abs(z))), z)] for z in pts]), STONE, f"parapet-{'east' if s > 0 else 'west'}-{k}")
        h.add(prism([(s * 3.6, -0.62), (s * 4.9, 0.0), (s * 3.6, 0.62)], foot, -2.6, [(s * 3.6, -0.55), (s * 4.3, 0.0), (s * 3.6, 0.55)]), "dressed", f"cutwater-{s}")
    for s in (-1, 1):
        for e in (-1, 1):
            x0, z0 = s * (wide(ends) - 0.24), e * (ends - 0.75); fall = deck(e * ends) - min(h.ground(s * (wide(ends) + 0.4), e * (ends + q)) for q in (0, 1, 2)); long_ = 1.6 + 0.9 * min(2.2, max(0.0, fall)); rows = []; spine = []
            for t in np.linspace(0, 1, 6):
                x, z = x0 + s * long_ * 0.34 * t ** 1.4, z0 + e * (0.75 + long_) * t; low = min(h.ground(x + a, z + b) for a in (-0.6, 0, 0.6) for b in (-0.6, 0, 0.6)); high_ = deck(e * ends) + 0.52; here = h.ground(x, z); top = max(high_ + (min(high_, here - 0.3) - high_) * smooth(0.1, 0.95, t), here + 0.45 - 0.75 * smooth(0.6, 1.0, t)); half_ = 0.27 + 0.05 * t; spine.append((x, z, top, low)); rows.append([(x - half_ * 1.5, low - 1.3, z), (x + half_ * 1.5, low - 1.3, z), (x + half_, top - 0.06, z), (x, top + 0.05, z), (x - half_, top - 0.06, z)])
            h.add(rings(rows if e < 0 else rows[::-1]), STONE, f"wing-{'east' if s > 0 else 'west'}-{'south' if e > 0 else 'north'}"); masonry_wing(h, spine, s, f"wing-stone-{'east' if s > 0 else 'west'}-{'south' if e > 0 else 'north'}")
    masonry(h, deck, wide, foot, ends)
    for e in (-1, 1):
        reach = {}
        for s in (-1, 1): reach[s] = 1.6 + 0.9 * min(2.2, max(0.0, deck(e * ends) - min(h.ground(s * (wide(ends) + 0.4), e * (ends + q)) for q in (0, 1, 2))))
        far = max(reach.values()) + 0.3; m = 9; level_ = deck(e * ends) - 0.01
        def spread(i, j):
            t = -1 + 2 * i / 8; s = -1 if t < 0 else 1; z = ends - 0.4 + (far + 0.4) * j / (m - 1); out = min(1.0, (z - ends + 0.75) / (0.75 + reach[s])); x = t * (wide(ends) - 0.24 + reach[s] * 0.34 * out ** 1.4); g = h.ground(x, e * z) - 0.07
            return x, e * z, g + max(0.0, level_ - g) * (1 - smooth(0, 1, (z - ends) / reach[s])), g
        h.add(shell(9, m, lambda i, j: (lambda q: (q[0], q[2], q[1]))(spread(i, j)), lambda i, j: (lambda q: (q[0], q[3] - 1.3, q[1]))(spread(i, j))), dict(side="wall_face", top="road"), f"approach-{'south' if e > 0 else 'north'}")
    h.skim(-4.6, 4.6, 0.7, 5.4, 0.09, "gravel", "arch-bed", 0.8); h.close()
    h.place("bridge", "stream", 0, road(0), 0, (0, 1), (7.0, 23)); h.place("arch", "south", 0, -4.7, 3, (1, 0), (5, 2.15)); h.place("arch", "north", 0, -4.7, -3, (1, 0), (5, 2.15))
def smooth(a, b, x): t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t)

def fields(w):
    r = w.rng("fields")
    lines = dict(meadow_north=[(49, 47), (55, 56), (66, 61), (80, 63), (93, 57)], meadow_road=[(46, 44.5), (54, 42.4)], croft=[(99, 53), (103, 43), (102.5, 32), (101, 24.5)], camp_east=[(36, 64), (44, 72), (47, 84), (43, 96)], west_pasture=[(-46, 68), (-49.6, 73.5), (-53.9, 73.5), (-66, 69), (-78, 58), (-88, 50), (-92, 41)], west_low=[(-38, 80), (-48, 84), (-57, 81), (-60, 70), (-64, 55.5)], high_pasture=[(-76.0, -74.6), (-78.2, -68), (-77, -60), (-76.6, -54.5)], high_west=[(-88, -112), (-99, -108), (-107, -96), (-109, -82), (-104, -70)], pass_field=[(16, -122), (28, -127), (40, -131), (46, -139), (43, -152), (34, -158)])
    gaps = dict(meadow_north=((0.42, 0.50),), croft=((0.55, 0.65),), west_pasture=((0.72, 0.78),), high_pasture=((0.48, 0.60),), high_west=((0.22, 0.30), (0.62, 0.74)), pass_field=((0.3, 0.4), (0.72, 0.8)), camp_east=((0.45, 0.6),))
    for k, (name, pts) in enumerate(lines.items()):
        drywall(w, pts, 1.05 + 0.3 * r.random(), 0.6 + 0.12 * r.random(), f"place/wall-{name}", w.rng(name), gaps.get(name, ()), broken=0.12 + 0.12 * r.random(), field=True, joined=dict(meadow_north=(False, True), croft=(True, False), west_pasture=(True, False), west_low=(False, True)).get(name, (False, False)))
        for a, b in gaps.get(name, ()):
            q = [np.array(p, float) for p in pts]; l = [np.linalg.norm(v - u) for u, v in zip(q, q[1:])]; s = (a + b) / 2 * sum(l); i = 0
            while s > l[i]: s -= l[i]; i += 1
            tumble(w, q[i] + (q[i + 1] - q[i]) * s / l[i], 9, 1.5, r, f"place/wall-{name}/gap-{i}", 0.24)
    fence(w, [(60.3, 49.2), (60.0, 53.4)], "farm/0/fence", r); fence(w, [(88.0, 36.5), (92.0, 32)], "farm/3/fence", r); fence(w, [(-98.4, 13.6), (-99.5, 19.6)], "farm/1/fence", r)

def spot(w, name, at, turn=0.0, level=None, title=""):
    return House(w, at, turn, w.ground(*at) if level is None else level, f"place/{name}", title or name)

def downhill(w, at, reach=3.0):
    dx, dz = w.ground(at[0] - reach, at[1]) - w.ground(at[0] + reach, at[1]), w.ground(at[0], at[1] - reach) - w.ground(at[0], at[1] + reach); return math.atan2(dx, dz)
def nestled(w, name, at, front, title, lift=0.08, swing=0.0):
    t = downhill(w, at) + swing; p = (at[0] + math.sin(t) * front, at[1] + math.cos(t) * front); return spot(w, name, at, t, w.ground(*p) * 0.7 + w.ground(*at) * 0.3 + lift, title)
def scrape(h, hx, hz, front):
    low = [(-hx - 0.7, -hz - 0.7), (hx + 0.7, -hz - 0.6), (hx + 0.8, hz + 0.3), (1.4, front), (-1.5, front), (-hx - 0.8, hz + 0.3)]
    h.dig(hull([(x * k + h.j(0.15), y, z * k + h.j(0.15)) for y, k in ((-0.06, 1.0), (1.0, 1.14), (8.0, 2.3)) for x, z in low]), "soil", "scrape")

def drystone_hut(h, hx, hz, t, eave, ridge, door, slits=(), fire="left", kind="shake", floor="soil", loft=False):
    h.shellwall(hx, hz, t, eave, [door, *slits], batter=0.13, rough=0.06, floor=floor, quoins=False)
    for side in ("left", "right"): h.gable(side, hx - 0.02, hz - 0.02, eave, ridge, t)
    if fire: h.flue((-1 if fire == "left" else 1) * (hx - t - 0.34), 0, 0.85, 1.15)
    h.roof(hx - 0.2, hz - 0.08, eave, ridge, kind, 0.32, 0.28, 2, 0.7, tie=False)
    if fire: s = -1 if fire == "left" else 1; h.chimney(s * (hx - t - 0.34), 0, 0.85, 1.15, -0.3, ridge + 0.45, (-s, 0))

def quarry(w):
    r = w.rng("quarry"); zs = np.linspace(17.5, 30.0, 6); floor = float(np.median([w.ground(116, z) for z in zs]))
    face = [next((float(x) for x in np.arange(117, 128, 0.25) if w.ground(x, z) > floor + 7), 121.0) for z in zs]; mid = float(np.median(face)); at = (mid, 23.75); h = House(w, at, 0.0, floor, "place/castle-quarry", "Castle Quarry"); g = lambda x, z: h.ground(x, z)
    h.dig(prism([(-7.5, -5.6), (-3, -6.4), (0.5, -6.2), (0.6, 6.0), (-3, 6.4), (-7.0, 5.2)], lambda x, z: 0.03 * h.wave(x, 0, z), 9), "cut", "floor")
    def back(deep, z0, z1):
        edge, z = [(-1.5, z0), (deep * 0.35, z0 + h.j(0.15)), (deep * 0.4, z0 + 0.7), (deep * 0.9, z0 + 0.8)], z0 + 0.8
        while z < z1 - 1.6: x = deep + h.j(0.35); n = r.uniform(0.9, 1.9); edge += [(x, z + 0.05), (x + h.j(0.1), min(z1 - 0.9, z + n))]; z += n
        return edge + [(deep * 0.5, z1 - 0.7), (deep * 0.45, z1), (-1.5, z1 - 0.2)]
    for k, (deep, y0, y1, z0, z1) in enumerate(((1.6, 0.0, 4.4, -6.0, 6.0), (3.0, 4.4, 8.6, -5.2, 5.4), (4.4, 8.6, 13.0, -4.2, 3.6))):
        h.dig(prism(back(deep, z0, z1), lambda x, z: y0 + 0.05 * h.wave(x, 0, z), y1 + 0.3), "cut", f"bench-{k}")
    h.dig(hull([(x, y, z) for x, y, z in ((-1.5, 12.8, -4.2), (4.3, 12.8, -3.3), (4.3, 12.8, 2.8), (-1.5, 12.8, 3.4), (-1.5, 32.0, -4.8), (7.2, 32.0, -4.0), (7.6, 32.0, 3.2), (-1.5, 32.0, 4.0))]), "cut", "fall-scar")
    for k in range(7):
        x, z = -5.6 + 1.5 * (k % 3) + h.j(0.35), (-4.6, 2.4, 4.2)[k // 3] + h.j(0.35); a, b, c = r.uniform(0.7, 1.3), r.uniform(0.5, 0.8), r.uniform(0.45, 0.7); low = min(0.0, *(h.ground(x + u * a / 2, z + v * b / 2) for u in (-1, 1) for v in (-1, 1))); h.add(box((x, z), a, b, low - 0.12, low + c, h.j(0.7)), "block", f"block-{k}")
    tumble(w, h.spot(-3.5, 9.0), 24, 2.4, r, "place/castle-quarry/waste", 0.42, "rubble"); x, z = -2.6, 0.2
    down = lambda x, z: min(-0.4, h.ground(x, z) - 0.5)
    for u in (-1, 1): h.add(pole((x + u * 1.15, down(x + u * 1.15, z), z), (x + u * 0.1, 4.0, z), 0.11, 0.08, 7), "timber", "shears")
    h.add(pole((x, down(x, z - 2.2), z - 2.2), (x, 3.95, z - 0.02), 0.1, 0.07, 7), "timber", "shears"); h.add(pole((x - 0.78, 1.1, z), (x + 0.78, 1.1, z), 0.11, 0.11, 8), "timber", "shears"); h.place("cave", "working face", 0, 0, 0, (-1, 0), (12, 13)); h.close()

def broken_cut(h):
    r = h.w.rng("rust-hole-rock"); high = max(h.ground(x, z) for x in (-2, 0, 2) for z in (-2, -1, 0, 2)) + 1.2; base = [(-1.4, -0.5), (-0.95, -0.5), (-0.3, -0.5), (0.35, -0.5), (0.9, -0.5), (1.4, -0.5), (1.5, 0.3), (1.6, 1.2), (1.72, 2.2), (1.86, 3.3), (2.0, 4.6), (-1.9, 4.6), (-1.8, 3.3), (-1.68, 2.2), (-1.58, 1.2), (-1.48, 0.3)]; rows = [[(x, -0.02 * z, z) for x, z in base]]; y = 1.15; ledge = 0.0
    while y < high + 0.4:
        ledge += r.uniform(0.02, 0.2) if y > 2.0 else 0.03; row = []
        for x, z in base:
            wall = 0 if 4.5 < z else 1; a = r.uniform(-0.13, 0.17) * (0.35 if y < 2.0 else 1.0) * wall; row.append((x + np.sign(x) * (ledge * 0.8 + a) * (abs(x) > 1.3) + r.uniform(-0.07, 0.07) * (abs(x) < 1.3), y + r.uniform(-0.1, 0.1) * wall, z - (ledge * 0.7 + r.uniform(-0.12, 0.2) * (y > 2.0)) * (z < 0)))
        rows.append(row); y += r.uniform(0.4, 0.75)
    s = loft(rows); return s if s.volume() > 0 else loft([q[::-1] for q in rows])

def mine(w):
    at = (-110.2, 22); y = w.ground(-107.0, 22) + 0.05; h = House(w, at, math.pi / 2, y, "place/rust-hole", "Rust Hole"); prof = lambda grow, z, bend: [(x * grow + bend, yy * grow, z) for x, yy in ((-0.74, 0.0), (0.74, 0.0), (0.80, 1.0), (0.62, 1.72), (0.1, 1.94), (-0.5, 1.80), (-0.78, 1.05))]
    tunnel = rings([prof(1.0 + 0.04 * h.wave(z, 1, 1), z, b) for z, b in ((2.4, 0), (0, 0), (-2.5, 0.12), (-5.0, 0.0), (-7.5, -0.4), (-10.0, -1.1), (-12.0, -2.0))][::-1])
    h.dig(tunnel, "cut", "drift"); h.dig(broken_cut(h), "cut", "cutting"); h.place("cave", "mouth", 0, 0, 0, (0, 1), (1.5, 1.94)); far = 6.6; bottom = min(h.foot((a, b)) for a in (-1.6, 1.6) for b in (0.6, far))
    tops = lambda q, z, y1: [(-q, bottom, z), (q, bottom, z)] + [(x, y1 if y1 is not None else h.ground(x, z) + 0.05, z) for x in (q, q / 3, -q / 3, -q)]
    h.add(loft([tops(1.25, 0.8, 0.0), tops(1.25, 2.0, -0.04), tops(1.45, 3.4, None), tops(1.6, 4.5, None), tops(1.6, 5.6, None), tops(1.5, far, None)]), "gravel", "apron")
    for k, z in enumerate((0.15, -1.6, -3.5)):
        b = 0.06 * k; lean = h.j(0.05)
        for s in (-1, 1): h.add(pole((b + s * 0.70, -0.35, z), (b + s * 0.58 + lean, 1.66, z), 0.10, 0.09, 7), "timber", f"prop-{k}")
        h.add(pole((b - 0.98, 1.72, z), (b + 0.98, 1.70, z), 0.12, 0.11, 7), "timber", f"cap-{k}")
    for s in (-1, 1): drywall(w, [h.spot(s * 1.35, 0.1), h.spot(s * 1.6, 1.9), h.spot(s * 1.95, 3.9)], 0.75 if s > 0 else 0.95, 0.6, f"place/rust-hole/revetment-{'n' if s > 0 else 's'}", h.r, cope=False, broken=0.1, step=0.8)
    rail = lambda s: (h.add(bar((s * 0.32 - 0.5, 0.03, 3.05), (s * 0.32 - 0.1, 0.03, -2.2), 0.09, 0.14), "timber", "barrow-way")); rail(-1); rail(1)
    h.add(box((-0.5, 2.6), 0.75, 1.2, 0.07, 0.72) - box((-0.5, 2.6), 0.60, 1.05, 0.28, 2), "timber", "tub"); h.close()
    spoil(w)

def spoil(w):
    r = w.rng("spoil"); tx, tz = -100.7, 26.0; n = 72; core = 0.7; high = 1.0; broad, lumps, fine, rills = Wave(r, 1.5), Wave(r, 0.7), Wave(r, 0.36), Wave(r, 0.8); ways = [(np.array(a, float), np.array(b, float), wide / 2) for q, wide in tracks() for a, b in zip(q, q[1:]) if min(math.dist(a, (tx, tz)), math.dist(b, (tx, tz))) < 40]
    def clear(x, z): return min((float(np.linalg.norm(a + (b - a) * max(0.0, min(1.0, float(((x, z) - a) @ (b - a)) / max(1e-9, float((b - a) @ (b - a))))) - (x, z))) - wide for a, b, wide in ways), default=9.0)
    g = lambda x, z: float(w.ground(x, z)); down = math.atan2(g(tx + 1, tz - 4) + g(tx + 5, tz - 4) - g(tx + 1, tz + 4) - g(tx + 5, tz + 4), 2 * (g(tx, tz) - g(tx + 5, tz)) * 8 / 5); turn = lambda a: (a - down + math.pi) % TAU - math.pi; at = lambda a, q: (tx + math.cos(a) * q, tz + math.sin(a) * q); reach = []; lobes = Wave(r, 1.1)
    for i in range(n):
        a = TAU * i / n; u = max(0.0, min(1.0, (math.radians(88) - abs(turn(a))) / math.radians(52))); goal = 3.0 + 3.8 * u * u * (3 - 2 * u) + (0.2 + 0.6 * u) * lobes(math.cos(a) * 2, math.sin(a) * 2); q = core + 0.4
        while q < goal and clear(*at(a, q + 0.1)) > 0.05: q += 0.05
        reach.append(q)
    for _ in range(2): reach = [min(reach[i], 0.25 * reach[i - 1] + 0.5 * reach[i] + 0.25 * reach[(i + 1) % n]) for i in range(n)]
    far = lambda a: float(np.interp((a % TAU) / TAU * n, range(n + 1), reach + reach[:1])); door = np.array([-103.7, 22.3]); lip = np.array([tx, tz]) + 0.95 * np.array([math.cos(down), math.sin(down)]); run = lip - door; long_ = float(np.linalg.norm(run)); run /= long_
    def worn(x, z): v = np.array([x, z]) - door; s = min(long_, max(0.0, float(v @ run))); return float(np.linalg.norm(v - run * s))
    slides = [(math.radians(d), f, wide) for d, f, wide in ((-31, 0.5, 0.17), (9, 0.38, 0.13), (38, 0.55, 0.15))]
    def lay(x, z):
        a, q = math.atan2(z - tz, x - tx), math.hypot(x - tx, z - tz); f = min(1.0, max(0.0, q - core) / (far(a) - core)); body = high * (1 - f) ** 1.3; path = min(1.0, max(0.0, worn(x, z) - 0.42) / 0.4); s = turn(a)
        rough = 0.08 * broad(x, 0, z) + 0.065 * lumps(x, 3, z) + 0.045 * fine(x, 5, z) + 0.022 * rills(s * 4.2, q * 0.16, 0) * min(1, q / 2)
        slip = sum(-0.13 * math.exp(-((s - d) / wide) ** 2 - ((f - m + 0.13) / 0.12) ** 2) + 0.16 * math.exp(-((s - d) / wide) ** 2 - ((f - m - 0.14) / 0.1) ** 2) for d, m, wide in slides)
        return g(x, z) + body + slip + rough * (0.25 + 0.75 * path) * min(1.0, (1 - f) * 9) - 0.07 * (1 - path) - 0.05 * f ** 6
    spin = [TAU * i / n for i in range(n)]; rows = [[(x, 0.0, z) for x, z in (at(a, reach[i]) for i, a in enumerate(spin))]]; low = min(g(*at(a, reach[i] * f)) for i, a in enumerate(spin) for f in (0.5, 1.0)) - 1.0; rows = [[(x, low, z) for x, _, z in rows[0]], [(x, g(x, z) - 0.07, z) for x, _, z in rows[0]]]
    for f in np.linspace(1, 0, 23)[1:-1]: rows.append([(x, lay(x, z), z) for x, z in (at(a, 0.05 + (reach[i] - 0.05) * f) for i, a in enumerate(spin))])
    rows.append([(x, lay(tx, tz), z) for x, z in (at(a, 0.05) for a in spin)]); heap = loft(rows); w.add(heap, "rubble", "place/miners-tip/heap"); laid = []; bare = Wave(r, 0.9)
    def rock(x, z, size, name, deep, tilt):
        p = shard(r, size); b = r.uniform(0, TAU); p = p @ np.array([[math.cos(b), 0, math.sin(b)], [0, 1, 0], [-math.sin(b), 0, math.cos(b)]]); e = max(0.12, size * 0.7); up = unit(np.array([lay(x - e, z) - lay(x + e, z), 2 * e, lay(x, z - e) - lay(x, z + e)]) / (2 * e) + np.array([r.normal(0, tilt), 0, r.normal(0, tilt)])); side = unit(np.cross(up, (0.3, 0, 1))); p = p @ np.array([side, up, np.cross(side, up)]); y0, y1 = float(p[:, 1].min()), float(p[:, 1].max()); under = min(lay(x, z), float(np.mean([lay(x + u * size * 0.6, z + v * size * 0.6) for u, v in ((-1, 0), (1, 0), (0, -1), (0, 1))]))); p = p + np.array([x, under - y0 - deep * (y1 - y0), z]); near = p[np.argsort(p[:, 1])[:6]]; p[:, 1] -= max(0.0, min(v[1] - min(lay(v[0], v[2]), g(v[0], v[2]) + 9) for v in near) + 0.38 * (y1 - y0)); block = hull(p)
        if min(v[1] - g(v[0], v[2]) for v in p) < 0 or not (block ^ heap).is_empty(): w.add(block, "rubble", f"place/miners-tip/{name}")
    def fits(x, z, size, close=0.47):
        a, q = math.atan2(z - tz, x - tx), math.hypot(x - tx, z - tz); f = q / far(a)
        return f < 1.06 and worn(x, z) > 0.5 + size * 0.8 and (f < 0.95 or clear(x, z) > size) and bare(turn(a) * 4.0, q * 0.22, 0) < 0.42 and all(math.hypot(x - u, z - v) > close * (size + s) for u, v, s in laid)
    def grade(f): return (0.075 + 0.17 * min(1.0, f) ** 2) * math.exp(r.normal(0, 0.3))
    count = 0
    for _ in range(4000):
        if count >= 340: break
        a = r.uniform(0, TAU); f = math.sqrt(r.random()); x, z = at(a, f * far(a)); size = grade(f) * 1.25
        if not fits(x, z, size): continue
        group = [(x, z, size)]; laid.append(group[0]); rock(x, z, size, f"stone-{count}", r.uniform(0.33, 0.66) if r.random() < 0.5 else r.uniform(0.12, 0.3), 0.18); count += 1
        for _ in range(int(r.integers(2, 26))):
            u, v, s = group[int(r.integers(len(group)))]; t = grade(math.hypot(u - tx, v - tz) / far(math.atan2(v - tz, u - tx))); b = r.uniform(0, TAU); d = (s + t) * r.uniform(0.49, 0.64); x, z = u + math.cos(b) * d, v + math.sin(b) * d
            if not fits(x, z, t): continue
            group.append((x, z, t)); laid.append(group[-1]); rock(x, z, t, f"stone-{count}", r.uniform(0.33, 0.66) if r.random() < 0.5 else r.uniform(0.1, 0.3), 0.18 if r.random() < 0.6 else 0.55); count += 1
    for k in range(110):
        a = down + math.radians(62) * (2 * r.random() - 1); q = far(a) + 0.1 + 3.9 * r.random() ** 2.2; x, z = at(a, q); size = r.uniform(0.09, 0.2) if k % 3 else r.uniform(0.26, 0.46)
        if clear(x, z) > size + 0.1 and all(math.hypot(x - u, z - v) > 0.7 * (size + s) for u, v, s in laid): laid.append((x, z, size)); rock(x, z, size, f"stray-{k}", r.uniform(0.25, 0.55), 0.12)
    side = np.array([-run[1], run[0]]); s = long_ * 0.3
    for k, (m, off, wide) in enumerate(((1.5, 0.03, 0.26), (1.35, -0.05, 0.23), (1.05, 0.06, 0.25))):
        if s + m > long_ + 0.25: break
        a, b = door + run * s + side * (off + r.uniform(-0.04, 0.04)), door + run * (s + m) + side * off; ya, yb = lay(*a), lay(*b); lift = max(max(lay(*(a + (b - a) * t)) - ya - (yb - ya) * t for t in np.linspace(0, 1, 9)), 0.0); w.add(bar((a[0], ya + lift + 0.015, a[1]), (b[0], yb + lift + 0.015, b[1]), wide, 0.08, twist=r.uniform(-0.04, 0.04)), "timber", f"place/miners-tip/plank-{k}"); s += m + r.uniform(0.02, 0.1)
    c = lip - run * 0.75 + side * 0.98; y = lay(*c); b = math.atan2(run[1], run[0]) + 0.5; put = lambda s, dx=0.0, dy=0.0, dz=0.0: w.add(s.rotate((9, 0, -13)).rotate((0, -math.degrees(b), 0)).translate((c[0] + dx, y + 0.17 + dy, c[1] + dz)), "timber", "place/miners-tip/barrow")
    put(hull([(x, yy, z) for x, yy, z in ((-0.36, 0, -0.2), (0.34, 0, -0.17), (-0.36, 0, 0.2), (0.34, 0, 0.17), (-0.44, 0.27, -0.3), (0.44, 0.27, -0.26), (-0.44, 0.27, 0.3), (0.44, 0.27, 0.26))]) - hull([(x, yy, z) for x, yy, z in ((-0.29, 0.07, -0.13), (0.27, 0.07, -0.1), (-0.29, 0.07, 0.13), (0.27, 0.07, 0.1), (-0.38, 0.3, -0.23), (0.38, 0.3, -0.19), (-0.38, 0.3, 0.23), (0.38, 0.3, 0.19))]))
    put(bar((-1.0, 0.0, 0.25), (0.75, -0.02, 0.13), 0.07, 0.08)); put(bar((-0.55, 0.0, -0.25), (0.75, -0.02, -0.13), 0.07, 0.08))
    q = lip + side * 0.7 - run * 0.05; y = lay(*q); w.add(round_((0, 0), 0.21, -0.035, 0.035, sides=12).rotate((14, 0, 9)).translate((float(q[0]), y + 0.05, float(q[1]))), "timber", "place/miners-tip/barrow-wheel")

def kiln(w):
    at = beside(w, (114, 52), 3.0, 7.0); h = spot(w, "lime-kiln", at, -math.pi / 2, w.ground(at[0] - 3.4, at[1]) + 0.05, "Lime Kiln"); foot = h.foot((2.5, 2.5), (-2.5, 2.5), (2.5, -2.5), (-2.5, -2.5)); rows = []
    for y, q in ((foot, 2.75), (0, 2.6), (1.5, 2.45), (3.0, 2.25), (4.4, 2.08)): rows.append([(x * q * (1 + 0.012 * h.wave(x * 2, y, z * 2)), y + (0.08 * h.wave(x, 9, z) if y > 4 else 0), z * q * (1 + 0.012 * h.wave(z * 2, y, x * 2))) for x, z in outline([(-1, -1), (1, -1), (1, 1), (-1, 1)], 0.5, 0.12)])
    pot = loft([[(math.cos(TAU * k / 12) * r, y, math.sin(TAU * k / 12) * r) for k in range(12)] for y, r in ((0.35, 0.42), (1.2, 0.72), (2.8, 1.18), (5.2, 1.22))]); eye = rings([[(x * q, y * (0.4 + 0.6 * q), z) for x, y in ((-0.95, -0.05), (0.95, -0.05), (0.95, 1.25), (0.62, 1.75), (0, 1.95), (-0.62, 1.75), (-0.95, 1.25))] for z, q in ((3.2, 1.0), (1.6, 0.8), (0.3, 0.34))][::-1])
    h.add(loft(rows) - pot - eye, STONE, "tower"); h.place("arch", "draw", 0, 0, 2.6, (0, 1), (1.9, 1.95)); h.place("hearth", "pot", 0, 0.35, 0, (0, 1), (0.8, 4)); ramp = [(-1.4, -2.2), (1.4, -2.2), (1.7, -7.5), (-1.6, -7.5)]
    h.add(prism(ramp, foot, lambda x, z: 4.2 + (z + 2.2) * (4.2 - h.ground(0, -7.5)) / 5.3 + 0.05 * h.wave(x, 0, z)), dict(side="rubble", top="road"), "ramp"); tumble(w, h.spot(3.6, 2.4), 12, 1.6, h.r, "place/lime-kiln", 0.26, "rubble"); h.close()

def charcoal(w):
    h = spot(w, "black-hearths", (-104, 66), 0.0, None, "Black Hearths")
    for k, (x, z, rad) in enumerate(((-3.2, -2.6, 2.7), (2.6, -0.8, 2.4), (-0.6, 3.9, 2.9))):
        y = h.ground(x, z) - 0.12; h.dig(loft([[(x + math.cos(TAU * i / 14) * q * (1 + 0.04 * h.wave(i, k, 0)), yy, z + math.sin(TAU * i / 14) * q * (1 + 0.04 * h.wave(i, k, 0))) for i in range(14)] for yy, q in ((y, rad), (y + 0.5, rad + 0.35), (y + 4, rad + 2.6))]), "soil", f"hearth-{k}")
        h.add(prism([(x + math.cos(TAU * i / 14) * rad * 0.99, z + math.sin(TAU * i / 14) * rad * 0.99) for i in range(14)], y - 3.5, y), "soil", f"platform-{k}")
        if k == 0: h.add(h.lump(x, y, z, 1.7, 1.75, 1.6, 14), "soil", "clamp"); h.add(h.lump(x, y + 1.62, z, 0.34, 0.24, 0.32, 8), "soil", "clamp")
        if k == 1:
            for i in range(26):
                a = TAU * i / 26; q = 1.25 + h.j(0.08); h.add(pole((x + math.cos(a) * q, y - 0.05, z + math.sin(a) * q), (x + math.cos(a) * 0.32, y + 1.35 + h.j(0.12), z + math.sin(a) * 0.32), 0.075, 0.055, 5, steps=1), "timber", f"half-built-{i // 7}")
    stack(h, 5.8, 3.6, 2.6); h.close()

def shack(w):
    h = nestled(w, "burners-shack", (-98, 70), 2.2, "Burner's Shack", swing=0.2); hx, hz = 1.9, 1.45; f = h.foot((hx, hz), (-hx, hz), (hx, -hz), (-hx, -hz))
    h.add(loft([[(x, y, z) for x, z in outline([(-hx - 0.25, -hz - 0.25), (hx + 0.25, -hz - 0.25), (hx + 0.25, hz + 0.25), (-hx - 0.25, hz + 0.25)], 0.8)] for y in (f, 0.0, 0.16)]), FOOT, "plinth"); scrape(h, hx, hz, 3.6)
    for x in (-hx, hx):
        for z in (-hz, hz): h.add(pole((x, 0.1, z), (x + h.j(0.05), 1.75 if z < 0 else 2.35, z), 0.1, 0.09, 7), "timber", "post")
    d = opening("door", "front", -0.7, 0.17, 1.07, 1.85); h.boards("front", hx + 0.1, hz + 0.1, 0.1, 2.3, [d, opening("slit", "front", 0.95, 1.35, 0.4, 0.3)]); h.boards("back", hx + 0.1, hz + 0.1, 0.1, 1.72, []); top = lambda z: 1.72 + (z + hz + 0.45) * 0.94 / (2 * hz + 0.95)
    for s in (-1, 1):
        z = -hz - 0.06; k = 0
        while z < hz + 0.02: e = min(hz + 0.06, z + h.r.uniform(0.2, 0.3)); x = s * (hx + 0.12 + 0.03 * (k % 2)); h.add(hull([(x + a, y, q) for a in (-0.04, 0.04) for q, y in ((z - 0.012, 0.08), (e + 0.012, 0.08), (z - 0.012, top(z)), (e + 0.012, top(e)))]), "timber", f"boards-{'right' if s > 0 else 'left'}"); z = e; k += 1
    for z, y in ((hz, 2.38), (-hz, 1.78)): h.add(pole((-hx - 0.3, y, z), (hx + 0.3, y - 0.04, z), 0.09, 0.08, 7), "timber", "plate")
    for k in range(5): x = -hx + 2 * hx * k / 4; h.add(pole((x, 1.72, -hz - 0.35), (x + h.j(0.04), 2.62, hz + 0.4), 0.06, 0.05, 6), "timber", "rafter")
    lean(h, -hx - 0.3, hx + 0.35, hz + 0.5, 2.62, -hz - 0.45, 1.68, "roof", 7); h.bed(0.75, -0.85, "x", 0.16); h.step(-0.7, hz + 0.5, 1.2, 0.5, -0.08); h.add(loft([[(1.35 + math.cos(TAU * k / 9) * r, y, 0.85 + math.sin(TAU * k / 9) * r) for k in range(9)] for y, r in ((0.05, 0.36), (0.45, 0.34))]) - round_((1.35, 0.85), 0.2, 0.2, 2, sides=9), "lower_course", "hearth"); h.place("hearth", "fire", 1.35, 0.2, 0.85, (-1, 0), (0.4, 0.3)); h.close()

def shrine(w):
    h = spot(w, "wayside-shrine", (-93, -74), downhill(w, (-93, -74)), None, "Wayside Shrine"); f = h.foot((0.7, 0.6), (-0.7, -0.6)); body = loft([[(x * q * (1 + 0.02 * h.wave(x * 4, y, z * 4)), y, z * q * (1 + 0.02 * h.wave(z * 4, y, x * 4))) for x, z in outline([(-0.7, -0.55), (0.7, -0.55), (0.7, 0.55), (-0.7, 0.55)], 0.45, 0.06)] for y, q in ((f, 1.06), (0.35, 1.03), (0.9, 0.95), (1.45, 0.9))])
    niche = arch((0, 0.02), (0, 1), 0.62, 0.55, 1.2, 0.55); h.add(body - niche, STONE, "body"); h.place("arch", "niche", 0, 0.55, 0.5, (0, 1), (0.62, 0.8))
    h.add(hull([(x, y, z) for x, y, z in ((-0.86, 1.42, -0.7), (0.88, 1.43, -0.68), (0.85, 1.42, 0.74), (-0.84, 1.44, 0.72), (-0.86, 1.52, -0.7), (0.88, 1.53, -0.68), (0.85, 1.52, 0.74), (-0.84, 1.54, 0.72), (0.03, 1.93, -0.72), (-0.02, 1.95, 0.76))]), "roof", "cap"); h.add(loft([[(math.cos(TAU * k / 7) * r, y, 0.12 + math.sin(TAU * k / 7) * r) for k in range(7)] for y, r in ((0.5, 0.1), (0.62, 0.13), (0.72, 0.09))]), "dressed", "lamp")
    h.step(0, 1.0, 1.3, 0.6, h.ground(0, 1.0) + 0.09, "kneeling-stone"); trough(h, 1.9, 0.2, 0.2, 1.4)

def fallen_bridge(w):
    c = (80, 88); h = House(w, c, 0.0, 0.0, "place/fallen-bridge", "Fallen Bridge"); r = h.r; bank = max(h.ground(0, 9), h.ground(0, -9)); f = min(h.foot((0, z)) for z in np.linspace(-9, 9, 10)); top = bank + 0.75
    for s, tip in ((-1, 1.75), (1, 1.7)):
        z0, z1 = sorted((s * 9.0, s * tip)); zs = np.linspace(z0, z1, 7); stump = shell(2, 7, lambda i, j: ((-1, 1)[i] * 1.5, top - 0.5 * (abs(zs[j]) / 9) ** 2 + 0.05 * h.wave(i * 3, 0, zs[j]), zs[::-1][j] if False else zs[j]) , lambda i, j: ((-1, 1)[i] * 1.62, f, zs[j]))
        if stump.volume() < 0: stump = Manifold()
        vault = rings([[(x, f - 1, s * 1.0 - 0.0), (x, f - 1, s * 5.4)] + [(x, top - 3.4 + 2.55 * math.sin(math.pi * k / 8), s * (3.2 + 2.2 * math.cos(math.pi * k / 8))) for k in range(9)] for x in (-4, 4)]); vault = vault if vault.volume() > 0 else rings([[(x, f - 1, s * 1.0), (x, f - 1, s * 5.4)] + [(x, top - 3.4 + 2.55 * math.sin(math.pi * k / 8), s * (3.2 + 2.2 * math.cos(math.pi * k / 8))) for k in range(9)] for x in (4, -4)])
        pier = hull([(x, y, s * z) for x in (-1.6, 1.6) for y in (f, top - 1.0) for z in (1.75, 2.75)] + [(-2.4, f, s * 2.2), (-2.4, top - 2.4, s * 2.2)]); bite = hull([(a + 0.5, top + b, s * d) for a, b, d in ((-2.6, 1, 0.8), (0.4, 1, 0.8), (-2.4, 1, 3.0), (-0.4, 1, 2.5), (-2.6, -0.9, 0.9), (-0.2, -0.45, 0.8))])
        h.add((stump - vault) + pier - bite, dict(side="wall_face", top="road"), f"stump-{'south' if s > 0 else 'north'}")
        for e in (-1, 1):
            if s * e > 0: h.add(bar((e * 1.32, top - 0.1, s * 8.8), (e * 1.32, top + 0.32, s * 4.2), 0.34, 1.0), STONE, f"parapet-{'south' if s > 0 else 'north'}")
    y = h.ground(-3, 1); h.add(bar((-2.4, y + 0.1, -0.6), (-6.2, y - 0.1, 1.6), 1.5, 1.3, twist=0.3), "wall_face", "fallen-pier"); tumble(w, (80, 88), 26, 3.2, r, "place/fallen-bridge", 0.44, "block"); h.place("bridge", "gap", 0, top, 0, (0, 1), (3.0, 3.5))

def beck_arch(w):
    c = (-66.5, 76.21); splay = lambda z: 0.2 + 0.35 * (z / 5.2) ** 2; h = House(w, c, 1.37, 0.0, "place/beck-arch", "Beck Arch"); f = min(h.foot((0, z)) for z in (-4, 0, 4)) - 0.4; e = 5.2; a, b = h.ground(0, -e), h.ground(0, e); bed = min(h.ground(0, z) for z in np.linspace(-3, 3, 13)); bend = 1.4; pitch = min(0.31 - abs(b - a) / (2 * e), (max(a, b, bed + 2.6) + 0.55 - (a + b) / 2) / (e - bend / 2)); zs = np.linspace(-e, e, 27); deck = lambda z: (a + (b - a) * (z + e) / (2 * e)) + 0.05 + pitch * (e - bend / 2 - (z * z / (2 * bend) if abs(z) < bend else abs(z) - bend / 2)); crown = deck(0)
    body = shell(2, 27, lambda i, j: ((-1, 1)[i] * (1.55 + splay(zs[j])), deck(zs[j]), zs[j]), lambda i, j: ((-1, 1)[i] * (1.68 + splay(zs[j])), f, zs[j])); spring = min(bed + 0.5, crown - 2.3); void = rings([[(x, f - 1, -2.3), (x, f - 1, 2.3)] + [(x, spring + (crown - 0.55 - spring) * math.sin(math.pi * k / 10), 2.3 * math.cos(math.pi * k / 10)) for k in range(11)] for x in (-4, 4)])
    for k in range(2): h.add((body - void) ^ Manifold.cube((20, 80, 10)).translate((-10, -60, -10 if k == 0 else 0)), dict(side="wall_face", top="road"), f"arch-{k}")
    for s in (-1, 1):
        for k in range(3):
            pts = np.linspace(-e + 0.2 + k * (2 * e - 0.4) / 3, -e + 0.2 + (k + 1) * (2 * e - 0.4) / 3, 5); t = lambda z: 0.62 - (0.35 if s > 0 and k == 1 else 0) - 0.42 * smooth(3.7, 5.0, abs(z))
            h.add(rings([[(s * (1.42 + splay(z)) - 0.24, deck(z) - 0.35, z), (s * (1.42 + splay(z)) + 0.14, deck(z) - 0.35, z), (s * (1.42 + splay(z)) + 0.12, deck(z) + t(z) + 0.04 * h.wave(z * 2, s, 0), z), (s * (1.42 + splay(z)) - 0.22, deck(z) + t(z) + 0.04 * h.wave(z * 2, s, 4), z)] for z in pts]), STONE, f"parapet-{'a' if s < 0 else 'b'}-{k}")
    r = w.rng("beck-arch-stones"); top = crown - 0.55; third = (2 * e - 0.4) / 6; low_ = lambda s, z: s > 0 and abs(z) < third; wall = lambda s, z: deck(z) + (0.27 if low_(s, z) else 0.62) - 0.42 * smooth(3.7, 5.0, abs(z)) - 0.05
    outside = lambda s, z, y: 1.42 + splay(z) + (0.14 if s > 0 else 0.24) if y > deck(z) - 0.05 else 1.55 + splay(z) + 0.13 * (deck(z) - y) / (deck(z) - f)
    def solid(p, q, low, high):
        if any(low < deck(v) - 0.05 < high - 0.02 and high - deck(v) < 0.03 for v in (p, q)): return True
        return not any(abs(v) < 2.42 and (y < spring or (v / 2.44) ** 2 + ((y - spring) / (top - spring + 0.14)) ** 2 < 1) for v in (p, (p + q) / 2, q) for y in (low, high))
    long = 2 * e - 0.5
    for s in (-1, 1):
        name = "a" if s < 0 else "b"; at = lambda u: u - e + 0.25
        facing(h, r, lambda u, y: (np.array([s * outside(s, at(u), y), y, at(u)]), np.array([s, 0.0, 0.0])), long, lambda u: h.ground(s * (1.8 + splay(at(u))), at(u)) - 0.3, lambda u: deck(at(u)) - 0.06, f"stone-{name}", (0.5, 1.05), (0.26, 0.4), keep=lambda p, q, low, high: solid(at(p), at(q), low, high))
        for tag, x, way in (("rail", lambda z: s * (1.42 + splay(z) + (0.14 if s > 0 else 0.24)), s), ("inside", lambda z: s * (1.42 + splay(z) - (0.24 if s > 0 else 0.14)), -s)):
            u = 0.0
            while u < long - 0.1:
                stop = min(long, u + r.uniform(0.45, 0.95)); stop = long if long - stop < 0.3 else stop; o = r.uniform(0.015, 0.045); pts = []
                for v, g in ((u, 0.008), (stop, -0.008)):
                    for y, c in ((deck(at(v)) - 0.09, 0.01), (wall(s, at(v)), -0.01)): z = at(v) + g; pts += [(x(z) - way * 0.1, y + c, z), (x(z) + way * (o + r.uniform(-0.01, 0.01)), y + 2 * c, z + 2 * g)]
                if low_(s, at(u)) == low_(s, at(stop)): h.add(hull(pts), "wall_face", f"{tag}-{name}")
                u = stop
        for k in range(11):
            p, q = math.pi * k / 11 + 0.006, math.pi * (k + 1) / 11 - 0.006; deep = 0.42 if k == 5 else r.uniform(0.3, 0.37); front = 0.08 if k == 5 else r.uniform(0.04, 0.065); pts = []
            for t in (p, q):
                v = unit(np.array([math.cos(t) / 2.3, math.sin(t) / (top - spring)]))
                for d in (-0.02, deep): z, y = 2.3 * math.cos(t) + v[0] * d, spring + (top - spring) * math.sin(t) + v[1] * d; x = outside(s, z, min(y, deck(z) - 0.06)); pts += [(s * (x - 0.3), y, z), (s * (x + front), y, z)]
            h.add(hull(pts), "dressed", f"voussoir-{name}")
        z = -e + 0.25
        while z < e - 0.4:
            stop = min(e - 0.25, z + r.uniform(0.4, 0.85)); stop = e - 0.25 if e - 0.25 - stop < 0.3 else stop
            if not low_(s, z) and not low_(s, stop): up = r.uniform(0.08, 0.15); h.add(hull([(s * (1.42 + splay(q)) - 0.05 + v * (0.22 if y < 0 else 0.19), wall(s, q) + y, q) for q in (z + 0.008, stop - 0.008) for v in (-1, 1) for y in (-0.06, up)]), "dressed", f"cope-{name}")
            z = stop
    h.place("bridge", "crossing", 0, deck(0), 0, (0, 1), (2.76, 10.4)); h.place("arch", "span", 0, spring, 0, (1, 0), (4.6, crown - 0.55 - spring))

def slabs(w, name, at, places, size, title, kind="dressed"):
    h = spot(w, name, at, 0.0, None, title)
    for k, (x, z, t, up) in enumerate(places):
        a, b = size[0] * h.r.uniform(0.8, 1.2), size[1] * h.r.uniform(0.85, 1.15); g = h.ground(x, z); n = [(math.cos(TAU * i / 7 + 0.3) * a / 2 * h.r.uniform(0.85, 1.1), math.sin(TAU * i / 7 + 0.3) * b / 2 * h.r.uniform(0.85, 1.1)) for i in range(7)]; c, s = math.cos(t), math.sin(t)
        h.add(prism([(x + u * c + v * s, z - u * s + v * c) for u, v in n], g - 0.7, g + up), kind, f"stone-{k}")
    return h

def cairn(w, name, title, at, rad, tall, extra):
    h = spot(w, name, at, 0.0, None, title); r = h.r; y = -0.25; k = 0
    while y < tall:
        q = rad * (1 - 0.66 * (max(0, y) / tall) ** 1.25); n = max(1, round(TAU * q * 0.8 / 0.46))
        for i in range(n):
            a = TAU * (i + 0.5 * (k % 2)) / n + h.j(0.12); s = 0.31 * (1 - 0.3 * max(0, y) / tall) * r.uniform(0.85, 1.2); p = np.sign(r.normal(size=(16, 3))) * r.uniform(0.55, 1.0, (16, 3)) * (s * 0.95, s * 0.55, s * 0.85); c0, s0 = math.cos(a + 1.57), math.sin(a + 1.57); p = np.stack([p[:, 0] * c0 - p[:, 2] * s0, p[:, 1], p[:, 0] * s0 + p[:, 2] * c0], 1); b = h.ground(math.cos(a) * q * 0.72, math.sin(a) * q * 0.72)
            h.add(hull(p + np.array([math.cos(a) * q * 0.72, y + 0.12 + (b if y < 0.1 else 0), math.sin(a) * q * 0.72])), "block", f"course-{k // 3}")
        y += 0.23; k += 1
    h.add(loft([[(math.cos(TAU * i / 9) * q, yy, math.sin(TAU * i / 9) * q) for i in range(9)] for yy, q in ((h.foot((0, 0)), rad * 0.9), (0, rad * 0.86), (tall * 0.55, rad * 0.55), (tall - 0.05, rad * 0.2))]), "rubble", "heart")
    h.add(hull(np.sign(r.normal(size=(14, 3))) * r.uniform(0.6, 1, (14, 3)) * (0.3, 0.13, 0.24) + (0.03, tall + 0.02, 0)), "block", "cap"); h.add(hull(np.sign(r.normal(size=(12, 3))) * r.uniform(0.6, 1, (12, 3)) * (0.15, 0.13, 0.13) + (-0.02, tall + 0.22, 0.03)), "block", "cap")
    if extra == "seat": h.add(box((rad + 0.45, 0.3), 0.45, 1.1, h.foot((rad + 0.4, 0.3)), h.ground(rad + 0.4, 0.3) + 0.44, 0.15), "dressed", "seat")
    if extra == "cache": g = h.ground(-rad - 0.1, 0); h.add(box((-rad - 0.35, 0), 0.9, 0.85, g - 1, g + 0.62, 0.2) - box((-rad - 0.55, 0), 0.8, 0.45, g + 0.05, g + 0.44, 0.2), "dressed", "cache"); h.place("room", "cache", -rad - 0.75, g + 0.05, 0, (-1, 0), (0.45, 0.4))
    if extra == "post": h.add(pole((0, tall - 0.8, 0), (0.12, tall + 1.3, 0.05), 0.08, 0.06, 7), "timber", "post"); h.add(bar((0.0, tall + 0.95, 0.04), (0.85, tall + 1.0, 0.3), 0.06, 0.2), "timber", "arm")

def slip_hut(w):
    at = beside(w, (113, 74), 3.3, 4.0); h = House(w, at, 0.5, w.ground(*at) - 0.35, "place/drowned-hut", "Drowned Hut"); hx, hz, t = 2.2, 1.9, 0.55; keep = h.put; a = np.array([1.0, 0, 0]); ang = 13.0
    h.put = lambda s: keep(s.rotate((4.0, 0.0, -ang)))
    h.shellwall(hx, hz, t, 2.0, [opening("door", "front", -0.4, 0.05, 1.07, 1.75)], foot=-3.2, quoins=False, rough=0.07, tops=lambda x, z: 1.95 - (1.35 * max(0, min(1, (x + 0.2) / 1.6)) if z < 0.5 else 0.4 * max(0, x) / 2) + 0.07 * h.wave(x, 0, z))
    for k in range(3): h.add(pole((0.65 + k * 0.42, 1.6 - 0.1 * k, hz - 0.3), (0.55 + k * 0.4, -0.35, -0.1 - 0.25 * k), 0.08, 0.06, 6), "timber", f"rafter-{k}")
    h.add(pole((-hx + 0.15, 1.9, -0.1), (1.1, -0.4, -0.8), 0.1, 0.08, 7), "timber", "ridge"); h.dig(hull([(x, y, z) for x, y, z in ((-1.4, 0.03, -1.1), (1.2, 0.03, -1.1), (-1.6, 0.03, 2.0), (0.8, 0.03, 2.0), (-2.6, 0.95, 6.2), (1.6, 0.95, 6.2), (-1.5, 3, -1.2), (1.3, 3, -1.2), (-3.2, 4.0, 6.4), (2.4, 4.0, 6.4))]), "gravel", "doorway"); h.put = keep; tumble(w, h.spot(2.6, -1.6), 20, 1.9, h.r, "place/drowned-hut", 0.34); h.close()

def peat(w):
    h = spot(w, "peat-cuttings", beside(w, (-40, 74), 5.6, 8.0), 0.35, None, "Peat Cuttings")
    for k in range(3): z0 = -6 + k * 0.6; y = 0.25 - 0.32 * (k + 1); h.dig(prism([(-3.6 + 1.7 * k, z0), (3.6, z0 + h.j(0.3)), (3.5, 5.6 - k * 0.7), (-3.5 + 1.7 * k, 5.8 - k * 0.6)], y - 0.0, 3), "soil", f"step-{k}")
    for k in range(4):
        x, z = 5.0 + 0.3 * (k % 2), (-3.9, -1.7, 2.9, 5.1)[k]; g = h.ground(x, z)
        for row in range(3):
            for i in range(4 - row): h.add(box((x + h.j(0.05), z - 0.5 + 0.32 * i + 0.16 * row), 0.62, 0.26, g - 0.1 + 0.24 * row, g + 0.25 + 0.24 * row, h.j(0.1)), "soil", f"turves-{k}")
    h.close()

def beside(w, at, rad, reach=2.0):
    lines = [(np.array(a, float), np.array(b, float), wide) for q, wide in tracks() for a, b in zip(q, q[1:]) if min(math.dist(a, at), math.dist(b, at)) < 60]; best = []
    def off(x, z):
        out = 9.0
        for a, b, wide in lines:
            d = b - a; t = max(0.0, min(1.0, float(((x, z) - a) @ d) / max(1e-9, float(d @ d)))); out = min(out, float(np.linalg.norm(a + d * t - (x, z))) - min(wide, 4) / 2)
        return out
    for q in np.arange(0.0, reach + 0.01, 0.25):
        for k in range(24):
            x, z = at[0] + math.cos(TAU * k / 24) * q, at[1] + math.sin(TAU * k / 24) * q
            if off(x, z) >= rad + 0.3: ring = [w.ground(x + math.cos(TAU * i / 8) * rad, z + math.sin(TAU * i / 8) * rad) for i in range(8)]; best.append((max(ring) - min(ring) + 0.1 * q, x, z))
    if not best: raise ValueError(f"no room beside the way at {at}")
    return min(best)[1:]

def waymark(w, k, at, form):
    rad = {"broad": 0.62, "pair": 0.6, "fallen": 0.6}.get(form, 0.45); way = at; at = beside(w, at, rad); h = spot(w, f"waymark-{k + 1}", at, 0.0, None, f"Waymark {k + 1}"); r = h.r
    def stone(x, y, z, a, b, c, name): h.add(hull(np.sign(r.normal(size=(18, 3))) * r.uniform(0.62, 1.0, (18, 3)) * (a / 2, b / 2, c / 2) + (x, y, z)), "block", name)
    def pile(x0, z0, q0, tall, lean=0.0, name="pile"):
        g = h.ground(x0, z0); low = h.foot((x0 - q0 * 0.6, z0), (x0 + q0 * 0.6, z0), (x0, z0 - q0 * 0.6), (x0, z0 + q0 * 0.6)); y = 0.0; j = 0
        h.add(loft([[(x0 + lean * max(0, yy) + math.cos(TAU * i / 8) * q, g + yy, z0 + math.sin(TAU * i / 8) * q) for i in range(8)] for yy, q in ((low - g, q0 * 0.7), (0, q0 * 0.68), (tall * 0.92, q0 * 0.24))]), "rubble", f"{name}-heart")
        while y < tall:
            q = q0 * (1 - 0.6 * y / tall) * 0.66; n = max(3, round(TAU * q / 0.34))
            for i in range(n):
                a = TAU * (i + 0.5 * (j % 2)) / n + h.j(0.15); x, z = x0 + lean * y + math.cos(a) * q, z0 + math.sin(a) * q; b = min(g, h.ground(x, z)) if j == 0 else g; stone(x, b + y + 0.08, z, 0.36 * r.uniform(0.85, 1.15), 0.27, 0.32, f"{name}-{j // 2}")
            y += 0.19; j += 1
        return g + tall
    if form == "finger": y = pile(0, 0, 0.45, 0.55); h.add(bar((0.0, y - 0.25, 0), (0.07, y + 0.42, 0.03), 0.24, 0.11, up=(0, 0, 1), end=(0.13, 0.08)), "dressed", "finger")
    if form == "broad": y = pile(0, 0, 0.62, 0.5); stone(0.05, y + 0.06, 0, 1.05, 0.2, 0.75, "table")
    if form == "horns":
        y = pile(0, 0, 0.45, 0.6)
        for u in (-1, 1): h.add(bar((u * 0.1, y - 0.2, 0), (u * 0.3, y + 0.34, 0.02 * u), 0.15, 0.12, up=(0, 0, 1), end=(0.09, 0.08)), "dressed", "horn")
    if form == "fallen":
        y = pile(0, 0, 0.6, 0.3); dx, dz = unit((at[0] - way[0], at[1] - way[1]))
        for i in range(16): d = 0.55 + 1.5 * r.random() ** 0.8; v = h.j(0.12 + 0.28 * d); x, z = dx * d - dz * v, dz * d + dx * v; b = r.uniform(0.7, 1.25); low = min(h.ground(x + a, z + c) for a in (-0.12, 0.12) for c in (-0.12, 0.12)); stone(x, low + 0.06, z, 0.36 * b, 0.26 * b, 0.3 * b, "spill")
    if form == "pair": pile(-0.33, 0.05, 0.36, 0.85, 0.0, "tall"); pile(0.36, -0.05, 0.33, 0.42, 0.0, "short")
    if form == "leaner": y = pile(0, 0, 0.45, 0.8, 0.16); stone(0.15, y + 0.06, 0, 0.5, 0.22, 0.4, "cap")
    if form == "window":
        g = max(h.ground(u * 0.3, 0) for u in (-1, 1)); low = h.foot((-0.3, 0), (0.3, 0))
        for u in (-1, 1): h.add(bar((u * 0.33, low, 0), (u * 0.27, g + 0.50, 0), 0.3, 0.36, up=(0, 0, 1), end=(0.22, 0.3)), "dressed", "jamb"); stone(u * 0.42, min(g, h.ground(u * 0.42, 0.25)) + 0.08, 0.22, 0.4, 0.3, 0.34, "chock")
        stone(0, g + 0.57, 0, 1.0, 0.24, 0.44, "lintel"); stone(0.06, g + 0.75, 0, 0.36, 0.22, 0.3, "cap")
    if form == "stump": y = pile(0, 0, 0.45, 0.5); g = y - 0.5; h.add(pole((0, g - 0.6, 0), (-0.05, g + 1.1, 0.04), 0.09, 0.07, 7), "timber", "stake")

WAYMARKS = (((-171, 18), "finger"), ((-187, -3), "broad"), ((-196, -31), "horns"), ((-203, -51), "fallen"), ((-201, -75), "window"), ((194, -83), "pair"), ((188, -65), "leaner"), ((188, -49), "stump"))

def small(w):
    r = w.rng("small")
    h = nestled(w, "spring-bothy", beside(w, (-101, -68), 3.0, 8.0), 2.6, "Spring Bothy", swing=0.12); drystone_hut(h, 2.5, 1.7, 0.6, 1.85, 3.0, opening("door", "front", 0.3, 0.03, 1.07, 1.72), [opening("slit", "back", 0.8, 1.0, 0.3, 0.35)]); scrape(h, 2.5, 1.7, 6.6); h.bed(1.2, -0.65, "x"); h.step(0.3, 2.1, 1.2, 0.5, 0.0); h.close()
    h = nestled(w, "clansmens-bothy", beside(w, (-150, -152), 3.3, 6.0), 2.7, "Clansmen's Bothy", swing=-0.15); drystone_hut(h, 2.75, 1.75, 0.68, 1.75, 2.85, opening("door", "front", -0.5, 0.03, 1.07, 1.66), [opening("slit", "right", 0.2, 1.0, 0.25, 0.3)], "left", "thatch"); scrape(h, 2.75, 1.75, 4.4)
    h.bed(1.35, -0.6, "x"); h.cask(-0.1, 0.0, -0.75, 0.24, 0.6); stack(h, 1.6, 2.5, 1.5); h.step(-0.5, 2.15, 1.1, 0.5, 0.0); h.close()
    drywall(w, [(-56, 53.2), (-49, 59.2), (-40, 63.2), (-31, 68.2), (-24, 73.2)], 1.2, 0.7, "place/broken-wall", w.rng("broken-wall"), ((0.27, 0.34), (0.62, 0.70)), broken=0.16, field=True); tumble(w, (-49, 59.2), 12, 1.6, r, "place/broken-wall/gap-a", 0.26); tumble(w, (-34, 66.7), 14, 1.8, r, "place/broken-wall/gap-b", 0.26)
    drywall(w, [(121, 52), (119.5, 57), (118, 62)], 1.25, 0.7, "place/torn-wall/north", w.rng("torn-a"), broken=0.18, field=True); drywall(w, [(112, 86), (111, 91), (108, 95)], 1.2, 0.7, "place/torn-wall/south", w.rng("torn-b"), broken=0.18, field=True); tumble(w, (117, 65), 18, 2.6, r, "place/torn-wall/north-end", 0.3); tumble(w, (113, 83), 16, 2.4, r, "place/torn-wall/south-end", 0.3)
    px, pz = -73.294, -104.83; drywall(w, [(px + a, pz + b) for a, b in ((-2.6, 2.8), (2, 3), (3.4, 0), (1.6, -3), (-2.6, -3), (-3.9, -0.4), (-3.3, 1.4))], 1.25, 0.62, "place/lambing-pen", w.rng("pen"), broken=0.08, step=1.0, closed=True)
    drywall(w, [(32.5, -215), (32, -208), (31.4, -202), (32.2, -197)], 1.4, 0.85, "place/snow-wall", w.rng("snow"), broken=0.1)
    cairn(w, "first-cairn", "First Cairn", beside(w, (-112, 3), 1.7, 5.0), 0.85, 1.35, "seat"); cairn(w, "saddle-cairn", "Saddle Cairn", beside(w, (-118, -111), 2.0, 4.0), 1.2, 1.95, "cache"); cairn(w, "crag-cairn", "Crag Cairn", beside(w, (124, -60), 1.0, 3.0), 0.8, 1.2, "post")
    slabs(w, "washing-stones", (-58, 11), [(-1.0, -1.1, 0.2, 0.12), (0.1, -0.5, -0.3, 0.16), (-0.7, 0.4, 0.5, 0.1), (0.5, 0.9, 0.0, 0.2), (-0.3, 1.7, 0.3, 0.14)], (1.1, 0.85), "Washing Stones")
    slabs(w, "shepherds-stones", (85.4, -29), [(0.1 * (-1) ** k, -3.0 + 0.68 * k, 0.3 * k, 0.42 - 0.05 * (k % 3)) for k in range(10)], (0.62, 0.5), "Shepherd's Stones", "block")
    h = slabs(w, "six-slabs", (22, -158), [(-2.4 + 2.2 * (k % 3) + 0.2 * (k // 3), -1.4 + 2.7 * (k // 3), 0.06 * k, 0.12 + 0.03 * (k % 2)) for k in range(6)], (0.85, 1.9), "The Six Slabs")
    for k in range(6): x, z = -2.4 + 2.2 * (k % 3) + 0.2 * (k // 3), -2.55 + 2.7 * (k // 3); g = h.ground(x, z); h.add(bar((x, g - 0.5, z), (x + h.j(0.08), g + h.r.uniform(0.4, 0.75), z + h.j(0.1)), 0.42, 0.13, up=(0, 0, 1), end=(0.34, 0.1)), "dressed", f"head-{k}")
    h = spot(w, "pass-stone", (3, -170), 0.3, None, "Pass Stone"); x = -4.2; g = h.ground(x, 0); h.add(loft([[(x + u * q + 0.05 * y, g + y, v * q) for u, v in ((-0.25, -0.16), (0.22, -0.18), (0.27, 0.14), (-0.2, 0.18))] for y, q in ((-1.2, 1.1), (0, 1.05), (0.9, 0.95), (1.28, 0.7))]), "dressed", "stone")
    h = spot(w, "fowlers-hide", (118, -70), -1.0, None, "Fowler's Hide"); drywall(w, [h.spot(-0.9, -0.7), h.spot(-1.0, 0.7), h.spot(0.0, 1.0), h.spot(1.0, 0.7)], 1.05, 0.5, "place/fowlers-hide", h.r, broken=0.0, step=0.7)
    for k in range(4): h.add(pole((-1.05 + 0.6 * k, 1.05 + h.ground(-1, 0.8), 0.85), (-0.95 + 0.6 * k, 1.35 + max(0, h.ground(-0.2, -0.9)), -0.9), 0.055, 0.045, 6), "timber", "roof-pole")
    lean(h, -1.2, 1.1, 1.0, 1.14 + h.ground(-1, 0.8), -1.0, 1.42 + max(0, h.ground(-0.2, -0.9)), "roof", 4); h.place("slit", "watch", 0, 1.0, 0.9, (0, 1), (1.2, 0.25))
    h = House(w, (101.5, 1), 0.0, min(w.ground(101.5 + k, 1) for k in (-1, 0, 1)), "place/mill-weir", "Mill Weir")
    for k in range(5): x = -3.4 + 1.5 * k; h.add(prism([(x, -1.1 + 0.2 * k), (x + 1.55, -0.9 + 0.2 * k), (x + 1.55, 0.7 + 0.2 * k), (x, 0.5 + 0.2 * k)], -3.5, lambda a, b, k=k: 0.62 - 0.35 * max(0, (b + 0.2 - 0.2 * k)) + 0.05 * h.wave(a * 2, 0, b * 2)), "lower_course", f"sill-{k}"); h.add(pole((x + 0.7, -1.4, 0.85 + 0.2 * k), (x + 0.72, 0.62, 0.8 + 0.2 * k), 0.09, 0.08, 6), "timber", f"stake-{k}")
    h = spot(w, "bee-wall", (77, 50), 0.15, None, "Bee Wall"); f = h.foot((-3, 0), (3, 0)); wall = shell(7, 4, lambda i, j: (-3 + i, (f, 0.1, 1.0, 1.65 + 0.13 * h.wave(i, 1, 0))[j], 0.42 - 0.08 * j / 3 + 0.03 * h.wave(i, j, 0)), lambda i, j: (-3 + i, (f, 0.1, 1.0, 1.65 + 0.13 * h.wave(i, 1, 0))[j], -0.42 + 0.06 * j / 3))
    for k in range(4): wall = wall - box((-2.2 + 1.45 * k, 0.35), 0.72, 0.95, 0.55, 1.22)
    h.add(wall, STONE, "wall")
    for k in range(4): h.add(h.lump(-2.2 + 1.45 * k, 0.55, 0.12, 0.27, 0.46, 0.25, 9, 0.03), "thatch", f"hive-{k}") if k != 2 else None
    h = spot(w, "felled-rides", (46, -160), 0.0, None, "Felled Rides")
    ends = []; below = []
    for row, n in enumerate((5, 4, 3)):
        now = []
        for k in range(n):
            ra, rb = h.r.uniform(0.19, 0.27), h.r.uniform(0.13, 0.19); ra, rb = (ra, rb) if h.r.random() < 0.7 else (rb, ra); at = []
            for e, rad in enumerate((ra, rb)):
                z = (-4.2, 4.2)[e]
                if row == 0:
                    x = -1.15 if k == 0 else now[-1][e][0] + (now[-1][e][2] + rad) * 0.96 + 0.0; at.append((x, h.ground(x, z) + rad * 0.86, rad))
                else:
                    (x0, y0, r0), (x1, y1, r1) = below[k][e], below[k + 1][e]; a, c, d = (r0 + rad) * 0.97, (r1 + rad) * 0.97, math.hypot(x1 - x0, y1 - y0); t = (a * a - c * c + d * d) / (2 * d); hh = math.sqrt(max(0.01, a * a - t * t)); at.append((x0 + (x1 - x0) * t / d - (y1 - y0) * hh / d, y0 + (y1 - y0) * t / d + (x1 - x0) * hh / d, rad))
            now.append(at); (xa, ya, _), (xb, yb, _) = at; far = [h.r.uniform(-0.75, 0.35), h.r.uniform(-0.35, 0.75)]; la, lb = -4.2 + far[0], 4.2 + far[1]; q = lambda z: (xa + (xb - xa) * (z + 4.2) / 8.4, ya + (yb - ya) * (z + 4.2) / 8.4, z)
            h.add(pole(q(la), q(lb), ra, rb, 7, bend=(h.j(0.035), h.j(0.02), 0), steps=3, wave=h.wave, skew=(h.j(0.09), h.j(0.09))), "timber", f"trunk-{row}-{k}")
        below = now
    for s in (-1, 1): u = s * 1.45; h.add(pole((u, h.ground(u, 2) - 0.8, 2), (u + 0.05 * s, h.ground(u, 2) + 1.2, 2), 0.09, 0.07, 6), "timber", "stake"); h.add(pole((u, h.ground(u, -2.4) - 0.8, -2.4), (u + 0.05 * s, h.ground(u, -2.4) + 1.2, -2.4), 0.09, 0.07, 6), "timber", "stake")
    h = spot(w, "signal-hearth", beside(w, (177, 75.8), 1.5, 1.0), 0.0, None, "Signal Hearth"); f = h.foot((1.2, 1.2), (-1.2, 1.2), (1.2, -1.2), (-1.2, -1.2)); top = 0.7; h.dig(hull([(math.cos(TAU * k / 14) * q * (1 + 0.05 * h.wave(k, 2, 0)), y, math.sin(TAU * k / 14) * q * (1 + 0.05 * h.wave(k, 2, 0))) for y, q in ((0.0, 2.3), (1.6, 3.0), (5.0, 4.4)) for k in range(14)]), "soil", "bench"); h.close(); h.add(loft([[(math.cos(TAU * k / 11) * q * (1 + 0.04 * h.wave(k, y, 0)), y, math.sin(TAU * k / 11) * q * (1 + 0.04 * h.wave(k, y, 0))) for k in range(11)] for y, q in ((f, 1.5), (top, 1.35), (top + 0.85, 1.2))]) - loft([[(math.cos(TAU * k / 11) * q, y, math.sin(TAU * k / 11) * q) for k in range(11)] for y, q in ((top + 0.45, 0.72), (top + 2, 0.95))]), STONE, "ring"); h.add(box((0.0, 1.45), 1.0, 0.7, f, 0.38), "dressed", "tending-step"); h.place("hearth", "beacon", 0, top + 0.45, 0, (0, 0), (1.4, 0.4))
    for k, (at, form) in enumerate(WAYMARKS): waymark(w, k, at, form)
    for k in range(6): a = TAU * k / 6; h.add(pole((math.cos(a) * 0.55, top + 0.42, math.sin(a) * 0.55), (math.cos(a) * 0.1, top + 1.35 + h.j(0.1), math.sin(a) * 0.1), 0.06, 0.05, 5, steps=1), "timber", "faggots")

def forework(w):
    f = json.load(open(os.path.join(ROOT, "front.json")))["forework"]; at = np.array(f["gate"]["at"], float); h = spot(w, "forework", tuple(at), 0.0, None, "Forework"); r = h.r; low, high = f["height"]
    road = [np.array(p[:2], float) for p in next(q for q in plan.ROADS if q["name"] == "crown")["points"]]; a, b = min(zip(road, road[1:]), key=lambda q: np.linalg.norm((q[0] + q[1]) / 2 - at)); d = unit(b - a); d = d if d[1] < 0 else -d; east = np.array([-d[1], d[0]]); half = f["gate"]["width"] / 2; reach = half + 0.42
    inner = np.array([4.0, 23.0]) - at; posts = {-1: -east * reach, 1: east * reach}; ends = {-1: -east * (reach + 0.05), 1: east * (reach + 0.05)}
    lines = {-1: [np.array(p, float) - at for p in f["palisade"]] + [ends[-1]], 1: [ends[1]] + [np.array(p, float) - at for p in f["palisade_east"]]}
    gate = next(q for q in plan.GATES.values() if q["name"] == "Crown gate"); eye = np.array([2.0, 70.0]); eye_y = float(w.ground(*eye)) + 1.65 - h.level; aim_y = gate["sill"] + gate["height"] - 0.9 - h.level
    def sight(p, n):
        q = p + at; t = (eye[1] - q[1]) / (eye[1] - gate["at"][1]); hit = eye[0] + (q[0] - eye[0]) / t; return max(eye_y + (aim_y - eye_y) * t, h.ground(*p) + 1.5, h.ground(*(p + n)) + 1.5) + 0.9 * max(0.0, abs(hit - gate["at"][0]) - gate["width"] / 2 - 0.5)
    for side, pts in lines.items():
        name = "west" if side < 0 else "east"; long = [float(np.linalg.norm(q - p)) for p, q in zip(pts, pts[1:])]; mark = np.r_[0.0, np.cumsum(long)]; total = float(mark[-1])
        def line(s): k = min(len(long) - 1, max(0, int(np.searchsorted(mark, s, "right")) - 1)); u = unit(pts[k + 1] - pts[k]); n = np.array([-u[1], u[0]]); n = n if n @ (inner - pts[k]) > 0 else -n; return pts[k] + u * (s - mark[k]), n
        def on(s):
            p, _ = line(s); n = unit(sum(line(min(total, max(0, s + e)))[1] for e in (-1.2, -0.6, 0, 0.6, 1.2))); return p, n
        def firm(s):
            p, n = on(s); return min(h.ground(*(p + n * a + np.array([-n[1], n[0]]) * b)) for a in (-0.5, 0.0, 1.0) for b in (-1.2, 0.0, 1.2)) > h.ground(*p) - 1.2
        while not firm(0.0 if side < 0 else total) and total > 8:
            if side < 0: pts[0] = pts[0] + unit(pts[1] - pts[0]) * 0.25
            else: pts[-1] = pts[-1] + unit(pts[-2] - pts[-1]) * 0.25
            long = [float(np.linalg.norm(q - p)) for p, q in zip(pts, pts[1:])]; mark = np.r_[0.0, np.cumsum(long)]; total = float(mark[-1])
        stops = np.linspace(0, total, max(3, round(total / 1.0) + 1)); raw = []
        for s in stops: p, n = on(s); g = h.ground(*p); back = np.median([h.ground(*(p + n * e)) for e in (4.0, 5.0, 6.0)]); raw.append(min(back + high - 0.1, g + 2.3))
        raw = np.pad(np.array(raw), 3, "edge"); level = np.minimum([raw[k:k + 7].mean() for k in range(len(stops))], [sight(*on(q)) for q in stops]); top = lambda s: float(np.interp(s, stops, level)); s = 0.14; k = 0
        fresh = [(c, c + r.uniform(1.3, 2.2)) for c in np.arange(r.uniform(2, 4), total - 3, 7.5)]; torn = [(c, c + r.uniform(0.7, 1.1)) for c in np.arange(r.uniform(5, 7), total - 2, 8.0)]
        while s < total - 0.12:
            new, gone = any(c < s < e for c, e in fresh), any(c < s < e for c, e in torn); rad = r.uniform(0.125, 0.14) if new else min(0.19, max(0.09, r.normal(0.132, 0.028))); p, n = on(s); p = p + n * h.j(0.012 if new else 0.035); g = min(h.ground(*(p + (a, b))) for a in (-0.4, 0, 0.4) for b in (-0.4, 0, 0.4)); full = top(s); short = full - max(h.ground(*p), h.ground(*(p + n))) < 2.05; gone = gone and not short
            y = full - r.uniform(0.0, 0.05) if new else full - r.uniform(0.55, 1.15) if gone else full - (r.uniform(0.0, 0.15) if short else r.uniform(0.0, 0.3) if r.random() < 0.85 else r.uniform(0.3, 0.6)); y = y if gone else max(y, max(h.ground(*p), h.ground(*(p + n))) + 1.45); sway = 0.02 if new else 0.1; lean = n * h.j(sway) + np.array([-n[1], n[0]]) * h.j(sway * 0.7); turn = r.uniform(0, TAU); point = r.uniform(0.2, 0.42); tip = r.uniform(0.075, 0.1) if gone else 0.04
            along = np.array([-n[1], n[0]]); odd = not new and r.random() < 0.16; lean = lean + (along * r.choice((-1, 1)) * r.uniform(0.22, 0.42) + n * h.j(0.16) if odd else 0); bow = np.array([h.j(1), h.j(1)]) * (0.01 if new else 0.035); m = 7; shape = r.uniform(0.9, 1.08, m); cutat = r.uniform(0, TAU); form = r.random(); slant = 0.0 if gone else (0.02 if new else 0.05 if form < 0.4 else 0.32 if form < 0.75 else 0.16) * point; push = 0.0 if new or gone or form < 0.4 else rad * (0.55 if form < 0.75 else 0.3); tip = tip if gone or form < 0.8 else r.uniform(0.05, 0.075); snap = r.uniform(0.1, 0.24) if gone else 0.0
            def ring(yy, q, tilt=0.0, off=0.0, sag=0.0): return [(p[0] + lean[0] * (yy - g) / 3 + bow[0] * sag + math.cos(cutat) * off + math.cos(turn + TAU * i / m) * q * shape[i], yy + tilt * math.cos(turn + TAU * i / m - cutat), p[1] + lean[1] * (yy - g) / 3 + bow[1] * sag + math.sin(cutat) * off + math.sin(turn + TAU * i / m) * q * shape[i]) for i in range(m)]
            head = ring(y, tip, 0.0, push); head = [(vx, vy + max(-0.06, snap * math.cos(turn + TAU * i / m - cutat) + h.j(0.05)), vz) for i, (vx, vy, vz) in enumerate(head)] if gone else head
            h.add(rings([ring(g - 1.2, rad * 1.03), ring(g + 0.45 * (y - g), rad * 0.99, 0.0, 0.0, 1.0), ring(y - point, rad * 0.93, -slant), head]), "timber", f"palisade-{name}-{int(s // 3)}")
            if not new and r.random() < 0.38:
                kink = g + 0.45 * (y - g); end = kink + (y - point - kink) * r.uniform(0.15, 0.75); coat = r.uniform(0.026, 0.038); rag = [h.j(0.11) for _ in range(m)]; skin = lambda yy, sag, up: [(vx, vy + (rag[i] if up else 0), vz) for i, (vx, vy, vz) in enumerate(ring(yy, rad + coat, 0.0, 0.0, sag))]
                h.add(rings([skin(g - 0.6, 0.6 / (kink - g + 1.2), False), skin(kink, 1.0, False), skin(end, (y - point - end) / (y - point - kink), True)]), "timber", f"bark-{name}-{int(s // 3)}")
            s += rad * 1.66; k += 1
        s = r.uniform(0.3, 0.9)
        while s < total - 1.6:
            e = min(total - 0.2, s + r.uniform(2.2, 5.0)); marks = np.linspace(s, e, max(4, round((e - s) / 0.42) + 1)); inside, outside = r.uniform(0.45, 0.75), r.uniform(0.32, 0.5); tall = r.uniform(0.12, 0.24); rows = []
            for t, c in enumerate(marks):
                p, n = on(c); fade = math.sin(math.pi * t / (len(marks) - 1)) ** 0.5 if 0 < t < len(marks) - 1 else 0.0; cross = [-outside * (0.45 + 0.55 * fade), -0.2, -0.05, 0.14, 0.3, inside * (0.55 + 0.45 * fade)]; lift = [-0.06, 0.6, 1.0, 0.9, 0.5, -0.06]; pts_ = [p + n * o for o in cross]
                tops = [(q[0], h.ground(*q) + (v if v < 0 else v * tall * fade * r.uniform(0.6, 1.3) - 0.03 * (1 - fade)), q[1]) for q, v in zip(pts_, lift)]; rows.append(tops + [(pts_[i][0], tops[i][1] - 0.6, pts_[i][1]) for i in (5, 0)])
            h.add(loft(rows), "soil", f"mud-{name}"); s = e + r.uniform(0.25, 1.3)
        for c, e in torn:
            p, n = on((c + e) / 2); u = np.array([-n[1], n[0]]); u = unit(u + n * h.j(0.35)); c0 = p + n * (r.uniform(1.9, 2.3) if side < 0 else r.uniform(0.95, 1.3)); q0, q1 = c0 - u * 0.5, c0 + u * r.uniform(0.35, 0.6); rad = r.uniform(0.09, 0.12); h.add(pole((q0[0], h.ground(*q0) + rad * 0.55, q0[1]), (q1[0], h.ground(*q1) + rad * 0.55, q1[1]), rad, rad * 0.45, 7, steps=1), "timber", f"fallen-{name}")
        for j, (c, e) in enumerate(torn):
            (p, n), (q, m) = on(c - 0.35), on(min(total - 0.1, e + 0.35))
            for i in range(3): y = min(top(c), top(e)) - 0.42 - 0.31 * i; h.add(bar((p[0] - n[0] * 0.11, y + h.j(0.06), p[1] - n[1] * 0.11), (q[0] - m[0] * 0.11, y + h.j(0.06), q[1] - m[1] * 0.11), 0.07, r.uniform(0.17, 0.24), twist=h.j(0.05)), "timber", f"patch-{name}-{j}")
        bays = np.linspace(0.05, total - 0.05, max(2, round(total / 2.4) + 1))
        for j, (u, v) in enumerate(zip(bays, bays[1:])):
            (p, n), (q, m) = on(u), on(v); y0, y1 = top(u) - 0.62, top(v) - 0.62; h.add(pole((p[0] + n[0] * 0.17, y0, p[1] + n[1] * 0.17), (q[0] + m[0] * 0.17, y1, q[1] + m[1] * 0.17), 0.075, 0.065, 6, steps=1), "timber", f"rail-{name}-{j}")
            if j and (total - u if side < 0 else u) > half + 0.4: c = p + n * 1.45; h.add(pole((c[0], h.ground(*c) - 0.7, c[1]), (p[0] + n[0] * 0.12, y0 - 0.05, p[1] + n[1] * 0.12), 0.08, 0.07, 6, steps=1), "timber", f"brace-{name}-{j}")
        if side < 0:
            c0 = np.array([-4.4, 30.2]) - at; s0 = min(np.linspace(0, total, 200), key=lambda q: np.linalg.norm(line(q)[0] - c0)); cuts = [q for q in bays if s0 + 1.3 < q < total - 1.5]; spans = [(max(0.1, a_ + 0.17), b_ - 0.17) for a_, b_ in zip([s0] + cuts, cuts + [total - 0.6])]
            for j, (u, v) in enumerate(spans):
                (p, n), (q, m) = on(u), on(v); along = unit(q - p); m = np.array([-along[1], along[0]]); m = m if m @ n > 0 else -m; long_ = float(np.linalg.norm(q - p)); level_ = float(np.mean([top(e) for e in np.linspace(u, v, 7)])) - 1.46; put = lambda e, o: p + along * e + m * o
                feet = [h.ground(*put(e, o)) for e in np.linspace(0, long_, 5) for o in (0.1, 0.5, 0.95)]; level_ = max(level_, max(feet) + 0.16); base = min(feet) - 0.6; back = 0.06
                h.add(hull([(x_, base, z_) for x_, z_ in (put(0.04, back), put(long_ - 0.04, back), put(long_ - 0.04, 0.88), put(0.04, 0.88))] + [(*put(e, o)[:1], level_ + r.uniform(-0.035, 0.0), *put(e, o)[1:]) for e in np.linspace(0.04, long_ - 0.04, 6) for o in (back, 0.35, 0.62, 0.88)]), "soil", f"step-{j}")
                front = min(h.ground(*put(e, 0.93)) for e in np.linspace(0, long_, 5)); rows_ = max(1, math.ceil((level_ - front + 0.12) / 0.19))
                for i in range(rows_):
                    y = level_ - 0.07 - 0.19 * i; a_, b_ = put(-h.r.uniform(0, 0.05), 0.92), put(long_ + h.r.uniform(0, 0.05), 0.92); h.add(pole((a_[0], y + h.j(0.012), a_[1]), (b_[0], y + h.j(0.012), b_[1]), r.uniform(0.1, 0.112), r.uniform(0.098, 0.11), 7, steps=1), "timber", f"step-{j}")
                for e in (0.22, long_ / 2 + h.j(0.15), long_ - 0.22):
                    c = put(e, 1.05); g = h.ground(*c); h.add(pole((c[0], g - 0.7, c[1]), (c[0] + h.j(0.02), level_ - r.uniform(0.0, 0.06), c[1] + h.j(0.02)), 0.07, 0.062, 6, steps=1), "timber", f"step-{j}")
                rise = level_ - front
                if rise > 0.5:
                    e = long_ * 0.27; c = put(e, 1.36); g = h.ground(*c); h.add(pole((c[0], g - 0.35, c[1]), (c[0], level_ - rise * 0.5, c[1]), 0.21, 0.2, 9, steps=1), "timber", f"step-{j}")
                mid_ = put(long_ / 2, 0.5); h.place("step", f"fighting step {j + 1}", mid_[0], level_, mid_[1], (float(-m[0]), float(-m[1])), (long_, 0.7))
        g = h.ground(*posts[side]); stand = max(h.ground(*(posts[side] - d * 1.0)), g); peak = stand + 3.4; x, z = posts[side]
        h.add(pole((x, g - 1.6, z), (x + h.j(0.03), peak, z + h.j(0.03)), 0.3, 0.27, 9, steps=1), "timber", f"gatepost-{name}")
        u = pts[-2] - pts[-1] if side < 0 else pts[1] - pts[0]; u = unit(u); n = np.array([-u[1], u[0]]); n = n if n @ (inner - posts[side]) > 0 else -n; swing = unit(u * 0.72 - n * 0.7); leaf = half - 0.06; start = posts[side] - n * 0.42; foot = max(h.ground(*(start + swing * e)) for e in np.linspace(0, leaf, 9)) + 0.08; tall = 1.9; leaves = []; flat = (-swing[1], 0, swing[0]); face = np.array([-swing[1], swing[0]]); face = face if face @ n < 0 else -face; spot_ = lambda e, y, out=0.0: (start[0] + swing[0] * e + face[0] * out, foot + y, start[1] + swing[1] * e + face[1] * out)
        for e in (0.06, leaf * 0.5, leaf - 0.06): leaves.append(bar(spot_(e, 0), spot_(e, tall + h.j(0.03)), 0.13, 0.09, up=flat))
        for k in range(5): y = 0.16 + k * (tall - 0.3) / 4; mend = k == (3 if side < 0 else 1); leaves.append(pole(spot_(-0.02, y + h.j(0.03), 0.075), spot_(leaf + 0.03 - r.uniform(0, 0.16), y + h.j(0.07), 0.075), r.uniform(0.055, 0.07), r.uniform(0.045, 0.055), 7, steps=1) if not mend else bar(spot_(-0.02, y + 0.05, 0.07), spot_(leaf - 0.03, y - 0.06, 0.07), 0.08, 0.18, twist=0.05))
        y = 0.16 + (3 if side < 0 else 1) * (tall - 0.3) / 4; leaves.append(bar(spot_(leaf * 0.22, y - 0.1, 0.14), spot_(leaf * 0.62, y + 0.12, 0.14), 0.08, 0.11))
        leaves.append(bar(spot_(0.1, 0.12, -0.07), spot_(leaf - 0.1, tall - 0.12, -0.07), 0.08, 0.12))
        for y in (0.3, tall - 0.3): h.add(bar((x, foot + y, z), spot_(0.0, y), 0.08, 0.09), "timber", f"hinge-{name}")
        h.place("hinge", f"{name} leaf", start[0], foot, start[1], (float(swing[0]), float(swing[1])), (leaf, tall))
        h.swing(leaves, (start[0], foot, start[1]), f"leaf-{name}")
        inward = unit(-posts[side]); near = posts[side] + inward * 0.33; peg = posts[side] + n * 1.1 - inward * 0.15; pegged = h.ground(*peg); h.add(pole((peg[0], pegged - 0.8, peg[1]), (peg[0], pegged + 1.0, peg[1]), 0.09, 0.08, 6, steps=1), "timber", f"peg-{name}")
        a, b, c = np.array(spot_(leaf - 0.06, 1.2)), np.array((near[0], foot + 1.35, near[1])), np.array((peg[0], pegged + 0.75, peg[1])); run = [a + (b - a) * t - np.array([0, 0.5 * 4 * t * (1 - t), 0]) for t in np.linspace(0, 1, 6)] + [b + (c - b) * t - np.array([0, 0.12 * 4 * t * (1 - t), 0]) for t in (0.5, 1.0)]; h.swing([pole(tuple(q), tuple(v), 0.032, 0.032, 6, steps=1) for q, v in zip(run, run[1:])] + [hull([tuple(q + 0.034 * np.array(k)) for k in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))]) for q in run], tuple(b), f"rope-{name}")
        hook = posts[side] + n * 0.36; h.add(bar((hook[0], foot + 1.0, hook[1]), (hook[0] + n[0] * 0.26, foot + 1.0, hook[1] + n[1] * 0.26), 0.14, 0.1), "timber", f"cleat-{name}"); tip_ = hook + n * 0.22; h.add(bar((tip_[0], foot + 0.96, tip_[1]), (tip_[0], foot + 1.25, tip_[1]), 0.14, 0.08, up=(1, 0, 0)), "timber", f"cleat-{name}")
        if side < 0:
            p, q = np.array([2.8, 29.2]) - at, np.array([0.2, 22.4]) - at; y0, y1 = h.ground(*p), h.ground(*q); lift = max(h.ground(*(p + (q - p) * t + np.array([-(q - p)[1], (q - p)[0]]) / np.linalg.norm(q - p) * o)) - y0 - (y1 - y0) * t for t in np.linspace(0, 1, 40) for o in (-0.1, 0, 0.1)) + 0.1; h.swing([bar((p[0], y0 + lift, p[1]), (q[0], y1 + lift, q[1]), 0.17, 0.2)], (p[0], y0 + lift, p[1]), "bar")
    h.place("gate", "outer gate", 0, 0, 0, (float(-d[0]), float(-d[1])), (f["gate"]["width"], 3.0))

def stock_pen(w):
    gx, gz = plan.GATES[0]["at"]; x0, x1, z0, z1 = gx - 7.2, gx + 5, gz + 6.6, gz + 14.6; r = w.rng("stock-pen"); road = [np.array(p[:2], float) for p in next(q for q in plan.ROADS if q["name"] == "west")["points"]]
    def pass_at(z): return next((float(a[0] + (b[0] - a[0]) * (a[1] - z) / (a[1] - b[1])) for a, b in zip(road, road[1:]) if min(a[1], b[1]) <= z <= max(a[1], b[1]) and a[1] != b[1]), gx)
    south, north = min(x1 - 2.4, max(x0 + 2.4, pass_at(z1))), min(x1 - 2.4, max(x0 + 2.4, pass_at(z0))); g = 1.7; wide = lambda z: g * math.hypot(1, pass_at(z + 0.5) - pass_at(z - 0.5)); gs = wide(z1)
    drywall(w, [(south + gs, z1), (x1 - 0.8, z1 + 0.1), (x1, z1 - 0.9), (x1 + 0.2, (z0 + z1) / 2), (x1 - 0.1, z0 + 0.8), (x1 - 0.9, z0), (north + g, z0 - 0.1)], 1.8, 0.8, "place/stock-pen/east", r, broken=0.06, step=0.8, heads=(True, True))
    drywall(w, [(north - g, z0 - 0.1), (x0 + 0.9, z0), (x0, z0 + 0.9), (x0 - 0.2, (z0 + z1) / 2), (x0 + 0.1, z1 - 0.8), (x0 + 1.0, z1), (south - gs, z1)], 1.8, 0.8, "place/stock-pen/west", r, broken=0.06, step=0.8, heads=(True, True))
    h = spot(w, "stock-pen", ((x0 + x1) / 2, (z0 + z1) / 2), 0.0, None, "Stock Pen"); ex = x1 + 0.17 - (x0 + x1) / 2
    for k, y in enumerate((0.42, 0.84, 1.26)): z = 1.3 - 0.34 * k; b = h.ground(ex, z); h.add(bar((ex - 0.78, b + y, z), (ex + 0.78, b + y - 0.02, z), 0.3, 0.12, twist=h.j(0.05)), "dressed", f"stile-{k}")
    path = lambda z: pass_at(z + (z0 + z1) / 2) - (x0 + x1) / 2
    for k, (u, z, tall) in enumerate(((3.6, -2.3, 1.25), (-2.7, 0.6, 0.95), (2.3, 1.7, 1.05))):
        u = path(z) + (max(1.6, u) if u > 0 else min(-1.6, u)); u = max(-4.4, min(4.4, u)); b = h.ground(u, z); lean = (h.j(0.1), h.j(0.1)); h.add(loft([[(u + a * q + lean[0] * y, b + y, z + c * q + lean[1] * y) for a, c in ((-0.24, -0.13), (0.2, -0.16), (0.25, 0.12), (-0.18, 0.17))] for y, q in ((-0.9, 1.15), (0, 1.05), (tall * 0.7, 0.92), (tall, 0.55))]), "dressed", f"standing-{k}")
    h.place("gate", "south gap", path(z1 - (z0 + z1) / 2), h.ground(path(z1 - (z0 + z1) / 2), z1 - (z0 + z1) / 2), z1 - (z0 + z1) / 2, (0, 1), (2.4, 1.8)); h.place("gate", "north gap", path(z0 - (z0 + z1) / 2), h.ground(path(z0 - (z0 + z1) / 2), z0 - (z0 + z1) / 2), z0 - (z0 + z1) / 2, (0, -1), (2.4, 1.8))

SIEGE_BALLS = ((-36.4, 4.4), (-27.1, 10.1), (-15.1, 10.6), (-19.3, 18.6), (-28.2, 19.5), (-26.8, 27.7), (-27.3, 0.8))

def siege_balls(w):
    r = w.rng("siege-balls"); golden = math.pi * (3 - math.sqrt(5)); lane = [np.array(q, float) for q in ((-9, 54.5), (-14, 55), (-20, 53.5), (-26, 51), (-32, 48), (-34, 43), (-31.5, 37.8), (-26, 36.3), (-18, 36.2), (-11, 36.2))]
    def ball(rad):
        k = np.arange(72); y = 1 - 2 * (k + 0.5) / 72; q = np.sqrt(1 - y * y); p = np.c_[np.cos(golden * k) * q, y, np.sin(golden * k) * q] * r.uniform(0.955, 1.0, (72, 1)) * r.uniform(0.95, 1.0, 3); worn = r.normal(size=3); worn /= np.linalg.norm(worn); over = np.maximum(0, p @ worn - 0.86); return (p - over[:, None] * worn) * rad
    taken = [np.asarray(i["solid"].to_mesh().vert_properties)[:, :3] for i in w.items if i["op"] == "add" and i["piece"].startswith(("place/stock-pen", "place/forework"))]; taken = np.concatenate(taken)[:, [0, 2]] if taken else np.zeros((0, 2)); lines = [(np.array(a, float), np.array(b, float), wide / 2) for q, wide in tracks() for a, b in zip(q, q[1:])]
    away = lambda p, a, b: float(np.linalg.norm(a + (b - a) * max(0.0, min(1.0, float((p - a) @ (b - a)) / max(1e-9, float((b - a) @ (b - a))))) - p))
    def free(p, rad): return (not len(taken) or np.linalg.norm(taken - p, axis=1).min() > rad + 0.15) and all(away(p, a, b) > wide + 1.0 for a, b, wide in lines) and all(away(p, a, b) > 3.0 for a, b in zip(lane, lane[1:]))
    for k, at in enumerate(SIEGE_BALLS):
        rad = r.uniform(0.192, 0.222); at = np.array(at, float); spots = [at + np.array([math.cos(TAU * j / 24), math.sin(TAU * j / 24)]) * q for q in np.arange(0, 3.01, 0.15) for j in range(24 if q else 1)]; p = next((q for q in spots if free(q, rad)), None)
        if p is None: continue
        g = float(w.ground(*p)); up = np.array([w.ground(p[0] + 0.5, p[1]) - w.ground(p[0] - 0.5, p[1]), w.ground(p[0], p[1] + 0.5) - w.ground(p[0], p[1] - 0.5)]); slope = float(np.linalg.norm(up)); up = up / slope if slope > 0.03 else np.array([math.cos(k * 2.4), math.sin(k * 2.4)]); y = g + rad * (-0.28, 0.22, -0.05, 0.38, 0.08, -0.4, 0.3)[k]
        w.add(hull(ball(rad) + (p[0], y, p[1])), "dressed", f"place/siege-balls/ball-{k}"); side = np.array([-up[1], up[0]]); c = p + up * rad * 0.95; rows = []
        for f, high in ((1.0, None), (1.0, -0.04), (0.6, 0.45), (0.25, 0.62)):
            ring = []
            for j in range(12): a = TAU * j / 12; q = c + (up * math.cos(a) * 0.36 + side * math.sin(a) * 0.46) * f * (1 + 0.08 * math.sin(3 * a + k)); gy = float(w.ground(*q)); ring.append((q[0], g - 0.7 if high is None else gy + (high if high < 0 else high * rad), q[1]))
            rows.append(ring)
        w.add(rings(rows), "soil", f"place/siege-balls/earth-{k}"); w.place("ball", f"Siege ball {k + 1}", (float(p[0]), y, float(p[1])), (0.0, 1.0), (2 * rad, 2 * rad))
    rows = [np.asarray(i["solid"].to_mesh().vert_properties)[:, :3] for i in w.items if i["op"] == "add" and i["piece"].startswith("place/broken-wall/") and i["piece"].split("/")[-1].isdigit()]
    if rows:
        v = np.concatenate(rows); h = v[:, 1] - w.ground(v[:, 0], v[:, 2]); foot, top = v[(h > -0.05) & (h < 0.2)], v[h > 0.55]; used = []
        for q in foot[np.argsort(np.linalg.norm(foot[:, [0, 2]] - (-38, 60), axis=1))]:
            if len(used) == 2: break
            p = q[[0, 2]]; near = top[np.argsort(np.linalg.norm(top[:, [0, 2]] - p, axis=1))[:4]]
            if np.linalg.norm(near[0][[0, 2]] - p) > 0.8 or any(np.linalg.norm(p - u) < 1.6 for u in used): continue
            rad = r.uniform(0.185, 0.215); c = p + unit(near[:, [0, 2]].mean(0) - p) * 0.14; y = float(w.ground(*c)) + (0.16, 0.34)[len(used)]; used.append(p); w.add(hull(ball(rad) + (c[0], y, c[1])), "dressed", f"place/siege-balls/in-wall-{len(used)}"); w.place("ball", f"Siege ball in the Broken Wall {len(used)}", (float(c[0]), y, float(c[1])), (0.0, 1.0), (2 * rad, 2 * rad))
    whole = ball(0.21)
    for k, (sx, sz, x, z) in enumerate(((1, 1, -33.2, -3.05), (1, -1, -32.6, -2.6), (-1, 1, -33.85, -2.65), (-1, -1, -33.3, -2.4))):
        part = hull(whole).trim_by_plane((sx, 0.25, 0.1 * sz), 0.012).trim_by_plane((0.15 * sx, -0.2, sz), 0.012)
        part = part.rotate((r.uniform(-70, 70), r.uniform(0, 360), r.uniform(-70, 70))); b = part.bounding_box(); part = part.translate((-(b[0] + b[3]) / 2, -b[1], -(b[2] + b[5]) / 2)); low = min(float(w.ground(x + a, z + c)) for a in (-0.15, 0, 0.15) for c in (-0.15, 0, 0.15)); w.add(part.translate((x, low - (0.07, 0.05, 0.09, 0.04)[k], z)), "dressed", f"place/siege-balls/shard-{k}")

def level_inside(w, b):
    for k, floor in ((0, 0.04), (1, 0.37), (2, 0.06), (3, 0.06), (4, 0.37), (6, 0.05), (7, 0.06)):
        q = b[k]; c, s = math.cos(q["turn"]), math.sin(q["turn"]); room = box((0, 0), q["size"][0] - 0.9, q["size"][1] - 0.9, floor - 0.03, floor + 1.4)
        w.cut(room.transform(np.array([[c, 0, s, q["at"][0]], [0, 1, 0, q["level"]], [-s, 0, c, q["at"][1]]], float)), "soil", f"farm/{k}/room", "land")

def build(w):
    b = plan.BUILDINGS; level_inside(w, b); barn(w, b[0]); cabin(w, b[1], "farm/1", "Log cabin", False); mill(w, b[2]); plaster_house(w, b[3]); cabin(w, b[4], "farm/4", "Watch hut", True); fold(w, b[5]); toll(w, b[6]); toll_bar(w); ridge_shelter(w, b[7]); bridge(w); fields(w); quarry(w); mine(w); kiln(w); charcoal(w); shack(w); shrine(w); fallen_bridge(w); beck_arch(w); covered_drain(w); culverts(w); slip_hut(w); peat(w); small(w); forework(w); stock_pen(w); siege_balls(w)

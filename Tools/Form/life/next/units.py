import math
import numpy as np
from kit import SHAPES, TAU, seeded
from inside import seat, feast


def end(du, dv):
    return math.atan2(-dv, du)


def face(du, dv):
    return math.atan2(du, dv)


def rank(p, items, u0=None, u1=None, gap=(0.02, 0.1), start=None, **how):
    u0, u1 = -p.w / 2 if u0 is None else u0, p.w / 2 if u1 is None else u1
    if getattr(p, "free", False):
        out, u = [], u0 + p.r.uniform(0.0, 0.2)
        for q in items:
            name, k = (q, how) if isinstance(q, str) else q
            if name not in SHAPES or SHAPES[name].get("stand") == "lean" or u > u1 - 0.3:
                continue
            f = p.yard.form(name, SHAPES[name]["use"][0])
            got = line(p, name, 1, u, -p.d / 2 + (f.hi[2] - f.lo[2]) / 2 + 0.05, gap, loose=0.04, sway=0.03)
            u += (np.ptp((got[0].poly - (p.x, p.z)) @ np.array(p.way(1, 0))) if got else 0.4) + p.r.uniform(*gap)
            out += got
        return out
    v = -p.d / 2 - 0.2
    return p.yard.row(p.at(u0, v), p.at(u1, v), [(q, dict(how)) if isinstance(q, str) else q for q in items], normal=p.way(0, 1), y=p.y, r=p.r, gap=gap, start=start, reach=3.2, lane=0.14, road=0.14)


def before(p, back, name, share=0.7, near=0.05):
    y, r, n, out = p.yard, p.r, np.array(p.way(0, 1)), []
    for q in back:
        if r.random() > share:
            continue
        v = y.choose(name, *q.poly.mean(0), r)
        f = y.form(name, v)
        c = q.poly.mean(0)
        reach = max((q.poly - c) @ n) + (f.hi[2] - f.lo[2]) / 2 + r.uniform(near, near + 0.09)
        got = y.put(name, *(c + n * reach), p.turn, v=v, r=r, wander=0.1, tries=5, loose=0.05)
        if got is not None:
            out.append(got)
    return out


def line(p, name, n, u, v, gap=(0.02, 0.12), turn=0.0, loose=0.05, sway=0.06, **k):
    y, r, out = p.yard, p.r, []
    for _ in range(n):
        at = p.at(u, v)
        pick = k.get("v") if k.get("v") is not None else y.choose(name, *at, r)
        f = y.form(name, pick)
        size = k.get("size") or float(r.uniform(0.93, 1.07))
        wide = (abs(math.cos(turn)) * (f.hi[0] - f.lo[0]) + abs(math.sin(turn)) * (f.hi[2] - f.lo[2])) * size
        got = p.put(name, u + wide / 2, v + r.normal(0, sway), turn, **{**k, "v": pick, "size": size, "wander": 0.12, "tries": 5, "loose": loose})
        if got is not None:
            out.append(got)
        u += wide * (1 if got is not None else 0.4) + r.uniform(*gap)
    return out


def stack(p, items, share=0.5, most=1.35, twice=0.25):
    done = []
    for q in items:
        if q.y1 - q.y0 < most and p.r.random() < share:
            up = p.yard.pile(q, [q.form.name], p.r, 0.07)
            done += up
            if up and up[0].y1 - q.y0 < most and p.r.random() < twice:
                done += p.yard.pile(up[0], [q.form.name], p.r, 0.06)
    return done


def about(p, names, u, v, wide, deep, tries=7):
    r = p.r
    return [q for q in (p.put(n, u + r.uniform(-wide, wide) / 2, v + r.uniform(-deep, deep) / 2, wander=0.5, tries=tries) for n in names) if q is not None]


def ring(p, c, names, reach, inward=True, arc=(0, TAU)):
    r = p.r
    n = len(names)
    out = []
    for k, name in enumerate(names):
        a = arc[0] + (arc[1] - arc[0]) * (k + r.uniform(0.2, 0.8)) / n
        q = reach * r.uniform(0.92, 1.15)
        out.append(p.put(name, c[0] + math.cos(a) * q, c[1] + math.sin(a) * q, face(math.cos(a), math.sin(a)) if inward else None, wander=0.3, tries=8, loose=0.2))
    return [q for q in out if q is not None]


def camp(y, p, who="families from one village"):
    r = p.r
    n = 3 if p.w > 7.2 else 2 if p.w > 4.8 else 1
    with y.group("camp", "one village: tents side by side, one fire, one cart", who=who):
        back = -p.d / 2 + 1.75
        up = []
        for i in range(n):
            u = (i - (n - 1) / 2) * (p.w - 2.7) / max(1, n - 1) if n > 1 else 0
            for size in (r.uniform(0.84, 0.95), 0.78, 0.72):
                got = p.put("tent", u, back + r.uniform(-0.1, 0.15), end(-u * 0.1, 1) + r.normal(0, 0.06), size=float(size), wander=0.35, tries=7, loose=0.05)
                if got is not None:
                    break
            if got is None:
                got = p.put("sling", u, back, 0.0, wander=0.5, tries=7)
            if got is not None:
                up.append((u, got))
        fire = p.put("firepit", r.uniform(-0.4, 0.4), p.d * 0.26, wander=0.4, tries=10)
        c = (0.0, p.d * 0.26) if fire is None else tuple(np.array([[math.cos(p.turn), -math.sin(p.turn)], [math.sin(p.turn), math.cos(p.turn)]]) @ (fire.poly.mean(0) - (p.x, p.z)))
        ring(p, c, ["bench", "log", "stool", "stool", "pallet", "pot"][: 3 + n], 1.05, True, (-0.4, math.pi + 0.4))
        about(p, ["woodheap", "pot", "bucket", "jar"], c[0] + (1.4 if c[0] < 0 else -1.4), c[1], 1.2, 1.0)
        for u, got in up:
            for name in r.permutation(["bundle", "bundle", "basket", "chest", "bundle", "sack", "jar", "bucket"])[: int(r.integers(2, 5))]:
                p.put(str(name), u + r.choice([-1, 1]) * r.uniform(0.35, 0.95), back + 1.55 + r.uniform(-0.2, 0.5), wander=0.35, tries=7)
        if n > 1:
            p.put("cart", p.w * 0.36, p.d * 0.2, r.normal(0, 0.2) + (0 if r.random() < 0.5 else math.pi), wander=0.7, tries=9, loose=0.05)
        if n > 2:
            p.put("washing", -p.w * 0.1, p.d * 0.45, r.normal(0, 0.1), wander=0.6, tries=9)


def sleepers(y, p, who="families from the valley"):
    r = p.r
    n = max(1, round(p.w / 3.7))
    with y.group("sleeping row", "bedding side by side, heads to the wall, canvas slung over it", who=who):
        roofs = []
        for i in range(n):
            u = (i - (n - 1) / 2) * p.w / n
            got = None
            for name in (("awning", "sling") if (i + p.x) % 3 > 0.8 else ("sling", "awning")):
                got = p.snug(name, u, 0.2, 0, -1, slide=0.35, tries=6, lane=0.12, road=0.1)
                if got is not None:
                    break
            roofs.append((u, got))
        count = 0
        for u, got in roofs:
            if got is None:
                continue
            wide = got.form.hi[0] - got.form.lo[0]
            k = max(2, int((wide - 0.2) / 1.0))
            for e in range(k):
                at = u + (e - (k - 1) / 2) * 1.02
                bed = p.put("pallet", at, -p.d / 2 + 1.12 + r.uniform(-0.05, 0.12), math.pi / 2 + (math.pi if r.random() < 0.15 else 0), wander=0.18, tries=6, loose=0.06, lane=0.1, road=0.1)
                if bed is not None:
                    count += 1
                    c = np.array(p.at(at, -p.d / 2 + 0.6))
                    if r.random() < 0.6:
                        y.put(str(r.choice(["bundle", "bundle", "sack"])), *c, y=bed.y1, over=True, r=r, wander=0.2, tries=6, lane=None, road=None)
            about(p, [str(q) for q in r.permutation(["bundle", "basket", "jar", "bucket", "stool", "chest", "bundle"])[: int(r.integers(2, 4))]], u, p.d * 0.3, wide * 0.8, 0.7)
    return count


def tables(y, p, who="the garrison"):
    r = p.r
    n = max(1, int((p.w - 0.2) / 2.12))
    with y.group("long tables", f"{who} eat here in turns, all at one board", who=who):
        done = feast(y, p.x, p.z, p.turn, n, r, None)
        about(p, ["barrel", "basket"], p.w * 0.46, -p.d * 0.3, 0.6, 0.4)
        about(p, ["tub", "bucket"], -p.w * 0.46, p.d * 0.3, 0.6, 0.4)
    return done


def cooks(y, p):
    r = p.r
    with y.group("field kitchen", "the kitchens cannot feed seven hundred", who="cooks"):
        rank(p, ["firewood", "firewood"], -p.w / 2, p.w * 0.12)
        p.put("oven", p.w * 0.3, -p.d * 0.26, 0.05, wander=0.6, tries=10)
        got = [p.put("cauldron", u, v, wander=0.5, tries=9) for u, v in ((-p.w * 0.3, -p.d * 0.02), (-p.w * 0.02, 0.05), (p.w * 0.28, p.d * 0.16))[: 3 if p.w > 6 else 2]]
        t = p.put("table", -p.w * 0.12, p.d * 0.36, 0.0, v=0, wander=0.5, tries=9, loose=0.06)
        if t is not None:
            seat(y, t, ["stool"], r, y.level(*t.poly.mean(0)))
        p.put("block", p.w * 0.12, -p.d * 0.2, wander=0.6)
        p.put("woodheap", p.w * 0.1, -p.d * 0.3, wander=0.7)
        two = line(p, "barrel", 3, p.w * 0.2, p.d * 0.42)
        for q in got:
            if q is not None:
                c = q.poly.mean(0)
                for name in ("bucket", "pot", "basket", "stool", "tub")[: int(r.integers(2, 5))]:
                    a = r.uniform(0, TAU)
                    y.put(name, c[0] + math.cos(a) * 1.05, c[1] + math.sin(a) * 1.05, r=r, wander=0.35, tries=7)
        about(p, ["tub", "sack", "sack", "basket"], p.w * 0.3, p.d * 0.3, 1.6, 0.8)
        return two


def horses(y, p, who="the grooms"):
    r = p.r
    n = max(1, int((p.w + 0.35) / 3.3))
    with y.group("horse line", "horses that find no stall, heads to the wall", who=who):
        rail = -p.d / 2 + 1.0
        got = [p.put("rail", (i - (n - 1) / 2) * 3.27, rail, 0.0, v=0, size=float(r.uniform(0.97, 1.02)), wander=0.12, tries=5, loose=0.02) for i in range(n)]
        for i in range(n):
            u = (i - (n - 1) / 2) * 3.27
            kind = ("trough", "sheaf", "trough", "sheaf_down")[(i + int(p.x)) % 4]
            for e in (0,) if kind == "trough" else (-0.8, 0.1, 0.9):
                p.put(kind, u + e, rail - 0.56, 0.0 if kind == "trough" else None, wander=0.18, tries=6, loose=0.05)
            for e in (-0.8, 0.8):
                p.put("straw", u + e + r.uniform(-0.3, 0.3), rail + r.uniform(1.0, 1.7), wander=0.4, tries=4, guard=False, lane=None, road=None)
            if r.random() < 0.7:
                p.put("bucket", u + r.uniform(-1.2, 1.2), rail + 0.35, wander=0.3)
        rank(p, ["tools", "saddles", "tools"], p.w * 0.05, p.w / 2)
        about(p, ["barrow", "tools_down", "bucket"], r.choice([-1, 1]) * p.w * 0.42, p.d * 0.3, 1.2, 0.8)
    return sum(q is not None for q in got)


def cartpark(y, p, who="carters"):
    r = p.r
    n = max(1, int(p.w / 2.0))
    wide = p.w / n
    skew = r.normal(0, 0.05)
    with y.group("cart park", "backed to the wall side by side, shafts out, so that they can be pulled away", who=who):
        done = []
        for i in range(n):
            u = (i - (n - 1) / 2) * wide
            name = "wagon" if i == n - 1 and p.d > 4.9 else "cart" if i or n < 3 else "cart_broken"
            got = p.put(name, u, r.uniform(-0.25, 0.3) - 0.1, skew, wander=0.3, tries=8, loose=0.045, v=1 if name == "cart_broken" else None)
            if got is None:
                got = p.put("cart", u, 0.1, skew + math.pi, wander=0.45, tries=8, loose=0.07)
            done.append(got)
        rank(p, ["wheel", "wheel"], -p.w / 2, p.w / 2, gap=(0.05, 0.5))
        for i, q in enumerate(done):
            if q is not None and r.random() < 0.5:
                c = q.poly.mean(0)
                y.put(str(r.choice(["pallet", "sack", "bundle"])), *c, p.turn + math.pi / 2, r=r, wander=0.4, tries=8, loose=0.1)
        about(p, ["sledge", "sack", "crate"], r.choice([-1, 1]) * p.w * 0.45, p.d * 0.4, 1.2, 0.6)
    return sum(q is not None for q in done)


def pen(y, p, beast, why):
    r = p.r
    w, d = p.w - 0.5, p.d - 0.5
    with y.group(f"pen for {beast}", why, who=beast):
        c = [(-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2)]
        made, gap = 0, int(r.integers(1, 4))
        for k in range(4):
            a, b = np.array(c[k]), np.array(c[(k + 1) % 4])
            long = np.linalg.norm(b - a)
            u = (b - a) / long
            n = max(1, round(long / 2.0))
            for i in range(n):
                q = a + u * long * (i + 0.5) / n
                if k == gap and i == n // 2:
                    made += p.put("hurdle", *(q + np.array([u[1], -u[0]]) * 0.55), end(*u) + 0.6, wander=0.35, tries=8, loose=0.04) is not None
                    continue
                for size in (long / n / 2.12, long / n / 2.3):
                    got = p.put("hurdle", *q, end(*u), v=int(r.choice([0, 1])), size=size, wander=0.07, tries=6, loose=0.012, touch=2e-3)
                    if got is not None:
                        made += 1
                        break
        p.put("trough", 0, -d * 0.3, 0.05, wander=0.5)
        for name in ("straw", "straw", "sheaf_down", "straw", "bucket"):
            p.put(name, r.uniform(-0.3, 0.3) * w, r.uniform(-0.28, 0.3) * d, wander=0.6, tries=8)
    return made


def stock(y, p, name, who, why):
    r = p.r
    f = y.form(name, SHAPES[name]["use"][0])
    n = max(2, int(p.w / (f.hi[0] - f.lo[0] + 0.07)))
    with y.group(f"stock: {name}", why, who=who):
        back = rank(p, [name] * n, gap=(0.02, 0.08))
        front = before(p, back, name, 0.8 if p.d > 1.9 else 0.45)
        up = stack(p, back, 0.62 if name != "cask" else 0.0)
        n = len(back) + len(front) + len(up)
        if front:
            q = front[0] if r.random() < 0.5 else front[-1]
            c = q.poly.mean(0) + np.array(p.way(r.choice([-0.8, 0.8]), 0.3))
            y.put({"barrel": "bucket", "sacks": "sack", "crate": "rope", "arrows": "crate", "bale": "bundle"}.get(name, "basket"), *c, r=r, wander=0.4, tries=8)
    return n


def wood(y, p, who="the woodcutters"):
    r = p.r
    with y.group("firewood in ranks", f"cooking and warmth for seven hundred, split and stacked by {who}", who=who):
        n = max(1, int(p.w / 1.75))
        back = rank(p, ["firewood"] * n, gap=(0.03, 0.14))
        if p.d > 2.2:
            before(p, back[: max(1, n // 2)], "firewood", 0.7, 0.12)
            e = r.choice([-1, 1]) * p.w * 0.3
            p.put("block", e, p.d * 0.2, wander=0.5, v=0)
            p.put("woodheap", e * 0.3, p.d * 0.22, wander=0.6)
            about(p, ["chips", "basket", "log"], e, p.d * 0.3, 1.6, 0.8)
    return len(back)


def carpenters(y, p):
    r = p.r
    with y.group("carpenters' yard", "one gang cuts beams and boards for doors, hoardings and roofs", who="the carpenters"):
        rank(p, ["balks", "boards", "poles"], gap=(0.05, 0.2))
        rank(p, ["ladder", "board", "board"], p.w * 0.1, p.w / 2)
        k = dict(loose=0.035, wander=0.35, tries=9)
        p.put("balks", -p.w * 0.24, -p.d * 0.16, 0.0, **k)
        p.put("logs", p.w * 0.2, -p.d * 0.12, 0.0, **k)
        for u in (-0.27, 0.25):
            q = p.put("sawhorse", p.w * u, p.d * 0.16, 0.0, **k)
            if q is not None:
                about(p, ["chips", "tools_down"], p.w * u, p.d * 0.22, 1.2, 0.9)
        p.put("boards", 0.0, p.d * 0.02, 0.0, **k)
        p.put("log", 0.1, p.d * 0.34, 0.0, **k)
        p.put("log", -p.w * 0.2, p.d * 0.42, 0.0, **k)
        p.put("board_flat", p.w * 0.08, p.d * 0.2, math.pi / 2, **k)
        p.put("board_flat", p.w * 0.3, p.d * 0.4, math.pi / 2, **k)
        p.put("bench", p.w * 0.4, p.d * 0.3, 0.0, wander=0.6)
        about(p, ["chips", "chips", "block", "basket"], 0, p.d * 0.2, p.w * 0.7, p.d * 0.4)


def masons(y, p):
    r = p.r
    with y.group("masons' yard", "stone cut and lifted for the walls the frost brought down", who="the masons"):
        k = dict(loose=0.05, wander=0.6, tries=9)
        p.put("crane", p.w * 0.1, -p.d * 0.05, 0.0, wander=1.0, tries=12)
        rank(p, ["ashlars", "ashlars", "tools"], gap=(0.1, 0.3))
        p.put("banker", -p.w * 0.3, p.d * 0.3, 0.0, **k)
        p.put("banker", -p.w * 0.06, p.d * 0.36, 0.0, **k)
        p.put("lime", p.w * 0.36, -p.d * 0.22, 0.0, **k)
        p.put("sand", p.w * 0.36, p.d * 0.12, None, wander=0.6, tries=9)
        line(p, "ashlar", 4, -p.w * 0.46, p.d * 0.06, (0.08, 0.3), sway=0.1)
        p.put("sledge", p.w * 0.2, p.d * 0.42, 0.0, **k)
        about(p, ["tools_down", "bucket", "ashlar", "chips", "barrow", "tub"], -p.w * 0.12, p.d * 0.2, p.w * 0.6, p.d * 0.4)
        about(p, ["bucket", "tools_down"], p.w * 0.36, p.d * 0.0, 1.0, 0.8)


def washers(y, p):
    r = p.r
    with y.group("washing place", "bandages boiled ready, and the bedding of the valley families", who="the washers"):
        for i in range(2 if p.d > 3.8 else 1):
            p.put("washing", r.uniform(-0.2, 0.2), -p.d * 0.36 + i * 1.25, 0.0, wander=0.4, tries=9, loose=0.05)
        c = p.put("cauldron", p.w * 0.32, p.d * 0.22, wander=0.5)
        tubs = line(p, "tub", 3, -p.w * 0.4, p.d * 0.2, (0.05, 0.2))
        p.put("bench", -p.w * 0.1, p.d * 0.4, 0.0, wander=0.4)
        about(p, ["bucket", "bucket", "basket", "basket_down", "bucket", "stool"], -p.w * 0.1, p.d * 0.3, p.w * 0.6, 1.0)
        if c is not None:
            about(p, ["woodheap", "bucket"], p.w * 0.34, p.d * 0.4, 1.0, 0.6)
    return len(tubs)


def surgeon(y, p):
    r = p.r
    with y.group("surgeon's corner", "made ready near the water: nobody is hurt yet", who="the surgeon"):
        if p.snug("awning", 0, 0, 0, -1, slide=0.6, lane=0.1) is None:
            p.put("sling", 0, -p.d * 0.3, 0)
        p.put("table", 0.2, -p.d * 0.22, 0.0, v=0, wander=0.4, loose=0.05)
        for i in range(3):
            p.put("bier", -p.w * 0.3 + i * 0.8, p.d * 0.22, math.pi / 2, wander=0.3, loose=0.05, tries=8)
        line(p, "bucket", 3, p.w * 0.18, p.d * 0.06, (0.1, 0.2))
        about(p, ["tub", "tub", "chest", "stool", "basket", "bench"], p.w * 0.3, p.d * 0.2, 1.8, 1.4)


ARMS = (
    ("arrow point", "sheaves counted out to each man who goes up", (("arrows", 7), ("crate", 2)), ("bench", "crate", "stool")),
    ("shields for the parapet", "one to every second man on the wall", (("pavise", 5), ("shields", 1)), ("bench", "basket")),
    ("stones to go up", "sorted by weight, carried up in baskets", (("stones", 4),), ("basket", "basket", "basket", "barrow", "bucket")),
    ("spears and edges", "ground sharp before they go up", (("spears", 2), ("shields", 2)), ("grindstone", "bucket", "stool", "bench")),
    ("against fire", "full barrels and wet hides, in case the roofs burn", (("barrel", 4), ("tub", 2)), ("bucket", "bucket", "bucket", "hides", "bucket", "ladder_flat")),
)


def arms(y, p, kit):
    name, why, row, rest = ARMS[kit % len(ARMS)]
    with y.group(name, why, who="the guards"):
        got = rank(p, [n for n, k in row for _ in range(k)], gap=(0.03, 0.14))
        first = [q for q in got if q.form.name == row[0][0]]
        if row[0][0] in ("arrows", "stones"):
            before(p, first, row[0][0], 0.6)
        if row[0][0] == "arrows":
            stack(p, [q for q in got if q.form.name == "crate"], 0.7)
        about(p, rest, 0, p.d * 0.18, p.w * 0.85, p.d * 0.5)
    return len(got)


def barricade(y, p, why):
    r = p.r
    with y.group("barricade", why, who="the gate watch"):
        k = dict(loose=0.06, wander=0.45, tries=9)
        p.put("cart_broken", -p.w * 0.18, -p.d * 0.05, math.pi / 2, v=1, **k)
        p.put("cheval", p.w * 0.3, p.d * 0.25, 0.0, **k)
        p.put("cheval", p.w * 0.3, -p.d * 0.2, 0.0, **k)
        rank(p, ["balks", "poles"])
        line(p, "basketwork", 3, -p.w * 0.45, p.d * 0.4, (0.03, 0.1))
        about(p, ["barrel_down", "sacks", "log", "stones"], 0, p.d * 0.2, p.w * 0.8, p.d * 0.5)


def hayyard(y, p):
    r = p.r
    with y.group("hay yard", "forked off the wagons before the gates closed, far from the walls", who="the grooms"):
        p.put("wagon", -p.w * 0.2, 0, 0.0, wander=0.5, v=0, loose=0.06)
        rank(p, ["hay", "hay"], gap=(0.05, 0.3))
        p.put("hay", p.w * 0.25, p.d * 0.1, wander=0.7, v=0)
        line(p, "sheaf", 5, 0.0, p.d * 0.38, (0.0, 0.06))
        about(p, ["straw", "tools_down", "sheaf_down", "ladder_flat"], p.w * 0.1, p.d * 0.2, p.w * 0.6, p.d * 0.5)


def food(y, p):
    r = p.r
    with y.group("food shared out", "bread and pottage by the ladle, one stall to each village", who="the cooks"):
        n = max(1, int(p.w / 2.9))
        for i in range(n):
            u = (i - (n - 1) / 2) * p.w / n
            p.put("stall", u, -p.d * 0.1, 0.0, wander=0.3, loose=0.05)
            about(p, [str(q) for q in r.permutation(["basket", "basket", "barrel", "sack", "bucket", "pot", "tub"])[:4]], u, -p.d * 0.32, 2.2, 0.6)
        p.put("bench", 0.3, p.d * 0.4, 0.0, wander=0.5)


def lean(y, p, use, who, why):
    r = p.r
    inside = {
        "work": (("table", "sawhorse", "tools", "tools"), ("stool", "chips", "basket", "block")),
        "beasts": (("trough", "sheaf", "sheaf"), ("straw", "straw", "bucket")),
        "stores": (("sacks", "barrel", "barrel", "crate", "crate"), ("basket", "sack")),
        "smith": (("anvil", "tools", "barrel", "tools"), ("block", "bucket", "basket")),
        "arms": (("spears", "shields", "arrows", "arrows"), ("crate", "bench")),
    }[use]
    with y.group(f"lean-to for {use}", why, who=who):
        got = p.snug("leanto", 0, 0, 0, -1, slide=0.6, lane=0.12, road=0.1, tries=12) or p.snug("awning", 0, 0, 0, -1, slide=0.6, lane=0.12, road=0.1, tries=8)
        if got is None:
            return 0
        wide = (got.form.hi[0] - got.form.lo[0]) * 0.42
        c = got.poly.mean(0) - (p.x, p.z)
        u = c[0] * math.cos(p.turn) - c[1] * math.sin(p.turn)
        back = rank(p, list(inside[0]), u - wide, u + wide)
        if use == "stores":
            stack(p, back, 0.5)
        about(p, inside[1], u, 0.1, wide * 1.7, p.d * 0.5)
    return 1


def belongings(y, p, who="a family from the valley"):
    r = p.r
    with y.group("all they carried up", f"what {who} brought on their backs and on one barrow", who=who):
        got = rank(p, ["chest", "bundle", "basket", "bundle", "sack", "bundle"][: max(3, int(p.w / 0.62))], gap=(0.0, 0.08))
        big = [q for q in got if q.form.name in ("chest", "bundle")]
        for q in big:
            if r.random() < 0.6:
                y.pile(q, [str(r.choice(["bundle", "bundle", "sack"]))], r, 0.08)
        before(p, got, "bundle", 0.4)
        about(p, ["stool", "pot", "bucket", "barrow"][: int(r.integers(1, 5))], 0, p.d * 0.3, p.w * 0.8, 0.5)
    return len(got)


def timber(y, p, who="the carpenters"):
    r = p.r
    with y.group("timber laid ready", f"sorted by length by {who}, for hoardings and for the next hole in the wall", who=who):
        rank(p, ["balks", "boards"] if p.w > 5.6 else ["balks"], gap=(0.05, 0.2))
        k = dict(loose=0.03, wander=0.3, tries=9)
        p.put(str(r.choice(["logs", "boards"])), -p.w * 0.04, -p.d * 0.05, 0.0, **k)
        p.put("poles", 0.0, p.d * 0.24, 0.0, **k)
        p.put("log", 0.1, p.d * 0.4, 0.0, **k)
        about(p, ["chips", "rope", "block"][: int(r.integers(1, 4))], r.choice([-1, 1]) * p.w * 0.35, p.d * 0.3, 1.0, 0.8)


def stones(y, p, who="the masons"):
    r = p.r
    with y.group("stone sorted", f"{who} square the good ones for the wall; the rest goes up to be thrown", who=who):
        rank(p, ["ashlars", "tools"], gap=(0.1, 0.3))
        p.put("rubble", p.w * 0.12, p.d * 0.1, wander=0.5, tries=9)
        line(p, "ashlar", 3, -p.w * 0.46, p.d * 0.3, (0.06, 0.25), sway=0.1)
        about(p, ["barrow", "basket", "bucket"], p.w * 0.3, p.d * 0.36, 1.2, 0.6)

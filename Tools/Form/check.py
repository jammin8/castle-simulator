import json, math, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); import plan
AGREED = {"Water gate": dict(width=1.3), "Keep stair": dict(sill=25.5)}
def deep(x, z, name, kept={}):
    f = os.path.join(os.environ.get("FORM_NOW", "now"), "inner.f32")
    if abs(x) < 255 and -311 < z < 263 and os.path.exists(f):
        import numpy as np
        if not kept: kept["h"] = np.fromfile(f, "<f4").reshape(1153, 1025)
        return round(float(kept["h"][int(round((z + 312) * 2)), int(round((x + 256) * 2))]), 2)
    return min((math.hypot(q[0] - x, q[1] - z), q[2]) for r in plan.ROADS if r["name"] == name for q in r["points"])[1]
def main():
    mesh, report = sys.argv[1], sys.argv[2]; tmp = os.path.splitext(report)[0] + ".lines"; clean = lambda s: s.replace(" ", "_")
    with open(tmp, "w") as f:
        real = os.path.join(os.environ.get("FORM_NOW", "now"), "tracks.json"); real = json.load(open(real)) if os.path.exists(real) else {}
        laid = os.environ.get("FORM_LAID"); laid = {r["name"]: r for r in json.load(open(laid))["roads"]} if laid else {}
        for r in plan.ROADS:
            if r["name"] in laid: r = laid[r["name"]]
            elif len(real.get(r["name"], [])) > 1: r = dict(r, points=[(q[0], q[1], deep(q[0], q[1], r["name"])) for q in real[r["name"]]])
            f.write(f"road {clean(r['name'])} {r['width']} {len(r['points'])} " + " ".join(f"{x} {z} {y} 0 0 0" for x, z, y in r["points"]) + "\n")
        for g in plan.GATES.values():
            g = {**g, **AGREED.get(g["name"], {})}
            (ax, az), (bx, bz) = plan.WALLS[g["wall"]]["line"][g["leg"]:g["leg"] + 2]; l = math.hypot(bx - ax, bz - az); f.write(f"gate {clean(g['name'])} {g['width']} 1 {g['at'][0]} {g['at'][1]} {g['sill']} {-(bz - az) / l} {(bx - ax) / l} 0\n")
        water = sys.argv[3] if len(sys.argv) > 3 else os.path.join(HERE, "../../Build/Form/water.json")
        if os.path.exists(water):
            for n, s in json.load(open(water))["streams"].items(): f.write(f"stream {clean(n)} 1 {len(s['points'])} " + " ".join(f"{q['x']} {q['z']} {q['surface']} {q['bed']} {q['left']} {q['right']}" for q in s["points"]) + "\n")
    subprocess.run([os.environ.get("FORM_CHECK", os.path.join(HERE, "../out/check")), mesh, tmp, report], check=True)
main()

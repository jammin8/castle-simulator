import os, subprocess, sys
from PIL import Image
from concurrent.futures import ThreadPoolExecutor
import numpy as np
VIEWS = dict(
    overview=(-70, 95, 175, 2, 8, -50, 36), high_east=(150, 120, 90, 5, 6, -50, 36), top=(0, 250, -44, 0, 0, -45, 34), valley=(30, 45, 300, 0, 16, -60, 34), far=(-120, 260, 900, 0, 40, -120, 32),
    south=(0, 1.65, 96, 0, 13, -30, 40), east=(112, 22, -40, 30, 9, -52, 48), west=(-118, 12, -40, -30, 11, -52, 44), north=(24, 14, -190, 0, 16, -80, 38),
    foot_south=(14, 1.65, 24, 22, 7.5, -2, 48), foot_east=(82, 1.65, -52, 54, 12, -60, 48), foot_west=(-68, 1.65, -30, -52, 11, -45, 48), foot_north=(26, 1.65, -124, 0, 18, -100, 48), ward=(-6, 1.65, -8, 6, 15, -60, 48), gorge=(80, 1.65, 6, 72, 6, -60, 44))
LIFT = {"south", "east", "west", "north", "foot_south", "foot_east", "foot_west", "foot_north", "ward", "gorge"}
def ground(folder):
    a = np.fromfile(folder + "/inner.f32", "<f4").reshape(1153, 1025); b = np.fromfile(folder + "/middle.f32", "<f4").reshape(1025, 1025)
    return lambda x, z: float(a[int(round((z + 312) * 2)), int(round((x + 256) * 2))]) if abs(x) < 256 and -312 < z < 264 else float(b[int(round((z + 1024) / 2)), int(round((x + 1024) / 2))])
def place(h):
    out = {}
    for n, (x, y, z, ax, ay, az, lens) in VIEWS.items():
        base = h(x, z); y = base + y if n in LIFT else max(y, base + 12); t = np.linspace(0.02, 0.8, 60)
        need = max([h(x + (ax - x) * k, z + (az - z) * k) - (y + (ay - y) * k) for k in t])
        if need > 0 and n not in LIFT: y += need * 1.6 + 6
        elif need > 0: print("view", n, "looks through ground by %.1f m" % need)
        out[n] = (x, y, z, ax, ay, az, lens)
    return out
def main():
    mesh, out, tool = sys.argv[1], sys.argv[2], sys.argv[3]; names = sys.argv[4].split(",") if len(sys.argv) > 4 and sys.argv[4] != "all" else list(VIEWS); styles = sys.argv[5].split(",") if len(sys.argv) > 5 else ["wire", "clay"]; size = sys.argv[6] if len(sys.argv) > 6 else "1400x860"
    os.makedirs(out, exist_ok=True); w, h = size.split("x"); views = place(ground(os.environ.get("FORM_NOW", "now"))); flat = [str(v) for n in names for v in (n, *views[n])]
    for style in styles:
        for side in ([("", "1")] if style == "wire" else [("", "1"), ("_b", "-1")] if "both" in sys.argv else [("", "1")]):
            tmp = f"{out}/.{style}{side[0]}"; os.makedirs(tmp, exist_ok=True); subprocess.run([tool, mesh, tmp, style, side[1], w, h, *flat], check=True)
            for n in names: Image.open(f"{tmp}/{n}.pgm").save(f"{out}/{n}_{style}{side[0]}.png", optimize=False); os.remove(f"{tmp}/{n}.pgm")
            os.rmdir(tmp)
if __name__ == "__main__": main()

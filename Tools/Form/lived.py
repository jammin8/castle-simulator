import os, re, subprocess, sys, tempfile
import numpy as np
BEDS = r"barracks_ground|dormitory$|guest_house|infirmary|priest's_house|clerk's_house|constable's_house|ostler's_house|pass_lodging|alms|bedchamber_(west|east)|lodge_room|gate_lodge|herdsman|old_hall|long_stable|cow_house|watch-house"
SIEGE = r"great_hall|guard_hall$|guard_room|_guard$|_watch$|_loft$|_floor_[1-3]|gable_room|gate_chamber|great_chamber_|lord's_hall_|weaver|dyer_room|chandler|cordwainer|saddler_room|masons'_lodge|hay_barn|storehouse|cooper"
class World:
    def __init__(s, path, tool):
        with open(path, "rb") as f: f.read(4); n, m = np.fromfile(f, "<u4", 2)
        s.path, s.tool = path, tool; s.p = np.memmap(path, "<f8", "r", 12, (int(n), 3)); s.t = np.memmap(path, "<i4", "r", 12 + 24 * int(n), (int(m), 3))
    def cast(s, at, way):
        at, way = np.asarray(at, float).reshape(-1, 3), np.asarray(way, float).reshape(-1, 3)
        with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR", "/tmp")) as d:
            np.concatenate([at, way], 1).astype("<f4").tofile(d + "/in"); subprocess.run([s.tool, s.path, d + "/in", d + "/out"], check=True); h = np.fromfile(d + "/out", "<i4")
        far = np.full(len(at), np.inf); k = np.flatnonzero(h >= 0); q = s.p[s.t[h[k]].ravel()].reshape(-1, 3, 3); n = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]); far[k] = np.einsum("ij,ij->i", q[:, 0] - at[k], n) / np.where(abs(e := np.einsum("ij,ij->i", way[k], n)) < 1e-12, 1e-12, e); return far
def main():
    mesh, tool, court = sys.argv[1], sys.argv[2], (0.0, -22.0); w = World(mesh, tool); rows = [r.split() for r in open(os.path.splitext(mesh)[0] + ".places") if r.strip()]
    rooms = [(r[1], *map(float, r[2:5]), float(r[7]), float(r[8])) for r in rows if r[0] == "room" and (re.search(BEDS, r[1]) or re.search(SIEGE, r[1]))]; doors = [(r[1], *map(float, r[2:9])) for r in rows if r[0] == "door"]
    at, own = [], []
    for i, (n, x, y, z, a, b) in enumerate(rooms):
        for u in np.arange(-a / 2 + 0.25, a / 2 - 0.2, 0.5):
            for v in np.arange(-b / 2 + 0.25, b / 2 - 0.2, 0.5): at.append((x + u, y + 1.0, z + v)); own.append(i)
    at, own = np.array(at), np.array(own); level = np.zeros(len(at), int); live = np.arange(len(at)); good = {k: np.zeros(len(rooms)) for k in (0, 1, 2)}; down, up = np.array([0, -1.0, 0]), np.array([0, 1.0, 0])
    cx, cz = np.meshgrid(np.arange(-4.5, 4.51, 0.25), np.arange(-26, -17.9, 0.5)); yard = np.stack([cx.ravel() + court[0], np.full(cx.size, 13.4), cz.ravel()], 1)
    side = np.array([(x + s * o * nx, y + 1.0, z + s * o * nz) for n, x, y, z, nx, nz, a, b in doors for s in (1, -1) for o in (0.5, 0.9)]); extra = np.concatenate([yard, side, side]); eway = np.concatenate([np.tile(down, (len(yard) + len(side), 1)), np.tile(up, (len(side), 1))]); more = None
    for turn in range(3):
        q = at[live]; k = len(q); rays, ways = np.concatenate([q, q]), np.concatenate([np.tile(down, (k, 1)), np.tile(up, (k, 1))])
        if turn == 0: rays, ways = np.concatenate([rays, extra]), np.concatenate([ways, eway])
        d = w.cast(rays, ways); lo, hi = d[:k], d[k:2 * k]
        if turn == 0: more = d[2 * k:]
        ok = (lo < 1.6) & (hi < 12) & (lo + hi >= 1.0); np.add.at(good[turn], own[live[ok]], 0.25); on = hi < 12; at[live[on], 1] += hi[on] + 1.0; live = live[on]
        if not len(live): break
    bed = lambda n: bool(re.search(BEDS, n)); tot = {True: 0.0, False: 0.0}; lines = []
    for i, r in enumerate(rooms):
        up1 = good[1][i] + good[2][i] if not re.search(r"_floor_|gate_|guard|chamber|great_hall|lord", r[0], re.I) else 0; s = good[0][i] + up1; tot[bed(r[0])] += s; lines.append((bed(r[0]), s, r[0], good[0][i], up1))
    y = 13.4 - more[:len(yard)].reshape(cx.shape); mid = np.nanmedian(np.where(np.isfinite(y), y, np.nan), axis=1, keepdims=True); falls = []
    for j in range(len(y)):
        use = np.isfinite(y[j]) & (abs(y[j] - mid[j]) < 0.35)
        if use.sum() > 12: f = np.polyfit(cx[j][use], y[j][use], 1); falls.append((abs(f[0]) * 100, float(cz[j, 0]), float(np.abs(y[j][use] - np.polyval(f, cx[j][use])).max())))
    falls.sort(reverse=True); worst = falls[0] if falls else (99, 0, 0)
    m = len(side); a, b = more[len(yard):len(yard) + m].reshape(-1, 2, 2), more[len(yard) + m:].reshape(-1, 2, 2); steps, low = [], []
    for d, dn, hu in zip(doors, a, b):
        if re.search(r"loft|hoist|hay|hatch|pitching", d[0], re.I): continue
        for s in (0, 1):
            drop = dn[s, 0] - 1.0
            if 0.45 < drop < 9 or -0.95 < drop < -0.45: steps.append((abs(drop), drop, d, "in front" if s == 0 else "behind"))
            head = dn[s, 0] + hu[s, 0]
            if head < 1.75 and drop < 0.45: low.append((head, d, "in front" if s == 0 else "behind"))
    print(f"SLEEPING FLOOR under a roof: {tot[True]:.0f} m2 in rooms meant for it (aim 640), {tot[False]:.0f} m2 more in halls, towers and shops during a siege  {'PASS' if tot[True] >= 640 else 'SHORT by %.0f' % (640 - tot[True])}")
    print(f"UNLOADING COURT: crossfall {worst[0]:.1f} % at worst (z {worst[1]:.1f}), middle {np.median([f[0] for f in falls]):.1f} % (aim 3 at most), {sum(f[0] > 3 for f in falls)} of {len(falls)} lines over; biggest bump off the plane {max(f[2] for f in falls) * 100:.0f} cm  {'PASS' if worst[0] <= 3 else 'FAIL'}")
    print(f"DOOR STEPS over 0.45 m: {len(steps)} sides of {len(doors)} doors; head room under 1.75 m just outside or inside: {len(low)}")
    for g in ("alms", "old_hall", "ostler"):
        q = [s for s in steps if g in s[2][0]]; h = [s for s in low if g in s[1][0]]; have = [d for d in doors if g in d[0]]; print(f"   {g}: {len(have)} doors, " + ("; ".join([f"step {s[1]:.2f} m {s[3]} of {s[2][0]}" for s in q] + [f"head room {s[0]:.2f} m {s[2]} of {s[1][0]}" for s in h]) or ("fine" if have else "no door named so")))
    print("\nsteps")
    for s in sorted(steps, key=lambda s: -s[0]): print(f"   {s[1]:6.2f} m {s[3]:8s} {s[2][0]:34s} ({s[2][1]:.1f}, {s[2][2]:.1f}, {s[2][3]:.1f})")
    print("\nhead room")
    for s in sorted(low, key=lambda s: s[0]): print(f"   {s[0]:6.2f} m {s[2]:8s} {s[1][0]:34s} ({s[1][1]:.1f}, {s[1][2]:.1f}, {s[1][3]:.1f})")
    print("\nfloors")
    for r in sorted(lines, reverse=True): print(f"   {'bed  ' if r[0] else 'siege'} {r[1]:6.1f} m2  {r[2]:34s} ground {r[3]:.1f}, loft {r[4]:.1f}")
main()

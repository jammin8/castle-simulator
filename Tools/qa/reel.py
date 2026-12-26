import csv, math, os, sys
import numpy as np

folder = sys.argv[1] if len(sys.argv) > 1 else "Build/QA/23/reel"
name = sys.argv[2] if len(sys.argv) > 2 else "watch"
S = ["t", "clock", "cut", "on", "since", "x", "y", "z", "fx", "fy", "fz", "lens", "alive",
     "emberIn", "tideIn", "emberSeen", "tideSeen", "fights", "tall", "near", "back", "backs", "wall", "soil", "inside", "low", "shot"]
rows, light = [], {}
for line in csv.reader(open(f"{folder}/{name}.csv")):
    if line and line[0] == "L":
        light[int(line[1])] = [float(v) for v in line[2:]]
    elif len(line) == len(S):
        rows.append([float(v) for v in line])
d = np.array(sorted(rows))
c = {n: i for i, n in enumerate(S)}
col = lambda n, r=None: (d if r is None else r)[:, c[n]]
ticks = np.fromfile(f"{folder}/{name}.f64", dtype=np.float64).reshape(-1, 12) if os.path.exists(f"{folder}/{name}.f64") else None


def say(*a):
    print(*a, flush=True)


film = d[(col("on") == 1) & (col("cut") >= 0)]
views = []
for cut in dict.fromkeys(film[:, c["cut"]]):
    r = film[film[:, c["cut"]] == cut]
    views.append((int(cut), r))
length = [r[-1, 1] - r[0, 1] for _, r in views]
say(f"FILM {len(views)} views in {d[-1, 0] - d[0, 0]:.0f} s, battle {d[0, 1]:.0f} to {d[-1, 1]:.0f} s; length p5 {np.percentile(length, 5):.0f} p50 {np.median(length):.0f} p95 {np.percentile(length, 95):.0f} s, under 20 s {sum(v < 20 for v in length)}, over 60 s {sum(v > 60 for v in length)}; film off {np.mean(col('on') == 0) * 100:.1f}% of the time")


def where(v, r):
    return f"view {v} at battle {r[0, 1]:.0f} to {r[-1, 1]:.0f} s"


def pictures(r):
    return " ".join(f"{int(p):04d}" for p in r[:, c["shot"]] if p >= 0)


def report(title, test, least=1):
    found = []
    for v, r in views:
        hit = test(r)
        if hit.sum() >= least:
            found.append((hit.mean(), v, r, hit))
    say(f"\n{title}: {len(found)} of {len(views)} views")
    for share, v, r, hit in sorted(found, key=lambda f: -f[0])[:14]:
        a = r[hit][0]
        say(f"  {where(v, r)}: {share * 100:.0f}% of it, first at battle {a[1]:.0f} s, eye {a[5]:.0f} {a[6]:.0f} {a[7]:.0f}, pictures {pictures(r[hit])[:60]}")
    return found


report("EYE INSIDE a wall, house or the ground", lambda r: r[:, c["inside"]] > 0)
report("EYE under 0.8 m from the ground", lambda r: r[:, c["low"]] < 0.8)
report("WALL OR ROOF within 7 m over a third of the picture", lambda r: r[:, c["wall"]] > 0.33, 2)
report("GROUND within 7 m over 45% of the picture", lambda r: r[:, c["soil"]] > 0.45, 2)
report("ONE MAN over a third of the picture", lambda r: r[:, c["back"]] > 0.33)
report("MEN within 6 m over half the picture", lambda r: r[:, c["backs"]] > 0.5, 2)
nobody = lambda r: (r[:, c["emberSeen"]] + r[:, c["tideSeen"]]) < 1
found = []
for v, r in views:
    n = nobody(r)
    if n.mean() > 0.5:
        found.append((v, r, n))
say(f"\nNOBODY in sight for over half of the view: {len(found)} of {len(views)}; nobody at all from start to end: {sum(n.all() for _, _, n in found)}")
for v, r, n in found[:14]:
    say(f"  {where(v, r)}: {n.mean() * 100:.0f}%, pictures {pictures(r)[:60]}")
tiny = [(v, r) for v, r in views if not nobody(r).all() and np.max(r[:, c["tall"]]) < 0.012]
say(f"somebody in sight, but never taller than 1.2% of the picture height: {len(tiny)} views")
quiet = [(v, r) for v, r in views if np.max(r[:, c["fights"]]) == 0]
say(f"nobody fighting in sight from start to end: {len(quiet)} views, {sum(r[-1, 0] - r[0, 0] for _, r in quiet) / max(1, sum(length)) * 100:.0f}% of the time")
for v, r in quiet[:12]:
    say(f"  {where(v, r)}")

say("\nREPEATS within 180 s (eye within 15 m, direction within 20 degrees)")
again = 0
for i, (v, r) in enumerate(views):
    a = np.median(r[:, 5:11], axis=0)
    for w, q in reversed(views[:i]):
        if r[0, 0] - q[-1, 0] > 180:
            break
        b = np.median(q[:, 5:11], axis=0)
        gap = np.linalg.norm(a[:3] - b[:3])
        turn = math.degrees(math.acos(max(-1, min(1, float(np.dot(a[3:], b[3:]) / np.linalg.norm(a[3:]) / np.linalg.norm(b[3:]))))))
        if gap < 15 and turn < 20:
            again += 1
            say(f"  view {v} (battle {r[0, 1]:.0f} s) is like view {w} (battle {q[0, 1]:.0f} s): {gap:.0f} m and {turn:.0f} degrees apart, {r[0, 0] - q[-1, 0]:.0f} s between, pictures {pictures(q)[:9]} and {pictures(r)[:9]}")
            break
say(f"  {again} of {len(views)}")

wide = film[(film[:, c["low"]] > 18)]
if len(wide):
    both = (wide[:, c["emberSeen"]] > 20) & (wide[:, c["tideSeen"]] > 20)
    say(f"\nWIDE (eye over 18 m up): {len(wide) / len(film) * 100:.0f}% of the time; over 20 men of each side unhidden in the frame {both.mean() * 100:.0f}%; tallest man in the frame, share of its height, p50 {np.median(wide[:, c['tall']]) * 100:.1f}%")
    shots = [int(p) for p in wide[both][:, c["shot"]] if p >= 0]
    say("  pictures with both:", " ".join(f"{p:04d}" for p in shots[:40]))

lit = [(p, light[p]) for p in sorted(light)]
if lit:
    m = np.array([l[2] for _, l in lit])
    say(f"\nLIGHT of {len(lit)} pictures as shown on the screen, median of the picture: p5 {np.percentile(m, 5):.4f} p50 {np.median(m):.4f} p95 {np.percentile(m, 95):.4f}; nearly black (median under 0.002) {np.mean(m < 0.002) * 100:.0f}%")
    say("  darkest:", " ".join(f"{p:04d}" for p, l in sorted(lit, key=lambda x: x[1][2])[:20]))

if ticks is not None and len(ticks) > 10:
    t, p, f, cut, on = ticks[:, 0], ticks[:, 2:5], ticks[:, 5:8], ticks[:, 9], ticks[:, 10]
    dt = np.diff(t)
    step = np.linalg.norm(np.diff(p, axis=0), axis=1)
    turn = np.degrees(np.arccos(np.clip((f[1:] * f[:-1]).sum(1), -1, 1)))
    same = (np.diff(cut) == 0) & (on[1:] == 1) & (on[:-1] == 1) & (dt < 0.3)
    fast = step / np.maximum(dt, 0.004)
    spin = turn / np.maximum(dt, 0.004)
    bad = np.where(same & ((fast > 25) | (spin > 60)))[0]
    say(f"\nWITHIN VIEWS {len(ticks)} steps, {1 / np.median(dt):.0f} a second; camera speed p95 {np.percentile(fast[same], 95):.1f} worst {fast[same].max():.1f} m/s; turning p95 {np.percentile(spin[same], 95):.1f} worst {spin[same].max():.0f} deg/s; leaps (over 25 m/s or 60 deg/s) {len(bad)}")
    for i in bad[:12]:
        say(f"  battle {ticks[i + 1, 1]:.1f} s, view {int(cut[i + 1])}: {step[i]:.2f} m and {turn[i]:.1f} degrees in {dt[i] * 1000:.0f} ms")
    cuts = np.where((np.diff(cut) != 0) & (on[1:] == 1) & (on[:-1] == 1))[0]
    small = [(i, step[i], turn[i]) for i in cuts if step[i] < 12 and turn[i] < 25]
    say(f"CUTS {len(cuts)}, of them jump cuts (under 12 m and 25 degrees from the view before) {len(small)}")
    for i, a, b in small[:10]:
        say(f"  battle {ticks[i + 1, 1]:.1f} s: {a:.1f} m, {b:.0f} degrees")

say("\nVIEWS")
for v, r in views:
    e = np.median(r[:, 5:8], axis=0)
    say(f"  {v:3d} battle {r[0, 1]:5.0f} for {r[-1, 0] - r[0, 0]:4.0f} s, eye {e[0]:5.0f} {e[1]:4.0f} {e[2]:5.0f}, lens {np.median(r[:, c['lens']]):3.0f}, seen Ember {np.median(r[:, c['emberSeen']]):4.0f} Tide {np.median(r[:, c['tideSeen']]):4.0f}, fighting {np.max(r[:, c['fights']]):3.0f}, tallest {np.max(r[:, c['tall']]) * 100:5.1f}%, nearest {np.min(r[:, c['near']]):5.1f} m, wall {np.max(r[:, c['wall']]) * 100:3.0f}% man {np.max(r[:, c['back']]) * 100:3.0f}%, pictures {pictures(r)[:40]}")

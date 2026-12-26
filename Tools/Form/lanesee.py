import json, math, subprocess, collections, sys
D = sys.argv[1]; key = json.load(open(D + '/blind.key.json')); N = key['names']; eyes = [l for l in open(D + '/blind.in') if l[0] == 'E']; W = {w['id']: w for w in json.load(open(sys.argv[2]))['ways']}
P = [p[:2] for p in W['sunk-lane']['points']]; print('lane', P); rows = []
for a, b in zip(P, P[1:]):
    n = max(1, round(math.dist(a, b)))
    for k in range(n): rows.append((a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n))
rows += [tuple(P[-1]), (19.5, 16.0), (16, 13)]; marks = []
for i, (x, z) in enumerate(rows):
    for j, lift in enumerate((0.6, 1.0, 1.6)): marks.append(f"T {j} {i} {x:.2f} {z:.2f} {lift} 160 0 300 0 -999")
open(D + '/lane.in', 'w').write(''.join(eyes) + '\n'.join(marks) + '\n')
out = subprocess.run(['nice', './blind', D + '/world.vmsh', D + '/lane.in'], capture_output=True, text=True, timeout=90).stdout; got = collections.defaultdict(dict)
for l in out.splitlines():
    a, b, c, e = l.split('|'); q = a.split(); got[int(q[1])][int(q[0])] = ({N[int(v)] for v in b.split()} | {N[int(v)] for v in c.split()}, float(q[3]))
for i, (x, z) in enumerate(rows):
    if i < len(rows) - 3 and i % 3: continue
    print('(%.1f, %.1f) y %.2f' % (x, z, got[i][0][1]), ' | '.join('%.1f m: %d %s' % (h, len(got[i][j][0]), ', '.join(sorted(got[i][j][0]))[:150]) for j, h in enumerate((0.6, 1.0, 1.6))))

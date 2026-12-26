import json, sys, statistics as st

CLOCKS = [388.8, 486.0, 648.0, 777.6, 972.0, 1296.0]

def pct(v, p):
    if not v: return 0.0
    v = sorted(v)
    k = (len(v) - 1) * p
    a = int(k); b = min(a + 1, len(v) - 1)
    return v[a] + (v[b] - v[a]) * (k - a)

def union(spans):
    total = 0; end = None
    for a, b in sorted(spans):
        if end is None or a > end: total += b - a; end = b
        elif b > end: total += b - end; end = b
    return total

def kind(p):
    if p['k'] == 2: return 'compute'
    if p['k'] == 3: return 'copy'
    colour = 'c:' in p['t']; size = '%dx%d' % (p['w'], p['h'])
    ms = ' x%d' % p['s'] if p['s'] > 1 else ''
    if not colour: return 'shadow ' + size if p['w'] == p['h'] else 'depth ' + size + ms
    depth = 'z:' in p['t']
    return ('scene ' if depth else 'screen ') + size + ms

def share(passes):
    marks = []
    for i, p in enumerate(passes):
        x = p['x']
        if p['k'] == 1:
            if x[0] and x[1] and x[1] > x[0]: marks.append((x[0], x[1], i, 0))
            if x[2] and x[3] and x[3] > x[2]: marks.append((x[2], x[3], i, 1))
        elif x[0] and x[1] and x[1] > x[0]: marks.append((x[0], x[1], i, 1))
    times = sorted({t for m in marks for t in m[:2]})
    out = [[0.0, 0.0] for _ in passes]
    for a, b in zip(times, times[1:]):
        on = [m for m in marks if m[0] <= a and m[1] >= b]
        if not on: continue
        front = [m for m in on if m[3]] or on
        for m in front: out[m[2]][m[3]] += (b - a) / len(front)
    return out

def frames(step):
    out = []; cur = []
    for b in step['buffers']:
        cur.append(b)
        if b['p']: out.append(cur); cur = []
    return out[1:-1] if len(out) > 4 else out

def clock(step):
    s = step['power'].get('states')
    if not s: return None
    live = [(n, v) for n, v in s if n not in ('OFF', 'IDLE', 'DOWN')]
    total = sum(v for _, v in s) or 1; on = sum(v for _, v in live)
    if not on: return None
    mhz = sum(v * CLOCKS[min(i, len(CLOCKS) - 1)] for i, (_, v) in enumerate(live)) / on
    return on / total, mhz

def study(step):
    f = frames(step)
    r = {'name': step['name'], 'n': len(f), 'set': step['set'], 'hits': step.get('hits', 1)}
    if not f: return r
    secs = step['until'] - step['from']
    r['gpu'] = [union([(b['s'], b['e']) for b in g]) * 1e3 for g in f]
    ends = [g[-1]['b'] for g in f]
    r['gap'] = [(b - a) * 1e3 for a, b in zip(ends, ends[1:])]
    r['fps'] = len(r['gap']) / max(1e-6, ends[-1] - ends[0]) if len(ends) > 1 else 0
    shown = sorted(step['shown'])
    r['show'] = [(b - a) * 1e3 for a, b in zip(shown, shown[1:])]
    r['encode'] = [sum(b['b'] - b['a'] for b in g) * 1e3 for g in f]
    r['mainload'] = sum(m[1] for m in step['main']) / secs * 100
    r['main'] = [m[1] * 1e3 for m in step['main'] if len(m) < 3 or m[2]]
    r['wait'] = [t * 1e3 for _, t in step.get('waits', [])]
    c = clock(step)
    if c:
        r['busy'], r['mhz'] = c
        r['full'] = c[0] * 1e3 * c[1] / 1296 / r['fps'] if r['fps'] else 0
        if step.get('own') and r['fps']: r['rival'] = 100 * step['others'] / secs
    r['watts'] = step['power'].get('GPU Energy') or step['power'].get('GPU')
    r['memory'] = step['memory']; r['device'] = step['device']; r['clock'] = step['clock']
    r['draws'] = st.median(sum(p['d'] for b in g for p in b['passes']) for g in f)
    r['tris'] = st.median(sum(p['n'] for b in g for p in b['passes']) for g in f) / 1e6
    r['verts'] = st.median(sum(p['v'] for b in g for p in b['passes']) for g in f) / 1e6
    groups = {}
    for g in f:
        passes = [p for b in g for p in b['passes']]
        cost = share(passes); per = {}
        for p, (v, q) in zip(passes, cost):
            e = per.setdefault(kind(p), [0, 0, 0, 0, 0])
            e[0] += v / 1e6; e[1] += q / 1e6; e[2] += p['d'] + p['c']; e[3] += p['n'] / 1e6; e[4] += 1
        for k, e in per.items(): groups.setdefault(k, []).append(e)
    r['passes'] = {k: [sum(x[i] for x in v) / len(f) for i in range(5)] for k, v in groups.items()}
    r['compiles'] = step['compiles']; r['ticks'] = step.get('ticks', 0); r['where'] = step.get('where', '')
    return r

def line(r):
    if not r['n']: return '%-22s no pictures' % r['name']
    return '%-22s %6.2f %6.2f %6.2f %5.0f %5.0f %6.1f %6.2f %6.2f %6.1f %6.0f %6.2f %6.2f %5.1f %5.0f %6.2f %5.1f' % (r['name'][:22], st.median(r['gpu']), pct(r['gpu'], .95), r.get('full', 0), r.get('mhz', 0), r['fps'],
        max(r['gap'] or [0]), st.median(r['encode']), pct(r['main'], .95), r['mainload'], r['draws'], r['tris'], r['verts'], r['watts'] or 0, r['ticks'], st.median(r['wait'] or [0]), r.get('rival', -1))

HEAD = '%-22s %6s %6s %6s %5s %5s %6s %6s %6s %6s %6s %6s %6s %5s %5s %6s %5s' % ('view', 'gpu', 'p95', 'full', 'MHz', 'pics', 'stall', 'encode', 'main95', 'main%', 'draws', 'Mtri', 'Mvert', 'W', 'ticks', 'wait', 'rival')

def compare(rows):
    base = [i for i, r in enumerate(rows) if r['name'].startswith('base') and r['n']]
    tests = [i for i, r in enumerate(rows) if r['set'] and r['n'] and not r['name'].startswith('base')]
    if not base or not tests: return
    print('\nswitched one at a time, view: %s' % rows[tests[0]].get('where', ''))
    print('%-30s %7s %7s %7s %7s %7s %7s %7s' % ('change', 'gpu', 'saves', 'full', 'saves', 'encode', 'draws', 'Mtri'))
    for i in tests:
        a = max([b for b in base if b < i], default=None); z = min([b for b in base if b > i], default=None)
        if not rows[i]['hits']: print('%-30s nothing of that name in this build' % rows[i]['name'][:30]); continue
        near = [rows[b] for b in (a, z) if b is not None]
        known = [b.get('full', 0) for b in near]
        bad = 'thrown out: base moved %.0f%%' % (100 * (max(known) / max(1e-6, min(known)) - 1)) if max(known) > 1.1 * min(known) else 'thrown out: rival %.0f%%' % rows[i]['rival'] if abs(rows[i].get('rival', 0)) > 3 else ''
        g = sum(st.median(b['gpu']) for b in near) / len(near); f = sum(b.get('full', 0) for b in near) / len(near)
        e = sum(st.median(b['encode']) for b in near) / len(near); d = sum(b['draws'] for b in near) / len(near); t = sum(b['tris'] for b in near) / len(near); r = rows[i]
        print('%-30s %7.2f %7.2f %7.2f %7.2f %7.2f %7.0f %7.2f  %s' % (r['name'][:30], st.median(r['gpu']), g - st.median(r['gpu']), r.get('full', 0), f - r.get('full', 0), e - st.median(r['encode']), d - r['draws'], t - r['tris'], bad))
    g = [st.median(rows[b]['gpu']) for b in base]; f = [rows[b].get('full', 0) for b in base]
    print('base spread: gpu %.2f to %.2f, full %.2f to %.2f' % (min(g), max(g), min(f), max(f)))

if __name__ == '__main__':
    steps = [json.loads(s) for path in sys.argv[1:] if not path.startswith('-') for s in open(path) if s.endswith('\n')]
    rows = [study(s) for s in steps]
    print(HEAD)
    for r in rows: print(line(r))
    compare(rows)
    if '-p' in sys.argv:
        for r in rows:
            if not r['n']: continue
            print('\n' + r['name'], r['set'] or '')
            for k, e in sorted(r['passes'].items(), key=lambda x: -(x[1][0] + x[1][1])):
                print('  %-26s vertex %6.2f  pixel %6.2f  passes %4.1f  draws %5.0f  Mtri %6.2f' % (k, e[0], e[1], e[4], e[2], e[3]))

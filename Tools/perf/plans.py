import json, os, re, sys, math
out = sys.argv[1]
text = open('Sources/main.swift').read()
block = text[text.index('static let views'):]
block = block[:block.index('\n  ]')]
num = lambda s: math.pi if s.strip() == '.pi' else float(s)
views = [(m[0], [num(x) for x in m[1:]]) for m in re.findall(
    r'\("(\w+)", CameraPose\(x: ([-\d.]+), z: ([-\d.]+), rise: ([-\d.]+), angle: ([-\d.pi]+), pitch: ([-\d.]+), distance: ([-\d.]+)\)\)', block)]
if not views: sys.exit('no views found in Sources/main.swift')

warm = {'name': 'warm', 'pose': views[0][1], 'settle': 1.5, 'seconds': 0.5}
look = [{'name': n, 'pose': p, 'settle': 0.4, 'seconds': 0.8} for n, p in views]
also = os.environ.get('ALSO')
if also: look = [x for k in look for x in (k, {**k, 'name': k['name'] + ' without', 'settle': 0.3, 'set': ['hide:' + also]})]
tests = [
    ('torch shadows off', ['light:spot:flat']),
    ('torch lights off', ['light:spot:hide']),
    ('crags hidden', ['hide:Fractured crags']),
    ('panels hidden', ['hud']),
    ('torch samples 4', ['light:spot:samples:4']),
    ('point lights off', ['light:omni:hide']),
    ('moon and sky only', ['light:omni:hide', 'light:spot:hide']),
    ('moon samples 8', ['light:directional:samples:8']),
    ('moon cascades 2', ['light:directional:cascades:2']),
    ('all shadows off', ['light:all:flat']),
    ('troops cast nothing', ['nocast:formation']),
    ('troops hidden', ['hide:formation']),
    ('valley ground hidden', ['hide:Alpine passes']),
    ('fir boughs hidden', ['hide:Fir boughs']),
    ('meadow grass hidden', ['hide:Meadow grass']),
    ('castle hidden', ['hide:Vesper Reach']),
    ('camp hidden', ['hide:Encampment']),
    ('storm hidden', ['hide:storm']),
    ('cloud compute off', ['compute:0']),
    ('msaa 4x', ['msaa:4']),
]
def trial(pose):
    out = []
    for i, (n, c) in enumerate(tests):
        out.append({'name': 'base %d' % i, 'pose': pose, 'settle': 0.25, 'seconds': 0.6})
        out.append({'name': n, 'pose': pose, 'settle': 0.4, 'seconds': 0.6, 'set': c})
    return out + [{'name': 'base end', 'pose': pose, 'settle': 0.25, 'seconds': 0.6}]
json.dump([warm] + look, open(out + '/views.plan', 'w'))
by = dict(views)
first = os.environ.get('VIEW', 'overview')
json.dump([warm] + trial(by[first]), open(out + '/tests.plan', 'w'))
torch = [{'name': v + ' ' + n, 'pose': by[v], 'settle': 0.6, 'seconds': 0.5, 'set': ['hud', 'hide:storm'] + c, 'shot': True} for v in ('overview', 'gate') for n, c in
         (('base', []), ('again', []), ('tiles', ['near:32:28:1']), ('cut only', ['near:32:28:0']), ('no shadow', ['light:spot:flat']))]
json.dump([warm] + torch, open(out + '/torch.plan', 'w'))
plain = ['hud', 'hide:storm', 'haze:0']
lamps = [{'name': 'all lit', 'pose': by['gate'], 'settle': 0.5, 'seconds': 0.1, 'set': plain + ['census'], 'shot': True}]
for k in [int(x) for x in os.environ.get('LAMPS', '').split()]:
    for n in ('hide', 'only'):
        lamps.append({'name': '%s %d' % (n, k), 'pose': by['gate'], 'settle': 0.4, 'seconds': 0.1, 'set': plain + ['lamp:%d:%s' % (k, n)], 'shot': True})
json.dump([warm] + lamps, open(out + '/lamps.plan', 'w'))
heavy = [by[k] for k in ('overview', 'field', 'gate', 'mountain') if k in by]
json.dump([{'name': 'battle minute', 'play': True, 'speed': 1, 'settle': 1.5, 'seconds': float(os.environ.get('BATTLE', 60)), 'pose': heavy[0], 'path': heavy}], open(out + '/battle.plan', 'w'))
parts = [('all', []), ('moon', ['light:spot:hide', 'light:omni:hide', 'light:directional:gain:8', 'sky:0', 'haze:0']),
         ('sky', ['light:all:hide', 'sky:8', 'haze:0']), ('fires', ['light:directional:hide', 'sky:0', 'haze:0']), ('haze', ['light:all:hide', 'sky:0'])]
json.dump([warm] + [{'name': v + '-' + n, 'pose': by[v], 'settle': 0.4, 'seconds': 0.1, 'set': c + ['hud'], 'shot': True}
                    for v in ('overview', 'east', 'gate', 'wards', 'walk') if v in by for n, c in parts], open(out + '/parts.plan', 'w'))
json.dump([warm, {'name': 'ticks playing', 'play': True, 'pose': by['overview'], 'settle': 1, 'seconds': 8}], open(out + '/ticks.plan', 'w'))
kinds = [('each', '3000:each:1'), ('each, levels', '3000:eachlod:1'), ('merged', '3000:merged:1'), ('merged, levels', '3000:mergedlod:1'),
         ('merged, no shadow', '3000:mergedlod:0'), ('merged, own caster', '3000:mergedlod:2'), ('8000 merged', '8000:mergedlod:2')]
rows = []
for v in ('wards', 'walk', 'overview'):
    if v not in by: continue
    for i, (n, c) in enumerate(kinds):
        if i % 2 == 0: rows.append({'name': 'base %s %d' % (v, i // 2), 'pose': by[v], 'settle': 0.3, 'seconds': 0.8})
        rows.append({'name': v + ' ' + n, 'pose': by[v], 'settle': 0.5, 'seconds': 0.8, 'set': ['copies:' + c]})
    rows.append({'name': 'base %s end' % v, 'pose': by[v], 'settle': 0.3, 'seconds': 0.8})
json.dump([warm] + rows, open(out + '/copies.plan', 'w'))

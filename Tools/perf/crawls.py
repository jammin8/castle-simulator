import json, math, re, sys
kind, out = sys.argv[1], sys.argv[2]
text = open('Sources/main.swift').read()
block = text[text.index('static let views'):]; block = block[:block.index('\n  ]')]
num = lambda s: math.pi if s.strip() == '.pi' else float(s)
views = {m[0]: [num(x) for x in m[1:]] for m in re.findall(r'\("(\w+)", CameraPose\(x: ([-\d.]+), z: ([-\d.]+), rise: ([-\d.]+), angle: ([-\d.pi]+), pitch: ([-\d.]+), distance: ([-\d.]+)\)\)', block)}
calm = ['msaa:4', 'hud', 'hide:storm']
def closer(pose, far, near, share=0.001):
    if not far > near > 0: sys.exit('from far to near, both over 0')
    count = int(math.log(far / near) / share) + 1
    return [list(pose[:5]) + [far * (1 - share) ** i] for i in range(count)]
def lens(pose, a=48.0, b=25.0, share=0.001):
    steps = []; t = math.tan(math.radians(a / 2)); end = math.tan(math.radians(b / 2))
    while t > end: steps.append(list(pose) + [math.degrees(2 * math.atan(t))]); t *= 1 - share
    return steps
plan = [{'name': 'warm', 'pose': views['overview'], 'settle': 2, 'seconds': 0.4, 'set': ['msaa:4']}]
def add(name, path, more=[]): plan.append({'name': name, 'pose': path[0][:6], 'settle': 0.6, 'crawl': path, 'shot': True, 'set': calm + more})
if kind == 'planted':
    p = closer(views['overview'], 190, 170)
    for k in ('none', 'swap', 'vanish', 'tone'): add('pop ' + k, p, [] if k == 'none' else ['plant:' + k])
else:
    name, part = kind.split(':') if ':' in kind else (kind, 'lens')
    pose = views[name]
    if part == 'lens': add('pop %s lens' % name, lens(pose))
    else:
        a, b = [float(x) for x in part.split('-')]
        add('pop %s %s' % (name, part), closer(pose, a, b))
json.dump(plan, open(out, 'w'))
print(sum(len(p.get('crawl', [])) for p in plan), 'pictures')

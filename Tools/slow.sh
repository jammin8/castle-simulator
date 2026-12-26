#!/bin/zsh
cd "${0:A:h:h}"
files=("$@"); [ $# = 0 ] && files=(Sources/*.swift)
python3 - $files <<'P'
import re, sys, os
rules = [
    ("waits for a whole picture", r"\.presentation\b|\.projectPoint\(|\.unprojectPoint\(|\.hitTest\(|SCNTransaction\.(begin|commit|flush)\(\)"),
    ("compiles a shader", r"makeLibrary\(source:|makeRenderPipelineState\(|makeComputePipelineState\("),
    ("waits for the graphics card", r"waitUntilCompleted\(\)|waitUntilScheduled\(\)"),
    ("keeps a second copy of a mesh", r"SCNGeometrySource\(data:|SCNGeometryElement\(data:|SCNGeometrySource\((vertices|normals|textureCoordinates):|SCNGeometryElement\(indices:"),
]
skip = {"Meter", "Presenter", "MeshStore", "Pace", "main"}
total = {}
for path in sys.argv[1:]:
    name = os.path.basename(path)[:-6]
    if name in skip: continue
    where = "?"
    for n, line in enumerate(open(path, errors="replace"), 1):
        f = re.search(r"\bfunc (\w+)|\b(init)\??\(|\bvar (\w+)[^=]*\{\s*$", line)
        if f and not line.lstrip().startswith("//"): where = next(x for x in f.groups() if x)
        for what, pattern in rules:
            if re.search(pattern, line):
                total.setdefault(what, []).append(f"{path}:{n} in {where}")
bare = "mesh without texture coordinates (never drawn, and shaders rebuilt in every picture, if its shader text reads them or its material has a picture set with setValue)"
for path in sys.argv[1:]:
    name = os.path.basename(path)[:-6]
    if name in skip: continue
    text = open(path, errors="replace").read()
    for m in re.finditer(r"SCNGeometry\(\s*sources:\s*([\w.]*)", text):
        start = max([0] + [f.start() for f in re.finditer(r"\bfunc \w+|\binit\??\(", text[:m.start()])])
        body = text[start:m.start() + 700]
        if re.search(r"\.texcoord\b|textureCoordinates", body): continue
        given = m.group(1).split(".")[-1]
        if given:
            spots = [k.start() for k in re.finditer(r"\b" + given + r"\b", text)]
            if any(re.search(r"\.texcoord\b|textureCoordinates", text[k:k + 900]) for k in spots): continue
        total.setdefault(bare, []).append(f"{path}:{text.count(chr(10), 0, m.start()) + 1}")
rules.append((bare, ""))
for what, _ in rules:
    hits = total.get(what, [])
    print(f"{what}: {len(hits)}")
    for h in hits: print("  " + h)
P

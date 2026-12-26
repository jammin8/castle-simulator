import base64
import lzma
import struct
import sys

W, H = 512, 576
raw = open(sys.argv[1], "rb").read()
n = W * H
top = struct.unpack("<%dH" % n, raw[: 2 * n])
planes = [[(v * 64 + 100) // 200 for v in top]]
for k in range(3):
    planes.append([v >> 3 for v in raw[2 * n + k * n : 3 * n + k * n]])
low, high = bytearray(), bytearray()
for p, plane in enumerate(planes):
    for j in range(H):
        for i in range(W):
            a = plane[j * W + i - 1] if i else 0
            b = plane[j * W - W + i] if j else 0
            c = plane[j * W - W + i - 1] if i and j else 0
            d = (plane[j * W + i] - a - b + c) & 0xFFFF
            low.append(d & 255)
            if p == 0:
                high.append(d >> 8)
packed = lzma.compress(bytes(low + high), format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32, preset=6)
text = base64.b64encode(packed).decode()
with open(sys.argv[2], "w") as out:
    out.write('let valleyRecord = "' + text + '"\n')
    far = open(sys.argv[3], "rb").read()
    out.write('let distanceRecord = "' + base64.b64encode(lzma.compress(far[0::2] + far[1::2], format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32, preset=6)).decode() + '"\n')
with open(sys.argv[5], "w") as out:
    out.write("import Foundation\n\nenum Routes {\n    static let bends: [(from: Int, to: Int, points: [Site.Spot])] = [\n")
    for line in open(sys.argv[4]):
        v = line.split()
        points = ", ".join("Site.Spot(%s, %s)" % (x, z) for x, z in zip(v[2::2], v[3::2]))
        out.write("        (%s, %s, [%s]),\n" % (v[0], v[1], points))
    out.write("""    ]
}

func groundRoute(from: Int, to: Int) -> [Site.Spot] {
    let a = Site.zones[from].at, b = Site.zones[to].at
    let inner = Site.zones[from].inside != Site.zones[to].inside
    func whole(_ points: [Site.Spot], _ start: Int, _ end: Int) -> [Site.Spot] {
        var line = points
        if line.isEmpty { return line }
        line[0] = Site.zones[start].at
        if inner, let path = Site.paths.first(where: { $0.from == start && $0.to == end }), let gate = path.gate {
            line.append(Site.gates[gate].at)
            line.append(Site.zones[end].at)
        } else {
            line[line.count - 1] = Site.zones[end].at
        }
        return line
    }
    if let bend = Routes.bends.first(where: { $0.from == from && $0.to == to }) { return whole(bend.points, from, to) }
    if let bend = Routes.bends.first(where: { $0.from == to && $0.to == from }) { return whole(bend.points, to, from).reversed() }
    let paths = Site.paths.filter { ($0.from == from && $0.to == to) || ($0.from == to && $0.to == from) }
    if let gate = paths.first?.gate { return [a, Site.gates[gate].at, b] }
    return [a, b]
}
""")
print("packed", len(packed), "text", len(text))

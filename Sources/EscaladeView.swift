import AppKit
import Metal
import SceneKit
import simd

private typealias Vec = SIMD3<Float>
private typealias Mat = simd_float4x4

private let hidden = Mat(diagonal: SIMD4(0.0001, 0.0001, 0.0001, 1))
private let gravity: Float = 9.8
private let rungGap: Float = 0.3
private let reachUp: Float = 8.75
private let deckUp: Float = 9.0
private let sillUp: Float = 1.3
private let bridgeLong: Float = 4.9

private func move(_ p: Vec) -> Mat {
    var m = matrix_identity_float4x4
    m.columns.3 = SIMD4(p, 1)
    return m
}

private func turn(_ a: Float, _ axis: Vec) -> Mat { Mat(simd_quatf(angle: a, axis: axis)) }
private func pitch(_ a: Float) -> Mat { turn(a, Vec(1, 0, 0)) }
private func size(_ s: Float) -> Mat { Mat(diagonal: SIMD4(s, s, s, 1)) }
private func tall(_ s: Float) -> Mat { Mat(diagonal: SIMD4(1, s, 1, 1)) }
private func at(_ m: Mat, _ p: Vec) -> Vec {
    let q = m * SIMD4(p, 1)
    return Vec(q.x, q.y, q.z)
}
private func along(_ m: Mat, _ p: Vec) -> Vec {
    let q = m * SIMD4(p, 0)
    return Vec(q.x, q.y, q.z)
}
private func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
private func mix(_ a: Vec, _ b: Vec, _ t: Float) -> Vec { a + (b - a) * t }
private func unit(_ v: Vec) -> Vec {
    let l = simd_length(v)
    return l > 1e-6 ? v / l : Vec(0, 1, 0)
}
private func hang(_ a: Vec, _ b: Vec, _ facing: Vec) -> Mat {
    let y = unit(a - b)
    var z = facing - y * simd_dot(facing, y)
    if simd_length(z) < 0.02 { z = Vec(y.y, -y.x, 0.01) }
    z = unit(z)
    let x = simd_cross(y, z)
    return Mat(SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(a, 1))
}
private func rope(_ a: Vec, _ b: Vec) -> Mat {
    let d = b - a
    return move(a) * Mat(simd_quatf(from: Vec(0, 1, 0), to: unit(d + Vec(0.0001, 0, 0)))) * tall(max(0.01, simd_length(d)))
}

private struct Dice {
    var state: UInt64 = 0x51ED27
    mutating func unit() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float((state >> 40) & 0xFFFFFF) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    mutating func ball(_ r: Float) -> Vec { Vec(span(-r, r), span(-r, r), span(-r, r)) }
}

private enum Bone {
    static let ladders = 5
    static let fixed = 0
    static let cauldrons = 1
    static let ladder = 2
    static let poles = 12
    static let sill = 15
    static let shear = 16
    static let trestle = 17
    static let drum = 18
    static let haul = 19
    static let hooks = 26
    static let pulleys = [26, 27, 17, 18]
    static let chassis = 28
    static let frames = 29
    static let panels = 33
    static let ramp = 44
    static let axles = 45
    static let ropes = 48
    static let winder = 50
    static let hides = 51
    static let people = 55
    static let joints = 10
    static let haulEnd = 55
    static let crowd = 14
    static let trolls = 2
    static let total = people + (crowd + trolls) * joints
}

private enum Skin: Float { case wood = 0, iron = 1, rope = 2, hide = 3, cloth = 4, log = 5, flesh = 6 }

private struct Build {
    var hip: Float
    var wide: Float
    var chest: Float
    var span: Float
    var upper: Float
    var fore: Float
    var thigh: Float
    var shin: Float
    var neck: Float
    var ankle: Float
    static let man = Build(hip: 0.93, wide: 0.11, chest: 1.43, span: 0.215, upper: 0.30, fore: 0.33, thigh: 0.45, shin: 0.42, neck: 1.50, ankle: 0.09)
    static let troll = Build(hip: 1.62, wide: 0.36, chest: 2.75, span: 0.72, upper: 0.92, fore: 1.02, thigh: 0.80, shin: 0.74, neck: 2.92, ankle: 0.17)
}

private final class Mesh {
    var points: [Vec] = []
    var normals: [Vec] = []
    var colors: [Vec] = []
    var coords: [SIMD2<Float>] = []
    var kinds: [SIMD2<Float>] = []
    var bones: [UInt16] = []
    var indices: [UInt32] = []
    var bone = 0
    var fast = false
    let coarse: Bool
    var dice = Dice()

    init(coarse: Bool) { self.coarse = coarse }

    static let oak = Vec(0.98, 0.94, 0.90)
    static let pale = Vec(1.42, 1.30, 1.16)
    static let iron = Vec(0.088, 0.083, 0.078)
    static let rope = Vec(0.20, 0.158, 0.105)
    static let hide = Vec(0.105, 0.074, 0.054)
    static let cloth = Vec(0.092, 0.046, 0.037)
    static let raw = Vec(1.0, 0.96, 0.92)

    func quad(_ p: [Vec], _ n: [Vec], _ uv: [SIMD2<Float>], _ c: Vec, _ s: Skin, _ seed: Float) {
        let first = UInt32(points.count)
        for i in 0..<p.count {
            points.append(p[i])
            normals.append(n[i])
            coords.append(uv[i])
            colors.append(c)
            kinds.append(SIMD2(s.rawValue + (fast ? 0.25 : 0), seed))
            bones.append(UInt16(bone))
        }
        for i in 1..<UInt32(p.count - 1) { indices += [first, first + i, first + i + 1] }
    }

    func beam(_ a: Vec, _ b: Vec, _ w: Float, _ d: Float, _ c: Vec, _ s: Skin = .wood, facing: Vec = Vec(0, 0, 1)) {
        let y = simd_normalize(b - a)
        var z = facing - y * simd_dot(facing, y)
        if simd_length(z) < 0.05 { z = Vec(1, 0, 0) - y * y.x }
        z = simd_normalize(z)
        let x = simd_cross(y, z)
        let k = min(w, d) * 0.16
        let hw = w * 0.5, hd = d * 0.5
        let ring: [SIMD2<Float>] = [SIMD2(hw, -hd + k), SIMD2(hw, hd - k), SIMD2(hw - k, hd), SIMD2(-hw + k, hd),
                                    SIMD2(-hw, hd - k), SIMD2(-hw, -hd + k), SIMD2(-hw + k, -hd), SIMD2(hw - k, -hd)]
        let tone = c * dice.span(0.78, 1.22), seed = dice.unit(), length = simd_distance(a, b)
        var around: Float = 0
        for i in 0..<8 {
            let p = ring[i], q = ring[(i + 1) % 8]
            let e = simd_distance(p, q)
            let n = simd_normalize(x * (q.y - p.y) - z * (q.x - p.x))
            let u = x * p.x + z * p.y, v = x * q.x + z * q.y
            quad([a + u, a + v, b + v, b + u].reversed(), [n, n, n, n],
                 [SIMD2(around, 0), SIMD2(around + e, 0), SIMD2(around + e, length), SIMD2(around, length)].reversed(), tone, s, seed)
            around += e
        }
        for (o, n) in [(a, -y), (b, y)] {
            let face = ring.map { o + x * $0.x + z * $0.y }
            quad(n == y ? face.reversed() : face, Array(repeating: n, count: 8), ring.map { $0 * 1.0 }, tone * 0.8, s, seed)
        }
    }

    func tube(_ a: Vec, _ b: Vec, _ r0: Float, _ r1: Float, _ c: Vec, _ s: Skin = .wood, _ round: Int = 7, caps: Bool = true) {
        let sides = coarse ? max(3, round / 2) : round
        let y = simd_normalize(b - a)
        let x = simd_normalize(simd_cross(y, abs(y.y) > 0.9 ? Vec(0, 0, 1) : Vec(0, 1, 0)))
        let z = simd_cross(x, y)
        let tone = c * dice.span(0.82, 1.18), seed = dice.unit(), length = simd_distance(a, b)
        func out(_ i: Int) -> Vec {
            let t = Float(i) / Float(sides) * 2 * .pi
            return x * cos(t) + z * sin(t)
        }
        for i in 0..<sides {
            let p = out(i), q = out(i + 1)
            let u = Float(i) / Float(sides) * 6.28 * max(r0, r1), v = Float(i + 1) / Float(sides) * 6.28 * max(r0, r1)
            quad([a + p * r0, b + p * r1, b + q * r1, a + q * r0], [p, p, q, q], [SIMD2(u, 0), SIMD2(u, length), SIMD2(v, length), SIMD2(v, 0)], tone, s, seed)
        }
        if caps {
            for (o, r, n) in [(a, r0, -y), (b, r1, y)] where r > 0.012 {
                let face = (0..<sides).map { o + out($0) * r }
                quad(n == y ? face.reversed() : face, Array(repeating: n, count: sides), (0..<sides).map { SIMD2(cos(Float($0) / Float(sides) * 6.2832), sin(Float($0) / Float(sides) * 6.2832)) * r }, tone * 0.85, s, seed)
            }
        }
    }

    func lash(_ p: Vec, _ axis: Vec, _ r: Float) {
        guard !coarse else { return }
        for i in -1...1 { tube(p + axis * (Float(i) * 0.035 - 0.017), p + axis * (Float(i) * 0.035 + 0.017), r, r * 0.97, Mesh.rope, .rope, 7, caps: true) }
    }

    func log(_ a: Vec, _ b: Vec, _ r0: Float, _ r1: Float, _ c: Vec = Mesh.raw, sharp: Bool = false) {
        let n = coarse ? 2 : max(3, min(9, Int(simd_distance(a, b) / 0.9))), sides = coarse ? 5 : 9
        let y = unit(b - a), x = unit(simd_cross(y, abs(y.y) > 0.9 ? Vec(0, 0, 1) : Vec(0, 1, 0))), z = simd_cross(x, y)
        let seed = dice.unit(), tone = c * dice.span(0.8, 1.2), bow = dice.span(-0.012, 0.012) * simd_distance(a, b), lean = dice.span(0, 6.28)
        let length = simd_distance(a, b)
        var rings: [[Vec]] = [], out: [[Vec]] = []
        var lumps = (0..<sides).map { _ in dice.span(0.93, 1.07) }
        for k in 0...n {
            let t = Float(k) / Float(n)
            let middle = a + (b - a) * t + (x * cos(lean) + z * sin(lean)) * bow * sin(t * .pi)
            var r = r0 + (r1 - r0) * t
            if sharp && k == n { r *= 0.12 } else if k > 0 && k < n { r *= dice.span(0.95, 1.06) }
            for i in lumps.indices { lumps[i] = min(1.1, max(0.9, lumps[i] + dice.span(-0.03, 0.03))) }
            rings.append((0..<sides).map { i in
                let w = Float(i) / Float(sides) * 2 * .pi
                return middle + (x * cos(w) + z * sin(w)) * r * lumps[i]
            })
            out.append((0..<sides).map { i in
                let w = Float(i) / Float(sides) * 2 * .pi
                return x * cos(w) + z * sin(w)
            })
        }
        for k in 0..<n {
            for i in 0..<sides {
                let j = (i + 1) % sides, u = Float(i) / Float(sides) * 6.28 * r0, v = Float(i + 1) / Float(sides) * 6.28 * r0
                let p = length * Float(k) / Float(n), q = length * Float(k + 1) / Float(n)
                quad([rings[k][i], rings[k + 1][i], rings[k + 1][j], rings[k][j]], [out[k][i], out[k + 1][i], out[k + 1][j], out[k][j]],
                     [SIMD2(u, p), SIMD2(u, q), SIMD2(v, q), SIMD2(v, p)], tone, .log, seed)
            }
        }
        for (ring, o, n) in [(rings[0], a, -y), (rings[n], b, y)] {
            quad(ring, Array(repeating: n, count: sides), ring.map { SIMD2(simd_dot($0 - o, x), simd_dot($0 - o, z)) }, Mesh.pale * 1.1, .wood, seed)
        }
    }

    func loft(_ rings: [(at: Vec, x: Float, z: Float)], _ c: Vec, _ s: Skin, _ round: Int = 10, seed fixed: Float? = nil) {
        let sides = coarse ? max(4, round / 2) : round, seed = fixed ?? dice.unit()
        func point(_ k: Int, _ i: Int) -> Vec {
            let w = Float(i) / Float(sides) * 2 * .pi, r = rings[k]
            return r.at + Vec(cos(w) * r.x, 0, sin(w) * r.z)
        }
        func normal(_ k: Int, _ i: Int) -> Vec {
            let up = point(min(rings.count - 1, k + 1), i) - point(max(0, k - 1), i)
            let round = point(k, (i + 1) % sides) - point(k, (i + sides - 1) % sides)
            let n = simd_cross(up, round), o = point(k, i) - rings[k].at
            if simd_length(n) < 1e-6 { return Vec(0, k == 0 ? -1 : 1, 0) }
            return unit(simd_dot(n, o) < 0 ? -n : n)
        }
        var run: Float = 0
        for k in 0..<(rings.count - 1) {
            let step = simd_distance(rings[k].at, rings[k + 1].at)
            for i in 0..<sides {
                let u = Float(i) / Float(sides) * 6.28 * rings[k].x, v = Float(i + 1) / Float(sides) * 6.28 * rings[k].x
                let j = (i + 1) % sides
                quad([point(k, i), point(k + 1, i), point(k + 1, j), point(k, j)], [normal(k, i), normal(k + 1, i), normal(k + 1, j), normal(k, j)],
                     [SIMD2(u, run), SIMD2(u, run + step), SIMD2(v, run + step), SIMD2(v, run)], c, s, seed)
            }
            run += step
        }
        for k in [0, rings.count - 1] where rings[k].x > 0.02 {
            let n = unit(rings[k].at - rings[k == 0 ? 1 : k - 1].at)
            quad((0..<sides).map { point(k, $0) }, Array(repeating: n, count: sides), (0..<sides).map { let p = point(k, $0) - rings[k].at; return SIMD2(p.x, p.z) }, c * 0.8, s, seed)
        }
    }

    func disc(_ c: Vec, _ r: Float, _ thick: Float) {
        let sides = coarse ? 10 : 22
        for part in 0..<3 {
            let low = [-1, -0.36, 0.34][part] as Float, high = [-0.36, 0.34, 1][part] as Float
            var rim: [SIMD2<Float>] = []
            for i in 0...sides / 2 {
                let y = low + (high - low) * Float(i) / Float(sides / 2)
                rim.append(SIMD2(sqrt(max(0, 1 - y * y)), y) * r)
            }
            let shape = rim + rim.reversed().map { SIMD2(-$0.x, $0.y) }
            let tone = Mesh.oak * dice.span(0.85, 1.25), seed = dice.unit()
            for s: Float in [-1, 1] {
                let face = shape.map { c + Vec(s * thick * 0.5, $0.y * 0.992, $0.x) }
                quad(face, Array(repeating: Vec(s, 0, 0), count: face.count), shape.map { SIMD2($0.y, $0.x) }, tone, .wood, seed)
            }
        }
        for i in 0..<sides {
            func rim(_ j: Int, _ q: Float) -> Vec { c + Vec(0, cos(Float(j) / Float(sides) * 6.2832) * q, sin(Float(j) / Float(sides) * 6.2832) * q) }
            beam(rim(i, r), rim(i + 1, r), thick * 1.04, 0.05, Mesh.iron, .iron, facing: rim(i, 1) - c)
        }
        for s: Float in [-1, 1] {
            for z: Float in [-0.45, 0.45] { beam(c + Vec(s * thick * 0.55, -r * 0.8, z * r), c + Vec(s * thick * 0.55, r * 0.8, z * r), 0.05, 0.12, Mesh.iron, .iron, facing: Vec(0, 0, 1)) }
            tube(c + Vec(s * thick * 0.4, 0, 0), c + Vec(s * (thick * 0.5 + 0.2), 0, 0), 0.2, 0.15, Mesh.iron, .iron, 10)
        }
    }

    func sheet(_ top: Vec, _ half: Float, _ length: Float, _ out: Vec, _ c: Vec) {
        let columns = coarse ? 4 : 9, rows = coarse ? 3 : 8
        let phase = dice.span(0, 6), seed = dice.unit(), side = unit(simd_cross(Vec(0, 1, 0), out))
        func point(_ i: Int, _ j: Int) -> Vec {
            let u = Float(i) / Float(columns) * 2 - 1, v = Float(j) / Float(rows)
            let ragged = j == rows ? 0.2 * sin(Float(i) * 2.7 + phase) + 0.08 * sin(Float(i) * 5.9) : 0
            let bulge = 0.04 + 0.07 * sin(u * 6 + phase + v * 2.4) * (0.35 + v) + 0.03 * sin(u * 15 + phase)
            return top + side * (u * half * (1 - 0.07 * v + 0.04 * sin(v * 7 + phase + u))) + Vec(0, -v * length + ragged - 0.09 * (1 - v) * abs(cos(u * 7.8)), 0) + out * bulge
        }
        func normal(_ i: Int, _ j: Int) -> Vec {
            let dx = point(min(columns, i + 1), j) - point(max(0, i - 1), j), dy = point(i, max(0, j - 1)) - point(i, min(rows, j + 1))
            let n = unit(simd_cross(dx, dy))
            return simd_dot(n, out) < 0 ? -n : n
        }
        for j in 0..<rows {
            for i in 0..<columns {
                let q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
                quad(q.map { point($0.0, $0.1) }, q.map { normal($0.0, $0.1) }, q.map { SIMD2(Float($0.0) / Float(columns) * half * 2, Float($0.1) / Float(rows) * length) }, c, .hide, seed)
            }
        }
        for i in 0..<5 { lash(top + side * ((Float(i) / 2 - 1) * half * 0.94) + Vec(0, 0.02, 0), side, 0.07) }
    }

    func settle() {
        for i in stride(from: 0, to: indices.count, by: 3) {
            let a = Int(indices[i]), b = Int(indices[i + 1]), c = Int(indices[i + 2])
            if simd_dot(simd_cross(points[b] - points[a], points[c] - points[a]), normals[a] + normals[b] + normals[c]) < 0 { indices.swapAt(i + 1, i + 2) }
        }
        for i in points.indices {
            let b = Int(bones[i]), p = points[i], n = normals[i]
            var shade: Float = 1
            if (Bone.frames..<Bone.ramp).contains(b) {
                let half = Tower.half(p.y)
                let inside = smooth(0.05, 0.9, min(half.x - abs(p.x), half.y - abs(p.z)))
                let inward = n.x * p.x < -0.01 && abs(p.x) > 1 && abs(n.x) > 0.6 || n.z * p.z < -0.01 && abs(p.z) > 1.2 && abs(n.z) > 0.6
                shade = 1 - 0.6 * max(inside, inward ? 0.8 : 0) * (p.y < 13 ? 1 : 0.4)
            }
            if n.y < -0.5 { shade *= 0.62 }
            colors[i] *= shade
        }
    }

    func build(_ material: SCNMaterial) -> SCNGeometry {
        func source<T>(_ values: [T], _ semantic: SCNGeometrySource.Semantic, _ count: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: values.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: semantic, vectorCount: values.count,
                              usesFloatComponents: true, componentsPerVector: count, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let g = SCNGeometry(sources: [source(points, .vertex, 3), source(normals, .normal, 3), source(colors, .color, 3), source(coords, .texcoord, 2), source(kinds, .texcoord, 2), source(bones.map { SIMD2(Float($0), 0) }, .texcoord, 2)],
                            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        g.materials = [material]
        g.boundingBox = (SCNVector3(-9, -8, -4), SCNVector3(9, 27, 36))
        return g
    }
}

private let timberVertex = """
#pragma arguments
texture2d<float, access::read> escBones;
float escRow;
#pragma varyings
float4 escInfo;
#pragma body
out.escInfo = float4(_geometry.texcoords[0], _geometry.texcoords[1]);
uint escColumn = uint(_geometry.texcoords[2].x + 0.5) * 3u;
uint escLine = uint(escRow + 0.5);
float4 escA = escBones.read(uint2(escColumn, escLine));
float4 escB = escBones.read(uint2(escColumn + 1u, escLine));
float4 escC = escBones.read(uint2(escColumn + 2u, escLine));
float4 escPoint = float4(_geometry.position.xyz, 1.0);
float3 escFace = _geometry.normal;
_geometry.position.xyz = float3(dot(escA, escPoint), dot(escB, escPoint), dot(escC, escPoint));
_geometry.normal = normalize(float3(dot(escA.xyz, escFace), dot(escB.xyz, escFace), dot(escC.xyz, escFace)));
"""

private let boneRows = 4

private func timberSurface(_ scanned: Bool, fading: Bool) -> String {
    """
#pragma arguments
float escChar;
float escWet;
float escEmber;
\(fading ? "float escFade;\nfloat escPale;" : "")
\(scanned ? Scans.arguments([.oak, .leather, .bark]).replacingOccurrences(of: "texture2d<float> leatherPacked;", with: "") : "")
#pragma declaration
\(Scans.shader)
#pragma body
\(fading ? """
float2 sieve = fract(in.fragmentPosition.xy * float2(0.7548777, 0.5698403));
float pick = fract(sieve.x + sieve.y);
if (escFade >= 0.0 ? pick > escFade : pick <= 1.0 + escFade) discard_fragment();
""" : "")
float2 uv = in.escInfo.xy;
float kind = floor(in.escInfo.z + 0.1);
bool spared = in.escInfo.z - kind > 0.1;
float seed = in.escInfo.w * 37.0;
float3 facing = normalize(_surface.normal);
float3 lean = float3(0.0, 0.0, 1.0);
float3 tone = _surface.diffuse.rgb;
float rough = 0.8;
float metal = 0.0;
float shade = 1.0;
float2 dx = dfdx(uv);
float2 dy = dfdy(uv);
float grain = scanNoise(float2(uv.x * 58.0 + seed, uv.y * 1.6 + seed));
float blot = scanNoise(uv * 3.1 + seed) * 0.6 + scanNoise(uv * 11.0 - seed) * 0.4;
if (kind < 0.5) {
  float split = smoothstep(0.78, 0.92, scanNoise(float2(uv.x * 31.0 + seed * 3.0, uv.y * 0.7)));
  \(scanned ? """
  float2 at = (uv + float2(seed * 0.173, seed * 0.619)) / \(Scan.oak.metres);
  ScanTexel wood = scanRead(\(Scans.maps(.oak)), at, dx / \(Scan.oak.metres), dy / \(Scan.oak.metres));
  tone *= wood.color * (0.82 + 0.36 * grain);
  rough = wood.rough;
  shade = wood.occlusion;
  lean = float3(wood.normal.xy * 1.3, wood.normal.z);
""" : """
  tone *= float3(0.115, 0.090, 0.068) * (0.5 + 1.0 * grain);
  rough = 0.86 - 0.14 * grain;
  lean = float3((grain - 0.5) * 0.7, 0.0, 1.0);
""")
  tone *= (1.0 - 0.6 * split) * (0.72 + 0.56 * blot);
} else if (kind < 1.5) {
  float pit = scanNoise(uv * 46.0 + seed);
  float rust = smoothstep(0.45, 0.85, blot * 0.8 + pit * 0.3);
  tone = mix(tone * (0.8 + 0.4 * pit), float3(0.052, 0.029, 0.018), rust * 0.6);
  rough = mix(0.5, 0.88, rust);
  metal = 0.6 * (1.0 - rust);
  lean = float3((pit - 0.5) * 0.35, (scanNoise(uv * 46.0 + seed + 9.0) - 0.5) * 0.35, 1.0);
} else if (kind < 2.5) {
  float strand = (uv.x * 26.0 + uv.y * 64.0) * 3.14159;
  tone *= (0.38 + 0.74 * (0.5 + 0.5 * sin(strand))) * (0.75 + 0.5 * blot);
  lean = float3(cos(strand) * 0.45, cos(strand) * 0.45, 1.0);
  rough = 0.93;
} else if (kind < 3.5) {
  \(scanned ? """
  float2 at = uv / \(Scan.leather.metres) + seed;
  ScanTexel skin = scanRead(leatherAlbedo, leatherNormal, oakPacked, at, dx / \(Scan.leather.metres), dy / \(Scan.leather.metres));
  tone *= mix(float3(1.0), skin.color / float3(0.075, 0.050, 0.034), 0.8);
  rough = 0.56 + 0.28 * blot;
  lean = skin.normal;
""" : "")
  tone *= 0.55 + 0.9 * blot;
} else if (kind > 5.5) {
  float pore = scanNoise(uv * 90.0 + seed);
  float vein = scanNoise(uv * float2(9.0, 5.0) + seed + 3.0);
  float fold = scanNoise(uv * float2(6.0, 26.0) - seed);
  tone *= (0.62 + 0.4 * blot + 0.34 * vein) * (0.86 + 0.28 * pore);
  tone = mix(tone, tone * float3(1.25, 0.82, 0.72), smoothstep(0.55, 0.85, vein) * 0.5);
  lean = float3((pore - 0.5) * 0.5 + (fold - 0.5) * 0.7, (vein - 0.5) * 0.6, 1.0);
  rough = 0.52 + 0.2 * pore;
} else if (kind > 4.5) {
  float peel = smoothstep(0.50, 0.60, scanNoise(uv * float2(1.7, 0.55) + seed) * 0.75 + scanNoise(uv * float2(7.0, 2.0) - seed) * 0.25);
  float check = smoothstep(0.80, 0.93, scanNoise(float2(uv.x * 26.0 + seed * 3.0, uv.y * 0.55)));
  float3 pale = float3(0.150, 0.112, 0.078) * (0.62 + 0.42 * grain + 0.3 * blot) * (1.0 - 0.65 * check);
  \(scanned ? """
  float2 at = (uv + float2(seed * 0.271, seed * 0.733)) / \(Scan.bark.metres);
  ScanTexel bark = scanRead(\(Scans.maps(.bark)), at, dx / \(Scan.bark.metres), dy / \(Scan.bark.metres));
  float edge = saturate(peel + (0.5 - bark.height) * 0.5 * (1.0 - abs(peel * 2.0 - 1.0)));
  tone *= mix(bark.color, pale, edge);
  rough = mix(bark.rough, 0.74, edge);
  shade = mix(bark.occlusion, 0.94, edge);
  lean = mix(float3(bark.normal.xy * 1.4, bark.normal.z), float3((grain - 0.5) * 0.45, 0.0, 1.0), edge);
""" : """
  tone *= mix(float3(0.060, 0.048, 0.038) * (0.5 + blot), pale, peel);
  rough = 0.85;
  lean = float3((grain - 0.5) * 0.7, 0.0, 1.0);
""")
} else {
  float weave = scanNoise(uv * float2(70.0, 24.0) + seed);
  tone *= (0.74 + 0.36 * weave) * (0.7 + 0.6 * blot);
  lean = float3((scanNoise(float2(uv.x * 19.0, uv.y * 3.0) + seed) - 0.5) * 0.9, 0.0, 1.0);
  rough = 0.92;
}
float soak = escWet * (kind < 0.5 || kind > 1.5 ? 1.0 : 0.4);
tone *= 1.0 - 0.38 * soak;
rough = mix(rough, max(0.36, rough * 0.6), escWet * (0.35 + 0.65 * smoothstep(0.35, 0.65, blot)));
if (!spared && escChar > 0.01) {
  float patchy = scanNoise(uv * float2(4.0, 1.3) + seed) * 0.65 + grain * 0.35;
  float gone = smoothstep(patchy * 0.8, patchy * 0.8 + 0.25, escChar) * (kind > 0.5 && kind < 1.5 ? 0.6 : 1.0);
  float2 cell = uv * float2(17.0, 9.0) + seed;
  float crack = min(abs(fract(cell.x + 0.3 * scanNoise(cell * 0.7)) - 0.5), abs(fract(cell.y + 0.35 * scanNoise(cell * 1.3 + 5.0) + floor(cell.x) * 0.37) - 0.5));
  tone = mix(tone, float3(0.0095, 0.0085, 0.008), gone * 0.95);
  rough = mix(rough, 0.82, gone);
  shade = mix(shade, smoothstep(0.0, 0.12, crack) * 0.7 + 0.3, gone);
  if ((kind < 0.5 || (kind > 4.5 && kind < 5.5)) && escEmber > 0.01) {
    float live = smoothstep(0.64, 0.88, scanNoise(uv * float2(2.3, 1.1) - seed + scn_frame.time * 0.05));
    float vein = 1.0 - smoothstep(0.015, 0.075, crack);
    float beat = 0.7 + 0.3 * sin(scn_frame.time * 2.1 + blot * 30.0);
    _surface.emission.rgb = float3(1.9, 0.34, 0.035) * gone * live * (vein + 0.03) * beat * 0.7 * escEmber;
  }
}
\(fading ? "tone = mix(tone, float3(0.16 + 0.35 * dot(tone, float3(0.3333))), escPale);\n_surface.emission.rgb *= 1.0 - escPale;" : "")
_surface.normal = scanNormal(_surface.position, facing, uv, lean, 1.0);
_surface.diffuse.rgb = tone;
_surface.roughness = rough;
_surface.metalness = metal;
_surface.ambientOcclusion *= shade;
"""
}

private let airVertex = """
#pragma varyings
float2 airUV;
float4 airTint;
float2 airKind;
#pragma body
float2 corner = _geometry.texcoords[0];
float2 kind = _geometry.texcoords[1];
float3 stretch = _geometry.normal;
float3 right = scn_frame.inverseViewTransform[0].xyz;
float3 rise = scn_frame.inverseViewTransform[1].xyz;
float3 eye = scn_frame.inverseViewTransform[3].xyz;
float3 spot = _geometry.position.xyz;
float wide = fract(kind.x) * 8.0;
float reach = length(stretch);
if (reach > 0.001) {
  float3 along = stretch / reach;
  float3 across = normalize(cross(along, eye - spot) + float3(0.0001, 0.0, 0.0));
  spot += across * corner.x * wide + along * corner.y * reach;
} else {
  float spin = kind.y * 6.2831;
  float2 q = float2(corner.x * cos(spin) - corner.y * sin(spin), corner.x * sin(spin) + corner.y * cos(spin));
  spot += (right * q.x + rise * q.y) * wide;
}
_geometry.position.xyz = spot;
out.airUV = corner;
out.airTint = _geometry.color;
out.airKind = float2(floor(kind.x), kind.y);
"""

private let airFragment = """
#pragma transparent
#pragma declaration
float airHash(float2 p) { return fract(sin(dot(p, float2(41.3, 289.1))) * 23758.5453); }
float airNoise(float2 p) {
  float2 i = floor(p);
  float2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(airHash(i), airHash(i + float2(1, 0)), f.x), mix(airHash(i + float2(0, 1)), airHash(i + float2(1, 1)), f.x), f.y);
}
#pragma body
float2 q = in.airUV;
float seed = in.airKind.y * 57.0;
float4 tint = in.airTint;
float kind = in.airKind.x;
float r = length(q);
float4 result = float4(0.0);
if (kind < 0.5) {
  float h = q.y * 0.5 + 0.5;
  float t = scn_frame.time * 2.5;
  float broad = airNoise(float2(q.x * 1.9 + seed, h * 2.6 - t));
  float fine = airNoise(float2(q.x * 5.1 - seed, h * 5.2 - t * 1.9));
  float wisp = airNoise(float2(q.x * 11.0 + seed, h * 9.0 - t * 2.7));
  float x = q.x + (broad - 0.5) * 1.1 * h + (fine - 0.5) * 0.35 * h;
  float girth = 0.74 * sqrt(saturate(1.0 - h * 0.96)) * smoothstep(-0.25, 0.34, h);
  float body = 1.0 - abs(x) / max(girth, 0.03);
  float flame = body + 0.18 - (fine * 0.6 + broad * 0.45 + wisp * 0.3) * (0.18 + 0.95 * h);
  float veil = smoothstep(0.0, 0.7, flame) * smoothstep(0.0, 0.3, h) * tint.a;
  float heart = smoothstep(0.35, 0.95, flame) * (1.0 - h * 0.7) * tint.a;
  float3 tone = mix(float3(0.42, 0.055, 0.008), float3(1.35, 0.42, 0.055), smoothstep(0.1, 0.75, veil));
  tone = mix(tone, float3(2.6, 1.55, 0.55), heart);
  result = float4(tone * veil * tint.rgb, veil * 0.42);
} else if (kind < 1.5) {
  float g = pow(saturate(1.0 - r), 2.4) * tint.a;
  result = float4(tint.rgb * g, 0.0);
} else if (kind < 2.5) {
  float2 roll = q + 0.22 * float2(airNoise(q * 2.1 + seed + scn_frame.time * 0.3), airNoise(q * 2.1 - seed - scn_frame.time * 0.25)) - 0.11;
  float n = airNoise(roll * 1.6 + seed) * 0.52 + airNoise(roll * 3.7 - seed) * 0.31 + airNoise(roll * 8.1 + seed) * 0.17;
  float a = smoothstep(0.0, 0.85, (1.0 - r) * 1.25 - (1.0 - n) * 0.62) * tint.a;
  result = float4(tint.rgb * (0.62 + 0.28 * q.y + 0.5 * n) * a, a);
} else {
  float run = seed - q.y * 0.06;
  float ripple = airNoise(float2(q.x * 1.3 + 3.0, run * 2.2 + scn_frame.time * 1.5));
  float thin = airNoise(float2(7.0, run * 1.1));
  float side = abs(q.x + (ripple - 0.5) * 0.45);
  float a = (1.0 - smoothstep(0.50 + 0.28 * thin, 0.72 + 0.26 * thin, side)) * tint.a;
  float gloss = exp(-pow((q.x + 0.22 + (ripple - 0.5) * 0.9) * 6.0, 2.0)) * smoothstep(0.42, 0.62, ripple);
  result = float4((tint.rgb * (0.7 + 0.6 * ripple) + float3(0.040, 0.046, 0.055) * gloss) * a, a);
}
_output.color = result;
"""

private enum Tower {
    static let floors: [Float] = [1.5, 5.2, 9.0, 12.6]
    static func half(_ y: Float) -> SIMD2<Float> {
        let t = (y - 1.3) / 15
        return SIMD2(2.1 - 0.75 * t, 2.6 - 1.0 * t)
    }
    static let tips: [Vec] = [Vec(-1.0, 15.1, -4.6), Vec(1.0, 15.1, -4.6)]
}

private struct Mote {
    var spot: Vec
    var speed: Vec
    var kind: Int
    var age: Float = 0
    var life: Float
    var width: Float
    var tint: Vec
    var glow: Float
    var seed: Float
    var strand = -1
    var host = -1
    var home = 0
    var local = Vec.zero
    var drift = Vec.zero
    var floor: Float = -1000
}

private struct Body {
    var bone: Int
    var frame: Mat
    var spin: Vec
    var speed: Vec
    var half: Vec
    var center: Vec
    var wait: Float
    var rest: Float
    var long: Float = 1
    var still = false
}

private struct Rail {
    var a: Vec
    var b: Vec
    var out: Vec
    var side: Vec
    var gap: Float
    var length: Float { simd_distance(a, b) }
    func spot(_ d: Float, _ s: Float = 0, _ o: Float = 0) -> Vec { a + unit(b - a) * d + side * s + out * o }
}

private struct Figure {
    var way: Float = 0
    var lane = 0
    var shown: Float = 0
    var seed: Float = 0
    var bulk: Float = 1
    var torso = hidden
    var lean: Float = 0
    var hands = [Vec.zero, Vec.zero]
    var feet = [Vec.zero, Vec.zero]
    var look: Float = 0
    var falling = false
    var speed = Vec.zero
    var spin: Float = 0
    var tumble: Float = 0
    var down: Float = 0
}

private struct Rung {
    var angle: Float = 1.5
    var speed: Float = 0
    var flex: Float = 0
    var bend: Float = 0
    var shown = false
    var free = false
}

struct EscaladeEye {
    var spot: SIMD3<Float>
    var focal: Float
    var bias: Float = 1
}

private final class Section {
    private(set) var id = 0
    private(set) var finished: Float = 0
    private var gone: Float?
    var pale: Float = 0
    let slot: Int
    private let nodes: [SCNNode]
    private let materials: [[SCNMaterial]]
    private var sifted = [false, false]
    private let bones: MTLTexture
    private var rows = [SIMD4<Float>](repeating: .zero, count: Bone.total * 3)
    private var cycle = 0
    private var coat = SIMD3<Float>(repeating: -1)
    private var pose = [Mat](repeating: hidden, count: Bone.total)
    private var last: [Mat] = []
    private var rungs = [Rung](repeating: Rung(), count: Bone.ladders)
    private var people: [Figure] = []
    private var bodies: [Body] = []
    private var dice: Dice
    private var gear = Escalade.Gear.none
    private var phase = Escalade.Phase.idle
    private var world = matrix_identity_float4x4
    private var plan = [Float](repeating: 0, count: 11 * 21)
    private var crest: Float = 8
    private var foot: Float = 5
    private var lanes = [Float](repeating: 0, count: Bone.ladders)
    private var feet = [Float](repeating: 0, count: Bone.ladders)
    private var row: [Int] = []
    private static let whole = Array(0..<Bone.ladders)
    private var used: [Int] { staffed ? gear == .light ? [2] : Self.whole : row }
    private var middle: Float = 0
    private var spread: Float = 1
    private var slope: Float = 0
    private var bed: Float = 0
    private var longs = [Float](repeating: 1, count: Bone.ladders)
    private var rolls = [Float](repeating: 0, count: Bone.ladders)
    private var leans = [Float](repeating: -0.33, count: Bone.ladders)
    private var lay: Float = 1.5
    private var long: Float = 1
    private var stretch: Float = 1
    private var pours = 0
    private var pourClock: Float = 100
    private var since: Float = 0
    private var health: Float = 1
    private var place: Float = 27
    private var built: Float = 1
    private var kettle: Float = 0
    private var parked = false
    private var fresh = true
    private var rolled: Float = 0
    private var rock = SIMD2<Float>(0, 0)
    private var sway = SIMD2<Float>(0, 0)
    private var drop: Float = 1.6
    private var dropSpeed: Float = 0
    private var landed = false
    private var charred: Float = 0
    private var smoulder: Float = 0
    private(set) var blaze: Float = 0
    private(set) var hearth = Vec(0, 3, 4)
    private var strandClock: Float = 0
    private var strand = 0
    private var retreat = false
    private var debt = [Float](repeating: 0, count: 5)
    private var thrust: Float = 0
    private var shear: Float = -0.2
    private var wound: Float = 0
    private var slack: Float = 0
    private var cast: [Float] = [0, 0]
    private var hides = [SIMD2<Float>](repeating: .zero, count: 4)
    private var breeze = Vec.zero
    private var jammed = false
    private var strong = false
    private var level = 1
    private var fade: Float = 1
    private var owed: Float = 0
    private var beat = 0
    var staffed = true
    private(set) var closeness: Float = 200

    init(_ root: SCNNode, _ slot: Int, _ scans: [Scan], _ shapes: [SCNGeometry], _ templates: [SCNMaterial], _ bones: MTLTexture) {
        self.slot = slot
        self.bones = bones
        dice = Dice(state: 0x51ED27 &+ UInt64(slot + 1) &* 7919)
        var made: [SCNNode] = [], looks: [[SCNMaterial]] = []
        for (i, shape) in shapes.enumerated() {
            let pair = templates.map { template in
                let m = template.copy() as! SCNMaterial
                if !scans.isEmpty {
                    Scans.shared.bind(m, scans)
                    m.setValue(nil, forKey: "leatherPacked")
                }
                m.setValue(SCNMaterialProperty(contents: bones), forKey: "escBones")
                m.setValue(NSNumber(value: Float(slot * boneRows)), forKey: "escRow")
                return m
            }
            let g = shape.copy() as! SCNGeometry
            g.materials = [pair[0]]
            g.boundingBox = shape.boundingBox
            let node = SCNNode(geometry: g)
            node.name = "Escalade timbers \(slot) \(i)"
            node.isHidden = true
            root.addChildNode(node)
            made.append(node)
            looks.append(pair)
        }
        nodes = made
        materials = looks
        clear()
        guard slot == 0 else { return }
        for (node, pair) in zip(nodes, looks) {
            for coat in pair { for shade in [false, true] { Warmup.also(node.geometry!, [coat], shadow: shade) } }
        }
    }

    func clear() {
        id = 0
        finished = 0
        gone = nil
        pale = 0
        for i in pose.indices { pose[i] = hidden }
        last = []
        rungs = [Rung](repeating: Rung(), count: Bone.ladders)
        people = (0..<(Bone.crowd + Bone.trolls)).map { Figure(lane: $0 % Bone.ladders, seed: Float(($0 * 37) % 101) / 101, bulk: 0.94 + 0.12 * Float(($0 * 53) % 17) / 17) }
        bodies = []
        gear = .none
        phase = .idle
        pours = 0
        pourClock = 100
        since = 0
        health = 1
        place = 27
        built = 1
        kettle = 0
        parked = false
        fresh = true
        rolled = 0
        rock = .zero
        sway = .zero
        drop = 1.6
        dropSpeed = 0
        landed = false
        charred = 0
        smoulder = 0
        blaze = 0
        retreat = false
        thrust = 0
        shear = -0.2
        wound = 0
        slack = 0
        cast = [0, 0]
        jammed = false
        owed = 0
        for n in nodes { n.isHidden = true }
    }

    func assign(_ w: Escalade.Work, _ land: (Float, Float) -> Float) {
        clear()
        id = w.id
        dice = Dice(state: 0x51ED27 &+ UInt64(w.id) &* 7919)
        let f = w.face
        let x = Vec(Float(f.nz), 0, -Float(f.nx)), z = Vec(Float(f.nx), 0, Float(f.nz))
        let shift = Float(f.half - 2)
        let base = Vec(Float(f.x), Float(f.ground), Float(f.z)) + z * shift + x * (staffed ? 0 : 0.49)
        world = Mat(SIMD4(x, 0), SIMD4(0, 1, 0, 0), SIMD4(z, 0), SIMD4(base, 1))
        for j in 0..<21 {
            for i in 0..<11 {
                let p = at(world, Vec(Float(i) * 2 - 10, 0, Float(j) * 2))
                plan[j * 11 + i] = max(-7, min(16, land(p.x, p.z) - base.y))
            }
        }
        for i in 0..<Bone.ladders { (lanes[i], feet[i]) = (Float(i - 2) * 0.98, 0) }
        if !staffed {
            let spots = f.lanes ?? (0..<4).map { (Double($0) - 1.5) * 0.98 }
            var order = [0, 1, 2, 3], roll = UInt64(bitPattern: Int64(w.id)) &* 0x9E3779B97F4A7C15 >> 24
            for k in [3, 2, 1] { order.swapAt(k, Int(roll % UInt64(k + 1))); roll >>= 4 }
            row = Array(order.prefix(spots.count))
            for (k, i) in row.enumerated() { (lanes[i], feet[i]) = (Float(spots[k]) - 0.49, Float(f.feet?[k] ?? 0)) }
        }
        let xs = used.map { lanes[$0] }, edge: Float = used.count > 3 ? 0.6 : 1.4
        var left = (xs.min() ?? 0) - edge, right = (xs.max() ?? 0) + edge
        if used.count > 3 { (left, right) = (min(-3, left), max(3, right)) }
        middle = (left + right) / 2
        spread = (right - left) / 6
        crest = max(2.5, Float(f.rise))
        foot = Float(f.foot) - shift + 0.15
        let hyp = hypot(crest, foot - 2.28)
        long = hyp / reachUp
        slope = 0
        bed = ground(0, foot)
        if !staffed, !used.isEmpty {
            let xs = used.map { lane($0) + feet[$0] }, ys = xs.map { ground($0, foot) }, n = Float(xs.count)
            let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
            let wide = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
            if wide > 0.1 { slope = max(-0.8, min(0.8, zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / wide)) }
            bed = my - slope * mx
        }
        for i in 0..<Bone.ladders {
            let high = max(2, crest - (staffed ? 0 : bed + slope * (lane(i) + feet[i])))
            longs[i] = simd_length(Vec(feet[i], high, foot - 2.28)) / reachUp
            leans[i] = -atan2(foot - 2.28, hypot(high, feet[i]))
            rolls[i] = atan2(feet[i], high)
        }
        lay = .pi / 2 - 0.02 - atan((ground(0, foot + 7) - ground(0, foot + 0.5)) / 6.5)
        stretch = (crest + 0.55 - ground(0, 8.4) - sillUp) / (deckUp - sillUp)
        rungs = [Rung](repeating: Rung(angle: lay), count: Bone.ladders)
        for n in nodes { n.simdTransform = world }
    }

    func covers(_ f: Escalade.Face) -> Bool { simd_distance(at(world, .zero), Vec(Float(f.x), at(world, .zero).y, Float(f.z))) < 7 }

    private func ground(_ x: Float, _ z: Float) -> Float {
        let u = max(0, min(9.999, (x + 10) / 2)), v = max(0, min(19.999, z / 2))
        let i = Int(u), j = Int(v), a = u - Float(i), b = v - Float(j)
        let p = plan[j * 11 + i] * (1 - a) + plan[j * 11 + i + 1] * a
        let q = plan[(j + 1) * 11 + i] * (1 - a) + plan[(j + 1) * 11 + i + 1] * a
        return p * (1 - b) + q * b
    }
    private func floorAt(_ x: Float, _ z: Float) -> Vec { Vec(x, ground(x, z), z) }
    private func out(_ p: Vec) -> Vec { at(world, p) }

    private func lane(_ i: Int) -> Float { lanes[i] }
    private var sill: Vec { Vec(0, bed + 0.16, foot) }
    private func ladder(_ i: Int) -> Mat { move(Vec(lane(i) + feet[i], sill.y + slope * (lane(i) + feet[i]), foot)) * turn(rolls[i], Vec(0, 0, 1)) * pitch(rungs[i].angle) }
    private func jointUp(_ i: Int) -> Float { 4.6 * longs[i] }
    private func upper(_ i: Int) -> Mat { ladder(i) * move(Vec(0, jointUp(i), 0)) * pitch(rungs[i].bend) }
    private func rungSpot(_ i: Int, _ d: Float, _ s: Float = 0, _ o: Float = 0) -> Vec {
        d < jointUp(i) ? at(ladder(i), Vec(s, d, o)) : at(upper(i), Vec(s, d - jointUp(i), o))
    }

    private var tower: Mat {
        let slope = atan((ground(0, place + 2.1) - ground(0, place - 2.1)) / 4.2)
        return move(floorAt(0, place)) * turn(rock.x, Vec(0, 0, 1)) * pitch(rock.y - slope * 0.4)
    }
    private func rise(_ y: Float) -> Float { sillUp + (y - sillUp) * stretch }
    private var lifted: Mat { tower * move(Vec(0, sillUp, 0)) * tall(stretch) * move(Vec(0, -sillUp, 0)) }
    private func bridge() -> Mat { tower * move(Vec(0, rise(deckUp) + 0.05, -Tower.half(deckUp).y - 0.28)) * pitch(-1.6 + drop) }
    private func axle(_ k: Int) -> Mat { tower * move(Vec(0, 1.0, Float(k - 1) * 2.1)) * pitch(-rolled) }
    private func beam(_ x: Float) -> Vec { at(move(sill) * pitch(shear), Vec(x, 4.3 + slope * x, 0)) }
    private var winch: Vec { floorAt(0, foot + reachUp * long + 2.2) + Vec(0, 0.72, 0) }

    private func look(_ eye: EscaladeEye?) -> Float {
        let center = out(Vec(0, 5, 6))
        closeness = eye.map { $0.focal * $0.bias / max(1, simd_distance($0.spot, center) - 5) } ?? 200
        return closeness
    }

    func glance(_ eye: EscaladeEye?, _ dt: Float) {
        guard id > 0, !fresh else { return }
        view(look(eye), dt)
    }

    func rehearse(_ spot: Vec?, _ fading: Bool) {
        for (i, n) in nodes.enumerated() {
            sift(i, fading && spot != nil)
            n.isHidden = spot == nil
            n.simdPosition = spot ?? .zero
        }
    }

    func update(_ w: Escalade.Work?, _ frame: Float, _ rain: Float, _ eye: EscaladeEye?, _ air: inout [Mote]) {
        guard id > 0 else { return }
        let center = out(Vec(0, 5, 6))
        let fine = look(eye)
        owed += frame
        beat += 1
        let stride = fine > 14 ? 1 : fine > 6 ? 2 : 4
        if let g = gone {
            gone = min(1, g + frame / 2.5)
            view(fine, frame)
            if g >= 1 { clear() }
            return
        }
        view(fine, frame)
        guard beat % stride == 0 else { return }
        let dt = min(0.12, owed)
        owed = 0
        let w = w ?? Escalade.Work.resting(id)
        if fresh || w.pours < pours { pours = w.pours }
        if fresh && (w.phase == .standing || w.phase == .withdrawing) { resume(w) }
        let joining = fresh && w.phase == .raising && (w.gear == .ladders || w.gear == .light)
        fresh = false
        if w.gear != .none { built = w.phase == .preparing ? Float(w.prepared) : 1 }
        if w.gear != .none { kettle += (Float(w.kettle) - kettle) * min(1, dt * 2) }
        if w.pours > pours {
            pours = w.pours
            pourClock = 0
        }
        if w.phase == .standing && phase != .standing && w.gear != .tower && used.contains(where: { !rungs[$0].shown || rungs[$0].angle > 0.3 }) {
            resume(w)
            retreat = false
        }
        if w.phase != phase || w.gear != gear && w.gear != .none { change(w) }
        if joining {
            let p = max(0, min(1, (Float(w.progress) - 0.06) / 0.86))
            for i in used { rungs[i] = Rung(angle: max(leans[i], lay - (lay + 0.07) * p * (0.55 + 0.45 * p)), shown: true) }
        }
        since += dt
        pourClock += dt
        finished = phase == .idle ? finished + dt : 0
        jammed = w.jam > 0
        strong = w.strong
        let now = Float(w.health)
        if now < health - 0.12 && (w.phase == .raising || w.phase == .standing) {
            sway += SIMD2(dice.span(-1.1, 1.1), -1.5) * 0.5
            for i in used { rungs[i].flex += dice.span(1, 2.4) }
            for _ in 0..<34 {
                let p = out(Vec(dice.span(-1.8, 1.8), dice.span(1, 8), w.gear == .tower ? place - 2 : 4))
                air.append(Mote(spot: p, speed: along(world, dice.ball(3.5) + Vec(0, 2.5, 1)), kind: 3, life: dice.span(0.7, 1.4), width: dice.span(0.02, 0.06), tint: Vec(0.10, 0.076, 0.054), glow: 1, seed: dice.unit()))
            }
        }
        if w.gear != .none {
            health = now
            charred = max(charred, (1 - now) * 0.92)
        }
        let blow = Air.shared.wind(x: center.x, y: center.y + 3, z: center.z)
        breeze = Vec(blow.x, 0, blow.y)
        smoulder = max(0, smoulder - dt)
        let steps = max(1, Int((dt * 120).rounded(.up)))
        for _ in 0..<steps { physics(w, dt / Float(steps)) }
        thrust += ((w.shove > 0 ? 1 : 0) - thrust) * min(1, dt * 7)
        let warp = simd_transpose(simd_float3x3(Vec(world.columns.0.x, world.columns.0.y, world.columns.0.z), Vec(0, 1, 0), Vec(world.columns.2.x, world.columns.2.y, world.columns.2.z))) * breeze
        for i in hides.indices {
            let gust = Air.shared.wind(x: center.x + Float(i) * 2.3, y: center.y + 4, z: center.z), push = simd_length(gust)
            let goal = 0.02 + 0.016 * push * (warp.z > 0 ? -0.35 : 1) + 0.02 * sin(since * (2.1 + Float(i) * 0.4)) * min(1.5, push * 0.25)
            hides[i].y += ((goal - hides[i].x) * 30 - hides[i].y * 3.2) * dt
            hides[i].x += hides[i].y * dt
        }
        if staffed { crowd(w, dt) }
        furnish()
        emit(w, dt, rain, fine, &air)
        commit(rain)
    }

    func dissolve() { if gone == nil { gone = 0 } }

    private func view(_ fine: Float, _ dt: Float) {
        let want = level == 0 ? (fine < 30 ? 1 : 0) : (fine > 38 ? 0 : 1)
        if fresh { fade = 1; level = fine > 34 ? 0 : 1 } else if want != level {
            level = want
            fade = 1 - fade
        }
        fade = min(1, fade + dt / 0.5)
        let empty = fine < 0.3
        for (i, n) in nodes.enumerated() {
            let shown = !empty && (i == level || fade < 1)
            if n.isHidden == shown { n.isHidden = !shown }
            n.castsShadow = fine > 5 && i == level && (gone ?? 0) < 0.5 && pale < 0.5
            let share = (i == level ? fade : 1 - fade) * (1 - (gone ?? 0)) * (1 - 0.68 * pale)
            sift(i, shown && share < 1)
            if sifted[i] {
                materials[i][1].setValue(NSNumber(value: i == 0 ? share : -share), forKey: "escFade")
                materials[i][1].setValue(NSNumber(value: pale), forKey: "escPale")
            }
        }
    }

    private func sift(_ i: Int, _ on: Bool) {
        guard sifted[i] != on else { return }
        sifted[i] = on
        nodes[i].geometry?.materials = [materials[i][on ? 1 : 0]]
    }

    private func resume(_ w: Escalade.Work) {
        gear = w.gear
        phase = .raising
        pourClock = w.burning > 0 ? 5 : 100
        shear = -0.4
        cast = [1, 1]
        kettle = Float(w.kettle)
        if w.gear == .tower {
            place = Float(w.tower)
            drop = -0.04
            landed = true
        } else {
            for i in used { rungs[i] = Rung(angle: leans[i], shown: true) }
        }
    }

    private func change(_ w: Escalade.Work) {
        let old = phase
        if w.gear != .none { gear = w.gear }
        since = 0
        if w.phase == .preparing || (w.phase == .raising && old != .preparing) {
            health = 1
            retreat = false
            parked = false
            for i in people.indices { people[i].way = 0 }
        }
        if w.phase == .standing {
            for i in people.indices { people[i].way = -0.07 * Float(i) - 0.03 }
        }
        if w.phase == .toppling {
            for i in used {
                rungs[i].free = true
                rungs[i].angle = max(rungs[i].angle, 0.03 + Float((i * 3) % 5) * 0.012)
                rungs[i].speed = 0.42 + Float((i * 2) % 5) * 0.05
            }
            slack = 0.001
            spill(0.4)
        }
        if w.phase == .wrecked {
            smoulder = staffed || charred > 0.1 ? 26 : 0
            gear == .tower ? wreckTower() : snapLadders()
            slack = 0.001
            spill(1.3)
        }
        if w.phase == .withdrawing && gear != .tower {
            retreat = true
            spill(0.2)
        }
        if w.phase == .withdrawing && gear == .tower {
            parked = true
            landed = false
            dropSpeed = 0
        }
        if w.phase == .idle && old == .preparing { for i in rungs.indices { rungs[i].shown = false } }
        phase = w.phase
    }

    private func spill(_ force: Float) {
        for i in 0..<Bone.crowd where people[i].shown > 0.5 && !people[i].falling && at(people[i].torso, .zero).y > ground(0, 5) + 0.8 {
            people[i].falling = true
            people[i].speed = Vec(dice.span(-1, 1), dice.span(0, 1.2), dice.span(0.7, 2.4)) * force
            people[i].spin = dice.span(-3.2, 3.2)
            people[i].tumble = 0
            people[i].down = 0
        }
    }

    private func snapLadders() {
        for i in used where rungs[i].shown {
            for k in 0..<2 {
                let h: Float = k == 0 ? 2.4 : 2.35
                bodies.append(Body(bone: Bone.ladder + i * 2 + k, frame: k == 0 ? ladder(i) : upper(i), spin: Vec(k == 0 ? 0.5 : -0.9, dice.span(-0.5, 0.5), dice.span(-0.5, 0.5)),
                                   speed: Vec(dice.span(-0.3, 0.3), 0, dice.span(0.4, 1.2)), half: Vec(0.26, h * longs[i], 0.07), center: Vec(0, h * longs[i], 0),
                                   wait: Float(k) * 0.05 + Float((i * 3) % 5) * 0.16, rest: 0.07 + Float(i % 3 * 2 + k) * 0.045, long: longs[i]))
            }
            rungs[i].shown = false
        }
    }

    private func wreckTower() {
        let t = tower
        for i in 0..<4 {
            let low = Tower.floors[i], high: Float = i < 3 ? Tower.floors[i + 1] : 16.2
            let a = rise(low), b = rise(high), h = Tower.half((low + high) * 0.5)
            bodies.append(Body(bone: Bone.frames + i, frame: t, spin: Vec(dice.span(0.08, 0.26) * Float(i + 1) * 0.5, dice.span(-0.15, 0.15), dice.span(-0.22, 0.22)),
                               speed: Vec(dice.span(-0.3, 0.3), 0, Float(i) * 0.45), half: Vec(h.x, (b - a) * 0.46, h.y), center: Vec(0, (a + b) * 0.5, 0),
                               wait: [1.0, 0.6, 0.25, 0][i], rest: [1.0, 1.0, 0.95, 0.9][i], long: stretch))
        }
        for i in 0..<11 {
            let floor = min(2, i / 3), side = i % 3
            let low = Tower.floors[floor], y = rise(low + 1.8), h = Tower.half(low + 1.8)
            let center = i >= 9 ? Vec(i == 9 ? -0.8 : 0.8, rise(16.3), 0) : side == 2 ? Vec(0, y, -h.y - 0.1) : Vec(side == 0 ? -h.x - 0.1 : h.x + 0.1, y, 0)
            let half = i >= 9 ? Vec(0.95, 0.12, 2.0) : side == 2 ? Vec(h.x, 1.8 * stretch, 0.12) : Vec(0.12, 1.8 * stretch, h.y)
            let push = Vec(center.x * 1.1, i >= 9 ? -0.6 : 1.1, side == 2 && i < 9 ? -0.1 : dice.span(0, 1.4))
            bodies.append(Body(bone: Bone.panels + i, frame: t, spin: dice.ball(1.2), speed: push + dice.ball(0.5), half: half, center: center,
                               wait: i >= 9 ? 0 : dice.span(0, 0.9), rest: 0.14 + Float(i % 5) * 0.07, long: stretch))
        }
        bodies.append(Body(bone: Bone.ramp, frame: bridge(), spin: Vec(0.7, 0.2, 0.1), speed: Vec(0, 0, 0.6), half: Vec(1.2, bridgeLong * 0.5, 0.12), center: Vec(0, bridgeLong * 0.5, 0), wait: 0.05, rest: 0.3))
        bodies.append(Body(bone: Bone.winder, frame: t * move(Vec(0, rise(13.4), 0.9)), spin: dice.ball(1.5), speed: Vec(0.4, 0.5, 1), half: Vec(1.3, 0.25, 0.25), center: .zero, wait: 0.1, rest: 0.3))
        landed = false
    }

    private func physics(_ w: Escalade.Work, _ dt: Float) {
        let pull = 1.5 * gravity / (9.3 * long)
        for i in used where rungs[i].shown {
            var r = rungs[i]
            if r.free {
                r.speed += pull * sin(r.angle) * dt
                r.angle += r.speed * dt
                if r.angle > lay {
                    r.angle = lay
                    if abs(r.speed) > 0.5 { r.flex += r.speed * 1.8 }
                    r.speed *= -0.22
                }
            } else if retreat {
                r.angle = min(lay, r.angle + dt * (r.angle < 0 ? 0.25 : 0.12 + 0.3 * max(0, r.angle)))
                if r.angle >= lay - 0.01 && phase == .idle { r.shown = false }
            } else if phase == .raising || phase == .preparing {
                let p = max(0, min(1, (Float(w.progress) - 0.06 - Float((i * 3) % 5) * 0.008) / 0.86))
                let goal = lay - (lay + 0.07) * p * (0.55 + 0.45 * p) + (jammed ? 0.012 * sin(since * 21 + Float(i)) : 0)
                if r.angle > 0 && goal > -0.02 {
                    r.angle += (goal - r.angle) * min(1, dt * 5)
                    r.speed = 0
                } else {
                    r.speed += pull * min(-0.05, sin(r.angle)) * dt
                    r.angle += r.speed * dt
                }
            } else {
                let push = Float(w.tilt)
                if push > 0.004 {
                    let goal = leans[i] + (0.02 - leans[i]) * push + 0.02 * sin(since * 13 + Float(i) * 2) * push
                    r.speed += ((goal - r.angle) * 60 - r.speed * 9) * dt
                } else {
                    r.speed += pull * min(-0.05, sin(r.angle)) * dt
                }
                r.angle += r.speed * dt
            }
            if !r.free && !retreat && r.angle < leans[i] {
                r.angle = leans[i]
                if r.speed < -0.12 { r.flex -= r.speed * 1.9 }
                r.speed = r.speed < -0.06 ? -r.speed * 0.36 : 0
            }
            let load = Float(w.climbers / w.capacity) * (phase == .standing ? 1 : 0)
            let bounce = load * 0.02 * sin(since * 5.2 + Float(i) * 1.9)
            let slump = phase == .raising && r.angle > 0.15 ? -0.05 * sin(r.angle) : 0
            r.flex += (-(r.bend - load * 0.045 - bounce - slump) * 260 - r.flex * 4.2) * dt
            r.bend += r.flex * dt
            r.bend = max(-0.16, min(0.16, r.bend))
            rungs[i] = r
        }
        if gear == .ladders {
            let least = used.map { rungs[$0].free || !rungs[$0].shown ? Float(9) : rungs[$0].angle }.min() ?? 9
            shear = max(-0.42, min(shear, least - 0.075))
            if staffed { wound = simd_distance(beam(0), rungSpot(2, 5.7 * longs[2])) * 4 }
        }
        if slack > 0 { slack += dt }
        if gear == .light {
            for k in 0..<2 {
                let go = phase == .standing || (phase == .raising && w.progress > 0.35 + 0.2 * Double(k))
                if go && slack == 0 { cast[k] = min(1, cast[k] + dt * 0.9) }
                if slack > 0.15 * Float(k + 1) || retreat { cast[k] = max(0, cast[k] - dt * (0.4 + 2 * slack)) }
            }
        }
        if gear == .tower && w.gear == .tower && phase != .wrecked && phase != .idle {
            let before = place
            place += (Float(w.tower) - place) * min(1, dt * 6)
            if phase == .standing { place = max(8.4, place) }
            let speed = abs(before - place) / max(dt, 0.0001)
            rolled += before - place
            if phase == .withdrawing { drop = min(1.6, drop + dt * 0.4) }
            let stir = speed > 0.015 && speed < 5 ? Float(1) : 0
            sway += SIMD2(sin(rolled * 3.1) * 0.05 + sin(rolled * 7.7) * 0.025, cos(rolled * 3.7) * 0.06) * stir * dt * 6
            if jammed { sway.y += 0.35 * max(0, sin(since * 1.9)) * dt }
            if phase == .standing {
                if !landed {
                    let paying = since < 1.6 ? min(0.35, since * 0.3) : 9
                    dropSpeed = min(paying, dropSpeed + (1.5 * gravity / bridgeLong * sin(min(1.5, 0.08 + 1.6 - drop)) + 0.35) * dt)
                    drop -= dropSpeed * dt
                    if drop <= -0.04 {
                        drop = -0.04
                        if dropSpeed > 0.3 {
                            sway.y += 0.12 * dropSpeed
                            dropSpeed *= -0.2
                        } else {
                            landed = true
                            dropSpeed = 0
                        }
                    }
                }
                sway.x += sin(since * 1.3) * Float(w.climbers / 18) * 0.02 * dt * 6
            }
        }
        sway += (-rock * 16 - sway * 1.3) * dt
        rock += sway * dt
        rock = simd_clamp(rock, SIMD2(-0.035, -0.035), SIMD2(0.035, 0.035))
        for i in bodies.indices where !bodies[i].still {
            if bodies[i].wait > 0 {
                bodies[i].wait -= dt
                continue
            }
            fall(&bodies[i], dt)
        }
        for i in people.indices where people[i].falling { tumble(&people[i], dt) }
    }

    private func tumble(_ p: inout Figure, _ dt: Float) {
        p.speed.y -= gravity * dt
        let spot = at(p.torso, Vec(0, 0.9, 0)), floor = ground(spot.x, spot.z) + 0.12
        if spot.y <= floor && p.speed.y < 0 {
            p.speed = Vec(p.speed.x * 0.3, abs(p.speed.y) > 2 ? -p.speed.y * 0.1 : 0, p.speed.z * 0.3)
            p.spin *= 0.3
            p.tumble += ((.pi / 2 * (p.tumble < 0 ? -1 : 1)) - p.tumble) * min(1, dt * 16)
            p.down += dt
        } else {
            p.tumble = max(-2.4, min(2.4, p.tumble + p.spin * dt))
        }
        var next = spot + p.speed * dt
        next.y = max(floor, next.y)
        next.z = max(2.6, next.z)
        p.torso = move(next) * turn(p.seed * 6, Vec(0, 1, 0)) * pitch(p.tumble) * size(EscaladeView.stature * p.bulk) * move(Vec(0, -0.9, 0))
        let f = p.down > 0 ? max(0, 0.3 - p.down) : Float(1)
        for s in 0..<2 {
            let k: Float = s == 0 ? -1 : 1
            var hand = at(p.torso, Vec(k * (0.42 + 0.1 * f), 1.55 + 0.25 * sin(since * 9 + p.seed * 9 + k) * f, -0.25 * f + 0.1))
            var foot = at(p.torso, Vec(k * 0.2, 0.18 + 0.2 * f * sin(since * 8 + k * 2), -0.2 * f * k))
            hand.y = max(hand.y, floor - 0.06)
            foot.y = max(foot.y, floor - 0.06)
            p.hands[s] = hand
            p.feet[s] = foot
        }
        if p.down > 40 { p.shown = max(0, p.shown - dt) }
        if p.shown <= 0 { p.falling = false }
    }

    private func fall(_ b: inout Body, _ dt: Float) {
        b.speed.y -= gravity * dt
        var q = simd_quatf(b.frame)
        var c = at(b.frame, b.center)
        let rate = simd_length(b.spin)
        if rate > 0.0001 { q = simd_normalize(simd_quatf(angle: rate * dt, axis: b.spin / rate) * q) }
        c += b.speed * dt
        let r = simd_float3x3(q)
        let flat = b.half.x < b.half.y ? (b.half.x < b.half.z ? 0 : 2) : (b.half.y < b.half.z ? 1 : 2)
        let depth = abs(r.columns.0.y) * b.half.x + abs(r.columns.1.y) * b.half.y + abs(r.columns.2.y) * b.half.z
        let here = ground(c.x, c.z), floor = here + max(b.rest, depth * 0.92)
        if c.y < floor {
            c.y += (floor - c.y) * min(1, dt * 30)
            if b.speed.y < 0 { b.speed.y *= b.speed.y < -1.2 ? -0.16 : 0 }
            b.speed.x *= 1 - min(1, dt * 5)
            b.speed.z *= 1 - min(1, dt * 5)
            let n = [r.columns.0, r.columns.1, r.columns.2][flat]
            let slope = unit(Vec(ground(c.x - 1, c.z) - ground(c.x + 1, c.z), 2, ground(c.x, c.z - 1) - ground(c.x, c.z + 1)))
            b.spin += simd_cross(n * (simd_dot(n, slope) < 0 ? -1 : 1), slope) * 18 * dt
            b.spin *= 1 - min(1, dt * 5.5)
            if simd_length(b.speed) < 0.05 && simd_length(b.spin) < 0.03 && c.y <= floor + 0.02 { b.still = true }
        }
        if c.z - 0.3 < 2.4 && c.y < crest {
            c.z = max(c.z, 2.7)
            b.speed.z = abs(b.speed.z) * 0.4 + 0.2
        }
        b.frame = move(c) * Mat(q) * move(-b.center)
    }

    private func stand(_ p: inout Figure, _ spot: Vec, _ face: Float, _ lean: Float, _ hands: [Vec], step: Float = 0, wide: Float = 0.13, troll: Bool = false) {
        let s = EscaladeView.stature * p.bulk
        let build = troll ? Build.troll : Build.man
        let base = move(spot) * turn(face, Vec(0, 1, 0)) * size(s)
        let crouch = build.hip * (0.035 + 0.16 * abs(lean) * abs(lean))
        p.torso = base * move(Vec(0, build.hip - crouch, 0)) * pitch(-lean) * move(Vec(0, -build.hip, 0))
        p.lean = lean
        for k in 0..<2 {
            let side: Float = k == 0 ? -1 : 1
            let cycle = sin(step + (k == 0 ? 0 : .pi)), lift = max(0, cos(step + (k == 0 ? 0 : .pi)))
            let reach = build.thigh * (0.55 * cycle * (step == 0 ? 0.35 : 1)) + sin(lean) * build.hip * -0.1
            var foot = at(base, Vec(side * (build.wide + wide * build.hip * 0.5), 0, -reach))
            foot.y = ground(foot.x, foot.z) + (step == 0 ? 0 : lift * 0.16 * build.hip * s)
            p.feet[k] = foot
            p.hands[k] = hands[k]
        }
    }

    private func climb(_ p: inout Figure, _ rail: Rail, _ d: Float) {
        let s = EscaladeView.stature * p.bulk, up = unit(rail.b - rail.a)
        let z = unit(rail.out - up * simd_dot(rail.out, up)), x = simd_cross(up, z)
        let sway = 0.03 * sin(d / rail.gap * .pi)
        let base = Mat(SIMD4(x, 0), SIMD4(up, 0), SIMD4(z, 0), SIMD4(rail.spot(d, sway, 0.40 * s), 1))
        p.torso = base * size(s) * move(Vec(0, 0.93, 0)) * pitch(-0.16) * move(Vec(0, -0.93, 0))
        p.lean = -0.1
        func hold(_ offset: Float, _ odd: Float) -> (Float, Float) {
            let u = (d + offset) / rail.gap / 2 - odd * 0.5, n = floor(u), f = u - n
            let t = smooth(0.62, 1, f)
            return ((n * 2 + odd + t * 2) * rail.gap, sin(t * .pi))
        }
        for k in 0..<2 {
            let side: Float = k == 0 ? -1 : 1, odd = Float(k)
            let hand = hold(1.42 * s, odd), foot = hold(0.06 * s, 1 - odd)
            p.hands[k] = rail.spot(min(rail.length + 0.1, max(0.2, hand.0)), side * 0.13, 0.03 + 0.10 * hand.1)
            p.feet[k] = rail.spot(max(0.02, foot.0), side * 0.09, 0.05 + 0.12 * foot.1) + up * 0.02
        }
    }

    private func crowd(_ w: Escalade.Work, _ dt: Float) {
        let s = EscaladeView.stature
        for i in people.indices where !people[i].falling {
            var p = people[i]
            let troll = i >= Bone.crowd, side: Float = i % 2 == 0 ? -1 : 1, k = Float(i)
            var wanted = false
            switch (phase, gear) {
            case (.preparing, .tower):
                if troll {
                    wanted = strong
                    let spot = floorAt(side * 1.6, place + 6.4)
                    stand(&p, spot, 0.2 * side, 0.18 + 0.04 * sin(since * 0.8 + k), [spot + Vec(-0.5, 1.0, -0.9) * s * 2, spot + Vec(0.5, 1.0, -0.9) * s * 2], troll: true)
                } else {
                    wanted = i < 10
                    let row = Float(i / 2) * 1.25 - 2.6, spot = floorAt(side * (2.95 + 0.25 * sin(k * 3.1)), place + row)
                    let swing = sin(since * 3.1 + k * 1.7), high = i % 3 == 0
                    let work = Vec(side * 2.2, spot.y + (high ? 1.0 : 0.62) * s * 1.6 + 0.09 * swing, spot.z)
                    stand(&p, spot, side * .pi / 2, high ? -0.02 : 0.42 + 0.1 * swing, [work + Vec(0, 0, -0.12), work + Vec(0, 0.05 * swing, 0.12)])
                }
            case (.raising, .tower), (.withdrawing, .tower):
                if troll {
                    wanted = strong
                    let spot = floorAt(side * 1.15, place + 5.75), bar = at(tower, Vec(side * 1.15, 1.75, 4.95))
                    let strain = jammed ? 0.1 * sin(since * 2.4 + k) : 0
                    stand(&p, spot, 0, 0.62 + strain, [bar + Vec(-0.34, 0, 0.1), bar + Vec(0.34, 0, 0.1)], step: jammed ? 0 : rolled * 1.6 + k * 1.1 + 0.01, troll: true)
                } else {
                    wanted = i < 12
                    let push = i < 4 && !strong
                    if push {
                        let spot = floorAt((k - 1.5) * 0.62, place + 5.5), bar = at(tower, Vec((k - 1.5) * 0.62, 0.62, 4.95))
                        stand(&p, spot, 0, 0.6, [bar + Vec(-0.13, 0, 0.06), bar + Vec(0.13, 0, 0.06)], step: jammed ? 0 : rolled * 4.2 + k + 0.01)
                    } else {
                        let row = Float(i / 2) * 0.95 - 3.1, spot = floorAt(side * 2.95, place + row + 0.5)
                        let strain = jammed ? 0.16 * sin(since * 2.4 + k * 0.2) : 0
                        let rail = at(tower, Vec(side * 2.62, 0.60, row))
                        stand(&p, spot, side * 0.14, 0.42 + strain, [rail + Vec(0, 0, -0.05), rail + Vec(0, -0.02, 0.2)], step: jammed ? 0 : rolled * 4.4 + k * 1.3 + 0.01)
                    }
                }
            case (.preparing, _), (.raising, _):
                if gear == .light {
                    wanted = i < 5
                    if i < 2 {
                        let up = phase == .raising && cast[i] < 1, spot = floorAt(side * 1.15, foot + 0.9)
                        let wave = up ? sin(since * 6) * 0.3 : 0
                        stand(&p, spot, 0, up ? -0.16 : 0.1, [spot + Vec(-0.08, (1.2 + wave) * s, -0.3 * s), spot + Vec(0.16, (0.9 + wave * 0.6) * s, -0.35 * s)])
                    } else {
                        let d = min(3.4 * long, max(1.0, 1.25 * s * 1.55 / max(0.2, cos(rungs[2].angle)))) + Float(i - 2) * 0.55
                        let grip = rungSpot(2, d, 0, -0.03), flat = phase == .preparing
                        let spot = floorAt(grip.x + (i == 3 ? 0.4 : -0.4) * (flat ? 1 : 0.4), max(foot + 0.35, grip.z + 0.25))
                        stand(&p, spot, flat ? (i == 3 ? 1.3 : -1.3) : 0, flat ? 0.8 : 0.25, [grip + Vec(-0.14, 0, 0), grip + Vec(0.14, 0, 0)], step: flat ? 0 : since * 2 + k)
                    }
                } else if i < 6 && (phase == .raising || built > 0.6) {
                    wanted = true
                    let end: Float = i % 2 == 0 ? -1.5 : 1.5, turnAt = Float(i / 2) * 0.55 - 0.55
                    let angle = -wound / 0.24 * 0.24 + Float(i / 2) * 1.2 + (jammed ? 0.1 * sin(since * 7) : 0)
                    let spot = floorAt(end + (end < 0 ? -1 : 1) * abs(turnAt) * 0.2, winch.z + 0.62 - Float(i / 2) * 0.62)
                    let bar = winch + Vec(end * 0.86, cos(angle) * 0.42, sin(angle) * 0.42)
                    stand(&p, spot, i / 2 == 2 ? .pi : 0, 0.28 + 0.2 * (1 - cos(angle)) * 0.5, [bar + Vec(-0.1, 0, 0), bar + Vec(0.1, 0, 0)])
                } else {
                    wanted = i < 12
                    let j = i - (phase == .raising || built > 0.6 ? 6 : 0), l = j % Bone.ladders
                    if phase == .preparing {
                        let d = 1.2 + Float((j * 7) % 11) * 0.62, grip = rungSpot(l, d * longs[l], side * 0.24, 0)
                        let spot = floorAt(grip.x + side * 0.24, grip.z)
                        let swing = 0.05 * sin(since * 4 + k * 2)
                        stand(&p, spot, side * -1.45 + .pi, 0.95 + swing, [grip + Vec(0, 0.03 + swing, -0.09), grip + Vec(0, 0.05 - swing, 0.09)])
                    } else {
                        let a = rungs[l].angle, d = max(1.0, min(4.4 * long, 1.3 * s * 1.7 / max(0.12, cos(a))))
                        let grip = rungSpot(l, d, 0, -0.04), spot = floorAt(grip.x, max(foot + 0.4, grip.z + 0.28))
                        stand(&p, spot, 0, a > 1 ? 0.5 : 0.22, [grip + Vec(-0.13, 0, 0), grip + Vec(0.13, 0, 0)], step: since * 1.3 + k)
                    }
                }
            case (.standing, _):
                guard !troll else { break }
                let count = min(Bone.crowd, Int((w.climbers * 1.4).rounded(.up)))
                if p.way < 1 && (i < count || p.way > 0.02) {
                    let surge = 0.8 + 0.4 * sin(since * (1.1 + p.seed) + p.seed * 20)
                    p.way += dt * surge * (w.burning > 0 ? 0.35 : 1) / (gear == .tower ? 34 : 13 + reachUp * long)
                }
                if p.way >= 1 { p.way = -0.06 * p.seed }
                wanted = p.way > 0 && p.way < 1
                gear == .tower ? towerWay(&p, i) : ladderWay(&p, i)
            default:
                break
            }
            if phase == .standing { p.shown = wanted ? min(1, p.shown + dt * 5) : 0 } else { p.shown += ((wanted ? 1 : 0) - p.shown) * min(1, dt * 4) }
            people[i] = p
        }
    }

    private func walk(_ p: inout Figure, _ a: Vec, _ b: Vec, _ t: Float, onGround: Bool) {
        let d = b - a, spot = a + d * t, s = EscaladeView.stature
        let far = simd_length(d) * t / s
        let face = atan2(-d.x, -d.z)
        let f = turn(face, Vec(0, 1, 0))
        let swing = sin(far * 4.4)
        stand(&p, spot, face, 0.22, [spot + along(f, Vec(-0.26, 0.98, -0.12 - 0.22 * swing)) * s, spot + along(f, Vec(0.26, 0.98, -0.12 + 0.22 * swing)) * s], step: far * 4.4 + 0.01)
        if !onGround {
            for k in 0..<2 {
                let lift = p.feet[k].y - ground(p.feet[k].x, p.feet[k].z)
                let q = simd_dot(p.feet[k] - a, d) / max(0.01, simd_dot(d, d))
                p.feet[k].y = a.y + d.y * q + lift
            }
        }
    }

    private func ladderWay(_ p: inout Figure, _ i: Int) {
        let v = max(0, p.way), l = gear == .light ? 2 : i % Bone.ladders
        let cord = gear == .light && i % 3 != 0 ? (i % 3 == 1 ? 0 : 1) : -1
        let x = cord >= 0 ? (cord == 0 ? Float(-1.15) : 1.15) : lane(l)
        if v < 0.14 {
            walk(&p, floorAt(x + 0.5 * (p.seed - 0.5), foot + 4), floorAt(x, foot + 0.35), v / 0.14, onGround: true)
            return
        }
        let t = min(1, (v - 0.14) / 0.8)
        if cord >= 0 {
            let a = Vec(x, ground(x, 2.9) + 0.05, 2.75), b = Vec(x, crest + 0.1, 2.3)
            climb(&p, Rail(a: a, b: b, out: Vec(0, 0, 1), side: Vec(1, 0, 0), gap: 0.2), t * (simd_distance(a, b) - 0.35))
            for k in 0..<2 {
                p.feet[k].z = 2.12
                p.hands[k].x = x
            }
        } else {
            let d = t * (reachUp * longs[l] - 0.25), low = d + 0.7 < jointUp(l)
            let a = rungSpot(l, low ? 0 : jointUp(l) - 0.4), b = rungSpot(l, low ? jointUp(l) : reachUp * longs[l] + 0.6)
            var rail = Rail(a: a, b: b, out: along(low ? ladder(l) : upper(l), Vec(0, 0, 1)), side: Vec(1, 0, 0), gap: rungGap * longs[l])
            if !low { rail.a -= unit(b - a) * (jointUp(l) - 0.4) }
            climb(&p, rail, d)
        }
        let over = smooth(0.94, 1, v)
        if over > 0 { p.torso = move(Vec(0, 0.35 * sin(over * 3.14) - 0.8 * over * over, -1.6 * over)) * p.torso }
        if v > 0.985 { p.shown *= 0.7 }
    }

    private func towerWay(_ p: inout Figure, _ i: Int) {
        let v = max(0, p.way), t = tower
        let deck = rise(deckUp) + 0.06, mid = rise(Tower.floors[1]) + 0.06, side = (p.seed - 0.5) * 1.2
        func rail(_ a: Vec, _ b: Vec) -> Rail { Rail(a: at(t, a), b: at(t, b), out: along(t, Vec(0, 0.12, 1)), side: Vec(1, 0, 0), gap: rungGap * stretch) }
        let one = rail(Vec(-0.75, 0.35, 2.95), Vec(-0.75, mid + 0.7, 2.35)), two = rail(Vec(0.75, mid, 2.3), Vec(0.75, deck + 0.7, 1.75))
        let stages: [Float] = [0.1, 0.36, 0.44, 0.68, 0.8, 1]
        if v < stages[0] { walk(&p, floorAt(-0.75 + side, place + 7), floorAt(-0.75, place + 3.3), v / stages[0], onGround: true) }
        else if v < stages[1] { climb(&p, one, (v - stages[0]) / (stages[1] - stages[0]) * (mid - 0.3)) }
        else if v < stages[2] { walk(&p, at(t, Vec(-0.75, mid, 1.9)), at(t, Vec(0.75, mid, 2.0)), (v - stages[1]) / (stages[2] - stages[1]), onGround: false) }
        else if v < stages[3] { climb(&p, two, (v - stages[2]) / (stages[3] - stages[2]) * (deck - mid + 0.05)) }
        else if v < stages[4] { walk(&p, at(t, Vec(0.75, deck, 1.35)), at(bridge(), Vec(side * 0.7, 0, 0.1)), (v - stages[3]) / (stages[4] - stages[3]), onGround: false) }
        else { walk(&p, at(bridge(), Vec(side * 0.7, 0, 0.1)), at(bridge(), Vec(side, bridgeLong + 0.5, 0.1)), (v - stages[4]) / (stages[5] - stages[4]), onGround: false) }
    }

    private func furnish() {
        let t = pourClock
        let tip = 2.0 * smooth(0, 0.5, t) * (1 - smooth(1.8, 2.7, t))
        let ready = smooth(0.05, 1, kettle), haulUp = Vec(0, -1.0 * (1 - ready), -2.2 * (1 - ready))
        pose[Bone.fixed] = kettle > 0.04 ? move(Vec(0, crest - 8, 0) + haulUp) : hidden
        pose[Bone.cauldrons] = kettle > 0.04 ? move(Vec(0, crest + 1.02, 1.9) + haulUp) * pitch(tip) : hidden
        for i in 0..<Bone.ladders {
            let here = gear != .tower && used.contains(i) && rungs[i].shown
            if !here && gear != .none && gear != .tower && used.contains(i) && (phase == .preparing || phase == .raising) {
                if built > 0.08 + Float((i * 3) % 5) * 0.1 { rungs[i].shown = true; rungs[i].angle = lay }
            }
            pose[Bone.ladder + i * 2] = here ? ladder(i) * tall(longs[i]) : hidden
            pose[Bone.ladder + i * 2 + 1] = here ? upper(i) * tall(longs[i]) : hidden
        }
        for k in 0..<3 {
            let i = gear == .light ? 2 : staffed ? k * 2 : k < used.count ? used[k] : 4
            let tipSpot = rungs[i].shown ? rungSpot(i, reachUp * longs[i] - 0.2) : Vec(lane(i), crest + 0.7, 2.3)
            let hand = Vec(lane(i) + 0.1 + (gear == .light ? Float(k - 1) * 0.3 : 0), crest + 0.05, 0.1 + 0.4 * thrust)
            pose[Bone.poles + k] = thrust > 0.03 && used.contains(i) ? move(hand) * Mat(simd_quatf(from: Vec(0, 0, 1), to: unit(tipSpot - hand))) * size(min(1, thrust * 1.4)) : hidden
        }
        let rake = gear == .ladders && !(phase == .idle && finished == 0) && !(phase == .preparing && built < 0.35)
        let frame = Mat(SIMD4(spread, slope * spread, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(middle, slope * middle, 0, 1))
        pose[Bone.sill] = gear == .ladders ? move(sill) * frame : hidden
        let tilt = move(sill) * pitch(phase == .preparing ? shear + 1.5 * (1 - smooth(0.35, 0.6, built)) : shear)
        pose[Bone.shear] = rake ? tilt * frame : hidden
        pose[Bone.trestle] = rake && staffed ? move(winch - Vec(0, 0.72, 0)) : hidden
        pose[Bone.drum] = rake && staffed ? move(winch) * pitch(-wound) : hidden
        let roped = rake && (phase == .raising || phase == .standing || phase == .preparing && built > 0.7)
        let block = sill + Vec(middle, 0.1 + slope * middle, 0.36)
        pose[Bone.haul] = roped ? rope(staffed ? winch + Vec(0, -0.2, -0.1) : floorAt(0.6, foot + 5.5) + Vec(0, 0.04, 0), block) : hidden
        pose[Bone.haul + 1] = roped ? rope(block, beam(middle)) : hidden
        for i in 0..<Bone.ladders { pose[Bone.haul + 2 + i] = roped && rungs[i].shown ? rope(beam(lane(i)) + Vec(0, 0.05, 0), rungSpot(i, 5.7 * longs[i])) : hidden }
        for k in 0..<2 {
            let x: Float = k == 0 ? -1.15 : 1.15, c = cast[k]
            let low = Vec(x, ground(x, 3.2) + 0.03, 3.0 - 0.3 * smooth(0.6, 1, c))
            let top = c >= 1 ? Vec(x, crest + 0.12, 2.25) : Vec(x, low.y + 0.9 + (crest + 0.1 - low.y) * smooth(0, 1, c) + 1.6 * sin(c * .pi), foot + 0.6 + (2.25 - foot - 0.6) * c)
            pose[Bone.hooks + k] = gear == .light && c > 0 ? move(top) * turn(c < 1 ? c * 14 : 0, Vec(1, 0, 0)) : hidden
            if gear == .light { pose[Bone.ropes + k] = c > 0 ? rope(top, low) : hidden }
        }
        if !staffed { for (i, b) in Bone.pulleys.enumerated() { pose[b] = rake && used.contains(i) ? tilt * move(Vec(lane(i), slope * lane(i), 0)) : hidden } }
        let up = gear == .tower && (parked || phase == .preparing || phase == .raising || phase == .standing)
        if gear == .tower {
            for i in Bone.chassis..<Bone.haulEnd { pose[i] = hidden }
            if up {
                pose[Bone.chassis] = tower
                for k in 0..<3 { pose[Bone.axles + k] = axle(k) }
                for i in 0..<4 where built >= 0.1 + 0.19 * Float(i) { pose[Bone.frames + i] = lifted }
                for i in 0..<11 where built >= 0.32 + 0.055 * Float(i) { pose[Bone.panels + i] = lifted }
                if built >= 0.9 {
                    pose[Bone.ramp] = bridge()
                    pose[Bone.winder] = tower * move(Vec(0, rise(13.4), 0.9)) * pitch(drop * 7)
                    for k in 0..<2 { pose[Bone.ropes + k] = rope(at(lifted, Tower.tips[k]), at(bridge(), Vec(k == 0 ? -1.12 : 1.12, bridgeLong - 0.45, 0.12))) }
                }
                if built >= 0.96 {
                    for i in 0..<4 {
                        let y: Float = i < 3 ? [5.0, 8.7, 12.0][i] : 12.2, h = Tower.half(y)
                        let hook = i < 3 ? Vec(0, y, -h.y - 0.34) : Vec(h.x + 0.3, y, 0.2)
                        pose[Bone.hides + i] = i < 3 ? lifted * move(hook) * pitch(hides[i].x) : lifted * move(hook) * turn(hides[i].x, Vec(0, 0, 1))
                    }
                }
            } else {
                for k in 0..<3 where phase == .wrecked || phase == .idle && !bodies.isEmpty { pose[Bone.axles + k] = axle(k) }
                if !bodies.isEmpty { pose[Bone.chassis] = tower }
            }
        }
        for b in bodies { pose[b.bone] = b.frame * (b.bone >= Bone.frames && b.bone < Bone.ramp ? move(Vec(0, sillUp, 0)) * tall(b.long) * move(Vec(0, -sillUp, 0)) : tall(b.long)) }
        for i in people.indices { limbs(i) }
    }

    private func limbs(_ i: Int) {
        let p = people[i], n = Bone.people + i * Bone.joints
        guard p.shown > 0.03 else {
            for k in 0..<Bone.joints { pose[n + k] = hidden }
            return
        }
        let build = i >= Bone.crowd ? Build.troll : Build.man
        let m = p.torso, s = simd_length(Vec(m.columns.0.x, m.columns.0.y, m.columns.0.z))
        let side = along(m, Vec(1, 0, 0)) / s, front = along(m, Vec(0, 0, -1)) / s
        pose[n] = m * size(p.shown)
        let nod = p.falling ? 0.4 * sin(since * 7 + p.seed * 9) * (p.down > 0 ? 0 : 1) : phase == .standing ? 0.42 : min(0.7, p.lean * 0.75)
        pose[n + 1] = m * move(Vec(0, build.neck, 0)) * pitch(nod + 0.05 * sin(since * 0.9 + p.seed * 20)) * turn(0.25 * sin(since * 0.6 + p.seed * 30), Vec(0, 1, 0)) * size(p.shown)
        for k in 0..<2 {
            let q: Float = k == 0 ? -1 : 1
            let shoulder = at(m, Vec(q * build.span, build.chest, 0)), hip = at(m, Vec(q * build.wide, build.hip, 0))
            let elbow = bend(shoulder, p.hands[k], build.upper * s, build.fore * s, unit(side * q * 0.8 - front * 0.4 - Vec(0, 0.7, 0)))
            let sole = p.feet[k] + Vec(0, build.ankle * s, 0)
            let knee = bend(hip, sole, build.thigh * s, build.shin * s, unit(front + side * q * 0.25))
            pose[n + 2 + k * 2] = hang(shoulder, elbow.0, -front) * size(s * p.shown)
            pose[n + 3 + k * 2] = hang(elbow.0, elbow.1, -front) * size(s * p.shown)
            pose[n + 6 + k * 2] = hang(hip, knee.0, -front) * size(s * p.shown)
            pose[n + 7 + k * 2] = hang(knee.0, knee.1, -front) * size(s * p.shown)
        }
    }

    private func bend(_ a: Vec, _ goal: Vec, _ one: Float, _ two: Float, _ toward: Vec) -> (Vec, Vec) {
        let way = unit(goal - a), d = max(abs(one - two) + 0.01, min((one + two) * 0.995, simd_distance(a, goal)))
        let c = max(-1, min(1, (one * one + d * d - two * two) / (2 * one * d)))
        var pole = toward - way * simd_dot(toward, way)
        pole = simd_length(pole) < 0.01 ? unit(simd_cross(way, Vec(1, 0, 0))) : unit(pole)
        return (a + way * one * c + pole * one * sqrt(max(0, 1 - c * c)), a + way * d)
    }

    private func commit(_ rain: Float) {
        if last != pose {
            last = pose
            cycle = (cycle + 1) % boneRows
            for i in pose.indices {
                let m = pose[i]
                rows[i * 3] = SIMD4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x)
                rows[i * 3 + 1] = SIMD4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y)
                rows[i * 3 + 2] = SIMD4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)
            }
            let line = slot * boneRows + cycle
            rows.withUnsafeBytes { bones.replace(region: MTLRegionMake2D(0, line, Bone.total * 3, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: Bone.total * 48) }
            let value = NSNumber(value: Float(line))
            for m in materials.joined() { m.setValue(value, forKey: "escRow") }
        }
        let now = SIMD3(charred, rain, blaze)
        guard now != coat else { return }
        coat = now
        for m in materials.joined() {
            m.setValue(NSNumber(value: charred), forKey: "escChar")
            m.setValue(NSNumber(value: rain), forKey: "escWet")
            m.setValue(NSNumber(value: blaze), forKey: "escEmber")
        }
    }

    private func due(_ i: Int, _ rate: Float, _ dt: Float) -> Int {
        debt[i] += rate * dt
        let n = Int(debt[i])
        debt[i] -= Float(n)
        return min(n, 24)
    }

    func spot(_ bone: Int, _ local: Vec) -> Vec? {
        let m = pose[bone]
        return simd_length(m.columns.1) < 0.01 ? nil : out(at(m, local))
    }

    private func perch() -> (bone: Int, local: Vec) {
        for _ in 0..<6 {
            let choice = dice.unit()
            var bone = -1, local = Vec.zero
            if !bodies.isEmpty {
                let b = bodies[min(bodies.count - 1, Int(dice.unit() * Float(bodies.count)))]
                bone = b.bone
                local = b.center + Vec(dice.span(-1, 1) * b.half.x, dice.span(-1, 1) * b.half.y, dice.span(-1, 1) * b.half.z) * 0.92
                if bone >= Bone.frames && bone < Bone.ramp { local.y = sillUp + (local.y - sillUp) / b.long } else { local.y /= b.long }
            } else if gear == .tower && choice < 0.86 {
                let floor = min(2, Int(dice.unit() * 3)), side = min(3, Int(dice.unit() * 4))
                let y = Tower.floors[floor] + dice.span(0, 3.4), h = Tower.half(y)
                bone = Bone.panels + floor * 3 + min(2, side)
                local = side >= 2 ? Vec(dice.span(-0.95, 0.95) * h.x, y, -h.y - 0.3) : Vec((side == 0 ? -1 : 1) * (h.x + 0.22), y, dice.span(-0.95, 0.95) * h.y)
            } else if gear != .tower && choice < 0.72 {
                let half = dice.unit() < 0.5 ? 0 : 1
                bone = Bone.ladder + (gear == .light ? 2 : min(4, Int(dice.unit() * 5))) * 2 + half
                local = Vec(dice.unit() < 0.5 ? -0.23 : 0.23, dice.span(0.1, half == 0 ? 4.6 : 3.8), 0.03)
            }
            if bone < 0 {
                let r = sqrt(dice.unit()) * (gear == .light ? 1.2 : 2.4), a = dice.span(0, 6.283)
                let p = Vec(cos(a) * r, 0, max(2.4, (gear == .tower ? place - 3.4 : foot - 0.9) + sin(a) * r * 0.55))
                return (Bone.fixed, floorAt(p.x, p.z) + Vec(0, 0.04, 0))
            }
            if spot(bone, local) != nil { return (bone, local) }
        }
        return (Bone.fixed, floorAt(dice.span(-1, 1), 3.9))
    }

    private func perched(_ p: (bone: Int, local: Vec)) -> Vec {
        p.bone == Bone.fixed ? out(p.local) : spot(p.bone, p.local) ?? out(Vec(0, 1, 4))
    }

    private func emit(_ w: Escalade.Work, _ dt: Float, _ rain: Float, _ fine: Float, _ air: inout [Mote]) {
        let lod = max(0.3, min(1, fine / 26)), swell = 1 / sqrt(lod)
        if pourClock > 0.28 && pourClock < 1.9 {
            strandClock += dt
            while strandClock > 0.028 {
                strandClock -= 0.028
                strand += 1
                let t = pourClock
                let strength = smooth(0.28, 0.5, t) * (1 - smooth(1.45, 1.9, t))
                for s in 0..<2 {
                    let side: Float = s == 0 ? -1 : 1
                    for k in 0..<3 {
                        let f = Float(k), wave = sin(t * (5 + f * 2.1) + f * 2 + side) * 0.5 + sin(t * (11 + f * 3) + f) * 0.2
                        air.append(Mote(spot: out(Vec(side * 1.32 + (f - 1) * 0.05, crest + 1.02, 2.34)), speed: along(world, Vec(-side * (0.42 + f * 0.17 + wave * 0.1), 0.1 - wave * 0.08, 0.55 + 0.55 * strength + f * 0.12 + wave * 0.08)),
                                        kind: 3, life: 2.2, width: (0.115 - f * 0.02) * (0.35 + 0.65 * strength), tint: Vec(0.010, 0.0082, 0.0072), glow: strength > 0.04 ? 1 : 0,
                                        seed: (Float(strand) * 0.12 + Float(s * 3 + k) * 9).truncatingRemainder(dividingBy: 400) / 57, strand: slot * 100 + s * 10 + k, floor: out(floorAt(0, 4)).y))
                    }
                }
            }
        }
        let lit = pourClock < 100 && pourClock > 1.35 ? Float(w.heat) : 0
        let embers = smoulder > 0 ? min(1, smoulder / 16) * (1 - 0.35 * rain) : 0
        let goal = max(lit, embers * 0.8)
        blaze += (goal - blaze) * min(1, dt * (goal > blaze ? 3.5 : 1.2))
        let large: Float = gear == .tower ? 1.7 : 1.15
        if blaze > 0.02 {
            hearth = out(Vec(0.2, bodies.isEmpty ? crest * 0.45 : 1.8, (gear == .tower ? place + 3.4 : foot + 1.6)))
            for _ in 0..<due(1, 84 * blaze * large * lod, dt) {
                let big = dice.unit(), p = perch()
                var m = Mote(spot: perched(p), speed: breeze * dice.span(0.12, 0.3) + Vec(0, dice.span(0.1, 0.45), 0), kind: 0, life: dice.span(0.55, 1.25), width: (0.13 + 0.55 * big * big) * (0.65 + 0.35 * blaze) * swell,
                             tint: Vec(repeating: dice.span(0.75, 1.1)), glow: dice.span(0.75, 1), seed: dice.unit())
                if p.bone != Bone.fixed {
                    m.host = p.bone
                    m.home = slot
                    m.local = p.local
                }
                air.append(m)
            }
            for _ in 0..<due(2, 22 * blaze * large * lod, dt) {
                air.append(Mote(spot: perched(perch()), speed: breeze * dice.span(0.4, 0.9) + Vec(dice.span(-0.5, 0.5), dice.span(1.2, 3.8), dice.span(-0.5, 0.5)), kind: 1, life: dice.span(0.6, 2.1), width: dice.span(0.016, 0.034) * swell,
                                tint: Vec(2.4, 0.75, 0.14), glow: 1, seed: dice.unit()))
            }
        }
        let smoke = (blaze * (9 + 11 * rain) * large + (pourClock > 1.1 && pourClock < 4.5 ? 14 * rain + 4 : 0)) * lod
        if smoke > 0.1 {
            for _ in 0..<due(4, smoke, dt) {
                let steam = dice.unit() < 0.12 + 0.55 * rain, under = blaze > 0.2 && dice.unit() < 0.4
                air.append(Mote(spot: perched(perch()) + Vec(0, dice.span(0.3, 1), 0), speed: breeze * dice.span(0.25, 0.6) + Vec(dice.span(-0.2, 0.2), dice.span(0.9, 2.2), dice.span(-0.2, 0.2)), kind: 2, life: dice.span(2.6, 5.2),
                                width: dice.span(0.4, 0.95) * swell, tint: steam ? Vec(0.135, 0.155, 0.185) : under ? Vec(0.060, 0.038, 0.026) : Vec(0.024, 0.024, 0.026), glow: steam ? 0.34 : 0.55, seed: dice.unit()))
            }
        }
        if phase == .wrecked && gear == .tower && since > 0.7 && since < 2.4 {
            for _ in 0..<due(3, 40 * (1 - 0.55 * rain) * lod, dt) {
                air.append(Mote(spot: out(floorAt(dice.span(-2.6, 2.6), place + dice.span(-2.6, 4)) + Vec(0, 0.3, 0)), speed: breeze * 0.4 + Vec(dice.span(-1.4, 1.4), dice.span(0.3, 1.5), dice.span(-1.4, 1.4)), kind: 2,
                                life: dice.span(1.8, 4), width: dice.span(0.7, 1.6), tint: Vec(0.062, 0.057, 0.050), glow: 0.5, seed: dice.unit()))
            }
        }
        if gear == .tower && phase == .raising && !jammed && rain < 0.5 {
            for _ in 0..<due(0, 3 * (1 - 2 * rain) * lod, dt) {
                air.append(Mote(spot: out(floorAt(dice.unit() < 0.5 ? -1.7 : 1.7, place + dice.span(-2.5, 3)) + Vec(0, 0.15, 0)), speed: breeze * 0.4 + Vec(0, 0.2, 0), kind: 2, life: 2.4, width: 0.45,
                                tint: Vec(0.075, 0.068, 0.058), glow: 0.22, seed: dice.unit()))
            }
        }
    }
}

final class EscaladeView {
    static var stature: Float = 0.5
    static var land: (Float, Float) -> Float = { Float(Escalade.land(Double($0), Double($1))) }

    private let container = SCNNode()
    private let airNode = SCNNode()
    private let airMaterial = SCNMaterial()
    private var sections: [Section] = []
    private var motes: [Mote] = []
    private var clock: Double?
    private let lamp = LightScale.flame(LightScale.bonfireCandela * 0.12)
    private let lampNode = SCNNode()
    private static let unlit: CGFloat = 0.0001
    private var full: CGFloat = 0
    private var empty = true

    init(root: SCNNode, capacity: Int = 5, staffed: Bool = true) {
        container.name = "Escalade"
        root.addChildNode(container)
        let scans: [Scan] = Scans.shared.has(.oak, .leather, .bark) ? [.oak, .leather, .bark] : []
        let timbers = [false, true].map { fading in
            let timber = SCNMaterial()
            timber.lightingModel = .physicallyBased
            timber.diffuse.contents = NSColor.white
            timber.roughness.contents = 0.8
            timber.metalness.contents = 0.0
            timber.isDoubleSided = true
            timber.shaderModifiers = [.geometry: timberVertex, .surface: timberSurface(!scans.isEmpty, fading: fading)]
            for key in ["escChar", "escWet", "escEmber"] { timber.setValue(NSNumber(value: Float(0)), forKey: key) }
            if fading {
                timber.setValue(NSNumber(value: Float(1)), forKey: "escFade")
                timber.setValue(NSNumber(value: Float(0)), forKey: "escPale")
            }
            FlameField.shared.adopt(timber)
            return timber
        }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: Bone.total * 3, height: max(1, capacity) * boneRows, mipmapped: false)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        let bones = MTLCreateSystemDefaultDevice()!.makeTexture(descriptor: plan)!
        let none = [SIMD4<Float>](repeating: .zero, count: Bone.total * 3 * plan.height)
        none.withUnsafeBytes { bones.replace(region: MTLRegionMake2D(0, 0, plan.width, plan.height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: Bone.total * 48) }
        let shapes = [false, true].map { EscaladeView.carve(coarse: $0, staffed: staffed).build(timbers[0]) }
        for i in 0..<max(1, capacity) { sections.append(Section(container, i, scans, shapes, timbers, bones)) }
        for s in sections { s.staffed = staffed }
        airMaterial.lightingModel = .constant
        airMaterial.diffuse.contents = NSColor.white
        airMaterial.blendMode = .alpha
        airMaterial.isDoubleSided = true
        airMaterial.writesToDepthBuffer = false
        airMaterial.shaderModifiers = [.geometry: airVertex, .fragment: airFragment]
        airNode.name = "Escalade fire and steam"
        airNode.castsShadow = false
        airNode.renderingOrder = 22
        container.addChildNode(airNode)
        full = lamp.intensity
        lamp.intensity = EscaladeView.unlit
        lamp.attenuationEndDistance = 20
        if staffed { lampNode.light = lamp }
        container.addChildNode(lampNode)
        empty = false
        draw()
    }

    static func triangles(staffed: Bool = true) -> (near: Int, far: Int) { (carve(coarse: false, staffed: staffed).indices.count / 3, carve(coarse: true, staffed: staffed).indices.count / 3) }

    func reset() {
        for s in sections { s.clear() }
        motes = []
        clock = nil
        empty = false
        lamp.intensity = EscaladeView.unlit
        draw()
    }

    func rehearse(_ spot: SIMD3<Float>?, fading: Bool = false) {
        sections.first?.rehearse(spot, fading)
        airNode.isHidden = spot == nil
        airNode.simdPosition = spot.map { $0 + SIMD3(0, 40, 0) } ?? .zero
    }

    func pale(_ id: Int, _ amount: Float) { sections.first { $0.id == id }?.pale = min(1, max(0, amount)) }

    func dissolve(_ id: Int) { sections.first { $0.id == id }?.dissolve() }

    func update(_ e: Escalade, time: Double, eye: EscaladeEye? = nil) { update(e.works, rain: e.rain, time: time, eye: eye) }

    func update(_ works: [Escalade.Work], rain: Double, time: Double, eye: EscaladeEye? = nil) {
        guard time.isFinite else { return }
        func work(_ id: Int) -> Escalade.Work? { works.first { $0.id == id } }
        let dt = Float(min(0.1, max(0, time - (clock ?? time))))
        clock = time
        guard dt > 0 else {
            for s in sections { s.glance(eye, 1.0 / 60) }
            return
        }
        let rain = Float(min(1, max(0, rain)))
        for w in works where w.phase != .idle && !sections.contains(where: { $0.id == w.id }) {
            let near = sections.first { s in s.finished > 0 && work(s.id) == nil && s.covers(w.face) }
            guard let s = near ?? sections.first(where: { $0.id == 0 }) ?? sections.filter({ $0.finished > 0 }).max(by: { $0.finished < $1.finished }) else { continue }
            motes.removeAll { $0.host >= 0 && $0.home == s.slot }
            s.assign(w, EscaladeView.land)
        }
        for i in motes.indices {
            motes[i].age += dt
            if motes[i].kind == 3 { motes[i].speed.y -= gravity * dt }
            if motes[i].kind == 2 { motes[i].speed.y *= 1 - 0.35 * dt }
            if motes[i].host >= 0 {
                motes[i].drift += motes[i].speed * dt
                if let p = sections[motes[i].home].spot(motes[i].host, motes[i].local) { motes[i].spot = p + motes[i].drift } else { motes[i].host = -1 }
            } else {
                motes[i].spot += motes[i].speed * dt
            }
        }
        motes.removeAll { $0.age >= $0.life || ($0.kind == 3 && $0.spot.y < $0.floor) }
        for s in sections { s.update(work(s.id), dt, rain, eye, &motes) }
        if motes.count > 900 { motes.removeFirst(motes.count - 900) }
        if let hot = sections.max(by: { $0.blaze < $1.blaze }) {
            let t = Float(time.truncatingRemainder(dividingBy: 3600))
            let beat = 0.82 + 0.10 * sin(t * 8.3) * sin(t * 5.1) + 0.08 * sin(t * 13.7 + 1)
            lamp.intensity = max(EscaladeView.unlit, full * CGFloat(hot.blaze * beat))
            if hot.blaze > 0.02 { lampNode.simdPosition = hot.hearth + Vec(0.12 * sin(t * 6.1), 0.15 * sin(t * 7.7), 0) }
        }
        draw()
    }

    private func draw() {
        if motes.isEmpty && empty { return }
        empty = motes.isEmpty
        var points: [Vec] = [], normals: [Vec] = []
        var colors: [SIMD4<Float>] = []
        var corners: [SIMD2<Float>] = [], kinds: [SIMD2<Float>] = []
        var indices: [UInt16] = []
        for kind in [3, 2, 1, 0] {
            var next: [Int: (Vec, Float)] = [:]
            for m in (kind == 3 ? motes.reversed() : motes) where m.kind == kind {
                let t = m.age / m.life
                var width = m.width, glow = m.glow, stretch = Vec.zero, middle = m.spot
                switch kind {
                case 0:
                    width *= 0.55 + 0.6 * smooth(0, 0.35, t)
                    glow *= smooth(0, 0.15, t) * (1 - smooth(0.45, 1, t))
                    let bent = m.speed * Vec(1, 0, 1) * 1.6
                    stretch = (Vec(0.12, 1.75, 0) + bent) * width
                    middle += Vec(0, width * 1.5, 0) + bent * width * 0.9
                case 1:
                    glow *= 1 - t
                    stretch = m.speed * 0.03
                case 2:
                    width *= 0.7 + 2.3 * t
                    glow *= smooth(0, 0.18, t) * (1 - t) * (1 - t) * 1.4
                default:
                    if m.strand < 0 { stretch = m.speed * 0.02 + Vec(0, 0.02, 0) }
                }
                if kind == 3 && m.strand >= 0 {
                    width *= 1 / (1 + 0.55 * m.age)
                    defer { next[m.strand] = (m.spot, width) }
                    guard let from = next[m.strand], simd_distance(from.0, m.spot) < 0.9, glow > 0 else { continue }
                    let d = m.spot - from.0
                    middle = from.0 + d * 0.5
                    stretch = d * 0.53
                }
                let first = UInt16(points.count)
                for c in [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)] {
                    points.append(middle)
                    normals.append(stretch)
                    colors.append(SIMD4(m.tint, glow))
                    corners.append(c)
                    kinds.append(SIMD2(Float(kind) + min(0.99, width / 8), m.seed))
                }
                indices += [first, first + 1, first + 2, first, first + 2, first + 3]
            }
        }
        if points.isEmpty {
            points = [Vec](repeating: Vec(0, -40, 0), count: 3)
            normals = points
            colors = [SIMD4<Float>](repeating: .zero, count: 3)
            corners = [SIMD2<Float>](repeating: .zero, count: 3)
            kinds = corners
            indices = [0, 1, 2]
        }
        func source<T>(_ values: [T], _ semantic: SCNGeometrySource.Semantic, _ count: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: values.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: semantic, vectorCount: values.count,
                              usesFloatComponents: true, componentsPerVector: count, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let g = SCNGeometry(sources: [source(points, .vertex, 3), source(normals, .normal, 3), source(colors, .color, 4), source(corners, .texcoord, 2), source(kinds, .texcoord, 2)],
                            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        g.materials = [airMaterial]
        let low = points.reduce(points[0]) { simd_min($0, $1) } - 4, high = points.reduce(points[0]) { simd_max($0, $1) } + 4
        g.boundingBox = (SCNVector3(low), SCNVector3(high))
        airNode.geometry = g
        airNode.isHidden = empty
    }

    private static func carve(coarse: Bool, staffed: Bool) -> Mesh {
        let m = Mesh(coarse: coarse)
        if staffed {
            m.fast = true
            cauldrons(m)
            m.fast = false
        }
        for i in 0..<(staffed ? Bone.ladders : Bone.ladders - 1) { ladder(m, i, staffed ? 0 : [-0.28, 0.1, -0.1, 0.2][i]) }
        for i in 0..<3 {
            m.bone = Bone.poles + i
            m.tube(Vec(0, 0, -0.9), Vec(0, 0, 2.15), 0.034, 0.028, Mesh.pale)
            for s: Float in [-1, 1] { m.tube(Vec(0, 0, 2.05), Vec(s * 0.17, 0.02, 2.42), 0.024, 0.014, Mesh.iron, .iron, 5) }
            m.lash(Vec(0, 0, 2.02), Vec(0, 0, 1), 0.043)
        }
        rake(m, staffed)
        guard staffed else {
            m.settle()
            return m
        }
        tower(m)
        m.fast = true
        for i in 0..<Bone.crowd { orc(m, i) }
        for i in 0..<Bone.trolls { troll(m, i) }
        m.settle()
        return m
    }

    private static func cauldrons(_ m: Mesh) {
        for s: Float in [-1, 1] {
            let c = Vec(s * 1.32, 0, 0)
            m.bone = Bone.fixed
            for (dx, dz): (Float, Float) in [(-0.36, -0.42), (0.36, -0.42), (-0.36, 0.2), (0.36, 0.2)] {
                m.tube(c + Vec(dx * 1.05, 8.0, 1.9 + dz), c + Vec(dx, 9.04, 1.9), 0.03, 0.024, Mesh.iron, .iron, 6)
            }
            for dx: Float in [-0.36, 0.36] { m.beam(c + Vec(dx * 1.05, 8.32, 1.45), c + Vec(dx * 1.05, 8.32, 2.14), 0.07, 0.07, Mesh.oak) }
            m.bone = Bone.cauldrons
            m.tube(c + Vec(-0.4, 0, 0), c + Vec(0.4, 0, 0), 0.022, 0.022, Mesh.iron, .iron, 6)
            let rings: [(Float, Float)] = [(-0.36, 0.08), (-0.335, 0.15), (-0.28, 0.215), (-0.17, 0.275), (-0.05, 0.292), (0.05, 0.272), (0.1, 0.25), (0.13, 0.295), (0.165, 0.3)]
            m.loft(rings.map { (c + Vec(0, $0.0, 0), $0.1, $0.1) }, Mesh.iron * 0.8, .iron, 16)
            m.tube(c + Vec(0, 0.155, 0), c + Vec(0, 0.17, 0), 0.262, 0.262, Vec(0.01, 0.008, 0.007), .hide, 14)
            m.beam(c + Vec(0, 0.13, 0.24), c + Vec(0, 0.17, 0.42), 0.15, 0.03, Mesh.iron, .iron, facing: Vec(0, 1, 0))
        }
    }

    private static func ladder(_ m: Mesh, _ i: Int, _ tip: Float) {
        for half in 0..<2 {
            m.bone = Bone.ladder + i * 2 + half
            let base: Float = half == 0 ? 0 : -0.4, top: Float = half == 0 ? 4.9 : 4.55 + tip
            for s: Float in [-1, 1] {
                let x = s * (half == 0 ? 0.245 : 0.19)
                m.log(Vec(x, base, 0), Vec(x * 0.96 + m.dice.span(-0.015, 0.015), top, 0), half == 0 ? 0.056 : 0.047, half == 0 ? 0.046 : 0.038, Mesh.raw * 1.15)
                if half == 0 {
                    m.lash(Vec(x, 0, 0), Vec(1, 0, 0), 0.2)
                    m.tube(Vec(x, -0.1, 0), Vec(x, 0.2, 0), 0.05, 0.062, Mesh.iron, .iron, 8)
                } else {
                    let t = Vec(x * 0.96, 4.35 + tip, 0)
                    m.tube(t + Vec(0, -0.25, -0.03), t + Vec(0, 0.3, -0.06), 0.05, 0.034, Mesh.iron, .iron, 7)
                    var a = t + Vec(0, 0.28, -0.06)
                    for k in 1...5 {
                        let w = Float(k) / 5 * 2.5
                        let b = t + Vec(0, 0.28 + 0.16 * sin(w), -0.06 - 0.2 * (1 - cos(w)))
                        m.tube(a, b, 0.034 - Float(k - 1) * 0.005, 0.034 - Float(k) * 0.005, Mesh.iron, .iron, 6, caps: k == 5)
                        a = b
                    }
                    m.lash(Vec(x * 1.1, -0.22, 0), Vec(0, 1, 0), 0.085)
                    m.lash(Vec(x * 1.1, 0.12, 0), Vec(0, 1, 0), 0.083)
                }
            }
            let wide: Float = half == 0 ? 0.33 : 0.27
            for k in 0..<17 {
                let y = 0.15 + Float(k) * rungGap - (half == 1 ? 4.6 - rungGap * 15 : 0)
                if y < base + 0.05 || y > top - 0.15 || half == 1 && y < 0.1 { continue }
                m.tube(Vec(-wide, y + m.dice.span(-0.012, 0.012), 0.02), Vec(wide, y + m.dice.span(-0.012, 0.012), 0.02), 0.024, 0.021, Mesh.oak * 1.25, .wood, 6)
                if k % 2 == 0 { for s: Float in [-1, 1] { m.lash(Vec(s * (half == 0 ? 0.243 : 0.187), y, 0), Vec(0, 1, 0), 0.062) } }
            }
        }
    }

    private static func rake(_ m: Mesh, _ staffed: Bool) {
        m.bone = Bone.sill
        m.log(Vec(-3.0, 0, 0), Vec(3.0, 0, 0), 0.19, 0.16)
        for s: Float in [-1, 1] {
            m.log(Vec(s * 2.4, 0.5, 0.18), Vec(s * 2.45, -0.7, 0.24), 0.06, 0.02, sharp: true)
            m.log(Vec(s * 0.5, 0.45, -0.2), Vec(s * 0.52, -0.7, -0.22), 0.06, 0.02, sharp: true)
        }
        m.tube(Vec(-0.1, 0.12, 0.36), Vec(0.1, 0.12, 0.36), 0.13, 0.13, Mesh.oak, .wood, 12)
        for s: Float in [-1, 1] { m.beam(Vec(s * 0.12, -0.05, 0.1), Vec(s * 0.12, 0.2, 0.42), 0.04, 0.16, Mesh.iron, .iron, facing: Vec(0, 1, 0)) }
        m.bone = Bone.shear
        for s: Float in [-1, 1] {
            m.log(Vec(s * 2.85, 0, 0), Vec(s * 2.6, 4.75, 0), 0.13, 0.09, sharp: true)
            m.log(Vec(s * 2.84, 0.1, 0), Vec(s * 1.5, 4.2, 0.02), 0.07, 0.055)
            for y: Float in [4.2, 4.38] { m.lash(Vec(s * 2.63, y, 0), Vec(0, 1, 0), 0.13) }
        }
        m.log(Vec(-2.95, 4.3, 0), Vec(2.95, 4.3, 0), 0.115, 0.1)
        for i in 0..<(staffed ? Bone.ladders : Bone.ladders - 1) {
            let x = staffed ? Float(i - 2) * 0.98 : 0
            if !staffed { m.bone = Bone.pulleys[i] }
            m.tube(Vec(x - 0.05, 4.3, 0), Vec(x + 0.05, 4.3, 0), 0.16, 0.16, Mesh.oak, .wood, 12)
        }
        if staffed {
            m.bone = Bone.trestle
            for s: Float in [-1, 1] {
                m.log(Vec(s * 1.0, -0.3, 0.75), Vec(s * 1.0, 1.0, -0.12), 0.085, 0.07)
                m.log(Vec(s * 1.0, -0.3, -0.75), Vec(s * 1.0, 1.0, 0.12), 0.085, 0.07)
                m.log(Vec(s * 1.0, 0.12, -1.0), Vec(s * 1.0, 0.12, 1.0), 0.08, 0.08)
                m.lash(Vec(s * 1.0, 0.8, 0), Vec(0, 1, 0), 0.13)
                m.log(Vec(s * 1.0, 0.35, 0.95), Vec(s * 1.02, -0.7, 1.05), 0.055, 0.02, sharp: true)
            }
            m.log(Vec(-1.15, 0.12, -0.7), Vec(1.15, 0.12, -0.7), 0.075, 0.075)
            m.log(Vec(-1.15, 0.12, 0.7), Vec(1.15, 0.12, 0.7), 0.075, 0.075)
            m.bone = Bone.drum
            m.log(Vec(-1.35, 0, 0), Vec(1.35, 0, 0), 0.12, 0.12)
            for k in -7...7 { m.tube(Vec(Float(k) * 0.055 - 0.026, 0, 0), Vec(Float(k) * 0.055 + 0.026, 0, 0), 0.158, 0.158, Mesh.rope, .rope, 12) }
            for s: Float in [-1, 1] {
                for k in 0..<3 {
                    let w = Float(k) * 1.2, d = Vec(0, cos(w), sin(w)) * 0.58
                    m.tube(Vec(s * (1.2 + 0.05 * Float(k)), 0, 0) - d, Vec(s * (1.2 + 0.05 * Float(k)), 0, 0) + d, 0.032, 0.028, Mesh.pale)
                }
            }
        }
        for k in 0..<7 {
            m.bone = Bone.haul + k
            m.tube(Vec(0, 0, 0), Vec(0, 1, 0), k < 2 ? 0.034 : 0.024, k < 2 ? 0.034 : 0.024, Mesh.rope, .rope, 6, caps: false)
        }
        for k in 0..<(staffed ? 2 : 0) {
            m.bone = Bone.hooks + k
            m.tube(Vec(0, -0.32, 0), Vec(0, 0.02, 0), 0.026, 0.03, Mesh.iron, .iron, 7)
            for c in 0..<4 {
                let w = Float(c) * .pi / 2 + 0.4, o = Vec(cos(w), 0, sin(w))
                m.tube(Vec(0, 0, 0), o * 0.13 + Vec(0, 0.05, 0), 0.022, 0.018, Mesh.iron, .iron, 6)
                m.tube(o * 0.13 + Vec(0, 0.05, 0), o * 0.2 + Vec(0, -0.13, 0), 0.018, 0.005, Mesh.iron, .iron, 6)
            }
        }
    }

    private static func tower(_ m: Mesh) {
        let f = Tower.floors
        func h(_ y: Float) -> SIMD2<Float> { Tower.half(y) }
        m.bone = Bone.chassis
        for s: Float in [-1, 1] {
            m.log(Vec(s * 1.5, 1.25, -3.3), Vec(s * 1.5, 1.25, 5.0), 0.25, 0.2)
            m.log(Vec(s * 2.62, 0.60, -3.4), Vec(s * 2.62, 0.60, 3.4), 0.055, 0.05)
            for z: Float in [-3.1, 3.1] {
                m.log(Vec(s * 1.4, 1.0, z), Vec(s * 2.85, 0.98, z), 0.09, 0.08)
                m.log(Vec(s * 2.62, 1.12, z + 0.1), Vec(s * 2.62, 0.48, z + 0.1), 0.05, 0.045)
                m.lash(Vec(s * 2.62, 0.60, z + 0.05), Vec(0, 1, 0), 0.075)
            }
            for z: Float in [-2.1, 0, 2.1] {
                m.beam(Vec(s * 1.5, 1.4, z), Vec(s * 1.5, 0.82, z), 0.34, 0.42, Mesh.iron, .iron)
                m.lash(Vec(s * 1.5, 1.25, z + 0.75), Vec(0, 0, 1), 0.27)
            }
        }
        for z: Float in [-3.0, -1.05, 1.05, 3.0] { m.log(Vec(-2.35, 1.55, z), Vec(2.35, 1.55, z), 0.17, 0.15) }
        m.log(Vec(-2.6, 1.72, 4.85), Vec(2.6, 1.72, 4.85), 0.15, 0.13)
        m.log(Vec(-1.9, 0.62, 4.9), Vec(1.9, 0.62, 4.9), 0.06, 0.055)
        for s: Float in [-1, 1] { m.log(Vec(s * 1.5, 1.2, 4.82), Vec(s * 1.5, 0.5, 4.82), 0.06, 0.055) }
        for s: Float in [-1, 1] { for k in 0..<2 { m.lash(Vec(s * 1.5, 1.45, 4.75 + Float(k) * 0.18), Vec(0, 1, 0), 0.24) } }
        for level in 0..<4 {
            m.bone = Bone.frames + level
            let a = f[level], b: Float = level < 3 ? f[level + 1] : 16.2
            let p = h(a), q = h(b)
            for s: Float in [-1, 1] {
                for t: Float in [-1, 1] {
                    let top = level == 3 ? b + m.dice.span(0.5, 1.7) : b + 0.35, r: Float = 0.235 - 0.03 * Float(level), e = h(top)
                    m.log(Vec(s * p.x, a - 0.25, t * p.y), Vec(s * e.x, top, t * e.y), r, r - 0.03, sharp: level == 3)
                    for y in [a + 0.1, a + 0.3] { m.lash(Vec(s * h(y).x, y, t * h(y).y), Vec(0, 1, 0), r + 0.055) }
                    if level > 0 { m.tube(Vec(s * h(a - 0.15).x, a - 0.2, t * h(a - 0.15).y), Vec(s * h(a).x, a - 0.08, t * h(a).y), r + 0.05, r + 0.05, Mesh.iron, .iron, 9) }
                }
                m.log(Vec(s * (p.x + 0.12), a, -p.y - 0.55), Vec(s * (p.x + 0.12), a, p.y + 0.6), 0.14, 0.12)
                if level < 3 {
                    m.log(Vec(s * (p.x - 0.1), a + 0.2, p.y - 0.1), Vec(s * (q.x - 0.1), b - 0.2, -q.y + 0.1), 0.095, 0.08)
                    m.log(Vec(s * (p.x - 0.18), a + 0.2, -p.y + 0.1), Vec(s * (q.x - 0.18), b - 0.2, q.y - 0.1), 0.095, 0.08)
                    let c = Vec(s * ((p.x + q.x) * 0.5 - 0.14), (a + b) * 0.5, 0)
                    m.lash(c, Vec(0, 1, 0), 0.16)
                    m.log(Vec(s * p.x, a + 1.5, p.y), Vec(s * q.x * 0.1, b - 0.1, q.y), 0.075, 0.065)
                } else {
                    m.log(Vec(s * h(a + 1.1).x, a + 1.1, -h(a + 1.1).y - 0.3), Vec(s * h(a + 1.1).x, a + 1.1, h(a + 1.1).y + 0.3), 0.08, 0.07)
                    m.log(Vec(s * h(b - 0.2).x, b - 0.2, -q.y - 0.4), Vec(s * h(b - 0.2).x, b - 0.2, q.y + 0.4), 0.1, 0.09)
                }
            }
            for t: Float in [-1, 1] { m.log(Vec(-p.x - 0.6, a - 0.02, t * (p.y + 0.1)), Vec(p.x + 0.6, a - 0.02, t * (p.y + 0.1)), 0.14, 0.12) }
            let boards = 13
            for k in 0..<boards {
                let z = -p.y + 0.12 + (Float(k) + 0.5) * (2 * p.y - 0.95) / Float(boards)
                m.beam(Vec(-p.x + m.dice.span(-0.12, 0.05), a + 0.13, z), Vec(p.x + m.dice.span(-0.05, 0.12), a + 0.13 + m.dice.span(-0.012, 0.012), z), 0.075, 0.295 * p.y / 2.4, Mesh.oak * m.dice.span(0.9, 1.3), facing: Vec(0, 1, 0))
            }
        }
        m.bone = Bone.frames + 3
        for (k, tip) in Tower.tips.enumerated() {
            let s: Float = k == 0 ? -1 : 1
            m.log(Vec(s * 1.35, 12.75, 1.5), tip + Vec(s * 0.08, 0.25, -0.35), 0.15, 0.09, sharp: true)
            m.log(Vec(s * h(12.8).x, 12.8, -h(12.8).y), Vec(s * 1.12, 14.35, -3.1), 0.085, 0.07)
            m.tube(tip + Vec(-0.05, 0.05, 0), tip + Vec(0.05, 0.05, 0), 0.17, 0.17, Mesh.oak, .wood, 14)
            for o: Float in [-0.09, 0.09] { m.beam(tip + Vec(o, 0.35, 0.02), tip + Vec(o, -0.1, 0), 0.03, 0.14, Mesh.iron, .iron) }
            m.tube(tip + Vec(0, 0.05, 0.17), Vec(s * 0.75, 13.55, 0.85), 0.024, 0.024, Mesh.rope, .rope, 6, caps: false)
        }
        m.log(Vec(0, 16.9, -2.5), Vec(0, 16.9, 2.5), 0.11, 0.09)
        for z: Float in [-1.55, 0, 1.55] { for s: Float in [-1, 1] { m.log(Vec(s * 1.5, 15.9, z), Vec(s * -0.12, 17.05, z), 0.07, 0.06) } }
        for s: Float in [-1, 1] { m.log(Vec(s * 1.1, 12.7, 0.9), Vec(s * 1.1, 13.85, 0.9), 0.09, 0.08) }
        func steps(_ x: Float, _ z0: Float, _ z1: Float, _ y0: Float, _ y1: Float) {
            for s: Float in [-1, 1] { m.log(Vec(x + s * 0.27, y0, z0), Vec(x + s * 0.25, y1, z1), 0.05, 0.042) }
            let n = Int((y1 - y0) / rungGap)
            for k in 0..<n {
                let t = (Float(k) * rungGap + 0.02) / (y1 - y0), p = Vec(x, y0, z0) + (Vec(x, y1, z1) - Vec(x, y0, z0)) * t
                m.tube(p + Vec(-0.34, 0, 0), p + Vec(0.34, 0, 0), 0.026, 0.023, Mesh.oak * 1.25, .wood, 6)
            }
        }
        m.bone = Bone.frames
        steps(-0.75, 2.95, 2.35, 0.35, 5.95)
        m.bone = Bone.frames + 1
        steps(0.75, 2.3, 1.75, 5.26, 9.75)
        for level in 0..<3 {
            let a = f[level], b = f[level + 1]
            for (n, s): (Int, Float) in [(0, -1), (1, 1)] {
                m.bone = Bone.panels + level * 3 + n
                let count = 9
                for k in 0..<count {
                    if (level * 5 + n * 3 + k * 7) % 13 == 4 { continue }
                    let u = -1 + (Float(k) + 0.5) * 2 / Float(count)
                    let low = a - 0.25 + m.dice.span(-0.2, 0.25), high = b - 0.35 + m.dice.span(-0.45, 0.3)
                    let p = h(low), q = h(high)
                    m.beam(Vec(s * (p.x + 0.3), low, u * p.y * 0.96), Vec(s * (q.x + 0.3), high, u * q.y * 0.96 + m.dice.span(-0.03, 0.03)), 0.10, 0.44 * p.y / 2.4, k % 3 == 0 ? Mesh.oak * 0.8 : Mesh.oak * 1.15, facing: Vec(0, 0, 1))
                }
                for y in [a + 0.75, b - 0.9] { m.log(Vec(s * (h(y).x + 0.42), y, -h(y).y * 1.02), Vec(s * (h(y).x + 0.42), y + m.dice.span(-0.06, 0.06), h(y).y * 1.02), 0.062, 0.055) }
            }
            m.bone = Bone.panels + level * 3 + 2
            if level == 2 {
                for s: Float in [-1, 1] {
                    for k in 0..<2 {
                        let x = s * (1.42 + Float(k) * 0.27)
                        m.log(Vec(x, a - 0.2, -h(a).y - 0.2), Vec(x * 0.9, b - 0.3 + m.dice.span(-0.2, 0.2), -h(b).y - 0.2), 0.13, 0.11, sharp: true)
                    }
                }
            } else {
                for k in 0..<13 {
                    let u = -1 + (Float(k) + 0.5) * 2 / 13
                    let top = b - 0.2 + m.dice.span(-0.35, 0.3)
                    m.log(Vec(u * h(a).x, a - 0.25, -h(a).y - 0.2), Vec(u * h(top).x, top, -h(top).y - 0.2), 0.155, 0.125, sharp: true)
                }
                for y in [a + 0.8, b - 0.8] { m.beam(Vec(-h(y).x * 1.05, y, -h(y).y - 0.36), Vec(h(y).x * 1.05, y, -h(y).y - 0.36), 0.03, 0.12, Mesh.iron, .iron, facing: Vec(0, 1, 0)) }
            }
        }
        for (n, s): (Int, Float) in [(0, -1), (1, 1)] {
            m.bone = Bone.panels + 9 + n
            for row in 0..<5 {
                for k in 0..<7 {
                    let z = -2.4 + Float(k) * 0.78 + (row % 2 == 0 ? 0 : 0.22), x = Float(row) * 0.36
                    let inner = Vec(s * (0.02 + x), 17.13 - x * 0.72 + 0.05, z), outer = Vec(s * (0.5 + x), 17.13 - x * 0.72 - 0.36 + m.dice.span(-0.03, 0.03), z)
                    m.beam(inner, outer, 0.74, 0.045, Mesh.oak * m.dice.span(0.65, 1.15), .wood, facing: Vec(s * 0.6, 1, 0))
                }
            }
        }
        m.bone = Bone.ramp
        for s: Float in [-1, 1] {
            m.log(Vec(s * 0.98, -0.1, -0.1), Vec(s * 0.98, bridgeLong + 0.1, -0.1), 0.13, 0.11)
            m.log(Vec(s * 0.3, 0, -0.1), Vec(s * 0.3, bridgeLong - 0.1, -0.1), 0.1, 0.09)
            for k in 0..<2 {
                let x = s * (0.28 + Float(k) * 0.62)
                m.tube(Vec(x, bridgeLong - 0.25, -0.02), Vec(x, bridgeLong + 0.28, -0.02), 0.055, 0.045, Mesh.iron, .iron, 7)
                m.tube(Vec(x, bridgeLong + 0.27, -0.02), Vec(x, bridgeLong + 0.45, -0.34), 0.045, 0.008, Mesh.iron, .iron, 7)
            }
            m.tube(Vec(s * 1.12, bridgeLong - 0.45, 0.0), Vec(s * 1.12, bridgeLong - 0.45, 0.18), 0.06, 0.05, Mesh.iron, .iron, 8)
        }
        for k in 0..<17 {
            let y = 0.14 + Float(k) * 0.284
            m.beam(Vec(-1.16 + m.dice.span(-0.08, 0.04), y, 0.035), Vec(1.16 + m.dice.span(-0.04, 0.08), y + m.dice.span(-0.01, 0.01), 0.035), 0.265, 0.075, Mesh.oak * m.dice.span(0.9, 1.35), facing: Vec(0, 0, 1))
            if k % 4 == 2 { m.beam(Vec(-1.05, y, 0.09), Vec(1.05, y, 0.09), 0.055, 0.045, Mesh.pale) }
        }
        for k in 0..<3 {
            m.bone = Bone.axles + k
            m.log(Vec(-2.35, 0, 0), Vec(2.35, 0, 0), 0.17, 0.17)
            for s: Float in [-1, 1] { m.disc(Vec(s * 2.05, 0, 0), 1.0, 0.36) }
        }
        for k in 0..<2 {
            m.bone = Bone.ropes + k
            m.tube(Vec(0, 0, 0), Vec(0, 1, 0), 0.034, 0.034, Mesh.rope, .rope, 6, caps: false)
        }
        m.bone = Bone.winder
        m.log(Vec(-1.3, 0, 0), Vec(1.3, 0, 0), 0.13, 0.13)
        for s: Float in [-1, 1] {
            for k in -3...3 { m.tube(Vec(s * 0.75 + Float(k) * 0.06 - 0.028, 0, 0), Vec(s * 0.75 + Float(k) * 0.06 + 0.028, 0, 0), 0.17, 0.17, Mesh.rope, .rope, 12) }
            for k in 0..<2 { let d = Vec(0, k == 0 ? 0.55 : 0, k == 0 ? 0 : 0.55); m.tube(Vec(s * 1.22, 0, 0) - d, Vec(s * 1.22, 0, 0) + d, 0.03, 0.028, Mesh.pale) }
        }
        for k in 0..<4 {
            m.bone = Bone.hides + k
            let tone = Mesh.hide * m.dice.span(0.8, 1.3)
            if k < 3 { m.sheet(.zero, [1.95, 1.62, 1.35][k], [3.3, 2.5, 2.2][k], Vec(0, 0, -1), tone) } else { m.sheet(.zero, 1.5, 2.3, Vec(1, 0, 0), tone) }
        }
    }

    private static func orc(_ m: Mesh, _ i: Int) {
        let n = Bone.people + i * Bone.joints
        let skin = [Vec(0.098, 0.092, 0.066), Vec(0.122, 0.103, 0.080), Vec(0.074, 0.078, 0.062), Vec(0.130, 0.112, 0.092), Vec(0.088, 0.074, 0.058)][i % 5] * m.dice.span(0.85, 1.15)
        let cloth = [Vec(0.062, 0.050, 0.038), Mesh.cloth, Vec(0.050, 0.047, 0.043), Vec(0.078, 0.058, 0.042)][i % 4] * m.dice.span(0.8, 1.2)
        let leather = Vec(0.056, 0.036, 0.024) * m.dice.span(0.8, 1.4), steel = Vec(0.105, 0.098, 0.090) * m.dice.span(0.8, 1.2)
        let mail = i % 3 == 0, wide = m.dice.span(0.95, 1.12)
        m.bone = n
        m.loft([(Vec(0, 0.70, 0.01), 0.235, 0.20), (Vec(0, 0.84, 0.01), 0.20, 0.165), (Vec(0, 0.97, 0), 0.168 * wide, 0.132), (Vec(0, 1.10, -0.005), 0.182 * wide, 0.142), (Vec(0, 1.25, -0.01), 0.212 * wide, 0.155),
                (Vec(0, 1.37, 0), 0.218 * wide, 0.140), (Vec(0, 1.45, 0.01), 0.150, 0.105), (Vec(0, 1.52, 0), 0.075, 0.075)], mail ? steel : cloth, mail ? .iron : .cloth, 12)
        m.loft([(Vec(0, 0.955, 0), 0.182 * wide, 0.147), (Vec(0, 1.0, 0), 0.186 * wide, 0.15), (Vec(0, 1.035, 0), 0.182 * wide, 0.147)], leather, .hide, 12)
        m.loft([(Vec(0, 1.36, 0.0), 0.235 * wide, 0.165), (Vec(0, 1.44, 0.01), 0.20, 0.14), (Vec(0, 1.50, 0.01), 0.11, 0.105)], leather * 0.8, .hide, 12)
        m.beam(Vec(0.19, 1.42, 0.13), Vec(-0.17, 0.98, 0.15), 0.05, 0.02, leather, .hide)
        if i % 2 == 0 {
            m.loft([(Vec(0, 1.05, 0.22), 0.28, 0.02), (Vec(0, 1.18, 0.235), 0.33, 0.035), (Vec(0, 1.32, 0.23), 0.27, 0.025)], Mesh.oak * 0.7, .wood, 12)
            m.tube(Vec(0, 1.19, 0.25), Vec(0, 1.19, 0.31), 0.08, 0.04, steel, .iron, 9)
        } else {
            m.beam(Vec(0.22, 1.50, 0.17), Vec(-0.16, 0.72, 0.20), 0.05, 0.022, steel * 0.8, .iron)
            m.tube(Vec(0.22, 1.50, 0.17), Vec(0.29, 1.65, 0.16), 0.02, 0.018, leather, .hide, 6)
        }
        m.bone = n + 1
        m.loft([(Vec(0, -0.04, 0.0), 0.062, 0.064), (Vec(0, 0.03, -0.012), 0.066, 0.075), (Vec(0, 0.075, -0.028), 0.077, 0.096), (Vec(0, 0.12, -0.022), 0.083, 0.104), (Vec(0, 0.17, -0.012), 0.086, 0.103), (Vec(0, 0.225, 0), 0.075, 0.09), (Vec(0, 0.265, 0.005), 0.035, 0.045)], skin, .flesh, 12)
        m.loft([(Vec(0, 0.095, -0.12), 0.012, 0.016), (Vec(0, 0.12, -0.127), 0.02, 0.02), (Vec(0, 0.16, -0.112), 0.011, 0.012)], skin * 0.95, .flesh, 6)
        for s: Float in [-1, 1] { m.tube(Vec(s * 0.075, 0.15, 0), Vec(s * 0.135, 0.185, 0.03), 0.026, 0.006, skin, .flesh, 6) }
        if i % 4 != 3 {
            let cap = i % 2 == 0 ? steel : leather, kind: Skin = i % 2 == 0 ? .iron : .hide
            m.loft([(Vec(0, 0.165, 0), 0.105, 0.122), (Vec(0, 0.185, 0), 0.098, 0.114), (Vec(0, 0.235, 0.004), 0.086, 0.10), (Vec(0, 0.28, 0.008), 0.055, 0.064), (Vec(0, 0.305, 0.01), 0.018, 0.02)], cap, kind, 12)
            if kind == .iron { m.beam(Vec(0, 0.19, -0.117), Vec(0, 0.09, -0.135), 0.022, 0.012, cap, .iron) }
            m.loft([(Vec(0, -0.03, 0.03), 0.085, 0.082), (Vec(0, 0.08, 0.036), 0.094, 0.085), (Vec(0, 0.18, 0.02), 0.096, 0.108)], leather * 0.9, .hide, 10)
        }
        for k in 0..<2 {
            let s: Float = k == 0 ? -1 : 1
            m.bone = n + 2 + k * 2
            m.loft([(Vec(0, 0.055, 0), 0.05, 0.055), (Vec(0, 0.02, 0), 0.075, 0.078), (Vec(0, -0.08, 0), 0.066, 0.068), (Vec(0, -0.18, 0), 0.054, 0.056), (Vec(0, -0.31, 0), 0.046, 0.046)], mail ? steel : cloth * 0.9, mail ? .iron : .cloth, 9)
            m.loft([(Vec(s * 0.02, 0.085, 0), 0.05, 0.06), (Vec(s * 0.03, 0.04, 0), 0.10, 0.10), (Vec(s * 0.035, -0.045, 0), 0.098, 0.098)], i % 3 == 1 ? steel : leather, i % 3 == 1 ? .iron : .hide, 9)
            m.bone = n + 3 + k * 2
            m.loft([(Vec(0, 0.03, 0), 0.044, 0.046), (Vec(0, -0.06, 0), 0.050, 0.050), (Vec(0, -0.17, 0), 0.040, 0.042), (Vec(0, -0.235, 0), 0.031, 0.035)], leather, .hide, 9)
            m.loft([(Vec(0, -0.225, 0), 0.027, 0.032), (Vec(0, -0.27, 0), 0.036, 0.042), (Vec(0, -0.32, -0.008), 0.034, 0.044), (Vec(0, -0.365, -0.028), 0.024, 0.030)], skin, .flesh, 8)
            m.tube(Vec(-s * 0.026, -0.265, -0.02), Vec(-s * 0.03, -0.325, -0.05), 0.014, 0.011, skin, .flesh, 5)
            m.bone = n + 6 + k * 2
            m.loft([(Vec(0, 0.06, 0), 0.085, 0.10), (Vec(0, -0.06, 0), 0.096, 0.106), (Vec(0, -0.24, 0), 0.077, 0.084), (Vec(0, -0.42, 0), 0.058, 0.062), (Vec(0, -0.47, 0), 0.052, 0.056)], cloth * 0.75, .cloth, 9)
            m.bone = n + 7 + k * 2
            m.loft([(Vec(0, 0.03, 0), 0.054, 0.058), (Vec(0, -0.10, 0.012), 0.059, 0.066), (Vec(0, -0.24, 0.008), 0.046, 0.05), (Vec(0, -0.36, 0), 0.040, 0.044), (Vec(0, -0.42, 0), 0.044, 0.052)], leather * 0.8, .hide, 9)
            m.loft([(Vec(0, -0.505, -0.045), 0.046, 0.128), (Vec(0, -0.475, -0.045), 0.05, 0.132), (Vec(0, -0.435, -0.022), 0.044, 0.09), (Vec(0, -0.38, 0), 0.040, 0.046)], leather * 0.55, .hide, 10)
        }
    }

    private static func troll(_ m: Mesh, _ i: Int) {
        let n = Bone.people + (Bone.crowd + i) * Bone.joints
        let skin = (i == 0 ? Vec(0.112, 0.104, 0.088) : Vec(0.092, 0.084, 0.074)), hide = Mesh.hide * 0.9
        m.bone = n
        m.loft([(Vec(0, 1.30, 0.04), 0.40, 0.36), (Vec(0, 1.52, 0.02), 0.50, 0.44), (Vec(0, 1.78, -0.10), 0.53, 0.50), (Vec(0, 2.06, -0.10), 0.57, 0.50), (Vec(0, 2.36, 0.0), 0.68, 0.50),
                (Vec(0, 2.64, 0.10), 0.74, 0.49), (Vec(0, 2.86, 0.14), 0.60, 0.42), (Vec(0, 3.02, 0.12), 0.32, 0.30), (Vec(0, 3.08, 0.08), 0.20, 0.2)], skin, .flesh, 18)
        for s: Float in [-1, 1] {
            m.loft([(Vec(s * 0.30, 2.18, -0.40), 0.16, 0.05), (Vec(s * 0.32, 2.38, -0.42), 0.27, 0.13), (Vec(s * 0.34, 2.58, -0.32), 0.26, 0.12), (Vec(s * 0.34, 2.72, -0.22), 0.14, 0.08)], skin * 1.03, .flesh, 10)
            m.loft([(Vec(s * 0.28, 2.0, 0.42), 0.14, 0.06), (Vec(s * 0.32, 2.4, 0.52), 0.24, 0.12), (Vec(s * 0.36, 2.74, 0.5), 0.24, 0.13), (Vec(s * 0.34, 2.94, 0.38), 0.12, 0.08)], skin * 0.96, .flesh, 10)
        }
        m.loft([(Vec(0, 1.02, 0.02), 0.50, 0.44), (Vec(0, 1.26, 0.02), 0.51, 0.46), (Vec(0, 1.50, 0.02), 0.53, 0.47), (Vec(0, 1.62, 0.0), 0.545, 0.485)], hide, .hide, 16)
        m.loft([(Vec(0, 1.58, 0.0), 0.56, 0.50), (Vec(0, 1.68, -0.02), 0.575, 0.515), (Vec(0, 1.76, -0.04), 0.565, 0.51)], Vec(0.05, 0.033, 0.022), .hide, 16)
        for s: Float in [-1, 1] {
            var last = Vec(s * 0.30, 1.70, -0.52)
            for p in [Vec(s * 0.36, 2.1, -0.60), Vec(s * 0.46, 2.5, -0.55), Vec(s * 0.54, 2.86, -0.20), Vec(s * 0.52, 2.96, 0.2), Vec(s * 0.44, 2.6, 0.60), Vec(s * 0.3, 1.75, 0.5)] {
                m.beam(last, p, 0.13, 0.035, Vec(0.05, 0.033, 0.022), .hide, facing: Vec(p.x, 0, p.z))
                last = p
            }
        }
        m.tube(Vec(0, 2.42, -0.60), Vec(0, 2.42, -0.67), 0.12, 0.1, Mesh.iron, .iron, 10)
        m.bone = n + 1
        m.loft([(Vec(0, -0.14, -0.02), 0.20, 0.22), (Vec(0, 0.00, -0.16), 0.20, 0.26), (Vec(0, 0.10, -0.24), 0.225, 0.29), (Vec(0, 0.20, -0.22), 0.21, 0.27), (Vec(0, 0.30, -0.18), 0.205, 0.27), (Vec(0, 0.385, -0.16), 0.20, 0.265), (Vec(0, 0.47, -0.08), 0.165, 0.21), (Vec(0, 0.54, -0.04), 0.08, 0.10)], skin, .flesh, 16)
        m.loft([(Vec(0, 0.17, -0.50), 0.055, 0.05), (Vec(0, 0.23, -0.52), 0.085, 0.07), (Vec(0, 0.30, -0.47), 0.06, 0.06), (Vec(0, 0.37, -0.43), 0.035, 0.03)], skin * 0.95, .flesh, 9)
        m.loft([(Vec(0, 0.36, -0.36), 0.17, 0.07), (Vec(0, 0.40, -0.38), 0.185, 0.085), (Vec(0, 0.44, -0.33), 0.15, 0.06)], skin * 0.9, .flesh, 12)
        m.loft([(Vec(0, 0.02, -0.40), 0.13, 0.05), (Vec(0, 0.06, -0.45), 0.155, 0.07), (Vec(0, 0.11, -0.44), 0.13, 0.05)], skin * 0.85, .flesh, 12)
        for s: Float in [-1, 1] {
            m.tube(Vec(s * 0.09, 0.09, -0.49), Vec(s * 0.10, 0.18, -0.52), 0.022, 0.006, Vec(0.30, 0.26, 0.19), .hide, 6)
            m.loft([(Vec(s * 0.21, 0.18, -0.08), 0.03, 0.05), (Vec(s * 0.25, 0.27, -0.04), 0.035, 0.08), (Vec(s * 0.27, 0.37, 0), 0.015, 0.03)], skin, .flesh, 8)
            m.tube(Vec(s * 0.075, 0.315, -0.435), Vec(s * 0.075, 0.317, -0.455), 0.022, 0.016, Vec(0.012, 0.011, 0.01), .flesh, 7)
        }
        for k in 0..<2 {
            let s: Float = k == 0 ? -1 : 1
            m.bone = n + 2 + k * 2
            m.loft([(Vec(-s * 0.04, 0.20, 0.02), 0.14, 0.17), (Vec(0, 0.06, 0), 0.25, 0.26), (Vec(0, -0.12, 0), 0.245, 0.25), (Vec(0, -0.34, -0.02), 0.205, 0.22), (Vec(0, -0.58, 0), 0.165, 0.18), (Vec(0, -0.80, 0), 0.145, 0.15), (Vec(0, -0.96, 0), 0.135, 0.14)], skin, .flesh, 14)
            m.bone = n + 3 + k * 2
            m.loft([(Vec(0, 0.08, 0.02), 0.13, 0.14), (Vec(0, -0.10, 0), 0.175, 0.18), (Vec(0, -0.30, 0), 0.165, 0.165), (Vec(0, -0.55, 0), 0.115, 0.125), (Vec(0, -0.70, 0), 0.098, 0.115), (Vec(0, -0.80, 0), 0.118, 0.15), (Vec(0, -0.94, -0.01), 0.115, 0.155), (Vec(0, -1.0, -0.02), 0.10, 0.13)], skin, .flesh, 14)
            m.loft([(Vec(0, -0.50, 0), 0.14, 0.15), (Vec(0, -0.58, 0), 0.142, 0.152), (Vec(0, -0.68, 0), 0.125, 0.14)], Mesh.iron, .iron, 12)
            for q in 0..<4 {
                let z = -0.105 + Float(q) * 0.068
                m.tube(Vec(0, -0.96, z), Vec(-s * 0.04, -1.10, z - 0.01), 0.038, 0.034, skin, .flesh, 7)
                m.tube(Vec(-s * 0.04, -1.09, z - 0.01), Vec(-s * 0.12, -1.13, z), 0.034, 0.026, skin * 0.92, .flesh, 7)
            }
            m.tube(Vec(-s * 0.06, -0.84, -0.12), Vec(-s * 0.13, -0.98, -0.17), 0.045, 0.035, skin, .flesh, 7)
            m.bone = n + 6 + k * 2
            m.loft([(Vec(0, 0.14, 0), 0.23, 0.26), (Vec(0, -0.10, 0), 0.27, 0.29), (Vec(0, -0.36, -0.01), 0.23, 0.25), (Vec(0, -0.62, 0), 0.175, 0.19), (Vec(0, -0.84, 0), 0.16, 0.17)], skin, .flesh, 14)
            m.bone = n + 7 + k * 2
            m.loft([(Vec(0, 0.08, -0.01), 0.155, 0.17), (Vec(0, -0.12, 0.03), 0.175, 0.19), (Vec(0, -0.34, 0.03), 0.150, 0.16), (Vec(0, -0.56, 0.0), 0.120, 0.13), (Vec(0, -0.70, 0), 0.128, 0.145)], skin, .flesh, 14)
            m.loft([(Vec(0, -0.905, -0.10), 0.165, 0.32), (Vec(0, -0.85, -0.10), 0.175, 0.325), (Vec(0, -0.76, -0.05), 0.145, 0.23), (Vec(0, -0.66, 0), 0.122, 0.14)], skin * 0.92, .flesh, 14)
            for q in 0..<4 { m.tube(Vec(-0.115 + Float(q) * 0.077, -0.86, -0.36), Vec(-0.12 + Float(q) * 0.08, -0.885, -0.47), 0.045, 0.034, skin * 0.88, .flesh, 7) }
        }
    }
}

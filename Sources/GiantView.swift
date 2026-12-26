import AppKit
import Metal
import SceneKit
import simd

private typealias V2 = SIMD2<Float>
private typealias V3 = SIMD3<Float>
private typealias V4 = SIMD4<Float>
private typealias M3 = simd_float3x3

enum GiantKind: Int, CaseIterable, Sendable {
    case hauler, breaker, quarrier, elder, oak, yew, pine

    var warden: Bool { rawValue >= 4 }
    var size: Bodies.Size { Bodies.all[rawValue] }
    var height: Float { Float(size.height) }
    var radius: Float { Float(size.radius) }
    var stride: Float { [2.5, 2.7, 2.3, 2.4, 2.4, 2.0, 2.7][rawValue] }
    var pace: Float { [1.5, 1.7, 1.35, 1.3, 0.85, 0.7, 0.95][rawValue] }
    var mass: Float { Float(size.mass / 1000) }
    var heft: Float { warden ? mass : mass * 2.2 }
}

struct GiantLimits: Sendable {
    var top: Float
    var gain: Float
    var brake: Float
    var jerk: Float
    var turn: Float
    var twist: Float
    var wrench: Float
    var joint: Float
    var slip: Float
}

extension GiantKind {
    var limits: GiantLimits {
        let w = (7.26 / heft).squareRoot(), slow: Float = warden ? 0.5 : 1
        return GiantLimits(top: warden ? 2.1 : 3.3, gain: 0.75 * w, brake: 1.0 * w, jerk: 2.2 * w, turn: 0.75 * w * slow, twist: 0.9 * w * slow, wrench: 3.0 * w * slow, joint: warden ? 20 : 17, slip: 0.004)
    }
}

struct GiantFrame: Sendable {
    var place: SIMD3<Float>
    var heading: Float
    var feet: [(place: SIMD3<Float>, planted: Bool)]
    var joints: [SIMD3<Float>]
    var shown: Float
}

enum GiantAct: Int, CaseIterable, Sendable {
    case walk, haul, batter, hurl, tear, wounded, burn, harden, fall
}

struct GiantPose: Sendable {
    var id: Int
    var kind: GiantKind
    var place: SIMD3<Float>
    var heading: Float = 0
    var phase: Float = 0
    var act: GiantAct = .walk
    var progress: Float = 0
    var gaze: SIMD3<Float>? = nil
    var target: SIMD3<Float>? = nil
    var wounds: Float = 0
    var char: Float = 0
    var stone: Float = 0
    var stoop: Float = 0
    var tuck: Float = 0
    var shown: Float = 1
}

struct GiantCue: Sendable {
    enum Kind: Sendable { case footfall, drag, blow, release, rip, crack, crash }
    var kind: Kind
    var id: Int
    var place: SIMD3<Float>
    var power: Float
    var push: SIMD3<Float> = .zero
}

@inline(__always) private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) private func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * t }
@inline(__always) private func clip(_ x: Float) -> Float { min(1, max(0, x)) }
@inline(__always) private func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clip((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}
@inline(__always) private func unit(_ v: V3) -> V3 {
    let l = simd_length_squared(v)
    return l > 1e-12 ? v / l.squareRoot() : V3(0, 1, 0)
}
@inline(__always) private func across(_ v: V3, _ axis: V3) -> V3 {
    let flat = v - axis * simd_dot(v, axis)
    if simd_length_squared(flat) > 1e-6 { return unit(flat) }
    return unit(simd_cross(axis, abs(axis.x) < 0.8 ? V3(1, 0, 0) : V3(0, 0, 1)))
}
private func spin(_ angle: Float, _ axis: V3) -> M3 { M3(simd_quatf(angle: angle, axis: axis)) }
@inline(__always) private func basis(_ a: V3, _ b: V3) -> M3 {
    let v = across(b, a)
    return M3(columns: (a, v, simd_cross(a, v)))
}
private func swing(_ a: V3, _ b: V3, from c: V3, _ d: V3) -> M3 { basis(unit(a), b) * basis(unit(c), d).transpose }

@inline(__always) private func hash(_ x: Int32, _ y: Int32, _ z: Int32) -> Float {
    var h = UInt32(bitPattern: x &* 374761393 &+ y &* 668265263 &+ z &* 2147483647)
    h = (h ^ (h >> 13)) &* 1274126177
    h ^= h >> 16
    return Float(h & 0xFFFFFF) / 16777215
}
@inline(__always) private func noise(_ p: V3) -> Float {
    let f = p.rounded(.down), t = p - f
    let s = t * t * (3 - 2 * t)
    let x = Int32(f.x), y = Int32(f.y), z = Int32(f.z)
    let a = mix(mix(hash(x, y, z), hash(x + 1, y, z), s.x), mix(hash(x, y + 1, z), hash(x + 1, y + 1, z), s.x), s.y)
    let b = mix(mix(hash(x, y, z + 1), hash(x + 1, y, z + 1), s.x), mix(hash(x, y + 1, z + 1), hash(x + 1, y + 1, z + 1), s.x), s.y)
    return mix(a, b, s.z)
}
@inline(__always) private func swell(_ p: V3) -> Float { noise(p) * 2 - 1 }

private struct Dice {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(seed &* 7919 &+ 104729); _ = roll(); _ = roll() }
    mutating func roll() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float((state >> 40) & 0xFFFF) / 65535
    }
    mutating func roll(_ low: Float, _ high: Float) -> Float { low + (high - low) * roll() }
    mutating func ball() -> V3 { V3(roll(-1, 1), roll(-1, 1), roll(-1, 1)) }
}

private enum Stuff {
    static let skin = 0, horn = 1, eye = 2, leather = 3, rope = 4, timber = 5, stone = 6, iron = 7
    static let hair = 8, sack = 9, bark = 10, hollow = 11, shaft = 12, flesh = 13
}

private struct Grip {
    var a = V4.zero
    init(_ list: [(Int, Float)]) {
        var best = list.filter { $0.1 > 0.004 }.sorted { $0.1 > $1.1 }
        if best.count > 4 { best.removeLast(best.count - 4) }
        let total = max(1e-6, best.reduce(0) { $0 + $1.1 })
        for (i, b) in best.enumerated() { a[i] = Float(b.0) + b.1 / total * 0.98 }
    }
    init(_ bone: Int) { a = V4(Float(bone) + 0.98, 0, 0, 0) }
}

private struct Vert {
    var p = V3.zero
    var n = V3(0, 1, 0)
    var tint = V3(repeating: 0.2)
    var ao: Float = 1
    var grip = Grip(0)
    var stuff = 0
    var rough: Float = 0.6
    var a: Float = 0, b: Float = 0, c: Float = 0, d: Float = 0, e: Float = 0, f: Float = 0
}

private final class Mesh {
    static let stride = 22
    var data: [Float] = []
    var faces: [UInt32] = []
    var count: UInt32 = 0

    @discardableResult func add(_ v: Vert) -> UInt32 {
        let row: [Float] = [v.p.x, v.p.y, v.p.z, v.n.x, v.n.y, v.n.z, v.tint.x, v.tint.y, v.tint.z, v.ao,
                            v.grip.a.x, v.grip.a.y, v.grip.a.z, v.grip.a.w, Float(v.stuff), v.rough, v.a, v.b, v.c, v.d, v.e, v.f]
        data.append(contentsOf: row)
        count += 1
        return count - 1
    }
    func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32) { faces.append(a); faces.append(b); faces.append(c) }
    func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) { tri(a, b, c); tri(a, c, d) }

    func hull() -> [(V3, V4, Bool)] {
        Swift.stride(from: 0, to: data.count, by: Mesh.stride).map { i in
            let bones = V4(data[i + 10], data[i + 11], data[i + 12], data[i + 13])
            return (V3(data[i], data[i + 1], data[i + 2]), bones, Int(bones.x) == Limb.weapon || Int(bones.x) == Limb.load || Int(data[i + 14]) == Stuff.shaft || Int(data[i + 14]) == Stuff.hair)
        }
    }

    func geometry() -> SCNGeometry? {
        guard count > 0, !faces.isEmpty else { return nil }
        guard let shared = data.withUnsafeBufferPointer({ MeshStore.buffer($0) }), let element = MeshStore.element(faces, vertices: Int(count)) else { return nil }
        func source(_ semantic: SCNGeometrySource.Semantic, _ format: MTLVertexFormat, _ offset: Int) -> SCNGeometrySource {
            SCNGeometrySource(buffer: shared, vertexFormat: format, semantic: semantic, vertexCount: Int(count), dataOffset: offset * 4, dataStride: Mesh.stride * 4)
        }
        var sources = [source(.vertex, .float3, 0), source(.normal, .float3, 3), source(.color, .float4, 6)]
        for i in 0..<6 { sources.append(source(.texcoord, .float2, 10 + i * 2)) }
        return SCNGeometry(sources: sources, elements: [element])
    }

    func tube(_ points: [V3], _ radii: [Float], sides: Int, cap: Bool = true, make: (Int, V3, V3, Float, Float) -> Vert) {
        guard points.count > 1 else { return }
        var frame = across(V3(0.31, 0.2, 0.93), unit(points[1] - points[0]))
        var rings: [UInt32] = []
        var length: Float = 0
        for i in points.indices {
            let ahead = i + 1 < points.count ? points[i + 1] - points[i] : points[i] - points[i - 1]
            let behind = i > 0 ? points[i] - points[i - 1] : ahead
            let axis = unit(unit(ahead) + unit(behind))
            frame = across(frame, axis)
            let side = simd_cross(axis, frame)
            if i > 0 { length += simd_length(behind) }
            rings.append(count)
            for k in 0...sides {
                let t = Float(k) / Float(sides) * 2 * .pi
                let n = frame * cos(t) + side * sin(t)
                add(make(i, points[i] + n * radii[i], n, Float(k) / Float(sides), length))
            }
        }
        let wide = UInt32(sides)
        for i in 1..<points.count {
            for k in 0..<wide { quad(rings[i - 1] + k, rings[i - 1] + k + 1, rings[i] + k + 1, rings[i] + k) }
        }
        if cap {
            for (ring, sign) in [(rings[0], Float(-1)), (rings[rings.count - 1], Float(1))] {
                let i = sign < 0 ? 0 : points.count - 1
                let axis = unit(sign < 0 ? points[0] - points[1] : points[i] - points[i - 1])
                let c = add(make(i, points[i] + axis * radii[i] * 0.35, axis, 0.5, sign < 0 ? 0 : length))
                for k in 0..<wide { if sign < 0 { tri(c, ring + k + 1, ring + k) } else { tri(c, ring + k, ring + k + 1) } }
            }
        }
    }
}

private struct Blob {
    var egg = false
    var cut = false
    var stuff: Int32 = 0
    var tag: Int32 = -1
    var origin = V3.zero
    var x = V3(1, 0, 0), y = V3(0, 1, 0), z = V3(0, 0, 1)
    var inverse = V3(1, 1, 1)
    var span: Float = 0
    var reach: Float = 0
    var taper: Float = 0
    var ratio: Float = 1
    var k: Float = 0

    @inline(__always) func distance(_ p: V3) -> Float {
        let q = p - origin
        if egg {
            let l = V3(simd_dot(q, x), simd_dot(q, y), simd_dot(q, z)) * inverse
            let a = simd_length(l)
            let b = simd_length(l * inverse)
            return b > 1e-6 ? a * (a - 1) / b : -reach
        }
        var l = V3(simd_dot(q, x) * inverse.x, simd_dot(q, y), simd_dot(q, z) * inverse.z)
        let t = min(1, max(0, l.y * span))
        l.y -= t * inverse.y
        return (simd_length(l) - reach - taper * t) * ratio
    }
}

private final class Form {
    var blobs: [Blob] = []
    var relief: ((V3) -> Float)?
    var depth: Float = 0.08

    func cone(_ a: V3, _ b: V3, _ ra: Float, _ rb: Float, _ k: Float, _ stuff: Int = Stuff.skin, cut: Bool = false, flat: Float = 1, side: V3 = V3(1, 0, 0), tag: Int = -1) {
        var s = Blob()
        let d = b - a, l = max(1e-5, simd_length(d))
        s.origin = a
        s.y = d / l
        s.x = across(side, s.y)
        s.z = simd_cross(s.x, s.y)
        s.span = 1 / l
        s.inverse = V3(1, l, 1 / flat)
        s.reach = ra
        s.taper = rb - ra
        s.ratio = min(1, flat)
        s.k = k
        s.cut = cut
        s.stuff = Int32(stuff)
        s.tag = Int32(tag)
        blobs.append(s)
    }

    func egg(_ c: V3, _ r: V3, _ k: Float, _ stuff: Int = Stuff.skin, cut: Bool = false, turn: M3 = matrix_identity_float3x3) {
        var s = Blob()
        s.egg = true
        s.origin = c
        s.x = turn.columns.0
        s.y = turn.columns.1
        s.z = turn.columns.2
        s.inverse = 1 / r
        s.reach = min(r.x, min(r.y, r.z))
        s.k = k
        s.cut = cut
        s.stuff = Int32(stuff)
        blobs.append(s)
    }

    @inline(__always) static func sum(_ p: V3, _ list: UnsafeBufferPointer<Blob>) -> Float {
        var d: Float = 20
        for i in 0..<list.count {
            let e = list[i].distance(p), k = list[i].k
            if list[i].cut {
                let h = max(0, k - abs(d + e))
                d = max(d, -e) + (k > 0 ? h * h / (4 * k) : 0)
            } else {
                let h = max(0, k - abs(d - e))
                d = min(d, e) - (k > 0 ? h * h / (4 * k) : 0)
            }
        }
        return d
    }
    func raw(_ p: V3) -> Float { blobs.withUnsafeBufferPointer { Form.sum(p, $0) } }
    func normal(_ p: V3, _ e: Float = 0.03) -> V3 {
        let a = raw(p + V3(e, -e, -e)), b = raw(p + V3(-e, -e, e)), c = raw(p + V3(-e, e, -e)), d = raw(p + V3(e, e, e))
        return unit(V3(a - b - c + d, -a - b + c + d, -a + b - c + d))
    }
    func settle(_ start: V3, lift: Float = 0) -> (V3, V3) {
        var p = start
        var n = normal(p, 0.06)
        for _ in 0..<6 {
            p -= n * (raw(p) * 0.9)
            n = normal(p, 0.06)
        }
        return (p + n * lift, n)
    }

    func bounds() -> (V3, V3) {
        var lo = V3(repeating: 1e9), hi = V3(repeating: -1e9)
        for b in blobs where !b.cut {
            if b.egg {
                let r = V3(repeating: 1 / min(b.inverse.x, min(b.inverse.y, b.inverse.z)))
                lo = simd_min(lo, b.origin - r)
                hi = simd_max(hi, b.origin + r)
            } else {
                let r = V3(repeating: max(b.reach, b.reach + b.taper) / min(1, b.inverse.z))
                let end = b.origin + b.y * b.inverse.y
                lo = simd_min(lo, simd_min(b.origin, end) - r)
                hi = simd_max(hi, simd_max(b.origin, end) + r)
            }
        }
        return (lo - 0.15, hi + 0.15)
    }

    private final class Brick {
        var ids = [Int32](repeating: -1, count: 512)
        var verts: [Vert] = []
        var edges: [(Int32, Int32, Int32, Int32)] = []
        var base: UInt32 = 0
    }

    func cast(into mesh: Mesh, cell: Float, paint: @escaping (V3, V3, Int, Float) -> Vert) {
        let (lo, hi) = bounds()
        let size = ((hi - lo) / (cell * 8)).rounded(.up)
        let nx = Int(size.x), ny = Int(size.y), nz = Int(size.z)
        var table = [Int32](repeating: -1, count: nx * ny * nz)
        let bound = cell * 4 * 1.7321
        let slack = depth, relief = relief
        let all = UnsafeMutableBufferPointer<Blob>.allocate(capacity: blobs.count)
        _ = all.initialize(from: blobs)
        defer { all.deallocate() }
        let stones = UnsafeBufferPointer(all)
        let layers = (0..<nz).map { _ in NSMutableArray() }
        DispatchQueue.concurrentPerform(iterations: nz) { bz in
            for by in 0..<ny {
                for bx in 0..<nx {
                    let middle = lo + (V3(Float(bx), Float(by), Float(bz)) * 8 + 4) * cell
                    if abs(Form.sum(middle, stones)) <= bound + slack { layers[bz].add([bx, by, bz]) }
                }
            }
        }
        let active = layers.flatMap { $0 as! [[Int]] }
        for (i, b) in active.enumerated() { table[b[0] + nx * (b[1] + ny * b[2])] = Int32(i) }
        let bricks = active.map { _ in Brick() }
        let batch = 16
        DispatchQueue.concurrentPerform(iterations: (active.count + batch - 1) / batch) { slice in
            var near: [Blob] = []
            var values = [Float](repeating: 0, count: 729)
            for at in (slice * batch)..<min(active.count, slice * batch + batch) {
                Form.fill(stones, relief, slack, bricks[at], lo + V3(Float(active[at][0]), Float(active[at][1]), Float(active[at][2])) * 8 * cell, cell, &near, &values, paint)
            }
        }
        for b in bricks {
            b.base = mesh.count
            for v in b.verts { mesh.add(v) }
        }
        for (i, b) in bricks.enumerated() where !b.edges.isEmpty {
            let place = active[i]
            func id(_ x: Int, _ y: Int, _ z: Int) -> UInt32? {
                var g = (place[0], place[1], place[2])
                var c = (x, y, z)
                if c.0 < 0 { g.0 -= 1; c.0 += 8 }
                if c.1 < 0 { g.1 -= 1; c.1 += 8 }
                if c.2 < 0 { g.2 -= 1; c.2 += 8 }
                guard g.0 >= 0, g.1 >= 0, g.2 >= 0 else { return nil }
                let k = table[g.0 + nx * (g.1 + ny * g.2)]
                guard k >= 0 else { return nil }
                let v = bricks[Int(k)].ids[c.0 + 8 * (c.1 + 8 * c.2)]
                return v < 0 ? nil : bricks[Int(k)].base + UInt32(v)
            }
            for e in b.edges {
                let x = Int(e.0), y = Int(e.1), z = Int(e.2)
                let axis = Int(e.3) & 3, out = e.3 >= 4
                let four: (UInt32?, UInt32?, UInt32?, UInt32?)
                switch axis {
                case 0: four = (id(x, y, z), id(x, y - 1, z), id(x, y - 1, z - 1), id(x, y, z - 1))
                case 1: four = (id(x, y, z), id(x, y, z - 1), id(x - 1, y, z - 1), id(x - 1, y, z))
                default: four = (id(x, y, z), id(x - 1, y, z), id(x - 1, y - 1, z), id(x, y - 1, z))
                }
                guard let a = four.0, let b = four.1, let c = four.2, let d = four.3 else { continue }
                if out { mesh.quad(a, b, c, d) } else { mesh.quad(d, c, b, a) }
            }
        }
    }

    private static func fill(_ blobs: UnsafeBufferPointer<Blob>, _ relief: ((V3) -> Float)?, _ depth: Float, _ brick: Brick, _ corner: V3, _ cell: Float, _ near: inout [Blob], _ values: inout [Float], _ paint: (V3, V3, Int, Float) -> Vert) {
        let bound = cell * 4 * 1.7321 + depth
        let middle = corner + 4 * cell
        let rough = sum(middle, blobs)
        near.removeAll(keepingCapacity: true)
        for b in blobs {
            let d = b.distance(middle)
            if b.cut ? d < bound + b.k + 0.02 : d < rough + 2 * bound + b.k + 0.05 { near.append(b) }
        }
        if near.isEmpty { return }
        near.withUnsafeBufferPointer { list in
            @inline(__always) func value(_ p: V3) -> Float {
                let d = Form.sum(p, list)
                if let relief, abs(d) < 0.14 { return d - relief(p) }
                return d
            }
            var o = 0
            var low = false, high = false
            for k in 0...8 {
                for j in 0...8 {
                    for i in 0...8 {
                        let v = value(corner + V3(Float(i), Float(j), Float(k)) * cell)
                        values[o] = v
                        if v < 0 { low = true } else { high = true }
                        o += 1
                    }
                }
            }
            guard low && high else { return }
            values.withUnsafeBufferPointer { v in
                for k in 0..<8 {
                    for j in 0..<8 {
                        for i in 0..<8 {
                            let at = i + j * 9 + k * 81
                            let inside = v[at] < 0
                            if inside != (v[at + 1] < 0) { brick.edges.append((Int32(i), Int32(j), Int32(k), inside ? 4 : 0)) }
                            if inside != (v[at + 9] < 0) { brick.edges.append((Int32(i), Int32(j), Int32(k), inside ? 5 : 1)) }
                            if inside != (v[at + 81] < 0) { brick.edges.append((Int32(i), Int32(j), Int32(k), inside ? 6 : 2)) }
                            let steps = (1, 9, 81)
                            var total = V3.zero, hits: Float = 0, count = 0
                            for c in 0..<8 {
                                let from = at + (c & 1) * steps.0 + ((c >> 1) & 1) * steps.1 + ((c >> 2) & 1) * steps.2
                                let a = v[from]
                                if a < 0 { count += 1 }
                                let base = V3(Float(c & 1), Float((c >> 1) & 1), Float((c >> 2) & 1))
                                if c & 1 == 0 { let b = v[from + 1]; if (a < 0) != (b < 0) { total += base + V3(a / (a - b), 0, 0); hits += 1 } }
                                if c & 2 == 0 { let b = v[from + 9]; if (a < 0) != (b < 0) { total += base + V3(0, a / (a - b), 0); hits += 1 } }
                                if c & 4 == 0 { let b = v[from + 81]; if (a < 0) != (b < 0) { total += base + V3(0, 0, a / (a - b)); hits += 1 } }
                            }
                            if count == 0 || count == 8 { continue }
                            var p = corner + (V3(Float(i), Float(j), Float(k)) + total / max(1, hits)) * cell
                            let e = cell * 0.45
                            let d1 = value(p + V3(e, -e, -e)), d2 = value(p + V3(-e, -e, e)), d3 = value(p + V3(-e, e, -e)), d4 = value(p + V3(e, e, e))
                            let n = unit(V3(d1 - d2 - d3 + d4, -d1 - d2 + d3 + d4, -d1 + d2 - d3 + d4))
                            p -= n * max(-cell * 0.5, min(cell * 0.5, (d1 + d2 + d3 + d4) * 0.25))
                            var shade: Float = 0
                            let near1 = value(p + n * 0.035)
                            shade += max(0, 0.035 - near1) / 0.035 * 0.55
                            var share: Float = 0.42
                            for h in [Float(0.12), 0.3, 0.7] {
                                shade += max(0, h - sum(p + n * h, blobs)) / h * share
                                share *= 0.8
                            }
                            let ao = max(0.08, 1 - shade)
                            var best: Float = 20
                            var stuff = 0
                            for b in list where !b.cut {
                                let d = b.distance(p)
                                if d < best { best = d; stuff = Int(b.stuff) }
                            }
                            brick.ids[i + 8 * (j + 8 * k)] = Int32(brick.verts.count)
                            brick.verts.append(paint(p, n, stuff, ao))
                        }
                    }
                }
            }
        }
    }
}

private func curve(_ keys: [V3], _ steps: Int, closed: Bool = false) -> [V3] {
    var out: [V3] = []
    let n = keys.count
    let spans = closed ? n : n - 1
    func key(_ k: Int) -> V3 { closed ? keys[((k % n) + n) % n] : keys[min(n - 1, max(0, k))] }
    for s in 0..<spans {
        let a = key(s - 1), b = key(s), c = key(s + 1), d = key(s + 2)
        for i in 0..<steps {
            let t = Float(i) / Float(steps)
            let linear = (c - a) * t
            let square = (2 * a - 5 * b + 4 * c - d) * (t * t)
            let cubic = (3 * b - a - 3 * c + d) * (t * t * t)
            out.append((2 * b + linear + square + cubic) * 0.5)
        }
    }
    out.append(closed ? keys[0] : keys[n - 1])
    return out
}

private enum Limb {
    static let pelvis = 0, spine = 1, chest = 2, hump = 3, neck = 4, head = 5, jaw = 6
    static let clav = 7, upper = 8, fore = 9, hand = 10, fingers = 11, thumb = 12
    static let thigh = 19, shin = 20, foot = 21, toe = 22
    static let belly = 27, pec = 28, jowl = 30, rump = 31, flap = 33, weapon = 39, load = 40, sling = 41
    static let count = 64
    static func arm(_ bone: Int, _ side: Int) -> Int { bone + side * 6 }
    static func leg(_ bone: Int, _ side: Int) -> Int { bone + side * 4 }
}

private struct TrollPlan {
    var scale: Float = 1
    var girth: Float = 1
    var hump: Float = 1
    var belly: Float = 1
    var arm: Float = 1
    var head: Float = 1
    var muzzle: Float = 1
    var tusk: Float = 0.2
    var tint = V3(0.152, 0.116, 0.088)
    var pale = V3(0.265, 0.190, 0.148)
    var seed = 1
    var scars = 6
    var arms = 0
    var mane: Float = 1

    static func of(_ kind: GiantKind) -> TrollPlan {
        var p = TrollPlan()
        switch kind {
        case .hauler:
            p.scale = 0.857; p.girth = 0.98; p.hump = 1.16; p.belly = 0.98; p.arm = 1.0; p.head = 0.96; p.seed = 11; p.scars = 7
        case .breaker:
            p.scale = 0.935; p.girth = 0.88; p.hump = 0.9; p.belly = 0.86; p.arm = 1.12; p.head = 1.0; p.muzzle = 1.12; p.tusk = 0.30; p.seed = 23; p.arms = 1
            p.tint = V3(0.124, 0.111, 0.096); p.pale = V3(0.215, 0.168, 0.138)
        case .quarrier:
            p.scale = 0.84; p.girth = 1.06; p.hump = 0.94; p.belly = 1.2; p.arm = 1.04; p.head = 1.08; p.muzzle = 0.9; p.tusk = 0.13; p.seed = 37; p.arms = 2
            p.tint = V3(0.176, 0.128, 0.086); p.pale = V3(0.275, 0.205, 0.165); p.mane = 0.35
        default:
            p.scale = 0.943; p.girth = 0.95; p.hump = 1.12; p.belly = 1.06; p.arm = 0.98; p.head = 1.1; p.muzzle = 1.06; p.tusk = 0.36; p.seed = 53; p.scars = 13; p.arms = 3
            p.tint = V3(0.148, 0.134, 0.116); p.pale = V3(0.262, 0.226, 0.200); p.mane = 1.4
        }
        return p
    }
}

private struct Fold {
    var at: V3
    var along: V3
    var low: Float
    var high: Float
    var gap: Float
    var depth: Float
    var face: V3
    var reach: Float
    var bow: Float = 0
}

private struct Scar {
    var a: V3
    var b: V3
    var width: Float
    var depth: Float
    var open: Float
}

private struct TrollRest {
    var plan: TrollPlan
    var pivot = [V3](repeating: .zero, count: Limb.count)
    var links: [(bone: Int, a: V3, b: V3, r: Float)] = []

    init(_ plan: TrollPlan) {
        self.plan = plan
        let g = plan.girth
        func s(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(x, y, z) }
        pivot[Limb.pelvis] = s(0, 2.42, -0.10)
        pivot[Limb.spine] = s(0, 2.80, -0.14)
        pivot[Limb.chest] = s(0, 3.35, -0.14)
        pivot[Limb.hump] = s(0, 4.05, -0.02)
        pivot[Limb.neck] = s(0, 4.24, 0.42)
        pivot[Limb.head] = s(0, 4.34, 0.86)
        pivot[Limb.jaw] = s(0, 4.20, 1.02)
        pivot[Limb.belly] = s(0, 2.80, 0.30)
        pivot[Limb.jowl] = s(0, 4.0, 1.0)
        pivot[Limb.sling] = s(0, 3.9, -0.7)
        links = [(Limb.pelvis, s(-0.25, 2.36, -0.1), s(0.25, 2.36, -0.1), 0.72 * g), (Limb.spine, s(0, 2.72, 0), s(0, 3.0, 0), 0.88 * g),
                 (Limb.chest, s(0, 3.35, -0.05), s(0, 3.8, -0.1), 0.95 * g), (Limb.hump, s(0, 4.12, -0.2), s(0, 4.25, 0.1), 0.62), (Limb.neck, s(0, 4.28, 0.4), s(0, 4.33, 0.72), 0.5),
                 (Limb.head, s(0, 4.42, 1.0), s(0, 4.34, 1.3), 0.38 * plan.head)]
        for side in 0..<2 {
            let x: Float = side == 0 ? 1 : -1
            let shoulder = s(1.12 * x * g, 3.98, 0.02)
            let elbow = shoulder + s(0.80 * x, -1.20, -0.08) * plan.arm
            let wrist = elbow + s(0.46 * x, -1.20, 0.30) * plan.arm
            let fist = wrist + s(0.10 * x, -0.36, 0.07)
            pivot[Limb.arm(Limb.clav, side)] = s(0.42 * x, 4.0, 0.05)
            pivot[Limb.arm(Limb.upper, side)] = shoulder
            pivot[Limb.arm(Limb.fore, side)] = elbow
            pivot[Limb.arm(Limb.hand, side)] = wrist
            pivot[Limb.arm(Limb.fingers, side)] = fist
            pivot[Limb.arm(Limb.thumb, side)] = wrist + s(-0.02 * x, -0.16, 0.18)
            links.append((Limb.arm(Limb.clav, side), s(0.55 * x, 4.02, 0.0), s(0.92 * x * g, 4.02, 0.0), 0.5))
            links.append((Limb.arm(Limb.upper, side), mix(shoulder, elbow, 0.12), mix(shoulder, elbow, 0.92), 0.36))
            links.append((Limb.arm(Limb.fore, side), mix(elbow, wrist, 0.08), mix(elbow, wrist, 0.95), 0.31))
            links.append((Limb.arm(Limb.hand, side), mix(wrist, fist, 0.2), mix(wrist, fist, 0.85), 0.26))
            let hip = s(0.50 * x * g, 2.30, -0.06), knee = s(0.66 * x * g, 1.24, 0.14), ankle = s(0.70 * x * g, 0.34, -0.08), ball = s(0.75 * x * g, 0.15, 0.46)
            pivot[Limb.leg(Limb.thigh, side)] = hip
            pivot[Limb.leg(Limb.shin, side)] = knee
            pivot[Limb.leg(Limb.foot, side)] = ankle
            pivot[Limb.leg(Limb.toe, side)] = ball
            links.append((Limb.leg(Limb.thigh, side), mix(hip, knee, 0.18), mix(hip, knee, 0.94), 0.46))
            links.append((Limb.leg(Limb.shin, side), mix(knee, ankle, 0.1), mix(knee, ankle, 0.86), 0.33))
            links.append((Limb.leg(Limb.foot, side), ankle + V3(0, -0.12, -0.1), mix(ankle, ball, 0.75), 0.28))
            links.append((Limb.leg(Limb.toe, side), mix(ankle, ball, 1.15), ball + V3(0.03 * x, 0, 0.26), 0.2))
            pivot[Limb.pec + side] = s(0.5 * x, 3.7, 0.45)
            pivot[Limb.rump + side] = s(0.42 * x, 2.3, -0.45)
        }
        for i in 0..<6 {
            let a = Float(i) / 6 * 2 * .pi + .pi / 6
            pivot[Limb.flap + i] = s(sin(a) * 0.9 * g, 2.42, cos(a) * 0.78)
        }
    }

    var field: Weave?

    final class Weave {
        let lo: V3, n: SIMD3<Int>, cell: Float
        var slots = [Int32](), shares = [Float]()
        init(_ rest: TrollRest, _ form: Form) {
            let (a, b) = form.bounds()
            cell = 0.11
            lo = a
            let d = ((b - a) / cell).rounded(.up)
            n = SIMD3(Int(d.x) + 1, Int(d.y) + 1, Int(d.z) + 1)
            let lo = self.lo, n = self.n, cell = self.cell, many = rest.links.count
            slots = [Int32](repeating: -1, count: n.x * n.y * n.z)
            var spots = [(Int, V3)]()
            for z in 0..<n.z { for y in 0..<n.y { for x in 0..<n.x {
                let p = lo + V3(Float(x), Float(y), Float(z)) * cell
                if form.raw(p) < 0.05 { slots[(z * n.y + y) * n.x + x] = Int32(spots.count); spots.append(((z * n.y + y) * n.x + x, p)) }
            } } }
            shares = [Float](repeating: 0, count: spots.count * many)
            for (i, s) in spots.enumerated() { for (k, w) in rest.pull(s.1) { shares[i * many + k] = w } }
            let steps = [1, -1, n.x, -n.x, n.x * n.y, -n.x * n.y]
            for _ in 0..<7 {
                var next = shares
                for (i, s) in spots.enumerated() {
                    var around: [Int] = []
                    for d in steps { let q = s.0 + d; if q >= 0 && q < slots.count && slots[q] >= 0 { around.append(Int(slots[q])) } }
                    if around.isEmpty { continue }
                    let part = 0.6 / Float(around.count)
                    for k in 0..<many {
                        var sum: Float = 0
                        for q in around { sum += shares[q * many + k] }
                        next[i * many + k] = shares[i * many + k] * 0.4 + sum * part
                    }
                }
                shares = next
            }
        }
        func at(_ p: V3, _ many: Int) -> [(Int, Float)]? {
            let q = (p - lo) / cell, f = q.rounded(.down), t = q - f
            let x = Int(f.x), y = Int(f.y), z = Int(f.z)
            guard x >= 0, y >= 0, z >= 0, x + 1 < n.x, y + 1 < n.y, z + 1 < n.z else { return nil }
            var sum = [Float](repeating: 0, count: many), total: Float = 0
            for c in 0..<8 {
                let dx = c & 1, dy = c >> 1 & 1, dz = c >> 2 & 1
                let slot = slots[((z + dz) * n.y + y + dy) * n.x + x + dx]
                if slot < 0 { continue }
                let w = (dx == 1 ? t.x : 1 - t.x) * (dy == 1 ? t.y : 1 - t.y) * (dz == 1 ? t.z : 1 - t.z)
                total += w
                for k in 0..<many { sum[k] += shares[Int(slot) * many + k] * w }
            }
            guard total > 0.02 else { return nil }
            return sum.enumerated().filter { $0.1 > 0.01 * total }.map { ($0.0, $0.1 / total) }
        }
    }

    func pull(_ p: V3) -> [(Int, Float)] {
        var near = [(Int, Float)]()
        near.reserveCapacity(8)
        var low: Float = 9
        var all = [Float](repeating: 0, count: links.count)
        for (i, l) in links.enumerated() {
            if p.x * l.a.x < 0 && abs(p.x) > 0.12 && abs(l.a.x) > 0.3 { all[i] = 9; continue }
            let d = l.b - l.a, q = p - l.a
            let t = clip(simd_dot(q, d) / max(1e-6, simd_length_squared(d)))
            all[i] = simd_length(q - d * t) / l.r
            low = min(low, all[i])
        }
        for i in links.indices where all[i] < low + 0.62 {
            let w = 1 - (all[i] - low) / 0.62
            near.append((i, w * w))
        }
        let total: Float = near.reduce(0) { $0 + $1.1 }
        for i in near.indices { near[i].1 /= total }
        return near
    }

    func bind(_ p: V3, hard: Bool = false) -> Grip {
        var near = (field?.at(p, links.count) ?? pull(p)).map { (links[$0.0].bone, $0.1) }
        func soft(_ bone: Int, _ c: V3, _ r: V3, _ most: Float) {
            let q = (p - c) / r
            let w = most * max(0, 1 - simd_length_squared(q))
            guard w > 0.01 else { return }
            for i in near.indices { near[i].1 *= 1 - w }
            near.append((bone, w))
        }
        if !hard {
            soft(Limb.belly, V3(0, 2.72, 0.62) , V3(0.95, 0.62, 0.7), 0.85)
            soft(Limb.pec, V3(0.52, 3.62, 0.66), V3(0.55, 0.45, 0.45), 0.6)
            soft(Limb.pec + 1, V3(-0.52, 3.62, 0.66), V3(0.55, 0.45, 0.45), 0.6)
            soft(Limb.jowl, V3(0, 3.86, 1.0), V3(0.42, 0.3, 0.5), 0.8)
            soft(Limb.rump, V3(0.45, 2.24, -0.62), V3(0.5, 0.5, 0.42), 0.6)
            soft(Limb.rump + 1, V3(-0.45, 2.24, -0.62), V3(0.5, 0.5, 0.42), 0.6)
        }
        let jaw = ramp(4.235, 4.165, p.y - (p.z - 1.0) * 0.02) * ramp(0.86, 1.05, p.z) * ramp(3.72, 3.9, p.y)
        if jaw > 0.01 {
            for i in near.indices { near[i].1 *= 1 - jaw }
            near.append((Limb.jaw, jaw))
        }
        return Grip(near)
    }
}

private final class TrollSmith {
    let kind: GiantKind
    let plan: TrollPlan
    var rest: TrollRest
    let form = Form()
    var folds: [Fold] = []
    var scars: [Scar] = []
    var dice: Dice
    var anchors: [V3] = []

    init(_ kind: GiantKind) {
        self.kind = kind
        plan = TrollPlan.of(kind)
        rest = TrollRest(plan)
        dice = Dice(plan.seed)
        body()
        rest.field = TrollRest.Weave(rest, form)
        marks()
        form.depth = 0.10
        let folds = self.folds, scars = self.scars, seed = Float(plan.seed) * 3.17
        let eyes = [Float(-1), 1].map { V3(0, 4.42, 0.98) + V3(0.172 * $0, 0.040, 0.36) * plan.head }
        form.relief = { p in TrollSmith.relief(p, folds, scars, seed, eyes) }
    }

    static func relief(_ p: V3, _ folds: [Fold], _ scars: [Scar], _ seed: Float, _ eyes: [V3]) -> Float {
        let q = p + seed
        let warp = V3(swell(q * 1.7), swell(q * 1.7 + 9.1), swell(q * 1.7 + 21.7))
        var out = swell(q * 2.6) * 0.028 + swell(q * 6.3) * 0.010 + swell(q * 14.0) * 0.004
        let hands = ramp(1.9, 1.3, p.y)
        let net = V3(q.x * 3.4, q.y * 8.6, q.z * 3.4) + warp * 0.9
        out -= 0.021 * pow(1 - abs(swell(net)), 6) * ramp(0.28, 0.6, noise(q * 1.1 + 31))
        out -= 0.012 * pow(1 - abs(swell(q * 9.5 + warp * 1.4 + 17)), 5)
        let limb = ramp(1.25, 1.6, abs(p.x)) + ramp(4.2, 4.5, p.y) * ramp(0.8, 1.0, p.z) * 0.5
        if limb > 0.01 { out += 0.017 * limb * pow(1 - abs(swell(V3(q.x * 2.6, q.y * 1.7, q.z * 2.6) + warp * 0.5 + 41)), 16) }
        let back = ramp(0.35, -0.35, p.z) * ramp(2.6, 3.6, p.y) + ramp(1.0, 1.25, abs(p.x)) * ramp(3.2, 3.9, p.y) + ramp(4.5, 4.7, p.y) * 0.6
        if back > 0.05 {
            let u = p * 5.6 + seed, c = u.rounded(.down)
            let x = Int32(c.x), y = Int32(c.y), z = Int32(c.z)
            let pick = hash(x, y, z)
            if pick < 0.42 * back {
                let mid = c + V3(0.35 + 0.3 * hash(x, y, z + 91), 0.35 + 0.3 * hash(x + 91, y, z), 0.35 + 0.3 * hash(x, y + 91, z))
                let size = 0.20 + 0.14 * hash(x + 7, y, z)
                out += 0.032 * ramp(size, 0, simd_distance(u, mid))
            }
        }
        for f in folds {
            let d = p - f.at
            let gate = simd_dot(d, f.along)
            if gate < f.low - 0.2 || gate > f.high + 0.2 { continue }
            let flat = d - f.along * gate
            let far = simd_length(flat)
            if far > f.reach * 1.3 { continue }
            let t = gate + warp.x * 0.13 + warp.y * 0.05 + swell(q * 5.0 + 3.3) * 0.030 + f.bow * far * far
            var mask = ramp(f.low, f.low + 0.12, gate) * ramp(f.high, f.high - 0.12, gate) * ramp(f.reach * 1.3, f.reach, far)
            if f.face != .zero { mask *= ramp(-0.25, 0.55, simd_dot(unit(flat), f.face)) }
            mask *= 0.12 + 0.88 * ramp(0.32, 0.66, noise(q * 1.9 + f.gap * 90))
            if mask < 0.01 { continue }
            let u = t / f.gap
            let cell = u.rounded(.down)
            let wide = 0.75 + 0.5 * hash(Int32(cell), Int32(f.gap * 1000), 7)
            let s = abs((u - cell) * 2 - 1)
            let dome = 1 - pow(s, 3.2)
            out += f.depth * 0.72 * (dome - 0.55) * wide * mask * (1 - hands * 0.3)
        }
        for s in scars {
            let d = s.b - s.a, v = p - s.a
            let t = clip(simd_dot(v, d) / simd_length_squared(d))
            let gap = simd_length(v - d * t + warp * 0.035)
            if gap > s.width * 4 { continue }
            let taper = ramp(0, 0.2, t) * ramp(1, 0.8, t) * 0.8 + 0.2
            let w = s.width
            out += taper * s.depth * (0.55 * exp(-pow((gap - 1.7 * w) / w, 2)) - exp(-pow(gap / w, 2)))
        }
        for e in eyes { out *= ramp(0.075, 0.17, simd_distance(p, e)) }
        return max(-0.095, min(0.095, out))
    }

    private func pair(_ make: (Float, Int) -> Void) { make(1, 0); make(-1, 1) }
    private func j(_ low: Float = 0.94, _ high: Float = 1.06) -> Float { dice.roll(low, high) }

    private func body() {
        let g = plan.girth, h = plan.hump, f = form
        f.egg(V3(0, 3.42, -0.04), V3(0.98 * g, 0.92, 0.78 * g), 0.1)
        f.egg(V3(0, 4.12, -0.26), V3(0.92 * g, 0.60 * h, 0.62 * h), 0.22)
        f.egg(V3(0, 4.36, -0.16), V3(0.52, 0.46 * h, 0.52), 0.25)
        f.egg(V3(0, 2.78, 0.20 * plan.belly), V3(0.84 * g, 0.70, 0.74 * plan.belly), 0.2)
        f.egg(V3(0, 2.52, 0.34 * plan.belly), V3(0.70 * g, 0.42, 0.56 * plan.belly), 0.18)
        f.egg(V3(0, 2.36, -0.08), V3(0.80 * g, 0.46, 0.60), 0.2)
        for i in 0..<9 {
            let t = Float(i) / 8
            f.egg(V3(0.01 * j(-1, 1), 2.62 + 1.95 * t, -0.74 - 0.16 * sin(t * .pi) * h + 0.52 * t * t * t), V3(0.075, 0.095, 0.09) * j(0.85, 1.15), 0.09)
        }
        f.cone(V3(0, 4.22, 0.05), V3(0, 4.34, 0.78), 0.60, 0.45 * plan.head, 0.18)
        f.cone(V3(0, 3.98, 0.42), V3(0, 4.0, 0.98), 0.34, 0.24, 0.16)
        pair { x, side in
            let shoulder = self.rest.pivot[Limb.arm(Limb.upper, side)], elbow = self.rest.pivot[Limb.arm(Limb.fore, side)], wrist = self.rest.pivot[Limb.arm(Limb.hand, side)]
            f.egg(V3(0.47 * x * g, 3.72, 0.55), V3(0.56, 0.37, 0.27) * self.j(), 0.07, turn: spin(-0.25 * x, V3(0, 0, 1)) * spin(0.18 * x, V3(0, 1, 0)))
            f.cone(V3(0.92 * x * g, 3.68, -0.34), V3(0.52 * x * g, 2.62, -0.34), 0.36, 0.17, 0.09)
            f.egg(V3(0.56 * x * g, 3.92, -0.70), V3(0.36, 0.48, 0.15) * self.j(), 0.10, turn: spin(0.35 * x, V3(0, 0, 1)))
            f.cone(V3(0.96 * x * g, 4.12, -0.10), V3(0.18 * x, 4.52, 0.22), 0.30, 0.26, 0.10)
            f.cone(V3(0.75 * x * g, 4.14, 0.32), V3(0.10 * x, 3.98, 0.56), 0.11, 0.10, 0.08)
            f.egg(V3(0.72 * x * g, 3.00, 0.22), V3(0.24, 0.42, 0.42) * self.j(), 0.14)
            let down = unit(elbow - shoulder)
            let out = across(V3(x, 0, 0), down), front = simd_cross(out, down) * (x > 0 ? -1 : 1)
            let fwd = front.z > 0 ? front : -front
            f.egg(shoulder + V3(0.05 * x, 0.02, 0), V3(0.42, 0.44, 0.44) * self.j(), 0.10)
            f.cone(shoulder + V3(0.10 * x, 0.12, 0.20), mix(shoulder, elbow, 0.55) + out * 0.14 + fwd * 0.06, 0.24, 0.10, 0.05)
            f.cone(shoulder + V3(0.16 * x, 0.14, -0.04), mix(shoulder, elbow, 0.60) + out * 0.17, 0.26, 0.10, 0.05)
            f.cone(shoulder + V3(0.08 * x, 0.10, -0.26), mix(shoulder, elbow, 0.52) + out * 0.08 - fwd * 0.12, 0.23, 0.10, 0.05)
            f.cone(shoulder, elbow, 0.33, 0.245, 0.08)
            f.egg(mix(shoulder, elbow, 0.58) + fwd * 0.17, V3(0.205, 0.44, 0.20) * self.j(), 0.06, turn: swing(down, out, from: V3(0, 1, 0), V3(1, 0, 0)))
            f.egg(mix(shoulder, elbow, 0.50) - fwd * 0.17, V3(0.235, 0.50, 0.20) * self.j(), 0.06, turn: swing(down, out, from: V3(0, 1, 0), V3(1, 0, 0)))
            f.egg(elbow - fwd * 0.15 - V3(0, 0.02, 0), V3(0.15, 0.17, 0.13), 0.08)
            let low = unit(wrist - elbow)
            f.cone(elbow, wrist, 0.255, 0.19, 0.09)
            f.egg(mix(elbow, wrist, 0.27) + out * 0.13 + fwd * 0.05, V3(0.19, 0.46, 0.20) * self.j(), 0.06, turn: swing(low, out, from: V3(0, 1, 0), V3(1, 0, 0)))
            f.egg(mix(elbow, wrist, 0.30) - out * 0.10 - fwd * 0.03, V3(0.20, 0.44, 0.21) * self.j(), 0.06, turn: swing(low, out, from: V3(0, 1, 0), V3(1, 0, 0)))
            f.egg(mix(elbow, wrist, 0.93) + out * 0.12 - fwd * 0.06, V3(0.09, 0.12, 0.10), 0.07)
            self.hand(x, side)
            self.leg(x, side)
        }
        head()
    }

    private func hand(_ x: Float, _ side: Int) {
        let f = form
        let wrist = rest.pivot[Limb.arm(Limb.hand, side)], fist = rest.pivot[Limb.arm(Limb.fingers, side)]
        let d = unit(fist - wrist), z = across(V3(0, 0, 1), d)
        let out = simd_cross(d, z).x * x > 0 ? simd_cross(d, z) : -simd_cross(d, z)
        f.cone(wrist, mix(wrist, fist, 0.8), 0.20, 0.24, 0.10, flat: 0.62, side: z)
        f.egg(mix(wrist, fist, 0.55) - out * 0.10 + z * 0.10, V3(0.13, 0.19, 0.14), 0.08)
        let lost = kind == .elder && side == 1
        for i in 0..<3 {
            let off = (Float(i) - 1) * 0.175
            let size: Float = [0.94, 1.04, 0.9][i]
            let k0 = fist + z * off + d * 0.02
            f.egg(k0 + out * 0.05, V3(0.105, 0.10, 0.10) * size, 0.05)
            let k1 = k0 + (d * 0.23 - out * 0.07 + z * off * 0.06) * size
            f.cone(k0, k1, 0.108 * size, 0.092 * size, 0.035)
            if lost && i > 1 { continue }
            f.egg(k1 + out * 0.03, V3(0.095, 0.085, 0.092) * size, 0.03)
            let k2 = k1 + (d * 0.07 - out * 0.20) * size
            f.cone(k1, k2, 0.088 * size, 0.074 * size, 0.03)
            f.cone(k2 + d * 0.035 + out * 0.03, k2 - (d * 0.045 + out * 0.115) * size, 0.052, 0.026, 0.012, Stuff.horn, flat: 0.55, side: z)
        }
        let t0 = mix(wrist, fist, 0.35) + z * 0.20 - out * 0.04
        let t1 = t0 + d * 0.17 + z * 0.15 - out * 0.05, t2 = t1 + d * 0.10 - z * 0.03 - out * 0.14
        f.cone(t0, t1, 0.115, 0.098, 0.07)
        f.cone(t1, t2, 0.092, 0.072, 0.03)
        f.cone(t2 + d * 0.03 + out * 0.02, t2 + d * 0.02 - out * 0.10, 0.05, 0.026, 0.012, Stuff.horn, flat: 0.6, side: z)
    }

    private func leg(_ x: Float, _ side: Int) {
        let f = form
        let hip = rest.pivot[Limb.leg(Limb.thigh, side)], knee = rest.pivot[Limb.leg(Limb.shin, side)], ankle = rest.pivot[Limb.leg(Limb.foot, side)], ball = rest.pivot[Limb.leg(Limb.toe, side)]
        f.egg(V3(0.42 * x * plan.girth, 2.26, -0.42), V3(0.42, 0.45, 0.38) * j(), 0.09)
        f.cone(hip, knee, 0.50, 0.31, 0.14)
        f.egg(mix(hip, knee, 0.45) + V3(0.18 * x, 0, 0.16), V3(0.27, 0.56, 0.27) * j(), 0.08)
        f.egg(mix(hip, knee, 0.60) + V3(-0.12 * x, 0, 0.18), V3(0.22, 0.44, 0.22) * j(), 0.07)
        f.egg(mix(hip, knee, 0.50) + V3(0.02 * x, 0, -0.24), V3(0.28, 0.54, 0.22) * j(), 0.09)
        f.egg(knee + V3(0, 0.02, 0.17), V3(0.20, 0.19, 0.14), 0.09)
        f.cone(knee, ankle, 0.30, 0.225, 0.10)
        f.egg(mix(knee, ankle, 0.33) + V3(0.03 * x, 0, -0.17), V3(0.25, 0.40, 0.21) * j(), 0.09)
        f.egg(ankle + V3(0.15 * x, 0.02, 0), V3(0.10, 0.11, 0.11), 0.07)
        f.egg(ankle + V3(0, -0.14, -0.10), V3(0.27, 0.19, 0.29), 0.11)
        f.cone(ankle + V3(0, -0.06, 0.05), ball + V3(0, 0.05, -0.02), 0.255, 0.20, 0.10, flat: 0.8, side: V3(1, 0, 0))
        f.egg(ball + V3(0, -0.02, 0), V3(0.33, 0.145, 0.24), 0.09)
        for i in 0..<4 {
            let off = (Float(i) - 1.5) * 0.165
            let size: Float = [1.12, 1.0, 0.95, 0.84][side == 0 ? i : i]
            let root = ball + V3(-off * x, 0.0, 0.08 - abs(off) * 0.2)
            let tip = root + V3(-off * x * 0.25, -0.030, 0.17 * size)
            f.cone(root, tip, 0.122 * size, 0.112 * size, 0.055)
            f.egg(tip + V3(0, 0.030, 0.062) * size, V3(0.088, 0.075, 0.050) * size, 0.008, Stuff.horn, turn: spin(-0.45, V3(1, 0, 0)))
        }
    }

    private func head() {
        let f = form, s = plan.head, m = plan.muzzle
        let c = V3(0, 4.42, 0.98)
        func at(_ x: Float, _ y: Float, _ z: Float) -> V3 { c + V3(x, y, z) * s }
        f.egg(at(0, 0.05, -0.04), V3(0.35, 0.30, 0.42) * s, 0.08)
        f.egg(at(0, 0.22, -0.12), V3(0.13, 0.14, 0.34) * s, 0.10)
        f.cone(at(-0.26, 0.155, 0.265), at(-0.05, 0.12, 0.365), 0.088 * s, 0.075 * s, 0.05)
        f.cone(at(0.26, 0.165, 0.265), at(0.05, 0.12, 0.365), 0.092 * s, 0.075 * s, 0.05)
        f.cone(at(0.012, 0.085, 0.31), at(0, -0.035, 0.31 + 0.24 * m), 0.082 * s, 0.095 * s, 0.06)
        f.egg(at(0, -0.10, 0.26 + 0.14 * m), V3(0.285, 0.15, 0.25 * m) * s, 0.07)
        f.egg(at(0, -0.050, 0.35 + 0.24 * m), V3(0.215, 0.075, 0.085) * s, 0.05)
        f.egg(at(0, -0.135, 0.37 + 0.24 * m), V3(0.16, 0.06, 0.07) * s, 0.04)
        pair { x, _ in
            f.egg(at(0.275 * x, -0.02, 0.17), V3(0.12, 0.10, 0.20) * s * self.j(), 0.06)
            f.egg(at(0.180 * x, 0.040, 0.385), V3(0.072, 0.040, 0.075) * s, 0.018, cut: true)
            f.egg(at(0.172 * x, 0.040, 0.335), V3(repeating: 0.062) * s, 0.0, Stuff.eye)
            f.cone(at(0.090 * x, 0.076, 0.398), at(0.265 * x, 0.062, 0.335), 0.031 * s, 0.030 * s, 0.018)
            f.cone(at(0.11 * x, -0.055, 0.375), at(0.27 * x, -0.045, 0.30), 0.030 * s, 0.028 * s, 0.03)
            f.cone(at(0.095 * x, 0.000, 0.392), at(0.262 * x, 0.012, 0.335), 0.026 * s, 0.026 * s, 0.018)
            f.egg(at(0.115 * x, -0.020, 0.37 + 0.24 * m), V3(0.080, 0.055, 0.075) * s, 0.03)
            f.egg(at(0.118 * x, -0.042, 0.445 + 0.24 * m), V3(0.030, 0.046, 0.085) * s, 0.016, cut: true, turn: spin(0.7 * x, V3(0, 0, 1)))
            f.egg(at(0.40 * x, 0.07, -0.16), V3(0.055, 0.135, 0.105) * s * self.j(0.8, 1.1), 0.05, turn: spin(-0.45 * x, V3(0, 0, 1)) * spin(0.5 * x, V3(0, 1, 0)))
            f.egg(at(0.435 * x, 0.06, -0.10), V3(0.03, 0.07, 0.05) * s, 0.02, cut: true, turn: spin(-0.45 * x, V3(0, 0, 1)))
            f.cone(at(0.29 * x, -0.22, 0.02), at(0.13 * x, -0.355, 0.32 + 0.18 * m), 0.155 * s, 0.115 * s, 0.06)
            f.egg(at(0.235 * x, -0.17, 0.12), V3(0.15, 0.19, 0.24) * s, 0.09)
            f.egg(at(0.20 * x, -0.20, 0.30 + 0.10 * m), V3(0.085, 0.13, 0.13) * s, 0.07)
        }
        f.egg(at(0, -0.355, 0.32 + 0.20 * m), V3(0.205, 0.095, 0.125) * s, 0.05)
        f.egg(at(0, -0.222, 0.40 + 0.16 * m), V3(0.245, 0.017, 0.26 * m) * s, 0.02, cut: true)
        f.cone(at(-0.17, -0.275, 0.40 + 0.20 * m), at(0.17, -0.275, 0.40 + 0.20 * m), 0.045 * s, 0.045 * s, 0.03)
        f.cone(at(-0.20, -0.175, 0.38 + 0.18 * m), at(0.20, -0.17, 0.38 + 0.18 * m), 0.05 * s, 0.048 * s, 0.04)
        pair { x, side in
            let short: Float = self.kind == .elder && side == 0 ? 0.35 : 1
            let root = at(0.165 * x, -0.30, 0.39 + 0.19 * m)
            let tip = root + V3(0.05 * x, self.plan.tusk * short, 0.045)
            f.cone(root, mix(root, tip, 0.55) + V3(0.02 * x, 0, 0.02), 0.046 * s, 0.036 * s, 0.008, Stuff.horn)
            f.cone(mix(root, tip, 0.55) + V3(0.02 * x, 0, 0.02), tip, 0.036 * s, 0.013, 0.01, Stuff.horn)
            for i in 0..<2 {
                let r = at((0.045 + 0.065 * Float(i)) * x, -0.30, 0.43 + 0.20 * m - 0.02 * Float(i))
                f.cone(r, r + V3(0.004 * x, 0.085 * self.j(0.7, 1.2), 0.012), 0.027 * s, 0.021 * s, 0.006, Stuff.horn, flat: 0.7)
            }
        }
        f.egg(V3(0, 3.92, 1.02), V3(0.24, 0.24, 0.36), 0.12)
        f.cone(V3(0, 3.98, 1.24), V3(0, 3.62, 0.72), 0.075, 0.12, 0.10, flat: 0.45, side: V3(0, 0, 1))
    }

    private func marks() {
        let g = plan.girth
        folds.append(Fold(at: V3(0, 4.3, 0.42), along: unit(V3(0, 0.12, 1)), low: -0.24, high: 0.40, gap: 0.125, depth: 0.050, face: .zero, reach: 0.9))
        folds.append(Fold(at: V3(0, 3.0, 0.1), along: V3(0, 1, 0), low: -0.62, high: 0.62, gap: 0.185, depth: 0.034, face: .zero, reach: 1.5, bow: 0.10))
        folds.append(Fold(at: V3(0, 2.52, 0.2), along: V3(0, 1, 0), low: -0.26, high: 0.22, gap: 0.12, depth: 0.044, face: V3(0, 0, 1), reach: 1.4, bow: -0.10))
        folds.append(Fold(at: V3(0, 4.3, 1.1), along: V3(0, 1, 0), low: 0.18, high: 0.42, gap: 0.075, depth: 0.018, face: V3(0, 0, 1), reach: 0.42))
        folds.append(Fold(at: V3(0, 4.34, 1.3), along: V3(0, 0.55, 0.83), low: 0.06, high: 0.36, gap: 0.058, depth: 0.024, face: V3(0, 1, 0), reach: 0.30))
        folds.append(Fold(at: V3(0, 4.38, 1.1), along: unit(V3(0, 0.75, 1)), low: -0.34, high: 0.16, gap: 0.088, depth: 0.022, face: .zero, reach: 0.55, bow: 0.5))
        for side in 0..<2 {
            let x: Float = side == 0 ? 1 : -1
            let a = rest.pivot[Limb.arm(Limb.upper, side)], b = rest.pivot[Limb.arm(Limb.fore, side)], c = rest.pivot[Limb.arm(Limb.hand, side)]
            let h = rest.pivot[Limb.leg(Limb.thigh, side)], k = rest.pivot[Limb.leg(Limb.shin, side)], n = rest.pivot[Limb.leg(Limb.foot, side)], t = rest.pivot[Limb.leg(Limb.toe, side)]
            let fist = rest.pivot[Limb.arm(Limb.fingers, side)]
            folds.append(Fold(at: b, along: unit(c - a), low: -0.30, high: 0.28, gap: 0.095, depth: 0.040, face: .zero, reach: 0.6))
            folds.append(Fold(at: c, along: unit(c - b), low: -0.26, high: 0.16, gap: 0.075, depth: 0.028, face: .zero, reach: 0.4))
            folds.append(Fold(at: mix(a, b, 0.32), along: unit(b - a), low: -0.24, high: 0.24, gap: 0.15, depth: 0.026, face: V3(-x, 0, 0), reach: 0.6))
            folds.append(Fold(at: fist, along: unit(fist - c), low: -0.02, high: 0.34, gap: 0.062, depth: 0.014, face: V3(x, 0, 0), reach: 0.5))
            folds.append(Fold(at: k, along: V3(0, 1, 0), low: -0.26, high: 0.34, gap: 0.105, depth: 0.044, face: .zero, reach: 0.55))
            folds.append(Fold(at: n, along: V3(0, 1, 0), low: -0.10, high: 0.46, gap: 0.105, depth: 0.046, face: .zero, reach: 0.5))
            folds.append(Fold(at: t, along: V3(0, 0, 1), low: -0.1, high: 0.3, gap: 0.07, depth: 0.016, face: V3(0, 1, 0), reach: 0.42))
            folds.append(Fold(at: mix(h, k, 0.2) + V3(0, 0, -0.4), along: unit(V3(0.35 * x, 1, 0)), low: -0.3, high: 0.22, gap: 0.14, depth: 0.040, face: V3(0, 0, -1), reach: 0.7))
            folds.append(Fold(at: V3(0.86 * x * g, 3.35, 0), along: unit(V3(-0.5 * x, 1, 0.25)), low: -0.36, high: 0.3, gap: 0.145, depth: 0.034, face: V3(x, 0, 0), reach: 0.62))
        }
        func hit(_ p: V3) -> V3 { form.settle(p).0 }
        let spots: [(V3, V3)] = [
            (V3(0.85, 3.3, 0.7), V3(0.35, 2.75, 1.0)), (V3(-0.75, 3.95, -0.7), V3(-0.35, 3.1, -0.9)), (V3(0.25, 4.75, 1.3), V3(0.32, 4.28, 1.45)),
            (V3(-0.9, 3.85, 0.55), V3(-0.3, 3.45, 0.85)), (V3(0.95, 1.95, 0.4), V3(0.8, 1.5, 0.5)), (V3(-0.45, 2.6, 1.0), V3(0.0, 2.95, 1.05)),
            (V3(0.6, 4.3, -0.7), V3(0.95, 3.7, -0.6)), (V3(1.75, 3.35, 0.3), V3(1.9, 2.95, 0.2)), (V3(-1.75, 3.3, 0.2), V3(-1.65, 3.0, 0.3)),
            (V3(-0.3, 4.7, 1.2), V3(-0.38, 4.35, 1.2)), (V3(0.1, 3.9, -1.0), V3(-0.5, 3.4, -0.9)), (V3(0.75, 3.05, 0.75), V3(0.45, 3.3, 0.95)), (V3(-0.85, 1.9, 0.4), V3(-0.75, 1.45, 0.45))]
        for i in 0..<min(spots.count, plan.scars) {
            let big = dice.roll(0.02, 0.034)
            let soft: Float = spots[i].0.y > 4.5 ? 0.45 : 1
            scars.append(Scar(a: hit(spots[i].0 + dice.ball() * 0.08), b: hit(spots[i].1 + dice.ball() * 0.08), width: big * (0.4 + 0.6 * soft), depth: big * 1.1 * soft, open: 9))
        }
        let fresh: [(V3, V3)] = [(V3(0.7, 3.9, 0.8), V3(0.95, 3.45, 0.7)), (V3(-0.6, 2.95, 0.95), V3(-0.85, 2.65, 0.75)), (V3(-1.15, 4.3, 0.3), V3(-1.45, 3.75, 0.4)),
                                (V3(0.75, 2.0, 0.5), V3(0.95, 1.65, 0.35)), (V3(0.5, 3.6, -0.9), V3(0.85, 3.1, -0.8)), (V3(-0.7, 1.95, -0.4), V3(-0.85, 1.6, -0.2))]
        for (i, s) in fresh.enumerated() {
            scars.append(Scar(a: hit(s.0), b: hit(s.1), width: 0.032, depth: 0.03, open: 0.10 + Float(i) * 0.14))
        }
    }

    func skin(_ p: V3, _ n: V3, _ stuff: Int, _ ao: Float) -> Vert {
        var v = Vert(p: p, n: n, tint: plan.tint, ao: ao, grip: rest.bind(p))
        v.stuff = stuff
        let q = p + Float(plan.seed) * 3.17
        if stuff == Stuff.horn {
            let stain = noise(q * 22)
            let nail = p.y < 2.2
            v.tint = nail ? mix(V3(0.050, 0.043, 0.036), V3(0.115, 0.095, 0.074), stain) : mix(V3(0.19, 0.145, 0.085), V3(0.33, 0.275, 0.19), clip(stain * 0.7 + ramp(4.12, 4.4, p.y) * 0.5))
            v.rough = nail ? 0.5 : 0.34
            return v
        }
        if stuff == Stuff.eye {
            let side: Float = p.x > 0 ? 1 : -1
            let off = (p - V3(0, 4.42, 0.98) - V3(0.172 * side, 0.040, 0.335) * plan.head) / (0.062 * plan.head)
            v.a = off.x - 0.35 * side
            v.b = off.y
            v.ao = max(ao, 0.6)
            return v
        }
        let blotch = ramp(0.22, 0.78, noise(q * 0.9) * 0.55 + noise(q * 2.6) * 0.45)
        let fine = noise(q * 7.5)
        var c = plan.tint * (0.58 + 0.80 * blotch) * (0.86 + 0.28 * fine)
        let under = clip(0.5 - 0.5 * n.y) * 0.55 + ramp(0.3, 0.9, n.z) * ramp(2.3, 3.4, p.y) * 0.25
        c = mix(c, plan.pale, clip(under * (0.4 + 0.8 * noise(q * 1.7 + 4))) * 0.55)
        let face = ramp(1.12, 1.45, p.z) * ramp(3.9, 4.1, p.y)
        let ear = ramp(0.36, 0.44, abs(p.x)) * ramp(0.6, 0.74, p.z) * ramp(4.2, 4.35, p.y) * ramp(1.05, 0.95, p.z)
        let bare = ramp(0.52, 0.66, noise(q * 3.1 + 11)) * max(face, ear * 0.8, ramp(0.2, 0.7, n.z) * ramp(3.3, 3.8, p.y) * 0.6)
        c = mix(c, V3(0.185, 0.092, 0.070), bare * 0.6)
        let snout = ramp(1.40, 1.62, p.z) * ramp(3.9, 4.1, p.y), thin = max(snout, ear)
        c = mix(c, V3(0.135, 0.056, 0.043), thin * (0.45 + 0.35 * fine))
        c *= 1 - 0.28 * ramp(0.2, 0.9, n.y) * ramp(3.0, 4.2, p.y)
        let horny = max(ramp(0.40, 0.12, p.y), ramp(0.30, 0.18, simd_length(p - rest.pivot[Limb.leg(Limb.shin, 0)] - V3(0, 0, 0.26))), ramp(0.30, 0.18, simd_length(p - rest.pivot[Limb.leg(Limb.shin, 1)] - V3(0, 0, 0.26))))
        var knuckle: Float = 0
        for side in 0..<2 {
            knuckle = max(knuckle, ramp(0.34, 0.16, simd_length(p - rest.pivot[Limb.arm(Limb.fingers, side)])), ramp(0.26, 0.12, simd_length(p - rest.pivot[Limb.arm(Limb.fore, side)] + V3(0, 0, 0.2))))
        }
        let callus = clip(max(horny, knuckle) * (0.5 + 0.8 * fine))
        c = mix(c, V3(0.098, 0.052, 0.038), callus * 0.72)
        let sleeve = ramp(2.9, 1.7, p.y) * ramp(1.10, 1.35, abs(p.x)), stocking = ramp(1.75, 0.25, p.y)
        v.a = clip(stocking * (0.40 + 1.0 * noise(q * 2.2 + 3)) + sleeve * (0.12 + 0.75 * noise(q * 2.4 + 9)) + (1 - ao) * 0.30)
        v.b = callus
        var gash: Float = 0, order: Float = 2
        for s in scars {
            let d = s.b - s.a, w = p - s.a
            let t = clip(simd_dot(w, d) / simd_length_squared(d))
            let gap = simd_length(w - d * t)
            if s.open > 1 {
                c = mix(c, plan.pale * 1.25, ramp(s.width * 3, s.width * 0.6, gap) * 0.75)
            } else {
                let cut = ramp(0.13, 0.0, gap)
                let below = mix(s.a, s.b, 0.75)
                let run = ramp(1.5, 0.05, below.y - p.y) * step(p.y, below.y) * ramp(0.24, 0.02, abs(p.x - below.x + swell(V3(p.y * 3, s.open * 30, 0)) * 0.05)) * ramp(0.55, 0.15, abs(p.z - below.z))
                let most = max(cut, run * 0.55)
                if most > gash { gash = most; order = s.open }
            }
        }
        v.c = gash
        v.d = order
        v.e = clip(1 - p.y / 5.0) * 0.7 + 0.3 * (0.5 - 0.5 * n.y)
        v.tint = c
        let brow = ramp(1.05, 1.25, p.z) * ramp(4.42, 4.52, p.y) * ramp(4.78, 4.66, p.y)
        v.rough = 0.62 - 0.30 * max(snout, brow * 0.7)
        return v
    }
    private func step(_ a: Float, _ b: Float) -> Float { a < b ? 1 : 0 }

    func strap(_ mesh: Mesh, _ path: [V3], width: Float, thick: Float, lift: Float, tint: V3, stuff: Int = Stuff.leather, closed: Bool, cuts: Int, tag: Float) {
        var spots: [(V3, V3)] = path.map { form.settle($0) }
        for _ in 0..<2 {
            let old = spots
            for i in old.indices {
                let n = old.count - (closed ? 1 : 0)
                let a = closed ? old[(i % n + n - 1) % n].0 : old[max(0, i - 1)].0, b = closed ? old[(i % n + 1) % n].0 : old[min(old.count - 1, i + 1)].0
                spots[i].0 = mix(old[i].0, (a + b) * 0.5, 0.4)
            }
        }
        for i in spots.indices {
            let d = form.raw(spots[i].0)
            let n = form.normal(spots[i].0, 0.1)
            if d < 0 { spots[i].0 -= n * d }
            spots[i].1 = n
        }
        var rows: [[UInt32]] = []
        var length: Float = 0
        let last = spots.count - 1
        for i in spots.indices {
            let a = i > 0 ? spots[i - 1].0 : (closed ? spots[last - 1].0 : spots[0].0)
            let b = i < last ? spots[i + 1].0 : (closed ? spots[1].0 : spots[last].0)
            let axis = unit(b - a), n = across(spots[i].1, axis), side = simd_cross(axis, n)
            if i > 0 { length += simd_distance(spots[i].0, spots[i - 1].0) }
            let grip = rest.bind(spots[i].0, hard: false)
            var row: [UInt32] = []
            let edge = 1 + 0.07 * swell(V3(length * 3, tag, 1))
            for c in 0...cuts {
                let u = Float(c) / Float(cuts) * 2 - 1
                var p = spots[i].0 + side * (u * width * 0.5 * edge)
                let d = form.raw(p)
                p -= form.normal(p, 0.08) * min(0.05, max(-0.08, d)) * 0.85
                let round = 1 - pow(abs(u), 10) * 0.12
                var v = Vert(p: p + n * (lift + thick * round), n: unit(n + side * (pow(abs(u), 9) * (u < 0 ? -1 : 1) * 0.22)), tint: tint, ao: 0.92, grip: grip)
                v.stuff = stuff
                v.rough = 0.6
                v.a = length
                v.b = u
                v.c = width
                v.d = tag
                var rim = v
                rim.n = u < 0 ? -side : side
                rim.b = u * 1.3
                var foot = rim
                foot.p = p - n * 0.03
                foot.ao = 0.35
                if c == 0, cuts > 2 { row += [mesh.add(foot), mesh.add(rim)] }
                row.append(mesh.add(v))
                if c == cuts, cuts > 2 { row += [mesh.add(rim), mesh.add(foot)] }
            }
            rows.append(row)
        }
        for i in 1..<rows.count {
            for k in 1..<rows[i].count where cuts == 2 || (k != 2 && k != rows[i].count - 2) { mesh.quad(rows[i - 1][k - 1], rows[i - 1][k], rows[i][k], rows[i][k - 1]) }
        }
    }

    func rope(_ mesh: Mesh, _ points: [V3], _ r: Float, sides: Int, tint: V3 = V3(0.20, 0.150, 0.092), grip: ((V3) -> Grip)? = nil) {
        mesh.tube(points, points.map { _ in r }, sides: sides) { _, p, n, u, l in
            var v = Vert(p: p, n: n, tint: tint, ao: 0.8, grip: grip?(p) ?? self.rest.bind(p, hard: true))
            v.stuff = Stuff.rope
            v.rough = 0.86
            v.a = l
            v.b = u
            v.c = r
            return v
        }
    }

    func ring(_ mesh: Mesh, _ c: V3, _ n: V3, _ up: V3, _ r: Float, _ wire: Float, sides: Int, grip: Grip) {
        let y = across(up, n), x = simd_cross(y, n)
        let steps = max(6, sides * 2)
        let points = (0...steps).map { i -> V3 in
            let a = Float(i) / Float(steps) * 2 * .pi
            return c + x * (cos(a) * r) + y * (sin(a) * r)
        }
        mesh.tube(points, points.map { _ in wire }, sides: max(4, sides - 2), cap: false) { _, p, n, u, l in
            var v = Vert(p: p, n: n, tint: V3(0.075, 0.062, 0.052), ao: 0.8, grip: grip)
            v.stuff = Stuff.iron
            v.rough = 0.5
            v.a = l
            v.b = u
            return v
        }
    }

    func gear(_ mesh: Mesh, _ level: Int) {
        let g = plan.girth, steps = [6, 4, 1][min(2, level)], cuts = [6, 4, 2][min(2, level)], sides = [10, 6, 4][min(2, level)]
        let hide = V3(0.088, 0.058, 0.038), dark = V3(0.052, 0.037, 0.027)
        let collar = [V3(0, 4.85, -0.55), V3(0.62 * g, 4.55, -0.45), V3(0.86 * g, 4.25, 0.18), V3(0.72 * g, 3.72, 0.78), V3(0.36, 3.34, 0.92), V3(0, 3.22, 0.95),
                      V3(-0.36, 3.34, 0.92), V3(-0.72 * g, 3.72, 0.78), V3(-0.86 * g, 4.25, 0.18), V3(-0.62 * g, 4.55, -0.45)]
        let girth = (0..<12).map { i -> V3 in
            let a = Float(i) / 12 * 2 * .pi
            return V3(sin(a) * 1.05 * g, 3.02 + cos(a) * 0.05 - 0.04, cos(a) * 0.95)
        }
        let belt = (0..<12).map { i -> V3 in
            let a = Float(i) / 12 * 2 * .pi
            return V3(sin(a) * 1.0 * g, 2.44 - cos(a) * 0.07, cos(a) * 0.92)
        }
        let heavy = kind == .hauler || kind == .elder
        if kind != .quarrier {
            strap(mesh, curve(collar, steps, closed: true), width: heavy ? 0.36 : 0.24, thick: 0.045, lift: 0.0, tint: hide, closed: true, cuts: cuts, tag: 1)
            if heavy && level < 2 { strap(mesh, curve(collar, steps, closed: true), width: 0.15, thick: 0.035, lift: 0.045, tint: dark, closed: true, cuts: cuts, tag: 2) }
            strap(mesh, curve(girth, steps, closed: true), width: heavy ? 0.24 : 0.16, thick: 0.04, lift: 0, tint: hide * 0.9, closed: true, cuts: cuts, tag: 3)
            for x in [Float(1), -1] {
                strap(mesh, curve([V3(0.70 * g * x, 4.4, -0.42), V3(0.62 * g * x, 3.9, -0.9), V3(0.60 * g * x, 3.4, -0.9), V3(0.66 * g * x, 3.02, -0.8)], steps), width: 0.15, thick: 0.035, lift: 0.01, tint: dark, closed: false, cuts: cuts, tag: 4 + x)
            }
        } else {
            strap(mesh, curve([V3(0.75, 4.45, 0.1), V3(0.35, 3.75, 0.85), V3(-0.3, 3.1, 1.0), V3(-0.9, 2.75, 0.4), V3(-0.8, 2.75, -0.5), V3(-0.1, 3.4, -0.95), V3(0.55, 4.2, -0.7)], steps, closed: true), width: 0.30, thick: 0.045, lift: 0, tint: hide, closed: true, cuts: cuts, tag: 6)
        }
        strap(mesh, curve(belt, steps, closed: true), width: 0.27, thick: 0.05, lift: 0.01, tint: dark * 1.15, closed: true, cuts: cuts, tag: 7)
        if level < 3 {
            for x in [Float(1), -1] {
                for y in [Float(3.02), 3.78] {
                    let spot = form.settle(V3((y < 3.5 ? 0.95 : 0.80) * g * x, y, y < 3.5 ? -0.45 : 0.62))
                    ring(mesh, spot.0 + spot.1 * 0.055 - V3(0, 0.06, 0), unit(spot.1 + V3(0, 0.25, 0)), V3(0, 1, 0), 0.10, 0.022, sides: sides, grip: rest.bind(spot.0, hard: true))
                    if y < 3.5 { anchors.append(spot.0 + spot.1 * 0.09 - V3(0, 0.12, 0)) }
                }
            }
        }
        if level < 2 {
            for i in 0..<(level == 0 ? 3 : 1) {
                let up = Float(i) * 0.055 - 0.05
                let loop = (0..<14).map { k -> V3 in
                    let a = Float(k) / 14 * 2 * .pi
                    let t = form.settle(V3(sin(a) * 1.0 * g, 2.46 + up + 0.05 * sin(a * 2 + Float(i)), cos(a) * 0.95), lift: 0.09)
                    return t.0
                }
                rope(mesh, curve(loop, steps / 2 + 1, closed: true), 0.030, sides: sides - 2)
            }
            for side in 0..<2 {
                let a = rest.pivot[Limb.arm(Limb.fore, side)], b = rest.pivot[Limb.arm(Limb.hand, side)]
                let axis = unit(b - a), x = across(V3(1, 0, 0), axis), y = simd_cross(axis, x)
                let turns = level == 0 ? 5 : 4
                if kind == .hauler || side == 0 {
                    let wrap = (0...(turns * 10)).map { k -> V3 in
                        let t = Float(k) / 10, w = t * 2 * .pi
                        let c = mix(a, b, 0.70 + 0.045 * t)
                        return form.settle(c + (x * cos(w) + y * sin(w)) * 0.24, lift: 0.022).0
                    }
                    rope(mesh, wrap, 0.026, sides: sides - 3)
                }
            }
        }
        flaps(mesh, level)
        if plan.mane > 0 && level < 3 { mane(mesh, level) }
        if level < 3 { arrows(mesh, level) }
    }

    private func flaps(_ mesh: Mesh, _ level: Int) {
        let g = plan.girth, around = [120, 60, 30][min(2, level)], down = [14, 8, 4][min(2, level)]
        var rows: [[UInt32]] = []
        var spots: [[V3]] = []
        for i in 0...around {
            let a = Float(i % around) / Float(around) * 2 * .pi
            let hang = 0.78 + 0.34 * abs(cos(a)) + 0.10 * swell(V3(sin(a) * 4, cos(a) * 4, Float(plan.seed)))
            let rag = hash(Int32(i % around * 120 / around / 3), 7, Int32(plan.seed)), notch = pow(clip(swell(V3(sin(a) * 7, cos(a) * 7, Float(plan.seed) + 3)) * 0.5 + 0.5), 5)
            let tear = 0.10 * rag - 0.62 * notch + 0.05 * hash(Int32(i % around), 3, 9)
            let ply = 0.5 + 0.5 * sin(a * 10 + sin(a * 3 + Float(plan.seed)) * 1.1), crease = pow(ply, 0.6)
            let top = form.settle(V3(sin(a) * 1.0 * g, 2.42 - cos(a) * 0.07, cos(a) * 0.9), lift: 0.05)
            let out = unit(V3(top.1.x, 0, top.1.z))
            var column: [V3] = []
            for k in 0...down {
                let t = Float(k) / Float(down)
                let tuck = 1 - abs(sin(a * 15 + sin(a * 4 + Float(plan.seed)) * 1.3 + t * 0.5)), fold = (crease - 0.55) * (0.035 + 0.15 * ramp(0, 0.7, t)) - pow(tuck, 5) * 0.040 * ramp(0.02, 0.25, t) + sin(a * 23 + t * 3) * 0.012 * t
                var p = top.0 - V3(0, (hang + tear * t) * t, 0) + out * (fold + 0.075 * t)
                let d = form.raw(p)
                if d < 0.05 { p += unit(V3(form.normal(p, 0.1).x, 0, form.normal(p, 0.1).z)) * (0.05 - d) }
                column.append(p)
            }
            spots.append(column)
        }
        for shell in 0..<2 {
            rows.removeAll()
            for i in 0...around {
                let a = Float(i % around) / Float(around) * 2 * .pi
                var row: [UInt32] = []
                for k in 0...down {
                    let l = spots[(i + around - 1) % around][k], r = spots[(i + 1) % around][k]
                    let u = spots[i][max(0, k - 1)], d = spots[i][min(down, k + 1)]
                    var n = unit(simd_cross(r - l, u - d))
                    if simd_dot(n, V3(sin(a), 0, cos(a))) < 0 { n = -n }
                    let t = Float(k) / Float(down)
                    let slot = (a - .pi / 6) / (.pi / 3)
                    let at = slot.rounded(.down), share = slot - at
                    let one = ((Int(at) % 6) + 6) % 6, two = (one + 1) % 6
                    let sway = ramp(-0.12, 0.28, t)
                    var v = Vert(p: spots[i][k] - (shell == 1 ? n * (0.020 - 0.013 * ramp(0.55, 1, t)) : .zero), n: shell == 0 ? n : -n)
                    let base = rest.bind(spots[i][0], hard: true)
                    var list: [(Int, Float)] = [(Limb.flap + one, sway * (1 - share)), (Limb.flap + two, sway * share)]
                    for c in 0..<4 where base.a[c] > 0 { list.append((Int(base.a[c]), (base.a[c] - base.a[c].rounded(.down)) * (1 - sway))) }
                    v.grip = Grip(list)
                    let patch = hash(Int32(a * 2.2), Int32(t * 2), 5), dip = pow(0.5 + 0.5 * sin(a * 10 + sin(a * 3 + Float(plan.seed)) * 1.1), 0.6)
                    v.tint = mix(V3(0.165, 0.126, 0.090), V3(0.235, 0.188, 0.138), patch) * (1 - 0.30 * t)
                    v.stuff = Stuff.sack
                    v.rough = 0.85
                    v.ao = shell == 0 ? mix(0.7, 0.98, t) * mix(0.42, 1, dip) : 0.25
                    v.a = a * 0.9
                    v.b = t * 1.0
                    v.c = ramp(0.4, 1, t)
                    row.append(mesh.add(v))
                }
                rows.append(row)
            }
            for i in 1...around {
                for k in 1...down {
                    if shell == 0 { mesh.quad(rows[i - 1][k - 1], rows[i - 1][k], rows[i][k], rows[i][k - 1]) } else { mesh.quad(rows[i][k - 1], rows[i][k], rows[i - 1][k], rows[i - 1][k - 1]) }
                }
            }
        }
    }

    private func mane(_ mesh: Mesh, _ level: Int) {
        var d = Dice(plan.seed + 5)
        let count = Int(Float([420, 190, 38][level]) * plan.mane)
        for _ in 0..<count {
            let t = d.roll()
            let side = (d.roll() + d.roll() - 1) * 0.55 * (1.2 - 0.5 * t)
            let seed = V3(side, 5.2, -0.65 + t * 1.45)
            let start = form.settle(seed + V3(0, 0.1, 0))
            if start.0.y < 3.9 { continue }
            var p = start.0 - start.1 * 0.02
            var dir = unit(start.1 * 0.8 + V3(side * 0.9, 0.05, -0.35) + d.ball() * 0.35)
            let long = d.roll(0.22, 0.5) * (1 - 0.35 * t)
            let steps = level == 0 ? 6 : 3
            var points = [p]
            for _ in 0..<steps {
                p += dir * (long / Float(steps))
                let gap = form.raw(p)
                if gap < 0.03 { p += form.normal(p, 0.05) * (0.03 - gap) }
                points.append(p)
                dir = unit(dir + V3(0, -0.42, 0) + d.ball() * 0.10)
            }
            let fat = d.roll(0.012, 0.024) * [1, 1.5, 3.6][level]
            let grip = rest.bind(start.0, hard: true)
            let dark = d.roll(0.5, 1.3)
            mesh.tube(points, points.indices.map { fat * (1 - pow(Float($0) / Float(steps), 1.6) * 0.92) }, sides: 3, cap: false) { i, p, n, u, l in
                var v = Vert(p: p, n: unit(n + start.1), tint: V3(0.040, 0.031, 0.024) * dark, ao: i == 0 ? 0.4 : 0.85, grip: grip)
                v.stuff = Stuff.hair
                v.rough = 0.42
                v.a = u
                v.b = l
                return v
            }
        }
    }

    private func arrows(_ mesh: Mesh, _ level: Int) {
        var d = Dice(plan.seed + 91)
        for i in 0..<11 {
            let a = d.roll(-1.2, 1.2) + (i % 4 == 3 ? .pi : 0)
            let spot = form.settle(V3(sin(a) * 1.3, d.roll(2.7, 4.3), cos(a) * 1.2))
            let dir = unit(spot.1 + V3(0, 0.35, 0) + d.ball() * 0.4)
            let grip = rest.bind(spot.0, hard: true)
            let long = d.roll(0.35, 0.72), when = 0.12 + Float(i) * 0.075
            let points = [spot.0 - dir * 0.05, spot.0 + dir * long]
            mesh.tube(points, [0.011, 0.011], sides: 4) { _, p, n, u, l in
                var v = Vert(p: p, n: n, tint: V3(0.20, 0.145, 0.090), ao: 0.9, grip: grip)
                v.stuff = Stuff.shaft
                v.d = when
                return v
            }
            if long > 0.55 {
                let side = across(V3(1, 0.3, 0), dir)
                for turn in 0..<3 {
                    let out = spin(Float(turn) * 2.094, dir) * side
                    let tip = points[1]
                    var ids: [UInt32] = []
                    for q in [tip - dir * 0.20, tip - dir * 0.17 + out * 0.045, tip - dir * 0.03 + out * 0.045, tip - dir * 0.02] {
                        var v = Vert(p: q, n: simd_cross(out, dir), tint: V3(0.23, 0.215, 0.19), ao: 0.9, grip: grip)
                        v.stuff = Stuff.shaft
                        v.d = when
                        ids.append(mesh.add(v))
                    }
                    mesh.quad(ids[0], ids[1], ids[2], ids[3])
                    mesh.quad(ids[3], ids[2], ids[1], ids[0])
                }
            }
        }
    }

    func weapon(_ mesh: Mesh, _ cell: Float, _ level: Int) {
        let f = Form()
        var d = Dice(plan.seed + 300)
        let grip = Grip(Limb.weapon)
        var tint = V3(0.120, 0.092, 0.066)
        switch plan.arms {
        case 0, 3:
            let long: Float = plan.arms == 0 ? 2.5 : 2.9
            f.cone(V3(0.02, -0.75, 0), V3(-0.02, long * 0.45, 0.03), 0.085, 0.115, 0.05, Stuff.timber)
            f.cone(V3(-0.02, long * 0.45, 0.03), V3(0.03, long, 0), 0.115, 0.165, 0.05, Stuff.timber)
            if plan.arms == 0 {
                f.egg(V3(0.02, long + 0.02, 0), V3(0.52, 0.36, 0.38), 0.03, Stuff.stone, turn: spin(0.15, V3(0, 0, 1)))
                f.egg(V3(0.30, long + 0.10, 0.05), V3(0.30, 0.28, 0.30), 0.05, Stuff.stone)
                f.egg(V3(-0.32, long - 0.04, -0.06), V3(0.27, 0.27, 0.26), 0.05, Stuff.stone)
            } else {
                f.cone(V3(0.03, long, 0), V3(0.10, long + 0.42, 0.05), 0.17, 0.26, 0.08, Stuff.timber)
                for i in 0..<7 {
                    let a = Float(i) * 2.4, y = long + 0.45 - Float(i) * 0.17
                    f.cone(V3(0.05, y, 0), V3(0.05 + cos(a) * 0.52, y + d.roll(-0.1, 0.22), sin(a) * 0.52), 0.13, 0.035, 0.06, Stuff.timber)
                }
            }
        case 1:
            f.cone(V3(0, -1.5, 0), V3(0.03, 1.2, 0.02), 0.20, 0.235, 0.05, Stuff.timber)
            f.cone(V3(0.03, 1.2, 0.02), V3(0, 2.5, 0), 0.235, 0.27, 0.05, Stuff.timber)
            f.egg(V3(0, 2.62, 0), V3(0.30, 0.24, 0.30), 0.04, Stuff.iron)
            for i in 0..<4 {
                let a = Float(i) * 2.1 + 0.4, y = -0.9 + Float(i) * 0.75
                f.cone(V3(0, y, 0), V3(cos(a) * 0.36, y + 0.12, sin(a) * 0.36), 0.085, 0.060, 0.05, Stuff.timber)
            }
            for y in [Float(2.25), 1.7, -1.25] { f.cone(V3(0.02, y - 0.05, 0.0), V3(0.02, y + 0.05, 0.0), 0.262, 0.262, 0.0, Stuff.iron) }
        default:
            f.cone(V3(0, -0.6, 0), V3(0.05, 1.5, 0), 0.075, 0.10, 0.05, Stuff.timber)
            f.cone(V3(0.05, 1.5, 0), V3(0.10, 2.35, 0.02), 0.10, 0.12, 0.05, Stuff.timber)
            f.egg(V3(0.30, 2.05, 0), V3(0.62, 0.34, 0.15), 0.02, Stuff.stone, turn: spin(0.10, V3(0, 0, 1)))
            f.egg(V3(0.62, 2.02, 0), V3(0.34, 0.46, 0.105), 0.05, Stuff.stone)
            tint = V3(0.105, 0.085, 0.062)
        }
        f.depth = 0.05
        f.relief = { p in
            let rock = abs(swell(p * 3.1 + 7)) * 0.05 + swell(p * 9) * 0.012
            let y = p.y, a = atan2(p.z, p.x)
            let wood = swell(V3(a * 3.5, y * 1.3, 2)) * 0.012 + swell(V3(a * 9, y * 2.2, 5)) * 0.006
            return simd_length(V2(p.x, p.z)) > 0.29 ? rock : wood
        }
        f.cast(into: mesh, cell: cell) { p, n, stuff, ao in
            var v = Vert(p: p, n: n, tint: tint, ao: ao, grip: grip)
            v.stuff = stuff
            v.rough = 0.8
            if stuff == Stuff.stone { v.tint = V3(0.165, 0.158, 0.148) * (0.75 + 0.5 * noise(p * 2.7)) }
            if stuff == Stuff.iron { v.tint = V3(0.085, 0.068, 0.055); v.rough = 0.55 }
            return v
        }
        if level < 2 {
            let turns: [(Float, Float, Int)] = plan.arms == 0 ? [(2.12, 0.19, 5), (2.42, 0.40, 3)] : plan.arms == 2 ? [(1.62, 0.15, 7), (2.3, 0.18, 3)] : [(-0.1, plan.arms == 1 ? 0.25 : 0.125, 6)]
            for (y, r, n) in turns {
                let points = (0...(n * 18)).map { k -> V3 in
                    let t = Float(k) / 18, a = t * 2 * .pi
                    let p = f.settle(V3(cos(a) * r * 1.5 + 0.03, y + t * 0.052, sin(a) * r * 1.5), lift: 0.018)
                    return p.0
                }
                rope(mesh, points, 0.027, sides: level == 0 ? 7 : 4, grip: { _ in grip })
            }
        }
    }

    func rock(_ mesh: Mesh, _ cell: Float) {
        let f = Form(), grip = Grip(Limb.load)
        f.egg(V3(0, 0, 0), V3(0.46, 0.38, 0.42), 0.05, Stuff.stone)
        f.egg(V3(0.16, 0.10, 0.10), V3(0.33, 0.32, 0.30), 0.04, Stuff.stone)
        f.egg(V3(-0.18, -0.06, -0.08), V3(0.32, 0.29, 0.34), 0.04, Stuff.stone)
        f.depth = 0.06
        f.relief = { p in abs(swell(p * 3.3 + 3)) * 0.06 - 0.02 + swell(p * 10) * 0.012 }
        f.cast(into: mesh, cell: cell) { p, n, stuff, ao in
            var v = Vert(p: p, n: n, tint: V3(0.170, 0.162, 0.150) * (0.7 + 0.6 * noise(p * 3)), ao: ao, grip: grip)
            v.stuff = stuff
            v.rough = 0.85
            return v
        }
    }

    func build(_ level: Int) -> Mesh {
        let mesh = Mesh()
        let cell: Float = [0.026, 0.055, 0.158, 0.29][level]
        form.cast(into: mesh, cell: cell) { [self] p, n, stuff, ao in skin(p, n, stuff, ao) }
        weapon(mesh, max(0.02, cell * 0.9), level)
        rock(mesh, max(0.03, cell))
        gear(mesh, min(2, level))
        return mesh
    }
}

private enum Root {
    static let bole = 0, waist = 1, crown = 2, leader = 3, leg = 4, arm = 19, limb = 27, load = 40, count = 64
}

private typealias Near = (gap: Float, along: Float, axis: V3, foot: V3, radius: Float)

private struct Wood {
    struct Bit {
        let a: V3, d: V3, way: V3
        let span: Float, thick: (Float, Float), at: (Float, Float)
    }
    let bits: UnsafeBufferPointer<Bit>
    let middle: V3, half: V3
    let widest: Float

    init(_ points: [V3], _ radii: [Float], _ lengths: [Float]) {
        let made = (1..<points.count).map { i -> Bit in
            let d = points[i] - points[i - 1]
            return Bit(a: points[i - 1], d: d, way: unit(d), span: max(1e-6, simd_length_squared(d)), thick: (radii[i - 1], radii[i]), at: (lengths[i - 1], lengths[i]))
        }
        let room = UnsafeMutableBufferPointer<Bit>.allocate(capacity: made.count)
        _ = room.initialize(from: made)
        bits = UnsafeBufferPointer(room)
        let low = points.reduce(points[0]) { simd_min($0, $1) }, high = points.reduce(points[0]) { simd_max($0, $1) }
        middle = (low + high) * 0.5
        half = (high - low) * 0.5
        widest = radii.max()!
    }

    @inline(__always) func least(_ p: V3) -> Float { simd_length(simd_max(simd_abs(p - middle) - half, .zero)) - widest - 0.001 }

    @inline(__always) func gap(_ p: V3) -> (Float, Float) {
        var low: Float = 1e9, wide: Float = 1
        for i in 0..<bits.count {
            let b = bits[i]
            let t = clip(simd_dot(p - b.a, b.d) / b.span)
            let r = mix(b.thick.0, b.thick.1, t)
            let gap = simd_distance(p, b.a + b.d * t) - r
            if gap < low { low = gap; wide = r }
        }
        return (low, wide)
    }

    func near(_ p: V3, _ low: Float, _ wide: Float) -> Near {
        let band = 0.05 + wide * 0.45
        var along: Float = 0, axis = V3.zero, foot = V3.zero, share: Float = 0
        for i in 0..<bits.count {
            let b = bits[i]
            let free = simd_dot(p - b.a, b.d) / b.span
            let t = clip(free)
            let gap = simd_distance(p, b.a + b.d * t) - mix(b.thick.0, b.thick.1, t)
            guard gap < low + band else { continue }
            let w = pow(1 - (gap - low) / band, 2) + 1e-4
            let u = min(1.7, max(-0.7, free))
            along += w * mix(b.at.0, b.at.1, u)
            axis += b.way * w
            foot += (b.a + b.d * u) * w
            share += w
        }
        return (low, along / share, unit(axis), foot / share, wide)
    }
}

private final class Bough {
    var points: [V3]
    var radii: [Float]
    var lengths: [Float] = [0]
    var stops: [(Float, Int)]
    var turns: Float
    var frame: V3
    let tag: Int

    let wood: Wood

    init(_ points: [V3], _ radii: [Float], _ stops: [(Float, Int)], tag: Int) {
        self.points = points
        self.radii = radii
        self.stops = stops
        self.tag = tag
        for i in 1..<points.count { lengths.append(lengths[i - 1] + simd_distance(points[i], points[i - 1])) }
        wood = Wood(points, radii, lengths)
        turns = max(1, (radii.max()! * 2 * .pi / 1.5).rounded())
        frame = across(V3(0.3, 0.1, 1), unit(points[points.count - 1] - points[0]))
    }

    func grip(_ along: Float) -> [(Int, Float)] {
        let u = along / lengths[lengths.count - 1]
        if u <= stops[0].0 { return [(stops[0].1, 1)] }
        for i in 1..<max(1, stops.count) where u < stops[i].0 {
            let t = ramp(stops[i - 1].0, stops[i].0, u)
            return [(stops[i - 1].1, 1 - t), (stops[i].1, t)]
        }
        return [(stops[stops.count - 1].1, 1)]
    }
}

private struct WardenPlan {
    var legs = 5
    var girth: Float = 1.05
    var waist: Float = 0.92
    var low: Float = 1.65
    var top: Float = 5.0
    var arm: Float = 4.3
    var reach: Float = 1
    var limbs = 5
    var limbLong: Float = 2.7
    var rise: Float = 0.75
    var twist: Float = 0.12
    var tint = V3(0.150, 0.128, 0.106)
    var moss: Float = 0.6
    var leaf = 0
    var leaves: Float = 1
    var seed = 5

    static func of(_ kind: GiantKind) -> WardenPlan {
        var p = WardenPlan()
        switch kind {
        case .oak: break
        case .yew:
            p.legs = 5; p.girth = 1.22; p.waist = 1.0; p.low = 1.45; p.top = 3.9; p.arm = 3.5; p.reach = 1.05; p.limbs = 6; p.limbLong = 2.5; p.rise = 0.42
            p.twist = 0.5; p.tint = V3(0.148, 0.098, 0.074); p.moss = 0.42; p.leaf = 1; p.leaves = 1.7; p.seed = 17
        default:
            p.legs = 4; p.girth = 0.86; p.waist = 0.66; p.low = 1.95; p.top = 8.4; p.arm = 5.25; p.reach = 1.12; p.limbs = 6; p.limbLong = 2.3; p.rise = 0.05
            p.twist = 0.06; p.tint = V3(0.165, 0.112, 0.082); p.moss = 0.34; p.leaf = 2; p.leaves = 1.3; p.seed = 29
        }
        return p
    }
}

private final class WardenSmith {
    let kind: GiantKind
    let plan: WardenPlan
    let form = Form()
    var boughs: [Bough] = []
    private(set) var woods = UnsafeBufferPointer<Wood>(start: nil, count: 0)
    var pivot = [V3](repeating: .zero, count: Root.count)
    var hollows: [Blob] = []
    var limbs: [(start: V3, dir: V3, radius: Float, a: Int, b: Int, dead: Bool, seed: Int)] = []
    var dice: Dice

    init(_ kind: GiantKind) {
        self.kind = kind
        plan = WardenPlan.of(kind)
        dice = Dice(plan.seed)
        frame()
        let room = UnsafeMutableBufferPointer<Wood>.allocate(capacity: boughs.count)
        _ = room.initialize(from: boughs.map(\.wood))
        woods = UnsafeBufferPointer(room)
        let list = woods, species = plan.leaf, seed = Float(plan.seed)
        form.depth = 0.12
        form.relief = { p in WardenSmith.relief(p, list, species, seed) }
    }

    private static func nearest(_ p: V3, _ list: UnsafeBufferPointer<Wood>) -> (Int, Float, Near) {
        var (best, wide) = list[0].gap(p), who = 0
        var second: Float = 1e9
        for i in 1..<list.count where list[i].least(p) < second {
            let (gap, r) = list[i].gap(p)
            if gap < best { second = best; best = gap; wide = r; who = i } else { second = min(second, gap) }
        }
        return (who, second - best, list[who].near(p, best, wide))
    }

    static func relief(_ p: V3, _ list: UnsafeBufferPointer<Wood>, _ species: Int, _ seed: Float) -> Float {
        let (who, room, n) = nearest(p, list)
        let away = p - n.foot
        let flat = unit(away - n.axis * simd_dot(away, n.axis))
        let size = min(1, n.radius / 0.8)
        let slide = n.along
        let wrap = flat * max(0.25, n.radius)
        let lean = seed + Float(who) * 13.7
        var out = swell(p * 1.5 + lean) * 0.055 * size + swell(p * 4.2 + lean) * 0.018 * size
        let keep = ramp(0.0, 0.16, room) * 0.8 + 0.2
        let coil = V3(swell(V3(slide * 0.9, lean, 2)), swell(V3(slide * 0.9, lean, 8)), swell(V3(slide * 0.9, lean, 15))) * 0.10
        if species == 0 {
            let q = (wrap + coil) * 6.4 + n.axis * (slide * 1.25) + lean
            let a = 1 - abs(swell(q)), b = 1 - abs(swell(q * 1.9 + 5))
            let groove = pow(a, 5) * 0.75 + pow(b, 6) * 0.35
            out += (0.022 - 0.070 * min(1, groove)) * keep * (0.25 + 0.75 * size)
        } else if species == 1 {
            let angle = atan2(simd_dot(flat, V3(0, 0, 1)), simd_dot(flat, V3(1, 0, 0)))
            let flute = sin(angle * 6 + slide * 0.55 + swell(p * 0.8 + lean) * 1.6)
            out += (abs(flute) - 0.55) * 0.12 * size * keep
            let q = (wrap + coil) * 8 + n.axis * (slide * 0.9) + lean
            out -= pow(1 - abs(swell(q)), 7) * 0.028 * keep
        } else {
            let q = (wrap + coil) * 5.2 + n.axis * (slide * 2.3) + lean
            let a = 1 - abs(swell(q)), b = 1 - abs(swell(q * 1.35 + 9))
            let groove = max(pow(a, 6), pow(b, 6) * 0.8)
            let step = swell(q * 0.9 + 3) * 0.018
            out += (0.016 + step - 0.056 * groove) * keep * (0.3 + 0.7 * size)
        }
        return max(-0.115, min(0.115, out))
    }

    private func bough(_ keys: [V3], _ radii: [Float], _ stops: [(Float, Int)], steps: Int = 3, k: Float = 0.14, wander: Float = 0.05) {
        var points = curve(keys, steps)
        var sizes: [Float] = []
        for i in points.indices {
            let t = Float(i) / Float(points.count - 1) * Float(radii.count - 1)
            let at = min(radii.count - 2, Int(t))
            sizes.append(mix(radii[at], radii[at + 1], t - Float(at)) * dice.roll(0.94, 1.07))
            if i > 0 && i < points.count - 1 { points[i] += dice.ball() * wander }
        }
        let tag = boughs.count
        boughs.append(Bough(points, sizes, stops, tag: tag))
        for i in 1..<points.count { form.cone(points[i - 1], points[i], sizes[i - 1], sizes[i], k, Stuff.bark, tag: tag) }
    }

    private func frame() {
        let g = plan.girth, w = plan.waist, low = plan.low, top = plan.top
        let mid = (low + top) * 0.5
        pivot[Root.bole] = V3(0, low, 0)
        pivot[Root.waist] = V3(0, mix(low, top, 0.38), 0)
        pivot[Root.crown] = V3(0.03, mix(low, top, 0.80), -0.03)
        pivot[Root.leader] = V3(0.06, top + 0.1, 0)
        let sway = plan.leaf == 1 ? Float(0.10) : 0.16
        var trunk = [V3(0, low - 0.35, 0), V3(0.05, low + 0.3, 0.03), V3(-sway, mid, -0.05), V3(sway * 0.4, mix(mid, top, 0.6), 0.05), V3(0.06, top, -0.02)]
        var girths: [Float] = [g * 0.80, g, w, w * 1.04, w * 0.78]
        if plan.leaf == 2 {
            trunk = [V3(0, low - 0.35, 0), V3(0.05, low + 0.4, 0.03), V3(-0.18, 4.2, -0.08), V3(0.08, 6.0, 0.05), V3(0.22, 7.4, -0.02), V3(0.12, 9.2, -0.1)]
            girths = [g * 0.82, g, w * 1.08, w, w * 0.78, w * 0.44]
        }
        let line = trunk[trunk.count - 1].y - trunk[0].y
        func level(_ y: Float) -> Float { (y - trunk[0].y) / line }
        bough(trunk, girths, [(level(low + 0.1), Root.bole), (level(pivot[Root.waist].y + 0.2), Root.waist), (level(pivot[Root.crown].y), Root.crown), (1.0, Root.leader)], steps: 4, k: 0.3)
        if plan.leaf == 2 {
            for i in 0..<9 {
                let a = Float(i) * 2.4, h = dice.roll(0.25, 1.05)
                let from = V3(0.12 + sin(a) * 0.16, 9.0, -0.1 + cos(a) * 0.16)
                form.cone(from, from + V3(sin(a) * 0.12, h, cos(a) * 0.12), 0.13, 0.018, 0.02, Stuff.bark, flat: 0.5, side: V3(cos(a), 0, -sin(a)))
            }
            form.egg(V3(0.12, 9.55, -0.1), V3(0.17, 0.42, 0.17), 0.05, Stuff.bark, cut: true)
        }
        if plan.leaf == 1 {
            for i in 0..<5 {
                let a = Float(i) * 1.29 + 0.5
                let turn = plan.twist
                let r: Float = 0.62
                func at(_ y: Float, _ s: Float) -> V3 { V3(sin(a + (y - low) * turn) * r * s, y, cos(a + (y - low) * turn) * r * s) }
                bough([at(low - 0.3, 1.15), at(low + 0.6, 1.0), at(mid, 0.88), at(top - 0.2, 1.05), at(top + 0.5, 1.4)], [0.52, 0.50, 0.40, 0.36, 0.24],
                      [(0.15, Root.bole), (0.45, Root.waist), (0.8, Root.crown)], k: 0.10)
            }
        }
        for i in 0..<plan.legs {
            let a = (Float(i) + 0.5) / Float(plan.legs) * 2 * .pi + dice.roll(-0.20, 0.20)
            let out = V3(sin(a), 0, cos(a)), side = V3(cos(a), 0, -sin(a))
            let hip = out * (g * 0.66) + V3(0, low + 0.10, 0)
            let knee = out * (g * 0.55 + 0.95) + V3(0, low * 0.80, 0) + side * dice.roll(-0.25, 0.25)
            let ankle = out * (g * 0.55 + 1.75) + V3(0, 0.36, 0) + side * dice.roll(-0.3, 0.3)
            let bone = Root.leg + i * 3
            pivot[bone] = hip
            pivot[bone + 1] = knee
            pivot[bone + 2] = ankle
            let thick = g * dice.roll(0.36, 0.48)
            let crest = out * (w * 0.55) + V3(0, low + dice.roll(1.5, 2.2), 0) + side * dice.roll(-0.25, 0.25)
            form.cone(crest, knee + V3(0, 0.02, 0), thick * 0.75, thick * 0.80, 0.22, Stuff.bark, flat: 0.42, side: side)
            let tip = out * (g * 0.55 + 3.0) + V3(0, 0.03, 0) + side * dice.roll(-0.5, 0.5)
            bough([crest, mix(crest, hip, 0.65) + out * 0.16, hip + out * 0.22, knee, mix(knee, ankle, 0.5) + out * 0.10 + side * dice.roll(-0.16, 0.16), ankle, mix(ankle, tip, 0.5) + side * dice.roll(-0.2, 0.2) - V3(0, 0.12, 0), tip],
                  [thick * 0.50, thick * 0.86, thick, thick * 0.84, thick * 0.62, thick * 0.50, thick * 0.26, 0.04],
                  [(0.16, Root.bole), (0.29, bone), (0.38, bone), (0.50, bone + 1), (0.62, bone + 1), (0.72, bone + 2)], k: 0.15, wander: 0.07)
            for j in 0..<2 {
                let x: Float = j == 0 ? 1 : -1
                let shift = side * (thick * dice.roll(0.55, 0.85) * x)
                let away = unit(out + side * (x * dice.roll(0.45, 0.9)))
                let end = ankle + away * dice.roll(0.9, 1.6) - V3(0, 0.32, 0)
                bough([mix(crest, hip, 0.5) + shift * 0.7, hip + shift + out * 0.1, knee + shift * dice.roll(0.5, 1.0) - V3(0, 0.10, 0), mix(knee, ankle, 0.55) + shift * dice.roll(0.7, 1.4), ankle + shift * 0.9 - V3(0, 0.08, 0), mix(ankle, end, 0.55) - V3(0, 0.12, 0) + dice.ball() * V3(0.15, 0, 0.15), end],
                      [thick * 0.30, thick * 0.52, thick * 0.50, thick * 0.42, thick * 0.34, thick * 0.20, 0.035],
                      [(0.12, Root.bole), (0.26, bone), (0.34, bone), (0.48, bone + 1), (0.60, bone + 1), (0.70, bone + 2)], k: 0.09, wander: 0.07)
            }
            for j in 0..<4 {
                let spread = [Float(-1.15), 0.95, -0.42, 0.50][j] + dice.roll(-0.2, 0.2)
                let away = unit(out * cos(spread) + side * sin(spread))
                let long = dice.roll(0.6, 1.35)
                let start = mix(knee, ankle, j < 2 ? 0.80 : 0.95)
                let bend = ankle + away * (long * 0.45) + V3(0, -0.24, 0)
                bough([start, mix(start, bend, 0.6) + V3(0, 0.02, 0), bend, ankle + away * long + V3(0, -0.35, 0) + side * dice.roll(-0.25, 0.25)], [thick * 0.32, thick * 0.26, 0.09, 0.03],
                      [(0.0, bone + 1), (0.45, bone + 2)], steps: 2, k: 0.10, wander: 0.04)
            }
        }
        for side in 0..<2 {
            let x: Float = side == 0 ? 1 : -1
            let bone = Root.arm + side * 4
            let r = plan.reach * (side == 0 ? 0.86 : 1.12), y = plan.arm + (side == 0 ? 0.95 : -0.25)
            let shoulder = V3(w * 0.66 * x, y, side == 0 ? -0.12 : 0.34)
            let elbow = shoulder + (side == 0 ? V3(1.35, 1.05, 0.35) : V3(-1.75, 0.05, 0.85)) * r
            let wrist = elbow + (side == 0 ? V3(1.05, -0.35, 1.05) : V3(-0.35, -1.05, 1.25)) * r
            let palm = wrist + (side == 0 ? V3(0.30, -0.42, 0.42) : V3(0.16, -0.50, 0.46)) * r
            pivot[bone] = shoulder
            pivot[bone + 1] = elbow
            pivot[bone + 2] = wrist
            pivot[bone + 3] = palm
            let thick: Float = (plan.leaf == 2 ? 0.40 : 0.37) * (side == 0 ? 0.80 : 1.12)
            let drop = V3(0, -0.10, 0), bare = plan.leaf == 2
            if bare {
                form.egg(shoulder + V3(0.10 * x, 0.12, 0), V3(0.52, 0.44, 0.50), 0.30, Stuff.bark)
                form.egg(mix(shoulder, elbow, 0.32) + V3(0, 0.04, 0), V3(0.42, 0.34, 0.36), 0.25, Stuff.bark)
                form.egg(elbow, V3(0.34, 0.32, 0.34), 0.20, Stuff.bark)
            }
            bough([V3(0.1 * x, y - 0.95, 0), mix(V3(0.1 * x, y - 0.5, 0), shoulder, 0.75), shoulder + V3(0.12 * x, 0.02, 0), mix(shoulder, elbow, 0.45) + drop + dice.ball() * 0.14, mix(shoulder, elbow, 0.82) + V3(0, 0.14, 0), elbow, mix(elbow, wrist, 0.35) + dice.ball() * 0.15, mix(elbow, wrist, 0.72) + dice.ball() * 0.13, wrist, palm],
                  [thick * 1.5, thick * 1.55, thick * 1.12, thick * 0.92, thick * 0.94, thick * 0.80, thick * 0.66, thick * 0.60, thick * 0.46, thick * 0.34],
                  [(0.20, Root.crown), (0.34, bone), (0.48, bone), (0.60, bone + 1), (0.76, bone + 1), (0.90, bone + 2)], k: 0.13, wander: 0.05)
            bough([shoulder + V3(0, -thick * 1.1, 0), mix(shoulder, elbow, 0.4) + V3(0, -thick * 0.95, thick * 0.4), mix(shoulder, elbow, 0.8) + V3(0, -thick * 0.2, thick * 0.85), mix(elbow, wrist, 0.25) + V3(0, thick * 0.55, thick * 0.3)],
                  [thick * 0.62, thick * 0.46, thick * 0.36, thick * 0.16], [(0.0, bone), (0.7, bone), (0.95, bone + 1)], steps: 4, k: 0.08, wander: 0.04)
            let forks: [(Float, V3, Float, Float)] = side == 0
                ? [(0.55, V3(0.85, 0.35, 0.55), 1.25, 0.42), (0.95, V3(0.15, -0.55, 0.95), 1.15, 0.40), (1.0, V3(0.90, -0.25, 0.45), 0.85, 0.34), (0.80, V3(-0.35, -0.65, 0.7), 0.60, 0.26)]
                : [(0.40, V3(-0.95, 0.10, 0.55), 1.30, 0.44), (0.85, V3(0.55, -0.45, 0.80), 1.05, 0.36), (1.0, V3(-0.20, -0.80, 0.65), 1.25, 0.42), (0.98, V3(-0.75, -0.40, 0.75), 0.80, 0.30), (0.70, V3(0.30, 0.35, 0.95), 0.55, 0.22)]
            for (n, fork) in forks.enumerated() {
                let low = fork.0 < 0.75
                let root = fork.0 < 0.9 ? mix(elbow, wrist, fork.0) : mix(wrist, palm, (fork.0 - 0.9) * 8)
                let d = unit(fork.1 + dice.ball() * 0.12), long = fork.2 * r
                let a = root + d * long * 0.38 + dice.ball() * 0.09
                let bent = unit(d + dice.ball() * 0.55 + V3(0, low ? 0.25 : -0.25, 0))
                let b = a + bent * long * 0.34, c = b + unit(bent + dice.ball() * 0.7 + V3(0, -0.15, -0.15)) * long * 0.34
                let own = low ? bone + 1 : bone + 2
                bough([root - d * thick * 0.3, a, b, c], [thick * fork.3 * 1.5, thick * fork.3, thick * fork.3 * 0.62, 0.028], [(0.05, own), (0.55, low ? own : bone + 3)], steps: 3, k: 0.09, wander: 0.03)
                limbs.append((b, unit(bent + dice.ball() * 0.6), thick * fork.3 * 0.42, bone, low ? own : bone + 3, n % 3 == 2 || bare, 130 + side * 10 + n))
                limbs.append((c, unit(c - b), 0.028, bone, low ? own : bone + 3, bare && n % 2 == 0, 160 + side * 10 + n))
            }
            limbs.append((mix(shoulder, elbow, 0.78) + V3(0, thick * 0.6, 0), unit(V3(0.4 * x, 0.9, -0.3)), thick * (bare ? 0.24 : 0.38), bone, bone, bare, 100 + side))
            limbs.append((mix(shoulder, elbow, 0.45) + V3(0, 0, -thick * 0.6), unit(V3(0.6 * x, 0.35, -0.8)), thick * 0.34, bone, bone, side == 0 || bare, 110 + side))
            limbs.append((mix(shoulder, elbow, 0.62) + V3(0, thick * 0.5, 0), unit(V3(-0.2 * x, 0.8, 0.6)), thick * 0.25, bone, bone, bare, 115 + side))
            limbs.append((mix(elbow, wrist, 0.30) + V3(thick * 0.4 * x, 0, 0), unit(V3(0.9 * x, 0.55, 0.1)), thick * 0.30, bone + 1, bone + 1, bare, 120 + side))
        }
        for i in 0..<plan.limbs {
            let a = Float(i) * 2.399 + 0.6
            let out = V3(sin(a), 0, cos(a))
            let y = plan.leaf == 2 ? mix(6.9, 8.9, Float(i) / Float(plan.limbs - 1)) : top + dice.roll(-0.65, 0.15)
            let r = plan.leaf == 2 ? 0.21 - 0.014 * Float(i) : w * dice.roll(0.30, 0.42)
            let bone = Root.limb + i * 2
            let dir = unit(out + V3(0, plan.rise + dice.roll(-0.1, 0.35), 0))
            let base = V3(0.05, y, 0) + out * (w * (plan.leaf == 2 ? 0.40 : 0.42))
            let long = plan.limbLong * dice.roll(0.82, 1.15) * (plan.leaf == 2 ? 1.15 - 0.08 * Float(i) : 1)
            var points = [base - dir * 0.5 + V3(0, -0.3, 0), base]
            var d = dir, p = base
            for s in 0..<4 {
                d = unit(d + dice.ball() * (plan.leaf == 0 ? 0.42 : 0.2) + V3(0, plan.leaf == 2 ? -0.10 : 0.10 * Float(s), 0))
                p += d * long * 0.25
                points.append(p)
            }
            pivot[bone] = base
            pivot[bone + 1] = points[3]
            let dead = (plan.leaf == 0 && (i == 1 || i == 4)) || (plan.leaf == 2 && i == 5)
            bough(points, [r * 1.35, r * 1.18, r * 0.92, r * 0.80, r * 0.66, r * 0.52], [(0.12, plan.leaf == 2 ? Root.leader : Root.crown), (0.28, bone), (0.5, bone), (0.72, bone + 1)], steps: 2, k: 0.12, wander: 0.03)
            limbs.append((points[5], d, r * 0.50, bone + 1, bone + 1, dead, 200 + i))
            limbs.append((points[3], unit(d + simd_cross(d, V3(0, 1, 0)) * 1.2), r * 0.42, bone, bone, dead, 220 + i))
            limbs.append((points[4], unit(d - simd_cross(d, V3(0, 1, 0)) * 1.1 + V3(0, 0.3, 0)), r * 0.40, bone + 1, bone + 1, dead, 240 + i))
        }
        face()
    }

    private func hole(_ c: V3, _ r: V3, _ k: Float, _ turn: M3) {
        form.egg(c, r, k, Stuff.bark, cut: true, turn: turn)
        var b = form.blobs[form.blobs.count - 1]
        b.cut = false
        hollows.append(b)
    }

    private func face() {
        let y = plan.leaf == 2 ? Float(4.35) : plan.leaf == 1 ? 2.75 : 3.45
        func front(_ x: Float, _ y: Float) -> V3 {
            var p = V3(x, y, 2.8)
            for _ in 0..<40 {
                let d = form.raw(p)
                if d < 0.01 { break }
                p.z -= d * 0.8
            }
            return p
        }
        let s: Float = plan.leaf == 2 ? 1.0 : 1
        let upper = front(-0.34 * s, y + 0.34 * s), lower = front(0.27 * s, y + 0.02), split = front(0.02, y - 0.72 * s)
        func collar(_ c: V3, _ rx: Float, _ ry: Float, _ fat: Float, _ lean: Float) {
            let loop = (0...14).map { i -> V3 in
                let a = Float(i) / 14 * 2 * .pi
                let x = cos(a) * rx, y = sin(a) * ry
                let q = V3(x * cos(lean) - y * sin(lean), x * sin(lean) + y * cos(lean), 0)
                return front(c.x + q.x, c.y + q.y)
            }
            for i in 1..<loop.count {
                let t = 0.8 + 0.45 * abs(sin(Float(i) * 1.7 + rx * 9))
                form.cone(loop[i - 1], loop[i], fat * t, fat * t, fat * 0.9, Stuff.bark)
            }
        }
        collar(upper, 0.21 * s, 0.15 * s, 0.075 * s, -0.35)
        collar(lower, 0.17 * s, 0.13 * s, 0.065 * s, 0.30)
        collar(split, 0.13 * s, 0.62 * s, 0.085 * s, 0.14)
        if plan.leaf == 2 {
            form.cone(upper + V3(-0.34, 0.24, 0.02), V3(0, y + 0.52, max(upper.z, lower.z) + 0.10), 0.15, 0.13, 0.16, Stuff.bark)
            form.cone(V3(0, y + 0.52, max(upper.z, lower.z) + 0.10), lower + V3(0.34, 0.28, 0.02), 0.13, 0.15, 0.16, Stuff.bark)
            form.cone(V3(-0.02, y + 0.42, upper.z + 0.06), V3(0.02, y - 0.18, split.z + 0.20), 0.10, 0.15, 0.12, Stuff.bark)
        }
        form.cone(upper + V3(-0.22, 0.13, -0.02) * s, upper + V3(0.24, 0.20, 0) * s, 0.10 * s, 0.075 * s, 0.12, Stuff.bark)
        form.egg(front(0.62 * plan.waist, y + 0.85), V3(0.32, 0.36, 0.28), 0.16, Stuff.bark)
        form.egg(front(-0.62 * plan.waist, y - 0.55), V3(0.30, 0.42, 0.30), 0.18, Stuff.bark)
        hole(upper + V3(0, 0, 0.05), V3(0.145, 0.090, 0.30) * s, 0.05, spin(-0.35, V3(0, 0, 1)))
        hole(lower + V3(0, 0, 0.05), V3(0.115, 0.080, 0.28) * s, 0.05, spin(0.30, V3(0, 0, 1)))
        hole(split + V3(0, 0, 0.02), V3(0.055, 0.52, 0.30) * s, 0.06, spin(0.14, V3(0, 0, 1)))
        form.egg(upper + V3(0.01, -0.01, -0.13) * s, V3(repeating: 0.062) * s, 0, Stuff.eye)
        form.egg(lower + V3(0, -0.01, -0.12) * s, V3(repeating: 0.055) * s, 0, Stuff.eye)
    }

    private func grip(_ p: V3) -> Grip {
        var all: [(Float, Float, Int)] = []
        var low: Float = 1e9
        for i in 0..<woods.count where woods[i].least(p) < low + 0.2 {
            let (gap, wide) = woods[i].gap(p)
            if gap < low + 0.2 {
                low = min(low, gap)
                all.append((gap, wide, i))
            }
        }
        var sum: [Int: Float] = [:]
        for (gap, wide, i) in all where gap < low + 0.2 {
            let w = pow(1 - (gap - low) / 0.2, 2)
            for (bone, part) in boughs[i].grip(woods[i].near(p, gap, wide).along) { sum[bone, default: 0] += part * w }
        }
        return Grip(sum.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
    }

    private func bark(_ p: V3, _ n: V3, _ stuff: Int, _ ao: Float) -> Vert {
        var v = Vert(p: p, n: n, tint: plan.tint, ao: ao, grip: grip(p))
        v.stuff = Stuff.bark
        if stuff == Stuff.eye {
            v.stuff = Stuff.eye
            v.a = 0.1
            v.b = 0
            v.f = 1
            return v
        }
        let q = p + Float(plan.seed) * 2.3
        var dark: Float = 0
        for h in hollows { dark = max(dark, ramp(0.05, -0.02, h.distance(p))) }
        let (who, room, near) = WardenSmith.nearest(p, woods)
        let b = boughs[who], away = p - near.foot
        let flat = unit(away - near.axis * simd_dot(away, near.axis))
        let x = across(b.frame, near.axis), y = simd_cross(near.axis, x)
        v.a = simd_dot(flat, x)
        v.b = simd_dot(flat, y)
        v.c = near.along / 1.5
        v.d = b.turns
        let up = clip(n.y * 0.75 + 0.32), shade = clip(0.5 - n.x * 0.45 - n.z * 0.12)
        let low = ramp(4.5, 0.6, p.y) * 0.35
        let patch = noise(q * 0.8) * 0.6 + noise(q * 2.4) * 0.4
        v.e = clip((up * 0.75 + shade * 0.40 + low + (1 - ao) * 0.25 + ramp(0.14, 0.0, room) * 0.2) * plan.moss * 1.65 * ramp(0.34, 0.66, patch))
        v.f = dark
        v.tint = plan.tint * (0.72 + 0.6 * noise(q * 1.6)) * mix(1, 0.55, ramp(0.6, 0.05, p.y))
        let brow = plan.leaf == 2 ? Float(4.35) : plan.leaf == 1 ? 2.75 : 3.45
        let worn = ramp(1.35, 0.35, simd_length(V2(p.x, (p.y - brow + 0.1) * 0.75))) * ramp(0.1, 0.5, n.z) * ramp(0.0, 0.3, p.z)
        v.e *= 1 - 0.85 * worn
        v.tint = mix(v.tint, V3(0.225, 0.190, 0.152), worn * 0.8)
        v.rough = 0.86
        return v
    }

    private func card(_ mesh: Mesh, _ p: V3, _ d: V3, _ n: V3, _ long: Float, _ wide: Float, _ style: Float, _ tint: V3, _ grip: Grip, _ seed: Float, droop: Float, sway: Float, ao: Float) {
        let side = unit(simd_cross(d, n))
        var rows: [UInt32] = []
        let folds = long > 0.40 ? 1 : 2
        if folds == 1 && style < 3 {
            let middle: Float = style == 0 ? 0.42 : style == 1 ? 0.50 : 0.64
            for (t, u) in [(Float(-0.03), Float(0)), (middle, -1.12), (middle, 1.12), (1.06, 0)] {
                let bend = max(0, min(1, t)), normal = unit(n + d * (0.5 - bend) * 0.5 + side * u * 0.35)
                var v = Vert(p: p + d * (long * t) - V3(0, droop * bend * bend * long, 0) + n * (0.12 * long * sin(bend * .pi)) + side * (u * wide * 0.5), n: normal, tint: tint, ao: ao, grip: grip)
                v.stuff = Int(style)
                v.rough = sway * (0.35 + bend)
                v.a = u
                v.b = t
                v.c = seed
                rows.append(mesh.add(v))
            }
            mesh.quad(rows[0], rows[1], rows[3], rows[2])
            return
        }
        for i in 0...folds {
            let t = Float(i) / Float(folds)
            let c = p + d * (long * t) - V3(0, droop * t * t * long, 0) + n * (0.12 * long * sin(t * .pi))
            let normal = unit(n + d * (0.5 - t) * 0.5)
            for s in [Float(-1), 1] {
                var v = Vert(p: c + side * (s * wide * 0.5), n: unit(normal + side * s * 0.35), tint: tint, ao: ao, grip: grip)
                v.stuff = Int(style)
                v.rough = sway * (0.35 + t)
                v.a = s
                v.b = t
                v.c = seed
                rows.append(mesh.add(v))
            }
        }
        mesh.quad(rows[0], rows[1], rows[3], rows[2])
        if folds > 1 { mesh.quad(rows[2], rows[3], rows[5], rows[4]) }
    }

    private func grow(_ wood: Mesh, _ leaf: Mesh, _ level: Int, _ start: V3, _ dir: V3, _ r0: Float, _ order: Int, _ bone: Int, _ dead: Bool, _ seed: Int) {
        var d = Dice(seed)
        let species = plan.leaf
        let long = r0 * (order < 2 ? d.roll(15, 21) : d.roll(22, 34)) + 0.10
        let steps = max(3, Int(long / 0.22))
        var p = start, dir = dir
        var points = [p], radii = [r0 * 1.45], dirs = [dir]
        let gnarl: Float = dead && species == 2 ? 0.44 : species == 0 ? 0.34 : species == 1 ? 0.20 : 0.16
        let lift: Float = species == 2 ? -0.05 : species == 1 ? 0.0 : 0.05
        let snap = dead ? d.roll(0.55, 0.9) : 1
        for i in 1...steps {
            let t = Float(i) / Float(steps)
            if t > snap { break }
            dir = unit(dir + d.ball() * gnarl + V3(0, lift - (species == 2 && order == 0 ? 0.07 : 0), 0))
            p += dir * (long / Float(steps))
            points.append(p)
            dirs.append(dir)
            radii.append(r0 * (1 - 0.68 * pow(t, 0.8)))
        }
        let thin: Float = [0.0050, 0.014, 0.046, 0.090][level]
        let holder = Grip(bone)
        if r0 > thin && points.count > 1 {
            let sides = max(3, min([9, 6, 4, 3][level], Int(r0 * 130) + 3))
            let every = max(1, [1, 2, 3, 4][level])
            let keep = points.indices.filter { $0 % every == 0 || $0 == points.count - 1 }
            let turns = max(1, (r0 * 2 * .pi / 0.5).rounded())
            wood.tube(keep.map { points[$0] }, keep.map { radii[$0] }, sides: sides, cap: r0 > 0.03) { _, p, n, u, l in
                var v = Vert(p: p, n: n, tint: (dead ? V3(0.190, 0.178, 0.162) : self.plan.tint * mix(0.62, 1, ramp(0.01, 0.08, r0))), ao: 0.9, grip: holder)
                v.stuff = dead ? Stuff.timber : Stuff.bark
                v.rough = 0.8
                v.a = cos(u * 2 * .pi)
                v.b = sin(u * 2 * .pi)
                v.c = l / 0.6
                v.d = turns
                v.e = dead ? 0 : clip((n.y * 0.6 + 0.35) * self.plan.moss * 1.7 * ramp(0.35, 0.65, noise(p * 1.7)))
                return v
            }
        }
        if r0 > 0.0075 && order < 5 {
            let count = order == 0 ? 6 : order == 1 ? 6 : order == 2 ? 4 : 3
            for c in 0..<count {
                let t = mix(0.28, 0.98, (Float(c) + d.roll(0.1, 0.9)) / Float(count))
                let at = min(points.count - 1, Int(t * Float(steps)))
                let turn = Float(c) * 2.399 + d.roll(-0.4, 0.4)
                let axis = dirs[at], u = across(V3(0.2, 1, 0.3), axis), w = simd_cross(axis, u)
                let splay = d.roll(0.75, 1.15)
                var out = unit(axis * cos(splay) + (u * cos(turn) + w * sin(turn)) * sin(splay))
                if species == 2 { out = unit(V3(out.x, out.y * 0.45 - 0.05, out.z)) }
                let size = radii[at] * d.roll(0.42, 0.66) * (dead && species == 2 ? 1.32 : 1)
                let next = seed &* 31 &+ c &+ 17
                if Float(at) / Float(steps) <= snap && size > 0.0035 { grow(wood, leaf, level, points[at], out, size, order + 1, bone, dead || d.roll() < 0.10, next) }
            }
        }
        if !dead && r0 < 0.030 {
            let share: Float = [1, 0.34, 0.039, 0.013][level] * (species == 1 && level > 1 ? 0.70 : 1), bigger: Float = species == 1 ? [1, 1.6, 2.4, 4.0][level] : [1, 1.6, 3.4, 5.6][level]
            let count = species == 0 ? 5 : species == 1 ? 15 : 13
            for c in 0..<count {
                let rank = d.roll()
                let t = d.roll(0.25, 1), at = min(points.count - 1, Int(t * Float(points.count - 1) + 0.5))
                let axis = dirs[at], ball = d.ball(), seed = d.roll(), tone = d.roll(0.6, 1.25), size = d.roll(0.75, 1.25)
                let have = species == 0 ? 0.34 * plan.leaves : 0.62
                guard rank < share * Float(have) else { continue }
                switch species {
                case 0:
                    let dir = unit(axis * 0.5 + ball + V3(0, -0.7, 0))
                    card(leaf, points[at], dir, unit(across(V3(0, 1, 0) + ball * 0.7, dir)), 0.17 * size * bigger, 0.105 * size * bigger, 0, V3(0.125, 0.070, 0.034) * tone, holder, seed, droop: 0.15, sway: 1, ao: 0.85)
                case 1:
                    let dir = unit(axis * 1.0 + ball * 0.85 + V3(0, -0.15, 0))
                    card(leaf, points[at], dir, unit(across(V3(0, 1, 0) + ball * 0.35, dir)), 0.25 * size * bigger, 0.058 * size * bigger * (level > 1 ? 1.7 : 1), 1, V3(0.024, 0.036, 0.016) * tone, holder, seed, droop: 0.28, sway: 0.7, ao: 0.75)
                default:
                    let dir = unit(axis * 0.9 + ball * 0.9 + V3(0, 0.12, 0))
                    card(leaf, points[at], dir, unit(across(V3(0, 1, 0) + ball * 0.9, dir)), 0.21 * size * bigger, 0.105 * size * bigger, 2, V3(0.034, 0.047, 0.025) * tone, holder, seed, droop: 0.06, sway: 0.6, ao: 0.75)
                }
            }
        }
        if order < 3 && r0 > 0.018 {
            let count = [7, 4, 2, 1][level], bigger: Float = [1, 1.4, 2.1, 3.2][level]
            for _ in 0..<count {
                let at = Int(d.roll(0, Float(points.count - 1))), size = d.roll(0.5, 1.3), seed = d.roll(), ball = d.ball(), pick = d.roll()
                guard pick < plan.moss else { continue }
                let grey = V3(0.155, 0.172, 0.128) * d.roll(0.65, 1.0)
                card(leaf, points[at] - V3(0, radii[at] * 0.7, 0), V3(0, -1, 0), unit(V3(ball.x, 0, ball.z)), 0.42 * size, 0.13 * size * bigger, 3, grey, holder, seed, droop: 0, sway: 1.3, ao: 0.8)
            }
        }
    }

    private func roots(_ wood: Mesh, _ leaf: Mesh, _ level: Int) {
        guard level < 3 else { return }
        var d = Dice(plan.seed + 700)
        for i in 0..<[90, 45, 14][level] {
            let a = d.roll(0, 2 * .pi), r = plan.girth * d.roll(0.15, 0.85)
            let start = V3(sin(a) * r, plan.low - 0.15, cos(a) * r)
            let long = d.roll(0.35, 1.15), thick = d.roll(0.010, 0.032) * [1, 1.2, 2][level]
            var p = start, points = [p], dir = unit(V3(sin(a) * 0.5, -1, cos(a) * 0.5))
            for _ in 0..<5 {
                dir = unit(dir + d.ball() * 0.45 + V3(0, -0.2, 0))
                p += dir * long * 0.2
                points.append(p)
            }
            wood.tube(points, (0...5).map { thick * (1 - Float($0) * 0.17) }, sides: level == 0 ? 5 : 3, cap: false) { _, p, n, u, l in
                var v = Vert(p: p, n: n, tint: V3(0.070, 0.050, 0.036), ao: 0.4, grip: Grip(Root.bole))
                v.stuff = Stuff.timber
                v.rough = 0.8
                return v
            }
            if i % 3 == 0 { card(leaf, start, V3(0, -1, 0), V3(sin(a), 0, cos(a)), 0.5, 0.12, 3, V3(0.075, 0.062, 0.040), Grip(Root.bole), d.roll(), droop: 0, sway: 0.8, ao: 0.4) }
        }
        for _ in 0..<[260, 110, 30][level] {
            let who = boughs[Int(d.roll(0, Float(boughs.count) - 0.01))]
            let at = Int(d.roll(0, Float(who.points.count) - 1.01))
            let seedUp = d.ball(), size = d.roll(0.6, 1.4), tone = d.roll(0.6, 1.1), pick = d.roll()
            guard who.radii[at] > 0.14, pick < plan.moss * 1.4 else { continue }
            let p = who.points[at] + V3(seedUp.x, 0, seedUp.z) * who.radii[at] * 0.7 + V3(0, who.radii[at] + 0.25, 0)
            let spot = form.settle(p)
            guard spot.1.y > 0.35 else { continue }
            let dir = unit(V3(seedUp.x, 0.75, seedUp.z) + spot.1 * 0.4)
            card(leaf, spot.0, dir, unit(across(V3(0, 1, 0), dir)), 0.30 * size, 0.11 * size, 4, V3(0.045, 0.062, 0.024) * tone, grip(spot.0), d.roll(), droop: 0.65, sway: 0.7, ao: 0.8)
        }
    }

    func build(_ level: Int) -> (Mesh, Mesh) {
        let wood = Mesh(), leaf = Mesh()
        let cell: Float = [0.033, 0.070, 0.210, 0.36][level]
        form.cast(into: wood, cell: cell) { [self] p, n, stuff, ao in bark(p, n, stuff, ao) }
        for l in limbs { grow(wood, leaf, level, l.start, l.dir, l.radius, 0, l.b, l.dead, l.seed &* 101) }
        roots(wood, leaf, level)
        let rock = Form(), hold = Grip(Root.load)
        rock.egg(.zero, V3(0.62, 0.48, 0.54), 0.05, Stuff.stone)
        rock.egg(V3(0.25, 0.12, 0.1), V3(0.42, 0.42, 0.4), 0.04, Stuff.stone)
        rock.depth = 0.06
        rock.relief = { p in abs(swell(p * 2.7 + 3)) * 0.07 - 0.02 + swell(p * 9) * 0.012 }
        rock.cast(into: wood, cell: max(0.04, cell)) { p, n, stuff, ao in
            var v = Vert(p: p, n: n, tint: V3(0.170, 0.162, 0.150) * (0.7 + 0.6 * noise(p * 3)), ao: ao, grip: hold)
            v.stuff = stuff
            v.rough = 0.85
            return v
        }
        return (wood, leaf)
    }
}

private enum Hide {
    static func make(_ device: MTLDevice) -> MTLTexture? {
        let size = 1024
        var height = [Float](repeating: 0, count: size * size)
        func turn(_ v: Int32, _ n: Int32) -> Int32 { let r = v % n; return r < 0 ? r + n : r }
        func tiled(_ x: Float, _ y: Float, _ n: Int32, _ salt: Int32) -> Float {
            let fx = x * Float(n), fy = y * Float(n)
            let i = fx.rounded(.down), j = fy.rounded(.down)
            var u = fx - i, v = fy - j
            u = u * u * (3 - 2 * u)
            v = v * v * (3 - 2 * v)
            let a = Int32(i), b = Int32(j)
            let p = hash(turn(a, n), turn(b, n), salt), q = hash(turn(a + 1, n), turn(b, n), salt)
            let r = hash(turn(a, n), turn(b + 1, n), salt), s = hash(turn(a + 1, n), turn(b + 1, n), salt)
            return mix(mix(p, q, u), mix(r, s, u), v)
        }
        func cells(_ x: Float, _ y: Float, _ nx: Int32, _ ny: Int32, _ salt: Int32) -> (Float, Float) {
            let fx = x * Float(nx), fy = y * Float(ny)
            let i = Int32(fx.rounded(.down)), j = Int32(fy.rounded(.down))
            var one: Float = 9, two: Float = 9, id: Float = 0
            for dj in Int32(-1)...1 {
                for di in Int32(-1)...1 {
                    let a = turn(i + di, nx), b = turn(j + dj, ny)
                    let cx = Float(i + di) + 0.12 + 0.76 * hash(a, b, salt), cy = Float(j + dj) + 0.12 + 0.76 * hash(a, b, salt + 1)
                    let d = (cx - fx) * (cx - fx) + (cy - fy) * (cy - fy)
                    if d < one { two = one; one = d; id = hash(a, b, salt + 2) } else if d < two { two = d }
                }
            }
            return (two.squareRoot() - one.squareRoot(), id)
        }
        height.withUnsafeMutableBufferPointer { out in
            let out = UncheckedBox(out)
            DispatchQueue.concurrentPerform(iterations: 64) { band in
                for row in (band * size / 64)..<((band + 1) * size / 64) {
                    for col in 0..<size {
                        let x = Float(col) / Float(size), y = Float(row) / Float(size)
                        let wx = x + (tiled(x, y, 7, 3) - 0.5) * 0.055 + (tiled(x, y, 23, 4) - 0.5) * 0.016
                        let wy = y + (tiled(x, y, 7, 5) - 0.5) * 0.055 + (tiled(x, y, 23, 6) - 0.5) * 0.016
                        let (a, ia) = cells(wx, wy, 11, 25, 11)
                        let (b, ib) = cells(wx, wy, 41, 58, 31)
                        let (c, _) = cells(wx, wy, 110, 128, 51)
                        let vary = tiled(x, y, 5, 8)
                        let big = min(1, a / 0.17), mid = min(1, b / 0.30), tiny = min(1, c / 0.5)
                        let ridge = 1 - abs(tiled(x + (tiled(x, y, 9, 21) - 0.5) * 0.1, y * 2.0, 9, 22) * 2 - 1)
                        let long = pow(ridge, 9) * mix(0.1, 0.5, tiled(x, y, 4, 24))
                        let domes = (1 - (1 - big) * (1 - big)) * mix(0.10, 0.34, vary) + (1 - (1 - mid) * (1 - mid)) * mix(0.34, 0.20, vary) + tiny * 0.14 - long * 0.42 + 0.18
                        out.value[row * size + col] = domes + ia * 0.10 + ib * 0.05 + (tiled(x, y, 160, 9) - 0.5) * 0.09
                    }
                }
            }
        }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: true)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: plan) else { return nil }
        var base = [V4](repeating: .zero, count: size * size)
        for row in 0..<size {
            for col in 0..<size {
                let l = height[row * size + (col + size - 1) % size], r = height[row * size + (col + 1) % size]
                let d = height[((row + size - 1) % size) * size + col], u = height[((row + 1) % size) * size + col]
                let h = height[row * size + col]
                base[row * size + col] = V4((l - r) * 3.6, (d - u) * 3.6, h, ramp(0.25, 0.85, h))
            }
        }
        var wide = size, level = 0
        while true {
            var bytes = [UInt8](repeating: 0, count: wide * wide * 4)
            for i in 0..<(wide * wide) {
                let v = base[i]
                let n = unit(V3(v.x, v.y, 1))
                bytes[i * 4] = UInt8(clip(n.x * 0.5 + 0.5) * 255)
                bytes[i * 4 + 1] = UInt8(clip(n.y * 0.5 + 0.5) * 255)
                bytes[i * 4 + 2] = UInt8(clip(v.z) * 255)
                bytes[i * 4 + 3] = UInt8(clip(v.w) * 255)
            }
            texture.replace(region: MTLRegionMake2D(0, 0, wide, wide), mipmapLevel: level, withBytes: bytes, bytesPerRow: wide * 4)
            if wide == 1 { break }
            let half = wide / 2
            var next = [V4](repeating: .zero, count: half * half)
            for y in 0..<half {
                for x in 0..<half {
                    let a = base[y * 2 * wide + x * 2] + base[y * 2 * wide + x * 2 + 1]
                    let b = base[(y * 2 + 1) * wide + x * 2] + base[(y * 2 + 1) * wide + x * 2 + 1]
                    next[y * half + x] = (a + b) * 0.25
                }
            }
            base = next
            wide = half
            level += 1
        }
        texture.label = "giant hide"
        return texture
    }
}

private enum Grain {
    static func make(_ device: MTLDevice) -> MTLTexture? {
        let size = 256
        var dice = [UInt8](repeating: 0, count: size * size), state: UInt64 = 0x9E37_79B9_7F4A_7C15
        for i in dice.indices {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            dice[i] = UInt8(truncatingIfNeeded: state >> 32)
        }
        var pairs = [UInt8](repeating: 0, count: size * size * 2)
        for y in 0..<size {
            for x in 0..<size {
                pairs[(y * size + x) * 2] = dice[y * size + x]
                pairs[(y * size + x) * 2 + 1] = dice[((y + 17) % size) * size + (x + 37) % size]
            }
        }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg8Unorm, width: size, height: size, mipmapped: false)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: plan) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: pairs, bytesPerRow: size * 2)
        texture.label = "giant grain"
        return texture
    }
}

private struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

enum GiantShade {
    static let scans: [Scan] = [.bark, .moss, .cliff, .leather]

    static let skinning = """
    float4 giantPack = float4(_geometry.texcoords[0], _geometry.texcoords[1]);
    float4 giantIds = floor(giantPack);
    float4 giantShare = giantPack - giantIds;
    giantShare /= max(giantShare.x + giantShare.y + giantShare.z + giantShare.w, 0.001);
    uint giantLine = uint(giantRow + 0.5);
    float4 giantRA = float4(0.0), giantRB = float4(0.0), giantRC = float4(0.0);
    for (int i = 0; i < 4; ++i) {
        if (giantShare[i] <= 0.004) continue;
        uint at = uint(giantIds[i]) * 3u;
        giantRA += giantBones.read(uint2(at, giantLine)) * giantShare[i];
        giantRB += giantBones.read(uint2(at + 1u, giantLine)) * giantShare[i];
        giantRC += giantBones.read(uint2(at + 2u, giantLine)) * giantShare[i];
    }
    float4 giantLife = giantBones.read(uint2(192, giantLine));
    float4 giantAirs = giantBones.read(uint2(193, giantLine));
    float3 giantRestP = _geometry.position.xyz;
    float3 giantRestN = _geometry.normal;
    """

    static let vertex = """
    #pragma arguments
    texture2d<float> giantBones;
    float giantRow;
    #pragma varyings
    float3 giantRest;
    float3 giantFacing;
    float3 giantX;
    float3 giantY;
    float4 giantA;
    float2 giantB;
    float2 giantKind;
    float4 giantState;
    #pragma body
    \(skinning)
    if (_geometry.texcoords[2].x > 11.5 && _geometry.texcoords[2].x < 12.5 && giantLife.x < _geometry.texcoords[4].y) { giantRestP = float3(0.0); }
    _geometry.position = float4(dot(giantRA, float4(giantRestP, 1.0)), dot(giantRB, float4(giantRestP, 1.0)), dot(giantRC, float4(giantRestP, 1.0)), 1.0);
    float3 giantTurn = float3(dot(giantRA.xyz, giantRestN), dot(giantRB.xyz, giantRestN), dot(giantRC.xyz, giantRestN));
    _geometry.normal = normalize(giantTurn + float3(0.0, 0.00001, 0.0));
    if (scn_frame.projectionTransform[3][3] > 0.5) { _geometry.position.xyz -= _geometry.normal * 0.035; }
    out.giantRest = giantRestP;
    out.giantFacing = giantRestN;
    out.giantX = normalize(float3(giantRA.x, giantRB.x, giantRC.x) + 0.000001);
    out.giantY = normalize(float3(giantRA.y, giantRB.y, giantRC.y) + 0.000001);
    out.giantA = float4(_geometry.texcoords[3], _geometry.texcoords[4]);
    out.giantB = _geometry.texcoords[5];
    out.giantKind = _geometry.texcoords[2];
    if (out.giantKind.x > 1.5 && out.giantKind.x < 2.5) out.giantKind.x = -2.0;
    out.giantState = giantLife;
    """

    static let common = """
    static float giantHash(float3 p) {
        p = fract(p * 0.1031);
        p += dot(p, p.zyx + 31.32);
        return fract((p.x + p.y) * p.z);
    }
    static float giantNoise(float3 p) {
        float3 i = floor(p), f = p - i;
        f = f * f * (3.0 - 2.0 * f);
        float a = mix(mix(giantHash(i), giantHash(i + float3(1, 0, 0)), f.x), mix(giantHash(i + float3(0, 1, 0)), giantHash(i + float3(1, 1, 0)), f.x), f.y);
        float b = mix(mix(giantHash(i + float3(0, 0, 1)), giantHash(i + float3(1, 0, 1)), f.x), mix(giantHash(i + float3(0, 1, 1)), giantHash(i + float3(1, 1, 1)), f.x), f.y);
        return mix(a, b, f.z);
    }
    static float giantFine(float3 p, float foot) {
        float keep = 1.0 - smoothstep(0.30, 0.75, foot);
        return keep <= 0.0 ? 0.5 : mix(0.5, giantNoise(p), keep);
    }
    static float giantDither(float2 p) { return fract(52.9829189 * fract(dot(floor(p), float2(0.06711056, 0.00583715)))); }
    """

    static func surface(fading: Bool) -> String {
        """
        #pragma arguments
        texture2d<float> giantHide;
        texture2d<float> giantGrain;
        \(Scans.arguments(scans))
        float giantFade;
        float giantTime;
        #pragma declaration
        \(Scans.shader)
        \(common)
        static float giantSoft(texture2d<float> grain, float3 p) {
            constexpr sampler even(filter::linear, address::repeat);
            float3 i = floor(p), f = p - i;
            f = f * f * (3.0 - 2.0 * f);
            float2 v = grain.sample(even, (i.xy + float2(37.0, 17.0) * i.z + f.xy + 0.5) / 256.0, level(0.0)).xy;
            return mix(v.x, v.y, f.z);
        }
        static float giantClose(texture2d<float> grain, float3 p, float foot) {
            float keep = 1.0 - smoothstep(0.30, 0.75, foot);
            return keep <= 0.0 ? 0.5 : mix(0.5, giantSoft(grain, p), keep);
        }
        static float2 giantHideRead(texture2d<float> hide, float3 p, float3 dx, float3 dy, float3 n, float k, thread float3 &lean, float force) {
            float3 w = pow(abs(n), 4.0);
            w /= w.x + w.y + w.z;
            w = max(w - 0.12, 0.0);
            w /= w.x + w.y + w.z;
            float2 sum = 0.0;
            for (int i = 0; i < 3; ++i) {
                if (w[i] <= 0.0) continue;
                float2 uv = (i == 0 ? p.zy : i == 1 ? p.xz : p.xy) * k + float(i) * 0.37;
                float2 ux = (i == 0 ? dx.zy : i == 1 ? dx.xz : dx.xy) * k;
                float2 uy = (i == 0 ? dy.zy : i == 1 ? dy.xz : dy.xy) * k;
                float4 s = hide.sample(scanSampler, uv, gradient2d(ux, uy));
                float2 tilt = (s.xy * 2.0 - 1.0) * w[i] * force;
                lean += i == 0 ? float3(0.0, tilt.y, tilt.x) : i == 1 ? float3(tilt.x, 0.0, tilt.y) : float3(tilt, 0.0);
                sum += s.zw * w[i];
            }
            return sum;
        }
        #pragma body
        \(fading ? "{ float giantCut = giantDither(in.fragmentPosition.xy); if (giantFade >= 0.0 ? giantCut > giantFade : giantCut <= 1.0 + giantFade) discard_fragment(); }" : "")
        int gkind = in.giantKind.x < -1.5 ? 2 : int(max(0.0, in.giantKind.x) + 0.5);
        float glid = in.giantKind.x < 0.0 && in.giantKind.x >= -1.5 ? smoothstep(0.0, 0.6, -in.giantKind.x) : 0.0;
        float3 gp = in.giantRest;
        float3 gn = normalize(in.giantFacing);
        float3 gdx = dfdx(gp), gdy = dfdy(gp);
        float gfoot = max(length(gdx), length(gdy));
        float gnear = 1.0 - smoothstep(0.004, 0.05, gfoot);
        float3 glean = 0.0;
        float3 gcolor = _surface.diffuse.rgb;
        float grough = in.giantKind.y;
        float gmetal = 0.0;
        float gshade = _surface.ambientOcclusion * _surface.diffuse.a;
        float3 gglow = 0.0;
        float gridgeOut = 0.0;
        float3 gX = normalize(in.giantX), gY = normalize(in.giantY), gZ = cross(gX, gY);
        float3 gup = float3(gX.y, gY.y, gZ.y);
        float gwounds = in.giantState.x, gchar = in.giantState.y, gstone = in.giantState.z, gwet = in.giantState.w;
        float3 gflat = normalize(_surface.normal);
        float3 gfinal = gflat;
        if (gkind == 10 || gkind == 11) {
            float2 gq = in.giantA.xy;
            float2 gqx = dfdx(gq), gqy = dfdy(gq);
            float gsize = max(dot(gq, gq), 0.05);
            float gturns = max(1.0, floor(in.giantA.w + 0.5));
            float gscale = gturns / 6.2831853;
            float2 guv = float2(atan2(gq.y, gq.x) * gscale, in.giantA.z);
            float2 gux = float2((gq.x * gqx.y - gq.y * gqx.x) / gsize * gscale, dfdx(in.giantA.z));
            float2 guy = float2((gq.x * gqy.y - gq.y * gqy.x) / gsize * gscale, dfdy(in.giantA.z));
            float gsteep = max(max(length(gux), length(guy)) * 0.0 + abs(gux.y) + abs(guy.y), 0.0);
            float gwhole = abs(in.giantA.w - floor(in.giantA.w + 0.5));
            if (gsteep > gfoot * 3.0 || gwhole > 0.02) {
                bool gwest = abs(gn.x) > abs(gn.z);
                guv = (gwest ? gp.zy : gp.xy) / 1.5;
                gux = (gwest ? gdx.zy : gdx.xy) / 1.5;
                guy = (gwest ? gdy.zy : gdy.xy) / 1.5;
            }
            ScanTexel gb = scanRead(barkAlbedo, barkNormal, barkPacked, guv, gux, guy);
            float3 px = dfdx(_surface.position), py = dfdy(_surface.position);
            float3 ga = cross(py, gflat), gc = cross(gflat, px);
            float gside = dot(px, ga) < 0.0 ? -1.0 : 1.0;
            float3 gt = (ga * gux.x + gc * guy.x) * gside, gv = (ga * gux.y + gc * guy.y) * gside;
            gt *= rsqrt(max(dot(gt, gt), 1e-14));
            gv *= rsqrt(max(dot(gv, gv), 1e-14));
            float gbold = 1.5;
            gfinal = normalize(gflat * max(gb.normal.z, 0.2) + (gt * gb.normal.x + gv * gb.normal.y) * gbold);
            float gtone = dot(gb.color, float3(0.33)) / 0.081;
            gcolor *= mix(1.0, clamp(gtone, 0.25, 2.2), 0.92);
            gcolor = mix(gcolor, gcolor.ggg * float3(1.08, 1.0, 0.92), 0.25);
            float gridge = gb.height;
            gridgeOut = gridge;
            float gcrest = smoothstep(0.30, 0.66, gridge);
            gcolor *= mix(0.42, 1.75, gcrest) * mix(1.0, mix(0.60, 0.94, gcrest), gwet);
            float gedgeon = pow(1.0 - saturate(dot(gflat, _surface.view)), 3.0);
            grough = mix(mix(0.90, 0.66, gwet * (1.0 - gcrest)), 0.46, gedgeon * (0.4 + 0.6 * gcrest));
            float gweather = smoothstep(-0.15, 0.75, dot(gn, float3(-0.62, 0.30, 0.72)));
            gshade *= mix(1.0, gb.occlusion, 0.75);
            float glichen = smoothstep(0.60, 0.74, giantSoft(giantGrain, gp * 5.2) * 0.62 + giantClose(giantGrain, gp * 17.0, gfoot * 17.0) * 0.38 + (gridge - 0.5) * 0.12 + gweather * 0.16 - 0.05) * (1.0 - in.giantB.y) * smoothstep(0.5, 1.6, gp.y);
            gcolor = mix(gcolor, float3(0.275, 0.295, 0.240) * (0.65 + 0.7 * giantClose(giantGrain, gp * 60.0, gfoot * 60.0)), glichen * 0.72);
            float gmossy = in.giantB.x;
            float gmoss = smoothstep(0.30, 0.62, gmossy + (giantClose(giantGrain, gp * 8.0, gfoot * 8.0) - 0.5) * 0.35 + (0.5 - gridge) * 0.22);
            if (gmoss > 0.01) {
                float3 gw = abs(gn);
                float2 muv = gw.y > max(gw.x, gw.z) ? gp.xz : gw.x > gw.z ? gp.zy : gp.xy;
                float2 mux = gw.y > max(gw.x, gw.z) ? gdx.xz : gw.x > gw.z ? gdx.zy : gdx.xy;
                float2 muy = gw.y > max(gw.x, gw.z) ? gdy.xz : gw.x > gw.z ? gdy.zy : gdy.xy;
                ScanTexel gm = scanRead(mossAlbedo, mossNormal, mossPacked, muv * 0.9, mux * 0.9, muy * 0.9);
                float gfuzz = giantClose(giantGrain, gp * 90.0, gfoot * 90.0);
                float3 gmcol = mix(float3(0.026, 0.030, 0.013), float3(0.066, 0.070, 0.031), saturate(gm.height * 0.9 + (gfuzz - 0.5) * 0.7)) * mix(1.0, 0.72, gwet);
                gcolor = mix(gcolor, gmcol, gmoss);
                grough = mix(grough, 0.92, gmoss);
                float3 gpuff = (float3(giantClose(giantGrain, gp * 34.0 + 3.0, gfoot * 34.0), giantClose(giantGrain, gp * 34.0 + 13.0, gfoot * 34.0), giantClose(giantGrain, gp * 34.0 + 23.0, gfoot * 34.0)) - 0.5) * gnear;
                gfinal = normalize(mix(gfinal, gflat, gmoss * 0.75) + gpuff * gmoss * 0.75);
                gshade *= mix(1.0, 0.72 + 0.28 * gfuzz, gmoss);
            }
            gcolor = mix(gcolor, float3(0.016, 0.011, 0.008), in.giantB.y * 0.92);
            grough = mix(grough, 0.45, in.giantB.y * 0.6);
            float gburn = smoothstep(0.0, 0.35, gchar * 1.5 - giantSoft(giantGrain, gp * 1.3 + 5.0) * 0.55 - gp.y * 0.015);
            if (gburn > 0.0) {
                float3 gcoal = mix(float3(0.010, 0.009, 0.009), float3(0.055, 0.052, 0.050), smoothstep(0.62, 0.95, gridge) * giantClose(giantGrain, gp * 11.0, gfoot * 11.0));
                gcolor = mix(gcolor, gcoal, gburn);
                grough = mix(grough, 0.72, gburn);
                float gheat = saturate(gchar * (1.0 - gchar) * 5.0) * gburn;
                float gpulse = giantSoft(giantGrain, gp * 3.1 + float3(0.0, -giantTime * 0.35, 0.0)) * (0.6 + 0.4 * giantSoft(giantGrain, gp * 9.0 + giantTime * 1.3));
                float gvein = smoothstep(0.46, 0.12, gridge + gb.occlusion * 0.15) * smoothstep(0.34, 0.62, gpulse);
                gglow = mix(float3(0.9, 0.10, 0.010), float3(2.0, 0.62, 0.10), gvein * gpulse) * gvein * gheat * 2.0;
            }
        } else {
            float gcav = 1.0, gh = 0.5, gbump = 0.0;
            if (gkind == 0) {
                float2 g1 = giantHideRead(giantHide, gp, gdx, gdy, gn, 1.12, glean, 0.30 + 0.62 * smoothstep(0.30, 0.72, giantSoft(giantGrain, gp * 1.45 + 4.0)) + 0.3 * in.giantA.y + 0.28);
                float2 g2 = giantHideRead(giantHide, gp + 3.7, gdx, gdy, gn, 0.36, glean, 0.32 + 0.55 * smoothstep(0.35, 0.75, giantSoft(giantGrain, gp * 0.9 + 11.0)));
                gh = g1.x * 0.65 + g2.x * 0.35;
                gcav = g1.y * 0.65 + g2.y * 0.35;
                float gpatchy = giantSoft(giantGrain, gp * 2.7 + 21.0) * 0.45 + giantSoft(giantGrain, gp * 7.0 + 5.0) * 0.35 + giantClose(giantGrain, gp * 17.0, gfoot * 17.0) * 0.20;
                float gruddy = smoothstep(0.48, 0.70, giantSoft(giantGrain, gp * 3.6 + 33.0));
                gcolor *= 0.74 * (0.50 + 0.86 * gh) * mix(0.60, 1.26, smoothstep(0.30, 0.70, gpatchy));
                gcolor *= mix(float3(0.94, 1.0, 1.02), float3(1.16, 0.88, 0.80), gruddy * 0.8);
                gcolor = mix(gcolor, float3(0.016, 0.011, 0.008), (1.0 - gcav) * 0.72);
                gshade *= mix(0.62, 1.0, gcav);
                float gfilm = giantSoft(giantGrain, gp * float3(3.4, 0.9, 3.4) + 8.0) * 0.6 + giantClose(giantGrain, gp * float3(13.0, 2.2, 13.0), gfoot * 13.0) * 0.4;
                float gsoak = gwet * smoothstep(0.56, 0.74, gfilm + 0.10 * dot(gn, gup) + (0.5 - gh) * 0.16);
                gcolor *= mix(1.0, 0.60, gwet);
                float gdamp = smoothstep(0.56, 0.36, in.giantKind.y) * smoothstep(0.30, 0.60, gfilm);
                grough = mix(mix(0.84 - 0.08 * gh, 0.40, gsoak), 0.33, gdamp) + 0.08 * (1.0 - gnear);
                float gmud = smoothstep(0.32, 0.72, in.giantA.x + (0.5 - gh) * 0.55 + (giantClose(giantGrain, gp * 7.0, gfoot * 7.0) - 0.5) * 0.5);
                gcolor = mix(gcolor, mix(float3(0.026, 0.019, 0.014), float3(0.066, 0.049, 0.034), gpatchy) * (0.6 + 0.7 * gh), gmud * 0.88);
                grough = mix(grough, mix(0.92, 0.70 - 0.22 * smoothstep(0.55, 0.75, gfilm), gwet), gmud);
                glean *= mix(1.0, 0.72, gmud);
                gcolor = mix(gcolor, float3(0.030, 0.013, 0.010), glid);
                grough = mix(grough, 0.35, glid);
                float gopen = (1.0 - glid) * in.giantA.z * smoothstep(in.giantA.w, in.giantA.w + 0.12, gwounds);
                if (gopen > 0.01) {
                    float gblood = smoothstep(0.18, 0.50, gopen + (giantClose(giantGrain, gp * float3(16.0, 5.0, 16.0), gfoot * 16.0) - 0.5) * 0.35 + (0.5 - gh) * 0.2);
                    gcolor = mix(gcolor, float3(0.062, 0.0065, 0.0045), gblood * 0.9);
                    float gmeat = smoothstep(0.78, 0.92, gopen);
                    gcolor = mix(gcolor, float3(0.170, 0.026, 0.020) * (0.6 + 0.8 * giantClose(giantGrain, gp * float3(9.0, 60.0, 60.0), gfoot * 60.0)), gmeat);
                    grough = mix(grough, 0.24, gblood);
                }
            } else if (gkind == 1) {
                float3 none = 0.0;
                float ggrain = giantClose(giantGrain, gp * float3(70.0, 16.0, 70.0), gfoot * 70.0);
                gcolor *= 0.65 + 0.6 * ggrain;
                grough = 0.30 + 0.25 * ggrain;
                giantHideRead(giantHide, gp, gdx, gdy, gn, 2.6, glean, 0.22);
            } else if (gkind == 2) {
                float grim = length(in.giantA.xy);
                float gray = giantSoft(giantGrain, float3(atan2(in.giantA.y, in.giantA.x) * 6.0, grim * 3.0, 1.0));
                float3 giris = mix(float3(0.030, 0.014, 0.006), float3(0.085, 0.042, 0.014), gray) * smoothstep(0.62, 0.50, grim);
                gcolor = mix(giris, mix(float3(0.17, 0.115, 0.080), float3(0.10, 0.030, 0.022), gray), smoothstep(0.56, 0.66, grim));
                gcolor *= smoothstep(0.22, 0.30, grim) * (in.giantState.y > 0.0 || in.giantB.y > 0.5 ? 0.0 : 1.0);
                gcolor *= mix(1.0, 0.25, smoothstep(0.0, 0.8, in.giantA.y));
                grough = 0.06;
            } else if (gkind == 3 || gkind == 9) {
                float2 luv = gkind == 3 ? float2(in.giantA.x, in.giantA.y * in.giantA.z * 0.5 + in.giantA.w * 0.37) : in.giantA.xy;
                float2 lux = dfdx(luv), luy = dfdy(luv);
                ScanTexel gl = scanRead(leatherAlbedo, leatherNormal, leatherPacked, luv * 1.3, lux * 1.3, luy * 1.3);
                float gworn = giantSoft(giantGrain, gp * 2.7) * 0.6 + giantClose(giantGrain, gp * 9.0, gfoot * 9.0) * 0.4;
                float3 gst = cross(gn, float3(0.0, 1.0, 0.0));
                gst *= rsqrt(max(dot(gst, gst), 1e-4));
                glean += (gst * gl.normal.x + cross(gst, gn) * gl.normal.y) * 1.3;
                float gpore = giantClose(giantGrain, gp * 95.0, gfoot * 95.0);
                gcolor *= clamp(dot(gl.color, float3(0.33)) / 0.053, 0.35, 1.9) * (0.50 + 0.75 * gworn) * (0.82 + 0.36 * gpore);
                float gsweat = smoothstep(0.50, 0.68, giantSoft(giantGrain, gp * float3(2.3, 1.5, 2.3) + 14.0));
                grough = mix(0.94, 0.70, smoothstep(0.35, 0.70, gworn));
                if (gkind == 3) {
                    float gedge = abs(in.giantA.y);
                    float galong = in.giantA.x;
                    float gbend = giantClose(giantGrain, float3(galong * 24.0, in.giantA.y * 0.9 + 3.0, in.giantA.w * 5.0), gfoot * 24.0);
                    float gcrease = smoothstep(0.36, 0.20, gbend) * smoothstep(0.35, 0.60, giantSoft(giantGrain, float3(galong * 2.6, in.giantA.w * 3.0, 1.0)));
                    gbump -= 0.0060 * gcrease;
                    gcolor *= 1.0 - 0.55 * gcrease;
                    float gscuff = smoothstep(0.62, 0.98, gedge + 0.42 * (giantClose(giantGrain, gp * 19.0, gfoot * 19.0) - 0.5) + 0.25 * (gworn - 0.5));
                    gcolor = mix(gcolor, float3(0.150, 0.108, 0.072) * (0.55 + 0.7 * gpore), gscuff * 0.55);
                    gcolor *= mix(1.0, 0.42, gsweat * smoothstep(0.95, 0.35, gedge));
                    grough = mix(grough, 0.58, gsweat * 0.6);
                    float gline = abs(gedge - 0.80) * in.giantA.z * 0.5, gstep = fract(galong * 15.0);
                    float gthread = step(0.34, gstep) * smoothstep(0.0075, 0.0045, gline);
                    float ghole = smoothstep(0.0062, 0.0036, length(float2(min(gstep, 1.0 - gstep) / 15.0 - 0.011, gline)));
                    float gnip = smoothstep(0.022, 0.006, gline);
                    gbump += (0.0028 * gthread - 0.0040 * gnip) * gnear;
                    gcolor = mix(gcolor, float3(0.120, 0.092, 0.060), gthread * gnear * 0.75);
                    gcolor *= 1.0 - 0.60 * ghole * gnear;
                    float gcut = smoothstep(1.02, 1.10, gedge);
                    gcolor = mix(gcolor, float3(0.125, 0.085, 0.056) * (0.45 + 0.9 * gpore), gcut * 0.8);
                } else {
                    float2 gpatch = float2(in.giantA.x * 2.2, in.giantA.y * 2.0);
                    float2 gcellf = abs(fract(gpatch + 0.15 * (giantSoft(giantGrain, gp * 3.0) - 0.5)) - 0.5) * 2.0;
                    float gseam = smoothstep(0.93, 0.98, max(gcellf.x, gcellf.y));
                    float gdirt = giantSoft(giantGrain, gp * float3(2.1, 0.8, 2.1) + 6.0) * 0.6 + giantClose(giantGrain, gp * float3(11.0, 2.6, 11.0), gfoot * 11.0) * 0.4;
                    gcolor *= (1.0 - 0.60 * gseam) * mix(0.34, 1.0, smoothstep(0.30, 0.70, gdirt)) * mix(0.68, 1.08, giantSoft(giantGrain, float3(floor(gpatch), 3.0) * 7.3));
                    float gfolds = giantClose(giantGrain, gp * float3(19.0, 5.0, 19.0) + 2.0, gfoot * 19.0);
                    float gpleat = 1.0 - abs(giantSoft(giantGrain, gp * float3(6.5, 1.3, 6.5) + 9.0) * 2.0 - 1.0);
                    gpleat = smoothstep(0.62, 1.0, gpleat);
                    float gcrack = smoothstep(0.07, 0.0, abs(giantClose(giantGrain, gp * float3(41.0, 23.0, 41.0) + 17.0, gfoot * 41.0) - 0.5)) * smoothstep(0.50, 0.70, gworn) * gnear;
                    gbump += 0.0150 * (gfolds - 0.5) - 0.0200 * gpleat - 0.0012 * gcrack - 0.0040 * gseam;
                    gcolor *= 1.0 - 0.14 * gpleat;
                    grough = mix(0.98, 0.90, smoothstep(0.35, 0.70, gworn));
                    gcolor *= 1.0 - 0.32 * gcrack;
                    gcolor *= mix(1.0, 0.50, gsweat * smoothstep(0.75, 0.05, in.giantA.y));
                    float ghem = smoothstep(0.93, 0.985, in.giantA.y + 0.05 * (gpore - 0.5));
                    gcolor = mix(gcolor, float3(0.165, 0.122, 0.080) * (0.5 + 0.8 * gpore), ghem * 0.6);
                    gcolor = mix(gcolor, float3(0.036, 0.026, 0.018), smoothstep(0.25, 0.75, in.giantA.z * (0.35 + 0.9 * gdirt)) * 0.75);
                }
                grough = mix(grough, grough * (gkind == 9 ? 0.90 : 0.76), gwet);
                gcolor *= mix(1.0, 0.68, gwet);
                gh = gworn;
            } else if (gkind == 4) {
                float gcoil = fract(in.giantA.y * 3.0 + in.giantA.x / max(in.giantA.z, 0.01) * 0.16);
                float gbulge = 1.0 - pow(abs(gcoil * 2.0 - 1.0), 2.0);
                gcolor *= 0.30 + 0.85 * gbulge;
                gcolor *= 0.8 + 0.4 * giantClose(giantGrain, gp * 45.0, gfoot * 45.0);
                gshade *= 0.5 + 0.5 * gbulge;
                float3 gslope = cross(gn, float3(0.31, 0.83, 0.45)) * (gcoil * 2.0 - 1.0) * 0.55 * gnear;
                glean += gslope;
                gcolor *= mix(1.0, 0.6, gwet);
            } else if (gkind == 5) {
                ScanTexel gb = scanTriplanar(barkAlbedo, barkNormal, barkPacked, gp * 0.62, gdx * 0.62, gdy * 0.62, gn, 0.8);
                float ggrain = giantClose(giantGrain, gp * float3(46.0, 2.4, 46.0), gfoot * 46.0) * 0.6 + giantClose(giantGrain, gp * float3(130.0, 6.0, 130.0), gfoot * 130.0) * 0.4;
                float gknot = giantSoft(giantGrain, gp * float3(5.0, 1.1, 5.0) + 3.0);
                float gsplit = smoothstep(0.040, 0.0, abs(giantClose(giantGrain, gp * float3(21.0, 1.7, 21.0) + 8.0, gfoot * 21.0) - 0.5)) * smoothstep(0.42, 0.62, gknot);
                gcolor *= mix(0.40 + 1.15 * ggrain, clamp(dot(gb.color, float3(0.33)) / 0.081, 0.3, 2.0), 0.5) * mix(0.55, 1.25, smoothstep(0.30, 0.70, gknot)) * mix(1.0, 0.62, gwet);
                gcolor = mix(gcolor, gcolor.ggg * float3(1.10, 1.0, 0.90), 0.35);
                gcolor *= 1.0 - 0.75 * gsplit;
                gbump += 0.0035 * (ggrain - 0.5) - 0.0070 * gsplit;
                glean += (gb.normal - gn) * 1.0;
                grough = mix(0.94, 0.70, gwet);
                gshade *= mix(1.0, gb.occlusion, 0.5);
                gcolor = mix(gcolor, float3(0.010), smoothstep(0.1, 0.7, gchar * 1.3 - giantSoft(giantGrain, gp * 2.0) * 0.4));
            } else if (gkind == 6) {
                ScanTexel gr = scanTriplanar(cliffAlbedo, cliffNormal, cliffPacked, gp * 0.75, gdx * 0.75, gdy * 0.75, gn, 1.0);
                gcolor *= clamp(gr.color / 0.159, 0.4, 2.0) * mix(1.0, 0.66, gwet);
                glean += gr.normal - gn;
                grough = mix(0.85, 0.42, gwet);
                gshade *= gr.occlusion;
            } else if (gkind == 7) {
                float2 gdent = giantHideRead(giantHide, gp, gdx, gdy, gn, 1.7, glean, 0.35);
                float grust = smoothstep(0.35, 0.7, giantClose(giantGrain, gp * 11.0, gfoot * 11.0) * 0.6 + giantClose(giantGrain, gp * 37.0, gfoot * 37.0) * 0.4);
                gcolor = mix(gcolor * (0.7 + 0.5 * gdent.x), float3(0.095, 0.040, 0.019), grust * 0.8);
                gmetal = 0.85 * (1.0 - grust);
                grough = mix(0.42, 0.78, grust);
            } else if (gkind == 8) {
                gcolor *= 0.6 + 0.8 * giantClose(giantGrain, gp * float3(80.0, 9.0, 80.0), gfoot * 80.0);
                grough = mix(0.55, 0.36, gwet);
            } else {
                gcolor *= 0.7 + 0.5 * giantClose(giantGrain, gp * 40.0, gfoot * 40.0);
                grough = 0.6;
            }
            if (gstone > 0.0 && gkind < 10) {
                float ghard = gkind == 0 || gkind == 1 || gkind == 2 ? 1.0 : 0.55;
                float gwarp = giantSoft(giantGrain, gp * 2.1) * 0.32 + giantClose(giantGrain, gp * 9.0, gfoot * 9.0) * 0.10 + (gh - 0.5) * 0.14;
                float gturned = smoothstep(0.0, 0.10, gstone * 1.55 - in.giantB.x - gwarp) * ghard;
                if (gkind != 0) { gturned = smoothstep(0.72, 1.0, gstone) * ghard; }
                if (gturned > 0.002) {
                    ScanTexel gr = scanTriplanar(cliffAlbedo, cliffNormal, cliffPacked, gp * 0.62, gdx * 0.62, gdy * 0.62, gn, 1.0);
                    float3 grock = gr.color * mix(0.92, 1.18, giantSoft(giantGrain, gp * 1.7)) * (0.70 + 0.45 * gh);
                    grock = mix(grock, float3(0.200, 0.205, 0.165) * (0.7 + 0.6 * gh), smoothstep(0.60, 0.80, giantSoft(giantGrain, gp * 4.3 + 2.0)) * 0.5);
                    float gcrack = smoothstep(0.035, 0.0, abs(giantSoft(giantGrain, gp * 2.7 + 9.0) - 0.5)) * smoothstep(0.45, 0.6, giantSoft(giantGrain, gp * 1.1));
                    grock *= 1.0 - 0.75 * gcrack;
                    gcolor = mix(gcolor, grock * mix(1.0, 0.74, gwet), gturned);
                    glean = mix(glean, glean * 0.55 + (gr.normal - gn) * 0.95, gturned);
                    grough = mix(grough, mix(0.86, 0.60, gwet), gturned);
                    gmetal *= 1.0 - gturned;
                    gshade *= mix(1.0, gr.occlusion, gturned);
                }
            }
            glean -= gn * dot(glean, gn);
            float3 gturn = gX * glean.x + gY * glean.y + gZ * glean.z;
            gfinal = normalize(gflat + (scn_frame.viewTransform * float4(gturn, 0.0)).xyz);
            float2 grise = float2(dfdx(gbump), dfdy(gbump)) * gnear;
            if (abs(grise.x) + abs(grise.y) > 0.0) {
                float3 gpx = dfdx(_surface.position), gpy = dfdy(_surface.position);
                float3 gra = cross(gpy, gflat), grb = cross(gflat, gpx);
                float gdet = dot(gpx, gra);
                float3 gfall = (gra * grise.x + grb * grise.y) * sign(gdet);
                float gsize = max(abs(gdet), 1e-9), gtall = length(gfall) / gsize;
                gfinal = normalize(gfinal - gfall / gsize * min(1.0, 1.1 / max(gtall, 1e-4)));
            }
        }
        if (gkind == 10 || gkind == 11) {
            float3 gworld = normalize((scn_frame.inverseViewTransform * float4(gfinal, 0.0)).xyz);
            float grim = pow(1.0 - saturate(dot(gflat, _surface.view)), 3.0) * saturate(dot(gworld, float3(-0.80, 0.50, 0.33)) * 0.7 + 0.3) * smoothstep(-0.1, 0.7, gworld.y);
            gglow += float3(0.62, 0.74, 1.0) * grim * smoothstep(2.0, 5.0, gp.y) * (0.4 + 0.6 * smoothstep(0.35, 0.7, gridgeOut)) * 0.05 * (1.0 - in.giantState.y);
        }
        _surface.normal = gfinal;
        _surface.diffuse = float4(gcolor * mix(0.55, 1.0, saturate(gshade * 1.4)), 1.0);
        _surface.roughness = saturate(grough);
        _surface.metalness = gmetal;
        _surface.ambientOcclusion = saturate(gshade);
        _surface.emission.rgb += gglow;
        """
    }

    static let leafVertex = """
    #pragma arguments
    texture2d<float> giantBones;
    float giantRow;
    #pragma varyings
    float3 giantLeaf;
    float3 giantSpot;
    float4 giantState;
    float giantStyle;
    #pragma body
    \(skinning)
    float3 giantOut = float3(dot(giantRA, float4(giantRestP, 1.0)), dot(giantRB, float4(giantRestP, 1.0)), dot(giantRC, float4(giantRestP, 1.0)));
    float giantLoose = _geometry.texcoords[2].y;
    float giantSeed = _geometry.texcoords[4].x;
    float giantBeat = giantAirs.w * (3.2 + 4.0 * giantSeed) + giantSeed * 40.0;
    float giantForce = length(giantAirs.xz);
    giantOut += (giantAirs.xyz * 0.020 * (1.0 + 0.6 * sin(giantBeat * 0.37 + giantRestP.x)) + float3(sin(giantBeat), 0.6 * sin(giantBeat * 1.31 + 2.0), cos(giantBeat * 0.83)) * (0.006 + 0.0035 * giantForce)) * giantLoose;
    _geometry.position = float4(giantOut, 1.0);
    _geometry.normal = normalize(float3(dot(giantRA.xyz, giantRestN), dot(giantRB.xyz, giantRestN), dot(giantRC.xyz, giantRestN)) + float3(0.0, 0.00001, 0.0));
    out.giantLeaf = float3(_geometry.texcoords[3], giantSeed);
    out.giantSpot = giantRestP;
    out.giantState = giantLife;
    out.giantStyle = _geometry.texcoords[2].x;
    """

    static func leafSurface(fading: Bool) -> String {
        """
        #pragma arguments
        float giantFade;
        float giantTime;
        #pragma declaration
        \(common)
        #pragma body
        \(fading ? "{ float giantCut = giantDither(in.fragmentPosition.xy); if (giantFade >= 0.0 ? giantCut > giantFade : giantCut <= 1.0 + giantFade) discard_fragment(); }" : "")
        float2 gu = in.giantLeaf.xy;
        float gseed = in.giantLeaf.z;
        int gstyle = int(in.giantStyle + 0.5);
        float gfoot = max(fwidth(gu.x), fwidth(gu.y));
        float gkeep = 0.0, gdark = 1.0;
        float gs = abs(gu.x);
        if (gstyle == 0) {
            float gwide = pow(sin(pow(saturate(gu.y), 0.72) * 3.0), 0.65) * (0.74 + 0.24 * cos(gu.y * 31.0 + gseed * 3.0 + sign(gu.x) * 0.5));
            gkeep = gwide - gs - 0.25 * step(0.86, giantNoise(float3(gu * 5.0, gseed * 40.0)));
            float gvein = smoothstep(0.09, 0.0, gs) + 0.55 * smoothstep(0.22, 0.0, abs(fract(gu.y * 5.0 - gs * 0.9) - 0.5)) * (1.0 - gs);
            gdark = 0.72 + 0.45 * giantNoise(float3(gu * 3.0, gseed * 20.0)) + gvein * 0.25;
        } else if (gstyle == 1) {
            float gwide = pow(sin(saturate(gu.y * 0.94 + 0.04) * 3.14159), 0.5) * 0.98;
            float gcomb = abs(fract(gu.y * 10.0 - gs * 1.2 + step(0.0, gu.x) * 0.5) - 0.5) * 2.0;
            float gneedle = mix(0.62 - gcomb, 0.10 + 0.5 * giantHash(float3(floor(gu.y * 10.0 - gs * 1.2), gseed * 71.0, gu.x > 0.0 ? 1.0 : 2.0)) - 0.55 * gs, smoothstep(0.10, 0.34, gfoot));
            gkeep = max(min(gwide - gs, gneedle), 0.055 - gs);
            gdark = 0.70 + 0.5 * (1.0 - gcomb);
        } else if (gstyle == 2) {
            float2 gd = float2(gu.x * 0.5, gu.y * 1.35 + 0.02);
            float gangle = atan2(gd.x, gd.y), greach = length(gd);
            float gray = gangle * 9.0 + gseed * 9.0;
            float gcomb = abs(fract(gray) - 0.5) * 2.0;
            float gedge = 1.18 + 0.28 * giantHash(float3(floor(gray), gseed * 91.0, 3.0)) - greach;
            gkeep = min(gedge, mix(0.42 - gcomb * (0.6 + 0.5 * greach), 0.10 + 0.45 * giantHash(float3(floor(gray), gseed * 33.0, 5.0)) - 0.3 * greach, smoothstep(0.10, 0.34, gfoot)));
            gdark = 0.65 + 0.6 * giantHash(float3(floor(gray), gseed * 17.0, 9.0));
        } else if (gstyle == 3) {
            float gwarp = gu.x * 4.5 + sin(gu.y * 7.0 + gseed * 30.0) * 0.6 * gu.y;
            float gstrand = giantNoise(float3(gwarp * 2.2, gu.y * 1.6, gseed * 60.0)) * 0.6 + giantNoise(float3(gwarp * 5.0, gu.y * 5.0, gseed * 80.0)) * 0.4;
            gkeep = gstrand - 0.36 - 0.34 * gu.y - 0.30 * gs * gs + 0.10 * smoothstep(0.03, 0.15, gfoot);
            gdark = 0.6 + 0.8 * gstrand;
        } else {
            float gwide = (1.0 - gu.y) * smoothstep(0.0, 0.14, gu.y) * 1.05;
            float gcomb = abs(fract(gu.y * 12.0 - gs * 0.5 + step(0.0, gu.x) * 0.5) - 0.5) * 2.0;
            gkeep = max(min(gwide - gs, mix(0.74 - gcomb, 0.2, smoothstep(0.03, 0.12, gfoot))), 0.05 - gs);
            gdark = 0.75 + 0.4 * (1.0 - gcomb);
        }
        float gburn = saturate(in.giantState.y * 2.6);
        if (gkeep < 0.0 || gburn > 0.12 + 0.86 * fract(gseed * 7.13)) discard_fragment();
        float3 gcolor = _surface.diffuse.rgb * gdark * mix(1.0, 0.74, in.giantState.w);
        float gscorch = smoothstep(0.0, 0.10, gburn - fract(gseed * 7.13) * 0.86 + 0.05);
        gcolor = mix(gcolor, float3(0.012, 0.009, 0.007), gscorch);
        float3 gn = normalize(_surface.normal);
        if (dot(gn, _surface.view) < 0.0) gn = -gn;
        _surface.normal = gn;
        _surface.ambientOcclusion *= _surface.diffuse.a;
        _surface.diffuse = float4(gcolor, 1.0);
        _surface.roughness = gstyle == 3 ? 0.9 : mix(0.60, 0.42, in.giantState.w);
        float3 gworld = (scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz;
        _surface.emission.rgb += float3(0.62, 0.74, 1.0) * pow(saturate(dot(gworld, float3(-0.80, 0.50, 0.33))), 3.0) * smoothstep(3.5, 7.0, in.giantSpot.y) * 0.010 * (1.0 - gburn);
        _surface.metalness = 0.0;
        _surface.emission.rgb += float3(1.6, 0.32, 0.04) * gscorch * (1.0 - smoothstep(0.10, 0.16, gburn - fract(gseed * 7.13) * 0.86 + 0.05)) * step(0.01, gburn);
        """
    }

    static let leafLight = """
    \(FlameField.sceneLight)
    float3 giantLit = sceneLight;
    float giantFace = dot(_surface.normal, _light.direction);
    float giantAhead = pow(saturate(-dot(_surface.view, _light.direction)), 4.0);
    float3 giantHalf = normalize(_light.direction + _surface.view);
    float giantAl = max(_surface.roughness * _surface.roughness, 0.03);
    float giantNH = saturate(dot(_surface.normal, giantHalf));
    float giantD = giantAl / max(giantNH * giantNH * (giantAl * giantAl - 1.0) + 1.0, 0.0001);
    float giantF = 0.04 + 0.96 * pow(1.0 - saturate(dot(_light.direction, giantHalf)), 5.0);
    _lightingContribution.diffuse += giantLit * (saturate(giantFace) * 0.72 + saturate(-giantFace) * 0.28 * (0.7 + 1.3 * giantAhead));
    _lightingContribution.specular += giantLit * saturate(giantFace) * min(giantD * giantD, 60.0) * giantF * 0.25;
    """
}

private final class GiantStock {
    static let shared = GiantStock()
    final class Set {
        var body = [SCNGeometry?](repeating: nil, count: 4)
        var leaf = [SCNGeometry?](repeating: nil, count: 4)
        var triangles = [0, 0, 0, 0]
        var hull: [(V3, V4, Bool)] = []
        var hitches: [V3] = []
        let rest: TrollRest?, pivots: [V3], scale: Float
        fileprivate var asked = [false, false, true, true]
        fileprivate var near: Float = 0
        fileprivate let troll: TrollSmith?, warden: WardenSmith?

        init(_ kind: GiantKind) {
            troll = kind.warden ? nil : TrollSmith(kind)
            warden = kind.warden ? WardenSmith(kind) : nil
            rest = troll?.rest
            pivots = troll?.rest.pivot ?? warden!.pivot
            scale = troll?.plan.scale ?? 1
        }
    }
    private let lock = NSLock()
    private let baking = NSLock()
    private var sets: [GiantKind: Set] = [:]
    private var asked = Swift.Set<GiantKind>()
    private var skin: MTLTexture?
    private var speckle: MTLTexture?
    private var orders: [(Set, Int)] = []
    private let queue = DispatchQueue(label: "vesper.giants", qos: .utility)

    func hide(_ device: MTLDevice) -> MTLTexture? {
        baking.lock()
        defer { baking.unlock() }
        if skin == nil { skin = Hide.make(device) }
        return skin
    }

    func grain(_ device: MTLDevice) -> MTLTexture? {
        baking.lock()
        defer { baking.unlock() }
        if speckle == nil { speckle = Grain.make(device) }
        return speckle
    }

    func ready(_ kind: GiantKind) -> Set? {
        lock.lock()
        defer { lock.unlock() }
        if let found = sets[kind] { return found }
        if asked.insert(kind).inserted {
            queue.async(qos: .userInitiated) { [self] in
                let made = Set(kind)
                build(made, 3)
                lock.lock()
                sets[kind] = made
                lock.unlock()
                queue.async(qos: .userInitiated) { [self] in build(made, 2) }
            }
        }
        return nil
    }

    func coarse(_ kinds: [GiantKind]) {
        lock.lock()
        let mine = kinds.filter { asked.insert($0).inserted }
        lock.unlock()
        DispatchQueue.concurrentPerform(iterations: mine.count) { i in
            let made = Set(mine[i])
            build(made, 3)
            lock.lock()
            sets[mine[i]] = made
            lock.unlock()
        }
        for kind in mine { if let set = ready(kind) { queue.async(qos: .userInitiated) { [self] in build(set, 2) } } }
    }

    func forget() {
        lock.lock()
        if !orders.isEmpty { for (set, _) in orders { set.near *= 0.9 } }
        lock.unlock()
    }

    private func fill() {
        lock.lock()
        guard let at = orders.indices.max(by: { orders[$0].0.near * (orders[$0].1 == 1 ? 3 : 1) < orders[$1].0.near * (orders[$1].1 == 1 ? 3 : 1) }) else { lock.unlock(); return }
        let (set, level) = orders.remove(at: at)
        lock.unlock()
        build(set, level)
    }

    func finest(_ set: Set, _ want: Int, _ sharp: Float = 0) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if set.body[want] != nil { return want }
        for level in want == 0 ? [1, 0] : [want] where !set.asked[level] {
            set.asked[level] = true
            orders.append((set, level))
            queue.async(qos: .utility) { [self] in fill() }
        }
        if want < 2 { set.near = max(set.near, sharp) }
        return (want..<4).first { set.body[$0] != nil } ?? 3
    }

    func shape(_ set: Set, _ level: Int) -> (SCNGeometry?, SCNGeometry?) {
        lock.lock()
        defer { lock.unlock() }
        return (set.body[level], set.leaf[level])
    }

    func wait(_ kinds: [GiantKind], fine: Bool = true) {
        for k in kinds { _ = ready(k) }
        queue.sync {}
        queue.sync {}
        guard fine else { return }
        for k in kinds { if let set = ready(k) { for level in [1, 0] { _ = finest(set, level) } } }
        queue.sync {}
    }

    private func build(_ set: Set, _ level: Int) {
        let mesh: Mesh, cards: Mesh?
        if let warden = set.warden { let made = warden.build(level); mesh = made.0; cards = made.1 } else { mesh = set.troll!.build(level); cards = nil }
        let (body, leaf) = Offstage.build { (mesh.geometry(), cards?.geometry()) }
        lock.lock()
        set.body[level] = body
        set.leaf[level] = leaf
        set.triangles[level] = (mesh.faces.count + (cards?.faces.count ?? 0)) / 3
        if level == 2 { set.hull = mesh.hull() + (cards?.hull() ?? []) }
        if level == 3 {
            set.hitches = Array((set.troll?.anchors ?? []).prefix(2))
        }
        lock.unlock()
    }
}

private struct Joint {
    var p = V3.zero
    var r = matrix_identity_float3x3
    func at(_ local: V3) -> V3 { p + r * local }
}

private struct Lag {
    var x = V3.zero
    var v = V3.zero
    var live = false
    mutating func pull(_ goal: V3, _ rate: Float, _ damp: Float, _ dt: Float, cap: Float = 1e6) {
        if !live { x = goal; v = .zero; live = true; return }
        let n = max(1, Int((dt * rate / 0.35).rounded(.up)))
        let h = dt / Float(n)
        for _ in 0..<min(n, 12) {
            v += ((goal - x) * (rate * rate) - v * (2 * damp * rate)) * h
            let size = simd_length(v)
            if size > cap { v *= cap / size }
            x += v * h
        }
    }
}

private struct Sweep {
    var way = V3(0, -1, 0)
    var long: Float = 1
    var live = false
    static func turn(_ from: V3, _ to: V3, _ most: Float, _ over: V3) -> V3 {
        let near = simd_dot(from, to)
        let goal = near < -0.55 && simd_dot(from, over) < 0.75 ? over : to
        let angle = acos(max(-1, min(1, simd_dot(from, goal))))
        guard angle > most else { return goal }
        let axis = simd_cross(from, goal)
        return unit(spin(most, simd_length(axis) > 1e-4 ? unit(axis) : across(V3(1, 0, 0), from)) * from)
    }
    mutating func pull(_ goal: V3, _ arc: Float, _ slide: Float, _ least: Float, _ over: V3, _ dt: Float) -> V3 {
        let size = max(least, simd_length(goal)), to = unit(goal)
        if !live { way = to; long = size; live = true; return way * long }
        way = Sweep.turn(way, to, arc * dt, over)
        long += max(-slide * dt, min(slide * dt, size - long))
        return way * long
    }
}

private struct Slide {
    var x: Float = 0
    var v: Float = 0
    var still: Float = 0
    mutating func pull(_ goal: Float, _ most: Float, _ gain: Float, _ dt: Float) {
        let n = max(1, Int((dt * 120).rounded(.up))), h = dt / Float(n)
        for _ in 0..<n {
            let want = max(-most, min(most, (goal - x) * 14))
            let room = (abs(want) < abs(v) ? gain * 9 : gain) * h
            v += max(-room, min(room, want - v))
            x += v * h
        }
        if x > 0.97 { still += dt } else { still = 0 }
    }
}

private struct Stance {
    var v = SIMD32<Float>(repeating: 0)
    var lean: Float { get { v[0] } set { v[0] = newValue } }
    var twist: Float { get { v[1] } set { v[1] = newValue } }
    var roll: Float { get { v[2] } set { v[2] = newValue } }
    var crouch: Float { get { v[3] } set { v[3] = newValue } }
    var shift: V3 { get { V3(v[4], v[5], v[6]) } set { v[4] = newValue.x; v[5] = newValue.y; v[6] = newValue.z } }
    var off: V3 { get { V3(v[7], v[8], v[9]) } set { v[7] = newValue.x; v[8] = newValue.y; v[9] = newValue.z } }
    var main: V3 { get { V3(v[10], v[11], v[12]) } set { v[10] = newValue.x; v[11] = newValue.y; v[12] = newValue.z } }
    var haft: V3 { get { V3(v[13], v[14], v[15]) } set { v[13] = newValue.x; v[14] = newValue.y; v[15] = newValue.z } }
    var both: Float { get { v[16] } set { v[16] = newValue } }
    var curlOff: Float { get { v[17] } set { v[17] = newValue } }
    var curlMain: Float { get { v[18] } set { v[18] = newValue } }
    var jaw: Float { get { v[19] } set { v[19] = newValue } }
    var nod: Float { get { v[20] } set { v[20] = newValue } }
    var held: Float { get { v[21] } set { v[21] = newValue } }
    var load: Float { get { v[22] } set { v[22] = newValue } }
    var flare: Float { get { v[23] } set { v[23] = newValue } }
    var reach: Float { get { v[24] } set { v[24] = newValue } }
    var ground: Float { get { v[25] } set { v[25] = newValue } }
    var prop: Float { get { v[27] } set { v[27] = newValue } }
    var shake: Float { get { v[26] } set { v[26] = newValue } }
    func with(_ edit: (inout Stance) -> Void) -> Stance { var s = self; edit(&s); return s }
    static func blend(_ a: Stance, _ b: Stance, _ t: Float) -> Stance { Stance(v: a.v + (b.v - a.v) * t) }
    static func play(_ keys: [(Float, Stance, Float)], _ t: Float) -> (Stance, Float) {
        guard t > keys[0].0 else { return (keys[0].1, keys[0].2) }
        for i in 1..<keys.count where t < keys[i].0 {
            let u = (t - keys[i - 1].0) / (keys[i].0 - keys[i - 1].0)
            let fast = keys[i].2 > 14
            return (blend(keys[i - 1].1, keys[i].1, fast ? u * u : u * u * (3 - 2 * u)), keys[i].2)
        }
        return (keys[keys.count - 1].1, keys[keys.count - 1].2)
    }
}

private struct Step {
    var spot = V3.zero
    var from = V3.zero
    var yaw: Float = 0
    var fromYaw: Float = 0
    var lift: Float = 0
    var heel: Float = 0
    var flying = false
    var begun: Float = 0
    var mark: Float = 0
}

private class Rig {
    let set: GiantStock.Set
    let kind: GiantKind
    let ground: (Float, Float) -> Float
    var palette = [V4](repeating: .zero, count: 192)
    var joints = [Joint](repeating: Joint(), count: 64)
    var cues: [GiantCue] = []
    var last: GiantPose?
    var speed = V3.zero
    var push = V3.zero
    var rate: Float = 0
    var clock: Float = 0
    var steps: [Step] = []
    var stance = Stance()
    var pace = SIMD32<Float>(repeating: 0)
    var fresh = true
    var gaze = V3(0, 0, 1)
    var shaken: Float = 0
    var thud: Float = 0
    var struck = false
    var droppedDown = Slide()
    var wristTurn = [simd_quatf](repeating: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), count: 2)
    var at = V3.zero
    var acc = V3.zero
    var aim = V3.zero
    var drift = V3.zero
    var yaw: Float = 0
    var turning: Float = 0
    var wring: Float = 0
    var bearing: Float = 0
    var veer: Float = 0
    var phase: Float = 0
    var beat: Float = 0
    var restless = false
    var veil: Float = 1
    var leaving = false
    var fell = Slide()
    var grasp = Lag()
    var carrying: Float = 0
    var cap = SIMD32<Float>(repeating: 6)
    var kick = SIMD32<Float>(repeating: 60)

    init(_ set: GiantStock.Set, _ kind: GiantKind, _ ground: @escaping (Float, Float) -> Float) {
        self.set = set
        self.kind = kind
        self.ground = ground
        for i in 0..<3 { cap[i] = 2.8; kick[i] = 26 }
        cap[3] = 2.4
        kick[3] = 20
        for i in 4..<13 { cap[i] = 8.5; kick[i] = 130 }
        for i in 13..<16 { cap[i] = 6 }
        cap[16] = 2.2; cap[21] = 1.8; cap[24] = 2.2; cap[25] = 1.5
        for i in [16, 21, 24, 25] { kick[i] = 14 }
    }

    var scale: Float { return self.set.scale }
    func floor(_ p: V3) -> Float { ground(p.x, p.z) }
    func cue(_ k: GiantCue.Kind, _ id: Int, _ p: V3, _ power: Float, _ push: V3 = .zero) { cues.append(GiantCue(kind: k, id: id, place: p, power: power, push: push)) }
    func crossed(_ mark: Float, _ pose: GiantPose) -> Bool {
        guard let last, last.act == pose.act else { return false }
        return last.progress < mark && pose.progress >= mark
    }

    private func turned(_ a: Float) -> Float { atan2(sin(a), cos(a)) }

    private func follow(_ pose: GiantPose, _ dt: Float) {
        let m = kind.limits
        let stay = pose.act == .fall
        let n = max(1, Int((dt * 120).rounded(.up))), h = dt / Float(n)
        for _ in 0..<n {
            var gap = pose.place - at
            gap.y = 0
            let far = simd_length(gap), pull = min(far, (0.9 * m.brake * far).squareRoot())
            let fwd = V3(-sin(yaw), 0, -cos(yaw))
            var want = drift + (far > 1e-4 ? gap / far : .zero) * pull
            if stay { want = .zero }
            let size = simd_length(want)
            let most = m.top * (0.6 + 0.4 * clip(size > 1e-4 ? simd_dot(want / size, fwd) : 1)) * (1 - 0.3 * clip(abs(turning) / m.turn))
            if size > most { want *= most / size }
            var need = (want - speed) * 3
            let strong = simd_length(need), against = -simd_dot(need, speed) / max(1e-5, strong * simd_length(speed)), room = mix(m.gain * 0.94, m.brake, clip(against * 1.7 - 0.4) * clip(simd_length(speed) / 0.45))
            if strong > room { need *= room / strong }
            var change = need - acc
            let sharp = simd_length(change), give = m.jerk * h
            if sharp > give { change *= give / sharp }
            acc += change
            speed += acc * h
            at += speed * h

            let off = turned(pose.heading - yaw)
            let ease = min(abs(off) * 1.1, (0.8 * m.twist * abs(off)).squareRoot())
            var spinning = stay ? 0 : veer + (off < 0 ? -ease : ease)
            let quick = m.turn * (1 - 0.35 * clip(simd_length(speed) / m.top))
            spinning = max(-quick, min(quick, spinning))
            let ask = max(-m.twist, min(m.twist, (spinning - turning) * 3.4))
            wring += max(-m.wrench * h, min(m.wrench * h, ask - wring))
            turning += wring * h
            yaw = turned(yaw + turning * h)

            let go = simd_length(speed) + abs(turning) * kind.radius * 0.45
            let long = kind.stride * (0.5 + 0.5 * min(1.4, (go / kind.pace).squareRoot()))
            var cadence = go < 0.03 ? 0 : go / long
            if restless { cadence = max(cadence, kind.warden ? 0.20 : 0.36) }
            rate += max(-0.9 * h, min(0.9 * h, cadence - rate))
            if restless { rate = max(rate, 0.06) }
            phase += rate * h
            phase -= phase.rounded(.down)
        }
        at.y = pose.place.y - floor(pose.place) + floor(at)
    }

    func advance(_ pose: GiantPose, _ dt: Float, _ wind: V3) {
        if fresh {
            at = pose.place
            aim = pose.place
            yaw = turned(pose.heading)
            bearing = yaw
            phase = pose.phase - pose.phase.rounded(.down)
            beat = pose.progress
            speed = .zero; acc = .zero; drift = .zero
            turning = 0; wring = 0; veer = 0; rate = 0
            restless = false
        }
        let live = pose.act == .harden ? pow(1 - clip(pose.stone * 1.15), 1.5) : 1
        let whole = min(dt, 1) * live
        if whole > 1e-5 && !fresh {
            let k = 1 - exp(-whole * 5), m = kind.limits
            var v = (pose.place - aim) / whole
            v.y = 0
            let size = simd_length(v)
            if size > m.top { v = size > m.top * 6 ? .zero : v * (m.top / size) }
            drift += (v - drift) * k
            let w = turned(pose.heading - bearing) / whole
            veer += ((abs(w) > m.turn * 6 ? 0 : max(-m.turn, min(m.turn, w))) - veer) * k
        }
        aim = pose.place
        bearing = pose.heading
        let gap = simd_length(V2(pose.place.x - at.x, pose.place.z - at.z))
        if gap > 14 { leaving = true }
        if leaving {
            veil = dt <= 0 ? 0 : max(0, veil - dt / 0.7)
            if veil == 0 { leaving = false; fresh = true; last = nil; bodyReset(); advance(pose, 0, wind); return }
        } else { veil = min(1, veil + dt / 0.7) }
        if pose.act != last?.act {
            if carrying > 0.5, let old = last { cue(.release, old.id, joints[kind.warden ? Root.load : Limb.load].p, 0.6, speed) }
            carrying = 0
            if !fresh { beat = 0 }
            struck = false
        } else if pose.progress < beat - 0.2 { beat = 0 }
        let n = max(1, Int((whole / 0.045).rounded(.up))), h = whole / Float(n)
        for _ in 0..<n {
            if !fresh { beat = min(pose.progress, beat + (pose.act == .fall || pose.act == .harden ? 0.5 : 0.8) * h) }
            if fresh || h > 0 { follow(pose, h) }
            clock += h
            var seen = pose
            seen.place = at
            seen.heading = yaw
            seen.phase = phase
            seen.progress = beat
            push = acc
            if fresh || live > 0.004 { solve(seen, h, wind) }
            fresh = false
            last = seen
        }
        write(last!)
    }

    func bodyReset() {}

    func tread(_ e: inout Step, _ ph: Float, _ span: Float, _ goal: () -> V3, _ heading: Float, _ off: Bool, _ free: Bool, _ halt: Bool) -> (time: Float, landed: Bool) {
        if e.flying && (ph < e.mark - 0.3 || ph < span - 0.3) {
            e.flying = false
            e.lift = 0
            e.spot.y = floor(e.spot)
            e.mark = ph
            return (1, true)
        }
        e.mark = ph
        if !e.flying && !halt && free && ph >= span && 1 - ph > (1 - span) * 0.6 && (off || simd_length(speed) > 0.05 || abs(turning) > 0.04) {
            e.flying = true
            e.begun = ph
            e.from = e.spot
            e.fromYaw = e.yaw
        }
        guard e.flying else { return (0, false) }
        let t = clip((ph - e.begun) / max(0.02, 1 - e.begun)), k = t * t * (3 - 2 * t)
        var next = goal()
        next.y = floor(next)
        e.spot = mix(e.from, next, k)
        e.spot.y = max(floor(e.spot), e.spot.y)
        e.yaw = e.fromYaw + turned(heading - e.fromYaw) * k
        return (t, false)
    }

    func lead(_ ph: Float, _ span: Float) -> (V3, Float) {
        let time = min(2.5, ((1 - ph) + span * 0.5) / max(0.12, rate))
        var v = speed * time
        let size = simd_length(v), most = kind.stride * 0.55
        if size > most { v *= most / size }
        return (v, max(-0.35, min(0.35, turning * time)))
    }

    func solve(_ pose: GiantPose, _ dt: Float, _ wind: V3) {}

    func settle(_ goal: Stance, _ rate: Float, _ dt: Float) {
        if fresh { stance = goal; pace = .zero; return }
        let n = max(1, Int((dt * rate / 0.35).rounded(.up)))
        let h = dt / Float(n)
        for _ in 0..<min(12, n) {
            pace += (((goal.v - stance.v) * (rate * rate) - pace * (1.7 * rate)).clamped(lowerBound: -kick, upperBound: kick)) * h
            pace.clamp(lowerBound: -cap, upperBound: cap)
            stance.v += pace * h
        }
    }

    func write(_ pose: GiantPose) {
        for i in 0..<64 {
            let j = joints[i], c = j.r.columns
            let q = set.pivots[i]
            let t = j.p - pose.place - j.r * q
            palette[i * 3] = V4(c.0.x, c.1.x, c.2.x, t.x)
            palette[i * 3 + 1] = V4(c.0.y, c.1.y, c.2.y, t.y)
            palette[i * 3 + 2] = V4(c.0.z, c.1.z, c.2.z, t.z)
        }
    }

    func steer(_ old: V3, _ pole: V3, _ d: V3, _ rate: Float, _ dt: Float) -> V3 {
        let want = across(pole, d)
        if fresh { return want }
        let now = across(old, d)
        let angle = atan2(simd_dot(simd_cross(now, want), d), simd_dot(now, want))
        let sure = ramp(0.05, 0.35, simd_length(simd_cross(unit(pole), d)))
        let most = rate * sure * dt
        return spin(max(-most, min(most, angle * (1 - exp(-dt * 7)))), d) * now
    }

    func loosen() {}

    func carry(_ pole: V3, _ from: V3, _ to: V3) -> V3 {
        guard simd_length_squared(from) > 0.5 else { return pole }
        let axis = simd_cross(from, to), size = simd_length(axis)
        guard size > 1e-5 else { return pole }
        return spin(atan2(size, simd_dot(from, to)), axis / size) * pole
    }

    func bend(_ root: V3, _ goal: V3, _ a: Float, _ b: Float, _ pole: V3) -> (V3, V3) {
        var d = goal - root
        var l = simd_length(d)
        let most = (a + b) * 0.996, least = abs(a - b) + 0.05
        d = l > 1e-5 ? d / l : V3(0, -1, 0)
        l = min(most, max(least, l))
        let x = (a * a - b * b + l * l) / (2 * l)
        let y = max(0, a * a - x * x).squareRoot()
        return (root + d * x + across(pole, d) * y, root + d * l)
    }
}

private final class TrollRig: Rig {
    let rest: TrollRest
    var soft = [Lag](repeating: Lag(), count: 6)
    var flaps = [Lag](repeating: Lag(), count: 6)
    var headLag = Lag()
    var bodyLag = Lag()
    var hipDrop: Float = 0
    var aimed = Sweep()
    var gripTurn: simd_quatf?
    var elbows = [V3](repeating: V3(0, -1, 0), count: 2)
    var lines = [V3](repeating: .zero, count: 2)
    var arms = [Sweep](repeating: Sweep(), count: 2)
    var ease: Float = 0
    var propped = V3.zero
    let steady: Stance

    override func bodyReset() {
        for i in soft.indices { soft[i].live = false }
        for i in flaps.indices { flaps[i].live = false }
        headLag.live = false
        bodyLag.live = false
        grasp.live = false
        for i in arms.indices { arms[i].live = false }
        loosen()
    }

    override init(_ set: GiantStock.Set, _ kind: GiantKind, _ ground: @escaping (Float, Float) -> Float) {
        rest = set.rest!
        var s = Stance()
        s.lean = 0.17
        s.nod = -0.13
        s.crouch = 0.07
        s.off = V3(1.62, -1.50, 0.62)
        s.main = V3(-1.62, -1.50, 0.62)
        s.haft = V3(0, 0, 1)
        s.curlOff = 0.35
        s.curlMain = 0.95
        s.held = 1
        s.flare = 0.4
        switch kind {
        case .breaker: s.main = V3(-1.38, 1.26, 0.45); s.haft = V3(0.06, 0.16, 1)
        case .hauler: s.main = V3(-1.02, 0.42, 0.98); s.haft = V3(0.05, 0.50, -0.86)
        case .elder: s.main = V3(-1.55, -1.45, 0.50); s.haft = V3(-0.10, -0.50, -0.86); s.lean = 0.24
        default: s.main = V3(-1.05, 0.40, 0.90); s.haft = V3(-0.05, 0.62, -0.78)
        }
        steady = s
        super.init(set, kind, ground)
        steps = [Step(), Step(), Step(), Step()]
    }

    override func loosen() { aimed.live = false; gripTurn = nil }

    private func rested(_ pose: GiantPose) -> Stance {
        let own = hash(Int32(truncatingIfNeeded: pose.id), Int32(kind.rawValue), 71), side: Float = hash(Int32(truncatingIfNeeded: pose.id), 5, 72) > 0.5 ? 1 : -1
        let slow = sin(clock * (0.20 + 0.07 * own) + own * 40), weight = side * max(-1, min(1, 0.55 + 1.6 * slow))
        return steady.with {
            $0.shift = V3(0.20 * weight, 0, 0)
            $0.roll = -0.085 * weight
            $0.twist = 0.10 * side * (1 + own)
            switch kind {
            case .elder:
                $0.prop = 1
                $0.lean = 0.30; $0.crouch = 0.15; $0.nod = -0.20
                $0.both = own > 0.35 ? 1 : 0; $0.curlOff = 0.7
            case .breaker:
                $0.lean = 0.03; $0.crouch = 0.03; $0.nod = 0.04
                $0.off = V3(1.12, -1.00, 0.10); $0.curlOff = 1.1; $0.flare = 1.05
            case .hauler:
                $0.lean = 0.27; $0.crouch = 0.12; $0.nod = -0.22
                $0.off = V3(0.42, -0.72 + 0.05 * sin(clock * 2.3) * max(0, slow), 1.18); $0.curlOff = 0.6; $0.flare = 0.7
            default:
                $0.lean = 0.12; $0.crouch = 0.05; $0.nod = -0.02; $0.twist = -0.20 * side
                $0.main = V3(-1.45, -1.25, 0.45); $0.haft = V3(-0.12, -0.30, 1)
                $0.off = V3(1.30, -1.45, 0.05); $0.curlOff = 0.5
            }
        }
    }

    private func act(_ pose: GiantPose) -> (Stance, Float) {
        let s = steady
        let p = pose.progress
        switch pose.act {
        case .walk: return (s, 6)
        case .haul:
            let strain = 0.5 + 0.5 * sin(pose.phase * 4 * .pi)
            return (s.with { $0.lean = 0.92 + 0.08 * strain; $0.crouch = 0.62; $0.held = 0; $0.ground = 1; $0.nod = -0.35; $0.jaw = 0.10 + 0.22 * strain; $0.curlOff = 1.1; $0.curlMain = 1.1; $0.off = V3(0.95, -1.2, 1.7); $0.main = V3(-0.95, -1.2, 1.7); $0.shift = V3(0, 0, 0.15) }, 4)
        case .batter:
            if kind == .breaker {
                let ready = s.with { $0.main = V3(-0.80, -0.85, 0.15); $0.haft = V3(0.05, 0.02, 1); $0.both = 1; $0.lean = 0.32; $0.crouch = 0.24 }
                let back = ready.with { $0.main = V3(-0.95, -0.72, -0.55); $0.twist = -0.42; $0.lean = 0.18; $0.shift = V3(-0.05, 0, -0.42); $0.crouch = 0.34; $0.jaw = 0.15 }
                let hit = ready.with { $0.main = V3(-0.55, -0.62, 0.95); $0.twist = 0.34; $0.lean = 0.55; $0.shift = V3(0, 0, 0.62); $0.crouch = 0.30; $0.jaw = 0.55 }
                return Stance.play([(0, s, 6), (0.16, ready, 6), (0.42, back, 6), (0.555, hit, 24), (0.60, hit.with { $0.main = V3(-0.62, -0.68, 0.70); $0.lean = 0.48 }, 20), (0.78, ready, 5), (1, s, 5)], p)
            }
            let ready = s.with { $0.main = V3(-0.55, 0.05, 1.10); $0.haft = V3(-0.25, 0.80, 0.30); $0.both = 1; $0.lean = 0.22; $0.crouch = 0.16; $0.twist = -0.15 }
            let back = ready.with { $0.main = V3(-0.62, 1.42, 0.22); $0.haft = V3(-0.28, 0.35, -0.90); $0.twist = -0.58; $0.lean = -0.16; $0.shift = V3(-0.10, 0, -0.30); $0.crouch = 0.05; $0.jaw = 0.25 }
            let hit = ready.with { $0.main = V3(-0.22, 0.00, 1.42); $0.haft = V3(0.10, -0.10, 1.0); $0.twist = 0.36; $0.lean = 0.50; $0.shift = V3(0.05, 0, 0.45); $0.crouch = 0.30; $0.jaw = 0.65 }
            return Stance.play([(0, s, 6), (0.14, ready, 5), (0.43, back, 5), (0.56, hit, kind == .elder ? 16.5 : 18), (0.62, hit.with { $0.haft = V3(0.04, 0.12, 0.96); $0.lean = 0.44 }, 18), (0.84, ready, 5), (1, s, 5)], p)
        case .hurl:
            let stoop = s.with { $0.held = 0; $0.lean = 1.05; $0.crouch = 0.62; $0.off = V3(0.52, -1.75, 1.30); $0.main = V3(-0.52, -1.75, 1.30); $0.curlOff = 0.1; $0.curlMain = 0.1; $0.nod = -0.2; $0.load = 0 }
            let lift = stoop.with { $0.load = 1; $0.lean = 0.10; $0.crouch = 0.25; $0.off = V3(0.46, -0.45, 1.20); $0.main = V3(-0.46, -0.45, 1.20) }
            let cock = lift.with { $0.lean = -0.22; $0.twist = -0.95; $0.main = V3(-1.20, 1.05, -0.20); $0.off = V3(0.90, 0.35, 1.25); $0.shift = V3(-0.15, 0, -0.42); $0.crouch = 0.22; $0.jaw = 0.2; $0.load = 1 }
            let whip = cock.with { $0.lean = 0.42; $0.twist = 0.55; $0.main = V3(-0.75, 1.75, 1.05); $0.off = V3(1.35, -0.55, -0.10); $0.shift = V3(0.05, 0, 0.50); $0.jaw = 0.6 }
            let through = whip.with { $0.lean = 0.78; $0.twist = 0.80; $0.main = V3(0.15, -0.75, 1.55); $0.load = 0; $0.crouch = 0.32 }
            return Stance.play([(0, s, 6), (0.16, stoop, 5), (0.22, stoop.with { $0.load = 1 }, 6), (0.40, lift, 4.5), (0.60, cock, 5), (0.70, whip, 24.5), (0.78, through, 18), (1, s.with { $0.held = 0 }, 4)], p)
        case .tear:
            let grab = s.with { $0.held = 0; $0.reach = 1; $0.lean = 0.42; $0.crouch = 0.12; $0.off = V3(0.50, 0.30, 1.60); $0.main = V3(-0.50, 0.30, 1.60); $0.curlOff = 0.8; $0.curlMain = 0.8 }
            let tug = grab.with { $0.lean = 0.02 + 0.10 * sin(p * 44); $0.crouch = 0.45; $0.shift = V3(0.06 * sin(p * 31), 0, -0.42); $0.twist = 0.16 * sin(p * 38); $0.jaw = 0.45; $0.nod = 0.15 }
            let rip = grab.with { $0.reach = 0; $0.load = 1; $0.lean = -0.24; $0.crouch = 0.20; $0.shift = V3(0, 0, -0.65); $0.off = V3(0.46, 0.35, 1.05); $0.main = V3(-0.46, 0.35, 1.05); $0.jaw = 0.6 }
            let drop = rip.with { $0.lean = 0.55; $0.twist = -0.55; $0.off = V3(0.25, -1.1, 1.30); $0.main = V3(-0.70, -1.1, 1.10) }
            return Stance.play([(0, s, 6), (0.16, grab, 5), (0.24, tug, 6), (0.60, tug, 8), (0.66, rip, 22), (0.80, rip.with { $0.shift = V3(0, 0, -0.2) }, 5), (0.90, drop, 5), (0.91, drop.with { $0.load = 0 }, 6), (1, s.with { $0.held = 0 }, 5)], p)
        case .wounded:
            let jolt = s.with { $0.lean = -0.28; $0.twist = 0.55; $0.roll = 0.20; $0.crouch = 0.22; $0.shift = V3(-0.12, 0, -0.42); $0.off = V3(1.75, 0.55, 0.55); $0.jaw = 0.75; $0.nod = 0.45 }
            let clutch = s.with { $0.lean = 0.52; $0.twist = 0.18; $0.roll = 0.12; $0.crouch = 0.42; $0.off = V3(-0.10, -0.55, 1.12); $0.curlOff = 0.5; $0.jaw = 0.35; $0.nod = -0.2 }
            return Stance.play([(0, s, 8), (0.14, jolt, 22), (0.45, clutch, 6), (0.80, clutch, 4), (1, s, 4)], p)
        case .burn:
            let beat = s.with { $0.lean = 0.35; $0.twist = 0.7 * sin(p * 30); $0.off = V3(0.4, -0.2 + 0.7 * sin(p * 41), 1.1); $0.jaw = 0.7; $0.crouch = 0.25 }
            return (beat, 9)
        case .harden:
            let flinch = s.with { $0.held = 0; $0.lean = 0.10; $0.twist = 0.32; $0.crouch = 0.30; $0.off = V3(0.55, 1.15, 1.00); $0.main = V3(-0.95, 0.85, 1.05); $0.curlOff = 0.0; $0.curlMain = 0.1; $0.jaw = 0.5; $0.flare = 0.25 }
            let sink = flinch.with { $0.lean = 0.48; $0.twist = 0.46; $0.crouch = 0.78; $0.off = V3(0.30, 0.98, 1.12); $0.main = V3(-0.85, -0.55, 1.30); $0.nod = -0.35; $0.jaw = 0.6 }
            return Stance.play([(0, s, 8), (0.22, flinch, 9), (0.70, sink, 2.6), (1, sink, 1.5)], p)
        case .fall:
            let sag = s.with { $0.held = 0; $0.lean = 0.42; $0.roll = 0.16; $0.crouch = 0.85; $0.off = V3(1.3, -0.9, 0.9); $0.main = V3(-1.35, -1.1, 0.7); $0.jaw = 0.4; $0.nod = -0.3 }
            let prone = sag.with { $0.off = V3(1.45, 1.75, 0.70); $0.main = V3(-1.95, -1.75, 0.55); $0.curlOff = 0.1; $0.curlMain = 0.2; $0.jaw = 0.25; $0.nod = 0.25; $0.lean = 0.14; $0.roll = 0.08; $0.twist = 0.22 }
            return Stance.play([(0, s, 6), (0.26, sag, 4), (0.58, prone, 9), (1, prone, 3)], p)
        }
    }

    private func walk(_ pose: GiantPose, _ dt: Float) {
        let s = scale, duty: Float = 0.64
        let limp = clip((pose.wounds - 0.35) * 1.3)
        let four = stance.ground > 0.02
        restless = false
        for i in 0..<4 {
            let side: Float = i % 2 == 0 ? 1 : -1
            let hand = i >= 2
            if hand && !four { steps[i] = Step(); continue }
            let wide: Float = hand ? 0.95 : (0.70 - 0.12 * clip(pose.stoop)) * rest.plan.girth
            let lead: Float = hash(Int32(truncatingIfNeeded: pose.id), 9, 73) > 0.5 ? 1 : -1
            let ahead: Float = hand ? 1.75 : -0.02 + (side == lead ? 0.26 : -0.20) * ease
            func home(_ more: Float) -> V3 { pose.place + spin(pose.heading + more + .pi, V3(0, 1, 0)) * V3(wide * side, 0, ahead + stance.shift.z * 0.25) * s }
            let near = home(0)
            var ph = pose.phase + (hand ? (side > 0 ? 0.30 : 0.80) : (side > 0 ? 0 : 0.5))
            ph -= ph.rounded(.down)
            let span = i == 1 ? duty + limp * 0.08 : duty - (i == 0 ? limp * 0.08 : 0)
            if fresh || (hand && steps[i].spot == .zero) {
                var spot = near
                spot.y = floor(spot)
                steps[i] = Step(spot: spot, from: spot, yaw: pose.heading, fromYaw: pose.heading, mark: ph)
            }
            var st = steps[i]
            let gap = simd_length(V2(st.spot.x - near.x, st.spot.z - near.z))
            let turn = atan2(sin(pose.heading - st.yaw), cos(pose.heading - st.yaw))
            let off = gap > mix(0.34, 0.17, ease) * s || abs(turn) > 0.40
            let (ahead2, more) = self.lead(ph, span)
            let (t, landed) = tread(&st, ph, span, { home(more) + ahead2 }, pose.heading + more * 0.7, off, !steps[i ^ 1].flying, pose.act == .fall)
            if st.flying {
                let far = clip(simd_length(st.from - near) / s + 0.35 + simd_length(speed))
                let top = (hand ? 0.34 : 0.30 - limp * 0.12) * s * (0.5 + 0.5 * far)
                st.lift = top * sin(.pi * pow(t, 0.75)) * (1 - 0.25 * t)
                st.heel = hand ? 0 : mix(st.heel, 0.62 * pow(1 - t, 2) * clip(rate / 0.4) - 0.20 * ramp(0.45, 0.85, t) * ramp(1.0, 0.90, t), 1 - exp(-dt * 22))
            } else {
                let push = hand ? 0 : 0.62 * ramp(span - 0.20, span, ph) * clip(rate / 0.4) * clip(simd_length(speed) * 2)
                st.heel = mix(st.heel, push, 1 - exp(-dt * 16))
                if landed {
                    let power = clip(0.40 + simd_length(speed) * 0.28) * (hand ? 0.55 : 1)
                    cue(.footfall, pose.id, st.spot, power * kind.heft / 8)
                    if !hand { thud = max(thud, power) }
                }
            }
            if st.flying || (off && pose.act != .fall) { restless = true }
            steps[i] = st
        }
        shaken += (thud - shaken) * (1 - exp(-dt * 26))
        thud *= exp(-dt * 6)
    }

    override func solve(_ pose: GiantPose, _ dt: Float, _ wind: V3) {
        let s = scale, pivot = rest.pivot
        let face = spin(pose.heading + .pi, V3(0, 1, 0))
        let fwd = face * V3(0, 0, 1), left = face * V3(1, 0, 0)
        walk(pose, dt)
        var (goal, rapid) = act(pose)
        if kind.rawValue == 3 { goal.nod -= 0.08 }
        let hurt = clip(pose.wounds)
        let duck = clip(pose.stoop)
        if duck > 0 {
            let u = Giants.tune
            goal.lean = mix(goal.lean, max(goal.lean, u[0]), duck)
            goal.crouch = mix(goal.crouch, max(goal.crouch, u[1] + (kind == .elder ? 0.53 : kind == .breaker ? 0.24 : 0)), duck)
            goal.nod = mix(goal.nod, u[2], duck)
        }
        let close = max(duck, clip(pose.tuck))
        if close > 0, pose.act == .walk || pose.act == .wounded {
            let u = Giants.tune, wide = mix(u[3] * 0.62, u[3], duck)
            goal.off = mix(goal.off, V3(wide, u[4], u[5]), close)
            goal.main = mix(goal.main, V3(-wide, u[4], u[5]), close)
            goal.haft = mix(goal.haft, mix(V3(0.10, 0.62, 0.55), V3(0.12, 0.02, 1), duck), close)
            goal.flare = mix(goal.flare, mix(u[6] * 1.35, u[6], duck), close)
        }
        let idle = pose.act == .walk && simd_length(speed) < 0.12 && abs(turning) < 0.12
        ease = fresh ? (dt <= 0 && pose.act == .walk ? 1 : 0) : idle ? min(1, ease + dt / 1.8) : max(0, ease - dt / 0.7)
        if ease > 0 {
            goal = Stance.blend(goal, rested(pose), ease * ease * (3 - 2 * ease) * (1 - close))
            rapid = mix(rapid, 3, ease)
        }
        goal.lean += hurt * 0.14
        goal.crouch += hurt * 0.16
        goal.jaw += hurt * 0.10 + 0.03
        settle(goal, rapid, dt)
        if fresh { fell = Slide(x: pose.act == .fall ? ramp(0.2, 0.55, pose.progress) : 0) } else {
            let down = pose.act == .fall && pose.progress > 0.24
            fell.pull(down ? 1 : 0, down ? 2.2 : 0.3, down ? 3.4 : 0.5, dt)
        }
        let loose = (pose.act == .fall || pose.act == .harden) && pose.progress > 0.14
        droppedDown.pull(loose ? 1 : 0, loose ? 1.7 : 0.6, loose ? 5 : 2, dt)
        if let g = pose.target { grasp.pull(g, 6, 1, dt, cap: 5) } else if stance.reach < 0.02 { grasp.live = false }
        let lifting = (pose.act == .hurl && pose.progress > 0.20 && pose.progress < 0.70) || (pose.act == .tear && pose.progress > 0.63 && pose.progress < 0.905)
        if carrying > 0.5 && !lifting && pose.act == .tear { cue(.release, pose.id, joints[Limb.load].p, 0.6, speed) }
        carrying = lifting ? min(1, carrying + dt * 2.6) : 0
        let st = stance
        let moving = ramp(0, 0.34, rate)
        let wave = pose.phase * 2 * .pi
        let breathe = sin(clock * (1.25 + hurt * 1.3 + (pose.act == .haul ? 0.9 : 0)))

        var mean = V3.zero, share: Float = 0
        for i in 0..<2 {
            let w: Float = 1 - 0.80 * clip(steps[i].lift / (0.2 * s))
            mean += steps[i].spot * w
            share += w
        }
        mean /= max(0.01, share)
        let hit = clip(fell.x), down = hit
        let plan = V3(pose.place.x, 0, pose.place.z)
        let under = mix(plan, V3(mean.x, 0, mean.z), 0.42 * (1 - down))
        let low = min(floor(steps[0].spot), floor(steps[1].spot)) * 0.6 + (floor(steps[0].spot) + floor(steps[1].spot)) * 0.2
        let bob = -0.055 * cos(wave * 2 - 0.5) * moving - 0.05 * shaken
        var hips = under + (left * st.shift.x + fwd * (st.shift.z - 0.10 * (1 - st.lean))) * s
        hips.y = low + (pivot[0].y - st.crouch + bob) * s
        let lead = push * 0.022
        hips -= V3(lead.x, 0, lead.z)
        if hit > 0 {
            hips += fwd * (1.15 * hit * s) + left * (0.25 * hit * s)
            hips.y = mix(hips.y, floor(hips) + 0.60 * rest.plan.belly * s, hit) + 0.045 * s * sin(clip(fell.still / 0.45) * .pi)
        }
        let long = pivot[Limb.thigh].y - 0.34
        if hit < 0.3 {
            for i in 0..<2 {
                let hip = hips + face * (pivot[Limb.leg(Limb.thigh, i)] - pivot[0]) * s
                let ankle = steps[i].spot + V3(0, steps[i].lift + 0.34 * s + max(0, steps[i].heel) * 0.42 * s, 0)
                let flat = simd_length(V2(hip.x - ankle.x, hip.z - ankle.z))
                let room = pow(long * 0.992 * s, 2) - flat * flat
                let top = ankle.y + max(0.2, room).squareRoot() + (pivot[0].y - pivot[Limb.thigh].y) * s
                hips.y = min(hips.y, top)
            }
        }
        bodyLag.pull(hips, 16, 0.75, dt)
        hips = mix(bodyLag.x, hips, 0.35)

        let slope = clip((floor(pose.place + fwd * s) - floor(pose.place - fwd * s)) / (2 * s) * 0.5 + 0.5) - 0.5
        let sway = -0.055 * sin(wave + 0.35) * moving
        let yaw = 0.13 * sin(wave + 0.3) * moving
        let leaning = st.lean + slope * 0.7 + simd_dot(push, fwd) * 0.11 + 0.02 * moving
        let rolling = st.roll + sway + simd_dot(push, left) * 0.05 - turning * simd_length(speed) * 0.05
        let level = face * spin(1.42 * hit, V3(1, 0, 0)) * spin(0.10 * hit, V3(0, 0, 1))
        func body(_ a: Float, _ t: Float, _ r: Float) -> M3 { level * spin(t, V3(0, 1, 0)) * spin(a, V3(1, 0, 0)) * spin(r, V3(0, 0, 1)) }
        joints[Limb.pelvis] = Joint(p: hips, r: body(leaning * 0.42, st.twist * 0.30 + yaw, -rolling * 0.9) * s)
        func link(_ bone: Int, _ parent: Int, _ r: M3) { joints[bone] = Joint(p: joints[parent].at(pivot[bone] - pivot[parent]), r: r * s) }
        link(Limb.spine, Limb.pelvis, body(leaning * 0.72, st.twist * 0.55, -rolling * 0.2))
        link(Limb.chest, Limb.spine, body(leaning + 0.012 * breathe, st.twist * 0.95 - yaw * 1.1, rolling * 0.9))
        link(Limb.hump, Limb.chest, body(leaning * 1.04 - 0.02 * breathe, st.twist - yaw * 1.2, rolling))

        let chest = joints[Limb.chest]
        let trunk = chest.r * (1 / s)
        var look = V3(0, 0.02 + st.nod, 1)
        if let g = pose.gaze {
            let d = unit(face.transpose * (g - chest.at(V3(0, 1, 0.9))))
            let turn = max(-1.0, min(1.0, atan2(d.x, max(0.05, d.z)))), rise = max(-0.6, min(0.55, asin(d.y)))
            look = V3(sin(turn), sin(rise) + st.nod, cos(turn))
        }
        look.x += 0.05 * sin(clock * 0.43) + 0.03 * sin(clock * 1.1)
        if ease > 0 {
            let own = hash(Int32(truncatingIfNeeded: pose.id), Int32(kind.rawValue), 74) * 50
            look.x += ease * 0.62 * max(-1, min(1, 2.2 * sin(clock * 0.31 + own) + 0.6 * sin(clock * 0.83 + own * 3)))
        }
        headLag.pull(look, 4.2, 0.85, dt)
        let aim = unit(headLag.x)
        func toward(_ d: V3, _ r: Float) -> M3 {
            let z = unit(d), x = unit(simd_cross(V3(0, 1, 0), z)), y = simd_cross(z, x)
            return M3(columns: (x, y, z)) * spin(r, V3(0, 0, 1))
        }
        let ahead = toward(aim, rolling * 0.3)
        let free = 1 - hit
        let q0 = simd_quatf(level * spin(leaning * 0.9 * free, V3(1, 0, 0))), q1 = simd_quatf(face * ahead)
        let lying = simd_quatf(level * spin(-0.35, V3(1, 0, 0)) * spin(0.7, V3(0, 1, 0)))
        let head = simd_slerp(q1, lying, hit)
        link(Limb.neck, Limb.hump, M3(simd_slerp(q0, head, 0.5)))
        link(Limb.head, Limb.neck, M3(simd_slerp(simd_quatf(joints[Limb.neck].r * (1 / s)), head, 0.92)))
        let chew = clip(st.jaw + 0.02 * breathe) * 0.62
        link(Limb.jaw, Limb.head, joints[Limb.head].r * (1 / s) * spin(chew, V3(1, 0, 0)))

        for (i, bone) in [Limb.belly, Limb.pec, Limb.pec + 1, Limb.jowl, Limb.rump, Limb.rump + 1].enumerated() {
            let parent = [Limb.spine, Limb.chest, Limb.chest, Limb.jaw, Limb.pelvis, Limb.pelvis][i]
            let base = joints[parent].at(pivot[bone] - pivot[parent])
            soft[i].pull(base, [7.5, 10, 10, 9, 10, 10][i], [0.20, 0.24, 0.24, 0.18, 0.24, 0.24][i], dt)
            var off = soft[i].x - base
            let most = [Float(0.15), 0.08, 0.08, 0.10, 0.08, 0.08][i] * s
            let size = simd_length(off)
            if size > most { off *= most / size; soft[i].x = base + off }
            if hit > 0.6 && floor(base) + 0.3 * s > base.y { off *= 0.3 }
            joints[bone] = Joint(p: base + off + (i == 0 ? trunk * V3(0, 0, 0.018 * breathe * s) : .zero), r: joints[parent].r)
        }

        let rod: Float = 3.32 * s, post = pose.place + fwd * (1.42 * s) - left * (0.42 * s)
        var haftWay = st.haft
        if st.prop > 0.01 {
            let foot = V3(post.x, floor(post), post.z), lean = unit(V3(0.02, -1, 0) + fwd * 0.10)
            haftWay = mix(unit(st.haft), trunk.transpose * lean, clip(st.prop))
            propped = foot - lean * rod
        }
        let axis = trunk * unit(aimed.pull(unit(haftWay), kind == .breaker ? 4 : kind == .elder ? 4.6 : 5.2, 9, 1, unit(V3(-0.2, 1, 0.15)), dt))
        for side in 0..<2 {
            let x: Float = side == 0 ? 1 : -1
            let c = Limb.arm(Limb.clav, side), u = Limb.arm(Limb.upper, side), f = Limb.arm(Limb.fore, side), h = Limb.arm(Limb.hand, side), g = Limb.arm(Limb.fingers, side), t = Limb.arm(Limb.thumb, side)
            var want = side == 0 ? st.off : st.main
            let swingArm = moving * (1 - st.ground) * (side == 1 && st.held > 0.5 && kind != .elder ? 0.12 : 1) * (pose.act == .walk ? 1 : 0.15)
            let beat = sin(wave + (side == 0 ? .pi : 0) - 0.45)
            want += V3(0.05 * x * beat, 0.10 * abs(beat), 0.52 * beat) * swingArm
            var spot = chest.at(want)
            let anchor = joints[Limb.hump].at(pivot[u] - pivot[Limb.hump])
            let two = side == 0 ? clip(st.both) : 0, prop = clip(st.prop)
            if side == 1, prop > 0 { spot = mix(spot, propped, prop) }
            if two > 0 { spot = mix(spot, mix(chest.at(st.main), propped, prop) + axis * (mix(kind == .breaker ? 0.95 : -0.42, 0.40, prop) * s), two) }
            let hold = max(two, side == 1 ? clip(st.held) : 0)
            var press: Float = 0
            if st.ground > 0.02, steps[2 + side].spot != .zero {
                let plant = steps[2 + side]
                spot = mix(spot, plant.spot + V3(0, plant.lift + 0.20 * s, 0), clip(st.ground))
                press = clip(st.ground) * clip(1 - plant.lift / (0.16 * s))
            }
            if st.reach > 0.02, grasp.live { spot = mix(spot, grasp.x + left * (0.42 * x * s), clip(st.reach)) }
            if hit > 0 { spot.y = max(spot.y, mix(spot.y, floor(spot) + 0.20 * s, hit)); spot.y = mix(spot.y, min(spot.y, floor(spot) + 0.45 * s), hit) }
            let pullUp = ramp(0.2, 1.6, (spot.y - anchor.y) / s + 0.3)
            let clavTurn = trunk * spin(x * 0.32 * pullUp, V3(0, 0, 1)) * spin(-x * Giants.tune[7] * clip(pose.stoop), V3(0, 1, 0)) * spin(-x * 0.20 * clip((simd_dot(spot - anchor, trunk.columns.2) / s - 0.5) * 0.8), V3(0, 1, 0))
            joints[c] = Joint(p: joints[Limb.hump].at(pivot[c] - pivot[Limb.hump]), r: clavTurn * s)
            let root = joints[c].at(pivot[u] - pivot[c])
            let palmRest = unit(pivot[g] - pivot[h]), restOut = V3(x, 0, 0)
            let fist = (palmRest * 0.48 - restOut * 0.14) * s
            let standing = trunk * V3(x * (0.55 + st.flare), -0.65, -0.75)
            let pole = mix(standing, left * x + V3(0, 0.12, 0) - fwd * 0.3, hit)
            let a = simd_distance(pivot[u], pivot[f]) * s, b = simd_distance(pivot[f], pivot[h]) * s
            func swept(_ goal: V3) -> (V3, Sweep) {
                var next = arms[side]
                let way = next.pull(trunk.transpose * (goal - root), kind == .elder ? 3.3 : kind == .breaker ? 3.8 : kind == .hauler ? 3.95 : 4.3, 4.6 * s, 0.42 * (a + b), unit(V3(0.35 * x, 0.1, 1)), dt)
                return (root + trunk * way, next)
            }
            let first = unit(swept(spot - M3(wristTurn[side]) * fist).0 - root)
            elbows[side] = steer(carry(elbows[side], lines[side], first), pole, first, 4, dt)
            lines[side] = first
            let ru = pivot[f] - pivot[u], rf = pivot[h] - pivot[f]
            let hinge = unit(simd_cross(ru, rf))
            var point = across(unit(spot - root), axis) * simd_length(simd_cross(unit(spot - root), axis))
            point += across(trunk * V3(-0.2 * x, -1, 0.35), axis) * max(0, 0.55 - simd_length(point))
            let gripped = simd_quatf(basis(axis, point) * basis(V3(0, 0, 1), palmRest).transpose)
            let flatHand = simd_quatf(basis(unit(trunk * V3(0.15 * x, 0, 0.2) + left * x), V3(0, -1, 0) + fwd * 0.45) * basis(restOut, palmRest).transpose)
            var handR = M3(wristTurn[side])
            var elbow = root, end = spot
            var upperR = M3(), foreR = M3()
            let last = fresh ? 9 : 2
            for pass in 0...last {
                let (goalHand, next) = swept(spot - handR * fist)
                if pass == last { arms[side] = next }
                if fresh { lines[side] = unit(goalHand - root); elbows[side] = across(pole, lines[side]) }
                (elbow, end) = bend(root, goalHand, a, b, elbows[side])
                let plane = unit(simd_cross(across(elbows[side], unit(end - root)), end - root))
                upperR = swing(elbow - root, plane, from: ru, hinge)
                foreR = swing(end - elbow, plane, from: rf, hinge)
                guard pass < last else { break }
                var goal = simd_quatf(foreR * spin(-0.22 * x, V3(0, 0, 1)))
                goal = simd_slerp(goal, gripped, hold)
                goal = simd_slerp(goal, flatHand, press * (1 - hold))
                if pass == last - 1 && !fresh {
                    var step = wristTurn[side].inverse * goal
                    if step.real < 0 { step = simd_quatf(vector: -step.vector) }
                    let angle = 2 * acos(min(1, step.real)), most = (kind == .elder ? 4.7 : kind == .hauler ? 5.5 : 9) * dt
                    goal = angle > most ? simd_slerp(wristTurn[side], goal, most / angle) : goal
                }
                handR = M3(goal)
                if pass == last - 1 { wristTurn[side] = simd_normalize(goal) }
            }
            joints[u] = Joint(p: root, r: upperR * s)
            joints[f] = Joint(p: elbow, r: foreR * s)
            joints[h] = Joint(p: end, r: handR * s)
            let curl = side == 0 ? mix(st.curlOff, 1.15, st.both) : mix(st.curlMain, 1.15, st.held)
            joints[g] = Joint(p: joints[h].at(pivot[g] - pivot[h]), r: handR * spin(-x * curl, V3(0, 0, 1)) * s)
            joints[t] = Joint(p: joints[h].at(pivot[t] - pivot[h]), r: handR * spin(-x * curl * 0.7, V3(0, 0, 1)) * s)
        }

        for side in 0..<2 {
            let x: Float = side == 0 ? 1 : -1
            let th = Limb.leg(Limb.thigh, side), sh = Limb.leg(Limb.shin, side), fo = Limb.leg(Limb.foot, side), to = Limb.leg(Limb.toe, side)
            let e = steps[side]
            let turn = spin(e.yaw + .pi + 0.16 * x, V3(0, 1, 0))
            let dir = turn * V3(0, 0, 1)
            let grade = e.lift > 0.02 ? 0 : atan2(floor(e.spot + dir * 0.45 * s) - floor(e.spot - dir * 0.3 * s), 0.75 * s)
            let flat = turn * spin(-grade, V3(1, 0, 0))
            let footR = flat * spin(max(-0.25, e.heel), V3(1, 0, 0))
            let sole = e.spot + V3(0, e.lift, 0)
            let ballRest = pivot[to] - V3(pivot[fo].x, 0, pivot[fo].z)
            let ball = sole + flat * ballRest * s
            var ankle = ball + footR * (pivot[fo] - pivot[to]) * s
            let root = joints[Limb.pelvis].at(pivot[th] - pivot[Limb.pelvis])
            var knee = turn * V3((0.16 - 0.16 * duck) * x, 0.05, 1)
            var foot = footR
            if hit > 0 {
                let trail = hips - fwd * ((1.55 + 0.25 * Float(side)) * s) + left * (0.55 * x * s)
                ankle = mix(ankle, V3(trail.x, floor(trail) + 0.26 * s, trail.z), hit)
                knee = mix(knee, V3(0.25 * x, -1, 0), hit)
                foot = M3(simd_slerp(simd_quatf(footR), simd_quatf(face * spin(2.45, V3(1, 0, 0)) * spin(0.5 * x, V3(0, 0, 1))), hit))
            }
            let a = simd_distance(pivot[th], pivot[sh]) * s, b = simd_distance(pivot[sh], pivot[fo]) * s
            let (bent, end) = bend(root, ankle, a, b, knee)
            let ru = pivot[sh] - pivot[th], rf = pivot[fo] - pivot[sh]
            let hinge = unit(simd_cross(across(knee, unit(end - root)), end - root)), hingeRest = unit(simd_cross(V3(0, 0, 1), ru + rf))
            joints[th] = Joint(p: root, r: swing(bent - root, hinge, from: ru, hingeRest) * s)
            joints[sh] = Joint(p: bent, r: swing(end - bent, hinge, from: rf, hingeRest) * s)
            joints[fo] = Joint(p: end, r: foot * s)
            joints[to] = Joint(p: joints[fo].at(pivot[to] - pivot[fo]), r: mix3(foot, flat, clip(1 - hit) * (e.heel > 0 ? 1 : 0)) * s)
        }

        for i in 0..<6 {
            let bone = Limb.flap + i
            let a = Float(i) / 6 * 2 * .pi + .pi / 6
            let base = joints[Limb.pelvis].at(pivot[bone] - pivot[0])
            let out = joints[Limb.pelvis].r * (1 / s) * V3(sin(a), 0, cos(a))
            var tip = base + V3(0, -0.8 * s, 0) + out * 0.06 * s + wind * 0.018, most: Float = -1e6
            for side in 0..<2 {
                let knee = joints[Limb.leg(Limb.shin, side)].p, d = knee - base
                let across2 = simd_length(d - out * simd_dot(d, out) - V3(0, d.y, 0))
                let need = (simd_dot(d, out) + (0.26 + 0.06 * (1 - duck) - 0.20 * duck * abs(sin(a)) + 0.40 * max(0, cos(a))) * s) * clip(1.7 - across2 / s) * min(2.2, 0.8 * s / max(0.3 * s, -d.y))
                let have = simd_dot(tip - base, out)
                most = max(most, need)
                if need > have { tip += out * (need - have) }
            }
            if hit > 0 { tip = mix(tip, base - fwd * 0.7 * s + V3(0, -0.15 * s, 0), hit); tip.y = max(tip.y, floor(tip) + 0.05) }
            flaps[i].pull(tip, 5.2, 0.42, dt)
            let short = most - simd_dot(flaps[i].x - base, out)
            if hit <= 0, short > 0 {
                flaps[i].x += out * short
                flaps[i].v += out * max(0, simd_dot(speed - flaps[i].v, out))
            }
            let hang = unit(flaps[i].x - base)
            joints[bone] = Joint(p: base, r: swing(hang, out, from: V3(0, -1, 0), V3(sin(a), 0, cos(a))) * s)
        }

        let slung = joints[Limb.hump].at(V3(0.15, -0.25, -1.0))
        let across3 = trunk * unit(V3(-0.62, 0.78, -0.12))
        let stow = 1 - clip(st.held)
        let hand = joints[Limb.arm(Limb.hand, 1)], palm = unit(pivot[Limb.arm(Limb.fingers, 1)] - pivot[Limb.arm(Limb.hand, 1)])
        let grip = hand.at(palm * 0.48 + V3(0.14, 0, 0))
        let haft = unit(mix(axis, across3, stow) + trunk * V3(-0.8, 0.5, 0) * (stow * (1 - stow) * 2))
        let arc = trunk * V3(-1.1, 0.9, -0.3) * (s * (kind == .elder || kind == .hauler ? 1.9 : 3) * stow * (1 - stow))
        let wanted = simd_quatf(trunk.transpose * basis(haft, trunk * V3(0, 0.3, 1)) * basis(V3(0, 1, 0), V3(0, 0, 1)).transpose)
        if let was = gripTurn, !fresh {
            var step = was.inverse * wanted
            if step.real < 0 { step = simd_quatf(vector: -step.vector) }
            let angle = 2 * acos(min(1, step.real)), most = (kind == .elder ? 4.3 : kind == .hauler ? 5.0 : 6.5) * dt
            gripTurn = simd_normalize(angle > most ? simd_slerp(was, wanted, most / angle) : wanted)
        } else { gripTurn = wanted }
        joints[Limb.weapon] = Joint(p: mix(grip, slung - across3 * (1.2 * s), stow) + arc, r: trunk * M3(gripTurn!) * s)
        if droppedDown.x > 0.001 {
            let k = clip(droppedDown.x), far = joints[Limb.weapon]
            let lie = V3(pose.place.x, 0, pose.place.z) - left * (2.0 * s) - fwd * (0.6 * s)
            joints[Limb.weapon] = Joint(p: mix(far.p, V3(lie.x, floor(lie) + 0.2 * s, lie.z), k), r: M3(simd_slerp(simd_quatf(far.r * (1 / s)), simd_quatf(basis(fwd * 0.9 - left * 0.3, V3(0, 1, 0)) * basis(V3(0, 1, 0), V3(0, 0, 1)).transpose), k)) * s)
        }
        let other = joints[Limb.arm(Limb.hand, 0)].at(unit(pivot[Limb.arm(Limb.fingers, 0)] - pivot[Limb.arm(Limb.hand, 0)]) * 0.48 - V3(0.14, 0, 0))
        let single = pose.act == .hurl ? ramp(0.42, 0.56, pose.progress) : 0
        let carry = mix((grip + other) * 0.5 + trunk * V3(0, 0.05 * s, 0.10 * s), grip + trunk * V3(0, 0.40 * s, 0), single)
        joints[Limb.load] = Joint(p: carry, r: trunk * max(0.0001, s * ramp(0, 1, carrying)))

        switch pose.act {
        case .batter where crossed(0.558, pose):
            let end = joints[Limb.weapon].at(V3(0, kind == .breaker ? 2.7 : 2.4, 0))
            cue(.blow, pose.id, end, kind.heft / 8, fwd * 9)
            thud = 1
        case .hurl where crossed(0.70, pose):
            var throwing = fwd * 17 + V3(0, 9, 0)
            if let t = pose.target {
                let d = t - carry, flat = simd_length(V2(d.x, d.z)), time = max(0.8, flat / 19)
                throwing = V3(d.x / time, d.y / time + 4.905 * time, d.z / time)
            }
            cue(.release, pose.id, carry, 1, throwing)
        case .tear where crossed(0.63, pose): cue(.rip, pose.id, carry, 1, -fwd * 2)
        case .fall where fell.still > 0 && !struck:
            struck = true
            cue(.crash, pose.id, chest.p, kind.heft / 6, fwd * 2)
            thud = 1.4
        case .haul where crossed(0.5, pose): cue(.drag, pose.id, pose.place, 0.6)
        case .harden where crossed(0.6, pose): cue(.crack, pose.id, chest.p, 0.5)
        default: break
        }
    }

    private func mix3(_ a: M3, _ b: M3, _ t: Float) -> M3 { t <= 0 ? a : t >= 1 ? b : M3(simd_slerp(simd_quatf(a), simd_quatf(b), t)) }

    var hitches: [V3] { return self.set.hitches.map { joints[Limb.chest].at($0 - rest.pivot[Limb.chest]) } }
}

private final class WardenRig: Rig {
    let plan: WardenPlan
    var tilt = [Lag](repeating: Lag(), count: 4)
    var tips = [Lag](repeating: Lag(), count: 12)
    var elbows = [V3](repeating: V3(0, -1, 0), count: 2)
    var lines = [V3](repeating: .zero, count: 2)
    var arms = [Sweep](repeating: Sweep(), count: 2)
    var whips = [V3](repeating: .zero, count: 24)
    var knees = [V3](repeating: .zero, count: 5)
    var shins = [V3](repeating: .zero, count: 5)
    var bodyLag = Lag()
    let steady: Stance

    override func bodyReset() {
        for i in tilt.indices { tilt[i].live = false }
        for i in tips.indices { tips[i].live = false }
        bodyLag.live = false
        grasp.live = false
        for i in arms.indices { arms[i].live = false }
        loosen()
    }

    override init(_ set: GiantStock.Set, _ kind: GiantKind, _ ground: @escaping (Float, Float) -> Float) {
        plan = WardenPlan.of(kind)
        let p = set.pivots
        var s = Stance()
        s.off = p[Root.arm + 2] - p[Root.crown]
        s.main = p[Root.arm + 6] - p[Root.crown]
        s.lean = 0.03
        steady = s
        super.init(set, kind, ground)
        steps = [Step](repeating: Step(), count: plan.legs)
    }

    private func act(_ pose: GiantPose) -> (Stance, Float) {
        let s = steady, p = pose.progress, r = plan.reach
        switch pose.act {
        case .walk: return (s, 2.6)
        case .haul:
            return (s.with { $0.lean = 0.24; $0.off = V3(1.2, -0.9, -1.2) * r; $0.main = V3(-1.2, -0.9, -1.2) * r; $0.curlOff = 0.7; $0.curlMain = 0.7 }, 2.4)
        case .batter:
            let back = s.with { $0.main = V3(-1.9, 1.75, -0.65) * r; $0.lean = -0.16; $0.twist = -0.55; $0.off = V3(2.1, -0.2, 1.3) * r; $0.shift = V3(0, 0, -0.35); $0.curlMain = 0.8 }
            let hit = s.with { $0.main = V3(-0.35, -0.85, 3.05) * r; $0.lean = 0.24; $0.twist = 0.42; $0.off = V3(2.3, 0.1, 0.2) * r; $0.shift = V3(0, 0, 0.50); $0.curlMain = 0.9 }
            return Stance.play([(0, s, 3), (0.44, back, 3), (0.60, hit, plan.leaf == 2 ? 12 : 14.2), (0.68, hit.with { $0.main = V3(-0.45, -0.70, 2.75) * r }, 12), (1, s, 2.4)], p)
        case .hurl:
            let stoop = s.with { $0.main = V3(-0.75, -2.65, 2.0) * r; $0.lean = 0.26; $0.crouch = 0.35; $0.twist = 0.1 }
            let back = s.with { $0.main = V3(-1.9, 1.9, -0.85) * r; $0.lean = -0.16; $0.twist = -0.65; $0.load = 1; $0.curlMain = 0.9; $0.shift = V3(0, 0, -0.35) }
            let whip = back.with { $0.main = V3(-0.9, 1.75, 2.35) * r; $0.lean = 0.20; $0.twist = 0.45; $0.shift = V3(0, 0, 0.45) }
            return Stance.play([(0, s, 3), (0.20, stoop, 3), (0.26, stoop.with { $0.load = 1; $0.curlMain = 0.9 }, 4), (0.58, back, 3), (0.71, whip, 16), (0.80, whip.with { $0.load = 0; $0.main = V3(-0.2, -0.6, 2.9) * r; $0.curlMain = 0 }, 12), (1, s, 2.4)], p)
        case .tear:
            let grab = s.with { $0.reach = 1; $0.lean = 0.14; $0.curlOff = 0.8; $0.curlMain = 0.8; $0.off = V3(0.6, 0.2, 2.9) * r; $0.main = V3(-0.6, 0.2, 2.9) * r }
            let tug = grab.with { $0.lean = -0.10 + 0.05 * sin(p * 30); $0.twist = 0.10 * sin(p * 24); $0.shift = V3(0, 0, -0.45) }
            let rip = grab.with { $0.reach = 0; $0.load = 1; $0.lean = -0.18; $0.main = V3(-0.9, 0.5, 1.9) * r; $0.off = V3(0.9, 0.6, 1.9) * r; $0.shift = V3(0, 0, -0.55) }
            return Stance.play([(0, s, 3), (0.18, grab, 3), (0.28, tug, 4), (0.60, tug, 5), (0.68, rip, 11.5), (0.88, rip, 3), (0.90, rip.with { $0.load = 0 }, 6), (1, s, 2.4)], p)
        case .wounded:
            let jolt = s.with { $0.lean = -0.20; $0.twist = 0.35; $0.roll = 0.12; $0.off = V3(2.6, 1.3, 0.2) * r; $0.main = V3(-1.3, -0.5, 1.7) * r }
            return Stance.play([(0, s, 4), (0.18, jolt, 12), (0.55, s.with { $0.lean = 0.14; $0.crouch = 0.25; $0.off = V3(0.7, -1.0, 1.6) * r }, 3), (1, s, 2)], p)
        case .burn, .harden:
            let t = clock
            return (s.with {
                $0.lean = 0.10 + 0.12 * sin(t * 0.9); $0.roll = 0.13 * sin(t * 1.23 + 1); $0.twist = 0.40 * sin(t * 0.71)
                $0.off = (V3(1.5, 0.4, 1.5) + V3(0.9 * sin(t * 1.7), 1.3 * sin(t * 1.31 + 1), 0.8 * sin(t * 2.1))) * r
                $0.main = (V3(-1.5, 0.6, 1.4) + V3(0.9 * sin(t * 1.5 + 2), 1.4 * sin(t * 1.17), 0.9 * sin(t * 1.9 + 1))) * r
                $0.crouch = 0.20 + 0.15 * sin(t * 0.8); $0.shake = 1
            }, 4)
        case .fall:
            return (s.with { $0.off = V3(2.5, 1.2, 0.8) * r; $0.main = V3(-2.4, 1.3, 0.6) * r; $0.lean = 0.05 }, 3)
        }
    }

    override func solve(_ pose: GiantPose, _ dt: Float, _ wind: V3) {
        let pivot = set.pivots
        let face = spin(pose.heading + .pi, V3(0, 1, 0))
        let fwd = face * V3(0, 0, 1), left = face * V3(1, 0, 0)
        let hurt = clip(pose.wounds)
        var (goal, rapid) = act(pose)
        goal.lean += hurt * 0.07
        goal.crouch += hurt * 0.14
        settle(goal, rapid, dt)
        if fresh { fell = Slide(x: pose.act == .fall ? clip((pose.progress - 0.08) / 0.4) : 0) } else {
            let down = pose.act == .fall && pose.progress > 0.10
            fell.pull(down ? 1 : 0, down ? 1.05 : 0.12, down ? 0.62 : 0.15, dt)
        }
        if let g = pose.target { grasp.pull(g, 4, 1, dt, cap: 5) } else if stance.reach < 0.02 { grasp.live = false }
        let lifting = (pose.act == .hurl && pose.progress > 0.21 && pose.progress < 0.71) || (pose.act == .tear && pose.progress > 0.64 && pose.progress < 0.89)
        if carrying > 0.5 && !lifting && pose.act == .tear { cue(.release, pose.id, joints[Root.load].p, 0.8, speed) }
        carrying = lifting ? min(1, carrying + dt * 2.6) : 0
        let st = stance
        let moving = ramp(0, 0.24, rate)
        let duty: Float = 0.80, n = plan.legs
        let order = n == 5 ? [0, 2, 4, 1, 3] : [0, 2, 1, 3]
        var mean = V3.zero, share: Float = 0, heights: Float = 0
        restless = false
        for i in 0..<n {
            var toe = pivot[Root.leg + i * 3 + 2]
            toe.y = 0
            func home(_ more: Float) -> V3 { pose.place + spin(pose.heading + more + .pi, V3(0, 1, 0)) * toe }
            let near = home(0)
            var ph = pose.phase + Float(order[i]) / Float(n)
            ph -= ph.rounded(.down)
            if fresh {
                var spot = near
                spot.y = floor(spot)
                steps[i] = Step(spot: spot, from: spot, yaw: pose.heading, fromYaw: pose.heading, mark: ph)
            }
            var e = steps[i]
            let off = simd_length(V2(e.spot.x - near.x, e.spot.z - near.z)) > 0.55
            let (ahead, more) = lead(ph, duty)
            let (t, landed) = tread(&e, ph, duty, { home(more) + ahead }, pose.heading + more, off, true, pose.act == .fall)
            if e.flying { e.lift = 0.44 * sin(.pi * pow(t, 0.8)) }
            if landed {
                let power = clip(0.4 + simd_length(speed) * 0.35)
                cue(.footfall, pose.id, e.spot, power * kind.heft / 12)
                thud = max(thud, power)
            }
            if e.flying || (off && pose.act != .fall) { restless = true }
            steps[i] = e
            let w = 1 - 0.85 * clip(e.lift / 0.3)
            mean += (e.spot - face * toe) * w
            heights += floor(e.spot) * w
            share += w
        }
        mean /= max(0.1, share)
        heights /= max(0.1, share)
        shaken += (thud - shaken) * (1 - exp(-dt * 18))
        thud *= exp(-dt * 3.5)
        let wave = pose.phase * 2 * .pi
        let toppled = 1.50 * clip(fell.x) - 0.045 * exp(-fell.still * 3) * sin(min(1, fell.still * 1.6) * 2 * .pi) * clip(fell.still * 8)
        var hub = mix(V3(pose.place.x, 0, pose.place.z), V3(mean.x, 0, mean.z), 0.5) + (left * st.shift.x + fwd * st.shift.z)
        hub.y = heights + plan.low - st.crouch - 0.06 - 0.05 * shaken + 0.03 * sin(wave * Float(n)) * moving
        bodyLag.pull(hub, 6.5, 0.8, dt)
        hub = bodyLag.x
        var hinge = matrix_identity_float3x3
        if toppled > 0.0001 {
            let edge = pose.place + fwd * (plan.girth + 0.55)
            let around = V3(edge.x, floor(edge) + 0.35, edge.z)
            hinge = spin(toppled, left)
            hub = around + hinge * (hub - around)
            let end = hub + hinge * V3(0, plan.top, 0)
            let need = floor(end) + plan.waist * 0.8 - end.y
            if need > 0 { hub.y += need * 0.5 }
            hub.y = max(hub.y, floor(hub) + plan.girth * 0.75)
        }

        let lagged = push * -0.055 + V3(wind.x, 0, wind.z) * 0.0022
        let nod = fwd * st.lean + left * (-st.roll)
        let sway = left * (0.030 * sin(wave + 0.6)) * moving + fwd * (0.018 * sin(wave * 2)) * moving
        let quake = V3(sin(clock * 31), 0, cos(clock * 27)) * (0.010 * shaken)
        let lift = (heights - floor(pose.place - fwd * 1.5)) * 0.03
        tilt[0].pull(nod * 0.55 + lagged * 0.5 + sway - fwd * lift, 5, 0.6, dt)
        tilt[1].pull(nod * 0.95 + lagged * 0.9 + sway * 0.5 + quake, 3.6, 0.42, dt)
        tilt[2].pull(nod * 1.25 + lagged * 1.5 - sway * 0.8 + quake, 2.7, 0.30, dt)
        tilt[3].pull(nod * 1.35 + lagged * 2.4 - sway * 1.4 + quake * 2, 2.2, 0.22, dt)
        func lean(_ t: V3) -> M3 {
            let size = simd_length(t)
            return size < 1e-5 ? matrix_identity_float3x3 : spin(min(0.7, size), unit(simd_cross(V3(0, 1, 0), t)))
        }
        var turn = st.twist
        if let g = pose.gaze, pose.act == .walk || pose.act == .haul {
            let d = face.transpose * (g - hub)
            turn += max(-0.6, min(0.6, atan2(d.x, max(0.3, d.z)))) * 0.7
        }
        let slow = 1 - exp(-dt * 1.8)
        gaze.x += (turn - gaze.x) * (fresh ? 1 : max(slow, abs(st.twist) > 0.05 ? 1 - exp(-dt * 9) : 0))
        let twist = gaze.x
        joints[Root.bole] = Joint(p: hub, r: hinge * lean(tilt[0].x) * face * spin(twist * 0.15, V3(0, 1, 0)))
        func link(_ bone: Int, _ parent: Int, _ r: M3) { joints[bone] = Joint(p: joints[parent].at(pivot[bone] - pivot[parent]), r: r) }
        link(Root.waist, Root.bole, hinge * lean(tilt[1].x) * face * spin(twist * 0.55, V3(0, 1, 0)))
        link(Root.crown, Root.waist, hinge * lean(tilt[2].x) * face * spin(twist, V3(0, 1, 0)))
        link(Root.leader, Root.crown, hinge * lean(tilt[3].x) * face * spin(twist, V3(0, 1, 0)))

        for i in 0..<n {
            let bone = Root.leg + i * 3, e = steps[i]
            let hip = joints[Root.bole].at(pivot[bone] - pivot[Root.bole])
            let outRest = unit(V3(pivot[bone + 2].x, 0, pivot[bone + 2].z))
            let yaw = spin(e.yaw + .pi, V3(0, 1, 0))
            let out = yaw * outRest
            let grade = atan2(floor(e.spot + out * 0.7) - floor(e.spot - out * 0.3), 1.0)
            let droop = 0.35 * clip(e.lift / 0.4)
            let sideAxis = unit(simd_cross(V3(0, 1, 0), out))
            var foot = spin(droop - grade * (1 - clip(e.lift * 4)), sideAxis) * yaw
            var ankle = e.spot + V3(0, e.lift + pivot[bone + 2].y, 0)
            if toppled > 0 {
                let loose = clip(toppled * 1.4 - (simd_dot(outRest, V3(0, 0, 1)) + 1) * 0.35)
                ankle = mix(ankle, joints[Root.bole].at(pivot[bone + 2] - pivot[Root.bole]) + V3(0, -0.25 * loose, 0), loose)
                ankle.y = max(ankle.y, floor(ankle) + 0.30)
                foot = M3(simd_slerp(simd_quatf(foot), simd_quatf(joints[Root.bole].r), loose))
            }
            let pole = joints[Root.bole].r * (outRest * 0.55 + V3(0, 1, 0))
            let line = unit(ankle - hip)
            knees[i] = fresh ? across(pole, line) : steer(carry(knees[i], shins[i], line), pole, line, 3, dt)
            shins[i] = line
            let (knee, end) = bend(hip, ankle, simd_distance(pivot[bone], pivot[bone + 1]), simd_distance(pivot[bone + 1], pivot[bone + 2]), knees[i])
            let whole = pivot[bone + 2] - pivot[bone], restPole = outRest * 0.55 + V3(0, 1, 0)
            let hinge = unit(simd_cross(across(knees[i], unit(end - hip)), end - hip)), hingeRest = unit(simd_cross(across(restPole, unit(whole)), whole))
            joints[bone] = Joint(p: hip, r: swing(knee - hip, hinge, from: pivot[bone + 1] - pivot[bone], hingeRest))
            joints[bone + 1] = Joint(p: knee, r: swing(end - knee, hinge, from: pivot[bone + 2] - pivot[bone + 1], hingeRest))
            joints[bone + 2] = Joint(p: end, r: foot)
        }

        let crown = joints[Root.crown]
        for side in 0..<2 {
            let x: Float = side == 0 ? 1 : -1
            let bone = Root.arm + side * 4
            let shoulder = crown.at(pivot[bone] - pivot[Root.crown])
            let beat = sin(wave + (side == 0 ? 0.4 : .pi + 0.4)) * moving
            var spot = crown.at((side == 0 ? st.off : st.main) + V3(0.05 * x, 0.14 * beat, 0.30 * beat))
            if st.reach > 0.02, grasp.live { spot = mix(spot, grasp.x + left * (0.5 * x) + V3(0, 0.4, 0) - fwd * 0.5, clip(st.reach)) }
            tips[side].pull(spot, 7 + rapid * 0.8, 0.6, dt, cap: 11)
            spot = tips[side].x
            if toppled > 0 { spot.y = max(spot.y, floor(spot) + 0.35) }
            let pole = crown.r * V3(0.55 * x, 1, -0.25)
            let a = pivot[bone + 1] - pivot[bone], b = pivot[bone + 2] - pivot[bone + 1]
            spot = shoulder + crown.r * arms[side].pull(crown.r.transpose * (spot - shoulder), 2.1, 5, 0.40 * (simd_length(a) + simd_length(b)), unit(V3(0.5 * x, 0.2, 1)), dt)
            let line = unit(spot - shoulder)
            elbows[side] = steer(carry(elbows[side], lines[side], line), pole, line, 2, dt)
            lines[side] = line
            let (elbow, end) = bend(shoulder, spot, simd_length(a), simd_length(b), elbows[side])
            let hingeRest = unit(simd_cross(a, b))
            let plane = simd_cross(across(elbows[side], unit(end - shoulder)), end - shoulder)
            joints[bone] = Joint(p: shoulder, r: swing(elbow - shoulder, unit(plane), from: a, hingeRest))
            let fore = swing(end - elbow, unit(plane), from: b, hingeRest)
            joints[bone + 1] = Joint(p: elbow, r: fore)
            let curl = side == 0 ? st.curlOff : st.curlMain
            let sag = unit(fore * (pivot[bone + 3] - pivot[bone + 2]) * 1.2 + V3(0, -0.22, 0))
            let palm = swing(sag, unit(plane), from: pivot[bone + 3] - pivot[bone + 2], hingeRest)
            joints[bone + 2] = Joint(p: end, r: palm)
            joints[bone + 3] = Joint(p: joints[bone + 2].at(pivot[bone + 3] - pivot[bone + 2]), r: spin(-curl * 0.9, unit(plane)) * palm)
        }

        for i in 0..<plan.limbs {
            let bone = Root.limb + i * 2
            let parent = plan.leaf == 2 ? Root.leader : Root.crown
            let base = joints[parent].at(pivot[bone] - pivot[parent])
            let restDir = pivot[bone + 1] - pivot[bone]
            let straight = joints[parent].r * restDir
            let size = simd_length(restDir)
            var goalTip = base + straight + V3(wind.x, 0, wind.z) * 0.006 * size - V3(0, 0.02 * size, 0)
            if st.shake > 0.001 { goalTip += V3(sin(clock * 2.3 + Float(i)), cos(clock * 1.9 + Float(i) * 2), sin(clock * 2.7 + Float(i) * 3)) * 0.12 * size * st.shake }
            tips[4 + i].pull(goalTip, 5.5 - 0.35 * Float(i % 3), 0.22, dt, cap: 12)
            var aim = tips[4 + i].x - base
            if toppled > 0 { let end = base + unit(aim) * size * 1.8; if end.y < floor(end) + 0.2 { aim.y += (floor(end) + 0.2 - end.y) * 0.7 } }
            let lean = Sweep.turn(unit(straight), unit(aim), 0.55, unit(aim))
            if simd_dot(lean, unit(aim)) < 0.9999 { tips[4 + i].x = base + lean * size; tips[4 + i].v *= exp(-dt * 12) }
            func follow(_ k: Int, _ way: V3) -> V3 {
                let own = joints[parent].r.transpose * way
                whips[k] = fresh || simd_length_squared(whips[k]) < 0.5 ? own : Sweep.turn(whips[k], own, 9 * dt, own)
                return joints[parent].r * whips[k]
            }
            aim = follow(i * 2, lean) * size
            let first = M3(simd_quatf(from: unit(straight), to: unit(aim))) * joints[parent].r
            joints[bone] = Joint(p: base, r: first)
            let whip = follow(i * 2 + 1, unit(unit(aim) + (unit(aim) - unit(straight)) * 0.8))
            joints[bone + 1] = Joint(p: joints[bone].at(restDir), r: M3(simd_quatf(from: unit(straight), to: unit(whip))) * joints[parent].r)
        }

        let hold = joints[Root.arm + 7].at(V3(0, -0.3, 0.15)), other = joints[Root.arm + 3].at(V3(0, -0.3, 0.15))
        let carry = pose.act == .tear ? (hold + other) * 0.5 : hold
        joints[Root.load] = Joint(p: carry, r: crown.r * max(0.0001, ramp(0, 1, carrying)))
        switch pose.act {
        case .batter where crossed(0.60, pose):
            cue(.blow, pose.id, joints[Root.arm + 7].p, kind.heft / 9, fwd * 8)
            thud = 1
        case .hurl where crossed(0.71, pose):
            var throwing = fwd * 18 + V3(0, 10, 0)
            if let t = pose.target {
                let d = t - carry, flat = simd_length(V2(d.x, d.z)), time = max(0.8, flat / 19)
                throwing = V3(d.x / time, d.y / time + 4.905 * time, d.z / time)
            }
            cue(.release, pose.id, carry, 1.4, throwing)
        case .tear where crossed(0.64, pose): cue(.rip, pose.id, carry, 1.2, -fwd * 2)
        case .fall where fell.still > 0 && !struck:
            struck = true
            cue(.crash, pose.id, joints[Root.crown].p, kind.heft / 7, fwd * 3)
            thud = 1.5
        case .fall where crossed(0.12, pose): cue(.crack, pose.id, hub, 1)
        case .burn where crossed(0.5, pose): cue(.crack, pose.id, crown.p, 0.6)
        default: break
        }
    }
}

final class Giants {
    private final class Actor {
        let rig: Rig
        let row: Int
        let node = SCNNode()
        var bodies: [SCNNode] = []
        var leaves: [SCNNode?] = []
        var casts: [[SCNNode]] = []
        var solid: SCNMaterial, soft: [SCNMaterial]
        var cast: SCNMaterial?, leafCast: SCNMaterial?
        var leafSolid: SCNMaterial?, leafSoft: [SCNMaterial] = []
        var level = -1, next = -1
        var blend: Float = 0
        var wait: Float = 0
        var seen = 0
        var fading = false
        var box = (min: SCNVector3Zero, max: SCNVector3Zero)
        init(_ rig: Rig, _ row: Int, _ solid: SCNMaterial, _ soft: [SCNMaterial]) {
            self.rig = rig
            self.row = row
            self.solid = solid
            self.soft = soft
        }
    }

    static let capacity = 24
    var shades = true
    static var tune: [Float] = [0.92, 0.45, 0.10, 0.60, -1.35, 1.35, -0.95, 0.7]
    static let thresholds: [Float] = [120, 60, 22]
    let root = SCNNode()
    var ground: (Float, Float) -> Float
    var wind: (SIMD3<Float>) -> SIMD3<Float> = { _ in SIMD3(2.5, 0, 1) }
    var wet: Float = 0.85
    private(set) var triangles = 0
    private(set) var drawn = 0
    private var actors: [Int: Actor] = [:]
    private var free = Array((0..<capacity).reversed())
    private var cues: [GiantCue] = []
    private let device: MTLDevice?
    private let bones: MTLTexture?
    private var tick = 0
    private var waiting = Set<Int>()
    private var frozen = false
    private var stamp = 0
    private var clock: Float = 0
    var forced: Int?

    init(root parent: SCNNode, ground: @escaping (Float, Float) -> Float) {
        self.ground = ground
        device = Scans.shared.device
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 196, height: Self.capacity * 3, mipmapped: false)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        bones = device?.makeTexture(descriptor: plan)
        root.name = "giants"
        parent.addChildNode(root)
    }

    static func prepare() {
        GiantStock.shared.coarse(GiantKind.allCases.sorted { $0.warden && !$1.warden })
        Scans.shared.prepare(GiantShade.scans)
        for scan in GiantShade.scans { _ = Scans.shared.maps(scan) }
        if let device = Scans.shared.device { _ = GiantStock.shared.hide(device) }
    }
    static func warm(_ kinds: [GiantKind]) { for k in kinds { _ = GiantStock.shared.ready(k) } }
    static func wait(_ kinds: [GiantKind], fine: Bool = true) { GiantStock.shared.wait(kinds, fine: fine) }
    static func triangles(_ kind: GiantKind) -> [Int] { GiantStock.shared.ready(kind)?.triangles ?? [] }

    func take() -> [GiantCue] {
        defer { cues.removeAll(keepingCapacity: true) }
        return cues
    }

    func reset() {
        for a in actors.values { a.node.removeFromParentNode(); free.append(a.row) }
        actors.removeAll()
        waiting.removeAll()
        cues.removeAll()
    }

    func frame(_ id: Int) -> GiantFrame? {
        guard let rig = actors[id]?.rig, let seen = rig.last else { return nil }
        let bones = rig is TrollRig ? Array(0..<33) + [Limb.weapon] : Array(0..<(Root.limb + (rig as! WardenRig).plan.limbs * 2))
        let feet = rig.steps.prefix(rig is TrollRig ? 2 : rig.steps.count).map { (place: $0.spot, planted: !$0.flying) }
        return GiantFrame(place: seen.place, heading: seen.heading, feet: feet, joints: bones.map { rig.joints[$0].p } + bones.map { rig.joints[$0].at(V3(0.35, 0.35, 0.35)) }, shown: rig.veil)
    }

    func extent(_ id: Int, gear: Bool = false) -> (low: SIMD3<Float>, high: SIMD3<Float>)? {
        guard let rig = actors[id]?.rig, let seen = rig.last else { return nil }
        let back = spin(-(seen.heading + .pi), V3(0, 1, 0))
        var lo = V3(repeating: 1e9), hi = V3(repeating: -1e9)
        for (p, grip, extra) in rig.set.hull where gear || !extra {
            var q = V3.zero, total: Float = 0
            for k in 0..<4 {
                let bone = grip[k].rounded(.down), share = grip[k] - bone
                if share < 0.004 { continue }
                let row = Int(bone) * 3, h = V4(p.x, p.y, p.z, 1)
                q += V3(simd_dot(rig.palette[row], h), simd_dot(rig.palette[row + 1], h), simd_dot(rig.palette[row + 2], h)) * share
                total += share
            }
            q = back * (q / max(0.01, total))
            lo = simd_min(lo, q)
            hi = simd_max(hi, q)
        }
        return (lo, hi)
    }

    func visible(_ id: Int) -> String {
        guard let a = actors[id] else { return waiting.contains(id) ? "mesh not ready" : "unknown" }
        let on = (0..<4).filter { !a.bodies[$0].isHidden }
        return "node \(a.node.isHidden ? "hidden" : "shown") at \(a.node.simdPosition) levels \(on) mesh \(on.map { a.bodies[$0].geometry != nil }) veil \(a.rig.veil)"
    }

    func hitches(_ id: Int) -> [SIMD3<Float>] { (actors[id]?.rig as? TrollRig)?.hitches ?? [] }

    func fuel(_ id: Int) -> [(place: SIMD3<Float>, radius: Float)] {
        guard let rig = actors[id]?.rig as? WardenRig else { return [] }
        let j = rig.joints
        var out: [(place: SIMD3<Float>, radius: Float)] = [(j[Root.waist].p, 1.0), (j[Root.crown].p, 1.1), (j[Root.leader].p, 0.9)]
        for side in 0..<2 { out.append((j[Root.arm + side * 4 + 1].p, 0.6)); out.append((j[Root.arm + side * 4 + 2].p, 0.45)) }
        for i in 0..<rig.plan.limbs { out.append((j[Root.limb + i * 2 + 1].p, 0.7)) }
        return out
    }

    private func material(_ leaf: Bool, fading: Bool) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor.white
        m.roughness.contents = 0.6
        m.metalness.contents = 0.0
        m.isDoubleSided = leaf
        if leaf {
            m.shaderModifiers = [.geometry: GiantShade.leafVertex, .surface: GiantShade.leafSurface(fading: fading), .lightingModel: GiantShade.leafLight]
        } else {
            m.shaderModifiers = [.geometry: GiantShade.vertex, .surface: GiantShade.surface(fading: fading)]
            Scans.shared.bind(m, GiantShade.scans)
            if let device, let hide = GiantStock.shared.hide(device) { m.setValue(SCNMaterialProperty(contents: hide), forKey: "giantHide") }
            if let device, let grain = GiantStock.shared.grain(device) { m.setValue(SCNMaterialProperty(contents: grain), forKey: "giantGrain") }
        }
        if let bones { m.setValue(SCNMaterialProperty(contents: bones), forKey: "giantBones") }
        m.setValue(NSNumber(value: Float(0)), forKey: "giantRow")
        m.setValue(NSNumber(value: Float(1)), forKey: "giantFade")
        m.setValue(NSNumber(value: Float(0)), forKey: "giantTime")
        FlameField.shared.adopt(m)
        return m
    }

    private func caster(_ leaf: Bool) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.isDoubleSided = leaf
        m.colorBufferWriteMask = []
        let vanish = "\nif (scn_frame.projectionTransform[3][3] < 0.5) { _geometry.position = float4(0.0, 0.0, 0.0, 1.0); }\n"
        m.shaderModifiers = leaf ? [.geometry: GiantShade.leafVertex + vanish, .surface: GiantShade.leafSurface(fading: false)] : [.geometry: GiantShade.vertex.replacingOccurrences(of: "_geometry.normal * 0.035", with: "_geometry.normal * mix(-0.03, 0.075, smoothstep(0.15, 0.80, giantRestP.y))") + "\n_geometry.position.y -= 0.14 * (1.0 - smoothstep(0.10, 0.60, giantRestP.y));\n" + vanish]
        if let bones { m.setValue(SCNMaterialProperty(contents: bones), forKey: "giantBones") }
        m.setValue(NSNumber(value: Float(0)), forKey: "giantRow")
        if leaf { m.setValue(NSNumber(value: Float(1)), forKey: "giantFade"); m.setValue(NSNumber(value: Float(0)), forKey: "giantTime") }
        return m
    }

    func looks() -> [(shape: SCNGeometry, material: SCNMaterial, shadow: Bool)] {
        let mesh = Mesh()
        mesh.data = [Float](repeating: 0, count: 3 * Mesh.stride)
        mesh.count = 3
        mesh.tri(0, 1, 2)
        guard let shape = mesh.geometry() else { return [] }
        var out: [(shape: SCNGeometry, material: SCNMaterial, shadow: Bool)] = []
        for leaf in [false, true] {
            for fading in [false, true] { out.append((shape, material(leaf, fading: fading), false)) }
            out.append((shape, caster(leaf), true))
        }
        return out
    }

    private func hire(_ pose: GiantPose) -> Actor? {
        if let found = actors[pose.id] {
            if found.rig.kind == pose.kind { return found }
            found.node.removeFromParentNode()
            free.append(found.row)
            actors[pose.id] = nil
        }
        guard let set = GiantStock.shared.ready(pose.kind), let row = free.popLast() else { waiting.insert(pose.id); return nil }
        let rig: Rig = pose.kind.warden ? WardenRig(set, pose.kind, ground) : TrollRig(set, pose.kind, ground)
        if waiting.remove(pose.id) != nil, !frozen { rig.veil = 0 }
        let made = Actor(rig, row, material(false, fading: false), [material(false, fading: true), material(false, fading: true)])
        made.cast = caster(false)
        if pose.kind.warden {
            made.leafCast = caster(true)
            made.leafSolid = material(true, fading: false)
            made.leafSoft = [material(true, fading: true), material(true, fading: true)]
        }
        let r = pose.kind.height * 1.7
        let box = (min: SCNVector3(-r, -2, -r), max: SCNVector3(r, r, r))
        for _ in 0..<4 {
            let n = SCNNode()
            n.boundingBox = box
            n.isHidden = true
            n.castsShadow = false
            made.node.addChildNode(n)
            made.bodies.append(n)
            guard pose.kind.warden else { made.leaves.append(nil); continue }
            let q = SCNNode()
            q.boundingBox = box
            q.isHidden = true
            q.castsShadow = false
            q.name = "leaf"
            made.node.addChildNode(q)
            made.leaves.append(q)
        }
        made.box = box
        for level in 2..<4 {
            var pair: [SCNNode] = []
            var (body, leaf) = GiantStock.shared.shape(set, level)
            if body == nil { (body, leaf) = GiantStock.shared.shape(set, 3) }
            for (shape, leafy) in [(body, false), (leaf, true)] {
                guard let g = shape?.copy() as? SCNGeometry else { continue }
                g.materials = [leafy ? made.leafCast! : made.cast!]
                let n = SCNNode(geometry: g)
                n.boundingBox = box
                n.isHidden = true
                n.castsShadow = true
                made.node.addChildNode(n)
                pair.append(n)
            }
            made.casts.append(pair)
        }
        root.addChildNode(made.node)
        actors[pose.id] = made
        return made
    }

    func update(_ poses: [GiantPose], dt: Float, camera: SCNNode, size: CGSize, bias: Float = 1, wall: Float? = nil) {
        frozen = dt <= 0
        stamp += 1
        tick = (tick + 1) % 3
        clock += dt
        triangles = 0
        drawn = 0
        let view = camera.simdWorldTransform
        let eye = V3(view.columns.3.x, view.columns.3.y, view.columns.3.z)
        let right = unit(V3(view.columns.0.x, view.columns.0.y, view.columns.0.z)), up = unit(V3(view.columns.1.x, view.columns.1.y, view.columns.1.z))
        let ahead = -unit(V3(view.columns.2.x, view.columns.2.y, view.columns.2.z))
        let half = Float(camera.camera?.fieldOfView ?? 48) * .pi / 360
        let aspect = Float(size.width / max(1, size.height))
        let wideFirst = camera.camera?.projectionDirection == .horizontal
        let tall = wideFirst ? tan(half) / aspect : tan(half), wide = tall * aspect
        let focal = Float(size.height) / (2 * tall)
        for pose in poses {
            guard let a = hire(pose) else { continue }
            a.seen = stamp
            let r = pose.kind.height * 0.62
            let mid = (a.rig.last?.place ?? pose.place) + V3(0, pose.kind.height * 0.5, 0)
            let d = mid - eye, z = simd_dot(d, ahead)
            let shadow: Float = pose.kind.height * 1.2
            let reach = r + shadow
            let inside = z > -reach && abs(simd_dot(d, right)) < max(0, z) * wide + reach * (1 + wide * wide).squareRoot() && abs(simd_dot(d, up)) < max(0, z) * tall + reach * (1 + tall * tall).squareRoot()
            let far = max(0.6, simd_length(d) - r * 0.6)
            let sharp = focal / far * max(0.25, min(1.5, bias))
            let show = inside && pose.shown > 0.01 && sharp * pose.kind.height > 1.5
            a.wait += dt
            let stride = !show ? 6 : sharp < 6 ? 3 : sharp < 14 ? 2 : 1
            if a.rig.last == nil || (stamp + a.row) % stride == 0 {
                a.rig.advance(pose, a.wait, wind(mid))
                a.wait = 0
                cues += a.rig.cues
                a.rig.cues.removeAll(keepingCapacity: true)
            }
            a.node.simdPosition = a.rig.last?.place ?? pose.place
            if a.node.isHidden == show { a.node.isHidden = !show }
            guard show else { continue }
            let line = a.row * 3 + tick
            var rows = a.rig.palette
            rows.append(V4(pose.wounds, pose.char, pose.stone, wet))
            let air = wind(mid + V3(0, 2, 0))
            rows.append(V4(air.x, air.y, air.z, clock))
            rows.append(.zero)
            rows.append(.zero)
            rows.withUnsafeBytes { bones?.replace(region: MTLRegionMake2D(0, line, 196, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 196 * 16) }
            grade(a, sharp, wall ?? dt, pose.shown * a.rig.veil)
            let value = NSNumber(value: Float(line)), now = NSNumber(value: clock)
            a.cast?.setValue(value, forKey: "giantRow")
            a.leafCast?.setValue(value, forKey: "giantRow")
            for m in a.fading ? a.soft : [a.solid] { m.setValue(value, forKey: "giantRow"); if pose.char > 0 { m.setValue(now, forKey: "giantTime") } }
            if let l = a.leafSolid { for m in a.fading ? a.leafSoft : [l] { m.setValue(value, forKey: "giantRow") } }
            drawn += 1
            triangles += a.rig.set.triangles[a.level] + (a.next >= 0 ? a.rig.set.triangles[a.next] : 0)
        }
        if stamp % 30 == 0 { GiantStock.shared.forget() }
        for (id, a) in actors where a.seen != stamp {
            a.node.removeFromParentNode()
            free.append(a.row)
            actors[id] = nil
        }
    }

    private func grade(_ a: Actor, _ sharp: Float, _ dt: Float, _ shown: Float) {
        var want = a.level < 0 ? 0 : (a.next >= 0 ? a.next : a.level)
        let t = Self.thresholds
        if a.level < 0 {
            while want < 3 && sharp < t[want] { want += 1 }
            a.level = want
        } else {
            while want > 0 && sharp > t[want - 1] * 1.15 { want -= 1 }
            while want < 3 && sharp < t[want] * 0.87 { want += 1 }
        }
        want = GiantStock.shared.finest(a.rig.set, want, sharp)
        if a.next < 0 && a.bodies[a.level].geometry == nil { a.level = GiantStock.shared.finest(a.rig.set, a.level) }
        if let forced { want = forced; a.level = forced; a.next = -1 }
        if a.next < 0 && want != a.level { a.next = want; a.blend = 0 } else if a.next >= 0 && want != a.next && a.blend < 0.5 {
            if want == a.level { swap(&a.level, &a.next); a.blend = 1 - a.blend } else if a.blend < 0.02 { a.next = want }
        }
        if a.next >= 0 {
            a.blend += dt / 0.45
            if a.blend >= 1 { a.level = a.next; a.next = -1; a.blend = 0 }
        }
        for (i, pair) in a.casts.enumerated() { for n in pair { let on = shades && shown > 0.5 && (i == 0) == (a.level == 0); if n.isHidden == on { n.isHidden = !on } } }
        let fading = a.next >= 0 || shown < 0.999
        a.fading = fading
        if fading {
            let into = a.next >= 0 ? a.blend * a.blend * (3 - 2 * a.blend) : 0
            let ends: [Float] = a.next >= 0 ? [into - 1, into] : [shown, shown]
            for i in 0..<2 {
                let value = NSNumber(value: a.next >= 0 && shown < 0.999 ? (i == 0 ? -(1 - into) * shown : into * shown) : ends[i])
                a.soft[i].setValue(value, forKey: "giantFade")
                if i < a.leafSoft.count { a.leafSoft[i].setValue(value, forKey: "giantFade") }
            }
        }
        for i in 0..<4 {
            let on = i == a.level || i == a.next
            if a.bodies[i].isHidden == on { a.bodies[i].isHidden = !on; a.leaves[i]?.isHidden = !on }
            guard on else { continue }
            if a.bodies[i].geometry == nil {
                let (body, leaf) = GiantStock.shared.shape(a.rig.set, i)
                a.bodies[i].geometry = body?.copy() as? SCNGeometry
                a.bodies[i].boundingBox = a.box
                if let leaf { a.leaves[i]?.geometry = leaf.copy() as? SCNGeometry; a.leaves[i]?.boundingBox = a.box }
            }
            let m = fading ? a.soft[i == a.level ? 0 : 1] : a.solid
            if a.bodies[i].geometry?.firstMaterial !== m {
                a.bodies[i].geometry?.materials = [m]
                if let l = a.leaves[i]?.geometry, let s = a.leafSolid { l.materials = [fading ? a.leafSoft[i == a.level ? 0 : 1] : s] }
            }
        }
    }

    var materials: [SCNMaterial] { actors.values.flatMap { [$0.solid] + $0.soft + ($0.leafSolid.map { [$0] } ?? []) + $0.leafSoft } }
}

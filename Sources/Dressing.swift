import AppKit
import Metal
import SceneKit
import simd

private typealias V = SIMD3<Float>
private typealias P = SIMD2<Float>
private let up = V(0, 1, 0)

private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
private func mix(_ a: V, _ b: V, _ t: Float) -> V { a + (b - a) * t }
private func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private struct DressingDice {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(truncatingIfNeeded: seed &* 7919 &+ 104729) }
    mutating func unit() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float(state >> 40) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    mutating func chance(_ p: Float) -> Bool { unit() < p }
    mutating func pick(_ n: Int) -> Int { min(n - 1, Int(unit() * Float(n))) }
}

private enum DressingSkin: Int { case oak, iron, cloth, stone, rope, straw, hide, plaster, coal, earth, water }

private struct DressingHit {
    var t: Float
    var p: V
    var n: V
    var owner: Int
    var rock: Bool
}

private final class DressingSurvey: @unchecked Sendable {
    static let low = P(-114, -150), side: Float = 2, wide = 114, deep = 88
    var a: [V] = [], u: [V] = [], v: [V] = [], n: [V] = []
    var owner: [UInt8] = [], rock: [Bool] = []
    var names = [""]
    var holders: [SCNNode] = []
    var starts: [Int32] = [], list: [Int32] = []
    var panes: [(center: V, out: V, wide: Float, tall: Float, lit: Bool, owner: Int)] = []

    func read(_ citadel: SCNNode) {
        citadel.enumerateHierarchy { node, _ in
            guard let shape = node.geometry, let source = shape.sources(for: .vertex).first, let material = shape.firstMaterial else { return }
            let label = (node.name ?? "").lowercased()
            if (material.blendMode != .replace && material.blendMode != .alpha) || !material.writesToDepthBuffer || label.contains("banner") || label.contains("shade") { return }
            var at: SCNNode? = node, who = 0
            while let here = at, here !== citadel {
                if let name = here.name, name.hasPrefix("breach") || name.hasPrefix("tower") || name.hasPrefix("section") {
                    if let known = names.firstIndex(of: name) { who = known } else if names.count < 250 { who = names.count; names.append(name); holders.append(here) }
                }
                at = here.parent
            }
            let world = node.simdWorldTransform
            let data = source.data
            var points = [V](repeating: .zero, count: source.vectorCount)
            data.withUnsafeBytes { raw in
                for i in points.indices {
                    let k = source.dataOffset + i * source.dataStride
                    let q = SIMD4<Float>(raw.loadUnaligned(fromByteOffset: k, as: Float.self), raw.loadUnaligned(fromByteOffset: k + 4, as: Float.self), raw.loadUnaligned(fromByteOffset: k + 8, as: Float.self), 1)
                    let w = world * q
                    points[i] = V(w.x, w.y, w.z)
                }
            }
            let glass = label.contains("window") || label.contains("glass")
            let ground = label.contains("rock")
            for element in shape.elements where element.primitiveType == .triangles {
                let bytes = element.data, step = element.bytesPerIndex
                var index = [Int](repeating: 0, count: element.primitiveCount * 3)
                bytes.withUnsafeBytes { raw in
                    for i in index.indices {
                        index[i] = step == 4 ? Int(raw.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)) : step == 2 ? Int(raw.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self)) : Int(raw[i])
                    }
                }
                if glass { window(points, index, shape, who); continue }
                for i in stride(from: 0, to: index.count, by: 3) {
                    let p = points[index[i]], q = points[index[i + 1]] - p, r = points[index[i + 2]] - p
                    let c = simd_cross(q, r), size = simd_length(c)
                    if size < 1e-6 { continue }
                    a.append(p); u.append(q); v.append(r); n.append(c / size)
                    owner.append(UInt8(who)); rock.append(ground)
                }
            }
        }
        grid()
    }

    private func window(_ points: [V], _ index: [Int], _ shape: SCNGeometry, _ who: Int) {
        var tones: [Float] = []
        if let color = shape.sources(for: .color).first {
            tones = color.data.withUnsafeBytes { raw in (0..<color.vectorCount).map { raw.loadUnaligned(fromByteOffset: color.dataOffset + $0 * color.dataStride, as: Float.self) } }
        }
        var i = 0
        while i < index.count {
            let first = index[i]
            var low = points[first], high = low
            let normal = simd_normalize(simd_cross(points[index[i + 1]] - points[first], points[index[i + 2]] - points[first]))
            let lit = first < tones.count && tones[first] > 0.2
            while i < index.count, index[i] == first {
                for k in i..<i + 3 { low = simd_min(low, points[index[k]]); high = simd_max(high, points[index[k]]) }
                i += 3
            }
            panes.append(((low + high) * 0.5, normal, simd_length(P(high.x - low.x, high.z - low.z)), high.y - low.y, lit, who))
        }
    }

    private func grid() {
        let count = DressingSurvey.wide * DressingSurvey.deep
        var tally = [Int32](repeating: 0, count: count + 1)
        func cells(_ i: Int, _ body: (Int) -> Void) {
            let p = a[i], q = p + u[i], r = p + v[i]
            let low = simd_min(p, simd_min(q, r)), high = simd_max(p, simd_max(q, r))
            let x0 = Int((low.x - DressingSurvey.low.x) / DressingSurvey.side), x1 = Int((high.x - DressingSurvey.low.x) / DressingSurvey.side)
            let z0 = Int((low.z - DressingSurvey.low.y) / DressingSurvey.side), z1 = Int((high.z - DressingSurvey.low.y) / DressingSurvey.side)
            if x1 < 0 || z1 < 0 || x0 >= DressingSurvey.wide || z0 >= DressingSurvey.deep { return }
            for z in max(0, z0)...min(DressingSurvey.deep - 1, z1) { for x in max(0, x0)...min(DressingSurvey.wide - 1, x1) { body(z * DressingSurvey.wide + x) } }
        }
        for i in a.indices { cells(i) { tally[$0 + 1] += 1 } }
        for i in 0..<count { tally[i + 1] += tally[i] }
        starts = tally
        list = [Int32](repeating: 0, count: Int(tally[count]))
        for i in a.indices { cells(i) { list[Int(tally[$0])] = Int32(i); tally[$0] += 1 } }
    }

    func cast(_ from: V, _ way: V, _ reach: Float, skip: Bool = false) -> DressingHit? {
        var x = Int(floor((from.x - DressingSurvey.low.x) / DressingSurvey.side)), z = Int(floor((from.z - DressingSurvey.low.y) / DressingSurvey.side))
        let sx = way.x > 0 ? 1 : -1, sz = way.z > 0 ? 1 : -1
        let dx = abs(way.x) > 1e-6 ? DressingSurvey.side / abs(way.x) : Float.infinity, dz = abs(way.z) > 1e-6 ? DressingSurvey.side / abs(way.z) : Float.infinity
        func edge(_ p: Float, _ low: Float, _ cell: Int, _ s: Int, _ d: Float) -> Float {
            abs(d) > 1e-6 ? (low + Float(cell + (s > 0 ? 1 : 0)) * DressingSurvey.side - p) / d : .infinity
        }
        var tx = edge(from.x, DressingSurvey.low.x, x, sx, way.x), tz = edge(from.z, DressingSurvey.low.y, z, sz, way.z)
        var best = reach, found = -1, entered: Float = 0
        return a.withUnsafeBufferPointer { a in u.withUnsafeBufferPointer { u in v.withUnsafeBufferPointer { v in list.withUnsafeBufferPointer { list in
            while entered <= best {
                if x >= 0, z >= 0, x < DressingSurvey.wide, z < DressingSurvey.deep {
                    let cell = z * DressingSurvey.wide + x
                    for k in Int(starts[cell])..<Int(starts[cell + 1]) {
                        let i = Int(list[k])
                        let h = simd_cross(way, v[i]), det = simd_dot(u[i], h)
                        if abs(det) < 1e-9 { continue }
                        let f = 1 / det, s = from - a[i], b = f * simd_dot(s, h)
                        if b < 0 || b > 1 { continue }
                        let q = simd_cross(s, u[i]), c = f * simd_dot(way, q)
                        if c < 0 || b + c > 1 { continue }
                        let t = f * simd_dot(v[i], q)
                        if t > 0.0005 && t < best { best = t; found = i; if skip { return DressingHit(t: t, p: from + way * t, n: up, owner: 0, rock: false) } }
                    }
                } else if entered > 0, (x < 0 && sx < 0) || (z < 0 && sz < 0) || (x >= DressingSurvey.wide && sx > 0) || (z >= DressingSurvey.deep && sz > 0) { break }
                if tx < tz { entered = tx; tx += dx; x += sx } else { entered = tz; tz += dz; z += sz }
                if entered == .infinity { break }
            }
            guard found >= 0 else { return nil }
            var normal = n[found]
            if simd_dot(normal, way) > 0 { normal = -normal }
            return DressingHit(t: best, p: from + way * best, n: normal, owner: Int(owner[found]), rock: rock[found])
        } } } }
    }

    func ground(_ x: Float, _ z: Float, _ from: Float) -> Float {
        let land = groundHeight(x, z)
        guard let hit = cast(V(x, from, z), -up, 60) else { return land }
        return land > from ? hit.p.y : max(land, hit.p.y)
    }

    var bytes: Int { a.count * 69 + list.count * 4 + starts.count * 4 }

    func thin() {
        let keep = a.indices.filter { simd_length_squared(simd_cross(u[$0], v[$0])) > 9 }
        (a, u, v, n) = (keep.map { a[$0] }, keep.map { u[$0] }, keep.map { v[$0] }, keep.map { n[$0] })
        (owner, rock) = (keep.map { owner[$0] }, keep.map { rock[$0] })
        panes = []
        grid()
    }
}

private struct DressingCorner {
    var x: Float, y: Float, z: Float
    var normal: SIMD4<Int8>
    var uv: P
    var pivot: SIMD4<Float16>
    var tint: SIMD4<UInt8>
    var mark: SIMD2<Float16>
}

private struct DressingBatch {
    var corners: [DressingCorner] = []
    var parts: [(size: Float, index: [UInt32])] = []
    var low = V(repeating: .infinity), high = V(repeating: -.infinity)
}

private struct DressingPanel {
    var at: V
    var out: V
    var side: V
    var left: Float
    var right: Float
    var top: Float
    var foot: Float
    var owner: Int
}

private struct DressingFlame {
    var at: V
    var power: Float
    var size: Float
    var real: Bool
    var bare: Bool
    var owner = ""
}

private let nearScale: Float = 36

private final class DressingCarver {
    let survey: DressingSurvey
    var dice = DressingDice(41)
    var batches: [String: DressingBatch] = [:]
    var frame = matrix_identity_float4x4
    var stack: [simd_float4x4] = []
    var cell = ""
    var pivot = V.zero
    var size: Float = 1
    var index: [UInt32] = []
    var tone = V(1, 1, 1)
    var flames: [DressingFlame] = []
    var streams: [(at: V, out: V, fall: Float, wide: Float, owner: String)] = []
    var smokes: [(at: V, size: Float)] = []
    var pools: [(at: V, r: P, turn: Float)] = []
    var marks: [String: [(p: [V], uv: [P], kind: Float, power: Float)]] = [:]
    var taken: [(p: V, r: Float)] = []
    var feet: [(name: String, p: V, r: Float)] = []
    var tally: [String: Int] = [:]

    init(_ survey: DressingSurvey) { self.survey = survey }

    func at(_ x: Float, _ y: Float, _ z: Float, yaw: Float = 0, pitch: Float = 0, roll: Float = 0, scale: Float = 1, _ body: () -> Void) {
        let turn = simd_quatf(angle: yaw, axis: up) * simd_quatf(angle: pitch, axis: V(1, 0, 0)) * simd_quatf(angle: roll, axis: V(0, 0, 1))
        var m = simd_float4x4(turn)
        m.columns.0 *= scale; m.columns.1 *= scale; m.columns.2 *= scale
        m.columns.3 = SIMD4(x, y, z, 1)
        stack.append(frame)
        frame = frame * m
        body()
        frame = stack.removeLast()
    }

    func place(_ p: V, _ out: V, owner: Int = 0, _ body: () -> Void) {
        let side = simd_normalize(simd_cross(up, out)), kept = (frame, cell)
        frame = simd_float4x4(SIMD4(side, 0), SIMD4(up, 0), SIMD4(simd_cross(side, up), 0), SIMD4(p, 1))
        cell = owner > 0 ? survey.names[owner] : "\(Int(floor(p.x / 34))),\(Int(floor(p.z / 34)))"
        body()
        (frame, cell) = kept
    }

    func world(_ p: V) -> V { let q = frame * SIMD4(p, 1); return V(q.x, q.y, q.z) }
    func turn(_ n: V) -> V { let q = frame * SIMD4(n, 0); return simd_normalize(V(q.x, q.y, q.z)) }

    func prop(_ size: Float, _ middle: V = .zero, hard: Int = 0, _ body: () -> Void) {
        let kept = (self.size, pivot, index)
        self.size = hard == 0 ? size : hard > 0 ? 100 + size : -size
        pivot = world(middle)
        index = []
        body()
        batches[cell, default: DressingBatch()].parts.append((self.size, index))
        (self.size, pivot, index) = kept
    }

    func vertex(_ p: V, _ n: V, _ uv: P, _ skin: DressingSkin, _ tint: V, ao: Float = 1, loose: Float = 0, axis: V? = nil) -> UInt32 {
        let w = world(p), m = turn(n) * 127, c = axis.map { world($0) } ?? pivot, off = c - w
        let color = simd_clamp(tint * tone * 128, V.zero, V(repeating: 255))
        let k = DressingCorner(x: w.x, y: w.y, z: w.z, normal: SIMD4(Int8(m.x), Int8(m.y), Int8(m.z), 0), uv: uv,
                       pivot: SIMD4(Float16(off.x), Float16(off.y), Float16(off.z), Float16(size)),
                       tint: SIMD4(UInt8(color.x), UInt8(color.y), UInt8(color.z), UInt8(max(0, min(1, ao)) * 255)), mark: SIMD2(Float16(Float(skin.rawValue) + min(0.95, loose) * 0.9), 0))
        batches[cell, default: DressingBatch()].corners.append(k)
        return UInt32(batches[cell]!.corners.count - 1)
    }

    func quad(_ p: [V], _ n: V, _ uv: [P], _ skin: DressingSkin, _ tint: V, ao: [Float] = [1, 1, 1, 1], loose: [Float] = [0, 0, 0, 0]) {
        let k = (0..<4).map { vertex(p[$0], n, uv[$0], skin, tint, ao: ao[$0], loose: loose[$0]) }
        index += [k[0], k[1], k[2], k[0], k[2], k[3]]
    }

    func beam(_ a: V, _ b: V, _ w: Float, _ h: Float, _ skin: DressingSkin = .oak, _ tint: V = V(1, 1, 1), lift: V = up, ao: Float = 1, foul: Float = 1) {
        let run = simd_length(b - a)
        if run < 1e-4 { return }
        let z = (b - a) / run
        var x = simd_cross(abs(simd_dot(z, lift)) > 0.98 ? V(0, 0, 1) : lift, z)
        x = simd_normalize(x)
        let y = simd_cross(z, x)
        let bevel = min(0.02, min(w, h) * 0.14)
        let c = [P(-w / 2 + bevel, -h / 2), P(w / 2 - bevel, -h / 2), P(w / 2, -h / 2 + bevel), P(w / 2, h / 2 - bevel), P(w / 2 - bevel, h / 2), P(-w / 2 + bevel, h / 2), P(-w / 2, h / 2 - bevel), P(-w / 2, -h / 2 + bevel)]
        let normals = [-y, x, y, -x], shift = dice.unit() * 2, shade = tint * dice.span(0.82, 1.14)
        var ring: [[UInt32]] = [[], []]
        for (end, p) in [a, b].enumerated() {
            for i in 0..<8 {
                let face = i / 2, wide = face % 2 == 0 ? w : h
                let plank = skin == .oak ? 0.137 + Float(dice.pick(1) + face * 2 + Int(shift * 4) % 9) * 0.2222 : shift
                let u = plank + (i % 2 == 0 ? 0 : min(wide, skin == .oak ? 0.195 : wide))
                ring[end].append(vertex(p + x * c[i].x + y * c[i].y, normals[face], P(u, shift + (end == 0 ? 0 : run)), skin, shade * (end == 0 ? foul : 1), ao: ao))
            }
        }
        for i in 0..<8 {
            let j = (i + 1) % 8
            index += [ring[0][j], ring[0][i], ring[1][i], ring[0][j], ring[1][i], ring[1][j]]
        }
        for (end, p) in [a, b].enumerated() {
            let n = end == 0 ? -z : z
            let k = (0..<8).map { vertex(p + x * c[$0].x + y * c[$0].y, n, P(0.15 + c[$0].x * 0.5 + 0.1, shift + c[$0].y * 0.15), skin, shade * (skin == .oak ? 0.72 : 1), ao: ao) }
            for i in 1..<7 { index += end == 0 ? [k[0], k[i + 1], k[i]] : [k[0], k[i], k[i + 1]] }
        }
    }

    func block(_ c: V, _ s: V, _ skin: DressingSkin, _ tint: V, ao: Float = 1, low: Float = 1) {
        let h = s * 0.5, shift = P(dice.unit() * 2, dice.unit() * 2)
        let faces: [(V, V, V)] = [(V(0, 0, 1), V(1, 0, 0), up), (V(0, 0, -1), V(-1, 0, 0), up), (V(1, 0, 0), V(0, 0, -1), up), (V(-1, 0, 0), V(0, 0, 1), up), (up, V(1, 0, 0), V(0, 0, -1)), (-up, V(1, 0, 0), V(0, 0, 1))]
        for (n, x, y) in faces {
            let o = c + n * h, dx = x * h, dy = y * h, w = simd_length(dx) * 2, t = simd_length(dy) * 2
            quad([o - dx - dy, o + dx - dy, o + dx + dy, o - dx + dy], n, [shift, shift + P(w, 0), shift + P(w, t), shift + P(0, t)], skin, tint, ao: abs(n.y) > 0.5 ? [ao, ao, ao, ao] : [ao * low, ao * low, ao, ao])
        }
    }

    func board(_ a: V, _ b: V, _ w: Float, _ thick: Float, _ n: V, _ tint: V = V(1, 1, 1), ao: Float = 1) {
        let run = simd_length(b - a), z = (b - a) / max(run, 1e-4), x = simd_normalize(simd_cross(n, z)) * w * 0.5, t = n * thick * 0.5
        let u = 0.13 + Float(dice.pick(9)) * 0.2222, s = dice.unit() * 2, shade = tint * dice.span(0.68, 1.24), uw = min(w, 0.2)
        func face(_ p: [V], _ m: V, _ q: [P]) { quad(p, m, q, .oak, shade, ao: [ao, ao, ao, ao]) }
        let uv = [P(u, s), P(u + uw, s), P(u + uw, s + run), P(u, s + run)]
        face([a + x + t, a - x + t, b - x + t, b + x + t].reversed(), n, uv.map { P($0.x, $0.y) }.reversed())
        face([a + x - t, a - x - t, b - x - t, b + x - t], -n, uv)
        let edge = [P(u, s), P(u + 0.03, s), P(u + 0.03, s + run), P(u, s + run)]
        let sx = simd_normalize(x)
        face([a + x - t, b + x - t, b + x + t, a + x + t].reversed(), sx, [edge[0], edge[3], edge[2], edge[1]].reversed())
        face([a - x - t, a - x + t, b - x + t, b - x - t].reversed(), -sx, edge.reversed())
        for (p, m) in [(a, -z), (b, z)] {
            let q = m == z ? [p - x - t, p - x + t, p + x + t, p + x - t] : [p - x - t, p + x - t, p + x + t, p - x + t]
            quad(q, m, [P(u, s), P(u + 0.03, s), P(u + 0.03, s + uw), P(u, s + uw)], .oak, shade * 0.7, ao: [ao, ao, ao, ao])
        }
    }

    func boarding(_ a: V, _ across: V, _ rise: V, _ w: Float, _ thick: Float = 0.03, gap: Float = 0.008, tint: V = V(1, 1, 1), missing: Float = 0, ragged: Float = 0.03, ao: Float = 1) {
        let run = simd_length(across), count = max(1, Int((run / w).rounded())), step = across / Float(count), n = simd_normalize(simd_cross(across, rise)), way = simd_normalize(rise)
        let middle = a + across * 0.5 + rise * 0.5
        prop(0.5, middle, hard: 1) {
            for i in 0..<count {
                if dice.chance(missing) { continue }
                let p = a + step * (Float(i) + 0.5) + n * dice.span(-0.006, 0.006)
                let lean = simd_normalize(across) * dice.span(-0.006, 0.006)
                board(p - way * dice.span(0, ragged), p + rise + way * dice.span(-ragged, ragged) + lean, simd_length(step) - gap, thick, n, tint, ao: ao)
            }
        }
        prop(max(0.8, simd_length(rise)), middle, hard: -1) {
            let s = dice.unit() * 2, l = simd_length(rise)
            for (m, k) in [(n, Float(1)), (-n, Float(-1))] {
                let o = a + m * thick * 0.5
                let p = [o, o + across, o + across + rise, o + rise], uv = [P(0, s), P(run, s), P(run, s + l), P(0, s + l)]
                let tones = tint * 0.94
                if k > 0 { quad(p, m, uv, .oak, tones, ao: [ao, ao, ao, ao]) } else { quad(p.reversed(), m, uv.reversed(), .oak, tones, ao: [ao, ao, ao, ao]) }
            }
        }
    }

    func tube(_ path: [V], _ r: Float, _ skin: DressingSkin, _ tint: V, sides: Int = 6, taper: Float = 1, loose: ((Float) -> Float)? = nil, ends: Bool = true) {
        var before: [UInt32] = [], along = dice.unit()
        var x = V(1, 0, 0)
        for (i, p) in path.enumerated() {
            let z = simd_normalize(path[min(i + 1, path.count - 1)] - path[max(0, i - 1)])
            x = i == 0 ? simd_normalize(simd_cross(abs(z.y) > 0.9 ? V(0, 0, 1) : up, z)) : simd_normalize(x - z * simd_dot(x, z))
            let y = simd_cross(z, x), t = Float(i) / Float(path.count - 1)
            if i > 0 { along += simd_length(p - path[i - 1]) }
            let radius = r * mix(1, taper, t)
            var ring: [UInt32] = []
            for k in 0...sides {
                let a = Float(k) / Float(sides) * 2 * .pi, n = x * cos(a) + y * sin(a)
                let u = skin == .rope ? Float(k) / Float(sides) : 0.14 + abs(Float(k) / Float(sides) - 0.5) * min(0.38, r * 6)
                ring.append(vertex(p + n * radius, n, P(u, along), skin, tint, loose: loose?(t) ?? 0, axis: r < 0.05 ? p : nil))
            }
            if i > 0 { for k in 0..<sides { index += [before[k], before[k + 1], ring[k + 1], before[k], ring[k + 1], ring[k]] } }
            if ends && r >= 0.03 && (i == 0 || i == path.count - 1) {
                let n = i == 0 ? -z : z
                let mid = vertex(p, n, P(0.2, along), skin, tint * 0.8)
                let rim = (0..<sides).map { k -> UInt32 in let a = Float(k) / Float(sides) * 2 * .pi; return vertex(p + (x * cos(a) + y * sin(a)) * radius, n, P(0.2 + cos(a) * 0.05, along + sin(a) * 0.05), skin, tint * 0.8) }
                for k in 0..<sides { let j = (k + 1) % sides; index += i == 0 ? [mid, rim[j], rim[k]] : [mid, rim[k], rim[j]] }
            }
            before = ring
        }
    }

    func rope(_ a: V, _ b: V, sag: Float = 0, r: Float = 0.014, chain: Bool = false) {
        let run = simd_length(b - a), steps = max(1, min(14, Int(sag > 0.01 ? run / 0.7 + 3 : 1)))
        prop(chain ? 0.05 : r * 5, (a + b) * 0.5) {
            if chain {
                let count = min(60, Int(run / 0.075))
                for i in 0..<count {
                    let t = (Float(i) + 0.5) / Float(count), p = mix(a, b, t) - up * sag * 4 * t * (1 - t)
                    at(p.x, p.y, p.z, yaw: Float(i % 2) * .pi / 2) { block(.zero, V(0.045, 0.085, 0.014), .iron, V(0.5, 0.48, 0.46)) }
                }
                return
            }
            tube((0...steps).map { let t = Float($0) / Float(steps); return mix(a, b, t) - up * sag * 4 * t * (1 - t) }, r, .rope, V(1, 0.9, 0.72), sides: 5)
        }
    }

    func lathe(_ c: V, _ profile: [P], _ skin: DressingSkin, _ tint: V, sides: Int = 14, capped: Bool = true, stave: Bool = false) {
        var before: [UInt32] = [], along = dice.unit()
        for (j, q) in profile.enumerated() {
            let a = profile[max(0, j - 1)], b = profile[min(profile.count - 1, j + 1)], d = simd_normalize(b - a)
            if j > 0 { along += simd_length(q - profile[j - 1]) }
            var ring: [UInt32] = []
            for k in 0...sides {
                let t = Float(k) / Float(sides) * 2 * .pi, o = V(sin(t), 0, cos(t))
                let shade: Float = stave ? 0.86 + 0.28 * Float((k * 7919) % 13) / 13 : 1
                ring.append(vertex(c + o * q.x + up * q.y, simd_normalize(o * d.y - up * d.x), P(Float(k) / Float(sides) * max(0.4, 6.28 * q.x), along), skin, tint * shade))
            }
            if j > 0 { for k in 0..<sides { index += [before[k], before[k + 1], ring[k + 1], before[k], ring[k + 1], ring[k]] } }
            before = ring
        }
        if capped, let last = profile.last, last.x > 0.01 { disc(c + up * last.y, last.x, skin, tint * 0.9, sides: sides) }
    }

    func disc(_ c: V, _ r: Float, _ skin: DressingSkin, _ tint: V, sides: Int = 14, down: Bool = false, ao: Float = 1) {
        let n = down ? -up : up, s = P(dice.unit(), dice.unit())
        let mid = vertex(c, n, s, skin, tint, ao: ao)
        let rim = (0..<sides).map { k -> UInt32 in let t = Float(k) / Float(sides) * 2 * .pi; return vertex(c + V(sin(t), 0, cos(t)) * r, n, s + P(sin(t), cos(t)) * r, skin, tint, ao: ao) }
        for k in 0..<sides { let j = (k + 1) % sides; index += down ? [mid, rim[j], rim[k]] : [mid, rim[k], rim[j]] }
    }

    func sheet(_ nu: Int, _ nv: Int, _ skin: DressingSkin, _ tint: V, both: Bool = true, weave: Float = 1, _ loose: (Float, Float) -> Float = { _, _ in 0 }, _ body: (Float, Float) -> V) {
        for face in both ? [Float(1), -1] : [1] {
            var rows: [[UInt32]] = []
            for j in 0...nv {
                rows.append((0...nu).map { i in
                    let s = Float(i) / Float(nu), t = Float(j) / Float(nv), e: Float = 0.02
                    let p = body(s, t), dx = body(min(1, s + e), t) - body(max(0, s - e), t), dy = body(s, min(1, t + e)) - body(s, max(0, t - e))
                    var n = simd_cross(dx, dy)
                    n = simd_length(n) > 1e-9 ? simd_normalize(n) * face : up
                    let size = P(simd_length(body(1, 0.5) - body(0, 0.5)), simd_length(body(0.5, 1) - body(0.5, 0)))
                    return vertex(p + n * 0.004, n, P(s, t) * size * weave, skin, tint, loose: loose(s, t))
                })
            }
            for j in 0..<nv { for i in 0..<nu {
                let a = rows[j][i], b = rows[j][i + 1], c = rows[j + 1][i + 1], d = rows[j + 1][i]
                index += face > 0 ? [a, b, c, a, c, d] : [a, c, b, a, d, c]
            } }
        }
    }

    func rock(_ c: V, _ r: V, _ skin: DressingSkin = .stone, _ tint: V, rough: Float = 0.2) {
        let rings = 4, sides = 7
        var rows: [[UInt32]] = [], seeds = (0..<40).map { _ in dice.span(1 - rough, 1 + rough) }
        seeds.append(1)
        func spot(_ j: Int, _ i: Int) -> V {
            let a = Float(j) / Float(rings) * .pi, b = Float(i % sides) / Float(sides) * 2 * .pi
            return V(sin(a) * sin(b), -cos(a), sin(a) * cos(b)) * seeds[(j * sides + i % sides) % 40]
        }
        for j in 0...rings {
            rows.append((0...sides).map { i in
                let p = spot(j == 0 || j == rings ? j : j, j == 0 || j == rings ? 0 : i)
                return vertex(c + p * r, simd_normalize(p / r), P(Float(i) / Float(sides) * r.x * 5, Float(j) / Float(rings) * r.y * 3), skin, tint, ao: 0.55 + 0.45 * Float(j) / Float(rings))
            })
        }
        for j in 0..<rings { for i in 0..<sides {
            index += [rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j][i], rows[j + 1][i + 1], rows[j + 1][i]]
        } }
    }
}

private let pine = V(1.25, 1.12, 0.92), dark = V(0.62, 0.58, 0.55), grey = V(1.02, 1.06, 1.08), rust = V(0.55, 0.50, 0.46), linen = V(0.52, 0.48, 0.40), sacking = V(0.34, 0.26, 0.17)

private extension DressingCarver {
    func barrel(_ x: Float, _ z: Float, _ h: Float = 0.92, y: Float = 0, open: Bool = false) {
        at(x, y, z, yaw: dice.span(0, 6)) {
            let r = h * 0.33
            prop(h * 0.6, V(0, h / 2, 0)) {
                lathe(.zero, [P(r * 0.84, 0), P(r * 0.95, h * 0.2), P(r, h * 0.5), P(r * 0.95, h * 0.8), P(r * 0.84, h)], .oak, V(1.05, 0.92, 0.8) * dice.span(0.75, 1.15), sides: 14, capped: false, stave: true)
                if open { disc(up * h * 0.9, r * 0.84, .water, V(0.5, 0.5, 0.5)) } else { disc(up * h * 0.95, r * 0.84, .oak, V(0.8, 0.75, 0.7)) }
            }
            prop(0.12, V(0, h / 2, 0)) {
                for t: Float in [0.09, 0.27, 0.73, 0.91] {
                    let b = r * (0.84 + 0.16 * sin(t * .pi)) + 0.005
                    lathe(up * (t * h - 0.02), [P(b, 0), P(b + 0.004, 0.02), P(b, 0.04)], .iron, rust, sides: 14, capped: false)
                }
            }
        }
    }

    func crate(_ x: Float, _ z: Float, _ s: V, y: Float = 0, yaw: Float = 0) {
        at(x, y, z, yaw: yaw) {
            prop(s.y, V(0, s.y / 2, 0)) { block(V(0, s.y / 2, 0), s - V(0.03, 0.02, 0.03), .oak, pine * dice.span(0.7, 1), low: 0.7) }
            prop(0.14, V(0, s.y / 2, 0)) {
                for k: Float in [-1, 1] {
                    for m: Float in [-1, 1] { beam(V(k * s.x / 2, 0, m * s.z / 2), V(k * s.x / 2, s.y, m * s.z / 2), 0.05, 0.05, .oak, pine * 0.85) }
                    for y in [0.03, s.y - 0.03] { beam(V(-s.x / 2, y, k * s.z / 2), V(s.x / 2, y, k * s.z / 2), 0.05, 0.05, .oak, pine * 0.8) }
                }
            }
        }
    }

    func sack(_ x: Float, _ z: Float, y: Float = 0, flat: Bool = false, yaw: Float = 0) {
        let s = dice.span(0.85, 1.15), lean = dice.span(-0.12, 0.12)
        at(x, y, z, yaw: yaw, pitch: flat ? .pi / 2 : lean, roll: lean, scale: s) {
            prop(0.45, V(0, 0.25, 0)) {
                sheet(14, 10, .cloth, sacking * 0.62 * dice.span(0.75, 1.2), both: false) { s, t in
                    let a = s * 2 * Float.pi, fat = t < 0.18 ? mix(0.17, 0.245, ramp(0, 0.18, t)) : t < 0.86 ? mix(0.245, 0.05, ramp(0.42, 0.88, t)) : mix(0.05, 0.1, (t - 0.86) / 0.14)
                    let dent = 1 + 0.10 * sin(a * 3 + t * 5) * (1 - t) + 0.13 * sin(a * 8 + lean * 40) * ramp(0.45, 0.85, t)
                    return V(sin(a) * fat * dent, t * 0.56, cos(a) * fat * 0.74 * dent)
                }
            }
        }
    }

    func bucket(_ x: Float, _ y: Float, _ z: Float, full: Bool = true) {
        at(x, y, z, yaw: dice.span(0, 6)) {
            prop(0.2, V(0, 0.15, 0)) {
                lathe(.zero, [P(0.11, 0), P(0.15, 0.29), P(0.135, 0.29), P(0.125, 0.2)], .oak, dark * 1.3, sides: 12, capped: false, stave: true)
                disc(up * 0.21, 0.125, full ? .water : .oak, V(0.5, 0.5, 0.5))
                tube((0...6).map { let a = Float($0) / 6 * .pi; return V(cos(a) * 0.15, 0.27 + sin(a) * 0.17, 0) }, 0.006, .iron, rust, sides: 4)
            }
        }
    }

    func basket(_ x: Float, _ z: Float, _ r: Float, _ h: Float, y: Float = 0, fill: DressingSkin? = .earth) {
        at(x, y, z, yaw: dice.span(0, 6)) {
            prop(h * 0.7, V(0, h / 2, 0)) {
                lathe(.zero, [P(r * 0.92, 0), P(r, h * 0.5), P(r * 0.97, h)], .straw, V(0.55, 0.42, 0.28), sides: 14, capped: false)
                if let fill {
                    let lift = (0..<16).map { _ in dice.span(-0.05, 0.08) }
                    sheet(8, 3, fill, V(1, 1, 1), both: false) { s, t in
                        let a = s * 2 * .pi, k = Int(s * 7.99) % 8
                        return V(sin(a) * r * (1 - t), h * 0.93 + t * r * 0.35 + lift[k] * (1 - t) * t * 4, cos(a) * r * (1 - t))
                    }
                }
            }
            prop(0.1, V(0, h / 2, 0)) {
                for k in 0..<11 {
                    let a = Float(k) / 11 * 2 * .pi, d = V(sin(a), 0, cos(a)) * (r + 0.012)
                    tube([d * 0.93, d + up * h * 0.5, d * 0.97 + up * (h + dice.span(0.05, 0.16))], 0.014, .oak, dark, sides: 4, ends: false)
                }
                let rows = Int(h / 0.075)
                for j in 0..<rows {
                    let y = (Float(j) + 0.5) / Float(rows) * h
                    tube((0...22).map { k in let a = Float(k) / 22 * 2 * .pi, w = r + 0.012 * ((k + j) % 2 == 0 ? 1.6 : -0.6); return V(sin(a) * w, y, cos(a) * w) }, 0.02, .straw, V(0.55, 0.4, 0.26) * dice.span(0.7, 1.2), sides: 4, ends: false)
                }
            }
        }
    }

    func stones(_ x: Float, _ z: Float, _ base: Int = 3, r: Float = 0.17, y: Float = 0) {
        at(x, y, z, yaw: dice.span(0, 1)) {
            for layer in 0..<base { for i in 0..<(base - layer) { for j in 0..<(base - layer) {
                let o = Float(base - layer - 1) * 0.5, d = r * 2.02
                let p = V((Float(i) - o) * d, r + Float(layer) * d * 0.72, (Float(j) - o) * d) + V(dice.span(-0.02, 0.02), 0, dice.span(-0.02, 0.02))
                prop(r * 1.6, p) { rock(p, V(repeating: r) * dice.span(0.86, 1.06), .stone, V(0.8, 0.79, 0.76) * dice.span(0.7, 1.1), rough: 0.08) }
            } } }
        }
    }

    func arrows(_ x: Float, _ z: Float, y: Float = 0) {
        barrel(x, z, 0.72, y: y, open: false)
        at(x, y, z) {
            for _ in 0..<26 {
                let a = dice.span(0, 6.28), r = sqrt(dice.unit()) * 0.17, lean = V(dice.span(-0.07, 0.07), 0, dice.span(-0.07, 0.07))
                let p = V(sin(a) * r, 0.3, cos(a) * r), q = p + up * dice.span(0.66, 0.74) + lean
                prop(0.07, q) {
                    beam(p, q, 0.011, 0.011, .oak, pine * 1.2)
                    let d = simd_normalize(q - p), s = simd_normalize(simd_cross(d, V(sin(a), 0, cos(a)))) * 0.028
                    let u = q - d * 0.03, l = q - d * 0.17
                    for k in 0..<2 {
                        let w = k == 0 ? s : simd_cross(d, s)
                        quad([l - w, l + w, u + w * 0.8, u - w * 0.8], simd_normalize(simd_cross(w, d)), [P(0, 0), P(0.05, 0), P(0.05, 0.14), P(0, 0.14)], .plaster, V(0.62, 0.58, 0.5))
                        quad([l + w, l - w, u - w * 0.8, u + w * 0.8], -simd_normalize(simd_cross(w, d)), [P(0, 0), P(0.05, 0), P(0.05, 0.14), P(0, 0.14)], .plaster, V(0.62, 0.58, 0.5))
                    }
                }
            }
        }
    }

    func spears(_ w: Float, _ count: Int) {
        prop(0.25, V(0, 0.8, 0)) {
            for s: Float in [-1, 1] { beam(V(s * w / 2, 0, 0.1), V(s * w / 2, 1.25, -0.12), 0.08, 0.08, .oak, dark) }
            beam(V(-w / 2 - 0.08, 1.15, -0.09), V(w / 2 + 0.08, 1.15, -0.09), 0.07, 0.06, .oak, dark)
            beam(V(-w / 2 - 0.08, 0.3, 0.05), V(w / 2 + 0.08, 0.3, 0.05), 0.07, 0.06, .oak, dark)
        }
        for i in 0..<count {
            let x = (Float(i) + 0.5) / Float(count) * w - w / 2 + dice.span(-0.03, 0.03), h = dice.span(2.0, 2.35)
            let a = V(x, 0.02, 0.24), b = V(x + dice.span(-0.06, 0.06), h, -0.24)
            prop(0.14, V(x, 1.1, 0)) {
                tube([a, b], 0.016, .oak, pine * dice.span(0.7, 1), sides: 5)
                let d = simd_normalize(b - a)
                tube([b, b + d * 0.09, b + d * 0.27], 0.028, .iron, V(1.1, 1.1, 1.1), sides: 4, taper: 0.05)
            }
        }
    }

    func wheel(_ p: V, _ r: Float, yaw: Float = 0, lean: Float = 0) {
        at(p.x, p.y, p.z, yaw: yaw, roll: lean) {
            prop(r, .zero) {
                func ring(_ a: Float, _ b: Float, _ w: Float, _ skin: DressingSkin, _ tint: V) {
                    for (s, n) in [(b, Float(1)), (a, Float(-1))] {
                        var last: [UInt32] = []
                        for k in 0...20 {
                            let t = Float(k) / 20 * 2 * .pi, o = V(0, cos(t), sin(t))
                            let pair = [Float(-1), 1].map { vertex(o * s + V($0 * w / 2, 0, 0), o * n, P(0.14 + $0 * 0.04, t * r), skin, tint) }
                            if k > 0 { index += n > 0 ? [last[0], last[1], pair[1], last[0], pair[1], pair[0]] : [last[0], pair[1], last[1], last[0], pair[0], pair[1]] }
                            last = pair
                        }
                    }
                    for side: Float in [-1, 1] {
                        var last: [UInt32] = []
                        for k in 0...20 {
                            let t = Float(k) / 20 * 2 * .pi, o = V(0, cos(t), sin(t))
                            let pair = [a, b].map { vertex(o * $0 + V(side * w / 2, 0, 0), V(side, 0, 0), P(0.14 + ($0 - a), t * r), skin, tint) }
                            if k > 0 { index += side > 0 ? [last[0], last[1], pair[1], last[0], pair[1], pair[0]] : [last[0], pair[1], last[1], last[0], pair[0], pair[1]] }
                            last = pair
                        }
                    }
                }
                ring(r * 0.86, r * 0.98, 0.07, .oak, dark)
                ring(r * 0.98, r, 0.055, .iron, rust)
                at(0, 0, 0, roll: .pi / 2) { lathe(V(0, -0.12, 0), [P(0.06, 0), P(0.09, 0.06), P(0.09, 0.18), P(0.06, 0.24)], .oak, dark, sides: 10) }
                for k in 0..<10 { let t = Float(k) / 10 * 2 * .pi, o = V(0, cos(t), sin(t)); beam(o * 0.07, o * r * 0.87, 0.045, 0.035, .oak, dark * 1.2, lift: V(1, 0, 0)) }
            }
        }
    }

    func cart(loaded: Int = 0) {
        let deck: Float = 0.72, tilt: Float = 0.12
        at(0, 0, 0, pitch: tilt) {
            for s: Float in [-1, 1] {
                wheel(V(s * 0.74, 0.62, 0), 0.6)
                prop(0.6, V(0, deck, 0.4)) { beam(V(s * 0.42, deck - 0.05, -1.1), V(s * 0.36, deck - 0.06, 2.35), 0.09, 0.1, .oak, dark) }
                boarding(V(s * 0.55, deck + 0.06, -1.05), V(0, 0, 2.1), V(0, 0.42, 0), 2.1 / 3, 0.028, tint: grey * 0.9)
            }
            prop(0.4, V(0, 0.62, 0)) { beam(V(-0.76, 0.62, 0), V(0.76, 0.62, 0), 0.1, 0.1, .oak, dark) }
            boarding(V(-0.54, deck, 1.05), V(0, 0, -2.1), V(1.08, 0, 0), 0.23, 0.03, tint: grey)
            boarding(V(-0.55, deck + 0.05, -1.06), V(1.1, 0, 0), V(0, 0.4, 0), 0.22, 0.028, tint: grey * 0.9)
            if loaded == 1 { for i in 0..<7 { sack(Float(i % 3) * 0.32 - 0.32, Float(i / 3) * 0.55 - 0.6, y: deck + 0.02 + (i == 6 ? 0.3 : 0), flat: i == 6, yaw: dice.span(0, 6)) } }
            if loaded == 2 { heap(V(0, deck + 0.02, 0), V(0.52, 0.75, 1.0), .straw, V(0.9, 0.74, 0.42)) }
            if loaded == 3 { for i in 0..<3 { barrel(0, Float(i) * 0.66 - 0.66, 0.86, y: deck + 0.02) } }
        }
        prop(0.3, V(0, 0.2, 2.0)) { beam(V(0, 0, 1.8), V(0, 0.46, 1.75), 0.07, 0.07, .oak, dark) }
    }

    func heap(_ c: V, _ r: V, _ skin: DressingSkin, _ tint: V) {
        prop(r.y, c + up * r.y * 0.4) {
            let bumps = (0..<24).map { _ in dice.span(0.86, 1.12) }
            sheet(28, 10, skin, tint, both: false) { s, t in
                let a = s * 2 * .pi, f = s * 12, i = Int(f) % 12, b = mix(bumps[i], bumps[(i + 1) % 12], f - Float(Int(f)))
                let w = pow(1 - t, 0.85) * b * (1 + 0.09 * sin(a * 5 + t * 9) + 0.07 * sin(a * 9 - t * 17)), h = 1 + 0.07 * sin(a * 7 + t * 13) * (1 - t)
                return c + V(sin(a) * r.x * w, r.y * (1 - pow(1 - t, 1.3)) * (0.9 + 0.1 * b) * h, cos(a) * r.z * w)
            }
        }
        if skin == .straw || skin == .earth {
            prop(0.12, c + up * r.y * 0.4) {
                for _ in 0..<60 {
                    let a = dice.span(0, 6.28), t = dice.unit(), w = pow(1 - t, 0.85)
                    let p = c + V(sin(a) * r.x * w, r.y * (1 - pow(1 - t, 1.3)), cos(a) * r.z * w), d = V(dice.span(-1, 1), dice.span(-0.3, 0.7), dice.span(-1, 1)) * 0.16
                    beam(p - d * 0.4, p + d, 0.012, 0.004, .straw, skin == .earth ? V(0.8, 0.66, 0.42) : tint * 1.2)
                }
            }
        }
    }

    func firewood(_ w: Float, _ h: Float) {
        let r: Float = 0.07, rows = Int(h / (r * 1.8))
        prop(0.9, V(0, h / 2, 0), hard: -1) { block(V(0, h / 2, 0), V(w, h, 0.5), .oak, V(0.8, 0.68, 0.52), ao: 0.7) }
        prop(0.14, V(0, h / 2, 0), hard: 1) {
            for j in 0..<rows { for i in 0..<Int(w / (r * 2)) {
                let x = -w / 2 + r + Float(i) * r * 2 + (j % 2 == 0 ? 0 : r), q = r * dice.span(0.78, 1.12), z = dice.span(-0.04, 0.04)
                if x > w / 2 { continue }
                tube([V(x, r + Float(j) * r * 1.8, -0.25 + z), V(x, r + Float(j) * r * 1.8, 0.25 + z)], q, .oak, V(1.0, 0.82, 0.62) * dice.span(0.6, 1.25), sides: 6)
            } }
        }
        prop(0.3, V(0, h / 2, 0)) { for s: Float in [-1, 1] { beam(V(s * (w / 2 + 0.06), 0, 0.12), V(s * (w / 2 + 0.06), h + 0.25, 0.12), 0.08, 0.08, .oak, dark) } }
    }

    func fire(_ p: V, _ power: Float, _ size: Float, real: Bool = false, bare: Bool = false) { flames.append(DressingFlame(at: world(p), power: power, size: size, real: real, bare: bare, owner: cell)) }

    func brazier(_ x: Float, _ z: Float, real: Bool = false) {
        at(x, 0, z, yaw: dice.span(0, 6)) {
            prop(0.5, V(0, 0.6, 0)) {
                for k in 0..<3 { let a = Float(k) / 3 * 2 * .pi, o = V(sin(a), 0, cos(a)); beam(o * 0.36, o * 0.2 + up * 0.78, 0.035, 0.035, .iron, rust, lift: o); beam(o * 0.27 + up * 0.35, V(sin(a + 2.09), 0, cos(a + 2.09)) * 0.27 + up * 0.35, 0.02, 0.025, .iron, rust) }
                lathe(up * 0.68, [P(0.16, 0), P(0.27, 0.12), P(0.34, 0.3), P(0.355, 0.31), P(0.31, 0.28)], .iron, rust * 0.8, sides: 12, capped: false)
                disc(up * 0.72, 0.17, .iron, rust * 0.5, down: true)
            }
            prop(0.2, V(0, 0.95, 0)) { for _ in 0..<14 { let a = dice.span(0, 6.28), r = dice.span(0, 0.24); rock(V(sin(a) * r, dice.span(0.88, 1.0), cos(a) * r), V(repeating: dice.span(0.05, 0.085)), .coal, V(1, 1, 1)) } }
            fire(V(0, 1.0, 0), 150, 0.62, real: real)
        }
    }

    func torch(_ y: Float) {
        prop(0.3, V(0, y, 0.2)) {
            beam(V(0, y - 0.35, 0), V(0, y - 0.35, 0.34), 0.035, 0.035, .iron, rust)
            beam(V(0, y - 0.62, 0.02), V(0, y - 0.37, 0.28), 0.03, 0.03, .iron, rust)
            block(V(0, y - 0.45, 0.012), V(0.12, 0.46, 0.02), .iron, rust)
            lathe(V(0, y - 0.36, 0.34), [P(0.05, 0), P(0.1, 0.1), P(0.13, 0.28)], .iron, rust * 0.8, sides: 8, capped: false)
            disc(V(0, y - 0.16, 0.34), 0.12, .coal, V(1, 1, 1), sides: 8)
        }
        fire(V(0, y - 0.12, 0.34), 60, 0.42)
    }

    func ladder(_ a: V, _ b: V, _ w: Float = 0.42) {
        let d = simd_normalize(b - a), side = simd_normalize(simd_cross(d, abs(d.x) > abs(d.z) ? V(0, 0, 1) : V(1, 0, 0))), n = Int(simd_length(b - a) / 0.3)
        prop(0.32, (a + b) * 0.5) {
            for s: Float in [-1, 1] { beam(a + side * s * w / 2, b + side * s * w / 2, 0.06, 0.05, .oak, grey) }
            for i in 1..<max(2, n) { let p = a + d * Float(i) * 0.3; beam(p - side * w * 0.56, p + side * w * 0.56, 0.038, 0.038, .oak, pine * 0.8) }
        }
    }

    func roof(_ a: V, _ across: V, _ slope: V, thatch: Bool = false, worn: Float = 0.03, proxy: Bool = true) {
        let w = simd_length(across), l = simd_length(slope), x = across / w, d = slope / l, n = simd_normalize(simd_cross(x, d)) * (simd_cross(x, d).y > 0 ? 1 : -1)
        let middle = a + across * 0.5 + slope * 0.5
        if thatch {
            let waves = dice.span(0, 6)
            prop(1.2, middle) {
                func top(_ s: Float, _ t: Float) -> V { a + across * mix(-0.02, 1.02, s) + slope * mix(0, 1.06, t) + n * (0.2 + 0.035 * sin(s * w * 3 + waves) + 0.03 * sin(t * 7 + s * 11)) - up * 0.05 * sin(s * .pi) * w * 0.15 }
                let flip = simd_dot(simd_cross(across, slope), n) < 0
                sheet(12, 7, .straw, V(0.62, 0.52, 0.34), both: false) { s, t in top(flip ? 1 - s : s, t) }
                sheet(12, 1, .straw, V(0.42, 0.34, 0.2), both: true) { s, t in top(s, 1) - n * 0.24 * t - up * 0.03 * sin(s * 40) }
                for e: Float in [0, 1] { sheet(1, 6, .straw, V(0.42, 0.34, 0.2), both: true) { s, t in top(e, t) - n * 0.24 * s } }
                sheet(4, 4, .straw, V(0.2, 0.16, 0.1), both: true) { s, t in top(s, t) - n * 0.23 }
            }
            prop(0.12, middle, hard: 1) {
                for _ in 0..<Int(w * 22) {
                    let p = a + across * dice.unit() + slope * dice.span(1.0, 1.06) + n * dice.span(0.0, 0.2)
                    beam(p - d * 0.12, p + d * dice.span(0.06, 0.2) - up * dice.span(0, 0.08), 0.014, 0.005, .straw, V(0.7, 0.58, 0.36) * dice.span(0.6, 1.3))
                }
            }
            return
        }
        let rows = max(2, Int(l / 0.24)), columns = max(2, Int(w / 0.17)), lie = l / Float(rows)
        prop(0.3, middle, hard: 1) {
            for j in 0..<rows {
                for i in 0..<columns {
                    if dice.chance(worn) { continue }
                    let u = (Float(i) + (j % 2 == 0 ? 0.25 : 0.75)) / Float(columns) + dice.span(-0.01, 0.01)
                    if u > 1 { continue }
                    let c = a + across * u + d * (Float(j) * lie) + n * 0.03, wide = 0.076 * dice.span(0.8, 1.12), tail = lie * 1.45 + dice.span(-0.03, 0.03), lift = n * dice.span(0.022, 0.05)
                    let p = [c - x * wide, c - x * wide + d * tail + lift, c + x * wide + d * tail + lift, c + x * wide], s = dice.unit() * 2, k = 0.137 + Float(dice.pick(9)) * 0.2222
                    let shade = V(0.88, 0.92, 0.95) * dice.span(0.55, 1.2)
                    let good = simd_dot(simd_cross(p[1] - p[0], p[2] - p[0]), n) > 0
                    let uv = [P(k, s), P(k, s + tail), P(k + wide * 2, s + tail), P(k + wide * 2, s)]
                    quad(good ? p : p.reversed(), n, good ? uv : uv.reversed(), .oak, shade, ao: good ? [0.55, 1, 1, 0.55] : [0.55, 1, 1, 0.55])
                    let e = [p[1], p[2], p[2] - n * 0.02, p[1] - n * 0.02], out = simd_dot(simd_cross(e[1] - e[0], e[2] - e[0]), d) > 0
                    quad(out ? e : e.reversed(), d, [P(k, s), P(k + 0.15, s), P(k + 0.15, s + 0.02), P(k, s + 0.02)], .oak, shade * 0.6)
                }
            }
        }
        prop(max(1, l), middle) {
            let o = a + n * 0.012, p = [o, o + across, o + across + slope, o + slope], good = simd_dot(simd_cross(across, slope), n) > 0
            let uv = [P(0, 0), P(0, w), P(l, w), P(l, 0)]
            quad(good ? p : p.reversed(), n, good ? uv : uv.reversed(), .oak, V(0.72, 0.75, 0.78))
            let q = p.map { $0 - n * 0.04 }
            quad(good ? q.reversed() : q, -n, good ? uv.reversed() : uv, .oak, V(0.6, 0.55, 0.5), ao: [0.6, 0.6, 0.6, 0.6])
        }
        prop(0.35, middle) { for e in [a, a + across] { beam(e - n * 0.05 - d * 0.05, e - n * 0.05 + slope + d * 0.12, 0.05, 0.13, .oak, dark, lift: n) } }
    }

    func leanTo(_ w: Float, _ d: Float, _ h: Float, thatch: Bool = false, gutter: Bool = true) {
        let rise = d * 0.42, bays = max(1, Int((w / 2.4).rounded()))
        for i in 0...bays {
            let x = -w / 2 + w * Float(i) / Float(bays)
            prop(0.7, V(x, h / 2, d / 2)) {
                beam(V(x, 0.12, d / 2 - 0.1), V(x, h, d / 2 - 0.1), 0.15, 0.15, .oak, grey * 0.85, foul: 0.55)
                block(V(x, 0.06, d / 2 - 0.1), V(0.34, 0.2, 0.34), .stone, V(0.8, 0.8, 0.78))
                beam(V(x, h - 0.02, d / 2 + 0.25), V(x, h + rise - 0.02, -d / 2), 0.1, 0.12, .oak, dark)
            }
            for s: Float in [-1, 1] where abs(x + s * 0.5) <= w / 2 { prop(0.3, V(x, h - 0.3, d / 2 - 0.1)) { beam(V(x, h - 0.55, d / 2 - 0.1), V(x + s * 0.5, h - 0.08, d / 2 - 0.1), 0.09, 0.08, .oak, grey * 0.8) } }
        }
        prop(0.7, V(0, h, d / 2)) { beam(V(-w / 2 - 0.15, h - 0.03, d / 2 - 0.1), V(w / 2 + 0.15, h - 0.03, d / 2 - 0.1), 0.14, 0.17, .oak, grey * 0.85); beam(V(-w / 2, h + rise - 0.12, -d / 2 + 0.07), V(w / 2, h + rise - 0.12, -d / 2 + 0.07), 0.12, 0.14, .oak, dark) }
        roof(V(-w / 2 - 0.2, h + rise + 0.07, -d / 2), V(w + 0.4, 0, 0), V(0, -rise - 0.16, d + 0.4), thatch: thatch)
        if gutter && !thatch { launder(V(-w / 2 - 0.2, h - 0.12, d / 2 + 0.45), V(w / 2 + 0.1, h - 0.2, d / 2 + 0.45)); stream(V(w / 2 + 0.16, h - 0.2, d / 2 + 0.45), V(0.4, 0, 0.1), h - 0.25, 0.05) }
        contact(V(0, 0.02, 0), P(w / 2 + 0.2, d / 2 + 0.2), 0.5)
    }

    func launder(_ a: V, _ b: V) {
        prop(0.25, (a + b) * 0.5) {
            for s: Float in [-1, 1] { let o = simd_normalize(simd_cross(b - a, up)) * s; beam(a + o * 0.045, b + o * 0.045, 0.03, 0.12, .oak, dark * 0.9, lift: simd_normalize(up + o * 0.6)) }
            beam(a - up * 0.05, b - up * 0.05, 0.08, 0.025, .oak, dark * 0.7)
        }
    }

    func stream(_ p: V, _ out: V, _ fall: Float, _ wide: Float) {
        let q = frame * SIMD4(out, 0)
        streams.append((world(p), V(q.x, q.y, q.z), fall, wide, cell))
    }

    func contact(_ p: V, _ r: P, _ power: Float, kind: Float = 0) {
        let n: Float = 0.028
        decal([V(p.x - r.x, p.y + n, p.z + r.y), V(p.x + r.x, p.y + n, p.z + r.y), V(p.x + r.x, p.y + n, p.z - r.y), V(p.x - r.x, p.y + n, p.z - r.y)], kind, power)
    }

    func decal(_ p: [V], _ kind: Float, _ power: Float, uv: [P] = [P(-1, 1), P(1, 1), P(1, -1), P(-1, -1)]) { marks[cell, default: []].append((p.map(world), uv, kind, power)) }

    func hanging(_ top: V, _ w: Float, _ l: Float, _ tint: V, loose: Float = 0.3, stripes: V? = nil, swallow: Bool = false) {
        let phase = dice.span(0, 6)
        func shape(_ a: Float, _ b: Float) -> V {
            let x = (a - 0.5) * w * (1 - 0.06 * b), fold = 0.05 * sin(a * 11 + phase) * (0.35 + b) + 0.03 * sin(a * 23 + b * 3)
            let tail = swallow ? abs(a - 0.5) * 0.28 * w : 0.04 * sin(a * 17 + phase)
            return top + V(x, -b * (l + tail), 0.03 + fold * min(1, w))
        }
        prop(min(w, 1.2), top - up * l / 2) {
            if let stripes {
                for (a, b, c) in [(Float(0), Float(0.18), stripes), (0.18, 0.82, tint), (0.82, 1, stripes)] { sheet(b - a > 0.3 ? 5 : 2, 10, .cloth, c, weave: 1, { _, t in t * t * loose }) { s, t in shape(mix(a, b, s), t) } }
            } else { sheet(7, 9, .cloth, tint, weave: 1, { _, t in t * t * loose }) { s, t in shape(s, t) } }
        }
    }

    func awning(_ w: Float, _ d: Float, _ h: Float, _ tint: V) {
        let corner = [V(-w / 2, h * 0.86, d / 2), V(w / 2, h * 0.82, d / 2), V(w / 2, h, -d / 2), V(-w / 2, h * 1.04, -d / 2)]
        for (i, c) in corner.enumerated() {
            let foot = V(c.x * 1.02, 0, c.z * 1.02)
            prop(0.35, V(c.x, h / 2, c.z)) { tube([foot, c + up * 0.1], 0.045, .oak, grey * dice.span(0.8, 1.1), sides: 6) }
            if i < 2 { rope(c, V(c.x * 1.28, 0.02, c.z + 0.85)); prop(0.12, V(c.x * 1.28, 0.1, c.z + 0.85)) { beam(V(c.x * 1.28, -0.05, c.z + 0.88), V(c.x * 1.3, 0.24, c.z + 0.8), 0.04, 0.04, .oak, dark) } }
        }
        let fold = dice.span(0, 6)
        prop(1.2, V(0, h, 0)) {
            sheet(14, 10, .cloth, tint, { s, t in 0.12 * sin(s * .pi) * sin(t * .pi) + 0.02 }) { s, t in
                let p = mix(mix(corner[0], corner[1], s), mix(corner[3], corner[2], s), t)
                return p - up * (0.3 * sin(s * .pi) * sin(t * .pi) + 0.03 * sin(s * 19 + fold) * sin(t * .pi) + 0.025 * sin((s + t) * 13))
            }
            sheet(14, 2, .cloth, tint * 0.8, { _, t in t * 0.35 }) { s, t in mix(corner[0], corner[1], s) - up * (0.3 * t * (1 + 0.12 * sin(s * 25))) + V(0, 0, 0.01) }
        }
    }

    func bench(_ w: Float, _ h: Float = 0.46, _ d: Float = 0.32) {
        prop(0.4, V(0, h, 0)) {
            beam(V(-w / 2, h, 0), V(w / 2, h, 0), d, 0.06, .oak, pine * 0.8)
            for s: Float in [-1, 1] { for t: Float in [-1, 1] { beam(V(s * (w / 2 - 0.12), 0, t * d * 0.45), V(s * (w / 2 - 0.18), h - 0.03, t * d * 0.25), 0.06, 0.06, .oak, dark) } }
        }
    }

    func pallet(_ x: Float, _ z: Float, yaw: Float) {
        at(x, 0, z, yaw: yaw) {
            prop(0.4, V(0, 0.2, 0)) {
                for s: Float in [-1, 1] { beam(V(s * 0.36, 0.22, -1.05), V(s * 0.36, 0.22, 1.05), 0.07, 0.07, .oak, dark); for e: Float in [-1, 1] { beam(V(s * 0.36, 0, e * 0.85), V(s * 0.36, 0.22, e * 0.85), 0.07, 0.07, .oak, dark) } }
                sheet(6, 10, .straw, V(0.75, 0.62, 0.4), both: false) { s, t in V((s - 0.5) * 0.74, 0.26 + 0.07 * sin(s * .pi) + 0.02 * sin(t * 30 + s * 9), (0.5 - t) * 1.95) }
                sheet(8, 9, .cloth, linen * dice.span(0.55, 0.95), both: true) { s, t in
                    let x = (s - 0.5) * 1.0, drop = max(0, abs(x) - 0.38) * 1.2
                    return V(x - (abs(x) > 0.38 ? sign(x) * drop * 0.6 : 0), 0.37 + 0.05 * sin(s * .pi) - drop + 0.02 * sin(t * 17 + s * 12), (0.36 - t) * 1.25)
                }
            }
        }
    }

    func stair(_ rise: Float, _ run: Float, _ w: Float, landing: Float) {
        let n = max(2, Int(rise / 0.2))
        prop(0.7, V(run / 2, rise / 2, 0)) { for z in [-w / 2 + 0.05, w / 2 - 0.05] { beam(V(0, 0.02, z), V(run, rise - 0.06, z), 0.07, 0.24, .oak, grey * 0.85) } }
        prop(0.3, V(run / 2, rise / 2, 0)) {
            for i in 0..<n { let t = (Float(i) + 0.6) / Float(n); beam(V(run * t, rise * t, -w / 2), V(run * t, rise * t, w / 2), 0.27, 0.05, .oak, grey * dice.span(0.9, 1.2), lift: up) }
            for i in 0...3 { let t = Float(i) / 3; beam(V(run * t, rise * t, w / 2), V(run * t, rise * t + 1, w / 2), 0.08, 0.08, .oak, dark) }
            beam(V(0, 1, w / 2), V(run, rise + 1, w / 2), 0.07, 0.06, .oak, pine * 0.8)
            beam(V(0, 0.55, w / 2), V(run, rise + 0.55, w / 2), 0.05, 0.04, .oak, dark)
        }
        prop(0.7, V(run + landing / 2, rise, 0)) {
            for x in [run + 0.06, run + landing - 0.06] { for z in [-w / 2 + 0.06, w / 2 - 0.06] { beam(V(x, 0, z), V(x, rise - 0.05, z), 0.13, 0.13, .oak, grey * 0.8, foul: 0.6) } }
            beam(V(run, 0.3, w / 2 - 0.06), V(run + landing, rise - 0.2, w / 2 - 0.06), 0.09, 0.08, .oak, dark)
            beam(V(run, rise, w / 2 - 0.06), V(run, rise + 1.0, w / 2 - 0.06), 0.08, 0.08, .oak, dark)
            beam(V(run + landing - 0.06, rise, w / 2 - 0.06), V(run + landing - 0.06, rise + 1, w / 2 - 0.06), 0.08, 0.08, .oak, dark)
            beam(V(run, rise + 1, w / 2 - 0.06), V(run + landing, rise + 1, w / 2 - 0.06), 0.07, 0.06, .oak, pine * 0.8)
        }
        boarding(V(run, rise, w / 2), V(landing, 0, 0), V(0, 0, -w), 0.2, 0.05, tint: grey)
        contact(V(run / 2 + landing / 2, 0.02, 0), P((run + landing) / 2 + 0.2, w / 2 + 0.2), 0.45)
    }

    func door(_ w: Float, _ h: Float, steps: Int = 2, lamp: Bool = true) {
        prop(0.8, V(0, h / 2, 0)) {
            for s: Float in [-1, 1] {
                var y: Float = 0
                var k = 0
                while y < h - 0.05 { let t = min(dice.span(0.26, 0.42), h - y), wide: Float = k % 2 == 0 ? 0.36 : 0.25; block(V(s * (w / 2 + wide / 2), y + t / 2, 0.07), V(wide - 0.012, t - 0.012, 0.26), .stone, V(1.12, 1.08, 1.0) * dice.span(0.75, 1.05)); y += t; k += 1 }
            }
            beam(V(-w / 2 - 0.34, h + 0.16, 0.08), V(w / 2 + 0.34, h + 0.16, 0.08), 0.3, 0.33, .stone, V(1.05, 1.02, 0.95))
            block(V(0, h / 2, -0.02), V(w, h, 0.05), .iron, V(0.05, 0.05, 0.05))
        }
        let n = Int((w / 0.19).rounded())
        prop(0.7, V(0, h / 2, 0.05)) { for i in 0..<n { let x = -w / 2 + (Float(i) + 0.5) * w / Float(n); board(V(x, 0.03, 0.05), V(x, h - 0.02, 0.05), w / Float(n) - 0.007, 0.05, V(0, 0, 1), V(0.86, 0.8, 0.74)) } }
        prop(0.16, V(0, h / 2, 0.1)) {
            for y in [h * 0.2, h * 0.8] { beam(V(-w / 2 + 0.02, y, 0.085), V(w / 2 - 0.12, y, 0.085), 0.075, 0.014, .iron, rust, lift: V(0, 0, 1)); for i in 0..<5 { block(V(-w / 2 + 0.1 + Float(i) * (w - 0.3) / 4, y, 0.098), V(0.028, 0.028, 0.018), .iron, rust * 1.5) } }
            tube((0...10).map { let a = Float($0) / 10 * 2 * .pi; return V(w / 2 - 0.16 + sin(a) * 0.075, h * 0.47 + cos(a) * 0.075, 0.1) }, 0.011, .iron, V(0.9, 0.88, 0.85), sides: 5, ends: false)
            block(V(w / 2 - 0.16, h * 0.55, 0.085), V(0.1, 0.13, 0.015), .iron, rust)
        }
        for i in 0..<steps {
            let y = -Float(i) * 0.17, z = 0.3 + Float(i) * 0.32
            prop(0.5, V(0, y, z)) {
                sheet(9, 3, .stone, V(1.0, 0.98, 0.93) * dice.span(0.8, 1), both: false) { s, t in
                    let wear = 0.045 * exp(-pow((s - 0.47) * 4.4, 2)), x = (s - 0.5) * (w + 0.7)
                    return t < 0.5 ? V(x, mix(y - 0.25, y - wear, t * 2), z + 0.2) : V(x, y - wear * mix(1, 0.4, t * 2 - 1), mix(z + 0.2, z - 0.24, t * 2 - 1))
                }
                for s: Float in [-1, 1] { let x = s * (w + 0.7) / 2, p = [V(x, y - 0.25, z + 0.2), V(x, y - 0.25, z - 0.24), V(x, y, z - 0.24), V(x, y, z + 0.2)]; quad(s > 0 ? p : p.reversed(), V(s, 0, 0), [P(0, 0), P(0.4, 0), P(0.4, 0.2), P(0, 0.2)], .stone, V(0.9, 0.9, 0.86)) }
            }
        }
        if lamp { at(w / 2 + 0.75, 0, 0) { torch(h - 0.05) } }
    }

    func forge() {
        prop(0.9, V(0, 0.5, 0)) {
            for j in 0..<4 { for i in 0..<4 { block(V(-0.6 + Float(i) * 0.4 + (j % 2 == 0 ? 0 : 0.03), 0.1 + Float(j) * 0.2, 0), V(0.385, 0.188, 1.0 + dice.span(-0.03, 0.03)), .stone, V(0.62, 0.58, 0.54) * dice.span(0.75, 1.15)) } }
            block(V(0, 1.75, -0.32), V(1.5, 0.12, 0.85), .stone, V(0.5, 0.47, 0.45))
            for k in 0..<5 { block(V(0, 1.95 + Float(k) * 0.33, -0.36), V(1.3 - Float(k) * 0.17, 0.33, 0.76 - Float(k) * 0.05), .stone, V(0.42, 0.4, 0.38) * dice.span(0.8, 1.1)) }
            for s: Float in [-1, 1] { block(V(s * 0.66, 1.25, -0.4), V(0.16, 0.92, 0.3), .stone, V(0.5, 0.47, 0.44)) }
        }
        prop(0.25, V(0, 0.85, 0)) { for _ in 0..<26 { rock(V(dice.span(-0.4, 0.4), 0.82 + dice.span(0, 0.07), dice.span(-0.25, 0.3)), V(repeating: dice.span(0.04, 0.08)), .coal, V(1, 1, 1)) } }
        fire(V(0, 0.88, 0.05), 230, 0.5, real: true)
        smokes.append((world(V(0, 3.7, -0.36)), 1.1))
        at(-1.35, 0, -0.1) {
            prop(0.5, V(0, 0.8, 0)) {
                sheet(5, 8, .hide, V(1, 0.8, 0.62), both: true) { s, t in V((s - 0.5) * 0.75 * (0.35 + 0.65 * t), 0.85 + 0.16 * sin(t * 1.6) * (1 + 0.3 * sin(t * 24)), 0.5 - t * 1.15) }
                sheet(5, 8, .hide, V(0.8, 0.62, 0.5), both: true) { s, t in V((s - 0.5) * 0.75 * (0.35 + 0.65 * t), 0.72 - 0.05 * t, 0.5 - t * 1.15) }
                for s: Float in [-1, 1] { beam(V(s * 0.42, 0, -0.35), V(s * 0.42, 1.3, -0.35), 0.09, 0.09, .oak, dark) }
                beam(V(-0.46, 1.28, -0.35), V(0.46, 1.28, -0.35), 0.08, 0.08, .oak, dark)
                beam(V(0, 1.36, -0.75), V(0, 1.2, 0.75), 0.05, 0.05, .oak, pine)
            }
        }
    }

    func anvil() {
        prop(0.4, V(0, 0.5, 0)) {
            lathe(.zero, [P(0.27, 0), P(0.24, 0.5)], .oak, dark, sides: 9)
            block(V(0, 0.54, 0), V(0.34, 0.08, 0.2), .iron, V(0.8, 0.8, 0.8))
            block(V(0, 0.64, 0), V(0.18, 0.13, 0.12), .iron, V(0.8, 0.8, 0.8))
            block(V(0.02, 0.76, 0), V(0.46, 0.12, 0.13), .iron, V(1.5, 1.5, 1.5))
            tube([V(-0.2, 0.77, 0), V(-0.32, 0.78, 0), V(-0.45, 0.8, 0)], 0.055, .iron, V(1.3, 1.3, 1.3), sides: 7, taper: 0.15)
            beam(V(-0.05, 0.84, 0.02), V(0.3, 0.86, 0.06), 0.03, 0.03, .oak, pine)
            block(V(-0.08, 0.85, 0.015), V(0.06, 0.06, 0.13), .iron, V(1, 1, 1))
        }
    }

    func well() {
        prop(1, V(0, 0.4, 0)) {
            for j in 0..<4 { for k in 0..<12 {
                let a = (Float(k) + (j % 2 == 0 ? 0 : 0.5)) / 12 * 2 * .pi
                at(sin(a) * 0.82, 0.12 + Float(j) * 0.215, cos(a) * 0.82, yaw: a) { block(.zero, V(0.43, 0.205, 0.28 + dice.span(-0.02, 0.02)), .stone, V(0.95, 0.93, 0.88) * dice.span(0.68, 1.1)) }
            } }
            disc(up * 0.2, 0.72, .water, V(0.3, 0.3, 0.3))
        }
        prop(0.6, V(0, 1.4, 0)) {
            for s: Float in [-1, 1] { beam(V(s * 0.98, 0, 0), V(s * 0.98, 2.3, 0), 0.14, 0.14, .oak, grey * 0.85); beam(V(s * 0.98, 1.7, 0), V(s * 0.98, 2.28, 0.6), 0.08, 0.08, .oak, dark); beam(V(s * 0.98, 1.7, 0), V(s * 0.98, 2.28, -0.6), 0.08, 0.08, .oak, dark) }
            tube([V(-0.95, 1.35, 0), V(0.95, 1.35, 0)], 0.1, .oak, pine * 0.7, sides: 8)
            tube([V(1.05, 1.35, 0), V(1.2, 1.35, 0), V(1.2, 1.02, 0.05), V(1.4, 1.02, 0.05)], 0.018, .iron, rust, sides: 5)
        }
        prop(0.1, V(0, 1.35, 0)) { tube((0...40).map { let t = Float($0) / 40, a = t * 6 * 2 * Float.pi; return V(-0.22 + t * 0.4, 1.35 + cos(a) * 0.115, sin(a) * 0.115) }, 0.014, .rope, V(1, 0.9, 0.72), sides: 4) }
        rope(V(0.12, 1.25, 0.1), V(0.12, 1.12, 0.1)); bucket(0.12, 0.82, 0.1)
        for s: Float in [-1, 1] { roof(V(-1.25, 2.85, 0), V(2.5, 0, 0), V(0, -0.72, s * 0.95)) }
        contact(.zero, P(1.6, 1.6), 0.5); pools.append((world(V(0.8, 0.01, 1.3)), P(0.9, 0.6), 0.4))
    }

    func oven() {
        prop(1.2, V(0, 0.7, 0)) {
            for j in 0..<3 { for i in 0..<4 { block(V(-0.75 + Float(i) * 0.5, 0.13 + Float(j) * 0.24, 0), V(0.485, 0.23, 1.7), .stone, V(0.75, 0.71, 0.65) * dice.span(0.75, 1.1)) } }
            sheet(16, 7, .plaster, V(0.42, 0.33, 0.25), both: false) { s, t in let a = s * 2 * .pi, w = cos(t * 1.5); return V(sin(a) * 0.86 * w, 0.72 + 0.82 * sin(t * 1.57), cos(a) * 0.78 * w) }
            block(V(0, 0.98, 0.72), V(0.5, 0.4, 0.2), .iron, V(0.04, 0.035, 0.03))
        }
        prop(0.2, V(0, 0.85, 0.8)) { for i in -3...3 { rock(V(Float(i) * 0.07, 0.83, 0.82), V(repeating: 0.05), .coal, V(1, 1, 1)) } }
        fire(V(0, 0.95, 0.85), 130, 0.3, real: true, bare: true)
        smokes.append((world(V(0, 1.7, -0.3)), 1.3))
    }

    func cauldron(_ x: Float, _ z: Float) {
        at(x, 0, z) {
            prop(0.5, V(0, 0.8, 0)) { for k in 0..<3 { let a = Float(k) / 3 * 6.283 + 0.4; tube([V(sin(a) * 0.62, 0, cos(a) * 0.62), V(sin(a) * -0.04, 1.75, cos(a) * -0.04)], 0.03, .oak, dark, sides: 5) } }
            prop(0.4, V(0, 0.6, 0)) { lathe(up * 0.42, [P(0.1, 0), P(0.26, 0.08), P(0.31, 0.24), P(0.27, 0.38), P(0.3, 0.42)], .iron, V(0.35, 0.35, 0.36), sides: 14, capped: false); disc(up * 0.76, 0.27, .water, V(0.5, 0.42, 0.3)) }
            rope(V(0, 1.6, 0), V(0, 0.95, 0), chain: true)
            prop(0.2, V(0, 0.1, 0)) { for k in 0..<7 { let a = Float(k) * 0.9; beam(V(sin(a) * 0.42, 0.04, cos(a) * 0.42), V(sin(a) * 0.05, 0.13, cos(a) * 0.05), 0.07, 0.06, .oak, V(0.3, 0.26, 0.24)) }; for _ in 0..<8 { rock(V(dice.span(-0.16, 0.16), 0.06, dice.span(-0.16, 0.16)), V(repeating: 0.055), .coal, V(1, 1, 1)) } }
            fire(V(0, 0.1, 0), 90, 0.42)
            smokes.append((world(V(0, 1.3, 0)), 0.7))
        }
    }

    func trough(_ w: Float) {
        prop(0.6, V(0, 0.3, 0)) {
            for s: Float in [-1, 1] { beam(V(-w / 2, 0.38, s * 0.25), V(w / 2, 0.38, s * 0.25), 0.07, 0.34, .oak, dark, lift: up); beam(V(s * w / 2, 0.38, -0.24), V(s * w / 2, 0.38, 0.24), 0.07, 0.32, .oak, dark, lift: up); beam(V(s * w * 0.36, 0, -0.26), V(s * w * 0.36, 0.22, -0.26), 0.1, 0.5, .oak, dark, lift: V(0, 0, 1)) }
            quad([V(-w / 2, 0.47, 0.22), V(w / 2, 0.47, 0.22), V(w / 2, 0.47, -0.22), V(-w / 2, 0.47, -0.22)], up, [P(0, 0), P(w, 0), P(w, 0.5), P(0, 0.5)], .water, V(0.5, 0.5, 0.5))
        }
    }

    func crane(_ h: Float) {
        prop(1, V(0, h / 2, 0)) {
            beam(V(0, 0, 0), V(0, h, 0), 0.3, 0.3, .oak, grey * 0.85)
            for k in 0..<4 { let a = Float(k) * .pi / 2 + 0.78, o = V(sin(a), 0, cos(a)); beam(o * 1.5 + up * 0.1, up * h * 0.45 + o * 0.1, 0.16, 0.16, .oak, dark, lift: o); beam(o * 1.7 + up * 0.09, up * 0.09, 0.2, 0.18, .oak, dark) }
            beam(V(0, h * 0.62, 0.1), V(0, h + 1.5, h * 0.62), 0.2, 0.24, .oak, grey)
            beam(V(0, h, 0), V(0, h + 0.75, h * 0.32), 0.12, 0.12, .oak, dark)
        }
        at(0, 0, -1.15) {
            wheel(V(-0.35, 1.45, 0), 1.35); wheel(V(0.35, 1.45, 0), 1.35)
            prop(0.5, V(0, 1.45, 0)) { for k in 0..<18 { let t = Float(k) / 18 * 6.283, o = V(0, cos(t), sin(t)) * 1.24; beam(V(-0.36, 1.45, 0) + o, V(0.36, 1.45, 0) + o, 0.2, 0.03, .oak, pine * 0.75, lift: o) }; tube([V(-0.7, 1.45, 0), V(0.7, 1.45, 0)], 0.1, .oak, dark, sides: 8) }
        }
        let tip = V(0, h + 1.42, h * 0.61)
        rope(V(0, 1.5, -1.1), V(0, h + 0.05, 0.1)); rope(V(0, h + 0.05, 0.1), tip); rope(tip, V(0, 1.6, h * 0.61))
        prop(0.4, V(0, 1.2, h * 0.61)) { block(V(0, 1.02, h * 0.61), V(0.8, 0.42, 0.5), .stone, V(1.15, 1.12, 1.05)) }
        for s: Float in [-1, 1] { rope(V(0, 1.62, h * 0.61), V(s * 0.41, 1.24, h * 0.61)) }
        contact(V(0, 0, 0), P(2, 2), 0.35)
    }

    func timber(_ w: Float, _ n: Int) {
        for j in 0..<n { for i in 0..<(n - j + 1) {
            let r: Float = 0.12, z = (Float(i) - Float(n - j) * 0.5) * r * 2.05, y = r + Float(j) * r * 1.76
            prop(0.35, V(0, y, z)) { beam(V(-w / 2 + dice.span(-0.2, 0.2), y, z), V(w / 2 + dice.span(-0.2, 0.2), y, z), 0.21, 0.2, .oak, pine * dice.span(0.6, 1.05)) }
        } }
        contact(.zero, P(w / 2 + 0.1, Float(n) * 0.17 + 0.2), 0.5)
    }

    func covered(_ w: Float, _ d: Float, _ h: Float) {
        for i in 0..<Int(w / 0.75) { crate(-w / 2 + 0.4 + Float(i) * 0.75, dice.span(-0.1, 0.1), V(0.68, h * dice.span(0.75, 0.95), d * 0.85), yaw: dice.span(-0.06, 0.06)) }
        let ph = dice.span(0, 6), keep: Float = 0.72
        prop(0.9, V(0, h, 0)) {
            sheet(18, 14, .cloth, V(0.24, 0.215, 0.16), { s, t in max(0, abs(t - 0.5) - 0.42) * 2.4 }) { s, t in
                let x = (s - 0.5) * w * keep * 1.08, z = (t - 0.5) * 2, over = max(0, abs(z) - 0.62) / 0.38, side = z > 0 ? Float(1) : -1
                let bump = 0.04 * sin(s * 9 * w * 0.5 + ph) + 0.03 * sin(z * 6 + s * 4)
                return V(x + 0.03 * sin(t * 20), h + 0.03 + bump - over * h * 0.72, side * min(abs(z) / 0.62, 1) * (d / 2 + 0.03) + side * over * (0.09 + 0.05 * sin(s * 27 + ph)))
            }
        }
        for x in [-w * 0.2, w * 0.2] { prop(0.07, V(x, h, 0)) { tube([V(x, 0.1, d / 2 + 0.13), V(x, h + 0.05, d / 2 + 0.04), V(x, h + 0.09, 0), V(x, h + 0.05, -d / 2 - 0.04), V(x, 0.1, -d / 2 - 0.13)], 0.014, .rope, V(1, 0.9, 0.7), sides: 5) } }
        contact(.zero, P(w / 2 + 0.15, d / 2 + 0.2), 0.5)
    }

    func sandbags(_ w: Float, _ rows: Int) {
        for j in 0..<rows { let n = Int(w / 0.52) - j % 2; for i in 0..<n {
            let x = (Float(i) - Float(n - 1) / 2) * 0.52, y = Float(j) * 0.17
            at(x + dice.span(-0.02, 0.02), y, dice.span(-0.04, 0.04), yaw: dice.span(-0.1, 0.1)) {
                prop(0.3, V(0, 0.1, 0)) {
                    sheet(10, 6, .cloth, sacking * dice.span(0.6, 1.0), both: false) { s, t in
                        let a = t * 2 * .pi, e = pow(sin(max(0.001, min(0.999, s)) * .pi), 0.35)
                        return V((s - 0.5) * 0.56, 0.1 + cos(a) * 0.1 * e, -sin(a) * 0.17 * e)
                    }
                }
            }
        } }
        contact(.zero, P(w / 2 + 0.15, 0.35), 0.5)
    }

    func line(_ a: V, _ b: V, _ sag: Float) {
        rope(a, b, sag: sag, r: 0.01)
        let l = simd_length(b - a), d = simd_normalize(V(b.x - a.x, 0, b.z - a.z))
        var x: Float = 0.7
        while x < l - 1.2 {
            let w = dice.span(0.45, 1.1), t = (x + w / 2) / l, p = mix(a, b, t) - up * (sag * 4 * t * (1 - t) - 0.01), long = dice.span(0.5, 1.25)
            let tint = [linen * 1.05, linen * 0.7, V(0.2, 0.2, 0.19), V(0.25, 0.17, 0.11), V(0.12, 0.17, 0.19)][dice.pick(5)]
            place(p, simd_cross(d, up)) { hanging(.zero, w, long, tint, loose: 0.42) }
            x += w + dice.span(0.1, 0.7)
        }
    }
}

private struct DressingWays {
    static let kept: Float = 0.5
    static let routes: [(P, P, Float)] = Site.paths.flatMap { path -> [(P, P, Float)] in
        func spot(_ s: Site.Spot) -> P { P(Float(s.x), Float(s.z)) }
        let a = spot(Site.zones[path.from].at), b = spot(Site.zones[path.to].at), w = Float(path.width) * 0.5
        guard let gate = path.gate else { return [(a, b, min(w, 5))] }
        let g = spot(Site.gates[gate].at)
        return [(a, g, min(w, 4)), (g, b, min(w, 4))]
    }

    static func gap(_ p: P, _ a: P, _ b: P) -> Float {
        let d = b - a, t = max(0, min(1, simd_dot(p - a, d) / max(1e-6, simd_length_squared(d))))
        return simd_length(p - a - d * t)
    }

    static func clear(_ x: Float, _ z: Float, _ r: Float) -> Bool {
        let p = P(x, z)
        for zone in Site.zones where zone.inside && simd_length(p - P(Float(zone.at.x), Float(zone.at.z))) < Float(zone.radius) * kept + r { return false }
        for g in Site.gates where simd_length(p - P(Float(g.at.x), Float(g.at.z))) < Float(g.width) * 0.5 + 0.9 + r { return false }
        for (a, b, w) in routes where gap(p, a, b) < w + r { return false }
        return true
    }
}

private extension DressingCarver {
    func note(_ name: String, _ p: V, _ r: Float) { taken.append((p, r)); feet.append((name, p, r)); tally[name, default: 0] += 1 }
    func open(_ p: V, _ r: Float) -> Bool { !taken.contains { simd_distance($0.p, p) < $0.r + r } }

    func panel(_ p: V, _ n: V) -> DressingPanel? {
        let out = simd_normalize(V(n.x, 0, n.z)), side = simd_cross(up, out)
        func depth(_ x: Float, _ y: Float) -> Float? {
            guard let h = survey.cast(p + side * x + up * y + out * 2.4, -out, 4), !h.rock, h.n.y < 0.5 else { return nil }
            return 2.4 - h.t
        }
        func run(_ step: Float, _ limit: Int, _ level: Float) -> Float {
            var last: Float = 0, far: Float = 0
            for k in 1...limit {
                guard let d = depth(step * Float(k), level), abs(d - last) < 0.2, abs(d) < 0.34 else { break }
                last = d; far = Float(k) * abs(step)
            }
            return far
        }
        func climb(_ step: Float, _ limit: Int) -> Float {
            var last: Float = 0, far: Float = 0
            for k in 1...limit {
                guard let d = depth(0, step * Float(k)), abs(d - last) < 0.62 else { break }
                last = d; far = Float(k) * abs(step)
            }
            return far
        }
        guard let own = survey.cast(p + out * 0.5, -out, 1), !own.rock else { return nil }
        let right = run(0.5, 12, 0), left = run(-0.5, 12, 0)
        if right + left < 0.9 { return nil }
        let top = climb(0.5, 44), ground = survey.ground(p.x + out.x * 1.1, p.z + out.z * 1.1, p.y + 0.4)
        return DressingPanel(at: p, out: out, side: side, left: left, right: right, top: p.y + top, foot: ground, owner: own.owner)
    }

    func face(_ a: DressingPanel, _ x: Float, _ y: Float) -> V? {
        let q = a.at + a.side * x, from = V(q.x, y, q.z) + a.out * 1.8
        guard let h = survey.cast(from, -a.out, 3.2), h.n.y < 0.5 else { return nil }
        return h.p
    }

    func airy(_ a: DressingPanel, _ x: Float, _ y: Float, _ reach: Float) -> Bool {
        guard let p = face(a, x, y) else { return false }
        return survey.cast(p + a.out * 0.15, a.out, reach, skip: true) == nil
    }

    func streak(_ top: V, _ out: V, _ w: Float, _ l: Float, _ power: Float, rusty: Bool = false) {
        let side = simd_cross(up, out), kept = frame
        frame = matrix_identity_float4x4
        defer { frame = kept }
        var y: Float = 0
        while y < l {
            let h = min(1.6, l - y)
            guard let a = survey.cast(top - up * y + out * 0.8, -out, 2), let b = survey.cast(top - up * (y + h) + out * 0.8, -out, 2.4), a.n.y < 0.5, b.n.y < 0.5 else { return }
            let e = out * 0.022, s = side * w * 0.5
            decal([b.p - s + e, b.p + s + e, a.p + s + e, a.p - s + e], rusty ? 5 : 1, power, uv: [P(-1, (y + h) / l), P(1, (y + h) / l), P(1, y / l), P(-1, y / l)])
            y += h
        }
    }

    func facades() {
        var bag: [(Int, Float)] = [], total: Float = 0
        for i in survey.a.indices where abs(survey.n[i].y) < 0.35 && !survey.rock[i] {
            let area = simd_length(simd_cross(survey.u[i], survey.v[i])) * 0.5
            if area < 0.9 { continue }
            total += area
            bag.append((i, total))
        }
        if bag.isEmpty { return }
        var panels: [DressingPanel] = []
        var points: [(V, V)] = []
        for _ in 0..<2600 {
            let want = dice.unit() * total
            var lo = 0, hi = bag.count - 1
            while lo < hi { let m = (lo + hi) / 2; if bag[m].1 < want { lo = m + 1 } else { hi = m } }
            let i = bag[lo].0
            var s = dice.unit(), t = dice.unit()
            if s + t > 1 { s = 1 - s; t = 1 - t }
            points.append((survey.a[i] + survey.u[i] * s + survey.v[i] * t, survey.n[i]))
        }
        var found = [DressingPanel?](repeating: nil, count: points.count)
        found.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let slot = buffer
            nonisolated(unsafe) let me = self
            let list = points
            DispatchQueue.concurrentPerform(iterations: list.count) { k in
                let (p, n) = list[k], out = simd_normalize(V(n.x, 0, n.z))
                if me.survey.cast(p + out * 0.06, out, 1.6, skip: true) != nil { return }
                guard let a = me.panel(p, n), p.y > a.foot + 0.5 else { return }
                slot[k] = a
            }
        }
        panels = found.compactMap { $0 }
        for w in survey.panes where w.tall > 0.8 {
            let out = simd_normalize(V(w.out.x, 0, w.out.z))
            taken.append((w.center, w.tall * 0.75))
            if dice.chance(0.45) { place(w.center, out, owner: w.owner) { shutters(w.wide, w.tall, closed: !w.lit && dice.chance(0.5)) }; tally["shutters", default: 0] += 1 }
        }
        func each(_ name: String, _ limit: Int, _ radius: Float, _ spacing: Float = 0, _ test: (DressingPanel) -> (V, V)?, _ make: (DressingPanel, V) -> Void) {
            var n = 0, spots: [V] = []
            for a in panels where n < limit {
                guard let (p, middle) = test(a), open(middle, radius), !spots.contains(where: { simd_distance($0, p) < spacing }) else { continue }
                place(p, a.out, owner: a.owner) { make(a, p) }
                note(name, middle, radius)
                spots.append(p)
                n += 1
            }
        }
        func own(_ a: DressingPanel) -> Site.Wall? { Site.walls.filter { Site.distance(Site.Spot(Double(a.at.x), Double(a.at.z)), $0.from, $0.to) < $0.thickness * 0.5 + 0.6 }.min { Site.distance(Site.Spot(Double(a.at.x), Double(a.at.z)), $0.from, $0.to) < Site.distance(Site.Spot(Double(a.at.x), Double(a.at.z)), $1.from, $1.to) } }
        func foe(_ a: DressingPanel) -> Bool { !inside(a.at.x + a.out.x * 3, a.at.z + a.out.z * 3) }
        func fighting(_ a: DressingPanel) -> Bool {
            guard let w = own(a) else { return false }
            switch w.ring {
            case .outer: return foe(a) && !w.scalable
            case .terrace: return false
            case .keep: return simd_dot(P(a.at.x - Float(Site.zones[17].at.x), a.at.z - Float(Site.zones[17].at.z)), P(a.out.x, a.out.z)) > 0
            }
        }
        func free(_ a: DressingPanel, _ x: Float = 0) -> Bool {
            [Float(0.3), 1.2].allSatisfy { let q = a.at + a.side * x + a.out * $0; return DressingWays.clear(q.x, q.z, 0.3) }
        }
        func high(_ a: DressingPanel) -> Float { a.at.y - a.foot }

        each("scaffold", 5, 4.5, 30, { a in
            guard a.left >= 2.5, a.right >= 2.5, a.owner == 0, a.top - a.foot > 6, a.foot > -1, !foe(a) else { return nil }
            let p = V(a.at.x, a.foot, a.at.z) + a.out * 0.1
            guard high(a) < 9 else { return nil }
            for x: Float in [-2.6, 0, 2.6] { let q = p + a.side * x + a.out * 1.2; if !DressingWays.clear(q.x, q.z, 1.2) || abs(survey.ground(q.x, q.z, a.foot + 3) - a.foot) > 0.7 || !airy(a, x, a.at.y, 2) { return nil } }
            guard let q = face(a, 0, a.foot + 0.5) else { return nil }
            return (V(q.x, a.foot, q.z), p + up * 4)
        }) { a, p in scaffold(a, p) }

        each("gallery", 16, 3.6, 11, { a in
            guard a.left >= 2.5, a.right >= 2.5, a.top - a.foot > 6, high(a) > 3.5, a.owner == 0, fighting(a), a.top - a.at.y < 7 else { return nil }
            guard let q = face(a, 0, a.top - 2.6), airy(a, -2, a.top - 1.5, 3), airy(a, 2, a.top - 1.5, 3), survey.cast(q + a.out * 0.9 + up * 0.5, up, 5, skip: true) == nil else { return nil }
            return (V(q.x, a.top - 2.2, q.z), V(q.x, a.top - 1, q.z))
        }) { a, _ in gallery(min(a.left, a.right) * 2 - 0.4) }

        each("bay", 9, 2.6, 16, { a in
            guard a.left >= 1.6, a.right >= 1.6, high(a) > 7, a.top - a.at.y > 4.5, a.owner == 0, !foe(a), airy(a, 0, a.at.y + 1, 3) else { return nil }
            return (a.at, a.at + up * 1.4)
        }) { a, p in bay(dice.span(2.3, 3.0)); streak(p + a.side * 0.5 - up * 1.2, a.out, 0.8, 3, 0.4) }

        each("latrine", 12, 1.8, 13, { a in
            guard a.left >= 0.9, a.right >= 0.9, high(a) > 6, a.top - a.at.y > 2.4, foe(a) || own(a) == nil, airy(a, 0, a.at.y, 3) else { return nil }
            return (a.at, a.at + up)
        }) { a, p in latrine(); streak(p - up * 0.7, a.out, 1.1, min(9, high(a) - 0.6), 0.72) }

        each("hoist", 7, 1.6, 18, { a in
            guard a.left >= 0.8, a.right >= 0.8, high(a) > 6, high(a) < 17, a.owner == 0, !foe(a), free(a), airy(a, 0, a.at.y, 3) else { return nil }
            return (a.at, a.at)
        }) { a, _ in hoist(high(a)) }

        each("doorway", 16, 1.9, 9, { a in
            guard a.left >= 1.2, a.right >= 1.2, high(a) < 4, a.top - a.foot > 3.6, a.owner == 0, !foe(a), free(a), free(a, 0.9), free(a, -0.9) else { return nil }
            let q = V(a.at.x, a.foot, a.at.z)
            guard let f = face(a, 0, a.foot + 1.1), let g = face(a, 0, a.foot + 2.2), simd_distance(P(f.x, f.z), P(g.x, g.z)) < 0.25 else { return nil }
            for d: Float in [0.7, 1.6] { let s = q + a.out * d; if abs(survey.ground(s.x, s.z, a.foot + 2) - a.foot) > 0.28 { return nil } }
            return (V(f.x, a.foot + 0.17, f.z) + a.out * 0.04, V(f.x, a.foot + 1.2, f.z))
        }) { a, p in door(dice.span(0.95, 1.25), dice.span(1.95, 2.2), steps: 2); path(p - up * 0.15, a.out) }

        each("banner", 22, 2.2, 7, { a in
            guard a.left >= 0.7, a.right >= 0.7, high(a) > 5.5, a.top - a.at.y > 0.6, a.top - a.at.y < 6, airy(a, 0, a.at.y - 1, 3), airy(a, 0, a.at.y, 3) else { return nil }
            return (a.at, a.at - up * 1.8)
        }) { a, p in
            let w = dice.span(0.9, 1.5), l = min(high(a) - 2.4, dice.span(2.8, 5.4)), tint = [V(0.075, 0.13, 0.14), V(0.2, 0.17, 0.12), V(0.09, 0.105, 0.12)][dice.pick(3)]
            prop(0.3) { for s: Float in [-1, 1] { beam(V(s * w * 0.42, 0.1, -0.1), V(s * w * 0.42, 0.1, 0.42), 0.05, 0.05, .iron, rust) }; tube([V(-w * 0.56, 0.12, 0.38), V(w * 0.56, 0.12, 0.38)], 0.035, .oak, dark, sides: 6) }
            at(0, 0.1, 0.36) { hanging(.zero, w, l, tint, loose: 0.5, stripes: tint * 0.5 + V(0.1, 0.085, 0.05), swallow: true) }
        }

        each("spout", 46, 0.9, 5, { a in
            guard high(a) > 3, a.top - a.at.y > 0.5, a.top - a.at.y < 5, high(a) > 4 || free(a), airy(a, 0, a.at.y, 1.6) else { return nil }
            return (a.at, a.at)
        }) { a, p in
            let long = dice.span(0.5, 0.95)
            prop(0.3, V(0, 0, 0.4)) { beam(V(0, 0, -0.2), V(0, -0.06, long), 0.24, 0.16, .stone, V(0.75, 0.74, 0.7)); beam(V(0, 0.07, 0), V(0, 0.01, long + 0.05), 0.09, 0.05, .iron, V(0.18, 0.18, 0.19)) }
            streak(p - up * 0.08, a.out, 0.8, min(7, high(a)), 0.62)
            if dice.chance(0.62) { stream(V(0, -0.02, long + 0.03), V(0, 0, dice.span(0.5, 1.1)), high(a) - 0.02, 0.06) }
        }

        each("iron ties", 64, 0.7, 2.6, { a in
            guard a.left >= 0.6, a.right >= 0.6, high(a) > 2.4, a.top - a.at.y > 1.4, high(a) > 3 || free(a) else { return nil }
            return (a.at, a.at)
        }) { a, p in
            let turn = dice.chance(0.5)
            prop(0.32) {
                if turn { beam(V(-0.36, -0.36, 0.03), V(0.36, 0.36, 0.03), 0.075, 0.035, .iron, rust, lift: V(0, 0, 1)); beam(V(-0.36, 0.36, 0.045), V(0.36, -0.36, 0.045), 0.075, 0.035, .iron, rust, lift: V(0, 0, 1)) }
                else { tube((0...12).map { let t = Float($0) / 12 * 2 - 1; return V(sin(t * 3.6) * 0.19, t * 0.5, 0.045) }, 0.034, .iron, rust, sides: 6) }
                rock(V(0, 0, 0.06), V(0.075, 0.075, 0.05), .iron, rust * 1.3, rough: 0.05)
            }
            streak(p - up * 0.2, a.out, 0.34, 1.7, 0.4, rusty: true)
        }

        each("repair", 60, 1.2, 3.4, { a in
            guard a.left >= 0.9, a.right >= 0.9, high(a) > 1.1, a.top - a.at.y > 1.4, high(a) > 3.5 || (free(a) && free(a, 1.2) && free(a, -1.2)) else { return nil }
            return (a.at, a.at)
        }) { a, _ in patch(a, dice.span(1.1, min(3.2, a.left + a.right)), dice.pick(4) + 2, pale: dice.chance(0.3)) }

        var n = 0
        for a in panels where n < 240 && a.left + a.right > 2.4 && high(a) > 1.8 && a.top - a.at.y > 1 {
            if tally["putlog rows", default: 0] > 0, feet.contains(where: { $0.name == "putlog rows" && simd_distance($0.p, a.at) < 3.4 }) { continue }
            place(a.at, a.out, owner: a.owner) {
                var x = -min(a.left, 3) + 0.2
                while x < min(a.right, 3) {
                    if let f = face(a, x, a.at.y + dice.span(-0.03, 0.03)), open(f, 0.15) {
                        let q = f + a.out * 0.02, s = a.side * 0.085, h = up * 0.09
                        let kept = frame
                        frame = matrix_identity_float4x4
                        decal([q - s - h, q + s - h, q + s + h, q - s + h], 3, 0.93)
                        streak(q - up * 0.1, a.out, 0.22, 0.8, 0.3)
                        if dice.chance(0.16), high(a) > 3 { prop(0.16, q) { beam(q - a.out * 0.1, q + a.out * dice.span(0.12, 0.5), 0.1, 0.1, .oak, dark) } }
                        frame = kept
                    }
                    x += dice.span(1.3, 1.6)
                }
            }
            feet.append(("putlog rows", a.at, 0.1)); tally["putlog rows", default: 0] += 1
            n += 1
        }

        each("torch", 34, 1.0, 8, { a in
            guard high(a) < 5, high(a) > 0.5, a.left >= 0.4, a.right >= 0.4, a.top - a.foot > 3.4, a.foot > -0.5, !foe(a), free(a) else { return nil }
            guard let f = face(a, 0, a.foot + 2.5) else { return nil }
            return (V(f.x, a.foot, f.z), f)
        }) { _, _ in torch(2.7) }

        var lines = 0
        for a in panels where lines < 7 && high(a) > 3.4 && high(a) < 6.5 && a.owner == 0 && a.at.z < -8 {
            guard let far = survey.cast(a.at + a.out * 0.3, a.out, 15), far.t > 4.5, !far.rock, simd_dot(far.n, a.out) < -0.4, far.owner == 0 else { continue }
            let m = (a.at + far.p) * 0.5
            if survey.ground(m.x, m.z, m.y) > m.y - 3.2 || !open(m, 3) || !inside(m.x, m.z) { continue }
            place(m, a.out) { let kept = frame; frame = matrix_identity_float4x4; line(a.at + a.out * 0.02, far.p - a.out * 0.02, 0.35); frame = kept }
            note("laundry", m, 2.6)
            lines += 1
        }
    }

    func inside(_ x: Float, _ z: Float) -> Bool {
        let ring = Site.walls.filter { $0.ring == .outer }
        var odd = false
        for w in ring {
            let a = P(Float(w.from.x), Float(w.from.z)), b = P(Float(w.to.x), Float(w.to.z))
            if (a.y > z) != (b.y > z), x < (b.x - a.x) * (z - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }

    func path(_ p: V, _ out: V) {
        let kept = frame
        frame = matrix_identity_float4x4
        let side = simd_cross(up, out)
        for k in 0..<2 {
            let c = p + out * (0.9 + Float(k) * 1.5) + side * dice.span(-0.2, 0.2), r = P(dice.span(0.8, 1.2), 1.1)
            let q = [c - side * r.x + out * r.y, c + side * r.x + out * r.y, c + side * r.x - out * r.y, c - side * r.x - out * r.y].map { V($0.x, survey.ground($0.x, $0.z, p.y + 1) + 0.03, $0.z) }
            if q.allSatisfy({ abs($0.y - p.y) < 0.5 }) { decal(q, 4, 0.45) }
        }
        frame = kept
    }

    func shutters(_ w: Float, _ h: Float, closed: Bool) {
        for s: Float in [-1, 1] {
            let open: Float = closed ? 0 : dice.span(1.9, 2.75), wide = w * 0.5 + 0.03
            at(s * (w * 0.5 + 0.05), -h * 0.03, 0.2, yaw: s * open) {
                prop(min(0.5, h * 0.4), V(-s * wide / 2, 0, 0)) {
                    for i in 0..<3 { let x = -s * (Float(i) + 0.5) / 3 * wide; board(V(x, -h * 0.48, 0), V(x, h * 0.42, 0), wide / 3 - 0.008, 0.03, V(0, 0, 1), V(0.9, 0.86, 0.8)) }
                    for y in [-h * 0.3, h * 0.26] { beam(V(0, y, 0.022), V(-s * wide * 0.92, y, 0.022), 0.045, 0.012, .iron, rust, lift: V(0, 0, 1)); beam(V(0, y, -0.03), V(-s * wide * 0.92, y, -0.03), 0.08, 0.025, .oak, dark, lift: V(0, 0, 1)) }
                }
            }
        }
    }

    func patch(_ a: DressingPanel, _ w: Float, _ rows: Int, pale: Bool) {
        let base = pale ? V(1.05, 1.02, 0.94) : dice.chance(0.5) ? V(0.7, 0.68, 0.66) : V(0.86, 0.78, 0.68)
        prop(0.55) {
            var y = a.at.y - Float(rows) * 0.16
            for r in 0..<rows {
                let tall = dice.span(0.24, 0.36), bite = abs(Float(r) - Float(rows) / 2) * dice.span(0.05, 0.3)
                var x = -w / 2 + bite + dice.span(-0.2, 0.2)
                while x < w / 2 - bite {
                    let wide = dice.span(0.32, 0.72)
                    if let f = face(a, x + wide / 2, y + tall / 2), let g = face(a, x + wide / 2, y + 0.02), simd_distance(f, g) < 0.3 {
                        let local = f - a.at, q = V(simd_dot(local, a.side), local.y, simd_dot(local, a.out))
                        block(q + V(0, 0, -0.06 + dice.span(0.0, 0.035)), V(wide - 0.014, tall - 0.014, 0.18), .stone, base * dice.span(0.78, 1.12), low: 0.85)
                    }
                    x += wide
                }
                y += tall
            }
        }
    }

    func scaffold(_ a: DressingPanel, _ p: V) {
        let w: Float = min(a.left, a.right) * 2 + 0.6, h = min(11, a.top - a.foot - 0.4), bays = max(2, Int(w / 2.1)), lifts = max(2, Int(h / 1.95)), step = w / Float(bays)
        for i in 0...bays {
            let x = -w / 2 + Float(i) * step + dice.span(-0.06, 0.06)
            for z: Float in [0.28, 1.45] {
                let lean = V(dice.span(-0.05, 0.05), 0, dice.span(-0.03, 0.05))
                prop(0.42, V(x, h / 2, z)) { tube([V(x, -0.1, z), V(x, h * 0.55, z) + lean * 0.5, V(x, h + dice.span(0.4, 1.3), z) + lean], 0.065, .oak, grey * dice.span(0.75, 1.05), sides: 7, taper: 0.78) }
            }
        }
        for l in 1...lifts {
            let y = Float(l) * 1.95 - 0.1
            if y > h { break }
            for z: Float in [0.28, 1.45] { prop(0.36, V(0, y, z)) { tube([V(-w / 2 - 0.4, y, z + 0.09), V(w / 2 + 0.4, y + dice.span(-0.06, 0.06), z + 0.09)], 0.05, .oak, grey * dice.span(0.75, 1.0), sides: 6) } }
            for i in 0...bays {
                let x = -w / 2 + Float(i) * step
                prop(0.3, V(x, y, 0.8)) { tube([V(x + 0.1, y + 0.08, -0.25), V(x + 0.1, y + 0.08, 1.75)], 0.045, .oak, grey * 0.9, sides: 6) }
                prop(0.07, V(x, y, 1.45)) { for k in 0..<4 { let o = Float(k) * 0.022 - 0.035; tube((0...8).map { let t = Float($0) / 8 * 2 * .pi; return V(x + sin(t) * 0.1, y + o + cos(t) * 0.07 * (k % 2 == 0 ? 1 : -1), 1.5 + cos(t) * 0.1) }, 0.012, .rope, V(1, 0.9, 0.7), sides: 4, ends: false) } }
            }
            let from: Float = l == lifts ? 0 : dice.span(0, 0.25), to: Float = l % 2 == 0 ? 0.75 : 1
            for k in 0..<4 {
                let z = 0.38 + Float(k) * 0.27
                prop(0.4, V(0, y, z)) { board(V(-w / 2 + w * from - 0.2, y + 0.145, z), V(-w / 2 + w * to + 0.25, y + 0.15 + dice.span(-0.02, 0.03), z), 0.235, 0.04, up, grey * dice.span(0.85, 1.15)) }
            }
            prop(0.3, V(0, y + 1, 1.5)) { tube([V(-w / 2, y + 1.05, 1.5), V(w / 2, y + 1.0, 1.5)], 0.035, .oak, grey, sides: 5) }
            let s: Float = l % 2 == 0 ? 1 : -1
            ladder(V(s * (w / 2 - 0.7), y - 1.9, 1.2), V(s * (w / 2 - 0.2 - 0.9), y + 0.95, 0.62))
        }
        for i in 0..<bays where i % 2 == 0 { let x = -w / 2 + Float(i) * step; prop(0.4, V(x, h / 2, 1.5)) { tube([V(x, 0, 1.58), V(x + step * 1.6, h * 0.8, 1.58)], 0.045, .oak, grey * 0.85, sides: 6) } }
        let y = Float(min(lifts, Int(h / 1.95))) * 1.95
        let spot = V(a.at.x, a.foot + y + 0.6, a.at.z), b = DressingPanel(at: spot, out: a.out, side: a.side, left: a.left, right: a.right, top: a.top, foot: a.foot, owner: a.owner)
        if face(a, 0, spot.y) != nil { place(spot, a.out) { patch(b, w * 0.7, 5, pale: true) } }
        at(w * 0.25, y + 0.08, 0.75) { bucket(0, 0, 0.1); bucket(0.4, 0, -0.1, full: false); prop(0.3) { block(V(-0.7, 0.15, 0.1), V(0.45, 0.28, 0.3), .stone, V(1.05, 1.02, 0.94)); block(V(-1.2, 0.13, 0.15), V(0.36, 0.25, 0.32), .stone, V(1.0, 0.97, 0.9)) } }
        prop(0.4, V(w / 2, h, 1)) { beam(V(w / 2 - 0.2, h + 0.6, 0.1), V(w / 2 - 0.2, h + 0.75, 2.3), 0.12, 0.13, .oak, dark) }
        rope(V(w / 2 - 0.2, h + 0.7, 2.22), V(w / 2 - 0.2, 1.4, 2.22)); at(w / 2 - 0.2, 0, 2.22) { basket(0, 0, 0.3, 0.45, y: 0.85, fill: .stone) }
        rope(V(w / 2 - 0.2, h + 0.7, 2.18), V(w / 2 + 0.1, 0.8, 1.7), sag: 0.1)
        for i in 0..<9 { let x = dice.span(-w / 2, w / 2), z = dice.span(1.9, 2.6), s = dice.span(0.12, 0.24); prop(s * 1.4, V(x, s / 2, z)) { at(x, 0, z, yaw: Float(i)) { block(V(0, s * 0.45, 0), V(s * 1.6, s, s * 1.1), .stone, V(1, 0.97, 0.9)) } } }
        contact(V(0, 0.02, 1), P(w / 2 + 0.4, 1.3), 0.3)
    }

    func gallery(_ w: Float) {
        let d: Float = 1.4, bays = max(2, Int(w / 1.7)), step = w / Float(bays)
        for i in 0...bays {
            let x = -w / 2 + Float(i) * step
            prop(0.55, V(x, 0, d / 2)) {
                beam(V(x, 0, -0.5), V(x, -0.02, d + 0.18), 0.17, 0.2, .oak, grey * 0.8)
                beam(V(x, -1.35, 0.02), V(x, -0.12, d * 0.82), 0.14, 0.15, .oak, grey * 0.75)
                block(V(x, -1.42, 0.09), V(0.26, 0.24, 0.24), .stone, V(0.85, 0.84, 0.8))
                beam(V(x, 0, d - 0.04), V(x, 2.05, d - 0.04), 0.13, 0.13, .oak, grey * 0.85)
                beam(V(x, 2.0, d + 0.35), V(x, 2.72, -0.5), 0.1, 0.12, .oak, dark)
            }
        }
        boarding(V(-w / 2, 0.12, d), V(w, 0, 0), V(0, 0, -d * 0.62), 0.24, 0.045, gap: 0.02, tint: grey, missing: 0.05)
        boarding(V(-w / 2, 0.02, d + 0.05), V(w, 0, 0), V(0, 1.12, 0), 0.2, 0.035, tint: grey, missing: 0.03, ragged: 0.05)
        var x = -w / 2
        while x < w / 2 - 0.3 { let part = min(dice.span(0.8, 1.5), w / 2 - x); if dice.chance(0.7) { boarding(V(x, 1.5, d + 0.05), V(part, 0, 0), V(0, 0.52, 0), 0.2, 0.035, tint: grey * 0.95, ragged: 0.03) }; x += part + 0.22 }
        for s: Float in [-1, 1] { boarding(V(s * w / 2, 0.05, s > 0 ? d : 0.1), V(0, 0, s > 0 ? -d + 0.1 : d - 0.1), V(0, 1.95, 0), 0.22, 0.03, tint: grey * 0.9, missing: 0.06) }
        prop(0.4, V(0, 1.1, d)) { for y: Float in [1.18, 2.03] { beam(V(-w / 2 - 0.1, y, d + 0.02), V(w / 2 + 0.1, y, d + 0.02), 0.1, 0.11, .oak, dark) } }
        roof(V(-w / 2 - 0.25, 2.86, -0.55), V(w + 0.5, 0, 0), V(0, -0.78, d + 1.05), worn: 0.05)
        let drip = dice.span(-w / 3, w / 3)
        if dice.chance(0.6) { stream(V(drip, 2.02, d + 0.55), V(0, 0, 0.1), 5, 0.035) }
    }

    func bay(_ w: Float) {
        let d: Float = 1.25, h: Float = 2.35
        prop(0.7, V(0, 0, d / 2)) {
            for s: Float in [-1, 1] {
                beam(V(s * (w / 2 - 0.1), 0, -0.3), V(s * (w / 2 - 0.1), 0, d + 0.1), 0.2, 0.22, .oak, dark)
                beam(V(s * (w / 2 - 0.1), -1.3, 0.02), V(s * (w / 2 - 0.1), -0.1, d * 0.85), 0.16, 0.17, .oak, dark)
                for z in [0.08, d] { beam(V(s * (w / 2 - 0.08), 0.1, z), V(s * (w / 2 - 0.08), h, z), 0.17, 0.17, .oak, dark) }
                beam(V(s * (w / 2 - 0.12), 0.15, d + 0.01), V(s * w * 0.2, h * 0.42, d + 0.01), 0.12, 0.1, .oak, dark, lift: V(0, 0, 1))
            }
            for y in [0.1, h * 0.44, h] { beam(V(-w / 2, y, d), V(w / 2, y, d), 0.16, 0.17, .oak, dark); for s: Float in [-1, 1] { beam(V(s * (w / 2 - 0.08), y, 0), V(s * (w / 2 - 0.08), y, d), 0.15, 0.15, .oak, dark) } }
            block(V(0, h / 2, d - 0.05), V(w - 0.1, h, 0.08), .plaster, V(0.36, 0.33, 0.27), low: 0.72)
            for s: Float in [-1, 1] { block(V(s * (w / 2 - 0.12), h / 2, d / 2), V(0.08, h, d), .plaster, V(0.34, 0.31, 0.26), low: 0.72) }
            block(V(0, 0.02, d / 2), V(w - 0.1, 0.06, d), .oak, dark)
            block(V(0, h * 0.7, d + 0.0), V(0.72, 0.8, 0.05), .iron, V(0.03, 0.03, 0.03))
        }
        at(0, h * 0.7, d - 0.12) { shutters(0.72, 0.8, closed: dice.chance(0.4)) }
        roof(V(-w / 2 - 0.25, h + 0.95, -0.05), V(w + 0.5, 0, 0), V(0, -0.9, d + 0.42))
    }

    func latrine() {
        prop(0.8, V(0, 0.8, 0.4)) {
            for x: Float in [-0.5, 0.5] { for (k, z) in [Float(0.28), 0.55, 0.85].enumerated() { block(V(x, -0.62 + Float(k) * 0.24, z / 2), V(0.27, 0.235, z), .stone, V(0.86, 0.84, 0.8) * dice.span(0.8, 1.1)) } }
            for j in 0..<7 {
                let y = 0.02 + Float(j) * 0.29, off: Float = j % 2 == 0 ? 0 : 0.21
                for s: Float in [-1, 1] { block(V(s * 0.62, y + 0.14, 0.44), V(0.22, 0.28, 0.9), .stone, V(0.88, 0.86, 0.81) * dice.span(0.76, 1.1)) }
                for i in 0..<3 { let c = -0.42 + Float(i) * 0.42 + off - 0.1; if j == 4 && i == 1 { continue }; block(V(max(-0.4, min(0.4, c)), y + 0.14, 0.82), V(0.4, 0.275, 0.17), .stone, V(0.88, 0.86, 0.81) * dice.span(0.74, 1.12)) }
            }
            block(V(0, 1.1, 0.6), V(1, 1.9, 0.2), .iron, V(0.04, 0.04, 0.04))
            for k in 0..<4 { block(V(0, 2.1 + Float(k) * 0.14, 0.46 - Float(k) * 0.12), V(1.55, 0.15, 1.08 - Float(k) * 0.24), .stone, V(0.7, 0.72, 0.68) * dice.span(0.85, 1.1)) }
        }
    }

    func hoist(_ h: Float) {
        prop(0.5, V(0, 0, 0.8)) {
            beam(V(0, 0, -0.35), V(0, 0.05, 1.75), 0.2, 0.22, .oak, grey * 0.8)
            beam(V(0, -1.05, 0), V(0, -0.06, 1.1), 0.13, 0.14, .oak, dark)
            block(V(0, -0.2, 1.62), V(0.12, 0.26, 0.24), .iron, rust)
        }
        let low = h * dice.span(0.25, 0.6)
        rope(V(0, -0.2, 1.62), V(0, -low, 1.62)); rope(V(0, -0.2, 1.55), V(0.25, -h + 0.8, 0.3), sag: 0.15)
        if dice.chance(0.5) { at(0, 0, 1.62) { sack(0, 0, y: -low - 0.64) } } else { at(0, 0, 1.62) { barrel(0, 0, 0.7, y: -low - 0.74) } }
        streak(world(V(0, -0.15, 0)), turn(V(0, 0, 1)), 0.5, 2, 0.35)
    }

    func yards() {
        struct Need { var name: String; var size: P; var zones: [Int]; var wall: Bool; var make: () -> Void }
        let all: [Need] = [
            Need(name: "stable", size: P(8.6, 4.4), zones: [11, 14, 15, 13], wall: true) { [self] in stable() },
            Need(name: "smithy", size: P(6.4, 4.2), zones: [13, 15, 11, 14], wall: true) { [self] in smithy() },
            Need(name: "kitchen", size: P(6.6, 4.4), zones: [14, 11, 13, 16], wall: true) { [self] in kitchen() },
            Need(name: "wounded", size: P(7.2, 4.6), zones: [15, 13, 11, 18], wall: true) { [self] in wounded() },
            Need(name: "well", size: P(3.6, 3.6), zones: [12, 11, 13, 17], wall: false) { [self] in well(); at(1.9, 0, 0.6) { bucket(0, 0, 0); bucket(0.4, 0, 0.3, full: false) } },
            Need(name: "crane", size: P(4, 4.4), zones: [15, 14, 18, 13], wall: false) { [self] in crane(5.4) },
            Need(name: "carpenters", size: P(5.6, 3.6), zones: [14, 15, 11], wall: true) { [self] in carpenters() },
            Need(name: "supplies", size: P(5.2, 2.4), zones: [11, 13, 12, 14, 15, 16, 17, 18], wall: true) { [self] in supplies() },
            Need(name: "supplies", size: P(5.2, 2.4), zones: [15, 14, 16, 13, 11, 12], wall: true) { [self] in supplies() },
            Need(name: "supplies", size: P(5.2, 2.4), zones: [16, 17, 18, 13, 11], wall: true) { [self] in supplies() },
            Need(name: "stair", size: P(5.2, 1.6), zones: [11, 14, 16], wall: true) { [self] in at(-2.4, 0, -0.1) { stair(3.0, 3.6, 1.1, landing: 1.3) }; at(1.85, 3.03, -0.75) { door(0.95, 1.95, steps: 0) } },
            Need(name: "stair", size: P(5.2, 1.6), zones: [13, 15, 17], wall: true) { [self] in at(-2.4, 0, -0.1) { stair(3.0, 3.6, 1.1, landing: 1.3) }; at(1.85, 3.03, -0.75) { door(0.95, 1.95, steps: 0) } },
            Need(name: "guard shelter", size: P(3.8, 2.4), zones: [16, 18, 12, 11], wall: true) { [self] in shelter() },
            Need(name: "guard shelter", size: P(3.8, 2.4), zones: [13, 15, 17, 12], wall: true) { [self] in shelter() },
            Need(name: "guard shelter", size: P(3.8, 2.4), zones: [11, 14, 13], wall: true) { [self] in shelter() },
            Need(name: "firewood", size: P(3, 1), zones: [14, 11, 13, 15], wall: true) { [self] in firewood(2.6, 1.3) },
            Need(name: "firewood", size: P(3, 1), zones: [16, 13, 17, 11], wall: true) { [self] in firewood(2.6, 1.1) },
            Need(name: "cart", size: P(2.2, 4.2), zones: [13, 15, 16], wall: true) { [self] in cart(loaded: 3) },
            Need(name: "cart", size: P(2.2, 4.2), zones: [11, 14, 18], wall: true) { [self] in cart(loaded: 1) },
            Need(name: "dung heap", size: P(2.6, 2.4), zones: [11, 14, 13], wall: true) { [self] in heap(.zero, V(1.2, 0.85, 1), .earth, V(0.8, 0.62, 0.42)); prop(0.12, V(0.6, 0.8, 0.5)) { beam(V(0.5, 0.5, 0.3), V(1.1, 1.6, 0.7), 0.035, 0.035, .oak, pine) } },
        ]
        for need in all { seat(need.name, need.size, need.zones, need.wall, need.make) }
        for k in 0..<26 {
            let zones = [[11, 14, 16], [13, 15, 17], [12, 18, 16], [14, 15, 18]][k % 4]
            seat(["arrow store", "stone pile", "gabions", "sandbags", "water butts", "brazier"][k % 6], [P(1.9, 0.9), P(1.6, 1.6), P(2.9, 1), P(3, 0.8), P(1.8, 0.9), P(1, 1)][k % 6], zones, k % 6 != 5) { [self] in
                switch k % 6 {
                case 0: arrows(-0.5, 0); arrows(0.1, 0.08); at(0.75, 0, 0) { crate(0, 0, V(0.7, 0.4, 0.5)) }
                case 1: stones(0, 0, 4)
                case 2: for i in 0..<3 { basket(Float(i) * 0.92 - 0.92, dice.span(-0.05, 0.05), 0.42, dice.span(0.95, 1.1)) }
                case 3: sandbags(2.6, 4)
                case 4: barrel(-0.45, 0, 1.05, open: true); barrel(0.4, 0.05, 1.0, open: true); bucket(0.02, 0, 0.5)
                default: brazier(0, 0)
                }
                contact(V(0, 0.02, 0), P(1.1, 0.7), 0.35)
            }
        }
        for g in Site.gates where g.kind != .ramp {
            let c = P(Float(g.at.x), Float(g.at.z)), w = Float(g.width) * 0.5 + 1.7
            for (wall, _) in Site.walls.filter({ $0.ring == g.ring && $0.side == g.side }).map({ ($0, 0) }).prefix(3) where Site.distance(g.at, wall.from, wall.to) < 1.6 {
                let a = P(Float(wall.from.x), Float(wall.from.z)), b = P(Float(wall.to.x), Float(wall.to.z)), t = simd_normalize(b - a), n = P(-t.y, t.x)
                for s: Float in [-1, 1] { for f: Float in [-1, 1] {
                    if g.side == .south && g.ring == .outer && f * n.y > 0 { continue }
                    let p = c + t * s * (w + 0.7) + n * f * (Float(wall.thickness) * 0.5 + 1.5), y = survey.ground(p.x, p.y, Float(Site.height(Double(p.x), Double(p.y))) + 3)
                    guard abs(survey.ground(p.x + t.x * 0.6, p.y + t.y * 0.6, y + 1) - y) < 0.3, survey.cast(V(p.x, y + 0.6, p.y), V(n.x * -f, 0, n.y * -f), 3) != nil, open(V(p.x, y + 0.5, p.y), 1), !DressingWays.routes.contains(where: { DressingWays.gap(p, $0.0, $0.1) < $0.2 * 0.8 + 1 }) else { continue }
                    place(V(p.x, y, p.y), V(n.x * f, 0, n.y * f)) {
                        if s > 0 { spears(1.3, 7) } else if f > 0 { basket(-0.4, 0, 0.4, 1); basket(0.45, 0.05, 0.4, 0.95) } else { brazier(0, 0, real: g.id == 4) }
                        contact(V(0, 0.02, 0), P(1, 0.6), 0.4)
                    }
                    note("gate post", V(p.x, y + 0.5, p.y), 1)
                } }
            }
        }
        for _ in 0..<700 where pools.count < 46 {
            let zone = Site.zones[11 + dice.pick(8)], a = dice.span(0, 6.28), r = sqrt(dice.unit()) * Float(zone.radius) * 1.4
            let x = Float(zone.at.x) + sin(a) * r, z = Float(zone.at.z) + cos(a) * r, y = survey.ground(x, z, Float(zone.height) + 2.5)
            let s = P(dice.span(0.5, 1.7), dice.span(0.35, 1.0)), turn = dice.span(0, 3)
            if [P(1, 0), P(-1, 0), P(0, 1), P(0, -1)].allSatisfy({ abs(survey.ground(x + $0.x * s.x, z + $0.y * s.x, y + 1) - y) < 0.07 }) && inside(x, z) && !pools.contains(where: { simd_distance($0.at, V(x, y, z)) < 3 }) && open(V(x, y, z), 0.4) { pools.append((V(x, y + 0.02, z), s, turn)) }
        }
        for (a, b, w) in DressingWays.routes where inside(a.x, a.y) && inside(b.x, b.y) {
            let d = simd_length(b - a), t = (b - a) / max(d, 0.1), n = P(-t.y, t.x)
            var s: Float = 0
            cell = "\(Int(floor((a.x + b.x) / 68))),\(Int(floor((a.y + b.y) / 68)))"
            while s < d {
                let c = a + t * (s + 1.4), k = min(2.4, w), q = [c - n * k + t * 1.7, c + n * k + t * 1.7, c + n * k - t * 1.7, c - n * k - t * 1.7]
                let y = survey.ground(c.x, c.y, Float(Site.height(Double(c.x), Double(c.y))) + 2.5), p = q.map { V($0.x, survey.ground($0.x, $0.y, y + 1) + 0.026, $0.y) }
                if p.allSatisfy({ abs($0.y - y) < 0.55 }) { decal([p[1], p[0], p[3], p[2]], 4, 0.2) }
                s += 2.6
            }
        }
    }

    func seat(_ name: String, _ size: P, _ zones: [Int], _ wall: Bool, _ make: () -> Void) {
        let r = simd_length(size) * 0.5
        for id in zones {
            let zone = Site.zones[id]
            for _ in 0..<700 {
                let a = dice.span(0, 6.28), d = sqrt(dice.unit()) * (Float(zone.radius) + 9)
                var p = P(Float(zone.at.x) + sin(a) * d, Float(zone.at.z) + cos(a) * d)
                if !inside(p.x, p.y) { continue }
                let y = survey.ground(p.x, p.y, Float(zone.height) + 3)
                if abs(y - Float(zone.height)) > 4 { continue }
                var out = P(sin(a), cos(a))
                if wall {
                    var best: (Float, V)?
                    for k in 0..<12 {
                        let b = Float(k) / 12 * 2 * .pi
                        if let h = survey.cast(V(p.x, y + 1.3, p.y), V(sin(b), 0, cos(b)), 11), !h.rock, h.owner == 0, abs(h.n.y) < 0.3, h.t < best?.0 ?? 99 { best = (h.t, h.n) }
                    }
                    guard let (_, n) = best else { continue }
                    let back = simd_normalize(P(n.x, n.z))
                    guard let h = survey.cast(V(p.x, y + 1.3, p.y), V(-back.x, 0, -back.y), 11) else { continue }
                    p = P(h.p.x, h.p.z) + back * (size.y * 0.5 + 0.12)
                    out = back
                }
                let side = P(out.y, -out.x)
                var fits = true, low = y, high = y
                for sx: Float in [-1, -0.5, 0, 0.5, 1] { for sz: Float in [-1, 0, 1] where fits {
                    let q = p + side * sx * size.x * 0.5 + out * sz * size.y * 0.5
                    if !DressingWays.clear(q.x, q.y, 0.15) || !inside(q.x, q.y) { fits = false; break }
                    let g = survey.ground(q.x, q.y, y + 1.6)
                    low = min(low, g); high = max(high, g)
                    if high - low > 0.4 { fits = false }
                } }
                if !fits { continue }
                let c = V(p.x, low, p.y), o = V(out.x, 0, out.y), s = V(side.x, 0, side.y)
                if !open(c + up, r * 0.86) { continue }
                for k: Float in [-0.9, 0, 0.9] where survey.cast(c + s * k * size.x * 0.5 + up * 1.2 - o * (size.y * 0.5 - 0.1), o, size.y, skip: true) != nil { fits = false }
                if survey.cast(c + up * 1.2 - s * size.x * 0.5, s, size.x, skip: true) != nil || survey.cast(c + up * 0.6, up, 4.4, skip: true) != nil { fits = false }
                if !fits { continue }
                place(c, o) { make() }
                note(name, c + up, r * 0.86)
                return
            }
        }
        tally["no room: " + name, default: 0] += 1
    }

    func stable() {
        leanTo(8.2, 3.9, 2.5, thatch: true)
        for i in 0...4 {
            let x = -4.05 + Float(i) * 2.02
            boarding(V(x, 0.05, -1.85), V(0, 0, 2.5), V(0, 1.45, 0), 0.25, 0.035, tint: grey * 0.85)
            if i < 4 {
                prop(0.4, V(x + 1, 0.6, 0.8)) { beam(V(x + 0.05, 1.12, 0.75), V(x + 1.95, 1.05, 0.78), 0.075, 0.075, .oak, pine * 0.8) }
                at(x + 1, 0, -1.45) { trough(1.3) }
                heap(V(x + 1, 0, -0.3), V(0.85, 0.09, 1.1), .straw, V(0.6, 0.48, 0.28))
            }
        }
        at(3.2, 0, 2.2) { heap(.zero, V(0.7, 0.8, 0.6), .straw, V(0.85, 0.7, 0.4)) }
        prop(0.3, V(-3.6, 1.6, 1.7)) { block(V(-3.95, 1.75, 1.95), V(0.1, 0.34, 0.3), .hide, V(1, 0.7, 0.5)) }
        rope(V(-3.0, 1.9, 1.86), V(-3.0, 1.2, 1.9), sag: 0.02)
        bucket(-1.0, 0, 1.6)
        at(-4.05, 0, 1.9) { torch(2.1) }
    }

    func smithy() {
        leanTo(6, 3.8, 2.7)
        at(-1.4, 0, -1.2) { forge() }
        at(0.6, 0, 0.1, yaw: 0.4) { anvil() }
        at(2.3, 0, -1.3) { bench(1.7, 0.82, 0.6); for i in 0..<5 { prop(0.12, V(0, 0.9, 0)) { beam(V(-0.6 + Float(i) * 0.28, 0.88, -0.2), V(-0.5 + Float(i) * 0.28, 0.88, 0.22), 0.03, 0.025, .iron, V(0.9, 0.9, 0.9)) } } }
        barrel(-0.1, 1.0, 0.7, open: true)
        prop(0.2, V(2.2, 1.7, -1.75)) { beam(V(1.3, 1.8, -1.75), V(2.9, 1.8, -1.75), 0.05, 0.06, .oak, dark); for i in 0..<7 { let x = 1.4 + Float(i) * 0.23; beam(V(x, 1.78, -1.7), V(x, 1.78 - dice.span(0.35, 0.65), -1.68), 0.022, 0.022, .iron, V(0.9, 0.88, 0.85)); block(V(x, 1.75 - 0.4, -1.67), V(0.07, 0.1, 0.03), .iron, V(0.8, 0.8, 0.78)) } }
        at(2.7, 0, 1.1, yaw: -1.4) { spears(1.0, 5) }
        heap(V(-2.6, 0, 0.9), V(0.5, 0.36, 0.45), .iron, V(0.12, 0.12, 0.12))
    }

    func kitchen() {
        leanTo(6.2, 4, 2.8)
        at(-1.9, 0, -0.9) { oven() }
        cauldron(0.5, 0.2)
        at(2.0, 0, -1.4) { bench(2, 0.84, 0.7); basket(-0.6, 0, 0.2, 0.16, y: 0.87, fill: .straw); sack(0.3, -0.1, y: 0.87); bucket(0.72, 0.87, 0.05) }
        sack(2.7, 0.4); sack(2.3, 0.6, yaw: 1); sack(2.75, 0.95, flat: true)
        barrel(-0.4, -1.4, 0.95)
        at(-2.2, 0, 1.5) { firewood(1.3, 0.7) }
        prop(0.16, V(0.6, 2.2, -1.7)) { beam(V(-0.4, 2.2, -1.75), V(1.6, 2.2, -1.75), 0.05, 0.05, .oak, dark); for i in 0..<6 { let x = -0.3 + Float(i) * 0.34; lathe(V(x, 1.75, -1.7), [P(0.02, 0.36), P(0.08, 0.3), P(0.11, 0.14), P(0.05, 0)].reversed(), .hide, V(1, 0.6, 0.4), sides: 8, capped: false) } }
    }

    func wounded() {
        awning(6.6, 3.8, 2.6, V(0.36, 0.33, 0.27))
        for i in 0..<4 { pallet(-2.5 + Float(i) * 1.4, -0.5 + dice.span(-0.1, 0.1), yaw: dice.span(-0.08, 0.08)) }
        at(2.7, 0, -0.9) { bench(1, 0.75, 0.55); bucket(-0.2, 0.78, 0); prop(0.15, V(0.25, 0.85, 0)) { for i in 0..<3 { block(V(0.25, 0.81 + Float(i) * 0.06, 0), V(0.34, 0.055, 0.26), .cloth, linen * 1.1) } } }
        bucket(0.6, 0, 0.9); bucket(-1.7, 0, 1.0)
        at(2.6, 0, 1.0) { brazier(0, 0, real: true) }
        rope(V(-3.3, 2.2, -1.9), V(3.3, 2.2, -1.9), sag: 0.12)
        for x: Float in [-2.4, -1.5, 0.4, 1.5] { at(x, 2.08, -1.88) { hanging(.zero, 0.55, 0.8, linen, loose: 0.2) } }
    }

    func carpenters() {
        at(-0.6, 0, -1.1) { timber(4, 3) }
        for x: Float in [-0.9, 0.9] { prop(0.35, V(x, 0.4, 0.8)) { beam(V(x, 0.74, 0.4), V(x, 0.74, 1.2), 0.1, 0.1, .oak, dark); for s: Float in [-1, 1] { for e: Float in [-1, 1] { beam(V(x + s * 0.24, 0, 0.8 + e * 0.36), V(x + s * 0.03, 0.72, 0.8 + e * 0.3), 0.07, 0.07, .oak, dark) } } } }
        prop(0.5, V(0, 0.85, 0.8)) { beam(V(-1.6, 0.87, 0.8), V(1.7, 0.87, 0.75), 0.2, 0.16, .oak, pine * 1.15) }
        prop(0.2, V(0.5, 0.98, 0.8)) { board(V(0.1, 0.97, 0.8), V(0.95, 1.0, 0.8), 0.13, 0.005, V(0, 0.2, 1), V(1, 1, 1)) }
        heap(V(0.2, 0, 1.2), V(0.8, 0.07, 0.45), .straw, V(1.0, 0.85, 0.6))
        at(2.4, 0, 0) { stones(0, -0.6, 3, r: 0.2) }
    }

    func supplies() {
        at(-1.2, 0, -0.2) { covered(2.4, 1.2, 1.05) }
        barrel(0.45, -0.4); barrel(1.1, -0.45); barrel(0.78, 0.15, 0.85)
        sack(1.75, -0.35, yaw: 0.4); sack(2.15, -0.2, yaw: 2); sack(1.95, 0.25, flat: true, yaw: 1)
        contact(V(1.2, 0.02, -0.1), P(1.2, 0.8), 0.45)
    }

    func shelter() {
        leanTo(3.4, 2, 2.2)
        at(-0.5, 0, -0.55) { bench(1.8) }
        at(1.15, 0, -0.6) { spears(0.9, 6) }
        brazier(0.2, 1.0)
    }

    func summits() {
        var n = 0
        for i in 0..<60 { for j in 0..<56 where n < 26 {
            let x = -82 + Float(i) * 2.9 + dice.span(-0.7, 0.7), z = 4 - Float(j) * 2.1 + dice.span(-0.5, 0.5)
            guard let h = survey.cast(V(x, 140, z), -up, 150), h.n.y > 0.95, !h.rock, h.p.y > groundHeight(x, z) + 8 else { continue }
            func level(_ r: Float) -> [Float] { (0..<8).map { let a = Float($0) * .pi / 4; return (survey.cast(V(x + sin(a) * r, 140, z + cos(a) * r), -up, 150)?.p.y ?? -99) - h.p.y } }
            guard level(1.3).allSatisfy({ abs($0) < 0.12 }), level(3.9).filter({ abs($0) < 0.2 }).count <= 1, open(h.p, 3) else { continue }
            place(h.p, V(0, 0, 1), owner: h.owner) {
                switch n % 4 {
                case 0: stones(-0.5, -0.4, 3); arrows(0.7, 0.3); brazier(0.2, -0.9)
                case 1: arrows(-0.6, 0.4); arrows(-0.1, 0.8); at(0.6, 0, -0.5, yaw: 0.8) { crate(0, 0, V(0.7, 0.5, 0.5)) }; mast(4.6)
                case 2: at(0, 0, -0.2) { boarding(V(-1.1, 2.1, -1.0), V(2.2, 0, 0), V(0, -0.45, 2.0), 0.24, 0.035, tint: grey); prop(0.5, V(0, 1, 0)) { for s: Float in [-1, 1] { for e: Float in [-1, 1] { beam(V(s * 1.0, 0, e * 0.8), V(s * 1.0, e < 0 ? 2.05 : 1.7, e * 0.8), 0.1, 0.1, .oak, dark) } } } }; stones(0.2, 0, 3)
                default: brazier(0, 0); barrel(1.0, 0.2, 0.9, open: true); at(-0.9, 0, 0.3, yaw: 1) { sandbags(1.6, 3) }
                }
            }
            note("tower top", h.p, 2)
            n += 1
        } }
    }

    func mast(_ h: Float) {
        prop(0.4, V(0, h / 2, 0)) { tube([V(0.3, 0, -0.7), V(0.3, h, -0.7)], 0.055, .oak, grey, sides: 7, taper: 0.6) }
        let tint = V(0.075, 0.13, 0.14)
        prop(0.8, V(1.2, h - 0.6, -0.7)) { sheet(14, 6, .cloth, tint, { s, _ in s * 0.9 }) { s, t in V(0.33 + s * 2.4, h - 0.1 - t * (1.2 - s * 0.7) - s * 0.45, -0.7 + sin(s * 9) * 0.08 * s) } }
        for a: Float in [0.5, 2.6, 4.7] { rope(V(0.3, h * 0.75, -0.7), V(0.3 + sin(a) * 1.7, 0.4, -0.3 + cos(a) * 1.3)) }
    }
}

private let dressVertex = """
#pragma arguments
float dressTime;
float dressFall;
float dressBias;
float4 dressAir;
float4 dressTravel;
#pragma declaration
\(Air.metal)
#pragma varyings
float2 dressUV;
float2 dressMark;
float4 dressTint;
float3 dressAt;
#pragma body
float3 dressP = _geometry.position.xyz;
float3 dressPivot = dressP + float3(_geometry.texcoords[2], _geometry.texcoords[3].x);
float dressSize = _geometry.texcoords[3].y;
float dressKind = floor(_geometry.texcoords[1].x + 0.02);
float dressLoose = (_geometry.texcoords[1].x - dressKind) / 0.9;
float dressKeep = 1.0;
if (abs(scn_frame.projectionTransform[2][3]) > 0.5) {
    float depth = max(0.05, -(scn_frame.viewTransform * float4(dressPivot, 1.0)).z);
    float scale = dressBias * scn_frame.projectionTransform[1][1] * 0.5 / (scn_frame.inverseResolution.y * depth);
    if (dressSize < 0.0) dressKeep = step(scale, \(nearScale));
    else if (dressSize >= 99.0) dressKeep = step(\(nearScale), scale);
    else dressKeep = smoothstep(1.4, 2.8, dressSize * scale);
} else if (dressSize >= 99.0) dressKeep = 0.0;
dressP = dressPivot + (dressP - dressPivot) * dressKeep;
if (dressLoose > 0.01) {
    float2 blow = airWind(dressAir, dressTravel.xy, dressP.xz, max(1.0, dressP.y));
    float speed = min(length(blow), 14.0);
    float2 way = blow / max(speed, 0.01);
    float push = saturate(speed / 11.0);
    float a = dot(dressP.xz, float2(2.3, 1.9)) + dressP.y * 1.7 - dressTime * 4.0;
    float b = dot(dressP.xz, float2(4.9, -3.7)) + dressP.y * 3.1 - dressTime * 6.3;
    float lift = dressLoose * (0.28 + push) * 0.8;
    dressP.xz += way * lift * (push * 0.75 + 0.30 * sin(a) + 0.12 * sin(b));
    dressP.y += lift * push * (0.34 + 0.10 * sin(a * 0.8));
    _geometry.normal = normalize(_geometry.normal + float3(way.x, -0.35, way.y) * lift * (0.75 * cos(a) + 0.5 * cos(b)));
}
if (dressFall >= 0.0) {
    float seed = fract(sin(dot(floor(dressPivot.xz * 7.0), float2(12.99, 78.23))) * 4375.5);
    float since = max(0.0, dressFall - seed * 0.4 - dressPivot.y * 0.015);
    float rest = min(dressPivot.y, 0.12 + seed * 0.5);
    float land = sqrt(max(0.0, dressPivot.y - rest) / 4.905);
    float t = min(since, land);
    float side = dressPivot.z < 0.0 ? -1.0 : 1.0;
    float angle = t * (0.7 + seed * 1.8);
    float3 axis = normalize(float3(0.8, seed - 0.5, 0.35));
    float3 arm = dressP - dressPivot;
    dressP = dressPivot + arm * cos(angle) + cross(axis, arm) * sin(angle) + axis * dot(axis, arm) * (1.0 - cos(angle));
    dressP += float3((seed - 0.5) * 1.8 * t, -4.905 * t * t, side * (0.5 + seed * 1.7) * t);
    dressP.y = max(dressP.y, 0.03);
}
_geometry.position.xyz = dressP;
out.dressUV = _geometry.texcoords[0];
out.dressMark = float2(dressKind, _geometry.texcoords[1].y);
out.dressTint = _geometry.color;
out.dressAt = dressP;
"""

private let dressScans: [Scan] = [.oak, .steel, .cloth, .ashlar]

private let dressSurface = """
#pragma arguments
float dressTime;
float dressWet;
\(Scans.arguments(dressScans))
#pragma varyings
float2 dressUV;
float2 dressMark;
float4 dressTint;
float3 dressAt;
#pragma declaration
\(Scans.shader)
#pragma body
int kind = int(in.dressMark.x + 0.5);
float2 uv = in.dressUV;
float2 gx = dfdx(uv), gy = dfdy(uv);
float3 tint = in.dressTint.rgb * 2.0;
float3 up = normalize((scn_frame.viewTransform * float4(0.0, 1.0, 0.0, 0.0)).xyz);
float upward = dot(normalize(_surface.normal), up);
ScanTexel s;
float strength = 1.0, glow = 0.0;
if (kind == 0) {
    s = scanRead(oakAlbedo, oakNormal, oakPacked, uv * 0.5, gx * 0.5, gy * 0.5);
    float age = scanNoise(in.dressAt.xz * 0.9 + in.dressAt.y * 1.3);
    s.color = mix(s.color, float3(dot(s.color, float3(0.33))) * float3(1.02, 1.0, 0.96), 0.35 + 0.4 * age);
    s.color *= 1.25;
} else if (kind == 1) {
    s = scanRead(steelAlbedo, steelNormal, steelPacked, uv * 0.8, gx * 0.8, gy * 0.8);
    s = scanForged(s, uv, 0.2);
    tint = mix(float3(1.0), tint, 0.4);
} else if (kind == 2) {
    s = scanRead(clothAlbedo, clothNormal, clothPacked, uv * 3.7, gx * 3.7, gy * 3.7);
    float stain = scanNoise(uv * 2.3 + in.dressAt.y) * 0.6 + scanNoise(uv * 6.1) * 0.4;
    s.color *= 2.3 * (0.62 + 0.55 * stain);
    strength = 0.8;
} else if (kind == 4) {
    float twist = fract(uv.y * 14.0 + uv.x * 3.0);
    float strand = sin(twist * 3.14159);
    s = scanRead(clothAlbedo, clothNormal, clothPacked, float2(uv.x * 0.3, uv.y) * 6.0, gx * 6.0, gy * 6.0);
    s.color = float3(0.16, 0.122, 0.075) * (0.35 + 0.75 * strand);
    s.normal = normalize(float3((twist - 0.5) * 0.5, (twist - 0.5) * 1.2, 0.8));
    s.occlusion = 0.4 + 0.6 * strand;
} else if (kind == 5) {
    float a = scanNoise(float2(uv.x * 95.0, uv.y * 5.0)), b = scanNoise(float2(uv.x * 210.0 + uv.y * 13.0, uv.y * 11.0));
    s = scanRead(clothAlbedo, clothNormal, clothPacked, uv, gx, gy);
    s.color = float3(0.175, 0.138, 0.078) * (0.3 + 0.95 * a) * (0.6 + 0.7 * b);
    s.normal = normalize(float3((a - 0.5) * 1.5 + (b - 0.5) * 0.9, 0.0, 1.0));
    s.rough = 0.82; s.occlusion = 0.35 + 0.65 * a; s.height = a; s.metal = 0.0;
} else if (kind == 8) {
    float crack = scanNoise(in.dressAt.xz * 31.0 + in.dressAt.y * 23.0);
    float beat = 0.7 + 0.3 * sin(dressTime * 2.1 + crack * 9.0 + in.dressAt.x * 5.0);
    s = scanRead(ashlarAlbedo, ashlarNormal, ashlarPacked, uv, gx, gy);
    s.color = float3(0.02);
    s.rough = 0.9;
    glow = smoothstep(0.35, 0.8, crack) * beat;
} else if (kind == 10) {
    s = scanRead(ashlarAlbedo, ashlarNormal, ashlarPacked, uv, gx, gy);
    s.color = float3(0.0); s.normal = float3(0.0, 0.0, 1.0); s.rough = 0.06; s.occlusion = 1.0; s.metal = 0.0;
    float2 cell = in.dressAt.xz * 9.0;
    float2 seat = floor(cell), local = fract(cell) - 0.5;
    float2 chance = scanHash(seat + floor(dressTime * 2.3 + scanHash(seat).x * 7.0));
    float age = fract(dressTime * 2.3 + scanHash(seat).x * 7.0), ring = length(local - (chance - 0.5) * 0.4) - age * 0.45;
    s.normal.xy = local * (1.0 - smoothstep(0.0, 0.09, abs(ring))) * (1.0 - age) * 1.4;
    s.color = tint * 0.02;
    tint = float3(1.0);
} else {
    s = scanRead(ashlarAlbedo, ashlarNormal, ashlarPacked, uv * 0.42, gx * 0.42, gy * 0.42);
    float patches = scanNoise(uv * 3.1 + in.dressAt.xz) * 0.6 + scanNoise(uv * 9.7) * 0.4;
    if (kind == 6) { s.color = float3(0.095, 0.06, 0.038) * (0.6 + 0.8 * patches); s.rough = 0.62; strength = 0.4; }
    else if (kind == 7) { s.color = float3(0.33, 0.30, 0.25) * (0.7 + 0.5 * patches); s.rough = 0.88; strength = 0.35; }
    else if (kind == 9) { s.color = float3(0.062, 0.047, 0.033) * (0.6 + 0.8 * patches); s.rough = 0.9; }
    else { s.color *= 0.75 + 0.45 * patches; }
}
s.color *= tint;
if (kind == 0 || kind == 3 || kind == 5) {
    float growth = scanNoise(in.dressAt.xz * 2.6 + in.dressAt.y * 1.9) * 0.6 + scanNoise(in.dressAt.xz * 9.0 + in.dressAt.y * 7.0) * 0.4;
    float moss = smoothstep(0.35, 0.9, upward) * smoothstep(0.52, 0.74, growth) * 0.7;
    s.color = mix(s.color, float3(0.040, 0.050, 0.020) * (0.5 + s.height), moss);
    s.rough = mix(s.rough, 0.93, moss);
}
if (kind != 8 && kind != 10) {
    float damp = scanNoise(in.dressAt.xz * 1.3 + in.dressAt.y * 0.8);
    s = scanWet(s, dressWet * saturate(0.55 + 0.45 * upward + 0.3 * (damp - 0.5)), 0.0, float3(0.0, 0.0, 1.0));
}
_surface.normal = scanNormal(_surface.position, normalize(_surface.normal), uv, s.normal, strength);
_surface.diffuse = float4(max(s.color, 0.0), 1.0);
_surface.roughness = clamp(s.rough, 0.05, 1.0);
_surface.metalness = kind == 1 ? s.metal : 0.0;
_surface.ambientOcclusion = s.occlusion * in.dressTint.a;
float flick = 0.88 + 0.08 * sin(dressTime * 9.0 + in.dressAt.x) + 0.06 * sin(dressTime * 14.3 + in.dressAt.z * 1.3);
_surface.emission = float4(DRESS_FLAME * (s.color * in.dressMark.y * flick + glow * 1.6), 1.0);
"""

private let decalVertex = """
#pragma varyings
float2 markUV;
float2 markKind;
float3 markAt;
#pragma body
out.markUV = _geometry.texcoords[0];
out.markKind = _geometry.texcoords[1];
out.markAt = _geometry.position.xyz;
"""

private let decalFragment = """
#pragma arguments
float dressTime;
#pragma varyings
float2 markUV;
float2 markKind;
float3 markAt;
#pragma declaration
static float markCell(float2 p) {
    float2 c = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float4 h = fract(sin(float4(dot(c, float2(12.99, 78.23)), dot(c + float2(1, 0), float2(12.99, 78.23)), dot(c + float2(0, 1), float2(12.99, 78.23)), dot(c + 1.0, float2(12.99, 78.23)))) * 4375.5);
    return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}
#pragma transparent
#pragma body
float2 q = in.markUV;
int kind = int(in.markKind.x + 0.5);
float power = in.markKind.y;
float2 lie = float2(in.markAt.x + in.markAt.z, in.markAt.y);
float grain = markCell(in.markAt.xz * 3.1 + in.markAt.y * 2.3) * 0.6 + markCell(in.markAt.xz * 9.0 + in.markAt.y * 7.0) * 0.4;
float3 shade = float3(1.0);
if (kind == 0) {
    float2 e = 1.0 - smoothstep(float2(0.45), float2(1.0), abs(q));
    shade -= power * e.x * e.y;
} else if (kind == 1 || kind == 5) {
    float run = markCell(float2(lie.x * 7.0, lie.y * 0.5)) * 0.6 + markCell(float2(lie.x * 19.0, lie.y * 1.1)) * 0.4;
    float wide = 1.0 - smoothstep(0.25, 1.0, abs(q.x) + (run - 0.5) * 0.5);
    float body = wide * smoothstep(0.18, 0.62, run + 0.25 * (1.0 - q.y)) * smoothstep(0.0, 0.05, q.y) * (1.0 - smoothstep(0.35, 1.0, q.y));
    shade -= power * body * (kind == 5 ? float3(0.35, 0.72, 0.95) : float3(1.0, 0.97, 0.92));
} else if (kind == 2) {
    float r2 = dot(q, q);
    float fall = saturate(1.0 - r2);
    float flick = 0.88 + 0.08 * sin(dressTime * 9.0 + in.markAt.x * 0.1) + 0.06 * sin(dressTime * 14.3);
    shade += DRESS_FLAME * power * fall * fall / pow(1.0 + r2 * 9.0, 1.5) * flick;
} else if (kind == 3) {
    float2 e = 1.0 - smoothstep(float2(0.62), float2(0.94), abs(q) + (grain - 0.5) * 0.3);
    shade -= power * e.x * e.y;
} else {
    float e = (1.0 - smoothstep(0.35, 1.0, abs(q.x) + (grain - 0.5) * 0.7)) * (1.0 - smoothstep(0.6, 1.0, abs(q.y)));
    shade -= power * e * (0.55 + 0.6 * grain);
}
_output.color = float4(shade, 1.0);
"""

private let airVertex = """
#pragma arguments
float dressTime;
float4 dressAir;
float4 dressTravel;
#pragma declaration
\(Air.metal)
#pragma varyings
float2 airUV;
float4 airMark;
#pragma body
float3 airAt = _geometry.position.xyz;
float3 airShape = _geometry.normal;
float2 airCorner = _geometry.texcoords[0];
float2 airSeed = _geometry.texcoords[1];
float airKind = floor(airShape.z + 0.5);
float3 airRight = scn_frame.inverseViewTransform[0].xyz;
float3 airUp = scn_frame.inverseViewTransform[1].xyz;
float airAge = 0.0;
if (airKind < 0.5) {
    float3 flatWay = normalize(float3(airRight.x, 0.0, airRight.z) + float3(1e-5, 0.0, 0.0));
    float2 blow = airWind(dressAir, dressTravel.xy, airAt.xz, 1.0);
    airAt += flatWay * airCorner.x * airShape.x + normalize(float3(0.0, 1.0, 0.0) + airUp * 0.4) * (airCorner.y + 0.86) * airShape.y;
    airAt.xz += blow * 0.014 * (airCorner.y + 1.0) * airShape.y;
} else if (airKind < 1.5) {
    airAge = fract(dressTime / 9.0 + airSeed.x);
    float t = airAge * 9.0;
    float2 blow = airWind(dressAir, dressTravel.xy, airAt.xz, 6.0);
    float grow = airShape.x * (0.35 + airAge * 3.1);
    airAt.y += 1.5 * t / (1.0 + t * 0.11);
    airAt.xz += blow * 0.24 * t * (0.3 + airAge) + 0.35 * float2(sin(t * 0.9 + airSeed.x * 40.0), cos(t * 0.7 + airSeed.x * 23.0)) * airAge;
    float turn = airSeed.x * 30.0 + t * 0.12;
    float2 spun = float2(airCorner.x * cos(turn) - airCorner.y * sin(turn), airCorner.x * sin(turn) + airCorner.y * cos(turn));
    airAt += (airRight * spun.x + airUp * spun.y) * grow;
} else if (airKind < 2.5) {
    airAt += normalize(float3(airRight.x, 0.0, airRight.z)) * airCorner.x * airShape.x;
} else {
    airAge = fract(dressTime * 1.9 + airSeed.x);
    airAt += (airRight * airCorner.x + float3(0.0, 1.0, 0.0) * (airCorner.y + 0.7) * 0.6) * airShape.x * (0.4 + airAge);
}
_geometry.position.xyz = airAt;
_geometry.normal = float3(0.0, 1.0, 0.0);
out.airUV = airCorner;
out.airMark = float4(airSeed, airKind, airAge);
"""

private let airFragment = """
#pragma arguments
float dressTime;
#pragma varyings
float2 airUV;
float4 airMark;
#pragma declaration
static float puffCell(float2 p) {
    float2 c = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float4 h = fract(sin(float4(dot(c, float2(12.99, 78.23)), dot(c + float2(1, 0), float2(12.99, 78.23)), dot(c + float2(0, 1), float2(12.99, 78.23)), dot(c + 1.0, float2(12.99, 78.23)))) * 4375.5);
    return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}
static float puffCloud(float2 p) { return puffCell(p) * 0.52 + puffCell(p * 2.1 + 7.0) * 0.30 + puffCell(p * 4.4 + 19.0) * 0.18; }
#pragma transparent
#pragma body
float2 q = in.airUV;
float seed = in.airMark.x, power = in.airMark.y, age = in.airMark.w;
int kind = int(in.airMark.z + 0.5);
float3 color = float3(0.0);
float cover = 0.0;
if (kind == 0) {
    float h = saturate(q.y * 0.5 + 0.5), t = dressTime * (1.4 + seed * 0.5);
    float warp = puffCloud(float2(q.x * 1.7 + seed * 61.0, h * 2.0 - t * 1.6));
    float lick = puffCloud(float2(q.x * 3.2 + seed * 17.0 + (warp - 0.5) * 1.6, h * 3.0 - t * 2.5));
    float x = q.x + (warp - 0.5) * 1.2 * h;
    float wide = 0.66 * sqrt(saturate(h * 6.0)) * pow(saturate(1.0 - h), 0.6);
    float heat = (1.0 - abs(x) / max(wide, 0.001)) + (lick - 0.56) * (0.9 + 2.4 * h) - h * 0.2;
    heat = smoothstep(0.0, 0.9, heat) * smoothstep(0.0, 0.08, h) * (1.0 - smoothstep(0.78, 1.0, abs(q.x))) * (1.0 - smoothstep(0.86, 1.0, h));
    color = float3(1.0, 0.17, 0.02) * smoothstep(0.02, 0.4, heat) * 0.9 + float3(1.0, 0.46, 0.09) * smoothstep(0.25, 0.75, heat) * 1.9 + float3(1.0, 0.76, 0.36) * smoothstep(0.6, 1.0, heat) * 2.6;
    color *= power;
    cover = smoothstep(0.05, 0.7, heat) * 0.3;
} else if (kind == 1) {
    float r = length(q);
    float body = puffCloud(q * 1.6 + seed * 57.0 + float2(0.0, -age * 1.4));
    cover = smoothstep(0.0, 0.75, 1.0 - r) * smoothstep(0.24, 0.8, body + (1.0 - r) * 0.35) * smoothstep(0.0, 0.10, age) * (1.0 - smoothstep(0.35, 1.0, age)) * power;
    color = mix(float3(0.030, 0.031, 0.036), float3(0.115, 0.122, 0.142), saturate(body * 0.8 + q.y * 0.25)) * cover;
} else if (kind == 2) {
    float t = dressTime * 5.2;
    float strand = puffCell(float2(q.x * 3.0 + seed * 9.0, q.y * 1.7 - t)) * 0.6 + puffCell(float2(q.x * 7.0 + seed, q.y * 4.2 - t * 1.3)) * 0.4;
    float broken = mix(0.18, 0.58, saturate(q.y * 0.16));
    cover = (1.0 - smoothstep(0.35, 1.0, abs(q.x) + (strand - 0.5) * 0.4)) * smoothstep(broken - 0.12, broken + 0.25, strand) * 0.55 * power;
    color = float3(0.165, 0.185, 0.215) * (0.6 + 1.1 * strand) * cover;
} else {
    float r = length(q), drops = puffCell(q * 9.0 + floor(dressTime * 1.9 + seed) * 7.0);
    cover = smoothstep(0.62, 0.8, drops) * (1.0 - smoothstep(0.4, 1.0, r)) * (1.0 - age) * 0.4 * power;
    color = float3(0.22, 0.24, 0.27) * cover;
}
_output.color = float4(color, cover);
"""

final class Dressing {
    let node = SCNNode()
    var quality = 1.0 { didSet { quality = min(1, max(0, quality)); eyeAt = V(repeating: .infinity) } }
    var wetness = 0.85
    private(set) var report = ""

    private final class Chunk {
        let key: String
        let node = SCNNode()
        var shapes: [SCNGeometry] = []
        var counts: [Int] = []
        var low = V.zero, high = V.zero
        var tier = -1
        var unseen = 0
        init(_ key: String) { self.key = key }
    }

    private static let floors: [Float] = [0, 0.08, 0.16, 0.32, 0.7]
    private let survey = DressingSurvey()
    private var chunks: [Chunk] = []
    private struct Feed { let material: SCNMaterial; let wind: Bool; let wet: Bool }
    private var feeds: [Feed] = []
    private var fed: (time: Double, bias: Float, wet: Float, air: AirState)?
    private var settled: Set<String> = []
    var audit = false
    private(set) var writes = 0
    private var parts: [String: [SCNNode]] = [:]
    private var solids: [String: [SCNMaterial]] = [:]
    private var falls: [String: Double] = [:]
    private var lights: [(SCNLight, Double, Float)] = []
    private var feet: [(name: String, p: SIMD3<Float>, r: Float)] = []
    private var memory = 0
    private var blocks: [String] = []
    private weak var eye: SCNNode?
    private var eyeAt = V(repeating: .infinity)
    private let queue = DispatchQueue(label: "vesper.dressing", qos: .utility)
    private var busy = false
    private var turn = 0
    private let lock = NSLock()
    private var answers: [(Int, Bool)] = []

    init() { node.name = "Dressing" }

    static func castle(_ root: SCNNode) -> SCNNode? {
        for child in root.childNodes {
            if child.name == "Vesper Reach" { return child }
            if let deep = child.childNodes.first(where: { $0.name == "Vesper Reach" }) { return deep }
        }
        return nil
    }

    func build(root: SCNNode) {
        guard let citadel = Dressing.castle(root) else { return }
        prepare(citadel)
        root.addChildNode(node)
    }

    func prepare(_ citadel: SCNNode) {
        clear()
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        survey.read(citadel)
        let carver = DressingCarver(survey)
        carver.facades()
        carver.yards()
        carver.summits()
        feet = carver.feet
        blocks = audit ? intrusions(carver) : []
        let base = solid(), common = shadow()
        feeds = [Feed(material: base, wind: true, wet: true), Feed(material: common, wind: true, wet: false)]
        var triangles = 0
        warm(carver)
        for (key, batch) in carver.batches.sorted(by: { $0.key < $1.key }) where !batch.corners.isEmpty {
            triangles += assemble(device, key, batch, base, common)
        }
        decals(device, carver)
        air(device, carver)
        puddles(device, carver)
        lamps(carver)
        survey.thin()
        let names = carver.tally.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        report = "\(triangles) triangles in \(chunks.count) cells, \(parts.values.reduce(0) { $0 + $1.count }) nodes, \(String(format: "%.1f", Double(memory + survey.bytes) / 1e6)) MB plus scans, \(lights.count) lights\n\(names)"
    }

    private func intrusions(_ carver: DressingCarver) -> [String] {
        var seen: Set<SIMD2<Int32>> = [], out: [String] = []
        for batch in carver.batches.values {
            for c in batch.corners {
                let p = P(c.x, c.z)
                guard DressingWays.routes.contains(where: { DressingWays.gap(p, $0.0, $0.1) < $0.2 * 0.8 }), carver.inside(p.x, p.y) else { continue }
                let rise = c.y - survey.ground(c.x, c.z, c.y + 0.3)
                if rise > 0.3 && rise < 1.9 && c.y - groundHeight(c.x, c.z) < 2.2, seen.insert(SIMD2(Int32(floor(c.x / 2)), Int32(floor(c.z / 2)))).inserted { out.append("vertex in a way at \(c.x), \(c.y), \(c.z)") }
            }
        }
        return out
    }

    private func clear() {
        node.childNodes.forEach { $0.removeFromParentNode() }
        chunks = []; feeds = []; fed = nil; settled = []; parts = [:]; solids = [:]; falls = [:]; lights = []; memory = 0
        eyeAt = V(repeating: .infinity)
    }

    private static var flame: String {
        let c = LightScale.linear(LightScale.flameKelvin)
        return "float3(\(c.x), \(c.y), \(c.z))"
    }

    private func solid() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor.gray
        if Scans.shared.bind(m, dressScans) {
            m.shaderModifiers = [.geometry: dressVertex, .surface: dressSurface.replacingOccurrences(of: "DRESS_FLAME", with: Dressing.flame)]
        } else {
            m.shaderModifiers = [.geometry: dressVertex, .surface: "#pragma varyings\nfloat4 dressTint;\n#pragma body\n_surface.diffuse = float4(in.dressTint.rgb * 0.16, 1.0);\n_surface.roughness = 0.75;\n_surface.metalness = 0.0;"]
        }
        prime(m)
        return m
    }

    private func shadow() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.colorBufferWriteMask = []
        m.writesToDepthBuffer = false
        m.shaderModifiers = [.geometry: dressVertex]
        prime(m)
        return m
    }

    private func prime(_ m: SCNMaterial) {
        m.setValue(NSNumber(value: Float(0)), forKey: "dressTime")
        m.setValue(NSNumber(value: Float(-1)), forKey: "dressFall")
        m.setValue(NSNumber(value: Float(1)), forKey: "dressBias")
        m.setValue(NSNumber(value: Float(wetness)), forKey: "dressWet")
        m.setValue(NSValue(scnVector4: SCNVector4(3, 1, 0, 0)), forKey: "dressAir")
        m.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 0)), forKey: "dressTravel")
    }

    private func warm(_ carver: DressingCarver) {
        let flames = carver.flames
        for key in Array(carver.batches.keys) {
            let parts = carver.batches[key]!.parts
            carver.batches[key]!.corners.withUnsafeMutableBufferPointer { corners in
                nonisolated(unsafe) let c = corners
                let survey = self.survey
                DispatchQueue.concurrentPerform(iterations: parts.count) { n in
                    guard let low = parts[n].index.min(), let high = parts[n].index.max() else { return }
                    let first = c[Int(low)], middle = V(first.x, first.y, first.z) + V(Float(first.pivot.x), Float(first.pivot.y), Float(first.pivot.z))
                    for f in flames {
                        let d = f.at + up * 0.25 - middle, far = simd_length(d)
                        if far > 11 || (far > 0.7 && survey.cast(f.at + up * 0.25, -d / far, far - 0.45, skip: true) != nil) { continue }
                        let force = f.power * Float(LightScale.flameCompression / LightScale.luxPerSceneUnit) * (f.real ? 0.15 : 1)
                        for i in Int(low)...Int(high) {
                            let v = c[i], q = f.at + up * 0.25 - V(v.x, v.y, v.z), l = max(0.3, simd_length(q)), m = V(Float(v.normal.x), Float(v.normal.y), Float(v.normal.z)) / 127
                            let lit = max(0, simd_dot(m, q / l) * 0.85 + 0.15) * force / (l * l) * (1 - ramp(6, 11, l))
                            c[i].mark.y = Float16(min(40, Float(v.mark.y) + lit))
                        }
                    }
                }
            }
        }
    }

    private func assemble(_ device: MTLDevice, _ key: String, _ batch: DressingBatch, _ base: SCNMaterial, _ common: SCNMaterial) -> Int {
        var low = V(repeating: .infinity), high = V(repeating: -.infinity)
        for c in batch.corners { let p = V(c.x, c.y, c.z); low = simd_min(low, p); high = simd_max(high, p) }
        let stride = MemoryLayout<DressingCorner>.stride, count = batch.corners.count
        guard let buffer = device.makeBuffer(bytes: batch.corners, length: count * stride, options: .storageModeShared) else { return 0 }
        func source(_ format: MTLVertexFormat, _ semantic: SCNGeometrySource.Semantic, _ path: PartialKeyPath<DressingCorner>, _ shift: Int = 0) -> SCNGeometrySource {
            SCNGeometrySource(buffer: buffer, vertexFormat: format, semantic: semantic, vertexCount: count, dataOffset: MemoryLayout<DressingCorner>.offset(of: path)! + shift, dataStride: stride)
        }
        let sources = [source(.float3, .vertex, \.x), source(.char4Normalized, .normal, \.normal), source(.uchar4Normalized, .color, \.tint), source(.float2, .texcoord, \.uv),
                       source(.half2, .texcoord, \.mark), source(.half2, .texcoord, \.pivot), source(.half2, .texcoord, \.pivot, 4)]
        let proxies = batch.parts.filter { $0.size < 0 }, core = batch.parts.filter { $0.size >= 0 && $0.size < 99 }.sorted { $0.size > $1.size }, fine = batch.parts.filter { $0.size >= 99 }
        var index: [UInt32] = proxies.flatMap { $0.index }
        var ends = [Int](repeating: index.count, count: Dressing.floors.count)
        var solidEnd = index.count
        for part in core {
            index += part.index
            for (k, f) in Dressing.floors.enumerated() where part.size >= f { ends[k] = index.count }
            if part.size >= 0.5 { solidEnd = index.count }
        }
        index += fine.flatMap { $0.index }
        guard let list = device.makeBuffer(bytes: index, length: index.count * 4, options: .storageModeShared) else { return 0 }
        memory += buffer.length + list.length
        let bounds = (SCNVector3(low - 0.6), SCNVector3(high + 0.6))
        func shape(_ end: Int, _ material: SCNMaterial) -> SCNGeometry {
            let element = SCNGeometryElement(buffer: list, primitiveType: .triangles, primitiveCount: index.count / 3, bytesPerIndex: 4)
            element.primitiveRange = NSRange(location: 0, length: end / 3)
            let g = SCNGeometry(sources: sources, elements: [element])
            g.materials = [material]
            g.boundingBox = bounds
            return g
        }
        let owned = survey.names.contains(key) && !key.isEmpty
        let skin = owned ? base.copy() as! SCNMaterial : base
        if owned { Scans.shared.bind(skin, dressScans); prime(skin) }
        let shade = owned ? shadow() : common
        let chunk = Chunk(key)
        chunk.shapes = [shape(index.count, skin)] + ends.map { shape(max($0, 3), skin) }
        chunk.counts = [index.count / 3] + ends.map { $0 / 3 }
        (chunk.low, chunk.high) = (low, high)
        chunk.node.name = "dressing \(key)"
        chunk.node.geometry = chunk.shapes[0]
        chunk.node.castsShadow = false
        node.addChildNode(chunk.node)
        var mine = [chunk.node]
        if solidEnd > 0 {
            let cast = SCNNode(geometry: shape(solidEnd, shade))
            cast.name = "dressing shade"
            cast.castsShadow = true
            node.addChildNode(cast)
            mine.append(cast)
        }
        parts[key, default: []] += mine
        if owned { feeds += [Feed(material: skin, wind: true, wet: true), Feed(material: shade, wind: true, wet: false)] }
        if owned { solids[key] = [skin, shade] }
        chunks.append(chunk)
        return index.count / 3
    }

    private struct Flat {
        var p: SIMD3<Float>
        var n: SIMD3<Float>
        var uv: SIMD2<Float>
        var mark: SIMD2<Float>
    }

    private func flat(_ v: [Flat], _ index: [UInt32], _ material: SCNMaterial, _ name: String, _ key: String, order: Int, pad: Float = 0.2) {
        if v.isEmpty { return }
        let data = v.withUnsafeBytes { Data($0) }, stride = MemoryLayout<Flat>.stride
        func source(_ s: SCNGeometrySource.Semantic, _ n: Int, _ path: PartialKeyPath<Flat>) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: s, vectorCount: v.count, usesFloatComponents: true, componentsPerVector: n, bytesPerComponent: 4, dataOffset: MemoryLayout<Flat>.offset(of: path)!, dataStride: stride)
        }
        let g = SCNGeometry(sources: [source(.vertex, 3, \.p), source(.normal, 3, \.n), source(.texcoord, 2, \.uv), source(.texcoord, 2, \.mark)], elements: [SCNGeometryElement(indices: index, primitiveType: .triangles)])
        g.materials = [material]
        var low = V(repeating: .infinity), high = V(repeating: -.infinity)
        for c in v { low = simd_min(low, c.p); high = simd_max(high, c.p) }
        g.boundingBox = (SCNVector3(low - pad), SCNVector3(high + pad))
        let n = SCNNode(geometry: g)
        n.name = name
        n.castsShadow = false
        n.renderingOrder = order
        node.addChildNode(n)
        parts[key, default: []].append(n)
        memory += data.count + index.count * 4
    }

    private func clearSheet(_ mode: SCNBlendMode, _ vertex: String, _ fragment: String) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = NSColor.white
        m.blendMode = mode
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        m.shaderModifiers = [.geometry: vertex, .fragment: fragment.replacingOccurrences(of: "DRESS_FLAME", with: Dressing.flame)]
        prime(m)
        feeds.append(Feed(material: m, wind: vertex == airVertex, wet: false))
        return m
    }

    private func decals(_ device: MTLDevice, _ carver: DressingCarver) {
        let material = clearSheet(.multiply, decalVertex, decalFragment)
        for f in carver.flames where !f.real && !f.bare {
            carver.cell = survey.names.contains(f.owner) ? f.owner : f.at.x < 0 ? "west glow" : "east glow"
            let y = survey.ground(f.at.x, f.at.z, f.at.y), rise = max(0.6, f.at.y - y)
            if rise < 4 {
                var half: Float = 4.2
                while half > 1.2 {
                    let spots = [P(-1, 1), P(1, 1), P(1, -1), P(-1, -1)].map { V(f.at.x + $0.x * half, 0, f.at.z + $0.y * half) }.map { V($0.x, survey.ground($0.x, $0.z, y + 1.2) + 0.03, $0.z) }
                    if spots.allSatisfy({ abs($0.y - y) < 0.25 }) { carver.decal(spots, 2, min(7, f.power * 0.12 / (rise * rise + 0.8))); break }
                    half *= 0.8
                }
            }
            for k in 0..<4 {
                let a = Float(k) * .pi / 2, way = V(sin(a), 0, cos(a))
                guard let h = survey.cast(f.at + up * 0.3, way, 2.4), abs(h.n.y) < 0.4, !h.rock else { continue }
                let out = simd_normalize(V(h.n.x, 0, h.n.z)), side = simd_cross(up, out)
                var half: Float = 2.6
                while half > 0.7 {
                    let q = [(-side - up), (side - up), (side + up), (up - side)].map { h.p + $0 * half }.map { survey.cast($0 + out * 0.8, -out, 1.6) }
                    if q.allSatisfy({ $0 != nil && simd_dot($0!.n, out) > 0.8 }) { carver.decal(q.map { $0!.p + out * 0.03 }, 2, min(8, f.power * 0.12 / (h.t * h.t + 0.5))); break }
                    half *= 0.78
                }
            }
        }
        for (key, list) in carver.marks {
            var v: [Flat] = [], index: [UInt32] = []
            for m in list {
                let k = UInt32(v.count), n = simd_normalize(simd_cross(m.p[1] - m.p[0], m.p[2] - m.p[0]))
                for i in 0..<4 { v.append(Flat(p: m.p[i], n: n, uv: m.uv[i], mark: SIMD2(m.kind, m.power))) }
                index += [k, k + 1, k + 2, k, k + 2, k + 3]
            }
            flat(v, index, material, "dressing marks", key, order: 6)
        }
    }

    private func air(_ device: MTLDevice, _ carver: DressingCarver) {
        let material = clearSheet(.alpha, airVertex, airFragment)
        func holder(_ name: String) -> String { survey.names.contains(name) ? name : "" }
        for key in survey.names {
        var v: [Flat] = [], index: [UInt32] = []
        func card(_ p: V, _ w: Float, _ h: Float, _ kind: Float, _ seed: Float, _ power: Float) {
            let k = UInt32(v.count)
            for c in [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)] { v.append(Flat(p: p, n: V(w, h, kind), uv: c, mark: SIMD2(seed, power))) }
            index += [k, k + 1, k + 2, k, k + 2, k + 3]
        }
        if key.isEmpty { for s in carver.smokes { for k in 0..<9 { card(s.at, s.size * 0.5, 0, 1, (Float(k) + carver.dice.unit() * 0.4) / 9, 0.34) } } }
        for s in carver.streams where holder(s.owner) == key {
            let steps = 7, speed = simd_length(P(s.out.x, s.out.z)), way = speed > 0.01 ? s.out / speed : V.zero, seed = carver.dice.unit()
            let time = (max(0.1, s.fall) / 4.905).squareRoot()
            for j in 0...steps {
                let t = Float(j) / Float(steps) * time, drop = 4.905 * t * t, p = s.at + way * speed * t - up * drop
                for side: Float in [-1, 1] { v.append(Flat(p: p, n: V(s.wide * (1 + drop * 0.16), 0, 2), uv: SIMD2(side, drop), mark: SIMD2(seed, 1))) }
                if j > 0 { let k = UInt32(v.count); index += [k - 4, k - 3, k - 1, k - 4, k - 1, k - 2] }
            }
            card(s.at + way * speed * time - up * (s.fall - 0.05), 0.24 + s.wide * 2, 0, 3, seed, 1)
        }
        for f in carver.flames where holder(f.owner) == key { for k in 0..<(f.bare ? 1 : 2) { card(f.at + V(Float(k) * 0.06 - 0.03, -0.08, 0), f.size * (k == 0 ? 0.62 : 0.45), f.size * (k == 0 ? 0.95 : 0.7), 0, carver.dice.unit(), 1) } }
        flat(v, index, material, "dressing air", key, order: 92, pad: 9)
        }
    }

    private func puddles(_ device: MTLDevice, _ carver: DressingCarver) {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor.black
        m.metalness.contents = 0.0
        m.roughness.contents = 0.06
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.shaderModifiers = [.geometry: decalVertex, .surface: """
        #pragma arguments
        float dressTime;
        #pragma varyings
        float2 markUV;
        float2 markKind;
        float3 markAt;
        #pragma transparent
        #pragma declaration
        static float2 poolHash(float2 p) { return fract(sin(float2(dot(p, float2(12.99, 78.23)), dot(p, float2(39.35, 11.13)))) * 4375.5); }
        static float poolCell(float2 p) {
            float2 c = floor(p), f = fract(p);
            f = f * f * (3.0 - 2.0 * f);
            return mix(mix(poolHash(c).x, poolHash(c + float2(1, 0)).x, f.x), mix(poolHash(c + float2(0, 1)).x, poolHash(c + 1.0).x, f.x), f.y);
        }
        #pragma body
        float rag = poolCell(in.markAt.xz * 1.7) * 0.6 + poolCell(in.markAt.xz * 5.3) * 0.4;
        float body = 1.0 - smoothstep(0.62, 0.80, length(in.markUV) + (rag - 0.5) * 0.85);
        float2 lean = float2(0.0);
        for (int k = 0; k < 2; ++k) {
            float2 cell = in.markAt.xz * (6.0 + float(k) * 3.0) + float(k) * 3.7;
            float2 seat = floor(cell);
            float clock = dressTime * 1.7 + poolHash(seat).x * 9.0, age = fract(clock);
            float2 d = fract(cell) - 0.5 - (poolHash(seat + floor(clock)) - 0.5) * 0.4;
            float ring = length(d) - age * 0.42;
            lean += d * (1.0 - smoothstep(0.0, 0.08, abs(ring))) * (1.0 - age) * 1.1;
        }
        _surface.normal = normalize(_surface.normal + (scn_frame.viewTransform * float4(lean.x, 0.0, lean.y, 0.0)).xyz);
        _surface.diffuse = float4(float3(0.018, 0.015, 0.012), body * 0.93);
        """, .fragment: "_output.color.rgb *= saturate(_surface.diffuse.a);"]
        prime(m)
        feeds.append(Feed(material: m, wind: false, wet: false))
        var v: [Flat] = [], index: [UInt32] = []
        for p in carver.pools {
            let k = UInt32(v.count), c = cos(p.turn), s = sin(p.turn)
            for q in [P(-1, 1), P(1, 1), P(1, -1), P(-1, -1)] {
                let d = q * p.r * 1.35
                v.append(Flat(p: p.at + V(d.x * c + d.y * s, 0, d.y * c - d.x * s), n: up, uv: q * 1.05, mark: .zero))
            }
            index += [k, k + 1, k + 2, k, k + 2, k + 3]
        }
        flat(v, index, m, "dressing puddles", "", order: 4)
    }

    private func lamps(_ carver: DressingCarver) {
        for f in carver.flames.filter(\.real).prefix(4) {
            let light = LightScale.flame(Double(f.power)), n = SCNNode()
            light.attenuationEndDistance = min(14, light.attenuationEndDistance)
            n.light = light
            n.simdPosition = f.at + up * 0.45
            n.name = "dressing fire"
            node.addChildNode(n)
            lights.append((light, Double(light.intensity), carver.dice.span(0, 9)))
        }
    }

    func update(_ time: Double, wind: SIMD2<Float>? = nil) {
        guard !feeds.isEmpty, time.isFinite else { return }
        var state = Air.shared.state
        if let wind { state.blow = wind; state.phase = Float(time.truncatingRemainder(dividingBy: Double(Air.wrap))) }
        writes = 0
        func put(_ m: SCNMaterial, _ value: Any, _ key: String) { m.setValue(value, forKey: key); writes += 1 }
        let bias = Float(0.45 + 0.55 * quality), wet = Float(wetness), last = fed
        let ticks = last?.time != time, blows = last?.air != state, scales = last?.bias != bias, soaks = abs((last?.wet ?? -9) - wet) > 0.004
        fed = (time, bias, soaks ? wet : last?.wet ?? wet, state)
        if ticks {
            let clock = NSNumber(value: Float(time.truncatingRemainder(dividingBy: 3600)))
            for f in feeds { put(f.material, clock, "dressTime") }
            for (light, power, seed) in lights { light.intensity = CGFloat(power * (1 + 0.07 * sin(time * 8.3 + Double(seed)) + 0.05 * sin(time * 13.7 + Double(seed) * 2))) }
            for (name, since) in falls where !settled.contains(name) {
                solids[name]?.forEach { put($0, NSNumber(value: Float(max(0, time - since))), "dressFall") }
                if time - since > 8 { settled.insert(name) }
            }
        }
        if blows {
            let blow = NSValue(scnVector4: SCNVector4(CGFloat(state.blow.x), CGFloat(state.blow.y), CGFloat(state.gust), CGFloat(state.phase))), travel = NSValue(scnVector4: SCNVector4(CGFloat(state.travel.x), CGFloat(state.travel.y), 0, 0))
            for f in feeds where f.wind { put(f.material, blow, "dressAir"); put(f.material, travel, "dressTravel") }
        }
        if scales { for f in feeds where f.wind { put(f.material, NSNumber(value: bias), "dressBias") } }
        if soaks { for f in feeds where f.wet { put(f.material, NSNumber(value: wet), "dressWet") } }
        look()
    }

    private func look() {
        if eye?.camera == nil {
            var top: SCNNode = node
            while let p = top.parent { top = p }
            eye = top.childNodes.first { $0.camera != nil } ?? top.childNode(withName: "eye", recursively: true)
        }
        guard let eye, let camera = eye.camera else { return }
        let from = eye.simdWorldPosition
        lock.lock()
        let news = answers
        answers = []
        lock.unlock()
        for (i, seen) in news where i < chunks.count {
            let c = chunks[i]
            c.unseen = seen ? 0 : min(9, c.unseen + 1)
            c.node.isHidden = c.unseen >= 2
        }
        let scale = Float(1964 / (2 * tan(camera.fieldOfView * .pi / 360))) * Float(0.45 + 0.55 * quality)
        if simd_distance(from, eyeAt) > 0.4 {
            eyeAt = from
            for c in chunks {
                let gap = simd_length(simd_max(simd_max(c.low - from, from - c.high), .zero)), dots = scale / max(0.6, gap)
                var tier = 0
                if dots < nearScale * 0.98 { tier = 1; for (k, f) in Dressing.floors.enumerated() where f * dots <= 1.4 { tier = k + 1 } }
                if tier != c.tier { c.tier = tier; c.node.geometry = c.shapes[tier] }
                if c.unseen > 0 && gap < 4 { c.unseen = 0; c.node.isHidden = false }
            }
        }
        if busy || chunks.isEmpty { return }
        busy = true
        let picks = (0..<min(4, chunks.count)).map { (turn + $0) % chunks.count }
        turn = (turn + picks.count) % chunks.count
        let boxes = picks.map { ($0, chunks[$0].low, chunks[$0].high) }
        let survey = self.survey
        queue.async { [weak self] in
            let result = boxes.map { i, low, high -> (Int, Bool) in
                for k in 0..<14 {
                    let s = V(k & 1 == 0 ? 0.04 : 0.96, k & 2 == 0 ? 0.25 : 1, k & 4 == 0 ? 0.04 : 0.96), t = k < 8 ? s : V(Float(k - 8) / 5, 0.98, k % 2 == 0 ? 0.35 : 0.65)
                    let p = low + (high - low) * t, d = p - from, far = simd_length(d)
                    if far < 6 || survey.cast(from, d / far, far - 1.5, skip: true) == nil { return (i, true) }
                }
                return (i, false)
            }
            guard let self else { return }
            self.lock.lock()
            self.answers += result
            self.lock.unlock()
            DispatchQueue.main.async { self.busy = false }
        }
    }

    func follow(_ time: Double) {
        for (name, holder) in zip(survey.names.dropFirst(), survey.holders) {
            let gone = holder.isHidden || holder.parent == nil
            if gone { remove(name, time: time) } else if falls[name] != nil { restore(name) }
        }
    }

    func remove(_ name: String, time: Double) {
        guard falls[name] == nil else { return }
        falls[name] = time
        for n in parts[name] ?? [] where n.name == "dressing marks" || n.name == "dressing air" { n.isHidden = true }
    }

    private func restore(_ name: String) {
        solids[name]?.forEach { $0.setValue(NSNumber(value: Float(-1)), forKey: "dressFall") }
        parts[name]?.forEach { $0.isHidden = false }
        falls[name] = nil
        settled.remove(name)
    }

    func reset() { Array(falls.keys).forEach(restore) }

    func spot(_ name: String) -> (SIMD3<Float>, SIMD3<Float>) {
        guard let f = feet.first(where: { $0.name == name }) else { return (V(0, 4, -6), V(0, 1, -20)) }
        for k in 0..<16 {
            let a = Float(k) * .pi / 8, p = f.p + V(sin(a) * 7, 0, cos(a) * 7), eye = V(p.x, survey.ground(p.x, p.z, f.p.y + 2) + 1.75, p.z)
            if survey.cast(eye, simd_normalize(f.p - eye), 9, skip: true) == nil && survey.cast(f.p + V(0, 0.8, 0), simd_normalize(eye - f.p), 6, skip: true) == nil { return (eye, f.p) }
        }
        return (f.p + V(0, 2, 7), f.p)
    }

    var drawn: (triangles: Int, calls: Int) {
        let shown = chunks.filter { !$0.node.isHidden }
        return (shown.reduce(0) { $0 + $1.counts[max(0, $1.tier)] }, node.childNodes.filter { $0.geometry != nil && !$0.isHidden }.count)
    }

    func faults() -> [String] {
        var out = blocks
        for f in feet where f.name != "putlog rows" {
            if ["stable", "smithy", "kitchen", "wounded", "well", "crane", "carpenters", "supplies", "guard shelter", "stair", "cart"].contains(f.name) {
                if !DressingWays.clear(f.p.x, f.p.z, 0) { out.append("\(f.name) blocks a way at \(f.p.x), \(f.p.z)") }
                let ground = survey.ground(f.p.x, f.p.z, f.p.y + 0.8)
                if abs(f.p.y - 1 - ground) > 0.5 { out.append("\(f.name) floats \(f.p.y - 1 - ground) m at \(f.p.x), \(f.p.z)") }
            }
        }
        if lights.count > 4 { out.append("\(lights.count) lights") }
        return out
    }
}

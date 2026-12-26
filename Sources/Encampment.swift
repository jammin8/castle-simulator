import AppKit
import Metal
import SceneKit
import simd

private typealias V3 = SIMD3<Float>

private struct CampDice {
    var state: UInt64
    mutating func unit() -> Float {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Float((z ^ (z >> 31)) >> 40) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    mutating func ball() -> V3 { V3(span(-1, 1), span(-1, 1), span(-1, 1)) }
}

private func campHash(_ n: Int) -> Float {
    var h = UInt32(truncatingIfNeeded: n) &* 747796405 &+ 2891336453
    h = ((h >> ((h >> 28) + 4)) ^ h) &* 277803737
    return Float(((h >> 22) ^ h) >> 8) / 16777216
}

private enum Skin {
    static let plank: Float = 0, bark: Float = 1, fresh: Float = 2, rings: Float = 3, canvas: Float = 4
    static let dyed: Float = 5, rope: Float = 6, iron: Float = 7, stone: Float = 8
}

private func campCode(_ layer: Float, _ shade: Float, _ grade: Int) -> Float {
    let v = layer + min(2.4, max(0, shade)) * 0.2
    return grade == 0 ? v : (grade == 1 ? -(v + 1) : v + 16)
}

private struct CampVertex {
    var point: V3
    var normal: V3
    var info: SIMD4<Float>
    var uv: SIMD2<Float>
}

private struct CampPacked {
    var x: Float
    var y: Float
    var z: Float
    var normal: SIMD4<Int8>
    var info: SIMD4<Float16>
    var uv: SIMD2<Float>

    init(_ p: V3, _ n: V3, _ i: SIMD4<Float>, _ t: SIMD2<Float>) {
        x = p.x
        y = p.y
        z = p.z
        let q = n * 127
        normal = SIMD4(Int8(truncatingIfNeeded: Int32(q.x)), Int8(truncatingIfNeeded: Int32(q.y)), Int8(truncatingIfNeeded: Int32(q.z)), 0)
        info = SIMD4<Float16>(i)
        uv = t
    }
}

private struct CampRaw {
    var x: Float
    var y: Float
    var z: Float
    var normal: SIMD4<Int8>
    var code: Float
    var shade: Float
    var u: Float
    var v: Float

    init(_ s: CampVertex) {
        x = s.point.x
        y = s.point.y
        z = s.point.z
        let q = s.normal * 127
        normal = SIMD4(Int8(truncatingIfNeeded: Int32(q.x)), Int8(truncatingIfNeeded: Int32(q.y)), Int8(truncatingIfNeeded: Int32(q.z)), 0)
        code = s.info.x
        shade = s.info.y
        u = s.uv.x
        v = s.uv.y
    }

    var point: V3 { V3(x, y, z) }
    var way: V3 { V3(Float(normal.x), Float(normal.y), Float(normal.z)) / 127 }
    var uv: SIMD2<Float> { SIMD2(u, v) }
}

private struct CampWeld: Hashable {
    let a: SIMD4<Int32>
    let b: SIMD4<Int32>
    init(_ v: CampVertex) {
        let p = v.point * 8192, n = v.normal * 96, t = v.uv * 4096
        a = SIMD4(Int32(p.x), Int32(p.y), Int32(p.z), Int32(n.x) &* 256 &+ Int32(n.y))
        b = SIMD4(Int32(n.z), Int32(t.x), Int32(t.y), Int32(v.info.x) &* 4096 &+ Int32(v.info.y * 512))
    }
}

private struct CampSolid {
    var vertices: [CampVertex] = []
    var indices: [UInt32] = []

    mutating func face(_ p: [V3], _ n: [V3], _ t: [SIMD2<Float>], _ layer: Float, _ shade: Float) {
        let start = UInt32(vertices.count)
        let sum = n.reduce(V3.zero, +)
        let turn = simd_cross(p[1] - p[0], p[2] - p[0])
        for k in p.indices { vertices.append(CampVertex(point: p[k], normal: n[k], info: SIMD4(layer, shade, 0, 0), uv: t[k])) }
        let back = simd_dot(turn, sum) < 0
        for k in 1..<(p.count - 1) {
            let b = start + UInt32(k), c = b + 1
            indices += back ? [start, c, b] : [start, b, c]
        }
    }

    mutating func flat(_ p: [V3], out: V3, _ t: [SIMD2<Float>], _ layer: Float, _ shade: Float) {
        var n = simd_cross(p[1] - p[0], p[2] - p[0])
        if p.count > 3, simd_length_squared(n) < 1e-12 { n = simd_cross(p[2] - p[0], p[3] - p[0]) }
        n = simd_length_squared(n) > 1e-14 ? simd_normalize(n) : out
        if simd_dot(n, out) < 0 { n = -n }
        face(p, [V3](repeating: n, count: p.count), t, layer, shade)
    }

    mutating func join(_ s: CampSolid, _ at: V3 = .zero, _ turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) {
        let start = UInt32(vertices.count)
        for var v in s.vertices {
            v.point = turn.act(v.point) + at
            v.normal = turn.act(v.normal)
            vertices.append(v)
        }
        indices += s.indices.map { $0 + start }
    }

    mutating func box(_ c: V3, _ h: V3, _ layer: Float, _ shade: Float, _ scale: Float = 1.1, turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) {
        let axes = [V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)]
        for a in 0..<3 {
            let u = axes[(a + 1) % 3], v = axes[(a + 2) % 3]
            let long = h[(a + 1) % 3] > h[(a + 2) % 3]
            for sign: Float in [-1, 1] {
                let o = axes[a] * h[a] * sign
                let p = [o - u * h - v * h, o + u * h - v * h, o + u * h + v * h, o - u * h + v * h]
                let t = p.map { q -> SIMD2<Float> in
                    let i = simd_dot(q, u) * scale, j = simd_dot(q, v) * scale
                    return (long ? SIMD2(j, i) : SIMD2(i, j)) + SIMD2(c.x + c.y * 0.7, c.z + c.y * 0.3)
                }
                face(p.map { turn.act($0) + c }, [V3](repeating: turn.act(axes[a] * sign), count: 4), t, layer, shade)
            }
        }
    }

    mutating func lathe(_ profile: [SIMD2<Float>], _ sides: Int, _ layer: Float, _ shade: Float, _ scale: Float = 1.2, wobble: Float = 0) {
        var run: Float = 0
        for k in 0..<(profile.count - 1) {
            let a = profile[k], b = profile[k + 1]
            let d = b - a
            let length = simd_length(d)
            if length < 1e-5 { continue }
            let slope = SIMD2(d.y, -d.x) / length
            for s in 0..<sides {
                let i = Float(s) / Float(sides) * 2 * .pi, j = Float(s + 1) / Float(sides) * 2 * .pi
                let ra = 1 + wobble * (campHash(s * 7 + k) - 0.5), rb = 1 + wobble * (campHash(((s + 1) % sides) * 7 + k) - 0.5)
                func at(_ q: SIMD2<Float>, _ angle: Float, _ w: Float) -> V3 { V3(cos(angle) * q.x * w, q.y, sin(angle) * q.x * w) }
                func normal(_ angle: Float) -> V3 { V3(cos(angle) * slope.x, slope.y, sin(angle) * slope.x) }
                let r = max(a.x, b.x) * scale
                face([at(a, i, ra), at(b, i, ra), at(b, j, rb), at(a, j, rb)], [normal(i), normal(i), normal(j), normal(j)],
                     [SIMD2(i * r, run * scale), SIMD2(i * r, (run + length) * scale), SIMD2(j * r, (run + length) * scale), SIMD2(j * r, run * scale)], layer, shade)
            }
            run += length
        }
    }

    mutating func hoop(_ radius: Float, _ width: Float, _ thick: Float, _ sides: Int, _ layer: Float, _ shade: Float) {
        lathe([SIMD2(radius, -width / 2), SIMD2(radius, width / 2)].reversed(), sides, layer, shade)
        lathe([SIMD2(radius + thick, -width / 2), SIMD2(radius + thick, width / 2)], sides, layer, shade)
        lathe([SIMD2(radius, -width / 2), SIMD2(radius + thick, -width / 2)], sides, layer, shade)
        lathe([SIMD2(radius + thick, width / 2), SIMD2(radius, width / 2)], sides, layer, shade)
    }

    mutating func cord(_ path: [V3], _ radius: Float, _ layer: Float = Skin.rope, _ shade: Float = 1, sides: Int = 5, taper: Float = 1) {
        var run: Float = 0
        var rings: [[(V3, V3)]] = []
        for k in path.indices {
            let d = simd_normalize(path[min(k + 1, path.count - 1)] - path[max(0, k - 1)])
            let u = simd_normalize(simd_cross(d, abs(d.y) < 0.9 ? V3(0, 1, 0) : V3(1, 0, 0)))
            let v = simd_cross(d, u)
            let r = radius * (1 + (taper - 1) * Float(k) / Float(max(1, path.count - 1)))
            rings.append((0...sides).map { s in
                let a = Float(s) / Float(sides) * 2 * .pi
                let n = u * cos(a) + v * sin(a)
                return (path[k] + n * r, n)
            })
        }
        let around = layer == Skin.rope ? Float(1) : max(1, radius * 6)
        for k in 0..<(path.count - 1) {
            let next = run + simd_distance(path[k], path[k + 1]) * (layer == Skin.rope ? 0.16 / max(radius, 0.01) * 0.6 : 1.1)
            for s in 0..<sides {
                let a = rings[k][s], b = rings[k][s + 1], c = rings[k + 1][s + 1], d = rings[k + 1][s]
                let x = Float(s) / Float(sides) * around, y = Float(s + 1) / Float(sides) * around
                face([a.0, b.0, c.0, d.0], [a.1, b.1, c.1, d.1], [SIMD2(x, run), SIMD2(y, run), SIMD2(y, next), SIMD2(x, next)], layer, shade)
            }
            run = next
        }
    }

    static func rock(_ size: V3, _ dice: inout CampDice, _ shade: Float, detail: Int = 1) -> CampSolid { boulder(size, &dice, shade, detail: detail).0 }

    static func boulder(_ size: V3, _ dice: inout CampDice, _ shade: Float, detail: Int = 1) -> (CampSolid, CampSolid) {
        let g: Float = 1.618
        let corners = [V3(-1, g, 0), V3(1, g, 0), V3(-1, -g, 0), V3(1, -g, 0), V3(0, -1, g), V3(0, 1, g), V3(0, -1, -g), V3(0, 1, -g), V3(g, 0, -1), V3(g, 0, 1), V3(-g, 0, -1), V3(-g, 0, 1)].map { simd_normalize($0) }
        let faces = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
                     3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
        let plain = stride(from: 0, to: 60, by: 3).map { [corners[faces[$0]], corners[faces[$0 + 1]], corners[faces[$0 + 2]]] }
        var list = plain
        for _ in 0..<detail {
            list = list.flatMap { t -> [[V3]] in
                let a = simd_normalize(t[0] + t[1]), b = simd_normalize(t[1] + t[2]), c = simd_normalize(t[2] + t[0])
                return [[t[0], a, c], [t[1], b, a], [t[2], c, b], [a, b, c]]
            }
        }
        let cuts = (0..<7).map { _ in (simd_normalize(dice.ball() + V3(0.01, 0, 0)), dice.span(0.62, 0.9)) }
        let phase = dice.unit() * 9
        func shape(_ d: V3) -> V3 {
            var p = d * (1 + 0.07 * sin(d.x * 5 + phase) * sin(d.z * 4 - phase))
            for (n, limit) in cuts { p -= n * max(0, simd_dot(p, n) - limit) * 0.92 }
            return p * size
        }
        func carve(_ list: [[V3]]) -> CampSolid {
        var solid = CampSolid()
        for t in list {
            let p = t.map(shape)
            let hard = simd_normalize(simd_cross(p[1] - p[0], p[2] - p[0]) + V3(1e-7, 0, 0))
            let out = simd_dot(hard, t[0]) < 0 ? -hard : hard
            let n = t.map { simd_normalize(out * 1.4 + $0 * 0.6) }
            let a = abs(out)
            let uv = p.map { q -> SIMD2<Float> in a.y > a.x && a.y > a.z ? SIMD2(q.x, q.z) : (a.x > a.z ? SIMD2(q.z, q.y) : SIMD2(q.x, q.y)) }
            solid.face(p, n, uv.map { $0 * 1.2 + SIMD2(phase, phase * 0.37) }, Skin.stone, shade)
        }
        return solid
        }
        return (carve(list), carve(plain))
    }
}

private struct CampPiece {
    var batch: Int
    var first = 0
    var count = 0
    var position: V3
    var turn: simd_quatf
    var restPosition: V3
    var restTurn: simd_quatf
    var localPosition: V3
    var localTurn: simd_quatf
    var plane = V3.zero
    var full = 0..<0
    var lite = 0..<0
    var grade: Float = 0
    var rank = 0
    var half: V3
    var points: Range<Int> = 0..<0
    var spine: V3
    var thick: Float
    var mass: Float
    var owner: Int
    var fixed = false
    var loose = false
    var body = -1
    var sheet = -1
    var stem = -1
    var burn: Float = 1
    var char: Float = 0
    var glow: Float = 0
    var dirty = 0
    var hurry = false
    var touched = false
}

private struct CampBond {
    var a: Int
    var b: Int
    var point: V3
    var local: V3
    var strength: Float
    var root: Bool
    var broken = false
}

private struct CampSheet {
    var first: Int
    var columns: Int
    var rows: Int
    var piece: Int
    var layer: Float
    var shade: Float
    var sway: Float
    var scale: SIMD2<Float>
    var offset: SIMD2<Float>
}

private struct CampPin {
    var particle: Int
    var piece: Int
    var local: V3
    var strength: Float
    var broken = false
}

private struct CampLink {
    var a: Int
    var b: Int
    var length: Float
}

private struct CampCloth {
    var owner: Int
    var particles: Range<Int>
    var links: Range<Int>
    var pins: Range<Int>
    var sheets: Range<Int>
    var props: [Int]
    var active = false
    var calm: Float = 0
    var age: Float = 0
}

private struct CampProfile {
    var section: [SIMD2<Float>]
    var smooth: Bool
    var layer: Float

    static func board(_ w: Float, _ d: Float) -> CampProfile {
        let a = w / 2, b = d / 2, c = min(a, b) * 0.32
        return CampProfile(section: [SIMD2(a, -b + c), SIMD2(a, b - c), SIMD2(a - c, b), SIMD2(a / 3, b), SIMD2(-a / 3, b), SIMD2(-a + c, b),
                                     SIMD2(-a, b - c), SIMD2(-a, -b + c), SIMD2(-a + c, -b), SIMD2(-a / 3, -b), SIMD2(a / 3, -b), SIMD2(a - c, -b)], smooth: false, layer: Skin.plank)
    }

    static func log(_ r: Float, _ layer: Float = Skin.bark, sides wanted: Int? = nil, seed: Int = 0) -> CampProfile {
        let sides = wanted ?? (r < 0.09 ? 8 : 12)
        return CampProfile(section: (0..<sides).map { k in
            let a = Float(k) / Float(sides) * 2 * .pi
            return SIMD2(cos(a), sin(a)) * r * (0.93 + 0.14 * campHash(seed * 31 + k))
        }, smooth: true, layer: layer)
    }
}

private enum CampEnd {
    case sawn, snapped, pointed(Float)
}

private final class CampForge {
    var solids: [CampSolid]
    var pieces: [CampPiece] = []
    var points: [V3] = []
    var bonds: [CampBond] = []
    var particles: [V3] = []
    var links: [CampLink] = []
    var pins: [CampPin] = []
    var sheets: [CampSheet] = []
    var cloths: [CampCloth] = []
    var things: [Range<Int>] = []
    var thingBonds: [Range<Int>] = []
    var thingCloths: [Range<Int>] = []
    var dice = CampDice(state: 7)
    var base = V3.zero
    var yaw = simd_quatf(angle: 0, axis: V3(0, 1, 0))
    var owner = 0
    var batch = 0
    static let leaves = 1

    init() { solids = [CampSolid](repeating: CampSolid(), count: 2) }

    func world(_ p: V3) -> V3 { base + yaw.act(p) }

    @discardableResult
    func add(_ whole: CampSolid, lite: CampSolid? = nil, cloth: [UInt32]? = nil, strip: Int? = nil, at: V3, turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), mass: Float, fixed: Bool = false, loose: Bool = false,
             points custom: [V3]? = nil, thick: Float? = nil, burn: Float = 1, batch chosen: Int? = nil, sheet: Bool = false) -> Int {
        let slot = chosen ?? batch
        var solid = whole, simple = lite
        let row = Float(strip ?? Int(dice.unit() * 8.99))
        func dress(_ s: inout CampSolid, _ grade: Int) {
            for i in s.vertices.indices {
                let v = s.vertices[i].info
                if v.x == Skin.plank { s.vertices[i].uv.x += 8 + 16 * row }
                s.vertices[i].info = SIMD4(campCode(v.x, v.y, grade), 0, 0, 0)
            }
        }
        if slot != CampForge.leaves {
            dress(&solid, lite == nil ? 2 : 0)
            if simple != nil { dress(&simple!, 1) }
        }
        var low = V3(repeating: 100), high = V3(repeating: -100)
        for v in solid.vertices {
            low = simd_min(low, v.point)
            high = simd_max(high, v.point)
        }
        if solid.vertices.isEmpty { low = .zero; high = .zero }
        let middle = custom == nil ? (low + high) / 2 : .zero
        let half = simd_max((high - low) / 2, V3(repeating: 0.01))
        let rotation = simd_normalize(yaw * turn)
        let place = world(at + turn.act(middle))
        let axis = half.x >= half.y && half.x >= half.z ? 0 : (half.y >= half.z ? 1 : 2)
        var others = [half.x, half.y, half.z]
        let long = others.remove(at: axis)
        let radius = thick ?? min(max(others.min()!, 0.02), 0.6)
        var spine = V3.zero
        spine[axis] = max(0, long - radius)
        var p = CampPiece(batch: slot, position: place, turn: rotation, restPosition: place, restTurn: rotation, localPosition: place, localTurn: rotation, half: half, spine: spine, thick: radius, mass: mass, owner: owner)
        p.fixed = fixed
        p.loose = loose
        p.burn = burn * dice.span(0.8, 1.15)
        let begin = points.count
        if let custom { points += custom } else {
            for i in 0..<8 { points.append(V3(i & 1 == 0 ? -half.x : half.x, i & 2 == 0 ? -half.y : half.y, i & 4 == 0 ? -half.z : half.z) * V3(repeating: 0.94)) }
        }
        p.points = begin..<points.count
        p.first = solids[slot].vertices.count
        let sizes = [half.x, half.y, half.z].sorted()
        p.grade = 2 * (sizes[1] * sizes[2]).squareRoot()
        func keep(_ list: [UInt32]) -> Range<Int> {
            let from = solids[slot].indices.count
            solids[slot].indices += list
            return from..<solids[slot].indices.count
        }
        if sheet {
            p.count = solid.vertices.count
            solids[slot].vertices += solid.vertices
            p.full = keep(solid.indices.map { $0 + UInt32(p.first) })
            p.lite = cloth.map { c in keep(c.map { $0 + UInt32(p.first) }) } ?? p.full
        } else {
            func store(_ solid: CampSolid) -> ([UInt32], [UInt32]) {
                var seen: [CampWeld: UInt32] = [:]
                seen.reserveCapacity(solid.vertices.count)
                var map: [UInt32] = []
                map.reserveCapacity(solid.vertices.count)
                for var v in solid.vertices {
                    v.point -= middle
                    let key = CampWeld(v)
                    if let old = seen[key] { map.append(old); continue }
                    let fresh = UInt32(solids[slot].vertices.count)
                    seen[key] = fresh
                    map.append(fresh)
                    solids[slot].vertices.append(v)
                }
                return (solid.indices.map { map[Int($0)] }, map)
            }
            let (whole, map) = store(solid)
            p.full = keep(whole)
            if let simple { p.lite = keep(store(simple).0) } else if let cloth { p.lite = keep(cloth.map { map[Int($0)] }) } else { p.lite = p.full }
            p.count = solids[slot].vertices.count - p.first
        }
        pieces.append(p)
        return pieces.count - 1
    }

    func bond(_ a: Int, _ b: Int, at: V3, _ strength: Float = 1, root: Bool = false) {
        bonds.append(CampBond(a: a, b: b, point: world(at), local: world(at), strength: strength * dice.span(0.8, 1.25), root: root))
    }

    func frame(_ a: V3, _ b: V3, wide: V3) -> simd_quatf {
        let y = simd_normalize(b - a)
        var x = wide - y * simd_dot(wide, y)
        if simd_length_squared(x) < 1e-5 { x = simd_cross(y, V3(0.3, 0.2, 1)) }
        x = simd_normalize(x)
        return simd_quatf(simd_float3x3(columns: (x, y, simd_cross(x, y))))
    }

    @discardableResult
    func timber(_ a: V3, _ b: V3, _ profile: CampProfile, wide: V3 = V3(1, 0, 0), cuts: [Float] = [], shade: Float = 1, taper: Float = 1, bend: Float = 0,
                ends: (CampEnd, CampEnd) = (.sawn, .sawn), density: Float = 620, fixedFirst: Bool = false, loose: Bool = false, joint: Float = 1, rootJoint: Bool = false,
                scale: Float = 1.1, rings: Int = 1, jag: Float = 0.13, extra: ((Float, Float) -> (CampSolid, CampSolid))? = nil) -> [Int] {
        let length = simd_distance(a, b)
        let turn = frame(a, b, wide: wide)
        let m = profile.section.count
        let drift = SIMD2(dice.unit(), dice.unit())
        let phase = dice.unit() * 6
        let row = Int(dice.unit() * 8.99)
        let flat = !profile.smooth && profile.layer == Skin.plank
        let broad = profile.section.map { $0.x }.max()! * 2, thin = profile.section.map { $0.y }.max()! * 2
        func across(_ k: Int) -> Float {
            let q = profile.section[k % m]
            return flat ? (q.x / broad + 0.5) * 0.44 + (q.y / thin + 0.5) * 0.04 + 0.01 : perimeter[k] * scale + drift.x
        }
        var perimeter: [Float] = [0]
        let outer = profile.section.map { simd_length($0) }.max()!
        func offset(_ y: Float) -> SIMD2<Float> { bend == 0 ? .zero : SIMD2(sin(y / length * 3.1 + phase), cos(y / length * 2.3 + phase)) * bend }
        func ring(_ k: Int, _ y: Float) -> V3 {
            let t = max(0, min(1, y / length))
            let q = profile.section[k % m] * (1 + (taper - 1) * t) + offset(y)
            return V3(q.x, y, q.y)
        }
        var levels: [[Float]] = [[Float](repeating: 0, count: m)]
        for cut in cuts {
            var tear = (0..<m).map { _ in dice.span(-jag, jag) }
            tear = tear.indices.map { $0 % 3 == 0 ? tear[$0] * 1.7 : tear[$0] }
            levels.append(tear.map { cut + $0 })
        }
        levels.append([Float](repeating: length, count: m))
        for k in 0..<m { perimeter.append(perimeter[k] + simd_distance(profile.section[k], profile.section[(k + 1) % m])) }
        var made: [Int] = []
        for part in 0..<(levels.count - 1) {
            let low = levels[part], high = levels[part + 1]
            var solid = CampSolid()
            for k in 0..<m {
                let j = (k + 1) % m
                let edge = profile.section[j] - profile.section[k]
                let hard = simd_normalize(V3(edge.y, 0, -edge.x))
                let sideNormal = simd_dot(hard, V3(profile.section[k].x + profile.section[j].x, 0, profile.section[k].y + profile.section[j].y)) < 0 ? -hard : hard
                let na = profile.smooth ? simd_normalize(V3(profile.section[k].x, 0, profile.section[k].y)) : sideNormal
                let nb = profile.smooth ? simd_normalize(V3(profile.section[j].x, 0, profile.section[j].y)) : sideNormal
                for r in 0..<rings {
                    let s = Float(r) / Float(rings), t = Float(r + 1) / Float(rings)
                    let y0 = low[k] + (high[k] - low[k]) * s, y1 = low[k] + (high[k] - low[k]) * t
                    let w0 = low[j] + (high[j] - low[j]) * s, w1 = low[j] + (high[j] - low[j]) * t
                    let u = across(k), v = across(k + 1)
                    solid.face([ring(k, y0), ring(k, y1), ring(j, w1), ring(j, w0)], [na, na, nb, nb],
                               [SIMD2(u, y0 * scale + drift.y), SIMD2(u, y1 * scale + drift.y), SIMD2(v, w1 * scale + drift.y), SIMD2(v, w0 * scale + drift.y)], profile.layer, shade)
                }
            }
            func cap(_ y: [Float], _ sign: Float, _ kind: CampEnd) {
                let center = V3(offset(y[0]).x, y.reduce(0, +) / Float(m), offset(y[0]).y)
                let out = V3(0, sign, 0)
                switch kind {
                case .sawn:
                    for k in 0..<m {
                        let p = [center, ring(k, y[k]), ring(k + 1, y[(k + 1) % m])]
                        solid.flat(p, out: out, p.map { q in SIMD2(0.5 + (q.x - center.x) / outer * 0.46, 0.5 + (q.z - center.z) / outer * 0.46) }, profile.smooth ? Skin.rings : Skin.fresh, shade * (profile.smooth ? 0.85 : 0.6))
                    }
                case .pointed(let height):
                    let tip = center + out * height
                    for k in 0..<m {
                        let p = [ring(k, y[k]), ring(k + 1, y[(k + 1) % m]), tip]
                        let mid = (p[0] + p[1]) / 2 - center
                        solid.flat(p, out: mid + out * 0.2, [SIMD2(Float(k) * 0.1, 0), SIMD2(Float(k + 1) * 0.1, 0), SIMD2(Float(k) * 0.1 + 0.05, height)], Skin.fresh, shade * 0.78)
                    }
                case .snapped:
                    var inner: [V3] = []
                    for k in 0..<m {
                        let q = ring(k, y[k]) - center
                        let spike = sign * (k % 2 == 0 ? dice.span(0.04, 0.24) : dice.span(-0.1, 0.03)) * min(1, jag * 8)
                        inner.append(center + V3(q.x * dice.span(0.45, 0.72), q.y * 0.6 + spike, q.z * dice.span(0.45, 0.72)))
                    }
                    let heart = center - out * 0.06
                    for k in 0..<m {
                        let j = (k + 1) % m
                        let a = ring(k, y[k]), b = ring(k + 1, y[j])
                        func uv(_ q: V3) -> SIMD2<Float> { SIMD2((q.x + q.z) * 1.7 + drift.x, q.y * 1.3 + drift.y) }
                        solid.flat([a, b, inner[j]], out: out, [uv(a), uv(b), uv(inner[j])], Skin.fresh, 0.95)
                        solid.flat([a, inner[j], inner[k]], out: out, [uv(a), uv(inner[j]), uv(inner[k])], Skin.fresh, 0.85)
                        solid.flat([inner[k], inner[j], heart], out: out, [uv(inner[k]), uv(inner[j]), uv(heart)], Skin.fresh, 0.7)
                    }
                }
            }
            cap(low, -1, part == 0 ? ends.0 : .snapped)
            cap(high, 1, part == levels.count - 2 ? ends.1 : .snapped)
            let l = low.reduce(0, +) / Float(m), h = high.reduce(0, +) / Float(m)
            var lite = CampSolid()
            let ring4 = profile.smooth ? (0..<6).map { $0 * m / 6 } : [0, 2, 5, 7, 8, 11].filter { $0 < m }
            for (i, k) in ring4.enumerated() {
                let next = i + 1 < ring4.count ? ring4[i + 1] : ring4[0] + m
                let a = profile.section[k], b = profile.section[next % m]
                let mid = simd_normalize(V3(a.x + b.x, 0, a.y + b.y) + V3(1e-5, 0, 0))
                let na = profile.smooth ? simd_normalize(V3(a.x, 0, a.y)) : mid, nb = profile.smooth ? simd_normalize(V3(b.x, 0, b.y)) : mid
                let u = across(k), v = across(next)
                lite.face([ring(k, l), ring(k, h), ring(next, h), ring(next, l)], [na, na, nb, nb],
                          [SIMD2(u, l * scale + drift.y), SIMD2(u, h * scale + drift.y), SIMD2(v, h * scale + drift.y), SIMD2(v, l * scale + drift.y)], profile.layer, shade)
                for (y, sign, kind) in [(l, Float(-1), part == 0 ? ends.0 : .snapped), (h, 1, part == levels.count - 2 ? ends.1 : .snapped)] {
                    var tall: Float = 0
                    var skin = Skin.fresh
                    if case .pointed(let height) = kind { tall = height }
                    if case .sawn = kind, profile.smooth { skin = Skin.rings }
                    let tip = V3(offset(y).x, y + sign * tall, offset(y).y)
                    lite.flat([ring(k, y), ring(next, y), tip], out: V3(0, sign, 0) + mid * (tall > 0 ? 3 : 0), [SIMD2(0.1, 0), SIMD2(0.3, 0), SIMD2(0.2, max(0.1, tall))], skin, shade * 0.75)
                }
            }
            if let extra {
                let more = extra(l, h)
                solid.join(more.0)
                lite.join(more.1)
            }
            let area = profile.smooth ? Float.pi * outer * outer * 0.9 : abs(profile.section.map { $0.x }.max()! * profile.section.map { $0.y }.max()! * 4)
            let fixed = fixedFirst && part == 0
            made.append(add(solid, lite: lite, strip: row, at: a, turn: turn, mass: max(0.4, area * (h - l) * density), fixed: fixed, loose: loose))
            pieces[made[part]].stem = made[0]
            if part > 0 { bond(made[part - 1], made[part], at: a + turn.act(V3(0, l, 0)), joint, root: rootJoint && part == 1) }
        }
        return made
    }

    func nearest(_ list: [Int], _ p: V3) -> Int {
        let q = world(p)
        func gap(_ i: Int) -> Float {
            let piece = pieces[i]
            let d = piece.restTurn.inverse.act(q - piece.restPosition)
            return simd_length(simd_max(abs(d) - piece.half, .zero)) + simd_length(d) * 0.01
        }
        return list.min { gap($0) < gap($1) }!
    }

    func begin(_ index: Int, _ kind: CampKind) {
        owner = index
        dice = CampDice(state: UInt64(index &* 7919 &+ 1301))
        let start = pieces.count, joints = bonds.count, clothStart = cloths.count
        switch kind {
        case .tent: tent()
        case .wagon: wagon()
        case .barrel: barrel(pitch: false)
        case .pitch: barrel(pitch: true)
        case .timber: stack()
        case .campfire: hearth()
        case .standard: standard()
        case .mantlet: mantlet()
        case .palisade: palisade()
        case .stakes: stakes()
        case .cart: cart()
        case .brazier: brazier()
        case .stones: heap()
        case .tree: tree()
        }
        let order = (start..<pieces.count).sorted { a, b in
            func low(_ p: CampPiece) -> Float { (p.sheet >= 0 ? 90 : 0) + p.localPosition.y - simd_length(p.localTurn.act(p.spine) * V3(0, 1, 0)) }
            let p = pieces[a], q = pieces[b]
            let u = p.stem < 0 ? low(p) : low(pieces[p.stem]), v = q.stem < 0 ? low(q) : low(pieces[q.stem])
            return u == v ? a < b : u < v
        }
        for (rank, i) in order.enumerated() { pieces[i].rank = rank }
        things.append(start..<pieces.count)
        thingCloths.append(clothStart..<cloths.count)
        thingBonds.append(joints..<bonds.count)
    }

    private func band(_ y: Float, _ r: Float, depth: Float) -> CampSolid {
        var s = CampSolid()
        for k in 0..<6 {
            let a = Float(k) / 6 * 2 * Float.pi, b = Float(k + 1) / 6 * 2 * Float.pi
            func at(_ t: Float, _ up: Float) -> V3 { V3(cos(t) * (r + 0.026), y + up + sin(t) * 0.03, sin(t) * (r + 0.026 + (sin(t) > 0.01 ? depth : 0))) }
            let na = V3(cos(a), 0, sin(a)), nb = V3(cos(b), 0, sin(b))
            s.face([at(a, -0.06), at(a, 0.06), at(b, 0.06), at(b, -0.06)], [na, na, nb, nb], [SIMD2(Float(k), 0), SIMD2(Float(k), 1), SIMD2(Float(k + 1), 1), SIMD2(Float(k + 1), 0)], Skin.rope, 0.85)
        }
        return s
    }

    private func lash(_ y: Float, _ r: Float, depth: Float) -> CampSolid {
        var s = CampSolid()
        for turn in 0..<3 {
            var path: [V3] = []
            for k in 0...8 {
                let a = Float(k) / 8 * 2 * Float.pi
                path.append(V3(cos(a) * (r + 0.015), y + Float(turn - 1) * 0.04 + sin(a) * 0.03, sin(a) * (r + 0.015 + (sin(a) > 0 ? depth : 0))))
            }
            s.cord(path, 0.021, sides: 4)
        }
        return s
    }

    private func mantlet() {
        let lean: Float = 0.16
        func at(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(x, y * cos(lean) + 0.03, y * sin(lean) + z) }
        var planks: [[Int]] = []
        for i in 0..<5 {
            let x = Float(i - 2) * 0.445
            let height = 1.92 + dice.span(-0.1, 0.12)
            planks.append(timber(at(x, 0, 0), at(x, height, 0), .board(0.425, 0.095), cuts: [dice.span(0.72, 1.24)], shade: dice.span(0.72, 1.08), joint: 1.1, rings: 1) { low, high in
                var s = CampSolid(), t = CampSolid()
                for y: Float in [0.36, 1.52] where y > low + 0.12 && y < high - 0.12 {
                    for z: Float in [-1, 1] where z < 0 { t.flat([V3(-0.219, y - 0.045, -0.066), V3(-0.219, y + 0.045, -0.066), V3(0.219, y + 0.045, -0.066), V3(0.219, y - 0.045, -0.066)], out: V3(0, 0, z), [SIMD2(0, 0), SIMD2(0, 0.1), SIMD2(0.48, 0.1), SIMD2(0.48, 0)], Skin.iron, 0.95) }
                    s.box(V3(0, y, -0.056), V3(0.219, 0.045, 0.012), Skin.iron, 0.95)
                    for side: Float in [-0.12, 0.12] { s.box(V3(side, y, -0.072), V3(0.018, 0.018, 0.011), Skin.iron, 1.25, turn: simd_quatf(angle: 0.78, axis: V3(0, 0, 1))) }
                }
                return (s, t)
            })
        }
        var battens: [[Int]] = []
        for y: Float in [0.5, 1.4] {
            let b = timber(at(-1.08, y, 0.1), at(1.08, y, 0.1), .board(0.15, 0.09), wide: V3(0, 1, 0), cuts: [dice.span(0.75, 1.4)], shade: 0.8, joint: 0.9)
            battens.append(b)
            for (i, plank) in planks.enumerated() {
                let p = at(Float(i - 2) * 0.445, y, 0.06)
                bond(nearest(plank, p), nearest(b, p), at: p, 0.75)
            }
        }
        for x: Float in [-0.72, 0.72] {
            let top = at(x, 1.38, 0.18)
            let prop = timber(top, V3(x * 1.12, 0.05, 1.28), .log(0.055, seed: Int(x * 9) + owner), cuts: [0.8], shade: 0.9, joint: 0.8)
            bond(prop[0], nearest(battens[1], top), at: top, 0.7)
            let foot = timber(at(x, 0.09, 0.12), V3(x * 1.12, 0.09, 1.34), .board(0.1, 0.12), shade: 0.75)
            bond(foot[0], nearest(battens[0], at(x, 0.09, 0.1)), at: at(x, 0.2, 0.1), 0.7)
            bond(foot[0], prop[1], at: V3(x * 1.12, 0.08, 1.26), 0.6)
        }
    }

    private func palisade() {
        var uppers: [Int] = []
        for i in 0..<8 {
            let x = (Float(i) - 3.5) * 0.49
            let r = dice.span(0.215, 0.255), height = dice.span(1.95, 2.45)
            let lean = V3(dice.span(-0.05, 0.05), 0, dice.span(-0.04, 0.05))
            let log = timber(V3(x, -0.8, 0), V3(x, height, 0) + lean, .log(r, seed: owner * 9 + i), cuts: [dice.span(1.2, 1.6)], shade: dice.span(0.8, 1.15), taper: 0.9, bend: 0.012,
                             ends: (.sawn, .pointed(0.42)), fixedFirst: true, joint: 1.2, rootJoint: true, rings: 2, jag: 0.16) { [self] low, high in
                var s = CampSolid(), t = CampSolid()
                for y: Float in [1.72, 2.42] where y > low + 0.1 && y < high - 0.05 {
                    s.join(lash(y, r, depth: 0.15))
                    t.join(band(y, r, depth: 0.15))
                }
                return (s, t)
            }
            uppers.append(log[1])
        }
        for (y, z) in [(Float(0.92), Float(0.27)), (1.62, 0.26)] {
            let rail = timber(V3(-1.98, y, z), V3(1.98, y + 0.04, z), .log(0.075, seed: owner + Int(y * 10)), cuts: [dice.span(1, 1.7), dice.span(2.3, 3)], shade: 0.9, bend: 0.02, joint: 0.8)
            for i in 0..<8 {
                let p = V3((Float(i) - 3.5) * 0.49, y, 0.18)
                bond(uppers[i], nearest(rail, p), at: p, 0.8)
            }
        }
    }

    private func stakes() {
        let beam = timber(V3(-1.5, 0.62, 0), V3(1.5, 0.62, 0), .log(0.12, seed: owner), cuts: [dice.span(1, 2)], shade: 0.95, bend: 0.01, joint: 1.1, rings: 2)
        for i in 0..<8 {
            let x = (Float(i) - 3.5) * 0.39
            let side: Float = i % 2 == 0 ? 1 : -1
            let foot = V3(x, 0.02, side * 0.62), dir = simd_normalize(V3(dice.span(-0.05, 0.05), 0.62, -side * 0.62))
            let s = timber(foot, foot + dir * dice.span(1.45, 1.7), .log(0.062, seed: owner * 3 + i), cuts: [dice.span(0.98, 1.15)], shade: dice.span(0.85, 1.2), taper: 0.86, ends: (.sawn, .pointed(0.26)), joint: 0.9) { [self] low, high in
                low < 0.5 ? (lash(0.86, 0.07, depth: 0.02), band(0.86, 0.07, depth: 0.02)) : (CampSolid(), CampSolid())
            }
            let p = V3(x, 0.62, 0)
            bond(s[0], nearest(beam, p), at: p, 0.8)
        }
    }

    private func barrel(pitch: Bool) {
        let height: Float = pitch ? 0.86 : 0.98, wide: Float = pitch ? 0.33 : 0.36
        let tone: Float = pitch ? 0.42 : 0.92
        func radius(_ t: Float) -> Float { wide * (0.8 + 0.2 * max(0, sin(t * .pi)).squareRoot()) }
        let count = 14
        var bottom = CampSolid(), top = CampSolid()
        for (sheet, sign) in [(0, Float(-1)), (1, Float(1))] {
            var s = CampSolid()
            let r = radius(0.06) - 0.03
            for k in 0..<14 {
                let a = Float(k) / 14 * 2 * .pi, b = Float(k + 1) / 14 * 2 * .pi
                for side: Float in [-1, 1] {
                    let y = side * 0.018
                    s.flat([V3(0, y, 0), V3(cos(a) * r, y, sin(a) * r), V3(cos(b) * r, y, sin(b) * r)], out: V3(0, side, 0),
                           [SIMD2(0, 0), SIMD2(cos(a), sin(a)) * r * 1.4, SIMD2(cos(b), sin(b)) * r * 1.4], Skin.plank, tone * 0.8)
                }
            }
            _ = sign
            if sheet == 0 { bottom = s } else { top = s }
        }
        let floor = add(bottom, at: V3(0, 0.05, 0), mass: 3)
        let lid = add(top, at: V3(0, height - (pitch ? 0.1 : 0.045), 0), mass: 3)
        let circle = (0..<8).map { k -> V3 in V3(cos(Float(k) * .pi / 4), 0, sin(Float(k) * .pi / 4)) * (wide + 0.012) }
        let hoops = [Float(0.1), 0.34, 0.66, 0.9].map { t -> Int in
            var s = CampSolid(), l = CampSolid()
            s.hoop(radius(t) + 0.004, 0.05, 0.012, 28, Skin.iron, 0.9)
            l.lathe([SIMD2(radius(t) + 0.016, -0.025), SIMD2(radius(t) + 0.016, 0.025)], 9, Skin.iron, 0.9)
            return add(s, lite: l, at: V3(0, t * height, 0), mass: 2, points: circle, thick: 0)
        }
        for i in 0..<count {
            let a = (Float(i) + 0.5) / Float(count) * 2 * .pi
            let wedge = Float.pi / Float(count) * 0.985
            var s = CampSolid()
            let shade = tone * dice.span(0.8, 1.15), drift = dice.unit()
            var lite = CampSolid()
            for (t0, t1) in [(Float(0), Float(0.5)), (0.5, 1)] {
                func q(_ angle: Float, _ t: Float) -> V3 { V3(cos(angle) * radius(t), t * height, sin(angle) * radius(t)) }
                func n(_ angle: Float) -> V3 { V3(cos(angle), 0, sin(angle)) }
                lite.face([q(a - wedge, t0), q(a - wedge, t1), q(a + wedge, t1), q(a + wedge, t0)], [n(a - wedge), n(a - wedge), n(a + wedge), n(a + wedge)], [SIMD2(drift, t0), SIMD2(drift, t1), SIMD2(drift + 0.2, t1), SIMD2(drift + 0.2, t0)], Skin.plank, shade)
            }
            let levels = 5
            for l in 0..<levels {
                let t0 = Float(l) / Float(levels), t1 = Float(l + 1) / Float(levels)
                for (inset, sign) in [(Float(0), Float(1)), (0.032, -1)] {
                    let r0 = radius(t0) - inset, r1 = radius(t1) - inset
                    func q(_ angle: Float, _ r: Float, _ t: Float) -> V3 { V3(cos(angle) * r, t * height, sin(angle) * r) }
                    func n(_ angle: Float) -> V3 { V3(cos(angle), 0, sin(angle)) * sign }
                    let p = [q(a - wedge, r0, t0), q(a - wedge, r1, t1), q(a + wedge, r1, t1), q(a + wedge, r0, t0)]
                    s.face(p, [n(a - wedge), n(a - wedge), n(a + wedge), n(a + wedge)], [SIMD2(drift, t0), SIMD2(drift, t1), SIMD2(drift + 0.2, t1), SIMD2(drift + 0.2, t0)], Skin.plank, sign > 0 ? shade : shade * 0.55)
                }
                for side: Float in [-1, 1] {
                    let angle = a + side * wedge
                    let r0 = radius(t0), r1 = radius(t1)
                    let d = V3(cos(angle), 0, sin(angle))
                    let p = [d * r0 + V3(0, t0 * height, 0), d * r1 + V3(0, t1 * height, 0), d * (r1 - 0.032) + V3(0, t1 * height, 0), d * (r0 - 0.032) + V3(0, t0 * height, 0)]
                    s.flat(p, out: V3(-sin(a), 0, cos(a)) * side, [SIMD2(0, t0), SIMD2(0, t1), SIMD2(0.04, t1), SIMD2(0.04, t0)], Skin.plank, shade * 0.6)
                }
            }
            for (t, sign) in [(Float(0), Float(-1)), (1, 1)] {
                let r = radius(t)
                let e = [a - wedge, a + wedge].map { V3(cos($0), 0, sin($0)) }
                let y = V3(0, t * height, 0)
                s.flat([e[0] * r + y, e[1] * r + y, e[1] * (r - 0.032) + y, e[0] * (r - 0.032) + y], out: V3(0, sign, 0), [SIMD2(0, 0), SIMD2(0.2, 0), SIMD2(0.2, 0.04), SIMD2(0, 0.04)], Skin.fresh, tone * 0.6)
            }
            if pitch, dice.unit() > 0.35 {
                let run = dice.span(0.15, 0.6)
                var path: [V3] = []
                for k in 0...4 {
                    let t = 1 - Float(k) / 4 * run
                    path.append(V3(cos(a), 0, sin(a)) * (radius(t) + 0.004) + V3(0, t * height, 0))
                }
                s.cord(path, 0.035, Skin.iron, 0.08, sides: 5, taper: 0.4)
            }
            let stave = add(s, lite: lite, at: .zero, turn: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), mass: 2.4, thick: 0.03)
            let out = V3(cos(a), 0, sin(a)) * wide
            bond(stave, floor, at: out + V3(0, 0.05, 0), 0.6)
            for (h, t) in zip(hoops, [Float(0.1), 0.34, 0.66, 0.9]) { bond(stave, h, at: out + V3(0, t * height, 0), 0.34) }
            if i % 3 == 0 { bond(stave, lid, at: out + V3(0, height, 0), 0.5) }
        }
    }

    private func wheel(_ r: Float, _ n: Int = 32) -> (CampSolid, [V3]) {
        var s = CampSolid()
        let small = n > 16 ? 14 : 5
        s.hoop(r - 0.1, 0.085, 0.085, n, Skin.plank, 0.85)
        s.hoop(r - 0.015, 0.095, 0.015, n, Skin.iron, 0.9)
        s.lathe([SIMD2(0.02, 0.15), SIMD2(0.07, 0.145), SIMD2(0.11, 0.06), SIMD2(0.11, -0.06), SIMD2(0.07, -0.145), SIMD2(0.02, -0.15)].reversed(), small, Skin.plank, 0.7)
        s.lathe([SIMD2(0.118, -0.045), SIMD2(0.118, -0.075), SIMD2(0.09, -0.08)].reversed(), small, Skin.iron, 0.9)
        s.lathe([SIMD2(0.118, 0.045), SIMD2(0.118, 0.075), SIMD2(0.09, 0.08)], small, Skin.iron, 0.9)
        for k in 0..<8 {
            let a = Float(k) / 8 * 2 * .pi
            let d = V3(cos(a), 0, sin(a))
            s.box(d * (r + 0.0) * 0.5, V3((r - 0.16) * 0.5, 0.022, 0.032), Skin.plank, 0.95, turn: simd_quatf(angle: -a, axis: V3(0, 1, 0)))
        }
        var rim: [V3] = []
        for k in 0..<12 {
            let a = Float(k) / 12 * 2 * .pi
            rim.append(V3(cos(a) * r, k % 2 == 0 ? 0.045 : -0.045, sin(a) * r))
        }
        return (s, rim)
    }

    private func sack(_ at: V3, _ size: V3, to anchor: Int) {
        var (s, l) = CampSolid.boulder(V3(1, 1, 1), &dice, 1, detail: 2)
        func swell(_ s: inout CampSolid) { for i in s.vertices.indices {
            let d = simd_normalize(s.vertices[i].point)
            let sag = V3(d.x, d.y * (d.y < 0 ? 0.75 : 1), d.z)
            let fold = 1 + 0.05 * sin(atan2(d.z, d.x) * 7) * max(0, d.y)
            s.vertices[i].point = sag * size * fold
            s.vertices[i].normal = simd_normalize(d / size)
            s.vertices[i].info = SIMD4(Skin.canvas, 0.62, 0, 0)
            s.vertices[i].uv = SIMD2(atan2(d.z, d.x) * 0.25, d.y * 0.5)
        } }
        swell(&s)
        swell(&l)
        s.cord([V3(-0.02, size.y * 0.95, 0), V3(0.02, size.y * 1.25, 0.02)], 0.05, Skin.canvas, 0.6, sides: 6, taper: 1.6)
        s.cord((0...8).map { k in V3(cos(Float(k) * .pi / 4), 0, sin(Float(k) * .pi / 4)) * 0.055 + V3(0, size.y * 1.05, 0) }, 0.014, sides: 4)
        let id = add(s, lite: l, at: at, turn: simd_quatf(angle: dice.span(0, 6), axis: V3(0, 1, 0)), mass: 24)
        bond(id, anchor, at: at - V3(0, size.y, 0), 0.25)
    }

    private func bed(_ length: Float, _ width: Float, _ y: Float, boards: Int) -> [Int] {
        var all: [Int] = []
        var bearers: [Int] = []
        for x in [-length * 0.32, length * 0.32] {
            bearers += timber(V3(x, y - 0.09, -width / 2), V3(x, y - 0.09, width / 2), .board(0.11, 0.1), shade: 0.7)
        }
        for i in 0..<boards {
            let z = (Float(i) - Float(boards - 1) / 2) * width / Float(boards)
            let b = timber(V3(-length / 2, y, z), V3(length / 2 + dice.span(-0.04, 0.05), y, z), .board(width / Float(boards) * 0.95, 0.05), wide: V3(0, 0, 1), cuts: [dice.span(0.35, 0.65) * length], shade: dice.span(0.72, 1.05), joint: 0.9)
            all += b
            for bearer in bearers {
                let local = V3(bearer == bearers[0] ? -length * 0.32 : length * 0.32, y - 0.04, z)
                bond(nearest(b, local), bearer, at: local, 0.9)
            }
        }
        for side: Float in [-1, 1] {
            var posts: [Int] = []
            for x in [-length * 0.42, 0, length * 0.42] {
                let p = timber(V3(x, y - 0.06, side * (width / 2 + 0.03)), V3(x, y + 0.56, side * (width / 2 + 0.07)), .board(0.07, 0.06), shade: 0.8)
                posts += p
                bond(p[0], nearest(all, V3(x, y, side * width / 2)), at: V3(x, y, side * width / 2), 0.8)
            }
            for h: Float in [0.17, 0.42] {
                let b = timber(V3(-length / 2, y + h, side * (width / 2 + 0.005)), V3(length / 2, y + h, side * (width / 2 + 0.005)), .board(0.2, 0.035), wide: V3(0, 1, 0), cuts: [dice.span(0.3, 0.7) * length], shade: dice.span(0.75, 1.1), joint: 0.8)
                for (k, x) in [-length * 0.42, 0, length * 0.42].enumerated() {
                    let p = V3(x, y + h, side * (width / 2 + 0.03))
                    bond(nearest(b, p), posts[k], at: p, 0.6)
                }
            }
        }
        for end: Float in [-1, 1] {
            let b = timber(V3(end * (length / 2 + 0.02), y + 0.2, -width / 2), V3(end * (length / 2 + 0.02), y + 0.2, width / 2), .board(0.3, 0.035), wide: V3(0, 1, 0), shade: 0.9)
            bond(b[0], nearest(all, V3(end * length / 2, y, 0)), at: V3(end * length / 2, y + 0.05, 0), 0.6)
        }
        return all + bearers
    }

    private func axle(_ x: Float, _ r: Float, _ width: Float, _ frame: [Int]) {
        let a = timber(V3(x, r, -width / 2 - 0.22), V3(x, r, width / 2 + 0.22), .log(0.05, Skin.plank, sides: 8), cuts: [dice.span(0.5, 1.1)], shade: 0.6, joint: 1.2)
        let block = timber(V3(x, r, -width * 0.36), V3(x, r, width * 0.36), .board(0.12, 0.16), wide: V3(1, 0, 0), shade: 0.7)
        bond(block[0], nearest(frame, V3(x, r + 0.2, 0)), at: V3(x, r + 0.1, 0), 1)
        for piece in a { bond(piece, block[0], at: V3(x, r, 0), 0.9) }
        for side: Float in [-1, 1] {
            let (s, rim) = wheel(r)
            let at = V3(x, r, side * (width / 2 + 0.16))
            let w = add(s, lite: wheel(r, 14).0, at: at, turn: simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)), mass: 32, points: rim, thick: 0)
            bond(w, nearest(a, at), at: at, 0.75)
        }
    }

    private func wagon() {
        let floor = bed(2.7, 1.25, 0.86, boards: 5)
        axle(-0.86, 0.62, 1.25, floor)
        axle(0.9, 0.54, 1.25, floor)
        let pole = timber(V3(1.3, 0.62, 0), V3(1.72, 0.12, 0.16), .log(0.05, seed: owner), cuts: [0.3], shade: 0.95, joint: 0.8)
        bond(pole[0], nearest(floor, V3(1.3, 0.8, 0)), at: V3(1.3, 0.72, 0), 0.7)
        for (x, z, r) in [(Float(-0.95), Float(-0.24), Float(0.3)), (-0.9, 0.32, 0.27), (-0.32, 0.05, 0.3)] {
            let p = V3(x, 0.89 + r * 0.62, z)
            sack(p, V3(r, r * 0.8, r * 0.85), to: nearest(floor, p - V3(0, r, 0)))
        }
        var crate = CampSolid()
        crate.box(.zero, V3(0.3, 0.24, 0.3), Skin.plank, 0.85, 1.4)
        for x: Float in [-0.27, 0.27] { for z: Float in [-0.31, 0.31] { crate.box(V3(x, 0, z), V3(0.04, 0.25, 0.014), Skin.plank, 1.1) } }
        for y: Float in [-0.19, 0.19] { for z: Float in [-0.31, 0.31] { crate.box(V3(0, y, z), V3(0.24, 0.04, 0.012), Skin.plank, 1.05) } }
        var plain = CampSolid()
        plain.box(.zero, V3(0.31, 0.25, 0.32), Skin.plank, 0.95, 1.4)
        let c = add(crate, lite: plain, at: V3(0.62, 1.13, 0.1), turn: simd_quatf(angle: 0.14, axis: V3(0, 1, 0)), mass: 30)
        bond(c, nearest(floor, V3(0.62, 0.87, 0.1)), at: V3(0.62, 0.89, 0.1), 0.3)
    }

    private func cart() {
        let floor = bed(1.75, 1.1, 0.88, boards: 4)
        axle(0, 0.68, 1.1, floor)
        for z: Float in [-0.42, 0.42] {
            let s = timber(V3(0.75, 0.8, z), V3(1.34, 0.34, z), .log(0.045, seed: owner + Int(z * 9)), cuts: [0.35], shade: 0.95, joint: 0.8)
            bond(s[0], nearest(floor, V3(0.75, 0.86, z)), at: V3(0.78, 0.82, z), 0.7)
            let leg = timber(V3(1.2, 0.02, z), V3(1.2, 0.46, z), .log(0.035, seed: owner + 3), shade: 0.8)
            bond(leg[0], s[1], at: V3(1.2, 0.44, z), 0.5)
        }
        for k in 0..<5 {
            let r = dice.span(0.15, 0.24)
            let p = V3(dice.span(-0.55, 0.2), 0.9 + r * 0.7, dice.span(-0.32, 0.32))
            let tone = dice.span(0.85, 1.15), rock = CampSolid.boulder(V3(r, r * 0.8, r * 0.9), &dice, tone)
            let id = add(rock.0, lite: rock.1, at: p, mass: 60 * r * 4)
            bond(id, nearest(floor, p - V3(0, r, 0)), at: p - V3(0, r, 0), 0.25)
            if k == 0 { sack(V3(0.56, 1.1, 0.1), V3(0.27, 0.23, 0.24), to: nearest(floor, V3(0.56, 0.88, 0.1))) }
        }
    }

    private func stack() {
        for x: Float in [-1.02, 1.02] {
            for z: Float in [-0.79, 0.79] {
                timber(V3(x, -0.3, z), V3(x, 1.05, z + z * 0.06), .log(0.055, seed: owner + Int(z * 5)), cuts: [dice.span(0.42, 0.6)], shade: 0.95, ends: (.sawn, .pointed(0.1)), fixedFirst: true, joint: 0.7, rootJoint: true)
            }
        }
        let r: Float = 0.172
        for (row, count) in [4, 3, 4, 3, 2].enumerated() {
            for i in 0..<count {
                let z = (Float(i) - Float(count - 1) / 2) * r * 2.2
                let y = r + Float(row) * r * 1.78
                let shift = dice.span(-0.1, 0.1), size = r * dice.span(0.88, 1.04)
                let cut: [Float] = row > 2 ? [dice.span(1, 2)] : []
                timber(V3(-1.42 + shift, y, z), V3(1.42 + shift, y, z), .log(size, seed: owner * 5 + row * 7 + i), wide: V3(0, dice.span(-1, 1), dice.span(-1, 1)), cuts: cut, shade: dice.span(0.8, 1.2), taper: dice.span(0.86, 1), bend: 0.01, loose: true, joint: 0.9, rings: 2)
            }
        }
    }

    private func hearth() {
        for k in 0..<10 {
            let a = Float(k) / 10 * 2 * .pi + dice.span(-0.1, 0.1)
            let r = dice.span(0.13, 0.18)
            let tone = dice.span(0.5, 0.8), rock = CampSolid.boulder(V3(r * 1.1, r * 0.75, r), &dice, tone)
            add(rock.0, lite: rock.1, at: V3(cos(a) * 0.56, r * 0.5, sin(a) * 0.56), turn: simd_quatf(angle: a, axis: V3(0, 1, 0)), mass: 14, loose: true)
        }
        for k in 0..<6 {
            let a = Float(k) / 6 * 2 * .pi + 0.3
            let d = V3(cos(a), 0, sin(a))
            let id = timber(d * 0.44 + V3(0, 0.05, 0), d * -0.06 + V3(0, 0.36, 0), .log(0.05, seed: owner + k), shade: 0.35, loose: true)
            pieces[id[0]].glow = 0.55
            pieces[id[0]].char = 0.6
        }
        let apex = V3(0, 1.72, 0)
        var poles: [Int] = []
        for k in 0..<3 {
            let a = Float(k) / 3 * 2 * .pi + 0.9
            let d = V3(cos(a), 0, sin(a))
            poles += timber(d * 0.72, apex + V3(0, 0.14, 0) - d * 0.06, .log(0.034, seed: owner + 20 + k), cuts: [dice.span(0.6, 1.1)], shade: 0.8, joint: 0.6)
        }
        for (i, j) in [(1, 3), (3, 5)] { bond(poles[i], poles[j], at: apex, 0.5) }
        var pot = CampSolid(), bare = CampSolid()
        bare.lathe([SIMD2(0.01, -0.2), SIMD2(0.22, -0.1), SIMD2(0.21, 0.17)], 7, Skin.iron, 0.55)
        pot.lathe([SIMD2(0.01, -0.2), SIMD2(0.12, -0.19), SIMD2(0.22, -0.1), SIMD2(0.24, 0.02), SIMD2(0.19, 0.13), SIMD2(0.22, 0.17)], 24, Skin.iron, 0.55)
        pot.lathe([SIMD2(0.22, 0.17), SIMD2(0.2, 0.17), SIMD2(0.17, 0.12), SIMD2(0.01, 0.1)], 24, Skin.iron, 0.3)
        pot.cord((0...8).map { k in V3(cos(Float(k) / 8 * .pi) * 0.21, 0.15 + sin(Float(k) / 8 * .pi) * 0.24, 0) }, 0.012, Skin.iron, 0.8, sides: 4)
        pot.cord([V3(0, 0.39, 0), V3(0, 0.9, 0)], 0.014, sides: 4)
        let p = add(pot, lite: bare, at: V3(0, 0.78, 0), mass: 14)
        bond(p, poles[1], at: apex, 0.4)
    }

    private func standard() {
        let tall: Float = 4.1
        let pole = timber(V3(0, -0.7, 0), V3(0, tall, 0), .log(0.052, sides: 8, seed: owner), cuts: [dice.span(1.15, 1.4), dice.span(2.9, 3.3)], shade: 0.95, taper: 0.8, bend: 0.01, fixedFirst: true, joint: 0.9, rootJoint: true, rings: 2) { [self] low, high in
            var s = CampSolid(), t = CampSolid()
            if high > 4 {
                let tall = tall + 0.7
                t.lathe([SIMD2(0.075, tall + 0.36), SIMD2(0.012, tall + 0.86)], 5, Skin.iron, 1.2)
                s.lathe([SIMD2(0.06, tall + 0.36), SIMD2(0.075, tall + 0.44), SIMD2(0.03, tall + 0.52), SIMD2(0.012, tall + 0.86)], 7, Skin.iron, 1.2)
                s.join(lash(tall + 0.05, 0.05, depth: 0.07))
            }
            if low < 0.1 { for k in 0..<5 { let a = Float(k) * 1.257; s.join(CampSolid.rock(V3(0.12, 0.09, 0.11), &dice, 0.85), V3(cos(a) * 0.14, 0.72, sin(a) * 0.14)) } }
            return (s, t)
        }
        let bar = timber(V3(-0.62, tall - 0.35, 0.09), V3(0.62, tall - 0.35, 0.09), .log(0.032, sides: 7, seed: owner + 1), shade: 0.9)
        bond(pole[2], bar[0], at: V3(0, tall - 0.35, 0.05), 0.8)
        let first = particles.count, link = links.count, pin = pins.count, sheet = sheets.count
        weave(8, 11, Skin.dyed, 1, sway: 0.16, scale: SIMD2(1, 1)) { s, t in
            let tail = t > 0.8 ? (t - 0.8) * (abs(s - 0.5) * 1.6 - 0.1) : 0
            return V3((s - 0.5) * 1.06, tall - 0.39 - t * 1.75 - tail, 0.13)
        }
        for c in 0..<8 { hold(first + c, bar[0], 3) }
        cloths.append(CampCloth(owner: owner, particles: first..<particles.count, links: link..<links.count, pins: pin..<pins.count, sheets: sheet..<sheets.count, props: [pole[1], pole[2]]))
    }

    private func hold(_ particle: Int, _ piece: Int, _ strength: Float) {
        if piece < 0 { pins.append(CampPin(particle: particle, piece: -1, local: particles[particle], strength: strength)); return }
        let p = pieces[piece]
        pins.append(CampPin(particle: particle, piece: piece, local: p.restTurn.inverse.act(particles[particle] - p.restPosition), strength: strength))
    }

    @discardableResult
    private func weave(_ columns: Int, _ rows: Int, _ layer: Float, _ shade: Float, sway: Float, scale: SIMD2<Float>, _ shape: (Float, Float) -> V3) -> Int {
        let first = particles.count
        for r in 0..<rows { for c in 0..<columns { particles.append(world(shape(Float(c) / Float(columns - 1), Float(r) / Float(rows - 1)))) } }
        func tie(_ a: Int, _ b: Int) { links.append(CampLink(a: a, b: b, length: simd_distance(particles[a], particles[b]))) }
        for r in 0..<rows {
            for c in 0..<columns {
                let k = first + r * columns + c
                if c + 1 < columns { tie(k, k + 1) }
                if r + 1 < rows { tie(k, k + columns) }
                if c + 1 < columns, r + 1 < rows { if (r + c) % 2 == 0 { tie(k, k + columns + 1) } else { tie(k + 1, k + columns) } }
                if c + 2 < columns, c % 2 == 0 { tie(k, k + 2) }
                if r + 2 < rows, r % 2 == 0 { tie(k, k + columns * 2) }
            }
        }
        var solid = CampSolid()
        for side in 0..<2 {
            let start = UInt32(side * rows * columns)
            for _ in 0..<(rows * columns) { solid.vertices.append(CampVertex(point: .zero, normal: V3(0, 1, 0), info: SIMD4(layer, shade, 0, 0), uv: .zero)) }
            for r in 0..<(rows - 1) {
                for c in 0..<(columns - 1) {
                    let a = start + UInt32(r * columns + c), b = a + 1, d = a + UInt32(columns), e = d + 1
                    solid.indices += side == 0 ? [a, b, e, a, e, d] : [a, e, b, a, d, e]
                }
            }
        }
        var coarse: [UInt32] = []
        let cs = Array(stride(from: 0, to: columns - 1, by: 2)) + [columns - 1], rs = Array(stride(from: 0, to: rows - 1, by: 2)) + [rows - 1]
        for side in 0..<2 {
            let start = UInt32(side * rows * columns)
            for j in 0..<(rs.count - 1) {
                for i in 0..<(cs.count - 1) {
                    let a = start + UInt32(rs[j] * columns + cs[i]), b = start + UInt32(rs[j] * columns + cs[i + 1]), d = start + UInt32(rs[j + 1] * columns + cs[i]), e = start + UInt32(rs[j + 1] * columns + cs[i + 1])
                    coarse += side == 0 ? [a, b, e, a, e, d] : [a, e, b, a, d, e]
                }
            }
        }
        let id = add(solid, cloth: coarse, at: .zero, mass: 1, points: [], thick: 0, burn: 1.5, sheet: true)
        pieces[id].sheet = sheets.count
        sheets.append(CampSheet(first: first, columns: columns, rows: rows, piece: id, layer: layer, shade: shade, sway: sway, scale: scale, offset: layer == Skin.dyed ? .zero : SIMD2(dice.unit(), dice.unit())))
        return first
    }

    private func tent() {
        let length: Float = 3.1, peak: Float = 2.15
        let hue: Float = dice.span(0.82, 1.12)
        func profile(_ s: Float) -> SIMD2<Float> {
            let q = s * 2 - 1, a = abs(q), sign: Float = q < 0 ? -1 : 1
            if a < 0.7 {
                let t = a / 0.7
                return SIMD2(sign * t * 1.22, peak - t * 1.36 - 0.1 * sin(.pi * t))
            }
            let t = (a - 0.7) / 0.3
            return SIMD2(sign * (1.22 + 0.26 * t), (peak - 1.36) * (1 - t) + 0.02)
        }
        let ridge = timber(V3(0, peak - 0.03, -length / 2 - 0.16), V3(0, peak - 0.03, length / 2 + 0.16), .log(0.042, sides: 8, seed: owner), cuts: [dice.span(1.1, 2.2)], shade: 0.9, joint: 1)
        var props = ridge
        for z: Float in [-length / 2 - 0.05, length / 2 + 0.05] {
            for side: Float in [-1, 1] {
                let pole = timber(V3(side * 1.3, 0, z), V3(side * -0.16, peak + 0.26, z), .log(0.045, sides: 8, seed: owner + Int(side)), cuts: [dice.span(0.9, 1.5)], shade: 0.95, joint: 0.8) { [self] low, high in
                    high > 2.4 && side > 0 ? (lash(2.36, 0.045, depth: 0.05), band(2.36, 0.045, depth: 0.05)) : (CampSolid(), CampSolid())
                }
                props += pole
                bond(pole[1], nearest(ridge, V3(0, peak, z)), at: V3(0, peak, z), 0.8)
            }
        }
        let first = particles.count, link = links.count, pin = pins.count, sheet = sheets.count
        let columns = 17, rows = 9
        let main = weave(columns, rows, Skin.canvas, hue, sway: 0, scale: SIMD2(4.2, 3.1)) { s, t in
            let p = profile(s)
            let sag = 0.07 * sin(.pi * t) * (1 - abs(s * 2 - 1)) + 0.035 * sin(t * .pi * 4) * sin(s * .pi)
            let hem = abs(s * 2 - 1) > 0.95 ? 0.05 * sin(t * .pi * 6) : 0
            return V3(p.x + hem, max(0.02, p.y - sag), (t - 0.5) * length)
        }
        for r in 0..<rows {
            hold(main + r * columns + 8, nearest(ridge, V3(0, peak, (Float(r) / 8 - 0.5) * length)), 2)
            if r % 2 == 0 { hold(main + r * columns, -1, 0.45); hold(main + r * columns + columns - 1, -1, 0.45) }
        }
        func wall(_ from: Int, _ to: Int, _ z: Float, _ row: Int, _ spread: Float) {
            let count = to - from + 1, levels = 6
            let top = profile
            let start = weave(count, levels, Skin.canvas, hue * 0.94, sway: 0, scale: SIMD2(1.5, 1.4)) { s, t in
                let k = (Float(from) + s * Float(to - from)) / Float(columns - 1)
                let p = top(k)
                let fold = spread * t * (1 - abs(k * 2 - 1))
                return V3(p.x * (1 - 0) + (k < 0.5 ? -1 : 1) * fold * 0.9, max(0.02, p.y * (1 - t)), z + (z > 0 ? 1 : -1) * (0.015 + 0.03 * sin(s * 17) * t + fold * 0.5))
            }
            for c in 0..<count {
                links.append(CampLink(a: start + c, b: main + row * columns + from + c, length: 0.01))
                if c % 2 == 0 { hold(start + (levels - 1) * count + c, -1, 0.4) }
            }
        }
        wall(0, columns - 1, -length / 2, 0, 0)
        wall(0, 7, length / 2, rows - 1, 0.55)
        wall(9, columns - 1, length / 2, rows - 1, 0.55)
        for side: Float in [-1, 1] {
            for z: Float in [-1.2, 0, 1.2] {
                var s = CampSolid()
                let a = V3(side * 1.24, 0.78, z), b = V3(side * 1.72, 0.05, z * 1.05)
                s.cord((0...4).map { k in a + (b - a) * Float(k) / 4 - V3(0, sin(Float(k) / 4 * .pi) * 0.03, 0) }, 0.013, sides: 4)
                s.box(V3(side * 1.73, 0.06, z * 1.05), V3(0.022, 0.11, 0.022), Skin.fresh, 0.7, turn: simd_quatf(angle: side * -0.35, axis: V3(0, 0, 1)))
                add(s, at: .zero, mass: 0.8, fixed: true)
            }
        }
        cloths.append(CampCloth(owner: owner, particles: first..<particles.count, links: link..<links.count, pins: pin..<pins.count, sheets: sheet..<sheets.count, props: props))
    }

    private func brazier() {
        var bowl = CampSolid(), basin = CampSolid()
        basin.lathe([SIMD2(0.02, -0.17), SIMD2(0.26, -0.05), SIMD2(0.35, 0.14)], 8, Skin.iron, 0.8)
        basin.lathe([SIMD2(0.35, 0.14), SIMD2(0.24, -0.02), SIMD2(0.02, -0.1)], 8, Skin.iron, 0.35)
        bowl.lathe([SIMD2(0.02, -0.17), SIMD2(0.15, -0.15), SIMD2(0.26, -0.05), SIMD2(0.32, 0.1), SIMD2(0.35, 0.11), SIMD2(0.35, 0.14)], 26, Skin.iron, 0.8)
        bowl.lathe([SIMD2(0.35, 0.14), SIMD2(0.31, 0.13), SIMD2(0.24, -0.02), SIMD2(0.02, -0.1)], 26, Skin.iron, 0.35)
        let b = add(bowl, lite: basin, at: V3(0, 0.92, 0), mass: 22, points: (0..<12).map { k in
            let a = Float(k) / 6 * 2 * .pi
            return k < 6 ? V3(cos(a) * 0.35, 0.14, sin(a) * 0.35) : V3(cos(a) * 0.15, -0.16, sin(a) * 0.15)
        }, thick: 0.15)
        for k in 0..<9 {
            let a = dice.span(0, 6.28), d = dice.span(0, 0.2), r = dice.span(0.055, 0.09)
            let id = add(CampSolid.rock(V3(r, r * 0.8, r), &dice, 0.35, detail: 0), at: V3(cos(a) * d, 0.98 + Float(k % 3) * 0.03, sin(a) * d), mass: 0.6)
            pieces[id].glow = dice.span(0.6, 1)
            pieces[id].char = 0.7
            bond(id, b, at: V3(0, 0.95, 0), 0.05)
        }
        var ring = CampSolid()
        ring.hoop(0.27, 0.035, 0.014, 16, Skin.iron, 0.8)
        let r = add(ring, at: V3(0, 0.42, 0), mass: 3)
        for k in 0..<3 {
            let a = Float(k) / 3 * 2 * .pi + 0.4
            let d = V3(cos(a), 0, sin(a))
            var leg = CampSolid()
            leg.cord([d * 0.31 + V3(0, 1.0, 0), d * 0.24 + V3(0, 0.62, 0), d * 0.29 + V3(0, 0.36, 0), d * 0.4 + V3(0, 0.03, 0)], 0.022, Skin.iron, 0.75, sides: 6)
            leg.box(d * 0.42 + V3(0, 0.016, 0), V3(0.05, 0.016, 0.035), Skin.iron, 0.75, turn: simd_quatf(angle: -a, axis: V3(0, 1, 0)))
            let id = add(leg, at: .zero, mass: 5)
            bond(id, b, at: d * 0.3 + V3(0, 0.95, 0), 0.6)
            bond(id, r, at: d * 0.28 + V3(0, 0.42, 0), 0.5)
        }
    }

    private func heap() {
        for (row, plan) in [(10, Float(0.66)), (6, 0.42), (3, 0.2), (1, 0)].enumerated() {
            for i in 0..<plan.0 {
                let a = Float(i) / Float(plan.0) * 2 * .pi + Float(row)
                let r = dice.span(0.19, 0.27)
                let tone = dice.span(0.85, 1.2), rock = CampSolid.boulder(V3(r * 1.1, r * 0.92, r), &dice, tone)
                add(rock.0, lite: rock.1, at: V3(cos(a) * plan.1, r * 0.75 + Float(row) * 0.27, sin(a) * plan.1), turn: simd_quatf(angle: a * 3, axis: V3(0, 1, 0)), mass: 90 * r * 3, loose: true)
            }
        }
        add(CampSolid.rock(V3(0.24, 0.2, 0.24), &dice, 1), at: V3(0, 0.2, 0), mass: 60, loose: true)
    }

    private func tree() {
        let height = dice.span(6.4, 8.2), r = dice.span(0.17, 0.22)
        let lean = V3(dice.span(-0.2, 0.2), 0, dice.span(-0.2, 0.2))
        let cuts = [dice.span(1.15, 1.45), height * 0.42, height * 0.7]
        let trunk = timber(V3(0, -0.6, 0), V3(0, height, 0) + lean, .log(r, sides: 11, seed: owner), cuts: cuts, shade: 0.95, taper: 0.12, bend: 0.05, fixedFirst: true, joint: 2.4, rootJoint: true, rings: 3, jag: 0.2) { [self] low, high in
            var s = CampSolid(), t = CampSolid()
            if low < 0.1 {
                for k in 0..<6 {
                    let a = Float(k) * 1.05 + dice.unit() * 0.5
                    let d = V3(cos(a), 0, sin(a))
                    s.cord([d * r * 0.6 + V3(0, 0.95, 0), d * r * 1.25 + V3(0, 0.7, 0), d * r * 2.6 + V3(0, 0.55, 0)], 0.085, Skin.bark, 0.9, sides: 6, taper: 0.3)
                    t.cord([d * r * 0.6 + V3(0, 0.95, 0), d * r * 2.6 + V3(0, 0.55, 0)], 0.085, Skin.bark, 0.9, sides: 3, taper: 0.3)
                }
            }
            for _ in 0..<5 {
                let y = low + (high - low) * dice.unit()
                if y < 1.5 || y > height * 0.8 { continue }
                let a = dice.span(0, 6.28), d = V3(cos(a), 0, sin(a))
                let q = r * (1 - 0.88 * y / height)
                s.cord([d * q * 0.7 + V3(0, y, 0), d * (q + dice.span(0.2, 0.55)) + V3(0, y - 0.12, 0)], 0.022, Skin.bark, 0.8, sides: 4, taper: 0.4)
            }
            return (s, t)
        }
        let bounds = [0.75] + Array(cuts[1...]) + [height]
        let shadeHue = dice.span(0.8, 1.2)
        for part in 1..<4 {
            var leaves = CampSolid()
            let low = bounds[part - 1], high = bounds[part]
            let whorls = part == 1 ? 5 : 6
            for w in 0..<whorls {
                let y = low + (high - low) * (Float(w) + 0.5) / Float(whorls)
                if y < 1.35 { continue }
                let t = y / height
                let reach = height * 0.23 * (pow(1 - t, 0.8) + 0.08) * (t < 0.3 ? 0.8 : 1)
                let count = t > 0.85 ? 5 : 8
                for k in 0..<count {
                    let a = Float(w) * 1.7 + (Float(k) + dice.span(-0.3, 0.3)) / Float(count) * 2 * .pi
                    let out = V3(cos(a), 0, sin(a)), across = V3(-sin(a), 0, cos(a))
                    let r = reach * dice.span(0.72, 1.2)
                    let droop = 0.5 - 0.9 * t + dice.span(-0.1, 0.12)
                    let root = lean * t + V3(0, y + dice.span(-0.12, 0.12), 0)
                    let roll = dice.span(-0.5, 0.5)
                    let half = (across * cos(roll) + V3(0, sin(roll), 0)) * r * 0.42
                    var last = root
                    var width: Float = 1
                    for s in 0..<3 {
                        let f = Float(s + 1) / 3
                        let next = root + out * r * f - V3(0, droop * r * f * f + 0.05 * f * r, 0)
                        let n = simd_normalize(out * (0.3 + 0.5 * f) + V3(0, 0.8, 0))
                        let u0 = Float(s) / 3, u1 = f
                        let tone = shadeHue * (0.45 + 0.75 * f) * (0.75 + 0.45 * t)
                        leaves.face([last - half * width, next - half, next + half, last + half * width], [n, n, n, n], [SIMD2(u0, 1), SIMD2(u1, 1), SIMD2(u1, 0), SIMD2(u0, 0)], 0, tone)
                        last = next
                        width = 1
                    }
                }
            }
            if part == 3 {
                for k in 0..<3 {
                    let a = Float(k) * 1.05
                    let half = V3(cos(a), 0, sin(a)) * 0.24
                    let p = lean + V3(0, height - 0.75, 0), q = lean + V3(0, height + 0.25, 0)
                    let n = V3(0, 1, 0)
                    leaves.face([p - half, q - half, q + half, p + half], [n, n, n, n], [SIMD2(0.3, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0.3, 1)], 0, shadeHue)
                }
            }
            let wide = height * 0.07
            let grips = (0..<8).map { k in V3(cos(Float(k) * .pi / 4) * wide, k % 2 == 0 ? 0.6 : -0.6, sin(Float(k) * .pi / 4) * wide) }
            let at = V3(0, (low + high) / 2, 0)
            for i in leaves.vertices.indices { leaves.vertices[i].point -= at }
            var sparse: [UInt32] = []
            let cards = (leaves.vertices.count - (part == 3 ? 12 : 0)) / 12
            for c in 0..<cards {
                let k = UInt32(c * 12)
                sparse += [k, k + 9, k + 10, k, k + 10, k + 3]
            }
            if part == 3 { for c in 0..<3 { let k = UInt32(cards * 12 + c * 4); sparse += [k, k + 1, k + 2, k, k + 2, k + 3] } }
            let id = add(leaves, cloth: sparse, at: at, mass: 26, points: grips, thick: 0, burn: 1.7, batch: CampForge.leaves)
            bond(id, trunk[part], at: at, 90)
        }
    }
}

private struct CampContact {
    var arm: V3
    var depth: Float
    var approach: Float
}

private struct CampMember {
    var piece: Int
    var offset: V3
    var turn: simd_quatf
}

private struct CampCapsule {
    var a: V3
    var b: V3
    var radius: Float
}

private struct CampBody {
    var position: V3
    var turn = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    var velocity = V3.zero
    var spin = V3.zero
    var mass: Float
    var inverse: simd_float3x3
    var world = matrix_identity_float3x3
    var members: Range<Int>
    var points: Range<Int>
    var capsules: Range<Int>
    var reach: Float
    var hinge: V3?
    var grip = V3.zero
    var owner: Int
    var plane = V3.zero
    var sampled = SIMD2<Float>(repeating: .infinity)
    var age: Float = 0
    var calm: Float = 0
    var asleep = false

    func floor(_ p: V3) -> Float { plane.x * p.x + plane.y * p.z + plane.z }
}

private struct CampFence {
    var a: SIMD2<Float>
    var b: SIMD2<Float>
    var half: Float
    var top: Float

    func push(_ p: SIMD2<Float>, _ margin: Float) -> SIMD2<Float> {
        let d = b - a
        let t = min(1, max(0, simd_dot(p - a, d) / max(simd_length_squared(d), 1e-6)))
        let away = p - a - d * t, far = simd_length(away)
        if far >= half + margin { return .zero }
        let n = far > 1e-4 ? away / far : simd_normalize(SIMD2(-d.y, d.x))
        return n * (half + margin - far)
    }
}

private final class CampWreck {
    static let step: Float = 1 / 90
    var bodies: [CampBody] = []
    var active: [Int] = []
    var members: [CampMember] = []
    private var points: [V3] = []
    private var capsules: [CampCapsule] = []
    private var placed: [CampCapsule] = []
    private var contacts: [CampContact] = []
    private var sleepers: [Int] = []
    var settled: [Int] = []
    var fences: [Int: [CampFence]] = [:]
    var ground: (Float, Float) -> Float = { _, _ in 0 }

    static func slope(_ ground: (Float, Float) -> Float, _ x: Float, _ z: Float, _ e: Float) -> V3 {
        let a = ground(x + e, z), b = ground(x - e, z), c = ground(x, z + e), d = ground(x, z - e)
        let gx = (a - b) / (2 * e), gz = (c - d) / (2 * e)
        return V3(gx, gz, (a + b + c + d + ground(x, z) * 2) / 6 - gx * x - gz * z)
    }

    func clear() {
        fences = [:]
        bodies = []
        active = []
        members = []
        points = []
        capsules = []
        placed = []
        sleepers = []
        settled = []
    }

    func add(_ list: [Int], _ pieces: inout [CampPiece], _ source: [V3], owner: Int) -> Int {
        var mass: Float = 0
        var center = V3.zero
        for i in list {
            mass += pieces[i].mass
            center += pieces[i].position * pieces[i].mass
        }
        center /= mass
        var tensor = simd_float3x3(0)
        let m0 = members.count, p0 = points.count, c0 = capsules.count
        var reach: Float = 0
        for i in list {
            let p = pieces[i]
            let r = p.position - center
            let axes = simd_float3x3(p.turn)
            let h = simd_max(p.half, V3(repeating: 0.05))
            let q = h * h
            let local = simd_float3x3(diagonal: V3(q.y + q.z, q.x + q.z, q.x + q.y) * p.mass / 3)
            tensor += axes * local * axes.transpose
            let square = simd_length_squared(r)
            tensor += simd_float3x3(columns: (V3(square, 0, 0) - r * r.x, V3(0, square, 0) - r * r.y, V3(0, 0, square) - r * r.z)) * p.mass
            members.append(CampMember(piece: i, offset: r, turn: p.turn))
            for k in p.points {
                let q = r + axes * source[k]
                points.append(q)
                reach = max(reach, simd_length(q))
            }
            if p.thick > 0, p.sheet < 0 { capsules.append(CampCapsule(a: r - axes * p.spine, b: r + axes * p.spine, radius: p.thick)) }
            pieces[i].body = bodies.count
        }
        var body = CampBody(position: center, mass: mass, inverse: tensor.inverse, members: m0..<members.count, points: p0..<points.count, capsules: c0..<capsules.count, reach: reach, owner: owner)
        body.plane = pieces[list[0]].plane
        placed += capsules[c0...]
        bodies.append(body)
        active.append(bodies.count - 1)
        return bodies.count - 1
    }

    func wake(_ i: Int) {
        guard bodies[i].asleep else { return }
        bodies[i].asleep = false
        bodies[i].age = 0
        bodies[i].calm = 0
        active.append(i)
        sleepers.removeAll { $0 == i }
    }

    func advance() {
        let dt = Self.step
        for i in active { integrate(i, dt) }
        collide()
        active.removeAll { i in
            if bodies[i].asleep {
                sleepers.append(i)
                settled.append(i)
                if sleepers.count > 48 { sleepers.removeFirst() }
                return true
            }
            return false
        }
    }

    private func integrate(_ index: Int, _ dt: Float) {
        var b = bodies[index]
        b.age += dt
        b.velocity.y -= 9.81 * dt
        let axes = simd_float3x3(b.turn)
        b.world = axes * b.inverse * axes.transpose
        contacts.removeAll(keepingCapacity: true)
        let here = SIMD2(b.position.x, b.position.z)
        if simd_distance_squared(here, b.sampled) > 0.12 {
            b.plane = Self.slope(ground, here.x, here.y, 0.45)
            b.sampled = here
        }
        let n = simd_normalize(V3(-b.plane.x, 1, -b.plane.y))
        var deepest: Float = 0
        let weight = 1 / b.mass
        let lift = (b.position.y - b.floor(b.position)) * n.y
        if lift < b.reach + 0.05 {
            points.withUnsafeBufferPointer { list in
                for k in b.points {
                    let r = axes * list[k]
                    let h = lift + simd_dot(r, n)
                    if h < 0.004 {
                        let v = b.velocity + simd_cross(b.spin, r)
                        contacts.append(CampContact(arm: r, depth: -h, approach: simd_dot(v, n)))
                        deepest = max(deepest, -h)
                    }
                }
            }
        }
        if !contacts.isEmpty {
            contacts.withUnsafeMutableBufferPointer { list in
                for _ in 0..<4 {
                    for c in list {
                        var v = b.velocity + simd_cross(b.spin, c.arm)
                        let lever = simd_cross(c.arm, n)
                        let k = weight + simd_dot(lever, b.world * lever)
                        let bounce: Float = c.approach < -1.4 ? -c.approach * 0.22 : 0
                        let push = (max(bounce, min(c.depth * 6, 0.5)) - simd_dot(v, n)) / k
                        if push <= 0 { continue }
                        b.velocity += n * (push * weight)
                        b.spin += b.world * (lever * push)
                        v = b.velocity + simd_cross(b.spin, c.arm)
                        v -= n * simd_dot(v, n)
                        let slide = simd_length(v)
                        if slide > 1e-4 {
                            let t = v / slide
                            let twist = simd_cross(c.arm, t)
                            let drag = min(0.66 * push, slide / (weight + simd_dot(twist, b.world * twist)))
                            b.velocity -= t * drag * weight
                            b.spin -= b.world * (twist * drag)
                        }
                    }
                }
            }
            let settle = max(0, 1 - (1.5 + b.age * 0.9) * dt)
            b.spin *= settle
            b.velocity *= max(0, 1 - (0.5 + b.age * 0.6) * dt)
        }
        if let hinge = b.hinge {
            let r = axes * b.grip
            let error = b.position + r - hinge
            let v = b.velocity + simd_cross(b.spin, r)
            let s = simd_float3x3(columns: (V3(0, r.z, -r.y), V3(-r.z, 0, r.x), V3(r.y, -r.x, 0)))
            let k = simd_float3x3(diagonal: V3(repeating: weight)) - s * b.world * s
            let j = k.inverse * (-(v + error * 12))
            b.velocity += j * weight
            b.spin += b.world * simd_cross(r, j)
            if b.turn.act(V3(0, 1, 0)).y < 0.3 || b.age > 7 { b.hinge = nil }
        }
        let limit: Float = 14
        let pace = simd_length(b.velocity)
        if pace > limit { b.velocity *= limit / pace }
        b.spin *= 1 - 0.25 * dt
        let rate = simd_length(b.spin)
        if rate > 18 { b.spin *= 18 / rate }
        b.position += b.velocity * dt
        b.position.y += deepest * 0.18
        if rate > 1e-4 { b.turn = simd_normalize(simd_quatf(angle: min(rate, 18) * dt, axis: b.spin / rate) * b.turn) }
        if let near = fences[b.owner] {
            let base = b.position.y - b.reach
            for f in near where base < f.top {
                let out = f.push(SIMD2(b.position.x, b.position.z), min(b.reach, 0.35))
                let far = simd_length(out)
                if far <= 0 { continue }
                let way = out / far, step = min(far, 0.06)
                b.position.x += way.x * step
                b.position.z += way.y * step
                let into = b.velocity.x * way.x + b.velocity.z * way.y
                if into < 0 {
                    b.velocity.x -= way.x * into * 1.25
                    b.velocity.z -= way.y * into * 1.25
                }
            }
        }
        let quiet = simd_length_squared(b.velocity) < 0.035 && rate < 0.42 && !contacts.isEmpty && b.hinge == nil
        b.calm = quiet ? b.calm + dt : max(0, b.calm - dt * 2)
        if b.calm > 0.35 || (b.age > 8 && !contacts.isEmpty) || b.age > 14 {
            b.asleep = true
            b.velocity = .zero
            b.spin = .zero
        }
        bodies[index] = b
        let fresh = simd_float3x3(b.turn)
        for k in b.capsules {
            let c = capsules[k]
            placed[k] = CampCapsule(a: b.position + fresh * c.a, b: b.position + fresh * c.b, radius: c.radius)
        }
    }

    private func collide() {
        let count = min(active.count, 64)
        for n in 0..<count {
            let i = active[n]
            for m in (n + 1)..<max(n + 1, count) { meet(i, active[m]) }
            for j in sleepers { meet(i, j) }
        }
    }

    private func meet(_ i: Int, _ j: Int) {
        let gap = bodies[j].position - bodies[i].position
        let reach = bodies[i].reach + bodies[j].reach
        if simd_length_squared(gap) > reach * reach { return }
        if bodies[i].owner == bodies[j].owner, bodies[i].hinge != nil, bodies[j].hinge != nil { return }
        let still = bodies[j].asleep
        for a in bodies[i].capsules {
            for b in bodies[j].capsules {
                let p = placed[a], q = placed[b]
                let limit = p.radius + q.radius
                let (x, y) = Self.closest(p, q)
                let d = y - x
                let square = simd_length_squared(d)
                if square >= limit * limit || square < 1e-9 { continue }
                let length = square.squareRoot()
                let n = d / length
                let point = (x + y) / 2
                let ra = point - bodies[i].position, rb = point - bodies[j].position
                let wa = 1 / bodies[i].mass, wb = still ? 0 : 1 / bodies[j].mass
                let va = bodies[i].velocity + simd_cross(bodies[i].spin, ra)
                let vb = still ? V3.zero : bodies[j].velocity + simd_cross(bodies[j].spin, rb)
                let speed = simd_dot(vb - va, n)
                let ta = simd_cross(ra, n), tb = simd_cross(rb, n)
                let k = wa + wb + simd_dot(ta, bodies[i].world * ta) + (still ? 0 : simd_dot(tb, bodies[j].world * tb))
                let bias = min((limit - length) * 5, 0.7)
                let push = (bias - speed * (speed < -1.5 ? 1.15 : 1)) / k
                if push <= 0 { continue }
                let relative = vb - va - n * speed
                let slide = simd_length(relative)
                let impulse = n * push - (slide > 1e-3 ? relative / slide * min(push * 0.35, slide / k * 0.5) : .zero)
                bodies[i].velocity -= impulse * wa
                bodies[i].spin -= bodies[i].world * simd_cross(ra, impulse)
                if !still {
                    bodies[j].velocity += impulse * wb
                    bodies[j].spin += bodies[j].world * simd_cross(rb, impulse)
                }
            }
        }
    }

    private static func closest(_ p: CampCapsule, _ q: CampCapsule) -> (V3, V3) {
        let u = p.b - p.a, v = q.b - q.a, w = p.a - q.a
        let a = simd_dot(u, u), e = simd_dot(v, v), f = simd_dot(v, w), c = simd_dot(u, w), b = simd_dot(u, v)
        var s: Float = 0, t: Float = 0
        if a > 1e-8 {
            let d = a * e - b * b
            s = d > 1e-8 ? min(1, max(0, (b * f - c * e) / d)) : 0.5
        }
        t = e > 1e-8 ? (b * s + f) / e : 0
        if t < 0 || t > 1 {
            t = min(1, max(0, t))
            s = a > 1e-8 ? min(1, max(0, (b * t - c) / a)) : 0
        }
        return (p.a + u * s, q.a + v * t)
    }
}

private final class CampBatch {
    let node = SCNNode()
    private var buffers: [MTLBuffer] = []
    private var orders: [MTLBuffer] = []
    private var elements: [SCNGeometryElement] = []
    private var faces: [SCNNode] = []
    private var issues = [0, 0, 0]
    private var issue = 0
    private var ranges: [Range<Int>] = []
    private(set) var frame = 0
    private let source: [UInt32]
    let count: Int
    private(set) var triangles = 0
    var late: Bool { triangles > 0 && issues[frame] != issue }

    init?(_ device: MTLDevice, _ packed: [CampPacked], _ indices: [UInt32], _ material: SCNMaterial, bounds: (SCNVector3, SCNVector3)) {
        count = packed.count
        source = indices
        guard count > 0, !indices.isEmpty else { return nil }
        for _ in 0..<3 {
            guard let buffer = device.makeBuffer(bytes: packed, length: count * MemoryLayout<CampPacked>.stride, options: .storageModeShared),
                  let order = device.makeBuffer(length: indices.count * 4, options: .storageModeShared) else { return nil }
            let element = SCNGeometryElement(buffer: order, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: 4)
            let geometry = SCNGeometry(sources: CampBatch.packed(buffer, count), elements: [element])
            geometry.materials = [material]
            geometry.boundingBox = bounds
            let face = SCNNode(geometry: geometry)
            face.isHidden = true
            face.name = "Camp works"
            node.addChildNode(face)
            buffers.append(buffer)
            orders.append(order)
            elements.append(element)
            faces.append(face)
        }
        node.isHidden = true
    }

    func choose(_ wanted: [Range<Int>]) {
        let need = wanted.reduce(0) { $0 + $1.count }
        node.isHidden = need == 0
        triangles = need / 3
        guard need > 0, wanted != ranges else { return }
        ranges = wanted
        issue += 1
    }

    static func packed(_ buffer: MTLBuffer, _ count: Int) -> [SCNGeometrySource] {
        let stride = MemoryLayout<CampPacked>.stride
        return [SCNGeometrySource(buffer: buffer, vertexFormat: .float3, semantic: .vertex, vertexCount: count, dataOffset: 0, dataStride: stride),
                SCNGeometrySource(buffer: buffer, vertexFormat: .char4Normalized, semantic: .normal, vertexCount: count, dataOffset: 12, dataStride: stride),
                SCNGeometrySource(buffer: buffer, vertexFormat: .half4, semantic: .color, vertexCount: count, dataOffset: 16, dataStride: stride),
                SCNGeometrySource(buffer: buffer, vertexFormat: .float2, semantic: .texcoord, vertexCount: count, dataOffset: 24, dataStride: stride)]
    }

    static func sources(_ buffer: MTLBuffer, _ count: Int) -> [SCNGeometrySource] {
        let stride = MemoryLayout<CampVertex>.stride
        return [SCNGeometrySource(buffer: buffer, vertexFormat: .float3, semantic: .vertex, vertexCount: count, dataOffset: 0, dataStride: stride),
                SCNGeometrySource(buffer: buffer, vertexFormat: .float3, semantic: .normal, vertexCount: count, dataOffset: 16, dataStride: stride),
                SCNGeometrySource(buffer: buffer, vertexFormat: .float4, semantic: .color, vertexCount: count, dataOffset: 32, dataStride: stride),
                SCNGeometrySource(buffer: buffer, vertexFormat: .float2, semantic: .texcoord, vertexCount: count, dataOffset: 48, dataStride: stride)]
    }

    func next() -> UnsafeMutablePointer<CampPacked> {
        frame = (frame + 1) % 3
        return buffers[frame].contents().bindMemory(to: CampPacked.self, capacity: count)
    }

    func show() {
        if late {
            let target = orders[frame].contents().bindMemory(to: UInt32.self, capacity: source.count)
            var total = 0
            source.withUnsafeBufferPointer { from in
                for r in ranges where !r.isEmpty && total + r.count <= source.count {
                    (target + total).update(from: from.baseAddress! + r.lowerBound, count: r.count)
                    total += r.count
                }
            }
            elements[frame].primitiveRange = NSRange(location: 0, length: total / 3)
            issues[frame] = issue
        }
        for (k, face) in faces.enumerated() where face.isHidden != (k != frame) { face.isHidden = k != frame }
    }
}

private let campGeometry = """
#pragma varyings
float4 campInfo;
float2 campUV;
float3 campPlace;
#pragma body
float4 campMark = _geometry.color;
float3 campAt = _geometry.position.xyz;
if (campMark.w < 0.0) {
    float t = scn_frame.time;
    float v = _geometry.texcoords[0].y;
    float u = _geometry.texcoords[0].x;
    float s = -campMark.w * v;
    float phase = campAt.x * 0.7 + campAt.z * 0.3;
    float wave = sin(t * 3.1 + phase - v * 4.4 + u * 1.1) + 0.45 * sin(t * 5.3 + phase * 2.0 - v * 8.0 + u * 2.4);
    campAt += float3(0.35, 0.10, 1.0) * s * (0.8 + wave * 0.75);
    _geometry.normal = normalize(_geometry.normal + float3(0.0, 1.0, 0.0) * sign(_geometry.normal.z) * -campMark.w * 2.2 * cos(t * 3.1 + phase - v * 4.4 + u * 1.1));
    _geometry.position.xyz = campAt;
}
out.campInfo = campMark;
out.campUV = _geometry.texcoords[0];
out.campPlace = campAt;
"""

enum CampGlow {
    static let wide = 200
    static let deep = 178
    static let cell: Float = 1.5
    static let corner = SIMD2<Float>(-150, -170)
    static let brazier: Float = 62
    static let full: Float = 12
    static let reach: Float = 18

    static let map: MTLTexture? = {
        let sheet = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: wide, height: deep, mipmapped: false)
        sheet.storageMode = .shared
        sheet.usage = .shaderRead
        let texture = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: sheet)
        if let texture { clear(texture) }
        return texture
    }()

    static func clear(_ texture: MTLTexture) {
        let none = [SIMD4<Float16>](repeating: .zero, count: wide * deep)
        none.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, wide, deep), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: wide * 8) }
    }

    static func power(size: Float, force: Float) -> Float { brazier * min(1.5, size * force / 0.165) }

    static let shader = """
    static float3 campFirelight(texture2d<float> map, float3 place, float3 normal, float time) {
        constexpr sampler near(filter::linear, address::clamp_to_edge);
        float2 spot = (place.xz + float2(150.0, 170.0)) / float2(300.0, 267.0);
        if (any(spot < 0.0) || any(spot > 1.0)) { return float3(0.0); }
        float4 fire = map.sample(near, spot);
        if (fire.z < 0.01) { return float3(0.0); }
        float3 toward = float3(fire.x, fire.w, fire.y) / fire.z - float3(0.0, place.y, 0.0);
        float flat = dot(toward.xz, toward.xz) + 2.0;
        float rise = toward.y * toward.y;
        float facing = saturate(dot(normal, toward / sqrt(flat - 2.0 + rise + 0.05)) * 0.9 + 0.1);
        return float3(1.0, 0.467, 0.089) * (fire.z * flat / (flat + rise) * facing);
    }
    """
}

private let campSurface = """
#pragma arguments
texture2d_array<float> campColor;
texture2d_array<float> campRelief;
texture2d<float> campLight;
float4 campLens;
//SCAN ARGUMENTS
#pragma varyings
float4 campInfo;
float2 campUV;
float3 campPlace;
#pragma declaration
//SCAN LIBRARY
constexpr sampler campSampler(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
CAMPFIRELIGHT
static float campGrit(float2 p) {
    float2 c = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = fract(sin(dot(c, float2(12.99, 78.23))) * 4375.5);
    float b = fract(sin(dot(c + float2(1, 0), float2(12.99, 78.23))) * 4375.5);
    float d = fract(sin(dot(c + float2(0, 1), float2(12.99, 78.23))) * 4375.5);
    float e = fract(sin(dot(c + float2(1, 1), float2(12.99, 78.23))) * 4375.5);
    return mix(mix(a, b, f.x), mix(d, e, f.x), f.y);
}
#pragma body
float2 uv = in.campUV;
float code = in.campInfo.x;
float keep = smoothstep(0.88, 1.12, campLens.w / max(distance(campLens.xyz, in.campPlace), 0.1));
float grain = fract(52.9829189 * fract(dot(floor(in.fragmentPosition.xy), float2(0.06711056, 0.00583715))));
if (code < 0.0) {
    code = -code - 1.0;
    if (grain < keep) { discard_fragment(); }
} else if (code > 15.5) {
    code -= 16.0;
} else if (grain >= keep) { discard_fragment(); }
uint skin = uint(code + 0.002);
float shade = fract(code + 0.002) * 5.0;
float char_ = saturate(in.campInfo.z);
float glow = max(in.campInfo.w, 0.0);
float3 wp = in.campPlace;
float high = in.campInfo.y;
float edge = 0.0;
if ((skin == 4 || skin == 5) && char_ > 0.02) {
    float2 q = skin == 5 ? uv * 2.0 : uv;
    float hole = campGrit(q * 5.0) * 0.55 + campGrit(q * 13.0) * 0.3 + campGrit(q * 37.0) * 0.15;
    float front = hole - char_ * 0.93 + 0.12;
    if (front < 0.0) { discard_fragment(); }
    edge = 1.0 - smoothstep(0.0, 0.035, front);
    char_ = saturate(char_ * 0.5 + 1.0 - smoothstep(0.0, 0.2, front));
}
float4 tone = campColor.sample(campSampler, uv, skin);
float4 relief = campRelief.sample(campSampler, uv, skin);
float raked = 1.0;
if (skin == 0) {
    float row = floor(uv.x / 16.0);
    uv.x -= row * 16.0 + 8.0;
    tone = campColor.sample(campSampler, uv, skin);
    relief = campRelief.sample(campSampler, uv, skin);
    //SCAN PLANK
}
//SCAN SKINS
if (skin == 2 || skin == 3 || skin == 6) { tone.rgb = mix(float3(dot(tone.rgb, float3(0.3, 0.6, 0.1))), tone.rgb, 0.62) * (skin == 6 ? 0.62 : 0.72); }
float3 base = tone.rgb * shade;
float3 N = normalize(_surface.normal);
float3 p1 = dfdx(_surface.position);
float3 p2 = dfdy(_surface.position);
float2 u1 = dfdx(uv);
float2 u2 = dfdy(uv);
float side = dot(cross(p1, p2), N) < 0.0 ? -1.0 : 1.0;
float3 a1 = cross(p2, N) * side;
float3 a2 = cross(N, p1) * side;
float3 T = a1 * u1.x + a2 * u2.x;
float3 B = a1 * u1.y + a2 * u2.y;
float lengthiest = max(dot(T, T), dot(B, B));
float2 nm = relief.xy * 2.0 - 1.0;
if (lengthiest > 1e-14) {
    float scale = rsqrt(lengthiest);
    N = normalize(T * scale * nm.x * raked + B * scale * nm.y + N * sqrt(max(0.05, 1.0 - dot(nm, nm))));
}
float3 wn = (scn_frame.inverseViewTransform * float4(N, 0.0)).xyz;
float damp = campGrit(wp.xz * 1.9 + wp.y * 1.3) * 0.6 + 0.4 * campGrit(wp.zx * 5.1 + wp.y * 3.0);
float soil = (1.0 - smoothstep(0.02, 0.5, high + (damp - 0.5) * 0.35));
base = mix(base, float3(0.045, 0.032, 0.021) * (0.7 + 0.6 * damp), soil * 0.62);
float moss = smoothstep(0.62, 0.92, wn.y) * smoothstep(0.56, 0.75, damp) * (skin == 1 || skin == 8 ? 0.55 : (skin == 0 ? 0.3 : 0.0));
base = mix(base, float3(0.040, 0.058, 0.018) * (0.5 + relief.z), moss);
float wet = 0.35 + 0.65 * smoothstep(0.35, 0.75, damp);
float cloth = skin == 4 || skin == 5 || skin == 6 ? 1.0 : 0.0;
base *= 1.0 - wet * 0.24;
float rough = mix(tone.a, tone.a * (cloth > 0.5 ? 0.86 : 0.52), wet * smoothstep(-0.2, 0.7, wn.y));
float crack = smoothstep(0.62, 0.32, relief.z);
base = mix(base, float3(0.011, 0.010, 0.010) * (0.6 + 1.1 * relief.z), smoothstep(0.0, 0.55, char_));
rough = mix(rough, 0.82, char_);
float metal = skin == 7 ? relief.w * (1.0 - soil * 0.6) * (1.0 - char_ * 0.7) * smoothstep(0.1, 0.25, shade) : 0.0;
_surface.diffuse = float4(base, 1.0);
_surface.metalness = metal;
_surface.roughness = clamp(rough, 0.14, 1.0);
_surface.normal = N;
_surface.ambientOcclusion = mix(1.0, relief.z, 0.65) * (0.6 + 0.4 * smoothstep(-0.05, 0.45, high));
float pulse = 0.72 + 0.28 * sin(scn_frame.time * 2.7 + wp.x * 7.0 + wp.z * 5.0) * campGrit(wp.xz * 3.0 + scn_frame.time * 0.4);
float ember = glow * pulse * mix(0.10, 1.0, crack) * (0.35 + 0.65 * campGrit(uv * 9.0));
_surface.emission = float4(float3(1.0, 0.20, 0.025) * (ember * 1.6 + edge * 1.4 * step(0.001, glow)), 1.0);
_surface.emission.rgb += base * (1.0 - metal) * campFirelight(campLight, wp, wn, scn_frame.time);
"""

private let leafGeometry = """
#pragma varyings
float3 leafNormal;
float3 leafTone;
#pragma body
float leafFree = _geometry.texcoords[0].x * smoothstep(0.6, 4.0, _geometry.color.x);
float leafPhase = scn_frame.time * 1.7 + _geometry.position.x * 0.8 + _geometry.position.z * 1.1;
_geometry.position.xyz += float3(0.075, 0.02, 0.05) * leafFree * (sin(leafPhase) + 0.5 * sin(leafPhase * 2.3 + _geometry.position.y));
out.leafNormal = (scn_node.modelViewTransform * float4(_geometry.normal, 0.0)).xyz;
out.leafTone = _geometry.color.xyz;
"""

private let leafSurface = """
#pragma varyings
float3 leafNormal;
float3 leafTone;
#pragma body
float leafCut = 0.36 + in.leafTone.z * 0.75;
if (_surface.diffuse.a < leafCut) { discard_fragment(); }
_surface.normal = normalize(in.leafNormal);
float3 leafBase = _surface.diffuse.rgb / max(_surface.diffuse.a, 0.36);
leafBase = leafBase.g * float3(0.085, 0.125, 0.050) * 1.5;
_surface.diffuse = float4(mix(leafBase, float3(0.02, 0.013, 0.008), saturate(in.leafTone.z * 2.2)), 1.0);
_surface.specular = float4(0.06, 0.075, 0.08, 1.0);
_surface.shininess = 20.0;
"""

private let campSpriteVertex = """
#pragma arguments
float campTime;
#pragma varyings
float2 spriteUV;
float4 spriteInfo;
float spriteKind;
#pragma body
float4 mark = _geometry.color;
float3 shape = _geometry.normal;
float2 corner = _geometry.texcoords[0];
float3 middle = _geometry.position.xyz;
float kind = floor(shape.z + 0.5);
float3 right = scn_frame.inverseViewTransform[0].xyz;
float3 up = scn_frame.inverseViewTransform[1].xyz;
float3 back = scn_frame.inverseViewTransform[2].xyz;
if (kind < 0.5) {
    float3 flat_ = normalize(float3(right.x, 0.0, right.z) + float3(1e-5, 0.0, 0.0));
    float3 rise = normalize(float3(0.0, 1.0, 0.0) + back * max(0.0, back.y) * -0.75);
    middle += flat_ * corner.x * shape.x + rise * (corner.y + 1.0) * shape.y + back * 0.12;
} else if (kind < 1.5) {
    float c = cos(mark.x * 6.28);
    float s = sin(mark.x * 6.28);
    float2 spun = float2(corner.x * c - corner.y * s, corner.x * s + corner.y * c);
    middle += (right * spun.x + up * spun.y) * shape.x;
} else if (kind < 3.5) {
    float2 spun = float2(corner.x * cos(mark.x * 6.28) - corner.y * sin(mark.x * 6.28), corner.x * sin(mark.x * 6.28) + corner.y * cos(mark.x * 6.28));
    corner = spun;
} else {
    float c = cos(mark.x);
    float s = sin(mark.x);
    float2 spun = float2(corner.x * shape.x, corner.y * shape.y);
    middle += right * (spun.x * c - spun.y * s) + up * (spun.x * s + spun.y * c);
}
_geometry.position = float4(middle, 1.0);
_geometry.normal = float3(0.0, 1.0, 0.0);
out.spriteUV = corner;
out.spriteInfo = mark;
out.spriteKind = kind;
"""

private let campSpriteFragment = """
#pragma arguments
float campTime;
#pragma varyings
float2 spriteUV;
float4 spriteInfo;
float spriteKind;
#pragma transparent
#pragma declaration
static float campCell(float2 p) {
    float2 c = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = fract(sin(dot(c, float2(12.99, 78.23))) * 4375.5);
    float b = fract(sin(dot(c + float2(1, 0), float2(12.99, 78.23))) * 4375.5);
    float d = fract(sin(dot(c + float2(0, 1), float2(12.99, 78.23))) * 4375.5);
    float e = fract(sin(dot(c + float2(1, 1), float2(12.99, 78.23))) * 4375.5);
    return mix(mix(a, b, f.x), mix(d, e, f.x), f.y);
}
static float campCloud(float2 p) {
    return campCell(p) * 0.55 + campCell(p * 2.1 + 9.0) * 0.29 + campCell(p * 4.3 + 21.0) * 0.16;
}
#pragma body
float2 uv = in.spriteUV;
float4 mark = in.spriteInfo;
float kind = floor(in.spriteKind + 0.5);
float3 color = float3(0.0);
float alpha = 0.0;
if (kind < 0.5) {
    float h = uv.y * 0.5 + 0.5;
    float seed = mark.x * 71.0;
    float wide = mark.w;
    float t = campTime * (1.5 + mark.x * 0.5);
    float tongue = campCloud(float2(uv.x * 2.4 + seed * 3.0, t * 0.85)) * 0.7 + campCell(float2(uv.x * 6.0 + seed, t * 1.9)) * 0.3;
    float top = mix(1.0, saturate(0.12 + 1.15 * tongue) * (1.0 - 0.5 * uv.x * uv.x), wide);
    float foot = mix(0.0, 0.05 + 0.16 * campCell(float2(uv.x * 4.0 + seed * 5.0, t * 0.6)) + 0.22 * uv.x * uv.x, wide);
    float s = max(0.0, h - foot) / max(top - foot, 0.08);
    float2 flow = float2(uv.x * mix(1.5, 3.2, wide) + seed, h * 1.9 - t * 1.25);
    float warp = campCloud(flow * 1.3 + float2(0.0, -t * 0.4));
    float lick = campCloud(float2(uv.x * mix(2.6, 5.2, wide) + seed * 1.7 + (warp - 0.5) * 1.8, h * 2.5 - t * 1.9));
    float x = uv.x + (warp - 0.5) * mix(1.15, 0.35, wide) * h + 0.16 * sin(t * 2.3 + seed + h * 3.0) * h * (1.0 - wide);
    float width = mix(0.62 * sqrt(saturate(s * 7.0)) * pow(saturate(1.0 - s), 0.62), 0.94, wide);
    float body = 1.0 - abs(x) / max(width, 0.001);
    float heat = mix(body * 0.95 - h * 0.22, saturate(body * 2.6) * (1.05 - s) * 1.15, wide) + (lick - 0.58) * (1.1 + 2.1 * h);
    heat = smoothstep(-0.05, 1.0, heat) * smoothstep(foot, foot + mix(0.08, 0.22, wide), h) * smoothstep(1.0, mix(0.72, 0.45, wide), abs(uv.x)) * smoothstep(1.0, 0.86, h);
    color = float3(0.13, 0.021, 0.0025) * smoothstep(0.02, 0.5, heat);
    color += float3(0.29, 0.155, 0.032) * smoothstep(0.3, 0.75, heat);
    color += float3(0.58, 0.60, 0.36) * smoothstep(0.55, 0.92, heat);
    color *= mark.y * CAMPFLAMECORE * mix(1.0, 0.5, wide);
    alpha = smoothstep(0.05, 0.75, heat) * 0.85 * mark.y;
} else if (kind < 1.5) {
    float d = length(uv);
    float puff = campCloud(uv * 1.5 + mark.x * 57.0);
    float fine = campCell(uv * 7.0 + mark.x * 31.0);
    float body = smoothstep(0.0, 0.8, 1.0 - d) * smoothstep(0.22, 0.75, puff + (1.0 - d) * 0.42 - fine * 0.1);
    alpha = body * mark.y;
    float3 soot = mix(float3(0.018, 0.019, 0.023), float3(0.085, 0.095, 0.115), saturate(puff * 0.9 + uv.y * 0.22));
    float3 dust = mix(float3(0.10, 0.085, 0.065), float3(0.23, 0.20, 0.165), puff);
    color = mix(soot, dust, saturate(-mark.z)) + float3(0.9, 0.2, 0.03) * max(mark.z, 0.0) * 0.32 * puff;
    color *= alpha;
} else if (kind < 2.5) {
    float d = length(uv);
    float rag = campCloud(uv * 2.3 + mark.x * 43.0);
    float reach = 1.0 - smoothstep(0.62, 0.8, d + (rag - 0.5) * 0.5);
    float sheen = campCell(uv * 5.0 + mark.x * 11.0);
    float crackle = smoothstep(0.56, 0.7, campCloud(uv * 6.0 + float2(campTime * 0.12, -campTime * 0.09)));
    color = mix(float3(0.006, 0.006, 0.008), float3(0.045, 0.055, 0.075), sheen * sheen * mark.w) * reach * mark.y;
    color += float3(1.0, 0.24, 0.03) * crackle * mark.z * reach * 0.9;
    alpha = reach * mark.y;
} else if (kind < 3.5) {
    float d = saturate(1.0 - dot(uv, uv));
    float patch = 0.45 + 0.75 * campCloud(uv * 6.0 + mark.x * 19.0);
    color = float3(1.0, 0.36, 0.09) * d * d / (1.0 + 9.0 * dot(uv, uv)) * patch * mark.y * (0.86 + 0.14 * sin(campTime * 11.0 + mark.x * 40.0) * sin(campTime * 7.3 + mark.x * 17.0));
} else if (kind < 4.5) {
    float d = saturate(1.0 - length(uv));
    float core = saturate(d * 2.4);
    color = mix(float3(1.0, 0.42, 0.10) * d * 6.0, float3(1.0, 0.80, 0.46) * core * core * CAMPFLAMECORE * 1.5, mark.z) * mark.y;
    alpha = core * core * mark.z * mark.y;
} else {
    float keep = step(abs(uv.x) + 0.35 * campCell(float2(uv.y * 4.0 + mark.w * 9.0, 1.0)), 0.95);
    color = float3(0.066, 0.056, 0.045) * (0.45 + 0.7 * campCell(float2(uv.x * 4.0, uv.y * 1.5) + mark.w * 7.0)) * keep * mark.y;
    alpha = keep * mark.y;
}
_output.color = float4(color, alpha);
"""

private func campBooks(_ device: MTLDevice, _ scans: [Scan]) -> [MTLTexture]? {
    let found = scans.compactMap { Scans.shared.maps($0) }
    guard found.count == scans.count, let queue = device.makeCommandQueue(), let work = queue.makeCommandBuffer(), let copy = work.makeBlitCommandEncoder() else { return nil }
    var books: [MTLTexture] = []
    for pages in [found.map(\.albedo), found.map(\.normal), found.map { $0.packed.parent ?? $0.packed }] {
        let side = pages.map(\.width).max() ?? 0
        let plan = MTLTextureDescriptor()
        plan.textureType = .type2DArray
        plan.pixelFormat = pages[0].pixelFormat
        plan.width = side
        plan.height = side
        plan.arrayLength = pages.count
        plan.mipmapLevelCount = pages.map(\.mipmapLevelCount).max() ?? 1
        plan.storageMode = .private
        plan.usage = .shaderRead
        let even = pages.enumerated().allSatisfy { $1.pixelFormat == plan.pixelFormat && $1.width == $1.height && ($1.width == side || ($0 == 2 && $1.width * 2 == side)) }
        guard even, let book = device.makeTexture(descriptor: plan) else { copy.endEncoding(); return nil }
        for (k, page) in pages.enumerated() {
            let skip = page.width == side ? 0 : 1
            for level in 0..<min(page.mipmapLevelCount, plan.mipmapLevelCount - skip) {
                copy.copy(from: page, sourceSlice: 0, sourceLevel: level, to: book, destinationSlice: k, destinationLevel: level + skip, sliceCount: 1, levelCount: 1)
            }
        }
        books.append(book)
    }
    copy.endEncoding()
    work.commit()
    work.waitUntilCompleted()
    return work.status == .completed ? books : nil
}

private let campRead = """

static ScanTexel campRead(texture2d_array<float> albedo, texture2d_array<float> normal, texture2d_array<float> packed, uint page, float2 uv, float2 dx, float2 dy) {
    float2 at = float2(uv.x, -uv.y);
    gradient2d slope(float2(dx.x, -dx.y), float2(dy.x, -dy.y));
    float wide = max(length(dx), length(dy)) * 2048.0;
    float thin = max(min(length(dx), length(dy)) * 2048.0, wide * 0.25);
    level flat_(max(1.0, 0.5 * log2(max(wide * thin, 1e-6))));
    bool half_ = page == 2;
    float4 p = (half_ ? packed.sample(scanSampler, at, page, flat_) : packed.sample(scanSampler, at, page, slope));
    ScanTexel s;
    s.color = (half_ ? albedo.sample(scanSampler, at, page, flat_) : albedo.sample(scanSampler, at, page, slope)).rgb;
    s.normal = (half_ ? normal.sample(scanSampler, at, page, flat_) : normal.sample(scanSampler, at, page, slope)).xyz * 2.0 - 1.0;
    float span = clamp(length(s.normal), 0.5, 1.0);
    float spread = 2.0 * (1.0 - span * span) / (span * (3.0 - span * span));
    float gloss = max(p.r * p.r, 0.0025);
    s.rough = sqrt(sqrt(saturate(gloss * gloss + clamp(spread - 0.02, 0.0, 0.4))));
    s.occlusion = p.g;
    s.height = p.b;
    s.metal = p.a;
    return s;
}
"""

private let campPlank = """
float across = uv.x * 2.0;
float wave = fract(across * 0.5) * 2.0;
raked = wave < 1.0 ? 1.0 : -1.0;
float fold_ = wave < 1.0 ? wave : 2.0 - wave;
float seams[10] = { 0.0613, 0.1663, 0.28, 0.3938, 0.5038, 0.6175, 0.7288, 0.84, 0.9513, 1.0613 };
int plank = clamp(int(row), 0, 8);
float pitch = seams[plank + 1] - seams[plank];
float2 at = float2(seams[plank] + pitch * (0.09 + 0.82 * fold_), uv.y * 0.28 + row * 0.137);
float2 dx = float2(dfdx(uv.x) * 2.0 * raked * pitch * 0.82, dfdx(uv.y) * 0.28);
float2 dy = float2(dfdy(uv.x) * 2.0 * raked * pitch * 0.82, dfdy(uv.y) * 0.28);
ScanTexel wood = campRead(scanColors, scanBumps, scanPacks, 0, at, dx, dy);
tone = float4(mix(float3(dot(wood.color, float3(0.3, 0.6, 0.1))), wood.color, 0.8) * 1.5, wood.rough);
relief = float4(wood.normal.xy * 0.5 + 0.5, wood.occlusion * 0.7 + wood.height * 0.3, 0.0);
"""

private let campSkins = """
if (skin == 1) {
    ScanTexel t = campRead(scanColors, scanBumps, scanPacks, 1, uv * 0.72, dfdx(uv) * 0.72, dfdy(uv) * 0.72);
    tone = float4(mix(float3(dot(t.color, float3(0.3, 0.6, 0.1))), t.color, 0.55) * 1.25, t.rough);
    relief = float4(t.normal.xy * 0.5 + 0.5, t.occlusion * 0.6 + t.height * 0.4, 0.0);
} else if (skin == 4 || skin == 5) {
    float2 weave = (skin == 5 ? uv * float2(1.06, 1.75) : uv) / 0.27;
    ScanTexel t = campRead(scanColors, scanBumps, scanPacks, 2, weave, dfdx(weave), dfdy(weave));
    tone.rgb *= t.color / 0.42 * (skin == 4 ? 0.62 : 0.72);
    tone.a = t.rough;
    relief = float4(mix(relief.xy, t.normal.xy * 0.5 + 0.5, 0.65), 0.5 * relief.z + 0.5 * t.occlusion, 0.0);
} else if (skin == 7) {
    ScanTexel t = campRead(scanColors, scanBumps, scanPacks, 3, uv * 0.6, dfdx(uv) * 0.6, dfdy(uv) * 0.6);
    tone = float4(t.color * 0.55, clamp(t.rough + 0.08, 0.3, 1.0));
    relief = float4(t.normal.xy * 0.5 + 0.5, t.occlusion, t.metal * 0.75);
} else if (skin == 8) {
    ScanTexel t = campRead(scanColors, scanBumps, scanPacks, 4, uv * 0.45, dfdx(uv) * 0.45, dfdy(uv) * 0.45);
    tone = float4(t.color * 1.25, t.rough);
    relief = float4(t.normal.xy * 0.5 + 0.5, t.occlusion, 0.0);
}
"""

private struct CampPixel: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<SIMD4<UInt8>>
}

private struct CampGrid: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<SIMD4<Float>>
}

private func campTile(_ x: Float, _ y: Float, _ px: Int, _ py: Int, _ seed: Int) -> Float {
    let i = Int(floor(x)), j = Int(floor(y))
    var u = x - Float(i), v = y - Float(j)
    u = u * u * (3 - 2 * u)
    v = v * v * (3 - 2 * v)
    func at(_ a: Int, _ b: Int) -> Float {
        let c = ((a % px) + px) % px, d = ((b % py) + py) % py
        return campHash(c &* 73 &+ d &* 9241 &+ seed &* 77773)
    }
    let a = at(i, j) + (at(i + 1, j) - at(i, j)) * u
    let b = at(i, j + 1) + (at(i + 1, j + 1) - at(i, j + 1)) * u
    return a + (b - a) * v
}

private func campFractal(_ u: Float, _ v: Float, _ px: Int, _ py: Int, _ octaves: Int, _ seed: Int) -> Float {
    var total: Float = 0, weight: Float = 0.5, sum: Float = 0
    var fx = px, fy = py
    for o in 0..<octaves {
        total += campTile(u * Float(fx), v * Float(fy), fx, fy, seed + o) * weight
        sum += weight
        weight *= 0.52
        fx *= 2
        fy *= 2
    }
    return total / sum
}

private func campBlend(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * min(1, max(0, t)) }

private func campRamp(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private func campTexel(_ layer: Int, _ u: Float, _ v: Float) -> (color: V3, rough: Float, height: Float, metal: Float) {
    switch layer {
    case 0:
        var su = u + (campFractal(u, v, 3, 2, 3, 11) - 0.5) * 0.05
        var knot: Float = 0
        for (kx, ky, r) in [(Float(0.27), Float(0.31), Float(0.05)), (0.74, 0.77, 0.036)] {
            var dx = u - kx, dy = (v - ky) * 0.55
            dx -= dx.rounded(); dy -= (dy / 0.55).rounded() * 0.55
            let d = (dx * dx + dy * dy).squareRoot()
            su += dx * 0.45 * exp(-d * d / (r * r * 3))
            knot = max(knot, 1 - campRamp(r * 0.5, r * 1.1, d))
        }
        let fiber = campFractal(su, v, 46, 3, 3, 21), broad = campFractal(su, v, 7, 2, 3, 31)
        let lane = su * 9 + 0.12 * sin(v * 2 * .pi) + 0.05 * sin(v * 6 * .pi + 1), slot = Int(floor(lane))
        let column = ((slot % 9) + 9) % 9
        let middle = 0.2 + 0.6 * campHash(column + 411), head = campHash(column + 431), span = 0.12 + 0.22 * campHash(column + 451)
        var along = abs(v - head)
        along = min(along, 1 - along)
        let open = max(0, 1 - along / span) * 0.045
        let crack = open > 0 ? campRamp(open + 0.02, open * 0.4, abs(lane - floor(lane) - middle)) * min(1, open * 60) : 0
        let rings = 0.5 + 0.5 * sin(su * 2 * .pi * 13 + broad * 5)
        var c = campBlend(V3(0.44, 0.32, 0.21), V3(0.66, 0.58, 0.47), broad * 0.9 + rings * 0.2 - 0.1)
        c *= 0.62 + 0.62 * fiber
        c = campBlend(c, V3(0.15, 0.09, 0.055), knot * 0.85)
        c *= 1 - 0.78 * crack
        return (c, 0.66 + 0.2 * fiber, 0.5 + 0.34 * fiber + 0.08 * rings - 0.45 * crack - knot * 0.06, 0)
    case 1:
        let warp = campFractal(u, v, 4, 3, 3, 51) - 0.5
        let a = abs(campTile((u + warp * 0.10) * 13, v * 2.0, 13, 2, 53) * 2 - 1), b = abs(campTile((u - warp * 0.08) * 29, v * 5, 29, 5, 55) * 2 - 1)
        let ridge = campRamp(0.03, 0.4, min(a * 1.1, b * 1.6 + 0.1))
        let fine = campFractal(u, v, 28, 18, 3, 57)
        let lichen = campRamp(0.6, 0.72, campFractal(u, v, 6, 6, 4, 59))
        var c = campBlend(V3(0.19, 0.14, 0.105), V3(0.54, 0.45, 0.36), ridge * 0.75 + (fine - 0.5) * 0.6)
        c = campBlend(c, V3(0.42, 0.45, 0.36), lichen * ridge * 0.6)
        return (c, 0.88, ridge * 0.72 + fine * 0.28, 0)
    case 2:
        let fiber = campFractal(u, v, 60, 4, 3, 61), broad = campFractal(u, v, 9, 3, 3, 63)
        let c = campBlend(V3(0.60, 0.42, 0.24), V3(0.86, 0.69, 0.46), fiber * 0.75 + broad * 0.35) * (0.8 + 0.25 * broad)
        return (c, 0.8, fiber * 0.85 + broad * 0.15, 0)
    case 3:
        let x = u - 0.5, y = v - 0.5
        let d = (x * x + y * y).squareRoot(), angle = atan2(y, x)
        let wave = d + 0.012 * sin(angle * 3 + 1) + 0.007 * sin(angle * 7)
        let ring = 0.5 + 0.5 * sin(wave * 2 * .pi * 27)
        let ray = campRamp(0.93, 1.0, abs(sin(angle * 3.5 + 0.6 * sin(d * 20)))) * campRamp(0.03, 0.12, d)
        let fine = campFractal(u, v, 40, 40, 2, 71)
        var c = campBlend(V3(0.50, 0.35, 0.21), V3(0.74, 0.58, 0.39), ring * 0.7 + fine * 0.4 - 0.1)
        c = campBlend(c, V3(0.24, 0.16, 0.1), campRamp(0.41, 0.46, d))
        c *= (1 - 0.7 * ray) * (0.7 + 0.5 * campFractal(u, v, 5, 5, 3, 73))
        return (c, 0.82, ring * 0.25 + fine * 0.3 + 0.4 - ray * 0.6, 0)
    case 4, 5:
        let n: Float = layer == 4 ? 96 : 84
        let p = u * n, q = v * n
        let over = (Int(floor(p)) + Int(floor(q))) % 2 == 0
        let fp = p - floor(p), fq = q - floor(q)
        let warpThread = max(0, sin(fp * .pi)).squareRoot() * (over ? 1 : 0.55), weft = max(0, sin(fq * .pi)).squareRoot() * (over ? 0.55 : 1)
        let slub = campTile(p, v * 6, Int(n), 6, 81) * 0.5 + campTile(u * 6, q, 6, Int(n), 83) * 0.5
        let thread = max(warpThread, weft) * (0.72 + 0.4 * slub)
        let stain = campFractal(u, v, 3, 3, 4, 85), fold = campFractal(u, v, 2, 5, 2, 87)
        if layer == 4 {
            var c = campBlend(V3(0.47, 0.42, 0.33), V3(0.76, 0.71, 0.59), stain * 1.2 - 0.1) * (0.6 + 0.45 * thread)
            c = campBlend(c, V3(0.40, 0.33, 0.24), campRamp(0.5, 0.95, campFractal(u, v, 3, 2, 5, 89)) * 0.6)
            let seam = abs(v - 0.5)
            let stitch: Float = seam < 0.012 && sin(u * 2 * .pi * 42) > 0 ? 1 : 0
            c *= 1 - 0.3 * campRamp(0.022, 0.012, seam)
            c = campBlend(c, V3(0.2, 0.16, 0.11), stitch * 0.7)
            return (c, 0.93, thread * 0.5 + fold * 0.3 + campRamp(0.03, 0.02, seam) * 0.2, 0)
        }
        let x = abs(u - 0.5)
        var c = campBlend(V3(0.36, 0.075, 0.05), V3(0.56, 0.13, 0.075), stain) * (0.62 + 0.45 * thread)
        let ochre = V3(0.72, 0.52, 0.23) * (0.6 + 0.45 * thread) * (0.8 + 0.3 * stain)
        let y = v - 0.40
        let d = (x * x + y * y * 0.55).squareRoot()
        let angle = atan2(x, -y)
        let bar: Bool = x < 0.4 && abs(v - 0.60 - x * 0.12) < 0.018
        let gate: Bool = y > 0 && y < 0.10 && x > 0.05 && x < 0.085
        let disc: Bool = y < 0.012 && d > 0.10 && d < 0.145
        let ray: Bool = y < 0 && d > 0.175 && d < 0.29 && abs(sin(angle * 4)) < 0.2 + (0.29 - d) * 1.2
        let band: Bool = (v > 0.055 && v < 0.075) || (v > 0.76 && v < 0.775) || (v > 0.79 && v < 0.82) || x > 0.468
        if bar || gate || disc || ray || band { c = ochre }
        c = campBlend(c, V3(0.12, 0.09, 0.07), campRamp(0.62, 0.8, campFractal(u, v, 5, 4, 3, 91)) * 0.6 + campRamp(0.85, 1, v) * 0.35)
        return (c, 0.9, thread * 0.6 + fold * 0.3, 0)
    case 6:
        let s = u * 3 + v * 4
        let strand = s - floor(s)
        let round = max(0, sin(strand * .pi)).squareRoot()
        let fiber = campTile((u * 3 - v * 9) * 12, (v * 4 + u) * 4, 36, 16, 93)
        let c = campBlend(V3(0.24, 0.17, 0.09), V3(0.67, 0.54, 0.34), round * 0.75 + fiber * 0.35 - 0.05)
        return (c, 0.94, round * 0.8 + fiber * 0.2, 0)
    case 7:
        let dent = campFractal(u, v, 9, 9, 3, 101), rust = campFractal(u, v, 5, 5, 5, 103), pit = campFractal(u, v, 40, 40, 3, 105)
        let r = campRamp(0.47, 0.64, rust)
        var c = campBlend(V3(0.36, 0.365, 0.38), V3(0.52, 0.52, 0.53), dent)
        c = campBlend(c, campBlend(V3(0.24, 0.12, 0.065), V3(0.46, 0.24, 0.11), pit), r * 0.9)
        return (c, 0.4 + 0.42 * r + 0.12 * pit, dent * 0.65 + pit * (0.12 + 0.3 * r), 1 - 0.92 * r)
    default:
        let broad = campFractal(u, v, 4, 4, 5, 111), speck = campFractal(u, v, 60, 60, 2, 113), vein = abs(campFractal(u, v, 5, 5, 4, 115) * 2 - 1)
        let crack = campRamp(0.03, 0, vein)
        var c = campBlend(V3(0.33, 0.32, 0.31), V3(0.55, 0.535, 0.50), broad * 1.3 - 0.15) * (0.7 + 0.55 * speck)
        c = campBlend(c, V3(0.50, 0.50, 0.36), campRamp(0.6, 0.7, campFractal(u, v, 7, 7, 4, 117)) * 0.45)
        c *= 1 - 0.5 * crack
        return (c, 0.8, broad * 0.6 + speck * 0.35 - crack * 0.3, 0)
    }
}

private func campTextures(_ device: MTLDevice) -> (MTLTexture, MTLTexture)? {
    let size = 512, layers = 9
    func make(_ format: MTLPixelFormat) -> MTLTexture? {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = format
        d.width = size
        d.height = size
        d.arrayLength = layers
        d.mipmapLevelCount = 9
        d.usage = .shaderRead
        d.storageMode = .shared
        return device.makeTexture(descriptor: d)
    }
    guard let color = make(.rgba8Unorm_srgb), let relief = make(.rgba8Unorm), let queue = device.makeCommandQueue(), let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return nil }
    let total = size * size
    let tones = UnsafeMutablePointer<SIMD4<UInt8>>.allocate(capacity: total * layers), bumps = UnsafeMutablePointer<SIMD4<UInt8>>.allocate(capacity: total * layers)
    let fields = UnsafeMutablePointer<SIMD4<Float>>.allocate(capacity: total * layers)
    defer { tones.deallocate(); bumps.deallocate(); fields.deallocate() }
    let a = CampPixel(pointer: tones), b = CampPixel(pointer: bumps), g = CampGrid(pointer: fields)
    let depth: [Float] = [4, 6, 3, 2.6, 2.2, 2.2, 5.5, 3, 5]
    func byte(_ x: Float) -> UInt8 { x > 0 ? UInt8(min(1, x) * 255) : 0 }
    DispatchQueue.concurrentPerform(iterations: layers * 16) { job in
        let layer = job / 16, band = job % 16
        for y in (band * size / 16)..<((band + 1) * size / 16) {
            for x in 0..<size {
                let t = campTexel(layer, (Float(x) + 0.5) / Float(size), (Float(y) + 0.5) / Float(size))
                let k = layer * total + y * size + x
                a.pointer[k] = SIMD4(byte(t.color.x), byte(t.color.y), byte(t.color.z), byte(t.rough))
                g.pointer[k] = SIMD4(t.height, t.metal, 0, 0)
            }
        }
    }
    DispatchQueue.concurrentPerform(iterations: layers) { layer in
        for y in 0..<size {
            for x in 0..<size {
                func h(_ i: Int, _ j: Int) -> Float { g.pointer[layer * total + ((j + size) % size) * size + (i + size) % size].x }
                let n = simd_normalize(V3((h(x - 1, y) - h(x + 1, y)) * depth[layer] * 0.5, (h(x, y - 1) - h(x, y + 1)) * depth[layer] * 0.5, 1))
                let field = g.pointer[layer * total + y * size + x]
                b.pointer[layer * total + y * size + x] = SIMD4(byte(n.x * 0.5 + 0.5), byte(n.y * 0.5 + 0.5), byte(field.x), byte(field.y))
            }
        }
    }
    for layer in 0..<layers {
        let region = MTLRegionMake2D(0, 0, size, size)
        color.replace(region: region, mipmapLevel: 0, slice: layer, withBytes: tones + layer * total, bytesPerRow: size * 4, bytesPerImage: total * 4)
        relief.replace(region: region, mipmapLevel: 0, slice: layer, withBytes: bumps + layer * total, bytesPerRow: size * 4, bytesPerImage: total * 4)
    }
    blit.generateMipmaps(for: color)
    blit.generateMipmaps(for: relief)
    blit.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    return (color, relief)
}

private func campBough() -> CGImage? {
    var dice = CampDice(state: 5511)
    guard let context = CGContext(data: nil, width: 512, height: 256, bitsPerComponent: 8, bytesPerRow: 2048, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.setLineCap(.round)
    func sprig(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ long: Float) {
        let along = b - a
        let n = max(4, Int(simd_length(along) / 2.4))
        let d = simd_normalize(along), side = SIMD2(-d.y, d.x)
        for i in 0...n {
            let p = a + along * Float(i) / Float(n)
            for s: Float in [-1, 1] {
                let q = p + (d * dice.span(0.5, 0.95) + side * s * dice.span(0.6, 0.95)) * long * dice.span(0.7, 1.2)
                let v = CGFloat(dice.span(0.5, 1))
                context.setStrokeColor(red: v * 0.9, green: v, blue: v * 0.8, alpha: 1)
                context.setLineWidth(2.5)
                context.move(to: CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)))
                context.addLine(to: CGPoint(x: CGFloat(q.x), y: CGFloat(q.y)))
                context.strokePath()
            }
        }
    }
    for i in 0..<19 {
        let t = Float(i) / 19
        for s: Float in [-1, 1] {
            let start = SIMD2<Float>(10 + t * 450, 128)
            let reach = sin(min(1, t * 2 + 0.25) * .pi / 2) * (1 - t * 0.85) * dice.span(86, 118)
            let end = start + SIMD2(reach * dice.span(0.6, 0.9), s * reach * 0.92)
            sprig(start, end, 13)
            let fork = (start + end) / 2
            sprig(fork, fork + SIMD2(reach * 0.5, s * reach * 0.1), 10)
        }
    }
    sprig(SIMD2(4, 128), SIMD2(488, 128), 16)
    return context.makeImage()
}

private enum CampMud {
    static let step: Float = 0.5

    static func mesh(_ things: [CampThing], _ ground: (Float, Float) -> Float, _ material: SCNMaterial) -> SCNGeometry? {
        let columns = 620, rows = 560, west: Float = -155, north: Float = -175
        var wear = [Float](repeating: 0, count: columns * rows), heap = wear, rut = wear, across = wear
        func each(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ reach: Float, _ body: (Int, SIMD2<Float>) -> Void) {
            let low = simd_min(a, b) - reach, high = simd_max(a, b) + reach
            let i0 = max(0, Int((low.x - west) / step)), i1 = min(columns - 1, Int((high.x - west) / step) + 1)
            let j0 = max(0, Int((low.y - north) / step)), j1 = min(rows - 1, Int((high.y - north) / step) + 1)
            guard i0 <= i1, j0 <= j1 else { return }
            for j in j0...j1 { for i in i0...i1 { body(j * columns + i, SIMD2(west + Float(i) * step, north + Float(j) * step)) } }
        }
        func line(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            let d = b - a
            return simd_distance(p, a + d * min(1, max(0, simd_dot(p - a, d) / max(1e-4, simd_length_squared(d)))))
        }
        func fade(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        let laid = things.filter { $0.placed && $0.kind != .tree }
        for t in laid {
            let at = SIMD2(Float(t.x), Float(t.z)), core = Float(t.radius)
            let more: Float = [.tent: 2.6, .campfire: 3.4, .wagon: 2.4, .cart: 2.2, .timber: 2, .brazier: 1.8, .barrel: 1.3, .pitch: 1.3, .palisade: 1.2, .stakes: 1, .mantlet: 1.2][t.kind] ?? 1.2
            let weight = 0.45 + 0.55 * Float(min(1, t.built))
            each(at, at, core + more) { k, p in
                let v = weight * (1 - fade(core * 0.6, core + more, simd_distance(p, at)))
                wear[k] = 1 - (1 - wear[k]) * (1 - v)
            }
            if [.palisade, .stakes, .tent, .stones, .timber].contains(t.kind) {
                let tall: Float = t.kind == .palisade ? 0.16 : 0.06
                for b in t.blocks {
                    let c = SIMD2(Float(b.x), Float(b.z)), r = Float(b.radius)
                    each(c, c, r + 0.7) { k, p in heap[k] = max(heap[k], tall * weight * (1 - fade(r * 0.5, r + 0.7, simd_distance(p, c)))) }
                }
            }
            if t.kind == .wagon || t.kind == .cart {
                let way = SIMD2(Float(cos(t.yaw)), Float(-sin(t.yaw))), side = SIMD2(-way.y, way.x), a = at - way * 1.5, b = at + way * 9
                each(a, b, 2) { k, p in
                    let near = line(p, a, b), along = simd_dot(p - at, way)
                    let v = (1 - fade(0.9, 1.9, near)) * (1 - fade(5, 9.5, along))
                    guard v > rut[k] else { return }
                    rut[k] = v
                    across[k] = simd_dot(p - at, side)
                    wear[k] = max(wear[k], v * 0.8)
                }
            }
        }
        for (n, t) in laid.enumerated() where ![.palisade, .stakes, .mantlet].contains(t.kind) {
            let a = SIMD2(Float(t.x), Float(t.z))
            let near = laid.indices.filter { m in
                let q = laid[m], d = hypot(q.x - t.x, q.z - t.z)
                return m != n && d < 15 && q.owner == t.owner && ![.palisade, .stakes, .mantlet].contains(q.kind) && !Site.course.legs.contains { crosses(t, q, $0) }
            }.sorted { hypot(laid[$0].x - t.x, laid[$0].z - t.z) < hypot(laid[$1].x - t.x, laid[$1].z - t.z) }
            for m in near.prefix(2) {
                let b = SIMD2(Float(laid[m].x), Float(laid[m].z)), bow = SIMD2(b.y - a.y, a.x - b.x) * (campHash(n * 17 + m) - 0.5) * 0.3, middle = (a + b) / 2 + bow
                for (u, v) in [(a, middle), (middle, b)] {
                    each(u, v, 1.6) { k, p in wear[k] = max(wear[k], 0.72 * (1 - fade(0.35, 1.6, line(p, u, v)))) }
                }
            }
        }
        var index = [Int32](repeating: -1, count: columns * rows)
        var points: [V3] = [], normals: [V3] = [], infos: [SIMD4<Float>] = [], order: [UInt32] = []
        func vertex(_ i: Int, _ j: Int) -> UInt32 {
            let k = j * columns + i
            if index[k] >= 0 { return UInt32(index[k]) }
            let x = west + Float(i) * step, z = north + Float(j) * step
            let slope = SIMD2(ground(x + step, z) - ground(x - step, z), ground(x, z + step) - ground(x, z - step)) / (2 * step)
            var keep = 1 - fade(0.4, 0.8, simd_length(slope))
            let close = Site.zones.min { hypot($0.at.x - Double(x), $0.at.z - Double(z)) - $0.radius < hypot($1.at.x - Double(x), $1.at.z - Double(z)) - $1.radius }
            if close?.inside == true { keep *= 0.5 }
            index[k] = Int32(points.count)
            points.append(V3(x, ground(x, z) + 0.025 + heap[k] * keep, z))
            let bank = SIMD2(heap[min(k + 1, heap.count - 1)] - heap[max(k - 1, 0)], heap[min(k + columns, heap.count - 1)] - heap[max(k - columns, 0)]) / (2 * step) * keep
            normals.append(simd_normalize(V3(-slope.x - bank.x, 1, -slope.y - bank.y)))
            infos.append(SIMD4(wear[k] * keep, across[k], rut[k], 1))
            return UInt32(index[k])
        }
        for j in 0..<(rows - 1) {
            for i in 0..<(columns - 1) {
                let k = j * columns + i
                guard max(wear[k], wear[k + 1], wear[k + columns], wear[k + columns + 1]) > 0.03 else { continue }
                let a = vertex(i, j), b = vertex(i + 1, j), c = vertex(i, j + 1), d = vertex(i + 1, j + 1)
                order += [a, c, b, b, c, d]
            }
        }
        guard !order.isEmpty else { return nil }
        let colors = infos.withUnsafeBytes { Data($0) }
        let geometry = SCNGeometry(sources: [
            SCNGeometrySource(vertices: points.map { SCNVector3($0) }), SCNGeometrySource(normals: normals.map { SCNVector3($0) }),
            SCNGeometrySource(data: colors, semantic: .color, vectorCount: infos.count, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16),
            SCNGeometrySource(data: colors, semantic: .texcoord, vectorCount: infos.count, usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        ], elements: [SCNGeometryElement(indices: order, primitiveType: .triangles)])
        geometry.name = "Camp mud"
        geometry.materials = [material]
        return geometry
    }

    static func crosses(_ a: CampThing, _ b: CampThing, _ w: Site.Leg) -> Bool {
        func side(_ px: Double, _ pz: Double, _ qx: Double, _ qz: Double, _ x: Double, _ z: Double) -> Bool { (qx - px) * (z - pz) - (qz - pz) * (x - px) > 0 }
        return side(w.from.x, w.from.z, w.to.x, w.to.z, a.x, a.z) != side(w.from.x, w.from.z, w.to.x, w.to.z, b.x, b.z)
            && side(a.x, a.z, b.x, b.z, w.from.x, w.from.z) != side(a.x, a.z, b.x, b.z, w.to.x, w.to.z)
    }
}

private let mudGeometry = """
#pragma varyings
float4 mudInfo;
float3 mudPlace;
#pragma body
out.mudInfo = _geometry.color;
float3 mudAt = (scn_node.modelTransform * _geometry.position).xyz;
out.mudPlace = mudAt;
float3 mudBack = scn_frame.inverseViewTransform[3].xyz - mudAt;
float mudFar = length(mudBack);
_geometry.position.xyz += mudBack / max(mudFar, 0.01) * min(0.35, mudFar * 0.004);
_geometry.color = float4(1.0);
"""

private let mudSurface = """
#pragma arguments
float campWet;
texture2d<float> campLight;
//SCAN ARGUMENTS
#pragma varyings
float4 mudInfo;
float3 mudPlace;
#pragma transparent
#pragma declaration
//SCAN LIBRARY
CAMPFIRELIGHT
static float mudPrint(float2 p, float size, float seed) {
    float2 q = p / size;
    float2 c = floor(q);
    float2 h = scanHash(c + seed);
    float2 g = scanHash(c * 1.7 + seed + 31.0);
    float2 d = (q - c - 0.5 - (h - 0.5) * 0.34) * size;
    float a = g.x * 6.283;
    d = float2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a));
    float sole = length(d / float2(0.058 - 0.012 * smoothstep(0.0, -0.08, d.y), 0.142));
    float dent = 1.0 - smoothstep(0.72, 1.0, sole);
    float lip = smoothstep(0.85, 1.05, sole) * (1.0 - smoothstep(1.05, 1.5, sole));
    return (lip * 0.35 - dent) * step(g.y, 0.8) * (0.5 + 0.5 * h.y);
}
static float mudPress(float2 p, float across, float rut) {
    float v = (mudPrint(p, 0.43, 3.0) + mudPrint(p + 7.3, 0.51, 19.0)) * 0.022;
    float w = abs(abs(across + (scanNoise(p * 0.9) - 0.5) * 0.16) - 0.62);
    v += (smoothstep(0.10, 0.17, w) * (1.0 - smoothstep(0.17, 0.3, w)) * 0.022 - (1.0 - smoothstep(0.05, 0.12, w)) * 0.05) * rut;
    return v + (scanNoise(p * 2.3) - 0.5) * 0.05 + (scanNoise(p * 6.1 + 4.0) - 0.5) * 0.018;
}
#pragma body
float2 mp = in.mudPlace.xz;
float2 mdx = dfdx(mp);
float2 mdy = dfdy(mp);
float mudSpan = max(length(mdx), length(mdy));
ScanTexel soil = scanVaried(MUDMAPS, mp / 1.9, mdx / 1.9, mdy / 1.9, 2.3, float2(5.3, 7.1));
float across = in.mudInfo.y;
float rut = in.mudInfo.z;
float near = 1.0 - smoothstep(0.02, 0.07, mudSpan);
float press = 0.0;
float2 tip = float2(0.0);
if (near > 0.0) {
    float e = max(0.012, mudSpan);
    press = mudPress(mp, across, rut);
    tip = float2(mudPress(mp + float2(e, 0.0), across, rut) - press, mudPress(mp + float2(0.0, e), across, rut) - press) / e * near;
}
float ragged = scanNoise(mp * 0.7) * 0.45 + scanNoise(mp * 2.9) * 0.35 + (1.0 - soil.height) * 0.2;
float cover = smoothstep(0.30, 0.62, in.mudInfo.x + (ragged - 0.5) * 0.75);
float level = press * 9.0 + (soil.height - 0.5) * 0.35 + (scanNoise(mp * 0.55 + 21.0) - 0.5) * 1.1;
float pool = smoothstep(0.02, -0.12, level + 0.62 - campWet * 0.62) * smoothstep(0.35, 0.8, in.mudInfo.x);
float damp = saturate(0.35 + 0.65 * campWet);
float3 earth = soil.color * mix(0.95, 0.52, damp) * (0.75 + 0.4 * scanNoise(mp * 0.33 + 9.0)) * (1.0 + clamp(press * 7.0, -0.4, 0.2));
earth = mix(earth, earth * 0.32, pool);
float3 wn = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
float2 lean = soil.normal.xy * float2(1.0, -1.0) * 0.9 - tip;
wn = normalize(mix(normalize(wn + float3(lean.x, 0.0, lean.y)), wn, pool * 0.96));
_surface.normal = normalize((scn_frame.viewTransform * float4(wn, 0.0)).xyz);
_surface.roughness = mix(clamp(soil.rough * mix(1.0, 0.62, damp), 0.2, 1.0), 0.07, pool);
_surface.metalness = 0.0;
_surface.ambientOcclusion = mix(soil.occlusion, 1.0, pool) * saturate(1.0 + press * 6.0);
_surface.emission = float4(earth * cover * campFirelight(campLight, float3(mp.x, in.mudPlace.y, mp.y), wn, scn_frame.time), 1.0);
_surface.diffuse = float4(earth, cover);
""".replacingOccurrences(of: "MUDMAPS", with: Scans.maps(.mud)).replacingOccurrences(of: "CAMPFIRELIGHT", with: CampGlow.shader)

private struct CampBurst {
    var place: V3
    var time: Float
    var power: Float
    var kind: CampKind
    var seed: Int
}

struct CampView {
    var eye = SIMD3<Float>(0, 90, 80)
    var forward = SIMD3<Float>(0, -0.7071, -0.7071)
    var right = SIMD3<Float>(1, 0, 0)
    var tall: Float = 0.445
    var wide: Float = 0.7
    var focal: Float = 1900
    var near: Float = 0.2

    init() {}

    init(node: SCNNode, size: CGSize) {
        let m = node.simdWorldTransform, h = max(1, Float(size.height)), w = max(1, Float(size.width))
        func axis(_ c: SIMD4<Float>) -> SIMD3<Float> { simd_normalize(SIMD3(c.x, c.y, c.z)) }
        eye = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        right = axis(m.columns.0)
        forward = -axis(m.columns.2)
        let half = tan(Float(node.camera?.fieldOfView ?? 48) * .pi / 360)
        let across = node.camera?.projectionDirection == .horizontal
        tall = across ? half * h / w : half
        wide = across ? half : half * w / h
        focal = h / (2 * tall)
        near = max(0.05, Float(node.camera?.zNear ?? 0.2))
    }

    func sees(_ at: SIMD3<Float>, _ radius: Float) -> Bool {
        let d = at - eye, deep = simd_dot(d, forward)
        if deep < -radius { return false }
        let x = abs(simd_dot(d, right)), y = abs(simd_dot(d, simd_cross(right, forward)))
        return x - deep * wide < radius * (1 + wide * wide).squareRoot() && y - deep * tall < radius * (1 + tall * tall).squareRoot()
    }
}

final class Encampment {
    let state: CampState
    var view = CampView()
    private(set) var dropped = 0
    private var mudNode = SCNNode()
    private let mudMaterial = SCNMaterial()
    private var mudKey = 0
    private var mudBusy = false
    private(set) var mudTriangles = 0
    var wetness: Double = 0.7 { didSet { if abs(wetness - oldWet) > 0.01 { oldWet = wetness; mudMaterial.setValue(NSNumber(value: Float(wetness)), forKey: "campWet") } } }
    private var oldWet = -1.0
    private let container = SCNNode()
    private let device = MTLCreateSystemDefaultDevice()
    private let forge = CampForge()
    private let wreck = CampWreck()
    private var batches: [CampBatch?] = []
    private var stale: Set<Int> = []
    private var dice = CampDice(state: 99)
    private var debt: Float = 0
    private var clock = 0.0
    private var bursts: [CampBurst] = []
    private var levels: [Float] = []
    private var spriteBuffers: [MTLBuffer] = []
    private var spriteFrame = 0
    private var spriteNodes: [SCNNode] = []
    private let spriteMaterial = SCNMaterial()
    private var written = 0
    private static let wide = CampGlow.wide
    private static let deep = CampGlow.deep
    private static let cell = CampGlow.cell
    private static let corner = CampGlow.corner
    private static let swap: Float = 34
    private static let budget = 20_000
    private var seenFrom = SIMD4<Float>(repeating: .infinity)
    private var halves = [SIMD4<Float16>](repeating: .zero, count: wide * deep)
    private var glowing: [SIMD4<Int>] = []
    private var light: MTLTexture?
    private var cells = [SIMD4<Float>](repeating: .zero, count: wide * deep)
    private var lit = -1.0
    private static let spriteLimit = 640
    private static let decalLimit = 72
    private static let decalSide = 6
    private var decalBuffers: [MTLBuffer] = []
    private var decalNodes: [SCNNode] = []
    private var beds: [Int: (reach: Float, points: [V3])] = [:]
    private let ground: (Float, Float) -> Float
    private let solid = SCNMaterial()
    private var keys: [Int] = []
    private var steps: [Int] = []
    private var sight: [Float] = []
    private var chosen = -1.0

    var rain: Double {
        get { state.rain }
        set { state.rain = newValue }
    }
    var obstacles: [(x: Double, z: Double, radius: Double)] { state.obstacles }
    var activePieces: Int { wreck.active.reduce(0) { $0 + wreck.bodies[$1].members.count } + forge.cloths.filter { $0.active }.count }
    var vertexCount: Int { raw.reduce(0) { $0 + $1.count } }
    func vertexCount(of kind: CampKind) -> Int { state.things.indices.filter { state.things[$0].kind == kind }.reduce(0) { sum, n in sum + forge.things[n].reduce(0) { $0 + forge.pieces[$1].count } } }
    private(set) var triangleCount = 0
    var drawnTriangles: Int { batches.reduce(0) { $0 + ($1?.triangles ?? 0) } }
    var debris: [(position: SIMD3<Float>, reach: Float, asleep: Bool)] { wreck.bodies.map { ($0.position, $0.reach, $0.asleep) } }

    convenience init(root: SCNNode, ground: @escaping (Float, Float) -> Float = groundHeight) {
        self.init(ground: ground)
        attach(to: root)
    }

    func attach(to root: SCNNode) { root.addChildNode(container) }

    init(ground: @escaping (Float, Float) -> Float, stocked: Bool = true) {
        state = CampState(stocked: stocked)
        self.ground = ground
        wreck.ground = ground
        container.name = "Encampment"
        dropped = state.survey { Double(ground(Float($0), Float($1))) }
        state.moves = []
        for (i, thing) in state.things.enumerated() { forge.begin(i, thing.kind) }
        levels = [Float](repeating: 0, count: state.things.count)
        previous = forge.particles
        origin = forge.particles
        restGlow = forge.pieces.map { SIMD2($0.char, $0.glow) }
        keys = [Int](repeating: -1, count: state.things.count)
        steps = keys
        sight = [Float](repeating: 0, count: keys.count)
        for n in state.things.indices { seat(n) }
        raw = forge.solids.map { $0.vertices.map { CampRaw($0) } }
        triangleCount = forge.solids.reduce(0) { $0 + $1.indices.count / 3 }
        var packed = raw.map { $0.map { CampPacked($0.point, $0.way, SIMD4($0.code, 0, 0, 0), $0.uv) } }
        for k in packed.indices {
            packed[k].withUnsafeMutableBufferPointer { q in
                guard let target = q.baseAddress else { return }
                for p in forge.pieces where p.batch == k && state.things[p.owner].placed { place(p, target) }
            }
        }
        guard let device else { return }
        let leaves = SCNMaterial()
        solid.lightingModel = .physicallyBased
        solid.diffuse.contents = NSColor.white
        var surface = campSurface.replacingOccurrences(of: "CAMPFIRELIGHT", with: CampGlow.shader)
        let scans: [Scan] = [.oak, .bark, .cloth, .steel, .cliff]
        if let books = campBooks(device, scans) {
            for (name, book) in zip(["scanColors", "scanBumps", "scanPacks"], books) { solid.setValue(SCNMaterialProperty(contents: book), forKey: name) }
            surface = surface.replacingOccurrences(of: "//SCAN ARGUMENTS", with: "texture2d_array<float> scanColors;\ntexture2d_array<float> scanBumps;\ntexture2d_array<float> scanPacks;")
                .replacingOccurrences(of: "//SCAN LIBRARY", with: Scans.shader + campRead)
                .replacingOccurrences(of: "//SCAN PLANK", with: campPlank)
                .replacingOccurrences(of: "//SCAN SKINS", with: campSkins)
        }
        solid.shaderModifiers = [.geometry: campGeometry, .surface: surface]
        solid.setValue(NSValue(scnVector4: SCNVector4(0, 90, 80, 60)), forKey: "campLens")
        if let (color, relief) = campTextures(device) {
            solid.setValue(SCNMaterialProperty(contents: color), forKey: "campColor")
            solid.setValue(SCNMaterialProperty(contents: relief), forKey: "campRelief")
        }
        if let texture = CampGlow.map {
            light = texture
            CampGlow.clear(texture)
            mudMaterial.setValue(SCNMaterialProperty(contents: texture), forKey: "campLight")
            solid.setValue(SCNMaterialProperty(contents: texture), forKey: "campLight")
        }
        leaves.lightingModel = .blinn
        leaves.isDoubleSided = true
        leaves.diffuse.contents = campBough()
        leaves.diffuse.mipFilter = .linear
        leaves.diffuse.wrapS = .clamp
        leaves.diffuse.wrapT = .clamp
        leaves.diffuse.maxAnisotropy = 4
        leaves.blendMode = .replace
        leaves.shaderModifiers = [.geometry: leafGeometry, .surface: leafSurface]
        let bounds = (SCNVector3(-160, -10, -180), SCNVector3(160, 80, 105))
        for i in 0..<2 {
            let batch = CampBatch(device, packed[i], forge.solids[i].indices, i == CampForge.leaves ? leaves : solid, bounds: bounds)
            if let batch { container.addChildNode(batch.node) }
            batches.append(batch)
        }
        stale = []
        for i in forge.pieces.indices { forge.pieces[i].dirty = 0; forge.pieces[i].hurry = false }
        forge.solids = []
        makeSprites(device)
        makeMud()
        choose(force: true)
        write()
        drawSprites()
    }

    private func seat(_ n: Int) {
        let t = state.things[n]
        levels[n] = 0
        var worn = Set<Int>()
        for i in forge.things[n] {
            if forge.pieces[i].touched || forge.pieces[i].char != restGlow[i].x || forge.pieces[i].glow != restGlow[i].y { worn.insert(i) }
            forge.pieces[i].body = -1
            forge.pieces[i].touched = false
            forge.pieces[i].char = restGlow[i].x
            forge.pieces[i].glow = restGlow[i].y
        }
        guard t.placed else { return }
        let x = Float(t.x), z = Float(t.z)
        let yaw = simd_quatf(angle: Float(t.yaw), axis: V3(0, 1, 0))
        let plane = CampWreck.slope(ground, x, z, max(0.8, Float(t.radius) * 0.8))
        let base = V3(x, plane.x * x + plane.y * z + plane.z, z)
        let tilt = simd_quatf(from: V3(0, 1, 0), to: simd_normalize(V3(-plane.x, 1, -plane.y)))
        let sheared = [CampKind.tent, .standard, .palisade, .stakes, .tree, .stones].contains(t.kind)
        func settle(_ local: V3) -> V3 {
            let q = yaw.act(local)
            return sheared ? base + q + V3(0, plane.x * q.x + plane.y * q.z, 0) : base + tilt.act(q)
        }
        for i in forge.things[n] {
            let p = forge.pieces[i]
            let turn = simd_normalize(yaw * p.localTurn)
            let axis = turn.act(p.spine)
            let still = sheared && (simd_length_squared(axis) < 1e-6 || abs(axis.y) > simd_length(axis) * 0.5)
            forge.pieces[i].restPosition = settle(p.localPosition)
            forge.pieces[i].restTurn = still ? turn : simd_normalize(tilt * turn)
            let rest = forge.pieces[i]
            if worn.contains(i) || p.position != rest.restPosition || p.turn != rest.restTurn || p.plane != plane { mark(i) }
            forge.pieces[i].position = rest.restPosition
            forge.pieces[i].turn = rest.restTurn
            forge.pieces[i].plane = plane
        }
        for i in forge.thingBonds[n] {
            forge.bonds[i].point = settle(forge.bonds[i].local)
            forge.bonds[i].broken = false
        }
        for c in forge.thingCloths[n] {
            forge.cloths[c].active = false
            forge.cloths[c].age = 0
            forge.cloths[c].calm = 0
            for k in forge.cloths[c].particles {
                forge.particles[k] = settle(origin[k])
                previous[k] = forge.particles[k]
            }
            for k in forge.cloths[c].pins {
                let pin = forge.pins[k], at = forge.particles[pin.particle]
                forge.pins[k].broken = false
                if pin.piece < 0 { forge.pins[k].local = at } else {
                    let p = forge.pieces[pin.piece]
                    forge.pins[k].local = p.restTurn.inverse.act(at - p.restPosition)
                }
            }
        }
        beds[n] = nil
        beds[n + 10000] = nil
    }

    private func shown(_ n: Int) -> Int {
        let t = state.things[n], count = forge.things[n].count
        return t.built >= 1 ? count : Int(t.built * Double(count))
    }

    private func choose(force: Bool = false) {
        guard !batches.isEmpty else { return }
        let reach = view.focal
        let lens = SIMD4(view.eye, reach / Self.swap)
        if !(simd_distance(lens, seenFrom) <= 0.02) {
            seenFrom = lens
            solid.setValue(NSValue(scnVector4: SCNVector4(lens)), forKey: "campLens")
        }
        let wall = CACurrentMediaTime()
        guard force || wall - chosen > 0.08 else { return }
        var changed = force
        for (n, t) in state.things.enumerated() {
            var key = -1
            if t.placed {
                let first = forge.pieces[forge.things[n].lowerBound]
                let at = V3(Float(t.x), first.plane.x * Float(t.x) + first.plane.y * Float(t.z) + first.plane.z + 1, Float(t.z))
                sight[n] = 0
                if view.sees(at, Float(t.radius) + (t.kind == .tree ? 12 : 8)) {
                    let far = max(view.near, simd_distance(view.eye, at))
                    sight[n] = reach / far
                    let level = log(sight[n]) / log(1.22)
                    if steps[n] < -900 || abs(level - Float(steps[n]) - 0.5) > 0.75 { steps[n] = Int(floor(level)) }
                    key = (steps[n] + 60) * 4096 + shown(n)
                }
            }
            if key != keys[n] { changed = true; keys[n] = key }
        }
        guard changed else { return }
        chosen = wall
        var lists = [[Range<Int>]](repeating: [], count: 2)
        func add(_ slot: Int, _ range: Range<Int>) {
            if let last = lists[slot].last, last.upperBound == range.lowerBound { lists[slot][lists[slot].count - 1] = last.lowerBound..<range.upperBound } else { lists[slot].append(range) }
        }
        for n in keys.indices where keys[n] >= 0 {
            let count = keys[n] % 4096, extent = Float(state.things[n].radius) + 2
            let middle = pow(1.22, Float(steps[n]) + 0.5), away = reach / middle
            let near = reach / max(view.near, away / 1.17 - extent) > Self.swap * 0.88, far = reach / (away * 1.17 + extent) < Self.swap * 1.12
            for i in forge.things[n] {
                let p = forge.pieces[i]
                if p.rank >= count { continue }
                if p.sheet >= 0 { add(p.batch, middle > 26 ? p.full : p.lite); continue }
                if p.batch == CampForge.leaves { add(p.batch, middle > 15 ? p.full : p.lite); continue }
                if p.grade * middle < 1 { continue }
                if p.full == p.lite { add(p.batch, p.full); continue }
                if near { add(p.batch, p.full) }
                if far { add(p.batch, p.lite) }
            }
        }
        for k in batches.indices { batches[k]?.choose(lists[k]) }
    }

    func load(_ saved: CampState) {
        guard saved.things.map(\.kind) == state.things.map(\.kind) else { return }
        reset()
        state.copy(saved)
        for n in state.things.indices { seat(n) }
        clock = state.time
        scorch()
        for t in state.things {
            guard t.placed, !t.intact, let last = t.last else { continue }
            shatter(last)
            for _ in 0..<540 where !(wreck.active.isEmpty && !forge.cloths.contains { $0.active }) {
                wreck.advance()
                for i in forge.cloths.indices where forge.cloths[i].active { flutter(i, CampWreck.step) }
                carry()
            }
        }
        bursts = []
        choose(force: true)
        write()
        drawSprites()
    }

    private var previous: [V3] = []
    private var origin: [V3] = []
    private var restGlow: [SIMD2<Float>] = []
    private var raw: [[CampRaw]] = []

    private func place(_ p: CampPiece, _ target: UnsafeMutablePointer<CampPacked>) {
        if p.sheet >= 0 { drape(p, target); return }
        let axes = simd_float3x3(p.turn)
        let mark = SIMD2(p.char, p.glow)
        let leaf = p.batch == CampForge.leaves
        raw[p.batch].withUnsafeBufferPointer { source in
            for k in p.first..<(p.first + p.count) {
                let v = source[k]
                var at = axes * v.point + p.position
                let floor = p.plane.x * at.x + p.plane.y * at.z + p.plane.z
                if leaf { at.y = max(at.y, floor + 0.04 + 0.05 * v.v) }
                target[k] = CampPacked(at, axes * v.way, leaf ? SIMD4(max(0.02, at.y - floor), v.shade, mark.x, 1) : SIMD4(v.code, at.y - floor, mark.x, mark.y), v.uv)
            }
        }
    }

    private func drape(_ p: CampPiece, _ target: UnsafeMutablePointer<CampPacked>) {
        let s = forge.sheets[p.sheet]
        let total = s.columns * s.rows
        let code = campCode(s.layer, s.shade, 2)
        let sway = p.touched ? max(p.glow, 0) : (s.sway > 0 ? -s.sway : max(p.glow, 0))
        forge.particles.withUnsafeBufferPointer { q in
            for r in 0..<s.rows {
                for c in 0..<s.columns {
                    let k = s.first + r * s.columns + c
                    let across = q[c + 1 < s.columns ? k + 1 : k] - q[c > 0 ? k - 1 : k]
                    let down = q[r + 1 < s.rows ? k + s.columns : k] - q[r > 0 ? k - s.columns : k]
                    var n = simd_cross(down, across)
                    n = simd_length_squared(n) > 1e-10 ? simd_normalize(n) : V3(0, 1, 0)
                    let uv = SIMD2(Float(c) / Float(s.columns - 1), Float(r) / Float(s.rows - 1)) * s.scale + s.offset
                    let info = SIMD4(code, q[k].y - p.plane.x * q[k].x - p.plane.y * q[k].z - p.plane.z, p.char, sway)
                    let at = r * s.columns + c
                    target[p.first + at] = CampPacked(q[k] - n * 0.007, -n, info, uv)
                    target[p.first + total + at] = CampPacked(q[k] + n * 0.007, n, info, uv)
                }
            }
        }
    }

    func reset() {
        state.reset()
        state.survey(state.ground)
        state.moves = []
        wreck.clear()
        bursts = []
        debt = 0
        clock = 0
        dice = CampDice(state: 99)
        beds = [:]
        for n in state.things.indices { seat(n) }
        choose(force: true)
        write()
        drawSprites()
    }

    func cover(x: Double, z: Double) -> Double { state.cover(x, z) }

    func cover(x: Double, z: Double, from source: (x: Double, z: Double)) -> Double { state.cover(x, z, from: source.x, source.z) }

    func hazard(x: Double, z: Double) -> Double { state.hazard(x, z) }

    func hit(x: Double, z: Double, radius: Double, power: Double, fire: Bool, time: Double) {
        state.strike(x: x, z: z, radius: radius, power: power, fire: fire, time: time)
        absorb()
        let place = V3(Float(x), x.isFinite && z.isFinite ? ground(Float(x), Float(z)) : 0, Float(z))
        guard place.x.isFinite, place.z.isFinite, radius > 0, power > 0, radius.isFinite, power.isFinite else { return }
        for i in wreck.bodies.indices {
            let b = wreck.bodies[i]
            let d = b.position - place
            let gap = simd_length(SIMD2(d.x, d.z))
            guard b.age > 0.2 || b.asleep, gap < Float(radius) + 0.5 else { continue }
            wreck.wake(i)
            let push = Float(min(power, 3)) * 5 * (1 - gap / (Float(radius) + 0.5)) / (1 + b.mass / 160)
            wreck.bodies[i].velocity += (simd_normalize(V3(d.x, 0.01, d.z)) + V3(0, 0.9, 0)) * push
            wreck.bodies[i].spin += dice.ball() * push * 0.8
        }
    }

    func update(time: Double) {
        guard time.isFinite else { return }
        let step = max(0, time - clock)
        clock = max(clock, time)
        state.advance(to: time)
        absorb()
        scorch()
        freshen()
        debt = min(debt + Float(min(step, 2)), 0.5)
        while debt >= CampWreck.step {
            debt -= CampWreck.step
            wreck.advance()
            for i in forge.cloths.indices where forge.cloths[i].active { flutter(i, CampWreck.step) }
        }
        carry()
        choose()
        write()
        drawSprites()
    }

    private var mudWanted: Int {
        var key = 17
        for (i, t) in state.things.enumerated() where t.placed { key = key &* 31 &+ i &* 4 &+ Int(min(1, t.built) * 2) &+ Int(t.x * 8) &* 7 &+ Int(t.z * 8) &* 13 }
        return key
    }

    static let muddy = CommandLine.arguments.contains("--mud")

    private func makeMud() {
        guard Self.muddy else { return }
        mudMaterial.lightingModel = .physicallyBased
        mudMaterial.blendMode = .alpha
        mudMaterial.writesToDepthBuffer = false
        mudMaterial.metalness.contents = 0
        mudMaterial.roughness.contents = 0.8
        mudMaterial.setValue(NSNumber(value: Float(wetness)), forKey: "campWet")
        guard Scans.shared.bind(mudMaterial, [.mud]) else { return }
        mudMaterial.shaderModifiers = [.geometry: mudGeometry, .surface: mudSurface.replacingOccurrences(of: "//SCAN ARGUMENTS", with: Scans.arguments([.mud])).replacingOccurrences(of: "//SCAN LIBRARY", with: Scans.shader)]
        mudNode.name = "Camp mud"
        mudNode.castsShadow = false
        mudNode.renderingOrder = 18
        container.addChildNode(mudNode)
        mudKey = mudWanted
        mudNode.geometry = CampMud.mesh(state.things, ground, mudMaterial)
        mudTriangles = mudNode.geometry?.elements.first?.primitiveCount ?? 0
    }

    private func freshen() {
        guard mudNode.parent != nil, !mudBusy else { return }
        let key = mudWanted
        guard key != mudKey else { return }
        mudBusy = true
        mudKey = key
        nonisolated(unsafe) let things = state.things, ground = self.ground, material = mudMaterial
        DispatchQueue.global(qos: .utility).async { [weak self] in
            nonisolated(unsafe) let mesh = Offstage.build { CampMud.mesh(things, ground, material) }
            nonisolated(unsafe) let camp = self
            DispatchQueue.main.async {
                camp?.mudNode.geometry = mesh
                camp?.mudBusy = false
            }
        }
    }

    private func mark(_ i: Int, hurry: Bool = true) {
        forge.pieces[i].dirty = 7
        if hurry { forge.pieces[i].hurry = true }
        stale.insert(i)
    }

    private func absorb() {
        let moves = state.moves
        state.moves = []
        for n in moves { seat(n) }
        let blows = state.blows
        guard !blows.isEmpty else { return }
        state.blows = []
        for b in blows { shatter(b) }
    }

    private func scorch() {
        for (n, t) in state.things.enumerated() where t.placed && t.kind.fuel > 0 {
            let spent = Float(t.scorch), flame = Float(t.flame)
            let level = min(1.2, spent * 1.7)
            if abs(level - levels[n]) < 0.012 && !(flame > 0) && !(levels[n] > 0 && level == 0) { continue }
            if level == levels[n] { continue }
            levels[n] = level
            for i in forge.things[n] {
                let burn = forge.pieces[i].burn
                let char = min(1, level * burn)
                let glow = t.burning ? min(1, flame * (0.35 + 0.65 * burn)) * min(1, char * 3) : 0
                if abs(char - forge.pieces[i].char) > 0.035 || abs(glow - forge.pieces[i].glow) > 0.12 || (glow == 0 && forge.pieces[i].glow != 0) {
                    forge.pieces[i].char = char
                    forge.pieces[i].glow = glow
                    mark(i, hurry: false)
                }
            }
        }
    }

    private func fences(_ thing: CampThing) -> [CampFence] {
        let at = Site.Spot(thing.x, thing.z)
        var out: [CampFence] = []
        for g in Site.course.legs where g.gap(at) < 18 {
            let top = g.walk.map { Float($0) } ?? ground(Float(g.from.x + g.to.x) / 2, Float(g.from.z + g.to.z) / 2) + Float(g.height)
            out.append(CampFence(a: SIMD2(Float(g.from.x), Float(g.from.z)), b: SIMD2(Float(g.to.x), Float(g.to.z)), half: Float(g.thickness) / 2, top: top))
        }
        for h in Site.buildings where hypot(h.at.x - thing.x, h.at.z - thing.z) < 18 + h.width / 2 {
            let along = SIMD2(Float(cos(h.heading)), Float(-sin(h.heading))) * Float(max(0, h.width - h.depth) / 2), middle = SIMD2(Float(h.at.x), Float(h.at.z))
            out.append(CampFence(a: middle - along, b: middle + along, half: Float(h.depth) / 2, top: ground(middle.x, middle.y) + Float(h.height)))
        }
        return out
    }

    private func heading(_ thing: CampThing, _ away: V3, _ reach: Float, _ near: [CampFence]) -> V3 {
        let start = SIMD2(Float(thing.x), Float(thing.z)), base = ground(start.x, start.y)
        var best = away, score = -Float.infinity
        for k in 0..<16 {
            let a = Float(k) / 16 * 2 * .pi
            let d = V3(cos(a), 0, sin(a))
            let end = start + SIMD2(d.x, d.z) * reach
            var value = simd_dot(d, away) - (ground(end.x, end.y) - base) / reach
            for f: Float in [0.4, 0.7, 1] {
                let p = start + SIMD2(d.x, d.z) * reach * f
                for g in near where g.push(p, 0.5) != .zero { value -= 2 }
                value -= Float(min(2, state.obstacles(near: Double(p.x), Double(p.y), within: 0.4).filter { hypot($0.x - thing.x, $0.z - thing.z) > thing.radius + 0.1 }.count)) * 0.6
            }
            if value > score { score = value; best = d }
        }
        return best
    }

    private func shatter(_ blow: CampBlow) {
        let thing = state.things[blow.thing]
        let pieces = forge.things[blow.thing]
        let power = Float(min(blow.power, 3))
        let near = fences(thing), limit = shown(blow.thing)
        wreck.fences[blow.thing] = near
        let from = V3(Float(blow.x), ground(Float(blow.x), Float(blow.z)) + 0.7, Float(blow.z))
        var away = V3(Float(thing.x) - from.x, 0, Float(thing.z) - from.z)
        if simd_length(away) < 0.15 { away = V3(dice.span(-1, 1), 0, dice.span(0.2, 1)) }
        away = simd_normalize(away)
        let upright = [.tree, .palisade, .standard].contains(thing.kind)
        if upright { away = heading(thing, away, thing.kind == .tree ? 7.5 : 2.4, near) }
        for i in forge.thingBonds[blow.thing] where !forge.bonds[i].broken {
            let bond = forge.bonds[i]
            let d = simd_distance(bond.point, from)
            let stress = power * 1.5 / (0.4 + d * 0.75) * dice.span(0.55, 1.5) * (blow.broken ? 1.35 : 0.5)
            if stress > bond.strength || (blow.broken && bond.root) { forge.bonds[i].broken = true }
        }
        var parent: [Int: Int] = [:]
        for i in pieces { parent[i] = i }
        func top(_ i: Int) -> Int {
            var k = i
            while parent[k]! != k { k = parent[k]! }
            parent[i] = k
            return k
        }
        for i in forge.thingBonds[blow.thing] where !forge.bonds[i].broken { parent[top(forge.bonds[i].a)] = top(forge.bonds[i].b) }
        var groups: [Int: [Int]] = [:]
        for i in pieces where forge.pieces[i].body < 0 && forge.pieces[i].sheet < 0 && forge.pieces[i].rank < limit { groups[top(i), default: []].append(i) }
        let largest = groups.values.map { $0.count }.max() ?? 0
        let loose = pieces.filter { forge.pieces[$0].loose && forge.pieces[$0].body < 0 }
        var shed = Set<Int>()
        if !blow.broken {
            let count = Int(Float(loose.count) * min(0.35, power * 0.3))
            shed = Set(loose.sorted { forge.pieces[$0].position.y > forge.pieces[$1].position.y }.prefix(count))
        }
        for key in groups.keys.sorted() {
            let group = groups[key]!
            if group.contains(where: { forge.pieces[$0].fixed }) { continue }
            if !blow.broken {
                if group.contains(where: { forge.pieces[$0].loose }) {
                    if !group.contains(where: { shed.contains($0) }) { continue }
                } else if group.count == largest { continue }
            }
            let id = wreck.add(group, &forge.pieces, forge.points, owner: blow.thing)
            for i in group { forge.pieces[i].touched = true }
            var b = wreck.bodies[id]
            let offset = b.position - from
            var out = V3(offset.x, 0, offset.z)
            out = simd_length(out) > 0.1 ? simd_normalize(out) : away
            let close = 1 / (1 + simd_length(offset) * 0.45)
            let pace = min(power, 1.5) * 6.2 * close / (1 + b.mass / 150) * dice.span(0.6, 1.2)
            b.velocity = simd_normalize(out + away * 0.5) * pace + V3(0, pace * dice.span(0.35, 0.8), 0)
            b.spin = simd_cross(V3(0, 1, 0), out) * pace * 0.5 + dice.ball() * pace * 0.7
            if upright {
                let snaps = forge.thingBonds[blow.thing].filter { k in
                    let bond = forge.bonds[k]
                    return bond.root && bond.broken && (group.contains(bond.a) || group.contains(bond.b))
                }
                if !snaps.isEmpty {
                    let pivot = snaps.reduce(V3.zero) { $0 + forge.bonds[$1].point } / Float(snaps.count)
                    b.hinge = pivot
                    b.grip = pivot - b.position
                    b.velocity = .zero
                    b.spin = simd_cross(V3(0, 1, 0), away) * (0.3 + power * (thing.kind == .tree ? 0.25 : 0.9)) + V3(0, dice.span(-0.1, 0.1), 0)
                }
            }
            wreck.bodies[id] = b
        }
        for c in forge.thingCloths[blow.thing] {
            guard blow.broken || forge.cloths[c].active else { continue }
            forge.cloths[c].active = true
            forge.cloths[c].calm = 0
            forge.cloths[c].age = 0
            for k in forge.cloths[c].pins where forge.pins[k].strength * dice.span(0.5, 1.6) < 0.25 + power { forge.pins[k].broken = true }
            for s in forge.cloths[c].sheets { forge.pieces[forge.sheets[s].piece].touched = true }
            for k in forge.cloths[c].particles {
                let d = forge.particles[k] - from
                let push = (simd_normalize(d + V3(0, 0.3, 0)) + away * 0.4) * power * 3.4 / (1 + simd_length(d) * 0.6)
                previous[k] = forge.particles[k] - push * CampWreck.step
            }
        }
        bursts.append(CampBurst(place: V3(Float(thing.x), ground(Float(thing.x), Float(thing.z)), Float(thing.z)), time: Float(blow.time), power: min(1.6, power * (blow.broken ? 1 : 0.5)), kind: thing.kind, seed: Int(dice.unit() * 9000)))
        if bursts.count > 10 { bursts.removeFirst() }
    }

    private func flutter(_ index: Int, _ dt: Float) {
        var c = forge.cloths[index]
        c.age += dt
        var motion: Float = 0
        let plane = forge.pieces[forge.sheets[c.sheets.lowerBound].piece].plane
        let start = forge.particles[c.particles.lowerBound]
        let blow = Air.wind(Air.shared.state, x: start.x, z: start.z, above: 1.5)
        func under(_ p: V3) -> Float { plane.x * p.x + plane.y * p.z + plane.z }
        let damping = 1 - (0.9 + c.age * 0.5) * dt
        let props = c.props.map { i -> CampCapsule in
            let p = forge.pieces[i]
            let axis = p.turn.act(p.spine)
            return CampCapsule(a: p.position - axis, b: p.position + axis, radius: p.thick + 0.03)
        }
        forge.particles.withUnsafeMutableBufferPointer { now in
            previous.withUnsafeMutableBufferPointer { old in
                for k in c.particles {
                    let p = now[k]
                    var v = (p - old[k]) * damping
                    let reach = simd_length(v)
                    if reach > 0.12 { v *= 0.12 / reach }
                    old[k] = p
                    now[k] = p + v + V3(blow.x * 0.35, -9.81 * (p.y > under(p) + 0.04 ? 1 : 0.2), blow.y * 0.35) * dt * dt
                }
                forge.links.withUnsafeBufferPointer { links in
                    for _ in 0..<3 {
                        for l in c.links {
                            let link = links[l]
                            let d = now[link.b] - now[link.a]
                            let length = simd_length(d)
                            if length < 1e-6 { continue }
                            let bend = length < link.length ? Float(0.12) : 0.5
                            let fix = d * ((length - link.length) / length * bend)
                            now[link.a] += fix
                            now[link.b] -= fix
                        }
                        for k in c.pins where !forge.pins[k].broken {
                            let pin = forge.pins[k]
                            if pin.piece < 0 { now[pin.particle] = pin.local } else {
                                let p = forge.pieces[pin.piece]
                                now[pin.particle] = p.turn.act(pin.local) + p.position
                            }
                        }
                    }
                }
                for k in c.particles {
                    var p = now[k]
                    for q in props {
                        let axis = q.b - q.a
                        let t = min(1, max(0, simd_dot(p - q.a, axis) / max(simd_length_squared(axis), 1e-6)))
                        let d = p - (q.a + axis * t)
                        let square = simd_length_squared(d)
                        if square < q.radius * q.radius, square > 1e-9 { p += d * (q.radius / square.squareRoot() - 1) }
                    }
                    let floor = under(p) + 0.03 + 0.03 * campHash(k)
                    if p.y < floor {
                        p.y = floor
                        old[k] += (p - old[k]) * 0.7
                    }
                    now[k] = p
                    motion = max(motion, simd_length_squared(p - old[k]))
                }
            }
        }
        c.calm = motion < 2.2e-6 ? c.calm + dt : 0
        if c.calm > 0.4 || c.age > 7 { c.active = false }
        forge.cloths[index] = c
        for s in c.sheets { mark(forge.sheets[s].piece) }
    }

    private func carry() {
        func move(_ b: CampBody) {
            for m in b.members {
                let member = wreck.members[m]
                forge.pieces[member.piece].position = b.position + b.turn.act(member.offset)
                forge.pieces[member.piece].turn = simd_normalize(b.turn * member.turn)
                forge.pieces[member.piece].plane = b.plane
                mark(member.piece)
            }
        }
        for i in wreck.active { move(wreck.bodies[i]) }
        for i in wreck.settled { move(wreck.bodies[i]) }
        wreck.settled = []
    }

    private func write() {
        guard !batches.isEmpty, !stale.isEmpty || batches.contains(where: { $0?.late == true }) else { return }
        var calm: [Int] = []
        var lines = [[Int]](repeating: [], count: batches.count)
        for i in stale {
            guard keys[forge.pieces[i].owner] >= 0 else { continue }
            if forge.pieces[i].hurry { lines[forge.pieces[i].batch].append(i) } else { calm.append(i) }
        }
        var room = Self.budget
        for i in calm where room > 0 {
            room -= forge.pieces[i].count
            lines[forge.pieces[i].batch].append(i)
        }
        for k in batches.indices where !lines[k].isEmpty || batches[k]?.late == true {
            guard let batch = batches[k] else { for i in lines[k] { stale.remove(i) }; continue }
            let target = batch.next(), bit = 1 << batch.frame
            for i in lines[k] where forge.pieces[i].dirty & bit != 0 {
                place(forge.pieces[i], target)
                forge.pieces[i].dirty &= ~bit
                if forge.pieces[i].dirty == 0 { forge.pieces[i].hurry = false; stale.remove(i) }
            }
            batch.show()
        }
    }

    private func sprite(_ geometry: SCNGeometry, _ order: Int) -> SCNNode {
        let node = SCNNode(geometry: geometry)
        node.name = order == 20 ? "Camp ground marks" : "Camp flames"
        node.castsShadow = false
        node.renderingOrder = order
        node.isHidden = true
        container.addChildNode(node)
        return node
    }

    private func makeSprites(_ device: MTLDevice) {
        spriteMaterial.lightingModel = .constant
        spriteMaterial.isDoubleSided = true
        spriteMaterial.writesToDepthBuffer = false
        spriteMaterial.blendMode = .alpha
        spriteMaterial.shaderModifiers = [.geometry: campSpriteVertex, .fragment: campSpriteFragment.replacingOccurrences(of: "CAMPFLAMECORE", with: String(Float(LightScale.flameCoreRadiance)))]
        spriteMaterial.setValue(NSNumber(value: Float(0)), forKey: "campTime")
        let count = Self.spriteLimit
        var blank = [CampVertex](repeating: CampVertex(point: V3(0, -20, 0), normal: .zero, info: .zero, uv: .zero), count: count * 4)
        let corners = [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)]
        for i in blank.indices { blank[i].uv = corners[i % 4] }
        let indices = (0..<UInt32(count)).flatMap { [$0 * 4, $0 * 4 + 1, $0 * 4 + 2, $0 * 4, $0 * 4 + 2, $0 * 4 + 3] }
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        for _ in 0..<3 {
            guard let buffer = device.makeBuffer(bytes: blank, length: blank.count * MemoryLayout<CampVertex>.stride, options: .storageModeShared) else { return }
            let geometry = SCNGeometry(sources: CampBatch.sources(buffer, blank.count), elements: [element])
            geometry.materials = [spriteMaterial]
            geometry.boundingBox = (SCNVector3(-160, -10, -180), SCNVector3(160, 80, 105))
            spriteNodes.append(sprite(geometry, 21))
            spriteBuffers.append(buffer)
        }
        let side = Self.decalSide, each = side * side
        let flat = [CampVertex](repeating: CampVertex(point: V3(0, -20, 0), normal: .zero, info: .zero, uv: .zero), count: Self.decalLimit * each)
        var mesh: [UInt32] = []
        for d in 0..<Self.decalLimit {
            for j in 0..<(side - 1) {
                for i in 0..<(side - 1) {
                    let a = UInt32(d * each + j * side + i), b = a + 1, c = a + UInt32(side), e = c + 1
                    mesh += [a, c, e, a, e, b]
                }
            }
        }
        let patch = SCNGeometryElement(indices: mesh, primitiveType: .triangles)
        for _ in 0..<3 {
            guard let buffer = device.makeBuffer(bytes: flat, length: flat.count * MemoryLayout<CampVertex>.stride, options: .storageModeShared) else { return }
            let geometry = SCNGeometry(sources: CampBatch.sources(buffer, flat.count), elements: [patch])
            geometry.materials = [spriteMaterial]
            geometry.boundingBox = (SCNVector3(-160, -10, -180), SCNVector3(160, 80, 105))
            decalNodes.append(sprite(geometry, 20))
            decalBuffers.append(buffer)
        }
    }

    private func drawSprites() {
        guard spriteNodes.count == 3, decalNodes.count == 3 else { return }
        spriteFrame = (spriteFrame + 1) % 3
        let target = spriteBuffers[spriteFrame].contents().bindMemory(to: CampVertex.self, capacity: Self.spriteLimit * 4)
        let now = Float(clock)
        var n = 0, blazing = false
        var plumes: [(V3, Float, Float, Int, Bool)] = []
        func put(_ p: V3, _ w: Float, _ h: Float, _ kind: Float, _ info: SIMD4<Float>) {
            guard n < Self.spriteLimit - (blazing ? 0 : plumes.count * 3) else { return }
            for k in 0..<4 {
                target[n * 4 + k].point = p
                target[n * 4 + k].normal = V3(w, h, kind)
                target[n * 4 + k].info = info
            }
            n += 1
        }
        func cycle(_ seed: Int, _ life: Float) -> (Float, Int) {
            let t = now / life + campHash(seed)
            let k = Int(floor(t))
            return (t - Float(k), seed &* 131 &+ k &* 7)
        }
        let paint = decalBuffers[spriteFrame].contents().bindMemory(to: CampVertex.self, capacity: Self.decalLimit * Self.decalSide * Self.decalSide)
        var patches = 0
        func lay(_ id: Int, _ x: Double, _ z: Double, _ reach: Float, _ kind: Float, _ info: SIMD4<Float>) {
            guard patches < Self.decalLimit, reach > 0.05 else { return }
            let side = Self.decalSide, half = Float(side - 1) / 2
            let size = (reach * 4).rounded(.up) / 4
            if beds[id]?.reach != size {
                beds[id] = (size, (0..<(side * side)).map { k in
                    let px = Float(x) + (Float(k % side) / half - 1) * size, pz = Float(z) + (Float(k / side) / half - 1) * size
                    return V3(px, ground(px, pz) + 0.05, pz)
                })
            }
            for (k, at) in beds[id]!.points.enumerated() {
                paint[patches * side * side + k] = CampVertex(point: at, normal: V3(0, 0, kind), info: info, uv: SIMD2(Float(k % side) / half - 1, Float(k / side) / half - 1) * (size / reach))
            }
            patches += 1
        }
        for (k, p) in state.pools.enumerated() where p.pitch {
            lay(20000 + k, p.x, p.z, Float(p.radius) * 1.42, 2, SIMD4(campHash(k + 40), min(1, Float(p.radius)) * 0.94, Float(p.flame), p.lit ? 0.3 : 1))
        }
        for (i, t) in state.things.enumerated() where t.scorch > 0.05 && t.kind != .tree && sight[i] > 0 {
            lay(i, t.x, t.z, Float(t.radius) * 1.7, 2, SIMD4(campHash(i), min(0.8, Float(t.scorch) * 1.3), 0, 0.05))
        }
        for f in state.fires {
            let id = f.thing ?? -1
            if id >= 0, sight[id] <= 0 { continue }
            let flicker = 0.9 + 0.1 * sin(now * 9 + Float(f.x)) * sin(now * 6.1 + Float(f.z))
            lay(id >= 0 ? id + 10000 : 30000 + Int(f.x * 7 + f.z * 13), f.x, f.z, 2.4 + Float(min(1.4, f.power)) * 3.2, 3, SIMD4(campHash(id + 77), Float(min(1.2, f.power)) * 0.5 * flicker, 0, 0))
        }
        for k in (patches * 36)..<(Self.decalLimit * 36) { paint[k].point = V3(0, -20, 0); paint[k].normal = .zero; paint[k].info = .zero }
        for (k, node) in decalNodes.enumerated() { node.isHidden = patches == 0 || k != spriteFrame }
        let burning = state.things.indices.filter { sight[$0] > 0 && (state.things[$0].burning || (state.things[$0].intact && state.things[$0].kind.controlled && state.things[$0].built >= 1)) }.sorted { sight[$0] > sight[$1] }
        for i in burning {
            let t = state.things[i]
            let range = forge.things[i]
            if !t.burning {
                let hearth = t.kind == .campfire
                let base = ground(Float(t.x), Float(t.z))
                let bowl = forge.pieces[range.lowerBound].position
                plumes.append((hearth ? V3(Float(t.x), base + 0.1, Float(t.z)) : bowl + V3(0, 0.05, 0), max(hearth ? 0.42 : 0.3, 1.5 / sight[i]), hearth ? 0.62 : 0.55, i, false))
                continue
            }
            let large = [.tent, .wagon, .timber, .palisade, .cart, .tree].contains(t.kind)
            let count = (large ? 9 : 4) / (sight[i] < 9 ? 3 : 1)
            let flame = Float(t.flame), wide: Float = sight[i] < 9 ? 1.6 : 1
            for k in 0..<count {
                let pick = range.lowerBound + (k * range.count / count + Int(campHash(i * 13 + k) * 5)) % range.count
                let piece = forge.pieces[pick]
                var at = piece.position
                if piece.sheet >= 0 {
                    let s = forge.sheets[piece.sheet]
                    at = forge.particles[s.first + (s.columns * s.rows * (k * 2 + 1)) / (count * 2)]
                } else {
                    at += piece.turn.act(piece.spine * (campHash(i + k * 31) * 1.6 - 0.8))
                }
                at.y = max(piece.plane.x * at.x + piece.plane.y * at.z + piece.plane.z + 0.02, at.y - 0.12)
                plumes.append((at, (0.3 + 0.26 * flame) * (large ? 1.2 : 0.9) * (0.65 + 0.7 * campHash(i * 7 + k * 3)) * wide, 0.35 + 0.65 * flame, i * 17 + k, large && k % 3 == 0))
            }
        }
        for (k, p) in state.pools.enumerated() where p.lit && !p.spent {
            let r = Float(p.radius), count = p.pitch ? 6 : 2
            for j in 0..<count {
                let a = Float(j) * 2.4, d = r * (Float(j) / Float(count)).squareRoot() * 0.8
                let x = Float(p.x) + cos(a) * d, z = Float(p.z) + sin(a) * d
                plumes.append((V3(x, ground(x, z) + 0.02, z), (p.pitch ? 0.78 : 0.34) * (1.1 - 0.3 * d / max(r, 0.1)), Float(p.flame) * (p.pitch ? 1 : 0.6), 90000 + k * 23 + j, p.pitch))
            }
        }
        illuminate()
        let air = Air.shared.state
        for b in bursts {
            let age = now - b.time
            if age < 0 || age > 4 { continue }
            let drift = Air.wind(air, x: b.place.x, z: b.place.z, above: 1.5)
            let wood: Float = b.kind == .stones || b.kind.controlled ? 0.3 : 1
            for k in 0..<5 {
                let life: Float = 1.5 + campHash(b.seed + k) * 1.1
                if age > life { continue }
                let r = age / life, a = campHash(b.seed + k * 3) * 6.28
                let d = V3(cos(a), 0.35, sin(a)) * (1 - exp(-2.2 * age)) * (0.7 + b.power * 0.6)
                put(b.place + V3(0, 0.5, 0) + d + V3(drift.x * 0.12, 0.12, drift.y * 0.12) * age, (0.45 + 0.95 * r.squareRoot()) * (0.7 + 0.4 * b.power), 0, 1, SIMD4(campHash(b.seed + k * 5), min(1, age * 9) * (1 - r) * (1 - r) * 0.5 * min(1, 0.4 + b.power), -1, 0))
            }
            for k in 0..<Int(22 * wood * min(1.2, 0.35 + b.power)) {
                let h = b.seed + k * 11
                let a = campHash(h) * 6.28, out = 1.2 + campHash(h + 1) * 3.6 * (0.6 + b.power * 0.5), lift = 2 + campHash(h + 2) * 3.6
                let start: Float = 0.4 + campHash(h + 3) * 0.9
                let land = (lift + (lift * lift + 19.62 * start).squareRoot()) / 9.81
                let t = min(age, land)
                let p = b.place + V3(cos(a) * out * t * 0.8, max(0.03, start + lift * t - 4.905 * t * t), sin(a) * out * t * 0.8)
                put(p, 0.012 + 0.018 * campHash(h + 4), 0.05 + 0.13 * campHash(h + 5), 5, SIMD4(campHash(h + 6) * 6 + t * (campHash(h + 7) - 0.5) * 26, min(1, (4 - age) * 1.2), 0, campHash(h + 8)))
            }
        }
        bursts.removeAll { now - $0.time > 4 }
        for (at, size, force, seed, _) in plumes where force > 0.12 {
            let blow = Air.wind(air, x: at.x, z: at.z, above: 3)
            let heavy: Float = seed >= 90000 ? 1 : (force > 0.65 ? 0.85 : 0.5)
            for k in 0..<3 {
                let (r, id) = cycle(seed * 7 + k * 1013, 2.9 + Float(k) * 0.5)
                let drift = V3(blow.x * 0.34 * r * r + (campHash(id) - 0.5) * 0.7 * r, size * 1.5 + r * 3.4, blow.y * 0.34 * r * r + (campHash(id + 1) - 0.5) * 0.6 * r)
                put(at + drift, size * (0.7 + 2.5 * r), 0, 1, SIMD4(campHash(id + 2) + r * 0.2, min(1, r * 5) * pow(1 - r, 1.4) * 0.34 * heavy, max(0, 1 - r * 4) * 0.8, 0))
            }
        }
        blazing = true
        for (at, size, force, seed, sheet) in plumes where force > 0.05 {
            if sheet { put(at, size * 2.3, size * 1.5 * (0.55 + 0.65 * force), 0, SIMD4(campHash(seed * 3), min(1, 0.45 + force * 0.6), 0, 1)) }
            for k in 0..<(sheet ? 1 : 2) {
                let shift = V3(campHash(seed * 5 + k) - 0.5, 0, campHash(seed * 9 + k) - 0.5) * size * 0.7
                put(at + shift, size * (k == 0 ? 1.15 : 0.8), size * (k == 0 ? 1.35 : 0.95) * (0.55 + 0.65 * force), 0, SIMD4(campHash(seed * 3 + k), min(1, 0.45 + force * 0.6), 0, 0))
            }
            let heart = at + V3(0, size * 0.55, 0), away = view.eye - heart, reach = simd_length(away)
            let scale = state.things.indices.contains(seed) && state.things[seed].kind.controlled ? sight[seed] : 0
            let far = min(1, max(0, (20 - scale) / 10))
            if scale > 0, far > 0, reach > 1 {
                let beat = 0.88 + 0.12 * sin(now * 8.3 + Float(seed)) * sin(now * 5.1 + Float(seed) * 1.7)
                put(heart + away / reach * min(0.6, reach * 0.1), max(0.16, 2.8 / scale), max(0.2, 3.4 / scale), 4, SIMD4(0, far * beat, 1, 0))
            }
        }
        for (at, size, force, seed, _) in plumes where force > 0.3 {
            let blow = Air.wind(air, x: at.x, z: at.z, above: 1.5)
            for k in 0..<2 {
                let (r, id) = cycle(seed * 11 + k * 577, 1.3 + campHash(seed + k) * 0.8)
                let p = at + V3((campHash(id) - 0.5) * size * 1.6 + blow.x * 0.3 * r * r + 0.12 * sin(r * 11 + campHash(id) * 6), size * 0.6 + r * (1.6 + campHash(id + 3) * 1.6), (campHash(id + 1) - 0.5) * size * 1.6 + blow.y * 0.3 * r * r + 0.12 * cos(r * 9))
                put(p, 0.013 + 0.012 * campHash(id + 2), 0.022, 4, SIMD4(0, (1 - r) * force, 0, 0))
            }
        }
        for k in n..<max(n, written) { for j in 0..<4 { target[k * 4 + j].normal = .zero; target[k * 4 + j].info = .zero; target[k * 4 + j].point = V3(0, -20, 0) } }
        history[spriteFrame] = n
        written = history.max() ?? n
        spriteMaterial.setValue(NSNumber(value: now), forKey: "campTime")
        for (k, node) in spriteNodes.enumerated() { node.isHidden = n == 0 || k != spriteFrame }
    }

    private var history = [0, 0, 0]

    private func fires() -> [(place: V3, strength: Float, width: Double, seed: Int)] {
        var found: [(place: V3, strength: Float, width: Double, seed: Int)] = []
        for (i, t) in state.things.enumerated() {
            let x = Float(t.x), z = Float(t.z)
            if t.burning {
                let large = [.tent, .wagon, .timber, .palisade, .cart, .tree].contains(t.kind)
                found.append((V3(x, ground(x, z) + (large ? 1.1 : 0.5), z), (large ? 375 : 110) * Float(t.flame), large ? 2.2 : 1, i))
            } else if t.intact && t.kind.controlled && t.built >= 1 {
                let hearth = t.kind == .campfire
                let at = hearth ? V3(x, ground(x, z) + 0.4, z) : forge.pieces[forge.things[i].lowerBound].position + V3(0, 0.26, 0)
                found.append((at, CampGlow.power(size: hearth ? 0.42 : 0.3, force: hearth ? 0.62 : 0.55), hearth ? 1 : 0.56, i))
            }
        }
        for (k, p) in state.pools.enumerated() where p.lit && !p.spent {
            let x = Float(p.x), z = Float(p.z), size = Float(p.radius)
            found.append((V3(x, ground(x, z) + 0.4, z), CampGlow.brazier * Float(p.flame) * (p.pitch ? min(5, 1 + size * 1.5) : 0.8), max(0.5, Double(size)), 1000 + k))
        }
        return found
    }

    private func illuminate() {
        guard let light, clock < lit || clock - lit > 0.07 else { return }
        lit = clock
        let reach = CampGlow.reach, span = reach / Self.cell
        var areas: [SIMD4<Int>] = []
        cells.withUnsafeMutableBufferPointer { grid in
            for a in glowing { for j in a.z...a.w { for i in a.x...a.y { grid[j * Self.wide + i] = .zero } } }
            for f in fires() where f.strength > 0.5 {
                let u = (f.place.x - Self.corner.x) / Self.cell, v = (f.place.z - Self.corner.y) / Self.cell
                let a = SIMD4(max(0, Int(u - span)), min(Self.wide - 1, Int(u + span)), max(0, Int(v - span)), min(Self.deep - 1, Int(v + span)))
                if a.x > a.y || a.z > a.w { continue }
                areas.append(a)
                let strength = f.strength * Float(LightScale.flicker(Double(clock), seed: Double(f.seed), width: f.width))
                for j in a.z...a.w {
                    for i in a.x...a.y {
                        let dx = (u - Float(i) - 0.5) * Self.cell, dz = (v - Float(j) - 0.5) * Self.cell
                        let d = dx * dx + dz * dz
                        if d >= reach * reach { continue }
                        var power = strength / (d + 2)
                        if d > CampGlow.full * CampGlow.full {
                            let q = (reach - d.squareRoot()) / (reach - CampGlow.full)
                            power *= q * q * (3 - 2 * q)
                        }
                        grid[j * Self.wide + i] += SIMD4(dx * power, dz * power, power, power * f.place.y)
                    }
                }
            }
        }
        for a in Set(areas).union(glowing) {
            let across = a.y - a.x + 1, down = a.w - a.z + 1
            for j in 0..<down {
                for i in 0..<across {
                    let v = cells[(j + a.z) * Self.wide + i + a.x]
                    halves[j * across + i] = SIMD4<Float16>(v / (1 + v.z / 120))
                }
            }
            halves.withUnsafeBytes { light.replace(region: MTLRegionMake2D(a.x, a.z, across, down), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: across * 8) }
        }
        glowing = areas
    }
}

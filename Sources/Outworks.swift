import Metal
import SceneKit
import simd

private typealias V3 = SIMD3<Float>
private typealias V2 = SIMD2<Float>
private let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

enum OutworkKind: Int, CaseIterable, Sendable {
    case stone, sill, post, beam, brace, rafter, purlin, plank, log, thatch, shingle, slate, door, shutter, loophole, floor, hay, tool, barricade, fixed

    var density: Float {
        switch self {
        case .stone, .slate: 2600
        case .thatch, .hay: 130
        case .fixed: 0
        case .log: 560
        default: 680
        }
    }

    var fuel: Float {
        switch self {
        case .stone, .slate, .fixed: 0
        default: 1
        }
    }
}

enum OutworkCondition: Int, CaseIterable, Sendable { case intact, garrisoned, damaged, burnt, ruined }

struct OutworkPart: Sendable {
    var id = 0
    var building = 0
    var kind: OutworkKind
    var centre: SIMD3<Float>
    var half: SIMD3<Float>
    var turn: simd_quatf
    var mass: Float
    var sheltered: Bool
    var fuel: Float { mass * kind.fuel }
}

struct OutworkPose: Equatable, Sendable {
    var offset = SIMD3<Float>.zero
    var turn = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    var char: Float = 0
    var heat: Float = 0
    var sag: Float = 0
    var soot: Float = 0
    var gone = false
}

struct OutworkPost: Sendable {
    enum Kind: Sendable { case door, window, loophole, wall, loft }
    var building: Int
    var kind: Kind
    var place: SIMD3<Float>
    var facing: SIMD3<Float>
    var sill: Float
}

private struct OutDice {
    var state: UInt64
    mutating func unit() -> Float {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Float((z ^ (z >> 31)) >> 40) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    mutating func ball(_ r: Float) -> V3 { V3(span(-r, r), span(-r, r), span(-r, r)) }
}

private func outNoise(_ x: Float, _ z: Float) -> Float { Bedrock.noise(x, z) }

private func outStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private enum Skin {
    static let rock: Float = 0, mortar: Float = 1, slate: Float = 2, masonry: Float = 3
    static let oak: Float = 0, bark: Float = 1, rings: Float = 2, thatch: Float = 3, iron: Float = 4, rope: Float = 5, hay: Float = 6, hewn: Float = 7
    static let mud: Float = 0, sod: Float = 1, gravel: Float = 2, water: Float = 3
}

private enum Make { static let stone = 0, wood = 1, earth = 2 }

private struct OutVertex {
    var x: Float, y: Float, z: Float
    var normal: SIMD4<Int8>
    var info: SIMD4<UInt8>
    var u: Float, v: Float
    var part: Int { Int(info.z) * 256 + Int(info.w) }
}

private struct OutPacked {
    static let span: Float = 24, cloth: Float = 40
    var x: Int16, y: Int16, z: Int16, w: Int16 = 32767
    var normal: SIMD4<Int8>
    var info: SIMD4<UInt8>
    var u: Int16, v: Int16

    init(_ s: OutVertex, _ heart: V3, _ first: Int) {
        func fit(_ a: Float, _ k: Float) -> Int16 { Int16(max(-32767, min(32767, (a / k * 32767).rounded()))) }
        x = fit(s.x - heart.x, OutPacked.span)
        y = fit(s.y - heart.y, OutPacked.span)
        z = fit(s.z - heart.z, OutPacked.span)
        normal = s.normal
        let id = s.part + first
        info = SIMD4(s.info.x, s.info.y, UInt8(id >> 8), UInt8(id & 255))
        u = fit(s.u, OutPacked.cloth)
        v = fit(s.v, OutPacked.cloth)
    }
}

private struct OutSolid {
    var vertices: [OutVertex] = []
    var indices: [UInt32] = []
}

private struct OutOpening {
    enum Fill { case door, window, slit, none }
    var from: Float
    var to: Float
    var low: Float
    var high: Float
    var fill: Fill
}

private final class OutForge {
    static let tiers = 4
    var solids = [[OutSolid]](repeating: [OutSolid](repeating: OutSolid(), count: 3), count: tiers)
    var parts: [OutworkPart] = []
    var bases: [Float] = []
    var posts: [OutworkPost] = []
    var leaves: [(part: Int, hinge: V3, ajar: Float)] = []
    var braced: [Int] = []
    var slots: [Int] = []
    var dice: OutDice
    var at: V3
    var turn: simd_quatf
    var base: Float = 0
    var dry = false
    var now: Int32 = 0
    let building: Int

    init(_ building: Int, at: V3, heading: Float, seed: UInt64) {
        self.building = building
        self.at = at
        turn = simd_quatf(angle: heading, axis: V3(0, 1, 0))
        dice = OutDice(state: seed)
        base = at.y
    }

    func world(_ p: V3) -> V3 { turn.act(p) + at }
    func ground(_ x: Float, _ z: Float) -> Float {
        let p = world(V3(x, 0, z))
        return groundHeight(p.x, p.z) - at.y
    }

    var merged: Int?
    var sway: ((V3) -> Float)?

    func merge(_ centre: V3, _ body: () -> Void) {
        merged = nil
        merged = part(.fixed, centre, V3(1, 1, 1))
        body()
        merged = nil
    }

    @discardableResult
    func part(_ kind: OutworkKind, _ centre: V3, _ half: V3, _ own: simd_quatf = still, fill: Float = 1) -> Int {
        if let merged {
            now = Int32(merged)
            return merged
        }
        let volume = 8 * half.x * half.y * half.z * fill
        let w = world(centre)
        now = Int32(parts.count)
        parts.append(OutworkPart(id: parts.count, building: building, kind: kind, centre: w, half: half, turn: simd_normalize(turn * own), mass: volume * kind.density, sheltered: dry))
        let p = turn.inverse.act(w - at)
        bases.append(building < 0 ? groundHeight(w.x, w.z) : at.y + min(0, ground(p.x, p.z)))
        return parts.count - 1
    }

    func vertex(_ tier: Int, _ make: Int, _ p: V3, _ n: V3, _ uv: V2, _ skin: Float, _ tint: Float) -> UInt32 {
        let w = world(p)
        let q = turn.act(n) * 127
        let shade = UInt8(max(0, min(255, tint * 128))), id = Int(now)
        let v = OutVertex(x: w.x, y: w.y, z: w.z, normal: SIMD4(Int8(q.x), Int8(q.y), Int8(q.z), 0), info: SIMD4(UInt8(skin * 16) + (dry ? 8 : 0), shade, UInt8(id >> 8), UInt8(id & 255)), u: uv.x, v: uv.y)
        solids[tier][make].vertices.append(v)
        return UInt32(solids[tier][make].vertices.count - 1)
    }

    func tri(_ tier: Int, _ make: Int, _ a: UInt32, _ b: UInt32, _ c: UInt32) {
        solids[tier][make].indices.append(a)
        solids[tier][make].indices.append(b)
        solids[tier][make].indices.append(c)
    }

    func outward(_ tier: Int, _ make: Int, _ a: UInt32, _ b: UInt32, _ c: UInt32, _ heart: V3) {
        func spot(_ i: UInt32) -> V3 { let v = solids[tier][make].vertices[Int(i)]; return V3(v.x, v.y, v.z) }
        let p = spot(a), q = spot(b), r = spot(c)
        simd_dot(simd_cross(q - p, r - p), (p + q + r) / 3 - heart) < 0 ? tri(tier, make, a, c, b) : tri(tier, make, a, b, c)
    }

    func quad(_ tier: Int, _ make: Int, _ p: (V3, V3, V3, V3), _ n: V3, _ t: (V2, V2, V2, V2), _ skin: Float, _ tint: Float) {
        let a = vertex(tier, make, p.0, n, t.0, skin, tint), b = vertex(tier, make, p.1, n, t.1, skin, tint)
        let c = vertex(tier, make, p.2, n, t.2, skin, tint), d = vertex(tier, make, p.3, n, t.3, skin, tint)
        let face = simd_cross(p.1 - p.0, p.2 - p.0) + simd_cross(p.2 - p.0, p.3 - p.0)
        if simd_dot(face, n) < 0 {
            tri(tier, make, a, c, b)
            tri(tier, make, a, d, c)
        } else {
            tri(tier, make, a, b, c)
            tri(tier, make, a, c, d)
        }
    }

    func patch(_ tier: Int, _ make: Int, _ wide: Int, _ rows: Int, _ skin: Float, _ tint: Float, flip: Bool = false, _ at: (Int, Int) -> (V3, V2)) {
        var points: [V3] = [], marks: [V2] = []
        points.reserveCapacity(wide * rows)
        for j in 0..<rows { for i in 0..<wide { let (p, t) = at(i, j); points.append(p); marks.append(t) } }
        var ids: [UInt32] = []
        for j in 0..<rows {
            for i in 0..<wide {
                let dx = points[j * wide + min(wide - 1, i + 1)] - points[j * wide + max(0, i - 1)]
                let dy = points[min(rows - 1, j + 1) * wide + i] - points[max(0, j - 1) * wide + i]
                var n = simd_cross(dx, dy)
                n = simd_length_squared(n) > 1e-14 ? simd_normalize(n) : V3(0, 1, 0)
                ids.append(vertex(tier, make, points[j * wide + i], flip ? -n : n, marks[j * wide + i], skin, tint))
            }
        }
        for j in 1..<rows {
            for i in 1..<wide {
                let d = ids[j * wide + i], c = ids[j * wide + i - 1], b = ids[(j - 1) * wide + i], a = ids[(j - 1) * wide + i - 1]
                if flip { tri(tier, make, a, d, b); tri(tier, make, a, c, d) } else { tri(tier, make, a, b, d); tri(tier, make, a, d, c) }
            }
        }
    }

    static func frame(_ x: V3, _ up: V3) -> simd_quatf {
        var z = simd_cross(x, up)
        if simd_length_squared(z) < 1e-5 { z = simd_cross(x, abs(x.y) > 0.8 ? V3(0, 0, 1) : V3(0, 1, 0)) }
        z = simd_normalize(z)
        return simd_quatf(simd_float3x3(columns: (x, simd_cross(z, x), z)))
    }

    @discardableResult
    func beam(_ kind: OutworkKind, _ a: V3, _ b: V3, _ w: Float, _ h: Float, up: V3 = V3(0, 1, 0), skin: Float = Skin.oak, tint: Float = 1, last: Int = 3, ends: Bool = true, own: Bool = true, wane: Float = 0.007) -> Int {
        let skin = skin == Skin.oak && min(w, h) >= 0.09 ? Skin.hewn : skin
        let length = max(0.02, simd_distance(a, b)), x = (b - a) / length
        let q = OutForge.frame(x, up), y = q.act(V3(0, 1, 0)), z = q.act(V3(0, 0, 1))
        let made = own ? part(kind, (a + b) / 2, V3(length, h, w) / 2, q) : Int(now)
        let shade = tint * dice.span(0.84, 1.14)
        let plank = 0.2313 + 0.2227 * floor(dice.unit() * 8), run = dice.unit() * 2
        let thin = min(w, h) < 0.06
        for tier in 0...last {
            if tier == 1 && max(w, h) < 0.025 { break }
            if tier == 2 && max(w, h) < 0.07 { break }
            if tier == 3 && max(w, h) < 0.19 { break }
            let c = tier == 0 && !thin ? min(w, h) * 0.11 : 0
            let rings = tier == 0 ? max(length > 1.4 ? 4 : 2, min(7, Int(length / 0.8) + 1)) : length > 1.8 && tier < 3 ? 3 : 2
            let wobble = tier == 0 && !thin ? wane : 0
            var ids: [[UInt32]] = []
            for r in 0..<rings {
                let s = Float(r) / Float(rings - 1)
                let mid = a + x * (length * s) + y * (dice.span(-1, 1) * wobble) + z * (dice.span(-1, 1) * wobble)
                var row: [UInt32] = []
                for f in 0..<4 {
                    let n = f == 0 ? y : f == 1 ? z : f == 2 ? -y : -z
                    let t = f == 0 ? z : f == 1 ? -y : f == 2 ? -z : y
                    let out = f % 2 == 0 ? h / 2 : w / 2, side = (f % 2 == 0 ? w / 2 : h / 2) - c
                    let reach = min(0.098, side) * (f % 2 == 0 ? 1 : -1)
                    for e: Float in [-1, 1] {
                        row.append(vertex(tier, Make.wood, mid + n * out + t * (side * e), n, V2(plank + reach * e, run + length * s), skin, shade))
                    }
                }
                ids.append(row)
            }
            for r in 1..<rings {
                for k in 0..<8 where c > 0 || k % 2 == 0 {
                    let k1 = (k + 1) % 8
                    let a = ids[r - 1][k], b = ids[r - 1][k1], d = ids[r][k], e = ids[r][k1]
                    tri(tier, Make.wood, a, b, e)
                    tri(tier, Make.wood, a, e, d)
                }
            }
            if ends && tier < 2 {
                for s: Float in [-1, 1] {
                    let o = s < 0 ? a : b
                    quad(tier, Make.wood, (o - y * (h / 2) - z * (w / 2), o - y * (h / 2) + z * (w / 2), o + y * (h / 2) + z * (w / 2), o + y * (h / 2) - z * (w / 2)), x * s,
                         (V2(-w, -h) * 0.8, V2(w, -h) * 0.8, V2(w, h) * 0.8, V2(-w, h) * 0.8), skin == Skin.oak || skin == Skin.hewn ? Skin.rings : skin, shade)
                }
            }
        }
        return made
    }

    @discardableResult
    func tube(_ kind: OutworkKind, _ a: V3, _ b: V3, _ r0: Float, _ r1: Float, skin: Float = Skin.oak, tint: Float = 1, sides: Int = 12, last: Int = 3, bend: Float = 0.012, cut: Bool = true, own: Bool = true) -> Int {
        let skin = skin == Skin.oak && max(r0, r1) >= 0.055 ? Skin.hewn : skin
        let length = max(0.02, simd_distance(a, b)), x = (b - a) / length
        let q = OutForge.frame(x, V3(0, 1, 0)), y = q.act(V3(0, 1, 0)), z = q.act(V3(0, 0, 1))
        let made = own ? part(kind, (a + b) / 2, V3(length / 2, max(r0, r1), max(r0, r1)), q, fill: 0.78) : Int(now)
        let shade = tint * dice.span(0.84, 1.14), run = V2(dice.unit(), dice.unit()) * 2, seed = dice.unit() * 90
        let bow = (y * dice.span(-1, 1) + z * dice.span(-1, 1)) * (bend * length)
        let big = max(r0, r1)
        for tier in 0...last {
            if tier == 1 && big < 0.013 { break }
            if tier == 2 && big < 0.035 { break }
            if tier == 3 && big < 0.1 { break }
            let n = max(3, tier == 0 ? sides : tier == 1 ? sides * 2 / 3 : tier == 2 ? 5 : 4)
            let rings = tier == 0 ? max(3, min(9, Int(length / 0.6) + 1)) : tier == 1 ? 4 : tier == 2 ? 3 : 2
            var last: [UInt32] = []
            for r in 0..<rings {
                let s = Float(r) / Float(rings - 1)
                let mid = a + x * (length * s) + bow * (4 * s * (1 - s)), radius = r0 + (r1 - r0) * s
                var row: [UInt32] = []
                for k in 0...n {
                    let g = Float(k) / Float(n) * 2 * .pi, d = y * cos(g) + z * sin(g)
                    let rough = tier > 1 ? 1 : 1 + 0.09 * (outNoise(cos(g) * 1.6 + seed, sin(g) * 1.6 + s * length * 1.3) - 0.5)
                    row.append(vertex(tier, Make.wood, mid + d * (radius * rough), d, run + V2(Float(k) / Float(n) * max(0.25, (2 * .pi * big * 4).rounded() / 4), length * s), skin, shade))
                }
                if r > 0 { for k in 0..<n { tri(tier, Make.wood, last[k], last[k + 1], row[k + 1]); tri(tier, Make.wood, last[k], row[k + 1], row[k]) } }
                last = row
            }
            if cut && tier < 2 {
                for (o, s, radius) in [(a, Float(-1), r0), (b, Float(1), r1)] {
                    let hub = vertex(tier, Make.wood, o, x * s, .zero, Skin.rings, shade)
                    let rim = (0..<n).map { k -> UInt32 in
                        let g = Float(k) / Float(n) * 2 * .pi
                        return vertex(tier, Make.wood, o + (y * cos(g) + z * sin(g)) * radius, x * s, V2(cos(g), sin(g)) * radius, Skin.rings, shade)
                    }
                    for k in 0..<n { s > 0 ? tri(tier, Make.wood, hub, rim[k], rim[(k + 1) % n]) : tri(tier, Make.wood, hub, rim[(k + 1) % n], rim[k]) }
                }
            }
        }
        return made
    }

    @discardableResult
    func block(_ centre: V3, _ half: V3, _ q: simd_quatf = still, skin: Float = Skin.rock, make: Int = Make.stone, tint: Float = 1, wear: Float = 0.12, kind: OutworkKind = .stone, own: Bool = true, last: Int = 3) -> Int {
        let made = own ? part(kind, centre, half, q) : Int(now)
        let shade = tint * dice.span(0.78, 1.2)
        let shift = V2(dice.unit(), dice.unit()) * 4, lay = make == Make.stone && skin == Skin.rock ? dice.unit() * 2 * .pi : 0, cl = cos(lay), sl = sin(lay)
        let soft = min(half.x, half.y, half.z) * min(1, wear * 2.4)
        var nudge: [V3] = []
        for _ in 0..<8 { nudge.append(dice.ball(1) * half * wear * 0.6) }
        let axes = [V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)]
        for tier in 0...last {
            let size = max(half.x, half.y, half.z)
            if tier == 1 && size < 0.02 || tier == 2 && size < 0.05 || tier == 3 && size < 0.14 { break }
            let c = tier == 0 ? soft : 0
            var ids = [UInt32](repeating: 0, count: 24)
            for a in 0..<3 {
                let u = (a + 1) % 3, v = (a + 2) % 3
                for s in 0..<2 {
                    let sign: Float = s == 0 ? -1 : 1
                    var ring: [UInt32] = []
                    for k in 0..<4 {
                        let su: Float = k == 1 || k == 2 ? 1 : -1, sv: Float = k > 1 ? 1 : -1
                        var corner = V3.zero
                        corner[a] = sign; corner[u] = su; corner[v] = sv
                        let index = (corner.x > 0 ? 1 : 0) + (corner.y > 0 ? 2 : 0) + (corner.z > 0 ? 4 : 0)
                        var p = corner * half + (tier < 2 ? nudge[index] : .zero)
                        p[u] -= su * c
                        p[v] -= sv * c
                        var n = axes[a] * sign
                        if tier == 0 { n = simd_normalize(n + (axes[u] * su + axes[v] * sv) * 0.16) }
                        let id = vertex(tier, make, centre + q.act(p), q.act(n), shift + V2(p[u] * cl - p[v] * sl, p[u] * sl + p[v] * cl), skin, shade)
                        ring.append(id)
                        ids[index * 3 + a] = id
                    }
                    if s == 1 { tri(tier, make, ring[0], ring[1], ring[2]); tri(tier, make, ring[0], ring[2], ring[3]) }
                    else { tri(tier, make, ring[0], ring[2], ring[1]); tri(tier, make, ring[0], ring[3], ring[2]) }
                }
            }
            if c > 0 {
                let heart = world(centre)
                for i in 0..<8 { outward(0, make, ids[i * 3], ids[i * 3 + 1], ids[i * 3 + 2], heart) }
                for a in 0..<3 {
                    let u = (a + 1) % 3, v = (a + 2) % 3
                    for k in 0..<4 {
                        let low = ((k & 1) << u) | ((k >> 1) << v), high = low | (1 << a)
                        outward(0, make, ids[low * 3 + u], ids[high * 3 + u], ids[high * 3 + v], heart)
                        outward(0, make, ids[low * 3 + u], ids[high * 3 + v], ids[low * 3 + v], heart)
                    }
                }
            }
        }
        return made
    }

    func rubble(_ centre: V3, _ su: Float, _ sv: Float, _ along: V3, _ out: V3, _ thick: Float, mortar: Bool) {
        let up = V3(0, 1, 0)
        let q = simd_quatf(simd_float3x3(columns: (along, up, simd_cross(along, up))))
        part(.stone, centre, V3(su, sv, thick / 2), q, fill: 0.92)
        let tint = dice.span(0.70, 1.28)
        for side: Float in [-1, 1] {
            let n = out * side, face = centre + n * (thick / 2)
            let shift = V2(dice.unit(), dice.unit()) * 4, lay = dice.unit() * 2 * .pi, cl = cos(lay), sl = sin(lay), seat = dice.span(-0.014, 0.026) * (mortar ? 1 : 2)
            let gu = mortar ? Float(0.013) : 0.006, gv = mortar ? Float(0.012) : 0.004
            var rim: [V2] = []
            for k in 0..<8 {
                let corner = k % 2 == 0
                let su1: Float = [-1, 0, 1, 1, 1, 0, -1, -1][k], sv1: Float = [-1, -1, -1, 0, 1, 1, 1, 0][k]
                let pull = corner ? 1 - 0.42 * pow(dice.unit(), 1.7) : dice.span(0.88, 1.03)
                rim.append(V2(su1 * (su - gu) * pull + (corner ? 0 : dice.span(-0.2, 0.2) * su * abs(sv1)), sv1 * (sv - gv) * pull))
            }
            func spot(_ p: V2, _ depth: Float) -> V3 {
                var q = face + along * p.x + up * p.y + n * depth
                q.y += sway?(q) ?? 0
                return q
            }
            func spin(_ p: V2) -> V2 { V2(p.x * cl - p.y * sl, p.x * sl + p.y * cl) }
            let shiftWall = V2(simd_dot(centre, along), centre.y)
            func flat(_ tier: Int, _ a: V2, _ b: V2, _ c: V2, _ d: V2, _ depth: Float, _ mark: V2, _ skin: Float, _ shade: Float) {
                quad(tier, Make.stone, (spot(a, depth), spot(b, depth), spot(c, depth), spot(d, depth)), n, skin == Skin.rock ? (mark + spin(a), mark + spin(b), mark + spin(c), mark + spin(d)) : (mark + a, mark + b, mark + c, mark + d), skin, shade)
            }
            flat(1, rim[0], rim[2], rim[4], rim[6], seat, shift, Skin.rock, tint)
            flat(2, V2(-su, -sv), V2(su, -sv), V2(su, sv), V2(-su, sv), 0, shiftWall, Skin.masonry, 0.86 + 0.14 * tint)
            if side < 0 && mortar {
                flat(0, rim[0], rim[2], rim[4], rim[6], seat, shift, Skin.rock, tint)
                continue
            }
            let hub = vertex(0, Make.stone, spot(.zero, seat + dice.span(0.004, 0.02)), n, shift, Skin.rock, tint)
            var inner: [UInt32] = [], outer: [UInt32] = [], back: [UInt32] = []
            for p in rim {
                let d = simd_normalize(p), lean = along * d.x + up * d.y
                inner.append(vertex(0, Make.stone, spot(p * 0.76, seat + dice.span(-0.004, 0.008)), simd_normalize(n + lean * 0.14), shift + spin(p * 0.76), Skin.rock, tint))
                outer.append(vertex(0, Make.stone, spot(p, seat - 0.018), simd_normalize(n + lean * 0.5), shift + spin(p), Skin.rock, tint))
                back.append(vertex(0, Make.stone, spot(p, -0.07), simd_normalize(n * 0.2 + lean), shift + spin(p * 1.18), Skin.rock, tint * 0.8))
            }
            let turned = side < 0
            func face3(_ a: UInt32, _ b: UInt32, _ c: UInt32) { turned ? tri(0, Make.stone, a, b, c) : tri(0, Make.stone, a, c, b) }
            for k in 0..<8 {
                let j = (k + 1) % 8
                face3(hub, inner[k], inner[j])
                face3(inner[k], outer[k], outer[j]); face3(inner[k], outer[j], inner[j])
                face3(outer[k], back[k], back[j]); face3(outer[k], back[j], outer[j])
            }
        }
        let deep = thick / 2 - (mortar ? 0.014 : 0.075), core = mortar ? Skin.mortar : Skin.rock, dark: Float = mortar ? 1 : 0.3
        let heart = world(centre)
        for tier in 0...1 {
            let ids = (0..<8).map { i -> UInt32 in
                let u: Float = i & 1 > 0 ? 1 : -1, v: Float = i & 2 > 0 ? 1 : -1, w: Float = i & 4 > 0 ? 1 : -1
                var p = along * (u * su) + up * (v * sv) + out * (w * deep)
                p.y += sway?(centre + p) ?? 0
                return vertex(tier, Make.stone, centre + p, simd_normalize(out * w + (along * u + up * v) * 0.12), V2(simd_dot(centre + p, along) + w * deep, centre.y + p.y), core, dark)
            }
            for f in [(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)] {
                outward(tier, Make.stone, ids[f.0], ids[f.1], ids[f.2], heart)
                outward(tier, Make.stone, ids[f.0], ids[f.2], ids[f.3], heart)
            }
        }
    }

    func wall(_ a: V2, _ b: V2, top: @escaping (Float) -> Float, low: Float, thick: Float, openings: [OutOpening] = [], mortar: Bool = true, quoins: Bool = true, course: Float = 0.21, ragged: Float = 0) {
        let length = simd_distance(a, b), d = (b - a) / length
        let along = V3(d.x, 0, d.y), out = V3(d.y, 0, -d.x)
        func spot(_ s: Float, _ y: Float) -> V3 { V3(a.x + d.x * s, y, a.y + d.y * s) }
        let peak = stride(from: Float(0), through: length, by: length / 24).map(top).max() ?? 0
        var marks: [Float] = [low, peak]
        for o in openings { marks += [o.low, o.high] }
        marks = marks.filter { $0 >= low && $0 <= peak }.sorted()
        var levels: [Float] = [low]
        for m in marks {
            let start = levels.last!, gap = m - start
            if gap < 0.03 { continue }
            let n = max(1, Int((gap / course).rounded()))
            var sizes = (0..<n).map { _ in dice.span(0.72, 1.28) }
            let sum = sizes.reduce(0, +)
            sizes = sizes.map { $0 / sum * gap }
            for s in sizes { levels.append(levels.last! + s) }
        }
        let phase = dice.unit() * 70, roofed = top(length / 2)
        sway = { p in
            let s = simd_dot(p - V3(a.x, p.y, a.y), along)
            var calm = min(1, max(0, min(s, length - s) - 0.5) / 0.5) * min(1, max(0, p.y - low) / 0.3) * min(1, max(0, min(roofed, top(s)) - p.y) / 0.3)
            for o in openings {
                let dx = max(0, max(o.from - s, s - o.to) - 0.5), dy = max(0, max(o.low - 0.1 - p.y, p.y - o.high - 0.2))
                calm *= min(1, max(dx, dy) / 0.35)
            }
            return calm * 0.19 * (outNoise(s * 0.8 + phase, p.y * 0.9) - 0.5)
        }
        defer { sway = nil }
        for k in 1..<levels.count {
            let y0 = levels[k - 1], y1 = levels[k], mid = (y0 + y1) / 2, sv = (y1 - y0) / 2
            var s0: Float = 0, s1 = length
            while s0 < s1 && top(s0) + ragged * (outNoise(s0 * 0.9 + a.x, a.y) - 0.7) < mid { s0 += 0.06 }
            while s1 > s0 && top(s1) + ragged * (outNoise(s1 * 0.9 + a.x, a.y) - 0.7) < mid { s1 -= 0.06 }
            if s1 - s0 < 0.12 { continue }
            var spans: [(Float, Float, Bool, Bool)] = [(s0, s1, s0 < 0.01 && quoins, s1 > length - 0.01 && quoins)]
            for o in openings where mid > o.low && mid < o.high {
                spans = spans.flatMap { s -> [(Float, Float, Bool, Bool)] in
                    if o.to <= s.0 || o.from >= s.1 { return [s] }
                    var out: [(Float, Float, Bool, Bool)] = []
                    if o.from - s.0 > 0.08 { out.append((s.0, o.from, s.2, true)) }
                    if s.1 - o.to > 0.08 { out.append((o.to, s.1, true, s.3)) }
                    return out
                }
            }
            for (from, to, left, right) in spans {
                var x = from, end = to
                let longer = k % 2 == 0
                func corner(_ p: Float, _ w: Float) {
                    let q = simd_quatf(simd_float3x3(columns: (along, V3(0, 1, 0), simd_cross(along, V3(0, 1, 0)))))
                    block(spot(p, mid), V3(w / 2 - 0.004, sv - 0.005, thick / 2 + 0.014), q, tint: 1.0, wear: 0.09)
                    block(spot(p, mid), V3(w / 2 - 0.012, sv, thick / 2 - 0.004), q, skin: mortar ? Skin.mortar : Skin.rock, tint: mortar ? 1 : 0.3, wear: 0, own: false, last: 1)
                }
                let room = to - from
                if left && room > 0.2 { let w = min(room, longer ? dice.span(0.42, 0.56) : dice.span(0.24, 0.32)); corner(from + w / 2, w); x += w }
                if right && to - x > 0.2 { let w = min(to - x, longer ? dice.span(0.24, 0.32) : dice.span(0.42, 0.56)); corner(to - w / 2, w); end -= w }
                let first = parts.count
                while end - x > 0.03 {
                    var w = sv * 2 * (0.8 + 2.4 * pow(dice.unit(), 1.5))
                    if end - x - w < 0.14 { w = end - x }
                    if w > 0.75 { w /= 2 }
                    if sv > 0.085 && dice.unit() < 0.24 {
                        let cut = dice.span(-0.3, 0.3) * sv
                        rubble(spot(x + w / 2, (y0 + mid + cut) / 2), w / 2, (mid + cut - y0) / 2, along, out, thick, mortar: mortar)
                        rubble(spot(x + w / 2, (y1 + mid + cut) / 2), w / 2, (y1 - mid - cut) / 2, along, out, thick, mortar: mortar)
                    } else {
                        rubble(spot(x + w / 2, mid), w / 2, sv, along, out, thick, mortar: mortar)
                    }
                    x += w
                }
                if parts.count > first {
                    let bits = max(1, Int(((to - from) / 1.3).rounded()))
                    for bit in 0..<bits {
                        let f = from + (to - from) * Float(bit) / Float(bits), g = from + (to - from) * Float(bit + 1) / Float(bits)
                        let own = V3(a.x + d.x * (f + g) / 2, mid, a.y + d.y * (f + g) / 2)
                        now = Int32((first..<parts.count).min { simd_distance(turn.inverse.act(parts[$0].centre - at), own) < simd_distance(turn.inverse.act(parts[$1].centre - at), own) }!)
                        for n in [out, -out] {
                            let e0 = spot(f, y0) + n * (thick / 2), e1 = spot(g, y0) + n * (thick / 2), rise = V3(0, y1 - y0, 0)
                            quad(3, Make.stone, (e0, e1, e1 + rise, e0 + rise), n, (V2(f, y0), V2(g, y0), V2(g, y1), V2(f, y1)), Skin.masonry, 1)
                        }
                    }
                    now = Int32((first + parts.count) / 2)
                    if k == levels.count - 1 {
                        for tier in 1...3 { quad(tier, Make.stone, (spot(from, y1) + out * (thick / 2), spot(to, y1) + out * (thick / 2), spot(to, y1) - out * (thick / 2), spot(from, y1) - out * (thick / 2)), V3(0, 1, 0), (V2(from, 0), V2(to, 0), V2(to, thick), V2(from, thick)), Skin.masonry, 0.55) }
                    }
                }
            }
        }
        for o in openings { frame(o, spot, along, out, thick, stone: true) }
    }

    func frame(_ o: OutOpening, _ spot: (Float, Float) -> V3, _ along: V3, _ out: V3, _ thick: Float, stone: Bool) {
        let mid = (o.from + o.to) / 2, wide = o.to - o.from
        let wood = tintWood()
        if stone && o.fill != .none {
            beam(.beam, spot(o.from - 0.2, o.high + 0.09), spot(o.to + 0.2, o.high + 0.09), thick * 0.96, 0.18, tint: wood)
            if o.fill == .window || o.fill == .slit {
                let q = simd_quatf(simd_float3x3(columns: (along, V3(0, 1, 0), simd_cross(along, V3(0, 1, 0)))))
                block(spot(mid, o.low - 0.045) + out * 0.03, V3(wide / 2 + 0.1, 0.045, thick / 2 + 0.03), q, tint: 1.05, wear: 0.05)
            }
        }
        let face = world(spot(mid, 0)), facing = turn.act(out)
        let hold = face - facing * (thick / 2 + 0.45)
        switch o.fill {
        case .none: break
        case .slit:
            posts.append(OutworkPost(building: building, kind: .loophole, place: hold, facing: facing, sill: o.low))
        case .window:
            posts.append(OutworkPost(building: building, kind: .window, place: hold, facing: facing, sill: o.low))
            let inset = out * (thick / 2 - 0.13)
            for s in [o.from + 0.035, o.to - 0.035] { beam(.beam, spot(s, o.low) + inset, spot(s, o.high) + inset, 0.08, 0.07, up: out, tint: wood) }
            for y in [o.low + 0.03, o.high - 0.03] { beam(.beam, spot(o.from, y) + inset, spot(o.to, y) + inset, 0.08, 0.06, tint: wood) }
            for s: Float in [-1, 1] {
                let hinge = spot(mid + s * (wide / 2 - 0.07), (o.low + o.high) / 2) + inset + out * 0.04
                let inner = mid + s * 0.012, outer = mid + s * (wide / 2 - 0.07)
                let half = (o.low + o.high) / 2, gap: Float = 0.055
                let id = leaf(.shutter, spot((inner + s * gap + outer) / 2, half) + inset + out * 0.055, abs(outer - inner) - gap, o.high - o.low - 0.12, along, out, boards: 2, tint: wood)
                leaves.append((id, hinge, s * dice.span(1.9, 2.7)))
                let bar = beam(.loophole, spot(mid + s * (gap / 2 + 0.012), o.low + 0.07) + inset + out * 0.055, spot(mid + s * (gap / 2 + 0.012), o.high - 0.07) + inset + out * 0.055, 0.03, gap, up: along, tint: wood * 0.9)
                slots.append(bar)
            }
            for k in 0..<2 {
                let y = o.low + (o.high - o.low) * (k == 0 ? 0.2 : 0.84), tilt = dice.span(-0.05, 0.05)
                braced.append(beam(.barricade, spot(o.from - 0.18, y - tilt) - out * (thick / 2 + 0.03), spot(o.to + 0.18, y + tilt) - out * (thick / 2 + 0.03), 0.035, 0.17, tint: 1.2))
            }
        case .door:
            posts.append(OutworkPost(building: building, kind: .door, place: hold, facing: facing, sill: o.low))
            let inset = out * (thick / 2 - 0.16)
            for s in [o.from + 0.06, o.to - 0.06] { beam(.post, spot(s, o.low) + inset, spot(s, o.high) + inset, 0.14, 0.12, up: out, tint: wood) }
            let pair = wide > 1.6
            for s: Float in pair ? [-1, 1] : [1] {
                let outer = mid + s * (wide / 2 - 0.13), inner = pair ? mid + s * 0.01 : o.from + 0.13
                let id = leaf(.door, spot((inner + outer) / 2, (o.low + o.high) / 2) + inset + out * 0.02, abs(outer - inner), o.high - o.low - 0.06, along, out, boards: pair ? 6 : 5, tint: wood)
                leaves.append((id, spot(outer, (o.low + o.high) / 2) + inset + out * 0.04, s * (pair ? dice.span(1.2, 1.7) : dice.span(0.5, 1.1))))
            }
            braced.append(beam(.barricade, spot(o.from - 0.12, o.low + 1.05) + inset - out * 0.10, spot(o.to + 0.12, o.low + 1.05) + inset - out * 0.10, 0.10, 0.14, tint: 1.1))
            braced.append(beam(.barricade, spot(mid - 0.2, o.low + 1.3) + inset - out * 0.12, spot(mid - 0.3, o.low + 0.05) - out * (thick / 2 + 1.1), 0.12, 0.12, tint: 1.0))
        }
    }

    func leaf(_ kind: OutworkKind, _ centre: V3, _ wide: Float, _ tall: Float, _ along: V3, _ out: V3, boards: Int, tint: Float) -> Int {
        let q = simd_quatf(simd_float3x3(columns: (along, V3(0, 1, 0), simd_cross(along, V3(0, 1, 0)))))
        let id = part(kind, centre, V3(wide / 2, tall / 2, 0.03), q)
        let step = wide / Float(boards), up = V3(0, 1, 0)
        for k in 0..<boards {
            let c = centre + along * ((Float(k) + 0.5) * step - wide / 2)
            beam(kind, c - up * (tall / 2 - dice.span(0, 0.015)), c + up * (tall / 2), step - 0.006, 0.032, up: out, tint: tint, own: false)
        }
        for y in [-0.34, 0.34] as [Float] {
            beam(kind, centre - along * (wide / 2 - 0.03) + up * (y * tall) - out * 0.03, centre + along * (wide / 2 - 0.03) + up * (y * tall) - out * 0.03, 0.03, 0.11, tint: tint * 0.9, last: 1, own: false)
            beam(kind, centre - along * (wide / 2 - 0.12) + up * (y * tall) + out * 0.021, centre + along * (wide / 2) + up * (y * tall) + out * 0.021, 0.008, 0.045, skin: Skin.iron, last: 1, own: false)
        }
        return id
    }

    func tintWood() -> Float { dice.span(0.86, 1.12) }

    func cladding(_ a: V2, _ b: V2, top: (Float) -> Float, low: Float, thick: Float, openings: [OutOpening]) {
        let length = simd_distance(a, b), d = (b - a) / length
        let along = V3(d.x, 0, d.y), out = V3(d.y, 0, -d.x)
        func spot(_ s: Float, _ y: Float) -> V3 { V3(a.x + d.x * s, y, a.y + d.y * s) }
        var s: Float = 0, k = 0
        while s < length - 0.05 {
            let w = min(length - s, dice.span(0.19, 0.29)), c = s + w / 2
            var runs: [(Float, Float)] = [(low - dice.span(0, 0.05), min(top(s), top(s + w)))]
            for o in openings where c > o.from && c < o.to {
                runs = runs.flatMap { r in [(r.0, min(r.1, o.low)), (max(r.0, o.high), r.1)].filter { $0.1 - $0.0 > 0.12 } }
            }
            for (y0, y1) in runs where y1 - y0 > 0.12 {
                let split = y1 - y0 > 4.4 ? y0 + (y1 - y0) * dice.span(0.45, 0.62) : y1
                for (p, q) in split < y1 ? [(y0, split), (split, y1)] : [(y0, y1)] {
                    beam(.plank, spot(c, p) + out * (thick + (p > y0 ? 0.008 : 0)), spot(c, q) + out * (thick + (p > y0 ? 0.008 : 0)), w - dice.span(0.004, 0.013), 0.028, up: out, tint: dice.span(0.75, 1.2), last: 2)
                    if k % 3 == 0 {
                        for n in [out, -out] { quad(3, Make.wood, (spot(c - 0.36, p) + n * 0.02 + out * thick, spot(c + 0.36, p) + n * 0.02 + out * thick, spot(c + 0.36, q) + n * 0.02 + out * thick, spot(c - 0.36, q) + n * 0.02 + out * thick), n, (V2(c - 0.36, p), V2(c + 0.36, p), V2(c + 0.36, q), V2(c - 0.36, q)), Skin.oak, 1) }
                    }
                }
            }
            s += w
            k += 1
        }
        for o in openings { frame(o, spot, along, out, 0.2, stone: false) }
    }

    enum Cover { case thatch, shake, slate }

    func cover(_ kind: Cover, _ eave: V3, _ along: V3, _ length: Float, _ rise: V3, _ slope: Float, holes: Float = 0) {
        let normal = { () -> V3 in let n = simd_normalize(simd_cross(along, rise)); return n.y < 0 ? -n : n }()
        let q = simd_quatf(simd_float3x3(columns: (along, normal, simd_cross(along, normal))))
        let cell: V2 = kind == .thatch ? V2(1.15, 1.05) : V2(0.92, kind == .slate ? 0.72 : 0.78)
        let nu = max(1, Int((length / cell.x).rounded())), nv = max(1, Int((slope / cell.y).rounded()))
        let du = length / Float(nu), dv = slope / Float(nv), seed = dice.unit() * 80
        for j in 0..<nv {
            for i in 0..<nu {
                let u0 = Float(i) * du, v0 = Float(j) * dv
                let centre = eave + along * (u0 + du / 2) + rise * (v0 + dv / 2)
                if kind == .thatch {
                    let deep: Float = 0.30
                    part(.thatch, centre + normal * (deep / 2), V3(du / 2, deep / 2, dv / 2), q)
                    let tint = 0.92 + 0.16 * outNoise(Float(i) * 0.9 + seed, Float(j))
                    func lift(_ u: Float, _ v: Float) -> Float {
                        let edge = min(1, min(u, length - u) / 0.28 + 0.25), foot = min(1, v / 0.4 + 0.35)
                        let layer = (v / 0.52 - floor(v / 0.52)) * 0.022
                        return deep * (edge * (2 - edge)).squareRoot() * (foot * (2 - foot)).squareRoot() - 0.022 + layer * -1 + 0.10 * (outNoise(u * 0.8 + seed, v * 0.7) - 0.5) + 0.04 * (outNoise(u * 1.9 + seed, v * 1.5) - 0.5) + 0.028 * (outNoise(u * 5 + seed, v * 2.6 + 9) - 0.5)
                    }
                    for tier in 0..<4 {
                        let gx = [9, 5, 3, 2][tier], gy = [8, 4, 2, 2][tier]
                        patch(tier, Make.wood, gx, gy, Skin.thatch, tint, flip: simd_dot(simd_cross(along, rise), normal) < 0) { a, b in
                            let u = u0 + du * Float(a) / Float(gx - 1), v = v0 + dv * Float(b) / Float(gy - 1)
                            let hang: Float = j == 0 && b == 0 ? 0.04 * (outNoise(u * 7, seed) - 0.5) : 0
                            return (eave + along * u + rise * (v + hang) + normal * lift(u, v), V2(u, v))
                        }
                        if tier < 3 {
                            quad(tier, Make.wood, (eave + along * u0 + rise * v0, eave + along * (u0 + du) + rise * v0, eave + along * (u0 + du) + rise * (v0 + dv), eave + along * u0 + rise * (v0 + dv)), -normal, (V2(u0, v0), V2(u0 + du, v0), V2(u0 + du, v0 + dv), V2(u0, v0 + dv)), Skin.thatch, 0.55)
                            for (p, r, n, bare) in [(V2(u0, v0), V2(u0 + du, v0), -rise, j == 0), (V2(u0, v0 + dv), V2(u0 + du, v0 + dv), rise, false), (V2(u0, v0), V2(u0, v0 + dv), -along, i == 0), (V2(u0 + du, v0), V2(u0 + du, v0 + dv), along, i == nu - 1)] {
                                if tier == 2 && !bare { continue }
                                let a = eave + along * p.x + rise * p.y, b = eave + along * r.x + rise * r.y
                                let inset: Float = bare ? 0.012 : 0.13
                                quad(tier, Make.wood, (a, b, b + normal * max(0.02, lift(r.x, r.y) - inset), a + normal * max(0.02, lift(p.x, p.y) - inset)), n, (V2(p.x + p.y, 0), V2(r.x + r.y, 0), V2(r.x + r.y, deep), V2(p.x + p.y, deep)), Skin.thatch, 0.75)
                            }
                        }
                    }
                    if j == 0 || i == 0 || i == nu - 1 {
                        let count = j == 0 ? 60 : 26
                        for _ in 0..<count {
                            let low = j == 0 && (dice.unit() < 0.75 || (i > 0 && i < nu - 1))
                            let u = low ? u0 + du * dice.unit() : i == 0 ? 0 : length, v = low ? 0 : v0 + dv * dice.unit()
                            let root = eave + along * u + rise * (v + 0.05) + normal * (dice.unit() * lift(u, v) * 0.95)
                            let away = low ? -rise : (i == 0 ? -along : along) * 0.6 - rise * 0.6
                            let tip = root + (away + V3(0, -0.35, 0) + dice.ball(0.25)) * dice.span(0.08, 0.2)
                            let side = simd_normalize(simd_cross(tip - root, normal)) * dice.span(0.003, 0.007)
                            let a = vertex(0, Make.wood, root - side, normal, V2(u, 0), Skin.hay, 1.1), b = vertex(0, Make.wood, root + side, normal, V2(u, 0.02), Skin.hay, 1.1), c = vertex(0, Make.wood, tip, normal, V2(u, 0.2), Skin.hay, 0.9)
                            tri(0, Make.wood, a, b, c)
                            tri(0, Make.wood, a, c, b)
                        }
                    }
                } else {
                    let stone = kind == .slate
                    part(stone ? .slate : .shingle, centre + normal * 0.03, V3(du / 2, 0.022, dv / 2), q)
                    let make = stone ? Make.stone : Make.wood, skin = stone ? Skin.slate : Skin.oak
                    let rows = stone ? 4 : 3, step = dv / Float(rows)
                    for r in 0..<rows {
                        let v = v0 + Float(r) * step
                        var u = u0
                        while u < u0 + du - 0.02 {
                            var w = stone ? dice.span(0.18, 0.30) : dice.span(0.10, 0.20)
                            if u0 + du - u - w < 0.08 { w = u0 + du - u }
                            let slip = dice.unit() < 0.03 ? dice.span(0.03, 0.09) : dice.span(-0.008, 0.012), tilt = dice.span(-0.006, 0.006)
                            let thick: Float = stone ? dice.span(0.009, 0.017) : dice.span(0.014, 0.024)
                            let a = eave + along * (u + 0.003) + rise * (v - slip - 0.03 + tilt), b = eave + along * (u + w - 0.003) + rise * (v - slip - 0.03 - tilt)
                            let up = rise * (step + 0.05), foot = normal * (0.030 + thick + dice.span(0, 0.006)), head = normal * 0.022
                            let shade = dice.span(0.72, 1.25), mark = stone ? V2(dice.unit(), dice.unit()) * 1.5 : V2(0.2313 + 0.2227 * floor(dice.unit() * 8) - w / 2, dice.unit() * 2)
                            let marks = (mark, mark + V2(w, 0), mark + V2(w, step), mark + V2(0, step))
                            quad(0, make, (a + foot, b + foot, b + up + head, a + up + head), normal, marks, stone ? Skin.rock : skin, stone ? shade * 0.55 : shade)
                            quad(0, make, (a + foot, b + foot, b + normal * 0.012, a + normal * 0.012), -rise, marks, stone ? Skin.rock : skin, shade * 0.5)
                            quad(0, make, (b + foot, b + up + head, b + up, b), along, marks, stone ? Skin.rock : skin, shade * 0.4)
                            quad(0, make, (a + foot, a + up + head, a + up, a), -along, marks, stone ? Skin.rock : skin, shade * 0.4)
                            u += w
                        }
                    }
                    let c0 = eave + along * u0 + rise * v0, c1 = c0 + along * du, up = rise * dv
                    let marks = (V2(u0, v0), V2(u0 + du, v0), V2(u0 + du, v0 + dv), V2(u0, v0 + dv))
                    for r in 0..<rows {
                        let foot = rise * (dv * Float(r) / Float(rows) - 0.02), head = rise * (dv * Float(r + 1) / Float(rows) + 0.02)
                        let cuts = 3, shift = dice.span(0, 0.3)
                        for k in 0...cuts {
                            let f = max(0, (Float(k) - shift) / Float(cuts)) * du, g = min(1, (Float(k + 1) - shift) / Float(cuts)) * du
                            if g - f < 0.02 { continue }
                            let p = c0 + along * f, q = c0 + along * g, at = V2(dice.unit() * 2, dice.unit() * 2), shade = dice.span(0.74, 1.2)
                            quad(1, make, (p + foot + normal * 0.056, q + foot + normal * 0.056, q + head + normal * 0.026, p + head + normal * 0.026), normal, (at, at + V2(g - f, 0), at + V2(g - f, dv / Float(rows)), at + V2(0, dv / Float(rows))), skin, shade)
                            quad(1, make, (p + foot + normal * 0.056, q + foot + normal * 0.056, q + foot + normal * 0.015, p + foot + normal * 0.015), -rise, (at, at + V2(g - f, 0), at + V2(g - f, 0.04), at + V2(0, 0.04)), skin, shade * 0.4)
                        }
                    }
                    for tier in 2..<4 {
                        quad(tier, make, (c0 + normal * 0.04, c1 + normal * 0.04, c1 + up + normal * 0.04, c0 + up + normal * 0.04), normal, marks, skin, 1)
                    }
                    let kept = dry
                    dry = true
                    for tier in 0..<3 { quad(tier, Make.wood, (c0, c1, c1 + up, c0 + up), -normal, marks, Skin.oak, 0.9) }
                    dry = kept
                }
            }
        }
    }

    func roof(_ x0: Float, _ x1: Float, depth: Float, eave: Float, ridge: Float, trusses: [Float], cover kind: Cover, over: Float = 0.45, verge: Float = 0.3, gauge: Float = 0.5, heavy: Float = 0.2, tie: Bool = true) {
        let hz = depth / 2, tall = ridge - eave, run = (hz * hz + tall * tall).squareRoot()
        dry = true
        for s: Float in [-1, 1] { beam(.beam, V3(x0, eave - 0.09, s * (hz - 0.12)), V3(x1, eave - 0.09, s * (hz - 0.12)), 0.2, 0.18) }
        for x in trusses {
            if tie { beam(.beam, V3(x, eave + 0.02, -hz + 0.05), V3(x, eave + 0.02, hz - 0.05), heavy, heavy * 1.15) }
            for s: Float in [-1, 1] {
                beam(.rafter, V3(x, eave + 0.06, s * (hz - 0.1)), V3(x, ridge - 0.22, s * 0.05), heavy * 0.8, heavy)
            }
            let t: Float = 0.52
            beam(.beam, V3(x, eave + tall * t, -hz * (1 - t) + 0.1), V3(x, eave + tall * t, hz * (1 - t) - 0.1), heavy * 0.7, heavy * 0.85)
            if tie && tall > 1.6 {
                beam(.post, V3(x, eave + 0.1, 0), V3(x, eave + tall * t, 0), heavy * 0.75, heavy * 0.75, up: V3(1, 0, 0))
                for s: Float in [-1, 1] { beam(.brace, V3(x, eave + 0.35, s * 0.05), V3(x, eave + tall * 0.36, s * hz * 0.52), heavy * 0.5, heavy * 0.6) }
            }
        }
        let rise = { (s: Float) -> V3 in V3(0, tall, -s * hz) / run }
        for s: Float in [-1, 1] {
            let up = rise(s), normal = V3(0, hz, s * tall) / run
            for t: Float in run > 3.6 ? [0.34, 0.68] : [0.5] {
                let p = V3(0, eave, s * hz) + up * (run * t) - normal * 0.1
                var from = x0 - verge * 0.6
                while from < x1 {
                    let to = min(x1 + verge * 0.6, from + max(2.4, (x1 - x0) / Float(max(1, trusses.count - 1))))
                    beam(.purlin, V3(from, p.y, p.z), V3(to, p.y, p.z), heavy * 0.62, heavy * 0.72, up: normal)
                    from = to
                    if x1 + verge * 0.6 - from < 0.3 { break }
                }
            }
            let count = max(2, Int(((x1 - x0) / gauge).rounded()))
            for k in 0...count {
                let x = x0 + (x1 - x0) * Float(k) / Float(count) + dice.span(-0.03, 0.03)
                tube(.rafter, V3(x, eave, s * hz) - up * (over * 0.85) + normal * 0.0, V3(x, ridge, 0) - up * 0.04, 0.052, 0.042, tint: 0.95, sides: 7, bend: 0.006)
            }
            dry = false
            if kind != .thatch {
                for x in [x0 - verge + 0.03, x1 + verge - 0.03] { beam(.plank, V3(x, eave, s * hz) - up * (over * 0.96) - normal * 0.04, V3(x, ridge, 0) - normal * 0.04, 0.035, 0.2, up: normal, last: 2) }
            }
            cover(kind, V3(x0 - verge, eave, s * hz) - up * over + normal * 0.065, V3(1, 0, 0), x1 - x0 + 2 * verge, up, run + over)
            dry = true
        }
        beam(.purlin, V3(x0 - verge * 0.8, ridge - 0.1, 0), V3(x1 + verge * 0.8, ridge - 0.1, 0), 0.1, 0.17)
        dry = false
        let span = x1 - x0 + 2 * verge, n = max(2, Int((span / 1.15).rounded()))
        for k in 0..<n {
            let a = x0 - verge + span * Float(k) / Float(n), b = x0 - verge + span * Float(k + 1) / Float(n)
            if kind == .thatch {
                part(.thatch, V3((a + b) / 2, ridge + 0.32, 0), V3((b - a) / 2, 0.16, 0.45))
                let slant = tall / hz
                for tier in 0..<4 {
                    let gx = [7, 4, 2, 2][tier], gy = [13, 7, 5, 3][tier]
                    patch(tier, Make.wood, gx, gy, Skin.thatch, 1.12, flip: true) { i, j in
                        let x = a + (b - a) * Float(i) / Float(gx - 1), t = Float(j) / Float(gy - 1) * 2 - 1
                        let z = t * 0.62, scallop = 0.06 * abs(sin((x - x0) * 2.7)) * outStep(0.75, 1, abs(t))
                        let y = ridge + 0.47 - slant * (z * z + 0.03).squareRoot() * 1.0 + 0.03 * (outNoise(x * 3, z * 4) - 0.5) + scallop + (abs(t) > 0.97 ? -0.05 : 0)
                        return (V3(x, y, z), V2(x, z))
                    }
                }
                for s: Float in [-1, 1] {
                    for z in [Float(0.22), 0.5] {
                        let y = ridge + 0.485 - slant * (z * z + 0.03).squareRoot()
                        tube(.thatch, V3(a, y + 0.012, s * z), V3(b, y + 0.012, s * z), 0.009, 0.009, tint: 0.9, sides: 5, last: 0, cut: false, own: false)
                    }
                    let y0 = ridge + 0.49 - slant * Float(0.22 * 0.22 + 0.03).squareRoot(), y1 = ridge + 0.49 - slant * Float(0.5 * 0.5 + 0.03).squareRoot()
                    for i in 0..<4 {
                        let xa = a + (b - a) * Float(i) / 4, xb = a + (b - a) * Float(i + 1) / 4
                        tube(.thatch, V3(xa, i % 2 == 0 ? y0 : y1, s * (i % 2 == 0 ? 0.22 : 0.5)), V3(xb, i % 2 == 0 ? y1 : y0, s * (i % 2 == 0 ? 0.5 : 0.22)), 0.008, 0.008, tint: 0.85, sides: 4, last: 0, cut: false, own: false)
                    }
                }
            } else {
                let stone = kind == .slate
                let id = part(stone ? .slate : .shingle, V3((a + b) / 2, ridge + 0.05, 0), V3((b - a) / 2, 0.05, 0.16))
                _ = id
                for s: Float in [-1, 1] {
                    let up = rise(s), c = V3((a + b) / 2, ridge + 0.09, 0) - up * 0.12
                    if stone { block(c, V3((b - a) / 2 - 0.004, 0.014, 0.15), OutForge.frame(V3(1, 0, 0), V3(0, hz, s * tall) / run), tint: 0.62, wear: 0.06, own: false) }
                    else { beam(.shingle, V3(a, c.y, c.z), V3(b - 0.004, c.y, c.z), 0.26, 0.025, up: V3(0, hz, s * tall) / run, tint: 0.95, own: false) }
                }
            }
        }
    }
}

private extension OutForge {
    static func gable(_ depth: Float, _ eave: Float, _ ridge: Float) -> (Float) -> Float {
        { s in ridge - 0.12 - abs(s - depth / 2) * (ridge - eave) / (depth / 2) }
    }

    func strewn(_ hx: Float, _ hz: Float, _ density: Float, gaps: [(V2, Float)]) {
        let round = 4 * (hx + hz)
        for _ in 0..<Int(round * density) {
            var s = dice.unit() * round
            let off = 0.02 + 0.75 * pow(dice.unit(), 2.6)
            var p = V2.zero
            if s < 2 * hx { p = V2(s - hx, hz + off) } else {
                s -= 2 * hx
                if s < 2 * hx { p = V2(s - hx, -hz - off) } else {
                    s -= 2 * hx
                    p = s < 2 * hz ? V2(hx + off, s - hz) : V2(-hx - off, s - 3 * hz)
                }
            }
            if outNoise(p.x * 0.7 + 31, p.y * 0.7) < 0.36 || gaps.contains(where: { simd_distance($0.0, p) < $0.1 }) { continue }
            let size = 0.065 + 0.10 * pow(dice.unit(), 2.5)
            let h = V3(size * dice.span(0.8, 1.5), size * dice.span(0.45, 0.8), size * dice.span(0.7, 1.1))
            block(V3(p.x, ground(p.x, p.y) + h.y * dice.span(-0.35, 0.35), p.y), h, simd_quatf(angle: dice.unit() * 6, axis: simd_normalize(V3(dice.span(-0.25, 0.25), 1, dice.span(-0.25, 0.25)))), tint: 0.82, wear: 0.24, last: 2)
        }
    }

    func rails(_ a: V2, _ b: V2, _ tall: Float = 1.15) {
        let n = max(1, Int((simd_distance(a, b) / 2.1).rounded()))
        var tops: [V3] = []
        for k in 0...n {
            let p = a + (b - a) * (Float(k) / Float(n)) + V2(dice.span(-0.06, 0.06), dice.span(-0.06, 0.06)), g = ground(p.x, p.y)
            let lean = V3(dice.span(-0.07, 0.07), 0, dice.span(-0.07, 0.07)), top = V3(p.x, g + tall * dice.span(0.95, 1.1), p.y) + lean
            tube(.post, V3(p.x, g - 0.35, p.y), top, 0.075, 0.062, skin: Skin.bark, tint: 0.9, sides: 9)
            tops.append(V3(p.x, g, p.y))
        }
        for k in 1...n {
            for (row, y) in [Float(0.42), 0.78, 1.06].enumerated() {
                if dice.unit() < 0.10 {
                    let d = tops[k] - tops[k - 1], u = tops[k - 1] + d * 0.1 + V3(0, y, 0), v = tops[k - 1] + d * 0.9
                    tube(.brace, u, V3(v.x, ground(v.x, v.z) + 0.05, v.z), 0.045, 0.036, skin: Skin.bark, sides: 7, last: 2)
                    continue
                }
                let d = simd_normalize(tops[k] - tops[k - 1]), side = V3(-d.z, 0, d.x) * (row % 2 == 0 ? 0.09 : -0.09)
                tube(.brace, tops[k - 1] - d * 0.16 + side + V3(0, y + dice.span(-0.05, 0.05), 0), tops[k] + d * 0.16 + side + V3(0, y + dice.span(-0.05, 0.05), 0), 0.048, 0.038, skin: dice.unit() < 0.6 ? Skin.bark : Skin.oak, sides: 7, last: 2, bend: 0.018)
            }
        }
    }

    func midden(_ c: V2, _ size: Float) {
        let g = ground(c.x, c.y)
        heap(.fixed, V3(c.x, g - 0.10, c.y), V3(size, 0.38, size * 0.78), skin: Skin.mud, make: Make.earth, tint: 0.75, straws: 0)
        heap(.hay, V3(c.x + size * 0.2, g - 0.02, c.y - size * 0.1), V3(size * 0.6, 0.34, size * 0.5), tint: 0.42, straws: 60)
        for _ in 0..<9 { let a = dice.unit() * 6.28, q = size * dice.span(0.5, 1.4), x = c.x + cos(a) * q, z = c.y + sin(a) * q; block(V3(x, ground(x, z) + 0.01, z), V3(0.05, 0.03, 0.04) * dice.span(0.6, 1.6), simd_quatf(angle: a, axis: V3(0, 1, 0)), wear: 0.25, last: 1) }
    }

    func settle(_ kind: Int) {
        dry = false
        switch kind {
        case 0:
            strewn(8.95, 4.45, 3.4, gaps: [(V2(0, 4.6), 1.9), (V2(0, -4.6), 1.4)])
            for x: Float in [-1, 1] { for z: Float in [-1, 1] { block(V3(x * 8.68, ground(x * 8.9, z * 4.4) - 0.04, z * 4.18), V3(0.42, 0.22, 0.34), simd_quatf(angle: x * z * 0.12, axis: V3(0, 1, 0)), tint: 0.85, wear: 0.14) } }
            rails(V2(-9.4, 4.8), V2(-9.9, 11.0))
            midden(V2(-11.6, 6.8), 1.3)
        case 1, 4:
            let hx: Float = kind == 1 ? 4.35 : 2.85, hz: Float = kind == 1 ? 2.85 : 2.35
            strewn(hx, hz, 3.2, gaps: [(V2(kind == 1 ? 0.16 : -0.08, hz + 0.3), 0.9)])
            for x: Float in [-1, 1] { for z: Float in [-1, 1] { block(V3(x * (hx - 0.2), ground(x * hx, z * hz) - 0.05, z * (hz - 0.2)), V3(0.36, 0.2, 0.32), simd_quatf(angle: x * z * 0.2, axis: V3(0, 1, 0)), tint: 0.85, wear: 0.16) } }
            if kind == 1 { midden(V2(3.0, -4.9), 0.85); rails(V2(-5.6, -3.6), V2(1.2, -6.2)) }
        case 2: strewn(4.95, 3.95, 3.0, gaps: [(V2(-0.1, 4.2), 1.1), (V2(-5, 0.1), 0.9)])
        case 3:
            strewn(5.95, 3.45, 3.0, gaps: [(V2(0, 3.7), 0.9), (V2(1.475, -3.7), 0.8)])
            midden(V2(3.6, -5.6), 1.1)
            rails(V2(6.5, -1.2), V2(12.6, -1.9))
        case 5: strewn(6.9, 4.9, 2.4, gaps: [(V2(-2.6, 4.7), 1.5)])
        case 6: strewn(4.95, 3.45, 2.8, gaps: [(V2(0, 3.8), 1.0), (V2(5.6, 3.5), 1.2)])
        default: strewn(2.45, 1.95, 4.5, gaps: [(V2(0.5, 2.1), 0.6)])
        }
    }

    func footing(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) -> Float {
        var low: Float = 0
        for i in 0...4 { for j in 0...4 { low = min(low, ground(x0 + (x1 - x0) * Float(i) / 4, z0 + (z1 - z0) * Float(j) / 4)) } }
        return max(-1.8, low) - 0.25
    }

    func heap(_ kind: OutworkKind, _ c: V3, _ size: V3, skin: Float = Skin.hay, make: Int = Make.wood, tint: Float = 1, straws: Int = 24) {
        part(kind, c + V3(0, size.y * 0.42, 0), V3(size.x * 0.8, size.y * 0.45, size.z * 0.8), fill: 0.6)
        let seed = dice.unit() * 90
        for tier in 0..<4 {
            let gx = [15, 9, 6, 5][tier], gy = [8, 5, 4, 3][tier]
            patch(tier, make, gx, gy, skin, tint, flip: true) { i, j in
                let g = Float(i) / Float(gx - 1) * 2 * .pi, t = Float(j) / Float(gy - 1), r = sin(t * .pi / 2)
                let rough = 1 + 0.35 * (outNoise(cos(g) * 1.7 + seed, sin(g) * 1.7 + t * 2) - 0.5) + 0.12 * (outNoise(cos(g) * 6 + seed, sin(g) * 6 + t * 7) - 0.5)
                return (c + V3(cos(g) * r * size.x * rough, cos(t * .pi / 2) * size.y * (0.85 + 0.15 * rough), sin(g) * r * size.z * rough), V2(cos(g) * r * size.x + seed, sin(g) * r * size.z - t * size.y))
            }
        }
        for _ in 0..<straws {
            let g = dice.unit() * 2 * .pi, t = dice.unit(), r = sin(t * .pi / 2)
            let p = c + V3(cos(g) * r * size.x, cos(t * .pi / 2) * size.y * 0.95, sin(g) * r * size.z)
            let tip = p + (V3(cos(g), dice.span(-0.3, 0.5), sin(g)) + dice.ball(0.7)) * dice.span(0.1, 0.24), side = V3(-sin(g), 0, cos(g)) * 0.004
            let a = vertex(0, make, p - side, V3(0, 1, 0), .zero, skin, 1.2), b = vertex(0, make, p + side, V3(0, 1, 0), V2(0.02, 0), skin, 1.2), d = vertex(0, make, tip, V3(0, 1, 0), V2(0, 0.2), skin, 1.1)
            tri(0, make, a, b, d)
            tri(0, make, a, d, b)
        }
    }

    func boards(_ a: V3, _ b: V3, _ toward: V3, _ wide: Float, step: Float = 0.26, kind: OutworkKind = .floor, gaps: Float = 0) {
        let n = max(1, Int((wide / step).rounded())), w = wide / Float(n)
        for k in 0..<n where dice.unit() >= gaps {
            let o = toward * (w * (Float(k) + 0.5))
            beam(kind, a + o, b + o, w - 0.008, 0.035, tint: dice.span(0.85, 1.12), last: 2)
        }
    }

    func ladder(_ a: V3, _ b: V3, _ side: V3) {
        part(.tool, (a + b) / 2, V3(simd_distance(a, b) / 2, 0.24, 0.05), OutForge.frame(simd_normalize(b - a), side), fill: 0.2)
        for s: Float in [-0.21, 0.21] { tube(.tool, a + side * s, b + side * s, 0.03, 0.025, sides: 7, last: 2, own: false) }
        let n = Int(simd_distance(a, b) / 0.29)
        for k in 1..<max(2, n) { let p = a + (b - a) * (Float(k) / Float(n)); tube(.tool, p - side * 0.23, p + side * 0.23, 0.016, 0.016, sides: 6, last: 1, own: false) }
    }

    func fork(_ foot: V3, _ head: V3) {
        let id = tube(.tool, foot, head, 0.017, 0.015, tint: 1.2, sides: 7, last: 1)
        _ = id
        let d = simd_normalize(head - foot), s = simd_normalize(simd_cross(d, V3(0.3, 0, 1)))
        for k: Float in [-1, 0, 1] { tube(.tool, head + s * (k * 0.05), head + d * 0.24 + s * (k * 0.09), 0.006, 0.003, skin: Skin.iron, sides: 5, last: 0, own: false) }
    }

    func cask(_ c: V3, _ r: Float, _ tall: Float) {
        part(.tool, c + V3(0, tall / 2, 0), V3(r, tall / 2, r), fill: 0.6)
        for tier in 0..<3 {
            let gx = [17, 11, 7][tier], gy = [6, 4, 2][tier]
            patch(tier, Make.wood, gx, gy, Skin.oak, 1.05, flip: true) { i, j in
                let g = Float(i) / Float(gx - 1) * 2 * .pi, t = 1 - Float(j) / Float(gy - 1), bulge = r * (0.86 + 0.14 * sin(t * .pi))
                return (c + V3(cos(g) * bulge, t * tall, sin(g) * bulge), V2(Float(i) / Float(gx - 1) * 1.78 + 0.12, t * tall))
            }
            let top = c + V3(0, tall - 0.03, 0), hub = vertex(tier, Make.wood, top, V3(0, 1, 0), V2(0.23, 0), Skin.oak, 0.8)
            let rim = (0..<gx).map { i -> UInt32 in let g = Float(i) / Float(gx - 1) * 2 * .pi; return vertex(tier, Make.wood, top + V3(cos(g), 0, sin(g)) * (r * 0.86), V3(0, 1, 0), V2(0.23 + cos(g) * 0.09, sin(g) * r), Skin.oak, 0.8) }
            for i in 1..<gx { tri(tier, Make.wood, hub, rim[i], rim[i - 1]) }
        }
        for t: Float in [0.12, 0.3, 0.7, 0.88] {
            let bulge = r * (0.86 + 0.14 * sin(t * .pi)) + 0.004
            patch(0, Make.wood, 17, 2, Skin.iron, 1, flip: true) { i, j in
                let g = Float(i) / 16 * 2 * .pi
                return (c + V3(cos(g) * bulge, t * tall + (j == 0 ? 0.02 : -0.02), sin(g) * bulge), V2(Float(i) * 0.1, Float(j) * 0.04))
            }
        }
    }

    func sack(_ c: V3, _ yaw: Float) {
        let q = simd_quatf(angle: yaw, axis: V3(0, 1, 0))
        part(.tool, c + V3(0, 0.17, 0), V3(0.36, 0.17, 0.24), q, fill: 0.7)
        let seed = dice.unit() * 40
        for tier in 0..<3 {
            let gx = [13, 9, 6][tier], gy = [9, 6, 4][tier]
            patch(tier, Make.wood, gx, gy, Skin.rope, 1.3, flip: true) { i, j in
                let g = Float(i) / Float(gx - 1) * 2 * .pi, t = Float(j) / Float(gy - 1) * .pi
                let n = V3(cos(g) * sin(t), cos(t), sin(g) * sin(t)), f = simd_sign(n) * V3(pow(abs(n.x), 0.6), pow(abs(n.y), 0.8), pow(abs(n.z), 0.6))
                let s = 1 + 0.14 * (outNoise(n.x * 3 + seed, n.z * 3 + n.y) - 0.5)
                return (c + V3(0, 0.17, 0) + q.act(f * V3(0.36, 0.17, 0.24) * s), V2(g * 0.3, t * 0.2))
            }
        }
    }

    func table(_ c: V3, _ long: Float, _ yaw: Float) {
        let q = simd_quatf(angle: yaw, axis: V3(0, 1, 0)), x = q.act(V3(1, 0, 0)), z = q.act(V3(0, 0, 1)), up = V3(0, 1, 0)
        part(.tool, c + up * 0.4, V3(long / 2, 0.4, 0.4), q, fill: 0.15)
        for k in 0..<3 { let o = z * (Float(k) - 1) * 0.25; beam(.tool, c + up * 0.76 + o - x * (long / 2), c + up * 0.76 + o + x * (long / 2), 0.245, 0.04, last: 2, own: false) }
        for s: Float in [-1, 1] { for t: Float in [-1, 1] { beam(.tool, c + x * (s * (long / 2 - 0.15)) + z * (t * 0.28), c + x * (s * (long / 2 - 0.15)) + z * (t * 0.28) + up * 0.74, 0.07, 0.07, up: x, last: 1, own: false) } }
        for t: Float in [-1, 1] {
            let o = z * (t * 0.72)
            part(.tool, c + up * 0.23 + o, V3(long / 2 - 0.1, 0.23, 0.12), q, fill: 0.25)
            beam(.tool, c + up * 0.43 + o - x * (long / 2 - 0.1), c + up * 0.43 + o + x * (long / 2 - 0.1), 0.24, 0.045, last: 1, own: false)
            for s: Float in [-1, 1] { beam(.tool, c + o + x * (s * (long / 2 - 0.3)), c + o + x * (s * (long / 2 - 0.3)) + up * 0.41, 0.2, 0.05, up: x, last: 0, own: false) }
        }
    }

    func stack(_ c: V3, _ yaw: Float, _ long: Float, _ rows: Int, length: Float = 0.42, thick: Float = 0.07) {
        let q = simd_quatf(angle: yaw, axis: V3(0, 1, 0)), x = q.act(V3(1, 0, 0)), z = q.act(V3(0, 0, 1))
        part(.tool, c + V3(0, Float(rows) * thick * 0.9, 0), V3(long / 2, Float(rows) * thick * 0.9, length / 2), q, fill: 0.7)
        for j in 0..<rows {
            var u = -long / 2 + Float(j) * thick * 0.35
            while u < long / 2 - Float(j) * thick * 0.35 {
                let r = thick * dice.span(0.7, 1.15)
                let p = c + x * (u + r) + V3(0, thick + Float(j) * thick * 1.72, 0) + z * dice.span(-0.05, 0.05)
                tube(.tool, p - z * (length / 2), p + z * (length / 2), r, r * 0.95, skin: dice.unit() < 0.7 ? Skin.bark : Skin.oak, sides: 7, last: 2, own: false)
                u += r * 2.02
            }
        }
    }

    func chimney(_ c: V3, _ low: Float, _ top: Float, _ wide: Float = 1.15, _ deep: Float = 0.8) {
        let hw = wide / 2, hd = deep / 2
        let corners = [V2(c.x + hw, c.z + hd), V2(c.x - hw, c.z + hd), V2(c.x - hw, c.z - hd), V2(c.x + hw, c.z - hd)]
        _ = corners
        var y = low, k = 0
        while y < top {
            let h = min(top - y, dice.span(0.19, 0.27)), flip = k % 2 == 0
            for s: Float in [-1, 1] {
                block(V3(c.x + (flip ? 0 : s * (hw - 0.13)), y + h / 2, c.z + (flip ? s * (hd - 0.13) : 0)), flip ? V3(hw, h / 2 - 0.005, 0.13) : V3(0.13, h / 2 - 0.005, hd), wear: 0.07)
                block(V3(c.x + (flip ? s * (hw - 0.13) : 0), y + h / 2, c.z + (flip ? 0 : s * (hd - 0.13))), flip ? V3(0.13, h / 2 - 0.005, max(0.05, hd - 0.26)) : V3(max(0.05, hw - 0.26), h / 2 - 0.005, 0.13), wear: 0.07)
            }
            y += h
            k += 1
        }
        block(V3(c.x, top + 0.05, c.z), V3(hw + 0.07, 0.05, hd + 0.07), tint: 0.9, wear: 0.05)
        for s: Float in [-1, 1] { block(V3(c.x + s * (hw - 0.1), top + 0.2, c.z), V3(0.07, 0.1, hd - 0.06), wear: 0.08) }
        block(V3(c.x, top + 0.335, c.z), V3(hw, 0.035, hd), tint: 0.8, wear: 0.06)
    }

    func hearth(_ c: V3, _ toward: V3) {
        let side = simd_cross(V3(0, 1, 0), toward)
        let q = OutForge.frame(side, V3(0, 1, 0))
        block(c + V3(0, 0.08, 0) + toward * 0.35, V3(0.95, 0.08, 0.6), q, tint: 0.7, wear: 0.05)
        for s: Float in [-1, 1] { for k in 0..<5 { block(c + side * (s * 0.75) + V3(0, 0.28 + Float(k) * 0.24, 0) + toward * 0.15, V3(0.16, 0.117, 0.4), q, tint: 0.6, wear: 0.07) } }
        beam(.beam, c + side * -1.05 + V3(0, 1.5, 0) + toward * 0.2, c + side * 1.05 + V3(0, 1.5, 0) + toward * 0.2, 0.36, 0.24, tint: 0.7)
        stack(c + V3(0, 0.15, 0) + toward * 0.15, atan2(-side.z, side.x), 0.5, 2, length: 0.4, thick: 0.05)
    }

    func bunk(_ c: V3, _ yaw: Float) {
        let q = simd_quatf(angle: yaw, axis: V3(0, 1, 0)), x = q.act(V3(1, 0, 0)), z = q.act(V3(0, 0, 1)), up = V3(0, 1, 0)
        part(.tool, c + up * 0.25, V3(1, 0.25, 0.42), q, fill: 0.3)
        for t: Float in [-1, 1] { beam(.tool, c - x + z * (t * 0.4) + up * 0.36, c + x + z * (t * 0.4) + up * 0.36, 0.05, 0.16, last: 2, own: false) }
        for s: Float in [-1, 1] { for t: Float in [-1, 1] { beam(.tool, c + x * (s * 0.98) + z * (t * 0.4), c + x * (s * 0.98) + z * (t * 0.4) + up * 0.62, 0.08, 0.08, up: x, last: 1, own: false) } }
        let kept = merged
        merged = Int(now)
        heap(.hay, c + up * 0.32, V3(0.9, 0.17, 0.36), straws: 10)
        merged = kept
    }

    func barn() {
        let hx: Float = 8.7, hz: Float = 4.2, foot: Float = 0.55, eave: Float = 3.8, ridge: Float = 8.7
        let low = footing(-9, 9, -4.5, 4.5)
        let front = OutOpening(from: hx - 1.65, to: hx + 1.65, low: 0.02, high: 3.3, fill: .door)
        let rear = OutOpening(from: hx - 1.1, to: hx + 1.1, low: 0.02, high: 2.4, fill: .door)
        func bare(_ o: OutOpening) -> OutOpening { var o = o; o.fill = .none; o.low = -0.02; o.high = 9; return o }
        wall(V2(hx + 0.12, hz), V2(-hx - 0.12, hz), top: { _ in foot }, low: low, thick: 0.46, openings: [bare(OutOpening(from: front.from + 0.12, to: front.to + 0.12, low: 0, high: 9, fill: .none))])
        wall(V2(-hx - 0.12, -hz), V2(hx + 0.12, -hz), top: { _ in foot }, low: low, thick: 0.46, openings: [bare(OutOpening(from: rear.from + 0.12, to: rear.to + 0.12, low: 0, high: 9, fill: .none))])
        wall(V2(-hx, hz - 0.23), V2(-hx, -hz + 0.23), top: { _ in foot }, low: low, thick: 0.46, quoins: false)
        wall(V2(hx, -hz + 0.23), V2(hx, hz - 0.23), top: { _ in foot }, low: low, thick: 0.46, quoins: false)
        let xs = (0..<6).map { -hx + 2 * hx * Float($0) / 5 }
        for s: Float in [-1, 1] {
            let gap: Float = s > 0 ? 1.65 : 1.1
            for (a, b) in [(-hx - 0.1, -gap), (gap, hx + 0.1)] { beam(.sill, V3(a, foot + 0.12, s * hz), V3(b, foot + 0.12, s * hz), 0.24, 0.24) }
            for (a, b) in [(-hx, -gap), (gap, hx)] { beam(.beam, V3(a, 2.25, s * hz), V3(b, 2.25, s * hz), 0.13, 0.16) }
            for g in [-gap - 0.12, gap + 0.12] where s > 0 || abs(g) < 1.3 { beam(.post, V3(g, foot + 0.24, s * hz), V3(g, eave - 0.18, s * hz), 0.2, 0.2, up: V3(1, 0, 0)) }
            beam(.beam, V3(-gap - 0.12, s > 0 ? 3.42 : 2.52, s * hz), V3(gap + 0.12, s > 0 ? 3.42 : 2.52, s * hz), 0.2, 0.2)
            for (i, x) in xs.enumerated() {
                beam(.post, V3(x, foot + 0.24, s * hz), V3(x, eave - 0.18, s * hz), 0.25, 0.25, up: V3(1, 0, 0))
                if i > 0 && i < 5 {
                    let inner: Float = 1.9
                    block(V3(x, 0.1, s * inner), V3(0.24, 0.16, 0.24), tint: 0.9)
                    beam(.post, V3(x, 0.26, s * inner), V3(x, eave - 0.08, s * inner), 0.24, 0.24, up: V3(1, 0, 0))
                    beam(.brace, V3(x, 2.5, s * inner), V3(x, eave - 0.05, s * (inner - 1.05)), 0.12, 0.16)
                    beam(.brace, V3(x, 2.5, s * inner), V3(x, eave - 0.05, s * (inner + 1.05)), 0.12, 0.16)
                }
                for d: Float in [-1, 1] where abs(x + d * 1.2) < hx && abs(x + d * 0.6) > gap + 0.4 { beam(.brace, V3(x, 2.5, s * hz), V3(x + d * 1.15, eave - 0.2, s * hz), 0.1, 0.15) }
            }
        }
        for s: Float in [-1, 1] {
            beam(.sill, V3(s * hx, foot + 0.12, -hz + 0.12), V3(s * hx, foot + 0.12, hz - 0.12), 0.24, 0.24)
            beam(.beam, V3(s * hx, 2.25, -hz), V3(s * hx, 2.25, hz), 0.13, 0.16)
            for z: Float in [-1.6, 1.6] { beam(.post, V3(s * hx, foot + 0.24, z), V3(s * hx, eave - 0.1, z), 0.2, 0.2, up: V3(1, 0, 0)) }
        }
        roof(-hx, hx, depth: 2 * hz, eave: eave, ridge: ridge, trusses: xs, cover: .thatch, over: 0.55, verge: 0.4, gauge: 0.58, heavy: 0.24)
        func slits(_ at: [Float]) -> [OutOpening] { at.map { OutOpening(from: $0 - 0.09, to: $0 + 0.09, low: 1.25, high: 2.05, fill: .slit) } }
        let top: (Float) -> Float = { _ in eave - 0.02 }
        cladding(V2(hx + 0.14, hz), V2(-hx - 0.14, hz), top: top, low: foot, thick: 0.14, openings: [OutOpening(from: front.from + 0.14, to: front.to + 0.14, low: 0.02, high: 3.3, fill: .door)] + slits([1.7, 3.6, 5.6, 12.2, 14.2, 16.1]))
        cladding(V2(-hx - 0.14, -hz), V2(hx + 0.14, -hz), top: top, low: foot, thick: 0.14, openings: [OutOpening(from: rear.from + 0.14, to: rear.to + 0.14, low: 0.02, high: 2.4, fill: .door)] + slits([1.7, 3.6, 5.6, 12.2, 14.2, 16.1]))
        let pitch = OutForge.gable(2 * hz + 0.28, eave, ridge)
        cladding(V2(-hx, hz + 0.14), V2(-hx, -hz - 0.14), top: pitch, low: foot, thick: 0.14, openings: slits([1.9, 4.3, 6.7]))
        cladding(V2(hx, -hz - 0.14), V2(hx, hz + 0.14), top: pitch, low: foot, thick: 0.14, openings: slits([1.9, 6.7]) + [OutOpening(from: 3.7, to: 5.0, low: 4.1, high: 5.4, fill: .window)])
        dry = true
        boards(V3(-1.7, 0.05, -hz + 0.3), V3(-1.7, 0.05, hz - 0.3), V3(1, 0, 0), 3.4)
        let deck: Float = 2.7
        for k in 0..<9 { let z = -hz + 0.5 + Float(k) * (2 * hz - 1) / 8; tube(.beam, V3(xs[4], deck, z), V3(hx - 0.1, deck, z), 0.07, 0.06, sides: 8) }
        for x in [xs[4], hx - 0.05] { beam(.beam, V3(x, deck - 0.17, -hz), V3(x, deck - 0.17, hz), 0.16, 0.2) }
        boards(V3(xs[4] - 0.1, deck + 0.09, -hz + 0.2), V3(hx - 0.15, deck + 0.09, -hz + 0.2), V3(0, 0, 1), 2 * hz - 0.4, step: 0.3)
        ladder(V3(xs[4] - 1.0, 0.03, 0.4), V3(xs[4] - 0.15, deck + 0.8, 0.4), V3(0, 0, 1))
        for k in 0..<12 {
            let x = dice.span(-7.2, -3.4), z = dice.span(-2.9, 2.9), tier = k > 7
            heap(.hay, V3(x, tier ? 1.25 : 0, z), V3(dice.span(1.2, 1.7), dice.span(1.3, 1.9), dice.span(1.2, 1.7)))
        }
        for _ in 0..<3 { heap(.hay, V3(dice.span(6.3, 7.4), deck + 0.1, dice.span(-2.8, -0.5)), V3(1.0, 0.9, 1.0)) }
        fork(V3(-2.6, 0.02, 2.2), V3(-2.15, 1.6, 3.7))
        fork(V3(2.3, 0.02, -2.5), V3(2.5, 1.55, -3.9))
        for k in 0..<4 { sack(V3(3.6 + Float(k % 2) * 0.8, k > 1 ? 0.32 : 0.02, -3.2 + Float(k) * 0.06), dice.span(-0.3, 0.3)) }
        cask(V3(4.9, 0.02, 3.1), 0.36, 0.95)
        cask(V3(5.8, 0.02, 3.2), 0.36, 0.95)
        for s: Float in [-1, 1] {
            beam(.tool, V3(5.4, 0.14, s * 0.35 - 1.6), V3(7.7, 0.14, s * 0.35 - 1.6), 0.09, 0.14)
            for k in 0..<4 where s > 0 { beam(.tool, V3(5.7 + Float(k) * 0.55, 0.25, -2.1), V3(5.7 + Float(k) * 0.55, 0.25, -1.1), 0.2, 0.05, last: 1) }
        }
        dry = false
        let bank = ground(0, hz + 1)
        for k in 0..<2 { block(V3(0, min(0, bank * 0.5) - 0.05 - Float(k) * 0.14, hz + 0.45 + Float(k) * 0.4), V3(1.7, 0.09, 0.32), tint: 0.95, wear: 0.05) }
        for x: Float in [-6.3, 4.4] { posts.append(OutworkPost(building: building, kind: .loft, place: world(V3(x > 0 ? 7.9 : x, deck + 0.12, 0)), facing: turn.act(V3(x > 0 ? 1 : -1, 0, 0)), sill: x > 0 ? 4.1 : 1.25)) }
    }

    func logs(_ hx: Float, _ hz: Float, foot: Float, eave: Float, ridge: Float, r: Float, front: [OutOpening], back: [OutOpening], left: [OutOpening], right: [OutOpening]) {
        let step = r * 1.86, over: Float = 0.3
        let sides: [(V2, V2, [OutOpening], Bool)] = [(V2(hx, hz), V2(-hx, hz), front, false), (V2(-hx, hz), V2(-hx, -hz), left, true), (V2(-hx, -hz), V2(hx, -hz), back, false), (V2(hx, -hz), V2(hx, hz), right, true)]
        for (a, b, openings, end) in sides {
            let length = simd_distance(a, b), d = (b - a) / length
            let along = V3(d.x, 0, d.y), out = V3(d.y, 0, -d.x)
            func spot(_ s: Float, _ y: Float) -> V3 { V3(a.x + d.x * s, y, a.y + d.y * s) }
            var k = 0
            while true {
                let y = foot + r + (Float(k) + (end ? 0.5 : 0)) * step
                if y > (end ? ridge - 0.35 : eave - 0.05) { break }
                var s0 = -over - dice.span(-0.05, 0.12), s1 = length + over + dice.span(-0.05, 0.12)
                if y > eave - 0.05 {
                    let cut = (y + r - eave) / (ridge - eave) * hz + 0.12
                    s0 = cut
                    s1 = length - cut
                }
                k += 1
                if s1 - s0 < 0.5 { continue }
                var runs = [(s0, s1)]
                for o in openings where y + r * 0.5 > o.low && y - r * 0.5 < o.high {
                    runs = runs.flatMap { q in [(q.0, min(q.1, o.from)), (max(q.0, o.to), q.1)].filter { $0.1 - $0.0 > 0.1 } }
                }
                for (p, q) in runs {
                    let big = r * dice.span(0.96, 1.08), fat = k % 2 == 0
                    tube(.log, spot(p, y), spot(q, y), fat ? big : big * 0.92, fat ? big * 0.92 : big, tint: dice.span(0.85, 1.15), sides: 14, bend: 0.002)
                    for n in [out, -out] { beam(.log, spot(max(p, 0), y + step / 2) + n * (r * 0.32), spot(min(q, length), y + step / 2) + n * (r * 0.32), 0.07, r * 0.62, up: V3(0, 1, 0), skin: Skin.hay, tint: 0.62, last: 1, ends: false, own: false) }
                }
            }
            for var o in openings {
                var under = foot, above = eave, n = 0
                while n < 60 {
                    let y = foot + r + (Float(n) + (end ? 0.5 : 0)) * step
                    if y + r * 0.5 <= o.low { under = y + r }
                    if y - r * 0.5 >= o.high { above = min(eave, y - r); break }
                    n += 1
                }
                if o.fill != .door { o.low = under - 0.025 }
                o.high = above + 0.025
                frame(o, spot, along, out, 2 * r + 0.04, stone: false)
            }
        }
    }

    func cabin(_ w: Float, _ d: Float, _ tall: Float, hut: Bool) {
        let hx = w / 2 - 0.35, hz = d / 2 - 0.35, foot: Float = 0.3, eave: Float = hut ? 2.45 : 2.55, ridge = tall - 0.1
        let low = footing(-hx, hx, -hz, hz)
        for (a, b) in [(V2(hx + 0.2, hz), V2(-hx - 0.2, hz)), (V2(-hx, hz - 0.2), V2(-hx, -hz + 0.2)), (V2(-hx - 0.2, -hz), V2(hx + 0.2, -hz)), (V2(hx, -hz + 0.2), V2(hx, hz - 0.2))] {
            wall(a, b, top: { _ in foot }, low: low, thick: 0.4, mortar: false, course: 0.17)
        }
        let long = 2 * hx, wide = 2 * hz
        func window(_ s: Float) -> OutOpening { OutOpening(from: s - 0.36, to: s + 0.36, low: 1.2, high: 1.95, fill: .window) }
        func slit(_ s: Float) -> OutOpening { OutOpening(from: s - 0.3, to: s + 0.3, low: 1.35, high: 1.55, fill: .slit) }
        let door = OutOpening(from: long * 0.42, to: long * 0.42 + 1.0, low: foot + 0.02, high: 2.15, fill: .door)
        logs(hx, hz, foot: foot, eave: eave, ridge: ridge, r: 0.135,
             front: [door] + (hut ? [slit(long * 0.8)] : [window(long * 0.17), window(long * 0.83)]),
             back: hut ? [slit(long * 0.3), slit(long * 0.7)] : [window(long * 0.3), slit(long * 0.72)],
             left: [hut ? slit(wide * 0.5) : slit(wide * 0.3)], right: hut ? [slit(wide * 0.5)] : [slit(wide * 0.75)])
        roof(-hx, hx, depth: wide, eave: eave, ridge: ridge, trusses: hut ? [0] : [-hx / 3, hx / 3], cover: .shake, over: 0.5, verge: 0.45, gauge: 0.6, heavy: 0.16)
        if !hut { chimney(V3(-hx - 0.55, 0, 0.1), low, tall + 0.55, 1.3, 0.85) }
        dry = true
        boards(V3(-hx + 0.15, foot, -hz + 0.15), V3(hx - 0.15, foot, -hz + 0.15), V3(0, 0, 1), wide - 0.3)
        let y = foot + 0.02
        if hut {
            table(V3(0.9, y, -0.9), 1.3, 0.1)
            bunk(V3(-hx + 1.2, y, -hz + 0.65), 0)
            cask(V3(hx - 0.55, y, hz - 0.6), 0.28, 0.7)
        } else {
            hearth(V3(-hx + 0.15, foot, 0.1), V3(1, 0, 0))
            table(V3(0.4, y, 0.5), 1.8, 0.12)
            bunk(V3(hx - 0.62, y, -hz + 1.2), .pi / 2)
            bunk(V3(hx - 1.7, y, -hz + 1.2), .pi / 2)
            for k in 0..<3 { sack(V3(-1.6 + Float(k) * 0.75, y, -hz + 0.5), dice.span(-0.4, 0.4)) }
            cask(V3(hx - 0.55, y, hz - 0.6), 0.32, 0.85)
        }
        dry = false
        let side = hz + 0.62
        stack(V3(-hx * 0.45, ground(-hx * 0.45, -side), -side), 0, hut ? 1.8 : 3.2, 7)
        let px = hx + 1.6, py = ground(px, hz)
        tube(.tool, V3(px, py - 0.1, hz), V3(px, py + 0.5, hz), 0.27, 0.25, skin: Skin.bark, sides: 13)
        let kept = part(.tool, V3(px, py + 0.8, hz), V3(0.05, 0.4, 0.1), fill: 0.3)
        _ = kept
        tube(.tool, V3(px + 0.05, py + 0.56, hz), V3(px + 0.5, py + 1.05, hz + 0.12), 0.016, 0.014, tint: 1.2, sides: 7, last: 1, own: false)
        beam(.tool, V3(px - 0.02, py + 0.5, hz), V3(px + 0.09, py + 0.64, hz), 0.022, 0.09, skin: Skin.iron, last: 1, own: false)
        for _ in 0..<5 { let x = px + dice.span(-0.9, 0.9), z = hz + dice.span(-0.9, 0.9), a = dice.unit() * 6; tube(.tool, V3(x, ground(x, z) + 0.05, z), V3(x + cos(a) * 0.4, ground(x + cos(a) * 0.4, z + sin(a) * 0.4) + 0.05, z + sin(a) * 0.4), 0.06, 0.05, skin: Skin.bark, sides: 7, last: 1) }
        let sx = hx - door.from - 0.5
        block(V3(sx, min(0.12, ground(sx, hz + 0.5) + 0.1), hz + 0.55), V3(0.65, 0.1, 0.32), wear: 0.08)
    }

    func shell(_ hx: Float, _ hz: Float, thick: Float, low: Float, eave: Float, ridge: Float?, front: [OutOpening], back: [OutOpening], left: [OutOpening], right: [OutOpening]) {
        let half = thick / 2, flat: (Float) -> Float = { _ in eave }
        let side = ridge.map { OutForge.gable(2 * hz, eave, $0) } ?? flat
        wall(V2(hx, hz - half), V2(-hx, hz - half), top: flat, low: low, thick: thick, openings: front)
        wall(V2(-hx, -hz + half), V2(hx, -hz + half), top: flat, low: low, thick: thick, openings: back)
        let inset: (Float) -> Float = { side($0 + thick) }
        func moved(_ o: [OutOpening]) -> [OutOpening] { o.map { var o = $0; o.from -= thick; o.to -= thick; return o } }
        wall(V2(-hx + half, hz - thick), V2(-hx + half, -hz + thick), top: inset, low: low, thick: thick, openings: moved(left), quoins: false)
        wall(V2(hx - half, -hz + thick), V2(hx - half, hz - thick), top: inset, low: low, thick: thick, openings: moved(right), quoins: false)
    }

    func farmhouse() {
        let hx: Float = 5.8, hz: Float = 3.3, eave: Float = 2.75, ridge: Float = 6.7, low = footing(-5.8, 5.8, -3.3, 3.3)
        func window(_ s: Float, _ y: Float = 1.0) -> OutOpening { OutOpening(from: s - 0.4, to: s + 0.4, low: y, high: y + 0.85, fill: .window) }
        shell(hx, hz, thick: 0.6, low: low, eave: eave, ridge: ridge,
              front: [OutOpening(from: 5.3, to: 6.35, low: 0.02, high: 2.05, fill: .door), window(1.9), window(3.9), window(8.6)],
              back: [OutOpening(from: 6.8, to: 7.75, low: 0.02, high: 1.95, fill: .door), window(2.4), window(10)],
              left: [window(3.3, 3.5)], right: [window(2.2, 3.5), OutOpening(from: 4.2, to: 4.36, low: 1.2, high: 1.9, fill: .slit)])
        roof(-hx + 0.3, hx - 0.3, depth: 2 * hz - 0.3, eave: eave, ridge: ridge, trusses: [-3.4, -1.1, 1.2, 3.5], cover: .thatch, over: 0.5, verge: 0.62, gauge: 0.52, heavy: 0.2)
        chimney(V3(-hx + 0.55, 0, 0), ridge - 1.0, ridge + 1.05, 0.95, 0.9)
        dry = true
        boards(V3(-hx + 0.65, 0.03, -hz + 0.65), V3(1.3, 0.03, -hz + 0.65), V3(0, 0, 1), 2 * hz - 1.3)
        for k in 0..<8 { let x = -hx + 1.3 + Float(k) * 1.3; tube(.beam, V3(x, 2.45, -hz + 0.35), V3(x, 2.45, hz - 0.35), 0.075, 0.07, sides: 8) }
        boards(V3(-hx + 0.7, 2.55, -hz + 0.65), V3(2.2, 2.55, -hz + 0.65), V3(0, 0, 1), 2 * hz - 1.3)
        boards(V3(1.4, 0.03, -hz + 0.62), V3(1.4, 2.42, -hz + 0.62), V3(0, 0, 1), 2.4, step: 0.24, kind: .plank)
        boards(V3(1.4, 0.03, 0.4), V3(1.4, 2.42, 0.4), V3(0, 0, 1), 2.2, step: 0.24, kind: .plank)
        hearth(V3(-hx + 0.75, 0.03, 0), V3(1, 0, 0))
        table(V3(-2.3, 0.05, -1.2), 2.2, 0.06)
        bunk(V3(4.2, 0.04, -2.1), 0)
        bunk(V3(4.2, 0.04, 2.0), 0)
        cask(V3(2.2, 0.04, 2.2), 0.3, 0.8)
        ladder(V3(0.6, 0.05, 1.4), V3(0.9, 3.4, 2.1), V3(1, 0, 0))
        for k in 0..<4 { sack(V3(-3.8 + Float(k % 2) * 0.8, 2.6 + (k > 1 ? 0.3 : 0), -1.6), 0.1) }
        beam(.tool, V3(-1.2, 1.5, -hz + 0.72), V3(0.9, 1.5, -hz + 0.72), 0.24, 0.035)
        for k in 0..<4 { cask(V3(-0.9 + Float(k) * 0.5, 1.52, -hz + 0.72), 0.075, 0.2) }
        dry = false
        block(V3(-0.02, min(0, ground(0, hz)) - 0.02, hz + 0.35), V3(0.85, 0.1, 0.36), wear: 0.07)
        beam(.tool, V3(2.2, ground(2.2, hz + 0.35) + 0.42, hz + 0.32), V3(3.9, ground(3.9, hz + 0.35) + 0.42, hz + 0.32), 0.34, 0.07)
        for x: Float in [2.5, 3.6] { block(V3(x, ground(x, hz + 0.35) + 0.18, hz + 0.32), V3(0.16, 0.2, 0.15)) }
    }

    func upper(_ hx: Float, _ hz: Float, floor: Float, eave: Float, ridge: Float, bays: Int, front: [OutOpening], back: [OutOpening], left: [OutOpening], right: [OutOpening]) {
        let xs = (0...bays).map { -hx + 2 * hx * Float($0) / Float(bays) }
        for s: Float in [-1, 1] {
            beam(.sill, V3(-hx - 0.1, floor + 0.11, s * hz), V3(hx + 0.1, floor + 0.11, s * hz), 0.22, 0.22)
            beam(.sill, V3(s * hx, floor + 0.11, -hz + 0.11), V3(s * hx, floor + 0.11, hz - 0.11), 0.22, 0.22)
            for x in xs {
                beam(.post, V3(x, floor + 0.22, s * hz), V3(x, eave - 0.18, s * hz), 0.2, 0.2, up: V3(1, 0, 0))
                for d: Float in [-1, 1] where abs(x + d * 0.8) < hx { beam(.brace, V3(x, floor + 1.1, s * hz), V3(x + d * 0.75, eave - 0.2, s * hz), 0.09, 0.13) }
            }
            for z: Float in [-hz / 3, hz / 3] { beam(.post, V3(s * hx, floor + 0.22, z), V3(s * hx, eave, z), 0.17, 0.17, up: V3(1, 0, 0)) }
        }
        let top: (Float) -> Float = { _ in eave - 0.02 }, pitch = OutForge.gable(2 * hz + 0.24, eave, ridge)
        cladding(V2(hx + 0.12, hz), V2(-hx - 0.12, hz), top: top, low: floor, thick: 0.125, openings: front)
        cladding(V2(-hx - 0.12, -hz), V2(hx + 0.12, -hz), top: top, low: floor, thick: 0.125, openings: back)
        cladding(V2(-hx, hz + 0.12), V2(-hx, -hz - 0.12), top: pitch, low: floor, thick: 0.125, openings: left)
        cladding(V2(hx, -hz - 0.12), V2(hx, hz + 0.12), top: pitch, low: floor, thick: 0.125, openings: right)
        dry = true
        for k in 0..<Int(hx * 2 / 0.75) { let x = -hx + 0.55 + Float(k) * 0.75; beam(.beam, V3(x, floor - 0.12, -hz + 0.1), V3(x, floor - 0.12, hz - 0.1), 0.11, 0.17) }
        boards(V3(-hx + 0.12, floor + 0.0, -hz + 0.12), V3(hx - 0.12, floor + 0.0, -hz + 0.12), V3(0, 0, 1), 2 * hz - 0.24)
        dry = false
    }

    func mill() {
        let hx: Float = 4.8, hz: Float = 3.8, floor: Float = 3.2, eave: Float = 5.4, ridge: Float = 8.7, low = footing(-4.8, 4.8, -3.8, 3.8)
        func window(_ s: Float, _ y: Float) -> OutOpening { OutOpening(from: s - 0.38, to: s + 0.38, low: y, high: y + 0.8, fill: .window) }
        shell(hx, hz, thick: 0.7, low: low, eave: floor - 0.02, ridge: nil,
              front: [OutOpening(from: 4.1, to: 5.7, low: 0.02, high: 2.25, fill: .door), window(1.9, 1.2), window(7.9, 1.2)],
              back: [window(3, 1.2), OutOpening(from: 6.9, to: 7.06, low: 1.2, high: 1.9, fill: .slit)],
              left: [OutOpening(from: 3.2, to: 4.2, low: 0.02, high: 2.05, fill: .door)], right: [OutOpening(from: 3.55, to: 4.05, low: 1.75, high: 2.3, fill: .none)])
        upper(hx - 0.2, hz - 0.2, floor: floor, eave: eave, ridge: ridge, bays: 3,
              front: [window(2.2, 4.0), window(7.2, 4.0)], back: [window(4.7, 4.0)], left: [window(3.7, 4.0)], right: [window(1.4, 4.0), OutOpening(from: 3.2, to: 4.4, low: 5.6, high: 6.9, fill: .window)])
        roof(-hx + 0.2, hx - 0.2, depth: 2 * hz - 0.4, eave: eave, ridge: ridge, trusses: [-hx + 0.2, -1.55, 1.55, hx - 0.2], cover: .slate, over: 0.4, verge: 0.32, gauge: 0.5, heavy: 0.2)
        beam(.beam, V3(hx - 0.5, 7.5, 0), V3(hx + 1.1, 7.5, 0), 0.2, 0.24)
        let axle: Float = 2.02, r: Float = 2.25, x0 = hx + 0.35, x1 = hx + 1.45
        tube(.beam, V3(hx - 1.7, axle, 0), V3(x1 + 0.45, axle, 0), 0.19, 0.17, sides: 14, bend: 0)
        wall(V2(x1 + 0.55, -0.9), V2(x1 + 0.55, 0.9), top: { _ in axle - 0.2 }, low: footing(x1, x1 + 1, -1, 1), thick: 0.6)
        beam(.beam, V3(x1 + 0.45, axle - 0.12, -0.6), V3(x1 + 0.45, axle - 0.12, 0.6), 0.32, 0.16)
        for k in 0..<24 {
            let g = Float(k) / 24 * 2 * .pi, h = Float(k + 1) / 24 * 2 * .pi
            func rim(_ a: Float, _ q: Float, _ x: Float) -> V3 { V3(x, axle + cos(a) * q, sin(a) * q) }
            for x in [x0, x1] { beam(.beam, rim(g, r - 0.12, x), rim(h, r - 0.12, x), 0.06, 0.26, up: V3(0, cos((g + h) / 2), sin((g + h) / 2)), tint: 0.7, last: 2) }
            beam(.plank, rim(g, r - 0.02, x0 + 0.03) , rim(g, r - 0.02, x1 - 0.03), 0.3, 0.03, up: V3(0, cos(g + 1.0), sin(g + 1.0)), tint: 0.65, last: 2)
            if k % 3 == 0 { for x in [x0, x1] { beam(.beam, rim(g, 0.12, x), rim(g, r - 0.2, x), 0.08, 0.12, up: V3(1, 0, 0), tint: 0.75) } }
        }
        for k in 0..<16 {
            let g = Float(k) / 16 * 2 * .pi, h = Float(k + 1) / 16 * 2 * .pi, x = hx - 1.25
            let a = V3(x, axle + cos(g) * 1.0, sin(g) * 1.0), b = V3(x, axle + cos(h) * 1.0, sin(h) * 1.0)
            dry = true
            beam(.beam, a, b, 0.1, 0.2, up: V3(0, cos(g), sin(g)), last: 2)
            tube(.beam, a - V3(0.14, 0, 0), a, 0.035, 0.035, sides: 6, last: 1)
            if k % 4 == 0 { beam(.beam, V3(x, axle, 0), a, 0.08, 0.14, up: V3(1, 0, 0)) }
            dry = false
        }
        for k in 0..<7 {
            let z = -2.6 - Float(k) * 2.0, y: Float = axle + r + 0.28
            let mid = (x0 + x1) / 2
            beam(.plank, V3(mid, y, z), V3(mid, y, z - 2.0), 0.8, 0.05, tint: 0.75)
            for s: Float in [-1, 1] { beam(.plank, V3(mid + s * 0.4, y + 0.2, z), V3(mid + s * 0.4, y + 0.2, z - 2.0), 0.045, 0.42, tint: 0.72) }
            let g = ground(mid, z - 1)
            if g < y - 0.4 {
                for s: Float in [-1, 1] { tube(.post, V3(mid + s * 0.75, max(g, -2) - 0.15, z - 1), V3(mid + s * 0.38, y - 0.13, z - 1), 0.09, 0.08, skin: Skin.bark, sides: 9) }
                beam(.beam, V3(mid - 0.6, y - 0.09, z - 1), V3(mid + 0.6, y - 0.09, z - 1), 0.14, 0.13)
            }
        }
        beam(.beam, V3((x0 + x1) / 2, axle + r + 0.32, -2.55), V3((x0 + x1) / 2, axle + r + 0.32, -1.2), 0.7, 0.05, tint: 0.8)
        dry = true
        let g0 = V3(hx - 2.5, floor - 0.02, 0)
        for (y, w) in [(Float(0.16), Float(0.62)), (0.44, 0.6)] {
            part(.stone, g0 + V3(0, y, 0), V3(w, 0.11, w), fill: 0.78)
            for tier in 0..<3 {
                let n = [24, 14, 8][tier]
                patch(tier, Make.stone, n + 1, 2, Skin.rock, 1.1, flip: true) { i, j in let a = Float(i) / Float(n) * 2 * .pi; return (g0 + V3(cos(a) * w, y + (j == 0 ? 0.11 : -0.11), sin(a) * w), V2(a * w, Float(j) * 0.2)) }
                patch(tier, Make.stone, n + 1, 2, Skin.rock, 1.1, flip: true) { i, j in let a = Float(i) / Float(n) * 2 * .pi, q = j == 0 ? Float(0.1) : w; return (g0 + V3(cos(a) * q, y + 0.11, sin(a) * q), V2(cos(a), sin(a)) * q) }
            }
        }
        for s: Float in [-1, 1] { for t: Float in [-1, 1] { beam(.post, V3(g0.x + s * 0.8, 0.02, t * 0.8), V3(g0.x + s * 0.8, floor - 0.2, t * 0.8), 0.24, 0.24, up: V3(1, 0, 0)); beam(.tool, g0 + V3(s * 0.45, 0.55, t * 0.45), g0 + V3(s * 0.4, 1.4, t * 0.4), 0.07, 0.07, up: V3(1, 0, 0), last: 1) } }
        for s: Float in [-1, 1] {
            beam(.tool, g0 + V3(-0.42, 1.2, s * 0.42), g0 + V3(0.42, 1.2, s * 0.42), 0.03, 0.5, tint: 1.05, last: 2)
            beam(.tool, g0 + V3(s * 0.42, 1.2, -0.42), g0 + V3(s * 0.42, 1.2, 0.42), 0.03, 0.5, tint: 1.05, last: 2)
        }
        for k in 0..<7 { sack(V3(-3.6 + Float(k % 3) * 0.8, k > 4 ? floor + 0.36 : floor + 0.03, -2.6 + Float((k / 3) % 2) * 0.55), dice.span(-0.2, 0.2)) }
        ladder(V3(-2.2, 0.03, 1.2), V3(-1.4, floor + 0.7, 1.2), V3(0, 0, 1))
        cask(V3(-3.6, 0.03, -2.4), 0.36, 0.95)
        dry = false
        block(V3(-0.1, min(0, ground(0, hz)) - 0.02, hz + 0.4), V3(1.1, 0.1, 0.4), wear: 0.06)
    }

    func toll() {
        let hx: Float = 4.8, hz: Float = 3.3, floor: Float = 2.75, eave: Float = 4.75, ridge: Float = 7.7, low = footing(-4.8, 6.2, -3.3, 3.3)
        func window(_ s: Float, _ y: Float) -> OutOpening { OutOpening(from: s - 0.36, to: s + 0.36, low: y, high: y + 0.8, fill: .window) }
        func slit(_ s: Float) -> OutOpening { OutOpening(from: s - 0.08, to: s + 0.08, low: 1.2, high: 1.95, fill: .slit) }
        shell(hx, hz, thick: 0.65, low: low, eave: floor - 0.02, ridge: nil,
              front: [OutOpening(from: 4.3, to: 5.35, low: 0.02, high: 2.05, fill: .door), window(2.2, 1.1), window(7.5, 1.1)],
              back: [slit(2.2), slit(4.8), slit(7.4)], left: [slit(2.2), slit(4.4)], right: [slit(3.3)])
        upper(hx + 0.05, hz + 0.18, floor: floor, eave: eave, ridge: ridge, bays: 3,
              front: [window(2.0, 3.6), window(4.9, 3.6), window(7.8, 3.6)], back: [window(3.0, 3.6), window(6.8, 3.6)], left: [window(3.5, 3.6)],
              right: [OutOpening(from: 1.0, to: 1.95, low: floor + 0.24, high: 4.55, fill: .door), window(4.6, 3.6)])
        roof(-hx, hx, depth: 2 * hz + 0.36, eave: eave, ridge: ridge, trusses: [-hx, -1.6, 1.6, hx], cover: .slate, over: 0.45, verge: 0.35, gauge: 0.5, heavy: 0.19)
        chimney(V3(-2.6, 0, -1.2), ridge - 1.4, ridge + 0.75, 0.9, 0.75)
        let flight: Float = 4.16, head = floor + 0.2
        wall(V2(hx + 0.76, -hz - 0.35), V2(hx + 0.76, hz + 0.66), top: { s in s < 1.45 ? head - 0.08 : head - 0.08 - (floor + 0.2) / 13 * ((s - 1.45) / 0.32 + 1).rounded(.down) }, low: low, thick: 1.12, course: head / 13)
        for k in 0..<13 {
            let y = Float(k + 1) * head / 13, z = -hz - 0.35 + 1.45 + flight - 0.16 - Float(k) * 0.32
            block(V3(hx + 0.76, y - 0.05, z), V3(0.6, 0.055, 0.19), tint: 1.02, wear: 0.05)
        }
        block(V3(hx + 0.76, head - 0.045, -hz + 0.35), V3(0.62, 0.05, 0.74), tint: 1.0, wear: 0.04)
        dry = true
        hearth(V3(-hx + 0.75, 0.03, -1), V3(1, 0, 0))
        table(V3(1.0, 0.03, -0.6), 2.0, 0.05)
        cask(V3(3.6, 0.03, -2.1), 0.33, 0.9)
        cask(V3(2.8, 0.03, -2.2), 0.33, 0.9)
        ladder(V3(-0.4, 0.03, -2.2), V3(0.6, floor + 0.7, -2.2), V3(0, 0, 1))
        bunk(V3(-3.4, floor + 0.03, -2.4), 0)
        bunk(V3(-3.4, floor + 0.03, 2.3), 0)
        bunk(V3(-1.0, floor + 0.03, -2.4), 0)
        for k in 0..<4 { tube(.tool, V3(3.9 + Float(k) * 0.1, floor + 0.03, 2.7), V3(4.0 + Float(k) * 0.12, floor + 1.9, 3.2), 0.016, 0.013, sides: 6, last: 1) }
        dry = false
        block(V3(-0.02, min(0, ground(0, hz)) - 0.02, hz + 0.38), V3(0.85, 0.1, 0.38), wear: 0.06)
        beam(.beam, V3(-1.1, 2.62, hz), V3(-1.1, 2.62, hz + 1.3), 0.09, 0.12)
        beam(.brace, V3(-1.1, 1.8, hz + 0.05), V3(-1.1, 2.55, hz + 0.95), 0.07, 0.09)
        part(.brace, V3(-1.1, 2.35, hz + 1.2), V3(0.1, 0.22, 0.1), fill: 0.1)
        for s: Float in [-1, 1] { for t: Float in [-1, 1] { beam(.tool, V3(-1.1 + s * 0.09, 2.15, hz + 1.2 + t * 0.09), V3(-1.1 + s * 0.09, 2.45, hz + 1.2 + t * 0.09), 0.018, 0.018, up: V3(1, 0, 0), skin: Skin.iron, last: 0, own: false) } }
        for y: Float in [2.14, 2.46] { beam(.tool, V3(-1.2, y, hz + 1.2), V3(-1.0, y, hz + 1.2), 0.2, 0.02, skin: Skin.iron, last: 1, own: false) }
    }

    func fold() {
        let hx: Float = 6.6, hz: Float = 4.6
        func drystone(_ a: V2, _ b: V2, _ tall: Float, _ openings: [OutOpening] = []) {
            let n = max(1, Int(simd_distance(a, b) / 2.4)), d = (b - a) / Float(n), step = simd_length(d)
            for k in 0..<n {
                let p = a + d * Float(k), q = p + d, g0 = ground(p.x, p.y), g1 = ground(q.x, q.y)
                let s0 = Float(k) * step
                if openings.contains(where: { $0.from < s0 + step * 0.6 && $0.to > s0 + step * 0.4 }) { continue }
                wall(p, q, top: { g0 + (g1 - g0) * $0 / step + tall }, low: min(g0, g1) - 0.2, thick: 0.62, mortar: false, quoins: openings.contains { abs($0.from - s0 - step) < 0.4 || abs($0.to - s0) < 0.4 }, course: 0.17)
                cope(p, q, g0 + tall, g1 + tall)
            }
        }
        drystone(V2(hx, hz), V2(-hx, hz), 1.4, [OutOpening(from: 7.9, to: 10.5, low: 0, high: 3, fill: .none)])
        drystone(V2(-hx, hz), V2(-hx, -hz), 1.4)
        drystone(V2(-hx, -hz), V2(hx, -hz), 1.9)
        drystone(V2(hx, -hz), V2(hx, hz), 1.4)
        let x0: Float = -6.2, x1: Float = 0.2, z0 = -hz + 0.1, z1 = -hz + 3.1
        dry = true
        for k in 0..<4 {
            let x = x0 + 0.15 + (x1 - x0 - 0.3) * Float(k) / 3, g = ground(x, z1)
            tube(.post, V3(x, g - 0.3, z1), V3(x, 1.75, z1), 0.1, 0.09, skin: Skin.bark, sides: 10)
        }
        beam(.beam, V3(x0, 1.84, z1), V3(x1, 1.84, z1), 0.17, 0.18)
        for k in 0...8 { let x = x0 + (x1 - x0) * Float(k) / 8; tube(.rafter, V3(x, 1.86, z1 + 0.25), V3(x, 2.72, z0 - 0.1), 0.06, 0.055, sides: 8) }
        tube(.beam, V3(x0, 2.56, z0 + 0.12), V3(x1, 2.56, z0 + 0.12), 0.1, 0.09, sides: 9)
        for x in [x0 + 0.5, x1 - 0.5] { tube(.post, V3(x, 0, z0 + 0.45), V3(x, 2.5, z0 + 0.2), 0.09, 0.08, skin: Skin.bark, sides: 9) }
        dry = false
        let up = simd_normalize(V3(0, 0.86, z0 - z1 - 0.35))
        cover(.slate, V3(x0 - 0.2, 1.93, z1 + 0.3), V3(1, 0, 0), x1 - x0 + 0.4, up, 3.7)
        dry = true
        for k in 0..<3 { heap(.hay, V3(-5 + Float(k) * 1.7, 0, z0 + 1.1), V3(0.9, 0.5, 0.7)) }
        dry = false
        hurdle(V3(-2.5, 0, hz), V3(-0.4, 0, hz + 1.2))
        hurdle(V3(1.2, 0, -1.2), V3(3.2, 0, -1.1))
        hurdle(V3(3.2, 0, -1.1), V3(5.2, 0, -1.3))
        beam(.tool, V3(2.0, ground(2, 1.5) + 0.22, 1.5), V3(4.0, ground(4, 1.5) + 0.22, 1.7), 0.42, 0.26, tint: 0.8)
        for (a, b) in [(V2(-hx, hz), V2(hx, hz)), (V2(-hx, -hz), V2(-hx, hz)), (V2(hx, -hz), V2(hx, hz)), (V2(0.8, -hz), V2(hx, -hz))] {
            let n = Int(simd_distance(a, b) / 1.8)
            for k in 0..<n {
                let p = a + (b - a) * ((Float(k) + 0.5) / Float(n)), side = abs(p.x) > 6 ? V3(p.x > 0 ? 1 : -1, 0, 0) : V3(0, 0, p.y > 0 ? 1 : -1)
                posts.append(OutworkPost(building: building, kind: .wall, place: world(V3(p.x, ground(p.x, p.y), p.y) - side * 0.8), facing: turn.act(side), sill: 1.4))
            }
        }
    }

    func cope(_ a: V2, _ b: V2, _ ya: Float, _ yb: Float) {
        let length = simd_distance(a, b), d = (b - a) / length
        var s: Float = 0
        while s < length - 0.04 {
            let w = min(length - s, dice.span(0.07, 0.15)), t = (s + w / 2) / length, h = dice.span(0.11, 0.19)
            let q = simd_quatf(simd_float3x3(columns: (V3(d.x, 0, d.y), V3(0, 1, 0), V3(-d.y, 0, d.x)))) * simd_quatf(angle: dice.span(0.05, 0.3), axis: V3(0, 0, 1))
            block(V3(a.x + d.x * (s + w / 2), ya + (yb - ya) * t + h * 0.8, a.y + d.y * (s + w / 2)), V3(w / 2, h, dice.span(0.22, 0.31)), q, wear: 0.16)
            s += w + 0.006
        }
    }

    func hurdle(_ a: V3, _ b: V3) {
        let ga = V3(a.x, ground(a.x, a.z), a.z), gb = V3(b.x, ground(b.x, b.z), b.z), d = gb - ga, n = 9
        part(.tool, (ga + gb) / 2 + V3(0, 0.55, 0), V3(simd_length(d) / 2, 0.55, 0.05), OutForge.frame(simd_normalize(d), V3(0, 1, 0)), fill: 0.4)
        let side = simd_normalize(simd_cross(d, V3(0, 1, 0)))
        for k in 0...n { let p = ga + d * (Float(k) / Float(n)); tube(.tool, p - V3(0, 0.2, 0), p + V3(0, dice.span(1.08, 1.2), 0), 0.022, 0.018, skin: Skin.bark, sides: 6, last: 2, own: false) }
        for j in 0..<13 {
            for k in 0..<n {
                let s: Float = (j + k) % 2 == 0 ? 1 : -1, y = V3(0, 0.1 + Float(j) * 0.078, 0)
                tube(.tool, ga + d * (Float(k) / Float(n)) + y - side * (s * 0.024), ga + d * (Float(k + 1) / Float(n)) + y + side * (s * 0.024), 0.014, 0.013, skin: Skin.bark, tint: 1.1, sides: 5, last: j % 3 == 0 ? 2 : 1, bend: 0, cut: false, own: false)
            }
        }
    }

    func shelter() {
        let hx: Float = 2.3, hz: Float = 1.8, low = footing(-2.3, 2.3, -1.8, 1.8)
        let t: Float = 0.6, h = t / 2
        wall(V2(hx, hz - h), V2(-hx, hz - h), top: { 1.65 - 0.5 * outStep(3.4, 4.6, $0) }, low: low, thick: t, openings: [OutOpening(from: 1.4, to: 2.2, low: 0, high: 3, fill: .none)], mortar: false, course: 0.17, ragged: 0.5)
        wall(V2(-hx, -hz + h), V2(hx, -hz + h), top: { _ in 1.85 }, low: low, thick: t, openings: [OutOpening(from: 2.1, to: 2.4, low: 1.15, high: 1.45, fill: .none)], mortar: false, course: 0.17)
        wall(V2(-hx + h, hz - t), V2(-hx + h, -hz + t), top: { 1.2 + $0 * 0.3 }, low: low, thick: t, mortar: false, quoins: false, course: 0.17, ragged: 0.9)
        wall(V2(hx - h, -hz + t), V2(hx - h, hz - t), top: { _ in 1.75 }, low: low, thick: t, mortar: false, quoins: false, course: 0.17)
        dry = true
        for k in 0..<5 { let x = hx - 0.3 - Float(k) * 0.62; tube(.rafter, V3(x, 1.95, -hz + 0.05), V3(x + 0.05, 1.72, hz + 0.05), 0.07, 0.06, skin: Skin.bark, sides: 9) }
        tube(.rafter, V3(-1.4, 0.06, 0.9), V3(-0.8, 1.8, -1.3), 0.06, 0.05, skin: Skin.bark, sides: 9)
        for _ in 0..<2 { heap(.hay, V3(dice.span(0.4, 1.2), 0, dice.span(-0.8, 0)), V3(0.8, 0.22, 0.5)) }
        dry = false
        for i in 0..<4 { for j in 0..<5 { block(V3(hx - 0.25 - Float(i) * 0.62 + dice.span(-0.03, 0.03), 2.06 - Float(j) * 0.052 + Float(j % 2) * 0.02, -hz + 0.2 + Float(j) * 0.78), V3(0.34, 0.03, 0.44), simd_quatf(angle: 0.066, axis: V3(1, 0, 0)), tint: 0.85, wear: 0.1) } }
        for _ in 0..<16 { block(V3(dice.span(-3.4, -1.1), ground(-2, 1) + dice.span(0.02, 0.1), dice.span(0.6, 2.9)), V3(dice.span(0.1, 0.24), dice.span(0.05, 0.1), dice.span(0.09, 0.18)), simd_quatf(angle: dice.unit() * 6, axis: V3(0, 1, 0)), wear: 0.16) }
        for x: Float in [-1.2, 0.2, 1.4] { posts.append(OutworkPost(building: building, kind: .wall, place: world(V3(x, 0, 0.7)), facing: turn.act(V3(0, 0, 1)), sill: 1.3)) }
        posts.append(OutworkPost(building: building, kind: .loophole, place: world(V3(-0.05, 0, -0.8)), facing: turn.act(V3(0, 0, -1)), sill: 1.15))
    }
}

private let outGeometry = """
#pragma arguments
texture2d<float> partMap;
#pragma varyings
float3 outMark;
float2 outUV;
float4 outLook;
float4 outRest;
#pragma declaration
static float3 outSpin(float4 q, float3 v) { return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v); }
#pragma body
float4 outCode = round(_geometry.color * 255.0);
uint outId = uint(outCode.z) * 256u + uint(outCode.w);
uint2 outCell = uint2(outId & 1023u, (outId >> 10) * 6u);
float4 outPivot = partMap.read(outCell);
float4 outAxis = partMap.read(outCell + uint2(0u, 1u));
float4 outShift = partMap.read(outCell + uint2(0u, 2u));
float4 outTurn = partMap.read(outCell + uint2(0u, 3u));
float4 outState = partMap.read(outCell + uint2(0u, 4u));
float3 outHome = partMap.read(outCell + uint2(0u, 5u)).xyz;
float3 outAt = _geometry.position.xyz * \(OutPacked.span) + outHome;
out.outRest = float4(outAt, outAt.y - outAxis.w);
float3 outArm = outAt - outPivot.xyz;
float outRun = dot(outArm, outAxis.xyz);
float outEnd = clamp(outRun / max(outPivot.w, 0.01), -1.0, 1.0);
float outBite = 0.5 + 0.5 * sin(outRun * 5.0 + outPivot.x * 7.0) * sin(outRun * 2.3 + outPivot.z * 3.0);
outArm = outAxis.xyz * outRun + (outArm - outAxis.xyz * outRun) * (1.0 - outState.x * (0.12 + 0.30 * outBite));
outArm.y -= outState.z * (1.0 - outEnd * outEnd);
float3 outFace = _geometry.normal;
if (outTurn.w < 0.999999) {
    outArm = outSpin(outTurn, outArm);
    outFace = outSpin(outTurn, outFace);
}
_geometry.position.xyz = outShift.w > 0.5 ? float3(outPivot.x, -500.0, outPivot.z) : outPivot.xyz + outShift.xyz + outArm;
_geometry.position.xyz = (_geometry.position.xyz - outHome) / \(OutPacked.span);
_geometry.normal = outFace;
out.outMark = float3(outCode.x / 16.0, outCode.y / 128.0, 0.0);
out.outUV = _geometry.texcoords[0] * \(OutPacked.cloth);
out.outLook = outState;
"""

private let outShared = """
#pragma varyings
float3 outMark;
float2 outUV;
float4 outLook;
float4 outRest;
#pragma declaration
\(Scans.shader)
static ScanTexel outPlain(float3 color, float rough) {
    ScanTexel s;
    s.color = color; s.normal = float3(0.0, 0.0, 1.0); s.rough = rough; s.occlusion = 1.0; s.height = 0.5; s.metal = 0.0;
    return s;
}
#pragma body
float2 uv = in.outUV;
float2 ux = dfdx(uv), uy = dfdy(uv);
uint skin = uint(in.outMark.x + 0.02);
float dry = step(0.25, fract(in.outMark.x + 0.02));
float tint = in.outMark.y;
float3 spot = in.outRest.xyz;
float soil = in.outRest.w;
float3 facing = normalize(_surface.normal);
float3 upright = normalize((scn_frame.inverseViewTransform * float4(facing, 0.0)).xyz);
float broad = scanNoise(spot.xz * 0.9 + spot.y * 0.7), fine = scanNoise(float2(spot.x + spot.z, spot.y) * 5.3);
float bump = 1.0;
"""

private let outFinish = """
float char_ = saturate(in.outLook.x), heat = saturate(in.outLook.y), soot = saturate(in.outLook.w);
float splash = (1.0 - smoothstep(0.0, 0.55, soil + (broad - 0.5) * 0.5 + (fine - 0.5) * 0.15)) * (1.0 - dry);
s.color = mix(s.color, float3(0.052, 0.040, 0.029) * (0.7 + 0.6 * s.height), splash * 0.65);
float lie = smoothstep(0.35, 0.9, upright.y) * (1.0 - dry);
float moss = max(lie * smoothstep(0.50, 0.72, broad * 0.55 + fine * 0.45), splash * smoothstep(0.55, 0.8, broad) * 0.6) * mossy * (1.0 - char_);
s.color = mix(s.color, float3(0.040, 0.047, 0.018) * (0.5 + s.height), moss * 0.8);
s.color *= mix(1.0, 0.16, soot * (0.55 + 0.45 * smoothstep(0.25, 0.7, broad * 0.6 + fine * 0.4)));
float wet = damp * (1.0 - dry * 0.9) * (0.55 + 0.45 * max(lie, smoothstep(0.35, 0.65, broad)));
s = scanWet(s, wet, damp * lie * 0.18, float3(0.0, 0.0, 1.0));
_surface.diffuse = float4(s.color * mix(1.0, 0.62, dry), 1.0);
_surface.roughness = clamp(max(s.rough, coarse), 0.12, 1.0);
_surface.metalness = s.metal;
_surface.normal = scanNormal(_surface.position, facing, uv, s.normal, bump);
_surface.ambientOcclusion = s.occlusion * mix(1.0, 0.30, dry) * (0.72 + 0.28 * smoothstep(-0.05, 0.5, soil));
_surface.emission = float4(float3(1.0, 0.20, 0.03) * ember, 1.0);
"""

private let outStone = """
#pragma arguments
float damp;
\(Scans.arguments([.cliff, .gravel, .slate, .castle]))
\(outShared)
ScanTexel s;
float mossy = 0.75, coarse = 0.34;
if (skin == 1u) {
    s = scanRead(\(Scans.maps(.gravel)), uv / 0.9, ux / 0.9, uy / 0.9);
    s.color = s.color * float3(1.16, 1.06, 0.92) * tint;
    mossy = 0.4;
} else if (skin == 2u) {
    s = scanRead(\(Scans.maps(.slate)), uv / 1.5, ux / 1.5, uy / 1.5);
    s.color *= tint;
} else if (skin == 3u) {
    s = scanRead(\(Scans.maps(.castle)), uv / 2.5, ux / 2.5, uy / 2.5);
    s.color *= tint * float3(0.80, 0.80, 0.82);
    bump = 0.8;
} else {
    s = scanRead(\(Scans.maps(.cliff)), uv / 2.4, ux / 2.4, uy / 2.4);
    bump = 0.8;
    float grey = dot(s.color, float3(0.3, 0.6, 0.1));
    float warm = scanHash(floor(float2(tint * 977.0, tint * 313.0))).x;
    s.color = mix(float3(grey), s.color, 0.55) * mix(float3(1.10, 1.0, 0.88), float3(0.95, 1.0, 1.05), warm) * tint * 1.12;
}
float streak = smoothstep(0.52, 0.8, scanNoise(float2((spot.x + spot.z) * 3.1, spot.y * 0.35))) * (1.0 - abs(upright.y));
s.color *= 1.0 - 0.35 * streak * (1.0 - dry);
float ember = 0.0;
\(outFinish)
"""

private let outWood = """
#pragma arguments
float damp;
\(Scans.arguments([.oak, .bark, .thatch, .beam]))
\(outShared)
ScanTexel s;
float mossy = 0.35, coarse = 0.60;
if (skin == 3u || skin == 6u) {
    float k = skin == 6u ? 0.8 : 1.6;
    s = scanVaried(\(Scans.maps(.thatch)), uv / k, ux / k, uy / k, 0.7, float2(0.37, 0.21));
    s.color *= tint * (skin == 6u ? float3(1.55, 1.38, 1.05) : float3(0.92, 0.90, 0.86));
    mossy = skin == 6u ? 0.0 : 0.85;
    bump = 1.5;
    coarse = 0.80;
} else if (skin == 1u) {
    s = scanRead(\(Scans.maps(.bark)), uv / 1.4, ux / 1.4, uy / 1.4);
    s.color = mix(float3(dot(s.color, float3(0.3, 0.6, 0.1))), s.color, 0.35) * tint;
    mossy = 0.7;
} else if (skin == 7u) {
    s = scanRead(\(Scans.maps(.beam)), uv / 0.5, ux / 0.5, uy / 0.5);
    float grey = dot(s.color, float3(0.3, 0.6, 0.1));
    s.color = mix(s.color, float3(grey) * float3(1.06, 1.02, 0.96), (1.0 - dry) * (0.35 + 0.45 * smoothstep(0.2, 0.7, broad))) * tint;
} else if (skin == 2u) {
    float r = length(uv + 0.012 * (tint - 1.0)) + 0.004 * (fine - 0.5) + 0.006 * scanNoise(uv * 40.0);
    float blur = saturate(1.0 - fwidth(r) * 260.0);
    float ring = mix(0.5, 0.5 + 0.5 * sin(r * 1050.0), blur);
    float turnAt = atan2(uv.y, uv.x) + tint * 19.0 + 1.6 * r;
    float gape = abs(fract(turnAt / 6.2832 + 0.05 * scanNoise(uv * 60.0)) - 0.5);
    float check = (1.0 - smoothstep(0.003, 0.008 + 0.03 * saturate(r * 6.0), gape)) * smoothstep(0.004, 0.03, r);
    float hair = smoothstep(0.62, 0.8, scanNoise(float2(turnAt * 9.0, r * 7.0)));
    float stain = scanNoise(uv * 17.0 + tint * 30.0), heart = 1.0 - smoothstep(0.02, 0.085, r);
    float3 cut = mix(float3(0.058, 0.052, 0.045), float3(0.112, 0.099, 0.083), ring * 0.55 + stain * 0.45) * mix(1.0, 0.72, heart);
    s = outPlain(cut * tint * (1.0 - 0.86 * check) * (1.0 - 0.35 * hair), 0.86);
    s.occlusion = 1.0 - 0.6 * check;
} else if (skin == 4u) {
    s = outPlain(mix(float3(0.030, 0.027, 0.026), float3(0.075, 0.036, 0.020), smoothstep(0.35, 0.75, fine * 0.6 + broad * 0.4)), 0.62);
    s.metal = 0.25;
    mossy = 0.0;
} else if (skin == 5u) {
    float weave = 0.5 + 0.25 * sin(uv.x * 900.0) + 0.25 * sin(uv.y * 900.0);
    s = outPlain(float3(0.150, 0.122, 0.086) * tint * (0.75 + 0.35 * mix(0.5, weave, saturate(1.0 - fwidth(uv.x) * 400.0))) * (0.8 + 0.3 * broad), 0.92);
    mossy = 0.0;
} else {
    s = scanRead(\(Scans.maps(.oak)), uv / 2.0, ux / 2.0, uy / 2.0);
    float grey = dot(s.color, float3(0.3, 0.6, 0.1));
    float calm = min(1.0, 0.135 / max(grey, 0.001));
    s.color *= mix(1.0, calm, 0.85);
    grey *= mix(1.0, calm, 0.85);
    float age = (1.0 - dry) * (0.45 + 0.45 * smoothstep(0.2, 0.7, broad));
    s.color = mix(s.color * 0.95, float3(grey) * float3(1.42, 1.38, 1.30), age) * tint;
}
float2 cracks = uv * float2(22.0, 6.5);
float web = abs(scanNoise(cracks) - 0.5) + 0.5 * abs(scanNoise(cracks * 2.3 + 7.0) - 0.5);
float crack = 1.0 - smoothstep(0.02, 0.10, web);
float3 coal = mix(float3(0.013, 0.012, 0.012), float3(0.045, 0.043, 0.042), smoothstep(0.55, 0.9, fine) * 0.6) * (1.0 - 0.6 * crack);
s.color = mix(s.color, coal, smoothstep(0.0, 0.45, saturate(in.outLook.x) * (0.75 + 0.5 * broad)));
s.rough = mix(s.rough, mix(0.42, 0.85, fine), saturate(in.outLook.x));
float ember = saturate(in.outLook.y) * crack * smoothstep(0.50, 0.74, scanNoise(uv * float2(3.0, 1.7) + 11.0)) * (0.7 + 0.3 * sin(scn_frame.time * 1.3 + spot.x * 3.0 + spot.y * 2.0)) * 0.55;
\(outFinish)
"""

private let outEarth = """
#pragma arguments
float damp;
\(Scans.arguments([.mud, .grass, .gravel]))
\(outShared)
ScanTexel s;
float mossy = 0.2, coarse = 0.2;
if (skin == 1u) {
    s = scanRead(\(Scans.maps(.grass)), uv / 2.0, ux / 2.0, uy / 2.0);
} else if (skin == 2u) {
    s = scanRead(\(Scans.maps(.gravel)), uv / 2.0, ux / 2.0, uy / 2.0);
} else {
    s = scanRead(\(Scans.maps(.mud)), uv / 1.3, ux / 1.3, uy / 1.3);
}
s.color *= tint;
float ember = 0.0;
\(outFinish)
"""

private struct OutCells: @unchecked Sendable { let pointer: UnsafeMutablePointer<OutForge> }

final class Outworks: SCNNode {
    let parts: [OutworkPart]
    let ranges: [Range<Int>]
    let posts: [[OutworkPost]]
    private(set) var conditions: [OutworkCondition]
    private(set) var bytes = 0
    private(set) var triangles: [[Int]] = []

    var quality = 1.0 { didSet { if abs(quality - graded) > 0.04 { grade() } } }
    var damp: Double = 0.85 {
        didSet {
            if abs(damp - sent) <= 0.004 { return }
            sent = damp
            materials.forEach { $0.setValue(NSNumber(value: damp), forKey: "damp") }
        }
    }
    private(set) var sent = 0.85

    private struct Fall {
        var part: Int
        var from: OutworkPose
        var to: OutworkPose
        var begin: Double
        var length: Double
    }
    private struct Chunk {
        let node: SCNNode
        let tiers: [SCNGeometry?]
        let radius: Float
    }

    private let origins: [(at: SIMD3<Float>, turn: simd_quatf)]
    private let leaves: [[(part: Int, hinge: SIMD3<Float>, ajar: Float)]]
    private let braced: [Set<Int>]
    private let slots: [Set<Int>]
    private var poses: [OutworkPose]
    private var cells: [SIMD4<Float>]
    private var dirty: Range<Int>?
    private var falls: [Fall] = []
    private var moving: [Bool]
    private var stored: [Int: [OutworkPose]] = [:]
    private var turns: [Int: [Float]] = [:]
    private var shutters: [[Int]]
    private var clock = 0.0
    private var graded = -1.0
    private var materials: [SCNMaterial] = []
    private var chunks: [Chunk] = []
    private var bonds: [Int: [[Int]]] = [:]
    private let map: MTLTexture?

    static let doors: [(building: Int, x: Float, z: Float)] = [(0, 0, 4.2), (0, 0, -4.2), (1, 0.2, 2.65), (2, -0.1, 3.8), (2, -4.8, 0.1), (3, 0, 3.3), (3, 1.475, -3.3), (4, -0.08, 2.15), (5, -2.6, 4.6), (6, 0, 3.3), (7, 0.5, 1.8)]

    var feet: [OutworkPart] {
        parts.filter { p in
            let m = simd_float3x3(p.turn), tall = abs(m.columns.0.y) * p.half.x + abs(m.columns.1.y) * p.half.y + abs(m.columns.2.y) * p.half.z
            let soil = groundHeight(p.centre.x, p.centre.z)
            return p.centre.y - tall < soil + 0.05 && p.centre.y + tall > soil + 0.02
        }
    }

    static let absent: Set<Int> = [2, 4, 5]

    static func ground(_ b: Site.Building) -> Float {
        let q = simd_quatf(angle: Float(b.heading), axis: V3(0, 1, 0))
        var low = Float.infinity, high = -Float.infinity
        for i in 0...4 {
            for j in 0...4 {
                let p = q.act(V3(Float(b.width) * (Float(i) / 4 - 0.5), 0, Float(b.depth) * (Float(j) / 4 - 0.5)))
                let y = groundHeight(Float(b.at.x) + p.x, Float(b.at.z) + p.z)
                low = min(low, y)
                high = max(high, y)
            }
        }
        return min(high, low + 1.6) + 0.04
    }

    override init() {
        let plans = Site.buildings
        var forges = plans.map { b in
            OutForge(b.id, at: V3(Float(b.at.x), Outworks.ground(b), Float(b.at.z)), heading: Float(b.heading), seed: UInt64(b.id) &* 7919 &+ 4111)
        }
        forges.withUnsafeMutableBufferPointer { buffer in
            let cells = OutCells(pointer: buffer.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: plans.count) { i in
                if Outworks.absent.contains(i) { return }
                let f = cells.pointer[i], b = plans[i]
                switch i {
                case 0: f.barn()
                case 1: f.cabin(Float(b.width), Float(b.depth), Float(b.height), hut: false)
                case 2: f.mill()
                case 3: f.farmhouse()
                case 4: f.cabin(Float(b.width), Float(b.depth), Float(b.height), hut: true)
                case 5: f.fold()
                case 6: f.toll()
                default: f.shelter()
                }
                f.settle(i)
            }
        }
        var all: [OutworkPart] = [], spans: [Range<Int>] = [], soils: [Float] = []
        for f in forges {
            let first = all.count
            for var p in f.parts {
                p.id += first
                all.append(p)
            }
            soils += f.bases
            spans.append(first..<all.count)
        }
        parts = all
        ranges = spans
        posts = forges.map(\.posts)
        origins = forges.map { ($0.at, $0.turn) }
        leaves = zip(forges, spans).map { f, r in f.leaves.map { ($0.part + r.lowerBound, $0.hinge, $0.ajar) } }
        braced = zip(forges, spans).map { f, r in Set(f.braced.map { $0 + r.lowerBound }) }
        slots = zip(forges, spans).map { f, r in Set(f.slots.map { $0 + r.lowerBound }) }
        conditions = plans.map { _ in .intact }
        poses = [OutworkPose](repeating: OutworkPose(), count: all.count)
        moving = [Bool](repeating: false, count: all.count)
        shutters = slots.map { $0.sorted() }
        let rows = (all.count + 1023) / 1024
        cells = [SIMD4<Float>](repeating: .zero, count: 1024 * 6 * rows)
        let device = Scans.shared.device ?? MTLCreateSystemDefaultDevice()
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 1024, height: rows * 6, mipmapped: false)
        plan.storageMode = .shared
        plan.usage = .shaderRead
        map = device?.makeTexture(descriptor: plan)
        super.init()
        name = "Outworks"
        for (i, p) in parts.enumerated() {
            let k = i / 1024 * 6144 + i % 1024
            let long = p.half.x >= max(p.half.y, p.half.z) ? 0 : p.half.y >= p.half.z ? 1 : 2
            var unit = V3.zero
            unit[long] = 1
            cells[k] = SIMD4(p.centre, p.half[long])
            cells[k + 1024] = SIMD4(p.turn.act(unit), soils[i])
            cells[k + 5120] = SIMD4(origins[p.building].at, 0)
            write(i)
        }
        materials = makeMaterials()
        assemble(forges, device)
        for b in ranges.indices { set(building: b, .intact) }
        update(time: 0)
        grade()
    }

    required init?(coder: NSCoder) { nil }

    private func makeMaterials() -> [SCNMaterial] {
        let sources: [(String, [Scan])] = [(outStone, [.cliff, .gravel, .slate, .castle]), (outWood, [.oak, .bark, .thatch, .beam]), (outEarth, [.mud, .grass, .gravel])]
        let state = SCNMaterialProperty(contents: map as Any)
        state.mipFilter = .none
        state.minificationFilter = .nearest
        state.magnificationFilter = .nearest
        var made = sources.map { source, scans -> SCNMaterial in
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.shaderModifiers = [.geometry: outGeometry, .surface: source]
            Scans.shared.bind(m, scans)
            m.setValue(state, forKey: "partMap")
            m.setValue(NSNumber(value: damp), forKey: "damp")
            return m
        }
        for drop in ["", "if (uint(outCode.x / 16.0) == 3u) { _geometry.position.y -= 0.14 / \(OutPacked.span); }\n"] {
            let veil = SCNMaterial()
            veil.lightingModel = .constant
            veil.colorBufferWriteMask = []
            veil.writesToDepthBuffer = false
            veil.shaderModifiers = [.geometry: outGeometry + "\n" + drop]
            veil.setValue(state, forKey: "partMap")
            made.append(veil)
        }
        bytes += map?.allocatedSize ?? 0
        return made
    }

    private func split(_ solid: OutSolid) -> [OutSolid] {
        if solid.vertices.count < 65536 { return [solid] }
        var out = [OutSolid()], moved: [UInt32: UInt32] = [:]
        for t in stride(from: 0, to: solid.indices.count, by: 3) {
            if out[out.count - 1].vertices.count > 65530 {
                out.append(OutSolid())
                moved.removeAll(keepingCapacity: true)
            }
            let k = out.count - 1
            for i in solid.indices[t..<(t + 3)] {
                if let known = moved[i] { out[k].indices.append(known); continue }
                let id = UInt32(out[k].vertices.count)
                moved[i] = id
                out[k].vertices.append(solid.vertices[Int(i)])
                out[k].indices.append(id)
            }
        }
        return out
    }

    private func assemble(_ forges: [OutForge], _ device: MTLDevice?) {
        guard let device else { return }
        for (b, f) in forges.enumerated() {
            if ranges[b].isEmpty { triangles.append([0, 0, 0, 0]); continue }
            let holder = SCNNode()
            holder.name = b < Site.buildings.count ? Site.buildings[b].name : "outwork \(b)"
            holder.simdPosition = origins[b].at
            holder.simdScale = V3(repeating: OutPacked.span)
            addChildNode(holder)
            var low = V3(repeating: .infinity), high = -low
            for solid in f.solids[0] { for v in solid.vertices { low = simd_min(low, V3(v.x, v.y, v.z)); high = simd_max(high, V3(v.x, v.y, v.z)) } }
            low -= V3(2, 0.5, 2)
            high += V3(2, 0, 2)
            let heart = origins[b].at, bounds = (SCNVector3((low - heart) / OutPacked.span), SCNVector3((high - heart) / OutPacked.span)), radius = simd_distance(low, high) / 2, first = ranges[b].lowerBound
            var count = [0, 0, 0, 0]
            func build(_ solid: OutSolid, _ material: SCNMaterial) -> SCNGeometry? {
                if solid.indices.isEmpty { return nil }
                let vertices = solid.vertices.map { OutPacked($0, heart, first) }
                let stride = MemoryLayout<OutPacked>.stride, n = vertices.count
                guard let buffer = device.makeBuffer(bytes: vertices, length: n * stride, options: .storageModeShared) else { return nil }
                let sources = [SCNGeometrySource(buffer: buffer, vertexFormat: .short4Normalized, semantic: .vertex, vertexCount: n, dataOffset: 0, dataStride: stride),
                               SCNGeometrySource(buffer: buffer, vertexFormat: .char4Normalized, semantic: .normal, vertexCount: n, dataOffset: 8, dataStride: stride),
                               SCNGeometrySource(buffer: buffer, vertexFormat: .uchar4Normalized, semantic: .color, vertexCount: n, dataOffset: 12, dataStride: stride),
                               SCNGeometrySource(buffer: buffer, vertexFormat: .short2Normalized, semantic: .texcoord, vertexCount: n, dataOffset: 16, dataStride: stride)]
                let element = n < 65536 ? SCNGeometryElement(indices: solid.indices.map { UInt16($0) }, primitiveType: .triangles) : SCNGeometryElement(indices: solid.indices, primitiveType: .triangles)
                bytes += n * stride + solid.indices.count * (n < 65536 ? 2 : 4)
                let shape = SCNGeometry(sources: sources, elements: [element])
                shape.materials = [material]
                shape.boundingBox = bounds
                return shape
            }
            for make in 0..<3 {
                let tiers = (0..<OutForge.tiers).map { t -> SCNGeometry? in
                    count[t] += f.solids[t][make].indices.count / 3
                    return build(t == 0 ? split(f.solids[0][make])[0] : f.solids[t][make], materials[make])
                }
                for piece in split(f.solids[0][make]).dropFirst() {
                    guard let shape = build(piece, materials[make]) else { continue }
                    let node = SCNNode(geometry: shape)
                    node.castsShadow = false
                    holder.addChildNode(node)
                    chunks.append(Chunk(node: node, tiers: [shape, nil, nil, nil], radius: radius))
                }
                guard let near = tiers[0] else { continue }
                let node = SCNNode(geometry: near)
                node.castsShadow = false
                holder.addChildNode(node)
                chunks.append(Chunk(node: node, tiers: tiers, radius: radius))
                if make < 2, let far = tiers[2]?.copy() as? SCNGeometry {
                    far.materials = [materials[3 + make]]
                    let shade = SCNNode(geometry: far)
                    shade.name = "shade"
                    holder.addChildNode(shade)
                }
            }
            triangles.append(count)
        }
    }

    private func grade() {
        graded = quality
        let coarse = Float(1 + 0.8 * (1 - max(0, min(1, quality))))
        for c in chunks {
            func when(_ metres: Float) -> CGFloat { CGFloat(1.834 * c.radius / (metres * coarse)) }
            let lone = c.tiers[1] == nil && c.tiers[2] == nil && c.tiers[3] == nil
            c.node.geometry?.levelsOfDetail = lone ? [SCNLevelOfDetail(geometry: nil, screenSpaceRadius: when(0.015))]
                : zip(c.tiers[1...], [Float(0.015), 0.05, 0.14]).map { SCNLevelOfDetail(geometry: $0, screenSpaceRadius: when($1)) } + [SCNLevelOfDetail(geometry: nil, screenSpaceRadius: 2.2)]
        }
    }

    private func write(_ i: Int) {
        let p = poses[i], k = i / 1024 * 6144 + i % 1024
        cells[k + 2048] = SIMD4(p.offset, p.gone ? 1 : 0)
        cells[k + 3072] = p.turn.vector.w < 0 ? -p.turn.vector : p.turn.vector
        cells[k + 4096] = SIMD4(p.char, p.heat, p.sag, p.soot)
        dirty = dirty.map { min($0.lowerBound, i)..<max($0.upperBound, i + 1) } ?? i..<(i + 1)
    }

    func pose(_ part: Int) -> OutworkPose { poses[part] }

    func setPose(_ part: Int, _ pose: OutworkPose) {
        guard poses.indices.contains(part), poses[part] != pose else { return }
        poses[part] = pose
        write(part)
    }

    func set(building: Int, _ condition: OutworkCondition, falling: Bool = false) {
        guard ranges.indices.contains(building), !ranges[building].isEmpty else { return }
        conditions[building] = condition
        let range = ranges[building], goal = target(building, condition)
        falls.removeAll { range.contains($0.part) }
        for i in range { moving[i] = false }
        for (k, i) in range.enumerated() {
            let from = poses[i], to = goal[k]
            let drop = from.offset.y - to.offset.y
            if falling && !from.gone && (drop > 0.05 || simd_distance(from.offset, to.offset) > 0.05) && !to.gone {
                let late = Double(Bedrock.noise(Float(i) * 1.7, 4)) * 1.6 + Double(max(0, 6 - parts[i].centre.y + origins[building].at.y)) * 0.18
                moving[i] = true
                falls.append(Fall(part: i, from: from, to: to, begin: clock + late, length: Double(max(0.25, (2 * max(0.1, drop) / 9.81).squareRoot()))))
            } else {
                setPose(i, to)
            }
        }
    }

    private var ends: [Int: [OutworkPose]] = [:]
    private var harm: [Int: (char: Float, loss: Float)] = [:]
    private var held: [Int: Bool] = [:]
    private var cut: [Int: Double] = [:]

    func follow(building b: Int, holder: Bool?, loopholes: Double, fire: Double, standing: Double) {
        guard ranges.indices.contains(b), !ranges[b].isEmpty else { return }
        let kept = holder != nil, old = harm[b] ?? (0, 0)
        let loss = Float(max(0, min(1, 1 - standing))), char = fire > 0.02 ? min(1, max(old.char, loss * 1.6 + Float(fire) * 0.25)) : old.char
        if loss < 0.004 && char < 0.01 {
            if old.loss > 0 || old.char > 0 || held[b] != kept || harm[b] == nil {
                harm[b] = (0, 0)
                held[b] = kept
                set(building: b, kept ? .garrisoned : .intact)
            }
            open(b, loopholes)
            return
        }
        if held[b] == kept && abs(loss - old.loss) < 0.006 && abs(char - old.char) < 0.02 { return }
        held[b] = kept
        harm[b] = (char, loss)
        conditions[b] = .burnt
        let range = ranges[b], first = range.lowerBound
        if ends[b] == nil { ends[b] = target(b, char > 0.05 ? .burnt : .ruined) }
        let goal = ends[b]!, order = release(b), begin = target(b, kept ? .garrisoned : .intact)
        for i in range {
            let k = i - first, now = poses[i], end = goal[k]
            let burning = parts[i].kind == .stone || parts[i].kind == .slate || parts[i].kind == .fixed ? 0 : 1 as Float
            let catching = max(0, min(1, char * 1.5 - order[k] * 0.5))
            if loss >= order[k] {
                if now.gone == end.gone && simd_distance(now.offset, end.offset) < 0.01 { setPose(i, end); continue }
                if moving[i] { continue }
                if end.gone || simd_distance(end.offset, now.offset) < 0.05 { setPose(i, end); continue }
                let drop = now.offset.y - end.offset.y
                moving[i] = true
                falls.append(Fall(part: i, from: now, to: end, begin: clock + Double(Bedrock.noise(Float(i) * 1.7, 4)) * 1.2, length: Double(max(0.25, (2 * max(0.1, drop) / 9.81).squareRoot()))))
            } else {
                var p = begin[k]
                p.char = max(now.char, end.char * catching * burning)
                p.soot = max(now.soot, end.soot * char)
                p.heat = burning * Float(max(0, min(1, fire))) * (p.char > 0.25 ? 0.5 : 0)
                p.sag = parts[i].half.x > 0.8 ? 0.10 * catching * burning * Bedrock.noise(Float(i) * 0.7, 2) : 0
                setPose(i, p)
            }
        }
        open(b, loopholes)
    }

    private func open(_ b: Int, _ amount: Double) {
        guard conditions[b] == .intact || conditions[b] == .garrisoned, cut[b] != amount || conditions[b] == .intact else { return }
        cut[b] = conditions[b] == .intact ? nil : amount
        let count = Int((Double(slots[b].count) * max(0, min(1, amount))).rounded())
        for (k, i) in shutters[b].enumerated() {
            var p = poses[i]
            p.gone = conditions[b] == .intact || k < count
            setPose(i, p)
        }
    }

    func reset() {
        falls = []
        harm = [:]
        held = [:]
        cut = [:]
        ends = [:]
        for b in ranges.indices { set(building: b, .intact) }
    }

    func update(time: Double, wind: SIMD2<Float> = .zero) {
        clock = time
        if !falls.isEmpty {
            var k = 0
            while k < falls.count {
                let f = falls[k], t = (time - f.begin) / f.length
                if t >= 1 {
                    setPose(f.part, f.to)
                    moving[f.part] = false
                    falls.swapAt(k, falls.count - 1)
                    falls.removeLast()
                    continue
                }
                k += 1
                if t <= 0 { continue }
                var p = f.to
                let s = Float(t)
                p.offset = f.from.offset + (f.to.offset - f.from.offset) * V3(s, s * s, s)
                p.turn = simd_slerp(f.from.turn, f.to.turn, s * s * (3 - 2 * s))
                p.char = f.from.char + (f.to.char - f.from.char) * s
                setPose(f.part, p)
            }
        }
        guard let map, let range = dirty else { return }
        dirty = nil
        let first = range.lowerBound / 1024, last = (range.upperBound - 1) / 1024
        cells.withUnsafeBytes { raw in
            for block in first...last {
                map.replace(region: MTLRegionMake2D(0, block * 6, 1024, 6), mipmapLevel: 0, withBytes: raw.baseAddress! + block * 6144 * 16, bytesPerRow: 1024 * 16)
            }
        }
    }

    func warm() {
        let kept: [OutworkCondition] = [.intact, .garrisoned, .burnt, .ruined], count = ranges.count
        var links = [[[Int]]](repeating: [], count: count)
        var made = [[OutworkPose]](repeating: [], count: count * kept.count)
        links.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: count) { out[$0] = contacts($0) }
        }
        for b in ranges.indices { bonds[b] = links[b] }
        made.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: count * kept.count) { out[$0] = plan($0 / kept.count, kept[$0 % kept.count]) }
        }
        for b in ranges.indices { _ = release(b); for (k, c) in kept.enumerated() { stored[b * 8 + c.rawValue] = made[b * kept.count + k] } }
        bytes += made.reduce(0) { $0 + $1.count * MemoryLayout<OutworkPose>.stride }
        bonds = [:]
    }

    private func target(_ b: Int, _ condition: OutworkCondition) -> [OutworkPose] {
        if let known = stored[b * 8 + condition.rawValue] { return known }
        let made = plan(b, condition)
        if condition != .damaged { stored[b * 8 + condition.rawValue] = made }
        return made
    }

    private func release(_ b: Int) -> [Float] {
        if let known = turns[b] { return known }
        let range = ranges[b], back = origins[b].turn.inverse
        let local = range.map { back.act(parts[$0].centre - origins[b].at).y }, peak = max(1, local.max() ?? 1)
        let made = zip(range, local).map { i, y -> Float in
            let light: Float = parts[i].kind == .thatch || parts[i].kind == .hay || parts[i].kind == .shingle ? -0.22 : 0
            return max(0.03, min(0.97, 0.94 - 0.72 * y / peak + light + 0.10 * (Bedrock.noise(Float(i) * 1.31, 8) - 0.5)))
        }
        turns[b] = made
        return made
    }

    func supports(_ building: Int) -> [[Int]] {
        if let known = bonds[building] { return known }
        let made = contacts(building)
        bonds[building] = made
        return made
    }

    private func contacts(_ building: Int) -> [[Int]] {
        let range = ranges[building], own = Array(parts[range]), n = own.count
        var samples: [[V3]] = [], lows: [V3] = [], highs: [V3] = [], reach: [Float] = []
        for p in own {
            var points: [V3] = []
            let steps = (0..<3).map { max(1, min(24, Int((p.half[$0] * 2 / 0.3).rounded(.up)))) }
            for i in 0...steps[0] { for j in 0...(p.half.y > 0.12 ? steps[1] : 0) { for k in 0...(p.half.z > 0.12 ? steps[2] : 0) {
                let q = V3(Float(i) / Float(steps[0]) * 2 - 1, p.half.y > 0.12 ? Float(j) / Float(steps[1]) * 2 - 1 : 0, p.half.z > 0.12 ? Float(k) / Float(steps[2]) * 2 - 1 : 0)
                points.append(p.centre + p.turn.act(q * p.half))
            } } }
            let r = min(p.half.x, p.half.y, p.half.z) + 0.07
            samples.append(points)
            reach.append(p.half.y > 0.12 && p.half.z > 0.12 ? 0.07 : r)
            lows.append(points.reduce(V3(repeating: .infinity), simd_min) - V3(repeating: r))
            highs.append(points.reduce(V3(repeating: -.infinity), simd_max) + V3(repeating: r))
        }
        var grid: [SIMD2<Int32>: [Int]] = [:]
        func spread(_ i: Int, _ body: (SIMD2<Int32>) -> Void) {
            for x in Int32(floor(lows[i].x))...Int32(floor(highs[i].x)) { for z in Int32(floor(lows[i].z))...Int32(floor(highs[i].z)) { body(SIMD2(x, z)) } }
        }
        for i in 0..<n { spread(i) { grid[$0, default: []].append(i) } }
        var out = [Set<Int>](repeating: [], count: n)
        for i in 0..<n {
            var seen: Set<Int> = [i]
            spread(i) { cell in
                for j in grid[cell]! where seen.insert(j).inserted {
                    if any(lows[i] .> highs[j]) || any(lows[j] .> highs[i]) || out[i].contains(j) { continue }
                    let b = own[j], back = b.turn.inverse, limit = b.half + V3(repeating: reach[i])
                    if samples[i].contains(where: { all(simd_abs(back.act($0 - b.centre)) .<= limit) }) {
                        out[i].insert(j)
                        out[j].insert(i)
                    }
                }
            }
        }
        return out.map { $0.sorted() }
    }

    func standing(_ building: Int, _ keep: (Int) -> Bool) -> Set<Int> {
        let range = ranges[building], links = supports(building), own = Array(parts[range])
        let extents = own.map { p -> Float in let m = simd_float3x3(p.turn); return abs(m.columns.0.y) * p.half.x + abs(m.columns.1.y) * p.half.y + abs(m.columns.2.y) * p.half.z }
        var held: Set<Int> = [], queue: [Int] = []
        func pinned(_ i: Int) -> Bool {
            switch own[i].kind {
            case .post, .beam, .brace, .rafter, .purlin, .sill, .plank, .floor: true
            default: false
            }
        }
        for i in own.indices where keep(i) && own[i].centre.y - extents[i] < groundHeight(own[i].centre.x, own[i].centre.z) + 0.16 {
            held.insert(i)
            queue.append(i)
        }
        while let i = queue.popLast() {
            for j in links[i] where !held.contains(j) && keep(j) && (pinned(i) && pinned(j) || own[i].centre.y - extents[i] < own[j].centre.y + 0.02) {
                held.insert(j)
                queue.append(j)
            }
        }
        return held
    }

    private func plan(_ b: Int, _ condition: OutworkCondition) -> [OutworkPose] {
        let range = ranges[b], own = Array(parts[range]), first = range.lowerBound
        var out = [OutworkPose](repeating: OutworkPose(), count: own.count)
        let origin = origins[b], back = origin.turn.inverse, site = Site.buildings[b]
        let hx = Float(site.width) / 2, hz = Float(site.depth) / 2
        var dice = OutDice(state: UInt64(b * 97 + condition.rawValue * 13 + 5))
        for i in braced[b] { out[i - first].gone = condition != .garrisoned }
        for i in slots[b] { out[i - first].gone = true }
        if condition == .garrisoned { return out }
        for l in leaves[b] {
            let spin = simd_quatf(angle: l.ajar, axis: V3(0, 1, 0))
            let mid = back.act(own[l.part - first].centre - origin.at)
            out[l.part - first].turn = spin
            out[l.part - first].offset = origin.turn.act(l.hinge + spin.act(mid - l.hinge) - mid)
        }
        if condition == .intact { return out }

        let local = own.map { back.act($0.centre - origin.at) }
        let peak = local.map(\.y).max() ?? 3
        var fallen = Set<Int>(), lost = Set<Int>()
        let strike = V3(hx * 0.42, min(peak * 0.62, 5), hz * 0.62), blast: Float = b == 0 ? 2.5 : b == 7 ? 1.2 : 1.9
        for i in own.indices where !out[i].gone {
            let p = local[i], luck = dice.unit(), kind = own[i].kind
            switch condition {
            case .damaged:
                let near = simd_distance(p, strike) / blast + (luck - 0.5) * 0.35
                if near < 1 {
                    if kind == .thatch || kind == .hay || kind == .shingle, luck < 0.45 { lost.insert(i) } else if kind != .sill { fallen.insert(i) }
                } else if near < 1.7 && kind != .stone && kind != .slate {
                    out[i].sag = own[i].half.x > 0.8 ? 0.07 * (1.7 - near) * dice.unit() : 0
                }
                if kind == .door && luck < 0.4 { fallen.insert(i) }
            case .burnt:
                let up = p.y / max(1, peak)
                func burn(_ stay: Float, _ drop: Float, _ depth: Float) {
                    out[i].char = depth
                    out[i].heat = dice.unit() < 0.12 ? dice.span(0.2, 0.5) : 0
                    if luck > stay + drop { lost.insert(i) } else if luck > stay { fallen.insert(i) } else { out[i].sag = own[i].half.x > 1 ? dice.span(0, 0.12) : 0 }
                }
                switch kind {
                case .thatch: burn(0, 0.12, 1)
                case .shingle: burn(0.02, 0.2, 1)
                case .slate: luck < 0.75 ? _ = fallen.insert(i) : { _ = lost.insert(i) }(); out[i].soot = 0.7
                case .rafter: burn(0.18, 0.5, 0.95)
                case .purlin: burn(0.2, 0.6, 0.95)
                case .beam: burn(up > 0.35 ? 0.42 : 0.85, 0.5, 0.88)
                case .post: burn(0.82, 0.15, 0.82)
                case .brace: burn(0.5, 0.25, 0.9)
                case .sill: burn(1, 0, 0.6)
                case .plank: burn(max(0, 0.55 - up * 1.5), 0.3, 0.95)
                case .log: burn(p.y < 0.8 + 1.5 * outNoise(p.x * 0.5 + 3, p.z * 0.5) ? 1 : 0, 0.55, 0.92)
                case .floor: burn(0.35, 0.25, 0.95)
                case .door: burn(0.1, 0.5, 0.95)
                case .shutter: burn(0.08, 0.3, 0.95)
                case .hay: burn(0.35, 0, 1); out[i].offset.y -= own[i].half.y * 1.1
                case .tool, .barricade, .loophole: burn(0.25, 0.3, 0.95)
                case .stone:
                    out[i].soot = min(1, 0.25 + up * 1.2) * dice.span(0.5, 1)
                    if p.y > 0.5 * peak && luck < 0.18 { fallen.insert(i) }
                case .fixed: break
                }
            case .ruined:
                let left = 0.45 + 1.7 * outNoise(p.x * 0.42 + 7, p.z * 0.42 + Float(b) * 9)
                switch kind {
                case .stone: if p.y > left { luck < 0.93 ? _ = fallen.insert(i) : { _ = lost.insert(i) }() }
                case .thatch, .hay: if p.y > 0.9 { luck < 0.6 ? _ = fallen.insert(i) : { _ = lost.insert(i) }() }
                case .sill, .floor: if p.y > 1 { fallen.insert(i) }
                case .post: if luck < 0.6 { fallen.insert(i) }
                default: if p.y > 0.9 || luck < 0.4 { luck < 0.8 ? _ = fallen.insert(i) : { _ = lost.insert(i) }() }
                }
            default: break
            }
        }
        var held = standing(b) { !fallen.contains($0) && !lost.contains($0) && !out[$0].gone }
        let links = supports(b)
        for _ in 0..<8 {
            var dropped = false
            for i in held.sorted() where own[i].half.x > 0.8 && [.rafter, .purlin, .beam, .brace].contains(own[i].kind) {
                let axis = own[i].turn.act(V3(1, 0, 0))
                if abs(axis.y) > 0.93 { continue }
                var low: Float = 1, high: Float = -1
                for j in links[i] where held.contains(j) && (own[j].kind != .rafter || own[i].kind != .rafter || local[j].y >= local[i].y - 0.4) {
                    let other = own[j].turn.act(V3(1, 0, 0)), reach = own[j].half.x, gap = own[j].centre - own[i].centre
                    let c = simd_dot(axis, other), spread = 1 - c * c
                    let run = spread > 0.01 ? max(-reach, min(reach, (c * simd_dot(gap, axis) - simd_dot(gap, other)) / spread)) : 0
                    let t = simd_dot(gap + other * run, axis) / own[i].half.x
                    low = min(low, t)
                    high = max(high, t)
                }
                if low > -0.15 || high < 0.15 {
                    held.remove(i)
                    fallen.insert(i)
                    dropped = true
                }
            }
            if !dropped { break }
            held = standing(b) { held.contains($0) }
        }
        for i in own.indices where !held.contains(i) && !lost.contains(i) && !out[i].gone { fallen.insert(i) }
        for i in lost { out[i].gone = true }

        let cell: Float = 0.2, nx = Int((hx + 6) * 2 / cell), nz = Int((hz + 6) * 2 / cell)
        var pile = [Float](repeating: 0, count: nx * nz)
        for j in 0..<nz {
            for i in 0..<nx {
                let x = (Float(i) + 0.5) * cell - hx - 6, z = (Float(j) + 0.5) * cell - hz - 6, w = origin.turn.act(V3(x, 0, z)) + origin.at
                pile[j * nx + i] = groundHeight(w.x, w.z) - origin.at.y
            }
        }
        func slot(_ x: Float, _ z: Float) -> Int { min(nz - 1, max(0, Int((z + hz + 6) / cell))) * nx + min(nx - 1, max(0, Int((x + hx + 6) / cell))) }
        for i in held.sorted() where own[i].kind == .stone || own[i].kind == .sill || own[i].kind == .log || own[i].kind == .floor {
            let m = simd_float3x3(back * own[i].turn), h = own[i].half
            var u: Float = -1
            while u <= 1 { var v: Float = -1; while v <= 1 {
                let o = local[i] + m.columns.0 * (h.x * u) + m.columns.2 * (h.z * v), s = slot(o.x, o.z)
                pile[s] = max(pile[s], local[i].y + h.y)
                v += max(0.1, cell / max(0.05, h.z) / 1.2)
            }; u += max(0.05, cell / max(0.05, h.x) / 1.2) }
        }
        for i in fallen.sorted(by: { (local[$0].y, $0) < (local[$1].y, $1) }) {
            let h = own[i].half, order = [0, 1, 2].sorted { h[$0] > h[$1] }
            let long = h[order[0]], thin = h[order[2]], mid = h[order[1]]
            let rest = simd_float3x3(back * own[i].turn)
            var a = rest[order[0]]
            a.y = 0
            a = simd_length(a) > 0.2 ? simd_normalize(a) : V3(cos(Float(i)), 0, sin(Float(i)))
            let loose = own[i].kind == .stone || own[i].kind == .slate
            a = simd_quatf(angle: dice.span(-1, 1) * (loose ? 3 : 0.5), axis: V3(0, 1, 0)).act(a)
            var at = local[i]
            let fall = max(0, at.y), away = simd_length(V2(at.x / hx, at.z / hz)) > 0.7 ? V2(at.x, at.z) / max(0.1, simd_length(V2(at.x, at.z))) : .zero
            let throwOut: Float = loose ? (dice.unit() < 0.6 ? 1 : -1) * dice.span(0.1, 0.45) * (1 + fall * 0.35) : dice.span(-0.3, 0.25) * fall * 0.4
            at.x += away.x * throwOut + dice.span(-0.3, 0.3) * (loose ? 1 : fall * 0.25)
            at.z += away.y * throwOut + dice.span(-0.3, 0.3) * (loose ? 1 : fall * 0.25)
            let samples = (0..<7).map { Float($0) / 3 - 1 }
            let side = V3(-a.z, 0, a.x), start = at, reach = min(2.0, max(0.5, long * 0.75))
            var tops: [Float] = [], best = Float.infinity
            for go in 0..<6 {
                let far = Float(go) * 0.45, try_ = start + V3(dice.span(-far, far), 0, dice.span(-far, far))
                let found = samples.map { s -> Float in
                    [Float(-0.7), 0, 0.7].map { t in let q = try_ + a * (long * s) + side * (mid * t); return pile[slot(q.x, q.z)] }.max()!
                }
                let floor = found.min()!
                let score = floor + 0.15 * Float(go)
                if score < best {
                    best = score
                    at = try_
                    tops = found.map { $0 > floor + reach ? floor : $0 }
                }
                if floor < 0.9 { break }
            }
            var y = tops[3], tilt: Float = 0
            for m in 0...3 { for n in 3...6 where n > m {
                let run = samples[n] - samples[m], rate = (tops[n] - tops[m]) / run, here = tops[m] - rate * samples[m]
                if here > y - 1e-4 && abs(rate) < long * 0.9 { y = here; tilt = rate }
            } }
            let slope = tilt / max(0.05, long)
            let axis = simd_normalize(a + V3(0, slope, 0)), flat = simd_normalize(simd_cross(axis, simd_cross(V3(0, 1, 0), axis)))
            var goal = simd_float3x3()
            goal[order[0]] = axis
            goal[order[2]] = flat
            goal[order[1]] = simd_cross(axis, flat)
            if goal.determinant < 0 { goal[order[1]] = -goal[order[1]] }
            let soft: Float = own[i].kind == .thatch || own[i].kind == .hay ? 0.45 : 0.85
            let centre = V3(at.x, y + thin * 0.92, at.z)
            for (s, _) in zip(samples, tops) { for t: Float in [-0.7, 0, 0.7] {
                let q = at + a * (long * s) + side * (mid * t), k = slot(q.x, q.z)
                let under = y + tilt * s
                if under < pile[k] + 0.22 { pile[k] = max(pile[k], under + thin * 2 * soft) }
            } }
            let rough = simd_quatf(angle: dice.span(-0.16, 0.16), axis: axis)
            out[i].turn = simd_normalize(origin.turn * rough * simd_quatf(goal) * own[i].turn.inverse)
            out[i].offset = origin.turn.act(centre) + origin.at - own[i].centre
        }
        return out
    }
}

func makeOutworks() -> Outworks { Outworks() }

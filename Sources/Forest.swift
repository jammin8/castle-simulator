import AppKit
import Metal
import SceneKit
import simd

struct ForestSite {
    var height: Float
    var normal = SIMD3<Float>(0, 1, 0)
    var slope: Float = 0
    var moisture: Float = 0.4
    var shelter: Float = 0.6
    var scree: Float = 0
    var snow: Float = 0
    var cliff: Float = 99
    var open: Float = 1
    var cut: Float = 0
    var ancient: Float = 0
    var lid: Float = 99
}

struct ForestView {
    var eye: SIMD3<Float>
    var right: SIMD3<Float>
    var up: SIMD3<Float>
    var ahead: SIMD3<Float>
    var lens: Float
    var aspect: Float
    var pixels: Float

    init(_ node: SCNNode, width: Float, height: Float) {
        let m = node.simdWorldTransform
        eye = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        right = simd_normalize(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z))
        up = simd_normalize(SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z))
        ahead = -simd_normalize(SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
        let camera = node.camera
        let angle = Float(camera?.fieldOfView ?? 48) * .pi / 180
        aspect = width / max(1, height)
        lens = camera?.projectionDirection == .horizontal ? tan(angle / 2) / aspect : tan(angle / 2)
        pixels = height / (2 * lens)
    }
}

struct ForestDice {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 ^ 0xD1B54A32D192ED03 }
    mutating func next() -> Float {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Float((z ^ (z >> 31)) >> 40) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * next() }
    mutating func pick(_ n: Int) -> Int { min(n - 1, Int(next() * Float(n))) }
}

func forestStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

func forestNoise(_ x: Float, _ z: Float) -> Float {
    let i = floor(x), j = floor(z), u = x - i, v = z - j
    func hash(_ a: Float, _ b: Float) -> Float {
        var n = UInt32(bitPattern: Int32(a)) &* 1597334677 ^ UInt32(bitPattern: Int32(b)) &* 3812015801
        n = (n ^ (n >> 15)) &* 2246822519
        return Float((n ^ (n >> 13)) & 0xFFFF) / 65535
    }
    let s = u * u * (3 - 2 * u), t = v * v * (3 - 2 * v)
    let low = hash(i, j) + (hash(i + 1, j) - hash(i, j)) * s, high = hash(i, j + 1) + (hash(i + 1, j + 1) - hash(i, j + 1)) * s
    return low + (high - low) * t
}

enum ForestSkin: Int { case leaf, pine, fir, wood, litter }

struct ForestVertex {
    var p: SIMD3<Float>
    var n: SIMD3<Float>
    var uv: SIMD2<Float>
    var shade: Float = 1
    var reach: Float = 0
    var phase: Float = 0
    var flutter: Float = 0
    var skin: ForestSkin = .leaf
}

struct ForestCell {
    var x: Float, y: Float, w: Float, h: Float
    init(_ x: Float, _ y: Float, _ w: Float, _ h: Float) { (self.x, self.y, self.w, self.h) = (x, y, w, h) }
    func at(_ u: Float, _ v: Float) -> SIMD2<Float> {
        let edge: Float = 5
        return SIMD2((x + edge + (w - 2 * edge) * u) / 2048, (y + edge + (h - 2 * edge) * v) / 3072)
    }
}

enum ForestAtlas {
    static let sprays = (0..<4).map { ForestCell(Float($0) * 512, 0, 512, 512) }
    static let firs = [ForestCell(0, 512, 1024, 512), ForestCell(1024, 512, 1024, 512), ForestCell(0, 1024, 1024, 512), ForestCell(1024, 1024, 1024, 512)]
    static let pines = [ForestCell(0, 1536, 1024, 512), ForestCell(1024, 1536, 1024, 512)]
    static let clumps = (0..<3).map { ForestCell(Float($0) * 512, 2048, 512, 512) }
    static let fern = ForestCell(1536, 2048, 512, 512)
    static let dead = ForestCell(0, 2560, 1024, 512)
    static let grass = [ForestCell(1024, 2560, 512, 512), ForestCell(1536, 2560, 512, 512)]
}

struct ForestMesh {
    var points: [ForestVertex] = []
    var quads: Int { points.count / 4 }

    mutating func quad(_ a: ForestVertex, _ b: ForestVertex, _ c: ForestVertex, _ d: ForestVertex) {
        points.append(a)
        points.append(b)
        points.append(c)
        points.append(d)
    }

    mutating func card(_ p: [SIMD3<Float>], _ n: SIMD3<Float>, _ uv: [SIMD2<Float>], shade: Float = 1, reach: [Float] = [0, 0, 0, 0], flutter: [Float] = [0, 0, 0, 0], phase: Float = 0, skin: ForestSkin = .leaf) {
        let v = (0..<4).map { ForestVertex(p: p[$0], n: n, uv: uv[$0], shade: shade, reach: reach[$0], phase: phase, flutter: flutter[$0], skin: skin) }
        quad(v[0], v[1], v[2], v[3])
    }

    mutating func tube(_ path: [SIMD3<Float>], _ radii: [Float], _ sides: Int, _ skin: ForestSkin, shade: Float = 1, twist: Float = 0, swell: ((Float, Int) -> Float)? = nil, reach: [Float]? = nil, phase: Float = 0) {
        var long: Float = 0
        var rings: [[ForestVertex]] = []
        for i in path.indices {
            if i > 0 { long += simd_length(path[i] - path[i - 1]) }
            let along = simd_normalize(path[min(i + 1, path.count - 1)] - path[max(0, i - 1)])
            let u = simd_normalize(simd_cross(along, abs(along.y) > 0.8 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))), v = simd_cross(along, u)
            let round = max(1, (radii[0] * 2 * .pi / 2).rounded(.up)) * 0.5
            rings.append((0...sides).map { k in
                let a = Float(k) / Float(sides) * 2 * .pi + twist
                let n = u * cos(a) + v * sin(a)
                let r = radii[i] * (swell?(a, i) ?? 1)
                return ForestVertex(p: path[i] + n * r, n: n, uv: SIMD2(Float(k) / Float(sides) * round * 2, long) / 32, shade: shade, reach: reach?[i] ?? 0, phase: phase, flutter: 0, skin: skin)
            })
        }
        for i in 1..<rings.count {
            for k in 0..<sides { quad(rings[i - 1][k], rings[i - 1][k + 1], rings[i][k + 1], rings[i][k]) }
        }
    }

    mutating func cap(_ center: SIMD3<Float>, _ axis: SIMD3<Float>, _ radius: Float, _ sides: Int, twist: Float = 0, swell: ((Float) -> Float)? = nil) {
        let u = simd_normalize(simd_cross(axis, abs(axis.y) > 0.8 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))), v = simd_cross(axis, u)
        func rim(_ k: Int) -> ForestVertex {
            let a = Float(k) / Float(sides) * 2 * .pi + twist
            let r = radius * (swell?(a) ?? 1)
            return ForestVertex(p: center + (u * cos(a) + v * sin(a)) * r, n: axis, uv: SIMD2(cos(a), sin(a)) * r * 0.4 + 0.5, shade: 1, skin: .wood)
        }
        let middle = ForestVertex(p: center, n: axis, uv: SIMD2(0.5, 0.5), shade: 1, skin: .wood)
        for k in stride(from: 0, to: sides, by: 2) { quad(middle, rim(k), rim(k + 1), rim(k + 2)) }
    }

    mutating func add(_ other: ForestMesh, _ move: (ForestVertex) -> ForestVertex) { points += other.points.map(move) }
}

enum ForestBough {
    static let fir = (0..<4).map { makeFir($0) }
    static let pine = (0..<2).map { makePine($0) }
    static let dead = makeDead()
    static let half: Float = 0.38

    private static func spray(_ m: inout ForestMesh, _ at: SIMD3<Float>, _ dir: SIMD3<Float>, _ size: Float, _ roll: Float, _ cell: ForestCell, _ shade: Float, _ dice: inout ForestDice) {
        let along = simd_normalize(dir)
        var side = simd_cross(SIMD3(0, 1, 0), along)
        side = simd_length(side) < 0.1 ? SIMD3(0, 0, 1) : simd_normalize(side)
        let lift = simd_cross(along, side)
        let across = (side * cos(roll) + lift * sin(roll)) * size * 0.5
        let n = lift * cos(roll) - side * sin(roll)
        let a = at - along * size * 0.06, b = at + along * size * 0.94, flip = dice.next() < 0.5
        let l: Float = flip ? 1 : 0, r: Float = flip ? 0 : 1
        let phase = dice.next()
        m.card([a - across, b - across, b + across, a + across], n.y < 0 ? -n : n, [cell.at(0, l), cell.at(1, l), cell.at(1, r), cell.at(0, r)], shade: shade, reach: [a.x, b.x, b.x, a.x], flutter: [0.1, 1, 1, 0.1], phase: phase)
    }

    static func makeFir(_ seed: Int) -> ForestMesh {
        var dice = ForestDice(seed + 11), m = ForestMesh()
        let sway = dice.span(-0.03, 0.03)
        func axis(_ s: Float) -> SIMD3<Float> { SIMD3(s, 0, sway * sin(s * 3.1)) }
        m.tube([axis(0), axis(0.45), axis(0.93)], [0.011, 0.008, 0.002], 3, .fir, shade: 0.8, reach: [0, 0.45, 0.93])
        let count = 8
        for i in 0..<count {
            let s = 0.10 + 0.76 * (Float(i) + dice.span(-0.25, 0.25)) / Float(count - 1)
            for side in [Float(-1), 1] {
                if dice.next() < 0.07 + (i == 0 ? 0.4 : 0) { continue }
                let angle = dice.span(0.75, 1.05) - 0.25 * s
                let dir = SIMD3(cos(angle), dice.span(-0.32, 0.02), sin(angle) * side)
                let long = (0.30 * pow(1 - s, 0.75) + 0.05) * min(1, 0.55 + s * 2) * dice.span(0.8, 1.15)
                let root = axis(s), n = max(1, Int((long / 0.14).rounded()))
                for k in 0..<n {
                    let t = n == 1 ? 0.12 : Float(k) / Float(n) + 0.05
                    let size = min(0.27, 0.20 + 0.10 * (1 - t)) * dice.span(0.85, 1.2)
                    let fan = n > 1 && k < n - 1 ? (k % 2 == 0 ? Float(0.45) : -0.5) : 0
                    let turn = SIMD3(dir.x * cos(fan) - dir.z * sin(fan), dir.y - 0.12 * t, dir.x * sin(fan) + dir.z * cos(fan))
                    spray(&m, root + dir * long * t, turn, size, dice.span(-0.55, 0.55), ForestAtlas.sprays[dice.pick(4)], 0.72 + 0.28 * s, &dice)
                }
            }
            if i % 2 == 1 { spray(&m, axis(s), SIMD3(0.55, -0.85, dice.span(-0.5, 0.5)), 0.22, dice.span(-1.4, 1.4), ForestAtlas.sprays[dice.pick(4)], 0.6, &dice) }
        }
        spray(&m, axis(0.80), SIMD3(1, 0.02, 0), 0.24, 0, ForestAtlas.sprays[1], 1, &dice)
        spray(&m, axis(0.66), SIMD3(1, 0.05, 0.1), 0.24, 0.9, ForestAtlas.sprays[2], 0.95, &dice)
        return m
    }

    static func makePine(_ seed: Int) -> ForestMesh {
        var dice = ForestDice(seed + 71), m = ForestMesh()
        func axis(_ s: Float) -> SIMD3<Float> { SIMD3(s, 0.05 * s * s, 0.05 * sin(s * 4 + Float(seed) * 2)) }
        m.tube([axis(0), axis(0.4), axis(0.85)], [0.014, 0.010, 0.004], 3, .pine, shade: 0.8, reach: [0, 0.4, 0.85])
        func clump(_ at: SIMD3<Float>, _ dir: SIMD3<Float>, _ size: Float, _ shade: Float) {
            let roll = dice.span(0, 3)
            for k in 0..<2 { spray(&m, at, dir, size, roll + Float(k) * 1.6, ForestAtlas.clumps[dice.pick(3)], shade, &dice) }
        }
        for i in 0..<5 {
            let s = 0.28 + 0.55 * Float(i) / 4 + dice.span(-0.04, 0.04)
            let side: Float = i % 2 == 0 ? 1 : -1, long = 0.26 * (1.15 - s) + 0.05
            let dir = simd_normalize(SIMD3(0.75, dice.span(0.1, 0.5), side * dice.span(0.6, 1)))
            let tip = axis(s) + dir * long
            m.tube([axis(s), tip], [0.006, 0.003], 2, .pine, shade: 0.8, reach: [s, s + 0.1])
            clump(tip - dir * 0.05, dir, dice.span(0.26, 0.34), 0.75 + 0.25 * s)
            if dice.next() < 0.7 { clump(axis(s) + dir * long * 0.4, SIMD3(dir.x, dir.y + 0.4, -dir.z * 0.4), dice.span(0.22, 0.29), 0.7) }
        }
        clump(axis(0.76), SIMD3(1, 0.25, 0), 0.32, 1)
        return m
    }

    static func makeDead() -> ForestMesh {
        var dice = ForestDice(5), m = ForestMesh()
        func axis(_ s: Float) -> SIMD3<Float> { SIMD3(s, -0.15 * s * s + 0.012 * sin(s * 13), 0.018 * sin(s * 9)) }
        m.tube([0, 0.3, 0.62, 0.86, 1].map(axis), [0.012, 0.009, 0.006, 0.0035, 0.0008], 3, .wood, shade: 0.8, reach: [0, 0.3, 0.62, 0.86, 1])
        func strip(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ w0: Float, _ w1: Float, _ s: Float) {
            let along = simd_normalize(b - a), side = simd_normalize(simd_cross(along, SIMD3(dice.span(-0.5, 0.5), 1, dice.span(-0.5, 0.5))))
            let n = simd_cross(side, along), long = simd_length(b - a) / 32
            m.card([a - side * w0, a + side * w0, b + side * w1, b - side * w1], n.y < 0 ? -n : n, [SIMD2(0, 0), SIMD2(0.012, 0), SIMD2(0.012, long), SIMD2(0, long)], shade: 0.85, reach: [s, s, s + 0.1, s + 0.1], skin: .wood)
        }
        for i in 0..<14 {
            let s = 0.12 + 0.06 * Float(i) + dice.span(-0.02, 0.02), side: Float = i % 2 == 0 ? 1 : -1
            let root = axis(s), long = (1.08 - s) * dice.span(0.16, 0.44)
            let mid = root + SIMD3(dice.span(0.45, 0.85), dice.span(-0.4, 0.2), side * dice.span(0.55, 0.9)) * long * 0.55
            let tip = mid + SIMD3(dice.span(0.5, 1), dice.span(-0.6, 0), side * dice.span(0.1, 0.7)) * long * 0.6
            strip(root, mid, 0.0052, 0.0038, s)
            strip(mid, tip, 0.0038, 0.0008, s)
            for k in 0..<3 {
                let from = k == 0 ? root + (mid - root) * 0.55 : mid + (tip - mid) * (k == 1 ? 0.1 : 0.5)
                strip(from, from + SIMD3(dice.span(0.2, 1), dice.span(-0.6, 0.15), (k == 1 ? -side : side) * dice.span(0.2, 0.9)) * long * dice.span(0.18, 0.36), 0.0026, 0.0006, s)
            }
        }
        return m
    }
}

struct ForestLimb {
    var root: SIMD3<Float>
    var heading: Float
    var rise: Float
    var droop: Float
    var long: Float
    var wide: Float
    var sort: Int
    var roll: Float
    var phase: Float
    var shade: Float
}

struct ForestRecipe {
    enum Sort { case spruce, pine, snag }
    var sort = Sort.spruce
    var height: Float
    var spread: Float
    var bare: Float
    var gap: Float
    var pitch: Float = 0.42
    var count = 5
    var crown: Float = 0.85
    var droop: Float = 0.5
    var flag: Float = 0
    var snapped: Float = 1
    var crook: Float = 0.1
    var dead: Float = 0.1
    var seed: Int
    var girth: Float = 1
}

struct ForestTree {
    let recipe: ForestRecipe
    var limbs: [ForestLimb] = []
    var top: Float
    let phase: Float

    init(_ r: ForestRecipe) {
        recipe = r
        top = r.height * r.snapped
        var dice = ForestDice(r.seed * 977 + 3)
        phase = dice.next() * 6
        let low = r.height * r.bare
        var y = low, twist = dice.next() * 6
        var vigour: [Float] = (0..<9).map { _ in dice.span(1 - r.gap * 1.3, 1.08) }
        vigour[8] = vigour[0]
        while y < top - 0.18 {
            let t = (y - low) / (r.height - low)
            var span: Float
            switch r.sort {
            case .spruce, .snag: span = pow(1 - t, r.crown) * (0.74 + 0.26 * forestStep(0, 0.12, t)) + 0.035
            case .pine: span = sqrt(max(0.05, 1 - pow(abs(t - 0.42) / 0.62, 2.2)))
            }
            let ring = dice.span(0.58, 1.22)
            let n = max(3, r.count + (dice.next() < 0.5 ? 1 : 0) - (t > 0.85 ? 1 : 0))
            twist += dice.span(0.5, 1.3)
            for k in 0..<n {
                let a = twist + (Float(k) + dice.span(-0.32, 0.32)) / Float(n) * 2 * .pi
                let sector = (a / (2 * .pi) - floor(a / (2 * .pi))) * 8, i = min(7, Int(sector))
                let patch = vigour[i] + (vigour[i + 1] - vigour[i]) * (sector - Float(i))
                let lee = 1 + r.flag * (cos(a) * 0.95 - 0.25)
                if dice.next() < r.gap * (1 - t * 0.7) || lee < 0.22 { continue }
                let long = r.spread * span * ring * dice.span(0.62, 1.24) * (0.5 + 0.5 * patch) * lee
                if long < 0.12 { continue }
                let place = y + dice.span(-0.5, 0.5) * r.pitch
                if place > top - 0.1 || place < 0.15 { continue }
                let lost = r.sort == .snag || dice.next() < r.dead * (1.4 - t * 2)
                var rise: Float, droop: Float
                switch r.sort {
                case .spruce, .snag:
                    rise = 0.62 * t * t + 0.10 - 0.42 * (1 - t) * r.droop + dice.span(-0.13, 0.13)
                    droop = (0.95 * (1 - t) + 0.12) * r.droop + dice.span(-0.1, 0.18)
                case .pine:
                    rise = 0.12 + 0.55 * t + dice.span(-0.28, 0.22)
                    droop = dice.span(-0.35, 0.3)
                }
                let sort = lost ? 9 : (r.sort == .pine ? 4 + dice.pick(2) : dice.pick(4))
                limbs.append(ForestLimb(root: spine(place), heading: a, rise: rise, droop: droop, long: lost ? long * dice.span(0.45, 0.9) : long, wide: dice.span(0.85, 1.15), sort: sort, roll: dice.span(-0.3, 0.3), phase: dice.next(), shade: 1))
            }
            y += r.pitch * dice.span(0.75, 1.3) * (1 - 0.35 * t)
        }
        if low > 2 && r.sort != .snag {
            for _ in 0..<Int(low * 1.6) {
                let h = dice.span(low * 0.35, low)
                limbs.append(ForestLimb(root: spine(h), heading: dice.next() * 6.283, rise: dice.span(-0.3, 0.15), droop: dice.span(0, 0.5), long: r.spread * dice.span(0.18, 0.5), wide: 0.9, sort: 9, roll: 0, phase: dice.next(), shade: 0.8))
            }
        }
    }

    func spine(_ y: Float) -> SIMD3<Float> {
        let t = y / recipe.height
        return SIMD3(sin(t * 2.6 + phase) - sin(phase), 0, cos(t * 2.1 + phase * 1.7) - cos(phase * 1.7)) * recipe.crook * recipe.height * 0.12 * t + SIMD3(0, y, 0) + SIMD3(recipe.flag * recipe.height * 0.1 * t * t, 0, 0)
    }

    func girth(_ y: Float) -> Float {
        let t = max(0, y / recipe.height)
        return (recipe.height * 0.0115 + 0.022) * recipe.girth * (pow(max(0, 1 - t), 0.85) + 0.02)
    }

    func crownRadius(_ y: Float) -> Float {
        let low = recipe.height * recipe.bare, t = max(0, min(1, (y - low) / (recipe.height - low)))
        return max(0.35, recipe.spread * (recipe.sort == .pine ? sqrt(max(0.05, 1 - pow(abs(t - 0.42) / 0.62, 2.2))) : pow(1 - t, recipe.crown) + 0.05))
    }

    func soften(_ v: ForestVertex, _ keep: Float) -> ForestVertex {
        var v = v
        let axis = spine(max(0, v.p.y)), r = crownRadius(v.p.y)
        let away = v.p - axis
        let out = simd_length(SIMD2(away.x, away.z)) / r
        let crown = simd_normalize(SIMD3(away.x / r, 0.42 + 0.3 * recipe.crown, away.z / r) + SIMD3(0, 0.001, 0))
        if v.skin == .leaf { v.n = simd_normalize(crown * (1 - keep) + v.n * keep) }
        let deep = forestStep(0.05, 0.95, out)
        let height = 0.72 + 0.28 * max(0, min(1, v.p.y / recipe.height))
        v.shade = max(0.06, min(1, v.shade * (0.22 + 0.78 * deep) * height))
        return v
    }

    func mesh(_ level: Int) -> ForestMesh {
        var m = ForestMesh(), dice = ForestDice(recipe.seed + 400)
        let rings = [13, 6, 4][level], sides = [14, 8, 4][level]
        let old = recipe.height > 9
        let lobe = dice.next() * 6, skin: ForestSkin = recipe.sort == .pine ? .pine : recipe.sort == .snag ? .wood : .fir
        var ys: [Float] = (0...rings).map { let t = Float($0) / Float(rings); return top * pow(t, 1.45) }
        if level == 0 { ys = [-0.6, 0, 0.12, 0.3, 0.6] + ys.dropFirst(1).filter { $0 > 0.9 } } else { ys = [-0.5, 0.05, 0.5] + ys.dropFirst(1).filter { $0 > 0.9 } }
        let flare: Float = old ? 0.95 : 0.5
        m.tube(ys.map { spine(max(0, $0)) + SIMD3(0, min(0, $0), 0) }, ys.map { girth($0) }, sides, skin, shade: 0.95, swell: { a, i in
            let y = max(0, ys[i])
            return 1 + flare * exp(-y / 0.26) * (0.55 + 0.45 * cos(a * 5 + lobe) + 0.25 * sin(a * 3 + lobe * 2))
        })
        if recipe.sort == .spruce {
            let low = recipe.height * recipe.bare
            for i in m.points.indices { m.points[i].shade *= 1 - 0.15 * forestStep(low - 0.4, low + recipe.height * 0.12, m.points[i].p.y) }
        }
        if recipe.snapped < 1 {
            let at = spine(top), r = girth(top)
            for k in 0..<(level == 0 ? 9 : 4) {
                let a = Float(k) * 2.4, n = SIMD3(cos(a), 0, sin(a)), tall = r * dice.span(1.5, 5)
                let side = SIMD3(-sin(a), 0, cos(a)) * r * 0.45
                m.card([at + n * r * 0.8 - side, at + n * r * 0.8 + side, at + n * r * 0.6 + SIMD3(0, tall, 0) + side * 0.15, at + n * r * 0.6 + SIMD3(0, tall, 0) - side * 0.15], n, [SIMD2(0.2, 0.2), SIMD2(0.3, 0.2), SIMD2(0.3, 0.4), SIMD2(0.2, 0.4)], skin: .wood)
            }
        }
        if level == 0 && old {
            for k in 0..<5 {
                let a = (Float(k) + dice.span(-0.25, 0.25)) * 1.2566 - lobe / 5, d = SIMD3(cos(a), 0, sin(a)), side = SIMD3(-sin(a), 0, cos(a)) * dice.span(-0.4, 0.4)
                let long = dice.span(0.7, 1.5), r = girth(0) * 0.42
                m.tube([d * girth(0) * 1.0 + SIMD3(0, 0.10, 0), d * (girth(0) + long * 0.4) + side * 0.3 + SIMD3(0, 0.015, 0), d * (girth(0) + long) + side + SIMD3(0, -0.10, 0)], [r, r * 0.6, r * 0.2], 5, skin, shade: 0.8)
            }
        }
        for (i, limb) in limbs.enumerated() {
            if level == 2 && (i % 2 == 1 || (limb.sort == 9 && recipe.sort != .snag)) && limb.long < recipe.spread * 1.3 { continue }
            let out = SIMD3(cos(limb.heading), 0, sin(limb.heading)), side = SIMD3(-sin(limb.heading), 0, cos(limb.heading))
            func bend(_ x: Float) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
                var p = SIMD2<Float>.zero, angle = limb.rise
                let steps = 5
                for k in 0..<steps {
                    let s = (Float(k) + 0.5) / Float(steps) * x
                    angle = limb.rise - limb.droop * s * 1.5 + limb.droop * s * s * 1.25
                    p += SIMD2(cos(angle), sin(angle)) * x / Float(steps)
                }
                let along = out * cos(angle) + SIMD3(0, sin(angle), 0), lift = SIMD3(0, cos(angle), 0) - out * sin(angle)
                return (out * p.x + SIMD3(0, p.y, 0), along, lift)
            }
            let scale = limb.long, wide = limb.wide * (level == 2 ? 1.5 : 1)
            let across = side * cos(limb.roll) + SIMD3(0, sin(limb.roll), 0)
            let bough = limb.sort == 9 ? ForestBough.dead : limb.sort < 4 ? ForestBough.fir[limb.sort] : ForestBough.pine[limb.sort - 4]
            if level == 0 {
                let thin = min(1, 0.9 / scale + 0.35)
                let step = scale < 0.75 ? 2 : 1
                let quads = bough.quads
                for q in 0..<quads {
                    let base = q * 4
                    let leaf = bough.points[base].skin == .leaf
                    if leaf && step == 2 && q % 2 == 1 && q < quads - 2 { continue }
                    for k in 0..<4 {
                        var v = bough.points[base + k]
                        let (p, along, lift) = bend(max(0, v.p.x))
                        let grow: Float = leaf ? (step == 2 ? 1.25 : 1) : thin
                        v.p = limb.root + (p + across * v.p.z * wide * grow + lift * v.p.y * grow) * scale
                        v.n = simd_normalize(along * v.n.x + lift * v.n.y + across * v.n.z)
                        v.phase = limb.phase
                        v.reach = min(1, v.reach) * min(1, scale / 3)
                        v.shade *= limb.shade
                        m.points.append(soften(v, 0.45))
                    }
                }
            } else {
                let cell = limb.sort == 9 ? ForestAtlas.dead : limb.sort < 4 ? ForestAtlas.firs[limb.sort] : ForestAtlas.pines[limb.sort - 4]
                let cuts: [Float] = level == 1 && scale > 0.9 ? [0, 0.52, 1.04] : level == 2 && scale > 1.6 ? [0, 0.55, 1.04] : [0, 1.04]
                var rows: [[ForestVertex]] = []
                for x in cuts {
                    let (p, _, lift) = bend(x)
                    rows.append([Float(-1), 1].map { s in
                        var v = ForestVertex(p: limb.root + (p + across * s * ForestBough.half * wide) * scale, n: lift, uv: cell.at(x / 1.04, s * 0.5 + 0.5), shade: limb.shade * (0.72 + 0.28 * x), reach: min(1, x) * min(1, scale / 3), phase: limb.phase, flutter: 0.4 * x)
                        v = soften(v, 0.35)
                        return v
                    })
                }
                for r in 1..<rows.count { m.quad(rows[r - 1][0], rows[r][0], rows[r][1], rows[r - 1][1]) }
                if level == 1 && scale > 0.7 && limb.sort != 9 {
                    let (a, _, _) = bend(0), (b, _, _) = bend(1.04)
                    let low = SIMD3<Float>(0, -0.27, 0), high = SIMD3<Float>(0, 0.17, 0)
                    let set = [(a + low, Float(0), Float(0)), (b + low, 1.04, 0), (b + high, 1.04, 1), (a + high, 0, 1)].map { p, x, v in
                        soften(ForestVertex(p: limb.root + p * scale, n: side, uv: cell.at(x / 1.04, v), shade: 0.75 * limb.shade, reach: x * min(1, scale / 3), phase: limb.phase, flutter: 0.4 * x), 0.2)
                    }
                    m.quad(set[0], set[1], set[2], set[3])
                }
            }
        }
        if recipe.snapped == 1 && recipe.sort != .snag {
            let at = spine(top * 0.985), size = min(1.1, 0.28 + recipe.height * 0.045)
            for k in 0..<3 {
                let a = Float(k) * 1.05 + phase, side = SIMD3(cos(a), 0, sin(a)) * size * 0.36
                let cell = recipe.sort == .pine ? ForestAtlas.clumps[k] : ForestAtlas.sprays[k]
                let low = at - SIMD3(0, size * 0.55, 0), high = at + SIMD3(0, size * 0.45, 0)
                let set = [(low - side, Float(0), Float(0)), (high - side, 1, 0), (high + side, 1, 1), (low + side, 0, 1)].map { soften(ForestVertex(p: $0.0, n: SIMD3(0, 1, 0), uv: cell.at($0.1, $0.2), shade: 1.3, reach: 0.1, phase: 0.4, flutter: 0.3), 0.2) }
                m.quad(set[0], set[1], set[2], set[3])
            }
        }
        return m
    }
}

enum ForestKind: Int, CaseIterable {
    case oldSpruce, tallSpruce, broadSpruce, youngSpruce, flagSpruce, scrubSpruce, tallPine, broadPine, youngPine, snag, broken, thinSpruce, elder
    case seedling, stump, shattered, fallen, log, fern, grass, brush, litter

    var tree: Bool { rawValue < 13 }
    var solid: Bool { tree || [.stump, .shattered, .fallen, .log].contains(self) }

    var recipe: ForestRecipe? {
        switch self {
        case .oldSpruce: ForestRecipe(height: 19, spread: 3.5, bare: 0.07, gap: 0.31, pitch: 0.50, count: 5, crown: 0.72, droop: 1.0, crook: 0.10, dead: 0.14, seed: 1)
        case .tallSpruce: ForestRecipe(height: 21, spread: 2.6, bare: 0.20, gap: 0.39, pitch: 0.52, count: 5, crown: 0.62, droop: 0.9, crook: 0.12, dead: 0.18, seed: 2)
        case .broadSpruce: ForestRecipe(height: 15, spread: 3.3, bare: 0.05, gap: 0.23, pitch: 0.44, count: 5, crown: 0.90, droop: 0.75, crook: 0.08, dead: 0.08, seed: 3)
        case .youngSpruce: ForestRecipe(height: 6.5, spread: 1.75, bare: 0.02, gap: 0.10, pitch: 0.32, count: 5, crown: 0.92, droop: 0.4, crook: 0.05, dead: 0.03, seed: 4)
        case .flagSpruce: ForestRecipe(height: 9, spread: 2.4, bare: 0.10, gap: 0.24, pitch: 0.38, count: 5, crown: 0.65, droop: 0.55, flag: 0.62, crook: 0.30, dead: 0.25, seed: 5, girth: 1.35)
        case .scrubSpruce: ForestRecipe(height: 3.4, spread: 1.7, bare: 0.02, gap: 0.14, pitch: 0.24, count: 6, crown: 0.55, droop: 0.35, flag: 0.5, crook: 0.5, dead: 0.2, seed: 6, girth: 1.5)
        case .tallPine: ForestRecipe(sort: .pine, height: 18, spread: 3.1, bare: 0.50, gap: 0.22, pitch: 0.46, count: 4, crook: 0.28, dead: 0.12, seed: 7, girth: 1.15)
        case .broadPine: ForestRecipe(sort: .pine, height: 12.5, spread: 3.7, bare: 0.34, gap: 0.24, pitch: 0.42, count: 4, flag: 0.2, crook: 0.5, dead: 0.16, seed: 8, girth: 1.3)
        case .youngPine: ForestRecipe(sort: .pine, height: 5.5, spread: 1.7, bare: 0.12, gap: 0.12, pitch: 0.36, count: 4, crook: 0.2, dead: 0.05, seed: 9)
        case .snag: ForestRecipe(sort: .snag, height: 15, spread: 2.1, bare: 0.16, gap: 0.35, pitch: 0.55, count: 4, crown: 0.6, droop: 0.9, snapped: 0.82, crook: 0.14, seed: 10)
        case .broken: ForestRecipe(height: 17, spread: 3.0, bare: 0.10, gap: 0.30, pitch: 0.52, count: 5, crown: 0.6, droop: 1, snapped: 0.55, crook: 0.12, dead: 0.35, seed: 11, girth: 1.15)
        case .thinSpruce: ForestRecipe(height: 14, spread: 1.9, bare: 0.34, gap: 0.42, pitch: 0.48, count: 4, crown: 0.6, droop: 0.85, crook: 0.22, dead: 0.4, seed: 12)
        case .elder: ForestRecipe(height: 24, spread: 5.4, bare: 0.24, gap: 0.30, pitch: 0.62, count: 5, crown: 0.45, droop: 1.15, crook: 0.55, dead: 0.34, seed: 13, girth: 2.6)
        default: nil
        }
    }

    var limits: [Float] {
        switch self {
        case .seedling: [30, 0]
        case .stump, .shattered: [16, 0]
        case .fallen, .log: [18, 0]
        case .fern: [26, 0]
        case .grass: [24, 0]
        case .brush: [24, 0]
        case .litter: [52, 0]
        default: [2500, 1100, 560, 0]
        }
    }

    func meshes() -> [ForestMesh] {
        if let recipe {
            let tree = ForestTree(recipe)
            return (0..<3).map(tree.mesh)
        }
        var m = ForestMesh(), dice = ForestDice(rawValue * 31 + 7)
        switch self {
        case .seedling:
            return [ForestTree(ForestRecipe(height: 1.5, spread: 0.62, bare: 0.02, gap: 0.08, pitch: 0.17, count: 4, crown: 0.95, droop: 0.2, crook: 0.2, dead: 0, seed: 21)).mesh(1)]
        case .stump, .shattered:
            let r: Float = 0.26, cut = self == .stump, tall: Float = cut ? 0.5 : 1.3
            let ys: [Float] = [-0.5, 0, 0.14, 0.34, tall]
            func swell(_ a: Float, _ i: Int) -> Float { 1 + 0.95 * exp(-max(0, ys[i]) / 0.24) * (0.55 + 0.45 * cos(a * 5) + 0.2 * sin(a * 3)) }
            m.tube(ys.map { SIMD3(0.02 * $0, $0, 0) }, [r, r, r * 0.98, r * 0.96, r * 0.92], 14, .fir, shade: 0.95, swell: swell)
            for k in 0..<5 {
                let a = Float(k) * 1.2566 + dice.span(-0.2, 0.2), d = SIMD3(cos(a), 0, sin(a)), long = dice.span(0.25, 0.6)
                m.tube([d * r + SIMD3(0, 0.08, 0), d * (r + long * 0.4) + SIMD3(0, -0.02, 0), d * (r + long) - SIMD3(0, 0.14, 0)], [0.11, 0.08, 0.04], 5, .fir, shade: 0.8)
            }
            if cut {
                m.cap(SIMD3(0.02 * tall, tall - 0.004, 0), simd_normalize(SIMD3(0.07, 1, 0.03)), r * 0.93, 14, swell: { swell($0, 4) })
            } else {
                m.cap(SIMD3(0.02 * tall, tall - 0.1, 0), SIMD3(0, 1, 0), r * 0.9, 14)
                for _ in 0..<22 {
                    let a = dice.next() * 6.283, d = SIMD3(cos(a), 0, sin(a)), at = d * r * dice.span(0.2, 0.92) + SIMD3(0, tall - 0.15, 0)
                    let side = SIMD3(-sin(a), 0, cos(a)) * dice.span(0.02, 0.08), high = SIMD3(d.x * 0.08, dice.span(0.2, 0.85) * (0.5 + 0.5 * cos(a)) + 0.12, d.z * 0.08)
                    m.card([at - side, at + side, at + high + side * 0.12, at + high - side * 0.12], d, [SIMD2(0.2, 0.2), SIMD2(0.3, 0.2), SIMD2(0.3, 0.5), SIMD2(0.2, 0.5)], skin: .wood)
                }
            }
        case .fallen, .log:
            let r: Float = self == .log ? 0.19 : 0.23, long: Float = self == .log ? 2.6 : 8.5, n = self == .log ? 4 : 9
            let path = (0...n).map { i -> SIMD3<Float> in let t = Float(i) / Float(n); return SIMD3((t - 0.5) * long, r * 0.72 + 0.03 * sin(t * 7), 0.10 * sin(t * 4) * long / 8) }
            m.tube(path, (0...n).map { r * (1 - (self == .log ? 0.1 : 0.62) * Float($0) / Float(n)) }, 11, .fir, shade: 0.9)
            m.cap(path[0], SIMD3(-1, 0, 0), r, 12)
            m.cap(path[n], SIMD3(1, 0, 0), r * (self == .log ? 0.9 : 0.38), 12)
            if self == .fallen {
                for _ in 0..<26 {
                    let t = dice.span(0.25, 0.97), a = dice.span(-0.4, 3.5), out = SIMD3(0.45, sin(a), cos(a)), root = SIMD3((t - 0.5) * long, r * 0.7, 0) + SIMD3(0, sin(a), cos(a)) * r * (1 - 0.6 * t) * 0.8
                    let size = dice.span(0.5, 1.5) * (1.15 - 0.5 * t)
                    let along = simd_normalize(out), side = simd_normalize(simd_cross(along, SIMD3(0.3, 0.4, 0.8)))
                    m.add(ForestBough.dead) { v in
                        var v = v
                        v.p = root + (along * v.p.x + side * v.p.z + simd_cross(along, side) * v.p.y) * size
                        v.p.y = max(0.01, v.p.y)
                        v.n = simd_normalize(along * v.n.x + side * v.n.z + simd_cross(along, side) * v.n.y)
                        v.reach = 0
                        return v
                    }
                }
            }
        case .fern:
            for k in 0..<9 {
                let a = Float(k) * 2.399 + dice.span(-0.2, 0.2), d = SIMD3(cos(a), 0, sin(a)), side = SIMD3(-sin(a), 0, cos(a)), long = dice.span(0.5, 0.8)
                let start: Float = dice.span(0.9, 1.25)
                var rows: [[ForestVertex]] = [], p = SIMD3<Float>(0, 0.02, 0)
                for s in 0...3 {
                    let t = Float(s) / 3, angle = start - 1.75 * t
                    if s > 0 { p += (d * cos(angle) + SIMD3(0, sin(angle), 0)) * long / 3 }
                    let n = SIMD3(0, cos(angle), 0) - d * sin(angle)
                    rows.append([Float(-1), 1].map { ForestVertex(p: p + side * $0 * long * 0.24, n: simd_normalize(n + SIMD3(0, 0.5, 0)), uv: ForestAtlas.fern.at(t, $0 * 0.5 + 0.5), shade: 0.45 + 0.55 * t, reach: 0.2 * t, phase: a / 7 - floor(a / 7), flutter: t) })
                }
                for r in 1..<4 { m.quad(rows[r - 1][0], rows[r][0], rows[r][1], rows[r - 1][1]) }
            }
        case .grass:
            for k in 0..<8 {
                let a = Float(k) * 2.4, at = SIMD3(cos(a), 0, sin(a)) * 0.13 * Float(k % 3), turn = dice.next() * 3.14, side = SIMD3(cos(turn), 0, sin(turn)) * 0.24, tall = dice.span(0.26, 0.46)
                let tip = SIMD3(cos(a) * 0.12, tall, sin(a) * 0.12), cell = ForestAtlas.grass[k % 2]
                m.card([at - side - SIMD3(0, 0.03, 0), at - side + tip, at + side + tip, at + side - SIMD3(0, 0.03, 0)], SIMD3(0, 1, 0), [cell.at(0, 0), cell.at(1, 0), cell.at(1, 1), cell.at(0, 1)], shade: 0.95, reach: [0, 0.12, 0.12, 0], flutter: [0, 1, 1, 0], phase: dice.next())
            }
        case .brush:
            for k in 0..<16 {
                let a = dice.next() * 6.283, d = SIMD3(cos(a), dice.span(-0.06, 0.16), sin(a)), side = simd_normalize(SIMD3(-sin(a), dice.span(-0.5, 0.5), cos(a)))
                let size = dice.span(0.8, 1.7), at = SIMD3(dice.span(-0.8, 0.8), dice.span(0.06, 0.38), dice.span(-0.8, 0.8)) - d * size * 0.5
                let live = k % 4 == 0, bough = live ? ForestBough.fir[k / 4 % 4] : ForestBough.dead
                m.add(bough) { v in
                    var v = v
                    v.p = at + (d * v.p.x + side * v.p.z + simd_cross(side, d) * v.p.y) * size
                    v.p.y = max(0.01, v.p.y)
                    v.n = simd_normalize(SIMD3(0, 0.6, 0) + d * v.n.x + side * v.n.z)
                    v.reach = 0
                    v.shade *= 0.5 + min(0.5, v.p.y)
                    return v
                }
            }
        case .litter:
            let n = 6
            func at(_ i: Int, _ j: Int) -> ForestVertex {
                let x = Float(i) / Float(n) * 2 - 1, z = Float(j) / Float(n) * 2 - 1, r = min(1, simd_length(SIMD2(x, z)))
                let y = 0.09 * pow(1 - r, 1.5) + 0.02
                return ForestVertex(p: SIMD3(x * 2.3, y, z * 2.3), n: simd_normalize(SIMD3(x * 0.1, 1, z * 0.1)), uv: SIMD2(x, z) * 0.5 + 0.5, shade: 0.72 + 0.28 * r, skin: .litter)
            }
            for j in 0..<n { for i in 0..<n { m.quad(at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j + 1)) } }
        default: break
        }
        return [m]
    }
}

struct ForestPlant {
    var kind: ForestKind
    var place: SIMD3<Float>
    var turn: Float
    var lean = SIMD2<Float>.zero
    var size: Float
    var tall: Float = 1
    var hue: Float
    var sick: Float = 0
    var snow: Float = 0
    var phase: Float
    var moss: Float = 0
    var char: Float = 0
    var heat: Float = 0
    var gone = false
}

struct ForestTrunk {
    let id: Int
    let kind: ForestKind
    let place: SIMD3<Float>
    let height: Float
    let radius: Float
    let girth: Float
    let wet: Float
    var char: Float
    var heat: Float
    var fallen: Float
    var heading: SIMD2<Float>
}

struct ForestStats {
    var trees = 0
    var plants = 0
    var drawn = [0, 0, 0, 0]
    var quads = 0
    var megabytes = 0.0
    var dropped = 0
    var ease: Float = 1
}

final class Forest {
    static weak var current: Forest?
    static let slots = 3400
    static let farSlots = 6000
    static let wide = 2048
    static let views = 8
    static let tier: Float = 0.407
    static let cell = SIMD2<Float>(160, 320)
    static let sheet = SIMD2<Float>(5120, 5120)

    struct Block { var first: Int; var count: Int; var quads: Int }
    struct Frame { var radius: Float; var height: Float }

    let root = SCNNode()
    private(set) var stats = ForestStats()
    private(set) var plants: [ForestPlant] = []
    var quality: Float = 1 { didSet { stale = true } }

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private var blocks: [[Block]] = []
    private var frames: [Frame] = []
    private var reaches: [Float] = []
    private var records: MTLTexture
    private var near: [MTLTexture] = []
    private var far: [MTLTexture] = []
    private var turn = 0
    private let nearBody = SCNMaterial()
    private let farBody = SCNMaterial()
    private let shadeBody = SCNMaterial()
    private let nearVeil = SCNMaterial()
    private let farVeil = SCNMaterial()
    static var veiled = true
    private var nearPart: SCNGeometryElement
    private var farPart: SCNGeometryElement
    private var shadePart: SCNGeometryElement
    private var last: ForestView?
    private var stale = true
    private var first: [ForestPlant] = []
    private var spare = 0
    private var reserve: Range<Int> = 0..<0
    private var falls: [(plant: Int, heading: SIMD2<Float>, begun: Double, goal: Float, seat: SIMD2<Float>)] = []
    private var clock = 0.0
    weak var scene: SCNScene?
    private var sky: ObjectIdentifier?
    private var skyAt = -100.0
    private lazy var skyPipe: MTLComputePipelineState? = {
        guard let library = try? device.makeLibrary(source: Forest.text("sky"), options: nil), let gather = library.makeFunction(name: "forestSky") else { return nil }
        return try? device.makeComputePipelineState(function: gather)
    }()
    private let survey: (Float, Float) -> ForestSite
    private var cells: [SIMD2<Int32>: [Int]] = [:]
    private var bounds: [(SIMD3<Float>, Float, [Int])] = []

    init?(bounds area: (SIMD2<Float>, SIMD2<Float>), shade: (SIMD2<Float>, Float) = (SIMD2(0, 6), 96), survey: @escaping (Float, Float) -> ForestSite) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        self.survey = survey
        let names = ["forest-leaf-albedo", "forest-leaf-normal", "forest-bark-albedo", "forest-bark-normal", "forest-litter-albedo", "forest-far-albedo", "forest-far-normal"]
        var sheets: [String: MTLTexture] = [:]
        for name in names { sheets[name] = Forest.load(name, device) }
        guard sheets["forest-leaf-albedo"] != nil, sheets["forest-leaf-normal"] != nil else { return nil }

        let kinds = ForestKind.allCases
        var made = [[ForestMesh]](repeating: [], count: kinds.count)
        _ = (ForestBough.fir, ForestBough.pine, ForestBough.dead)
        made.withUnsafeMutableBufferPointer { out in
            let box = ForestBox(pointer: out.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: kinds.count) { box.pointer[$0] = kinds[$0].meshes() }
        }
        var data: [SIMD4<UInt16>] = []
        for set in made {
            var levels: [Block] = []
            for mesh in set {
                let start = data.count / 512
                for v in mesh.points { let (a, b) = Forest.pack(v); data.append(a); data.append(b) }
                while data.count % 512 != 0 { data.append(data[data.count - 2]) }
                levels.append(Block(first: start, count: data.count / 512 - start, quads: mesh.quads))
            }
            blocks.append(levels)
            let points = set[0].points
            let tall = points.map(\.p.y).max() ?? 1, radius = points.map { simd_length(SIMD2($0.p.x, $0.p.z)) }.max() ?? 1
            frames.append(Frame(radius: radius, height: tall))
            reaches.append(max(tall, radius))
        }
        func table(_ wide: Int, _ rows: Int, _ format: MTLPixelFormat) -> MTLTexture? {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: max(1, rows), mipmapped: false)
            plan.usage = .shaderRead
            plan.storageMode = .shared
            return device.makeTexture(descriptor: plan)
        }
        while data.count % Forest.wide != 0 { data.append(.zero) }
        guard let shapes = table(Forest.wide, data.count / Forest.wide, .rgba16Unorm) else { return nil }
        data.withUnsafeBytes { shapes.replace(region: MTLRegionMake2D(0, 0, Forest.wide, data.count / Forest.wide), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: Forest.wide * 8) }

        plants = Forest.grow(area, survey)
        stats.trees = plants.filter { $0.kind.tree }.count
        stats.plants = plants.count
        reserve = plants.count..<(plants.count + 240)
        for _ in reserve { plants.append(ForestPlant(kind: .stump, place: SIMD3(0, -500, 0), turn: 0, size: 0, hue: 0.5, phase: 0, gone: true)) }
        first = plants
        let rows = (plants.count * 3 + 1022) / 1023
        guard let records = table(1023, rows, .rgba32Float) else { return nil }
        self.records = records
        for _ in 0..<3 {
            guard let a = table(256, (Forest.slots + 255) / 256, .rgba32Float), let b = table(256, (Forest.farSlots + 255) / 256, .rgba32Float) else { return nil }
            near.append(a)
            far.append(b)
        }
        guard let shadeList = table(256, (Forest.farSlots + 255) / 256, .rgba32Float), let sizes = table(ForestKind.allCases.count, 1, .rgba32Float) else { return nil }
        let measures = frames.map { SIMD4<Float>($0.radius, $0.height, 0, 0) }
        measures.withUnsafeBytes { sizes.replace(region: MTLRegionMake2D(0, 0, measures.count, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: measures.count * 16) }

        let bark = Scans.shared.maps(.bark), moss = Scans.shared.maps(.moss), beam = Scans.shared.maps(.beam)
        let tones = Forest.stack([sheets["forest-bark-albedo"], bark?.albedo, sheets["forest-litter-albedo"], moss?.albedo, beam?.albedo], device, queue)
        let relief = Forest.stack([sheets["forest-bark-normal"], bark?.normal, beam?.normal], device, queue)
        for name in ["forest-bark-albedo", "forest-bark-normal", "forest-litter-albedo"] { sheets[name] = nil }

        func slots(_ count: Int, _ corners: Int) -> ([SCNGeometrySource], SCNGeometryElement)? {
            guard let points = device.makeBuffer(length: count * corners * 4, options: .storageModeShared) else { return nil }
            let p = points.contents().bindMemory(to: SIMD2<UInt16>.self, capacity: count * corners)
            for s in 0..<count { for k in 0..<corners { p[s * corners + k] = SIMD2(UInt16(k), UInt16(s)) } }
            var order = [UInt32]()
            order.reserveCapacity(count * corners * 6 / 4)
            for q in 0..<(count * corners / 4) { let k = UInt32(q * 4); order += [k, k + 1, k + 2, k, k + 2, k + 3] }
            let source = SCNGeometrySource(buffer: points, vertexFormat: .ushort2Normalized, semantic: .vertex, vertexCount: count * corners, dataOffset: 0, dataStride: 4)
            let element = SCNGeometryElement(indices: order, primitiveType: .triangles)
            let extra = SCNGeometrySource(buffer: points, vertexFormat: .ushort2Normalized, semantic: .texcoord, vertexCount: count * corners, dataOffset: 0, dataStride: 4)
            return ([source, extra], element)
        }
        guard let a = slots(Forest.slots, 256), let b = slots(Forest.farSlots, 4), let c = slots(Forest.farSlots, 4) else { return nil }
        (nearPart, farPart, shadePart) = (a.1, b.1, c.1)

        root.name = "Forest"
        func attach(_ name: String, _ sources: [SCNGeometrySource], _ element: SCNGeometryElement, _ body: SCNMaterial, _ casts: Bool) {
            let shape = SCNGeometry(sources: sources, elements: [element])
            shape.materials = [body]
            let node = SCNNode(geometry: shape)
            node.name = name
            node.castsShadow = casts
            node.renderingOrder = name.hasSuffix("veil") ? -20 : name.hasSuffix("shade") ? 0 : -10
            node.boundingBox = (SCNVector3(-260, -20, -260), SCNVector3(260, 160, 260))
            root.addChildNode(node)
        }
        func give(_ body: SCNMaterial, _ key: String, _ texture: MTLTexture?, repeats: Bool = false) {
            guard let texture else { return }
            let property = SCNMaterialProperty(contents: texture)
            property.mipFilter = texture.mipmapLevelCount > 1 ? .linear : .none
            property.wrapS = repeats ? .repeat : .clamp
            property.wrapT = repeats ? .repeat : .clamp
            body.setValue(property, forKey: key)
        }
        for body in [nearBody, farBody] {
            body.lightingModel = .blinn
            body.diffuse.contents = NSColor.white
            body.specular.contents = NSColor.black
            body.locksAmbientWithDiffuse = true
            give(body, "forestRecords", records)
        }
        nearBody.isDoubleSided = true
        nearBody.shaderModifiers = [.geometry: Forest.text("nearGeometry"), .surface: Forest.text("nearSurface"), .lightingModel: Forest.text("lighting")]
        give(nearBody, "forestShapes", shapes)
        give(nearBody, "leafAlbedo", sheets["forest-leaf-albedo"])
        give(nearBody, "leafNormal", sheets["forest-leaf-normal"])
        give(nearBody, "forestTones", tones, repeats: true)
        give(nearBody, "forestRelief", relief, repeats: true)
        farBody.isDoubleSided = true
        farBody.shaderModifiers = [.geometry: Forest.text("farGeometry"), .surface: Forest.text("farSurface"), .lightingModel: Forest.text("lighting")]
        shadeBody.lightingModel = .constant
        shadeBody.isDoubleSided = true
        shadeBody.shaderModifiers = [.geometry: Forest.text("shadeGeometry"), .surface: Forest.text("shadeSurface")]
        give(shadeBody, "forestRecords", records)
        for body in [farBody, shadeBody] {
            give(body, "forestSizes", sizes)
            give(body, "farAlbedo", sheets["forest-far-albedo"])
            give(body, "farNormal", sheets["forest-far-normal"])
        }
        give(shadeBody, "forestList", shadeList)
        for (veil, name) in [(nearVeil, "near"), (farVeil, "far")] {
            veil.lightingModel = .constant
            veil.isDoubleSided = true
            veil.colorBufferWriteMask = []
            veil.shaderModifiers = [.geometry: Forest.text(name + "Geometry") + "\n" + Forest.text("push"), .surface: Forest.text(name + "Veil")]
            give(veil, "forestRecords", records)
        }
        give(nearVeil, "forestShapes", shapes)
        give(nearVeil, "leafAlbedo", sheets["forest-leaf-albedo"])
        give(farVeil, "forestSizes", sizes)
        give(farVeil, "farAlbedo", sheets["forest-far-albedo"])
        give(farVeil, "farNormal", sheets["forest-far-normal"])
        attach("Forest near", a.0, a.1, nearBody, false)
        if Forest.veiled { attach("Forest near veil", a.0, a.1, nearVeil, false) }
        if sheets["forest-far-albedo"] != nil {
            attach("Forest far", b.0, b.1, farBody, false)
            if Forest.veiled { attach("Forest far veil", b.0, b.1, farVeil, false) }
            attach("Forest shade", c.0, c.1, shadeBody, true)
        }
        for i in plants.indices { write(i) }
        var throwing: [SIMD4<Float>] = []
        for (i, p) in plants.enumerated() where p.kind.tree && simd_length(SIMD2(p.place.x, p.place.z) - shade.0) < shade.1 {
            throwing.append(SIMD4(Float(i), 1, Float(p.kind.rawValue), 0))
        }
        shadePart.primitiveRange = NSRange(location: 0, length: Forest.fill(shadeList, throwing, Forest.farSlots) * 2)
        for (i, p) in plants.enumerated() { cells[SIMD2(Int32(floor(p.place.x / 16)), Int32(floor(p.place.z / 16))), default: []].append(i) }
        arrange()
        breathe()
        wet(0.8)
        tint(SIMD4(0, 0.06, 0, 0.10), SIMD4(0, 0.07, 0, 0.12), SIMD4(0, 0.09, 0, 0.15))
        let textures = [shapes, records, shadeList, sizes] + near + far + Array(sheets.values) + [tones, relief].compactMap { $0 }
        stats.megabytes = Double(textures.reduce(0) { $0 + $1.allocatedSize } + Forest.slots * 256 * 10 + Forest.farSlots * 80) / 1048576
        Forest.current = self
    }

    private static func stack(_ layers: [MTLTexture?], _ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
        guard let base = layers[0], let run = queue.makeCommandBuffer(), let pass = run.makeBlitCommandEncoder() else { return nil }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: base.pixelFormat, width: base.width, height: base.height, mipmapped: true)
        plan.textureType = .type2DArray
        plan.arrayLength = layers.count
        plan.mipmapLevelCount = base.mipmapLevelCount
        plan.usage = .shaderRead
        plan.storageMode = .private
        guard let out = device.makeTexture(descriptor: plan) else { pass.endEncoding(); return nil }
        for (slice, layer) in layers.enumerated() {
            var from = base, skip = 0
            if let layer, layer.pixelFormat == base.pixelFormat, let k = (0..<layer.mipmapLevelCount).first(where: { layer.width >> $0 == base.width && layer.height >> $0 == base.height }), layer.mipmapLevelCount - k >= base.mipmapLevelCount { (from, skip) = (layer, k) }
            pass.copy(from: from, sourceSlice: 0, sourceLevel: skip, to: out, destinationSlice: slice, destinationLevel: 0, sliceCount: 1, levelCount: base.mipmapLevelCount)
        }
        pass.endEncoding()
        run.commit()
        run.waitUntilCompleted()
        return out
    }

    private func arrange() {
        bounds = cells.map { _, list in
            var low = SIMD3<Float>(repeating: 1e6), high = SIMD3<Float>(repeating: -1e6)
            for i in list where !plants[i].gone {
                let r = reaches[plants[i].kind.rawValue] * plants[i].size * 1.1
                low = simd_min(low, plants[i].place - SIMD3(r * 0.5, 1, r * 0.5))
                high = simd_max(high, plants[i].place + SIMD3(r * 0.5, r, r * 0.5))
            }
            if low.x > high.x { return (SIMD3(0, -900, 0), 0, list) }
            return ((low + high) / 2, simd_length(high - low) / 2, list)
        }
    }

    static func pack(_ v: ForestVertex) -> (SIMD4<UInt16>, SIMD4<UInt16>) {
        func unit(_ x: Float) -> UInt16 { UInt16(max(0, min(1, x)) * 65535 + 0.5) }
        func pair(_ a: Float, _ b: Float) -> UInt16 { UInt16(max(0, min(1, a)) * 255 + 0.5) << 8 | UInt16(max(0, min(1, b)) * 255 + 0.5) }
        let q = (v.p + SIMD3(16, 2, 16)) / 32
        let n = v.n / max(1e-6, abs(v.n.x) + abs(v.n.y) + abs(v.n.z))
        var o = SIMD2(n.x, n.z)
        if n.y < 0 { o = (SIMD2(1, 1) - SIMD2(abs(n.z), abs(n.x))) * SIMD2(n.x < 0 ? -1 : 1, n.z < 0 ? -1 : 1) }
        let low = UInt16(max(0, min(1, v.phase)) * 31 + 0.5) << 3 | UInt16(v.skin.rawValue)
        let w = UInt16(max(0, min(1, v.reach)) * 255 + 0.5) << 8 | low
        let packed = SIMD4(unit(v.uv.x), unit(v.uv.y), pair(o.x * 0.5 + 0.5, o.y * 0.5 + 0.5), pair(v.shade, v.flutter))
        return (SIMD4(unit(q.x), unit(q.y), unit(q.z), w), packed)
    }

    private static func fill(_ target: MTLTexture, _ list: [SIMD4<Float>], _ room: Int) -> Int {
        let count = min(list.count, room)
        guard count > 0 else { return 0 }
        list.withUnsafeBytes { bytes in
            let full = count / 256
            if full > 0 { target.replace(region: MTLRegionMake2D(0, 0, 256, full), mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: 4096) }
            if count % 256 > 0 { target.replace(region: MTLRegionMake2D(0, full, count % 256, 1), mipmapLevel: 0, withBytes: bytes.baseAddress! + full * 4096, bytesPerRow: 4096) }
        }
        return count
    }

    private func write(_ i: Int) {
        let p = plants[i]
        var record = [SIMD4(p.place.x, p.place.y, p.place.z, p.gone ? 0 : p.size), SIMD4(p.turn, p.lean.x, p.lean.y, p.hue), SIMD4(p.snow, Float(Int(p.heat * 63)) + min(0.99, p.phase * 0.99), Float(Int(p.char * 63)) + min(0.99, p.sick * 0.99), Float(Int(p.moss * 63)) * 4 + p.tall)]
        records.replace(region: MTLRegionMake2D(i * 3 % 1023, i * 3 / 1023, 3, 1), mipmapLevel: 0, withBytes: &record, bytesPerRow: 48)
    }

    static func load(_ name: String, _ device: MTLDevice) -> MTLTexture? {
        guard let folder = Scans.shared.folder, let data = try? Data(contentsOf: folder.appendingPathComponent("\(name).ktx"), options: .alwaysMapped), data.count > 68 else { return nil }
        func word(_ at: Int) -> Int { data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: at, as: UInt32.self)) } }
        let formats: [Int: (Int, MTLPixelFormat, MTLPixelFormat)] = [0x0: (4, .astc_4x4_ldr, .astc_4x4_srgb), 0x2: (5, .astc_5x5_ldr, .astc_5x5_srgb), 0x4: (6, .astc_6x6_ldr, .astc_6x6_srgb), 0x7: (8, .astc_8x8_ldr, .astc_8x8_srgb)]
        let kind = word(28), wide = word(36), tall = word(40), levels = max(1, word(56))
        guard word(12) == 0x04030201, kind >= 0x93B0, kind <= 0x93DD, let (side, plain, bright) = formats[kind & 0xF], (1...8192).contains(wide), (1...8192).contains(tall), levels < 15 else { return nil }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: name.hasSuffix("albedo") ? bright : plain, width: wide, height: tall, mipmapped: levels > 1)
        plan.mipmapLevelCount = levels
        plan.usage = .shaderRead
        plan.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: plan) else { return nil }
        var at = 64 + word(60)
        for level in 0..<levels {
            guard at + 4 <= data.count else { return nil }
            let size = word(at), w = max(1, wide >> level), h = max(1, tall >> level), row = (w + side - 1) / side * 16
            at += 4
            guard size == row * ((h + side - 1) / side), at + size <= data.count else { return nil }
            data.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: level, withBytes: $0.baseAddress! + at, bytesPerRow: row) }
            at += (size + 3) & ~3
        }
        texture.label = name
        return texture
    }

    private static func grow(_ area: (SIMD2<Float>, SIMD2<Float>), _ survey: @escaping (Float, Float) -> ForestSite) -> [ForestPlant] {
        let pitch: Float = 1.7
        let columns = Int((area.1.x - area.0.x) / pitch), rows = Int((area.1.y - area.0.y) / pitch)
        struct Seat { var x: Float = 0, z: Float = 0, chance: Float = 0, size: Float = 0, rank: Float = 0; var site = ForestSite(height: 0) }
        var seats = [Seat](repeating: Seat(), count: columns * rows)
        seats.withUnsafeMutableBufferPointer { out in
            let box = ForestBox(pointer: out.baseAddress!)
            let ask = ForestAsk(body: survey)
            DispatchQueue.concurrentPerform(iterations: rows) { j in
                for i in 0..<columns {
                    var dice = ForestDice(j * columns + i + 90001)
                    let x = area.0.x + (Float(i) + dice.next()) * pitch, z = area.0.y + (Float(j) + dice.next()) * pitch
                    let s = ask.body(x, z)
                    var seat = Seat(x: x, z: z, rank: dice.next(), site: s)
                    if s.open > 0.01 || s.cut > 0.01 {
                        let climb = s.height + (forestNoise(x * 0.06 + 31, z * 0.06) - 0.5) * 16
                        let grove = forestNoise(x * 0.045 + 7, z * 0.045 + 3) * 0.52 + forestNoise(x * 0.115, z * 0.115 + 50) * 0.48 - 0.55 * forestStep(0.66, 0.80, forestNoise(x * 0.085 + 63, z * 0.085 + 11))
                        let ground = (1 - forestStep(0.95, 1.55, s.slope)) * (1 - 0.85 * forestStep(0.3, 0.85, s.scree)) * (1 - forestStep(0.25, 0.7, s.snow)) * forestStep(0.4, 1.6, s.cliff)
                        let water = 0.55 + 0.45 * forestStep(0.12, 0.45, s.moisture)
                        let line = 1 - forestStep(30, 52, climb - s.shelter * 10)
                        seat.chance = forestStep(0.36, 0.56, grove * 0.72 + s.shelter * 0.24 + s.moisture * 0.16) * ground * water * line
                        seat.size = (0.62 + 0.38 * s.shelter) * (1 - 0.72 * forestStep(16, 46, climb)) * (0.8 + 0.2 * water)
                    }
                    box.pointer[j * columns + i] = seat
                }
            }
        }
        var out: [ForestPlant] = [], taken: [SIMD2<Int32>: [SIMD3<Float>]] = [:]
        func clear(_ x: Float, _ z: Float, _ r: Float) -> Bool {
            let c = SIMD2(Int32(floor(x / 4)), Int32(floor(z / 4)))
            for j in -1...1 { for i in -1...1 { for o in taken[c &+ SIMD2(Int32(i), Int32(j))] ?? [] where hypot(o.x - x, o.y - z) < (o.z + r) { return false } } }
            return true
        }
        let order = seats.indices.sorted { seats[$0].rank < seats[$1].rank }
        for k in order {
            let seat = seats[k], s = seat.site
            var dice = ForestDice(k + 5551)
            let roll = dice.next(), x = seat.x, z = seat.z
            func put(_ kind: ForestKind, _ size: Float, tall: Float = 1, lean: SIMD2<Float>? = nil, sick: Float = 0, turn: Float? = nil, dx: Float = 0, dz: Float = 0, snow: Float = 0) {
                var y = s.height
                if dx != 0 || dz != 0 { y = survey(x + dx, z + dz).height }
                let tilt = SIMD2(s.normal.x, s.normal.z)
                out.append(ForestPlant(kind: kind, place: SIMD3(x + dx, y, z + dz), turn: turn ?? dice.next() * 6.283, lean: lean ?? tilt, size: size, tall: tall, hue: dice.next(), sick: sick, snow: snow, phase: dice.next(), moss: min(1, 0.15 + 0.6 * s.moisture * s.shelter + 0.55 * s.ancient)))
            }
            let cold = min(1, s.snow * 1.3 + 0.75 * forestStep(26, 44, s.height + (forestNoise(x * 0.1, z * 0.1) - 0.5) * 8)) * (1 - 0.35 * s.shelter)
            if s.cut > 0.3 && seat.chance > 0.12 {
                if roll < 0.16 && clear(x, z, 0.8) {
                    put(.stump, dice.span(0.7, 1.25), lean: .zero)
                    taken[SIMD2(Int32(floor(x / 4)), Int32(floor(z / 4))), default: []].append(SIMD3(x, z, 0.8))
                } else if roll < 0.185 && clear(x, z, 1.6) {
                    put(.brush, dice.span(0.8, 1.3), sick: dice.span(0.3, 0.9))
                    if dice.next() < 0.5 { let a = dice.next() * 6.283; for q in 0..<3 { put(.log, dice.span(0.8, 1.1), turn: a, dx: -sin(a) * 0.42 * Float(q), dz: -cos(a) * 0.42 * Float(q)) } }
                } else if roll < 0.30 { put(.grass, dice.span(0.7, 1.4), sick: 0.7) }
                continue
            }
            let chance = max(seat.chance, s.ancient * 0.9 * (1 - forestStep(1.1, 1.6, s.slope))) * s.open
            if roll > chance * 0.92 {
                if seat.chance > 0.02 && s.open > 0.3 && s.slope < 1.2 {
                    let edge = 1 - abs(seat.chance * 2 - 1)
                    let more = dice.next()
                    if more < 0.10 + 0.24 * edge { put(.grass, dice.span(0.7, 1.5), sick: dice.span(0.3, 1), snow: cold) }
                    else if more < 0.16 + 0.32 * edge && clear(x, z, 0.35) { put(.seedling, dice.span(0.4, 1.5), lean: SIMD2(dice.span(-0.08, 0.08), dice.span(-0.08, 0.08)), snow: cold) }
                    else if more < 0.30 + 0.34 * edge && s.moisture > 0.15 && cold < 0.4 { put(.fern, dice.span(0.7, 1.4), sick: dice.next() < 0.3 ? 0.8 : 0.15) }
                    else if more > 0.985 { put(.brush, dice.span(0.6, 1), sick: 0.8) }
                }
                continue
            }
            let old = s.ancient
            let age = old * 0.4 + dice.next() * 0.55 + forestNoise(x * 0.035 + 90, z * 0.035) * 0.75
            let dry = (1 - s.moisture) * 0.5 + (1 - s.shelter) * 0.45 + (forestNoise(x * 0.028, z * 0.028 + 200) - 0.5) * 0.9
            let high = seat.size, deep = seat.chance
            var kind: ForestKind, size: Float
            let pick = dice.next()
            if high < 0.36 { kind = pick < 0.55 ? .scrubSpruce : .flagSpruce; size = dice.span(0.55, 1.1) * (kind == .flagSpruce ? 0.55 : 1) * (0.5 + high) * 1.3 }
            else if high < 0.52 { kind = pick < 0.45 ? .flagSpruce : pick < 0.62 ? .scrubSpruce : pick < 0.75 ? .snag : pick < 0.88 ? .youngSpruce : .broadPine; size = dice.span(0.5, 0.95) }
            else if dry > 0.62 { kind = age < 0.42 ? .youngPine : pick < 0.62 ? .tallPine : pick < 0.92 ? .broadPine : .snag; size = high * dice.span(0.72, 1.15) }
            else if age < 0.38 { kind = pick < 0.85 ? .youngSpruce : .youngPine; size = high * dice.span(0.45, 1.35) }
            else {
                kind = pick < 0.24 ? .oldSpruce : pick < 0.50 ? .tallSpruce : pick < 0.72 ? .broadSpruce : pick < 0.86 ? .thinSpruce : pick < 0.91 ? .broken : pick < 0.945 ? .snag : .tallPine
                size = high * (0.46 + 0.66 * min(1, age)) * dice.span(0.70, 1.18) * (dice.next() < 0.09 ? 1.28 : 1)
            }
            if old > 0.5 && high > 0.4 {
                kind = pick < 0.30 ? .elder : pick < 0.52 ? .oldSpruce : pick < 0.66 ? .tallSpruce : pick < 0.76 ? .snag : pick < 0.85 ? .broken : pick < 0.93 ? .youngSpruce : .thinSpruce
                size = max(high, 0.8) * dice.span(0.75, 1.2)
            }
            if deep < 0.45 && kind == .thinSpruce { kind = .broadSpruce }
            let full = kind.recipe!.height
            if full * size > s.lid { size = s.lid / full * dice.span(0.75, 1) }
            if size * full < 1.0 { continue }
            let room = min(1.9, 0.35 + full * size * 0.075) * (deep > 0.8 ? 0.85 : 1.05)
            if !clear(x, z, room) { continue }
            taken[SIMD2(Int32(floor(x / 4)), Int32(floor(z / 4))), default: []].append(SIMD3(x, z, room))
            let tilt = 0.02 + 0.10 * pow(dice.next(), 4), a = dice.next() * 6.283
            let blown = kind == .flagSpruce || kind == .scrubSpruce
            put(kind, size, tall: dice.span(0.88, 1.14), lean: SIMD2(cos(a), sin(a)) * tilt + tilt * SIMD2(s.normal.x, s.normal.z), sick: dice.next() < 0.05 ? dice.span(0.4, 0.9) : 0.12 * dice.next(), turn: blown ? dice.span(-0.5, 0.2) : nil, snow: cold)
            if full * size > 3.5 && cold < 0.8 && s.slope < 1.1 {
                put(.litter, dice.span(0.8, 1.3) * min(1.25, 0.4 + full * size * 0.05), snow: cold)
                let extras = dice.pick(3)
                for _ in 0..<extras {
                    let a = dice.next() * 6.283, r = dice.span(0.7, 2.2), more = dice.next()
                    let what: ForestKind = more < 0.42 ? .fern : more < 0.72 ? .grass : more < 0.90 ? .seedling : .brush
                    put(what, what == .brush ? dice.span(0.4, 0.8) : dice.span(0.5, 1.2), sick: what == .fern ? 0.2 : dice.span(0.3, 1), dx: cos(a) * r, dz: sin(a) * r, snow: cold)
                }
                if dice.next() < 0.035 + 0.12 * old && s.slope < 0.6 { put(.fallen, dice.span(0.7, 1.15), sick: 0.4, dx: 1.2, dz: 1.0, snow: cold) }
            }
        }
        return out
    }

    func update(time: Double, view: ForestView) {
        clock = time
        if !falls.isEmpty { topple(time) }
        breathe()
        if !stale, let old = last, simd_distance(old.eye, view.eye) < max(0.08, 0.0035 * abs(view.eye.y)), simd_dot(old.ahead, view.ahead) > 0.99997, simd_dot(old.up, view.up) > 0.9999, abs(old.pixels - view.pixels) < 1, abs(old.aspect - view.aspect) < 0.01 { return }
        last = view
        stale = false
        sort(view)
    }

    func update(time: Double, eye: SCNNode, size: CGSize) {
        if let scene { adopt(scene, time) }
        update(time: time, view: ForestView(eye, width: Float(size.width), height: Float(size.height)))
    }

    private func breathe() {
        let s = Air.shared.state
        let a = NSValue(scnVector4: SCNVector4(CGFloat(s.packed.x), CGFloat(s.packed.y), CGFloat(s.packed.z), CGFloat(s.packed.w)))
        let b = NSValue(scnVector4: SCNVector4(CGFloat(s.travel.x), CGFloat(s.travel.y), 0, 0))
        for body in [nearBody, farBody, shadeBody, nearVeil, farVeil] {
            body.setValue(a, forKey: "forestAir")
            body.setValue(b, forKey: "forestDrift")
        }
    }

    func tint(_ r: SIMD4<Float>, _ g: SIMD4<Float>, _ b: SIMD4<Float>) {
        for body in [nearBody, farBody] {
            for (key, v) in [("forestRed", r), ("forestGreen", g), ("forestBlue", b)] { body.setValue(NSValue(scnVector4: SCNVector4(CGFloat(v.x), CGFloat(v.y), CGFloat(v.z), CGFloat(v.w))), forKey: key) }
        }
    }

    func wet(_ amount: Float) { for body in [nearBody, farBody] { body.setValue(NSNumber(value: amount), forKey: "forestWet") } }

    func adopt(_ scene: SCNScene, _ time: Double = 0) {
        guard let map = scene.lightingEnvironment.contents as? MTLTexture, map.textureType == .typeCube else { return }
        if sky == ObjectIdentifier(map as AnyObject) && time - skyAt < 6 && time >= skyAt { return }
        sky = ObjectIdentifier(map as AnyObject)
        skyAt = time
        let strength = Float(scene.lightingEnvironment.intensity)
        guard let pipe = skyPipe, let out = device.makeBuffer(length: 48, options: .storageModeShared),
              let run = queue.makeCommandBuffer(), let pass = run.makeComputeCommandEncoder() else { return }
        pass.setComputePipelineState(pipe)
        pass.setTexture(map, index: 0)
        pass.setBuffer(out, offset: 0, index: 0)
        pass.dispatchThreadgroups(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        pass.endEncoding()
        run.addCompletedHandler { [weak self] _ in
            let v = out.contents().bindMemory(to: SIMD4<Float>.self, capacity: 3)
            let (r, g, b) = (v[0] * strength, v[1] * strength, v[2] * strength)
            DispatchQueue.main.async { self?.tint(r, g, b) }
        }
        run.commit()
        if Thread.isMainThread && time <= 0 { run.waitUntilCompleted(); let v = out.contents().bindMemory(to: SIMD4<Float>.self, capacity: 3); tint(v[0] * strength, v[1] * strength, v[2] * strength) }
    }

    private func sort(_ view: ForestView) {
        let sideX = simd_normalize(SIMD2(1, view.lens * view.aspect)), sideY = simd_normalize(SIMD2(1, view.lens))
        func seen(_ c: SIMD3<Float>, _ r: Float) -> Bool {
            let d = c - view.eye, z = simd_dot(d, view.ahead)
            if z < -r { return false }
            let x = abs(simd_dot(d, view.right)), y = abs(simd_dot(d, view.up)), pad = r + 0.6
            return x * sideX.x - z * sideX.y < pad && y * sideY.x - z * sideY.y < pad
        }
        let scale = view.pixels * quality
        var found: [(far: Float, plant: Int, size: Float)] = []
        found.reserveCapacity(4000)
        for (center, radius, list) in bounds where radius > 0 && seen(center, radius) {
            let away = simd_distance(center, view.eye) - radius
            let trivial = away > 0 && scale * 3.2 / away < 18
            for i in list {
                let p = plants[i]
                if p.gone || (trivial && !p.kind.tree) { continue }
                let k = p.kind.rawValue, r = reaches[k] * p.size
                let middle = p.place + SIMD3(p.lean.x * r * 0.5, r * 0.5, p.lean.y * r * 0.5)
                let far = max(0.5, simd_distance(middle, view.eye) - (p.kind.tree ? 0 : 0))
                let size = scale * r / far
                if size < 7 || (!p.kind.tree && size < p.kind.limits[0] * 0.8) { continue }
                if !seen(middle, r * 0.62 + 0.3) { continue }
                found.append((far, i, size))
            }
        }
        found.sort { $0.far < $1.far }
        var close: [SIMD4<Float>] = [], distant: [SIMD4<Float>] = []
        close.reserveCapacity(Forest.slots)
        distant.reserveCapacity(Forest.farSlots)
        var ease: Float = 1
        func share(_ size: Float, _ limit: Float, _ solid: Bool) -> Float { limit <= 0 ? 1 : max(0, min(1, (log(size * (solid ? ease : ease * ease) / limit) / 0.2231) * 0.5 + 0.5)) }
        func need() -> Int {
            var total = 0
            for f in found {
                let kind = plants[f.plant].kind, limits = kind.limits, meshes = blocks[kind.rawValue]
                var above: Float = 0
                for level in limits.indices where level < meshes.count {
                    let mine = share(f.size, limits[level], kind.solid)
                    if mine - above > 0.004 { total += meshes[level].count }
                    above = max(above, mine)
                    if mine >= 1 { break }
                }
            }
            return total
        }
        if need() > Forest.slots - 40 {
            var low: Float = 0.1, high: Float = 1
            for _ in 0..<9 { ease = (low * high).squareRoot(); if need() > Forest.slots - 40 { high = ease } else { low = ease } }
            ease = low
        }
        var drawn = [0, 0, 0, 0], quads = 0, dropped = 0
        for f in found {
            let kind = plants[f.plant].kind, k = kind.rawValue, limits = kind.limits, meshes = blocks[k]
            var above: Float = 0
            let fallen = simd_length(plants[f.plant].lean) > 0.35 && kind.tree
            for level in limits.indices {
                let mine = share(f.size, limits[level], kind.solid), part = mine - above
                if part > 0.004 {
                    let sign: Float = above > 0 ? -part : (part > 0.996 ? 2 : part)
                    let use = fallen ? min(level, 2) : level
                    if use < meshes.count {
                        let b = meshes[use]
                        if close.count + b.count <= Forest.slots {
                            for q in 0..<b.count { close.append(SIMD4(Float(b.first + q), Float(f.plant), sign, 0)) }
                            quads += b.quads
                            drawn[use] += 1
                        } else {
                            dropped += 1
                            if kind.tree {
                                distant.append(SIMD4(Float(f.plant), sign, Float(k), 0))
                                drawn[3] += 1
                            }
                        }
                    } else if kind.tree {
                        distant.append(SIMD4(Float(f.plant), sign, Float(k), 0))
                        drawn[3] += 1
                        quads += 1
                    }
                }
                above = max(above, mine)
                if mine >= 1 { break }
            }
        }
        turn = (turn + 1) % 3
        let a = Forest.fill(near[turn], close, Forest.slots), b = Forest.fill(far[turn], distant, Forest.farSlots)
        for body in [nearBody, nearVeil] { body.setValue(SCNMaterialProperty(contents: near[turn]), forKey: "forestList") }
        for body in [farBody, farVeil] { body.setValue(SCNMaterialProperty(contents: far[turn]), forKey: "forestList") }
        nearPart.primitiveRange = NSRange(location: 0, length: a * 128)
        farPart.primitiveRange = NSRange(location: 0, length: b * 2)
        for node in root.childNodes {
            if node.name?.hasPrefix("Forest near") == true { node.isHidden = a == 0 }
            if node.name?.hasPrefix("Forest far") == true { node.isHidden = b == 0 }
        }
        stats.drawn = drawn
        stats.quads = quads
        stats.dropped = dropped
        stats.ease = ease
    }

    func clear(x: Double, z: Double, radius: Double, time: Double? = nil) {
        let at = SIMD2(Float(x), Float(z)), reach = Float(radius)
        let c = SIMD2(Int32(floor(at.x / 16)), Int32(floor(at.y / 16)))
        let ring = Int32((reach / 16).rounded(.up)) + 1
        for j in -ring...ring {
            for i in -ring...ring {
                for k in cells[c &+ SIMD2(i, j)] ?? [] where !plants[k].gone {
                    let away = SIMD2(plants[k].place.x, plants[k].place.z) - at, far = simd_length(away)
                    if far > reach { continue }
                    if !plants[k].kind.tree {
                        if far < reach * 0.8 && plants[k].kind != .stump { plants[k].gone = true; write(k) }
                        continue
                    }
                    let heading = far > 0.05 ? away / far : SIMD2(1, 0)
                    fell(k, heading: heading, time: (time ?? clock) + Double(far / reach) * 0.35, cut: false)
                }
            }
        }
        arrange()
        stale = true
    }

    func trees(near at: SIMD2<Float>, radius: Float) -> [ForestTrunk] {
        let c = SIMD2(Int32(floor(at.x / 16)), Int32(floor(at.y / 16))), ring = Int32((radius / 16).rounded(.up))
        var out: [ForestTrunk] = []
        for j in -ring...ring {
            for i in -ring...ring {
                for k in cells[c &+ SIMD2(i, j)] ?? [] where !plants[k].gone && simd_distance(SIMD2(plants[k].place.x, plants[k].place.z), at) <= radius { if let t = tree(k) { out.append(t) } }
            }
        }
        return out
    }

    func tree(_ id: Int) -> ForestTrunk? {
        guard plants.indices.contains(id), !plants[id].gone, let recipe = plants[id].kind.recipe else { return nil }
        let p = plants[id], down = simd_length(p.lean)
        return ForestTrunk(id: id, kind: p.kind, place: p.place, height: recipe.height * p.size * p.tall, radius: recipe.spread * p.size, girth: (recipe.height * 0.0115 + 0.022) * recipe.girth * p.size, wet: p.moss, char: p.char, heat: p.heat, fallen: forestStep(0.3, 0.95, down), heading: down > 0.01 ? p.lean / down : .zero)
    }

    func burn(_ id: Int, char: Float, heat: Float) {
        guard plants.indices.contains(id) else { return }
        let c = max(0, min(1, char)), h = max(0, min(1, heat))
        if Int(c * 63) == Int(plants[id].char * 63) && Int(h * 63) == Int(plants[id].heat * 63) { (plants[id].char, plants[id].heat) = (c, h); return }
        (plants[id].char, plants[id].heat) = (c, h)
        write(id)
    }

    func fell(_ id: Int, heading: SIMD2<Float>, time: Double? = nil, cut: Bool = true) {
        guard plants.indices.contains(id), plants[id].kind.tree, !plants[id].gone, !falls.contains(where: { $0.plant == id }) else { return }
        let way = simd_length(heading) > 0.01 ? simd_normalize(heading) : SIMD2(1, 0), p = plants[id]
        falls.append((id, way, time ?? clock, 1.5, p.lean))
        stale = true
        guard spare < reserve.count else { return }
        let s = reserve.lowerBound + spare
        spare += 1
        let size = p.size * (p.kind.recipe?.height ?? 12) / 18 * (p.kind.recipe?.girth ?? 1)
        plants[s] = ForestPlant(kind: cut ? .stump : .shattered, place: p.place, turn: atan2(way.x, way.y), size: max(0.35, min(2.4, size)), hue: p.hue, phase: 0, moss: p.moss, char: p.char)
        cells[SIMD2(Int32(floor(p.place.x / 16)), Int32(floor(p.place.z / 16))), default: []].append(s)
        write(s)
        arrange()
    }

    private func topple(_ time: Double) {
        var rest: [(plant: Int, heading: SIMD2<Float>, begun: Double, goal: Float, seat: SIMD2<Float>)] = []
        for f in falls {
            let t = Float(time - f.begun)
            if t <= 0 { rest.append(f); continue }
            let height = (plants[f.plant].kind.recipe?.height ?? 10) * plants[f.plant].size
            let pace = sqrt(14 / max(2, height))
            let angle = min(f.goal, 0.045 * (cosh(min(8, t * pace * 1.25)) - 1) + 0.02 * t)
            let settle = angle >= f.goal ? f.goal : angle
            let axis = f.heading * sin(settle)
            plants[f.plant].lean = f.seat * (1 - settle / f.goal) + axis
            write(f.plant)
            stale = true
            if angle < f.goal { rest.append(f) }
        }
        falls = rest
    }

    func reset() {
        for i in plants.indices where plants[i].gone != first[i].gone || plants[i].lean != first[i].lean || plants[i].place != first[i].place || plants[i].char != first[i].char || plants[i].heat != first[i].heat {
            plants[i] = first[i]
            write(i)
        }
        falls = []
        for i in reserve { for (key, list) in cells where list.contains(i) { cells[key] = list.filter { $0 != i } } }
        spare = 0
        arrange()
        stale = true
    }

    static func text(_ name: String) -> String {
        if let folder = ProcessInfo.processInfo.environment["VESPER_FOREST"], let found = try? String(contentsOfFile: "\(folder)/\(name).metal", encoding: .utf8) { return found }
        return forestShaders[name] ?? ""
    }
}

struct ForestBox<T>: @unchecked Sendable { let pointer: UnsafeMutablePointer<T> }
struct ForestAsk: @unchecked Sendable { let body: (Float, Float) -> ForestSite }

enum ForestPlan {
    static let oldWood = (center: SIMD2<Float>(-104, 44), radius: Float(30))

    static func ancient(_ x: Float, _ z: Float) -> Float {
        let ragged = (forestNoise(x * 0.07 + 5, z * 0.07 + 60) - 0.5) * 14
        return 1 - forestStep(oldWood.radius - 8, oldWood.radius + 3, simd_distance(SIMD2(x, z), oldWood.center) + ragged)
    }
}

#if !FOREST_STUDIO
extension ForestPlan {
    static let bounds = (SIMD2<Float>(-196, -210), SIMD2<Float>(196, 140))
    nonisolated(unsafe) static var growth: ((Float, Float) -> Float)?

    static func site(_ x: Float, _ z: Float) -> ForestSite {
        let g = surveyGround(x, z)
        var s = ForestSite(height: g.height, normal: g.normal, slope: g.slope, moisture: g.drain, shelter: g.shelter, scree: g.scree, snow: g.snow, cliff: g.cliff)
        if g.built || g.water > 0.3 || Site.inside(Site.Spot(Double(x), Double(z))) { s.open = 0; return s }
        let p = Site.Spot(Double(x), Double(z))
        let wall = Float(Site.walls.filter { $0.ring == .outer }.map { $0.gap(p) }.min() ?? 99)
        var way: Float = 99, open: Float = 1, ground: Float = 99
        for path in Site.paths where !(Site.zones[path.from].inside && Site.zones[path.to].inside) {
            way = min(way, Float(Site.distance(p, Site.zones[path.from].at, Site.zones[path.to].at) - path.width * 0.5))
        }
        for zone in Site.zones where !zone.inside {
            let d = Float(hypot(x - Float(zone.at.x), z - Float(zone.at.z)) - Float(zone.radius))
            let rough = d + (forestNoise(x * 0.12, z * 0.12 + 9) - 0.5) * 7
            open = min(open, max(Float(zone.cover) * 0.8, forestStep(-2, 5, rough)))
            if zone.cover < 0.2 { ground = min(ground, d) }
        }
        let hidden = 1 - forestStep(14, 24, hypot(x - 80, z + 34) * 0.8)
        let killing = forestStep(24 - 12 * hidden, 38 - 14 * hidden, wall + (forestNoise(x * 0.09 + 3, z * 0.09) - 0.5) * 9)
        let trail = forestStep(0.8, 3.6, way + (forestNoise(x * 0.3, z * 0.3) - 0.5) * 2)
        let camp = Float(hypot(x, z - 78)) - 30
        let raid = 1 - forestStep(10, 24, min(camp, ground + 6) + (forestNoise(x * 0.1, z * 0.1 + 77) - 0.5) * 12)
        s.ancient = ancient(x, z) * trail
        s.open = open * killing * trail * (1 - raid * 0.92 * (1 - s.ancient))
        s.cut = max((1 - killing) * forestStep(9, 13, wall), raid) * forestStep(-3, 0, way - 1) * (1 - s.ancient) * (g.field ? 0.25 : 1)
        if g.field && abs(x) < 47 && z > -45 && z < 76 { s.open = 0; s.cut *= 0.4 }
        s.cut *= 1 - g.lane
        if let growth { s.open *= growth(x, z) }
        let edge = max(abs(x) - 47, -45 - z, z - 76)
        s.lid = 7 + max(0, edge) * 0.75 + s.ancient * 18
        return s
    }
}

func makeForest(quality: Float = 1) -> SCNNode {
    guard let forest = Forest(bounds: ForestPlan.bounds, survey: ForestPlan.site) else { return SCNNode() }
    forest.quality = quality
    forest.root.setValue(forest, forKey: "forest")
    return forest.root
}
#endif

private let forestCommon = """
struct ForestRecord { float3 place; float size; float turn; float2 lean; float hue; float snow; float phase; float heat; float sick; float char_; float tall; float moss; };
static float4 forestPick(texture2d<float> t, uint k, uint wide) { return t.read(uint2(k % wide, k / wide)); }
static ForestRecord forestRecord(texture2d<float> t, uint id) {
    float4 a = forestPick(t, id * 3, 1023), b = forestPick(t, id * 3 + 1, 1023), c = forestPick(t, id * 3 + 2, 1023);
    ForestRecord r;
    r.place = a.xyz; r.size = a.w; r.turn = b.x; r.lean = b.yz; r.hue = b.w; r.snow = c.x;
    r.phase = fract(c.y); r.heat = floor(c.y) / 63.0;
    r.sick = fract(c.z); r.char_ = floor(c.z) / 63.0;
    float m = floor(c.w / 4.0);
    r.moss = m / 63.0; r.tall = c.w - m * 4.0;
    return r;
}
static float3 forestTilt(float3 q, float2 lean) {
    float s = min(0.9999, dot(lean, lean));
    float c = sqrt(1.0 - s);
    float3 w = float3(lean.y, 0.0, -lean.x);
    float3 k = cross(w, q);
    return q + k + cross(w, k) / (1.0 + c);
}
static float3 forestSpin(float3 p, float a) { float c = cos(a), s = sin(a); return float3(p.x * c + p.z * s, p.y, -p.x * s + p.z * c); }
static float2 forestBend(float4 air, float2 travel, float3 place, float tall, float phase, float stiff) {
    float2 w = airWind(air, travel, place.xz, tall);
    float speed = length(w), beat = 1.55 / sqrt(max(1.0, tall) * 0.12 + 0.35);
    float swing = sin(air.w * beat + phase * 6.283) * 0.55 + sin(air.w * beat * 1.63 + phase * 17.0) * 0.2;
    return w * (speed * 0.00030 * tall) * (1.0 + swing) * stiff + float2(-w.y, w.x) * tall * 0.0004 * sin(air.w * beat * 0.83 + phase * 11.0);
}
"""

private let forestNear = """
#pragma varyings
float3 forestWorld;
float3 forestFacing;
float2 forestUV;
float4 forestA;
float4 forestB;
float4 forestC;
"""

private let forestShade = """
static float forestDither(float2 p) { return fract(52.9829189 * fract(dot(floor(p), float2(0.06711056, 0.00583715)))); }
static bool forestDrop(float share, float2 p) {
    float d = forestDither(p);
    return share > 0.0 ? d >= share : d < 1.0 + share;
}
static float forestGrain(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float4 h = fract(sin(float4(dot(i, float2(127.1, 311.7)), dot(i + float2(1, 0), float2(127.1, 311.7)), dot(i + float2(0, 1), float2(127.1, 311.7)), dot(i + 1.0, float2(127.1, 311.7)))) * 43758.5453);
    return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}
static float3 forestLeafTone(float3 c, float hue, float sick, float char_) {
    float l = dot(c, float3(0.2126, 0.7152, 0.0722));
    float3 cool = float3(0.80, 1.00, 0.86), warm = float3(1.16, 1.02, 0.70);
    float3 g = mix(float3(l), c, 0.86) * mix(cool, warm, hue) * (0.80 + 0.42 * fract(hue * 7.3));
    float3 rust = l * float3(1.75, 0.98, 0.46);
    g = mix(g, rust, smoothstep(0.15, 0.85, sick));
    return mix(g, float3(0.018, 0.015, 0.013), smoothstep(0.05, 0.6, char_));
}
static float3 forestSkyLight(float3 n, float4 r, float4 g, float4 b) { float4 k = float4(n, 1.0); return max(float3(dot(r, k), dot(g, k), dot(b, k)), 0.0); }
"""

private let forestFar = """
#pragma varyings
float3 forestSpot;
float3 forestFrom;
float4 forestPickA;
float4 forestA;
float4 forestB;
float4 forestC;
float4 forestD;
float3 forestWorld;
"""

private let forestFarcommon = """
static float forestHash(float3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
struct ForestPose { float3 toward, right, up; };
static ForestPose forestPose(float way, float row) {
    float a = way * 0.7853982, e = row * 0.407;
    ForestPose p;
    p.toward = float3(sin(a) * cos(e), sin(e), cos(a) * cos(e));
    p.right = float3(cos(a), 0.0, -sin(a));
    p.up = cross(p.toward, p.right);
    return p;
}
static float2 forestSheet(float2 local, float way, float row, float kind) {
    float2 margin = float2(4.0 / 160.0, 4.0 / 320.0);
    float2 inside = margin + clamp(local, 0.0, 1.0) * (1.0 - 2.0 * margin);
    float2 cell = float2(fmod(way, 8.0) + 8.0 * fmod(kind, 4.0), row + 4.0 * floor(kind / 4.0));
    return (cell + inside) / float2(32.0, 16.0);
}
"""

private let forestShaders: [String: String] = [
"farGeometry": """
#pragma arguments
texture2d<float> forestRecords;
texture2d<float> forestList;
texture2d<float> forestSizes;
float4 forestAir;
float4 forestDrift;
\(forestFar)
#pragma declaration
\(Air.metal)
\(forestCommon)
#pragma body
uint slot = uint(round(_geometry.position.y * 65535.0)), corner = uint(round(_geometry.position.x * 65535.0));
float4 entry = forestPick(forestList, slot, 256);
ForestRecord r = forestRecord(forestRecords, uint(entry.x));
float2 bulk = forestSizes.read(uint2(uint(entry.z), 0)).xy;
float3 grow = r.size * float3(1.0, r.tall, 1.0);
float3 eye = scn_frame.inverseViewTransform[3].xyz;
float3 from = forestSpin(forestTilt(eye - r.place, -r.lean), -r.turn) / grow;
float3 middle = float3(0.0, bulk.y * 0.5, 0.0);
float3 toward = normalize(from - middle);
float rise = clamp(asin(toward.y), 0.0, 1.35);
float3 right = normalize(cross(float3(0.0, 1.0, 0.0), toward));
float3 up = cross(toward, right);
float2 half_ = float2(bulk.x, bulk.y * 0.5 * cos(rise) + bulk.x * sin(rise)) * float2(1.12, 1.06);
float2 c = float2(corner == 1 || corner == 2 ? 1.0 : -1.0, corner >= 2 ? 1.0 : -1.0);
float3 spot = middle + toward * bulk.x * 0.45 + right * c.x * half_.x + up * c.y * half_.y;
float3 w = r.place + forestTilt(forestSpin(spot * grow, r.turn), r.lean);
float tall = bulk.y * r.size;
float2 bend = forestBend(forestAir, forestDrift.xy, r.place, tall, r.phase, 1.0) / r.size;
float away = max(1.0, distance(eye, w));
float focal = scn_frame.projectionTransform[1][1] * scn_frame.viewportSize.y * 0.5;
float way = atan2(toward.x, toward.z) / 0.7853982;
way = way < 0.0 ? way + 8.0 : way;
out.forestSpot = spot;
out.forestFrom = from;
out.forestPickA = float4(way, min(rise / 0.407, 2.999), entry.z, max(0.0, log2((2.0 * half_.y * r.size / 320.0) * focal / away) * -1.0));
out.forestA = float4(bulk, r.hue, r.snow);
out.forestB = float4(entry.y, r.sick, r.char_, r.heat);
out.forestC = float4(forestSpin(float3(bend.x, 0.0, bend.y), -r.turn).xz, entry.x, r.turn);
out.forestD = float4(length(airWind(forestAir, forestDrift.xy - forestAir.xy * 0.45, r.place.xz, tall * 0.7)), forestAir.w, r.phase, r.moss);
out.forestWorld = w;
_geometry.position = r.size > 0.0 ? float4(w, 1.0) : float4(NAN);
""",
"farSurface": """
#pragma arguments
texture2d<float> farAlbedo;
texture2d<float> farNormal;
float4 forestRed;
float4 forestGreen;
float4 forestBlue;
float forestWet;
\(forestFar)
#pragma declaration
constexpr sampler forestSoft(filter::linear, mip_filter::linear, address::clamp_to_edge);
\(forestShade)
\(forestFarcommon)
#pragma body
float2 screen = in.fragmentPosition.xy;
if (forestDrop(in.forestB.x, screen)) discard_fragment();
float3 ray = normalize(in.forestSpot - in.forestFrom);
float radius = in.forestA.x, tall = in.forestA.y, coarse = in.forestPickA.w, id = in.forestC.z;
float3 middle = float3(0.0, tall * 0.5, 0.0);
float2 anchor = floor(float2(dot(in.forestSpot.xz, float2(1.0, 0.7)), in.forestSpot.y) / tall * 320.0 / exp2(coarse));
float w0 = fract(in.forestPickA.x), w1 = fract(in.forestPickA.y);
float way = fmod(floor(in.forestPickA.x) + (forestHash(float3(anchor, id)) < smoothstep(0.22, 0.78, w0) ? 1.0 : 0.0), 8.0);
float row = floor(in.forestPickA.y) + (forestHash(float3(anchor.yx, id + 7.0)) < smoothstep(0.22, 0.78, w1) ? 1.0 : 0.0);
ForestPose pose = forestPose(way, row);
float rise = row * 0.407;
float2 half_ = float2(radius, tall * 0.5 * cos(rise) + radius * sin(rise));
float deep = radius * cos(rise) + tall * 0.5 * sin(rise);
float slope = dot(ray, pose.toward);
float3 hit = in.forestSpot + ray * (dot(middle - in.forestSpot, pose.toward) / slope);
float h = saturate(hit.y / tall);
float2 bend = in.forestC.xy * pow(h, 1.7);
float ripple = in.forestD.x * (0.0045 * sin(in.forestD.y * 1.9 + hit.y * 2.1 + in.forestD.z * 30.0) + 0.0025 * sin(in.forestD.y * 5.1 + hit.y * 5.3 + hit.x * 3.0));
float3 give = float3(bend.x, ripple, bend.y);
float2 local = float2(dot(hit - give - middle, pose.right), dot(hit - give - middle, pose.up)) / half_ * 0.5 + 0.5;
local.y = 1.0 - local.y;
float depth = (farNormal.sample(forestSoft, forestSheet(local, way, row, in.forestPickA.z), level(min(coarse + 1.0, 4.0))).b * 2.0 - 1.0) * deep;
float3 place = in.forestSpot + ray * (dot(middle + pose.toward * depth - in.forestSpot, pose.toward) / slope);
local = float2(dot(place - give - middle, pose.right), dot(place - give - middle, pose.up)) / half_ * 0.5 + 0.5;
local.y = 1.0 - local.y;
if (any(local < 0.0) || any(local > 1.0)) discard_fragment();
float2 uv = forestSheet(local, way, row, in.forestPickA.z);
float fine = clamp(coarse - 0.35, 0.0, 4.0);
float4 t = farAlbedo.sample(forestSoft, uv, level(fine));
float cover = t.a * (1.0 + fine * 0.14);
if (cover < 0.34 + 0.30 * forestDither(screen + 11.0)) discard_fragment();
float4 m = farNormal.sample(forestSoft, uv, level(fine));
float sick = in.forestB.y, burnt = in.forestB.z, heat = in.forestB.w, snow = in.forestA.w, hue = in.forestA.z;
float2 e = m.xy * 2.0 - 1.0;
float3 o = pose.right * e.x + pose.up * e.y + pose.toward * sqrt(max(0.02, 1.0 - dot(e, e)));
float ct = cos(in.forestC.w), st = sin(in.forestC.w);
float3 n = normalize(float3(o.x * ct + o.z * st, o.y, -o.x * st + o.z * ct));
float shade = m.a;
float3 base = t.rgb;
float leafy = smoothstep(0.0, 0.012, base.g - base.r * 1.02);
float lost = max(smoothstep(0.35, 0.95, burnt), smoothstep(0.5, 1.0, sick) * 0.6) * leafy;
if (lost > 0.0 && forestHash(float3(anchor, id + 3.0)) < lost) discard_fragment();
float3 color = mix(mix(base, float3(0.014), smoothstep(0.0, 0.6, burnt)), forestLeafTone(base, hue, sick, burnt), leafy) * mix(1.0, mix(0.56, 0.82, leafy), forestWet);
float lie = saturate(n.y * 1.2 - 0.25) * smoothstep(0.25, 0.8, shade);
float cap = smoothstep(0.62, 0.42, forestGrain(place.xz * 3.1 + place.y) / max(0.01, snow * 1.9 * lie)) * step(0.03, snow) * (1.0 - smoothstep(0.02, 0.2, burnt));
color = mix(color, float3(0.62, 0.66, 0.71), cap * 0.9);
float thin = leafy * 0.8 * (1.0 - 0.6 * cap) * (1.0 - smoothstep(0.1, 0.6, burnt)), gloss = 0.5 * forestWet * (1.0 - cap);
float3 eye = scn_frame.inverseViewTransform[3].xyz;
float3 toward = normalize(eye - in.forestWorld);
float3 sky = forestSkyLight(n, forestRed, forestGreen, forestBlue);
float rim = 0.02 + 0.55 * pow(1.0 - saturate(dot(n, toward)), 5.0);
float3 mirror = forestSkyLight(reflect(-toward, n), forestRed, forestGreen, forestBlue);
_surface.diffuse = float4(color * (0.30 + 0.70 * shade), 1.0);
_surface.normal = normalize((scn_frame.viewTransform * float4(n, 0.0)).xyz);
_surface.ambient = float4(0.0);
_surface.emission = float4(color * sky * shade * shade * (1.0 + thin * 0.3) + mirror * rim * gloss * shade + float3(1.0, 0.24, 0.045) * heat * heat * smoothstep(0.7, 0.9, forestHash(float3(anchor, id))) * 0.8, 1.0);
_surface.specular = float4(float3(gloss * shade), 1.0);
_surface.shininess = thin;
""",
"farVeil": """
#pragma arguments
texture2d<float> farAlbedo;
texture2d<float> farNormal;
\(forestFar)
#pragma declaration
constexpr sampler forestSoft(filter::linear, mip_filter::linear, address::clamp_to_edge);
\(forestShade)
\(forestFarcommon)
#pragma body
float2 screen = in.fragmentPosition.xy;
if (forestDrop(in.forestB.x, screen)) discard_fragment();
float3 ray = normalize(in.forestSpot - in.forestFrom);
float radius = in.forestA.x, tall = in.forestA.y, coarse = in.forestPickA.w, id = in.forestC.z;
float3 middle = float3(0.0, tall * 0.5, 0.0);
float2 anchor = floor(float2(dot(in.forestSpot.xz, float2(1.0, 0.7)), in.forestSpot.y) / tall * 320.0 / exp2(coarse));
float w0 = fract(in.forestPickA.x), w1 = fract(in.forestPickA.y);
float way = fmod(floor(in.forestPickA.x) + (forestHash(float3(anchor, id)) < smoothstep(0.22, 0.78, w0) ? 1.0 : 0.0), 8.0);
float row = floor(in.forestPickA.y) + (forestHash(float3(anchor.yx, id + 7.0)) < smoothstep(0.22, 0.78, w1) ? 1.0 : 0.0);
ForestPose pose = forestPose(way, row);
float rise = row * 0.407;
float2 half_ = float2(radius, tall * 0.5 * cos(rise) + radius * sin(rise));
float deep = radius * cos(rise) + tall * 0.5 * sin(rise);
float slope = dot(ray, pose.toward);
float3 hit = in.forestSpot + ray * (dot(middle - in.forestSpot, pose.toward) / slope);
float h = saturate(hit.y / tall);
float2 bend = in.forestC.xy * pow(h, 1.7);
float ripple = in.forestD.x * (0.0045 * sin(in.forestD.y * 1.9 + hit.y * 2.1 + in.forestD.z * 30.0) + 0.0025 * sin(in.forestD.y * 5.1 + hit.y * 5.3 + hit.x * 3.0));
float3 give = float3(bend.x, ripple, bend.y);
float2 local = float2(dot(hit - give - middle, pose.right), dot(hit - give - middle, pose.up)) / half_ * 0.5 + 0.5;
local.y = 1.0 - local.y;
float depth = (farNormal.sample(forestSoft, forestSheet(local, way, row, in.forestPickA.z), level(min(coarse + 1.0, 4.0))).b * 2.0 - 1.0) * deep;
float3 place = in.forestSpot + ray * (dot(middle + pose.toward * depth - in.forestSpot, pose.toward) / slope);
local = float2(dot(place - give - middle, pose.right), dot(place - give - middle, pose.up)) / half_ * 0.5 + 0.5;
local.y = 1.0 - local.y;
if (any(local < 0.0) || any(local > 1.0)) discard_fragment();
float2 uv = forestSheet(local, way, row, in.forestPickA.z);
float fine = clamp(coarse - 0.35, 0.0, 4.0);
float4 t = farAlbedo.sample(forestSoft, uv, level(fine));
float cover = t.a * (1.0 + fine * 0.14);
if (cover < 0.34 + 0.30 * forestDither(screen + 11.0)) discard_fragment();
""",
"lighting": """
float3 fn = _surface.normal, fl = _light.direction, fv = _surface.view;
float3 forestLit = _light.intensity.rgb * (_light._att * 0.31831);
float facing = dot(fn, fl), thinness = _surface.shininess;
float front = saturate((facing + 0.32 * thinness) / (1.0 + 0.32 * thinness));
float ahead = pow(saturate(-dot(fv, fl)), 5.0);
float through = thinness * (0.16 * saturate(0.35 - facing) + 0.55 * ahead * saturate(0.6 - facing * 0.5));
_lightingContribution.diffuse += forestLit * (front * (1.0 - 0.25 * thinness) + through * float3(1.12, 1.10, 0.62));
float3 fh = normalize(fl + fv);
float nh = saturate(dot(fn, fh));
float d = 1.0 - nh * nh * 0.93;
float f = 0.04 + 0.96 * pow(1.0 - saturate(dot(fl, fh)), 5.0);
_lightingContribution.specular += forestLit * saturate(facing) * f * 0.07 / (4.0 * d * d + 0.02);
""",
"nearGeometry": """
#pragma arguments
texture2d<float> forestShapes;
texture2d<float> forestRecords;
texture2d<float> forestList;
float4 forestAir;
float4 forestDrift;
\(forestNear)
#pragma declaration
\(Air.metal)
\(forestCommon)
#pragma body
uint slot = uint(round(_geometry.position.y * 65535.0)), corner = uint(round(_geometry.position.x * 65535.0));
float4 entry = forestPick(forestList, slot, 256);
uint at = (uint(entry.x) * 256 + corner) * 2;
float4 a = forestShapes.read(uint2(at % 2048, at / 2048)), b = forestShapes.read(uint2(at % 2048 + 1, at / 2048));
ForestRecord r = forestRecord(forestRecords, uint(entry.y));
float3 p = a.xyz * 32.0 - float3(16.0, 2.0, 16.0);
uint bits = uint(round(a.w * 65535.0)), octa = uint(round(b.z * 65535.0)), tail = uint(round(b.w * 65535.0));
float reach = float(bits >> 8) / 255.0, phase = float((bits >> 3) & 31) / 31.0, skin = float(bits & 7);
float2 o = float2(float(octa >> 8), float(octa & 255)) / 255.0 * 2.0 - 1.0;
float3 n = float3(o.x, 1.0 - abs(o.x) - abs(o.y), o.y);
if (n.y < 0.0) n.xz = (1.0 - abs(n.zx)) * select(float2(-1.0), float2(1.0), n.xz >= 0.0);
n = normalize(n);
float shade = float(tail >> 8) / 255.0, flutter = float(tail & 255) / 255.0;
float3 q = forestSpin(p * r.size * float3(1.0, r.tall, 1.0), r.turn);
float3 facing = normalize(forestTilt(forestSpin(n, r.turn), r.lean));
float up = max(0.0, q.y);
q = forestTilt(q, r.lean);
float lying = dot(r.lean, r.lean);
if (skin < 0.5 || reach > 0.0 || p.y > 0.6) {
    float tall = 12.0 * r.size;
    float free = 1.0 - smoothstep(0.1, 0.6, lying);
    if (skin < 3.5) {
        float2 bend = forestBend(forestAir, forestDrift.xy, r.place, max(3.0, tall), r.phase, free);
        float h = min(1.4, up / max(2.0, tall));
        q.xz += bend * pow(h, 1.7);
        q.y -= dot(bend, bend) * h * h / max(2.0, tall) * 0.5;
    }
    float2 late = airWind(forestAir, forestDrift.xy - forestAir.xy * 0.45, r.place.xz + q.xz, up + 0.3);
    float force = length(late);
    float ph = phase * 6.283 + r.phase * 23.0;
    q.xz += late * reach * 0.018 * (1.0 + 0.5 * sin(forestAir.w * 2.3 + ph));
    q.y += reach * force * (0.010 * sin(forestAir.w * (1.7 + phase) + ph) + 0.006 * sin(forestAir.w * 3.9 + ph * 1.7) - 0.003);
    float beat = forestAir.w * (6.0 + 5.0 * fract(phase * 7.0)) + dot(p, float3(3.1, 4.7, 2.3)) + ph;
    q += facing * flutter * min(force, 14.0) * 0.0016 * (sin(beat) + 0.5 * sin(beat * 1.9));
}
float3 w = r.place + q;
if (skin > 3.5) {
    float3 eye = scn_frame.inverseViewTransform[3].xyz;
    w += normalize(eye - w) * 0.45 * smoothstep(0.35, 1.0, length(p.xz) / 2.3) * min(1.0, distance(eye, w) * 0.1);
}
out.forestWorld = w;
out.forestFacing = facing;
out.forestUV = b.xy;
out.forestA = float4(shade, r.hue, r.snow, skin);
out.forestB = float4(entry.z, r.sick, r.char_, r.heat);
out.forestC = float4(r.moss, r.phase, up, r.size);
_geometry.position = r.size > 0.0 ? float4(w, 1.0) : float4(NAN);
""",
"nearSurface": """
#pragma arguments
texture2d<float> leafAlbedo;
texture2d<float> leafNormal;
texture2d_array<float> forestTones;
texture2d_array<float> forestRelief;
float4 forestRed;
float4 forestGreen;
float4 forestBlue;
float forestWet;
\(forestNear)
#pragma declaration
constexpr sampler forestLeafy(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(2));
constexpr sampler forestTiled(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
\(forestShade)
#pragma body
float2 screen = in.fragmentPosition.xy;
if (forestDrop(in.forestB.x, screen)) discard_fragment();
float3 eye = scn_frame.inverseViewTransform[3].xyz;
float3 ray = in.forestWorld - eye;
float span = length(ray);
float skin = round(in.forestA.w), shade = in.forestA.x, hue = in.forestA.y, snow = in.forestA.z, sick = in.forestB.y, burnt = in.forestB.z, heat = in.forestB.w, moss = in.forestC.x;
float3 px = dfdx(in.forestWorld), py = dfdy(in.forestWorld);
float3 flat = normalize(cross(px, py));
flat = dot(flat, ray) > 0.0 ? -flat : flat;
float3 n = normalize(in.forestFacing);
float2 uv = in.forestUV, dx = dfdx(uv), dy = dfdy(uv);
float3 color; float thin = 0.0, gloss = 0.4, glow = 0.0;
float wet = forestWet;
if (skin < 0.5) {
    if (span < 1.0 && forestDither(screen) > (span - 0.45) * 1.8) discard_fragment();
    float4 t = leafAlbedo.sample(forestLeafy, uv, bias(-0.3));
    float cover = t.a * (1.0 + max(0.0, leafAlbedo.calculate_unclamped_lod(forestLeafy, uv)) * 0.22);
    float edge = saturate((cover - 0.42) / max(fwidth(cover), 0.02) + 0.5);
    float lost = max(smoothstep(0.35, 0.95, burnt), smoothstep(0.5, 1.0, sick) * 0.6);
    if (lost > 0.0 && forestGrain(uv * 190.0) < lost) discard_fragment();
    if (edge < 0.2 + 0.6 * forestDither(screen + 11.0)) discard_fragment();
    float4 m = leafNormal.sample(forestLeafy, uv);
    float3 bump = float3(m.xy * 2.0 - 1.0, 0.0);
    float r2 = dot(dx, dx) + dot(dy, dy);
    float3 along = normalize((px * dx.x + py * dy.x) / max(r2, 1e-12) + 1e-6), across = normalize((px * dx.y + py * dy.y) / max(r2, 1e-12) + 1e-6);
    float near = 1.0 - smoothstep(12.0, 60.0, span);
    n = normalize(n + (along * bump.x + across * bump.y) * (0.35 + 0.75 * near) + flat * 0.30 * near);
    color = forestLeafTone(t.rgb, hue, sick, burnt);
    thin = m.z * (1.0 - smoothstep(0.1, 0.6, burnt));
    color *= mix(1.0, 0.82, wet);
    gloss = 0.55 * wet;
    shade *= mix(0.75, 1.0, m.a);
} else if (skin < 3.5) {
    float3 world = in.forestWorld;
    float2 at = uv * 16.0;
    float2 gx = dx * 16.0, gy = dy * 16.0;
    float3 map; float3 t;
    if (skin < 1.5) {
        t = forestTones.sample(forestTiled, at, 1, gradient2d(gx, gy)).rgb;
        map = forestRelief.sample(forestTiled, at, 1, gradient2d(gx, gy)).xyz * 2.0 - 1.0;
        t = mix(t, t * float3(1.75, 1.15, 0.72), smoothstep(5.0, 11.0, in.forestC.z) * 0.8);
    } else {
        t = forestTones.sample(forestTiled, at * 1.2, 0, gradient2d(gx * 1.2, gy * 1.2)).rgb;
        map = forestRelief.sample(forestTiled, at * 1.2, 0, gradient2d(gx * 1.2, gy * 1.2)).xyz * 2.0 - 1.0;
        if (skin > 2.5) {
            float2 c = (uv - 0.5);
            float grain = forestGrain(float2(at.x * 90.0, at.y * 5.0)) * 0.6 + forestGrain(float2(at.x * 260.0, at.y * 11.0)) * 0.4;
            float rings = 0.72 + 0.28 * sin(length(c) * 420.0 + forestGrain(c * 40.0) * 5.0);
            float3 fresh = float3(0.34, 0.235, 0.135) * rings * (1.0 - 0.45 * smoothstep(0.075, 0.095, length(c)));
            t = abs(dot(n, float3(0, 1, 0))) > 0.9 || length(c) < 0.12 ? fresh * (0.75 + 0.35 * grain) : forestTones.sample(forestTiled, at * 0.8, 4, gradient2d(gx * 0.8, gy * 0.8)).rgb * (0.8 + 0.4 * grain);
            map = forestRelief.sample(forestTiled, at * 0.8, 2, gradient2d(gx * 0.8, gy * 0.8)).xyz * 2.0 - 1.0;
        }
    }
    float r2x = max(dot(dx, dx) + dot(dy, dy), 1e-12);
    float3 along = normalize((px * dx.x + py * dy.x) / r2x + 1e-6), across = normalize((px * dx.y + py * dy.y) / r2x + 1e-6);
    float near = 1.0 - smoothstep(15.0, 50.0, span);
    float3 bark = normalize(n + (along * map.x + across * map.y) * 1.35 * near);
    float patchy = forestGrain(world.xz * 1.1 + world.y * 0.7) * 0.5 + forestGrain(float2(world.x + world.z, world.y) * 5.5) * 0.5;
    float damp = saturate(moss * (0.55 + 0.65 * dot(n, normalize(float3(-0.35, 0.35, -0.85)))) * 1.25 + 0.25 * moss * exp(-in.forestC.z * 0.8));
    float grown = smoothstep(0.62, 0.40, patchy / max(damp * 1.9, 0.01)) * step(0.02, damp) * (1.0 - smoothstep(0.1, 0.5, burnt));
    if (grown > 0.01) {
        float3 fuzz = forestTones.sample(forestTiled, float2(world.x + world.z, world.y) * 0.8, 3).rgb;
        t = mix(t, fuzz * float3(0.60, 0.68, 0.36), grown * 0.92);
        bark = normalize(bark + n * grown * 0.8);
    }
    float lichen = smoothstep(0.66, 0.8, forestGrain(float2(world.x - world.z, world.y * 0.8) * 7.0 + 30.0)) * (1.0 - grown) * 0.35;
    t = mix(t, float3(0.16, 0.175, 0.150), lichen);
    n = bark;
    color = t * (0.82 + 0.3 * hue);
    float coal = smoothstep(0.0, 0.55, burnt + (patchy - 0.5) * 0.5 * step(0.01, burnt));
    color = mix(color, float3(0.013, 0.012, 0.012) * (0.6 + patchy), coal);
    float crack = smoothstep(0.55, 0.9, forestGrain(float2(at.x * 13.0, at.y * 7.0)) + heat * 0.25);
    glow = heat * heat * coal * crack * (0.7 + 0.3 * forestGrain(float2(in.forestC.y * 90.0 + world.y * 3.0, screen.x * 0.0)));
    color *= mix(1.0, 0.66, wet * (1.0 - grown * 0.5));
    gloss = (0.62 - 0.35 * grown) * wet;
} else {
    float2 c = uv * 2.0 - 1.0;
    float2 at = in.forestWorld.xz / 1.5;
    float3 t = forestTones.sample(forestTiled, at, 2).rgb;
    float ragged = length(c) + (forestGrain(in.forestWorld.xz * 1.6) - 0.5) * 0.55 + (forestGrain(in.forestWorld.xz * 9.0) - 0.5) * 0.35 + (forestGrain(in.forestWorld.xz * 47.0) - 0.5) * 0.25;
    if (smoothstep(0.86, 0.30, ragged) < 0.04 + 0.92 * forestDither(screen + 5.0)) discard_fragment();
    float bed = smoothstep(0.80 - 0.5 * moss, 0.95 - 0.5 * moss, forestGrain(in.forestWorld.xz * 1.7 + 9.0) * 0.6 + forestGrain(in.forestWorld.xz * 6.0) * 0.4 + 0.12);
    float3 fuzz = forestTones.sample(forestTiled, in.forestWorld.xz * 0.7, 3).rgb * float3(0.60, 0.68, 0.36);
    color = mix(t, fuzz, bed * 0.9) * mix(1.0, 0.60, wet);
    float l = dot(t, float3(0.33));
    n = normalize(n + float3(dfdx(l), 0.0, dfdy(l)) * 0.0 + flat * 0.4);
    gloss = 0.35 * wet * (1.0 - bed);
    color = mix(color, float3(0.02), smoothstep(0.1, 0.6, burnt) * 0.9);
}
float lie = saturate(max(n.y, in.forestFacing.y) * 1.2 - 0.25) * smoothstep(0.25, 0.8, shade);
float cap = smoothstep(0.62, 0.42, forestGrain(in.forestWorld.xz * 3.1 + in.forestWorld.y) / max(0.01, snow * 1.9 * lie)) * step(0.03, snow) * (1.0 - smoothstep(0.02, 0.2, burnt));
color = mix(color, float3(0.62, 0.66, 0.71), cap * 0.9);
gloss = mix(gloss, 0.12, cap);
thin *= 1.0 - 0.6 * cap;
float3 toward = normalize(eye - in.forestWorld);
float3 sky = forestSkyLight(n, forestRed, forestGreen, forestBlue);
float rim = 0.02 + 0.55 * pow(1.0 - saturate(dot(n, toward)), 5.0);
float3 mirror = forestSkyLight(reflect(-toward, n), forestRed, forestGreen, forestBlue);
_surface.diffuse = float4(color * (0.30 + 0.70 * shade), 1.0);
_surface.normal = normalize((scn_frame.viewTransform * float4(n, 0.0)).xyz);
_surface.ambient = float4(0.0);
_surface.emission = float4(color * sky * shade * shade * (1.0 + thin * 0.3) + mirror * rim * gloss * shade + float3(1.0, 0.24, 0.045) * glow * 1.6, 1.0);
_surface.specular = float4(float3(gloss * shade), 1.0);
_surface.shininess = thin;
""",
"nearVeil": """
#pragma arguments
texture2d<float> leafAlbedo;
\(forestNear)
#pragma declaration
constexpr sampler forestLeafy(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(2));
\(forestShade)
#pragma body
float2 screen = in.fragmentPosition.xy;
if (forestDrop(in.forestB.x, screen)) discard_fragment();
float2 uv = in.forestUV;
float skin = round(in.forestA.w);
if (skin < 0.5) {
    float span = distance(in.forestWorld, scn_frame.inverseViewTransform[3].xyz), sick = in.forestB.y, burnt = in.forestB.z;
    if (span < 1.0 && forestDither(screen) > (span - 0.45) * 1.8) discard_fragment();
    float4 t = leafAlbedo.sample(forestLeafy, uv, bias(-0.3));
    float cover = t.a * (1.0 + max(0.0, leafAlbedo.calculate_unclamped_lod(forestLeafy, uv)) * 0.22);
    float edge = saturate((cover - 0.42) / max(fwidth(cover), 0.02) + 0.5);
    float lost = max(smoothstep(0.35, 0.95, burnt), smoothstep(0.5, 1.0, sick) * 0.6);
    if (lost > 0.0 && forestGrain(uv * 190.0) < lost) discard_fragment();
    if (edge < 0.2 + 0.6 * forestDither(screen + 11.0)) discard_fragment();
} else if (skin > 3.5) {
    float2 c = uv * 2.0 - 1.0;
    float ragged = length(c) + (forestGrain(in.forestWorld.xz * 1.6) - 0.5) * 0.55 + (forestGrain(in.forestWorld.xz * 9.0) - 0.5) * 0.35 + (forestGrain(in.forestWorld.xz * 47.0) - 0.5) * 0.25;
    if (smoothstep(0.86, 0.30, ragged) < 0.04 + 0.92 * forestDither(screen + 5.0)) discard_fragment();
}
""",
"push": """
_geometry.position.xyz += normalize(_geometry.position.xyz - scn_frame.inverseViewTransform[3].xyz) * 0.012;
""",
"shadeGeometry": """
#pragma arguments
texture2d<float> forestRecords;
texture2d<float> forestList;
texture2d<float> forestSizes;
float4 forestAir;
float4 forestDrift;
#pragma varyings
float4 forestSeat;
float4 forestRest;
#pragma declaration
\(Air.metal)
\(forestCommon)
#pragma body
uint slot = uint(round(_geometry.position.y * 65535.0)), corner = uint(round(_geometry.position.x * 65535.0));
float4 entry = forestPick(forestList, slot, 256);
ForestRecord r = forestRecord(forestRecords, uint(entry.x));
float3 light = normalize(scn_frame.inverseViewTransform[2].xyz);
if (r.size <= 0.0 || scn_frame.projectionTransform[3][3] < 0.5) {
    _geometry.position = float4(NAN);
} else {
    float2 bulk = forestSizes.read(uint2(uint(entry.z), 0)).xy;
    float3 grow = r.size * float3(1.0, r.tall, 1.0);
    float3 toward = normalize(forestSpin(forestTilt(light, -r.lean), -r.turn));
    float way = round(atan2(toward.x, toward.z) / 0.7853982);
    way = way < 0.0 ? way + 8.0 : way;
    float row = clamp(round(asin(clamp(toward.y, 0.0, 1.0)) / 0.407), 0.0, 3.0), rise = row * 0.407;
    float a = way * 0.7853982;
    float3 t = float3(sin(a) * cos(rise), sin(rise), cos(a) * cos(rise)), right = float3(cos(a), 0.0, -sin(a)), up = cross(t, right);
    float2 half_ = float2(bulk.x, bulk.y * 0.5 * cos(rise) + bulk.x * sin(rise));
    float2 c = float2(corner == 1 || corner == 2 ? 1.0 : -1.0, corner >= 2 ? 1.0 : -1.0);
    float3 spot = float3(0.0, bulk.y * 0.5, 0.0) - t * bulk.x * 0.35 + right * c.x * half_.x + up * c.y * half_.y;
    float2 bend = forestBend(forestAir, forestDrift.xy, r.place, bulk.y * r.size, r.phase, 1.0);
    float3 q = forestTilt(forestSpin(spot * grow, r.turn), r.lean);
    q.xz += bend * pow(saturate(spot.y / bulk.y), 1.7);
    out.forestSeat = float4(c.x * 0.5 + 0.5, 0.5 - c.y * 0.5, way, row);
    out.forestRest = float4(entry.z, r.char_, 0.0, 0.0);
    _geometry.position = float4(r.place + q, 1.0);
}
""",
"shadeSurface": """
#pragma arguments
texture2d<float> farAlbedo;
#pragma varyings
float4 forestSeat;
float4 forestRest;
#pragma declaration
constexpr sampler forestSoft(filter::linear, mip_filter::linear, address::clamp_to_edge);
\(forestFarcommon)
#pragma body
float cover = farAlbedo.sample(forestSoft, forestSheet(in.forestSeat.xy, in.forestSeat.z, in.forestSeat.w, in.forestRest.x), level(1.0)).a;
if (cover < 0.4) discard_fragment();
""",
"sky": """
#include <metal_stdlib>
using namespace metal;
kernel void forestSky(texturecube<float> sky [[texture(0)]], device float4 *out [[buffer(0)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear);
    float3 flat = 0.0, x = 0.0, y = 0.0, z = 0.0;
    const int n = 1024;
    for (int i = 0; i < n; ++i) {
        float h = 1.0 - (2.0 * float(i) + 1.0) / float(n), a = float(i) * 2.399963, r = sqrt(1.0 - h * h);
        float3 d = float3(cos(a) * r, h, sin(a) * r);
        float3 c = min(sky.sample(s, d, level(2.0)).rgb, 8.0);
        flat += c; x += c * d.x; y += c * d.y; z += c * d.z;
    }
    flat /= float(n); x *= 2.0 / float(n); y *= 2.0 / float(n); z *= 2.0 / float(n);
    for (int k = 0; k < 3; ++k) out[k] = float4(x[k], y[k], z[k], flat[k]);
}
"""
]

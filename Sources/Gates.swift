import Metal
import SceneKit
import simd

private typealias V3 = SIMD3<Float>
private let gravity: Float = 9.81
private let clearHalfWidth: Float = 2.0

private struct GateRandom {
    var state: UInt64
    mutating func unit() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float((state >> 40) & 0xffffff) / 16777216
    }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
}

private struct GateVertex {
    var point: V3
    var normal: V3
    var tint: SIMD4<Float>
    var uv: SIMD2<Float>
}

private struct GateSource {
    var point: V3
    var retreat: Float
    var normal: V3
    var edge: Float
    var uv: SIMD2<Float>
}

private struct GatePose {
    var point: V3
    var turn: simd_quatf
}

private struct GateLaunch {
    var time: Double
    var from: GatePose
    var velocity: V3
    var flight: Float
    var landing: V3
    var axis: V3
    var angle: Float
    var open: Float
}

private struct GatePiece {
    var sources: [GateSource] = []
    var iron = false
    var pose: GatePose
    var tint = V3(repeating: 1)
    var push = V3()
    var twist = V3()
    var onset: Float = 0
    var threshold: Float = 1
    var delay: Double = 0
    var lift: Float = 1
    var spin: Float = 0
    var fixed = false
    var rest = GatePose(point: V3(), turn: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
    var corners: [V3] = []

    func strain(_ damage: Float) -> Float {
        let t = min(1, max(0, (damage - onset) / max(0.05, 1 - onset)))
        return t * (0.4 + 0.6 * t)
    }

    func damaged(_ damage: Float) -> GatePose {
        let s = strain(damage)
        let bend = twist * s
        let length = simd_length(bend)
        let turn = length > 0.00001 ? simd_quatf(angle: length, axis: bend / length) : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        return GatePose(point: pose.point + push * s, turn: turn * pose.turn)
    }

    mutating func quad(_ p: [V3], _ facing: V3, _ uv: [SIMD2<Float>], _ retreat: [Float] = [0,0,0,0], _ edge: [Float] = [0,0,0,0]) {
        var normal = simd_cross(p[1] - p[0], p[2] - p[0]) + simd_cross(p[2] - p[0], p[3] - p[0])
        normal = simd_length(normal) > 0.0000001 ? simd_normalize(normal) : facing
        let flip = simd_dot(normal, facing) < 0
        if flip { normal = -normal }
        for i in flip ? [3,2,1,0] : [0,1,2,3] {
            sources.append(GateSource(point: p[i], retreat: retreat[i], normal: normal, edge: edge[i], uv: uv[i]))
        }
    }

    mutating func slab(_ xs: [Float], _ low: [Float], _ high: [Float], _ depth: Float, _ bevel: Float,
                       _ openLow: [Float], _ openHigh: [Float], _ offset: SIMD2<Float>, _ scale: SIMD2<Float>, _ fresh: Bool) {
        let half = depth / 2
        let last = xs.count - 1
        func z(_ i: Int) -> Float { i == 0 || i == last ? half - bevel : half }
        func uv(_ x: Float, _ y: Float) -> SIMD2<Float> { offset + SIMD2(x, y) * scale }
        for i in 0..<last {
            let columns = [i, i + 1]
            func rows(_ c: Int) -> [(Float, Float, Float)] {
                let band = min(0.26, (high[c] - low[c]) * 0.3)
                let f: Float = fresh ? 0.75 : 0
                return [(low[c], openLow[c], f), (low[c] + band, openLow[c] * 0.45, 0), (high[c] - band, -openHigh[c] * 0.45, 0), (high[c], -openHigh[c], f)]
            }
            let a = rows(columns[0]), b = rows(columns[1])
            for side: Float in [1, -1] {
                for r in 0..<3 {
                    let p = [V3(xs[i], a[r].0, z(i) * side), V3(xs[i+1], b[r].0, z(i+1) * side),
                             V3(xs[i+1], b[r+1].0, z(i+1) * side), V3(xs[i], a[r+1].0, z(i) * side)]
                    quad(p, V3(0, 0, side), p.map { uv($0.x, $0.y) }, [a[r].1, b[r].1, b[r+1].1, a[r+1].1], [a[r].2, b[r].2, b[r+1].2, a[r+1].2])
                }
            }
            for (row, sign) in [(0, Float(-1)), (3, Float(1))] {
                let p = [V3(xs[i], a[row].0, z(i)), V3(xs[i+1], b[row].0, z(i+1)), V3(xs[i+1], b[row].0, -z(i+1)), V3(xs[i], a[row].0, -z(i))]
                let e: Float = fresh ? 1 : 0
                quad(p, V3(0, sign, 0), p.map { uv($0.x, $0.y + $0.z) }, [a[row].1, b[row].1, b[row].1, a[row].1], [e, e, e, e])
            }
        }
        for (i, sign) in [(0, Float(-1)), (last, Float(1))] {
            let p = [V3(xs[i], low[i], z(i)), V3(xs[i], low[i], -z(i)), V3(xs[i], high[i], -z(i)), V3(xs[i], high[i], z(i))]
            quad(p, V3(sign, 0, 0), p.map { uv($0.z, $0.y) }, [openLow[i], openLow[i], -openHigh[i], -openHigh[i]])
        }
    }

    mutating func bar(_ width: Float, _ length: Float, _ depth: Float, _ bevel: Float, _ offset: SIMD2<Float>) {
        let w = width / 2, l = length / 2
        slab([-w, -w + bevel, w - bevel, w], Array(repeating: -l, count: 4), Array(repeating: l, count: 4), depth, bevel,
             [0,0,0,0], [0,0,0,0], offset, SIMD2(1, 1), false)
    }

    mutating func dome(_ center: V3, _ radius: Float) {
        let n = 6
        for i in 0..<n {
            let a = Float(i) * 2 * .pi / Float(n), b = Float(i + 1) * 2 * .pi / Float(n)
            let u = V3(cos(a), sin(a), 0), v = V3(cos(b), sin(b), 0)
            let mid = simd_normalize(u + v)
            let ridge = V3(0, 0, radius * 0.48), crown = V3(0, 0, radius * 0.72)
            let base = [center + u * radius, center + v * radius, center + v * radius * 0.62 + ridge, center + u * radius * 0.62 + ridge]
            quad(base, mid + V3(0, 0, 0.7), base.map { SIMD2($0.x, $0.y) * 1.7 })
            let top = [base[3], base[2], center + crown, center + crown]
            quad(top, V3(0, 0, 1), top.map { SIMD2($0.x, $0.y) * 1.7 })
        }
    }

    mutating func ring(_ radius: Float, _ pipe: Float) {
        func point(_ i: Int, _ j: Int) -> (V3, V3) {
            let a = Float(i) * 2 * .pi / 18, b = Float(j) * 2 * .pi / 6
            let out = V3(sin(a), cos(a), 0)
            let normal = out * cos(b) + V3(0, 0, sin(b))
            return (out * radius + normal * pipe, normal)
        }
        for i in 0..<18 {
            for j in 0..<6 {
                let p = [point(i, j), point(i + 1, j), point(i + 1, j + 1), point(i, j + 1)]
                quad(p.map { $0.0 }, p[0].1 + p[2].1, p.map { SIMD2($0.0.x, $0.0.y + $0.0.z) * 2 })
            }
        }
    }

    mutating func shard(_ length: Float, _ width: Float, _ offset: SIMD2<Float>) {
        let tips = [V3(0, -length * 0.5, 0), V3(0, length * 0.5, 0)]
        let belt = [V3(-width, -length * 0.2, 0), V3(0, -length * 0.25, width * 0.55), V3(width, -length * 0.1, 0), V3(0, -length * 0.2, -width * 0.55)]
        for tip in tips {
            for i in 0..<4 {
                let p = [belt[i], belt[(i + 1) % 4], tip, tip]
                quad(p, belt[i] + belt[(i + 1) % 4], p.map { offset + SIMD2($0.x + $0.z, $0.y * 0.3) }, [0,0,0,0], [0.8,0.8,1,1])
            }
        }
    }

    mutating func finish() {
        var low = V3(repeating: .infinity), high = V3(repeating: -.infinity)
        for s in sources { low = simd_min(low, s.point); high = simd_max(high, s.point) }
        corners = (0..<8).map { V3($0 & 1 == 0 ? low.x : high.x, $0 & 2 == 0 ? low.y : high.y, $0 & 4 == 0 ? low.z : high.z) }
    }
}

private enum GateSurface {
    static func hash(_ x: Int, _ y: Int, _ seed: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ seed &* 982451653)
        h = (h ^ (h >> 13)) &* 1274126177
        return Float((h ^ (h >> 16)) & 0xffff) / 65535
    }

    static func noise(_ u: Float, _ v: Float, _ nx: Int, _ ny: Int, _ seed: Int) -> Float {
        let x = (u - floor(u)) * Float(nx), y = (v - floor(v)) * Float(ny)
        let ix = Int(x), iy = Int(y)
        var fx = x - Float(ix), fy = y - Float(iy)
        fx = fx * fx * (3 - 2 * fx)
        fy = fy * fy * (3 - 2 * fy)
        let a = hash(ix % nx, iy % ny, seed), b = hash((ix + 1) % nx, iy % ny, seed)
        let c = hash(ix % nx, (iy + 1) % ny, seed), d = hash((ix + 1) % nx, (iy + 1) % ny, seed)
        return a + (b - a) * fx + (c + (d - c) * fx - a - (b - a) * fx) * fy
    }

    static func image(_ pixels: [UInt8], _ size: Int, _ linear: Bool) -> CGImage {
        let space = CGColorSpace(name: linear ? CGColorSpace.linearSRGB : CGColorSpace.sRGB)!
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }

    static func byte(_ x: Float) -> UInt8 { UInt8(max(0, min(255, x * 255))) }

    static func material(iron: Bool) -> SCNMaterial {
        let size = 512
        var height = [Float](repeating: 0, count: size * size)
        var color = [UInt8](repeating: 255, count: size * size * 4)
        var rough = color, normal = color
        for y in 0..<size {
            for x in 0..<size {
                let u = Float(x) / Float(size), v = Float(y) / Float(size)
                let at = y * size + x
                var tone: V3
                var gloss: Float
                if iron {
                    let dents = noise(u, v, 22, 22, 3) * 0.65 + noise(u, v, 47, 47, 5) * 0.35
                    let pits = noise(u, v, 128, 128, 8)
                    let rust = max(0, min(1, (noise(u, v, 7, 7, 11) * 0.55 + noise(u, v, 31, 31, 12) * 0.45 - 0.5) * 5))
                    height[at] = dents * 1.6 - (pits > 0.78 ? (pits - 0.78) * 2.2 : 0) + rust * pits * 0.3
                    tone = V3(0.4, 0.405, 0.42) * (0.72 + dents * 0.5)
                    tone += (V3(0.37, 0.2, 0.12) * (0.7 + pits * 0.5) - tone) * rust * 0.65
                    gloss = 0.4 + rust * 0.4 + pits * 0.12
                } else {
                    var flow = u + (noise(u, v, 4, 5, 21) - 0.5) * 0.055
                    var knot: Float = 0
                    for k in 0..<4 {
                        var dx = u - hash(k, 1, 71), dy = v - hash(k, 2, 71)
                        dx -= dx.rounded()
                        dy -= dy.rounded()
                        let r = sqrt(dx * dx * 1500 + dy * dy * 420)
                        flow += dx * exp(-r * r * 0.22) * 1.1
                        knot = max(knot, exp(-r * r * 1.4))
                    }
                    let broad = noise(flow, v, 14, 2, 22)
                    let grain = noise(flow, v, 74, 4, 23)
                    let fiber = noise(flow, v, 230, 14, 24)
                    let weather = noise(u, v, 5, 6, 25) * 0.6 + noise(u, v, 19, 23, 26) * 0.4
                    let line = abs(noise(flow, v, 26, 3, 27) - 0.5)
                    let crack = max(0, 1 - line / 0.035) * max(0, min(1, (noise(u, v, 9, 7, 28) - 0.48) * 5))
                    height[at] = grain * 1.1 + fiber * 0.55 + broad * 0.6 - crack * 2.6 - knot * 0.7
                    tone = V3(0.56, 0.39, 0.25) * (0.58 + broad * 0.3 + grain * 0.36 + fiber * 0.16)
                    let silver = V3(0.55, 0.51, 0.45) * (0.62 + grain * 0.4 + fiber * 0.18)
                    tone += (silver - tone) * max(0, min(0.72, (weather - 0.34) * 1.9))
                    tone *= (1 - crack * 0.78) * (1 - knot * 0.6)
                    gloss = 0.76 + grain * 0.16 + crack * 0.08
                }
                for c in 0..<3 {
                    color[at * 4 + c] = byte(tone[c])
                    rough[at * 4 + c] = byte(gloss)
                }
            }
        }
        for y in 0..<size {
            for x in 0..<size {
                let at = y * size + x
                let dx = height[y * size + (x + 1) % size] - height[y * size + (x + size - 1) % size]
                let dy = height[((y + 1) % size) * size + x] - height[((y + size - 1) % size) * size + x]
                let n = simd_normalize(V3(-dx, dy, 1.1))
                for c in 0..<3 { normal[at * 4 + c] = byte(n[c] * 0.5 + 0.5) }
            }
        }
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = image(color, size, false)
        material.normal.contents = image(normal, size, true)
        material.roughness.contents = image(rough, size, true)
        material.metalness.contents = iron ? 0.42 : 0.0
        for property in [material.diffuse, material.normal, material.roughness] {
            property.wrapS = .repeat
            property.wrapT = .repeat
            property.mipFilter = .linear
            property.maxAnisotropy = 4
        }
        return material
    }
}

private final class Gate {
    let node = SCNNode()
    let materials: [SCNMaterial]
    var pieces: [GatePiece] = []
    var launches: [GateLaunch?] = []
    var frames: [(MTLBuffer, SCNGeometry)] = []
    var frame = 0
    var vertexCount = 0
    var drawn: Float = -1
    var damage: Float = 0
    var breach: Double?
    var moving = false
    var random: GateRandom

    init(_ x: Float, _ seed: UInt64, _ materials: [SCNMaterial]) {
        self.materials = materials
        random = GateRandom(state: seed)
        node.simdPosition = V3(x, 0, 0)
        node.castsShadow = true
        assemble()
        settle()
        index()
        reset()
    }

    func add(_ value: GatePiece, host: Int? = nil) {
        var piece = value
        piece.finish()
        if let host {
            let base = pieces[host]
            piece.onset = base.onset
            piece.push = base.push
            piece.twist = base.twist
            piece.threshold = base.threshold
            piece.delay = base.delay
            piece.lift = random.range(1, 3.5)
            piece.spin = 2 * .pi
            pieces.append(piece)
            return
        }
        let p = piece.pose.point
        let dx = p.x, dy = p.y - 1.8
        let near = exp(-(dx * dx * 0.22 + dy * dy * 0.2))
        if !piece.fixed {
            piece.onset = 0.03 + (1 - near) * 0.55
            piece.push.z -= (piece.iron ? 0.32 : 0.42) * near
            let sway: Float = piece.iron ? 0.09 : 0.14
            piece.twist += V3(random.range(-sway, sway), random.range(-sway, sway), random.range(-sway, sway) * 0.55) * (0.3 + near)
            piece.delay = Double(0.24 * (1 - near) + random.range(0, 0.09))
            piece.lift = random.range(0.4, 2.7) + near * 1.1
            piece.spin = random.unit() < 0.4 ? (random.unit() < 0.5 ? -2 * .pi : 2 * .pi) : 0
        }
        pieces.append(piece)
    }

    func assemble() {
        let upright = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        let across = simd_quatf(angle: -.pi / 2, axis: V3(0, 0, 1))
        let width: Float = 0.702
        for side: Float in [-1, 1] {
            let first = pieces.count
            for j in 0..<5 {
                let x = side * (0.02 + (Float(j) + 0.5) * width)
                let offset = SIMD2(random.unit(), random.unit())
                let w = width / 2 - 0.006
                let xs: [Float] = [-w, -w + 0.035, -w * 0.58, -w * 0.25, w * 0.08, w * 0.38, w * 0.66, w - 0.035, w]
                let shade = random.range(0.66, 0.92)
                let warm = random.range(-0.035, 0.035)
                var cuts = [[Float]](), opening = [[Float]]()
                let top = 5.95 - random.range(0, 0.025)
                for k in 0...5 {
                    let base = [Float(0.04), 1.13, 2.25, 3.43, 4.65, top][k] + (k == 0 || k == 5 ? 0 : random.range(-0.24, 0.24))
                    let near = exp(-(x * x * 0.18 + (base - 1.8) * (base - 1.8) * 0.2))
                    cuts.append(xs.indices.map { _ in base + (k == 0 || k == 5 ? 0 : random.range(-0.17, 0.17)) })
                    opening.append(xs.indices.map { i in k == 0 || k == 5 ? 0 : (i % 2 == 0 ? random.range(0.02, 0.09) : random.range(0.12, 0.34)) * (0.3 + near) })
                }
                for k in 0..<5 {
                    let y = (cuts[k][4] + cuts[k+1][4]) / 2
                    var piece = GatePiece(pose: GatePose(point: V3(x, y, 0), turn: upright))
                    piece.tint = V3(1 + warm, 1, 1 - warm) * shade
                    let grime = SIMD2(offset.x, offset.y + y * 0.31)
                    piece.slab(xs, cuts[k].map { $0 - y }, cuts[k+1].map { $0 - y }, 0.3, 0.028, opening[k], opening[k+1].reversed(), grime, SIMD2(0.62, 0.31), true)
                    if (j == 0 && (k == 1 || k == 2)) || (j == 1 && k == 1) || (j == 2 && k == 1 && random.unit() < 0.6) {
                        piece.threshold = (j == 0 ? 0.5 : 0.68) + random.range(0, 0.22)
                    }
                    add(piece)
                }
            }
            for y: Float in [0.8, 3.02, 5.22] {
                for part in 0..<2 {
                    let length: Float = 1.72
                    let x = side * (0.05 + length * (Float(part) + 0.5))
                    var strap = GatePiece(iron: true, pose: GatePose(point: V3(x, y, 0.182), turn: across))
                    strap.tint = V3(repeating: random.range(0.8, 1))
                    strap.bar(0.27, length, 0.066, 0.016, SIMD2(random.unit(), random.unit()))
                    for r in -2...2 { strap.dome(V3(r % 2 == 0 ? 0.055 : -0.055, Float(r) * 0.355, 0.032), 0.062) }
                    add(strap)
                    var ledger = GatePiece(pose: GatePose(point: V3(x, y, -0.245), turn: across))
                    ledger.tint = V3(repeating: random.range(0.55, 0.75))
                    let xs: [Float] = [-0.2, -0.17, -0.06, 0.05, 0.17, 0.2]
                    let low = xs.map { _ in -length / 2 }, high = xs.map { _ in length / 2 }
                    let jag = xs.indices.map { $0 % 2 == 0 ? Float(0.03) : random.range(0.12, 0.3) }
                    let none = xs.map { _ in Float(0) }
                    let inner = (part == 0) == (side > 0)
                    ledger.slab(xs, low, high, 0.19, 0.025, inner ? none : jag, inner ? jag : none, SIMD2(random.unit(), random.unit()), SIMD2(0.62, 0.31), true)
                    add(ledger)
                }
                var hinge = GatePiece(iron: true, pose: GatePose(point: V3(side * 3.49, y, 0.16), turn: upright))
                hinge.fixed = true
                hinge.bar(0.12, 0.5, 0.2, 0.035, SIMD2(random.unit(), 0))
                add(hinge)
            }
            for k in 0..<4 {
                var edge = GatePiece(iron: true, pose: GatePose(point: V3(side * 0.13, 0.76 + Float(k) * 1.48, 0.17), turn: upright))
                edge.tint = V3(repeating: random.range(0.75, 0.95))
                edge.bar(0.19, 1.45, 0.05, 0.012, SIMD2(random.unit(), random.unit()))
                for r in -1...1 { edge.dome(V3(0, Float(r) * 0.48, 0.024), 0.045) }
                add(edge)
            }
            for j in 1..<5 {
                for (y, k) in [(Float(1.7), 1), (2.68, 2), (3.92, 3), (4.96, 4)] {
                    var stud = GatePiece(iron: true, pose: GatePose(point: V3(side * (0.02 + (Float(j) + 0.5) * width), y, 0.148), turn: upright))
                    stud.tint = V3(repeating: 0.85)
                    stud.dome(V3(), 0.085)
                    add(stud, host: first + j * 5 + k)
                }
            }
            var plate = GatePiece(iron: true, pose: GatePose(point: V3(side * 0.45, 1.8, 0.165), turn: upright))
            plate.bar(0.32, 0.42, 0.04, 0.014, SIMD2(0.3, 0.7))
            plate.dome(V3(0, 0.1, 0.018), 0.085)
            add(plate, host: first + 1)
            var pull = GatePiece(iron: true, pose: GatePose(point: V3(side * 0.45, 1.72, 0.235), turn: simd_quatf(angle: -0.1, axis: V3(1, 0, 0))))
            pull.ring(0.185, 0.028)
            add(pull, host: first + 1)
        }
        for i in 0..<54 {
            let x = max(-3.3, min(3.3, (random.unit() + random.unit() + random.unit() - 1.5) * 3.1))
            let y = random.range(0.6, i % 3 == 0 ? 5.2 : 3.6)
            let turn = simd_quatf(angle: random.range(-0.18, 0.18), axis: V3(0, 0, 1))
            var splinter = GatePiece(pose: GatePose(point: V3(x, y, 0.03), turn: turn))
            splinter.tint = V3(repeating: random.range(0.8, 1.05))
            splinter.shard(random.range(0.35, 0.95), random.range(0.025, 0.06), SIMD2(random.unit(), random.unit()))
            splinter.push = V3(0, random.range(-0.05, 0.05), random.range(0.35, 0.62))
            splinter.twist = V3(random.range(-0.95, 0.95), random.range(-0.3, 0.3), random.range(-0.7, 0.7))
            if i % 5 == 0 { splinter.threshold = random.range(0.3, 0.9) }
            add(splinter)
        }
    }

    func settle() {
        var occupied: [(V3, V3)] = []
        let order = pieces.indices.filter { !pieces[$0].fixed }.sorted {
            let a = pieces[$0], b = pieces[$1]
            return a.threshold == b.threshold ? a.pose.point.y < b.pose.point.y : a.threshold < b.threshold
        }
        for i in order {
            let start = pieces[i].pose.point
            let sign: Float = abs(start.x) < 0.05 ? (random.unit() < 0.5 ? -1 : 1) : (start.x < 0 ? -1 : 1)
            var best: (Float, GatePose, V3, V3)?
            var valid = 0
            for _ in 0..<600 where valid < 14 {
                let direction: Float = random.unit() < 0.68 ? -1 : 1
                let z = direction * random.range(0.9, 6.8)
                let x = sign * random.range(clearHalfWidth, 4.9)
                let yaw = simd_quatf(angle: random.range(-0.55, 0.55), axis: V3(0, 1, 0))
                let lay = simd_quatf(angle: (random.unit() < 0.5 ? -1 : 1) * (.pi / 2 + random.range(-0.13, 0.13)), axis: V3(1, 0, 0))
                let roll = simd_quatf(angle: random.range(-0.16, 0.16), axis: V3(0, 1, 0))
                let turn = yaw * lay * roll
                var low = V3(repeating: .infinity), high = V3(repeating: -.infinity)
                var clear = true
                for corner in pieces[i].corners {
                    let p = turn.act(corner) + V3(x, 0, z)
                    low = simd_min(low, p)
                    high = simd_max(high, p)
                    let ax = p.x * sign
                    if ax < clearHalfWidth || (abs(p.z) < 2.15 && ax > 3.42) || simd_length(SIMD2(ax - 6.65, p.z)) < 2.75 { clear = false }
                }
                if low.z < 2.15 && high.z > -2.15 && max(abs(low.x), abs(high.x)) > 3.42 { clear = false }
                for s in 1...8 where clear {
                    let p = start + (V3(x, 0, z) - start) * Float(s) / 8
                    if (abs(p.z) < 2 && abs(p.x) > max(3.3, abs(start.x))) || simd_length(SIMD2(abs(p.x) - 6.65, p.z)) < 2.6 { clear = false }
                }
                guard clear else { continue }
                valid += 1
                var floor: Float = 0
                for (a, b) in occupied where a.x < high.x && b.x > low.x && a.z < high.z && b.z > low.z {
                    floor = max(floor, a.y + (b.y - a.y) * 0.72)
                }
                if best == nil || floor < best!.0 {
                    let y = floor - low.y
                    best = (floor, GatePose(point: V3(x, y, z), turn: turn), V3(low.x, floor, low.z), V3(high.x, high.y + y, high.z))
                }
            }
            if let best {
                pieces[i].rest = best.1
                if best.3.y - best.2.y > 0.12 { occupied.append((best.2, best.3)) }
            } else {
                pieces[i].rest = GatePose(point: V3(sign * 2.8, 0.2, -3), turn: simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)))
            }
        }
    }

    func index() {
        var lists: [[UInt32]] = [[], []]
        var start: UInt32 = 0
        for piece in pieces {
            for q in 0..<piece.sources.count / 4 {
                let a = start + UInt32(q * 4)
                lists[piece.iron ? 1 : 0] += [a, a + 1, a + 2, a, a + 2, a + 3]
            }
            start += UInt32(piece.sources.count)
        }
        vertexCount = Int(start)
        let elements = lists.map { SCNGeometryElement(indices: $0, primitiveType: .triangles) }
        let stride = MemoryLayout<GateVertex>.stride
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        for _ in 0..<4 {
            guard let buffer = device.makeBuffer(length: vertexCount * stride, options: .storageModeShared) else { continue }
            func source(_ semantic: SCNGeometrySource.Semantic, _ offset: Int, _ format: MTLVertexFormat) -> SCNGeometrySource {
                SCNGeometrySource(buffer: buffer, vertexFormat: format, semantic: semantic, vertexCount: vertexCount, dataOffset: offset, dataStride: stride)
            }
            let geometry = SCNGeometry(sources: [source(.vertex, 0, .float3), source(.normal, 16, .float3), source(.color, 32, .float4), source(.texcoord, 48, .float2)], elements: elements)
            geometry.materials = materials
            geometry.boundingBox = (SCNVector3(-7, -0.1, -9), SCNVector3(7, 9, 9))
            frames.append((buffer, geometry))
        }
    }

    func reset() {
        launches = Array(repeating: nil, count: pieces.count)
        damage = 0
        breach = nil
        moving = false
        draw(0)
    }

    func launch(_ i: Int, _ time: Double, _ amount: Float) {
        let piece = pieces[i]
        let from = piece.damaged(amount)
        let travel = piece.rest.point - from.point
        let landing = piece.rest.point - V3(travel.x, 0, travel.z) * 0.14
        let drop = max(0, from.point.y - landing.y)
        let lift = max(piece.lift, from.point.y < landing.y ? sqrt(2 * gravity * (landing.y - from.point.y)) + 0.5 : 0)
        let rise = lift * lift - 2 * gravity * (from.point.y < landing.y ? landing.y - from.point.y : -drop)
        let flight = max(0.3, (lift + sqrt(max(0, rise))) / gravity)
        var velocity = (landing - from.point) / flight
        velocity.y += gravity * flight * 0.5
        var delta = piece.rest.turn * from.turn.inverse
        if delta.real < 0 { delta = simd_quatf(vector: -delta.vector) }
        let axis = simd_length(delta.imag) > 0.0001 ? simd_normalize(delta.imag) : V3(1, 0, 0)
        let angle = 2 * acos(min(1, delta.real)) + piece.spin
        launches[i] = GateLaunch(time: time, from: from, velocity: velocity, flight: flight, landing: landing, axis: axis, angle: angle, open: piece.strain(amount))
    }

    func flying(_ i: Int, _ launch: GateLaunch, _ time: Double) -> (GatePose, Bool) {
        let piece = pieces[i]
        let t = Float(max(0, time - launch.time))
        let bounce: Float = 0.34, settle: Float = 0.17
        if t >= launch.flight + bounce + settle { return (piece.rest, false) }
        var point: V3
        var turn: Float
        if t < launch.flight {
            point = launch.from.point + launch.velocity * t
            point.y -= gravity * t * t * 0.5
            turn = 0.86 * t / launch.flight
        } else {
            let hop = t - launch.flight
            let first = hop < bounce
            let s = first ? hop / bounce : (hop - bounce) / settle
            let duration = first ? bounce : settle
            let f = first ? s * 0.75 : 0.75 + s * 0.25
            point = launch.landing + (piece.rest.point - launch.landing) * f
            point.y += gravity * duration * duration * 0.5 * s * (1 - s)
            turn = 0.86 + 0.14 * f
        }
        let rotation = simd_quatf(angle: launch.angle * turn, axis: launch.axis) * launch.from.turn
        var lowest: Float = 0
        for corner in piece.corners { lowest = min(lowest, point.y + rotation.act(corner).y) }
        point.y -= lowest
        return (GatePose(point: point, turn: rotation), true)
    }

    func update(_ health: Double, _ time: Double) {
        let next = Float(max(0, min(1, 1 - health)))
        if next < 0.0005 && (damage > 0.0005 || breach != nil) { reset() }
        damage = next
        if damage >= 1 && breach == nil { breach = time }
        for i in pieces.indices where launches[i] == nil && !pieces[i].fixed {
            if let breach {
                if time >= breach + pieces[i].delay { launch(i, breach + pieces[i].delay, drawn < 0 ? 1 : drawn) }
                moving = true
            } else if damage >= pieces[i].threshold {
                launch(i, time, damage)
                moving = true
            }
        }
        if moving || (breach == nil && abs(damage - drawn) >= 0.008) { draw(time) }
    }

    func draw(_ time: Double) {
        let amount = breach == nil ? damage : max(drawn, 0)
        var active = false
        guard !frames.isEmpty else { return }
        frame = (frame + 1) % frames.count
        let (buffer, geometry) = frames[frame]
        let out = buffer.contents().bindMemory(to: GateVertex.self, capacity: vertexCount)
        var cursor = 0
        for i in pieces.indices {
            let pose: GatePose
            let open: Float
            if let launch = launches[i] {
                let result = flying(i, launch, time)
                pose = result.0
                open = launch.open
                active = active || result.1
            } else {
                pose = pieces[i].damaged(amount)
                open = pieces[i].strain(amount)
                if breach != nil && !pieces[i].fixed { active = true }
            }
            let turn = simd_float3x3(pose.turn)
            let tint = pieces[i].tint
            let fresh = V3(1.75, 1.35, 0.86)
            let reveal = min(1, open * 3)
            pieces[i].sources.withUnsafeBufferPointer { sources in
                for s in sources {
                    var p = s.point
                    p.y += s.retreat * open
                    let color = tint + (fresh - tint) * (s.edge * reveal)
                    out[cursor] = GateVertex(point: turn * p + pose.point, normal: turn * s.normal, tint: SIMD4(color, 1), uv: s.uv)
                    cursor += 1
                }
            }
        }
        node.geometry = geometry
        drawn = amount
        moving = active
    }
}

final class SiegeGates {
    private let gates: [Gate]

    init(root: SCNNode) {
        let materials = [GateSurface.material(iron: false), GateSurface.material(iron: true)]
        gates = [Float(-30), 0, 30].enumerated().map { Gate($0.element, UInt64($0.offset) &* 7919 &+ 4327, materials) }
        for gate in gates { root.addChildNode(gate.node) }
    }

    func reset() {
        for gate in gates { gate.reset() }
    }

    func update(_ health: [Double], time: Double) {
        for (gate, value) in zip(gates, health) { gate.update(value, time) }
    }
}

import Metal
import SceneKit
import simd

private typealias AlpineVector = SIMD3<Float>

private struct AlpineVertex {
    var position: AlpineVector
    var normal: AlpineVector
    var color: SIMD4<Float>
    var uv: SIMD2<Float>

    init(_ p: AlpineVector, _ n: AlpineVector, _ c: AlpineVector) {
        position = p
        normal = n
        color = SIMD4(c, 1)
        uv = .zero
    }

    init(_ p: AlpineVector, _ n: AlpineVector, _ c: AlpineVector, _ t: SIMD2<Float>) {
        self.init(p, n, c)
        uv = t
    }
}

private struct AlpineMesh {
    var vertices: [AlpineVertex] = []
    var indices: [UInt32] = []

    mutating func quad(_ p: [AlpineVector], _ n: [AlpineVector], _ c: [AlpineVector], _ t: [SIMD2<Float>]) {
        let start = UInt32(vertices.count)
        for i in 0..<4 { vertices.append(AlpineVertex(p[i], n[i], c[i], t[i])) }
        indices += [start, start + 1, start + 2, start, start + 2, start + 3]
    }

    func node(_ label: String, _ material: SCNMaterial, shadows: Bool) -> SCNNode {
        let stride = MemoryLayout<AlpineVertex>.stride
        let data = vertices.withUnsafeBytes { Data($0) }
        func source(_ kind: SCNGeometrySource.Semantic, _ width: Int, _ offset: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: kind, vectorCount: vertices.count, usesFloatComponents: true, componentsPerVector: width, bytesPerComponent: 4, dataOffset: offset, dataStride: stride)
        }
        let sources = [source(.vertex, 3, 0), source(.normal, 3, 16), source(.color, 4, 32), source(.texcoord, 2, 48)]
        let mesh = SCNGeometry(sources: sources, elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        mesh.materials = [material]
        let result = SCNNode(geometry: mesh)
        result.name = label
        result.castsShadow = shadows
        return result
    }
}

private struct AlpineChunks {
    var cells: [SIMD2<Int32>: AlpineMesh] = [:]

    mutating func edit(_ x: Float, _ z: Float, _ body: (inout AlpineMesh) -> Void) {
        body(&cells[SIMD2(Int32(floor(x / 48)), Int32(floor(z / 48))), default: AlpineMesh()])
    }

    func attach(_ root: SCNNode, _ label: String, _ material: SCNMaterial, shadows: Bool) {
        for mesh in cells.values { root.addChildNode(mesh.node(label, material, shadows: shadows)) }
    }
}

private struct AlpineRandom {
    var seed: UInt64 = 4832
    mutating func value() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(seed >> 40) / 16777216
    }
}

private func saturateValley(_ x: Float) -> Float {
    max(0, min(1, x))
}

private func alpineNoise(_ x: Float, _ z: Float) -> Float {
    let i = Int(floor(x))
    let j = Int(floor(z))
    func hash(_ a: Int, _ b: Int) -> Float {
        var v = UInt32(truncatingIfNeeded: a &* 198491317 &+ b &* 6542989)
        v = (v ^ (v >> 16)) &* 0x7feb352d
        v = (v ^ (v >> 15)) &* 0x846ca68b
        return Float((v ^ (v >> 16)) >> 8) / 16777216
    }
    let u = x - Float(i)
    let v = z - Float(j)
    let s = u * u * (3 - 2 * u)
    let t = v * v * (3 - 2 * v)
    let a = hash(i,j) * (1 - s) + hash(i + 1,j) * s
    let b = hash(i,j + 1) * (1 - s) + hash(i + 1,j + 1) * s
    return a + (b - a) * t
}

final class AlpineLand: @unchecked Sendable {
    static let shared = AlpineLand()
    static let wide = 512, tall = 576
    static let origin = SIMD2<Float>(-256, -312)
    let height: [Float]
    let joined: [Float]
    let cliffs: [Float]
    let marks: [SIMD4<Float>]

    private init() {
        let wide = Self.wide, tall = Self.tall, count = wide * tall
        guard let packed = Data(base64Encoded: valleyRecord), let raw = try? (packed as NSData).decompressed(using: .lzma) as Data, raw.count == count * 5 else {
            fatalError("Valley record is damaged")
        }
        let bytes = [UInt8](raw)
        func plane(_ p: Int) -> [Int32] {
            var out = [Int32](repeating: 0, count: count)
            for j in 0..<tall {
                for i in 0..<wide {
                    let k = j * wide + i
                    let a = i > 0 ? out[k - 1] : 0, b = j > 0 ? out[k - wide] : 0, c = i > 0 && j > 0 ? out[k - wide - 1] : 0
                    let d = Int32(bytes[p * count + k]) | (p == 0 ? Int32(bytes[4 * count + k]) << 8 : 0)
                    out[k] = (a + b - c + d) & (p == 0 ? 0xffff : 0xff)
                }
            }
            return out
        }
        let land = plane(0).map { Float($0) / 64 - 40 }
        let wet = plane(1), scree = plane(2), snow = plane(3)
        height = land
        let rock = siteGround ? [BedrockSample?](repeating: nil, count: count) : (0..<count).map { Bedrock.sample(Float($0 % wide) + Self.origin.x, Float($0 / wide) + Self.origin.y) }
        let shape = (0..<count).map { k -> Float in
            let x = Float(k % wide) + Self.origin.x, z = Float(k / wide) + Self.origin.y
            return alpineJoin(alpineOpen(x, z) ? 0 : land[k], rock[k])
        }
        joined = shape
        var far = [Float](repeating: 200, count: count)
        for j in 1..<(tall - 1) {
            for i in 1..<(wide - 1) {
                let k = j * wide + i
                if hypot(shape[k + 1] - shape[k - 1], shape[k + wide] - shape[k - wide]) > 2.4 { far[k] = 0 }
            }
        }
        for j in 1..<(tall - 1) {
            for i in 1..<(wide - 1) {
                let k = j * wide + i
                far[k] = min(far[k], far[k - 1] + 1, far[k - wide] + 1, far[k - wide - 1] + 1.4142, far[k - wide + 1] + 1.4142)
            }
        }
        for j in (1..<(tall - 1)).reversed() {
            for i in (1..<(wide - 1)).reversed() {
                let k = j * wide + i
                far[k] = min(far[k], far[k + 1] + 1, far[k + wide] + 1, far[k + wide + 1] + 1.4142, far[k + wide - 1] + 1.4142)
            }
        }
        cliffs = far
        var sky = [Float](repeating: 1, count: count)
        sky.withUnsafeMutableBufferPointer { buffer in
            let cells = AlpineCells(pointer: buffer.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: tall) { j in
                for i in 0..<wide {
                    let h = shape[j * wide + i]
                    var open: Float = 0
                    for q in 0..<12 {
                        let a = Float(q) * .pi / 6, c = cos(a), s = sin(a)
                        var tallest: Float = 0
                        var r: Float = 1.5
                        while r < 90 {
                            let x = min(wide - 1, max(0, Int(Float(i) + c * r + 0.5))), z = min(tall - 1, max(0, Int(Float(j) + s * r + 0.5)))
                            tallest = max(tallest, (shape[z * wide + x] - h) / r)
                            r *= 1.45
                        }
                        open += 1 / (1 + tallest * tallest)
                    }
                    cells.pointer[j * wide + i] = open / 12
                }
            }
        }
        marks = (0..<count).map { k in
            let own = SIMD4(Float(snow[k]) / 31, Float(scree[k]) / 31, Float(wet[k]) / 31, sky[k])
            guard let s = rock[k] else { return own }
            return own * (1 - s.weight) + SIMD4(own.x * 0.4, s.scree * 0.8, s.drain * 0.7, sky[k]) * s.weight
        }
    }

    func at(_ x: Float, _ z: Float) -> Float {
        let u = min(Float(Self.wide) - 3.001, max(1, x - Self.origin.x)), v = min(Float(Self.tall) - 3.001, max(1, z - Self.origin.y))
        let i = Int(u), j = Int(v), a = u - Float(i), b = v - Float(j)
        func curve(_ t: Float) -> SIMD4<Float> {
            let q = t * t, c = q * t
            return SIMD4(-c + 2 * q - t, 3 * c - 5 * q + 2, -3 * c + 4 * q + t, c - q) * 0.5
        }
        let p = curve(a), q = curve(b)
        return height.withUnsafeBufferPointer { h in
            var total: Float = 0
            for n in 0..<4 {
                let k = (j + n - 1) * Self.wide + i - 1
                total += q[n] * simd_dot(p, SIMD4(h[k], h[k + 1], h[k + 2], h[k + 3]))
            }
            return total
        }
    }

    func mark(_ x: Float, _ z: Float) -> SIMD4<Float> {
        let i = min(Self.wide - 1, max(0, Int(x - Self.origin.x + 0.5))), j = min(Self.tall - 1, max(0, Int(z - Self.origin.y + 0.5)))
        return marks[j * Self.wide + i]
    }

    func maps() -> [String: MTLTexture] {
        let wide = Self.wide, tall = Self.tall
        func byte(_ v: Float) -> UInt8 { UInt8(saturateValley(v) * 255) }
        var form = [SIMD4<UInt8>](repeating: .zero, count: wide * tall)
        for j in 0..<tall {
            for i in 0..<wide {
                let l = max(0, i - 1), r = min(wide - 1, i + 1), t = max(0, j - 1), b = min(tall - 1, j + 1)
                let n = simd_normalize(SIMD3(joined[j * wide + l] - joined[j * wide + r], 2, joined[t * wide + i] - joined[b * wide + i]))
                form[j * wide + i] = SIMD4(byte(n.x * 0.5 + 0.50196), byte(n.z * 0.5 + 0.50196), byte(n.y), byte(siteWear(Float(i) + Self.origin.x, Float(j) + Self.origin.y)))
            }
        }
        return alpineTextures([("landMap", marks.map { SIMD4(byte($0.x), byte($0.y), byte($0.z), byte($0.w)) }), ("formMap", form)], wide, tall)
    }
}

private func alpineTextures(_ list: [(String, [SIMD4<UInt8>])], _ wide: Int, _ tall: Int) -> [String: MTLTexture] {
    guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue()?.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return [:] }
    var maps: [String: MTLTexture] = [:]
    for (name, pixels) in list {
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: wide, height: tall, mipmapped: true)
        plan.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: plan) else { continue }
        pixels.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, wide, tall), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: wide * 4) }
        blit.generateMipmaps(for: texture)
        maps[name] = texture
    }
    blit.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    return maps
}

let siteGround = false
let terrainWater = false

private func alpineOpen(_ x: Float, _ z: Float) -> Bool {
    max(abs(x) - 47, (siteGround ? -1 : -45) - z, z - 76) <= 0
}

private func alpineJoin(_ land: Float, _ rock: BedrockSample?) -> Float {
    guard let rock else { return land }
    return land * (1 - rock.weight) + rock.height * rock.weight
}

func alpineHeight(_ x: Float, _ z: Float) -> Float {
    alpineOpen(x, z) ? 0 : AlpineLand.shared.at(x, z)
}

func alpineGround(_ x: Float, _ z: Float) -> Float {
    if siteGround { return alpineHeight(x, z) }
    let rock = Bedrock.sample(x, z)
    if let rock, rock.weight >= 1 { return rock.height }
    return alpineJoin(alpineHeight(x, z), rock)
}

func alpineCover(_ x: Float, _ z: Float) -> Float { siteGround ? 0 : Bedrock.weight(x, z) }

private let outerBent = Site.walls.contains(where: { $0.ring == .outer && $0.legs.count > 1 })

private func outerFoot(_ x: Float, _ z: Float, _ margin: Double) -> Bool {
    let p = Site.Spot(Double(x), Double(z))
    return Site.walls.contains(where: { $0.ring == .outer && $0.gap(p) < $0.thickness / 2 + margin })
}

func siteBusy(_ x: Float, _ z: Float, margin: Float = 1.5) -> Bool {
    let p = Site.Spot(Double(x), Double(z)), m = Double(margin)
    if Site.inside(p) || Site.walls.contains(where: { $0.gap(p) < $0.thickness / 2 + m }) { return true }
    if Site.buildings.contains(where: { hypot($0.at.x - p.x, $0.at.z - p.z) < hypot($0.width, $0.depth) / 2 + m }) { return true }
    if Site.zones.contains(where: { hypot($0.at.x - p.x, $0.at.z - p.z) < $0.radius * 0.6 }) { return true }
    return Site.paths.contains { Site.distance(p, Site.zones[$0.from].at, Site.zones[$0.to].at) < $0.width / 2 + m }
}

func siteWear(_ x: Float, _ z: Float) -> Float {
    let bent = (alpineNoise(x * 0.11 + 4, z * 0.11) - 0.5) * 5
    let p = Site.Spot(Double(x + bent), Double(z - bent))
    var wear: Float = 0
    for zone in Site.zones where !zone.inside {
        let d = Float(hypot(zone.at.x - p.x, zone.at.z - p.z) / zone.radius)
        wear = max(wear, (1 - alpineStep(0.35, 1.25, d)) * (zone.engines ? 0.62 : 0.42))
    }
    for path in Site.paths {
        let d = Float(Site.distance(p, Site.zones[path.from].at, Site.zones[path.to].at)), w = Float(min(path.width, 7)) / 2
        wear = max(wear, (1 - alpineStep(w * 0.4, w * 1.5, d)) * Float(0.55 + 0.4 * path.pace))
    }
    for house in Site.buildings { wear = max(wear, 0.8 * (1 - alpineStep(0.5, 1.4, Float(hypot(house.at.x - p.x, house.at.z - p.z) / hypot(house.width, house.depth))))) }
    let wall = Site.walls.filter { $0.ring == .outer }.map { Float($0.gap(p)) }.min() ?? 99
    let road = Float(min(Site.distance(p, Site.Spot(0, 78), Site.Spot(4, 270)), Site.distance(p, Site.Spot(8, -132), Site.Spot(-6, -320))))
    return max(wear, 0.7 * (1 - alpineStep(2, 7, wall)), 0.85 * (1 - alpineStep(1.6, 5, road)))
}

func alpineCrowded(_ x: Float, _ z: Float) -> Bool { alpineCover(x, z) > 0.4 || siteBusy(x, z, margin: 5) }

func alpineBuilt(_ x: Float, _ z: Float) -> Bool {
    if siteBusy(x, z) { return true }
    if siteGround { return false }
    let weight = Bedrock.weight(x, z)
    if weight <= 0 { return false }
    return Float(fortressClearance(x: Double(x), z: Double(z), margin: 1.5)) - 1.5 > (Bedrock.sample(x, z)?.height ?? 0) + 0.8
}

enum AlpineGrid {
    static let first = -196
    static let columns = (first...196).map(axis)
    static let rows = (first...207).map { axis($0) - 50 }

    static func axis(_ i: Int) -> Float {
        let a = Float(abs(i))
        let edge = max(0, a - 126)
        return (i < 0 ? -1 : 1) * (a * 0.5 + edge * edge * 0.03)
    }

    static func locate(_ v: Float, _ axis: [Float]) -> (Int, Float) {
        var low = 0, high = axis.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if axis[middle] <= v { low = middle } else { high = middle }
        }
        return (low, saturateValley((v - axis[low]) / (axis[low + 1] - axis[low])))
    }
}

enum GroundReading { case walkable, climbable, impassable }

struct GroundSurvey {
    var reading: GroundReading = .walkable
    var height: Float
    var normal: SIMD3<Float>
    var slope: Float
    var cliff: Float
    var drain: Float
    var shelter: Float
    var scree: Float
    var snow: Float
    var lane: Float
    var mud: Float
    var water: Float
    var field: Bool
    var built: Bool
}

func groundHeight(_ x: Float, _ z: Float) -> Float {
    alpineOpen(x, z) ? alpineRise(x, z) : alpineGround(x, z)
}

func groundSurface(_ x: Float, _ z: Float) -> Float {
    func blend(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ u: Float, _ v: Float) -> Float {
        u > v ? a + (b - a) * u + (d - b) * v : a + (c - a) * v + (d - c) * u
    }
    if abs(x) <= 46, z >= (siteGround ? 0 : -44), z <= 75 {
        if z <= 3 { return 0 }
        let field = AlpineField.shared
        let i = min(183, Int((x + 46) * 2)), j = min(143, Int((z - 3) * 2))
        func corner(_ i: Int, _ j: Int) -> Float { i == 0 || j == 0 || i == 184 || j == 144 ? 0 : field.level(Float(i) * 0.5 - 46, Float(j) * 0.5 + 3) }
        return blend(corner(i, j), corner(i + 1, j), corner(i, j + 1), corner(i + 1, j + 1), (x + 46) * 2 - Float(i), (z - 3) * 2 - Float(j))
    }
    let (i, u) = AlpineGrid.locate(x, AlpineGrid.columns), (j, v) = AlpineGrid.locate(z, AlpineGrid.rows)
    let a = AlpineGrid.columns[i], b = AlpineGrid.columns[i + 1], c = AlpineGrid.rows[j], d = AlpineGrid.rows[j + 1]
    return blend(alpineGround(a, c), alpineGround(b, c), alpineGround(a, d), alpineGround(b, d), u, v)
}

func laneMask(_ x: Float, _ z: Float) -> Float {
    if abs(x) > 47 || z < -45 || z > 76 { return 0 }
    var best: Float = 0
    for lane in 0..<3 {
        let home = Float(lane - 1) * 30
        best = max(best, 1 - alpineStep(4, 7, abs(x - AlpineField.center(lane, z))), 1 - alpineStep(0.8, 1.2, hypot((x - home) / 7, z / 13)), 1 - alpineStep(0.8, 1.2, hypot((x - home) / 12, (z - 47) / 7)))
    }
    return best
}

func surveyGround(_ x: Float, _ z: Float) -> GroundSurvey {
    let land = AlpineLand.shared
    let i = min(AlpineLand.wide - 1, max(0, Int(x - AlpineLand.origin.x + 0.5))), j = min(AlpineLand.tall - 1, max(0, Int(z - AlpineLand.origin.y + 0.5)))
    let k = j * AlpineLand.wide + i
    let mark = land.marks[k]
    let gx = (groundHeight(x + 1, z) - groundHeight(x - 1, z)) / 2, gz = (groundHeight(x, z + 1) - groundHeight(x, z - 1)) / 2
    let grade = hypot(gx, gz)
    let field = alpineOpen(x, z)
    let cover = field ? AlpineField.shared.at(x, z) : .zero
    return GroundSurvey(reading: grade < 0.62 ? .walkable : grade < 1.4 ? .climbable : .impassable, height: groundHeight(x, z), normal: simd_normalize(SIMD3(-gx, 1, -gz)), slope: hypot(gx, gz), cliff: land.cliffs[k], drain: mark.z, shelter: 1 - mark.w, scree: mark.y, snow: mark.x, lane: laneMask(x, z), mud: cover.x, water: alpineStep(0.44, 0.52, cover.y), field: field, built: alpineBuilt(x, z))
}

func alpineCanopy(_ x: Float, _ z: Float, _ h: Float, _ slope: Float) -> Float {
    let d = max(abs(x) - 47, -45 - z)
    if d < 1.2 || d > 130 { return 0 }
    let mark = AlpineLand.shared.mark(x, z)
    let grove = alpineNoise(x * 0.052 + 40, z * 0.052) * 0.6 + alpineNoise(x * 0.15 + 9, z * 0.15 + 77) * 0.4
    let shelter = (1 - mark.w) * 0.55 + mark.z * 0.35
    let ground = (1 - alpineStep(0.60, 1.05, slope)) * (1 - alpineStep(0.35, 0.9, mark.y) * 0.75) * (1 - alpineStep(0.08, 0.4, mark.x)) * (1 - alpineStep(0.52, 0.66, mark.z))
    return alpineStep(0.46, 0.60, grove * 0.75 + shelter) * ground * (1 - alpineStep(24, 47, alpineClimb(x, z, h))) * alpineStep(0, 4, d + grove * 4)
}

private func alpineClimb(_ x: Float, _ z: Float, _ h: Float) -> Float {
    h + (alpineNoise(x * 0.075, z * 0.075 + 60) - 0.5) * 17
}

func valleyCameraHeight(x: Double, z: Double, focusX: Double = 0, focusZ: Double = 0) -> Double {
    var minimum = 2.0
    for step in 1...56 {
        let t = Double(step) / 56
        let px = focusX + (x - focusX) * t
        let pz = focusZ + (z - focusZ) * t
        if alpineOpen(Float(px), Float(pz)) { continue }
        var height = Double(alpineGround(Float(px), Float(pz)))
        if t > 0.86 { height = max(height, fortressClearance(x: px, z: pz, margin: 1.5)) }
        let clearance = min(9, max(0, max(abs(px) - 47, -45 - pz, pz - 76)) * 0.82)
        minimum = max(minimum, 2 + (height + clearance) / t)
    }
    return minimum
}

private func alpineRoad(_ x: Float, _ z: Float) -> Float {
    let fork = saturateValley(1 + (z + 4) / 21)
    let lane = min(abs(x), abs(abs(x) - 30 * fork) * (z < -4 ? 0.61 : 1))
    return min(lane, hypot(x, z + 25) - 3)
}

private func alpineImage(_ width: Int, _ height: Int, _ pixels: [UInt8]) -> CGImage {
    let provider = CGDataProvider(data: Data(pixels) as CFData)!
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.linearSRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

private func alpineDetail() -> CGImage {
    let size = 512
    var generator = AlpineRandom()
    func lattice(_ n: Int) -> [Float] { (0..<(n * n)).map { _ in generator.value() } }
    func sample(_ grid: [Float], _ n: Int, _ x: Float, _ y: Float) -> Float {
        let i = Int(x * Float(n)), j = Int(y * Float(n))
        let u = x * Float(n) - Float(i), v = y * Float(n) - Float(j)
        let s = u * u * (3 - 2 * u), t = v * v * (3 - 2 * v)
        let a = grid[(j % n) * n + i % n] * (1 - s) + grid[(j % n) * n + (i + 1) % n] * s
        let b = grid[((j + 1) % n) * n + i % n] * (1 - s) + grid[((j + 1) % n) * n + (i + 1) % n] * s
        return a + (b - a) * t
    }
    let octaves = [6, 12, 24, 48, 96, 192].map { ($0, lattice($0)) }
    let fine = [40, 84, 170, 256].map { ($0, lattice($0)) }
    let cells = 34
    let sites = (0..<(cells * cells)).map { _ in SIMD3(generator.value(), generator.value(), generator.value()) }
    var pixels = [UInt8]()
    pixels.reserveCapacity(size * size * 4)
    for j in 0..<size {
        for i in 0..<size {
            let x = Float(i) / Float(size), y = Float(j) / Float(size)
            var cloud: Float = 0, amplitude: Float = 0.5
            for (n, grid) in octaves { cloud += sample(grid, n, x, y) * amplitude; amplitude *= 0.56 }
            var turf: Float = 0
            for (n, grid) in fine { turf += sample(grid, n, x, y) * 0.25 }
            let cx = Int(x * Float(cells)), cy = Int(y * Float(cells))
            var stone: Float = 0
            for oy in -1...1 {
                for ox in -1...1 {
                    let site = sites[((cy + oy + cells) % cells) * cells + (cx + ox + cells) % cells]
                    let dx = x * Float(cells) - Float(cx + ox) - site.x
                    let dy = y * Float(cells) - Float(cy + oy) - site.y
                    let radius = 0.12 + 0.44 * site.z * site.z
                    stone = max(stone, 1 - (dx * dx + dy * dy) / (radius * radius))
                }
            }
            let values = [saturateValley((cloud - 0.55) * 1.5 + 0.5), saturateValley((turf - 0.5) * 2.1 + 0.5), max(0, stone).squareRoot()]
            pixels += values.map { UInt8($0 * 255) } + [255]
        }
    }
    return alpineImage(size, size, pixels)
}

private func alpineSprite(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setLineCap(.round)
    draw(context)
    return context.makeImage()!
}

private func alpineBough() -> CGImage {
    var rng = AlpineRandom(seed: 911)
    return alpineSprite(512, 256) { context in
        func needles(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ length: Float) {
            let along = b - a
            let count = max(3, Int(simd_length(along) / 2.6))
            let direction = simd_normalize(along)
            let side = SIMD2(-direction.y, direction.x)
            for i in 0...count {
                let p = a + along * Float(i) / Float(count)
                for sign in [Float(-1), 1] {
                    let q = p + (direction * (0.55 + rng.value() * 0.4) + side * sign * (0.65 + rng.value() * 0.3)) * length * (0.7 + rng.value() * 0.5)
                    let v = CGFloat(0.55 + rng.value() * 0.45)
                    context.setStrokeColor(red: v * 0.93, green: v, blue: v * 0.86, alpha: 1)
                    context.setLineWidth(2.7)
                    context.move(to: CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)))
                    context.addLine(to: CGPoint(x: CGFloat(q.x), y: CGFloat(q.y)))
                    context.strokePath()
                }
            }
        }
        for i in 0..<21 {
            let t = Float(i) / 21
            for sign in [Float(-1), 1] {
                let start = SIMD2<Float>(12 + t * 455, 128 + sin(t * 5) * 5)
                let reach = (sin(min(1, t * 1.9 + 0.24) * .pi / 2) * (1 - t * 0.83)) * (88 + rng.value() * 30)
                let end = start + SIMD2(reach * (0.62 + rng.value() * 0.25), sign * reach * 0.94)
                needles(start, end, 14)
                let fork = start + (end - start) * 0.5
                needles(fork, fork + SIMD2(reach * 0.5, sign * reach * 0.12), 11)
            }
        }
        needles(SIMD2(4, 128), SIMD2(486, 126), 17)
        context.setStrokeColor(red: 0.34, green: 0.25, blue: 0.17, alpha: 1)
        context.setLineWidth(4)
        context.move(to: CGPoint(x: 0, y: 128))
        context.addLine(to: CGPoint(x: 300, y: 128))
        context.strokePath()
    }
}

private func alpineTuft() -> CGImage {
    var rng = AlpineRandom(seed: 377)
    return alpineSprite(256, 128) { context in
        for i in 0..<46 {
            let root = CGFloat(38 + rng.value() * 180)
            let lean = (root - 128) * 0.3 + CGFloat(rng.value() - 0.5) * 60
            let top = CGFloat(38 + rng.value() * 84) * (1 - abs(root - 128) / 260)
            let width = CGFloat(2.6 + rng.value() * 2.6)
            let v = CGFloat(0.5 + 0.5 * Float(i) / 46)
            context.setFillColor(red: v, green: v * 0.98, blue: v * 0.84, alpha: 1)
            context.move(to: CGPoint(x: root - width, y: 0))
            context.addQuadCurve(to: CGPoint(x: root + lean, y: top), control: CGPoint(x: root - width + lean * 0.15, y: top * 0.62))
            context.addQuadCurve(to: CGPoint(x: root + width, y: 0), control: CGPoint(x: root + width + lean * 0.25, y: top * 0.55))
            context.fillPath()
        }
    }
}

private func alpineStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = saturateValley((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}

private func alpineRise(_ x: Float, _ z: Float) -> Float {
    if abs(x) >= 46 || z <= 3 || z >= 75 { return 0 }
    var lane: Float = 99
    for k in 0..<3 { lane = min(lane, abs(x - AlpineField.center(k, z))) }
    let calm = alpineStep(3, 10, lane) * alpineStep(7, 17, z) * (1 - alpineStep(65, 75, z)) * (1 - alpineStep(40, 46, abs(x)))
    let roll = (AlpineField.swell(x, z) - 1.14) * 1.25
    let gentle = (alpineNoise(x * 0.24 + 7, z * 0.21) - 0.5) * 0.10 * alpineStep(3, 8, z) * (1 - alpineStep(69, 75, z)) * (1 - alpineStep(42, 46, abs(x)))
    return max(-0.38, min(0.42, roll)) * calm + gentle
}

private struct AlpineCells<T>: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<T>
}

private struct AlpineTrack {
    var x: Float
    var width: Float
    var depth: Float
    var mud: Float
}

private let alpineOutcrops: [SIMD3<Float>] = [
    SIMD3(-15.6, 37, 1.5), SIMD3(14.2, 31.5, 1.1), SIMD3(16.1, 58, 1.7), SIMD3(-14.3, 64, 1.2),
    SIMD3(-44.2, 21, 1.6), SIMD3(44.4, 35, 1.8), SIMD3(-43.8, 55, 1.4), SIMD3(44.0, 11, 1.1),
]

private final class AlpineField: @unchecked Sendable {
    static let shared = AlpineField()
    let wide = 1792, tall = 2240
    let step: Float = 0.055
    let origin = SIMD2<Float>(-49.28, -45.5)
    private(set) var paint: [SIMD4<UInt8>] = []
    private var levels: [Float] = []
    private(set) var maps: [String: MTLTexture] = [:]

    private init() {
        var cover = [SIMD4<Float>](repeating: .zero, count: wide * tall)
        var height = [Float](repeating: 0, count: wide * tall)
        var hollow = [Float](repeating: 0, count: wide * tall)
        let wide = wide, tall = tall, step = step, origin = origin
        cover.withUnsafeMutableBufferPointer { a in
            height.withUnsafeMutableBufferPointer { b in
                hollow.withUnsafeMutableBufferPointer { c in
                    let covers = AlpineCells(pointer: a.baseAddress!), heights = AlpineCells(pointer: b.baseAddress!), hollows = AlpineCells(pointer: c.baseAddress!)
                    DispatchQueue.concurrentPerform(iterations: tall) { j in
                        let z = origin.y + (Float(j) + 0.5) * step
                        let tracks = Self.tracks(z)
                        for i in 0..<wide {
                            let x = origin.x + (Float(i) + 0.5) * step
                            let value = Self.sample(x, z, tracks)
                            covers.pointer[j * wide + i] = value.0
                            heights.pointer[j * wide + i] = value.1
                            hollows.pointer[j * wide + i] = value.2
                        }
                    }
                }
            }
        }
        var paint = [SIMD4<UInt8>](repeating: .zero, count: wide * tall)
        var form = [SIMD4<UInt8>](repeating: SIMD4(128, 128, 255, 0), count: wide * tall)
        func byte(_ v: Float) -> UInt8 { UInt8(saturateValley(v) * 255) }
        for j in 0..<tall {
            for i in 0..<wide {
                let k = j * wide + i
                let c = cover[k]
                paint[k] = SIMD4(byte(c.x), byte(c.y), byte(c.z), byte(c.w))
                let gx = (height[j * wide + min(wide - 1, i + 1)] - height[j * wide + max(0, i - 1)]) / (2 * step)
                let gz = (height[min(tall - 1, j + 1) * wide + i] - height[max(0, j - 1) * wide + i]) / (2 * step)
                form[k] = SIMD4(byte(gx * 0.5 + 0.50196), byte(gz * 0.5 + 0.50196), byte(1 - hollow[k]), byte(0.5 + (height[k]) * 3))
            }
        }
        maps = alpineTextures([("fieldMap", paint), ("reliefMap", form)], wide, tall)
        self.paint = paint
        levels = (0..<(tall / 4) * (wide / 4)).map { k in
            var total: Float = 0
            let i = k % (wide / 4) * 4, j = k / (wide / 4) * 4
            for b in 0..<4 { for a in 0..<4 { total += height[(j + b) * wide + i + a] } }
            return total / 16
        }
        let wetted = cover.reduce(0) { $0 + ($1.y > 0.5 ? 1 : 0) }, bared = cover.reduce(0) { $0 + ($1.x > 0.5 ? 1 : 0) }
        if ProcessInfo.processInfo.environment["VALLEY_REPORT"] != nil { print("field water", Float(wetted) / Float(cover.count), "bare", Float(bared) / Float(cover.count), "height", height.min()!, height.max()!) }
    }

    func at(_ x: Float, _ z: Float) -> SIMD4<Float> {
        let i = min(wide - 1, max(0, Int((x - origin.x) / step))), j = min(tall - 1, max(0, Int((z - origin.y) / step)))
        return SIMD4<Float>(paint[j * wide + i]) / 255
    }

    func level(_ x: Float, _ z: Float) -> Float {
        let i = min(wide / 4 - 1, max(0, Int((x - origin.x) / (step * 4)))), j = min(tall / 4 - 1, max(0, Int((z - origin.y) / (step * 4))))
        return max(-0.42, min(0.46, levels[j * (wide / 4) + i]))
    }

    static func swell(_ x: Float, _ z: Float) -> Float {
        alpineNoise(x * 0.055 + 11, z * 0.048 + 3) * 1.5 + alpineNoise(x * 0.14 + 71, z * 0.13) * 0.62 + alpineNoise(x * 0.41, z * 0.38 + 19) * 0.13
    }

    static func center(_ lane: Int, _ z: Float) -> Float {
        let fork = saturateValley(1 + (z + 4) / 21)
        let wander = (alpineNoise(z * 0.052 + Float(lane) * 17.3, 3.5) - 0.5) * 4.2 * alpineStep(5, 20, z)
        return Float(lane - 1) * 30 * fork + wander
    }

    static func tracks(_ z: Float) -> [AlpineTrack] {
        var result: [AlpineTrack] = []
        let loose = 0.25 + 0.75 * alpineStep(4, 17, abs(z))
        for lane in 0..<3 {
            if lane != 1 && z < -25 { continue }
            let c = center(lane, z)
            let s = Float(lane) * 41
            for pass in 0..<9 {
                let p = Float(pass) * 13.7 + s
                let life = alpineStep(0.34, 0.66, alpineNoise(z * 0.075 + p, 50.5))
                if life <= 0.01 { continue }
                let offset = (alpineNoise(z * 0.045 + p, 9.5) - 0.5) * 5.4 * loose + (alpineNoise(z * 0.19 + p, 27.5) - 0.5) * 0.35
                for side in [Float(-0.4), 0.4] {
                    let bite = alpineStep(0.25, 0.7, alpineNoise(z * 0.37 + p + side * 19, 80.5)) * alpineStep(0.15, 0.4, alpineNoise(z * 1.3 + p + side * 7, 44.5))
                    let jitter = (alpineNoise(z * 1.1 + p + side * 31, 15.5) - 0.5) * 0.07
                    result.append(AlpineTrack(x: c + offset + side + jitter, width: 0.052 + 0.024 * alpineNoise(z * 0.6 + p + side * 5, 33.5), depth: (0.008 + 0.026 * bite) * life, mud: life * (0.25 + 0.4 * bite)))
                }
            }
            for trail in 0..<3 {
                let p = Float(trail) * 23.1 + s + 7
                let life = alpineStep(0.34, 0.6, alpineNoise(z * 0.05 + p, 61.5))
                let offset = (alpineNoise(z * 0.047 + p, 71.5) - 0.5) * 11 * loose
                result.append(AlpineTrack(x: c + offset, width: 0.20 + 0.20 * alpineNoise(z * 0.2 + p, 5.5), depth: 0.006 * life, mud: life * 0.55))
            }
        }
        for side in [Float(-1), 1] {
            result.append(AlpineTrack(x: side * 15.5 + 3.4 * sin(z * 0.13 + side) + 1.1 * sin(z * 0.37), width: 0.22, depth: 0.006, mud: 0.42 * alpineStep(0.3, 0.55, alpineNoise(z * 0.09 + side * 40, 21.5)) * alpineStep(3, 8, z)))
        }
        return result
    }

    static func traffic(_ x: Float, _ z: Float) -> Float {
        let sway = (alpineNoise(x * 0.17 + 31, z * 0.13) - 0.5) * 5 + (alpineNoise(x * 0.61, z * 0.55 + 12) - 0.5) * 2.2
        var wear: Float = 0
        for lane in 0..<3 {
            let home = Float(lane - 1) * 30
            if z > -25 || lane == 1 {
                let away = abs(x - center(lane, z)) * (z < -4 && lane != 1 ? 0.61 : 1)
                let busy = 0.62 + 0.75 * alpineNoise(z * 0.085 + Float(lane) * 29, 90.5)
                let core = (away + sway * 0.35) / 2.6, skirt = (away + sway) / 8.5
                wear += (exp(-core * core) * 0.62 + exp(-skirt * skirt) * 0.40) * busy
            }
            let gate = hypot((x - home + sway) / 11, (abs(z) - 2) / (z > 0 ? 13 : 8))
            wear += exp(-gate * gate * 1.4) * 0.85
        }
        let along = (z - 8.5 + sway * 0.8) / 4.2
        wear += exp(-along * along) * 0.34
        let camp = alpineStep(33, 62, z + sway * 2.2)
        wear += camp * (0.24 + 0.62 * alpineStep(0.35, 0.75, alpineNoise(x * 0.085 + 51, z * 0.10 + 6)))
        if z < 0 { wear += 0.42 }
        return 1 - exp(-wear * 1.25)
    }

    static func sample(_ x: Float, _ z: Float, _ tracks: [AlpineTrack]) -> (SIMD4<Float>, Float, Float) {
        let n0 = alpineNoise(x * 0.33 + 3, z * 0.33), n1 = alpineNoise(x * 0.9, z * 0.9), n2 = alpineNoise(x * 2.7 + 5, z * 2.7), n3 = alpineNoise(x * 6.1, z * 6.1 + 9)
        let mixed = (n0 - 0.5) * 0.42 + (n1 - 0.5) * 0.46 + (n2 - 0.5) * 0.40 + (n3 - 0.5) * 0.30
        let wear = traffic(x, z)
        let macro = alpineRise(x, z)
        let flow = saturateValley((alpineRise(x + 1.5, z) + alpineRise(x - 1.5, z) + alpineRise(x, z + 1.5) + alpineRise(x, z - 1.5) - macro * 4) * 3.5)
        let low = alpineStep(0.10, -0.26, macro)
        let table = alpineNoise(x * 0.10 + 33, z * 0.085 + 12) * 0.65 + alpineNoise(x * 0.27 + 5, z * 0.23 + 71) * 0.35
        let moist = saturateValley(low * 0.55 + flow * 0.3 + (table - 0.40) * 1.1 + wear * 0.16)

        let clumpA = alpineStep(0.46, 0.86, alpineNoise(x * 1.45 + 60, z * 1.45 + 18)), clumpB = alpineStep(0.45, 0.85, alpineNoise(x * 3.3 + 9, z * 3.3 + 130))
        let turf = saturateValley(1.15 - wear * 1.35)
        let tussock = (clumpA * 0.68 + clumpB * 0.45) * turf
        let bare = saturateValley(wear * 1.32 - 0.24 + mixed * (0.55 + wear) - tussock * 0.35 + alpineStep(0.7, 1, moist) * 0.12)

        let scuff = saturateValley(wear * 1.5 - 0.35) * (0.45 + 0.55 * bare)
        let clodA = alpineNoise(x * 1.15 + 40, z * 1.05), clodB = alpineNoise(x * 2.9 + 8, z * 2.7 + 60), clodC = alpineNoise(x * 7.3 + 2, z * 6.9 + 33)
        let clod = clodA * 0.48 + clodB * 0.34 + clodC * 0.18
        var sink: Float = 0
        var lift: Float = 0
        for track in tracks {
            let away = abs(x - track.x)
            if away > 1.2 { continue }
            let q = away / track.width
            sink = max(sink, track.depth * 1.35 * exp(-q * q * q * q) * (0.6 + 0.8 * n1))
            lift = max(lift, track.depth * 0.6 * exp(-(q - 1.75) * (q - 1.75) * 3) * (0.4 + n2))
        }
        var tread: Float = 0
        if scuff > 0.04 {
            for layer in 0..<3 {
                let turn: Float = layer == 0 ? 0.35 : layer == 1 ? -0.5 : 1.1
                let size: Float = layer == 2 ? 1.35 : 1
                let u = (x * cos(turn) - z * sin(turn)) / (0.34 * size), v = (x * sin(turn) + z * cos(turn)) / (0.40 * size)
                let i = floor(u), j = floor(v), salt = Float(layer) * 700
                if alpineNoise(i + salt, j) > 0.16 + 0.62 * scuff { continue }
                let heading = turn + (alpineNoise(i + salt + 300, j) - 0.5) * 1.8
                let dx = (u - i - 0.30 - 0.40 * alpineNoise(i + salt + 100, j)) * 0.34 * size, dz = (v - j - 0.32 - 0.36 * alpineNoise(i + salt + 200, j)) * 0.40 * size
                let wide: Float = layer == 2 ? 0.085 : 0.060, long: Float = layer == 2 ? 0.095 : 0.125
                let across = (dx * cos(heading) - dz * sin(heading)) / wide, along = (dx * sin(heading) + dz * cos(heading)) / long
                let ring = (across * across + along * along).squareRoot()
                tread = max(tread, (1 - alpineStep(0.5, 1.15, ring)) * (layer == 2 ? 1.5 : 1))
                lift = max(lift, 0.011 * scuff * exp(-(ring - 1.45) * (ring - 1.45) * 7))
            }
        }
        let pit = tread * 0.027 * (0.35 + 0.65 * scuff)
        let basin = (alpineNoise(x * 0.42 + 90, z * 0.37 + 14) - 0.5) * 0.085 + (n1 - 0.5) * 0.035
        let micro = basin + (clod - 0.5) * 0.15 * scuff + lift - sink - pit + tussock * 0.075 + (n3 - 0.5) * 0.010 - bare * 0.018
        let level: Float = -0.112 + 0.108 * alpineStep(0.30, 1.0, moist)
        let wet = saturateValley(0.5 + (level - micro) * 6)

        let straw = alpineNoise(x * 0.19 + 23, z * 0.16 + 4) * 0.5 + alpineNoise(x * 0.8 + 77, z * 0.7) * 0.3 + n2 * 0.2
        let shelter = (1 - alpineStep(0.05, 0.28, wear)) * alpineStep(0.35, 0.8, moist)
        let tone = saturateValley(0.16 + 0.50 * alpineStep(0.30, 0.72, straw + (moist - 0.4) * 0.35) + shelter * 0.42 - wear * 0.22 + (n3 - 0.5) * 0.18)
        let long = clumpA * turf * alpineStep(0.30, 0.65, moist + (n0 - 0.5) * 0.7) * alpineStep(4, 9, z)
        let shadow = saturateValley(max(0, 0.02 - micro) * 5.5 - tussock * 0.25) * 0.75
        return (SIMD4(bare, wet, tone, long), macro + micro, shadow)
    }
}

private let terrainScans: [Scan] = [.grass, .cliff, .gravel, .dirt, .mud]

private func terrainSurface(_ scanned: Bool) -> String {
    let blank = "ScanTexel sod; sod.color = grass; sod.normal = float3(0.0, 0.0, 1.0); sod.rough = 0.82; sod.occlusion = 1.0; sod.height = 0.5; sod.metal = 0.0; ScanTexel face = sod, shard = sod;"
    let land = !scanned ? blank : """
    float3 wx = dfdx(wp), wy = dfdy(wp);
    float2 plan = float2(wp.x, -wp.z), planX = float2(wx.x, -wx.z), planY = float2(wy.x, -wy.z);
    \(blank)
    face.normal = wn;
    if (rocky < 0.98) { sod = scanVaried(\(Scans.maps(.grass)), plan / 2.0, planX / 2.0, planY / 2.0, 1.3, float2(1.0)); }
    if (rocky > 0.02) {
        float afar = smoothstep(45.0, 85.0, span + (broad.g - 0.5) * 30.0);
        float3 turned = float3(wp.x * 0.94 - wp.y * 0.34, wp.x * 0.34 + wp.y * 0.94, wp.z) / 19.0;
        if (afar < 0.99) { face = scanTriplanar(\(Scans.maps(.cliff)), wp / 6.5, wx / 6.5, wy / 6.5, wn, 1.0); }
        if (afar > 0.01) {
            ScanTexel mass = scanBiplanar(\(Scans.maps(.cliff)), turned, float3(wx.x * 0.94 - wx.y * 0.34, wx.x * 0.34 + wx.y * 0.94, wx.z) / 19.0, float3(wy.x * 0.94 - wy.y * 0.34, wy.x * 0.34 + wy.y * 0.94, wy.z) / 19.0, wn, 0.6, 1.7);
            face = afar < 0.99 ? scanLerp(face, mass, afar) : mass;
        }
        rock = face.color * clamp(rock / 0.150, 0.22, 1.25);
    }
    if (scree > 0.02) {
        shard = scanVaried(\(Scans.maps(.gravel)), plan / 3.4, planX / 3.4, planY / 3.4, 1.7, float2(1.0));
        rubble = shard.color * (rubble / 0.115);
        scree = scanEdge(sod.height, shard.height, scree, 0.8);
    }
    """
    return """
#pragma arguments
texture2d<float> detailMap;
texture2d<float> fieldMap;
texture2d<float> reliefMap;
texture2d<float> landMap;
texture2d<float> formMap;
texture2d<float> campLight;
\(scanned ? Scans.arguments(terrainScans) : "")
#pragma varyings
float3 alpineWorld;
#pragma declaration
\(Scans.shader)
\(CampGlow.shader)
constexpr sampler alpineSampler(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(2));
constexpr sampler fieldSampler(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
#pragma body
float3 wp = in.alpineWorld;
float span = length(_surface.position);
float2 chart = (wp.xz + float2(256.5, 312.5)) / float2(512.0, 576.0);
float4 land = landMap.sample(fieldSampler, chart);
float4 shape = formMap.sample(fieldSampler, chart);
float outside = smoothstep(0.0, 2.0, max(max(abs(wp.x) - 47.0, \(siteGround ? "-41.0" : "-45.0") - wp.z), wp.z - 76.0));
float3 wn = normalize(mix(float3(0.0, 1.0, 0.0), float3((shape.r - 0.50196) * 2.0, shape.b, (shape.g - 0.50196) * 2.0), outside));
float3 macro = detailMap.sample(alpineSampler, wp.xz * 0.0061).rgb;
float3 broad = detailMap.sample(alpineSampler, wp.zx * 0.027 + 0.37).rgb;
float3 close = detailMap.sample(alpineSampler, wp.xz * 0.142).rgb;
float3 tiny = detailMap.sample(alpineSampler, float2(wp.x * 0.8 - wp.z * 0.6, wp.x * 0.6 + wp.z * 0.8) * 0.41).rgb;
float bed = dot(wp, float3(0.133, 0.987, -0.084)) + (broad.r - 0.5) * 0.4;
float across = 0.0;
float3 cliff = float3(0.5);
float3 crack = float3(0.5);
if (wn.y < 0.93) {
    float2 side = abs(wn.x) > abs(wn.z) ? float2(wp.z, bed) : float2(wp.x, bed);
    across = side.x + bed * 0.12;
    float2 gx = dfdx(side), gy = dfdy(side);
    cliff = detailMap.sample(alpineSampler, side * float2(0.034, 0.080), gradient2d(gx * 0.05, gy * 0.05)).rgb;
    crack = detailMap.sample(alpineSampler, side * float2(0.17, 0.31), gradient2d(gx * 0.22, gy * 0.22)).rgb;
}
float steep = sqrt(max(0.0, 1.0 - wn.y * wn.y)) / max(wn.y, 0.05);
float inside = (1.0 - smoothstep(41.5, 47.0, abs(wp.x) + (close.r - 0.5) * 4.0 + (broad.r - 0.5) * 5.0)) * smoothstep(-45.0, -42.5, wp.z) * (1.0 - smoothstep(68.0, 75.5, wp.z + (close.r - 0.5) * 4.0 + (broad.r - 0.5) * 6.0));
float2 place = (wp.xz - float2(-49.28, -45.5)) / float2(98.56, 123.2);
float4 field = fieldMap.sample(fieldSampler, place);
float4 form = reliefMap.sample(fieldSampler, place);
float used = shape.a;
float clump = smoothstep(0.40, 0.70, close.g * 0.6 + tiny.g * 0.4);
float4 wild;
wild.r = saturate(used * 1.15 - 0.16 + (broad.r - 0.5) * 0.9 + (close.r - 0.5) * 0.7 + smoothstep(0.45, 0.85, steep) * 0.45);
wild.g = saturate(smoothstep(0.30, 0.62, land.b + (broad.g - 0.5) * 0.25) * 0.44 + used * 0.12 * smoothstep(0.45, 0.7, close.r));
wild.b = saturate(0.30 + (broad.r - 0.5) * 0.9 + (macro.r - 0.5) * 0.7 + land.b * 0.35 - used * 0.25 - smoothstep(18.0, 60.0, wp.y) * 0.18);
wild.a = clump * (1.0 - used);
field = mix(wild, field, inside);
form = mix(float4(0.50196, 0.50196, 0.72 + 0.28 * close.g, 0.5), form, inside);

float seam = smoothstep(0.0, 0.10, abs(fract(bed * 0.192) - 0.5) * 2.0 + (crack.g - 0.5) * 0.12);
float thin = smoothstep(0.0, 0.30, abs(fract(bed * 0.77 + 0.3) - 0.5) * 2.0 + (crack.r - 0.5) * 0.5);
float tier = fract(sin(floor(bed * 0.192 + 0.5) * 12.7) * 43.7);
float shift = floor(bed * 0.192 + 0.5);
float block = across * mix(0.10, 0.21, tier) + shift * 0.37 + (cliff.g - 0.5) * 0.9;
float joint = mix(1.0, smoothstep(0.0, 0.09, abs(fract(block) - 0.5) * 2.0 + (crack.r - 0.5) * 0.10), smoothstep(0.40, 0.62, cliff.b + (tier - 0.5) * 0.4));
float slab = fract(sin(floor(block + 0.5) * 41.3 + shift * 17.9) * 91.7);
float broken = smoothstep(0.34, 0.60, cliff.r + (crack.b - 0.5) * 0.5);
seam = mix(1.0, seam, broken);
thin = mix(1.0, thin, broken * 0.6);
float3 rock = mix(float3(0.080, 0.077, 0.075), float3(0.150, 0.141, 0.130), saturate(cliff.r * 0.75 + tier * 0.35 - 0.05));
rock *= (0.45 + 0.55 * joint) * (0.78 + 0.40 * slab) * (0.55 + 0.45 * seam) * (0.80 + 0.20 * thin) * (0.55 + 0.55 * crack.r + 0.35 * crack.g);
rock *= 1.0 - 0.38 * smoothstep(0.45, 0.75, cliff.g * 0.4 + land.b * 0.8);
rock = mix(rock, float3(0.060, 0.064, 0.036), smoothstep(0.55, 0.8, broad.r) * smoothstep(0.60, 0.80, wn.y) * 0.55);
float rocky = smoothstep(0.72, 1.02, steep + (broad.r - 0.5) * 0.45 + (close.r - 0.5) * 0.30 + smoothstep(44.0, 90.0, wp.y) * 0.40) * outside;
float foot = (1.0 - smoothstep(2.2, 4.6, abs(wp.z) + (close.r - 0.5) * 2.4 + (tiny.g - 0.5) * 1.0)) * step(abs(wp.x), 47.0);
float scree = smoothstep(0.30, 0.62, land.g + (close.r - 0.5) * 0.45 + (broad.r - 0.5) * 0.35 + smoothstep(40.0, 80.0, wp.y) * 0.25) * outside * (1.0 - smoothstep(1.0, 1.3, steep));
float runnel = \(terrainWater ? "1.0" : "0.0") * smoothstep(0.84, 0.97, land.b + (close.r - 0.5) * 0.20 + (tiny.g - 0.5) * 0.12) * outside;
float bank = smoothstep(0.36, 0.66, land.b + (close.r - 0.5) * 0.24 + (tiny.g - 0.5) * 0.14) * (1.0 - runnel) * outside * (1.0 - smoothstep(0.7, 1.1, steep));
scree = max(scree, max(bank * smoothstep(0.35, 0.62, close.b * 0.6 + broad.r * 0.4 + bank * 0.25), foot * 0.75));
float3 rubble = mix(float3(0.088, 0.083, 0.076), float3(0.180, 0.170, 0.156), tiny.b * 0.7 + close.r * 0.3) * (0.60 + 0.45 * close.b + 0.25 * tiny.g);
float3 grass = float3(0.062, 0.058, 0.036) * (0.62 + 0.40 * tiny.g + 0.36 * close.g);
\(land)
float wet = smoothstep(0.02, 0.50, field.g);
float near = 1.0 - smoothstep(26.0, 95.0, span);
float patchy = (close.r - 0.5) * 0.30 + (tiny.g - 0.5) * 0.26 + (broad.r - 0.5) * 0.16;
float worn = field.r + patchy * (0.25 + field.r * (1.0 - field.r) * 3.0);
ScanTexel bare = sod;
\(!scanned ? "bare.color = float3(0.078, 0.060, 0.043) * (0.7 + 0.6 * tiny.g);" : """
if (field.r > 0.02 && rocky < 0.98) {
    float slop = smoothstep(0.12, 0.42, field.g + (close.r - 0.5) * 0.22);
    if (slop < 0.99) { bare = scanVaried(\(Scans.maps(.dirt)), plan / 2.07, planX / 2.07, planY / 2.07, 1.7, float2(1.0)); }
    if (slop > 0.01) {
        ScanTexel mire = scanVaried(\(Scans.maps(.mud)), plan / 1.3, planX / 1.3, planY / 1.3, 2.1, float2(1.0));
        bare = slop < 0.99 ? scanMix(bare, mire, slop, 0.7) : mire;
    }
}
""")
float stand = sod.height * 0.75 + field.a * 0.25 + (form.a - 0.5) * 0.4;
float earth = smoothstep(-0.34, 0.40, worn * 1.5 - 0.42 - stand * 0.62 + bare.height * 0.30);
/*footing-before*/
ScanTexel ground = scanLerp(sod, bare, earth);
float tone = field.b + patchy * 0.55;
float3 straw = float3(0.128, 0.106, 0.066), dun = float3(0.074, 0.060, 0.040), olive = float3(0.061, 0.061, 0.034), fresh = float3(0.044, 0.055, 0.027);
float3 sward = mix(mix(dun, straw, smoothstep(0.04, 0.34, tone)), mix(olive, fresh, smoothstep(0.72, 1.0, tone)), smoothstep(0.32, 0.62, tone));
sward *= dot(sod.color, float3(0.2126, 0.7152, 0.0722)) / 0.074 * (0.62 + 0.40 * tiny.g + 0.36 * close.g);
float3 mud = mix(bare.color, float3(dot(bare.color, float3(0.333))) * float3(1.06, 0.98, 0.88), 0.45) * (0.52 + 0.42 * close.r + 0.28 * broad.r);
mud = mix(mud, mud * float3(1.25, 1.18, 1.05), smoothstep(0.6, 0.8, tiny.b) * 0.5);
float3 soil = mix(sward, mud, earth) * (0.38 + 0.62 * form.b);
float3 color = mix(mix(soil, rock, rocky), rubble, scree);
color *= mix(1.0, 0.40, wet * (1.0 - rocky * 0.6));
color *= 1.0 - 0.34 * foot;
float brim = field.g + (0.5 - ground.height) * 0.030 + (tiny.g - 0.5) * 0.015;
float pool = \(terrainWater ? "1.0" : "0.0") * smoothstep(0.400, 0.620, brim) * inside;
float fallLine = smoothstep(0.35, 0.95, steep) * runnel;
float water = max(pool, runnel * (1.0 - fallLine));
float relief = mix(mix((tiny.g * 0.5 + close.g * 0.5) * (1.0 - wet * 0.8), crack.r * 1.5 + joint * 0.9 + slab * 0.5 + seam * 0.7 + thin * 0.15 + close.r * 0.4, rocky), tiny.b * 0.9 + close.b * 0.8, scree);
float gloss = mix(mix(mix(0.90, mix(0.80, 0.66, earth), wet), \(scanned ? "face.rough * 0.86" : "0.56"), rocky), \(scanned ? "shard.rough * 0.9" : "0.6"), scree);
float drift = land.r + (broad.r - 0.5) * 0.30 + (close.r - 0.5) * 0.26 + (crack.r - 0.5) * 0.30 * rocky - thin * 0.10 * rocky;
float snow = smoothstep(0.44, 0.54, drift) * smoothstep(0.04, 0.16, land.r) * outside * (1.0 - runnel * 0.8);
color = mix(color, float3(0.40, 0.43, 0.47) * (0.86 + 0.18 * broad.r + 0.08 * tiny.g), snow);
relief = mix(relief, broad.r * 0.5 + close.r * 0.35, snow);
gloss = mix(gloss, 0.66, snow);
color = mix(color, float3(0.36, 0.40, 0.43), fallLine * smoothstep(0.45, 0.8, close.g * 0.5 + tiny.g * 0.5) * 0.6);
color = mix(color, mix(color * 0.70, mix(float3(0.026, 0.023, 0.018), float3(0.012, 0.014, 0.013), outside), mix(0.30, 0.72, smoothstep(0.5, 0.95, max(field.g, outside)))), water);
relief = mix(relief, 0.0, water);
float still = 1.0 - smoothstep(0.30, 0.50, field.g);
float2 lean = (form.rg - 0.50196) * 2.0 * 1.5 * (0.25 + 0.75 * still);
lean += float2(-ground.normal.x, ground.normal.y) * 0.85 * near * (0.2 + 0.8 * still);
lean *= (1.0 - water) * (1.0 - max(rocky, scree)) * (1.0 - snow);
float3 shaped = normalize((scn_frame.viewTransform * float4(wn, 0.0)).xyz);
shaped = normalize(mix(_surface.normal, shaped, outside) - (scn_frame.viewTransform * float4(lean.x, 0.0, lean.y, 0.0)).xyz);
_surface.diffuse = float4(color, 1.0);
_surface.metalness = 0.0;
_surface.ambientOcclusion = mix(1.0, land.a, outside);
_surface.roughness = max(mix(gloss, mix(0.17, 0.21, outside), water), \(terrainWater ? "0.17" : "0.55"));
float3 dpx = dfdx(_surface.position);
float3 dpy = dfdy(_surface.position);
float3 r1 = cross(dpy, _surface.normal);
float3 r2 = cross(_surface.normal, dpx);
float area = dot(dpx, r1);
float strength = mix(0.075, 0.34, max(rocky, scree * 0.8)) * \(scanned ? "mix(1.0, 0.45, max(rocky, scree)) *" : "") (1.0 - inside * mix(\(scanned ? "0.8" : "0.45"), 0.93, smoothstep(18.0, 70.0, span))) * (1.0 - smoothstep(60.0, 220.0, span) * 0.6);
float3 slope = sign(area) * (dfdx(relief) * r1 + dfdy(relief) * r2) * strength;
float3 bumped = abs(area) * shaped - slope;
float bend = length(slope) / max(abs(area), 1e-7);
float3 finish = normalize(mix(shaped, normalize(bumped), 1.0 / (1.0 + bend * 0.45)));
\(!scanned ? "" : """
float3 grain = (face.normal - wn) * rocky * (1.0 - scree) + float3(shard.normal.x, 0.0, -shard.normal.y) * scree;
finish = normalize(finish + (scn_frame.viewTransform * float4(grain, 0.0)).xyz * outside * (1.0 - snow) * 0.9);
_surface.ambientOcclusion *= mix(1.0, mix(mix(sod.occlusion, face.occlusion, rocky), shard.occlusion, scree), 0.8 * (1.0 - snow));
""")
finish = normalize(mix(finish, _surface.normal, water * 0.96));
if (water * outside > 0.01) { 
    float2 drag = float2(wp.x * 0.9, wp.z * 0.30);
    float2 eddy = detailMap.sample(alpineSampler, drag * 0.9 + float2(0.0, -scn_frame.time * 0.11)).rg + detailMap.sample(alpineSampler, drag * 2.3 + float2(0.37, -scn_frame.time * 0.19)).gr - 1.0;
    finish = normalize(finish + (scn_frame.viewTransform * float4(eddy.x, 0.0, eddy.y, 0.0)).xyz * water * outside * 0.75);
}
if (water > 0.3 && span < 45.0) {
    float2 ripple = float2(0.0);
    for (int i = 0; i < 2; ++i) {
        float2 p = wp.xz * (1.7 + float(i) * 0.6) + float(i) * 3.7;
        float2 cell = floor(p);
        float seed = fract(sin(dot(cell, float2(12.99, 78.23))) * 43758.5);
        float beat = scn_frame.time * 1.3 + seed * 7.0;
        float age = fract(beat);
        float2 center = 0.3 + 0.4 * fract(float2(seed * 17.3, seed * 31.7) + floor(beat) * float2(0.7549, 0.5698));
        float2 away = fract(p) - center;
        float reach = length(away);
        float wave = sin((reach - age * 0.42) * 52.0) * (1.0 - smoothstep(0.0, 0.11, abs(reach - age * 0.42))) * (1.0 - age);
        ripple += away / max(reach, 0.02) * wave;
    }
    ripple *= 0.13 * water * (1.0 - smoothstep(20.0, 45.0, span));
    finish = normalize(finish + (scn_frame.viewTransform * float4(ripple.x, 0.0, ripple.y, 0.0)).xyz);
}
_surface.normal = finish;
_surface.emission.rgb += color * campFirelight(campLight, wp, normalize((scn_frame.inverseViewTransform * float4(finish, 0.0)).xyz), scn_frame.time);
/*footing-after*/
"""
}

private let terrainGeometry = """
#pragma varyings
float3 alpineWorld;
#pragma body
out.alpineWorld = (scn_node.modelTransform * float4(_geometry.position.xyz, 1.0)).xyz;
"""

private let stoneSurface = """
#pragma arguments
texture2d<float> detailMap;
#pragma declaration
constexpr sampler alpineSampler(filter::linear, mip_filter::linear, address::repeat);
#pragma body
float3 wp = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
float3 wn = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
float3 face = detailMap.sample(alpineSampler, float2(wp.x + wp.z * 0.7, wp.y * 1.8) * 0.21).rgb;
float3 cap = detailMap.sample(alpineSampler, wp.xz * 0.19).rgb;
float3 grit = mix(face, cap, smoothstep(0.4, 0.8, wn.y));
_surface.diffuse.rgb *= 0.5 + 0.75 * grit.r + 0.25 * grit.g;
_surface.diffuse.rgb = mix(_surface.diffuse.rgb, float3(0.072, 0.083, 0.036), smoothstep(0.5, 0.75, cap.r) * smoothstep(0.55, 0.9, wn.y) * 0.65) * 0.75;
_surface.metalness = 0.0;
_surface.roughness = 0.62 + 0.2 * grit.g;
"""

private let foliageSurface = """
#pragma varyings
float3 alpineFacing;
#pragma body
_surface.normal = normalize(in.alpineFacing);
if (_surface.diffuse.a < 0.36) { discard_fragment(); }
_surface.diffuse.rgb /= max(_surface.diffuse.a, 0.36);
_surface.diffuse.a = 1.0;
_surface.specular = float4(float3(0.10, 0.12, 0.14) * smoothstep(0.02, 0.10, _surface.diffuse.g), 1.0);
_surface.shininess = 22.0;
"""

private let boughGeometry = """
#pragma varyings
float3 alpineFacing;
#pragma body
out.alpineFacing = (scn_node.modelViewTransform * float4(_geometry.normal, 0.0)).xyz;
"""

private let grassGeometry = """
#pragma arguments
texture2d<float> craterMap;
#pragma varyings
float3 alpineFacing;
#pragma declaration
constexpr sampler craterSampler(filter::nearest, address::clamp_to_edge);
#pragma body
out.alpineFacing = (scn_frame.viewTransform * float4(0.0, 1.0, 0.0, 0.0)).xyz;
float3 seat = (scn_node.modelTransform * _geometry.position).xyz;
float3 eye = scn_frame.inverseViewTransform[3].xyz;
float3 ahead = -normalize(scn_frame.inverseViewTransform[2].xyz);
float fall = max(0.03, -ahead.y);
float cast = (eye.y - 0.63) / (fall + 0.035);
cast = cast > 39.0 ? (eye.y - 2.0) / fall : cast;
float served = 1.0 - smoothstep(34.0, 48.0, cast);
float2 aim = eye.xz + ahead.xz * cast;
float ring = length(seat.xz - aim) / clamp(cast, 12.0, 22.0);
float keep = (1.0 - served * (1.0 - smoothstep(0.55, 1.0, ring))) * (1.0 - smoothstep(75.0, 120.0, length(seat - eye)));
keep *= step(craterMap.sample(craterSampler, (seat.xz + float2(48.0, 43.0)) / float2(96.0, 120.0)).r, 0.5);
if (keep < 0.02) {
    _geometry.position.xyz = float3(NAN);
} else {
    float size = _geometry.normal.x, turn = _geometry.normal.y;
    float3 across = scn_frame.inverseViewTransform[0].xyz;
    float3 tall = normalize(mix(float3(0.0, 1.0, 0.0), scn_frame.inverseViewTransform[1].xyz, 0.62));
    float3 side = normalize(across + ahead * turn * 0.8);
    float2 corner = _geometry.texcoords[0];
    _geometry.position.xyz += side * (corner.x - 0.5) * 2.4 * size * (0.4 + 0.6 * keep) + (tall + side * turn * 0.5) * (1.0 - corner.y) * size * keep;
    _geometry.normal = float3(0.0, 1.0, 0.0);
}
"""

private func alpineMaterial(_ texture: CGImage?, _ shaders: [SCNShaderModifierEntryPoint: String], detail: CGImage? = nil, maps: [String: MTLTexture] = [:], twoSided: Bool = false, lighting: SCNMaterial.LightingModel = .blinn) -> SCNMaterial {
    let material = SCNMaterial()
    material.lightingModel = lighting
    material.isDoubleSided = twoSided
    if let texture {
        material.diffuse.contents = texture
        material.diffuse.wrapS = .clamp
        material.diffuse.wrapT = .clamp
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 4
        material.blendMode = .replace
    }
    material.shaderModifiers = shaders
    if let detail {
        let map = SCNMaterialProperty(contents: detail)
        map.mipFilter = .linear
        map.wrapS = .repeat
        map.wrapT = .repeat
        material.setValue(map, forKey: "detailMap")
    }
    for (name, texture) in maps {
        let map = SCNMaterialProperty(contents: texture)
        map.mipFilter = .linear
        material.setValue(map, forKey: name)
    }
    return material
}

private struct PineHabit {
    var height: Float
    var spread: Float
    var lean: SIMD2<Float>
    var bare: Float
    var gaps: Float
    var crown: Float
    var wind: SIMD2<Float>
    var shade: AlpineVector
}

private func addTrunk(_ wood: inout AlpineMesh, _ base: AlpineVector, _ top: AlpineVector, _ low: Float, _ high: Float, _ sides: Int, _ bark: AlpineVector) {
    let axis = simd_normalize(top - base)
    let u = simd_normalize(simd_cross(axis, abs(axis.y) > 0.8 ? AlpineVector(1, 0, 0) : AlpineVector(0, 1, 0)))
    let v = simd_cross(axis, u)
    for k in 0..<sides {
        let a = Float(k) / Float(sides) * 2 * .pi, b = Float(k + 1) / Float(sides) * 2 * .pi
        let p = u * cos(a) + v * sin(a), q = u * cos(b) + v * sin(b)
        wood.quad([base + p * low, base + q * low, top + q * high, top + p * high], [p, q, q, p], [bark * 0.7, bark * 0.7, bark, bark], [.zero, .zero, .zero, .zero])
    }
}

private func addSnag(_ wood: inout AlpineMesh, _ base: AlpineVector, _ height: Float, _ lean: SIMD2<Float>, _ rng: inout AlpineRandom) {
    let axis = AlpineVector(lean.x, 1, lean.y)
    let bark = AlpineVector(0.150, 0.138, 0.124) * (0.6 + 0.5 * rng.value())
    let reach = height * (0.55 + 0.4 * rng.value())
    addTrunk(&wood, base, base + axis * reach, height * 0.026, height * 0.009, 5, bark)
    for _ in 0..<(8 + Int(rng.value() * 9)) {
        let t = 0.25 + 0.72 * rng.value()
        let a = rng.value() * 2 * .pi
        let root = base + axis * reach * t
        let length = height * (0.05 + 0.13 * rng.value()) * (1.2 - t * 0.7)
        let tip = root + AlpineVector(cos(a), 0.18 - 0.6 * rng.value(), sin(a)) * length
        addTrunk(&wood, root, tip, height * 0.0065, height * 0.002, 3, bark * 0.85)
    }
}

private func addPine(_ needles: inout AlpineMesh, _ wood: inout AlpineMesh, _ base: AlpineVector, _ habit: PineHabit, _ near: Bool, _ rng: inout AlpineRandom) {
    let height = habit.height
    let lean = AlpineVector(habit.lean.x, 1, habit.lean.y)
    addTrunk(&wood, base, base + lean * height * 0.93, height * 0.021, height * 0.002, near ? 5 : 3, AlpineVector(0.082, 0.058, 0.040))
    let whorls = near ? 17 + Int(rng.value() * 5) : 11
    var twist = rng.value() * 6
    for w in 0..<whorls {
        let t = Float(w) / Float(whorls - 1)
        let level = habit.bare + (0.955 - habit.bare) * pow(t, 0.9)
        let ragged = 0.76 + 0.44 * rng.value()
        let radius = habit.spread * (pow(1 - t, habit.crown) * 0.95 + 0.06) * (w == 0 ? 0.7 : 1) * ragged
        let count = near ? (t > 0.8 ? 5 : 8) : (t > 0.7 ? 4 : 6)
        twist += 1.1 + rng.value() * 0.7
        for k in 0..<count {
            if rng.value() < habit.gaps * (1 - t * 0.6) { continue }
            let a = twist + (Float(k) + (rng.value() - 0.5) * 0.7) / Float(count) * 2 * .pi
            let bias = 1 + cos(a) * habit.wind.x + sin(a) * habit.wind.y
            let reach = radius * (0.66 + rng.value() * 0.6) * bias
            let out = AlpineVector(cos(a), 0, sin(a))
            let across = AlpineVector(-sin(a), 0, cos(a))
            let root = base + lean * height * (level + (rng.value() - 0.5) * 0.045)
            let droop = 0.58 - 1.0 * t + rng.value() * 0.3
            let roll = (rng.value() - 0.5) * 1.2
            let half = (across * cos(roll) + AlpineVector(0, sin(roll), 0)) * reach * (near ? 0.27 : 0.36)
            let tip = root + out * reach - AlpineVector(0, droop * reach, 0)
            let inner = simd_normalize(out * 0.45 + AlpineVector(0, 0.9, 0))
            let outer = simd_normalize(out * 0.9 + AlpineVector(0, 0.55, 0))
            let light = 0.68 + 0.42 * t
            let dark = habit.shade * 0.36 * light
            let bright = habit.shade * (0.95 + rng.value() * 0.6) * light
            if near {
                let bend = root + out * reach * 0.52 - AlpineVector(0, droop * reach * 0.36, 0)
                let mid = simd_normalize(inner + outer), tone = (dark + bright) * 0.5
                needles.quad([root - half, bend - half, bend + half, root + half], [inner, mid, mid, inner], [dark, tone, tone, dark], [SIMD2(0, 0), SIMD2(0.52, 0), SIMD2(0.52, 1), SIMD2(0, 1)])
                needles.quad([bend - half, tip - half, tip + half, bend + half], [mid, outer, outer, mid], [tone, bright, bright, tone], [SIMD2(0.52, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0.52, 1)])
            } else {
                needles.quad([root - half, tip - half, tip + half, root + half], [inner, outer, outer, inner], [dark, bright, bright, dark], [SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)])
            }
        }
    }
    let a = twist
    let half = AlpineVector(cos(a), 0, sin(a)) * height * 0.016
    let low = base + lean * height * 0.90, high = base + lean * height
    let n = AlpineVector(0, 1, 0)
    needles.quad([low - half, high - half, high + half, low + half], [n, n, n, n], [habit.shade, habit.shade, habit.shade, habit.shade], [SIMD2(0.55, 0.3), SIMD2(1, 0.3), SIMD2(1, 0.7), SIMD2(0.55, 0.7)])
}

private func addShade(_ mesh: inout AlpineMesh, _ base: AlpineVector, _ habit: PineHabit, _ rng: inout AlpineRandom) {
    let lean = AlpineVector(habit.lean.x, 1, habit.lean.y)
    for tier in 0..<6 {
        let t = Float(tier) / 6
        let foot = base + lean * habit.height * (habit.bare + (0.9 - habit.bare) * t * 0.92)
        let apex = base + lean * habit.height * (tier == 5 ? 0.98 : habit.bare + (0.9 - habit.bare) * min(1, t + 0.30))
        let radius = habit.spread * (pow(1 - t, habit.crown) * 0.86 + 0.05)
        let start = UInt32(mesh.vertices.count)
        mesh.vertices.append(AlpineVertex(apex, AlpineVector(0, 1, 0), .zero))
        for k in 0..<13 {
            let a = Float(k) / 13 * 2 * .pi + t * 4
            let r = radius * (k % 2 == 0 ? 0.92 : 0.46) * (0.6 + 0.6 * rng.value())
            mesh.vertices.append(AlpineVertex(foot + AlpineVector(cos(a) * r, -r * 0.3, sin(a) * r), AlpineVector(0, 1, 0), .zero))
            mesh.indices += [start, start + UInt32((k + 1) % 13) + 1, start + UInt32(k) + 1]
        }
    }
}

private func addTimber(_ mesh: inout AlpineMesh, _ center: AlpineVector, _ angle: Float, _ half: AlpineVector, _ tilt: Float, _ tint: AlpineVector) {
    let u = AlpineVector(cos(angle) * cos(tilt), sin(tilt), sin(angle) * cos(tilt))
    let w = AlpineVector(-sin(angle), 0, cos(angle))
    let v = simd_cross(w, u)
    for (n, a, b) in [(v, u * half.x, w * half.z), (w, v * half.y, u * half.x), (-w, u * half.x, v * half.y), (u, w * half.z, v * half.y), (-u, v * half.y, w * half.z)] {
        let depth = abs(simd_dot(n, u)) > 0.5 ? half.x : abs(simd_dot(n, w)) > 0.5 ? half.z : half.y
        let c = center + n * depth
        let flip = simd_dot(simd_cross(a, b), n) < 0
        let points = flip ? [c - a - b, c - a + b, c + a + b, c + a - b] : [c - a - b, c + a - b, c + a + b, c - a + b]
        mesh.quad(points, [n, n, n, n], [tint, tint, tint, tint], [.zero, .zero, .zero, .zero])
    }
}

private func addStone(_ mesh: inout AlpineMesh, _ center: AlpineVector, _ radius: Float, _ rings: Int, _ rng: inout AlpineRandom, flat: Float = 1) {
    let around = rings * 2 + 1
    let start = UInt32(mesh.vertices.count)
    let seed = rng.value() * 400
    let stretch = AlpineVector(0.8 + rng.value() * 0.55, (0.62 + rng.value() * 0.3) * flat, 0.75 + rng.value() * 0.4)
    let turn = rng.value() * 6
    let tint = AlpineVector(0.150, 0.143, 0.133) * (0.7 + rng.value() * 0.5)
    var points: [AlpineVector] = []
    let cuts = (0..<(rings > 3 ? 11 : 0)).map { _ in
        (simd_normalize(AlpineVector(rng.value() - 0.5, (rng.value() - 0.35) * 0.9, rng.value() - 0.5) + 0.001), 0.52 + 0.3 * rng.value())
    }
    for j in 0...rings {
        for i in 0...around {
            let a = Float(i % around) / Float(around) * 2 * .pi
            let b = Float(j) / Float(rings) * .pi
            let n = AlpineVector(cos(a) * sin(b), cos(b), sin(a) * sin(b))
            let lump = 0.68 + 0.62 * alpineNoise(n.x * 1.5 + n.y * 0.9 + seed, n.z * 1.5 - n.y * 0.7 + seed)
            var reach = lump
            for (face, depth) in cuts {
                let facing = simd_dot(face, n)
                if facing > 0.05 { reach = min(reach, depth / facing) }
            }
            let p = n * reach * stretch
            points.append(AlpineVector(p.x * cos(turn) - p.z * sin(turn), p.y, p.x * sin(turn) + p.z * cos(turn)) * radius)
        }
    }
    if !cuts.isEmpty {
        for j in 0..<rings {
            for i in 0..<around {
                let a = j * (around + 1) + i
                for t in [[a, a + 1, a + around + 1], [a + 1, a + around + 2, a + around + 1]] {
                    let cross = simd_cross(points[t[1]] - points[t[0]], points[t[2]] - points[t[0]])
                    if simd_length(cross) < 1e-7 { continue }
                    let n = simd_normalize(cross), first = UInt32(mesh.vertices.count)
                    for k in t { mesh.vertices.append(AlpineVertex(center + points[k], simd_normalize(n * 1.8 + simd_normalize(points[k])), tint * (0.62 + 0.38 * saturateValley(points[k].y / radius + 0.6)))) }
                    mesh.indices += [first, first + 1, first + 2]
                }
            }
        }
        return
    }
    var normals = [AlpineVector](repeating: .zero, count: points.count)
    let row = around + 1
    for j in 0..<rings {
        for i in 0..<around {
            let a = j * row + i
            for t in [[a, a + 1, a + row], [a + 1, a + row + 1, a + row]] {
                let n = simd_cross(points[t[1]] - points[t[0]], points[t[2]] - points[t[0]])
                for k in t { normals[k] += n }
                mesh.indices += t.map { start + UInt32($0) }
            }
        }
    }
    for j in 0...rings {
        let seam = normals[j * row] + normals[j * row + around]
        normals[j * row] = seam
        normals[j * row + around] = seam
    }
    for i in points.indices {
        let n = simd_length(normals[i]) > 1e-8 ? simd_normalize(normals[i]) : AlpineVector(0, points[i].y < 0 ? -1 : 1, 0)
        mesh.vertices.append(AlpineVertex(center + points[i], n, tint * (points[i].y < 0 ? 0.6 : 1)))
    }
}

private final class MeadowScars {
    static let wide = 480, tall = 600
    let map: MTLTexture?
    private var craters: [SIMD3<Float>] = []

    init() {
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Self.wide, height: Self.tall, mipmapped: false)
        plan.usage = .shaderRead
        map = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: plan)
        paint(0..<Self.wide, 0..<Self.tall)
    }

    func add(_ crater: SIMD3<Float>) {
        craters.append(crater)
        refresh(crater)
        if craters.count > 48 { refresh(craters.removeFirst()) }
    }

    func clear() {
        if craters.isEmpty { return }
        craters = []
        paint(0..<Self.wide, 0..<Self.tall)
    }

    private func refresh(_ c: SIMD3<Float>) {
        func span(_ center: Float, _ count: Int) -> Range<Int> {
            let low = max(0, min(count, Int((center - c.z * 1.2) * 5))), high = max(low, min(count, Int((center + c.z * 1.2) * 5) + 1))
            return low..<high
        }
        paint(span(c.x + 48, Self.wide), span(c.y + 43, Self.tall))
    }

    private func paint(_ columns: Range<Int>, _ rows: Range<Int>) {
        guard let map, !columns.isEmpty, !rows.isEmpty else { return }
        var pixels = [UInt8](repeating: 0, count: columns.count * rows.count)
        for j in craters.isEmpty ? 0..<0 : rows {
            for i in columns {
                let x = (Float(i) + 0.5) / 5 - 48, z = (Float(j) + 0.5) / 5 - 43
                let edge = 1 - (alpineNoise(x * 2.7, z * 2.7) - 0.5) * 0.3
                if craters.contains(where: { hypot(x - $0.x, z - $0.y) < $0.z * edge }) { pixels[(j - rows.lowerBound) * columns.count + i - columns.lowerBound] = 255 }
            }
        }
        pixels.withUnsafeBytes { map.replace(region: MTLRegionMake2D(columns.lowerBound, rows.lowerBound, columns.count, rows.count), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: columns.count) }
    }
}

private let meadowScars = MeadowScars()

func scarMeadow(x: Double, z: Double, radius: Double) {
    guard radius > 0, x.isFinite, z.isFinite, radius.isFinite else { return }
    meadowScars.add(SIMD3(Float(x), Float(z), Float(min(radius, 60))))
}

func resetMeadow() {
    meadowScars.clear()
}

private struct UncheckedAlpineBuffer: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<Float>
}

private let distanceShade = """
#pragma arguments
float hazeDrawn;
#pragma varyings
float2 ridge;
#pragma body
float3 up = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
float away = in.ridge.x, tall = in.ridge.y;
float key = max(0.0, dot(up, normalize(float3(\(LightScale.moonKey.x), \(LightScale.moonKey.y), \(LightScale.moonKey.z)))));
float cap = smoothstep(120.0, 210.0, tall + (up.x + up.z) * 40.0) * smoothstep(0.62, 0.86, up.y);
float wood = smoothstep(0.68, 0.84, up.y) * (1.0 - smoothstep(60.0, 120.0, tall));
float3 body = mix(mix(float3(0.060, 0.066, 0.080), float3(0.026, 0.033, 0.034), wood), float3(0.20, 0.23, 0.29), cap);
float3 lit = body * (0.55 + 1.5 * key);
float thin = exp(-max(0.0, tall - 60.0) / 260.0);
float haze = 1.0 - exp(-away / mix(1500.0, 520.0, thin));
haze = mix(1.0, haze, smoothstep(40.0, 210.0, tall));
haze *= 1.0 - hazeDrawn;
_output.color = float4(mix(lit, scn_frame.fogColor.rgb, haze), 1.0);
"""

private let distanceForm = """
#pragma varyings
float2 ridge;
#pragma body
out.ridge = _geometry.texcoords[0];
"""

private func makeDistance() -> SCNNode {
    let wide = 171, tall = 192, count = wide * tall
    guard let packed = Data(base64Encoded: distanceRecord), let raw = try? (packed as NSData).decompressed(using: .lzma) as Data, raw.count == count * 2 else { return SCNNode() }
    let bytes = [UInt8](raw)
    func height(_ i: Int, _ j: Int) -> Float { let k = j * wide + i; return Float(Int(bytes[k]) | Int(bytes[count + k]) << 8) / 8 - 100 }
    var mesh = AlpineMesh()
    var span = [Float](repeating: 0, count: count)
    for j in 0..<tall {
        for i in 0..<wide {
            let x = Float(i * 18 + 6) - 1536, z = Float(j * 18 + 6) - 1752, h = height(i, j)
            let n = max(abs(x) / 240, abs(z + 22.5) / 268)
            let near = n > 1 ? (1 + 1.05 * (1 - exp(-(n - 1) / 1.05))) / n : 1
            let l = max(0, i - 1), r = min(wide - 1, i + 1), t = max(0, j - 1), b = min(tall - 1, j + 1)
            let normal = simd_normalize(AlpineVector(height(l, j) - height(r, j), 36, height(i, t) - height(i, b)))
            span[j * wide + i] = n
            mesh.vertices.append(AlpineVertex(AlpineVector(x * near, 20 + (h - 20) * near - (n < 1 ? 14 : 0), (z + 22.5) * near - 22.5), normal, .one, SIMD2(hypot(x, z), h)))
            if i > 0 && j > 0 {
                let k = j * wide + i, w = wide
                if max(span[k], span[k - 1], span[k - w], span[k - w - 1]) < 0.96 { continue }
                mesh.indices += [UInt32(k - w - 1), UInt32(k - 1), UInt32(k), UInt32(k - w - 1), UInt32(k), UInt32(k - w)]
            }
        }
    }
    let material = SCNMaterial()
    material.lightingModel = .constant
    material.shaderModifiers = [.geometry: distanceForm, .fragment: distanceShade]
    material.setValue(NSNumber(value: Float(0)), forKey: "hazeDrawn")
    return mesh.node("Far ranges", material, shadows: false)
}

func makeValley() -> SCNNode {
    let root = SCNNode()
    root.name = "The Windward Vale"
    let detail = alpineDetail()
    var rng = AlpineRandom()
    let xs = AlpineGrid.columns, zs = AlpineGrid.rows
    let width = xs.count
    var heights = [Float](repeating: 0, count: width * zs.count)
    heights.withUnsafeMutableBufferPointer { buffer in
        let cells = UncheckedAlpineBuffer(pointer: buffer.baseAddress!)
        DispatchQueue.concurrentPerform(iterations: zs.count) { j in
            for i in 0..<width { cells.pointer[j * width + i] = alpineGround(xs[i], zs[j]) }
        }
    }
    var ground = AlpineMesh()
    ground.vertices.reserveCapacity(heights.count)
    ground.indices.reserveCapacity(heights.count * 6)
    let columns = width - 2
    for j in 1..<(zs.count - 1) {
        for i in 1..<(width - 1) {
            let k = j * width + i
            let dx = (heights[k + 1] - heights[k - 1]) / (xs[i + 1] - xs[i - 1])
            let dz = (heights[k + width] - heights[k - width]) / (zs[j + 1] - zs[j - 1])
            let n = UInt32(ground.vertices.count)
            let slope = hypot(dx, dz)
            var place = AlpineVector(xs[i], heights[k], zs[j])
            if i == 1 || j == 1 || i == width - 2 || j == zs.count - 2 { place.y -= 30 }
            let bold = alpineStep(1.0, 1.9, slope) * alpineStep(4, 9, max(abs(place.x) - 47, -45 - place.z, place.z - 76))
            if bold > 0 {
                let bed = place.y * 0.987 + place.x * 0.133 - place.z * 0.084
                let push = (alpineNoise(bed * 0.62, (place.x + place.z) * 0.07) - 0.5) * 1.5 + (alpineNoise(bed * 1.7 + 40, (place.x - place.z) * 0.16) - 0.5) * 0.7
                place.x -= dx / slope * push * bold
                place.z -= dz / slope * push * bold
            }
            let cover = alpineCover(xs[i], zs[j])
            if cover > 0.4 { place.y -= 1.1 * alpineStep(0.45, 0.62, cover) * alpineStep(0.8, 2.6, max(abs(xs[i]) - 46.2, -44.2 - zs[j])) }
            ground.vertices.append(AlpineVertex(place, simd_normalize(AlpineVector(-dx, 1, -dz)), .one))
            let level = xs[i - 1] >= -46 && xs[i] <= 46 && zs[j - 1] >= (siteGround ? 0 : -44) && zs[j] <= 75
            let buried = min(cover, alpineCover(xs[i - 1], zs[j - 1]), alpineCover(xs[i - 1], zs[j]), alpineCover(xs[i], zs[j - 1])) > 0.68 && max(min(abs(xs[i]), abs(xs[i - 1])) - 46.2, -44.2 - zs[j]) > 3
            if j > 1 && i > 1 && !level && !buried {
                let prev = n - UInt32(columns)
                ground.indices += [prev - 1, n - 1, n, prev - 1, n, prev]
            }
        }
    }
    let field = AlpineField.shared
    let up = AlpineVector(0, 1, 0)
    let corners = [AlpineVector(-46.02, 0, siteGround ? -0.02 : -44.02), AlpineVector(-46.02, 0, 3), AlpineVector(46.02, 0, 3), AlpineVector(46.02, 0, siteGround ? -0.02 : -44.02)]
    ground.quad(corners, [up, up, up, up], [.one, .one, .one, .one], [.zero, .zero, .zero, .zero])
    let first = UInt32(ground.vertices.count), across = 185, down = 145
    for j in 0..<down {
        for i in 0..<across {
            let x = i == 0 ? -46.02 : i == across - 1 ? 46.02 : Float(i) * 0.5 - 46, z = j == down - 1 ? 75.02 : Float(j) * 0.5 + 3
            let n = AlpineVector(alpineRise(x - 0.4, z) - alpineRise(x + 0.4, z), 0.8, alpineRise(x, z - 0.4) - alpineRise(x, z + 0.4))
            let edge = i == 0 || j == 0 || i == across - 1 || j == down - 1
            ground.vertices.append(AlpineVertex(AlpineVector(x, edge ? 0 : field.level(x, z), z), simd_normalize(n), .one))
            if i > 0 && j > 0 {
                let k = first + UInt32(j * across + i), w = UInt32(across)
                ground.indices += [k - w - 1, k - 1, k, k - w - 1, k, k - w]
            }
        }
    }
    let scanned = terrainScans.allSatisfy { Scans.shared.has($0) }
    let passes = alpineMaterial(nil, [.surface: terrainSurface(scanned), .geometry: terrainGeometry], detail: detail, maps: field.maps.merging(AlpineLand.shared.maps()) { a, _ in a }, lighting: .physicallyBased)
    if let glow = CampGlow.map { passes.setValue(SCNMaterialProperty(contents: glow), forKey: "campLight") }
    if scanned { Scans.shared.bind(passes, terrainScans) }
    root.addChildNode(ground.node("Alpine passes", passes, shadows: false))
    root.addChildNode(makeDistance())

    var needles = AlpineChunks()
    var wood = AlpineChunks()
    var shades = AlpineChunks()
    var planted: [SIMD2<Int32>: Float] = [:]
    for _ in 0..<44000 {
        let x = rng.value() * 330 - 165
        let z = rng.value() * 270 - 172
        let d = max(abs(x) - 47, -45 - z)
        if d < 1.2 || d > 118 || alpineBuilt(x, z) { continue }
        let h = alpineGround(x, z)
        let slope = simd_length(SIMD2(alpineGround(x + 0.8, z) - h, alpineGround(x, z + 0.8) - h)) / 0.8
        let grove = alpineNoise(x * 0.052 + 40, z * 0.052)
        let climb = alpineClimb(x, z, h)
        if rng.value() > alpineCanopy(x, z, h, slope) { continue }
        let age = rng.value()
        let stunt = 1 - 0.62 * alpineStep(20, 46, climb)
        var height = (age < 0.24 ? 1.1 + 5.5 * age : 3.0 + 6.2 * pow((age - 0.24) / 0.76, 1.3)) * stunt * (0.8 + 0.4 * grove)
        height = min(height, 2.6 + d * 0.5)
        let cell = SIMD2(Int32(floor(x / 1.7)), Int32(floor(z / 1.7)))
        var crowded = false
        for j in -1...1 {
            for i in -1...1 {
                if let other = planted[cell &+ SIMD2(Int32(i), Int32(j))], (i == 0 && j == 0) || (other > 6 && height > 5.6) { crowded = true }
            }
        }
        if crowded { continue }
        planted[cell] = height
        let near = d < 15
        let base = AlpineVector(x, h - 0.12, z)
        let heading = rng.value() * 2 * .pi, tilt = 0.015 + 0.11 * pow(rng.value(), 3)
        let lean = SIMD2(cos(heading), sin(heading)) * tilt
        if rng.value() < 0.055 + 0.10 * alpineStep(26, 44, climb) && height > 2.5 {
            wood.edit(x, z) { addSnag(&$0, base, height, lean * 1.7, &rng) }
            continue
        }
        let form = rng.value(), hue = rng.value(), sick = rng.value()
        var shade = (AlpineVector(0.040, 0.066, 0.034) * (1 - hue) + AlpineVector(0.068, 0.078, 0.030) * hue) * (1.0 + 0.75 * rng.value())
        if sick < 0.05 { shade = AlpineVector(0.125, 0.078, 0.036) * (0.7 + 0.5 * rng.value()) }
        let exposed = alpineStep(22, 44, climb)
        let habit = PineHabit(height: height, spread: height * (form < 0.3 ? 0.115 + 0.05 * rng.value() : form < 0.78 ? 0.18 + 0.06 * rng.value() : 0.26 + 0.07 * rng.value()), lean: lean, bare: height < 3 ? 0.03 : 0.05 + 0.34 * pow(rng.value(), 2.2) * (1 - exposed), gaps: sick < 0.05 ? 0.5 : 0.04 + 0.34 * pow(rng.value(), 2), crown: 0.55 + 0.75 * rng.value(), wind: SIMD2(0.32, 0.10) * exposed + SIMD2(rng.value() - 0.5, rng.value() - 0.5) * 0.35, shade: shade)
        needles.edit(x, z) { leaves in
            wood.edit(x, z) { addPine(&leaves, &$0, base, habit, near, &rng) }
        }
        if hypot(x, z - 6) < 72 { shades.edit(x, z) { addShade(&$0, base, habit, &rng) } }
    }
    needles.attach(root, "Fir boughs", alpineMaterial(alpineBough(), [.surface: foliageSurface, .geometry: boughGeometry], twoSided: true), shadows: false)
    let veil = SCNMaterial()
    veil.lightingModel = .constant
    veil.colorBufferWriteMask = []
    veil.writesToDepthBuffer = false
    shades.attach(root, "Fir shade", veil, shadows: true)

    for _ in 0..<3600 {
        let x = rng.value() * 190 - 95
        let z = rng.value() * 164 - 100
        let d = max(abs(x) - 47, -45 - z)
        if d < 1 || alpineBuilt(x, z) { continue }
        if rng.value() > 0.12 + AlpineLand.shared.mark(x, z).y * 1.3 { continue }
        let r = 0.22 + 1.25 * pow(rng.value(), 4)
        let h = alpineGround(x, z)
        let fall = max(abs(alpineGround(x + 1, z) - h), abs(alpineGround(x, z + 1) - h))
        if fall > 0.6 { continue }
        let p = AlpineVector(x, h - r * (0.12 + fall * 0.35), z)
        wood.edit(x, z) { addStone(&$0, p, r, r > 0.8 ? 6 : 4, &rng) }
    }
    for rock in alpineOutcrops {
        for k in 0..<9 {
            let a = rng.value() * 2 * .pi, away = k == 0 ? 0 : rock.z * (0.35 + 0.9 * rng.value())
            let r = k == 0 ? rock.z * 0.72 : rock.z * (0.10 + 0.36 * rng.value() * rng.value())
            let x = rock.x + cos(a) * away * 0.9, z = rock.y + sin(a) * away * 1.25
            wood.edit(x, z) { addStone(&$0, AlpineVector(x, alpineRise(x, z) - r * 0.12, z), r, r > 0.6 ? 8 : 5, &rng, flat: 0.72) }
        }
    }
    wood.attach(root, "Trunks and boulders", alpineMaterial(nil, [.surface: stoneSurface], detail: detail, lighting: .physicallyBased), shadows: true)

    var pebbles = AlpineChunks()
    for _ in 0..<5200 {
        let x = rng.value() * 92 - 46
        let z = rng.value() * 116 - 42
        if outerBent ? outerFoot(x, z, 1.3) : abs(z) < 3.2 { continue }
        let soil = field.at(x, z)
        if soil.y > 0.47 || rng.value() > 0.06 + soil.x * (1 - soil.x) * 3.4 { continue }
        let r = 0.03 + 0.13 * pow(rng.value(), 3.4)
        pebbles.edit(x, z) { addStone(&$0, AlpineVector(x, alpineRise(x, z) - r * 0.1, z), r, 3, &rng, flat: 0.8) }
    }
    for k in 0..<300 {
        let lane = Float(k % 3 - 1) * 30
        let z = k % 5 < 2 ? 4.2 + rng.value() * 8 : 8 + rng.value() * 60
        let x = lane + (rng.value() - 0.5) * (rng.value() < 0.5 ? 7 : 27)
        let angle = rng.value() * 2 * .pi
        let tint = AlpineVector(0.105, 0.078, 0.052) * (0.6 + 0.8 * rng.value())
        let half = rng.value() < 0.45 ? AlpineVector(0.22 + 0.4 * rng.value(), 0.014, 0.05 + 0.04 * rng.value()) : AlpineVector(0.18 + 0.42 * rng.value(), 0.014, 0.014)
        pebbles.edit(x, z) { addTimber(&$0, AlpineVector(x, alpineRise(x, z) + 0.016, z), angle, half, (rng.value() - 0.5) * 0.08, tint) }
    }
    pebbles.attach(root, "Field stones", alpineMaterial(nil, [.surface: stoneSurface], detail: detail, lighting: .physicallyBased), shadows: false)

    var turf = AlpineChunks()
    for _ in 0..<64000 {
        let x = rng.value() * 94 - 47
        let z = rng.value() * 118 - 42
        if outerBent ? outerFoot(x, z, 1.9) || Site.inside(Site.Spot(Double(x), Double(z))) && rng.value() < 0.75 : z < 3.6 && (z > -4.4 || rng.value() < 0.75) { continue }
        let soil = field.at(x, z)
        let patch = alpineNoise(x * 0.31, z * 0.27)
        if soil.x > 0.25 + 0.4 * rng.value() || soil.y > 0.46 || !outerBent && abs(z) < 4.2 { continue }
        if rng.value() > 0.10 + 0.42 * patch * soil.z + soil.w * 0.75 + alpineStep(0.08, 0.25, soil.x) * 0.45 * alpineStep(0.35, 0.6, alpineNoise(x * 0.9, z * 0.9)) { continue }
        let size = (0.10 + 0.13 * rng.value()) * (0.7 + 0.6 * patch) * (1 + soil.w * 0.95)
        let dry = saturateValley(1.25 - soil.z * 1.35 + (rng.value() - 0.5) * 0.5)
        let tint = (AlpineVector(0.048, 0.053, 0.027) * (1 - dry) + AlpineVector(0.124, 0.102, 0.062) * dry) * (0.85 + 0.45 * rng.value())
        let turn = rng.value() * 2 - 1
        let p = AlpineVector(x, field.level(x, z) - 0.02, z), form = AlpineVector(size * 1.25, turn, 0)
        turf.edit(x, z) { $0.quad([p, p, p, p], [form, form, form, form], [tint * 0.95, tint * 0.95, tint * 1.9, tint * 1.9], [SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]) }
    }
    for _ in 0..<26000 {
        let x = rng.value() * 156 - 78, z = rng.value() * 104 + 4
        let d = max(abs(x) - 46.5, z - 75.5)
        if d < 0 || d > 30 || rng.value() < d / 34 || alpineBuilt(x, z) { continue }
        let h = alpineGround(x, z), slope = hypot(alpineGround(x + 0.5, z) - h, alpineGround(x, z + 0.5) - h) * 2
        let mark = AlpineLand.shared.mark(x, z)
        if slope > 0.75 || mark.x > 0.2 || mark.z > 0.58 || rng.value() < mark.y * 0.8 + slope * 0.4 { continue }
        if rng.value() > 0.25 + 0.75 * alpineStep(0.4, 0.7, alpineNoise(x * 0.5, z * 0.5)) { continue }
        let size = 0.13 + 0.20 * rng.value(), dry = saturateValley(1.0 - mark.z * 1.4 + (rng.value() - 0.5) * 0.7)
        let tint = (AlpineVector(0.048, 0.053, 0.027) * (1 - dry) + AlpineVector(0.124, 0.102, 0.062) * dry) * (0.8 + 0.45 * rng.value())
        let p = AlpineVector(x, h - 0.03, z), form = AlpineVector(size * 1.25, rng.value() * 2 - 1, 0)
        turf.edit(x, z) { $0.quad([p, p, p, p], [form, form, form, form], [tint * 0.95, tint * 0.95, tint * 1.9, tint * 1.9], [SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]) }
    }
    turf.attach(root, "Meadow grass", alpineMaterial(alpineTuft(), [.surface: foliageSurface, .geometry: grassGeometry], maps: meadowScars.map.map { ["craterMap": $0] } ?? [:], twoSided: true), shadows: false)
    return root
}

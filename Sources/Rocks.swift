import Metal
import SceneKit
import simd

private typealias RockVector = SIMD3<Float>

private struct RockRandom {
    var seed: UInt64
    init(_ seed: UInt64) { self.seed = seed &* 0x9E3779B97F4A7C15 &+ 0x632BE59BD9B4E019 }
    mutating func value() -> Float {
        seed = seed &+ 0x9E3779B97F4A7C15
        var v = seed
        v = (v ^ (v >> 30)) &* 0xBF58476D1CE4E5B9
        v = (v ^ (v >> 27)) &* 0x94D049BB133111EB
        return Float((v ^ (v >> 31)) >> 40) / 16777216
    }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * value() }
}

private func rockStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private enum RockLand {
    static let bedding = simd_normalize(SIMD3<Float>(0.133, 0.987, -0.084))

    static func noise(_ x: Float, _ z: Float) -> Float {
        let fx = floor(x), fz = floor(z)
        let i = Int32(fx), j = Int32(fz)
        func hash(_ a: Int32, _ b: Int32) -> Float {
            var v = UInt32(bitPattern: a &* 73856093 ^ b &* 19349663)
            v = (v ^ (v >> 15)) &* 0x2c1b3c6d
            v = (v ^ (v >> 12)) &* 0x297a2d39
            return Float((v ^ (v >> 15)) >> 8) / 16777216
        }
        let u = x - fx, v = z - fz
        let s = u * u * (3 - 2 * u), t = v * v * (3 - 2 * v)
        let a = hash(i, j) + (hash(i + 1, j) - hash(i, j)) * s
        let b = hash(i, j + 1) + (hash(i + 1, j + 1) - hash(i, j + 1)) * s
        return a + (b - a) * t
    }
}

private struct RockVertex {
    var position: SIMD4<Int16>
    var normal: SIMD4<Int8>
    var uv: SIMD2<UInt16>
    var slot: SIMD4<Float16>
}

private struct RockLevel {
    var error: Float
    var vertices: [RockVertex]
    var indices: [UInt32]
}

private struct RockShape {
    var kind: Int
    var levels: [RockLevel]
    var box: RockVector
}

private enum RockLibrary {
    static let scale: Float = 32767.0 / 25000.0

    static func shapes() -> [RockShape]? {
        guard let folder = Scans.shared.folder, let data = try? Data(contentsOf: folder.appendingPathComponent("rocks.mesh")), data.count > 8, data.prefix(4).elementsEqual("VRK1".utf8) else { return nil }
        return data.withUnsafeBytes { raw -> [RockShape]? in
            func word(_ at: Int) -> Int { Int(raw.loadUnaligned(fromByteOffset: at, as: UInt32.self)) }
            func real(_ at: Int) -> Float { raw.loadUnaligned(fromByteOffset: at, as: Float.self) }
            let count = word(4)
            guard (1...256).contains(count), data.count > 8 + count * 56 else { return nil }
            var at = 8 + count * 56, shapes: [RockShape] = []
            for s in 0..<count {
                let head = 8 + s * 56
                var levels: [RockLevel] = [], box = RockVector.zero
                for l in 0..<4 {
                    let e = real(head + 8 + l * 12), nv = word(head + 12 + l * 12), ni = word(head + 16 + l * 12)
                    guard nv < 65536, ni < 1 << 20, at + nv * 16 + ni * 2 <= data.count else { return nil }
                    let vertices = (0..<nv).map { k -> RockVertex in
                        let p = at + k * 16
                        return RockVertex(position: raw.loadUnaligned(fromByteOffset: p, as: SIMD4<Int16>.self), normal: raw.loadUnaligned(fromByteOffset: p + 8, as: SIMD4<Int8>.self), uv: raw.loadUnaligned(fromByteOffset: p + 12, as: SIMD2<UInt16>.self), slot: .zero)
                    }
                    at += nv * 16
                    let indices = (0..<ni).map { UInt32(raw.loadUnaligned(fromByteOffset: at + $0 * 2, as: UInt16.self)) }
                    at += (ni * 2 + 3) & ~3
                    if l == 0 { for v in vertices { box = simd_max(box, simd_abs(RockVector(Float(v.position.x), Float(v.position.y), Float(v.position.z)) / 25000)) } }
                    levels.append(RockLevel(error: e, vertices: vertices, indices: indices))
                }
                shapes.append(RockShape(kind: word(head), levels: levels, box: box))
            }
            return shapes
        }
    }

    static func atlas() -> MTLTexture? {
        guard let device = Scans.shared.device, let folder = Scans.shared.folder, let data = try? Data(contentsOf: folder.appendingPathComponent("rocks-atlas.ktx"), options: .alwaysMapped), data.count > 64 else { return nil }
        func word(_ at: Int) -> Int { data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: at, as: UInt32.self)) } }
        let kind = word(28), wide = word(36), tall = word(40), levels = word(56)
        guard word(12) == 0x04030201, kind == 0x93B2, (1...8192).contains(wide), (1...8192).contains(tall), (1...14).contains(levels) else { return nil }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .astc_5x5_ldr, width: wide, height: tall, mipmapped: levels > 1)
        plan.mipmapLevelCount = min(levels, 7)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: plan) else { return nil }
        texture.label = "rock atlas"
        var at = 64 + word(60)
        for level in 0..<plan.mipmapLevelCount {
            guard at + 4 <= data.count else { return nil }
            let size = word(at), w = max(1, wide >> level), h = max(1, tall >> level), row = (w + 4) / 5 * 16
            at += 4
            guard size == row * ((h + 4) / 5), at + size <= data.count else { return nil }
            data.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: level, withBytes: $0.baseAddress! + at, bytesPerRow: row) }
            at += (size + 3) & ~3
        }
        return texture
    }
}

private struct RockItem {
    var place: RockVector
    var size: Float
    var turn: simd_quatf
    var ground: RockVector
    var level: Float
    var stretch: SIMD2<Float>
    var wet: Float
    var moss: Float
    var fresh: Float
    var seed: Float
    var sink: Float = -1
}

private enum RockClass: Int, CaseIterable { case crag, block, stone, round, debris }

private final class RockStream {
    let slots: Int
    let boxes: [RockVector]
    let errors: [Float]
    let triangles: [Int]
    let sources: [[SCNGeometrySource]]
    let buffers: [[MTLBuffer]]
    let starts: [Int]
    let wide: [Int]
    let hulls: [[RockVector]]
    let rims: [[RockVector]]
    let bytes: Int

    init?(_ device: MTLDevice, _ shapes: [RockShape], laps: Int) {
        guard let depth = shapes.map(\.levels.count).min(), depth > 0 else { return nil }
        slots = shapes.count * laps
        boxes = shapes.map(\.box)
        let turns = min(shapes.count, 6), shapeCount = shapes.count
        starts = (0..<turns).map { $0 * shapeCount / turns }
        func spot(_ v: RockVertex) -> RockVector { RockVector(Float(v.position.x), Float(v.position.y), Float(v.position.z)) / 25000 }
        hulls = shapes.map { $0.levels.last!.vertices.map(spot) }
        rims = shapes.map { shape -> [RockVector] in
            guard shape.kind == RockClass.crag.rawValue, let last = shape.levels.last else { return [] }
            var ids: [SIMD4<Int16>: Int] = [:], edges: [SIMD2<Int>: Int] = [:], points: [RockVector] = []
            let key = last.vertices.map { v -> Int in
                if let k = ids[v.position] { return k }
                ids[v.position] = points.count
                points.append(spot(v))
                return points.count - 1
            }
            for t in stride(from: 0, to: last.indices.count, by: 3) {
                for e in 0..<3 {
                    let a = key[Int(last.indices[t + e])], b = key[Int(last.indices[t + (e + 1) % 3])]
                    edges[SIMD2(min(a, b), max(a, b)), default: 0] += 1
                }
            }
            return Set(edges.filter { $0.value == 1 }.keys.flatMap { [$0.x, $0.y] }).sorted().map { points[$0] }
        }
        var errors: [Float] = [], triangles: [Int] = [], sources: [[SCNGeometrySource]] = [], buffers: [[MTLBuffer]] = [], wide: [Int] = [], bytes = 0
        for l in 0..<depth {
            let width = shapes.map { $0.levels[l].indices.count }.max()!
            var vertices: [RockVertex] = [], indices: [UInt32] = []
            for lap in 0..<laps {
                for (s, shape) in shapes.enumerated() {
                    let level = shape.levels[l], base = UInt32(vertices.count), slot = Float16(lap * shapes.count + s)
                    for var v in level.vertices { v.slot.x = slot; vertices.append(v) }
                    indices += level.indices.map { $0 + base }
                    indices += [UInt32](repeating: base, count: width - level.indices.count)
                }
            }
            let stride = MemoryLayout<RockVertex>.stride
            guard let points = device.makeBuffer(bytes: vertices, length: vertices.count * stride, options: .storageModeShared), vertices.count < 1 << 32 else { return nil }
            let short = vertices.count < 65536
            var orders: [MTLBuffer] = []
            for start in starts {
                let part = indices[(start * width)...]
                let made = short ? device.makeBuffer(bytes: part.map { UInt16($0) }, length: part.count * 2, options: .storageModeShared) : device.makeBuffer(bytes: Array(part), length: part.count * 4, options: .storageModeShared)
                guard let made else { return nil }
                orders.append(made)
                bytes += made.length
            }
            func source(_ semantic: SCNGeometrySource.Semantic, _ format: MTLVertexFormat, _ offset: Int) -> SCNGeometrySource {
                SCNGeometrySource(buffer: points, vertexFormat: format, semantic: semantic, vertexCount: vertices.count, dataOffset: offset, dataStride: stride)
            }
            sources.append([source(.vertex, .short4Normalized, 0), source(.normal, .char4Normalized, 8), source(.texcoord, .ushort2Normalized, 12), source(.color, .half4, 16)])
            buffers.append(orders)
            wide.append(short ? 2 : 4)
            triangles.append(width / 3)
            errors.append(shapes.map { $0.levels[l].error }.reduce(0, +) / Float(shapes.count))
            bytes += points.length
        }
        self.errors = errors
        self.triangles = triangles
        self.sources = sources
        self.buffers = buffers
        self.wide = wide
        self.bytes = bytes
    }

    func reach(_ shape: Int, _ i: RockItem) -> SIMD2<Float> {
        let n = i.turn.inverse.act(i.ground) * RockVector(i.stretch.x, 1, i.stretch.y) * i.size
        var low = Float.infinity, high = -low
        for p in hulls[shape] {
            let d = simd_dot(p, n)
            low = min(low, d)
            high = max(high, d)
        }
        return SIMD2(low, high)
    }

    func mesh(_ level: Int, _ first: Int, _ count: Int, _ material: SCNMaterial) -> SCNGeometry {
        let element = SCNGeometryElement(buffer: buffers[level][starts.firstIndex(of: first) ?? 0], primitiveType: .triangles, primitiveCount: (slots - first) * triangles[level], bytesPerIndex: wide[level])
        element.primitiveRange = NSRange(location: 0, length: count * triangles[level])
        let mesh = SCNGeometry(sources: sources[level], elements: [element])
        mesh.materials = [material]
        return mesh
    }
}

private struct RockGrid {
    static let low = SIMD2<Float>(-152, -172), wide = 305, tall = 270
    var cells: [GroundSurvey]
    var open: [Float]
    var trail: [Float]

    func at(_ x: Float, _ z: Float) -> Int {
        min(Self.wide - 1, max(0, Int(x - Self.low.x + 0.5))) + min(Self.tall - 1, max(0, Int(z - Self.low.y + 0.5))) * Self.wide
    }
}

private struct RockCells<T>: @unchecked Sendable { let pointer: UnsafeMutablePointer<T> }

struct RockContact {
    enum Kind: Int { case outcrop, block, stone, wood }
    var at: SIMD3<Float>
    var normal: SIMD3<Float>
    var radius: Float
    var half: SIMD2<Float>
    var turn: Float
    var depth: Float
    var kind: Kind
}

struct RockSettings {
    var quality: Double = 1
    var ground: @Sendable (Float, Float) -> GroundSurvey = { surveyGround($0, $1) }
    var blocked: @Sendable (Float, Float) -> Float = { rockBlocked($0, $1) }
}

func rockBlocked(_ x: Float, _ z: Float) -> Float {
    let p = Site.Spot(Double(x), Double(z))
    if Site.inside(p) { return 1 }
    var most: Float = 0
    for wall in Site.walls { most = max(most, 1 - rockStep(0.6, 1.6, Float(wall.gap(p) - wall.thickness / 2))) }
    for gate in Site.gates { most = max(most, 1 - rockStep(Float(gate.width), Float(gate.width) + 3, hypot(x - Float(gate.at.x), z - Float(gate.at.z)))) }
    return most
}

func rockTrail(_ x: Float, _ z: Float) -> Float {
    let p = Site.Spot(Double(x), Double(z))
    var best: Float = 0
    for path in Site.paths where path.gate == nil {
        let a = Site.zones[path.from], b = Site.zones[path.to]
        if a.inside && b.inside { continue }
        let half = Float(min(path.width, 10)) * 0.5
        best = max(best, 1 - rockStep(half * 0.75, half * 0.75 + 2, Float(Site.distance(p, a.at, b.at))))
    }
    return best
}

final class Rocks {
    static private(set) weak var current: Rocks?
    static let pitch = 256

    let root = SCNNode()
    private(set) var bytes = 0
    private(set) var counts: [String: Int] = [:]
    private(set) var contacts: [RockContact] = []
    private var streams: [RockClass: RockStream] = [:]
    private var materials: [RockClass: SCNMaterial] = [:]
    private var items: [SIMD4<Float>] = []
    private var pending: [(kind: RockClass, first: Int, base: Int, count: Int, low: RockVector, high: RockVector, size: Float)] = []
    private var table: MTLTexture?
    private let settings: RockSettings
    private var strikes: [(node: SCNNode, kind: RockClass, first: Int, base: Int, count: Int)] = []
    private var turn = 0
    private var level = -1.0
    private static let shots = 24
    #if ROCKS_LAB
    private(set) var lab: [(String, SIMD3<Float>, SIMD3<Float>, Float, Float)] = []
    #endif

    var quality: Double {
        didSet { tune() }
    }

    init(_ settings: RockSettings = RockSettings()) {
        self.settings = settings
        quality = settings.quality
        root.name = "Rocks"
        Rocks.current = self
        guard let device = Scans.shared.device, let shapes = RockLibrary.shapes(), let atlas = RockLibrary.atlas(), Scans.shared.has(.cliff, .moss, .oak, .cloth) else { return }
        let laps: [RockClass: Int] = [.crag: 2, .block: 2, .stone: 10, .round: 14]
        for kind in [RockClass.crag, .block, .stone, .round] {
            streams[kind] = RockStream(device, shapes.filter { $0.kind == kind.rawValue }, laps: laps[kind]!)
        }
        streams[.debris] = RockStream(device, RockDebris.shapes(), laps: 4)
        guard streams.count == RockClass.allCases.count else { return }
        build()
        table = Rocks.write(device, items)
        guard let table else { return }
        dress(atlas, table)
        attach()
        bytes = streams.values.reduce(0) { $0 + $1.bytes } + atlas.allocatedSize + table.allocatedSize
        tune()
        items = []
        pending = []
    }

    private static func write(_ device: MTLDevice, _ items: [SIMD4<Float>]) -> MTLTexture? {
        let rows = max(1, (items.count + pitch * 4 - 1) / (pitch * 4))
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: pitch * 4, height: rows, mipmapped: false)
        plan.usage = .shaderRead
        plan.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: plan) else { return nil }
        texture.label = "rock places"
        let full = items + [SIMD4<Float>](repeating: .zero, count: rows * pitch * 4 - items.count)
        full.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, pitch * 4, rows), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: pitch * 64) }
        return texture
    }

    private func texels(_ i: RockItem) -> [SIMD4<Float>] {
        let q = i.turn.vector
        return [SIMD4(i.place, i.size), q, SIMD4(i.ground.x, i.ground.z, i.level, i.stretch.x), SIMD4(i.wet + floor(i.moss * 63) * 2, i.fresh, i.seed, i.stretch.y)]
    }

    private func add(_ kind: RockClass, _ list: [RockItem], cell: Float, _ rng: inout RockRandom, settle: ((RockItem, [RockVector]) -> Float)? = nil) {
        guard let stream = streams[kind] else { return }
        counts["\(kind)", default: 0] += list.count
        var cells: [SIMD2<Int32>: [RockItem]] = [:]
        for i in list { cells[SIMD2(Int32(floor(i.place.x / cell)), Int32(floor(i.place.z / cell))), default: []].append(i) }
        for key in cells.keys.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            let all = cells[key]!.sorted { $0.size > $1.size }
            let shapes = stream.boxes.count
            for part in stride(from: 0, to: all.count, by: stream.slots - shapes) {
                var some = Array(all[part..<min(all.count, part + stream.slots - shapes)])
                let first = stream.starts[Int(rng.value() * Float(stream.starts.count)) % stream.starts.count]
                var low = RockVector(repeating: .infinity), high = -low, most: Float = 0
                for k in some.indices where some[k].sink >= 0 {
                    let i = some[k], shape = (first + k) % shapes
                    let e = stream.reach(shape, i)
                    if kind == .crag, let settle {
                        some[k].place.y = settle(i, stream.rims[shape])
                    } else {
                        some[k].place = RockVector(i.place.x, i.level, i.place.z) + i.ground * (-e.x - i.sink * (e.y - e.x))
                    }
                }
                for (k, i) in some.enumerated() where i.size > 0.12 {
                    let box = stream.boxes[(first + k) % shapes] * i.size * RockVector(i.stretch.x, 1, i.stretch.y), side = i.turn.act(RockVector(1, 0, 0))
                    contacts.append(RockContact(at: RockVector(i.place.x, i.level, i.place.z), normal: i.ground, radius: (box.x + box.z) / 2, half: SIMD2(box.x, box.z), turn: atan2(-side.z, side.x), depth: max(0, i.sink) * box.y * 2, kind: kind == .crag ? .outcrop : kind == .block ? .block : kind == .debris ? .wood : .stone))
                }
                for (k, i) in some.enumerated() {
                    let r = simd_length(stream.boxes[(first + k) % shapes]) * i.size * max(1, i.stretch.x, i.stretch.y)
                    low = simd_min(low, i.place - r)
                    high = simd_max(high, i.place + r)
                    most = max(most, r)
                }
                pending.append((kind, first, items.count / 4, some.count, low, high, most))
                for i in some { items += texels(i) }
            }
        }
    }

    private func node(_ kind: RockClass, _ first: Int, _ base: Int, _ low: RockVector, _ high: RockVector) -> SCNNode {
        let node = SCNNode()
        node.name = "Rocks \(kind)"
        seat(node, first, base, low, high)
        return node
    }

    private func seat(_ node: SCNNode, _ first: Int, _ base: Int, _ low: RockVector, _ high: RockVector) {
        let half = (high - low) / 2, wide = hypot(half.x, half.z)
        node.simdPosition = (low + high) / 2
        node.simdOrientation = simd_quatf(angle: Float(Double(base - first + 4096) * 2 * Double.pi / 65536), axis: RockVector(0, 1, 0))
        node.boundingBox = (SCNVector3(-wide, -half.y, -wide), SCNVector3(wide, half.y, wide))
    }

    private func shape(_ node: SCNNode, _ kind: RockClass, _ first: Int, _ count: Int, _ size: Float) {
        guard let stream = streams[kind], let material = materials[kind] else { return }
        let box = node.boundingBox
        let reach = Float(hypot(hypot(box.max.x - box.min.x, box.max.y - box.min.y), box.max.z - box.min.z)) / 2
        func mesh(_ l: Int) -> SCNGeometry {
            let g = stream.mesh(l, first, count, material)
            g.boundingBox = box
            return g
        }
        let bias = Float(0.55 + 0.45 * max(0, min(1, quality)))
        #if ROCKS_LAB
        if let force = ProcessInfo.processInfo.environment["ROCKS_LEVEL"].flatMap({ Int($0) }) { node.geometry = mesh(min(force, stream.errors.count - 1)); return }
        #endif
        let main = mesh(0)
        var levels: [SCNLevelOfDetail] = []
        for l in 1..<max(1, stream.errors.count) { levels.append(SCNLevelOfDetail(geometry: mesh(l), screenSpaceRadius: CGFloat(1.3 / bias / max(stream.errors[l], 0.001) * reach / size))) }
        levels.append(SCNLevelOfDetail(geometry: nil, screenSpaceRadius: CGFloat((kind == .debris ? 4 : 1.2) / bias * reach / size)))
        main.levelsOfDetail = levels
        node.geometry = main
    }

    private func attach() {
        for p in pending {
            let made = node(p.kind, p.first, p.base, p.low, p.high)
            shape(made, p.kind, p.first, p.count, p.size)
            root.addChildNode(made)
        }
        for s in strikes {
            s.node.boundingBox = (SCNVector3(-9, -12, -9), SCNVector3(9, 12, 9))
            shape(s.node, s.kind, s.first, s.count, s.kind == .block ? 0.6 : 0.2)
        }
    }

    private func tune() {
        let q = max(0, min(1, quality))
        if abs(q - level) < 0.02 { return }
        level = q
        for m in materials.values { m.setValue(NSNumber(value: Float(1.5 / (0.4 + 0.6 * q))), forKey: "rockLeast") }
    }

    private func survey() -> RockGrid {
        let wide = RockGrid.wide, tall = RockGrid.tall, low = RockGrid.low, count = wide * tall
        let blank = GroundSurvey(height: 0, normal: RockVector(0, 1, 0), slope: 0, cliff: 200, drain: 0, shelter: 0, scree: 0, snow: 0, lane: 0, mud: 0, water: 0, field: false, built: false)
        var cells = [GroundSurvey](repeating: blank, count: count), open = [Float](repeating: 1, count: count), trail = open
        let ground = settings.ground, blocked = settings.blocked
        _ = ground(0, 0)
        cells.withUnsafeMutableBufferPointer { c in
            open.withUnsafeMutableBufferPointer { o in
                trail.withUnsafeMutableBufferPointer { t in
                    let a = RockCells(pointer: c.baseAddress!), b = RockCells(pointer: o.baseAddress!), d = RockCells(pointer: t.baseAddress!)
                    DispatchQueue.concurrentPerform(iterations: tall) { j in
                        for i in 0..<wide {
                            let x = low.x + Float(i), z = low.y + Float(j), k = j * wide + i
                            let s = ground(x, z)
                            a.pointer[k] = s
                            b.pointer[k] = s.built ? 0 : (1 - blocked(x, z)) * (1 - rockStep(0.05, 0.4, s.lane))
                            d.pointer[k] = rockTrail(x, z)
                        }
                    }
                }
            }
        }
        return RockGrid(cells: cells, open: open, trail: trail)
    }

    private func build() {
        let grid = survey(), low = RockGrid.low, ground = settings.ground
        var rng = RockRandom(7741)
        let up = RockVector(0, 1, 0), bedding = RockLand.bedding
        let lay = simd_quatf(from: up, to: bedding)
        var taken: [SIMD2<Int32>: [SIMD3<Float>]] = [:]
        func free(_ x: Float, _ z: Float, _ r: Float) -> Bool {
            let c = SIMD2(Int32(floor(x / 8)), Int32(floor(z / 8)))
            for j in -1...1 { for i in -1...1 { for t in taken[c &+ SIMD2(Int32(i), Int32(j))] ?? [] where hypot(t.x - x, t.y - z) < (t.z + r) * 0.62 { return false } } }
            return true
        }
        func take(_ x: Float, _ z: Float, _ r: Float) { taken[SIMD2(Int32(floor(x / 8)), Int32(floor(z / 8))), default: []].append(SIMD3(x, z, r)) }
        func spot() -> (Float, Float, Int) {
            let x = low.x + 2 + rng.value() * Float(RockGrid.wide - 5), z = low.y + 2 + rng.value() * Float(RockGrid.tall - 5)
            return (x, z, grid.at(x, z))
        }
        func patch(_ x: Float, _ z: Float, _ s: Float) -> Float { RockLand.noise(x * s + 211, z * s + 87) * 0.65 + RockLand.noise(x * s * 2.7 + 31, z * s * 2.7 + 9) * 0.35 }
        func moss(_ s: GroundSurvey) -> Float { max(0, min(1, 0.25 + s.drain * 0.5 + s.shelter * 0.6 - s.scree * 0.35 - max(0, s.height - 30) * 0.012)) }

        var crags: [RockItem] = [], blocks: [RockItem] = [], stones: [RockItem] = [], rounds: [RockItem] = [], debris: [RockItem] = []

        func bed(_ x: Float, _ z: Float, _ r: Float) -> GroundSurvey {
            var s = ground(x, z)
            let a = ground(x + r, z).height, b = ground(x - r, z).height, c = ground(x, z + r).height, d = ground(x, z - r).height
            s.normal = simd_normalize(RockVector((b - a) / (2 * r), 1, (d - c) / (2 * r)))
            s.height = min(s.height, (a + b + c + d) / 4, (s.height + (a + b + c + d) / 4) / 2)
            return s
        }
        func litter(_ x: Float, _ z: Float, _ size: Float, _ s: GroundSurvey, _ round: Bool, _ mud: Bool = false, _ sink: Float = 0.3) {
            let tilt = simd_quatf(from: up, to: simd_normalize(s.normal + RockVector(rng.value() - 0.5, 0, rng.value() - 0.5) * 0.7))
            let q = tilt * simd_quatf(angle: rng.value() * 6.283, axis: up)
            let item = RockItem(place: RockVector(x, s.height, z), size: size, turn: q, ground: s.normal, level: s.height, stretch: SIMD2(0.8 + 0.4 * rng.value(), 0.8 + 0.4 * rng.value()), wet: 0.6 + 0.35 * max(s.drain, s.water), moss: moss(s) * (size > 0.12 ? 0.7 : 0.2), fresh: mud ? -1 : rng.value() * (s.scree > 0.4 ? 0.8 : 0.4), seed: rng.value(), sink: sink * (0.6 + 0.8 * rng.value()))
            if round { rounds.append(item) } else { stones.append(item) }
        }

        for _ in 0..<26000 where crags.count < 340 {
            let (x, z, k) = spot(), s = grid.cells[k]
            if grid.open[k] < 0.9 || grid.trail[k] > 0.05 || s.snow > 0.5 || s.field { continue }
            let want = rockStep(0.6, 1.0, s.slope) * (1 - rockStep(1.9, 2.8, s.slope)) * rockStep(0.46, 0.62, patch(x, z, 0.045)) + 0.02 * rockStep(0.4, 0.7, s.slope)
            if rng.value() > want { continue }
            let size = 1.6 + 4.2 * pow(rng.value(), 1.8)
            if grid.open[grid.at(x + size, z)] < 0.5 || grid.open[grid.at(x - size, z)] < 0.5 || grid.open[grid.at(x, z + size)] < 0.5 || grid.open[grid.at(x, z - size)] < 0.5 || !free(x, z, size) { continue }
            take(x, z, size)
            let here = ground(x, z)
            let face = atan2(here.normal.x, here.normal.z) + (rng.value() - 0.5) * 0.7
            let back = max(0, min(0.42, 1.571 - atan(here.slope) - 0.95))
            crags.append(RockItem(place: RockVector(x, here.height, z), size: size, turn: lay * simd_quatf(angle: face, axis: up) * simd_quatf(angle: -back, axis: RockVector(1, 0, 0)), ground: here.normal, level: here.height, stretch: SIMD2(0.85 + 0.35 * rng.value(), 0.85 + 0.4 * rng.value()), wet: 0.6 + 0.4 * here.drain, moss: moss(here), fresh: rng.value() * 0.3, seed: rng.value(), sink: 0))
        }

        func block(_ x: Float, _ z: Float, _ size: Float, _ sink: Float, _ fresh: Float) {
            let s = bed(x, z, size * 0.7)
            take(x, z, size)
            let lean = RockVector(rng.value() - 0.5, 0, rng.value() - 0.5) * (rng.value() < 0.25 ? 1.6 : 0.5)
            let q = simd_quatf(from: up, to: simd_normalize(s.normal + lean)) * simd_quatf(angle: rng.value() * 6.283, axis: up) * simd_quatf(angle: rng.value() < 0.2 ? 1.35 : rng.value() < 0.3 ? 3.0 : 0, axis: RockVector(1, 0, 0))
            blocks.append(RockItem(place: RockVector(x, s.height, z), size: size, turn: q, ground: s.normal, level: s.height, stretch: SIMD2(0.82 + 0.36 * rng.value(), 0.82 + 0.4 * rng.value()), wet: 0.6 + 0.4 * max(s.drain, s.water), moss: moss(s), fresh: fresh, seed: rng.value(), sink: sink))
            let fall = SIMD2(s.normal.x, s.normal.z)
            for _ in 0..<(5 + Int(rng.value() * (6 + 8 * min(1, size)))) {
                let a = rng.value() * 6.283, r = size * (0.62 + 0.8 * rng.value() * rng.value())
                let px = x + cos(a) * r + fall.x * size, pz = z + sin(a) * r + fall.y * size
                if grid.open[grid.at(px, pz)] < 0.3 { continue }
                litter(px, pz, min(0.3, size * (0.035 + 0.2 * pow(rng.value(), 3))), ground(px, pz), s.drain > 0.4)
            }
        }
        for _ in 0..<120000 where blocks.count < 3600 {
            let (x, z, k) = spot(), s = grid.cells[k]
            if grid.open[k] < 0.85 || s.slope > 1.05 || s.snow > 0.6 { continue }
            let foot = s.cliff < 1.5 ? 0.12 : exp(-s.cliff / 8), group = pow(rockStep(0.40, 0.62, patch(x, z, 0.09)), 1.5)
            var want = foot * 0.75 * (0.06 + group) + s.scree * 0.8 * (0.04 + group) + rockStep(0.3, 0.6, s.drain) * 0.4 * (0.12 + group) + 0.004
            if s.field { want = 0.006 * group }
            want *= 1 - 0.96 * grid.trail[k]
            if rng.value() > want { continue }
            let down = 0.55 + 0.75 * rockStep(2, 22, s.cliff)
            var size = (0.17 + 0.34 * pow(rng.value(), 2) + 1.75 * pow(rng.value(), 7)) * (s.field ? 0.8 : down)
            if grid.trail[k] > 0.3 { size = min(size, 0.32) }
            if !free(x, z, size) { continue }
            let fresh = s.cliff < 14 ? rng.value() : rng.value() * 0.35
            block(x, z, size, 0.36 + 0.3 * rng.value() * rng.value() + (s.scree > 0.4 ? 0 : 0.08), fresh)
            if s.field || size < 0.34 { continue }
            for _ in 0..<Int(2 + 6 * rng.value() * min(1.3, size)) {
                let a = rng.value() * 6.283, r = size * (1 + 1.5 * rng.value()), small = size * (0.16 + 0.42 * pow(rng.value(), 1.6))
                let px = x + cos(a) * r + s.normal.x * size * 1.6, pz = z + sin(a) * r + s.normal.z * size * 1.6, q = grid.at(px, pz)
                if small < 0.14 || grid.open[q] < 0.85 || grid.trail[q] > 0.3 || grid.cells[q].slope > 1.1 || !free(px, pz, small) { continue }
                block(px, pz, small, 0.32 + 0.3 * rng.value(), fresh)
            }
        }

        let limit = 40000
        for _ in 0..<700000 where stones.count + rounds.count < limit {
            let (x, z, k) = spot(), s = grid.cells[k], trail = grid.trail[k]
            if s.built || s.slope > 1.2 || s.snow > 0.55 { continue }
            let packed = s.scree > 0.35 && s.slope > 0.2
            let edge = max(rockStep(0.02, 0.3, s.lane) * (1 - rockStep(0.5, 0.95, s.lane)), rockStep(0.05, 0.4, trail) * (1 - 0.6 * rockStep(0.7, 1, trail)))
            let inside = grid.open[k] < 0.3 && s.lane < 0.05
            if inside && rng.value() > 0.12 { continue }
            let group = pow(rockStep(0.40, 0.62, patch(x, z, 0.21)), 1.5), stream = rockStep(0.3, 0.62, s.drain) * (s.field ? 0 : 1)
            let fan = max(s.scree, s.cliff < 1.5 ? 0.2 : exp(-s.cliff / 6) * 0.6)
            var want = fan * (0.05 + 0.95 * max(group, rockStep(0.40, 0.62, patch(x, z, 0.09)))) + stream * (0.2 + 0.8 * group) + edge * 0.4 * (0.15 + group)
            if s.field { want = 0.03 * group + 0.10 * edge + s.mud * 0.05 }
            if rng.value() > want { continue }
            let here = ground(x, z)
            let sorted = 0.7 + 0.9 * rockStep(1, 20, s.cliff)
            var size = 0.035 + (fan > stream ? 0.055 * sorted : 0.05) * rng.value() + 0.22 * sorted * pow(rng.value(), 5)
            if s.lane > 0.02 || trail > 0.3 || s.field { size = min(size, 0.03 + 0.07 * rng.value()) }
            let round = stream > 0.35 || (s.field && rng.value() < 0.4)
            litter(x, z, size, here, round, false, trail > 0.3 ? 0.45 : 0.25)
            if size > 0.1 || packed || rng.value() < 0.5 {
                for _ in 0..<(packed ? 5 + Int(rng.value() * 7) : 1 + Int(rng.value() * 3)) {
                    let a = rng.value() * 6.283, r = packed ? 0.12 + 1.1 * rng.value().squareRoot() : size * (1.6 + 5 * rng.value()), px = x + cos(a) * r, pz = z + sin(a) * r
                    litter(px, pz, packed ? 0.035 + 0.13 * pow(rng.value(), 2.5) * sorted : max(0.02, size * rng.range(0.25, 0.7)), ground(px, pz), round)
                }
            }
        }

        func wreck(_ x: Float, _ z: Float, _ spread: Float, _ count: Int) {
            for _ in 0..<count {
                let a = rng.value() * 6.283, r = spread * rng.value().squareRoot(), px = x + cos(a) * r, pz = z + sin(a) * r
                if Site.walls.contains(where: { $0.gap(Site.Spot(Double(px), Double(pz))) < $0.thickness / 2 + 0.5 }) { continue }
                let s = ground(px, pz)
                if s.built || s.slope > 0.6 || s.water > 0.7 { continue }
                let q = simd_quatf(from: up, to: simd_normalize(s.normal + RockVector(rng.value() - 0.5, 0, rng.value() - 0.5) * 0.16)) * simd_quatf(angle: rng.value() * 6.283, axis: up)
                debris.append(RockItem(place: RockVector(px, s.height - 0.03 + 0.025 * rng.value(), pz), size: 1, turn: q, ground: s.normal, level: s.height, stretch: SIMD2(1, 1), wet: 0.8, moss: 0, fresh: rng.value(), seed: rng.value()))
            }
        }
        for wall in Site.walls where wall.ring == .outer {
            var run = 0.0, heaps = 0
            for leg in wall.legs {
                run += leg.length
                let due = Int(run / (wall.side == .south ? 5 : 9))
                for _ in heaps..<due {
                    let at = leg.point(Double(rng.value())), d = Float(wall.thickness) / 2 + 1.2 + 9 * rng.value() * rng.value()
                    wreck(Float(at.x) + Float(leg.out.x) * d, Float(at.z) + Float(leg.out.z) * d, 1.3, 2 + Int(rng.value() * 5))
                }
                heaps = due
            }
        }
        for gate in Site.gates where gate.ring == .outer {
            for _ in 0..<(gate.kind == .gate ? 9 : 4) {
                let a = rng.value() * 6.283, r = Float(gate.width) * (0.5 + 1.1 * rng.value())
                wreck(Float(gate.at.x) + cos(a) * r, Float(gate.at.z) + sin(a) * r, 1, 1 + Int(rng.value() * 4))
            }
        }
        for _ in 0..<40 { wreck(rng.range(-42, 42), rng.range(12, 68), 1.6, 1 + Int(rng.value() * 4)) }
        add(.crag, crags, cell: 16, &rng, settle: { item, rim in
            let gaps = rim.map { p -> Float in
                let q = item.turn.act(p * RockVector(item.stretch.x, 1, item.stretch.y) * item.size), x = item.place.x + q.x - low.x, z = item.place.z + q.z - low.y
                let i = max(0, min(RockGrid.wide - 2, Int(x))), j = max(0, min(RockGrid.tall - 2, Int(z))), u = max(0, min(1, x - Float(i))), v = max(0, min(1, z - Float(j))), k = j * RockGrid.wide + i
                let a = grid.cells[k].height + (grid.cells[k + 1].height - grid.cells[k].height) * u, b = grid.cells[k + RockGrid.wide].height + (grid.cells[k + RockGrid.wide + 1].height - grid.cells[k + RockGrid.wide].height) * u
                return a + (b - a) * v - q.y
            }.sorted()
            return gaps.isEmpty ? item.place.y : gaps[gaps.count / 4] - 0.05
        })
        add(.block, blocks, cell: 14, &rng)
        add(.stone, stones, cell: 10, &rng)
        add(.round, rounds, cell: 10, &rng)
        add(.debris, debris, cell: 12, &rng)
        #if ROCKS_LAB
        func look(_ name: String, _ i: RockItem?, _ far: Float, _ up: Float) {
            guard let i else { return }
            let n = simd_normalize(SIMD2(i.ground.x, i.ground.z) + SIMD2(0.02, 0.05))
            lab.append((name, i.place, RockVector(n.x * far, 0, n.y * far), up, i.size))
        }
        let steep = blocks.filter { $0.ground.y < 0.95 && $0.size > 0.8 }, flat = blocks.filter { $0.ground.y > 0.97 && $0.size > 0.7 }
        look("close-block", steep.first, 2.6, 1.0)
        look("close-fire", steep.dropFirst(5).first, 2.6, 1.0)
        look("close-flat", flat.first, 2.6, 1.1)
        look("middle-block", steep.dropFirst(9).first, 14, 4)
        look("middle-crag", crags.first { $0.size > 3 }, 20, 6)
        look("middle-crag2", crags.dropFirst(20).first { $0.size > 2.5 }, 13, 3)
        look("stream", rounds.first { $0.fresh >= 0 && $0.wet > 0.85 && $0.size > 0.12 }, 4, 1.8)
        look("scree", stones.first { $0.fresh > 0.7 && $0.size > 0.2 }, 5, 2)
        look("debris", debris.first { abs($0.place.x - 30) < 9 && $0.place.z > 0 }, 3, 1.6)
        look("debris2-fire", debris.first { abs($0.place.x) < 9 && $0.place.z > 0 }, 2.4, 1.3)
        for z in Site.zones where [6, 8, 10, 19, 20, 21].contains(z.id) {
            let g = ground(Float(z.at.x), Float(z.at.z)), out = simd_normalize(SIMD2(Float(z.at.x), Float(z.at.z) + 45)) * -38
            lab.append(("zone-\(z.id)", RockVector(Float(z.at.x), g.height, Float(z.at.z)), RockVector(out.x, 0, out.y), 24, 1))
        }
        #endif
        for kind in [RockClass.block, .stone] {
            for _ in 0..<Rocks.shots {
                let count = kind == .block ? 5 : 46, base = items.count / 4
                let made = node(kind, 0, base, .zero, .zero)
                made.isHidden = true
                root.addChildNode(made)
                strikes.append((made, kind, 0, base, count))
                items += [SIMD4<Float>](repeating: .zero, count: count * 4)
            }
        }
    }

    func strike(x: Double, z: Double, radius: Double) {
        guard let table, !strikes.isEmpty, x.isFinite, z.isFinite, radius > 0 else { return }
        var rng = RockRandom(UInt64(turn &+ 991))
        let slot = turn % Rocks.shots
        turn += 1
        let middle = RockVector(Float(x), settings.ground(Float(x), Float(z)).height, Float(z))
        for k in [slot, slot + Rocks.shots] {
            let s = strikes[k], reach = Float(min(radius, 6))
            var fresh: [SIMD4<Float>] = []
            fresh.reserveCapacity(s.count * 4)
            for i in 0..<s.count {
                let a = rng.value() * 6.283, r = reach * (0.35 + 0.95 * pow(rng.value(), 1.6)), px = Float(x) + cos(a) * r, pz = Float(z) + sin(a) * r
                let g = settings.ground(px, pz)
                let size = g.built ? 0 : s.kind == .block ? rng.range(0.16, 0.42) : 0.03 + 0.14 * pow(rng.value(), 3)
                let q = simd_quatf(angle: rng.value() * 6.283, axis: simd_normalize(RockVector(rng.value() - 0.5, rng.value(), rng.value() - 0.5) + 0.001))
                var item = RockItem(place: RockVector(px, g.height, pz), size: size, turn: q, ground: g.normal, level: g.height, stretch: SIMD2(1, 1), wet: 0.35, moss: 0, fresh: 1, seed: rng.value())
                if let stream = streams[s.kind] {
                    let e = stream.reach(i % stream.boxes.count, item)
                    item.place += g.normal * (-e.x - 0.22 * (e.y - e.x))
                }
                fresh += texels(item)
            }
            fresh.withUnsafeBytes { raw in
                var done = 0
                while done < s.count {
                    let at = s.base + done, count = min(s.count - done, Rocks.pitch - at % Rocks.pitch)
                    table.replace(region: MTLRegionMake2D(at % Rocks.pitch * 4, at / Rocks.pitch, count * 4, 1), mipmapLevel: 0, withBytes: raw.baseAddress! + done * 64, bytesPerRow: Rocks.pitch * 64)
                    done += count
                }
            }
            s.node.simdPosition = middle
            s.node.isHidden = false
        }
    }

    func reset() {
        for s in strikes { s.node.isHidden = true }
        turn = 0
    }

    private func dress(_ atlas: MTLTexture, _ table: MTLTexture) {
        for kind in RockClass.allCases {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.metalness.contents = 0.0
            m.isDoubleSided = kind == .crag || kind == .debris
            let scans: [Scan] = kind == .debris ? [.oak, .cloth] : [.cliff, .moss]
            let surface = kind == .debris ? RockShader.debris : RockShader.rock(kind == .crag)
            m.shaderModifiers = [.geometry: RockShader.text("place-\(kind)", RockShader.place(kind == .crag, kind == .debris)), .surface: RockShader.text("surface-\(kind)", surface)]
            m.setValue(SCNMaterialProperty(contents: table), forKey: "rockPlaces")
            if !scans.isEmpty { Scans.shared.bind(m, scans) }
            if kind.rawValue < 4 {
                let map = SCNMaterialProperty(contents: atlas)
                map.mipFilter = .linear
                m.setValue(map, forKey: "rockAtlas")
            }
            m.setValue(NSNumber(value: Float(1.5)), forKey: "rockLeast")
            materials[kind] = m
        }
    }
}

func makeRocks() -> SCNNode {
    let rocks = Rocks()
    objc_setAssociatedObject(rocks.root, &rockKey, rocks, .OBJC_ASSOCIATION_RETAIN)
    return rocks.root
}

nonisolated(unsafe) private var rockKey: UInt8 = 0

func strikeRocks(x: Double, z: Double, radius: Double) { Rocks.current?.strike(x: x, z: z, radius: radius) }

func resetRocks() { Rocks.current?.reset() }

private enum RockShader {
    static let turn = """
    static float3 rockTurn(float4 q, float3 v) { return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v); }
    """

    static func text(_ name: String, _ plain: String) -> String {
        #if ROCKS_LAB
        if let folder = ProcessInfo.processInfo.environment["ROCKS_SHADERS"] {
            let path = "\(folder)/\(name).metal"
            if let text = try? String(contentsOfFile: path, encoding: .utf8) { return text }
            try? plain.write(toFile: path, atomically: true, encoding: .utf8)
        }
        #endif
        return plain
    }

    static func place(_ crag: Bool, _ debris: Bool) -> String {
        """
        #pragma arguments
        texture2d<float> rockPlaces;
        float rockLeast;
        #pragma varyings
        float3 rockWorld;
        float3 rockPaint;
        float4 rockQuat;
        float4 rockInfo;
        float3 rockSpot;
        #pragma declaration
        \(turn.replacingOccurrences(of: "rockTurn", with: "rockSpin"))
        #pragma body
        float rockTurned = atan2(-scn_node.modelTransform[0].z, scn_node.modelTransform[0].x);
        uint rockId = uint(int(round((rockTurned < 0.0 ? rockTurned + 6.28318530718 : rockTurned) * 10430.378350470453)) - 4096 + int(_geometry.color.r + 0.5));
        uint2 rockAt = uint2((rockId & 255u) * 4u, rockId >> 8u);
        float4 rockA = rockPlaces.read(rockAt);
        float4 rockB = rockPlaces.read(rockAt + uint2(1, 0));
        float4 rockC = rockPlaces.read(rockAt + uint2(2, 0));
        float4 rockD = rockPlaces.read(rockAt + uint2(3, 0));
        float3 rockEye = scn_frame.inverseViewTransform[3].xyz;
        float rockAway = length(rockEye - rockA.xyz);
        float rockFade = 1.0;
        if (scn_frame.projectionTransform[2][3] != 0.0) {
            float reach = rockA.w * abs(scn_frame.projectionTransform[1][1]) * scn_frame.viewportSize.y * 0.5 / max(rockAway, 0.1);
            rockFade = smoothstep(rockLeast, rockLeast * 2.0, reach);
        }
        float3 rockLocal = _geometry.position.xyz * 1.31068 * float3(rockC.w, 1.0, rockD.w) * rockA.w;
        float3 rockHere = rockA.xyz + rockSpin(rockB, rockLocal * rockFade);
        float rockMoss = floor(rockD.x * 0.5);
        float3 rockGround = float3(rockC.x, sqrt(max(0.05, 1.0 - rockC.x * rockC.x - rockC.y * rockC.y)), rockC.y);
        out.rockWorld = rockHere;
        out.rockPaint = \(crag ? "rockHere" : "rockLocal + (rockD.z - 0.5) * 37.0");
        out.rockQuat = rockB;
        out.rockInfo = float4(dot(rockHere - float3(rockA.x, rockC.z, rockA.z), rockGround) * \(debris ? "1.0" : "clamp(0.5 / rockA.w, 1.0, 6.0)"), rockD.x - rockMoss * 2.0, rockMoss / 63.0, rockD.y);
        out.rockSpot = float3(_geometry.texcoords[0], rockD.z + floor(_geometry.color.g + 0.5) * 2.0);
        float3x3 rockFrame = float3x3(scn_node.modelTransform[0].xyz, scn_node.modelTransform[1].xyz, scn_node.modelTransform[2].xyz);
        _geometry.position.xyz = (rockHere - scn_node.modelTransform[3].xyz) * rockFrame;
        _geometry.normal = normalize(rockSpin(rockB, _geometry.normal / float3(rockC.w, 1.0, rockD.w)) * rockFrame);
        """
    }

    static func rock(_ crag: Bool) -> String {
        """
        #pragma arguments
        texture2d<float> rockAtlas;
        \(Scans.arguments([.cliff, .moss]))
        #pragma varyings
        float3 rockWorld;
        float3 rockPaint;
        float4 rockQuat;
        float4 rockInfo;
        float3 rockSpot;
        #pragma declaration
        \(Scans.shader)
        \(turn)
        constexpr sampler rockSampler(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
        #pragma body
        float3 wp = in.rockWorld;
        float span = length(_surface.position);
        float4 carved = rockAtlas.sample(rockSampler, float2(in.rockSpot.x, 1.0 - in.rockSpot.y));
        float3 cut = normalize(carved.xyz * 2.0 - 1.0);
        float detail = min(carved.w * carved.w * 3.0, 1.9);
        float seed = in.rockSpot.z;
        float height = in.rockInfo.x, damp = in.rockInfo.y, green = in.rockInfo.z, fresh = in.rockInfo.w;
        float3 facing = \(crag ? "normalize(rockTurn(in.rockQuat, cut))" : "cut");
        float3 px = dfdx(in.rockPaint), py = dfdy(in.rockPaint);
        float tile = \(crag ? "6.5" : "3.2");
        ScanTexel face;
        face.color = float3(0.165, 0.160, 0.152); face.normal = facing; face.rough = 0.74; face.occlusion = 0.85; face.height = 0.5; face.metal = 0.0;
        float close = 1.0 - smoothstep(55.0, 85.0, span);
        if (close > 0.0) {
            ScanTexel near = scanTriplanar(\(Scans.maps(.cliff)), in.rockPaint / tile, px / tile, py / tile, facing, 0.8);
            face = scanLerp(face, near, close);
        }
        float3 wn = \(crag ? "normalize(face.normal)" : "normalize(rockTurn(in.rockQuat, normalize(face.normal)))");
        float3 broadN = normalize(rockTurn(in.rockQuat, cut));
        float tier = scanNoise(float2(dot(in.rockPaint, float3(0.31, 0.22, -0.27)), dot(in.rockPaint, float3(-0.12, 0.35, 0.29))) + seed * 11.0);
        float grain = scanNoise(in.rockPaint.xz * 1.9 + in.rockPaint.y * 1.3) * 0.6 + scanNoise(in.rockPaint.zy * 6.1 + in.rockPaint.x * 4.3) * 0.4;
        float3 color = face.color * mix(float3(0.58, 0.60, 0.63), float3(1.02, 0.95, 0.86), tier * 0.4 + seed * 0.6) * mix(0.45, 1.0, detail) * (0.82 + 0.36 * grain);
        color = mix(color, color * float3(1.28, 0.98, 0.74), smoothstep(0.62, 0.86, scanNoise(in.rockPaint.zx * 0.9 + 40.0)) * 0.45);
        float rough = face.rough;
        color *= 1.0 + max(fresh - 0.55, 0.0) * 0.45;

        float top = smoothstep(0.25, 0.85, wn.y);
        float crust = scanNoise(in.rockPaint.xz * 7.0 + in.rockPaint.y * 5.0) * 0.55 + scanNoise(in.rockPaint.xy * 19.0 + 9.0) * 0.45;
        float lichen = smoothstep(0.60, 0.70, crust + (grain - 0.5) * 0.35) * (1.0 - smoothstep(0.35, 0.7, max(fresh, 0.0))) * smoothstep(0.05, 0.35, height) * (0.35 + 0.65 * top) * smoothstep(0.02, 0.2, green);
        color = mix(color, float3(0.225, 0.235, 0.195) * (0.75 + 0.5 * crust), lichen * 0.55);
        rough = mix(rough, 0.92, lichen);

        float cushion = green * 1.05 + (broadN.y - 0.55) * 0.75 + (grain - 0.5) * 0.9 + (0.45 - face.height) * 0.5 + (1.0 - detail) * 0.25 - smoothstep(0.0, 1.6, height) * 0.16 - max(fresh, 0.0) * 0.35;
        float mossy = smoothstep(0.52, 0.86, cushion + (crust - 0.5) * 0.55);
        if (mossy > 0.01) {
            float2 at = wp.xz / 1.1;
            ScanTexel pad = scanRead(\(Scans.maps(.moss)), at, dfdx(at), dfdy(at));
            mossy *= smoothstep(0.15, 0.55, pad.height + mossy * 0.5 + (crust - 0.5) * 0.5);
            float weave = (0.35 + 1.3 * pad.height) * (0.55 + 0.75 * face.height);
            float3 cushioned = mix(float3(0.030, 0.034, 0.014), float3(0.066, 0.062, 0.026), saturate(grain * 1.3 - 0.2)) * weave;
            color = mix(color, cushioned, mossy * 0.85);
            wn = normalize(mix(wn, normalize(broadN + float3(pad.normal.x, 0.35, -pad.normal.y) * 0.8), mossy * 0.85));
            rough = mix(rough, 0.90, mossy);
        }

        float under = smoothstep(0.25, -0.35, broadN.y);
        float splash = 0.04 + 0.22 * grain * crust * 2.0;
        float soil = 1.0 - smoothstep(splash * 0.35, splash, height);
        float3 mud = float3(0.062, 0.047, 0.034) * (0.7 + 0.6 * crust);
        color = mix(color, mud, soil * 0.88);
        rough = mix(rough, 0.55, soil);
        if (fresh < -0.5) { color = mud * (0.6 + 0.4 * detail); rough = 0.5; damp = 0.6; }
        float seep = smoothstep(0.52, 0.72, scanNoise(float2(dot(wp, float3(1.7, 0.0, 1.3)), wp.y * 0.22 + seed * 9.0))) * smoothstep(0.75, 0.3, abs(broadN.y));
        float wet = saturate(damp * (0.55 + 0.45 * top) + seep * 0.5 + under * 0.25 + (1.0 - smoothstep(0.0, 0.35, height)) * 0.35);
        ScanTexel coat;
        coat.color = color; coat.normal = wn; coat.rough = rough; coat.occlusion = 1.0; coat.height = face.height * 0.6 + detail * 0.2; coat.metal = 0.0;
        coat = scanWet(coat, wet * (1.0 - mossy * 0.55), top * smoothstep(0.80, 0.97, broadN.y) * damp * 0.30 * (1.0 - mossy), float3(0.0, 1.0, 0.0));
        float ground = smoothstep(-0.05, 0.30, height);
        float shade = mix(0.35, 1.0, ground) * mix(1.0, 0.45, under) * mix(1.0, face.occlusion, 0.8) * mix(0.55, 1.0, saturate(detail));
        _surface.diffuse = float4(coat.color * mix(0.72, 1.0, ground), 1.0);
        _surface.metalness = 0.0;
        _surface.ambientOcclusion = shade;
        _surface.normal = normalize((scn_frame.viewTransform * float4(coat.normal, 0.0)).xyz);
        float jitter = length(fwidth(coat.normal));
        _surface.roughness = clamp(coat.rough + min(jitter * 0.35, 0.3), 0.14, 1.0);
        """
    }

    static let debris = """
    #pragma arguments
    \(Scans.arguments([.oak, .cloth]))
    #pragma varyings
    float3 rockWorld;
    float3 rockPaint;
    float4 rockQuat;
    float4 rockInfo;
    float3 rockSpot;
    #pragma declaration
    \(Scans.shader)
    #pragma body
    float2 uv = in.rockSpot.xy * 4.0;
    float kind = floor(in.rockSpot.z * 0.5), seed = in.rockSpot.z - kind * 2.0;
    float3 color;
    float rough, metal = 0.0;
    float3 lean = float3(0.0, 0.0, 1.0);
    float grime = scanNoise(uv * 9.0 + seed * 50.0) * 0.6 + scanNoise(uv * 31.0) * 0.4;
    if (kind < 0.5) {
        float2 at = uv / 0.9 + seed * 7.0;
        ScanTexel s = scanRead(\(Scans.maps(.oak)), at, dfdx(at), dfdy(at));
        color = s.color * mix(0.7, 1.35, seed); rough = s.rough; lean = s.normal;
    } else if (kind < 1.5) {
        color = mix(float3(0.23, 0.22, 0.21), float3(0.085, 0.040, 0.020), smoothstep(0.35, 0.65, grime));
        metal = 1.0 - smoothstep(0.35, 0.65, grime); rough = mix(0.42, 0.85, 1.0 - metal);
    } else if (kind < 2.5) {
        float2 at = uv / 0.27;
        ScanTexel s = scanRead(\(Scans.maps(.cloth)), at, dfdx(at), dfdy(at));
        color = s.color * float3(0.22, 0.175, 0.12) * (0.35 + 0.8 * grime); rough = 1.4; lean = s.normal * float3(2.0, 2.0, 1.0);
    } else if (kind < 3.5) {
        color = mix(float3(0.17, 0.035, 0.022), float3(0.035, 0.055, 0.062), step(0.5, seed)) * (0.5 + 0.8 * grime);
        color = mix(color, float3(0.10, 0.075, 0.05), smoothstep(0.55, 0.62, grime)); rough = 0.6;
    } else {
        color = float3(0.30, 0.225, 0.135) * (0.55 + 0.7 * grime); rough = 0.75;
    }
    float height = in.rockInfo.x;
    float soil = 1.0 - smoothstep(0.0, 0.075, height - grime * 0.05);
    soil = max(soil, smoothstep(0.52, 0.66, scanNoise(in.rockWorld.xz * 5.0)) * 0.7);
    color = mix(color * 0.42, float3(0.045, 0.034, 0.024), soil * 0.85);
    metal *= 1.0 - soil;
    _surface.diffuse = float4(color, 1.0);
    _surface.metalness = metal;
    _surface.roughness = mix(min(rough * 0.85, 0.94), 0.62, soil);
    _surface.ambientOcclusion = mix(0.45, 1.0, smoothstep(-0.01, 0.10, height));
    _surface.normal = scanNormal(_surface.position, _surface.normal, uv, lean, 1.0);
    """

}

private struct RockDebris {
    var vertices: [RockVertex] = []
    var indices: [UInt32] = []
    var rng: RockRandom

    mutating func point(_ p: RockVector, _ n: RockVector, _ uv: SIMD2<Float>, _ kind: Float) -> UInt32 {
        func short(_ v: Float) -> Int16 { Int16(max(-32767, min(32767, v * 25000))) }
        func byte(_ v: Float) -> Int8 { Int8(max(-127, min(127, v * 127))) }
        let t = simd_clamp(uv / 4, SIMD2(0, 0), SIMD2(1, 1)) * 65535
        vertices.append(RockVertex(position: SIMD4(short(p.x), short(p.y), short(p.z), 32767), normal: SIMD4(byte(n.x), byte(n.y), byte(n.z), 0), uv: SIMD2(UInt16(t.x), UInt16(t.y)), slot: SIMD4(0, Float16(kind), 0, 1)))
        return UInt32(vertices.count - 1)
    }

    mutating func face(_ p: [RockVector], _ uv: [SIMD2<Float>], _ kind: Float) {
        let n = simd_cross(p[1] - p[0], p[2] - p[0]), l = simd_length(n)
        if l < 1e-9 { return }
        var k: [UInt32] = []
        for i in p.indices { k.append(point(p[i], n / l, uv[i], kind)) }
        for i in 1..<(p.count - 1) { indices += [k[0], k[i], k[i + 1]] }
    }

    mutating func edges(_ strips: Int) -> [Float] {
        var out: [Float] = [0]
        for _ in 0..<strips { out.append(out.last! + 0.35 + rng.value() * rng.value() * 1.6) }
        return out.map { $0 / out.last! - 0.5 }
    }

    mutating func plank(_ a: RockVector, _ b: RockVector, _ wide: Float, _ thick: Float, _ kind: Float, torn: SIMD2<Float> = SIMD2(1, 1), bow: Float = 0, strips: Int = 7) {
        let along = simd_normalize(b - a), side = simd_normalize(simd_cross(along, RockVector(0, 1, 0.01))), up = simd_cross(side, along), long = simd_length(b - a), shift = rng.value() * 1.4
        let cutsAcross = edges(strips)
        var ragged = SIMD2<Float>(rng.range(0.1, 0.9), rng.range(0.1, 0.9))
        for s in 0..<strips {
            let u0 = cutsAcross[s], u1 = cutsAcross[s + 1]
            ragged = simd_clamp(ragged + SIMD2(rng.range(-0.45, 0.45), rng.range(-0.45, 0.45)), SIMD2(0.02, 0.02), SIMD2(1.3, 1.3))
            let sliver = SIMD2<Float>(rng.value() < 0.15 ? 1.2 : 0, rng.value() < 0.15 ? 1.2 : 0)
            let e0 = torn.x * wide * max(0, 1.3 - ragged.x - sliver.x) * 1.5, e1 = torn.y * wide * max(0, 1.3 - ragged.y - sliver.y) * 1.5
            let low = max(0, e0 / long * 0.5), high = 1 - max(0, e1 / long * 0.5), cuts = 4
            var rings: [[RockVector]] = []
            for c in 0...cuts {
                let t = low + (high - low) * Float(c) / Float(cuts)
                let mid = a + along * long * t + up * bow * (1 - (2 * t - 1) * (2 * t - 1))
                let pinch: Float = (c == 0 && torn.x > 0) || (c == cuts && torn.y > 0) ? 0.62 : 1
                let h = thick / 2 * pinch, m = (u0 + u1) / 2
                let l = mid + side * wide * (m + (u0 - m) * pinch), r = mid + side * wide * (m + (u1 - m) * pinch)
                rings.append([l + up * h, r + up * h, r - up * h, l - up * h])
            }
            for c in 0..<cuts {
                for q in 0..<4 {
                    let r = (q + 1) % 4
                    let v0 = shift + long * Float(c) / Float(cuts), v1 = shift + long * Float(c + 1) / Float(cuts)
                    let w0 = 0.5 + (q == 0 || q == 3 ? u0 : u1) * wide, w1 = 0.5 + (r == 0 || r == 3 ? u0 : u1) * wide + (q % 2 == 1 ? thick : 0)
                    face([rings[c][q], rings[c][r], rings[c + 1][r], rings[c + 1][q]], [SIMD2(w0, v0), SIMD2(w1, v0), SIMD2(w1, v1), SIMD2(w0, v1)], kind)
                }
            }
            let ends = [SIMD2<Float>(0.1, 0.1), SIMD2<Float>(0.13, 0.1), SIMD2<Float>(0.13, 0.12), SIMD2<Float>(0.1, 0.12)]
            face(Array(rings[0].reversed()), ends, kind == 0 ? 4 : kind)
            face(rings[cuts], ends, kind == 0 ? 4 : kind)
        }
    }

    mutating func tube(_ path: [RockVector], _ radius: Float, _ sides: Int, _ kind: Float, twist: Float = 0, sharp: Bool = false) {
        var rows: [[UInt32]] = [], v: Float = 0.1
        for (i, p) in path.enumerated() {
            let d = simd_normalize(path[min(path.count - 1, i + 1)] - path[max(0, i - 1)])
            let side = simd_normalize(simd_cross(d, abs(d.y) > 0.9 ? RockVector(1, 0, 0) : RockVector(0, 1, 0))), up = simd_cross(side, d)
            if i > 0 { v += simd_length(p - path[i - 1]) }
            let tip: Float = sharp && i == path.count - 1 ? 0.15 : 1
            var row: [UInt32] = []
            for k in 0...sides {
                let a = Float(k) / Float(sides) * 2 * .pi, n = side * cos(a) + up * sin(a), lay: Float = twist > 0 ? 1 + 0.16 * sin(a * 3 + v * twist) : 1
                row.append(point(p + n * radius * tip * lay, n, SIMD2(0.2 + Float(k) / Float(sides) * radius * 6.28, v), kind))
            }
            rows.append(row)
        }
        for i in 1..<rows.count { for k in 0..<sides { indices += [rows[i - 1][k], rows[i][k], rows[i][k + 1], rows[i - 1][k], rows[i][k + 1], rows[i - 1][k + 1]] } }
    }

    mutating func sack(_ wide: Float, _ deep: Float, _ tall: Float) {
        let n = 20, seed = rng.value() * 90
        var points: [RockVector] = []
        for j in 0...n {
            for i in 0...n {
                let u = Float(i) / Float(n) * 2 - 1, w = Float(j) / Float(n) * 2 - 1, r = min(1, hypot(u, w))
                let fold = abs(RockLand.noise(u * 2.6 + seed, w * 1.5 + seed) - 0.5) * 2 + abs(RockLand.noise(u * 7 + w * 3 + seed, w * 5 - u * 2) - 0.5) * 1.5
                let edge = 1 + (RockLand.noise(u * 1.9 + seed, w * 1.9 + 3) - 0.5) * 0.9
                points.append(RockVector(u * wide * edge, tall * (1 - r * r) * (0.35 + fold) + 0.012, w * deep * edge))
            }
        }
        var normals = [RockVector](repeating: .zero, count: points.count), tris: [Int] = []
        for j in 0..<n {
            for i in 0..<n {
                let k = j * (n + 1) + i
                for t in [[k, k + n + 1, k + 1], [k + 1, k + n + 1, k + n + 2]] {
                    let c = simd_cross(points[t[1]] - points[t[0]], points[t[2]] - points[t[0]])
                    for q in t { normals[q] += c }
                    tris += t
                }
            }
        }
        let base = UInt32(vertices.count)
        for (k, p) in points.enumerated() { _ = point(p, simd_normalize(normals[k]), SIMD2(p.x + 1.5, p.z + 1.5), 2) }
        indices += tris.map { base + UInt32($0) }
    }

    mutating func shield(_ radius: Float, _ from: Int, _ to: Int, _ boards: Int, boss: Bool) {
        let w = radius * 2 / Float(boards)
        for b in from..<to {
            let x = -radius + w * (Float(b) + 0.5), half = max(0.04, radius * radius - x * x).squareRoot(), y = 0.02 + 0.05 * (1 - x * x / radius / radius)
            let broken = b == from || b == to - 1
            plank(RockVector(x, y, -half), RockVector(x, y, broken ? rng.range(-0.4, 0.3) * half : half), w * 0.97, 0.011, 0, torn: SIMD2(0, broken ? 1 : 0), bow: 0.012, strips: broken ? 4 : 1)
        }
        if boss {
            for ring in 0..<4 {
                var rows: [[RockVector]] = []
                for q in 0...1 {
                    let a = Float(ring + q) / 4 * 1.5
                    rows.append((0...12).map { k -> RockVector in
                        let t = Float(k) / 12 * 6.2832
                        return RockVector(cos(t) * cos(a) * 0.09, 0.075 + sin(a) * 0.06, sin(t) * cos(a) * 0.09)
                    })
                }
                for k in 0..<12 { face([rows[0][k], rows[1][k], rows[1][k + 1], rows[0][k + 1]], [SIMD2(0.1, 0.1), SIMD2(0.1, 0.2), SIMD2(0.2, 0.2), SIMD2(0.2, 0.1)], 1) }
            }
        }
        let a0 = acos(max(-1, min(1, (-radius + w * Float(from)) / radius))), a1 = acos(max(-1, min(1, (-radius + w * Float(to)) / radius)))
        tube((0...10).map { k -> RockVector in
            let t = a0 + (a1 - a0) * Float(k) / 10
            return RockVector(cos(t) * radius, 0.022, -sin(t) * radius)
        }, 0.011, 5, 1)
    }

    static func shapes() -> [RockShape] {
        func make(_ seed: UInt64, _ half: Float, _ body: (inout RockDebris) -> Void) -> RockShape {
            var d = RockDebris(rng: RockRandom(seed))
            body(&d)
            return RockShape(kind: 4, levels: [RockLevel(error: 0, vertices: d.vertices, indices: d.indices)], box: RockVector(half, 0.35, half))
        }
        func wander(_ d: inout RockDebris) -> [RockVector] {
            var p = RockVector(-0.4, 0.016, 0), a: Float = 0, out = [p], bend: Float = 0.35
            for i in 0..<44 {
                bend += d.rng.range(-0.25, 0.25)
                a += bend * 0.33
                p += RockVector(cos(a), 0, sin(a)) * 0.055
                p.y = 0.016 + 0.02 * abs(sin(Float(i) * 0.7)) * d.rng.value()
                out.append(p)
            }
            return out
        }
        func chips(_ d: inout RockDebris) {
            for k in 0..<6 {
                let a = Float(k) * 1.9, c = RockVector(cos(a) * 0.2, 0.012 + 0.012 * Float(k % 3), sin(a) * 0.24)
                let v = RockVector(cos(a * 2.3), 0.05, sin(a * 2.3)) * d.rng.range(0.07, 0.24)
                d.plank(c - v, c + v, d.rng.range(0.015, 0.045), 0.012, k % 3 == 0 ? 4 : 0, strips: 2)
            }
        }
        func arrows(_ d: inout RockDebris) {
            for k in 0..<4 {
                let a = Float(k) * 0.9 + 0.3, v = RockVector(cos(a), 0.02, sin(a)) * 0.36, c = RockVector(0.05 * Float(k), 0.008 + 0.008 * Float(k), 0.07 * Float(k) - 0.1)
                d.tube([c - v, c, c + v], 0.0045, 5, 0)
                for w in 0..<2 {
                    let f = c - v * 0.95, n = RockVector(-sin(a), w == 0 ? 1 : -1, cos(a)) * 0.016
                    d.face([f, f + v * 0.22, f + v * 0.17 + n, f + v * 0.03 + n], [SIMD2(0.1, 0.1), SIMD2(0.2, 0.1), SIMD2(0.2, 0.2), SIMD2(0.1, 0.2)], 2)
                }
            }
        }
        func hatch(_ d: inout RockDebris) {
            for k in 0..<3 {
                let s = Float(k)
                d.plank(RockVector(-0.55 + 0.1 * s, 0.02 + 0.02 * s, 0.16 * s - 0.16), RockVector(0.35 + 0.12 * s, 0.03, 0.17 * s - 0.15), 0.14, 0.022, 0, strips: 4)
            }
            d.plank(RockVector(-0.2, 0.065, -0.28), RockVector(-0.12, 0.07, 0.3), 0.05, 0.008, 1, torn: .zero, strips: 1)
        }
        func coil(_ d: inout RockDebris) {
            for k in 0..<3 {
                let r: Float = 0.23 - 0.02 * Float(k), y: Float = 0.016 + 0.024 * Float(k)
                d.tube((0...22).map { i -> RockVector in
                    let a = Float(i) / 22 * 6.2832, s = r * (1 + 0.12 * sin(a * 3 + Float(k)))
                    return RockVector(cos(a) * s, y, sin(a) * r)
                }, 0.013, 6, 2, twist: 130)
            }
            d.tube([RockVector(0.2, 0.03, 0.05), RockVector(0.35, 0.016, 0.12), RockVector(0.5, 0.016, 0.05)], 0.013, 6, 2, twist: 130)
        }
        return [
            make(1, 0.9) { $0.plank(RockVector(-0.8, 0.03, 0), RockVector(0.7, 0.05, 0.1), 0.19, 0.035, 0, torn: SIMD2(0, 1.4)) },
            make(2, 0.5) { chips(&$0) },
            make(3, 0.8) {
                $0.tube([RockVector(-0.75, 0.02, 0), RockVector(0, 0.026, 0.01), RockVector(0.42, 0.04, 0)], 0.015, 7, 0)
                $0.plank(RockVector(0.4, 0.04, 0), RockVector(0.62, 0.055, 0.01), 0.028, 0.02, 4, torn: SIMD2(0, 1.6), strips: 3)
            },
            make(4, 0.42) { $0.shield(0.4, 0, 4, 7, boss: true) },
            make(5, 1.0) { d in let path = wander(&d); d.tube(path, 0.014, 7, 2, twist: 130) },
            make(6, 0.7) { $0.sack(0.52, 0.33, 0.035) },
            make(7, 1.1) { $0.plank(RockVector(-1.0, 0.05, 0), RockVector(0.55, 0.06, 0), 0.12, 0.11, 0, torn: SIMD2(0, 2.2), strips: 4) },
            make(8, 0.45) { arrows(&$0) },
            make(9, 0.42) { $0.shield(0.38, 3, 7, 7, boss: false) },
            make(10, 0.7) { hatch(&$0) },
            make(11, 0.6) { coil(&$0) },
            make(12, 1.0) {
                $0.tube([RockVector(-0.95, 0.02, 0), RockVector(-0.1, 0.028, 0.02), RockVector(0.6, 0.02, 0)], 0.016, 7, 0)
                $0.tube([RockVector(0.6, 0.02, 0), RockVector(0.7, 0.02, 0), RockVector(0.88, 0.018, 0)], 0.017, 5, 1, sharp: true)
            },
            make(13, 0.55) { $0.sack(0.30, 0.38, 0.05) },
        ]
    }

}

#if ROCKS_LAB
extension Rocks {
    func spots() -> [(String, SIMD3<Float>, SIMD3<Float>, Float, Float)] { lab }
}
#endif

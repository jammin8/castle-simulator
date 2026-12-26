import Metal
import QuartzCore
import SceneKit
import simd

struct Flame {
    var key: Int
    var place: SIMD3<Float>
    var lean = SIMD3<Float>.zero
    var tone: SIMD3<Float>
    var reach: Float
    var width: Float = 0.12
    var clear: Float = 0.35
    var core: Float?
    var shaded = true
    var stay: Float = 0.005
}

final class FlameShape {
    let points: MTLBuffer, order: MTLBuffer
    let rows: MTLBuffer?, rig: MTLTexture?
    fileprivate(set) var chunks: [FlameField.Chunk]
    let low: SIMD3<Float>, high: SIMD3<Float>
    let triangles: Int

    init?(points: [SIMD3<Float>], order: [UInt32], rows: [SIMD2<Float>]? = nil, rig: MTLTexture? = nil, bounds: (SIMD3<Float>, SIMD3<Float>)? = nil) {
        let device = FlameField.shared.device
        guard !points.isEmpty, order.count > 2 else { return nil }
        var list = order, parts: [FlameField.Chunk] = []
        if let bounds {
            (low, high) = bounds
            parts = [FlameField.Chunk(low: low, high: high, first: 0, count: order.count)]
        } else {
            (list, parts) = FlameField.gather(points, order)
            low = parts.reduce(SIMD3(repeating: .infinity)) { simd_min($0, $1.low) }
            high = parts.reduce(SIMD3(repeating: -.infinity)) { simd_max($0, $1.high) }
        }
        var packed = [Float]()
        packed.reserveCapacity(points.count * 3)
        for p in points { packed.append(p.x); packed.append(p.y); packed.append(p.z) }
        guard let a = device.makeBuffer(bytes: packed, length: packed.count * 4, options: .storageModeShared),
              let b = device.makeBuffer(bytes: list, length: list.count * 4, options: .storageModeShared) else { return nil }
        (self.points, self.order, chunks, triangles, self.rig) = (a, b, parts, list.count / 3, rig)
        self.rows = rows.flatMap { device.makeBuffer(bytes: $0, length: $0.count * 8, options: .storageModeShared) }
    }
}

struct FlamePose {
    var offset = SIMD3<Float>.zero
    var phase: Float = 0
    var shown = true
}

struct FlameMan {
    var place: SIMD4<Float>
    var gait: SIMD4<Float>
}

private final class FlameBinder: NSObject, SCNNodeRendererDelegate {
    func renderNode(_ node: SCNNode, renderer: SCNRenderer, arguments: [String: Any]) {
        guard let encoder = renderer.currentRenderCommandEncoder else { return }
        FlameField.shared.bind(encoder)
    }
}

final class FlameField {
    static let shared = FlameField()
    static let most = 128, slots = 24, side = 256, wide = 96, listed = 16
    static let cell: Float = 8
    static let origin = SIMD2<Float>(-384, -424)
    static let rowsAt = 48, rowSize = 80
    static var cellsAt: Int { rowsAt + most * rowSize }
    static var length: Int { cellsAt + wide * wide * listed }
    static let menMost = 4096

    struct Tally {
        var flames = 0, drawn = 0, still = 0, men = 0, shapes = 0, chunks = 0, triangles = 0, crowded = 0, cost = 0.0
    }

    struct Chunk {
        var low: SIMD3<Float>, high: SIMD3<Float>
        var first: Int, count: Int
        var cell = SIMD3<Int32>.zero, print = 0
    }

    private final class Slot {
        var key: Int?
        var shade: Float = 0
        var place = SIMD3<Float>(repeating: .infinity)
        var near: Float = 0
        var far: Float = 1
        var stillAt = SIMD3<Float>(repeating: .infinity)
        var drawnAt = -1
        var wanted = false
        var goal = (place: SIMD3<Float>(repeating: .infinity), near: Float(-1), far: Float(0))
        func aim(_ f: Flame) {
            if simd_distance(goal.place, f.place) > f.stay { goal.place = f.place }
            if abs(goal.near - f.clear) > 0.1 * f.clear || f.reach > goal.far || f.reach < goal.far * 0.6 {
                (goal.near, goal.far) = (f.clear, f.reach * 1.1)
                stillAt = SIMD3(repeating: .infinity)
            }
        }
    }

    private struct Need {
        var slot: Int, flame: Int, weight: Float
    }

    let device: MTLDevice
    private(set) var tally = Tally()
    private let book: MTLBuffer
    private let pages: [MTLBuffer]
    private let crowds: [MTLBuffer]
    private let turns = DispatchSemaphore(value: 3)
    private var turn = 0
    private var picture = 0
    private let dark: MTLTexture
    private let chart: MTLTexture
    private let chartFaces: MTLTexture
    private let tiles: MTLBuffer
    private let tile: MTLComputePipelineState
    private let spread: MTLComputePipelineState
    private let still: MTLTexture
    private let darkFaces: [MTLTexture]
    private let stillFaces: [MTLTexture]
    private let solid: MTLRenderPipelineState
    private let body: MTLRenderPipelineState
    private let rigged: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private var seats = (0..<FlameField.slots).map { _ in Slot() }
    private var flames: [Flame] = []
    private var burning: [Flame] = []
    private var watched = SIMD3<Float>.zero
    private var folk: [FlameMan] = []
    private var offers: [String: [Flame]] = [:]
    private var ranks: [String: Int] = [:]
    private var fresh = false
    private var eye = SIMD3<Float>.zero
    private var men: [FlameMan] = []
    private var shapes: [Int: FlameShape] = [:]
    private var poses: [Int: FlamePose] = [:]
    private var posed: [Int: FlamePose] = [:]
    private let worker = DispatchQueue(label: "flames", qos: .userInteractive)
    private let idle = DispatchSemaphore(value: 1)
    private var last: Double?
    private var stood = SIMD3<Float>(repeating: .infinity)
    private var calm: [Int: Float] = [:]
    private var steady: [Int: Float] = [:]
    private var age = 0
    private let binder = FlameBinder()
    private var home: MTLResidencySet?
    private var housed: ObjectIdentifier?
    private let reader = DispatchQueue(label: "flame shapes", qos: .utility)
    private var reading = Set<Int>()
    private let door = NSLock()
    private(set) var binds = 0
    var queue: MTLCommandQueue?
    private static var mark: UInt8 = 0
    private(set) var newcomers: [String] = []
    private(set) var adoptions = 0
    var perPicture = 8
    var always = 4

    var address: SCNVector4 {
        let a = book.gpuAddress
        return SCNVector4(CGFloat(a & 0xffff), CGFloat(a >> 16 & 0xffff), CGFloat(a >> 32 & 0xffff), CGFloat(a >> 48))
    }

    init(device: MTLDevice = MTLCreateSystemDefaultDevice()!) {
        self.device = device
        book = device.makeBuffer(length: Self.length, options: .storageModePrivate)!
        book.label = "flame book"
        pages = (0..<3).map { _ in device.makeBuffer(length: Self.length, options: .storageModeShared)! }
        crowds = (0..<3).map { _ in device.makeBuffer(length: Self.menMost * MemoryLayout<FlameMan>.stride, options: .storageModeShared)! }
        let d = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .depth16Unorm, size: Self.side, mipmapped: false)
        d.textureType = .typeCubeArray
        d.arrayLength = Self.slots
        d.usage = [.renderTarget, .shaderRead, .pixelFormatView]
        d.storageMode = .private
        dark = device.makeTexture(descriptor: d)!
        still = device.makeTexture(descriptor: d)!
        dark.label = "flame shadows"
        still.label = "flame shadows, standing"
        let c = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .rg16Unorm, size: Self.side / 8, mipmapped: false)
        c.textureType = .typeCubeArray
        c.arrayLength = Self.slots
        c.usage = [.shaderRead, .shaderWrite, .pixelFormatView]
        c.storageMode = .private
        chart = device.makeTexture(descriptor: c)!
        chart.label = "flame shadow chart"
        chartFaces = chart.makeTextureView(pixelFormat: .rg16Unorm, textureType: .type2DArray, levels: 0..<1, slices: 0..<Self.slots * 6)!
        tiles = device.makeBuffer(length: Self.slots * 6 * 38 * 38 * 8, options: .storageModePrivate)!
        func faces(_ t: MTLTexture) -> [MTLTexture] {
            (0..<Self.slots).map { t.makeTextureView(pixelFormat: .depth16Unorm, textureType: .type2DArray, levels: 0..<1, slices: $0 * 6..<$0 * 6 + 6)! }
        }
        darkFaces = faces(dark)
        stillFaces = faces(still)
        let library = try! device.makeLibrary(source: Self.casters + Self.charts, options: nil)
        func pipeline(_ name: String) -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.label = "flame " + name
            p.vertexFunction = library.makeFunction(name: name)
            p.depthAttachmentPixelFormat = .depth16Unorm
            p.inputPrimitiveTopology = .triangle
            return try! device.makeRenderPipelineState(descriptor: p)
        }
        solid = pipeline("flameSolid")
        tile = try! device.makeComputePipelineState(function: library.makeFunction(name: "flameTile")!)
        spread = try! device.makeComputePipelineState(function: library.makeFunction(name: "flameSpread")!)
        body = pipeline("flameBody")
        rigged = pipeline("flameRigged")
        let s = MTLDepthStencilDescriptor()
        s.depthCompareFunction = .less
        s.isDepthWriteEnabled = true
        depth = device.makeDepthStencilState(descriptor: s)!
        if let queue = device.makeCommandQueue(), let commands = queue.makeCommandBuffer(), let fill = commands.makeBlitCommandEncoder() {
            fill.fill(buffer: book, range: 0..<Self.length, value: 255)
            fill.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
        }
    }

    func join(_ eye: SCNNode, _ queue: MTLCommandQueue?) {
        self.queue = queue
        let node = SCNNode()
        node.name = "flame binder"
        node.rendererDelegate = binder
        node.renderingOrder = -100_000
        node.simdPosition = SIMD3(0, 0, -2)
        eye.addChildNode(node)
    }

    private func house(_ queue: MTLCommandQueue) {
        guard housed != ObjectIdentifier(queue) else { return }
        housed = ObjectIdentifier(queue)
        if home == nil, let set = try? device.makeResidencySet(descriptor: MTLResidencySetDescriptor()) {
            set.addAllocation(book)
            set.addAllocation(dark)
            set.addAllocation(chart)
            set.commit()
            set.requestResidency()
            home = set
        }
        if let home { queue.addResidencySet(home) }
    }

    func bind(_ encoder: MTLRenderCommandEncoder) {
        binds += 1
        encoder.useResource(book, usage: .read, stages: .fragment)
        encoder.useResource(dark, usage: .read, stages: .fragment)
        encoder.useResource(chart, usage: .read, stages: .fragment)
    }

    func light(_ flames: [Flame], eye: SIMD3<Float>) {
        self.eye = eye
        offer("sky", flames)
        if let queue { draw(queue, time: CACurrentMediaTime()) }
    }

    func offer(_ name: String, _ flames: [Flame]) {
        let rank = ranks[name] ?? ranks.count
        ranks[name] = rank
        offers[name] = flames.map { var f = $0; f.key = f.key & 0xffffffff | rank << 32; return f }
        fresh = true
    }

    private func settle() {
        guard fresh else { return }
        fresh = false
        var seen = Set<Int>()
        let all = offers.values.joined().filter { $0.tone.max() > 0.001 && $0.reach > $0.clear && seen.insert($0.key).inserted }
        burning = Array(all.sorted { $0.tone.max() * $0.reach > $1.tone.max() * $1.reach }.prefix(Self.most - 1))
    }

    var list: [String] {
        let names = Dictionary(uniqueKeysWithValues: ranks.map { ($1, $0) }), held = Dictionary(uniqueKeysWithValues: seats.compactMap { s in s.key.map { ($0, s.shade) } })
        return burning.map { f in String(format: "%@ %d at %.1f %.1f %.1f  strength %.1f  reach %.1f  width %.2f  shadow %@", names[f.key >> 32] ?? "?", f.key & 0xffffffff, f.place.x, f.place.y, f.place.z, f.tone.max(), f.reach, f.width, held[f.key].map { String(format: "%.1f", $0) } ?? "none") }
    }

    func offered(_ name: String) -> [Flame] { offers[name] ?? [] }

    func people(_ men: [FlameMan]) { (self.men, age) = (men, 0) }

    func place(_ key: Int, _ shape: FlameShape?) {
        worker.async { [self] in
            let old = shapes[key]
            shapes[key] = shape
            guard old?.rig == nil, shape?.rig == nil else { return }
            let was = Dictionary((old?.chunks ?? []).map { ($0.cell, $0) }, uniquingKeysWith: { a, _ in a })
            let now = Dictionary((shape?.chunks ?? []).map { ($0.cell, $0) }, uniquingKeysWith: { a, _ in a })
            for (cell, c) in now where was[cell]?.print != c.print { stale(c.low, c.high) }
            for (cell, c) in was where now[cell]?.print != c.print { stale(c.low, c.high) }
        }
    }

    @discardableResult
    func cast(_ key: Int, _ make: @escaping () -> (points: [SIMD3<Float>], order: [UInt32])) -> Bool {
        guard reading.insert(key).inserted else { return false }
        reader.async { [self] in
            let mesh = make()
            let made = FlameShape(points: mesh.points, order: mesh.order)
            place(key, made)
            DispatchQueue.main.async { self.reading.remove(key) }
        }
        return true
    }

    func pose(_ key: Int, _ pose: FlamePose) { posed[key] = pose }

    func stir(_ at: SIMD3<Float>, _ radius: Float) { worker.async { [self] in stale(at - radius, at + radius) } }

    private func stale(_ low: SIMD3<Float>, _ high: SIMD3<Float>) {
        for seat in seats where simd_distance(simd_clamp(seat.place, low, high), seat.place) < seat.far { seat.stillAt = SIMD3(repeating: .infinity) }
    }

    private func weight(_ f: Flame) -> Float {
        f.tone.max() / max(simd_distance_squared(f.place, watched), 9)
    }

    private func seat(_ dt: Float) {
        let held = Dictionary(uniqueKeysWithValues: seats.enumerated().compactMap { i, s in s.key.map { ($0, i) } })
        var ranked: [(Int, Float)] = []
        for (i, f) in flames.enumerated() where f.shaded && f.tone.max() > 0.01 {
            ranked.append((i, weight(f) * (held[f.key] == nil ? 1 : 1.4)))
        }
        ranked.sort { $0.1 > $1.1 }
        let best = ranked.prefix(Self.slots).map(\.0)
        let wanted = Set(best.map { flames[$0].key })
        let fade = min(1, dt / 0.4)
        for s in seats {
            s.wanted = s.key.map { wanted.contains($0) } ?? false
            guard s.key != nil else { continue }
            if s.wanted { if s.drawnAt >= 0 { s.shade = min(1, s.shade + fade) } } else { s.shade = max(0, s.shade - fade) }
            if !s.wanted && s.shade == 0 { s.key = nil }
        }
        for i in best where held[flames[i].key] == nil {
            guard let s = seats.first(where: { $0.key == nil }) else { break }
            s.key = flames[i].key
            s.shade = dt >= 0.4 ? 1 : 0
            s.stillAt = SIMD3(repeating: .infinity)
            s.drawnAt = -1
            s.goal = (SIMD3(repeating: .infinity), -1, 0)
            s.wanted = true
        }
    }

    private func write(_ page: MTLBuffer) {
        let base = page.contents()
        base.storeBytes(of: SIMD4<Float>(Self.origin.x, Self.origin.y, 1 / Self.cell, Float(Self.wide)), as: SIMD4<Float>.self)
        base.storeBytes(of: dark.gpuResourceID, toByteOffset: 32, as: MTLResourceID.self)
        base.storeBytes(of: chart.gpuResourceID, toByteOffset: 40, as: MTLResourceID.self)
        let rows = (base + Self.rowsAt).bindMemory(to: SIMD4<Float>.self, capacity: Self.most * 5)
        let cells = (base + Self.cellsAt).bindMemory(to: SIMD4<UInt32>.self, capacity: Self.wide * Self.wide)
        for i in 0..<Self.wide * Self.wide { cells[i] = SIMD4(repeating: .max) }
        let chart = Dictionary(uniqueKeysWithValues: seats.enumerated().compactMap { i, s in s.key.map { ($0, i) } })
        let bytes = UnsafeMutableRawPointer(cells).bindMemory(to: UInt8.self, capacity: Self.wide * Self.wide * Self.listed)
        var filled = [UInt8](repeating: 0, count: Self.wide * Self.wide)
        var best = [Float](repeating: 0, count: Self.wide * Self.wide * Self.listed)
        var loose = UInt32.max, looseCount = 0, crowded = 0
        let size = Float(Self.wide)
        for (i, f) in flames.enumerated() {
            let s = chart[f.key]
            let drawn = s.map { seats[$0].drawnAt >= 0 } ?? false
            rows[i * 5] = SIMD4(f.place, max(1e-4, f.core ?? f.width * f.width))
            rows[i * 5 + 1] = SIMD4(f.tone, 1 / (f.reach * f.reach))
            rows[i * 5 + 2] = SIMD4(f.lean, f.width * 0.5)
            rows[i * 5 + 3] = .zero
            rows[i * 5 + 4] = .zero
            if drawn, let seat = s.map({ seats[$0] }) {
                rows[i * 5 + 3] = SIMD4(Float(s!), seat.shade, seat.near, seat.far / (seat.far - seat.near))
                rows[i * 5 + 4] = SIMD4(seat.place, 0)
            }
            let a = (SIMD2(f.place.x, f.place.z) - f.reach - Self.origin) / Self.cell
            let b = (SIMD2(f.place.x, f.place.z) + f.reach - Self.origin) / Self.cell
            if a.x < 0 || a.y < 0 || b.x >= size || b.y >= size {
                if looseCount < 4 {
                    loose = loose & ~(255 << UInt32(8 * looseCount)) | UInt32(i) << UInt32(8 * looseCount)
                    looseCount += 1
                }
                continue
            }
            for z in Int(a.y)...Int(b.y) {
                for x in Int(a.x)...Int(b.x) {
                    let low = Self.origin + SIMD2(Float(x), Float(z)) * Self.cell
                    let near = simd_clamp(SIMD2(f.place.x, f.place.z), low, low + Self.cell)
                    let dd = simd_distance_squared(near, SIMD2(f.place.x, f.place.z))
                    guard dd < f.reach * f.reach else { continue }
                    let k = z * Self.wide + x, n = Int(filled[k])
                    let worth = (steady[f.key] ?? f.tone.max()) * min(1, 1.8 - 1.8 * dd / (f.reach * f.reach)) / (dd + 4)
                    var at = n
                    if n >= Self.listed {
                        crowded += 1
                        at = 0
                        for j in 1..<Self.listed where best[k * Self.listed + j] < best[k * Self.listed + at] { at = j }
                        guard best[k * Self.listed + at] < worth else { continue }
                    } else {
                        filled[k] = UInt8(n + 1)
                    }
                    bytes[k * Self.listed + at] = UInt8(i)
                    best[k * Self.listed + at] = worth
                }
            }
        }
        for k in 0..<Self.wide * Self.wide where filled[k] > 1 {
            let at = k * Self.listed, n = Int(filled[k])
            let row = (0..<n).map { (bytes[at + $0], best[at + $0]) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : flames[Int($0.0)].key < flames[Int($1.0)].key }
            for j in 0..<n { bytes[at + j] = row[j].0 }
        }
        base.storeBytes(of: SIMD4<UInt32>(loose, UInt32(flames.count), 0, 0), toByteOffset: 16, as: SIMD4<UInt32>.self)
        tally.crowded = crowded
        tally.flames = flames.count
    }

    func draw(_ queue: MTLCommandQueue, time: Double, wait: Bool = false) {
        guard idle.wait(timeout: wait ? .distantFuture : .now()) == .success else { return }
        house(queue)
        settle()
        age += 1
        let (now, from, crowd, set) = (burning, eye, age > 2 ? [] : men, posed)
        worker.async { [self] in
            (flames, watched, folk, poses) = (now, from, crowd, set)
            paint(queue, time)
            idle.signal()
        }
        if wait { worker.sync {} }
    }

    private func paint(_ queue: MTLCommandQueue, _ time: Double) {
        let from = CACurrentMediaTime()
        turns.wait()
        turn = (turn + 1) % 3
        picture += 1
        let dt = last.map { Float(time - $0) } ?? 1
        last = time
        let cut = simd_distance(watched, stood) > 15
        stood = watched
        let gone = Set(calm.keys).subtracting(flames.map(\.key))
        for key in gone { calm[key] = nil; steady[key] = nil }
        for f in flames { calm[f.key] = calm[f.key].map { $0 + (f.tone.max() - $0) * 0.01 } ?? f.tone.max() }
        for f in flames {
            let now = calm[f.key]!, was = steady[f.key] ?? 0
            if abs(now - was) > 0.3 * was { steady[f.key] = now }
        }
        seat(cut || dt < 0 || dt > 0.5 ? 1 : dt)
        guard let commands = queue.makeCommandBuffer() else { turns.signal(); return }
        commands.label = "flames"
        let gate = turns
        commands.addCompletedHandler { _ in gate.signal() }
        cast(commands)
        write(pages[turn])
        if let copy = commands.makeBlitCommandEncoder() {
            copy.copy(from: pages[turn], sourceOffset: 0, to: book, destinationOffset: 0, size: Self.length)
            copy.endEncoding()
        }
        commands.commit()
        tally.cost = CACurrentMediaTime() - from
    }

    private func cast(_ commands: MTLCommandBuffer) {
        let chart = Dictionary(uniqueKeysWithValues: flames.enumerated().map { ($1.key, $0) })
        var needs: [Need] = []
        for (i, s) in seats.enumerated() {
            guard let key = s.key, let f = chart[key] else { continue }
            let flame = flames[f]
            var w = weight(flame) * Float(min(60, picture - s.drawnAt))
            if s.drawnAt < 0 { w = .infinity }
            needs.append(Need(slot: i, flame: f, weight: w))
        }
        let strong = Set(needs.sorted { weight(flames[$0.flame]) > weight(flames[$1.flame]) }.prefix(always).map(\.slot))
        needs.sort { (strong.contains($0.slot) || $0.weight == .infinity ? 1 : 0, $0.weight) > (strong.contains($1.slot) || $1.weight == .infinity ? 1 : 0, $1.weight) }
        needs = Array(needs.prefix(max(perPicture, needs.prefix { $0.weight == .infinity }.count)))
        let page = crowds[turn].contents().bindMemory(to: FlameMan.self, capacity: Self.menMost)
        var used = 0, tris = 0, count = 0, stands = 0
        for need in needs {
            let s = seats[need.slot], f = flames[need.flame]
            let first = used
            s.aim(f)
            let (at, clear, deep) = s.goal
            let far = min(f.reach * f.reach, f.tone.max() / 0.05)
            for m in folk {
                let q = SIMD3(m.place.x, m.place.y + 0.95, m.place.z) - at
                let d = simd_length_squared(q)
                guard d < far, d > 0.2 else { continue }
                let a = simd_abs(q)
                for face in 0..<6 {
                    let axis = face >> 1, deep = (face & 1 == 0 ? q[axis] : -q[axis]) + 1.3
                    let across = max(axis == 0 ? 0 : a.x, axis == 1 ? 0 : a.y, axis == 2 ? 0 : a.z) - 1.3
                    guard deep > 0, across <= deep, used < Self.menMost else { continue }
                    page[used] = m
                    page[used].gait.w += Float(face * 4)
                    used += 1
                }
            }
            let fixed = s.stillAt == at, steady = s.place == at
            var info = FlamePass(place: SIMD4(at, deep), range: SIMD4(clear, deep / (deep - clear), 0, 0))
            let near = shapes.filter { key, shape in
                let pose = poses[key] ?? FlamePose()
                let gap = simd_distance_squared(simd_clamp(at, shape.low + pose.offset, shape.high + pose.offset), at)
                return pose.shown && gap < (shape.rig == nil ? deep * deep : far)
            }
            func open(_ target: MTLTexture, _ load: MTLLoadAction) -> MTLRenderCommandEncoder? {
                let p = MTLRenderPassDescriptor()
                p.depthAttachment.texture = target
                p.depthAttachment.loadAction = load
                p.depthAttachment.clearDepth = 1
                p.depthAttachment.storeAction = .store
                p.renderTargetArrayLength = 6
                let e = commands.makeRenderCommandEncoder(descriptor: p)
                e?.label = "flame shadow"
                e?.setDepthStencilState(depth)
                e?.setCullMode(.none)
                e?.setVertexBytes(&info, length: MemoryLayout<FlamePass>.stride, index: 1)
                return e
            }
            func parts(_ e: MTLRenderCommandEncoder, _ shape: FlameShape, _ offset: SIMD3<Float>) {
                for c in shape.chunks {
                    let low = c.low + offset, high = c.high + offset
                    guard simd_distance_squared(simd_clamp(at, low, high), at) < deep * deep else { continue }
                    for face in 0..<6 where Self.sees(face, at, low, high) {
                        e.drawIndexedPrimitives(type: .triangle, indexCount: c.count, indexType: .uint32, indexBuffer: shape.order, indexBufferOffset: c.first * 4, instanceCount: 1, baseVertex: 0, baseInstance: face)
                        tris += c.count / 3
                        count += 1
                    }
                }
            }
            func stone(_ e: MTLRenderCommandEncoder) {
                e.setRenderPipelineState(solid)
                for (_, shape) in near where shape.rig == nil {
                    e.setVertexBuffer(shape.points, offset: 0, index: 0)
                    parts(e, shape, .zero)
                }
            }
            func engines(_ e: MTLRenderCommandEncoder) {
                var first = true
                for (key, shape) in near {
                    guard let rig = shape.rig, let rows = shape.rows else { continue }
                    if first { e.setRenderPipelineState(rigged); first = false }
                    let pose = poses[key] ?? FlamePose()
                    var at = SIMD4(pose.offset, pose.phase)
                    e.setVertexBuffer(shape.points, offset: 0, index: 0)
                    e.setVertexBuffer(rows, offset: 0, index: 2)
                    e.setVertexBytes(&at, length: 16, index: 3)
                    e.setVertexTexture(rig, index: 0)
                    parts(e, shape, pose.offset)
                }
            }
            func people(_ e: MTLRenderCommandEncoder) {
                guard used > first else { return }
                e.setRenderPipelineState(body)
                e.setVertexBuffer(crowds[turn], offset: first * MemoryLayout<FlameMan>.stride, index: 0)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 7 * 36, instanceCount: used - first)
                tris += (used - first) * 84
            }
            if steady && !fixed {
                if let e = open(stillFaces[need.slot], .clear) { stone(e); e.endEncoding() }
                s.stillAt = at
                stands += 1
            }
            if steady {
                if let b = commands.makeBlitCommandEncoder() {
                    b.copy(from: stillFaces[need.slot], to: darkFaces[need.slot])
                    b.endEncoding()
                }
                if used > first || near.contains(where: { $0.value.rig != nil }), let e = open(darkFaces[need.slot], .load) {
                    engines(e)
                    people(e)
                    e.endEncoding()
                }
            } else if let e = open(darkFaces[need.slot], .clear) {
                stone(e)
                engines(e)
                people(e)
                e.endEncoding()
            }
            (s.place, s.near, s.far) = (at, clear, deep)
            s.drawnAt = picture
        }
        if !needs.isEmpty, let e = commands.makeComputeCommandEncoder() {
            e.label = "flame shadow chart"
            let jobs = needs.map { SIMD4(Float($0.slot), seats[$0.slot].near, seats[$0.slot].far / (seats[$0.slot].far - seats[$0.slot].near), 0) }
            e.setBytes(jobs, length: jobs.count * 16, index: 0)
            e.setBuffer(tiles, offset: 0, index: 1)
            e.setComputePipelineState(tile)
            e.setTexture(dark, index: 0)
            e.dispatchThreads(MTLSize(width: 38, height: 38, depth: 6 * jobs.count), threadsPerThreadgroup: MTLSize(width: 19, height: 19, depth: 1))
            e.setComputePipelineState(spread)
            e.setTexture(chartFaces, index: 0)
            e.dispatchThreads(MTLSize(width: Self.side / 8, height: Self.side / 8, depth: 6 * jobs.count), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            e.endEncoding()
        }
        tally.drawn = needs.count
        tally.still = stands
        tally.men = used
        tally.chunks = count
        tally.shapes = shapes.count
        tally.triangles = tris
    }

    private static func sees(_ face: Int, _ eye: SIMD3<Float>, _ low: SIMD3<Float>, _ high: SIMD3<Float>) -> Bool {
        let axis = face / 2, plus = face % 2 == 0
        let a = low - eye, b = high - eye
        let deep = plus ? b[axis] : -a[axis]
        guard deep > 0 else { return false }
        for k in 0..<3 where k != axis {
            if a[k] > deep || b[k] < -deep { return false }
        }
        return true
    }
}

private struct FlamePass {
    var place: SIMD4<Float>
    var range: SIMD4<Float>
}

extension FlameField {
    static let casters = """
    #include <metal_stdlib>
    using namespace metal;
    struct Pass { float4 place; float4 range; };
    struct Out { float4 position [[position]]; uint face [[render_target_array_index]]; };
    static float4 flameFace(float3 d, uint face, float4 range) {
        float3 q;
        if (face == 0) { q = float3(-d.z, d.y, d.x); }
        else if (face == 1) { q = float3(d.z, d.y, -d.x); }
        else if (face == 2) { q = float3(d.x, -d.z, d.y); }
        else if (face == 3) { q = float3(d.x, d.z, -d.y); }
        else if (face == 4) { q = float3(d.x, d.y, d.z); }
        else { q = float3(-d.x, d.y, -d.z); }
        return float4(q.xy, (q.z - range.x) * range.y, q.z);
    }
    vertex Out flameSolid(uint v [[vertex_id]], uint face [[instance_id]], const device packed_float3* points [[buffer(0)]], constant Pass& pass [[buffer(1)]]) {
        Out o;
        o.position = flameFace(float3(points[v]) - pass.place.xyz, face, pass.range);
        o.face = face;
        return o;
    }
    vertex Out flameRigged(uint v [[vertex_id]], uint face [[instance_id]], const device packed_float3* points [[buffer(0)]], constant Pass& pass [[buffer(1)]], const device packed_float2* rows [[buffer(2)]], constant float4& at [[buffer(3)]], texture2d<float> rig [[texture(0)]]) {
        Out o;
        float2 pack = float2(rows[v]);
        uint row = uint(pack.x + 0.5), side = uint(at.w + 0.5) * 4;
        float4 a = rig.read(uint2(side, row)), b = rig.read(uint2(side + 1, row)), c = rig.read(uint2(side + 2, row)), d = rig.read(uint2(side + 3, row));
        float3 p = float3(points[v]);
        float turn = d.w * pack.y, s = sin(turn), k = cos(turn);
        p.xz = float2(p.x * k - p.z * s, p.x * s + p.z * k) * (1.0 - 0.3 * pack.y * saturate(abs(turn)));
        p.yz += d.yz * pack.y;
        float4 q = float4(p, 1.0);
        o.position = flameFace(float3(dot(a, q), dot(b, q), dot(c, q)) + at.xyz - pass.place.xyz, face, pass.range);
        o.face = face;
        return o;
    }
    struct Man { float4 place; float4 gait; };
    constant float3 flameMiddle[7] = { float3(-0.10, 0.43, 0), float3(0.10, 0.43, 0), float3(0, 1.17, 0), float3(0, 1.62, 0.02), float3(-0.30, 0.95, 0.22), float3(0.34, 1.12, 0.10), float3(0.34, 1.15, 0.14) };
    constant float3 flameHalf[7] = { float3(0.075, 0.43, 0.09), float3(0.075, 0.43, 0.09), float3(0.21, 0.33, 0.13), float3(0.10, 0.14, 0.12), float3(0.25, 0.36, 0.03), float3(0.06, 0.28, 0.06), float3(0.017, 1.05, 0.017) };
    constant uchar flameBox[36] = { 0,1,2, 2,1,3, 4,6,5, 5,6,7, 0,4,1, 1,4,5, 2,3,6, 6,3,7, 0,2,4, 4,2,6, 1,5,3, 3,5,7 };
    vertex Out flameBody(uint v [[vertex_id]], uint k [[instance_id]], const device Man* men [[buffer(0)]], constant Pass& pass [[buffer(1)]]) {
        Out o;
        Man m = men[k];
        uint face = uint(m.gait.w) >> 2, part = v / 36, corner = flameBox[v % 36];
        float kind = float(uint(m.gait.w) & 3u);
        float3 sign = float3(corner & 1 ? 1.0 : -1.0, corner & 2 ? 1.0 : -1.0, corner & 4 ? 1.0 : -1.0);
        float3 p = flameMiddle[part] + flameHalf[part] * sign;
        float swing = sin(m.gait.x * 6.2832) * m.gait.y;
        if (part < 2) { float a = part == 0 ? swing : -swing; float down = 0.86 - p.y; p.z += down * a * 0.55; p.y += (1.0 - cos(a * 0.55)) * down; }
        if (part == 4) { p *= kind > 1.5 ? 0.0 : 1.0; }
        if (part == 6) { p *= kind > 0.5 ? 0.0 : 1.0; }
        if (part == 5) { p.z += swing * 0.12; }
        p *= m.gait.z;
        float s = sin(m.place.w), c = cos(m.place.w);
        float3 w = m.place.xyz + float3(p.x * c + p.z * s, p.y, p.z * c - p.x * s);
        o.position = flameFace(w - pass.place.xyz, face, pass.range);
        o.face = face;
        return o;
    }
    """

    static let charts = """

    static float3 flameWay(uint face, float2 a) {
        switch (face) {
        case 0: return float3(1.0, -a.y, -a.x);
        case 1: return float3(-1.0, -a.y, a.x);
        case 2: return float3(a.x, 1.0, a.y);
        case 3: return float3(a.x, -1.0, -a.y);
        case 4: return float3(a.x, -a.y, 1.0);
        default: return float3(-a.x, -a.y, -1.0);
        }
    }
    kernel void flameTile(constant float4* jobs [[buffer(0)]], device float2* tiles [[buffer(1)]], depthcube_array<float> dark [[texture(0)]], uint3 at [[thread_position_in_grid]]) {
        constexpr sampler raw(coord::normalized, filter::nearest);
        float4 job = jobs[at.z / 6];
        uint face = at.z % 6;
        float low = 1.0, high = 0.0;
        for (int y = 0; y < 4; ++y) {
            for (int x = 0; x < 4; ++x) {
                float2 a = ((float2(at.xy) - 3.0) * 8.0 + float2(x, y) * 2.0 + 1.0) / 128.0 - 1.0;
                float4 b = dark.gather(raw, flameWay(face, a), uint(job.x));
                float out = max(1.0, max(abs(a.x), abs(a.y)));
                if (out > 1.0) { b = job.z - (job.z - b) * out; }
                low = min(low, min(min(b.x, b.y), min(b.z, b.w)));
                high = max(high, max(max(b.x, b.y), max(b.z, b.w)));
            }
        }
        tiles[(at.z * 38 + at.y) * 38 + at.x] = float2(low, high);
    }
    kernel void flameSpread(constant float4* jobs [[buffer(0)]], const device float2* tiles [[buffer(1)]], texture2d_array<float, access::write> chart [[texture(0)]], uint3 at [[thread_position_in_grid]]) {
        float2 o = float2(1.0, 0.0);
        for (uint y = 0; y < 7; ++y) {
            for (uint x = 0; x < 7; ++x) {
                float2 b = tiles[(at.z * 38 + at.y + y) * 38 + at.x + x];
                o = float2(min(o.x, b.x), max(o.y, b.y));
            }
        }
        chart.write(float4(o, 0.0, 0.0), at.xy, uint(jobs[at.z / 6].x) * 6 + at.z % 6);
    }
    """

    static var own = !CommandLine.arguments.contains("--flames=scenekit")

    static let sceneLight = "float3 sceneLight = _light.intensity.rgb * (_light._att * M_1_PI_F);\n"

    static let arguments = "\nfloat4 flameAt;\n"

    static let library = """


    struct FlameRow { float4 place; float4 tone; float4 lean; float4 map; float4 seat; };
    struct FlameBook { float4 frame; uint4 loose; depthcube_array<float> dark; texturecube_array<float> chart; FlameRow rows[\(most)]; uint4 cells[\(wide * wide)]; };
    struct FlameSum { float3 diffuse; float3 gloss; float3 through; };
    constexpr sampler flameEdge(coord::normalized, filter::linear, compare_func::less_equal);
    constexpr sampler flameRaw(coord::normalized, filter::nearest);
    static float flameLevel(float3 to, float3 flat, float stand, float z, float near, float scale) {
        float fall = dot(flat, to);
        float deep = fall * stand > 1e-6 ? min(z, stand / fall * max(abs(to.x), max(abs(to.y), abs(to.z)))) : z;
        deep = max(deep, near * 1.001);
        return (deep - near) * scale / deep - 0.0004;
    }
    static float flameSum4(float x) { x += quad_shuffle_xor(x, ushort(1)); return x + quad_shuffle_xor(x, ushort(2)); }
    static float flameTop4(float x) { x = max(x, quad_shuffle_xor(x, ushort(1))); return max(x, quad_shuffle_xor(x, ushort(2))); }
    static float flameShadow(constant FlameBook& book, constant FlameRow& row, float3 from, float3 flat, float coarse, float slack, float minor, int me) {
        const float grain = \(2.0 / Float(side));
        float span = max(abs(from.x), max(abs(from.y), abs(from.z)));
        float3 at = from + flat * (span * grain * 1.3 + 0.015 + slack);
        float z = max(abs(at.x), max(abs(at.y), abs(at.z)));
        float near = row.map.z, scale = row.map.w;
        float q = (z - near) * scale / z - 0.0004;
        uint slot = uint(row.map.x);
        float3 way = at / z;
        float2 span2 = book.chart.sample(flameRaw, way, slot).xy;
        float sure = z <= near || span2.x >= q ? 1.0 : span2.y < q ? 0.0 : 0.5;
        float most = flameTop4(sure), least = -flameTop4(-sure);
        if (most == least && most != 0.5) { return most; }
        float hard = max(minor, smoothstep(0.25, 0.5, coarse));
        float plain = 1.0;
        if (flameTop4(hard) > 0.0) { plain = book.dark.sample_compare(flameEdge, way, slot, q); }
        if (-flameTop4(-hard) >= 1.0) { return z <= near ? 1.0 : plain; }
        float stand = dot(flat, at);
        float3 u = normalize(cross(way, abs(way.y) < 0.8 ? float3(0, 1, 0) : float3(1, 0, 0)));
        float3 w = normalize(cross(way, u));
        float widest = grain * 22.0 * rsqrt(dot(way, way));
        float reach = clamp(row.lean.w * (1.0 / near - 1.0 / z), grain * 1.5, widest);
        reach = flameTop4(clamp((1.3 * row.lean.w + length(row.lean.xyz)) * max((scale - span2.x) / (near * scale) - 1.0 / z, 0.0), grain * 1.5, reach));
        int looks = reach > grain * 8.0 ? 12 : reach > grain * 3.0 ? 8 : 4;
        float sum = 0.0, hits = 0.0;
        for (int k = me; k < looks; k += 4) {
            float ring = looks == 4 ? 1.0 : sqrt((float(k) + 0.1) / float(looks)), turn = looks == 4 ? float(k) * 1.5708 + 0.6 : float(k) * 2.39996;
            float3 to = way + (u * cos(turn) + w * sin(turn)) * (ring * reach);
            float4 b = book.dark.gather(flameRaw, to, slot);
            float4 hit = float4(b < flameLevel(to, flat, stand, z, near, scale));
            sum += dot(b, hit); hits += dot(hit, float4(1.0));
        }
        sum = flameSum4(sum); hits = flameSum4(hits);
        if (hits < 0.5) { return mix(1.0, plain, hard); }
        float gap = max((scale - sum / hits) / (near * scale) - 1.0 / z, 0.0);
        float soft = clamp(row.lean.w * gap, grain * 0.7, widest);
        if (hits > float(looks) * 4.0 - 0.5 && flameTop4(soft + length(row.lean.xyz) * gap) < reach) { return mix(0.0, plain, hard); }
        way += row.lean.xyz * gap;
        int taps = clamp(int(flameTop4(soft) / grain), 8, 24);
        float open = 0.0;
        for (int k = me; k < taps; k += 4) {
            float ring = sqrt((float(k) + 0.5) / float(taps)), turn = float(k) * 2.39996;
            float3 to = way + (u * cos(turn) + w * sin(turn)) * (ring * soft);
            to += flat * (2.0 * max(stand * (1.0 / z + gap) - dot(flat, to), 0.0));
            open += book.dark.sample_compare(flameEdge, to, slot, flameLevel(to, flat, stand, z, near, scale));
        }
        return mix(flameSum4(open) / float(taps), plain, hard);
    }
    static FlameSum flameGather(float4 where, float3 p, float3 n, float3 flat, float3 v, float3 base, float rough, float thin, float slack, float2 pixel) {
        uint4 word = uint4(where);
        constant FlameBook& book = *reinterpret_cast<constant FlameBook*>(ulong(word.x) | (ulong(word.y) << 16) | (ulong(word.z) << 32) | (ulong(word.w) << 48));
        FlameSum o;
        o.diffuse = float3(0.0); o.gloss = float3(0.0); o.through = float3(0.0);
        float3 spot = quad_broadcast(p, ushort(0));
        float2 c = (spot.xz - book.frame.xy) * book.frame.z;
        uint4 pack = uint4(0xffffffffu);
        if (c.x >= 0.0 && c.y >= 0.0 && c.x < book.frame.w && c.y < book.frame.w) { pack = book.cells[uint(c.y) * \(wide) + uint(c.x)]; }
        if ((pack.x == 0xffffffffu && book.loose.x == 0xffffffffu)) { return o; }
        uint lists[5] = { book.loose.x, pack.x, pack.y, pack.z, pack.w };
        float coarse = min(length(dfdx(p)), length(dfdy(p)));
        uint2 even = uint2(pixel) & 1u;
        int me = int(even.x + even.y * 2u);
        float alpha = max(rough * rough, 0.003), alpha2 = alpha * alpha, NoV = abs(dot(n, v)), total = 0.0;
        for (int list = 0; list < 5; ++list) {
            uint four = lists[list];
            if (four == 0xffffffffu) { if (list > 0) { break; } continue; }
            for (int i = 0; i < 4; ++i, four >>= 8) {
                uint id = four & 255u;
                if (id == 255u) { break; }
                constant FlameRow& row = book.rows[id];
                float3 l = row.place.xyz + row.lean.xyz - p;
                float dd = dot(l, l), edge = saturate(1.8 - 1.8 * dd * row.tone.w);
                l *= rsqrt(dd);
                float NoL = dot(n, l), side = dot(flat, l);
                float power = edge * edge * (3.0 - 2.0 * edge) / (dd + row.place.w);
                if (thin < 0.0) {
                    float graze = saturate(side / max(NoL * max(dot(n, flat), 0.2), 1e-4));
                    power *= side <= 0.0 ? 0.0 : graze * (1.0 + graze * (1.0 - graze));
                }
                if (thin <= 0.0 && NoL <= 0.0) { power = 0.0; }
                float worth = flameTop4(power * max(row.tone.r, row.tone.g) * max(NoL, -NoL * thin));
                if (worth <= 0.0) { continue; }
                float minor = 1.0 - smoothstep(0.15, 0.3, worth / (total + worth));
                if (row.map.y > 0.0 && worth > 0.003) { power *= mix(1.0, flameShadow(book, row, p - row.seat.xyz, side < 0.0 ? -flat : flat, coarse, slack, minor, me), row.map.y); }
                total = flameTop4(max(o.diffuse.r, o.diffuse.g) + power * max(row.tone.r, row.tone.g) * max(NoL, 0.0));
                if (power <= 0.0) { continue; }
                float3 light = row.tone.rgb * power;
                o.through += light * (saturate(-NoL) * max(thin, 0.0) * 0.5);
                NoL = saturate(NoL);
                o.diffuse += light * NoL;
                float3 h = normalize(l + v);
                float NoH = saturate(dot(n, h)), LoH = saturate(dot(l, h));
                float wide = saturate(alpha + row.lean.w * 0.5 * rsqrt(dd)), wide2 = wide * wide;
                float under = (NoH * wide2 - NoH) * NoH + 1.0;
                float turn = 1.0 - LoH, turn2 = turn * turn;
                float vis = 0.5 / (NoV * sqrt(NoL * NoL + alpha2 * (1.0 - NoL * NoL)) + NoL * sqrt(NoV * NoV + alpha2 * (1.0 - NoV * NoV)) + 1e-6);
                o.gloss += light * (base + (1.0 - base) * turn2 * turn2 * turn) * min(NoL * vis * alpha2 / (under * under), 64.0);
            }
        }
        return o;
    }

    """

    static func apply(physical: Bool, slack: Float = 0, thin: String = "-1.0") -> String {
        """

        if (scn_frame.projectionTransform[3][3] < 0.5 && flameTop4(flameGone ? 0.0 : 1.0) > 0.0) {
            float3 flamePlace = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
            float3 flameNormal = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
            float3 flameFlat = (scn_frame.inverseViewTransform * float4(_surface.geometryNormal, 0.0)).xyz;
            flameFlat = dot(flameFlat, flameFlat) > 0.01 ? normalize(flameFlat) : flameNormal;
            float3 flameView = normalize((scn_frame.inverseViewTransform * float4(_surface.view, 0.0)).xyz);
            if (dot(flameFlat, flameNormal) < 0.0) { flameFlat = -flameFlat; }
            float3 flameBase = \(physical ? "mix(float3(0.04), _surface.diffuse.rgb, _surface.metalness)" : "float3(0.04)");
            FlameSum flameHere = flameGather(flameAt, flamePlace, flameNormal, flameFlat, flameView, flameBase, \(physical ? "_surface.roughness" : "0.7"), \(thin), \(slack), in.fragmentPosition.xy);
            _surface.emission.rgb += (flameHere.diffuse + flameHere.through) * _surface.diffuse.rgb\(physical ? " * (1.0 - _surface.metalness)" : "") + flameHere.gloss;
        }
        if (flameGone) { discard_fragment(); }

        """
    }

    static func merge(_ old: String, physical: Bool, slack: Float = 0, thin: String = "-1.0") -> String {
        var text = old
        func open(_ mark: String, _ more: String) {
            if let at = text.range(of: "#pragma \(mark)") {
                text.insert(contentsOf: "\n" + more, at: at.upperBound)
            } else {
                text = "#pragma \(mark)\n" + more + text
            }
        }
        if !text.contains("#pragma body") {
            let lines = text.components(separatedBy: "\n")
            func flag(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasPrefix("#pragma transparent") || line.trimmingCharacters(in: .whitespaces).hasPrefix("#pragma opaque") }
            text = (lines.filter(flag) + ["#pragma body"] + lines.filter { !flag($0) }).joined(separator: "\n")
        }
        if let at = text.range(of: "#pragma body") {
            text.replaceSubrange(at.upperBound..., with: "\nbool flameGone = false;\n" + text[at.upperBound...].replacingOccurrences(of: "discard_fragment()", with: "flameGone = true"))
        }
        open("declaration", library)
        open("arguments", arguments)
        return text + apply(physical: physical, slack: slack, thin: thin)
    }

    static let loose: [String: Float] = ["Camp works": 0.15]

    func adopt(_ material: SCNMaterial, slack: Float = 0) {
        guard Self.own || MoonRead.works else { return }
        door.lock()
        defer { door.unlock() }
        guard material.lightingModel != .constant, material.lightingModel != .shadowOnly, objc_getAssociatedObject(material, &Self.mark) == nil else { return }
        objc_setAssociatedObject(material, &Self.mark, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        adoptions += 1
        var parts = material.shaderModifiers ?? [:]
        if parts[.surface]?.contains("flameGather") == true {
            material.setValue(NSValue(scnVector4: address), forKey: "flameAt")
            return
        }
        let thin = parts[.lightingModel]?.contains("_surface.shininess") == true ? "saturate(_surface.shininess)" : material.isDoubleSided ? "0.0" : "-1.0"
        var text = parts[.surface] ?? ""
        if Self.own { text = Self.merge(text, physical: material.lightingModel == .physicallyBased, slack: slack, thin: thin) }
        if MoonRead.works { text = MoonRead.merge(text) }
        parts[.surface] = text
        newcomers.append(material.name ?? "?")
        material.shaderModifiers = parts
        if Self.own { material.setValue(NSValue(scnVector4: address), forKey: "flameAt") }
    }

    func adopt(_ root: SCNNode) {
        root.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry else { return }
            let from = newcomers.count
            let slack = Self.loose[node.name ?? ""] ?? 0
            geometry.materials.forEach { adopt($0, slack: slack) }
            for k in from..<newcomers.count where newcomers[k] == "?" { newcomers[k] = node.name ?? node.parent?.name ?? "no name" }
            geometry.levelsOfDetail?.forEach { $0.geometry?.materials.forEach { self.adopt($0, slack: slack) } }
        }
    }

    static func gather(_ points: [SIMD3<Float>], _ order: [UInt32], cell: Float = 8) -> ([UInt32], [Chunk]) {
        var buckets: [SIMD3<Int32>: [UInt32]] = [:]
        for t in stride(from: 0, to: order.count - 2, by: 3) {
            let (a, b, c) = (order[t], order[t + 1], order[t + 2])
            let middle = (points[Int(a)] + points[Int(b)] + points[Int(c)]) / 3
            buckets[SIMD3<Int32>((middle / cell).rounded(.down)), default: []] += [a, b, c]
        }
        var out: [UInt32] = [], chunks: [Chunk] = []
        out.reserveCapacity(order.count)
        for (cell, list) in buckets {
            var hash = Hasher()
            var low = SIMD3<Float>(repeating: .infinity), high = -low
            for i in list { low = simd_min(low, points[Int(i)]); high = simd_max(high, points[Int(i)]) }
            for k in stride(from: 0, to: list.count, by: list.count > 900 ? 7 : 1) { hash.combine(SIMD3<Int32>((points[Int(list[k])] * 32).rounded(.toNearestOrEven))) }
            chunks.append(Chunk(low: low, high: high, first: out.count, count: list.count, cell: cell, print: hash.finalize()))
            out += list
        }
        return (out, chunks)
    }
}

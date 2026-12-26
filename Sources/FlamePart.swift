import Metal
import SceneKit
import simd

final class FlamePart: ScenePart {
    private final class Watch {
        let key: Int
        let node: SCNNode
        let group: [SCNNode]
        let rest: Double
        var seen = 0
        var asked = -Double.infinity
        var busy = false
        var print = 0
        var rigged: SCNMaterial?
        var size = 0
        var faces = Set<ObjectIdentifier>()
        init(_ key: Int, _ node: SCNNode, group: [SCNNode] = [], rest: Double = 0.25) { (self.key, self.node, self.group, self.rest) = (key, node, group, rest) }
    }

    private struct Job: @unchecked Sendable {
        let shape: SCNGeometry
        let place: simd_float4x4
        let rig: MTLTexture?
        let bounds: (SIMD3<Float>, SIMD3<Float>)?
    }

    static let named: Set<String> = ["Alpine passes", "Far ranges", "storm", "crowd", "formation", "Camp works"]
    static let telling = ProcessInfo.processInfo.environment["FLAMES_TELL"] != nil
    private static let reader = DispatchQueue(label: "flame shapes", qos: .utility)
    private var men: [FlameMan] = []
    private var watches: [Watch] = []
    private var next = 0
    private var known = Set<ObjectIdentifier>()
    private var pictures = 0
    private var raised = Set<Int>()
    private var reasons: [String: Int] = [:]

    override func attach() {
        guard FlameField.own else { return }
        FlameField.shared.join(host.eye, host.queue)
        sweep()
    }

    override func reset(_ m: Moment) {
        guard FlameField.own else { return }
        sweep()
        DispatchQueue.main.async { [weak self] in self?.sweep() }
    }

    override func update(_ m: Moment) {
        guard FlameField.own else { return }
        men.removeAll(keepingCapacity: true)
        for s in m.soldiers where s.flags & 4 == 0 {
            men.append(FlameMan(place: SIMD4(s.x, s.y, s.z, s.heading), gait: SIMD4(s.stride, min(1, s.speed / 1.4), s.scale, s.kind == 0 ? 0 : s.kind == 1 ? 1 : 2)))
        }
        let field = FlameField.shared
        field.people(men)
        for w in watches {
            guard let skin = w.rigged else { continue }
            field.pose(w.key, FlamePose(offset: w.node.simdWorldPosition, phase: (skin.value(forKey: "machinePhase") as? NSNumber)?.floatValue ?? 0, shown: Self.shown(w.node)))
        }
        ladders(m.stage.ladders)
        if !watches.isEmpty {
            for _ in 0..<min(8, watches.count) { next = (next + 1) % watches.count; look(watches[next], m.wall) }
        }
        pictures += 1
        if pictures == 2 { sweep() }
        if Self.telling, pictures % 300 == 0 { sweep() }
        if Self.telling, pictures == 60 { field.list.forEach { print("flame: \($0)") } }
        if Self.telling, pictures == 60 || pictures % 300 == 0 { print("flames: picture \(pictures), bound \(field.binds) times, \(field.tally)") }
    }

    private func ladders(_ all: [Siege.Ladder]) {
        let up = Set(all.filter { $0.up && $0.health > 0 }.map(\.id))
        guard up != raised else { return }
        for id in raised.subtracting(up) { FlameField.shared.place(-1000 - id, nil) }
        for l in all where up.contains(l.id) && !raised.contains(l.id) {
            let w = Site.walls[l.wall], n = Escalade.leg(Escalade.legs(w), near: l.at).out, half = w.thickness / 2
            let out = half + 0.4 + w.height * 0.26 - EscaladePart.inset
            let foot = SIMD3(Float(l.at.x + n.x * out), 0, Float(l.at.z + n.z * out))
            let crest = Float(Stage.deck(l.wall, l.at.x, l.at.z) + Escalade.parapet)
            let low = SIMD3(foot.x, host.ground(foot.x, foot.z), foot.z)
            let top = SIMD3(Float(l.at.x + n.x * half), max(low.y + 3, crest), Float(l.at.z + n.z * half))
            let side = SIMD3(Float(-n.z), 0, Float(n.x))
            FlameField.shared.cast(-1000 - l.id) { Self.ladder(low, top + simd_normalize(top - low) * 0.8, side) }
        }
        raised = up
    }

    private static func ladder(_ low: SIMD3<Float>, _ top: SIMD3<Float>, _ side: SIMD3<Float>) -> (points: [SIMD3<Float>], order: [UInt32]) {
        var points: [SIMD3<Float>] = [], order: [UInt32] = []
        let along = simd_normalize(top - low), out = simd_normalize(simd_cross(side, along))
        func bar(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ u: SIMD3<Float>, _ v: SIMD3<Float>, _ thick: Float) {
            let base = UInt32(points.count)
            for end in [a, b] { points += [end + (u + v) * thick, end + (v - u) * thick, end - (u + v) * thick, end + (u - v) * thick] }
            for k in UInt32(0)..<4 {
                let next = (k + 1) % 4
                order += [base + k, base + next, base + 4 + k, base + 4 + k, base + next, base + 4 + next]
            }
        }
        for lane in 0..<4 {
            let shift = side * ((Float(lane) - 1.5) * 0.98)
            for rail in [Float(-0.21), 0.21] { bar(low + shift + side * rail, top + shift + side * rail, side, out, 0.032) }
            for k in 1..<max(2, Int(simd_distance(low, top) / 0.31)) {
                let at = low + shift + along * (Float(k) * 0.31)
                bar(at - side * 0.21, at + side * 0.21, along, out, 0.018)
            }
        }
        return (points, order)
    }

    private func sweep() {
        let field = FlameField.shared, before = field.adoptions, had = watches.count, from = CACurrentMediaTime()
        field.adopt(host.scene.rootNode)
        let half = CACurrentMediaTime()
        find()
        for w in watches[had...] { look(w, -.infinity) }
        guard Self.telling else { return }
        print("flames: picture \(pictures), \(String(format: "%.1f, of that adopting %.1f", (CACurrentMediaTime() - from) * 1000, (half - from) * 1000)) ms, \(field.adoptions - before) new materials (\(Set(field.newcomers.suffix(field.adoptions - before)).sorted().joined(separator: ", "))), \(watches.count - had) new shapes; left out: \(reasons.filter { !$0.key.hasSuffix("casts nothing") && !$0.key.contains("Escalade") })")
        print("flames: \(field.tally)")
    }

    private func look(_ w: Watch, _ now: Double) {
        guard !w.busy, now - w.asked >= w.rest || w.asked == -.infinity || now == -.infinity else { return }
        let node = w.group.first { !$0.isHidden } ?? w.node
        let hidden = !Self.shown(node)
        var hash = Hasher()
        hash.combine(hidden)
        if !hidden, let g = node.geometry { hash.combine(ObjectIdentifier(g)) }
        if w.rigged == nil { let t = node.simdWorldTransform; hash.combine(t.columns.0); hash.combine(t.columns.1); hash.combine(t.columns.2); hash.combine(t.columns.3) }
        let mark = hash.finalize()
        guard mark != w.seen || w.faces.count > 1 && now - w.asked > 1 else { return }
        if !hidden, w.rigged == nil, let g = node.geometry, w.faces.count < 8 { w.faces.insert(ObjectIdentifier(g)) }
        w.seen = mark
        w.asked = now
        guard !hidden, let base = node.geometry else {
            if w.rigged == nil { FlameField.shared.place(w.key, nil); w.print = 0 }
            return
        }
        if w.rigged != nil {
            let size = base.elements.reduce(0) { $0 + $1.primitiveCount }
            guard w.size == 0 else { return }
            w.size = size
        }
        let shape = base.levelsOfDetail?.compactMap(\.geometry).first ?? base
        var bounds: (SIMD3<Float>, SIMD3<Float>)?
        if w.rigged != nil {
            let (low, high) = node.boundingBox
            bounds = (SIMD3<Float>(low), SIMD3<Float>(high))
        }
        let job = Job(shape: shape, place: w.rigged == nil ? node.simdWorldTransform : matrix_identity_float4x4, rig: w.rigged.flatMap { ($0.value(forKey: "machineRig") as? SCNMaterialProperty)?.contents as? MTLTexture }, bounds: bounds)
        w.busy = true
        let old = w.print, loose = w.faces.count > 1
        Self.reader.async {
            let read = Self.mesh(job)
            let print = loose ? read.map { Self.sum($0.points, $0.order) } ?? 0 : 0
            let same = loose && print == old && print != 0
            let made = same ? nil : read.flatMap { FlameShape(points: $0.points, order: $0.order, rows: $0.rows, rig: job.rig, bounds: job.bounds) }
            DispatchQueue.main.async {
                w.busy = false
                w.print = print
                if same { return }
                FlameField.shared.place(w.key, made)
            }
        }
    }

    private static func shown(_ node: SCNNode) -> Bool {
        var here: SCNNode? = node
        while let n = here {
            if n.isHidden || n.opacity < 0.5 { return false }
            here = n.parent
        }
        return true
    }

    private func find() {
        var known: [String: Bool] = [:]
        reasons = [:]
        func moves(_ code: String?) -> Bool {
            guard let code else { return false }
            if let seen = known[code] { return seen }
            let hit = code.range(of: #"_geometry\.position(\.\w+)?\s*[-+*]?=[^=]"#, options: .regularExpression) != nil
            known[code] = hit
            return hit
        }
        func add(_ node: SCNNode, group: [SCNNode] = [], rest: Double = 0.25) -> Watch {
            let w = Watch(watches.count + 1, node, group: group, rest: rest)
            if self.known.insert(ObjectIdentifier(node)).inserted { watches.append(w) }
            return w
        }
        func walk(_ node: SCNNode, _ above: simd_float4x4) {
            guard !Self.named.contains(node.name ?? "") else { return }
            guard node.opacity > 0.99 else { return }
            let place = above * node.simdTransform
            func drop(_ why: String) { if Self.telling { reasons["\(node.name ?? node.parent?.name ?? "?"): \(why)", default: 0] += 1 } }
            if let base = node.geometry, let look = base.firstMaterial, !self.known.contains(ObjectIdentifier(node)) {
                let shade = look.colorBufferWriteMask.isEmpty
                if !node.castsShadow { drop("casts nothing") }
                else if node.skinner != nil { drop("skinned") }
                else if !shade && (!look.writesToDepthBuffer || look.blendMode != .replace && look.lightingModel == .constant) { drop("not solid") }
                else if look.shaderModifiers?[.geometry]?.contains("machineRig") == true { add(node).rigged = look }
                else if moves(base.shaderModifiers?[.geometry]) || base.materials.contains(where: { moves($0.shaderModifiers?[.geometry]) }) { drop("moved by its shader") }
                else {
                    let (low, high) = base.boundingBox
                    let middle = place * SIMD4(Float(low.x + high.x) / 2, Float(low.y + high.y) / 2, Float(low.z + high.z) / 2, 1)
                    let size = Float(max(high.x - low.x, high.y - low.y, high.z - low.z)) * simd_length(place.columns.0)
                    if size > 0.25, size < 900, abs(middle.x) < 260, middle.z > -300, middle.z < 220 { _ = add(node) } else { drop("too small or far") }
                }
            }
            node.childNodes.forEach { walk($0, place) }
        }
        walk(host.scene.rootNode, matrix_identity_float4x4)
    }

    private static func sum(_ points: [SIMD3<Float>], _ order: [UInt32]) -> Int {
        var hash = Hasher()
        hash.combine(order.count)
        for k in stride(from: 0, to: order.count, by: 97) { hash.combine(SIMD3<Int32>((points[Int(order[k])] * 4).rounded(.toNearestOrEven))) }
        return hash.finalize()
    }

    private static func mesh(_ job: Job) -> (points: [SIMD3<Float>], order: [UInt32], rows: [SIMD2<Float>]?)? {
        guard let source = job.shape.sources(for: .vertex).first, source.usesFloatComponents, source.bytesPerComponent == 4, source.componentsPerVector >= 3 else { return nil }
        func floats(_ source: SCNGeometrySource, _ body: (Int, UnsafeRawPointer) -> Void) -> Bool {
            let data = source.data
            guard source.vectorCount > 0, data.count >= source.dataOffset + source.dataStride * (source.vectorCount - 1) + source.componentsPerVector * 4 else { return false }
            data.withUnsafeBytes { raw in for i in 0..<source.vectorCount { body(i, raw.baseAddress! + source.dataOffset + i * source.dataStride) } }
            return true
        }
        var points: [SIMD3<Float>] = []
        points.reserveCapacity(source.vectorCount)
        guard floats(source, { _, at in
            let w = job.place * SIMD4(at.loadUnaligned(as: Float.self), at.loadUnaligned(fromByteOffset: 4, as: Float.self), at.loadUnaligned(fromByteOffset: 8, as: Float.self), 1)
            points.append(SIMD3(w.x, w.y, w.z))
        }) else { return nil }
        var rows: [SIMD2<Float>]?
        if job.rig != nil {
            let links = job.shape.sources(for: .texcoord), tint = job.shape.sources(for: .color)
            guard links.count > 1, let tint = tint.first, tint.componentsPerVector == 4, tint.vectorCount == points.count, links[1].vectorCount == points.count else {
                return nil
            }
            var list = [SIMD2<Float>](repeating: .zero, count: points.count)
            guard floats(links[1], { i, at in list[i].x = at.loadUnaligned(as: Float.self) }), floats(tint, { i, at in list[i].y = at.loadUnaligned(fromByteOffset: 12, as: Float.self) }) else { return nil }
            rows = list
        }
        var order: [UInt32] = []
        for element in job.shape.elements where element.bytesPerIndex == 2 || element.bytesPerIndex == 4 {
            let strip = element.primitiveType == .triangleStrip
            guard strip || element.primitiveType == .triangles else { continue }
            let part = element.primitiveRange.location == NSNotFound ? element.primitiveCount : element.primitiveRange.length
            let kept = job.rig == nil ? part : min(part, 10_000)
            let wanted = strip ? kept + 2 : kept * 3
            func read(_ raw: UnsafeRawBufferPointer) {
                let count = min(wanted, raw.count / element.bytesPerIndex)
                guard count > 2 else { return }
                func at(_ k: Int) -> UInt32 {
                    element.bytesPerIndex == 2 ? UInt32(raw.loadUnaligned(fromByteOffset: k * 2, as: UInt16.self)) : raw.loadUnaligned(fromByteOffset: k * 4, as: UInt32.self)
                }
                for t in stride(from: 0, to: count - 2, by: strip ? 1 : 3) {
                    let (a, b, c) = (at(t), at(t + 1), at(t + 2))
                    guard a != b, b != c, a != c, max(a, b, c) < UInt32(points.count) else { continue }
                    order += [a, b, c]
                }
            }
            if let kept = MeshStore.corners(element) { read(UnsafeRawBufferPointer(start: kept.contents(), count: kept.length)) } else { element.data.withUnsafeBytes(read) }
        }
        return order.isEmpty ? nil : (points, order, rows)
    }
}

import Metal
import SceneKit
import simd

final class FormDraw: @unchecked Sendable {
    static let shadeBit = 1 << 29
    static let room = 2_700_000, shadeRoom = 2_700_000, slots = 3, jobSize = 256, jobRoom = room * 3 / jobSize + 8_192

    static let place = """
    #pragma arguments
    texture2d<float> formSeats;
    float4 formEyeAt;
    #pragma body
    uint formSeat = uint(round(_geometry.texcoords[1].y * 65535.0));
    float4 formFrom = formSeats.read(uint2((formSeat & 7u) * 2u, formSeat >> 3));
    float formBand = formSeats.read(uint2((formSeat & 7u) * 2u + 1u, formSeat >> 3)).x * formEyeAt.w;
    float3 formAt = (_geometry.position.xyz + formFrom.xyz) * formFrom.w;
    if (formBand > 0.0) {
        float formShare = saturate((distance(formAt, formEyeAt.xyz) - formBand * 0.85) / (formBand * 0.15));
        if (formShare > 0.0) {
            float4 formGoal = round(_geometry.color * 32767.0);
            float3 formTo = (formGoal.xyz + formFrom.xyz) * formFrom.w;
            char2 formBits = as_type<char2>(short(int(formGoal.w)));
            float2 formFlat = float2(formBits) / 127.0;
            float3 formUp = float3(formFlat.x, 1.0 - abs(formFlat.x) - abs(formFlat.y), formFlat.y);
            float formFold = saturate(-formUp.y);
            formUp.x += formUp.x >= 0.0 ? -formFold : formFold;
            formUp.z += formUp.z >= 0.0 ? -formFold : formFold;
            _geometry.normal = normalize(mix(_geometry.normal, normalize(formUp), formShare));
            formAt = formShare >= 1.0 ? formTo : formAt + (formTo - formAt) * formShare;
        }
    }
    _geometry.color = float4(1.0);
    _geometry.position = float4(formAt, 1.0);

    """

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Chosen { uint from, count, base, into; };
    kernel void formSpread(const device ushort *corners [[buffer(0)]], device uint *out [[buffer(1)]], const device Chosen *list [[buffer(2)]], const device uint2 *work [[buffer(3)]], uint group [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
        uint2 w = work[group];
        Chosen c = list[w.x];
        uint k = w.y + i;
        if (k < c.count) { out[c.into + k] = uint(corners[c.from + k]) + c.base; }
    }
    """

    struct Tally {
        var slot = 0, triangles = 0, casters = 0, tiles = 0, changes = 0, cut = 0
        var choosing = 0.0, main = 0.0
    }

    private struct Chosen { var from: UInt32, count: UInt32, base: UInt32, into: UInt32 }
    private struct Made { var slot: Int, eye: SIMD4<Float>, ground: Int, shade: Int, levels: [Int], tally: Tally }

    let world: FormWorld
    let root = SCNNode()
    let ground = SCNNode(), shade = SCNNode()
    let skin: SCNMaterial
    var choice = FormChoice(pixelError: 1, triangles: 2_000_000)
    var shadeReach: Float = 480
    var moon = simd_normalize(SIMD3<Float>(-0.80, 0.50, 0.33))
    var shadeStep = 2
    private(set) var levels: [Int]
    private(set) var tally = Tally()

    private let queue: MTLCommandQueue
    private let block: MTLBuffer
    private final class Page {
        let corners: MTLBuffer, element: SCNGeometryElement, mesh: SCNGeometry
        init?(_ device: MTLDevice, _ room: Int, _ sources: [SCNGeometrySource], _ box: (SCNVector3, SCNVector3), _ look: SCNMaterial, _ name: String) {
            guard let made = device.makeBuffer(length: room * 12, options: .storageModeShared) else { return nil }
            corners = made
            corners.label = name
            element = SCNGeometryElement(buffer: made, primitiveType: .triangles, primitiveCount: room, bytesPerIndex: 4)
            element.primitiveRange = NSRange(location: 0, length: 1)
            mesh = SCNGeometry(sources: sources, elements: [element])
            mesh.boundingBox = box
            mesh.materials = [look]
        }
    }
    private let pages: [Page], shades: [Page]
    private let lists: MTLBuffer, jobs: MTLBuffer
    private let spread: MTLComputePipelineState
    private let pale = SCNMaterial()
    let boxes: [(SIMD3<Float>, SIMD3<Float>)]
    private let worker = DispatchQueue(label: "world draw", qos: .userInteractive)
    private let lock = NSLock()
    private let drawn = (0..<FormDraw.slots).map { _ in DispatchSemaphore(value: 1) }
    private var ready: Made?
    private var busy = false
    private var shown = 0, before = 1
    private(set) var share: Float = 1
    private var chosen: [Int]?
    private var hidden = Set<Int>()
    private var touched = Set<Int>()
    private var asked: [(Int, Bool)] = []
    private lazy var homes: [Int: [Int]] = {
        var out: [Int: Set<Int>] = [:]
        for (t, tile) in world.tiles.enumerated() { for level in tile.levels { for r in level?.ranges ?? [] { out[r[0], default: []].insert(t) } } }
        return out.mapValues { $0.sorted() }
    }()

    init?(_ world: FormWorld, _ queue: MTLCommandQueue, skin: SCNMaterial) {
        let device = queue.device, tiles = world.tiles.count, seats = tiles * world.depth, b = world.index.blocks
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 16, height: (seats + 7) / 8, mipmapped: false)
        shape.storageMode = .shared
        shape.usage = .shaderRead
        guard let table = device.makeTexture(descriptor: shape),
              let block = device.makeBuffer(bytesNoCopy: UnsafeMutableRawPointer(mutating: world.data), length: (world.room + 16383) / 16384 * 16384, options: .storageModeShared),
              let lists = device.makeBuffer(length: Self.slots * 2 * Self.jobRoom * 16, options: .storageModeShared),
              let jobs = device.makeBuffer(length: Self.slots * 2 * Self.jobRoom * 8, options: .storageModeShared),
              let library = try? device.makeLibrary(source: Self.shader, options: nil), let code = library.makeFunction(name: "formSpread"),
              let spread = try? device.makeComputePipelineState(function: code) else { return nil }
        (self.world, self.queue, self.skin, self.block, self.lists, self.jobs, self.spread) = (world, queue, skin, block, lists, jobs, spread)
        block.label = "world"
        boxes = world.tiles.map { (SIMD3($0.min[0], $0.min[1], $0.min[2]), SIMD3($0.max[0], $0.max[1], $0.max[2])) }
        levels = (0..<tiles).map { world.nearest($0, world.depth - 1) }
        var rows = [SIMD4<Float>](repeating: .zero, count: 16 * shape.height)
        for t in 0..<tiles {
            let o = world.tiles[t].origin
            for k in 0..<world.depth {
                let seat = t * world.depth + k
                rows[seat * 2] = SIMD4(Float(o[0]), Float(o[1]), Float(o[2]), world.steps[t])
                rows[seat * 2 + 1].x = world.tiles[t].levels[k]?.glide == nil || k + 1 >= world.depth ? 0 : world.index.errors[k + 1]
            }
        }
        table.replace(region: MTLRegionMake2D(0, 0, 16, shape.height), mipmapLevel: 0, withBytes: rows, bytesPerRow: 256)
        let sources = [
            SCNGeometrySource(buffer: block, vertexFormat: .short4, semantic: .vertex, vertexCount: 3, dataOffset: b.vertices, dataStride: 8),
            SCNGeometrySource(buffer: block, vertexFormat: .char3Normalized, semantic: .normal, vertexCount: 3, dataOffset: b.attributes, dataStride: 8),
            SCNGeometrySource(buffer: block, vertexFormat: .short4Normalized, semantic: .color, vertexCount: 3, dataOffset: b.glide, dataStride: 8),
            SCNGeometrySource(buffer: block, vertexFormat: .ushort2Normalized, semantic: .texcoord, vertexCount: 3, dataOffset: b.attributes + 4, dataStride: 8),
            SCNGeometrySource(buffer: block, vertexFormat: .ushort2Normalized, semantic: .texcoord, vertexCount: 3, dataOffset: b.vertices + 4, dataStride: 8),
        ]
        let low = boxes.reduce(SIMD3(repeating: Float.infinity)) { simd_min($0, $1.0) }, high = boxes.reduce(SIMD3(repeating: -Float.infinity)) { simd_max($0, $1.1) }
        let seatsHere = SCNMaterialProperty(contents: table)
        pale.lightingModel = .constant
        pale.colorBufferWriteMask = []
        for look in [skin, pale] {
            var parts = look.shaderModifiers ?? [:]
            parts[.geometry] = Self.join(parts[.geometry])
            look.shaderModifiers = parts
            look.setValue(seatsHere, forKey: "formSeats")
            look.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 1180)), forKey: "formEyeAt")
        }
        let box = (SCNVector3(low), SCNVector3(high)), dim = pale
        pages = (0..<Self.slots).compactMap { _ in Page(device, Self.room, sources, box, skin, "world corners") }
        shades = (0..<Self.slots).compactMap { _ in Page(device, Self.shadeRoom, sources, box, dim, "world shadow corners") }
        guard pages.count == Self.slots, shades.count == Self.slots else { return nil }
        ground.geometry = pages[0].mesh
        shade.geometry = shades[0].mesh
        root.addChildNode(ground)
        root.addChildNode(shade)
        root.name = "World form"
        ground.name = "World"
        shade.name = "World shadow"
        ground.castsShadow = false
        shade.castsShadow = true
        shade.categoryBitMask = Self.shadeBit
    }

    private static func join(_ old: String?) -> String {
        guard let old, !old.isEmpty else { return place }
        let cut = place.range(of: "#pragma body\n")!
        let mine = place[..<cut.lowerBound].replacingOccurrences(of: "#pragma arguments\n", with: ""), body = place[cut.upperBound...]
        var text = old
        if let at = text.range(of: "#pragma arguments") { text.insert(contentsOf: "\n" + mine, at: at.upperBound) } else { text = "#pragma arguments\n" + mine + (text.contains("#pragma body") ? "" : "#pragma body\n") + text }
        if let at = text.range(of: "#pragma body") { text.insert(contentsOf: "\n" + body, at: at.upperBound) }
        return text
    }

    func watch(_ camera: SCNCamera?) { camera?.categoryBitMask &= ~Self.shadeBit }

    func setPiece(_ piece: Int, hidden: Bool) { lock.withLock { asked.append((piece, hidden)) } }

    func update(_ view: FormView) {
        let from = DispatchTime.now().uptimeNanoseconds
        take()
        let go = lock.withLock { () -> Bool in
            if busy || ready != nil { return false }
            busy = true
            return true
        }
        if go {
            let taken = [shown, before]
            worker.async { [self] in
                let made = make(view, away: taken)
                lock.withLock { (ready, busy) = (made, false) }
            }
        }
        tally.main = Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6
    }

    func settle(_ view: FormView) {
        worker.sync {}
        take()
        chosen = nil
        let made = worker.sync { make(view, away: [shown, before]) }
        lock.withLock { ready = made }
        take()
        SCNTransaction.flush()
    }

    private func take() {
        guard let next = lock.withLock({ () -> Made? in defer { ready = nil }; return ready }) else { return }
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        let page = pages[next.slot], dark = shades[next.slot]
        page.element.primitiveRange = NSRange(location: 0, length: max(1, next.ground))
        dark.element.primitiveRange = NSRange(location: 0, length: max(1, next.shade))
        (ground.geometry, shade.geometry) = (page.mesh, dark.mesh)
        let eye = NSValue(scnVector4: SCNVector4(next.eye))
        skin.setValue(eye, forKey: "formEyeAt")
        pale.setValue(eye, forKey: "formEyeAt")
        SCNTransaction.commit()
        (before, shown) = (shown, next.slot)
        (levels, tally) = (next.levels, next.tally)
    }

    private func shaded(_ view: FormView) -> FormView {
        var out = view
        let ahead = view.planes[4]
        out.planes[5] = SIMD4(-ahead.x, -ahead.y, -ahead.z, ahead.x * view.eye.x + ahead.y * view.eye.y + ahead.z * view.eye.z + shadeReach)
        return out
    }

    private func falls(_ box: (SIMD3<Float>, SIMD3<Float>), into view: FormView, _ foot: Float) -> Bool {
        let fall = moon * (max(0, box.1.y - foot) / max(moon.y, 0.1)), parts = max(1, Int(simd_length(fall) / 40))
        for k in 0..<parts {
            let a = fall * (Float(k) / Float(parts)), b = fall * (Float(k + 1) / Float(parts))
            if view.sees(box.0 - simd_max(a, b), box.1 - simd_min(a, b)) { return true }
        }
        return false
    }

    private func make(_ view: FormView, away: [Int]) -> Made? {
        let from = DispatchTime.now().uptimeNanoseconds
        let slot = (0..<Self.slots).first { !away.contains($0) } ?? 0
        for (piece, gone) in lock.withLock({ () -> [(Int, Bool)] in defer { asked = [] }; return asked }) {
            if gone { hidden.insert(piece) } else { hidden.remove(piece) }
            touched = Set(hidden.flatMap { homes[$0] ?? [] })
        }
        let free = max(FormChoice.floor, view.pixels * view.bias / choice.pixelError)
        let wish = choice.scale(world, boxes, view) / free
        share = chosen == nil || wish < share ? wish : min(wish, share * 1.01)
        let scale = max(FormChoice.floor, free * share)
        let want = choice.wanted(world, boxes, eye: view.eye, scale: scale, from: chosen)
        var told = Tally()
        told.changes = chosen.map { zip($0, want).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) } } ?? 0
        chosen = want
        var picks = [(Int, Int, Float)](), casters = [(Int, Int, Float)](), foot = Float.infinity, seen = [Bool](repeating: false, count: boxes.count)
        for t in boxes.indices where view.sees(boxes[t].0, boxes[t].1) {
            seen[t] = true
            picks.append((t, want[t], view.distance(boxes[t].0, boxes[t].1)))
            foot = min(foot, boxes[t].0.y)
        }
        let lit = shaded(view)
        for t in boxes.indices where shadeReach > 0 && falls(boxes[t], into: lit, foot) {
            var k = want[t]
            let coarser = seen[t] ? 0 : world.neighbours(t).contains { seen[$0] } ? min(1, shadeStep) : shadeStep
            for _ in 0..<coarser where k + 1 < world.depth && world.tiles[t].levels[k + 1] != nil { k += 1 }
            casters.append((t, k, view.distance(boxes[t].0, boxes[t].1)))
        }
        picks.sort { $0.2 < $1.2 }
        casters.sort { $0.2 < $1.2 }
        (told.slot, told.tiles) = (slot, picks.count)
        drawn[slot].wait()
        guard let commands = queue.makeCommandBuffer(), let e = commands.makeComputeCommandEncoder() else { drawn[slot].signal(); return nil }
        commands.label = "world corners"
        e.setComputePipelineState(spread)
        e.setBuffer(block, offset: world.index.blocks.indices, index: 0)
        told.triangles = fill(e, picks, pages[slot].corners, slot * 2, Self.room, &told.cut)
        told.casters = fill(e, casters, shades[slot].corners, slot * 2 + 1, Self.shadeRoom, &told.cut)
        e.endEncoding()
        let done = drawn[slot]
        commands.addCompletedHandler { _ in done.signal() }
        commands.commit()
        told.choosing = Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6
        return Made(slot: slot, eye: SIMD4(view.eye, scale), ground: told.triangles, shade: told.casters, levels: want, tally: told)
    }

    private func fill(_ e: MTLComputeCommandEncoder, _ picks: [(Int, Int, Float)], _ out: MTLBuffer, _ page: Int, _ most: Int, _ cut: inout Int) -> Int {
        let b = world.index.blocks
        let list = (lists.contents() + page * Self.jobRoom * 16).bindMemory(to: Chosen.self, capacity: Self.jobRoom)
        let work = (jobs.contents() + page * Self.jobRoom * 8).bindMemory(to: SIMD2<UInt32>.self, capacity: Self.jobRoom)
        var total = 0, rows = 0, groups = 0
        func add(_ from: Int, _ count: Int, _ base: UInt32) {
            let pieces = (count + Self.jobSize - 1) / Self.jobSize
            guard count > 0 else { return }
            guard total + count <= most * 3, rows < Self.jobRoom, groups + pieces <= Self.jobRoom else { cut += 1; return }
            list[rows] = Chosen(from: UInt32(from), count: UInt32(count), base: base, into: UInt32(total))
            for k in 0..<pieces { work[groups + k] = SIMD2(UInt32(rows), UInt32(k * Self.jobSize)) }
            (total, rows, groups) = (total + count, rows + 1, groups + pieces)
        }
        for p in picks {
            guard let level = world.tiles[p.0].levels[p.1] else { continue }
            let from = (level.indices - b.indices) / 2, base = UInt32((level.vertices - b.vertices) / FormWorld.stride)
            guard touched.contains(p.0) else { add(from, level.indexCount, base); continue }
            var open = 0, count = 0
            for r in level.ranges {
                if hidden.contains(r[0]) { add(from + open, count, base); (open, count) = (r[1] + r[2], 0) } else { count += r[2] }
            }
            add(from + open, count, base)
        }
        e.setBuffer(out, offset: 0, index: 1)
        e.setBuffer(lists, offset: page * Self.jobRoom * 16, index: 2)
        e.setBuffer(jobs, offset: page * Self.jobRoom * 8, index: 3)
        if groups > 0 { e.dispatchThreadgroups(MTLSize(width: groups, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: Self.jobSize, height: 1, depth: 1)) }
        return total / 3
    }
}

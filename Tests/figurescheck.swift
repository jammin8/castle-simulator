import AppKit
import Metal
import SceneKit
import simd

private typealias V3 = SIMD3<Float>

private let liveShader: String = {
    guard let text = try? String(contentsOfFile: "Sources/Figures.swift", encoding: .utf8), let a = text.range(of: "static let shader = \"\"\"\n"), let b = text.range(of: "\n    \"\"\"", range: a.upperBound ..< text.endIndex) else { return Figures.shader }
    return String(text[a.upperBound ..< b.lowerBound])
}()

private struct Man {
    var people = 3, kind = 0, role = 0
    var seed: UInt32 = 1
    var place = V3.zero
    var heading: Float = 0
    var clip = Motion.Clip.idleA
    var phase: Float = 0.3
    var level = 0
    var turn: Float = 0
    var bare = false
    var head = false
    var only: String?
    var tall: Float?
}

private final class Studio {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let scene = SCNScene()
    let eye = SCNNode()
    let crowd = SCNNode()
    let renderer: SCNRenderer
    let wide: Int, high: Int
    let color: MTLTexture, depth: MTLTexture, many: MTLTexture
    let motion: Motion.Library
    let figures = Figures.shared
    var drawn = 0

    init(_ wide: Int, _ high: Int) {
        self.wide = wide
        self.high = high
        device = figures.device!
        queue = device.makeCommandQueue()!
        let gpu = device
        func make(_ format: MTLPixelFormat, _ count: Int, _ mode: MTLStorageMode) -> MTLTexture {
            let d = MTLTextureDescriptor()
            d.pixelFormat = format; d.width = wide; d.height = high; d.sampleCount = count
            d.textureType = count > 1 ? .type2DMultisample : .type2D
            d.usage = mode == .shared ? [.renderTarget, .shaderRead] : .renderTarget
            d.storageMode = mode
            return gpu.makeTexture(descriptor: d)!
        }
        color = make(.rgba16Float, 1, .shared)
        many = make(.rgba16Float, 4, .private)
        depth = make(.depth32Float, 4, .private)
        motion = Motion.Library(try! Data(contentsOf: URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOTION"] ?? "Assets/Motion/motion.bin")))!
        renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = eye
        renderer.autoenablesDefaultLighting = false
        eye.camera = SCNCamera()
        eye.camera!.zNear = 0.1
        eye.camera!.zFar = 600
        eye.camera!.wantsHDR = false
        scene.rootNode.addChildNode(eye)
        scene.rootNode.addChildNode(crowd)
        lightValley(scene)
        let floor = SCNPlane(width: 160, height: 160), m = SCNMaterial()
        Scans.shared.dress(m, .mud)
        for p in [m.diffuse, m.normal, m.roughness, m.ambientOcclusion] { p.contentsTransform = SCNMatrix4MakeScale(120, 120, 1) }
        floor.materials = [m]
        let ground = SCNNode(geometry: floor)
        ground.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(ground)
    }

    func torch(_ p: V3) {
        let l = LightScale.shadedFlame(LightScale.torchCandela), n = SCNNode()
        n.light = l
        n.simdPosition = p
        n.simdLook(at: V3(0, 1.0, 0), up: V3(0, 1, 0), localFront: V3(0, 0, -1))
        let flame = SCNNode(geometry: SCNSphere(radius: 0.05))
        flame.scale = SCNVector3(1, 2.4, 1)
        flame.geometry!.firstMaterial!.lightingModel = .constant
        flame.geometry!.firstMaterial!.diffuse.contents = NSColor(cgColor: CGColor(colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, components: [9, 3.6, 0.9, 1])!)
        flame.castsShadow = false
        n.addChildNode(flame)
        scene.rootNode.addChildNode(n)
    }

    func geometry(_ man: Man, _ look: FigureLook) -> SCNGeometry {
        let raw = figures.vertices!.contents(), order = figures.indices!.contents().assumingMemoryBound(to: UInt16.self)
        var pose = Motion.Pose()
        motion.sample(man.people, motion.row(man.people, man.clip, man.phase), into: &pose)
        let at = pose.points(man.people), rest = Motion.rest[man.people], fit = Motion.fit(people: man.people, scale: size(man))
        var p: [SCNVector3] = [], n: [SCNVector3] = [], uv: [SIMD2<Float>] = [], c: [SIMD4<Float>] = [], extra: [SIMD2<Float>] = [], faces: [UInt32] = []
        func part(_ id: UInt16, _ level: Int) {
            let s = figures.span(id, level)
            guard s.indexCount > 0 else { return }
            let base = UInt32(p.count)
            for i in Int(s.vertexBase) ..< Int(s.vertexBase + s.vertexCount) {
                let v = raw + i * 32, q = v.assumingMemoryBound(to: Int16.self), b = v.assumingMemoryBound(to: UInt8.self), u = v.assumingMemoryBound(to: UInt16.self)
                var o = V3(Float(q[0]), Float(q[1]), Float(q[2])) / 8192
                let e = SIMD2(Float(q[8]), Float(q[9])) / 32767
                var m = V3(e.x, e.y, 1 - abs(e.x) - abs(e.y))
                if m.z < 0 { m = V3((1 - abs(e.y)) * (e.x < 0 ? -1 : 1), (1 - abs(e.x)) * (e.y < 0 ? -1 : 1), m.z) }
                m = simd_normalize(m)
                var w = V3.zero, r = V3.zero
                let h = Int(b[8])
                if h != 22, h != 23, h != 5 { o = rest[h] + (o - rest[h]) * V3(look.width, 1, look.depth) }
                for k in 0 ..< 4 where b[12 + k] > 0 {
                    let j = Int(b[8 + k]), g = Float(b[12 + k]) / 255
                    var turned = Motion.turn(pose.q[j], o - rest[j]), t2 = Motion.turn(pose.q[j], m)
                    if j == 5 { let a = Motion.about(1, man.turn); turned = Motion.turn(a, turned); t2 = Motion.turn(a, t2) }
                    w += g * (turned + at[j]); r += g * t2
                }
                p.append(SCNVector3(w * fit)); n.append(SCNVector3(simd_normalize(r)))
                uv.append(SIMD2(Float(u[12]), Float(u[13])) / 8191.875)
                c.append(SIMD4(Float(b[28]), Float(b[29]), Float(b[30]), Float(b[31])) / 255)
                extra.append(SIMD2(Float(u[3] & 255), w.y * fit))
            }
            for i in Int(s.indexBase) ..< Int(s.indexBase + s.indexCount) { faces.append(base + UInt32(order[i])) }
        }
        do {
            for i in 0 ..< 16 where look.parts[i] != 0xFFFF {
                let name = figures.names[Int(look.parts[i])]
                if let only = man.only, only != name { continue }
                if man.bare, name.contains("/off-") { continue }
                if man.head, name.contains("/helm-") || name.contains("/hair-under") { continue }
                part(look.parts[i], man.level)
            }
        }
        drawn += faces.count / 3
        func source<T>(_ a: [T], _ s: SCNGeometrySource.Semantic, _ k: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: a.withUnsafeBytes { Data($0) }, semantic: s, vectorCount: a.count, usesFloatComponents: true, componentsPerVector: k, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: p), SCNGeometrySource(normals: n), source(uv, .texcoord, 2), source(extra, .texcoord, 2), source(c, .color, 4)], elements: [SCNGeometryElement(indices: faces, primitiveType: .triangles)])
        g.materials = [material(man.level, look.paint)]
        return g
    }

    func size(_ m: Man) -> Float {
        if let tall = m.tall { return tall }
        let base: Float = [1.05, 0.80, 1.04, 1.0, 1.05, 0.79][m.people]
        let r = (0 ..< 4).reduce(Float(0)) { $0 + Motion.unitValue(m.seed, UInt32(90 + $1)) } / 2 - 1
        return base * (1 + 0.07 * r)
    }

    func material(_ level: Int, _ paint: FigurePaint) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.isDoubleSided = true
        let call = "in.figureUV, in.figurePaint, in.figureExtra.x, figureA, figureB, figureC, figureD, in.figureExtra.y, 0.25, 0.7, 0.0"
        let work = level == 0 ? "figureNear(_surface.position, _surface.normal, \(call), \(Figures.maps))" : level == 1 ? "figureMid(_surface.position, _surface.normal, \(call), \(Figures.maps))"
            : ""
        let varying = "#pragma varyings\nfloat2 figureUV;\nfloat4 figurePaint;\nfloat2 figureExtra;\n", four = "float4 figureA;\nfloat4 figureB;\nfloat4 figureC;\nfloat4 figureD;\n"
        if level < 2 {
            m.shaderModifiers = [
                .geometry: varying + "#pragma body\nout.figureUV = _geometry.texcoords[0]; out.figurePaint = _geometry.color; out.figureExtra = _geometry.texcoords[1];",
                .surface: "#pragma arguments\n" + Figures.arguments + "\n" + four + varying + "#pragma declaration\n" + liveShader + "\n#pragma body\nFigureTexel t = \(work);\n_surface.diffuse = float4(t.color, 1.0); _surface.normal = t.normal; _surface.roughness = t.rough; _surface.metalness = t.metal; _surface.ambientOcclusion = t.occlusion;",
            ]
        } else {
            let far = "#pragma varyings\nfloat3 figureTone;\nfloat3 figureRest;\n"
            m.shaderModifiers = [
                .geometry: "#pragma arguments\n" + four + far + "#pragma declaration\n" + liveShader + "\n#pragma body\nFigureTexel t = figureFar(_geometry.normal, _geometry.color, _geometry.texcoords[1].x, figureA, figureB, figureC, figureD, _geometry.texcoords[1].y, 0.25, 0.7, 0.0);\nout.figureTone = t.color; out.figureRest = float3(t.rough, t.metal, t.occlusion);",
                .surface: far + "#pragma body\n_surface.diffuse = float4(in.figureTone, 1.0); _surface.roughness = in.figureRest.x; _surface.metalness = in.figureRest.y; _surface.ambientOcclusion = in.figureRest.z;",
            ]
        }
        if level < 2 { precondition(figures.bind(m), "textures missing") }
        for (k, v) in [("figureA", paint.a), ("figureB", paint.b), ("figureC", paint.c), ("figureD", paint.d)] { m.setValue(NSValue(scnVector4: SCNVector4(v.x, v.y, v.z, v.w)), forKey: k) }
        return m
    }

    func fill(_ men: [Man]) {
        crowd.childNodes.forEach { $0.removeFromParentNode() }
        drawn = 0
        for m in men {
            let node = SCNNode(geometry: geometry(m, figures.look(people: m.people, kind: m.kind, role: m.role, seed: m.seed)))
            node.simdPosition = m.place
            node.simdEulerAngles = V3(0, m.heading, 0)
            crowd.addChildNode(node)
        }
    }

    func look(_ from: V3, _ to: V3, _ fov: Double) {
        eye.camera!.fieldOfView = fov
        eye.simdPosition = from
        eye.simdLook(at: to, up: V3(0, 1, 0), localFront: V3(0, 0, -1))
    }

    @discardableResult func frame() -> Double {
        SCNTransaction.flush()
        let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = many
        p.colorAttachments[0].resolveTexture = color
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: 1, viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
        c.commit()
        c.waitUntilCompleted()
        return (c.gpuEndTime - c.gpuStartTime) * 1000
    }

    func picture(_ gain: Float = 1.6) -> CGImage {
        frame(); frame()
        var raw = [Float16](repeating: 0, count: wide * high * 4), out = [UInt8](repeating: 255, count: wide * high * 4)
        color.getBytes(&raw, bytesPerRow: wide * 8, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0)
        let table = (0 ... 4096).map { i -> UInt8 in let v = Float(i) / 4096; return UInt8(max(0, min(255, (v < 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055) * 255 + 0.5))) }
        for i in 0 ..< wide * high { for k in 0 ..< 3 { let x = max(0, Float(raw[i * 4 + k])) * gain, y = x * (1 + x / 16) / (1 + x * 0.75); out[i * 4 + k] = table[Int(min(1, y) * 4096)] } }
        return CGImage(width: wide, height: high, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(out) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

private func write(_ image: CGImage, _ path: String) {
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print(path)
}

private func stance(_ gear: Motion.Gear, _ seed: UInt32) -> Motion.Clip {
    switch gear {
    case .spear, .spearShield: return .guardSpear
    case .axe, .hammer: return .guardAxe
    case .bow: return .guardBow
    case .standard: return .standard
    case .drum: return .drum
    default: return .guardSword
    }
}

private func soldier(_ people: Int, _ kind: Int, _ role: Int, _ seed: UInt32, _ place: V3, _ heading: Float, _ level: Int) -> Man {
    let look = Figures.shared.look(people: people, kind: kind, role: role, seed: seed)
    return Man(people: people, kind: kind, role: role, seed: seed, place: place, heading: heading + 0.22 * (Motion.unitValue(seed, 5) - 0.5), clip: stance(look.gear, seed), phase: Motion.unitValue(seed, 6), level: level, turn: 0.7 * (Motion.unitValue(seed, 7) - 0.5))
}

private func check() -> Bool {
    let f = Figures.shared
    var good = true
    func test(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { good = false } }
    test(f.ready, "mesh loads")
    guard f.ready else { return false }
    let raw = f.vertices!.contents(), order = f.indices!.contents().assumingMemoryBound(to: UInt16.self)
    test(f.vertices!.length % 131_072 == 0, "vertex buffer fills whole rows")
    var bad = 0, caps = 0, weights = 0, sorted = 0, bones = 0, most = [0, 0, 0, 0, 0]
    for id in f.names.indices { for l in 0 ..< 5 {
        let s = f.span(UInt16(id), l)
        most[l] = max(most[l], Int(s.vertexCount))
        if s.vertexCount > Figures.vertexCaps[l] { caps += 1 }
        if s.indexCount % 3 != 0 { bad += 1 }
        for i in 0 ..< Int(s.indexCount) where UInt32(order[Int(s.indexBase) + i]) >= s.vertexCount { bad += 1 }
        for i in 0 ..< Int(s.vertexCount) {
            let b = (raw + (Int(s.vertexBase) + i) * 32).assumingMemoryBound(to: UInt8.self), w = (0 ..< 4).map { Int(b[12 + $0]) }
            if w.reduce(0, +) != 255 { weights += 1 }
            if w != w.sorted(by: >) || w.dropFirst([4, 2, 2, 1, 1][l]).contains(where: { $0 > 0 }) { sorted += 1 }
            if (0 ..< 4).contains(where: { b[8 + $0] > 23 }) { bones += 1 }
        }
    } }
    test(bad == 0, "indices are local and whole triangles"); test(caps == 0, "vertex caps hold, largest \(most)"); test(weights == 0, "weights add to 255"); test(sorted == 0, "weights sorted and limited by level"); test(bones == 0, "bones within the skeleton")
    var parts = 0, empty = 0, whole = 0, tris = [[Int]](repeating: [], count: 5), twins = 0, total = 0, held = [0, 0], men = 0
    most = [0, 0, 0, 0, 0]
    for p in 0 ..< 6 { for k in 0 ..< 3 { for r in 0 ..< 4 {
        var last: FigureLook?
        for s in 0 ..< 60 {
            let l = f.look(people: p, kind: k, role: r, seed: UInt32(s * 7919 + 13)), ids = (0 ..< 16).map { l.parts[$0] }.filter { $0 != 0xFFFF }
            parts = max(parts, ids.count)
            if ids.count < 4 { empty += 1 }
            for v in 3 ..< 5 { let n = f.joined(l, level: v); most[v] = max(most[v], n.vertices); held[v - 3] += n.vertices * 32 + n.indices * 2; if n.vertices > Figures.joinedCaps[v - 3] || n.indices == 0 { whole += 1 } }; men += 1
            for v in 0 ..< 5 { tris[v].append(ids.reduce(0) { $0 + Int(f.span($1, v).indexCount) / 3 }) }
            if let q = last { total += 1; if q.parts == l.parts && q.paint.a == l.paint.a { twins += 1 } }
            last = l
        }
    } } }
    test(parts <= 14, "at most \(parts) parts a man"); test(empty == 0, "every kind and role is dressed"); test(whole == 0, "every man joins within \(Figures.joinedCaps), largest \(most[3]) and \(most[4])"); test(twins == 0, "no neighbour matches in \(total) pairs")
    for v in 0 ..< 5 { print("level \(v) triangles mean \(tris[v].reduce(0, +) / tris[v].count) most \(tris[v].max()!)") }
    var lost = 0, wrong = 0, moved = [Float](repeating: 0, count: 4), counted = [Float](repeating: 0, count: 4)
    for id in f.names.indices { for l in 0 ..< 4 {
        let s = f.span(UInt16(id), l), t = f.span(UInt16(id), l + 1)
        for i in Int(s.vertexBase) ..< Int(s.vertexBase + s.vertexCount) {
            let to = (raw + i * 32 + 20).load(as: UInt32.self)
            if to == .max { if t.vertexCount > 0 { lost += 1 }; continue }
            if to < t.vertexBase || to >= t.vertexBase + t.vertexCount { wrong += 1; continue }
            let a = (raw + i * 32).assumingMemoryBound(to: Int16.self), b = (raw + Int(to) * 32).assumingMemoryBound(to: Int16.self)
            moved[l] += simd_length(V3(Float(a[0]) - Float(b[0]), Float(a[1]) - Float(b[1]), Float(a[2]) - Float(b[2]))) / 8192; counted[l] += 1
        }
    } }
    test(lost == 0 && wrong == 0, "every vertex glides to its own part one level down, mean mm \((0 ..< 4).map { Int(moved[$0] / max(1, counted[$0]) * 1000) })")
    var loose = Set<String>()
    for id in f.names.indices where f.names[id].contains("/weapon-") || f.names[id].contains("/off-") { for l in 0 ..< 5 {
        let s = f.span(UInt16(id), l), want: UInt8 = f.names[id].contains("/weapon-") ? 22 : 23
        for i in Int(s.vertexBase) ..< Int(s.vertexBase + s.vertexCount) { let b = (raw + i * 32).assumingMemoryBound(to: UInt8.self); if b[8] != want || b[12] != 255 { loose.insert(f.names[id]) } }
    } }
    test(loose.isEmpty, "weapons ride bone 22 and shields 23 \(loose.sorted().prefix(8))")
    var topped = [[Int]](repeating: [], count: 5)
    for q in 0 ..< 3000 { let l = f.look(people: q % 6, kind: q / 6 % 3, role: 0, seed: UInt32(q)); for v in 0 ..< 5 { topped[v].append((0 ..< 16).reduce(0) { let id = l.parts[$1]; guard id != 0xFFFF else { return $0 }; let n = f.names[Int(id)]; return ["/head-", "/hair-", "/beard-", "/helm-"].contains { n.contains($0) } ? $0 + Int(f.span(id, v).indexCount) / 3 : $0 }) } }
    for v in 0 ..< 5 { print("level \(v) head with hair, beard and helmet: mean \(topped[v].reduce(0, +) / topped[v].count) most \(topped[v].max()!)") }
    let look = f.look(people: 3, kind: 0, role: 0, seed: 77), n = f.joined(look, level: 3), pv = UnsafeMutableRawPointer.allocate(byteCount: n.vertices * 32, alignment: 16), px = UnsafeMutablePointer<UInt16>.allocate(capacity: n.indices), made = f.join(look, level: 3, vertices: pv, indices: px)
    test(made == n && (0 ..< n.indices).allSatisfy { Int(px[$0]) < n.vertices }, "join copies a man")
    pv.deallocate(); px.deallocate()
    print(String(format: "joined far bodies for 2,400 men %.1f MB", Double(held[0] + held[1]) / Double(men) * 2400 / 1e6))
    test(f.textures() != nil, "textures load")
    print(String(format: "memory %.1f MB, mesh %.1f MB", Double(f.bytes) / 1e6, Double(f.vertices!.length + f.indices!.length) / 1e6))
    test(f.bytes < 150_000_000, "under 150 MB")
    return good
}

@main private struct Run {
    static func main() {
        let list = Array(CommandLine.arguments.dropFirst())
        for what in list.isEmpty ? ["check"] : list { autoreleasepool { run(what) } }
    }

    static func run(_ what: String) {
        let out = ProcessInfo.processInfo.environment["OUT"] ?? "Build/Figures", level = Int(ProcessInfo.processInfo.environment["LEVEL"] ?? "0")!, base = UInt32(ProcessInfo.processInfo.environment["SEED"] ?? "1")!
        if what == "check" { exit(check() ? 0 : 1) }
        let front = Float(ProcessInfo.processInfo.environment["FRONT"] ?? "-1.35")!
        let ahead = V3(sin(front), 0, cos(front)), side = V3(cos(front), 0, -sin(front))
        func place(_ x: Float, _ z: Float) -> V3 { side * x - ahead * z }
        switch what {
        case "portrait":
            let s = Studio(1800, 760)
            let men = (0 ..< 6).map { soldier($0, 0, 0, base &* 31 &+ UInt32($0) &* 97, place(Float($0) * 0.95 - 2.4, 0), front, level) }
            s.torch(place(3.0, -2.4) + V3(0, 2.2, 0))
            s.fill(men)
            s.look(ahead * 7.0 + V3(0, 1.25, 0), V3(0, 0.98, 0), 19)
            write(s.picture(), "\(out)/portrait-\(level).png")
        case "face":
            let s = Studio(1800, 640)
            let men = (0 ..< 6).map { i -> Man in var m = soldier(i, 1, 0, base &* 53 &+ UInt32(i) &* 71, place(Float(i) * 3 - 7.5, 0), front, level); m.clip = .idleA; return m }
            s.torch(place(3.0, -2.4) + V3(0, 2.2, 0))
            let c = CGContext(data: nil, width: 1800, height: 640, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
            for i in 0 ..< 6 {
                var m = men[i]; m.place = .zero
                s.fill([m])
                let h = s.size(m) * 1.60 * [0.97, 0.99, 1, 1, 1.0, 0.98][i]
                s.look(ahead * 1.9 + side * 0.25 + V3(0, h + 0.05, 0), V3(0, h - 0.06, 0), 17)
                let q = s.picture()
                if let crop = q.cropping(to: CGRect(x: 750, y: 0, width: 300, height: 640)) { c.draw(crop, in: CGRect(x: i * 300, y: 0, width: 300, height: 640)) }
            }
            write(c.makeImage()!, "\(out)/face-\(level).png")
        case "mail":
            let s = Studio(1920, 1080)
            var men: [Man] = []
            for (want, helm) in [(["men/torso-mail"], "men/helm-0"), (["men/torso-mail"], "men/helm-13"), (["men/torso-surcoat", "men/torso-tunic", "men/torso-quilt"], "men/helm-9"), (["men/torso-plate"], "men/helm-1")] {
                for q in 1 ..< 6000 {
                    let look = Figures.shared.look(people: 3, kind: helm == "men/helm-9" ? 1 : 0, role: 0, seed: UInt32(q)), names = (0 ..< 16).compactMap { look.parts[$0] == 0xFFFF ? nil : Figures.shared.names[Int(look.parts[$0])] }
                    if names.contains(helm), want.contains(where: { names.contains($0) }) { men.append(soldier(3, helm == "men/helm-9" ? 1 : 0, 0, UInt32(q), place(Float(men.count) * 0.95 - 1.4, 0), front, 0)); break }
                }
            }
            for i in men.indices { men[i].bare = true }
            s.torch(place(2.0, -1.6) + V3(0, 2.4, 0))
            s.fill(men)
            s.look(ahead * 5 + V3(0, 1.6, 0), V3(0, 1.15, 0), 30)
            write(s.picture(), "\(out)/mail.png")
            print("men \(men.count)")
        case "bald":
            let s = Studio(1800, 640)
            s.torch(place(3.0, -2.4) + V3(0, 2.2, 0))
            let c = CGContext(data: nil, width: 1800, height: 1280, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
            for i in 0 ..< 12 {
                let p = i % 6
                var seed: UInt32 = base &* 53 &+ UInt32(i) &* 71
                for q in 0 ..< 4000 {
                    let look = Figures.shared.look(people: p, kind: 1, role: 0, seed: seed &+ UInt32(q))
                    let names = (0 ..< 16).compactMap { look.parts[$0] == 0xFFFF ? nil : Figures.shared.names[Int(look.parts[$0])] }
                    if names.contains(where: { $0.contains("/hair-") }) || q == 3999 { seed = seed &+ UInt32(q); break }
                }
                var m = soldier(p, 1, 0, seed, .zero, front + (i < 6 ? 0.5 : 2.4), level)
                m.clip = .idleA; m.head = true
                s.fill([m])
                let h = s.size(m) * 1.60
                s.look(ahead * 2.9 + V3(0, h + 0.05, 0), V3(0, h - 0.06, 0), 17)
                if let crop = s.picture().cropping(to: CGRect(x: 750, y: 0, width: 300, height: 640)) { c.draw(crop, in: CGRect(x: p * 300, y: i < 6 ? 640 : 0, width: 300, height: 640)) }
            }
            write(c.makeImage()!, "\(out)/bald-\(level).png")
        case "inside":
            let s = Studio(1800, 760)
            s.torch(place(3.0, -2.4) + V3(0, 2.2, 0))
            var men: [Man] = []
            for (p, want) in [(0, "off-slab"), (1, "off-buckler"), (2, "off-round"), (3, "off-kite"), (4, "off-heater"), (5, "off-clad")] {
                for q in 1 ..< 6000 {
                    let look = Figures.shared.look(people: p, kind: 0, role: 0, seed: UInt32(q))
                    let names = (0 ..< 16).compactMap { look.parts[$0] == 0xFFFF ? nil : Figures.shared.names[Int(look.parts[$0])] }
                    if names.contains(where: { $0.hasSuffix(want) }), !names.contains(where: { $0.contains("cloak") }) { men.append(soldier(p, 0, 0, UInt32(q), place(Float(p) * 1.05 - 2.6, 0), front + 2.5, level)); break }
                }
            }
            s.fill(men)
            s.look(ahead * 7.0 + V3(0, 1.45, 0), V3(0, 0.98, 0), 19)
            write(s.picture(), "\(out)/inside.png")
            print("men \(men.count)")
        case "near", "group", "far":
            let distance: Float = what == "near" ? 5 : what == "group" ? 15 : 40
            let s = Studio(1920, 1080)
            var men: [Man] = []
            let rows = what == "near" ? 3 : what == "group" ? 6 : 14, files = what == "near" ? 6 : what == "group" ? 12 : 34
            for r in 0 ..< rows { for f in 0 ..< files {
                let seed = base &+ UInt32(r * 101 + f * 7 + 3) &* 2_654_435, j = V3(Motion.unitValue(seed, 1) - 0.5, 0, Motion.unitValue(seed, 2) - 0.5) * 0.4
                let gap: Float = what == "near" ? 2.0 : 1.4, away = distance + Float(r) * gap, tall = Float(1080) * 1.76 / (2 * away * tan(0.5 * 38 * .pi / 180))
                men.append(soldier(level == 9 ? (f / 3) % 6 : 3, f % 7 == 5 ? 1 : 0, r == 0 && f == files / 2 ? 1 : 0, seed, place((Float(f) - Float(files - 1) / 2) * 0.92, Float(r) * gap) + j, front, Figures.level(pixels: tall)))
            } }
            s.torch(place(2.0, -1.6) + V3(0, 2.4, 0))
            s.fill(men)
            s.look(ahead * distance + V3(0, 1.7, 0), V3(0, 1.05, 0), 38)
            write(s.picture(), "\(out)/\(what).png")
            print("men \(men.count) triangles \(s.drawn)")
        case "levels":
            let s = Studio(1800, 760)
            s.torch(place(3.0, -2.4) + V3(0, 2.2, 0))
            s.fill((0 ..< 10).map { i in var m = soldier([3, 0][i / 5], 0, 0, base &* 31 &+ 291, place(Float(i) * 1.0 - 4.5, 0), front, i % 5); m.clip = .idleA; m.phase = 0.2; m.heading = front; m.turn = 0; return m })
            s.look(ahead * 11 + V3(0, 1.3, 0), V3(0, 0.95, 0), 19)
            write(s.picture(), "\(out)/levels.png")
        case "blind", "looks":
            let f = Figures.shared, s = Studio(64, 64), b = BlindScene(device: s.device, queue: s.queue), env = ProcessInfo.processInfo.environment, place = what == "blind" ? (env["ROOT"] ?? ".") + "/Build/Evidence/bodies-five" : out + "/looks", only = env["ONLY"].map { Set($0.split(separator: ",").map(String.init)) }
            try? FileManager.default.createDirectory(atPath: place, withIntermediateDirectories: true)
            b.scene.rootNode.addChildNode(s.crowd)
            func seek(_ people: Int, _ kinds: [Int], _ must: [[String]], _ never: [String], _ from: Int = 1) -> (Int, UInt32) {
                for q in from ..< from + 20000 { for k in kinds {
                    let l = f.look(people: people, kind: k, role: 0, seed: UInt32(q)), names = (0 ..< 16).compactMap { l.parts[$0] == 0xFFFF ? nil : f.names[Int(l.parts[$0])] }
                    if must.allSatisfy({ m in names.contains { n in m.contains { n.contains($0) } } }), !names.contains(where: { n in never.contains { n.contains($0) } }) { return (k, UInt32(q)) }
                } }
                print("no such man", people, must); return (0, 1)
            }
            let wants: [([Int], [[String]], [String])] = [
                ([0], [["arms-bare"], ["off-buckler"]], ["cloak", "plate"]), ([0], [["/beard"], ["helm-"], ["off-"]], ["cloak"]), ([0], [["torso-mail"], ["helm-0"], ["cloak-long"]], []), ([0], [["helm-9"], ["off-"]], []),
                ([0, 2], [["torso-plate", "torso-lord"]], ["cloak"]), ([0, 1, 2], [["hair-long"]], ["helm", "cloak"]), ([0, 1, 2], [["hair-"]], ["helm", "cloak", "hair-under"]), ([0], [["furvest"], ["off-"]], ["helm"]),
            ]
            let stands: [(Motion.Clip, Float)] = [(.idleE, 0.4), (.waitOther, 0.3), (.waitWeight, 0.5), (.idleA, 0.7), (.idleC, 0.5), (.waitLook, 0.3), (.waitListen, 0.4), (.idleB, 0.15)]
            let found = zip(BlindScene.men, wants).map { seek($0.1, $1.0, $1.1, $1.2) }
            if env["NAMES"] != nil { for (m, q) in zip(BlindScene.men, found) { let l = f.look(people: m.1, kind: q.0, role: 0, seed: q.1); print(m.0, (0 ..< 16).compactMap { l.parts[$0] == 0xFFFF ? nil : f.names[Int(l.parts[$0])] }.joined(separator: " ")) } }
            for light in BlindScene.lights where env["LIGHT"] == nil || env["LIGHT"] == light { for side in BlindScene.sides { for d in env["DIST"].map({ $0.split(separator: ",").map { Float($0)! } }) ?? BlindScene.distances where env["AWAY"] == nil || env["AWAY"] == "\(Int(d))" {
                if let only, !only.contains(BlindScene.name(light, side, d).replacingOccurrences(of: ".png", with: "")) { continue }
                let places = b.set(light: light, side: side, distance: d)
                s.fill(zip(places, zip(found, stands)).map { p, w in
                    let q = w.0
                    var m = Man(people: p.people, kind: q.0, role: 0, seed: q.1, place: p.spot, heading: p.heading, clip: w.1.0, phase: w.1.1, level: 0)
                    m.tall = p.scale
                    m.level = Figures.level(pixels: Float(BlindScene.high) * 1.76 * p.scale / (2 * simd_length(p.spot - b.eye.simdPosition) * tan(0.5 * 42 * .pi / 180)))
                    return m
                })
                b.settle()
                b.save(place + "/" + BlindScene.name(light, side, d))
                for q in (env["POSES"] ?? "").split(separator: ",") {
                    let r = q.split(separator: ":"), clip = Motion.Clip.allCases.first { "\($0)" == String(r[0]) }!
                    s.fill(zip(places, found).map { p, w in
                        var m = Man(people: p.people, kind: w.0, role: 0, seed: w.1, place: p.spot, heading: p.heading, clip: clip, phase: Float(r[1])!, level: 0)
                        m.tall = p.scale
                        m.level = Figures.level(pixels: Float(BlindScene.high) * 1.76 * p.scale / (2 * simd_length(p.spot - b.eye.simdPosition) * tan(0.5 * 42 * .pi / 180)))
                        return m
                    })
                    b.settle()
                    b.save(place + "/" + BlindScene.name(light, side, d).replacingOccurrences(of: ".png", with: "-\(r[0]).png"))
                }
            } } }
            for light in BlindScene.lights where (env["LIGHT"] == nil || env["LIGHT"] == light) && (env["AWAY"] == nil || env["AWAY"] == "0") { for many in [false, true] {
                if let only, !only.contains(light + (many ? "-thirty-25" : "-five-08")) { continue }
                let places = many ? b.thirty(light: light) : b.five(light: light)
                s.fill(places.map { p in
                    var m = Man(people: p.people, kind: p.kind, role: 0, seed: p.seed, place: p.spot, heading: p.heading, clip: stands[Int((p.seed >> 9) % 8)].0, phase: Float(p.seed % 97) / 97, level: 0)
                    m.tall = p.scale
                    m.level = Figures.level(pixels: Float(BlindScene.high) * 1.76 * p.scale / (2 * simd_length(p.spot - b.eye.simdPosition) * tan(0.5 * 42 * .pi / 180)))
                    return m
                })
                b.settle()
                b.save(place + "/" + light + (many ? "-thirty-25.png" : "-five-08.png"))
            } }
            print("saved", place)
        case "people":
            let env = ProcessInfo.processInfo.environment, f = Figures.shared, s = Studio(64, 64), b = BlindScene(device: s.device, queue: s.queue)
            let races = ["orcs", "goblins", "clans", "men", "elves", "dwarves"], place: String = out + "/people"
            try? FileManager.default.createDirectory(atPath: place, withIntermediateDirectories: true)
            b.scene.rootNode.addChildNode(s.crowd)
            let away: Float = Float(env["AWAY"] ?? "4.6")!
            for (p, race) in races.enumerated() where env["PEOPLE"] == nil || env["PEOPLE"]!.contains(race) {
                var found: [(Int, UInt32)] = [], q: UInt32 = 1
                let kinds: [Int] = [0, 1, 0, 1, 2, 0, 1]
                for i in 0 ..< 7 {
                    var tries = 0
                    while tries < 6000 {
                        q += 1; tries += 1
                        let kind = tries < 3000 ? kinds[i] : (kinds[i] + tries) % 3
                        let l = f.look(people: p, kind: kind, role: 0, seed: q), names: [String] = (0 ..< 16).compactMap { l.parts[$0] == 0xFFFF ? nil : f.names[Int(l.parts[$0])] }
                        let hood = names.contains { $0.hasSuffix("helm-9") || $0.hasSuffix("cowl") }, helm = names.contains { $0.contains("helm-") } && !hood, bare = !hood && !helm
                        if (i < 2 && helm) || (i > 1 && i < 4 && hood) || (i > 3 && bare) { found.append((kind, q)); break }
                    }
                    if tries >= 6000 { found.append((kinds[i], q)) }
                }
                for light in BlindScene.lights where env["LIGHT"] == nil || env["LIGHT"] == light { for side in BlindScene.sides where env["SIDE"] == nil || env["SIDE"] == side {
                    let base = b.set(light: light, side: side, distance: away)[0], flat = b.eye.simdPosition, ahead = simd_normalize(SIMD3<Float>(flat.x, 0, flat.z)), right = SIMD3<Float>(ahead.z, 0, -ahead.x)
                    s.fill(found.enumerated().map { i, k in
                        let spot: SIMD3<Float> = right * (Float(i) - 3) * 0.86
                        var m = Man(people: p, kind: k.0, role: 0, seed: k.1, place: spot, heading: base.heading, clip: .waitLook, phase: 0.975, level: 0)
                        m.bare = env["SHIELD"] == nil
                        let far: Float = 2 * away * tan(0.5 * 42 * .pi / 180)
                        m.level = Figures.level(pixels: Float(BlindScene.high) * 1.76 / far)
                        return m
                    })
                    b.settle()
                    b.save("\(place)/\(race)-\(light)-\(side).png")
                } }
            }
        case "gain":
            let s = Studio(640, 380), share = Int(ProcessInfo.processInfo.environment["STEP"] ?? "0")!, f = Figures.shared
            s.torch(place(3.0, -2.4) + V3(0, 2.2, 0))
            for n in s.scene.rootNode.childNodes where n.geometry is SCNPlane { n.isHidden = true }
            let away = Float(380) * 1.76 / (2 * 95 * tan(0.5 * 38 * .pi / 180))
            s.look(ahead * away + V3(0, 1.2, 0), V3(0, 0.95, 0), 38)
            func pixels() -> [SIMD4<Float>] {
                s.frame()
                var raw = [Float16](repeating: 0, count: 640 * 380 * 4)
                s.color.getBytes(&raw, bytesPerRow: 640 * 8, from: MTLRegionMake2D(0, 0, 640, 380), mipmapLevel: 0)
                var out: [SIMD4<Float>] = []
                for i in 0 ..< 640 * 380 { let a = Float(raw[i * 4]), b = Float(raw[i * 4 + 1]), c = Float(raw[i * 4 + 2]); out.append(SIMD4<Float>(a, b, c, 0)) }
                return out
            }
            s.fill([]); _ = pixels()
            let empty = pixels()
            let spots: [Float] = [-2.4, 0, 2.4], turns: [Float] = [0, 2.1, 4.2]
            var seen = Set<String>(), lines: [String] = []
            for q in 0 ..< 9000 {
                let p = q % 6, kind = q / 6 % 3, role = q % 7 == 3 ? 1 + q / 7 % 3 : 0, look = f.look(people: p, kind: kind, role: role, seed: UInt32(q))
                for i in 0 ..< 16 where look.parts[i] != 0xFFFF {
                    let name = f.names[Int(look.parts[i])]
                    guard seen.insert(name).inserted, Int(look.parts[i]) % 3 == share else { continue }
                    var sum: [Float] = [0, 0, 0], area: [Float] = [0, 0, 0]
                    for k in 0 ..< 3 {
                        s.fill((0 ..< 3).map { t in var m = soldier(p, kind, role, UInt32(q), side * spots[t], front + turns[t], k + 2); m.only = name; m.clip = .idleA; return m })
                        for (a, e) in zip(pixels(), empty) where simd_reduce_max(simd_abs(a - e)) > 0.0015 { let g: Float = simd_dot(a, SIMD4<Float>(0.3, 0.6, 0.1, 0)); sum[k] += g; area[k] += 1 }
                    }
                    guard area[0] > 20, area[1] > 10 else { continue }
                    let one: Float = sum[0] / area[0], two: Float = sum[1] / area[1], three: Float = area[2] > 0 ? sum[2] / area[2] : 0
                    let r1: Float = two / one, r2: Float = three / one, a1: Float = area[1] / area[0], a2: Float = area[2] / area[0]
                    lines.append(name + " \(r1) \(r2) \(a1) \(a2) \(area[0])")
                }
            }
            try! lines.joined(separator: "\n").write(toFile: "/tmp/figgain-\(share).txt", atomically: true, encoding: .utf8)
            print("parts \(lines.count)")
        case "same":
            let s = Studio(640, 760), step = Int(ProcessInfo.processInfo.environment["STEP"] ?? "2")!, tall = Figures.pixelsTall[step], zoom = max(1, Int(560 / tall)), w = 300, h = 640
            s.torch(place(3.0, -2.4) + V3(0, 2.2, 0))
            let c = CGContext(data: nil, width: w * 6, height: h * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
            c.interpolationQuality = .none
            for i in 0 ..< 6 { for k in 0 ..< 2 {
                let away = Float(760) * 1.76 / (2 * (tall + (k == 0 ? 1 : -1)) * tan(0.5 * 38 * .pi / 180))
                var m = soldier(i, i == 4 ? 1 : 0, 0, base &* 131 &+ UInt32(i) &* 977, .zero, front + 0.3, step + k)
                m.turn = 0
                s.fill([m])
                s.look(ahead * away + V3(0, 1.2, 0), V3(0, 0.95, 0), 38)
                let cw = w / zoom, ch = h / zoom
                if let crop = s.picture().cropping(to: CGRect(x: 320 - cw / 2, y: 380 - ch / 2, width: cw, height: ch)) { c.draw(crop, in: CGRect(x: i * w, y: k == 0 ? h : 0, width: cw * zoom, height: ch * zoom)) }
            } }
            write(c.makeImage()!, "\(out)/same-\(step).png")
        case "match":
            let s = Studio(640, 760)
            s.torch(place(3.0, -2.4) + V3(0, 2.2, 0))
            func pixels() -> [SIMD3<Float>] {
                s.frame(); s.frame()
                var raw = [Float16](repeating: 0, count: 640 * 760 * 4)
                s.color.getBytes(&raw, bytesPerRow: 640 * 8, from: MTLRegionMake2D(0, 0, 640, 760), mipmapLevel: 0)
                var out: [SIMD3<Float>] = []
                for i in 0 ..< 640 * 760 { let a = Float(raw[i * 4]), b = Float(raw[i * 4 + 1]), c = Float(raw[i * 4 + 2]); out.append(SIMD3<Float>(a, b, c)) }
                return out
            }
            for step in 0 ..< 4 {
                let away = Float(760) * 1.76 / (2 * Figures.pixelsTall[step] * tan(0.5 * 38 * .pi / 180))
                s.look(ahead * away + V3(0, 1.7, 0), V3(0, 0.95, 0), 38)
                s.fill([])
                let empty = pixels()
                var ratio = SIMD3<Float>.zero, cover: Float = 0, worst: Float = 0
                for i in 0 ..< 18 {
                    var sums = [SIMD3<Float>.zero, .zero], area: [Float] = [0, 0]
                    for k in 0 ..< 2 {
                        s.fill([soldier(i % 6, i / 6 % 3, 0, base &+ UInt32(i) &* 7717, .zero, front, step + k)])
                        for (p, e) in zip(pixels(), empty) where simd_reduce_max(simd_abs(p - e)) > 0.0015 { sums[k] += p; area[k] += 1 }
                    }
                    let one: SIMD3<Float> = sums[0] / area[0], two: SIMD3<Float> = sums[1] / area[1]
                    let r: SIMD3<Float> = two / one
                    ratio += r / Float(18)
                    cover += area[1] / area[0] / Float(18)
                    worst = max(worst, abs(r.y - 1))
                    if abs(r.y - 1) > 0.15 {
                        let l = Figures.shared.look(people: i % 6, kind: i / 6 % 3, role: 0, seed: base &+ UInt32(i) &* 7717)
                        var names = ""
                        for k in 0 ..< 16 where l.parts[k] != 0xFFFF { names += " " + Figures.shared.names[Int(l.parts[k])] }
                        print("  man \(i) kit \(l.kit) x\(r.y) from \(one.y) area x\(area[1] / area[0])" + names)
                    }
                }
                print(String(format: "level %d to %d at %.0f pixels: brightness x%.2f %.2f %.2f, area x%.2f, worst man %.0f%%", step, step + 1, Figures.pixelsTall[step], ratio.x, ratio.y, ratio.z, cover, worst * 100))
            }
        case "clockmelee", "clockview":
            let s = Studio(3024, 1964), close = what == "clockmelee"
            var men: [Man] = [], count = [0, 0, 0, 0, 0]
            for r in 0 ..< (close ? 16 : 32) { for f in 0 ..< (close ? 20 : 60) {
                let seed = base &+ UInt32(r * 101 + f * 7 + 3) &* 2_654_435, j = V3(Motion.unitValue(seed, 1) - 0.5, 0, Motion.unitValue(seed, 2) - 0.5) * 0.5
                let away = (close ? 2.2 : 90) + Float(r) * 1.15, tall = Float(1964) * 1.76 / (2 * away * tan(0.5 * 38 * .pi / 180)), l = Figures.level(pixels: tall)
                count[l] += 1
                men.append(soldier((f / 5 + r / 4) % 6, f % 7 == 5 ? 1 : 0, 0, seed, place((Float(f) - Float(close ? 19 : 59) / 2) * 0.95, Float(r) * 1.15) + j, front, l))
            } }
            s.torch(place(2.0, -1.6) + V3(0, 2.4, 0))
            s.look(ahead * (close ? 2.2 : 90) + V3(0, close ? 1.7 : 30, 0), V3(0, 1.05, 0), 38)
            func median() -> Double { for _ in 0 ..< 6 { s.frame() }; return (0 ..< 40).map { _ in s.frame() }.sorted()[14] }
            let empty = median()
            s.fill(men)
            let full = median()
            s.crowd.childNodes.forEach { n in n.geometry!.materials.forEach { m in m.shaderModifiers = nil; m.diffuse.contents = NSColor.gray } }
            let plain = median()
            print(String(format: "%@ men %d levels %@ triangles %d: empty %.2f ms, figures %.2f ms, plain grey same shapes %.2f ms", what, men.count, "\(count)", s.drawn, empty, full, plain))
        default: print("check | portrait | face | near | group | far | levels")
        }
    }
}

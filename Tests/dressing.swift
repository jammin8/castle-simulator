import AppKit
import Metal
import SceneKit
import simd

func groundHeight(_ x: Float, _ z: Float) -> Float { Float(Site.height(Double(x), Double(z))) }

private typealias V = SIMD3<Float>

private final class Shape {
    var points: [V] = [], normals: [V] = []

    func quad(_ a: V, _ b: V, _ c: V, _ d: V, _ out: V) {
        var n = simd_normalize(simd_cross(b - a, c - a))
        let turned = simd_dot(n, out) < 0
        if turned { n = -n }
        points += turned ? [a, c, b, a, d, c] : [a, b, c, a, c, d]
        normals += [V](repeating: n, count: 6)
    }

    func node(_ name: String, _ tone: CGFloat) -> SCNNode {
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: points.map { SCNVector3($0) }), SCNGeometrySource(normals: normals.map { SCNVector3($0) })],
                            elements: [SCNGeometryElement(indices: (0..<UInt32(points.count)).map { $0 }, primitiveType: .triangles)])
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(white: tone, alpha: 1)
        m.roughness.contents = 0.85
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.name = name
        return n
    }
}

private func fortress() -> SCNNode {
    let root = SCNNode()
    root.name = "Vesper Reach"
    let up = V(0, 1, 0)
    func box(_ shape: Shape, _ a: V, _ b: V, _ half: Float, _ low: Float, _ topA: Float, _ topB: Float) {
        let t = simd_normalize(b - a), n = V(-t.z, 0, t.x) * half
        func p(_ q: V, _ s: Float, _ y: Float) -> V { V(q.x + n.x * s, y, q.z + n.z * s) }
        for s: Float in [-1, 1] { shape.quad(p(a, s, low), p(b, s, low), p(b, s, topB), p(a, s, topA), n * s) }
        shape.quad(p(a, -1, topA), p(b, -1, topB), p(b, 1, topB), p(a, 1, topA), up)
        shape.quad(p(a, -1, low), p(a, 1, low), p(a, 1, topA), p(a, -1, topA), -t)
        shape.quad(p(b, -1, low), p(b, 1, low), p(b, 1, topB), p(b, -1, topB), t)
        if low > 1 + min(groundHeight(a.x, a.z), groundHeight(b.x, b.z)) { shape.quad(p(a, -1, low), p(b, -1, low), p(b, 1, low), p(a, 1, low), -up) }
    }
    let plain = Shape()
    var broken = 0
    for wall in Site.walls {
        let a = V(Float(wall.from.x), 0, Float(wall.from.z)), b = V(Float(wall.to.x), 0, Float(wall.to.z)), long = simd_distance(a, b), t = (b - a) / long
        var cuts: [(Float, Float)] = []
        for g in Site.gates where g.kind != .ramp || g.ring == .terrace {
            if g.ring == wall.ring, g.side == wall.side, Site.distance(g.at, wall.from, wall.to) < 1.6 {
                let s = simd_dot(V(Float(g.at.x), 0, Float(g.at.z)) - a, t)
                if s > 0, s < long { cuts.append((s, Float(g.width) * 0.5)) }
            }
        }
        let steps = Int(long / 2)
        for i in 0..<steps {
            let s = long * Float(i) / Float(steps), e = long * Float(i + 1) / Float(steps), m = (s + e) / 2
            let p = a + t * s, q = a + t * e, tall = Float(wall.height)
            let cut = cuts.contains { abs(m - $0.0) < $0.1 }
            let gp = groundHeight(p.x, p.z), gq = groundHeight(q.x, q.z)
            if cut && wall.ring == .terrace { continue }
            let group = wall.id == 0 && (abs(p.x + 15) < 5 || abs(p.x - 15) < 5) && !cut
            let shape = group ? Shape() : plain
            box(shape, p, q, Float(wall.thickness) / 2, cut ? min(gp, gq) + 4.2 : min(gp, gq) - 2, gp + tall, gq + tall)
            if group {
                let name = p.x < 0 ? "breach0" : "breach1"
                let holder = root.childNode(withName: name, recursively: false) ?? { let n = SCNNode(); n.name = name; root.addChildNode(n); return n }()
                holder.addChildNode(shape.node("Weathered masonry", 0.3))
                broken += 1
            }
        }
    }
    root.addChildNode(plain.node("Weathered masonry", 0.3))
    let corners = Site.walls.filter { $0.ring == .outer && $0.id > 0 }.map(\.from) + [Site.walls[0].to]
    for (i, c) in corners.prefix(6).enumerated() {
        let shape = Shape(), x = Float(c.x), z = Float(c.z), y = groundHeight(x, z)
        for k in 0..<16 {
            let a = Float(k) * .pi / 8, b = Float(k + 1) * .pi / 8, p = V(x + sin(a) * 4.5, 0, z + cos(a) * 4.5), q = V(x + sin(b) * 4.5, 0, z + cos(b) * 4.5)
            shape.quad(V(p.x, y - 3, p.z), V(q.x, y - 3, q.z), V(q.x, y + 13, q.z), V(p.x, y + 13, p.z), p + q - V(x, 0, z) * 2)
            shape.points += [V(x, y + 13, z), V(p.x, y + 13, p.z), V(q.x, y + 13, q.z)]
            shape.normals += [up, up, up]
        }
        let holder = SCNNode()
        holder.name = "tower\(i)"
        holder.addChildNode(shape.node("Weathered masonry", 0.3))
        root.addChildNode(holder)
    }
    return root
}

private func land() -> SCNNode {
    let shape = Shape()
    for i in -60..<60 { for j in -70..<25 {
        func p(_ a: Int, _ b: Int) -> V { let x = Float(a) * 2, z = Float(b) * 2; return V(x, groundHeight(x, z), z) }
        shape.quad(p(i, j), p(i, j + 1), p(i + 1, j + 1), p(i + 1, j), V(0, 1, 0))
    } }
    return shape.node("ground", 0.16)
}

@main struct Check {
    static func main() {
        setbuf(stdout, nil)
        _ = NSApplication.shared
        var args = Array(CommandLine.arguments.dropFirst())
        func flag(_ name: String) -> Bool {
            guard let i = args.firstIndex(of: name) else { return false }
            args.remove(at: i)
            return true
        }
        let timing = flag("--time"), checks = flag("--check"), ruin = flag("--fall")
        let names = Set(args), folder = "Build/Evidence/dressing"
        let scene = SCNScene(), root = scene.rootNode
        root.addChildNode(fortress())
        root.addChildNode(land())
        let begun = CACurrentMediaTime(), dressing = Dressing()
        dressing.audit = true
        dressing.build(root: root)
        print(String(format: "build %.0f ms", (CACurrentMediaTime() - begun) * 1000))
        print(dressing.report)
        let faults = dressing.faults()
        print("faults \(faults.count)")
        faults.prefix(40).forEach { print($0) }
        var counts: [Int] = [], spent: [Double] = []
        for k in 0..<300 {
            let from = CACurrentMediaTime()
            dressing.update(100 + Double(k / 2) / 60, wind: SIMD2(4, 1.5))
            spent.append((CACurrentMediaTime() - from) * 1000)
            counts.append(dressing.writes)
        }
        dressing.remove("tower0", time: 102.5)
        dressing.update(103, wind: SIMD2(4, 1.5))
        let falling = dressing.writes
        dressing.update(111, wind: SIMD2(4, 1.5))
        dressing.update(111.1, wind: SIMD2(4, 1.5))
        let landed = dressing.writes
        dressing.reset()
        print("writes first \(counts[0]) moving \(counts[2]) paused \(counts[3]) falling \(falling) landed \(landed)", String(format: "update median %.3f ms", spent.sorted()[150]))
        if checks { exit(faults.isEmpty ? 0 : 1) }

        let eye = SCNNode()
        eye.name = "eye"
        eye.camera = SCNCamera()
        eye.camera!.fieldOfView = 48
        eye.camera!.zNear = 0.1
        eye.camera!.zFar = 600
        eye.camera!.wantsHDR = true
        eye.camera!.wantsExposureAdaptation = false
        eye.camera!.exposureOffset = 0
        root.addChildNode(eye)
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light!.type = .directional
        sun.light!.intensity = 900
        sun.light!.castsShadow = true
        sun.light!.shadowMapSize = CGSize(width: 2048, height: 2048)
        sun.light!.shadowSampleCount = 8
        sun.light!.maximumShadowDistance = 90
        sun.light!.shadowBias = 2
        sun.simdEulerAngles = V(-0.8, 0.7, 0)
        root.addChildNode(sun)
        scene.lightingEnvironment.contents = NSColor(white: 0.55, alpha: 1)
        scene.background.contents = NSColor(white: 0.45, alpha: 1)
        let device = MTLCreateSystemDefaultDevice()!, renderer = SCNRenderer(device: device, options: nil), queue = device.makeCommandQueue()!
        renderer.scene = scene
        renderer.pointOfView = eye

        let views: [(String, V, V)] = [
            ("whole", V(-60, 62, 62), V(0, 2, -44)),
            ("westward", V(-22, 3.2, -8), V(-39, 1.2, -25)),
            ("eastward", V(22, 3.2, -8), V(39, 1.2, -25)),
            ("terrace", V(-22, 10, -52), V(-42, 7.4, -72)),
            ("northward", V(-14, 17, -88), V(-38, 13, -92)),
            ("smithy", dressing.spot("smithy").0, dressing.spot("smithy").1),
            ("stable", dressing.spot("stable").0, dressing.spot("stable").1),
            ("outside", V(-60, 5, 20), V(-34, 4, 0)),
        ]
        var clock = 100.0
        func pose(_ v: (String, V, V)) {
            eye.simdPosition = v.1
            eye.simdLook(at: v.2, up: V(0, 1, 0), localFront: V(0, 0, -1))
            clock += 1.0 / 60
            dressing.update(clock, wind: SIMD2(4, 1.5))
            SCNTransaction.flush()
        }
        func shoot(_ v: (String, V, V), _ name: String) {
            pose(v)
            let image = renderer.snapshot(atTime: clock, with: CGSize(width: 1512, height: 982), antialiasingMode: .multisampling4X)
            try! NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
            print("\(name) \(dressing.drawn)")
        }
        let chosen = views.filter { names.isEmpty || names.contains($0.0) }
        if ruin {
            let v = ("fall", V(-58, 7, 16), V(-44, 6, 0))
            shoot(v, "kit-fallbefore")
            root.childNode(withName: "tower0", recursively: true)?.isHidden = true
            dressing.remove("tower0", time: clock)
            for i in 0..<3 { clock += 0.45; shoot(v, "kit-fall\(i)") }
            exit(0)
        }
        if !timing { for v in chosen { shoot(v, "kit-\(v.0)") }; exit(0) }

        func texture(_ format: MTLPixelFormat) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: 3024, height: 1964, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)!
        }
        let color = texture(.rgba16Float), depth = texture(.depth32Float)
        eye.camera!.wantsHDR = false
        for v in chosen {
            var times: [[Double]] = [[], []]
            for k in 0..<96 {
                let on = k / 8 % 2 == 0
                dressing.node.isHidden = !on
                pose(v)
                let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
                p.colorAttachments[0].texture = color
                p.colorAttachments[0].loadAction = .clear
                p.depthAttachment.texture = depth
                p.depthAttachment.loadAction = .clear
                p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
                renderer.render(atTime: clock, viewport: CGRect(x: 0, y: 0, width: 3024, height: 1964), commandBuffer: c, passDescriptor: p)
                c.commit()
                c.waitUntilCompleted()
                if k % 8 > 1 { times[on ? 0 : 1].append((c.gpuEndTime - c.gpuStartTime) * 1000) }
            }
            let mid = times.map { $0.sorted()[$0.count / 2] }
            dressing.node.isHidden = false
            print(v.0, String(format: "with %.2f without %.2f cost %.2f ms", mid[0], mid[1], mid[0] - mid[1]), dressing.drawn)
        }
        exit(0)
    }
}

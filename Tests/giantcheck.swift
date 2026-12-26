import AppKit
import Metal
import SceneKit
import simd

private typealias V3 = SIMD3<Float>

private func warmth(_ kelvin: Double) -> SIMD3<Double> {
    func body(_ t: Double) -> SIMD3<Double> {
        let a = 1000 / min(15000, max(1667, t))
        let x = t < 4000 ? -0.2661239 * a * a * a - 0.2343589 * a * a + 0.8776956 * a + 0.179910 : -3.0258469 * a * a * a + 2.1070379 * a * a + 0.2226347 * a + 0.240390
        let y = t < 2222 ? -1.1063814 * x * x * x - 1.34811020 * x * x + 2.18555832 * x - 0.20219683
            : t < 4000 ? -0.9549476 * x * x * x - 1.37418593 * x * x + 2.09137015 * x - 0.16748867 : 3.0817580 * x * x * x - 5.87338670 * x * x + 3.75112997 * x - 0.37001483
        let p = SIMD3(x / y, 1, (1 - x - y) / y)
        return SIMD3(max(0.004, 3.2406 * p.x - 1.5372 * p.y - 0.4986 * p.z), max(0.004, -0.9689 * p.x + 1.8758 * p.y + 0.0415 * p.z), max(0.004, 0.0557 * p.x - 0.2040 * p.y + 1.0570 * p.z))
    }
    var c = body(kelvin) / body(3400)
    c += (simd_dot(c, SIMD3(0.2126, 0.7152, 0.0722)) - c) * 0.15
    return c / c.max()
}

private func paint(_ c: SIMD3<Double>) -> NSColor {
    NSColor(cgColor: CGColor(colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, components: [c.x, c.y, c.z, 1])!)!
}

nonisolated(unsafe) private var hill = false
private func ground(_ x: Float, _ z: Float) -> Float {
    if hill { return x * -0.62 + z * 0.12 + 0.30 * sin(x * 0.31 + 0.5) * cos(z * 0.23) + 0.05 * sin(x * 1.3 + z * 1.1) }
    return 0.34 * sin(x * 0.21 + 0.5) * cos(z * 0.17) + 0.16 * sin(x * 0.63 + z * 0.31) + 0.07 * sin(z * 1.27 - x * 0.7) + 0.035 * sin(x * 2.3 + z * 1.9)
}

private enum Light: String, CaseIterable { case moon, torch, lightning, day }

private final class Studio {
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue
    let scene = SCNScene()
    let eye = SCNNode()
    let renderer: SCNRenderer
    let giants: Giants
    let wide: Int, high: Int
    let color: MTLTexture, depth: MTLTexture, smooth: MTLTexture
    let bolt = SCNNode()
    var moons: [SCNNode] = []
    var torches: [SCNNode] = []
    var man = SCNNode()
    var time: Double = 0

    init(_ wide: Int, _ high: Int, samples: Int) {
        self.wide = wide
        self.high = high
        queue = device.makeCommandQueue()!
        let gpu = device
        func make(_ format: MTLPixelFormat, _ count: Int, _ mode: MTLStorageMode) -> MTLTexture {
            let d = MTLTextureDescriptor()
            d.pixelFormat = format
            d.width = wide
            d.height = high
            d.sampleCount = count
            d.textureType = count > 1 ? .type2DMultisample : .type2D
            d.usage = mode == .shared ? [.renderTarget, .shaderRead] : .renderTarget
            d.storageMode = mode
            return gpu.makeTexture(descriptor: d)!
        }
        color = make(.rgba16Float, 1, .shared)
        smooth = make(.rgba16Float, samples, .private)
        depth = make(.depth32Float, samples, .private)
        giants = Giants(root: scene.rootNode, ground: ground)
        renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = eye
        renderer.autoenablesDefaultLighting = false
        eye.camera = SCNCamera()
        eye.camera!.zNear = 0.4
        eye.camera!.zFar = 700
        eye.camera!.fieldOfView = 48
        eye.camera!.wantsHDR = false
        scene.rootNode.addChildNode(eye)
        land()
        lights()
        person()
    }

    private func land() {
        let n = 280, size: Float = 150
        var points: [SCNVector3] = [], normals: [SCNVector3] = [], uv: [CGPoint] = [], faces: [Int32] = []
        for j in 0...n {
            for i in 0...n {
                let x = (Float(i) / Float(n) - 0.5) * size, z = (Float(j) / Float(n) - 0.5) * size
                points.append(SCNVector3(x, ground(x, z), z))
                let v = simd_normalize(V3(ground(x - 0.1, z) - ground(x + 0.1, z), 0.2, ground(x, z - 0.1) - ground(x, z + 0.1)))
                normals.append(SCNVector3(v))
                uv.append(CGPoint(x: Double(x), y: Double(z)))
            }
        }
        for j in 0..<n { for i in 0..<n {
            let a = Int32(j * (n + 1) + i), b = a + Int32(n + 1)
            faces += [a, b, a + 1, a + 1, b, b + 1]
        } }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals), SCNGeometrySource(textureCoordinates: uv)], elements: [SCNGeometryElement(indices: faces, primitiveType: .triangles)])
        let m = SCNMaterial()
        Scans.shared.dress(m, hill ? .scree : .mud)
        g.materials = [m]
        scene.rootNode.addChildNode(SCNNode(geometry: g))
    }

    private func lights() {
        for (offset, share, size) in [(Float(-1), 0.6, 2048.0), (Float(1), 0.4, 1024.0)] {
            let l = SCNLight()
            l.type = .directional
            l.color = paint(warmth(4150))
            l.intensity = CGFloat(1350 * share)
            l.castsShadow = true
            l.shadowMode = .forward
            l.shadowMapSize = CGSize(width: size, height: size)
            l.shadowCascadeCount = 3
            l.shadowCascadeSplittingFactor = 0.55
            l.automaticallyAdjustsShadowProjection = true
            l.maximumShadowDistance = 240
            l.shadowSampleCount = 16
            l.shadowRadius = 3
            l.shadowBias = 1
            l.shadowColor = NSColor(white: 0, alpha: 0.82)
            let node = SCNNode()
            node.light = l
            node.simdPosition = simd_normalize(hill ? V3(-0.80 + 0.014 * offset, 0.50, 0.33) : V3(-0.56 + 0.014 * offset, 0.71, 0.43)) * 200
            node.simdLook(at: .zero)
            scene.rootNode.addChildNode(node)
            moons.append(node)
        }
        let b = SCNLight()
        b.type = .directional
        b.color = paint(warmth(4600))
        b.intensity = 0
        b.castsShadow = true
        b.shadowMode = .forward
        b.shadowMapSize = CGSize(width: 2048, height: 2048)
        b.automaticallyAdjustsShadowProjection = true
        b.maximumShadowDistance = 120
        b.shadowSampleCount = 8
        b.shadowRadius = 2
        b.shadowColor = NSColor(white: 0, alpha: 0.9)
        bolt.light = b
        bolt.simdPosition = simd_normalize(V3(0.75, 0.62, 0.25)) * 200
        bolt.simdLook(at: .zero)
        scene.rootNode.addChildNode(bolt)
        for p in [V3(5.2, 2.7, 5.6), V3(-7.0, 2.4, 3.0)] {
            let l = SCNLight()
            l.type = .omni
            l.color = paint(warmth(1900))
            l.intensity = 0
            l.attenuationStartDistance = 0
            l.attenuationEndDistance = 50
            l.attenuationFalloffExponent = 2
            let node = SCNNode()
            node.light = l
            node.simdPosition = p + V3(0, ground(p.x, p.z), 0)
            let flame = SCNNode(geometry: SCNSphere(radius: 0.09))
            flame.scale = SCNVector3(1, 2.2, 1)
            flame.geometry!.firstMaterial!.lightingModel = .constant
            flame.geometry!.firstMaterial!.diffuse.contents = paint(SIMD3(9, 3.4, 0.8))
            flame.castsShadow = false
            node.addChildNode(flame)
            let pole = SCNNode(geometry: SCNCylinder(radius: 0.03, height: 2.4))
            pole.simdPosition = V3(0, -1.35, 0)
            pole.geometry!.firstMaterial!.diffuse.contents = paint(SIMD3(0.05, 0.035, 0.025))
            node.addChildNode(pole)
            scene.rootNode.addChildNode(node)
            torches.append(node)
        }
        scene.fogStartDistance = 60
        scene.fogEndDistance = 300
        scene.fogDensityExponent = 1.1
    }

    private func sky(_ gain: Double) {
        let w = 64, h = 32
        var data = [Float](repeating: 1, count: w * h * 4)
        let horizon = SIMD3(0.098, 0.124, 0.168) * gain, zenith = SIMD3(0.03, 0.04, 0.06) * gain, floor = SIMD3(0.016, 0.017, 0.018) * gain
        for y in 0..<h {
            let up = 1 - 2 * (Double(y) + 0.5) / Double(h)
            let c = up > 0 ? horizon + (zenith - horizon) * pow(up, 0.6) : floor
            for x in 0..<w { let i = (y * w + x) * 4; data[i] = Float(c.x); data[i + 1] = Float(c.y); data[i + 2] = Float(c.z) }
        }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let bytes = data.withUnsafeBufferPointer { Data(buffer: $0) }
        let image = CGImage(width: w, height: h, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: w * 16, space: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, bitmapInfo: info, provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        scene.lightingEnvironment.contents = image
        scene.lightingEnvironment.intensity = 1
        scene.background.contents = image
        scene.fogColor = paint(horizon * 0.8)
    }

    func light(_ l: Light) {
        for m in moons.indices { moons[m].light!.intensity = l == .day ? 5200 * (m == 0 ? 0.6 : 0.4) : 1350 * (m == 0 ? 0.6 : 0.4) * (l == .torch ? 0.35 : 1) }
        bolt.light!.intensity = l == .lightning ? 8000 : 0
        bolt.isHidden = l != .lightning
        for t in torches { t.light!.intensity = l == .torch ? 80 * 2.0 * 0.25 * .pi : 0; t.isHidden = l != .torch }
        sky(l == .lightning ? 2.2 : l == .day ? 5 : l == .torch ? 0.6 : 1)
    }

    private func person() {
        let cloth = SCNMaterial(), skin = SCNMaterial(), steel = SCNMaterial()
        for (m, c, r) in [(cloth, SIMD3(0.055, 0.045, 0.040), 0.9), (skin, SIMD3(0.36, 0.22, 0.15), 0.5), (steel, SIMD3(0.30, 0.29, 0.28), 0.45)] {
            m.lightingModel = .physicallyBased
            m.diffuse.contents = paint(c)
            m.roughness.contents = r
            m.metalness.contents = m === steel ? 0.9 : 0.0
        }
        func part(_ g: SCNGeometry, _ p: V3, _ m: SCNMaterial, _ e: V3 = .zero, _ s: V3 = V3(1, 1, 1)) {
            g.materials = [m]
            let n = SCNNode(geometry: g)
            n.simdPosition = p
            n.simdEulerAngles = e
            n.simdScale = s
            man.addChildNode(n)
        }
        part(SCNSphere(radius: 0.105), V3(0, 1.66, 0), skin, .zero, V3(0.85, 1.15, 1))
        part(SCNSphere(radius: 0.12), V3(0, 1.71, 0.01), steel, .zero, V3(0.95, 0.95, 1.05))
        part(SCNCapsule(capRadius: 0.17, height: 0.62), V3(0, 1.21, 0), steel, .zero, V3(1.12, 1, 0.72))
        part(SCNCone(topRadius: 0.17, bottomRadius: 0.25, height: 0.42), V3(0, 0.78, 0), cloth, .zero, V3(1, 1, 0.8))
        for x in [Float(-1), 1] {
            part(SCNCapsule(capRadius: 0.075, height: 0.88), V3(0.10 * x, 0.44, 0), cloth)
            part(SCNCapsule(capRadius: 0.055, height: 0.62), V3(0.26 * x, 1.18, 0.02), cloth, V3(0, 0, 0.12 * x))
            part(SCNBox(width: 0.1, height: 0.08, length: 0.27, chamferRadius: 0.03), V3(0.10 * x, 0.04, -0.05), cloth)
        }
        part(SCNCylinder(radius: 0.015, height: 2.3), V3(0.36, 1.15, -0.05), cloth)
        scene.rootNode.addChildNode(man)
    }

    func stand(_ x: Float, _ z: Float) { man.simdPosition = V3(x, ground(x, z), z) }

    func look(_ from: V3, _ to: V3, _ fov: Double = 48) {
        var p = from
        p.y = max(p.y, ground(p.x, p.z) + 0.6)
        eye.camera!.fieldOfView = fov
        eye.simdPosition = p
        eye.simdLook(at: to, up: V3(0, 1, 0), localFront: V3(0, 0, -1))
    }

    var size: CGSize { CGSize(width: wide, height: high) }

    @discardableResult func frame(_ poses: [GiantPose], _ dt: Float, draw: Bool = true) -> Double {
        time += Double(dt)
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        giants.update(poses, dt: dt, camera: eye, size: size)
        SCNTransaction.commit()
        guard draw else { return 0 }
        SCNTransaction.flush()
        let c = queue.makeCommandBuffer()!
        let p = MTLRenderPassDescriptor()
        let many = smooth.sampleCount > 1
        p.colorAttachments[0].texture = many ? smooth : color
        if many { p.colorAttachments[0].resolveTexture = color }
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = many ? .multisampleResolve : .store
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
        c.commit()
        c.waitUntilCompleted()
        return (c.gpuEndTime - c.gpuStartTime) * 1000
    }

    func picture(_ gain: Float = 1.3) -> CGImage {
        var raw = [Float16](repeating: 0, count: wide * high * 4)
        color.getBytes(&raw, bytesPerRow: wide * 8, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0)
        var out = [UInt8](repeating: 255, count: wide * high * 4)
        var table = [UInt8](repeating: 0, count: 4097)
        for i in 0...4096 {
            let v = Float(i) / 4096
            table[i] = UInt8(max(0, min(255, (v < 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055) * 255 + 0.5)))
        }
        for i in 0..<(wide * high) {
            for k in 0..<3 {
                let x = max(0, Float(raw[i * 4 + k])) * gain
                let y = x * (1 + x / 16) / (1 + x * 0.75)
                out[i * 4 + k] = table[Int(min(1, y) * 4096)]
            }
        }
        let provider = CGDataProvider(data: Data(out) as CFData)!
        return CGImage(width: wide, height: high, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

private func write(_ image: CGImage, _ path: String) {
    try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print(path)
}

private func sheet(_ images: [CGImage], _ columns: Int, _ width: Int, _ path: String) {
    guard let first = images.first else { return }
    let high = width * first.height / first.width, rows = (images.count + columns - 1) / columns
    let g = CGContext(data: nil, width: width * columns, height: high * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
    g.interpolationQuality = .high
    for (i, m) in images.enumerated() { g.draw(m, in: CGRect(x: i % columns * width, y: g.height - high * (i / columns + 1), width: width, height: high)) }
    write(g.makeImage()!, path)
}

private func view(_ s: Studio, _ kind: GiantKind, _ zoom: String) {
    let h = kind.height
    let spot: (V3, V3, Double)
    switch zoom {
    case "face": spot = kind.warden ? (V3(1.0, h * 0.40, 4.6), V3(0, h * 0.40, 0), 40) : (V3(1.15, h * 0.80, 3.6), V3(0, h * 0.80, 0.7), 36)
    case "hand": spot = (V3(1.9, h * 0.62, 3.6), V3(0, h * 0.52, 0.9), 30)
    case "skirt": spot = (V3(1.6, h * 0.36, 4.4), V3(0, h * 0.30, 0), 34)
    case "tall": spot = (V3(h * 0.75, h * 0.42, h * 1.65), V3(0, h * 0.52, 0), 48)
    case "back": spot = (V3(-h * 0.65, h * 0.75, -h * 1.1), V3(0, h * 0.52, 0), 48)
    case "side": spot = (V3(h * 1.45, h * 0.42, h * 0.10), V3(0, h * 0.46, 0), 48)
    case "middle": spot = (V3(9, 12, 32), V3(0, h * 0.4, 0), 48)
    case "far": spot = (V3(18, 40, 92), V3(0, 2, 0), 48)
    default: spot = (V3(h * 0.42, h * 0.40, h * 1.15), V3(0, h * 0.47, 0), 48)
    }
    s.look(spot.0, spot.1, spot.2)
    s.stand(kind.warden ? 3.3 : 2.2, kind.warden ? 2.8 : 1.2)
}

private func idle(_ s: Studio, _ kind: GiantKind, _ id: Int) -> GiantPose {
    let p = GiantPose(id: id, kind: kind, place: V3(0, ground(0, 0), 0), heading: .pi)
    s.giants.reset()
    for _ in 0..<240 { s.frame([p], 1.0 / 30, draw: false) }
    return p
}

private func pose(_ s: Studio, _ kind: GiantKind, _ act: GiantAct, _ progress: Float) -> GiantPose {
    var p = GiantPose(id: 1, kind: kind, place: V3(0, ground(0, 0), 0), heading: .pi)
    let span: Float = act == .fall ? 4.5 : act == .harden ? 9 : 5
    let steps = Int(span * 30)
    s.giants.reset()
    p.act = act
    for i in 0...steps {
        let t = Float(i) / Float(steps)
        if act == .walk || act == .haul {
            let back = (t - 1) * span + progress
            let pace = kind.pace * (act == .haul ? 0.5 : 1)
            p.place = V3(0, 0, back * pace)
            p.place.y = ground(0, p.place.z)
            p.phase = 10 + back * pace / kind.stride
        } else {
            p.progress = t * progress
            if act == .harden { p.stone = max(0, (p.progress - 0.25) / 0.75) }
            if act == .burn { p.char = p.progress }
            if act == .wounded { p.wounds = p.progress }
            if act == .fall { p.wounds = 0.8 }
        }
        if act == .tear { p.target = V3(0, kind.height * 0.62, kind.warden ? 3.3 : 2.4) }
        s.frame([p], 1.0 / 30, draw: false)
    }
    return p
}

@main struct Main {
    static func main() {
        setvbuf(stdout, nil, _IONBF, 0)
        let args = Array(CommandLine.arguments.dropFirst())
        if let t = ProcessInfo.processInfo.environment["TUNE"] { Giants.tune = t.split(separator: ",").map { Float($0)! } }
        let out = ProcessInfo.processInfo.environment["OUT"] ?? "/tmp/giants"
        let full = ProcessInfo.processInfo.environment["FULL"] != nil
        if let path = ProcessInfo.processInfo.environment["TILE"] { _ = path }
        if args.first == "time" { time(); return }
        if args.first == "ten" { for k in args.count > 1 ? Array(args.dropFirst()) : ["mix"] { ten(k) }; return }
        if args.first == "cost" { cost(); return }
        if args.first == "size" { size(); return }
        if args.first == "frozen" { frozen(); return }
        if args.first == "first" { first(out, args.count > 1 ? args[1] : "first"); return }
        if args.first == "bake" { bake(); return }
        if args.first == "trio" { trio(out, args.count > 1 ? args[1] : "trio", args.count > 2); return }
        if args.first == "sit" { sit(out); return }
        if args.first == "reach" { reach(); return }
        if args.first == "motion" { motion(args.count > 1 ? args[1] : ""); return }
        let kinds = Set(args.map { $0.split(separator: ":")[0] }).compactMap { name in GiantKind.allCases.first { "\($0)" == name } }
        let begun = Date()
        Giants.wait(kinds)
        print("built", kinds.map { "\($0) \(Giants.triangles($0))" }, String(format: "%.1f s", Date().timeIntervalSince(begun)))
        let s = Studio(full ? 2842 : 1421, full ? 1727 : 864, samples: 4)
        var images: [CGImage] = []
        for a in args {
            let w = a.split(separator: ":").map(String.init)
            let kind = GiantKind.allCases.first { "\($0)" == w[0] }!
            s.light(Light(rawValue: w[1])!)
            view(s, kind, w[2])
            let stands = w.count > 3 && w[3] == "idle"
            let act = w.count > 3 && !stands ? GiantAct.allCases.first { "\($0)" == w[3] }! : .walk
            let p = stands ? idle(s, kind, w.count > 4 ? Int(w[4])! : 1) : pose(s, kind, act, w.count > 4 ? Float(w[4])! : 0)
            s.frame([p], 0.0001)
            s.frame([p], 0.0001)
            let image = s.picture()
            images.append(image)
            if ProcessInfo.processInfo.environment["SHEET"] == nil { write(image, "\(out)/\(w.joined(separator: "-")).png") }
        }
        if let name = ProcessInfo.processInfo.environment["SHEET"] { sheet(images, 3, 710, "\(out)/\(name).png") }
    }

    static func trio(_ out: String, _ name: String, _ walk: Bool) {
        hill = true
        let kinds: [GiantKind] = [.oak, .yew, .pine]
        Giants.wait(kinds)
        let s = Studio(1500, 912, samples: 4)
        s.light(.moon)
        s.man.isHidden = true
        s.giants.wind = { _ in V3(2.5, 0, 1) }
        let spots = [V3(-9, 0, -7), V3(0.5, 0, 0), V3(8, 0, -1.5)], turns: [Float] = [-1.9, -1.2, -2.5]
        var poses: [GiantPose] = []
        for step in 0...150 {
            poses = kinds.indices.map { i in
                var at = spots[i]
                let way = V3(-sin(turns[i]), 0, -cos(turns[i])), back = Float(step - 150) / 30
                if walk { at += way * back * kinds[i].pace }
                at.y = ground(at.x, at.z)
                return GiantPose(id: i, kind: kinds[i], place: at, heading: turns[i])
            }
            s.look(V3(1, ground(1, 0) + 9.5, 24), V3(1, ground(1, 0) + 4.6, 0))
            s.frame(poses, 1.0 / 30, draw: false)
        }
        s.frame(poses, 0.0001)
        s.frame(poses, 0.0001)
        write(s.picture(1.0), "\(out)/\(name).png")
        s.look(V3(5.5, ground(5.5, 11) + 4.0, 13), V3(0.5, ground(0.5, 0) + 3.2, 0))
        for _ in 0..<30 { s.frame(poses, 1.0 / 30, draw: false) }
        s.frame(poses, 0.0001)
        write(s.picture(1.0), "\(out)/\(name)-near.png")
        if walk {
            for step in 1...60 {
                for i in kinds.indices {
                    poses[i].place += V3(-sin(turns[i]), 0, -cos(turns[i])) * (kinds[i].pace / 30)
                    poses[i].place.y = ground(poses[i].place.x, poses[i].place.z)
                }
                let c = poses[1].place
                s.look(c + V3(4.5, 1.2, 8), c + V3(1.4, -0.6, 0), 40)
                s.frame(poses, 1.0 / 30, draw: step % 20 > 17)
                if step % 20 == 0 { write(s.picture(1.6), "\(out)/\(name)-foot\(step / 20).png") }
            }
        }
        print("triangles", s.giants.triangles)
    }

    static func first(_ out: String, _ name: String) {
        Giants.prepare()
        let s = Studio(1421, 864, samples: 4)
        s.light(.torch)
        var images: [CGImage] = []
        for kind in GiantKind.allCases where !kind.warden {
            view(s, kind, "face")
            s.giants.reset()
            let p = GiantPose(id: 1, kind: kind, place: V3(0, ground(0, 0), 0), heading: .pi)
            s.frame([p], 0)
            s.frame([p], 0.0001)
            print(kind, s.giants.visible(1))
            images.append(s.picture())
        }
        sheet(images, 2, 710, "\(out)/\(name).png")
    }

    static func bake() {
        func used() -> (Double, Double, Double) {
            var r = rusage(); getrusage(RUSAGE_SELF, &r)
            var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
            return (CACurrentMediaTime(), Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6, Double(info.phys_footprint) / 1e6)
        }
        var last = used()
        func say(_ name: String) {
            let now = used()
            print(String(format: "%@: wall %.2f s, cpu %.2f s, memory %+.0f MB", name, now.0 - last.0, now.1 - last.1, now.2 - last.2))
            last = now
        }
        Giants.prepare(); say("coarse, all kinds")
        Giants.wait(GiantKind.allCases, fine: false); say("level 2, all kinds")
        for k in GiantKind.allCases { Giants.wait([k]); say("levels 1 and 0, \(k) \(Giants.triangles(k))") }
    }

    static func frozen() {
        Giants.wait(GiantKind.allCases, fine: false)
        var bad = 0
        for (name, at) in [("flat", V3(4, 0, 82)), ("slope", V3(-104, 0, 44))] {
            let hill: (Float, Float) -> Float = name == "flat" ? { _, _ in 0 } : { x, z in 16.7 + (x + 104) * -0.65 + (z - 44) * 0.2 }
            let eye = SCNNode()
            eye.camera = SCNCamera()
            eye.simdPosition = at + V3(0, hill(at.x, at.z) + 6, 22)
            for kind in GiantKind.allCases {
                let giants = Giants(root: SCNNode(), ground: hill)
                var p = GiantPose(id: 1, kind: kind, place: V3(at.x, hill(at.x, at.z), at.z), heading: 1)
                p.shown = 1
                for _ in 0..<12 { giants.update([p], dt: 0, camera: eye, size: CGSize(width: 1421, height: 864), wall: 1.0 / 60) }
                let e = giants.extent(1, gear: true), f = giants.frame(1)
                let fine = giants.drawn == 1 && giants.triangles > 0 && e.map { $0.low.x.isFinite && $0.high.y.isFinite && $0.high.y - $0.low.y > 3 && $0.high.y < 20 } == true && f.map { simd_distance($0.place, p.place) < 0.1 && $0.shown == 1 } == true
                bad += fine ? 0 : 1
                print(fine ? "ok  " : "FAIL", name, kind, "drawn", giants.drawn, giants.triangles, "place", f?.place ?? .zero, "extent", e?.low ?? .zero, e?.high ?? .zero, giants.visible(1))
            }
        }
        exit(bad == 0 ? 0 : 1)
    }

    static func size() {
        Giants.wait(GiantKind.allCases, fine: false)
        let eye = SCNNode()
        eye.camera = SCNCamera()
        eye.simdPosition = V3(0, 20, 60)
        var bad = 0
        for kind in GiantKind.allCases where ProcessInfo.processInfo.environment["TUNE"] == nil || !kind.warden {
            for (label, stoop, act) in [("tuck", Float(0), GiantAct.walk), ("stand", Float(0), GiantAct.walk), ("walk", 0, .walk), ("stoop", 1, .walk), ("haul", 1, .haul)] where !(kind.warden && stoop > 0) {
                let giants = Giants(root: SCNNode(), ground: { _, _ in 0 })
                var p = GiantPose(id: 1, kind: kind, place: .zero, heading: 0)
                p.act = act
                p.stoop = stoop
                p.tuck = label == "tuck" ? 1 : 0
                var high: Float = 0, wide: Float = 0, all = V3.zero
                for i in 0..<240 {
                    if label != "stand" { p.place.z -= kind.pace * (act == .haul ? 0.5 : 1) / 30 }
                    giants.update([p], dt: 1.0 / 30, camera: eye, size: CGSize(width: 1421, height: 864))
                    guard i > 150, i % 6 == 0, let e = giants.extent(1), let g = giants.extent(1, gear: true) else { continue }
                    high = max(high, e.high.y)
                    wide = max(wide, 2 * max(e.high.x, -e.low.x))
                    all = simd_max(all, V3(g.high.x - g.low.x, g.high.y, g.high.z - g.low.z))
                }
                let most = Float(stoop > 0 ? kind.size.stoop : kind.size.height), broad = Float(kind.size.width)
                let fine = high <= most + 0.05 && high >= most * (stoop > 0 ? 0.6 : 0.9) && wide <= broad + 0.05
                bad += fine ? 0 : 1
                print(fine ? "ok  " : "FAIL", kind, label, String(format: "high %.2f of %.2f, wide %.2f of %.2f, with gear %.2f wide %.2f high %.2f long", high, most, wide, broad, all.x, all.y, all.z))
            }
        }
        exit(bad == 0 ? 0 : 1)
    }

    static func motion(_ only: String) {
        let kinds = GiantKind.allCases.filter { only.isEmpty || only == "\($0)" }
        Giants.wait(kinds, fine: false)
        var broken = 0
        let eye = SCNNode()
        eye.camera = SCNCamera()
        eye.simdPosition = V3(0, 20, 60)
        for kind in kinds {
            let m = kind.limits
            var worst: [(String, Float, Float, String)] = [("speed", 0, m.top * 1.02, ""), ("start", 0, m.gain * 1.03, ""), ("stop", 0, m.brake * 1.03, ""), ("jerk", 0, m.jerk * 1.1, ""), ("turn", 0, m.turn * 1.02, ""), ("twist", 0, m.twist * 1.03, ""), ("slip", 0, m.slip, ""), ("joint", 0, m.joint, ""), ("sink", 0, 0.05, "")]
            var peak: Float = 0, culprits: [String: (Int, Float, Float)] = [:], count = 0, bad = 0, steps = 0
            for script in ["walk", "about", "step", "acts", "chaos", "fast", "slow", "fall", "far"] {
                let giants = Giants(root: SCNNode(), ground: ground)
                var seed: UInt64 = 77 &+ UInt64(kind.rawValue)
                func roll() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float(seed >> 40 & 0xFFFF) / 65535 }
                var p = GiantPose(id: 1, kind: kind, place: V3(0, ground(0, 0), 0), heading: 0)
                var old: GiantFrame?, speed = V3.zero, push = V3.zero, spin: Float = 0, late: [V3] = [], since = 0
                var trail: [V3] = [], easing: Float = 0.25
                var t: Float = 0, next: Float = 0, long: Float = 4, goal: Float = 0
                let whole: Float = script == "acts" ? 50 : script == "chaos" ? 40 : 22
                let beat: Float = script == "fast" ? 4.0 / 60 : script == "slow" ? 1.0 / 9 : 1.0 / 60
                while t < whole {
                    t += beat
                    switch script {
                    case "walk", "fast", "slow":
                        let on = t > 1 && t < 9 || t > 13 && t < 19
                        if on { p.place.z -= kind.pace * beat }
                        if t > 5 && t < 6 { p.heading = 0.7 }
                    case "about":
                        p.heading = t < 2 ? 0 : t < 12 ? .pi * 0.95 : -.pi / 2
                    case "step":
                        p.place = t < 2 ? p.place : V3(t < 10 ? 5 : -3, 0, t < 10 ? -4 : 2)
                    case "acts", "chaos":
                        if t > next {
                            p.act = GiantAct(rawValue: min(7, Int(roll() * 8)))!
                            if p.act == .harden || (p.act == .burn && !kind.warden) { p.act = .batter }
                            long = script == "acts" ? 5 : 2 + roll() * 3
                            next = t + (script == "acts" ? 5.3 : 0.3 + roll() * 2.4)
                            goal = script == "acts" ? 0 : roll() * 0.7
                            p.progress = goal
                            p.target = roll() > 0.5 ? p.place + V3(roll() * 4 - 2, kind.height * 0.6, -3) : nil
                            p.gaze = roll() > 0.5 ? p.place + V3(roll() * 30 - 15, 2, roll() * 30 - 15) : nil
                            if script == "chaos" { p.heading += roll() * 4 - 2; p.wounds = roll() }
                        }
                        p.progress = min(1, p.progress + beat / long)
                        if p.act == .walk || p.act == .haul { p.place += V3(-sin(p.heading), 0, -cos(p.heading)) * kind.pace * (p.act == .haul ? 0.5 : 1) * beat }
                    case "fall":
                        p.act = t < 3 ? .walk : t < 14 ? .fall : .walk
                        p.progress = t < 3 ? 0 : min(1, (t - 3) / 5)
                        if t < 3 { p.place.z -= kind.pace * beat }
                    default:
                        if t > 3 { p.place = V3(40, 0, -30) }
                    }
                    p.place.y = ground(p.place.x, p.place.z)
                    eye.simdPosition = (giants.frame(1)?.place ?? p.place) + V3(0, 6, 24)
                    giants.update([p], dt: beat, camera: eye, size: CGSize(width: 1421, height: 864))
                    steps += giants.take().filter { $0.kind == .footfall }.count
                    guard let now = giants.frame(1) else { continue }
                    defer { old = now }
                    guard let was = old else { continue }
                    if simd_distance(was.place, now.place) > 10 && was.shown < 0.12 { since = 0; trail = []; speed = .zero; push = .zero; spin = 0; late = []; continue }
                    since += 1
                    count += 1
                    var v = (now.place - was.place) / beat
                    v.y = 0
                    let a = (v - speed) / beat
                    trail.append(a)
                    let span = max(1, Int((0.1 / beat).rounded()))
                    let j = trail.count > span + 2 ? (a - trail[trail.count - 1 - span]) / (beat * Float(span)) : .zero
                    let d = now.heading - was.heading, w = atan2(sin(d), cos(d)) / beat, q = (w - spin) / beat
                    easing = simd_dot(a, speed) < 0 || simd_length(speed) < 0.2 ? 0.25 : easing - beat
                    let braking = easing > 0
                    func note(_ k: Int, _ x: Float) {
                        if x > worst[k].1 { worst[k].1 = x; worst[k].3 = String(format: "%@ %.2fs %@", script, t, "\(p.act)") }
                        if x > worst[k].2 { bad += 1 }
                    }
                    note(0, simd_length(v))
                    if since > 1 { note(braking ? 2 : 1, simd_length(a)); note(5, abs(q)) }
                    if since > 2 { note(3, simd_length(j)) }
                    note(4, abs(w))
                    for (f, g) in zip(now.feet, was.feet) where f.planted && g.planted { note(6, simd_distance(f.place, g.place)) }
                    for f in now.feet { note(8, ground(f.place.x, f.place.z) - f.place.y) }
                    var moves: [V3] = []
                    for (i, (f, g)) in zip(now.joints, was.joints).enumerated() {
                        let u = (f - g) / beat
                        moves.append(u)
                        let size = simd_length(u)
                        if size > worst[7].1 { worst[7].3 = "bone \(i)" }
                        if size > worst[7].1 { worst[7].1 = size; worst[7].3 = String(format: "%@ %.2fs %@ bone %d", script, t, "\(p.act)", i) }
                        if size > worst[7].2 {
                            bad += 1
                            let key = "\(script) \(p.act) bone \(i)"
                            let had = culprits[key] ?? (0, 0, t)
                            culprits[key] = (had.0 + 1, max(had.1, size), had.2)
                        }
                        if late.count > i { peak = max(peak, simd_length(u - late[i]) / beat) }
                    }
                    late = moves
                    speed = v
                    push = a
                    spin = w
                }
            }
            broken += bad
            print("\(kind) \(bad == 0 ? "pass" : "FAIL \(bad)") \(count) frames \(steps) footfalls, joint push \(Int(peak)) m/s2")
            for c in culprits.sorted(by: { $0.value.1 > $1.value.1 }).prefix(9) { print("    ", c.key, c.value) }
            for w in worst { print(String(format: "  %@ %.4f of %.4f %@", w.1 > w.2 ? "X" : " ", w.1, w.2, "\(w.0): \(w.3)")) }
        }
        exit(broken == 0 ? 0 : 1)
    }

    static func sit(_ out: String) {
        let kinds = GiantKind.allCases.filter { !$0.warden }
        Giants.wait(kinds)
        var bad = 0
        let eye = SCNNode()
        eye.camera = SCNCamera()
        for (name, land) in [("flat", { (_: Float, _: Float) -> Float in 0 }), ("rough", ground), ("up", { (_: Float, z: Float) -> Float in z * -0.2 }), ("down", { (_: Float, z: Float) -> Float in z * 0.2 }), ("side", { (x: Float, _: Float) -> Float in x * 0.2 })] {
            for kind in kinds {
                let giants = Giants(root: SCNNode(), ground: land)
                var p = GiantPose(id: 1, kind: kind, place: V3(0, land(0, 0), 0), heading: 0)
                eye.simdPosition = p.place + V3(4, 4, 16)
                var old: GiantFrame?, slip: Float = 0, slide: Float = 0, fast: Float = 0, low: Float = 9, seat: (Float, Float) = (9, -9), palm: (Float, Float) = (9, -9), swell: (Float, Float) = (9, -9), club: (Float, Float) = (9, -9), low1 = Float(9), dip: Float = 0, when: Float = 0
                let beat: Float = 1.0 / 60
                for i in 0..<Int(18 * 60) {
                    let t = Float(i) * beat
                    if t > 5 { p.sit = t < 14 ? min(1, p.sit + beat / 3) : max(0, p.sit - beat / 1.8) }
                    if t > 16.2 { p.place.z -= kind.pace * beat; p.place.y = land(0, p.place.z) }
                    giants.update([p], dt: beat, camera: eye, size: CGSize(width: 1421, height: 864))
                    guard let now = giants.frame(1) else { continue }
                    if let was = old, t > 5, t < 16 {
                        for (f, g) in zip(now.feet, was.feet) { slip = max(slip, simd_distance(f.place, g.place)) }
                        for (k, (f, g)) in zip(now.joints, was.joints).enumerated() { let v = simd_distance(f, g) / beat; if v > fast { fast = v; when = t + Float(k) * 1000 } }
                        if t > 7.4, t < 14.2 { slide = max(slide, simd_distance(now.joints[10], was.joints[10]) / beat) }
                    }
                    old = now
                    if t > 5, t < 17, i % 5 == 0 {
                        let body = giants.clearance(1, Set(0..<19).union(27..<33)), rump = giants.clearance(1, [0, 31, 32])
                        if rump < low { low = rump; dip = t }
                        low1 = min(low1, body)
                        if t > 9, t < 14 {
                            seat = (min(seat.0, rump), max(seat.1, rump))
                            let h = giants.clearance(1, [10, 11, 12]), c = giants.clearance(1, [39]), chest = now.joints[3].y
                            palm = (min(palm.0, h), max(palm.1, h))
                            club = (min(club.0, c), max(club.1, c))
                            swell = (min(swell.0, chest), max(swell.1, chest))
                        }
                    }
                }
                let fine = slip < 0.001 && seat.1 < 0.03 && low > -0.10 && palm.1 < 0.04 && palm.0 > -0.10 && fast < kind.limits.joint
                bad += fine ? 0 : 1
                print(fine ? "ok  " : "FAIL", name, kind, String(format: "slip %.4f seat %.3f…%.3f lowest %.3f (%.1f s) any %.3f palm %.3f…%.3f slide %.3f club %.3f…%.3f chest moves %.3f joint %.1f of %.1f at %.2f", slip, seat.0, seat.1, low, dip, low1, palm.0, palm.1, slide, club.0, club.1, swell.1 - swell.0, fast, kind.limits.joint, when))
            }
        }
        let s = Studio(1421, 864, samples: 4)
        s.light(.day)
        for kind in kinds {
            var images: [CGImage] = []
            for side in [false, true] {
                let h = kind.height
                s.look(side ? V3(h * 1.45, h * 0.42, -1) : V3(h * 0.75, h * 0.42, h * 1.25), V3(0, h * 0.34, -0.8), 44)
                s.stand(-2.6, 1.8)
                var p = idle(s, kind, 1)
                for i in 0..<(30 * 6) {
                    p.sit = min(1, p.sit + 1.0 / 90)
                    s.frame([p], 1.0 / 30, draw: false)
                    if [36, 62, 179].contains(i) { s.frame([p], 0.0001); s.frame([p], 0.0001); images.append(s.picture()) }
                }
            }
            sheet(images, 3, 710, "\(out)/sit-\(kind).png")
        }
        exit(bad == 0 ? 0 : 1)
    }

    static func reach() {
        Giants.wait(GiantKind.allCases, fine: false)
        let s = Studio(320, 200, samples: 1)
        for kind in GiantKind.allCases {
            var low = V3(repeating: .infinity), high = V3(repeating: -.infinity)
            for act in 0...7 {
                guard let act = GiantAct(rawValue: act) else { continue }
                s.giants.reset()
                var p = GiantPose(id: 1, kind: kind, place: V3(0, ground(0, 0), 0), heading: .pi)
                p.act = act
                for i in 0...180 {
                    p.progress = min(1, Float(i) / 150)
                    if act == .walk || act == .haul { p.phase = 10 + Float(i) / 30 * kind.pace / kind.stride }
                    if act == .fall { p.wounds = 0.8 }
                    s.frame([p], 1.0 / 30, draw: false)
                    guard i % 3 == 0, let e = s.giants.extent(1, gear: true) else { continue }
                    low = simd_min(low, e.low)
                    high = simd_max(high, e.high)
                }
            }
            print("reach", kind, "height", kind.height, "low", low, "high", high, "share", max(-low.x, -low.z, high.x, high.z) / kind.height, high.y / kind.height)
        }
    }

    static func ten(_ only: String) {
        let kinds = only == "mix" ? GiantKind.allCases : GiantKind.allCases.filter { "\($0)" == only }
        Giants.wait(kinds, fine: false)
        let s = Studio(2842, 1727, samples: 1)
        s.light(.moon)
        s.stand(3, 8)
        s.look(V3(9, 14, 36), V3(0, 3, -2))
        let poses = (0..<10).map { i -> GiantPose in
            let x = Float(i % 5) * 7 - 14, z = Float(i / 5) * -11
            return GiantPose(id: i, kind: kinds[i % kinds.count], place: V3(x, ground(x, z), z), heading: .pi + Float(i) * 0.3)
        }
        for i in 0..<115 { s.frame(poses, 1.0 / 60, draw: i > 111) }
        var kept: [Double] = [], shade: [Double] = [], empty: [Double] = [], tries = 0
        let until = Date().addingTimeInterval(only == "mix" ? 25 : 10)
        while kept.count < 40, Date() < until {
            tries += 1
            s.giants.root.isHidden = true
            let before = s.frame(poses, 0)
            s.giants.root.isHidden = false
            let with = s.frame(poses, 0)
            s.giants.shades = false
            let plain = s.frame(poses, 0)
            s.giants.shades = true
            s.giants.root.isHidden = true
            let after = s.frame(poses, 0)
            s.giants.root.isHidden = false
            guard abs(before - after) < 0.12, max(before, after) < 4.3 else { continue }
            kept.append(with - (before + after) / 2)
            shade.append(with - plain)
            empty.append((before + after) / 2)
        }
        guard kept.count >= 8 else { print("\(only) too noisy: \(kept.count) quiet rounds of \(tries)"); return }
        func at(_ v: [Double], _ t: Double) -> Double { v.sorted()[Int(Double(v.count - 1) * t)] }
        print(String(format: "\(only) ten middle: %.2f ms (quarter to three quarters %.2f to %.2f), shadows %.2f, empty %.2f, %d quiet rounds of %d, %d triangles", at(kept, 0.5), at(kept, 0.25), at(kept, 0.75), at(shade, 0.5), at(empty, 0.5), kept.count, tries, s.giants.triangles))
    }

    static func cost() {
        let kinds = GiantKind.allCases
        Giants.wait(kinds, fine: false)
        let full = Studio(2842, 1727, samples: 1), small = Studio(711, 432, samples: 1)
        func mid(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        for s in [full, small] { s.light(.moon); s.stand(3, 8); s.look(V3(9, 14, 36), V3(0, 3, -2)) }
        for kind in kinds {
            var line = "\(kind) ten in the middle:"
            for (name, s) in [("full", full), ("quarter", small)] {
                s.giants.reset()
                if s === small { s.giants.forced = nil }
                var poses: [GiantPose] = []
                for i in 0..<10 {
                    let x = Float(i % 5) * 7 - 14, z = Float(i / 5) * -11
                    poses.append(GiantPose(id: i, kind: kind, place: V3(x, ground(x, z), z), heading: .pi + Float(i) * 0.3))
                }
                for level in s === full ? [-1] : [2] {
                    s.giants.forced = level < 0 ? nil : level
                    for i in 0..<60 { s.frame(poses, 1.0 / 60, draw: i > 57) }
                    Giants.wait([])
                    for i in 0..<40 { s.frame(poses, 1.0 / 60, draw: i > 37) }
                    func leafy(_ on: Bool) { s.giants.root.enumerateHierarchy { n, _ in if n.name == "leaf" { n.categoryBitMask = on ? 1 : 0 } } }
                    var all: [Double] = [], none: [Double] = [], bare: [Double] = [], plain: [Double] = []
                    for _ in 0..<9 {
                        all.append(s.frame(poses, 0))
                        s.giants.shades = false; plain.append(s.frame(poses, 0)); s.giants.shades = true
                        if kind.warden { leafy(false); bare.append(s.frame(poses, 0)); leafy(true) }
                        s.giants.root.isHidden = true; none.append(s.frame(poses, 0)); s.giants.root.isHidden = false
                    }
                    line += String(format: " %@ level %d %.2f (shadow %.2f, leaves %.2f, %d k tri)", name, level, mid(all) - mid(none), mid(all) - mid(plain), bare.isEmpty ? 0 : mid(all) - mid(bare), s.giants.triangles / 1000)
                }
            }
            print(line)
        }
    }

    static func time() {
        let kinds = GiantKind.allCases
        Giants.wait(kinds, fine: false)
        let s = Studio(2842, 1727, samples: 1)
        s.light(.moon)
        s.stand(3, 8)
        func mid(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        for (name, eye, aim) in [("near", V3(1, 4, 17), V3(0, 3, 0)), ("middle", V3(9, 14, 36), V3(0, 3, -2)), ("far", V3(18, 40, 92), V3(0, 2, 0))] {
            for many in [1, 4, 10] {
                s.giants.reset()
                var poses: [GiantPose] = []
                for i in 0..<many {
                    let x = many == 1 ? 0 : Float(i % 5) * 7 - (many == 4 ? 10.5 : 14), z = Float(i / 5) * -11
                    poses.append(GiantPose(id: i, kind: kinds[many == 4 ? i : i % 7], place: V3(x, ground(x, z), z), heading: .pi + Float(i) * 0.3))
                }
                s.look(eye, aim)
                for _ in 0..<70 { s.frame(poses, 1.0 / 60, draw: false) }
                Giants.wait([])
                for i in 0..<45 { s.frame(poses, 1.0 / 60, draw: i > 41) }
                var with: [Double] = [], without: [Double] = [], bare: [Double] = [], cpu: [Double] = []
                for _ in 0..<13 {
                    let t = CACurrentMediaTime()
                    s.frame(poses, 1.0 / 60, draw: false)
                    cpu.append((CACurrentMediaTime() - t) * 1000)
                    with.append(s.frame(poses, 0))
                    s.giants.shades = false
                    bare.append(s.frame(poses, 0))
                    s.giants.shades = true
                    s.giants.root.isHidden = true
                    without.append(s.frame(poses, 0))
                    s.giants.root.isHidden = false
                }
                print(String(format: "%@ %2d: %.2f ms, of it shadows %.2f; empty scene %.2f; cpu %.2f ms; %d triangles", name, many, mid(with) - mid(without), mid(with) - mid(bare), mid(without), mid(cpu), s.giants.triangles))
            }
        }
    }
}

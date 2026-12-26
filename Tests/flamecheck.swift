import AppKit
import Metal
import SceneKit
import simd

private final class Hook: NSObject, SCNSceneRendererDelegate {
    var on = true
    func renderer(_ renderer: any SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval) {
        guard on, let e = renderer.currentRenderCommandEncoder else { return }
        FlameField.shared.bind(e)
    }
}

private final class Bench {
    let scene = SCNScene(), eye = SCNNode(), renderer: SCNRenderer, hook = Hook()
    let device = FlameField.shared.device, queue: MTLCommandQueue
    let wide: Int, high: Int, color: MTLTexture, many: MTLTexture, depth: MTLTexture
    init(_ wide: Int, _ high: Int) {
        (self.wide, self.high) = (wide, high)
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
        renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = eye
        renderer.autoenablesDefaultLighting = false
        renderer.delegate = hook
        eye.camera = SCNCamera()
        eye.camera!.zNear = 0.1
        eye.camera!.zFar = 300
        eye.camera!.fieldOfView = 50
        scene.rootNode.addChildNode(eye)
        scene.background.contents = NSColor.black
    }
    func look(_ from: SIMD3<Float>, _ to: SIMD3<Float>) {
        eye.simdPosition = from
        eye.simdLook(at: to, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    }
    @discardableResult func frame(_ time: Double = 1) -> Double {
        SCNTransaction.flush()
        FlameField.shared.draw(queue, time: time, wait: true)
        let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = many
        p.colorAttachments[0].resolveTexture = color
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
        c.commit()
        c.waitUntilCompleted()
        if let e = c.error { print("render error", e) }
        return (c.gpuEndTime - c.gpuStartTime) * 1000
    }
    func pixels() -> [SIMD4<Float>] {
        var raw = [SIMD4<Float16>](repeating: .zero, count: wide * high)
        color.getBytes(&raw, bytesPerRow: wide * 8, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0)
        let out = raw.map { SIMD4<Float>($0) }
        pure(out)
        return out
    }
    func pure(_ all: [SIMD4<Float>]) {
        var bad = [Int]()
        for (i, p) in all.enumerated() where !(p.x.isFinite && p.y.isFinite && p.z.isFinite) || (min(p.x, p.z) > 0.004 && p.y < 0.4 * min(p.x, p.z)) { bad.append(i) }
        guard bad.count > 3 else { return }
        print("STAINED: \(bad.count) pixels without green or without a value, first at \(bad[0] % wide), \(bad[0] / wide)")
        exit(3)
    }
    func save(_ path: String, _ gain: Float = 2.5) {
        var out = [UInt8](repeating: 255, count: wide * high * 4)
        for (i, p) in pixels().enumerated() {
            for k in 0..<3 {
                let x = max(0, p[k]) * gain, y = min(1, x * (1 + x / 16) / (1 + x * 0.75))
                out[i * 4 + k] = UInt8((y < 0.0031308 ? y * 12.92 : 1.055 * pow(y, 1 / 2.4) - 0.055) * 255)
            }
        }
        let image = CGImage(width: wide, height: high, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(out) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        print(path)
    }
}

private func stone(_ rough: Double, _ metal: Double = 0) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = NSColor(colorSpace: .init(cgColorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!)!, components: [0.35, 0.33, 0.30, 1], count: 4)
    m.roughness.contents = rough
    m.metalness.contents = metal
    return m
}

private func lamp() {
    let bench = Bench(1024, 512)
    let full = FlameField.sceneLight + """
    float3 h = normalize(_light.direction + _surface.view);
    float NoL = saturate(dot(_surface.normal, _light.direction)), NoH = saturate(dot(_surface.normal, h)), LoH = saturate(dot(_light.direction, h));
    float alpha = _surface.roughness * _surface.roughness;
    _lightingContribution.diffuse += sceneLight * NoL;
    _lightingContribution.specular += sceneLight * M_PI_F * scn_brdf_F_opt(pbr.reflectance, LoH) * (NoL * scn_brdf_D(alpha, NoH) * scn_brdf_V(alpha, NoL, pbr.NoV));
    """
    let bare = full.replacingOccurrences(of: FlameField.sceneLight, with: "float3 sceneLight = _light.intensity.rgb;\n")
    let stones = [stone(0.8), stone(0.9), stone(0.35), stone(0.3, 1)]
    let floor = SCNNode(geometry: SCNBox(width: 60, height: 0.2, length: 60, chamferRadius: 0))
    floor.simdPosition.y = -0.1
    floor.geometry!.materials = [stones[0]]
    bench.scene.rootNode.addChildNode(floor)
    for k in 0..<3 {
        let ball = SCNNode(geometry: SCNSphere(radius: 0.8))
        (ball.geometry as! SCNSphere).segmentCount = 96
        ball.geometry!.materials = [stones[k + 1]]
        ball.simdPosition = SIMD3(Float(k - 1) * 2.2, 0.8, 0)
        bench.scene.rootNode.addChildNode(ball)
    }
    bench.look(SIMD3(0, 3.2, 7), SIMD3(0, 0.6, 0))
    bench.hook.on = false
    for (name, type, shadow) in [("plain lamp", SCNLight.LightType.omni, false), ("spot with shadow", .spot, true), ("moon with shadow", .directional, true)] {
        let node = SCNNode(), light = SCNLight()
        light.type = type
        light.color = NSColor.white
        light.intensity = type == .directional ? 1100 : 63
        light.castsShadow = shadow
        light.spotInnerAngle = 60
        light.spotOuterAngle = 110
        light.attenuationEndDistance = 22
        node.light = light
        node.simdPosition = SIMD3(2, 4, 3)
        node.simdLook(at: .zero, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        bench.scene.rootNode.addChildNode(node)
        func shot(_ code: String?) -> [SIMD4<Float>] {
            for m in stones { m.shaderModifiers = code.map { [.lightingModel: $0] } }
            bench.frame(); bench.frame()
            return bench.pixels()
        }
        let truth = shot(nil), good = shot(full), raw = shot(bare)
        func gap(_ x: [SIMD4<Float>]) -> (Double, Double, Double) {
            var sum = 0.0, worst = 0.0, share = 0.0, n = 0.0
            for (a, b) in zip(truth, x) where a.x > 0.001 {
                let d = Double(abs(b.x - a.x) / a.x)
                sum += d; worst = max(worst, d); share += Double(b.x / a.x); n += 1
            }
            return (sum / max(n, 1) * 100, worst * 100, share / max(n, 1))
        }
        let g = gap(good), r = gap(raw)
        print(String(format: "%@: with _att / pi mean gap %.3f %%, worst %.2f %%; intensity alone gives %.4f of the right light  %@", name, g.0, g.1, r.2, g.0 < 0.5 ? "PASS" : "FAIL"))
        bench.save("/tmp/flame/lamp-\(type.rawValue).png")
        node.removeFromParentNode()
    }
}

private func match() {
    let bench = Bench(1024, 512), candela = 20.0
    let floor = SCNNode(geometry: SCNBox(width: 60, height: 0.2, length: 60, chamferRadius: 0))
    floor.simdPosition.y = -0.1
    floor.geometry!.materials = [stone(0.8)]
    bench.scene.rootNode.addChildNode(floor)
    for (k, m) in [stone(0.9), stone(0.35), stone(0.3, 1)].enumerated() {
        let ball = SCNNode(geometry: SCNSphere(radius: 0.8))
        (ball.geometry as! SCNSphere).segmentCount = 96
        ball.geometry!.materials = [m]
        ball.simdPosition = SIMD3(Float(k - 1) * 2.2, 0.8, 0)
        bench.scene.rootNode.addChildNode(ball)
    }
    bench.look(SIMD3(0, 3.2, 7), SIMD3(0, 0.6, 0))
    let lamp = SCNNode(), at = SIMD3<Float>(0.4, 3, 2.2), reach: Float = 400
    let light = SCNLight()
    light.type = .omni
    light.color = NSColor.white
    light.intensity = CGFloat(candela * .pi)
    light.attenuationStartDistance = 0
    light.attenuationEndDistance = CGFloat(reach)
    light.attenuationFalloffExponent = 2
    lamp.light = light
    lamp.simdPosition = at
    bench.scene.rootNode.addChildNode(lamp)
    bench.hook.on = false
    bench.frame(); bench.frame()
    let old = bench.pixels()
    bench.save("/tmp/flame/match-scenekit.png")
    lamp.removeFromParentNode()
    bench.hook.on = true
    FlameField.shared.adopt(bench.scene.rootNode)
    FlameField.shared.light([Flame(key: 1, place: at, tone: SIMD3(repeating: Float(candela)), reach: reach, width: 0, core: 0, shaded: false)], eye: .zero)
    bench.frame(); bench.frame()
    let new = bench.pixels()
    bench.save("/tmp/flame/match-own.png")
    var worst: Float = 0, sum: Float = 0, count = 0, off = 0
    for i in old.indices where old[i].x > 0.01 || new[i].x > 0.01 {
        let gap = abs(new[i].x - old[i].x) / max(old[i].x, 0.01)
        sum += gap; count += 1
        worst = max(worst, gap)
        if gap > 0.02 { off += 1 }
    }
    print(String(format: "match: %d lit pixels, mean gap %.3f%%, worst %.1f%%, over 2%%: %.3f%%, brightest %.2f / %.2f", count, sum / Float(max(1, count)) * 100, worst * 100, Double(off) / Double(max(1, count)) * 100, old.map(\.x).max()!, new.map(\.x).max()!))
}

private func yard(_ bench: Bench) -> [(points: [SIMD3<Float>], order: [UInt32])] {
    var solids: [(points: [SIMD3<Float>], order: [UInt32])] = []
    func box(_ at: SIMD3<Float>, _ size: SIMD3<Float>, _ turn: Float = 0, casts: Bool = true) {
        let node = SCNNode(geometry: SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z), chamferRadius: 0))
        node.geometry!.materials = [stone(0.85)]
        node.simdPosition = at
        node.simdEulerAngles.y = turn
        bench.scene.rootNode.addChildNode(node)
        guard casts else { return }
        var p: [SIMD3<Float>] = []
        for k in 0..<8 {
            let q = SIMD3<Float>(k & 1 == 0 ? -0.5 : 0.5, k & 2 == 0 ? -0.5 : 0.5, k & 4 == 0 ? -0.5 : 0.5) * size
            let w = node.simdWorldTransform * SIMD4(q, 1)
            p.append(SIMD3(w.x, w.y, w.z))
        }
        solids.append((p, [0,1,2, 2,1,3, 4,6,5, 5,6,7, 0,4,1, 1,4,5, 2,3,6, 6,3,7, 0,2,4, 4,2,6, 1,5,3, 3,5,7]))
    }
    box(SIMD3(0, -0.5, 0), SIMD3(80, 1, 80), casts: false)
    box(SIMD3(-6, 3, -7), SIMD3(9, 6, 1.6))
    box(SIMD3(6, 3, -7), SIMD3(9, 6, 1.6))
    box(SIMD3(0, 5.2, -7), SIMD3(4, 1.6, 1.6))
    for k in 0..<7 { box(SIMD3(-9 + Float(k) * 3, 6.4, -7), SIMD3(1.4, 0.9, 1.6)) }
    for k in 0..<14 { box(SIMD3(-9 + Float(k) * 1.4, 0.5, 3 + Float(k % 3) * 0.7), SIMD3(0.18, 1.6, 0.18), Float(k)) }
    box(SIMD3(4.5, 0.5, -1), SIMD3(1.2, 1, 1), 0.5)
    box(SIMD3(5.4, 0.35, -0.2), SIMD3(0.7, 0.7, 0.7), 0.9)
    return solids
}

private func shade() {
    let bench = Bench(2842, 1727)
    let solids = yard(bench)
    let field = FlameField.shared
    field.adopt(bench.scene.rootNode)
    for (k, solid) in solids.enumerated() { field.place(k + 1, FlameShape(points: solid.points, order: solid.order)) }
    let bowls = [SIMD3<Float>(-3, 2.6, -5.4), SIMD3<Float>(3, 2.6, -5.4), SIMD3<Float>(-7, 2.2, 1), SIMD3<Float>(8, 2.0, 2)]
    let warm = SIMD3<Float>(1, 0.42, 0.10)
    func fires(_ count: Int, _ time: Double) -> [Flame] {
        (0..<count).map { k in
            let at = k < 4 ? bowls[k] : SIMD3(Float(k % 6) * 6 - 15, 2.4, Float(k / 6) * 7 - 12)
            return Flame(key: k, place: at, lean: SIMD3(0.03 * sin(Float(time) * 7 + Float(k)), 0, 0.03 * cos(Float(time) * 5)), tone: warm * (k < 2 ? 20 : 12), reach: 18)
        }
    }
    var men: [FlameMan] = []
    for k in 0..<16 {
        let x = Float(k % 8) * 1.1 - 4, z = Float(k / 8) * 1.3 - 2.6
        men.append(FlameMan(place: SIMD4(x, 0, z, 0.3 * Float(k)), gait: SIMD4(Float(k) * 0.13, 1, 1, Float(k % 3))))
    }
    field.people(men)
    bench.look(SIMD3(0, 7, 14), SIMD3(0, 0.8, -2))
    for count in [0, 2, 4, 8, 24] {
        var times: [Double] = []
        for k in 0..<14 {
            let time = Double(k) / 60 + 1
            field.light(fires(count, time), eye: bench.eye.simdPosition)
            let t = bench.frame(time)
            if k > 5 { times.append(t) }
        }
        times.sort()
        print(String(format: "%2d flames: scene %.2f ms, draw call %.3f ms cpu, redrawn %d, triangles %d, crowded cells %d", count, times[times.count / 2], field.tally.cost * 1000, field.tally.drawn, field.tally.triangles, field.tally.crowded))
        if count == 4 || count == 2 { bench.save("/tmp/flame/shade-\(count).png") }
    }
}

private func drift(_ name: String) {
    let bench = Bench(2842, 1727), field = FlameField.shared
    let solids = yard(bench)
    field.adopt(bench.scene.rootNode)
    for (k, solid) in solids.enumerated() { field.place(k + 1, FlameShape(points: solid.points, order: solid.order)) }
    let bowls = [SIMD3<Float>(-3, 2.6, -5.4), SIMD3<Float>(3, 2.6, -5.4), SIMD3<Float>(-7, 2.2, 1), SIMD3<Float>(8, 2.0, 2)]
    var men: [FlameMan] = []
    for k in 0..<16 {
        let x = Float(k % 8) * 1.1 - 4, z = Float(k / 8) * 1.3 - 2.6
        men.append(FlameMan(place: SIMD4(x, 0, z, 0.3 * Float(k)), gait: SIMD4(Float(k) * 0.13, 1, 1, Float(k % 3))))
    }
    field.people(men)
    let views: [(String, SIMD3<Float>, SIMD3<Float>)] = [("above", SIMD3(0, 7, 14), SIMD3(0, 0.8, -2)), ("walk", SIMD3(-1, 1.7, 7), SIMD3(0, 1.4, -6))]
    for (view, from, to) in views {
        for shaded in [true, false] {
            var fires: [Flame] = []
            for (k, at) in bowls.enumerated() {
                let tone = SIMD3<Float>(1, 0.42, 0.10) * (k < 2 ? 60 : 40)
                fires.append(Flame(key: k, place: at, tone: tone, reach: 18, width: 0.35, shaded: shaded))
            }
            var past: [[Float]] = [], worst = [Float](repeating: 0, count: bench.wide * bench.high), sum = 0.0, count = 0
            var bins = [Int](repeating: 0, count: 4096)
            for k in 0..<30 {
                let shift = SIMD3<Float>(Float(k) * 0.008, 0, 0), time = 1 + Double(k) / 60
                bench.look(from + shift, to + shift)
                field.light(fires, eye: bench.eye.simdPosition)
                bench.frame(time)
                guard k >= 8 else { continue }
                past.append(bench.pixels().map { $0.x * 0.3 + $0.y * 0.6 + $0.z * 0.1 })
                if past.count > 3 { past.removeFirst() }
                guard past.count == 3 else { continue }
                for i in worst.indices {
                    let a = past[0][i], b = past[1][i], c = past[2][i], mean = (a + b + c) / 3
                    guard mean > 0.002 else { continue }
                    let jump = abs(a - 2 * b + c) / mean
                    sum += Double(jump); count += 1
                    bins[min(4095, Int(jump * 1024))] += 1
                    worst[i] += jump
                }
                if shaded, k == 20 || k == 21 || k == 22 || k == 23 { bench.save("/tmp/flame/drift/\(name)-\(view)-\(k).png", 2.5) }
            }
            func part(_ share: Double) -> Double {
                var left = Int(Double(count) * (1 - share))
                for k in bins.indices.reversed() { left -= bins[k]; if left <= 0 { return Double(k) / 1024 } }
                return 0
            }
            print(String(format: "drift %@ %@ %@: jump mean %.5f, 99 %% %.3f, 99.9 %% %.3f, 99.99 %% %.3f, over a tenth %.3f %%", name, view, shaded ? "shadows" : "no shadows", sum / Double(max(count, 1)), part(0.99), part(0.999), part(0.9999), Double(bins[102...].reduce(0, +)) / Double(max(count, 1)) * 100))
            guard shaded else { continue }
            var top: Float = 0, spot = (0, 0)
            for y in stride(from: 120, to: bench.high - 120, by: 40) { for x in stride(from: 120, to: bench.wide - 120, by: 40) {
                var here: Float = 0
                for v in stride(from: -40, to: 40, by: 2) { for u in stride(from: -40, to: 40, by: 2) { here += worst[(y + v) * bench.wide + x + u] } }
                if here > top { (top, spot) = (here, (x, y)) }
            } }
            print("  worst place \(spot.0) \(spot.1), \(top / 1600 / 20)")
        }
    }
}

private func wave(_ time: Double, _ seed: Double, _ width: Double) -> Float {
    func hash(_ n: Double) -> Double { let v = sin(n * 127.1 + seed * 311.7) * 43758.5453; return v - floor(v) }
    func noise(_ x: Double) -> Double { let i = floor(x), f = x - i; return hash(i) + (hash(i + 1) - hash(i)) * f * f * (3 - 2 * f) - 0.5 }
    let puff = 1.5 / width.squareRoot()
    let body = noise(time * puff) * 0.26 + noise(time * puff * 2.3 + 40) * 0.17 + noise(time * puff * 5.1 + 90) * 0.10
    return Float(min(1.3, max(0.5, 1.03 + body - max(0, noise(time * 0.45 + 200) - 0.18) * 1.1)))
}

private let torches: [SIMD3<Float>] = (0..<12).map { k in SIMD3(Float(k % 6) * 3.2 - 8, k < 6 ? 2.6 : 5.6, k < 6 ? -5.6 : -5.9) } + [SIMD3(-7, 2.2, 1), SIMD3(8, 2.0, 2)]

private func row(_ name: String) {
    let bench = Bench(2842, 1727), field = FlameField.shared
    let solids = yard(bench)
    field.adopt(bench.scene.rootNode)
    for (k, solid) in solids.enumerated() { field.place(k + 1, FlameShape(points: solid.points, order: solid.order)) }
    let fires = torches.enumerated().map { n, at in Flame(key: n, place: at, tone: SIMD3<Float>(1, 0.42, 0.10) * (n < 6 ? 60 : 40), reach: 18, width: n < 6 ? 0.12 : 0.35) }
    for (view, from, to) in [("above", SIMD3<Float>(0, 7, 14), SIMD3<Float>(0, 0.8, -2)), ("wall", SIMD3(-1, 2.2, 1.5), SIMD3(0, 3, -7))] {
        bench.look(from, to)
        var times: [Double] = []
        for k in 0..<24 { field.light(fires, eye: bench.eye.simdPosition); let t = bench.frame(1 + Double(k) * 0.5); if k > 8 { times.append(t) } }
        times.sort()
        print(String(format: "row %@ %@: %.2f ms, crowded cells %d", name, view, times[times.count / 2], field.tally.crowded))
        bench.save("/tmp/flame/drift/row-\(name)-\(view).png", 1.2)
        let raw = bench.pixels().map { SIMD4<Float16>($0) }
        raw.withUnsafeBufferPointer { try! Data(buffer: $0).write(to: URL(fileURLWithPath: "/tmp/flame/drift/row-\(name)-\(view).raw")) }
    }
}

private func flick(_ name: String, _ many: Bool) {
    let bench = Bench(1421, 864), field = FlameField.shared
    let solids = yard(bench)
    field.adopt(bench.scene.rootNode)
    for (k, solid) in solids.enumerated() { field.place(k + 1, FlameShape(points: solid.points, order: solid.order)) }
    let bowls = many ? torches : [SIMD3<Float>(-3, 2.6, -5.4), SIMD3<Float>(3, 2.6, -5.4), SIMD3<Float>(-7, 2.2, 1), SIMD3<Float>(8, 2.0, 2)]
    bench.look(SIMD3(0, 7, 14), SIMD3(0, 0.8, -2))
    for shaded in [true, false] {
        var past: [[Float]] = [], bins = [Int](repeating: 0, count: 4096), count = 0, tiles: [Int: Int] = [:], moments: [Int: Int] = [:]
        for k in 0..<150 {
            let time = 20 + Double(k) / 60
            var fires: [Flame] = []
            for (n, at) in bowls.enumerated() {
                let tone = SIMD3<Float>(1, 0.42, 0.10) * ((n < 2 ? 60 : 40) * wave(time, Double(n) + 1, 0.35))
                fires.append(Flame(key: n, place: at, tone: tone, reach: 18, width: 0.35, shaded: shaded))
            }
            field.light(fires, eye: bench.eye.simdPosition)
            bench.frame(time)
            guard k >= 8 else { continue }
            past.append(bench.pixels().map { $0.x })
            if past.count > 3 { past.removeFirst() }
            guard past.count == 3 else { continue }
            for i in past[0].indices {
                let a = past[0][i], b = past[1][i], c = past[2][i], mean = (a + b + c) / 3
                guard mean > 0.002 else { continue }
                count += 1
                bins[min(4095, Int(abs(a - 2 * b + c) / mean * 4096))] += 1
                if abs(a - 2 * b + c) / mean > 0.1 { tiles[i / bench.wide / 32 * 64 + i % bench.wide / 32, default: 0] += 1; moments[k, default: 0] += 1 }
            }
        }
        func over(_ limit: Double) -> Double { Double(bins[Int(limit * 4096)...].reduce(0, +)) / Double(max(count, 1)) * 1e6 }
        print(String(format: "flick %@\(many ? ", 14 flames," : "") %@: of a million lit pixels %.0f jump by over 3 %%, %.0f over 5 %%, %.0f over 10 %%", name, shaded ? "shadows" : "no shadows", over(0.03), over(0.05), over(0.10)))
        if many, shaded { print("flick \(name) places", tiles.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key % 64 * 32) \($0.key / 64 * 32): \($0.value)" }, "pictures", moments.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key): \($0.value)" }) }
    }
}

private func leaf(_ name: String) {
    let field = FlameField.shared
    var shots: [[SIMD4<Float>]] = []
    let bench = Bench(1421, 864)
    let solids = yard(bench)
    let card = SCNNode(geometry: SCNPlane(width: 9, height: 3)), look = stone(0.85)
    look.isDoubleSided = true
    look.shaderModifiers = [.surface: "#pragma arguments\nfloat holes;\n#pragma body\nuint2 leafAt = uint2(in.fragmentPosition.xy);\nif (holes > 0.5 && fract(sin(float(leafAt.x) * 12.9898 + float(leafAt.y) * 78.233) * 43758.5453) < 0.5) { discard_fragment(); }\n"]
    look.setValue(0.0, forKey: "holes")
    card.geometry!.materials = [look]
    card.simdPosition = SIMD3(0, 1.5, -1.6)
    bench.scene.rootNode.addChildNode(card)
    field.adopt(bench.scene.rootNode)
    for (k, solid) in solids.enumerated() { field.place(k + 1, FlameShape(points: solid.points, order: solid.order)) }
    let bowls = [SIMD3<Float>(-3, 2.6, 5.4), SIMD3<Float>(3, 2.6, 5.4), SIMD3<Float>(-7, 2.2, 6), SIMD3<Float>(8, 2.0, 7)]
    var fires: [Flame] = []
    for (n, at) in bowls.enumerated() { fires.append(Flame(key: n, place: at, tone: SIMD3<Float>(1, 0.42, 0.10) * (n < 2 ? 60 : 40), reach: 18, width: 0.35)) }
    bench.look(SIMD3(0, 2.4, 9), SIMD3(0, 1.5, -2))
    for holes in [0.0, 1.0] {
        look.setValue(holes, forKey: "holes")
        for k in 0..<4 { field.light(fires, eye: bench.eye.simdPosition); bench.frame(1 + Double(k) / 60) }
        shots.append(bench.pixels())
        bench.save("/tmp/flame/drift/leaf-\(name)-\(Int(holes)).png", 2.5)
    }
    card.isHidden = true
    for k in 0..<3 { field.light(fires, eye: bench.eye.simdPosition); bench.frame(2 + Double(k) / 60) }
    let bare = bench.pixels()
    var kept = 0, off = 0, sum = 0.0
    for i in bare.indices {
        let whole = shots[0][i].x, holed = shots[1][i].x, back = bare[i].x
        guard abs(whole - back) > 0.05 * max(whole, back), whole > 0.004 else { continue }
        let x = i % bench.wide, y = i / bench.wide
        guard abs(holed - back) > 0.002 * max(back, 0.01) else { continue }
        _ = (x, y)
        let gap = Double(abs(holed - whole) / whole)
        kept += 1; sum += gap
        if gap > 0.05 { off += 1 }
    }
    print(String(format: "leaf %@: %d leaf pixels left beside holes, %.2f %% of them wrong by over 5 %%, mean gap %.3f %%", name, kept, 100 * Double(off) / Double(max(1, kept)), 100 * sum / Double(max(1, kept))))
}

private func truth(_ name: String) {
    let bench = Bench(1421, 864), field = FlameField.shared
    let solids = yard(bench)
    let slope = SCNNode(geometry: SCNBox(width: 5, height: 0.2, length: 5, chamferRadius: 0))
    slope.geometry!.materials = [stone(0.85)]
    slope.simdPosition = SIMD3(-9, 1.2, 9)
    slope.simdEulerAngles = SIMD3(0.4, 0.5, 1.1)
    bench.scene.rootNode.addChildNode(slope)
    field.adopt(bench.scene.rootNode)
    for (k, solid) in solids.enumerated() { field.place(k + 1, FlameShape(points: solid.points, order: solid.order)) }
    var tilted: [SIMD3<Float>] = []
    for k in 0..<8 {
        let q = SIMD3<Float>(k & 1 == 0 ? -2.5 : 2.5, k & 2 == 0 ? -0.1 : 0.1, k & 4 == 0 ? -2.5 : 2.5), w = slope.simdWorldTransform * SIMD4(q, 1)
        tilted.append(SIMD3(w.x, w.y, w.z))
    }
    field.place(90, FlameShape(points: tilted, order: solids[0].order))
    let sway = SIMD3<Float>(0.6, 0.1, 0.4)
    let scenes: [(String, SIMD3<Float>, Float, Float, SIMD3<Float>, SIMD3<Float>)] = [
        ("torch among posts", SIMD3(0.4, 2.2, 0.2), 0.12, 0, SIMD3(0, 5, 11), SIMD3(0, 0, 5)),
        ("torch that sways", SIMD3(0.4, 2.2, 0.2), 0.12, 0.4, SIMD3(0, 5, 11), SIMD3(0, 0, 5)),
        ("torch by a slope", SIMD3(-6, 2.5, 7), 0.12, 0, SIMD3(-10, 9, 18), SIMD3(-12, 0, 10)),
        ("wall bowl", SIMD3(3, 2.6, -5.4), 0.35, 0, SIMD3(4, 6, 6), SIMD3(4, 0, 0)),
        ("camp fire", SIMD3(3, 0.7, 1), 0.6, 0, SIMD3(3, 5, 9), SIMD3(4, 0, 2)),
        ("camp fire that sways", SIMD3(3, 0.7, 1), 0.6, 0.4, SIMD3(3, 5, 9), SIMD3(4, 0, 2)),
        ("burning pool", SIMD3(0, 0.4, 0.4), 1.62, 0, SIMD3(0, 6, 11), SIMD3(0, 0, 4))]
    let tone = SIMD3<Float>(repeating: 60)
    var all = [Double](repeating: 0, count: 4), clock = 1.0
    for (n, (scene, place, width, swing, from, to)) in scenes.enumerated() {
        bench.look(from, to)
        let lean = sway / length(sway) * (width * 0.5 * swing)
        func shot(_ at: SIMD3<Float>, _ lean: SIMD3<Float>, _ width: Float, _ shaded: Bool) -> [Float] {
            field.light([Flame(key: n, place: at, lean: lean, tone: tone, reach: 18, width: width, shaded: shaded, stay: 0)], eye: bench.eye.simdPosition)
            clock += 0.5
            bench.frame(clock)
            return bench.pixels().map { $0.y }
        }
        for _ in 0..<3 { _ = shot(place, lean, width, true) }
        let mine = shot(place, lean, width, true)
        bench.save("/tmp/flame/drift/truth-\(n)-\(name).png", 2)
        for _ in 0..<2 { _ = shot(place, lean, width, false) }
        let open = shot(place, lean, width, false)
        let count = 160
        var real = [Float](repeating: 0, count: mine.count)
        let known = URL(fileURLWithPath: "/tmp/flame/drift/truth-\(n).raw")
        if name != "old", let d = try? Data(contentsOf: known), d.count == real.count * 4 { _ = real.withUnsafeMutableBytes { d.copyBytes(to: $0) } }
        else { for k in 0..<count {
            let h = 1 - 2 * (Float(k) + 0.5) / Float(count), turn = Float(k) * 2.39996
            let u = fmod(Float(k) * 0.754877666 + 0.5, 1)
            var a: Float = 0, b = Float.pi / 2
            for _ in 0..<20 { let m = (a + b) / 2; if (m - sin(m) * cos(m)) / (Float.pi / 2) < u { a = m } else { b = m } }
            let r = sin(a) * width * 0.5, s = max(0, 1 - h * h).squareRoot()
            let one = shot(place + lean + SIMD3(cos(turn) * s, h, sin(turn) * s) * r, .zero, 0.002, true)
            for i in real.indices { real[i] += one[i] / Float(count) }
        } }
        if name == "old" { real.withUnsafeBufferPointer { try! Data(buffer: $0).write(to: known) } }
        var lit = 0, off = 0.0, tenth = 0, quarter = 0, steps = 0
        for y in 1..<bench.high - 1 { for x in 1..<bench.wide - 1 {
            let i = y * bench.wide + x, full = open[i]
            guard full > 0.01, abs(open[i + 1] - full) < full * 0.03, abs(open[i + bench.wide] - full) < full * 0.03 else { continue }
            let gap = abs(mine[i] - real[i]) / full
            lit += 1; off += Double(gap)
            if gap > 0.1 { tenth += 1 }
            if gap > 0.25 { quarter += 1 }
            let across = abs(mine[i + 1] - mine[i]) - abs(real[i + 1] - real[i]), down = abs(mine[i + bench.wide] - mine[i]) - abs(real[i + bench.wide] - real[i])
            if max(across, down) > full * 0.12 { steps += 1 }
        } }
        let each = 100 / Double(max(1, lit))
        let row = [off * each, Double(tenth) * each, Double(quarter) * each, Double(steps) * each]
        for k in 0..<4 { all[k] += row[k] / Double(scenes.count) }
        print(String(format: "truth %@ %@ off by %.3f %% of the full light, over a tenth %.3f %%, over a quarter %.3f %%, false steps %.3f %% of %d points", name, scene, row[0], row[1], row[2], row[3], lit))
    }
    print(String(format: "truth %@ all: %.3f, %.3f, %.3f, steps %.3f", name, all[0], all[1], all[2], all[3]))
}

#if SAVING
private func steel(_ name: String) {
    let field = FlameField.shared, bench = Bench(1421, 863)
    let fires = (0..<14).map { k -> Flame in
        let a = Float(k) * 2.39996, r = 2.2 + Float(k % 5) * 1.1
        return Flame(key: k, place: SIMD3(cos(a) * r, 1.6 + Float(k % 3) * 0.7, sin(a) * r), tone: SIMD3<Float>(1, 0.42, 0.10) * (40 + Float(k % 4) * 15), reach: 22, width: k % 4 == 0 ? 0.6 : 0.25)
    }
    var casters: [(points: [SIMD3<Float>], order: [UInt32])] = []
    func bumpy() -> NSImage {
        let n = 256, rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: n * 3, bitsPerPixel: 24)!
        for y in 0..<n { for x in 0..<n {
            let a = sin(Float(x) * 0.42) * 0.35 + sin(Float(x + 2 * y) * 0.21) * 0.2, b = cos(Float(y) * 0.37) * 0.35 + sin(Float(2 * x - y) * 0.17) * 0.2
            let v = simd_normalize(SIMD3(a, b, 1))
            for c in 0..<3 { rep.bitmapData![(y * n + x) * 3 + c] = UInt8((v[c] * 0.5 + 0.5) * 255) }
        } }
        let image = NSImage(size: NSSize(width: n, height: n)); image.addRepresentation(rep); return image
    }
    let bumps = bumpy()
    func patches() -> NSImage {
        let n = 256, rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 1, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceWhite, bytesPerRow: n, bitsPerPixel: 8)!
        var seed: UInt32 = 7
        for i in 0..<n * n { seed = seed &* 1664525 &+ 1013904223; rep.bitmapData![i] = UInt8(70 + (seed >> 24) * 185 / 255) }
        let image = NSImage(size: NSSize(width: n, height: n)); image.addRepresentation(rep); return image
    }
    func ball(_ at: SIMD3<Float>, _ r: Float, _ m: SCNMaterial, _ parts: Int = 48) -> SCNNode {
        let n = SCNNode(geometry: SCNSphere(radius: CGFloat(r)))
        (n.geometry as! SCNSphere).segmentCount = parts
        n.geometry!.materials = [m]; n.simdPosition = at
        return n
    }
    func ring(_ m: SCNMaterial, _ r: Float = 0.45, _ parts: Int = 48) -> [SCNNode] { (0..<9).map { k in ball(SIMD3(Float(k % 3) * 3 - 3, r, Float(k / 3) * 3 - 3), r, m.copy() as! SCNMaterial, parts) } }
    func floor(_ m: SCNMaterial) -> [SCNNode] {
        let n = SCNNode(geometry: SCNBox(width: 24, height: 0.2, length: 24, chamferRadius: 0))
        n.simdPosition.y = -0.1; n.geometry!.materials = [m]
        m.normal.contentsTransform = SCNMatrix4MakeScale(12, 12, 1); m.normal.wrapS = .repeat; m.normal.wrapT = .repeat
        return [n]
    }
    let rocky = stone(0.8); rocky.normal.contents = bumps
    let wet = stone(0.1), damp = stone(0.35); damp.normal.contents = bumps
    let film = stone(0.6); film.isDoubleSided = true
    let patchy = stone(0.8); patchy.normal.contents = bumps; patchy.roughness.contents = patches()
    patchy.roughness.contentsTransform = SCNMatrix4MakeScale(12, 12, 1); patchy.roughness.wrapS = .repeat; patchy.roughness.wrapT = .repeat
    film.shaderModifiers = [.surface: "_surface.shininess = 0.4;", .lightingModel: "_lightingContribution.diffuse += _light.intensity.rgb * (0.0 * saturate(_surface.shininess));"]
    func wings() -> [SCNNode] { (0..<4).map { k in
        let n = SCNNode(geometry: SCNPlane(width: 5, height: 1.6)); n.geometry!.materials = [film.copy() as! SCNMaterial]
        n.simdPosition = SIMD3(0, 1.6, Float(k) * 2 - 3); n.simdEulerAngles.x = -0.35
        return n
    } }
    let near = (SIMD3<Float>(0, 5.5, 10), SIMD3<Float>(0, 0.4, 0)), far = (SIMD3<Float>(0, 14, 62), SIMD3<Float>(0, 0.4, 0))
    let sets: [(String, () -> [SCNNode], (SIMD3<Float>, SIMD3<Float>))] = [
        ("rough stone", { floor(rocky.copy() as! SCNMaterial) }, near), ("damp stone", { floor(damp.copy() as! SCNMaterial) }, near), ("patchy stone", { floor(patchy.copy() as! SCNMaterial) }, near), ("wet floor", { floor(wet.copy() as! SCNMaterial) }, near),
        ("steel 0.28", { ring(stone(0.28, 0.75)) }, near), ("steel 0.45", { ring(stone(0.45, 0.75)) }, near), ("steel 0.57", { ring(stone(0.57, 0.75)) }, near), ("mail 0.70", { ring(stone(0.70, 0.75)) }, near),
        ("small far steel", { ring(stone(0.45, 0.75), 0.3, 96) }, far), ("small far cloth", { ring(stone(0.9), 0.3, 96) }, far), ("wings", wings, near),
    ]
    for k in 0..<10 {
        let a = Float(k) * 0.63 + 0.2, c = SIMD3<Float>(cos(a) * 1.6, 0.7, sin(a) * 1.6)
        var p: [SIMD3<Float>] = []
        for i in 0..<8 { p.append(c + SIMD3<Float>(i & 1 == 0 ? -0.08 : 0.08, i & 2 == 0 ? -0.7 : 0.7, i & 4 == 0 ? -0.08 : 0.08)) }
        casters.append((p, [0,1,2, 2,1,3, 4,6,5, 5,6,7, 0,4,1, 1,4,5, 2,3,6, 6,3,7, 0,2,4, 4,2,6, 1,5,3, 3,5,7]))
    }
    for (k, c) in casters.enumerated() { field.place(k + 1, FlameShape(points: c.points, order: c.order)) }
    var time = 1.0, wrong = 0
    for (what, make, view) in sets {
        var shots: [[SIMD4<Float>]] = []
        for on in [false, true] {
            FlameField.saving = on
            let nodes = make()
            nodes.forEach { bench.scene.rootNode.addChildNode($0); field.adopt($0) }
            bench.look(view.0, view.1)
            field.light(fires, eye: view.0)
            SCNTransaction.flush()
            for _ in 0..<5 { time += 0.5; bench.frame(time) }
            shots.append(bench.pixels())
            bench.save("/tmp/flame/six/\(name)-\(what.replacingOccurrences(of: " ", with: "-"))-\(on ? "shared" : "each").png")
            nodes.forEach { $0.removeFromParentNode() }
        }
        var was = 0.0, now = 0.0, lit = 0, tenth = 0, half = 0, wild = 0, peak = (Float(0), Float(0))
        for (a, b) in zip(shots[0], shots[1]) where max(b.x, max(b.y, b.z)) > 0.02 && (b.y > b.x * 0.6 || b.z > b.x * 0.4 || !b.x.isFinite) && !(a.y > a.x * 0.6 || a.z > a.x * 0.4) { wild += 1 }
        for (a, b) in zip(shots[0], shots[1]) where max(a.x, b.x) > 0.004 {
            was += Double(a.x); now += Double(b.x); lit += 1; peak = (max(peak.0, a.x), max(peak.1, b.x))
            let d = abs(log2(max(b.x, 0.001) / max(a.x, 0.001)))
            if d > 0.1 { tenth += 1 }; if d > 0.5 { half += 1 }
        }
        let share = now / max(was, 1e-9), good = lit > 200 && abs(share - 1) < 0.03 && Double(half) / Double(max(lit, 1)) < 0.01 && wild == 0 && peak.1 < peak.0 * 1.2
        if !good { wrong += 1 }
        print(String(format: "steel %@ %@: %d lit pixels, light %.3f of the exact, off by over 0.1 stop %.2f %%, over 0.5 stop %.2f %%, brightest %.2f / %.2f, wrong colour %d %@", name, what, lit, share, 100 * Double(tenth) / Double(max(lit, 1)), 100 * Double(half) / Double(max(lit, 1)), peak.1, peak.0, wild, good ? "PASS" : "FAIL"))
    }
    print("steel \(name): \(wrong) of \(sets.count) wrong")
}

private func air() {
    let bench = Bench(2844, 1728), field = FlameField.shared
    let fires = (0..<14).map { k -> Flame in
        let a = Float(k) * 2.39996, r = 2.2 + Float(k % 5) * 1.1
        return Flame(key: k, place: SIMD3(cos(a) * r, 1.6 + Float(k % 3) * 0.7, sin(a) * r), tone: SIMD3<Float>(1, 0.42, 0.10) * (40 + Float(k % 4) * 15), reach: 22, width: k % 4 == 0 ? 0.6 : 0.25)
    }
    for k in 0..<10 {
        let a = Float(k) * 0.63 + 0.2, c = SIMD3<Float>(cos(a) * 1.6, 0.7, sin(a) * 1.6)
        var p: [SIMD3<Float>] = []
        for i in 0..<8 { p.append(c + SIMD3<Float>(i & 1 == 0 ? -0.08 : 0.08, i & 2 == 0 ? -0.7 : 0.7, i & 4 == 0 ? -0.08 : 0.08)) }
        field.place(k + 1, FlameShape(points: p, order: [0,1,2, 2,1,3, 4,6,5, 5,6,7, 0,4,1, 1,4,5, 2,3,6, 6,3,7, 0,2,4, 4,2,6, 1,5,3, 3,5,7]))
    }
    var time = 1.0
    for (what, size, far, both) in [("filling the picture", Float(16), Float(4), true), ("close", 5, 8, true), ("middle", 1.6, 10, true), ("body filling the picture", 16, 4, false)] {
        var shots: [[SIMD4<Float>]] = [], costs: [Double] = []
        for way in ["dark", "soft", "airy", "dark", "soft", "airy"] {
            let root = SCNNode()
            root.name = way == "airy" ? "flyers" : "others"
            let m = stone(0.6)
            m.isDoubleSided = both
            if both { m.shaderModifiers = [.surface: "_surface.shininess = 0.4;", .lightingModel: "_lightingContribution.diffuse += _light.intensity.rgb * (0.0 * saturate(_surface.shininess));"] }
            let n = SCNNode(geometry: SCNPlane(width: CGFloat(size), height: CGFloat(size) * 0.6))
            n.geometry!.materials = [m]
            n.simdPosition = SIMD3(0, 2.5, 0)
            n.simdEulerAngles.x = -0.35
            root.addChildNode(n)
            bench.scene.rootNode.addChildNode(root)
            if way != "dark" { field.adopt(root) }
            bench.look(SIMD3(0, 3.5, far), SIMD3(0, 2.5, 0))
            field.light(fires, eye: SIMD3(0, 3.5, far))
            SCNTransaction.flush()
            var found: [Double] = []
            for k in 0..<30 { time += 0.02; let t = bench.frame(time); if k > 5 { found.append(t) } }
            costs.append(found.sorted()[found.count / 2])
            if shots.count < 3 { shots.append(bench.pixels()); bench.save("/tmp/flame/air/\(what.replacingOccurrences(of: " ", with: "-"))-\(way).png") }
            root.removeFromParentNode()
        }
        var lit = 0, tenth = 0, half = 0, was = 0.0, now = 0.0
        for (a, b) in zip(shots[1], shots[2]) where max(a.x, b.x) > 0.004 {
            lit += 1; was += Double(a.x); now += Double(b.x)
            let d = abs(log2(max(b.x, 0.001) / max(a.x, 0.001)))
            if d > 0.1 { tenth += 1 }; if d > 0.5 { half += 1 }
        }
        print(String(format: "air %@: no flames %.2f %.2f, soft shadows %.2f %.2f, one look %.2f %.2f ms; light %.3f, off by over 0.1 stop %.1f %%, over 0.5 stop %.1f %%", what, costs[0], costs[3], costs[1], costs[4], costs[2], costs[5], now / max(was, 1e-9), 100 * Double(tenth) / Double(max(lit, 1)), 100 * Double(half) / Double(max(lit, 1))))
    }
}

#endif

private func rest() {
    let bench = Bench(1421, 863), field = FlameField.shared
    let solids = yard(bench)
    field.adopt(bench.scene.rootNode)
    for (k, solid) in solids.enumerated() { field.place(k + 1, FlameShape(points: solid.points, order: solid.order)) }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 8, height: 1, mipmapped: false)
    d.storageMode = .shared
    let rig = field.device.makeTexture(descriptor: d)!
    var frames: [SIMD4<Float>] = []
    for lift in [Float(0), 1.2] { frames += [SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, lift), SIMD4(0, 0, 1, 0), .zero] }
    rig.replace(region: MTLRegionMake2D(0, 0, 8, 1), mipmapLevel: 0, withBytes: frames, bytesPerRow: 128)
    let cart = solids[solids.count - 1]
    let middle = SIMD3<Float>(5.4, 0, -0.2)
    field.place(900, FlameShape(points: cart.points.map { $0 - middle }, order: cart.order, rows: [SIMD2<Float>](repeating: .zero, count: cart.points.count), rig: rig, bounds: (SIMD3(-1, 0, -1), SIMD3(1, 2.5, 1))))
    var pose = FlamePose(offset: SIMD3(1.5, 0, 0)), men: [FlameMan] = [], time = 1.0
    var bowls = [SIMD3<Float>(-3, 2.6, -5.4), SIMD3<Float>(3, 2.6, -5.4), SIMD3<Float>(-7, 2.2, 1), SIMD3<Float>(8, 2.0, 2), SIMD3<Float>(0, 2.2, 3)]
    func crowd(_ shift: Float) -> [FlameMan] {
        var out: [FlameMan] = []
        for k in 0..<12 {
            let x: Float = Float(k % 6) * 1.1 - 3 + shift, z: Float = Float(k / 6) * 1.6 - 1
            out.append(FlameMan(place: SIMD4<Float>(x, 0, z, 0.3 * Float(k)), gait: SIMD4<Float>(Float(k) * 0.13, 1, 1, Float(k % 3))))
        }
        return out
    }
    bench.look(SIMD3(0, 7, 14), SIMD3(0, 0.8, -2))
    var rested = 0, wrong = 0
    func shot(_ redraw: Bool) -> [SIMD4<Float>] {
        time += 0.5
        if redraw { field.stir(.zero, 200) }
        field.people(men)
        field.pose(900, pose)
        var lit: [Flame] = []
        for (k, at) in bowls.enumerated() { lit.append(Flame(key: k, place: at, tone: SIMD3<Float>(40, 16.8, 4), reach: 18, width: 0.35)) }
        field.light(lit, eye: bench.eye.simdPosition)
        bench.frame(time)
        rested = Mirror(reflecting: field.tally).children.first { $0.label == "rested" }?.value as? Int ?? 0
        return bench.pixels()
    }
    var before: [SIMD4<Float>] = []
    func step(_ name: String, _ change: () -> Void) {
        change()
        let first = shot(false), live = rested
        let same = shot(false), idle = rested
        let real = shot(true)
        func gap(_ a: [SIMD4<Float>], _ b: [SIMD4<Float>]) -> Int { a.indices.reduce(0) { $0 + (a[$1] == b[$1] ? 0 : 1) } }
        let late = gap(first, real), off = gap(same, real), moved = before.isEmpty ? 0 : gap(before, real)
        if late > 0 || off > 0 { wrong += 1 }
        print("rest \(name): changed the picture in \(moved) pixels; wrong at once \(late), wrong after resting \(off); resting \(live) then \(idle) of \(field.tally.drawn + rested)")
        before = real
    }
    _ = shot(false); _ = shot(false)
    step("nobody there") {}
    step("soldiers come") { men = crowd(0) }
    step("soldiers walk") { men = crowd(0.4) }
    step("last soldier leaves") { men = [] }
    step("machine rolls") { pose.offset.x += 0.6 }
    step("machine turns its arm") { pose.phase = 1 }
    step("machine moves on, same ring number") {
        var now: [SIMD4<Float>] = [SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0.5), SIMD4(0, 0, 1, 0), .zero]
        rig.replace(region: MTLRegionMake2D(4, 0, 4, 1), mipmapLevel: 0, withBytes: &now, bytesPerRow: 64)
    }
    step("machine is gone") { pose.shown = false }
    step("machine is back") { pose.shown = true }
    step("wall falls") { field.place(2, nil) }
    step("lamp is moved") { bowls[0] += SIMD3(0.8, 0, 0.4) }
    step("lamp goes out") { bowls.removeLast() }
    print("rest: \(wrong) steps wrong")
}

#if BONED
private func boned() {
    let bench = Bench(1421, 863), field = FlameField.shared
    let solids = yard(bench)
    field.adopt(bench.scene.rootNode)
    for (k, solid) in solids.dropLast().enumerated() { field.place(k + 1, FlameShape(points: solid.points, order: solid.order)) }
    var rest: [SIMD3<Float>] = [], links: [SIMD4<Float>] = [], order: [UInt32] = []
    for level in 0...12 {
        let y = Float(level) * 0.25, up = min(max((y - 1.2) / 0.6, 0), 1), lean = Float(0.999)
        for corner in 0..<8 {
            let turn = Float(corner) * .pi / 4
            rest.append(SIMD3(cos(turn) * 0.45, y, sin(turn) * 0.45))
            links.append(SIMD4(2 + (1 - up) * lean, 5 + up * lean, 0, 0))
        }
    }
    for level in 0..<12 { for corner in 0..<8 {
        let a = UInt32(level * 8 + corner), b = UInt32(level * 8 + (corner + 1) % 8)
        order += [a, b, a + 8, b, b + 8, a + 8]
    } }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 196, height: 6, mipmapped: false)
    d.storageMode = .shared
    let rig = field.device.makeTexture(descriptor: d)!
    var empty = [SIMD4<Float>](repeating: SIMD4(9, 9, 9, 9), count: 196 * 6)
    rig.replace(region: MTLRegionMake2D(0, 0, 196, 6), mipmapLevel: 0, withBytes: &empty, bytesPerRow: 196 * 16)
    bench.look(SIMD3(0, 7, 14), SIMD3(0, 0.8, -2))
    var time = 1.0, wrong = 0
    func shot(_ name: String?) -> [SIMD4<Float>] {
        for _ in 0..<2 {
            time += 0.5
            field.light([SIMD3<Float>(-3, 2.6, -5.4), SIMD3(3, 1.4, 3), SIMD3(-4, 1.2, 1)].enumerated().map { Flame(key: $0, place: $1, tone: SIMD3(40, 16.8, 4), reach: 18, width: 0.35) }, eye: bench.eye.simdPosition)
            bench.frame(time)
        }
        if let name { bench.save("/tmp/flame/six/\(name).png") }
        return bench.pixels()
    }
    let bare = shot("boned-none")
    let hung = FlameShape(points: rest, order: order, links: links, rig: rig, bounds: (SIMD3(-3, -0.5, -3), SIMD3(3, 4, 3)))
    for (k, line) in [4, 1].enumerated() {
        let bend = Float(k) * 0.5 + 0.4, place = SIMD3<Float>(Float(k) - 0.5, 0, -0.5), c = cos(bend), s = sin(bend)
        let low: [SIMD4<Float>] = [SIMD4(1, 0, 0, 0.1), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0)]
        let high: [SIMD4<Float>] = [SIMD4(c, s, 0, -1.5 * s), SIMD4(-s, c, 0, 1.5 - 1.5 * c), SIMD4(0, 0, 1, 0.2)]
        for (bone, rows) in [(2, low), (5, high)] { var rows = rows; rig.replace(region: MTLRegionMake2D(bone * 3, line, 3, 1), mipmapLevel: 0, withBytes: &rows, bytesPerRow: 48) }
        let bent = zip(rest, links).map { p, link -> SIMD3<Float> in
            let a = link.x - 2, b = link.y - 5, h = SIMD4(p, 1)
            func row(_ i: Int) -> Float { ((a > 0.004 ? simd_dot(low[i], h) * a : 0) + (b > 0.004 ? simd_dot(high[i], h) * b : 0)) / (a + b) }
            return SIMD3(row(0), row(1), row(2)) + place
        }
        field.place(901, nil)
        field.place(902, hung)
        field.pose(902, FlamePose(offset: place, phase: Float(line)))
        let mine = shot("boned-\(k)-bones")
        field.place(902, nil)
        field.place(901, FlameShape(points: bent, order: order))
        let still = shot("boned-\(k)-still")
        let shade = zip(bare, mine).reduce(0) { $0 + ($1.0.x > $1.1.x * 1.1 + 0.01 ? 1 : 0) }
        let off = zip(still, mine).reduce(0) { $0 + (abs($1.0.x - $1.1.x) > 0.02 * max($1.0.x, 0.05) ? 1 : 0) }
        let good = shade > 2000 && off * 1000 < shade
        if !good { wrong += 1 }
        print("boned pose \(k): shadow on \(shade) pixels, \(off) of them other than with the bent post as a still shape \(good ? "PASS" : "FAIL")")
    }
    print("boned: \(wrong) of 2 wrong")
}
#endif

private func threads() {
    let field = FlameField.shared
    func looks() -> [SCNMaterial] { (0..<240).map { k in let m = stone(0.2 + Double(k % 7) * 0.1); m.isDoubleSided = k % 5 == 0; return m } }
    func tree(_ all: [SCNMaterial], _ part: Int, _ of: Int) -> SCNNode {
        let root = SCNNode(); root.name = "part \(part)"
        for k in stride(from: part, to: all.count, by: of) { let n = SCNNode(geometry: SCNBox(width: 0.5, height: 0.5, length: 0.5, chamferRadius: 0)); n.geometry!.materials = [all[k], all[(k * 7) % all.count]]; root.addChildNode(n) }
        return root
    }
    let single = looks(), many = looks(), before = field.adoptions
    var from = CACurrentMediaTime()
    field.adopt(tree(single, 0, 1))
    let alone = CACurrentMediaTime() - from, half = field.adoptions
    let trees = (0..<8).map { tree(many, $0, 8) }
    from = CACurrentMediaTime()
    DispatchQueue.concurrentPerform(iterations: 8) { field.adopt(trees[$0]); SCNTransaction.flush() }
    let together = CACurrentMediaTime() - from
    let missing = zip(single, many).reduce(0) { $0 + ($1.0.shaderModifiers?[.surface] == $1.1.shaderModifiers?[.surface] && $1.1.shaderModifiers?[.surface]?.contains("flameGather") == true && $1.1.value(forKey: "flameAt") != nil ? 0 : 1) }
    let good = half - before == 240 && field.adoptions - half == 240 && missing == 0 && field.newcomers.count == field.adoptions
    print(String(format: "threads: 240 looks one after the other %.0f ms, on 8 threads %.0f ms; taken %d and %d, different %d %@", alone * 1000, together * 1000, half - before, field.adoptions - half, missing, good ? "PASS" : "FAIL"))
}

@main
enum FlameCheck {
    static func main() {
        let what = CommandLine.arguments.dropFirst().first ?? "all"
        if what == "lamp" || what == "all" { lamp() }
        if what == "match" || what == "all" { match() }
        if what == "shade" || what == "all" { shade() }
        if what == "flick" { flick(CommandLine.arguments.dropFirst(2).first ?? "new", CommandLine.arguments.contains("many")) }
        if what == "row" { row(CommandLine.arguments.dropFirst(2).first ?? "new") }
        if what == "truth" { truth(CommandLine.arguments.dropFirst(2).first ?? "new") }
        if what == "rest" { rest() }
        if what == "threads" { threads() }
        #if BONED
        if what == "boned" { boned() }
        #endif
        #if SAVING
        if what == "air" { air() }
        if what == "steel" { steel(CommandLine.arguments.dropFirst(2).first ?? "new") }
        #endif
        if what == "leaf" { leaf(CommandLine.arguments.dropFirst(2).first ?? "new") }
        if what == "drift" { drift(CommandLine.arguments.dropFirst(2).first ?? "new") }
        exit(0)
    }
}

import AppKit
import Metal
import SceneKit
import simd

#if OUTWORKS_PAD
func groundHeight(_ x: Float, _ z: Float) -> Float { 0 }
#endif

private typealias V = SIMD3<Float>

private final class Pad {
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue
    let scene = SCNScene(), eye = SCNNode(), torch = SCNNode()
    let renderer: SCNRenderer
    let works: Outworks
    let wide: Int, tall: Int
    let color: MTLTexture, resolved: MTLTexture, depth: MTLTexture
    let moon = SCNNode()
    let man = SCNNode()
    var clock = 0.0

    init(_ wide: Int, _ tall: Int, samples: Int = 4) {
        let device = device
        self.wide = wide
        self.tall = tall
        queue = device.makeCommandQueue()!
        let began = CACurrentMediaTime()
        works = makeOutworks()
        print(String(format: "built in %.2f s", CACurrentMediaTime() - began), works.parts.count, "parts", works.bytes / 1_048_576, "MB")
        renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        func texture(_ format: MTLPixelFormat, _ count: Int, _ mode: MTLStorageMode) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: tall, mipmapped: false)
            d.textureType = count > 1 ? .type2DMultisample : .type2D
            d.sampleCount = count
            d.usage = format == .depth32Float ? .renderTarget : [.renderTarget, .shaderRead]
            d.storageMode = mode
            return device.makeTexture(descriptor: d)!
        }
        color = texture(.bgra8Unorm_srgb, samples, .private)
        resolved = texture(.bgra8Unorm_srgb, 1, .shared)
        depth = texture(.depth32Float, samples, .private)
        scene.rootNode.addChildNode(works)
        light()
        floor()
        eye.camera = SCNCamera()
        eye.camera!.fieldOfView = 48
        eye.camera!.zNear = 0.2
        eye.camera!.zFar = 700
        eye.camera!.wantsHDR = true
        eye.camera!.wantsExposureAdaptation = false
        scene.rootNode.addChildNode(eye)
        renderer.pointOfView = eye
        torch.light = SCNLight()
        torch.light!.type = .omni
        torch.light!.color = NSColor(srgbRed: 1, green: 0.62, blue: 0.30, alpha: 1)
        torch.light!.intensity = 0
        torch.light!.attenuationEndDistance = 24
        torch.light!.attenuationFalloffExponent = 2
        scene.rootNode.addChildNode(torch)
        let skin = SCNMaterial()
        skin.lightingModel = .physicallyBased
        skin.diffuse.contents = NSColor(white: 0.32, alpha: 1)
        let body = SCNCapsule(capRadius: 0.22, height: 1.55)
        body.materials = [skin]
        let trunk = SCNNode(geometry: body), head = SCNNode(geometry: SCNSphere(radius: 0.12))
        head.geometry!.materials = [skin]
        trunk.position.y = 0.775
        head.position.y = 1.68
        man.addChildNode(trunk)
        man.addChildNode(head)
        scene.rootNode.addChildNode(man)
    }

    func light() {
        var sky = [SIMD4<Float>](repeating: .zero, count: 256 * 128)
        for j in 0..<128 {
            for i in 0..<256 {
                let up = cos((Float(j) + 0.5) / 128 * .pi), g = (Float(i) + 0.5) / 256 * 2 * .pi
                let cloud = 0.7 + 0.6 * Bedrock.noise(cos(g) * 3 + 9, sin(g) * 3 + up * 4)
                let tone = up > 0 ? V(0.115, 0.140, 0.185) * (0.5 + 0.8 * up) * cloud : V(0.030, 0.029, 0.024)
                sky[j * 256 + i] = SIMD4(tone * 1.4, 1)
            }
        }
        let image = sky.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: 256, height: 128, bitsPerComponent: 32, bytesPerRow: 256 * 16, space: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!.makeImage()!
        }
        scene.lightingEnvironment.contents = image
        scene.background.contents = image
        scene.fogColor = NSColor(srgbRed: 0.33, green: 0.37, blue: 0.43, alpha: 1)
        scene.fogStartDistance = 60
        scene.fogEndDistance = 320
        let l = SCNLight()
        l.type = .directional
        l.color = NSColor(srgbRed: 0.86, green: 0.92, blue: 1, alpha: 1)
        l.intensity = 1350
        l.castsShadow = true
        l.shadowMapSize = CGSize(width: 4096, height: 4096)
        l.shadowSampleCount = 16
        l.shadowRadius = 4
        l.shadowBias = 1
        l.automaticallyAdjustsShadowProjection = false
        l.orthographicScale = 24
        l.zNear = 10
        l.zFar = 200
        l.shadowColor = NSColor(white: 0, alpha: 0.85)
        moon.light = l
        scene.rootNode.addChildNode(moon)
    }

    func floor() {
        let n = 161, half: Float = 160
        var points: [SCNVector3] = [], marks: [CGPoint] = [], index: [Int32] = []
        for j in 0..<n { for i in 0..<n {
            let x = Float(i) / Float(n - 1) * 2 * half - half, z = Float(j) / Float(n - 1) * 2 * half - half - 30
            points.append(SCNVector3(x, groundHeight(x, z), z))
            marks.append(CGPoint(x: CGFloat(x), y: CGFloat(z)))
            if i > 0 && j > 0 { let k = Int32(j * n + i), w = Int32(n); index += [k - w - 1, k - 1, k, k - w - 1, k, k - w] }
        } }
        let shape = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: points.map { _ in SCNVector3(0, 1, 0) }), SCNGeometrySource(textureCoordinates: marks)], elements: [SCNGeometryElement(indices: index, primitiveType: .triangles)])
        let m = SCNMaterial()
        Scans.shared.dress(m, .grass)
        shape.materials = [m]
        scene.rootNode.addChildNode(SCNNode(geometry: shape))
    }

    @discardableResult func frame() -> Double {
        clock += 1.0 / 60
        works.update(time: clock, wind: SIMD2(2, 1))
        SCNTransaction.flush()
        let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = color
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = color.sampleCount > 1 ? .multisampleResolve : .store
        if color.sampleCount > 1 { p.colorAttachments[0].resolveTexture = resolved }
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: clock, viewport: CGRect(x: 0, y: 0, width: wide, height: tall), commandBuffer: c, passDescriptor: p)
        c.commit()
        c.waitUntilCompleted()
        return (c.gpuEndTime - c.gpuStartTime) * 1000
    }

    func picture() -> CGImage {
        frame()
        frame()
        var bytes = [UInt8](repeating: 0, count: wide * tall * 4)
        resolved.getBytes(&bytes, bytesPerRow: wide * 4, from: MTLRegionMake2D(0, 0, wide, tall), mipmapLevel: 0)
        return CGContext(data: &bytes, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!.makeImage()!
    }

    func world(_ b: Int, _ p: V) -> V {
        let s = Site.buildings[b], y = Outworks.ground(s)
        return simd_quatf(angle: Float(s.heading), axis: V(0, 1, 0)).act(p) + V(Float(s.at.x), y, Float(s.at.z))
    }

    func look(_ b: Int, from: V, to: V, lit: Bool) {
        let a = world(b, from), c = world(b, to), mid = world(b, .zero)
        eye.simdPosition = a
        eye.simdLook(at: c, up: V(0, 1, 0), localFront: V(0, 0, -1))
        moon.simdPosition = mid + simd_normalize(V(-0.56, 0.71, 0.43)) * 100
        moon.simdLook(at: mid)
        torch.simdPosition = a + V(0, 0.5, 0)
        torch.light!.intensity = lit ? 130 : 0
        eye.camera!.exposureOffset = lit ? 0.6 : 1.1
        man.simdPosition = world(b, V(Float(Site.buildings[b].width) * 0.5 + 1.2, -0.02, Float(Site.buildings[b].depth) * 0.5 + 0.8))
    }
}

private func save(_ image: CGImage, _ path: String) {
    try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print(path)
}

private func check() -> Bool {
    let w = makeOutworks()
    var good = true, t = 0.0
    let began = CACurrentMediaTime()
    func expect(_ ok: Bool, _ text: String) {
        if !ok { good = false }
        print(ok ? "ok  " : "FAIL", text)
    }
    expect(w.ranges.count == Site.buildings.count, "\(w.ranges.count) buildings, \(w.parts.count) parts")
    expect(w.bytes < 40 * 1_048_576, String(format: "memory %.1f MB", Double(w.bytes) / 1_048_576))
    for (b, s) in Site.buildings.enumerated() {
        if w.ranges[b].isEmpty { print("absent", s.name); continue }
        let own = Array(w.parts[w.ranges[b]]), back = simd_quatf(angle: -Float(s.heading), axis: V(0, 1, 0)), y = Outworks.ground(s)
        let top = own.map { p -> Float in let m = simd_float3x3(p.turn); return p.centre.y - y + abs(m.columns.0.y) * p.half.x + abs(m.columns.1.y) * p.half.y + abs(m.columns.2.y) * p.half.z }.max()!
        let local = own.map { back.act($0.centre - V(Float(s.at.x), y, Float(s.at.z))) }
        let core = zip(own, local).filter { $0.0.kind == .log || $0.0.kind == .stone && $0.0.mass > 45 }.map(\.1)
        let x = core.map { abs($0.x) }.max()!, z = core.map { abs($0.z) }.max()!
        expect(top > Float(s.height) - 1.2 && top < Float(s.height) + 1.3, String(format: "%@ top %.2f m for %.1f", s.name, top, s.height))
        expect(x < Float(s.width) / 2 + 1.9 && z < Float(s.depth) / 2 + 1.2, String(format: "%@ footprint %.1f x %.1f m for %.0f x %.0f", s.name, x * 2, z * 2, s.width, s.depth))
        let range = w.ranges[b], first = range.lowerBound
        w.set(building: b, .intact)
        let shown = Set(range.filter { !w.pose($0).gone }.map { $0 - first })
        let held = w.standing(b) { shown.contains($0) }
        let loose = shown.subtracting(held)
        let names = Dictionary(grouping: loose, by: { w.parts[$0 + first].kind }).map { "\($0.key) \($0.value.count)" }.sorted()
        expect(loose.count <= shown.count / 100, "\(s.name) \(own.count) parts, unsupported \(loose.count) \(names) triangles \(w.triangles[b])")
        for i in loose.sorted().prefix(6) { print("     loose", own[i].kind, local[i], own[i].half) }
        let mass = own.reduce(Float(0)) { $0 + $1.mass }, fuel = own.reduce(Float(0)) { $0 + $1.fuel }
        print(String(format: "     mass %.1f t, fuel %.1f t, posts %d for %d men", mass / 1000, fuel / 1000, w.posts[b].count, s.garrison))
        for c in OutworkCondition.allCases {
            w.set(building: b, c)
            let gone = range.filter { w.pose($0).gone }.count
            let sunk = range.filter { let p = w.pose($0); return !p.gone && w.parts[$0].kind != .hay && p.offset.y != 0 && w.parts[$0].centre.y + p.offset.y < y - 0.5 }.count
            let bad = range.contains { let p = w.pose($0); return !p.offset.x.isFinite || !p.offset.y.isFinite || !p.turn.vector.x.isFinite }
            let down = range.filter { !w.pose($0).gone && w.pose($0).offset.y < -0.3 }.count
            if bad || sunk > 0 { expect(false, "\(s.name) \(c) has \(sunk) buried parts, bad \(bad)") }
            print("     \(c): gone \(gone), moved down \(down)")
        }
        w.set(building: b, .intact)
        w.set(building: b, .ruined, falling: true)
        let goal = t + 7
        while t < goal { t += 1.0 / 60; w.update(time: t) }
        let ends = range.map { w.pose($0) }
        w.set(building: b, .ruined)
        expect(zip(range, ends).allSatisfy { simd_distance(w.pose($0).offset, $1.offset) < 0.01 && w.pose($0).gone == $1.gone }, "\(s.name) falls to its ruin")
        w.reset()
    }
    let cold = Outworks(), warming = CACurrentMediaTime()
    w.warm()
    print(String(format: "warm %.2f s, %.1f MB", CACurrentMediaTime() - warming, Double(w.bytes) / 1_048_576))
    for b in Site.buildings.indices {
        for c in [OutworkCondition.garrisoned, .burnt, .ruined, .intact] {
            w.set(building: b, c)
            cold.set(building: b, c)
            if !w.ranges[b].allSatisfy({ w.pose($0) == cold.pose($0) }) { expect(false, "\(Site.buildings[b].name) \(c) worked out early differs") }
        }
    }
    w.damp = 0.25
    var behind = 0.0
    for k in 0...3000 { w.damp = 0.25 + Double(k) * 0.00025; behind = max(behind, abs(w.damp - w.sent)) }
    expect(behind <= 0.004, String(format: "slow rain reaches the materials, at most %.4f behind", behind))
    for b in Site.buildings.indices where !w.ranges[b].isEmpty {
        w.reset()
        var falling = 0, worst = 0.0, work = 0.0, up = 0
        for k in 0...1500 {
            t += 1.0 / 15
            let done = Double(k) / 1500, from = CACurrentMediaTime(), spent = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            w.follow(building: b, holder: k < 500 ? true : nil, loopholes: min(1, done * 5), fire: k < 150 ? 0 : k < 1300 ? 0.8 : 0, standing: k < 200 ? 1 : max(0, 1 - Double(k - 200) / 1100))
            w.update(time: t)
            worst = max(worst, (CACurrentMediaTime() - from) * 1000)
            work = max(work, Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - spent) / 1e6)
            let gone = w.ranges[b].filter { w.pose($0).gone || w.pose($0).offset.y < -0.3 }.count
            if gone + 40 < falling { up += 1 }
            falling = max(falling, gone)
        }
        expect(falling > w.ranges[b].filter { w.parts[$0].kind != .stone }.count / 2 && up == 0 && worst < 2, String(format: "%@ burns down by degrees, %d of %d parts moved, worst step %.1f ms, of it %.1f ms own work", Site.buildings[b].name, falling, w.ranges[b].count, worst, work))
    }
    w.reset()
    for d in Outworks.doors where d.building != 5 && d.building != 7 && !w.ranges[d.building].isEmpty {
        let s = Site.buildings[d.building], p = simd_quatf(angle: Float(s.heading), axis: V(0, 1, 0)).act(V(d.x, 0, d.z)) + V(Float(s.at.x), 0, Float(s.at.z))
        let near = w.posts[d.building].filter { $0.kind == .door }.map { hypot($0.place.x - p.x, $0.place.z - p.z) }.min() ?? 99
        expect(near < 1.3, String(format: "%@ door is where Footing is told, %.2f m from its guard", s.name, near))
    }
    expect(w.feet.count > 300, "\(w.feet.count) parts meet the ground")
    let part = w.ranges[1].lowerBound + 40
    var p = OutworkPose()
    p.char = 0.5
    p.offset.y = 1
    w.setPose(part, p)
    expect(w.pose(part) == p, "one part set by index")
    print(String(format: "%.1f s", CACurrentMediaTime() - began))
    return good
}

@main private enum Main {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let a = CommandLine.arguments
        switch a.count > 1 ? a[1] : "check" {
        case "check": exit(check() ? 0 : 1)
        case "look":
            let pad = Pad(Int(a[3])!, Int(a[3])! * 982 / 1512)
            for shot in a.dropFirst(4) {
                let f = shot.split(separator: ":").map(String.init)
                let b = Int(f[0])!, state = Int(f[1])!, n = f[3].split(separator: ",").map { Float($0)! }
                if state < 5 { pad.works.set(building: b, OutworkCondition.allCases[state]) } else {
                    for _ in 0..<60 {
                        pad.clock += 0.2
                        pad.works.follow(building: b, holder: nil, loopholes: 0, fire: 0.7, standing: 1 - Double(state) / 100)
                        pad.works.update(time: pad.clock)
                    }
                }
                pad.look(b, from: V(n[0], n[1], n[2]), to: V(n[3], n[4], n[5]), lit: f[2] == "t")
                save(pad.picture(), "\(a[2])/\(f.count > 4 ? f[4] : "\(b)-\(f[1])").png")
                pad.works.reset()
            }
        case "time":
            let pad = Pad(3024, 1964, samples: 1)
            for (name, b, from) in [("close", 0, V(4, 1.8, 9)), ("wall", 3, V(6, 3, 26)), ("middle", 0, V(10, 30, 60)), ("far", 0, V(-60, 90, 110))] {
                pad.look(b, from: from, to: V(0, 2, 0), lit: false)
                var sums = [[Double](), [Double]()]
                for k in 0..<60 {
                    pad.works.isHidden = k % 2 == 1
                    pad.frame()
                    sums[k % 2].append(pad.frame())
                }
                let low = sums.map { $0.sorted()[$0.count / 4] }
                print(String(format: "%@ with %.2f ms, without %.2f ms, outworks %.2f ms", name, low[0], low[1], low[0] - low[1]))
            }
        default: print("usage: outworks check | look <folder> <width> <b:state:t|m:fx,fy,fz,tx,ty,tz[:name]>... | time")
        }
    }
}

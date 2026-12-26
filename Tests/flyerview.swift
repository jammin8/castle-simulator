import AppKit
import Metal
import SceneKit
import simd

private typealias V3 = SIMD3<Float>

private enum Flights {
    static func ground(_ x: Float, _ z: Float) -> Float { 0.35 * sinf(x * 0.21) * cosf(z * 0.17) }

    static func cruise(_ kind: FlyerKind, _ id: Int, _ t: Float, centre: V3, radius: Float, speed: Float, start: Float = 0) -> FlyerPose {
        let a = start + t * speed / radius
        let climb = sinf(a * 2.1) * 0.10
        let at = centre + V3(cosf(a) * radius, sinf(a * 2) * radius * 0.05, sinf(a) * radius)
        let way = simd_normalize(V3(-sinf(a), climb, cosf(a)))
        let bank = -atanf(speed * speed / (radius * 9.81))
        var p = FlyerPose(id: id, kind: kind, position: at, orientation: FlyerPose.heading(way, bank: -bank))
        p.velocity = way * speed
        let beat: Float = [0.62, 0.95, 1.25][kind.rawValue]
        let cycle = (t * 0.11 + Float(id) * 0.37).truncatingRemainder(dividingBy: 1)
        let push = min(1, max(0, (cycle - 0.25) * 8)) * min(1, max(0, (0.95 - cycle) * 8))
        p.act = push > 0.05 ? .flap : .glide
        p.effort = push * 0.9
        p.phase = t * beat + Float(id) * 0.31
        p.load = 1 / cosf(bank)
        return p
    }

    static func still(_ kind: FlyerKind, _ act: FlyerAct, _ t: Float, phase: Float? = nil, effort: Float = 0, load: Float = 1, height: Float = 30, forward: V3 = V3(0, 0, 1), bank: Float = 0, speed: Float = 16) -> FlyerPose {
        let f = simd_normalize(forward)
        var p = FlyerPose(id: 1, kind: kind, position: V3(0, height, 0) + f * 0, orientation: FlyerPose.heading(f, bank: bank))
        p.act = act
        p.actTime = t
        p.effort = effort
        p.load = load
        p.phase = phase ?? t * 0.7
        p.velocity = act == .perch || act == .dead ? .zero : f * speed
        if act == .perch || act == .walk || act == .dead { p.position.y = ground(0, 0) + FlyerView.standHeight(kind) }
        return p
    }

    static func walk(_ kind: FlyerKind, _ t: Float, speed: Float) -> FlyerPose {
        let bend = sinf(t * 0.35) * 0.4
        let f = V3(sinf(bend), 0, cosf(bend))
        var at = V3.zero, s: Float = 0
        while s < t { let b = sinf(s * 0.35) * 0.4; at += V3(sinf(b), 0, cosf(b)) * speed * 0.01; s += 0.01 }
        at.y = ground(at.x, at.z) + FlyerView.standHeight(kind)
        var p = FlyerPose(id: 1, kind: kind, position: at, orientation: FlyerPose.heading(f))
        p.act = .walk
        p.velocity = f * speed
        return p
    }

    static func landing(_ kind: FlyerKind, _ t: Float) -> FlyerPose {
        let stand = FlyerView.standHeight(kind), down: Float = 3
        let x = min(1, t / down), left = 1 - x
        let far = 26 * left * left + 3 * left, high = 9 * left * left
        let at = V3(0, 0, -far)
        var p = FlyerPose(id: 1, kind: kind, position: at + V3(0, ground(at.x, at.z) + stand + high, 0))
        let pitch = -0.75 * sinf(min(1, x * 1.05) * .pi) * (0.3 + 0.7 * x)
        p.orientation = simd_quatf(angle: pitch, axis: V3(1, 0, 0))
        p.velocity = V3(0, -18 * left / down, (52 * left + 3) / down) * (t < down ? 1 : 0)
        p.act = t < down ? .flare : .perch
        p.actTime = t < down ? t : t - down
        p.effort = 0.9
        p.phase = t * 1.1
        p.load = 1.5
        return p
    }
}

private enum Light: String, CaseIterable { case moon, lightning, fire, studio }

private let tone = """
#include <metal_stdlib>
using namespace metal;
kernel void develop(texture2d<float> a [[texture(0)]], texture2d<float, access::write> b [[texture(1)]], constant float &gain [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    uint2 size = uint2(b.get_width(), b.get_height());
    if (id.x >= size.x || id.y >= size.y) return;
    float3 c = max(a.read(id).rgb, 0.0) * gain;
    c = (c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14);
    c = pow(saturate(c), 1.0 / 2.2);
    b.write(float4(c, 1.0), id);
}
"""

private final class Stage {
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue
    let scene = SCNScene()
    let eye = SCNNode()
    let renderer: SCNRenderer
    let flyers: FlyerView
    let develop: MTLComputePipelineState
    let flash = SCNNode(), fires = SCNNode()
    var w: Int, h: Int
    var color: MTLTexture!, depth: MTLTexture!, solid: MTLTexture!, out: MTLTexture!
    var gain: Float = 1
    var time = 0.0

    init(_ w: Int, _ h: Int) {
        self.w = w; self.h = h
        queue = device.makeCommandQueue()!
        develop = try! device.makeComputePipelineState(function: device.makeLibrary(source: tone, options: nil).makeFunction(name: "develop")!)
        lightValley(scene)
        let bolt = SCNLight()
        bolt.type = .directional
        bolt.color = LightScale.color(LightScale.lightningKelvin)
        flash.light = bolt
        flash.simdLook(at: V3(0.55, -0.55, 0.62))
        scene.rootNode.addChildNode(flash)
        scene.rootNode.addChildNode(fires)
        let camera = SCNCamera()
        camera.zNear = 0.2
        camera.zFar = 700
        camera.fieldOfView = 48
        eye.camera = camera
        scene.rootNode.addChildNode(eye)
        flyers = FlyerView(root: scene.rootNode)
        flyers.ground = Flights.ground
        flyers.wind = { _ in V3(4, 0, -3) }
        renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = eye
        let slab = SCNPlane(width: 400, height: 400)
        slab.widthSegmentCount = 160
        slab.heightSegmentCount = 160
        let mud = SCNMaterial()
        mud.lightingModel = .physicallyBased
        mud.diffuse.contents = NSColor(white: 0.32, alpha: 1)
        mud.roughness.contents = 0.75
        mud.metalness.contents = 0.0
        mud.shaderModifiers = [.geometry: "float2 gq = _geometry.position.xy; _geometry.position.z = 0.35 * sin(gq.x * 0.21) * cos(gq.y * 0.17);"]
        slab.materials = [mud]
        let floor = SCNNode(geometry: slab)
        floor.simdEulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(floor)
        size(w, h)
    }

    func size(_ w: Int, _ h: Int, samples: Int = 4) {
        self.w = w; self.h = h
        func make(_ f: MTLPixelFormat, _ n: Int, _ mode: MTLStorageMode, _ use: MTLTextureUsage) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            d.textureType = n > 1 ? .type2DMultisample : .type2D
            d.sampleCount = n
            d.usage = use
            d.storageMode = mode
            return device.makeTexture(descriptor: d)!
        }
        solid = make(.rgba16Float, 1, .private, [.renderTarget, .shaderRead])
        color = samples > 1 ? make(.rgba16Float, samples, .private, .renderTarget) : solid
        depth = make(.depth32Float, samples, .private, .renderTarget)
        out = make(.rgba8Unorm, 1, .shared, [.shaderWrite, .shaderRead])
    }

    func light(_ l: Light, near: V3, size: Float) {
        let moons = ["moon-key", "moon-soft"].compactMap { scene.rootNode.childNode(withName: $0, recursively: true)?.light }
        let k = l == .fire ? 0.10 : l == .lightning ? 0.5 : 1.0
        for (m, s) in zip(moons, [0.6, 0.4]) { m.intensity = LightScale.distantIntensity(LightScale.moonIlluminance * s * k * (l == .studio ? 2.2 : 1)) }
        scene.lightingEnvironment.intensity = l == .fire ? 0.35 : l == .lightning ? 1.5 : l == .studio ? 3 : 1
        scene.background.intensity = l == .lightning ? 2.4 : l == .fire ? 0.5 : 1
        flash.light!.intensity = l == .lightning ? LightScale.distantIntensity(LightScale.lightningIlluminance) : 0.01
        flash.isHidden = l != .lightning
        fires.childNodes.forEach { $0.removeFromParentNode() }
        if l == .fire {
            for (o, p) in [(V3(0.7, -0.75, 0.5), Float(1)), (V3(-0.9, -0.55, -0.4), 0.55)] {
                let n = SCNNode()
                n.light = LightScale.flame(LightScale.bonfireCandela)
                n.light!.attenuationEndDistance = CGFloat(size * 9)
                n.light!.intensity = CGFloat(16 * p * size * size)
                n.simdPosition = near + o * size
                fires.addChildNode(n)
            }
        }
        gain = [Light.moon: 1.7, .lightning: 0.42, .fire: 1.1, .studio: 1.0][l]!
    }

    func lamps(_ q: String) {
        for (n, k) in [("moon-key", "nokey"), ("moon-soft", "nosoft")] where q.contains(k) { scene.rootNode.childNode(withName: n, recursively: true)?.isHidden = true }
        for (n, k) in [("moon-key", "keybare"), ("moon-soft", "softbare")] where q.contains(k) { scene.rootNode.childNode(withName: n, recursively: true)?.light?.castsShadow = false }
    }

    func aim(_ from: V3, _ to: V3, fov: Double = 48) {
        eye.camera!.fieldOfView = fov
        eye.camera!.projectionDirection = .vertical
        eye.simdPosition = from
        eye.simdLook(at: to, up: V3(0, 1, 0), localFront: V3(0, 0, -1))
        SCNTransaction.flush()
    }

    var view: DetailView { DetailView(cameraNode: eye, drawableSize: CGSize(width: w, height: h), detailBias: 1, quality: 1) }

    @discardableResult func frame(_ keep: Bool = false) -> Double {
        SCNTransaction.flush()
        let c = queue.makeCommandBuffer()!
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = color
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = color.sampleCount > 1 ? .multisampleResolve : .store
        if color.sampleCount > 1 { p.colorAttachments[0].resolveTexture = solid }
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: c, passDescriptor: p)
        if keep {
            let e = c.makeComputeCommandEncoder()!
            e.setComputePipelineState(develop)
            e.setTexture(solid, index: 0)
            e.setTexture(out, index: 1)
            e.setBytes(&gain, length: 4, index: 0)
            e.dispatchThreadgroups(MTLSize(width: (w + 15) / 16, height: (h + 15) / 16, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            e.endEncoding()
        }
        c.commit()
        c.waitUntilCompleted()
        return (c.gpuEndTime - c.gpuStartTime) * 1000
    }

    func push(_ done: @escaping (Double) -> Void) {
        SCNTransaction.flush()
        let c = queue.makeCommandBuffer()!
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = color
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .store
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: c, passDescriptor: p)
        c.addCompletedHandler { done(($0.gpuEndTime - $0.gpuStartTime) * 1000) }
        c.commit()
    }

    func image() -> CGImage {
        frame(true)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        out.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    }

    func settle(_ seconds: Float, _ pose: (Float) -> [FlyerPose]) -> [FlyerPose] {
        let n = Int(seconds * 60)
        var last: [FlyerPose] = []
        for i in 0...n {
            time += 1.0 / 60
            last = pose(Float(i) / 60)
            flyers.update(last, time: time, view: view)
        }
        flyers.update(last, time: time + 0.0001, view: view)
        flyers.update(last, time: time + 0.0002, view: view)
        return last
    }
}

private func save(_ image: CGImage, _ path: String) {
    try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print(path)
}

private struct Shot {
    var name: String
    var pose: (Float) -> [FlyerPose]
    var from: V3, to: V3
    var fov: Double = 40
    var settle: Float = 1.5
}

private func shots(_ kind: FlyerKind) -> [Shot] {
    let s: Float = [1, 0.6, 0.42][kind.rawValue], tag = "\(kind)"
    let up = V3(0, 30, 0), stand = FlyerView.standHeight(kind)
    func fly(_ act: FlyerAct, _ phase: Float?, _ effort: Float, bank: Float = 0, load: Float = 1, _ change: ((inout FlyerPose) -> Void)? = nil) -> (Float) -> [FlyerPose] {
        { t in var p = Flights.still(kind, act, t, phase: phase, effort: effort, load: load, bank: bank); change?(&p); return [p] }
    }
    let head: V3 = [V3(0, 0.96, 4.9), V3(0, 0.66, 2.3) * 0.86, V3(0, 0.26, 1.32)][kind.rawValue], r: Float = [1.5, 0.75, 0.42][kind.rawValue]
    let faceOn = fly(.glide, 0, 0) { p in p.jaw = kind == .eagle ? 0.35 : 0.6; p.aim = p.position + V3(0, 0, 200) }
    return [
        Shot(name: "\(tag)-face", pose: faceOn, from: up + head + V3(1.7, 0.35, 1.5) * r, to: up + head - V3(0, 0.05, 0.1) * r, fov: 32),
        Shot(name: "\(tag)-rider", pose: fly(.glide, 0, 0), from: up + V3(1.15, 1.75, 1.9), to: up + V3(0, 1.32, 0.2), fov: 38),
        Shot(name: "\(tag)-mask", pose: fly(.glide, 0, 0), from: up + V3(0.33, 1.62, 1.0), to: up + V3(0, 1.49, 0.25), fov: 24),
        Shot(name: "\(tag)-side", pose: fly(.glide, 0, 0), from: up + V3(14, 2.5, 5) * s, to: up + V3(0, -0.2, 0) * s, fov: 40),
        Shot(name: "\(tag)-below", pose: fly(.flap, 0.22, 0.9), from: up + V3(6, -10, 13) * s, to: up + V3(0, 0.4, -0.5) * s, fov: 62),
        Shot(name: "\(tag)-above", pose: fly(.glide, 0, 0, bank: 0.55, load: 1.3), from: up + V3(9, 15, 14) * s, to: up, fov: 60),
        Shot(name: "\(tag)-up", pose: fly(.flap, 0.80, 0.9), from: up + V3(16, 3, 15) * s, to: up + V3(0, 0.8, 0) * s, fov: 52),
        Shot(name: "\(tag)-stand", pose: { t in [Flights.still(kind, .perch, t)] }, from: V3(9.5, 2.6, 11.5) * s, to: V3(0, stand * (kind == .dragon ? 1.35 : 1.0), 0.9 * s), fov: 50, settle: 2),
        Shot(name: "\(tag)-flank", pose: { t in [Flights.still(kind, .perch, t)] }, from: V3(16, stand / s * 0.8, 0.0) * s, to: V3(0, stand * 0.85, 0), fov: 46, settle: 2),
        Shot(name: "\(tag)-front", pose: { t in [Flights.still(kind, .perch, t)] }, from: V3(3.5, 2.2, 14) * s, to: V3(0, stand * 0.85, 0), fov: 40, settle: 2),
        Shot(name: "\(tag)-land", pose: { t in [Flights.landing(kind, t)] }, from: V3(10, 1.8, 6) * s, to: V3(0, stand * 1.3, -2.2 * s), fov: 60, settle: 2.35),
        Shot(name: "\(tag)-dead", pose: { t in [Flights.still(kind, .dead, t)] }, from: V3(9, 6, 9) * s, to: V3(0, 0.6, 0), fov: 58, settle: 2.5),
        Shot(name: "\(tag)-middle", pose: fly(.flap, 0.30, 0.8, bank: 0.3), from: up + V3(22, -12, 34) * s, to: up, fov: 50),
        Shot(name: "\(tag)-ahead", pose: fly(.flap, 0.05, 0.9), from: up + V3(6, -5, 46) * s, to: up, fov: 46),
        Shot(name: "\(tag)-astern", pose: fly(.glide, 0, 0, bank: -0.4, load: 1.2), from: up + V3(-26, 16, -30) * s, to: up, fov: 46),
        Shot(name: "\(tag)-strike", pose: fly(.strike, 0.3, 0.8), from: up + V3(12, 1.0, 9) * s, to: up + V3(0, -0.2, 0) * s, fov: 46),
        Shot(name: "\(tag)-feet", pose: fly(.glide, 0, 0), from: up + V3(4.2, -1.6, -3.6) * s, to: up + V3(0, -0.3, -1.3) * s, fov: 46),
        Shot(name: "\(tag)-rear0", pose: fly(.flap, 0.0, 0.7), from: up + V3(11, 3.6, -13) * s, to: up + V3(0.6, 0.2, 0) * s, fov: 40),
        Shot(name: "\(tag)-rear1", pose: fly(.flap, 0.25, 0.7), from: up + V3(11, 3.6, -13) * s, to: up + V3(0.6, 0.2, 0) * s, fov: 40),
        Shot(name: "\(tag)-rear2", pose: fly(.flap, 0.5, 0.7), from: up + V3(11, 3.6, -13) * s, to: up + V3(0.6, 0.2, 0) * s, fov: 40),
        Shot(name: "\(tag)-rear3", pose: fly(.flap, 0.75, 0.7), from: up + V3(11, 3.6, -13) * s, to: up + V3(0.6, 0.2, 0) * s, fov: 40),
        Shot(name: "\(tag)-far", pose: fly(.glide, 0, 0, bank: 0.3), from: up + V3(180, -24, 120) * s, to: up, fov: 48),
        Shot(name: "\(tag)-skin", pose: fly(.glide, 0, 0), from: up + V3(3.1, 1.2, 2.2) * s, to: up + V3(0.6, 0.2, 0.5) * s, fov: 44),
        Shot(name: "\(tag)-wound", pose: fly(.flap, 0.3, 0.7) { p in
            p.wingRight = 0.45; p.health = 0.4
            p.wounds = kind == .dragon ? [FlyerWound(place: V3(0.85, -0.2, 0.6), size: 0.42), FlyerWound(place: V3(0.4, 0.7, 3.2), size: 0.25)] : [FlyerWound(place: V3(0.38, -0.05, 0.35), size: 0.2)]
        }, from: up + V3(8, 1.0, 6) * s, to: up, fov: 46),
    ]
}

private let folder = "Build/Flyers/out"

private func pictures(_ kinds: [FlyerKind], _ names: [String], _ lights: [Light], _ w: Int, _ h: Int, _ to: String) {
    let clock = CACurrentMediaTime()
    FlyerView.prepare(kinds)
    print(String(format: "models %.2f s", CACurrentMediaTime() - clock))
    let stage = Stage(w, h)
    for kind in kinds {
        for shot in shots(kind) where names.contains(where: { shot.name.hasSuffix("-" + $0) }) {
            stage.flyers.reset()
            stage.aim(shot.from, shot.to, fov: shot.fov)
            let poses = stage.settle(shot.settle, shot.pose)
            for l in lights {
                stage.light(l, near: poses[0].position, size: FlyerView.wingspan(kind) * 0.42)
                stage.frame()
                save(stage.image(), "\(to)/\(shot.name)-\(l.rawValue).png")
            }
            print("  triangles", stage.flyers.triangles, "draws", stage.flyers.draws)
        }
    }
}

private func strip(_ kind: FlyerKind, _ name: String, _ light: Light, _ pose: (Float) -> FlyerPose, _ times: [Float], from: V3, to: V3, fov: Double, follow: Bool = false) {
    let w = 640, h = 420
    let stage = Stage(w, h)
    let cols = 4, rows = (times.count + cols - 1) / cols
    let g = CGContext(data: nil, width: w * cols, height: h * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    var t: Float = 0
    for (i, stop) in times.enumerated() {
        while t < stop {
            t += 1.0 / 60
            stage.time += 1.0 / 60
            let p = pose(t)
            let o = follow ? p.position : .zero
            stage.aim(from + o, to + o, fov: fov)
            stage.flyers.update([p], time: stage.time, view: stage.view)
        }
        stage.light(light, near: pose(t).position, size: FlyerView.wingspan(kind) * 0.42)
        g.draw(stage.image(), in: CGRect(x: i % cols * w, y: (rows - 1 - i / cols) * h, width: w, height: h))
    }
    save(g.makeImage()!, "\(folder)/\(kind)-\(name).png")
}

private func motions(_ kinds: [FlyerKind], _ which: [String]) {
    FlyerView.prepare(kinds)
    for kind in kinds {
        let s: Float = [1, 0.6, 0.42][kind.rawValue]
        if which.contains("beat") {
            strip(kind, "beat", .studio, { t in Flights.still(kind, .flap, t, phase: t * 0.5, effort: 0.95) }, (0..<8).map { 2 + Float($0) * 0.25 }, from: V3(15, 33.5 - 30 * 0, 20) * V3(s, 1, s), to: V3(0, 30, 0), fov: 60)
        }
        if which.contains("land") {
            strip(kind, "land", .studio, { t in Flights.landing(kind, t) }, [1.4, 1.9, 2.3, 2.6, 2.85, 3.0, 3.3, 4.2], from: V3(17, 4, 9) * s, to: V3(0, 3.2 * s, -4 * s), fov: 62)
        }
        if which.contains("walk") {
            strip(kind, "walk", .studio, { t in Flights.walk(kind, t, speed: 1.9 * sqrtf(s)) }, (0..<8).map { 1.5 + Float($0) * 0.18 }, from: V3(12, 2.6, 5) * s, to: V3(0, 0, 0), fov: 48, follow: true)
        }
        if which.contains("fall") {
            strip(kind, "fall", .studio, { t in
                var p = Flights.still(kind, .fall, t, height: 60 - 12 * t)
                p.orientation = simd_quatf(angle: t * 0.9, axis: simd_normalize(V3(0.6, 0.3, 0.7)))
                p.velocity = V3(0, -16, 5)
                return p
            }, (0..<4).map { 1 + Float($0) * 0.4 }, from: V3(16, 5, 15) * s, to: .zero, fov: 60, follow: true)
        }
    }
}

private func slide(_ kinds: [FlyerKind]) -> Int {
    FlyerView.prepare(kinds)
    var failures = 0
    let root = SCNNode()
    for kind in kinds {
        for (label, length, pose) in [("walk", Float(9), { (t: Float) in Flights.walk(kind, t, speed: 1.6 * sqrtf(FlyerView.standHeight(kind) / 2.72)) }), ("landing", 5, { (t: Float) in Flights.landing(kind, t) }), ("perch", 3, { (t: Float) in Flights.still(kind, .perch, t) })] {
            let view = FlyerView(root: root)
            view.ground = Flights.ground
            view.wind = { _ in V3(4, 0, 0) }
            var held: [Int: V3] = [:], worst: Float = 0, sink: Float = 0, planted = 0
            var t: Float = 0
            while t < length {
                t += 1.0 / 60
                view.update([pose(t)], time: Double(t), view: .fallback)
                for (i, f) in view.feet(1).enumerated() {
                    if f.planted {
                        planted += 1
                        if let h = held[i] { worst = max(worst, simd_distance(h, f.place)) } else { held[i] = f.place }
                        sink = max(sink, abs(f.place.y - Flights.ground(f.place.x, f.place.z)))
                    } else { held[i] = nil }
                }
            }
            let ok = worst < 0.02 && planted > 60
            if !ok { failures += 1 }
            print(ok ? "ok  " : "FAIL", kind, label, String(format: "worst planted-foot drift %.4f m, ground error %.3f m, planted samples %d", worst, sink, planted))
        }
    }
    return failures
}

private func pops(_ kinds: [FlyerKind], control: Bool) {
    FlyerView.prepare(kinds)
    let w = 480, h = 300
    for kind in kinds {
        for (label, count) in control ? [("control", 300)] : [("slow", 600), ("fast", 150)] {
            let stage = Stage(w, h)
            stage.light(.moon, near: .zero, size: 10)
            stage.scene.background.contents = NSColor.black
            stage.gain = 9
            stage.scene.rootNode.childNodes.filter { $0.geometry is SCNPlane }.forEach { $0.isHidden = true }
            var before: [UInt8] = [], steps: [(Float, Float)] = []
            let near = FlyerView.wingspan(kind) * 0.55
            for i in 0..<count {
                let d = 900 * powf(near / 900, Float(i) / Float(count - 1))
                stage.time += 1.0 / 60
                let p = Flights.still(kind, .glide, 1)
                if control { stage.flyers.forceLevel = d > 120 ? 3 : 0 }
                stage.aim(p.position + simd_normalize(V3(1, 0.35, 0.8)) * d, p.position, fov: 40)
                stage.flyers.update([p], time: stage.time, view: stage.view)
                stage.frame(true)
                var now = [UInt8](repeating: 0, count: w * h * 4)
                stage.out.getBytes(&now, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                if !before.isEmpty {
                    var sum = 0, lit = 0
                    for k in stride(from: 1, to: now.count, by: 4) { sum += abs(Int(now[k]) - Int(before[k])); lit += now[k] > 3 ? 1 : 0 }
                    steps.append((d, Float(sum) / Float(max(12, lit))))
                }
                before = now
            }
            var worst: (Float, Float, Float) = (0, 0, 0)
            for i in 6..<(steps.count - 6) {
                let around = (i - 6...i + 6).map { steps[$0].1 }.sorted()[6]
                let jump = steps[i].1 / max(around, 0.08)
                if jump > worst.0 { worst = (jump, steps[i].0, steps[i].1) }
            }
            print(kind, label, String(format: "largest single-frame change %.1f times its neighbours at %.0f m (%.2f grey levels per lit pixel)", worst.0, worst.1, worst.2))
        }
    }
}

private struct Doom {
    let kind: FlyerKind
    let hits: [(Float, V3, Float)], killed: Float
    var at: V3, v: V3, bank: Float = 0, pitch: Float = 0, touch: Float = 0, t: Float = 0, landed: Float = -1
    let belly: Float, area: Float, mass: Float

    init(_ kind: FlyerKind, high: Float = 38) {
        self.kind = kind
        let s: Float = [1, 0.6, 0.42][kind.rawValue]
        hits = [(1.0, V3(0.85, -0.2, 0.6) * s, 0.10), (1.8, V3(0.4, 0.7, 3.2) * s, 0.14), (2.6, V3(-0.6, 0.1, 0.2) * s, 0.17)]
        killed = 2.6
        belly = [1.6, 0.9, 0.7][kind.rawValue]; area = [90, 26, 13][kind.rawValue]; mass = [4200, 620, 190][kind.rawValue]
        at = V3(0, high, 0); v = V3(0, 0, [19, 16, 14][kind.rawValue])
    }

    mutating func step() -> FlyerPose {
        let dt: Float = 1.0 / 60
        t += dt
        if t < killed { at += v * dt } else if landed < 0 {
            let q = simd_length(v)
            v -= simd_normalize(v) * min(q, 0.5 * 1.2 * q * q * area * 0.35 / mass * dt)
            v.y -= 9.81 * dt
            bank += 1.1 * dt; pitch = max(-1.1, pitch - 0.7 * dt)
            at += v * dt
            let floor = Flights.ground(at.x, at.z)
            if at.y <= floor + belly * 0.6 { at.y = floor + belly * 0.6; v = .zero; landed = t }
        } else {
            bank -= min(1.5, max(-1.5, bank * 3)) * dt; pitch -= min(1.5, max(-1.5, pitch * 3)) * dt
            touch = min(1, touch + dt * 3)
        }
        var p = FlyerPose(id: 1, kind: kind, position: at + V3(0, touch * (FlyerView.standHeight(kind) - belly), 0), orientation: simd_quatf(angle: -pitch, axis: V3(1, 0, 0)) * simd_quatf(angle: bank, axis: V3(0, 0, 1)))
        p.velocity = v
        p.act = t < killed ? .flap : landed < 0 ? .fall : .dead
        p.actTime = t < killed ? t : landed < 0 ? t - killed : t - landed
        p.phase = t * [0.62, 0.95, 1.25][kind.rawValue]
        p.effort = t < killed ? 0.7 : 0
        for h in hits where t >= h.0 { p.wounds.append(FlyerWound(place: h.1, size: FlyerView.standHeight(kind) * h.2)) }
        p.wingRight = t < 1.8 ? 1 : 0.65
        p.wingLeft = t < 2.6 ? 1 : 0.8
        p.health = t < 1 ? 1 : t < 1.8 ? 0.7 : t < 2.6 ? 0.35 : 0
        p.floor = Flights.ground(at.x, at.z)
        return p
    }
}

private func across85(_ kinds: [FlyerKind], _ to: String) {
    FlyerView.prepare(kinds)
    for kind in kinds {
        let stage = Stage(900, 560)
        stage.light(.studio, near: .zero, size: 10)
        var last = -1, shot = 0
        for i in 0..<760 {
            let d: Float = 38 + Float(i) * 0.12, t = Float(i) / 60
            var p = Flights.still(kind, .flap, 1 + t, effort: 0.6)
            p.phase = t * 0.62
            stage.time += 1.0 / 60
            stage.aim(p.position + simd_normalize(V3(1, 0.35, 0.8)) * d, p.position, fov: 18)
            stage.flyers.update([p], time: stage.time, view: stage.view)
            let n = stage.flyers.triangles
            if last >= 0 && n != last && shot == 0 { shot = 1; print(kind, "change starts at", d, "m,", last, "->", n) }
            if shot > 0 {
                if shot <= 8 { save(stage.image(), "\(to)/\(kind)-switch-\(shot).png") }
                if shot % 6 == 1 && shot < 48 { save(stage.image(), "\(to)/\(kind)-slow-\(shot / 6).png") }
                shot += 1
            }
            last = n
        }
    }
}

private func doom(_ kinds: [FlyerKind], _ to: String) {
    FlyerView.prepare(kinds)
    let w = 640, h = 420
    for kind in kinds {
        let s: Float = [1, 0.6, 0.42][kind.rawValue]
        for watched in [false, true] {
            let stage = Stage(watched ? 900 : w, watched ? 560 : h)
            stage.light(watched ? .studio : .moon, near: .zero, size: 10)
            if !watched {
                stage.scene.background.contents = NSColor.black
                stage.gain = 9
                stage.scene.rootNode.childNodes.filter { $0.geometry is SCNPlane }.forEach { $0.isHidden = true }
            }
            var d = Doom(kind), before: [UInt8] = [], steps: [(Float, Float)] = [], marks: [Float] = [], stops: [Float] = [0.95, 1.02, 1.3, 2.2, 2.62, 3.0, 3.6, 4.4], shot = 0
            for i in 0..<900 {
                let p = d.step()
                if i == 0 { for _ in 0..<60 { stage.time += 1.0 / 60; stage.flyers.update([p], time: stage.time, view: stage.view) } }
                if d.landed > 0, marks.isEmpty { marks = [d.landed]; stops = stops.filter { $0 < d.landed - 0.1 } + [-0.1, 0.05, 0.2, 0.5, 1, 2, 4].map { d.landed + $0 }.filter { $0 > d.t } }
                stage.time += 1.0 / 60
                var eye = p.position + V3(15, 4, 13) * s * 0.9
                if watched { eye.y = max(eye.y, 2.5) }
                stage.aim(eye, p.position, fov: 48)
                stage.flyers.update([p], time: stage.time, view: stage.view)
                if watched {
                    if let n = stops.first, d.t >= n { stops.removeFirst(); shot += 1; save(stage.image(), "\(to)/\(kind)-doom-\(String(format: "%02d", shot)).png") }
                } else {
                    stage.frame(true)
                    var now = [UInt8](repeating: 0, count: w * h * 4)
                    stage.out.getBytes(&now, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                    if !before.isEmpty {
                        var sum = 0, lit = 0
                        for k in stride(from: 1, to: now.count, by: 4) { sum += abs(Int(now[k]) - Int(before[k])); lit += now[k] > 3 ? 1 : 0 }
                        steps.append((d.t, Float(sum) / Float(max(12, lit))))
                    }
                    before = now
                }
                if d.landed > 0, d.t > d.landed + 4.2 { break }
            }
            if !watched {
                var found: [(Float, Float, Float)] = []
                for i in 6..<(steps.count - 6) {
                    let around = (i - 6...i + 6).map { steps[$0].1 }.sorted()[6]
                    found.append((steps[i].1 / max(around, 0.4), steps[i].0, steps[i].1))
                }
                print(kind, "killed 2.60, impact", String(format: "%.2f:", d.landed), found.sorted { $0.0 > $1.0 }.prefix(7).map { String(format: "%.1fx at %.2f (%.1f)", $0.0, $0.1, $0.2) }.joined(separator: ", "))
            }
        }
    }
}

private func timing() {
    FlyerView.prepare()
    let env = ProcessInfo.processInfo.environment
    let scale = Double(env["SCALE"] ?? "1")!, pictures = Int(env["PICTURES"] ?? "70")!, wantedViews = env["VIEWS"]?.split(separator: ",").map(String.init)
    let herd = env["KINDS"]?.split(separator: ",").map(String.init)
    let wide = Int(2842 * scale), high = Int(1727 * scale)
    let stage = Stage(wide, high)
    stage.size(wide, high, samples: 1)
    if let q = env["LAMPS"] { stage.lamps(q) }
    func flock(_ t: Float) -> [FlyerPose] { whole(t).filter { p in herd.map { $0.contains("\(p.kind)") } ?? true } }
    func whole(_ t: Float) -> [FlyerPose] {
        [Flights.cruise(.dragon, 1, t, centre: V3(-6, 34, 0), radius: 26, speed: 17)]
            + (0..<3).map { Flights.cruise(.herald, 2 + $0, t, centre: V3(18, 28 + Float($0) * 4, -8), radius: 22, speed: 15, start: Float($0) * 2.1) }
            + (0..<3).map { Flights.cruise(.eagle, 6 + $0, t, centre: V3(-20, 30 + Float($0) * 3, 12), radius: 20, speed: 15, start: Float($0) * 1.6) }
    }
    let door = DispatchSemaphore(value: 3), lock = NSLock()
    stage.frame()
    for (name, from, to) in [("far", V3(0, 60, 220), V3(0, 30, 0)), ("middle", V3(0, 34, 78), V3(0, 32, 0)), ("close", V3(24, 34, 26), V3(-4, 33, 6)), ("filling", V3.zero, V3.zero)] where wantedViews.map({ $0.contains(name) }) ?? true {
        stage.light(.moon, near: .zero, size: 10)
        var spent: [[Double]] = [[], []], cpu: [Double] = []
        var tris = 0, draws = 0
        for round in 0..<4 {
            let shown = round % 2 == 0
            stage.flyers.hidden = !shown
            for i in 0..<pictures {
                let t = Float(i + round / 2 * pictures) / 60 + 1
                stage.time += 1.0 / 60
                let poses = flock(t)
                if name == "filling" {
                    let p = poses.first?.position ?? .zero
                    stage.aim(p + V3(7, -5, 11), p)
                } else {
                    stage.aim(from, to)
                }
                door.wait()
                let begin = CACurrentMediaTime()
                stage.flyers.update(poses, time: stage.time, view: stage.view)
                if shown && i >= 20 { cpu.append((CACurrentMediaTime() - begin) * 1000); tris = max(tris, stage.flyers.triangles); draws = max(draws, stage.flyers.draws) }
                stage.push { ms in
                    if i >= 20 { lock.withLock { spent[shown ? 0 : 1].append(ms) } }
                    door.signal()
                }
            }
            for _ in 0..<3 { door.wait() }
            for _ in 0..<3 { door.signal() }
        }
        func at(_ v: [Double], _ q: Double) -> Double { v.sorted()[min(v.count - 1, Int(Double(v.count) * q))] }
        let (a, b) = (spent[0], spent[1])
        print(env["TAG"] ?? "", terminator: " ")
        print(String(format: "%@ flyers median %.2f ms, p95 %.2f ms (with %.2f / %.2f, without %.2f / %.2f, %d pictures each), CPU pose %.2f ms, triangles %d, draws %d", name, at(a, 0.5) - at(b, 0.5), at(a, 0.95) - at(b, 0.95), at(a, 0.5), at(a, 0.95), at(b, 0.5), at(b, 0.95), a.count, at(cpu, 0.5), tris, draws))
    }
}

@main struct Main {
    static func main() {
        let a = Array(CommandLine.arguments.dropFirst())
        setvbuf(stdout, nil, _IOLBF, 0)
        func list(_ i: Int, _ d: String) -> [String] { (a.count > i ? a[i] : d).split(separator: ",").map(String.init) }
        let kinds = list(1, "dragon,herald,eagle").compactMap { n in FlyerKind.allCases.first { "\($0)" == n } }
        switch a.first ?? "slide" {
        case "shots": pictures(kinds, list(2, "face,side"), list(3, "studio").compactMap(Light.init), a.count > 4 ? Int(a[4])! : 1200, a.count > 5 ? Int(a[5])! : 780, a.count > 6 ? a[6] : folder)
        case "motion": motions(kinds, list(2, "beat"))
        case "time": timing()
        case "load":
            let t = CACurrentMediaTime()
            FlyerView.prepare()
            print(String(format: "load %.2f s", CACurrentMediaTime() - t))
        case "switch": across85(kinds, a.count > 2 ? a[2] : folder)
        case "doom": doom(kinds, a.count > 2 ? a[2] : folder)
        case "pops": pops(kinds, control: a.count > 2)
        default: exit(Int32(slide(kinds)))
        }
    }
}

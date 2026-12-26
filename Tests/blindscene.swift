import AppKit
import Metal
import SceneKit
import simd

final class BlindScene {
    struct Place { var name: String; var people: Int; var spot: SIMD3<Float>; var heading: Float; var scale: Float; var kind = 0; var seed: UInt32 = 0 }
    static let build: [Float] = [1.05, 0.79, 1.02, 1.0, 1.05, 0.77]
    static let lights = ["moon", "fire", "shade"], sides = ["front", "side", "back"], distances: [Float] = [3, 8, 15]
    static let wide = 1440, high = 900
    static let men: [(String, Int, Float, Float, Float)] = [
        ("goblin with bare arms", 1, -1.50, 0, 0.79), ("dwarf with beard", 5, -0.50, 0, 0.77), ("man in helmet and mail, cloak", 3, 0.50, 0, 1.0), ("clansman in a hood", 2, 1.50, 0, 1.02),
        ("orc in plate", 0, -1.95, -1.25, 1.05), ("elf with long hair", 4, -1.0, -1.25, 1.05), ("man bareheaded", 3, 0.0, -1.25, 1.0), ("clansman with fur and bare arms", 2, 1.0, -1.25, 1.02),
    ]

    let device: MTLDevice, queue: MTLCommandQueue, scene = SCNScene(), eye = SCNNode(), renderer: SCNRenderer
    let color: MTLTexture, many: MTLTexture, depth: MTLTexture
    private let fire = SCNNode(), bowl = SCNNode()
    private(set) var moon = SIMD3<Float>(0, 0, 1)

    init(device: MTLDevice, queue: MTLCommandQueue) {
        self.device = device
        self.queue = queue
        func make(_ format: MTLPixelFormat, _ count: Int, _ mode: MTLStorageMode) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: Self.wide, height: Self.high, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = mode
            if count > 1 { d.textureType = .type2DMultisample; d.sampleCount = count; d.usage = .renderTarget }
            return device.makeTexture(descriptor: d)!
        }
        color = make(.bgra8Unorm_srgb, 1, .shared)
        many = make(.bgra8Unorm_srgb, 4, .private)
        depth = make(.depth32Float, 4, .private)
        renderer = SCNRenderer(device: device, options: nil)
        lightValley(scene)
        let ground = SCNPlane(width: 320, height: 320), dirt = SCNMaterial()
        dirt.lightingModel = .physicallyBased
        dirt.diffuse.contents = NSColor(srgbRed: 0.27, green: 0.25, blue: 0.21, alpha: 1)
        dirt.roughness.contents = 0.85
        ground.materials = [dirt]
        let floor = SCNNode(geometry: ground)
        floor.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(floor)
        eye.camera = SCNCamera()
        eye.camera!.fieldOfView = 42
        eye.camera!.zNear = 0.2
        eye.camera!.zFar = 900
        eye.camera!.wantsHDR = false
        scene.rootNode.addChildNode(eye)
        fire.light = LightScale.flame(80)
        scene.rootNode.addChildNode(fire)
        bowl.light = LightScale.flame(80)
        scene.rootNode.addChildNode(bowl)
        renderer.scene = scene
        renderer.pointOfView = eye
        var to = SIMD3<Float>(0, 0, 1)
        scene.rootNode.enumerateHierarchy { n, _ in if let l = n.light, l.type == .directional, l.castsShadow { to = -n.simdWorldFront } }
        moon = to
    }

    func set(light: String, side: String, distance: Float) -> [Place] {
        let flat = simd_normalize(SIMD3<Float>(moon.x, 0, moon.z)), ahead = light == "moon" ? flat : -flat, right = SIMD3<Float>(ahead.z, 0, -ahead.x)
        let turn: Float = side == "front" ? 0 : side == "side" ? .pi / 2 : .pi
        fire.isHidden = light != "fire"
        bowl.isHidden = true
        fire.simdPosition = ahead * 1.6 - right * 1.9 + SIMD3<Float>(0, 1.5, 0)
        eye.simdPosition = ahead * distance + right * 0.15 + SIMD3<Float>(0, 1.65, 0)
        eye.simdLook(at: SIMD3<Float>(0, 1.1, 0), up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
        return Self.men.map { m in Place(name: m.0, people: m.1, spot: right * m.2 + ahead * m.3, heading: atan2(ahead.x, ahead.z) + turn, scale: m.4) }
    }

    static func seed(_ id: Int) -> UInt32 { UInt32(id) &* 2654435761 }

    func five(light: String) -> [Place] {
        let base = set(light: light, side: "front", distance: 8)[0], ahead = way(light), right = SIMD3<Float>(ahead.z, 0, -ahead.x)
        return (0 ..< 5).map { i in
            let along: Float = (Float(i) - 2) * 0.8
            return Place(name: "man \(i + 1)", people: 3, spot: right * along, heading: base.heading, scale: 1.0, kind: 0, seed: Self.seed(101 + i))
        }
    }

    func thirty(light: String) -> [Place] {
        let base = set(light: light, side: "front", distance: 25)[0], ahead = way(light), right = SIMD3<Float>(ahead.z, 0, -ahead.x)
        bowl.isHidden = light != "fire"
        bowl.simdPosition = ahead * 1.6 + right * 2.1 + SIMD3<Float>(0, 1.5, 0)
        return (0 ..< 30).map { i in
            let row = i / 6, people = (i + 2 * row) % 6, s = Self.seed(201 + i), h = (s ^ (s >> 15)) &* 2246822519
            let a = Float(h & 255) / 255 - 0.5, b = Float((h >> 8) & 255) / 255 - 0.5, c = Float((h >> 16) & 255) / 255 - 0.5
            let along: Float = (Float(i % 6) - 2.5) * 0.95 + a * 0.5, back: Float = -Float(row) * 1.3 + b * 0.5
            return Place(name: "one of thirty", people: people, spot: right * along + ahead * back, heading: base.heading + c * 0.8, scale: Self.build[people], kind: (i + row) % 3, seed: s)
        }
    }

    private func way(_ light: String) -> SIMD3<Float> {
        let flat = simd_normalize(SIMD3<Float>(moon.x, 0, moon.z))
        return light == "moon" ? flat : -flat
    }

    func frame(_ time: Double) {
        SCNTransaction.flush()
        let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = many
        p.colorAttachments[0].resolveTexture = color
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: Self.wide, height: Self.high), commandBuffer: c, passDescriptor: p)
        c.commit()
        c.waitUntilCompleted()
    }

    func settle() { for i in 0 ..< 40 { frame(1 + Double(i) / 60) } }

    func save(_ path: String) {
        var raw = [UInt8](repeating: 0, count: Self.wide * Self.high * 4)
        color.getBytes(&raw, bytesPerRow: Self.wide * 4, from: MTLRegionMake2D(0, 0, Self.wide, Self.high), mipmapLevel: 0)
        for i in stride(from: 0, to: raw.count, by: 4) { raw.swapAt(i, i + 2); raw[i + 3] = 255 }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Self.wide, pixelsHigh: Self.high, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: Self.wide * 4, bitsPerPixel: 32)!
        memcpy(rep.bitmapData!, raw, raw.count)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }

    static func name(_ light: String, _ side: String, _ distance: Float) -> String { "\(light)-\(side)-" + (distance < 10 ? "0" : "") + "\(Int(distance)).png" }
}

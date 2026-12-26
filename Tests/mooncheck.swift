import AppKit
import Metal
import SceneKit
import simd

private let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
private let wide = 1421, high = 863

private func bumps() -> CGImage {
    var out = [UInt8](repeating: 255, count: 64 * 64 * 4)
    for y in 0..<64 { for x in 0..<64 {
        let n = simd_normalize(SIMD3<Float>(sin(Float(x) * 0.6) * 0.7, cos(Float(y) * 0.5) * 0.7, 1))
        for k in 0..<3 { out[(y * 64 + x) * 4 + k] = UInt8((n[k] * 0.5 + 0.5) * 255) }
    } }
    return CGImage(width: 64, height: 64, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 256, space: CGColorSpace(name: CGColorSpace.linearSRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(out) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}

private var spent = 0.0

private func picture(_ dark: Bool, _ close: Bool = false) -> [SIMD4<Float16>] {
    let scene = SCNScene(), eye = SCNNode(), lamp = SCNNode(), light = SCNLight()
    let kinds: [SCNMaterial.LightingModel] = [.physicallyBased, .blinn, .phong, .lambert]
    func look(_ k: Int, _ thin: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = kinds[k % 4]
        m.diffuse.contents = NSColor(srgbRed: 0.6, green: 0.55, blue: 0.5, alpha: 1)
        if kinds[k % 4] == .physicallyBased { m.roughness.contents = 0.25; m.metalness.contents = k > 3 ? 1.0 : 0.0 } else { m.specular.contents = NSColor.white; m.shininess = 0.4 }
        m.normal.contents = bumps()
        m.isDoubleSided = thin
        var parts: [SCNShaderModifierEntryPoint: String] = [.surface: MoonRead.merge("")]
        if thin { parts[.lightingModel] = "_lightingContribution.diffuse += _light.intensity.rgb * _light._att * (0.3 * abs(dot(_surface.normal, _light.direction)) + 0.2);\n" }
        m.shaderModifiers = parts
        return m
    }
    func add(_ g: SCNGeometry, _ m: SCNMaterial, _ at: SIMD3<Float>, _ turn: SIMD3<Float> = .zero) {
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.simdPosition = at
        n.simdEulerAngles = turn
        scene.rootNode.addChildNode(n)
    }
    add(SCNBox(width: 120, height: 1, length: 120, chamferRadius: 0), look(0), SIMD3(0, -0.5, 0))
    for k in 0..<8 {
        let x = Float(k) * 2.4 - 8.4
        add(SCNSphere(radius: 0.9), look(k), SIMD3(x, 0.9, 0))
        add(SCNBox(width: 1.4, height: 3, length: 1.4, chamferRadius: 0), look(k), SIMD3(x, 1.5, -4), SIMD3(0, Float(k) * 0.4, 0))
        add(SCNCylinder(radius: 0.5, height: 2), look(k), SIMD3(x, 1, 3), SIMD3(0.3, 0, 0.4))
        add(SCNPlane(width: 1.2, height: 1.6), look(k, true), SIMD3(x + 1.2, 0.8, 1.6), SIMD3(0, Float(k) * 0.8, 0))
    }
    eye.camera = SCNCamera()
    eye.camera!.fieldOfView = 50
    eye.camera!.zFar = 300
    eye.simdPosition = close ? SIMD3(3, 1.6, 5) : SIMD3(0, 6, 14)
    eye.simdLook(at: SIMD3(0, 0.8, -1), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    light.type = .directional
    light.intensity = 2000
    light.castsShadow = true
    light.shadowMode = .forward
    light.shadowCascadeCount = 3
    light.shadowMapSize = CGSize(width: 2048, height: 2048)
    light.shadowCascadeSplittingFactor = 0.55
    light.shadowBias = 1
    light.shadowSampleCount = 16
    light.shadowRadius = 6
    light.maximumShadowDistance = 240
    light.shadowColor = NSColor(white: 0, alpha: dark ? 1 : 0.8)
    lamp.light = light
    lamp.simdLook(at: -simd_normalize(SIMD3(-0.80, 0.50, 0.33)), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    scene.rootNode.addChildNode(eye)
    scene.rootNode.addChildNode(lamp)
    scene.background.contents = NSColor.black
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: wide, height: high, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]
    d.storageMode = .shared
    let paint = device.makeTexture(descriptor: d)!, painter = SCNRenderer(device: device, options: nil)
    painter.scene = scene
    painter.pointOfView = eye
    painter.autoenablesDefaultLighting = false
    SCNTransaction.flush()
    for k in 0..<2 {
        let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = paint
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .store
        painter.render(atTime: Double(k), viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
        c.commit()
        c.waitUntilCompleted()
        spent = (c.gpuEndTime - c.gpuStartTime) * 1000
    }
    var raw = [SIMD4<Float16>](repeating: .zero, count: wide * high)
    paint.getBytes(&raw, bytesPerRow: wide * 8, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0)
    return raw
}

private func full() { (MoonRead.shared, MoonRead.all, MoonRead.graze, MoonRead.first) = (false, true, false, Array(0..<16)) }
private func five() { (MoonRead.shared, MoonRead.all, MoonRead.graze, MoonRead.first) = (false, true, false, [0, 8, 11, 12, 15]) }
private func skip() { five(); MoonRead.all = false }
private func four() { skip(); MoonRead.shared = true }

@main
enum MoonCheck {
    static func main() {
        var wrong = 0
        func compare(_ name: String, _ real: [SIMD4<Float16>], _ new: [SIMD4<Float16>], _ limit: Float, _ share: Int, _ bound: Bool) {
            var off = 0, seen = 0, most: Float = 0, lit = 0
            for i in real.indices {
                let a = SIMD4<Float>(real[i]), b = SIMD4<Float>(new[i])
                if a.x > 0.001 { lit += 1 }
                guard a != b else { continue }
                off += 1
                let part = simd_reduce_max(simd_abs(a - b)) / max(0.02, a.max())
                most = max(most, part)
                if part > 0.02 { seen += 1 }
            }
            print(String(format: "  %@: %d of %d lit pixels differ at all, %d by over 2 %%, largest %.2f %%, %.2f ms", name.padding(toLength: 34, withPad: " ", startingAt: 0), off, lit, seen, most * 100, spent))
            if bound, most > limit || off * share > lit { wrong += 1 }
            if lit < 100_000 { print("  hardly anything drawn"); wrong += 1 }
        }
        for close in [false, true] { for dark in [true, false] {
            print("moon \(close ? "near" : "from above"), shadow \(dark ? "full" : "0.8")")
            full(); let real = picture(dark, close)
            compare("all sixteen, again", real, picture(dark, close), 0, 1, true)
            five(); let now = picture(dark, close)
            compare("five first", real, now, 1, 1, false)
            skip(); let away = picture(dark, close)
            compare("facing away skipped, against five", now, away, 0.02, 100, true)
            four()
            let edge = picture(dark, close)
            compare("edge from the map, shared by four", real, edge, 1, 1, false)
            var was = 0.0, new = 0.0, over = 0, lit = 0
            for (a, b) in zip(real, edge) where a.x > 0.001 || b.x > 0.001 {
                lit += 1; was += Double(a.x); new += Double(b.x)
                if b.x > a.x + 0.02, a.x > 0.001, b.x > a.x * 2 { over += 1 }
            }
            print(String(format: "  light in all %.4f of the fixed blur, %.2f %% twice as bright", new / was, Double(over) * 100 / Double(lit)))
            if abs(new / was - 1) > 0.02 { print("  the edge changes the light"); wrong += 1 }
        } }
        print("mooncheck: \(wrong) wrong")
        exit(wrong == 0 ? 0 : 1)
    }
}

import AppKit
import Foundation
import ImageIO
import Metal
import SceneKit
import UniformTypeIdentifiers
import simd

private func save(_ image: CGImage, _ path: String) {
    let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(out, image, nil)
    guard CGImageDestinationFinalize(out) else { fatalError("write \(path)") }
}

#if SCANS_PACK
private func plane(_ dir: String, _ name: String, _ size: Int, _ channels: Int) -> [Float]? {
    for kind in ["png", "jpg"] {
        let url = URL(fileURLWithPath: "\(dir)/\(name).\(kind)")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let raw = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
        let grey = raw.colorSpace?.model == .monochrome
        let space = grey ? CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)! : CGColorSpace(name: CGColorSpace.sRGB)!
        let image = raw.copy(colorSpace: space) ?? raw
        let width = grey ? 1 : 4
        let info = grey ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 16, bytesPerRow: size * width * 2, space: space, bitmapInfo: info | CGBitmapInfo.byteOrder16Little.rawValue)!
        context.interpolationQuality = raw.width == size ? .none : .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        let pixels = context.data!.assumingMemoryBound(to: UInt16.self)
        var out = [Float](repeating: 0, count: size * size * channels)
        for i in 0..<size * size {
            for c in 0..<channels { out[i * channels + c] = Float(pixels[i * width + min(c, width - 1)]) / 65535 }
        }
        return out
    }
    return nil
}

private func decode(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : powf((x + 0.055) / 1.055, 2.4) }
private func encode(_ x: Float) -> Float { x <= 0.0031308 ? x * 12.92 : 1.055 * powf(x, 1 / 2.4) - 0.055 }
private let light = SIMD3<Float>(0.2126, 0.7152, 0.0722)

private func write(_ pixels: [Float], _ size: Int, _ channels: Int, _ path: String) {
    let alpha = channels == 4
    var bytes = [UInt8](repeating: 255, count: size * size * 4)
    for i in 0..<size * size {
        for c in 0..<channels { bytes[i * 4 + c] = UInt8(max(0, min(255, (pixels[i * channels + c] * 255).rounded()))) }
    }
    save(CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: alpha ? CGImageAlphaInfo.last.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!, path)
}

private func blurred(_ source: [Float], _ size: Int, _ reach: Int) -> [Float] {
    var from = source
    for vertical in [false, true] {
        var to = from
        let span = Float(reach * 2 + 1)
        for line in 0..<size {
            func at(_ k: Int) -> Int { let w = (k + size) % size; return vertical ? w * size + line : line * size + w }
            var sum: Float = 0
            for k in -reach...reach { sum += from[at(k)] }
            for k in 0..<size {
                to[at(k)] = sum / span
                sum += from[at(k + reach + 1)] - from[at(k - reach)]
            }
        }
        from = to
    }
    return from
}

@main
private enum Pack {
    static func main() {
        let a = CommandLine.arguments
        let dir = a[1], out = a[2], size = Int(a[3])!
        let goal = a[4].split(separator: ",").map { Float($0)! }, tone = Float(a[5])!, flat = Float(a[6])!
        try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let count = size * size
        guard var color = plane(dir, "color", size, 3), let normal = plane(dir, "normal", size, 3), var rough = plane(dir, "rough", size, 1), var height = plane(dir, "height", size, 1) else { fatalError("missing maps in \(dir)") }
        var grey = [Float](repeating: 0, count: count)
        for i in 0..<count {
            for c in 0..<3 { color[i * 3 + c] = decode(color[i * 3 + c]) }
            grey[i] = color[i * 3] * light.x + color[i * 3 + 1] * light.y + color[i * 3 + 2] * light.z
        }
        let cover = plane(dir, "opacity", size, 1)
        let kept = cover?.reduce(0, +) ?? Float(count)
        if let cover {
            var fill = SIMD3<Float>()
            for i in 0..<count { for c in 0..<3 { fill[c] += color[i * 3 + c] * cover[i] / kept } }
            let dark = fill.x * light.x + fill.y * light.y + fill.z * light.z
            for i in 0..<count {
                for c in 0..<3 { color[i * 3 + c] = fill[c] + (color[i * 3 + c] - fill[c]) * cover[i] }
                grey[i] = dark + (grey[i] - dark) * cover[i]
            }
        }
        let raw = grey.reduce(0, +) / Float(count)
        let wide = blurred(blurred(grey, size, size / 10), size, size / 10)
        var mean = SIMD3<Float>()
        for i in 0..<count {
            let even = powf(raw / max(wide[i], 1e-4), flat)
            for c in 0..<3 {
                color[i * 3 + c] = (grey[i] + (color[i * 3 + c] - grey[i]) * tone) * even
                mean[c] += color[i * 3 + c] / Float(count)
            }
        }
        var after = [Float](repeating: 0, count: count)
        for i in 0..<count {
            for c in 0..<3 {
                let x = max(0.004, color[i * 3 + c] * goal[c] / mean[c])
                let lid: Float = 0.85, knee = max(goal[c] * 2.2, 0.8 * lid)
                color[i * 3 + c] = min(lid, x > knee ? knee + (lid - knee) * (1 - exp(-(x - knee) / (lid - knee))) : x)
            }
            after[i] = color[i * 3] * light.x + color[i * 3 + 1] * light.y + color[i * 3 + 2] * light.z
            for c in 0..<3 { color[i * 3 + c] = encode(color[i * 3 + c]) }
        }
        after.sort()
        let sorted = height.sorted()
        let low = sorted[count / 200], high = sorted[count - 1 - count / 200]
        for i in 0..<count { height[i] = max(0, min(1, (height[i] - low) / max(1e-4, high - low))) }
        var shade = plane(dir, "occlusion", size, 1) ?? { () -> [Float] in
            let soft = blurred(height, size, size / 96)
            return (0..<count).map { max(0.35, min(1, 1 - (soft[$0] - height[$0]) * 1.4)) }
        }()
        let open = shade.sorted()[count * 9 / 10]
        for i in 0..<count { shade[i] = min(1, shade[i] / max(0.3, open)) }
        let dim = shade.reduce(0, +) / Float(count)
        if dim < 0.72 {
            let lift = log(Float(0.72)) / log(dim)
            for i in 0..<count { shade[i] = powf(shade[i], lift) }
        }
        let gloss = rough.reduce(0, +) / Float(count)
        if ["castle", "cliff"].contains(a[7]) {
            for i in 0..<count { rough[i] = 1 - (1 - rough[i]) * 0.26 / (1 - gloss) }
        }
        let metal = plane(dir, "metal", size, 1) ?? grey.map { x -> Float in
            let t = max(0, min(1, (x / raw - 0.7) / 0.7))
            return 0.1 + 0.9 * t * t * (3 - 2 * t)
        }
        let solid = a[7] == "steel" || a[7] == "mail"
        var packed = [Float](repeating: 1, count: count * 4)
        for i in 0..<count {
            packed[i * 4] = rough[i]
            packed[i * 4 + 1] = shade[i]
            packed[i * 4 + 2] = height[i]
            packed[i * 4 + 3] = solid ? metal[i] : cover?[i] ?? 1
        }
        write(color, size, 3, "\(out)/albedo.png")
        write(normal, size, 3, "\(out)/normal.png")
        write(packed, size, 4, "\(out)/packed.png")
        func f(_ x: Float) -> String { String(format: "%.3f", x) }
        print("\(a[7]) source \(f(raw)) albedo p5 \(f(after[count / 20])) mean \(f(after.reduce(0, +) / Float(count))) p95 \(f(after[count * 19 / 20])) rough \(f(rough.reduce(0, +) / Float(count))) occlusion \(f(shade.reduce(0, +) / Float(count)))")
    }
}
#endif

#if !SCANS_PACK
private final class Bench {
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue
    let renderer: SCNRenderer
    let size: SIMD2<Int>
    let target: MTLTexture
    let resolved: MTLTexture
    let depth: MTLTexture
    let eye = SCNNode()

    init(_ scene: SCNScene, _ size: SIMD2<Int>) {
        self.size = size
        queue = device.makeCommandQueue()!
        renderer = SCNRenderer(device: device, options: nil)
        let gpu = device
        func make(_ format: MTLPixelFormat, _ samples: Int, _ storage: MTLStorageMode) -> MTLTexture {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size.x, height: size.y, mipmapped: false)
            plan.textureType = samples > 1 ? .type2DMultisample : .type2D
            plan.sampleCount = samples
            plan.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
            plan.storageMode = storage
            return gpu.makeTexture(descriptor: plan)!
        }
        target = make(.bgra8Unorm_srgb, 4, .memoryless)
        depth = make(.depth32Float, 4, .memoryless)
        resolved = make(.bgra8Unorm_srgb, 1, .shared)
        eye.camera = SCNCamera()
        eye.camera?.zNear = 0.1
        eye.camera?.zFar = 700
        eye.camera?.fieldOfView = 48
        scene.rootNode.addChildNode(eye)
        renderer.scene = scene
        renderer.pointOfView = eye
    }

    func draw() -> Double {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].resolveTexture = resolved
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        let buffer = queue.makeCommandBuffer()!
        renderer.render(atTime: 12, viewport: CGRect(x: 0, y: 0, width: size.x, height: size.y), commandBuffer: buffer, passDescriptor: pass)
        buffer.commit()
        buffer.waitUntilCompleted()
        return (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
    }

    func shot(_ name: String, from: SIMD3<Float>, to: SIMD3<Float>, frames: Int, folder: String) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        eye.simdPosition = from
        eye.simdLook(at: to)
        SCNTransaction.commit()
        SCNTransaction.flush()
        for _ in 0..<4 { _ = draw() }
        let times = (0..<frames).map { _ in draw() }.sorted()
        var pixels = [UInt8](repeating: 0, count: size.x * size.y * 4)
        resolved.getBytes(&pixels, bytesPerRow: size.x * 4, from: MTLRegionMake2D(0, 0, size.x, size.y), mipmapLevel: 0)
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        save(CGImage(width: size.x, height: size.y, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.x * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: info), provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!, "\(folder)/\(name).png")
        print(String(format: "%@ gpu min %.2f ms median %.2f ms at %dx%d", name as NSString, times[0], times[times.count / 2], size.x, size.y))
    }
}

private func fire(_ at: SIMD3<Float>, _ candela: Double) -> SCNNode {
    let node = SCNNode()
    node.light = LightScale.flame(candela)
    node.simdPosition = at
    return node
}

private func patch(_ scan: Scan, _ wide: CGFloat, _ tall: CGFloat, _ jump: Float, _ call: String, age: Float = 0, rain: Float = 0.45, forged: Bool = false) -> SCNNode {
    let material = SCNMaterial()
    material.lightingModel = .physicallyBased
    material.diffuse.contents = NSColor.white
    let scans = age > 0 && scan != .moss ? [scan, .moss] : [scan]
    let reads = call == "turned" ? "scanTurned(\(Scans.maps(scan)), at, dfdx(at), dfdy(at), 0.6)" : call == "read" ? "scanRead(\(Scans.maps(scan)), at, dfdx(at), dfdy(at))" : "scanVaried(\(Scans.maps(scan)), at, dfdx(at), dfdy(at), 1.7, float2(1.0, \(jump)))"
    material.shaderModifiers = [.geometry: """
    #pragma varyings
    float2 scanPlace;
    float3 scanSpot;
    #pragma body
    out.scanPlace = _geometry.position.xy;
    out.scanSpot = (scn_node.modelTransform * _geometry.position).xyz;
    """, .surface: """
    #pragma arguments
    \(Scans.arguments(scans))
    #pragma varyings
    float2 scanPlace;
    float3 scanSpot;
    #pragma declaration
    \(Scans.shader)
    #pragma body
    float2 at = in.scanPlace / \(scan.metres);
    ScanTexel s = \(reads);
    float3 spot = in.scanSpot;
    float3 facing = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
    \(forged ? "s = scanForged(s, in.scanPlace, 0.35);" : "")
    \(age > 0 ? """
    float age = \(age);
    float crevice = scanCrevice(s);
    ScanTexel moss = scanRead(\(Scans.maps(.moss)), in.scanPlace / 3.0, dfdx(in.scanPlace) / 3.0, dfdy(in.scanPlace) / 3.0);
    s.color = scanDrift(s.color, spot, age);
    s = scanDirt(s, float3(0.058, 0.043, 0.031), age * scanDirtAmount(spot, facing, crevice, spot.y));
    s = scanMoss(s, moss, scanMossAmount(spot, facing, crevice, age));
    s = scanSoot(s, age * scanSootAmount(spot, float3(6.5, 2.2, 0.2), 0.45));
    s.color *= 1.0 - 0.45 * age * scanStreak(spot.x, spot.y, 5.6 - spot.y);
    """ : "")
    s = scanRain(s, spot, facing, \(rain), float3(0.0, 0.0, 1.0));
    _surface.diffuse.rgb = s.color;
    _surface.roughness = s.rough;
    _surface.metalness = \(scan.metallic ? "s.metal" : "0.0");
    _surface.ambientOcclusion = s.occlusion;
    _surface.normal = scanNormal(_surface.position, _surface.normal, at, s.normal, 1.0);
    """]
    guard Scans.shared.bind(material, scans) else { fatalError("bind \(scan)") }
    let plane = SCNPlane(width: wide, height: tall)
    plane.materials = [material]
    return SCNNode(geometry: plane)
}

private func library(_ folder: String) {
    let scene = SCNScene()
    lightValley(scene)
    scene.fogEndDistance = 0
    let grey = SCNMaterial()
    grey.lightingModel = .physicallyBased
    grey.diffuse.contents = NSColor(white: 0.46, alpha: 1)
    for (i, scan) in Scan.allCases.enumerated() {
        let ball = SCNSphere(radius: 0.5)
        ball.segmentCount = 96
        let material = SCNMaterial()
        guard Scans.shared.dress(material, scan, unit: 1) else { fatalError("dress \(scan)") }
        for p in [material.diffuse, material.normal, material.roughness, material.metalness, material.ambientOcclusion] where p.contents is MTLTexture {
            p.contentsTransform = SCNMatrix4MakeScale(CGFloat(3.14159 / scan.metres), CGFloat(-1.5708 / scan.metres), 1)
        }
        ball.materials = [material]
        let node = SCNNode(geometry: ball)
        node.simdPosition = SIMD3(Float(i % 7) * 1.15 - 3.45, 3.6 - Float(i / 7) * 1.15, 0)
        node.name = "ball"
        scene.rootNode.addChildNode(node)
    }
    let flame = fire(SIMD3(3.4, 2.4, 2.6), LightScale.torchCandela)
    scene.rootNode.addChildNode(flame)
    let bench = Bench(scene, [1512, 982])
    bench.shot("spheres", from: SIMD3(0, 1.85, 5.2), to: SIMD3(0, 1.85, 0), frames: 3, folder: folder)
    flame.removeFromParentNode()
    scene.rootNode.childNodes.filter { $0.name == "ball" }.forEach { $0.removeFromParentNode() }

    let wall = patch(.castle, 10, 6, 1, "varied")
    wall.simdPosition = SIMD3(-5, 3, 0)
    scene.rootNode.addChildNode(wall)
    let block = patch(.ashlar, 10, 6, 0, "varied")
    block.simdPosition = SIMD3(5, 3, 0)
    scene.rootNode.addChildNode(block)
    for (i, scan) in [Scan.grass, .dirt, .mud, .gravel].enumerated() {
        let floor = patch(scan, 5, 10, 1, i == 3 ? "turned" : "varied")
        floor.simdPosition = SIMD3(Float(i) * 5 - 7.5, 0, 5)
        floor.simdOrientation = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
        scene.rootNode.addChildNode(floor)
    }
    let man = SCNCapsule(capRadius: 0.22, height: 1.8)
    man.materials = [grey]
    let body = SCNNode(geometry: man)
    body.simdPosition = SIMD3(1.2, 0.9, 1.6)
    scene.rootNode.addChildNode(body)
    scene.rootNode.addChildNode(fire(SIMD3(-3.5, 2.6, 1.6), LightScale.brazierCandela))
    scene.rootNode.addChildNode(fire(SIMD3(6.5, 2.2, 3), LightScale.torchCandela))
    bench.shot("patch-wide", from: SIMD3(0, 3.4, 14), to: SIMD3(0, 1.7, 1), frames: 3, folder: folder)
    bench.shot("patch-wall", from: SIMD3(-1.5, 1.7, 4.2), to: SIMD3(-1.5, 2.1, 0), frames: 3, folder: folder)
    bench.shot("patch-ground", from: SIMD3(-1, 1.7, 9), to: SIMD3(-1, 0, 5), frames: 3, folder: folder)
    for node in scene.rootNode.childNodes where node.geometry is SCNPlane { node.removeFromParentNode() }
    for node in scene.rootNode.childNodes where node.light?.type == .omni || node.light?.type == .spot { node.removeFromParentNode() }
    scene.rootNode.addChildNode(fire(SIMD3(-4, 3.2, 6), LightScale.torchCandela))
    scene.rootNode.addChildNode(fire(SIMD3(6.5, 3, 3.5), LightScale.torchCandela))
    let walls: [(Scan, Float, Float, Float, Bool)] = [(.castle, 1, 0, 0.1, false), (.castle, 1, 1, 0.1, false), (.castle, 1, 1, 0.9, false), (.beam, 1, 0.6, 0.4, false), (.steel, 1, 0.3, 0.4, true)]
    for (i, w) in walls.enumerated() {
        let panel = patch(w.0, 4, 6, w.1, w.0 == .beam ? "read" : "varied", age: w.2, rain: w.3, forged: w.4)
        panel.simdPosition = SIMD3(Float(i) * 4 - 8, 3, 0)
        scene.rootNode.addChildNode(panel)
    }
    for (i, scan) in [Scan.soil, .turf, .scree, .mud].enumerated() {
        let floor = patch(scan, 5, 10, 1, "turned", rain: 0.8)
        floor.simdPosition = SIMD3(Float(i) * 5 - 7.5, 0, 5)
        floor.simdOrientation = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
        scene.rootNode.addChildNode(floor)
    }
    bench.shot("aged-wide", from: SIMD3(0, 3.4, 14), to: SIMD3(0, 1.9, 1), frames: 3, folder: folder)
    bench.shot("aged-wall", from: SIMD3(0.5, 1.7, 5), to: SIMD3(1, 2.2, 0), frames: 3, folder: folder)
    bench.shot("aged-iron", from: SIMD3(6, 1.7, 2.6), to: SIMD3(6.4, 1.7, 0), frames: 3, folder: folder)
    bench.shot("aged-ground", from: SIMD3(-1, 1.7, 9), to: SIMD3(-1, 0, 5), frames: 3, folder: folder)
}

private func expect(_ held: Bool, _ note: String = "") {
    guard !held else { return }
    print("FAILED \(note)")
    exit(1)
}

private func helpers() {
    let device = Scans.shared.device!
    let source = """
    #include <metal_stdlib>
    using namespace metal;
    \(Scans.shader)
    fragment float4 every(float4 spot [[position]], \(["a", "n", "p"].enumerated().map { "texture2d<float> \($1) [[texture(\($0))]]" }.joined(separator: ", "))) {
        ScanTexel iron = scanForged(scanRead(a, n, p, spot.xy, dfdx(spot.xy), dfdy(spot.xy)), spot.xy, 0.3);
        return float4(iron.color, iron.rough) + float4(scanNormal(spot.xyz, float3(0, 0, 1), spot.xy, float3(0, 0, 1), 1.0), scanCut(spot.x));
    }
    kernel void probe(texture2d<float> a [[texture(0)]], texture2d<float> n [[texture(1)]], texture2d<float> k [[texture(2)]], device float *out [[buffer(0)]]) {
        float bad = 0.0, dark = 0.0, smooth = 0.0;
        float3 plain = 0.0, varied = 0.0, turned = 0.0, planar = 0.0;
        float2 dx = float2(0.002, 0.0), dy = float2(0.0, 0.002);
        const int side = 96;
        float2 moss = float2(1.0, 0.0);
        for (int y = 0; y < side; ++y) for (int x = 0; x < side; ++x) {
            float2 uv = (float2(x, y) + 0.5) / float(side) * 5.0;
            float3 world = float3(uv.x * 3.0, uv.y, uv.y * 2.0);
            float3 facing = normalize(float3(scanNoise(uv * 3.0) - 0.5, scanNoise(uv * 2.0 + 8.0) - 0.3, 0.3));
            ScanTexel s = scanRead(a, n, k, uv, dx, dy);
            ScanTexel v = scanVaried(a, n, k, uv, dx, dy, 1.7, float2(1.0));
            ScanTexel t = scanTurned(a, n, k, uv, dx, dy, 0.6);
            ScanTexel b = scanBiplanar(a, n, k, world, float3(0.002, 0, 0), float3(0, 0.002, 0), facing, 1.0, 1.7);
            plain += s.color; varied += v.color; turned += t.color; planar += b.color;
            float crevice = scanCrevice(s);
            float m = scanMossAmount(world, facing, crevice, 0.7);
            moss = float2(min(moss.x, m), max(moss.y, m));
            float amounts[6] = { m, crevice, scanDirtAmount(world, facing, crevice, uv.y), scanStreak(uv.x, uv.y, uv.y), scanSootAmount(world, float3(4, 1, 2), 0.4), scanPool(world, float3(0, 1, 0), 0.8) };
            for (int i = 0; i < 6; ++i) if (!(amounts[i] >= 0.0 && amounts[i] <= 1.0)) bad += 1.0;
            ScanTexel set[7] = { scanDirt(s, float3(0.06, 0.045, 0.03), amounts[2]), scanMoss(s, t, m), scanSoot(s, amounts[4]), scanWorn(s, 0.5, float3(0.4)), s, scanRain(s, world, facing, 0.8, float3(0, 0, 1)), b };
            for (int i = 0; i < 7; ++i) {
                ScanTexel q = set[i];
                if (!(all(q.color >= 0.0) && all(q.color <= 1.0001) && q.rough > 0.0 && q.rough <= 1.0001 && q.metal >= 0.0 && q.metal <= 1.0001 && all(isfinite(q.normal)))) bad += 1.0;
            }
            ScanTexel wet = scanWet(s, 1.0, 0.0, float3(0, 0, 1));
            dark += dot(wet.color, 1.0) / dot(s.color, 1.0); smooth += wet.rough / s.rough;
            ScanTexel none = scanDirt(s, float3(0.0), 0.0);
            if (any(abs(none.color - s.color) > 1e-5) || scanMossAmount(world, facing, 1.0, 0.0) > 0.0) bad += 1.0;
            float3 through = scanThrough(s.color, float3(0, 0, 1), float3(0, 0, -1), float3(0, 0, 1), 0.2);
            if (any(through + s.color > 1.0) || through.g <= 0.0 || any(scanThrough(s.color, float3(0, 0, 1), float3(0, 0, 1), float3(0, 0, 1), 0.2) > 0.0)) bad += 1.0;
            if (any(scanDrift(s.color, world, 0.5) < 0.0)) bad += 1.0;
        }
        float keep = 1.0 / float(side * side);
        out[0] = bad; out[1] = dark * keep; out[2] = smooth * keep;
        out[3] = dot(varied, 1.0) / dot(plain, 1.0); out[4] = dot(turned, 1.0) / dot(plain, 1.0); out[5] = dot(planar, 1.0) / dot(plain, 1.0);
        out[6] = moss.x; out[7] = moss.y;
        float near = 0.0, far = 0.0, rough = 0.0;
        for (int i = 0; i < 256; ++i) {
            float2 uv = scanHash(float2(i, 5.0));
            near += length(n.sample(scanSampler, uv, level(0)).xyz * 2.0 - 1.0) / 256.0;
            far += length(n.sample(scanSampler, uv, level(6)).xyz * 2.0 - 1.0) / 256.0;
            rough += (scanRead(a, n, k, uv, float2(0.03, 0), float2(0, 0.03)).rough - k.sample(scanSampler, float2(uv.x, -uv.y), gradient2d(float2(0.03, 0), float2(0, 0.03))).r) / 256.0;
        }
        out[8] = near; out[9] = far; out[10] = rough;
    }
    """
    let library = try! device.makeLibrary(source: source, options: nil)
    expect(library.makeFunction(name: "every") != nil)
    let state = try! device.makeComputePipelineState(function: library.makeFunction(name: "probe")!)
    let queue = device.makeCommandQueue()!, results = device.makeBuffer(length: 64)!
    for scan in [Scan.castle, .cliff, .scree, .mud, .steel, .leaf] {
        let maps = Scans.shared.maps(scan)!, buffer = queue.makeCommandBuffer()!, pass = buffer.makeComputeCommandEncoder()!
        pass.setComputePipelineState(state)
        for (i, t) in [maps.albedo, maps.normal, maps.packed].enumerated() { pass.setTexture(t, index: i) }
        pass.setBuffer(results, offset: 0, index: 0)
        pass.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        pass.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        let v = (0..<11).map { results.contents().load(fromByteOffset: $0 * 4, as: Float.self) }
        print("helpers \(scan): bad \(Int(v[0])) wet colour x\(f(v[1])) rough x\(f(v[2])) mean varied \(f(v[3])) turned \(f(v[4])) biplanar \(f(v[5])) moss \(f(v[6]))-\(f(v[7])) normal length \(f(v[8])) far \(f(v[9])) far rough +\(f(v[10]))")
        expect(buffer.error == nil && v[0] == 0, "helper out of range")
        expect(v[1] < 1 && v[2] < 1, "wet must darken and smooth")
        expect(scan != .castle || v[1] < 0.75, "wet stone stays pale")
        expect(v[3...5].allSatisfy { abs($0 - 1) < 0.2 }, "tiling shifts brightness")
        expect(v[7] > v[6], "moss is uniform")
        expect(v[9] < v[8] && v[10] >= 0, "distant relief not folded into roughness")
    }
}

private func f(_ x: Float) -> String { String(format: "%.3f", x) }

private func check() {
    let start = CACurrentMediaTime()
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
        DispatchQueue.concurrentPerform(iterations: Scan.allCases.count * 4) { _ = Scans.shared.maps(Scan.allCases[$0 % Scan.allCases.count]) }
        done.signal()
    }
    done.wait()
    print(String(format: "load all %.0f ms from %@", (CACurrentMediaTime() - start) * 1000, Scans.shared.folder?.path ?? "none"))
    for scan in Scan.allCases {
        guard let a = Scans.shared.maps(scan), let b = Scans.shared.ready(scan) else { fatalError("missing \(scan)") }
        expect(a.albedo === b.albedo, "loaded twice")
        expect(a.albedo.mipmapLevelCount > 9 && a.normal.mipmapLevelCount == a.albedo.mipmapLevelCount, "mipmaps \(scan)")
        let format = a.albedo.pixelFormat
        expect(format == .astc_6x6_srgb && a.packed.pixelFormat == .astc_6x6_ldr, "format \(scan)")
        print("\(scan.rawValue) \(a.albedo.width) \(String(format: "%.1f", Double(a.bytes) / 1048576)) MB")
    }
    let total = Double(Scans.shared.bytes) / 1048576
    print(String(format: "total %.1f MB", total))
    expect(total < 250, "over budget")
    helpers()
    let empty = Scans(folder: URL(fileURLWithPath: "/nonexistent"))
    let plain = SCNMaterial()
    expect(!empty.dress(plain, .castle) && !empty.bind(plain, [.mud]) && empty.maps(.mud) == nil, "fallback")
    print("checks passed")
}

#if SCANS_WORLD
private func world(_ folder: String, _ tag: String) {
    let scene = SCNScene()
    let start = CACurrentMediaTime()
    scene.rootNode.addChildNode(makeValley())
    scene.rootNode.addChildNode(makeHighlands())
    scene.rootNode.addChildNode(makeCitadel())
    lightValley(scene)
    print(String(format: "%@ built in %.0f ms", tag as NSString, (CACurrentMediaTime() - start) * 1000))
    for x: Float in [-30, 0, 30] {
        for side: Float in [-1, 1] { scene.rootNode.addChildNode(fire(SIMD3(x + side * 6, 4.2, 4.5), LightScale.brazierCandela)) }
    }
    let bench = Bench(scene, [3024, 1964])
    let views: [(String, SIMD3<Float>, SIMD3<Float>)] = [
        ("wall", SIMD3(12, 9, 34), SIMD3(3, 5, 2)), ("stone", SIMD3(12, 2.4, 9), SIMD3(9, 3.4, 1)),
        ("battle", SIMD3(0, 26, 52), SIMD3(0, 2, 14)), ("ground", SIMD3(3, 1.9, 24), SIMD3(1, 0.2, 17)),
        ("crag", SIMD3(38, 14, 34), SIMD3(78, 16, 8)), ("vista", SIMD3(-30, 16, 40), SIMD3(-80, 24, -40))
    ]
    for (name, from, to) in views { bench.shot("\(name)-\(tag)", from: from, to: to, frames: 14, folder: folder) }
}
#endif

@main
private enum ScanCheck {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let a = CommandLine.arguments
        let folder = a.count > 2 ? a[2] : "Build/Scans"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        switch a.count > 1 ? a[1] : "check" {
        case "library": library(folder)
        #if SCANS_WORLD
        case "world": world(folder, a.count > 3 ? a[3] : "new")
        #endif
        default: check()
        }
    }
}
#endif

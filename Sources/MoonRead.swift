import Metal
import SceneKit

enum MoonRead {
    static var own = !CommandLine.arguments.contains("--moon=scenekit")
    static var graze = CommandLine.arguments.contains("--moon=graze")
    static var first = [0, 8, 11, 12, 15]

    static var helper: String {
        """

        static float moonGraze(float3 n, float3 flat, float3 l) {
            float3 f = dot(flat, flat) > 0.01 ? normalize(flat) : n;
            if (dot(f, n) < 0.0) { f = -f; }
            float a = dot(n, l), b = dot(f, l);
            if (a <= 0.0 || b <= 0.0) { return 0.0; }
            float g = min(1.0, b / max(a * max(dot(n, f), 0.2), 1e-4));
            return g * (1.0 + g * (1.0 - g));
        }
        static float moonLit(float low, float deep, float3 at, float4x4 turn, constant float4 *scale, constant float4 *bias, int count, bool blend, float radius, depth2d_array<float> maps, constant float4 *spread, int reads) {
            if (low <= 0.0) { return 0.0; }
            float3 seat = (turn * float4(at, 1.0)).xyz;
            float dark = 0.0, rest = 1.0;
            const int first[\(first.count)] = {\(first.map(String.init).joined(separator: ", "))};
            for (int c = 0; c < count; ++c) {
                float3 spot = seat * scale[c].xyz + bias[c].xyz;
                float whole = ComputeCascadeBlendAmount(spot, blend);
                if (whole <= 0.0) { continue; }
                float wide = radius * scale[c].x, sum = 0.0;
                for (int i = 0; i < \(first.count); ++i) { sum += shadow2DArray(scn_shadow_sampler, maps, spread[first[i]].xyz * wide + spot, c); }
                if (sum <= 0.0 || sum >= \(first.count).0) {
                    sum /= \(first.count).0;
                } else {
                    sum = 0.0;
                    for (int i = 0; i < reads; ++i) { sum += shadow2DArray(scn_shadow_sampler, maps, spread[i].xyz * wide + spot, c); }
                    sum /= float(reads);
                }
                float part = whole * rest;
                dark += sum * part;
                rest -= part;
                if (rest <= 0.0) { break; }
            }
            return low * (1.0 - deep * dark);
        }

        """
    }

    static var call: String { """

    #ifdef USE_PBR
    #define moonWide M_PI_F
    #else
    #define moonWide 1.0
    #endif
    #if defined(USE_LIGHT_MODIFIER) || \(graze ? 0 : 1)
    #define moonFaces(l) 1.0
    #else
    #define moonFaces(l) moonGraze(_surface.normal, _surface.geometryNormal, l.dir)
    #endif
    #define moonPick(a1, a2, a3, a4, a5, a6, a7, pick, ...) pick
    #define moonCut(l, t, c, b, k, n, d) shade(l.dir, l.color.rgb, moonWide * moonLit(moonFaces(l), l.color.a, _surface.position, l.shadowMatrix, l.parameters.directional.cascadeScale, l.parameters.directional.cascadeBias, c, b, l.shadowRadius, t, k, n))
    #define moonOld(...) add_directional(__VA_ARGS__)
    #define add_directional(...) moonPick(__VA_ARGS__, moonCut, moonOld, moonOld, moonOld, moonOld, moonOld, moonOld, moonOld)(__VA_ARGS__)

    """ }

    static func merge(_ old: String) -> String {
        var text = old.contains("#pragma body") ? old : "#pragma body\n" + old
        if let at = text.range(of: "#pragma declaration") { text.insert(contentsOf: "\n" + helper, at: at.upperBound) } else { text = "#pragma declaration\n" + helper + text }
        return text + call
    }

    static let works: Bool = {
        guard own else { return false }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var good = false
        let hand = Thread {
            autoreleasepool { good = check() }
            done.signal()
        }
        hand.stackSize = 4 << 20
        hand.qualityOfService = .userInitiated
        hand.start()
        done.wait()
        return good
    }()

    private static func check() -> Bool {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let order = queue.makeCommandBuffer() else { return false }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 16, height: 16, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let paint = device.makeTexture(descriptor: d) else { return false }
        let scene = SCNScene(), board = SCNPlane(width: 4, height: 4), look = SCNMaterial(), eye = SCNNode(), lamp = SCNNode(), light = SCNLight()
        look.lightingModel = .physicallyBased
        look.diffuse.contents = NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
        look.roughness.contents = 1.0
        look.shaderModifiers = [.surface: merge("")]
        board.materials = [look]
        eye.camera = SCNCamera()
        eye.simdPosition = [0, 0, 2]
        light.type = .directional
        light.intensity = 3000
        light.castsShadow = true
        light.shadowMode = .forward
        light.shadowCascadeCount = 3
        light.shadowMapSize = CGSize(width: 64, height: 64)
        light.shadowSampleCount = 16
        light.maximumShadowDistance = 20
        lamp.light = light
        for n in [SCNNode(geometry: board), eye, lamp] { scene.rootNode.addChildNode(n) }
        let painter = SCNRenderer(device: device, options: nil)
        painter.scene = scene
        painter.pointOfView = eye
        SCNTransaction.flush()
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = paint
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        painter.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: 16, height: 16), commandBuffer: order, passDescriptor: pass)
        order.commit()
        order.waitUntilCompleted()
        var dot = [UInt8](repeating: 0, count: 4)
        paint.getBytes(&dot, bytesPerRow: 64, from: MTLRegionMake2D(8, 8, 1, 1), mipmapLevel: 0)
        let good = dot[1] > 60 && Int(dot[0]) + 40 < Int(dot[1]) && Int(dot[2]) + 40 < Int(dot[1])
        if !good { print("MoonRead: this system draws the moon's shadow another way, \(dot); SceneKit's own reading stays") }
        return good
    }
}

import AppKit
import Metal
import SceneKit
import simd

struct GroundSurvey {
    var height: Float
    var normal: SIMD3<Float>
    var slope: Float
    var cliff: Float
    var drain: Float
    var shelter: Float
    var scree: Float
    var snow: Float
    var lane: Float
    var mud: Float
    var water: Float
    var field: Bool
    var built: Bool
}

private func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private func outside(_ x: Float, _ z: Float) -> Float { max(abs(x) - 47, -45 - z, z - 76) }

private func gully(_ x: Float, _ z: Float) -> Float { 1 - ramp(1.5, 6, abs(x - 80 - 5 * sin(z * 0.06))) }

private func testHeight(_ x: Float, _ z: Float) -> Float {
    let d = outside(x, z)
    if d <= 0 { return 0 }
    let wave = (Bedrock.noise(x * 0.045, z * 0.045) - 0.5) * 16
    let e = max(0, d + wave * ramp(0, 14, d))
    var h = 0.11 * e + 0.007 * min(e, 34) * min(e, 34)
    h += 24 * ramp(34, 42, e) + max(0, e - 40) * 0.42
    let bed = (h + x * 0.135 - z * 0.085) / 2.3, part = bed - floor(bed)
    h += (ramp(0.55, 1, part) - part) * 0.6 * ramp(33, 37, e)
    h += (Bedrock.noise(x * 0.16 + 9, z * 0.16) - 0.5) * 1.5 * ramp(1, 12, d) + (Bedrock.noise(x * 0.55, z * 0.55) - 0.5) * 0.35 * ramp(1, 8, d)
    return max(0, h - 3.2 * gully(x, z) * ramp(2, 10, d) * ramp(-100, -60, -abs(z + 20)))
}

private final class TestLand: @unchecked Sendable {
    static let shared = TestLand()
    static let wide = 340, tall = 320, low = SIMD2<Float>(-170, -190)
    let height: [Float]
    var far: [Float]
    init() {
        let wide = Self.wide, tall = Self.tall
        var h = [Float](repeating: 0, count: wide * tall)
        for j in 0..<tall { for i in 0..<wide { h[j * wide + i] = testHeight(Float(i) + Self.low.x, Float(j) + Self.low.y) } }
        var f = [Float](repeating: 200, count: wide * tall)
        for j in 1..<(tall - 1) { for i in 1..<(wide - 1) { let k = j * wide + i; if hypot(h[k + 1] - h[k - 1], h[k + wide] - h[k - wide]) > 2.4 { f[k] = 0 } } }
        for j in 1..<(tall - 1) { for i in 1..<(wide - 1) { let k = j * wide + i; f[k] = min(f[k], f[k - 1] + 1, f[k - wide] + 1, f[k - wide - 1] + 1.41, f[k - wide + 1] + 1.41) } }
        for j in (1..<(tall - 1)).reversed() { for i in (1..<(wide - 1)).reversed() { let k = j * wide + i; f[k] = min(f[k], f[k + 1] + 1, f[k + wide] + 1, f[k + wide + 1] + 1.41, f[k + wide - 1] + 1.41) } }
        height = h
        far = f
    }
    func cliff(_ x: Float, _ z: Float) -> Float { far[min(Self.tall - 1, max(0, Int(z - Self.low.y + 0.5))) * Self.wide + min(Self.wide - 1, max(0, Int(x - Self.low.x + 0.5)))] }
}

func groundHeight(_ x: Float, _ z: Float) -> Float { testHeight(x, z) }

func surveyGround(_ x: Float, _ z: Float) -> GroundSurvey {
    let gx = testHeight(x + 0.5, z) - testHeight(x - 0.5, z), gz = testHeight(x, z + 0.5) - testHeight(x, z - 0.5), slope = hypot(gx, gz)
    let d = outside(x, z), cliff = TestLand.shared.cliff(x, z)
    let e = d + (Bedrock.noise(x * 0.045, z * 0.045) - 0.5) * 16
    let fan = Bedrock.noise(atan2(z + 40, x) * 7, 4)
    let lane = d > 0 ? 0 : [-30, 0, 30].map { 1 - ramp(3, 6, abs(x - $0)) }.max()! * (z > -4 ? 1 : 0)
    return GroundSurvey(height: testHeight(x, z), normal: simd_normalize(SIMD3(-gx, 1, -gz)), slope: slope, cliff: cliff, drain: d > 0 ? gully(x, z) : 0, shelter: 0.4, scree: d > 0 && e < 38 ? ramp(26, 6, cliff) * ramp(0.32, 0.6, fan) : 0, snow: 0, lane: lane, mud: d > 0 ? 0 : lane, water: 0, field: d <= 0, built: false)
}

private let landSurface = """
#pragma arguments
\(Scans.arguments([.cliff, .scree, .grass, .mud]))
#pragma varyings
float3 landWorld;
float4 landMark;
#pragma declaration
\(Scans.shader)
#pragma body
float3 wp = in.landWorld, wn = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
float3 dx = dfdx(wp), dy = dfdy(wp);
float2 p = float2(wp.x, -wp.z), px = float2(dx.x, -dx.z), py = float2(dy.x, -dy.z);
ScanTexel s = scanVaried(\(Scans.maps(.grass)), p / 2.0, px / 2.0, py / 2.0, 1.3, float2(1.0));
s.color *= float3(0.62, 0.55, 0.42);
float n = scanNoise(wp.xz * 0.5) * 0.6 + scanNoise(wp.xz * 2.1) * 0.4;
float3 lean = float3(s.normal.x, 0.0, -s.normal.y);
ScanTexel m = scanVaried(\(Scans.maps(.mud)), p / 1.3, px / 1.3, py / 1.3, 1.7, float2(1.0));
float t = scanEdge(s.height, m.height, smoothstep(0.3, 0.8, in.landMark.y + (n - 0.5) * 0.7), 0.8);
s = scanLerp(s, m, t);
ScanTexel g = scanVaried(\(Scans.maps(.scree)), p / 1.8, px / 1.8, py / 1.8, 1.5, float2(1.0));
t = scanEdge(s.height, g.height, smoothstep(0.25, 0.6, in.landMark.x + (n - 0.5) * 0.6), 0.8);
s = scanLerp(s, g, t);
lean = float3(s.normal.x, 0.0, -s.normal.y);
float3 nn = normalize(wn + lean * 0.9);
float rocky = smoothstep(0.75, 0.62, wn.y + (n - 0.5) * 0.16);
if (rocky > 0.0) { ScanTexel r = scanTriplanar(\(Scans.maps(.cliff)), wp / 6.5, dx / 6.5, dy / 6.5, wn, 1.0); s = scanLerp(s, r, rocky); nn = normalize(mix(nn, r.normal, rocky)); }
s.normal = nn;
s = scanWet(s, 0.8, in.landMark.y * 0.35 * smoothstep(0.4, 0.7, n), float3(0.0, 1.0, 0.0));
_surface.diffuse = float4(s.color, 1.0);
_surface.roughness = s.rough;
_surface.metalness = 0.0;
_surface.ambientOcclusion = s.occlusion;
_surface.normal = normalize((scn_frame.viewTransform * float4(s.normal, 0.0)).xyz);
"""

private func makeLand() -> SCNNode {
    let step: Float = 0.75, wide = 424, tall = 386, low = SIMD2<Float>(-159, -186)
    var points: [SIMD3<Float>] = [], normals = points, marks: [SIMD4<Float>] = [], order: [UInt32] = []
    for j in 0..<tall {
        for i in 0..<wide {
            let x = low.x + Float(i) * step, z = low.y + Float(j) * step, s = surveyGround(x, z)
            points.append(SIMD3(x, s.height, z))
            normals.append(s.normal)
            marks.append(SIMD4(max(s.scree, s.drain), s.mud, 0, 1))
            if i > 0 && j > 0 { let k = UInt32(j * wide + i), w = UInt32(wide); order += [k - w - 1, k - 1, k, k - w - 1, k, k - w] }
        }
    }
    func source(_ data: Data, _ kind: SCNGeometrySource.Semantic, _ n: Int) -> SCNGeometrySource { SCNGeometrySource(data: data, semantic: kind, vectorCount: points.count, usesFloatComponents: true, componentsPerVector: n, bytesPerComponent: 4, dataOffset: 0, dataStride: 16) }
    let mesh = SCNGeometry(sources: [source(points.withUnsafeBytes { Data($0) }, .vertex, 3), source(normals.withUnsafeBytes { Data($0) }, .normal, 3), source(marks.withUnsafeBytes { Data($0) }, .color, 4), source(marks.withUnsafeBytes { Data($0) }, .texcoord, 2)], elements: [SCNGeometryElement(indices: order, primitiveType: .triangles)])
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.shaderModifiers = [.geometry: "#pragma varyings\nfloat3 landWorld;\nfloat4 landMark;\n#pragma body\nout.landWorld = _geometry.position.xyz;\nout.landMark = _geometry.color;", .surface: landSurface]
    _ = Scans.shared.bind(m, [.cliff, .scree, .grass, .mud])
    mesh.materials = [m]
    return SCNNode(geometry: mesh)
}

private struct View {
    let name: String
    let eye: SIMD3<Float>
    let aim: SIMD3<Float>
}

private final class Bench {
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue
    let renderer: SCNRenderer
    let scene = SCNScene()
    let eye = SCNNode()
    let target: MTLTexture, depth: MTLTexture, shared: MTLTexture
    let wide: Int, tall: Int
    var clock = 12.0
    var rocks = SCNNode()

    init(_ wide: Int, _ tall: Int) {
        self.wide = wide
        self.tall = tall
        queue = device.makeCommandQueue()!
        renderer = SCNRenderer(device: device, options: nil)
        func make(_ format: MTLPixelFormat, _ mode: MTLStorageMode, _ device: MTLDevice) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: tall, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = mode
            return device.makeTexture(descriptor: d)!
        }
        target = make(.rgba16Float, .private, device)
        shared = make(.rgba16Float, .shared, device)
        depth = make(.depth32Float, .private, device)
        eye.camera = SCNCamera()
        eye.camera!.zNear = 0.1
        eye.camera!.zFar = 700
        eye.camera!.fieldOfView = 48
        scene.rootNode.addChildNode(eye)
        scene.rootNode.addChildNode(makeLand())
        let begun = CACurrentMediaTime()
        rocks = makeRocks()
        print(String(format: "makeRocks %.0f ms, %.1f MB, nodes %d", (CACurrentMediaTime() - begun) * 1000, Double(Rocks.current!.bytes) / 1e6, rocks.childNodes.count), Rocks.current!.counts)
        scene.rootNode.addChildNode(rocks)
        lightValley(scene)
        renderer.scene = scene
        renderer.pointOfView = eye
    }

    func aim(_ v: View) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        eye.simdPosition = v.eye
        eye.simdLook(at: v.aim, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        SCNTransaction.commit()
    }

    func frame(_ copy: Bool = false) -> Double {
        clock += 1.0 / 60
        SCNTransaction.flush()
        let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = target
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .store
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: clock, viewport: CGRect(x: 0, y: 0, width: wide, height: tall), commandBuffer: c, passDescriptor: p)
        if copy {
            let b = c.makeBlitCommandEncoder()!
            b.copy(from: target, to: shared)
            b.endEncoding()
        }
        c.commit()
        c.waitUntilCompleted()
        return (c.gpuEndTime - c.gpuStartTime) * 1000
    }

    func shot(_ v: View, _ folder: String) {
        aim(v)
        for _ in 0..<3 { _ = frame() }
        _ = frame(true)
        var raw = [Float16](repeating: 0, count: wide * tall * 4)
        shared.getBytes(&raw, bytesPerRow: wide * 8, from: MTLRegionMake2D(0, 0, wide, tall), mipmapLevel: 0)
        var total: Float = 0
        for i in stride(from: 0, to: wide * tall, by: 7) { total += log(max(0.002, Float(raw[i * 4 + 1]))) }
        let gain = min(2.2, max(0.8, 0.13 / exp(total / Float(wide * tall / 7))))
        var bytes = [UInt8](repeating: 255, count: wide * tall * 4)
        for i in 0..<wide * tall {
            for c in 0..<3 {
                let x = max(0, Float(raw[i * 4 + c])) * gain
                let y = x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14)
                bytes[i * 4 + c] = UInt8(max(0, min(255, pow(min(1, y), 1 / 2.2) * 255)))
            }
        }
        let image = CGContext(data: &bytes, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
        try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(v.name).png"))
        print("shot", v.name, String(format: "gain %.2f", gain))
    }

    func cost(_ v: View, _ split: Bool) {
        aim(v)
        let kinds = Array(Set(rocks.childNodes.compactMap(\.name))).sorted()
        var cases: [(String, (SCNNode) -> Bool)] = [("none", { _ in false }), ("all", { _ in true })]
        if split { for k in kinds { cases.append((k, { $0.name == k })) } }
        var times = [[Double]](repeating: [], count: cases.count)
        for round in 0..<8 {
            for i in cases.indices {
                let k = (i + round) % cases.count
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0
                for n in rocks.childNodes { n.opacity = cases[k].1(n) ? 1 : 0 }
                SCNTransaction.commit()
                for f in 0..<6 {
                    let t = frame()
                    if f > 1 { times[k].append(t) }
                }
            }
        }
        for n in rocks.childNodes { n.opacity = 1 }
        let mid = times.map { $0.sorted()[$0.count / 3] }
        print(v.name, cases.indices.dropFirst().map { String(format: "%@ %+.2f ms", cases[$0].0, mid[$0] - mid[0]) }.joined(separator: " | "), String(format: "| base %.2f ms", mid[0]))
        var triangles = 0, draws = 0
        for n in rocks.childNodes where !n.isHidden && renderer.isNode(n, insideFrustumOf: eye) {
            guard let g = n.geometry else { continue }
            let box = n.boundingBox, r = simd_distance(SIMD3<Float>(box.min), SIMD3<Float>(box.max)) / 2, d = max(0.1, simd_distance(n.simdPosition, eye.simdPosition))
            let px = CGFloat(r / d) * CGFloat(tall) / 2 / tan(48 * .pi / 360)
            var pick: SCNGeometry? = g
            for l in g.levelsOfDetail ?? [] where px < l.screenSpaceRadius { pick = l.geometry }
            if let pick {
                draws += 1
                triangles += pick.elements[0].primitiveRange.length
            }
        }
        print(v.name, "draws", draws, "triangles", triangles)
    }
}

private func orbit(_ x: Float, _ z: Float, _ turn: Float, _ pitch: Float, _ far: Float) -> (SIMD3<Float>, SIMD3<Float>) {
    let y = min(2.0, 0.63 + far * 0.035)
    return (SIMD3(x + sin(turn) * far * cos(pitch), far * sin(pitch) + y, z + cos(turn) * far * cos(pitch)), SIMD3(x, y, z))
}

@main private struct RocksTest {
    static func main() {
        setbuf(stdout, nil)
        _ = NSApplication.shared
        let args = CommandLine.arguments, folder = args.count > 1 ? args[1] : "Build/Rocks/shots", timing = args.contains("--cost"), full = timing || args.contains("--full")
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let bench = Bench(full ? 3024 : 1512, full ? 1964 : 982)
        var views: [View] = []
        for (name, x, z, turn, pitch, far) in [("menu", 0, 0, 0.36, 0.25, 100), ("attacker", 0, 9, 0, 0.89, 115), ("defender", 0, 4, Float.pi, 0.89, 115), ("gate", 0, 7, 0.75, 0.16, 13)] as [(String, Float, Float, Float, Float, Float)] {
            var (e, a) = orbit(x, z, turn, pitch, far)
            e.y = max(e.y, groundHeight(e.x, e.z) + 2)
            a.y = max(a.y, 0)
            views.append(View(name: name, eye: e, aim: a))
        }
        for (name, p, back, up, size) in Rocks.current!.spots() {
            let x = p.x + back.x, z = p.z + back.z
            views.append(View(name: name, eye: SIMD3(x, max(groundHeight(x, z) + 0.9, p.y + up), z), aim: p + SIMD3(0, size * 0.25, 0)))
        }
        if timing {
            for v in views.prefix(4) { bench.cost(v, args.contains("--split")) }
            exit(0)
        }
        let wanted = args.dropFirst(2).filter { !$0.hasPrefix("--") }
        for v in views where wanted.isEmpty || wanted.contains(where: { v.name.hasPrefix($0) }) {
            let lamp = SCNNode()
            if v.name.contains("fire") {
                lamp.light = LightScale.flame(LightScale.torchCandela)
                lamp.simdPosition = v.aim + simd_normalize(simd_cross(v.eye - v.aim, SIMD3(0, 1, 0))) * 1.7 + SIMD3(0, 1.3, 0)
                bench.scene.rootNode.addChildNode(lamp)
            }
            bench.shot(v, folder)
            lamp.removeFromParentNode()
        }
        exit(0)
    }
}

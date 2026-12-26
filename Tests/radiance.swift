import Cocoa
import Metal
import SceneKit
import simd

private typealias F3 = SIMD3<Float>
private typealias F4 = SIMD4<Float>

private let judge = """
struct Pixel { float4 place; float4 normal; float4 flat; float4 albedo; };
kernel void compare(const device Pixel *pixels [[buffer(0)]], device float4 *out [[buffer(1)]], texture3d<float> near [[texture(0)]], texture3d<float> far [[texture(1)]],
                    texture2d<float> state [[texture(2)]], texture2d<float> contact [[texture(3)]], uint id [[thread_position_in_grid]]) {
    Pixel p = pixels[id];
    if (p.place.w < 0.5) { out[id] = 0.0; return; }
    RadianceLight l = radianceGather(p.place.xyz, p.normal.xyz, p.normal.xyz, reflect(p.flat.xyz, p.normal.xyz), 0.5, near, far, state, contact);
    out[id] = float4(l.irradiance, l.sight);
}
"""

private struct Fire { var place: F4; var power: F4 }
private struct Pixel { var place, normal, flat, albedo: F4 }
private struct Part { var name = ""; var points: [Float] = []; var tones: [SIMD4<UInt8>] = [] }

private let gpu = MTLCreateSystemDefaultDevice()!
private let queue = gpu.makeCommandQueue()!

private func now() -> Double { CACurrentMediaTime() }

private func linear(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }

private final class Tones {
    var known: [ObjectIdentifier: F3] = [:]

    func mean(_ p: SCNMaterialProperty) -> F3 {
        guard let contents = p.contents else { return F3(repeating: 1) }
        if let color = contents as? NSColor, let c = color.usingColorSpace(.extendedSRGB) {
            return F3(linear(Float(c.redComponent)), linear(Float(c.greenComponent)), linear(Float(c.blueComponent)))
        }
        if let n = contents as? NSNumber { return F3(repeating: n.floatValue) }
        let object = contents as AnyObject
        if let got = known[ObjectIdentifier(object)] { return got }
        var out = F3(repeating: 0.2)
        if let texture = object as? MTLTexture, let scan = scan(texture) { out = scan }
        if CFGetTypeID(object) == CGImage.typeID {
            let image = object as! CGImage
            var px = [Float](repeating: 0, count: 64 * 64 * 4)
            let space = CGColorSpace(name: CGColorSpace.linearSRGB)!
            let g = CGContext(data: &px, width: 64, height: 64, bitsPerComponent: 32, bytesPerRow: 1024, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            g.interpolationQuality = .high
            g.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 64))
            var sum = F4.zero
            for i in 0..<4096 { sum += F4(px[i * 4], px[i * 4 + 1], px[i * 4 + 2], px[i * 4 + 3]) }
            out = F3(sum.x, sum.y, sum.z) / max(sum.w, 1)
        }
        known[ObjectIdentifier(object)] = out
        return out
    }

    func scan(_ texture: MTLTexture) -> F3? {
        #if WORLD
        for s in Scan.allCases where Scans.shared.has(s) {
            if let maps = Scans.shared.maps(s), maps.albedo === texture { return s.tone }
        }
        #endif
        return nil
    }
}

private final class Model {
    var parts: [Part] = [Part(name: "still"), Part(name: "leaves")]
    var fires: [Fire] = []
    var moon = F4(0, 1, 0, 0)
    var moonTint = F3(repeating: 1), fireTint = F3(repeating: 1)
    let tones = Tones()

    var bounds: String {
        var low = F3(repeating: .infinity), high = -low
        for part in parts { for i in stride(from: 0, to: part.points.count, by: 3) { let p = F3(part.points[i], part.points[i + 1], part.points[i + 2]); low = simd_min(low, p); high = simd_max(high, p) } }
        return "\(low) to \(high)"
    }
    var triangles: Int { parts.map(\.tones.count).reduce(0, +) }

    init(_ stage: Stage) {
        parts += stage.extra
        for node in stage.scene.rootNode.childNodes where !["storm", "Collapse", "valley-lighting"].contains(node.name ?? "") && node !== stage.eye { walk(node, 0) }
        moon = F4(LightScale.moonKey, Float(LightScale.moonIlluminance))
        moonTint = F3(LightScale.linear(LightScale.moonKelvin))
        fireTint = F3(LightScale.linear(LightScale.flameKelvin))
        var lamps: [(SCNNode, Double)] = []
        stage.scene.rootNode.enumerateHierarchy { node, _ in if let l = node.light, l.type == .omni { lamps.append((node, 0)) } }
        for k in 0..<400 {
            stage.flicker(Double(k / 2) * 0.37)
            for i in lamps.indices { lamps[i].1 += Double(lamps[i].0.light!.intensity) / 400 }
        }
        lamps.sort { ($0.0.simdWorldPosition.x, $0.0.simdWorldPosition.z) < ($1.0.simdWorldPosition.x, $1.0.simdWorldPosition.z) }
        for (node, mean) in lamps where mean > 1 {
            fires.append(Fire(place: F4(node.simdWorldPosition, 1), power: F4(Float(mean / .pi), Float(node.light!.attenuationEndDistance), 0, 0)))
        }
    }

    static func box(_ part: inout Part, _ c: F3, _ size: F3, _ albedo: F3) {
        let h = size / 2
        for axis in 0..<3 {
            for side: Float in [-1, 1] {
                var n = F3.zero, u = F3.zero, v = F3.zero
                n[axis] = side
                u[(axis + 1) % 3] = 1
                v[(axis + 2) % 3] = side
                let o = c + n * h, a = u * h, b = v * h
                for t in [[o - a - b, o + a - b, o + a + b], [o - a - b, o + a + b, o - a + b]] { add(&part, t, albedo, 255) }
            }
        }
    }

    static func add(_ part: inout Part, _ t: [F3], _ albedo: F3, _ kind: UInt8) {
        for p in t { part.points += [p.x, p.y, p.z] }
        let c = simd_clamp(albedo, .zero, F3(repeating: 0.9))
        part.tones.append(SIMD4(UInt8(sqrt(c.x) * 255), UInt8(sqrt(c.y) * 255), UInt8(sqrt(c.z) * 255), kind))
    }

    func walk(_ node: SCNNode, _ slot: Int) {
        guard !node.isHidden, node.opacity > 0.3 else { return }
        var slot = slot
        if let name = node.name, name.range(of: "^(breach|tower|wall|span|segment|turret)[-_ ]?[0-9]+$", options: .regularExpression) != nil {
            parts.append(Part(name: name))
            slot = parts.count - 1
        }
        if let g = node.geometry { read(g, node, slot) }
        for child in node.childNodes { walk(child, slot) }
    }

    func read(_ g: SCNGeometry, _ node: SCNNode, _ slot: Int) {
        guard let source = g.sources(for: .vertex).first, source.usesFloatComponents, source.bytesPerComponent == 4, source.data.count >= source.vectorCount * 12 else { return }
        let m = node.simdWorldTransform
        func floats(_ s: SCNGeometrySource) -> (Int, Int) -> Float {
            let d = s.data as NSData, base = d.bytes, stride = s.dataStride, off = s.dataOffset, size = s.bytesPerComponent, real = s.usesFloatComponents
            return { i, c in
                let at = off + i * stride + c * size
                return real ? base.loadUnaligned(fromByteOffset: at, as: Float.self) : Float(base.loadUnaligned(fromByteOffset: at, as: UInt8.self)) / 255
            }
        }
        let raw = floats(source)
        var shift = F3.zero, scale = F3.one
        if type(of: g) != SCNGeometry.self {
            var low = F3(repeating: .infinity), high = -low
            for i in 0..<source.vectorCount { for c in 0..<3 { low[c] = min(low[c], raw(i, c)); high[c] = max(high[c], raw(i, c)) } }
            let box = g.boundingBox, a = F3(box.min), b = F3(box.max)
            scale = (b - a) / simd_max(high - low, F3(repeating: 1e-6))
            shift = a - low * scale
        }
        func vertex(_ i: Int, _ c: Int) -> Float { raw(i, c) * scale[c] + shift[c] }
        let paint = g.sources(for: .color).first.flatMap { ($0.usesFloatComponents && $0.bytesPerComponent == 4) || $0.bytesPerComponent == 1 ? floats($0) : nil }
        for (k, e) in g.elements.enumerated() {
            guard !g.materials.isEmpty else { continue }
            let material = g.materials[k % g.materials.count]
            let title = node.name ?? ""
            if !material.writesToDepthBuffer || material.colorBufferWriteMask.isEmpty || material.transparency < 0.5 { continue }
            if ["Meadow grass", "Ground contact", "Window glow", "Storm banners", "beacon-fire"].contains(title) { continue }
            let black = material.lightingModel == .constant
            let leafy = title.contains("bough") || title.contains("leaves")
            let base = black ? F3.zero : tones.mean(material.diffuse) * tones.mean(material.multiply)
            let two = material.isDoubleSided
            let list = e.data as NSData, bytes = list.bytes, width = e.bytesPerIndex
            func index(_ i: Int) -> Int {
                width == 2 ? Int(bytes.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self)) : width == 4 ? Int(bytes.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)) : Int(bytes.loadUnaligned(fromByteOffset: i, as: UInt8.self))
            }
            func put(_ a: Int, _ b: Int, _ c: Int) {
                let p = [a, b, c].map { i -> F3 in
                    let q = m * F4(vertex(i, 0), vertex(i, 1), vertex(i, 2), 1)
                    return F3(q.x, q.y, q.z)
                }
                let cross = simd_cross(p[1] - p[0], p[2] - p[0]), area = simd_length(cross)
                guard area > 1e-7, area.isFinite else { return }
                var tint = base
                if let paint, !black { tint *= (F3(paint(a, 0), paint(a, 1), paint(a, 2)) + F3(paint(b, 0), paint(b, 1), paint(b, 2)) + F3(paint(c, 0), paint(c, 1), paint(c, 2))) / 3 }
                let middle = (p[0] + p[1] + p[2]) / 3
                if let known = Self.surface(title, middle, cross / area) { tint = known }
                if leafy { tint = F3(0.05, 0.06, 0.035) }
                Self.add(&parts[leafy ? 1 : slot], p, tint, leafy ? 100 : two ? 220 : 255)
            }
            switch e.primitiveType {
            case .triangles: for i in 0..<e.primitiveCount { put(index(i * 3), index(i * 3 + 1), index(i * 3 + 2)) }
            case .triangleStrip: for i in 0..<e.primitiveCount { i % 2 == 0 ? put(index(i), index(i + 1), index(i + 2)) : put(index(i + 1), index(i), index(i + 2)) }
            default: break
            }
        }
    }

    static func surface(_ name: String, _ p: F3, _ n: F3) -> F3? {
        func step(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        switch name {
        case "Alpine passes":
            let steep = sqrt(max(0, 1 - n.y * n.y)) / max(n.y, 0.05)
            let rocky = step(0.72, 1.02, steep + step(34, 62, p.y) * 0.4), snow = step(26, 40, p.y) * step(0.6, 0.85, n.y)
            let meadow = F3(0.066, 0.062, 0.036), rock = F3(0.135, 0.128, 0.118)
            return simd_mix(simd_mix(meadow, rock, F3(repeating: rocky)), F3(0.44, 0.47, 0.51), F3(repeating: snow))
        case "Fractured crags": return simd_mix(F3(0.15, 0.142, 0.132), F3(0.58, 0.63, 0.70), F3(repeating: step(19, 37, p.y) * step(0.55, 0.8, n.y)))
        case "Couloir snow": return F3(0.56, 0.61, 0.67)
        case "Shepherd trails": return F3(0.14, 0.12, 0.10)
        case "Trunks and boulders", "Field stones": return F3(0.10, 0.092, 0.08)
        default: return nil
        }
    }
}

private struct Camera { var name: String; var eye: F3; var aim: F3 }

private final class Stage {
    let scene = SCNScene()
    let eye = SCNNode()
    var extra: [Part] = []
    var cameras: [Camera] = []
    var near = RadianceGrid(origin: F3(-22, 0.4, -20), step: F3(1, 1, 1), count: SIMD3(45, 17, 45))
    var far = RadianceGrid(origin: F3(-60, -2, -60), step: F3(5, 5, 5), count: SIMD3(25, 9, 25))
    var flicker: (Double) -> Void = { _ in }

    init(_ kind: String) {
        eye.camera = SCNCamera()
        eye.camera!.fieldOfView = 48
        eye.camera!.zNear = 0.3
        eye.camera!.zFar = 700
        if kind == "world" { world() } else { court() }
        scene.rootNode.addChildNode(eye)
        lightValley(scene)
    }

    func stone(_ albedo: F3, _ rough: Double) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = SkyCycle.paint(SIMD3<Double>(albedo))
        m.roughness.contents = rough
        m.metalness.contents = 0.0
        return m
    }

    func block(_ c: F3, _ size: F3, _ m: SCNMaterial, _ name: String? = nil) {
        let box = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z), chamferRadius: 0)
        box.materials = [m]
        let node = SCNNode(geometry: box)
        node.simdPosition = c
        node.name = name
        node.castsShadow = true
        scene.rootNode.addChildNode(node)
    }

    func court() {
        let wall = stone(F3(0.26, 0.24, 0.21), 0.7), mud = stone(F3(0.10, 0.085, 0.065), 0.8), wet = stone(F3(0.03, 0.03, 0.028), 0.2)
        block(F3(0, -1, 0), F3(160, 2, 160), mud)
        block(F3(3, 0.01, 2), F3(7, 0.03, 5), wet)
        block(F3(-4, 0.01, -10.4), F3(5, 0.03, 3), wet)
        block(F3(0, 3.5, -13), F3(28, 7, 2), wall)
        block(F3(-13, 3.5, 0), F3(2, 7, 24), wall)
        block(F3(13, 3.5, 0), F3(2, 7, 24), wall)
        block(F3(-8, 3.5, 13), F3(12, 7, 2), wall)
        block(F3(8, 3.5, 13), F3(12, 7, 2), wall)
        block(F3(0, 6, 13), F3(4, 2, 2), wall)
        block(F3(-13, 6.5, 13), F3(6, 13, 6), wall, "tower0")
        block(F3(7, 2, -8), F3(6, 4, 5), wall)
        for (x, z) in [(Float(-3), Float(4)), (-1.6, 4), (0, 4), (-2.3, 5.4), (-0.8, 5.4), (2, 18), (-2, 18)] {
            let man = SCNNode(geometry: SCNCapsule(capRadius: 0.27, height: 1.8))
            man.geometry!.materials = [wall]
            man.simdPosition = F3(x, 0.9, z)
            man.name = "man"
            scene.rootNode.addChildNode(man)
        }
        for p in [F3(0, 3.2, 10.6), F3(0, 4.6, 16.5), F3(-9, 2.6, -9)] {
            let lamp = SCNNode()
            lamp.light = LightScale.flame(LightScale.torchCandela * 2)
            lamp.simdPosition = p
            scene.rootNode.addChildNode(lamp)
        }
        cameras = [
            Camera(name: "court", eye: F3(6, 11, 11), aim: F3(-3, 0, -5)), Camera(name: "gate", eye: F3(6, 2.2, 27), aim: F3(-1, 3, 12)),
            Camera(name: "corner", eye: F3(-3, 1.8, -3), aim: F3(-11, 1.5, -11)), Camera(name: "above", eye: F3(-30, 34, 34), aim: F3(0, 0, 0)),
            Camera(name: "tower", eye: F3(-3, 6, 6), aim: F3(-11, 0.5, 11)),
        ]
    }

    func world() {
        #if WORLD
        let root = scene.rootNode
        root.addChildNode(makeValley())
        root.addChildNode(makeHighlands())
        root.addChildNode(makeCitadel())
        let beacons = Beacons(scene)
        flicker = { beacons.update($0) }
        for g in Site.gates where g.kind == .gate {
            var part = Part(name: "gate\(g.id)")
            let y = groundHeight(Float(g.at.x), Float(g.at.z))
            let wide = g.side == .west || g.side == .east ? F3(0.32, 6, Float(g.width)) : F3(Float(g.width), 6, 0.32)
            Model.box(&part, F3(Float(g.at.x), y + 3, Float(g.at.z)), wide, F3(0.09, 0.07, 0.055))
            extra.append(part)
        }
        let edge = Site.walls.filter { $0.ring == .outer }.flatMap { [$0.from, $0.to] }
        func grid(_ low: F3, _ high: F3, _ step: F3) -> RadianceGrid { RadianceGrid(origin: low, step: step, count: SIMD3<Int32>(((high - low) / step).rounded(.up)) &+ 1) }
        near = grid(F3(Float(edge.map(\.x).min()!) - 9, 0.4, Float(edge.map(\.z).min()!) - 11), F3(Float(edge.map(\.x).max()!) + 9, 27, Float(edge.map(\.z).max()!) + 16), F3(1.25, 1.25, 1.25))
        far = grid(F3(Float(Site.west) - 4, -4, Float(Site.north) - 4), F3(Float(Site.east) + 4, 88, Float(Site.south) + 4), F3(4.6, 4.2, 4.6))
        func from(_ name: String, _ x: Float, _ z: Float, _ angle: Float, _ pitch: Float, _ far: Float) -> Camera {
            let aim = F3(x, groundHeight(x, z) + 2, z)
            return Camera(name: name, eye: aim + F3(sin(angle) * cos(pitch), sin(pitch), cos(angle) * cos(pitch)) * far, aim: aim)
        }
        cameras = [
            from("menu", 0, 0, 0.36, 0.25, 100), from("attacker", 0, 9, 0, 0.89, 115), from("defender", 0, 4, .pi, 0.89, 115), from("gate", 0, 7, 0.75, 0.16, 13),
            from("north", 8, -98, .pi, 0.42, 70), from("west", -54, -44, -1.5, 0.42, 70), from("east", 56, -52, 1.5, 0.42, 70),
        ]
        #endif
    }

    func aim(_ c: Camera) {
        eye.simdPosition = c.eye
        eye.simdLook(at: c.aim, up: F3(0, 1, 0), localFront: F3(0, 0, -1))
    }
}

private func panorama(_ stage: Stage, _ w: Int, _ h: Int) -> [Float] {
    guard let ground = stage.scene.background.contents as? MTLTexture, let even = stage.scene.lightingEnvironment.contents as? MTLTexture else { fatalError("sky has no cube maps") }
    let source = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void unroll(texturecube<float> clear [[texture(0)]], texturecube<float> even [[texture(1)]], device packed_float3 *o [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
        float3 real = 0.0, old = 0.0;
        for (int k = 0; k < 64; ++k) {
            float2 p = (float2(id) + (float2(k % 8, k / 8) + 0.5) / 8.0) / float2(\(w), \(h));
            float t = p.y * 3.14159265, u = (p.x - 0.5) * 6.2831853;
            float3 d = float3(sin(t) * cos(u), cos(t), sin(t) * sin(u)), q = d * float3(1.0, 1.0, -1.0);
            constexpr sampler s(filter::linear);
            float3 e = even.sample(s, q, level(0.0)).rgb;
            old += e;
            real += mix(min(clear.sample(s, q, level(0.0)).rgb, 2.0), e, smoothstep(0.16, 0.34, d.y));
        }
        o[id.y * \(w) + id.x] = real / 64.0;
        o[(id.y + \(h)) * \(w) + id.x] = old / 64.0;
    }
    """
    let pipe = try! gpu.makeComputePipelineState(function: try! gpu.makeLibrary(source: source, options: nil).makeFunction(name: "unroll")!)
    let out = gpu.makeBuffer(length: w * h * 24, options: .storageModeShared)!
    let c = queue.makeCommandBuffer()!, e = c.makeComputeCommandEncoder()!
    e.setComputePipelineState(pipe)
    e.setTextures([ground, even], range: 0..<2)
    e.setBuffer(out, offset: 0, index: 0)
    e.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    e.endEncoding()
    c.commit()
    c.waitUntilCompleted()
    return Array(UnsafeBufferPointer(start: out.contents().bindMemory(to: Float.self, capacity: w * h * 6), count: w * h * 6))
}

private func export(_ stage: Stage, _ path: String) {
    let model = Model(stage), w = 128, h = 64
    var out = Data("VSCN".utf8)
    func put<T>(_ list: [T]) { list.withUnsafeBytes { out.append(contentsOf: $0) } }
    put([Int32(model.triangles), Int32(model.fires.count), Int32(w), Int32(h), Int32(model.parts.count), Int32(stage.cameras.count), 0])
    put([model.moon.x, model.moon.y, model.moon.z, model.moon.w, model.moonTint.x, model.moonTint.y, model.moonTint.z, Float(Radiance.aureole), model.fireTint.x, model.fireTint.y, model.fireTint.z, Radiance.skyLevel])
    for g in [stage.near, stage.far] {
        put([g.origin.x, g.origin.y, g.origin.z, g.step.x, g.step.y, g.step.z])
        put([g.count.x, g.count.y, g.count.z])
    }
    for part in model.parts {
        put([Int32(part.name.utf8.count)])
        out.append(contentsOf: Array(part.name.utf8))
    }
    for (k, part) in model.parts.enumerated() { out.append(contentsOf: [UInt8](repeating: UInt8(k), count: part.tones.count)) }
    for part in model.parts { put(part.tones) }
    for part in model.parts { put(part.points) }
    put(model.fires)
    put(panorama(stage, w, h))
    for c in stage.cameras {
        stage.aim(c)
        let k = Float(tan(stage.eye.camera!.fieldOfView * .pi / 360)), e = stage.eye
        out.append(contentsOf: Array(c.name.utf8) + [UInt8](repeating: 0, count: 32 - c.name.utf8.count))
        for v in [e.simdWorldPosition, e.simdWorldRight * k * 504 / 328, e.simdWorldUp * k, e.simdWorldFront] { put([v.x, v.y, v.z]) }
    }
    try! out.write(to: URL(fileURLWithPath: path))
    print("\(path) \(out.count / 1_000_000) MB, \(model.triangles) triangles, \(model.fires.count) fires, parts \(model.parts.filter { !$0.tones.isEmpty }.map(\.name)), bounds \(model.bounds)")
}

private func resolve(_ radiance: Radiance, _ pixels: [Pixel]) -> [F4] {
    let source = "#include <metal_stdlib>\nusing namespace metal;\n" + Radiance.library(radiance.header!) + judge
    let pipe = try! gpu.makeComputePipelineState(function: try! gpu.makeLibrary(source: source, options: nil).makeFunction(name: "compare")!)
    let input = gpu.makeBuffer(bytes: pixels, length: pixels.count * MemoryLayout<Pixel>.stride)!, out = gpu.makeBuffer(length: pixels.count * 16)!
    let c = queue.makeCommandBuffer()!, e = c.makeComputeCommandEncoder()!
    e.setComputePipelineState(pipe)
    e.setBuffer(input, offset: 0, index: 0)
    e.setBuffer(out, offset: 0, index: 1)
    e.setTextures([radiance.near, radiance.far, radiance.state, radiance.contact], range: 0..<4)
    e.dispatchThreads(MTLSize(width: pixels.count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
    e.endEncoding()
    c.commit()
    c.waitUntilCompleted()
    return Array(UnsafeBufferPointer(start: out.contents().bindMemory(to: F4.self, capacity: pixels.count), count: pixels.count))
}

private func match(_ radiance: Radiance, _ path: String) -> Bool {
    guard let file = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return false }
    let v = file.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    let count = v.count / 9
    let pixels = (0..<count).map { i -> Pixel in
        let k = i * 9
        return Pixel(place: F4(v[k], v[k + 1], v[k + 2], 1), normal: F4(v[k + 3], v[k + 4], v[k + 5], 0), flat: F4(0, -1, 0, 0), albedo: .one)
    }
    var worst: Float = 0, sum: Float = 0, level: Float = 0
    for (i, g) in resolve(radiance, pixels).enumerated() {
        let gap = simd_reduce_max(simd_abs(F3(g.x, g.y, g.z) - F3(v[i * 9 + 6], v[i * 9 + 7], v[i * 9 + 8])))
        worst = max(worst, gap)
        sum += gap / Float(count)
        level += g.y / Float(count)
    }
    print(String(format: "shader against baker at %d points: mean light %.4f, mean gap %.5f, worst gap %.5f", count, level, sum, worst))
    return sum < level * 0.01
}

private final class Screen {
    let renderer = SCNRenderer(device: gpu, options: nil)
    let w: Int, h: Int
    let color, depth: MTLTexture
    var clock = 100.0

    init(_ stage: Stage, _ w: Int, _ h: Int) {
        (self.w, self.h) = (w, h)
        func make(_ f: MTLPixelFormat) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget]
            d.storageMode = f == .depth32Float ? .private : .shared
            return gpu.makeTexture(descriptor: d)!
        }
        color = make(.bgra8Unorm_srgb)
        depth = make(.depth32Float)
        renderer.scene = stage.scene
        renderer.pointOfView = stage.eye
    }

    @discardableResult func frame(_ radiance: Radiance?) -> Double {
        clock += 1.0 / 60
        radiance?.update(time: clock)
        SCNTransaction.flush()
        let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = color
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .store
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: clock, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: c, passDescriptor: p)
        c.commit()
        c.waitUntilCompleted()
        return (c.gpuEndTime - c.gpuStartTime) * 1000
    }

    func shot(_ path: String) {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        color.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let image = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!.makeImage()!
        try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        print("wrote", path)
    }
}

private func dress(_ stage: Stage, _ radiance: Radiance) {
    let begun = now()
    stage.scene.rootNode.enumerateHierarchy { node, _ in
        guard let moon = node.light, node.name?.hasPrefix("moon-") == true else { return }
        moon.intensity *= 1 - LightScale.moonDiffusion
        moon.shadowColor = NSColor(white: 0, alpha: 1)
    }
    radiance.attach(stage.scene)
    stage.scene.rootNode.enumerateHierarchy { node, _ in
        if node.name == "man" { radiance.press(x: node.simdPosition.x, y: 0, z: node.simdPosition.z, yaw: 0, width: 0.6, length: 0.6, depth: 0.55) }
    }
    print(String(format: "attached in %.1f ms, textures %.2f MB", (now() - begun) * 1000, Double(radiance.bytes) / 1e6))
}

@main struct Bench {
    static func main() {
        setbuf(stdout, nil)
        _ = NSApplication.shared
        let args = CommandLine.arguments, verb = args[1], kind = args[2], folder = args[3]
        if verb == "export" { return export(Stage(kind), "\(folder)/scene.bin") }
        let begun = now()
        let radiance = Radiance(url: URL(fileURLWithPath: "\(folder)/vesper.rad"))
        guard radiance.active else { print("no bake"); exit(1) }
        print(String(format: "loaded in %.1f ms", (now() - begun) * 1000))
        if verb == "match" { exit(match(radiance, "\(folder)/points.bin") ? 0 : 1) }
        let pair = [Stage(kind), Stage(kind)]
        dress(pair[1], radiance)
        if verb == "shots" {
            let screens = pair.map { Screen($0, 1512, 982) }
            for c in pair[0].cameras {
                for k in 0..<2 {
                    pair[k].aim(c)
                    for _ in 0..<4 { screens[k].frame(k == 1 ? radiance : nil) }
                    screens[k].shot("\(folder)/\(c.name)-\(k == 1 ? "after" : "before").png")
                }
            }
            if let name = radiance.header?.changes.first?.name {
                pair[1].aim(pair[1].cameras.last!)
                pair[1].scene.rootNode.childNode(withName: name, recursively: true)?.isHidden = true
                radiance.fall(name)
                var slow = 0.0
                for _ in 0..<100 {
                    let t = now()
                    radiance.update(time: screens[1].clock)
                    slow = max(slow, now() - t)
                    screens[1].frame(radiance)
                }
                screens[1].shot("\(folder)/\(pair[1].cameras.last!.name)-\(name)-fallen.png")
                let t = now()
                for _ in 0..<20 {
                    radiance.set(name, 0.5)
                    radiance.set(name, 1)
                }
                print(String(format: "one blend step %.2f ms of CPU", (now() - t) * 1000 / 40))
            }
        }
        if verb == "time" {
            let screens = pair.map { Screen($0, 3024, 1964) }
            for c in pair[0].cameras {
                var times: [[Double]] = [[], []]
                for _ in 0..<8 { for k in 0..<2 {
                    pair[k].aim(c)
                    for n in 0..<8 { let ms = screens[k].frame(k == 1 ? radiance : nil); if n > 2 { times[k].append(ms) } }
                } }
                let mid = times.map { $0.sorted()[$0.count / 4] }
                print(String(format: "%@ 3024x1964: without %.2f ms, with %.2f ms, cost %+.2f ms", c.name, mid[0], mid[1], mid[1] - mid[0]))
            }
        }
    }
}

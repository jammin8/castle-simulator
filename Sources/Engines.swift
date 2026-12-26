import AppKit
import Metal
import SceneKit
import simd

private typealias F3 = SIMD3<Float>
private typealias F4 = SIMD4<Float>

private let flightEnd = 3.0
private let armLength: Float = 4.3
private let pivotHeight: Float = 3.7
private let cupLift: Float = 0.43
private let restAngle: Float = -0.67
private let enginePoolCount = 4
private let puffsPerEngine = 60

private func ease(_ a: Double, _ b: Double, _ x: Double) -> Float {
    let t = Float(max(0, min(1, (x - a) / (b - a))))
    return t * t * (3 - 2 * t)
}

private func scatter(_ n: Int) -> Float {
    var h = UInt32(truncatingIfNeeded: n) &* 747796405 &+ 2891336453
    h = ((h >> ((h >> 28) + 4)) ^ h) &* 277803737
    return Float(((h >> 22) ^ h) >> 8) / 16777216
}

private func bitmap(_ size: Int, _ body: (Int, Int) -> F4) -> CGImage {
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    for y in 0..<size {
        for x in 0..<size {
            let c = simd_clamp(body(x, y), .zero, F4(repeating: 1))
            let k = (y * size + x) * 4
            pixels[k] = UInt8(c.x * c.w * 255)
            pixels[k + 1] = UInt8(c.y * c.w * 255)
            pixels[k + 2] = UInt8(c.z * c.w * 255)
            pixels[k + 3] = UInt8(c.w * 255)
        }
    }
    return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

private func grain(_ x: Int, _ y: Int) -> Float {
    let v = Float(y) / 128 * 2 * .pi
    let u = Float(x) + 2.6 * sin(v) + 1.4 * sin(v * 3 + Float(x) * 0.05)
    let i = Int(floor(u))
    let f = u - floor(u)
    let fine = scatter(i + 900) * (1 - f) + scatter(i + 901) * f
    let broad = 0.5 + 0.5 * sin(u * 0.31 + 2 * sin(u * 0.11))
    return fine * 0.6 + broad * 0.4
}

private struct TrailVertex {
    var corner: F3
    var meta: SIMD2<Float>
}

private let smokeTrailVertex = """
#pragma arguments
texture2d<float> engineTrail;

#pragma varyings
float2 puffUV;
float puffAlpha;

#pragma body
float2 corner = _geometry.position.xy;
uint e = uint(_geometry.texcoords[0].x + 0.5);
float idx = _geometry.texcoords[0].y;
float now = engineTrail.read(uint2(12u, 0u)).x;
float4 tA = engineTrail.read(uint2(e * 3u, 0u));
float4 tB = engineTrail.read(uint2(e * 3u + 1u, 0u));
float4 tC = engineTrail.read(uint2(e * 3u + 2u, 0u));
float gap = 0.01667;
float count = 60.0;
float life = gap * count;
float releaseAt = tA.w;
float endAt = tC.x;
float since = now - releaseAt;
int newest = int(floor(since / gap));
int ii = int(idx + 0.5);
int rem = ((newest - ii) % 60 + 60) % 60;
float k = float(newest - rem);
float born = releaseAt + k * gap;
float age = now - born;
bool live = tC.y > 0.5 && since >= 0.0 && k >= 0.0 && born < endAt && age >= 0.0 && age < life;
float alpha = 0.0;
if (live) {
    float s = k * gap;
    float3 basePos = tA.xyz + tB.xyz * s - float3(0.0, 0.5 * tB.w * s * s, 0.0);
    float u = age / life;
    float h0 = fract(sin(k * 12.9898 + float(e) * 7.13) * 43758.5453);
    float h1 = fract(sin(k * 78.233 + float(e) * 19.71) * 43758.5453);
    float h2 = fract(sin(k * 37.719 + float(e) * 31.37) * 43758.5453);
    float3 p = basePos + (float3(h0, h1, h2) - 0.5) * (0.08 + u * 0.8) + float3(0.5, 0.6, 0.0) * u;
    float size = 0.5 * (0.9 + 1.9 * u);
    float3 right = scn_frame.inverseViewTransform[0].xyz;
    float3 up = scn_frame.inverseViewTransform[1].xyz;
    _geometry.position.xyz = p + (right * corner.x + up * corner.y) * size;
    float fade = 1.0 - u;
    alpha = fade * fade * 0.50;
} else {
    _geometry.position.xyz = float3(0.0, -100.0, 0.0);
}
_geometry.normal = float3(0.0, 1.0, 0.0);
out.puffUV = corner;
out.puffAlpha = alpha;
"""

private let smokeTrailFragment = """
#pragma transparent
#pragma body
float d = length(in.puffUV);
float a = pow(saturate(1.0 - d), 2.0) * in.puffAlpha;
_output.color = float4(float3(0.60, 0.61, 0.65) * a, a);
"""

private let emberTrailVertex = """
#pragma arguments
texture2d<float> engineTrail;

#pragma varyings
float2 puffUV;
float puffAlpha;

#pragma body
float2 corner = _geometry.position.xy;
uint e = uint(_geometry.texcoords[0].x + 0.5);
float idx = _geometry.texcoords[0].y;
float now = engineTrail.read(uint2(12u, 0u)).x;
float4 tA = engineTrail.read(uint2(e * 3u, 0u));
float4 tB = engineTrail.read(uint2(e * 3u + 1u, 0u));
float4 tC = engineTrail.read(uint2(e * 3u + 2u, 0u));
float gap = 0.01667;
float count = 60.0;
float life = gap * count;
float releaseAt = tA.w;
float endAt = tC.x;
float since = now - releaseAt;
int newest = int(floor(since / gap));
int ii = int(idx + 0.5);
int rem = ((newest - ii) % 60 + 60) % 60;
float k = float(newest - rem);
float born = releaseAt + k * gap;
float age = now - born;
float u = saturate(age / life);
float heat = max(0.0, 1.0 - u * 1.7);
bool live = tC.y > 0.5 && since >= 0.0 && k >= 0.0 && born < endAt && age >= 0.0 && age < life && heat > 0.0;
float alpha = 0.0;
if (live) {
    float s = k * gap;
    float3 basePos = tA.xyz + tB.xyz * s - float3(0.0, 0.5 * tB.w * s * s, 0.0);
    float h0 = fract(sin(k * 12.9898 + float(e) * 7.13) * 43758.5453);
    float h1 = fract(sin(k * 78.233 + float(e) * 19.71) * 43758.5453);
    float h2 = fract(sin(k * 37.719 + float(e) * 31.37) * 43758.5453);
    float3 p = basePos + (float3(h0, h1, h2) - 0.5) * (0.08 + u * 0.8) + float3(0.5, 0.6, 0.0) * u;
    float size = 0.5 * (0.5 + 1.6 * heat);
    float3 right = scn_frame.inverseViewTransform[0].xyz;
    float3 up = scn_frame.inverseViewTransform[1].xyz;
    _geometry.position.xyz = p + (right * corner.x + up * corner.y) * size;
    alpha = heat * 0.44;
} else {
    _geometry.position.xyz = float3(0.0, -100.0, 0.0);
}
_geometry.normal = float3(0.0, 1.0, 0.0);
out.puffUV = corner;
out.puffAlpha = alpha;
"""

private let emberTrailFragment = """
#pragma transparent
#pragma body
float d = length(in.puffUV);
float a = pow(saturate(1.0 - d), 2.0) * in.puffAlpha;
_output.color = float4(float3(1.0, 0.42, 0.10) * a, a);
"""

private final class EngineTrailPool {
    private let smokeNode = SCNNode()
    private let emberNode = SCNNode()
    private let vertexBuffer: MTLBuffer?
    private let paramTexture: MTLTexture?
    private var params = [F4](repeating: .zero, count: 16)
    private var activeFlags = [Bool](repeating: false, count: enginePoolCount)
    private var dirty = true

    init(parent: SCNNode) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            vertexBuffer = nil
            paramTexture = nil
            return
        }
        let texDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 16, height: 1, mipmapped: false)
        texDesc.usage = .shaderRead
        texDesc.storageMode = .shared
        let tex = device.makeTexture(descriptor: texDesc)
        paramTexture = tex

        let quadCount = enginePoolCount * puffsPerEngine
        var vertices: [TrailVertex] = []
        var indices: [UInt16] = []
        vertices.reserveCapacity(quadCount * 4)
        indices.reserveCapacity(quadCount * 6)
        let corners: [F3] = [F3(-1, -1, 0), F3(1, -1, 0), F3(1, 1, 0), F3(-1, 1, 0)]
        for e in 0..<enginePoolCount {
            for p in 0..<puffsPerEngine {
                let base = UInt16(vertices.count)
                let meta = SIMD2<Float>(Float(e), Float(p))
                for c in corners { vertices.append(TrailVertex(corner: c, meta: meta)) }
                indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
            }
        }
        let stride = MemoryLayout<TrailVertex>.stride
        let buf = device.makeBuffer(bytes: vertices, length: vertices.count * stride, options: .storageModeShared)
        vertexBuffer = buf
        let sources: [SCNGeometrySource]
        if let buf {
            sources = [
                SCNGeometrySource(buffer: buf, vertexFormat: .float3, semantic: .vertex, vertexCount: vertices.count, dataOffset: MemoryLayout<TrailVertex>.offset(of: \.corner)!, dataStride: stride),
                SCNGeometrySource(buffer: buf, vertexFormat: .float2, semantic: .texcoord, vertexCount: vertices.count, dataOffset: MemoryLayout<TrailVertex>.offset(of: \.meta)!, dataStride: stride),
            ]
        } else {
            sources = []
        }
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let bounds = (SCNVector3(-60, -2, -50), SCNVector3(60, 48, 75))

        let smokeGeo = SCNGeometry(sources: sources, elements: [element])
        let smokeMat = SCNMaterial()
        smokeMat.lightingModel = .constant
        smokeMat.isDoubleSided = true
        smokeMat.writesToDepthBuffer = false
        smokeMat.readsFromDepthBuffer = true
        smokeMat.blendMode = .alpha
        smokeMat.shaderModifiers = [.geometry: smokeTrailVertex, .fragment: smokeTrailFragment]
        if let tex { smokeMat.setValue(SCNMaterialProperty(contents: tex), forKey: "engineTrail") }
        smokeGeo.materials = [smokeMat]
        smokeGeo.boundingBox = bounds
        smokeNode.geometry = smokeGeo
        smokeNode.boundingBox = bounds
        smokeNode.castsShadow = false
        smokeNode.renderingOrder = 20
        smokeNode.isHidden = true
        parent.addChildNode(smokeNode)

        let emberGeo = SCNGeometry(sources: sources, elements: [element])
        let emberMat = SCNMaterial()
        emberMat.lightingModel = .constant
        emberMat.isDoubleSided = true
        emberMat.writesToDepthBuffer = false
        emberMat.readsFromDepthBuffer = true
        emberMat.blendMode = .add
        emberMat.shaderModifiers = [.geometry: emberTrailVertex, .fragment: emberTrailFragment]
        if let tex { emberMat.setValue(SCNMaterialProperty(contents: tex), forKey: "engineTrail") }
        emberGeo.materials = [emberMat]
        emberGeo.boundingBox = bounds
        emberNode.geometry = emberGeo
        emberNode.boundingBox = bounds
        emberNode.castsShadow = false
        emberNode.renderingOrder = 21
        emberNode.isHidden = true
        parent.addChildNode(emberNode)

        flush(time: 0)
    }

    func reset() {
        for i in params.indices { params[i] = .zero }
        for i in activeFlags.indices { activeFlags[i] = false }
        dirty = true
        flush(time: 0)
    }

    func setShot(index: Int, shot: Shot?) {
        let base = index * 3
        let a: F4
        let b: F4
        let c: F4
        if let s = shot {
            a = F4(s.origin.x, s.origin.y, s.origin.z, Float(s.start + s.release))
            b = F4(s.velocity.x, s.velocity.y, s.velocity.z, s.gravity)
            c = F4(Float(s.start + flightEnd), 1, 0, 0)
            activeFlags[index] = true
        } else {
            a = .zero
            b = .zero
            c = .zero
            activeFlags[index] = false
        }
        if params[base] != a || params[base + 1] != b || params[base + 2] != c {
            params[base] = a
            params[base + 1] = b
            params[base + 2] = c
            dirty = true
        }
    }

    func flush(time: Double) {
        var anyActive = false
        for f in activeFlags where f { anyActive = true }
        let hide = !anyActive
        if smokeNode.isHidden != hide { smokeNode.isHidden = hide }
        if emberNode.isHidden != hide { emberNode.isHidden = hide }
        guard let tex = paramTexture else { return }
        if !anyActive && !dirty { return }
        params[12] = F4(Float(time), 0, 0, 0)
        params.withUnsafeBytes { raw in
            let ptr = raw.baseAddress!
            if dirty {
                tex.replace(region: MTLRegionMake2D(0, 0, 13, 1), mipmapLevel: 0, withBytes: ptr, bytesPerRow: 16 * 16)
                dirty = false
            } else {
                tex.replace(region: MTLRegionMake2D(12, 0, 1, 1), mipmapLevel: 0, withBytes: ptr + 12 * 16, bytesPerRow: 16 * 16)
            }
        }
    }
}

private struct Palette {
    let oak = Palette.surface(0.62, 0)
    let pale = Palette.surface(0.7, 0)
    let iron = Palette.surface(0.38, 0.85)
    let rope = Palette.surface(0.9, 0)
    let stone = Palette.surface(0.72, 0)
    let coal = Palette.surface(0.9, 0)
    let flame = SCNMaterial()
    let heart = SCNMaterial()
    let halo = SCNMaterial()

    static func surface(_ rough: CGFloat, _ metal: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.roughness.contents = NSColor(white: rough, alpha: 1)
        m.metalness.contents = NSColor(white: metal, alpha: 1)
        return m
    }

    init() {
        func wood(_ tint: F3) -> CGImage {
            bitmap(128) { x, y in
                let g = grain(x, y)
                let crack: Float = g < 0.24 ? 0.45 : 1
                return F4(tint * (0.5 + g * 0.9) * crack, 1)
            }
        }
        oak.diffuse.contents = wood(F3(0.36, 0.25, 0.16))
        pale.diffuse.contents = wood(F3(0.52, 0.39, 0.25))
        iron.diffuse.contents = NSColor(srgbRed: 0.29, green: 0.3, blue: 0.32, alpha: 1)
        stone.diffuse.contents = NSColor(srgbRed: 0.42, green: 0.42, blue: 0.43, alpha: 1)
        coal.diffuse.contents = NSColor(srgbRed: 0.1, green: 0.07, blue: 0.06, alpha: 1)
        coal.emission.contents = NSColor(srgbRed: 0.75, green: 0.17, blue: 0.02, alpha: 1)
        rope.diffuse.contents = bitmap(64) { x, y in
            let twist = 0.5 + 0.5 * sin(Float(x + y) / 64 * 2 * .pi * 4)
            return F4(F3(0.62, 0.52, 0.36) * (0.45 + 0.6 * twist), 1)
        }
        rope.diffuse.wrapS = .repeat
        rope.diffuse.wrapT = .repeat
        rope.diffuse.contentsTransform = SCNMatrix4MakeScale(1, 4, 1)
        for m in [oak, pale, rope] {
            m.diffuse.mipFilter = .linear
            m.diffuse.maxAnisotropy = 4
        }
        let disc = bitmap(64) { x, y in
            let d = simd_length(SIMD2(Float(x) - 31.5, Float(y) - 31.5)) / 31.5
            let a = pow(max(0, 1 - d), 2)
            return F4(1, 1, 1, a)
        }
        flame.diffuse.contents = NSColor(srgbRed: 1, green: 0.42, blue: 0.08, alpha: 1)
        heart.diffuse.contents = NSColor(srgbRed: 1, green: 0.86, blue: 0.48, alpha: 1)
        halo.diffuse.contents = disc
        halo.multiply.contents = NSColor(srgbRed: 1, green: 0.42, blue: 0.1, alpha: 1)
        halo.blendMode = .add
        for m in [flame, heart, halo] { m.lightingModel = .constant }
        halo.writesToDepthBuffer = false
        halo.isDoubleSided = true
    }
}

private func boulder(_ radius: Float, _ seed: Int, _ material: SCNMaterial) -> SCNGeometry {
    let p: Float = (1 + sqrt(5)) / 2
    let corners: [F3] = [F3(-1, p, 0), F3(1, p, 0), F3(-1, -p, 0), F3(1, -p, 0), F3(0, -1, p), F3(0, 1, p),
                         F3(0, -1, -p), F3(0, 1, -p), F3(p, 0, -1), F3(p, 0, 1), F3(-p, 0, -1), F3(-p, 0, 1)].map { simd_normalize($0) }
    let faces = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
                 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
    var triangles = stride(from: 0, to: faces.count, by: 3).map { [corners[faces[$0]], corners[faces[$0 + 1]], corners[faces[$0 + 2]]] }
    for _ in 0..<2 {
        triangles = triangles.flatMap { t -> [[F3]] in
            let a = simd_normalize(t[0] + t[1])
            let b = simd_normalize(t[1] + t[2])
            let c = simd_normalize(t[2] + t[0])
            return [[t[0], a, c], [t[1], b, a], [t[2], c, b], [a, b, c]]
        }
    }
    let phase = Float(seed) * 1.7
    func shape(_ d: F3) -> F3 {
        let lumps = sin(d.x * 3.1 + phase) * sin(d.y * 2.7 - phase) * 0.13 + sin(d.z * 6.3 + d.x * 4.7 + phase * 2) * 0.05
        let chip = scatter(Int((d.x * 97).rounded()) &* 7919 &+ Int((d.y * 97).rounded()) &* 131 &+ Int((d.z * 97).rounded()) &+ seed) * 0.08
        return d * F3(1, 0.88, 0.94) * radius * (1 + lumps - chip)
    }
    var points = [SCNVector3]()
    var normals = [SCNVector3]()
    for t in triangles {
        let q = t.map(shape)
        let flat = simd_normalize(simd_cross(q[1] - q[0], q[2] - q[0]))
        for i in 0..<3 {
            points.append(SCNVector3(q[i]))
            normals.append(SCNVector3(simd_normalize(flat * 0.7 + t[i] * 0.3)))
        }
    }
    let g = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals)],
                        elements: [SCNGeometryElement(indices: Array(0..<Int32(points.count)), primitiveType: .triangles)])
    g.materials = [material]
    return g
}

private func align(_ node: SCNNode, _ a: F3, _ b: F3) {
    let d = simd_normalize(b - a)
    node.simdPosition = (a + b) / 2
    node.simdOrientation = d.y < -0.9999 ? simd_quatf(angle: .pi, axis: F3(1, 0, 0)) : simd_quatf(from: F3(0, 1, 0), to: d)
}

private extension SCNNode {
    @discardableResult
    func beam(_ a: F3, _ b: F3, _ w: CGFloat, _ d: CGFloat, _ m: SCNMaterial) -> SCNNode {
        let g = SCNBox(width: w, height: CGFloat(simd_distance(a, b)), length: d, chamferRadius: min(w, d) * 0.12)
        g.chamferSegmentCount = 1
        g.materials = [m]
        let n = SCNNode(geometry: g)
        align(n, a, b)
        addChildNode(n)
        return n
    }

    @discardableResult
    func rod(_ a: F3, _ b: F3, _ r: CGFloat, _ m: SCNMaterial, _ sides: Int = 10) -> SCNNode {
        let g = SCNCylinder(radius: r, height: CGFloat(simd_distance(a, b)))
        g.radialSegmentCount = sides
        g.materials = [m]
        let n = SCNNode(geometry: g)
        align(n, a, b)
        addChildNode(n)
        return n
    }

    func hoop(_ center: F3, _ r: CGFloat, _ pipe: CGFloat, _ m: SCNMaterial, axis: F3 = F3(1, 0, 0), sides: Int = 18) {
        let g = SCNTorus(ringRadius: r, pipeRadius: pipe)
        g.ringSegmentCount = sides
        g.pipeSegmentCount = 6
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.simdPosition = center
        n.simdOrientation = simd_quatf(from: F3(0, 1, 0), to: axis)
        addChildNode(n)
    }
}

private struct Parts {
    let palette = Palette()
    let frame: SCNNode
    let wheels: SCNNode
    let arm: SCNNode
    let weight: SCNNode
    let drum: SCNNode
    let fire: SCNNode
    let rock: SCNGeometry
    let ember: SCNPlane

    init() {
        let p = palette
        let frame = SCNNode()
        for s: Float in [-1, 1] {
            frame.beam(F3(s * 1.2, 0.85, -2.95), F3(s * 1.2, 0.85, 2.95), 0.32, 0.36, p.oak)
            let top = F3(s * 0.98, pivotHeight, 0)
            for z: Float in [-1.75, 1.75] {
                frame.beam(F3(s * 1.2, 0.95, z), top + F3(0, 0.12, z * 0.07), 0.25, 0.27, p.oak)
                frame.beam(F3(s * 1.2, 0.72, z), F3(s * 1.2, 1.12, z), 0.38, 0.42, p.iron)
            }
            frame.beam(F3(s * 1.11, 2.1, -1.17), F3(s * 1.11, 2.1, 1.17), 0.18, 0.2, p.pale)
            frame.beam(F3(s * 1.2, 0.98, 0), F3(s * 1, pivotHeight - 0.2, 0), 0.2, 0.22, p.oak)
            frame.beam(top - F3(0, 0.3, 0), top + F3(0, 0.3, 0), 0.32, 0.5, p.iron)
            for y: Float in [2, 2.08, 2.16, 2.24] { frame.hoop(F3(s * 1.09, y, 1.05), 0.21, 0.035, p.rope, axis: F3(0, 1, 0), sides: 12) }
            frame.rod(F3(s * 1.03, 3.45, -0.1), F3(s * 1.2, 1.05, -2.8), 0.035, p.rope, 6)
            frame.rod(F3(s * 1.03, 3.45, 0.1), F3(s * 1.2, 1.05, 2.8), 0.035, p.rope, 6)
            frame.beam(F3(s * 0.72, 0.95, -2.55), F3(s * 0.72, 1.65, -2.55), 0.16, 0.34, p.oak)
        }
        for z: Float in [-2.8, -1.5, 1.65, 2.8] { frame.beam(F3(-1.4, 0.88, z), F3(1.4, 0.88, z), 0.28, 0.28, p.oak) }
        frame.rod(F3(-1.3, pivotHeight, 0), F3(1.3, pivotHeight, 0), 0.13, p.iron, 12)
        for i in 0..<5 {
            let z = 1.82 + Float(i) * 0.21
            frame.beam(F3(-1.08, 1.06, z), F3(1.08, 1.06, z), 0.07, 0.19, p.pale)
        }
        for z: Float in [1.68, 2.86] { frame.beam(F3(-1.1, 1.22, z), F3(1.1, 1.22, z), 0.26, 0.08, p.oak) }
        let load: [F3] = [F3(-0.78, 1.38, 2.0), F3(-0.2, 1.38, 2.05), F3(0.4, 1.38, 1.98), F3(0.85, 1.36, 2.35), F3(-0.5, 1.38, 2.52),
                          F3(0.12, 1.38, 2.54), F3(-0.42, 1.8, 2.24), F3(0.2, 1.8, 2.26)]
        for (i, at) in load.enumerated() {
            let n = SCNNode(geometry: boulder(0.31, i + 3, p.stone))
            n.simdPosition = at
            n.eulerAngles = SCNVector3(Float(i), Float(i) * 2.1, 0)
            frame.addChildNode(n)
        }
        let lamp = F3(1.42, 2.35, -2.75)
        frame.rod(F3(1.42, 0.85, -2.75), lamp - F3(0, 0.15, 0), 0.055, p.iron, 8)
        for (y, r) in [(Float(-0.13), CGFloat(0.18)), (0.1, 0.28), (0.34, 0.35)] { frame.hoop(lamp + F3(0, y, 0), r, 0.025, p.iron, axis: F3(0, 1, 0), sides: 14) }
        for i in 0..<8 {
            let a = Float(i) * .pi / 4
            let d = F3(cos(a), 0, sin(a))
            frame.rod(lamp + d * 0.17 - F3(0, 0.14, 0), lamp + d * 0.36 + F3(0, 0.4, 0), 0.02, p.iron, 5)
        }
        for i in 0..<5 {
            let a = Float(i) * 1.26
            let n = SCNNode(geometry: boulder(0.13, i + 40, p.coal))
            n.simdPosition = lamp + F3(cos(a) * 0.13, 0.05, sin(a) * 0.13)
            frame.addChildNode(n)
        }
        self.frame = frame.flattenedClone()

        let wheels = SCNNode()
        wheels.rod(F3(-1.85, 0, 0), F3(1.85, 0, 0), 0.09, p.iron)
        for s: Float in [-1, 1] {
            let x = s * 1.62
            let rim = SCNTube(innerRadius: 0.55, outerRadius: 0.71, height: 0.2)
            let tyre = SCNTube(innerRadius: 0.7, outerRadius: 0.75, height: 0.23)
            for (g, m) in [(rim, p.oak), (tyre, p.iron)] {
                g.radialSegmentCount = 28
                g.materials = [m]
                let n = SCNNode(geometry: g)
                n.position = SCNVector3(x, 0, 0)
                n.eulerAngles.z = .pi / 2
                wheels.addChildNode(n)
            }
            wheels.rod(F3(x - 0.17, 0, 0), F3(x + 0.17, 0, 0), 0.17, p.oak, 14)
            for i in 0..<8 {
                let a = Float(i) * .pi / 4
                let d = F3(0, cos(a), sin(a))
                wheels.beam(F3(x, 0, 0) + d * 0.12, F3(x, 0, 0) + d * 0.6, 0.09, 0.11, p.pale)
            }
        }
        self.wheels = wheels.flattenedClone()

        let arm = SCNNode()
        arm.beam(F3(0, 0, 1.55), F3(0, 0, -1.6), 0.36, 0.42, p.pale)
        arm.beam(F3(0, 0, -1.4), F3(0, 0, -armLength), 0.26, 0.3, p.pale)
        for z: Float in [1.2, 0.32, -0.32, -1.5, -2.9] { arm.beam(F3(0, 0, z - 0.06), F3(0, 0, z + 0.06), 0.41, 0.47, p.iron) }
        for i in 0..<7 { arm.hoop(F3(0, 0, -1.68 - Float(i) * 0.07), 0.2, 0.038, p.rope, axis: F3(0, 0, 1), sides: 10) }
        let cup = SCNTube(innerRadius: 0.38, outerRadius: 0.48, height: 0.26)
        cup.radialSegmentCount = 16
        cup.materials = [p.oak]
        let bowl = SCNNode(geometry: cup)
        bowl.simdPosition = F3(0, 0.2, -armLength)
        arm.addChildNode(bowl)
        arm.rod(F3(0, 0.04, -armLength), F3(0, 0.12, -armLength), 0.47, p.oak, 16)
        arm.hoop(F3(0, 0.29, -armLength), 0.47, 0.03, p.iron, axis: F3(0, 1, 0))
        self.arm = arm.flattenedClone()

        let weight = SCNNode()
        weight.rod(F3(-0.4, 0, 0), F3(0.4, 0, 0), 0.07, p.iron)
        for x: Float in [-0.34, 0.34] {
            weight.rod(F3(x, 0, 0), F3(x, -0.5, 0.36), 0.04, p.rope, 7)
            weight.rod(F3(x, 0, 0), F3(x, -0.5, -0.36), 0.04, p.rope, 7)
        }
        for y: Float in [-0.62, -0.87, -1.12, -1.37] {
            for s: Float in [-1, 1] {
                weight.beam(F3(-0.56, y, s * 0.46), F3(0.56, y, s * 0.46), 0.23, 0.08, p.oak)
                weight.beam(F3(s * 0.56, y, -0.46), F3(s * 0.56, y, 0.46), 0.08, 0.23, p.oak)
            }
        }
        weight.beam(F3(0, -1.5, -0.5), F3(0, -1.5, 0.5), 1.2, 0.08, p.oak)
        for x: Float in [-0.4, 0.4] {
            for z: Float in [-0.51, 0.51] { weight.beam(F3(x, -0.46, z), F3(x, -1.54, z), 0.11, 0.05, p.iron) }
        }
        for i in 0..<6 {
            let n = SCNNode(geometry: boulder(0.24, i + 20, p.stone))
            n.simdPosition = F3(Float(i % 3 - 1) * 0.33, -0.6, i < 3 ? -0.2 : 0.2)
            weight.addChildNode(n)
        }
        self.weight = weight.flattenedClone()

        let drum = SCNNode()
        drum.rod(F3(-0.95, 0, 0), F3(0.95, 0, 0), 0.13, p.oak, 12)
        for i in 0..<9 { drum.hoop(F3(Float(i - 4) * 0.075, 0, 0), 0.15, 0.038, p.rope, sides: 12) }
        for s: Float in [-1, 1] {
            for i in 0..<2 {
                let d = i == 0 ? F3(0, 0.46, 0) : F3(0, 0, 0.46)
                drum.rod(F3(s * 0.9, 0, 0) - d, F3(s * 0.9, 0, 0) + d, 0.035, p.pale, 7)
            }
        }
        self.drum = drum.flattenedClone()

        let fire = SCNNode()
        for i in 0..<5 {
            let inner = i == 0
            let a = Float(i) * .pi / 2
            let cone = SCNCone(topRadius: 0.01, bottomRadius: inner ? 0.14 : 0.13, height: inner ? 0.62 : 0.5)
            cone.radialSegmentCount = 8
            cone.materials = [inner ? p.heart : p.flame]
            let n = SCNNode(geometry: cone)
            n.simdPosition = inner ? F3(0, 0.3, 0) : F3(cos(a) * 0.13, 0.26, sin(a) * 0.13)
            fire.addChildNode(n)
        }
        self.fire = fire.flattenedClone()
        rock = boulder(0.4, 1, p.stone)
        ember = SCNPlane(width: 1, height: 1)
        ember.materials = [p.halo]
    }

    func sprite(_ plane: SCNPlane) -> SCNNode {
        let n = SCNNode(geometry: plane)
        n.constraints = [SCNBillboardConstraint()]
        n.castsShadow = false
        return n
    }
}

private struct Shot {
    var start: Double
    var release: Double
    var origin: F3
    var velocity: F3
    var gravity: Float
    var target: F3
    var angle: Float
    var spin: Float
    var fromYaw: Float
    var yaw: Float

    func position(_ t: Double) -> F3 {
        if t >= flightEnd { return target }
        let s = Float(t - release)
        return origin + velocity * s - F3(0, 0.5 * gravity * s * s, 0)
    }
}

private final class Engine {
    let attacker: Bool
    let base: F3
    let home: Float
    private let node = SCNNode()
    private let body = SCNNode()
    private let arm = SCNNode()
    private let weight: SCNNode
    private let drum: SCNNode
    private var axles = [SCNNode]()
    private let line: SCNNode
    private let loaded: SCNNode
    private let rock: SCNNode
    private let fire: SCNNode
    private let glow: SCNNode
    private var shot: Shot?
    private var last: Shot?
    private var yaw: Float
    private let phase: Double
    private var resting = false

    init(_ root: SCNNode, _ parts: Parts, attacker: Bool, x: Float, z: Float) {
        self.attacker = attacker
        base = F3(x, 0, z)
        home = attacker ? .pi : 0
        yaw = home
        phase = Double(x * 1.3 + z)
        weight = parts.weight.clone()
        drum = parts.drum.clone()
        fire = parts.fire.clone()
        glow = parts.sprite(parts.ember)
        loaded = SCNNode(geometry: parts.rock)
        rock = SCNNode(geometry: parts.rock)
        let cable = SCNCylinder(radius: 0.045, height: 1)
        cable.radialSegmentCount = 7
        cable.materials = [parts.palette.rope]
        line = SCNNode(geometry: cable)

        node.simdPosition = base
        root.addChildNode(node)
        node.addChildNode(body)
        body.addChildNode(parts.frame.clone())
        for z: Float in [-1.95, 1.95] {
            let w = parts.wheels.clone()
            w.simdPosition = F3(0, 0.75, z)
            body.addChildNode(w)
            axles.append(w)
        }
        arm.simdPosition = F3(0, pivotHeight, 0)
        arm.addChildNode(parts.arm.clone())
        weight.simdPosition = F3(0, 0, 1.35)
        arm.addChildNode(weight)
        loaded.simdPosition = F3(0, cupLift, -armLength)
        arm.addChildNode(loaded)
        body.addChildNode(arm)
        drum.simdPosition = F3(0, 1.4, -2.55)
        body.addChildNode(drum)
        body.addChildNode(line)
        fire.simdPosition = F3(1.42, 2.4, -2.75)
        fire.castsShadow = false
        body.addChildNode(fire)
        glow.simdPosition = F3(1.42, 2.7, -2.75)
        body.addChildNode(glow)
        rock.isHidden = true
        root.addChildNode(rock)
        _ = update(0)
    }

    func reset() {
        shot = nil
        last = nil
        yaw = home
        resting = false
        _ = update(0)
    }

    func busy(_ time: Double) -> Bool {
        guard let shot else { return false }
        return time - shot.start < flightEnd - 1e-6
    }

    func launch(_ target: F3, _ time: Double) -> Shot? {
        let delta = target - base
        var heading = atan2(delta.x, delta.z)
        heading = yaw + remainder(heading - yaw, 2 * .pi)
        let forward = F3(sin(heading), 0, cos(heading))
        var next = Shot(start: time, release: 0.4, origin: .zero, velocity: .zero, gravity: 16, target: target,
                        angle: 0.8, spin: 0, fromYaw: yaw, yaw: heading)
        for step in 0..<23 {
            next.gravity = 16 + Float(step) * 2
            for _ in 0..<10 {
                let a = next.angle
                let y = pivotHeight + armLength * sin(a) + cupLift * cos(a)
                let z = -armLength * cos(a) + cupLift * sin(a)
                next.origin = base + forward * z + F3(0, y, 0)
                let s = Float(flightEnd - next.release)
                next.velocity = (target - next.origin) / s + F3(0, 0.5 * next.gravity * s, 0)
                let flat = simd_dot(next.velocity, forward)
                next.angle = max(0.25, min(1.35, atan2(flat, next.velocity.y)))
                let sweep = next.angle - restAngle
                next.release = Double(max(0.28, min(0.6, 2 * sweep * armLength / simd_length(next.velocity))))
                next.spin = 2 * sweep / Float(next.release)
            }
            let a = next.angle
            next.origin = base + forward * (-armLength * cos(a) + cupLift * sin(a)) + F3(0, pivotHeight + armLength * sin(a) + cupLift * cos(a), 0)
            let s = Float(flightEnd - next.release)
            next.velocity = (target - next.origin) / s + F3(0, 0.5 * next.gravity * s, 0)
            if clears(next) { break }
        }
        last = shot
        shot = next
        resting = false
        return update(time)
    }

    private func clears(_ s: Shot) -> Bool {
        guard s.origin.z * s.target.z < 0, abs(s.target.z) > 4 else { return true }
        for z: Float in [-3, 0, 3] {
            let t = (z - s.origin.z) / s.velocity.z
            let p = s.position(s.release + Double(t))
            let towers: [Float] = [-36.65, -23.35, -6.65, 6.65, 23.35, 36.65]
            let near = towers.contains { abs(p.x - $0) < 3.3 }
            if p.y < (near ? (abs(p.x) < 12 ? 18.5 : 16) : 10.5) { return false }
        }
        return true
    }

    private func swing(_ s: Shot, _ t: Double) -> Float {
        if t < s.release {
            let k = Float(max(0, t) / s.release)
            return restAngle + (s.angle - restAngle) * k * k
        }
        let settled: Float = 1.5
        let q = Float(min(t, 1.5) - s.release)
        let a = s.angle - settled
        let free = settled + exp(-3 * q) * (a * cos(8 * q) + (s.spin + 3 * a) / 8 * sin(8 * q))
        return free + (restAngle - free) * ease(1.5, 2.8, t)
    }

    func update(_ time: Double) -> Shot? {
        let flicker = time * 11 + phase
        fire.simdScale = F3(1, Float(1.08 + 0.17 * sin(flicker) + 0.12 * sin(flicker * 1.73)), 1)
        fire.simdEulerAngles = F3(0.1 * Float(sin(flicker * 0.6)), Float(flicker * 0.2), 0.12 * Float(cos(flicker * 0.47)))
        glow.simdScale = F3(repeating: Float(2.9 + 0.22 * sin(flicker * 1.3)))

        if resting { return nil }
        if let s = shot, time - s.start > flightEnd + 1.1 {
            shot = nil
            last = nil
        }
        resting = shot == nil
        var angle = restAngle
        var recoil: Float = 0
        var sway: Float = 0
        var wound: Float = 0
        var roped = true
        var activeTrail: Shot? = nil
        if !rock.isHidden { rock.isHidden = true }
        if loaded.isHidden { loaded.isHidden = false }
        loaded.simdScale = F3(repeating: 1)
        if let s = shot {
            let t = max(0, time - s.start)
            yaw = s.fromYaw + (s.yaw - s.fromYaw) * ease(0, s.release * 0.75, t)
            angle = swing(s, t)
            sway = 0.5 * Float(exp(-1.6 * t) * sin(6 * t)) * (1 - ease(2, 2.9, t))
            if t >= s.release {
                let q = Float(t - s.release)
                recoil = -0.55 * exp(-2.4 * q) * sin(7 * q) * (1 - ease(2, 2.9, t))
                let hideLoaded = t < 2.8
                if loaded.isHidden != hideLoaded { loaded.isHidden = hideLoaded }
                loaded.simdScale = F3(repeating: max(0.01, ease(2.8, 2.98, t)))
            }
            wound = 14 * ease(1.5, 2.8, t)
            roped = t >= 1.5 || t <= 0
            if t >= s.release && t < flightEnd {
                if rock.isHidden { rock.isHidden = false }
                rock.simdPosition = s.position(t)
                rock.simdOrientation = simd_quatf(angle: Float(t - s.release) * 7, axis: simd_normalize(F3(1, 0.35, 0.2)))
            }
            activeTrail = t < s.release ? last : s
        }
        node.simdEulerAngles = F3(0, yaw, 0)
        body.simdPosition = F3(0, 0, recoil)
        for axle in axles { axle.simdEulerAngles = F3(recoil / 0.75, 0, 0) }
        arm.simdEulerAngles = F3(angle, 0, 0)
        weight.simdEulerAngles = F3(sway - angle, 0, 0)
        drum.simdEulerAngles = F3(wound, 0, 0)
        if line.isHidden != !roped { line.isHidden = !roped }
        if roped {
            let hook = F3(0, pivotHeight + 2.95 * sin(angle), -2.95 * cos(angle))
            let reel = F3(0, 1.4, -2.7)
            align(line, reel, hook)
            line.simdScale = F3(1, simd_distance(reel, hook), 1)
        }
        return activeTrail
    }
}

final class Engines {
    private var engines = [Engine]()
    private let trailPool: EngineTrailPool
    private let group = SCNNode()
    private var retired = false

    init(root: SCNNode) {
        let parts = Parts()
        group.name = "engines"
        root.addChildNode(group)
        trailPool = EngineTrailPool(parent: group)
        for (attacker, z) in [(true, Float(56)), (false, Float(-29))] {
            for x: Float in [-19, 19] { engines.append(Engine(group, parts, attacker: attacker, x: x, z: z)) }
        }
    }

    func reset() {
        for e in engines { e.reset() }
        trailPool.reset()
    }

    func retire() {
        retired = true
        group.removeFromParentNode()
    }

    func launch(attacker: Bool, target: SCNVector3, time: Double) {
        guard !retired else { return }
        let aim = F3(target)
        var bestIndex = -1
        var bestDist = Float.greatestFiniteMagnitude
        for i in engines.indices {
            let e = engines[i]
            if e.attacker == attacker && !e.busy(time) {
                let d = abs(e.base.x - aim.x)
                if d < bestDist {
                    bestDist = d
                    bestIndex = i
                }
            }
        }
        guard bestIndex >= 0 else { return }
        let activeTrail = engines[bestIndex].launch(aim, time)
        trailPool.setShot(index: bestIndex, shot: activeTrail)
        trailPool.flush(time: time)
    }

    func update(time: Double) {
        guard !retired else { return }
        for i in engines.indices {
            let trail = engines[i].update(time)
            trailPool.setShot(index: i, shot: trail)
        }
        trailPool.flush(time: time)
    }
}

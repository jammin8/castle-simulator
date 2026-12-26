import AppKit
import Metal
import MetalKit
import SceneKit
import UniformTypeIdentifiers
import simd

private func save(_ image: CGImage, _ path: String) {
    let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(out, image, nil)
    guard CGImageDestinationFinalize(out) else { fatalError("write \(path)") }
}

private let packShader = """
#include <metal_stdlib>
using namespace metal;
struct Spot { packed_float3 p; packed_float3 n; packed_float2 uv; float shade; float skin; };
struct Setup { float4 a; float4 b; float4 c; float4 d; float4 clip; float4 gain; };
struct Ray { float4 position [[position]]; float3 p; float3 n; float2 uv; float shade; float skin; };
struct Out { float4 color [[color(0)]]; float4 extra [[color(1)]]; };
constexpr sampler soft(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
vertex Ray stampVertex(uint id [[vertex_id]], device const Spot *spots [[buffer(0)]], constant Setup &s [[buffer(1)]]) {
    Spot v = spots[id];
    Ray r;
    float3 p = float3(v.p);
    float3 q = float3(dot(float4(p, 1.0), s.a), dot(float4(p, 1.0), s.b), dot(float4(p, 1.0), s.c));
    r.position = float4(s.clip.xy + q.xy * s.clip.zw, q.z, 1.0);
    r.position.xy = float2(r.position.x * 2.0 - 1.0, 1.0 - r.position.y * 2.0);
    r.p = p; r.n = float3(v.n); r.uv = float2(v.uv); r.shade = v.shade; r.skin = v.skin;
    return r;
}
fragment Out stampFragment(Ray r [[stage_in]], bool front [[front_facing]], constant Setup &s [[buffer(1)]],
    texture2d<float> diffuse [[texture(0)]], texture2d<float> cover [[texture(1)]], texture2d<float> normal [[texture(2)]]) {
    float2 uv = r.uv;
    if (s.d.x > 0.5 && cover.sample(soft, uv).r < 0.45) discard_fragment();
    float3 c = diffuse.sample(soft, uv).rgb;
    float3 m = normal.sample(soft, uv).xyz * 2.0 - 1.0;
    float3 dp1 = dfdx(r.p), dp2 = dfdy(r.p);
    float2 dx = dfdx(uv), dy = dfdy(uv);
    float r2 = max(dot(dx, dx) + dot(dy, dy), 1e-14);
    float3 along = normalize((dp1 * dx.x + dp2 * dy.x) / r2 + 1e-9), across = normalize((dp1 * dx.y + dp2 * dy.y) / r2 + 1e-9);
    float3 n = normalize(r.n);
    float3 eye = normalize(float3(s.c.xyz));
    if (dot(n, eye) > 0.0) n = -n;
    n = normalize(n + (along * m.x - across * m.y) * s.d.y);
    float2 e = float2(dot(n, normalize(s.a.xyz)), dot(n, normalize(s.b.xyz)));
    float l = dot(c, float3(0.2126, 0.7152, 0.0722));
    float green = smoothstep(0.0, 0.25, (c.g - c.r) / max(l, 0.01));
    Out o;
    o.color = float4(c * s.gain.rgb, 1.0);
    o.extra = float4(e * 0.5 + 0.5, mix(s.d.z, s.d.w, green), 1.0);
    return o;
}
fragment Out boughFragment(Ray r [[stage_in]], constant Setup &s [[buffer(1)]],
    texture2d<float> leaf [[texture(0)]], texture2d<float> leafN [[texture(1)]], texture2d<float> fir [[texture(2)]], texture2d<float> firN [[texture(3)]],
    texture2d<float> pine [[texture(4)]], texture2d<float> pineN [[texture(5)]]) {
    float2 uv = r.uv;
    float3 dp1 = dfdx(r.p), dp2 = dfdy(r.p);
    float2 dx = dfdx(uv), dy = dfdy(uv);
    float r2 = max(dot(dx, dx) + dot(dy, dy), 1e-14);
    float3 along = normalize((dp1 * dx.x + dp2 * dy.x) / r2 + 1e-9), across = normalize((dp1 * dx.y + dp2 * dy.y) / r2 + 1e-9);
    float3 n = normalize(r.n), c, bump;
    float thin = 0.0, dark = r.shade, high = 0.5;
    if (r.skin < 0.5) {
        float4 t = leaf.sample(soft, uv);
        float2 size = float2(leaf.get_width(), leaf.get_height());
        float lod = max(0.0, 0.5 * log2(max(dot(dx * size, dx * size), dot(dy * size, dy * size))));
        if (t.a * (1.0 + lod * 0.2) < 0.42) discard_fragment();
        c = t.rgb;
        float4 m = leafN.sample(soft, uv);
        bump = float3(m.xy * 2.0 - 1.0, 0.0);
        thin = m.z; dark *= mix(0.75, 1.0, m.a);
        high = 0.6;
    } else {
        float2 at = uv * 16.0;
        float3 p = pine.sample(soft, at).rgb, f = fir.sample(soft, at * 1.2).rgb;
        c = r.skin < 1.5 ? mix(p, p * float3(1.75, 1.15, 0.72), smoothstep(5.0, 11.0, r.p.y) * 0.8) : f;
        if (r.skin > 2.5) c = float3(0.150, 0.138, 0.122) * (0.55 + 0.75 * f.g / 0.065);
        bump = (r.skin < 1.5 ? pineN.sample(soft, at) : firN.sample(soft, at * 1.2)).xyz * 2.0 - 1.0;
    }
    float3 eye = normalize(float3(s.c.xyz));
    if (s.d.x > 0.5 && dot(n, eye) > 0.0) n = -n;
    n = normalize(n + (along * bump.x + across * bump.y) * high);
    float2 e = float2(dot(n, normalize(s.a.xyz)), dot(n, normalize(s.b.xyz)) * s.d.y);
    Out o;
    o.color = float4(c * s.gain.rgb, 1.0);
    o.extra = s.d.x > 0.5 ? float4(e * 0.5 + 0.5, thin, dark) : float4(e * 0.5 + 0.5, 1.0 - r.position.z, dark);
    return o;
}
struct Trim { uint2 from; uint2 to; uint2 size; uint scale; uint pass; };
kernel void shrink(texture2d<float> color [[texture(0)]], texture2d<float> extra [[texture(1)]], texture2d<float, access::write> outA [[texture(2)]], texture2d<float, access::write> outB [[texture(3)]], constant Trim &k [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float4 a = 0.0, b = 0.0; float w = 0.0;
    for (uint y = 0; y < k.scale; ++y) for (uint x = 0; x < k.scale; ++x) {
        uint2 p = k.from + id * k.scale + uint2(x, y);
        float4 c = color.read(p);
        a += float4(c.rgb * c.a, c.a); b += extra.read(p) * c.a; w += 1.0;
    }
    float cover = a.a / w;
    outA.write(float4(a.rgb / max(a.a, 1e-4), cover), k.to + id);
    outB.write(a.a > 0.0 ? b / a.a : float4(0.5, 0.5, 0.5, 0.0), k.to + id);
}
kernel void spread(texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]], texture2d<float, access::write> outA [[texture(2)]], texture2d<float, access::write> outB [[texture(3)]], constant Trim &k [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    uint2 p = id;
    float4 c = a.read(p), e = b.read(p);
    float seen = k.pass == 0 ? step(0.02, c.a) : step(0.001, dot(c.rgb, float3(1.0)));
    if (seen < 0.5) {
        float3 sum = 0.0; float4 other = 0.0; float w = 0.0;
        uint2 cell = p / k.size;
        for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
            int2 q = int2(p) + int2(x, y);
            if (any(q < 0) || any(uint2(q) >= uint2(a.get_width(), a.get_height())) || any(uint2(q) / k.size != cell)) continue;
            float4 n = a.read(uint2(q));
            float g = k.pass == 0 ? step(0.02, n.a) : step(0.001, dot(n.rgb, float3(1.0)));
            sum += n.rgb * g; other += b.read(uint2(q)) * g; w += g;
        }
        c.rgb = w > 0.0 ? sum / w : float3(0.0);
        if (w > 0.0) e = other / w;
    }
    outA.write(c, p); outB.write(e, p);
}
"""

private struct Spot { var p: (Float, Float, Float); var n: (Float, Float, Float); var uv: (Float, Float); var shade: Float; var skin: Float }
private struct Setup { var a, b, c, d, clip, gain: SIMD4<Float> }
private struct Trim { var from: SIMD2<UInt32>; var to: SIMD2<UInt32>; var size: SIMD2<UInt32>; var scale: UInt32; var pass: UInt32 }

private func spots(_ mesh: ForestMesh) -> [Spot] {
    var out: [Spot] = []
    for q in 0..<mesh.quads {
        for k in [0, 1, 2, 0, 2, 3] {
            let v = mesh.points[q * 4 + k]
            out.append(Spot(p: (v.p.x, v.p.y, v.p.z), n: (v.n.x, v.n.y, v.n.z), uv: (v.uv.x, v.uv.y), shade: v.shade, skin: Float(v.skin.rawValue)))
        }
    }
    return out
}

private final class Pack {
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue
    let stamp, bough: MTLRenderPipelineState
    let shrink, spread: MTLComputePipelineState
    let deep: MTLDepthStencilState
    let source: String, out: String

    init(_ source: String, _ out: String) {
        self.source = source
        self.out = out
        queue = device.makeCommandQueue()!
        let library = try! device.makeLibrary(source: packShader, options: nil)
        let gpu = device
        func pipe(_ name: String) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "stampVertex")
            d.fragmentFunction = library.makeFunction(name: name)
            d.colorAttachments[0].pixelFormat = .rgba16Float
            d.colorAttachments[1].pixelFormat = .rgba8Unorm
            d.depthAttachmentPixelFormat = .depth32Float
            return try! gpu.makeRenderPipelineState(descriptor: d)
        }
        stamp = pipe("stampFragment")
        bough = pipe("boughFragment")
        shrink = try! device.makeComputePipelineState(function: library.makeFunction(name: "shrink")!)
        spread = try! device.makeComputePipelineState(function: library.makeFunction(name: "spread")!)
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .less
        d.isDepthWriteEnabled = true
        deep = device.makeDepthStencilState(descriptor: d)!
    }

    func texture(_ w: Int, _ h: Int, _ format: MTLPixelFormat, shared: Bool = false, mips: Bool = false) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: mips)
        d.usage = format == .depth32Float ? .renderTarget : [.renderTarget, .shaderRead, .shaderWrite]
        d.storageMode = shared ? .shared : .private
        return device.makeTexture(descriptor: d)!
    }

    func image(_ path: String, color: Bool) -> MTLTexture {
        let loader = MTKTextureLoader(device: device)
        return try! loader.newTexture(URL: URL(fileURLWithPath: "\(source)/\(path)"), options: [.SRGB: color, .generateMipmaps: true, .textureStorageMode: MTLStorageMode.private.rawValue])
    }

    struct Job { var spots: [Spot]; var setup: Setup; var textures: [MTLTexture] }

    func draw(_ jobs: [Job], _ pipe: MTLRenderPipelineState, _ color: MTLTexture, _ extra: MTLTexture, _ depth: MTLTexture) {
        let run = queue.makeCommandBuffer()!, pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[1].texture = extra
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[1].loadAction = .clear
        pass.colorAttachments[1].clearColor = MTLClearColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 0)
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        let e = run.makeRenderCommandEncoder(descriptor: pass)!
        e.setRenderPipelineState(pipe)
        e.setDepthStencilState(deep)
        for job in jobs {
            var s = job.setup
            let c = s.clip, w = Double(color.width), h = Double(color.height)
            e.setScissorRect(MTLScissorRect(x: Int(Double(c.x) * w + 0.5), y: Int(Double(c.y) * h + 0.5), width: Int(Double(c.z) * w + 0.5), height: Int(Double(c.w) * h + 0.5)))
            guard !job.spots.isEmpty else { continue }
            e.setVertexBuffer(device.makeBuffer(bytes: job.spots, length: job.spots.count * MemoryLayout<Spot>.stride)!, offset: 0, index: 0)
            e.setVertexBytes(&s, length: MemoryLayout<Setup>.stride, index: 1)
            e.setFragmentBytes(&s, length: MemoryLayout<Setup>.stride, index: 1)
            for (i, t) in job.textures.enumerated() { e.setFragmentTexture(t, index: i) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: job.spots.count)
        }
        e.endEncoding()
        run.commit()
        run.waitUntilCompleted()
        if let error = run.error { fatalError("\(error)") }
    }

    func reduce(_ color: MTLTexture, _ extra: MTLTexture, _ a: MTLTexture, _ b: MTLTexture, from: SIMD2<UInt32> = .zero, to: SIMD2<UInt32> = .zero, size: SIMD2<UInt32>, scale: UInt32) {
        let run = queue.makeCommandBuffer()!, e = run.makeComputeCommandEncoder()!
        var k = Trim(from: from, to: to, size: size, scale: scale, pass: 0)
        e.setComputePipelineState(shrink)
        for (i, t) in [color, extra, a, b].enumerated() { e.setTexture(t, index: i) }
        e.setBytes(&k, length: MemoryLayout<Trim>.stride, index: 0)
        e.dispatchThreads(MTLSize(width: Int(size.x), height: Int(size.y), depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        e.endEncoding()
        run.commit()
        run.waitUntilCompleted()
    }

    func grow(_ a: MTLTexture, _ b: MTLTexture, cell: SIMD2<UInt32>, passes: Int) -> (MTLTexture, MTLTexture) {
        var set = [(a, b), (texture(a.width, a.height, a.pixelFormat), texture(b.width, b.height, b.pixelFormat))]
        for i in 0..<passes {
            let run = queue.makeCommandBuffer()!, e = run.makeComputeCommandEncoder()!
            var k = Trim(from: .zero, to: .zero, size: cell, scale: 1, pass: UInt32(i))
            e.setComputePipelineState(spread)
            for (i, t) in [set[0].0, set[0].1, set[1].0, set[1].1].enumerated() { e.setTexture(t, index: i) }
            e.setBytes(&k, length: MemoryLayout<Trim>.stride, index: 0)
            e.dispatchThreads(MTLSize(width: a.width, height: a.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            e.endEncoding()
            run.commit()
            run.waitUntilCompleted()
            set.swapAt(0, 1)
        }
        return set[0]
    }

    func pixels(_ t: MTLTexture) -> [Float] {
        let half = t.pixelFormat == .rgba16Float, wide = t.width * (half ? 8 : 4)
        let buffer = device.makeBuffer(length: wide * t.height, options: .storageModeShared)!
        let run = queue.makeCommandBuffer()!, e = run.makeBlitCommandEncoder()!
        e.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: t.width, height: t.height, depth: 1), to: buffer, destinationOffset: 0, destinationBytesPerRow: wide, destinationBytesPerImage: wide * t.height)
        e.endEncoding()
        run.commit()
        run.waitUntilCompleted()
        let n = t.width * t.height * 4
        if half { let p = buffer.contents().bindMemory(to: Float16.self, capacity: n); return (0..<n).map { Float(p[$0]) } }
        let p = buffer.contents().bindMemory(to: UInt8.self, capacity: n)
        return (0..<n).map { Float(p[$0]) / 255 }
    }

    func write(_ data: [Float], _ w: Int, _ h: Int, _ name: String, color: Bool) {
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<w * h {
            for c in 0..<4 {
                var x = max(0, min(1, data[i * 4 + c]))
                if color && c < 3 { x = x <= 0.0031308 ? x * 12.92 : 1.055 * powf(x, 1 / 2.4) - 0.055 }
                bytes[i * 4 + c] = UInt8(x * 255 + 0.5)
            }
        }
        save(CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!, "\(out)/\(name).png")
    }

    func model(_ name: String, _ pick: (String) -> Bool) -> [(material: String, spots: [Spot])] {
        let folder = "\(source)/\(name)"
        let json = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(name).gltf"))) as! [String: Any]
        let bin = try! Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(name).bin"), options: .alwaysMapped)
        let accessors = json["accessors"] as! [[String: Any]], views = json["bufferViews"] as! [[String: Any]], meshes = json["meshes"] as! [[String: Any]], materials = json["materials"] as! [[String: Any]]
        func floats(_ k: Int, _ n: Int) -> [Float] {
            let a = accessors[k], v = views[a["bufferView"] as! Int]
            let at = (v["byteOffset"] as? Int ?? 0) + (a["byteOffset"] as? Int ?? 0), count = a["count"] as! Int, stride = v["byteStride"] as? Int ?? n * 4
            return bin.withUnsafeBytes { b in (0..<count * n).map { b.loadUnaligned(fromByteOffset: at + $0 / n * stride + $0 % n * 4, as: Float.self) } }
        }
        func whole(_ k: Int) -> [Int] {
            let a = accessors[k], v = views[a["bufferView"] as! Int], at = (v["byteOffset"] as? Int ?? 0) + (a["byteOffset"] as? Int ?? 0), count = a["count"] as! Int, wide = a["componentType"] as! Int == 5125
            return bin.withUnsafeBytes { b in (0..<count).map { wide ? Int(b.loadUnaligned(fromByteOffset: at + $0 * 4, as: UInt32.self)) : Int(b.loadUnaligned(fromByteOffset: at + $0 * 2, as: UInt16.self)) } }
        }
        var found: [(String, [Spot])] = []
        for node in json["nodes"] as! [[String: Any]] where pick(node["name"] as! String) {
            guard let m = node["mesh"] as? Int else { continue }
            for part in meshes[m]["primitives"] as! [[String: Any]] {
                let at = part["attributes"] as! [String: Int], p = floats(at["POSITION"]!, 3), n = floats(at["NORMAL"]!, 3), t = floats(at["TEXCOORD_0"]!, 2)
                found.append((materials[part["material"] as! Int]["name"] as! String, whole(part["indices"] as! Int).map { i in
                    Spot(p: (p[i * 3], p[i * 3 + 1], p[i * 3 + 2]), n: (n[i * 3], n[i * 3 + 1], n[i * 3 + 2]), uv: (t[i * 2], t[i * 2 + 1]), shade: 1, skin: 0)
                }))
            }
        }
        return found
    }

    func clip(_ c: ForestCell) -> SIMD4<Float> { SIMD4(c.x / 2048, c.y / 3072, c.w / 2048, c.h / 3072) }

    func leaves() {
        let twigs = "fir_sapling_medium/textures", big = (texture(4096, 6144, .rgba16Float), texture(4096, 6144, .rgba8Unorm), texture(4096, 6144, .depth32Float))
        let fir = [image("\(twigs)/fir_sapling_medium_twigs_diff_2k.jpg", color: true), image("\(twigs)/twigs_alpha.png", color: false), image("\(twigs)/fir_sapling_medium_twigs_nor_gl_2k.jpg", color: false)]
        var jobs: [Job] = []
        func flat(_ cell: ForestCell, _ box: [Float], _ textures: [MTLTexture], gain: SIMD3<Float>, thin: Float) {
            let x0 = box[0], y0 = box[1], x1 = box[2], y1 = box[3]
            func corner(_ u: Float, _ v: Float) -> Spot { Spot(p: (u, v, 0), n: (0, 0, -1), uv: (x0 + (x1 - x0) * v, y1 + (y0 - y1) * u), shade: 1, skin: 0) }
            let q = [corner(0, 0), corner(1, 0), corner(1, 1), corner(0, 0), corner(1, 1), corner(0, 1)]
            jobs.append(Job(spots: q, setup: Setup(a: SIMD4(0.96, 0, 0, 0.02), b: SIMD4(0, 0.96, 0, 0.02), c: SIMD4(0, 0, 1, 0.5), d: SIMD4(1, 1, 0.12, thin), clip: clip(cell), gain: SIMD4(gain, 1)), textures: textures))
        }
        let boxes: [[Float]] = [[118, 26, 276, 202], [416, 22, 604, 240], [193, 252, 414, 500], [403, 284, 614, 534]]
        for (i, b) in boxes.enumerated() { flat(ForestAtlas.sprays[i], b.map { $0 / 640 }, fir, gain: SIMD3(1, 1, 1), thin: 0.9) }
        let fern = [image("fern_02/textures/fern_02_diff_2k.jpg", color: true), image("fern_02/textures/Alpha.png", color: false), image("fern_02/textures/fern_02_nor_gl_2k.jpg", color: false)]
        flat(ForestAtlas.fern, [186, 10, 278, 456].map { $0 / 600 }, fern, gain: SIMD3(1, 1, 1), thin: 0.95)
        let bark = [image("pine_sapling_small/textures/pine_sapling_small_bark_diff_2k.jpg", color: true), fir[1], image("pine_sapling_small/textures/pine_sapling_small_bark_nor_gl_2k.jpg", color: false)]
        let needles = [image("pine_sapling_small/textures/pine_sapling_small_twig_diff_2k.jpg", color: true), image("pine_sapling_small/textures/twig_alpha.png", color: false), image("pine_sapling_small/textures/pine_sapling_small_twig_nor_gl_2k.jpg", color: false)]
        for (i, name) in ["a", "b", "c"].enumerated() {
            let parts = model("pine_sapling_small") { $0.hasSuffix("_\(name)") }
            let ys = parts.flatMap { $0.spots.map(\.p.1) }, high = ys.max()!, low = high * 0.42
            let wide = parts.flatMap { $0.spots.filter { $0.p.1 > low }.map { abs($0.p.0) } }.max()! * 1.02
            for part in parts {
                let leafy = part.material.contains("twig")
                jobs.append(Job(spots: part.spots, setup: Setup(a: SIMD4(0, 0.97 / (high - low), 0, -low * 0.97 / (high - low)), b: SIMD4(0.5 / wide, 0, 0, 0.5), c: SIMD4(0, 0, -0.4, 0.5), d: SIMD4(leafy ? 1 : 0, 0.6, 0.1, 0.85), clip: clip(ForestAtlas.clumps[i]), gain: SIMD4(1, 1, 1, 1)), textures: leafy ? needles : bark))
            }
        }
        let blade = [image("grass_medium_01/textures/grass_medium_01_diff_2k.jpg", color: true), image("grass_medium_01/textures/Alpha.png", color: false), image("grass_medium_01/textures/grass_medium_01_nor_gl_2k.jpg", color: false)]
        for (i, names) in [["tall_a", "tall_b", "tall_c", "mid_a", "tall_a"], ["tall_c", "mid_b", "tall_b", "mid_c", "tall_c"]].enumerated() {
            for (k, name) in names.enumerated() {
                for part in model("grass_medium_01", { $0.contains(name) }) {
                    jobs.append(Job(spots: part.spots, setup: Setup(a: SIMD4(0, 2.9, 0, 0.0), b: SIMD4(2.4 * (k % 2 == 0 ? 1 : -1), 0, 0.4, 0.2 + 0.15 * Float(k)), c: SIMD4(0, 0, -0.5, 0.5), d: SIMD4(1, 0.3, 0.5, 0.9), clip: clip(ForestAtlas.grass[i]), gain: SIMD4(1, 1, 1, 1)), textures: blade))
                }
            }
        }
        draw(jobs, stamp, big.0, big.1, big.2)
        let a = texture(2048, 3072, .rgba16Float, mips: true), b = texture(2048, 3072, .rgba8Unorm, mips: true)
        reduce(big.0, big.1, a, b, size: SIMD2(2048, 3072), scale: 2)
        var tones = pixels(a), extras = pixels(b)
        func level(_ cells: [ForestCell], _ goal: Float, _ data: inout [Float]) {
            var sum: Float = 0, w: Float = 0
            func each(_ body: (Int) -> Void) { for c in cells { for y in Int(c.y)..<Int(c.y + c.h) { for x in Int(c.x)..<Int(c.x + c.w) { body((y * 2048 + x) * 4) } } } }
            each { sum += (data[$0] * 0.2126 + data[$0 + 1] * 0.7152 + data[$0 + 2] * 0.0722) * data[$0 + 3]; w += data[$0 + 3] }
            let gain = goal / max(1e-4, sum / w)
            print("level", sum / w, "to", goal)
            each { for c in 0..<3 { data[$0 + c] *= gain } }
        }
        for c in ForestAtlas.sprays {
            let n = 512, x0 = Int(c.x), y0 = Int(c.y)
            var tag = [Int](repeating: 0, count: n * n), best = 0, most = 0, next = 0
            for start in 0..<n * n where tag[start] == 0 && tones[((y0 + start / n) * 2048 + x0 + start % n) * 4 + 3] > 0.05 {
                next += 1
                var queue = [start], size = 0
                tag[start] = next
                while let k = queue.popLast() {
                    size += 1
                    for j in max(0, k / n - 2)...min(n - 1, k / n + 2) {
                        for i in max(0, k % n - 2)...min(n - 1, k % n + 2) where tag[j * n + i] == 0 && tones[((y0 + j) * 2048 + x0 + i) * 4 + 3] > 0.05 { tag[j * n + i] = next; queue.append(j * n + i) }
                    }
                }
                if size > most { (most, best) = (size, next) }
            }
            for k in 0..<n * n where tag[k] != best { tones[((y0 + k / n) * 2048 + x0 + k % n) * 4 + 3] = 0 }
        }
        level(ForestAtlas.sprays, 0.058, &tones)
        level(ForestAtlas.clumps, 0.062, &tones)
        for c in ForestAtlas.clumps { for y in Int(c.y)..<Int(c.y + c.h) { for x in Int(c.x)..<Int(c.x + c.w) { let i = (y * 2048 + x) * 4; tones[i] *= 0.88; tones[i + 1] *= 1.08; tones[i + 2] *= 1.02 } } }
        level([ForestAtlas.fern], 0.080, &tones)
        level(ForestAtlas.grass, 0.095, &tones)
        put(tones, a)
        put(extras, b)
        mip([a, b])
        let wood = [a, b, image("firbark/bark_diff.jpg", color: true), image("firbark/bark_nor_gl.jpg", color: false), Scans.shared.maps(.bark)!.albedo, Scans.shared.maps(.bark)!.normal]
        jobs = []
        func top(_ mesh: ForestMesh, _ cell: ForestCell) {
            let h = ForestBough.half
            jobs.append(Job(spots: spots(mesh), setup: Setup(a: SIMD4(1 / 1.04, 0, 0, 0), b: SIMD4(0, 0, 0.5 / h, 0.5), c: SIMD4(0, -0.7, 0, 0.5), d: SIMD4(1, 1, 0, 0), clip: clip(cell), gain: SIMD4(1, 1, 1, 1)), textures: wood))
        }
        for i in 0..<4 { top(ForestBough.fir[i], ForestAtlas.firs[i]) }
        for i in 0..<2 { top(ForestBough.pine[i], ForestAtlas.pines[i]) }
        top(ForestBough.dead, ForestAtlas.dead)
        draw(jobs, bough, big.0, big.1, big.2)
        let c = texture(2048, 3072, .rgba16Float), d = texture(2048, 3072, .rgba8Unorm)
        reduce(big.0, big.1, c, d, size: SIMD2(2048, 3072), scale: 2)
        let more = pixels(c), rest = pixels(d)
        for y in 512..<3072 where y < 2048 || y >= 2560 {
            for x in 0..<(y < 2048 ? 2048 : 1024) { for k in 0..<4 { let i = (y * 2048 + x) * 4 + k; tones[i] = more[i]; extras[i] = rest[i] } }
        }
        put(tones, a)
        put(extras, b)
        let (e, f) = grow(a, b, cell: SIMD2(512, 512), passes: 24)
        write(pixels(e), 2048, 3072, "forest-leaf-albedo", color: true)
        write(pixels(f), 2048, 3072, "forest-leaf-normal", color: false)
    }

    func put(_ data: [Float], _ t: MTLTexture) {
        let half = t.pixelFormat == .rgba16Float, wide = t.width * (half ? 8 : 4)
        let buffer = device.makeBuffer(length: wide * t.height, options: .storageModeShared)!
        if half { let p = buffer.contents().bindMemory(to: Float16.self, capacity: data.count); for i in data.indices { p[i] = Float16(data[i]) } }
        else { let p = buffer.contents().bindMemory(to: UInt8.self, capacity: data.count); for i in data.indices { p[i] = UInt8(max(0, min(1, data[i])) * 255 + 0.5) } }
        let run = queue.makeCommandBuffer()!, e = run.makeBlitCommandEncoder()!
        e.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: wide, sourceBytesPerImage: wide * t.height, sourceSize: MTLSize(width: t.width, height: t.height, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        e.endEncoding()
        run.commit()
        run.waitUntilCompleted()
    }

    func mip(_ list: [MTLTexture]) {
        let run = queue.makeCommandBuffer()!, e = run.makeBlitCommandEncoder()!
        for t in list { e.generateMipmaps(for: t) }
        e.endEncoding()
        run.commit()
        run.waitUntilCompleted()
    }

    func tile(_ folder: String, _ color: String, _ normal: String?, _ name: String, _ goal: SIMD3<Float>, _ keep: Float) {
        let size = 1024, t = image("\(folder)/\(color).jpg", color: true)
        let half = texture(size, size, .rgba16Float)
        let shader = try! device.makeLibrary(source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void halve(texture2d<float> a [[texture(0)]], texture2d<float, access::write> b [[texture(1)]], uint2 id [[thread_position_in_grid]]) { b.write(float4(a.read(id, 1).rgb, 1.0), id); }", options: nil)
        let pipe = try! device.makeComputePipelineState(function: shader.makeFunction(name: "halve")!)
        func run(_ from: MTLTexture) -> [Float] {
            let r = queue.makeCommandBuffer()!, e = r.makeComputeCommandEncoder()!
            e.setComputePipelineState(pipe)
            e.setTexture(from, index: 0)
            e.setTexture(half, index: 1)
            e.dispatchThreads(MTLSize(width: size, height: size, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            e.endEncoding()
            r.commit()
            r.waitUntilCompleted()
            return pixels(half)
        }
        var c = run(t), mean = SIMD3<Float>()
        for i in 0..<size * size {
            let l = c[i * 4] * 0.2126 + c[i * 4 + 1] * 0.7152 + c[i * 4 + 2] * 0.0722
            for k in 0..<3 { c[i * 4 + k] = l + (c[i * 4 + k] - l) * keep; mean[k] += c[i * 4 + k] / Float(size * size) }
        }
        for i in 0..<size * size { for k in 0..<3 { c[i * 4 + k] = min(0.8, c[i * 4 + k] * goal[k] / mean[k]) } }
        write(c, size, size, "\(name)-albedo", color: true)
        if let normal { write(run(image("\(folder)/\(normal).jpg", color: false)), size, size, "\(name)-normal", color: false) }
    }

    func distant() {
        let sheet = Forest.sheet, cell = Forest.cell, wide = Int(sheet.x), tall = Int(sheet.y), scale = 3
        let block = SIMD2(Int(cell.x) * 8, Int(cell.y) * 4)
        let big = (texture(block.x * scale, block.y * scale, .rgba16Float), texture(block.x * scale, block.y * scale, .rgba8Unorm), texture(block.x * scale, block.y * scale, .depth32Float))
        let a = texture(wide, tall, .rgba16Float), b = texture(wide, tall, .rgba8Unorm)
        put([Float](repeating: 0, count: wide * tall * 4), a)
        put([Float](repeating: 0.5, count: wide * tall * 4), b)
        let wood = [Forest.load("forest-leaf-albedo", device)!, Forest.load("forest-leaf-normal", device)!, Forest.load("forest-bark-albedo", device)!, Forest.load("forest-bark-normal", device)!, Scans.shared.maps(.bark)!.albedo, Scans.shared.maps(.bark)!.normal]
        for kind in ForestKind.allCases where kind.tree {
            let mesh = kind.meshes()[0], points = mesh.points
            let high = points.map(\.p.y).max()!, radius = points.map { simd_length(SIMD2($0.p.x, $0.p.z)) }.max()!
            var seen = ForestMesh()
            let veil = kind.recipe!.sort == .spruce ? kind.recipe!.height * (kind.recipe!.bare + 0.14) : 1e6
            for q in 0..<mesh.quads where mesh.points[q * 4].skin != .fir || (0..<4).contains(where: { mesh.points[q * 4 + $0].p.y < veil }) { seen.points += mesh.points[q * 4..<q * 4 + 4] }
            let list = spots(seen), middle = SIMD3<Float>(0, high / 2, 0)
            var jobs: [Job] = []
            for row in 0..<4 {
                for way in 0..<8 {
                    let x = Float(way) * .pi / 4, y = Float(row) * Forest.tier
                    let toward = SIMD3(sin(x) * cos(y), sin(y), cos(x) * cos(y)), right = SIMD3(cos(x), 0, -sin(x)), up = simd_cross(toward, right)
                    let half = SIMD2(radius, high / 2 * cos(y) + radius * sin(y)), deep = radius * cos(y) + high / 2 * sin(y)
                    let margin = SIMD2<Float>(4 / cell.x, 4 / cell.y), inner = SIMD2<Float>(1, 1) - 2 * margin
                    func plane(_ v: SIMD3<Float>, _ h: Float, _ k: Float, _ m: Float) -> SIMD4<Float> { SIMD4(v / (2 * h) * k, (0.5 - simd_dot(middle, v) / (2 * h)) * abs(k) + (k < 0 ? abs(k) - 2 * (0.5 - simd_dot(middle, v) / (2 * h)) * abs(k) : 0) + m) }
                    jobs.append(Job(spots: list, setup: Setup(a: plane(right, half.x, inner.x, margin.x), b: plane(up, half.y, -inner.y, margin.y), c: plane(toward, deep, -1, 0), d: SIMD4(0, -1, 0, 0), clip: SIMD4(Float(way) / 8, Float(row) / 4, 0.125, 0.25), gain: SIMD4(1, 1, 1, 1)), textures: wood))
                }
            }
            draw(jobs, bough, big.0, big.1, big.2)
            let k = kind.rawValue
            reduce(big.0, big.1, a, b, to: SIMD2(UInt32(k % 4 * block.x), UInt32(k / 4 * block.y)), size: SIMD2(UInt32(block.x), UInt32(block.y)), scale: UInt32(scale))
            print(kind, "quads", kind.meshes().map(\.quads), "radius", radius, "height", high)
        }
        let (e, f) = grow(a, b, cell: SIMD2(UInt32(cell.x), UInt32(cell.y)), passes: 10)
        write(pixels(e), wide, tall, "forest-far-albedo", color: true)
        write(pixels(f), wide, tall, "forest-far-normal", color: false)
    }
}

private func bake(_ a: [String]) {
    try? FileManager.default.createDirectory(atPath: a[3], withIntermediateDirectories: true)
    let pack = Pack(a[2], a[3])
    if a[1] == "leaves" {
        pack.leaves()
        pack.tile("firbark", "bark_diff", "bark_nor_gl", "forest-bark", SIMD3(0.074, 0.063, 0.053), 0.7)
        pack.tile("forest_ground_06", "Diffuse", nil, "forest-litter", SIMD3(0.070, 0.048, 0.033), 0.75)
    } else { pack.distant() }
}

#if FOREST_STUDIO
final class Battle {}
struct CameraPose { var x = 0.0, rise = 0.0, z = 0.0, distance = 0.0, eye = SIMD3<Double>.zero, angle = 0.0, pitch = 0.0 }
final class Director {
    var sharp = SIMD3<Double>.zero
    var sway = (0.0, 0.0, 0.0)
    var lens = 48.0, cuts = 0, tempo = 1.0
    func reset() {}
    func manual(at time: Double) -> Bool { true }
    func shot(_ battle: Battle, time: Double) -> CameraPose { CameraPose() }
}
#endif

private func rise(_ x: Float, _ z: Float) -> Float { (forestNoise(x * 0.05, z * 0.05) - 0.5) * 6 + forestNoise(x * 0.3, z * 0.3) * 0.5 + max(0, -z) * 0.22 }

private final class Lab {
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue
    let renderer: SCNRenderer
    let scene = SCNScene()
    let eye = SCNNode()
    let w: Int, h: Int
    let color, shared, depth: MTLTexture
    var forest: Forest!
    var lens: Lens!
    var focus = SIMD3<Float>.zero
    var clock = 0.0

    init(_ real: Bool) {
        queue = device.makeCommandQueue()!
        let gpu = device, part = Int(ProcessInfo.processInfo.environment["PART"] ?? "1") ?? 1, wide = 3024 / part, tall = 1964 / part
        (w, h) = (wide, tall)
        func make(_ f: MTLPixelFormat, _ mode: MTLStorageMode) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: wide, height: tall, mipmapped: false)
            d.usage = f == .depth32Float ? .renderTarget : [.renderTarget, .shaderRead]
            d.storageMode = mode
            return gpu.makeTexture(descriptor: d)!
        }
        color = make(.bgra8Unorm_srgb, .private)
        shared = make(.bgra8Unorm_srgb, .shared)
        depth = make(.depth32Float, .private)
        renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        eye.camera = SCNCamera()
        eye.camera!.zNear = 0.1
        eye.camera!.zFar = 700
        eye.camera!.fieldOfView = 48
        scene.rootNode.addChildNode(eye)
        renderer.pointOfView = eye
        lightValley(scene)
        #if !FOREST_STUDIO
        if real {
            let start = CACurrentMediaTime()
            scene.rootNode.addChildNode(makeValley())
            scene.rootNode.addChildNode(makeHighlands())
            scene.rootNode.addChildNode(makeCitadel())
            for name in ["Fir boughs", "Fir shade", "Trunks and boulders"] { scene.rootNode.childNodes(passingTest: { n, _ in n.name?.hasPrefix(name) == true }).forEach { $0.isHidden = true } }
            print(String(format: "world %.0f ms", (CACurrentMediaTime() - start) * 1000))
        }
        #endif
        let begin = CACurrentMediaTime(), knobs = ProcessInfo.processInfo.environment
        Forest.veiled = knobs["VEIL"] != "0"
        #if !FOREST_STUDIO
        if real {
            let node = scene.rootNode.childNode(withName: "Forest", recursively: true) ?? makeForest()
            if node.parent == nil { scene.rootNode.addChildNode(node) }
            forest = Forest.current
        }
        #endif
        if !real {
            let ask: (Float, Float) -> ForestSite = { x, z in
                let dx = rise(x + 0.5, z) - rise(x - 0.5, z), dz = rise(x, z + 0.5) - rise(x, z - 0.5)
                var s = ForestSite(height: rise(x, z), normal: simd_normalize(SIMD3(-dx, 1, -dz)), slope: hypot(dx, dz))
                s.moisture = forestNoise(x * 0.03 + 9, z * 0.03)
                s.open = hypot(x, z) < 4 ? 0 : 1
                s.cut = x > 24 ? 1 : 0
                if x > 24 { s.open = 0 }
                s.ancient = x < -40 ? 1 : 0
                return s
            }
            forest = Forest(bounds: (SIMD2(-90, -90), SIMD2(90, 40)), survey: ask)
            scene.rootNode.addChildNode(forest.root)
            var points: [SCNVector3] = [], order: [UInt32] = []
            for j in 0...260 { for i in 0...360 { let x = Float(i) * 0.5 - 90, z = Float(j) * 0.5 - 90; points.append(SCNVector3(x, rise(x, z), z)); if i > 0 && j > 0 { let k = UInt32(j * 361 + i); order += [k - 362, k - 1, k, k - 362, k, k - 361] } } }
            var normals: [SCNVector3] = []
            for j in 0...260 { for i in 0...360 { let x = Float(i) * 0.5 - 90, z = Float(j) * 0.5 - 90, n = simd_normalize(SIMD3(rise(x - 0.5, z) - rise(x + 0.5, z), 1, rise(x, z - 0.5) - rise(x, z + 0.5))); normals.append(SCNVector3(n)) } }
            let ground = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals), SCNGeometrySource(textureCoordinates: points.map { CGPoint(x: $0.x, y: $0.z) })], elements: [SCNGeometryElement(indices: order, primitiveType: .triangles)])
            let body = SCNMaterial()
            body.lightingModel = .physicallyBased
            body.diffuse.contents = NSColor(srgbRed: 0.20, green: 0.21, blue: 0.13, alpha: 1)
            body.roughness.contents = 0.7
            _ = Scans.shared.dress(body, .grass, unit: 1)
            ground.materials = [body]
            scene.rootNode.addChildNode(SCNNode(geometry: ground))
        }
        print(String(format: "forest %.0f ms", (CACurrentMediaTime() - begin) * 1000), forest.stats)
        lens = Lens(eye: eye)
        forest.quality = Float(part)
        for name in (ProcessInfo.processInfo.environment["HIDE"] ?? "").split(separator: ",") {
            forest.root.childNode(withName: "Forest \(name)", recursively: false)?.opacity = 0
            scene.rootNode.childNodes(passingTest: { n, _ in n.name == String(name) }).forEach { $0.isHidden = true }
        }
        if knobs["MOON"] == "0" {
            scene.rootNode.enumerateHierarchy { n, _ in if n.light?.type == .directional { n.light!.categoryBitMask = 1 } }
            for n in forest.root.childNodes where n.name != "Forest shade" { n.categoryBitMask = 2 }
        }
        forest.scene = scene
        forest.adopt(scene, 0)
    }

    #if !FOREST_STUDIO
    func pose(_ p: (Double, Double, Double, Double, Double)) {
        let target = min(2.0, 0.63 + p.4 * 0.035), x = p.0 + sin(p.2) * p.4 * cos(p.3), z = p.1 + cos(p.2) * p.4 * cos(p.3)
        eye.position = SCNVector3(x, max(p.4 * sin(p.3) + target, valleyCameraHeight(x: x, z: z, focusX: p.0, focusZ: p.1)), z)
        eye.look(at: SCNVector3(p.0, target, p.1), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
    }
    #endif

    func aim(_ from: SIMD3<Float>, _ to: SIMD3<Float>) {
        eye.simdPosition = from
        focus = to
        eye.simdLook(at: to, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    }

    @discardableResult func frame(_ dt: Double = 1 / 60, copy: Bool = false) -> Double {
        clock += dt
        Air.shared.update(blow: SIMD2(7, 3), gust: 0.6, dt: Float(dt))
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        forest.update(time: clock, eye: eye, size: CGSize(width: w, height: h))
        lens.update(focus: focus, distance: Double(simd_distance(focus, eye.simdPosition)), time: clock, dt: dt)
        SCNTransaction.commit()
        SCNTransaction.flush()
        let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = color
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .store
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: clock, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: c, passDescriptor: p)
        if copy { let b = c.makeBlitCommandEncoder()!; b.copy(from: color, to: shared); b.endEncoding() }
        c.commit()
        c.waitUntilCompleted()
        return (c.gpuEndTime - c.gpuStartTime) * 1000
    }

    func shot(_ path: String) {
        for _ in 0..<12 { frame() }
        frame(copy: true)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        shared.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        save(CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!, path)
        print(path, forest.stats.drawn, "quads", forest.stats.quads, "dropped", forest.stats.dropped, "ease", forest.stats.ease)
    }

    func cost(_ name: String) {
        var with: [Double] = [], without: [Double] = []
        for _ in 0..<6 { frame() }
        for k in 0..<16 {
            forest.root.isHidden = k % 2 == 1
            for n in 0..<5 { let ms = frame(); if n > 1 { if k % 2 == 1 { without.append(ms) } else { with.append(ms) } } }
        }
        forest.root.isHidden = false
        with.sort(); without.sort()
        print(String(format: "%@ frame %.2f ms, forest %.2f ms (low quartile), %.2f ms (median)", name as NSString, with[with.count / 2], with[with.count / 4] - without[without.count / 4], with[with.count / 2] - without[without.count / 2]), forest.stats.drawn, "quads", forest.stats.quads)
    }
}

@main
private enum ForestLab {
    static func main() {
        let a = CommandLine.arguments
        if a[1] == "leaves" || a[1] == "distant" { bake(a); return }
        let folder = a[2], names = Set(a.dropFirst(3))
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let real = a[1] != "studio"
        let lab = Lab(real)
        func want(_ n: String) -> Bool { names.isEmpty || names.contains(n) }
        #if !FOREST_STUDIO
        if real {
            let poses: [(String, (Double, Double, Double, Double, Double))] = [("menu", (0, 0, 0.36, 0.25, 100)), ("attacker", (0, 9, 0, 0.89, 115)), ("defender", (0, 4, .pi, 0.89, 115)), ("gate", (0, 7, 0.75, 0.16, 13))]
            for (name, pose) in poses where want(name) {
                lab.pose(pose)
                if a[1] == "bench" { lab.cost(name) } else { lab.shot("\(folder)/\(name).png") }
            }
            for word in names where word.contains(",") {
                let v = word.split(separator: ",").map { Float($0)! }
                lab.aim(SIMD3(v[0], groundHeight(v[0], v[2]) + v[1], v[2]), SIMD3(v[3], groundHeight(v[3], v[5]) + v[4], v[5]))
                if a[1] == "bench" { lab.cost(word) } else { lab.shot("\(folder)/at\(word.replacingOccurrences(of: ",", with: "_")).png") }
            }
            return
        }
        #endif
        let trees = lab.forest.plants.filter { $0.kind.tree && !$0.gone }
        func near(_ kind: ForestKind) -> ForestPlant { trees.filter { $0.kind == kind && $0.size > 0.6 }.min { simd_length($0.place) < simd_length($1.place) } ?? trees[0] }
        let big = near(.oldSpruce)
        func stand(_ p: ForestPlant, _ back: Float, _ up: Float, _ look: Float) {
            var best = (Float(-1e9), Float(0))
            for k in 0..<48 {
                let a = Float(k) * .pi / 24, e = p.place + SIMD3(sin(a) * back, up, cos(a) * back)
                var free: Float = 9
                for t in trees where simd_distance(t.place, p.place) > 0.01 && simd_distance(t.place, e) < 30 {
                    let r = t.size * 3.4 + 0.5, line = SIMD2(p.place.x - e.x, p.place.z - e.z), d = SIMD2(t.place.x - e.x, t.place.z - e.z)
                    let along = max(0, min(0.75, simd_dot(d, line) / max(0.1, simd_length_squared(line))))
                    free = min(free, simd_length(d - line * along) - r)
                }
                if free + cos(a - 0.6) * 0.8 > best.0 { best = (free + cos(a - 0.6) * 0.8, a) }
            }
            let x = p.place.x + sin(best.1) * back, z = p.place.z + cos(best.1) * back
            lab.aim(SIMD3(x, rise(x, z) + up, z), p.place + SIMD3(0, look, 0))
        }
        if want("close") { stand(near(.tallPine), 3, 1.7, 2.0); lab.shot("\(folder)/close.png") }
        if want("bough") { stand(near(.broadSpruce), 6.5, 2.4, 3.0); lab.shot("\(folder)/bough.png") }
        if want("pine") { stand(near(.broadPine), 20, 2, 7); lab.shot("\(folder)/pine.png") }
        if want("floor") { stand(near(.tallPine), 5, 1.7, 0.2); lab.shot("\(folder)/floor.png") }
        if want("middle") { lab.aim(SIMD3(4, 6, 34), SIMD3(0, 8, 0)); lab.shot("\(folder)/middle.png") }
        if want("wide") { lab.aim(SIMD3(10, 40, 90), SIMD3(-5, 4, -10)); lab.shot("\(folder)/wide.png") }
        if want("front") { lab.aim(SIMD3(-10, 40, -95), SIMD3(0, 6, -10)); lab.shot("\(folder)/front.png") }
        if want("edge") { lab.aim(SIMD3(62, rise(62, -30) + 6, -30), SIMD3(20, rise(20, -30) + 7, -30)); lab.shot("\(folder)/edge.png") }
        if want("elder") { stand(near(.elder), 22, 3, 9); lab.shot("\(folder)/elder.png") }
        if want("cut") { lab.aim(SIMD3(40, 5, 12), SIMD3(30, 1, -4)); lab.shot("\(folder)/cut.png") }
        if want("fire") {
            let n = SCNNode()
            n.light = LightScale.flame(LightScale.bonfireCandela)
            n.simdPosition = big.place + SIMD3(3.5, 1.2, 1.5)
            lab.scene.rootNode.addChildNode(n)
            stand(big, 8, 2, 3)
            lab.shot("\(folder)/fire.png")
            n.removeFromParentNode()
        }
        if want("fell") {
            let hit = big.place
            lab.forest.clear(x: Double(hit.x), z: Double(hit.z), radius: 6, time: lab.clock)
            for t in lab.forest.trees(near: SIMD2(hit.x + 8, hit.z), radius: 6) { lab.forest.burn(t.id, char: 0.8, heat: 0.8) }
            lab.aim(hit + SIMD3(9, 5, 14), hit + SIMD3(0, 3, 0))
            for _ in 0..<100 { lab.frame() }
            lab.shot("\(folder)/fell-a.png")
            for _ in 0..<160 { lab.frame() }
            lab.shot("\(folder)/fell-b.png")
            lab.forest.reset()
        }
        if want("steps") {
            let p = near(.tallSpruce)
            for (i, d) in [Float(14), 15.2, 16.4, 33, 36, 39, 64, 70, 76].enumerated() { stand(p, d, 4, 8); lab.shot("\(folder)/step\(i).png") }
        }
        if want("bench") { lab.aim(SIMD3(10, 40, 90), SIMD3(-5, 4, -10)); lab.cost("wide"); lab.aim(SIMD3(4, 6, 34), SIMD3(0, 8, 0)); lab.cost("middle"); stand(big, 3, 1.7, 2); lab.cost("close") }
    }
}

import Metal
import Foundation
import simd
let source = """
#include <metal_stdlib>
using namespace metal;
struct V { packed_float3 p; packed_float3 n; packed_float2 uv; float tile; };
struct I { float4 at; };
struct O { float4 pos [[position]]; float3 n; float2 uv; float tile [[flat]]; };
vertex O vs(uint v [[vertex_id]], uint i [[instance_id]], const device V* b [[buffer(0)]], const device I* t [[buffer(1)]], constant float4x4& m [[buffer(2)]]) { V a = b[v]; float c = cos(t[i].at.w), s = sin(t[i].at.w); float3 p = float3(a.p); p = float3(p.x * c - p.z * s, p.y, p.x * s + p.z * c); O o; o.pos = m * float4(p + t[i].at.xyz, 1); o.n = float3(a.n); o.uv = a.uv; o.tile = a.tile; return o; }
fragment float4 wood(O o [[stage_in]]) { float d = saturate(dot(normalize(o.n), float3(0.5, 0.6, 0.6))); return float4(float3(0.2, 0.17, 0.13) * (0.4 + d), 1); }
fragment float4 card(O o [[stage_in]], texture2d_array<float> t [[texture(0)]]) { constexpr sampler s(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge); if (t.sample(s, o.uv, uint(o.tile)).r < 0.35) discard_fragment(); float d = abs(dot(normalize(o.n), float3(0.5, 0.6, 0.6))); return float4(float3(0.1, 0.12, 0.05) * (0.5 + d), 1); }
"""
let gpu = MTLCreateSystemDefaultDevice()!, queue = gpu.makeCommandQueue()!, lib = try gpu.makeLibrary(source: source, options: nil)
let W = 2560, H = 1440, samples = 4
func pipe(_ f: String) throws -> MTLRenderPipelineState { let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: "vs"); d.fragmentFunction = lib.makeFunction(name: f); d.colorAttachments[0].pixelFormat = .rgba16Float; d.depthAttachmentPixelFormat = .depth32Float; d.rasterSampleCount = samples; return try gpu.makeRenderPipelineState(descriptor: d) }
let woodPipe = try pipe("wood"), cardPipe = try pipe("card")
func target(_ f: MTLPixelFormat, _ n: Int, _ mode: MTLStorageMode) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: W, height: H, mipmapped: false); d.usage = .renderTarget; d.storageMode = mode; if n > 1 { d.textureType = .type2DMultisample; d.sampleCount = n }; return gpu.makeTexture(descriptor: d)! }
let color = target(.rgba16Float, samples, .memoryless), depth = target(.depth32Float, samples, .memoryless), shot = target(.rgba16Float, 1, .private)
let dd = MTLDepthStencilDescriptor(); dd.depthCompareFunction = .less; dd.isDepthWriteEnabled = true; let ds = gpu.makeDepthStencilState(descriptor: dd)!
struct Level { var d: Float; var v, f, h: MTLBuffer?; var nf, nh: Int }
for path in CommandLine.arguments.dropFirst() {
    let data = try Data(contentsOf: URL(fileURLWithPath: path)); var at = 0
    func int() -> Int { let x = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: Int32.self) }; at += 4; return Int(x) }
    func buffer(_ n: Int) -> MTLBuffer? { defer { at += n }; return n == 0 ? nil : data.withUnsafeBytes { gpu.makeBuffer(bytes: $0.baseAddress! + at, length: n, options: .storageModeShared) } }
    let n = int(), side = int(), tiles = int(); var levels: [Level] = []
    for _ in 0..<n { let d = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: Float.self) }; at += 4; let nv = int(), nf = int(), nh = int(); levels.append(Level(d: d, v: buffer(nv * 36), f: buffer(nf * 4), h: buffer(nh * 4), nf: nf, nh: nh)) }
    let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: side, height: side, mipmapped: true); td.textureType = .type2DArray; td.arrayLength = tiles; let pics = gpu.makeTexture(descriptor: td)!
    for k in 0..<tiles { data.withUnsafeBytes { pics.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: k, withBytes: $0.baseAddress! + at, bytesPerRow: side, bytesPerImage: side * side) }; at += side * side }
    let mip = queue.makeCommandBuffer()!, blit = mip.makeBlitCommandEncoder()!; blit.generateMipmaps(for: pics); blit.endEncoding(); mip.commit(); mip.waitUntilCompleted()
    let count = 200, half = Float(48) * .pi / 360, aspect = Float(W) / Float(H); var groups = [[SIMD4<Float>]](repeating: [], count: n), tris = 0; var seed: UInt32 = 7
    func roll() -> Float { seed = seed &* 1664525 &+ 1013904223; return Float(seed >> 8) / 16777216 }
    for i in 0..<count { let d = max(6, 300 * ((Float(i) + 0.5) / Float(count)).squareRoot()), side = (roll() * 2 - 1) * d * tan(half) * aspect * 0.95; var k = 0; while k + 1 < n && levels[k + 1].d <= d { k += 1 }; groups[k].append(SIMD4(side, 0, -d, roll() * 6.28)); tris += (levels[k].nf + levels[k].nh) / 3 }
    let y = 1 / tan(half), near: Float = 0.2, far: Float = 1000; let proj = float4x4(columns: (SIMD4(y / aspect, 0, 0, 0), SIMD4(0, y, 0, 0), SIMD4(0, 0, far / (near - far), -1), SIMD4(0, -1.7 * y, near * far / (near - far), 0)))
    func frame(_ wood: Bool, _ cards: Bool) -> Double {
        let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = color; p.colorAttachments[0].resolveTexture = shot; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .multisampleResolve; p.depthAttachment.texture = depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = .dontCare
        let c = queue.makeCommandBuffer()!, e = c.makeRenderCommandEncoder(descriptor: p)!; e.setDepthStencilState(ds); var m = proj; e.setVertexBytes(&m, length: 64, index: 2); e.setFragmentTexture(pics, index: 0)
        for (k, g) in groups.enumerated() where !g.isEmpty { e.setVertexBuffer(levels[k].v, offset: 0, index: 0); g.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 1) }
            if wood, let f = levels[k].f { e.setRenderPipelineState(woodPipe); e.drawIndexedPrimitives(type: .triangle, indexCount: levels[k].nf, indexType: .uint32, indexBuffer: f, indexBufferOffset: 0, instanceCount: g.count) }
            if cards, let h = levels[k].h { e.setRenderPipelineState(cardPipe); e.drawIndexedPrimitives(type: .triangle, indexCount: levels[k].nh, indexType: .uint32, indexBuffer: h, indexBufferOffset: 0, instanceCount: g.count) } }
        e.endEncoding(); c.commit(); c.waitUntilCompleted(); return (c.gpuEndTime - c.gpuStartTime) * 1000 }
    func middle(_ w: Bool, _ h: Bool) -> (Double, Double) { for _ in 0..<15 { _ = frame(w, h) }; let t = (0..<60).map { _ in frame(w, h) }.sorted(); return (t[30], t[54]) }
    let none = middle(false, false), all = middle(true, true), w = middle(true, false), h = middle(false, true)
    print(String(format: "%@: 200 trees %d triangles, empty %.2f ms, all %.2f ms (nine in ten under %.2f), wood %.2f, cards %.2f", (path as NSString).lastPathComponent, tris, none.0, all.0, all.1, w.0, h.0))
}

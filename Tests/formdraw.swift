import CoreGraphics
import Foundation
import ImageIO
import Metal
import SceneKit
import UniformTypeIdentifiers
import simd

struct Shot { var name: String; var eye: SIMD3<Float>; var look: SIMD3<Float>; var lens: Float }

struct Frame {
    var clip: simd_float4x4
    var eye: SIMD4<Float>
    var moon: SIMD4<Float>
}

struct Seat {
    var origin: SIMD4<Float>
    var band: SIMD4<Float>
}

struct Chosen {
    var from: UInt32
    var count: UInt32
    var base: UInt32
    var into: UInt32
}

let shaders = """
#include <metal_stdlib>
using namespace metal;
struct Frame { float4x4 clip; float4 eye; float4 moon; };
struct Seat { float4 origin; float4 band; };
struct Chosen { uint from, count, base, into; };
struct Out { float4 at [[position]]; float3 where; float3 up; float3 tint [[flat]]; };

static float3 folded(char2 q) {
    float2 f = float2(q) / 127.0;
    float3 n = float3(f.x, 1.0 - abs(f.x) - abs(f.y), f.y);
    float t = saturate(-n.y);
    n.x += n.x >= 0.0 ? -t : t;
    n.z += n.z >= 0.0 ? -t : t;
    return normalize(n);
}

static float3 kindTint(uint k) {
    float3 stone = float3(0.30, 0.29, 0.28), earth = float3(0.24, 0.20, 0.15), green = float3(0.17, 0.21, 0.10), wood = float3(0.24, 0.17, 0.11), snow = float3(0.62, 0.64, 0.68), road = float3(0.34, 0.30, 0.24);
    if (k <= 1) return stone * 0.85;
    if (k <= 6) return stone;
    if (k == 7 || k == 11 || k == 12) return earth;
    if (k >= 8 && k <= 10) return green;
    if (k == 13) return road;
    if (k == 14 || k == 15) return earth * 0.7;
    if (k == 16) return snow;
    if (k == 24) return wood;
    if (k == 23 || k == 30) return wood * 0.8;
    return stone * 1.25;
}

static Out formPoint(uint id, constant Frame &f, const device short4 *points, const device uchar *skin, const device short4 *glide, const device Seat *seats) {
    short4 p = points[id];
    Seat s = seats[as_type<ushort>(p.w)];
    float3 from = (float3(p.xyz) + s.origin.xyz) * s.origin.w;
    const device uchar *a = skin + id * 8;
    float3 up = normalize(float3(char3(a[0], a[1], a[2])));
    if (s.band.x > 0.0) {
        float share = saturate((distance(from, f.eye.xyz) - s.band.x * 0.85) / (s.band.x * 0.15));
        if (share > 0.0) {
            short4 g = glide[id];
            float3 to = (float3(g.xyz) + s.origin.xyz) * s.origin.w;
            up = normalize(mix(up, folded(as_type<char2>(g.w)), share));
            from = share >= 1.0 ? to : from + (to - from) * share;
        }
    }
    Out o;
    o.at = f.clip * float4(from, 1.0);
    o.where = from;
    o.up = up;
    o.tint = kindTint(a[6]);
    return o;
}
vertex Out formVertex(uint id [[vertex_id]], constant Frame &f [[buffer(0)]], const device short4 *points [[buffer(1)]], const device uchar *skin [[buffer(2)]], const device short4 *glide [[buffer(3)]], const device Seat *seats [[buffer(4)]]) {
    return formPoint(id, f, points, skin, glide, seats);
}

struct Clump { packed_float3 middle; float radius; packed_char3 axis; char cut; uint first; ushort count; ushort piece; uint base; };
struct Sieve { float4x4 clip; float4 planes[6]; float4 eye; float4 size; uint4 way; };
static bool clumpSeen(const device Clump &c, constant Sieve &v, texture2d<float, access::sample> dark) {
    float3 m = c.middle;
    for (int k = 0; k < 6; ++k) { if (dot(v.planes[k].xyz, m) + v.planes[k].w < -c.radius) return false; }
    float3 way = m - v.eye.xyz;
    if (c.cut != 127 && dot(way, float3(char3(c.axis)) / 127.0) >= float(c.cut) / 127.0 * length(way) + c.radius) return false;
    if (v.way.x == 0) return true;
    float2 low = 1.0, high = -1.0; float near = 0.0;
    for (uint k = 0; k < 8; k++) {
        float3 p = m + c.radius * select(float3(-1.0), float3(1.0), bool3(k & 1, k & 2, k & 4));
        float4 q = v.clip * float4(p, 1.0);
        if (q.w <= 0.05) return true;
        float3 s = q.xyz / q.w;
        low = min(low, s.xy); high = max(high, s.xy); near = max(near, s.z);
    }
    float2 a = saturate(float2(low.x, -high.y) * 0.5 + 0.5) * v.size.xy, b = saturate(float2(high.x, -low.y) * 0.5 + 0.5) * v.size.xy;
    float wide = max(b.x - a.x, b.y - a.y);
    uint level = min(uint(max(0.0, ceil(log2(max(wide, 1.0) / 2.0)))), dark.get_num_mip_levels() - 1);
    uint2 lid = uint2(dark.get_width(level), dark.get_height(level)) - 1;
    uint2 u = min(uint2(a) >> level, lid), w = min(uint2(b) >> level, lid);
    float far = 1.0;
    for (uint y = u.y; y <= w.y; y++) for (uint x = u.x; x <= w.x; x++) far = min(far, dark.read(uint2(x, y), level).x);
    return near >= far;
}
kernel void formSift(const device ushort *corners [[buffer(0)]], device uint *out [[buffer(1)]], const device Clump *clumps [[buffer(2)]], const device uint *ids [[buffer(3)]], constant Sieve &v [[buffer(4)]], device atomic_uint *total [[buffer(5)]], texture2d<float, access::sample> dark [[texture(0)]], threadgroup uint &into [[threadgroup(0)]], uint group [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    const device Clump &c = clumps[ids[group]];
    if (i == 0) { into = clumpSeen(c, v, dark) ? atomic_fetch_add_explicit(&total[0], uint(c.count), memory_order_relaxed) : 0xffffffffu; }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if (into == 0xffffffffu || i * 3 >= c.count) return;
    for (uint k = i * 3; k < i * 3 + 3; ++k) out[v.way.y + into + k] = uint(corners[c.first + k]) + c.base;
}

struct Load { uint ids[32]; };
struct Tiny { uint points, faces, pointCount, faceCount; };
[[object, max_total_threads_per_threadgroup(32), max_total_threadgroups_per_mesh_grid(32)]]
void formHerd(object_data Load &load [[payload]], mesh_grid_properties grid, constant Sieve &v [[buffer(4)]], const device Clump *clumps [[buffer(5)]], const device uint *ids [[buffer(6)]], texture2d<float, access::sample> dark [[texture(0)]], threadgroup atomic_uint &kept [[threadgroup(0)]], uint g [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    if (i == 0) atomic_store_explicit(&kept, 0, memory_order_relaxed);
    threadgroup_barrier(mem_flags::mem_threadgroup);
    uint n = g * 32 + i;
    if (n < v.way.z && clumpSeen(clumps[ids[n]], v, dark)) load.ids[atomic_fetch_add_explicit(&kept, 1, memory_order_relaxed)] = n;
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if (i == 0) grid.set_threadgroups_per_grid(uint3(atomic_load_explicit(&kept, memory_order_relaxed), 1, 1));
}
using Piece = metal::mesh<Out, void, 256, 224, topology::triangle>;
[[mesh, max_total_threads_per_threadgroup(256)]]
void formMesh(Piece out, const object_data Load &load [[payload]], constant Frame &f [[buffer(0)]], const device short4 *points [[buffer(1)]], const device uchar *skin [[buffer(2)]], const device short4 *glide [[buffer(3)]], const device Seat *seats [[buffer(4)]], const device Tiny *tinies [[buffer(5)]], const device uint *pointList [[buffer(6)]], const device packed_uchar3 *faceList [[buffer(7)]], uint g [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    Tiny t = tinies[load.ids[g]];
    if (i == 0) out.set_primitive_count(t.faceCount);
    if (i < t.pointCount) out.set_vertex(i, formPoint(pointList[t.points + i], f, points, skin, glide, seats));
    if (i < t.faceCount) { uchar3 q = faceList[t.faces + i]; out.set_index(i * 3, q.x); out.set_index(i * 3 + 1, q.y); out.set_index(i * 3 + 2, q.z); }
}

fragment half4 formFragment(Out in [[stage_in]], constant Frame &f [[buffer(0)]]) {
    float3 n = normalize(in.up);
    float lit = saturate(dot(n, f.moon.xyz));
    float sky = 0.35 + 0.25 * n.y;
    float3 c = in.tint * (float3(1.9, 1.85, 1.75) * lit + float3(0.42, 0.5, 0.64) * sky);
    float far = distance(in.where, f.eye.xyz);
    c = mix(c, float3(0.42, 0.48, 0.56), 1.0 - exp(-far / 2600.0));
    return half4(half3(c), 1.0h);
}

kernel void formSpread(const device ushort *corners [[buffer(0)]], device uint *out [[buffer(1)]], const device Chosen *list [[buffer(2)]], const device uint2 *work [[buffer(3)]], uint group [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    uint2 w = work[group];
    Chosen c = list[w.x];
    uint k = w.y + i;
    if (k < c.count) out[c.into + k] = uint(corners[c.from + k]) + c.base;
}

struct Box { float4 low, high; };
struct Peek { float4x4 clip; float4 size; };
kernel void formShrink(depth2d<float, access::read> from [[texture(0)]], texture2d<float, access::write> to [[texture(1)]], uint2 at [[thread_position_in_grid]]) {
    float far = 1.0;
    uint2 size = uint2(from.get_width(), from.get_height());
    for (uint y = 0; y < 8; y++) for (uint x = 0; x < 8; x++) far = min(far, from.read(min(at * 8 + uint2(x, y), size - 1)));
    to.write(float4(far), at);
}
kernel void formHalve(texture2d<float, access::read> from [[texture(0)]], texture2d<float, access::write> to [[texture(1)]], uint2 at [[thread_position_in_grid]]) {
    uint2 size = uint2(from.get_width(), from.get_height()) - 1;
    uint2 odd = uint2((from.get_width() & 1), (from.get_height() & 1));
    float far = 1.0;
    for (uint y = 0; y < 2 + odd.y; y++) for (uint x = 0; x < 2 + odd.x; x++) far = min(far, from.read(min(at * 2 + uint2(x, y), size)).x);
    to.write(float4(far), at);
}
kernel void formTest(const device Box *boxes [[buffer(0)]], device uint *seen [[buffer(1)]], constant Peek &p [[buffer(2)]], texture2d<float, access::sample> dark [[texture(0)]], uint t [[thread_position_in_grid]]) {
    float2 low = 1.0, high = -1.0; float near = 0.0; bool crosses = false;
    for (uint k = 0; k < 8; k++) {
        float3 c = select(boxes[t].low.xyz, boxes[t].high.xyz, bool3(k & 1, k & 2, k & 4));
        float4 q = p.clip * float4(c, 1.0);
        if (q.w <= 0.01) { crosses = true; break; }
        float3 s = q.xyz / q.w;
        low = min(low, s.xy); high = max(high, s.xy); near = max(near, s.z);
    }
    if (crosses) { seen[t] = 1; return; }
    if (any(high < -1.0) || any(low > 1.0)) { seen[t] = 0; return; }
    float2 a = saturate(float2(low.x, -high.y) * 0.5 + 0.5) * p.size.xy, b = saturate(float2(high.x, -low.y) * 0.5 + 0.5) * p.size.xy;
    float wide = max(b.x - a.x, b.y - a.y);
    uint level = min(uint(max(0.0, ceil(log2(max(wide, 1.0) / 2.0)))), dark.get_num_mip_levels() - 1);
    uint2 lid = uint2(dark.get_width(level), dark.get_height(level)) - 1;
    uint2 u = min(uint2(a) >> level, lid), v = min(uint2(b) >> level, lid);
    float far = 1.0;
    for (uint y = u.y; y <= v.y; y++) for (uint x = u.x; x <= v.x; x++) far = min(far, dark.read(uint2(x, y), level).x);
    seen[t] = near >= far ? 1 : 0;
}
"""

final class Drawer {
    let world: FormWorld
    let device: MTLDevice
    let queue: MTLCommandQueue
    let block: MTLBuffer
    let mapped: Bool
    let seats: MTLBuffer
    let boxes: MTLBuffer
    let seen: MTLBuffer
    let paint: MTLRenderPipelineState
    let spread: MTLComputePipelineState, shrink: MTLComputePipelineState, halve: MTLComputePipelineState, test: MTLComputePipelineState
    let solid: MTLDepthStencilState
    let colour: MTLTexture, dark: MTLTexture, layers: MTLTexture, steps: [MTLTexture]
    let corners: MTLBuffer
    let list: MTLBuffer, work: MTLBuffer
    let stamps: MTLCounterSampleBuffer?
    let box: [(SIMD3<Float>, SIMD3<Float>)]
    let width: Int, height: Int
    var scale: Float = 0

    init(_ world: FormWorld, _ width: Int, _ height: Int) throws {
        self.world = world; self.width = width; self.height = height
        let device = MTLCreateSystemDefaultDevice()!
        self.device = device
        queue = device.makeCommandQueue()!
        let size = (world.room + 16383) / 16384 * 16384
        if true, let b = device.makeBuffer(bytesNoCopy: UnsafeMutableRawPointer(mutating: world.data), length: size, options: .storageModeShared) { block = b; mapped = true }
        else { block = device.makeBuffer(bytes: world.data, length: world.room, options: .storageModeShared)!; mapped = false }
        seats = device.makeBuffer(length: world.tiles.count * world.depth * MemoryLayout<Seat>.stride, options: .storageModeShared)!
        boxes = device.makeBuffer(length: world.tiles.count * 32, options: .storageModeShared)!
        seen = device.makeBuffer(length: world.tiles.count * 4, options: .storageModeShared)!
        box = world.tiles.map { (SIMD3($0.min[0], $0.min[1], $0.min[2]), SIMD3($0.max[0], $0.max[1], $0.max[2])) }
        for (t, b) in box.enumerated() { boxes.contents().storeBytes(of: SIMD4(b.0, 0), toByteOffset: t * 32, as: SIMD4<Float>.self); boxes.contents().storeBytes(of: SIMD4(b.1, 0), toByteOffset: t * 32 + 16, as: SIMD4<Float>.self) }
        let library = try device.makeLibrary(source: shaders, options: nil)
        let p = MTLRenderPipelineDescriptor()
        p.vertexFunction = library.makeFunction(name: "formVertex"); p.fragmentFunction = library.makeFunction(name: "formFragment")
        p.colorAttachments[0].pixelFormat = .rgba8Unorm_srgb; p.depthAttachmentPixelFormat = .depth32Float
        paint = try device.makeRenderPipelineState(descriptor: p)
        func kernel(_ n: String) throws -> MTLComputePipelineState { try device.makeComputePipelineState(function: library.makeFunction(name: n)!) }
        spread = try kernel("formSpread"); shrink = try kernel("formShrink"); halve = try kernel("formHalve"); test = try kernel("formTest")
        let z = MTLDepthStencilDescriptor(); z.depthCompareFunction = .greater; z.isDepthWriteEnabled = true
        solid = device.makeDepthStencilState(descriptor: z)!
        func picture(_ f: MTLPixelFormat, _ w: Int, _ h: Int, _ mips: Bool, _ use: MTLTextureUsage) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: mips)
            d.usage = use; d.storageMode = f == .rgba8Unorm_srgb ? .shared : .private
            return device.makeTexture(descriptor: d)!
        }
        colour = picture(.rgba8Unorm_srgb, width, height, false, [.renderTarget, .shaderRead])
        dark = picture(.depth32Float, width, height, false, [.renderTarget, .shaderRead])
        let small = picture(.r32Float, (width + 7) / 8, (height + 7) / 8, true, [.shaderRead, .shaderWrite, .pixelFormatView])
        layers = small
        steps = (0..<small.mipmapLevelCount).map { small.makeTextureView(pixelFormat: .r32Float, textureType: .type2D, levels: $0..<($0 + 1), slices: 0..<1)! }
        corners = device.makeBuffer(length: 3 * 7_500_000 * 4, options: .storageModePrivate)!
        list = device.makeBuffer(length: 3 * world.tiles.count * 16, options: .storageModeShared)!
        work = device.makeBuffer(length: 3 * 40_000 * 8, options: .storageModeShared)!
        let c = MTLCounterSampleBufferDescriptor()
        c.counterSet = device.counterSets?.first { $0.name == MTLCommonCounterSet.timestamp.rawValue }; c.sampleCount = 8; c.storageMode = .shared
        stamps = c.counterSet == nil ? nil : try? device.makeCounterSampleBuffer(descriptor: c)
    }

    func seat(_ scale: Float) {
        guard scale != self.scale else { return }
        self.scale = scale
        let into = seats.contents().bindMemory(to: Seat.self, capacity: world.tiles.count * world.depth)
        for t in world.tiles.indices { for k in 0..<world.depth {
            let o = world.tiles[t].origin
            into[t * world.depth + k] = Seat(origin: SIMD4(Float(o[0]), Float(o[1]), Float(o[2]), world.steps[t]), band: SIMD4(world.band(t, k, scale)?.end ?? 0, 0, 0, 0))
        } }
    }

    func frame(_ s: Shot) -> (Frame, FormView) {
        let f = simd_normalize(s.look - s.eye), up = abs(f.y) > 0.98 ? SIMD3<Float>(0, 0, -1) : SIMD3<Float>(0, 1, 0), r = simd_normalize(simd_cross(f, up)), u = simd_cross(r, f)
        let ty = tan(s.lens * 0.5 * .pi / 180), tx = ty * Float(width) / Float(height), near: Float = 0.1
        let look = simd_float4x4(rows: [SIMD4(r, -simd_dot(r, s.eye)), SIMD4(u, -simd_dot(u, s.eye)), SIMD4(-f, simd_dot(f, s.eye)), SIMD4(0, 0, 0, 1)])
        let lens = simd_float4x4(rows: [SIMD4(1 / tx, 0, 0, 0), SIMD4(0, 1 / ty, 0, 0), SIMD4(0, 0, 0, near), SIMD4(0, 0, -1, 0)])
        return (Frame(clip: lens * look, eye: SIMD4(s.eye, 0), moon: SIMD4(simd_normalize(SIMD3(-0.62, 0.57, 0.54)), 0)), FormView(eye: s.eye, forward: f, right: r, up: u, tanX: tx, tanY: ty, height: Float(height), near: near, far: 4000))
    }

    enum Way { case many, one }

    struct Told { var whole = 0.0, points = 0.0, pixels = 0.0, spread = 0.0, encode = 0.0 }

    func draw(_ f: Frame, _ picks: [(Int, Int)], _ way: Way, slot: Int = 0, peek: Bool = false, stamp: Bool = false) -> MTLCommandBuffer {
        var f = f
        let c = queue.makeCommandBufferWithUnretainedReferences()!
        let b = world.index.blocks
        var total = 0
        if way == .one {
            let lists = (list.contents() + slot * world.tiles.count * 16).bindMemory(to: Chosen.self, capacity: world.tiles.count), jobs = (work.contents() + slot * 40_000 * 8).bindMemory(to: SIMD2<UInt32>.self, capacity: 40_000)
            var groups = 0
            for (i, p) in picks.enumerated() {
                let l = world.tiles[p.0].levels[p.1]!
                lists[i] = Chosen(from: UInt32(l.indices - b.indices) / 2, count: UInt32(l.indexCount), base: UInt32(l.vertices - b.vertices) / 8, into: UInt32(total + slot * 7_500_000))
                for at in stride(from: 0, to: l.indexCount, by: 256) { jobs[groups] = SIMD2(UInt32(i), UInt32(at)); groups += 1 }
                total += l.indexCount
            }
            let d = MTLComputePassDescriptor()
            if stamp, let stamps { d.sampleBufferAttachments[0].sampleBuffer = stamps; d.sampleBufferAttachments[0].startOfEncoderSampleIndex = 4; d.sampleBufferAttachments[0].endOfEncoderSampleIndex = 5 }
            let e = c.makeComputeCommandEncoder(descriptor: d)!
            e.setComputePipelineState(spread)
            e.setBuffer(block, offset: b.indices, index: 0); e.setBuffer(corners, offset: 0, index: 1); e.setBuffer(list, offset: slot * world.tiles.count * 16, index: 2); e.setBuffer(work, offset: slot * 40_000 * 8, index: 3)
            e.dispatchThreadgroups(MTLSize(width: groups, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
            e.endEncoding()
        }
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = colour; d.colorAttachments[0].loadAction = .clear; d.colorAttachments[0].clearColor = MTLClearColor(red: 0.42, green: 0.48, blue: 0.56, alpha: 1); d.colorAttachments[0].storeAction = .store
        d.depthAttachment.texture = dark; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 0; d.depthAttachment.storeAction = peek ? .store : .dontCare
        if stamp, let stamps, let a = d.sampleBufferAttachments[0] { a.sampleBuffer = stamps; a.startOfVertexSampleIndex = 0; a.endOfVertexSampleIndex = 1; a.startOfFragmentSampleIndex = 2; a.endOfFragmentSampleIndex = 3 }
        let e = c.makeRenderCommandEncoder(descriptor: d)!
        e.setRenderPipelineState(paint); e.setDepthStencilState(solid); e.setCullMode(.back); e.setFrontFacing(.counterClockwise)
        e.setVertexBytes(&f, length: MemoryLayout<Frame>.stride, index: 0); e.setFragmentBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)
        e.setVertexBuffer(block, offset: b.vertices, index: 1); e.setVertexBuffer(block, offset: b.attributes, index: 2); e.setVertexBuffer(block, offset: b.glide, index: 3); e.setVertexBuffer(seats, offset: 0, index: 4)
        switch way {
        case .many:
            for p in picks {
                let l = world.tiles[p.0].levels[p.1]!
                e.drawIndexedPrimitives(type: .triangle, indexCount: l.indexCount, indexType: .uint16, indexBuffer: block, indexBufferOffset: l.indices, instanceCount: 1, baseVertex: (l.vertices - b.vertices) / 8, baseInstance: 0)
            }
        case .one:
            if total > 0 { e.drawIndexedPrimitives(type: .triangle, indexCount: total, indexType: .uint32, indexBuffer: corners, indexBufferOffset: slot * 7_500_000 * 4) }
        }
        e.endEncoding()
        if peek { look(c, f) }
        return c
    }

    func look(_ c: MTLCommandBuffer, _ f: Frame) {
        let e = c.makeComputeCommandEncoder()!
        e.setComputePipelineState(shrink); e.setTexture(dark, index: 0); e.setTexture(steps[0], index: 1)
        e.dispatchThreads(MTLSize(width: layers.width, height: layers.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        e.setComputePipelineState(halve)
        for k in 1..<steps.count { e.setTexture(steps[k - 1], index: 0); e.setTexture(steps[k], index: 1); e.dispatchThreads(MTLSize(width: steps[k].width, height: steps[k].height, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)) }
        struct Peek { var clip: simd_float4x4; var size: SIMD4<Float> }
        var p = Peek(clip: f.clip, size: SIMD4(Float(width) / 8, Float(height) / 8, 0, 0))
        e.setComputePipelineState(test); e.setBuffer(boxes, offset: 0, index: 0); e.setBuffer(seen, offset: 0, index: 1); e.setBytes(&p, length: MemoryLayout<Peek>.stride, index: 2); e.setTexture(layers, index: 0)
        e.dispatchThreads(MTLSize(width: world.tiles.count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
        e.endEncoding()
    }

    func save(_ path: String) {
        let row = width * 4
        var bytes = [UInt8](repeating: 0, count: row * height)
        colour.getBytes(&bytes, bytesPerRow: row, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(out, image, nil); CGImageDestinationFinalize(out)
    }

    func time(_ f: Frame, _ picks: [(Int, Int)], _ way: Way, peek: Bool = false, pictures: Int = 36) -> Told {
        var told = Told(), spans = [Double](), encodes = [Double]()
        let gate = DispatchSemaphore(value: 3), lock = NSLock()
        for i in 0..<pictures {
            gate.wait()
            let t = DispatchTime.now().uptimeNanoseconds
            let c = draw(f, picks, way, slot: i % 3, peek: peek)
            encodes.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
            c.addCompletedHandler { b in if i >= 6 { lock.withLock { spans.append((b.gpuEndTime - b.gpuStartTime) * 1000) } }; gate.signal() }
            c.commit()
        }
        for _ in 0..<3 { gate.wait() }
        for _ in 0..<3 { gate.signal() }
        told.whole = spans.sorted()[spans.count / 2]; told.encode = encodes.sorted()[encodes.count / 2]
        if let stamps {
            var sums = [SIMD3<Double>]()
            for _ in 0..<9 {
                let c = draw(f, picks, way, peek: peek, stamp: true); c.commit(); c.waitUntilCompleted()
                guard let data = try? stamps.resolveCounterRange(0..<6) else { continue }
                let v = data.withUnsafeBytes { Array($0.bindMemory(to: UInt64.self)) }
                sums.append(SIMD3(Double(v[1] &- v[0]) / 1e6, Double(v[3] &- v[2]) / 1e6, way == .one ? Double(v[5] &- v[4]) / 1e6 : 0))
            }
            func middle(_ k: Int) -> Double { let l = sums.map { $0[k] }.sorted(); return l.isEmpty ? 0 : l[l.count / 2] }
            told.points = middle(0); told.pixels = middle(1); told.spread = middle(2)
        }
        return told
    }
}

struct Sieve {
    var clip: simd_float4x4
    var planes: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    var eye: SIMD4<Float>
    var size: SIMD4<Float>
    var way: SIMD4<UInt32>
}

final class Clumps {
    let d: Drawer
    let count: Int, at: Int
    let owns: [[(Int, Int)?]]
    let sift: MTLComputePipelineState, herd: MTLRenderPipelineState
    let ids: MTLBuffer, total: MTLBuffer
    var tinies: MTLBuffer!, points: MTLBuffer!, faces: MTLBuffer!
    var chosen = 0, tooWide = 0
    static let room = 60_000

    init(_ d: Drawer, _ path: String) throws {
        self.d = d
        let file = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
        let head = try file.read(upToCount: 12)!, length = Int(head.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self) })
        let j = try JSONSerialization.jsonObject(with: file.read(upToCount: length)!) as! [String: Any], b = j["blocks"] as! [String: Any]
        guard let at = b["clusters"] as? Int, let n = b["clusterCount"] as? Int else { throw FormFault("this file has no clusters") }
        self.at = at; count = n
        owns = (j["groups"] as! [[String: Any]]).flatMap { ($0["tiles"] as! [[String: Any]]).map { ($0["levels"] as! [Any]).map { l in ((l as? [String: Any])?["clusters"] as? [Int]).map { ($0[0], $0[1]) } } } }
        let library = try d.device.makeLibrary(source: shaders, options: nil)
        sift = try d.device.makeComputePipelineState(function: library.makeFunction(name: "formSift")!)
        let m = MTLMeshRenderPipelineDescriptor()
        m.objectFunction = library.makeFunction(name: "formHerd"); m.meshFunction = library.makeFunction(name: "formMesh"); m.fragmentFunction = library.makeFunction(name: "formFragment")
        m.colorAttachments[0].pixelFormat = .rgba8Unorm_srgb; m.depthAttachmentPixelFormat = .depth32Float; m.payloadMemoryLength = 128
        herd = try d.device.makeRenderPipelineState(descriptor: m, options: []).0
        ids = d.device.makeBuffer(length: 3 * Self.room * 4, options: .storageModeShared)!
        total = d.device.makeBuffer(length: 3 * 32, options: .storageModeShared)!
    }

    func choose(_ picks: [(Int, Int)]) {
        var n = 0
        let into = ids.contents().bindMemory(to: UInt32.self, capacity: 3 * Self.room)
        for p in picks { guard let o = owns[p.0][p.1] else { continue }; for k in o.0..<(o.0 + o.1) where n < Self.room { into[n] = UInt32(k); n += 1 } }
        for s in 1..<3 { for k in 0..<n { into[s * Self.room + k] = into[k] } }
        chosen = n
        let clumps = d.world.data + at, corners = d.world.data + d.world.index.blocks.indices
        var tiny = [SIMD4<UInt32>](), list = [UInt32](), small = [UInt8]()
        tooWide = 0
        for k in 0..<n {
            let c = clumps + Int(into[k]) * 32, first = Int(c.loadUnaligned(fromByteOffset: 20, as: UInt32.self)), many = Int(c.loadUnaligned(fromByteOffset: 24, as: UInt16.self)), base = c.loadUnaligned(fromByteOffset: 28, as: UInt32.self)
            var seen = [UInt32: UInt8](), t = SIMD4<UInt32>(UInt32(list.count), UInt32(small.count / 3), 0, 0)
            for q in 0..<many {
                let v = UInt32(corners.loadUnaligned(fromByteOffset: (first + q) * 2, as: UInt16.self)) + base
                if let u = seen[v] { small.append(u) } else {
                    if seen.count > 255 { tooWide += 1; small.append(0); continue }
                    small.append(UInt8(seen.count)); seen[v] = UInt8(seen.count); list.append(v)
                }
            }
            t.z = UInt32(seen.count); t.w = UInt32(many / 3); tiny.append(t)
        }
        tinies = d.device.makeBuffer(bytes: tiny, length: tiny.count * 16)!; points = d.device.makeBuffer(bytes: list, length: list.count * 4)!; faces = d.device.makeBuffer(bytes: small, length: small.count)!
    }

    enum Way { case sift, siftDark, mesh, meshDark }

    func draw(_ f: Frame, _ view: FormView, _ way: Way, slot: Int = 0) -> MTLCommandBuffer {
        var f = f, c = d.queue.makeCommandBufferWithUnretainedReferences()!
        let b = d.world.index.blocks, dark = way == .siftDark || way == .meshDark
        func flat(_ k: Int) -> SIMD4<Float> { k < view.planes.count ? view.planes[k] : SIMD4(0, 0, 0, 1) }
        var v = Sieve(clip: f.clip, planes: (flat(0), flat(1), flat(2), flat(3), flat(4), flat(5)), eye: f.eye, size: SIMD4(Float(d.width) / 8, Float(d.height) / 8, 0, 0), way: SIMD4(dark ? 1 : 0, UInt32(slot * 7_500_000), UInt32(chosen), 0))
        let told = (total.contents() + slot * 32).bindMemory(to: UInt32.self, capacity: 5)
        told[0] = 0; told[1] = 1; told[2] = UInt32(slot * 7_500_000); told[3] = 0; told[4] = 0
        if way == .sift || way == .siftDark {
            let e = c.makeComputeCommandEncoder()!
            e.setComputePipelineState(sift)
            e.setBuffer(d.block, offset: b.indices, index: 0); e.setBuffer(d.corners, offset: 0, index: 1); e.setBuffer(d.block, offset: at, index: 2); e.setBuffer(ids, offset: slot * Self.room * 4, index: 3)
            e.setBytes(&v, length: MemoryLayout<Sieve>.stride, index: 4); e.setBuffer(total, offset: slot * 32, index: 5); e.setTexture(d.layers, index: 0)
            e.setThreadgroupMemoryLength(16, index: 0)
            e.dispatchThreadgroups(MTLSize(width: chosen, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 224, height: 1, depth: 1))
            e.endEncoding()
        }
        let r = MTLRenderPassDescriptor()
        r.colorAttachments[0].texture = d.colour; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].clearColor = MTLClearColor(red: 0.42, green: 0.48, blue: 0.56, alpha: 1); r.colorAttachments[0].storeAction = .store
        r.depthAttachment.texture = d.dark; r.depthAttachment.loadAction = .clear; r.depthAttachment.clearDepth = 0; r.depthAttachment.storeAction = dark ? .store : .dontCare
        let e = c.makeRenderCommandEncoder(descriptor: r)!
        e.setDepthStencilState(d.solid); e.setCullMode(.back); e.setFrontFacing(.counterClockwise)
        e.setFragmentBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)
        if way == .sift || way == .siftDark {
            e.setRenderPipelineState(d.paint)
            e.setVertexBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)
            e.setVertexBuffer(d.block, offset: b.vertices, index: 1); e.setVertexBuffer(d.block, offset: b.attributes, index: 2); e.setVertexBuffer(d.block, offset: b.glide, index: 3); e.setVertexBuffer(d.seats, offset: 0, index: 4)
            e.drawIndexedPrimitives(type: .triangle, indexType: .uint32, indexBuffer: d.corners, indexBufferOffset: 0, indirectBuffer: total, indirectBufferOffset: slot * 32)
        } else {
            e.setRenderPipelineState(herd)
            e.setObjectBytes(&v, length: MemoryLayout<Sieve>.stride, index: 4); e.setObjectBuffer(d.block, offset: at, index: 5); e.setObjectBuffer(ids, offset: slot * Self.room * 4, index: 6); e.setObjectTexture(d.layers, index: 0)
            e.setObjectThreadgroupMemoryLength(16, index: 0)
            e.setMeshBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)
            e.setMeshBuffer(d.block, offset: b.vertices, index: 1); e.setMeshBuffer(d.block, offset: b.attributes, index: 2); e.setMeshBuffer(d.block, offset: b.glide, index: 3); e.setMeshBuffer(d.seats, offset: 0, index: 4)
            e.setMeshBuffer(tinies, offset: 0, index: 5); e.setMeshBuffer(points, offset: 0, index: 6); e.setMeshBuffer(faces, offset: 0, index: 7)
            e.drawMeshThreadgroups(MTLSize(width: (chosen + 31) / 32, height: 1, depth: 1), threadsPerObjectThreadgroup: MTLSize(width: 32, height: 1, depth: 1), threadsPerMeshThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
        }
        e.endEncoding()
        if dark { d.look(c, f) }
        return c
    }

    func time(_ f: Frame, _ view: FormView, _ way: Way) -> (chip: Double, triangles: Int) {
        for _ in 0..<2 { let c = draw(f, view, way); c.commit(); c.waitUntilCompleted(); if let e = c.error { print("\(way): \(e.localizedDescription)"); return (0, 0) } }
        let seen = Int((total.contents()).load(as: UInt32.self)) / 3
        var spans = [Double]()
        let gate = DispatchSemaphore(value: 3), lock = NSLock()
        for i in 0..<36 {
            gate.wait()
            let c = draw(f, view, way, slot: i % 3)
            c.addCompletedHandler { b in if i >= 6 { lock.withLock { spans.append((b.gpuEndTime - b.gpuStartTime) * 1000) } }; gate.signal() }
            c.commit()
        }
        for _ in 0..<3 { gate.wait() }
        for _ in 0..<3 { gate.signal() }
        return (spans.sorted()[spans.count / 2], seen)
    }
}

final class Staged {
    let d: Drawer
    let scene = SCNScene(), eye = SCNNode(), moon = SCNNode()
    let renderer: SCNRenderer
    let skin = SCNMaterial(), pale: SCNMaterial
    let ground: SCNGeometry, element: SCNGeometryElement, dusk: SCNGeometryElement, table: MTLTexture
    let corners: MTLBuffer, shade: MTLBuffer
    let node: SCNNode, cast: SCNNode
    var count = 0, over = 0
    var lists: MTLBuffer?, jobs: MTLBuffer?

    static let place = """
    #pragma arguments
    texture2d<float> formSeats;
    float4 formEyeAt;
    #pragma body
    uint formSeat = uint(round(_geometry.texcoords[0].y * 65535.0));
    float4 formFrom = formSeats.read(uint2((formSeat & 7u) * 2u, formSeat >> 3));
    float4 formBand = formSeats.read(uint2((formSeat & 7u) * 2u + 1u, formSeat >> 3));
    float3 formAt = (_geometry.position.xyz + formFrom.xyz) * formFrom.w;
    if (formBand.x > 0.0) {
        float formShare = saturate((distance(formAt, formEyeAt.xyz) - formBand.x * 0.85) / (formBand.x * 0.15));
        if (formShare > 0.0) {
            float4 formGoal = round(_geometry.color * 32767.0);
            float3 formTo = (formGoal.xyz + formFrom.xyz) * formFrom.w;
            char2 formBits = as_type<char2>(short(int(formGoal.w)));
            float2 formFlat = float2(formBits) / 127.0;
            float3 formUp = float3(formFlat.x, 1.0 - abs(formFlat.x) - abs(formFlat.y), formFlat.y);
            float formFold = saturate(-formUp.y);
            formUp.x += formUp.x >= 0.0 ? -formFold : formFold;
            formUp.z += formUp.z >= 0.0 ? -formFold : formFold;
            _geometry.normal = normalize(mix(_geometry.normal, normalize(formUp), formShare));
            formAt = formShare >= 1.0 ? formTo : formAt + (formTo - formAt) * formShare;
        }
    }
    _geometry.color = float4(1.0);
    _geometry.position = float4(formAt, 1.0);
    """

    init(_ d: Drawer) {
        self.d = d
        let world = d.world, b = world.index.blocks
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: world.depth * 2, height: world.tiles.count, mipmapped: false)
        t.storageMode = .shared; t.usage = .shaderRead
        table = d.device.makeTexture(descriptor: t)!
        corners = d.device.makeBuffer(length: 14_400_000 * 4, options: .storageModeShared)!
        shade = d.device.makeBuffer(length: 14_400_000 * 4, options: .storageModeShared)!
        element = SCNGeometryElement(buffer: corners, primitiveType: .triangles, primitiveCount: 4_800_000, bytesPerIndex: 4)
        dusk = SCNGeometryElement(buffer: shade, primitiveType: .triangles, primitiveCount: 4_800_000, bytesPerIndex: 4)
        let sources = [
            SCNGeometrySource(buffer: d.block, vertexFormat: .short4, semantic: .vertex, vertexCount: 3, dataOffset: b.vertices, dataStride: 8),
            SCNGeometrySource(buffer: d.block, vertexFormat: .char3Normalized, semantic: .normal, vertexCount: 3, dataOffset: b.attributes, dataStride: 8),
            SCNGeometrySource(buffer: d.block, vertexFormat: .short4Normalized, semantic: .color, vertexCount: 3, dataOffset: b.glide, dataStride: 8),
            SCNGeometrySource(buffer: d.block, vertexFormat: .ushort2Normalized, semantic: .texcoord, vertexCount: 3, dataOffset: b.vertices + 4, dataStride: 8),
        ]
        ground = SCNGeometry(sources: sources, elements: [element])
        let shadow = SCNGeometry(sources: sources, elements: [dusk])
        shadow.boundingBox = (SCNVector3(-2000, -200, -2000), SCNVector3(2000, 900, 2000))
        ground.boundingBox = (SCNVector3(-2000, -200, -2000), SCNVector3(2000, 900, 2000))
        skin.lightingModel = .physicallyBased
        skin.diffuse.contents = NSColor(white: 0.45, alpha: 1); skin.roughness.contents = 0.9; skin.metalness.contents = 0.0
        skin.shaderModifiers = [.geometry: Self.place]
        skin.setValue(SCNMaterialProperty(contents: table), forKey: "formSeats")
        ground.materials = [skin]
        let flat = SCNMaterial(); flat.lightingModel = .constant; flat.colorBufferWriteMask = []; flat.writesToDepthBuffer = true
        flat.shaderModifiers = [.geometry: Self.place]
        flat.setValue(SCNMaterialProperty(contents: table), forKey: "formSeats")
        shadow.materials = [flat]; pale = flat
        node = SCNNode(geometry: ground); node.castsShadow = false; node.categoryBitMask = 1
        cast = SCNNode(geometry: shadow); cast.castsShadow = true; cast.categoryBitMask = 2
        scene.rootNode.addChildNode(node); scene.rootNode.addChildNode(cast)
        eye.camera = SCNCamera(); eye.camera!.zNear = 0.1; eye.camera!.zFar = 4000; eye.camera!.categoryBitMask = 1
        scene.rootNode.addChildNode(eye)
        let light = SCNLight(); light.type = .directional; light.intensity = 1800
        moon.light = light; moon.simdLook(at: -simd_normalize(SIMD3(-0.62, 0.57, 0.54)), up: [0, 1, 0], localFront: [0, 0, -1])
        scene.rootNode.addChildNode(moon)
        let sky = SCNNode(); sky.light = SCNLight(); sky.light!.type = .ambient; sky.light!.intensity = 350
        scene.rootNode.addChildNode(sky)
        scene.background.contents = NSColor(srgbRed: 0.42, green: 0.48, blue: 0.56, alpha: 1)
        renderer = SCNRenderer(device: d.device, options: nil)
        renderer.scene = scene; renderer.pointOfView = eye
        renderer.autoenablesDefaultLighting = false
    }

    func shadows(_ on: Bool, _ reads: Int = 16) {
        let l = moon.light!
        l.castsShadow = on
        l.shadowMode = .forward; l.shadowMapSize = CGSize(width: 2048, height: 2048); l.shadowCascadeCount = 3; l.shadowCascadeSplittingFactor = 0.55
        l.maximumShadowDistance = 260; l.automaticallyAdjustsShadowProjection = true
        l.shadowSampleCount = reads; l.shadowRadius = 6; l.shadowBias = 1; l.shadowColor = NSColor.black
        SCNTransaction.flush()
    }

    func reader(_ first: [Int]?) {
        var parts: [SCNShaderModifierEntryPoint: String] = [.geometry: Self.place]
        if let first { MoonRead.first = first; parts[.surface] = MoonRead.merge("") }
        skin.shaderModifiers = parts
        SCNTransaction.flush()
    }

    func kernel() {
        shadows(true, 16)
        skin.shaderModifiers = [.geometry: Self.place, .fragment: "#pragma body\n_output.color = float4(u_shadowKernel[int(in.fragmentPosition.x / \(Double(d.width) / 16))].xyz * 0.5 + 0.5, 1.0);"]
        SCNTransaction.flush()
        let c = draw(); c.commit(); c.waitUntilCompleted()
    }

    static let lots = 1_600_000

    func join(_ c: MTLCommandBuffer, _ slot: Int, _ picks: [(Int, Int)], _ casters: [(Int, Int)]) -> (Int, Int) {
        let world = d.world, b = world.index.blocks, tiles = world.tiles.count
        if lists == nil {
            lists = d.device.makeBuffer(length: 6 * tiles * 16, options: .storageModeShared)!
            jobs = d.device.makeBuffer(length: 6 * 40_000 * 8, options: .storageModeShared)!
        }
        let e = c.makeComputeCommandEncoder()!
        e.setComputePipelineState(d.spread); e.setBuffer(d.block, offset: b.indices, index: 0)
        var out = [Int]()
        for (part, set) in [picks, casters].enumerated() {
            let at = slot * 2 + part, l = (lists!.contents() + at * tiles * 16).bindMemory(to: Chosen.self, capacity: tiles), j = (jobs!.contents() + at * 40_000 * 8).bindMemory(to: SIMD2<UInt32>.self, capacity: 40_000)
            var total = 0, groups = 0
            for (i, p) in set.enumerated() {
                let q = world.tiles[p.0].levels[p.1]!
                guard total + q.indexCount <= Self.lots * 3 else { over += 1; break }
                l[i] = Chosen(from: UInt32(q.indices - b.indices) / 2, count: UInt32(q.indexCount), base: UInt32(q.vertices - b.vertices) / 8, into: UInt32(total + slot * Self.lots * 3))
                for k in stride(from: 0, to: q.indexCount, by: 256) { j[groups] = SIMD2(UInt32(i), UInt32(k)); groups += 1 }
                total += q.indexCount
            }
            e.setBuffer(part == 0 ? corners : shade, offset: 0, index: 1); e.setBuffer(lists, offset: at * tiles * 16, index: 2); e.setBuffer(jobs, offset: at * 40_000 * 8, index: 3)
            if groups > 0 { e.dispatchThreadgroups(MTLSize(width: groups, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1)) }
            (part == 0 ? element : dusk).primitiveRange = NSRange(location: slot * Self.lots * 3, length: total / 3)
            out.append(total / 3)
        }
        e.endEncoding()
        return (out[0], out[1])
    }

    func aim(_ s: Shot) {
        for m in [skin, pale] { m.setValue(NSValue(scnVector4: SCNVector4(CGFloat(s.eye.x), CGFloat(s.eye.y), CGFloat(s.eye.z), 0)), forKey: "formEyeAt") }
        eye.simdPosition = s.eye; eye.simdLook(at: s.look, up: [0, 1, 0], localFront: [0, 0, -1])
        eye.camera!.projectionDirection = .vertical; eye.camera!.fieldOfView = CGFloat(s.lens)
    }

    func fill(_ buffer: MTLBuffer, _ e: SCNGeometryElement, _ picks: [(Int, Int)]) -> Int {
        let world = d.world, into = buffer.contents().bindMemory(to: UInt32.self, capacity: 12_000_000), b = world.index.blocks
        var at = 0
        for p in picks {
            let l = world.tiles[p.0].levels[p.1]!, base = UInt32(l.vertices - b.vertices) / 8, from = (world.data + l.indices).bindMemory(to: UInt16.self, capacity: l.indexCount)
            guard at + l.indexCount <= 12_000_000 else { break }
            for k in 0..<l.indexCount { into[at + k] = UInt32(from[k]) + base }
            at += l.indexCount
        }
        e.primitiveRange = NSRange(location: 0, length: at / 3)
        return at / 3
    }

    func look(_ s: Shot, _ picks: [(Int, Int)]) {
        let world = d.world, wide = world.depth * 2
        table.replace(region: MTLRegionMake2D(0, 0, wide, world.tiles.count), mipmapLevel: 0, withBytes: d.seats.contents(), bytesPerRow: wide * 16)
        for m in [skin, pale] { m.setValue(NSValue(scnVector4: SCNVector4(CGFloat(s.eye.x), CGFloat(s.eye.y), CGFloat(s.eye.z), 0)), forKey: "formEyeAt") }
        eye.simdPosition = s.eye
        eye.simdLook(at: s.look, up: [0, 1, 0], localFront: [0, 0, -1])
        eye.camera!.projectionDirection = .vertical; eye.camera!.fieldOfView = CGFloat(s.lens)
        count = fill(corners, element, picks)
        SCNTransaction.flush()
    }

    func draw() -> MTLCommandBuffer { let c = d.queue.makeCommandBuffer()!; encode(c); return c }

    func encode(_ c: MTLCommandBuffer) {
        let r = MTLRenderPassDescriptor()
        r.colorAttachments[0].texture = d.colour; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].clearColor = MTLClearColor(red: 0.15, green: 0.2, blue: 0.27, alpha: 1); r.colorAttachments[0].storeAction = .store
        r.depthAttachment.texture = d.dark; r.depthAttachment.loadAction = .clear; r.depthAttachment.storeAction = .dontCare; r.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        renderer.render(atTime: 1, viewport: CGRect(x: 0, y: 0, width: d.width, height: d.height), commandBuffer: c, passDescriptor: r)
    }

    func time(_ pictures: Int = 30) -> (chip: Double, encode: Double) {
        for _ in 0..<3 { let c = draw(); c.commit(); c.waitUntilCompleted(); if let e = c.error { print("fault: \(e.localizedDescription) \(c.gpuEndTime - c.gpuStartTime) s"); return (0, 0) } }
        var spans = [Double](), encodes = [Double]()
        let gate = DispatchSemaphore(value: 3), lock = NSLock()
        for i in 0..<pictures {
            gate.wait()
            let t = DispatchTime.now().uptimeNanoseconds, c = draw()
            encodes.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
            c.addCompletedHandler { b in if i >= 6 { lock.withLock { spans.append((b.gpuEndTime - b.gpuStartTime) * 1000) } }; gate.signal() }
            c.commit()
        }
        for _ in 0..<3 { gate.wait() }
        for _ in 0..<3 { gate.signal() }
        return (spans.sorted()[spans.count / 2], encodes.sorted()[encodes.count / 2])
    }
}

func footprint() -> Double {
    var info = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
    return Double(info.phys_footprint) / 1e6
}

struct Flight {
    let d: Drawer, staged: Staged, folder: String
    static let pictures = 720

    static func shot(_ i: Int, _ world: FormWorld) -> Shot {
        let t = Float(i) / Float(pictures - 1)
        let stops: [(Float, SIMD3<Float>, SIMD3<Float>)] = {
            let x: Float = Float(ProcessInfo.processInfo.environment["GATE_X"] ?? "0")!, floor = world.surface(x, 6, near: 8).height + 2.2, inside = world.surface(x, -14, near: 11).height + 2.2
            return [(0, SIMD3(240, 760, 1270), SIMD3(0, 10, -40)), (0.35, SIMD3(130, 260, 480), SIMD3(0, 12, -40)), (0.6, SIMD3(40, 40, 130), SIMD3(0, 12, -30)), (0.78, SIMD3(x + 4, floor + 3, 34), SIMD3(x, floor + 1, -20)), (0.88, SIMD3(x, floor, 9), SIMD3(x, inside + 1, -30)), (0.94, SIMD3(x, max(floor, inside), -5), SIMD3(x, inside + 4, -50)), (1, SIMD3(x, inside, -16), SIMD3(x, inside + 8, -60))]
        }()
        let k = max(0, stops.lastIndex { $0.0 <= t }.map { min($0, stops.count - 2) } ?? 0), a = stops[k], b = stops[k + 1], u = (t - a.0) / (b.0 - a.0)
        let before = stops[max(0, k - 1)], after = stops[min(stops.count - 1, k + 2)]
        func bend(_ p: KeyPath<(Float, SIMD3<Float>, SIMD3<Float>), SIMD3<Float>>) -> SIMD3<Float> {
            let m0 = k == 0 ? (b[keyPath: p] - a[keyPath: p]) : (b[keyPath: p] - before[keyPath: p]) * ((b.0 - a.0) / (b.0 - before.0)), m1 = k + 2 >= stops.count ? (b[keyPath: p] - a[keyPath: p]) : (after[keyPath: p] - a[keyPath: p]) * ((b.0 - a.0) / (after.0 - a.0))
            let u2 = u * u, u3 = u2 * u, p0 = a[keyPath: p] * (2 * u3 - 3 * u2 + 1), p1 = m0 * (u3 - 2 * u2 + u), p2 = b[keyPath: p] * (3 * u2 - 2 * u3), p3 = m1 * (u3 - u2)
            return p0 + p1 + p2 + p3
        }
        return Shot(name: "f\(i)", eye: bend(\.1), look: bend(\.2), lens: 48)
    }

    func run() {
        let world = d.world, choice = FormChoice(pixelError: 1, triangles: 3_000_000), gate = DispatchSemaphore(value: 3), lock = NSLock()
        staged.reader(MoonRead.first); staged.shadows(true, 16)
        let first = d.frame(Self.shot(0, world)).1
        d.seat(first.pixels)
        staged.table.replace(region: MTLRegionMake2D(0, 0, world.depth * 2, world.tiles.count), mipmapLevel: 0, withBytes: d.seats.contents(), bytesPerRow: world.depth * 32)
        func levels(_ i: Int) -> [Int] { let s = Self.shot(max(i, 0), world); return choice.wanted(world, d.box, eye: s.eye, scale: d.frame(s).1.pixels, from: nil) }
        func lists(_ s: Shot, _ at: [Int]) -> ([(Int, Int)], [(Int, Int)]) {
            let view = d.frame(s).1
            var picks = [(Int, Int, Float)](), casters = [(Int, Int)]()
            for t in world.tiles.indices {
                let far = view.distance(d.box[t].0, d.box[t].1)
                if view.sees(d.box[t].0, d.box[t].1) { picks.append((t, at[t], far)) }
                if far < 260 {
                    var k = at[t]
                    for _ in 0..<2 where k + 1 < world.depth && world.tiles[t].levels[k + 1] != nil { k += 1 }
                    casters.append((t, k))
                }
            }
            return (picks.sorted { $0.2 < $1.2 }.map { ($0.0, $0.1) }, casters)
        }
        var chip = [Double](repeating: 0, count: Self.pictures), hand = chip, main = chip, seen = [Int](repeating: 0, count: Self.pictures), cast = seen
        for round in 0..<2 {
            for i in (round == 0 ? stride(from: 0, to: Self.pictures, by: 40).map { $0 } : Array(0..<Self.pictures)) {
                gate.wait()
                let s = Self.shot(i, world), t0 = DispatchTime.now().uptimeNanoseconds
                let l = levels(i), (picks, casters) = lists(s, l), t1 = DispatchTime.now().uptimeNanoseconds
                staged.aim(s)
                let c = d.queue.makeCommandBuffer()!, n = staged.join(c, i % 3, picks, casters)
                SCNTransaction.flush()
                staged.encode(c)
                hand[i] = Double(t1 - t0) / 1e6; main[i] = Double(DispatchTime.now().uptimeNanoseconds - t1) / 1e6; seen[i] = n.0; cast[i] = n.1
                c.addCompletedHandler { b in lock.withLock { chip[i] = (b.gpuEndTime - b.gpuStartTime) * 1000 }; gate.signal() }
                c.commit()
            }
            for _ in 0..<3 { gate.wait() }
            for _ in 0..<3 { gate.signal() }
        }
        func say(_ n: String, _ v: [Double]) { let o = v.sorted(), w = v.indices.max { v[$0] < v[$1] }!; print(String(format: "%@ middle %.2f  95 of 100 %.2f  longest %.2f at picture %d", n, o[o.count / 2], o[Int(Double(o.count) * 0.95)], o.last!, w)) }
        say("chip ms", chip); say("choosing levels and tiles ms", hand); say("main thread ms", main)
        print("triangles middle \(seen.sorted()[seen.count / 2]) most \(seen.max()!) at \(seen.firstIndex(of: seen.max()!)!), casters middle \(cast.sorted()[cast.count / 2]) most \(cast.max()!), lists too long \(staged.over), memory \(d.device.currentAllocatedSize / 1_000_000) MB on the chip, \(Int(footprint())) MB process")
        try? zip(zip(chip, hand), zip(seen, cast)).enumerated().map { "\($0.offset) \($0.element.0.0) \($0.element.0.1) \($0.element.1.0) \($0.element.1.1)" }.joined(separator: "\n").write(toFile: folder + "/flight.txt", atomically: true, encoding: .utf8)
        if ProcessInfo.processInfo.environment["FLYONLY"] != nil { return }
        for i in [0, 250, 430, 560, 620, 650, 670, 690, 719] {
            let s = Self.shot(i, world), (picks, casters) = lists(s, levels(i))
            staged.aim(s); let c = d.queue.makeCommandBuffer()!; _ = staged.join(c, 0, picks, casters); SCNTransaction.flush(); staged.encode(c); c.commit(); c.waitUntilCompleted()
            d.save("\(folder)/flight \(i).png")
        }
        var last = levels(0), worst: Float = 0, changed = 0, most = 0, pop = [(Int, Int, Int)](), open = 0, spots = [String](), looked = 0
        var one = [UInt8](repeating: 0, count: d.width * d.height * 4), two = one
        func paint(_ s: Shot, _ l: [Int], _ into: inout [UInt8]) {
            let c = d.draw(d.frame(s).0, lists(s, l).0, .one); c.commit(); c.waitUntilCompleted()
            d.colour.getBytes(&into, bytesPerRow: d.width * 4, from: MTLRegionMake2D(0, 0, d.width, d.height), mipmapLevel: 0)
        }
        for i in 1..<Self.pictures {
            let now = levels(i), s = Self.shot(i, world), view = d.frame(s).1
            var here = 0
            for t in now.indices where now[t] != last[t] {
                here += 1
                if last[t] > now[t], view.sees(d.box[t].0, d.box[t].1) { worst = max(worst, world.index.errors[last[t]] * view.pixels / max(view.distance(d.box[t].0, d.box[t].1), 0.1)) }
            }
            changed += here; most = max(most, here)
            if i % 12 == 0 {
                paint(s, now, &one); paint(s, last, &two)
                var over = 0, top = 0
                for k in stride(from: 0, to: one.count, by: 4) { let q = max(abs(Int(one[k]) - Int(two[k])), abs(Int(one[k + 1]) - Int(two[k + 1])), abs(Int(one[k + 2]) - Int(two[k + 2]))); if q > 8 { over += 1 }; top = max(top, q) }
                pop.append((i, over, top))
            }
            if i % 48 == 0 { let r = world.cracks(now, eye: s.eye, scale: view.pixels); looked += 1; open += r.open; if r.open > 0 { spots.append("\(i): \(r.open)") } }
            last = now
        }
        print("level changes \(changed), most in one picture \(most); one picture late the coarsest shown tile is off by \(String(format: "%.2f", worst)) pixels")
        print("same eye, new levels against last picture's levels, \(pop.count) places: most pixels over 8 steps \(pop.max { $0.1 < $1.1 }!), greatest step \(pop.max { $0.2 < $1.2 }!)")
        print("open edges at \(looked) places of the flight: \(open) \(spots)")
    }
}

@main
struct FormDraw {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let a = Array(CommandLine.arguments.dropFirst())
        guard a.count >= 3 else { print("formdraw <world.form> <views.txt> <folder> [names,..] [WxH] [pictures|times|scene]"); exit(64) }
        let folder = a[2], names = a.count > 3 && a[3] != "all" ? Set(a[3].split(separator: ",").map(String.init)) : nil
        let size = a.count > 4 ? a[4].split(separator: "x").compactMap { Int($0) } : [2842, 1727], pictures = a.count > 5 && a[5] == "pictures"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let began = Date()
        let world = try FormWorld(path: a[0])
        let read = Date().timeIntervalSince(began)
        let d = try Drawer(world, size[0], size[1])
        print("\(d.device.name), \(size[0])x\(size[1]), \(world.tiles.count) tiles x \(world.depth) levels, read \(String(format: "%.2f", read)) s, ready \(String(format: "%.2f", Date().timeIntervalSince(began))) s, \(d.mapped ? "straight from the file" : "copied")")
        var shots = [Shot]()
        for line in try String(contentsOfFile: a[1], encoding: .utf8).split(separator: "\n") {
            let w = line.split(separator: " ").map(String.init)
            guard w.count >= 9, ["fly", "stand", "roof"].contains(w[1]), names == nil || names!.contains(w[0]), let x = Float(w[2]), let z = Float(w[4]), let u = Float(w[5]), let v = Float(w[6]), let q = Float(w[7]), let lens = Float(w[8]) else { continue }
            let y = w[1] == "fly" ? Float(w[3])! : w[1] == "roof" ? (world.surfaces(x, z).map(\.height).max() ?? 0) + 1.65 + (Float(w[3]) ?? 0) : world.surface(x, z, near: Float(w[3])).height + 1.65
            shots.append(Shot(name: w[0], eye: SIMD3(x, y, z), look: SIMD3(u, v, q), lens: lens))
        }
        if a.count > 5, a[5] == "moon" { let t = Date(), hold = DispatchSemaphore(value: 0); Thread { SCNTransaction.begin(); print("from inside a worker's transaction: \(MoonRead.works)"); SCNTransaction.commit(); hold.signal() }.start(); hold.wait(); print("moon read works: \(MoonRead.works), \(Int(Date().timeIntervalSince(t) * 1000)) ms") }
        let staged = a.count > 5 && ["scene", "moon", "kernel", "fly"].contains(a[5]) ? Staged(d) : nil
        let clumps = a.count > 5 && ["clusters", "hidden"].contains(a[5]) ? try Clumps(d, a[0]) : nil
        let firsts = (ProcessInfo.processInfo.environment["FIRST"] ?? "0,1,2,3,4/0,1,2,3").split(separator: "/").map { $0.split(separator: ",").compactMap { Int($0) } }
        if let staged, a[5] == "fly" { Flight(d: d, staged: staged, folder: folder).run(); exit(0) }
        func f(_ v: Double) -> String { String(format: "%6.2f", v) }
        print("view             way    tiles  triangles   whole  points  pixels  spread  encode  choose  (ms)")
        for s in shots {
            let (frame, view) = d.frame(s)
            let choice = FormChoice(pixelError: 1, triangles: 3_000_000)
            let t0 = DispatchTime.now().uptimeNanoseconds
            let levels = choice.wanted(world, d.box, eye: s.eye, scale: view.pixels, from: nil)
            let picks = world.tiles.indices.filter { view.sees(d.box[$0].0, d.box[$0].1) }.sorted { view.distance(d.box[$0].0, d.box[$0].1) < view.distance(d.box[$1].0, d.box[$1].1) }.map { ($0, levels[$0]) }
            let choose = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
            d.seat(view.pixels)
            let c = d.draw(frame, picks, .one, peek: true); c.commit(); c.waitUntilCompleted()
            if let e = c.error { print("\(s.name): \(e)"); exit(3) }
            let flags = d.seen.contents().bindMemory(to: UInt32.self, capacity: world.tiles.count)
            let kept = picks.filter { flags[$0.0] != 0 }
            func sum(_ l: [(Int, Int)]) -> Int { l.reduce(0) { $0 + world.tiles[$1.0].levels[$1.1]!.indexCount / 3 } }
            if let clumps {
                clumps.choose(picks)
                let whole = d.time(frame, picks, .one).whole
                d.save("\(folder)/\(s.name) tiles.png")
                var line = "\(s.name.padding(toLength: 13, withPad: " ", startingAt: 0)) tiles \(sum(picks)) \(f(whole))"
                if a[5] == "hidden" { let t = d.time(frame, kept, .one, peek: true); line += " | not hidden \(sum(kept)) \(f(t.whole))" }
                for way in [Clumps.Way.sift, .siftDark, .mesh, .meshDark] {
                    let t = clumps.time(frame, view, way)
                    d.save("\(folder)/\(s.name) \(way).png")
                    line += " | \(way)\(way == .sift || way == .siftDark ? " \(t.triangles)" : "") \(f(t.chip))"
                }
                print(line + " | clusters \(clumps.chosen), too wide \(clumps.tooWide), again tiles \(f(d.time(frame, picks, .one).whole)), memory \(d.device.currentAllocatedSize / 1_000_000) MB")
                continue
            }
            if let staged, a[5] == "kernel" {
                staged.look(s, picks); _ = staged.fill(staged.shade, staged.dusk, picks)
                staged.kernel(); d.save("\(folder)/kernel.png"); exit(0)
            }
            if let staged, a[5] == "moon" {
                staged.look(s, picks)
                let casters = world.tiles.indices.filter { view.distance(d.box[$0].0, d.box[$0].1) < 260 }.map { t -> (Int, Int) in
                    var k = levels[t]
                    for _ in 0..<2 where k + 1 < world.depth && world.tiles[t].levels[k + 1] != nil { k += 1 }
                    return (t, k)
                }
                _ = staged.fill(staged.shade, staged.dusk, casters)
                var line = "\(s.name.padding(toLength: 13, withPad: " ", startingAt: 0))"
                for (label, first, reads) in ([("old16", nil, 16)] + firsts.enumerated().map { ("cut\($0.offset)", $0.element, 16) } + [("old1", nil, 1), ("none", nil, 0)]) as [(String, [Int]?, Int)] {
                    staged.reader(first); staged.shadows(reads > 0, reads); let t = staged.time()
                    d.save("\(folder)/\(s.name) moon \(label).png")
                    line += " | \(label) \(f(t.chip))"
                }
                print(line)
                continue
            }
            if let staged {
                staged.look(s, picks)
                staged.shadows(false)
                let plain = staged.time()
                d.save("\(folder)/\(s.name) scene plain.png")
                var line = "\(s.name.padding(toLength: 13, withPad: " ", startingAt: 0)) \(sum(picks)) no shadow \(f(plain.chip)) encode \(f(plain.encode))"
                for drop in [0, 1, 2, 3] {
                    let casters = world.tiles.indices.filter { view.distance(d.box[$0].0, d.box[$0].1) < 260 }.map { t -> (Int, Int) in
                        var k = levels[t]
                        for _ in 0..<drop where k + 1 < world.depth && world.tiles[t].levels[k + 1] != nil { k += 1 }
                        return (t, k)
                    }
                    let n = staged.fill(staged.shade, staged.dusk, casters)
                    staged.shadows(true, 16); let full = staged.time()
                    d.save("\(folder)/\(s.name) scene moon \(drop).png")
                    staged.shadows(true, 1); let one = staged.time()
                    line += " | casters \(n): 16 reads \(f(full.chip)), 1 read \(f(one.chip))"
                }
                print(line)
                continue
            }
            if pictures {
                d.save("\(folder)/\(s.name) all.png")
                let c = d.draw(frame, kept, .one); c.commit(); c.waitUntilCompleted()
                d.save("\(folder)/\(s.name) kept.png")
                print("\(s.name): \(picks.count) tiles, \(sum(picks)) triangles; not hidden \(kept.count) tiles, \(sum(kept)) triangles")
                continue
            }
            for (name, list, way, peek) in [("all, many draws", picks, Drawer.Way.many, false), ("all, one draw", picks, .one, false), ("kept, many draws", kept, .many, true), ("kept, one draw", kept, .one, true)] {
                let t = d.time(frame, list, way, peek: peek)
                print("\(s.name.padding(toLength: 16, withPad: " ", startingAt: 0)) \(name.padding(toLength: 17, withPad: " ", startingAt: 0)) \(String(format: "%5d", list.count)) \(String(format: "%9d", sum(list))) \(f(t.whole)) \(f(t.points)) \(f(t.pixels)) \(f(t.spread)) \(f(t.encode)) \(f(choose))")
            }
        }
    }
}

import AVFoundation
import Cocoa
import CoreVideo
import Metal
import QuartzCore
import simd

private let greyShader = """
#include <metal_stdlib>
using namespace metal;

struct Frame {
    float4x4 view; float4x4 moon; float4x4 near; float4x4 back;
    float4 eye; float4 beam; float4 light; float4 up; float4 down; float4 haze; float4 more;
    float4 cutA[24]; float4 cutB[24];
};
struct Hit { float4 at [[position]]; float3 p; };
struct Solid { float4 at [[position]]; float3 p; float3 n; float4 tint [[flat]]; };
struct Edge { packed_float3 p; packed_float3 n; float part; float stick; };
struct Person { packed_float3 at; float heading; float stride; float phase; float scale; float girth; uint marks; uint seed; float fell; float speed; };
struct Block { float4x4 m; float4 tint; };

constexpr sampler shade(coord::normalized, address::clamp_to_edge, filter::linear, compare_func::less_equal);

static float lit(depth2d<float> map, float4x4 m, float3 p, float bias, float size) {
    float4 q = m * float4(p, 1);
    float2 u = q.xy * float2(0.5, -0.5) + 0.5;
    if (any(u < 0.002) || any(u > 0.998) || q.z > 1) return 1;
    float sum = 0;
    for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) sum += map.sample_compare(shade, u + float2(i, j) / size, q.z - bias);
    return sum / 9;
}

static float3 sky(float3 d, constant Frame &f) {
    float t = saturate(d.y * 1.6 + 0.05);
    float3 c = mix(f.haze.rgb, f.up.rgb * 0.55, sqrt(t));
    float m = dot(d, f.beam.xyz);
    c += f.light.rgb * (smoothstep(0.99988, 0.99993, m) * 5 + pow(saturate(m), 300) * 0.12);
    return c;
}

static float4 finish(float3 c, float3 p, constant Frame &f) {
    float d = distance(p, f.eye.xyz);
    float3 v = (p - f.eye.xyz) / max(d, 0.001);
    float3 far = mix(f.haze.rgb, f.up.rgb * 0.55, sqrt(saturate(v.y * 1.6 + 0.05)));
    c = mix(far, c, exp(-d * f.haze.w));
    c = 1 - exp(-c * f.more.x);
    return float4(c, 1);
}

static float3 clay(float3 n, float3 p, float3 tint, constant Frame &f, depth2d<float> moon, depth2d<float> near) {
    float l = saturate(dot(n, f.beam.xyz));
    if (l > 0) l *= min(lit(moon, f.moon, p + n * 0.12, 0.0006, 4096), lit(near, f.near, p + n * 0.03, 0.0012, 2048));
    float3 around = mix(f.down.rgb, f.up.rgb, n.y * 0.5 + 0.5);
    return tint * (f.light.rgb * l + around);
}

static bool cut(float3 p, constant Frame &f) {
    for (int i = 0; i < int(f.more.y); i++) {
        float3 d = p - f.cutA[i].xyz;
        float a = dot(d.xz, f.cutB[i].xy), b = dot(d.xz, float2(-f.cutB[i].y, f.cutB[i].x));
        float rag = 1.2 + 1.3 * sin(a * 2.3 + i) * sin(a * 0.9 + 2) + pow(abs(a) / f.cutA[i].w, 6) * 5;
        if (abs(a) < f.cutA[i].w && abs(b) < f.cutB[i].z && d.y > rag) return true;
    }
    return false;
}

vertex Hit worldVertex(uint i [[vertex_id]], device const packed_float3 *points [[buffer(0)]], constant Frame &f [[buffer(1)]], constant uint &which [[buffer(2)]]) {
    Hit o; o.p = float3(points[i]);
    o.at = (which == 0 ? f.view : which == 1 ? f.moon : f.near) * float4(o.p, 1);
    return o;
}

fragment float4 worldFragment(Hit in [[stage_in]], uint face [[primitive_id]], constant Frame &f [[buffer(1)]], constant uint &base [[buffer(2)]], device const uchar *kinds [[buffer(3)]], constant float *tints [[buffer(4)]], depth2d<float> moon [[texture(0)]], depth2d<float> near [[texture(1)]]) {
    if (f.more.y > 0 && cut(in.p, f)) discard_fragment();
    float3 n = normalize(cross(dfdx(in.p), dfdy(in.p)));
    if (dot(n, f.eye.xyz - in.p) < 0) n = -n;
    return finish(clay(n, in.p, float3(tints[kinds[base + face]]), f, moon, near), in.p, f);
}

fragment void worldShadow(Hit in [[stage_in]], constant Frame &f [[buffer(1)]]) { if (f.more.y > 0 && cut(in.p, f)) discard_fragment(); }

static float3 about(float3 p, float y, float z, float a) {
    float s = sin(a), c = cos(a); p.y -= y; p.z -= z;
    return float3(p.x, p.y * c + p.z * s + y, -p.y * s + p.z * c + z);
}
static float3 spin(float3 n, float a) { return about(n, 0, 0, a); }

vertex Solid personVertex(uint i [[vertex_id]], uint k [[instance_id]], device const Edge *mesh [[buffer(0)]], constant Frame &f [[buffer(1)]], constant uint &which [[buffer(2)]], device const Person *people [[buffer(3)]]) {
    device const Person &m = people[k];
    device const Edge &e = mesh[i];
    float3 p = float3(e.p), n = float3(e.n);
    int part = int(e.part), act = m.marks & 255, kind = (m.marks >> 8) & 255, role = (m.marks >> 16) & 255;
    bool attacker = m.marks & (1 << 24), shield = m.marks & (1 << 25), climbing = m.marks & (1 << 26);
    bool dead = m.fell >= 0;
    Solid o;
    o.tint = float4(0);
    o.p = float3(0); o.n = float3(0, 1, 0);
    bool spear = kind == 0 && role != 2, bow = kind == 1, tool = kind >= 2;
    bool wears = part < 10 || (part == 10 && spear) || (part == 11 && bow) || (part == 12 && (kind == 0 || shield) && role == 0) || (part == 13 && role == 2) || (part == 14 && tool);
    if (!wears || (dead && part >= 10 && part != 12 && (m.seed & 1))) { o.at = float4(2, 2, 2, 0); return o; }
    float away = distance(f.eye.xyz, float3(m.at));
    float pixel = away * f.more.z;
    if (e.stick >= 0) {
        float want = max(0.028, pixel * 0.75) / 0.028;
        if (part == 11) { p.x = -0.26 + (p.x + 0.26) * want; p.z = e.stick + (p.z - e.stick) * want; }
        else { p.x = 0.26 + (p.x - 0.26) * want; p.z = (p.z) * want; }
    }
    float w = 6.2831853, s = m.stride, t = m.phase, go = clamp(m.speed * 0.38, 0.0, 0.78);
    float hipL = sin(s * w) * go, hipR = -hipL;
    float kneeL = max(0.0, sin(s * w + 1.9)) * go * 1.5, kneeR = max(0.0, -sin(s * w + 1.9)) * go * 1.5;
    float armL = -hipL * 0.7, armR = -hipR * 0.7, elbowL = 0.25 + go * 0.8, elbowR = elbowL;
    float lean = go * 0.16, down = 0, tip = 0;
    float breath = sin(f.more.w * 1.7 + float(m.seed & 255)) * 0.02;
    if (spear) { armR = 0.35 + armR * 0.2; elbowR = 0.9; tip = -(armR + elbowR); }
    if (bow) { armL = 0.5 + armL * 0.3; elbowL = 0.3; }
    if (kind == 0) { armL = 0.5; elbowL = 1.1; }
    float push = sin(t * 3.14159);
    switch (act) {
        case 1: hipL = hipR = 1.45; kneeL = kneeR = 1.5; down = 0.46; armR = 0.6; armL = 0.6; tip = 0; break;
        case 5: armR = 0.6; elbowR = 0.7; tip = 0.15; lean = 0.12; hipL += 0.3; hipR -= 0.25; break;
        case 6: armR = 0.5 + push * 1.0; elbowR = 1.0 - push * 0.8; tip = 0.1; lean = 0.1 + push * 0.22; hipL += 0.5 * push + 0.2; hipR -= 0.35; if (tool) { armR = 2.4 - t * 1.9; elbowR = 0.5; } break;
        case 7: armL = 1.2; elbowL = 1.2; armR = 0.6; tip = 0.1; lean = -0.05; hipL += 0.25; hipR -= 0.25; break;
        case 8: lean = -0.3 * push; armL += 0.4 * push; break;
        case 9: lean = 0.35; armL = 1.3; armR = 1.2; elbowL = elbowR = 0.6; hipL += 0.5; hipR -= 0.4; tip = -1; break;
        case 10: lean = 0.4; armL = armR = 0.7; elbowL = elbowR = 0.5; break;
        case 11: lean = 0.7; armL = armR = 1.0; down = 0.15; hipL = hipR = 0.4; kneeL = kneeR = 0.8; break;
        case 12: case 21: case 24: lean = 0.4; hipL = 1.0; hipR = 0.5; kneeL = 1.5; kneeR = 1.4; down = 0.32; break;
        case 22: lean = 0.35; down = 0.14; hipL += 0.35; hipR += 0.35; kneeL += 0.6; kneeR += 0.6; break;
        case 13: lean = 0.45 * push; break;
        case 14: armL = 1.5; elbowL = 0.05; armR = 1.45; elbowR = 0.2 + t * 2.0; break;
        case 15: armL = 1.5; elbowL = 0.05; armR = 1.45; elbowR = 2.2 - t * 0.6; break;
        case 16: lean = 0.35 + 0.15 * sin(t * w); armL = armR = 1.2 + 0.5 * sin(t * w); elbowL = elbowR = 0.5; break;
        case 17: armL = 2.5 + 0.35 * sin(t * w); armR = 2.5 - 0.35 * sin(t * w); elbowL = elbowR = 0.4; hipL = 0.7 + 0.5 * sin(t * w); hipR = 0.7 - 0.5 * sin(t * w); kneeL = hipL * 1.4; kneeR = hipR * 1.4; break;
        case 18: armR = 2.7; elbowR = 0.2; tip = 0; lean = -0.08; break;
        case 23: lean = 0.3; armL = 1.35; armR = 1.35; elbowL = elbowR = 0.4; hipL += 0.35; hipR -= 0.35; break;
        default: break;
    }
    if (climbing) { armL = 2.5 + 0.35 * sin(s * w); armR = 2.5 - 0.35 * sin(s * w); hipL = 0.7 + 0.5 * sin(s * w); hipR = 0.7 - 0.5 * sin(s * w); kneeL = hipL * 1.4; kneeR = hipR * 1.4; tip = -2.5; lean = 0; }
    if (dead) { hipL = 0.2 + float(m.seed >> 3 & 7) * 0.08; hipR = float(m.seed >> 6 & 7) * 0.1; kneeL = 0.5; kneeR = 0.3; armL = float(m.seed >> 9 & 7) * 0.35; armR = float(m.seed >> 12 & 7) * 0.35; lean = 0; down = 0; tip = 0; }
    if (part == 4 || part == 5) { float b = part == 4 ? kneeL : kneeR; p = about(p, 0.48, 0, -b); n = spin(n, -b); }
    if (part >= 2 && part <= 5) { float b = (part & 1) == 0 ? hipL : hipR; p = about(p, 0.92, 0, b); n = spin(n, b); }
    bool left = part == 8 || part == 11 || part == 12, right = part == 9 || part == 10 || part == 13 || part == 14;
    if (part == 10 || part == 13 || part == 14) { float b = part == 13 ? -(armR + elbowR) : part == 10 ? (tip == 0 ? 0 : tip) + (act == 5 || act == 6 || act == 7 ? 1.35 - armR - elbowR : 0) : 0; p = about(p, 0.84, 0, b); n = spin(n, b); }
    if (part == 11) { float b = -(armL + elbowL); p = about(p, 0.84, 0, b); n = spin(n, b); }
    if (left || right) { float b = left ? elbowL : elbowR; p = about(p, 1.13, 0, b); n = spin(n, b); }
    if (left || right || part == 6 || part == 7) { float b = left || part == 6 ? armL : armR; p = about(p, 1.42, 0, b); n = spin(n, b); }
    if (part < 2 || part >= 6) { p = about(p, 0.92, 0, lean); n = spin(n, lean); p.y += breath * (p.y > 1.2 ? 1 : 0); }
    p.y -= down;
    p.y += abs(sin(s * w)) * go * 0.06;
    p.x *= m.girth; p *= m.scale;
    if (dead) {
        float q = saturate((f.more.w - m.fell) / 0.75); q = q * q * (3 - 2 * q);
        float b = ((m.seed & 2) ? 1.5 : -1.5) * q;
        p = about(p, 0, 0, b); n = spin(n, b); p.y += 0.13 * q;
    }
    float h = m.heading, c = cos(h), g = sin(h);
    p = float3(p.x * c + p.z * g, p.y, -p.x * g + p.z * c) + float3(m.at);
    n = float3(n.x * c + n.z * g, n.y, -n.x * g + n.z * c);
    float v = attacker ? 0.085 : 0.88;
    v *= 0.88 + 0.24 * float(m.seed >> 16 & 255) / 255;
    if (part == 1) v = attacker ? 0.16 : 0.95;
    if (part >= 10) v = attacker ? 0.05 : 0.62;
    if (part == 12) v = attacker ? 0.12 : 0.98;
    if (dead) v *= 0.72;
    o.p = p; o.n = n; o.tint = float4(v, v, v, 0);
    o.at = (which == 0 ? f.view : which == 1 ? f.moon : f.near) * float4(p, 1);
    return o;
}

vertex Solid blockVertex(uint i [[vertex_id]], uint k [[instance_id]], device const Edge *mesh [[buffer(0)]], constant Frame &f [[buffer(1)]], constant uint &which [[buffer(2)]], device const Block *blocks [[buffer(3)]]) {
    device const Block &b = blocks[k];
    Solid o;
    float4 p = b.m * float4(float3(mesh[i].p), 1);
    float3 x = b.m[0].xyz, y = b.m[1].xyz, z = b.m[2].xyz, n = float3(mesh[i].n);
    o.p = p.xyz; o.n = normalize(x / max(1e-9, dot(x, x)) * n.x + y / max(1e-9, dot(y, y)) * n.y + z / max(1e-9, dot(z, z)) * n.z);
    o.tint = b.tint;
    o.at = (which == 0 ? f.view : which == 1 ? f.moon : f.near) * p;
    return o;
}

fragment float4 solidFragment(Solid in [[stage_in]], constant Frame &f [[buffer(1)]], depth2d<float> moon [[texture(0)]], depth2d<float> near [[texture(1)]]) {
    if (in.tint.w > 0) return finish(in.tint.rgb * in.tint.w, in.p, f);
    return finish(clay(normalize(in.n), in.p, in.tint.rgb, f, moon, near), in.p, f);
}

struct Wide { float4 at [[position]]; float2 u; };
vertex Wide skyVertex(uint i [[vertex_id]]) { Wide o; o.u = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1); o.at = float4(o.u, 1, 1); return o; }
fragment float4 skyFragment(Wide in [[stage_in]], constant Frame &f [[buffer(1)]]) {
    float4 q = f.back * float4(in.u, 0.5, 1);
    float3 c = sky(normalize(q.xyz / q.w - f.eye.xyz), f);
    return float4(1 - exp(-c * f.more.x), 1);
}
"""

private struct GreyFrame {
    var view = matrix_identity_float4x4, moon = matrix_identity_float4x4, near = matrix_identity_float4x4, back = matrix_identity_float4x4
    var eye = SIMD4<Float>.zero, beam = SIMD4<Float>.zero, light = SIMD4<Float>.zero, up = SIMD4<Float>.zero, down = SIMD4<Float>.zero, haze = SIMD4<Float>.zero, more = SIMD4<Float>.zero
    var cutA: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
    var cutB: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
}

private struct GreyEdge { var x, y, z, nx, ny, nz, part, stick: Float }
private struct GreyBlock { var m: simd_float4x4; var tint: SIMD4<Float> }
private struct GreyBody { var x, y, z, heading, stride, phase, scale, girth: Float; var marks, seed: UInt32; var fell, speed: Float }

final class GreyPainter {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let world: GreyWorld
    private let points: MTLBuffer, faces: MTLBuffer, kinds: MTLBuffer
    private var tiles: [(low: SIMD3<Float>, high: SIMD3<Float>, first: Int, count: Int)] = []
    private let full: MTLBuffer, fullCount: Int, plain: MTLBuffer, plainCount: Int, cube: MTLBuffer
    private let worldPipe: MTLRenderPipelineState, personPipe: MTLRenderPipelineState, blockPipe: MTLRenderPipelineState, skyPipe: MTLRenderPipelineState
    private let worldDark: MTLRenderPipelineState, personDark: MTLRenderPipelineState, blockDark: MTLRenderPipelineState
    private let test: MTLDepthStencilState, open: MTLDepthStencilState
    private let moonMap: MTLTexture, nearMap: MTLTexture
    private var colour: MTLTexture?, depth: MTLTexture?
    private var crowdBuffers: [MTLBuffer] = [], blockBuffers: [MTLBuffer] = []
    private var turn = 0
    private var shaded = -1
    private let slots = DispatchSemaphore(value: 3)
    private var tints = [Float](repeating: 0.5, count: 256)
    let beam = simd_normalize(SIMD3<Float>(-0.52, 0.62, 0.60))
    private(set) var gpu = 0.0

    init(_ world: GreyWorld) throws {
        self.world = world
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw GreyFault("no Metal device") }
        (self.device, self.queue) = (device, queue)
        let mesh = world.mesh
        let cell: Float = 64, n = mesh.kinds.count
        var keys = [Int32](repeating: 0, count: n)
        var count = [Int](repeating: 0, count: 128 * 128 + 1)
        for f in 0..<n {
            let c = (mesh.points[Int(mesh.faces[f * 3])] + mesh.points[Int(mesh.faces[f * 3 + 1])] + mesh.points[Int(mesh.faces[f * 3 + 2])]) / 3
            let key = min(127, max(0, Int(c.x / cell) + 64)) + 128 * min(127, max(0, Int(c.z / cell) + 64))
            keys[f] = Int32(key)
            count[key + 1] += 1
        }
        for i in 0..<128 * 128 { count[i + 1] += count[i] }
        var next = count, order = [UInt32](repeating: 0, count: n * 3), sorts = [UInt8](repeating: 0, count: n)
        for f in 0..<n {
            let to = next[Int(keys[f])]
            next[Int(keys[f])] += 1
            for k in 0..<3 { order[to * 3 + k] = mesh.faces[f * 3 + k] }
            sorts[to] = mesh.kinds[f]
        }
        for k in 0..<128 * 128 where count[k + 1] > count[k] {
            var low = SIMD3<Float>(repeating: .infinity), high = -low
            for i in count[k] * 3..<count[k + 1] * 3 { let p = mesh.points[Int(order[i])]; low = simd_min(low, p); high = simd_max(high, p) }
            tiles.append((low, high, count[k], count[k + 1] - count[k]))
        }
        var packed = [Float]()
        packed.reserveCapacity(mesh.points.count * 3)
        for p in mesh.points { packed.append(p.x); packed.append(p.y); packed.append(p.z) }
        func buffer<T>(_ a: [T]) throws -> MTLBuffer {
            guard let b = a.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { throw GreyFault("no room for the world on the GPU") }
            return b
        }
        points = try buffer(packed)
        faces = try buffer(order)
        kinds = try buffer(sorts)
        let man = GreyPainter.man(false), far = GreyPainter.man(true)
        (full, fullCount, plain, plainCount) = (try buffer(man), man.count, try buffer(far), far.count)
        cube = try buffer(GreyPainter.box(SIMD3(0, 0, 0), SIMD3(1, 1, 1), 0))
        let library = try device.makeLibrary(source: greyShader, options: nil)
        func pipe(_ v: String, _ f: String?, _ shadow: Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: v)
            d.fragmentFunction = f.flatMap { library.makeFunction(name: $0) }
            d.depthAttachmentPixelFormat = .depth32Float
            if !shadow { d.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb; d.rasterSampleCount = 4 }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        worldPipe = try pipe("worldVertex", "worldFragment", false)
        personPipe = try pipe("personVertex", "solidFragment", false)
        blockPipe = try pipe("blockVertex", "solidFragment", false)
        skyPipe = try pipe("skyVertex", "skyFragment", false)
        worldDark = try pipe("worldVertex", "worldShadow", true)
        personDark = try pipe("personVertex", nil, true)
        blockDark = try pipe("blockVertex", nil, true)
        func state(_ c: MTLCompareFunction, _ write: Bool) -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = c
            d.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: d)!
        }
        test = state(.less, true)
        open = state(.lessEqual, false)
        func map(_ size: Int) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: size, height: size, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            guard let t = device.makeTexture(descriptor: d) else { throw GreyFault("no room for a shadow map") }
            return t
        }
        moonMap = try map(4096)
        nearMap = try map(2048)
        for _ in 0..<3 {
            crowdBuffers.append(device.makeBuffer(length: 8000 * MemoryLayout<GreyBody>.stride, options: .storageModeShared)!)
            blockBuffers.append(device.makeBuffer(length: 12000 * MemoryLayout<GreyBlock>.stride, options: .storageModeShared)!)
        }
        for i in 0..<18 { tints[i] = 0.30 }
        for (k, v) in [(18, 0.46), (19, 0.42), (20, 0.40), (21, 0.33), (22, 0.44), (23, 0.28), (24, 0.26), (25, 0.10), (26, 0.44), (27, 0.50), (28, 0.36), (29, 0.30), (30, 0.31)] as [(Int, Float)] { tints[k] = v }
        let names = (try? String(contentsOfFile: world.folder + "/world.names", encoding: .utf8)) ?? ""
        for row in names.split(separator: "\n") where row.hasPrefix("kind ") {
            let q = row.split(separator: " ")
            guard q.count > 2, let k = Int(q[1]), k < 255 else { continue }
            if q[2].contains("water") || q[2].contains("stream") { tints[k] = 0.14 }
        }
    }

    private static func box(_ c: SIMD3<Float>, _ s: SIMD3<Float>, _ part: Float, stick: Float = -1) -> [GreyEdge] {
        var out: [GreyEdge] = []
        for axis in 0..<3 {
            for sign in [Float(-1), 1] {
                var n = SIMD3<Float>.zero, u = n, v = n
                n[axis] = sign
                u[(axis + 1) % 3] = 0.5
                v[(axis + 2) % 3] = 0.5 * sign
                let m = n * 0.5
                for q in [m - u - v, m + u - v, m + u + v, m - u - v, m + u + v, m - u + v] {
                    let p = c + q * s
                    out.append(GreyEdge(x: p.x, y: p.y, z: p.z, nx: n.x, ny: n.y, nz: n.z, part: part, stick: stick))
                }
            }
        }
        return out
    }

    private static func man(_ far: Bool) -> [GreyEdge] {
        var m = box(SIMD3(0, 1.19, 0), SIMD3(0.40, 0.56, 0.23), 0) + box(SIMD3(0, 1.62, 0.01), SIMD3(0.19, 0.26, 0.22), 1)
        if far {
            m += box(SIMD3(0.10, 0.46, 0), SIMD3(0.15, 0.92, 0.17), 2) + box(SIMD3(-0.10, 0.46, 0), SIMD3(0.15, 0.92, 0.17), 3)
        } else {
            m += box(SIMD3(0, 0.97, 0), SIMD3(0.34, 0.16, 0.21), 0)
            for (k, x) in [(Float(0), Float(0.10)), (1, -0.10)] {
                m += box(SIMD3(x, 0.70, 0), SIMD3(0.16, 0.46, 0.18), 2 + k) + box(SIMD3(x, 0.26, 0), SIMD3(0.12, 0.44, 0.13), 4 + k) + box(SIMD3(x, 0.035, 0.05), SIMD3(0.10, 0.07, 0.25), 4 + k)
                m += box(SIMD3(x * 2.6, 1.28, 0), SIMD3(0.11, 0.32, 0.12), 6 + k) + box(SIMD3(x * 2.6, 0.98, 0), SIMD3(0.09, 0.32, 0.09), 8 + k)
            }
        }
        for i in m.indices where m[i].part >= 6 && m[i].part <= 9 { m[i].part = m[i].x > 0 ? (m[i].part < 8 ? 7 : 9) : (m[i].part < 8 ? 6 : 8) }
        for i in m.indices where m[i].part >= 2 && m[i].part <= 5 { let shin = m[i].part >= 4; m[i].part = (shin ? 4 : 2) + (m[i].x > 0 ? 1 : 0) }
        m += box(SIMD3(0.26, 1.25, 0), SIMD3(0.028, 2.3, 0.028), 10, stick: 0)
        m += box(SIMD3(-0.26, 1.22, 0.04), SIMD3(0.028, 0.50, 0.028), 11, stick: 0.04) + box(SIMD3(-0.26, 0.46, 0.04), SIMD3(0.028, 0.50, 0.028), 11, stick: 0.04) + box(SIMD3(-0.26, 0.84, 0.10), SIMD3(0.028, 0.36, 0.028), 11, stick: 0.10)
        m += box(SIMD3(-0.33, 0.98, 0.02), SIMD3(0.05, 0.62, 0.52), 12)
        m += box(SIMD3(0.26, 1.7, 0), SIMD3(0.028, 3.4, 0.028), 13, stick: 0) + box(SIMD3(0.26, 3.0, -0.42), SIMD3(0.02, 0.7, 0.8), 13)
        m += box(SIMD3(0.26, 1.16, 0), SIMD3(0.028, 0.72, 0.028), 14, stick: 0) + box(SIMD3(0.26, 1.46, 0.03), SIMD3(0.06, 0.13, 0.22), 14)
        return m
    }

    private func look(_ eye: SIMD3<Float>, _ at: SIMD3<Float>, _ up: SIMD3<Float> = SIMD3(0, 1, 0)) -> simd_float4x4 {
        let z = simd_normalize(eye - at), x = simd_normalize(simd_cross(up, z)), y = simd_cross(z, x)
        return simd_float4x4(SIMD4(x.x, y.x, z.x, 0), SIMD4(x.y, y.y, z.y, 0), SIMD4(x.z, y.z, z.z, 0), SIMD4(-simd_dot(x, eye), -simd_dot(y, eye), -simd_dot(z, eye), 1))
    }

    private func flat(_ centre: SIMD3<Float>, _ half: Float, _ deep: Float) -> simd_float4x4 {
        let v = look(centre + beam * deep, centre, SIMD3(0, 1, 0))
        let o = simd_float4x4(diagonal: SIMD4(1 / half, 1 / half, -1 / (2 * deep), 1))
        return o * v
    }

    private func frame(_ night: GreyNight, _ c: GreyCamera, _ size: CGSize) -> GreyFrame {
        var f = GreyFrame()
        let eye = SIMD3<Float>(c.eye), focus = SIMD3<Float>(c.focus)
        var v = look(eye, focus)
        if c.sway != .zero {
            let s = c.sway
            let turn = simd_quatf(angle: Float(s.x), axis: SIMD3(0, 1, 0)) * simd_quatf(angle: Float(s.y), axis: SIMD3(1, 0, 0)) * simd_quatf(angle: Float(s.z), axis: SIMD3(0, 0, 1))
            v = simd_float4x4(turn.inverse) * v
        }
        let tall = tan(Float(c.lens) * .pi / 360), aspect = Float(size.width / size.height), n: Float = 0.15, z: Float = 9000
        let p = simd_float4x4(SIMD4(1 / (tall * aspect), 0, 0, 0), SIMD4(0, 1 / tall, 0, 0), SIMD4(0, 0, -z / (z - n), -1), SIMD4(0, 0, -z * n / (z - n), 0))
        f.view = p * v
        f.back = f.view.inverse
        f.moon = flat(SIMD3(0, 14, -35), 178, 300)
        let ahead = simd_normalize(focus - eye), spot = eye + ahead * min(simd_distance(eye, focus), 60), snap: Float = 120 / 2048
        f.near = flat(SIMD3((spot.x / snap).rounded() * snap, (spot.y / snap).rounded() * snap, (spot.z / snap).rounded() * snap), 60, 120)
        f.eye = SIMD4(eye, 1)
        f.beam = SIMD4(beam, 0)
        let t = Float(night.stage.night), dusk = max(0, 1 - t / 0.09), dawn = max(0, (t - 0.88) / 0.12), day = max(dusk, dawn)
        let warm = SIMD3<Float>(1.0, 0.86, 0.72), cool = SIMD3<Float>(0.80, 0.90, 1.0)
        let moon = Float(0.55 + 0.45 * night.sky.state.moonlight)
        f.light = SIMD4(cool * (1.15 * moon) + warm * 0.25 * day, 0)
        let tone = simd_mix(cool, warm, SIMD3(repeating: day * 0.6))
        f.up = SIMD4(tone * (0.13 + 0.62 * day), 0)
        f.down = SIMD4(tone * (0.035 + 0.25 * day), 0)
        f.haze = SIMD4(tone * (0.075 + 0.52 * day), 0.0009)
        f.more = SIMD4(1.75, 0, 2 * tall / Float(size.height), Float(night.clock))
        var cuts = 0
        withUnsafeMutableBytes(of: &f.cutA) { a in
            withUnsafeMutableBytes(of: &f.cutB) { b in
                let a = a.bindMemory(to: SIMD4<Float>.self), b = b.bindMemory(to: SIMD4<Float>.self)
                for s in night.broken.sorted() where cuts < 24 {
                    let q = Siege.sections[s], c = world.crest(q.wall, q.at.x, q.at.z), g = world.floors.ground(c.at.x + c.out.x * 4, c.at.y + c.out.y * 4)
                    a[cuts] = SIMD4(Float(c.at.x), Float(g), Float(c.at.y), 4.2)
                    b[cuts] = SIMD4(Float(-c.out.y), Float(c.out.x), 4.5, 0)
                    cuts += 1
                }
            }
        }
        f.more.y = Float(cuts)
        return f
    }

    private func seen(_ low: SIMD3<Float>, _ high: SIMD3<Float>, _ m: simd_float4x4) -> Bool {
        let t = m.transpose
        for plane in [t.columns.3 + t.columns.0, t.columns.3 - t.columns.0, t.columns.3 + t.columns.1, t.columns.3 - t.columns.1, t.columns.2, t.columns.3 - t.columns.2] {
            let p = SIMD3(plane.x > 0 ? high.x : low.x, plane.y > 0 ? high.y : low.y, plane.z > 0 ? high.z : low.z)
            if plane.x * p.x + plane.y * p.y + plane.z * p.z + plane.w < 0 { return false }
        }
        return true
    }

    private func blocks(_ night: GreyNight, _ eye: SIMD3<Float>, _ pixel: Float) -> [GreyBlock] {
        var out: [GreyBlock] = []
        func bar(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ wide: Float, _ tint: Float, thin: Float? = nil, glow: Float = 0, side: SIMD3<Float>? = nil) {
            let d = b - a, l = simd_length(d)
            guard l > 1e-4, out.count < 12000 else { return }
            let y = d / l, w = max(wide, simd_distance(eye, (a + b) / 2) * pixel * 0.8)
            var x = side ?? (abs(y.y) > 0.95 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0))
            x = simd_normalize(x - y * simd_dot(x, y))
            let z = simd_cross(x, y), m = (a + b) / 2
            out.append(GreyBlock(m: simd_float4x4(SIMD4(x * w, 0), SIMD4(d, 0), SIMD4(z * (thin ?? w), 0), SIMD4(m, 1)), tint: SIMD4(tint, tint * (glow > 0 ? 0.6 : 1), tint * (glow > 0 ? 0.25 : 1), glow)))
        }
        func vec(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Float> { SIMD3(Float(x), Float(y), Float(z)) }
        let now = night.clock, up = SIMD3<Float>(0, 1, 0)
        for g in Site.gates where g.kind != .ramp {
            guard let q = world.gate(g.id) else { continue }
            let o = world.outward(gate: g.id), side = SIMD2(-o.y, o.x), health = night.stage.gates.indices.contains(g.id) ? night.stage.gates[g.id] : 1, ajar = Double(night.crowd.ajar[g.id])
            for s in [-1.0, 1] {
                let hinge = SIMD2(q.at[0], q.at[1]) + side * (s * q.width / 2), turn = health <= 0 ? 1.35 : ajar * 1.35
                let along = side * (-s * cos(turn)) + o * (-sin(turn)), tip = hinge + along * (q.width / 2)
                if health <= 0 {
                    let a = vec(hinge.x, q.sill + 0.12, hinge.y), n = SIMD3(Float(o.x), 0, Float(o.y))
                    bar(a - n * Float(q.height) * (s > 0 ? 0.9 : 0.4), a + n * Float(q.height) * (s > 0 ? 0.1 : 0.6), Float(q.width / 2), 0.34, thin: 0.14, side: SIMD3(Float(side.x), 0, Float(side.y)))
                } else {
                    let m = (hinge + tip) / 2
                    bar(vec(m.x, q.sill, m.y), vec(m.x, q.sill + q.height, m.y), Float(q.width / 2), 0.34, thin: 0.16, side: SIMD3(Float(along.x), 0, Float(along.y)))
                }
            }
        }
        for l in night.stage.ladders where l.raised > 0.02 && l.health > 0 {
            let c = world.crest(l.wall, l.at.x, l.at.z), half = (world.plan.walls["\(l.wall)"]?.thick ?? 3) / 2, p = world.world(l.at.x, l.at.z)
            let edge = SIMD2(p.x, p.z), from = c.at + c.out * half, slid = from + (edge - c.at) - c.out * ((edge - c.at) * c.out).sum()
            let foot = slid + c.out * 2.4, low = world.ground(foot.x, foot.y), high = c.walk + 1, rise = min(1, l.raised)
            let a = vec(foot.x, low, foot.y), b = vec(slid.x, high, slid.y), long = simd_length(b - a), lie = simd_normalize(SIMD3(Float(c.out.x), 0.12, Float(c.out.y)))
            let dir = simd_normalize(lie * Float(1 - rise) + simd_normalize(b - a) * Float(rise)), s = SIMD3(Float(-c.out.y), 0, Float(c.out.x)) * 0.24
            bar(a - s, a - s + dir * long, 0.07, 0.26)
            bar(a + s, a + s + dir * long, 0.07, 0.26)
            if simd_distance(eye, a) < 160 { for k in 1..<max(2, Int(long / 0.33)) { let at = a + dir * (Float(k) * 0.33); bar(at - s, at + s, 0.045, 0.26) } }
        }
        for e in night.stage.engines where e.health > 0 {
            let p = world.world(e.at.x, e.at.z), y = world.ground(p.x, p.z), at = vec(p.x, y, p.z), n = SIMD3<Float>(0, 0, e.attacker ? -1 : 1), s = SIMD3<Float>(1, 0, 0), v: Float = e.attacker ? 0.2 : 0.6
            for k in [Float(-1), 1] {
                bar(at + s * k * 1.1 - n * 2.4 + up * 0.35, at + s * k * 1.1 + n * 2.4 + up * 0.35, 0.34, v)
                bar(at + s * k * 1.1 + n * 0.9 + up * 0.3, at + s * k * 0.8 + up * 2.9, 0.26, v)
                bar(at + s * k * 1.1 - n * 1.2 + up * 0.3, at + s * k * 0.8 + up * 2.9, 0.22, v)
            }
            bar(at - s * 1.4 + up * 2.9, at + s * 1.4 + up * 2.9, 0.26, v)
            let wait = max(0, e.ready - now), swing = wait > 0 ? Float(min(1, max(0, 1 - (night.siege.tuning.shellReload - wait) / 1.2))) : 0
            let a = (e.route.isEmpty && wait <= 0 ? Float(-0.75) : wait > 0 ? 0.9 * (1 - swing) - 0.75 * swing : 0.3)
            let arm = simd_normalize(up * cos(a) + n * sin(a)), pivot = at + up * 2.9
            bar(pivot - arm * 1.4, pivot + arm * 4.2, 0.2, v)
            bar(pivot - arm * 1.9, pivot - arm * 1.1, 0.95, v * 0.8)
        }
        for s in night.stage.shells {
            guard night.stage.engines.indices.contains(s.engine) || night.siege.night.engines.indices.contains(s.engine) else { continue }
            let e = night.siege.night.engines[s.engine], long = max(2, hypot(e.at.x - s.x, e.at.z - s.z) / night.siege.tuning.shellSpeed), t = 1 - (s.lands - now) / long
            guard t >= 0, t <= 1 else { continue }
            let a = world.world(e.at.x, e.at.z), b = world.world(s.x, s.z), from = SIMD3(a.x, world.ground(a.x, a.z) + 6, a.z), to = SIMD3(b.x, world.ground(b.x, b.z) + max(0, s.y - Site.height(s.x, s.z)), b.z)
            var p = from + (to - from) * t
            p.y += GreyWorld.span(from, to) * 0.9 * t * (1 - t)
            bar(vec(p.x, p.y - 0.28, p.z), vec(p.x, p.y + 0.28, p.z), 0.56, 0.5)
        }
        for f in night.stage.figures where f.shown && f.attacker && f.job == .ram && f.onWall == nil {
            let p = world.world(f.x, f.z), at = vec(p.x, world.ground(p.x, p.z), p.z), n = SIMD3(Float(sin(f.heading)), 0, Float(cos(f.heading))), s = SIMD3(n.z, 0, -n.x)
            let shove = f.speed < 0.1 && f.fighting == false ? Float(max(0, sin(now * 2.4))) * 0.9 : 0
            bar(at - n * 2.6 + up * 1.1 + n * shove, at + n * 3.0 + up * 1.1 + n * shove, 0.5, 0.2)
            for k in [Float(-1), 1] {
                bar(at - n * 2.4 + s * k * 0.1 + up * 2.75, at + n * 2.4 + s * k * 0.1 + up * 2.75, 0.12, 0.16)
                for z in [Float(-2.2), 2.2] { bar(at + n * z + s * k * 1.3, at + n * z + s * k * 0.1 + up * 2.75, 0.14, 0.16) }
                let a = at + s * k * 0.75 + up * 2.05
                bar(a - n * 2.5, a + n * 2.5, 1.7, 0.22, thin: 0.07, side: simd_normalize(s * k * 1.4 - up * 1.45))
            }
        }
        for a in night.arrows {
            let t = (now - a.born) / a.flight
            if t < 0 { continue }
            let u = min(1, t), p = a.at(u), q = a.at(max(0, u - 0.9 / max(1, GreyWorld.span(a.from, a.to))))
            bar(SIMD3<Float>(q), SIMD3<Float>(p), 0.022, a.attacker ? 0.12 : 0.7)
        }
        for i in night.stage.places.indices where night.stage.places[i].fire > 0.02 {
            guard let h = world.plan.buildings["\(i)"] else { continue }
            let c = cos(h.turn), s = sin(h.turn), hot = Float(min(1, night.stage.places[i].fire))
            for k in 0..<40 {
                let a = fmod(Double(k) * 0.618, 1) - 0.5, b = fmod(Double(k) * 0.381 + 0.2, 1) - 0.5, x = a * h.size[0], z = b * h.size[1]
                let tall = Float(1 + 2.6 * abs(sin(now * 3.1 + Double(k) * 1.7))) * hot, at = vec(h.at[0] + x * c + z * s, h.level + h.h * (0.45 + 0.4 * fmod(Double(k) * 0.27, 1)), h.at[1] - x * s + z * c)
                bar(at, at + up * tall, 0.7 * hot, 1, glow: 2.2)
            }
        }
        for s in night.broken {
            let q = Siege.sections[s], c = world.crest(q.wall, q.at.x, q.at.z), g = world.floors.ground(c.at.x + c.out.x * 4, c.at.y + c.out.y * 4)
            var r = UInt64(s + 7)
            func roll() -> Double { r = r &* 6364136223846793005 &+ 1442695040888963407; return Double(r >> 40) / Double(1 << 24) }
            for _ in 0..<90 {
                let a = (roll() - 0.5) * 9, b = (roll() - 0.5) * 9, z = roll(), x = c.at.x - c.out.y * a + c.out.x * b, w = c.at.y + c.out.x * a + c.out.y * b, y = max(g - 0.5, world.ground(x, w)) + z * 0.9, size = Float(0.35 + roll() * 0.8)
                let lean = simd_normalize(SIMD3(Float(roll() - 0.5), Float(0.4 + roll()), Float(roll() - 0.5)))
                bar(vec(x, y, w), vec(x, y, w) + lean * size, size * 0.8, 0.56)
            }
        }
        return out
    }

    func paint(_ night: GreyNight, _ c: GreyCamera, to target: MTLTexture, commands: MTLCommandBuffer) {
        slots.wait()
        turn = (turn + 1) % 3
        let size = CGSize(width: target.width, height: target.height)
        var f = frame(night, c, size)
        let eye = SIMD3<Float>(c.eye), pixel = f.more.z
        let bodies = crowdBuffers[turn].contents().bindMemory(to: GreyBody.self, capacity: 8000)
        var near = 0, far = 0, casts = 0
        func body(_ p: GreyPerson) -> GreyBody { GreyBody(x: p.at.x, y: p.at.y, z: p.at.z, heading: p.heading, stride: p.stride, phase: p.phase, scale: p.scale, girth: p.girth, marks: p.marks, seed: p.seed, fell: p.fell, speed: p.speed) }
        var distant: [GreyPerson] = []
        for list in [night.people, night.fallen] {
            for p in list where near + distant.count < 7999 {
                guard seen(p.at - SIMD3(2, 1, 2), p.at + SIMD3(2, 3.6, 2), f.view) || simd_distance(p.at, eye) < 40 else { continue }
                if simd_distance(p.at, eye) < 75 { bodies[near] = body(p); near += 1 } else { distant.append(p) }
            }
        }
        casts = near
        for p in distant { bodies[near + far] = body(p); far += 1 }
        casts = near + far
        let props = blocks(night, eye, pixel), count = min(12000, props.count)
        props.withUnsafeBytes { if count > 0 { blockBuffers[turn].contents().copyMemory(from: $0.baseAddress!, byteCount: count * MemoryLayout<GreyBlock>.stride) } }
        func people(_ e: MTLRenderCommandEncoder, _ all: Bool) {
            e.setVertexBuffer(crowdBuffers[turn], offset: 0, index: 3)
            if near > 0 { e.setVertexBuffer(all ? full : plain, offset: 0, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: all ? fullCount : plainCount, instanceCount: near) }
            if far > 0 { e.setVertexBuffer(plain, offset: 0, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: plainCount, instanceCount: far, baseInstance: near) }
        }
        func dark(_ map: MTLTexture, _ which: UInt32, _ draw: (MTLRenderCommandEncoder) -> Void) {
            let d = MTLRenderPassDescriptor()
            d.depthAttachment.texture = map
            d.depthAttachment.loadAction = .clear
            d.depthAttachment.storeAction = .store
            d.depthAttachment.clearDepth = 1
            guard let e = commands.makeRenderCommandEncoder(descriptor: d) else { return }
            var which = which
            e.setDepthStencilState(test)
            e.setDepthBias(2, slopeScale: 2, clamp: 0.01)
            e.setVertexBytes(&f, length: MemoryLayout<GreyFrame>.stride, index: 1)
            e.setFragmentBytes(&f, length: MemoryLayout<GreyFrame>.stride, index: 1)
            e.setVertexBytes(&which, length: 4, index: 2)
            draw(e)
            e.endEncoding()
        }
        if shaded != night.broken.count {
            shaded = night.broken.count
            dark(moonMap, 1) { e in
                e.setRenderPipelineState(worldDark)
                e.setVertexBuffer(points, offset: 0, index: 0)
                for t in tiles where t.low.x < 420 && t.high.x > -420 && t.low.z < 420 && t.high.z > -420 { e.drawIndexedPrimitives(type: .triangle, indexCount: t.count * 3, indexType: .uint32, indexBuffer: faces, indexBufferOffset: t.first * 12) }
            }
        }
        dark(nearMap, 2) { e in
            if casts > 0 { e.setRenderPipelineState(personDark); people(e, false) }
            if count > 0 { e.setRenderPipelineState(blockDark); e.setVertexBuffer(cube, offset: 0, index: 0); e.setVertexBuffer(blockBuffers[turn], offset: 0, index: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36, instanceCount: count) }
        }
        if colour?.width != target.width || colour?.height != target.height {
            func many(_ p: MTLPixelFormat) -> MTLTexture? {
                let d = MTLTextureDescriptor()
                (d.textureType, d.pixelFormat, d.width, d.height, d.sampleCount, d.usage, d.storageMode) = (.type2DMultisample, p, target.width, target.height, 4, .renderTarget, .memoryless)
                return device.makeTexture(descriptor: d)
            }
            colour = many(.bgra8Unorm_srgb)
            depth = many(.depth32Float)
        }
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = colour
        d.colorAttachments[0].resolveTexture = target
        d.colorAttachments[0].loadAction = .clear
        d.colorAttachments[0].storeAction = .multisampleResolve
        d.depthAttachment.texture = depth
        d.depthAttachment.loadAction = .clear
        d.depthAttachment.storeAction = .dontCare
        d.depthAttachment.clearDepth = 1
        if let e = commands.makeRenderCommandEncoder(descriptor: d) {
            var which: UInt32 = 0
            e.setVertexBytes(&f, length: MemoryLayout<GreyFrame>.stride, index: 1)
            e.setFragmentBytes(&f, length: MemoryLayout<GreyFrame>.stride, index: 1)
            e.setVertexBytes(&which, length: 4, index: 2)
            e.setFragmentTexture(moonMap, index: 0)
            e.setFragmentTexture(nearMap, index: 1)
            e.setDepthStencilState(test)
            e.setRenderPipelineState(worldPipe)
            e.setVertexBuffer(points, offset: 0, index: 0)
            e.setFragmentBuffer(kinds, offset: 0, index: 3)
            e.setFragmentBytes(tints, length: 1024, index: 4)
            for t in tiles where seen(t.low, t.high, f.view) {
                var base = UInt32(t.first)
                e.setFragmentBytes(&base, length: 4, index: 2)
                e.drawIndexedPrimitives(type: .triangle, indexCount: t.count * 3, indexType: .uint32, indexBuffer: faces, indexBufferOffset: t.first * 12)
            }
            if casts > 0 { e.setRenderPipelineState(personPipe); people(e, true) }
            if count > 0 { e.setRenderPipelineState(blockPipe); e.setVertexBuffer(cube, offset: 0, index: 0); e.setVertexBuffer(blockBuffers[turn], offset: 0, index: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36, instanceCount: count) }
            e.setDepthStencilState(open)
            e.setRenderPipelineState(skyPipe)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        commands.addCompletedHandler { [slots, weak self] b in
            let spent = b.gpuEndTime - b.gpuStartTime
            DispatchQueue.main.async { self?.gpu += spent }
            slots.signal()
        }
    }
}

final class GreyFilm {
    let painter: GreyPainter
    let width: Int, height: Int
    private let writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var cache: CVMetalTextureCache?
    private var frames = 0
    private let rate: Int32 = 30

    init(_ painter: GreyPainter, path: String, width: Int = 1280, height: Int = 720) throws {
        (self.painter, self.width, self.height) = (painter, width, height)
        try? FileManager.default.removeItem(atPath: path)
        writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: path), fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000, AVVideoMaxKeyFrameIntervalKey: 60]])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: GreyFilm.attributes(width, height))
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? GreyFault("the film can't be written to " + path) }
        writer.startSession(atSourceTime: .zero)
        CVMetalTextureCacheCreate(nil, nil, painter.device, nil, &cache)
    }

    private static func attributes(_ w: Int, _ h: Int) -> [String: Any] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h, kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
    }

    func still(_ night: GreyNight, _ camera: GreyCamera, words: String) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) } else { CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, GreyFilm.attributes(width, height) as CFDictionary, &made) }
        guard let made, let cache else { return nil }
        var link: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, made, nil, .bgra8Unorm_srgb, width, height, 0, &link)
        guard let link, let texture = CVMetalTextureGetTexture(link), let commands = painter.queue.makeCommandBuffer() else { return nil }
        painter.paint(night, camera, to: texture, commands: commands)
        commands.commit()
        commands.waitUntilCompleted()
        write(words, on: made)
        return made
    }

    private func context(_ b: CVPixelBuffer) -> CGContext? {
        CGContext(data: CVPixelBufferGetBaseAddress(b), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    private func write(_ words: String, on b: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(b, [])
        defer { CVPixelBufferUnlockBaseAddress(b, []) }
        guard let c = context(b), !words.isEmpty else { return }
        let old = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        let text = NSAttributedString(string: words, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.85)]), size = text.size()
        NSColor(white: 0, alpha: 0.45).setFill()
        NSRect(x: 0, y: 0, width: size.width + 20, height: 26).fill()
        text.draw(at: NSPoint(x: 10, y: 4))
        NSGraphicsContext.current = old
    }

    func picture(_ b: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        return context(b)?.makeImage()
    }

    func add(_ b: CVPixelBuffer) {
        while !input.isReadyForMoreMediaData, writer.status == .writing { usleep(1000) }
        adaptor.append(b, withPresentationTime: CMTime(value: CMTimeValue(frames), timescale: rate))
        frames += 1
    }

    func close() {
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
    }

    static func save(_ image: CGImage, _ path: String) {
        let jpeg = path.hasSuffix(".jpg")
        guard let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, (jpeg ? "public.jpeg" : "public.png") as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(to, image, jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary : nil)
        CGImageDestinationFinalize(to)
    }

    static func sheet(_ pictures: [CGImage], across: Int, _ path: String) {
        guard let first = pictures.first, let c = CGContext(data: nil, width: across * first.width, height: (pictures.count + across - 1) / across * first.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        for (i, p) in pictures.enumerated() { c.draw(p, in: CGRect(x: i % across * first.width, y: c.height - (i / across + 1) * first.height, width: first.width, height: first.height)) }
        if let image = c.makeImage() { save(image, path) }
    }

    static func small(_ image: CGImage, _ width: Int) -> CGImage? {
        let height = image.height * width / image.width
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .medium
        c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return c.makeImage()
    }
}

final class GreyLane {
    private var holder: Process?
    private var rope: Pipe?
    private var since = 0.0
    private(set) var waited = 0.0
    private let wanted = FileManager.default.isExecutableFile(atPath: "Tools/render.sh")

    func hold() {
        guard wanted else { return }
        let now = GreyNight.now()
        if holder != nil, now - since < 85, holder!.isRunning { return }
        drop()
        let p = Process(), rope = Pipe(), word = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["Tools/render.sh", "picture", "/bin/sh", "-c", "echo on; read x"]
        (p.standardInput, p.standardOutput) = (rope, word)
        guard (try? p.run()) != nil else { return }
        _ = word.fileHandleForReading.availableData
        (holder, self.rope, since) = (p, rope, GreyNight.now())
        waited += since - now
    }

    func drop() {
        guard let holder else { return }
        try? rope?.fileHandleForWriting.close()
        holder.waitUntilExit()
        (self.holder, rope) = (nil, nil)
        usleep(300_000)
    }
}

enum GreyRun {
    static func value(_ name: String) -> String? { CommandLine.arguments.first { $0.hasPrefix("--\(name)=") }.map { String($0.dropFirst(name.count + 3)) } }

    static func night() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard let folder = GreyWorld.newest() else { throw GreyFault("no round in Build/Form with world.vmsh and plan.json") }
        let seed = value("night").flatMap(UInt64.init) ?? 1, speed = value("speed").flatMap(Double.init) ?? 16, seat = value("seat").flatMap(GreyNight.Seat.init) ?? .watch
        let out = value("out") ?? "Build/Night/run", until = value("until").flatMap(Double.init) ?? 1e9, from = value("from").flatMap(Double.init) ?? 0, begun = GreyNight.now()
        for part in ["/pictures", "/events"] { try FileManager.default.createDirectory(atPath: out + part, withIntermediateDirectories: true) }
        let world = try GreyWorld(folder), night = GreyNight(world: world, seed: seed, seat: seat), painter = try GreyPainter(world), film = try GreyFilm(painter, path: out + "/night.mp4")
        print("ready after", String(format: "%.1f s", GreyNight.now() - begun))
        let lane = GreyLane()
        defer { lane.drop() }
        while night.clock < from, !night.done { night.advance(0.5); night.film(1.0 / 30) }
        var next = (night.clock / 10).rounded(.up) * 10, thumbs: [CGImage] = [], told = night.clock, ends = 0, shown = 0, painted = 0.0
        func words(_ extra: String = "") -> String { "\(GreyNight.watch(night.clock))  watch \(night.stage.watch)\(extra)" }
        while night.clock < until {
            let live = !night.done
            lane.hold()
            if !live { ends += 1; if ends > 90 { break } }
            autoreleasepool {
                night.advance(live ? speed / 30 : 1.0 / 30)
                night.film(1.0 / 30)
                let t = GreyNight.now()
                guard let b = film.still(night, night.camera, words: words()) else { return }
                film.add(b)
                if night.clock >= next, live {
                    next += 10
                    if let p = film.picture(b) {
                        GreyFilm.save(p, String(format: "%@/pictures/%04d.jpg", out, Int(night.clock)))
                        if let s = GreyFilm.small(p, 320) { thumbs.append(s) }
                    }
                }
                for l in night.fresh where l.big || l.kind == "lost" {
                    guard let at = l.at, shown < 200, let e = film.still(night, night.witness(at), words: words("  \(l.kind): \(l.text)")), let p = film.picture(e) else { continue }
                    shown += 1
                    GreyFilm.save(p, String(format: "%@/events/%04d-%@-%d.jpg", out, Int(l.time), l.kind, shown))
                }
                painted += GreyNight.now() - t
            }
            if night.clock - told >= 300 { told = night.clock; print(GreyNight.watch(told), String(format: "%.0f s", GreyNight.now() - begun), night.people.count, "seen", night.fallen.count, "fallen") }
        }
        night.finish()
        film.close()
        lane.drop()
        for i in Swift.stride(from: 0, to: thumbs.count, by: 60) { GreyFilm.sheet(Array(thumbs[i..<min(thumbs.count, i + 60)]), across: 8, "\(out)/sheet-\(i / 60 + 1).jpg") }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let list = world.issues().enumerated().map { "\($0.offset + 1). [\($0.element.subject)] \($0.element.text)" }.joined(separator: "\n")
        try list.write(toFile: out + "/disagree.txt", atomically: true, encoding: .utf8)
        try (night.report() + String(format: "picture %.1f s, of it GPU %.1f; waiting for a render lane %.1f s; whole run %.1f s\n", painted, painter.gpu, lane.waited, GreyNight.now() - begun)).write(toFile: out + "/log.txt", atomically: true, encoding: .utf8)
        print(String(format: "done in %.0f s, picture %.0f, GPU %.0f, waiting %.0f", GreyNight.now() - begun, painted, painter.gpu, lane.waited), out)
    }

    static func stills() throws {
        guard let folder = GreyWorld.newest() else { throw GreyFault("no round in Build/Form with world.vmsh and plan.json") }
        let out = value("out") ?? "Build/Night/stills", at = value("minute").flatMap(Double.init) ?? 4, seed = value("seed").flatMap(UInt64.init) ?? 1
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let world = try GreyWorld(folder), night = GreyNight(world: world, seed: seed, seat: value("seat").flatMap(GreyNight.Seat.init) ?? .watch), painter = try GreyPainter(world), film = try GreyFilm(painter, path: out + "/still.mp4", width: 1600, height: 900)
        while night.clock < at * 60, !night.done { night.advance(0.5) }
        for _ in 0..<60 { night.advance(1.0 / 30); night.film(1.0 / 30) }
        let crown = world.gate(1)!, o = world.outward(gate: 1)
        func eye(_ x: Double, _ z: Double, _ up: Double) -> SIMD3<Double> { SIMD3(x, world.ground(x, z) + up, z) }
        var views: [(String, GreyCamera)] = [
            ("above", GreyCamera(eye: SIMD3(-60, 95, 120), focus: SIMD3(0, 10, -20))),
            ("crown", GreyCamera(eye: eye(crown.at[0] + o.x * 25 + 8, crown.at[1] + o.y * 25, 1.7), focus: SIMD3(crown.at[0], crown.sill + 2.6, crown.at[1]))),
            ("ward", GreyCamera(eye: eye(9, -30, 1.7), focus: SIMD3(crown.at[0], crown.sill + 2.6, crown.at[1]))),
            ("director", night.camera),
        ]
        for (i, f) in night.stage.figures.filter(\.shown).enumerated() where i % 5 == 0 { let p = world.world(f.x, f.z); views.append(("company-\(f.id)", night.witness(SIMD2(p.x, p.z), far: 11, up: 2.2))) }
        for (name, c) in views { if let b = film.still(night, c, words: "\(GreyNight.watch(night.clock))  \(name)"), let p = film.picture(b) { GreyFilm.save(p, "\(out)/\(name).png") } }
        film.close()
        try? FileManager.default.removeItem(atPath: out + "/still.mp4")
        night.finish()
        try night.report().write(toFile: out + "/log.txt", atomically: true, encoding: .utf8)
        print("stills in", out)
    }
}

final class GreyView: NSView {
    let night: GreyNight
    private let painter: GreyPainter
    private let sheet = CAMetalLayer()
    private let flight = Flight()
    private var pose = CameraPose(x: 0, z: -10, rise: 12, angle: 0.3, pitch: 0.5, distance: 130)
    private var last = CACurrentMediaTime()
    private var touched = -100.0
    var speed = 1.0
    var paused = false

    init(_ night: GreyNight, _ painter: GreyPainter, frame: NSRect) {
        (self.night, self.painter) = (night, painter)
        super.init(frame: frame)
        sheet.device = painter.device
        sheet.pixelFormat = .bgra8Unorm_srgb
        sheet.framebufferOnly = false
        layer = sheet
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }

    func step() {
        let now = CACurrentMediaTime(), dt = min(0.1, now - last)
        last = now
        if flight.active { touched = now; pose = flight.update(pose, dt: dt) { [night] x, z in night.world.under(x, z) } }
        if !paused, !night.done { night.advance(dt * speed) }
        night.film(dt)
        let own = now - touched < 20
        if !own { pose = night.pose }
        guard window?.occlusionState.contains(.visible) == true else { return }
        let scale = min(1.5, window?.backingScaleFactor ?? 1)
        sheet.contentsScale = scale
        sheet.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        guard let drawable = sheet.nextDrawable(), let commands = painter.queue.makeCommandBuffer() else { return }
        painter.paint(night, own ? night.through(pose) : night.camera, to: drawable.texture, commands: commands)
        commands.present(drawable)
        commands.commit()
        window?.title = "Grey night  \(GreyNight.watch(night.clock))  watch \(night.stage.watch)  \(Int(speed))x\(paused ? "  paused" : "")\(night.done ? "  over" : "")"
    }

    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) { return super.keyDown(with: e) }
        switch e.charactersIgnoringModifiers {
        case " ": paused.toggle()
        case "]": speed = min(16, speed * 2)
        case "[": speed = max(1, speed / 2)
        default: if !flight.press(e.keyCode) { super.keyDown(with: e) }
        }
    }

    override func keyUp(with e: NSEvent) { _ = flight.release(e.keyCode) }

    override func rightMouseDragged(with e: NSEvent) {
        touched = CACurrentMediaTime()
        pose = flight.look(pose, dx: Double(e.deltaX), dy: Double(e.deltaY))
    }

    override func scrollWheel(with e: NSEvent) {
        touched = CACurrentMediaTime()
        pose.distance = min(600, max(3, pose.distance * exp(-Double(e.scrollingDeltaY) * 0.01)))
    }
}

final class GreyApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var view: GreyView?
    private var timer: Timer?

    static func run() -> Never {
        do {
            if CommandLine.arguments.contains(where: { $0.hasPrefix("--night=") }) { try GreyRun.night(); exit(0) }
            if CommandLine.arguments.contains("--stills") { try GreyRun.stills(); exit(0) }
        } catch {
            print("failed:", error)
            exit(1)
        }
        let app = NSApplication.shared, own = GreyApp()
        app.setActivationPolicy(.regular)
        app.delegate = own
        withExtendedLifetime(own) { app.run() }
        exit(0)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        do {
            guard let folder = GreyWorld.newest() else { throw GreyFault("no round in Build/Form with world.vmsh and plan.json") }
            let world = try GreyWorld(folder), night = GreyNight(world: world, seed: GreyRun.value("seed").flatMap(UInt64.init) ?? UInt64.random(in: 1...9999), seat: GreyRun.value("seat").flatMap(GreyNight.Seat.init) ?? .watch)
            let rect = NSRect(x: 0, y: 0, width: 1120, height: 630), view = GreyView(night, try GreyPainter(world), frame: rect)
            view.speed = GreyRun.value("speed").flatMap(Double.init) ?? 1
            let window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.center()
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(view)
            (self.window, self.view) = (window, view)
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak view] _ in view?.step() }
        } catch {
            print("failed:", error)
            exit(1)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <simd/simd.h>
#import <algorithm>
#import <vector>

static NSString *source = @R"(
#include <metal_stdlib>
using namespace metal;
struct Wide { packed_float3 p; uchar4 n; uchar4 k; };
struct Extra { uchar4 n; uchar4 k; };
struct Frame { float4x4 m; uint side; uint cells; float lift; float pad; };
struct Out { float4 at [[position]]; half3 n; half3 k; float2 uv; };
vertex Out wide(uint i [[vertex_id]], uint t [[instance_id]], const device Wide *v [[buffer(0)]], constant Frame &f [[buffer(2)]]) {
  Out o; float3 p = float3(v[i].p); p.xy += float2(t % f.side, t / f.side); o.at = f.m * float4(p, 1); o.n = half3(half4(v[i].n) / 127 - 1).xyz; o.k = half3(half4(v[i].k).xyz) / 255; o.uv = p.xy; return o; }
vertex Out split(uint i [[vertex_id]], uint t [[instance_id]], const device ushort4 *v [[buffer(0)]], const device Extra *e [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
  Out o; float3 p = float3(v[i].xyz) / 65535.0; p.xy += float2(t % f.side, t / f.side); o.at = f.m * float4(p, 1); o.n = half3(half4(e[i].n) / 127 - 1).xyz; o.k = half3(half4(e[i].k).xyz) / 255; o.uv = p.xy; return o; }
struct Thin { float4 at [[position]]; };
vertex Thin wideDepth(uint i [[vertex_id]], uint t [[instance_id]], const device Wide *v [[buffer(0)]], constant Frame &f [[buffer(2)]]) {
  Thin o; float3 p = float3(v[i].p); p.xy += float2(t % f.side, t / f.side); o.at = f.m * float4(p, 1); return o; }
vertex Thin splitDepth(uint i [[vertex_id]], uint t [[instance_id]], const device ushort4 *v [[buffer(0)]], constant Frame &f [[buffer(2)]]) {
  Thin o; float3 p = float3(v[i].xyz) / 65535.0; p.xy += float2(t % f.side, t / f.side); o.at = f.m * float4(p, 1); return o; }
fragment half4 plain(Out in [[stage_in]]) { half3 n = normalize(in.n); return half4(in.k * (0.2h + 0.8h * saturate(n.z)), 1); }
static half4 work(Out in) { float a = 0; float2 q = in.uv * 91; for (int i = 0; i < 12; i++) { a += fract(sin(dot(q, float2(127.1, 311.7))) * 43758.5); q = q * 1.7 + a; } return half4(half3(a / 12), 1); }
fragment half4 costly(Out in [[stage_in]]) { return work(in); }
fragment half4 costlyCut(Out in [[stage_in]]) { half4 c = work(in); if (c.r < -1) discard_fragment(); return c; }
struct Full { float4 at [[position]]; float2 uv; };
vertex Full cover(uint i [[vertex_id]]) { Full o; o.uv = float2((i << 1) & 2, i & 2); o.at = float4(o.uv * 2 - 1, 0.5, 1); return o; }
)";
struct __attribute__((packed)) Wide { float p[3]; uint8_t n[4], k[4]; };
struct Extra { uint8_t n[4], k[4]; };
struct Frame { simd_float4x4 m; uint32_t side, cells; float lift, pad; };

int main() { @autoreleasepool {
  id<MTLDevice> d = MTLCreateSystemDefaultDevice();
  NSError *e = nil;
  id<MTLLibrary> l = [d newLibraryWithSource:source options:nil error:&e];
  if (!l) { NSLog(@"%@", e); return 1; }
  id<MTLCommandQueue> q = [d newCommandQueue];
  const int W = 2842, H = 1727, S = 2048;
  auto target = [&](MTLPixelFormat f, int w, int h, MTLStorageMode m) {
    MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:f width:w height:h mipmapped:NO];
    t.usage = MTLTextureUsageRenderTarget; t.storageMode = m; return [d newTextureWithDescriptor:t]; };
  id<MTLTexture> colour = target(MTLPixelFormatRGBA16Float, W, H, MTLStorageModePrivate), depth = target(MTLPixelFormatDepth32Float, W, H, MTLStorageModeMemoryless), shade = target(MTLPixelFormatDepth32Float, S, S, MTLStorageModePrivate);
  auto pipe = [&](NSString *v, NSString *f) {
    MTLRenderPipelineDescriptor *p = [MTLRenderPipelineDescriptor new];
    p.vertexFunction = [l newFunctionWithName:v]; p.fragmentFunction = f ? [l newFunctionWithName:f] : nil;
    if (f) p.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA16Float;
    p.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
    NSError *x = nil; id<MTLRenderPipelineState> r = [d newRenderPipelineStateWithDescriptor:p error:&x]; if (!r) NSLog(@"%@", x); return r; };
  MTLDepthStencilDescriptor *zd = [MTLDepthStencilDescriptor new]; zd.depthCompareFunction = MTLCompareFunctionLess; zd.depthWriteEnabled = YES;
  id<MTLDepthStencilState> z = [d newDepthStencilStateWithDescriptor:zd];
  const int cells = 176, n = cells + 1;
  std::vector<Wide> a(n * n); std::vector<simd_ushort4> b(n * n); std::vector<Extra> x(n * n);
  for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) {
    int at = j * n + i; float u = float(i) / cells, v = float(j) / cells, h = 0.5f + 0.2f * sinf(i * 0.7f) * cosf(j * 0.9f);
    a[at] = {{u, v, h}, {127, 127, 254, 0}, {90, 90, 90, 0}};
    b[at] = simd_make_ushort4(u * 65535, v * 65535, h * 65535, 0); x[at] = {{127, 127, 254, 0}, {90, 90, 90, 0}};
  }
  std::vector<uint32_t> i32;
  for (int s = 0; s < cells; s += 8) for (int j = 0; j < cells; j++) for (int i = s; i < std::min(cells, s + 8); i++) {
    uint32_t p = j * n + i; uint32_t k[6] = {p, p + 1, p + n, p + 1, p + n + 1, p + n}; i32.insert(i32.end(), k, k + 6); }
  std::vector<uint16_t> i16(i32.begin(), i32.end());
  auto make = [&](const void *p, size_t s) { return [d newBufferWithBytes:p length:s options:MTLResourceStorageModeShared]; };
  id<MTLBuffer> wide = make(a.data(), a.size() * sizeof(Wide)), pos = make(b.data(), b.size() * 8), extra = make(x.data(), x.size() * 8), long32 = make(i32.data(), i32.size() * 4), short16 = make(i16.data(), i16.size() * 2);
  auto time = [&](MTLRenderPassDescriptor *(^pass)(void), void (^draw)(id<MTLRenderCommandEncoder>)) {
    std::vector<double> t;
    double total = 0;
    while (total < 0.5) {
      id<MTLCommandBuffer> c = [q commandBuffer];
      id<MTLRenderCommandEncoder> r = [c renderCommandEncoderWithDescriptor:pass()];
      [r setDepthStencilState:z]; draw(r); [r endEncoding]; [c commit]; [c waitUntilCompleted];
      double s = (c.GPUEndTime - c.GPUStartTime) * 1e3; t.push_back(s); total += MAX(s, 0.2) / 1e3;
    }
    std::sort(t.begin(), t.end()); return t[t.size() / 5]; };
  MTLRenderPassDescriptor *(^scene)(void) = ^{ MTLRenderPassDescriptor *p = [MTLRenderPassDescriptor renderPassDescriptor];
    p.colorAttachments[0].texture = colour; p.colorAttachments[0].loadAction = MTLLoadActionClear; p.colorAttachments[0].storeAction = MTLStoreActionStore;
    p.depthAttachment.texture = depth; p.depthAttachment.loadAction = MTLLoadActionClear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = MTLStoreActionDontCare; return p; };
  MTLRenderPassDescriptor *(^shadow)(void) = ^{ MTLRenderPassDescriptor *p = [MTLRenderPassDescriptor renderPassDescriptor];
    p.depthAttachment.texture = shade; p.depthAttachment.loadAction = MTLLoadActionClear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = MTLStoreActionStore; return p; };
  double empty = time(scene, ^(id<MTLRenderCommandEncoder>) {}), none = time(shadow, ^(id<MTLRenderCommandEncoder>) {});
  printf("empty scene pass %.2f ms, empty shadow pass %.2f ms\n%-10s %8s %8s | %-28s %8s %8s\n", empty, none, "Mtri", "px each", "", "layout", "ms", "Mtri/ms");
  struct Kind { const char *name; bool narrow, small, shadow; };
  Kind kinds[] = {{"20B, 32-bit index", false, false, false}, {"20B, 16-bit index", false, true, false}, {"8+8B, 16-bit index", true, true, false},
    {"shadow 20B, 32-bit", false, false, true}, {"shadow 8B, 16-bit", true, true, true}};
  for (int side : {2, 4, 6, 9, 13}) for (Kind k : kinds) {
    id<MTLRenderPipelineState> p = k.shadow ? pipe(k.narrow ? @"splitDepth" : @"wideDepth", nil) : pipe(k.narrow ? @"split" : @"wide", @"plain");
    Frame f; f.side = side; f.cells = cells; f.lift = 0; f.pad = 0;
    f.m = simd_matrix(simd_make_float4(2.0f / side, 0, 0, 0), simd_make_float4(0, 2.0f / side, 0, 0), simd_make_float4(0, 0, 1, 0), simd_make_float4(-1, -1, 0, 1));
    double tri = double(side * side) * cells * cells * 2 / 1e6;
    double t = time(k.shadow ? shadow : scene, ^(id<MTLRenderCommandEncoder> r) {
      [r setRenderPipelineState:p]; [r setVertexBuffer:k.narrow ? pos : wide offset:0 atIndex:0]; [r setVertexBuffer:extra offset:0 atIndex:1]; [r setVertexBytes:&f length:sizeof f atIndex:2];
      [r drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:i32.size() indexType:k.small ? MTLIndexTypeUInt16 : MTLIndexTypeUInt32 indexBuffer:k.small ? short16 : long32 indexBufferOffset:0 instanceCount:side * side]; });
    double base = k.shadow ? none : empty;
    printf("%-10.2f %8.1f | %-28s %8.2f %8.2f\n", tri, (k.shadow ? double(S) * S : double(W) * H) / 1e6 / tri, k.name, t, tri / MAX(0.01, t - base));
  }
  printf("small copies, half covering the picture\n%-8s %6s %-10s %8s %8s\n", "copies", "tri", "drawn", "gpu ms", "cpu ms");
  for (int count : {3000, 8000}) for (int triangles : {308, 80, 20}) for (int how : {0, 1, 2}) {
    int m = triangles == 308 ? 14 : triangles == 80 ? 8 : 5, k = triangles == 308 ? 11 : triangles == 80 ? 5 : 2, side = int(ceil(sqrt(double(count))));
    std::vector<Wide> v; std::vector<uint16_t> o; std::vector<Wide> many; std::vector<uint32_t> order;
    for (int j = 0; j <= k; j++) for (int i = 0; i <= m; i++) { float t = float(i) / m * 2 * M_PI, y = float(j) / k;
      v.push_back({{0.5f + 0.35f * cosf(t), 0.1f + 0.8f * y, 0.5f + 0.35f * sinf(t)}, {uint8_t(127 + 120 * cosf(t)), 127, uint8_t(127 + 120 * sinf(t)), 0}, {140, 120, 90, 0}}); }
    for (int j = 0; j < k; j++) for (int i = 0; i < m; i++) { uint16_t p = j * (m + 1) + i, r = p + m + 1; uint16_t six[6] = {p, uint16_t(p + 1), r, uint16_t(p + 1), uint16_t(r + 1), r}; o.insert(o.end(), six, six + 6); }
    if (how == 2) for (int c = 0; c < count; c++) { uint32_t first = many.size();
      for (Wide w : v) { w.p[0] += c % side; w.p[1] += c / side; many.push_back(w); }
      for (uint16_t i : o) order.push_back(first + i); }
    id<MTLBuffer> one = make(v.data(), v.size() * sizeof(Wide)), list = make(o.data(), o.size() * 2), all = how == 2 ? make(many.data(), many.size() * sizeof(Wide)) : nil, long4 = how == 2 ? make(order.data(), order.size() * 4) : nil;
    id<MTLRenderPipelineState> p = pipe(@"wide", @"plain");
    __block Frame f; f.side = how == 2 ? 1 : side; f.cells = 0; f.lift = 0; f.pad = 0;
    f.m = simd_matrix(simd_make_float4(2.0f / side, 0, 0, 0), simd_make_float4(0, 2.0f / side, 0, 0), simd_make_float4(0, 0, 0.5f, 0), simd_make_float4(-1, -1, 0.2f, 1));
    __block std::vector<double> cpu;
    size_t indices = o.size(), total = order.size();
    double t = time(scene, ^(id<MTLRenderCommandEncoder> r) {
      double from = CACurrentMediaTime();
      [r setRenderPipelineState:p]; [r setVertexBuffer:how == 2 ? all : one offset:0 atIndex:0]; [r setVertexBytes:&f length:sizeof f atIndex:2];
      if (how == 0) for (int c = 0; c < count; c++) { [r setVertexBytes:&f length:sizeof f atIndex:2]; [r drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:indices indexType:MTLIndexTypeUInt16 indexBuffer:list indexBufferOffset:0 instanceCount:1 baseVertex:0 baseInstance:c]; }
      if (how == 1) [r drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:indices indexType:MTLIndexTypeUInt16 indexBuffer:list indexBufferOffset:0 instanceCount:count];
      if (how == 2) [r drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:total indexType:MTLIndexTypeUInt32 indexBuffer:long4 indexBufferOffset:0];
      cpu.push_back((CACurrentMediaTime() - from) * 1e3); });
    std::sort(cpu.begin(), cpu.end());
    printf("%-8d %6d %-10s %8.2f %8.2f\n", count, triangles, how == 0 ? "each" : how == 1 ? "instanced" : "merged", t, cpu[cpu.size() / 2]);
  }
  for (bool cut : {false, true}) for (int layers : {1, 4}) {
    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
    id<MTLRenderPipelineState> p = pipe(@"wide", cut ? @"costlyCut" : @"costly");
    double t = time(scene, ^(id<MTLRenderCommandEncoder> r) {
      [r setRenderPipelineState:p]; [r setVertexBuffer:wide offset:0 atIndex:0];
      for (int i = 0; i < layers; i++) { Frame f; f.side = 1; f.cells = cells; f.lift = 0; f.pad = 0;
        f.m = simd_matrix(simd_make_float4(2, 0, 0, 0), simd_make_float4(0, 2, 0, 0), simd_make_float4(0, 0, 0.05f, 0), simd_make_float4(-1, -1, 0.8f - 0.2f * i, 1));
        [r setVertexBytes:&f length:sizeof f atIndex:2];
        [r drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:i32.size() indexType:MTLIndexTypeUInt32 indexBuffer:long32 indexBufferOffset:0]; } });
    printf("costly pixels, %d layers drawn back to front, %s: %.2f ms\n", layers, cut ? "with discard" : "opaque", t);
  }
} }

static NSString *popSource = @R"(
#include <metal_stdlib>
using namespace metal;
struct Rule { float4x4 back, forth; float2 size, now, before; float near, far; uint columns, flipped; };
static float line(float d, constant Rule &r) { d = r.flipped ? 1 - d : d; return r.near * r.far / max(1e-6, r.far - d * (r.far - r.near)); }
kernel void popTake(texture2d<float, access::read> shown [[texture(0)]], depth2d<float, access::read> depth [[texture(1)]],
  texture2d<float, access::write> tone [[texture(2)]], texture2d<float, access::write> place [[texture(3)]], constant Rule &r [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
  tone.write(float4(sqrt(saturate(shown.read(p).rgb)), 1), p); place.write(line(depth.read(p), r), p);
}
kernel void popTakeMany(texture2d<float, access::read> shown [[texture(0)]], depth2d_ms<float, access::read> depth [[texture(1)]],
  texture2d<float, access::write> tone [[texture(2)]], texture2d<float, access::write> place [[texture(3)]], constant Rule &r [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
  tone.write(float4(sqrt(saturate(shown.read(p).rgb)), 1), p); place.write(line(depth.read(p, 0), r), p);
}
constexpr sampler soft(coord::pixel, filter::linear, address::clamp_to_edge);
static uint follow(texture2d<float> toneA, texture2d<float> placeA, texture2d<float> toneB, texture2d<float> placeB, float4x4 move, float2 sA, float2 sB, constant Rule &r, uint2 p, thread float &left) {
  float z = placeA.read(p).r;
  float2 n = (float2(p) + 0.5) / r.size * 2 - 1; n.y = -n.y;
  float3 w = (move * float4(n / sA * z, -z, 1)).xyz;
  float want = -w.z;
  if (want < r.near) return 0;
  float2 q = w.xy * sB / want; q.y = -q.y;
  float2 at = (q * 0.5 + 0.5) * r.size;
  if (any(at < 2) || any(at > r.size - 2)) return 0;
  float low = 1e9; bool match = false;
  int2 c = int2(at);
  for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
    float b = placeB.read(uint2(c + int2(i, j))).r;
    low = min(low, b); match = match || abs(b - want) < 0.01 * want;
  }
  if (!match) return low > want ? 2 : 0;
  float3 a = toneA.read(p).rgb, down = float3(9), up = float3(-9);
  for (float2 o : {float2(0), float2(0.5, 0), float2(-0.5, 0), float2(0, 0.5), float2(0, -0.5)}) { float3 t = toneB.sample(soft, at + o).rgb; down = min(down, t); up = max(up, t); }
  float3 d = max(max(down - a, a - up), 0);
  left = max(d.x, max(d.y, d.z));
  return 1;
}
kernel void popCompare(texture2d<float> toneA [[texture(0)]], texture2d<float> placeA [[texture(1)]], texture2d<float> toneB [[texture(2)]], texture2d<float> placeB [[texture(3)]],
  texture2d<float, access::write> mask [[texture(4)]], device atomic_uint *sum [[buffer(1)]], constant Rule &r [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
  float left = 0, unused = 0;
  uint came = follow(toneA, placeA, toneB, placeB, r.back, r.now, r.before, r, p, left);
  uint went = follow(toneB, placeB, toneA, placeA, r.forth, r.before, r.now, r, p, unused);
  if (came == 1 && left > 0) atomic_fetch_add_explicit(&sum[(p.y / 16) * r.columns + p.x / 16], uint(left * 4096), memory_order_relaxed);
  mask.write(float4(came == 2, went == 2, 0, 0), p);
}
kernel void popCount(texture2d<float, access::read> mask [[texture(4)]], device atomic_uint *lost [[buffer(2)]], constant Rule &r [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
  float2 here = mask.read(p).rg, near = 0;
  if (here.x + here.y == 0) return;
  for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) near += mask.read(uint2(clamp(int2(p) + int2(i, j), int2(0), int2(r.size) - 1))).rg;
  if ((here.x > 0 && near.x >= 3) || (here.y > 0 && near.y >= 3)) atomic_fetch_add_explicit(&lost[(p.y / 16) * r.columns + p.x / 16], 1, memory_order_relaxed);
}
)";
struct PopRule { simd_float4x4 back, forth; simd_float2 size, now, before; float near, far; uint32_t columns, flipped; };
struct PopEye { simd_double4x4 world; simd_float2 scale; float near = 0, far = 0; bool flipped = false; };
struct Pops {
  id<MTLComputePipelineState> take, takeMany, compare, count;
  id<MTLTexture> tone[2], place[2], mask;
  PopEye eye;
  int turn = 0, pictures = 0;
  bool first = true;
  FILE *file = nullptr;
};
static Pops pops;
static std::atomic<bool> popping{false};
static bool popStart(NSString *path) {
  if (!pops.compare) {
    NSError *e = nil;
    id<MTLLibrary> l = [gpu newLibraryWithSource:popSource options:nil error:&e];
    id<MTLComputePipelineState> (^make)(NSString *) = ^(NSString *n) { NSError *f = nil; id<MTLComputePipelineState> p = l ? [gpu newComputePipelineStateWithFunction:[l newFunctionWithName:n] error:&f] : nil; if (!p) fprintf(stderr, "probe: %s\n", (f ?: e).description.UTF8String); return p; };
    pops.take = make(@"popTake"); pops.takeMany = make(@"popTakeMany"); pops.compare = make(@"popCompare"); pops.count = make(@"popCount");
    if (!pops.take || !pops.takeMany || !pops.compare || !pops.count) return false;
  }
  if (pops.file) fclose(pops.file);
  pops.file = fopen(path.UTF8String, "wb");
  pops.first = true; pops.pictures = 0;
  return pops.file != nullptr;
}
static PopEye popEye(MTLRenderPassDescriptor *d) {
  PopEye e;
  SCNNode *n = view.pointOfView.presentationNode;
  SCNMatrix4 m = n.worldTransform;
  e.world = {simd_make_double4(m.m11, m.m12, m.m13, m.m14), simd_make_double4(m.m21, m.m22, m.m23, m.m24), simd_make_double4(m.m31, m.m32, m.m33, m.m34), simd_make_double4(m.m41, m.m42, m.m43, m.m44)};
  SCNMatrix4 p = [n.camera projectionTransformWithViewportSize:CGSizeMake(d.depthAttachment.texture.width, d.depthAttachment.texture.height)];
  e.scale = simd_make_float2(p.m11, p.m22);
  e.near = n.camera.zNear; e.far = n.camera.zFar; e.flipped = d.depthAttachment.clearDepth < 0.5;
  return e;
}
static bool popLook(id<MTLCommandBuffer> b, id<MTLTexture> shown, id<MTLTexture> depth, PopEye eye, int step, bool still) {
  if (!shown || !depth || depth.width != shown.width || depth.height != shown.height || !(depth.usage & MTLTextureUsageShaderRead)) { fprintf(stderr, "probe: no depth to compare, %p %p usage %lu\n", shown, depth, (unsigned long)depth.usage); return true; }
  NSUInteger w = shown.width, h = shown.height;
  if (!pops.mask || pops.mask.width != w || pops.mask.height != h) {
    id<MTLTexture> (^make)(MTLPixelFormat) = ^(MTLPixelFormat f) {
      MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:f width:w height:h mipmapped:NO];
      d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite; d.storageMode = MTLStorageModePrivate; return [gpu newTextureWithDescriptor:d]; };
    for (int i = 0; i < 2; i++) { pops.tone[i] = make(MTLPixelFormatRGBA16Float); pops.place[i] = make(MTLPixelFormatR32Float); }
    pops.mask = make(MTLPixelFormatRG8Unorm); pops.first = true;
  }
  int columns = int((w + 15) / 16), blocks = columns * int((h + 15) / 16), a = pops.turn, z = 1 - a;
  bool first = pops.first;
  simd_double4x4 back = simd_mul(simd_inverse(first ? eye.world : pops.eye.world), eye.world);
  bool same = !first && simd_equal(eye.world, pops.eye.world) && simd_equal(eye.scale, pops.eye.scale);
  if (same && !still) return false;
  auto single = [](simd_double4x4 m) { return simd_matrix(simd_float(m.columns[0]), simd_float(m.columns[1]), simd_float(m.columns[2]), simd_float(m.columns[3])); };
  PopRule r = {single(back), single(simd_inverse(back)), simd_make_float2(w, h), eye.scale, first ? eye.scale : pops.eye.scale, eye.near, eye.far, uint32_t(columns), eye.flipped};
  id<MTLBuffer> sum = [gpu newBufferWithLength:blocks * 4 options:MTLResourceStorageModeShared], lost = [gpu newBufferWithLength:blocks * 4 options:MTLResourceStorageModeShared];
  MTLSize all = MTLSizeMake(w, h, 1), group = MTLSizeMake(16, 16, 1);
  id<MTLComputeCommandEncoder> c = [b computeCommandEncoder];
  [c setBytes:&r length:sizeof r atIndex:0]; [c setBuffer:sum offset:0 atIndex:1]; [c setBuffer:lost offset:0 atIndex:2];
  [c setComputePipelineState:depth.sampleCount > 1 ? pops.takeMany : pops.take];
  [c setTexture:shown atIndex:0]; [c setTexture:depth atIndex:1]; [c setTexture:pops.tone[a] atIndex:2]; [c setTexture:pops.place[a] atIndex:3];
  [c dispatchThreads:all threadsPerThreadgroup:group];
  if (!first) {
    [c setComputePipelineState:pops.compare];
    [c setTexture:pops.tone[a] atIndex:0]; [c setTexture:pops.place[a] atIndex:1]; [c setTexture:pops.tone[z] atIndex:2]; [c setTexture:pops.place[z] atIndex:3]; [c setTexture:pops.mask atIndex:4];
    [c dispatchThreads:all threadsPerThreadgroup:group];
    [c setComputePipelineState:pops.count];
    [c dispatchThreads:all threadsPerThreadgroup:group];
  }
  [c endEncoding];
  pops.eye = eye; pops.turn = z; pops.first = false;
  if (first) return true;
  FILE *f = pops.file;
  [b addCompletedHandler:^(id<MTLCommandBuffer>) {
    const uint32_t *l = (const uint32_t *)sum.contents, *g = (const uint32_t *)lost.contents;
    std::vector<uint16_t> row(blocks * 2 + 4);
    row[0] = uint16_t(step); row[1] = still; row[2] = uint16_t(columns); row[3] = uint16_t(blocks / columns);
    for (int i = 0; i < blocks; i++) { row[4 + i] = uint16_t(std::min(65535u, l[i] / 4)); row[4 + blocks + i] = uint16_t(g[i]); }
    std::lock_guard<std::mutex> hold(gate);
    if (f == pops.file) { fwrite(row.data(), 2, row.size(), f); pops.pictures++; }
  }];
  return true;
}

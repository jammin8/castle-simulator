#import <Cocoa/Cocoa.h>
#import <SceneKit/SceneKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <mach-o/getsect.h>
#import <mach/mach.h>
#import <mach/mach_time.h>
#import <execinfo.h>
#import <dlfcn.h>
#import <pthread.h>
#import <IOKit/IOKitLib.h>
#import <algorithm>
#import <array>
#import <atomic>
#import <mutex>
#import <map>
#import <vector>
#import <string>
#import <unordered_map>

extern "C" void arc4random_buf(void *, size_t);

struct Pass {
  int kind = 0;
  std::string label;
  std::string target;
  int width = 0, height = 0, samples = 1;
  int draws = 0, dispatches = 0;
  long vertices = 0, triangles = 0, instances = 0;
  int slot = -1;
  uint64_t t[4] = {0, 0, 0, 0};
};
struct Buffer {
  std::vector<Pass> passes;
  id<MTLCounterSampleBuffer> samples = nil;
  int used = 0;
  bool present = false;
  id<MTLTexture> shown = nil, depth = nil;
  struct PopEye *eye = nullptr;
  double created = 0, committed = 0, start = 0, end = 0;
  int step = -1;
  long order = 0;
  std::string label;
};
struct Busy { double at, took; int step; bool tick; };

static std::mutex gate;
static std::vector<Buffer *> finished;
static std::vector<Busy> busy;
static std::vector<double> presents;
static std::vector<Busy> waits;
static std::vector<double> stalls, ages;
static __weak CAMetalLayer *glass;
static double usedAt;
static double used() {
  struct timespec t; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t);
  return t.tv_sec + t.tv_nsec * 1e-9;
}
static std::atomic<int> step{-1};
static std::atomic<long> orders{0};
static std::vector<id<MTLCounterSampleBuffer>> pool;
static id<MTLCounterSet> clockSet;
static id<MTLDevice> gpu;
static bool stamps = true, counting = true, taken = false, noted = false, idle = false;
static std::atomic<double> lastBuild{0};
static std::atomic<int> building{0}, shownCount{0};
static const int slots = 512;
static char bufferKey, passKey, shownKey;
static NSHashTable *textures, *buffers;
static double secondsPerTick;

struct Shares { double own = 0, others = 0, desk = 0; };
static Shares chipTime() {
  Shares out;
  io_iterator_t found = 0;
  if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &found) != KERN_SUCCESS) return out;
  NSString *me = [NSString stringWithFormat:@"pid %d,", getpid()];
  for (io_object_t chip; (chip = IOIteratorNext(found)); IOObjectRelease(chip)) {
    io_iterator_t clients = 0;
    if (IORegistryEntryGetChildIterator(chip, kIOServicePlane, &clients) != KERN_SUCCESS) continue;
    for (io_object_t c; (c = IOIteratorNext(clients)); IOObjectRelease(c)) {
      NSString *who = CFBridgingRelease(IORegistryEntryCreateCFProperty(c, CFSTR("IOUserClientCreator"), kCFAllocatorDefault, 0));
      NSArray *use = CFBridgingRelease(IORegistryEntryCreateCFProperty(c, CFSTR("AppUsage"), kCFAllocatorDefault, 0));
      if (![who isKindOfClass:NSString.class] || ![use isKindOfClass:NSArray.class]) continue;
      double t = 0;
      for (NSDictionary *d in use) if ([d isKindOfClass:NSDictionary.class]) t += [d[@"accumulatedGPUTime"] doubleValue] / 1e9;
      ([who hasPrefix:me] ? out.own : [who hasSuffix:@"WindowServer"] ? out.desk : out.others) += t;
    }
    IOObjectRelease(clients);
  }
  IOObjectRelease(found);
  return out;
}
static double now() { return mach_absolute_time() * secondsPerTick; }

static uint64_t mixer(uint64_t x) {
  x += 0x9e3779b97f4a7c15ull;
  x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ull;
  x = (x ^ (x >> 27)) * 0x94d049bb133111ebull;
  return x ^ (x >> 31);
}
static uint64_t seedBase = 7;
static const mach_header_64 *mainHeader;
static uintptr_t mainEnd;
static intptr_t mainSlide;
static void steady(void *out, size_t n) {
  static uintptr_t low = 0, high = 0;
  static std::mutex lock;
  static std::unordered_map<uint64_t, uint64_t> seen;
  if (!low) {
    Dl_info info;
    void *f = dlsym(RTLD_DEFAULT, "swift_stdlib_random");
    if (f && dladdr(f, &info)) { low = (uintptr_t)f; high = low + 256; }
    else low = 1;
  }
  uintptr_t from = (uintptr_t)__builtin_return_address(0);
  if (n != 8 || !mainHeader || from < low || from > high) { arc4random_buf(out, n); return; }
  void *frames[10];
  int got = backtrace(frames, 10);
  uint64_t site = seedBase;
  for (int i = 1; i < got; i++) {
    uintptr_t p = (uintptr_t)frames[i];
    if (p >= (uintptr_t)mainHeader && p < mainEnd) site = mixer(site ^ (p - (uintptr_t)mainHeader));
  }
  std::lock_guard<std::mutex> hold(lock);
  uint64_t value = mixer(site + 0x632be59bd9b4e019ull * seen[site]++);
  memcpy(out, &value, 8);
}
__attribute__((used, section("__DATA,__interpose"))) static struct { const void *a, *b; } swaps[] = {
  {(const void *)steady, (const void *)arc4random_buf}};

static IMP swap(Class c, SEL s, IMP next) {
  Method m = class_getInstanceMethod(c, s);
  if (!m) return nil;
  IMP old = method_getImplementation(m);
  if (!class_addMethod(c, s, next, method_getTypeEncoding(m))) {
    Method own = class_getInstanceMethod(c, s);
    old = method_setImplementation(own, next);
  }
  return old;
}

static Buffer *record(id b) {
  NSValue *v = objc_getAssociatedObject(b, &bufferKey);
  if (v) return (Buffer *)v.pointerValue;
  Buffer *r = new Buffer;
  r->created = now();
  r->order = orders++;
  objc_setAssociatedObject(b, &bufferKey, [NSValue valueWithPointer:r], OBJC_ASSOCIATION_RETAIN);
  if (stamps) {
    std::lock_guard<std::mutex> hold(gate);
    if (!pool.empty()) { r->samples = pool.back(); pool.pop_back(); }
  }
  return r;
}
struct Ref { Buffer *b; int i; };
static thread_local void *lastEncoder;
static thread_local Ref lastRef;
static Pass *current(id e) {
  if ((__bridge void *)e == lastEncoder) return &lastRef.b->passes[lastRef.i];
  NSValue *v = objc_getAssociatedObject(e, &passKey);
  if (!v) return nullptr;
  Ref r; [v getValue:&r];
  lastEncoder = (__bridge void *)e; lastRef = r;
  return &r.b->passes[r.i];
}
static void bind(id e, Buffer *b, int i) {
  Ref r{b, i};
  objc_setAssociatedObject(e, &passKey, [NSValue valueWithBytes:&r objCType:@encode(Ref)], OBJC_ASSOCIATION_RETAIN);
  lastEncoder = (__bridge void *)e; lastRef = r;
}

static NSString *formatName(MTLPixelFormat f) {
  switch (f) {
    case MTLPixelFormatBGRA8Unorm: return @"bgra8";
    case MTLPixelFormatBGRA8Unorm_sRGB: return @"bgra8s";
    case MTLPixelFormatRGBA8Unorm: return @"rgba8";
    case MTLPixelFormatRGBA8Unorm_sRGB: return @"rgba8s";
    case MTLPixelFormatRGBA16Float: return @"rgba16f";
    case MTLPixelFormatRG11B10Float: return @"rg11b10f";
    case MTLPixelFormatBGR10A2Unorm: return @"bgr10a2";
    case MTLPixelFormatBGR10_XR: return @"bgr10xr";
    case MTLPixelFormatR32Float: return @"r32f";
    case MTLPixelFormatR16Float: return @"r16f";
    case MTLPixelFormatRG16Float: return @"rg16f";
    case MTLPixelFormatR8Unorm: return @"r8";
    case MTLPixelFormatDepth32Float: return @"d32";
    case MTLPixelFormatDepth16Unorm: return @"d16";
    case MTLPixelFormatDepth32Float_Stencil8: return @"d32s8";
    case MTLPixelFormatStencil8: return @"s8";
    default: return [NSString stringWithFormat:@"f%lu", (unsigned long)f];
  }
}
static NSString *describe(MTLRenderPassAttachmentDescriptor *a, const char *name) {
  if (!a.texture) return @"";
  const char *l = a.loadAction == MTLLoadActionLoad ? "load" : a.loadAction == MTLLoadActionClear ? "clear" : "none";
  const char *s = a.storeAction == MTLStoreActionStore ? "store" : a.storeAction == MTLStoreActionDontCare ? "drop"
    : a.storeAction == MTLStoreActionMultisampleResolve ? "resolve" : a.storeAction == MTLStoreActionStoreAndMultisampleResolve ? "store+resolve" : "later";
  return [NSString stringWithFormat:@"%s:%@:%s/%s%s ", name, formatName(a.texture.pixelFormat), l, s,
    a.texture.storageMode == MTLStorageModeMemoryless ? ":tile" : ""];
}

static SCNView *view;
#include "pop.inc"
typedef id (*MakeRender)(id, SEL, MTLRenderPassDescriptor *);
static MakeRender makeRender;
static id onRender(id self, SEL s, MTLRenderPassDescriptor *d) {
  if (!counting) return makeRender(self, s, d);
  Buffer *b = record(self);
  Pass p;
  p.kind = 1;
  NSMutableString *t = [NSMutableString string];
  for (int i = 0; i < 8; i++) {
    MTLRenderPassColorAttachmentDescriptor *c = d.colorAttachments[i];
    if (!c.texture) continue;
    p.width = (int)MAX(1, c.texture.width >> c.level); p.height = (int)MAX(1, c.texture.height >> c.level); p.samples = (int)c.texture.sampleCount;
    [t appendString:describe(c, "c")];
    for (id<MTLTexture> x in c.resolveTexture ? @[c.texture, c.resolveTexture] : @[c.texture])
      if (objc_getAssociatedObject(x, &shownKey)) { b->present = true; b->shown = x; objc_setAssociatedObject(x, &shownKey, nil, OBJC_ASSOCIATION_RETAIN); }
  }
  if (d.depthAttachment.texture) {
    if (!p.width) { p.width = (int)d.depthAttachment.texture.width; p.height = (int)d.depthAttachment.texture.height; p.samples = (int)d.depthAttachment.texture.sampleCount; }
    [t appendString:describe(d.depthAttachment, "z")];
    if (d.depthAttachment.slice) [t appendFormat:@"slice%lu ", (unsigned long)d.depthAttachment.slice];
  }
  if (d.stencilAttachment.texture) [t appendString:describe(d.stencilAttachment, "s")];
  p.target = t.UTF8String;
  MTLRenderPassDescriptor *use = d;
  if (b->samples && b->used + 4 <= slots) {
    use = [d copy];
    p.slot = b->used; b->used += 4;
    MTLRenderPassSampleBufferAttachmentDescriptor *a = use.sampleBufferAttachments[0];
    a.sampleBuffer = b->samples;
    a.startOfVertexSampleIndex = p.slot; a.endOfVertexSampleIndex = p.slot + 1;
    a.startOfFragmentSampleIndex = p.slot + 2; a.endOfFragmentSampleIndex = p.slot + 3;
  }
  if (popping && b->shown && d.depthAttachment.texture && d.depthAttachment.texture.width == b->shown.width) {
    if (use == d) use = [d copy];
    use.depthAttachment.storeAction = MTLStoreActionStore;
    b->depth = d.depthAttachment.texture;
    if (!b->eye) b->eye = new PopEye(popEye(d));
  }
  id e = makeRender(self, s, use);
  b->passes.push_back(p);
  if (e) bind(e, b, (int)b->passes.size() - 1);
  return e;
}
static id (*makeCompute)(id, SEL, MTLComputePassDescriptor *);
static id beginCompute(id self, MTLComputePassDescriptor *d) {
  Buffer *b = record(self);
  Pass p; p.kind = 2;
  if (b->samples && b->used + 4 <= slots) {
    p.slot = b->used; b->used += 4;
    MTLComputePassSampleBufferAttachmentDescriptor *a = d.sampleBufferAttachments[0];
    a.sampleBuffer = b->samples;
    a.startOfEncoderSampleIndex = p.slot; a.endOfEncoderSampleIndex = p.slot + 1;
  }
  id e = makeCompute(self, @selector(computeCommandEncoderWithDescriptor:), d);
  b->passes.push_back(p);
  if (e) bind(e, b, (int)b->passes.size() - 1);
  return e;
}
static id onCompute(id self, SEL s) {
  MTLComputePassDescriptor *d = [MTLComputePassDescriptor computePassDescriptor];
  return beginCompute(self, d);
}
static id onComputeType(id self, SEL s, MTLDispatchType t) {
  MTLComputePassDescriptor *d = [MTLComputePassDescriptor computePassDescriptor];
  d.dispatchType = t;
  return beginCompute(self, d);
}
static id onComputeDescriptor(id self, SEL s, MTLComputePassDescriptor *d) { return beginCompute(self, [d copy]); }
static id (*makeBlit)(id, SEL, MTLBlitPassDescriptor *);
static id beginBlit(id self, MTLBlitPassDescriptor *d) {
  Buffer *b = record(self);
  Pass p; p.kind = 3;
  if (b->samples && b->used + 4 <= slots) {
    p.slot = b->used; b->used += 4;
    MTLBlitPassSampleBufferAttachmentDescriptor *a = d.sampleBufferAttachments[0];
    a.sampleBuffer = b->samples;
    a.startOfEncoderSampleIndex = p.slot; a.endOfEncoderSampleIndex = p.slot + 1;
  }
  id e = makeBlit(self, @selector(blitCommandEncoderWithDescriptor:), d);
  b->passes.push_back(p);
  if (e) bind(e, b, (int)b->passes.size() - 1);
  return e;
}
static id onBlit(id self, SEL s) { return beginBlit(self, [MTLBlitPassDescriptor blitPassDescriptor]); }
static id onBlitDescriptor(id self, SEL s, MTLBlitPassDescriptor *d) { return beginBlit(self, [d copy]); }

static void (*oldLabel[3])(id, SEL, NSString *);
template <int N> static void onLabel(id self, SEL s, NSString *l) {
  Pass *p = current(self);
  if (p && l) p->label = l.UTF8String;
  oldLabel[N](self, s, l);
}
static void (*oldGroup)(id, SEL, NSString *);
static void onGroup(id self, SEL s, NSString *l) {
  Pass *p = current(self);
  if (p && l && p->label.empty()) p->label = l.UTF8String;
  oldGroup(self, s, l);
}
static void tally(id e, MTLPrimitiveType t, long n, long k) {
  Pass *p = current(e);
  if (!p) return;
  p->draws++;
  p->vertices += n * k;
  p->instances += k;
  p->triangles += (t == MTLPrimitiveTypeTriangle ? n / 3 : t == MTLPrimitiveTypeTriangleStrip ? MAX(0, n - 2) : 0) * k;
}
static void (*draw1)(id, SEL, MTLPrimitiveType, NSUInteger, NSUInteger);
static void onDraw1(id e, SEL s, MTLPrimitiveType t, NSUInteger a, NSUInteger n) { tally(e, t, n, 1); draw1(e, s, t, a, n); }
static void (*draw2)(id, SEL, MTLPrimitiveType, NSUInteger, NSUInteger, NSUInteger);
static void onDraw2(id e, SEL s, MTLPrimitiveType t, NSUInteger a, NSUInteger n, NSUInteger k) { tally(e, t, n, k); draw2(e, s, t, a, n, k); }
static void (*draw3)(id, SEL, MTLPrimitiveType, NSUInteger, NSUInteger, NSUInteger, NSUInteger);
static void onDraw3(id e, SEL s, MTLPrimitiveType t, NSUInteger a, NSUInteger n, NSUInteger k, NSUInteger b) { tally(e, t, n, k); draw3(e, s, t, a, n, k, b); }
static void (*draw4)(id, SEL, MTLPrimitiveType, NSUInteger, MTLIndexType, id, NSUInteger);
static void onDraw4(id e, SEL s, MTLPrimitiveType t, NSUInteger n, MTLIndexType i, id b, NSUInteger o) { tally(e, t, n, 1); draw4(e, s, t, n, i, b, o); }
static void (*draw5)(id, SEL, MTLPrimitiveType, NSUInteger, MTLIndexType, id, NSUInteger, NSUInteger);
static void onDraw5(id e, SEL s, MTLPrimitiveType t, NSUInteger n, MTLIndexType i, id b, NSUInteger o, NSUInteger k) { tally(e, t, n, k); draw5(e, s, t, n, i, b, o, k); }
static void (*draw6)(id, SEL, MTLPrimitiveType, NSUInteger, MTLIndexType, id, NSUInteger, NSUInteger, NSInteger, NSUInteger);
static void onDraw6(id e, SEL s, MTLPrimitiveType t, NSUInteger n, MTLIndexType i, id b, NSUInteger o, NSUInteger k, NSInteger v, NSUInteger c) { tally(e, t, n, k); draw6(e, s, t, n, i, b, o, k, v, c); }
static char workKey;
static std::atomic<const char *> resting{nullptr};
static thread_local std::string nowWork;
static id (*makeWork)(id, SEL, id<MTLFunction>, NSError **);
static id onWork(id self, SEL s, id<MTLFunction> f, NSError **e) {
  id made = makeWork(self, s, f, e);
  if (made && f.name) objc_setAssociatedObject(made, &workKey, f.name, OBJC_ASSOCIATION_RETAIN);
  return made;
}
static id (*makeWork2)(id, SEL, MTLComputePipelineDescriptor *, MTLPipelineOption, id *, NSError **);
static id onWork2(id self, SEL s, MTLComputePipelineDescriptor *d, MTLPipelineOption o, id *f, NSError **e) {
  id made = makeWork2(self, s, d, o, f, e);
  NSString *n = d.computeFunction.name ?: d.label;
  if (made && n) objc_setAssociatedObject(made, &workKey, n, OBJC_ASSOCIATION_RETAIN);
  return made;
}
static id (*makeWork3)(id, SEL, id<MTLFunction>, MTLPipelineOption, id *, NSError **);
static id onWork3(id self, SEL s, id<MTLFunction> d, MTLPipelineOption o, id *f, NSError **e) {
  id made = makeWork3(self, s, d, o, f, e);
  if (made && d.name) objc_setAssociatedObject(made, &workKey, d.name, OBJC_ASSOCIATION_RETAIN);
  return made;
}
static std::atomic<int> spying{0};
static bool spies(id e) { if (spying <= 0) return false; Pass *p = current(e); return !p || p->kind == 3 || p->label.rfind("Resource", 0) == 0; }
static void spyLine(NSString *t) { spying--; printf("probe spy %s\n", t.UTF8String); }
static NSString *what(id<MTLResource> r) {
  if (!r) return @"nothing";
  if ([r conformsToProtocol:@protocol(MTLTexture)]) { id<MTLTexture> t = (id)r; return [NSString stringWithFormat:@"picture %lux%lux%lu %@ mips %lu '%@' %p", (unsigned long)t.width, (unsigned long)t.height, (unsigned long)MAX(t.depth, t.arrayLength), formatName(t.pixelFormat), (unsigned long)t.mipmapLevelCount, t.label ?: @"", t]; }
  id<MTLBuffer> b = (id)r; return [NSString stringWithFormat:@"buffer %lu bytes '%@' %p", (unsigned long)b.length, b.label ?: @"", b];
}
static void (*spyTex)(id, SEL, id<MTLTexture>, NSUInteger);
static void onSpyTex(id e, SEL s, id<MTLTexture> t, NSUInteger i) { if (spies(e)) spyLine([NSString stringWithFormat:@"calc texture %lu: %@", (unsigned long)i, what(t)]); spyTex(e, s, t, i); }
static void (*spyBuf)(id, SEL, id<MTLBuffer>, NSUInteger, NSUInteger);
static void onSpyBuf(id e, SEL s, id<MTLBuffer> b, NSUInteger o, NSUInteger i) { if (spies(e)) spyLine([NSString stringWithFormat:@"calc buffer %lu: %@", (unsigned long)i, what(b)]); spyBuf(e, s, b, o, i); }
static void (*spyMips)(id, SEL, id<MTLTexture>);
static void onSpyMips(id e, SEL s, id<MTLTexture> t) { if (spies(e)) spyLine([NSString stringWithFormat:@"copy mips of %@", what(t)]); spyMips(e, s, t); }
static void (*spyCopy1)(id, SEL, id<MTLBuffer>, NSUInteger, id<MTLBuffer>, NSUInteger, NSUInteger);
static void onSpyCopy1(id e, SEL s, id<MTLBuffer> a, NSUInteger o, id<MTLBuffer> b, NSUInteger p, NSUInteger n) { if (spies(e)) spyLine([NSString stringWithFormat:@"copy %lu bytes from %@ to %@", (unsigned long)n, what(a), what(b)]); spyCopy1(e, s, a, o, b, p, n); }
static void (*spyCopy2)(id, SEL, id<MTLBuffer>, NSUInteger, NSUInteger, NSUInteger, MTLSize, id<MTLTexture>, NSUInteger, NSUInteger, MTLOrigin);
static void onSpyCopy2(id e, SEL s, id<MTLBuffer> a, NSUInteger o, NSUInteger r, NSUInteger q, MTLSize z, id<MTLTexture> t, NSUInteger c, NSUInteger l, MTLOrigin g) { if (spies(e)) spyLine([NSString stringWithFormat:@"copy %lux%lu from %@ to %@ level %lu", (unsigned long)z.width, (unsigned long)z.height, what(a), what(t), (unsigned long)l]); spyCopy2(e, s, a, o, r, q, z, t, c, l, g); }
static void (*setWork)(id, SEL, id<MTLComputePipelineState>);
static void onSetWork(id e, SEL s, id<MTLComputePipelineState> w) {
  NSString *n = objc_getAssociatedObject(w, &workKey);
  nowWork = n ? n.UTF8String : "unnamed";
  if (spies(e)) spyLine([NSString stringWithFormat:@"calc %s", nowWork.c_str()]);
  if (Pass *p = current(e)) if (p->label.find(nowWork) == std::string::npos) { if (!p->label.empty()) p->label += "+"; p->label += nowWork; }
  setWork(e, s, w);
}
static bool rests() { const char *r = resting; return idle || (r && nowWork.rfind(r, 0) == 0); }
static void (*dispatch1)(id, SEL, MTLSize, MTLSize);
static void onDispatch1(id e, SEL s, MTLSize a, MTLSize b) { if (Pass *p = current(e)) p->dispatches++; if (!rests()) dispatch1(e, s, a, b); }
static void (*dispatch2)(id, SEL, MTLSize, MTLSize);
static void onDispatch2(id e, SEL s, MTLSize a, MTLSize b) { if (Pass *p = current(e)) p->dispatches++; if (!rests()) dispatch2(e, s, a, b); }

static void (*oldCommit)(id, SEL);
static std::atomic<int> crawl{-1};
static std::atomic<bool> crawlStill{false};
static void crawled();
static void onCommit(id self, SEL s) {
  if (popping) {
    Buffer *b = record(self);
    if (b->present && b->eye) {
      bool fresh = popLook(self, b->shown, b->depth, *b->eye, crawl, crawlStill);
      delete b->eye; b->eye = nullptr; b->depth = nil;
      if (fresh) dispatch_async(dispatch_get_main_queue(), ^{ crawled(); });
    }
  }
  if (counting) {
    Buffer *b = record(self);
    b->committed = now();
    b->step = step;
    b->label = [self label] ? [self label].UTF8String : "";
    [(id<MTLCommandBuffer>)self addCompletedHandler:^(id<MTLCommandBuffer> done) {
      b->start = done.GPUStartTime; b->end = done.GPUEndTime;
      if (b->samples && b->used) {
        NSData *d = [b->samples resolveCounterRange:NSMakeRange(0, b->used)];
        const MTLCounterResultTimestamp *t = (const MTLCounterResultTimestamp *)d.bytes;
        size_t n = d.length / sizeof(MTLCounterResultTimestamp);
        for (Pass &p : b->passes) if (p.slot >= 0) for (int i = 0; i < 4 && p.slot + i < (int)n; i++) {
          uint64_t v = t[p.slot + i].timestamp;
          p.t[i] = v == MTLCounterErrorValue || (p.kind != 1 && i > 1) ? 0 : v;
        }
      }
      std::lock_guard<std::mutex> hold(gate);
      if (b->samples) { pool.push_back(b->samples); b->samples = nil; }
      if (b->step >= 0) finished.push_back(b); else delete b;
    }];
  }
  oldCommit(self, s);
}
static id (*newTexture)(id, SEL, MTLTextureDescriptor *);
static id onTexture(id self, SEL s, MTLTextureDescriptor *d) {
  static bool readable = getenv("PROBE_POP") != nullptr;
  if (readable && (d.usage & MTLTextureUsageRenderTarget) && (d.pixelFormat == MTLPixelFormatDepth32Float || d.pixelFormat == MTLPixelFormatDepth32Float_Stencil8 || d.pixelFormat == MTLPixelFormatDepth16Unorm)) {
    d = [d copy]; d.usage |= MTLTextureUsageShaderRead;
    if (d.storageMode == MTLStorageModeMemoryless) d.storageMode = MTLStorageModePrivate;
  }
  id t = newTexture(self, s, d);
  if (t) { std::lock_guard<std::mutex> hold(gate); [textures addObject:t]; }
  return t;
}
static id (*newBuffer)(id, SEL, NSUInteger, MTLResourceOptions);
static id onBuffer(id self, SEL s, NSUInteger n, MTLResourceOptions o) {
  id t = newBuffer(self, s, n, o);
  if (t) { std::lock_guard<std::mutex> hold(gate); [buffers addObject:t]; }
  return t;
}
static id (*newBytes)(id, SEL, const void *, NSUInteger, MTLResourceOptions);
static id onBytes(id self, SEL s, const void *p, NSUInteger n, MTLResourceOptions o) {
  id t = newBytes(self, s, p, n, o);
  if (t) { std::lock_guard<std::mutex> hold(gate); [buffers addObject:t]; }
  return t;
}
struct Compile { double at, took; std::string what; };
static std::vector<Compile> compiles;
static void noteCompile(double from, NSString *what) {
  lastBuild = now();
  std::lock_guard<std::mutex> hold(gate);
  compiles.push_back({from, now() - from, what ? what.UTF8String : ""});
}
static id (*makePipeA)(id, SEL, MTLRenderPipelineDescriptor *, NSError **);
static id onPipe1(id self, SEL s, MTLRenderPipelineDescriptor *d, NSError **e) { double t = now(); id r = makePipeA(self, s, d, e); noteCompile(t, [@"pipeline " stringByAppendingString:d.label ?: @""]); return r; }
static id (*makePipeB)(id, SEL, MTLRenderPipelineDescriptor *, MTLPipelineOption, id *, NSError **);
static id onPipe2(id self, SEL s, MTLRenderPipelineDescriptor *d, MTLPipelineOption o, id *f, NSError **e) { double t = now(); id r = makePipeB(self, s, d, o, f, e); noteCompile(t, [@"pipeline " stringByAppendingString:d.label ?: @""]); return r; }
static id (*library1)(id, SEL, NSString *, MTLCompileOptions *, NSError **);
static id onLibrary1(id self, SEL s, NSString *x, MTLCompileOptions *o, NSError **e) { double t = now(); id r = library1(self, s, x, o, e); noteCompile(t, [NSString stringWithFormat:@"library %lu chars", (unsigned long)x.length]); return r; }

static void (*makePipeC)(id, SEL, MTLRenderPipelineDescriptor *, id);
static void onPipe3(id self, SEL s, MTLRenderPipelineDescriptor *d, void (^done)(id, NSError *)) {
  double t = now(); NSString *l = [d.label copy]; building++;
  makePipeC(self, s, d, ^(id p, NSError *e) { building--; noteCompile(t, [@"later pipeline " stringByAppendingString:l ?: @""]); done(p, e); });
}
static void (*libraryB)(id, SEL, NSString *, MTLCompileOptions *, id);
static void onLibrary2(id self, SEL s, NSString *x, MTLCompileOptions *o, void (^done)(id, NSError *)) {
  double t = now(); NSUInteger n = x.length; building++;
  libraryB(self, s, x, o, ^(id p, NSError *e) { building--; noteCompile(t, [NSString stringWithFormat:@"later library %lu chars", (unsigned long)n]); done(p, e); });
}

static void *CFReport(const char *n) {
  static void *lib = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY);
  return lib ? dlsym(lib, n) : nullptr;
}
static CFMutableDictionaryRef channels;
static CFTypeRef subscription;
static CFDictionaryRef sample() {
  typedef CFDictionaryRef (*Copy)(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t);
  typedef void (*Merge)(CFDictionaryRef, CFDictionaryRef, CFTypeRef);
  typedef CFTypeRef (*Subscribe)(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef);
  typedef CFDictionaryRef (*Take)(CFTypeRef, CFMutableDictionaryRef, CFTypeRef);
  static Take take = (Take)CFReport("IOReportCreateSamples");
  if (!take) return nullptr;
  if (!subscription) {
    Copy copy = (Copy)CFReport("IOReportCopyChannelsInGroup");
    Merge merge = (Merge)CFReport("IOReportMergeChannels");
    Subscribe subscribe = (Subscribe)CFReport("IOReportCreateSubscription");
    CFDictionaryRef a = copy(CFSTR("GPU Stats"), CFSTR("GPU Performance States"), 0, 0, 0);
    CFDictionaryRef e = copy(CFSTR("Energy Model"), nullptr, 0, 0, 0);
    if (!a) return nullptr;
    if (e) merge(a, e, nullptr);
    CFMutableDictionaryRef m = CFDictionaryCreateMutableCopy(nullptr, 0, a);
    subscription = subscribe(nullptr, m, &channels, 0, nullptr);
    if (!subscription) return nullptr;
  }
  return take(subscription, channels, nullptr);
}
static NSDictionary *power(CFDictionaryRef a, CFDictionaryRef b, double seconds) {
  typedef CFDictionaryRef (*Delta)(CFDictionaryRef, CFDictionaryRef, CFTypeRef);
  typedef int (*Count)(CFDictionaryRef);
  typedef CFStringRef (*Text)(CFDictionaryRef);
  typedef CFStringRef (*StateName)(CFDictionaryRef, int);
  typedef int64_t (*Residency)(CFDictionaryRef, int);
  typedef int64_t (*Simple)(CFDictionaryRef, int);
  if (!a || !b) return @{};
  static Delta delta = (Delta)CFReport("IOReportCreateSamplesDelta");
  static Count count = (Count)CFReport("IOReportStateGetCount");
  static Text name = (Text)CFReport("IOReportChannelGetChannelName");
  static Text group = (Text)CFReport("IOReportChannelGetGroup");
  static Text unit = (Text)CFReport("IOReportChannelGetUnitLabel");
  static StateName state = (StateName)CFReport("IOReportStateGetNameForIndex");
  static Residency stay = (Residency)CFReport("IOReportStateGetResidency");
  static Simple value = (Simple)CFReport("IOReportSimpleGetIntegerValue");
  NSDictionary *d = CFBridgingRelease(delta(a, b, nullptr));
  NSMutableDictionary *out = [NSMutableDictionary dictionary];
  for (id c in d[@"IOReportChannels"]) {
    CFDictionaryRef ch = (__bridge CFDictionaryRef)c;
    NSString *g = (__bridge NSString *)group(ch), *n = (__bridge NSString *)name(ch);
    if ([g isEqual:@"GPU Stats"] && [n isEqual:@"GPUPH"]) {
      NSMutableArray *s = [NSMutableArray array];
      for (int i = 0; i < count(ch); i++) [s addObject:@[(__bridge NSString *)state(ch, i) ?: @"?", @(stay(ch, i))]];
      out[@"states"] = s;
    } else if ([g isEqual:@"Energy Model"]) {
      NSString *u = unit ? [(__bridge NSString *)unit(ch) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] : @"mJ";
      double k = [u isEqual:@"nJ"] ? 1e-9 : [u isEqual:@"uJ"] ? 1e-6 : 1e-3;
      if ([n isEqual:@"GPU Energy"] || [n isEqual:@"GPU"] || [n isEqual:@"CPU Energy"] || [n isEqual:@"DRAM"] || [n isEqual:@"DRAM0"])
        out[n] = @(value(ch, 0) * k / seconds);
    }
  }
  return out;
}

static NSApplication *app() { return NSApplication.sharedApplication; }
static ptrdiff_t spot(id o, const char *name) {
  Ivar v = o ? class_getInstanceVariable(object_getClass(o), name) : nullptr;
  if (!v) return -1;
  return ivar_getOffset(v);
}
template <class T> static T get(id o, const char *name, T other) {
  ptrdiff_t p = spot(o, name);
  return p < 0 ? other : *(T *)((char *)(__bridge void *)o + p);
}
template <class T> static bool put(id o, const char *name, T value) {
  ptrdiff_t p = spot(o, name);
  if (p < 0) return false;
  *(T *)((char *)(__bridge void *)o + p) = value;
  return true;
}
static id object(id o, const char *name) { return (__bridge id)get<void *>(o, name, nullptr); }
static uintptr_t symbol(const char *want) {
  const mach_header_64 *h = mainHeader;
  intptr_t slide = mainSlide;
  const load_command *c = (const load_command *)(h + 1);
  const symtab_command *st = nullptr;
  uintptr_t link = 0;
  for (uint32_t i = 0; i < h->ncmds; i++) {
    if (c->cmd == LC_SYMTAB) st = (const symtab_command *)c;
    if (c->cmd == LC_SEGMENT_64) {
      const segment_command_64 *s = (const segment_command_64 *)c;
      if (!strcmp(s->segname, "__LINKEDIT")) link = s->vmaddr + slide - s->fileoff;
    }
    c = (const load_command *)((const char *)c + c->cmdsize);
  }
  if (!st || !link) return 0;
  const nlist_64 *n = (const nlist_64 *)(link + st->symoff);
  const char *text = (const char *)(link + st->stroff);
  for (uint32_t i = 0; i < st->nsyms; i++)
    if (n[i].n_value && !strcmp(text + n[i].n_un.n_strx, want)) return n[i].n_value + slide;
  return 0;
}

typedef __attribute__((swiftcall)) void (*Fly)(const double *, __attribute__((swift_context)) void *);
static id game, field;
static NSArray *plan;
static NSMutableArray *results;
static NSString *outPath;
static bool playing = false;
static double playSpeed = 1;
static CADisplayLink *link60;
static NSTimer *holder;
static id (*oldSnapshot)(id, SEL);
static id emptySnapshot(id self, SEL s) {
  if (taken) return [[NSImage alloc] initWithSize:NSMakeSize(8, 8)];
  return oldSnapshot(self, s);
}
static NSData *(*oldTiff)(id, SEL);
static NSData *noTiff(id self, SEL s) { return taken && ((NSImage *)self).size.width > 600 ? nil : oldTiff(self, s); }
static void (*oldTerminate)(id, SEL, id);
static void keepAlive(id self, SEL s, id from) { if (!taken) oldTerminate(self, s, from); }

@interface Redraw : NSObject
@end
@implementation Redraw
- (void)beat:(id)link { view.needsDisplay = YES; }
@end
static Redraw *redraw;

static void walk(SCNNode *n, void (^f)(SCNNode *)) { f(n); for (SCNNode *c in n.childNodes) walk(c, f); }
static NSArray<SCNNode *> *find(NSString *what) {
  NSMutableArray *found = [NSMutableArray array];
  if ([what hasPrefix:@"#"]) {
    SCNNode *n = view.scene.rootNode;
    for (NSString *part in [[what substringFromIndex:1] componentsSeparatedByString:@"."]) {
      NSUInteger i = part.integerValue;
      if (i >= n.childNodes.count) return found;
      n = n.childNodes[i];
    }
    [found addObject:n];
    return found;
  }
  walk(view.scene.rootNode, ^(SCNNode *n) {
    if ([n.name isEqualToString:what] || ([what hasSuffix:@"*"] && [n.name hasPrefix:[what substringToIndex:what.length - 1]])) [found addObject:n];
  });
  return found;
}
static NSMutableArray<void (^)(void)> *undo;
static void plant(NSString *what);
static int matched = 0;
struct Dot { float p[3], n[3], uv[2]; uint8_t k[4]; };
struct Part { std::vector<Dot> dots; std::vector<uint32_t> list; };
static double chance(uint64_t &state) { state = mixer(state); return double(state >> 11) / 9007199254740992.0; }
static Part lathe(int shape, int level) {
  static const int around[3] = {14, 8, 5}, rings[3] = {11, 5, 2};
  uint64_t r = 9000 + shape;
  double wide = 0.14 + 0.34 * chance(r), tall = 0.25 + 1.1 * chance(r), belly = 0.35 * chance(r), waves = 2 + 3 * chance(r);
  uint8_t tone = uint8_t(90 + 120 * chance(r));
  int m = around[level], k = rings[level];
  Part out;
  for (int j = 0; j <= k; j++) for (int i = 0; i <= m; i++) {
    double v = double(j) / k, a = 2 * M_PI * i / m;
    double w = wide * (0.75 + belly * sin(M_PI * v) + 0.06 * sin(waves * 2 * M_PI * v)) * (j == k ? 0.08 : 1);
    Dot d = {{float(w * cos(a)), float(tall * v), float(w * sin(a))}, {float(cos(a)), j == k ? 1.f : 0.15f, float(sin(a))}, {float(i) / m * 2, float(v) * 2}, {tone, uint8_t(tone * 0.86), uint8_t(tone * 0.7), 255}};
    float s = sqrtf(d.n[0] * d.n[0] + d.n[1] * d.n[1] + d.n[2] * d.n[2]);
    for (float &x : d.n) x /= s;
    out.dots.push_back(d);
  }
  for (int j = 0; j < k; j++) for (int i = 0; i < m; i++) {
    uint32_t a = j * (m + 1) + i, b = a + m + 1, six[6] = {a, b, a + 1, a + 1, b, b + 1};
    out.list.insert(out.list.end(), six, six + 6);
  }
  return out;
}
static SCNGeometry *solid(const Part &p, SCNMaterial *look) {
  NSData *d = [NSData dataWithBytes:p.dots.data() length:p.dots.size() * sizeof(Dot)];
  NSInteger n = p.dots.size(), each = sizeof(Dot);
  SCNGeometrySource *(^from)(SCNGeometrySourceSemantic, BOOL, NSInteger, NSInteger, NSInteger) = ^(SCNGeometrySourceSemantic s, BOOL f, NSInteger count, NSInteger size, NSInteger at) {
    return [SCNGeometrySource geometrySourceWithData:d semantic:s vectorCount:n floatComponents:f componentsPerVector:count bytesPerComponent:size dataOffset:at dataStride:each]; };
  bool narrow = n < 65536;
  std::vector<uint16_t> small;
  if (narrow) small.assign(p.list.begin(), p.list.end());
  NSData *order = narrow ? [NSData dataWithBytes:small.data() length:small.size() * 2] : [NSData dataWithBytes:p.list.data() length:p.list.size() * 4];
  SCNGeometryElement *e = [SCNGeometryElement geometryElementWithData:order primitiveType:SCNGeometryPrimitiveTypeTriangles primitiveCount:p.list.size() / 3 bytesPerIndex:narrow ? 2 : 4];
  SCNGeometry *g = [SCNGeometry geometryWithSources:@[from(SCNGeometrySourceSemanticVertex, YES, 3, 4, 0), from(SCNGeometrySourceSemanticNormal, YES, 3, 4, 12),
    from(SCNGeometrySourceSemanticTexcoord, YES, 2, 4, 24), from(SCNGeometrySourceSemanticColor, NO, 4, 1, 32)] elements:@[e]];
  g.materials = @[look];
  return g;
}
static id cloth(int kind) {
  const int n = 256;
  NSBitmapImageRep *r = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr pixelsWide:n pixelsHigh:n bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:n * 4 bitsPerPixel:32];
  uint64_t state = 77 + kind;
  for (int i = 0; i < n * n; i++) {
    double x = i % n, y = i / n, grain = 0.5 + 0.25 * sin(x * 0.2) * cos(y * 0.13) + 0.25 * chance(state);
    uint8_t *q = r.bitmapData + i * 4;
    if (kind == 1) { q[0] = uint8_t(128 + 40 * cos(x * 0.2)); q[1] = uint8_t(128 + 40 * sin(y * 0.13)); q[2] = 240; }
    else q[0] = q[1] = q[2] = uint8_t(kind == 2 ? 140 + 90 * grain : 80 + 150 * grain);
    q[3] = 255;
  }
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(n, n)];
  [image addRepresentation:r];
  return image;
}
static bool inside(double x, double z, double inset) {
  static const double c[6][2] = {{-44, 0}, {44, 0}, {56, -52}, {46, -100}, {-46, -96}, {-54, -44}};
  for (int i = 0; i < 6; i++) {
    double ax = c[i][0], az = c[i][1], dx = c[(i + 1) % 6][0] - ax, dz = c[(i + 1) % 6][1] - az;
    if ((dz * (x - ax) - dx * (z - az)) / hypot(dx, dz) < inset) return false;
  }
  return !(x > -20 && x < 20 && z > -84 && z < -58);
}
typedef __attribute__((swiftcall)) float (*Ground)(float, float);
static void scatter(int count, NSString *how, int cast) {
  static Ground ground = (Ground)(symbol("_$s6vesper12groundHeightyS2f_SftF") ?: symbol("$s6vesper12groundHeightyS2f_SftF"));
  if (!ground) { fprintf(stderr, "probe: no ground height, copies left out\n"); return; }
  const int shapes = 24, clusters = 200;
  static const double far[2] = {20, 58};
  static Part parts[24][3];
  static SCNMaterial *look, *ghost;
  if (!look) {
    for (int s = 0; s < shapes; s++) for (int l = 0; l < 3; l++) parts[s][l] = lathe(s, l);
    look = [SCNMaterial material];
    look.lightingModelName = SCNLightingModelPhysicallyBased;
    look.diffuse.contents = cloth(0); look.normal.contents = cloth(1); look.roughness.contents = cloth(2); look.metalness.contents = @0;
    for (SCNMaterialProperty *p in @[look.diffuse, look.normal, look.roughness]) { p.wrapS = p.wrapT = SCNWrapModeRepeat; p.mipFilter = SCNFilterModeLinear; }
    ghost = [SCNMaterial material];
    ghost.lightingModelName = SCNLightingModelConstant; ghost.colorBufferWriteMask = SCNColorMaskNone; ghost.writesToDepthBuffer = NO;
  }
  bool merged = [how hasPrefix:@"merged"], levels = [how hasSuffix:@"lod"];
  uint64_t state = 4242;
  std::vector<std::array<double, 2>> middle;
  while (middle.size() < clusters) { double x = -56 + 112 * chance(state), z = -100 * chance(state); if (inside(x, z, 3)) middle.push_back({x, z}); }
  struct Copy { float x, y, z, turn, size; int shape; };
  std::vector<Copy> copies;
  while ((int)copies.size() < count) {
    auto &m = middle[size_t(chance(state) * clusters)];
    double a = 2 * M_PI * chance(state), d = 3.2 * sqrt(chance(state)), x = m[0] + d * cos(a), z = m[1] + d * sin(a);
    if (!inside(x, z, 1.5)) continue;
    copies.push_back({float(x), ground(float(x), float(z)), float(z), float(2 * M_PI * chance(state)), float(0.8 + 0.4 * chance(state)), int(chance(state) * shapes)});
  }
  SCNNode *root = [SCNNode node];
  root.name = @"Probe copies";
  long triangles = 0, bytes = 0, nodes = 0;
  auto steps = [&](NSArray<SCNGeometry *> *g) {
    if (levels) g[0].levelsOfDetail = @[[SCNLevelOfDetail levelOfDetailWithGeometry:g[1] worldSpaceDistance:far[0]], [SCNLevelOfDetail levelOfDetailWithGeometry:g[2] worldSpaceDistance:far[1]]];
    return g[0]; };
  auto add = [&](SCNGeometry *body, SCNGeometry *caster, SCNVector3 at, float turn, float size) {
    SCNNode *n = [SCNNode nodeWithGeometry:body];
    n.position = at; n.eulerAngles = SCNVector3Make(0, turn, 0); n.scale = SCNVector3Make(size, size, size);
    n.castsShadow = cast == 1;
    [root addChildNode:n]; nodes++;
    if (cast != 2) return;
    SCNNode *c = [SCNNode nodeWithGeometry:caster];
    c.position = at; c.eulerAngles = n.eulerAngles; c.scale = n.scale; c.castsShadow = YES;
    [root addChildNode:c]; nodes++; };
  if (!merged) {
    NSMutableArray<SCNGeometry *> *bodies = [NSMutableArray array], *casters = [NSMutableArray array];
    for (int s = 0; s < shapes; s++) {
      NSMutableArray *g = [NSMutableArray array];
      for (int l = 0; l < 3; l++) { [g addObject:solid(parts[s][l], look)]; bytes += parts[s][l].dots.size() * sizeof(Dot) + parts[s][l].list.size() * 2; }
      [bodies addObject:steps(g)]; [casters addObject:solid(parts[s][1], ghost)];
    }
    for (Copy &c : copies) { add(bodies[c.shape], casters[c.shape], SCNVector3Make(c.x, c.y, c.z), c.turn, c.size); triangles += parts[c.shape][0].list.size() / 3; }
  } else {
    std::map<std::pair<int, int>, std::vector<Copy>> cells;
    for (Copy &c : copies) cells[{int(floor(c.x / 8)), int(floor(c.z / 8))}].push_back(c);
    for (auto &cell : cells) {
      SCNVector3 at = SCNVector3Make(cell.first.first * 8 + 4, cell.second[0].y, cell.first.second * 8 + 4);
      Part sum[3];
      for (Copy &c : cell.second) for (int l = 0; l < 3; l++) {
        const Part &p = parts[c.shape][l];
        uint32_t first = sum[l].dots.size();
        float co = cosf(c.turn), si = sinf(c.turn);
        for (Dot d : p.dots) {
          float x = d.p[0] * c.size, z = d.p[2] * c.size, nx = d.n[0], nz = d.n[2];
          d.p[0] = co * x + si * z + c.x - float(at.x); d.p[1] = d.p[1] * c.size + c.y - float(at.y); d.p[2] = co * z - si * x + c.z - float(at.z);
          d.n[0] = co * nx + si * nz; d.n[2] = co * nz - si * nx;
          sum[l].dots.push_back(d);
        }
        for (uint32_t i : p.list) sum[l].list.push_back(first + i);
      }
      NSMutableArray *g = [NSMutableArray array];
      for (int l = 0; l < (levels ? 3 : 1); l++) { [g addObject:solid(sum[l], look)]; bytes += sum[l].dots.size() * sizeof(Dot) + sum[l].list.size() * (sum[l].dots.size() < 65536 ? 2 : 4); }
      triangles += sum[0].list.size() / 3;
      add(steps(g), cast == 2 ? solid(sum[1], ghost) : nil, at, 0, 1);
    }
  }
  [view.scene.rootNode addChildNode:root];
  [undo addObject:^{ [root removeFromParentNode]; }];
  printf("probe copies %d %s cast %d: %ld nodes, %ld triangles at the finest level, %.1f MB\n", count, how.UTF8String, cast, nodes, triangles, bytes / 1048576.0);
}
static double gapTo(SCNNode *n, simd_float3 p) {
  SCNVector3 a, b;
  if (![n getBoundingBoxMin:&a max:&b]) return 1e9;
  simd_float3 low = {FLT_MAX, FLT_MAX, FLT_MAX}, high = -low;
  for (int i = 0; i < 8; i++) {
    simd_float4 w = simd_mul(n.simdWorldTransform, simd_make_float4(i & 1 ? b.x : a.x, i & 2 ? b.y : a.y, i & 4 ? b.z : a.z, 1));
    low = simd_min(low, w.xyz); high = simd_max(high, w.xyz);
  }
  return simd_length(simd_max(simd_max(low - p, p - high), 0));
}
static int cutUp(SCNNode *n, double size, void (^add)(void (^)(void))) {
  SCNGeometry *g = n.geometry;
  SCNGeometrySource *s = [g geometrySourcesForSemantic:SCNGeometrySourceSemanticVertex].firstObject;
  if (!s || !s.floatComponents || s.bytesPerComponent != 4 || !s.data.bytes || n.skinner || n.morpher) return 0;
  if ((NSInteger)s.data.length < s.dataOffset + s.dataStride * (s.vectorCount - 1) + 12) return 0;
  for (SCNGeometryElement *e in g.geometryElements) if (!e.data.bytes || (NSInteger)e.data.length < e.primitiveCount * 3 * e.bytesPerIndex || (e.bytesPerIndex != 2 && e.bytesPerIndex != 4)) return 0;
  simd_float4x4 m = n.simdWorldTransform;
  const char *points = (const char *)s.data.bytes;
  NSMutableArray<SCNNode *> *made = [NSMutableArray array];
  for (NSInteger k = 0; k < (NSInteger)g.geometryElements.count; k++) {
    SCNGeometryElement *e = g.geometryElements[k];
    if (e.primitiveType != SCNGeometryPrimitiveTypeTriangles || !e.data.length || e.indicesChannelCount > 1) return 0;
    SCNMaterial *look = g.materials[k % MAX(1, g.materials.count)];
    if (look.blendMode != SCNBlendModeAlpha && look.blendMode != SCNBlendModeReplace) return 0;
    std::map<std::pair<int, int>, std::vector<uint32_t>> cells;
    const void *raw = e.data.bytes;
    for (NSInteger t = 0; t < e.primitiveCount; t++) {
      uint32_t q[3]; simd_float4 mid = 0;
      for (int i = 0; i < 3; i++) {
        q[i] = e.bytesPerIndex == 2 ? ((const uint16_t *)raw)[t * 3 + i] : ((const uint32_t *)raw)[t * 3 + i];
        if (q[i] >= (uint32_t)s.vectorCount) return 0;
        const float *f = (const float *)(points + s.dataOffset + s.dataStride * q[i]);
        mid += simd_mul(m, simd_make_float4(f[0], f[1], f[2], 1)) / 3;
      }
      auto &c = cells[{int(floor(mid.x / size)), int(floor(mid.z / size))}];
      c.insert(c.end(), q, q + 3);
    }
    for (auto &c : cells) {
      SCNGeometryElement *part = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:c.second.data() length:c.second.size() * 4] primitiveType:SCNGeometryPrimitiveTypeTriangles primitiveCount:c.second.size() / 3 bytesPerIndex:4];
      SCNGeometry *piece = [SCNGeometry geometryWithSources:g.geometrySources elements:@[part]];
      piece.materials = @[look];
      simd_float3 low = {FLT_MAX, FLT_MAX, FLT_MAX}, high = -low;
      for (uint32_t i : c.second) { const float *f = (const float *)(points + s.dataOffset + s.dataStride * i); simd_float3 p = {f[0], f[1], f[2]}; low = simd_min(low, p); high = simd_max(high, p); }
      SCNNode *x = [SCNNode nodeWithGeometry:piece];
      SCNVector3 lo = SCNVector3Make(low.x, low.y, low.z), hi = SCNVector3Make(high.x, high.y, high.z);
      [x setBoundingBoxMin:&lo max:&hi];
      x.castsShadow = n.castsShadow; x.categoryBitMask = n.categoryBitMask; x.renderingOrder = n.renderingOrder; x.name = @"Probe piece";
      [made addObject:x];
    }
  }
  for (SCNNode *x in made) [n addChildNode:x];
  n.geometry = nil;
  add(^{ for (SCNNode *x in made) [x removeFromParentNode]; n.geometry = g; });
  return (int)made.count;
}
static void knowTorches(double size, double reach, bool mask, void (^add)(void (^)(void))) {
  NSMutableArray<SCNNode *> *torches = [NSMutableArray array], *shapes = [NSMutableArray array];
  walk(view.scene.rootNode, ^(SCNNode *n) { if ([n.light.type isEqual:SCNLightTypeSpot] || [n.light.type isEqual:SCNLightTypeOmni]) [torches addObject:n]; });
  int cut = 0, pieces = 0;
  if (size > 0) {
    walk(view.scene.rootNode, ^(SCNNode *n) { if (n.geometry && !n.hidden) [shapes addObject:n]; });
    for (SCNNode *n in shapes) {
      SCNVector3 a, b;
      if (![n getBoundingBoxMin:&a max:&b] || MAX(b.x - a.x, b.z - a.z) < size * 1.5) continue;
      int k = cutUp(n, size, add);
      if (k) { cut++; pieces += k; } else printf("probe left whole: %s, %.0f m\n", (n.name ?: n.geometry.name ?: @"-").UTF8String, MAX(b.x - a.x, b.z - a.z));
    }
  }
  int near = 0, away = 0;
  if (mask) {
    for (SCNNode *t in torches) { NSUInteger was = t.light.categoryBitMask; SCNLight *l = t.light; l.categoryBitMask = 1 << 20; add(^{ l.categoryBitMask = was; }); }
    [shapes removeAllObjects];
    walk(view.scene.rootNode, ^(SCNNode *n) { if (n.geometry) [shapes addObject:n]; });
    for (SCNNode *n in shapes) {
      bool touched = false;
      for (SCNNode *t in torches) if (!t.hidden && gapTo(n, t.simdWorldPosition) < reach) touched = true;
      NSUInteger was = n.categoryBitMask;
      n.categoryBitMask = touched ? (was | 1 << 20) : (was & ~(1ul << 20));
      if (!touched && !n.categoryBitMask) n.categoryBitMask = 1;
      add(^{ n.categoryBitMask = was; });
      (touched ? near : away)++;
    }
  }
  printf("probe torches %lu: %d shapes cut into %d pieces of %.0f m; %d near a torch, %d away\n", (unsigned long)torches.count, cut, pieces, size, near, away); fflush(stdout);
}
static void apply(NSString *text) {
  NSArray *parts = [text componentsSeparatedByString:@":"];
  NSString *key = parts[0], *value = parts.count > 1 ? parts[1] : @"";
  [SCNTransaction begin];
  SCNTransaction.disableActions = YES;
  if ([key isEqual:@"hide"]) {
    for (SCNNode *n in find(value)) {
      BOOL was = n.hidden; n.hidden = YES;
      [undo addObject:^{ n.hidden = was; }];
    }
  } else if ([key isEqual:@"only"]) {
    NSArray *keep = find(value);
    for (SCNNode *n in view.scene.rootNode.childNodes) if (![keep containsObject:n] && !n.camera && !n.light) {
      BOOL was = n.hidden; n.hidden = YES;
      [undo addObject:^{ n.hidden = was; }];
    }
  } else if ([key isEqual:@"nocast"]) {
    for (SCNNode *top in find(value)) walk(top, ^(SCNNode *n) {
      BOOL was = n.castsShadow; n.castsShadow = NO;
      [undo addObject:^{ n.castsShadow = was; }];
    });
  } else if ([key isEqual:@"light"]) {
    NSString *what = parts[2]; double x = parts.count > 3 ? [parts[3] doubleValue] : 0;
    walk(view.scene.rootNode, ^(SCNNode *n) {
      SCNLight *l = n.light;
      if (!l) return;
      if (!([value isEqual:@"all"] || [l.type isEqual:value] || [n.name isEqual:value])) return;
      if ([what isEqual:@"hide"]) { BOOL was = n.hidden; n.hidden = YES; [undo addObject:^{ n.hidden = was; }]; return; }
      if ([what isEqual:@"gain"]) { CGFloat was = l.intensity; l.intensity = was * x; [undo addObject:^{ l.intensity = was; }]; return; }
      if (!l.castsShadow) return;
      if ([what isEqual:@"flat"]) { l.castsShadow = NO; [undo addObject:^{ l.castsShadow = YES; }]; }
      if ([what isEqual:@"size"]) { CGSize was = l.shadowMapSize; l.shadowMapSize = CGSizeMake(x, x); [undo addObject:^{ l.shadowMapSize = was; }]; }
      if ([what isEqual:@"samples"]) { NSUInteger was = l.shadowSampleCount; l.shadowSampleCount = x; [undo addObject:^{ l.shadowSampleCount = was; }]; }
      if ([what isEqual:@"cascades"]) { NSUInteger was = l.shadowCascadeCount; l.shadowCascadeCount = x; [undo addObject:^{ l.shadowCascadeCount = was; }]; }
    });
  } else if ([key isEqual:@"plant"]) { plant(value); matched++;
  } else if ([key isEqual:@"lamp"]) {
    __block int k = 0; NSString *what = parts[2]; double x = parts.count > 3 ? [parts[3] doubleValue] : 0;
    walk(view.scene.rootNode, ^(SCNNode *n) {
      if (!n.light || [n.light.type isEqual:SCNLightTypeAmbient]) return;
      bool mine = k++ == value.intValue; SCNLight *l = n.light; BOOL was = n.hidden; CGFloat had = l.intensity;
      if ([what isEqual:@"only"] ? !mine : mine && [what isEqual:@"hide"]) { n.hidden = YES; [undo addObject:^{ n.hidden = was; }]; matched++; }
      if (mine && [what isEqual:@"set"]) { l.intensity = x; [undo addObject:^{ l.intensity = had; }]; }
      if (mine) printf("probe lamp %d %s %s at %.1f %.1f %.1f intensity %.0f reach %.0f %s\n", k - 1, n.name.UTF8String ?: "-", l.type.UTF8String, n.worldPosition.x, n.worldPosition.y, n.worldPosition.z, had, l.attenuationEndDistance, was ? "hidden" : "");
    });
  } else if ([key isEqual:@"stay"]) {
    if (parts.count > 2 && [parts[2] length]) setenv(value.UTF8String, [parts[2] UTF8String], 1); else unsetenv(value.UTF8String);
    matched++;
  } else if ([key isEqual:@"census"]) {
    NSMutableArray<SCNNode *> *lamps = [NSMutableArray array]; __block int k = 0;
    walk(view.scene.rootNode, ^(SCNNode *n) {
      if (!n.light || [n.light.type isEqual:SCNLightTypeAmbient]) return;
      bool off = n.light.intensity <= 0;
      for (SCNNode *p = n; p; p = p.parentNode) off = off || p.hidden;
      printf("probe lamp %d %s %s at %.1f %.1f %.1f intensity %.0f reach %.0f %s\n", k++, n.name.UTF8String ?: "-", n.light.type.UTF8String, n.worldPosition.x, n.worldPosition.y, n.worldPosition.z, n.light.intensity, n.light.attenuationEndDistance, off ? "off" : "on");
      if (!off) [lamps addObject:n];
    });
    walk(view.scene.rootNode, ^(SCNNode *n) {
      if (!n.geometry || n.hidden) return;
      int reached = 0;
      for (SCNNode *l in lamps) if (l.light.attenuationEndDistance <= 0 || gapTo(n, l.simdWorldPosition) < l.light.attenuationEndDistance) reached++;
      if (reached > 8) printf("probe crowded %s %s: %d lights\n", n.name.UTF8String ?: "-", n.geometry.name.UTF8String ?: "-", reached);
    });
    printf("probe lamps burning: %lu\n", (unsigned long)lamps.count);
  } else if ([key isEqual:@"near"]) { knowTorches(value.doubleValue, parts.count > 2 ? [parts[2] doubleValue] : 28, parts.count > 3 ? [parts[3] intValue] : 1, ^(void (^u)(void)) { [undo addObject:u]; });
  } else if ([key isEqual:@"copies"]) { scatter(value.intValue, parts.count > 2 ? parts[2] : @"merged", parts.count > 3 ? [parts[3] intValue] : 1);
  } else if ([key isEqual:@"compute"]) { bool was = idle; idle = value.intValue == 0; [undo addObject:^{ idle = was; }];
  } else if ([key isEqual:@"spy"]) { spying = MAX(1, value.intValue); matched++;
  } else if ([key isEqual:@"rest"]) { const char *was = resting; resting = strdup(value.UTF8String); matched++; [undo addObject:^{ resting = was; }];
  } else if ([key isEqual:@"sky"]) {
    SCNMaterialProperty *p = view.scene.lightingEnvironment; CGFloat was = p.intensity; p.intensity = was * value.doubleValue;
    [undo addObject:^{ p.intensity = was; }];
  } else if ([key isEqual:@"haze"]) {
    SCNScene *c = view.scene; CGFloat a = c.fogStartDistance, b = c.fogEndDistance; c.fogStartDistance = 1e6; c.fogEndDistance = 2e6;
    [undo addObject:^{ c.fogStartDistance = a; c.fogEndDistance = b; }];
  } else if ([key isEqual:@"far"]) {
    for (SCNNode *n in find(value)) {
      SCNGeometry *g = n.geometry; SCNGeometry *f = g.levelsOfDetail.lastObject.geometry;
      if (!f) continue;
      n.geometry = f; [undo addObject:^{ n.geometry = g; }];
    }
  } else if ([key isEqual:@"msaa"]) {
    SCNAntialiasingMode was = view.antialiasingMode;
    view.antialiasingMode = value.intValue == 4 ? SCNAntialiasingModeMultisampling4X : value.intValue == 2 ? SCNAntialiasingModeMultisampling2X : SCNAntialiasingModeNone;
    [undo addObject:^{ view.antialiasingMode = was; }];
  } else if ([key isEqual:@"drawables"]) {
    CAMetalLayer *l = glass; NSUInteger was = l.maximumDrawableCount; l.maximumDrawableCount = value.integerValue;
    [undo addObject:^{ l.maximumDrawableCount = was; }];
  } else if ([key isEqual:@"fps"]) {
    NSInteger was = view.preferredFramesPerSecond; view.preferredFramesPerSecond = value.integerValue;
    [undo addObject:^{ view.preferredFramesPerSecond = was; }];
  } else if ([key isEqual:@"link"]) {
    view.playing = NO; view.rendersContinuously = NO;
    if (!redraw) redraw = [Redraw new];
    link60 = [view displayLinkWithTarget:redraw selector:@selector(beat:)];
    float hz = value.floatValue;
    link60.preferredFrameRateRange = CAFrameRateRangeMake(hz, hz, hz);
    [link60 addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [undo addObject:^{ [link60 invalidate]; link60 = nil; view.playing = YES; }];
  } else if ([key isEqual:@"scale"]) {
    CGFloat was = view.layer.contentsScale; view.layer.contentsScale = value.doubleValue;
    [undo addObject:^{ view.layer.contentsScale = was; }];
  } else if ([key isEqual:@"skip"]) {
    SCNCamera *c = view.pointOfView.camera; SCNTechnique *was = c.technique;
    NSMutableDictionary *plan = [was.dictionaryRepresentation mutableCopy];
    NSArray *gone = [value componentsSeparatedByString:@","];
    NSArray *order = plan[@"sequence"];
    NSMutableArray *left = [NSMutableArray array];
    for (NSString *name in order) if (![gone containsObject:name]) [left addObject:name]; else matched++;
    plan[@"sequence"] = left;
    SCNTechnique *now = matched ? [SCNTechnique techniqueWithDictionary:plan] : nil;
    if (!now) printf("probe skip: passes are %s\n", [order componentsJoinedByString:@" "].UTF8String ?: "none");
    if (now) {
      now.library = was.library;
      for (NSString *name in [plan[@"symbols"] allKeys]) { id held = [was objectForKeyedSubscript:name]; if (held) [now setObject:held forKeyedSubscript:name]; }
      c.technique = now; [undo addObject:^{ c.technique = was; }];
    }
  } else if ([key isEqual:@"camera"]) {
    SCNCamera *c = view.pointOfView.camera; NSString *k = parts[1];
    id was = [c valueForKey:k]; [c setValue:@([parts[2] doubleValue]) forKey:k];
    [undo addObject:^{ [c setValue:was forKey:k]; }];
  } else if ([key isEqual:@"plain"]) {
    NSArray *tops = value.length > 1 ? find(value) : @[view.scene.rootNode];
    for (SCNNode *top in tops) walk(top, ^(SCNNode *n) { for (SCNMaterial *m in n.geometry.materials) if (m.shaderModifiers.count) {
      NSDictionary *was = m.shaderModifiers; m.shaderModifiers = nil;
      [undo addObject:^{ m.shaderModifiers = was; }];
    } });
  } else if ([key isEqual:@"stamps"]) { bool was = stamps; stamps = value.intValue; [undo addObject:^{ stamps = was; }]; }
  else if ([key isEqual:@"hud"]) {
    for (NSView *v in view.superview.subviews) if (v != view) { BOOL was = v.hidden; v.hidden = YES; [undo addObject:^{ v.hidden = was; }]; }
  } else if ([key isEqual:@"full"]) {
    NSWindow *w = view.window; NSRect frame = w.frame; NSUInteger mask = w.styleMask; NSInteger level = w.level;
    w.styleMask = NSWindowStyleMaskBorderless; w.level = NSMainMenuWindowLevel + 2;
    NSApp.presentationOptions = NSApplicationPresentationHideDock | NSApplicationPresentationHideMenuBar;
    [w setFrame:w.screen.frame display:YES];
    [undo addObject:^{ NSApp.presentationOptions = NSApplicationPresentationDefault; w.styleMask = mask; w.level = level; [w setFrame:frame display:YES]; }];
  } else if ([key isEqual:@"layers"]) {
    void (^__block tell)(CALayer *, int) = nil; void (^walk)(CALayer *, int) = ^(CALayer *l, int deep) {
      CAMetalLayer *m = [l isKindOfClass:CAMetalLayer.class] ? (CAMetalLayer *)l : nil;
      printf("probe layer %*s%s %.0fx%.0f opaque %d hidden %d alpha %.2f scale %.1f filters %lu%s\n", deep * 2, "", object_getClassName(l), l.bounds.size.width, l.bounds.size.height, l.opaque, l.hidden, l.opacity, l.contentsScale, (unsigned long)(l.filters.count + l.backgroundFilters.count), m ? [NSString stringWithFormat:@" format %lu drawable %.0fx%.0f edr %d space %@ sync %d", (unsigned long)m.pixelFormat, m.drawableSize.width, m.drawableSize.height, m.wantsExtendedDynamicRangeContent, m.colorspace, m.displaySyncEnabled].UTF8String : "");
      if (deep < 6) for (CALayer *x in l.sublayers) tell(x, deep + 1);
    };
    tell = walk; walk(view.window.contentView.superview.layer, 0); tell = nil; fflush(stdout);
  } else fprintf(stderr, "probe: unknown change %s\n", text.UTF8String);
  [SCNTransaction commit];
}

static double heaviest = 0;
static NSArray *worst;
static NSString *worstName = @"";
static double footprint() {
  task_vm_info_data_t info; mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
  task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &n);
  return info.phys_footprint / 1048576.0;
}
static NSString *census() {
  NSMutableString *s = [NSMutableString string];
  std::map<std::string, std::pair<int, double>> kinds;
  double total = 0;
  std::lock_guard<std::mutex> hold(gate);
  for (id<MTLTexture> t in textures) {
    NSString *k = [NSString stringWithFormat:@"%lux%lux%lu mips%lu %@ usage%lu s%lu mode%lu %@", (unsigned long)t.width, (unsigned long)t.height, (unsigned long)(t.arrayLength * t.depth),
      (unsigned long)t.mipmapLevelCount, formatName(t.pixelFormat), (unsigned long)t.usage, (unsigned long)t.sampleCount, (unsigned long)t.storageMode, t.label ?: @""];
    auto &e = kinds[k.UTF8String]; e.first++; e.second += t.allocatedSize / 1048576.0; total += t.allocatedSize / 1048576.0;
  }
  [s appendFormat:@"textures %.0f MB\n", total];
  std::vector<std::pair<double, std::string>> order;
  for (auto &e : kinds) order.push_back({e.second.second, e.first});
  std::sort(order.rbegin(), order.rend());
  for (auto &o : order) if (o.first > 0.2) [s appendFormat:@"%8.1f MB %4d x %s\n", o.first, kinds[o.second].first, o.second.c_str()];
  double b = 0; int n = 0; std::vector<double> sizes;
  for (id<MTLBuffer> t in buffers) { b += t.allocatedSize / 1048576.0; n++; sizes.push_back(t.allocatedSize / 1048576.0); }
  std::sort(sizes.rbegin(), sizes.rend());
  [s appendFormat:@"buffers %.0f MB in %d\n", b, n];
  for (int i = 0; i < 20 && i < (int)sizes.size(); i++) [s appendFormat:@"%8.1f MB\n", sizes[i]];
  [s appendFormat:@"device allocated %.0f MB, footprint %.0f MB\n", gpu.currentAllocatedSize / 1048576.0, footprint()];
  return s;
}
static void treeLines(SCNNode *n, NSString *path, int depth, NSMutableString *out) {
  __block long tris = 0, verts = 0, nodes = 0, shapes = 0, casting = 0, mods = 0, parts = 0;
  walk(n, ^(SCNNode *c) {
    nodes++;
    SCNGeometry *g = c.geometry;
    if (!g) return;
    shapes++;
    if (c.castsShadow) casting++;
    for (SCNGeometryElement *e in g.geometryElements) {
      parts++;
      long k = MAX(1, e.primitiveCount);
      if (e.primitiveType == SCNGeometryPrimitiveTypeTriangles || e.primitiveType == SCNGeometryPrimitiveTypeTriangleStrip) tris += k;
    }
    verts += [g geometrySourcesForSemantic:SCNGeometrySourceSemanticVertex].firstObject.vectorCount;
    for (SCNMaterial *m in g.materials) if (m.shaderModifiers.count) mods++;
  });
  [out appendFormat:@"%*s%@ %@ %s nodes %ld shapes %ld parts %ld tris %ld verts %ld casting %ld modified %ld order %ld%@%@\n", depth * 2, "", path, n.name ?: @"-",
    n.hidden ? "hidden" : "", nodes, shapes, parts, tris, verts, casting, mods, (long)n.renderingOrder, n.light ? [@" light " stringByAppendingString:n.light.type] : @"", n.geometry ? [@" " stringByAppendingString:n.geometry.name ?: NSStringFromClass(n.geometry.class)] : @""];
  int limit = getenv("PROBE_DEPTH") ? atoi(getenv("PROBE_DEPTH")) : 2;
  if (depth < limit) for (NSUInteger i = 0; i < n.childNodes.count && i < 80; i++)
    treeLines(n.childNodes[i], depth == 0 && [path isEqual:@"#"] ? [NSString stringWithFormat:@"#%lu", (unsigned long)i] : [NSString stringWithFormat:@"%@.%lu", path, (unsigned long)i], depth + 1, out);
}

static double fullWork(NSDictionary *watts, double seconds) {
  static const double clocks[6] = {388.8, 486, 648, 777.6, 972, 1296};
  double all = 0, work = 0; int live = 0;
  for (NSArray *s in watts[@"states"]) {
    double v = [s[1] doubleValue]; all += v;
    if ([@[@"OFF", @"IDLE", @"DOWN"] containsObject:s[0]]) continue;
    work += v * clocks[MIN(live, 5)] / 1296; live++;
  }
  return all > 0 ? work / all * seconds : 0;
}
static NSDictionary *summarise(int mineStep, NSDictionary *item, double from, double until, NSDictionary *watts) {
  std::vector<Buffer *> mine; std::vector<Busy> work; std::vector<double> shown; std::vector<Compile> built; std::vector<Busy> held; std::vector<double> stalled, aged;
  {
    std::lock_guard<std::mutex> hold(gate);
    mine.swap(finished); work.swap(busy); shown.swap(presents); built.swap(compiles); held.swap(waits); stalled.swap(stalls); aged.swap(ages);
  }
  mine.erase(std::remove_if(mine.begin(), mine.end(), [&](Buffer *b) { if (b->step == mineStep) return false; delete b; return true; }), mine.end());
  std::sort(mine.begin(), mine.end(), [](Buffer *a, Buffer *b) { return a->order < b->order; });
  double spent = 0; int pictures = 0;
  for (Buffer *b : mine) { spent += b->end - b->start; if (b->present) pictures++; }
  if (double work = fullWork(watts, until - from)) spent = work;
  if (pictures && [item[@"pose"] isKindOfClass:NSArray.class] && ![item[@"set"] count] && ![item[@"play"] boolValue] && ![item[@"name"] isEqual:@"warm"] && spent / pictures > heaviest) {
    heaviest = spent / pictures; worst = item[@"pose"]; worstName = item[@"name"];
  }
  NSMutableArray *list = [NSMutableArray array];
  for (Buffer *b : mine) {
    NSMutableArray *passes = [NSMutableArray array];
    for (Pass &p : b->passes) [passes addObject:@{@"k": @(p.kind), @"l": @(p.label.c_str()) ?: @"", @"t": @(p.target.c_str()), @"w": @(p.width), @"h": @(p.height), @"s": @(p.samples),
      @"d": @(p.draws), @"c": @(p.dispatches), @"v": @(p.vertices), @"n": @(p.triangles), @"i": @(p.instances), @"x": @[@(p.t[0]), @(p.t[1]), @(p.t[2]), @(p.t[3])]}];
    [list addObject:@{@"o": @(b->order), @"p": @(b->present), @"a": @(b->created), @"b": @(b->committed), @"s": @(b->start), @"e": @(b->end), @"l": @(b->label.c_str()) ?: @"", @"passes": passes}];
    delete b;
  }
  NSMutableArray *main = [NSMutableArray array], *seen = [NSMutableArray array], *made = [NSMutableArray array], *waited = [NSMutableArray array];
  for (Busy &b : held) [waited addObject:@[@(b.at), @(b.took)]];
  for (Busy &b : work) [main addObject:@[@(b.at), @(b.took), @(b.tick)]];
  for (double t : shown) [seen addObject:@(t)];
  NSMutableArray *stuck = [NSMutableArray array], *delay = [NSMutableArray array];
  for (double t : stalled) [stuck addObject:@(t)];
  for (double t : aged) [delay addObject:@(t)];
  for (Compile &c : built) if (c.took > 0.0005) [made addObject:@[@(c.at), @(c.took), @(c.what.c_str()) ?: @""]];
  CGSize size = [view convertRectToBacking:view.bounds].size;
  return @{@"name": item[@"name"], @"from": @(from), @"until": @(until), @"buffers": list, @"main": main, @"shown": seen, @"waits": waited, @"stalls": stuck, @"ages": delay, @"compiles": made, @"power": watts,
    @"size": @[@(size.width), @(size.height)], @"memory": @(footprint()), @"device": @(gpu.currentAllocatedSize / 1048576.0),
    @"clock": @(get<double>(game, "elapsed", 0)), @"set": item[@"set"] ?: @[], @"play": item[@"play"] ?: @NO, @"ticks": @(get<long>(game, "frames", 0)), @"where": worstName};
}

static void fly(NSArray *p) {
  static Fly f = (Fly)symbol("$s6vesper5FieldC3flyyyAA10CameraPoseVF") ?: (Fly)symbol("_$s6vesper5FieldC3flyyyAA10CameraPoseVF");
  if (!f) { fprintf(stderr, "probe: no fly, stopping\n"); _exit(3); }
  double q[6];
  for (int i = 0; i < 6; i++) q[i] = [p[i] doubleValue];
  f(q, (__bridge void *)field);
}
static void later(double s, dispatch_block_t b) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * 1e9)), dispatch_get_main_queue(), b); }
static void finish() {
  NSString *dir = outPath.stringByDeletingLastPathComponent;
  if (getenv("PROBE_TREE")) {
    NSMutableString *t = [NSMutableString string];
    treeLines(view.scene.rootNode, @"#", 0, t);
    [t writeToFile:[dir stringByAppendingPathComponent:@"tree.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [census() writeToFile:[dir stringByAppendingPathComponent:@"memory.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
  }
  printf("probe done %lu steps\n", (unsigned long)results.count);
  fflush(stdout);
  _exit(0);
}
static void picture(NSString *name) {
  const char *dir = getenv("PROBE_SHOTS");
  if (!dir) return;
  NSImage *i = oldSnapshot(view, @selector(snapshot));
  CGImageRef c = [i CGImageForProposedRect:nil context:nil hints:nil];
  NSBitmapImageRep *r = [[NSBitmapImageRep alloc] initWithCGImage:c];
  [[r representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"%s/%@.png", dir, name] atomically:YES];
}
static void keepLine(NSDictionary *found) {
  static NSFileHandle *file;
  if (!file) { [NSFileManager.defaultManager createFileAtPath:outPath contents:nil attributes:nil]; file = [NSFileHandle fileHandleForWritingAtPath:outPath]; }
  NSError *e = nil;
  NSData *d = [NSJSONSerialization dataWithJSONObject:found options:0 error:&e];
  if (!d) { fprintf(stderr, "probe: %s\n", e.description.UTF8String); return; }
  [file writeData:d]; [file writeData:[NSData dataWithBytes:"\n" length:1]];
}
static void quiet(double until, dispatch_block_t go) {
  int seen = shownCount;
  double t = now();
  later(0.25, ^{
    bool still = building == 0 && lastBuild < t && shownCount - seen >= 3;
    if (still || now() > until) go(); else quiet(until, go);
  });
}
static NSArray *crawlPath;
static dispatch_block_t crawlDone;
static int crawlRest = 0;
static void crawled() {
  if (!popping || !crawlPath) return;
  if (crawlRest > 0) { if (--crawlRest == 0) { crawlStill = false; } else return; }
  int k = crawl + 1;
  if (k >= (int)crawlPath.count) { popping = false; crawlPath = nil; crawlDone(); return; }
  fly(crawlPath[k]);
  if ([crawlPath[k] count] > 6) view.pointOfView.camera.fieldOfView = [crawlPath[k][6] doubleValue];
  crawl = k;
}
static void plant(NSString *what) {
  SCNNode *eye = view.pointOfView.presentationNode;
  simd_float3 at = eye.simdWorldPosition + eye.simdWorldFront * 58;
  SCNGeometry *(^lump)(CGFloat, NSInteger, CGFloat) = ^(CGFloat size, NSInteger parts, CGFloat grey) {
    SCNSphere *g = [SCNSphere sphereWithRadius:size]; g.segmentCount = parts; g.geodesic = NO;
    SCNMaterial *m = [SCNMaterial material]; m.lightingModelName = SCNLightingModelConstant; m.diffuse.contents = [NSColor colorWithWhite:grey alpha:1]; g.materials = @[m];
    return (SCNGeometry *)g; };
  SCNGeometry *g, *next = nil;
  if ([what isEqual:@"swap"]) { g = lump(1.6, 96, 0.4); next = lump(1.6, 20, 0.4); }
  else if ([what isEqual:@"vanish"]) g = lump(0.022, 12, 0.5);
  else { g = lump(2.2, 96, 0.584); next = lump(2.2, 96, 0.592); }
  g.levelsOfDetail = @[[SCNLevelOfDetail levelOfDetailWithGeometry:next worldSpaceDistance:48]];
  SCNNode *n = [SCNNode nodeWithGeometry:g];
  n.name = @"Planted fault"; n.simdWorldPosition = at; n.castsShadow = NO;
  [view.scene.rootNode addChildNode:n];
  printf("probe planted %s at %.1f %.1f %.1f\n", what.UTF8String, at.x, at.y, at.z);
  [undo addObject:^{ [n removeFromParentNode]; }];
}
static void askFlames(NSString *what) {
  id<MTLBuffer> book = nil; NSMutableArray<id<MTLTexture>> *maps = [NSMutableArray array];
  { std::lock_guard<std::mutex> hold(gate);
    for (id<MTLBuffer> b in buffers) if ([b.label isEqual:@"flame book"]) book = b;
    for (id<MTLTexture> t in textures) if ([t.label hasPrefix:@"flame shadow"]) [maps addObject:t]; }
  const char *file = getenv("PROBE_ASK");
  if (!book || !file) { printf("probe ask: no flame book or no PROBE_ASK\n"); return; }
  static id<MTLComputePipelineState> kernel; static id<MTLCommandQueue> line;
  if (!kernel) {
    NSError *e = nil; NSString *text = [NSString stringWithContentsOfFile:@(file) encoding:NSUTF8StringEncoding error:&e];
    id<MTLLibrary> lib = [gpu newLibraryWithSource:text ?: @"" options:nil error:&e];
    kernel = lib ? [gpu newComputePipelineStateWithFunction:[lib newFunctionWithName:@"flameAsk"] error:&e] : nil;
    line = [gpu newCommandQueue];
    if (!kernel) { printf("probe ask: %s\n", e.localizedDescription.UTF8String); return; }
  }
  bool cards = [what isEqual:@"cards"];
  NSArray<NSString *> *n = [what componentsSeparatedByString:@","];
  simd_float4 q[2] = {simd_make_float4(0, 0, 0, cards ? 1 : 0), simd_make_float4(0, 1, 0, 0)};
  if (!cards && n.count == 2) {
    NSRect b = view.bounds;
    NSArray<SCNHitTestResult *> *hits = [view hitTest:NSMakePoint(b.size.width * n[0].doubleValue, b.size.height * (1 - n[1].doubleValue)) options:@{SCNHitTestOptionSearchMode: @(SCNHitTestSearchModeClosest), SCNHitTestBackFaceCullingKey: @NO}];
    if (!hits.count) { printf("probe ask %s: nothing there\n", what.UTF8String); return; }
    SCNHitTestResult *h = hits[0];
    simd_float3 p = h.simdWorldCoordinates, d = h.simdWorldNormal, to = view.pointOfView.simdWorldPosition - p;
    if (simd_dot(d, to) < 0) d = -d;
    printf("probe ask %s: %s at %.2f %.2f %.2f facing %.2f %.2f %.2f, %.0f m away\n", what.UTF8String, h.node.name.UTF8String ?: "-", p.x, p.y, p.z, d.x, d.y, d.z, simd_length(to));
    q[0] = simd_make_float4(p, 0); q[1] = simd_make_float4(d, 0);
  } else if (!cards && n.count == 6) {
    q[0] = simd_make_float4(n[0].floatValue, n[1].floatValue, n[2].floatValue, 0); q[1] = simd_make_float4(n[3].floatValue, n[4].floatValue, n[5].floatValue, 0);
    printf("probe ask %s\n", what.UTF8String);
  }
  id<MTLBuffer> out = [gpu newBufferWithLength:128 * 48 options:MTLResourceStorageModeShared];
  memset(out.contents, 0, out.length);
  id<MTLCommandBuffer> c = [line commandBuffer]; id<MTLComputeCommandEncoder> e = [c computeCommandEncoder];
  [e setComputePipelineState:kernel]; [e setBuffer:book offset:0 atIndex:0]; [e setBytes:q length:sizeof q atIndex:1]; [e setBuffer:out offset:0 atIndex:2];
  for (id<MTLTexture> t in maps) [e useResource:t usage:MTLResourceUsageRead | MTLResourceUsageSample];
  [e dispatchThreads:MTLSizeMake(128, 1, 1) threadsPerThreadgroup:MTLSizeMake(32, 1, 1)]; [e endEncoding]; [c commit]; [c waitUntilCompleted];
  if (c.error) printf("probe ask: %s\n", c.error.localizedDescription.UTF8String);
  simd_float4 *o = (simd_float4 *)out.contents; double sum = 0;
  for (int i = 0; i < 128; i++) {
    simd_float4 a = o[i * 3], b = o[i * 3 + 1], d = o[i * 3 + 2];
    if (b.w <= 0 || (!cards && a.x < 0.0005)) continue;
    if (cards) printf("probe card, flame %d at %.1f %.1f %.1f strength %.1f width %.2f reach %.0f: white card 3 m away gets %.3f, best of 8 sides, shadow %.2f, map %.2f\n", i, b.x, b.y, b.z, b.w, d.x, d.y, a.x, a.y, a.z);
    else printf("probe ask: flame %d at %.1f %.1f %.1f strength %.1f, %.1f m away, gives %.4f of %.4f, open %.2f, map %.2f%s\n", i, b.x, b.y, b.z, b.w, a.w, a.x * a.y, a.x, a.y, a.z, a.z <= 0 ? " NO SHADOW MAP" : "");
    sum += a.x * a.y;
  }
  if (!cards) printf("probe ask: together %.4f\n", sum);
  fflush(stdout);
}
static void runStep(NSUInteger i) {
  if (i >= plan.count) { finish(); return; }
  NSDictionary *item = plan[i];
  id pose = item[@"pose"];
  if ([pose isEqual:@"heaviest"]) pose = worst;
  if ([pose isKindOfClass:NSDictionary.class]) {
    SCNNode *home = [view.scene.rootNode childNodeWithName:pose[@"of"] recursively:YES];
    NSArray<SCNNode *> *all = [home childNodesPassingTest:^BOOL(SCNNode *n, BOOL *stop) { return n.parentNode == home && !n.hidden; }];
    NSUInteger pick = [pose[@"pick"] unsignedIntegerValue];
    if (pick < all.count) {
      simd_float3 at = all[pick].simdWorldPosition;
      pose = @[@(at.x), @(at.z), @(at.y), pose[@"angle"] ?: @0.7, pose[@"pitch"] ?: @-0.15, pose[@"distance"] ?: @30];
      printf("probe: %s has %lu, number %lu at %.1f %.1f %.1f\n", item[@"name"] ? [item[@"name"] UTF8String] : "", (unsigned long)all.count, (unsigned long)pick, at.x, at.y, at.z);
    } else printf("probe: nothing to look at for %s, %lu there\n", [item[@"name"] UTF8String], (unsigned long)all.count);
  }
  if ([pose isKindOfClass:NSArray.class]) fly(pose);
  undo = [NSMutableArray array];
  matched = 0;
  for (NSString *t in item[@"set"]) { NSUInteger was = undo.count; apply(t); if (undo.count > was) matched++; else printf("probe: %s matched nothing\n", t.UTF8String); }
  int hits = matched;
  playing = [item[@"play"] boolValue];
  playSpeed = item[@"speed"] ? [item[@"speed"] doubleValue] : 1;
  double settle = item[@"settle"] ? [item[@"settle"] doubleValue] : 0.7, seconds = [item[@"seconds"] doubleValue] ?: 2;
  if (item[@"crawl"]) {
    later(settle, ^{ quiet(now() + 5, ^{
      if (!popStart([NSString stringWithFormat:@"%@/%@.pop", outPath.stringByDeletingLastPathComponent, item[@"name"]])) _exit(4);
      crawlPath = item[@"crawl"]; crawl = 0; CGFloat wide = view.pointOfView.camera.fieldOfView; [undo addObject:^{ view.pointOfView.camera.fieldOfView = wide; }]; crawlStill = true; crawlRest = 40;
      double from = now();
      if ([item[@"shot"] boolValue]) picture([item[@"name"] stringByAppendingString:@" before"]);
      crawlDone = ^{ later(0.3, ^{
        { std::lock_guard<std::mutex> hold(gate); fclose(pops.file); pops.file = nullptr; }
        if ([item[@"shot"] boolValue]) picture([item[@"name"] stringByAppendingString:@" after"]);
        keepLine(@{@"name": item[@"name"], @"crawl": @(crawl + 1), @"pictures": @(pops.pictures), @"seconds": @(now() - from), @"set": item[@"set"] ?: @[]});
        [results addObject:@YES];
        for (void (^u)(void) in undo.reverseObjectEnumerator) u();
        printf("probe step %lu %s, %d pictures compared in %.1f s\n", (unsigned long)i, [item[@"name"] UTF8String], pops.pictures, now() - from); fflush(stdout);
        runStep(i + 1);
      }); };
      popping = true;
    }); });
    return;
  }
  later(settle, ^{ quiet(now() + 5, ^{
    static long ticks; ticks = get<long>(game, "frames", 0);
    { std::lock_guard<std::mutex> hold(gate); busy.clear(); presents.clear(); waits.clear(); stalls.clear(); ages.clear(); if (!noted) compiles.clear(); }
    CFDictionaryRef a = sample();
    Shares had = chipTime();
    double from = now();
    step = (int)i;
    NSArray *path = item[@"path"];
    if (path) for (NSUInteger k = 0; k < path.count; k++) later(seconds * k / path.count, ^{ fly(path[k]); });
    later(seconds, ^{
      step = -1;
      double until = now();
      Shares have = chipTime();
      CFDictionaryRef b = sample();
      NSDictionary *watts = power(a, b, until - from);
      if (a) CFRelease(a); if (b) CFRelease(b);
      later(0.08, ^{
        NSMutableDictionary *found = [summarise((int)i, item, from, until, watts) mutableCopy];
        found[@"ticks"] = @(([found[@"ticks"] longValue] - ticks) / (now() - from));
        found[@"hits"] = @(hits);
        found[@"own"] = @(have.own - had.own); found[@"others"] = @(have.others - had.others); found[@"desk"] = @(have.desk - had.desk);
        [results addObject:@YES]; keepLine(found);
        if ([item[@"shot"] boolValue]) picture(item[@"name"]);
        for (NSString *q in item[@"ask"]) askFlames(q);
        for (void (^u)(void) in undo.reverseObjectEnumerator) { [SCNTransaction begin]; SCNTransaction.disableActions = YES; u(); [SCNTransaction commit]; }
        printf("probe step %lu %s\n", (unsigned long)i, [item[@"name"] UTF8String]); fflush(stdout);
        runStep(i + 1);
      });
    });
  }); });
}
static id governor() {
  static id found; static bool looked = false;
  if (looked) return found;
  looked = true;
  char *list = (char *)get<void *>(object(field, "parts"), "entries", nullptr);
  if (!list) return nil;
  long n = *(long *)(list + 16);
  for (long i = 0; i < n && i < 64; i++) {
    id part = (__bridge id)*(void **)(list + 32 + 40 * i + 16);
    if ([NSStringFromClass(object_getClass(part)) hasSuffix:@"GovernorPart"]) found = object(part, "governor");
  }
  printf("probe %s\n", found ? "holds the governor at full quality" : "found no governor"); fflush(stdout);
  return found;
}
static void steadyQuality(bool first) {
  id g = getenv("PROBE_FREE") ? nil : governor();
  if (!g) return;
  ptrdiff_t at = spot(g, "stepper");
  if (at < 0 || spot(g, "fadeGoalQuality") < 0 || spot(g, "thermalMinTier") < 0) { printf("probe fault: the governor has changed, quality is not held\n"); fflush(stdout); exit(3); }
  char *step = (char *)(__bridge void *)g + at;
  put<long>(g, "thermalMinTier", 0);
  *(double *)(step + 24) = 0;
  if (!first && *(long *)step == 0) return;
  if (!first) { printf("probe fault: quality step %ld, set back\n", *(long *)step); fflush(stdout); }
  *(long *)step = 0;
  put<double>(g, "fadeStartQuality", 1); put<double>(g, "fadeGoalQuality", 1); put<float>(g, "fadeStartBias", 1); put<float>(g, "fadeGoalBias", 1); put<double>(g, "fadeElapsed", 0);
  if (!first) return;
  walk(view.scene.rootNode, ^(SCNNode *n) {
    if (n.light.castsShadow && [n.light.type isEqual:SCNLightTypeDirectional]) { printf("probe moon map %.0f, cascades %lu, samples %lu\n", n.light.shadowMapSize.width, (unsigned long)n.light.shadowCascadeCount, (unsigned long)n.light.shadowSampleCount); fflush(stdout); }
  });
}
static void hold(CFRunLoopTimerRef) {
  if (!game) {
    id d = app().delegate;
    if (![NSStringFromClass([d class]) hasSuffix:@".Game"]) return;
    game = d;
  }
  if (!taken) {
    if ((!get<void *>(game, "siege", nullptr) && !get<void *>(game, "muster", nullptr)) || get<double>(game, "speed", 1) != 2) return;
    if (get<double>(game, "elapsed", 0) <= 0) { put<uint8_t>(game, "paused", 0); return; }
    field = object(game, "field");
    view = (SCNView *)field;
    taken = true;
    NSWindow *w = view.window;
    w.level = NSNormalWindowLevel;
    printf("probe took over at clock %.2f\n", get<double>(game, "elapsed", -1)); fflush(stdout);
    put<uint8_t>(game, "paused", 1); put<uint8_t>(game, "filming", 0);
    steadyQuality(true);
    runStep(0);
  }
  steadyQuality(false);
  put<uint8_t>(game, "paused", playing ? 0 : 1);
  if (playing) put<double>(game, "speed", playSpeed);
}

static double woke;
static long wokeTick;
static void watch(CFRunLoopObserverRef, CFRunLoopActivity a, void *) {
  if (a == kCFRunLoopAfterWaiting) { woke = now(); usedAt = used(); wokeTick = taken ? get<long>(game, "frames", 0) : 0; }
  else if (a == kCFRunLoopBeforeWaiting && woke > 0) {
    double t = now() - woke;
    double idle = t - (used() - usedAt);
    if (step >= 0) { std::lock_guard<std::mutex> hold(gate); stalls.push_back(idle); busy.push_back({woke, t, step, get<long>(game, "frames", 0) != wokeTick}); }
    woke = 0;
  }
}

static id (*nextOne)(id, SEL);
static id onNext(id self, SEL s) {
  if (popping && ((CAMetalLayer *)self).framebufferOnly) ((CAMetalLayer *)self).framebufferOnly = NO;
  glass = self;
  double t = now(); id d = nextOne(self, s);
  if (step >= 0) { std::lock_guard<std::mutex> hold(gate); waits.push_back({t, now() - t, step, false}); }
  if (!d) return d;
  shownCount++;
  objc_setAssociatedObject([d texture], &shownKey, @YES, OBJC_ASSOCIATION_RETAIN);
  [(id<MTLDrawable>)d addPresentedHandler:^(id<MTLDrawable> x) {
    double at = x.presentedTime;
    std::lock_guard<std::mutex> hold(gate);
    if (step >= 0 && at > 0) { presents.push_back(at); ages.push_back(at - t); }
  }];
  return d;
}
static void hookEncoder(Class r) {
  *(IMP *)&draw1 = swap(r, @selector(drawPrimitives:vertexStart:vertexCount:), (IMP)onDraw1);
  *(IMP *)&draw2 = swap(r, @selector(drawPrimitives:vertexStart:vertexCount:instanceCount:), (IMP)onDraw2);
  *(IMP *)&draw3 = swap(r, @selector(drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:), (IMP)onDraw3);
  *(IMP *)&draw4 = swap(r, @selector(drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:), (IMP)onDraw4);
  *(IMP *)&draw5 = swap(r, @selector(drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:), (IMP)onDraw5);
  *(IMP *)&draw6 = swap(r, @selector(drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:baseVertex:baseInstance:), (IMP)onDraw6);
  *(IMP *)&oldLabel[0] = swap(r, @selector(setLabel:), (IMP)onLabel<0>);
  *(IMP *)&oldGroup = swap(r, @selector(pushDebugGroup:), (IMP)onGroup);
}
__attribute__((constructor)) static void begin() {
  @autoreleasepool {
    const char *planPath = getenv("PROBE_PLAN"), *out = getenv("PROBE_OUT");
    if (!planPath || !out) return;
    if (getenv("PROBE_SEED")) seedBase = strtoull(getenv("PROBE_SEED"), nullptr, 10);
    mach_timebase_info_data_t base; mach_timebase_info(&base);
    secondsPerTick = 1e-9 * base.numer / base.denom;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) if (_dyld_get_image_header(i)->filetype == MH_EXECUTE) { mainHeader = (const mach_header_64 *)_dyld_get_image_header(i); mainSlide = _dyld_get_image_vmaddr_slide(i); break; }
    if (!mainHeader) { fprintf(stderr, "probe: no program found\n"); return; }
    unsigned long size = 0; getsegmentdata(mainHeader, "__TEXT", &size); mainEnd = (uintptr_t)mainHeader + size;
    outPath = @(out);
    plan = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@(planPath)] options:0 error:nil];
    results = [NSMutableArray array];
    noted = getenv("PROBE_COMPILES") != nullptr;
    if (getenv("PROBE_PLAIN")) stamps = false;
    textures = [NSHashTable weakObjectsHashTable];
    buffers = [NSHashTable weakObjectsHashTable];
    gpu = MTLCreateSystemDefaultDevice();
    for (id<MTLCounterSet> s in gpu.counterSets) if ([s.name isEqual:MTLCommonCounterSetTimestamp]) clockSet = s;
    if (clockSet && stamps) for (int i = 0; i < 12; i++) {
      MTLCounterSampleBufferDescriptor *d = [MTLCounterSampleBufferDescriptor new];
      d.counterSet = clockSet; d.sampleCount = slots; d.storageMode = MTLStorageModeShared;
      NSError *e = nil;
      id<MTLCounterSampleBuffer> b = [gpu newCounterSampleBufferWithDescriptor:d error:&e];
      if (b) pool.push_back(b); else { fprintf(stderr, "probe: samples %s\n", e.description.UTF8String); break; }
    }
    id<MTLCommandQueue> q = [gpu newCommandQueue];
    id<MTLCommandBuffer> b = [q commandBuffer];
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:16 height:16 mipmapped:NO];
    td.usage = MTLTextureUsageRenderTarget;
    MTLRenderPassDescriptor *rd = [MTLRenderPassDescriptor renderPassDescriptor];
    rd.colorAttachments[0].texture = [gpu newTextureWithDescriptor:td];
    id<MTLRenderCommandEncoder> re = [b renderCommandEncoderWithDescriptor:rd]; Class rc = object_getClass(re); [re endEncoding];
    id<MTLComputeCommandEncoder> ce = [b computeCommandEncoder]; Class cc = object_getClass(ce); [ce endEncoding];
    id<MTLBlitCommandEncoder> be = [b blitCommandEncoder]; Class bc = object_getClass(be); [be endEncoding];
    Class buffer = object_getClass(b), device = object_getClass(gpu);
    [b commit];
    hookEncoder(rc);
    *(IMP *)&oldLabel[1] = swap(cc, @selector(setLabel:), (IMP)onLabel<1>);
    if (bc != cc) *(IMP *)&oldLabel[2] = swap(bc, @selector(setLabel:), (IMP)onLabel<2>);
    *(IMP *)&setWork = swap(cc, @selector(setComputePipelineState:), (IMP)onSetWork);
    *(IMP *)&makeWork2 = swap(device, @selector(newComputePipelineStateWithDescriptor:options:reflection:error:), (IMP)onWork2);
    *(IMP *)&makeWork3 = swap(device, @selector(newComputePipelineStateWithFunction:options:reflection:error:), (IMP)onWork3);
    *(IMP *)&spyTex = swap(cc, @selector(setTexture:atIndex:), (IMP)onSpyTex);
    *(IMP *)&spyBuf = swap(cc, @selector(setBuffer:offset:atIndex:), (IMP)onSpyBuf);
    *(IMP *)&spyMips = swap(bc, @selector(generateMipmapsForTexture:), (IMP)onSpyMips);
    *(IMP *)&spyCopy1 = swap(bc, @selector(copyFromBuffer:sourceOffset:toBuffer:destinationOffset:size:), (IMP)onSpyCopy1);
    *(IMP *)&spyCopy2 = swap(bc, @selector(copyFromBuffer:sourceOffset:sourceBytesPerRow:sourceBytesPerImage:sourceSize:toTexture:destinationSlice:destinationLevel:destinationOrigin:), (IMP)onSpyCopy2);
    *(IMP *)&makeWork = swap(device, @selector(newComputePipelineStateWithFunction:error:), (IMP)onWork);
    *(IMP *)&dispatch1 = swap(cc, @selector(dispatchThreadgroups:threadsPerThreadgroup:), (IMP)onDispatch1);
    *(IMP *)&dispatch2 = swap(cc, @selector(dispatchThreads:threadsPerThreadgroup:), (IMP)onDispatch2);
    *(IMP *)&makeRender = swap(buffer, @selector(renderCommandEncoderWithDescriptor:), (IMP)onRender);
    *(IMP *)&makeCompute = swap(buffer, @selector(computeCommandEncoderWithDescriptor:), (IMP)onComputeDescriptor);
    swap(buffer, @selector(computeCommandEncoder), (IMP)onCompute);
    swap(buffer, @selector(computeCommandEncoderWithDispatchType:), (IMP)onComputeType);
    *(IMP *)&makeBlit = swap(buffer, @selector(blitCommandEncoderWithDescriptor:), (IMP)onBlitDescriptor);
    swap(buffer, @selector(blitCommandEncoder), (IMP)onBlit);
    *(IMP *)&oldCommit = swap(buffer, @selector(commit), (IMP)onCommit);
    *(IMP *)&newTexture = swap(device, @selector(newTextureWithDescriptor:), (IMP)onTexture);
    *(IMP *)&newBuffer = swap(device, @selector(newBufferWithLength:options:), (IMP)onBuffer);
    *(IMP *)&newBytes = swap(device, @selector(newBufferWithBytes:length:options:), (IMP)onBytes);
    *(IMP *)&makePipeA = swap(device, @selector(newRenderPipelineStateWithDescriptor:error:), (IMP)onPipe1);
    *(IMP *)&makePipeB = swap(device, @selector(newRenderPipelineStateWithDescriptor:options:reflection:error:), (IMP)onPipe2);
    *(IMP *)&makePipeC = swap(device, @selector(newRenderPipelineStateWithDescriptor:completionHandler:), (IMP)onPipe3);
    *(IMP *)&libraryB = swap(device, @selector(newLibraryWithSource:options:completionHandler:), (IMP)onLibrary2);
    *(IMP *)&library1 = swap(device, @selector(newLibraryWithSource:options:error:), (IMP)onLibrary1);
    *(IMP *)&nextOne = swap(CAMetalLayer.class, @selector(nextDrawable), (IMP)onNext);
    *(IMP *)&oldSnapshot = swap(SCNView.class, @selector(snapshot), (IMP)emptySnapshot);
    *(IMP *)&oldTiff = swap(NSImage.class, @selector(TIFFRepresentation), (IMP)noTiff);
    *(IMP *)&oldTerminate = swap(NSApplication.class, @selector(terminate:), (IMP)keepAlive);
    CFRunLoopObserverRef o = CFRunLoopObserverCreate(nullptr, kCFRunLoopAfterWaiting | kCFRunLoopBeforeWaiting, true, INT_MAX, watch, nullptr);
    CFRunLoopAddObserver(CFRunLoopGetMain(), o, kCFRunLoopCommonModes);
    CFRunLoopTimerRef t = CFRunLoopTimerCreateWithHandler(nullptr, CFAbsoluteTimeGetCurrent() + 0.5, 1.0 / 240, 0, 0, ^(CFRunLoopTimerRef x) { hold(x); });
    CFRunLoopAddTimer(CFRunLoopGetMain(), t, kCFRunLoopCommonModes);
  }
}

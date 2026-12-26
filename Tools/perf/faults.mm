#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
static NSString *folder;
static void tell(NSString *what, NSString *text, NSError *e) {
  static int n = 0;
  @synchronized (folder) {
    int k = n++;
    fprintf(stderr, "fault %d: %s: %s\n", k, what.UTF8String, [[e.localizedDescription substringToIndex:MIN((NSUInteger)700, e.localizedDescription.length)] UTF8String]);
    if (text) [text writeToFile:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"fault-%d.metal", k]] atomically:NO encoding:NSUTF8StringEncoding error:nil];
  }
}
static void save(NSString *text, MTLCompileOptions *o, double took) {
  static const char *where = getenv("FAULTS_DUMP");
  static double start = CFAbsoluteTimeGetCurrent();
  static int n = 0;
  if (!where || text.length < 60000) return;
  @synchronized (folder) {
    int k = n++;
    printf("faults: library %d at %.2f s took %.0f ms, %lu letters\n", k, CFAbsoluteTimeGetCurrent() - start, took * 1000, (unsigned long)text.length); fflush(stdout);
    NSMutableString *head = [NSMutableString string];
    for (NSString *m in [o.preprocessorMacros.allKeys sortedArrayUsingSelector:@selector(compare:)]) [head appendFormat:@"// %@ = %@\n", m, o.preprocessorMacros[m]];
    [[head stringByAppendingString:text] writeToFile:[NSString stringWithFormat:@"%s/lib-%03d.metal", where, k] atomically:NO encoding:NSUTF8StringEncoding error:nil];
  }
}
static id (*libNow)(id, SEL, NSString *, MTLCompileOptions *, NSError **);
static id onLibNow(id me, SEL s, NSString *x, MTLCompileOptions *o, NSError **e) {
  NSError *mine = nil; double t = CFAbsoluteTimeGetCurrent(); id r = libNow(me, s, x, o, &mine); save(x, o, CFAbsoluteTimeGetCurrent() - t); if (e) *e = mine; if (!r) tell(@"library", x, mine); return r;
}
static void (*libLater)(id, SEL, NSString *, MTLCompileOptions *, id);
static void onLibLater(id me, SEL s, NSString *x, MTLCompileOptions *o, void (^done)(id, NSError *)) {
  NSString *text = [x copy]; save(text, o, 0);
  libLater(me, s, x, o, ^(id l, NSError *e) { if (!l) tell(@"library", text, e); done(l, e); });
}
static NSString *words(MTLRenderPipelineDescriptor *d) { return [NSString stringWithFormat:@"pipeline %@, %@ and %@, samples %lu", d.label, d.vertexFunction.name, d.fragmentFunction.name, (unsigned long)d.rasterSampleCount]; }
static id (*pipeNow)(id, SEL, MTLRenderPipelineDescriptor *, NSError **);
static id onPipeNow(id me, SEL s, MTLRenderPipelineDescriptor *d, NSError **e) {
  NSError *mine = nil; id r = pipeNow(me, s, d, &mine); if (e) *e = mine; if (!r) tell(words(d), nil, mine); return r;
}
static id (*pipeMore)(id, SEL, MTLRenderPipelineDescriptor *, MTLPipelineOption, void *, NSError **);
static id onPipeMore(id me, SEL s, MTLRenderPipelineDescriptor *d, MTLPipelineOption o, void *p, NSError **e) {
  NSError *mine = nil; id r = pipeMore(me, s, d, o, p, &mine); if (e) *e = mine; if (!r) tell(words(d), nil, mine); return r;
}
static void (*pipeLater)(id, SEL, MTLRenderPipelineDescriptor *, id);
static void onPipeLater(id me, SEL s, MTLRenderPipelineDescriptor *d, void (^done)(id, NSError *)) {
  NSString *w = words(d);
  pipeLater(me, s, d, ^(id p, NSError *e) { if (!p) tell(w, nil, e); done(p, e); });
}
static void (*pipeLaterMore)(id, SEL, MTLRenderPipelineDescriptor *, MTLPipelineOption, id);
static void onPipeLaterMore(id me, SEL s, MTLRenderPipelineDescriptor *d, MTLPipelineOption o, void (^done)(id, id, NSError *)) {
  NSString *w = words(d);
  pipeLaterMore(me, s, d, o, ^(id p, id r, NSError *e) { if (!p) tell(w, nil, e); done(p, r, e); });
}
template <typename T> static void hook(Class c, SEL s, T &old, IMP mine) {
  Method m = class_getInstanceMethod(c, s);
  if (!m) return;
  old = (T)method_getImplementation(m);
  method_setImplementation(m, mine);
}
static void homeless(id me, SEL s, id set) { static bool told; if (!told) { told = true; fprintf(stderr, "faults: residency set refused\n"); } }
__attribute__((constructor)) static void begin() {
  const char *where = getenv("FAULTS_OUT");
  if (!where) return;
  folder = @(where);
  Class c = object_getClass(MTLCreateSystemDefaultDevice());
  hook(c, @selector(newLibraryWithSource:options:error:), libNow, (IMP)onLibNow);
  hook(c, @selector(newLibraryWithSource:options:completionHandler:), libLater, (IMP)onLibLater);
  hook(c, @selector(newRenderPipelineStateWithDescriptor:error:), pipeNow, (IMP)onPipeNow);
  hook(c, @selector(newRenderPipelineStateWithDescriptor:options:reflection:error:), pipeMore, (IMP)onPipeMore);
  hook(c, @selector(newRenderPipelineStateWithDescriptor:completionHandler:), pipeLater, (IMP)onPipeLater);
  hook(c, @selector(newRenderPipelineStateWithDescriptor:options:completionHandler:), pipeLaterMore, (IMP)onPipeLaterMore);
  if (getenv("FAULTS_NOHOME")) {
    Method m = class_getInstanceMethod(object_getClass([MTLCreateSystemDefaultDevice() newCommandQueue]), @selector(addResidencySet:));
    if (m) method_setImplementation(m, (IMP)homeless);
  }
  fprintf(stderr, "faults: watching\n");
}

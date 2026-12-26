import AppKit
import Metal
import MetalFX
import QuartzCore
import SceneKit
import simd

private let presentShader = """
#include <metal_stdlib>
using namespace metal;

struct Sheet { float4 position [[position]]; float2 uv; };
struct Grade { float peak; float knee; float shoulder; float grain; float calm; };

vertex Sheet presentSheet(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    Sheet s;
    s.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    s.uv = float2(p.x, 1.0 - p.y);
    return s;
}

fragment float4 presentTone(Sheet s [[stage_in]], constant Grade &g [[buffer(0)]], texture2d<float> image [[texture(0)]], texture2d<float> plain [[texture(1)]]) {
    constexpr sampler smooth(coord::normalized, address::clamp_to_edge, filter::linear);
    float3 c = max(image.sample(smooth, s.uv).rgb, 0.0);
    if (g.calm > 0.0) c = mix(c, max(plain.sample(smooth, s.uv).rgb, 0.0), g.calm);
    float top = max(c.r, max(c.g, c.b));
    if (g.shoulder > 0.5 && top > g.knee) {
        float room = max(g.peak - g.knee, 0.001);
        c *= (g.knee + room * (1.0 - exp((g.knee - top) / room))) / top;
    }
    c = min(c, g.peak);
    float noise = fract(52.9829189 * fract(dot(s.position.xy, float2(0.06711056, 0.00583715)))) - 0.5;
    float3 slope = 2.4 * pow(max(c, 0.0005), 0.5833);
    return float4(max(c + noise * g.grain * slope, 0.0), 1.0);
}

kernel void presentAdd(texture2d<float> image [[texture(0)]], texture2d<float, access::read_write> sum [[texture(1)]],
                       texture2d<float, access::write> mean [[texture(2)]], constant float &share [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float4 c = image.read(id);
    if (share < 1.0) c = mix(sum.read(id), c, share);
    sum.write(c, id);
    mean.write(c, id);
}
"""

private struct Grade {
  var peak: Float
  var knee: Float
  var shoulder: Float
  var grain: Float
  var calm: Float
}

final class PresentKit {
  let device: MTLDevice
  let queue: MTLCommandQueue
  private let extended: MTLRenderPipelineState
  private let standard: MTLRenderPipelineState
  let adding: MTLComputePipelineState

  init?(device: MTLDevice) {
    self.device = device
    guard let queue = device.makeCommandQueue(),
      let library = try? device.makeLibrary(source: presentShader, options: nil)
    else { return nil }
    self.queue = queue
    func build(_ format: MTLPixelFormat) -> MTLRenderPipelineState? {
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = library.makeFunction(name: "presentSheet")
      d.fragmentFunction = library.makeFunction(name: "presentTone")
      d.colorAttachments[0].pixelFormat = format
      return try? device.makeRenderPipelineState(descriptor: d)
    }
    guard let a = build(.rgba16Float), let b = build(.bgra8Unorm_srgb),
      let f = library.makeFunction(name: "presentAdd"), let adding = try? device.makeComputePipelineState(function: f)
    else { return nil }
    self.adding = adding
    extended = a
    standard = b
  }

  func state(_ format: MTLPixelFormat) -> MTLRenderPipelineState { format == .rgba16Float ? extended : standard }
}

final class PresentStill {
  static let pictures = 64
  private let sum: MTLTexture
  let mean: MTLTexture
  private(set) var count = 0

  init?(device: MTLDevice, width: Int, height: Int) {
    func texture(_ format: MTLPixelFormat) -> MTLTexture? {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
      d.usage = [.shaderRead, .shaderWrite]
      d.storageMode = .private
      return device.makeTexture(descriptor: d)
    }
    guard let sum = texture(.rgba32Float), let mean = texture(.rgba16Float) else { return nil }
    self.sum = sum
    self.mean = mean
  }

  static func shift(_ index: Int, spread: Double = 0.5) -> SIMD2<Double> {
    guard index > 0 else { return .zero }
    let k = Double(index)
    let x = 0.5 + k * 0.7548776662466927, y = 0.5 + k * 0.5698402909980532
    return SIMD2(x - x.rounded(.down) - 0.5, y - y.rounded(.down) - 0.5) * spread
  }

  func add(_ picture: MTLTexture, _ kit: PresentKit, in commands: MTLCommandBuffer) {
    guard let e = commands.makeComputeCommandEncoder() else { return }
    count += 1
    var share = 1 / Float(count)
    e.setComputePipelineState(kit.adding)
    e.setTextures([picture, sum, mean], range: 0..<3)
    e.setBytes(&share, length: 4, index: 0)
    e.dispatchThreads(MTLSize(width: mean.width, height: mean.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 32, height: 16, depth: 1))
    e.endEncoding()
  }
}

final class PresentStage {
  struct Shape: Hashable {
    var width: Int
    var height: Int
    var scale: Double
    var samples = 1
    var deep = false
    var sharpened = true
    var format = MTLPixelFormat.rgba16Float
    var processing = MTLFXSpatialScalerColorProcessingMode.hdr
  }

  let shape: Shape
  let color: MTLTexture
  let depth: MTLTexture?
  let graded: MTLTexture?
  let upscaled: MTLTexture?
  private let scaler: MTLFXSpatialScaler?
  private let viewport: CGRect
  private let pass = MTLRenderPassDescriptor()
  private let livePass = MTLRenderPassDescriptor()

  init?(device: MTLDevice, shape: Shape, reuse: MTLTexture? = nil) {
    self.shape = shape
    let w = max(1, Int((Double(shape.width) * shape.scale).rounded()))
    let h = max(1, Int((Double(shape.height) * shape.scale).rounded()))
    viewport = CGRect(x: 0, y: 0, width: w, height: h)
    func texture(_ format: MTLPixelFormat, _ w: Int, _ h: Int, _ usage: MTLTextureUsage, _ storage: MTLStorageMode, _ samples: Int = 1) -> MTLTexture? {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
      d.usage = usage
      d.storageMode = storage
      if samples > 1 {
        d.textureType = .type2DMultisample
        d.sampleCount = samples
      }
      return device.makeTexture(descriptor: d)
    }
    var made: MTLFXSpatialScaler?
    if shape.sharpened, w < shape.width || h < shape.height, MTLFXSpatialScalerDescriptor.supportsDevice(device) {
      let d = MTLFXSpatialScalerDescriptor()
      d.colorTextureFormat = shape.format
      d.outputTextureFormat = shape.format
      d.inputWidth = w
      d.inputHeight = h
      d.outputWidth = shape.width
      d.outputHeight = shape.height
      d.colorProcessingMode = shape.processing
      made = d.makeSpatialScaler(device: device)
    }
    guard let color = texture(shape.format, w, h, [.renderTarget, .shaderRead, made?.colorTextureUsage ?? []], .private),
      let near = texture(.depth32Float, w, h, shape.deep && shape.samples == 1 ? [.renderTarget, .shaderRead] : .renderTarget, shape.deep && shape.samples == 1 ? .private : .memoryless, shape.samples)
    else { return nil }
    self.color = color
    var kept: MTLTexture?
    if shape.deep {
      kept = shape.samples == 1 ? near : texture(.depth32Float, w, h, [.renderTarget, .shaderRead], .private)
      guard kept != nil else { return nil }
    }
    depth = kept
    graded = shape.deep && made != nil ? texture(shape.format, w, h, [.renderTarget, .shaderRead, made?.colorTextureUsage ?? []], .private) : nil
    scaler = made
    if let made {
      let fits = reuse.map {
        $0.width == shape.width && $0.height == shape.height && $0.pixelFormat == shape.format
          && $0.usage.isSuperset(of: made.outputTextureUsage)
      }
      upscaled = fits == true ? reuse : texture(shape.format, shape.width, shape.height, [.shaderRead, made.outputTextureUsage], .private)
      guard upscaled != nil else { return nil }
      made.colorTexture = graded ?? color
      made.outputTexture = upscaled
      made.inputContentWidth = w
      made.inputContentHeight = h
    } else {
      upscaled = nil
    }
    let paint = pass.colorAttachments[0]!
    if shape.samples > 1 {
      guard let many = texture(shape.format, w, h, .renderTarget, .memoryless, shape.samples) else { return nil }
      paint.texture = many
      paint.resolveTexture = color
      paint.storeAction = .multisampleResolve
    } else {
      paint.texture = color
      paint.storeAction = .store
    }
    paint.loadAction = .clear
    paint.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    pass.depthAttachment.texture = near
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.storeAction = !shape.deep ? .dontCare : shape.samples > 1 ? .multisampleResolve : .store
    if shape.deep && shape.samples > 1 {
      pass.depthAttachment.resolveTexture = kept
      pass.depthAttachment.depthResolveFilter = .sample0
    }
  }

  private var backing: NSColor?

  func draw(_ renderer: SCNRenderer, at time: Double?, shift: SIMD2<Double> = .zero, in commands: MTLCommandBuffer) {
    let viewport = self.viewport.offsetBy(dx: shift.x, dy: shift.y)
    pass.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
    let behind = renderer.scene?.background.contents as? NSColor
    if behind !== backing {
      backing = behind
      let c = behind?.usingColorSpace(.extendedSRGB)?.cgColor.converted(to: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 1]
      pass.colorAttachments[0].clearColor = MTLClearColor(red: c[0], green: c[1], blue: c[2], alpha: 1)
    }
    if let time {
      renderer.render(atTime: time, viewport: viewport, commandBuffer: commands, passDescriptor: pass)
    } else {
      renderer.render(withViewport: viewport, commandBuffer: commands, passDescriptor: pass)
    }
  }

  static let calm = CommandLine.arguments.first { $0.hasPrefix("--calm=") }.flatMap { Float($0.dropFirst(7)) } ?? 0.5

  func upscale(in commands: MTLCommandBuffer) { scaler?.encode(commandBuffer: commands) }

  func tone(_ kit: PresentKit, from picture: MTLTexture? = nil, to target: MTLTexture, peak: Double, shoulder: Bool, in commands: MTLCommandBuffer) {
    let shared = target.storageMode == .shared
    let tonePass = shared ? MTLRenderPassDescriptor() : livePass
    tonePass.colorAttachments[0].texture = target
    tonePass.colorAttachments[0].loadAction = .dontCare
    tonePass.colorAttachments[0].storeAction = .store
    defer { tonePass.colorAttachments[0].texture = nil }
    guard let e = commands.makeRenderCommandEncoder(descriptor: tonePass) else { return }
    var grade = Grade(peak: Float(peak), knee: 0.8, shoulder: shoulder ? 1 : 0, grain: target.pixelFormat == .rgba16Float ? 0 : 1 / 255, calm: upscaled == nil ? 0 : Self.calm)
    e.setRenderPipelineState(kit.state(target.pixelFormat))
    e.setFragmentTexture(upscaled ?? picture ?? color, index: 0)
    e.setFragmentTexture(graded ?? color, index: 1)
    e.setFragmentBytes(&grade, length: MemoryLayout<Grade>.stride, index: 0)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.endEncoding()
  }
}

private final class Pulse: NSObject {
  weak var owner: Presenter?
  private var link: CADisplayLink?
  private var finished = false
  private(set) var thread: Thread!

  override init() {
    super.init()
    thread = Thread { [unowned self] in self.run() }
    thread.name = "Vesper presenter"
    thread.qualityOfService = .userInteractive
    thread.start()
  }

  private func run() {
    let keep = Port()
    RunLoop.current.add(keep, forMode: .default)
    while !finished { autoreleasepool { _ = RunLoop.current.run(mode: .default, before: .distantFuture) } }
  }

  func follow(_ next: CADisplayLink?) {
    perform(#selector(swap(_:)), on: thread, with: next, waitUntilDone: false)
  }

  func finish() { perform(#selector(stop), on: thread, with: nil, waitUntilDone: false) }

  @objc private func swap(_ next: CADisplayLink?) {
    link?.invalidate()
    link = next
    next?.add(to: .current, forMode: .default)
  }

  @objc private func stop() {
    swap(nil)
    finished = true
  }

  @objc func beat(_ link: CADisplayLink) { owner?.frame(link.targetTimestamp) }
}

class Presenter: NSView {
  enum Tone { case automatic, shoulder, passthrough }

  let device: MTLDevice?
  let renderer: SCNRenderer
  let kit: PresentKit
  private struct Wish {
    var scene: SCNScene?
    var pointOfView: SCNNode?
    weak var delegate: SCNSceneRendererDelegate?
    var lighting = false
    var playing = false
    var tone = Tone.automatic
    var antialiasing = SCNAntialiasingMode.multisampling4X
    var chain: PresentChain?
    var pace = 1.0
    var stamp = 0.0
    var touches = 0
    var rests = false
    var scale = 1.0
    var size = CGSize.zero
    var limit = 1.0
    var visible = false
    var resizing = false
    var time = 1.0
    var dirty = true
    var spent = 0.0
    var timed: ((Double) -> Void)?
    var built = 0
    var tap: ((MTLCommandBuffer, MTLTexture) -> Void)?
  }

  private let metal = CAMetalLayer()
  private let drawing = NSLock()
  private let state = NSLock()
  private let slots = DispatchSemaphore(value: 2)
  private let pulse = Pulse()
  private var wish = Wish()
  private var link: CADisplayLink?
  private var watch: Timer?
  private var watchers = [NSObjectProtocol]()
  private var stages = [PresentStage]()
  private var shown = 1.0
  private var still: PresentStill?
  private var stood: (eye: simd_float4x4, lens: SCNMatrix4, touches: Int)?
  private lazy var finished: MTLCommandBufferHandler = { [weak self, slots] done in
    slots.signal()
    guard let self else { return }
    let spent = (done.gpuEndTime - done.gpuStartTime) * 1000
    let timed = self.state.withLock {
      self.wish.spent = spent
      return self.wish.timed
    }
    timed?(spent)
  }

  var commandQueue: MTLCommandQueue? { kit.queue }
  var colorPixelFormat: MTLPixelFormat { metal.pixelFormat }
  var gpuMilliseconds: Double { read(\.spent) }
  var timed: ((Double) -> Void)? {
    get { read(\.timed) }
    set { state.withLock { wish.timed = newValue } }
  }
  var headroom: Double { read(\.limit) }
  var stagesBuilt: Int { read(\.built) }
  var tap: ((MTLCommandBuffer, MTLTexture) -> Void)? {
    get { read(\.tap) }
    set { change { $0.tap = newValue } }
  }
  var scene: SCNScene? {
    get { read(\.scene) }
    set { change { $0.scene = newValue } }
  }
  var pointOfView: SCNNode? {
    get { read(\.pointOfView) }
    set { change { $0.pointOfView = newValue } }
  }
  var delegate: SCNSceneRendererDelegate? {
    get { read(\.delegate) }
    set { change { $0.delegate = newValue } }
  }
  var autoenablesDefaultLighting: Bool {
    get { read(\.lighting) }
    set { change { $0.lighting = newValue } }
  }
  var isPlaying: Bool {
    get { read(\.playing) }
    set { change { $0.playing = newValue } }
  }
  var tone: Tone {
    get { read(\.tone) }
    set { change { $0.tone = newValue } }
  }
  var antialiasingMode: SCNAntialiasingMode {
    get { read(\.antialiasing) }
    set { change { $0.antialiasing = newValue } }
  }
  var chain: PresentChain? {
    get { read(\.chain) }
    set { change { $0.chain = newValue } }
  }
  var timePace: Double {
    get { read(\.pace) }
    set { change { $0.pace = max(0, newValue) } }
  }
  var restsWhenStill: Bool {
    get { read(\.rests) }
    set { change { $0.rests = newValue } }
  }
  var stillPictures: Int { drawing.withLock { still?.count ?? 0 } }
  func touch() { change { _ in } }
  private(set) static weak var live: Presenter?
  var internalScale: Double {
    get { read(\.scale) }
    set { change { $0.scale = min(1, max(0.5, newValue)) } }
  }
  var sceneTime: Double {
    get { read(\.time) }
    set { change { $0.time = newValue } }
  }
  var preferredFramesPerSecond = 60 { didSet { pace() } }
  var allowsExtendedRange = true { didSet { inspectScreen() } }
  var wideColors = false { didSet { inspectScreen() } }

  init(frame: NSRect, options: [String: Any]?) {
    guard let device = MTLCreateSystemDefaultDevice(), let kit = PresentKit(device: device) else {
      fatalError("Presenter needs a Metal device")
    }
    self.device = device
    self.kit = kit
    renderer = SCNRenderer(device: device, options: nil)
    super.init(frame: frame)
    wantsLayer = true
    layerContentsRedrawPolicy = .never
    layerContentsPlacement = .scaleAxesIndependently
    pulse.owner = self
    Presenter.live = self
    measure()
  }

  override convenience init(frame: NSRect) { self.init(frame: frame, options: nil) }

  required init?(coder: NSCoder) { fatalError("Presenter is built in code") }

  deinit {
    watch?.invalidate()
    watchers.forEach(NotificationCenter.default.removeObserver)
    pulse.finish()
  }

  override var isOpaque: Bool { true }

  override func makeBackingLayer() -> CALayer {
    metal.device = device
    metal.pixelFormat = .rgba16Float
    metal.colorspace = CGColorSpace(name: wideColors ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.extendedLinearSRGB)
    metal.framebufferOnly = true
    metal.maximumDrawableCount = 3
    metal.isOpaque = true
    return metal
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    measure()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    measure()
    inspectScreen()
  }

  override func viewWillStartLiveResize() {
    super.viewWillStartLiveResize()
    change { $0.resizing = true }
  }

  override func viewDidEndLiveResize() {
    super.viewDidEndLiveResize()
    change { $0.resizing = false }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    watchers.forEach(NotificationCenter.default.removeObserver)
    watchers = []
    watch?.invalidate()
    watch = nil
    link = window == nil ? nil : displayLink(target: pulse, selector: #selector(Pulse.beat(_:)))
    pace()
    pulse.follow(link)
    guard let window else {
      change { $0.visible = false }
      return
    }
    func listen(_ name: Notification.Name, _ object: Any?) {
      watchers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in self?.inspectScreen() })
    }
    listen(NSWindow.didChangeOcclusionStateNotification, window)
    listen(NSWindow.didChangeScreenNotification, window)
    listen(NSApplication.didChangeScreenParametersNotification, nil)
    let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.inspectScreen() }
    RunLoop.main.add(timer, forMode: .common)
    watch = timer
    measure()
    inspectScreen()
  }

  func snapshot() -> NSImage {
    let blank = NSImage(size: bounds.size)
    guard drawing.lock(before: Date(timeIntervalSinceNow: 1)) else { return blank }
    let arrived = DispatchSemaphore(value: 0)
    let now = state.withLock { wish }
    guard let shot = shoot(now, arrived) else {
      drawing.unlock()
      return blank
    }
    drawing.unlock()
    guard arrived.wait(timeout: .now() + 2) == .success, shot.commands.status == .completed, let image = Presenter.picture(shot.target, wide: wideColors) else { return blank }
    return NSImage(cgImage: image, size: bounds.size)
  }

  private func shoot(_ now: Wish, _ arrived: DispatchSemaphore) -> (target: MTLTexture, commands: MTLCommandBuffer)? {
    guard let stage = stage(now) else { return nil }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: stage.shape.width, height: stage.shape.height, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]
    d.storageMode = .shared
    guard let target = kit.device.makeTexture(descriptor: d), let commands = kit.queue.makeCommandBuffer() else { return nil }
    commands.addCompletedHandler { _ in arrived.signal() }
    adopt(now)
    stage.draw(renderer, at: now.time, in: commands)
    finish(stage, now, from: stage.color, peak: 1, in: commands) { target }
    commands.commit()
    return (target, commands)
  }

  static func picture(_ texture: MTLTexture, wide: Bool = false) -> CGImage? {
    let row = texture.width * 4
    var data = Data(count: row * texture.height)
    data.withUnsafeMutableBytes {
      texture.getBytes($0.baseAddress!, bytesPerRow: row, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
    }
    guard let space = CGColorSpace(name: wide ? CGColorSpace.displayP3 : CGColorSpace.sRGB), let provider = CGDataProvider(data: data as CFData) else { return nil }
    let layout = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    return CGImage(
      width: texture.width, height: texture.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: space,
      bitmapInfo: layout, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  fileprivate func frame(_ time: Double) {
    guard slots.wait(timeout: .now() + 0.25) == .success else { return }
    drawing.lock()
    let now: Wish? = state.withLock {
      guard wish.visible, wish.playing || wish.dirty else { return nil }
      if wish.playing, wish.stamp > 0 { wish.time += min(0.1, max(0, time - wish.stamp)) * wish.pace }
      wish.stamp = time
      wish.dirty = false
      return wish
    }
    guard let now, let stage = stage(now), let still = rest(now, stage), let commands = kit.queue.makeCommandBuffer() else {
      drawing.unlock()
      slots.signal()
      return
    }
    shown += (now.limit - shown) * (now.limit < shown ? 0.4 : 0.06)
    if abs(shown - now.limit) < 0.002 { shown = now.limit }
    let peak = shown
    let picture = still.adder?.mean ?? stage.color
    commands.addCompletedHandler(finished)
    adopt(now)
    stage.draw(renderer, at: now.time, shift: PresentStill.shift(still.adder?.count ?? 0), in: commands)
    still.adder?.add(stage.color, kit, in: commands)
    drawing.unlock()
    var drawable: CAMetalDrawable?
    finish(stage, now, from: picture, peak: peak, in: commands) {
      drawable = metal.nextDrawable()
      return drawable?.texture
    }
    if let drawable {
      now.tap?(commands, drawable.texture)
      commands.present(drawable)
    }
    commands.commit()
  }

  private func rest(_ now: Wish, _ stage: PresentStage) -> (adder: PresentStill?, Void)? {
    guard now.rests, now.playing, now.pace == 0, stage.upscaled == nil, stage.color.pixelFormat == .rgba16Float,
      let eye = now.pointOfView, let camera = eye.camera
    else {
      still = nil
      stood = nil
      return (nil, ())
    }
    let place = eye.simdWorldTransform, lens = camera.projectionTransform
    if let stood, simd_equal(stood.eye, place), SCNMatrix4EqualToMatrix4(stood.lens, lens), stood.touches == now.touches, shown == now.limit {
      if let still, still.mean.width == stage.color.width, still.mean.height == stage.color.height {
        return still.count < PresentStill.pictures ? (still, ()) : nil
      }
      still = PresentStill(device: kit.device, width: stage.color.width, height: stage.color.height)
      return (still, ())
    }
    stood = (place, lens, now.touches)
    still = nil
    return (nil, ())
  }

  private func finish(_ stage: PresentStage, _ now: Wish, from picture: MTLTexture, peak: Double, in commands: MTLCommandBuffer, to target: () -> MTLTexture?) {
    if let chain = now.chain, let depth = stage.depth {
      guard let graded = stage.graded else {
        chain.run(color: picture, depth: depth, in: commands, last: target)
        return
      }
      chain.run(color: picture, depth: depth, in: commands) { graded }
    }
    stage.upscale(in: commands)
    guard let screen = target() else { return }
    stage.tone(kit, from: picture, to: screen, peak: screen.pixelFormat == .rgba16Float ? peak : 1, shoulder: now.chain == nil && shoulder(now), in: commands)
  }

  private func adopt(_ now: Wish) {
    if renderer.scene !== now.scene { renderer.scene = now.scene }
    if renderer.pointOfView !== now.pointOfView { renderer.pointOfView = now.pointOfView }
    if renderer.delegate !== now.delegate { renderer.delegate = now.delegate }
    if renderer.autoenablesDefaultLighting != now.lighting { renderer.autoenablesDefaultLighting = now.lighting }
  }

  private func shoulder(_ now: Wish) -> Bool {
    switch now.tone {
    case .shoulder: return true
    case .passthrough: return false
    case .automatic: return now.pointOfView?.camera?.technique == nil
    }
  }

  private func read<T>(_ path: KeyPath<Wish, T>) -> T { state.withLock { wish[keyPath: path] } }

  private func change(_ edit: (inout Wish) -> Void) {
    state.withLock {
      edit(&wish)
      wish.dirty = true
      wish.touches += 1
    }
  }

  private func stage(_ now: Wish) -> PresentStage? {
    let w = Int(now.size.width), h = Int(now.size.height)
    guard w > 0, h > 0 else { return nil }
    let samples: Int
    switch now.antialiasing {
    case .none: samples = 1
    case .multisampling2X: samples = 2
    default: samples = 4
    }
    let shape = PresentStage.Shape(width: w, height: h, scale: now.scale, samples: samples, deep: now.chain != nil, sharpened: !now.resizing)
    if let kept = stages.first(where: { $0.shape == shape }) { return kept }
    stages.removeAll { $0.shape.width != w || $0.shape.height != h || $0.shape.sharpened == now.resizing }
    if stages.count > 2 { stages.removeFirst() }
    guard let made = PresentStage(device: kit.device, shape: shape, reuse: stages.lazy.compactMap(\.upscaled).first) else { return nil }
    stages.append(made)
    state.withLock { wish.built += 1 }
    return made
  }

  private func measure() {
    let real = convertToBacking(bounds).size
    let next = CGSize(width: real.width.rounded(), height: real.height.rounded())
    metal.contentsScale = window?.backingScaleFactor ?? metal.contentsScale
    guard next.width > 0, next.height > 0 else { return }
    metal.drawableSize = next
    change { $0.size = next }
  }

  private func inspectScreen() {
    let screen = window?.screen
    let able = allowsExtendedRange && (screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1.05
    let format: MTLPixelFormat = able ? .rgba16Float : .bgra8Unorm_srgb
    if metal.pixelFormat != format || metal.wantsExtendedDynamicRangeContent != able {
      metal.pixelFormat = format
      metal.wantsExtendedDynamicRangeContent = able
    }
    let space = CGColorSpace(name: wideColors ? (able ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.displayP3) : (able ? CGColorSpace.extendedLinearSRGB : CGColorSpace.sRGB))
    if metal.colorspace != space { metal.colorspace = space }
    let next = able ? min(8, max(1, Double(screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1))) : 1
    let seen = window?.occlusionState.contains(.visible) ?? false
    state.withLock {
      if next != wish.limit || seen != wish.visible { wish.dirty = true }
      wish.limit = next
      wish.visible = seen
    }
  }

  private func pace() {
    let rate = Float(max(1, preferredFramesPerSecond))
    link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
  }
}

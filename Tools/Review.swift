import AVFoundation
import Cocoa
import Metal
import SceneKit

private var held: MTLTexture?
private let whole = ["--full", "--bench", "--range", "--film"].contains { CommandLine.arguments.contains($0) }

private final class Stage {
  let device = MTLCreateSystemDefaultDevice()!
  let queue: MTLCommandQueue
  let field = Field(frame: NSRect(x: 0, y: 0, width: 1512, height: 982), options: nil)
  let renderer: SCNRenderer
  let lens: Lens
  let color, shared, float, depth: MTLTexture
  let w = Stage.wide, h = Stage.high
  static let wide = whole ? 3024 : 1512, high = whole ? 1964 : 982
  var clock = 100.0, elapsed = 0.0
  var battle = Battle(attacker: true, difficulty: 1)
  var guns = Artillery(), foe = Commander(), shell = 24.0, seen = 0.0

  static func texture(_ device: MTLDevice, _ format: MTLPixelFormat, _ mode: MTLStorageMode) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: high, mipmapped: false)
    d.usage = format == .depth32Float ? .renderTarget : [.renderTarget, .shaderRead, .shaderWrite]
    if format == .bgra8Unorm_srgb { d.usage = [.renderTarget, .shaderRead] }
    d.storageMode = mode
    return device.makeTexture(descriptor: d)!
  }

  init() {
    queue = device.makeCommandQueue()!
    field.setup()
    field.isPlaying = false
    lens = Lens(eye: field.eye)
    lens.director.terrain = { Double(groundHeight(Float($0), Float($1))) }
    lens.director.masses = { fortressClearance(x: $0, z: $1, margin: 0.8) }
    renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = field.world
    renderer.pointOfView = field.eye
    color = Stage.texture(device, .bgra8Unorm_srgb, .private)
    shared = Stage.texture(device, .bgra8Unorm_srgb, .shared)
    float = Stage.texture(device, .rgba16Float, .private)
    depth = Stage.texture(device, .depth32Float, .private)
    begin()
  }

  func begin() {
    battle = Battle(attacker: true, difficulty: 1)
    guns = Artillery()
    foe = Commander()
    shell = 24
    seen = 0
    elapsed = 0
    field.reset(battle)
  }

  func step(_ dt: Double, draw: Bool = true) {
    battle.step(dt)
    elapsed += dt
    if elapsed >= seen {
      seen += 1
      foe.observe(battle, time: elapsed)
    }
    if elapsed >= shell {
      shell += 24
      if let t = foe.artillery(battle), guns.fire(attacker: false, x: t.x, y: 0, z: t.z, time: elapsed) {
        field.engines.launch(attacker: false, target: SCNVector3(t.x, 0, t.z), time: elapsed)
        lens.director.note("boulder", x: t.x, z: t.z, weight: 0.7, time: clock + 3)
      }
    }
    for hit in guns.step(battle, time: elapsed) {
      field.impact(hit, time: elapsed)
      lens.shake(at: SIMD3(Float(hit.shell.x), 1, Float(hit.shell.z)), power: 0.9, time: clock)
    }
    if draw { field.sync(battle, [], elapsed) }
  }

  func run(to time: Double) {
    var k = 0
    while elapsed < time && battle.winner == nil {
      k += 1
      step(1.0 / 60, draw: k % 3 == 0)
    }
    field.sync(battle, [], elapsed)
  }

  func view(_ p: CameraPose) {
    field.pose = p
    lens.place(p)
  }

  func view(_ v: Director.Pose) { view(lens.director.place(lens.director.camera(v))) }

  func tune(_ dt: Double) {
    lens.update(field.pose, time: clock, dt: dt)
  }

  @discardableResult func frame(_ dt: Double = 1.0 / 60, into target: MTLTexture? = nil, copy: Bool = false, extra: ((MTLCommandBuffer) -> Void)? = nil) -> Double {
    clock += dt
    field.weather(clock)
    SCNTransaction.flush()
    let c = queue.makeCommandBuffer()!
    let p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = target ?? color
    p.colorAttachments[0].loadAction = .clear
    p.colorAttachments[0].storeAction = .store
    p.depthAttachment.texture = depth
    p.depthAttachment.loadAction = .clear
    p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
    renderer.render(atTime: clock, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: c, passDescriptor: p)
    if copy {
      let b = c.makeBlitCommandEncoder()!
      b.copy(from: color, to: shared)
      b.endEncoding()
    }
    extra?(c)
    c.commit()
    c.waitUntilCompleted()
    return (c.gpuEndTime - c.gpuStartTime) * 1000
  }

  func settle(_ n: Int) {
    for _ in 0..<n {
      tune(1.0 / 60)
      frame()
    }
  }

  func picture() -> CGImage {
    frame(copy: true)
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    shared.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    return CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info)!.makeImage()!
  }
}

private func write(_ image: CGImage, _ path: String) {
  try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
  try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
  print(path)
}

private func sheet(_ images: [CGImage], _ path: String) {
  guard !images.isEmpty else { return }
  let rows = (images.count + 2) / 3
  let g = CGContext(data: nil, width: 1944, height: 421 * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
  g.interpolationQuality = .high
  for (i, m) in images.enumerated() { g.draw(m, in: CGRect(x: i % 3 * 648, y: g.height - 421 * (i / 3 + 1), width: 648, height: 421)) }
  write(g.makeImage()!, path)
}

private func stills(_ s: Stage, _ folder: String, _ names: [String], plain: Bool, at time: Double) {
  let cameras: [(String, Double, Director.Pose)] = [
    ("menu", 0, (0, 0, 0.36, 0.25, 100)), ("attacker", time, (0, 9, 0, 0.89, 115)),
    ("defender", time, (0, 4, .pi, 0.89, 115)), ("gate", time, (0, 7, 0.75, 0.16, 13)),
    ("west", time, (-62, -36, -1.95, 0.3, 58)), ("north", time, (8, -104, .pi - 0.6, 0.3, 58)),
    ("east", time, (62, -36, 1.95, 0.34, 58)), ("column", time, (-122, -72, -0.7, 0.24, 46)),
  ]
  let chain = s.field.eye.camera!.technique
  for (name, moment, pose) in cameras where names.isEmpty || names.contains(name) {
    s.run(to: moment)
    s.view(pose)
    s.lens.reset()
    s.settle(8)
    write(s.picture(), "\(folder)/\(name).png")
    if plain {
      s.field.eye.camera!.technique = nil
      s.frame()
      write(s.picture(), "\(folder)/\(name)-plain.png")
      s.field.eye.camera!.technique = chain
    }
  }
}

private func watch(_ s: Stage, _ folder: String, _ count: Int) {
  let d = s.lens.director
  s.begin()
  s.lens.reset()
  s.lens.cinematic = true
  var seen = -1, begun = s.clock, images = [CGImage](), low = 99.0
  while images.count < count && s.battle.winner == nil && s.elapsed < 240 {
    let dt = 1.0 / 30
    s.clock += dt
    s.step(dt * d.tempo)
    let p = d.shot(s.battle, time: s.clock)
    let e = p.eye
    low = min(low, e.y - d.ground(e.x, e.z))
    if d.cuts * 1000 + d.glides != seen {
      seen = d.cuts * 1000 + d.glides
      begun = s.clock
    }
    if s.clock - begun > 4.4 && s.clock - begun < 4.95 {
      s.view(p)
      s.tune(dt)
      s.frame(0.0001)
      if s.clock - begun > 4.9 {
        let image = s.picture()
        images.append(image)
        print("shot", images.count, Int(s.elapsed), d.kind, d.scale, "lens", Int(d.lens))
        if images.count % 4 == 1 { write(image, "\(folder)/watch-\(images.count).png") }
      }
    }
  }
  print("lowest clearance", low)
  sheet(images, "\(folder)/watch.png")
  s.lens.cinematic = false
}

private func blur(_ s: Stage, _ folder: String) {
  s.run(to: 20)
  var balls = [SCNNode]()
  for i in 0..<5 {
    let n = SCNNode(geometry: SCNSphere(radius: 0.55))
    n.geometry!.firstMaterial!.lightingModel = .physicallyBased
    n.geometry!.firstMaterial!.diffuse.contents = NSColor(white: 0.45, alpha: 1)
    s.field.world.rootNode.addChildNode(n)
    balls.append(n)
    n.position = SCNVector3(Double(i) * 2.6 - 5, 3, 12)
  }
  for (name, guided) in [("command", false), ("watch", true)] {
    s.lens.reset()
    s.lens.cinematic = guided
    s.view((0, 12, 0.2, 0.12, 15))
    s.lens.movers = balls.indices.map { (i: Int) -> Lens.Mover in
      let v = SIMD3<Float>(Float(i) * 12, Float(i) * -5, 0)
      return Lens.Mover(at: balls[i].simdPosition, velocity: v, radius: 0.62)
    }
    s.settle(8)
    write(s.picture(), "\(folder)/blur-\(name).png")
  }
  s.lens.cinematic = false
  s.lens.movers = []
  balls.forEach { $0.removeFromParentNode() }
}

private func bench(_ s: Stage) {
  let camera = s.field.eye.camera!, chain = camera.technique
  s.run(to: 40)
  let load: [Lens.Mover] = (0..<24).map { (i: Int) -> Lens.Mover in
    let x = Float(i % 6 - 3) * 5, y = Float(2 + i % 4), z = Float(6 + i / 6 * 3)
    return Lens.Mover(at: SIMD3<Float>(x, y, z), velocity: SIMD3<Float>(18, 4, 0), radius: 1.4, spin: SIMD3<Float>(0, 0, 4))
  }
  let cases: [(String, Lens.Effects?, Bool)] = [
    ("plain", nil, false), ("all", .all, false), ("watch", .all, true), ("no bloom", Lens.Effects.all.subtracting(.bloom), false),
    ("no shade", Lens.Effects.all.subtracting(.shade), false), ("24 movers", .all, false), ("watch 24 movers", .all, true), ("watch no focus", Lens.Effects.all.subtracting(.focus), true), ("base", [], false),
  ]
  for (name, pose) in [("overview", (0.0, 9.0, 0.0, 0.89, 115.0)), ("wall", (0, 4, 0.5, 0.3, 42)), ("gate", (0, 7, 0.75, 0.16, 13))] as [(String, Director.Pose)] {
    s.view(pose)
    var all = cases.map { _ in [Double]() }
    for round in 0..<6 {
      for k in cases.indices {
        let i = (k + round) % cases.count
        camera.technique = cases[i].1 == nil ? nil : chain
        s.lens.effects = cases[i].1 ?? .all
        s.lens.cinematic = cases[i].2
        s.lens.movers = cases[i].0.contains("movers") ? load : []
        for n in 0..<5 {
          var p = s.field.pose
          p.angle += 0.0004
          s.view(p)
          s.tune(1.0 / 60)
          let ms = s.frame()
          if n > 1 { all[i].append(ms) }
        }
      }
    }
    let low = all.map { $0.sorted()[$0.count / 4] }
    for i in cases.indices { print(name, cases[i].0, String(format: "%.2f ms, over plain %.2f", low[i], low[i] - low[0])) }
  }
  camera.technique = chain
  s.lens.effects = .all
  s.lens.cinematic = false
  s.lens.movers = []
}

private func hook() {
  let m = class_getInstanceMethod(CAMetalLayer.self, #selector(CAMetalLayer.nextDrawable))!
  let old = unsafeBitCast(method_getImplementation(m), to: (@convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?).self)
  let block: @convention(block) (AnyObject) -> Unmanaged<AnyObject>? = { me in
    let d = old(me, #selector(CAMetalLayer.nextDrawable))
    held = (d?.takeUnretainedValue() as? CAMetalDrawable)?.texture
    return d
  }
  method_setImplementation(m, imp_implementationWithBlock(block))
}

private func range(_ s: Stage) {
  let app = NSApplication.shared
  app.setActivationPolicy(.accessory)
  app.finishLaunching()
  hook()
  let f = s.field
  let fire = SCNNode(geometry: SCNSphere(radius: 0.9)), stone = SCNNode(geometry: SCNSphere(radius: 0.9))
  for (n, x) in [(fire, -2.0), (stone, 2.0)] {
    let m = n.geometry!.firstMaterial!
    m.lightingModel = .constant
    m.diffuse.contents = NSColor(srgbRed: 1, green: 0.7, blue: 0.4, alpha: 1)
    m.diffuse.intensity = 12
    n.position = SCNVector3(x, 3, 16)
    f.world.rootNode.addChildNode(n)
  }
  fire.geometry!.firstMaterial!.shaderModifiers = [.fragment: "_output.color.a = 2.0;"]
  s.run(to: 30)
  s.view((0, 16, 0, 0.1, 14))
  let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 900, height: 585), styleMask: [.borderless], backing: .buffered, defer: false)
  window.level = .floating
  window.contentView!.addSubview(f)
  f.frame = window.contentView!.bounds
  s.lens.present(on: f)
  (f.layer as? CAMetalLayer)?.framebufferOnly = false
  f.preferredFramesPerSecond = 15
  f.isPlaying = true
  window.orderFrontRegardless()
  for (label, seconds, forced) in [("screen", 6.0, 0.0), ("forced 4x", 1.5, 4.0), ("sdr", 1.5, 1.0)] {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
      while let e = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.05), inMode: .default, dequeue: true) { app.sendEvent(e) }
      s.clock += 0.05
      s.tune(0.05)
      if forced > 0 { s.lens.simulate(headroom: forced) }
    }
    f.isPlaying = false
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let layer = f.layer as? CAMetalLayer
    print(label, "| layer", layer?.pixelFormat == .rgba16Float ? "rgba16Float" : "other", "extended", layer?.wantsExtendedDynamicRangeContent ?? false, layer?.colorspace?.name ?? "" as CFString)
    print(label, "| screen headroom", window.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 0, "potential", window.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 0, "lens", s.lens.headroom)
    guard let t = held, t.pixelFormat == .rgba16Float else {
      print(label, "| no float drawable")
      continue
    }
    let b = s.queue.makeCommandBuffer()!, data = s.device.makeBuffer(length: t.width * t.height * 8, options: .storageModeShared)!
    let e = b.makeBlitCommandEncoder()!
    e.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: t.width, height: t.height, depth: 1), to: data, destinationOffset: 0, destinationBytesPerRow: t.width * 8, destinationBytesPerImage: t.width * t.height * 8)
    e.endEncoding()
    b.commit()
    b.waitUntilCompleted()
    let p = data.contents().bindMemory(to: Float16.self, capacity: t.width * t.height * 4)
    var top: Float = 0, over = 0
    for i in 0..<t.width * t.height {
      let m = max(Float(p[i * 4]), max(Float(p[i * 4 + 1]), Float(p[i * 4 + 2])))
      top = max(top, m)
      if m > 1 { over += 1 }
    }
    func at(_ n: SCNNode) -> [Float] {
      let q = f.point(n.position) ?? .zero
      let x = Int(q.x * Double(t.width) / f.bounds.width), y = t.height - 1 - Int(q.y * Double(t.height) / f.bounds.height)
      guard x >= 0, y >= 0, x < t.width, y < t.height else { return [] }
      return (0..<3).map { Float(p[(y * t.width + x) * 4 + $0]) }
    }
    print(label, "| drawable", t.width, t.height, "max", top, "pixels above 1.0", over, "marked fire", at(fire), "unmarked", at(stone))
    f.isPlaying = true
  }
}

private let accumulate = """
#include <metal_stdlib>
using namespace metal;
kernel void gather(texture2d<float> source [[texture(0)]], texture2d<float, access::read_write> sum [[texture(1)]], constant float &first [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float4 old = first > 0.5 ? float4(0.0) : sum.read(id);
    sum.write(old + min(source.read(id), 16.0), id);
}
kernel void develop(texture2d<float> sum [[texture(0)]], texture2d<float, access::write> target [[texture(1)]], constant float2 &k [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float3 c = saturate(sum.read(id).rgb / k.x);
    uint n = id.x * 1597334677u ^ id.y * 3812015801u ^ uint(k.y) * 2798796415u;
    n = (n ^ (n >> 15)) * 2246822519u;
    float g = float((n ^ (n >> 13)) & 0xffffu) / 65535.0 - 0.5;
    float l = dot(c, float3(0.2126, 0.7152, 0.0722));
    c = saturate(c * (1.0 + g * 0.045 / (0.2 + sqrt(l))));
    c = select(1.055 * pow(c, 1.0 / 2.4) - 0.055, c * 12.92, c < 0.0031308);
    target.write(float4(c, 1.0), id);
}
"""

private func film(_ s: Stage, _ folder: String, seconds: Double, samples: Int) {
  let library = try! s.device.makeLibrary(source: accumulate, options: nil)
  let gather = try! s.device.makeComputePipelineState(function: library.makeFunction(name: "gather")!)
  let develop = try! s.device.makeComputePipelineState(function: library.makeFunction(name: "develop")!)
  let sum = Stage.texture(s.device, .rgba32Float, .private)
  let url = URL(fileURLWithPath: "\(folder)/film-\(samples).mov")
  try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  try? FileManager.default.removeItem(at: url)
  let writer = try! AVAssetWriter(outputURL: url, fileType: .mov)
  let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: s.w, AVVideoHeightKey: s.h, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 90_000_000]])
  let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: s.w, kCVPixelBufferHeightKey as String: s.h, kCVPixelBufferMetalCompatibilityKey as String: true,
  ])
  writer.add(input)
  writer.startWriting()
  writer.startSession(atSourceTime: .zero)
  var cache: CVMetalTextureCache?
  CVMetalTextureCacheCreate(nil, nil, s.device, nil, &cache)
  let d = s.lens.director, moon = s.field.world.rootNode.childNode(withName: "moon-key", recursively: true)
  let light = moon?.simdOrientation
  s.lens.cinematic = true
  s.lens.effects = [.exposure, .bloom, .shade]
  for _ in 0..<150 {
    s.clock += 1.0 / 60
    s.step(1.0 / 60)
    s.view(d.shot(s.battle, time: s.clock))
  }
  s.settle(8)
  let count = Int(seconds * 24), started = CACurrentMediaTime()
  var gpu = 0.0
  for i in 0..<count {
    for n in 0..<samples {
      let dt = 1.0 / 48 / Double(samples)
      s.step(dt)
      s.clock += dt
      s.view(d.shot(s.battle, time: s.clock))
      s.tune(dt)
      let a = (Float(n) + 0.5) / Float(samples), turn = Float(n) * 2.3999632 + Float(i)
      let eye = s.field.eye, kept = eye.simdTransform
      let focus = Float(max(4, d.sharp.x.isFinite ? hypot(d.sharp.x - Double(eye.simdPosition.x), d.sharp.z - Double(eye.simdPosition.z)) : 20))
      let disc = SIMD2(cos(turn), sin(turn)) * sqrt(a) * min(0.09, focus * 0.0022)
      let pixel = Float(2 * tan(eye.camera!.fieldOfView * .pi / 360)) / Float(s.h)
      let jitter = SIMD2(Float(n) * 0.7548777, Float(n) * 0.5698403)
      let shift = SIMD2(jitter.x - floor(jitter.x) - 0.5, jitter.y - floor(jitter.y) - 0.5) * pixel
      eye.simdPosition += eye.simdWorldRight * disc.x + eye.simdWorldUp * disc.y
      eye.simdOrientation = eye.simdOrientation * simd_quatf(angle: disc.x / focus + shift.x, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -disc.y / focus + shift.y, axis: SIMD3(1, 0, 0))
      if let moon, let light { moon.simdOrientation = light * simd_quatf(angle: 0.009 * sqrt(a), axis: SIMD3(cos(turn * 1.7), sin(turn * 1.7), 0)) }
      var first: Float = n == 0 ? 1 : 0
      gpu += s.frame(0.000001, into: s.float) { c in
        let e = c.makeComputeCommandEncoder()!
        e.setComputePipelineState(gather)
        e.setTexture(s.float, index: 0)
        e.setTexture(sum, index: 1)
        e.setBytes(&first, length: 4, index: 0)
        e.dispatchThreads(MTLSize(width: s.w, height: s.h, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        e.endEncoding()
      }
      eye.simdTransform = kept
    }
    s.step(1.0 / 48)
    s.clock += 1.0 / 48
    var buffer: CVPixelBuffer?, plane: CVMetalTexture?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
    CVMetalTextureCacheCreateTextureFromImage(nil, cache!, buffer!, [kCVMetalTextureUsage as String: MTLTextureUsage.shaderWrite.rawValue] as CFDictionary, .bgra8Unorm, s.w, s.h, 0, &plane)
    let c = s.queue.makeCommandBuffer()!, e = c.makeComputeCommandEncoder()!
    var k = SIMD2<Float>(Float(samples), Float(i))
    e.setComputePipelineState(develop)
    e.setTexture(sum, index: 0)
    e.setTexture(CVMetalTextureGetTexture(plane!)!, index: 1)
    e.setBytes(&k, length: 8, index: 0)
    e.dispatchThreads(MTLSize(width: s.w, height: s.h, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    e.endEncoding()
    c.commit()
    c.waitUntilCompleted()
    while !input.isReadyForMoreMediaData { usleep(1000) }
    adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 24))
    if i == count / 2 {
      let image = CIContext().createCGImage(CIImage(cvPixelBuffer: buffer!), from: CGRect(x: 0, y: 0, width: s.w, height: s.h))!
      write(image, "\(folder)/film-\(samples).png")
    }
  }
  input.markAsFinished()
  let done = DispatchSemaphore(value: 0)
  writer.finishWriting { done.signal() }
  done.wait()
  let wall = CACurrentMediaTime() - started
  let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
  print(url.path, String(format: "%d frames, %d samples each, %.1f s wall per film second, GPU %.0f ms per frame, %.1f MB per film second", count, samples, wall / seconds, gpu / Double(count), Double(size ?? 0) / 1e6 / seconds))
  if let moon, let light { moon.simdOrientation = light }
  s.lens.effects = .all
  s.lens.cinematic = false
}

@main struct Review {
  static func main() {
    setbuf(stdout, nil)
    _ = NSApplication.shared
    var args = Array(CommandLine.arguments.dropFirst())
    func value(_ name: String) -> String? {
      guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
      defer { args.removeSubrange(i...i + 1) }
      return args[i + 1]
    }
    func flag(_ name: String) -> Bool {
      guard let i = args.firstIndex(of: name) else { return false }
      args.remove(at: i)
      return true
    }
    let folder = "Build/Evidence/review" + (value("--label").map { "/" + $0 } ?? "")
    let time = value("--at").flatMap(Double.init) ?? 40
    let seconds = value("--film").flatMap(Double.init), samples = value("--samples").flatMap(Int.init) ?? 32
    let directed = value("--watch").flatMap(Int.init)
    _ = flag("--full")
    let plain = flag("--compare"), timing = flag("--bench"), moving = flag("--blur"), extended = flag("--range")
    let special = seconds != nil || directed != nil || timing || extended || moving
    let s = Stage()
    print("lens ready", s.lens.ready)
    if !special || !args.isEmpty || plain { stills(s, folder, args, plain: plain, at: time) }
    if let directed { watch(s, folder, directed) }
    if let seconds { film(s, folder, seconds: seconds, samples: samples) }
    if moving { blur(s, folder) }
    if timing { bench(s) }
    if extended { range(s) }
    exit(0)
  }
}

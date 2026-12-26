import AppKit
import ImageIO
import Metal
import MetalFX
import SceneKit
import UniformTypeIdentifiers
import simd

private let judgeShader = """
#include <metal_stdlib>
using namespace metal;

static float seen(float3 c) { return pow(dot(saturate(c), float3(0.2126, 0.7152, 0.0722)), 1.0 / 2.2); }

kernel void gather(texture2d<float> image [[texture(0)]], texture2d<float, access::read_write> sum [[texture(1)]],
                   constant float2 &k [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float4 held = k.y > 0.5 ? float4(0.0) : sum.read(id);
    sum.write(held + image.read(id) * k.x, id);
}

kernel void judge(texture2d<float> image [[texture(0)]], texture2d<float> truth [[texture(1)]],
                  texture2d<float, access::read_write> memory [[texture(2)]],
                  constant uint &frame [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float value = seen(image.read(id).rgb);
    float error = value - seen(truth.read(id).rgb);
    float4 m = frame == 0 ? float4(0.0) : memory.read(id);
    if (frame > 0) m.g += abs(error - m.r);
    m.b += error * error;
    m.r = error;
    memory.write(m, id);
}
"""

private let miniShader = """
#include <metal_stdlib>
using namespace metal;
struct Corner { float4 position [[attribute(0)]]; };
struct Quad { float4 position [[position]]; float2 uv; };
vertex Quad miniVertex(Corner v [[stage_in]]) {
    Quad q; q.position = float4(v.position.xy, 0.0, 1.0); q.uv = float2(v.position.x * 0.5 + 0.5, 0.5 - v.position.y * 0.5); return q;
}
fragment float4 miniFragment(Quad q [[stage_in]], texture2d<float> miniColor [[texture(0)]], depth2d<float> miniDepth [[texture(1)]]) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::nearest);
    float d = miniDepth.sample(s, q.uv);
    float3 c = miniColor.sample(s, q.uv).rgb;
    return float4(mix(c, float3(0.9, 0.1, 0.9), saturate(d * 12.0) * 0.6), 1.0);
}
"""

private struct View {
  let name: String
  let x: Double, z: Double, angle: Double, pitch: Double, distance: Double
}

private let views = [
  View(name: "grass", x: 6, z: 26, angle: 0.5, pitch: 0.16, distance: 9),
  View(name: "weapons", x: 0, z: 10, angle: 0.38, pitch: 0.28, distance: 16),
  View(name: "rooftops", x: 0, z: -22, angle: 0.3, pitch: 0.3, distance: 48),
]

private func stat(_ v: [Double], _ p: Double) -> Double {
  let s = v.sorted()
  return s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count - 1) * p + 0.5))]
}

private final class Stage {
  let field: Field
  let battle = Battle(attacker: true)
  let kit: PresentKit
  let gather: MTLComputePipelineState
  let judge: MTLComputePipelineState
  let out: URL
  var clock = 40.0
  var device: MTLDevice { kit.device }

  init(out: String) {
    self.out = URL(fileURLWithPath: out)
    try? FileManager.default.createDirectory(at: self.out, withIntermediateDirectories: true)
    let start = CACurrentMediaTime()
    kit = PresentKit(device: MTLCreateSystemDefaultDevice()!)!
    let library = try! kit.device.makeLibrary(source: judgeShader, options: nil)
    gather = try! kit.device.makeComputePipelineState(function: library.makeFunction(name: "gather")!)
    judge = try! kit.device.makeComputePipelineState(function: library.makeFunction(name: "judge")!)
    field = Field(frame: NSRect(x: 0, y: 0, width: 1512, height: 982), options: nil)
    field.setup()
    field.reset(battle)
    for i in 0..<400 {
      battle.step(0.1)
      if i > 340 { field.sync(battle, [], Double(i) * 0.1) }
    }
    print(String(format: "SETUP %.1f s, field is %@", CACurrentMediaTime() - start, field.superclass.map { String(describing: $0) } ?? "nil"))
  }

  func look(_ v: View, turn: Double = 0) {
    field.focusX = v.x
    field.focusZ = v.z
    field.angle = v.angle + turn
    field.pitch = v.pitch
    field.distance = v.distance
    field.aim()
  }

  func settle() {
    for _ in 0..<120 {
      field.grass.update(x: field.focusX, z: field.focusZ, distance: field.distance)
      Thread.sleep(forTimeInterval: 0.01)
    }
  }

  func texture(_ format: MTLPixelFormat, _ w: Int, _ h: Int, shared: Bool = false) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead, .shaderWrite]
    if format == .bgra8Unorm_srgb { d.usage = [.renderTarget, .shaderRead] }
    d.storageMode = shared ? .shared : .private
    return device.makeTexture(descriptor: d)!
  }

  @discardableResult func run(_ body: (MTLCommandBuffer) -> Void) -> Double {
    let c = kit.queue.makeCommandBuffer()!
    body(c)
    let done = DispatchSemaphore(value: 0)
    c.addCompletedHandler { _ in done.signal() }
    c.commit()
    if done.wait(timeout: .now() + 5) == .timedOut {
      print("TIMED OUT waiting for the GPU")
      exit(3)
    }
    if let e = c.error { print("COMMAND ERROR", e.localizedDescription) }
    return (c.gpuEndTime - c.gpuStartTime) * 1000
  }

  func compute(_ state: MTLComputePipelineState, _ textures: [MTLTexture], _ c: MTLCommandBuffer, _ set: (MTLComputeCommandEncoder) -> Void) {
    let e = c.makeComputeCommandEncoder()!
    e.setComputePipelineState(state)
    for (i, t) in textures.enumerated() { e.setTexture(t, index: i) }
    set(e)
    e.dispatchThreads(MTLSize(width: textures[0].width, height: textures[0].height, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    e.endEncoding()
  }

  func halves(_ t: MTLTexture) -> [Float16] {
    let row = t.width * 8
    let b = device.makeBuffer(length: row * t.height, options: .storageModeShared)!
    run { c in
      let e = c.makeBlitCommandEncoder()!
      e.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: t.width, height: t.height, depth: 1),
        to: b, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * t.height)
      e.endEncoding()
    }
    return Array(UnsafeBufferPointer(start: b.contents().bindMemory(to: Float16.self, capacity: t.width * t.height * 4), count: t.width * t.height * 4))
  }

  func save(_ image: CGImage?, _ name: String) {
    guard let image, let d = CGImageDestinationCreateWithURL(out.appendingPathComponent(name + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(d, image, nil)
    CGImageDestinationFinalize(d)
  }

  func save(texture t: MTLTexture, _ name: String) {
    save(bytes(halves(t), t.width, t.height), name)
  }

  func bytes(_ v: [Float16], _ w: Int, _ h: Int) -> CGImage? {
    var data = Data(count: w * h * 4)
    data.withUnsafeMutableBytes { raw in
      let p = raw.bindMemory(to: UInt8.self)
      for i in 0..<w * h {
        for k in 0..<3 {
          let c = min(1, max(0, Float(v[i * 4 + k])))
          p[i * 4 + k] = UInt8((c <= 0.0031308 ? c * 12.92 : 1.055 * powf(c, 1 / 2.4) - 0.055) * 255 + 0.5)
        }
        p[i * 4 + 3] = 255
      }
    }
    return CGImage(
      width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: data as CFData)!, decode: nil,
      shouldInterpolate: false, intent: .defaultIntent)
  }
}

private func pixels(_ image: NSImage) -> [UInt8] {
  guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
  var data = [UInt8](repeating: 0, count: 756 * 491 * 4)
  let c = CGContext(data: &data, width: 756, height: 491, bitsPerComponent: 8, bytesPerRow: 756 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  c.interpolationQuality = .medium
  c.draw(cg, in: CGRect(x: 0, y: 0, width: 756, height: 491))
  return data
}

private func contrast(_ a: [UInt8], _ b: [UInt8]) -> (changed: Double, mean: Double) {
  guard a.count == b.count, !a.isEmpty else { return (-1, -1) }
  var changed = 0, sum = 0
  for i in stride(from: 0, to: a.count, by: 4) {
    let d = max(abs(Int(a[i]) - Int(b[i])), max(abs(Int(a[i + 1]) - Int(b[i + 1])), abs(Int(a[i + 2]) - Int(b[i + 2]))))
    sum += d
    if d > 3 { changed += 1 }
  }
  return (Double(changed) / Double(a.count / 4) * 100, Double(sum) / Double(a.count / 4))
}

private final class Early {
  let low: MTLTexture, image: MTLTexture
  private let scaler: MTLFXSpatialScaler

  init(_ s: Stage, _ stage: PresentStage) {
    func texture(_ w: Int, _ h: Int, _ usage: MTLTextureUsage) -> MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
      d.usage = usage.union([.shaderRead, .pixelFormatView])
      d.storageMode = .private
      return s.device.makeTexture(descriptor: d)!
    }
    let d = MTLFXSpatialScalerDescriptor()
    d.colorTextureFormat = .bgra8Unorm
    d.outputTextureFormat = .bgra8Unorm
    d.inputWidth = stage.color.width
    d.inputHeight = stage.color.height
    d.outputWidth = stage.shape.width
    d.outputHeight = stage.shape.height
    d.colorProcessingMode = .perceptual
    scaler = d.makeSpatialScaler(device: s.device)!
    let a = texture(d.inputWidth, d.inputHeight, [.renderTarget, scaler.colorTextureUsage])
    let b = texture(d.outputWidth, d.outputHeight, scaler.outputTextureUsage)
    scaler.colorTexture = a
    scaler.outputTexture = b
    low = a.makeTextureView(pixelFormat: .bgra8Unorm_srgb)!
    image = b.makeTextureView(pixelFormat: .bgra8Unorm_srgb)!
  }

  func upscale(in c: MTLCommandBuffer) { scaler.encode(commandBuffer: c) }
}

private func motion(_ s: Stage, _ v: View, frames: Int, width: Int, height: Int) {
  struct Variant {
    let name: String
    let stage: PresentStage
    let direct: Bool
    let image: MTLTexture
    let memory: MTLTexture
    var early: Early?
    var scene = [Double](), scale = [Double](), tone = [Double](), total = [Double]()
  }
  func make(_ name: String, _ scale: Double, _ samples: Int = 1, sharp: Bool = true, direct: Bool = false) -> Variant {
    let shape = PresentStage.Shape(width: width, height: height, scale: scale, samples: samples, sharpened: sharp, format: direct ? .bgra8Unorm_srgb : .rgba16Float)
    return Variant(name: name, stage: PresentStage(device: s.device, shape: shape)!, direct: direct, image: s.texture(.rgba16Float, width, height), memory: s.texture(.rgba16Float, width, height))
  }
  let renderer = SCNRenderer(device: s.device, options: nil)
  renderer.scene = s.field.world
  renderer.pointOfView = s.field.eye
  let truth = s.texture(.rgba16Float, width, height), scratch = s.texture(.rgba16Float, width, height)
  let judgeEye = SCNNode()
  s.field.world.rootNode.addChildNode(judgeEye)
  func halton(_ i: Int, _ b: Int) -> Double {
    var f = 1.0, r = 0.0, n = i
    while n > 0 { f /= Double(b); r += f * Double(n % b); n /= b }
    return r - 0.5
  }
  var variants = [
    make("scnview-1.00", 1, direct: true), make("native-1.00", 1), make("metalfx-0.75", 0.75), make("metalfx-0.67", 0.67),
    make("bilinear-0.67", 0.67, sharp: false), make("native-1.00-msaa4", 1, 4), make("metalfx-0.75-msaa4", 0.75, 4), make("metalfx-0.67-msaa4", 0.67, 4),
  ]
  for (name, samples) in [("early-0.67", 1), ("early-0.67-msaa4", 4)] {
    var v = make(name, 0.67, samples, sharp: false)
    v.early = Early(s, v.stage)
    variants.append(v)
  }
  var table = "view,variant,column,row,flicker,rms\n"
  do {
    s.look(v)
    s.settle()
    for i in variants.indices { variants[i].scene = []; variants[i].scale = []; variants[i].tone = []; variants[i].total = [] }
    for frame in -4..<frames {
      s.clock += 1 / 60
      s.battle.step(1 / 60)
      s.field.sync(s.battle, [], s.clock)
      s.field.storm.update(time: s.clock)
      s.field.beacons.update(s.clock)
      s.look(v, turn: Double(max(0, frame)) * 0.0016)
      s.field.grass.update(x: s.field.focusX, z: s.field.focusZ, distance: s.field.distance)
      SCNTransaction.flush()
      renderer.pointOfView = s.field.eye
      renderer.update(atTime: s.clock)
      for k in variants.indices {
        let i = (k + frame + 4) % variants.count, x = variants[i]
        let a = s.run { x.stage.draw(renderer, at: nil, in: $0) }
        var b = 0.0, c = 0.0
        if let early = x.early {
          c = s.run { x.stage.tone(s.kit, to: early.low, peak: 1, shoulder: false, in: $0) }
          b = s.run { early.upscale(in: $0) }
          c += s.run { commands in
            s.compute(s.gather, [early.image, x.image], commands) { e in
              var k = SIMD2<Float>(1, 1)
              e.setBytes(&k, length: 8, index: 0)
            }
          }
        } else {
          if x.stage.upscaled != nil { b = s.run { x.stage.upscale(in: $0) } }
          c = s.run { x.stage.tone(s.kit, to: x.image, peak: 1, shoulder: false, in: $0) }
        }
        guard frame >= 0 else { continue }
        variants[i].scene.append(a)
        variants[i].scale.append(b)
        variants[i].tone.append(x.direct ? 0 : c)
        variants[i].total.append(a + b + (x.direct ? 0 : c))
      }
      guard frame >= 0 else { continue }
      judgeEye.simdWorldTransform = s.field.eye.simdWorldTransform
      let camera = SCNCamera()
      camera.zFar = 700
      camera.zNear = 0.55
      camera.fieldOfView = 48
      let base = camera.projectionTransform(withViewportSize: CGSize(width: width, height: height))
      let native = variants.first { $0.name == "native-1.00" }!.stage
      for j in 0..<16 {
        var m = base
        m.m31 += CGFloat(halton(j + 1, 2) * 2 / Double(width))
        m.m32 += CGFloat(halton(j + 1, 3) * 2 / Double(height))
        let c = SCNCamera()
        c.zFar = 700
        c.zNear = 0.55
        c.projectionTransform = m
        judgeEye.camera = c
        SCNTransaction.flush()
        renderer.pointOfView = judgeEye
        s.run {
          native.draw(renderer, at: nil, in: $0)
          native.tone(s.kit, to: scratch, peak: 1, shoulder: false, in: $0)
          s.compute(s.gather, [scratch, truth], $0) { e in
            var k = SIMD2<Float>(1 / 16, j == 0 ? 1 : 0)
            e.setBytes(&k, length: 8, index: 0)
          }
        }
      }
      s.run { c in
        for x in variants {
          s.compute(s.judge, [x.image, truth, x.memory], c) { e in
            var f = UInt32(frame)
            e.setBytes(&f, length: 4, index: 0)
          }
        }
      }
      if frame == frames - 1 {
        for x in variants { s.save(texture: x.image, "\(v.name)-\(x.name)") }
        s.save(texture: truth, "\(v.name)-truth")
      }
    }
    let plain = variants[0].total
    for x in variants {
      let paired = zip(x.total, plain).map { $0 - $1 }
      print(String(
        format: "COST %@ %@ total min %.2f q1 %.2f med %.2f p90 %.2f | scene min %.2f med %.2f | scaler min %.3f med %.3f | tone min %.3f med %.3f | paired vs scnview med %+.2f%@",
        v.name, x.name, stat(x.total, 0), stat(x.total, 0.25), stat(x.total, 0.5), stat(x.total, 0.9), stat(x.scene, 0), stat(x.scene, 0.5),
        stat(x.scale, 0), stat(x.scale, 0.5), stat(x.tone, 0), stat(x.tone, 0.5), stat(paired, 0.5), stat(x.total, 0.9) > stat(x.total, 0) * 1.5 ? " NOISY" : ""))
      let m = s.halves(x.memory)
      var all = (0.0, 0.0)
      var heat = [Float16](repeating: 1, count: m.count)
      for row in 0..<8 {
        for column in 0..<12 {
          var f = 0.0, e = 0.0, n = 0.0
          for y in stride(from: row * height / 8, to: (row + 1) * height / 8, by: 1) {
            for px in column * width / 12..<(column + 1) * width / 12 {
              let i = (y * width + px) * 4
              f += Double(m[i + 1])
              e += Double(m[i + 2])
              n += 1
              let h = min(1, m[i + 1] / Float16(frames - 1) * 6)
              heat[i] = h * h
              heat[i + 1] = h * h
              heat[i + 2] = h * h
            }
          }
          all.0 += f
          all.1 += e
          table += String(format: "%@,%@,%d,%d,%.5f,%.5f\n", v.name, x.name, column, row, f / n / Double(frames - 1), (e / n / Double(frames)).squareRoot())
        }
      }
      let count = Double(width * height)
      print(String(format: "MOTION %@ %@ flicker %.5f rms %.5f", v.name, x.name, all.0 / count / Double(frames - 1), (all.1 / count / Double(frames)).squareRoot()))
      s.save(s.bytes(heat, width, height), "\(v.name)-\(x.name)-flicker")
    }
  }
  try? table.write(to: s.out.appendingPathComponent("tiles-\(v.name).csv"), atomically: true, encoding: .utf8)
  judgeEye.removeFromParentNode()
}

private func scalers(_ s: Stage, width: Int, height: Int) {
  let modes: [(String, Double, MTLPixelFormat, MTLFXSpatialScalerColorProcessingMode)] = [
    ("hdr rgba16F 0.75", 0.75, .rgba16Float, .hdr), ("hdr rgba16F 0.67", 0.67, .rgba16Float, .hdr), ("hdr rgba16F 0.50", 0.5, .rgba16Float, .hdr),
    ("perceptual rgba16F 0.67", 0.67, .rgba16Float, .perceptual), ("perceptual rgb10a2 0.67", 0.67, .rgb10a2Unorm, .perceptual),
    ("linear bgra8srgb 0.67", 0.67, .bgra8Unorm_srgb, .linear),
  ]
  let renderer = SCNRenderer(device: s.device, options: nil)
  renderer.scene = s.field.world
  renderer.pointOfView = s.field.eye
  var rows = [(String, PresentStage, Double)]()
  for m in modes {
    let begun = CACurrentMediaTime()
    guard let stage = PresentStage(device: s.device, shape: .init(width: width, height: height, scale: m.1, format: m.2, processing: m.3)), stage.upscaled != nil else {
      print("SCALER", m.0, "unavailable")
      continue
    }
    rows.append((m.0, stage, (CACurrentMediaTime() - begun) * 1000))
    renderer.update(atTime: s.clock)
    s.run { stage.draw(renderer, at: nil, in: $0) }
  }
  var times = [[Double]](repeating: [], count: rows.count)
  for round in 0..<60 {
    for k in rows.indices {
      let i = (k + round) % rows.count
      times[i].append(s.run { c in for _ in 0..<4 { rows[i].1.upscale(in: c) } } / 4)
    }
  }
  for (i, r) in rows.enumerated() {
    print(String(format: "SCALER %@ min %.3f q1 %.3f med %.3f p90 %.3f ms, stage build %.1f ms", r.0, stat(times[i], 0), stat(times[i], 0.25), stat(times[i], 0.5), stat(times[i], 0.9), r.2))
  }
}

private func technique(_ device: MTLDevice) -> SCNTechnique {
  let t = SCNTechnique(dictionary: [
    "sequence": ["scene", "mini"],
    "targets": ["held": ["type": "color", "format": "rgba16f"], "deep": ["type": "depth", "format": "depth32f"]],
    "passes": [
      "scene": ["draw": "DRAW_SCENE", "outputs": ["color": "held", "depth": "deep"], "colorStates": ["clear": true, "clearColor": "sceneBackground"], "depthStates": ["clear": true, "enableWrite": true]],
      "mini": ["draw": "DRAW_QUAD", "metalVertexShader": "miniVertex", "metalFragmentShader": "miniFragment", "inputs": ["miniColor": "held", "miniDepth": "deep"], "outputs": ["color": "COLOR"]],
    ],
  ])!
  t.library = try! device.makeLibrary(source: miniShader, options: nil)
  return t
}

private func features(_ s: Stage) {
  let world = s.field.world, eye = s.field.eye, camera = eye.camera!
  let old = SCNView(frame: NSRect(x: 0, y: 0, width: 1512, height: 982), options: nil)
  old.scene = world
  old.pointOfView = eye
  old.antialiasingMode = .none
  let new = Presenter(frame: NSRect(x: 0, y: 0, width: 756, height: 491), options: nil)
  new.scene = world
  new.pointOfView = eye
  new.tone = .passthrough
  let embers = SCNParticleSystem()
  embers.birthRate = 400
  embers.warmupDuration = 3
  embers.particleLifeSpan = 3
  embers.particleSize = 0.25
  embers.particleVelocity = 2
  embers.spreadingAngle = 60
  embers.particleColor = .orange
  let spout = SCNNode()
  spout.position = SCNVector3(0, 3, 9)
  spout.addParticleSystem(embers)
  world.rootNode.addChildNode(spout)
  let lamp = SCNNode(geometry: SCNSphere(radius: 0.9))
  let glow = lamp.geometry!.firstMaterial!
  glow.lightingModel = .constant
  glow.diffuse.contents = LightScale.color(2150, radiance: 12)
  lamp.position = SCNVector3(3, 3, 9)
  world.rootNode.addChildNode(lamp)
  func reset() {
    camera.wantsHDR = false
    camera.wantsExposureAdaptation = false
    camera.bloomIntensity = 0
    camera.vignettingIntensity = 0
    camera.screenSpaceAmbientOcclusionIntensity = 0
    camera.wantsDepthOfField = false
    camera.contrast = 0
    camera.technique = nil
  }
  let moon = world.rootNode.childNode(withName: "moon-key", recursively: true)!.light!
  let veils = ["moon-shafts", "mountain-haze"].compactMap { world.rootNode.childNode(withName: $0, recursively: true) }
  let mini = technique(s.device)
  func hdr() { camera.wantsHDR = true }
  var moment = 60.0
  let cases: [(String, () -> Void, () -> Void)] = [
    ("shadows", { moon.castsShadow = false }, { moon.castsShadow = true }),
    ("one tick alone", {}, { moment += 1 / 60 }),
    ("particles and one tick", {}, { spout.removeFromParentNode(); moment += 1 / 60 }),
    ("veil modifiers", { veils.forEach { $0.isHidden = true } }, { veils.forEach { $0.isHidden = false } }),
    ("fog", { world.fogEndDistance = 0 }, { world.fogEndDistance = 520 }),
    ("camera hdr", {}, { hdr() }),
    ("bloom", { hdr() }, { hdr(); camera.bloomIntensity = 1; camera.bloomThreshold = 0.5; camera.bloomBlurRadius = 12 }),
    ("vignette", { hdr() }, { hdr(); camera.vignettingIntensity = 1; camera.vignettingPower = 1 }),
    ("ambient occlusion", { hdr() }, { hdr(); camera.screenSpaceAmbientOcclusionIntensity = 2; camera.screenSpaceAmbientOcclusionRadius = 2 }),
    ("depth of field", { hdr() }, { hdr(); camera.wantsDepthOfField = true; camera.focusDistance = 10; camera.fStop = 0.5 }),
    ("contrast", { hdr() }, { hdr(); camera.contrast = 0.5 }),
    ("technique", {}, { camera.technique = mini }),
    ("all shader modifiers", {}, { world.rootNode.enumerateHierarchy { n, _ in n.geometry?.materials.forEach { $0.shaderModifiers = nil } } }),
  ]
  s.look(views[1])
  s.settle()
  reset()
  func shoot(_ scale: Double) -> [UInt8] {
    SCNTransaction.flush()
    if scale == 0 {
      old.sceneTime = moment
      return pixels(old.snapshot())
    }
    new.internalScale = scale
    new.sceneTime = moment
    return pixels(new.snapshot())
  }
  for scale in [0, 1, 0.67] { _ = shoot(scale) }
  for _ in 0..<60 {
    moment += 1 / 30
    _ = shoot(1)
  }
  func keep(_ name: String) {
    for (label, scale) in [("scnview", 0.0), ("presenter-1.00", 1.0), ("presenter-0.67", 0.67)] {
      SCNTransaction.flush()
      old.sceneTime = moment
      new.sceneTime = moment
      new.internalScale = max(0.5, scale)
      let image = scale == 0 ? old.snapshot() : new.snapshot()
      s.save(image.cgImage(forProposedRect: nil, context: nil, hints: nil), "features-\(name)-\(label)")
    }
  }
  keep("plain")
  let still = contrast(shoot(0), shoot(0))
  print(String(format: "FLOOR scnview repeat %.1f%%, %.2f", still.changed, still.mean))
  let same = contrast(shoot(0), shoot(1)), again = contrast(shoot(1), shoot(1)), small = contrast(shoot(1), shoot(0.67))
  print(String(format: "PARITY scnview vs presenter 1.0: %.1f%% pixels differ, mean %.2f/255 | presenter repeat %.1f%%, %.2f | 1.0 vs 0.67 %.1f%%, %.2f", same.changed, same.mean, again.changed, again.mean, small.changed, small.mean))
  world.isPaused = true
  _ = shoot(0)
  let calm = contrast(shoot(0), shoot(1)), calmer = contrast(shoot(1), shoot(1))
  print(String(format: "PARITY paused scnview vs presenter 1.0: %.1f%%, %.2f | repeat %.1f%%, %.2f", calm.changed, calm.mean, calmer.changed, calmer.mean))
  world.isPaused = false
  for c in cases {
    reset()
    c.1()
    let off = [0, 1, 0.67].map(shoot)
    c.2()
    let on = [0, 1, 0.67].map(shoot)
    let d = zip(off, on).map { contrast($0, $1) }
    print(String(format: "FEATURE %@ changed scnview %.1f%% (%.1f) presenter1.0 %.1f%% (%.1f) presenter0.67 %.1f%% (%.1f)", c.0, d[0].changed, d[0].mean, d[1].changed, d[1].mean, d[2].changed, d[2].mean))
    if c.0 == "technique" || c.0 == "bloom" { keep(c.0) }
  }
  let probe = PresentStage(device: s.device, shape: .init(width: 1512, height: 982, scale: 0.67))!
  let full = s.texture(.rgba16Float, 1512, 982)
  let renderer = SCNRenderer(device: s.device, options: nil)
  renderer.scene = world
  renderer.pointOfView = eye
  func peak(_ t: MTLTexture) -> (Float, Int) {
    let v = s.halves(t)
    var top: Float = 0, over = 0
    for i in stride(from: 0, to: v.count, by: 4) {
      let m = max(Float(v[i]), max(Float(v[i + 1]), Float(v[i + 2])))
      top = max(top, m)
      if m > 1 { over += 1 }
    }
    return (top, over)
  }
  for (name, set) in [("plain camera", {}), ("wantsHDR", { hdr() }), ("technique", { camera.technique = mini })] as [(String, () -> Void)] {
    reset()
    set()
    SCNTransaction.flush()
    for _ in 0..<2 {
      s.run {
        probe.draw(renderer, at: 60, in: $0)
        probe.upscale(in: $0)
        probe.tone(s.kit, to: full, peak: 4, shoulder: name == "plain camera", in: $0)
      }
    }
    let levels = s.halves(probe.color)
    let greens = stride(from: 1, to: levels.count, by: 4).map { Double(levels[$0]) }
    print("LEVELS", name, [0.1, 0.25, 0.5, 0.75, 0.9].map { String(format: "%.4f", stat(greens, $0)) })
    print("RANGE", name, "scene max", peak(probe.color), "upscaled max", peak(probe.upscaled!), "toned max at headroom 4", peak(full))
  }
  reset()
  world.isPaused = false
  spout.removeFromParentNode()
  lamp.removeFromParentNode()
}

private final class Count: NSObject, SCNSceneRendererDelegate {
  let lock = NSLock()
  var updates = 0, renders = 0
  var stamps = [Double]()
  func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) { lock.withLock { updates += 1 } }
  func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
    lock.withLock {
      renders += 1
      stamps.append(CACurrentMediaTime())
    }
  }
  func take() -> (Int, Int, [Double]) {
    lock.withLock {
      defer { updates = 0; renders = 0; stamps = [] }
      return (updates, renders, stamps)
    }
  }
}

private func display(_ s: Stage, _ part: String) {
  let world = s.field.world, eye = s.field.eye
  s.look(views[1])
  s.settle()
  let lamp = SCNNode(geometry: SCNSphere(radius: 0.9))
  lamp.geometry!.firstMaterial!.lightingModel = .constant
  lamp.geometry!.firstMaterial!.diffuse.contents = LightScale.color(2150, radiance: 12)
  lamp.position = SCNVector3(3, 3, 9)
  world.rootNode.addChildNode(lamp)
  let w = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 900, height: 585), styleMask: [.borderless], backing: .buffered, defer: false)
  w.level = .floating
  let new = Presenter(frame: w.contentView!.bounds, options: nil)
  let old = SCNView(frame: w.contentView!.bounds, options: nil)
  let count = Count()
  new.scene = world
  new.pointOfView = eye
  new.isPlaying = true
  new.internalScale = 0.67
  new.autoresizingMask = [.width, .height]
  new.delegate = count
  old.pointOfView = eye
  old.antialiasingMode = .none
  old.preferredFramesPerSecond = 60
  old.autoresizingMask = [.width, .height]
  func spin(_ seconds: Double) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
      if let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(1 / 60), inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
    }
  }
  func report(_ label: String, _ seconds: Double) {
    let r = count.take()
    let gaps = zip(r.2.dropFirst(), r.2).map { ($0 - $1) * 1000 }
    print(String(format: "PACE %@ %.1f fps, updates %d renders %d, gap med %.1f p95 %.1f max %.1f ms", label, Double(r.1) / seconds, r.0, r.1, stat(gaps, 0.5), stat(gaps, 0.95), stat(gaps, 1)))
  }
  var held: MTLBuffer?
  var shape = (0, 0, MTLPixelFormat.invalid)
  let box = NSLock()
  func capture(_ label: String) {
    (new.layer as! CAMetalLayer).framebufferOnly = false
    spin(0.5)
    new.tap = { c, t in
      let bytes = t.pixelFormat == .rgba16Float ? 8 : 4
      let b = s.device.makeBuffer(length: t.width * t.height * bytes, options: .storageModeShared)!
      let e = c.makeBlitCommandEncoder()!
      e.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: t.width, height: t.height, depth: 1), to: b, destinationOffset: 0, destinationBytesPerRow: t.width * bytes, destinationBytesPerImage: t.width * t.height * bytes)
      e.endEncoding()
      box.withLock { held = b; shape = (t.width, t.height, t.pixelFormat) }
    }
    spin(0.6)
    new.tap = nil
    spin(0.6)
    let layer = new.layer as! CAMetalLayer
    print("LAYER", label, "format", layer.pixelFormat.rawValue, "extended", layer.wantsExtendedDynamicRangeContent, "space", layer.colorspace?.name as Any, "drawable", layer.drawableSize, "screen now", w.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 0, "potential", w.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 0, "headroom", new.headroom, "gpu ms", new.gpuMilliseconds, "stages", new.stagesBuilt)
    let (b, z) = box.withLock { (held, shape) }
    guard let b else { print("DRAWABLE", label, "none"); return }
    var top: Float = 0, over = 0
    if z.2 == .rgba16Float {
      let p = b.contents().bindMemory(to: Float16.self, capacity: z.0 * z.1 * 4)
      for i in 0..<z.0 * z.1 {
        let m = max(Float(p[i * 4]), max(Float(p[i * 4 + 1]), Float(p[i * 4 + 2])))
        top = max(top, m)
        if m > 1 { over += 1 }
      }
    } else {
      top = 1
    }
    print("DRAWABLE", label, z.0, z.1, "format", z.2.rawValue, "max", top, "pixels over 1.0:", over, "of", z.0 * z.1)
  }
  w.contentView!.addSubview(new)
  w.orderFrontRegardless()
  spin(3)
  print("BEFORE EDR screen now", w.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 0, "occluded", !w.occlusionState.contains(.visible))
  defer {
    new.removeFromSuperview()
    old.removeFromSuperview()
    w.orderOut(nil)
    lamp.removeFromParentNode()
  }
  if part == "snapshots" {
    func burst(_ label: String, _ n: Int, _ each: (Int) -> Void = { _ in }) {
      var slow = 0.0, blank = 0
      for i in 0..<n {
        each(i)
        let begun = CACurrentMediaTime()
        let image = new.snapshot()
        slow = max(slow, CACurrentMediaTime() - begun)
        if image.cgImage(forProposedRect: nil, context: nil, hints: nil) == nil { blank += 1 }
        if i % 5 == 0 { spin(0.02) }
      }
      print(String(format: "SNAPSHOT %@ %d taken, %d blank, slowest %.0f ms", label, n, blank, slow * 1000))
    }
    burst("visible", 100)
    burst("resized", 60) { w.setContentSize(NSSize(width: 600 + $0 * 5, height: 400 + $0 * 3)) }
    burst("scale changes", 40) { new.internalScale = [1, 0.75, 0.67][$0 % 3] }
    burst("scene swaps", 40) { new.scene = $0 % 2 == 0 ? SCNScene() : world }
    new.isHidden = true
    burst("view hidden", 40)
    new.isHidden = false
    w.orderOut(nil)
    burst("window hidden", 60) { if $0 % 20 == 0 { w.setContentSize(NSSize(width: 700 + $0, height: 455)) } }
    w.orderFrontRegardless()
    new.isPlaying = false
    burst("paused", 40)
    new.isPlaying = true
    burst("visible again", 60)
    _ = count.take()
    spin(2)
    report("after snapshots", 2)
    return
  }
  if part == "display" {
  capture("extended")
  s.save(new.snapshot().cgImage(forProposedRect: nil, context: nil, hints: nil), "display-snapshot")
  }
  if part == "pace" {
  for round in 0..<2 {
    old.removeFromSuperview()
    old.isPlaying = false
    old.delegate = nil
    w.contentView!.addSubview(new)
    new.isPlaying = true
    new.delegate = count
    spin(1)
    _ = count.take()
    spin(2)
    report("presenter-0.67 round \(round)", 2)
    new.delegate = nil
    new.isPlaying = false
    new.removeFromSuperview()
    old.scene = world
    old.pointOfView = eye
    old.frame = w.contentView!.bounds
    w.contentView!.addSubview(old)
    old.delegate = count
    old.isPlaying = true
    spin(1)
    _ = count.take()
    spin(2)
    report("scnview round \(round)", 2)
  }
  _ = count.take()
  for rate in [60, 59, 61, 48] {
    old.preferredFramesPerSecond = rate
    spin(0.7)
    _ = count.take()
    spin(1.5)
    report("scnview asked for \(rate) after attaching", 1.5)
  }
  old.isPlaying = false
  old.rendersContinuously = false
  old.removeFromSuperview()
  old.scene = nil
  return
  }
  new.delegate = count
  new.isPlaying = true
  w.contentView!.addSubview(new)
  w.setContentSize(NSSize(width: 700, height: 455))
  capture("resized")
  let before = s.device.currentAllocatedSize, stages = new.stagesBuilt
  spin(4)
  print("STEADY stages built", new.stagesBuilt - stages, "device bytes delta", s.device.currentAllocatedSize - before)
  for scale in [1, 0.75, 0.67, 0.75, 1] { new.internalScale = scale; spin(0.3) }
  print("SCALE LADDER stages built", new.stagesBuilt - stages)
  new.allowsExtendedRange = false
  capture("standard fallback")
  new.isPlaying = false
  spin(0.5)
  _ = count.take()
  spin(1)
  print("PAUSED renders in 1 s", count.take().1)
}

@main struct PresenterTest {
  static func main() {
    setbuf(stdout, nil)
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    DispatchQueue.global().asyncAfter(deadline: .now() + 36) {
      print("TIME LIMIT")
      exit(4)
    }
    let args = CommandLine.arguments
    let jobs = Set(args.dropFirst())
    let s = Stage(out: "Build/Presenter")
    print("LOAD", ProcessInfo.processInfo.systemUptime, s.device.name, "metalfx", MTLFXSpatialScalerDescriptor.supportsDevice(s.device))
    func job(_ name: String, _ body: () -> Void) {
      guard jobs.isEmpty || jobs.contains(name) else { return }
      let begun = CACurrentMediaTime()
      autoreleasepool(invoking: body)
      print(String(format: "DONE %@ %.0f s", name, CACurrentMediaTime() - begun))
    }
    job("features") { features(s) }
    job("scalers") { scalers(s, width: 3024, height: 1964) }
    for v in views { job(v.name) { motion(s, v, frames: 24, width: 3024, height: 1964) } }
    for part in ["display", "pace", "snapshots"] { job(part) { display(s, part) } }
    exit(0)
  }
}

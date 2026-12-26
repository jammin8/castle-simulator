import AppKit
import Metal
import QuartzCore
import SceneKit
import simd

private final class Row: NSDictionary, @unchecked Sendable {
  private var names = [String](), held = [String: Any]()
  convenience init(_ names: [String], _ held: [String: Any]) {
    self.init()
    (self.names, self.held) = (names, held)
  }
  override var count: Int { names.count }
  override func object(forKey k: Any) -> Any? { (k as? String).flatMap { held[$0] } }
  override func keyEnumerator() -> NSEnumerator { (names as NSArray).objectEnumerator() }
  override func copy(with zone: NSZone? = nil) -> Any { self }
}

private struct Dice {
  var s: UInt64
  mutating func roll(_ n: Int) -> Int {
    s ^= s << 13
    s ^= s >> 7
    s ^= s << 17
    return Int(s % UInt64(n))
  }
  mutating func shuffle(_ v: Any) -> Any {
    guard let d = v as? [String: Any] else { return v }
    var names = d.keys.sorted()
    if names.count > 1 { for i in stride(from: names.count - 1, to: 0, by: -1) { names.swapAt(i, roll(i + 1)) } }
    var held = [String: Any]()
    for n in names { held[n] = shuffle(d[n]!) }
    return Row(names, held)
  }
}

@main
private struct Check {
  static let device = MTLCreateSystemDefaultDevice()!
  static let queue = device.makeCommandQueue()!
  static let spill = NSTemporaryDirectory() + "firejoin-\(getpid()).txt"
  static var said = ""

  static func hear(_ work: () -> Void) -> Int {
    fflush(stderr)
    let old = dup(2), f = open(spill, O_CREAT | O_TRUNC | O_WRONLY, 0o600)
    dup2(f, 2)
    close(f)
    work()
    usleep(20000)
    fflush(stderr)
    dup2(old, 2)
    close(old)
    said = (try? String(contentsOfFile: spill, encoding: .utf8)) ?? ""
    unlink(spill)
    return said.components(separatedBy: "_outputCount").count - 1
  }

  static func world(_ eye: SCNNode) -> SCNScene {
    let scene = SCNScene()
    scene.background.contents = NSColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 1)
    eye.camera = SCNCamera()
    eye.camera!.zNear = 0.4
    eye.camera!.zFar = 900
    eye.camera!.fieldOfView = 48
    eye.simdPosition = SIMD3(-24, 12, 48)
    eye.simdLook(at: SIMD3(8, 6, 0), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    scene.rootNode.addChildNode(eye)
    let sun = SCNNode()
    sun.light = SCNLight()
    sun.light!.type = .directional
    sun.light!.intensity = 300
    sun.eulerAngles = SCNVector3(-0.9, 0.6, 0)
    scene.rootNode.addChildNode(sun)
    let ground = SCNNode(geometry: SCNPlane(width: 300, height: 300))
    ground.eulerAngles.x = -.pi / 2
    scene.rootNode.addChildNode(ground)
    for i in 0..<40 {
      let box = SCNNode(geometry: SCNBox(width: 1, height: CGFloat(1 + i % 5), length: 1, chamferRadius: 0))
      box.position = SCNVector3(Double(i * 37 % 60) - 30, 1, Double(i * 23 % 50) - 25)
      box.geometry!.firstMaterial!.diffuse.contents = NSColor(hue: Double(i % 7) / 7, saturation: 0.4, brightness: 0.6, alpha: 1)
      scene.rootNode.addChildNode(box)
    }
    return scene
  }

  static func input(_ burning: Bool) -> FireInput {
    var input = FireInput()
    guard burning else { return input }
    input.places = [FirePlace(group: 1, at: .zero, heading: 0.3, size: SIMD3(12, 6, 7))]
    for x in 0..<8 { for z in 0..<3 {
      input.cells.append(FireCell(group: 1, place: SIMD3(Float(x) * 1.5 - 5.2, 1 + Float((x + z) % 3) * 1.6, Float(z) * 2 - 2), size: SIMD3(1.2, 0.8, 1.2), heat: 0.35 + 0.1 * Float(x % 4), flame: 2, char: 0.3))
    } }
    let count = SIMD3(24, 12, 16)
    var d = [Float](repeating: 0, count: count.x * count.y * count.z)
    for z in 5..<11 { for y in 3..<9 { for x in 4..<18 { d[(z * count.y + y) * count.x + x] = 0.05 } } }
    input.smoke = FireSmoke(origin: SIMD3(-14, 0, -24), step: SIMD3(3, 3, 3), count: count, density: d, version: 1)
    return input
  }

  static func texture(_ format: MTLPixelFormat, _ wide: Int, _ high: Int, _ mode: MTLStorageMode) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: high, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]
    d.storageMode = mode
    return device.makeTexture(descriptor: d)!
  }

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let words = Array(CommandLine.arguments.dropFirst()), mode = words.first ?? "start"
    let wide = mode == "time" ? 2840 : 1420, high = mode == "time" ? 1724 : 860
    let eye = SCNNode(), scene = world(eye)
    Air.shared.ground = { _, _ in 0 }
    Air.shared.update(blow: SIMD2(3, 1), gust: 0.2, dt: 5)
    Lens.weavers = words.contains("bare") ? [] : [(source: FireView.shader, weave: FireView.join)]
    #if MIST
    Lens.weavers.append((source: mistShader.replacingOccurrences(of: "#include <metal_stdlib>\nusing namespace metal;\n", with: ""), weave: Mist.weave))
    #endif
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    renderer.pointOfView = eye
    let target = texture(.rgba16Float, wide, high, .shared), deep = texture(.depth32Float, wide, high, .private)
    func draw(_ time: Double) -> Double {
      SCNTransaction.flush()
      let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
      p.colorAttachments[0].texture = target
      p.colorAttachments[0].loadAction = .clear
      p.colorAttachments[0].storeAction = .store
      p.depthAttachment.texture = deep
      p.depthAttachment.loadAction = .clear
      p.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
      renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
      c.commit()
      c.waitUntilCompleted()
      return (c.gpuEndTime - c.gpuStartTime) * 1000
    }

    if mode == "orders" {
      let recipe = Lens.recipe(), library = try! device.makeLibrary(source: recipe.source, options: nil)
      var dice = Dice(s: 4711), loud = 0
      let count = words.count > 1 ? Int(words[1])! : 30
      for k in 0..<count {
        let plan = dice.shuffle(recipe.plan) as! NSDictionary
        let lines = hear {
          let made = SCNTechnique.perform(NSSelectorFromString("techniqueWithDictionary:"), with: plan)!.takeUnretainedValue() as! SCNTechnique
          made.library = library
          eye.camera!.technique = made
          for n in 0..<2 { _ = draw(Double(k) + Double(n) / 60) }
          eye.camera!.technique = nil
        }
        if lines > 0 { loud += 1 }
      }
      print("orders", count, "with lines", loud)
      return
    }

    var lens: Lens!, fire: FireView!, clock = 10.0
    let burning = !words.contains("cold") && !words.contains("bare")
    let lines = hear {
      lens = Lens(eye: eye)
      fire = FireView(scene: scene, eye: eye)
      fire.viewport = CGSize(width: wide, height: high)
    }
    func step() -> Double {
      clock += 1 / 60
      fire.update(input(burning), time: clock, queue: queue)
      lens.update(focus: SIMD3(0, 4, 0), distance: 50, time: clock, dt: 1 / 60)
      return draw(clock)
    }
    if mode == "time" {
      var all = [Double]()
      _ = hear { for k in 0..<240 { let ms = step(); if k >= 60 { all.append(ms) } } }
      all.sort()
      print(String(format: "gpu ms a picture: least %.3f, quarter %.3f, middle %.3f", all[0], all[all.count / 4], all[all.count / 2]), words.dropFirst().first ?? "burning")
      return
    }
    let more = hear { for _ in 0..<(Int(ProcessInfo.processInfo.environment["FRAMES"] ?? "") ?? (mode == "picture" ? 90 : 20)) { _ = step() } }
    var seen = [Float16](repeating: 0, count: wide * high * 4), sum = SIMD3<Double>.zero
    seen.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: wide * 8, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0) }
    for i in stride(from: 0, to: seen.count, by: 4) { sum += SIMD3(Double(seen[i]), Double(seen[i + 1]), Double(seen[i + 2])) }
    sum /= Double(wide * high)
    print("ready", lens.ready, "lines", lines + more, String(format: "mean %.4f %.4f %.4f", sum.x, sum.y, sum.z), said.contains("rror") ? "OTHER: " + said.prefix(400) : "")
    if mode == "picture", words.count > 1 {
      var v = [Float16](repeating: 0, count: wide * high * 4)
      v.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: wide * 8, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0) }
      try! v.withUnsafeBytes { Data($0) }.write(to: URL(fileURLWithPath: words[1]))
    }
    _ = lines
  }
}

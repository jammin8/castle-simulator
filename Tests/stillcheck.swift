import AppKit
import Metal
import QuartzCore
import SceneKit
import simd

@main
struct Check {
  static let device = MTLCreateSystemDefaultDevice()!
  static let kit = PresentKit(device: device)!
  static let wide = 640, high = 400
  static var bad = 0

  static func say(_ ok: Bool, _ text: String) {
    if !ok { bad += 1 }
    print(ok ? "ok  " : "BAD ", text)
  }

  static func world() -> (SCNScene, SCNNode, SCNNode) {
    let scene = SCNScene(), eye = SCNNode()
    scene.background.contents = NSColor.black
    eye.camera = SCNCamera()
    eye.camera?.zNear = 0.2
    eye.camera?.zFar = 300
    eye.camera?.fieldOfView = 48
    eye.position = SCNVector3(0, 1.6, 0)
    scene.rootNode.addChildNode(eye)
    let moon = SCNNode()
    moon.light = SCNLight()
    moon.light?.type = .directional
    moon.eulerAngles = SCNVector3(-0.9, 0.5, 0)
    scene.rootNode.addChildNode(moon)
    for i in 0..<60 {
      let spear = SCNNode(geometry: SCNBox(width: 0.03, height: 4, length: 0.03, chamferRadius: 0))
      spear.geometry?.firstMaterial?.lightingModel = .lambert
      spear.position = SCNVector3(Double(i % 12) * 0.9 - 5, 2, -8 - Double(i / 12) * 5)
      spear.eulerAngles = SCNVector3(0, 0, 0.05 * Double(i % 7 - 3))
      scene.rootNode.addChildNode(spear)
    }
    return (scene, eye, moon)
  }

  static func read(_ t: MTLTexture) -> [Float] {
    let c = kit.queue.makeCommandBuffer()!, b = device.makeBuffer(length: t.width * t.height * 8, options: .storageModeShared)!, e = c.makeBlitCommandEncoder()!
    e.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: t.width, height: t.height, depth: 1), to: b, destinationOffset: 0, destinationBytesPerRow: t.width * 8, destinationBytesPerImage: t.width * t.height * 8)
    e.endEncoding()
    c.commit()
    c.waitUntilCompleted()
    let p = b.contents().bindMemory(to: Float16.self, capacity: t.width * t.height * 4)
    return (0..<t.width * t.height * 4).map { Float(p[$0]) }
  }

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let (scene, eye, _) = world()
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    renderer.pointOfView = eye
    SCNTransaction.flush()
    func draw(_ stage: PresentStage, _ shift: SIMD2<Double> = .zero, _ still: PresentStill? = nil) {
      let c = kit.queue.makeCommandBuffer()!
      stage.draw(renderer, at: 1, shift: shift, in: c)
      still?.add(stage.color, kit, in: c)
      c.commit()
      c.waitUntilCompleted()
    }
    let fine = 8
    let big = PresentStage(device: device, shape: .init(width: wide * fine, height: high * fine, scale: 1, samples: 4))!
    draw(big)
    let large = read(big.color)
    var truth = [Float](repeating: 0, count: wide * high * 3)
    for y in 0..<high * fine { for x in 0..<wide * fine { for k in 0..<3 { truth[(y / fine * wide + x / fine) * 3 + k] += large[(y * wide * fine + x) * 4 + k] / Float(fine * fine) } } }
    func error(_ v: [Float]) -> (rms: Double, light: Double) {
      var sum = 0.0, a = 0.0, b = 0.0
      for i in 0..<wide * high { for k in 0..<3 {
        let d = Double(v[i * 4 + k] - truth[i * 3 + k])
        sum += d * d
        a += Double(v[i * 4 + k])
        b += Double(truth[i * 3 + k])
      } }
      return ((sum / Double(wide * high * 3)).squareRoot(), a / b)
    }
    let one = PresentStage(device: device, shape: .init(width: wide, height: high, scale: 1, samples: 1))!
    let stage = PresentStage(device: device, shape: .init(width: wide, height: high, scale: 1, samples: 4))!
    draw(one)
    let bare = error(read(one.color))
    draw(stage)
    let live = read(stage.color), first = error(live)
    draw(stage)
    say(read(stage.color) == live, "the same moment twice gives the same picture")
    draw(stage, SIMD2(0.25, 0))
    say(read(stage.color) != live, "a shift of a quarter of a pixel moves the edges")
    draw(stage, SIMD2(1, 0))
    let moved = read(stage.color)
    var off = 0
    for y in 0..<high { for x in 1..<wide where abs(moved[(y * wide + x) * 4] - live[(y * wide + x - 1) * 4]) > 0.002 { off += 1 } }
    say(off < wide * high / 1000, "a shift of one pixel gives the same picture one pixel aside: \(off) pixels differ")
    guard let still = PresentStill(device: device, width: wide, height: high) else { fatalError() }
    for spread in [0.25, 0.375, 0.5, 0.625, 0.75, 1] {
      guard let trial = PresentStill(device: device, width: wide, height: high) else { fatalError() }
      for n in 0..<PresentStill.pictures { draw(stage, PresentStill.shift(n, spread: spread), trial) }
      print("      spread \(spread) of a pixel: error \(error(read(trial.mean)).rms)")
    }
    var marks = [(Int, Double, Double)](), before = [Float](), jump: Float = 0
    for n in 0..<PresentStill.pictures {
      draw(stage, PresentStill.shift(n), still)
      let now = read(still.mean)
      if n > 0 { jump = max(jump, zip(now, before).map { abs($0 - $1) }.reduce(0, +) / Float(now.count)) }
      before = now
      if [1, 8, 16, 32, 64].contains(n + 1) {
        let e = error(now)
        marks.append((n + 1, e.rms, e.light))
      }
    }
    print("      error against 256 samples a pixel: no smoothing \(bare.rms), 4 samples \(first.rms)")
    for m in marks { print("      \(m.0) pictures added: error \(m.1), brightness \(m.2) of the true one") }
    say(marks.last!.1 < first.rms / 2, "the finished still is at least twice as close to the truth as the live picture")
    say(abs(marks.last!.2 / first.light - 1) < 0.01, "same brightness as the live picture within 1%: \(marks.last!.2 / first.light)")
    print("      largest mean step from one picture to the next \(jump)")
    exit(bad == 0 ? 0 : 1)
  }
}

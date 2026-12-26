import AppKit
import Metal
import QuartzCore
import SceneKit

@main
struct HeroWarmCheck {
  static let count: () -> Int = {
    guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "texts_count") else { return { -1 } }
    let call = unsafeBitCast(f, to: (@convention(c) () -> Int32).self)
    return { Int(call()) }
  }()

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    guard count() >= 0 else { print("run it with Build/Processor/texts.dylib"); exit(2) }
    _ = NSApplication.shared
    let cold = CommandLine.arguments.contains("--cold"), known = CommandLine.arguments.contains("--known")
    let scene = SCNScene(), eye = SCNNode(), root = scene.rootNode
    eye.camera = SCNCamera()
    eye.camera?.fieldOfView = 40
    eye.camera?.zNear = 0.05
    root.addChildNode(eye)
    func light(_ kind: SCNLight.LightType, _ shadow: Bool, _ at: SCNVector3) {
      let n = SCNNode()
      n.light = SCNLight()
      n.light?.type = kind
      n.light?.castsShadow = shadow
      n.position = at
      n.eulerAngles = SCNVector3(-0.9, 0.5, 0)
      root.addChildNode(n)
    }
    light(.directional, true, SCNVector3(0, 20, 0))
    light(.omni, false, SCNVector3(3, 3, 3))
    light(.ambient, false, SCNVector3(0, 5, 0))
    let floor = SCNNode(geometry: SCNBox(width: 80, height: 0.2, length: 80, chamferRadius: 0))
    floor.position.y = -0.1
    root.addChildNode(floor)
    let heroes = HeroView(root: root)
    heroes.ground = { _, _ in 0 }
    let looks = heroes.looks()
    if !cold { for look in looks { Warmup.also(look.shape, [look.material], shadow: look.shadow) } }
    let view = SCNView(frame: NSRect(x: 0, y: 0, width: 480, height: 300), options: nil)
    view.scene = scene
    view.pointOfView = eye
    SCNTransaction.flush()
    Warmup.run(view, scene, waiting: true)
    print(looks.count, "looks,", count(), "texts after the warm-up")
    var clock = 10.0, bad = 0, melted = false
    var general: General.Order?
    func draw(_ near: Double, _ act: Int, _ hp: Double, _ show: Bool = true) {
      let far = near * 2
      clock += 0.06
      eye.position = SCNVector3(0, 1.2 + far * 0.1, far)
      eye.look(at: SCNVector3(0, 0.9, 0))
      heroes.lens(eye, width: 480, height: 300, wall: clock)
      if show {
        for i in 0..<8 { heroes.pose(i, x: Double(i) * 1.8 - 6.3, y: 0, z: 0, heading: 1.57, acting: act, actedAt: act > 1 ? 14 : 0, hp: hp, moving: act == 1, time: clock) }
      }
      heroes.command(general, time: clock)
      root.enumerateChildNodes { n, _ in
        if let m = n.geometry?.firstMaterial, looks.count > 2, m.shaderModifiers?[.surface] == looks[2].material.shaderModifiers?[.surface], !n.isHidden, n.parent?.isHidden == false { melted = true }
      }
      SCNTransaction.flush()
      _ = view.snapshot()
    }
    func step(_ name: String, _ change: () -> Void) {
      let before = count()
      change()
      let new = count() - before
      if new > 0 { bad += 1 }
      print(new == 0 ? "ok  " : "BAD ", name, new, "built while drawing")
    }
    step("the first picture") { draw(30, 0, 1, false) }
    step("captains appear far off") { for _ in 0..<2 { draw(30, 0, 1) } }
    step("the camera comes close, levels fade") { for i in 0..<14 { draw(30 - Double(i) * 2.1, 1, 1) } }
    step("close bodies and hair arrive") {
      heroes.finish()
      for i in 0..<14 { draw(2.6 - Double(i) * 0.12, 0, 0.5) }
    }
    step("the general appears far off, then comes close") {
      general = General.Order(at: SIMD3(0.9, 0, 1.2), toward: SIMD2(0, 1))
      for i in 0..<16 { draw(30 - Double(i) * 1.8, 0, 0.5) }
      print("     levels", heroes.general?.shares ?? [], "bodies", heroes.general?.triangles ?? [])
    }
    step("the general stands up and goes") { general?.act = "stand"; general?.since = clock; for _ in 0..<3 { draw(3, 0, 0.5) }; general = nil; draw(3, 0, 0.5) }
    step("a captain is marked") { heroes.mark(1, selected: true); draw(3, 0, 0.5) }
    step("blow, signal, stagger") { for a in [2, 3, 4] { draw(3, a, 0.3) } }
    step("they fall") { for _ in 0..<4 { draw(3, 5, 0) } }
    step("the camera leaves, levels fade back") { for i in 0..<14 { draw(3 + Double(i) * 2, 5, 0) } }
    step("a new night") { heroes.reset(); draw(12, 0, 1, false); for _ in 0..<2 { draw(12, 0, 1) } }
    print("fading look was on screen:", melted)
    let before = count(), odd = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
    odd.geometry?.firstMaterial?.shaderModifiers = [.surface: "_surface.roughness = 0.4; // \(UUID().uuidString)"]
    root.addChildNode(odd)
    draw(6, 0, 1)
    print("control: an unknown look builds", count() - before)
    if count() == before { bad += 1 }
    if known { print("known") }
    exit((cold ? bad > 0 : bad == 0) && melted ? 0 : 1)
  }
}

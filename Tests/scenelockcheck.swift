import Cocoa
import SceneKit

@main
final class Check: NSObject, NSApplicationDelegate {
  static func main() {
    let app = NSApplication.shared
    let check = Check()
    app.setActivationPolicy(.accessory)
    app.delegate = check
    app.run()
  }
  var window: NSWindow!
  var view: SCNView!
  let eye = SCNNode(), group = SCNNode(), spare = SCNNode()
  var movers = [SCNNode]()
  var calls = [(String, () -> Void)]()
  var walls = [String: [Double]]()
  var round = 0
  var timer: Timer?
  let shape = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
  let other = SCNSphere(radius: 0.5)
  let system = SCNParticleSystem()

  func applicationDidFinishLaunching(_ note: Notification) {
    let rect = NSRect(x: 0, y: 0, width: 900, height: 560)
    window = NSWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "Scene lock check"
    view = SCNView(frame: rect, options: nil)
    window.contentView = view
    let world = SCNScene()
    view.scene = world
    view.preferredFramesPerSecond = 60
    view.isPlaying = true
    eye.camera = SCNCamera()
    eye.camera?.zFar = 500
    eye.position = SCNVector3(0, 4, 30)
    world.rootNode.addChildNode(eye)
    view.pointOfView = eye
    for i in 0..<1500 {
      let box = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
      box.firstMaterial?.diffuse.contents = NSColor(hue: Double(i % 97) / 97, saturation: 0.5, brightness: 0.8, alpha: 1)
      let node = SCNNode(geometry: box)
      node.position = SCNVector3(Double(i % 40) * 2 - 40, Double(i / 40) - 4, Double(i % 7) * -3)
      world.rootNode.addChildNode(node)
      movers.append(node)
    }
    let back = SCNPlane(width: 400, height: 200)
    back.firstMaterial?.lightingModel = .constant
    back.firstMaterial?.shaderModifiers = [.fragment: "float s=0.0; for(int i=0;i<900;i++){ s=fract(sin(s*12.9+_surface.diffuseTexcoord.x*78.2+float(i))*437.5); } _output.color=float4(s*0.2,s*0.3,0.3,1.0);"]
    let wall = SCNNode(geometry: back)
    wall.position = SCNVector3(0, 0, -40)
    world.rootNode.addChildNode(wall)
    world.rootNode.addChildNode(group)
    shape.firstMaterial?.setValue(Float(0), forKey: "power")
    group.addParticleSystem(system)
    window.setFrameOrigin(NSPoint(x: 20, y: 20))
    window.orderFrontRegardless()
    list()
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.run() }
  }

  func list() {
    let node = movers[7], material = movers[8].geometry!.firstMaterial!
    var flip = false
    calls = [
      ("nothing", {}),
      ("node.simdWorldTransform read", { _ = self.eye.simdWorldTransform }),
      ("node.simdWorldPosition read", { _ = node.simdWorldPosition }),
      ("node.presentation (object only)", { _ = self.eye.presentation }),
      ("presentation.simdWorldTransform read", { _ = self.eye.presentation.simdWorldTransform }),
      ("presentation.simdPosition read", { _ = self.eye.presentation.simdPosition }),
      ("presentation.camera.fieldOfView read", { _ = self.eye.presentation.camera?.fieldOfView }),
      ("node.simdPosition write", { node.simdPosition.y += 0.001 }),
      ("node.simdWorldTransform write", { node.simdWorldTransform = node.simdWorldTransform }),
      ("node.isHidden write", { node.isHidden.toggle() }),
      ("material.setValue", { material.setValue(Float.random(in: 0...1), forKey: "power") }),
      ("material.diffuse.contents colour", { material.diffuse.contents = NSColor(white: .random(in: 0...1), alpha: 1) }),
      ("node.geometry swap", { flip.toggle(); node.geometry = flip ? self.other : self.shape }),
      ("node.geometry.boundingBox read", { _ = node.geometry?.boundingBox }),
      ("node.boundingBox read", { _ = self.group.boundingBox }),
      ("addChildNode + remove", { self.group.addChildNode(self.spare); self.spare.removeFromParentNode() }),
      ("childNode(withName:)", { _ = self.view.scene?.rootNode.childNode(withName: "none", recursively: true) }),
      ("particle birthRate write", { self.system.birthRate = .random(in: 0...1) }),
      ("view.projectPoint", { _ = self.view.projectPoint(SCNVector3(0, 0, 0)) }),
      ("view.hitTest", { _ = self.view.hitTest(CGPoint(x: 100, y: 100), options: nil) }),
      ("view.isNode(insideFrustumOf:)", { _ = self.view.isNode(node, insideFrustumOf: self.eye) }),
      ("view.pointOfView read", { _ = self.view.pointOfView }),
      ("SCNTransaction begin/commit empty", { SCNTransaction.begin(); SCNTransaction.commit() }),
      ("SCNTransaction begin/commit nested", { SCNTransaction.begin(); node.simdPosition.y += 0.001; SCNTransaction.commit() }),
      ("SCNTransaction.flush", { node.simdPosition.y += 0.001; SCNTransaction.flush() }),
      ("SCNTransaction.lock/unlock", { SCNTransaction.lock(); SCNTransaction.unlock() }),
      ("SCNTransaction.disableActions write", { SCNTransaction.disableActions = true }),
    ]
  }

  func run() {
    var order = Array(calls.indices)
    order.shuffle()
    var at = 0
    let timer = Timer(timeInterval: 0.0071, repeats: true) { [weak self] timer in
      guard let self else { return }
      if at == order.count {
        at = 0
        self.round += 1
        order.shuffle()
        if self.round == 60 { timer.invalidate(); self.report(); return }
      }
      let (name, job) = self.calls[order[at]]
      at += 1
      let start = CACurrentMediaTime()
      job()
      self.walls[name, default: []].append((CACurrentMediaTime() - start) * 1000)
    }
    RunLoop.main.add(timer, forMode: .common)
  }

  func report() {
    for (name, _) in calls {
      let v = walls[name]!.sorted()
      let waits = v.filter { $0 > 1 }.count
      print(name.padding(toLength: 40, withPad: " ", startingAt: 0),
        String(format: "p50 %7.3f  p95 %7.3f  max %7.3f ms  over 1 ms: %3.0f%%", v[v.count / 2], v[v.count * 95 / 100], v.last!, Double(waits) / Double(v.count) * 100))
    }
    exit(0)
  }
}

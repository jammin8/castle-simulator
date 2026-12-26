import AppKit
import QuartzCore
import SceneKit

@main
struct Check {
  static var bad = 0

  static func say(_ ok: Bool, _ text: String) {
    if !ok { bad += 1 }
    print(ok ? "ok  " : "BAD ", text)
  }

  static func wait(_ seconds: Double) {
    let end = Date(timeIntervalSinceNow: seconds)
    while end.timeIntervalSinceNow > 0 {
      if let event = NSApplication.shared.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApplication.shared.sendEvent(event) }
    }
  }

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 320, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    let view = Presenter(frame: NSRect(x: 0, y: 0, width: 320, height: 200), options: nil)
    let scene = SCNScene(), eye = SCNNode(), box = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
    eye.camera = SCNCamera()
    eye.position = SCNVector3(0, 0, 5)
    scene.rootNode.addChildNode(eye)
    scene.rootNode.addChildNode(box)
    box.runAction(.repeatForever(.rotateBy(x: 0, y: 6, z: 0, duration: 1)))
    view.antialiasingMode = .multisampling4X
    view.scene = scene
    view.pointOfView = eye
    window.contentView = view
    window.orderFrontRegardless()
    view.isPlaying = true
    let counter = Counter()
    view.delegate = counter
    wait(1)
    let live = counter.count
    say(live > 20, "it draws while time runs: \(live) pictures in 1 s")
    view.timePace = 0
    wait(0.5)
    say(view.stillPictures == 0, "without leave to rest nothing is added up: \(view.stillPictures)")
    view.restsWhenStill = true
    wait(1.8)
    say(view.stillPictures == PresentStill.pictures, "at rest it adds up \(view.stillPictures) of \(PresentStill.pictures) pictures")
    var from = counter.count
    wait(0.5)
    say(counter.count == from, "then it stops drawing: \(counter.count - from) pictures in half a second")
    eye.position = SCNVector3(0.2, 0, 5)
    SCNTransaction.flush()
    from = counter.count
    wait(0.3)
    say(counter.count > from, "a moved camera starts it again: \(counter.count - from) pictures")
    wait(1.8)
    from = counter.count
    view.touch()
    wait(0.3)
    say(counter.count > from + 5, "a touch starts it again: \(counter.count - from) pictures")
    view.timePace = 1
    wait(0.2)
    from = counter.count
    wait(0.5)
    say(counter.count > from + 10 && view.stillPictures == 0, "time running again draws live: \(counter.count - from) pictures in half a second")
    window.orderOut(nil)
    exit(bad == 0 ? 0 : 1)
  }
}

final class Counter: NSObject, SCNSceneRendererDelegate {
  private let gate = NSLock()
  private var n = 0
  var count: Int { gate.withLock { n } }
  func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) { gate.withLock { n += 1 } }
}

import AppKit
import ObjectiveC
import QuartzCore
import SceneKit

enum Governor { static func recordGpuTime(_ ms: Double) {} }

final class Tally {
  static let gate = NSLock()
  static var seen = [String: Int]()
  static var stacks = [String: [String]]()
  static func add(_ layer: CAMetalLayer) {
    let name = "\(type(of: layer)) of \(layer.delegate.map { "\(type(of: $0))" } ?? "nobody")"
    gate.lock()
    seen[name, default: 0] += 1
    if stacks[name] == nil && seen[name] == 5 { stacks[name] = Array(Thread.callStackSymbols.dropFirst(2).prefix(16)) }
    gate.unlock()
  }
  static func take() -> [String: Int] {
    gate.lock()
    defer {
      seen = [:]
      gate.unlock()
    }
    return seen
  }
}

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
    let method = class_getInstanceMethod(CAMetalLayer.self, #selector(CAMetalLayer.nextDrawable))!
    typealias Next = @convention(c) (CAMetalLayer, Selector) -> CAMetalDrawable?
    let old = unsafeBitCast(method_getImplementation(method), to: Next.self)
    let block: @convention(block) (CAMetalLayer) -> CAMetalDrawable? = { layer in
      Tally.add(layer)
      return old(layer, #selector(CAMetalLayer.nextDrawable))
    }
    method_setImplementation(method, imp_implementationWithBlock(block))
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 320, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    let view = StageView(frame: NSRect(x: 0, y: 0, width: 320, height: 200), options: nil)
    let scene = SCNScene(), eye = SCNNode(), box = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
    eye.camera = SCNCamera()
    eye.position = SCNVector3(0, 0, 5)
    scene.rootNode.addChildNode(eye)
    scene.rootNode.addChildNode(box)
    box.runAction(.repeatForever(.rotateBy(x: 0, y: 6, z: 0, duration: 1)))
    view.scene = scene
    view.pointOfView = eye
    view.preferredFramesPerSecond = 60
    window.contentView = view
    window.orderFrontRegardless()
    view.isPlaying = true
    wait(1)


    _ = Tally.take()
    wait(2)
    let count = Tally.take()
    print("      pictures in 2 s: \(count)")
    for (name, stack) in Tally.stacks { print("      \(name)\n        " + stack.map { String($0.dropFirst(4)) }.joined(separator: "\n        ")) }
    say(count.keys.filter { $0.contains("StageView") }.isEmpty, "SceneKit's own view draws nothing while the presenter is on")
    say((count.first { $0.key.contains("Presenter") }?.value ?? 0) > 60, "the presenter draws")
    window.orderOut(nil)
    exit(bad == 0 ? 0 : 1)
  }
}

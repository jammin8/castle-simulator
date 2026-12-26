#if JOINED && PACE
import Cocoa
import SceneKit
@testable import vesper

final class Ear: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
  private let lock = NSLock()
  private var heard = [String: (Int, Int, Int)]()
  weak var next: SCNSceneRendererDelegate?
  func note(_ name: String, _ r: SCNSceneRenderer) {
    let encoder = r.currentRenderCommandEncoder != nil, pass = r.currentRenderPassDescriptor.colorAttachments[0].texture != nil
    lock.withLock {
      let old = heard[name] ?? (0, 0, 0)
      heard[name] = (old.0 + 1, old.1 + (encoder ? 1 : 0), old.2 + (pass ? 1 : 0))
    }
  }
  func clear() { lock.withLock { heard.removeAll() } }
  func read() -> [String: (Int, Int, Int)] { lock.withLock { heard } }
  func renderer(_ r: SCNSceneRenderer, updateAtTime t: TimeInterval) { note("updateAtTime", r); next?.renderer?(r, updateAtTime: t) }
  func renderer(_ r: SCNSceneRenderer, didApplyAnimationsAtTime t: TimeInterval) { note("didApplyAnimations", r); next?.renderer?(r, didApplyAnimationsAtTime: t) }
  func renderer(_ r: SCNSceneRenderer, didSimulatePhysicsAtTime t: TimeInterval) { note("didSimulatePhysics", r); next?.renderer?(r, didSimulatePhysicsAtTime: t) }
  func renderer(_ r: SCNSceneRenderer, didApplyConstraintsAtTime t: TimeInterval) { note("didApplyConstraints", r); next?.renderer?(r, didApplyConstraintsAtTime: t) }
  func renderer(_ r: SCNSceneRenderer, willRenderScene s: SCNScene, atTime t: TimeInterval) { note("willRenderScene", r); next?.renderer?(r, willRenderScene: s, atTime: t) }
  func renderer(_ r: SCNSceneRenderer, didRenderScene s: SCNScene, atTime t: TimeInterval) { note("didRenderScene", r); next?.renderer?(r, didRenderScene: s, atTime: t) }
}

@MainActor
enum Calls {
  static let ear = Ear()
  static func run() {
    Lab.launch(hidden: true) { @MainActor g in
      await Reel.watchSiege(g, minute: 6)
      Grab.shared.hook(g.field)
      ear.next = g.field.delegate === g.pace ? nil : g.field.delegate
      func state(_ any: Any, _ names: [String]) -> String {
        var found = [String]()
        func dig(_ v: Any, _ deep: Int) {
          for c in Mirror(reflecting: v).children {
            if let n = c.label, names.contains(n) { found.append("\(n) \(c.value)") } else if deep > 0, "\(type(of: c.value))".contains("Governor") { dig(c.value, deep - 1) }
          }
        }
        dig(any, 3)
        return found.joined(separator: ", ")
      }
      let names = ["renderSampleCount", "gpuSampleCount", "usingGpuTimestamps", "sharedEmaRenderMs", "sharedEmaGpuMs", "latestRenderIntervalMs", "latestEncodeMs", "currentTier", "tier"]
      say("the view asks:", g.field.delegate.map { "\(type(of: $0))" } ?? "nobody", "| after it:", Mirror(reflecting: g.pace).children.first { $0.label == "next" }.map { "\($0.value)" } ?? "?")
      for (label, on) in [("lens on", true), ("lens off", false)] {
        let camera = g.field.eye.camera!, kept = camera.technique
        if !on { camera.technique = nil }
        await Lab.play(g, 3)
        g.field.delegate = ear
        ear.clear()
        let drew = Grab.shared.offered, t = CACurrentMediaTime()
        while CACurrentMediaTime() - t < 5 { if g.field.delegate !== ear { ear.next = nil; g.field.delegate = ear }; await Lab.wait(0.02) }
        let n = Grab.shared.offered - drew, all = ear.read()
        say("CALLS \(label): \(n) pictures reached the screen in 5 s")
        for name in ["updateAtTime", "didApplyAnimations", "didSimulatePhysics", "didApplyConstraints", "willRenderScene", "didRenderScene"] {
          let c = all[name] ?? (0, 0, 0)
          say("  \(name): \(c.0) times, with a render command encoder \(c.1), with a target texture \(c.2)")
        }
        if !on { camera.technique = kept }
      }
      for e in g.field.parts?.entries ?? [] where e.name == "Governor" { say("GOVERNOR", state(e.part, names)) }
    }
  }
}
#endif

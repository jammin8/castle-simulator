import Cocoa
import SceneKit
@testable import vesper

enum Stand {
  static func flag(_ name: String) -> String? {
    if CommandLine.arguments.contains("--\(name)") { return "1" }
    return CommandLine.arguments.first { $0.hasPrefix("--\(name)=") }.map { String($0.dropFirst(name.count + 3)) }
  }
  static func number(_ name: String, _ fallback: Double) -> Double { flag(name).flatMap(Double.init) ?? fallback }
  static let lane = ProcessInfo.processInfo.environment["QA_LANE"] != nil
  static let count = Count()

  final class Count: NSObject, SCNSceneRendererDelegate {
    var pictures = 0
    func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) { pictures += 1 }
  }

  static var out: String { flag("out") ?? "/tmp/vesper-qa" }

  static func headless(_ width: Double = 1500, _ height: Double = 910) -> Game {
    let g = Game()
    let r = NSRect(x: 0, y: 0, width: width, height: height)
    g.window = NSWindow(contentRect: r, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    g.window.isReleasedWhenClosed = false
    g.window.contentMinSize = NSSize(width: 960, height: 620)
    g.window.delegate = g
    g.field = Field(frame: r, options: nil)
    g.field.setup()
    g.field.isPlaying = false
    #if CURTAIN
    var loaded = false
    g.field.loadParts({ _ in }) { loaded = true }
    while !loaded { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
    #elseif CROWD
    g.field.loadParts()
    #endif
    g.field.reset(g.battle)
    #if JOINED
    g.joined(r)
    #else
    g.hud = HUD(frame: r)
    g.hud.game = g
    #endif
    g.hud.wantsLayer = true
    for view in [g.field as NSView, g.hud as NSView] {
      view.autoresizingMask = [.width, .height]
      g.window.contentView!.addSubview(view)
    }
    g.window.alphaValue = 0
    g.window.ignoresMouseEvents = true
    g.field.delegate = count
    if lane, Stand.flag("window") == "yes" { g.window.orderBack(nil) }
    g.window.makeFirstResponder(g.hud)
    #if KEEP
    _ = g.keep
    #endif
    return g
  }

  static func night(_ g: Game, attacking: Bool = true, seed: UInt64, minute: Double = 0, difficulty: Int = 1) {
    g.difficulty = difficulty
    #if MUSTER
    g.seed = seed
    g.nights = 0
    g.start(attacking)
    #if PRELUDE
    g.prelude = nil
    #endif
    guard let next = g.siege else { say("no battle after the start"); return }
    while next.clock < minute * 60, next.winner == nil {
      next.tick()
      g.field.sky.step(next.clock - g.field.sky.elapsed)
    }
    _ = next.drain()
    g.after = g.look(at: next)
    g.before = g.after
    g.carried = 0
    g.field.stage = g.after
    g.field.lastSync = -1
    g.mirror(g.after)
    g.field.show(g.after, g.battle)
    #else
    g.start(attacking)
    var start = Siege.Start()
    start.attacker = attacking
    start.difficulty = difficulty
    start.seed = seed
    #if SEED
    start.options.orderDelay = 0
    g.seed = seed
    #endif
    let next = Siege(start)
    next.spectating = true
    while next.clock < minute * 60, next.winner == nil { next.tick() }
    g.siege = next
    g.after = g.look(at: next)
    g.before = g.after
    g.carried = 0
    #if STORM
    g.field.sky = Weather(seed: seed, length: start.tuning.length, storm: next.start.storm)
    #else
    g.field.sky = Weather(seed: seed, length: Siege.Start().tuning.length)
    #endif
    g.field.sky.step(next.clock)
    g.field.stage = g.after
    g.field.lastSync = -1
    g.mirror(g.after)
    g.field.show(g.after, g.battle)
    #endif
    g.elapsed = next.clock
    #if CROWD
    g.seen = next.clock
    g.news = []
    if flag("asbuilt") != nil {
      g.crowd = Crowd(seed: seed) { Double(groundHeight(Float($0), Float($1))) }
    } else {
      g.crowd = Crowd(seed: seed, ground: { Double(groundHeight(Float($0), Float($1))) })
    }
    g.field.parts?.reset(g.moment(0))
    #endif
    g.paused = false
  }

  static func step(_ g: Game, _ dt: Double) {
    g.previous = CACurrentMediaTime() - dt
    g.tick()
  }
}

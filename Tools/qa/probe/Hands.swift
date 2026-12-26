import Cocoa
import SceneKit
@testable import vesper

final class Pinch: NSEvent {
  var zoom = 0.0, twist: Float = 0, at = CGPoint.zero, flags: NSEvent.ModifierFlags = []
  override var magnification: CGFloat { zoom }
  override var rotation: Float { twist }
  override var locationInWindow: NSPoint { at }
  override var modifierFlags: NSEvent.ModifierFlags { flags }
}

final class Hands {
  let g: Game
  var w: NSWindow { g.window }
  init(_ g: Game) { self.g = g }

  func mouse(_ t: NSEvent.EventType, _ p: CGPoint, _ n: Int = 1, _ m: NSEvent.ModifierFlags = []) {
    let e = NSEvent.mouseEvent(
      with: t, location: p, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
      context: nil, eventNumber: 0, clickCount: n, pressure: 1)!
    g.hud.pointer = p
    if w.isKeyWindow { NSApp.sendEvent(e); return }
    switch t {
    case .leftMouseDown: g.hud.mouseDown(with: e)
    case .leftMouseUp: g.hud.mouseUp(with: e)
    case .leftMouseDragged: g.hud.mouseDragged(with: e)
    default: NSApp.sendEvent(e)
    }
  }
  func tap(_ p: CGPoint, _ n: Int = 1, _ m: NSEvent.ModifierFlags = []) {
    mouse(.leftMouseDown, p, n, m)
    mouse(.leftMouseUp, p, n, m)
  }
  func twice(_ p: CGPoint) { tap(p); tap(p, 2) }
  func drag(_ a: CGPoint, _ b: CGPoint, _ m: NSEvent.ModifierFlags = [], steps: Int = 8, between: (() -> Void)? = nil) {
    mouse(.leftMouseDown, a, 1, m)
    for i in 1...steps {
      let t = Double(i) / Double(steps)
      mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), 1, m)
      between?()
    }
    mouse(.leftMouseUp, b, 1, m)
  }
  func key(_ code: UInt16, _ text: String, down: Bool = true, again: Bool = false, _ m: NSEvent.ModifierFlags = []) {
    let e = NSEvent.keyEvent(
      with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: w.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: again, keyCode: code)!
    send(e)
  }
  func send(_ e: NSEvent) {
    if w.isKeyWindow { NSApp.sendEvent(e) } else {
      NSApp.sendEvent(e)
      if NSApp.keyWindow == nil, e.type == .keyDown || e.type == .keyUp || e.type == .flagsChanged { w.sendEvent(e) }
    }
  }
  func press(_ code: UInt16, _ text: String, _ m: NSEvent.ModifierFlags = []) {
    key(code, text, down: true, m)
    key(code, text, down: false, m)
  }
  func shift(_ on: Bool) {
    let e = NSEvent.keyEvent(
      with: .flagsChanged, location: .zero, modifierFlags: on ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: w.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56)!
    send(e)
  }
  func slide(_ dx: Double, _ dy: Double, precise: Bool = true, _ m: CGEventFlags = []) {
    let e = CGEvent(scrollWheelEvent2Source: nil, units: precise ? .pixel : .line, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0)!
    e.flags = m
    target(NSPoint(x: 700, y: 450))?.scrollWheel(with: NSEvent(cgEvent: e)!)
  }
  func target(_ p: CGPoint) -> NSView? { w.contentView?.hitTest(p) }
  func pinch(_ by: Double, _ p: CGPoint) {
    let e = Pinch()
    e.zoom = by
    e.at = p
    target(p)?.magnify(with: e)
  }
  func twist(_ by: Float, _ p: CGPoint) {
    let e = Pinch()
    e.twist = by
    e.at = p
    target(p)?.rotate(with: e)
  }
  func screen(_ x: Double, _ z: Double, up: Double = 1) -> CGPoint? {
    g.field.point(SCNVector3(x, Double(groundHeight(Float(x), Float(z))) + up, z))
  }

  static func same(_ a: CameraPose, _ b: CameraPose, _ e: Double = 1e-6) -> Bool {
    abs(a.x - b.x) < e && abs(a.z - b.z) < e && abs(a.angle - b.angle) < e && abs(a.pitch - b.pitch) < e && abs(a.distance - b.distance) < e && abs(a.rise - b.rise) < e
  }

#if !JOINED
  static func run() {
    let g = Stand.headless()
    let h = Hands(g)
    let minute = Stand.number("minute", 8)
    let middle = CGPoint(x: 750, y: 450)
    func fresh() {
      Stand.night(g, seed: 7, minute: minute)
      g.hud.refresh()
    }
    func wait(_ n: Int) { for _ in 0..<n { Stand.step(g, 1.0 / 60) }; g.hud.refresh() }

    say("HANDS: UX.md section 2, one line each")
    fresh()
    var heard: [String] = []
    let ear = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .flagsChanged]) { e in
      heard.append("\(e.type.rawValue)\(e.window === g.window ? "" : "?")")
      return e
    }
    let was = g.paused
    h.press(49, " ")
    let toggled = g.paused != was
    h.press(49, " ")
    h.tap(middle)
    say("harness check: window number \(g.window.windowNumber), events heard \(heard), Space reached the view \(toggled), first responder is the hud \(g.window.firstResponder === g.hud)")
    if let ear { NSEvent.removeMonitor(ear) }
    guard toggled, heard.count >= 6 else { say("HARNESS FAULT: events do not reach the window, results below mean nothing"); exit(3) }
    for (code, name) in [(13, "W"), (1, "S"), (0, "A"), (2, "D"), (12, "Q"), (14, "E"), (126, "Up"), (125, "Down"), (123, "Left"), (124, "Right")] as [(UInt16, String)] {
      let a = g.field.pose
      h.key(code, name.lowercased())
      wait(30)
      h.key(code, name.lowercased(), down: false)
      let b = g.field.pose
      wait(90)
      let c = g.field.pose
      wait(30)
      Verdicts.check(!same(a, b, 0.05), "key \(name) flies the view", "moved \(String(format: "%.2f", hypot(b.x - a.x, b.z - a.z) + abs(b.rise - a.rise))) m in 0.5 s")
      Verdicts.check(same(c, g.field.pose, 0.001), "key \(name) let go: view comes to rest")
      g.overview()
    }
    let still = g.field.pose
    h.slide(40, 25)
    Verdicts.check(!same(still, g.field.pose, 0.01), "slide pans")
    let before = g.field.pose
    h.pinch(0.2, middle)
    Verdicts.check(g.field.pose.distance < before.distance, "pinch out brings the view closer", "\(before.distance) to \(g.field.pose.distance)")
    let turned = g.field.pose
    h.twist(25, middle)
    Verdicts.check(abs(g.field.pose.angle - turned.angle) > 0.2, "twist turns")
    let small = g.field.pose
    h.twist(6, middle)
    Verdicts.check(same(small, g.field.pose), "twist under 12 degrees does nothing", "turned \(abs(g.field.pose.angle - small.angle) * 180 / .pi) degrees")
    let looking = g.field.eye.simdWorldPosition
    h.mouse(.rightMouseDown, middle)
    for i in 1...10 { h.mouse(.rightMouseDragged, CGPoint(x: middle.x + Double(i) * 8, y: middle.y)) }
    h.mouse(.rightMouseUp, CGPoint(x: middle.x + 80, y: middle.y))
    Verdicts.check(simd_distance(looking, g.field.eye.simdWorldPosition) < 0.5, "right-drag looks around from where you are", "eye moved \(simd_distance(looking, g.field.eye.simdWorldPosition)) m")

    g.overview()
    wait(2)
    let own = g.battle.units.filter { $0.attacker == g.side && $0.hp > 0 }
    let seen = own.compactMap { u in h.screen(u.x, u.z).map { (u, $0) } }.filter { g.hud.bounds.insetBy(dx: 60, dy: 130).contains($0.1) }
    say("own companies in view:", seen.count, "of", own.count)
    if let (u, p) = seen.first {
      h.tap(p)
      wait(1)
      Verdicts.check(g.selected.contains(u.id), "click on a soldier chooses the company", "chosen \(g.selected.sorted()), wanted \(u.id)")
      let place = CGPoint(x: 900, y: 420), was = g.siege?.dispatches.count ?? 0
      let pose = g.field.pose
      h.tap(place)
      wait(1)
      Verdicts.check((g.siege?.dispatches.count ?? 0) == was, "a single click never moves anyone")
      h.twice(place)
      wait(2)
      Verdicts.check((g.siege?.dispatches.count ?? 0) > was, "double-click sends (reaches the simulation)", "dispatches \(was) to \(g.siege?.dispatches.count ?? 0), message '\(g.message)'")
      Verdicts.check(same(pose, g.field.pose, 0.01), "choosing and sending leave the camera alone")
    }
    h.press(53, "\u{1b}")
    wait(1)
    Verdicts.check(g.selected.isEmpty, "Esc lets the choice go")
    if g.menu { g.menu = false; g.paused = false }
    h.drag(CGPoint(x: 100, y: 160), CGPoint(x: 1400, y: 760)) { g.hud.refresh() }
    wait(1)
    Verdicts.check(!g.selected.isEmpty, "drag a box chooses several", "\(g.selected.count) chosen")
    h.drag(CGPoint(x: 700, y: 860), CGPoint(x: 704, y: 880))
    wait(1)
    say("after a tiny drag on the sky, chosen:", g.selected.count)

    say("ODD INPUT")
    fresh()
    h.mouse(.leftMouseDown, CGPoint(x: 300, y: 300))
    for x in stride(from: 300.0, through: 2600, by: 230) { h.mouse(.leftMouseDragged, CGPoint(x: x, y: -200)); g.hud.refresh() }
    h.mouse(.leftMouseUp, CGPoint(x: 2600, y: -200))
    wait(2)
    let after = g.field.pose
    h.mouse(.leftMouseDragged, CGPoint(x: 500, y: 500))
    wait(1)
    Verdicts.check(same(after, g.field.pose), "drag out of the window and let go: nothing stays held")
    h.mouse(.leftMouseDown, CGPoint(x: 300, y: 300))
    h.mouse(.leftMouseDragged, CGPoint(x: 500, y: 500))
    g.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
    wait(2)
    let ids = g.selected
    h.mouse(.leftMouseDragged, CGPoint(x: 1300, y: 700))
    g.paused = false
    wait(3)
    say("window lost during a drag; chosen before and after:", ids.count, g.selected.count)
    fresh()
    h.key(13, "w")
    wait(20)
    h.press(49, " ")
    let paused = g.paused, held = g.field.pose
    wait(20)
    Verdicts.check(paused, "Space pauses")
    say("W held through a pause: view", same(held, g.field.pose, 0.01) ? "stopped" : "kept flying")
    h.press(49, " ")
    Verdicts.check(!g.paused, "Space goes on")
    h.key(13, "w", down: false)
    wait(120)
    let rest = g.field.pose
    wait(60)
    Verdicts.check(same(rest, g.field.pose, 0.001), "after the pause and letting go of W the view rests")
    h.key(13, "w")
    wait(10)
    h.key(13, "w", again: true, .command)
    h.key(13, "w", down: false, .command)
    wait(120)
    let r2 = g.field.pose
    wait(60)
    Verdicts.check(same(r2, g.field.pose, 0.001), "Command pressed while flying: no key sticks")
    h.key(13, "w")
    wait(10)
    g.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
    wait(120)
    let r3 = g.field.pose
    wait(60)
    Verdicts.check(same(r3, g.field.pose, 0.001), "window lost while flying: no key sticks")
    fresh()
    var clicks = 0
    for i in 0..<200 {
      h.tap(CGPoint(x: 200 + Double(i * 37 % 1100), y: 150 + Double(i * 53 % 600)), 1 + i % 3)
      clicks += 1
      if i % 10 == 0 { wait(1) }
    }
    Verdicts.check(true, "\(clicks) quick clicks anywhere, no crash", "menu \(g.menu) paused \(g.paused) chosen \(g.selected.count)")
    for code in 0..<128 where ![12, 53, 40].contains(code) {
      h.press(UInt16(code), "x")
      if code % 16 == 0 { wait(1) }
    }
    Verdicts.check(true, "every key code pressed, no crash", "menu \(g.menu) paused \(g.paused)")
    say("HANDS failures:", Verdicts.bad)
  }
#endif
}

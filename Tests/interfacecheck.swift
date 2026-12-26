import Cocoa
import SceneKit

final class Gesture: NSEvent {
  var zoom = 0.0, twist: Float = 0, at = CGPoint.zero, moment: NSEvent.Phase = .changed
  override var magnification: CGFloat { zoom }
  override var rotation: Float { twist }
  override var locationInWindow: NSPoint { at }
  override var modifierFlags: NSEvent.ModifierFlags { [] }
  override var phase: NSEvent.Phase { moment }
}

func check(_ ok: Bool, _ s: String) {
  print(ok ? "ok   " : "FAIL ", s)
  if !ok {
    fflush(stdout)
    exit(1)
  }
}


@main
struct InterfaceTest {
  static let root = CommandLine.arguments[1]
  static let named = "vesper-test-\(ProcessInfo.processInfo.processIdentifier)"
  static let store = UserDefaults(suiteName: named)!
  static func stage(_ w: Double, _ h: Double) -> Game {
    let g = Game()
    let r = NSRect(x: 0, y: 0, width: w, height: h)
    g.window = NSWindow(contentRect: r, styleMask: [.titled], backing: .buffered, defer: false)
    g.window.isReleasedWhenClosed = false
    g.field = Field(frame: r)
    g.field.eye.camera = SCNCamera()
    g.hud = HUD(frame: r, eye: g.field.eye, flight: g.flight)
    g.wire()
    g.hud.memory = store
    g.hud.reduceMotion = true
    g.window.contentView!.addSubview(g.hud)
    return g
  }
  static func mouse(_ g: Game, _ t: NSEvent.EventType, _ p: CGPoint, _ n: Int = 1, _ m: NSEvent.ModifierFlags = []) {
    let e = NSEvent.mouseEvent(
      with: t, location: p, modifierFlags: m, timestamp: 0, windowNumber: g.window.windowNumber, context: nil,
      eventNumber: 0, clickCount: n, pressure: 1)!
    g.hud.pointer = p
    switch t {
    case .leftMouseDown: g.hud.mouseDown(with: e)
    case .leftMouseDragged: g.hud.mouseDragged(with: e)
    case .leftMouseUp: g.hud.mouseUp(with: e)
    case .rightMouseDragged: g.hud.rightMouseDragged(with: e)
    case .rightMouseUp: g.hud.rightMouseUp(with: e)
    default: g.hud.rightMouseDown(with: e)
    }
    g.hud.refresh()
  }
  static func tap(_ g: Game, _ p: CGPoint, _ n: Int = 1, _ m: NSEvent.ModifierFlags = []) {
    mouse(g, .leftMouseDown, p, n, m)
    mouse(g, .leftMouseUp, p, n, m)
  }
  static func twice(_ g: Game, _ p: CGPoint) {
    tap(g, p)
    tap(g, p, 2)
  }
  static func drag(_ g: Game, _ a: CGPoint, _ b: CGPoint, _ m: NSEvent.ModifierFlags = [], count: Int = 1) {
    mouse(g, .leftMouseDown, a, count, m)
    mouse(g, .leftMouseDragged, b, count, m)
    mouse(g, .leftMouseUp, b, count, m)
  }
  static func scroll(_ g: Game, _ x: Int32, _ y: Int32, precise: Bool = true) {
    let e = CGEvent(
      scrollWheelEvent2Source: nil, units: precise ? .pixel : .line, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)!
    g.hud.scrollWheel(with: NSEvent(cgEvent: e)!)
    g.hud.refresh()
  }
  static func key(_ g: Game, _ code: UInt16, _ text: String, _ mods: NSEvent.ModifierFlags = []) {
    g.hud.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: g.window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
    g.hud.refresh()
  }
  static func up(_ g: Game, _ code: UInt16) {
    g.hud.keyUp(with: NSEvent.keyEvent(with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: g.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
    g.hud.refresh()
  }
  static func press(_ g: Game, _ id: String, _ n: Int = 1) {
    guard let r = g.hud.controls.first(where: { $0.id == id })?.rect else { return check(false, "no control \(id)") }
    tap(g, CGPoint(x: r.midX, y: r.midY), n)
  }
  static func begin(_ side: Bool, _ w: Double = 1512, _ h: Double = 982) -> Game {
    let g = stage(w, h)
    g.start(side)
    g.hud.refresh()
    g.hud.home()
    g.state.paused = false
    g.hud.pointer = CGPoint(x: 5, y: 300)
    g.hud.refresh()
    g.hud.refresh()
    return g
  }

  static func at(_ g: Game, _ id: Int) -> CGPoint {
    let u = g.figures[id]
    return g.hud.screen(u.x, Double(g.hud.ground(u.x, u.z)) + 1, u.z)!
  }
  static func box(_ g: Game, _ ids: [Int]) -> (CGPoint, CGPoint) {
    let all = ids.map { at(g, $0) }
    return (CGPoint(x: all.map(\.x).min()! - 45, y: all.map(\.y).min()! - 40), CGPoint(x: all.map(\.x).max()! + 45, y: all.map(\.y).max()! + 40))
  }
  static func close(_ g: Game, _ id: Int) {
    let u = g.figures[id]
    g.hud.look(u.x, u.z)
    g.hud.refresh()
  }
  static func orders(_ g: Game) -> Int { g.siege!.dispatches.filter { if case .companies = $0.order { true } else { false } }.count }

  static func choose(_ side: Bool) {
    let g = begin(side), h = g.hud!, c = h.command!, one = side ? 0 : 12
    check(h.controls.map(\.id).sorted() == ["calm", "engines", "faster", "map", "menu", "pause"] + (side ? [0, 1, 2, 3] : [4, 5, 6, 7]).map { "wing \($0)" }, "ten controls and no more: \(h.controls.map(\.id))")
    check(!h.controls.contains { a in h.controls.contains { $0.id != a.id && $0.rect.intersects(a.rect) } }, "none overlap")
    close(g, one)
    tap(g, at(g, one))
    check(c.chosen == [one], "click soldiers chooses their company")
    tap(g, at(g, one + 1), 1, .shift)
    check(c.chosen == [one, one + 1], "Shift adds")
    tap(g, at(g, one + 1), 1, .shift)
    check(c.chosen == [one], "Shift takes away")
    key(g, 53, "\u{1b}")
    check(c.empty, "Esc lets go")
    let (a, z) = box(g, [one, one + 1, one + 2])
    let view = h.sight
    drag(g, a, z)
    check(c.chosen.isSuperset(of: [one, one + 1, one + 2]), "a box takes the wing: \(c.chosen)")
    check(h.sight == view && orders(g) == 0, "a drag moves neither the camera nor the soldiers")
    drag(g, CGPoint(x: 20, y: 300), CGPoint(x: 80, y: 340))
    check(c.empty, "an empty box lets go")
    press(g, "wing \(one / 3)")
    check(c.whole(one / 3), "a captain's name chooses the wing")
    key(g, 53, "\u{1b}")
    key(g, 19, "2")
    check(c.whole(side ? 1 : 5) && c.chosen.count == c.living(side ? 1 : 5).count, "2 chooses the second wing")
    let second = c.middle(c.living(side ? 1 : 5))!
    key(g, 19, "2")
    check(hypot(h.sight.x - second.x, h.sight.z - second.z) < 40 && c.whole(side ? 1 : 5), "2 again goes there")
    close(g, one)
    press(g, "wing \(one / 3)")
    mouse(g, .leftMouseDown, a)
    mouse(g, .leftMouseDragged, z)
    key(g, 53, "\u{1b}")
    mouse(g, .leftMouseUp, z)
    check(c.whole(one / 3), "Esc in a drag cancels only the drag")
    press(g, "wing \(one / 3 + 1)")
    press(g, "wing \(one / 3 + 1)", 2)
    let m = c.middle(c.living(one / 3 + 1))!
    check(hypot(h.sight.x - m.x, h.sight.z - m.z) < 40, "double-click a name goes there")
    let before = c.chosen
    tap(g, at(g, one + 3), 2)
    check(orders(g) == 0 && c.chosen == before, "a double-click on the chosen soldiers does nothing")
    g.play(1)
    key(g, 53, "\u{1b}")
    g.hud.home()
    h.refresh()
    let hidden = g.figures.first { $0.attacker != side && $0.id == (side ? 12 : 0) }!
    _ = hidden
    drag(g, CGPoint(x: 10, y: 130), CGPoint(x: 1500, y: 880))
    let all = c.chosen
    check(!c.engines && all.allSatisfy { c.status($0) != nil }, "a box over everything takes \(all.count) companies in view and no engines")
    key(g, 53, "\u{1b}")
    let shield = side ? Site.gates[1].at : Site.gates[1].at
    _ = shield
    let e = c.picture.engines[0].at
    h.look(e.x, e.z)
    h.refresh()
    let near = c.living(one / 3).isEmpty
    if !near, let p = h.lift(e.x, e.z, 1) {
      tap(g, p)
      check(c.engines, "clicking a catapult is pressing Engines")
    }
  }

  static func order(_ side: Bool) {
    let g = begin(side), h = g.hud!, c = h.command!, wing = side ? 0 : 4
    let spot = h.screen(side ? -10 : -12, 0.1, side ? 24 : -22)!
    tap(g, spot)
    check(h.pointed == nil && orders(g) == 0, "with nobody chosen a click does nothing")
    press(g, "wing \(wing)")
    tap(g, spot)
    check(h.pointed?.offer.title == "Go there", "one click offers: \(h.pointed.map { $0.offer.title + ". " + $0.offer.line } ?? "nothing")")
    check(orders(g) == 0, "and moves nobody")
    let r = h.controls.first { $0.id == "send" }!.rect
    check(h.bounds.contains(r) && !r.insetBy(dx: -24, dy: -24).contains(spot), "the button is on screen and at least 24 from the click")
    tap(g, spot, 2)
    check(orders(g) == 3 && h.pointed == nil && c.wishes.count == 1, "double-click sends")
    print("      ", c.heading)
    tap(g, spot, 3)
    check(orders(g) == 3 && h.pointed == nil, "a third click does nothing")
    check(h.controls.contains { $0.id == "leave" }, "Leave it to the captain appears")
    g.play(2)
    key(g, 6, "z", .command)
    check(c.wishes.isEmpty && !h.controls.contains { $0.id == "leave" }, "Command-Z")
    tap(g, spot)
    press(g, "send")
    check(c.wishes.count == 1, "the button sends")
    let q = h.controls.first { $0.id == "leave" }!.rect
    tap(g, CGPoint(x: q.midX, y: q.midY), 2)
    check(c.wishes.count == 1, "the second click of a double-click presses nothing new")
    let gone = h.screen(side ? 12 : 10, 0.1, side ? 26 : -20)!
    twice(g, gone)
    check(c.wishes.count == 1 && c.wishes[0].aim.x > 0, "a new order replaces the old")
    key(g, 6, "z", .command)
    check(c.wishes.count == 1 && c.wishes[0].aim.x < 0, "Command-Z brings the old one back")
    press(g, "back")
    check(c.wishes.count == 1 && c.wishes[0].kind == .back, "Fall back")
    press(g, "leave")
    check(c.wishes.isEmpty, "Leave it")
    tap(g, spot)
    let other = CGPoint(x: spot.x + 160, y: spot.y)
    tap(g, other, 2)
    check(c.wishes.count == 1 && hypot(c.wishes[0].aim.x - (side ? -10 : -12), c.wishes[0].aim.z - (side ? 24 : -22)) < 1.5, "a double-click goes where the first click was")
    press(g, "leave")
    let mark = SIMD3(side ? -10.0 : -12, 0.1, side ? 24.0 : -22), plain = h.screen(mark.x + 5, mark.y + 9, mark.z)!
    h.toWorld = { SIMD3($0.x + 5, $0.y + 9, $0.z) }
    h.toBattle = { p in hypot(p.x - plain.x, p.y - plain.y) < 3 ? SIMD2(mark.x, mark.z) : nil }
    let raised = h.screen(mark.x, mark.y, mark.z)!
    check(hypot(raised.x - plain.x, raised.y - plain.y) < 0.01, "a mark follows the new ground")
    h.refresh()
    press(g, "wing \(wing)")
    tap(g, raised)
    tap(g, raised, 2)
    check(c.wishes.count == 1 && hypot(c.wishes[0].aim.x - mark.x, c.wishes[0].aim.z - mark.z) < 1.5, "a click on the new ground finds the battle place")
    h.toWorld = nil
    h.toBattle = nil
    h.refresh()
    for gate in Site.gates where gate.ring == .outer {
      let out = Siege.outward(Siege.gateWall[gate.id]), way = atan2(out.x, out.z)
      g.field.fly(CameraPose(x: gate.at.x, z: gate.at.z, rise: h.ground(gate.at.x, gate.at.z) + 2, angle: side ? way : way + .pi, pitch: 0.7, distance: 45))
      h.refresh()
      let k = side ? 1.6 : -1.6
      let p = h.screen(gate.at.x + out.x * k, h.ground(gate.at.x, gate.at.z) + 2.5, gate.at.z + out.z * k)!
      key(g, 53, "\u{1b}")
      key(g, 53, "\u{1b}")
      if g.state.menu { key(g, 53, "\u{1b}") }
      press(g, "wing \(wing + 1)")
      tap(g, p)
      check(h.pointed?.aim.thing == .gate(gate.id), "\(gate.name): \(h.pointed?.offer.title ?? "nothing")")
    }
    press(g, "engines")
    check(c.engines && c.chosen.isEmpty && !h.controls.contains { $0.id == "back" }, "Engines have no Fall back")
    h.home()
    h.refresh()
    let aim = side ? h.screen(0, 3, 2.2)! : h.screen(4, 0.1, 26)!
    tap(g, aim)
    check(h.pointed?.offer.enabled == true, h.pointed?.offer.title ?? "nothing")
    tap(g, aim, 2)
    check(c.mine.count == 1, "the engines have their target")
  }

  static func camera(_ side: Bool) {
    let g = begin(side), h = g.hud!
    let start = h.sight, real = h.floor
    func rush() -> Double {
      h.floor = real
      g.field.fly(CameraPose(x: 0, z: 40, rise: h.ground(0, 40) + 1, angle: 0, pitch: 0.05, distance: 40))
      var last = g.field.pose.eye.y, most = 0.0
      g.flight.press(13)
      for _ in 0..<240 {
        h.step(1 / 60)
        most = max(most, g.field.pose.eye.y - last)
        last = g.field.pose.eye.y
      }
      g.flight.stop()
      return most
    }
    var asked = 0
    let leap = rush()
    h.floor = { asked += 1; return real($0, $1) }
    g.flight.press(13)
    h.step(1 / 60)
    h.step(1 / 60)
    g.flight.stop()
    check(asked > 0, "flying asks for the floor ahead")
    check(leap < 1.5, "flying at a wall climbs, never leaps: \((leap * 100).rounded() / 100) m in one picture")
    h.floor = real
    h.look(start.x, start.z)
    var v = h.sight
    scroll(g, 0, 60)
    check(h.sight != v, "slide pans")
    let p = CGPoint(x: 900, y: 420)
    let held = h.soil(p)!
    let e = Gesture()
    e.at = p
    e.moment = .began
    h.magnify(with: e)
    e.moment = .changed
    e.zoom = 0.2
    h.magnify(with: e)
    h.refresh()
    let after = h.soil(p)!
    check(hypot(held.x - after.x, held.y - after.y) < 2.5, "pinch keeps the place under the fingers, \(hypot(held.x - after.x, held.y - after.y))")
    e.moment = .ended
    h.magnify(with: e)
    h.refresh()
    v = h.sight
    e.zoom = 0
    e.moment = .began
    e.twist = 8
    h.rotate(with: e)
    check(h.sight == v, "a small twist does nothing")
    e.moment = .changed
    h.rotate(with: e)
    e.twist = 10
    h.rotate(with: e)
    check(h.sight != v, "a real twist turns")
    e.moment = .ended
    h.rotate(with: e)
    v = h.sight
    var touches = 0
    h.touched = { touches += 1 }
    scroll(g, 0, 40)
    check(touches > 0, "a slide counts as a touch")
    touches = 0
    let near = g.figures.first { $0.id == (side ? 1 : 13) }!
    h.look(near.x, near.z)
    h.refresh()
    touches = 0
    tap(g, at(g, near.id))
    check(touches > 0 && h.command?.empty == false, "a click does")
    touches = 0
    h.refresh()
    check(touches > 0, "so does a choice that is still held")
    h.command?.clear()
    touches = 0
    h.refresh()
    check(touches == 0, "and nothing does when nobody is chosen")
    v = h.sight
    g.state.paused = true
    g.state.best = true
    h.refresh()
    key(g, 13, "w")
    g.tick(0.5)
    check(h.sight != v, "W flies while paused")
    check(g.state.best == false && h.controls.contains { $0.id == "best" }, "it takes the view, and Best view appears")
    up(g, 13)
    g.tick(2)
    v = h.sight
    g.tick(0.5)
    check(h.sight == v, "and stops")
    scroll(g, 0, 60)
    check(g.state.paused && h.sight != v, "slide works while paused")
    v = h.sight
    e.moment = .began
    e.zoom = 0
    h.magnify(with: e)
    e.moment = .changed
    e.zoom = 0.2
    h.magnify(with: e)
    e.moment = .ended
    h.magnify(with: e)
    check(h.sight != v, "pinch works while paused")
    v = h.sight
    e.moment = .began
    e.twist = 1
    h.rotate(with: e)
    e.moment = .changed
    e.twist = 25
    h.rotate(with: e)
    e.moment = .ended
    h.rotate(with: e)
    check(h.sight != v, "twist works while paused")
    key(g, 48, "\t")
    let end = CACurrentMediaTime() + 2
    while !h.mapping, CACurrentMediaTime() < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03)); h.refresh() }
    check(h.mapping && g.state.paused, "Tab opens the map while paused")
    key(g, 48, "\t")
    let back = CACurrentMediaTime() + 2
    while h.mapping, CACurrentMediaTime() < back { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03)); h.refresh() }
    check(!h.mapping, "and Tab goes back")
    key(g, 13, "w", .command)
    check(!g.flight.active, "Command-W is not flying")
    key(g, 0, "a")
    mouse(g, .leftMouseDown, p)
    check(!g.flight.active, "a press freezes the view")
    mouse(g, .leftMouseUp, p)
    check(g.flight.active, "and release lets it go on")
    h.flagsChanged(with: NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: g.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55)!)
    check(!g.flight.active, "Command releases the keys")
    v = h.sight
    mouse(g, .rightMouseDown, p)
    mouse(g, .rightMouseDragged, CGPoint(x: p.x + 4, y: p.y))
    check(h.sight == v, "right-drag waits for 6 pt")
    mouse(g, .rightMouseUp, p)
    h.home()
    h.refresh()
    v = h.sight
    press(g, "map")
    check(h.mapping, "Map")
    let corners = [(Site.west, Site.north), (Site.east, Site.north), (Site.west, Site.south), (Site.east, Site.south)].map { h.screen($0.0, 0, $0.1)! }
    check(corners.allSatisfy { h.bounds.insetBy(dx: -30, dy: -30).contains($0) }, "the whole mountain fits")
    let c = h.command!
    press(g, side ? "wing 1" : "wing 5")
    tap(g, h.lift(side ? 20 : 10, side ? 30 : -25)!)
    check(h.pointed != nil, "pointing works on the map: \(h.pointed?.offer.title ?? "")")
    key(g, 53, "\u{1b}")
    key(g, 53, "\u{1b}")
    check(c.empty && h.mapping, "Esc lets go first")
    press(g, "map")
    check(!h.mapping && abs(h.sight.distance - v.distance) < 4 && hypot(h.sight.x - v.x, h.sight.z - v.z) < 4, "Map again goes back to the last view")
  }

  static func fade(_ side: Bool) {
    let g = begin(side), h = g.hud!
    func rest(_ s: Double) {
      let end = CACurrentMediaTime() + s
      while CACurrentMediaTime() < end {
        h.refresh()
        Thread.sleep(forTimeInterval: 0.03)
      }
    }
    check(h.shown, "shown at first")
    rest(2.6)
    check(h.shown, "still there after 2.6 s")
    rest(0.7)
    check(!h.shown, "gone after 3 s")
    key(g, 13, "w")
    g.tick(0.3)
    up(g, 13)
    scroll(g, 0, 30)
    check(!h.shown, "flying and sliding leave it hidden")
    h.pointer = CGPoint(x: 7, y: 301)
    h.refresh()
    check(!h.shown, "a resting finger does not bring it back")
    rest(0.35)
    h.pointer = CGPoint(x: 40, y: 330)
    h.refresh()
    check(h.shown, "the pointer does")
    press(g, side ? "wing 0" : "wing 4")
    rest(4)
    check(h.shown && h.command!.empty == false, "it waits longer while somebody is chosen")
    rest(6.4)
    check(!h.shown && h.command!.empty == false, "then it fades, and the choice stays")
    let m = h.controls.first { $0.id == "menu" }!.rect
    tap(g, CGPoint(x: m.midX, y: m.midY))
    check(h.shown && !g.state.menu, "a click where a hidden button is only brings them back")
    twice(g, h.screen(side ? -10 : -12, 0.1, side ? 24 : -22)!)
    check(h.command!.wishes.count == 1, "an order")
    rest(3.4)
    check(!h.shown && h.command!.empty, "after an order the choice goes with the fade")
    key(g, 53, "\u{1b}")
    check(!g.state.menu, "and Esc does nothing just then")
    h.pointer = CGPoint(x: 80, y: 380)
    h.refresh()
    let n = Plate.paints
    let t = CACurrentMediaTime()
    for _ in 0..<200 { h.refresh() }
    print("      ", (CACurrentMediaTime() - t) / 200 * 1000, "ms for each update,", Plate.paints - n, "paints")
    g.state.paused = true
    rest(3.4)
    check(!h.shown, "it fades when paused too")
    key(g, 49, " ")
    check(!g.state.paused, "Space")
  }

  static func calm(_ side: Bool) {
    let g = begin(side), h = g.hud!
    func rest(_ s: Double) {
      let end = CACurrentMediaTime() + s
      while CACurrentMediaTime() < end {
        h.refresh()
        Thread.sleep(forTimeInterval: 0.03)
      }
    }
    func world() -> Int { (h.layer!.sublayers!.first { $0.zPosition == 1 }!.sublayers ?? []).filter { !$0.isHidden }.count }
    rest(0.1)
    check(!h.calm, "marks are on at first when commanding")
    key(g, 4, "h")
    rest(0.5)
    check(h.calm && h.controls.map(\.id) == ["calm"] && world() == 0, "H leaves one small button and no marks")
    let layers = h.layer!.sublayers!
    check(layers.first { $0.zPosition == 2 }!.opacity == 0 && layers.first { $0.zPosition == 1 }!.opacity == 0, "bars and marks have faded")
    rest(1.9)
    check(!h.shown && layers.first { $0.zPosition == 3 }!.opacity == 0, "the button and pointer go after 2 s")
    let r = h.controls[0].rect
    h.pointer = CGPoint(x: 60, y: 520)
    h.refresh()
    check(h.shown && layers.first { $0.zPosition == 3 }!.opacity > 0.5, "moving the pointer shows it faintly")
    let id = side ? 1 : 13, b = g.figures.first { $0.id == id }!
    h.look(b.x, b.z)
    h.refresh()
    tap(g, at(g, id))
    h.refresh()
    check(!h.calm && !h.command!.empty && h.controls.count > 8, "choosing soldiers brings the marks back")
    key(g, 53, "\u{1b}")
    rest(0.5)
    check(h.calm && h.controls.count == 1, "letting go returns to calm")
    let (a, z) = box(g, side ? [0, 1, 2] : [12, 13, 14])
    drag(g, a, z)
    h.refresh()
    check(!h.calm && !h.command!.empty, "a box works from calm view")
    key(g, 4, "h")
    rest(0.5)
    check(h.calm && h.command!.empty, "H with a choice hides everything again")
    press(g, "calm")
    h.refresh()
    check(!h.calm && h.controls.count > 8, "the button brings everything back")
    check(h.controls.first { $0.id == "calm" }!.rect == r, "in the same place")
    press(g, "calm")
    rest(0.5)
    h.openMenu()
    h.refresh()
    check(!h.calm && layers.first { $0.zPosition == 2 }!.opacity == 1, "the menu still shows")
    key(g, 53, "\u{1b}")
    rest(0.5)
    check(h.calm, "and calm view is remembered")
    let w = begin(side), k = w.hud!
    rest(0.1)
    k.refresh()
    check(k.calm, "the next night too")
    w.state.watching = true
    k.memory.removePersistentDomain(forName: named)
    k.refresh()
    check(k.calm, "Watch a siege starts calm")
  }

  static func obey(_ side: Bool, _ part: Int) {
    let g = begin(side), h = g.hud!, c = h.command!
    var dice = SystemRandomNumberGenerator(), good = 0, tries = 0, skipped = 0, slow = [String]()
    let mine = side ? 0..<4 : 4..<8
    g.play(Double(part) * 12)
    while tries < 25, skipped < 400 {
      let wing = Int.random(in: mine, using: &dice), ids = c.living(wing).filter { c.status($0)?.routed == false }
      guard !ids.isEmpty, ids.count == c.living(wing).count, let m = c.middle(ids) else { skipped += 1; g.play(1); continue }
      let turn = Double.random(in: 0..<(2 * .pi), using: &dice), far = Double.random(in: 14...38, using: &dice)
      h.look(m.x, m.z)
      h.refresh()
      let x = m.x + cos(turn) * far, z = m.z + sin(turn) * far
      guard let p = h.screen(x, h.ground(x, z), z), h.bounds.insetBy(dx: 60, dy: 130).contains(p), !h.controls.contains(where: { $0.rect.insetBy(dx: -6, dy: -6).contains(p) }),
        case .ground? = h.picked(p)
      else { skipped += 1; continue }
      for _ in 0..<3 where !c.empty || h.pointed != nil { key(g, 53, "\u{1b}") }
      press(g, "wing \(wing)")
      tap(g, p)
      guard let a = h.pointed, a.offer.enabled, a.aim.thing == .ground else {
        skipped += 1
        for _ in 0..<3 where !c.empty || h.pointed != nil { key(g, 53, "\u{1b}") }
        continue
      }
      tries += 1
      let from = Dictionary(uniqueKeysWithValues: ids.map { ($0, c.siege.units[$0]) }), clock = c.siege.clock
      tap(g, p, 2)
      var after: Double?
      func state(_ ids: [Int]) -> String {
        ids.map { id in
          let q = c.siege.night.companies[id], u = c.siege.units[id], d = q.dispatch.flatMap { n in c.siege.dispatches.first { $0.id == n } }
          return "[\(id) \(q.job) perch \(q.perch.map(String.init) ?? "-") lift \(Int(q.lift)) stuck \(q.stuck) path \(q.path.count) foe \(u.target.map { Int(hypot(c.siege.units[$0].x - u.x, c.siege.units[$0].z - u.z)) } ?? -1) own \(q.detached) \(d.map { "\($0.progress)" } ?? "none")]"
        }.joined(separator: " ")
      }
      while c.siege.clock - clock < 6, after == nil {
        c.siege.tick()
        let moved = ids.contains { id in
          let u = c.siege.units[id], o = from[id]!, q = c.siege.night.companies[id].goal
          return hypot(u.x - o.x, u.z - o.z) > 0.25 && hypot(q.x - a.aim.x, q.z - a.aim.z) < 14
        }
        if moved { after = c.siege.clock - clock }
      }
      if let after, after <= 2 { good += 1 } else { slow.append("wing \(wing) \(Int(far)) m: \(after.map { "\(($0 * 10).rounded() / 10) s" } ?? "never") \(c.heading.1) \(after == nil ? state(ids) : "")") }
      g.mirror()
      h.refresh()
      g.play(3)
      if g.siege!.winner != nil { break }
    }
    print("OBEY \(good) of \(tries), skipped \(skipped)")
    slow.forEach { print("      ", $0) }
    check(tries == 25, "25 tries")
  }

  static func will(_ side: Bool) {
    func one(_ id: Int, _ weight: Double, _ formed: Double) -> Will {
      Will(id: id, wing: side ? 0 : 4, words: "Hold \(id)", yes: "Go", no: "Stay", place: Site.Spot(0, 0), weight: weight, formed: formed, acts: formed + 45)
    }
    let d = Herald()
    check(d.update([one(1, 0.7, 0), one(2, 1, 0), one(3, 0.8, 0)], clock: 0.5, most: 16, quiet: false) == nil && d.shown?.id == 2, "the weightiest is shown")
    _ = d.update([one(1, 0.7, 0), one(3, 0.8, 0), one(2, 1, 0)], clock: 44, most: 16, quiet: false)
    check(d.shown?.id == 2, "it stays until its time")
    let told = d.update([], clock: 45.2, most: 16, quiet: false)
    check(told?.id == 3 && d.shown == nil, "one that was left out is told, the shown one is not")
    _ = d.update([one(4, 1, 75)], clock: 75, most: 16, quiet: false)
    check(d.shown == nil, "nothing new within 90 s")
    _ = d.update([one(4, 1, 75)], clock: 91, most: 16, quiet: false)
    check(d.shown?.id == 4, "after 90 s the next")
    d.close(true, 92)
    check(d.update([], clock: 121, most: 16, quiet: false) == nil && d.shown == nil, "an answered one is not told again")
    check(d.update([one(5, 1, 125)], clock: 125, most: 16, quiet: false) == nil && d.update([], clock: 145, most: 16, quiet: false) == nil, "a dropped one is not told")
    _ = d.update([one(6, 0.3, 200)], clock: 200, most: 16, quiet: false)
    check(d.shown == nil && d.update([], clock: 246, most: 16, quiet: false) == nil, "the same aim again is neither shown nor told")
    let q = Herald()
    _ = q.update([one(1, 1, 0)], clock: 1, most: 16, quiet: true)
    _ = q.update([one(1, 1, 0)], clock: 2, most: 16, quiet: false)
    check(q.shown == nil && q.update([], clock: 46, most: 16, quiet: false) == nil, "calm view lets it happen silently")
    for most in [8, 16] {
      let e = Herald()
      var t = 0.0, n = 0
      while t < 3600 {
        _ = e.update([one(Int(t / 45) + 1, 1, (t / 45).rounded(.down) * 45)], clock: t, most: most, quiet: false)
        n = e.count
        t += 0.5
      }
      check(n == most, "at most \(most) in a night: \(n)")
    }

    let g = begin(side), h = g.hud!, c = h.command!, wing = side ? 0 : 4, spot = c.middle(c.living(wing))!
    var list = [Will](), said = [(Int, Bool)](), late = false
    h.wills = { _ in list }
    h.reply = { _, id, yes in
      said.append((id, yes))
      list.removeAll { $0.id == id }
      return !late
    }
    func make(_ id: Int, _ at: Site.Spot) -> Will {
      Will(id: id, wing: wing, words: "Attack the Water gate", yes: "Attack", no: "Wait", place: at, weight: 1, formed: c.siege.clock, acts: c.siege.clock + 45)
    }
    h.refresh()
    check(!h.controls.contains { $0.id.hasPrefix("will") }, "nothing without a will")
    h.look(spot.x, spot.z)
    list = [make(1, spot)]
    h.refresh()
    check(h.asked?.seen == true, "it stands on the land")
    let r = h.controls.filter { $0.id.hasPrefix("will") }
    check(r.count == 3 && r.allSatisfy { $0.rect.width >= 44 && $0.rect.height >= 44 && h.bounds.contains($0.rect) }, "a knot and two choices, big enough and in the picture")
    check(r.allSatisfy { a in r.allSatisfy { b in a.id == b.id || !a.rect.intersects(b.rect) } }, "they don't cover each other")
    h.hide()
    h.refresh()
    check(h.controls.contains { $0.id == "will no" }, "it stays when the bars fade")
    press(g, "will no")
    check(said.count == 1 && said[0] == (1, false) && c.herald.shown == nil && c.empty, "the other choice stops it at the first click and chooses nobody")
    g.play(91)
    list = [make(2, spot)]
    h.refresh()
    key(g, 36, "\r")
    check(said.count == 2 && said[1] == (2, true), "Return says yes")
    g.play(91)
    list = [make(3, spot)]
    h.refresh()
    press(g, "will knot")
    check(said.count == 3 && said[2] == (3, true), "a click on the knot says yes")
    g.play(91)
    list = [make(4, spot)]
    h.refresh()
    key(g, 4, "h")
    check(h.asked == nil && !h.asking && !h.controls.contains { $0.id.hasPrefix("will") }, "calm view shows no question")
    Thread.sleep(forTimeInterval: 0.4)
    h.refresh()
    check(h.controls.contains { $0.id == "calm sign" && $0.rect.width >= 44 }, "only a small sign")
    key(g, 4, "h")
    h.refresh()
    check(h.asked?.will.id == 4 && h.asking, "the question is there again afterwards")
    press(g, "will yes")
    g.play(91)
    list = [make(5, spot)]
    g.state.watching = true
    h.refresh()
    check(h.asked == nil, "Watch shows none")
    g.state.watching = false
    h.refresh()
    check(h.asked?.will.id == 5, "back in Command it is there")
    late = true
    press(g, "will no")
    check(h.asked == nil, "too late: it goes")
    late = false
    g.play(91)
    for i in 6...9 {
      list = []
      g.play(91)
      list = [make(i, spot)]
      h.refresh()
    }
    check(c.herald.count == 8 && h.asked == nil, "eight on the first night, then no more")
  }
  static func edge(_ side: Bool) {
    let g = begin(side), h = g.hud!, c = h.command!, wing = side ? 0 : 4, spot = c.middle(c.living(wing))!
    var list = [Will](), said = [(Int, Bool)]()
    h.wills = { _ in list }
    h.reply = { _, id, yes in
      said.append((id, yes))
      list.removeAll { $0.id == id }
      return true
    }
    func make(_ id: Int, _ at: Site.Spot) -> Will {
      Will(id: id, wing: wing, words: "Attack the Water gate", yes: "Attack", no: "Wait", place: at, weight: 1, formed: c.siege.clock, acts: c.siege.clock + 45)
    }
    h.memory.set(true, forKey: "led")
    defer { h.memory.removeObject(forKey: "led") }
    for (i, p) in [Site.Spot(-90, 0), Site.Spot(90, 0), Site.Spot(0, 90), Site.Spot(0, -60)].enumerated() {
      h.look(spot.x, spot.z)
      list = [make(10 + i, p)]
      h.refresh()
      if h.asked?.seen == false {
        let k = h.controls.first { $0.id == "will look" }!.rect, before = said.count
        check(h.bounds.contains(k) && k.height >= 44, "elsewhere: a mark at the edge \(k)")
        key(g, 36, "\r")
        check(said.count == before, "Return doesn't answer what isn't in the picture")
        press(g, "will look")
        for _ in 0..<40 { h.refresh() }
        check(h.asked?.seen == true, "a click on the mark goes there")
      }
      press(g, "will yes")
      g.play(91)
    }
    let t = CACurrentMediaTime()
    list = [make(30, spot)]
    for _ in 0..<200 { h.refresh() }
    print("       \((CACurrentMediaTime() - t) / 200 * 1000) ms a refresh with it")
  }
  static func late() {
    let from = [(-60.0, 86.0), (0, 86), (60, 80), (8, -150)]
    for w in 0..<4 { for i in 0..<3 { Game.late[w * 3 + i] = Siege.Arrival(at: 30 + Double(w) * 50 + Double(i) * 6, from: Site.Spot(from[w].0 + Double(i - 1) * 7, from[w].1)) } }
    for (w, t) in [(960.0, 620.0), (1512, 982), (1728, 1117)] {
      let g = stage(w, t), h = g.hud!
      h.pointer = CGPoint(x: 5, y: 300)
      h.refresh()
      Thread.sleep(forTimeInterval: 1.8)
      h.refresh()
      press(g, "command")
      press(g, "attack")
      check(h.command!.living(0).isEmpty && h.command!.coming(0) != nil, "nobody is here yet")
      let low = 148.0, high = t - 68
      for i in 0..<3 {
        shot(g, "\(Int(w))-council-late-\(i + 1)")
        let k = h.council!
        check(k.routes.allSatisfy { $0.count > 1 || $0.count == 1 }, "\(Int(w)) plan \(i + 1): every wing has a way")
        func seen(_ q: SIMD3<Double>?) -> Bool { q.flatMap { h.screen($0.x, $0.y, $0.z) }.map { $0.x > 0 && $0.x < w - 100 && $0.y > low && $0.y < high } ?? false }
        let hidden = k.routes.filter { !seen($0.first) }.count
        print("       \(hidden) of \(k.routes.count) come from beyond the picture, pose \(h.pose())")
        check(k.routes.allSatisfy { seen($0.last) } && hidden <= 1, "every way ends in the picture")
        press(g, "council other")
      }
      press(g, "council wing 1")
      check(h.command!.picking == 1, "a wing on its way can be chosen")
      let at = h.lift(-22, 40)!
      tap(g, at)
      let mine = h.council!.schemes[0].parts.first { $0.wing == 1 }!
      check(mine.own && Command.gap(Siege.spot(mine.intent.aim), Site.Spot(-22, 40)) < 6, "and gets a new goal: \(mine.word)")
      shot(g, "\(Int(w))-council-late-own")
      let want = h.council!.schemes[0]
      press(g, "council begin")
      check(h.council == nil && !g.state.paused && g.siege!.dispatches.isEmpty, "Begin: nobody is there to send yet")
      g.play(260)
      for d in g.siege!.dispatches { print("       \(d.id) \(d.order) \(d.progress)") }
      for p in want.parts { print("       wing \(p.wing) living \(h.command!.living(p.wing)) coming \(String(describing: h.command!.coming(p.wing))) intent \(g.siege!.night.wings[p.wing].intent == p.intent) clock \(g.siege!.clock)") }
      for p in want.parts { check(g.siege!.dispatches.contains { if case .intent(p.wing, p.intent) = $0.order { true } else { false } }, "wing \(p.wing) came and got its order: \(p.word)") }
    }
  }
  static func plan(_ side: Bool) {
    for (w, t) in [(960.0, 620.0), (1512, 982), (1728, 1117)] {
      let g = stage(w, t), h = g.hud!
      h.pointer = CGPoint(x: 5, y: 300)
      h.refresh()
      Thread.sleep(forTimeInterval: 1.8)
      h.refresh()
      press(g, "command")
      press(g, side ? "attack" : "defend")
      let low = 148.0, high = t - 68
      var titles = Set<Int>()
      for i in 0..<3 {
        shot(g, "\(Int(w))-council-\(side ? "attack" : "defend")-\(i + 1)")
        let k = h.council!, s = k.schemes[k.at]
        titles.insert(s.wing)
        check(k.routes.allSatisfy { $0.count > 1 }, "\(Int(w)) plan \(i + 1): every wing has a way")
        for (n, r) in k.routes.enumerated() { for q in [r.first!, r.last!] where !(h.screen(q.x, q.y, q.z).map { $0.x > 0 && $0.x < w - 100 && $0.y > low && $0.y < high } ?? false) { print("       out: way \(n) \(q) at \(String(describing: h.screen(q.x, q.y, q.z))) pose \(h.pose()) lens \(h.eye.camera!.fieldOfView) size \(h.bounds.size)") } }
        check(k.routes.allSatisfy { r in [r.first!, r.last!].allSatisfy { q in h.screen(q.x, q.y, q.z).map { $0.x > 0 && $0.x < w - 100 && $0.y > low && $0.y < high } ?? false } }, "every way begins and ends in the picture, clear of the words")
        check(Set(s.parts.map(\.wing)) == Set(h.command!.wings.map(\.id)), "every wing has something to do")
        check(h.controls.filter { !$0.id.hasPrefix("council wing") }.map(\.id).sorted() == ["council begin", "council other", "menu"] && h.controls.count == 7, "three buttons and four flags, no bars: \(h.controls.map(\.id))")
        let all = h.controls.map(\.rect)
        check(all.indices.allSatisfy { i in all.indices.allSatisfy { j in i == j || !all[i].insetBy(dx: 4, dy: 8).intersects(all[j].insetBy(dx: 4, dy: 8)) } }, "flags and buttons don't cover each other")
        check(h.controls.allSatisfy { h.bounds.contains($0.rect) && $0.rect.height >= 44 }, "in the picture")
        press(g, "council other")
      }
      check(titles.count == 3 && h.council!.at == 0, "three captains, then the first again")
      check(g.siege!.clock == 0 && g.siege!.dispatches.isEmpty && h.command!.empty, "nothing has moved and nobody is chosen")
      drag(g, CGPoint(x: w * 0.3, y: t * 0.4), CGPoint(x: w * 0.7, y: t * 0.7))
      check(h.command!.empty && h.council != nil, "dragging chooses nobody yet")
      press(g, "council other")
      let wing = side ? 3 : 7, other = h.council!.schemes[1].parts.first { $0.wing != wing }!
      key(g, side ? 21 : 21, "4")
      check(h.command!.chosen == Set(h.command!.living(wing)), "4 chooses the fourth wing")
      key(g, 53, "\u{1b}")
      check(h.command!.empty && h.council != nil && !g.state.menu, "Esc lets go of it")
      press(g, "council wing \(wing)")
      check(h.command!.chosen == Set(h.command!.living(wing)), "a click on the flag chooses the wing")
      var bad: CGPoint?
      for y in stride(from: low, to: high, by: 45) where bad == nil {
        for x in stride(from: 40.0, to: w - 40, by: 60) {
          let q = CGPoint(x: x, y: y)
          guard !h.controls.contains(where: { $0.rect.contains(q) }), let a = h.picked(q, past: true).flatMap(h.aimed), a.thing == .ground, h.command!.part(a) == nil else { continue }
          bad = q
          break
        }
      }
      check(bad != nil || !side, "there is a place nobody can reach")
      if let bad {
        tap(g, bad)
        check(!h.council!.schemes[1].parts.contains(where: \.own), "a place nobody can reach changes nothing")
      }
      if h.command!.empty { press(g, "council wing \(wing)") }
      let spot = (side ? [Site.Spot(-22, 40), Site.Spot(-14, 44), Site.Spot(20, 40)] : [Site.Spot(14, -30), Site.Spot(14, -24), Site.Spot(-14, -26), Site.Spot(20, -20), Site.Spot(-20, -20)]).first { q in
        guard let c = h.lift(q.x, q.z), case .ground(let g, _)? = h.picked(c, past: true) else { return false }
        return Command.gap(g, q) < 3
      }!, at = h.lift(spot.x, spot.z)!
      tap(g, at)
      let mine = h.council!.schemes[1].parts.first { $0.wing == wing }!
      check(mine.own && Command.gap(Siege.spot(mine.intent.aim), spot) < 6, "then a click on the land gives it a new goal: \(mine.word) \(Siege.spot(mine.intent.aim))")
      check(!h.council!.schemes[1].parts.first { $0.wing == other.wing }!.own && h.command!.empty && g.siege!.dispatches.isEmpty, "the others keep theirs and nothing is sent yet")
      shot(g, "\(Int(w))-council-\(side ? "attack" : "defend")-own")
      press(g, "council other")
      press(g, "council other")
      press(g, "council other")
      check(h.council!.at == 1 && h.council!.schemes[1].parts.contains(where: \.own), "looking at the other plans doesn't lose the change")
      let want = h.council!.schemes[1]
      press(g, "council begin")
      check(h.council == nil && !g.state.paused, "Begin starts the night")
      g.play(3)
      for p in want.parts { check(g.siege!.night.wings[p.wing].intent.aim == p.intent.aim && g.siege!.night.wings[p.wing].intent.posture == p.intent.posture, "wing \(p.wing) has its order: \(p.word)") }
      check(h.controls.contains { $0.id == "pause" }, "the bars are back")
    }
    h: do {
      let g = stage(1512, 982)
      g.hud.pointer = CGPoint(x: 5, y: 300)
      g.hud.refresh()
      Thread.sleep(forTimeInterval: 1.8)
      g.hud.refresh()
      press(g, "watch")
      check(g.hud.council == nil && !g.state.paused, "Watch has no council")
    }
  }
  static func hem(_ side: Bool) {
    let g = begin(side), h = g.hud!, c = h.command!, first = side ? 0 : 4
    let ids = c.living(first), spot = Dictionary(uniqueKeysWithValues: ids.map { id in (id, h.bodies.first { $0.id == id }!) })
    func men(_ id: Int) -> [SIMD3<Float>] {
      (0..<80).map { i in
        let b = spot[id]!, x = b.x + Double(i % 10) * 1.5 - 7, z = b.z + Double(i / 10) * 1.6 - 6
        return SIMD3(Float(x), Float(h.ground(x, z)), Float(z))
      } + [SIMD3(Float(spot[id]!.x) + 40, 0, Float(spot[id]!.z))]
    }
    h.people = { mask, take in for id in ids where mask & (1 << UInt32(id)) != 0 { men(id).forEach { take(id, $0) } } }
    h.refresh()
    check(h.hem.node.isHidden, "nobody chosen, no line")
    press(g, "wing \(first)")
    h.refresh()
    check(!h.hem.node.isHidden && !h.hem.outlines.isEmpty, "a line round the wing: \(h.hem.outlines.count)")
    if let f = h.flags[first] {
      tap(g, CGPoint(x: f.midX, y: f.midY))
      check(h.pointed != nil && c.whole(first), "the chosen wing's own flag doesn't stop a click on the ground behind it")
      key(g, 53, "\u{1b}")
    }
    let body = ids.flatMap { men($0).dropLast() }
    func inside(_ p: SIMD3<Float>, _ o: [SIMD3<Float>]) -> Bool {
      (0..<o.count).allSatisfy { i in let a = o[i], b = o[(i + 1) % o.count]; return (b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x) > -0.4 }
    }
    check(body.allSatisfy { p in h.hem.outlines.contains { inside(p, $0) } }, "everybody of the wing stands inside it")
    check(h.hem.strayed.count == ids.count, "stragglers get their own ring: \(h.hem.strayed.count)")
    check(h.hem.outlines.joined().allSatisfy { abs(Double($0.y) - h.ground(Double($0.x), Double($0.z))) < 0.3 }, "it lies on the ground")
    for _ in 0..<200 { h.refresh(); Thread.sleep(forTimeInterval: 0.005) }
    let mean = h.hem.cost.total / Double(h.hem.cost.count) * 1000
    print("       line \(mean) ms a refresh, worst \(h.hem.cost.worst * 1000) ms")
    if !_isDebugAssertConfiguration() { check(mean < 0.1, "it costs under 0.1 ms") }
    key(g, 4, "h")
    h.refresh()
    check(h.hem.node.isHidden, "calm view has no line")
    key(g, 4, "h")
    g.state.watching = true
    h.refresh()
    check(h.hem.node.isHidden, "Watch has no line")
    for w in Site.walls {
      let mid = SIMD2((w.from.x * 0.63 + w.to.x * 0.37), (w.from.z * 0.63 + w.to.z * 0.37))
      for off in [-1.0, 0, 1] {
        let p = h.standing(mid + SIMD2(off, off * 0.7))
        if Site.distance(Site.Spot(p.x, p.y), w.from, w.to) < w.thickness / 2 + 1.5, !Site.gates.contains(where: { hypot($0.at.x - p.x, $0.at.z - p.y) < 6 }) { check(false, "a target in wall \(w.id): \(p)") }
      }
    }
    check(true, "a target on the ground is never inside a wall")
    g.state.watching = false
    for (x, z) in [(-18.6, -37.0), (5.3, -33.4), (-23.35, 0.0)] {
      h.look(x, z)
      Thread.sleep(forTimeInterval: 1)
      h.refresh()
      let one = HUD.towers.first { $0.at.x == x && $0.at.z == z }!
      guard let p = h.screen(x, one.top - 2, z) else { check(false, "tower in view"); continue }
      switch h.picked(p) {
      case .ground(let at, _)?: check(hypot(at.x - x, at.z - z) < one.wide + 7 && hypot(at.x - x, at.z - z) > one.wide, "a click on the tower at \(x) goes to its foot: \(at)")
      case .section?, .opening?: check(z == 0, "a click on the wall tower at \(x) means the wall")
      case let other: check(false, "tower \(x): \(String(describing: other))")
      }
    }
  }
  static func menus(_ side: Bool) {
    let g = stage(1512, 982), h = g.hud!
    h.pointer = CGPoint(x: 5, y: 300)
    h.refresh()
    check(h.controls.isEmpty, "it opens on black, without a word")
    Thread.sleep(forTimeInterval: 2.5)
    h.refresh()
    check(h.controls.map(\.id) == ["watch", "command", "help", "quit"], "two ways, no Fight, nothing grey: \(h.controls.map(\.id))")
    check(h.controls.allSatisfy { $0.enabled && $0.rect.height >= 44 && h.bounds.contains($0.rect) }, "all large and on screen")
    key(g, 36, "\r")
    check(!g.state.menu && g.state.watching, "Return takes the first word, Watch")
    key(g, 53, "\u{1b}")
    h.refresh()
    check(h.controls.first?.id == "continue", "a waiting night puts Continue first")
    key(g, 124, "")
    key(g, 124, "")
    key(g, 36, "\r")
    h.refresh()
    let a = h.controls.first { $0.id == "attack" }, d = h.controls.first { $0.id == "defend" }
    check(a != nil && d != nil && !a!.rect.intersects(d!.rect), "arrows and Return: Attack and Defend stand on the land")
    key(g, 53, "\u{1b}")
    h.refresh()
    check(h.controls.contains { $0.id == "watch" }, "Esc goes back one step")
    press(g, "command")
    h.refresh()
    press(g, side ? "attack" : "defend")
    check(!g.state.menu && g.state.paused && h.council != nil && g.side == side, "the captains lay out a plan while the night waits")
    key(g, 53, "\u{1b}")
    key(g, 36, "\r")
    h.refresh()
    check(h.council != nil && g.state.paused, "the menu and back: the plan still stands there")
    key(g, 36, "\r")
    h.refresh()
    check(!g.state.menu && !g.state.paused && !g.state.watching && h.council == nil, "Return begins the night")
    let v = h.sight
    key(g, 53, "\u{1b}")
    check(g.state.menu && g.state.paused, "Esc opens the menu")
    key(g, 36, "\r")
    h.refresh()
    check(!g.state.menu && !g.state.paused && hypot(h.sight.x - v.x, h.sight.z - v.z) < 1, "Return goes back to the same view")
    press(g, "map")
    var end = CACurrentMediaTime() + 4
    while !h.mapping || h.sight.blend < 1, CACurrentMediaTime() < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03)); h.refresh() }
    let map = h.sight
    key(g, 53, "\u{1b}")
    key(g, 36, "\r")
    h.refresh()
    check(h.mapping && h.sight.blend == map.blend && abs(h.sight.distance - map.distance) < 1, "Map, Menu, Continue: still the map, \(Int(h.sight.distance)) m")
    press(g, "map")
    end = CACurrentMediaTime() + 4
    while h.sight.blend > 0, CACurrentMediaTime() < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03)); h.refresh() }
    check(!h.mapping && hypot(h.sight.x - v.x, h.sight.z - v.z) < 4, "and Map again goes back to the view before")
    press(g, "faster")
    check(g.state.speed == 4, "Faster")
    press(g, "faster")
    check(g.state.speed == 1, "and back")
    press(g, "faster")
    press(g, "pause")
    check(g.state.paused, "Pause")
    g.siege = nil
    h.refresh()
    check(h.command == nil && h.controls.contains { $0.id == "pause" }, "without a Siege the camera, time and menu still work")
  }

  static func shot(_ g: Game, _ name: String) {
    let h = g.hud!
    h.refresh()
    let scale = 2.0, w = Int(h.bounds.width * scale), t = Int(h.bounds.height * scale)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: t, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = h.bounds.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.setFillColor(NSColor(srgbRed: 0.16, green: 0.2, blue: 0.2, alpha: 1).cgColor)
    ctx.fill(h.bounds)
    for (tone, b) in [(NSColor(srgbRed: 0.35, green: 0.36, blue: 0.36, alpha: 1), false), (NSColor(srgbRed: 0.45, green: 0.32, blue: 0.22, alpha: 1), true)] {
      ctx.setFillColor(tone.cgColor)
      ctx.setStrokeColor(tone.cgColor)
      if b {
        for u in g.figures where u.shown && (h.sight.blend < 0.5) {
          for i in 0..<80 {
            let x = u.x + Double(i % 10) * 0.65 - 2.9, z = u.z + Double(i / 10) * 0.75 - 2.6
            guard let p = h.screen(x, h.ground(x, z), z), let q = h.screen(x, h.ground(x, z) + 1.8, z) else { continue }
            ctx.setStrokeColor((u.attacker ? Mark.ember : Mark.tide).withAlphaComponent(0.75).cgColor)
            ctx.setLineWidth(max(1, (q.y - p.y) * 0.3))
            ctx.strokeLineSegments(between: [p, q])
          }
        }
      } else {
        for w in Site.walls where h.sight.blend < 0.5 {
          let all = [(w.from, 0.0), (w.to, 0.0), (w.to, w.height), (w.from, w.height)].compactMap { h.screen($0.0.x, h.ground($0.0.x, $0.0.z) + $0.1, $0.0.z) }
          guard all.count == 4 else { continue }
          ctx.addLines(between: all)
          ctx.closePath()
          ctx.fillPath()
        }
      }
    }
    h.draw(h.bounds)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: root + "/Build/Interface/calm-\(name).png"))
  }
  static func openings(_ side: Bool) -> [(name: String, line: String)] {
    side ? [("Let them decide", "Your captains choose"), ("Strike hard", "Quick, and costly"), ("Wear them down", "Safer, and slow"), ("Shut them in", "Nothing gets out. Spread thin")]
      : [("Let them decide", "Your captains choose"), ("Hold everything", "Every side, but thin"), ("Hold the inner walls", "The outer ones will fall"), ("Go out and hit them", "Some may not get back")]
  }
  static func images(_ w: Double, _ h: Double) {
    let n = Int(w)
    let g = begin(true, w, h)
    shot(g, "\(n)-moved")
    key(g, 4, "h")
    let done = CACurrentMediaTime() + 0.5
    while CACurrentMediaTime() < done {
      g.hud.refresh()
      Thread.sleep(forTimeInterval: 0.03)
    }
    shot(g, "\(n)-calm")
    press(g, "calm")
    press(g, "wing 0")
    shot(g, "\(n)-chosen")
    let p = g.hud.screen(0, 3, 2.2)!
    tap(g, p)
    shot(g, "\(n)-point")
    tap(g, p, 2)
    shot(g, "\(n)-sent")
    Thread.sleep(forTimeInterval: 2.1)
    g.play(20)
    g.hud.wake()
    shot(g, "\(n)-wish")
    let plan = Will(id: 1, wing: 1, words: "Attack the Water gate", yes: "Attack", no: "Wait", place: Site.Spot(g.hud.command!.middle(g.hud.command!.living(1))!.x, g.hud.command!.middle(g.hud.command!.living(1))!.z), weight: 1, formed: g.siege!.clock - 15, acts: g.siege!.clock + 30)
    var plans = [plan]
    g.hud.wills = { _ in plans }
    shot(g, "\(n)-will")
    plans = []
    g.hud.refresh()
    press(g, "engines")
    tap(g, g.hud.screen(-16, 4, 2.2)!)
    shot(g, "\(n)-fire")
    key(g, 53, "\u{1b}")
    key(g, 53, "\u{1b}")
    press(g, "map")
    shot(g, "\(n)-map")
    press(g, "map")
    g.hud.hide()
    shot(g, "\(n)-quiet")
    g.state.paused = true
    g.state.menu = true
    g.state.resumable = true
    shot(g, "\(n)-menu")
    g.state.menu = true
    press(g, "help")
    shot(g, "\(n)-guide")
    press(g, "filled")
    g.state.resumable = false
    shot(g, "\(n)-start")
    press(g, "command")
    shot(g, "\(n)-side")
    let d = begin(false, w, h)
    press(d, "wing 6")
    tap(d, d.hud.screen(0, 3, -2.2)!)
    shot(d, "\(n)-defend")
    key(d, 53, "\u{1b}")
    let u = d.figures[13]
    d.hud.look(u.x, u.z)
    d.hud.refresh()
    let (a, z) = box(d, [12, 13, 14])
    mouse(d, .leftMouseDown, a)
    mouse(d, .leftMouseDragged, z)
    shot(d, "\(n)-box")
  }
  static func main() {
    _ = NSApplication.shared
    defer { store.removePersistentDomain(forName: named) }
    let part = CommandLine.arguments[2], side = !part.hasSuffix("-d")
    if part.hasPrefix("calm") { calm(side) }
    if part.hasPrefix("choose") { choose(side) }
    if part.hasPrefix("order") { order(side) }
    if part.hasPrefix("camera") { camera(side) }
    if part.hasPrefix("fade") { fade(side) }
    if part.hasPrefix("hem") { hem(side) }
    if part.hasPrefix("will") { will(side) }
    if part.hasPrefix("late") { late() }
    if part.hasPrefix("plan") { plan(side) }
    if part.hasPrefix("edge") { edge(side) }
    if part.hasPrefix("menus") { menus(side) }
    if part.hasPrefix("obey") { obey(side, Int(part.dropFirst(4).prefix(1))!) }
    if part == "960" { images(960, 620) }
    if part == "1512" { images(1512, 982) }
    if part == "1728" { images(1728, 1117) }
    print("PASS")
  }
}

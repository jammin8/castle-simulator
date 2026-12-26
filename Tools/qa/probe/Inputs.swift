#if JOINED
import Cocoa
import SceneKit
@testable import vesper

final class Finger: NSEvent {
  var zoom = 0.0, twist: Float = 0, at = CGPoint.zero, flags: NSEvent.ModifierFlags = [], part: NSEvent.Phase = [], glide: NSEvent.Phase = []
  var x = 0.0, y = 0.0, fine = true
  override var magnification: CGFloat { zoom }
  override var rotation: Float { twist }
  override var locationInWindow: NSPoint { at }
  override var modifierFlags: NSEvent.ModifierFlags { flags }
  override var phase: NSEvent.Phase { part }
  override var momentumPhase: NSEvent.Phase { glide }
  override var scrollingDeltaX: CGFloat { x }
  override var scrollingDeltaY: CGFloat { y }
  override var hasPreciseScrollingDeltas: Bool { fine }
  override var isDirectionInvertedFromDevice: Bool { true }
  override var deltaX: CGFloat { x }
  override var deltaY: CGFloat { y }
}

enum Inputs {
  static func run() {
    let g = Stand.headless()
    let h = Hands(g)
    let hud = g.hud!
    let middle = CGPoint(x: 750, y: 450)
    let minute = Stand.number("minute", 8), seed = UInt64(Stand.number("seed", 7))
    func same(_ a: CameraPose, _ b: CameraPose, _ e: Double = 0.01) -> Bool { Hands.same(a, b, e) }
    func wait(_ n: Int) { for _ in 0..<n { Stand.step(g, 1.0 / 60) }; hud.refresh() }
    func real(_ s: Double) {
      let end = CACurrentMediaTime() + s
      while CACurrentMediaTime() < end {
        Stand.step(g, 1.0 / 60)
        hud.refresh()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.0 / 60))
      }
    }
    func finger(_ f: (Finger) -> Void) -> Finger { let e = Finger(); e.at = middle; f(e); return e }
    func slide(_ all: [(Double, Double)], _ m: NSEvent.ModifierFlags = []) {
      hud.scrollWheel(with: finger { $0.part = .began; $0.flags = m })
      for (x, y) in all { hud.scrollWheel(with: finger { $0.part = .changed; $0.x = x; $0.y = y; $0.flags = m }) }
      hud.scrollWheel(with: finger { $0.part = .ended; $0.flags = m })
    }
    func pinch(_ all: [Double]) {
      hud.magnify(with: finger { $0.part = .began })
      for v in all { hud.magnify(with: finger { $0.part = .changed; $0.zoom = v }) }
      hud.magnify(with: finger { $0.part = .ended })
    }
    func twist(_ all: [Float]) {
      hud.rotate(with: finger { $0.part = .began })
      for v in all { hud.rotate(with: finger { $0.part = .changed; $0.twist = v }) }
      hud.rotate(with: finger { $0.part = .ended })
    }
    func fresh(_ attacking: Bool = true, watching: Bool = false) {
      g.watching = watching
      Stand.night(g, attacking: attacking, seed: seed, minute: minute)
      hud.pointer = middle
      hud.refresh()
      hud.home()
      wait(2)
    }
    func press(_ id: String) -> Bool {
      hud.refresh()
      guard let c = hud.controls.first(where: { $0.id == id }) else { return false }
      h.tap(CGPoint(x: c.rect.midX, y: c.rect.midY))
      hud.refresh()
      return true
    }
    func ids() -> String { hud.controls.map { "\($0.id)\($0.enabled ? "" : "(off)")" }.joined(separator: ", ") }
    func sent() -> Int { hud.command?.wishes.count ?? 0 }
    func own() -> [(HUD.Body, CGPoint)] {
      let area = hud.bounds.insetBy(dx: 60, dy: 130)
      return hud.bodies.compactMap { b in hud.screen(b.x, b.y + 1, b.z).map { (b, $0) } }
        .filter { b, p in b.attacker == g.side && area.contains(p) && !hud.controls.contains { $0.rect.contains(p) } }
    }

    say("TOUCH: the new interface with real events")
    hud.refresh()
    func resume() { if !press("continue") { _ = press("filled") } }
    say("start screen shows:", ids())
    Verdicts.check(["watch", "command"].allSatisfy { id in hud.controls.contains { $0.id == id } }, "start screen: Watch and Command are there", ids())
    _ = press("command")
    say("after Command:", ids())
    h.press(53, "\u{1b}")
    hud.refresh()
    Verdicts.check(g.menu && hud.controls.contains { $0.id == "watch" }, "Esc on the side page goes back to the start screen", ids())
    _ = press("command")
    _ = press("attack")
    Verdicts.check(!g.menu && !g.paused && g.side && !g.watching && g.siege != nil, "Command, then Attack, starts an attack that runs", "menu \(g.menu) paused \(g.paused) side \(g.side) watching \(g.watching)")
    wait(4)
    Verdicts.check(!Sight.shared.open, "fog is on in Attack")
    say("in the battle:", ids())
    h.press(53, "\u{1b}")
    hud.refresh()
    Verdicts.check(g.menu && g.paused, "Esc with nothing chosen opens the menu and pauses", "menu \(g.menu) paused \(g.paused)")
    say("menu during a battle:", ids())
    Verdicts.check(hud.controls.contains { $0.id == "continue" }, "the menu during a battle offers Continue")
    _ = press("command")
    _ = press("defend")
    wait(4)
    Verdicts.check(!g.menu && !g.side && !g.paused && !g.watching, "Command, then Defend, starts a defence")
    Verdicts.check(!Sight.shared.open, "fog is on in Defend")
    h.press(53, "\u{1b}")
    _ = press("watch")
    wait(4)
    Verdicts.check(!g.menu && g.watching && !g.paused, "Watch starts and is watched", "menu \(g.menu) watching \(g.watching)")
    Verdicts.check(Sight.shared.open, "fog is off in Watch")
    say("while watching:", ids())
    h.press(53, "\u{1b}"); hud.refresh()
    h.press(124, ""); hud.refresh()
    h.press(36, "\r"); hud.refresh(); wait(2)
    say("menu by keys (Esc, Right, Return): menu \(g.menu) watching \(g.watching), shows", ids())

    fresh()
    var heard = 0
    let ear = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .leftMouseDown, .leftMouseUp]) { heard += 1; return $0 }
    let was = g.paused
    h.press(49, " ")
    let toggled = g.paused != was
    h.press(49, " ")
    if let ear { NSEvent.removeMonitor(ear) }
    guard toggled, heard >= 4 else { say("HARNESS FAULT: events do not reach the window (\(heard)), results below mean nothing"); exit(3) }

    for (code, name) in [(13, "W"), (1, "S"), (0, "A"), (2, "D"), (12, "Q"), (14, "E"), (126, "Up"), (125, "Down"), (123, "Left"), (124, "Right")] as [(UInt16, String)] {
      hud.home(); wait(2)
      let a = g.field.pose
      h.key(code, name.lowercased()); wait(30)
      let b = g.field.pose
      h.key(code, name.lowercased(), down: false); wait(90)
      let c = g.field.pose
      wait(30)
      Verdicts.check(!same(a, b, 0.05), "key \(name) flies the view", String(format: "%.2f m in 0.5 s", hypot(b.x - a.x, b.z - a.z) + abs(b.rise - a.rise)))
      Verdicts.check(same(c, g.field.pose, 0.001), "key \(name) let go: view comes to rest")
    }
    hud.home(); wait(2)
    var a = g.field.pose
    slide([(3, 2), (3, 2)])
    Verdicts.check(same(a, g.field.pose), "a slide under 16 points does nothing")
    slide([(20, 10), (20, 10), (20, 10)]); wait(1)
    Verdicts.check(!same(a, g.field.pose, 0.05), "slide moves the view", String(format: "%.1f m", hypot(g.field.pose.x - a.x, g.field.pose.z - a.z)))
    a = g.field.pose
    let eye = g.field.eye.simdWorldPosition
    slide([(20, 5), (20, 5), (20, 5)], .option); wait(1)
    Verdicts.check(simd_distance(eye, g.field.eye.simdWorldPosition) < 0.5 && !same(a, g.field.pose), "Option and slide looks around from the same place", "eye moved \(simd_distance(eye, g.field.eye.simdWorldPosition)) m")
    hud.home(); wait(2)
    a = g.field.pose
    pinch([0.05, 0.1, 0.1]); real(0.6)
    Verdicts.check(g.field.pose.distance < a.distance, "pinch out brings the view closer", String(format: "%.1f to %.1f", a.distance, g.field.pose.distance))
    a = g.field.pose
    pinch([0.01, 0.01]); real(0.4)
    Verdicts.check(same(a, g.field.pose), "a tremble of a pinch does nothing")
    twist([3, 3, 3]); real(0.4)
    Verdicts.check(same(a, g.field.pose), "twist under 12 degrees does nothing", "turned \(abs(g.field.pose.angle - a.angle) * 180 / .pi)")
    twist([5, 5, 5, 5, 5]); real(0.6)
    let turned = abs(g.field.pose.angle - a.angle) * 180 / .pi
    Verdicts.check(turned > 8 && turned < 40, "twist of 25 degrees turns the view", String(format: "%.1f degrees", turned))
    hud.home(); wait(2)
    let from = g.field.eye.simdWorldPosition, view = g.field.pose
    h.mouse(.rightMouseDown, middle)
    for i in 1...10 { hud.rightMouseDragged(with: finger { $0.at = CGPoint(x: middle.x + Double(i) * 8, y: middle.y); $0.x = 8 }) }
    h.mouse(.rightMouseUp, CGPoint(x: middle.x + 80, y: middle.y)); wait(1)
    Verdicts.check(simd_distance(from, g.field.eye.simdWorldPosition) < 0.5 && !same(view, g.field.pose), "right-drag looks around from where you are", "eye moved \(simd_distance(from, g.field.eye.simdWorldPosition)) m")

    for side in [true, false] {
      let seat = side ? "Attack" : "Defend"
      fresh(side)
      let off = own().compactMap { b, p in g.field.point(SCNVector3(b.x, b.y + 1, b.z)).map { hypot($0.x - p.x, $0.y - p.y) } }.max() ?? 0
      Verdicts.check(off < 2, "\(seat): the interface points where the picture is", String(format: "worst %.1f points", off))
      let seen = own()
      let clear = seen.filter { hud.picked($0.1) == .company($0.0.id) }
      say("\(seat): own companies in view \(seen.count), a click in their middle means them: \(clear.count)")
      guard let (one, p) = clear.first else { Verdicts.check(false, "\(seat): some company can be clicked"); continue }
      let pose = g.field.pose
      h.tap(p); wait(1)
      Verdicts.check(hud.command?.chosen == [one.id], "\(seat): click chooses the company", "chosen \(hud.command?.chosen.sorted() ?? []), wanted \(one.id)")
      let places = [CGPoint(x: 900, y: 420), CGPoint(x: 600, y: 420), CGPoint(x: 750, y: 300), CGPoint(x: 1000, y: 560), CGPoint(x: 500, y: 560)]
      let place = places.first { q in if case .ground? = hud.picked(q), !hud.controls.contains(where: { $0.rect.contains(q) }) { return true }; return false } ?? places[0]
      let before = sent()
      h.tap(place); wait(1)
      say("\(seat): one click offers '\(hud.pointed?.offer.title ?? "nothing")', refusal '\(hud.pointed?.offer.refusal ?? "")'")
      Verdicts.check(sent() == before, "\(seat): a single click never moves anyone")
      h.twice(place); wait(2)
      Verdicts.check(sent() > before, "\(seat): double-click sends", "orders \(before) to \(sent())")
      Verdicts.check(same(pose, g.field.pose), "\(seat): choosing and sending leave the camera alone")
      h.press(6, "z", .command); wait(1)
      Verdicts.check(sent() == before, "\(seat): Command-Z takes the order back", "orders \(sent())")
      h.tap(place); wait(1)
      let pointing = hud.pointed != nil
      h.press(53, "\u{1b}"); wait(1)
      Verdicts.check(pointing && hud.pointed == nil && !(hud.command?.empty ?? true), "\(seat): first Esc drops the target, not the choice")
      h.press(53, "\u{1b}"); wait(1)
      Verdicts.check(hud.command?.empty ?? false, "\(seat): second Esc drops the choice")
      Verdicts.check(!g.menu, "\(seat): no menu yet")
      h.drag(CGPoint(x: 100, y: 160), CGPoint(x: 1400, y: 760)) { hud.refresh() }
      wait(1)
      let many = hud.command?.chosen ?? []
      Verdicts.check(many.count > 1 && many.allSatisfy { id in g.after.figures.first { $0.id == id }?.attacker == side }, "\(seat): a box chooses several of your own", "\(many.count)")
      h.drag(CGPoint(x: 700, y: 400), CGPoint(x: 720, y: 415)); wait(1)
      Verdicts.check(hud.command?.chosen == many, "\(seat): a tiny box is a click and does not lose the choice", "\(hud.command?.chosen.count ?? -1)")
      h.press(53, "\u{1b}"); h.press(53, "\u{1b}"); wait(1)
      if g.menu { resume() }
      if let foe = hud.bodies.first(where: { b in b.attacker != side && hud.screen(b.x, b.y + 1, b.z).map { hud.picked($0) == .company(b.id) } ?? false }), let q = hud.screen(foe.x, foe.y + 1, foe.z) {
        h.tap(q); wait(1)
        Verdicts.check(!(hud.command?.chosen.contains(foe.id) ?? false), "\(seat): an enemy cannot be chosen")
      }
      for (n, code) in [18, 19, 20, 21].enumerated() {
        guard let w = hud.command?.wings.indices.contains(n) == true ? hud.command?.wings[n].id : nil, let men = hud.command?.living(w), !men.isEmpty else { continue }
        let a = g.field.pose
        h.press(UInt16(code), "\(n + 1)"); wait(1)
        Verdicts.check(hud.command?.chosen == Set(men), "\(seat): key \(n + 1) chooses a wing", "\(men.count) companies")
        Verdicts.check(same(a, g.field.pose), "\(seat): key \(n + 1) leaves the view")
        h.press(UInt16(code), "\(n + 1)"); real(1.6)
        let m = hud.command?.middle(men)
        let near = m.flatMap { hud.lift($0.x, $0.z, 1) }.map { hud.bounds.insetBy(dx: 80, dy: 80).contains($0) } ?? false
        Verdicts.check(near, "\(seat): key \(n + 1) again goes there")
      }
      hud.command?.clear(); wait(1)
      let field = g.field.pose
      h.press(48, "\t"); real(1.2)
      Verdicts.check(hud.mapping, "\(seat): Tab opens the map")
      let all = hud.bodies.filter { $0.attacker == side }.compactMap { hud.lift($0.x, $0.z) }
      Verdicts.check(all.allSatisfy(hud.bounds.contains), "\(seat): the map shows every own company", "\(all.filter(hud.bounds.contains).count) of \(all.count)")
      h.press(48, "\t"); real(1.2)
      Verdicts.check(!hud.mapping && same(field, g.field.pose, 0.3), "\(seat): Tab again gives the old view back", String(format: "off by %.2f m", hypot(field.x - g.field.pose.x, field.z - g.field.pose.z)))
      h.press(4, "h"); wait(1)
      Verdicts.check(hud.calm && g.field.cleanView, "\(seat): H is the calm view")
      h.press(4, "h"); wait(1)
      Verdicts.check(!hud.calm && !g.field.cleanView, "\(seat): H again brings the controls back")
      let k = g.field.pose
      h.press(40, "k"); real(0.5)
      Verdicts.check(same(k, g.field.pose) && !g.menu, "\(seat): K does nothing any more")
      h.press(49, " "); let clock = g.elapsed; wait(30)
      Verdicts.check(g.paused && g.elapsed == clock, "\(seat): Space stops the battle")
      h.tap(p); wait(1)
      let still = sent()
      h.twice(place); wait(1)
      if !(hud.command?.empty ?? true) { Verdicts.check(sent() > still, "\(seat): orders can be given while paused", "orders \(still) to \(sent())") }
      h.press(49, " "); wait(1)
      Verdicts.check(!g.paused, "\(seat): Space goes on")
      hud.command?.clear()
    }

    say("FIRST STEP after a double-click, in battle seconds")
    var steps: [Double] = []
    for side in [true, false] {
      fresh(side)
      for (b, _) in own().prefix(8) {
        guard let c = hud.command, let crowd = g.crowd else { continue }
        c.choose([b.id])
        let men = crowd.soldiers.filter { Int($0.company) == b.id }
        guard men.count > 5 else { continue }
        let start = Dictionary(men.map { ($0.id, SIMD2($0.x, $0.z)) }, uniquingKeysWith: { x, _ in x })
        let goals = [(0.0, 18.0), (18, 0), (-18, 0), (0, -18)].map { CGPoint(x: b.x + $0.0, y: b.z + $0.1) }
        guard let q = goals.compactMap({ hud.lift($0.x, $0.y) }).first(where: { q in if case .ground? = hud.picked(q) { return hud.bounds.insetBy(dx: 60, dy: 130).contains(q) }; return false }) else { continue }
        let n = sent(), t = g.elapsed
        h.tap(q); hud.refresh(); h.tap(q, 2); hud.refresh()
        guard sent() > n else { say("  company \(b.id): not sent, offer '\(hud.pointed?.offer.title ?? "none")' \(hud.pointed?.offer.refusal ?? "")"); continue }
        var took = 99.0
        while g.elapsed < t + 8 {
          Stand.step(g, 1.0 / 60)
          let moved = crowd.soldiers.filter { m in start[m.id].map { simd_distance($0, SIMD2(m.x, m.z)) > 0.4 } ?? false }.count
          if moved * 4 >= men.count { took = g.elapsed - t; break }
        }
        steps.append(took)
        say(String(format: "  %@ company %d: a quarter of its men moved 0.4 m after %.2f s", side ? "attack" : "defend", b.id, took))
      }
    }
    Verdicts.check(!steps.isEmpty && steps.allSatisfy { $0 <= 2 }, "the first step comes within 2 s", steps.map { String(format: "%.1f", $0) }.joined(separator: " "))

    say("SIZES")
    fresh()
    for (w, t) in [(960.0, 620.0), (1100, 700), (1500, 910), (2560, 1300), (960, 1200)] {
      g.window.setContentSize(NSSize(width: w, height: t)); wait(2)
      for chosen in [false, true] {
        if chosen { hud.command?.choose(wing: hud.command?.wings.first?.id ?? 0) } else { hud.command?.clear() }
        hud.pointer = CGPoint(x: w / 2, y: t / 2); hud.wake(); hud.refresh()
        let all = hud.controls
        let out = all.filter { !hud.bounds.contains($0.rect) }.map(\.id)
        let little = all.filter { $0.rect.width < 43.5 || $0.rect.height < 43.5 }.map { "\($0.id) \(Int($0.rect.width))x\(Int($0.rect.height))" }
        var cover: [String] = []
        for i in all.indices { for j in all.indices where j > i { let r = all[i].rect.intersection(all[j].rect); if r.width > 1 && r.height > 1 { cover.append("\(all[i].id)/\(all[j].id)") } } }
        Verdicts.check(out.isEmpty && cover.isEmpty, "\(Int(w))x\(Int(t))\(chosen ? " with a wing chosen" : ""): every button is inside and none covers another", "\(all.count) buttons; outside \(out); over each other \(cover)")
        if !little.isEmpty { say("  under 44 points:", little) }
      }
    }
    g.window.setContentSize(NSSize(width: 1500, height: 910)); wait(2)

    say("ODD INPUT")
    fresh()
    h.mouse(.leftMouseDown, CGPoint(x: 300, y: 300))
    for x in stride(from: 300.0, through: 2600, by: 230) { h.mouse(.leftMouseDragged, CGPoint(x: x, y: -200)); hud.refresh() }
    h.mouse(.leftMouseUp, CGPoint(x: 2600, y: -200)); wait(2)
    var rest = g.field.pose
    h.mouse(.leftMouseDragged, CGPoint(x: 500, y: 500)); wait(1)
    Verdicts.check(same(rest, g.field.pose), "drag out of the window and let go: nothing stays held")
    h.mouse(.leftMouseDown, CGPoint(x: 300, y: 300))
    h.mouse(.leftMouseDragged, CGPoint(x: 500, y: 500))
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: g.window)
    let n = hud.command?.chosen
    h.mouse(.leftMouseDragged, CGPoint(x: 1300, y: 700)); h.mouse(.leftMouseUp, CGPoint(x: 1300, y: 700)); wait(1)
    Verdicts.check(hud.command?.chosen == n, "window lost during a box: the box is dropped")
    func rests(_ name: String) { wait(120); rest = g.field.pose; wait(60); Verdicts.check(same(rest, g.field.pose, 0.001), name) }
    g.paused = false
    h.key(13, "w"); wait(10); h.press(49, " "); wait(5); h.press(49, " "); h.key(13, "w", down: false); rests("W held through a pause: rests after letting go")
    h.key(13, "w"); wait(10); h.shift(true); wait(5); h.shift(false); h.key(13, "w", down: false); rests("Shift while flying: rests after letting go")
    h.key(13, "w"); wait(10)
    h.send(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: g.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55)!)
    rests("Command pressed while flying: no key sticks")
    h.key(13, "w", down: false)
    h.key(13, "w"); wait(10); NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: g.window); rests("window lost while flying: no key sticks")
    h.key(13, "w", down: false)
    h.key(13, "w"); wait(10); h.press(48, "\t"); real(1); h.key(13, "w", down: false); real(0.5); h.press(48, "\t"); real(1); rests("Tab while flying: no key sticks")
    h.key(13, "w"); wait(5); h.press(53, "\u{1b}"); wait(1)
    let menu = g.menu
    h.key(13, "w", down: false)
    if menu { resume() }
    Verdicts.check(menu, "Esc while flying opens the menu"); rests("Esc while flying, then Continue: no key sticks")
    let kept = g.field.pose
    h.press(53, "\u{1b}"); wait(20); resume(); wait(2)
    Verdicts.check(same(kept, g.field.pose) && !g.paused && !g.menu, "menu and Continue give the same view back, running", "menu \(g.menu) paused \(g.paused)")
    h.press(48, "\t"); real(1); let flat = hud.mapping
    h.press(53, "\u{1b}"); wait(2); if g.menu { resume() }; real(1)
    say("menu from the map and back: map before \(flat), after \(hud.mapping), menu \(g.menu), pitch \(g.field.pose.pitch)")
    if hud.mapping { h.press(48, "\t"); real(1) }
    fresh()
    for i in 0..<240 {
      h.tap(CGPoint(x: 200 + Double(i * 37 % 1100), y: 150 + Double(i * 53 % 600)), 1 + i % 3)
      if i % 10 == 0 { wait(1); if g.menu { resume() } }
    }
    Verdicts.check(true, "240 quick clicks anywhere, no crash", "menu \(g.menu) paused \(g.paused) chosen \(hud.command?.chosen.count ?? -1) orders \(sent())")
    for code in 0..<128 where code != 53 { h.press(UInt16(code), "x"); if code % 8 == 0 { wait(1) } }
    Verdicts.check(true, "every key code pressed, no crash", "menu \(g.menu) paused \(g.paused)")
    fresh(true, watching: true)
    h.tap(own().first?.1 ?? middle); h.twice(middle); h.press(18, "1"); h.drag(CGPoint(x: 100, y: 160), CGPoint(x: 1400, y: 760)); wait(1)
    Verdicts.check(hud.command?.empty ?? true, "watching: nobody can be chosen")

    say("THE END")
    g.watching = false
    Stand.night(g, seed: seed, minute: 60)
    hud.refresh(); wait(2)
    say("winner \(g.siege?.winner.map { "\($0)" } ?? "none"), buttons at once:", ids())
    h.tap(middle); h.press(49, " "); wait(1)
    Verdicts.check(!g.menu, "a click in the first moment of the end does not skip it")
    real(9.5)
    say("after 9.5 s:", ids())
    Verdicts.check(press("menu") && g.menu, "the end leads back to the menu")
    _ = press("command"); _ = press("attack"); wait(3)
    Verdicts.check(!g.menu && g.siege?.winner == nil && !g.paused, "a new battle starts from there", ids())
    say("TOUCH failures:", Verdicts.bad)
  }
}
#endif

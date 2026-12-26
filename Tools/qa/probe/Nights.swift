#if BEASTS && FILM && JOINED && PRELUDE
import Cocoa
import SceneKit
@testable import vesper

@MainActor
enum Nights {
  static let small = "night in a window"

  static func screen() {
    let second = Stand.flag("second") != nil
    UserDefaults.standard.set(!second, forKey: small)
    Lab.launch(hidden: false) { @MainActor g in
      Orders.folder = Stand.flag("out") ?? "Build/QA/nights/screen"
      try? FileManager.default.createDirectory(atPath: Orders.folder, withIntermediateDirectories: true)
      Grab.shared.hook(g.field)
      let h = Hands(g), hud = g.hud!
      @MainActor func rest(_ s: Double) async { let end = CACurrentMediaTime() + s; while CACurrentMediaTime() < end { await Lab.wait(0.03); hud.refresh() } }
      @MainActor func button(_ id: String) async -> Bool {
        for _ in 0..<100 where !hud.controls.contains(where: { $0.id == id && $0.enabled }) { await rest(0.05); hud.wake() }
        guard let c = hud.controls.first(where: { $0.id == id && $0.enabled }) else { say("  FAULT no button \(id): \(hud.controls.map(\.id))"); return false }
        h.tap(CGPoint(x: c.rect.midX, y: c.rect.midY)); await rest(0.2)
        return true
      }
      @MainActor func state(_ t: String, _ n: Int) {
        let p = g.field.pose, s = g.window.styleMask.contains(.fullScreen)
        say(String(format: "SCREEN %@: full %@, window %.0fx%.0f, picture %.0fx%.0f, interface %.0fx%.0f, clock %.1f, lead %.1f, paused %@, menu %@, camera %.1f %.1f %.1f, remembered window %@, buttons outside %d", t, "\(s)", g.window.frame.width, g.window.frame.height, g.field.bounds.width, g.field.bounds.height, hud.bounds.width, hud.bounds.height, g.siege?.clock ?? -1, g.prelude?.clock ?? -1, "\(g.paused)", "\(g.menu)", p.x, p.z, p.distance, "\(UserDefaults.standard.bool(forKey: small))", hud.controls.filter { !hud.bounds.contains($0.rect) }.count))
        hud.wake(); Orders.number = n; Orders.stamp = ""; Orders.shoot(g, t)
      }
      @MainActor func toggle(_ t: String, _ n: Int) async {
        let was = g.window.styleMask.contains(.fullScreen), c = g.siege?.clock ?? 0, t0 = CACurrentMediaTime()
        g.window.toggleFullScreen(nil)
        for _ in 0..<100 where g.window.styleMask.contains(.fullScreen) == was { await rest(0.05) }
        await rest(1.8)
        say(String(format: "  %@: battle moved %.1f s in %.1f s", t, (g.siege?.clock ?? 0) - c, CACurrentMediaTime() - t0))
        state(t, n)
      }
      if second {
        _ = await button("continue"); await rest(3)
        state("continued in full screen", 10); await rest(1.5)
        state("1.5 s later", 11)
        await toggle("left after Continue", 12)
      } else {
        if Stand.flag("fresh") != nil {
          UserDefaults.standard.set(false, forKey: small)
          _ = await button("command"); _ = await button("attack"); await rest(3)
          state("new night in full screen", 20)
          say("  plan shown \(hud.controls.contains { $0.id == "council begin" }), buttons \(hud.controls.map(\.id))")
          _ = await button("council begin"); await rest(2)
          state("begun in full screen", 21)
          g.window.toggleFullScreen(nil); await rest(2)
          UserDefaults.standard.set(true, forKey: small)
          return
        }
        _ = await button("command"); _ = await button("attack"); _ = await button("council begin")
        await rest(1); g.speed = 8
        while let p = g.prelude, p.stage != .battle { await rest(0.1) }
        await rest(2); g.speed = 1
        hud.move(CameraPose(x: -20, z: 30, rise: 6, angle: 0.4, pitch: 0.5, distance: 40)); await rest(0.5)
        state("in the window", 0)
        await toggle("into full screen", 1)
        await toggle("back in the window", 2)
        await toggle("full screen again", 3)
        g.keepNight(); g.keeper?.finish()
        say("  saved \(FileManager.default.fileExists(atPath: Game.keptFile!.path)) at \(g.siege!.clock)")
        g.window.toggleFullScreen(nil); await rest(2)
      }
      UserDefaults.standard.set(true, forKey: small)
      for s in Lab.watch.newStops() { say(String(format: "STOP for %.2f s", s.length)) }
    }
  }

  static func run() {
    UserDefaults.standard.set(true, forKey: small)
    Lab.launch(hidden: true) { @MainActor g in
      Watch.stop = 0.5
      let out = Stand.flag("out") ?? "Build/QA/nights/try", seat = Stand.flag("seat") ?? "watch", goal = Stand.number("to", 25) * 60, pace = Stand.number("pace", 8), will = Stand.flag("will") ?? "none"
      Orders.folder = out
      try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
      Grab.shared.hook(g.field)
      let h = Hands(g), hud = g.hud!, begun = CACurrentMediaTime(), wall = Stand.number("wall", 270)
      var plays = [(at: Double, words: [String])]()
      if let f = Stand.flag("play"), let text = try? String(contentsOfFile: f, encoding: .utf8) {
        for line in text.split(separator: "\n") {
          let w = line.split(separator: " ").map(String.init)
          if let m = Double(w.first ?? ""), w.count > 1 { plays.append((m * 60, Array(w.dropFirst()))) }
        }
      }
      @MainActor func clock() -> String { String(format: "%5.2f", (g.siege?.clock ?? 0) / 60) }
      @MainActor func soldiers(_ side: Bool) -> Double { (g.siege?.units.filter { $0.attacker == side }.map(\.hp).reduce(0, +) ?? 0) * Double(Siege.companySize) }
      var words = "", willSeen = -1, met = Set<Int>(), last = [Int: SIMD2<Double>](), ready = [Double](), gates = [Double](), walls = [Double](), ladders = 0
      var minute = -1, fight = 0.0, busy = 0.0, dead = 0.0, run = 0.0, longest = 0.0, samples = 0, shots = 0, found = 0, notes = [String](), places = Set<String>(), before = 0.0
      @MainActor func place(_ x: Double, _ z: Double) -> String { Command.zone(Site.Spot(x, z)).name }
      @MainActor func shoot(_ n: Int, _ text: String) { Orders.number = n; Orders.stamp = ""; Orders.shoot(g, "\(clock()) \(text)") }
      @MainActor func listen() {
        hud.refresh()
        if hud.words != words {
          words = hud.words
          if !words.isEmpty { say("  \(clock()) SAID '\(words)'"); notes.append("said") }
        }
        if let w = hud.command?.herald.shown, w.id != willSeen {
          willSeen = w.id
          say("  \(clock()) ASKED by \(hud.command!.name(w.wing)): '\(w.words)' [\(w.yes) / \(w.no)] weight \(String(format: "%.2f", w.weight)), acts in \(Int(w.acts - (g.siege?.clock ?? 0))) s")
          shoot(300 + Int((g.siege?.clock ?? 0) / 10), "asked")
          if will == "yes" || will == "no" { let ok = will == "yes"; Task { @MainActor in await Lab.wait(1.2); if hud.controls.contains(where: { $0.id == "will look" }) { _ = await button("will look"); await Lab.wait(2); shoot(700 + Int((g.siege?.clock ?? 0) / 10), "looked") }; let done = await button(ok ? "will yes" : "will no"); say("  \(clock()) ANSWERED \(will) \(done ? "" : "BUT THE BUTTON WAS GONE")") } }
        }
      }
      @MainActor func measure() {
        guard let s = g.siege else { return }
        let t = s.clock, dt = t - before
        guard dt >= 1 || dt < 0 else { return }
        before = t
        let n = s.night, up = s.units.filter { $0.hp > 0 && !n.companies[$0.id].gone && $0.id < n.companies.count }
        let fighting = up.filter { $0.target != nil && $0.attacker }
        var moving = 0
        for u in up { if let o = last[u.id], hypot(u.x - o.x, u.z - o.y) > 0.25 * max(1, dt) { moving += 1 }; last[u.id] = SIMD2(u.x, u.z) }
        for u in fighting { places.insert(place(u.x, u.z)) }
        let fired = n.engines.filter { e in ready.indices.contains(e.id) && e.ready < ready[e.id] - 0.5 || ready.indices.contains(e.id) && e.ready > ready[e.id] + 0.5 }.count
        ready = n.engines.map(\.ready)
        shots += fired
        for i in n.gates.indices where gates.indices.contains(i) && gates[i] > 0 && n.gates[i] <= 0 { say("  \(clock()) GATE \(Site.gates[i].name) is open"); notes.append("gate") }
        for i in n.sections.indices where walls.indices.contains(i) && walls[i] > 0 && n.sections[i] <= 0 { say("  \(clock()) WALL section \(i) is down"); notes.append("wall") }
        gates = n.gates; walls = n.sections
        if n.ladders.count > ladders { say("  \(clock()) LADDERS now \(n.ladders.count)"); notes.append("ladder") }
        ladders = n.ladders.count
        let fresh = Set(hud.command?.picture.contacts.map(\.id) ?? []).subtracting(met)
        met.formUnion(fresh); found += fresh.count
        samples += 1
        fight += Double(fighting.count); busy += Double(moving)
        if fighting.isEmpty, fired == 0, fresh.isEmpty, moving < 2 { dead += dt; run += dt; longest = max(longest, run) } else { run = 0 }
        let m = Int(t / 60)
        if m != minute {
          if minute >= 0 {
            let k = Double(max(1, samples))
            say(String(format: "MIN %02d fight %.1f at %@ | moving %.1f | shots %d | new foes %d | still %.0f s, longest %.0f | %@ | men %.0f v %.0f, all %d v %d | gates %@ | line %d", minute, fight / k, places.sorted().joined(separator: ", "), busy / k, shots, found, dead, longest, notes.joined(separator: " "), soldiers(true), soldiers(false), s.survivors(true), s.survivors(false), n.gates.map { String(format: "%.1f", $0) }.joined(separator: " "), n.line))
          }
          minute = m; fight = 0; busy = 0; dead = 0; longest = 0; samples = 0; shots = 0; found = 0; notes = []; places = []
          if m % 2 == 0 { shoot(m, seat) }
        }
      }
      @MainActor func rest(_ s: Double) async { let end = CACurrentMediaTime() + s; while CACurrentMediaTime() < end { await Lab.wait(0.03); listen(); measure() } }
      @MainActor func button(_ id: String) async -> Bool {
        hud.pointer = CGPoint(x: hud.bounds.midX, y: hud.bounds.midY); hud.wake(); hud.refresh()
        guard let c = hud.controls.first(where: { $0.id == id && $0.enabled }) else { return false }
        h.tap(CGPoint(x: c.rect.midX, y: c.rect.midY)); await rest(0.15)
        return true
      }
      @MainActor func order(_ w: [String]) async {
        guard let c = hud.command, w.count >= 3 else { return }
        let engines = w[0] == "engines", rest2 = engines ? Array(w.dropFirst()) : Array(w.dropFirst(2)), wing = Int(w[1]) ?? -1
        guard rest2.count >= 2 || rest2.first == "foe" else { return }
        let n = rest2.count > 1 ? Int(rest2[1]) ?? 0 : 0
        var wanted: Picked, spot: Site.Spot
        switch rest2[0] {
        case "gate": wanted = .opening(n); spot = Site.gates[n].at
        case "section": wanted = .section(n, corner: false); spot = Siege.sections[n].at
        case "building": wanted = .building(n); spot = Site.buildings[n].at
        case "foe":
          let from = c.middle(engines ? [] : c.living(wing)) ?? Site.Spot(0, 40)
          guard let foe = hud.bodies.filter({ $0.attacker != g.side }).min(by: { hypot($0.x - from.x, $0.z - from.z) < hypot($1.x - from.x, $1.z - from.z) }) else { say("  \(clock()) PLAY \(w): no enemy in sight"); return }
          wanted = .company(foe.id); spot = Site.Spot(foe.x, foe.z)
        default:
          let x = Double(rest2[1]) ?? 0, z = Double(rest2.count > 2 ? rest2[2] : "0") ?? 0
          wanted = .ground(Site.Spot(x, z), y: Double(groundHeight(Float(x), Float(z)))); spot = Site.Spot(x, z)
        }
        g.speed = 1
        hud.look(spot.x, spot.z, turning: true); await rest(1.3)
        c.clear(); hud.refresh()
        guard await button(engines ? "engines" : "wing \(wing)") else { say("  \(clock()) PLAY \(w): no such button now"); return }
        guard let aim = hud.aimed(wanted), let at = hud.screen(aim.x, aim.y, aim.z) else { say("  \(clock()) PLAY \(w): not on the screen"); return }
        var spots = [at]
        for r in [14.0, 30, 50] { for a in 0..<8 { spots.append(CGPoint(x: Double(at.x) + r * cos(Double(a) * .pi / 4), y: Double(at.y) + r * sin(Double(a) * .pi / 4))) } }
        let inner = hud.bounds.insetBy(dx: 20, dy: 20), taken = hud.controls.map { $0.rect.insetBy(dx: -4, dy: -4) }
        let free = spots.filter { p in inner.contains(p) && !taken.contains { $0.contains(p) } }
        guard let p = free.first(where: { q in
          guard let t = hud.picked(q, past: true) else { return false }
          if case .ground = wanted { if case .ground = t { return true }; return false }
          return t == wanted
        }) else { say("  \(clock()) PLAY \(w): cannot be pointed at from here"); shoot(500 + Int((g.siege?.clock ?? 0) / 10), "cannot point"); return }
        hud.pointer = p; hud.refresh(); h.tap(p); await rest(0.6)
        let offer = hud.pointed?.offer, had = Set(c.wishes.map(\.id))
        shoot(500 + Int((g.siege?.clock ?? 0) / 10), w.joined(separator: " "))
        await rest(0.4)
        guard let offer, offer.enabled else { say("  \(clock()) PLAY \(w): refused '\(offer?.title ?? "nothing offered")' '\(offer?.refusal ?? "")'"); return }
        h.tap(p); h.tap(p, 2); await rest(0.4)
        say("  \(clock()) PLAY \(w): '\(offer.title)' '\(offer.line)' sent \(c.wishes.contains { !had.contains($0.id) })")
      }
      @MainActor func tell() {
        guard let s = g.siege, let c = hud.command else { return }
        let p = c.picture
        say("VIEW at \(clock()), \(c.untilDawn), \(c.phase); wishes \(c.wishes.map { "\(c.name($0.wing)) \($0.kind) \($0.place)" })")
        for w in p.wings {
          let ids = c.living(w.id), at = c.middle(ids)
          say("  wing \(w.id) \(w.name): \(ids.count) companies, \(Int(ids.compactMap { c.status($0)?.strength }.reduce(0, +) * Double(Siege.companySize))) men, around \(at.map { "\(place($0.x, $0.z)) (\(Int($0.x)), \(Int($0.z)))" } ?? "-"), \(w.intent.posture) \(Command.place(w.intent.aim)), morale \(String(format: "%.2f", ids.compactMap { c.status($0)?.morale }.reduce(0, +) / Double(max(1, ids.count)))), coming \(c.coming(w.id).map { "\(Int($0.at / 60)) min" } ?? "no")")
        }
        say("  enemy seen: \(p.contacts.filter { p.time - $0.seenAt < 60 }.map { "\($0.id) \(place($0.x, $0.z)) \(Int($0.strength * Double(Siege.companySize)))" })")
        say("  gates known \(p.known.gates.map { String(format: "%.1f", $0) }) walls known \(p.known.sections.map { String(format: "%.1f", $0) }) engines \(p.engines.map { "\($0.id)\($0.attacker ? "a" : "d") \(Int($0.at.x)),\(Int($0.at.z)) \(String(format: "%.1f", $0.health))" })")
        say("  truth: men \(s.survivors(true)) v \(s.survivors(false)); buttons \(hud.controls.map(\.id))")
      }

      let kept = Game.keptFile.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
      if kept {
        for _ in 0..<400 where !hud.controls.contains(where: { $0.id == "continue" && $0.enabled }) { await Lab.wait(0.05); hud.refresh() }
        await Lab.wait(2)
        if Stand.flag("menu") != nil {
          @MainActor func over(_ id: String) async { hud.refresh(); if let c = hud.controls.first(where: { $0.id == id }) { hud.pointer = CGPoint(x: c.rect.midX, y: c.rect.midY) }; await rest(0.4) }
          shoot(906, "saved night"); await rest(2); await over("watch"); shoot(907, "watch marked"); await rest(2)
          _ = await button("command"); await rest(0.6); await over("defend"); shoot(908, "defend marked"); await rest(2)
          _ = await button("back"); await rest(0.4); hud.pointer = nil
        }
        let t = CACurrentMediaTime(); _ = await button("continue")
        say(String(format: "NIGHT continues at %@, click %.2f s", clock(), CACurrentMediaTime() - t))
      } else {
        await Lab.wait(4)
        if let d = Stand.flag("difficulty").flatMap(Int.init) { g.difficulty = d; await Lab.wait(2) }
        shoot(900, "start screen")
        if seat != "watch" { _ = await button("command"); await Lab.wait(2) }
        let t = CACurrentMediaTime(), n = Lab.steps.count
        hud.refresh(); hud.wake(); hud.refresh()
        if let c = hud.controls.first(where: { $0.id == seat }) { h.tap(CGPoint(x: c.rect.midX, y: c.rect.midY)) }
        say(String(format: "NIGHT click %.2f s, seat %@", CACurrentMediaTime() - t, seat))
        _ = n
        await rest(1.5); shoot(901, "council")
        if seat != "watch" {
          for _ in 0..<Int(Stand.number("other", 0)) { _ = await button("council other"); await rest(0.8) }
          shoot(902, "council chosen"); await rest(0.5)
          if hud.controls.contains(where: { $0.id == "council begin" }) { _ = await button("council begin") } else {
            let card = Int(Stand.number("card", 0))
            _ = await button("plan card \(card)"); await rest(1.2)
            if card != 0 { shoot(909, "plan \(card)"); await rest(0.6); _ = await button("plan yes") }
          }
        }
        let limit = CACurrentMediaTime() + 60
        for k in 0..<3 where g.prelude != nil { await rest(5); shoot(903 + k, "lead-up") }
        g.speed = 2
        while let p = g.prelude, p.stage != .battle, CACurrentMediaTime() < limit { if g.paused { g.paused = false }; await rest(0.1) }
      }
      if let s = g.siege {
        let b = s.start.berths
        say("SIZES version \(NightKeeper.rules), seed \(s.start.seed), companies \(s.units.filter(\.attacker).count) v \(s.units.filter { !$0.attacker }.count), host \(s.start.hosts ?? []), machines \(s.night.engines.filter(\.attacker).count) v \(s.night.engines.filter { !$0.attacker }.count) (\(s.start.machines ?? [])), replacements \(s.night.pool) ready \(s.night.ready), late \(s.night.late.count), \(Siege.companySize) a company, men \(s.survivors(true)) v \(s.survivors(false)), difficulty \(g.difficulty), attacker seat \(g.side), berths \(b.count)")
      }
      let from = g.siege?.clock ?? 0
      plays = plays.filter { $0.at >= from - 1 }
      while let s = g.siege, s.winner == nil, s.clock < goal, CACurrentMediaTime() - begun < wall {
        if g.paused { g.paused = false }
        if let p = plays.first, s.clock >= p.at {
          plays.removeFirst()
          if p.words[0] == "wing" || p.words[0] == "engines" { await order(p.words) }
          else if p.words[0] == "look", p.words.count > 2 { hud.look(Double(p.words[1]) ?? 0, Double(p.words[2]) ?? 0, turning: true); await rest(1.5); shoot(500 + Int(s.clock / 10), "look") }
          else if p.words[0] == "real" { g.speed = 1; await rest(Double(p.words.count > 1 ? p.words[1] : "20") ?? 20) }
          else { let ok = await button(p.words.joined(separator: " ")); say("  \(clock()) PRESS \(p.words.joined(separator: " ")): \(ok)"); await rest(0.6); shoot(500 + Int(s.clock / 10), p.words.joined(separator: " ")) }
          continue
        }
        g.speed = pace
        await rest(0.05)
      }
      g.speed = 1
      if let s = g.siege, let won = s.winner {
        say("END at \(clock()): \(won ? "attackers" : "defenders") win, \(s.ending.map { "\($0)" } ?? "")")
        await rest(3); shoot(998, "end"); await rest(2); shoot(999, "end")
      } else {
        tell()
        shoot(200 + Int((g.siege?.clock ?? 0) / 60), "piece ends")
        g.keepNight(); g.keeper?.finish()
        say("PIECE ends at \(clock()) after \(Int(CACurrentMediaTime() - begun)) s, saved \(Game.keptFile.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)")
      }
      for s in Lab.watch.newStops() { say(String(format: "STOP at %.1f s for %.2f s", s.when - begun, s.length)) }
      await rest(0.5)
    }
  }
}
#endif

#if CARDS && BEASTS && FILM && JOINED && PRELUDE
import Cocoa
import SceneKit
@testable import vesper

@MainActor
enum Cards {
  static func run() {
    UserDefaults.standard.set(true, forKey: Nights.small)
    Lab.launch(hidden: true) { @MainActor g in
      let out = Stand.flag("out") ?? "Build/QA/cards/try", seat = Stand.flag("seat") ?? "attack", part = Stand.flag("part") ?? "each", wall = Stand.number("wall", 250), begun = CACurrentMediaTime()
      Orders.folder = out
      try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
      Grab.shared.hook(g.field)
      let h = Hands(g), hud = g.hud!
      var words = "", asked = -1
      @MainActor func clock() -> String { String(format: "%5.2f", (g.siege?.clock ?? 0) / 60) }
      @MainActor func listen() {
        hud.refresh()
        if hud.words != words { words = hud.words; if !words.isEmpty { say("  \(clock()) SAID '\(words)'") } }
        if let w = hud.command?.herald.shown, w.id != asked { asked = w.id; say("  \(clock()) ASKED '\(w.words)' [\(w.yes) / \(w.no)]"); shoot(300 + Int((g.siege?.clock ?? 0) / 10), "asked") }
      }
      @MainActor func rest(_ s: Double) async { let end = CACurrentMediaTime() + s; while CACurrentMediaTime() < end { await Lab.wait(0.03); listen() } }
      @MainActor func shoot(_ n: Int, _ t: String) { Orders.number = n; Orders.stamp = ""; Orders.shoot(g, "\(clock()) \(t)") }
      @MainActor func button(_ id: String, _ wait: Double = 6) async -> Bool {
        let end = CACurrentMediaTime() + wait
        hud.wake(); hud.refresh()
        while !hud.controls.contains(where: { $0.id == id && $0.enabled }), CACurrentMediaTime() < end { await rest(0.05); hud.wake() }
        guard let c = hud.controls.first(where: { $0.id == id && $0.enabled }) else { say("  FAULT no button \(id): \(hud.controls.map(\.id))"); return false }
        h.tap(CGPoint(x: c.rect.midX, y: c.rect.midY)); await rest(0.25)
        return true
      }
      @MainActor func intents() -> String {
        guard let s = g.siege else { return "-" }
        let a = g.side
        return s.night.wings.indices.filter { w in s.night.companies.contains { $0.wing == w && $0.attacker == a } }.map { w in "\(w) \(s.night.wings[w].intent.posture) \(Siege.name(s.night.wings[w].intent.aim))" }.joined(separator: "; ")
      }
      @MainActor func plan() -> String {
        guard let p = g.siege?.planState(g.side) else { return "none" }
        return "\(p.plan.kind) no \(p.plan.number) main \(p.plan.main.map(Siege.name) ?? "-") feint \(p.plan.feint.map(Siege.name) ?? "-") reserve \(p.plan.reserve.map(String.init) ?? "-") yields \(p.plan.yields.map(String.init) ?? "-") \(p.plan.pace), step \(p.step) \(p.mood), now '\(p.now)' next '\(p.next ?? "-")' ask \(p.ask.map { "\($0.kind)" } ?? "-")"
      }
      @MainActor func boxes() {
        let c = hud.controls
        for k in c where !hud.bounds.contains(k.rect) { say("  FAULT \(k.id) outside the window \(k.rect)") }
        for i in c.indices { for j in c.indices where j > i && c[i].rect.insetBy(dx: 2, dy: 2).intersects(c[j].rect.insetBy(dx: 2, dy: 2)) && !c[i].id.hasPrefix("plan ring") && !c[j].id.hasPrefix("plan ring") { say("  over each other: \(c[i].id) and \(c[j].id)") } }
      }
      @MainActor func purse() -> String { g.siege?.chest.map { String(format: "%.1f coins, %.1f a minute, last '%@'", $0.coins, $0.perMinute, $0.lastEvent ?? "-") } ?? "no chest" }
      @MainActor func wares() -> String { (g.siege?.offers() ?? []).map { "\($0.name) \($0.price)\($0.blocked.map { " (\($0))" } ?? " FREE")" }.joined(separator: ", ") }
      @MainActor func open() async -> Bool {
        if g.siege != nil, !g.menu, hud.controls.contains(where: { $0.id == "menu" }) { _ = await button("menu"); await rest(0.6) }
        guard await button("command", 25) else { return false }
        guard await button(seat, 10) else { return false }
        let end = CACurrentMediaTime() + 30
        while hud.plans == nil, CACurrentMediaTime() < end { await rest(0.1) }
        await rest(1.2)
        return hud.plans != nil
      }
      @MainActor func finish() {
        for s in Lab.watch.newStops() { say(String(format: "STOP at %.1f s for %.2f s", s.when - begun, s.length)) }
      }

      if part == "again" {
        let t = CACurrentMediaTime()
        _ = await button("continue", 25); await rest(2.5)
        say(String(format: "CONTINUE at %@ after %.1f s, side %@, paused %@, cards up %@", clock(), CACurrentMediaTime() - t, "\(g.side)", "\(g.paused)", "\(hud.plans != nil)"))
        say("  plan \(plan())\n  purse \(purse())\n  bought \(g.siege!.night.chest?.bought.map { "\($0.company)" } ?? [])\n  intents \(intents())")
        shoot(60, "continued")
        let c = g.siege!.clock; g.paused = false; await rest(4)
        say(String(format: "  the night goes on: %@, %.1f s", "\(g.siege!.clock > c)", g.siege!.clock - c))
        finish(); return
      }
      await rest(3)
      guard await open() else { say("FAULT the cards never came; council \(hud.controls.map(\.id))"); shoot(1, "no cards"); return }
      if part == "each" {
        let desk = hud.plans!
        say("CARDS \(seat): \(desk.offers.indices.map { desk.card($0).name }), pages \(desk.pages), suggested \(desk.suggested.map(String.init) ?? "-")")
        for i in desk.offers.indices { let c = desk.card(i); say("  \(i) '\(c.name)' / '\(c.line)' / '\(c.needs)'") }
        for p in 0..<desk.pages { hud.pointer = nil; await rest(0.8); boxes(); shoot(1 + p, "cards page \(p)"); await rest(0.8); if desk.pages > 1 { _ = await button("plan other"); await rest(0.6) } }
        let all = desk.offers.count, order = Array(1..<all) + [0]
        for i in order where CACurrentMediaTime() - begun < wall {
          if i != order.first { guard await open() else { say("FAULT card \(i): the cards never came again"); shoot(90 + i, "no cards"); break } }
          let d = hud.plans!, before = intents()
          for _ in 0..<(i / PlanDesk.many) { _ = await button("plan other"); await rest(0.5) }
          say("PICK \(i) '\(d.card(i).name)', battle at \(clock())")
          _ = await button("plan card \(i % PlanDesk.many)")
          await rest(1.6)
          if i != 0 {
            guard hud.plans?.at == i else { say("FAULT card \(i) did not open"); shoot(90 + i, "not open"); continue }
            boxes()
            say("  study '\(d.title)' / '\(d.line(taught: false))' choices \(d.choices.map { "\($0.label) \($0.options) at \($0.at)" }), buttons \(hud.controls.map(\.id))")
            shoot(10 + i, "study \(i)"); await rest(0.8)
            if i == 1 { _ = await button("plan no"); say("  All plans goes back \(hud.plans?.at == nil)"); await rest(0.4); _ = await button("plan card \(i % PlanDesk.many)"); await rest(1.2) }
            if let c = d.choices.first, c.options.count > 1 { let k = c.at == 0 ? 1 : 0; _ = await button("plan \(c.id) \(k)"); say("  '\(c.label) \(c.options[k])' taken \(d.choices.first?.at == k), title '\(d.title)', line '\(d.line(taught: true))'"); await rest(0.4); shoot(20 + i, "changed \(i)"); await rest(0.6) }
            _ = await button("plan yes"); await rest(0.4)
          }
          let gone = hud.plans == nil
          if !gone { say("FAULT card \(i): Begin does not begin"); shoot(90 + i, "refused"); await rest(1) }
          let a = g.prelude?.clock ?? -1, b = g.siege?.clock ?? -1
          await rest(2.5)
          say(String(format: "  begun %@, paused %@, lead-up %.1f to %.1f, battle %.1f to %.1f", "\(gone)", "\(g.paused)", a, g.prelude?.clock ?? -1, b, g.siege?.clock ?? -1))
          shoot(30 + i, "begun \(i)")
          g.speed = 8
          let end = CACurrentMediaTime() + 14
          while (g.siege?.clock ?? 0) < 40, CACurrentMediaTime() < end { await rest(0.1) }
          g.speed = 1
          say("  plan \(plan())\n  before \(before)\n  after  \(intents())\n  changed \(before != intents()) at \(clock())")
          await rest(0.3); shoot(40 + i, "after \(i)"); await rest(0.8)
        }
        finish(); return
      }

      let pick = Int(Stand.number("card", 1))
      for _ in 0..<(pick / PlanDesk.many) { _ = await button("plan other"); await rest(0.4) }
      _ = await button("plan card \(pick % PlanDesk.many)"); await rest(1)
      if pick != 0 { _ = await button("plan yes") }
      await rest(1); say("BEGUN \(hud.plans == nil), plan \(plan())")
      g.speed = 8
      while let p = g.prelude, p.stage != .battle, CACurrentMediaTime() - begun < 80 { await rest(0.1) }
      g.speed = 1; await rest(1)
      say("CHEST at \(clock()): \(purse()); \(wares())")
      let had = g.siege!.night.chest?.coins ?? -1
      _ = await button("chest"); await rest(0.7)
      say("  open \(hud.trading), rows \(hud.controls.filter { $0.id.hasPrefix("ware") }.map { "\($0.id) \($0.enabled)" })"); boxes()
      shoot(50, "chest open"); await rest(0.8)
      if let c = hud.controls.first(where: { $0.id == "ware 0" && !$0.enabled }) { h.tap(CGPoint(x: c.rect.midX, y: c.rect.midY)); await rest(0.3); say(String(format: "  dimmed row pressed: coins %.1f to %.1f, drawer still open %@, pointed %@", had, g.siege!.night.chest?.coins ?? -1, "\(hud.trading)", "\(hud.pointed != nil)")); if !hud.trading { _ = await button("chest") } }
      _ = await button("chest"); say("  closed \(!hud.trading)")
      if Stand.flag("until") != nil || true {
        let goal = Stand.number("until", 22) * 60
        g.speed = Stand.number("pace", 8)
        while let s = g.siege, s.winner == nil, s.clock < goal, CACurrentMediaTime() - begun < wall - 50, !s.offers().contains(where: { $0.blocked == nil }) { if g.paused { g.paused = false }; await rest(0.1) }
        g.speed = 1
        say("CHEST at \(clock()): \(purse()); \(wares())")
        if let w = g.siege?.offers().first(where: { $0.blocked == nil }) {
          _ = await button("chest"); await rest(0.7); shoot(51, "chest with goods"); await rest(0.8)
          let old = g.siege!.night.chest!.coins, n = g.siege!.night.chest!.bought.count
          _ = await button("ware \(w.id)"); shoot(52, "bought"); await rest(0.8)
          let t = g.siege!.night.chest!
          say(String(format: "BUY %@ for %d: coins %.1f to %.1f, one more under way %@, words '%@'", w.name, w.price, old, t.coins, "\(t.bought.count > n)", hud.words))
          if t.bought.count > n, let b = t.bought.last {
            let was = g.siege!.units[b.company].hp
            say(String(format: "  company %d, strength %.2f, fills %@, comes at %.1f min", b.company, was, "\(b.fills)", b.at / 60))
            shoot(53, "drawer after"); await rest(0.5); _ = await button("chest")
            if Stand.flag("save") == nil {
              g.speed = 8
              while let s = g.siege, s.winner == nil, s.clock < b.at + 40, CACurrentMediaTime() - begun < wall - 15 { if g.paused { g.paused = false }; await rest(0.1) }
              g.speed = 1
              let u = g.siege!.units[b.company]
              say(String(format: "ARRIVES at %@: strength %.2f to %.2f at (%.0f, %.0f), still under way %@", clock(), was, u.hp, u.x, u.z, "\(g.siege!.night.chest!.bought.contains { $0.company == b.company })"))
              hud.look(u.x, u.z, turning: true); await rest(1.5); shoot(54, "arrived"); await rest(0.5)
            }
          }
        } else { say("  nothing could be bought in time") }
      }
      g.keepNight(); g.keeper?.finish()
      say("SAVED at \(clock()): \(Game.keptFile.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)\n  plan \(plan())\n  purse \(purse())\n  bought \(g.siege!.night.chest?.bought.map { "\($0.company)" } ?? [])\n  intents \(intents())")
      finish()
    }
  }
}
#endif

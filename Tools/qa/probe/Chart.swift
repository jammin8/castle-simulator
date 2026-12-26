#if BEASTS && FILM && JOINED && PRELUDE
import Cocoa
import SceneKit
@testable import vesper

@MainActor
enum ChartProbe {
  static func run() {
    Lab.launch(hidden: true) { @MainActor g in
      Orders.folder = Stand.flag("out") ?? "Build/QA/chart"
      try? FileManager.default.createDirectory(atPath: Orders.folder, withIntermediateDirectories: true)
      Grab.shared.hook(g.field)
      let h = Hands(g), hud = g.hud!
      @MainActor func rest(_ s: Double) async { let end = CACurrentMediaTime() + s; while CACurrentMediaTime() < end { await Lab.wait(0.03); hud.refresh() } }
      @MainActor func button(_ id: String) async -> Bool {
        hud.pointer = CGPoint(x: hud.bounds.midX, y: hud.bounds.midY); hud.wake(); hud.refresh()
        guard let c = hud.controls.first(where: { $0.id == id }) else { return false }
        h.tap(CGPoint(x: c.rect.midX, y: c.rect.midY)); await rest(0.15)
        return true
      }
      @MainActor func camera(_ t: String) {
        let e = g.field.eye.simdWorldPosition, floor = groundHeight(e.x, e.z), p = g.field.pose
        say(String(format: "  %@: camera %.0f %.0f %.0f, %.1f m over the ground, looks at %.0f %.0f, far %.0f%@", t, e.x, e.y, e.z, e.y - floor, p.x, p.z, p.distance, e.y < floor + 0.5 ? " INSIDE THE GROUND" : ""))
      }
      @MainActor func survey() -> [Int: [CGPoint]] {
        var hits = [Int: [CGPoint]]()
        for y in stride(from: 8.0, to: Double(hud.bounds.height), by: 8) {
          for x in stride(from: 8.0, to: Double(hud.bounds.width), by: 8) {
            let p = CGPoint(x: x, y: y)
            if hud.controls.contains(where: { $0.rect.contains(p) }) { continue }
            if case .building(let i)? = hud.picked(p, past: true) { hits[i, default: []].append(p) }
          }
        }
        return hits
      }
      func names(_ hits: [Int: [CGPoint]]) -> String { Site.buildings.map { "\($0.name) \(hits[$0.id]?.count ?? 0)" }.joined(separator: ", ") }

      for side in [true, false] {
        let seat = side ? "attack" : "defend"
        Stand.night(g, attacking: side, seed: UInt64(Stand.number("seed", 7)), minute: Stand.number("minute", 7))
        g.watching = false
        hud.refresh(); await rest(1.5)
        guard let c = hud.command, let wing = c.wings.first(where: { !c.living($0.id).isEmpty }) else { say("CHART \(seat): nobody to lead"); continue }
        say("CHART \(seat), \(wing.name) has \(c.living(wing.id).count)")
        camera("before the Map")
        say("  Map button \(await button("map") ? "there" : "MISSING")"); await rest(1.6)
        camera("Map"); Orders.shoot(g, "\(seat): Map"); await rest(0.5)
        let flat = survey()
        say("  places that can be clicked on the Map, in points of an 8 by 8 grid: \(names(flat))")
        _ = await button("wing \(wing.id)")
        if let all = flat[2], !all.isEmpty {
          let p = all[all.count / 2]
          hud.pointer = p; hud.refresh(); h.tap(p); await rest(0.2)
          say("  Water mill on the Map: '\(hud.pointed?.offer.title ?? "-")' '\(hud.pointed?.offer.refusal ?? "")'")
          Orders.shoot(g, "\(seat): Water mill on the Map"); await rest(0.3)
          let n = c.wishes.map(\.id); h.tap(p); h.tap(p, 2); await rest(0.4)
          say("  double click sends \(c.wishes.filter { !n.contains($0.id) }.map { "\($0.kind) \($0.companies)" })")
          _ = await button("leave"); await rest(0.3)
        } else { say("  Water mill CANNOT be clicked on the Map") }
        let mid = CGPoint(x: hud.bounds.midX, y: hud.bounds.midY)
        for (n, x, y) in [("left", 500.0, 0.0), ("right", -1000, 0), ("up", 500, -300), ("down", 0, 600)] {
          h.drag(mid, CGPoint(x: mid.x + x / 2, y: mid.y + y / 2), between: { hud.refresh() }); await rest(0.7)
          camera("Map dragged \(n)"); Orders.shoot(g, "\(seat): Map dragged \(n)"); await rest(0.3)
        }
        c.clear()
        _ = await button("map"); await rest(1.4); camera("back from the Map"); Orders.shoot(g, "\(seat): back from the Map")
        let mill = Site.buildings[2].at
        hud.look(mill.x, mill.z, turning: true); await rest(1.5); camera("Look at the Water mill")
        say("  from the Look view: \(names(survey()))"); Orders.shoot(g, "\(seat): Look at the Water mill"); await rest(0.4)

        let men = c.living(wing.id)
        if let from = c.middle(men) {
          hud.look(from.x, from.z, turning: true); await rest(1.4)
          c.clear(); hud.refresh(); _ = await button("wing \(wing.id)")
          search: for v in stride(from: 0.3, through: 0.75, by: 0.05) {
            for u in stride(from: 0.2, through: 0.8, by: 0.05) {
              let q = CGPoint(x: hud.bounds.width * u, y: hud.bounds.height * v)
              if hud.controls.contains(where: { $0.rect.insetBy(dx: -8, dy: -8).contains(q) }) { continue }
              hud.pointer = q; hud.refresh()
              guard case .ground? = hud.picked(q, past: true) else { continue }
              h.tap(q); await rest(0.1)
              if hud.pointed?.offer.enabled == true { h.tap(q, 2); await rest(0.4); break search }
            }
          }
          say("  ordered \(wing.name): \(c.wishes.map { "\($0.kind)" }), buttons \(hud.controls.map(\.id).filter { ["back", "leave"].contains($0) })")
          Orders.shoot(g, "\(seat): wing ordered"); await rest(0.3)
          let left = await button("leave"); await rest(0.4)
          say("  Leave it: button \(left ? "there" : "MISSING"), orders after it \(c.wishes.map { "\($0.kind)" }), words '\(hud.words)'")
          Orders.shoot(g, "\(seat): Leave it"); await rest(0.3)
          c.clear(); hud.refresh(); _ = await button("wing \(wing.id)")
          let fell = await button("back"); await rest(0.4)
          say("  Fall back: button \(fell ? "there" : "MISSING"), able \(c.retreat), orders \(c.wishes.map { "\($0.kind)" }), words '\(hud.words)'")
          Orders.shoot(g, "\(seat): Fall back")
          let a = c.middle(men) ?? from; await rest(12); let b = c.middle(men) ?? a
          say(String(format: "  12 s later the wing has gone %.1f m, words '%@'", hypot(b.x - a.x, b.z - a.z), hud.words))
        }
        c.clear(); hud.refresh()
        if await button("engines") {
          let own = c.picture.engines.filter { $0.attacker == side && $0.health > 0 }
          say("  engines \(own.count): ready in \(own.map { String(format: "%.0f s", $0.ready - (g.siege?.clock ?? 0)) }), clock \(Int(g.siege?.clock ?? 0))")
          var sent = false
          for aim in [Picked.opening(1), .section(0, corner: false), .section(3, corner: false)] + hud.bodies.filter({ $0.attacker != side }).prefix(6).map({ Picked.company($0.id) }) {
            guard let to = hud.aimed(aim) else { continue }
            hud.look(to.x, to.z, turning: true); await rest(1.3)
            guard let at = hud.screen(to.x, to.y, to.z), hud.bounds.contains(at), !hud.controls.contains(where: { $0.rect.contains(at) }), hud.picked(at, past: true) == aim else { continue }
            hud.pointer = at; hud.refresh(); h.tap(at); await rest(0.2)
            guard let o = hud.pointed?.offer, o.enabled else { say("  engines at \(aim): '\(hud.pointed?.offer.refusal ?? "nothing")'"); continue }
            let ready = g.siege?.night.engines.map(\.ready) ?? [], t0 = g.siege?.clock ?? 0
            h.tap(at, 2); await rest(0.3); sent = true
            say("  engines at \(aim): '\(o.title)' '\(o.line)', orders \(c.wishes.map { "\($0.kind)" })"); Orders.shoot(g, "\(seat): engines ordered")
            let end = CACurrentMediaTime() + 75
            var when = -1.0
            while CACurrentMediaTime() < end, when < 0 { await rest(0.2); if let n = g.siege?.night.engines.map(\.ready), zip(n, ready).contains(where: { $0 > $1 + 1 }) { when = (g.siege?.clock ?? 0) - t0 } }
            say(when < 0 ? "  NO engine fired within 75 s, words '\(hud.words)'" : String(format: "  first shot after %.1f s, words '%@'", when, hud.words))
            Orders.shoot(g, "\(seat): engines answer"); break
          }
          if !sent { say("  no target for the engines could be ordered") }
        } else { say("  engines: no button") }
        await rest(0.5)
      }
    }
  }
}
#endif

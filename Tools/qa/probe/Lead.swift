#if BEASTS && FILM && JOINED && PRELUDE
import Cocoa
import SceneKit
@testable import vesper

@MainActor
enum Lead {
  static func numbers(_ v: Any, _ name: String = "", _ deep: Int = 0) -> [String: Double] {
    if let d = v as? Double { return [name: d] }
    if let f = v as? Float { return [name: Double(f)] }
    if let d = v as? SIMD3<Double> { return [name + ".x": d.x, name + ".y": d.y, name + ".z": d.z] }
    if let d = v as? SIMD2<Double> { return [name + ".x": d.x, name + ".y": d.y] }
    guard deep < 3 else { return [:] }
    var out = [String: Double]()
    for c in Mirror(reflecting: v).children { out.merge(numbers(c.value, name + "." + (c.label ?? "_"), deep + 1)) { a, _ in a } }
    return out
  }

  static func run() {
    Lab.launch(hidden: true) { @MainActor g in
      Watch.stop = 0.25
      Orders.folder = Stand.flag("out") ?? "Build/QA/lead"
      try? FileManager.default.createDirectory(atPath: Orders.folder, withIntermediateDirectories: true)
      Grab.shared.hook(g.field)
      let h = Hands(g), hud = g.hud!, seat = Stand.flag("defend") == nil ? "attack" : "defend", way = Stand.flag("way") ?? "order"
      let zero = CACurrentMediaTime()
      func at() -> String { String(format: "%6.2f s", CACurrentMediaTime() - zero) }
      var last = "", lead = 0.0, pose = g.field.pose, eye = SIMD3<Float>.zero, spots = [Int: SIMD2<Double>](), worstEye = (0.0, 0.0), worstMan = (0.0, 0.0, -1), frame = g.frames, heard = [String: Int]()
      var stage = "", fresh = true
      @MainActor func look() {
        hud.refresh()
        if hud.words != last {
          last = hud.words
          if !last.isEmpty { heard[last, default: 0] += 1; say("  \(at()) battle \(String(format: "%.1f", g.siege?.clock ?? -1)) WORDS '\(last)'") }
        }
        let now = g.prelude.map { "\($0.stage)" } ?? "none"
        if now != stage { say("  \(at()) stage \(stage) -> \(now), battle clock \(g.siege?.clock ?? -1), paused \(g.paused)"); stage = now }
        guard g.frames != frame else { return }
        frame = g.frames
        Orders.stamp = String(format: " | delivered at lead %.1f, clock %.0f", g.prelude?.clock ?? -1.0, g.siege?.clock ?? -1.0)
        let e = g.field.eye.simdWorldPosition, p = g.field.pose
        if !fresh {
          let step = Double(simd_distance(e, eye))
          if step > worstEye.0 { worstEye = (step, g.prelude?.clock ?? -1) }
          if step > 1.5 { say(String(format: "  %@ camera steps %.1f m in one look, lead %.1f s, distance %.0f to %.0f", at(), step, g.prelude?.clock ?? -1, pose.distance, p.distance)) }
        }
        eye = e; pose = p
        var next = [Int: SIMD2<Double>]()
        for f in g.field.stage?.figures ?? [] where f.shown { next[f.id] = SIMD2(f.x, f.z) }
        if !fresh { for (id, q) in next { if let o = spots[id] { let d = simd_distance(o, q); if d > worstMan.0 { worstMan = (d, g.prelude?.clock ?? -1, id) }; if d > 2 { say("  \(at()) company \(id) jumps from \(o) to \(q), battle \(g.siege?.clock ?? -1), lead \(g.prelude?.clock ?? -1)") } } } }
        spots = next; fresh = false; lead = g.prelude?.clock ?? lead
      }
      @MainActor func rest(_ s: Double) async { let end = CACurrentMediaTime() + s; while CACurrentMediaTime() < end { await Lab.wait(0.012); look() } }
      @MainActor func button(_ id: String) async -> Bool {
        hud.pointer = CGPoint(x: hud.bounds.midX, y: hud.bounds.midY); hud.wake(); hud.refresh()
        guard let c = hud.controls.first(where: { $0.id == id }) else { say("  \(at()) NO button \(id); there are \(hud.controls.map(\.id))"); return false }
        h.tap(CGPoint(x: c.rect.midX, y: c.rect.midY)); await rest(0.1)
        return true
      }
      func state(_ t: String) {
        let p = g.field.pose
        say(String(format: "  %@ %@: stage %@ lead %.1f of %.1f, paused %@, menu %@, camera %.1f %.1f far %.0f pitch %.2f, wishes %d", at(), t, stage, g.prelude?.clock ?? -1, g.prelude?.duration ?? -1, "\(g.paused)", "\(g.menu)", p.x, p.z, p.distance, p.pitch, hud.command?.wishes.count ?? -1))
      }

      say("LEAD \(seat) \(way)")
      for _ in 0..<200 where !hud.controls.contains(where: { $0.id == "command" }) { await rest(0.05) }
      _ = await button("command"); await rest(0.4)
      _ = await button(seat); await rest(1.2)
      state("planning"); say("  controls \(hud.controls.map(\.id))")
      Orders.shoot(g, "\(seat): planning")
      _ = await button("council other"); await rest(0.6)
      Orders.shoot(g, "\(seat): another way")
      _ = await button("menu"); await rest(0.4); state("menu from planning"); say("  controls \(hud.controls.map(\.id))"); Orders.shoot(g, "\(seat): menu from planning")
      if !(await button("continue")) { _ = await button("back") }
      await rest(0.5); state("back from menu"); say("  controls \(hud.controls.map(\.id))")
      if hud.controls.contains(where: { $0.id == "council begin" }) { h.press(36, "\r") } else { say("  the plan is gone after the menu") }
      let begun = CACurrentMediaTime(); await rest(0.6)
      state("begun by Return")
      worstEye = (0, 0); worstMan = (0, 0, -1)

      if way == "full" {
        for s in [1.0, 2, 3, 4, 5, 6, 8, 10, 12, 14, 16, 18, 22, 26, 30, 36, 44] { while (g.prelude?.clock ?? 1e9) < s { await rest(0.2) }; state("lead"); Orders.shoot(g, "\(seat): lead \(Int(s)) s") }
        while let p = g.prelude, p.stage != .battle, CACurrentMediaTime() - begun < 150 { await rest(0.1) }
        say(String(format: "  lead ran %.1f s; largest camera step %.2f m at %.1f, largest company step %.2f m (%d) at %.1f", CACurrentMediaTime() - begun, worstEye.0, worstEye.1, worstMan.0, worstMan.2, worstMan.1))
        await rest(1); Orders.shoot(g, "\(seat): battle begins"); state("battle")
        say("  arrivals \(g.siege?.start.arrivals.map { "\($0.key):\(Int($0.value.at))" }.sorted() ?? [])")
        g.speed = 6
        let until = min(600, (g.siege?.start.arrivals.values.map(\.at).max() ?? 300) + 20)
        var turns = 0
        while (g.siege?.clock ?? 1e9) < until, turns < 2400 { turns += 1; if g.paused { g.paused = false }; await rest(0.1) }
        say(String(format: "  battle clock reached %.0f of %.0f", g.siege?.clock ?? -1, until))
        state("after the arrivals")
      } else {
        while (g.prelude?.clock ?? 1e9) < 6 { await rest(0.1) }
        state("lead 6 s"); Orders.shoot(g, "\(seat): lead 6 s")
        h.press(49, " "); await rest(0.3); let a = g.prelude?.clock ?? -1; await rest(1); state("Space"); say(String(format: "  while paused the lead moved %.2f s", (g.prelude?.clock ?? -1) - a)); h.press(49, " "); await rest(0.4); state("Space again")
        let was = g.field.pose; h.key(13, "w"); await rest(0.8); h.key(13, "w", down: false); await rest(0.5)
        say(String(format: "  W held 0.8 s moved the camera %.1f m; stage %@", hypot(g.field.pose.x - was.x, g.field.pose.z - was.z), stage))
        let kept = g.field.pose; await rest(1.5); say(String(format: "  1.5 s later the lead camera took it back by %.1f m", hypot(g.field.pose.x - kept.x, g.field.pose.z - kept.z)))
        _ = await button("menu"); state("menu in the lead"); Orders.shoot(g, "\(seat): menu in the lead"); let b = g.prelude?.clock ?? -1; await rest(1); say(String(format: "  behind the menu the lead moved %.2f s", (g.prelude?.clock ?? -1) - b))
        if !(await button("continue")) { say("  no way back from the menu") }
        await rest(0.5); if g.paused { h.press(49, " ") }; await rest(0.5); state("back in the lead")
        let c = hud.command!
        say("  men by wing \(c.wings.map { "\($0.id) \($0.name): \(c.living($0.id).count), coming \(c.coming($0.id)?.at ?? -1)" })")
        say("  controls \(hud.controls.map(\.id))")
        guard let place = c.wings.firstIndex(where: { !c.living($0.id).isEmpty }) ?? c.wings.indices.first else { say("  no wings"); return }
        let wing = c.wings[place], codes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28]
        h.press(codes[place % codes.count], "\(place + 1)"); await rest(0.2); say("  digit key chose \(c.chosen.sorted())")
        c.clear(); hud.refresh(); _ = await button("wing \(wing.id)"); say("  button chose \(c.chosen.sorted())")
        let men = c.living(wing.id)
        if men.isEmpty {
          Orders.shoot(g, "\(seat): a wing still on its way is chosen")
          say("  the wing has no men yet; words '\(hud.words)', chosen empty \(c.empty); going on with the engines")
          c.clear(); hud.refresh(); _ = await button("engines"); say("  engines chosen \(c.engines), engines \(c.picture.engines.count)")
        }
        var spot: CGPoint?
        search: for v in stride(from: 0.35, through: 0.75, by: 0.05) {
          for u in stride(from: 0.2, through: 0.8, by: 0.05) {
            let q = CGPoint(x: hud.bounds.width * u, y: hud.bounds.height * (1 - v))
            guard !hud.controls.contains(where: { $0.rect.insetBy(dx: -8, dy: -8).contains(q) }) else { continue }
            hud.pointer = q; hud.refresh()
            guard case .ground? = hud.picked(q, past: true) else { continue }
            h.tap(q); await rest(0.05)
            if hud.pointed?.offer.enabled == true { spot = q; break search }
          }
        }
        guard let p = spot else { say("  no free ground in view"); return }
        let before = c.wishes.map { "\($0.id) \($0.companies) \($0.kind)" }, sky = numbers(g.field.sky.state), old = g.siege, clock = CACurrentMediaTime(), ticks = Lab.steps.count
        let from = Dictionary(uniqueKeysWithValues: (g.field.stage?.figures ?? []).filter(\.shown).map { ($0.id, SIMD2($0.x, $0.z)) })
        h.tap(p); await rest(0.12)
        say("  first click offers '\(hud.pointed?.offer.title ?? "nothing")' '\(hud.pointed?.offer.refusal ?? "")'")
        if let file = Stand.flag("sample") {
          let tool = Process()
          tool.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
          tool.arguments = ["\(getpid())", "4", "10", "-file", file]
          tool.standardOutput = FileHandle.nullDevice
          tool.standardError = FileHandle.nullDevice
          try? tool.run()
          await rest(0.8)
        }
        let press = CACurrentMediaTime(); h.tap(p, 2)
        while let q = g.prelude, q.stage != .battle, CACurrentMediaTime() - press < 5 { await Lab.wait(0.004); look() }
        let begins = CACurrentMediaTime() - press
        while (g.siege?.clock ?? 0) <= 0.05, CACurrentMediaTime() - press < 6 { await Lab.wait(0.004); look() }
        say(String(format: "  double click: lead over after %.2f s, battle clock runs after %.2f s, new battle %@, longest step of the game %.0f ms", begins, CACurrentMediaTime() - press, "\(old !== g.siege)", Lab.steps.dropFirst(ticks).max() ?? -1))
        let after = numbers(g.field.sky.state), moved = after.compactMap { k, v in sky[k].map { (k, v - $0, $0) } }.filter { abs($0.1) > 0.02 * max(1, abs($0.2)) }
        say("  weather values that changed over 2 %: \(moved.map { String(format: "%@ %.3f by %.3f", $0.0, $0.2, $0.1) })")
        let far = (g.field.stage?.figures ?? []).filter(\.shown).compactMap { f in from[f.id].map { (f.id, simd_distance($0, SIMD2(f.x, f.z))) } }.max { $0.1 < $1.1 }
        say("  farthest moved company over the change: \(far.map { "\($0.0) by \(String(format: "%.1f", $0.1)) m" } ?? "-")")
        Orders.shoot(g, "\(seat): after the order")
        state("after the order"); say("  orders now \(c.wishes.map { "\($0.id) \($0.companies) \($0.kind)" }), before \(before); own companies \(men)")
        await rest(2)
        h.press(6, "z", .command); await rest(0.4)
        say("  Command-Z: orders now \(c.wishes.map { "\($0.id) \($0.companies) \($0.kind)" })"); state("after undo"); Orders.shoot(g, "\(seat): after undo")
        var other = p
        for dx in [120.0, -120, 200, -200] {
          let q = CGPoint(x: p.x + dx, y: p.y + 25)
          if hud.controls.contains(where: { $0.rect.contains(q) }) { continue }
          c.clear(); hud.refresh(); _ = await button("wing \(c.wings.last!.id)")
          h.tap(q); await rest(0.1)
          if hud.pointed?.offer.enabled == true { other = q; break }
        }
        h.tap(other, 2); await rest(0.6); let n = c.wishes.map { "\($0.id) \($0.companies) \($0.kind)" }
        say("  later order to another wing, another place \(other != p)")
        h.press(6, "z", .command); await rest(0.4); say("  a later order \(n), undone: \(c.wishes.map { "\($0.id) \($0.companies) \($0.kind)" })")
        await rest(12); state("12 s on")
      }
      for s in Lab.watch.newStops() {
        say(String(format: "STOP at %.2f s for %.2f s", s.when - zero, s.length))
        say("  main: \(Watch.told(s.main).prefix(500))")
        say(Watch.summed(s.looks))
      }
      say("WORDS heard twice: \(heard.filter { $0.value > 1 })")
      say("WORDS all: \(heard.count)")
    }
  }
}
#endif

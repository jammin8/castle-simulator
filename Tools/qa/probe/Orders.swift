#if BEASTS && FILM && JOINED
import Cocoa
import SceneKit
@testable import vesper

@MainActor
enum Orders {
  static var folder = ""
  static var number = 0
  nonisolated(unsafe) static var stamp = ""

  static func paper(_ g: Game) -> [UInt8] {
    let w = Int(g.hud.bounds.width), h = Int(g.hud.bounds.height)
    var raw = [UInt8](repeating: 0, count: w * h * 4)
    raw.withUnsafeMutableBytes { b in
      guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
      CATransaction.flush()
      g.hud.layer?.render(in: c)
    }
    return raw
  }

  static func differ(_ a: [UInt8], _ b: [UInt8]) -> Int {
    guard a.count == b.count else { return -1 }
    var n = 0
    for i in stride(from: 0, to: a.count, by: 4) {
      var d = 0
      for k in i..<(i + 4) { d += abs(Int(a[k]) - Int(b[k])) }
      if d > 40 { n += 1 }
    }
    return n
  }

  static func shoot(_ g: Game, _ text: String) {
    let w = Int(g.hud.bounds.width), h = Int(g.hud.bounds.height), ink = paper(g), path = String(format: "%@/%03d.jpg", folder, number)
    number += 1
    Grab.shared.ask { picture, _ in
      guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
      c.interpolationQuality = .high
      let all = CGRect(x: 0, y: 0, width: w, height: h)
      c.draw(picture, in: all)
      if let data = CGDataProvider(data: Data(ink) as CFData), let over = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) { c.draw(over, in: all) }
      if let made = c.makeImage() { Grab.write(made, text + stamp, path) }
    }
  }

  static func run() {
    Lab.launch(hidden: true) { @MainActor g in
      folder = Stand.flag("out") ?? "Build/QA/orders"
      try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      Grab.shared.hook(g.field)
      let h = Hands(g), hud = g.hud!, minute = Stand.number("minute", 5)
      var silent = [String]()

      @MainActor func rest(_ s: Double) async { let end = CACurrentMediaTime() + s; while CACurrentMediaTime() < end { await Lab.wait(0.03); hud.refresh() } }
      @MainActor func button(_ id: String) async -> Bool {
        hud.pointer = CGPoint(x: hud.bounds.midX, y: hud.bounds.midY)
        hud.wake(); hud.refresh()
        guard let c = hud.controls.first(where: { $0.id == id }) else { return false }
        h.tap(CGPoint(x: c.rect.midX, y: c.rect.midY))
        await rest(0.15)
        return true
      }
      @MainActor func places(_ side: Bool) -> [(String, Picked, Site.Spot)] {
        var all: [(String, Picked, Site.Spot)] = []
        func ground(_ n: String, _ x: Double, _ z: Double) { all.append((n, .ground(Site.Spot(x, z), y: Double(groundHeight(Float(x), Float(z)))), Site.Spot(x, z))) }
        ground("open field", -18, 34)
        ground("the ward inside the walls", 0, -22)
        ground("the high pasture", -78, -88)
        for i in [1, 4, 8] { all.append(("gate \(Site.gates[i].name)", .opening(i), Site.gates[i].at)) }
        for i in [0, 3] where Siege.sections.indices.contains(i) { all.append(("wall section \(i)", .section(i, corner: false), Siege.sections[i].at)) }
        for i in [0, 2, 6] { all.append(("house \(Site.buildings[i].name)", .building(i), Site.buildings[i].at)) }
        if let foe = hud.bodies.first(where: { $0.attacker != side }) { all.append(("an enemy company", .company(foe.id), Site.Spot(foe.x, foe.z))) }
        return all
      }

      for side in [true, false] {
        let seat = side ? "Attack" : "Defend"
        Stand.night(g, attacking: side, seed: UInt64(Stand.number("seed", 7)), minute: minute)
        g.watching = false
        hud.refresh()
        await rest(1.5)
        var groups = [String]()
        for w in hud.command?.wings ?? [] { groups.append("\(w.name) \(hud.command?.living(w.id).count ?? 0)") }
        say("ORDERS \(seat), minute \(minute): wings", groups.joined(separator: ", "))
        for who in [0, 1, 9] {
          if who < 9, let c = hud.command, c.wings.indices.contains(who), c.living(c.wings[who].id).isEmpty { say("  \(seat): \(c.wings[who].name) has nobody on the field yet, not tried"); continue }
          for (name, wanted, spot) in places(side) {
            guard let c = hud.command, g.siege?.winner == nil else { break }
            hud.look(spot.x, spot.z, turning: true)
            await rest(1.3)
            c.clear(); hud.refresh()
            let wing = c.wings.indices.contains(who) ? c.wings[who].id : -1
            guard await button(who == 9 ? "engines" : "wing \(wing)") else { say("  \(seat) no button for \(who == 9 ? "engines" : "wing \(who)")"); continue }
            let label = "\(seat), \(who == 9 ? "engines" : c.name(wing)) to \(name)"
            guard let aim = hud.aimed(wanted), let at = hud.screen(aim.x, aim.y, aim.z) else { say("  \(label): not on the screen"); continue }
            var spots = [at]
            for r: Double in [14.0, 30.0, 50.0] {
              for a in 0..<8 {
                let turn: Double = Double(a) * (Double.pi / 4)
                let px: Double = Double(at.x) + r * cos(turn)
                let py: Double = Double(at.y) + r * sin(turn)
                spots.append(CGPoint(x: px, y: py))
              }
            }
            let inner: CGRect = hud.bounds.insetBy(dx: 20, dy: 20)
            let taken: [CGRect] = hud.controls.map { $0.rect.insetBy(dx: -4, dy: -4) }
            let free: [CGPoint] = spots.filter { (p: CGPoint) -> Bool in
              if !inner.contains(p) { return false }
              return !taken.contains { (box: CGRect) -> Bool in box.contains(p) }
            }
            guard let p = free.first(where: { q in
              guard let t = hud.picked(q, past: true) else { return false }
              if case .ground = wanted { if case .ground = t { return true }; return false }
              return t == wanted
            }) else {
              var top = "nothing"
              if let q = free.first, let t = hud.picked(q, past: true) { top = "\(t)" }
              say("  \(label): cannot be pointed at from the view that Look gives (\(free.count) free points, top one gives \(top))")
              silent.append("\(label): cannot be pointed at")
              continue
            }
            hud.pointer = p; hud.refresh()
            let before = paper(g), wishes = c.wishes.map(\.id)
            h.tap(p)
            await rest(0.2)
            let shown = differ(before, paper(g)), offer = hud.pointed?.offer
            if shown < 150 { silent.append("\(label): one click shows nothing (\(shown) points changed)") }
            shoot(g, "\(label): click")
            await rest(0.35)
            guard let offer else { say("  \(label): click offers nothing, \(shown) points of the interface changed, companies chosen \(c.chosen.count), watching \(g.watching), menu \(hud.controls.contains { $0.id == "back" }), window visible \(g.window.isVisible)"); silent.append("\(label): click offers nothing"); continue }
            guard offer.enabled else { say("  \(label): refused in words '\(offer.title): \(offer.refusal ?? "")', \(shown) points changed"); continue }
            let asked = paper(g), men = who == 9 ? [] : c.living(wing), clock = g.elapsed
            let everyone: () -> [Crowd.Soldier] = { g.crowd.map { Array($0.soldiers) } ?? [] }
            let mine: [Crowd.Soldier] = everyone().filter { men.contains(Int($0.company)) }
            let start = Dictionary(mine.map { ($0.id, SIMD2($0.x, $0.z)) }, uniquingKeysWith: { a, _ in a })
            let shots = g.siege?.night.engines.map(\.ready) ?? []
            h.tap(p); h.tap(p, 2)
            await rest(0.25)
            let sent = c.wishes.contains { !wishes.contains($0.id) }, answer = differ(asked, paper(g))
            shoot(g, "\(label): sent")
            var step = -1.0, word = "", loaded = false, wordAt = -1.0
            let t = CACurrentMediaTime()
            while CACurrentMediaTime() - t < 6, CACurrentMediaTime() - t < 1.5 || (who == 9 ? !loaded : step < 0) {
              await rest(0.1)
              if step < 0, !start.isEmpty {
                var moved = 0
                for m in everyone() {
                  if let from = start[m.id], simd_distance(from, SIMD2(m.x, m.z)) > 0.4 { moved += 1 }
                }
                if moved * 4 >= start.count { step = g.elapsed - clock }
              }
              if word.isEmpty, !hud.words.isEmpty { word = hud.words; wordAt = g.elapsed - clock }
              if who == 9, let now = g.siege?.night.engines.map(\.ready), now != shots { loaded = true }
            }
            hud.wake(); hud.refresh()
            let mark = c.wishes.last { !wishes.contains($0.id) }, still = mark.map { w in hud.lift(w.aim.x, w.aim.z, 0.3).map(hud.bounds.contains) ?? false } ?? false
            shoot(g, "\(label): 6 s later")
            await rest(0.4)
            let first = step < 0 ? (who == 9 ? "-" : "NOT in 6 s") : String(format: "%.1f s", step)
            let told = word.isEmpty ? "nothing" : String(format: "'%@' after %.1f s", word, wordAt)
            let guns = who == 9 ? (loaded ? ", an engine fired or loads" : ", NO engine reacted") : ""
            say("  \(label): '\(offer.title)' '\(offer.line)' | sent \(sent ? "yes" : "NO"), \(answer) points changed at once | first step after \(first) | said \(told)")
            say("    order still standing \(mark == nil ? "no" : "yes"), its place in view \(still ? "yes" : "no")\(guns)")
            if !sent { silent.append("\(label): a double-click sends nothing") } else if answer < 150 { silent.append("\(label): sending shows nothing (\(answer) points)") }
            if sent, who != 9, step < 0, word.isEmpty { silent.append("\(label): nobody moves within 6 s and nobody says why") }
            if sent, who == 9, !loaded { silent.append("\(label): no engine reacts within 6 s") }
          }
        }
        for (id, name) in [("back", "Fall back"), ("leave", "Leave it to")] {
          guard let c = hud.command, let w = c.wings.first?.id else { break }
          c.clear(); hud.refresh()
          _ = await button("wing \(w)")
          let before = paper(g)
          let there = await button(id)
          let n = differ(before, paper(g))
          say("  \(seat), \(name): button \(there ? "there" : "MISSING"), \(n) points changed, wishes \(c.wishes.count), words '\(hud.words)'")
          shoot(g, "\(seat), \(name)")
          if there, n < 150 { silent.append("\(seat), \(name): shows nothing") }
          await rest(2)
        }
        if let c = hud.command {
          let before = paper(g), n = c.wishes.count
          h.press(6, "z", .command)
          await rest(0.3)
          say("  \(seat), Command-Z: wishes \(n) to \(c.wishes.count), \(differ(before, paper(g))) points changed, words '\(hud.words)'")
        }
        for id in ["pause", "pause", "faster", "faster", "calm", "calm", "map", "map"] {
          let before = paper(g), there = await button(id), n = differ(before, paper(g))
          say("  \(seat), button \(id): \(there ? "there" : "MISSING"), \(n) points changed")
          if there, n < 60 { silent.append("\(seat), button \(id): shows nothing") }
          await rest(id == "map" || id == "calm" ? 1.4 : 0.5)
        }
        g.paused = false
        g.speed = 1
      }
      say("ORDERS WITHOUT A VISIBLE ANSWER: \(silent.count)")
      for s in silent { say("  \(s)") }
    }
  }
}
#endif

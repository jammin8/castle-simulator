import Cocoa
import SceneKit
@testable import vesper

func hypot(_ a: Double, _ b: Double, _ c: Double) -> Double { (a * a + b * b + c * c).squareRoot() }

enum MotionProbe {
  static let slots: [(Double, Double)] = (0..<80).map { i in
    let row = i / 10, column = i % 10
    return ((Double(column) - 4.5) * 0.55 + (row % 2 == 0 ? -0.07 : 0.07), Double(row) * 0.58 - 1.95)
  }

  static func away(_ p: Site.Spot, _ a: Site.Spot, _ b: Site.Spot) -> Double { Site.distance(p, a, b) }

  static func insideWall(_ x: Double, _ z: Double, _ s: Stage) -> Int? {
    let p = Site.Spot(x, z)
    for w in Site.walls where away(p, w.from, w.to) < w.thickness * 0.5 - 0.3 {
      if Site.gates.contains(where: { $0.ring == w.ring && $0.side == w.side && hypot($0.at.x - x, $0.at.z - z) < $0.width / 2 + 0.4 }) { continue }
      if Siege.sections.contains(where: { $0.wall == w.id && s.sections[$0.id] <= 0 && hypot($0.at.x - x, $0.at.z - z) < 5 }) { continue }
      return w.id
    }
    return nil
  }

  static func insideHouse(_ x: Double, _ z: Double) -> Int? {
    for b in Site.buildings {
      let dx = x - b.at.x, dz = z - b.at.z
      let u = dx * cos(b.heading) - dz * sin(b.heading), v = dx * sin(b.heading) + dz * cos(b.heading)
      if abs(u) < b.width / 2 - 0.3, abs(v) < b.depth / 2 - 0.3 { return b.id }
    }
    return nil
  }

  static func run() {
    let g = Stand.headless()
    let seed = UInt64(Stand.number("seed", 7)), minutes = Stand.number("minutes", 60), from = Stand.number("minute", 0)
    let speed = Stand.number("speed", 1), dt = Stand.number("dt", 1.0 / 60)
    Stand.night(g, seed: seed, minute: from)
    g.speed = speed
    say("MOTION seed \(seed) from minute \(from) for \(minutes) at \(speed)x, frame \(dt)")
    let nodes = Tracker("company nodes, sim time"), screen = Tracker("company nodes, screen time"), eyes = Tracker("stage figures")
    var wallHits: [Int: Int] = [:], houseHits: [Int: Int] = [:], overlaps = 0, foeOverlaps = 0, checks = 0, bodies = 0
    var sunk: [Double] = [], offDeck = 0, deckBodies = 0
    var still: [Int: (at: Double, x: Double, z: Double)] = [:], stuck: [Int: (Double, String, Double, Double)] = [:]
    var shows = [Int: Bool](), pops: [(Double, Int, Bool, Double, Double, String)] = []
    var clock = g.elapsed, wall = 0.0, nextCheck = clock
    var slides: [Double] = []
    var hops: [(Double, Int, Double, Double, Double, Double, Double, Double)] = [], held: [Int: SIMD3<Double>] = [:]
    let end = clock + minutes * 60
    let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    var frames = 0
    while g.elapsed < end, g.siege?.winner == nil {
      g.conduct(dt)
      frames += 1
      wall += dt
      let now = g.elapsed, step = now - clock
      clock = now
      guard step > 1e-9, let s = g.field.stage else { continue }
      for f in s.figures {
        let n = g.field.troops[f.id]
        let was = shows[f.id] ?? f.shown
        if was != f.shown {
          let why = f.hp <= 0 ? "dead" : f.gone ? "gone" : f.inside != nil ? "inside" : !f.known ? "unknown" : "back"
          pops.append((now, f.id, f.shown, f.x, f.z, why))
        }
        shows[f.id] = f.shown
        guard f.shown else {
          nodes.forget(f.id)
          screen.forget(f.id)
          eyes.forget(f.id)
          still[f.id] = nil
          held[f.id] = nil
          continue
        }
        let p = SIMD3(Double(n.position.x), Double(n.position.y), Double(n.position.z)), h = Double(n.eulerAngles.y)
        if let o = held[f.id], hypot(o.x - p.x, o.z - p.z) > 1.5 || abs(o.y - p.y) > 1.5 { hops.append((now, f.id, o.x, o.y, o.z, p.x, p.y, p.z)) }
        held[f.id] = p
        nodes.feed(f.id, p, heading: h, t: now, dt: step)
        screen.feed(f.id, p, heading: h, t: wall, dt: dt)
        eyes.feed(f.id, SIMD3(f.x, f.y, f.z), heading: f.heading, t: now, dt: step)
        if f.speed > 0.05 { slides.append(f.speed) }
        let anchor = still[f.id]
        if anchor == nil || hypot(anchor!.x - f.x, anchor!.z - f.z) > 1 { still[f.id] = (now, f.x, f.z) }
        else if [.march, .storm, .flee].contains(f.job), !f.fighting, now - anchor!.at > 90 {
          let length = now - anchor!.at
          if length > stuck[f.id]?.0 ?? 0 { stuck[f.id] = (length, "\(f.job)", f.x, f.z) }
        }
      }
      guard now >= nextCheck else { continue }
      nextCheck = now + 1
      checks += 1
      let shown = s.figures.filter(\.shown)
      for (i, f) in shown.enumerated() {
        let n = g.field.troops[f.id], yaw = Double(n.eulerAngles.y)
        for (k, slot) in slots.enumerated() where k < f.strength {
          let x = f.x + slot.0 * cos(yaw) + slot.1 * sin(yaw), z = f.z - slot.0 * sin(yaw) + slot.1 * cos(yaw)
          bodies += 1
          if let w = f.onWall {
            deckBodies += 1
            if away(Site.Spot(x, z), Site.walls[w].from, Site.walls[w].to) > Site.walls[w].thickness / 2 + 0.2 { offDeck += 1 }
          } else {
            if let w = insideWall(x, z, s) { wallHits[w, default: 0] += 1 }
            if let b = insideHouse(x, z) { houseHits[b, default: 0] += 1 }
            if k % 8 == 0 { sunk.append(f.y - Double(groundHeight(Float(x), Float(z)))) }
          }
        }
        for o in shown[(i + 1)...] where o.onWall == f.onWall && hypot(o.x - f.x, o.z - f.z) < 2.5 {
          if o.attacker == f.attacker { overlaps += 1 } else { foeOverlaps += 1 }
        }
      }
    }
    let spent = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu) / 1e6
    say(String(format: "ended at %.0f s, winner %@, %d frames, %.3f ms a frame in conduct", g.elapsed, String(describing: g.siege?.winner), frames, spent / Double(max(1, frames))))
    nodes.report()
    screen.report()
    eyes.report()
    let n = Double(max(1, bodies))
    say(String(format: "SOLDIERS checked %d (every second)", bodies))
    for (w, c) in wallHits.sorted(by: { $0.value > $1.value }) { say(String(format: "  in wall %d (%@ %@): %d (%.2f%%)", w, Site.walls[w].ring.rawValue, Site.walls[w].side.rawValue, c, 100 * Double(c) / n)) }
    for (b, c) in houseHits.sorted(by: { $0.value > $1.value }) { say("  in building \(Site.buildings[b].name): \(c)") }
    say(String(format: "  on a wall: %d, of them standing in the air beside it %d (%.0f%%)", deckBodies, offDeck, 100 * Double(offDeck) / Double(max(1, deckBodies))))
    let up = sunk.filter { $0 > 0.15 }.count, down = sunk.filter { $0 < -0.15 }.count
    say(String(format: "  feet above ground by over 15 cm: %.1f%%, below: %.1f%%, p95 gap %.2f m, worst %.2f / %.2f", 100 * Double(up) / Double(max(1, sunk.count)), 100 * Double(down) / Double(max(1, sunk.count)), pct(sunk.map(abs), 0.95), sunk.max() ?? 0, sunk.min() ?? 0))
    say(String(format: "  company blocks inside each other: %d friend pairs, %d enemy pairs, in %d checks", overlaps, foeOverlaps, checks))
    say("STUCK (told to move, 1 m or less for over 90 s): \(stuck.count)")
    for (id, v) in stuck.sorted(by: { $0.value.0 > $1.value.0 }) { say(String(format: "  company %d %@ for %.0f s at (%.1f, %.1f)", id, v.1, v.0, v.2, v.3)) }
    say("POPS (whole company appears or vanishes in one frame): \(pops.count)")
    for p in pops.prefix(60) { say(String(format: "  t=%.1f company %d %@ (%@) at (%.1f, %.1f)", p.0, p.1, p.2 ? "appears" : "vanishes", p.5, p.3, p.4)) }
    say("HOPS (company moves over 1.5 m in one picture): \(hops.count)")
    for h in hops.sorted(by: { hypot($0.2 - $0.5, $0.3 - $0.6, $0.4 - $0.7) > hypot($1.2 - $1.5, $1.3 - $1.6, $1.4 - $1.7) }).prefix(14) {
      say(String(format: "  t=%.1f company %d (%.1f %.1f %.1f) to (%.1f %.1f %.1f)", h.0, h.1, h.2, h.3, h.4, h.5, h.6, h.7))
    }
    say(String(format: "PACE of moving companies m/s: p5 %.2f p50 %.2f p95 %.2f", pct(slides, 0.05), pct(slides, 0.5), pct(slides, 0.95)))
  }
}

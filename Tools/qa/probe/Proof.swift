import Foundation
import simd
@testable import vesper

enum Proof {
  #if CROWD
  static func run() {
    let first = Int(Stand.number("first", 1)), last = Int(Stand.number("last", 4))
    let minutes = Stand.number("minutes", 3), from = Stand.number("minute", 6), dt = Stand.number("dt", 1.0 / 60)
    let ground: (Double, Double) -> Double = { Double(groundHeight(Float($0), Float($1))) }
    for n in first...last {
      let wall = CFAbsoluteTimeGetCurrent()
      var start = Siege.Start()
      start.attacker = n % 2 == 1
      start.difficulty = n % 3
      start.seed = UInt64(n)
      let siege = Siege(start)
      siege.spectating = true
      while siege.clock < from * 60, siege.winner == nil { siege.tick() }
      let crowd = Crowd(seed: start.seed, ground: ground)
      say("seed \(n) begins at \(Int(siege.clock)) s")
      let step = 6 / Siege.rate
      var after = Stage(siege, height: ground), before = after, carried = 0.0, seen = after.time
      let end = siege.clock + minutes * 60
      var checked = 0, off12 = 0, off30 = 0, worst = 0.0, spot = SIMD3<Double>(), worstWhen = 0.0
      var coarse = 0, steep = 0, places: [SIMD2<Int>: (Int, Double)] = [:]
      var bad = 0, frames = 0, next = 0.0, leaps = 0, highest = 0.0, leapAt = ""
      var old: [UInt32: SIMD3<Float>] = [:]
      while siege.clock < end, siege.winner == nil {
        carried += dt
        while carried >= step, siege.winner == nil {
          for _ in 0..<6 { siege.tick() }
          carried -= step
          before = after
          after = Stage(siege, height: ground)
          _ = siege.drain()
        }
        let now = Stage.between(before, after, carried / step)
        if let f = now.figures.first(where: { $0.attacker && $0.hp > 0 }) { crowd.eye = Crowd.Eye(x: f.x, y: ground(f.x, f.z) + 12, z: f.z + 25) }
        crowd.update(stage: now, dt: max(0, now.time - seen))
        seen = now.time
        frames += 1
        let check = now.time >= next
        if check { next = now.time + 0.5 }
        var here: [UInt32: SIMD3<Float>] = [:]
        here.reserveCapacity(old.count)
        for s in crowd.soldiers {
          let flags = Crowd.Flags(rawValue: s.flags)
          guard flags.contains(.known), !flags.contains(.indoors) else { continue }
          let p = SIMD3(s.x, s.y, s.z)
          if !(p.x.isFinite && p.y.isFinite && p.z.isFinite && s.heading.isFinite) { bad += 1; continue }
          here[s.id] = p
          if let o = old[s.id], !flags.contains(.climbing) {
            let d = Double(simd_distance(o, p))
            if d > 0.8 { leaps += 1; if d > highest { highest = d; leapAt = String(format: "t=%.1f company %d (%.1f %.1f %.1f) to (%.1f %.1f %.1f)", now.time, Int(s.company), o.x, o.y, o.z, p.x, p.y, p.z) } }
          }
          if check, !flags.contains(.onWall), !flags.contains(.climbing) {
            let gap = Double(s.y) - ground(Double(s.x), Double(s.z))
            checked += 1
            if abs(gap) > 0.12 { off12 += 1 }
            if abs(gap) > 0.3 {
              off30 += 1
              let x = Double(s.x) - Site.west, z = Double(s.z) - Site.north, c = x.rounded(.down), r = z.rounded(.down), u = x - c, v = z - r
              func at(_ i: Double, _ j: Double) -> Double { ground(Site.west + i, Site.north + j) }
              let grid = (at(c, r) * (1 - u) + at(c + 1, r) * u) * (1 - v) + (at(c, r + 1) * (1 - u) + at(c + 1, r + 1) * u) * v
              if abs(Double(s.y) - grid) < 0.12 { coarse += 1 }
              let rise = hypot(ground(Double(s.x) + 0.25, Double(s.z)) - ground(Double(s.x) - 0.25, Double(s.z)), ground(Double(s.x), Double(s.z) + 0.25) - ground(Double(s.x), Double(s.z) - 0.25)) * 2
              if rise > 1 { steep += 1 }
              let key = SIMD2(Int((Double(s.x) / 6).rounded()) * 6, Int((Double(s.z) / 6).rounded()) * 6), o = places[key] ?? (0, 0)
              places[key] = (o.0 + 1, o.1 + gap)
            }
            if abs(gap) > abs(worst) { worst = gap; spot = SIMD3(Double(s.x), Double(s.y), Double(s.z)); worstWhen = now.time }
          }
        }
        old = here
      }
      say(String(format: "seed %d %@ difficulty %d: held %.0f to %.0f s, %d pictures, soldiers %d, not a number %d, feet off the ground over 12 cm %.2f%% over 30 cm %.2f%% of %d, worst %.2f m at (%.1f %.1f %.1f) t=%.0f, leaps over 80 cm %d, worst %.2f m %@, fault %@, %.0f s, %.0f MB",
        n, start.attacker ? "attack" : "defend", start.difficulty, from * 60, siege.clock, frames, crowd.soldiers.count, bad, 100 * Double(off12) / Double(max(1, checked)), 100 * Double(off30) / Double(max(1, checked)), checked,
        worst, spot.x, spot.y, spot.z, worstWhen, leaps, highest, leapAt, fault(crowd), CFAbsoluteTimeGetCurrent() - wall, megabytes()))
      say("  of those over 30 cm: \(coarse) follow a 1 m grid of heights, \(steep) stand on ground steeper than 45 degrees; places (6 m squares):",
        places.sorted { $0.value.0 > $1.value.0 }.prefix(7).map { String(format: "(%d, %d) %d times, mean %.2f m", $0.key.x, $0.key.y, $0.value.0, $0.value.1 / Double($0.value.0)) })
    }
    say("PROOF done, seeds \(first) to \(last)")
  }

  static func fault(_ c: Crowd) -> String {
    for (name, value) in Mirror(reflecting: c).children where name == "fault" || name == "badGround" {
      if let text = value as? String { return text }
    }
    return "none"
  }
  #else
  static func run() { say("this build has no Crowd wired in") }
  #endif
}

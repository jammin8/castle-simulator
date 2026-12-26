import Cocoa
import SceneKit
@testable import vesper

enum Folk {
  #if CROWD
  struct Life { var x: Float; var z: Float; var at: Double; var stride: Float; var action: UInt8; var changes: [Double]; var slide = 0.0; var walkOnSpot = 0.0; var last = 0.0; var px: Float; var py: Float; var pz: Float; var flags: UInt16 }

  static func run() {
    let g = Stand.headless()
    let seed = UInt64(Stand.number("seed", 7)), minutes = Stand.number("minutes", 3), from = Stand.number("minute", 6)
    let speed = Stand.number("speed", 1), dt = Stand.number("dt", 1.0 / 60)
    Stand.night(g, seed: seed, minute: from)
    g.speed = speed
    if let c = g.siege?.units.first(where: { $0.attacker && $0.hp > 0 }) {
      g.field.fly(CameraPose(x: c.x, z: c.z, rise: 2, angle: 0.5, pitch: 0.4, distance: 40))
    }
    for _ in 0..<120 { g.conduct(1.0 / 60); feed(g) }
    say("PEOPLE seed \(seed) from minute \(from) for \(minutes) at \(speed)x, soldiers \(g.crowd?.soldiers.count ?? 0)")
    let near = Tracker("soldiers within 70 m of the eye"), far = Tracker("other soldiers")
    var lives: [UInt32: Life] = [:]
    var walls: [Int: Set<UInt32>] = [:], wallSteps: [Int: Int] = [:], houses: [Int: Set<UInt32>] = [:]
    var overlap = 0, tight = 0, pairsChecked = 0, checks = 0, inStep: [Double] = [], together: [(Double, Int, Int, Int)] = []
    var slid = Set<UInt32>(), spot = Set<UInt32>(), flicker = Set<UInt32>(), sunk = 0, floating = 0, heights = 0, worstGap = 0.0
    var appear: [String: Int] = [:], strideLengths: [Double] = []
    var clock = g.elapsed, nextCheck = clock, stuckWorst: [(Double, UInt32, Int, Float, Float)] = []
    var leaps: [(Double, UInt32, Int, SIMD3<Float>, SIMD3<Float>, UInt8, UInt8, UInt16, UInt16)] = []
    let end = clock + minutes * 60
    let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    var frames = 0
    while g.elapsed < end, g.siege?.winner == nil {
      g.conduct(dt)
      feed(g)
      frames += 1
      let now = g.elapsed, step = now - clock
      clock = now
      guard step > 1e-9, let crowd = g.crowd else { continue }
      let eye = g.field.eye.simdWorldPosition
      var alive = Set<UInt32>()
      var starts: [Int: [UInt8: Int]] = [:], sizes: [Int: Int] = [:], phases: [Int: (Double, Double, Int)] = [:]
      let check = now >= nextCheck
      if check { nextCheck = now + 1; checks += 1 }
      var grid: [SIMD3<Int32>: [(Float, Float, Float)]] = [:]
      for s in crowd.soldiers {
        let flags = Crowd.Flags(rawValue: s.flags)
        guard flags.contains(.known), !flags.contains(.indoors) else { continue }
        alive.insert(s.id)
        let close = hypot(s.x - eye.x, s.z - eye.z) < 70
        var limit = Limits.man
        limit.speed = 6
        if flags.contains(.climbing) { limit.turnStill = 400 }
        (close ? far : near).forget(Int(s.id))
        (close ? near : far).feed(Int(s.id), SIMD3(Double(s.x), Double(s.y), Double(s.z)), heading: Double(s.heading), t: now, dt: step, limit)
        let c = Int(s.company)
        sizes[c, default: 0] += 1
        if let o = lives[s.id], hypot(s.x - o.px, s.z - o.pz) > 0.6 || abs(s.y - o.py) > 0.8 {
          leaps.append((now, s.id, c, SIMD3(o.px, o.py, o.pz), SIMD3(s.x, s.y, s.z), o.action, s.action, o.flags, s.flags))
        }
        guard var l = lives[s.id] else {
          lives[s.id] = Life(x: s.x, z: s.z, at: now, stride: s.stride, action: s.action, changes: [], last: now, px: s.x, py: s.y, pz: s.z, flags: s.flags)
          if frames > 5 { appear[close ? "appeared near" : "appeared far", default: 0] += 1 }
          continue
        }
        l.last = now
        l.px = s.x; l.py = s.y; l.pz = s.z; l.flags = s.flags
        var turn = Double(s.stride - l.stride)
        turn -= turn.rounded()
        let rate = abs(turn) / step
        l.stride = s.stride
        let pace = Double(s.speed)
        if pace > 0.4, rate < 0.05, !flags.contains(.climbing) { l.slide += step } else { l.slide = 0 }
        if pace < 0.05, rate > 0.35 { l.walkOnSpot += step } else { l.walkOnSpot = 0 }
        if l.slide > 0.4 { slid.insert(s.id) }
        if l.walkOnSpot > 0.6 { spot.insert(s.id) }
        if pace > 0.6, rate > 0.1, frames % 20 == 0 { strideLengths.append(pace / rate / Double(s.scale)) }
        if s.action != l.action {
          starts[c, default: [:]][s.action, default: 0] += 1
          l.changes = l.changes.filter { now - $0 < 1 } + [now]
          if l.changes.count > 4 { flicker.insert(s.id) }
          l.action = s.action
        }
        if hypot(s.x - l.x, s.z - l.z) > 1.5 { l.x = s.x; l.z = s.z; l.at = now }
        lives[s.id] = l
        if pace > 0.4 {
          let a = Double(s.stride) * 2 * .pi, o = phases[c] ?? (0, 0, 0)
          phases[c] = (o.0 + cos(a), o.1 + sin(a), o.2 + 1)
        }
        if check {
          let x = Double(s.x), z = Double(s.z)
          if !flags.contains(.onWall), !flags.contains(.climbing) {
            if let w = MotionProbe.insideWall(x, z, g.field.stage ?? g.after) { walls[w, default: []].insert(s.id); wallSteps[w, default: 0] += 1 }
            if let b = MotionProbe.insideHouse(x, z) { houses[b, default: []].insert(s.id) }
            let gap = Double(s.y - groundHeight(s.x, s.z))
            heights += 1
            if gap > 0.12 { floating += 1 }
            if gap < -0.12 { sunk += 1 }
            if abs(gap) > abs(worstGap) { worstGap = gap }
          }
          let cell = SIMD3(Int32((s.x / 1).rounded(.down)), Int32((s.y / 2).rounded(.down)), Int32((s.z / 1).rounded(.down)))
          for dx in -1...1 { for dz in -1...1 {
            for o in grid[SIMD3(cell.x + Int32(dx), cell.y, cell.z + Int32(dz))] ?? [] {
              pairsChecked += 1
              let d = hypot(o.0 - s.x, o.1 - s.z)
              if d < 0.22 { overlap += 1 } else if d < 0.32 { tight += 1 }
            }
          } }
          grid[cell, default: []].append((s.x, s.z, s.y))
        }
      }
      for (c, a) in starts { for (what, n) in a where n > 12 && Double(n) > 0.3 * Double(sizes[c] ?? 80) { together.append((now, c, Int(what), n)) } }
      if check {
        for p in phases.values where p.2 > 20 { inStep.append(hypot(p.0, p.1) / Double(p.2)) }
        for (id, l) in lives where now - l.at > 60 {
          guard let s = crowd.soldiers.first(where: { $0.id == id }), let f = (g.field.stage ?? g.after).figures.first(where: { $0.id == Int(s.company) }) else { continue }
          let away = hypot(Double(s.x) - f.x, Double(s.z) - f.z)
          if away > 25 { stuckWorst.append((now - l.at, id, Int(s.company), s.x, s.z)) }
        }
      }
      let gone = lives.keys.filter { !alive.contains($0) }
      if !gone.isEmpty {
        let fell = Set(crowd.events.filter { $0.what == Crowd.What.fall.rawValue }.map(\.id))
        for id in gone {
          if frames > 5 { appear[fell.contains(id) ? "fell" : "vanished without falling", default: 0] += 1 }
          lives[id] = nil
          near.forget(Int(id)); far.forget(Int(id))
        }
      }
    }
    let spent = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu) / 1e6
    say(String(format: "ended at %.0f s after %d frames, %.2f ms a frame on one thread with checks", g.elapsed, frames, spent / Double(max(1, frames))))
    near.report()
    far.report()
    for (w, ids) in walls.sorted(by: { $0.value.count > $1.value.count }) { say("  inside wall \(w) (\(Site.walls[w].ring.rawValue) \(Site.walls[w].side.rawValue)): \(ids.count) soldiers, \(wallSteps[w] ?? 0) sightings") }
    for (b, ids) in houses { say("  inside the \(Site.buildings[b].name) without entering: \(ids.count) soldiers") }
    say(String(format: "  floating over 12 cm %.1f%%, sunk %.1f%%, worst %.2f m", 100 * Double(floating) / Double(max(1, heights)), 100 * Double(sunk) / Double(max(1, heights)), worstGap))
    say("  pairs through each other (under 22 cm): \(overlap), very tight (under 32 cm): \(tight), in \(checks) checks of \(pairsChecked) pairs")
    say("  slid without stepping for over 0.4 s: \(slid.count) soldiers; walked on the spot for over 0.6 s: \(spot.count); changed action over 4 times in a second: \(flicker.count)")
    say(String(format: "  stride length a cycle, m: p5 %.2f p50 %.2f p95 %.2f", pct(strideLengths, 0.05), pct(strideLengths, 0.5), pct(strideLengths, 0.95)))
    say(String(format: "  marching in step (0 none, 1 all): p50 %.2f p95 %.2f", pct(inStep, 0.5), pct(inStep, 0.95)))
    say("  over 30% of a company starting the same action in one frame: \(together.count) times", together.prefix(8).map { String(format: "t=%.1f company %d %@ by %d", $0.0, $0.1, "\(Crowd.Action(rawValue: UInt8($0.2)) ?? .stand)", $0.3) })
    let lost = Dictionary(grouping: stuckWorst, by: \.1).compactMap { $0.value.max { $0.0 < $1.0 } }.sorted { $0.0 > $1.0 }
    say("  left behind and not moving for over 60 s: \(lost.count) soldiers", lost.prefix(6).map { String(format: "%.0f s company %d (%.0f, %.0f)", $0.0, $0.2, $0.3, $0.4) })
    say("  coming and going:", appear)
    say("LEAPS (over 60 cm along or 80 cm up in one picture): \(leaps.count) by \(Set(leaps.map(\.1)).count) soldiers")
    for l in leaps.sorted(by: { simd_distance($0.3, $0.4) > simd_distance($1.3, $1.4) }).prefix(Int(Stand.number("list", 14))) {
      say(String(format: "  t=%.2f soldier %d of company %d %.2f m: (%.1f %.1f %.1f) to (%.1f %.1f %.1f), %@ to %@, flags %d to %d", l.0, Int(l.1), l.2, simd_distance(l.3, l.4), l.3.x, l.3.y, l.3.z, l.4.x, l.4.y, l.4.z,
        "\(Crowd.Action(rawValue: l.5) ?? .stand)", "\(Crowd.Action(rawValue: l.6) ?? .stand)", Int(l.7), Int(l.8)))
    }
  }

  static func feed(_ g: Game) { g.perform(CACurrentMediaTime()) }
  #else
  static func run() { say("this build has no Crowd wired in") }
  #endif
}

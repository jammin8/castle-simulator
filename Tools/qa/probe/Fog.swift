import Foundation
import SceneKit
@testable import vesper

enum Fog {
  #if FOG
  static func run() {
    let g = Stand.headless()
    let minutes = Stand.number("minutes", 5), from = Stand.number("minute", 4), dt = Stand.number("dt", 1.0 / 30)
    for side in [true, false] {
      g.start(side)
      say("as the player finds it, \(side ? "Attack" : "Defend"): fog on \(!Sight.shared.open), watching \(g.watching)")
    }
    g.watching = false
    g.filming = false
    for side in [true, false] {
      let seed = UInt64(Stand.number("seed", 7))
      Stand.night(g, attacking: side, seed: seed, minute: from)
      Sight.shared.begin(g.siege)
      g.after = g.look(at: g.siege!)
      g.before = g.after
      let ground: (Double, Double) -> Double = { Double(groundHeight(Float($0), Float($1))) }
      var counts: [String: Int] = [:], first: [String: String] = [:], news: [String: Int] = [:]
      func betray(_ what: String, _ detail: @autoclosure () -> String) {
        counts[what, default: 0] += 1
        if first[what] == nil { first[what] = detail() }
      }
      var frames = 0, unseen = 0, enemies = 0, blows = 0, pops = 0, was: [Int: Bool] = [:], last: [Int: Double] = [:], trail: [Int: (Double, Double, Double)] = [:]
      let end = g.elapsed + minutes * 60
      while g.elapsed < end, g.siege?.winner == nil {
        let alive = g.battle.units.map { $0.hp > 0 }
        g.conduct(dt)
        Sight.shared.advance(dt)
        let now = g.elapsed
        let truth = Stage(g.siege!, height: ground)
        let m = g.moment(now)
        if let crowd = g.crowd {
          crowd.eye = Crowd.Eye(x: Double(m.eye.x), y: Double(m.eye.y), z: Double(m.eye.z))
          crowd.update(stage: g.field.stage ?? g.after, dt: m.dt)
        }
        let views = Sight.shared.views
        var hidden = Set<Int>()
        for f in truth.figures where f.attacker != side && f.hp > 0 && !f.gone && f.inside == nil {
          enemies += 1
          if views.indices.contains(f.id), !views[f.id].drawn { hidden.insert(f.id); unseen += 1 }
          let drawn = !hidden.contains(f.id)
          if let w = was[f.id], w != drawn { if now - (last[f.id] ?? -99) < 2 { pops += 1 }; last[f.id] = now }
          was[f.id] = drawn
        }
        func place(_ id: Int) -> String { let f = truth.figures[id]; return String(format: "t=%.1f company %d %@ at (%.0f, %.0f), clarity %.3f", now, id, "\(f.job)", f.x, f.z, views[id].level) }
        for id in hidden {
          let f = truth.figures[id], v = m.stage.figures[id]
          if v.shown { betray("company still shown to the parts", place(id)) }
          let past = trail[id]
          if past.map({ now - $0.0 > 2 }) ?? true { trail[id] = (now, f.x, f.z) }
          if !v.gone, hypot(v.x - f.x, v.z - f.z) < 1, let past, hypot(past.1 - f.x, past.2 - f.z) > 1, now - views[id].seenAt > 4 { betray("its true place is in what the parts get", place(id)) }
          if !g.field.troops[id].isHidden { betray("old company shape drawn", place(id)) }
          if g.battle.units[id].hp > 0 { betray("on the old map and bars", place(id)) }
        }
        for f in truth.figures where f.id < alive.count && alive[f.id] && g.battle.units[f.id].hp <= 0 && f.hp > 0 && !f.gone {
          betray(f.inside != nil ? "death dust when a company goes into a building" : "death dust where it vanished", place(f.id))
        }
        for u in g.battle.units where u.hp > 0 && u.kind == 1 && u.attacker == side && now - u.lastShot < dt { if let t = u.target, hidden.contains(t) { betray("arrows drawn to its true place", place(t)) } }
        for f in m.stage.figures where f.attacker == side { if let t = f.target, hidden.contains(t) { betray("own company points at it", place(t)) } }
        for e in m.stage.engines where e.attacker != side {
          if !(views.contains { $0.drawn && $0.cause != .open && hypot($0.x - e.at.x, $0.z - e.at.z) < 30 }) { counts["enemy engine shown with nobody seen near it (may have been met before)", default: 0] += 1 }
        }
        if let crowd = g.crowd {
          let shown = Sight.shared.veil(crowd.soldiers)
          for s in shown where hidden.contains(Int(s.company)) && s.y > -400 { betray("soldier drawn", place(Int(s.company)) + ", soldier \(s.id) role \(s.role)") }
          for (i, s) in shown.enumerated() where s.y > -400 && s.opponentIndex >= 0 && Int(s.opponentIndex) < shown.count && shown[Int(s.opponentIndex)].y < -400 && i < shown.count { betray("soldier fights somebody hidden", place(Int(s.company))) }
          let heard = Sight.shared.veil(crowd.events)
          blows += heard.count
          for e in heard where hidden.contains(Int(e.company)) { betray("blow, shout or drum heard", place(Int(e.company)) + ", \(Crowd.What(rawValue: e.what).map { "\($0)" } ?? "?")") }
        }
        for e in m.news {
          let near = truth.figures.filter { hidden.contains($0.id) }.map { (hypot($0.x - e.x, $0.z - e.z), $0.id) }.min { $0.0 < $1.0 }
          if e.unit >= 0, hidden.contains(e.unit) { betray("news names it: \(e.kind)", place(e.unit)) }
          else if e.target >= 0, hidden.contains(e.target), e.kind == .volley || e.kind == .death, e.source != .shell { betray("news aims at it: \(e.kind)", place(e.target)) }
          else if e.side != side, let near, near.0 < 6, e.x != 0 || e.z != 0 { news["\(e.kind) \(e.source.map { "\($0)" } ?? "") within 6 m of one, unit \(e.unit >= 0 ? "seen" : "none")", default: 0] += 1 }
        }
        g.field.perform(m)
        g.seen = m.time
        g.news.removeAll(keepingCapacity: true)
        frames += 1
      }
      say(String(format: "%@ seed %d, %.0f to %.0f s, %d pictures: enemy companies hidden %.0f%% of the time, blows heard %d, changed between seen and hidden twice within 2 s: %d", side ? "ATTACK" : "DEFEND", Int(seed), from * 60, g.elapsed, frames, 100 * Double(unseen) / Double(max(1, enemies)), blows, pops))
      for (what, n) in counts.sorted(by: { $0.value > $1.value }) { say("  BETRAYS \(what): \(n) times; first \(first[what] ?? "-")") }
      if counts.isEmpty { say("  nothing betrays a hidden company") }
      for (what, n) in news.sorted(by: { $0.value > $1.value }) { say("  news beside a hidden company: \(what): \(n)") }
    }
  }
  #else
  static func run() { say("this build has no fog wired in") }
  #endif
}

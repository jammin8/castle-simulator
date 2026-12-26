import Foundation

private typealias Spot = Site.Spot
private var failures = 0
private func check(_ ok: Bool, _ name: String) {
  print(ok ? "ok  " : "FAIL", name)
  if !ok { failures += 1 }
}
private func num(_ v: Double) -> String { String(format: "%.2f", v) }
private let ground: (Double, Double) -> Double = { Siege.Ground.height($0, $1) }
private let sky: WeatherState = {
  var s = WeatherState()
  (s.rain, s.fog, s.moonlight) = (0, 0.1, 1)
  return s
}()

private enum Door: String, CaseIterable { case closed, unbarring, quarter, half, open, falling, broken }

private func set(_ save: inout Siege.Save, _ g: Int, _ d: Door) {
  func leaf(_ phase: Siege.Leaf.Phase, _ from: Double, _ barred: Bool) { save.night.leaves = [g: Siege.Leaf(phase: phase, since: Double(save.night.ticks) / Siege.rate, from: from, barred: barred)] }
  save.night.leaves = nil
  save.night.gates[g] = 1
  switch d {
  case .closed: break
  case .unbarring: leaf(.opening, 0.5, true)
  case .quarter: leaf(.opening, 0.25, false)
  case .half: leaf(.opening, 0.5, false)
  case .open: leaf(.open, 1, false)
  case .falling: leaf(.closing, 0.9, false)
  case .broken: save.night.gates[g] = 0
  }
}

private func stand(_ attacker: Bool, _ own: Spot, _ foe: Spot, target: Bool, _ change: (inout Siege.Save) -> Void = { _ in }) -> (level: Double, cause: String, sure: Bool) {
  var start = Siege.Start()
  (start.seed, start.attacker) = (5, attacker)
  var save = Siege(start).whole
  let us = save.units.firstIndex { $0.attacker == attacker }!, them = save.units.firstIndex { $0.attacker != attacker }!
  for i in save.units.indices {
    save.units[i].target = nil
    save.night.companies[i].perch = nil
    save.night.companies[i].inside = nil
    if i != us && i != them { save.units[i].hp = 0 }
  }
  (save.units[us].x, save.units[us].z) = (own.x, own.z)
  (save.units[them].x, save.units[them].z) = (foe.x, foe.z)
  save.night.late = [:]
  save.night.companies[us].heading = atan2(foe.x - own.x, foe.z - own.z)
  if target { (save.units[us].target, save.units[them].target) = (them, us) }
  change(&save)
  for side in save.night.seen.indices { save.night.seen[side] = save.night.seen[side].map { _ in false } }
  let siege = Siege(save), sight = Sight()
  sight.on = true
  _ = sight.look(siege, sky: sky, open: false, height: ground)
  let v = sight.views[them]
  return (v.level, v.cause.rawValue, v.sure)
}

private func doors() {
  for g in [1, 6, 7, 0, 4, 8] {
    var line = [Door: [Double]](), high = [Door: Double]()
    let wall = Siege.gateWall[g], at = Site.gates[g].at
    for d in Door.allCases {
      var seen = [Double]()
      for (attacker, a, b) in [(true, 9.0, -9.0), (false, -9.0, 9.0), (true, 20, -12), (true, 3.2, -3.2)] {
        seen.append(stand(attacker, Siege.off(at, wall, a), Siege.off(at, wall, b), target: false) { set(&$0, g, d) }.level)
      }
      line[d] = seen
#if !OLD
      var start = Siege.Start()
      start.seed = 5
      var save = Siege(start).whole
      set(&save, g, d)
      let siege = Siege(save), land = SightLand { _, _ in -50 }
      var scene = SightScene()
      scene.openings = [SightOpening.gate(Site.gates[g], siege)]
      let o = Siege.off(at, wall, 9), i = Siege.off(at, wall, -9), sill = Site.gateSills[g] ?? 0, up = sill + (Site.gateHeights[g] ?? 3) + 0.4
      high[d] = land.line(SightLand.Observer(x: o.x, z: o.z, eye: up, front: SIMD2(0, 1), arc: 1), i.x, i.z, up, scene)
#endif
    }
    let name = Site.gates[g].name, grille = Siege.grille(g)
    print("     \(name): " + Door.allCases.map { d in "\(d.rawValue) " + line[d]!.map(num).joined(separator: "/") }.joined(separator: ", "))
    let best = line.mapValues { $0.max()! }, open = best[.open]!
    check(best[.closed]! < 0.06 && best[.unbarring]! < 0.06, "\(name): shut or still barred hides")
    check(open > 0.45 && abs(open - best[.broken]!) < 0.01, "\(name): open shows as much as broken")
    if grille {
      check(abs(best[.half]! - open) < 0.01, "\(name): under the half raised grille one sees as through the open gate")
      check(best[.quarter]! > 0.06 && best[.quarter]! < open * 0.9, "\(name): through the low grille dimmed")
      check(best[.falling]! > 0.06 && best[.falling]! < open * 0.9, "\(name): through the falling grille dimmed")
    } else {
      check(best[.half]! > 0.06 && best[.half]! < open * 0.95, "\(name): half open in part")
    }
    if Site.gates[g].kind != .ramp { check(high.values.allSatisfy { $0 == 0 }, "\(name): the stone above the gate hides in every state") }
  }
}

private func walls() {
  for (gap, target) in [(5.0, false), (5, true), (10, false), (10, true)] {
    var most = 0.0, count = 0, clear = 0.0, least = 1.0, free = 0, over = 0
    for leg in Site.course.legs where leg.length > 9 {
      let mid = leg.point(0.5)
      if Site.gates.contains(where: { hypot($0.at.x - mid.x, $0.at.z - mid.z) < $0.width / 2 + 3 }) { continue }
      let a = Spot(mid.x + leg.out.x * gap / 2, mid.z + leg.out.z * gap / 2), b = Spot(mid.x - leg.out.x * gap / 2, mid.z - leg.out.z * gap / 2)
      if min(ground(a.x, a.z), ground(b.x, b.z)) + 1.7 > (leg.walk ?? ground(mid.x, mid.z) + leg.height) + 0.4 { over += 1; continue }
      for (attacker, own, foe) in [(true, a, b), (false, b, a)] {
        let v = stand(attacker, own, foe, target: target)
        most = max(most, v.level)
        count += 1
        if v.level > 0.06 { clear += 1; print("     shows through wall \(leg.wall) leg \(leg.index): \(num(v.level)) \(v.cause)") }
      }
    }
    for c in [Spot(0, 40), Spot(-30, 34), Spot(30, 38)] {
      let v = stand(true, Spot(c.x - gap / 2, c.z), Spot(c.x + gap / 2, c.z), target: target)
      least = min(least, v.level)
      free += 1
    }
    check(clear == 0, "\(Int(gap)) m, wall between, \(target ? "with" : "without") target: \(count) pairs, most \(num(most)), \(over) wall legs lower than the men left out")
    check(least > 0.9, "\(Int(gap)) m, free ground, \(target ? "with" : "without") target: \(free) pairs, least \(num(least))")
  }
}

private func crossed(_ a: Spot, _ b: Spot, _ s: Siege) -> Bool {
  for w in Site.course.legs {
    let dx = b.x - a.x, dz = b.z - a.z, ex = w.to.x - w.from.x, ez = w.to.z - w.from.z, c = dx * ez - dz * ex
    guard abs(c) > 1e-9 else { continue }
    let t = ((w.from.x - a.x) * ez - (w.from.z - a.z) * ex) / c, u = ((w.from.x - a.x) * dz - (w.from.z - a.z) * dx) / c
    guard t > 0, t < 1, u >= 0, u <= 1 else { continue }
    let p = Spot(a.x + dx * t, a.z + dz * t)
    if Site.gates.contains(where: { (s.night.gates[$0.id] <= 0 || s.unlocked($0.id)) && hypot($0.at.x - p.x, $0.at.z - p.z) < $0.width / 2 }) { continue }
    if Siege.sections.contains(where: { s.night.sections[$0.id] <= 0 && hypot($0.at.x - p.x, $0.at.z - p.z) < 4 }) { continue }
    return true
  }
  return false
}

private func now() -> UInt64 {
  var t = timespec()
  clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
  return UInt64(t.tv_sec) * 1_000_000_000 + UInt64(t.tv_nsec)
}

private func night(_ seed: UInt64, _ length: Double) {
  var start = Siege.Start()
  (start.seed, start.attacker) = (seed, !CommandLine.arguments.contains("garrison"))
  let siege = Siege(start, modules: [Knowledge()])
  siege.spectating = true
  let weather = Weather(seed: seed)
  struct Tally { var time = 0.0, shown = 0.0, clear = 0.0, contact = 0.0, wall = 0.0, melee = 0.0, dark = 0.0, spent = [Double]() }
  var tally = Tally(), ajar = 0.0
  let sight = Sight()
  sight.on = true
  while siege.winner == nil, siege.clock < length {
    for _ in 0..<6 { siege.tick() }
    weather.step(0.1)
    let a = now(), stage = sight.look(siege, sky: weather.state, open: false, height: ground)
    tally.spent.append(Double(now() - a) / 1e6)
    for _ in 0..<6 { sight.advance(1.0 / 60) }
    if Site.gates.contains(where: { siege.night.gates[$0.id] > 0 && siege.unlocked($0.id) }) { ajar += 0.1 }
    let mine = stage.playerAttacks, own = stage.figures.filter { $0.attacker == mine && $0.hp > 0 && !$0.gone && !$0.routed }
    for f in stage.figures where f.attacker != mine && f.hp > 0 && !f.gone {
      let v = sight.views[f.id], at = Spot(f.x, f.z)
      tally.time += 0.1
      if v.seen { tally.shown += 0.1 }
      if v.seen, v.level > 0.45 { tally.clear += 0.1 }
      if v.seen, v.cause == .contact { tally.contact += 0.1 }
      let near = own.filter { hypot($0.x - f.x, $0.z - f.z) < 6 }
      if v.seen, v.cause == .contact, !near.isEmpty, near.allSatisfy({ $0.onWall == nil && f.onWall == nil && crossed(Spot($0.x, $0.z), at, siege) }) { tally.wall += 0.1 }
      let foes = own.filter { ($0.target == f.id || f.target == $0.id) && hypot($0.x - f.x, $0.z - f.z) < 6 && ($0.onWall != nil || f.onWall != nil || !crossed(Spot($0.x, $0.z), at, siege)) }
      if !foes.isEmpty { tally.melee += 0.1; if v.level < 0.45 { tally.dark += 0.1 } }
    }
  }
  let s = tally.spent.sorted()
  print(String(format: "night %d, %@ seat, %.0f s, winner %@: enemy company-seconds %.0f, shown %.0f (%.1f %%), clear %.0f (%.1f %%), by contact %.0f, by contact with stone between %.0f; fighting within 6 m without stone %.0f, of it not clear %.0f; a gate open unbroken %.0f s; look median %.3f ms, 99 %% %.3f, worst %.3f", Int(seed), CommandLine.arguments.contains("garrison") ? "garrison" : "host", siege.clock, siege.winner.map { $0 ? "host" : "garrison" } ?? "none", tally.time, tally.shown, 100 * tally.shown / max(1, tally.time), tally.clear, 100 * tally.clear / max(1, tally.time), tally.contact, tally.wall, tally.melee, tally.dark, ajar, s[s.count / 2], s[s.count * 99 / 100], s.last!))
}

@main struct SightGateCheck {
  static func main() {
    let a = CommandLine.arguments
    if a.count > 1, a[1] == "night" { night(UInt64(a[2])!, Double(a[3])!) } else { doors(); walls() }
    if failures > 0 { print("\(failures) failed"); exit(1) }
  }
}

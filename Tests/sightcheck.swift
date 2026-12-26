import Foundation

private var failures = 0
private func check(_ ok: Bool, _ name: String) {
  print(ok ? "ok  " : "FAIL", name)
  if !ok { failures += 1 }
}

private func spentTime() -> UInt64 {
  var t = timespec()
  clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
  return UInt64(t.tv_sec) * 1_000_000_000 + UInt64(t.tv_nsec)
}

private let storm: WeatherState = {
  var s = WeatherState()
  (s.rain, s.fog, s.wetness, s.moonlight) = (0.85, 0.6, 0.9, 0.55)
  return s
}()
private let clear: WeatherState = {
  var s = WeatherState()
  (s.rain, s.fog, s.moonlight) = (0, 0.1, 1)
  return s
}()

private func rules() {
  let flat = SightLand { _, _ in 0 }
  func duel(_ foe: (Double, Double), _ own: (Double, Double), _ land: SightLand? = nil, attacker: Bool = true, lit: Bool = true,
            sky: WeatherState = storm, _ change: (inout SightScene) -> Void = { _ in }) -> (clarity: Double, cause: SightCause) {
    let land = land ?? flat
    var scene = SightScene()
    scene.weather = sky
    change(&scene)
    let way = SIMD2(foe.0 - own.0, foe.1 - own.1), long = (way * way).sum().squareRoot()
    var all = [SightLand.Observer(x: own.0, z: own.1, eye: land.ground(own.0, own.1) + 1.7, front: way / long, arc: 0.62)]
    if !attacker { all += land.sentries.map(\.post) }
    return land.judge(SightTarget(x: foe.0, y: land.ground(foe.0, foe.1) + 1.9, z: foe.1, lit: lit), all, scene)
  }
  check(duel((0, 48), (0, 60)).clarity > 0.8, "near company is clear in the storm")
  check(duel((0, 10), (0, 95)).clarity < 0.06, "far company is hidden in the storm")
  let wet = duel((0, 25), (0, 53)).clarity, dry = duel((0, 25), (0, 53), sky: clear).clarity
  check(dry > wet + 0.2, "rain and mist shorten sight \(wet) \(dry)")
  check(duel((0, -12), (0, 12)).clarity < 0.06, "wall blocks sight")
  check(duel((0, -12), (0, 12)) { $0.openings = [SightOpening(x: 0, z: 0, width: 7)] }.clarity > 0.06, "open gate gives sight")
  let ridge = SightLand { x, _ in 14 * exp(-pow((x + 90) / 7, 2)) }
  check(duel((-105, 60), (-78, 60), ridge, sky: clear).clarity < 0.06, "ridge hides a column")
  check(duel((-105, 60), (-78, 60), sky: clear).clarity > 0.06, "same column shows on level ground")
  let gully = SightLand { x, _ in -9 * exp(-pow((x - 120) / 5, 2)) }
  check(duel((120, 60), (92, 60), gully, sky: clear).clarity < 0.06, "gully is dead ground")
  let hill = SightLand { x, _ in x < -100 ? 30 : max(0, 30 - (x + 100) * 1.4) }
  check(duel((-66, 60), (-102, 60), hill, lit: false).clarity > duel((-66, 60), (-102, 60), lit: false).clarity + 0.05, "high ground sees farther")
  let far = duel((-20, 82), (-20, 9), sky: clear)
  check(far.cause == .torch && far.clarity > 0.06, "torches give a distant column away \(far)")
  check(duel((-20, 92), (-20, 9), lit: false, sky: clear).clarity < 0.06, "going dark hides it")
  let bolt = duel((-20, 20), (-20, 80), lit: false) { $0.flash = 1 }
  check(bolt.cause == .lightning && bolt.clarity > 0.4, "lightning reveals")
  check(duel((-10, 25), (-10, 41)) { $0.depths = [{ a, b in abs(a.z - b.z) > 5 ? 4 : 0 }] }.clarity < 0.2 * duel((-10, 25), (-10, 41)).clarity, "thick air blocks sight")
  let dim = duel((0, 34), (0, 62)).clarity
  check(duel((0, 34), (0, 62)) { $0.fires = [SightFire(x: 0, z: 26, power: 1.2)] }.clarity > dim + 0.1, "fire behind men silhouettes them")
  check(duel((0, 34), (0, 62)) { $0.fires = [SightFire(x: 0, z: 54, power: 1.2)] }.clarity < dim, "fire in the eyes blinds")
  let night = duel((0, 10), (0, 80), lit: false, sky: clear), torchy = duel((0, 10), (0, 80), sky: clear), close = duel((0, 40), (0, 80), lit: false, sky: clear)
  check(night.clarity < 0.45 && torchy.clarity < 0.45, "beyond 60 m in the dark only a mass \(night) \(torchy)")
  check(close.clarity > 0.45, "40 m under the moon is clear \(close)")
  let wood = Site.zones[8].at
  let behind = duel((wood.x + 20, wood.z), (wood.x - 20, wood.z), sky: clear), bare = duel((0, 60), (40, 60), sky: clear)
  check(behind.clarity < 0.25 * bare.clarity, "woods hide men behind them \(behind.clarity) \(bare.clarity)")
  for g in Site.course.legs where g.length > 8 && Site.walls[g.wall].ring == .outer {
    let mid = g.point(0.5), mark = Sight.target(Siege.Ladder(id: 0, wall: g.wall, at: mid), flat)
    func see(_ out: Double, _ up: Double, _ wall: Int) -> Double {
      var scene = SightScene()
      scene.weather = clear
      let x = mid.x + g.out.x * out, z = mid.z + g.out.z * out, sign = out > g.thickness / 2 + 2 ? -1.0 : 1.0
      return flat.judge(mark, [SightLand.Observer(x: x, z: z, eye: flat.ground(x, z) + up, front: SIMD2(g.out.x, g.out.z) * sign, arc: 0.62, wall: wall)], scene).clarity
    }
    check(see(-12, 1.7, -1) < 0.06, "wall \(g.wall) leg \(g.index): men in the ward do not see a ladder through it")
    check(see(0, g.height + 1.7, g.wall) > 0.12 && see(16, 1.7, -1) > 0.12, "wall \(g.wall) leg \(g.index): men on it and men outside do")
  }
  let barn = Site.buildings[0].at
  check(duel((barn.x, barn.z - 11), (barn.x, barn.z + 11), sky: clear).clarity < 0.06, "barn hides men behind it")
  check(duel((barn.x, barn.z - 11), (barn.x, barn.z + 11), sky: clear) { $0.lostBuildings = [0] }.clarity > 0.06, "a fallen barn hides nobody")
}

private func endings() {
  let ground: (Double, Double) -> Double = { Siege.Ground.height($0, $1) }
  func play(_ own: Site.Spot, _ perch: Int?, _ foe: Site.Spot, _ ladders: [Siege.Ladder], _ seconds: Double) throws -> (before: [SightTrace?], after: [SightTrace?], standing: [Int], shown: [Int]) {
    var start = Siege.Start()
    (start.seed, start.attacker) = (7, false)
    var save = try JSONDecoder().decode(Siege.Save.self, from: Siege(start).save())
    var mine = false, theirs = false
    for i in save.units.indices {
      let attacker = save.units[i].attacker, lead = attacker ? !theirs : !mine
      if attacker { theirs = true } else { mine = true }
      let at = lead ? (attacker ? foe : own) : attacker ? Site.Spot(0, 92) : Site.Spot(0, -70)
      (save.units[i].x, save.units[i].z) = (at.x, at.z)
      save.night.companies[i].goal = at
      save.night.companies[i].inside = nil
      save.night.companies[i].perch = lead && !attacker ? perch : nil
      save.night.companies[i].y = ground(at.x, at.z)
    }
    save.night.ladders = ladders
    save.night.engines = []
    let siege = try Siege(resuming: JSONEncoder().encode(save)), sight = Sight()
    siege.spectating = true
    sight.on = true
    var stage = sight.look(siege, sky: clear, open: false, height: ground)
    let before = ladders.map { sight.trace(ladder: $0.id) }
    let end = siege.clock + seconds
    while siege.clock < end {
      for _ in 0..<6 { siege.tick() }
      stage = sight.look(siege, sky: clear, open: false, height: ground)
      _ = sight.veil(stage)
    }
    return (before, ladders.map { sight.trace(ladder: $0.id) }, stage.ladders.map(\.id), sight.veil(stage).ladders.map(\.id))
  }
  func rung(_ id: Int, _ x: Double, _ health: Double) -> Siege.Ladder {
    let w = Site.walls[3], t = (x - w.from.x) / (w.to.x - w.from.x)
    return Siege.Ladder(id: id, wall: 3, at: Site.Spot(x, w.from.z + (w.to.z - w.from.z) * t), raised: 1, health: health)
  }
  do {
    let ward = Site.Spot(-30, -84), beside = Site.Spot(-27, -84), top = rung(0, -30, 1).at, away = Site.Spot(0, 90)
    let seen = try play(top, 3, away, [rung(41, -30, 0)], 1.5)
    check(seen.before[0]?.fade == 0 && seen.standing.isEmpty && seen.after[0] == nil && seen.shown.isEmpty, "a ladder that ends in sight is gone at once \(seen)")
    let crew = try play(ward, nil, beside, [rung(41, -30, 0)], 1.5)
    check(crew.before[0]?.fade == 0 && crew.standing.isEmpty && (crew.after[0]?.fade ?? 0) > 0 && crew.shown == [41], "a ladder known by its crew that ends unseen stays as a memory \(crew)")
    let twins = try play(ward, nil, beside, [rung(41, -30, 0), rung(42, -26, 1)], 1.5)
    check(twins.before[0]?.fade == 0 && twins.standing == [42] && twins.shown == [42] && twins.after[0] == nil && twins.after[1]?.fade == 0, "a new ladder takes the place of a remembered one \(twins)")
    let apart = try play(ward, nil, beside, [rung(41, -34, 0), rung(42, -24, 1)], 1.5)
    check(apart.shown == [41, 42], "a new ladder 10 m away does not \(apart)")
  } catch { check(false, "endings: \(error)") }
}

private func same(_ a: Crowd.Soldier, _ b: Crowd.Soldier) -> Bool {
  withUnsafeBytes(of: a) { p in withUnsafeBytes(of: b) { q in p.elementsEqual(q) } }
}

private func night(attacker: Bool, seed: UInt64, length: Double) {
  let who = attacker ? "attacker" : "defender"
  var start = Siege.Start()
  (start.seed, start.attacker) = (seed, attacker)
  let siege = Siege(start)
  siege.spectating = true
  let ground: (Double, Double) -> Double = { Siege.Ground.height($0, $1) }
  let sight = Sight(), crowd = Crowd(seed: seed)
  sight.on = true
  let weather = Weather(seed: seed)
  func look() -> Stage { sight.look(siege, sky: weather.state, open: false, height: ground) }
  var before = look(), after = before
  var spent = [Double](), veiled = [Double](), close = [Int: Double](), late = 0.0, jump = 0.0, flicker = 0, leaks = [String: Int](), probes = 0
  var seenShare = 0.0, total = 0.0, was = [Bool](repeating: false, count: after.figures.count), menSeen = [UInt32: Bool](), lost = 0, gained = 0
  var levels = sight.views.map(\.level)
  var frame = 0, launches = 0, unsure = 0, heardOnly = 0, stray = 0, rungs = 0, rungsShown = 0, rungsAlone = 0, ghosts = 0, guns = 0, gunGhosts = 0, worn = 0, ownLadders = 0, back = 0, wasLive = Set<Int>(), felled = 0, unseenEnds = 0, twins = 0, ended = Set<Int>()
  while siege.winner == nil, siege.clock < length {
    for _ in 0..<6 { siege.tick() }
    weather.step(0.1)
    before = after
    let a = spentTime()
    after = look()
    spent.append(Double(spentTime() - a) / 1e6)
    if !attacker {
      let there = Set(after.ladders.map(\.id))
      for id in wasLive where !there.contains(id) {
        felled += 1
        if sight.trace(ladder: id) == nil { ended.insert(id) } else { unseenEnds += 1 }
      }
      back += ended.filter { sight.trace(ladder: $0) != nil }.count
      wasLive = Set(there.filter { sight.trace(ladder: $0)?.fade == 0 })
    }
    let news = siege.drain()
    for k in 1...6 {
      frame += 1
      let truth = Stage.between(before, after, Double(k) / 6)
      crowd.update(stage: truth, dt: 1.0 / 60)
      let b = spentTime()
      sight.advance(1.0 / 60)
      let shown = sight.veil(truth)
      let men = Array(sight.veil(crowd.soldiers))
      veiled.append(Double(spentTime() - b) / 1e6)
      for (i, v) in sight.views.enumerated() {
        jump = max(jump, abs(v.level - levels[i]))
        levels[i] = v.level
      }
      if frame % 10 == 0 {
        for s in men where s.flags & 1 != (attacker ? 1 : 0) {
          let on = s.y > -400
          if let old = menSeen[s.id], old != on { if on { gained += 1 } else { lost += 1 } }
          menSeen[s.id] = on
        }
      }
      let own = truth.figures.filter { $0.attacker == attacker && $0.hp > 0 && !$0.gone && !$0.routed }
      for f in truth.figures where f.attacker != attacker && f.hp > 0 && !f.gone {
        total += 1
        if sight.views[f.id].level > 0.3 { seenShare += 1 }
        if own.contains(where: { hypot($0.x - f.x, $0.z - f.z) < 11 && ($0.target == f.id || f.target == $0.id) }) { close[f.id, default: 0] += 1.0 / 60 } else { close[f.id] = 0 }
        if close[f.id]! > 2, sight.views[f.id].level < 0.75 { late += 1.0 / 60 }
      }
      for i in was.indices where sight.views[i].seen != was[i] { was[i].toggle(); flicker += 1 }
      if frame % 97 == 0 {
        probes += 1
        for v in sight.views where !v.drawn {
          guard let s = v.sound else { continue }
          let f = truth.figures[v.id], gap = hypot(s.x - f.x, s.z - f.z)
          heardOnly += 1
          if gap < 2 || gap > s.spread + 25 { stray += 1 }
        }
        let dark = Set(truth.figures.filter { $0.attacker != attacker && !sight.views[$0.id].drawn }.map(\.id))
        var other = truth
        for i in dark {
          let f = other.figures[i]
          (other.figures[i].x, other.figures[i].z, other.figures[i].y, other.figures[i].hp) = (f.x + 9, f.z - 7, f.y + 3, f.hp * 0.5)
          (other.figures[i].fighting, other.figures[i].lastShot, other.figures[i].routed, other.figures[i].inside, other.figures[i].speed) = (true, truth.time, true, 1, 3)
          other.figures[i].target = own.first?.id
        }
        for f in truth.figures where f.attacker != attacker && sight.views[f.id].drawn && !sight.views[f.id].sure {
          (other.figures[f.id].kind, other.figures[f.id].people, other.figures[f.id].morale, other.figures[f.id].fatigue) = (2, .orcs, 0.1, 0.9)
          unsure += 1
        }
        if !attacker {
          let near = { (l: Siege.Ladder) in truth.figures.contains { $0.attacker && sight.views[$0.id].drawn && hypot($0.x - l.at.x, $0.z - l.at.z) < 25 } }
          rungs += truth.ladders.count
          rungsShown += shown.ladders.count
          rungsAlone += truth.ladders.filter { l in shown.ladders.contains(l) && !near(l) }.count
          let live = Set(truth.ladders.filter { l in shown.ladders.contains(l) }.map(\.id))
          for i in other.ladders.indices where !live.contains(other.ladders[i].id) { (other.ladders[i].raised, other.ladders[i].health) = (0.5, 0.1) }
        }
        for i in other.engines.indices where other.engines[i].attacker != attacker && !shown.engines.contains(other.engines[i]) {
          (other.engines[i].health, other.engines[i].at) = (0.1, Site.Spot(other.engines[i].at.x + 9, other.engines[i].at.z))
        }
        if !attacker {
          for l in shown.ladders where sight.trace(ladder: l.id)?.fade ?? 0 > 0 && !truth.ladders.contains(where: { $0.id == l.id }) {
            twins += shown.ladders.filter { o in sight.liveLadders.contains(o.id) && o.wall == l.wall && hypot(o.at.x - l.at.x, o.at.z - l.at.z) < 7 }.count
          }
          if sight.liveLadders != Set(shown.ladders.filter { sight.trace(ladder: $0.id)?.fade == 0 }.map(\.id)) { worn += 1 }
        }
        for l in shown.ladders {
          if attacker {
            ownLadders += 1
            if sight.trace(ladder: l.id) != nil || !truth.ladders.contains(l) { worn += 1 }
            continue
          }
          guard let trace = sight.trace(ladder: l.id) else { worn += 1; continue }
          let age = truth.time - trace.seenAt
          if trace.fade > 0 { ghosts += 1 }
          if age > 241 || trace.fade > 0 && abs(trace.fade - min(1, age / 60)) > 0.02 { worn += 1 }
        }
        for e in shown.engines where e.attacker != attacker {
          guard let trace = sight.trace(engine: e.id) else { worn += 1; continue }
          let age = truth.time - trace.seenAt
          guns += 1
          if trace.fade > 0 { gunGhosts += 1 }
          if age > 481 || trace.fade > 0 && abs(trace.fade - min(1, age / 120)) > 0.02 { worn += 1 }
        }
        let again = sight.veil(other)
        if again.ladders != shown.ladders { leaks["ladders", default: 0] += 1 }
        if again.figures != shown.figures { leaks["figures", default: 0] += 1 }
        if again.engines != shown.engines { leaks["engines", default: 0] += 1 }
        for f in shown.figures where dark.contains(f.id) && (f.shown || f.fighting || f.target != nil || f.lastShot > -99 || f.speed != 0) { leaks["traits", default: 0] += 1 }
        for f in shown.figures { if let t = f.target, dark.contains(t) { leaks["targets", default: 0] += 1 } }
        var moved = Array(crowd.soldiers)
        for i in moved.indices where dark.contains(Int(moved[i].company)) {
          moved[i].x += 9
          moved[i].vx = 4
          moved[i].stride += 1
          moved[i].action = 3
        }
        moved.withUnsafeBufferPointer { p in
          let next = sight.veil(p)
          for i in men.indices where !same(men[i], next[i]) { leaks["soldiers", default: 0] += 1 }
        }
        for s in men where s.opponentIndex >= 0 && men[Int(s.opponentIndex)].y < -400 { leaks["opponents", default: 0] += 1 }
        for e in sight.veil(crowd.events) where dark.contains(Int(e.company)) { leaks["blows", default: 0] += 1 }
      }
    }
let met = Set(sight.veil(after).engines.filter { sight.trace(engine: $0.id)?.fade == 0 }.map(\.id)), foreign = Set(after.engines.filter { $0.attacker != attacker }.map(\.id))
    for x in sight.veil(after).shells where foreign.contains(x.engine) && !met.contains(x.engine) { leaks["shells", default: 0] += 1 }
    for e in sight.veil(news) {
      if e.kind == .volley, e.source == .shell { if e.side != attacker, e.target >= 0, !met.contains(e.target) { leaks["launch", default: 0] += 1 } else { launches += 1 }; continue }
      if e.kind == .captain || e.kind == .engine { continue }
      if sight.views.indices.contains(e.unit), !sight.views[e.unit].heard { leaks["news", default: 0] += 1 }
      if e.kind == .volley, sight.views.indices.contains(e.target), !sight.views[e.target].heard { leaks["aim", default: 0] += 1 }
    }
  }
  let s = spent.sorted(), v = veiled.sorted()
  print("own ladders shown live \(ownLadders), ladders remembered \(ghosts), enemy engines shown \(guns), remembered \(gunGhosts)"); print("unsure probes", unsure); if !attacker { print("ladders: there \(rungs), shown \(rungsShown), shown live with no drawn enemy near \(rungsAlone)") }; print(String(format: "%@ night, %.0f s: enemy seen %.0f%% of company time, %d gained or lost a company, men appearing %d, vanishing %d", who, siege.clock, 100 * seenShare / max(1, total), flicker, gained, lost))
  print(String(format: "  look median %.3f ms p99 %.3f max %.3f; veil median %.3f ms p99 %.3f", s[s.count / 2], s[s.count * 99 / 100], s.last!, v[v.count / 2], v[v.count * 99 / 100]))
  check(late < 0.5, "\(who): nearest fighting is always visible (\(late) company seconds without)")
  check(heardOnly > 0 && stray * 10 <= heardOnly, "\(who): sound gives a rough place, never the exact one (\(heardOnly) heard, \(stray) stray)")
  check(back == 0, "\(who): a ladder seen to end does not come back (\(felled) ended while shown, \(unseenEnds) of them unseen and kept as a memory, \(back) back)")
  check(twins == 0, "\(who): no remembered ladder stands inside a new one (\(twins))")
  check(worn == 0, "\(who): remembered ladders and engines fade and are forgotten in time (\(worn) wrong)")
  check(jump < 0.13, "\(who): no jump between pictures (\(jump))")
  check(probes > 20 && leaks.isEmpty, "\(who): nothing leaks in \(probes) probes and \(launches) launches \(leaks)")
}

@main struct SightCheck {
  static func main() {
    let mode = CommandLine.arguments.dropFirst().first ?? "rules"
    let length = Double(CommandLine.arguments.dropFirst(2).first ?? "600") ?? 600
    let seed = UInt64(CommandLine.arguments.dropFirst(3).first ?? "7") ?? 7
    switch mode {
    case "attacker": night(attacker: true, seed: seed, length: length)
    case "defender": night(attacker: false, seed: seed, length: length)
    default:
      rules()
      endings()
    }
    exit(failures == 0 ? 0 : 1)
  }
}

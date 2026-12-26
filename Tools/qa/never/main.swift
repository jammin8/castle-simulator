import Foundation

let jobs: [(Siege.Job, String)] = [(.hold, "hold"), (.march, "march"), (.ram, "ram"), (.sap, "sap"), (.scale, "scale"), (.storm, "storm"), (.shoot, "shoot"), (.rest, "rest"), (.repair, "repair"), (.shield, "shield"), (.flee, "flee"), (.garrison, "garrison"), (.burn, "burn"), (.demolish, "demolish"), (.loophole, "loophole"), (.dig, "dig")]

func play(_ seed: UInt64, attacker: Bool, full: Bool, control: Bool) -> [String: Any] {
  var sky: Weather?
  let made = Muster(seed: seed, attacker: attacker, difficulty: 1, sky: { sky!.state })
  sky = Weather(seed: made.plan.start.seed, length: made.plan.start.tuning.length, storm: made.plan.start.storm)
  let s = full ? made.siege : Siege(made.plan.start)
  s.spectating = true
  let began = Date()
  var kinds = [String: Int](), creatures = [String: Int](), work = [String: Double]()
  var falls: [[String: Any]] = [], houses: [[String: Any]] = [], engines: [[String: Any]] = []
  var weakest = s.night.gates, lowest = s.night.places.map(\.standing), hottest = s.night.places.map(\.fire)
  var health = Dictionary(uniqueKeysWithValues: s.night.engines.map { ($0.id, $0.health) }), owner = Dictionary(uniqueKeysWithValues: s.night.engines.map { ($0.id, $0.attacker) })
  var pressed = [Int: Double](), torn = [Int: Double](), court: Double?, terrace: Double?, ward: Double?, ladders = 0, held = Set<Int>(), raised = Set<Int>()
  var state = s.night.gates, whole = Site.gates.map { made.masonry.masonry.gate($0.id)?.integrity ?? 1 }
  var blows = [[String: Double]](repeating: [:], count: Site.gates.count), scorched = 999.0, asked = false, answer = "-"
  let last = control ? 2400.0 : 3600
  while s.winner == nil, s.clock < last {
    if control, !asked, s.clock >= 60 {
      let barn = Site.buildings[0].at
      func far(_ id: Int) -> Double { hypot(s.units[id].x - barn.x, s.units[id].z - barn.z) }
      let men = s.night.companies.filter { $0.attacker && s.units[$0.id].hp > 0 }.map(\.id)
      if let near = men.min(by: { far($0) < far($1) }) {
        asked = true
        let sent = s.send(.companies([near], .burn(0)), for: true) != nil
        answer = "\(sent ? "sent" : "refused") at \(Int(s.clock)) s, \(men.count) companies there, nearest \(Int(far(near))) m"
      }
    }
    for _ in 0..<6 {
      s.tick()
      var struck = Set<Int>()
      #if BEASTS
      for e in made.beasts.drain() where full {
        creatures["\(e.kind)", default: 0] += 1
        if e.kind == .gateHit, case .gate(let g)? = e.target { struck.insert(g) }
        if e.kind == .scorch { scorched = min(scorched, Site.buildings.map { hypot($0.at.x - e.position.x, $0.at.z - e.position.z) - $0.width / 2 }.min()!) }
      }
      #endif
      guard full else { continue }
      for g in state.indices where s.night.gates[g] != state[g] {
        state[g] = s.night.gates[g]
        let now = made.masonry.masonry.gate(g)?.integrity ?? 1
        if now < whole[g] {
          let crew = s.night.companies.contains { $0.attacker && $0.job == .ram && s.units[$0.id].hp > 0 && hypot(s.units[$0.id].x - Site.gates[g].at.x, s.units[$0.id].z - Site.gates[g].at.z) < 12 }
          blows[g][struck.contains(g) ? "creature" : crew ? "crew" : s.night.scorch.gates[g] < 1 ? "fire" : "other", default: 0] += whole[g] - now
        }
        whole[g] = now
      }
    }
    sky!.step(s.clock - sky!.elapsed)
    let minute = (s.clock / 6).rounded() / 10
    for e in s.drain() {
      kinds["\(e.kind)", default: 0] += 1
      let source = e.source.map { "\($0)" } ?? "-"
      switch e.kind {
      case .break:
        var cause = source
        if full, e.gate >= 0 {
          let left = made.masonry.masonry.gate(e.gate)?.integrity ?? 0
          cause = left > 0 ? "unbarred" : blows[e.gate].max { $0.value < $1.value }?.key ?? "unknown"
        }
        falls.append(["gate": e.gate, "section": e.section, "minute": minute, "source": cause, "blows": e.gate >= 0 ? blows[e.gate] : [:]])
        if e.gate >= 0 { blows[e.gate] = [:] }
      case .fire where e.building >= 0: houses.append(["house": e.building, "what": "fire", "minute": minute])
      case .building where e.amount >= 1: houses.append(["house": e.building, "what": "lost", "minute": minute, "fire": s.night.places[e.building].fire, "burnt": hottest[e.building]])
      case .building: held.insert(e.building)
      case .engine: engines.append(["engine": e.target, "attacker": e.side, "minute": minute, "scorch": s.night.scorch.engines[e.target] ?? 1])
      default: break
      }
    }
    for g in weakest.indices { weakest[g] = min(weakest[g], s.night.gates[g]) }
    for b in lowest.indices { lowest[b] = min(lowest[b], s.night.places[b].standing); hottest[b] = max(hottest[b], s.night.places[b].fire) }
    for e in s.night.engines {
      health[e.id] = min(health[e.id] ?? 1, e.health)
      owner[e.id] = e.attacker
      guard e.health > 0 else { continue }
      let near = s.units.filter { $0.hp > 0 && !s.night.companies[$0.id].gone && !s.night.companies[$0.id].routed && $0.attacker != e.attacker && hypot($0.x - e.at.x, $0.z - e.at.z) < 9 }.count
      if near > 0 {
        pressed[e.id, default: 0] += 6 / Siege.rate
        let own = s.units.contains { $0.hp > 0 && !s.night.companies[$0.id].gone && !s.night.companies[$0.id].routed && $0.attacker == e.attacker && hypot($0.x - e.at.x, $0.z - e.at.z) < 11 }
        if !own { torn[e.id, default: 0] += 6 / Siege.rate }
      }
    }
    for c in s.night.companies where !c.gone && s.units[c.id].hp > 0 {
      if let name = jobs.first(where: { $0.0 == c.job })?.1 { work[(c.attacker ? "A " : "D ") + name, default: 0] += 6 / Siege.rate / 60 }
      guard c.attacker else { continue }
      let u = s.units[c.id], ring = Siege.ring(Site.Spot(u.x, u.z))
      if ring >= 1, ward == nil { ward = minute }
      if ring >= 2, terrace == nil { terrace = minute }
      if ring >= 3 || (abs(u.x) < 18 && u.z < -60 && u.z > -82), court == nil { court = minute }
    }
    for l in s.night.ladders where l.up { raised.insert(l.id) }
    ladders = max(ladders, s.night.ladders.filter(\.up).count)
  }
  return [
    "seed": Int(seed), "seat": attacker ? "A" : "D", "full": full, "winner": s.winner.map { $0 ? "A" : "D" } ?? "-", "ending": s.night.ending.map { "\($0)" } ?? "-", "minutes": s.clock / 60,
    "falls": falls, "houses": houses, "engines": engines, "gates": weakest, "standing": lowest, "burning": hottest,
    "health": health.sorted { $0.key < $1.key }.map { ["engine": $0.key, "attacker": owner[$0.key] ?? true, "lowest": $0.value, "pressed": pressed[$0.key] ?? 0, "torn": torn[$0.key] ?? 0] as [String: Any] },
    "ward": ward ?? -1, "terrace": terrace ?? -1, "court": court ?? -1, "ladders": raised.count, "together": ladders, "held": held.sorted(), "line": s.night.line,
    "kinds": kinds, "beasts": creatures, "work": work, "captains": s.night.captains.filter { !$0.alive }.count, "answer": answer, "scorched": scorched, "took": Date().timeIntervalSince(began),
  ]
}

let words = CommandLine.arguments
guard words.count >= 4, let from = UInt64(words[1]), let to = UInt64(words[2]), let step = UInt64(words[3]), from <= to, step > 0 else {
  print("usage: never <first seed> <last seed> <step> [A|D] [full|bare|burn]")
  exit(64)
}
let seat = words.count < 5 || words[4] == "A", full = words.count < 6 || words[5] != "bare", control = words.count > 5 && words[5] == "burn"
for seed in stride(from: from, through: to, by: Int(step)) {
  let line = try! JSONSerialization.data(withJSONObject: play(seed, attacker: seat, full: full, control: control), options: [.sortedKeys])
  print(String(decoding: line, as: UTF8.self))
  fflush(stdout)
}

import Foundation
@testable import vesper

enum Tale {
  static func part(_ x: Double, _ z: Double) -> Int {
    if abs(x) < 18, z < -60, z > -82 { return 3 }
    if z <= -44, z > -96, abs(x) < 50 { return 2 }
    if z < -3, z > -40, abs(x) < 44 - z * 0.2 - 2 { return 1 }
    return 0
  }

  static func run() {
    for seed in (Stand.flag("seeds") ?? "\(Int(Stand.number("seed", 7)))").split(separator: ",").compactMap({ UInt64($0) }) { one(seed) }
  }

  static func one(_ seed: UInt64) {
    var start = Siege.Start()
    start.attacker = Stand.flag("defend") == nil
    start.difficulty = Int(Stand.number("difficulty", 1))
    start.seed = seed
    #if SEED
    start.options.orderDelay = 0
    #endif
    #if MUSTER
    var sky = Weather(seed: start.seed, length: start.tuning.length)
    let made = Muster(seed: start.seed, attacker: start.attacker, difficulty: start.difficulty, ground: { Double(groundHeight(Float($0), Float($1))) }, sky: { sky.state })
    let s = made.siege
    sky = Weather(seed: s.start.seed, length: s.start.tuning.length, storm: s.start.storm)
    var beasts = [String: Int](), acts = [Int: Beasts.Act]()
    #else
    let s = Siege(start)
    #endif
    s.spectating = true
    let path = (Stand.flag("out") ?? "/tmp/tale") + "-\(seed).csv"
    var out = "", kinds = [String: Int]()
    func side(_ a: Bool) -> String { a ? "Ember" : "Tide" }
    var next = 0.0, first = [Int: (Double, Int)](), there = [Int: Double](), most = [Int: Int]()
    while s.winner == nil, s.clock < 3600 {
      for _ in 0..<6 { s.tick() }
      #if MUSTER
      sky.step(s.clock - sky.elapsed)
      for e in made.beasts.drain() {
        beasts["\(e.kind)", default: 0] += 1
        out += "beast \(e.kind),\(String(format: "%.1f", s.clock)),\(Beasts.roster[e.beast].name),\(String(format: "%.1f,%.1f,%.1f,%.0f", e.position.x, e.position.y, e.position.z, e.energy))\n"
      }
      for b in made.beasts.poses(at: s.clock) where acts[b.id] != b.act {
        acts[b.id] = b.act
        out += "act \(b.act),\(String(format: "%.1f", s.clock)),\(Beasts.roster[b.id].name),\(String(format: "%.1f,%.1f,%.1f", b.position.x, b.position.y, b.position.z)),\(b.visible ? 1 : 0)\n"
      }
      #endif
      for e in s.drain() {
        let name = "\(e.kind)"
        kinds[name, default: 0] += 1
        if e.kind != .volley || e.source == .shell {
          let y = e.y != 0 ? e.y : Double(groundHeight(Float(e.x), Float(e.z)))
          let src = e.source.map { "\($0)" } ?? "-"
          out += "\(name),\(String(format: "%.1f", e.time)),\(side(e.side)),\(e.unit),\(e.target),\(e.gate),\(e.section),\(e.zone),\(e.building),\(String(format: "%.1f,%.1f,%.1f,%.3f", e.x, y, e.z, e.amount)),\(src)\n"
        }
      }
      for u in s.units where u.attacker && u.hp > 0 && !s.night.companies[u.id].gone {
        let where_ = Tale.part(u.x, u.z)
        guard where_ > 0 else { continue }
        if first[where_] == nil { first[where_] = (s.clock, u.id); out += "reach,\(String(format: "%.1f", s.clock)),\(where_),\(u.id)\n" }
        there[where_, default: 0] += 6 / Siege.rate
      }
      for p in 1...3 {
        let n = s.units.filter { $0.attacker && $0.hp > 0 && !s.night.companies[$0.id].gone && Tale.part($0.x, $0.z) == p }.count
        most[p] = max(most[p] ?? 0, n)
      }
      if s.clock >= next {
        next += 30
        let up = s.units.filter { $0.hp > 0 }, c = s.night.captains.filter { $0.alive }.count
        out += "state,\(String(format: "%.1f", s.clock)),-,\(up.filter { $0.attacker }.count),\(up.filter { !$0.attacker }.count),\(s.night.gates.filter { $0 <= 0 }.count),\(s.night.sections.filter { $0 <= 0 }.count),\(c),\(s.night.ladders.filter { $0.up }.count),\(s.survivors(true)),\(s.survivors(false)),0,0,-\n"
      }
    }
    try? out.write(toFile: path, atomically: true, encoding: .utf8)
    say("TALE seed \(start.seed) winner \(s.winner.map(side) ?? "none") at \(Int(s.clock)) s;", kinds.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    say("  COURT:", (1...3).map { p in
      let name = ["", "the lower ward", "the terrace", "the keep court"][p]
      guard let f = first[p] else { return "nobody ever reached \(name)" }
      return String(format: "%@ first at %.1f min by company %d, at most %d companies at once, %.0f company-minutes", name, f.0 / 60, f.1, most[p] ?? 0, (there[p] ?? 0) / 60)
    }.joined(separator: "; "))
    let gates = s.night.gates.map { String(format: "%.2f", $0) }.joined(separator: " "), walls = s.night.sections.filter { $0 <= 0 }.count
    say("  gates left \(gates); wall sections down \(walls); men left Ember \(s.survivors(true)) Tide \(s.survivors(false))")
    #if MUSTER
    say("  BEASTS", beasts.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    #endif
  }
}

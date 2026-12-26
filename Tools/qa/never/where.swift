import Foundation

func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }

func play(_ seed: UInt64, attacker: Bool, watching: Bool, smoke: Bool = false) {
  var sky: Weather?
  #if LEAD
  var past = Nightfall.History()
  if smoke { past.begin(Muster.plan(seed: seed, attacker: false, difficulty: 1, beginning: 0, history: past, watching: false)) }
  let plan = Muster.plan(seed: seed, attacker: attacker, difficulty: 1, beginning: 0, history: past, watching: watching), ways = Prelude.beginnings(attacker)
  let lead = Prelude(attacking: attacker, difficulty: 1, seed: seed, beginning: ways.first?.id, night: plan.start)
  lead.wait(); lead.advance()
  let made = Muster(plan, start: lead.siege(), sky: { sky!.state })
  #else
  let made = Muster(seed: seed, attacker: attacker, difficulty: 1, watching: watching, sky: { sky!.state })
  #endif
  sky = Weather(seed: made.siege.start.seed, length: made.siege.start.tuning.length, storm: made.siege.start.storm)
  let s = made.siege
  s.spectating = true
  var minute = 0, melee = [Int: Double](), shots = [Int: Int](), last = [Int: Double](), old = [Int: Site.Spot](), begin = s.clock
  var falls: [[String: Any]] = [], walked = [Int: Double](), here = [Int: Site.Spot]()
  var pairs = [String: (Double, Double, Double)](), jobs = [Int: [String: Double]]()
  var tens = 0, touch = [Int]()
  func out(_ d: [String: Any]) { print(String(decoding: try! JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]), as: UTF8.self)) }
  while s.winner == nil, s.clock < 3600 {
    for _ in 0..<6 { s.tick(); sky!.step(s.clock - sky!.elapsed) }
    let dt = 6 / Siege.rate
    var now = Set<Int>()
    defer { if Int(s.clock / 10) > tens { tens = Int(s.clock / 10); touch.append(now.count) } }
    for e in s.drain() where e.kind == .break {
      falls.append(["gate": e.gate, "section": e.section, "minute": round1(s.clock / 60), "source": e.source.map { "\($0)" } ?? "-", "where": e.gate >= 0 ? Site.gates[e.gate].name : "section \(e.section)"])
    }
    for u in s.units where u.hp > 0 && !s.night.companies[u.id].gone {
      let c = s.night.companies[u.id], p = Site.Spot(u.x, u.z)
      if let h = here[u.id] { walked[u.id, default: 0] += hypot(h.x - p.x, h.z - p.z) }
      here[u.id] = p
      jobs[u.id, default: [:]]["\(c.job)", default: 0] += dt
      if u.lastShot > (last[u.id] ?? -100) { shots[u.id, default: 0] += 1; last[u.id] = u.lastShot }
      if u.kind != 1, let t = u.target, s.units[t].hp > 0 {
        let v = s.units[t], d = s.night.companies[t]
        if hypot(v.x - u.x, v.z - u.z) < Siege.reach, (c.perch == nil) == (d.perch == nil) {
          melee[u.id, default: 0] += dt; melee[t, default: 0] += s.units[t].kind == 1 ? dt : 0; now.insert(u.id); now.insert(t)
          let k = "\(min(u.id, t))-\(max(u.id, t))", n = pairs[k] ?? (0, 0, 0)
          pairs[k] = (n.0 + (v.kind == 1 ? dt : dt / 2), (u.x + v.x) / 2, (u.z + v.z) / 2)
        }
      }
    }
    guard Int(s.clock / 60) > minute || s.winner != nil else { continue }
    minute += 1
    var rows: [[String: Any]] = []
    for c in s.night.companies where s.units[c.id].hp > 0 || c.gone {
      let u = s.units[c.id], p = Site.Spot(u.x, u.z)
      if c.gone || c.absent > s.clock { rows.append(["id": c.id, "A": c.attacker, "wing": c.wing, "gone": true]); continue }
      let foes = s.units.filter { $0.hp > 0 && $0.attacker != u.attacker && !s.night.companies[$0.id].gone && s.night.companies[$0.id].absent <= s.clock }
      let near = foes.min { hypot($0.x - u.x, $0.z - u.z) < hypot($1.x - u.x, $1.z - u.z) }
      let known = s.night.contacts[c.attacker ? 0 : 1].contains { $0.id == near?.id }
      let was = old[c.id] ?? p
      old[c.id] = p
      rows.append([
        "id": c.id, "A": c.attacker, "wing": c.wing, "x": round1(u.x), "z": round1(u.z), "ring": Siege.ring(p), "hp": round1(u.hp * 100), "kind": "\(c.people)", "job": "\(c.job)", "jobs": jobs[c.id] ?? [:], "aim": c.aim.map { "\($0)" } ?? "-",
        "goal": round1(hypot(c.goal.x - u.x, c.goal.z - u.z)), "stuck": c.stuck, "path": c.path.count, "routed": c.routed, "perch": c.perch ?? -1, "morale": round1(c.morale * 100), "fatigue": round1(u.fatigue * 100), "inside": c.inside ?? -1,
        "walked": round1(walked[c.id] ?? 0), "net": round1(hypot(was.x - p.x, was.z - p.z)), "melee": round1(melee[c.id] ?? 0), "shots": shots[c.id] ?? 0,
        "foe": near?.id ?? -1, "far": near.map { round1(hypot($0.x - u.x, $0.z - u.z)) } ?? 999, "foering": near.map { Siege.ring(Site.Spot($0.x, $0.z)) } ?? -1, "foeperch": near.map { s.night.companies[$0.id].perch ?? -1 } ?? -1, "known": known,
        "intent": s.night.wings.first { $0.id == c.wing }.map { "\($0.intent.aim) \($0.intent.posture)" } ?? "-",
      ])
    }
    out(["seed": Int(seed), "seat": watching ? "W" : attacker ? "A" : "D", "minute": minute, "rows": rows, "falls": falls, "open": s.night.gates.indices.filter { s.night.gates[$0] <= 0 }, "pairs": pairs.map { ["who": $0.key, "s": round1($0.value.0), "x": round1($0.value.1), "z": round1($0.value.2), "ring": Siege.ring(Site.Spot($0.value.1, $0.value.2))] as [String: Any] }, "touch": touch, "line": s.night.line, "clock": s.clock])
    melee = [:]; shots = [:]; walked = [:]; pairs = [:]; jobs = [:]; touch = []
  }
  out(["seed": Int(seed), "seat": watching ? "W" : attacker ? "A" : "D", "end": s.winner.map { $0 ? "attackers" : "defenders" } ?? "-", "ending": s.night.ending.map { "\($0)" } ?? "-", "falls": falls, "minutes": round1(s.clock / 60), "from": begin])
}

setvbuf(stdout, nil, _IOLBF, 0)
let w = CommandLine.arguments
play(UInt64(w[1])!, attacker: w[2] != "D", watching: w[2] == "W", smoke: w[2] == "S")

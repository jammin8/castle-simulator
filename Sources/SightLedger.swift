import Foundation

enum SightThing: Equatable, Sendable { case gate(Int), section(Int), building(Int), path(Int), company(Int) }

struct SightFact: Codable, Equatable, Sendable {
  var value = 1.0
  var x = 0.0
  var z = 0.0
  var seenAt = 0.0
  var rough = false
  func age(_ now: Double) -> Double { max(0, now - seenAt) }
  func trust(_ now: Double) -> Double { max(0, 1 - age(now) / SightLedger.memory) }
}

struct SightGlimpse: Equatable, Sendable {
  let attacker: Bool
  let gate: Int
  let exact: Bool
}

struct SightGate {
  var id: Int
  var x: Double
  var z: Double
  var secret = false
  var watched = false
  var admits: (SightLedger.Eye) -> Bool = { _ in true }
  var reads: (SightLedger.Eye) -> Bool = { _ in true }
}

struct SightLedger: Codable, Equatable, Sendable {
  struct Eye: Sendable {
    var x: Double
    var z: Double
    var y: Double
  }

  struct Truth: Sendable {
    var sections = [Double]()
    var buildings = [Double]()
    var paths = [Double]()
  }

  static let reach = 60.0
  static let detail = 25.0
  static let memory = 90.0

  let attacker: Bool
  private var sections: [SightFact]
  private var buildings: [SightFact]
  private var paths: [SightFact]
  private var companies: [SightFact?]

  init(attacker: Bool, companies count: Int) {
    self.attacker = attacker
    sections = Siege.sections.map { SightFact(x: $0.at.x, z: $0.at.z) }
    buildings = Site.buildings.map { SightFact(x: $0.at.x, z: $0.at.z) }
    paths = Site.zones.map { SightFact(value: 0, x: $0.at.x, z: $0.at.z) }
    companies = [SightFact?](repeating: nil, count: count)
  }

  func fits(_ other: SightLedger) -> Bool {
    sections.count == other.sections.count && buildings.count == other.buildings.count && paths.count == other.paths.count && companies.count == other.companies.count
  }

  func known(_ thing: SightThing) -> SightFact? {
    switch thing {
    case .gate: nil
    case .section(let i): sections.indices.contains(i) ? sections[i] : nil
    case .building(let i): buildings.indices.contains(i) ? buildings[i] : nil
    case .path(let i): paths.indices.contains(i) ? paths[i] : nil
    case .company(let i): companies.indices.contains(i) ? companies[i] : nil
    }
  }

  mutating func tell(_ thing: SightThing, _ fact: SightFact) {
    if let old = known(thing), old.seenAt > fact.seenAt { return }
    switch thing {
    case .section(let i) where sections.indices.contains(i): sections[i] = fact
    case .building(let i) where buildings.indices.contains(i): buildings[i] = fact
    case .path(let i) where paths.indices.contains(i): paths[i] = fact
    case .company(let i) where companies.indices.contains(i): companies[i] = fact
    default: break
    }
  }

  mutating func forget(company: Int) {
    if companies.indices.contains(company) { companies[company] = nil }
  }

  mutating func look(_ now: Double, _ eyes: [Eye], _ truth: Truth, line: (Eye, Double, Double) -> Bool) {
    func see(_ facts: inout [SightFact], _ values: [Double]) {
      for i in facts.indices where values.indices.contains(i) {
        let x = facts[i].x, z = facts[i].z
        var best = Self.reach
        for e in eyes {
          let d = hypot(e.x - x, e.z - z)
          if d < best, d < 6 || line(e, x, z) { best = d }
        }
        guard best < Self.reach else { continue }
        let exact = best < Self.detail, v = values[i]
        facts[i].value = exact ? v : v <= 0 ? 0 : v < 0.6 ? 0.5 : 1
        (facts[i].seenAt, facts[i].rough) = (now, !exact)
      }
    }
    see(&sections, truth.sections)
    see(&buildings, truth.buildings)
    see(&paths, truth.paths)
  }

  static func glimpses(_ attacker: Bool, _ eyes: [Eye], _ gates: [SightGate], line: (Eye, Double, Double) -> Bool) -> [SightGlimpse] {
    gates.sorted { $0.id < $1.id }.compactMap { g in
      if g.secret { return nil }
      var seen = false
      for e in eyes where g.admits(e) {
        let d = hypot(e.x - g.x, e.z - g.z)
        guard d < 6 || d < reach && line(e, g.x, g.z) else { continue }
        seen = true
        if d < detail, g.reads(e) { return SightGlimpse(attacker: attacker, gate: g.id, exact: true) }
      }
      if g.watched, !attacker { return SightGlimpse(attacker: attacker, gate: g.id, exact: true) }
      return seen ? SightGlimpse(attacker: attacker, gate: g.id, exact: false) : nil
    }
  }
}

final class SightBook: SiegeModule {
  private struct Save: Codable { var sides: [SightLedger] }

  private let count: Int
  var gate: ((Int, Bool) -> SightFact?)?
  private var sides: [SightLedger]

  init(companies count: Int) {
    self.count = count
    sides = Self.fresh(count)
  }

  private static func fresh(_ count: Int) -> [SightLedger] {
    [true, false].map { SightLedger(attacker: $0, companies: count) }
  }

  subscript(attacker: Bool) -> SightLedger { sides[attacker ? 0 : 1] }

  func known(_ thing: SightThing, by attacker: Bool) -> SightFact? {
    if case .gate(let i) = thing { return gate?(i, attacker) }
    return self[attacker].known(thing)
  }

  func tell(_ attacker: Bool, _ thing: SightThing, _ fact: SightFact) { sides[attacker ? 0 : 1].tell(thing, fact) }

  func forget(company: Int, by attacker: Bool) { sides[attacker ? 0 : 1].forget(company: company) }

  func look(_ attacker: Bool, _ now: Double, _ eyes: [SightLedger.Eye], _ truth: SightLedger.Truth, line: (SightLedger.Eye, Double, Double) -> Bool) {
    sides[attacker ? 0 : 1].look(now, eyes, truth, line: line)
  }

  func copy() -> SightBook {
    let c = SightBook(companies: count)
    c.sides = sides
    c.gate = gate
    return c
  }

  func restart() { sides = Self.fresh(count) }

  func save() -> Data? {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return try? encoder.encode(Save(sides: sides))
  }

  func resume(_ data: Data) {
    guard let saved = try? JSONDecoder().decode(Save.self, from: data), saved.sides.count == 2, saved.sides[0].attacker, !saved.sides[1].attacker,
          zip(saved.sides, Self.fresh(count)).allSatisfy({ $0.fits($1) }) else {
      restart()
      return
    }
    sides = saved.sides
  }
}

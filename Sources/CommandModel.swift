import Foundation

#if canImport(CoreGraphics)
  import CoreGraphics
#endif

let lanes = ["West", "Crown", "East"]

struct Aimed: Equatable {
  enum Thing: Equatable { case ground, foe(Int), gate(Int), section(Int), building(Int), keep }
  var thing: Thing
  var x: Double
  var y = 0.0
  var z: Double
  var tower = false
  var spot: Site.Spot { Site.Spot(x, z) }
}

struct Offer: Equatable {
  var title: String
  var line: String
  var refusal: String?
  var enabled: Bool { refusal == nil }
}

struct Wish {
  enum Kind: Equatable { case go, attack, smash, hold, back, enter, fire }
  var id: Int
  var kind: Kind
  var wing: Int
  var companies: [Int]
  var aim: Aimed
  var place: String
  var sent = [Int: Int]()
  var stays = Set<Int>()
  var posts = [Int: Site.Spot]()
  var sentAt: Double
  var due: Double
  var openAt: Double?
  var calmAt: Double
  var goal: Site.Spot
  var chasedAt: Double
  var mass = 0.0
  var health = 1.0
  var gainAt = 0.0
  var order = 0
  var line = ""
  var left = [Int: Site.Spot]()
  var ranged = false
  var asked = false
  var torn = false
  var force = [Int: Double]()
  var again = Set<Int>()
  var seats = [Int: Site.Spot]()
}

struct Scheme {
  struct Part {
    var wing: Int
    var word: String
    var intent: Siege.Intent
    var own = false
  }
  var wing: Int
  var line: String
  var parts: [Part]

  static func all(_ attacker: Bool) -> [Scheme] {
    func part(_ wing: Int, _ word: String, _ aim: Siege.Aim, _ posture: Siege.Posture, via: [Int] = [], bold: Bool = false, dark: Bool = false) -> Part {
      Part(wing: wing, word: word, intent: Siege.Intent(aim: aim, posture: posture, via: via, manner: bold ? .bold : .steady, torches: dark ? .dark : .some))
    }
    return attacker ? [
      Scheme(wing: 0, line: "Two wings straight at the Crown gate, while Coil keeps the East gate busy.", parts: [
        part(0, "Storm", .gate(1), .assault, bold: true), part(1, "Storm", .gate(1), .assault),
        part(2, "Keep them busy", .gate(2), .feint), part(3, "Wait", .zone(0), .hold),
      ]),
      Scheme(wing: 1, line: "Stay by the engines and let the stones work first. Nobody storms yet.", parts: [
        part(0, "Wait", .zone(1), .hold), part(1, "Guard the engines", .zone(2), .hold),
        part(2, "Keep them busy", .gate(2), .feint), part(3, "Wait", .zone(3), .hold),
      ]),
      Scheme(wing: 3, line: "Round the west side in the dark. Some won't get over the rock.", parts: [
        part(0, "Keep them busy", .gate(1), .feint), part(1, "Guard the engines", .zone(2), .hold),
        part(2, "Go round, no lights", .gate(3), .assault, dark: true), part(3, "Go round, no lights", .gate(3), .assault, dark: true),
      ]),
    ] : [
      Scheme(wing: 7, line: "Every wing holds a gate. Nobody left over.", parts: [
        part(4, "Hold", .gate(0), .hold), part(5, "Hold", .gate(2), .hold), part(6, "Hold", .gate(4), .hold), part(7, "Hold", .gate(1), .hold),
      ]),
      Scheme(wing: 5, line: "Give up the lower yards and shoot into them from above.", parts: [
        part(4, "Hold", .gate(6), .hold), part(5, "Shoot into the yard", .gate(7), .hold), part(6, "Hold", .gate(4), .hold), part(7, "Wait", .zone(18), .hold),
      ]),
      Scheme(wing: 4, line: "Out of the gate, at their engines. Orrel's wing pays for it.", parts: [
        part(4, "Strike", .zone(2), .assault, bold: true), part(5, "Hold", .gate(2), .hold), part(6, "Hold", .gate(0), .hold), part(7, "Hold", .gate(1), .hold),
      ]),
    ]
  }
}

struct Will: Equatable {
  var id: Int
  var wing: Int
  var words: String
  var yes: String
  var no: String
  var place: Site.Spot
  var weight: Double
  var formed: Double
  var acts: Double
}

final class Herald {
  static let apart = 90.0, least = 12.0, asks = 0.8, tells = 0.5, hush = 30.0
  private(set) var shown: Will?
  private(set) var count = 0
  private(set) var answered: (will: Will, yes: Bool, at: Double)?
  private var last = -1000.0
  private var said = -1000.0
  private var open = [Int: Will]()
  private var settled = Set<Int>()

  func update(_ forming: [Will], clock: Double, most: Int, quiet: Bool) -> Will? {
    if clock + 1 < last {
      last = -1000
      said = -1000
      open = [:]
      shown = nil
      answered = nil
    }
    let now = Dictionary(forming.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    if quiet {
      settled.formUnion(now.keys)
      shown = nil
      open = [:]
      return nil
    }
    if let s = shown { shown = now[s.id].flatMap { $0.acts > clock ? $0 : nil } }
    let gone = open.values.filter { now[$0.id] == nil && !settled.contains($0.id) && $0.acts <= clock + 0.6 && $0.weight >= Herald.tells }
    open = now
    if shown == nil, clock - last >= Herald.apart, count < most {
      let fit = now.values.filter { !settled.contains($0.id) && $0.weight >= Herald.asks && $0.acts - clock >= Herald.least }
      if let next = fit.min(by: { ($0.weight, $1.acts, $1.id) > ($1.weight, $0.acts, $0.id) }) {
        shown = next
        settled.insert(next.id)
        last = clock
        count += 1
      }
    }
    guard clock - said >= Herald.hush, let one = gone.max(by: { ($0.weight, $1.id) < ($1.weight, $0.id) }) else { return nil }
    said = clock
    return one
  }
  func close(_ yes: Bool, _ clock: Double) {
    guard let s = shown else { return }
    answered = (s, yes, clock)
    shown = nil
  }
}

final class Command {
  let siege: Siege
  let herald = Herald()
  let attacker: Bool
  private(set) var picture: Siege.Picture
  private(set) var chosen = Set<Int>()
  private(set) var engines = false
  private(set) var wishes = [Wish]()
  struct Word {
    var text: String
    var great = false
    var keep = false
    var weight = 9
    var spot: Site.Spot?
    var dim = false
  }
  private(set) var words = [Word]()
  private(set) var used = false
  private var history = [(order: Int, before: [Wish])]()
  private var endings = [Int: String]()
  private var orders = 0
  var ordered = UserDefaults.standard.bool(forKey: "ordered")
  private(set) var changes = 0
  var at: ((Int) -> Site.Spot?)?
  private var checked = -1.0
  private var made = 0
  private var heard = -1
  private var dawn = false
  static let quiet = 600.0, held = 60.0

  init(_ siege: Siege) {
    self.siege = siege
    attacker = siege.start.attacker
    picture = siege.picture
    heard = siege.notices.last?.id ?? -1
    expected = Set(picture.wings.map(\.id).filter { coming($0) != nil })
  }

  private var expected = Set<Int>()
  private var opening = [Scheme.Part]()
  private(set) var awaited: Int?
  func coming(_ wing: Int) -> (at: Double, from: Site.Spot)? {
    guard living(wing).isEmpty else { return nil }
    let all = siege.start.arrivals.filter { $0.key / 3 == wing && $0.value.at > siege.clock }.values
    guard let first = all.min(by: { $0.at < $1.at }) else { return nil }
    let n = Double(all.count)
    return (first.at, Site.Spot(all.reduce(0) { $0 + $1.from.x } / n, all.reduce(0) { $0 + $1.from.z } / n))
  }
  var picking: Int? { awaited ?? chosen.first.flatMap { status($0)?.wing } }
  func pick(_ wing: Int) {
    choose(wing: wing)
    awaited = coming(wing) == nil ? nil : wing
  }
  func open(_ s: Scheme) -> Bool {
    var good = true
    for p in s.parts {
      if !living(p.wing).isEmpty { good = siege.send(.intent(wing: p.wing, p.intent)) != nil && good } else if coming(p.wing) != nil { opening.append(p) }
    }
    return good
  }
  private func greet() {
    for w in expected.sorted() where siege.start.arrivals.contains(where: { $0.key / 3 == w && $0.value.at <= siege.clock }) || !living(w).isEmpty {
      if let i = opening.firstIndex(where: { $0.wing == w }) {
        let p = opening[i]
        guard siege.send(.intent(wing: w, p.intent)) != nil else { continue }
        opening.remove(at: i)
        words.append(Word(text: "\(name(w))'s wing is here. \(p.word), \(Command.place(p.intent.aim))"))
      } else {
        words.append(Word(text: "\(name(w))'s wing is here"))
      }
      expected.remove(w)
      changes += 1
    }
  }
  func way(_ p: Scheme.Part) -> (from: Site.Spot, route: [Site.Spot])? {
    if let from = middle(living(p.wing)) {
      return (from, siege.preview(.intent(wing: p.wing, p.intent)).journey?.route ?? [Siege.spot(p.intent.aim)])
    }
    guard let from = coming(p.wing)?.from else { return nil }
    let known = picture.known
    var to = Siege.spot(p.intent.aim)
    func before(_ leg: Site.Leg) { to = Site.Spot(to.x + leg.out.x * (attacker ? 25 : -8), to.z + leg.out.z * (attacker ? 25 : -8)) }
    switch p.intent.aim {
    case .gate(let g) where known.gates[g] > 0: before(Site.course.legs[Site.course.gates[g]])
    case .section(let s) where known.sections[s] > 0:
      if let leg = Site.course.legs(of: Siege.sections[s].wall).min(by: { $0.gap(to) < $1.gap(to) }) { before(leg) }
    default: break
    }
    let map = Siege.Ground.map
    func free(_ i: Int) -> Bool {
      let code = Int(map.code[i])
      if code == 0 { return true }
      if code >= Siege.Ground.sectionCode { return known.sections[code - Siege.Ground.sectionCode] <= 0 }
      return code >= Siege.Ground.gateCode && (!attacker || known.gates[code - Siege.Ground.gateCode] <= 0)
    }
    var out = [Site.Spot](), last = from
    for stop in p.intent.via.map({ Site.zones[$0].at }) + [to] {
      guard let leg = siege.ground.path(last, stop, free) else { return nil }
      out += leg
      last = stop
    }
    return (from, out)
  }

  var empty: Bool { chosen.isEmpty && !engines && awaited == nil }
  var wings: [Siege.Wing] { picture.wings }
  var remaining: Double { max(0, siege.tuning.length - siege.clock) }

  static func gap(_ a: Site.Spot, _ b: Site.Spot) -> Double { hypot(a.x - b.x, a.z - b.z) }
  func status(_ id: Int) -> Siege.Status? { picture.companies.first { $0.id == id && $0.strength > 0 } }
  func living(_ wing: Int) -> [Int] { picture.companies.filter { $0.wing == wing && $0.strength > 0 }.map(\.id) }
  func spot(_ id: Int) -> Site.Spot? { at?(id) ?? status(id).map { Site.Spot($0.x, $0.z) } }
  func middle(_ ids: [Int]) -> Site.Spot? {
    let all = ids.compactMap(spot)
    guard !all.isEmpty else { return nil }
    return Site.Spot(all.reduce(0) { $0 + $1.x } / Double(all.count), all.reduce(0) { $0 + $1.z } / Double(all.count))
  }
  func name(_ wing: Int) -> String { wings.first { $0.id == wing }?.name ?? "" }

  func whole(_ wing: Int) -> Bool {
    let all = living(wing)
    return !all.isEmpty && all.allSatisfy(chosen.contains)
  }
  func choose(_ ids: [Int], adding: Bool = false) {
    let good = ids.filter { status($0) != nil }
    awaited = nil
    engines = false
    used = false
    chosen = adding ? chosen.union(good) : Set(good)
    changes += 1
  }
  func choose(wing: Int, adding: Bool = false) { choose(living(wing), adding: adding) }
  func chooseEngines() {
    chosen = []
    awaited = nil
    used = false
    engines = true
    changes += 1
  }
  func clear() {
    guard !empty else { return }
    awaited = nil
    chosen = []
    engines = false
    changes += 1
  }

  private var groups: [(wing: Int, ids: [Int])] {
    wings.compactMap { w in
      let ids = living(w.id).filter(chosen.contains)
      return ids.isEmpty ? nil : (w.id, ids)
    }
  }
  private var archers: Bool { chosen.contains { status($0)?.kind == 1 } }
  private func within(_ p: Site.Spot) -> Bool { Command.within(p) }
  static func within(_ p: Site.Spot) -> Bool {
    var odd = false
    for w in Site.walls where w.ring == .outer && (w.from.z > p.z) != (w.to.z > p.z) {
      if p.x < w.from.x + (p.z - w.from.z) / (w.to.z - w.from.z) * (w.to.x - w.from.x) { odd.toggle() }
    }
    return odd
  }
  static func depth(_ p: Site.Spot) -> Int {
    !within(p) ? 0 : abs(p.x) < 20 && p.z < -58 && p.z > -84 ? 3 : p.z < -42 ? 2 : 1
  }
  static func zone(_ p: Site.Spot) -> Site.Zone {
    let inside = within(p)
    return Site.zones.filter { $0.inside == inside }.min { gap($0.at, p) - $0.radius < gap($1.at, p) - $1.radius }!
  }
  private func contact(_ id: Int) -> Siege.Contact? { picture.contacts.first { $0.id == id } }

  static func section(_ wall: Int, _ p: Site.Spot) -> Int? {
    Siege.sections.filter { $0.wall == wall }.min { gap($0.at, p) < gap($1.at, p) }?.id
  }
  private func barred(_ p: Site.Spot) -> Int? {
    Siege.sections.filter { Site.walls[$0.wall].ring == .outer }.min { Command.gap($0.at, p) < Command.gap($1.at, p) }?.id
  }

  static func place(_ a: Siege.Aim) -> String {
    let at = Siege.spot(a)
    switch a {
    case .gate(let g): return place(Aimed(thing: .gate(g), x: at.x, z: at.z))
    case .section(let s): return place(Aimed(thing: .section(s), x: at.x, z: at.z))
    case .building(let b): return place(Aimed(thing: .building(b), x: at.x, z: at.z))
    case .zone(let z): return "the \(Site.zones[z].name)"
    case .spot: return place(Aimed(thing: .ground, x: at.x, z: at.z))
    }
  }
  static func place(_ a: Aimed) -> String {
    switch a.thing {
    case .gate(let g): return Siege.name(.gate(g))
    case .section(let s): return a.tower ? "the tower on \(Siege.name(.section(s)))" : Siege.name(.section(s))
    case .building(let b): return "the " + Site.buildings[b].name
    case .keep: return "the keep"
    case .ground, .foe: return "the " + zone(a.spot).name
    }
  }

  private func plan(_ a: Aimed) -> (kind: Wish.Kind, title: String) {
    if engines {
      switch a.thing {
      case .foe: return (.fire, "Fire on them")
      case .ground: return (.fire, "Fire here")
      default: return (.fire, a.tower ? "Fire on this tower" : "Fire on \(Command.place(a))")
      }
    }
    let out = !attacker && !within(a.spot) && groups.contains { middle($0.ids).map(within) ?? false }
    switch a.thing {
    case .ground:
      if let m = middle(Array(chosen)), Command.gap(m, a.spot) < 9 { return (.go, "Stay here") }
      return (.go, out ? "Go out there" : "Go there")
    case .foe(let f):
      if attacker, contact(f)?.perched == true || within(a.spot) && !reachable(a.spot) { return (.attack, "Shoot at them") }
      return (.attack, out ? "Go out and attack" : "Attack them")
    case .gate(let g):
      if !attacker { return (.hold, "Hold \(Command.place(a))") }
      return (.smash, (picture.open(g) ? "Go in through " : "Break through ") + Command.place(a))
    case .section(let s):
      if a.tower { return attacker ? (.smash, "Take this tower") : (.hold, "Hold this tower") }
      if !attacker { return (.hold, "Hold \(Command.place(a))") }
      return (.smash, (picture.known.sections[s] <= 0 ? "Go in through " : "Break through ") + Command.place(a))
    case .keep: return attacker ? (.smash, "Take the keep") : (.hold, "Hold the keep")
    case .building(let b):
      if picture.known.places[b].holder != attacker { return (.enter, "Take \(Command.place(a))") }
      return (.enter, archers ? "Go inside and shoot from there" : "Shelter here")
    }
  }

  func denial(_ a: Aimed) -> String {
    if awaited == nil { return offer(a)?.refusal ?? "They can't go there" }
    return attacker && within(a.spot) ? "The walls are in the way" : "There is no way there"
  }
  func part(_ a: Aimed) -> Scheme.Part? {
    if let w = awaited {
      var kind = plan(a).kind
      if case .building = a.thing { kind = .enter }
      if a.thing == .ground, attacker, within(a.spot) { return nil }
      let p = make(w, kind, a)
      return way(p) == nil ? nil : p
    }
    guard let g = groups.first, let o = offer(a), o.enabled else { return nil }
    return make(g.wing, plan(a).kind, a)
  }
  private func make(_ wing: Int, _ kind: Wish.Kind, _ a: Aimed) -> Scheme.Part {
    let fight = [.smash, .attack, .enter].contains(kind)
    let word = [.smash: "Storm", .attack: "Attack", .enter: "Take it", .hold: "Hold"][kind] ?? "Go there"
    return Scheme.Part(wing: wing, word: word, intent: Siege.Intent(aim: aim(a), posture: fight ? .assault : .hold), own: true)
  }
  private struct Leg: Hashable { var wing: Int, x: Double, z: Double }
  private var legs: (at: Double, known: [Leg: Siege.Journey?]) = (-1, [:])
  private var closed = [Leg: Double]()
  private func journey(_ wing: Int, _ to: Site.Spot) -> Siege.Journey? {
    if legs.at != siege.clock { legs = (siege.clock, [:]) }
    let key = Leg(wing: wing, x: to.x, z: to.z)
    if let j = legs.known[key] { return j }
    if let t = closed[key], siege.clock >= t, siege.clock - t < 2 { return nil }
    let j = siege.journey(wing, [], to)
    legs.known[key] = .some(j)
    if j == nil {
      if closed.count > 200 { closed = [:] }
      closed[key] = siege.clock
    } else { closed[key] = nil }
    return j
  }
  private func reachable(_ p: Site.Spot) -> Bool { groups.contains { journey($0.wing, p) != nil } }

  private func aim(_ a: Aimed) -> Siege.Aim {
    switch a.thing {
    case .gate(let g): return .gate(g)
    case .section(let s): return .section(s)
    case .building(let b): return .building(b)
    case .keep: return .zone(Siege.keepZone)
    case .ground, .foe: return .spot(a.spot)
    }
  }
  private func task(_ kind: Wish.Kind, _ a: Aimed, _ ranged: Bool) -> Siege.Task {
    switch kind {
    case .go, .back: return .move(a.spot)
    case .attack: return ranged ? .hold(.section(barred(a.spot)!)) : .assault(.spot(a.spot))
    case .smash: return .assault(aim(a))
    case .hold, .fire: return .hold(aim(a))
    case .enter:
      if case .building(let b) = a.thing { return .garrison(b) }
      return .move(a.spot)
    }
  }

  func offer(_ a: Aimed) -> Offer? {
    guard !empty, siege.winner == nil else { return nil }
    let (kind, title) = plan(a)
    if engines {
      let mine = picture.engines.filter { $0.health > 0 }
      if mine.isEmpty { return Offer(title: title, line: "", refusal: "No engines are left") }
      if picture.stock.stones < 1 { return Offer(title: title, line: "", refusal: "The stones have run out") }
      if !mine.contains(where: { reach($0, a.spot) }) { return Offer(title: title, line: "", refusal: "Too far for the engines") }
      if picture.companies.contains(where: { $0.strength > 0 && Command.gap(Site.Spot($0.x, $0.z), a.spot) < siege.tuning.shellRadius + 2 }) {
        return Offer(title: title, line: "Your own soldiers are near")
      }
      return Offer(title: title, line: "")
    }
    let ranged = title == "Shoot at them"
    if ranged && !archers { return Offer(title: "Attack them", line: "", refusal: "They can't reach them") }
    if case .refused(let why) = allowed(kind, a, ranged) { return Offer(title: title, line: "", refusal: why) }
    if groups.allSatisfy({ g in g.ids.allSatisfy { status($0)?.routed == true } }) {
      return Offer(title: title, line: "When they have gathered")
    }
    if chosen.allSatisfy(beaten) { return Offer(title: title, line: "", refusal: "They are too badly beaten") }
    var time = 0.0, climb = 0.0, losses = 0.0, known = false, way = ranged || kind == .smash && a.thing != .keep || kind == .hold
    for g in groups {
      let to = approach(kind, a, ranged)
      guard let j = journey(g.wing, to) else { continue }
      way = true
      known = true
      time = max(time, j.seconds + siege.delay(.companies(g.ids, task(kind, a, ranged))))
      climb = max(climb, j.climb)
      losses = max(losses, j.losses)
    }
    if !way { return Offer(title: title, line: "", refusal: attacker && within(a.spot) ? "The walls are in the way" : "There is no way there") }
    let long = known ? "About \(Command.minutes(time))" + (climb > 25 ? " over the mountain" : "") + (title.hasPrefix("Break") || kind == .smash && !title.hasPrefix("Go in") ? " to get there" : "") : ""
    if known, time > remaining { return Offer(title: title, line: long + ". Dawn comes first") }
    if losses > 0.03 { return Offer(title: title, line: long + ". High risk") }
    return Offer(title: title, line: long)
  }

  private func beaten(_ id: Int) -> Bool { status(id).map { $0.routed || $0.strength < 0.2 || $0.morale < 0.3 } ?? true }
  static var retires = false
  enum Held { case fight, wall }
  func facing(_ id: Int) -> Bool {
    let u = siege.units[id]
    return siege.units.contains { $0.attacker != attacker && $0.hp > 0 && hypot($0.x - u.x, $0.z - u.z) < 8 }
  }
  func held(_ id: Int) -> Held? {
    guard let s = status(id), !s.routed else { return nil }
    if facing(id) { return .fight }
    return s.perched ? .wall : nil
  }
  private func answer(_ w: inout Wish, _ live: [Int], _ who: String) {
    let since = siege.clock - w.sentAt, seats = w.seats, goal = w.goal, posts = w.posts
    w.seats = Dictionary(uniqueKeysWithValues: live.compactMap { id in spot(id).map { (id, $0) } })
    guard since >= 1.5 else { return }
    w.asked = true
    guard w.kind != .hold, !live.isEmpty, !(Command.retires && w.kind == .back) else { return }
    let away = live.filter { id in spot(id).map { Command.gap($0, posts[id] ?? goal) > 3 } ?? false }
    let fight = away.filter { id in
      guard held(id) == .fight, let at = spot(id), let from = seats[id] else { return false }
      let to = posts[id] ?? goal
      return Command.gap(at, from) < 0.12 || Command.gap(from, to) - Command.gap(at, to) < 0.12
    }
    let wall = away.filter { id in
      guard held(id) == .wall, let at = spot(id), let from = seats[id] else { return false }
      return Command.gap(at, from) < 0.12
    }
    let going = away.count > fight.count + wall.count ? ". The rest are going" : ""
    if fight.isEmpty, wall.isEmpty { return }
    if fight.count == away.count { say(who, "We can't get away yet") }
    else if !fight.isEmpty { say(who, "Some of us are in the fight" + going) }
    else if wall.count == away.count { say(who, "We have to come down from the wall first") }
    else { say(who, "Some of us are still on the wall" + going) }
  }
  private func say(_ who: String, _ line: String) { words.append(Word(text: "\(who): \(line)")) }

  static func minutes(_ s: Double) -> String { s < 90 ? "a minute" : "\(Int((s / 60).rounded())) min" }

  private enum Leave { case allowed, refused(String) }
  private func allowed(_ kind: Wish.Kind, _ a: Aimed, _ ranged: Bool) -> Leave {
    guard let g = groups.first else { return .refused("Nobody is left to go") }
    guard let why = siege.preview(.companies(g.ids, task(kind, a, ranged))).refusal else { return .allowed }
    return .refused(why == "No one can stand there" ? "Sheer rock" : why)
  }
  private func approach(_ kind: Wish.Kind, _ a: Aimed, _ ranged: Bool) -> Site.Spot {
    let wall: Int
    switch a.thing {
    case .gate(let g): wall = Siege.gateWall[g]
    case .section(let s): wall = Siege.sections[s].wall
    case .foe where ranged:
      let s = Siege.sections[barred(a.spot)!]
      return Siege.off(s.at, s.wall, 21)
    default: return a.spot
    }
    return Siege.off(a.spot, wall, attacker ? 12 : -8)
  }
  private func reach(_ e: Siege.Engine, _ p: Site.Spot) -> Bool {
    Command.gap(e.at, p) <= siege.tuning.shellRange + (Siege.Ground.height(e.at.x, e.at.z) - Siege.Ground.height(p.x, p.z)) * 1.2
  }

  @discardableResult
  func send(_ a: Aimed) -> Bool {
    guard let o = offer(a), o.enabled else { return false }
    let kind = plan(a).kind, ranged = o.title == "Shoot at them"
    note()
    if engines {
      wishes.removeAll { $0.kind == .fire }
      let k = picture.known
      var b = a
      switch a.thing {
      case .gate(let g) where k.gates[g] <= 0: b.thing = .ground
      case .section(let s) where k.sections[s] <= 0: b.thing = .ground
      case .building(let h) where !k.places[h].usable: b.thing = .ground
      default: break
      }
      wishes.append(wish(.fire, -1, [], b))
    } else {
      let heard = groups.map { post(kind, $0.wing, $0.ids, a, ranged, o.line) }
      if !heard.contains(true) {
        history.removeLast()
        return false
      }
    }
    spent()
    return true
  }

  private func note() {
    orders += 1
    history.append((orders, wishes))
    if history.count > 20 { history.removeFirst() }
  }
  private func spent() {
    used = true
    changes += 1
    if !ordered {
      ordered = true
      UserDefaults.standard.set(true, forKey: "ordered")
    }
  }

  private func wish(_ kind: Wish.Kind, _ wing: Int, _ ids: [Int], _ a: Aimed) -> Wish {
    made += 1
    return Wish(
      id: made, kind: kind, wing: wing, companies: ids, aim: a, place: Command.place(a), sentAt: siege.clock, due: siege.clock,
      calmAt: siege.clock, goal: a.spot, chasedAt: siege.clock, mass: ids.reduce(0) { $0 + (status($1)?.strength ?? 0) }, gainAt: siege.clock, order: orders)
  }

  @discardableResult
  private func post(_ kind: Wish.Kind, _ wing: Int, _ ids: [Int], _ a: Aimed, _ ranged: Bool = false, _ line: String = "", as old: Int? = nil) -> Bool {
    var w = wish(kind, wing, ids, a)
    w.ranged = ranged
    if let old { w.order = old }
    w.line = line
    for id in ids { w.left[id] = status(id).map { Site.Spot($0.x, $0.z) } }
    order(&w, ids.filter { status($0)?.routed == false })
    w.companies.removeAll { w.sent[$0] == nil && status($0)?.routed == false }
    guard !w.companies.isEmpty else { return false }
    for i in wishes.indices where wishes[i].kind != .fire { wishes[i].companies.removeAll(where: w.companies.contains) }
    wishes.removeAll { $0.kind != .fire && $0.companies.isEmpty }
    wishes.append(w)
    return true
  }

  private func order(_ w: inout Wish, _ ids: [Int]) {
    guard !ids.isEmpty else { return }
    var orders = [Siege.Order]()
    let spread = [.go, .back].contains(w.kind) && ids.count > 1
    let from = middle(ids) ?? w.aim.spot
    let far = max(0.1, Command.gap(from, w.aim.spot))
    let side = far < 2 ? Site.Spot(1, 0) : Site.Spot(-(w.aim.z - from.z) / far, (w.aim.x - from.x) / far)
    let line = ids.sorted { a, b in
      let p = spot(a) ?? from, q = spot(b) ?? from
      return p.x * side.x + p.z * side.z < q.x * side.x + q.z * side.z
    }
    for (i, id) in line.enumerated() {
      var to = w.aim
      if spread {
        let k = (Double(i) - Double(ids.count - 1) / 2) * 8
        let p = Site.Spot(w.aim.x + side.x * k, w.aim.z + side.z * k)
        if within(p) == within(w.aim.spot), siege.preview(.companies([id], .move(p))).refusal == nil {
          to.x = p.x
          to.z = p.z
        }
      }
      w.posts[id] = to.spot
      let archer = status(id)?.kind == 1
      let one: Siege.Task
      if w.kind == .hold, w.aim.thing == .ground, let at = spot(id) {
        let wall = status(id)?.perched == true ? barred(at) : nil
        one = wall.map { .hold(.section($0)) } ?? .hold(.spot(at))
      } else {
        one = task(w.kind, to, w.ranged && archer)
      }
      orders.append(.companies([id], one))
    }
    w.due = siege.clock + (orders.map { siege.delay($0) }.max() ?? 0)
    for (id, sent) in zip(line, siege.send(orders)) {
      w.sent[id] = sent
      if w.force[id] == nil { w.force[id] = status(id)?.strength }
    }
  }

  func hold() {
    note()
    for g in groups {
      guard let m = middle(g.ids) else { continue }
      post(.hold, g.wing, g.ids, Aimed(thing: .ground, x: m.x, z: m.z))
    }
    spent()
  }
  var retreat: Bool { groups.contains { g in middle(g.ids).flatMap(refuge) != nil } }
  func fallBack() {
    note()
    for g in groups {
      guard let m = middle(g.ids), let to = refuge(m) else { continue }
      if Command.retires, g.ids.contains(where: { held($0) == .fight }) { words.append(Word(text: "\(name(g.wing)): Facing them, step by step. It will cost us")) }
      post(.back, g.wing, g.ids, Aimed(thing: .ground, x: to.x, z: to.z))
    }
    spent()
  }
  private func refuge(_ from: Site.Spot) -> Site.Spot? {
    let here = Command.depth(from)
    let fresh = picture.contacts.filter { picture.time - $0.seenAt < 60 }
    let ok = Site.zones.filter { z in
      guard Command.gap(z.at, from) > 14, !fresh.contains(where: { hypot($0.x - z.at.x, $0.z - z.at.z) < 24 }) else { return false }
      return attacker ? !z.inside && z.id < 19 : z.inside && (Command.depth(z.at) > here || here == 3)
    }
    return ok.min { Command.gap($0.at, from) < Command.gap($1.at, from) }?.at
  }

  var mine: [Wish] { engines ? wishes.filter { $0.kind == .fire } : wishes.filter { w in w.kind != .fire && w.companies.contains(where: chosen.contains) } }
  func leave() {
    for w in mine { drop(w, w.companies.filter(chosen.contains)) }
    changes += 1
  }
  @discardableResult
  func undo() -> Bool {
    guard let last = history.popLast() else { return false }
    let fresh = wishes.filter { $0.order == last.order }
    let old = last.before.filter { w in !wishes.contains { $0.id == w.id && $0.companies == w.companies } }
    for w in fresh { drop(w, w.companies) }
    for w in old where w.kind != .fire || !wishes.contains(where: { $0.kind == .fire }) {
      if w.kind == .fire {
        wishes.append(w)
      } else {
        let ids = w.companies.filter { id in status(id) != nil && fresh.contains { $0.companies.contains(id) } }
        if !ids.isEmpty { post(w.kind, w.wing, ids, w.aim, w.ranged, w.line, as: w.order) }
      }
    }
    changes += 1
    return true
  }
  private func drop(_ w: Wish, _ ids: [Int]) {
    guard let i = wishes.firstIndex(where: { $0.id == w.id }) else { return }
    if w.kind == .fire {
      wishes.remove(at: i)
      return
    }
    let sent = ids.compactMap { w.sent[$0] }
    if !sent.isEmpty {
      if siege.dispatches.filter({ sent.contains($0.id) }).allSatisfy({ $0.progress == .sent }), siege.night.steps.last.map({ Set($0.ids) == Set(sent) }) == true { _ = siege.undo() }
      siege.send(.release(ids))
    }
    wishes[i].companies.removeAll(where: ids.contains)
    if wishes[i].companies.isEmpty { wishes.remove(at: i) }
  }

  func update() {
    guard siege.clock - checked >= 0.5 || siege.clock < checked || checked < 0 else { return }
    checked = siege.clock
    picture = siege.picture
    let alive = chosen.filter { status($0) != nil }
    if alive != chosen {
      chosen = alive
      changes += 1
    }
    let before = wishes.count
    if !expected.isEmpty { greet() }
    for w in wishes { follow(w) }
    if wishes.count != before { changes += 1 }
    listen()
  }

  func take() -> [Word] {
    defer { words = [] }
    return words
  }

  private func shoot() {
    guard let w = wishes.first(where: { $0.kind == .fire }) else { return }
    for e in picture.engines where e.health > 0 && e.route.isEmpty && e.ready <= siege.clock && reach(e, w.aim.spot) {
      siege.send(.fire(engine: e.id, w.aim.spot, y: w.aim.y))
    }
  }

  private func finish(_ w: Wish, _ text: String?) {
    let ids = w.companies.filter { status($0) != nil }
    if w.kind != .fire, !ids.isEmpty { siege.send(.release(ids)) }
    wishes.removeAll { $0.id == w.id }
    if let text { endings[w.order] = Siege.capital(text) }
    if let line = endings[w.order], !wishes.contains(where: { $0.order == w.order }) {
      words.append(Word(text: line))
      endings[w.order] = nil
    }
  }

  private func lose(_ w: Wish, _ live: [Int], _ who: String) {
    say(who, "We lost sight of them. We're holding here")
    let ids = live.filter { status($0)?.routed == false }
    if let m = middle(ids) { post(.hold, w.wing, ids, Aimed(thing: .ground, x: m.x, z: m.z), as: w.order) }
    wishes.removeAll { $0.id == w.id }
    changes += 1
  }

  private func stay(_ w: Wish, _ id: Int) -> Siege.Task? {
    guard status(id)?.routed == false else { return nil }
    switch (w.kind, w.aim.thing) {
    case (.go, _): return (w.posts[id] ?? spot(id)).map { .hold(.spot($0)) }
    case (.enter, .building(let b)): return .loophole(b)
    default: return nil
    }
  }
  private func follow(_ old: Wish) {
    guard let i = wishes.firstIndex(where: { $0.id == old.id }) else { return }
    var w = wishes[i]
    let who = w.kind == .fire ? "The engines" : name(w.wing), now = siege.clock
    if w.kind == .fire {
      let k = picture.known
      switch w.aim.thing {
      case .gate(let g) where k.gates[g] <= 0: return finish(w, "The engines have broken \(w.place)")
      case .section(let s) where k.sections[s] <= 0: return finish(w, "The engines have broken \(w.place)")
      case .building(let b) where !k.places[b].usable: return finish(w, "The engines have brought down \(w.place)")
      case .foe(let f):
        guard let c = contact(f), now - c.seenAt < 60 else { return finish(w, "The engines have lost sight of them") }
        w.aim.x = c.x
        w.aim.z = c.z
        wishes[i] = w
      default: break
      }
      if picture.engines.allSatisfy({ $0.health <= 0 }) { return finish(w, "The engines are lost") }
      if picture.stock.stones < 1 { return finish(w, "The stones have run out") }
      return shoot()
    }
    let log = Dictionary(siege.dispatches.map { ($0.id, $0.progress) }, uniquingKeysWith: { $1 })
    let weak = w.companies.filter { id in w.again.contains(id) && w.sent[id] == nil && status(id).map { !$0.routed && $0.strength < 0.5 * (w.force[id] ?? 1) } == true }
    if !weak.isEmpty {
      w.companies.removeAll(where: weak.contains)
      wishes[i] = w
      let text = "\(weak.count == 1 ? "One company is" : "Some are") too weak to go again"
      if w.companies.isEmpty { return finish(w, "\(who): \(text)") }
      say(who, text)
    }
    let live = w.companies.filter { status($0) != nil }
    if live.isEmpty { return finish(w, "\(who) could not reach \(w.place). The company is lost") }
    let late = live.filter { w.sent[$0] == nil && status($0)?.routed == false }
    if !late.isEmpty {
      order(&w, late)
      wishes[i] = w
    }
    if !w.asked {
      answer(&w, live, who)
      wishes[i] = w
    }
    var done = 0, waiting = 0, reasons = [String](), off = [(id: Int, why: String)]()
    for id in live {
      guard let d = w.sent[id] else {
        waiting += 1
        continue
      }
      switch log[d] {
      case .done:
        if !w.stays.contains(id), let task = stay(w, id), let next = siege.send(.companies([id], task)) {
          w.sent[id] = next
          w.stays.insert(id)
          wishes[i] = w
          waiting += 1
        } else {
          done += 1
        }
      case .blocked(let why):
        reasons.append(why)
        off.append((id, why))
      case nil: done += 1
      default: waiting += 1
      }
    }
    if !off.isEmpty, waiting + done > 0 {
      let ran = off.filter { $0.why == "Company routed" && !w.again.contains($0.id) }.map(\.id), gone = off.map(\.id).filter { !ran.contains($0) }
      for id in ran { w.sent[id] = nil; w.stays.remove(id); w.again.insert(id) }
      if !gone.isEmpty { siege.send(.release(gone)) }
      w.companies.removeAll(where: gone.contains)
      if !w.torn {
        w.torn = true
        let n = off.count == 1 ? "One company has" : off.count == 2 ? "Two companies have" : "Some have"
        say(who, gone.isEmpty ? "\(n) broken. They'll come when they've gathered" : "\(n) broken off")
      }
      wishes[i] = w
    }
    if waiting == 0, done == 0 {
      if reasons.contains("No way through") { return finish(w, "The way to \(w.place) is closed. \(who) has turned back") }
      let tail = reasons.allSatisfy { $0 == "Company routed" } ? "The soldiers have broken" : "Too many are lost"
      return finish(w, w.kind == .hold && w.aim.thing == .ground ? "\(who) can hold no longer. \(tail)" : "\(who) has given up on \(w.place). \(tail)")
    }
    if waiting == 0 {
      switch w.kind {
      case .go, .hold, .enter: return finish(w, "All is quiet at \(w.place). \(who) has moved on")
      case .smash: return finish(w, "\(who) has broken through at \(w.place)")
      case .attack, .back, .fire: break
      }
    }
    let near = { (r: Double) in live.contains { id in self.spot(id).map { Command.gap($0, w.goal) < r } ?? false } }
    let busy = picture.contacts.contains { now - $0.seenAt < 60 }
    func calm() -> Bool {
      let near = picture.contacts.contains { now - $0.seenAt < 60 && hypot($0.x - w.goal.x, $0.z - w.goal.z) < 45 }
      if near || waiting > 0 && now < w.due + 900 { w.calmAt = now }
      wishes[i] = w
      return now - w.calmAt > Command.quiet && busy
    }
    switch w.kind {
    case .go, .hold: if calm() { finish(w, "All is quiet at \(w.place). \(who) has moved on") }
    case .back: if waiting == 0 { finish(w, "\(who) is back at \(w.place)") }
    case .enter:
      if case .building(let b) = w.aim.thing {
        if !picture.known.places[b].usable { return finish(w, "Nothing is left of \(w.place). \(who) has turned back") }
        if calm() { return finish(w, "All is quiet at \(w.place). \(who) has moved on") }
      }
    case .attack:
      guard case .foe(let f) = w.aim.thing else { return }
      let foe = siege.units[f], mid = middle(live) ?? w.goal
      if foe.hp <= 0 || siege.night.companies[f].routed, at?(f) != nil || hypot(foe.x - mid.x, foe.z - mid.z) < 45 {
        return finish(w, "\(who) has driven them off at \(w.place)")
      }
      let seen = at?(f) ?? contact(f).flatMap { now - $0.seenAt < 90 ? Site.Spot($0.x, $0.z) : nil }
      guard let c = seen else { return lose(w, live, who) }
      let far = Command.gap(c, w.aim.spot) > 18, chase = !within(c) || !attacker
      if far, !chase { return finish(w, "\(who) has driven them off at \(w.place)") }
      if far || waiting == 0, now - w.chasedAt > 20 {
        w.aim.x = c.x
        w.aim.z = c.z
        w.goal = w.aim.spot
        w.chasedAt = now
        order(&w, live.filter { status($0)?.routed == false })
        wishes[i] = w
      }
    case .smash:
      let open: Bool
      var health = 1.0
      switch w.aim.thing {
      case .gate(let g): health = picture.known.gates[g]
      case .section(let s): health = picture.known.sections[s]
      default: break
      }
      if health < w.health - 0.01 || !near(30) && now < w.due + 900 {
        w.health = min(w.health, health)
        w.gainAt = now
      }
      let left = live.reduce(0) { $0 + (status($1)?.strength ?? 0) }
      if left < w.mass * 0.45 { return finish(w, "\(who) has given up on \(w.place). Too many are lost") }
      if !(health <= 0), now - w.gainAt > 360 { return finish(w, "\(who) has given up on \(w.place). It will not break") }
      switch w.aim.thing {
      case .gate(let g): open = picture.open(g)
      case .section(let s): open = picture.known.sections[s] <= 0
      default: open = picture.known.control[Siege.keepZone] >= 1
      }
      if !open || !near(26) {
        w.openAt = nil
      } else if let since = w.openAt {
        if now - since > Command.held { return finish(w, "\(who) has broken through at \(w.place)") }
      } else {
        w.openAt = now
      }
      wishes[i] = w
    case .fire: break
    }
  }

  private func listen() {
    for n in siege.notices where n.id > heard {
      heard = n.id
      let s = n.words.trimmingCharacters(in: CharacterSet(charactersIn: ".")), first = s.components(separatedBy: ". ")[0]
      let keep = first.hasSuffix("has fallen") || first.hasSuffix("is lost")
      let great = keep || first.hasSuffix("is broken") || first.hasSuffix("is open") || first.hasPrefix("We hold the") || first.hasSuffix("is ours")
      if great, n.kind != .question { words.append(Word(text: s, great: true, keep: keep, weight: keep ? 5 : 3, spot: Site.Spot(n.x, n.z))) }
    }
    if !dawn, remaining < 600 {
      dawn = true
      words.append(Word(text: "Dawn is near", great: true, keep: true, weight: 6))
    }
  }

  static let peoples = [
    "Orcs. Good on foot, bad on steep ground", "Goblins. Good climbers, bad in the open", "Hill clans. Good raiders, bad at holding",
    "Men. Steady everywhere, best at nothing", "Elves. Good archers, bad at heavy work", "Dwarves. Good builders, slow on the march",
  ]
  static let kinds = ["foot", "archers", "engineers"]

  var seen: ((Site.Spot) -> Bool)?
  var heading: (String, String) {
    if engines {
      let mine = picture.engines.filter { $0.health > 0 }
      if mine.isEmpty { return ("Engines", "None are left") }
      if !ordered { return ("Engines", "Double-click what they should fire on") }
      if picture.stock.stones < 1 { return ("Engines", "The stones have run out") }
      if picture.stock.stones < 6 { return ("Engines", "Few stones left") }
      if mine.allSatisfy({ !$0.route.isEmpty }) { return ("Engines", "Being moved") }
      return ("Engines", mine.contains { $0.route.isEmpty && $0.ready <= siege.clock } ? "Ready" : "Loading")
    }
    let g = groups
    guard let first = g.first else { return ("", "") }
    let who: String
    if g.count > 1 {
      let names = g.map { name($0.wing) }
      who = "Companies of " + names.dropLast().joined(separator: ", ") + " and " + names.last!
    } else if first.ids.count == living(first.wing).count {
      who = "\(name(first.wing))'s wing"
    } else if first.ids.count == 1, let s = status(first.ids[0]) {
      who = "\(name(first.wing))'s \(Command.kinds[s.kind])"
    } else {
      who = "Two of \(name(first.wing))'s companies"
    }
    if !ordered { return (who, "Double-click where they should go") }
    let all = g.flatMap(\.ids).compactMap(status)
    if all.contains(where: \.routed) { return (who, "Broken. The officer is gathering them") }
    if g.contains(where: { siege.condition($0.wing) == .surrounded }) { return (who, "Cut off") }
    if all.contains(where: { $0.fatigue > 0.65 }) { return (who, "Tired") }
    if all.contains(where: { $0.kind == 1 && $0.ammo < 5 }) { return (who, "Few arrows") }
    let own = mine
    if let w = own.first, own.allSatisfy({ $0.order == w.order }) {
      let place = Siege.capital(w.place)
      if w.line.hasSuffix("High risk") { return (who, "\(place). High risk") }
      if w.kind != .hold {
        let why = w.companies.compactMap { id in (w.left[id].flatMap { p in status(id).map { hypot($0.x - p.x, $0.z - p.z) < 3 } } ?? false) ? held(id) : nil }
        if why.count == w.companies.count, !why.isEmpty { return (who, why.contains(.fight) ? "In the fight. Then \(w.place)" : "Coming down from the wall") }
        if !why.isEmpty { return (who, "\(place). \(why.count == 1 ? "One company is" : "Some are") held up") }
      }
      let there = middle(w.companies).map { Command.gap($0, w.goal) < 22 } ?? true
      return (who, there || w.line.isEmpty || w.kind == .back ? place : "\(place). \(w.line)")
    }
    if !own.isEmpty { return (who, "Two orders") }
    if let m = middle(Array(chosen)), seen?(m) == false { return (who, "By the " + Command.zone(m).name) }
    let peoples = Set(g.map { Siege.peoples[$0.wing] })
    if peoples.count == 1 { return (who, Command.peoples[peoples.first!.rawValue]) }
    return (who, "")
  }
}

struct Vista: Equatable {
  static let wide = 48.0, long = 20.0
  var x = 0.0, z = 9.0, angle = 0.0, distance = 115.0, home = 0.0

  static func step(_ a: Double, _ b: Double, _ v: Double) -> Double {
    let t = min(1, max(0, (v - a) / (b - a)))
    return t * t * (3 - 2 * t)
  }
  static func wrap(_ a: Double) -> Double { atan2(sin(a), cos(a)) }
  static func slope(_ distance: Double) -> Double { 0.3 + 0.59 * step(4, 110, distance) }
  var rise = 2.0, pitch = 0.89, blend = 0.0, base = 110.0
  var lens: Double { Vista.wide + (Vista.long - Vista.wide) * blend }
  var turned: Double { Vista.wrap(angle - home) }
  var heading: Double { home + turned * (1 - blend) }
  var tilt: Double { pitch + (.pi / 2 - pitch) * blend }
  var reach: Double { distance * tan(Vista.wide * .pi / 360) / tan(lens * .pi / 360) }
  static let west = Site.west, east = Site.east, north = Site.north, south = Site.south
  static let far = 480.0
  var settled: Vista {
    guard blend > 0 else { return self }
    var s = self
    s.x = min(Vista.east, max(Vista.west, x))
    s.z = min(Vista.south, max(Vista.north, z))
    return s
  }
  func zoomed(_ amount: Double, far: Double = Vista.far) -> Vista {
    var s = self
    s.distance = min(far, max(4, distance * exp(-amount)))
    s.blend = Vista.step(base, base + 70, s.distance)
    return s
  }
  mutating func slide(_ dx: Double, _ dz: Double) {
    func give(_ v: Double, _ d: Double, _ lo: Double, _ hi: Double) -> Double {
      let to = v + d
      if to > hi && d > 0 { return min(hi + 14, max(v, hi) + (to - max(v, hi)) / 3) }
      if to < lo && d < 0 { return max(lo - 14, min(v, lo) + (to - min(v, lo)) / 3) }
      return to
    }
    x = give(x, dx, Vista.west, Vista.east)
    z = give(z, dz, Vista.north, Vista.south)
  }
  func toward(_ b: Vista, _ t: Double) -> Vista {
    let k = t * t * (3 - 2 * t)
    var s = self
    s.x += (b.x - x) * k
    s.z += (b.z - z) * k
    s.distance += (b.distance - distance) * k
    s.rise += (b.rise - rise) * k
    s.pitch += (b.pitch - pitch) * k
    s.blend += (b.blend - blend) * k
    s.base = b.base
    s.angle += Vista.wrap(b.angle - angle) * k
    return s
  }
}

struct Outline {
  var points: [CGPoint]
  init(_ raw: [CGPoint]) {
    let p = raw.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    guard p.count > 2 else {
      points = p
      return
    }
    func half(_ list: [CGPoint]) -> [CGPoint] {
      var out = [CGPoint]()
      for q in list {
        while out.count > 1 {
          let a = out[out.count - 2], b = out[out.count - 1]
          if (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x) > 0 { break }
          out.removeLast()
        }
        out.append(q)
      }
      out.removeLast()
      return out
    }
    points = half(p) + half(p.reversed())
  }
  var box: CGRect {
    guard let f = points.first else { return .null }
    return points.reduce(CGRect(origin: f, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
  }
  var middle: CGPoint { CGPoint(x: box.midX, y: box.midY) }
  func distance(_ p: CGPoint) -> Double {
    guard points.count > 1 else { return points.first.map { hypot(p.x - $0.x, p.y - $0.y) } ?? .infinity }
    var inside = points.count > 2
    var best = Double.infinity
    for i in points.indices {
      let a = points[i], b = points[(i + 1) % points.count]
      let dx = b.x - a.x, dy = b.y - a.y
      if dx * (p.y - a.y) - dy * (p.x - a.x) < 0 { inside = false }
      let k = min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / max(1e-9, dx * dx + dy * dy)))
      best = min(best, hypot(p.x - a.x - dx * k, p.y - a.y - dy * k))
    }
    return inside ? 0 : best
  }
  func hit(_ p: CGPoint, pad: Double = 0) -> Bool {
    let small = max(0, (28 - min(box.width, box.height)) / 2)
    return distance(p) <= max(pad, small)
  }
}

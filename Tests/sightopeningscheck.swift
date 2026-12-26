import Foundation

private var failures = 0
private func check(_ ok: Bool, _ name: String) {
  print(ok ? "ok  " : "FAIL", name)
  if !ok { failures += 1 }
}

private typealias Eye = SightLedger.Eye
private struct Dice: RandomNumberGenerator {
  var s: UInt64
  mutating func next() -> UInt64 {
    s &+= 0x9E37_79B9_7F4A_7C15
    var z = s
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

private struct Card: Equatable {
  var shown: [Opening.Now]
  var seen: [SeenOpening?]
  var times: [Float?]
  var refusals: [String]
}

private func card(_ s: Openings.State, _ side: Bool) -> Card {
  let known = s.shown(side)
  var c = Card(shown: known.now, seen: (0..<Openings.plan.count).map { s.seen($0, by: side) }, times: [], refusals: [])
  for id in Openings.plan.indices {
    c.times.append(known.opensIn(id))
    for act in OpeningAct.allCases {
      c.times.append(known.needs(act, at: id))
      var trial = known
      c.refusals.append(trial.begin(act, at: id, by: 3, hands: 6).map { "\($0)" } ?? "")
    }
  }
  return c
}

@main struct SightOpeningsCheck {
  static func main() {
    let land = SightLand { Siege.Ground.height($0, $1) }, scene = SightScene(), n = Openings.plan.count
    let pairs = Int(CommandLine.arguments.dropFirst().first ?? "50") ?? 50
    func line(_ id: Int, _ e: Eye) -> Bool { land.sees(opening: id, from: e, scene) }
    func eyes(_ side: Bool, _ dice: inout Dice, near id: Int) -> [Eye] {
      (0..<8).map { k in
        let p = Openings.plan[id].at, close = k < 3
        let x = close ? Double(p.x) + .random(in: -30...30, using: &dice) : .random(in: -70...70, using: &dice)
        let z = close ? Double(p.z) + .random(in: -30...30, using: &dice) : .random(in: -115...50, using: &dice)
        return Eye(x: x, z: z, y: land.ground(x, z) + (k % 4 == 3 ? 9 : 1.7))
      }
    }
    func oracle(_ id: Int, _ side: Bool, _ e: Eye) -> (seen: Bool, read: Bool) {
      let p = Openings.plan[id], d = hypot(e.x - Double(p.at.x), e.z - Double(p.at.z)), eye = SIMD3(Float(e.x), Float(e.y), Float(e.z))
      guard p.rooms.isEmpty || p.rooms.contains(where: { $0.holds(eye) }), d < 6 || d < 60 && line(id, e) else { return (false, false) }
      let behind = (eye.x - p.at.x) * p.out.x + (eye.z - p.at.z) * p.out.z < 0
      return (true, d < 25 && (!side || [.bridge, .landing, .stair].contains(p.kind) || (p.kind == .hatch ? eye.y > p.at.y - 1 : behind)))
    }
    let only = CommandLine.arguments.dropFirst(2).first
    for side in [true, false] where only == nil || only == (side ? "attacker" : "defender") {
      let who = side ? "attacker" : "defender"
      var differ = [String](), missed = [String](), hidden = 0, open = 0, kinds = [String: Int](), rows = Set<Int>(), seed: UInt64 = side ? 1 : 5000, tries = 0, lost = [0, 0, 0, 0]
      while hidden < pairs, tries < pairs * 200 {
        tries += 1
        seed += 1
        var dice = Dice(s: seed)
        let id = Int.random(in: 0..<n, using: &dice), knows = Bool.random(using: &dice), what = Int.random(in: 0..<4, using: &dice)
        var a = Openings.State(innerLocks: true)
        if id != 15 || knows { a.look(15, by: false, tick: 0, exact: knows && !side) }
        for g in 0..<10 where g != id && Int.random(in: 0..<4, using: &dice) == 0 { a.put(g, .broken) }
        if Bool.random(using: &dice) { a.put(Openings.plan[id].of ?? id, side ? .barred : .broken) }
        var b = a
        switch what {
        case 0: b.put(id, a.now[id].state == .barred ? .shut : .barred)
        case 1: b.put(id, a.now[id].state == .open ? .shut : .open)
        case 2:
          guard Openings.plan[id].job(.brace) != nil, [.shut, .barred].contains(a.now[id].state) else { continue }
          b.now[id].beams.toggle()
        default:
          guard let act = Openings.plan[id].jobs.map(\.act).first(where: { var c = b; return c.begin($0, at: id, by: 7, hands: 4) == nil && c.now[id].act != nil }) else { continue }
          _ = b.begin(act, at: id, by: 7, hands: 4)
        }
        guard a.now != b.now else { continue }
        let watch = (0..<3).map { _ in eyes(side, &dice, near: id) }
        let sights = watch.flatMap { $0 }.map { oracle(id, side, $0) }
        let inside = Openings.outside(a.now[id].state, a.now[id].strength) == Openings.outside(b.now[id].state, b.now[id].strength)
        let secret = id == 15 && !knows, guarded = !side && (a.kept(id) || b.kept(id))
        let seen = !secret && (sights.contains { $0.read } || !inside && sights.contains { $0.seen }) || guarded
        let before = card(a, side) == card(b, side)
        for (k, e) in watch.enumerated() {
          a.look(by: side, e, tick: 60 * (k + 1), knows: knows, line: line)
          b.look(by: side, e, tick: 60 * (k + 1), knows: knows, line: line)
        }
        let same = card(a, side) == card(b, side)
        let name = "\(id) \(Openings.plan[id].name) case \(what) seed \(seed)"
        if seen {
          open += 1
          let last = watch.map { r in r.map { oracle(id, side, $0) } }.last { $0.contains(where: \.seen) }
          let fresh = guarded || last?.contains(where: \.read) == true
          if same, fresh { missed.append(name) }
          if same, !fresh, sights.contains(where: \.read) { lost[what] += 1 }
        } else {
          hidden += 1
          rows.insert(id)
          kinds["\(what)", default: 0] += 1
          if !same || !before { differ.append(name) }
        }
      }
      check(hidden == pairs && differ.isEmpty, "\(who): \(hidden) pairs that differ in one unseen thing give the same cards, times and refusals (\(differ.count) differ) \(differ.prefix(3)); \(rows.count) openings, by change \(kinds.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" })")
      check(open > pairs / 5 && missed.isEmpty, "\(who): \(open) pairs that differ in a thing that is seen, \(missed.count) missed \(missed.prefix(3)); read, then forgotten after a look from outside or afar: bar \(lost[0]), open or shut \(lost[1]), beams \(lost[2]), work \(lost[3])")
      check(lost.allSatisfy { $0 == 0 }, "\(who): nothing read is forgotten by looking again from afar")
    }
    let store = Eye(x: -15, z: -79, y: 19.7), over = Eye(x: -15, z: -79, y: 26), hatch = Openings.trapdoor
    func after(_ side: Bool, _ e: [Eye], knows: Bool, _ change: (inout Openings.State) -> Void = { _ in }) -> Openings.State {
      var s = Openings.State()
      change(&s)
      s.look(by: side, e, tick: 60, knows: knows, line: line)
      return s
    }
    check([true, false].allSatisfy { after($0, [store, over], knows: false).seen(hatch, by: $0) == nil }, "the trapdoor is never given away before it is found")
    check([true, false].allSatisfy { after($0, [store], knows: true).seen(hatch, by: $0)?.tick == 60 && after($0, [over], knows: true).seen(hatch, by: $0) == nil }, "once found it is seen from its own room only")
    let cellar = Eye(x: -15, z: -75, y: 19.7), door = Openings.storeDoor
    check(after(true, [cellar], knows: false).seen(door, by: true)?.exact == true && after(true, [store], knows: false).seen(door, by: true)?.exact == false && after(true, [over], knows: false).seen(door, by: true) == nil, "the old store door is read from the cellar, only seen from the store, not from the floor above")
    let far = [Eye(x: 0, z: 300, y: 2)]
    let stands = after(false, far, knows: false) { $0.now[1].beams = true }, falls = after(false, far, knows: false) { $0.put(1, .broken) }
    check([1, Openings.crownGrille, Openings.crownInner].allSatisfy { stands.seen($0, by: false)?.tick == 60 && falls.seen($0, by: false)?.tick == 0 }, "a standing gate is watched with all its parts, a broken one is not")
    check((6...7).allSatisfy { stands.seen($0, by: false)?.tick == 0 }, "ramps have no watch")
    let front = Openings.plan[1].at + Openings.plan[1].out * 15, ward = Openings.plan[1].at - Openings.plan[1].out * 15
    func eye(_ p: SIMD3<Float>) -> Eye { Eye(x: Double(p.x), z: Double(p.z), y: land.ground(Double(p.x), Double(p.z)) + 1.7) }
    let outer = after(true, [eye(front)], knows: false), inner = after(true, [eye(front), eye(ward)], knows: false)
    check(outer.seen(1, by: true)?.sure == false && outer.seen(1, by: true)?.state == .shut && inner.seen(1, by: true)?.sure == true && inner.seen(1, by: true)?.state == .barred, "15 m before the Crown gate it is shut, 15 m behind it is barred")
    check(outer.fact(1, by: true)?.seenAt == 1 && outer.fact(1, by: true)?.rough == true && outer.fact(9, by: true) == nil, "the ledger reads time and roughness from the openings table")
    var busy = Openings.State()
    let begun = busy.begin(.unbar, at: 1, by: 7, hands: 4)
    busy.look(by: true, [eye(ward)], tick: 60, knows: false, line: line)
    var later = busy, further = busy, broken = busy
    for _ in 0..<120 { _ = further.step(1.0 / 60) { _, _ in Opening.Around(hands: 4, held: true) } }
    further.now[1].hands = 2
    let moved = further.now[1] != later.now[1]
    broken.put(1, .broken)
    later.look(by: true, [eye(front)], tick: 120, knows: false, line: line)
    further.look(by: true, [eye(front)], tick: 120, knows: false, line: line)
    broken.look(by: true, [eye(front)], tick: 120, knows: false, line: line)
    let was = busy.seen(1, by: true)!, now = later.seen(1, by: true)!, gone = broken.seen(1, by: true)!
    check(begun == nil && was.act == .unbar && was.left > 0 && now.act == was.act && now.left == was.left && now.hands == was.hands && now.read == 60 && now.tick == 120, "work that was read stays known after a look from outside, with its own time")
    check(moved && card(further, true) == card(later, true), "work that goes on unseen changes nothing for the attacker")
    check(gone.act == nil && gone.left == 0 && gone.read == nil && gone.state == .broken, "a gate that looks different from outside loses the work and its time")
    var s = Openings.State()
    var dice = Dice(s: 3)
    let crowd = (0..<40).map { _ in eyes(true, &dice, near: 1)[0] }, t = Date()
    for k in 0..<200 { s.look(by: k % 2 == 0, crowd, tick: k, knows: true, line: line) }
    print(String(format: "a look with 40 eyes takes %.3f ms", Date().timeIntervalSince(t) / 200 * 1000))
    exit(failures == 0 ? 0 : 1)
  }
}

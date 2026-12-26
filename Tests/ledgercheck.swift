import Foundation

private var failures = 0
private func check(_ ok: Bool, _ name: String) {
  print(ok ? "ok  " : "FAIL", name)
  if !ok { failures += 1 }
}

private func rules() {
  typealias Eye = SightLedger.Eye
  let n = Siege.sections.count
  func truth() -> SightLedger.Truth {
    SightLedger.Truth(sections: Siege.sections.map { _ in 1 }, buildings: Site.buildings.map { _ in 1 }, paths: Site.zones.map { _ in 0 })
  }
  var parted = 0, blind = 0, late = 0, asked = 0
  for k in 0..<50 {
    let i = k % n, at = Siege.sections[i].at
    let near = Eye(x: at.x, z: at.z + 20, y: 2), far = Eye(x: at.x + 90, z: at.z + 90, y: 2)
    var a = SightLedger(attacker: k % 2 == 0, companies: 40), b = a
    let one = truth()
    var two = one, changed = at
    switch k % 3 {
    case 0: two.sections[i] = 0
    case 1:
      two.buildings[k % Site.buildings.count] = 0.4
      changed = Site.buildings[k % Site.buildings.count].at
    default:
      two.paths[k % Site.zones.count] = 1
      changed = Site.zones[k % Site.zones.count].at
    }
    let eyes = [near, far].filter { hypot($0.x - changed.x, $0.z - changed.z) > 6 }
    asked += eyes.count
    let blocked: (Eye, Double, Double) -> Bool = { _, x, z in hypot(x - changed.x, z - changed.z) > 0.01 }
    a.look(5, eyes, one, line: blocked)
    b.look(5, eyes, two, line: blocked)
    if a != b { parted += 1 }
    var gone = one
    gone.sections[i] = 0
    var c = SightLedger(attacker: true, companies: 40)
    c.look(9, [near], gone) { _, _, _ in true }
    if c.known(.section(i))!.value != 0 { blind += 1 }
    c.look(200, [Eye(x: at.x + 400, z: at.z, y: 2)], one) { _, _, _ in true }
    if c.known(.section(i))!.seenAt != 9 || c.known(.section(i))!.value != 0 || c.known(.section(i))!.age(200) != 191 { late += 1 }
  }
  check(parted == 0 && asked >= 90, "50 pairs that differ in one unseen thing are known alike (\(parted) differ)")
  check(blind == 0, "a breach that is seen is known (\(blind) missed)")
  check(late == 0, "a wall keeps its last seen state and age (\(late) wrong)")

  let door = SightGate(id: 1, x: 0, z: 0, reads: { $0.z < 0 })
  func look(_ attacker: Bool, _ eyes: [Eye], _ gates: [SightGate], open: Bool = true) -> [SightGlimpse] {
    SightLedger.glimpses(attacker, eyes, gates) { _, _, _ in open }
  }
  let out = Eye(x: 0, z: 3, y: 2), within = Eye(x: 0, z: -10, y: 2)
  check(look(true, [out], [door]) == [SightGlimpse(attacker: true, gate: 1, exact: false)], "from outside a gate is seen coarsely")
  check(look(true, [out, within], [door]) == [SightGlimpse(attacker: true, gate: 1, exact: true)] && look(true, [within, out], [door])[0].exact, "one eye in the ward behind reads the bar, whoever stands nearer")
  check(!look(true, [out, Eye(x: 0, z: -30, y: 2)], [door])[0].exact, "beyond 25 m nobody reads it")
  check(look(true, [within], [door], open: false).isEmpty && !look(true, [Eye(x: 0, z: 5, y: 2)], [door], open: false).isEmpty, "no line, no gate, except within 6 m")
  check(look(false, [Eye(x: 0, z: -61, y: 2)], [door]).isEmpty, "defenders far away do not see it")
  var hatch = SightGate(id: 15, x: 0, z: 0, admits: { abs($0.y - 19.7) < 1.5 })
  check(look(false, [Eye(x: 1, z: 0, y: 26)], [hatch]).isEmpty && look(false, [Eye(x: 1, z: 0, y: 19.7)], [hatch]).count == 1, "a trapdoor is seen only from its own room")
  hatch.secret = true
  check(look(false, [Eye(x: 1, z: 0, y: 19.7)], [hatch]).isEmpty && look(true, [Eye(x: 1, z: 0, y: 19.7)], [hatch]).isEmpty, "a secret nobody found gives no glimpse, to either side")
  let kept = SightGate(id: 4, x: 90, z: 0, watched: true)
  check(look(false, [], [kept, door]) == [SightGlimpse(attacker: false, gate: 4, exact: true)] && look(true, [], [kept, door]).isEmpty, "a standing gate watches for its own side only")
  check(look(true, [out], [SightGate(id: 9, x: 0, z: 0), SightGate(id: 2, x: 0, z: 0)]).map(\.gate) == [2, 9], "glimpses come in the order of the numbers")
  let book = SightBook(companies: 40)
  book.tell(false, .section(3), SightFact(value: 0.3, x: 1, z: 2, seenAt: 0))
  check(book[false].known(.section(3))!.value == 0.3 && book[true].known(.section(3))!.value == 1, "what one side is told stays with that side")
  check(book.known(.gate(1), by: true) == nil, "the ledger keeps no gates of its own")
  book.gate = { i, attacker in SightFact(value: attacker ? 1 : 0.7, x: Double(i), seenAt: 3) }
  check(book.known(.gate(1), by: true)!.value == 1 && book.known(.gate(1), by: false)!.value == 0.7, "gates are read from the openings table")
  check(book[true].known(.company(7)) == nil, "a company nobody saw is unknown")
  book.tell(true, .company(7), SightFact(value: 1, x: 5, z: 6, seenAt: 30, rough: true))
  book.tell(true, .company(7), SightFact(value: 0.2, x: 9, z: 9, seenAt: 20))
  check(book[true].known(.company(7))!.x == 5 && abs(book[true].known(.company(7))!.trust(75) - 0.5) < 1e-9 && book[true].known(.company(7))!.trust(400) == 0, "older news never replaces newer, and trust fades over 90 s")
  let saved = book.save()!, twin = SightBook(companies: 40), copy = book.copy()
  twin.resume(saved)
  check(twin.save() == saved && twin[true] == book[true] && twin[false] == book[false], "saved and resumed is the same")
  book.restart()
  check(copy.save() == saved && book.save() == SightBook(companies: 40).save(), "restart is a new night, a copy stays")
  twin.resume(Data("{}".utf8))
  check(twin.save() == book.save(), "a broken save starts anew")
  let other40 = SightBook(companies: 12)
  other40.resume(saved)
  check(other40[true].known(.company(20)) == nil && other40.save() == SightBook(companies: 12).save(), "a save of another size is refused")
}

@main struct LedgerCheck {
  static func main() {
    rules()
    exit(failures == 0 ? 0 : 1)
  }
}

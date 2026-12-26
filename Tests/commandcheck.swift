import Foundation

func check(_ ok: Bool, _ s: String) {
  print(ok ? "ok   " : "FAIL ", s)
  if !ok { bad += 1 }
}
var bad = 0
struct Dice {
  var state: UInt64
  init(_ s: UInt64) { state = s }
  mutating func next() -> Double {
    state = state &* 6364136223846793005 &+ 1442695040888963407
    return Double(state >> 33) / Double(1 << 31)
  }
}

@main
struct CommandTest {
  static func night(_ side: Bool, _ seed: UInt64 = 7) -> (Siege, Command) {
    var s = Siege.Start()
    s.attacker = side
    s.seed = seed
    s.options.orderDelay = 0
    let siege = Siege(s)
    siege.spectating = true
    return (siege, Command(siege))
  }
  static func run(_ s: Siege, _ c: Command, _ seconds: Double, until: () -> Bool = { false }) -> [String] {
    var said = [String]()
    for i in 0..<Int(seconds * 60) where s.winner == nil {
      s.tick()
      if i % 12 == 0 {
        c.update()
        said += c.take().filter { !$0.great }.map(\.text)
        if until() { break }
      }
    }
    return said
  }
  static func main() {
    let side = CommandLine.arguments[1] == "attack"
    let first = side ? 0 : 4, part = CommandLine.arguments[2]
    if part.hasPrefix("go") {
      let (s, c) = night(side)
      check(c.offer(Aimed(thing: .ground, x: 0, z: 30)) == nil, "nobody chosen, no offer")
      c.choose(wing: first)
      check(c.chosen.count == 3 && c.whole(first), "a wing is three companies")
      check(c.heading.0 == "\(c.name(first))'s wing", c.heading.0 + ". " + c.heading.1)
      let at = side ? Aimed(thing: .ground, x: -40, z: 34) : Aimed(thing: .ground, x: -20, z: -20)
      let o = c.offer(at)!
      check(o.enabled && o.title == "Go there" && o.line.hasPrefix("About"), o.title + ". " + o.line)
      check(s.dispatches.allSatisfy { if case .companies = $0.order { false } else { true } }, "an offer orders nothing")
      check(c.send(at) && c.wishes.count == 1, "sent")
      print("     ", c.heading)
      func off() -> Double { c.middle(c.living(first)).map { hypot($0.x - at.x, $0.z - at.z) } ?? 99 }
      var words = run(s, c, 500) { off() < 14 }
      check(off() < 14 && words.isEmpty, "they are there at \(Int(s.clock)) s, \(Int(off())) m off, \(words.isEmpty ? "without a word" : words.joined(separator: "; "))")
      words = run(s, c, 240)
      let ended = c.wishes.isEmpty
      check(!ended && off() < 20 || ended && !words.isEmpty, "four minutes later: \(ended ? words.joined(separator: "; ") : "still there, \(Int(off())) m off")")
      c.choose(wing: first)
      if !ended { c.leave() }
      _ = run(s, c, 30)
      check(c.living(first).allSatisfy { !s.night.companies[$0].detached }, "all released")
      let alive = c.living(first)
      if !alive.isEmpty {
        c.choose(alive)
        let foreign = Aimed(thing: .ground, x: 900, z: 900)
        let n = c.wishes.count
        check(!c.send(foreign) && c.wishes.count == n, "an impossible place sends nobody")
      }
    }
    if part.hasPrefix("leave") {
      let (s, c) = night(side)
      c.choose([first * 3])
      check(c.heading.0.hasSuffix("foot"), c.heading.0)
      let a = Aimed(thing: .ground, x: side ? 20 : 10, z: side ? 40 : -25)
      c.send(a)
      check(c.undo() && c.wishes.isEmpty, "Command-Z")
      _ = run(s, c, 60)
      check(!s.night.companies[first * 3].detached, "an order that was taken back never arrives")
      c.send(a)
      _ = run(s, c, 40)
      check(s.night.companies[first * 3].detached, "it arrives")
      _ = run(s, c, 120)
      check(s.night.companies[first * 3].detached && c.wishes.count == 1, "it stays where it was sent")
      c.leave()
      _ = run(s, c, 40)
      check(c.wishes.isEmpty && !s.night.companies[first * 3].detached, "left to the captain")
      c.choose([first * 3])
      c.send(a)
      let other = Aimed(thing: .ground, x: a.x - 14, z: a.z)
      c.send(other)
      check(c.wishes.count == 1 && c.wishes[0].aim.x == other.x, "a new order replaces the old")
      check(c.undo() && c.wishes.count == 1 && c.wishes[0].aim.x == a.x, "Command-Z brings the old one back")
      c.hold()
      check(c.wishes.count == 1 && c.wishes[0].kind == .hold, "a new wish replaces the old")
      c.fallBack()
      check(c.wishes.count == 1 && c.wishes[0].kind == .back, "fall back to \(c.wishes.first?.place ?? "")")
      let n = c.wishes.count
      check(c.undo() && c.undo() && c.undo() && c.wishes.allSatisfy { $0.kind == .go } && n == 1, "three times Command-Z goes back three orders")
      while c.undo() {}
      check(c.wishes.isEmpty, "and all the way to nothing")
      c.send(a)
      c.send(other)
      c.leave()
      _ = run(s, c, 70)
      check(!s.night.companies[first * 3].detached && c.wishes.isEmpty, "two orders and Leave at once: nobody goes")
      c.choose([first * 3])
      c.send(a)
      _ = run(s, c, 5)
      c.send(other)
      c.leave()
      _ = run(s, c, 70)
      check(!s.night.companies[first * 3].detached && c.wishes.isEmpty, "one under way, another and Leave: nobody goes")
      c.choose([first * 3])
      c.send(a)
      c.fallBack()
      c.choose(wing: first + 1, adding: true)
      check(c.chosen.count == 4 && c.heading.0.contains(" and "), c.heading.0)
      c.send(a)
      check(c.wishes.count == 2, "each captain gets a part")
    }
    if part.hasPrefix("offers") {
      let (s, c) = night(side)
      c.choose(wing: first + 1)
      for g in Site.gates where g.ring == .outer {
        let o = c.offer(Aimed(thing: .gate(g.id), x: g.at.x, y: 3, z: g.at.z))!
        check(o.enabled && o.title == (side ? "Break through " : "Hold ") + Command.place(Aimed(thing: .gate(g.id), x: g.at.x, z: g.at.z)), "\(g.name): \(o.title). \(o.line)")
      }
      for b in Site.buildings { if let o = c.offer(Aimed(thing: .building(b.id), x: b.at.x, z: b.at.z)) { print("     ", o.title, "|", o.line, o.refusal ?? "") } }
      if side {
        let o = c.offer(Aimed(thing: .ground, x: 0, z: -25))!
        check(!o.enabled, "inside with the gates shut: \(o.refusal ?? "")")
      } else {
        let o = c.offer(Aimed(thing: .ground, x: 0, z: 25))!
        check(o.enabled && o.title == "Go out there", o.title + ". " + o.line)
      }
      let b = Site.buildings.first { $0.name.contains("barn") }!, one = (first + 1) * 3
      if side {
        c.choose([one])
        c.send(Aimed(thing: .building(b.id), x: b.at.x, z: b.at.z))
        let early = run(s, c, 420) { s.night.companies[one].inside == b.id }
        check(s.night.companies[one].inside == b.id, "a company goes inside at \(Int(s.clock)) s. " + early.joined(separator: "; "))
        _ = run(s, c, 200)
        check(s.night.companies[one].inside == b.id && c.wishes.count == 1, "and stays inside")
        c.leave()
        c.choose(wing: first + 1)
      }
      let gate = Site.gates[1]
      let there = Aimed(thing: .gate(1), x: gate.at.x, y: 3, z: gate.at.z)
      c.send(there)
      let words = run(s, c, 1500) { c.wishes.isEmpty }
      check(!side && !c.wishes.isEmpty && s.clock - c.wishes[0].calmAt < 600 || !words.isEmpty && c.wishes.isEmpty, "a wish on the Crown gate ends by itself at \(Int(s.clock)) s: " + words.joined(separator: "; "))
    }
    if part.hasPrefix("engines") {
      let (s, c) = night(side)
      c.chooseEngines()
      let near = side ? Aimed(thing: .gate(1), x: 0, y: 3, z: 0) : Aimed(thing: .ground, x: 0, z: 30)
      let o = c.offer(near)!
      check(o.enabled, o.title + ". " + o.line)
      check(c.offer(Aimed(thing: .ground, x: 140, z: 90))?.enabled == false || side, "out of range")
      let before = c.picture.stock.stones
      c.send(near)
      check(c.wishes.count == 1, c.heading.1)
      _ = run(s, c, 180) { c.wishes.isEmpty }
      check(before - c.picture.stock.stones >= 4, "they keep firing: \(before - c.picture.stock.stones) stones")
      c.leave()
      check(c.wishes.isEmpty, "left to the crews")
    }
    if part.hasPrefix("nights") {
      for seed in [UInt64(part.dropFirst(6))!] {
        let (s, c) = night(side, seed)
        var said = [String](), sent = 0
        var k = 0
        while s.winner == nil {
          let w = first + k % 4
          c.choose(wing: w)
          let foe = c.picture.contacts.sorted { $0.id < $1.id }.first { s.clock - $0.seenAt < 10 }
          let a = foe.map { Aimed(thing: .foe($0.id), x: $0.x, z: $0.z) } ?? Aimed(thing: .gate(k % 6), x: Site.gates[k % 6].at.x, z: Site.gates[k % 6].at.z)
          if c.send(a) { sent += 1 }
          said += run(s, c, 150)
          k += 1
        }
        check(c.wishes.count <= 5 && sent > 4, "a whole night, seed \(seed): \(sent) wishes, \(Set(said).count) endings, ended at \(Int(s.clock)) s")
        for t in Set(said).sorted().prefix(14) { print("      ", t) }
      }
    }
    if part.hasPrefix("obey") {
      let seed = UInt64(part.dropFirst(4))!, (s, c) = night(side, seed)
      var dice = Dice(seed &* 7919 &+ (side ? 1 : 2)), went = 0, told = 0, tries = 0, times = [Double](), silent = [String]()
      _ = run(s, c, Double(seed) * 40)
      while tries < 50, s.winner == nil {
        let wing = first + Int(dice.next() * 4), ids = c.living(wing)
        guard ids.count > 0, let m = c.middle(ids) else { _ = run(s, c, 2); continue }
        let turn = dice.next() * 2 * .pi, far = 14 + dice.next() * 26
        let a = Aimed(thing: .ground, x: m.x + cos(turn) * far, z: m.z + sin(turn) * far)
        c.choose(wing: wing)
        c.ordered = true
        guard let o = c.offer(a), o.enabled else { _ = run(s, c, 1); continue }
        tries += 1
        let from = ids.map { s.units[$0] }, start = s.clock
        guard c.send(a) else { silent.append("refused: \(o.title)"); continue }
        var at: Double?, why = ""
        while s.clock - start < 6, at == nil, s.winner == nil {
          s.tick()
          c.update()
          for (k, id) in ids.enumerated() {
            let u = s.units[id], q = s.night.companies[id]
            if hypot(u.x - from[k].x, u.z - from[k].z) > 0.25, hypot(q.goal.x - a.x, q.goal.z - a.z) < 16 { at = s.clock - start }
          }
          if s.clock - start <= 2, why.isEmpty {
            let ends = c.take().map(\.text).filter { $0.contains(c.name(wing)) }
            if ["Cut off", "Broken", "Fighting"].contains(where: { c.heading.1.hasPrefix($0) }) { why = c.heading.1 } else if let e = ends.first { why = e }
          }
        }
        if let at { times.append(at) }
        let took = Set(c.wishes.last?.companies ?? [])
        for id in ids where !took.contains(id) && !s.night.companies[id].routed { print("      LEFT clock \(start) order \(tries) wing \(wing) company \(id) \(s.night.companies[id].job) strength \((s.units[id].hp * 100).rounded() / 100) refusal \(s.preview(.companies([id], .move(a.spot))).refusal ?? "none")") }
        if let at, at <= 2 { went += 1 } else if !why.isEmpty { told += 1; print("      told \(why)") } else {
          let now = ids.map { id -> String in
            let q = s.night.companies[id], u = s.units[id], d = q.dispatch.flatMap { n in s.dispatches.first { $0.id == n } }
            return "[\(id) \(q.job) perch \(q.perch.map(String.init) ?? "-") lift \(Int(q.lift)) routed \(q.routed) stuck \(q.stuck) path \(q.path.count) foe \(u.target.map { Int(hypot(s.units[$0].x - u.x, s.units[$0].z - u.z)) } ?? -1) moved \(Int(hypot(u.x - from[ids.firstIndex(of: id)!].x, u.z - from[ids.firstIndex(of: id)!].z) * 100)) cm goal \(Int(hypot(q.goal.x - a.x, q.goal.z - a.z))) m seen \(c.picture.contacts.map { (hypot($0.x - u.x, $0.z - u.z), s.clock - $0.seenAt) }.min { $0.0 < $1.0 }.map { "\(Int($0.0)) m \(Int($0.1)) s ago" } ?? "-") own \(q.detached) \(d.map { "\($0.progress)" } ?? "none")]"
          }
          let late = c.take().map(\.text)
          silent.append("late words \(late) wing \(wing) \(Int(far)) m, \(at.map { "\(($0 * 10).rounded() / 10) s" } ?? "never"), \(o.line) | \(c.heading.1) | " + now.joined(separator: " "))
        }
        _ = run(s, c, 12)
        c.leave()
        _ = run(s, c, 4)
      }
      times.sort()
      print("OBEY \(part) went \(went) told \(told) silent \(silent.count) of \(tries), median \(times.isEmpty ? 0 : (times[times.count / 2] * 100).rounded() / 100) s")
      silent.forEach { print("     ", $0) }
      check(Double(went + told) >= 0.95 * Double(tries), "\(went) went and \(told) said why, of \(tries)")
    }
    print(bad == 0 ? "PASS" : "FAILED \(bad)")
    exit(bad == 0 ? 0 : 1)
  }
}

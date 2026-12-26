import Cocoa
import SceneKit
@testable import vesper

#if BEASTS && FILM && JOINED
@MainActor enum HostProbe {
  static func run() {
    Lab.launch(hidden: true) { @MainActor g in
      let seed = UInt64(Stand.flag("seed") ?? "") ?? 7
      let minutes = (Stand.flag("minutes") ?? "0,4,9,16").split(separator: ",").compactMap { Double($0) }
      var ever = Set<Int>(), wanted = Set<Int>()
      for minute in minutes {
        Stand.night(g, attacking: true, seed: seed, minute: minute, difficulty: 0)
        g.filming = false
        let begin = g.siege?.clock ?? 0, limit = CACurrentMediaTime() + 30
        while let s = g.siege, s.winner == nil, s.clock < begin + 3, CACurrentMediaTime() < limit {
          if g.paused { g.paused = false }
          await Lab.wait(0.03)
        }
        g.paused = true
        await Lab.wait(0.2)
        let all = g.after.figures, shown = all.filter { $0.shown && $0.hp > 0 }
        var men = [Int: Int]()
        for s in g.crowd.map({ Array($0.soldiers) }) ?? [] { men[Int(s.company), default: 0] += 1 }
        let missing = shown.filter { men[$0.id, default: 0] == 0 }
        wanted.formUnion(shown.map(\.id))
        ever.formUnion(men.keys)
        say(String(format: "HOST seed %llu minute %.0f: clock %.1f, %d companies in the rules (%d attack, %d defend), %d shown, %d with soldiers, %d soldiers", seed, minute, g.siege?.clock ?? -1, all.count, all.filter(\.attacker).count, all.filter { !$0.attacker }.count, shown.count, men.count, men.values.reduce(0, +)))
        say("  shown without a soldier: \(missing.map { "\($0.id) at \(Int($0.x)) \(Int($0.z)) hp \(String(format: "%.2f", $0.hp))" }); not shown: \(all.filter { !$0.shown || $0.hp <= 0 }.map(\.id))")
        say("  soldiers by company \(men.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: " "))")
      }
      say("HOST in all: companies shown at some time \(wanted.count), with soldiers \(ever.count), never with soldiers \(wanted.subtracting(ever).sorted())")
    }
  }
}
#endif

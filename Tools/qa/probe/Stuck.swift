import Foundation
@testable import vesper

enum Stuck {
  struct Look { var t: Double; var x: Double; var z: Double; var job: String; var speed: Double; var target: Int?; var away: Double; var fighting: Bool; var routed: Bool; var hp: Double; var wall: Int?; var goal: Double; var blocked: Bool }

  static func run() {
    let ground: (Double, Double) -> Double = { Double(groundHeight(Float($0), Float($1))) }
    var start = Siege.Start()
    start.attacker = Stand.flag("defend") == nil
    start.difficulty = Int(Stand.number("difficulty", 1))
    start.seed = UInt64(Stand.number("seed", 7))
    let siege = Siege(start)
    siege.spectating = true
    var looks: [Int: [Look]] = [:]
    while siege.winner == nil, siege.clock < 60 * Stand.number("minutes", 60) {
      for _ in 0..<60 { siege.tick() }
      let s = Stage(siege, height: ground)
      for f in s.figures where f.hp > 0 && !f.gone {
        let away = f.target.map { hypot(s.figures[$0].x - f.x, s.figures[$0].z - f.z) } ?? -1
        looks[f.id, default: []].append(Look(t: s.time, x: f.x, z: f.z, job: "\(f.job)", speed: f.speed, target: f.target, away: away, fighting: f.fighting, routed: f.routed, hp: f.hp, wall: f.onWall, goal: hypot(siege.night.companies[f.id].goal.x - f.x, siege.night.companies[f.id].goal.z - f.z), blocked: siege.night.companies[f.id].stuck))
      }
    }
    var faults = 0, meant = 0, arrived = 0
    var out: [(Double, String)] = []
    for (id, all) in looks {
      var i = 0
      while i < all.count {
        var j = i
        while j + 1 < all.count, all[j + 1].t - all[j].t < 2, hypot(all[j + 1].x - all[i].x, all[j + 1].z - all[i].z) <= 1, ["march", "storm", "flee"].contains(all[j + 1].job) { j += 1 }
        let run = all[i...j], long = all[j].t - all[i].t
        if long > 90 {
          let near = run.filter { $0.fighting || ($0.target != nil && $0.away <= 7) }.count, share = 100 * Double(near) / Double(run.count)
          let fight = share >= 50, there = !fight && run.filter { $0.goal < 8 }.count * 2 > run.count, shut = run.filter(\.blocked).count * 2 > run.count
          if fight { meant += 1 } else if there { arrived += 1 } else { faults += 1 }
          out.append((long, String(format: "%@ company %d (%@) %@ %.0f to %.0f s, %.0f s at (%.1f, %.1f), fighting or enemy within 7 m %.0f%% of it, goal %.0f m away, no way there %@, target at end %@, wall %@", fight ? "fights" : there ? "there " : "FAULT ", id,
            siege.units[id].attacker ? "attacker" : "defender", all[i].job, all[i].t, all[j].t, long, all[i].x, all[i].z, share, all[j].goal, shut ? "yes" : "no", named(all[j]), all[i].wall.map { "\($0)" } ?? "none")))
        }
        i = j + 1
      }
    }
    say("STUCK seed \(start.seed) \(start.attacker ? "attack" : "defend"), night ended \(Int(siege.clock)) s: \(faults) faults, \(arrived) at their goal, \(meant) in a fight")
    for o in out.sorted(by: { $0.0 > $1.0 }) { say("  " + o.1) }
    let trace = Int(Stand.number("trace", -1))
    if trace >= 0, let all = looks[trace] {
      let a = Stand.number("from", 0), b = Stand.number("to", 0)
      for l in all where l.t >= a && l.t <= b && Int(l.t) % 5 == 0 {
        say(String(format: "    t=%.0f %@ (%.1f, %.1f) speed %.2f target %@ fighting %@ routed %@ hp %.2f", l.t, l.job, l.x, l.z, l.speed, named(l), "\(l.fighting)", "\(l.routed)", l.hp))
      }
    }
  }

  static func named(_ l: Look) -> String { l.target.map { String(format: "%d at %.0f m", $0, l.away) } ?? "none" }
}

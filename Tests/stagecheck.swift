import Foundation

@main struct StageCheck {
    static func main() {
        var fails = 0
        func check(_ name: String, _ ok: Bool) { if !ok { fails += 1 }; print(ok ? "ok" : "FAIL", name) }
        var start = Siege.Start()
        start.seed = 7
        let siege = Siege(start)
        siege.spectating = true
        let h: (Double, Double) -> Double = { Site.height($0, $1) }
        var last = Stage(siege, height: h)
        check("one figure per company", last.figures.count == siege.units.count && siege.units.count == 24)
        check("ids match order", last.figures.enumerated().allSatisfy { $0.offset == $0.element.id })
        var worst = 0.0, floating = 0.0, walls = 0, moved = false, fought = false, backwards = 0, steps = 0, sides = Set<Int>()
        var clock = 0.0
        while siege.winner == nil, clock < 3600 {
            for _ in 0..<6 { siege.tick() }
            clock = siege.clock
            let now = Stage(siege, height: h)
            for (p, q) in zip(last.figures, now.figures) where p.shown && q.shown {
                let far = hypot(q.x - p.x, q.z - p.z)
                if far < Stage.jump { worst = max(worst, far) }
                if far > 0.01 {
                    moved = true
                    steps += 1
                    if !q.fighting, sin(q.heading) * (q.x - p.x) + cos(q.heading) * (q.z - p.z) < 0 { backwards += 1 }
                }
                fought = fought || q.fighting
                if q.onWall != nil { walls += 1 } else { floating = max(floating, abs(q.y - h(q.x, q.z))) }
                if q.attacker, !Site.zones[Siege.zone(Site.Spot(q.x, q.z))].inside { sides.insert(Siege.zone(Site.Spot(q.x, q.z))) }
            }
            if steps == 1 {
                let half = Stage.between(last, now, 0.5)
                check("halfway time", abs(half.time - (last.time + now.time) / 2) < 1e-9)
            }
            last = now
        }
        check("companies move", moved)
        check("companies fight", fought)
        check("someone stands on a wall", walls > 0)
        check("no one floats", floating < 0.001)
        check("the night ends", siege.winner != nil)
        check("length covers the night", siege.clock <= last.length + 60)
        print("ending", siege.ending.map { "\($0)" } ?? "none", "winner", siege.winner.map { $0 ? "attackers" : "defenders" } ?? "none", "minutes", (siege.clock / 60 * 10).rounded() / 10, "length", last.length / 60)
        print("largest step in 0.1 s", worst, "walking against heading", backwards, "of", steps, "outside zones used", sides.sorted())
        print(fails == 0 ? "stage passes" : "\(fails) failed")
        exit(fails == 0 ? 0 : 1)
    }
}

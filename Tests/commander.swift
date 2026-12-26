import Foundation

@main
struct CommanderTests {
    static var failures = 0

    static func check(_ value: Bool, _ name: String) {
        print("\(value ? "ok  " : "FAIL") \(name)")
        if !value { failures += 1 }
    }

    static func stage(_ playerAttacks: Bool, _ level: Int = 1) -> Battle {
        let b = Battle(attacker: playerAttacks, difficulty: level)
        for i in b.units.indices where b.units[i].attacker == playerAttacks { b.units[i].hp = 0 }
        return b
    }

    static func place(_ b: Battle, _ i: Int, _ x: Double, _ z: Double, hp: Double = 1) {
        b.units[i].x = x
        b.units[i].z = z
        b.units[i].hp = hp
    }

    static func crowd(_ b: Battle) {
        for i in 0..<5 {
            let x: Double = -36 + 6.2 * Double(i % 3)
            let z: Double = 8 + 6 * Double(i / 3)
            place(b, i, x, z)
        }
    }

    static func watch(_ b: Battle, _ seconds: Int = 1) -> Commander {
        let c = Commander()
        for t in 0..<seconds { c.observe(b, time: Double(t)) }
        return c
    }

    static func text(_ b: Battle, _ c: Commander) -> String {
        let r = c.recommendation(b), a = c.artillery(b)
        return "\(r?.ids ?? []) \(r?.lane ?? -1) \(a?.x ?? -99) \(a?.z ?? -99)"
    }

    static func perception() {
        let a = stage(true), b = stage(true)
        place(a, 0, -30, 47)
        place(b, 0, 30, 47, hp: 0.4)
        check(text(a, watch(a)) == text(b, watch(b)) && watch(a).artillery(a) == nil, "hidden enemy never influences output")

        let m = stage(true, 2)
        place(m, 0, -30, 5)
        let c = watch(m)
        check(c.artillery(m) != nil, "visible enemy is shelled")
        place(m, 0, -30, 49)
        c.observe(m, time: 1)
        check(c.artillery(m) == nil, "empty watched ground clears stale contact")

        let f = stage(true, 1)
        place(f, 1, -30, 20)
        let dark = watch(f)
        check(dark.artillery(f) == nil, "archer hidden by night")
        f.units[1].lastShot = Battle.duration - f.remaining
        dark.observe(f, time: 1)
        check(dark.artillery(f) != nil, "arrow volley reveals archer")

        let s = stage(true, 1)
        place(s, 0, -30, 12)
        let old = watch(s)
        for i in 9..<18 { place(s, i, 40, -30) }
        old.observe(s, time: 3)
        let near = old.artillery(s) != nil
        old.observe(s, time: 8)
        check(near && old.artillery(s) == nil, "stale contact kept briefly, then not shelled")
    }

    static func gunnery() {
        let b = stage(true)
        let c = Commander()
        for t in 0..<3 {
            place(b, 0, -30 + 2 * Double(t), 10)
            c.observe(b, time: Double(t))
        }
        let p = c.artillery(b)
        check(p != nil && hypot(p!.x + 20, p!.z - 10) < 0.01, "leads moving target by 3s")

        let g = stage(true)
        place(g, 0, 0, -15)
        check(watch(g).artillery(g) == nil, "holds fire beside friendlies")

        let w = stage(true)
        place(w, 2, 0, 5.5)
        check((watch(w).artillery(w)?.z ?? 0) >= 8, "defender shells away from own gate")

        let r = stage(true)
        place(r, 0, -30, 14)
        let q = Commander()
        for t in 0..<3 {
            place(r, 9, -30, -20 + 5 * Double(t))
            q.observe(r, time: Double(t))
        }
        check(q.artillery(r) == nil, "friendly walking into blast blocks fire")

        let s = stage(false)
        let wall = watch(s).artillery(s)
        check(wall != nil && abs(wall!.x) == 15 && wall!.z == 0, "attacker without targets opens wall")
        s.breaches = [true, true]
        check(watch(s).artillery(s) == nil, "no redundant breach fire")
    }

    static func manoeuvre() {
        let b = stage(true, 2)
        crowd(b)
        let r = watch(b).recommendation(b)
        check(r?.lane == 0 && !(r?.ids.isEmpty ?? true), "defender reinforces pressured lane")

        let k = stage(true, 2)
        k.gates[0] = 0
        for i in 0..<3 { place(k, i, -7 + 7 * Double(i), -24) }
        k.capture = 0.4
        for i in 9..<18 { k.units[i].z = -13 }
        check(watch(k).recommendation(k)?.lane == 1, "defender converges on keep")

        let a = stage(false, 2)
        a.breaches[1] = true
        a.remaining = Battle.duration - 30
        let columns: [Double] = [-7, 7, 0]
        for i in 0..<9 {
            let x: Double = Battle.laneX[a.units[i].lane] + columns[a.units[i].kind]
            place(a, i, x, 14)
        }
        let e = watch(a).recommendation(a)
        check(e?.lane == 2, "attacker exploits breach")

        let v = stage(false, 1)
        for i in 0..<9 { v.units[i].z = 12 }
        v.units[0].hp = 0
        place(v, 12, -30, -8)
        let shield = watch(v).recommendation(v)
        check(shield == nil || shield!.ids.allSatisfy { v.units[$0].kind == 0 }, "last screens are not stripped")
        v.units[4].hp = 0
        v.units[3].hp = 0
        v.units[5].hp = 0
        let screen = watch(v).recommendation(v)
        check(screen?.lane == 0 && screen?.ids == [6] || screen == nil && v.units[8].hp > 0, "ram screen only when a guard is spare")
        v.units[8].hp = 0
        let sent = watch(v).recommendation(v)
        check(sent?.lane == 0 && sent?.ids == [6], "exposed ram gets infantry screen")

        let h = stage(false, 1)
        for i in 0..<9 { h.units[i].z = 12 }
        place(h, 9, -30, -8)
        place(h, 10, -24, -8)
        h.units[1].hp = 0.2
        let back = watch(h).recommendation(h)
        check(back?.ids == [1] && back?.lane != 0, "shattered company withdraws")

        let old = stage(true, 2)
        crowd(old)
        for i in 9..<18 where old.units[i].lane != 0 { old.units[i].fatigue = i == 12 ? 0 : 1 }
        for i in 15..<18 { old.units[i].hp = 0 }
        for i in [13] { old.units[i].ammo = 0 }
        let choice = watch(old).recommendation(old)
        check(choice != nil && !choice!.ids.contains(13), "spent archers stay behind")
    }

    static func snapshot(_ b: Battle) -> [Double] {
        var out: [Double] = b.gates
        for u in b.units {
            out += [u.x, u.z, u.hp, u.fatigue]
            out += [Double(u.lane), Double(u.ammo), Double(u.target ?? -1)]
        }
        out.append(b.capture)
        out.append(b.remaining)
        return out
    }

    static func oppose(_ b: Battle) {
        let mine = b.units.filter { $0.attacker == b.playerAttacks && $0.hp > 0 }
        var weight = [0.0, 0.0, 0.0]
        for u in b.units where u.attacker != b.playerAttacks && u.hp > 0 { weight[u.lane] += u.hp }
        if b.playerAttacks {
            guard b.remaining < Battle.duration - 50 else { return }
            for lane in 0..<3 { weight[lane] += 1.5 * b.gates[lane] }
            let lane = (0..<3).min { weight[$0] < weight[$1] }!
            let movers = mine.filter { $0.lane != lane && $0.z > 3.6 && $0.target == nil }
            b.order(movers.prefix(4).map { $0.id }, lane: lane)
        } else {
            for u in mine { weight[u.lane] -= u.hp }
            let to = (0..<3).max { weight[$0] < weight[$1] }!
            let from = (0..<3).min { weight[$0] < weight[$1] }!
            guard weight[to] - weight[from] > 1.1 else { return }
            if let u = mine.first(where: { $0.lane == from }) { b.order([u.id], lane: to) }
        }
    }

    static func play(_ playerAttacks: Bool, _ level: Int, _ assisted: Bool, _ rival: Bool) -> (end: [Double], orders: Int, shots: Int, valid: Bool, winner: Bool?) {
        let b = Battle(attacker: playerAttacks, difficulty: level)
        let c = Commander()
        var orders = 0, shots = 0, valid = true
        for t in 0..<360 where b.winner == nil {
            let before = snapshot(b)
            c.observe(b, time: Double(t))
            let order = t % 12 == 0 ? c.recommendation(b) : nil
            let shell = t % 24 == 0 ? c.artillery(b) : nil
            valid = valid && snapshot(b) == before
            if rival && t % 10 == 5 { oppose(b) }
            if let r = order {
                orders += 1
                valid = valid && (0..<3).contains(r.lane) && !r.ids.isEmpty && Set(r.ids).count == r.ids.count
                    && r.ids.allSatisfy { b.units[$0].attacker != playerAttacks && b.units[$0].hp > 0 && b.units[$0].lane != r.lane }
                if assisted { for i in r.ids { b.units[i].lane = r.lane } }
            }
            if let p = shell {
                shots += 1
                valid = valid && abs(p.x) <= 46 && p.z >= -36 && p.z <= 50
                    && !b.units.contains { $0.attacker != playerAttacks && $0.hp > 0 && hypot($0.x - p.x, $0.z - p.z) < 13 }
            }
            b.step(1)
        }
        return (snapshot(b), orders, shots, valid, b.winner)
    }

    static func main() {
        let empty = Battle(attacker: true)
        check(Commander().recommendation(empty) == nil && Commander().artillery(empty) == nil, "silent before observation")
        perception()
        gunnery()
        manoeuvre()
        for side in [true, false] {
            for run in 0..<6 {
                let level = run % 3, rival = run > 2
                let base = play(side, level, false, rival), one = play(side, level, true, rival), two = play(side, level, true, rival)
                let name = { (w: Bool?) in w == nil ? "none" : w! ? "attackers" : "defenders" }
                let role = (side ? "defends" : "attacks") + (rival ? " against active player" : " against idle player")
                let before = "\(name(base.winner)) at \(Int(360 - base.end.last!))s"
                let after = "\(name(one.winner)) at \(Int(360 - one.end.last!))s"
                check(one.valid && base.valid, "match valid: AI \(role) \(level) orders \(one.orders) shots \(one.shots) baseline \(before) assisted \(after)")
                check(one.end == two.end && one.orders == two.orders, "match deterministic: AI \(role) \(level)")
            }
        }
        print(failures == 0 ? "all commander checks passed" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}

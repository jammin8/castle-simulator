import Foundation

struct Plan {
    let name: String
    let attacker: Bool
    let expected: Bool?
    let command: (Battle, Int) -> Void
}

struct Outcome: Equatable {
    let winner: Bool?
    let remaining: Double
    let capture: Double
    let gates: [Double]
    let state: [Double]
    let reserves: [Int]
}

@main
struct Balance {
    static func ids(_ b: Battle, _ team: Bool, _ kind: Int? = nil) -> [Int] {
        b.units.filter { $0.attacker == team && $0.hp > 0 && (kind == nil || $0.kind == kind) }.map(\.id)
    }

    static func rallyBusiest(_ b: Battle, _ team: Bool) {
        guard b.cooldown <= 0 else { return }
        let counts = (0..<3).map { lane in b.units.filter { $0.attacker == team && $0.hp > 0 && $0.lane == lane && $0.target != nil }.count }
        let lane = counts.indices.max { counts[$0] < counts[$1] }!
        if counts[lane] > 1 { b.rally(lane) }
    }

    static func opening(_ b: Battle, _ x: Double) -> Bool {
        b.gates.indices.contains { b.gates[$0] <= 0 && abs(x - Battle.laneX[$0]) <= 1.51 } ||
            b.breaches.indices.contains { b.breaches[$0] && abs(x - Battle.breachX[$0]) <= 2.01 }
    }

    static func match(_ b: Battle) {
        var need = [0.0, 0.0, 0.0], have = need
        for u in b.units where u.hp > 0 {
            if u.attacker { need[u.z < -3.6 ? 1 : u.lane] += u.hp } else { have[u.lane] += u.hp }
        }
        let scale = have.reduce(0, +) / max(0.01, need.reduce(0, +))
        let gap = (0..<3).map { need[$0] * scale - have[$0] }
        let to = gap.indices.max { gap[$0] < gap[$1] }!, from = gap.indices.min { gap[$0] < gap[$1] }!
        if gap[to] - gap[from] > 1.1,
           let id = b.units.filter({ !$0.attacker && $0.hp > 0 && $0.lane == from }).max(by: { $0.hp < $1.hp })?.id {
            b.order([id], lane: to)
        }
    }

    static func press(_ b: Battle, _ count: Int) {
        guard b.remaining < Battle.duration - 50 else { return }
        let cost = (0..<3).map { lane in
            b.units.filter { !$0.attacker && $0.lane == lane }.reduce(0) { $0 + $1.hp } + b.gates[lane] * 1.5
                - 0.25 * b.units.filter { $0.attacker && $0.lane == lane }.reduce(0) { $0 + $1.hp }
        }
        let lane = cost.indices.min { cost[$0] < cost[$1] }!
        let movers = b.units.filter { $0.attacker && $0.hp > 0 && $0.lane != lane && $0.z > 3.6 && $0.target == nil }
        b.order(Array(movers.map(\.id).prefix(count)), lane: lane)
    }

    static func check(_ value: Bool, _ message: String) {
        if !value { print("FAIL \(message)"); exit(1) }
    }

    static func run(_ plan: Plan, frame: Double = 1.0 / 60, verbose: Bool = false) -> Outcome {
        let b = Battle(attacker: plan.attacker)
        var second = -1
        var elapsed = 0.0
        while b.winner == nil && elapsed < Battle.duration + 1 {
            let now = Int(elapsed + 1e-6)
            if now != second {
                second = now
                plan.command(b, now)
                if verbose && now % 20 == 0 {
                    print(now, b.gates.map { Int($0 * 100) }, Int(b.capture * 100),
                          b.units.filter { $0.hp > 0 }.map { "\($0.attacker ? "A" : "D")\($0.kind)L\($0.lane)(\(Int($0.x)),\(Int($0.z)))\(Int($0.hp * 100))" }.joined(separator: " "))
                }
            }
            let before = b.units, held = b.reserves
            b.step(frame)
            elapsed += frame
            var called = [0, 0]
            for (old, new) in zip(before, b.units) where new.wave != old.wave {
                called[new.attacker ? 0 : 1] += 1
                check(old.hp == 0 && new.hp > 0.99 && new.wave == old.wave + 1, "replacement state")
                check(new.id == old.id && new.attacker == old.attacker && new.kind == old.kind && new.lane == old.lane, "replacement identity")
                check(new.attacker ? new.z > 46 : new.z < -20 && abs(new.x) > 43, "replacement entrance")
                check(!b.units.contains { $0.attacker != new.attacker && $0.hp > 0 && hypot($0.x - new.x, $0.z - new.z) < Battle.safeSpawn - 0.5 }, "safe entrance")
            }
            for (old, new) in zip(before, b.units) where new.hp > 0 && new.wave == old.wave {
                check((0...1).contains(new.fatigue) && (0...24).contains(new.ammo), "stamina and ammunition bounds")
                if new.ammo != old.ammo {
                    check(new.kind == 1 && new.ammo == old.ammo - 1 && new.lastShot - old.lastShot > 2.95, "shot interval")
                }
            }
            for army in 0..<2 {
                let due = b.waves[army].filter { $0 <= Battle.duration - b.remaining + 1e-6 }.count * Battle.waveSize
                check(b.readyReserves[army] == due - (Battle.reserveCount - b.reserves[army]) && b.readyReserves[army] >= 0, "wave timing")
                check(b.reserves[army] == held[army] - called[army] && b.reserves[army] >= 0, "reserve count")
                check(b.units.filter { $0.attacker == (army == 0) }.reduce(0) { $0 + $1.wave } == Battle.reserveCount - b.reserves[army], "wave count")
            }
            let live = b.units.filter { $0.hp > 0 }
            for (n, u) in live.enumerated() {
                check(u.x.isFinite && u.z.isFinite && (0...1).contains(u.hp), "unit bounds")
                check(abs(u.z) >= 3.59 || (u.attacker && opening(b, u.x)), "wall crossing")
                if let t = u.target { check(b.units[t].attacker != u.attacker && b.units[t].hp > 0, "target") }
                for v in live.dropFirst(n + 1) {
                    check(abs(u.x - v.x) >= 6 || abs(u.z - v.z) >= 5, "overlap \(u.id) \(v.id)")
                }
            }
            check(b.gates.allSatisfy { (0...1).contains($0) } && (0...1).contains(b.capture), "progress bounds")
        }
        check(b.winner != nil, "no result")
        return Outcome(winner: b.winner, remaining: b.remaining, capture: b.capture, gates: b.gates,
                       state: b.units.flatMap { [$0.x, $0.z, $0.hp, Double($0.wave), $0.fatigue, Double($0.ammo)] }, reserves: b.reserves)
    }

    static func main() {
        let plans = [
            Plan(name: "attack: no orders", attacker: true, expected: false) { _, _ in },
            Plan(name: "attack: rally only", attacker: true, expected: false) { b, _ in rallyBusiest(b, true) },
            Plan(name: "attack: mass centre at start", attacker: true, expected: false) { b, t in
                if t == 0 { b.order(ids(b, true), lane: 1) }
                rallyBusiest(b, true)
            },
            Plan(name: "attack: mass left at start", attacker: true, expected: false) { b, t in
                if t == 0 { b.order(ids(b, true), lane: 0) }
                rallyBusiest(b, true)
            },
            Plan(name: "attack: breach all, infantry left at 56s", attacker: true, expected: true) { b, t in
                if t == 56 { b.order(ids(b, true, 0), lane: 0) }
                rallyBusiest(b, true)
            },
            Plan(name: "attack: breach all, infantry right at 56s", attacker: true, expected: true) { b, t in
                if t == 56 { b.order(ids(b, true, 0), lane: 2) }
                rallyBusiest(b, true)
            },
            Plan(name: "attack: breach all, everyone centre at 64s", attacker: true, expected: true) { b, t in
                if t == 64 { b.order(ids(b, true), lane: 1) }
                rallyBusiest(b, true)
            },
            Plan(name: "attack: press weakest lane every 5s", attacker: true, expected: true) { b, t in
                if t % 5 == 0 { press(b, 2) }
                rallyBusiest(b, true)
            },
            Plan(name: "attack: press weakest lane every 10s", attacker: true, expected: true) { b, t in
                if t % 10 == 0 { press(b, 4) }
                rallyBusiest(b, true)
            },
            Plan(name: "defend: no orders", attacker: false, expected: true) { _, _ in },
            Plan(name: "defend: rally only", attacker: false, expected: true) { b, _ in rallyBusiest(b, false) },
            Plan(name: "defend: abandon flanks", attacker: false, expected: nil) { b, t in
                if t == 0 { b.order(ids(b, false), lane: 1) }
                rallyBusiest(b, false)
            },
            Plan(name: "defend: mass wrong flank", attacker: false, expected: true) { b, t in
                if t == 0 { b.order(ids(b, false), lane: 0) }
            },
            Plan(name: "defend: match pressure every 1s + rally", attacker: false, expected: false) { b, t in
                if t % 1 == 0 { match(b) }
                rallyBusiest(b, false)
            },
            Plan(name: "defend: match pressure every 3s + rally", attacker: false, expected: false) { b, t in
                if t % 3 == 0 { match(b) }
                rallyBusiest(b, false)
            },
            Plan(name: "defend: match pressure every 6s + rally", attacker: false, expected: false) { b, t in
                if t % 6 == 0 { match(b) }
                rallyBusiest(b, false)
            }
        ]
        let verbose = CommandLine.arguments.dropFirst().first
        rules()
        var failed = false
        for plan in plans {
            let result = run(plan, verbose: verbose.map { plan.name.contains($0) } ?? false)
            let pass = plan.expected == nil || result.winner == plan.expected
            failed = failed || !pass
            let live = [true, false].map { team in (0..<18).filter { ($0 < 9) == team && result.state[$0 * 6 + 2] > 0 }.count }
            print("\(pass ? "ok  " : "FAIL") \(plan.name): \(result.winner == true ? "ATTACKERS" : "DEFENDERS") at \(String(format: "%.1f", Battle.duration - result.remaining))s capture \(String(format: "%.2f", result.capture)) alive A\(live[0]) D\(live[1]) reserves \(result.reserves)")
            check(run(plan) == result, "determinism")
            check(run(plan, frame: 1.0 / 30) == result, "frame rate independence")
        }
        print(failed ? "BALANCE FAILED" : "all checks passed")
        exit(failed ? 1 : 0)
    }

    static func shells() {
        for open in [[0], [1], [0, 1]] {
            let b = Battle(attacker: true)
            for side in open { b.breaches[side] = true }
            for i in 9..<18 { b.units[i].hp = 0.01 }
            var used = Set<Int>(), centre = false
            for _ in 0..<(60 * 60) where b.winner == nil {
                for lane in 0..<3 { b.gates[lane] = lane == 1 && b.remaining < Battle.duration - 30 ? 0 : 1 }
                b.step(1.0 / 60)
                let live = b.units.filter { $0.hp > 0 }
                for (n, u) in live.enumerated() {
                    for v in live.dropFirst(n + 1) { check(abs(u.x - v.x) >= 6 || abs(u.z - v.z) >= 5, "breach overlap") }
                    guard abs(u.z) < 3.59 else { continue }
                    check(u.attacker && opening(b, u.x), "breach wall")
                    if let side = open.first(where: { abs(u.x - Battle.breachX[$0]) <= 2.01 }) {
                        check(u.lane == side * 2, "breach lane")
                        used.insert(u.id)
                    } else {
                        check(u.lane == 1, "centre gate")
                        centre = true
                    }
                }
            }
            check(open.allSatisfy { side in used.contains { b.units[$0].lane == side * 2 } } && used.count >= 2 && centre, "breach traversal \(open) \(used) \(centre)")
            print("ok   breach \(open): companies \(used.sorted()) crossed with its gate shut, centre used the main gate")
        }
        let b = Battle(attacker: true)
        b.units[9].hp -= 5
        b.gates[0] -= 5
        b.step(1.0 / 60)
        check(b.units[9].hp == 0 && b.gates[0] == 0, "shell clamp")
        b.step(b.waves[1][0] - 0.5)
        check(b.reserves[1] == 9 && b.units[9].hp == 0 && b.readyReserves == [0, 0], "wave held")
        b.step(1)
        check(b.reserves[1] < 9 && b.units[9].hp > 0 && b.units[9].wave == 1, "shell casualty replaced")
    }

    static func waves() {
        for attacker in [true, false] {
            for difficulty in 0..<3 {
                let b = Battle(attacker: attacker, difficulty: difficulty)
                let mine = attacker ? 0 : 1, theirs = 1 - mine
                check(b.waves.allSatisfy { $0.count == 3 }, "wave total")
                for n in 0..<3 {
                    let gap = b.waves[mine][n] - b.waves[theirs][n]
                    check(difficulty == 0 ? gap < 0 : difficulty == 1 ? gap == 0 : gap > 0, "wave order")
                }
                var ready = [[Double]](repeating: [], count: 2)
                while b.nextWave != nil || ready[theirs].count < 3 {
                    for i in b.units.indices { b.units[i].hp = 1 }
                    b.gates = [1, 1, 1]
                    let time = Battle.duration - b.remaining
                    if let next = b.nextWave { check(abs(next - (b.waves[mine][ready[mine].count] - time)) < 1e-6, "next wave clock") }
                    let old = b.readyReserves
                    b.step(1.0 / 60)
                    for army in 0..<2 where b.readyReserves[army] != old[army] {
                        check(b.readyReserves[army] == old[army] + 3, "wave size")
                        ready[army].append(Battle.duration - b.remaining)
                    }
                    check(b.winner == nil && b.reserves == [9, 9], "wave held while full")
                }
                for army in 0..<2 {
                    check(zip(ready[army], b.waves[army]).allSatisfy { abs($0 - $1) < 0.02 }, "release time")
                }
                check(b.readyReserves == [9, 9] && b.nextWave == nil, "all waves ready")
                b.units[mine * 9].hp = 0
                b.step(Battle.musterTime + 0.1)
                check(b.readyReserves[mine] == 8 && b.reserves[mine] == 8 && b.units[mine * 9].hp > 0, "vacancy filled")
                print("ok   waves: \(attacker ? "attack" : "defend") difficulty \(difficulty) player \(b.waves[mine]) enemy \(b.waves[theirs])")
            }
        }
        check(Battle(attacker: true).difficulty == 1 && Battle(attacker: true, difficulty: 9).difficulty == 2 && Battle(attacker: true, difficulty: -1).difficulty == 0, "difficulty range")
    }

    static func rules() {
        let b = Battle(attacker: true)
        check(b.units.count == 18 && b.units.enumerated().allSatisfy { $0.offset == $0.element.id }, "ids")
        check(b.reserves == [9, 9] && (b.units.count + b.reserves.reduce(0, +)) * Battle.companySize == 2880, "army size")
        b.order([0, 9, 99, -1], lane: 2)
        check(b.units[0].lane == 2 && b.units[9].lane == 0, "ownership")
        b.order([0], lane: 7)
        check(b.units[0].lane == 2, "lane validation")
        b.rally(5)
        check(b.cooldown == 0, "invalid rally")
        b.rally(1)
        check(b.cooldown == Battle.rallyCooldown, "rally")
        b.rally(2)
        check(b.units[8].rallied == 0, "rally cooldown")
        shells()
        waves()
        b.step(.nan)
        b.step(-1)
        check(b.remaining == Battle.duration, "invalid step")
    }
}

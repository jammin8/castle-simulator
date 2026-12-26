import Foundation

typealias Spot = Site.Spot
nonisolated(unsafe) var failures = 0
func check(_ name: String, _ ok: Bool, _ note: String = "") { print(ok ? "ok  " : "FAIL", name, note); if !ok { failures += 1 } }
func far(_ a: Spot, _ b: Spot) -> Double { hypot(a.x - b.x, a.z - b.z) }
func height(_ p: Spot) -> Double { Siege.Ground.height(p.x, p.z) }

final class Couriers {
    struct Run {
        let person: Int, company: Int, to: Spot, left: Double, crossing: Bool
        var at: Spot, path: [Spot], trail: [Spot] = [], feared: [RunnerWay.Threat] = [], planned = 0.0, still = false, back = false
    }
    nonisolated(unsafe) static var notice = 23.0
    let straight: Bool
    var dice: Siege.Dice
    var runs: [Run] = [], next = 70000, sent = 0, home = 0, lost = 0, returned = 0, hard = 0, hardLost = 0, pairs = 0, pairsHome = 0, turns = 0, noWay = 0, time = 0.0
    var hold: [Int: Double] = [:], partner: [Int: Int] = [:], arrived: Set<Int> = [], plans: [Double] = [], longest = 0
    let way = RunnerWay()

    init(_ seed: UInt64, _ straight: Bool) { dice = Siege.Dice(seed: seed, stream: 987); self.straight = straight }

    func threats(_ s: Siege, _ ids: [Int]) -> [RunnerWay.Threat] {
        ids.map { let u = s.units[$0]; return RunnerWay.Threat(at: Spot(u.x, u.z), eye: s.feet($0) + 1.7, bows: u.kind == 1) }
    }

    func plan(_ c: Chart, _ from: Spot, _ to: Spot, _ t: [RunnerWay.Threat], _ shun: [Spot] = []) -> [Spot]? {
        if straight { return [to] }
        var best = [Double](), last: [Spot]?
        for turn in 0..<(CommandLine.arguments.contains("time") ? 3 : 1) {
            var parts: [Double] = []
            let a = DispatchTime.now().uptimeNanoseconds, search = RunnerSearch(way, c, from: from, to: to, threats: t, shun: shun)
            parts.append(Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6)
            while !search.over {
                let b = DispatchTime.now().uptimeNanoseconds
                search.run(60)
                parts.append(Double(DispatchTime.now().uptimeNanoseconds - b) / 1e6)
            }
            best = turn == 0 ? parts : zip(best, parts).map { min($0, $1) }
            last = search.path
        }
        plans += best
        longest = max(longest, best.count)
        return last
    }

    func spotted(_ s: Siege, _ r: Run, _ foe: Int) -> Bool {
        let u = s.units[foe], d = hypot(u.x - r.at.x, u.z - r.at.z), n = s.night, eye = s.feet(foe) + 1.7, high = height(r.at) + (r.still ? 0.7 : 1.5)
        let range = Couriers.notice * (1 - 0.6 * Siege.Ground.map.hide[Siege.Ground.cell(r.at.x, r.at.z)]) * (1 - 0.35 * n.storm) * n.companies[foe].people.night * (r.still ? 0.6 : 1) + min(8, max(0, (eye - high) * 0.6))
        guard d < max(4, range) else { return false }
        for k in 1..<max(2, Int(d / 3)) {
            let t = Double(k) / Double(max(2, Int(d / 3))), x = r.at.x + (u.x - r.at.x) * t, z = r.at.z + (u.z - r.at.z) * t
            if height(Spot(x, z)) > high + (eye - high) * t { return false }
        }
        for w in Site.walls where n.companies[foe].perch != w.id {
            guard let t = Siege.crossing(r.at, Spot(u.x, u.z), w.from, w.to) else { continue }
            let q = Spot(r.at.x + (u.x - r.at.x) * t, r.at.z + (u.z - r.at.z) * t)
            if Site.gates.contains(where: { far($0.at, q) < $0.width / 2 && n.gates[$0.id] <= 0 }) || Siege.sections.contains(where: { far($0.at, q) < 6 && n.sections[$0.id] <= 0 }) { continue }
            if height(q) + w.height > high + (eye - high) * t { return false }
        }
        return true
    }

    func step(_ s: Siege, _ k: Knowledge) {
        guard s.night.ticks % 60 == 0 else { return }
        let now = s.clock
        for n in runs.indices.reversed() {
            var r = runs[n]
            let side = s.units[r.company].attacker
            let foes = s.units.filter { $0.attacker != side && $0.hp > 0 && !s.night.companies[$0.id].routed && s.night.late[$0.id] == nil && hypot($0.x - r.at.x, $0.z - r.at.z) < 60 }.map(\.id)
            k.watch(r.person, at: r.at, eye: height(r.at) + 1.6)
            var caught = false
            for f in foes where spotted(s, r, f) {
                let u = s.units[f], d = hypot(u.x - r.at.x, u.z - r.at.z)
                let chance = d < 14 ? 0.12 : u.kind == 1 && u.ammo > 0 && d < 34 ? 0.05 : 0
                if chance > 0, dice.next() < chance { caught = true }
            }
            if caught {
                k.fallen(r.person)
                lost += 1
                if r.crossing { hardLost += 1 }
                runs.remove(at: n)
                continue
            }
            if !straight {
                let seen = k.sighted(r.person).filter { now - $0.seenAt < 4 && far(Spot($0.x, $0.z), r.at) < 60 }.map(\.id), known = threats(s, seen)
                let fresh = known.contains { t in !r.feared.contains { far($0.at, t.at) < 9 } }
                if fresh && now - r.planned >= 4 || r.still && now - r.planned >= 10 {
                    r.feared = known + r.feared.filter { o in !known.contains { far($0.at, o.at) < 25 } && far(o.at, r.at) > 12 }
                    r.planned = now
                    turns += 1
                    if let p = plan(k.scout(r.person)!, r.at, r.back ? s.night.companies[r.company].goal : r.to, r.feared) { r.path = p }
                }
                let soon = r.path.prefix(6), close = known.contains { t in soon.contains { far($0, t.at) < 14 } && far(t.at, r.at) > 14 }
                r.still = close
                if let t = known.min(by: { far($0.at, r.at) < far($1.at, r.at) }), far(t.at, r.at) < 18, let old = r.trail.last(where: { far($0, t.at) > far(r.at, t.at) + 4 && far($0, r.at) < 20 }), close { r.path = [old]; r.still = false; r.planned = now - 2 }
                if now - r.left > 600, !r.back { r.back = true; r.planned = 0; r.feared = []; r.still = true }
            }
            if !r.still {
                var left = 2.0 * Siege.Ground.ease(Siege.Ground.cell(r.at.x, r.at.z), 0)
                if straight { left = 1.6 / 1.4 }
                while left > 0, let p = r.path.first {
                    let d = far(p, r.at)
                    if d <= left { r.at = p; left -= d; r.path.removeFirst() } else { r.at = Spot(r.at.x + (p.x - r.at.x) * left / d, r.at.z + (p.z - r.at.z) * left / d); left = 0 }
                }
                if r.trail.last.map({ far($0, r.at) > 3 }) ?? true { r.trail.append(r.at); if r.trail.count > 12 { r.trail.removeFirst() } }
            }
            if far(r.at, r.to) < 4 {
                _ = k.deliver([r.person], at: now)
                home += 1
                time += now - r.left
                if let id = partner[r.person], arrived.insert(id).inserted { pairsHome += 1 }
                hold[r.company] = now + 60
                runs.remove(at: n)
            } else if r.back, far(r.at, Spot(s.units[r.company].x, s.units[r.company].z)) < 20 || now - r.left > 1100 {
                k.fallen(r.person)
                returned += 1
                runs.remove(at: n)
            } else { runs[n] = r }
        }
        for u in s.units where u.hp > 0.1 && s.night.late[u.id] == nil && now >= hold[u.id] ?? 0 && k.waiting(u.id) >= 4 {
            let from = Spot(u.x, u.z), to = s.post(u.attacker), seen = s.units.filter { $0.attacker != u.attacker && $0.hp > 0 && k.eyes(on: $0.id).contains(u.id) }.map(\.id)
            if !straight, seen.contains(where: { hypot(s.units[$0].x - u.x, s.units[$0].z - u.z) < 14 }) { continue }
            let t = threats(s, seen), many = !straight && k.waiting(u.id) >= 12, crossing = u.attacker && Siege.ring(from) > 0
            guard let first = plan(k.company(u.id), from, to, t) else { noWay += 1; hold[u.id] = now + 60; continue }
            var ways = [first]
            if many, let second = plan(k.company(u.id), from, to, t, first) { ways.append(second); pairs += 1 }
            for p in ways {
                k.leave(next, from: u.id, at: from)
                runs.append(Run(person: next, company: u.id, to: to, left: now, crossing: crossing, at: from, path: p, feared: t, planned: now))
                if ways.count > 1 { partner[next] = pairs }
                next += 1
                sent += 1
                if crossing { hard += 1 }
            }
            hold[u.id] = now + max(120, far(from, to) * 2)
        }
    }
}

@main struct Check {
    static func main() {
        let a = CommandLine.arguments
        guard a.count > 3, let from = UInt64(a[1]), let to = UInt64(a[2]) else { print("from to careful|straight"); return }
        if a.count > 4, let v = Double(a[4]) { Couriers.notice = v }
        var longest = 0, sent = 0, lost = 0, easy = 0, easyLost = 0, plans: [Double] = []
        for seed in from...to {
            var start = Siege.Start()
            start.seed = seed
            start.options.orderDelay = 1
            let k = Knowledge(), s = Siege(start, modules: [k]), men = Couriers(seed, a[3] == "straight")
            var most = 0
            while !s.over { s.tick(); men.step(s, k); most = max(most, s.night.line) }
            let map = k.known(k.side(true))
            print("night", seed, a[3], "winner", s.winner == true ? "host" : "garrison", "line", most, "runners", men.sent, "home", men.home, "lost", men.lost, "gave up", men.returned, "crossing the front", men.hard, "lost", men.hardLost,
                  "pairs", men.pairs, "one home", men.pairsHome, "no way", men.noWay, "replans", men.turns, "mean s", Int(men.time / Double(max(1, men.home))), String(format: "map near %.0f %% far %.0f %%", map.0 * 100, map.1 * 100))
            sent += men.sent; lost += men.lost; easy += men.sent - men.hard; easyLost += men.lost - men.hardLost; plans += men.plans; longest = max(longest, men.longest)
        }
        plans.sort()
        print("sum", sent, "lost", lost, "ordinary", easy, "lost", easyLost, plans.isEmpty ? "" : String(format: "plan, per part of 60 cells: mean %.3f ms, 99.9 %% %.3f, worst %.3f; most parts %d", plans.reduce(0, +) / Double(plans.count), plans[plans.count * 999 / 1000], plans.last!, longest))
    }
}

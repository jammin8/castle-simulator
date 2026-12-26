import Foundation

final class Commander {
    private struct Contact {
        var id: Int
        var kind: Int
        var hp: Double
        var x: Double
        var z: Double
        var vx: Double
        var vz: Double
        var seen: Double
    }

    private struct Track {
        var x: Double
        var z: Double
        var vx: Double
        var vz: Double
        var lane: Int
        var moved: Double
    }

    private weak var battle: Battle?
    private var now = 0.0
    private var contacts: [Int: Contact] = [:]
    private var tracks: [Int: Track] = [:]
    private var scouted = [0.0, 0.0, 0.0]
    private var focus: Int?

    private static let blast = 9.0
    private static let danger = 13.0
    private static let flight = 3.0
    private static let attack = [[0.060, 0.096, 0.043], [0.026, 0.031, 0.019], [0.024, 0.030, 0.018]]
    private static let defend = [[0.046, 0.075, 0.055], [0.020, 0.024, 0.012], [0.056, 0.080, 0.060]]

    init() {}

    func observe(_ b: Battle, time: Double) {
        guard time.isFinite else { return }
        if battle !== b || time < now { reset(b, time) }
        guard time > now || tracks.isEmpty else { return }
        now = time
        let team = !b.playerAttacks
        let friends = b.units.filter { $0.attacker == team && $0.hp > 0 }
        for u in friends {
            var t = tracks[u.id] ?? Track(x: u.x, z: u.z, vx: 0, vz: 0, lane: u.lane, moved: -100)
            let v = velocity(t.x, t.z, u.x, u.z, 1)
            t.vx = v.0
            t.vz = v.1
            t.x = u.x
            t.z = u.z
            if t.lane != u.lane {
                t.lane = u.lane
                t.moved = now
            }
            tracks[u.id] = t
        }
        let alive = Set(friends.map(\.id))
        tracks = tracks.filter { alive.contains($0.key) }

        let level = b.difficulty
        var spotted = Set<Int>()
        for u in b.units where u.attacker != team && u.hp > 0 && visible(u, friends, b) {
            spotted.insert(u.id)
            var v = (0.0, 0.0)
            if let old = contacts[u.id], now > old.seen {
                v = velocity(old.x, old.z, u.x, u.z, now - old.seen)
            }
            contacts[u.id] = Contact(id: u.id, kind: u.kind, hp: u.hp, x: u.x, z: u.z, vx: v.0, vz: v.1, seen: now)
        }
        let memory = memorySpan(level)
        contacts = contacts.filter { id, c in
            if spotted.contains(id) { return true }
            if now - c.seen > memory { return false }
            let p = project(c, now - c.seen, b)
            return !friends.contains { hypot($0.x - p.x, $0.z - p.z) < sight($0, level) * 0.85 }
        }
        for lane in 0..<3 {
            let z = team ? -13.0 : 14.0
            if friends.contains(where: { hypot($0.x - Battle.laneX[lane], $0.z - z) <= sight($0, level) }) {
                scouted[lane] = now
            }
        }
    }

    func recommendation(_ b: Battle) -> (ids: [Int], lane: Int)? {
        guard battle === b, b.winner == nil, !tracks.isEmpty else { return nil }
        return b.playerAttacks ? defence(b) : assault(b)
    }

    func artillery(_ b: Battle) -> (x: Double, z: Double)? {
        guard battle === b, b.winner == nil, !tracks.isEmpty else { return nil }
        let team = !b.playerAttacks
        let fresh = [2.0, 4, 6][b.difficulty]
        let marks = contacts.values.filter { now - $0.seen <= fresh }.sorted { $0.id < $1.id }.map { c -> (x: Double, z: Double, worth: Double) in
            let p = project(c, now - c.seen + Commander.flight, b)
            let role: Double = [1, 1.1, team ? 1.2 : 1.6][c.kind]
            let health: Double = 0.4 + 0.6 * c.hp
            let recency: Double = 1 - 0.08 * (now - c.seen)
            return (p.x, p.z, role * health * recency)
        }
        var aims = marks.map { (x: $0.x, z: $0.z) }
        for i in marks.indices {
            for j in marks.indices where j > i && hypot(marks[i].x - marks[j].x, marks[i].z - marks[j].z) < Commander.blast * 1.6 {
                aims.append(((marks[i].x + marks[j].x) / 2, (marks[i].z + marks[j].z) / 2))
            }
        }
        var best: (x: Double, z: Double)?
        var score = [0.9, 0.7, 0.55][b.difficulty]
        for var p in aims {
            if !team {
                if p.z >= 0 { p.z = max(8, p.z) } else { p.z = min(-8, p.z) }
            }
            p.x = min(46, max(-46, p.x))
            p.z = min(50, max(-36, p.z))
            guard safe(p.x, p.z, b) else { continue }
            var value = 0.0
            for m in marks {
                let miss: Double = hypot(m.x - p.x, m.z - p.z)
                value += m.worth * max(0, 1 - miss / Commander.blast)
            }
            if value > score + 1e-9 {
                score = value
                best = p
            }
        }
        if best == nil, team, b.difficulty > 0 {
            let sides = (0..<2).filter { !b.breaches[$0] && b.gates[$0 * 2] > 0 && safe(Battle.breachX[$0], 0, b) }
            if let side = focus == 2 && sides.contains(1) ? 1 : sides.first {
                return (Battle.breachX[side], 0)
            }
        }
        return best
    }

    private func reset(_ b: Battle, _ time: Double) {
        battle = b
        now = time
        contacts = [:]
        tracks = [:]
        scouted = [time, time, time]
        focus = nil
    }

    private func memorySpan(_ level: Int) -> Double { [14.0, 24, 36][level] }

    private func sight(_ u: Unit, _ level: Int) -> Double {
        let base: Double = [20.0, 26, 18][u.kind]
        let skill: Double = [-2.0, 0, 3][level]
        return base + skill - 2 * u.fatigue
    }

    private func visible(_ foe: Unit, _ friends: [Unit], _ b: Battle) -> Bool {
        let lit = abs(foe.z) < 9 && Battle.laneX.contains { abs(foe.x - $0) < 9 }
        let shot = Battle.duration - b.remaining - foe.lastShot
        let flash = foe.kind == 1 && shot >= 0 && shot < 1.5
        return friends.contains {
            let reach = sight($0, b.difficulty) + (lit ? 10 : 0)
            return hypot($0.x - foe.x, $0.z - foe.z) <= (flash ? max(38, reach) : reach)
        }
    }

    private func velocity(_ x0: Double, _ z0: Double, _ x1: Double, _ z1: Double, _ dt: Double) -> (Double, Double) {
        let vx = (x1 - x0) / dt, vz = (z1 - z0) / dt
        return hypot(vx, vz) <= 6 ? (vx, vz) : (0, 0)
    }

    private func project(_ c: Contact, _ ahead: Double, _ b: Battle) -> (x: Double, z: Double) {
        let t = min(ahead, 10)
        let x = min(46, max(-46, c.x + c.vx * t))
        var z = min(50, max(-36, c.z + c.vz * t))
        let hole = (0..<3).contains { b.gates[$0] <= 0 && abs(x - Battle.laneX[$0]) < 4 }
            || (0..<2).contains { b.breaches[$0] && abs(x - Battle.breachX[$0]) < 5 }
        if c.z > 3.6 && (b.playerAttacks ? !hole : true) { z = max(5, z) }
        if c.z < -3.6 && !b.playerAttacks { z = min(-5, z) }
        return (x, z)
    }

    private func confidence(_ c: Contact, _ level: Int) -> Double {
        max(0, 1 - (now - c.seen) / memorySpan(level))
    }

    private func safe(_ x: Double, _ z: Double, _ b: Battle) -> Bool {
        let team = !b.playerAttacks
        for u in b.units where u.attacker == team && u.hp > 0 {
            let t = tracks[u.id]
            for step in 0...3 {
                let px = u.x + (t?.vx ?? 0) * Double(step), pz = u.z + (t?.vz ?? 0) * Double(step)
                if hypot(px - x, pz - z) < Commander.danger { return false }
            }
        }
        return true
    }

    private func strength(_ u: Unit) -> Double {
        let full: Double = min(1, Double(max(0, u.ammo)) / 6)
        let quiver: Double = u.kind == 1 ? 0.35 + 0.65 * full : 1
        return u.hp * (1 - 0.23 * u.fatigue) * quiver
    }

    private func opened(_ lane: Int, _ b: Battle) -> Bool {
        b.gates[lane] <= 0 || (lane != 1 && b.breaches[lane / 2])
    }

    private func sector(_ c: Contact, _ b: Battle) -> Int {
        let p = project(c, now - c.seen + Commander.flight, b)
        if b.playerAttacks && c.z < -3.6 { return 1 }
        for side in 0..<2 where b.breaches[side] && abs(p.x - Battle.breachX[side]) < 6 { return side * 2 }
        return p.x < -15 ? 0 : p.x > 15 ? 2 : 1
    }

    private func matchup(_ u: Unit, _ lane: Int, _ b: Battle) -> Double {
        let mine = u.attacker ? Commander.attack : Commander.defend
        let theirs = u.attacker ? Commander.defend : Commander.attack
        var total = 0.0, weight = 0.0
        for c in contacts.values.sorted(by: { $0.id < $1.id }) where sector(c, b) == lane {
            let w = c.hp * confidence(c, b.difficulty)
            let ratio = mine[u.kind][c.kind] / theirs[c.kind][u.kind]
            total += w * min(2.5, ratio)
            weight += w
        }
        return weight > 0.05 ? total / weight : 1
    }

    private func threats(_ b: Battle) -> [Double] {
        var out = [0.0, 0.0, 0.0]
        for c in contacts.values.sorted(by: { $0.id < $1.id }) {
            var value = c.hp * confidence(c, b.difficulty)
            if b.playerAttacks {
                if c.z < -3.6 { value *= 1.5 } else if c.z > 30 { value *= 0.7 }
                if c.kind == 2 && c.z > 3.6 { value *= 1.35 }
            } else if c.kind == 2 {
                value *= 1.2
            }
            out[sector(c, b)] += value
        }
        for lane in 0..<3 {
            let doubt: Double = min(1, (now - scouted[lane]) / 30)
            out[lane] += doubt * (b.playerAttacks ? 0.8 : 1.8)
        }
        return out
    }

    private func rested(_ u: Unit) -> Bool { now - (tracks[u.id]?.moved ?? -100) >= 15 }

    private func engaged(_ u: Unit, _ b: Battle) -> Bool {
        guard let t = u.target, b.units.indices.contains(t), b.units[t].hp > 0 else { return false }
        return abs(u.x - b.units[t].x) <= 7.2 && abs(u.z - b.units[t].z) <= 6.2
    }

    private func pick(_ pool: [Unit], _ lane: Int, _ count: Int, _ b: Battle) -> [Int] {
        var ranked: [(id: Int, score: Double)] = []
        for u in pool {
            let fit: Double = matchup(u, lane, b)
            var score: Double = strength(u) * (0.6 + 0.4 * fit)
            score -= abs(Battle.laneX[lane] - u.x) / 60
            score -= 0.3 * u.fatigue
            if u.target != nil { score -= 0.35 }
            ranked.append((u.id, score))
        }
        ranked.sort { a, c in a.score == c.score ? a.id < c.id : a.score > c.score }
        return ranked.prefix(count).map { $0.id }
    }

    private func retreat(_ force: [Unit], _ threat: [Double], _ b: Battle) -> (ids: [Int], lane: Int)? {
        for u in force.sorted(by: { $0.hp == $1.hp ? $0.id < $1.id : $0.hp < $1.hp }) where u.hp < 0.32 && rested(u) {
            guard threat[u.lane] > 0.6, !(u.attacker && u.kind == 2 && u.z < 8) else { continue }
            guard force.contains(where: { $0.id != u.id && $0.lane == u.lane && $0.hp > 0.45 }) else { continue }
            let refuge = (0..<3).filter { $0 != u.lane }.min { threat[$0] < threat[$1] }!
            if threat[refuge] + 0.8 < threat[u.lane] { return ([u.id], refuge) }
        }
        return nil
    }

    private func defence(_ b: Battle) -> (ids: [Int], lane: Int)? {
        let level = b.difficulty
        let force = b.units.filter { !$0.attacker && $0.hp > 0 }
        let threat = threats(b)
        var need = threat
        for lane in 0..<3 where opened(lane, b) && threat[lane] > 0.3 { need[lane] += 0.6 }
        let intruders = contacts.values.contains { $0.z < -3.6 && confidence($0, level) > 0.5 }
        let crisis = intruders || b.capture > 0.02
        if crisis { need[1] += 1 + 3 * b.capture }
        guard need.reduce(0, +) > 0.5 else { return nil }
        var have = [0.0, 0.0, 0.0]
        for u in force { have[u.lane] += strength(u) }
        let scale = have.reduce(0, +) / need.reduce(0, +)
        let gap = (0..<3).map { need[$0] * scale - have[$0] }
        let to = crisis && gap[1] > 0 ? 1 : (0..<3).max { gap[$0] < gap[$1] }!
        let threshold = crisis ? 0.9 : [2.6, 1.8, 1.3][level]
        for from in (0..<3).filter({ $0 != to }).sorted(by: { gap[$0] < gap[$1] }) {
            let spread = gap[to] - gap[from]
            guard spread > threshold else { continue }
            let pool = force.filter { $0.lane == from && $0.hp >= 0.32 && rested($0) && !engaged($0, b) }
            let garrison = force.filter { $0.lane == from }.count
            let spare = garrison - (threat[from] > 0.3 ? 1 : 0)
            let count = min(spare, min(level + 1, max(1, Int(spread / 2))))
            let ids = count > 0 ? pick(pool, to, count, b) : []
            if !ids.isEmpty { return (ids, to) }
        }
        return level > 0 ? retreat(force, threat, b) : nil
    }

    private func assault(_ b: Battle) -> (ids: [Int], lane: Int)? {
        let level = b.difficulty
        let force = b.units.filter { $0.attacker && $0.hp > 0 && $0.z > 3.6 }
        guard !force.isEmpty else { return nil }
        let threat = threats(b)
        let late = b.remaining < 110
        let cost = (0..<3).map { lane -> Double in
            let mass = force.filter { $0.lane == lane }.reduce(0) { $0 + strength($1) }
            let ram = force.contains { $0.lane == lane && $0.kind == 2 }
            let shut: Double = b.gates[lane] * 1.5 + (ram ? 0 : 0.6)
            let barrier: Double = opened(lane, b) ? -0.8 : shut
            return threat[lane] + barrier - 0.25 * mass
        }
        let best = (0..<3).min { cost[$0] < cost[$1] }!
        if let old = focus {
            if cost[best] + [1.4, 1.0, 0.7][level] < cost[old] { focus = best }
        } else {
            focus = best
        }
        let goal = focus!

        for ram in force where ram.kind == 2 && !opened(ram.lane, b) && threat[ram.lane] > 0.4 {
            if force.contains(where: { $0.lane == ram.lane && $0.kind == 0 && $0.hp >= 0.32 }) { continue }
            let guards = force.filter { u in
                guard u.kind == 0, u.hp >= 0.32, u.lane != ram.lane, rested(u), !engaged(u, b) else { return false }
                if opened(u.lane, b) && u.lane == goal { return false }
                let charge = force.contains { $0.kind == 2 && $0.lane == u.lane }
                let peers = force.filter { $0.kind == 0 && $0.lane == u.lane && $0.hp >= 0.32 }.count
                return !charge || peers > 1
            }
            let ids = pick(guards, ram.lane, 1, b)
            if !ids.isEmpty { return (ids, ram.lane) }
        }
        if level > 0, !late, let out = retreat(force, threat, b) { return out }
        guard Battle.duration - b.remaining > 20 else { return nil }
        let open = opened(goal, b)
        let ramThere = force.contains { $0.kind == 2 && $0.lane == goal }
        let pool = force.filter { u in
            guard u.lane != goal, rested(u), !engaged(u, b), late || u.hp >= 0.32 else { return false }
            if opened(u.lane, b) && u.z < 9 { return false }
            if !open && !late && u.fatigue > 0.85 { return false }
            if u.kind == 2 { return open || late || opened(u.lane, b) || !ramThere }
            if u.kind == 0 && !open && !opened(u.lane, b) && !late {
                let ram = force.contains { $0.kind == 2 && $0.lane == u.lane }
                let screens = force.filter { $0.kind == 0 && $0.lane == u.lane && $0.hp >= 0.32 }.count
                return !ram || screens > 1
            }
            return true
        }
        let ids = pick(pool, goal, late ? 9 : [2, 3, 4][level], b)
        return ids.isEmpty ? nil : (ids, goal)
    }
}

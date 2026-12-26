import Foundation

struct Unit {
    var id: Int
    var attacker: Bool
    var kind: Int
    var lane: Int
    var x: Double
    var z: Double
    var hp: Double = 1
    var target: Int? = nil
    var rallied: Double = 0
    var wave = 0
    var fatigue = 0.0
    var ammo = 24
    var reload = 0.0
    var lastShot = -100.0
    fileprivate var march: Double = 0
    fileprivate var side: Double = 1
    fileprivate var yield: Double = 0
    fileprivate var idle: Double = 0
    fileprivate var muster: Double = 0
}

final class Battle {
    static let laneX: [Double] = [-30, 0, 30]
    static let duration = 360.0
    static let reserveCount = 9
    static let breachX = [-15.0, 15.0]
    static let breachWidth = 10.0
    static let volley = 3.0
    static let stormDelay = 10.0
    static let bowLine = 5.5
    static let siegeBows = [1.8, 1.3]
    static let garrisonPower = [0.85, 0.94]
    static let companySize = 80
    static let musterTime = 6.0
    static let waveSize = 3
    static let earlyWaves = [45.0, 100.0, 155.0]
    static let evenWaves = [60.0, 120.0, 180.0]
    static let lateWaves = [75.0, 140.0, 205.0]
    static let safeSpawn = 24.0
    static let rallyCooldown = 35.0
    static let rallyDuration = 10.0
    static let captureRadius = 16.0
    static let wallCover = 0.45

    let playerAttacks: Bool
    let difficulty: Int
    let waves: [[Double]]
    var cooldown = 0.0
    var remaining = Battle.duration
    var gates = [1.0, 1.0, 1.0]
    var breaches = [false, false]
    var capture = 0.0
    var winner: Bool? = nil
    var units: [Unit] = []
    private(set) var reserves = [Battle.reserveCount, Battle.reserveCount]
    private(set) var readyReserves = [0, 0]
    var nextWave: Double? {
        let army = playerAttacks ? 0 : 1
        return released[army] < waves[army].count ? max(0, waves[army][released[army]] - elapsed) : nil
    }

    private let tick = 1.0 / 60.0
    private var pending = 0.0
    private var released = [0, 0]
    private var elapsed: Double { Battle.duration - remaining }
    private var enemyCooldown = 12.0
    private var thinkIn = 6.0
    private var focus = 1
    private var leaders: Set<Int> = []
    private var goals: [(x: Double, z: Double)] = []

    private let meleeAttack = [[0.060, 0.096, 0.043], [0.017, 0.022, 0.011], [0.024, 0.030, 0.018]]
    private let meleeDefend = [[0.046, 0.075, 0.055], [0.014, 0.018, 0.012], [0.056, 0.080, 0.060]]
    private let arrowsAttack = [0.026, 0.031, 0.019]
    private let arrowsDefend = [0.020, 0.024, 0.009]

    init(attacker: Bool, difficulty: Int = 1) {
        playerAttacks = attacker
        self.difficulty = min(2, max(0, difficulty))
        let player = [Battle.earlyWaves, Battle.evenWaves, Battle.lateWaves][self.difficulty]
        let enemy = [Battle.lateWaves, Battle.evenWaves, Battle.earlyWaves][self.difficulty]
        waves = attacker ? [player, enemy] : [enemy, player]
        for team in [true, false] {
            for lane in 0..<3 {
                for kind in 0..<3 {
                    let column = [-7.0, 7.0, 0.0][kind]
                    units.append(Unit(id: units.count, attacker: team, kind: kind, lane: lane,
                                      x: Battle.laneX[lane] + column, z: team ? 47 : -13))
                }
            }
        }
        goals = units.map { ($0.x, $0.z) }
    }

    func order(_ ids: [Int], lane: Int) {
        assign(ids, lane: lane, team: playerAttacks)
    }

    func command(_ ids: [Int], lane: Int) {
        assign(ids, lane: lane, team: !playerAttacks)
    }

    func rally(_ lane: Int) {
        if cooldown <= 0, inspire(lane, team: playerAttacks) { cooldown = Battle.rallyCooldown }
    }

    func step(_ dt: Double) {
        guard dt.isFinite, dt > 0, winner == nil else { return }
        pending += dt
        while pending + 1e-9 >= tick, winner == nil {
            pending = max(0, pending - tick)
            advance()
        }
    }

    private func assign(_ ids: [Int], lane: Int, team: Bool) {
        guard winner == nil, (0..<3).contains(lane) else { return }
        for i in ids where units.indices.contains(i) && units[i].attacker == team && units[i].hp > 0 && units[i].lane != lane {
            units[i].lane = lane
            units[i].march = 5
            units[i].idle = 0
        }
    }

    private func inspire(_ lane: Int, team: Bool) -> Bool {
        guard winner == nil, (0..<3).contains(lane) else { return false }
        let ids = units.indices.filter { units[$0].hp > 0 && units[$0].attacker == team && units[$0].lane == lane }
        for i in ids { units[i].rallied = Battle.rallyDuration }
        return !ids.isEmpty
    }

    private func advance() {
        remaining = max(0, remaining - tick)
        for i in units.indices { units[i].hp = min(1, max(0, units[i].hp)) }
        for lane in 0..<3 { gates[lane] = min(1, max(0, gates[lane])) }
        cooldown = max(0, cooldown - tick)
        enemyCooldown = max(0, enemyCooldown - tick)
        thinkIn -= tick
        for i in units.indices {
            units[i].rallied = max(0, units[i].rallied - tick)
            units[i].march = max(0, units[i].march - tick)
            units[i].yield = max(0, units[i].yield - tick)
            if units[i].target != nil {
                if units[i].idle < Battle.stormDelay { units[i].idle = 0 }
            } else if units[i].z < 12 {
                units[i].idle += tick
            }
        }
        if thinkIn <= 0 {
            thinkIn += playerAttacks ? 11 : 5
            if playerAttacks { thinkDefense() } else { thinkAttack() }
        }
        reinforce()
        recoverTroops()
        chooseTargets()
        chooseGoals()
        for i in units.indices where units[i].hp > 0 { move(i) }
        fight()
        occupy()
    }

    private func reinforce() {
        for i in units.indices {
            units[i].muster = units[i].hp > 0 ? Battle.musterTime : max(0, units[i].muster - tick)
        }
        for team in [true, false] {
            let army = team ? 0 : 1
            while released[army] < waves[army].count, elapsed + 1e-6 >= waves[army][released[army]] {
                released[army] += 1
                readyReserves[army] += Battle.waveSize
            }
            let waiting = units.indices.filter { units[$0].attacker == team && units[$0].hp <= 0 && units[$0].muster <= 0 }
                .sorted { units[$0].wave == units[$1].wave ? $0 < $1 : units[$0].wave < units[$1].wave }
            for i in waiting where readyReserves[army] > 0 {
                let old = units[i]
                guard let place = entrances(old).first(where: { p in
                    clear(i, p.x, p.z) && !units.contains {
                        $0.attacker != team && $0.hp > 0 && hypot($0.x - p.x, $0.z - p.z) < Battle.safeSpawn
                    }
                }) else { continue }
                reserves[army] -= 1
                readyReserves[army] -= 1
                units[i] = Unit(id: old.id, attacker: team, kind: old.kind, lane: old.lane, x: place.x, z: place.z, wave: old.wave + 1)
                goals[i] = place
            }
        }
    }

    private func entrances(_ u: Unit) -> [(x: Double, z: Double)] {
        if u.attacker {
            let x = Battle.laneX[u.lane]
            return [0.0, -7, 7, -14, 14].map { (x + $0, 47.0) }
        }
        let near = u.lane == 0 || (u.lane == 1 && u.id % 2 == 0) ? -1.0 : 1.0
        return [near, -near].flatMap { side in
            [-33.0, -27, -21].map { (side * 44, $0) }
        }
    }

    private func breach(_ lane: Int) -> Double? {
        if lane == 0 && breaches[0] { return Battle.breachX[0] }
        if lane == 2 && breaches[1] { return Battle.breachX[1] }
        return nil
    }

    private func entry(_ lane: Int) -> Double? {
        breach(lane) ?? (gates[lane] <= 0 ? Battle.laneX[lane] : nil)
    }

    private func passage(_ x: Double) -> Double? {
        if let lane = (0..<3).first(where: { gates[$0] <= 0 && abs(x - Battle.laneX[$0]) <= 1.5 }) { return Battle.laneX[lane] }
        if let side = (0..<2).first(where: { breaches[$0] && abs(x - Battle.breachX[$0]) <= Battle.breachWidth / 2 - 3 }) { return Battle.breachX[side] }
        return nil
    }

    private func inside(_ u: Unit) -> Bool { u.z < -3.6 }

    private func melee(_ a: Unit, _ b: Unit) -> Bool {
        abs(a.x - b.x) <= 7.2 && abs(a.z - b.z) <= 6.2
    }

    private func distance(_ a: Unit, _ b: Unit) -> Double { hypot(a.x - b.x, a.z - b.z) }

    private func chooseTargets() {
        for i in units.indices {
            let u = units[i]
            var best: Int? = nil
            var score = Double.infinity
            if u.hp > 0 {
                for j in units.indices where units[j].attacker != u.attacker && units[j].hp > 0 {
                    let d = distance(u, units[j])
                    let close = melee(u, units[j])
                    guard close || (u.kind == 1 && canShoot(u, at: units[j])) else { continue }
                    let value = d - (close ? 100 : 0) - (u.target == j ? 2 : 0)
                    if value < score { score = value; best = j }
                }
            }
            units[i].target = best
        }
    }

    private func chooseGoals() {
        let former = leaders
        leaders.removeAll()
        let lastPush = reserves[0] == 0 && !units.contains { $0.attacker && $0.hp > 0 && $0.kind != 1 }
        for team in [true, false] {
            for lane in 0..<3 {
                let group = units.indices.filter {
                    units[$0].hp > 0 && units[$0].attacker == team && units[$0].lane == lane && !(team && inside(units[$0]))
                }.sorted { a, b in
                    let rank = [1, 2, 0]
                    let ra = rank[units[a].kind], rb = rank[units[b].kind]
                    return ra == rb ? a < b : ra < rb
                }
                let inward = lane == 2 ? -1.0 : 1.0
                let columns = [0, -7, 7, 0, -7, 7, 14 * inward, 14 * inward, 21 * inward]
                let rows = [0.0, 0, 0, 1, 1, 1, 0, 1, 0]
                let hole = breach(lane)
                let x = team ? entry(lane) ?? Battle.laneX[lane] : hole.map { $0 * 1.4 } ?? Battle.laneX[lane]
                if !team || entry(lane) == nil {
                    for (n, i) in group.enumerated() {
                        goals[i] = (x + columns[n], team ? 5.5 + 6 * rows[n] : -13 - 6 * rows[n])
                    }
                    continue
                }
                var bows = [0, 0]
                var queue: [Int] = []
                for i in group {
                    let u = units[i]
                    if abs(u.z) < 3.6 {
                        goals[i] = (passage(u.x) ?? x, -9)
                    } else if abs(u.x - x) <= 1.2 && u.z < 5.2 {
                        goals[i] = (x, -9)
                    } else if u.kind == 1 && u.ammo > 0 && u.idle < Battle.stormDelay && !lastPush {
                        let right = hole == nil ? (u.x >= x ? 1 : 0) : lane / 2
                        let tight = lane == 1 && breaches[right]
                        let outward = hole == nil || (u.x - x) * -inward > 0
                        if (6.5...(tight ? 8 : 15)).contains(abs(u.x - x)) && outward && u.z >= Battle.bowLine - 0.5 && u.target != nil {
                            goals[i] = (u.x, u.z)
                            continue
                        }
                        goals[i] = (x + (right == 1 ? 1 : -1) * (tight ? 7 : 14), Battle.bowLine + 6 * Double(bows[right]))
                        bows[right] += 1
                    } else {
                        queue.append(i)
                    }
                }
                let wait = queue.map { hypot(units[$0].x - x, units[$0].z - 5.5) + [0.0, 5, 3][units[$0].kind] - (former.contains($0) ? 4 : 0) }
                let line = queue.indices.sorted { wait[$0] == wait[$1] ? queue[$0] < queue[$1] : wait[$0] < wait[$1] }
                var places: [(Double, Double)] = hole != nil ? [(0, 5), (0, 11.5), (-7 * inward, 5.5), (-7 * inward, 11.5), (0, 17.5), (-7 * inward, 17.5), (-14 * inward, 5.5), (-14 * inward, 17.5), (0, 23.5)] : [(0, 5), (-7, 5.5), (7, 5.5), (0, 11.5), (-7, 11.5), (7, 11.5), (0, 17.5), (-7, 17.5), (7, 17.5)]
                for (n, q) in line.enumerated() {
                    if n == 0 { leaders.insert(queue[q]) }
                    let u = units[queue[q]]
                    let spot = n == 0 ? 0 : places.indices.min {
                        hypot(x + places[$0].0 - u.x, places[$0].1 - u.z) < hypot(x + places[$1].0 - u.x, places[$1].1 - u.z)
                    }!
                    let place = places.remove(at: spot)
                    goals[queue[q]] = (x + place.0, place.1)
                }
            }
        }
        var slots: [(x: Double, z: Double)] = [(0, -17.5), (-7, -17.5), (7, -17.5), (-7.5, -24), (7.5, -24),
                                              (-14, -18), (14, -18), (0, -11.5), (7, -11.5)]
        let entered = units.indices.filter { units[$0].attacker && units[$0].hp > 0 && inside(units[$0]) }
            .sorted { units[$0].z == units[$1].z ? $0 < $1 : units[$0].z < units[$1].z }
        for i in entered {
            let sector = Double(units[i].lane - 1) * 7
            let slot = slots.indices.min { abs(slots[$0].x - sector) < abs(slots[$1].x - sector) }!
            goals[i] = slots.remove(at: slot)
        }
        for i in units.indices where units[i].hp > 0 && units[i].kind != 1 && units[i].march <= 0 {
            let u = units[i]
            guard !u.attacker || (inside(u) && u.kind == 0) else { continue }
            let reach = u.attacker ? 10.0 : 11.0
            let foe = units.indices.filter {
                units[$0].attacker != u.attacker && units[$0].hp > 0 && units[$0].z < 0 && distance(u, units[$0]) < reach
            }.min { distance(u, units[$0]) < distance(u, units[$1]) }
            if let foe { goals[i] = (units[foe].x, units[foe].z) }
        }
    }

    private func clear(_ i: Int, _ x: Double, _ z: Double) -> Bool {
        let u = units[i]
        guard abs(x) <= 46, z <= 50, z >= -36 else { return false }
        if abs(z) < 3.6 {
            guard u.attacker else { return false }
            guard passage(x) != nil else { return false }
        }
        for j in units.indices where j != i && units[j].hp > 0 {
            if abs(x - units[j].x) < 6.1 && abs(z - units[j].z) < 5.1 { return false }
        }
        return true
    }

    private func shove(_ i: Int, _ dx: Double, _ dz: Double, _ depth: Int) {
        guard depth > 0 else { return }
        let me = units[i]
        for j in units.indices where j != i && units[j].hp > 0 && units[j].attacker == me.attacker && units[j].z >= 3.6 && goals[j].z > 0 {
            let ox = units[j].x - me.x, oz = units[j].z - me.z
            guard abs(ox - dx) < 6.1 && abs(oz - dz) < 5.1 else { continue }
            let travel = hypot(dx, dz)
            let sideways = abs(ox) / 6.1 > abs(oz) / 5.1
            let px = sideways ? (ox < 0 ? -travel : travel) : 0
            let pz = sideways ? 0 : (oz < 0 ? -travel : travel)
            if !clear(j, units[j].x + px, units[j].z + pz) { shove(j, px, pz, depth - 1) }
            if clear(j, units[j].x + px, units[j].z + pz) {
                units[j].yield = 0.5
                units[j].x += px
                units[j].z += pz
            }
        }
    }

    private func move(_ i: Int) {
        let u = units[i]
        if u.march <= 0, let t = u.target {
            if melee(u, units[t]) { return }
            if u.kind == 1 && inside(u) && u.z < -7 { return }
        }
        guard u.yield <= 0 || leaders.contains(i) else { return }
        let dx = goals[i].x - u.x, dz = goals[i].z - u.z
        let length = hypot(dx, dz)
        guard length > 0.15 else { return }
        let base = [3.6, 3.4, u.attacker ? 2.8 : 2.9][u.kind]
        let travel = min(length, base * (u.rallied > 0 ? 1.25 : 1) * readiness(u) * tick)
        let angle = atan2(dz, dx)
        if leaders.contains(i) { shove(i, cos(angle) * travel, sin(angle) * travel, 7) }
        for turn in [0, 0.7, 1.4, 2.1, -0.7, -1.4, -2.1] {
            let heading = angle + turn * u.side
            let x = u.x + cos(heading) * travel, z = u.z + sin(heading) * travel
            if clear(i, x, z) {
                units[i].x = x
                units[i].z = z
                if turn < 0 { units[i].side = -u.side }
                return
            }
        }
    }

    private func fight() {
        var damage = [Double](repeating: 0, count: units.count)
        var siege = [0.0, 0.0, 0.0]
        for i in units.indices where units[i].hp > 0 {
            let u = units[i]
            let power = (0.55 + 0.45 * u.hp) * (u.rallied > 0 ? 1.4 : 1)
            if let t = u.target, units[t].hp > 0 {
                let foe = units[t]
                let close = melee(u, foe)
                guard close || (u.kind == 1 && canShoot(u, at: foe) && expendArrow(i)) else { continue }
                let cover = !close && inside(u) != inside(foe) ? Battle.wallCover : 1
                let rate = close ? (u.attacker ? meleeAttack : meleeDefend)[u.kind][foe.kind]
                    : (u.attacker ? arrowsAttack : arrowsDefend)[foe.kind]
                damage[t] += rate * cover * power * (close ? readiness(u) * tick : Battle.volley) * (u.attacker && !close ? Battle.siegeBows[playerAttacks ? 0 : 1] : 1)
            } else if u.attacker, u.kind != 1, gates[u.lane] > 0, u.z > 3.6, u.z < 7,
                      abs(u.x - Battle.laneX[u.lane]) <= 8, breach(u.lane) == nil {
                siege[u.lane] += (u.kind == 2 ? 1.0 / 32 : 1.0 / 180) * power * tick
            }
        }
        for i in units.indices where damage[i] > 0 {
            let scale = units[i].attacker ? Battle.garrisonPower[playerAttacks ? 0 : 1] : 1
            units[i].hp = max(0, units[i].hp - damage[i] * scale)
        }
        for i in units.indices {
            if units[i].hp <= 0 {
                units[i].target = nil
            }
            if let t = units[i].target, units[t].hp <= 0 { units[i].target = nil }
        }
        for lane in 0..<3 { gates[lane] = max(0, gates[lane] - siege[lane]) }
    }

    private func occupy() {
        var balance = 0
        var present = false
        for u in units where u.hp > 0 && hypot(u.x, u.z + 25) <= Battle.captureRadius {
            balance += u.attacker ? 1 : -1
            if u.attacker { present = true }
        }
        if balance > 0 {
            capture = min(1, capture + Double(min(3, balance)) / 45 * tick)
        } else if !present {
            capture = max(0, capture - tick / 40)
        }
        if capture >= 1 {
            winner = true
        } else if remaining <= 1e-9 || (reserves[0] == 0 && !units.contains { $0.attacker && $0.hp > 0 }) {
            remaining = max(0, remaining)
            winner = false
        }
    }

    private func strength(_ team: Bool, _ lane: Int) -> Double {
        units.reduce(0) { $0 + ($1.attacker == team && $1.lane == lane ? $1.hp : 0) }
    }

    private func thinkDefense() {
        var need = [0.0, 0.0, 0.0]
        for u in units where u.attacker && u.hp > 0 {
            need[inside(u) || abs(u.x) < 15 ? 1 : (u.x < 0 ? 0 : 2)] += u.hp * (inside(u) ? 1.3 : 1)
        }
        let have = (0..<3).map { strength(false, $0) }
        let scale = have.reduce(0, +) / max(0.01, need.reduce(0, +))
        let gap = (0..<3).map { need[$0] * scale - have[$0] }
        let to = (0..<3).max { gap[$0] < gap[$1] }!
        let from = (0..<3).min { gap[$0] < gap[$1] }!
        if gap[to] - gap[from] > 2.4 {
            let free = units.indices.filter { !units[$0].attacker && units[$0].hp > 0 && units[$0].lane == from }
            if let pick = free.max(by: { rank($0) < rank($1) }) { assign([pick], lane: to, team: false) }
        }
        cheer(false)
    }

    private func rank(_ i: Int) -> Double {
        units[i].hp + (units[i].target == nil ? 1 : 0) + (units[i].kind == 0 ? 0.2 : 0)
    }

    private func thinkAttack() {
        if elapsed > 20 {
            let cost = (0..<3).map { strength(false, $0) + (entry($0) == nil ? gates[$0] * 1.5 : 0) - (units.contains { $0.attacker && $0.hp > 0 && inside($0) } ? 0 : 0.2 * strength(true, $0)) }
            let best = (0..<3).min { cost[$0] < cost[$1] }!
            if cost[best] + 1.2 < cost[focus] { focus = best }
            let movers = units.indices.filter {
                units[$0].attacker && units[$0].hp > 0 && !inside(units[$0]) && units[$0].lane != focus &&
                    (units[$0].kind != 2 || entry(units[$0].lane) != nil || elapsed > 100)
            }
            assign(Array(movers.prefix(2)), lane: focus, team: true)
        }
        cheer(true)
    }

    private func cheer(_ team: Bool) {
        guard enemyCooldown <= 0 else { return }
        let engaged = (0..<3).map { lane in
            units.filter { $0.attacker == team && $0.lane == lane && $0.hp > 0 && $0.target != nil }.count
        }
        let lane = (0..<3).max { engaged[$0] < engaged[$1] }!
        if engaged[lane] >= 2, inspire(lane, team: team) { enemyCooldown = Battle.rallyCooldown }
    }
}

import Foundation

@main
struct EncampmentTests {
    static var failures = 0

    static func check(_ value: Bool, _ name: String) {
        print("\(value ? "ok  " : "FAIL") \(name)")
        if !value { failures += 1 }
    }

    static func find(_ s: CampState, _ kind: CampKind, _ n: Int = 0) -> Int {
        s.things.indices.filter { s.things[$0].kind == kind && s.things[$0].placed }[n]
    }

    static func hit(_ s: CampState, _ i: Int, _ power: Double, fire: Bool = false, radius: Double = 1.5, time: Double) {
        s.strike(x: s.things[i].x, z: s.things[i].z, radius: radius, power: power, fire: fire, time: time)
    }

    static func digest(_ s: CampState) -> String {
        s.things.map { "\($0.health),\($0.fuel),\($0.flame),\($0.heat)" }.joined(separator: ";") + s.pools.map { "\($0.radius),\($0.life),\($0.lit)" }.joined()
    }

    static func main() {
        layout()
        building()
        saving()
        damage()
        shelter()
        fire()
        determinism()
        hostile()
        travel()
        speed()
        print(failures == 0 ? "All encampment checks passed" : "\(failures) encampment checks failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func layout() {
        let s = CampState(), laid = s.things.filter { $0.placed }
        var gate = Double.infinity, machine = Double.infinity, engine = Double.infinity, tower = Double.infinity
        for t in laid {
            for b in t.blocks {
                for g in Site.gates { gate = min(gate, hypot(b.x - g.at.x, b.z - g.at.z) - b.radius - g.width / 2) }
                for (x, z) in [(9.5, 57.0), (-9.5, 53.5)] { machine = min(machine, hypot(b.x - x, b.z - z) - b.radius) }
                for (x, z) in [(-19.0, 56.0), (19, 56), (-19, -29), (19, -29)] { engine = min(engine, hypot(b.x - x, b.z - z) - b.radius) }
                if b.z > 2 && b.z < 50 { tower = min(tower, abs(abs(b.x) - 40.7) - b.radius) }
            }
        }
        print("clearances gate \(gate) machine \(machine) engine \(engine) tower \(tower), laid \(laid.count), slots \(s.things.count), blockers \(s.obstacles.count)")
        check(gate >= 3, "gates, doors and ramps stay open")
        let shut = Site.paths.filter { !open(s, $0) }
        for p in shut { print("blocked", p.from, p.to) }
        check(shut.isEmpty, "a column can march every road between zones")
        check(machine >= 3 && engine >= 2.6 && tower >= 1, "engines, machines and siege towers have room")
        check(Set(laid.map { $0.kind }).count == CampKind.allCases.count, "every kind is present")
        let zones = Set(laid.map { t in Site.zones.min { hypot($0.at.x - t.x, $0.at.z - t.z) - $0.radius < hypot($1.at.x - t.x, $1.at.z - t.z) - $1.radius }!.id })
        print("zones with works", zones.sorted())
        check([0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13].allSatisfy { zones.contains($0) }, "works stand on every side of the fortress")
        var bad = 0
        for (i, t) in laid.enumerated() {
            let e = CampState(empty: true)
            if let f = e.fault(t.kind, x: t.x, z: t.z, yaw: t.yaw) { bad += 1; print("unsuitable", f, t.kind, t.x, t.z) }
            for j in 0..<i { for b in t.blocks where laid[j].gap(b.x, b.z) < b.radius * 0.5 { bad += 1; print("overlap", t.kind, laid[j].kind, b.x, b.z) } }
        }
        check(bad == 0, "every starting work passes the same rules as a new one")
        s.advance(to: 360)
        check(s.things.allSatisfy { $0.health == 1 } && s.pools.isEmpty, "nothing burns or breaks on its own")
    }

    static func open(_ s: CampState, _ p: Site.Path) -> Bool {
        let from = Site.zones[p.from].at, to = Site.zones[p.to].at
        let legs = p.gate.map { [(from, Site.gates[$0].at), (Site.gates[$0].at, to)] } ?? [(from, to)]
        let room = min(2.6, max(1, p.width * 0.35)), half = max(p.width / 2, 4)
        func free(_ x: Int, _ z: Int) -> Bool {
            let at = Site.Spot(Double(x), Double(z))
            return legs.contains { Site.distance(at, $0.0, $0.1) < half } && s.obstacles(near: at.x, at.z, within: room).isEmpty
        }
        struct Cell: Hashable { var x: Int, z: Int }
        let start = Cell(x: Int(from.x), z: Int(from.z)), goal = Cell(x: Int(to.x), z: Int(to.z))
        guard free(start.x, start.z), free(goal.x, goal.z) else { print("zone centre blocked", p.from, p.to); return false }
        var seen: Set<Cell> = [start], queue = [start]
        while let c = queue.popLast() {
            if c == goal { return true }
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let n = Cell(x: c.x + dx, z: c.z + dz)
                if !seen.contains(n), free(n.x, n.z) { seen.insert(n); queue.append(n) }
            }
        }
        return false
    }

    static func made(_ r: Result<Int, CampFault>) -> Int? { if case .success(let i) = r { return i }; return nil }
    static func refused(_ r: Result<Int, CampFault>) -> CampFault? { if case .failure(let f) = r { return f }; return nil }

    static func building() {
        let s = CampState()
        let before = s.obstacles.count
        let west = made(s.build(.palisade, x: -82, z: -46, yaw: 0.2, owner: .attacker, men: 20))
        let pass = made(s.build(.mantlet, x: 4, z: -122, yaw: 3.1, owner: .attacker, men: 10))
        let gully = made(s.build(.stakes, x: 80, z: -28, yaw: 0, owner: .defender, men: 12))
        check(west != nil && pass != nil && gully != nil, "works go up on the west shoulder, pass road and gully")
        check(s.obstacles.count == before, "a marked-out work does not block yet")
        s.advance(to: 90)
        let half = s.things[west!].built
        s.advance(to: 185)
        check(half > 0.45 && half < 0.55 && s.things[west!].built == 1 && s.obstacles.count == before + 5 + 2 + 3, "twenty men raise a palisade bay in three minutes")
        check(refused(s.build(.tent, x: 0, z: 3, yaw: 0, owner: .attacker)) == .gate, "a gate mouth cannot be built on")
        check(refused(s.build(.stones, x: 15, z: 0.5, yaw: 0, owner: .attacker)) == .wall, "a wall cannot be built on")
        check(refused(s.build(.tent, x: 70, z: 40, yaw: 0, owner: .attacker)) == .building, "a barn cannot be built on")
        check(refused(s.build(.barrel, x: 500, z: 0, yaw: 0, owner: .attacker)) == .outside, "the map has an edge")
        check(refused(s.build(.palisade, x: -82, z: -46, yaw: 1, owner: .attacker)) == .occupied, "two works cannot share ground")
        var steep = 0, open = 0
        for x in stride(from: -145.0, through: 145, by: 5) { for z in stride(from: -165.0, through: 90, by: 5) {
            let f = s.fault(.wagon, x: x, z: z, yaw: 0)
            if f == .steep { steep += 1 }
            if f == nil { open += 1 }
        } }
        print("wagon ground: \(open) of 3068 grid points suitable, \(steep) too steep")
        check(steep > 50 && open > 600, "steep ground refuses wagons, open ground takes them")
        let post = s.plan(.post, x: -76, z: -30, facing: (1, 0), owner: .attacker, men: 60)
        print("post", post.map { made($0).map(String.init) ?? refused($0)!.rawValue })
        check(post.compactMap(made).count >= 5, "the attacker sets up a forward post on the shoulder")
        s.advance(to: 500)
        let up = post.compactMap(made)
        check(up.allSatisfy { s.things[$0].built == 1 }, "sixty men finish the post")
        let wall = up.first { s.things[$0].kind == .palisade }!
        let w = s.things[wall]
        check(s.cover(w.x - 2.5, w.z, from: -52, w.z) > 0.35 && s.cover(w.x + 2.5, w.z, from: -52, w.z) < 0.05, "the post shelters its men from the fortress side only")
        let targets = s.raid(x: w.x, z: w.z, radius: 9, men: 24, by: .defender)
        check(targets.count >= 3 && targets.allSatisfy { s.things[$0].owner == .attacker }, "a sortie picks the enemy's works")
        s.advance(to: 540)
        let alight = targets.filter { s.things[$0].burning || s.things[$0].scorch > 0 }.count
        print("raid of 24 on \(targets.count) works, alight after 40 s: \(alight)")
        check(alight >= targets.count / 2, "the sortie burns the post in the rain")
        s.advance(to: 760)
        check(targets.contains { !s.things[$0].intact }, "burnt works fall")
        var count = 0
        while made(s.build(.stones, x: -20 + Double(count) * 3, z: 47, yaw: 0, owner: .attacker, ready: true)) != nil, count < 50 { count += 1 }
        check(count == CampKind.stones.spares, "spare works run out")
    }

    static func saving() {
        func play(_ s: CampState, _ from: Int, _ to: Int) {
            for k in from..<to {
                s.advance(to: Double(k) / 2)
                if k == 8 { _ = s.plan(.barrier, x: -80, z: -50, facing: (0, -1), owner: .attacker, men: 40) }
                if k == 20 { s.strike(x: 33.6, z: 75.4, radius: 2.5, power: 0.8, fire: true, time: 10) }
                if k == 60 { _ = s.raid(x: 70, z: 24, radius: 12, men: 30, by: .defender) }
            }
        }
        let a = CampState(), b = CampState()
        play(a, 0, 240)
        play(b, 0, 70)
        let data = try! JSONEncoder().encode(b)
        let c = try! JSONDecoder().decode(CampState.self, from: data)
        c.resume()
        play(c, 70, 240)
        let hill = CampState(), all = hill.things.filter { $0.placed }.count
        let gone = hill.survey { x, _ in x < -60 ? -x : 0 }
        check(gone > 10 && hill.things.filter { $0.placed }.count == all - gone && hill.things.allSatisfy { !$0.placed || $0.x > -62 || $0.kind == .tree }, "works are not left standing on ground that is too steep")
        check(hill.survey { _, _ in 0 } == 0, "level ground keeps every work")
        print("saved state \(data.count / 1024) KB")
        check(digest(a) == digest(c) && a.obstacles.count == c.obstacles.count, "a saved night resumes exactly")
    }

    static func damage() {
        for kind in CampKind.allCases {
            let s = CampState()
            let i = find(s, kind)
            let before = s.obstacles.count, own = s.things[i].blocks.count
            hit(s, i, kind.toughness * 0.4, radius: 0.5, time: 1)
            let hurt = s.things[i].health
            hit(s, i, kind.toughness * 2, radius: 0.5, time: 2)
            check(hurt < 1 && hurt > 0 && !s.things[i].intact && s.obstacles.count == before - own, "\(kind) weakens, then breaks and stops blocking")
        }
        let s = CampState()
        s.strike(x: 0, z: 42, radius: 3, power: 5, fire: true, time: 1)
        check(s.things.allSatisfy { $0.health == 1 }, "a strike on open ground spares the works")
        hit(s, find(s, .tent), 1, radius: 4, time: 2)
        check(s.blows.contains { $0.broken }, "breaks are reported once")
        s.reset()
        check(s.things.allSatisfy { $0.health == 1 } && s.blows.isEmpty && s.time == 0, "reset restores everything")
    }

    static func shelter() {
        let s = CampState(empty: true)
        let i = made(s.build(.mantlet, x: -30, z: 30, yaw: 0, owner: .attacker, ready: true))!
        let behind = s.cover(-30, 33), front = s.cover(-30, 29)
        let north = s.cover(-30, 33, from: -30, 0), south = s.cover(-30, 33, from: -30, 80), flank = s.cover(-30, 33, from: 40, 33), swapped = s.cover(-30, 28, from: -30, 80)
        print("cover behind \(behind) front \(front); shot from the front \(north) behind \(south) flank \(flank), other side \(swapped)")
        check(behind > 0.4 && behind <= 0.5 && front < behind * 0.5, "a mantlet shelters the troops it was set up for")
        check(north > 0.4 && south == 0 && flank < 0.05, "cover depends on where the shot comes from")
        check(swapped > 0.3, "whoever stands behind it gets the cover")
        check(s.cover(0, 40) == 0 && s.cover(0, 40, from: 0, 0) == 0, "open ground gives no cover")
        hit(s, i, 0.25, radius: 0.5, time: 1)
        let worn = s.cover(-30, 33)
        hit(s, i, 3, radius: 0.5, time: 2)
        check(worn < behind && worn > 0 && s.cover(-30, 33) == 0, "cover fades with damage and ends with the mantlet")
        let f = CampState()
        var most = 0.0, bad = 0.0
        for x in stride(from: -150.0, through: 150, by: 2) { for z in stride(from: -170.0, through: 95, by: 2) { most = max(most, f.cover(x, z), f.cover(x, z, from: 0, 0)); bad = max(bad, f.hazard(x, z)) } }
        check(most <= 0.5 && bad <= 1, "cover and hazard stay in range")
        check(Site.zones.allSatisfy { f.hazard($0.at.x, $0.at.z) == 0 }, "zone centres are safe before any fire")
    }

    static func burn(_ rain: Double) -> (peak: Double, spread: Int, reach: Double, lane: Double, end: Int) {
        let s = CampState()
        s.rain = rain
        let i = s.things.indices.first { s.things[$0].kind == .pitch && s.things[$0].z > 50 }!
        let t = s.things[i]
        hit(s, i, 0.8, fire: true, time: 1)
        var peak = 0.0, reach = 0.0, lane = 0.0
        var touched = Set<Int>()
        for k in 10..<1700 {
            s.advance(to: Double(k) / 10)
            peak = max(peak, s.hazard(t.x, t.z))
            lane = max(lane, s.hazard(0, t.z - 8))
            for j in s.things.indices where s.things[j].burning { touched.insert(j) }
            if k == 60 { reach = s.pools.first?.radius ?? 0 }
        }
        return (peak, touched.count, reach, lane, s.things.filter { $0.burning }.count + s.pools.filter { $0.lit && !$0.spent }.count)
    }

    static func fire() {
        let dry = burn(0), storm = burn(1), usual = burn(0.7)
        print("dry \(dry)\nusual \(usual)\nstorm \(storm)")
        check(dry.peak > 0.9 && storm.peak > 0.8, "burning pitch is deadly")
        check(dry.spread > 1 && storm.spread <= usual.spread && usual.spread <= dry.spread, "fire spreads between neighbours, less in rain")
        check(storm.reach < dry.reach, "rain slows the pitch")
        check(dry.lane == 0, "a roadside fire leaves the lane centre passable")
        check(usual.end == 0, "fires burn out")
        let s = CampState()
        let i = find(s, .pitch, 3)
        hit(s, i, 0.8, time: 1)
        s.advance(to: 6)
        let t = s.things[i]
        check(s.pools.count == 1 && s.hazard(t.x, t.z) == 0, "broken pitch is harmless until lit")
        s.strike(x: t.x, z: t.z, radius: 1, power: 0.05, fire: true, time: 7)
        s.advance(to: 10)
        check(s.hazard(t.x, t.z) > 0.7, "a spark lights a spilled slick")
        let c = CampState()
        let tent = find(c, .tent)
        hit(c, tent, 0.7, fire: true, time: 1)
        check(c.things[tent].burning, "a fire shot lights a tent")
        c.advance(to: 60)
        check(!c.things[tent].intact && !c.things[tent].burning, "a burning tent collapses and goes out")
    }

    static func determinism() {
        func run(_ step: Double) -> String {
            let s = CampState()
            var time = 0.0
            let shots: [(Double, Double, Double, Bool)] = [(2, 33.6, 75.4, true), (4.5, 7.8, 19.4, false), (9, 45.4, 60.8, true), (15, -22.4, 18.8, true), (15, 22.0, 76.2, false)]
            var next = 0
            while time < 80 {
                time += step
                while next < shots.count, shots[next].0 <= time {
                    let h = shots[next]
                    s.strike(x: h.1, z: h.2, radius: 2.5, power: 0.7, fire: h.3, time: h.0)
                    next += 1
                }
                s.advance(to: time)
            }
            s.advance(to: 81)
            return digest(s)
        }
        let a = run(1.0 / 60)
        check(a == run(1.0 / 60), "the same shots give the same result")
        check(a == run(1.0 / 144) && a == run(0.5), "frame rate does not change the outcome")
    }

    static func hostile() {
        let s = CampState()
        let before = digest(s)
        s.strike(x: .nan, z: 0, radius: 1, power: 1, fire: true, time: 1)
        s.strike(x: 0, z: 0, radius: -1, power: 1, fire: true, time: 1)
        s.strike(x: 0, z: 0, radius: 1, power: .infinity, fire: true, time: 1)
        s.strike(x: 0, z: 0, radius: 1, power: 0, fire: true, time: 1)
        s.advance(to: .nan)
        s.advance(to: -5)
        check(digest(s) == before, "bad input is ignored")
        s.strike(x: 0, z: 20, radius: 500, power: 500, fire: true, time: 3)
        s.advance(to: 400)
        check(s.things.allSatisfy { $0.health >= 0 && $0.health <= 1 && $0.fuel >= 0 && $0.flame <= 1 && $0.heat.isFinite }, "a huge strike stays bounded")
    }

    static func travel() {
        let s = CampState()
        let b = Battle(attacker: true)
        var worst = Double.infinity
        for _ in 0..<(60 * 60) {
            b.step(1.0 / 60)
            for u in b.units where u.hp > 0 { for o in s.obstacles { worst = min(worst, hypot(u.x - o.x, u.z - o.z) - o.radius) } }
        }
        print("closest company centre to a blocker in 60 s without avoidance: \(worst)")
    }

    static func speed() {
        let s = CampState()
        for i in s.things.indices where i % 3 == 0 && s.things[i].placed { hit(s, i, 0.6, fire: true, time: 1) }
        let clock = DispatchTime.now().uptimeNanoseconds
        s.advance(to: 21)
        let step = Double(DispatchTime.now().uptimeNanoseconds - clock) / 200
        let again = DispatchTime.now().uptimeNanoseconds
        var sum = 0.0
        for k in 0..<20000 { sum += s.cover(Double(k % 90) - 45, Double(k % 70)) + s.cover(Double(k % 90) - 45, Double(k % 70), from: 0, 0) + s.hazard(Double(k % 90) - 45, Double(k % 70)) }
        let query = Double(DispatchTime.now().uptimeNanoseconds - again) / 20000
        print("one 0.1 s tick \(step / 1000) us with \(s.things.filter { $0.burning }.count) burning, both covers plus hazard \(query) ns \(sum > 0)")
        check(step < 400_000, "a tick costs under 0.4 ms")
    }
}
